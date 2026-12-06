local ESX = exports['es_extended']:getSharedObject()

-- src -> { identifier, remaining = seconds }
local jailed = {}

local function charge(xPlayer, amount, reason)
    amount = math.floor(amount)
    if amount <= 0 then return 0 end
    local bank = xPlayer.getAccount('bank').money
    local take = math.min(bank, amount)
    if take > 0 then xPlayer.removeAccountMoney('bank', take, reason) end
    return take
end

local function saveJail(identifier, remaining)
    if remaining and remaining > 0 then
        MySQL.insert('INSERT INTO gmc_jail (identifier, remaining) VALUES (?, ?) ON DUPLICATE KEY UPDATE remaining = VALUES(remaining)',
            { identifier, remaining })
    else
        MySQL.update('DELETE FROM gmc_jail WHERE identifier = ?', { identifier })
    end
end

local function startJail(src, identifier, seconds)
    -- (2026-12-06) broke out last time? the time you owed comes back, plus the escape penalty
    local owed = MySQL.scalar.await('SELECT remaining FROM gmc_escaped WHERE identifier = ?', { identifier })
    if owed then
        seconds = seconds + owed + Config.Escape.penaltySeconds
        MySQL.update.await('DELETE FROM gmc_escaped WHERE identifier = ?', { identifier })
        TriggerClientEvent('gmc_basics:notify', src, { title = 'Bolingbroke Penitentiary', type = 'error', duration = 12000,
            description = ('Welcome back. The %d min you owed from your breakout is back on - plus %d min for the escape.'):format(math.ceil(owed / 60), Config.Escape.penaltySeconds // 60) })
    end
    jailed[src] = { identifier = identifier, remaining = seconds }
    saveJail(identifier, seconds)
    TriggerClientEvent('gmc_law:jail', src, seconds)
end

-- Criminal record: repeat offenders do longer time.
-- Returns the sentence to serve, which offense this is (1 = first), and the multiplier.
local function sentence(identifier, baseSeconds)
    local R = Config.Record
    local now = os.time()
    local row = MySQL.single.await('SELECT arrests, last_arrest FROM gmc_record WHERE identifier = ?', { identifier })
    local priors = row and row.arrests or 0
    if row and now - row.last_arrest > R.cleanAfterDays * 86400 then priors = 0 end
    local mult = math.min(R.maxMultiplier, 1.0 + R.perPrior * priors)
    MySQL.insert.await('INSERT INTO gmc_record (identifier, arrests, last_arrest) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE arrests = VALUES(arrests), last_arrest = VALUES(last_arrest)',
        { identifier, priors + 1, now })
    return math.floor(baseSeconds * mult), priors + 1, mult
end

local function ordinal(n)
    local s = ({ 'st', 'nd', 'rd' })[n % 10]
    if not s or (n % 100 >= 11 and n % 100 <= 13) then s = 'th' end
    return n .. s
end

local function tellRecord(src, offense, mult)
    if offense > 1 then
        TriggerClientEvent('gmc_basics:notify', src, { title = 'Judge', type = 'error', duration = 10000,
            description = ('%s offense. Repeat offenders do more time: your sentence is x%.1f.'):format(ordinal(offense), mult) })
    end
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_record (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        arrests INT NOT NULL DEFAULT 0,
        last_arrest INT NOT NULL DEFAULT 0
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_jail (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        remaining INT NOT NULL
    )]])
    print('[gmc_law] ready')
end)

-- Woke up at the hospital
lib.callback.register('gmc_law:hospital', function(src, stars)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end
    stars = math.max(0, math.min(5, math.floor(tonumber(stars) or 0)))
    local bill = charge(xPlayer, Config.HospitalBill, 'Hospital bill')
    local fine = 0
    if stars > 0 then
        fine = charge(xPlayer, stars * Config.FinePerStar * Config.DeathFineMultiplier, 'Police fine')
    end
    return { bill = bill, fine = fine, jailed = jailed[src] ~= nil }
end)

-- Arrested by AI police
lib.callback.register('gmc_law:arrest', function(src, stars)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer or jailed[src] then return false end
    stars = math.max(1, math.min(5, math.floor(tonumber(stars) or 1)))

    local fine = charge(xPlayer, stars * Config.FinePerStar, 'Police fine')
    local confiscated = 0
    if Config.ConfiscateWeapons then
        for _, item in pairs(exports.ox_inventory:GetInventoryItems(src) or {}) do
            if item and item.name and item.name:find('^WEAPON_') then
                if exports.ox_inventory:RemoveItem(src, item.name, item.count, nil, item.slot) then
                    confiscated = confiscated + 1
                end
            end
        end
    end
    local seconds, offense, mult = sentence(xPlayer.identifier, stars * Config.JailMinutesPerStar * 60)
    startJail(src, xPlayer.identifier, seconds)
    TriggerEvent('gmc_street:jailed', src, xPlayer.identifier) -- street rep: did time
    tellRecord(src, offense, mult)
    print(('[gmc_law] %s arrested (%d stars): fine $%d, %ds jail, %d weapons taken'):format(xPlayer.getName(), stars, fine, seconds, confiscated))
    return { fine = fine, seconds = seconds, confiscated = confiscated }
end)

-- How many arrests are on someone's record right now (for the phone / other scripts)
exports('Priors', function(identifier)
    local row = MySQL.single.await('SELECT arrests, last_arrest FROM gmc_record WHERE identifier = ?', { identifier })
    if not row or os.time() - row.last_arrest > Config.Record.cleanAfterDays * 86400 then return 0 end
    return row.arrests
end)

lib.callback.register('gmc_law:jailRemaining', function(src)
    return jailed[src] and jailed[src].remaining or 0
end)

-- Count down jail time for players who are online
CreateThread(function()
    local tick = 0
    while true do
        Wait(1000)
        tick = tick + 1
        for src, j in pairs(jailed) do
            j.remaining = j.remaining - 1
            if j.remaining <= 0 then
                jailed[src] = nil
                saveJail(j.identifier, 0)
                TriggerClientEvent('gmc_law:release', src)
                TriggerEvent('gmc_street:released', src)
            elseif tick % 30 == 0 then
                saveJail(j.identifier, j.remaining)
            end
        end
    end
end)

AddEventHandler('esx:playerLoaded', function(playerId, xPlayer)
    local remaining = MySQL.scalar.await('SELECT remaining FROM gmc_jail WHERE identifier = ?', { xPlayer.identifier })
    if remaining and remaining > 0 then
        startJail(playerId, xPlayer.identifier, remaining)
    end
end)

AddEventHandler('playerDropped', function()
    local j = jailed[source]
    if j then saveJail(j.identifier, j.remaining) end
    jailed[source] = nil
end)

-- server console only: report everyone's health and patch them up where they stand
RegisterCommand('gmcheal', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_law:debugHeal', -1)
end, true)

-- other scripts (traffic stops): send a player to jail for this many seconds
exports('Jail', function(src, seconds)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer or jailed[src] then return false end
    local total, offense, mult = sentence(xPlayer.identifier, math.floor(seconds))
    startJail(src, xPlayer.identifier, total)
    tellRecord(src, offense, mult)
    return total -- the sentence actually given
end)

-- is this player serving time right now (gmc_street)
exports('IsJailed', function(src) return jailed[src] ~= nil end)

-- Checking yourself in at a hospital front desk (2026-12-05)
local lastCheckIn = {}
lib.callback.register('gmc_law:checkIn', function(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer or jailed[src] then return false, 'Not now.' end
    if lastCheckIn[src] and os.time() - lastCheckIn[src] < 20 then return false, 'You were just seen.' end
    -- close to one of the desks?
    local p = GetEntityCoords(GetPlayerPed(src))
    local here = nil
    for _, s in ipairs(Config.CheckIn.spots) do if #(p - s.at) < s.radius + 3.0 then here = s break end end
    if not here then return false, 'Check in at the front desk.' end
    lastCheckIn[src] = os.time()
    local price = Config.CheckIn.price
    local paid = charge(xPlayer, price, 'Hospital visit')
    if paid < price then
        local cash = xPlayer.getAccount('money').money
        local more = math.min(cash, price - paid)
        if more > 0 then xPlayer.removeAccountMoney('money', more, 'Hospital visit') paid = paid + more end
    end
    return true, paid, here.label
end)
AddEventHandler('playerDropped', function() lastCheckIn[source] = nil end)

-- (2026-12-06) restarted while somebody is locked up: pick their sentence back up from the
-- database (it used to only load at login, so a restart quietly set everybody free)
CreateThread(function()
    Wait(2000)
    for _, sid in ipairs(GetPlayers()) do
        local src = tonumber(sid)
        local x = ESX.GetPlayerFromId(src)
        if x and not jailed[src] then
            local remaining = MySQL.scalar.await('SELECT remaining FROM gmc_jail WHERE identifier = ?', { x.identifier })
            if remaining and remaining > 0 then
                jailed[src] = { identifier = x.identifier, remaining = remaining }
                print(('[gmc_law] %s is still serving: %ds left'):format(x.getName(), remaining))
                TriggerClientEvent('gmc_law:jail', src, remaining) -- (2026-12-06) the client picks it up too
            end
        end
    end
end)

-- (2026-12-06) for gmc_prison: is somebody locked up, more time for a riot, guns taken off you
exports('IsJailed', function(src) return jailed[src] ~= nil end)
exports('AddJailTime', function(src, seconds)
    local j = jailed[src]
    if not j then return false end
    j.remaining = j.remaining + seconds
    saveJail(j.identifier, j.remaining)
    TriggerClientEvent('gmc_law:jailTime', src, j.remaining)
    return j.remaining
end)
local function takeGuns(src)
    local n = 0
    for _, item in pairs(exports.ox_inventory:GetInventoryItems(src) or {}) do
        if item and item.name and item.name:find('^WEAPON_') then
            if exports.ox_inventory:RemoveItem(src, item.name, item.count, nil, item.slot) then n = n + 1 end
        end
    end
    return n
end
exports('TakeGuns', takeGuns)
-- the prison infirmary: whatever you had on you when you went down is gone
lib.callback.register('gmc_law:infirmary', function(src)
    if not jailed[src] then return 0 end
    return takeGuns(src)
end)

-- console: gmcyard - put everybody who's locked up back down in the (measured) yard
RegisterCommand('gmcyard', function(src)
    if src ~= 0 then return end
    for s, j in pairs(jailed) do
        TriggerClientEvent('gmc_law:jail', s, j.remaining)
        print(('[gmc_law] %s put back in the yard (%ds left)'):format(GetPlayerName(s), j.remaining))
    end
end, true)

-- BREAKOUT (2026-12-06): the client says you got clear of Bolingbroke
MySQL.ready(function()
    MySQL.query.await('CREATE TABLE IF NOT EXISTS gmc_escaped (identifier VARCHAR(80) PRIMARY KEY, remaining INT NOT NULL, at INT NOT NULL)')
end)
local quiet = {} -- (2026-12-06) bribed breakouts nobody has noticed yet: src -> { identifier, name }
lib.callback.register('gmc_law:escape', function(src, isQuiet)
    local j = jailed[src]
    if not j then return false end
    local x = ESX.GetPlayerFromId(src)
    local ped = GetPlayerPed(src)
    local p = GetEntityCoords(ped)
    if #(p - vector3(1690.0, 2580.0, 45.0)) < 120.0 then return false end -- (server sanity: well away from the yard)
    if isQuiet then
        -- out through a cut gate with a guard looking the other way: on the books it's a
        -- breakout, but nobody knows until the morning count
        jailed[src] = nil
        MySQL.query.await('INSERT INTO gmc_escaped (identifier, remaining, at) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE remaining = VALUES(remaining), at = VALUES(at)',
            { j.identifier, j.remaining, os.time() })
        saveJail(j.identifier, 0)
        quiet[src] = { identifier = j.identifier, name = x and x.getName() or tostring(src) }
        print(('[gmc_law] %s slipped out quietly with %ds left - nobody knows until the morning count'):format(quiet[src].name, j.remaining))
        return j.remaining
    end
    jailed[src] = nil
    MySQL.query.await('INSERT INTO gmc_escaped (identifier, remaining, at) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE remaining = VALUES(remaining), at = VALUES(at)',
        { j.identifier, j.remaining, os.time() })
    saveJail(j.identifier, 0)
    print(('[gmc_law] %s BROKE OUT of Bolingbroke with %ds left'):format(x and x.getName() or src, j.remaining))
    pcall(function() exports.gmc_gangs:AddNews(('Breakout at Bolingbroke: %s went over the wall. LSPD and the Sheriff are searching the desert.'):format(x and x.getName() or 'an inmate')) end)
    TriggerEvent('gmc_street:escaped', src, j.identifier)
    return j.remaining
end)


-- (2026-12-06) the morning count: lockdown ends and somebody's bunk is empty
CreateThread(function()
    local lastHour = nil
    while true do
        Wait(2000)
        local t = GlobalState.gmcTime
        if t and Config.Lockdown and t.hour ~= lastHour then
            if t.hour == Config.Lockdown.to and next(quiet) then
                for src, q in pairs(quiet) do
                    print(('[gmc_law] morning count: %s is missing'):format(q.name))
                    pcall(function() exports.gmc_gangs:AddNews(('Morning count at Bolingbroke came up one short: %s is gone. Nobody saw a thing. LSPD and the Sheriff are searching.'):format(q.name)) end)
                    if GetPlayerName(src) then
                        TriggerClientEvent('gmc_law:missed', src)
                        TriggerEvent('gmc_street:escaped', src, q.identifier)
                    end
                end
                quiet = {}
            end
            lastHour = t.hour
        end
    end
end)
AddEventHandler('playerDropped', function() quiet[source] = nil end) -- the escape stays on the books (gmc_escaped)
