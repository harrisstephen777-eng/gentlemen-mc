-- ATMs: every ATM in the world works. Walk up to one and press E.
local ATM_MODELS = { `prop_atm_01`, `prop_atm_02`, `prop_atm_03`, `prop_fleeca_atm` }

local function nearAtm()
    local pos = GetEntityCoords(PlayerPedId())
    for _, model in ipairs(ATM_MODELS) do
        if GetClosestObjectOfType(pos.x, pos.y, pos.z, 1.5, model, false, false, false) ~= 0 then
            return true
        end
    end
    return false
end

local function money(n) return ('$%s'):format(tostring(n):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')) end

local function useAtm(action)
    local input = lib.inputDialog(action == 'withdraw' and 'Withdraw cash' or 'Deposit cash', {
        { type = 'number', label = 'Amount', min = 1, required = true },
    })
    if not input then return end
    local ok, result = lib.callback.await('gmc_basics:atm', false, action, input[1])
    if ok then
        lib.notify({ title = 'ATM', description = ('Cash: %s  |  Bank: %s'):format(money(result.cash), money(result.bank)), type = 'success' })
    else
        lib.notify({ title = 'ATM', description = result, type = 'error' })
    end
end

local function openAtm()
    local b = lib.callback.await('gmc_basics:balance', false)
    if not b then return end
    lib.registerContext({
        id = 'gmc_atm',
        title = ('ATM  -  Cash %s  |  Bank %s'):format(money(b.cash), money(b.bank)),
        options = {
            { title = 'Withdraw cash', icon = 'money-bill', onSelect = function() useAtm('withdraw') end },
            { title = 'Deposit cash', icon = 'building-columns', onSelect = function() useAtm('deposit') end },
        },
    })
    lib.showContext('gmc_atm')
end

CreateThread(function()
    local shown = false
    while true do
        local sleep = 750
        if not IsPedInAnyVehicle(PlayerPedId(), false) and nearAtm() then
            sleep = 0
            if not shown then lib.showTextUI('[E] Use ATM') shown = true end
            if IsControlJustReleased(0, 51) then
                lib.hideTextUI() shown = false
                openAtm()
            end
        elseif shown then
            lib.hideTextUI() shown = false
        end
        Wait(sleep)
    end
end)

-- ===========================================================================
-- Main menu for controller players: D-pad Up (Up arrow on keyboard).
-- Everything that used to be a typed /command lives here.
-- ===========================================================================
local function money()
    local cash, bank = 0, 0
    local ok, data = pcall(function() return exports['es_extended']:getSharedObject().GetPlayerData() end)
    if ok and data and data.accounts then
        for _, a in ipairs(data.accounts) do
            if a.name == 'money' then cash = a.money elseif a.name == 'bank' then bank = a.money end
        end
    end
    return cash, bank
end

local function started(res) return GetResourceState(res) == 'started' end

-- ask another script about you (false if it isn't running or doesn't answer)
local function has(res, fn)
    if not started(res) then return false end
    local ok, yes = pcall(function() return exports[res][fn]() end)
    return ok and yes == true
end

local function openMainMenu()
    local t = GlobalState.gmcTime
    local clock = ''
    if t then
        local days = { [0] = 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday' }
        local h = t.hour % 12
        clock = ('%s %d:%02d %s'):format(days[t.day] or '', h == 0 and 12 or h, t.minute, t.hour < 12 and 'AM' or 'PM')
    end
    local cash, bank = money()
    local opts = {
        { title = 'Time & tonight\'s party', description = clock, icon = 'clock', onSelect = function() ExecuteCommand('time') end },
        { title = ('Money: $%d cash / $%d bank'):format(cash, bank), description = 'Cash out at any ATM (D-pad Right at the machine).', icon = 'wallet', disabled = true },
    }
    -- only what applies to you right now
    if has('gmc_story', 'HasBike') then
        opts[#opts + 1] = { title = 'Find my bike', icon = 'motorcycle', onSelect = function() ExecuteCommand('bike') end }
    end
    if has('gmc_club', 'IsMember') then
        local okMe, me = pcall(function() return exports.gmc_club:Me() end)
        if not okMe then me = nil end
        opts[#opts + 1] = { title = ('%s (club menu)'):format(me and me.clubName or 'My club'), icon = 'users', onSelect = function() ExecuteCommand('club') end }
    end
    if has('gmc_myclub', 'HasClub') then
        opts[#opts + 1] = { title = 'My own club', icon = 'flag', onSelect = function() ExecuteCommand('myclub') end }
    end
    if has('gmc_jobs', 'OnShift') then
        opts[#opts + 1] = { title = 'End my job shift', icon = 'briefcase', onSelect = function() ExecuteCommand('quitjob') end }
    end
    lib.registerContext({ id = 'gmc_main_menu', title = 'Gentlemen-MC  ' .. clock, options = opts })
    lib.showContext('gmc_main_menu')
end

RegisterCommand('gmcmenu', openMainMenu, false)

CreateThread(function()
    while true do
        Wait(0)
        if IsControlJustReleased(0, 27) and not GMC.isMenuOpen() and not IsPauseMenuActive()
            and UpdateOnscreenKeyboard() ~= 0 and not IsEntityDead(PlayerPedId()) then
            openMainMenu()
        end
    end
end)

-- ===========================================================================
-- Big on-screen messages and prompts, drawn by the game (readable from the
-- couch). Every gmc_* script sends its messages here (GMC.notify / lib.notify
-- / the server's 'gmc_basics:notify'), and its prompts (GMC.prompt).
-- ===========================================================================
local notes = {}
local COLORS = { success = { 70, 200, 100 }, error = { 235, 75, 65 }, warning = { 245, 175, 45 }, inform = { 80, 160, 245 } }
local MAX_NOTES = 4
local noteRight = 0.985
-- console test (gmcnote): move messages left so the screenshot tool can see them
RegisterNetEvent('gmc_basics:noteTest', function(on)
    noteRight = on and 0.62 or 0.985
    TriggerEvent('gmc_basics:notify', { title = 'City Hall', description = 'Your temporary tag runs out in 6 hours. Register the bike at City Hall or the police can tow it.', type = 'warning' })
    TriggerEvent('gmc_basics:prompt', 'gmc_notetest', on and '[E] Talk to the clerk' or nil)
end)

-- long text: CELL_EMAIL_BCON joins up to 10 pieces of 90 characters (a plain STRING shows only the first)
local function addText(text)
    text = tostring(text or '')
    for i = 1, math.min(#text, 900), 90 do AddTextComponentSubstringPlayerName(text:sub(i, i + 89)) end
end

local function plain(s) -- markdown from the old pop-ups: drop ** and keep the words
    return (tostring(s or ''):gsub('%*%*', ''):gsub('\n\n', '  '):gsub('\n', '  '))
end

local function draw(text, x, y, scale, c, a, wrapL, wrapR, centre)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextColour(c[1], c[2], c[3], a)
    SetTextDropshadow(0, 0, 0, 0, 255)
    if wrapL then SetTextWrap(wrapL, wrapR) end
    if centre then SetTextCentre(true) end
    BeginTextCommandDisplayText('CELL_EMAIL_BCON')
    addText(text)
    EndTextCommandDisplayText(x, y)
end

local function lines(text, x, y, scale, wrapL, wrapR)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextWrap(wrapL, wrapR)
    BeginTextCommandLineCount('CELL_EMAIL_BCON')
    addText(text)
    return math.max(1, EndTextCommandLineCount(x, y))
end

RegisterNetEvent('gmc_basics:notify', function(d)
    if type(d) ~= 'table' then return end
    local text = plain(d.description or d.text or '')
    local title = plain(d.title or '')
    if title == '' and text == '' then return end
    -- long messages stay up longer: about 4 s + reading time
    local ms = math.max(tonumber(d.duration) or 7000, 4000 + #text * 60)
    table.insert(notes, 1, { title = title, text = text, kind = d.type or 'inform', born = GetGameTimer(), ms = math.min(ms, 20000) })
    while #notes > MAX_NOTES do table.remove(notes) end
    PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
end)

-- prompts: one per script, the newest one shows
local prompts, promptOrder = {}, {}
AddEventHandler('gmc_basics:prompt', function(res, text)
    prompts[res] = text
    for i, r in ipairs(promptOrder) do if r == res then table.remove(promptOrder, i) break end end
    if text then table.insert(promptOrder, res) end
end)
AddEventHandler('onClientResourceStop', function(res) prompts[res] = nil end)

CreateThread(function()
    while true do
        local busy = #notes > 0 or #promptOrder > 0
        if busy and not IsPauseMenuActive() then
            local now = GetGameTimer()
            -- messages, top right, newest on top
            local W, R = 0.36, noteRight
            local L = R - W
            local y = 0.035
            for i = #notes, 1, -1 do
                local n = notes[i]
                if now - n.born > n.ms then table.remove(notes, i) end
            end
            for _, n in ipairs(notes) do
                local age = now - n.born
                local a = math.floor(255 * math.min(1.0, age / 200, (n.ms - age) / 400))
                if a > 0 then
                    local c = COLORS[n.kind] or COLORS.inform
                    local tx = L + 0.014
                    local nl = n.text ~= '' and lines(n.text, tx, y, 0.56, tx, R - 0.01) or 0
                    local h = 0.016 + (n.title ~= '' and 0.044 or 0) + nl * 0.039 + 0.012
                    DrawRect(L + W / 2, y + h / 2, W, h, 8, 8, 10, math.floor(a * 0.88))
                    DrawRect(L + 0.0025, y + h / 2, 0.005, h, c[1], c[2], c[3], a)
                    local ty = y + 0.008
                    if n.title ~= '' then draw(n.title, tx, ty, 0.66, c, a) ty = ty + 0.044 end
                    if n.text ~= '' then draw(n.text, tx, ty, 0.56, { 245, 245, 245 }, a, tx, R - 0.01) end
                    y = y + h + 0.008
                end
            end
            -- prompt, bottom centre
            local res = promptOrder[#promptOrder]
            local text = res and prompts[res]
            if text then
                local key, rest = tostring(text):match('^%[([^%]]+)%]%s*(.*)$')
                local t = rest or tostring(text)
                local BADGE = { E = 'D-pad Right', G = 'D-pad Right', X = 'D-pad Down', Z = 'D-pad Down' }
                local badge = key and (BADGE[key] or key)
                local action = badge ~= nil
                local w = math.min(0.7, 0.03 + #t * 0.0085 + (action and 0.11 or 0))
                DrawRect(0.5, 0.905, w, 0.058, 8, 8, 10, 215)
                local x0 = 0.5 - w / 2 + 0.012
                if action then
                    DrawRect(x0 + 0.05, 0.905, 0.1, 0.038, 230, 180, 60, 255)
                    draw(badge, x0 + 0.05, 0.889, 0.42, { 15, 15, 15 }, 255, nil, nil, true)
                    x0 = x0 + 0.112
                end
                draw(t, x0, 0.886, 0.5, { 250, 250, 250 }, 255)
            end
            Wait(0)
        else
            Wait(100)
        end
    end
end)

-- A busy city: ask the game for its biggest population budget (people and traffic).
CreateThread(function()
    while true do
        SetPedPopulationBudget(3)
        SetVehiclePopulationBudget(3)
        Wait(10000)
    end
end)

-- ===========================================================================
-- CONTROLLER GUNS (2026-12-05): LT pulls your gun out (and aims), RT shoots.
-- With nothing in your hands, pressing LT takes out the best gun you carry
-- (through ox_inventory, so ammo and serial numbers stay right). Holding LT then
-- aims it and RT fires - GTA's own controls.
-- ===========================================================================
local GUN_ORDER = { 'WEAPON_CARBINERIFLE', 'WEAPON_ASSAULTRIFLE', 'WEAPON_MICROSMG', 'WEAPON_SMG', 'WEAPON_PUMPSHOTGUN',
    'WEAPON_SAWNOFFSHOTGUN', 'WEAPON_COMBATPISTOL', 'WEAPON_PISTOL50', 'WEAPON_PISTOL', 'WEAPON_SNSPISTOL', 'WEAPON_REVOLVER', 'WEAPON_STUNGUN' }

local function bestGunSlot()
    local items = exports.ox_inventory:GetPlayerItems() or {}
    local bySlot = {}
    for _, it in pairs(items) do
        if it and it.name and it.slot then bySlot[it.name] = bySlot[it.name] or it.slot end
    end
    for _, name in ipairs(GUN_ORDER) do if bySlot[name] then return bySlot[name] end end
    for name, slot in pairs(bySlot) do
        if name:find('^WEAPON_') and GetWeapontypeGroup(joaat(name)) ~= `GROUP_MELEE` and name ~= 'WEAPON_FLASHLIGHT' then return slot end
    end
end

CreateThread(function()
    local busyUntil = 0
    while true do
        local ped = PlayerPedId()
        if IsControlJustPressed(0, 25) and GetGameTimer() > busyUntil and not IsPedInAnyVehicle(ped, false)
            and not IsEntityDead(ped) and not IsPauseMenuActive() then
            local armed = exports.ox_inventory:getCurrentWeapon()
            if not armed then
                local slot = bestGunSlot()
                if slot then
                    busyUntil = GetGameTimer() + 1500
                    exports.ox_inventory:useSlot(slot)
                end
            end
        end
        Wait(0)
    end
end)
