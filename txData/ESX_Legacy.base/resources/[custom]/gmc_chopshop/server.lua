-- Chop shop: where the yard is, what a car is worth, papers.
local ESX = exports['es_extended']:getSharedObject()
local spot = nil
local taken = {} -- game day -> count (the crew only takes so many a day)

local function today() return GlobalState.gmcTime and GlobalState.gmcTime.abs or 0 end
local function trim(p) return (p or ''):gsub('^%s+', ''):gsub('%s+$', '') end

MySQL.ready(function()
    local raw = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'chopshop' })
    if raw then spot = json.decode(raw) end
    GlobalState.gmcChopShop = spot
    print(('[gmc_chopshop] ready, yard %s'):format(spot and ('at %.1f %.1f'):format(spot.lot.x, spot.lot.y) or 'not measured yet'))
end)

RegisterNetEvent('gmc_chopshop:measured', function(lot, door)
    if spot or type(lot) ~= 'table' or type(door) ~= 'table' then return end
    if #(GetEntityCoords(GetPlayerPed(source)) - vector3(lot.x, lot.y, lot.z)) > 300.0 then return end
    spot = { lot = { x = lot.x, y = lot.y, z = lot.z }, door = { x = door.x, y = door.y, z = door.z, h = door.h } }
    MySQL.query.await('INSERT INTO gmc_settings (setting_key, setting_value) VALUES (?, ?) ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)',
        { 'chopshop', json.encode(spot) })
    GlobalState.gmcChopShop = spot
    print(('[gmc_chopshop] yard measured at %.1f %.1f %.1f, wall %.1f %.1f'):format(lot.x, lot.y, lot.z, door.x, door.y))
end)

-- the car you're sitting in, checked: in the yard, you're driving, not yours, no heat
local function check(src, netId)
    local x = ESX.GetPlayerFromId(src)
    if not x or not spot then return nil, 'Not now.' end
    local veh = NetworkGetEntityFromNetworkId(netId or 0)
    local ped = GetPlayerPed(src)
    if not veh or veh == 0 or not DoesEntityExist(veh) or GetPedInVehicleSeat(veh, -1) ~= ped then return nil, 'Drive it in.' end
    if #(GetEntityCoords(veh) - vector3(spot.lot.x, spot.lot.y, spot.lot.z)) > Config.Radius + 6.0 then return nil, 'Pull it into the yard.' end
    local plate = trim(GetVehicleNumberPlateText(veh))
    if MySQL.scalar.await('SELECT 1 FROM owned_vehicles WHERE TRIM(plate) = ?', { plate }) then
        return nil, '"That one\'s got papers - it\'s registered to somebody. I don\'t touch those."'
    end
    return x, veh, plate
end

lib.callback.register('gmc_chopshop:quote', function(src, netId, class)
    local x, veh = check(src, netId)
    if not x then return false, veh end
    local value = Config.Value[class]
    if not value then return false, '"I can\'t move that. Get it out of here."' end
    local papers = math.max(Config.PapersMin, math.floor(value * Config.PapersShare))
    local docs = false
    local okD, own = pcall(function() return exports.gmc_places:OwnsBiz(x.identifier, 'docs') end)
    if okD and own then papers = math.floor(papers * (1 - Config.DocsDiscount)) docs = true end
    return true, { value = value, papers = papers, docs = docs, left = Config.PerDay - (taken[today()] or 0) }
end)

lib.callback.register('gmc_chopshop:chop', function(src, netId, class)
    local x, veh = check(src, netId)
    if not x then return false, veh end
    local value = Config.Value[class]
    if not value or GetVehicleType(veh) == 'heli' or GetVehicleType(veh) == 'plane' or GetVehicleType(veh) == 'boat' then return false, '"I can\'t move that."' end
    local d = today()
    if (taken[d] or 0) >= Config.PerDay then return false, '"Yard\'s full. That\'s all we can strip today. Come back tomorrow."' end
    taken[d] = (taken[d] or 0) + 1
    -- a wrecked car is worth less
    local health = math.max(0.3, math.min(1.0, (GetVehicleBodyHealth(veh) + GetVehicleEngineHealth(veh)) / 2000.0))
    local pay = math.floor(value * health)
    TaskLeaveVehicle(GetPlayerPed(src), veh, 0)
    SetTimeout(4000, function() if DoesEntityExist(veh) then DeleteEntity(veh) end end)
    exports.ox_inventory:AddItem(src, 'black_money', pay)
    print(('[gmc_chopshop] %s chopped a class %d for $%d'):format(GetPlayerName(src), class, pay))
    return true, pay
end)

local function newPlate()
    for _ = 1, 20 do
        local p = ('%02d%s%s%s%03d'):format(math.random(10, 99), string.char(math.random(65, 90)), string.char(math.random(65, 90)), string.char(math.random(65, 90)), math.random(0, 999)):sub(1, 8)
        if not MySQL.scalar.await('SELECT 1 FROM owned_vehicles WHERE TRIM(plate) = ?', { p }) then return p end
    end
end

lib.callback.register('gmc_chopshop:papers', function(src, netId, class, props)
    local x, veh = check(src, netId)
    if not x then return false, veh end
    local value = Config.Value[class]
    if not value or type(props) ~= 'table' then return false, '"Can\'t paper that."' end
    if props.model ~= GetEntityModel(veh) then return false, 'Huh?' end
    local fee = math.max(Config.PapersMin, math.floor(value * Config.PapersShare))
    local okD, own = pcall(function() return exports.gmc_places:OwnsBiz(x.identifier, 'docs') end)
    if okD and own then fee = math.floor(fee * (1 - Config.DocsDiscount)) end
    local cash = x.getAccount('money').money
    local dirty = exports.ox_inventory:GetItemCount(src, 'black_money') or 0
    if cash + dirty < fee then return false, ('"Papers are $%d, cash. You ain\'t got it."'):format(fee) end
    local fromDirty = math.min(dirty, fee)
    if fromDirty > 0 then exports.ox_inventory:RemoveItem(src, 'black_money', fromDirty) end
    if fee - fromDirty > 0 then x.removeAccountMoney('money', fee - fromDirty, 'Chop shop papers') end
    local plate = newPlate()
    if not plate then return false, 'Try again.' end
    props.plate = plate
    MySQL.insert.await('INSERT INTO owned_vehicles (owner, plate, vehicle, type, stored) VALUES (?, ?, ?, ?, 0)',
        { x.identifier, plate, json.encode(props), GetVehicleType(veh) == 'bike' and 'car' or 'car' })
    SetVehicleNumberPlateText(veh, plate)
    pcall(function() exports.gmc_property:MarkOut(src, plate, netId) end)
    print(('[gmc_chopshop] %s bought papers for a class %d, plate %s ($%d)'):format(GetPlayerName(src), class, plate, fee))
    return true, plate, fee
end)

RegisterCommand('gmcchopreset', function(src)
    if src ~= 0 then return end
    spot = nil
    GlobalState.gmcChopShop = nil
    MySQL.query.await('DELETE FROM gmc_settings WHERE setting_key = ?', { 'chopshop' })
    print('[gmc_chopshop] yard cleared (re-measured on the next visit)')
end, true)
