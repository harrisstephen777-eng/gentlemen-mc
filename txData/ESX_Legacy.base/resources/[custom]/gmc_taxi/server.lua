local ESX = exports['es_extended']:getSharedObject()
local rides = {} -- src -> start position (server-side, for the fare)

lib.callback.register('gmc_taxi:start', function(src)
    rides[src] = GetEntityCoords(GetPlayerPed(src))
    return true
end)

-- Fare is worked out here from where you got in and where you are now.
lib.callback.register('gmc_taxi:pay', function(src)
    local from = rides[src]
    rides[src] = nil
    local x = ESX.GetPlayerFromId(src)
    if not from or not x then return false, 0 end
    local km = #(GetEntityCoords(GetPlayerPed(src)) - from) / 1000.0
    local fare = math.floor(Config.BaseFare + km * Config.PerKm)
    local cash = x.getAccount('money').money
    if cash >= fare then
        x.removeAccountMoney('money', fare, 'Cab fare')
        return true, fare, 'cash'
    end
    local bank = x.getAccount('bank').money
    if bank >= fare then
        x.removeAccountMoney('bank', fare, 'Cab fare')
        return true, fare, 'card'
    end
    if cash > 0 then x.removeAccountMoney('money', cash, 'Cab fare (short)') end
    return false, fare
end)

AddEventHandler('playerDropped', function() rides[source] = nil end)
