local ESX = exports['es_extended']:getSharedObject()

-- identifier -> { name, club, rank, rep }. The server is the only source of
-- truth for club standing; clients get a read-only copy via gmc_club:update.
-- club = an id from Config.Clubs. Nobody gets in without an invitation
-- (gmc_turf decides those from how much you participate with a club).
local members = {}

local function identifierOf(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    return xPlayer and xPlayer.identifier, xPlayer
end

local function clubName(id) return Config.Clubs[id] and Config.Clubs[id].name or Config.ClubName end
local function clubhouseOf(id) return Config.Clubs[id] and Config.Clubs[id].clubhouse or nil end
local function stashId(id) return 'gmc_club_stash_' .. id end

local function memberView(identifier)
    local m = members[identifier]
    if not m then return false end
    local nextRep = Config.RankRep[m.rank + 1]
    return {
        identifier = identifier,
        name = m.name,
        clubId = m.club,
        clubName = clubName(m.club),
        leader = Config.Clubs[m.club] and Config.Clubs[m.club].leader or '',
        rank = m.rank,
        rankLabel = Config.Ranks[m.rank].label,
        officer = m.rank >= Config.OfficerRank,
        rep = m.rep,
        nextRep = nextRep,
        nextLabel = nextRep and Config.Ranks[m.rank + 1].label or nil,
        stash = stashId(m.club),
        strikes = m.strikes or 0,
        churchReady = m.rank == Config.PatchedRank - 1 and m.rep >= math.max(Config.PatchRepRequired, m.voteAfter or 0),
    }
end

local function pushMe(src)
    local identifier = identifierOf(src)
    local v = identifier and memberView(identifier) or false
    TriggerClientEvent('gmc_club:update', src, v, v and clubhouseOf(v.clubId) or nil)
end

local function pushToIdentifier(identifier)
    local xPlayer = ESX.GetPlayerFromIdentifier(identifier)
    if xPlayer then pushMe(xPlayer.source) end
end

local function notifyIdentifier(identifier, text, kind)
    local xPlayer = ESX.GetPlayerFromIdentifier(identifier)
    local m = members[identifier]
    if xPlayer then
        TriggerClientEvent('gmc_basics:notify', xPlayer.source, { title = m and clubName(m.club) or 'Club', description = text, type = kind or 'inform' })
    end
end

local function saveMember(identifier)
    local m = members[identifier]
    if not m then
        MySQL.update('DELETE FROM gmc_members WHERE identifier = ?', { identifier })
        return
    end
    MySQL.insert([[INSERT INTO gmc_members (identifier, name, club_id, rank_level, rep, strikes, vote_after) VALUES (?, ?, ?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE name = VALUES(name), club_id = VALUES(club_id), rank_level = VALUES(rank_level), rep = VALUES(rep),
        strikes = VALUES(strikes), vote_after = VALUES(vote_after)]],
        { identifier, m.name, m.club, m.rank, m.rep, m.strikes or 0, m.voteAfter or 0 })
end

local function rankOf(src)
    local identifier = identifierOf(src)
    local m = identifier and members[identifier]
    return m and m.rank or nil, m
end

-- actorRank is a number, or 'admin' to bypass rank rules (console / admin commands).
-- newRank -1 removes the member from the club.
local function applyRank(actorRank, targetIdentifier, newRank, actorClub)
    local target = members[targetIdentifier]
    if not target then return false, 'That person is not in a club.' end
    newRank = math.floor(tonumber(newRank) or -2)
    if newRank < -1 or newRank > Config.MaxRank then return false, 'Invalid rank.' end

    if actorRank ~= 'admin' then
        if actorClub ~= target.club then return false, 'They ride with another club.' end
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
        notifyIdentifier(targetIdentifier, 'You are out of the club.', 'error')
        members[targetIdentifier] = nil
        saveMember(targetIdentifier)
        pushToIdentifier(targetIdentifier)
        return true, ('%s was removed from the club.'):format(target.name)
    end

    local old = target.rank
    target.rank = newRank
    saveMember(targetIdentifier)
    local label = Config.Ranks[newRank].label
    if newRank == Config.PatchedRank and old < Config.PatchedRank then
        notifyIdentifier(targetIdentifier, 'You earned your patch. Welcome, brother.', 'success')
    elseif newRank == Config.OfficerRank and old < Config.OfficerRank then
        notifyIdentifier(targetIdentifier, ('You\'re an officer now: %s. People in this city will notice - even the ones at the compound.'):format(label), 'success')
    else
        notifyIdentifier(targetIdentifier, ('Your rank is now %s.'):format(label), newRank > old and 'success' or 'warning')
    end
    pushToIdentifier(targetIdentifier)
    return true, ('%s is now %s.'):format(target.name, label)
end

-- The club's leaders move you up when you've earned it (NPC-run clubs).
local function autoPromote(identifier)
    local m = members[identifier]
    if not m then return end
    while Config.RankRep[m.rank + 1] and m.rep >= Config.RankRep[m.rank + 1] and m.rank + 1 ~= Config.PatchedRank do
        applyRank('admin', identifier, m.rank + 1)
    end
    -- a prospect is never just handed a patch: the members vote on it at church
    if m.rank == Config.PatchedRank - 1 and m.rep >= math.max(Config.PatchRepRequired, m.voteAfter or 0) and not m.churchTold then
        m.churchTold = true
        local leader = Config.Clubs[m.club] and Config.Clubs[m.club].leader or 'The president'
        notifyIdentifier(identifier, ('The members have been talking about you. %s wants you at the clubhouse - church is being called.'):format(leader), 'success')
    end
end

local function addRep(identifier, amount)
    local m = members[identifier]
    amount = math.floor(tonumber(amount) or 0)
    if not m or amount == 0 then return false end
    m.rep = math.max(0, m.rep + amount)
    saveMember(identifier)
    notifyIdentifier(identifier, ('%s%d club rep (total %d).'):format(amount > 0 and '+' or '', amount, m.rep), amount > 0 and 'success' or 'warning')
    autoPromote(identifier)
    pushToIdentifier(identifier)
    return true
end

-- Other resources (story missions, turf, supply runs) call these.
exports('AddRep', addRep)

-- A prospect who lets a cop into the clubhouse gets a strike. Two and they're out.
exports('AddStrike', function(identifier, why)
    local m = members[identifier]
    if not m or m.rank >= Config.PatchedRank then return false end
    m.strikes = (m.strikes or 0) + 1
    if m.strikes >= 2 then
        notifyIdentifier(identifier, (why or 'You let the law in again.') .. ' That was your second strike. Take your stuff and go.', 'error')
        members[identifier] = nil
        saveMember(identifier)
        pushToIdentifier(identifier)
        return 'out'
    end
    saveMember(identifier)
    notifyIdentifier(identifier, "That's a strike against you, prospect. One more and you're out of the club.", 'warning')
    pushToIdentifier(identifier)
    return 'strike'
end)

-- Church: the members vote on patching in a prospect. Returns
-- { pass = bool, yes = n, no = n } or nil, reason. Six members vote.
exports('ChurchVote', function(identifier)
    local m = members[identifier]
    if not m or m.rank ~= Config.PatchedRank - 1 then return nil, 'Only a prospect gets voted on.' end
    local need = math.max(Config.PatchRepRequired, m.voteAfter or 0)
    if m.rep < need then return nil, ('Not yet. Keep working (%d / %d rep).'):format(m.rep, need) end
    -- every member who doesn't trust you yet is a "no": strikes and a thin record cost votes
    local no = (m.strikes or 0) * 2 + (m.rep < need + 20 and math.random(0, 1) or 0)
    no = math.min(6, no)
    local pass = no <= 2
    m.churchTold = nil
    if pass then
        applyRank('admin', identifier, Config.PatchedRank)
    else
        m.voteAfter = m.rep + 25
        saveMember(identifier)
        notifyIdentifier(identifier, ("The vote went against you. Earn %d more rep and they'll vote again."):format(25), 'warning')
        pushToIdentifier(identifier)
    end
    return { pass = pass, yes = 6 - no, no = no }
end)
exports('GetMember', function(identifier) return memberView(identifier) end)
exports('ClubName', clubName)

-- Clubhouse of a member's club ({x,y,z,w}) or nil (used by gmc_property).
exports('GetClubhouse', function(identifier)
    local m = identifier and members[identifier]
    return m and clubhouseOf(m.club) or nil
end)

-- Founding your own club (gmc_myclub) means leaving this one.
exports('LeaveClub', function(src)
    local identifier = identifierOf(src)
    if not identifier or not members[identifier] then return false end
    members[identifier] = nil
    saveMember(identifier)
    pushMe(src)
    return true
end)

-- gmc_turf calls this when a club's invitation is accepted. Joining a new club
-- means leaving the old one. rank: where you start (0 hang-around by default).
exports('JoinClub', function(src, clubId, rank)
    local identifier, xPlayer = identifierOf(src)
    if not identifier or not Config.Clubs[clubId] then return false end
    local m = members[identifier]
    if m and m.club == clubId then return true end
    members[identifier] = { name = xPlayer.getName(), club = clubId, rank = rank or 0, rep = 0 }
    saveMember(identifier)
    pushMe(src)
    return true
end)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_members (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        name VARCHAR(100) NOT NULL,
        club_id VARCHAR(30) NOT NULL DEFAULT 'steel_pilgrims',
        rank_level TINYINT NOT NULL DEFAULT 0,
        rep INT NOT NULL DEFAULT 0,
        joined_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]])
    -- older servers: one club only (now the Steel Pilgrims)
    MySQL.query.await("ALTER TABLE gmc_members ADD COLUMN IF NOT EXISTS club_id VARCHAR(30) NOT NULL DEFAULT 'steel_pilgrims' AFTER name")
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_settings (
        setting_key VARCHAR(50) NOT NULL PRIMARY KEY,
        setting_value TEXT NOT NULL
    )]])

    MySQL.query.await('ALTER TABLE gmc_members ADD COLUMN IF NOT EXISTS strikes TINYINT NOT NULL DEFAULT 0')
    MySQL.query.await('ALTER TABLE gmc_members ADD COLUMN IF NOT EXISTS vote_after INT NOT NULL DEFAULT 0')
    for _, row in ipairs(MySQL.query.await('SELECT identifier, name, club_id, rank_level, rep, strikes, vote_after FROM gmc_members') or {}) do
        if Config.Ranks[row.rank_level] and Config.Clubs[row.club_id] then
            members[row.identifier] = { name = row.name, club = row.club_id, rank = row.rank_level, rep = row.rep,
                strikes = row.strikes, voteAfter = row.vote_after }
        end
    end

    for id, c in pairs(Config.Clubs) do
        exports.ox_inventory:RegisterStash(stashId(id), c.name .. ' - Clubhouse Stash', Config.Stash.slots, Config.Stash.maxWeight)
    end

    local count = 0
    for _ in pairs(members) do count = count + 1 end
    print(('[gmc_club] ready: %d members across the city\'s clubs'):format(count))

    for _, playerId in ipairs(GetPlayers()) do pushMe(tonumber(playerId)) end
end)

-- Only patched members of that club standing at its clubhouse can open its stash.
exports.ox_inventory:registerHook('openInventory', function(payload)
    local rank, m = rankOf(payload.source)
    if not m or payload.inventoryId ~= stashId(m.club) or rank < Config.StashMinRank then return false end
    local ch = clubhouseOf(m.club)
    local pos = GetEntityCoords(GetPlayerPed(payload.source))
    return #(pos - vector3(ch.x, ch.y, ch.z)) <= Config.ClubhouseRadius + 3.0
end, { inventoryFilter = { '^gmc_club_stash_' } })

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
    local rank, me = rankOf(src)
    if not rank then return false end
    local list = {}
    for identifier, m in pairs(members) do
        if m.club == me.club then list[#list + 1] = memberView(identifier) end
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.name < b.name
    end)
    return { actorRank = rank, list = list }
end)

lib.callback.register('gmc_club:invite', function(src, targetSrc)
    local rank, me = rankOf(src)
    if not rank or rank < Config.Permissions.invite then return false, 'Your rank can\'t bring people in.' end
    if me.club == 'grim_wardens' then return false, 'The Grim Wardens only take officers of other clubs - Big Abe decides that.' end
    targetSrc = tonumber(targetSrc)
    local targetId, xTarget = identifierOf(targetSrc or -1)
    if not targetId then return false, 'Nobody there.' end
    if members[targetId] then return false, 'They already ride with a club.' end
    local dist = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(targetSrc)))
    if dist > 5.0 then return false, 'Get closer to them first.' end

    members[targetId] = { name = xTarget.getName(), club = me.club, rank = 0, rep = 0 }
    saveMember(targetId)
    notifyIdentifier(targetId, ('You are now a hang-around with %s. Earn their respect.'):format(clubName(me.club)), 'success')
    pushMe(targetSrc)
    return true, ('%s is now a hang-around.'):format(xTarget.getName())
end)

lib.callback.register('gmc_club:setRank', function(src, targetIdentifier, newRank)
    local rank, me = rankOf(src)
    return applyRank(rank, targetIdentifier, newRank, me and me.club)
end)

-- Admin tools ----------------------------------------------------------------

lib.addCommand('gmcsetrank', {
    help = 'Set a player\'s club rank (0 hang-around ... 6 president, -1 removes)',
    params = {
        { name = 'target', type = 'playerId', help = 'Server ID' },
        { name = 'rank', type = 'number', help = '-1 to 6' },
        { name = 'club', type = 'string', help = 'club id (only needed if they have none)', optional = true },
    },
    restricted = 'group.admin',
}, function(source, args)
    local targetId, xTarget = identifierOf(args.target)
    if not targetId then return end
    if not members[targetId] and args.rank >= 0 then
        local club = Config.Clubs[args.club or ''] and args.club or 'steel_pilgrims'
        members[targetId] = { name = xTarget.getName(), club = club, rank = 0, rep = 0 }
    end
    local ok, msg = applyRank('admin', targetId, args.rank)
    if source > 0 then TriggerClientEvent('gmc_basics:notify', source, { title = 'Clubs', description = msg, type = ok and 'success' or 'error' }) else print(msg) end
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
    local msg = ok and 'Rep updated.' or 'They are not in a club.'
    if source > 0 then TriggerClientEvent('gmc_basics:notify', source, { title = 'Clubs', description = msg, type = ok and 'success' or 'error' }) else print(msg) end
end)

-- gmc_gangs: where a club's clubhouse is
exports('ClubhouseOf', function(clubId) return clubhouseOf(clubId) end)


-- your rank (and whether you're in a club) - the client makes high ranks harder to put down (2026-12-05)
lib.callback.register('gmc_club:myRank', function(src)
    local x = ESX.GetPlayerFromId(src)
    local m = x and members[x.identifier]
    return m and m.rank or -1
end)
