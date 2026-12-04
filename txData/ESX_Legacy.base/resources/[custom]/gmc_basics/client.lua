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
    if started('gmc_story') then
        opts[#opts + 1] = { title = 'Find my bike', icon = 'motorcycle', onSelect = function() ExecuteCommand('bike') end }
    end
    if started('gmc_club') then
        opts[#opts + 1] = { title = 'Gentlemen MC (club menu)', icon = 'users', onSelect = function() ExecuteCommand('club') end }
    end
    if started('gmc_myclub') then
        opts[#opts + 1] = { title = 'My own club', icon = 'flag', onSelect = function() ExecuteCommand('myclub') end }
    end
    if started('gmc_jobs') then
        opts[#opts + 1] = { title = 'End my job shift', icon = 'briefcase', onSelect = function() ExecuteCommand('quitjob') end }
    end
    opts[#opts + 1] = { title = 'Phone', description = 'Call a cab and more. Works with the controller.', icon = 'mobile', arrow = true, onSelect = function()
        local p = {}
        if started('gmc_taxi') then
            local coming = exports.gmc_taxi:HasCab()
            p[#p + 1] = { title = coming and 'Cancel my cab' or 'Call a cab', description = 'Downtown Cab Co. picks you up and drives you where you want. Pay cash or card.',
                icon = 'taxi', onSelect = function() if coming then exports.gmc_taxi:CancelCab() else exports.gmc_taxi:CallCab() end end }
        end
        p[#p + 1] = { title = 'Clock & tonight\'s party', description = clock, icon = 'clock', onSelect = function() ExecuteCommand('time') end }
        p[#p + 1] = { title = ('Bank: $%d   Cash: $%d'):format(bank, cash), icon = 'wallet', disabled = true }
        if started('npwd') then
            p[#p + 1] = { title = 'Smartphone (mouse + keyboard only)', description = 'The touch-screen phone (texts, contacts, Twitter). It needs a mouse - on a controller press Esc/Backspace on a keyboard to close it.', icon = 'mobile', onSelect = function() ExecuteCommand('phone') end }
        end
        lib.registerContext({ id = 'gmc_phone', title = 'Phone', menu = 'gmc_main_menu', options = p })
        lib.showContext('gmc_phone')
    end }
    opts[#opts + 1] = { title = 'Controls help', icon = 'gamepad', onSelect = function()
        lib.alertDialog({ header = 'Controller', content =
            'D-pad Up: this menu\n' ..
            'D-pad Right: talk / use / interact (shown on screen when something is near)\n' ..
            'D-pad Down (hold): hands up / surrender to police\n' ..
            'In menus: D-pad to move, A to pick, B to go back\n' ..
            'Typing (club name, amounts): the on-screen keyboard opens by itself' })
    end }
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
