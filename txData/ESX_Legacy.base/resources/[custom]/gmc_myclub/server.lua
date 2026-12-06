local ESX = exports['es_extended']:getSharedObject()

local clubs = {}        -- owner identifier -> { name, color, members = { {id, nickname, model, rank} } }
local lastRecruit = {}  -- src -> os.time()
local lastApproach = {} -- src -> os.time()
local approachOpen = {} -- src -> true while a stranger is walking up

local function xp(src) return ESX.GetPlayerFromId(src) end
local function shopsOpen()
    local t = GlobalState.gmcTime
    return t ~= nil and t.hour >= Config.ShopHours[1] and t.hour < Config.ShopHours[2]
end

local function view(identifier)
    local c = clubs[identifier]
    if not c then return false end
    local today = GlobalState.gmcTime and GlobalState.gmcTime.abs or 0
    return { name = c.name, color = c.color, patch = c.patch, members = c.members,
        founded = c.founded, deadline = c.founded and (c.founded + 7) or nil, today = today,
        recognized = c.recognized ~= false, partyOk = (c.recognized ~= false) and #c.members >= 5,
        last = { party = c.lastParty, ride = c.lastRide, rob = c.lastRob }, mandatory = c.mandatory }
end

local function push(src)
    local x = xp(src)
    TriggerClientEvent('gmc_myclub:update', src, x and view(x.identifier) or false)
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_myclubs (
        owner VARCHAR(60) NOT NULL PRIMARY KEY,
        name VARCHAR(40) NOT NULL,
        color TINYINT NOT NULL DEFAULT 1,
        founded_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_myclub_members (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        owner VARCHAR(60) NOT NULL,
        nickname VARCHAR(40) NOT NULL,
        model BIGINT NOT NULL,
        rank_level TINYINT NOT NULL DEFAULT 0,
        joined_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        INDEX (owner)
    )]])
    MySQL.query.await("ALTER TABLE gmc_myclubs ADD COLUMN IF NOT EXISTS patch VARCHAR(30) NOT NULL DEFAULT 'Winged Skull'")
    -- club life (2026-12-06): game day founded, last party / ride / robbery (game days), recognized
    for _, col in ipairs({ 'founded_day INT NULL', 'last_party INT NULL', 'last_ride INT NULL', 'last_rob INT NULL', 'last_check INT NULL', 'recognized TINYINT NOT NULL DEFAULT 1' }) do
        MySQL.query.await('ALTER TABLE gmc_myclubs ADD COLUMN IF NOT EXISTS ' .. col)
    end
    MySQL.query.await("ALTER TABLE gmc_myclub_members ADD COLUMN IF NOT EXISTS trait VARCHAR(12) NULL")
    for _, r in ipairs(MySQL.query.await('SELECT * FROM gmc_myclubs') or {}) do
        clubs[r.owner] = { name = r.name, color = r.color, patch = r.patch, members = {}, founded = r.founded_day,
            lastParty = r.last_party, lastRide = r.last_ride, lastRob = r.last_rob, lastCheck = r.last_check, recognized = r.recognized ~= 0 }
    end
    for _, r in ipairs(MySQL.query.await('SELECT id, owner, nickname, model, rank_level, trait FROM gmc_myclub_members ORDER BY id') or {}) do
        local c = clubs[r.owner]
        if c then c.members[#c.members + 1] = { id = r.id, nickname = r.nickname, model = r.model, rank = r.rank_level, trait = r.trait or 'loyal' } end
    end
    print('[gmc_myclub] ready')
    for _, id in ipairs(GetPlayers()) do push(tonumber(id)) end
end)

AddEventHandler('esx:playerLoaded', function(src) push(src) end)
RegisterNetEvent('gmc_myclub:sync', function() push(source) end)

-- Prospecting: the Patch Maker hands you a blank vest (story flag in gmc_story)
lib.callback.register('gmc_myclub:blankVest', function(src)
    local x = xp(src)
    if not x then return false, 'Not now.' end
    if not shopsOpen() then return false, 'The shop is closed. Come back between 6 AM and 8 PM.' end
    if #(GetEntityCoords(GetPlayerPed(src)) - Config.PatchMaker.coords.xyz) > 6.0 then return false, 'Talk to the Patch Maker.' end
    if GetResourceState('gmc_story') == 'started' then
        pcall(function() exports.gmc_story:GiveBlankVest(src) end)
    end
    return true
end)

-- Found a club at the Patch Maker
lib.callback.register('gmc_myclub:found', function(src, name, color, patch, leaveOld)
    local x = xp(src)
    if not x then return false, 'Not now.' end
    if clubs[x.identifier] then return false, 'You already run a club.' end
    if not shopsOpen() then return false, 'The shop is closed. Come back between 6 AM and 8 PM.' end
    if #(GetEntityCoords(GetPlayerPed(src)) - Config.PatchMaker.coords.xyz) > 6.0 then return false, 'Talk to the Patch Maker.' end
    name = tostring(name or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if #name < 3 or #name > 30 or name:find('[^%w%s%-\'&]') then return false, 'Pick a name 3-30 letters long (letters, numbers, spaces).' end
    color = math.floor(tonumber(color) or 1)
    if not Config.Colors[color] then color = 1 end
    local patchName = Config.Patches[math.floor(tonumber(patch) or 1)] or Config.Patches[1]
    local bike = MySQL.scalar.await('SELECT 1 FROM gmc_story WHERE identifier = ? AND mission = ?', { x.identifier, 'a0_bike_registered' })
        or MySQL.scalar.await('SELECT 1 FROM owned_vehicles WHERE owner = ? LIMIT 1', { x.identifier })
    if not bike then return false, 'A club president needs his own registered bike first.' end
    local okM, member = pcall(function() return exports.gmc_club:GetMember(x.identifier) end)
    if okM and member then
        if not leaveOld then return false, 'leave' end
        pcall(function() exports.gmc_club:LeaveClub(src) end)
    end
    if x.getAccount('bank').money < Config.FoundingCost then return false, ('Patches, colors and paperwork cost $%d.'):format(Config.FoundingCost) end
    x.removeAccountMoney('bank', Config.FoundingCost, 'Founded ' .. name)
    local day = GlobalState.gmcTime and GlobalState.gmcTime.abs or 0
    MySQL.insert.await('INSERT INTO gmc_myclubs (owner, name, color, patch, founded_day, last_check) VALUES (?, ?, ?, ?, ?, ?)', { x.identifier, name, color, patchName, day, day })
    clubs[x.identifier] = { name = name, color = color, patch = patchName, members = {}, founded = day, lastCheck = day, recognized = true }
    print(('[gmc_myclub] %s founded %s'):format(x.getName(), name))
    push(src)
    return true
end)

-- personalities (2026-12-06): what keeps a member in the club
TRAITS = {
    rider   = { label = 'Rider',   wants = 'ride',  text = 'lives to ride - keep the club riding together' },
    wild    = { label = 'Wild',    wants = 'party', text = 'here for the parties' },
    outlaw  = { label = 'Outlaw',  wants = 'rob',   text = 'wants to put in work - robberies, vans, scores' },
    hothead = { label = 'Hothead', wants = 'rob',   text = 'wants action - he gets bored fast' },
    loyal   = { label = 'Loyal',   wants = nil,     text = 'rides with you no matter what - just keep the club alive' },
}
TRAIT_LIST = { 'rider', 'rider', 'wild', 'wild', 'outlaw', 'hothead', 'loyal', 'loyal' }
local function addMember(src, model, forcedTrait)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return false, 'You don\'t run a club.' end
    if #c.members >= Config.MaxMembers then return false, 'Your club is full.' end
    local nick
    for _ = 1, 10 do
        nick = Config.Nicknames[math.random(#Config.Nicknames)]
        local taken = false
        for _, m in ipairs(c.members) do if m.nickname == nick then taken = true break end end
        if not taken then break end
        nick = nick .. ' ' .. math.random(2, 9)
    end
    local trait = forcedTrait or TRAIT_LIST[math.random(#TRAIT_LIST)]
    local id = MySQL.insert.await('INSERT INTO gmc_myclub_members (owner, nickname, model, trait) VALUES (?, ?, ?, ?)', { x.identifier, nick, model, trait })
    c.members[#c.members + 1] = { id = id, nickname = nick, model = model, rank = 0, trait = trait }
    push(src)
    return true, nick
end

-- You ask a stranger to join
lib.callback.register('gmc_myclub:recruit', function(src, model, rider)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return false, 'You don\'t run a club.' end
    local now = os.time()
    if lastRecruit[src] and now - lastRecruit[src] < Config.RecruitCooldownSec then return false, 'Slow down. Word gets around.' end
    lastRecruit[src] = now
    local chance = math.min(Config.RecruitMaxChance, Config.RecruitBaseChance + #c.members * Config.RecruitPerMember)
    if rider then chance = math.min(Config.RecruitRiderMax or 55, (Config.RecruitRiderChance or 30) + #c.members * Config.RecruitPerMember * 2) end
    if math.random(100) > chance then return true, false end
    local ok, nick = addMember(src, tonumber(model) or 0)
    if not ok then return false, nick end
    return true, nick
end)

-- Somebody who just walked out of Bolingbroke (gmc_gangs): far more willing
lib.callback.register('gmc_myclub:recruitExcon', function(src, model)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return false, 'You don\'t run a club.' end
    if math.random(100) > Config.ExconChance then return true, false end
    local ok, nick = addMember(src, tonumber(model) or 0)
    if not ok then return false, nick end
    return true, nick
end)

-- A stranger walks up and asks to join. The server decides when one may come.
lib.callback.register('gmc_myclub:mayApproach', function(src)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c or #c.members >= Config.MaxMembers then return false end
    local now = os.time()
    if lastApproach[src] and now - lastApproach[src] < Config.ApproachEveryMin * 60 then return false end
    lastApproach[src] = now
    if math.random(100) > Config.ApproachChance then return false end
    approachOpen[src] = true
    return true
end)

lib.callback.register('gmc_myclub:acceptApproach', function(src, model)
    if not approachOpen[src] then return false end
    approachOpen[src] = nil
    return addMember(src, tonumber(model) or 0)
end)

RegisterNetEvent('gmc_myclub:declineApproach', function() approachOpen[source] = nil end)

lib.callback.register('gmc_myclub:setRank', function(src, memberId, rank)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return false end
    rank = math.floor(tonumber(rank) or -2)
    for i, m in ipairs(c.members) do
        if m.id == memberId then
            if rank == -1 then
                table.remove(c.members, i)
                MySQL.update('DELETE FROM gmc_myclub_members WHERE id = ? AND owner = ?', { memberId, x.identifier })
            elseif Config.Ranks[rank] then
                m.rank = rank
                MySQL.update('UPDATE gmc_myclub_members SET rank_level = ? WHERE id = ? AND owner = ?', { rank, memberId, x.identifier })
            else
                return false
            end
            push(src)
            return true
        end
    end
    return false
end)

-- Disband (start over)
lib.callback.register('gmc_myclub:disband', function(src)
    local x = xp(src)
    if not x or not clubs[x.identifier] then return false end
    clubs[x.identifier] = nil
    MySQL.update('DELETE FROM gmc_myclub_members WHERE owner = ?', { x.identifier })
    MySQL.update('DELETE FROM gmc_myclubs WHERE owner = ?', { x.identifier })
    push(src)
    return true
end)

exports('GetClub', function(identifier) return view(identifier) end)

AddEventHandler('playerDropped', function()
    lastRecruit[source], approachOpen[source] = nil, nil
end)

-- Console-only (rcon/server window): set clothing pieces on every player.
-- gmcoutfit torso_1=180 arms=0 tshirt_1=15 chain_1=0
RegisterCommand('gmcoutfit', function(src, args)
    if src ~= 0 then return end
    local changes = {}
    for _, a in ipairs(args) do
        local k, v = a:match('^([%w_]+)=(%-?%d+)$')
        if k then changes[k] = tonumber(v) end
    end
    TriggerClientEvent('gmc_myclub:outfit', -1, changes)
    print('[gmc_myclub] outfit sent: ' .. json.encode(changes))
end, true)

RegisterCommand('gmcmirror', function(src, args)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_myclub:mirror', -1, tonumber(args[1]) or 6)
end, true)

-- Clothing store: a different blank vest (prospects with a blank vest only).
lib.callback.register('gmc_myclub:buyVest', function(src, index, tex)
    local x = xp(src)
    if not x then return false, 'Not now.' end
    if not shopsOpen() then return false, 'The store is closed. Open 6 AM - 8 PM.' end
    local pos, near = GetEntityCoords(GetPlayerPed(src)), false
    for _, c in ipairs(Config.VestShop.stores) do
        if #(pos - c) < 8.0 then near = true break end
    end
    if not near then return false, 'You need to be in a clothing store.' end
    if type(index) ~= 'number' or type(tex) ~= 'number' or tex < 0 or tex > 30 then return false, 'Not now.' end
    local row = MySQL.scalar.await('SELECT 1 FROM gmc_story WHERE identifier = ? AND mission = ?', { x.identifier, 'a1_blank_vest' })
    if not row then return false, 'The Patch Maker gives you your first vest. Go see him.' end
    local price = Config.VestShop.price
    if x.getMoney() >= price then
        x.removeMoney(price, 'Blank vest')
    elseif x.getAccount('bank').money >= price then
        x.removeAccountMoney('bank', price, 'Blank vest')
    else
        return false, ('A vest is $%d. You don\'t have it.'):format(price)
    end
    return true
end)

RegisterCommand('gmccam', function(src, args)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_myclub:cam', -1, tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4]) or 0.0, tonumber(args[5]) or 5, tonumber(args[6]))
end, true)

RegisterCommand('gmcprobe', function(src, args)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_myclub:probe', -1, tonumber(args[1]), tonumber(args[2]), tonumber(args[3]))
end, true)

-- gmc_turf: the dominant club hit this club (its enemy). Removes the newest
-- members (never the president - that's the player). Returns how many.
exports('LoseMembers', function(identifier, n)
    local c = clubs[identifier]
    if not c then return 0 end
    local lost = 0
    while lost < n and #c.members > 0 do
        local m = table.remove(c.members)
        MySQL.update.await('DELETE FROM gmc_myclub_members WHERE id = ?', { m.id })
        lost = lost + 1
    end
    return lost
end)


-- ===========================================================================
-- CLUB LIFE (2026-12-06, user rules):
--  * 5 members to throw a party; parties are how a club makes money.
--  * a new club has one game week to get 3 members, or the other clubs don't take it
--    seriously: no parties until it has 5.
--  * members quit when the club isn't active (parties, rides, robberies) or doesn't fit
--    their personality; some go prospect for another club - and members of other clubs
--    sometimes come over to an active one.
-- ===========================================================================
local function today() return GlobalState.gmcTime and GlobalState.gmcTime.abs or 0 end
local COL = { party = 'last_party', ride = 'last_ride', rob = 'last_rob' }
local KEY = { party = 'lastParty', ride = 'lastRide', rob = 'lastRob' }

local function srcOf(identifier)
    for _, id in ipairs(GetPlayers()) do
        local x = xp(tonumber(id))
        if x and x.identifier == identifier then return tonumber(id) end
    end
end
local function tell(src, text, kind)
    if src then TriggerClientEvent('ox_lib:notify', src, { title = 'Your club', description = text, type = kind or 'inform', duration = 12000 }) end
end

-- something the club did together: 'party' | 'ride' | 'rob'
local function activity(identifier, kind)
    local c = clubs[identifier]
    if not c or not COL[kind] then return end
    local d = today()
    if c[KEY[kind]] == d then return end
    c[KEY[kind]] = d
    MySQL.update('UPDATE gmc_myclubs SET ' .. COL[kind] .. ' = ? WHERE owner = ?', { d, identifier })
    local src = srcOf(identifier)
    if src then push(src) end
end
exports('ClubActivity', function(src, kind)
    local x = xp(src)
    if x then activity(x.identifier, kind) end
end)
RegisterNetEvent('gmc_myclub:activity', function(kind)
    if kind ~= 'ride' then return end -- only rides are reported by the client (riding with your members)
    local x = xp(source)
    if x then activity(x.identifier, kind) end
end)

exports('CanThrowParty', function(identifier)
    local c = clubs[identifier]
    if not c then return false, 'You don\'t run a club.' end
    if #c.members < 5 then return false, ('A club needs 5 members to throw a party. You have %d.'):format(#c.members) end
    return true
end)

local function since(d, day) return d and (day - d) or 99 end

local function dayCheck(identifier, c, day)
    local src = srcOf(identifier)
    local last = { party = c.lastParty, ride = c.lastRide, rob = c.lastRob }
    local idle = math.min(since(last.party, day), since(last.ride, day), since(last.rob, day))
    -- the first week: 3 members or nobody takes you seriously
    if c.founded and c.recognized ~= false and day >= c.founded + 7 and #c.members < 3 then
        c.recognized = false
        MySQL.update('UPDATE gmc_myclubs SET recognized = 0 WHERE owner = ?', { identifier })
        tell(src, ('A week went by and %s still has %d members. The other clubs laugh at you now - no parties until you have 5.'):format(c.name, #c.members), 'error')
        pcall(function() exports.gmc_gangs:AddNews(('Nobody takes the %s seriously. A week in and still %d members.'):format(c.name, #c.members)) end)
    elseif c.recognized == false and #c.members >= 5 then
        c.recognized = true
        MySQL.update('UPDATE gmc_myclubs SET recognized = 1 WHERE owner = ?', { identifier })
        tell(src, ('%s has 5 members. The other clubs take you seriously now - you can throw parties.'):format(c.name), 'success')
    elseif c.founded and c.recognized ~= false and #c.members < 3 and day >= c.founded + 4 then
        tell(src, ('%d game days left to get %s to 3 members (you have %d).'):format(c.founded + 7 - day, c.name, #c.members), 'warning')
    end
    -- members who don't like how the club is going
    local gone, moved = {}, {}
    for i = #c.members, 1, -1 do
        local m = c.members[i]
        local t = TRAITS[m.trait or 'loyal'] or TRAITS.loyal
        local q = 0.01
        if idle >= 3 then q = q + (m.trait == 'loyal' and 0.04 or 0.15) end       -- the club does nothing
        if t.wants and since(last[t.wants], day) >= 4 then q = q + 0.10 end      -- not the club he joined for
        if m.trait == 'hothead' and since(last.rob, day) >= 2 then q = q + 0.05 end
        if m.rank and m.rank >= 2 then q = q * 0.5 end                          -- officers stick around
        if math.random() < q then
            table.remove(c.members, i)
            MySQL.update('DELETE FROM gmc_myclub_members WHERE id = ?', { m.id })
            local why = (idle >= 3) and 'the club doesn\'t do anything' or ('he wanted %s'):format(t.wants == 'ride' and 'to ride' or t.wants == 'party' and 'parties' or 'to put in work')
            local to = nil
            if math.random() < 0.4 then
                local ok, list = pcall(function() return exports.gmc_turf:ClubIds() end)
                if ok and list and #list > 0 then
                    local pick = list[math.random(#list)]
                    local ok2, name = pcall(function() return exports.gmc_turf:AddClubMember(pick.id) end)
                    if ok2 and name then to = name end
                end
            end
            gone[#gone + 1] = to and ('%s quit (%s) - he\'s prospecting for the %s now'):format(m.nickname, why, to) or ('%s turned in his patch (%s)'):format(m.nickname, why)
        end
    end
    -- an active club draws people from other clubs
    local busy = (since(last.party, day) <= 3 and 1 or 0) + (since(last.ride, day) <= 3 and 1 or 0) + (since(last.rob, day) <= 3 and 1 or 0)
    if busy >= 2 and #c.members < Config.MaxMembers and math.random() < 0.25 then
        local ok, list = pcall(function() return exports.gmc_turf:ClubIds() end)
        if ok and list and #list > 0 then
            local pick = list[math.random(#list)]
            local ok2, name = pcall(function() return exports.gmc_turf:TakeClubMember(pick.id) end)
            if ok2 and name and src then
                local okA, nick = addMember(src, 0)
                if okA then moved[#moved + 1] = ('%s left the %s to ride with you'):format(nick, name) end
            end
        end
    end
    if #gone > 0 then tell(src, table.concat(gone, '. ') .. '.', 'error') end
    if #moved > 0 then tell(src, table.concat(moved, '. ') .. '.', 'success') end
    if src and (#gone > 0 or #moved > 0) then push(src) end
end

-- game days pass while you're online (like your old lady)
CreateThread(function()
    while true do
        Wait(20000)
        local day = today()
        if day > 0 then
            for identifier, c in pairs(clubs) do
                if srcOf(identifier) then
                    c.lastCheck = c.lastCheck or day
                    if c.founded == nil then
                        c.founded = day
                        MySQL.update('UPDATE gmc_myclubs SET founded_day = ? WHERE owner = ?', { day, identifier })
                    end
                    if day > c.lastCheck then
                        for d = c.lastCheck + 1, math.min(day, c.lastCheck + 3) do dayCheck(identifier, c, d) end
                        c.lastCheck = day
                        MySQL.update('UPDATE gmc_myclubs SET last_check = ? WHERE owner = ?', { day, identifier })
                    end
                end
            end
        end
    end
end)

-- console: gmcclubday <playerId> - run one club-life day check now (test)
RegisterCommand('gmcclubday', function(src, a)
    if src ~= 0 then return end
    local x = xp(tonumber(a[1] or '') or 0)
    local c = x and clubs[x.identifier]
    if not c then print('no club') return end
    dayCheck(x.identifier, c, today())
    print(('[gmc_myclub] club day: %s has %d members, recognized %s'):format(c.name, #c.members, tostring(c.recognized ~= false)))
end, true)


-- ===========================================================================
-- MANDATORY (2026-12-06, user: "setting a mandatory to other club parties also counts as
-- activity. If I set a mandatory then all my members should show up at the party.")
-- The president calls a mandatory for another club's party: every member is there
-- (gmc_story spawns them), and showing up counts as the club's party for the day.
-- ===========================================================================
lib.callback.register('gmc_myclub:mandatory', function(src, clubId, clubName, pd)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return false, 'You don\'t run a club.' end
    if type(clubId) ~= 'string' or type(pd) ~= 'number' then return false, 'Which party?' end
    if #c.members == 0 then return false, 'You have no members to call.' end
    c.mandatory = { club = clubId, name = tostring(clubName or clubId):sub(1, 40), pd = math.floor(pd) }
    push(src)
    return true, ('Mandatory called: all %d members ride to the %s party. Be there - it counts as the club\'s party.'):format(#c.members, c.mandatory.name)
end)
lib.callback.register('gmc_myclub:cancelMandatory', function(src)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if c then c.mandatory = nil push(src) end
    return true
end)
-- gmc_story: you showed up at a party (counted once per party)
exports('MandatoryAttended', function(src, clubId, pd)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c or not c.mandatory or c.mandatory.club ~= clubId or c.mandatory.pd ~= pd then return false end
    activity(x.identifier, 'party')
    tell(src, ('The whole club showed up to the %s party. That\'s the club being a club - the brothers notice.'):format(c.mandatory.name), 'success')
    return true
end)

-- (2026-12-06) gmc_prison: an inmate you asked to ride with you. nil = you don't run a club.
exports('RecruitInmate', function(src, chance)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return nil end
    if math.random(100) > chance then return false end
    local ok, nick = addMember(src, 0)
    if not ok then return false, nick end
    return true, nick, c.name
end)

-- ===========================================================================
-- CLUBHOUSE VOTE (2026-12-06, user: "ride around to a couple of clubhouses and vote to buy
-- each one until y'all come to a unanimous vote"). At a clubhouse that's for sale, the
-- President puts it to the table. Every member votes their own way - the price against
-- what you have, the neighborhood, who's close by - and says why. Only a unanimous vote
-- buys it. Every vote that fails makes the club a little less picky.
-- ===========================================================================
local voteRounds = {} -- owner identifier -> failed votes this session
local CLUBS_AT = {
    vector3(939.6, -1458.0, 30.45), vector3(273.3, -1825.2, 25.9), vector3(982.0, -103.5, 74.8),
    vector3(-1478.3, -950.4, 9.3), vector3(-455.0, -1705.0, 18.8),
} -- the other clubs' clubhouses (measured, gmc_club config)
local function seeded(a, b)
    local h = 0
    for c in (tostring(a) .. ':' .. tostring(b)):gmatch('.') do h = (h * 31 + c:byte()) % 1000003 end
    return (h % 1000) / 1000
end
lib.callback.register('gmc_myclub:vote', function(src, placeId)
    local x = xp(src)
    local c = x and clubs[x.identifier]
    if not c then return false, 'You don\'t run a club.' end
    if #c.members < 3 then return false, 'You need at least 3 members to call a vote.' end
    local ok, p = pcall(function() return exports.gmc_places:PlaceInfo(placeId) end)
    if not ok or not p or p.kind ~= 'clubhouse' then return false, 'That\'s not a clubhouse for sale.' end
    if p.taken then return false, 'Somebody already owns it.' end
    local at = p.door and vector3(p.door.x, p.door.y, p.door.z) or p.centre
    if #(GetEntityCoords(GetPlayerPed(src)) - at) > 60.0 then return false, 'Bring the club out here to see it first.' end
    local bank = x.getAccount('bank').money
    local rounds = voteRounds[x.identifier] or 0
    -- what's around it
    local gang = nil
    pcall(function() local o = exports.gmc_gangs:BlockOwner(at) if o and o:sub(1, 5) == 'gang:' then gang = exports.gmc_gangs:OwnerName(o) end end)
    local rival = false
    for _, ch in ipairs(CLUBS_AT) do if #(ch - at) < 900.0 then rival = true end end
    local downtown = #(vector2(at.x, at.y) - vector2(-50.0, -800.0)) < 1300.0
    local afford = bank >= (p.price or 0)
    local votes, yes = {}, 0
    for i, m in ipairs(c.members) do
        if i > 12 then break end
        local s = seeded(m.id, placeId) * 0.6 + rounds * 0.18
        local why
        if not afford then s = s - 1.0 why = ('"We can\'t afford $%d. We\'d be broke."'):format(p.price) end
        local t = m.trait or 'loyal'
        if t == 'loyal' then s = s + 0.45 why = why or '"Wherever you want, Prez."'
        elseif t == 'rider' then
            if downtown then s = s - 0.2 why = why or '"Too much traffic. I want open road."' else s = s + 0.3 why = why or '"Good roads out here. I like it."' end
        elseif t == 'wild' then
            if gang then s = s + 0.35 why = why or ('"Right in the %s\'s backyard? Hell yes."'):format(gang) else s = s - 0.05 why = why or '"Kinda quiet, ain\'t it?"' end
        elseif t == 'outlaw' then
            if downtown then s = s - 0.25 why = why or '"Too many eyes. Cops everywhere."' else s = s + 0.3 why = why or '"Out of the way. Nobody watching."' end
        elseif t == 'hothead' then
            if rival then s = s + 0.3 why = why or '"Close to the other clubs. Let them see us."' else s = s - 0.1 why = why or '"Nobody\'ll even know we\'re here."' end
        end
        if gang and t ~= 'wild' and t ~= 'loyal' then s = s - 0.1 end
        local v = s >= 0.6
        if not v and why and (why:find('Wherever') or why:find('I like') or why:find('Hell yes') or why:find('Nobody watching') or why:find('Let them see')) then
            why = '"I don\'t know, Prez. Something about it."'
        end
        if v and (why:find('afford') or why:find('Too') or why:find('quiet') or why:find('even know')) then why = '"Fine. I can live with it."' end
        if v then yes = yes + 1 end
        votes[#votes + 1] = { name = m.nickname, yes = v, why = why }
    end
    local unanimous = yes == #votes
    if not unanimous then voteRounds[x.identifier] = rounds + 1 end
    print(('[gmc_myclub] vote on %s: %d of %d yes (round %d)'):format(placeId, yes, #votes, rounds + 1))
    return true, { place = p.label, price = p.price, votes = votes, yes = yes, total = #votes, unanimous = unanimous, afford = afford }
end)
lib.callback.register('gmc_myclub:voteBought', function(src)
    local x = xp(src)
    if x then voteRounds[x.identifier] = 0 end
    return true
end)
