local ESX = exports['es_extended']:getSharedObject()
local C = Config

local cred = {}       -- identifier -> { getaways, prison }
local lastGetaway = {} -- src -> os.time()
local nextCheck = {}   -- src -> os.time() of the next recruiting roll

local function load(identifier)
    if cred[identifier] then return cred[identifier] end
    local row = MySQL.single.await('SELECT getaways, prison FROM gmc_street WHERE identifier = ?', { identifier })
    cred[identifier] = { getaways = row and row.getaways or 0, prison = row and row.prison or 0 }
    return cred[identifier]
end

local function save(identifier)
    local c = cred[identifier]
    MySQL.insert('INSERT INTO gmc_street (identifier, getaways, prison) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE getaways = VALUES(getaways), prison = VALUES(prison)',
        { identifier, c.getaways, c.prison })
end

local function score(c) return c.getaways * C.Score.getaway + c.prison * C.Score.prison end

local function notify(src, text, kind)
    TriggerClientEvent('gmc_basics:notify', src, { title = 'Street', description = text, type = kind or 'inform' })
end

-- who might come looking for you right now
local function candidates(src, c)
    local pool, total = {}, 0
    local okC, club = pcall(function() return exports.gmc_turf:ClubOf(src) end)
    local x = ESX.GetPlayerFromId(src)
    if not (okC and club) then
        for _, e in ipairs(C.Clubs) do pool[#pool + 1] = { kind = 'club', id = e.id, w = e.weight } total = total + e.weight end
    end
    local okG, g = pcall(function() return exports.gmc_gangs:GangOf(x.identifier) end)
    if not (okG and g) then
        local keen = 1 + c.prison * C.PrisonGangBonus
        for _, e in ipairs(C.Gangs) do pool[#pool + 1] = { kind = 'gang', id = e.id, w = e.weight * keen } total = total + e.weight * keen end
    end
    return pool, total
end

-- roll for a recruiter; atGate = just released from prison
local function maybeRecruit(src, atGate, force)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false end
    local c = load(x.identifier)
    local s = score(c)
    if not force then
        if s < C.MinScore then return false end
        local chance = math.min(C.MaxChance, C.ChancePerPoint * s) * (atGate and C.ReleaseChanceBonus or 1)
        if math.random() >= chance then return false end
    end
    local pool, total = candidates(src, c)
    while #pool > 0 do
        local roll, pickIdx = math.random() * total, #pool
        for i, p in ipairs(pool) do roll = roll - p.w if roll <= 0 then pickIdx = i break end end
        local p = table.remove(pool, pickIdx)
        total = total - p.w
        local ok, who
        if p.kind == 'club' then ok, who = pcall(function() return exports.gmc_turf:StreetInvite(src, p.id) end)
        else ok, who = pcall(function() return exports.gmc_gangs:StreetRecruit(src, p.id) end) end
        if ok and who then
            nextCheck[src] = os.time() + C.CooldownMinutes * 60
            TriggerClientEvent('gmc_street:approach', src, {
                kind = p.kind, id = p.id, name = who.name, leader = who.leader, hood = who.hood,
                models = p.kind == 'gang' and who.models or C.ClubModels,
                getaways = c.getaways, prison = c.prison, atGate = atGate == true,
            })
            print(('[gmc_street] %s approached by %s (score %d: %d getaways, %d terms)'):format(GetPlayerName(src), who.name, s, c.getaways, c.prison))
            return true
        end
    end
    return false
end

-- the client saw you lose the cops (wanted level dropped to zero, not dead, not caught)
RegisterNetEvent('gmc_street:getaway', function(stars)
    local src = source
    local x = ESX.GetPlayerFromId(src)
    stars = math.floor(tonumber(stars) or 0)
    if not x or stars < 1 or stars > 5 then return end
    local okJ, jailed = pcall(function() return exports.gmc_law:IsJailed(src) end)
    if okJ and jailed then return end
    if os.time() - (lastGetaway[src] or 0) < C.GetawayGapSeconds then return end
    lastGetaway[src] = os.time()
    local c = load(x.identifier)
    c.getaways = c.getaways + 1
    save(x.identifier)
    local s = score(c)
    local line = s >= C.MinScore and 'People are starting to talk about you.' or 'Clean getaway.'
    notify(src, ('You lost the cops (%d-star chase). %s Getaways: %d.'):format(stars, line, c.getaways), 'success')
end)

AddEventHandler('gmc_street:jailed', function(src, identifier)
    local c = load(identifier)
    c.prison = c.prison + 1
    save(identifier)
end)

AddEventHandler('gmc_street:released', function(src)
    SetTimeout(15000, function() maybeRecruit(src, true) end)
end)

AddEventHandler('playerDropped', function()
    lastGetaway[source], nextCheck[source] = nil, nil
end)

-- every so often: anyone with a name on the street might get a visit
CreateThread(function()
    while true do
        Wait(60000)
        for _, id in ipairs(GetPlayers()) do
            local src = tonumber(id)
            if not nextCheck[src] then
                nextCheck[src] = os.time() + C.CheckEveryMinutes * 60
            elseif os.time() >= nextCheck[src] then
                nextCheck[src] = os.time() + C.CheckEveryMinutes * 60
                local okJ, jailed = pcall(function() return exports.gmc_law:IsJailed(src) end)
                if not (okJ and jailed) then maybeRecruit(src, false) end
            end
        end
    end
end)

-- what the street knows about you (phone / other scripts)
exports('Rep', function(identifier) local c = load(identifier) return { getaways = c.getaways, prison = c.prison, score = score(c) } end)

lib.callback.register('gmc_street:rep', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return nil end
    local c = load(x.identifier)
    return { getaways = c.getaways, prison = c.prison, score = score(c), need = C.MinScore }
end)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_street (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        getaways INT NOT NULL DEFAULT 0,
        prison INT NOT NULL DEFAULT 0
    )]])
    print('[gmc_street] ready')
end)

-- console: gmcstreet <playerId> approach [club|gang]  |  gmcstreet <playerId> add <getaways> <prison>
RegisterCommand('gmcstreet', function(src, a)
    if src ~= 0 then return end
    local pid = tonumber(a[1])
    local x = pid and ESX.GetPlayerFromId(pid)
    if not x then print('usage: gmcstreet <playerId> approach [club|gang] | add <getaways> <prison>') return end
    if a[2] == 'add' then
        local c = load(x.identifier)
        c.getaways, c.prison = c.getaways + (tonumber(a[3]) or 0), c.prison + (tonumber(a[4]) or 0)
        save(x.identifier)
        print(('[gmc_street] %s: %d getaways, %d prison terms, score %d'):format(GetPlayerName(pid), c.getaways, c.prison, score(c)))
    elseif a[2] == 'approach' then
        if a[3] == 'club' or a[3] == 'gang' then
            local keep = { Clubs = C.Clubs, Gangs = C.Gangs }
            if a[3] == 'club' then C.Gangs = {} else C.Clubs = {} end
            local ok = maybeRecruit(pid, false, true)
            C.Clubs, C.Gangs = keep.Clubs, keep.Gangs
            print(ok and 'approach sent' or 'nobody available (already in one, or an offer is pending)')
        else
            print(maybeRecruit(pid, false, true) and 'approach sent' or 'nobody available')
        end
    end
end, true)
