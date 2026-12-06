local ESX = exports['es_extended']:getSharedObject()

-- Vehicle states (owned_vehicles):
--   stored = 1                    -> parked in a garage (any garage can bring it out)
--   stored = 0 and in `out`       -> out in the world right now
--   stored = 0 and not in `out`   -> at the impound lot (left out at logoff / wrecked / lost)
local out = {}      -- plate -> { src, netId }
local owned = {}    -- identifier -> { houseId = true }
local buckets = {}  -- identifier -> routing bucket for their house
local nextBucket = 500
local inside = {}   -- src -> houseId

local HOUSES = {}
for _, h in ipairs(Config.Houses) do HOUSES[h.id] = h end

local function trim(p) return p and (p:gsub('^%s+', ''):gsub('%s+$', '')) or '' end
local function xp(src) return ESX.GetPlayerFromId(src) end
local function pos(src) return GetEntityCoords(GetPlayerPed(src)) end

local function charge(xPlayer, amount, why)
    if xPlayer.getAccount('money').money >= amount then
        xPlayer.removeAccountMoney('money', amount, why) return true
    elseif xPlayer.getAccount('bank').money >= amount then
        xPlayer.removeAccountMoney('bank', amount, why) return true
    end
    return false
end

local function clubhouseFor(xPlayer)
    local okC, ch = pcall(function() return exports.gmc_club:GetClubhouse(xPlayer.identifier) end)
    local okM, m = pcall(function() return exports.gmc_club:GetMember(xPlayer.identifier) end)
    if okC and okM and ch and m and m.rank >= Config.ClubhouseGarageMinRank then
        return vector3(ch.x, ch.y, ch.z)
    end
end

-- Every garage point this player may use, and whether they're near one.
local function nearGarage(src, xPlayer)
    local p = pos(src)
    for _, g in ipairs(Config.Garages) do
        if #(p - g.point) < 20.0 then return true end
    end
    for houseId in pairs(owned[xPlayer.identifier] or {}) do
        if #(p - HOUSES[houseId].door) < 25.0 then return true end
    end
    local ch = clubhouseFor(xPlayer)
    if ch ~= nil and #(p - ch) < 30.0 then return true end
    local okP, d = pcall(function() return exports.gmc_places:OwnedDoorNear(xPlayer.identifier, p, 25.0) end)
    return okP and d ~= nil
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_houses (
        identifier VARCHAR(60) NOT NULL,
        house_id VARCHAR(40) NOT NULL,
        bought_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (identifier, house_id)
    )]])
    for _, row in ipairs(MySQL.query.await('SELECT identifier, house_id FROM gmc_houses') or {}) do
        if HOUSES[row.house_id] then
            owned[row.identifier] = owned[row.identifier] or {}
            owned[row.identifier][row.house_id] = true
        end
    end
    for _, h in ipairs(Config.Houses) do
        exports.ox_inventory:RegisterStash('gmc_house_' .. h.id, h.label .. ' - Stash', Config.Stash.slots, Config.Stash.weight, true)
    end
    -- After a script restart, re-find owned vehicles that are still out in the world.
    local found = 0
    local seen = {}
    for _, veh in ipairs(GetAllVehicles()) do
        if DoesEntityExist(veh) then seen[#seen + 1] = { veh = veh, plate = trim(GetVehicleNumberPlateText(veh)), netId = NetworkGetNetworkIdFromEntity(veh) } end
    end
    for _, v in ipairs(seen) do
        local plate = v.plate
        if plate ~= '' and not out[plate] then
            local row = MySQL.single.await('SELECT owner FROM owned_vehicles WHERE TRIM(plate) = ? AND stored = 0', { plate })
            local xOwner = row and ESX.GetPlayerFromIdentifier(row.owner)
            if xOwner then
                out[plate] = { src = xOwner.source, netId = v.netId }
                found = found + 1
            end
        end
    end
    print(('[gmc_property] ready (%d vehicles still out)'):format(found))
end)

-- State for the client: owned houses, clubhouse garage
lib.callback.register('gmc_property:state', function(src)
    local xPlayer = xp(src)
    if not xPlayer then return false end
    local houses = {}
    for id in pairs(owned[xPlayer.identifier] or {}) do houses[#houses + 1] = id end
    local ch = clubhouseFor(xPlayer)
    return { houses = houses, clubhouse = ch and { x = ch.x, y = ch.y, z = ch.z } or false, inside = inside[src] or false }
end)

-- Garages -------------------------------------------------------------------

lib.callback.register('gmc_property:list', function(src, where)
    local xPlayer = xp(src)
    if not xPlayer then return {} end
    local rows = MySQL.query.await('SELECT plate, vehicle, stored FROM owned_vehicles WHERE owner = ?', { xPlayer.identifier }) or {}
    local list = {}
    for _, r in ipairs(rows) do
        local plate = trim(r.plate)
        local props = json.decode(r.vehicle or '{}') or {}
        local status
        if r.stored == 1 then status = 'garage'
        elseif out[plate] then status = 'out'
        else status = 'impound' end
        if (where == 'impound' and status == 'impound') or (where == 'garage' and status ~= 'impound') then
            list[#list + 1] = { plate = plate, model = props.model, status = status }
        end
    end
    return list
end)

lib.callback.register('gmc_property:park', function(src, netId, props)
    local xPlayer = xp(src)
    if not xPlayer then return false, 'Not now.' end
    if not nearGarage(src, xPlayer) then return false, 'You\'re not at one of your garages.' end
    local veh = NetworkGetEntityFromNetworkId(netId or 0)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return false, 'No vehicle.' end
    if GetPedInVehicleSeat(veh, -1) ~= GetPlayerPed(src) then return false, 'You need to be driving it.' end
    local plate = trim(GetVehicleNumberPlateText(veh))
    local row = MySQL.single.await('SELECT vehicle FROM owned_vehicles WHERE owner = ? AND TRIM(plate) = ?', { xPlayer.identifier, plate })
    if not row then return false, 'This isn\'t your vehicle. Only registered vehicles you own can be parked.' end
    local saved = json.decode(row.vehicle or '{}') or {}
    if type(props) ~= 'table' or props.model ~= saved.model then props = saved end
    props.plate = plate
    MySQL.update.await('UPDATE owned_vehicles SET stored = 1, parking = ?, vehicle = ? WHERE TRIM(plate) = ?', { 'garage', json.encode(props), plate })
    out[plate] = nil
    DeleteEntity(veh)
    return true, plate
end)

-- Take a vehicle out of a garage (where = 'garage') or the impound lot (where = 'impound').
lib.callback.register('gmc_property:takeOut', function(src, plate, where)
    local xPlayer = xp(src)
    if not xPlayer then return false, 'Not now.' end
    plate = trim(plate)
    local row = MySQL.single.await('SELECT vehicle, stored FROM owned_vehicles WHERE owner = ? AND TRIM(plate) = ?', { xPlayer.identifier, plate })
    if not row then return false, 'Not your vehicle.' end
    if out[plate] then return false, 'That one is already out. It\'s marked on your map.' end
    if where == 'delivery' then -- phone "Rides" app: a driver brings it from your garage
        if row.stored ~= 1 then return false, 'Only a vehicle parked in a garage can be delivered. Check the impound lot.' end
        if not charge(xPlayer, Config.Delivery.fee, 'Vehicle delivery') then return false, ('Delivery is $%d.'):format(Config.Delivery.fee) end
    elseif where == 'impound' then
        if #(pos(src) - Config.Impound.point) > 20.0 then return false, 'Go to the impound lot.' end
        if row.stored == 1 then return false, 'That one is in your garage.' end
        local okU, unreg = pcall(function() return exports.gmc_cityhall:IsUnregistered(plate) end)
        if okU and unreg then return false, 'Can\'t release it - it isn\'t registered. Take your bill of sale to City Hall first.' end
        if not charge(xPlayer, Config.Impound.fee, 'Impound fee') then return false, ('The impound fee is $%d.'):format(Config.Impound.fee) end
    else
        if not nearGarage(src, xPlayer) then return false, 'You\'re not at one of your garages.' end
        if row.stored ~= 1 then return false, 'That one isn\'t in a garage. Check the impound lot.' end
    end
    MySQL.update.await('UPDATE owned_vehicles SET stored = 0, parking = NULL WHERE TRIM(plate) = ?', { plate })
    out[plate] = { src = src, netId = false }
    return true, json.decode(row.vehicle or '{}')
end)

RegisterNetEvent('gmc_property:spawned', function(plate, netId)
    local o = out[trim(plate)]
    if o and o.src == source then o.netId = netId end
end)

-- City Hall: the police towed it -> it's at the impound lot now.
exports('MarkTowed', function(plate)
    out[trim(plate)] = nil
end)

-- Other resources (story bike registration) report a vehicle that is out.
exports('MarkOut', function(src, plate, netId)
    out[trim(plate)] = { src = src, netId = netId }
end)

-- Where is my vehicle? (for the map marker)
lib.callback.register('gmc_property:locate', function(src, plate)
    local o = out[trim(plate)]
    if not o or o.src ~= src or not o.netId then return false end
    local veh = NetworkGetEntityFromNetworkId(o.netId)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return false end
    return GetEntityCoords(veh)
end)

local valetPaid = {} -- src -> last valet fee, refunded if the rider can't start

RegisterNetEvent('gmc_property:valetFailed', function()
    local src = source
    local fee = valetPaid[src]
    valetPaid[src] = nil
    local xPlayer = xp(src)
    if fee and xPlayer then xPlayer.addAccountMoney('bank', fee, 'Kickstand Valet refund') end
end)

-- Phone "Valet" app (Kickstand Valet): a rider brings your vehicle to you,
-- from a garage or from wherever you left it in the city.
lib.callback.register('gmc_property:valet', function(src, plate)
    local xPlayer = xp(src)
    if not xPlayer then return false, 'Not now.' end
    if inside[src] then return false, 'Step outside first - the rider can\'t come indoors.' end
    plate = trim(plate)
    local row = MySQL.single.await('SELECT vehicle, stored FROM owned_vehicles WHERE owner = ? AND TRIM(plate) = ?', { xPlayer.identifier, plate })
    if not row then return false, 'Not your vehicle.' end
    local props = json.decode(row.vehicle or '{}') or {}
    props.plate = plate
    local o = out[plate]
    if row.stored == 1 then
        if not charge(xPlayer, Config.Valet.garageFee, 'Kickstand Valet') then return false, ('From the garage it\'s $%d.'):format(Config.Valet.garageFee) end
        MySQL.update.await('UPDATE owned_vehicles SET stored = 0, parking = NULL WHERE TRIM(plate) = ?', { plate })
        out[plate] = { src = src, netId = false }
        valetPaid[src] = Config.Valet.garageFee
        return true, { mode = 'spawn', props = props }
    end
    if not o then -- at the impound lot: the valet pays the release fee and brings it
        local fee = Config.Impound.fee + Config.Valet.garageFee
        if not charge(xPlayer, fee, 'Kickstand Valet (impound pickup)') then return false, ("From the impound it's $%d (release fee included)."):format(fee) end
        -- Not registered? The impound lot issues a fresh temporary tag so the valet can ride it out.
        local okT, renewed = pcall(function() return exports.gmc_cityhall:RenewTempTag(plate) end)
        if okT and renewed then
            TriggerClientEvent('gmc_basics:notify', src, { title = 'Impound Lot', description = 'Issued a new temporary tag. Register it at City Hall before it runs out.', type = 'warning', duration = 9000 })
        end
        out[plate] = { src = src, netId = false }
        valetPaid[src] = fee
        return true, { mode = 'spawn', props = props }
    end
    local veh = o.netId and NetworkGetEntityFromNetworkId(o.netId)
    if veh and veh ~= 0 and DoesEntityExist(veh) then
        local seat = GetPedInVehicleSeat(veh, -1)
        if seat ~= 0 then
            return false, seat == GetPlayerPed(src) and 'You\'re already on it.' or 'Somebody is riding it right now.'
        end
        if #(GetEntityCoords(veh) - pos(src)) < Config.Valet.minDistance then
            return false, 'It\'s right here - it\'s marked on your map.'
        end
    end
    if not charge(xPlayer, Config.Valet.streetFee, 'Kickstand Valet') then return false, ('Picking it up from the street is $%d.'):format(Config.Valet.streetFee) end
    valetPaid[src] = Config.Valet.streetFee
    if veh and veh ~= 0 and DoesEntityExist(veh) then
        return true, { mode = 'existing', netId = o.netId, props = props }
    end
    o.src, o.netId = src, false
    return true, { mode = 'spawn', props = props }
end)

-- The existing vehicle is too far away for your game to grab: scrap it so a fresh copy can be brought.
lib.callback.register('gmc_property:valetReplace', function(src, plate)
    local o = out[trim(plate)]
    if not o then return false end
    local veh = o.netId and NetworkGetEntityFromNetworkId(o.netId)
    if veh and veh ~= 0 and DoesEntityExist(veh) then
        if GetPedInVehicleSeat(veh, -1) ~= 0 then return false end
        DeleteEntity(veh)
    end
    o.src, o.netId = src, false
    return true
end)

-- Vehicles that got wrecked or despawned go to the impound
CreateThread(function()
    while true do
        Wait(30000)
        for plate, o in pairs(out) do
            if o.netId then
                local veh = NetworkGetEntityFromNetworkId(o.netId)
                if not veh or veh == 0 or not DoesEntityExist(veh) or GetVehicleEngineHealth(veh) <= -3999.0 then
                    out[plate] = nil
                end
            elseif not GetPlayerName(o.src) then
                out[plate] = nil
            end
        end
    end
end)

-- Houses --------------------------------------------------------------------

local function bucketFor(identifier)
    if not buckets[identifier] then
        buckets[identifier] = nextBucket
        nextBucket = nextBucket + 1
    end
    return buckets[identifier]
end

lib.callback.register('gmc_property:buyHouse', function(src, houseId, fromPhone)
    local xPlayer = xp(src)
    local h = HOUSES[houseId]
    if not xPlayer or not h then return false, 'Not for sale.' end
    if not fromPhone and #(pos(src) - h.door) > 10.0 then return false, 'Go to the front door.' end
    local mine = owned[xPlayer.identifier] or {}
    if mine[houseId] then return false, 'You already own this place.' end
    local count = 0
    for _ in pairs(mine) do count = count + 1 end
    if count >= Config.MaxHouses then return false, 'You own every place you can right now.' end
    if xPlayer.getAccount('bank').money < h.price then return false, ('You need $%d in the bank.'):format(h.price) end
    xPlayer.removeAccountMoney('bank', h.price, 'Bought ' .. h.label)
    MySQL.insert.await('INSERT INTO gmc_houses (identifier, house_id) VALUES (?, ?)', { xPlayer.identifier, houseId })
    mine[houseId] = true
    owned[xPlayer.identifier] = mine
    return true
end)

lib.callback.register('gmc_property:enter', function(src, houseId)
    local xPlayer = xp(src)
    local h = HOUSES[houseId]
    if not xPlayer or not h or not (owned[xPlayer.identifier] or {})[houseId] then return false end
    if #(pos(src) - h.door) > 10.0 then return false end
    inside[src] = houseId
    SetPlayerRoutingBucket(src, bucketFor(xPlayer.identifier))
    return true
end)

lib.callback.register('gmc_property:leave', function(src)
    local xPlayer = xp(src)
    if not xPlayer then return false end
    local houseId = inside[src]
    if not houseId then -- logged off inside: put them at the door of a house they own
        for id in pairs(owned[xPlayer.identifier] or {}) do houseId = id break end
    end
    inside[src] = nil
    SetPlayerRoutingBucket(src, 0)
    local h = houseId and HOUSES[houseId]
    return h and h.door or Config.Garages[1].point
end)

AddEventHandler('playerDropped', function()
    local src = source
    inside[src] = nil
    for plate, o in pairs(out) do
        if o.src == src then
            if o.netId then
                local veh = NetworkGetEntityFromNetworkId(o.netId)
                if veh and veh ~= 0 and DoesEntityExist(veh) then DeleteEntity(veh) end
            end
            out[plate] = nil -- left out at logoff -> impound
        end
    end
end)
