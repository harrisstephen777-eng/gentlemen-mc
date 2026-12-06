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
        { title = ('Money: $%d cash / $%d bank'):format(cash, bank), description = 'Cash out at any ATM (A at the machine).', icon = 'wallet', disabled = true },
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
function promptsShown() return prompts end
AddEventHandler('gmc_basics:prompt', function(res, text)
    if type(text) == 'string' then text = text:gsub('%[E%]', '[X / E]'):gsub('%[A / E%]', '[X / E]') end -- (2026-12-06) Interact is X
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
                local kb = IsUsingKeyboard(0)
                local BADGE = { E = kb and 'E' or 'A', G = kb and 'E' or 'A', X = kb and 'Z' or 'D-pad Down', Z = kb and 'Z' or 'D-pad Down' }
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


-- INTERACT (2026-12-06): the button players use to talk, buy and pick things up. Rebind it in
-- Settings > Key Bindings > FiveM ("Interact"). Presses that select something in a menu,
-- or land right after a menu closed, are not passed on.
local menusOpen, menuClosedAt = {}, 0
AddEventHandler('gmc_basics:menuState', function(res, open)
    menusOpen[res] = open or nil
    if not open then menuClosedAt = GetGameTimer() end
end)
AddEventHandler('onClientResourceStop', function(res) menusOpen[res] = nil end)
local function interactPressed()
    if next(menusOpen) or GetGameTimer() - menuClosedAt < 450 or IsPauseMenuActive() then
        -- (2026-12-06) say why, so a dead A button can be traced in the log
        print(('[gmc_basics] interact ignored: menu open in %s, menu closed %d ms ago, pause %s'):format(
            tostring(next(menusOpen)), GetGameTimer() - menuClosedAt, tostring(IsPauseMenuActive())))
        return
    end
    TriggerEvent('gmc_basics:interact')
end
-- (2026-12-06) the controller button is its own command: FiveM never saved the pad half of
-- the old one, so A did nothing
RegisterCommand('+gmc_interact', interactPressed, false)
RegisterCommand('-gmc_interact', function() end, false)
RegisterKeyMapping('+gmc_interact', 'Interact (talk, buy, pick up)', 'keyboard', 'E')
-- (2026-12-06, user: "I want to use the X button to talk to people, not the A button"):
-- the controller's Interact is X now. The old A command stays registered (FiveM keeps the
-- saved binding) but does nothing.
RegisterCommand('+gmc_interact_pad', function() end, false)
RegisterCommand('-gmc_interact_pad', function() end, false)
RegisterKeyMapping('+gmc_interact_pad', 'Interact - controller, old A (unused)', 'PAD_DIGITALBUTTONANY', 'RDOWN_INDEX')
RegisterCommand('+gmc_talk_pad', function() end, false) -- (2026-12-06) X is read from the game below
RegisterCommand('-gmc_talk_pad', function() end, false)
RegisterKeyMapping('+gmc_talk_pad', 'Interact - controller (talk, buy, pick up)', 'PAD_DIGITALBUTTONANY', 'RLEFT_INDEX')
-- (2026-12-06) in a vehicle D-pad Left is the phone only (GTA also changed the radio station on it)
CreateThread(function()
    while true do
        if IsPedInAnyVehicle(PlayerPedId(), false) then DisableControlAction(0, 82, true) DisableControlAction(0, 85, true) Wait(0) else Wait(300) end
    end
end)
-- X is GTA's jump on foot: while a prompt is up (help text or a GMC prompt), X doesn't jump
CreateThread(function()
    while true do
        local sleep = 200
        local me = PlayerPedId()
        if not IsPedInAnyVehicle(me, false) and (IsHelpMessageBeingDisplayed() or next(promptsShown and promptsShown() or {}) ~= nil) then
            sleep = 0
            DisableControlAction(0, 22, true)
            -- (2026-12-06, user: "X still doesn't work") FiveM's controller bindings never fire in
            -- this game, so X is read straight from the game: it's the jump button, switched off
            -- for jumping while a prompt is up, so here it only means Interact
            if not IsUsingKeyboard(0) and IsDisabledControlJustPressed(0, 22) then
                print('[gmc_basics] X pressed (interact)')
                interactPressed()
            end
        end
        Wait(sleep)
    end
end)

-- ===========================================================================
-- CRUISE CONTROL (2026-12-06, pack runs): tap to lock your speed, tap again / brake /
-- crash to let go. Keyboard Y, controller D-pad Down (rebind: Settings > Key Bindings > FiveM).
-- Your club's riders hold formation off your speed (gmc_myclub).
-- ===========================================================================
local cruise = nil -- { veh, speed }
local function cruiseOff(why)
    if not cruise then return end
    if DoesEntityExist(cruise.veh) then SetVehicleMaxSpeed(cruise.veh, 0.0) end
    cruise = nil
    LocalPlayer.state:set('gmcCruise', false, false)
    GMC.notify('Cruise control', why or 'Off.', 'inform', 2500)
end
RegisterCommand('+gmc_cruise', function()
    if cruise then cruiseOff() return end
    local me = PlayerPedId()
    local veh = GetVehiclePedIsIn(me, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= me then return end
    local speed = GetEntitySpeed(veh)
    if speed < 5.0 then GMC.notify('Cruise control', 'Get rolling first (above 18 km/h / 11 mph).', 'error', 3000) return end
    cruise = { veh = veh, speed = speed }
    SetVehicleMaxSpeed(veh, speed + 0.3)
    LocalPlayer.state:set('gmcCruise', speed, false)
    GMC.notify('Cruise control', ('Locked at %d mph. Brake or tap again to let go.'):format(math.floor(speed * 2.236 + 0.5)), 'success', 3500)
    CreateThread(function()
        while cruise and cruise.veh == veh do
            Wait(0)
            if not cruise or cruise.veh ~= veh then break end -- switched off while we waited
            if not DoesEntityExist(veh) or GetVehiclePedIsIn(PlayerPedId(), false) ~= veh or IsEntityDead(PlayerPedId()) then cruiseOff('Off.') break end
            if IsControlPressed(0, 72) or IsControlPressed(0, 76) then cruiseOff('Off (brakes).') break end   -- brake / handbrake
            if HasEntityCollidedWithAnything(veh) and GetEntitySpeed(veh) < cruise.speed * 0.6 then cruiseOff('Off (hit something).') break end
            -- hold the throttle for you; give it more if you press the gas yourself
            if not IsControlPressed(0, 71) and GetEntitySpeed(veh) < cruise.speed - 0.2 then
                SetControlNormal(0, 71, math.min(1.0, 0.35 + (cruise.speed - GetEntitySpeed(veh)) * 0.15))
            end
        end
    end)
end, false)
RegisterCommand('-gmc_cruise', function() end, false)
RegisterKeyMapping('+gmc_cruise', 'Cruise control (lock speed)', 'keyboard', 'Y')
do
    RegisterCommand('+gmc_cruise_pad', function() end, false) -- (2026-12-06) D-pad Down is read from the game below
    RegisterCommand('-gmc_cruise_pad', function() end, false)
    RegisterKeyMapping('+gmc_cruise_pad', 'Cruise control - controller', 'PAD_DIGITALBUTTONANY', 'LDOWN_INDEX')
end

-- (2026-12-06, user: "B should activate my cruise control when I'm on my motorcycle"):
-- on a bike, B (GTA's cinematic-camera button, control 80) turns cruise control on and off.
-- It's left alone while a menu or the phone is open, where B means "back".
CreateThread(function()
    while true do
        local sleep = 500
        local me = PlayerPedId()
        if IsPedOnAnyBike(me) then
            sleep = 0
            DisableControlAction(0, 80, true)
            local phoneOpen = false
            if GetResourceState('gmc_phone') == 'started' then
                local ok, yes = pcall(function() return exports.gmc_phone:IsOpen() end)
                phoneOpen = ok and yes
            end
            if IsDisabledControlJustReleased(0, 80) and not GMC.isMenuOpen() and not phoneOpen and not IsPauseMenuActive() then
                ExecuteCommand('+gmc_cruise')
            end
        end
        -- D-pad Down in any vehicle you drive: cruise control (read straight from the game)
        if IsPedInAnyVehicle(me, false) and not IsUsingKeyboard(0) then
            sleep = 0
            local phoneUp = GetResourceState('gmc_phone') == 'started' and select(2, pcall(function() return exports.gmc_phone:IsOpen() end)) == true
            if IsControlJustPressed(0, 173) and not GMC.isMenuOpen() and not IsPauseMenuActive() and not phoneUp then
                ExecuteCommand('+gmc_cruise')
            end
        end
        Wait(sleep)
    end
end)

-- ===========================================================================
-- STREET KNOCKOUTS (2026-12-06, user: "I should be able to rob the people that I knock out
-- before they come back to consciousness"). Anybody on the street you beat down with your
-- fists goes out cold for 20-35 s instead of getting straight back up (or dying). Stand
-- over them and press A to go through their pockets. Somebody might see you do it.
-- (Club / gang fighters already work this way in util.lua; prison inmates in gmc_prison.)
-- ===========================================================================
local streetKO = {} -- ped -> { wake, looted }
local function koHelp(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end
local function streetWake(ped)
    streetKO[ped] = nil
    if not DoesEntityExist(ped) then return end
    SetEntityInvincible(ped, false)
    ClearPedTasksImmediately(ped)
    SetBlockingOfNonTemporaryEvents(ped, false)
    TaskSmartFleePed(ped, PlayerPedId(), 200.0, -1, false, false)
    PlayAmbientSpeech1(ped, 'GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
    SetTimeout(30000, function() if DoesEntityExist(ped) then SetPedAsNoLongerNeeded(ped) end end)
end
local function nearestKO()
    local p = GetEntityCoords(PlayerPedId())
    for ped, k in pairs(streetKO) do
        if not k.looted and DoesEntityExist(ped) and #(GetEntityCoords(ped) - p) < 2.3 then return ped, k end
    end
end
CreateThread(function()
    while true do
        local sleep = 250
        local me = PlayerPedId()
        local p = GetEntityCoords(me)
        if not IsPedInAnyVehicle(me, false) and not IsEntityDead(me) then
            for _, ped in ipairs(GetGamePool('CPed')) do
                -- (2026-12-06, user: "I just knocked this man out and I can't rob his pockets"):
                -- a man you killed with your hands (one hard punch can do it) can be searched too
                if ped ~= me and not streetKO[ped] and not IsPedAPlayer(ped) and IsPedHuman(ped) and not IsEntityAMissionEntity(ped)
                    and IsPedDeadOrDying(ped, true) and GetPedSourceOfDeath(ped) == me and #(GetEntityCoords(ped) - p) < 15.0 then
                    streetKO[ped] = { wake = math.huge, dead = true }
                    print(('[gmc_basics] street body you can search (%.1f m)'):format(#(GetEntityCoords(ped) - p)))
                elseif ped ~= me and not streetKO[ped] and not IsPedAPlayer(ped) and IsPedHuman(ped) and not IsEntityAMissionEntity(ped)
                    and not IsPedInAnyVehicle(ped, true) and not IsPedDeadOrDying(ped, true)
                    and #(GetEntityCoords(ped) - p) < 15.0 and HasEntityBeenDamagedByEntity(ped, me, true)
                    and (HasPedBeenDamagedByWeapon(ped, `WEAPON_UNARMED`, 0) or HasPedBeenDamagedByWeapon(ped, 0, 1))
                    and (GetEntityHealth(ped) < 185 or IsPedRagdoll(ped)) then
                    print(('[gmc_basics] street knockout (health %d)'):format(GetEntityHealth(ped)))
                    streetKO[ped] = { wake = GetGameTimer() + math.random(20000, 35000) }
                    SetEntityAsMissionEntity(ped, true, true)
                    SetEntityHealth(ped, 160)
                    SetEntityInvincible(ped, true)
                    SetBlockingOfNonTemporaryEvents(ped, true)
                    ClearPedTasksImmediately(ped)
                    SetPedToRagdoll(ped, 6000, 6000, 0, false, false, false)
                    ClearEntityLastDamageEntity(ped)
                end
            end
        end
        for ped, k in pairs(streetKO) do
            if not DoesEntityExist(ped) or (k.dead and (k.looted or #(GetEntityCoords(ped) - p) > 60.0)) then streetKO[ped] = nil
            elseif k.dead then -- a body stays where it fell
            elseif GetGameTimer() > k.wake then streetWake(ped)
            elseif not IsPedRagdoll(ped) then SetPedToRagdoll(ped, 6000, 6000, 0, false, false, false) end
        end
        if next(streetKO) then
            sleep = 100
            local ped = nearestKO()
            if ped and not (GMC.isMenuOpen and GMC.isMenuOpen()) then
                sleep = 0
                local _, k = nearestKO()
                koHelp((k and k.dead and 'Press ~b~X~s~ / ~b~E~s~ to go through his pockets.' or 'Out cold. Press ~b~X~s~ / ~b~E~s~ to go through their pockets.'))
            end
        end
        Wait(sleep)
    end
end)
AddEventHandler('gmc_basics:interact', function()
    local ped, k = nearestKO()
    if not ped then return end
    print('[gmc_basics] going through pockets')
    k.looted = true
    CreateThread(function()
        local me = PlayerPedId()
        TaskTurnPedToFaceEntity(me, ped, 700)
        Wait(600)
        RequestAnimDict('amb@medic@standing@kneel@base')
        local t = GetGameTimer()
        while not HasAnimDictLoaded('amb@medic@standing@kneel@base') and GetGameTimer() - t < 2000 do Wait(0) end
        TaskPlayAnim(me, 'amb@medic@standing@kneel@base', 'base', 8.0, -8.0, 2500, 0, 0, false, false, false)
        Wait(2500)
        ClearPedTasks(me)
        local ok, msg = lib.callback.await('gmc_basics:loot', false, nil)
        if ok then GMC.notify('Took it', ('You went through their pockets: %s.'):format(msg), 'success')
        elseif msg then GMC.notify('Not now', msg, 'error') end
        -- a witness calls it in
        for _, w in ipairs(GetGamePool('CPed')) do
            if w ~= ped and w ~= me and not IsPedAPlayer(w) and IsPedHuman(w) and not IsPedDeadOrDying(w, true)
                and #(GetEntityCoords(w) - GetEntityCoords(me)) < 25.0 and HasEntityClearLosToEntity(w, me, 17) and math.random() < 0.35 then
                SetPlayerWantedLevel(PlayerId(), math.max(1, GetPlayerWantedLevel(PlayerId())), false)
                SetPlayerWantedLevelNow(PlayerId(), false)
                GMC.notify('Witness', 'Somebody saw you rob them and called it in.', 'error')
                break
            end
        end
    end)
end)
