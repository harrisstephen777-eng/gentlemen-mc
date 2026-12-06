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

-- (2026-12-06) Does walking straight from a to b take you across a road? People we
-- send walking up to the player are only picked from his side of the street.
function GMC.crossesRoad(a, b)
    local d = #(vector2(b.x, b.y) - vector2(a.x, a.y))
    if d < 0.5 then return false end
    for t = 0.0, d, 1.0 do
        local k = t / d
        local x, y, z = a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, a.z + (b.z - a.z) * k
        if IsPointOnRoad(x, y, z, 0) then return true end
    end
    return false
end

-- (2026-12-06) The curb next to `target`: the edge of the nearest road on the side
-- facing target (one step in from the pavement), with the road's heading.
function GMC.curbSpot(target)
    local node, heading = GMC.roadNode(target)
    local dx, dy = target.x - node.x, target.y - node.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1.0 then -- standing on the road: go out sideways to the nearest edge
        local r = math.rad(heading)
        dx, dy, len = math.cos(r), math.sin(r), 1.0
    end
    dx, dy = dx / len, dy / len
    for t = 0.5, 25.0, 0.5 do
        local x, y = node.x + dx * t, node.y + dy * t
        if not IsPointOnRoad(x, y, node.z + 0.3, 0) then
            local back = math.max(0.0, t - 1.3)
            return vector3(node.x + dx * back, node.y + dy * back, node.z), heading
        end
    end
    return node, heading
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
-- A = select, B = back) and GTA's on-screen keyboard. Interact = A
-- (control 51, E on keyboard). Prompt text shows the right button.
-- ===========================================================================
GMC.KEY = 51

-- INTERACT BUTTON (2026-12-06, user: "make it like GTA controller configuration"): talking,
-- buying, picking things up is one FiveM key mapping, "Interact", rebindable in GTA's
-- Settings > Key Bindings > FiveM. Default controller A, keyboard E. A (control 51)
-- no longer interacts: every check of control 51 in our scripts now means "Interact was
-- pressed" (gmc_basics/client.lua fires it, skipping presses that went to a menu).
local interactAt, interactUsed = 0, 0
AddEventHandler('gmc_basics:interact', function() interactAt = GetGameTimer() end)
local function interactFired()
    if interactAt > interactUsed and GetGameTimer() - interactAt < 350 then interactUsed = interactAt return true end
    return false
end
local nativeJR, nativeJP = IsControlJustReleased, IsControlJustPressed
IsControlJustReleased = function(pad, control) if control == 51 then return interactFired() end return nativeJR(pad, control) end
IsControlJustPressed = function(pad, control) if control == 51 then return interactFired() end return nativeJP(pad, control) end
GMC.interactPressed = interactFired

local function usingPad() return not IsUsingKeyboard(0) end

function GMC.buttonText(text)
    if type(text) ~= 'string' then return text end
    if usingPad() then
        text = text:gsub('%[G%]', '[A]'):gsub('%[E%]', '[A]')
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
local MAX_ROWS = 8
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

local function closeMenu() menu = nil TriggerEvent('gmc_basics:menuState', GetCurrentResourceName(), false) end

-- sizes: the menu is read from the couch on a TV, so it is drawn big
local MS = { W = 0.36, title = 0.74, titleH = 0.060, rowH = 0.050, label = 0.58, foot = 0.46, footH = 0.040,
    desc = 0.52, descLine = 0.0375, pad = 0.010 }

local function drawMenu()
    local X, W, Y = 0.02, MS.W, 0.04
    local rowH = MS.rowH
    -- title
    DrawRect(X + W / 2, Y + MS.titleH / 2, W, MS.titleH, 20, 20, 20, 235)
    drawText(menu.title, X + MS.pad, Y + 0.006, MS.title, 230, 180, 60)
    local y = Y + MS.titleH
    local n = #menu.items
    if menu.index < menu.top then menu.top = menu.index end
    if menu.index >= menu.top + MAX_ROWS then menu.top = menu.index - MAX_ROWS + 1 end
    for i = menu.top, math.min(n, menu.top + MAX_ROWS - 1) do
        local it = menu.items[i]
        local sel = i == menu.index
        DrawRect(X + W / 2, y + rowH / 2, W, rowH, sel and 230 or 0, sel and 180 or 0, sel and 60 or 0, sel and 230 or 190)
        local c = it.disabled and 140 or (sel and 10 or 240)
        drawText(it.label, X + MS.pad, y + 0.006, MS.label, c, c, c)
        y = y + rowH
    end
    -- footer: position + hint
    DrawRect(X + W / 2, y + MS.footH / 2, W, MS.footH, 20, 20, 20, 235)
    drawText(('%d / %d      A select    B back'):format(menu.index, n), X + MS.pad, y + 0.005, MS.foot, 200, 200, 200)
    y = y + MS.footH + 0.004
    -- description of the selected item
    local desc = menu.items[menu.index] and menu.items[menu.index].description
    if desc and desc ~= '' then
        local lines = lineCount(desc, X + MS.pad, y + 0.008, MS.desc, X + W - MS.pad)
        local h = lines * MS.descLine + 0.018
        DrawRect(X + W / 2, y + h / 2, W, h, 0, 0, 0, 215)
        drawText(desc, X + MS.pad, y + 0.008, MS.desc, 245, 245, 245, X + W - MS.pad)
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
    TriggerEvent('gmc_basics:menuState', GetCurrentResourceName(), true)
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
-- Text entry with the controller (2026-12-05): GTA's own text box only takes a real
-- keyboard on PC, so this is a letter grid. D-pad moves, A types the letter, B deletes
-- (B on an empty line backs out), X adds a space, Start / the DONE key finishes.
local PAD_KEYS = {
    { 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J' },
    { 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'S', 'T' },
    { 'U', 'V', 'W', 'X', 'Y', 'Z', '1', '2', '3', '4' },
    { '5', '6', '7', '8', '9', '0', '-', "'", '&', '.' },
    { 'SPACE', 'DEL', 'Aa', 'DONE' },
}
local function padText(x, y, scale, text, r, g, b, centre)
    SetTextFont(4) SetTextScale(0.0, scale) SetTextColour(r or 255, g or 255, b or 255, 255)
    if centre then SetTextCentre(true) end
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x, y)
end

function GMC.keyboard(label, default, maxLen)
    maxLen = maxLen or 30
    local text = default or ''
    local row, col, lower = 1, 1, false
    local W, H = 0.044, 0.062
    local x0, y0 = 0.5 - (10 * W) / 2, 0.36
    local result = nil
    local done = false
    while not done do
        DisableAllControlActions(0)
        -- moves (D-pad / left stick)
        if IsDisabledControlJustPressed(0, 172) then row = row > 1 and row - 1 or #PAD_KEYS end
        if IsDisabledControlJustPressed(0, 173) then row = row < #PAD_KEYS and row + 1 or 1 end
        if IsDisabledControlJustPressed(0, 174) then col = col - 1 end
        if IsDisabledControlJustPressed(0, 175) then col = col + 1 end
        local n = #PAD_KEYS[row]
        if col < 1 then col = n elseif col > n then col = 1 end
        local key = PAD_KEYS[row][col]
        local function add(ch) if #text < maxLen then text = text .. ch end end
        if IsDisabledControlJustPressed(0, 201) or IsDisabledControlJustPressed(0, 191) then -- A
            if key == 'SPACE' then add(' ')
            elseif key == 'DEL' then text = text:sub(1, -2)
            elseif key == 'Aa' then lower = not lower
            elseif key == 'DONE' then result, done = text, true
            else add(lower and key:lower() or key) end
            PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        elseif IsDisabledControlJustPressed(0, 202) or IsDisabledControlJustPressed(0, 194) then -- B
            if text == '' then result, done = nil, true else text = text:sub(1, -2) end
            PlaySoundFrontend(-1, 'BACK', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        elseif IsDisabledControlJustPressed(0, 203) then add(' ') -- X
        elseif IsDisabledControlJustPressed(0, 199) or IsDisabledControlJustPressed(0, 200) then result, done = text, true -- Start
        end
        -- draw
        DrawRect(0.5, 0.52, 10 * W + 0.04, 0.50, 10, 10, 14, 235)
        padText(0.5, 0.285, 0.62, label or 'Type it in', 255, 215, 120, true)
        DrawRect(0.5, 0.335, 10 * W, 0.045, 255, 255, 255, 30)
        padText(0.5, 0.315, 0.7, text .. ((GetGameTimer() // 500) % 2 == 0 and '_' or ' '), 255, 255, 255, true)
        for r, keys in ipairs(PAD_KEYS) do
            local wide = #keys < 10
            local kw = wide and (10 * W) / #keys or W
            for c, k in ipairs(keys) do
                local cx = x0 + (c - 0.5) * kw
                local cy = y0 + (r - 0.5) * H + 0.03
                local sel = r == row and c == col
                DrawRect(cx, cy, kw - 0.004, H - 0.008, sel and 255 or 45, sel and 200 or 45, sel and 60 or 52, 255)
                local shown = k
                if #k == 1 and lower then shown = k:lower() end
                padText(cx, cy - 0.019, 0.55, shown, sel and 20 or 255, sel and 20 or 255, sel and 20 or 255, true)
            end
        end
        padText(0.5, y0 + #PAD_KEYS * H + 0.045, 0.42, 'D-pad: move    A: type    B: delete    X: space    Start: done', 200, 200, 200, true)
        Wait(0)
    end
    Wait(150)
    if result then result = result:gsub('^%s+', ''):gsub('%s+$', '') end
    return result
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

-- ===========================================================================
-- FIGHT BACK (2026-12-05): gang and club members stand up for each other.
-- GMC.fighter(ped, crew, opts) marks a ped. Hit one (or keep a gun pointed at one)
-- and every one of that crew close by comes at you. Throw punches and it's a fist
-- fight; pull a gun and they pull theirs.
-- opts: weapon (what they carry), mortal (false keeps them unkillable),
--       onProvoke(crew, why) once per fight, onKilled(ped) when you drop one.
-- ===========================================================================
local fighters = {}   -- ped -> { crew, opts, fists, dead }
local angryAt = {}    -- crew -> game timer when it started

function GMC.fighter(ped, crew, opts) if ped and ped ~= 0 then fighters[ped] = { crew = crew, opts = opts or {} } end end
function GMC.crewAngry(crew) return angryAt[crew] ~= nil end
-- knocked out, or came to and ran: leave them be
function GMC.isDown(ped) local f = fighters[ped] return f ~= nil and (f.ko ~= nil or f.fled == true) end

local function gunOut(me)
    local w = GetSelectedPedWeapon(me)
    return w ~= `WEAPON_UNARMED` and GetWeapontypeGroup(w) ~= `GROUP_MELEE`
end

local function provoke(crew, why)
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    local armed = gunOut(me)
    local first = not angryAt[crew]
    angryAt[crew] = GetGameTimer()
    local opts
    for ped, f in pairs(fighters) do
        if f.crew == crew and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) and not f.ko and not f.fled and #(GetEntityCoords(ped) - p) < 45.0 then
            opts = opts or f.opts
            if f.opts.mortal ~= false then SetEntityInvincible(ped, false) end
            FreezeEntityPosition(ped, false)
            SetBlockingOfNonTemporaryEvents(ped, false)
            SetPedFleeAttributes(ped, 0, false)
            SetPedCombatAttributes(ped, 46, true)
            if not armed and not f.started then
                f.fists = true                       -- you threw a punch: fists, until you pull a gun
                RemoveAllPedWeapons(ped, true)
            elseif armed and f.fists then
                f.fists = false
                GiveWeaponToPed(ped, f.opts.weapon or `WEAPON_PISTOL`, 150, false, true)
            elseif armed and not f.started then
                GiveWeaponToPed(ped, f.opts.weapon or `WEAPON_PISTOL`, 150, false, true)
            end
            f.started = true
            ClearPedTasks(ped)
            TaskCombatPed(ped, me, 0, 16)
        end
    end
    if first and opts and opts.onProvoke then CreateThread(function() opts.onProvoke(crew, why) end) end
end
GMC.provoke = provoke

-- FIST FIGHTS DON'T KILL (2026-12-05): beaten with fists, they're knocked out instead.
-- When they come to, they run. Knocked out or dead, you can go through their pockets.
local KO_AT = 150 -- peds die at 100; a beating stops here
local WEAPON_NAMES = {
    [`WEAPON_PISTOL`] = 'WEAPON_PISTOL', [`WEAPON_MICROSMG`] = 'WEAPON_MICROSMG', [`WEAPON_SAWNOFFSHOTGUN`] = 'WEAPON_SAWNOFFSHOTGUN',
    [`WEAPON_PUMPSHOTGUN`] = 'WEAPON_PUMPSHOTGUN', [`WEAPON_SMG`] = 'WEAPON_SMG',
}

local function knockOut(ped, f)
    f.ko = GetGameTimer() + math.random(15000, 30000)
    SetEntityHealth(ped, KO_AT + 10)
    SetEntityInvincible(ped, true) -- fists can't finish them; a gun can (below)
    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasksImmediately(ped)
    SetPedToRagdoll(ped, 6000, 6000, 0, false, false, false)
end

local function wakeUp(ped, f)
    f.ko, f.fled = nil, true
    SetEntityInvincible(ped, false)
    ClearPedTasksImmediately(ped)
    SetPedKeepTask(ped, true)
    TaskSmartFleePed(ped, PlayerPedId(), 300.0, -1, false, false)
    PlayAmbientSpeech1(ped, 'GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
    SetTimeout(60000, function() if DoesEntityExist(ped) then SetPedAsNoLongerNeeded(ped) end end)
end

local lootShown = false
local function loot(ped, f)
    f.looted = true
    local me = PlayerPedId()
    TaskTurnPedToFaceEntity(me, ped, 700)
    Wait(600)
    if GMC.loadAnimDict and GMC.loadAnimDict('pickup_object') then
        TaskPlayAnim(me, 'pickup_object', 'pickup_low', 8.0, -8.0, 1200, 0, 0, false, false, false)
    end
    Wait(1200)
    local ok, msg = lib.callback.await('gmc_basics:loot', false, WEAPON_NAMES[f.opts.weapon or 0])
    if ok then
        RemoveAllPedWeapons(ped, true)
        GMC.notify('Took it', ('You went through their pockets: %s.'):format(msg), 'success')
    elseif msg then
        GMC.notify('Not now', msg, 'error')
    end
end

CreateThread(function()
    local aimSince, aimCrew = nil, nil
    while true do
        local sleep = 1000
        if next(fighters) then
            sleep = 150
            local me = PlayerPedId()
            local p = GetEntityCoords(me)
            local armed = gunOut(me)
            local carHit = IsPedInAnyVehicle(me, false) and not armed -- bumping somebody with the bike isn't a fight
            for ped, f in pairs(fighters) do
                if not DoesEntityExist(ped) then
                    fighters[ped] = nil
                else
                    -- a real punch, swing or shot from you (being jostled in a crowd doesn't count)
                    if HasEntityBeenDamagedByEntity(ped, me, true) then
                        local byWeapon = HasEntityBeenDamagedByWeapon(ped, 0, 2) or HasEntityBeenDamagedByWeapon(ped, 0, 1)
                        ClearEntityLastDamageEntity(ped)
                        ClearEntityLastWeaponDamage(ped)
                        if byWeapon and not carHit then provoke(f.crew, 'hit') end
                    end
                    if IsPedDeadOrDying(ped, true) then
                        if not f.dead then
                            f.dead = true
                            if GetPedSourceOfDeath(ped) == me then
                                if angryAt[f.crew] == nil then provoke(f.crew, 'killed') end
                                if f.opts.onKilled then local cb = f.opts.onKilled CreateThread(function() cb(ped) end) end
                            end
                        end
                    elseif f.ko then
                        -- down and out; a gun can still finish them
                        if armed and f.opts.mortal ~= false then SetEntityInvincible(ped, false) end
                        if GetGameTimer() > f.ko then wakeUp(ped, f)
                        elseif not IsPedRagdoll(ped) then SetPedToRagdoll(ped, 5000, 5000, 0, false, false, false) end
                    elseif f.started and f.fists and not f.fled and GetEntityHealth(ped) < KO_AT then
                        knockOut(ped, f)
                    elseif f.started and f.fists and armed then
                        provoke(f.crew, 'gun') -- you pulled a gun in a fist fight: now they do too
                    end
                    if f.dead == true and f.byMe == nil then f.byMe = GetPedSourceOfDeath(ped) == me end
                end
            end
            -- standing over somebody who came at you and lost: go through their pockets
            local near, nf = nil, nil
            if not IsPedInAnyVehicle(me, false) and not IsEntityDead(me) and not (GMC.isMenuOpen and GMC.isMenuOpen()) then
                for ped, f in pairs(fighters) do
                    if not f.looted and (f.ko or (f.dead and f.byMe)) and DoesEntityExist(ped) and #(GetEntityCoords(ped) - p) < 1.8 then near, nf = ped, f break end
                end
            end
            if near then
                sleep = 0
                if not lootShown then GMC.prompt('[X / E] Take their money and gun') lootShown = true end
                if IsControlJustReleased(0, 51) then
                    GMC.prompt(nil) lootShown = false
                    loot(near, nf)
                end
            elseif lootShown then
                GMC.prompt(nil) lootShown = false
            end
            -- a gun held on one of them: they give you a second, then come at you
            local ok, target = GetEntityPlayerIsFreeAimingAt(PlayerId())
            local tf = ok and target and fighters[target]
            if tf and armed and not angryAt[tf.crew] then
                if aimCrew ~= tf.crew then aimSince, aimCrew = GetGameTimer(), tf.crew end
                if GetGameTimer() - aimSince > 2500 then provoke(tf.crew, 'aim') aimSince, aimCrew = nil, nil end
            else
                aimSince, aimCrew = nil, nil
            end
            -- it's over when you're dead or long gone
            for crew in pairs(angryAt) do
                local near = false
                for ped, f in pairs(fighters) do
                    if f.crew == crew and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) and #(GetEntityCoords(ped) - p) < 150.0 then near = true break end
                end
                if IsEntityDead(me) or not near then
                    angryAt[crew] = nil
                    for ped, f in pairs(fighters) do
                        if f.crew == crew and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) and not f.ko and not f.fled then
                            f.started, f.fists = nil, nil
                            ClearPedTasks(ped)
                            GiveWeaponToPed(ped, f.opts.weapon or `WEAPON_PISTOL`, 150, false, false)
                            SetCurrentPedWeapon(ped, `WEAPON_UNARMED`, true)
                            if f.opts.mortal == false then SetEntityInvincible(ped, true) end
                        end
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

-- GMC.findLot (2026-12-06): measure, in game, a flat open lot off the road with a real
-- building wall next to it (for a door). Nothing hand-placed: only what the rays hit.
-- opts = { zone = 'CODE', box = {x1,x2,y1,y2}, near = vector3, radius = 140, step = 8,
--          vehicle = true (a road within 40 m, for driving in), avoid = { vector3... } (45 m) }
-- Runs in a thread (it yields). Returns { lot = vector3, door = vector4 } or nil.
if IsDuplicityVersion and not IsDuplicityVersion() then
    local function fl_ray(a, b, flags)
        local h = StartExpensiveSynchronousShapeTestLosProbe(a.x, a.y, a.z, b.x, b.y, b.z, flags or 1, PlayerPedId(), 0)
        local _, hit, pos, normal, ent = GetShapeTestResult(h)
        return (hit == true or hit == 1), pos, normal, ent
    end
    local function fl_ground(x, y, z)
        local ok, gz = GetGroundZFor_3dCoord(x, y, z + 8.0, false)
        return ok, gz
    end
    local function fl_door(x, y, gz)
        local best, bd
        for a = 0, 345, 15 do
            local r = math.rad(a)
            local from = vector3(x, y, gz + 1.2)
            local hit, pos, n, ent = fl_ray(from, vector3(x + math.cos(r) * 30.0, y + math.sin(r) * 30.0, gz + 1.2), 1)
            if hit and ent == 0 and math.abs(n.z) < 0.3 then
                local d = #(vector2(pos.x, pos.y) - vector2(x, y))
                if d > 6.0 and (not bd or d < bd) then
                    -- a building, not a fence: the same wall is still there 3.5 m up
                    local hi = vector3(x, y, gz + 4.7)
                    local hit2, pos2 = fl_ray(hi, vector3(x + math.cos(r) * 30.0, y + math.sin(r) * 30.0, gz + 4.7), 1)
                    if hit2 and math.abs(#(vector2(pos2.x, pos2.y) - vector2(x, y)) - d) < 1.0 then
                        local dx, dy = pos.x + n.x * 0.9, pos.y + n.y * 0.9
                        local ok, dz = fl_ground(dx, dy, gz)
                        if ok and math.abs(dz - gz) < 1.5 and not IsPointOnRoad(dx, dy, dz, 0) then
                            best, bd = vector4(dx, dy, dz + 1.0, GetHeadingFromVector_2d(-n.x, -n.y)), d
                        end
                    end
                end
            end
        end
        return best, bd
    end
    -- GMC.findBuildingDoor(anchor): the street-level door of the building that holds the
    -- point 'anchor' (an apartment up in a tower, a house on a hill). Walks out from the
    -- anchor in rings, finds open ground at street level, and fires a ray back at the
    -- building: the first real wall it hits (still there 3.5 m up) gets the door, 0.9 m out.
    -- Collision has to be loaded (the player within ~150 m). Returns vector4 or nil.
    function GMC.findBuildingDoor(anchor)
        local okN, node = GetClosestVehicleNode(anchor.x, anchor.y, anchor.z, 1, 3.0, 0)
        local refZ = okN and node.z or anchor.z
        -- a house on a hill: its floor is close to its road; a tower: the street is far below
        if anchor.z - refZ < 6.0 then refZ = math.max(refZ, anchor.z - 2.0) end
        for r = 4.0, 70.0, 2.0 do
            for a = 0, 350, 10 do
                local ang = math.rad(a)
                local x, y = anchor.x + math.cos(ang) * r, anchor.y + math.sin(ang) * r
                local ok, gz = GetGroundZFor_3dCoord(x, y, refZ + 4.0, false)
                if ok and math.abs(gz - refZ) < 4.0 and not IsPointOnRoad(x, y, gz, 0) and GetInteriorAtCoords(x, y, gz + 1.0) == 0 then
                    local from = vector3(x, y, gz + 1.2)
                    local to = vector3(anchor.x, anchor.y, gz + 1.2)
                    local hit, pos, n, ent = fl_ray(from, to, 1)
                    local d = hit and #(vector2(pos.x, pos.y) - vector2(x, y)) or nil
                    if hit and ent == 0 and math.abs(n.z) < 0.3 and d > 0.8 then
                        local hit2, pos2 = fl_ray(vector3(x, y, gz + 4.7), vector3(anchor.x, anchor.y, gz + 4.7), 1)
                        if hit2 and math.abs(#(vector2(pos2.x, pos2.y) - vector2(x, y)) - d) < 1.5 then
                            local dx, dy = pos.x + n.x * 0.9, pos.y + n.y * 0.9
                            local ok2, dz = GetGroundZFor_3dCoord(dx, dy, gz + 2.0, false)
                            if ok2 and math.abs(dz - gz) < 1.0 then
                                return vector4(dx, dy, dz + 1.0, GetHeadingFromVector_2d(-n.x, -n.y))
                            end
                        end
                    end
                end
            end
            Wait(0)
        end
        return nil
    end

    function GMC.findLot(opts)
        local b, step = opts.box, opts.step or 8.0
        local near, radius = opts.near, opts.radius or 140.0
        local best, bestScore
        for x = math.max(b.x1, near.x - radius), math.min(b.x2, near.x + radius), step do
            for y = math.max(b.y1, near.y - radius), math.min(b.y2, near.y + radius), step do
                if (not opts.zone or GetNameOfZone(x, y, 30.0) == opts.zone) then
                    local ok, gz = fl_ground(x, y, near.z + 40.0)
                    local far = true
                    for _, a in ipairs(opts.avoid or {}) do if #(vector2(a.x, a.y) - vector2(x, y)) < 45.0 then far = false break end end
                    if ok and far and math.abs(gz - near.z) < 25.0 and not IsPointOnRoad(x, y, gz, 0) and GetInteriorAtCoords(x, y, gz + 1.0) == 0 then
                        local okN, node = GetClosestVehicleNode(x, y, gz, 1, 3.0, 0)
                        local nd = okN and #(vector2(node.x, node.y) - vector2(x, y)) or 999
                        if okN and math.abs(node.z - gz) < 4.0 and (not opts.vehicle or nd < 40.0) then
                            local good, open = true, 0
                            for a = 0, 315, 45 do
                                local r = math.rad(a)
                                local cx, cy = math.cos(r), math.sin(r)
                                for _, d in ipairs({ 4.0, 7.0 }) do
                                    local ok2, z2 = fl_ground(x + cx * d, y + cy * d, gz)
                                    if not ok2 or math.abs(z2 - gz) > 0.6 or IsPointOnRoad(x + cx * d, y + cy * d, z2, 0) then good = false end
                                end
                                if not good then break end
                                if not fl_ray(vector3(x, y, gz + 1.0), vector3(x + cx * 8.0, y + cy * 8.0, gz + 1.0), 1 + 16) then open = open + 1 end
                            end
                            if good and open >= 6 then
                                local door, dd = fl_door(x, y, gz)
                                if door then
                                    local score = dd + nd * 0.3
                                    if not bestScore or score < bestScore then best, bestScore = { lot = vector3(x, y, gz), door = door }, score end
                                end
                            end
                        end
                    end
                end
                Wait(0)
            end
        end
        return best
    end
end
