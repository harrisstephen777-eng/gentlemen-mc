local ESX = exports['es_extended']:getSharedObject()

-- Licenses ------------------------------------------------------------------
-- ox_inventory's license counter (e.g. the weapon license in Ammu-Nation)
-- takes the money and then fires esx_license:addLicense. esx_license is not
-- installed on this server, so without this handler you paid and got nothing.
AddEventHandler('esx_license:addLicense', function(target, licenseType, cb)
    local xPlayer = ESX.GetPlayerFromId(target)
    if not xPlayer or type(licenseType) ~= 'string' then return end
    MySQL.insert('INSERT INTO user_licenses (type, owner) VALUES (?, ?)', { licenseType, xPlayer.identifier }, function()
        print(('[gmc_basics] %s got license: %s'):format(xPlayer.getName(), licenseType))
        if cb then cb(true) end
    end)
end)

-- ATMs ----------------------------------------------------------------------

local function toAmount(v)
    v = math.floor(tonumber(v) or 0)
    if v <= 0 or v > 10000000 then return nil end
    return v
end

lib.callback.register('gmc_basics:atm', function(src, action, amount)
    local xPlayer = ESX.GetPlayerFromId(src)
    amount = toAmount(amount)
    if not xPlayer or not amount then return false, 'Enter an amount above $0.' end

    if action == 'withdraw' then
        if xPlayer.getAccount('bank').money < amount then return false, 'Not enough in the bank.' end
        xPlayer.removeAccountMoney('bank', amount, 'ATM withdrawal')
        xPlayer.addAccountMoney('money', amount, 'ATM withdrawal')
    elseif action == 'deposit' then
        if xPlayer.getAccount('money').money < amount then return false, 'You don\'t have that much cash.' end
        xPlayer.removeAccountMoney('money', amount, 'ATM deposit')
        xPlayer.addAccountMoney('bank', amount, 'ATM deposit')
    else
        return false, 'Huh?'
    end
    return true, { cash = xPlayer.getAccount('money').money, bank = xPlayer.getAccount('bank').money }
end)

lib.callback.register('gmc_basics:balance', function(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end
    return { cash = xPlayer.getAccount('money').money, bank = xPlayer.getAccount('bank').money }
end)

-- console only: gmcnote on|off - show a sample message where screenshots can see it
RegisterCommand('gmcnote', function(src, args)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_basics:noteTest', -1, args[1] ~= 'off')
end, true)

-- ===========================================================================
-- LOOTING (2026-12-05): take the cash and the gun off somebody who came at you and lost.
-- The client says what gun they had; the server decides the cash and checks the gun is one
-- street crews carry. Rate-limited so it can't be farmed.
-- ===========================================================================
local LOOT_GUNS = {
    WEAPON_PISTOL = { label = 'Pistol', ammo = 'ammo-9' },
    WEAPON_MICROSMG = { label = 'Micro SMG', ammo = 'ammo-45' },
    WEAPON_SAWNOFFSHOTGUN = { label = 'Sawed-off shotgun', ammo = 'ammo-shotgun' },
    WEAPON_PUMPSHOTGUN = { label = 'Pump shotgun', ammo = 'ammo-shotgun' },
    WEAPON_SMG = { label = 'SMG', ammo = 'ammo-9' },
}
local lootLog = {}
lib.callback.register('gmc_basics:loot', function(src, weapon)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false end
    local now = os.time()
    local l = lootLog[src] or { t = 0, n = 0, since = now }
    if now - l.t < 2 then return false end
    if now - l.since > 600 then l.n, l.since = 0, now end
    if l.n >= 25 then return false, 'You\'ve gone through enough pockets for now.' end
    l.t, l.n = now, l.n + 1
    lootLog[src] = l
    local got = {}
    local cash = math.random(15, 220)
    x.addMoney(cash, 'Took it off them')
    got[#got + 1] = ('$%d cash'):format(cash)
    local g = weapon and LOOT_GUNS[weapon]
    if g then
        if exports.ox_inventory:CanCarryItem(src, weapon, 1) then
            exports.ox_inventory:AddItem(src, weapon, 1, { registered = false })
            got[#got + 1] = g.label .. ' (no serial)'
        else
            got[#got + 1] = '(no room for their gun)'
        end
        local rounds = math.random(6, 24)
        if exports.ox_inventory:CanCarryItem(src, g.ammo, rounds) then
            exports.ox_inventory:AddItem(src, g.ammo, rounds)
            got[#got + 1] = ('%d rounds'):format(rounds)
        end
    end
    return true, table.concat(got, ', ')
end)
AddEventHandler('playerDropped', function() lootLog[source] = nil end)
