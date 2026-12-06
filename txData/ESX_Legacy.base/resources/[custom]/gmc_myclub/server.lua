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
    return { name = c.name, color = c.color, patch = c.patch, members = c.members }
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
    for _, r in ipairs(MySQL.query.await('SELECT owner, name, color, patch FROM gmc_myclubs') or {}) do
        clubs[r.owner] = { name = r.name, color = r.color, patch = r.patch, members = {} }
    end
    for _, r in ipairs(MySQL.query.await('SELECT id, owner, nickname, model, rank_level FROM gmc_myclub_members ORDER BY id') or {}) do
        local c = clubs[r.owner]
        if c then c.members[#c.members + 1] = { id = r.id, nickname = r.nickname, model = r.model, rank = r.rank_level } end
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
    if not bike then return false, 'A club president needs his own registered bike first.' end
    local okM, member = pcall(function() return exports.gmc_club:GetMember(x.identifier) end)
    if okM and member then
        if not leaveOld then return false, 'leave' end
        pcall(function() exports.gmc_club:LeaveClub(src) end)
    end
    if x.getAccount('bank').money < Config.FoundingCost then return false, ('Patches, colors and paperwork cost $%d.'):format(Config.FoundingCost) end
    x.removeAccountMoney('bank', Config.FoundingCost, 'Founded ' .. name)
    MySQL.insert.await('INSERT INTO gmc_myclubs (owner, name, color, patch) VALUES (?, ?, ?, ?)', { x.identifier, name, color, patchName })
    clubs[x.identifier] = { name = name, color = color, patch = patchName, members = {} }
    print(('[gmc_myclub] %s founded %s'):format(x.getName(), name))
    push(src)
    return true
end)

local function addMember(src, model)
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
    local id = MySQL.insert.await('INSERT INTO gmc_myclub_members (owner, nickname, model) VALUES (?, ?, ?)', { x.identifier, nick, model })
    c.members[#c.members + 1] = { id = id, nickname = nick, model = model, rank = 0 }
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
