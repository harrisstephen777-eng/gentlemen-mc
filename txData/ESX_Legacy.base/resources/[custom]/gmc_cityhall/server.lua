local ESX = exports['es_extended']:getSharedObject()
local C = Config

local function trim(p) return p and (p:gsub('^%s+', ''):gsub('%s+$', '')) or '' end
local function tagSeconds() return C.Registration.hours * 60 * GmcTime.SecondsPerGameMinute end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_vehicle_papers (
        plate VARCHAR(12) NOT NULL PRIMARY KEY,
        owner VARCHAR(60) NOT NULL,
        label VARCHAR(60) NOT NULL,
        kind VARCHAR(8) NOT NULL,
        bought_at INT NOT NULL,
        registered TINYINT NOT NULL DEFAULT 0
    )]])
    print('[gmc_cityhall] ready')
end)

local function hasLicense(identifier, t)
    return MySQL.scalar.await('SELECT 1 FROM user_licenses WHERE owner = ? AND type = ? LIMIT 1', { identifier, t }) ~= nil
end

local function charge(xPlayer, amount, why)
    if xPlayer.getAccount('money').money >= amount then xPlayer.removeAccountMoney('money', amount, why) return true end
    if xPlayer.getAccount('bank').money >= amount then xPlayer.removeAccountMoney('bank', amount, why) return true end
    return false
end

local function isOpen()
    local t = exports.gmc_time:GetTime()
    return t and t.hour >= C.CityHall.hours[1] and t.hour < C.CityHall.hours[2]
end

local function nearClerk(src)
    return #(GetEntityCoords(GetPlayerPed(src)) - C.CityHall.clerk.xyz) < 8.0
end

local function paperView(r)
    local left = r.bought_at + tagSeconds() - os.time()
    return { plate = trim(r.plate), label = r.label, kind = r.kind, registered = r.registered == 1, left = left, overdue = r.registered ~= 1 and left <= 0 }
end

-- Earl (gmc_story) calls this when you buy a vehicle.
exports('IssueTempTag', function(src, plate, label, kind)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end
    MySQL.insert.await('REPLACE INTO gmc_vehicle_papers (plate, owner, label, kind, bought_at, registered) VALUES (?, ?, ?, ?, ?, 0)',
        { trim(plate), xPlayer.identifier, label, kind, os.time() })
    TriggerClientEvent('gmc_cityhall:refresh', src, ('%s: temporary tag %s'):format(label, trim(plate)))
    return true
end)

-- The impound lot hands out a fresh temporary tag when the valet picks up an
-- unregistered vehicle. Returns true if a new tag was issued.
exports('RenewTempTag', function(plate)
    local changed = MySQL.update.await('UPDATE gmc_vehicle_papers SET bought_at = ? WHERE plate = ? AND registered = 0', { os.time(), trim(plate) })
    return (changed or 0) > 0
end)

-- Unregistered AND the temporary tag has run out (a valid temp tag is still street-legal).
exports('TagExpired', function(plate)
    local r = MySQL.single.await('SELECT bought_at, registered FROM gmc_vehicle_papers WHERE plate = ?', { trim(plate) })
    return r ~= nil and r.registered ~= 1 and r.bought_at + tagSeconds() - os.time() <= 0
end)

-- The impound won't hand back a vehicle that isn't registered.
exports('IsUnregistered', function(plate)
    return MySQL.scalar.await('SELECT 1 FROM gmc_vehicle_papers WHERE plate = ? AND registered = 0', { trim(plate) }) ~= nil
end)

lib.callback.register('gmc_cityhall:mine', function(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end
    local papers = {}
    for _, r in ipairs(MySQL.query.await('SELECT * FROM gmc_vehicle_papers WHERE owner = ?', { xPlayer.identifier }) or {}) do
        papers[#papers + 1] = paperView(r)
    end
    return {
        papers = papers,
        drive = hasLicense(xPlayer.identifier, 'drive'),
        drive_bike = hasLicense(xPlayer.identifier, 'drive_bike'),
        weapon = hasLicense(xPlayer.identifier, C.GunLicense.type),
        open = isOpen(),
    }
end)

lib.callback.register('gmc_cityhall:license', function(src, which)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false, 'Not now.' end
    local atGunStore = which == 'weapon' and #(GetEntityCoords(GetPlayerPed(src)) - C.GunCounter.coords.xyz) < 6.0
    if not atGunStore then
        if not isOpen() then return false, ('City Hall is closed. Open %02d:00 - %02d:00.'):format(C.CityHall.hours[1], C.CityHall.hours[2]) end
        if not nearClerk(src) then return false, 'Talk to the clerk.' end
    end
    local id = xPlayer.identifier
    if which == 'drive' then
        if hasLicense(id, 'drive') then return false, 'You already have a driver\'s license.' end
        if not charge(xPlayer, C.DriverLicense.price, 'City Hall: driver\'s license') then return false, ('That\'s $%d.'):format(C.DriverLicense.price) end
        for _, t in ipairs(C.DriverLicense.types) do
            MySQL.insert.await('INSERT INTO user_licenses (type, owner) VALUES (?, ?)', { t, id })
        end
    elseif which == 'weapon' then
        if hasLicense(id, C.GunLicense.type) then return false, 'You already have a gun license.' end
        if not hasLicense(id, 'drive') then return false, 'I need to see ID first. Get your driver\'s license, then come back.' end
        if GetPlayerWantedLevel(src) > 0 then return false, 'Background check came back... the police are looking for you. No.' end
        if not charge(xPlayer, C.GunLicense.price, 'City Hall: gun license') then return false, ('That\'s $%d.'):format(C.GunLicense.price) end
        MySQL.insert.await('INSERT INTO user_licenses (type, owner) VALUES (?, ?)', { C.GunLicense.type, id })
    else
        return false, 'Huh?'
    end
    print(('[gmc_cityhall] %s got license: %s'):format(GetPlayerName(src), which))
    return true
end)

lib.callback.register('gmc_cityhall:register', function(src, plate)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false, 'Not now.' end
    if not isOpen() then return false, ('City Hall is closed. Open %02d:00 - %02d:00.'):format(C.CityHall.hours[1], C.CityHall.hours[2]) end
    if not nearClerk(src) then return false, 'Talk to the clerk.' end
    plate = trim(plate)
    local r = MySQL.single.await('SELECT * FROM gmc_vehicle_papers WHERE plate = ? AND owner = ?', { plate, xPlayer.identifier })
    if not r then return false, 'There\'s no bill of sale for that one in your name.' end
    if r.registered == 1 then return false, 'That one is already registered.' end
    if not hasLicense(xPlayer.identifier, 'drive') then return false, 'You need a driver\'s license before you can register a vehicle.' end
    if not charge(xPlayer, C.Registration.fee, 'City Hall: registration ' .. plate) then return false, ('Registration is $%d.'):format(C.Registration.fee) end
    MySQL.update.await('UPDATE gmc_vehicle_papers SET registered = 1 WHERE plate = ?', { plate })
    if r.kind == 'bike' then pcall(function() exports.gmc_story:BikeRegistered(src) end) end
    print(('[gmc_cityhall] %s registered %s (%s)'):format(GetPlayerName(src), r.label, plate))
    return true, r.kind
end)

-- Pull-over outcomes. The server re-checks everything.
lib.callback.register('gmc_cityhall:pulledOver', function(src, plate, netId, isBike)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end
    plate = trim(plate or '')
    local out = { towed = false, jailed = 0, fine = 0, problems = {} }
    local r = plate ~= '' and MySQL.single.await('SELECT * FROM gmc_vehicle_papers WHERE plate = ?', { plate })
    if r and paperView(r).overdue then out.problems[#out.problems + 1] = 'unregistered' end
    local need = isBike and 'drive_bike' or 'drive'
    if not hasLicense(xPlayer.identifier, need) then out.problems[#out.problems + 1] = 'nolicense' end
    if #out.problems > 0 then
        local veh = NetworkGetEntityFromNetworkId(netId or 0)
        if veh and veh ~= 0 and DoesEntityExist(veh) then DeleteEntity(veh) end
        local owned = MySQL.update.await('UPDATE owned_vehicles SET stored = 0, parking = NULL WHERE TRIM(plate) = ?', { plate })
        if owned and owned > 0 then pcall(function() exports.gmc_property:MarkTowed(plate) end) end
        out.towed = true
        local fine = C.PullOver.fine * #out.problems
        local bank = xPlayer.getAccount('bank').money
        out.fine = math.min(bank, fine)
        if out.fine > 0 then xPlayer.removeAccountMoney('bank', out.fine, 'Traffic stop fine') end
        out.jailed = C.PullOver.jailSeconds * #out.problems
        local ok, given = pcall(function() return exports.gmc_law:Jail(src, out.jailed) end)
        if not ok or not given then out.jailed = 0
        elseif type(given) == 'number' then out.jailed = given end -- longer for repeat offenders
    end
    print(('[gmc_cityhall] %s pulled over (%s): %s'):format(GetPlayerName(src), plate, #out.problems > 0 and table.concat(out.problems, '+') or 'clean'))
    return out
end)

-- server console only (testing): start a traffic stop on everyone driving
RegisterCommand('gmcpullover', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_cityhall:testStop', -1)
end, true)
