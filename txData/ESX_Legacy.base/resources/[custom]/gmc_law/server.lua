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
