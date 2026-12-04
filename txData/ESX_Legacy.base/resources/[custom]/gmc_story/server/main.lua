local ESX = exports['es_extended']:getSharedObject()
local A, M = Config.Arc1, Config.TestRide
local DEACON
for _, c in ipairs(A.clubs) do if c.id == Config.JoinClubId then DEACON = c end end

-- src -> { startedAt = os.time(), netId = bike network id or nil }
local active = {}

local function identifierOf(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    return xPlayer and xPlayer.identifier, xPlayer
end

local function mark(identifier, key)
    MySQL.insert.await('INSERT IGNORE INTO gmc_story (identifier, mission) VALUES (?, ?)', { identifier, key })
end

local function gameTime() return exports.gmc_time:GetTime() end

local function closedMsg()
    return ('Closed. Open %02d:00 - %02d:00 (it\'s %s).'):format(Config.ShopHours.open, Config.ShopHours.close, GmcTime.Format(gameTime()))
end

local function near(src, v, radius)
    return #(GetEntityCoords(GetPlayerPed(src)) - v.xyz) <= radius
end

local function ownClubOf(identifier)
    if GetResourceState('gmc_myclub') ~= 'started' then return false end
    local ok, c = pcall(function() return exports.gmc_myclub:GetClub(identifier) end)
    return ok and c and c.name or false
end

-- visited = clubs talked to (any order); joined = taken in by the join club
local function stateFor(src)
    local identifier = identifierOf(src)
    if not identifier then return false end
    local done = {}
    for _, row in ipairs(MySQL.query.await('SELECT mission FROM gmc_story WHERE identifier = ?', { identifier }) or {}) do
        done[row.mission] = true
    end
    local visited = {}
    for _, c in ipairs(A.clubs) do
        if done['a1_club_' .. c.id] then visited[c.id] = true end
    end
    return {
        bikeRegistered = done.a0_bike_registered == true,
        hasVest = done.a1_blank_vest == true,
        ownClub = ownClubOf(identifier),
        visited = visited,
        joined = done.a1_m1_done == true,
        testRideDone = done[M.id] == true,
        active = active[src] ~= nil,
    }
end

-- The Patch Maker (gmc_myclub) hands out the blank vest.
exports('GiveBlankVest', function(src)
    local identifier = identifierOf(src)
    if not identifier then return false end
    mark(identifier, 'a1_blank_vest')
    return true
end)

-- Mission 0: Getting a Ride ---------------------------------------------------

local Z = Config.Arc0
local purchased = {} -- bike netId -> identifier of the buyer (bill of sale)

local function randomPlate(prefix)
    local chars = 'ABCDEFGHJKLMNPRSTUVWXYZ'
    for _ = 1, 50 do
        local p = prefix
        while #p < 8 do
            if #p % 2 == 0 then
                p = p .. tostring(math.random(0, 9))
            else
                local i = math.random(1, #chars)
                p = p .. chars:sub(i, i)
            end
        end
        if not MySQL.scalar.await('SELECT 1 FROM owned_vehicles WHERE plate = ?', { p }) then return p end
    end
    return prefix .. tostring(math.random(100000, 999999)):sub(1, 8 - #prefix)
end

lib.callback.register('gmc_story:buyBike', function(src, index)
    local bike = Z.dealer.bikes[index]
    local _, xPlayer = identifierOf(src)
    if not bike or not xPlayer then return false, 'Huh?' end
    if not ShopsOpen(gameTime()) then return false, closedMsg() end
    if not near(src, Z.dealer.coords, 8.0) then return false, 'Come over here if you want to talk.' end
    if xPlayer.getAccount('bank').money < bike.price then
        return false, ('That one\'s $%d. Your bank says no.'):format(bike.price)
    end
    xPlayer.removeAccountMoney('bank', bike.price, 'Earl\'s Used Bikes: ' .. bike.label)
    print(('[gmc_story] %s bought a %s for $%d'):format(GetPlayerName(src), bike.label, bike.price))
    return true, 'TEMP' .. tostring(math.random(1000, 9999))
end)

-- Cars from Earl: paid from the bank, registered on the spot and saved to your vehicles.
lib.callback.register('gmc_story:buyCar', function(src, index)
    local car = Z.dealer.cars and Z.dealer.cars[index]
    local identifier, xPlayer = identifierOf(src)
    if not car or not xPlayer then return false, 'Huh?' end
    if not ShopsOpen(gameTime()) then return false, closedMsg() end
    if not near(src, Z.dealer.coords, 30.0) then return false, 'Come over here if you want to talk.' end
    if xPlayer.getAccount('bank').money < car.price then
        return false, ('That one\'s $%d. Your bank says no.'):format(car.price)
    end
    local plate = randomPlate('')
    local props = { model = car.model, plate = plate }
    xPlayer.removeAccountMoney('bank', car.price, 'Earl\'s Used Bikes: ' .. car.label)
    MySQL.insert.await('INSERT INTO owned_vehicles (owner, plate, vehicle, type, stored) VALUES (?, ?, ?, ?, 0)',
        { identifier, plate, json.encode(props), 'car' })
    print(('[gmc_story] %s bought a %s for $%d, plate %s'):format(GetPlayerName(src), car.label, car.price, plate))
    return true, plate
end)

-- garages need to know the new car is out on the street
RegisterNetEvent('gmc_story:boughtCarSpawned', function(plate, netId)
    if type(plate) ~= 'string' or type(netId) ~= 'number' then return end
    local src = source
    pcall(function() exports.gmc_property:MarkOut(src, plate, netId) end)
end)

RegisterNetEvent('gmc_story:boughtBikeSpawned', function(netId)
    local identifier = identifierOf(source)
    if identifier and type(netId) == 'number' then purchased[netId] = identifier end
end)

lib.callback.register('gmc_story:registerBike', function(src, where)
    local loc = Z.registration[where]
    local s = stateFor(src)
    local identifier, xPlayer = identifierOf(src)
    if not loc or not s or not xPlayer then return false, 'Not now.' end
    if s.bikeRegistered then return false, 'Your bike is already registered. Type /bike if you lost it.' end
    if not ShopsOpen(gameTime()) then return false, closedMsg() end
    if not near(src, loc.coords, loc.radius + 5.0) then return false, 'Ride it here first.' end

    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped then return false, 'You need to be riding the bike.' end
    if GetVehicleType(veh) ~= 'bike' then return false, 'That\'s not a motorcycle.' end

    local netId = NetworkGetNetworkIdFromEntity(veh)
    local bought = purchased[netId] == identifier
    if where == 'cityhall' and not bought then
        return false, 'Clerk: "No bill of sale, and this bike is flagged as stolen. I didn\'t see you. Leave."'
    end
    if xPlayer.getAccount('bank').money < loc.fee then
        return false, ('That costs $%d and you can\'t cover it.'):format(loc.fee)
    end

    local plate = randomPlate(where == 'cityhall' and 'LS' or '')
    local c1, c2 = GetVehicleColours(veh)
    if where == 'spray' then
        c1 = loc.colours[math.random(1, #loc.colours)]
        c2 = c1
    end
    local props = { model = GetEntityModel(veh), plate = plate, color1 = c1, color2 = c2 }

    xPlayer.removeAccountMoney('bank', loc.fee, ('%s: bike registration'):format(loc.label))
    MySQL.insert.await('INSERT INTO owned_vehicles (owner, plate, vehicle, type, stored) VALUES (?, ?, ?, ?, 0)',
        { identifier, plate, json.encode(props), 'car' })
    mark(identifier, 'a0_bike_registered')
    purchased[netId] = nil
    -- garages know this bike is out on the street (so it can't be duplicated)
    pcall(function() exports.gmc_property:MarkOut(src, plate, netId) end)
    print(('[gmc_story] %s registered a bike at %s, plate %s'):format(GetPlayerName(src), loc.label, plate))
    return true, props
end)

-- /bike: bring your registered bike to you
lib.callback.register('gmc_story:getMyBike', function(src)
    local identifier = identifierOf(src)
    if not identifier then return false end
    local row = MySQL.single.await('SELECT vehicle FROM owned_vehicles WHERE owner = ? AND vehicle LIKE ? LIMIT 1',
        { identifier, '%"color1"%' })
    return row and json.decode(row.vehicle) or false
end)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_story (
        identifier VARCHAR(60) NOT NULL,
        mission VARCHAR(40) NOT NULL,
        completed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (identifier, mission)
    )]])
    print('[gmc_story] ready')
end)

lib.callback.register('gmc_story:getState', function(src)
    return stateFor(src)
end)

lib.callback.register('gmc_story:visitClub', function(src, index)
    local s = stateFor(src)
    local club = A.clubs[index]
    if not s or not s.bikeRegistered or not s.hasVest or s.ownClub or not club or s.visited[club.id] then return false end
    if not IsPartyNight(club, gameTime()) then return false end
    if not near(src, club.coords, 8.0) then return false end
    local identifier = identifierOf(src)
    mark(identifier, 'a1_club_' .. club.id)
    if club.outcome == 'join' then
        exports.gmc_club:JoinClub(src)
        exports.gmc_club:AddRep(identifier, A.joinRep)
        mark(identifier, 'a1_m1_done')
    end
    print(('[gmc_story] %s visited %s (%s)'):format(GetPlayerName(src), club.club, club.outcome))
    return stateFor(src)
end)

lib.callback.register('gmc_story:startTestRide', function(src)
    local s = stateFor(src)
    if not s then return false, 'Not loaded yet.' end
    if not s.joined then return false, 'Who are you?' end
    if s.testRideDone then return false, 'You already did this.' end
    if active[src] then return false, 'You are already on it.' end
    if not IsPartyNight(DEACON, gameTime()) then return false, ('Deacon isn\'t here. Come to the %s night party.'):format(GmcTime.Days[DEACON.night]) end
    if not near(src, DEACON.coords, 6.0) then return false, 'Get closer to Deacon.' end
    active[src] = { startedAt = os.time() }
    return true
end)

RegisterNetEvent('gmc_story:bikeSpawned', function(netId)
    local a = active[source]
    if a and type(netId) == 'number' then a.netId = netId end
end)

lib.callback.register('gmc_story:completeTestRide', function(src)
    local a = active[src]
    if not a then return false, 'You are not on a job.' end
    if os.time() - a.startedAt > M.timeLimit + 30 then
        active[src] = nil
        return false, 'Too slow. Deacon doesn\'t wait.'
    end
    if not near(src, DEACON.coords, M.deliverRadius + 7.0) then return false, 'Bring it to Deacon.' end

    local veh = GetVehiclePedIsIn(GetPlayerPed(src), false)
    if veh == 0 or not a.netId or NetworkGetNetworkIdFromEntity(veh) ~= a.netId then
        return false, 'You need to be ON his bike.'
    end
    local body = GetVehicleBodyHealth(veh)
    if body < M.minBodyHealth then
        active[src] = nil
        return false, 'You wrecked his bike.'
    end

    local identifier, xPlayer = identifierOf(src)
    active[src] = nil
    mark(identifier, M.id)
    exports.gmc_club:JoinClub(src) -- no-op if already in
    exports.gmc_club:AddRep(identifier, M.rewardRep)
    xPlayer.addMoney(M.rewardMoney, 'Gentlemen MC: The Test Ride')
    print(('[gmc_story] %s completed %s (bike body %.0f)'):format(GetPlayerName(src), M.id, body))
    return true
end)

RegisterNetEvent('gmc_story:failTestRide', function()
    active[source] = nil
end)

AddEventHandler('playerDropped', function()
    active[source] = nil
end)
