local ESX = exports['es_extended']:getSharedObject()

local syndicateByName = {}
for i = 1, #Config.Syndicates do
    syndicateByName[Config.Syndicates[i].name] = Config.Syndicates[i]
end

local function maxGradeOf(syndicate)
    local max = 0
    for grade in pairs(syndicate.grades) do
        if grade > max then max = grade end
    end
    return max
end

local function isBoss(xPlayer, syndicate)
    return xPlayer.job.name == syndicate.name and xPlayer.job.grade == maxGradeOf(syndicate)
end

-- Horizontal distance + a generous vertical tolerance, not plain 3D
-- distance - must match the client's isNearPoint() in client/main.lua or the
-- client will think a capture is possible while the server rejects it (or
-- vice versa). See client/main.lua for why this matters.
local function isInZone(coords, turf)
    local dx = coords.x - turf.coords.x
    local dy = coords.y - turf.coords.y
    local dz = coords.z - turf.coords.z
    return (dx * dx + dy * dy) <= (turf.radius * turf.radius) and math.abs(dz) <= 8.0
end

-- Seeds the jobs/job_grades rows ESX needs for a syndicate to work as a real
-- job (membership, grades, xPlayer.setJob), plus this resource's own tables.
-- Idempotent by design (checks existence before inserting) so it's safe to
-- run on every resource restart during dev, not just the first boot.
local function seedSyndicate(syndicate)
    local jobExists = MySQL.scalar.await('SELECT 1 FROM jobs WHERE name = ?', { syndicate.name })
    if not jobExists then
        MySQL.insert.await('INSERT INTO jobs (name, label, type, whitelisted) VALUES (?, ?, ?, 1)',
            { syndicate.name, syndicate.label, 'syndicate' })

        for grade, data in pairs(syndicate.grades) do
            MySQL.insert.await('INSERT INTO job_grades (job_name, grade, name, label, salary, skin_male, skin_female) VALUES (?, ?, ?, ?, ?, ?, ?)',
                { syndicate.name, grade, data.name, data.label, data.salary, '{}', '{}' })
        end
    end

    local rowExists = MySQL.scalar.await('SELECT 1 FROM syndicates WHERE name = ?', { syndicate.name })
    if not rowExists then
        MySQL.insert.await('INSERT INTO syndicates (name, balance) VALUES (?, 0)', { syndicate.name })
    end

    local turfExists = MySQL.scalar.await('SELECT 1 FROM syndicate_turf WHERE turf_id = ?', { syndicate.turf.id })
    if not turfExists then
        MySQL.insert.await('INSERT INTO syndicate_turf (turf_id, owner) VALUES (?, NULL)', { syndicate.turf.id })
    end

    exports.ox_inventory:RegisterStash(('syndicate_%s'):format(syndicate.name), syndicate.label .. ' Stash',
        syndicate.stash.slots, syndicate.stash.weight, false, { [syndicate.name] = 0 })
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS syndicates (
            name VARCHAR(50) NOT NULL,
            balance INT NOT NULL DEFAULT 0,
            PRIMARY KEY (name)
        )
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS syndicate_turf (
            turf_id VARCHAR(50) NOT NULL,
            owner VARCHAR(50) DEFAULT NULL,
            captured_at INT DEFAULT NULL,
            PRIMARY KEY (turf_id)
        )
    ]])

    for i = 1, #Config.Syndicates do
        seedSyndicate(Config.Syndicates[i])
    end

    print('[syndicates] jobs, tables and stashes ready')
end)

-- source -> { turfId, syndicateName, startedAt = os.time() }
-- Same server-authoritative pattern as cartel_laundering: the client's
-- progress bar is purely visual, completion/elapsed time/position are all
-- re-verified here, never trusted from the client.
local activeCaptures = {}

lib.callback.register('syndicates:startCapture', function(source, turfId)
    print(('[syndicates][startCapture] called by source=%s turfId=%s'):format(source, tostring(turfId)))

    if activeCaptures[source] then
        print(('[syndicates][startCapture] REJECT source=%s: already has an active capture'):format(source))
        return false
    end

    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then
        print(('[syndicates][startCapture] REJECT source=%s: ESX.GetPlayerFromId returned nil'):format(source))
        return false
    end

    print(('[syndicates][startCapture] source=%s job=%s grade=%s'):format(source, tostring(xPlayer.job.name), tostring(xPlayer.job.grade)))

    local syndicate = syndicateByName[xPlayer.job.name]
    if not syndicate then
        print(('[syndicates][startCapture] REJECT source=%s: job "%s" is not a syndicate'):format(source, tostring(xPlayer.job.name)))
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, "You're not in a syndicate - join one at its HQ first.")
        return false
    end
    if syndicate.turf.id ~= turfId then
        print(('[syndicates][startCapture] REJECT source=%s: syndicate turf id "%s" does not match requested "%s"'):format(source, syndicate.turf.id, tostring(turfId)))
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, "This isn't your syndicate's turf.")
        return false
    end

    local coords = GetEntityCoords(GetPlayerPed(source))
    local dx, dy, dz = coords.x - syndicate.turf.coords.x, coords.y - syndicate.turf.coords.y, coords.z - syndicate.turf.coords.z
    print(('[syndicates][startCapture] source=%s coords=(%.1f,%.1f,%.1f) turf=(%.1f,%.1f,%.1f) delta=(%.1f,%.1f,%.1f)'):format(
        source, coords.x, coords.y, coords.z, syndicate.turf.coords.x, syndicate.turf.coords.y, syndicate.turf.coords.z, dx, dy, dz))

    if not isInZone(coords, syndicate.turf) then
        print(('[syndicates][startCapture] REJECT source=%s: outside turf radius %.1f'):format(source, syndicate.turf.radius))
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, "You're not inside the turf zone.")
        return false
    end

    local currentOwner = MySQL.scalar.await('SELECT owner FROM syndicate_turf WHERE turf_id = ?', { turfId })
    if currentOwner == xPlayer.job.name then
        print(('[syndicates][startCapture] REJECT source=%s: already owns this turf'):format(source))
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, 'Your syndicate already controls this turf.')
        return false
    end

    activeCaptures[source] = {
        turfId = turfId,
        syndicateName = xPlayer.job.name,
        startedAt = os.time(),
    }

    print(('[syndicates][startCapture] ACCEPTED source=%s - capture session started'):format(source))
    return true
end)

-- Periodically re-validates every in-progress capture (still the right job,
-- still standing in the zone) rather than only checking at start/finish -
-- otherwise a player could start a capture, leave, and come back right
-- before it ends and still get credit.
CreateThread(function()
    while true do
        Wait(Config.CaptureCheckIntervalMs)

        for src, capture in pairs(activeCaptures) do
            local valid = false
            local xPlayer = ESX.GetPlayerFromId(src)
            local syndicate = syndicateByName[capture.syndicateName]

            if xPlayer and syndicate and xPlayer.job.name == capture.syndicateName then
                local ped = GetPlayerPed(src)
                if ped and ped ~= 0 then
                    valid = isInZone(GetEntityCoords(ped), syndicate.turf)
                end
            end

            if not valid then
                print(('[syndicates][periodic-check] INTERRUPTING source=%s: no longer valid (job/position check failed mid-capture)'):format(src))
                activeCaptures[src] = nil
                TriggerClientEvent('syndicates:captureInterrupted', src)
            end
        end
    end
end)

RegisterNetEvent('syndicates:finishCapture', function(clientCompleted)
    local src = source
    local capture = activeCaptures[src]
    activeCaptures[src] = nil

    print(('[syndicates][finishCapture] called by source=%s clientCompleted=%s hadCapture=%s'):format(src, tostring(clientCompleted), tostring(capture ~= nil)))

    if not clientCompleted then
        print(('[syndicates][finishCapture] source=%s: client reported cancelled, no payout'):format(src))
        return
    end

    if not capture then
        print(('[syndicates][finishCapture] source=%s: no active capture found (already cleared by the periodic check thread, or startCapture never actually succeeded)'):format(src))
        return
    end

    local elapsedMs = (os.time() - capture.startedAt) * 1000
    print(('[syndicates][finishCapture] source=%s elapsed=%dms required=%dms'):format(src, elapsedMs, Config.CaptureMs - Config.CaptureGraceMs))
    if elapsedMs < (Config.CaptureMs - Config.CaptureGraceMs) then
        print(('[syndicates][finishCapture] REJECT source=%s: elapsed too short'):format(src))
        TriggerClientEvent('ESX:Notify', src, 'error', 5000, 'Capture rejected - timing mismatch, please try again.')
        return
    end

    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer or xPlayer.job.name ~= capture.syndicateName then
        print(('[syndicates][finishCapture] REJECT source=%s: job mismatch (now=%s, was=%s)'):format(src, xPlayer and tostring(xPlayer.job.name) or 'nil', capture.syndicateName))
        TriggerClientEvent('ESX:Notify', src, 'error', 5000, 'Capture failed - you left your syndicate.')
        return
    end

    local syndicate = syndicateByName[capture.syndicateName]
    local finalCoords = GetEntityCoords(GetPlayerPed(src))
    if not isInZone(finalCoords, syndicate.turf) then
        print(('[syndicates][finishCapture] REJECT source=%s: outside zone at finish, coords=(%.1f,%.1f,%.1f)'):format(src, finalCoords.x, finalCoords.y, finalCoords.z))
        TriggerClientEvent('ESX:Notify', src, 'error', 5000, 'You left the turf before the capture finished.')
        return
    end

    MySQL.update.await('UPDATE syndicate_turf SET owner = ?, captured_at = ? WHERE turf_id = ?',
        { capture.syndicateName, os.time(), capture.turfId })

    print(('[syndicates][finishCapture] SUCCESS source=%s: turf %s now owned by %s'):format(src, capture.turfId, capture.syndicateName))
    TriggerClientEvent('ESX:Notify', src, 'success', 5000, ('%s has captured this turf!'):format(syndicate.label))
end)

AddEventHandler('playerDropped', function()
    activeCaptures[source] = nil
end)

-- syndicateName -> { follower = n, guard = n, flavor = n } - in-memory only,
-- see the comment on Config.NpcTypes for why.
local npcCounts = {}

local function getNpcCounts(syndicateName)
    if not npcCounts[syndicateName] then
        npcCounts[syndicateName] = { follower = 0, guard = 0, flavor = 0 }
    end
    return npcCounts[syndicateName]
end

local function buildMenuData(syndicate, xPlayer)
    local members = MySQL.query.await('SELECT identifier, firstname, lastname, job_grade FROM users WHERE job = ?', { syndicate.name })
    local balance = MySQL.scalar.await('SELECT balance FROM syndicates WHERE name = ?', { syndicate.name })
    local turfOwner = MySQL.scalar.await('SELECT owner FROM syndicate_turf WHERE turf_id = ?', { syndicate.turf.id })

    return {
        syndicateName = syndicate.name,
        syndicateLabel = syndicate.label,
        grades = syndicate.grades,
        members = members or {},
        balance = balance or 0,
        turfOwned = turfOwner == syndicate.name,
        isBoss = isBoss(xPlayer, syndicate),
        npcCounts = getNpcCounts(syndicate.name),
        npcTypes = Config.NpcTypes,
    }
end

lib.callback.register('syndicates:getBossData', function(source)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return nil end

    local syndicate = syndicateByName[xPlayer.job.name]
    if not syndicate then return nil end

    return buildMenuData(syndicate, xPlayer)
end)

lib.callback.register('syndicates:recruitNpc', function(source, npcType)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return false end

    local syndicate = syndicateByName[xPlayer.job.name]
    if not syndicate then return false end

    local typeConfig = Config.NpcTypes[npcType]
    if not typeConfig then return false end

    local counts = getNpcCounts(syndicate.name)
    if counts[npcType] >= typeConfig.max then
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, ('Already at the max %s for this syndicate.'):format(typeConfig.label))
        return false
    end

    -- Re-read the balance rather than trusting anything cached client-side -
    -- same TOCTOU protection used everywhere else money moves in this
    -- project (cartel_laundering, syndicate withdrawals).
    local balance = MySQL.scalar.await('SELECT balance FROM syndicates WHERE name = ?', { syndicate.name })
    if not balance or balance < typeConfig.cost then
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, "The syndicate can't afford that.")
        return false
    end

    MySQL.update.await('UPDATE syndicates SET balance = balance - ? WHERE name = ?', { typeConfig.cost, syndicate.name })
    counts[npcType] = counts[npcType] + 1

    return { turf = syndicate.turf, label = typeConfig.label }
end)

-- The only way into a syndicate: walk up to its HQ and interact. There's no
-- admin/database step involved - the first person to join an empty
-- syndicate becomes its founding boss automatically (otherwise nobody could
-- ever get promoted, since promotion requires an existing boss). Anyone who
-- joins after that starts at the lowest grade and has to be promoted by
-- whoever's boss, same as everywhere else in this system.
lib.callback.register('syndicates:interactHq', function(source, syndicateName)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return { action = 'error' } end

    local syndicate = syndicateByName[syndicateName]
    if not syndicate then return { action = 'error' } end

    if xPlayer.job.name == syndicate.name then
        return { action = 'menu', data = buildMenuData(syndicate, xPlayer) }
    end

    if syndicateByName[xPlayer.job.name] then
        return { action = 'already_in_other' }
    end

    local memberCount = MySQL.scalar.await('SELECT COUNT(*) FROM users WHERE job = ?', { syndicate.name })
    local topGrade = maxGradeOf(syndicate)

    if memberCount and memberCount > 0 then
        xPlayer.setJob(syndicate.name, 0)
        return { action = 'joined', label = syndicate.label }
    else
        xPlayer.setJob(syndicate.name, topGrade)
        return { action = 'joined_as_boss', label = syndicate.label }
    end
end)

lib.callback.register('syndicates:setMemberGrade', function(source, targetIdentifier, newGrade)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return false end

    local syndicate = syndicateByName[xPlayer.job.name]
    if not syndicate or not isBoss(xPlayer, syndicate) or not syndicate.grades[newGrade] then
        return false
    end

    local isMember = MySQL.scalar.await('SELECT 1 FROM users WHERE identifier = ? AND job = ?', { targetIdentifier, syndicate.name })
    if not isMember then return false end

    local targetPlayer = ESX.GetPlayerFromIdentifier(targetIdentifier)
    if targetPlayer then
        targetPlayer.setJob(syndicate.name, newGrade)
    else
        MySQL.update.await('UPDATE users SET job_grade = ? WHERE identifier = ?', { newGrade, targetIdentifier })
    end

    return true
end)

lib.callback.register('syndicates:kickMember', function(source, targetIdentifier)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return false end

    local syndicate = syndicateByName[xPlayer.job.name]
    if not syndicate or not isBoss(xPlayer, syndicate) then return false end

    local isMember = MySQL.scalar.await('SELECT 1 FROM users WHERE identifier = ? AND job = ?', { targetIdentifier, syndicate.name })
    if not isMember then return false end

    local targetPlayer = ESX.GetPlayerFromIdentifier(targetIdentifier)
    if targetPlayer then
        targetPlayer.setJob('unemployed', 0)
    else
        MySQL.update.await('UPDATE users SET job = ?, job_grade = ? WHERE identifier = ?', { 'unemployed', 0, targetIdentifier })
    end

    return true
end)

lib.callback.register('syndicates:withdraw', function(source, amount)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return false end

    amount = tonumber(amount)
    if not amount or amount <= 0 then return false end

    local syndicate = syndicateByName[xPlayer.job.name]
    if not syndicate or not isBoss(xPlayer, syndicate) then return false end

    -- Re-read the balance here rather than trusting whatever the boss menu
    -- last displayed - the balance could have changed (turf income tick,
    -- another withdrawal) between opening the menu and clicking withdraw.
    local balance = MySQL.scalar.await('SELECT balance FROM syndicates WHERE name = ?', { syndicate.name })
    if not balance or balance < amount then
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, "The syndicate doesn't have that much.")
        return false
    end

    MySQL.update.await('UPDATE syndicates SET balance = balance - ? WHERE name = ?', { amount, syndicate.name })
    xPlayer.addAccountMoney('bank', amount, 'syndicate_withdraw')

    return true
end)

-- Passive turf income: whichever syndicate currently owns a turf gets paid
-- on a fixed tick, straight into that syndicate's balance (withdrawn later
-- by the boss into their own bank via syndicates:withdraw).
CreateThread(function()
    while true do
        Wait(Config.TurfIncomeTickMs)

        for i = 1, #Config.Syndicates do
            local syndicate = Config.Syndicates[i]
            local owner = MySQL.scalar.await('SELECT owner FROM syndicate_turf WHERE turf_id = ?', { syndicate.turf.id })
            if owner then
                MySQL.update.await('UPDATE syndicates SET balance = balance + ? WHERE name = ?', { Config.TurfIncome, owner })
            end
        end
    end
end)
