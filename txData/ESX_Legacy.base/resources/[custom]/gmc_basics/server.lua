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
