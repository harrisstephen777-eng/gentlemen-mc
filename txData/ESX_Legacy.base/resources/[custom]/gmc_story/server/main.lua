local ESX = exports['es_extended']:getSharedObject()
local A, M = Config.Arc1, Config.TestRide
local CLUB_BY_ID = {}
for _, c in ipairs(A.clubs) do CLUB_BY_ID[c.id] = c end

-- the story club you were taken into (gives the test ride), or nil
local function memberOf(identifier)
    if GetResourceState('gmc_club') ~= 'started' then return nil end
    local ok, m = pcall(function() return exports.gmc_club:GetMember(identifier) end)
    return ok and m or nil
end
local function myLeader(identifier)
    local m = memberOf(identifier)
    return m and CLUB_BY_ID[m.clubId] or nil
end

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

-- Indoor clubhouses: the client says which club's clubhouse you walked into.
-- Kept in the player's state bag (gmcInside = club id) so gmc_turf can see it too.
RegisterNetEvent('gmc_story:inside', function(clubId)
    local src = source
    local ok = false
    if clubId then
        for _, c in ipairs(A.clubs) do
            if c.id == clubId and c.inside then
                local e = A.interiors[c.inside].entry
                -- only from the club's door or already inside the interior
                ok = near(src, c.coords, 10.0) or near(src, e, 60.0)
            end
        end
    end
    Player(src).state:set('gmcInside', ok and clubId or false, true)
end)

-- near a club: at its clubhouse door/spot, or inside its clubhouse
local function nearClub(src, club, radius)
    if club.inside and Player(src).state.gmcInside == club.id then
        return near(src, A.interiors[club.inside].entry, 60.0)
    end
    return near(src, club.coords, radius)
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
        hasBike = done.a0_bike_registered == true
            or MySQL.scalar.await("SELECT 1 FROM gmc_vehicle_papers WHERE owner = ? AND kind = 'bike' LIMIT 1", { identifier }) ~= nil,
        hasVest = done.a1_blank_vest == true,
        ownClub = ownClubOf(identifier),
        visited = visited,
        joined = done.a1_m1_done == true and myLeader(identifier) ~= nil,
        clubId = (memberOf(identifier) or {}).clubId,
        rank = (memberOf(identifier) or {}).rank,
        rep = (memberOf(identifier) or {}).rep,
        strikes = (memberOf(identifier) or {}).strikes,
        churchReady = (memberOf(identifier) or {}).churchReady == true,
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

-- Bikes: the three up front plus every bike parked on the lot (priced by model).
local function bikeByModel(model)
    for _, b in ipairs(Z.dealer.bikes) do if b.model == model then return b end end
    local c = Z.dealer.lot and Z.dealer.lot.bikeCatalog and Z.dealer.lot.bikeCatalog[model]
    if c then return { model = model, label = c.label, price = c.price } end
end

-- Everything from Earl: paid from the bank, saved to your vehicles with a
-- temporary tag. City Hall (gmc_cityhall) registers it within 24 game hours.
local function sell(src, item, kind)
    local identifier, xPlayer = identifierOf(src)
    if not item or not xPlayer then return false, 'Huh?' end
    if not ShopsOpen(gameTime()) then return false, closedMsg() end
    if not near(src, Z.dealer.coords, 30.0) then return false, 'Come over here if you want to talk.' end
    if xPlayer.getAccount('bank').money < item.price then
        return false, ('That one\'s $%d. Your bank says no.'):format(item.price)
    end
    local plate = randomPlate('')
    xPlayer.removeAccountMoney('bank', item.price, 'Earl\'s Used Bikes: ' .. item.label)
    MySQL.insert.await('INSERT INTO owned_vehicles (owner, plate, vehicle, type, stored) VALUES (?, ?, ?, ?, 0)',
        { identifier, plate, json.encode({ model = item.model, plate = plate }), 'car' })
    pcall(function() exports.gmc_cityhall:IssueTempTag(src, plate, item.label, kind) end)
    print(('[gmc_story] %s bought a %s for $%d, temp tag %s'):format(GetPlayerName(src), item.label, item.price, plate))
    return true, plate
end

lib.callback.register('gmc_story:buyBike', function(src, model)
    return sell(src, bikeByModel(model), 'bike')
end)

lib.callback.register('gmc_story:buyCar', function(src, index)
    return sell(src, Z.dealer.cars and Z.dealer.cars[index], 'car')
end)

-- garages need to know the new vehicle is out on the street; keep its lot paint job
RegisterNetEvent('gmc_story:boughtSpawned', function(plate, netId, color1, color2)
    if type(plate) ~= 'string' or type(netId) ~= 'number' then return end
    local src = source
    local identifier = identifierOf(src)
    pcall(function() exports.gmc_property:MarkOut(src, plate, netId) end)
    if identifier and type(color1) == 'number' and type(color2) == 'number' then
        local row = MySQL.single.await('SELECT vehicle FROM owned_vehicles WHERE owner = ? AND plate = ?', { identifier, plate })
        if row then
            local props = json.decode(row.vehicle or '{}') or {}
            props.color1, props.color2 = color1, color2
            MySQL.update.await('UPDATE owned_vehicles SET vehicle = ? WHERE plate = ?', { json.encode(props), plate })
        end
    end
end)

-- City Hall registered a bike you bought: Mission 0 done.
exports('BikeRegistered', function(src)
    local identifier = identifierOf(src)
    if not identifier then return end
    mark(identifier, 'a0_bike_registered')
    TriggerClientEvent('gmc_story:bikeRegistered', src)
end)

-- Paint & Spray: a bike with no papers (taken off the street) gets new paint and plates.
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
    local current = (GetVehicleNumberPlateText(veh) or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if MySQL.scalar.await('SELECT 1 FROM owned_vehicles WHERE TRIM(plate) = ?', { current }) then
        return false, 'This one has papers. Take them to City Hall - I only do bikes with no history.'
    end
    if xPlayer.getAccount('bank').money < loc.fee then
        return false, ('That costs $%d and you can\'t cover it.'):format(loc.fee)
    end

    local netId = NetworkGetNetworkIdFromEntity(veh)
    local plate = randomPlate('')
    local c1 = loc.colours[math.random(1, #loc.colours)]
    local props = { model = GetEntityModel(veh), plate = plate, color1 = c1, color2 = c1 }

    xPlayer.removeAccountMoney('bank', loc.fee, ('%s: bike registration'):format(loc.label))
    MySQL.insert.await('INSERT INTO owned_vehicles (owner, plate, vehicle, type, stored) VALUES (?, ?, ?, ?, 0)',
        { identifier, plate, json.encode(props), 'car' })
    mark(identifier, 'a0_bike_registered')
    -- garages know this bike is out on the street (so it can't be duplicated)
    pcall(function() exports.gmc_property:MarkOut(src, plate, netId) end)
    print(('[gmc_story] %s registered a bike at %s, plate %s'):format(GetPlayerName(src), loc.label, plate))
    return true, props
end)

-- /bike: bring your registered bike to you (a sprayed one, or one registered at City Hall)
lib.callback.register('gmc_story:getMyBike', function(src)
    local identifier = identifierOf(src)
    if not identifier then return false end
    local row = MySQL.single.await([[SELECT ov.vehicle FROM owned_vehicles ov
        LEFT JOIN gmc_vehicle_papers p ON p.plate = ov.plate
        WHERE ov.owner = ? AND ((p.kind = 'bike' AND p.registered = 1) OR (p.plate IS NULL AND ov.vehicle LIKE ?)) LIMIT 1]],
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
    if not s or not s.hasBike or not s.hasVest or s.ownClub or not club or s.visited[club.id] then return false end
    if not nearClub(src, club, 8.0) then return false end
    local identifier = identifierOf(src)
    mark(identifier, 'a1_club_' .. club.id)
    pcall(function() exports.gmc_turf:AddStanding(identifier, club.id, 3) end) -- they know your face now
    print(('[gmc_story] %s met %s'):format(GetPlayerName(src), club.club))
    return stateFor(src)
end)

lib.callback.register('gmc_story:startTestRide', function(src)
    local s = stateFor(src)
    if not s then return false, 'Not loaded yet.' end
    if not s.joined then return false, 'Who are you?' end
    if s.testRideDone then return false, 'You already did this.' end
    if active[src] then return false, 'You are already on it.' end
    local DEACON = myLeader(identifierOf(src))
    if not DEACON then return false, 'Who are you?' end
    if not nearClub(src, DEACON, 6.0) then return false, ('Get closer to %s.'):format(DEACON.leader) end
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
        return false, 'Too slow. Nobody waits that long.'
    end
    local DEACON = myLeader(identifierOf(src))
    if not DEACON or not near(src, DEACON.coords, M.deliverRadius + 7.0) then return false, 'Bring it back to the clubhouse.' end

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
    exports.gmc_club:AddRep(identifier, M.rewardRep)
    xPlayer.addMoney(M.rewardMoney, 'The Test Ride')
    print(('[gmc_story] %s completed %s (bike body %.0f)'):format(GetPlayerName(src), M.id, body))
    return true
end)

RegisterNetEvent('gmc_story:failTestRide', function()
    active[source] = nil
end)

AddEventHandler('playerDropped', function()
    active[source] = nil
end)

-- Party attendance (phone calendar) ----------------------------------------
-- A party counts as attended once you've hung out at that clubhouse for a
-- while during it. Every party since your first day on the calendar that you
-- didn't show up to counts as missed.

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_party_log (
        identifier VARCHAR(60) NOT NULL,
        club_id VARCHAR(30) NOT NULL,
        party_day INT NOT NULL,
        PRIMARY KEY (identifier, club_id, party_day)
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_party_start (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        first_day INT NOT NULL
    )]])
end)

local function firstDay(identifier, today)
    local d = MySQL.scalar.await('SELECT first_day FROM gmc_party_start WHERE identifier = ?', { identifier })
    if d then return d end
    MySQL.insert.await('INSERT IGNORE INTO gmc_party_start (identifier, first_day) VALUES (?, ?)', { identifier, today })
    return today
end

lib.callback.register('gmc_story:attend', function(src, index)
    local identifier = identifierOf(src)
    local club = A.clubs[index]
    local t = gameTime()
    if not identifier or not club or not IsPartyNight(club, t) then return false end
    if not nearClub(src, club, 60.0) then return false end
    local pd = GmcTime.PartyDay(t)
    -- your own club called a mandatory for this party: it counts as the club's party (2026-12-06)
    pcall(function() exports.gmc_myclub:MandatoryAttended(src, club.id, pd) end)
    -- update.await returns the rows changed: 0 = already counted for this party
    local changed = MySQL.update.await('INSERT IGNORE INTO gmc_party_log (identifier, club_id, party_day) VALUES (?, ?, ?)',
        { identifier, club.id, pd })
    firstDay(identifier, t.abs)
    if (changed or 0) > 0 then
        pcall(function() exports.gmc_turf:AddStanding(identifier, club.id, 5) end)
        local m = memberOf(identifier)
        if m and m.clubId == club.id then pcall(function() exports.gmc_club:AddRep(identifier, 10) end) end -- your own club's party
        pcall(function() exports.gmc_turf:Participated(src, club.id) end) -- they may decide they want you
        return true, true
    end
    return true, false
end)

-- Last parties (newest first): { day, date, club, holiday, status = attended | missed | tonight }
lib.callback.register('gmc_story:partyHistory', function(src, limit)
    local identifier = identifierOf(src)
    local t = gameTime()
    if not identifier or not t or not t.abs then return {} end
    local start = firstDay(identifier, t.abs)
    local went = {}
    for _, r in ipairs(MySQL.query.await('SELECT club_id, party_day FROM gmc_party_log WHERE identifier = ? AND party_day >= ?',
        { identifier, t.abs - 30 }) or {}) do
        went[r.club_id .. ':' .. r.party_day] = true
    end
    local current = GmcTime.PartyDay(t)
    local out = {}
    limit = math.min(tonumber(limit) or 12, 40)
    for d = t.abs, math.max(start, t.abs - 30), -1 do
        local holiday = GmcTime.HolidayOn(d)
        -- a party that hasn't started yet tonight isn't history
        if d < t.abs or current == d then
            for _, c in ipairs(A.clubs) do
                if holiday or d % 7 == c.night then
                    local status = went[c.id .. ':' .. d] and 'attended' or (current == d and 'tonight' or 'missed')
                    out[#out + 1] = { day = d, date = GmcTime.FormatDate(d), club = c.club, holiday = holiday, status = status }
                    if #out >= limit then return out end
                end
            end
        end
    end
    return out
end)


-- gmc_turf: a club's invitation was accepted -> "Looking for a Home" is done
exports('MarkJoined', function(src)
    local identifier = identifierOf(src)
    if not identifier then return false end
    mark(identifier, 'a1_m1_done')
    TriggerClientEvent('gmc_story:refresh', src, 'joined')
    return true
end)

-- gmc_turf: has the Patch Maker given you a blank vest (looking for a club)?
exports('HasVest', function(src)
    local s = stateFor(src)
    return s and s.hasVest and not s.ownClub or false
end)


-- server console: where is everyone standing (for placing things)
RegisterCommand('gmcwhere', function(src)
    if src ~= 0 then return end
    for _, id in ipairs(GetPlayers()) do
        local ped = GetPlayerPed(id)
        local p = GetEntityCoords(ped)
        print(('[gmc_story] %s at vector4(%.1f, %.1f, %.1f, %.1f)'):format(GetPlayerName(id), p.x, p.y, p.z, GetEntityHeading(ped)))
    end
end, true)

-- server console: where is a vehicle (by plate), for placing things beside it
RegisterCommand('gmcfindveh', function(src, args)
    if src ~= 0 then return end
    local want = (args[1] or ''):upper()
    for _, veh in ipairs(GetAllVehicles()) do
        local plate = (GetVehicleNumberPlateText(veh) or ''):gsub('^%s+', ''):gsub('%s+$', '')
        if want == '' or plate == want then
            local p = GetEntityCoords(veh)
            print(('[gmc_story] vehicle %s model %s at vector4(%.1f, %.1f, %.1f, %.1f)'):format(plate, GetEntityModel(veh), p.x, p.y, p.z, GetEntityHeading(veh)))
        end
    end
end, true)

-- Club bike rows: each club parks its bikes in a line beside the spot saved here.
-- Server console: gmcbikerow <clubId> [playerId]  - uses that player's current
-- (or last) vehicle as the first spot of the row, facing the way it's parked.
local function loadBikeRows()
    local raw = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'bike_rows' })
    GlobalState.gmcBikeRows = raw and json.decode(raw) or {}
end
MySQL.ready(function() loadBikeRows() end)

RegisterCommand('gmcbikerow', function(src, args)
    if src ~= 0 then return end
    local clubId = args[1]
    local known = false
    for _, c in ipairs(A.clubs) do if c.id == clubId then known = true end end
    if not known then print('[gmc_story] usage: gmcbikerow <clubId> [playerId]  (club ids: rust_devils iron_saints black_vultures coyote_kings steel_pilgrims)') return end
    local pid = args[2] or GetPlayers()[1]
    local ped = pid and GetPlayerPed(pid)
    if not ped or ped == 0 then print('[gmc_story] no such player') return end
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then veh = GetVehiclePedIsIn(ped, true) end
    if veh == 0 then print('[gmc_story] that player has no current or last vehicle') return end
    local p = GetEntityCoords(veh)
    local rows = GlobalState.gmcBikeRows or {}
    rows[clubId] = { x = p.x, y = p.y, z = p.z, h = GetEntityHeading(veh) }
    GlobalState.gmcBikeRows = rows
    MySQL.query.await('INSERT INTO gmc_settings (setting_key, setting_value) VALUES (?, ?) ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)',
        { 'bike_rows', json.encode(rows) })
    TriggerClientEvent('gmc_story:rebuildScenes', -1)
    print(('[gmc_story] %s bike row starts at %.1f, %.1f heading %.1f'):format(clubId, p.x, p.y, rows[clubId].h))
end, true)

-- console: gmcenter <clubId> | gmcenter out  (test the clubhouse doors)
RegisterCommand('gmcenter', function(src, args)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_story:devEnter', -1, args[1] or 'out')
end, true)

-- for server/jobs.lua (the prospect jobs)
StoryNearClub = nearClub


-- You started a fight with a club's members at their clubhouse (2026-12-05).
-- They remember it; if it's your own club, that's a brother you put hands on.
local lastAssault = {}
RegisterNetEvent('gmc_story:assault', function(clubId, killed, officer)
    local src = source
    local c = CLUB_BY_ID[clubId]
    local id = identifierOf(src)
    if not c or not id then return end
    local k = id .. clubId .. tostring(killed)
    if not killed and lastAssault[k] and os.time() - lastAssault[k] < 60 then return end
    lastAssault[k] = os.time()
    if GetResourceState('gmc_turf') == 'started' then
        pcall(function() exports.gmc_turf:AddStanding(id, clubId, killed and -20 or -6) end)
    end
    local m = memberOf(id)
    if m and m.clubId == clubId then
        if (m.rank or 0) < 2 then
            pcall(function() exports.gmc_club:AddStrike(id, killed and 'killed a brother' or 'put hands on a brother') end)
        else
            pcall(function() exports.gmc_club:AddRep(id, killed and -60 or -15) end)
        end
    end
    -- killing an officer: the whole club wants you dead (a feud in gmc_gangs), and the club loses a man
    if killed and GetResourceState('gmc_turf') == 'started' then
        pcall(function() exports.gmc_turf:SetClubMembers(clubId, math.max(0, exports.gmc_turf:ClubMembers(clubId) - 1), false) end)
    end
    if killed and officer and GetResourceState('gmc_gangs') == 'started' then
        pcall(function() exports.gmc_gangs:MarkFor(id, clubId, ('You killed %s, %s.'):format(c.leader, c.title)) end)
    end
    print(('[gmc_story] %s %s a %s %s'):format(GetPlayerName(src), killed and 'killed' or 'fought', c.club, officer and 'OFFICER' or 'member'))
end)
