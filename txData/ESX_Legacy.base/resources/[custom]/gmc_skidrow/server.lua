-- Skid Row + the shelter: where the camp is (measured once in game), who's barred tonight.
local ESX = exports['es_extended']:getSharedObject()
local spot = nil       -- { camp = {x,y,z}, door = {x,y,z,h} }
local barred = {}      -- identifier -> game day they were thrown out
local inside = {}      -- src -> true

local function today() return GlobalState.gmcTime and GlobalState.gmcTime.abs or 0 end

MySQL.ready(function()
    local raw = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'skidrow' })
    if raw then spot = json.decode(raw) end
    GlobalState.gmcSkidRow = spot
    print(('[gmc_skidrow] ready, camp %s'):format(spot and ('at %.1f %.1f'):format(spot.camp.x, spot.camp.y) or 'not measured yet'))
end)

-- the first client to measure the camp sends it here
RegisterNetEvent('gmc_skidrow:measured', function(camp, door)
    if spot or type(camp) ~= 'table' or type(door) ~= 'table' then return end
    local c = vector3(camp.x, camp.y, camp.z)
    if #(GetEntityCoords(GetPlayerPed(source)) - c) > 400.0 then return end
    spot = { camp = { x = camp.x, y = camp.y, z = camp.z }, door = { x = door.x, y = door.y, z = door.z, h = door.h } }
    MySQL.query.await('INSERT INTO gmc_settings (setting_key, setting_value) VALUES (?, ?) ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)',
        { 'skidrow', json.encode(spot) })
    GlobalState.gmcSkidRow = spot
    print(('[gmc_skidrow] camp measured at %.1f %.1f %.1f, shelter door %.1f %.1f %.1f h%.0f'):format(camp.x, camp.y, camp.z, door.x, door.y, door.z, door.h))
end)

lib.callback.register('gmc_skidrow:enter', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x or not spot then return false, 'Not now.' end
    if barred[x.identifier] == today() then return false, '"You again? You got thrown out tonight. Come back tomorrow."' end
    local d = spot.door
    if #(GetEntityCoords(GetPlayerPed(src)) - vector3(d.x, d.y, d.z)) > 6.0 then return false, 'Get to the door.' end
    inside[src] = true
    SetPlayerRoutingBucket(src, Config.Dorm.bucket)
    return true
end)

local function out(src)
    inside[src] = nil
    SetPlayerRoutingBucket(src, 0)
end
lib.callback.register('gmc_skidrow:leave', function(src) out(src) return true end)

-- you got into a fight in the shelter: out, and not back tonight
lib.callback.register('gmc_skidrow:kickOut', function(src)
    local x = ESX.GetPlayerFromId(src)
    if x then barred[x.identifier] = today() end
    out(src)
    return true
end)

AddEventHandler('playerDropped', function() if inside[source] then inside[source] = nil end end)

-- console: gmcskidreset - forget the measured camp (it is measured again next visit)
RegisterCommand('gmcskidreset', function(src)
    if src ~= 0 then return end
    spot = nil
    GlobalState.gmcSkidRow = nil
    MySQL.query.await('DELETE FROM gmc_settings WHERE setting_key = ?', { 'skidrow' })
    print('[gmc_skidrow] camp spot cleared')
end, true)

-- small money out of your pocket (a beggar, a mugger)
lib.callback.register('gmc_skidrow:pay', function(src, amount)
    local x = ESX.GetPlayerFromId(src)
    amount = math.floor(tonumber(amount) or 0)
    if not x or (amount ~= 5 and amount ~= 20) then return false end
    if x.getAccount('money').money < amount then return false end
    x.removeAccountMoney('money', amount, 'Skid Row')
    return true
end)
