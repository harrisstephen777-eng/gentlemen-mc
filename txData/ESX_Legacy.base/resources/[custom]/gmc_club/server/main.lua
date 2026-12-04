local ESX = exports['es_extended']:getSharedObject()

-- identifier -> { name, rank, rep }. The server is the only source of truth
-- for club standing; clients get a read-only copy via gmc_club:update.
local members = {}
local clubhouse = nil -- { x, y, z, w } once an admin sets it in game

local function identifierOf(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    return xPlayer and xPlayer.identifier, xPlayer
end

local function memberView(identifier)
    local m = members[identifier]
    if not m then return false end
    return {
        identifier = identifier,
        name = m.name,
        rank = m.rank,
        rankLabel = Config.Ranks[m.rank].label,
        rep = m.rep,
    }
end

local function pushMe(src)
    local identifier = identifierOf(src)
    TriggerClientEvent('gmc_club:update', src, identifier and memberView(identifier) or false, clubhouse)
end

local function pushToIdentifier(identifier)
    local xPlayer = ESX.GetPlayerFromIdentifier(identifier)
    if xPlayer then pushMe(xPlayer.source) end
end

local function notifyIdentifier(identifier, text, kind)
    local xPlayer = ESX.GetPlayerFromIdentifier(identifier)
    if xPlayer then
        TriggerClientEvent('gmc_basics:notify', xPlayer.source, { title = Config.ClubName, description = text, type = kind or 'inform' })
    end
end

local function saveMember(identifier)
    local m = members[identifier]
    if not m then
        MySQL.update('DELETE FROM gmc_members WHERE identifier = ?', { identifier })
        return
    end
    MySQL.insert([[INSERT INTO gmc_members (identifier, name, rank_level, rep) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE name = VALUES(name), rank_level = VALUES(rank_level), rep = VALUES(rep)]],
        { identifier, m.name, m.rank, m.rep })
end

local function rankOf(src)
    local identifier = identifierOf(src)
    local m = identifier and members[identifier]
    return m and m.rank or nil
end

-- actorRank is a number, or 'admin' to bypass rank rules (console / admin commands).
-- newRank -1 removes the member from the club.
local function applyRank(actorRank, targetIdentifier, newRank)
    local target = members[targetIdentifier]
    if not target then return false, 'That person is not in the club.' end
    newRank = math.floor(tonumber(newRank) or -2)
    if newRank < -1 or newRank > Config.MaxRank then return false, 'Invalid rank.' end

    if actorRank ~= 'admin' then
        if not actorRank or actorRank < Config.Permissions.manage then
            return false, 'Your rank can\'t change ranks.'
        end
        if target.rank >= actorRank or newRank >= actorRank then
            return false, 'You can only manage members below your own rank.'
        end
        if newRank >= Config.PatchedRank and target.rank < Config.PatchedRank and target.rep < Config.PatchRepRequired then
            return false, ('%s needs %d rep to earn a patch (has %d).'):format(target.name, Config.PatchRepRequired, target.rep)
        end
    end

    if newRank == -1 then
        members[targetIdentifier] = nil
        saveMember(targetIdentifier)
        notifyIdentifier(targetIdentifier, 'You are out of the club.', 'error')
        pushToIdentifier(targetIdentifier)
        return true, ('%s was removed from the club.'):format(target.name)
    end

    local old = target.rank
    target.rank = newRank
    saveMember(targetIdentifier)
    local label = Config.Ranks[newRank].label
    if newRank == Config.PatchedRank and old < Config.PatchedRank then
        notifyIdentifier(targetIdentifier, 'You earned your patch. Welcome, brother.', 'success')
    else
        notifyIdentifier(targetIdentifier, ('Your rank is now %s.'):format(label), newRank > old and 'success' or 'warning')
    end
    pushToIdentifier(targetIdentifier)
    return true, ('%s is now %s.'):format(target.name, label)
end

local function addRep(identifier, amount)
    local m = members[identifier]
    amount = math.floor(tonumber(amount) or 0)
    if not m or amount == 0 then return false end
    m.rep = math.max(0, m.rep + amount)
    saveMember(identifier)
    notifyIdentifier(identifier, ('%s%d club rep (total %d).'):format(amount > 0 and '+' or '', amount, m.rep), amount > 0 and 'success' or 'warning')
    pushToIdentifier(identifier)
    return true
end

-- Other resources (story missions, club jobs) call these.
exports('AddRep', addRep)
exports('GetMember', function(identifier) return memberView(identifier) end)

-- Clubhouse location ({x,y,z,w}) or nil if not set yet (used by gmc_property).
exports('GetClubhouse', function() return clubhouse end)

-- Founding your own club (gmc_myclub) means leaving this one.
exports('LeaveClub', function(src)
    local identifier = identifierOf(src)
    if not identifier or not members[identifier] then return false end
    members[identifier] = nil
    saveMember(identifier)
    pushMe(src)
    return true
end)

-- Story missions use this to bring a player in as a Hang-around (rank 0).
-- Returns true if they are (now) in the club.
exports('JoinClub', function(src)
    local identifier, xPlayer = identifierOf(src)
    if not identifier then return false end
    if members[identifier] then return true end
    members[identifier] = { name = xPlayer.getName(), rank = 0, rep = 0 }
    saveMember(identifier)
    pushMe(src)
    return true
end)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_members (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        name VARCHAR(100) NOT NULL,
        rank_level TINYINT NOT NULL DEFAULT 0,
        rep INT NOT NULL DEFAULT 0,
        joined_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_settings (
        setting_key VARCHAR(50) NOT NULL PRIMARY KEY,
        setting_value TEXT NOT NULL
    )]])

    for _, row in ipairs(MySQL.query.await('SELECT identifier, name, rank_level, rep FROM gmc_members') or {}) do
        if Config.Ranks[row.rank_level] then
            members[row.identifier] = { name = row.name, rank = row.rank_level, rep = row.rep }
        end
    end

    local saved = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'clubhouse' })
    if saved then clubhouse = json.decode(saved) else clubhouse = Config.DefaultClubhouse end

    exports.ox_inventory:RegisterStash(Config.Stash.id, Config.Stash.label, Config.Stash.slots, Config.Stash.maxWeight)

    local count = 0
    for _ in pairs(members) do count = count + 1 end
    print(('[gmc_club] ready: %d members, clubhouse %s'):format(count, clubhouse and 'set' or 'NOT SET - use /gmcsetclubhouse'))

    for _, playerId in ipairs(GetPlayers()) do pushMe(tonumber(playerId)) end
end)

-- Only patched members standing at the clubhouse can open the stash, even
-- if a client calls ox_inventory directly.
exports.ox_inventory:registerHook('openInventory', function(payload)
    if payload.inventoryId ~= Config.Stash.id then return end
    local rank = rankOf(payload.source)
    if not rank or rank < Config.StashMinRank or not clubhouse then return false end
    local pos = GetEntityCoords(GetPlayerPed(payload.source))
    return #(pos - vector3(clubhouse.x, clubhouse.y, clubhouse.z)) <= Config.ClubhouseRadius + 3.0
end, { inventoryFilter = { '^' .. Config.Stash.id .. '$' } })

AddEventHandler('esx:playerLoaded', function(playerId, xPlayer)
    local m = members[xPlayer.identifier]
    if m and m.name ~= xPlayer.getName() then
        m.name = xPlayer.getName()
        saveMember(xPlayer.identifier)
    end
    pushMe(playerId)
end)

RegisterNetEvent('gmc_club:requestSync', function()
    pushMe(source)
end)

lib.callback.register('gmc_club:getRoster', function(src)
    local rank = rankOf(src)
    if not rank then return false end
    local list = {}
    for identifier in pairs(members) do list[#list + 1] = memberView(identifier) end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.name < b.name
    end)
    return { actorRank = rank, list = list }
end)

lib.callback.register('gmc_club:invite', function(src, targetSrc)
    local rank = rankOf(src)
    if not rank or rank < Config.Permissions.invite then return false, 'Your rank can\'t bring people in.' end
    targetSrc = tonumber(targetSrc)
    local targetId, xTarget = identifierOf(targetSrc or -1)
    if not targetId then return false, 'Nobody there.' end
    if members[targetId] then return false, 'They are already with the club.' end
    local dist = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(targetSrc)))
    if dist > 5.0 then return false, 'Get closer to them first.' end

    members[targetId] = { name = xTarget.getName(), rank = 0, rep = 0 }
    saveMember(targetId)
    notifyIdentifier(targetId, ('You are now a hang-around with %s. Earn their respect.'):format(Config.ClubName), 'success')
    pushMe(targetSrc)
    return true, ('%s is now a hang-around.'):format(xTarget.getName())
end)

lib.callback.register('gmc_club:setRank', function(src, targetIdentifier, newRank)
    return applyRank(rankOf(src), targetIdentifier, newRank)
end)

-- Admin tools ----------------------------------------------------------------

lib.addCommand('gmcsetrank', {
    help = 'Set a player\'s club rank (0 hang-around ... 6 president, -1 removes)',
    params = {
        { name = 'target', type = 'playerId', help = 'Server ID' },
        { name = 'rank', type = 'number', help = '-1 to 6' },
    },
    restricted = 'group.admin',
}, function(source, args)
    local targetId, xTarget = identifierOf(args.target)
    if not targetId then return end
    if not members[targetId] and args.rank >= 0 then
        members[targetId] = { name = xTarget.getName(), rank = 0, rep = 0 }
    end
    local ok, msg = applyRank('admin', targetId, args.rank)
    TriggerClientEvent('gmc_basics:notify', source, { title = Config.ClubName, description = msg, type = ok and 'success' or 'error' })
end)

lib.addCommand('gmcaddrep', {
    help = 'Give (or take, with a negative number) club rep',
    params = {
        { name = 'target', type = 'playerId', help = 'Server ID' },
        { name = 'amount', type = 'number', help = 'Rep amount' },
    },
    restricted = 'group.admin',
}, function(source, args)
    local targetId = identifierOf(args.target)
    local ok = targetId and addRep(targetId, args.amount)
    TriggerClientEvent('gmc_basics:notify', source, { title = Config.ClubName, description = ok and 'Rep updated.' or 'They are not in the club.', type = ok and 'success' or 'error' })
end)

lib.addCommand('gmcsetclubhouse', {
    help = 'Put the clubhouse door where you are standing',
    restricted = 'group.admin',
}, function(source)
    local ped = GetPlayerPed(source)
    local c = GetEntityCoords(ped)
    clubhouse = { x = c.x, y = c.y, z = c.z, w = GetEntityHeading(ped) }
    MySQL.insert('INSERT INTO gmc_settings (setting_key, setting_value) VALUES (?, ?) ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)',
        { 'clubhouse', json.encode(clubhouse) })
    TriggerClientEvent('gmc_club:clubhouse', -1, clubhouse)
    TriggerClientEvent('gmc_basics:notify', source, { title = Config.ClubName, description = 'Clubhouse set here.', type = 'success' })
end)
