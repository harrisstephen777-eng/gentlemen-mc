-- Shared client helpers for all gmc_* resources.
-- Include with:  client_scripts { '@gmc_basics/util.lua', ... }
GMC = GMC or {}

-- Load a model, re-requesting until it arrives. On the slow drive GTA can
-- drop a single request (that bug caused the character-select black screen).
function GMC.loadModel(model, timeoutMs)
    if type(model) == 'string' then model = joaat(model) end
    if not IsModelInCdimage(model) then
        print(('[%s] model %s does not exist'):format(GetCurrentResourceName(), model))
        return false
    end
    local t0 = GetGameTimer()
    RequestModel(model)
    while not HasModelLoaded(model) do
        Wait(200)
        RequestModel(model)
        if GetGameTimer() - t0 > (timeoutMs or 30000) then
            print(('[%s] model %s failed to load'):format(GetCurrentResourceName(), model))
            return false
        end
    end
    return true
end

function GMC.loadAnimDict(dict)
    local t0 = GetGameTimer()
    RequestAnimDict(dict)
    while not HasAnimDictLoaded(dict) do
        Wait(100)
        RequestAnimDict(dict)
        if GetGameTimer() - t0 > 10000 then return false end
    end
    return true
end

-- Ground height at x,y (falls back to z if collision isn't loaded).
function GMC.groundZ(x, y, z)
    RequestCollisionAtCoord(x, y, z)
    for _ = 1, 20 do
        local found, gz = GetGroundZFor_3dCoord(x, y, z + 5.0, false)
        if found then return gz end
        Wait(50)
    end
    return z
end

-- Nearest drivable road spot to a position: returns vector3, heading.
function GMC.roadNode(pos)
    local ok, node, heading = GetClosestVehicleNodeWithHeading(pos.x, pos.y, pos.z, 1, 3.0, 0)
    if ok then return node, heading end
    return pos, 0.0
end

-- A random road spot between minDist and maxDist meters from `from`.
function GMC.randomRoadSpot(from, minDist, maxDist)
    for _ = 1, 25 do
        local angle = math.random() * 2.0 * math.pi
        local dist = minDist + math.random() * (maxDist - minDist)
        local p = vector3(from.x + math.cos(angle) * dist, from.y + math.sin(angle) * dist, from.z)
        local node, heading = GMC.roadNode(p)
        local d = #(node - from)
        if d >= minDist * 0.7 and d <= maxDist * 1.3 and node.z > -5.0 then
            return node, heading
        end
    end
    return GMC.roadNode(from + vector3(minDist, 0.0, 0.0))
end

-- Spawn a networked vehicle on the road nearest to `pos`.
function GMC.spawnVehicleOnRoad(model, pos, plate)
    if not GMC.loadModel(model) then return nil end
    local node, heading = GMC.roadNode(pos)
    local veh = CreateVehicle(model, node.x, node.y, node.z + 0.5, heading, true, false)
    SetVehicleOnGroundProperly(veh)
    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleHasBeenOwnedByPlayer(veh, true)
    if plate then SetVehicleNumberPlateText(veh, plate) end
    SetModelAsNoLongerNeeded(model)
    return veh
end

function GMC.blip(coords, sprite, colour, label, route)
    local b = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(b, sprite or 1)
    SetBlipColour(b, colour or 5)
    -- `route` is ignored on purpose: the player sets their own GPS routes (phone presets stay).
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label or '')
    EndTextCommandSetBlipName(b)
    return b
end

function GMC.removeBlip(b) if b and DoesBlipExist(b) then RemoveBlip(b) end end

-- Messages and prompts are drawn big by gmc_basics (see its client.lua).
function GMC.notify(title, text, kind, ms)
    TriggerEvent('gmc_basics:notify', { title = title, description = text, type = kind or 'inform', duration = ms or 7000 })
end
if lib then
    lib.notify = function(d) TriggerEvent('gmc_basics:notify', d) end
    lib.showTextUI = function(text) TriggerEvent('gmc_basics:prompt', GetCurrentResourceName(), text) end
    lib.hideTextUI = function() TriggerEvent('gmc_basics:prompt', GetCurrentResourceName(), nil) end
end

-- One on-screen prompt per resource. Only hides text this resource showed,
-- so different gmc_* resources don't keep hiding each other's prompts.
local shownText = nil
function GMC.prompt(text)
    if text == shownText then return end
    shownText = text
    TriggerEvent('gmc_basics:prompt', GetCurrentResourceName(), text)
end

function GMC.gameTime() return GlobalState.gmcTime end

function GMC.isNight(t)
    t = t or GMC.gameTime()
    return t ~= nil and (t.hour >= 20 or t.hour < 5)
end

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and shownText then lib.hideTextUI() end
end)

-- ===========================================================================
-- CONTROLLER SUPPORT (2026-12-03): the player uses an Xbox controller only.
-- ox_lib's context menus / alert & input dialogs are mouse windows, so in every
-- resource that loads this file they are swapped for D-pad menus (up/down,
-- A = select, B = back) and GTA's on-screen keyboard. Interact = D-pad Right
-- (control 51, E on keyboard). Prompt text shows the right button.
-- ===========================================================================
GMC.KEY = 51

local function usingPad() return not IsUsingKeyboard(0) end

function GMC.buttonText(text)
    if type(text) ~= 'string' then return text end
    if usingPad() then
        text = text:gsub('%[G%]', '[D-pad Right]'):gsub('%[E%]', '[D-pad Right]')
        text = text:gsub('%[X%]', '[D-pad Down]'):gsub('%[Z%]', '[D-pad Down]')
    else
        text = text:gsub('%[G%]', '[E]'):gsub('%[X%]', '[Z]')
    end
    return text
end

local realShowTextUI = lib.showTextUI
lib.showTextUI = function(text, opts) return realShowTextUI(GMC.buttonText(text), opts) end

local function plain(s) return (tostring(s or ''):gsub('%*%*', ''):gsub('\n\n', '\n')) end

-- Native D-pad menu ----------------------------------------------------------
-- Drawn with GTA's own text/box drawing and driven by game controls, so it
-- works on a controller (D-pad up/down, A select, B back) and on a keyboard
-- (arrows, Enter, Backspace). NO NUI focus: nothing can trap the input.
local menu = nil -- { title, items = {{label, description, disabled}}, index, top, onSelect, onBack }
local MAX_ROWS = 10
local BLOCK = { 172, 173, 174, 175, 176, 177, 27, 47, 48, 51, 24, 25, 37, 44, 45, 140, 141, 142, 143, 80, 81, 82, 85, 99, 100 } -- pause (Start/Esc) is never blocked

function GMC.isMenuOpen() return menu ~= nil end

-- 'STRING' shows only one text piece; long text goes in 90-character pieces through
-- CELL_EMAIL_BCON, which shows them all (otherwise anything past 90 characters is cut off)
local function textEntry(text) return #tostring(text or '') > 90 and 'CELL_EMAIL_BCON' or 'STRING' end
local function addLongText(text)
    text = tostring(text or '')
    for i = 1, #text, 90 do AddTextComponentSubstringPlayerName(text:sub(i, i + 89)) end
end

local function drawText(text, x, y, scale, r, g, b, wrapTo, centre)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextColour(r, g, b, 255)
    SetTextDropshadow(0, 0, 0, 0, 255)
    if wrapTo then SetTextWrap(x, wrapTo) end
    if centre then SetTextCentre(true) end
    BeginTextCommandDisplayText(textEntry(text))
    addLongText(text)
    EndTextCommandDisplayText(x, y)
end

local function lineCount(text, x, y, scale, wrapTo)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextWrap(x, wrapTo)
    BeginTextCommandLineCount(textEntry(text))
    addLongText(text)
    return EndTextCommandLineCount(x, y)
end

local function closeMenu() menu = nil end

local function drawMenu()
    local X, W, Y = 0.02, 0.26, 0.05
    local rowH = 0.034
    -- title
    DrawRect(X + W / 2, Y + 0.022, W, 0.044, 20, 20, 20, 235)
    drawText(menu.title, X + 0.008, Y + 0.006, 0.55, 230, 180, 60)
    local y = Y + 0.044
    local n = #menu.items
    if menu.index < menu.top then menu.top = menu.index end
    if menu.index >= menu.top + MAX_ROWS then menu.top = menu.index - MAX_ROWS + 1 end
    for i = menu.top, math.min(n, menu.top + MAX_ROWS - 1) do
        local it = menu.items[i]
        local sel = i == menu.index
        DrawRect(X + W / 2, y + rowH / 2, W, rowH, sel and 230 or 0, sel and 180 or 0, sel and 60 or 0, sel and 230 or 190)
        local c = it.disabled and 140 or (sel and 10 or 240)
        drawText(it.label, X + 0.008, y + 0.004, 0.4, c, c, c)
        y = y + rowH
    end
    -- footer: position + hint
    DrawRect(X + W / 2, y + 0.014, W, 0.028, 20, 20, 20, 235)
    drawText(('%d / %d      A select    B back'):format(menu.index, n), X + 0.008, y + 0.003, 0.33, 200, 200, 200)
    y = y + 0.032
    -- description of the selected item
    local desc = menu.items[menu.index] and menu.items[menu.index].description
    if desc and desc ~= '' then
        local lines = lineCount(desc, X + 0.008, y + 0.006, 0.36, X + W - 0.008)
        local h = lines * 0.026 + 0.014
        DrawRect(X + W / 2, y + h / 2, W, h, 0, 0, 0, 200)
        drawText(desc, X + 0.008, y + 0.006, 0.36, 240, 240, 240, X + W - 0.008)
    end
end

CreateThread(function()
    while true do
        if menu then
            for _, c in ipairs(BLOCK) do DisableControlAction(0, c, true) end
            drawMenu()
            -- let the opener show what's highlighted (e.g. mark the bike in the world)
            if menu.onHover then
                local ok, err = pcall(menu.onHover, menu.index)
                if not ok then print('[gmc_basics] menu hover error: ' .. tostring(err)) menu.onHover = nil end
            end
            local n = #menu.items
            if IsDisabledControlJustPressed(0, 172) then -- up
                menu.index = menu.index > 1 and menu.index - 1 or n
                PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
            elseif IsDisabledControlJustPressed(0, 173) then -- down
                menu.index = menu.index < n and menu.index + 1 or 1
                PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
            elseif IsDisabledControlJustPressed(0, 176) then -- A / Enter
                local m, idx = menu, menu.index
                if not (m.items[idx] and m.items[idx].disabled) then
                    PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                    closeMenu()
                    CreateThread(function() m.onSelect(idx) end)
                end
            elseif IsDisabledControlJustPressed(0, 177) then -- B / Backspace
                local m = menu
                PlaySoundFrontend(-1, 'BACK', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                closeMenu()
                if m.onBack then CreateThread(m.onBack) end
            end
            Wait(0)
        else
            Wait(100)
        end
    end
end)

-- items: { {label=, description=, disabled=} }; onSelect(index); onBack(); onHover(index) every frame
function GMC.openMenu(title, items, onSelect, onBack, onHover)
    if #items == 0 then items = { { label = '(nothing here)' } } end
    menu = { title = title or '', items = items, index = 1, top = 1, onSelect = onSelect or function() end, onBack = onBack, onHover = onHover }
    -- don't let the button that opened it also count as a press in the menu
    for _ = 1, 2 do Wait(0) end
end

-- Context menus -> native D-pad menus
local contexts = {}
local openId = nil

lib.registerContext = function(data)
    if data.id then contexts[data.id] = data
    else for _, d in pairs(data) do contexts[d.id] = d end end
end

lib.showContext = function(id)
    local d = contexts[id]
    if not d then return end
    local items, map = {}, {}
    for _, o in ipairs(d.options or {}) do
        local label = o.title or ''
        if o.arrow or o.menu then label = label .. '  >' end
        items[#items + 1] = { label = label, description = o.description and plain(o.description) or nil, disabled = o.disabled }
        map[#items] = o
    end
    openId = id
    CreateThread(function()
        GMC.openMenu(d.title, items, function(idx)
            openId = nil
            local o = map[idx]
            if not o then return end
            if o.onSelect then o.onSelect(o.args)
            elseif o.menu then lib.showContext(o.menu)
            elseif o.event then TriggerEvent(o.event, o.args)
            elseif o.serverEvent then TriggerServerEvent(o.serverEvent, o.args) end
        end, function()
            openId = nil
            if d.menu and contexts[d.menu] then lib.showContext(d.menu)
            elseif d.onExit then d.onExit() end
        end, function(idx)
            -- GMC extra: an option's onHover(args) runs every frame while it's highlighted
            local o = map[idx]
            if o and o.onHover then o.onHover(o.args) end
        end)
    end)
end

lib.hideContext = function() closeMenu() openId = nil end
lib.getOpenContextMenu = function() return openId end

-- Pick one option with the D-pad; returns the option's value or nil (B pressed).
function GMC.choose(title, choices, description)
    local p = promise.new()
    local items = {}
    for i, c in ipairs(choices) do items[i] = { label = c.label, description = c.description or description } end
    GMC.openMenu(title, items, function(idx) p:resolve(choices[idx] and choices[idx].value) end, function() p:resolve(nil) end)
    return Citizen.Await(p)
end

-- Alert dialogs -> D-pad menu with the text under the buttons
lib.alertDialog = function(data)
    local text = plain(data.content)
    local labels = data.labels or {}
    local choices = { { label = labels.confirm or (data.cancel and 'Confirm' or 'OK'), value = 'confirm' } }
    if data.cancel then choices[2] = { label = labels.cancel or 'Cancel', value = 'cancel' } end
    return GMC.choose(data.header or '', choices, text) or 'cancel'
end

-- Text entry with GTA's on-screen keyboard (works with the controller)
function GMC.keyboard(label, default, maxLen)
    AddTextEntry('GMC_OSK', label or 'Enter text')
    DisplayOnscreenKeyboard(1, 'GMC_OSK', '', default or '', '', '', '', maxLen or 30)
    while UpdateOnscreenKeyboard() == 0 do
        DisableAllControlActions(0)
        Wait(0)
    end
    if UpdateOnscreenKeyboard() ~= 1 then return nil end
    return GetOnscreenKeyboardResult()
end

-- Input dialogs -> one step per field
lib.inputDialog = function(heading, rows)
    local out = {}
    for i, row in ipairs(rows or {}) do
        if type(row) == 'string' then row = { type = 'input', label = row } end
        local label = (heading and (heading .. ': ') or '') .. (row.label or '')
        if row.type == 'select' then
            local choices = {}
            for _, o in ipairs(row.options or {}) do choices[#choices + 1] = { label = o.label or tostring(o.value), value = o.value } end
            local v = GMC.choose(label, choices, row.description)
            if v == nil then return nil end
            out[i] = v
        elseif row.type == 'checkbox' then
            out[i] = GMC.choose(label, { { label = 'Yes', value = true }, { label = 'No', value = false } }) or false
        else
            local text = GMC.keyboard(label, row.default and tostring(row.default) or '', row.type == 'number' and 12 or (row.max or 30))
            if text == nil then return nil end
            if row.type == 'number' then
                local n = tonumber(text)
                if not n then return nil end
                if row.min and n < row.min then n = row.min end
                if row.max and n > row.max then n = row.max end
                out[i] = n
            else
                if row.required and text == '' then return nil end
                out[i] = text
            end
        end
    end
    return out
end
