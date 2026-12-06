local ESX = exports['es_extended']:getSharedObject()
local C = Config
local L, R, RC, MT, FD = C.Loyalty, C.Requests, C.Recruit, C.Meeting, C.Feud

-- saved in gmc_settings 'gangs':
--   loyalty[gangId][clubKey] = -100..100   (a gang's loyalty to a club)
--   requests[identifier] = { { id, gang, item, qty, deadline, club, clubName, rush } }
--   rep[identifier][gangId]  = your own standing with a gang
--   members[identifier] = { gang, since }      -- the gang you're in
--   offers[identifier] = gangId                -- a gang asked you in, waiting for your answer
--   summons[identifier] = { club, clubName, leader, gang, at, deadline }  -- your club wants a word
--   marked[identifier][clubId] = true          -- a club you walked away from: they want you dead
--   news = { latest happenings, newest first }
local G = nil
local GANG = {}
for _, g in ipairs(C.Gangs) do GANG[g.id] = g end
local NPC_CLUBS = { 'rust_devils', 'iron_saints', 'black_vultures', 'steel_pilgrims', 'coyote_kings', 'grim_wardens' }
local ITEMS = { 'weed', 'meth', 'coke', 'pistol', 'smg' }

local function now() return exports.gmc_time:GetTime() end
local function absMin(t) return t.abs * 1440 + t.hour * 60 + t.minute end
local function xp(src) return ESX.GetPlayerFromId(src) end
local function notify(src, title, text, kind)
    TriggerClientEvent('gmc_basics:notify', src, { title = title, description = text, type = kind or 'inform', duration = 14000 })
end
local function save()
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'gangs', json.encode(G) })
end
local function clubOf(src) local ok, c = pcall(function() return exports.gmc_turf:ClubOf(src) end) return ok and c or nil end
local function clubNames() local ok, n = pcall(function() return exports.gmc_turf:ClubNames() end) return ok and n or {} end
local function product(item) local ok, p = pcall(function() return exports.gmc_turf:ProductInfo(item) end) return ok and p or nil end
local function isOwn(key) return key and key:sub(1, 4) == 'own:' end
local function violence(key)
    if key and key:sub(1, 5) == 'gang:' then return C.GangViolence[key:sub(6)] or FD.gangViolence end
    return C.Violence[key] or 0.3
end
local function violenceText(v)
    if v >= 0.7 then return 'They don\'t let people walk away.' end
    if v >= 0.45 then return 'They have a temper.' end
    return 'They mostly settle things with words.'
end

local function loyalty(gangId, clubKey) return clubKey and (G.loyalty[gangId] or {})[clubKey] or 0 end
local function stanceOf(n) return n >= L.ally and 'ally' or (n <= L.enemy and 'enemy' or 'neutral') end
local function rep(identifier, gangId) return (G.rep[identifier] or {})[gangId] or 0 end
local onRepChange = nil
local function addRep(identifier, gangId, n)
    G.rep[identifier] = G.rep[identifier] or {}
    G.rep[identifier][gangId] = math.max(-100, math.min(100, rep(identifier, gangId) + n))
    if onRepChange then onRepChange(identifier, gangId) end
end
local function news(text)
    table.insert(G.news, 1, text)
    while #G.news > 12 do table.remove(G.news) end
end

local function addLoyalty(gangId, clubKey, n, clubName)
    if not clubKey then return end
    G.loyalty[gangId] = G.loyalty[gangId] or {}
    local before = loyalty(gangId, clubKey)
    local after = math.max(-100, math.min(100, before + n))
    G.loyalty[gangId][clubKey] = after
    local s0, s1 = stanceOf(before), stanceOf(after)
    if s0 ~= s1 then
        local g = GANG[gangId]
        local what = ({ ally = 'now ride with', enemy = 'are at war with', neutral = 'are done with' })[s1]
        news(('The %s %s %s.'):format(g.name, what, clubName or clubKey))
        return s1
    end
end

MySQL.ready(function()
    local saved = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'gangs' })
    G = saved and json.decode(saved) or nil
    if not G then
        -- every gang starts out with a history: one club it trusts, one it hates
        G = { loyalty = {}, lastDay = now().abs }
        for _, g in ipairs(C.Gangs) do
            G.loyalty[g.id] = {}
            for _, c in ipairs(NPC_CLUBS) do G.loyalty[g.id][c] = math.random(-20, 35) end
            G.loyalty[g.id][NPC_CLUBS[math.random(#NPC_CLUBS)]] = math.random(60, 80)
            G.loyalty[g.id][NPC_CLUBS[math.random(#NPC_CLUBS)]] = math.random(-60, -35)
        end
    end
    for _, k in ipairs({ 'requests', 'news', 'rep', 'members', 'offers', 'summons', 'marked', 'size', 'dead' }) do G[k] = G[k] or {} end
    for _, g in ipairs(C.Gangs) do
        if G.size[g.id] == nil then G.size[g.id] = math.random(FD.gangSize[1], FD.gangSize[2]) end
    end
    save()
    print(('[gmc_gangs] ready: %d gangs'):format(#C.Gangs))
end)

-- ------------------------------------------------------------------ feuds: kill them all, or they keep coming
local jailRelease, willJoin
local function isGangKey(key) return key:sub(1, 5) == 'gang:' end
-- a would-be recruit says yes this often: violent crews scare people off
willJoin = function(key) return math.random() >= violence(key) * C.RecruitFear end
exports('Violence', function(key) return violence(key) end)
local function gangOfKey(key) return GANG[key:sub(6)] end
local function keyName(key)
    if isGangKey(key) then local g = gangOfKey(key) return g and g.name or key end
    return clubNames()[key] or key
end
local function keyPlace(key)
    if isGangKey(key) then local g = gangOfKey(key) return g and { x = g.center.x, y = g.center.y, z = g.center.z } end
    local ok, h = pcall(function() return exports.gmc_club:ClubhouseOf(key) end)
    return ok and h and { x = h.x, y = h.y, z = h.z } or nil
end
local function membersOf(key)
    if isGangKey(key) then return G.size[key:sub(6)] or 0 end
    local ok, n = pcall(function() return exports.gmc_turf:ClubMembers(key) end)
    return ok and n or 0
end
local function setMembers(key, n, wiped)
    if isGangKey(key) then G.size[key:sub(6)] = n return end
    pcall(function() exports.gmc_turf:SetClubMembers(key, n, wiped) end)
end
local function isWiped(key) return G.dead[key] ~= nil end
local function gangGone(gangId) return G.dead['gang:' .. gangId] ~= nil end
-- no boss right now (3 game days after one is killed)
NOBODY = "Whoever's left" -- what a gang with no boss gets called in messages
local function leaderless(gangId) return G and G.leaderless and G.leaderless[gangId] ~= nil end
local function leaderlessKey(key) return type(key) == 'string' and key:sub(1, 5) == 'gang:' and leaderless(key:sub(6)) end
exports('IsWiped', isWiped)

-- territory decides how big a gang can get (2026-12-05)
local function zonesHeld(key) -- blocks held
    local n = 0
    for _, k in pairs(G.cells or {}) do if k == key then n = n + 1 end end
    return n
end
local function gangCap(gid)
    return math.floor(C.Turf.capBase + C.Turf.capPerCell * math.max(9, zonesHeld('gang:' .. gid)))
end

local function notifyAll(title, text, kind)
    for _, sid in ipairs(GetPlayers()) do notify(tonumber(sid), title, text, kind) end
end
local function srcOf(identifier) local x = ESX.GetPlayerFromIdentifier(identifier) return x and x.source end

local function mark(identifier, key, why)
    G.marked[identifier] = G.marked[identifier] or {}
    if G.marked[identifier][key] then return end
    G.marked[identifier][key] = true
    local s = srcOf(identifier)
    if s then
        notify(s, keyName(key), ('%s The %s want you dead. There is no peace now - the only way out is to kill every last one of them.')
            :format(why or '', keyName(key)), 'error')
        TriggerClientEvent('gmc_gangs:refresh', s)
    end
end

onRepChange = function(identifier, gangId)
    if rep(identifier, gangId) <= FD.gangMarkAt and not gangGone(gangId) then
        mark(identifier, 'gang:' .. gangId, 'You\'ve hurt them too many times.')
    end
end

-- every last member is dead: the feud ends, and somebody starts recruiting
local takeOverFn, restoreHomeFn = nil, nil -- set in the territory section
local function wipe(key, byKey)
    local enemies = {}
    for identifier, list in pairs(G.marked) do
        if list[key] then enemies[#enemies + 1] = identifier list[key] = nil end
    end
    G.dead[key] = { stage = 'rebuilding', leader = FD.leaders[math.random(#FD.leaders)], leaderAlive = true, recruits = 0,
        enemies = enemies, at = keyPlace(key), lastGrow = absMin(now()) }
    setMembers(key, 0, true)
    if takeOverFn then pcall(takeOverFn, key, byKey) end
    if isGangKey(key) then
        for _, list in pairs(G.requests) do
            for i = #list, 1, -1 do if 'gang:' .. list[i].gang == key then table.remove(list, i) end end
        end
        for identifier, m in pairs(G.members) do if 'gang:' .. m.gang == key then G.members[identifier] = nil end end
    end
    news(('The %s were wiped out. %s is trying to put them back together.'):format(keyName(key), G.dead[key].leader))
    notifyAll(keyName(key), ('Every last member of the %s is dead. Word is %s is out recruiting to bring them back. Kill %s and every recruit before there are %d of them, or they come back - and they\'ll come for you.')
        :format(keyName(key), G.dead[key].leader, G.dead[key].leader, FD.rebuildAt), 'warning')
    print(('[gmc_gangs] %s wiped out, %s rebuilding'):format(key, G.dead[key].leader))
end

local function finish(key)
    local d = G.dead[key]
    d.stage = 'gone'
    news(('The %s are finished for good.'):format(keyName(key)))
    notifyAll(keyName(key), ('%s and every recruit are dead. The %s are finished for good.'):format(d.leader, keyName(key)), 'success')
end

local function rebuilt(key)
    local d = G.dead[key]
    G.dead[key] = nil
    setMembers(key, FD.rebuildAt, false)
    news(('%s rebuilt the %s.'):format(d.leader, keyName(key)))
    -- they take their home blocks back
    if restoreHomeFn then pcall(restoreHomeFn, key) end
    for _, identifier in ipairs(d.enemies or {}) do
        G.marked[identifier] = G.marked[identifier] or {}
        G.marked[identifier][key] = true
        local s = srcOf(identifier)
        if s then
            notify(s, keyName(key), ('%s has %d members. The %s are back - and they picked up right where the old crew left off: killing you.')
                :format(d.leader, FD.rebuildAt, keyName(key)), 'error')
            TriggerClientEvent('gmc_gangs:refresh', s)
        end
    end
end

-- ------------------------------------------------------------------ Bolingbroke lets people out
local exconTaken = {}   -- identifier -> count this release
jailRelease = function(t)
    G.lastRelease = t.abs
    exconTaken = {}
    local n = math.random(C.Jail.count[1], C.Jail.count[2])
    GlobalState.gmcRelease = { day = t.abs, untilMin = t.abs * 1440 + (C.Jail.hour + C.Jail.hours) * 60, count = n, seed = math.random(1, 99999) }
    -- every crew that's rebuilding has somebody waiting at the gate
    for key, d in pairs(G.dead) do
        if d.stage == 'rebuilding' and d.leaderAlive then
            local k = 0
            for _ = 1, math.random(FD.jailRecruits[1], FD.jailRecruits[2]) do if willJoin(key) then k = k + 1 end end
            d.recruits = d.recruits + k
            for _, identifier in ipairs(d.enemies or {}) do
                local s = srcOf(identifier)
                if s then notify(s, keyName(key), ('%s was waiting at the Bolingbroke gate this morning and drove off with %d new recruits. %d of %d.')
                    :format(d.leader, k, math.min(d.recruits, FD.rebuildAt), FD.rebuildAt), 'warning') end
            end
            if d.recruits >= FD.rebuildAt then rebuilt(key) end
        end
    end
    for _, g in ipairs(C.Gangs) do
        if not gangGone(g.id) and not leaderless(g.id) then
            local k = 0
            for _ = 1, math.random(C.Jail.gangGrowth[1], C.Jail.gangGrowth[2]) do if willJoin('gang:' .. g.id) then k = k + 1 end end
            G.size[g.id] = math.min(gangCap(g.id), (G.size[g.id] or 0) + k)
        end
    end
    pcall(function() exports.gmc_turf:JailRelease(C.Violence, C.RecruitFear) end)
    news(('Bolingbroke let %d people out this morning. The clubs and gangs were waiting at the gate.'):format(n))
end

-- you talked someone fresh out of Bolingbroke into riding with your club or your set
lib.callback.register('gmc_gangs:excon', function(src, choice)
    local x = xp(src)
    if not x then return false, 'Huh?' end
    local rel = GlobalState.gmcRelease
    if not rel or absMin(now()) > rel.untilMin then return false, 'They\'re all gone.' end
    if #(GetEntityCoords(GetPlayerPed(src)) - C.Jail.gate) > 200.0 then return false, 'Huh?' end
    exconTaken[x.identifier] = (exconTaken[x.identifier] or 0) + 1
    if exconTaken[x.identifier] > 10 then return false, 'That\'s everybody worth asking.' end
    local forKey = choice == 'gang' and G.members[x.identifier] and ('gang:' .. G.members[x.identifier].gang) or (clubOf(src) or {}).key
    if math.random() > 0.7 or (forKey and not willJoin(forKey)) then
        local scary = forKey and violence(forKey) >= 0.6
        return true, false, scary and keyName(forKey) or nil
    end
    if choice == 'gang' then
        local m = G.members[x.identifier]
        if not m or gangGone(m.gang) then return false, 'You\'re not in a gang.' end
        G.size[m.gang] = math.min(gangCap(m.gang) + 5, (G.size[m.gang] or 0) + 1)
        addRep(x.identifier, m.gang, 3)
        G.loyalTo = G.loyalTo or {} G.loyalTo[x.identifier] = (G.loyalTo[x.identifier] or 0) + 1
        save()
        return true, ('"The %s? Yeah. I need people right now." The set just got bigger.'):format(GANG[m.gang].name)
    end
    local club = clubOf(src)
    if not club or isOwn(club.key) then return false, 'You don\'t ride with a club.' end
    if not isWiped(club.key) then
        local ok, n = pcall(function() return exports.gmc_turf:ClubMembers(club.key) end)
        if ok and n then pcall(function() exports.gmc_turf:SetClubMembers(club.key, n + 1) end) end
    end
    pcall(function() exports.gmc_club:AddRep(x.identifier, 5) end)
    return true, ('"%s? I heard of them. Yeah, I\'ll come by." Your club has another prospect - and you get the credit.'):format(club.name)
end)

-- ------------------------------------------------------------------ sneak attacks: they pay whoever's turf you're on
local hosts = nil
local lastSneak = {}
local function hostPlaces()
    if hosts then return hosts end
    local list = {}
    for _, id in ipairs(NPC_CLUBS) do
        local p = keyPlace(id)
        if p then list[#list + 1] = { key = id, at = vector3(p.x, p.y, p.z), r = C.Sneak.near } end
    end
    for _, g in ipairs(C.Gangs) do list[#list + 1] = { key = 'gang:' .. g.id, at = g.center, r = g.radius } end
    if #list > #C.Gangs then hosts = list end
    return list
end

CreateThread(function()
    while not G do Wait(1000) end
    while true do
        Wait(C.Sneak.checkSec * 1000)
        for _, sid in ipairs(GetPlayers()) do
            local src = tonumber(sid)
            local x = xp(src)
            local list = x and G.marked[x.identifier]
            if list and next(list) and os.time() - (lastSneak[src] or 0) > C.Sneak.cooldownMin * 60 then
                local here = GetEntityCoords(GetPlayerPed(src))
                local host = nil
                for _, h in ipairs(hostPlaces()) do
                    if #(here - h.at) < h.r and not isWiped(h.key) then host = h break end
                end
                -- out without your cut, nobody's got your back: easier to come at (user rule 2026-12-06)
                local cut = Player(src).state.gmcCut
                if host and math.random() < C.Sneak.chance * (cut and 1.0 or 2.0) then
                    local active = {}
                    for key in pairs(list) do if key ~= host.key and membersOf(key) > 0 then active[#active + 1] = key end end
                    if #active > 0 then
                        local key = active[math.random(#active)]
                        local n = math.min(membersOf(key), 2 + math.ceil(violence(key) * 3))
                        local how = math.random() < 0.5 and 'paid' or 'asked'
                        lastSneak[src] = os.time()
                        TriggerClientEvent('gmc_gangs:sneak', src, key, keyName(key), n, keyName(host.key), how, violence(key))
                        news(('The %s %s the %s to let their people in.'):format(keyName(key), how == 'paid' and 'paid' or 'got permission from', keyName(host.key)))
                        print(('[gmc_gangs] sneak: %s sends %d at %s on %s turf (%s)'):format(key, n, GetPlayerName(src), host.key, how))
                    end
                end
            end
        end
    end
end)

-- the client reports each kill in a feud: role = 'member' | 'recruit' | 'leader'
lib.callback.register('gmc_gangs:feudKill', function(src, key, role)
    local x = xp(src)
    if not x or type(key) ~= 'string' then return false end
    if role == 'member' then
        if not (G.marked[x.identifier] or {})[key] or isWiped(key) then return false end
        local left = math.max(0, membersOf(key) - (leaderlessKey(key) and 2 or 1)) -- no boss: every loss hurts double
        setMembers(key, left, false)
        if left == 0 then
            local club = clubOf(src)
            local mine = G.members[x.identifier]
            wipe(key, (club and club.key) or (mine and ('gang:' .. mine.gang)) or nil)
        end
        save()
        return { left = left }
    end
    local d = G.dead[key]
    if not d or d.stage ~= 'rebuilding' then return false end
    if role == 'leader' and d.leaderAlive then
        d.leaderAlive = false
        d.leaderDiedAt = absMin(now())
    elseif role == 'recruit' then
        d.recruits = math.max(0, d.recruits - 1)
    end
    if not d.leaderAlive and d.recruits == 0 then finish(key) end
    save()
    return { recruits = d.recruits, leaderAlive = d.leaderAlive, stage = d.stage }
end)

-- ------------------------------------------------------------------ orders
local function newRequest(identifier, gangId, club)
    local g = GANG[gangId]
    local item = math.random() < 0.65 and g.likes[math.random(#g.likes)] or ITEMS[math.random(#ITEMS)]
    local gun = item == 'pistol' or item == 'smg'
    local qty = gun and math.random(R.gunQty[1], R.gunQty[2]) or math.random(R.drugQty[1], R.drugQty[2])
    local hours = math.random(R.deadlineHours[1], R.deadlineHours[2])
    local list = G.requests[identifier] or {}
    local req = { id = math.random(100000, 999999), gang = gangId, item = item, qty = qty, hours = hours,
        deadline = absMin(now()) + hours * 60, rush = hours <= R.rushHours,
        club = club and club.key or nil, clubName = club and club.name or nil }
    list[#list + 1] = req
    G.requests[identifier] = list
    return req
end

local function payFor(req, identifier)
    local p = product(req.item)
    if not p then return 0 end
    local trust = math.max(loyalty(req.gang, req.club), rep(identifier, req.gang))
    local mult = R.premium * (1 + math.max(0, trust) * R.loyaltyBonus)
    if req.rush then mult = mult * (1 + R.rushBonus) end
    local m = G.members[identifier]
    if m and m.gang == req.gang then mult = mult * (1 + R.memberBonus) end
    return math.floor(p.mc * mult) * req.qty
end

local function sendRequest(src, identifier, g, club)
    local req = newRequest(identifier, g.id, club)
    local p = product(req.item)
    local from = club and club.name or 'you'
    notify(src, g.name, ('%s%s from the %s wants %d %s%s of %s from %s within %d hours. Pays $%d. Phone > Gangs.')
        :format(req.rush and 'RUSH: ' or '', g.boss, g.name, req.qty, p.unit, req.qty == 1 and '' or 's', p.label, from, req.hours, payFor(req, identifier)),
        req.rush and 'warning' or 'inform')
    return req
end

local function viewFor(src)
    local x = xp(src)
    if not x then return false end
    local id = x.identifier
    local club = clubOf(src)
    local names = clubNames()
    local t = now()
    local myGang = G.members[id] and G.members[id].gang
    local gangs = {}
    for _, g in ipairs(C.Gangs) do
        local mine = club and loyalty(g.id, club.key) or 0
        local best, bestN, worst, worstN = nil, -999, nil, 999
        for key, n in pairs(G.loyalty[g.id] or {}) do
            if n > bestN then best, bestN = key, n end
            if n < worstN then worst, worstN = key, n end
        end
        local stance = club and stanceOf(mine) or 'neutral'
        if myGang == g.id then stance = 'ally' end
        if (G.marked[id] or {})['gang:' .. g.id] then stance = 'enemy' end
        gangs[#gangs + 1] = {
            id = g.id, mine = mine, stance = stance, member = myGang == g.id, rep = rep(id, g.id), wiped = gangGone(g.id), size = G.size[g.id], held = zonesHeld('gang:' .. g.id), cap = gangCap(g.id), boss = g.boss, leaderless = leaderless(g.id),
            closest = best and bestN >= L.ally and (names[best] or 'a club') or nil,
            enemyOf = worst and worstN <= L.enemy and (names[worst] or 'a club') or nil,
        }
    end
    local reqs = {}
    for _, r in ipairs(G.requests[id] or {}) do
        local p = product(r.item)
        reqs[#reqs + 1] = { id = r.id, gang = r.gang, item = r.item, label = p and p.label or r.item, unit = p and p.unit or 'unit',
            qty = r.qty, hoursLeft = math.max(0, math.floor((r.deadline - absMin(t)) / 60)), pay = payFor(r, id), rush = r.rush,
            have = exports.gmc_turf:StashCount(id, r.item) }
    end
    local sm = G.summons[id]
    local summons = sm and { clubName = sm.clubName, leader = sm.leader, gang = sm.gang, at = sm.at,
        hoursLeft = math.max(0, math.floor((sm.deadline - absMin(t)) / 60)), mood = violenceText(violence(sm.club)) } or nil
    local marked, feuds = {}, {}
    for key in pairs(G.marked[id] or {}) do
        marked[#marked + 1] = keyName(key)
        feuds[#feuds + 1] = { key = key, name = keyName(key), left = membersOf(key), at = keyPlace(key), gang = isGangKey(key) and key:sub(6) or nil, violence = violence(key) }
    end
    local dead = {}
    for key, d in pairs(G.dead) do
        dead[#dead + 1] = { key = key, name = keyName(key), stage = d.stage, leader = d.leader, leaderAlive = d.leaderAlive,
            recruits = d.recruits, at = d.at, gang = isGangKey(key) and key:sub(6) or nil, violence = violence(key) }
    end
    local clubWarn = nil
    if G.offers[id] and club and not isOwn(club.key) and stanceOf(loyalty(G.offers[id], club.key)) ~= 'ally' then
        clubWarn = club.name
    end
    for _, gv in ipairs(gangs) do gv.pboss = G.pboss and G.pboss[gv.id] and G.pboss[gv.id].name or nil end
    return { boss = BossView and BossView(id, myGang) or nil,
        clubOwn = club and isOwn(club.key) or false, club = club and club.name or false, gangs = gangs, requests = reqs, news = G.news, myGang = myGang or false,
        offer = G.offers[id] or false, offerWarn = clubWarn, summons = summons, marked = marked, feuds = feuds, dead = dead, rebuildAt = FD.rebuildAt }
end

lib.callback.register('gmc_gangs:state', function(src) return viewFor(src) end)

lib.callback.register('gmc_gangs:deliver', function(src, reqId)
    local x = xp(src)
    if not x then return false, 'Huh?' end
    local list = G.requests[x.identifier] or {}
    local req, idx
    for i, r in ipairs(list) do if r.id == reqId then req, idx = r, i end end
    if not req then return false, 'That order is gone.' end
    local g = GANG[req.gang]
    if gangGone(req.gang) then table.remove(list, idx) save() return false, ('The %s are gone.'):format(g.name) end
    if #(GetEntityCoords(GetPlayerPed(src)) - g.center) > g.radius then return false, ('Bring it to %s, in %s.'):format(g.boss, g.hood) end
    if not exports.gmc_turf:TakeStash(x.identifier, req.item, req.qty) then
        return false, ('You need %d in your stash. Buy product at the compound.'):format(req.qty)
    end
    local pay = payFor(req, x.identifier)
    table.remove(list, idx)
    exports.ox_inventory:AddItem(src, 'black_money', pay)
    local changed = addLoyalty(req.gang, req.club, L.delivered, req.clubName)
    addRep(x.identifier, req.gang, req.rush and RC.perRush or RC.perOrder)
    save()
    print(('[gmc_gangs] %s delivered %d %s to %s ($%d)'):format(GetPlayerName(src), req.qty, req.item, g.name, pay))
    local msg = ('%s counts it and nods. $%d dirty money. The %s won\'t forget who came through.'):format(g.boss, pay, g.name)
    if changed == 'ally' then msg = msg .. (' The %s ride with %s now.'):format(g.name, req.clubName) end
    return true, msg
end)

-- you shot one of theirs in their hood
RegisterNetEvent('gmc_gangs:killed', function(gangId)
    local src = source
    local x = xp(src)
    if not GANG[gangId] or not x then return end
    addRep(x.identifier, gangId, RC.killed)
    local club = clubOf(src)
    if (G.marked[x.identifier] or {})['gang:' .. gangId] then save() return end -- counted by feudKill
    local changed = club and addLoyalty(gangId, club.key, L.killed, club.name)
    save()
    if changed == 'enemy' then
        notify(src, GANG[gangId].name, ('You\'ve spilled too much %s blood. They\'re at war with %s now - stay out of %s.'):format(GANG[gangId].name, club.name, GANG[gangId].hood), 'error')
        TriggerClientEvent('gmc_gangs:refresh', src)
    end
end)

-- ------------------------------------------------------------------ joining a gang
lib.callback.register('gmc_gangs:answerRecruit', function(src, yes)
    local x = xp(src)
    if not x then return false, 'Huh?' end
    local gid = G.offers[x.identifier]
    if not gid then return false, 'Nobody is asking.' end
    local g = GANG[gid]
    G.offers[x.identifier] = nil
    if not yes then
        addRep(x.identifier, gid, -5)
        save()
        return true, ('%s shrugs. "Your loss."'):format(g.boss)
    end
    if G.members[x.identifier] then return false, 'You already claim a set.' end
    local club = clubOf(src)
    if club and not isOwn(club.key) and stanceOf(loyalty(gid, club.key)) == 'enemy' then
        save()
        return false, ('The %s are at war with %s. That\'s not happening.'):format(g.name, club.name)
    end
    G.members[x.identifier] = { gang = gid, since = now().abs }
    addRep(x.identifier, gid, 10)
    save()
    news(('%s is %s now.'):format(GetPlayerName(src), g.name))
    local msg = ('You\'re %s now. %s turf is your turf, and their orders pay you more.'):format(g.name, g.hood)
    if club and not isOwn(club.key) and stanceOf(loyalty(gid, club.key)) ~= 'ally' then
        msg = msg .. (' %s will hear about this - the %s don\'t ride with them.'):format(club.name, g.name)
    end
    return true, msg
end)

lib.callback.register('gmc_gangs:leaveGang', function(src)
    local x = xp(src)
    local m = x and G.members[x.identifier]
    if not m then return false, 'You\'re not in a gang.' end
    G.members[x.identifier] = nil
    if BossLeft then BossLeft(x.identifier, m.gang) end
    addRep(x.identifier, m.gang, RC.quit)
    if G.summons[x.identifier] and G.summons[x.identifier].gang == m.gang then G.summons[x.identifier] = nil end
    save()
    return true, ('You\'re done with the %s. They won\'t forget it.'):format(GANG[m.gang].name)
end)

-- ------------------------------------------------------------------ your club wants a word
local function walkAway(src, identifier, sm, why)
    pcall(function() exports.gmc_club:LeaveClub(src) end)
    pcall(function() exports.gmc_turf:AddStanding(identifier, sm.club, -MT.standingLoss) end)
    G.marked[identifier] = G.marked[identifier] or {}
    G.marked[identifier][sm.club] = true
    G.summons[identifier] = nil
    G.requests[identifier] = {}
    news(('%s %s and is an enemy of %s now.'):format(GetPlayerName(src), why, sm.clubName))
    save()
end

-- you're in a gang that isn't allied with your club: the club calls you in
local function checkPlayer(src, m)
    local x = xp(src)
    if not x then return end
    local id = x.identifier
    local mem = G.members[id]
    local sm = G.summons[id]
    if sm then
        if m > sm.deadline then
            walkAway(src, id, sm, 'never showed up for a sit-down')
            notify(src, sm.clubName, ('You didn\'t show. %s took that as your answer - your patch is gone and you\'re their enemy. %s')
                :format(sm.leader, violenceText(violence(sm.club))), 'error')
            TriggerClientEvent('gmc_gangs:refresh', src)
            if math.random() < violence(sm.club) then
                TriggerClientEvent('gmc_gangs:hit', src, sm.clubName, 2 + math.ceil(violence(sm.club) * 4), sm.club)
            end
        end
        return
    end
    if not mem then return end
    local club = clubOf(src)
    if not club or isOwn(club.key) then return end
    if stanceOf(loyalty(mem.gang, club.key)) == 'ally' then return end
    local member = exports.gmc_club:GetMember(id)
    local house = exports.gmc_club:GetClubhouse(id)
    if not house then return end
    G.summons[id] = { club = club.key, clubName = club.name, leader = member and member.leader or 'The president', gang = mem.gang,
        at = { x = house.x, y = house.y, z = house.z }, deadline = m + MT.hours * 60 }
    save()
    local g = GANG[mem.gang]
    notify(src, club.name, ('%s: "I hear you wear %s colors. The %s don\'t ride with us. Clubhouse, %d hours. Come alone." %s')
        :format(G.summons[id].leader, g.name, g.name, MT.hours, violenceText(violence(club.key))), 'error')
    TriggerClientEvent('gmc_gangs:refresh', src)
end

lib.callback.register('gmc_gangs:meeting', function(src, choice)
    local x = xp(src)
    local sm = x and G.summons[x.identifier]
    if not sm then return false end
    local at = vector3(sm.at.x, sm.at.y, sm.at.z)
    if #(GetEntityCoords(GetPlayerPed(src)) - at) > 40.0 then return false end
    local g = GANG[sm.gang]
    if choice == 'gang' then
        G.members[x.identifier] = nil
        addRep(x.identifier, sm.gang, RC.quit)
        G.summons[x.identifier] = nil
        pcall(function() exports.gmc_turf:AddStanding(x.identifier, sm.club, 5) end)
        save()
        return { kill = false, text = ('%s nods. "Good. Burn those %s colors. You\'re one of us - act like it."'):format(sm.leader, g.name) }
    end
    local v = violence(sm.club)
    local kill = math.random() < v
    walkAway(src, x.identifier, sm, ('turned in a %s patch for the %s'):format(sm.clubName, g.name))
    print(('[gmc_gangs] %s left %s for %s (violence %.2f, kill=%s)'):format(GetPlayerName(src), sm.clubName, g.name, v, tostring(kill)))
    if kill then
        return { kill = true, key = sm.club, crew = 3 + math.ceil(v * 5), text = ('%s stands up. "Nobody walks out of here with our secrets." The door is locked.'):format(sm.leader) }
    end
    return { kill = false, text = ('%s: "Take the patch off and get out. Next time we see you, you\'re fair game."'):format(sm.leader) }
end)

-- ------------------------------------------------------------------ the streets, one game day at a time
local function dailyTick()
    local names = clubNames()
    -- the other clubs do business with the gangs too; the violent ones burn bridges
    for _, g in ipairs(C.Gangs) do
        if math.random() < R.npcChancePerDay then
            local club = NPC_CLUBS[math.random(#NPC_CLUBS)]
            if stanceOf(loyalty(g.id, club)) ~= 'enemy' then
                local v = violence(club)
                local ok = math.random() < (0.85 - v * 0.3)
                addLoyalty(g.id, club, ok and L.npcWin or math.floor(L.npcFail * (1 + v)), names[club])
            end
        end
    end
    for _, sid in ipairs(GetPlayers()) do
        local src = tonumber(sid)
        local x = xp(src)
        if x then
            local id = x.identifier
            local club = clubOf(src)
            local myGang = G.members[id] and G.members[id].gang
            -- orders: from every gang that isn't at war with your club, or from your own set
            for _, g in ipairs(C.Gangs) do
                local open = #(G.requests[id] or {})
                local ok = ((club and stanceOf(loyalty(g.id, club.key)) ~= 'enemy') or myGang == g.id)
                    and not gangGone(g.id) and not (G.marked[id] or {})['gang:' .. g.id]
                if open < R.maxOpen and ok and math.random() < R.chancePerDay then sendRequest(src, id, g, club) end
            end
            -- recruiting: gangs you've done right by may ask you in
            if not myGang and not G.offers[id] and math.random() < RC.chancePerDay then
                local pool = {}
                for _, g in ipairs(C.Gangs) do
                    local warring = club and not isOwn(club.key) and stanceOf(loyalty(g.id, club.key)) == 'enemy'
                    if rep(id, g.id) >= RC.need and not warring and not gangGone(g.id) then pool[#pool + 1] = g end
                end
                if #pool > 0 then
                    local g = pool[math.random(#pool)]
                    G.offers[id] = g.id
                    TriggerClientEvent('gmc_gangs:recruit', src, g.id)
                end
            end
            -- clubs you walked away from come looking
            for key in pairs(G.marked[id] or {}) do
                if math.random() < violence(key) * MT.hitPerDay then
                    local n = math.min(membersOf(key), 2 + math.ceil(violence(key) * 4))
                    if n > 0 then TriggerClientEvent('gmc_gangs:hit', src, keyName(key), n, key) break end
                end
            end
        end
    end
end

CreateThread(function()
    while not G do Wait(1000) end
    while true do
        Wait(15000)
        local t = now()
        if t then
            local changed = false
            if t.abs > (G.lastDay or t.abs) then
                G.lastDay = t.abs
                dailyTick()
                if BossDaily then BossDaily() end
                changed = true
            end
            local m = absMin(t)
            for identifier, list in pairs(G.requests) do
                for i = #list, 1, -1 do
                    local r = list[i]
                    if m > r.deadline then
                        table.remove(list, i)
                        addLoyalty(r.gang, r.club, L.late, r.clubName)
                        addRep(identifier, r.gang, -5)
                        changed = true
                        local who = ESX.GetPlayerFromIdentifier(identifier)
                        if who then notify(who.source, GANG[r.gang].name, ('You never brought the %s what they asked for. They remember.'):format(GANG[r.gang].name), 'error') end
                    end
                end
            end
            for _, sid in ipairs(GetPlayers()) do checkPlayer(tonumber(sid), m) end
            if t.hour >= C.Jail.hour and t.hour < C.Jail.hour + C.Jail.hours and G.lastRelease ~= t.abs then
                jailRelease(t)
                changed = true
            end
            for key, d in pairs(G.dead) do
                if d.stage == 'rebuilding' then
                    if d.leaderAlive and m - (d.lastGrow or m) >= FD.recruitEveryHours * 60 then
                        d.lastGrow = m
                        changed = true
                        if math.random() < FD.streetChance and willJoin(key) then d.recruits = d.recruits + 1 end
                        if d.recruits >= FD.rebuildAt then rebuilt(key)
                        elseif d.recruits >= math.floor(FD.rebuildAt / 2) and not d.warned then
                            d.warned = true
                            for _, identifier in ipairs(d.enemies or {}) do
                                local s = srcOf(identifier)
                                if s then notify(s, keyName(key), ('%s has %d recruits for the new %s. %d more and they come for you.'):format(d.leader, d.recruits, keyName(key), FD.rebuildAt - d.recruits), 'warning') end
                            end
                        end
                    elseif not d.leaderAlive and d.recruits > 0 and m - (d.leaderDiedAt or m) >= FD.stepUpHours * 60 then
                        d.recruits = d.recruits - 1
                        d.leader = FD.leaders[math.random(#FD.leaders)]
                        d.leaderAlive, d.lastGrow = true, m
                        changed = true
                        news(('%s stepped up to rebuild the %s.'):format(d.leader, keyName(key)))
                    end
                end
            end
            if changed then save() end
        end
    end
end)

-- server console (testing): gmcgangs day | request <gang> | recruit <gang> | rep <gang> <n> | loyalty <gang> <n> | hit [key] | reset
--   feuds (key = club id or gang:<id>): feud <key> | unfeud <key> | size <key> <n> | grow <key>
RegisterCommand('gmcgangs', function(src, args)
    if src ~= 0 then return end
    local cmd, gid = args[1], args[2] or ''
    if cmd == 'reset' then MySQL.update.await("DELETE FROM gmc_settings WHERE setting_key = 'gangs'") print('[gmc_gangs] reset - restart the resource') return end
    if cmd == 'day' then dailyTick() end
    if cmd == 'release' then G.lastRelease = nil jailRelease(now()) end
    for _, sid in ipairs(GetPlayers()) do
        local s = tonumber(sid)
        local x, club = xp(s), clubOf(s)
        if x then
            if cmd == 'request' and GANG[gid] then sendRequest(s, x.identifier, GANG[gid], club)
            elseif cmd == 'recruit' and GANG[gid] then G.offers[x.identifier] = gid TriggerClientEvent('gmc_gangs:recruit', s, gid)
            elseif cmd == 'rep' and GANG[gid] then addRep(x.identifier, gid, tonumber(args[3]) or 25)
            elseif cmd == 'loyalty' and GANG[gid] and club then G.loyalty[gid][club.key] = tonumber(args[3]) or 0
            elseif cmd == 'hit' then TriggerClientEvent('gmc_gangs:hit', s, club and club.name or 'Rust Devils MC', 3, args[2] or 'rust_devils')
            elseif cmd == 'feud' and gid ~= '' then mark(x.identifier, gid, 'Test.')
            elseif cmd == 'size' and gid ~= '' then setMembers(gid, tonumber(args[3]) or 3, false)
            elseif cmd == 'grow' and G.dead[gid] then G.dead[gid].lastGrow = 0
            elseif cmd == 'unfeud' and gid ~= '' then (G.marked[x.identifier] or {})[gid] = nil
            elseif cmd == 'sneak' and gid ~= '' then TriggerClientEvent('gmc_gangs:sneak', s, gid, keyName(gid), tonumber(args[3]) or 3, 'Iron Saints MC', 'paid') end
            TriggerClientEvent('gmc_gangs:refresh', s)
            print(('[gmc_gangs] %s: club=%s gang=%s offer=%s summons=%s rep=%s'):format(GetPlayerName(s), club and club.key or '-',
                json.encode(G.members[x.identifier]), tostring(G.offers[x.identifier]), json.encode(G.summons[x.identifier]), json.encode(G.rep[x.identifier])))
        end
    end
    save()
    print('[gmc_gangs] sizes ' .. json.encode(G.size) .. ' dead ' .. json.encode(G.dead))
end, true)


-- gmc_street: a gang heard about your record and sends somebody to find you.
-- Sets up the offer (answered with gmc_gangs:answerRecruit) and returns who's asking, or nil.
exports('StreetRecruit', function(src, gid)
    local x = xp(src)
    local g = GANG[gid]
    if not x or not g or G.members[x.identifier] or G.offers[x.identifier] or gangGone(gid) then return nil end
    local club = clubOf(src)
    if club and not isOwn(club.key) and stanceOf(loyalty(gid, club.key)) == 'enemy' then return nil end
    G.offers[x.identifier] = gid
    save()
    TriggerClientEvent('gmc_gangs:refresh', src)
    return { name = g.name, leader = g.boss, hood = g.hood, models = g.models }
end)

-- the gang a player claims, or nil (gmc_street)
exports('GangOf', function(identifier) local m = G and G.members[identifier] return m and m.gang or nil end)


-- ===========================================================================
-- TERRITORY (2026-12-05, blocks): G.cells["ix:iy"] = owner key ('gang:<id>' or a club id).
-- Crews start with the blocks around home and grow at random by personality (violence).
-- Clean sales on a block push your crew into it; wiping a crew hands you all its blocks.
-- ===========================================================================
local T = C.Turf
local CELL = T.cell

local function ownerName(key)
    if not key then return 'nobody' end
    return keyName(key)
end

local function cellOf(x, y) return math.floor(x / CELL), math.floor(y / CELL) end
local function cellKey(ix, iy) return ix .. ':' .. iy end
local function cellAt(at) return cellKey(cellOf(at.x, at.y)) end
local function cellXY(k)
    local ix, iy = k:match('^(-?%d+):(-?%d+)$')
    return tonumber(ix), tonumber(iy)
end
local function cellCentre(k)
    local ix, iy = cellXY(k)
    return vector2((ix + 0.5) * CELL, (iy + 0.5) * CELL)
end

-- every crew that has a home: gangs (hood centre) and the clubs (clubhouse)
local function bases()
    local out = {}
    for _, g in ipairs(C.Gangs) do out['gang:' .. g.id] = vector2(g.center.x, g.center.y) end
    for id, at in pairs(ClubBases) do out[id] = at end
    return out
end
local BASES = bases()
local function homeCell(key) local b = BASES[key] return b and cellAt(b) or nil end

-- is this block city ground (inside a measured neighborhood) - or close enough to an out-of-town crew's home?
local function landOk(k, key)
    local c = cellCentre(k)
    local far = OutOfTown[key]
    if far and BASES[key] and #(c - BASES[key]) < far then return true end
    for _, z in pairs(Zones) do
        local b = z.box
        if c.x >= b[1] and c.x <= b[2] and c.y >= b[3] and c.y <= b[4] then return true end
    end
    return false
end
local function zoneLabelAt(at)
    local best, bd = nil, 1e9
    for _, z in pairs(Zones) do
        local b = z.box
        if at.x >= b[1] and at.x <= b[2] and at.y >= b[3] and at.y <= b[4] then
            local d = #(vector2(at.x, at.y) - z.c)
            if d < bd then best, bd = z.label, d end
        end
    end
    return best
end

local function cellsOf(key)
    local n = 0
    for _, k in pairs(G.cells or {}) do if k == key then n = n + 1 end end
    return n
end
local function wantsCells(key) return T.cellsBase + math.floor(T.cellsViolence * violence(isGangKey(key) and key or key)) end

local function pushCells()
    TriggerClientEvent('gmc_gangs:cells', -1, G.cells)
end

local function claim(k, key, why, quiet)
    local before = G.cells[k]
    G.cells[k] = key
    if G.cellPress then G.cellPress[k] = nil end
    if not quiet then
        local where = zoneLabelAt(cellCentre(k)) or 'a block'
        local line = ('The %s took a block in %s%s.'):format(ownerName(key), where, why and (' - ' .. why) or '')
        news(line)
        if before then notifyAll(where, line, 'warning') end
        print(('[gmc_gangs] block %s (%s): %s -> %s (%s)'):format(k, where, tostring(before), key, why or 'grew'))
    end
end

local function startCells()
    G.cells, G.cellPress = {}, {}
    for key, b in pairs(BASES) do
        local hx, hy = cellOf(b.x, b.y)
        for dx = -T.startRadius, T.startRadius do
            for dy = -T.startRadius, T.startRadius do
                local k = cellKey(hx + dx, hy + dy)
                if not G.cells[k] then G.cells[k] = key end
            end
        end
    end
end

-- a crew was wiped out: whoever finished it takes every block it held (home included)
local function takeOver(deadKey, byKey)
    if not G.cells then return end
    local n = 0
    for k, owner in pairs(G.cells) do
        if owner == deadKey then G.cells[k] = byKey n = n + 1 end
    end
    if n > 0 then
        local line = byKey and ('Every block the %s held belongs to the %s now.'):format(ownerName(deadKey), ownerName(byKey))
            or ('The %s are gone. Their blocks are open ground.'):format(ownerName(deadKey))
        news(line)
        notifyAll(ownerName(deadKey), line, 'warning')
    end
    pushCells()
end
takeOverFn = takeOver

-- a rebuilt gang takes its home blocks back
restoreHomeFn = function(key)
    local b = BASES[key]
    if not b or not G.cells then return end
    local hx, hy = cellOf(b.x, b.y)
    for dx = -T.startRadius, T.startRadius do
        for dy = -T.startRadius, T.startRadius do G.cells[cellKey(hx + dx, hy + dy)] = key end
    end
    pushCells()
end

-- one random step outward for a crew; wild crews sometimes bite a block off a neighbor
local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
-- (2026-12-06, user: "the clubs' territory should be around wherever their clubhouse is")
local function inReach(k, key)
    local b = BASES[key]
    if not b or OutOfTown[key] then return true end
    return #(cellCentre(k) - b) <= (T.maxReach or 420.0)
end
-- drop blocks that are too far from home or cut off from it; home is always held
local function prune()
    local changed = 0
    for key, b in pairs(BASES) do
        if not isWiped(key) then
            local home = homeCell(key)
            if G.cells[home] ~= key then G.cells[home] = key changed = changed + 1 end
            local seen, queue = { [home] = true }, { home }
            while #queue > 0 do
                local k = table.remove(queue)
                local ix, iy = cellXY(k)
                for _, d in ipairs(DIRS) do
                    local nk = cellKey(ix + d[1], iy + d[2])
                    if not seen[nk] and G.cells[nk] == key and inReach(nk, key) then seen[nk] = true queue[#queue + 1] = nk end
                end
            end
            for k, o in pairs(G.cells) do
                if o == key and not seen[k] then G.cells[k] = nil changed = changed + 1 end
            end
        end
    end
    if changed > 0 then print(('[gmc_gangs] turf tidy: %d blocks fixed (too far from home / cut off)'):format(changed)) end
    return changed
end
PruneFn = prune
local function grow(key)
    local open, rival = {}, {}
    for k, owner in pairs(G.cells) do
        if owner == key then
            local ix, iy = cellXY(k)
            for _, d in ipairs(DIRS) do
                local nk = cellKey(ix + d[1], iy + d[2])
                local o = G.cells[nk]
                if not o then
                    if landOk(nk, key) and inReach(nk, key) then open[#open + 1] = nk end
                elseif o ~= key and nk ~= homeCell(o) and not isWiped(o) and inReach(nk, key) then
                    rival[#rival + 1] = nk
                end
            end
        end
    end
    local v = violence(key)
    if #rival > 0 and v >= T.raidViolence and math.random() < T.raidChance then
        local k = rival[math.random(#rival)]
        -- (2026-12-06) it's a fight everybody hears about first, not a done deal
        if ClashFn and ClashFn(key, G.cells[k], k) then return true end
        claim(k, key, ('taken from the %s'):format(ownerName(G.cells[k])))
        return true
    end
    if #open > 0 then
        claim(open[math.random(#open)], key, nil, true)
        return true
    end
end

-- the crew a player sells for: their club, or their gang if they have no club
local function crewOf(src, identifier)
    local club = clubOf(src)
    if club and club.key then return club.key end
    local m = G.members[identifier]
    return m and ('gang:' .. m.gang) or nil
end
local pendingHit = {}   -- src -> { key, kind, item }

-- THE DOMINANT CLUB watches everybody's numbers (2026-12-05)
local lastWarn = {}
local function domWatch()
    if GetResourceState('gmc_turf') ~= 'started' then return false end
    local ok, dom = pcall(function() return exports.gmc_turf:Dominant() end)
    if not ok or not dom or not dom.key or isWiped(dom.key) then return false end
    local big, bigN = nil, 0
    for key in pairs(BASES) do
        if key ~= dom.key and not isWiped(key) then
            local n = membersOf(key)
            if n > bigN then big, bigN = key, n end
        end
    end
    if dom.kind ~= 'npc' then
        -- a player's club runs the Compound: tell them who's catching up
        if big and (not lastWarn[big] or os.time() - lastWarn[big] > 3600) then
            lastWarn[big] = os.time()
            for _, sid in ipairs(GetPlayers()) do
                local s = tonumber(sid)
                local c = clubOf(s)
                if c and c.key == dom.key then
                    notify(s, 'The Compound', ('The %s are up to %d members. Nobody should get bigger than you - deal with it.'):format(ownerName(big), bigN), 'warning')
                end
            end
        end
        return false
    end
    local domN = dom.members or membersOf(dom.key)
    if not big or bigN < domN * T.domWatch then return false end
    -- 1) recruit to stay on top
    local want = bigN + math.random(T.domLead[1], T.domLead[2])
    if domN < want then
        domN = math.min(want, domN + math.random(T.domRecruit[1], T.domRecruit[2]))
        setMembers(dom.key, domN, false)
    end
    local changedBlocks = false
    -- 2) cut the rival down (2026-12-06: announced first; it only lands if they win the fight)
    local function doHit()
        local have = membersOf(big)
        local loss = math.min(math.random(T.domHitLoss[1], T.domHitLoss[2]), math.max(0, have - T.threatFloor))
        if loss > 0 then setMembers(big, have - loss, false) end
        -- take one of their border blocks (never home)
        local home, border = homeCell(big), {}
        for k, owner in pairs(G.cells) do
            if owner == big and k ~= home then
                local ix, iy = cellXY(k)
                for _, d in ipairs(DIRS) do
                    if G.cells[cellKey(ix + d[1], iy + d[2])] ~= big then border[#border + 1] = k break end
                end
            end
        end
        if #border > 0 then
            local k = border[math.random(#border)]
            local ix, iy = cellXY(k)
            local touching = false
            for _, d in ipairs(DIRS) do if G.cells[cellKey(ix + d[1], iy + d[2])] == dom.key then touching = true end end
            if touching then claim(k, dom.key, ('taken off the %s'):format(ownerName(big)), true) else G.cells[k] = nil end
            changedBlocks = true
        end
        local line = ('The %s hit the %s: %d of theirs are out of action. Nobody gets bigger than the %s.'):format(dom.name or ownerName(dom.key), ownerName(big), loss, dom.name or ownerName(dom.key))
        news(line)
        notifyAll(dom.name or 'The Compound', line, 'warning')
        print(('[gmc_gangs] dominant %s (%d) hit %s (%d -> %d)'):format(dom.key, domN, big, have, have - loss))
        changedBlocks = true
    end
    if math.random() < T.domHit and not (ClashFn and ClashFn(dom.key, big, nil, function() doHit() pushCells() end)) then
        doHit()
        -- 3) and if it's your crew getting big, they may come for you
        for _, sid in ipairs(GetPlayers()) do
            local s = tonumber(sid)
            local x = xp(s)
            if x and crewOf(s, x.identifier) == big and not pendingHit[s] and math.random() < T.domHitPlayer then
                pendingHit[s] = { key = dom.key, kind = 'kill' }
                SetTimeout(math.random(20, 60) * 1000, function()
                    if GetPlayerName(s) then TriggerClientEvent('gmc_gangs:turfHit', s, { key = dom.key, name = dom.name or ownerName(dom.key), kind = 'kill' }) else pendingHit[s] = nil end
                end)
            end
        end
    end
    return changedBlocks
end

CreateThread(function()
    while not G do Wait(1000) end
    if not G.cells or G.cellsVersion ~= 1 then
        startCells()
        G.cellsVersion = 1
        G.zones, G.press = nil, nil -- (the earlier neighborhood version)
    end
    G.cellPress = G.cellPress or {}
    -- (2026-12-06) the Reapers moved to Strawberry: they take their new home blocks
    if not G.reapersMoved then
        G.reapersMoved = true
        if not isWiped('gang:reapers') and restoreHomeFn then restoreHomeFn('gang:reapers') end
    end
    prune()
    save()
    local n = 0 for _ in pairs(G.cells) do n = n + 1 end
    print(('[gmc_gangs] territory: %d blocks held'):format(n))
    pushCells()
    local lastDecay = os.time()
    while true do
        Wait(T.growEveryMin * 60000)
        local changed = false
        for key in pairs(BASES) do
            if not isWiped(key) and cellsOf(key) > 0 and cellsOf(key) < wantsCells(key)
                and math.random() < T.growBase + T.growViolence * violence(key) then
                if grow(key) then changed = true end
            end
        end
        if prune() > 0 then changed = true end
        -- the calm crews get pushed around: robbed, beaten, run off their corners
        for key in pairs(BASES) do
            local v = violence(key)
            if not isWiped(key) and math.random() < T.threatChance * (1 - v) then
                local have = membersOf(key)
                local lose = math.min(math.random(T.threatLoss[1], T.threatLoss[2]), math.max(0, have - T.threatFloor))
                if lose > 0 then setMembers(key, have - lose, false) end
                local lostBlock = nil
                if math.random() < T.threatBlock and cellsOf(key) > 1 then
                    -- a border block (never home) goes to the wildest neighbor, or is simply abandoned
                    local border, home = {}, homeCell(key)
                    for k, owner in pairs(G.cells) do
                        if owner == key and k ~= home then
                            local ix, iy = cellXY(k)
                            for _, d in ipairs(DIRS) do
                                if G.cells[cellKey(ix + d[1], iy + d[2])] ~= key then border[#border + 1] = k break end
                            end
                        end
                    end
                    if #border > 0 then
                        local k = border[math.random(#border)]
                        local ix, iy = cellXY(k)
                        local taker, tv = nil, v
                        for _, d in ipairs(DIRS) do
                            local o = G.cells[cellKey(ix + d[1], iy + d[2])]
                            if o and o ~= key and violence(o) > tv then taker, tv = o, violence(o) end
                        end
                        if taker then claim(k, taker, ("the %s couldn't hold it"):format(ownerName(key)), true) else G.cells[k] = nil end
                        lostBlock = taker or 'nobody'
                        changed = true
                    end
                end
                if lose > 0 or lostBlock then
                    if math.random() < 0.5 then
                        news(('The %s took another beating%s.'):format(ownerName(key), lostBlock and ' and gave up a block' or ''))
                    end
                    print(('[gmc_gangs] threat: %s lost %d members%s'):format(key, lose, lostBlock and (', a block to ' .. lostBlock) or ''))
                end
            end
        end
        -- the dominant club keeps the most numbers in the city
        if domWatch() then changed = true end
        -- gangs with no boss fall apart until somebody steps up
        G.leaderless = G.leaderless or {}
        local nowMin = absMin(now())
        for gid, l in pairs(G.leaderless) do
            local g = GANG[gid]
            if not g or gangGone(gid) then
                G.leaderless[gid] = nil
            elseif nowMin - l.since >= T.leaderlessDays * 1440 then
                local pick
                repeat pick = FD.leaders[math.random(#FD.leaders)] until pick ~= l.old
                G.leaderless[gid] = nil
                G.bosses = G.bosses or {}
                G.bosses[gid] = pick
                g.boss = pick
                local line = ('%s steps up to run the %s. They\'re back on their feet.'):format(pick, g.name)
                news(line) notifyAll(g.name, line, 'warning')
                print(('[gmc_gangs] %s has a new boss: %s'):format(gid, pick))
                TriggerClientEvent('gmc_gangs:refresh', -1)
            else
                local key = 'gang:' .. gid
                local have = G.size[gid] or 0
                G.size[gid] = math.max(3, have - math.random(T.leaderlessDrift[1], T.leaderlessDrift[2]))
                if math.random() < T.leaderlessBlock then
                    local home, border = homeCell(key), {}
                    for k, owner in pairs(G.cells) do
                        if owner == key and k ~= home then border[#border + 1] = k end
                    end
                    if #border > 0 then
                        local k = border[math.random(#border)]
                        local ix, iy = cellXY(k)
                        local taker, tv = nil, -1
                        for _, d in ipairs(DIRS) do
                            local o = G.cells[cellKey(ix + d[1], iy + d[2])]
                            if o and o ~= key and violence(o) > tv then taker, tv = o, violence(o) end
                        end
                        if taker then claim(k, taker, ('the %s have nobody running them'):format(ownerName(key)), true) else G.cells[k] = nil end
                        changed = true
                    end
                end
                print(('[gmc_gangs] leaderless %s: %d members, %.1f days to a new boss'):format(gid, G.size[gid], (T.leaderlessDays * 1440 - (nowMin - l.since)) / 1440))
            end
        end
        -- a gang that lost ground can't keep everybody: some drift off
        for _, g in ipairs(C.Gangs) do
            local cap = gangCap(g.id)
            if not gangGone(g.id) and (G.size[g.id] or 0) > cap then
                G.size[g.id] = math.max(cap, G.size[g.id] - math.random(1, 2))
            end
        end
        -- unfinished pushes fade
        if os.time() - lastDecay >= T.decayEveryMin * 60 then
            lastDecay = os.time()
            for _, list in pairs(G.cellPress) do
                for k, v in pairs(list) do list[k] = v * T.decay if list[k] < 1 then list[k] = nil end end
            end
        end
        if changed then pushCells() end
        save()
    end
end)

local function territoryAt(at)
    -- the gang hood circles (where a gang's people hang out)
    local best, bestD = nil, 1e9
    for _, g in ipairs(C.Gangs) do
        local d = #(vector2(at.x, at.y) - vector2(g.center.x, g.center.y))
        if d < g.radius and d < bestD then best, bestD = g, d end
    end
    return best
end
exports('TerritoryAt', function(at) local g = territoryAt(at) return g and g.id or nil end)
exports('BlockOwner', function(at) return G and G.cells and G.cells[cellAt(at)] or nil end)


local pendingClaim = {} -- src -> list of { cell, crew, qty, void }

-- did the sale stay clean? no cops, not robbed, not dead, not locked up
local function settleClaim(src, c)
    if not GetPlayerName(src) then return end
    local x = xp(src)
    if not x then return end
    local ped = GetPlayerPed(src)
    local jailed = GetResourceState('gmc_law') == 'started' and exports.gmc_law:IsJailed(src)
    local why
    if c.void then why = 'you got robbed'
    elseif GetEntityHealth(ped) <= 0 then why = 'you went down'
    elseif jailed then why = 'you got locked up'
    elseif (GetPlayerWantedLevel(src) or 0) > 0 then why = 'the cops are on you' end
    local where = zoneLabelAt(cellCentre(c.cell)) or 'that block'
    if why then
        notify(src, where, ('That sale doesn\'t count toward the block - %s.'):format(why), 'error')
        return
    end
    local owner = G.cells[c.cell]
    if owner == c.crew or (owner and c.cell == homeCell(owner)) then return end
    G.cellPress[c.cell] = G.cellPress[c.cell] or {}
    local have = (G.cellPress[c.cell][c.crew] or 0) + c.qty
    G.cellPress[c.cell][c.crew] = have
    local need = (owner and not leaderlessKey(owner)) and T.claimHeld or T.claimOpen
    if have >= need then
        claim(c.cell, c.crew, ('%s moved product there and nobody could stop it'):format(x.getName()))
        pushCells()
        notify(src, where, ('The block is %s turf now.'):format(ownerName(c.crew)), 'success')
    else
        notify(src, where, ('Clean sale. This block: %d of %d to make it %s turf.'):format(math.floor(have), need, ownerName(c.crew)), 'success')
    end
    save()
end

-- gmc_turf: a player just sold product. Whose block is it, and does anybody come for them?
-- Returns { place = own|ally|foreign|open, text } for the sale message.
exports('TurfSale', function(src, item, qty)
    local x = xp(src)
    if not x or not G or not G.cells then return nil end
    local id = x.identifier
    local at = GetEntityCoords(GetPlayerPed(src))
    local k = cellAt(at)
    local owner = G.cells[k]
    local crew = crewOf(src, id)
    local club = clubOf(src)
    local myClub = club and club.key
    if owner and owner == crew then return { place = 'own', text = 'Your block.' } end
    local ownerGang = owner and isGangKey(owner) and owner:sub(6)
    if ownerGang and myClub and not isOwn(myClub) and stanceOf(loyalty(ownerGang, myClub)) == 'ally' then
        return { place = 'ally', text = ('A %s block, but they ride with your club.'):format(ownerName(owner)) }
    end
    -- whose people come for you
    local key, chance = owner, T.foreign
    if key and isGangKey(key) then
        local gid = key:sub(6)
        if myClub and not isOwn(myClub) and stanceOf(loyalty(gid, myClub)) == 'enemy' then chance = T.enemy end
        addRep(id, gid, -T.repLoss)
    elseif not key then
        -- nobody's block: the closest crew might still hear about it
        local near, nd = nil, 600.0
        for bk, b in pairs(BASES) do
            local d = #(vector2(at.x, at.y) - b)
            if d < nd and bk ~= crew and not isWiped(bk) then near, nd = bk, d end
        end
        if near then key, chance = near, T.neutral end
    end
    local home = owner and k == homeCell(owner)
    local text = owner and ('A %s block. Word travels.'):format(ownerName(owner)) or 'Nobody holds this block.'
    -- every sale on a block that isn't yours is a push to take it - if it stays clean
    if crew and not home then
        local c = { cell = k, crew = crew, qty = qty }
        pendingClaim[src] = pendingClaim[src] or {}
        table.insert(pendingClaim[src], c)
        SetTimeout(T.cleanSeconds * 1000, function()
            local list = pendingClaim[src] or {}
            for i, v in ipairs(list) do if v == c then table.remove(list, i) break end end
            settleClaim(src, c)
        end)
        text = text .. (' Stay clean for %d minutes and it counts toward taking it.'):format(math.floor(T.cleanSeconds / 60))
    elseif not crew then
        text = text .. ' (Join a club or a gang to take ground.)'
    elseif home then
        text = text .. ' It\'s their home block - it only falls when they do.'
    end
    if not key or isWiped(key) or leaderlessKey(key) or key == crew or pendingHit[src] or math.random() > chance then
        save()
        return { place = owner and 'foreign' or 'open', text = text }
    end
    local kind = math.random() < violence(key) * 0.7 and 'kill' or 'rob'
    pendingHit[src] = { key = key, kind = kind, item = item }
    print(('[gmc_gangs] %s sold on %s ground - they send a crew to %s them'):format(GetPlayerName(src), ownerName(key), kind))
    SetTimeout(math.random(T.delay[1], T.delay[2]) * 1000, function()
        if not GetPlayerName(src) then pendingHit[src] = nil return end
        local gg = isGangKey(key) and gangOfKey(key)
        TriggerClientEvent('gmc_gangs:turfHit', src, { key = key, name = ownerName(key), kind = kind, gang = gg and gg.id or nil })
    end)
    save()
    return { place = 'foreign', text = text }
end)

lib.callback.register('gmc_gangs:cells', function() return G and G.cells or {} end)

-- test / admin: gmcblocks [grow <n>] [reset]
RegisterCommand('gmcblocks', function(src, a)
    if src ~= 0 or not G then return end
    if a[1] == 'reset' then startCells() G.cellsVersion = 1 end
    if a[1] == 'leaderless' and a[2] then
        G.leaderless = G.leaderless or {}
        if a[3] == 'off' then G.leaderless[a[2]] = nil
        else G.leaderless[a[2]] = { since = absMin(now()) - math.floor((tonumber(a[3]) or 0) * 1440), old = GANG[a[2]] and GANG[a[2]].boss } if GANG[a[2]] then GANG[a[2]].boss = NOBODY end end
        print('[gmc_gangs] leaderless: ' .. json.encode(G.leaderless))
        TriggerClientEvent('gmc_gangs:refresh', -1)
    end
    if a[1] == 'dom' then
        local ok, dom = pcall(function() return exports.gmc_turf:Dominant() end)
        local sizes = {}
        for key in pairs(BASES) do sizes[#sizes + 1] = ('%s=%d'):format(key, membersOf(key)) end
        table.sort(sizes)
        print(('[gmc_gangs] dominant %s | %s'):format(ok and dom and json.encode(dom) or '?', table.concat(sizes, ' ')))
        if a[2] == 'set' and a[3] and tonumber(a[4]) then setMembers(a[3], tonumber(a[4]), false) print('[gmc_gangs] set ' .. a[3] .. ' = ' .. a[4]) end
        if a[2] == 'run' then print('[gmc_gangs] domWatch -> ' .. tostring(domWatch())) end
    end
    if a[1] == 'grow' then
        for _ = 1, tonumber(a[2]) or 1 do
            for key in pairs(BASES) do
                if not isWiped(key) and cellsOf(key) < wantsCells(key) and math.random() < T.growBase + T.growViolence * violence(key) then grow(key) end
            end
        end
    end
    save()
    pushCells()
    local out = {}
    for key in pairs(BASES) do out[#out + 1] = ('%s %d/%d'):format(key, cellsOf(key), wantsCells(key)) end
    table.sort(out)
    print('[gmc_gangs] blocks: ' .. table.concat(out, ', '))
end, true)

-- they caught you: hand it over
lib.callback.register('gmc_gangs:turfRobbed', function(src)
    local x = xp(src)
    local h = pendingHit[src]
    if not x or not h then return false, '' end
    pendingHit[src] = nil
    for _, c in ipairs(pendingClaim[src] or {}) do c.void = true end
    local lost = {}
    for _, item in ipairs({ 'weed', 'meth', 'coke' }) do
        local n = exports.gmc_turf:StashCount(x.identifier, item)
        if n > 0 and exports.gmc_turf:TakeStash(x.identifier, item, n) then
            local p = product(item)
            lost[#lost + 1] = ('%d %s'):format(n, p and p.label or item)
        end
    end
    local dirty = exports.ox_inventory:GetItemCount(src, 'black_money') or 0
    local take = math.floor(dirty * 0.5)
    if take > 0 then exports.ox_inventory:RemoveItem(src, 'black_money', take) lost[#lost + 1] = ('$%d dirty money'):format(take) end
    return true, #lost > 0 and table.concat(lost, ', ') or 'nothing - you were carrying nothing'
end)
RegisterNetEvent('gmc_gangs:turfHitDone', function() pendingHit[source] = nil end)
-- you shot one of a club's crew
RegisterNetEvent('gmc_gangs:clubCrewKilled', function(clubId)
    local x = xp(source)
    if x and clubNames()[clubId] then pcall(function() exports.gmc_turf:AddStanding(x.identifier, clubId, -8) end) end
end)

-- ------------------------------------------------------------------ black market on the corner
local CO = C.Corner
local function payAny(src, x, amount)
    local dirty = exports.ox_inventory:GetItemCount(src, 'black_money') or 0
    local cash = x.getAccount('money').money
    if dirty + cash < amount then return false end
    local fromDirty = math.min(dirty, amount)
    if fromDirty > 0 then exports.ox_inventory:RemoveItem(src, 'black_money', fromDirty) end
    if amount - fromDirty > 0 then x.removeAccountMoney('money', amount - fromDirty, 'Corner') end
    return true
end

local function cornerPrice(id, gid, item, qty)
    local p = product(item)
    if not p then return nil end
    local each = (G.members[id] and G.members[id].gang == gid) and p.buy or math.floor(p.buy * CO.markup)
    return each * qty, p
end

lib.callback.register('gmc_gangs:cornerMenu', function(src, gid)
    local x = xp(src)
    local g = GANG[gid]
    if not x or not g then return nil end
    local items = {}
    for _, item in ipairs(CO.drugs) do
        local each, p = cornerPrice(x.identifier, gid, item, 1)
        if p then items[#items + 1] = { item = item, label = p.label, unit = p.unit, each = each } end
    end
    -- (2026-12-05) the gangs buy their product from the clubs and don't sell guns
    return { drugs = items, guns = {}, lots = CO.lots }
end)

lib.callback.register('gmc_gangs:cornerBuy', function(src, gid, kind, what, qty)
    local x = xp(src)
    local g = GANG[gid]
    if not x or not g then return false, 'Huh?' end
    local id = x.identifier
    if gangGone(gid) then return false, 'There\'s nobody left to sell to you.' end
    if #(GetEntityCoords(GetPlayerPed(src)) - g.center) > g.radius + 30.0 then return false, ('Come see %s on the block.'):format(g.boss) end
    local club = clubOf(src)
    local mine = G.members[id] and G.members[id].gang == gid
    if (G.marked[id] or {})['gang:' .. gid] or (not mine and club and not isOwn(club.key) and stanceOf(loyalty(gid, club.key)) == 'enemy') then
        return false, ('%s: "I don\'t sell to your people."'):format(g.boss)
    end
    if CornerEnemy and CornerEnemy(src) then return false, ('%s: "You\'re on the big club\'s list. I can\'t be seen selling to you."'):format(g.boss) end
    if kind == 'gun' then
        if true then return false, ('%s: "Guns? Go see the clubs."'):format(g.boss) end
        local gn = CO.guns[tonumber(what) or 0]
        if not gn or (gn.gangs and not gn.gangs[gid]) then return false, 'Huh?' end
        if not exports.ox_inventory:CanCarryItem(src, gn.weapon, 1) then return false, 'You can\'t carry that.' end
        if not payAny(src, x, gn.price) then return false, ('That\'s $%d. Cash or dirty money.'):format(gn.price) end
        exports.ox_inventory:AddItem(src, gn.weapon, 1, { registered = false })
        addRep(id, gid, 1)
        save()
        return true, ('%s. No serial number - don\'t get caught with it.'):format(gn.label)
    end
    qty = math.floor(tonumber(qty) or 0)
    local okQty = false
    for _, n in ipairs(CO.lots) do if n == qty then okQty = true end end
    if not okQty then return false, 'Huh?' end
    local total, p = cornerPrice(id, gid, what, qty)
    if not total then return false, 'Huh?' end
    if not payAny(src, x, total) then return false, ('That\'s $%d. Cash or dirty money.'):format(total) end
    exports.gmc_turf:AddStash(id, what, qty)
    addRep(id, gid, 1)
    save()
    return true, ('%d %s%s of %s for $%d. It\'s in your stash. Sell it on corners you\'re allowed on.'):format(qty, p.unit, qty == 1 and '' or 's', p.label, total)
end)

-- ===========================================================================
-- CLUBHOUSE DEALERS (2026-12-05). The clubs are the supply:
--  * club members buy guns and product - from their own club and clubs they're allied with
--  * gang members (and anybody without a club) buy product only
--  * nobody sells to an enemy of the dominant club: rob a delivery van, or rob a club
--    you're not allied with
-- ===========================================================================
local CLUB_MARKUP = 1.35
local rulesFor
rulesFor = function(src)
    local ok, r = pcall(function() return exports.gmc_turf:DealerRules(src) end)
    r = ok and r or {}
    local x = xp(src)
    if x and r.dominant and (G.marked[x.identifier] or {})[r.dominant] then r.enemy = true end
    return r
end
-- may this player buy guns from this club's dealer?
CornerEnemy = function(src) return rulesFor(src).enemy == true end
local function gunsOk(r, clubId)
    if not r.club then return false end
    if r.club == clubId or (r.allied and r.allied[clubId]) then return true end
    -- the dominant club and the clubs on its side look after each other
    local sides = r.sides or {}
    if r.club == r.dominant and sides[clubId] then return true end
    if clubId == r.dominant and sides[r.club] then return true end
    return false
end
local function atClubhouse(src, clubId)
    if Player(src).state.gmcInside == clubId then return true end
    local base = ClubBases and ClubBases[clubId]
    if not base then return false end
    local p = GetEntityCoords(GetPlayerPed(src))
    return #(vector2(p.x, p.y) - vector2(base.x, base.y)) < 60.0
end
local function clubShopOk(src, clubId)
    if not (ClubBases and ClubBases[clubId]) then return false, 'Huh?' end
    local x = xp(src)
    if not x then return false, 'Huh?' end
    if not atClubhouse(src, clubId) then return false, 'Come by the clubhouse.' end
    if isWiped(clubId) then return false, 'There\'s nobody left here to sell to you.' end
    if (G.marked[x.identifier] or {})[clubId] then return false, '"You got some nerve showing up here. Get lost before we bury you."' end
    local r = rulesFor(src)
    if r.enemy then
        return false, ('"You\'re on the %s\'s list. Nobody in this city sells to you." (Rob a delivery van, or hit a club you\'re not allied with.)'):format(r.dominantName or 'big club')
    end
    return true, x, r
end
local function clubEach(r, clubId, p)
    if r.club == clubId then return p.buy end
    return math.floor(p.buy * CLUB_MARKUP)
end

lib.callback.register('gmc_gangs:clubShopMenu', function(src, clubId)
    local ok, x, r = clubShopOk(src, clubId)
    if not ok then return nil, x end
    local items = {}
    for _, item in ipairs(CO.drugs) do
        local p = product(item)
        if p then items[#items + 1] = { item = item, label = p.label, unit = p.unit, each = clubEach(r, clubId, p) } end
    end
    local guns, gunNote = {}, nil
    if gunsOk(r, clubId) then
        for i, gn in ipairs(CO.guns) do
            if not gn.gangs or violence(clubId) >= 0.6 then guns[#guns + 1] = { index = i, label = gn.label, price = gn.price } end
        end
    else
        gunNote = r.club and 'Guns only go to our own people and the clubs we ride with.' or 'Guns are for club people. Patch in somewhere first.'
    end
    return { drugs = items, guns = guns, gunNote = gunNote, lots = CO.lots, canRob = not gunsOk(r, clubId) }
end)

lib.callback.register('gmc_gangs:clubShopBuy', function(src, clubId, kind, what, qty)
    local ok, x, r = clubShopOk(src, clubId)
    if not ok then return false, x end
    if kind == 'gun' then
        if not gunsOk(r, clubId) then return false, '"Guns go to our people and our allies. Not you."' end
        local gn = CO.guns[tonumber(what) or 0]
        if not gn or (gn.gangs and violence(clubId) < 0.6) then return false, 'Huh?' end
        if not exports.ox_inventory:CanCarryItem(src, gn.weapon, 1) then return false, 'You can\'t carry that.' end
        if not payAny(src, x, gn.price) then return false, ('That\'s $%d. Cash or dirty money.'):format(gn.price) end
        exports.ox_inventory:AddItem(src, gn.weapon, 1, { registered = false })
        return true, ('%s. No serial number - don\'t get caught with it.'):format(gn.label)
    end
    qty = math.floor(tonumber(qty) or 0)
    local okQty = false
    for _, n in ipairs(CO.lots) do if n == qty then okQty = true end end
    local p = product(what)
    if not okQty or not p then return false, 'Huh?' end
    local total = clubEach(r, clubId, p) * qty
    if not payAny(src, x, total) then return false, ('That\'s $%d. Cash or dirty money.'):format(total) end
    exports.gmc_turf:AddStash(x.identifier, what, qty)
    return true, ('%d %s%s of %s for $%d. It\'s in your stash.'):format(qty, p.unit, qty == 1 and '' or 's', p.label, total)
end)

-- the haul from a robbery: some product and a gun or two
local ROB_GUNS = { 'WEAPON_PISTOL', 'WEAPON_PISTOL', 'WEAPON_SAWNOFFSHOTGUN', 'WEAPON_MICROSMG' }
local function haul(src, x, drugLots, guns)
    local got = {}
    for _ = 1, drugLots do
        local item = CO.drugs[math.random(#CO.drugs)]
        local p = product(item)
        local n = math.random(3, 8)
        if p then exports.gmc_turf:AddStash(x.identifier, item, n) got[#got + 1] = ('%d %s%s of %s'):format(n, p.unit, n == 1 and '' or 's', p.label) end
    end
    for _ = 1, guns do
        local w = ROB_GUNS[math.random(#ROB_GUNS)]
        if exports.ox_inventory:CanCarryItem(src, w, 1) then
            exports.ox_inventory:AddItem(src, w, 1, { registered = false })
            got[#got + 1] = w:gsub('WEAPON_', ''):lower():gsub('sawnoffshotgun', 'sawed-off'):gsub('microsmg', 'micro SMG')
        end
    end
    return table.concat(got, ', ')
end

-- rob a club's dealer (any club you're not allied with). The club never forgets.
local clubRobbed = {}
local robbing = {} -- src -> { club, at }
-- a gun pulled on the dealer: is this a robbery we allow?
lib.callback.register('gmc_gangs:robStart', function(src, clubId)
    if not (ClubBases and ClubBases[clubId]) or isWiped(clubId) then return false, 'Huh?' end
    local x = xp(src)
    if not x or not atClubhouse(src, clubId) then return false, 'Huh?' end
    local r = rulesFor(src)
    if gunsOk(r, clubId) then return false, 'These are your own people. Put that away.' end
    if clubRobbed[clubId] and os.time() - clubRobbed[clubId] < 1800 then return false, '"We already got hit today. There\'s nothing left in here."' end
    robbing[src] = { club = clubId, at = os.time() }
    return true
end)
lib.callback.register('gmc_gangs:robClub', function(src, clubId)
    pcall(function() exports.gmc_myclub:ClubActivity(src, 'rob') end) -- club life: a robbery counts
    local x = xp(src)
    local rb = robbing[src]
    if not x or not rb or rb.club ~= clubId or os.time() - rb.at > 600 or not atClubhouse(src, clubId) then return false, 'Huh?' end
    robbing[src] = nil
    clubRobbed[clubId] = os.time()
    local what = haul(src, x, 2, 1)
    mark(x.identifier, clubId, 'You robbed their clubhouse.')
    pcall(function() exports.gmc_turf:AddStanding(x.identifier, clubId, -40) end)
    save()
    news(('Somebody stuck up the %s clubhouse and walked out with their stash.'):format(ownerName(clubId)))
    print(('[gmc_gangs] %s robbed %s'):format(GetPlayerName(src), clubId))
    return true, what
end)

-- DELIVERY VANS: the dominant club runs product and guns to its people. Anybody can
-- hit one; the dominant club wants you dead after.
local deliveryFor = {} -- src -> os.time() a van was sent near them
-- you drove off with the van: the load is yours to unload, so the clock restarts
lib.callback.register('gmc_gangs:vanTaken', function(src)
    if deliveryFor[src] then deliveryFor[src] = os.time() end
    return true
end)
lib.callback.register('gmc_gangs:robDelivery', function(src)
    local x = xp(src)
    if not x or not deliveryFor[src] or os.time() - deliveryFor[src] > 2400 then return false end
    deliveryFor[src] = nil
    local what = haul(src, x, 3, math.random(1, 2))
    pcall(function() exports.gmc_myclub:ClubActivity(src, 'rob') end) -- club life: a robbery counts
    local ok, dom = pcall(function() return exports.gmc_turf:Dominant() end)
    if ok and dom and dom.key then mark(x.identifier, dom.key, 'You hit their delivery van.') end
    save()
    news(('A %s delivery van got hit. Somebody is going to pay for that.'):format(ok and dom and dom.name or 'club'))
    return true, what
end)

CreateThread(function()
    Wait(120000)
    while true do
        Wait(math.random(12, 20) * 60000)
        local ok, dom = pcall(function() return exports.gmc_turf:Dominant() end)
        if ok and dom and dom.key and not isWiped(dom.key) then
            for _, sid in ipairs(GetPlayers()) do
                local s = tonumber(sid)
                if math.random() < 0.6 then
                    deliveryFor[s] = os.time()
                    TriggerClientEvent('gmc_gangs:deliveryVan', s, { name = dom.name or ownerName(dom.key), key = dom.key })
                end
            end
        end
    end
end)
RegisterCommand('gmcvan', function(src, a)
    if src ~= 0 then return end
    local s = tonumber(a[1])
    local ok, dom = pcall(function() return exports.gmc_turf:Dominant() end)
    if not s or not ok or not dom then print('usage: gmcvan <playerId>') return end
    deliveryFor[s] = os.time()
    TriggerClientEvent('gmc_gangs:deliveryVan', s, { name = dom.name or ownerName(dom.key), key = dom.key })
    print('[gmc_gangs] delivery van sent near ' .. s)
end, true)
AddEventHandler('playerDropped', function() deliveryFor[source] = nil end)

-- test: gmcturfhit <playerId> <gangId> [rob|kill]  (no pending sale, so a "hand it over" takes nothing)
RegisterCommand('gmcturfhit', function(src, a)
    if src ~= 0 then return end
    local pid, g = tonumber(a[1]), GANG[a[2] or '']
    if not pid or not g then print('usage: gmcturfhit <playerId> <gangId> [rob|kill]') return end
    TriggerClientEvent('gmc_gangs:turfHit', pid, { key = 'gang:' .. g.id, name = g.name, kind = a[3] or 'rob', gang = g.id })
    print('[gmc_gangs] test crew sent from ' .. g.name)
end, true)


-- ------------------------------------------------------------------ bosses can die (2026-12-05)
-- Kill a gang's boss: the gang loses a man, somebody steps up, and the gang wants you dead.
local function applyBosses()
    G.bosses = G.bosses or {}
    for gid, name in pairs(G.bosses) do if GANG[gid] then GANG[gid].boss = name end end
    G.leaderless = G.leaderless or {}
    for gid in pairs(G.leaderless) do if GANG[gid] then GANG[gid].boss = NOBODY end end
end
CreateThread(function() while not G do Wait(1000) end applyBosses() end)

local bossDead = {}
RegisterNetEvent('gmc_gangs:bossKilled', function(gid)
    local src = source
    local x = xp(src)
    local g = GANG[gid]
    if not x or not g or gangGone(gid) then return end
    if bossDead[gid] and os.time() - bossDead[gid] < 120 then return end
    bossDead[gid] = os.time()
    if MutinyBossDown and MutinyBossDown(src, x, gid) then return end
    if leaderless(gid) then return end
    local old = (g.boss and g.boss ~= NOBODY) and g.boss or 'The boss'
    -- nobody runs them for 3 game days: some of them scatter right away
    G.leaderless = G.leaderless or {}
    G.leaderless[gid] = { since = absMin(now()), old = old }
    g.boss = NOBODY
    local size = G.size[gid] or 0
    local left = math.max(0, size - 1 - math.floor(size * T.leaderlessScatter))
    G.size[gid] = left
    local line = ('%s of the %s is dead. Nobody runs them now - they\'re at their weakest until somebody steps up (3 days).'):format(old, g.name)
    news(line)
    notifyAll(g.name, line, 'warning')
    print(('[gmc_gangs] %s killed boss %s (%s); leaderless, %d -> %d'):format(GetPlayerName(src), old, gid, size, left))
    if left == 0 then
        local club = clubOf(src)
        local mine = G.members[x.identifier]
        wipe('gang:' .. gid, (club and club.key) or (mine and ('gang:' .. mine.gang)) or nil)
    elseif not (G.members[x.identifier] and G.members[x.identifier].gang == gid) then
        mark(x.identifier, 'gang:' .. gid, ('You killed %s.'):format(old))
    end
    save()
    TriggerClientEvent('gmc_gangs:refresh', -1)
end)

-- a club officer is dead (gmc_story / gmc_turf): that club wants you dead
exports('MarkFor', function(identifier, key, why) if G then mark(identifier, key, why) save() end end)


-- how many members a crew can carry, from the blocks it holds (gmc_turf uses it for the clubs)
exports('CrewCap', function(key)
    if not G then return 60 end
    local n = 0
    for _, k in pairs(G.cells or {}) do if k == key then n = n + 1 end end
    return math.floor(C.Turf.capBase + C.Turf.capPerCell * math.max(9, n))
end)


-- gmc_world street talk (2026-12-05): what people around here are talking about
exports('News', function(n) local out = {} for i = 1, math.min(n or 3, #(G and G.news or {})) do out[i] = G.news[i] end return out end)
exports('OwnerName', function(key) return key and ownerName(key) or nil end)
exports('IsLeaderless', function(gid) return leaderless(gid) end)

-- gmcgiveload <playerId>: hand a player one van load (to make up for a van the scripts lost)
RegisterCommand('gmcgiveload', function(src, a)
    if src ~= 0 then return end
    local s = tonumber(a[1])
    if not s then for _, id in ipairs(GetPlayers()) do s = tonumber(id) end end -- no id: the (only) player online
    local x = s and ESX.GetPlayerFromId(s)
    if not x then print(('gmcgiveload: no ESX player for id %s (online: %s)'):format(tostring(s), table.concat(GetPlayers(), ','))) return end
    local what = haul(s, x, 3, math.random(1, 2))
    save()
    TriggerClientEvent('ox_lib:notify', s, { title = 'Street', description = ('The load from that van is in your stash: %s.'):format(what), type = 'success', duration = 10000 })
    print(('[gmc_gangs] gave %s a van load: %s'):format(x.getName(), what))
end, true)
exports('AddNews', function(text) if G and text then news(text) end end)

-- gangs riding with a club (they come to its parties, 2026-12-06)
exports('GangAllies', function(clubKey)
    local out = {}
    if not G then return out end
    for _, g in ipairs(C.Gangs) do
        if not gangGone(g.id) and stanceOf(loyalty(g.id, clubKey)) == 'ally' then
            out[#out + 1] = { id = g.id, name = g.name, models = g.models }
        end
    end
    return out
end)

-- ===========================================================================
-- CLASHES (2026-12-06, user: "the messages only explain the aftermath, they don't tell when
-- one club starts to attack another, or when a club is getting attacked they call for
-- alliance help. And if I'm neutral or don't have a club I can go help anybody to gain
-- favor"). A crew taking a block off another one is now a fight that's announced first.
-- ===========================================================================
local CL = C.Clash
local clash = nil
local clashSeq = 0

-- crew `mine` is on `key`'s team: the same crew, or gang/club allies
local function backs(mine, key)
    if not mine or not key then return false end
    if mine == key then return true end
    if isGangKey(key) and not isGangKey(mine) then return stanceOf(loyalty(key:sub(6), mine)) == 'ally' end
    if isGangKey(mine) and not isGangKey(key) then return stanceOf(loyalty(mine:sub(6), key)) == 'ally' end
    return false
end
local function crewOfSrc(s) local x = xp(s) return x and crewOf(s, x.identifier) or nil end
local function sideFor(s)
    local mine = crewOfSrc(s)
    if backs(mine, clash.def) then return 'def' end
    if backs(mine, clash.att) then return 'att' end
    return nil
end
local function tellPlayers()
    for _, sid in ipairs(GetPlayers()) do
        local s = tonumber(sid)
        TriggerClientEvent('gmc_gangs:clash', s, {
            id = clash.id, att = clash.att, def = clash.def, attName = ownerName(clash.att), defName = ownerName(clash.def),
            at = { x = clash.at.x, y = clash.at.y }, where = clash.where, phase = clash.phase, mySide = sideFor(s),
            left = math.max(0, (clash.phase == 'warn' and clash.startsAt or clash.endsAt) - os.time()) })
    end
end

ClashFn = function(att, def, k, onWin)
    if clash or not att or not def or att == def or isWiped(def) or isWiped(att) then return false end
    local at = k and cellCentre(k) or BASES[def]
    if not at then return false end
    clashSeq = clashSeq + 1
    local where = zoneLabelAt(at) or 'the street'
    clash = { id = clashSeq, att = att, def = def, k = k, at = at, where = where, phase = 'warn', onWin = onWin, helpers = {},
        startsAt = os.time() + CL.warn, endsAt = os.time() + CL.warn + CL.lasts }
    local an, dn, mins = ownerName(att), ownerName(def), math.ceil(CL.warn / 60)
    local line = ('Heads up: the %s are getting ready to roll on the %s in %s. It goes down in about %d minutes.'):format(an, dn, where, mins)
    news(line)
    for _, sid in ipairs(GetPlayers()) do
        local s = tonumber(sid)
        local side, mine = sideFor(s), crewOfSrc(s)
        if side == 'def' then
            notify(s, dn, mine == def and ('The %s are coming for us in %s in about %d minutes. Everybody get over there.'):format(an, where, mins)
                or ('The %s are calling on their allies: the %s are about to hit them in %s (about %d minutes). Get there and back them up. It is on your map.'):format(dn, an, where, mins), 'error')
        elseif side == 'att' then
            notify(s, an, mine == att and ('We ride on the %s in %s in about %d minutes. Be there.'):format(dn, where, mins)
                or ('Your allies the %s are rolling on the %s in %s in about %d minutes. They want you there. It is on your map.'):format(an, dn, where, mins), 'warning')
        else
            notify(s, 'Word on the street', line .. ' Nobody has a claim on you: help whichever side you want and they will remember it. It is on your map.', 'warning')
        end
    end
    tellPlayers()
    print(('[gmc_gangs] clash %d: %s on %s in %s (%s), starts in %ds'):format(clash.id, att, def, where, tostring(k), CL.warn))
    return true
end

local function endClash()
    local c = clash
    local an, dn = ownerName(c.att), ownerName(c.def)
    local helpAtt, helpDef = 0, 0
    for _, h in pairs(c.helpers) do helpAtt = helpAtt + h.att helpDef = helpDef + h.def end
    -- the wilder crew has the edge; every one you drop swings it
    local pAtt = 0.4 + 0.3 * (violence(c.att) - violence(c.def)) + 0.08 * helpAtt - 0.08 * helpDef
    pAtt = math.max(0.05, math.min(0.95, pAtt))
    local attWon = math.random() < pAtt
    if attWon then
        if c.onWin then
            pcall(c.onWin)
        else
            if c.k then claim(c.k, c.att, ('taken from the %s'):format(dn), true) end
            local line = ('The %s won the fight in %s. The block is theirs now.'):format(an, c.where)
            news(line) notifyAll(c.where, line, 'warning')
        end
    else
        local line = ('The %s held %s. The %s backed off.'):format(dn, c.where, an)
        news(line) notifyAll(c.where, line, 'inform')
    end
    -- the people who helped
    for s, h in pairs(c.helpers) do
        local x = xp(s)
        local n = math.max(h.att, h.def)
        if x and n > 0 then
            local side = h.att >= h.def and 'att' or 'def'
            local helped, hurt = side == 'att' and c.att or c.def, side == 'att' and c.def or c.att
            local won = (side == 'att') == attWon
            local gain = math.min(CL.favorMax, CL.favorPerKill * n + (won and CL.favorWin or 0))
            local mine = crewOf(s, x.identifier)
            for _, pair in ipairs({ { helped, gain }, { hurt, -gain } }) do
                local key, amt = pair[1], pair[2]
                if isGangKey(key) then
                    addRep(x.identifier, key:sub(6), amt)
                    if mine and not isGangKey(mine) then addLoyalty(key:sub(6), mine, math.ceil(amt / 2), ownerName(mine)) end
                else
                    pcall(function() exports.gmc_turf:AddStanding(x.identifier, key, amt) end)
                end
            end
            notify(s, ownerName(helped), ('%s You dropped %d of the %s. The %s will remember that - and so will the %s.'):format(
                won and 'You helped them win.' or 'They lost, but you showed up.', n, ownerName(hurt), ownerName(helped), ownerName(hurt)), won and 'success' or 'inform')
            print(('[gmc_gangs] clash %d: %s helped %s (%d down), favor %d'):format(c.id, x.identifier, helped, n, gain))
        end
    end
    print(('[gmc_gangs] clash %d over: %s (help att %d / def %d, chance %.2f)'):format(c.id, attWon and 'attackers won' or 'defenders held', helpAtt, helpDef, pAtt))
    c.phase = 'over'
    tellPlayers()
    clash = nil
    pushCells()
    save()
end

CreateThread(function()
    while true do
        Wait(2000)
        if clash then
            local now = os.time()
            if clash.phase == 'warn' and now >= clash.startsAt then
                clash.phase = 'live'
                notifyAll(clash.where, ("It's on: the %s and the %s are fighting in %s right now."):format(ownerName(clash.att), ownerName(clash.def), clash.where), 'error')
                tellPlayers()
            elseif clash.phase == 'live' and now >= clash.endsAt then
                endClash()
            end
        end
    end
end)

-- a player dropped one of the fighters: side = whose fighter it was
RegisterNetEvent('gmc_gangs:clashKill', function(id, side)
    local s = source
    if not clash or clash.id ~= id or clash.phase ~= 'live' or (side ~= 'att' and side ~= 'def') then return end
    local h = clash.helpers[s] or { att = 0, def = 0 }
    clash.helpers[s] = h
    local helping = side == 'att' and 'def' or 'att'
    if h[helping] < CL.maxSpawn then h[helping] = h[helping] + 1 end
end)

-- a player who logs in during a clash hears about it too
RegisterNetEvent('esx:playerLoaded', function(s) if clash then SetTimeout(5000, function() if clash then tellPlayers() end end) end end)

-- console: gmcclash [attacker key] [defender key] - start one now (testing)
RegisterCommand('gmcclash', function(src, a)
    if src ~= 0 then return end
    if clash then print('[gmc_gangs] a clash is already on: ' .. clash.id) return end
    local att, def = a[1], a[2]
    if not att or not def then
        local keys = {}
        for key in pairs(BASES) do if not isWiped(key) then keys[#keys + 1] = key end end
        att = keys[math.random(#keys)]
        repeat def = keys[math.random(#keys)] until def ~= att
    end
    local home, pick = homeCell(def), nil
    for k, owner in pairs(G.cells or {}) do if owner == def and k ~= home then pick = k break end end
    if not ClashFn(att, def, pick) then print('[gmc_gangs] could not start that clash') end
end, true)

-- (2026-12-06) gmc_prison: an inmate you put on to your set. nil = you don't claim one.
exports('InmateRecruit', function(src, chance)
    local x = xp(src)
    local m = x and G and G.members[x.identifier]
    if not m or gangGone(m.gang) then return nil end
    if math.random(100) > chance then return false end
    G.size[m.gang] = math.min(gangCap(m.gang) + 5, (G.size[m.gang] or 0) + 1)
    addRep(x.identifier, m.gang, 2)
    G.loyalTo = G.loyalTo or {} G.loyalTo[x.identifier] = (G.loyalTo[x.identifier] or 0) + 1
    save()
    return true, GANG[m.gang].name
end)


-- ===========================================================================
-- RANKS, BOSSES AND MUTINY (2026-12-06, user: "Players should be able to climb the ranks in
-- the gangs and become boss. And players can join the game and recruit members from inside
-- the game to take over the gang mutiny style").
--  * your rank in your set = your standing with them (Config.GangRanks)
--  * no boss (he's dead): a Lieutenant or better can step up and run them
--  * a Hitter or better can start a mutiny: turn soldiers in the hood one at a time, bring in
--    recruits of your own (street / Bolingbroke - they're loyal to you), and get other players
--    in the set to back you. Once half the gang is behind you, make your move: the boss has
--    to go (kill him - your people fight with you), and you take over with the gang intact.
--    If a player runs the set, a mutiny with enough behind it just takes it from them.
--  * the boss: his name is the gang's boss everywhere, a daily cut of dirty money, and an
--    absent boss (Bolingbroke) costs the set (gmc_prison)
-- ===========================================================================
local GR, MU = C.GangRanks, C.Mutiny
local function rankOf(identifier, gid)
    local r, idx = rep(identifier, gid), 1
    for i, k in ipairs(GR) do if r >= k.rep then idx = i end end
    return idx, GR[idx].title, r
end
local function supportOf(identifier, gid)
    local mu = G.mutiny and G.mutiny[identifier]
    if not mu or mu.gang ~= gid then return 0 end
    local n = mu.turned + (G.loyalTo and G.loyalTo[identifier] or 0)
    for _ in pairs(mu.backers or {}) do n = n + MU.playerBacker end
    return n
end
local function needFor(gid) return math.max(3, math.ceil((G.size[gid] or 0) / 2)) end
local function isBoss(identifier, gid) return G.pboss and G.pboss[gid] and G.pboss[gid].id == identifier end
local function crown(src, x, gid, how)
    local g = GANG[gid]
    G.pboss = G.pboss or {}
    local old = G.pboss[gid]
    if old and old.id ~= x.identifier then
        G.rep[old.id] = G.rep[old.id] or {} G.rep[old.id][gid] = math.min(rep(old.id, gid), 40)
        local o = ESX.GetPlayerFromIdentifier(old.id)
        if o then notify(o.source, g.name, ('Mutiny. %s took the %s from you. You\'re back on the corner.'):format(x.getName(), g.name), 'error') end
    end
    local name = x.getName()
    G.pboss[gid] = { id = x.identifier, name = name }
    G.bosses = G.bosses or {} G.bosses[gid] = name
    g.boss = name
    if G.leaderless then G.leaderless[gid] = nil end
    if G.mutiny then
        for id, mu in pairs(G.mutiny) do if mu.gang == gid then G.mutiny[id] = nil end end
    end
    G.rep[x.identifier] = G.rep[x.identifier] or {} G.rep[x.identifier][gid] = 100
    local line = how == 'mutiny' and ('Mutiny in %s: %s took over the %s.'):format(g.hood, name, g.name)
        or ('%s steps up to run the %s.'):format(name, g.name)
    news(line) notifyAll(g.name, line, 'warning')
    print(('[gmc_gangs] %s is now boss of %s (%s)'):format(name, gid, how))
    save()
    TriggerClientEvent('gmc_gangs:refresh', -1)
end

function BossView(identifier, gid)
    if not gid then return nil end
    local idx, title, r = rankOf(identifier, gid)
    local mu = G.mutiny and G.mutiny[identifier]
    local others = {}
    for id, m in pairs(G.mutiny or {}) do
        if id ~= identifier and m.gang == gid then
            local who = ESX.GetPlayerFromIdentifier(id)
            others[#others + 1] = { id = id, name = m.name or (who and who.getName()) or 'Somebody', backing = m.backers and m.backers[identifier] or false }
        end
    end
    return { rank = title, rankIdx = idx, rep = r, isBoss = isBoss(identifier, gid), playerBoss = G.pboss and G.pboss[gid] and G.pboss[gid].name or nil,
        canStepUp = leaderless(gid) and idx >= MU.stepUpRank, canMutiny = idx >= MU.minRank and not isBoss(identifier, gid),
        mutiny = mu and mu.gang == gid and { support = supportOf(identifier, gid), need = needFor(gid), go = mu.go } or nil,
        others = others, cut = G.bossCut and G.bossCut[identifier] or 0, nextRank = GR[idx + 1] and GR[idx + 1].title or nil, nextAt = GR[idx + 1] and GR[idx + 1].rep or nil }
end

function BossLeft(identifier, gid)
    if isBoss(identifier, gid) then
        G.pboss[gid] = nil
        local g = GANG[gid]
        G.leaderless = G.leaderless or {}
        G.leaderless[gid] = { since = absMin(now()), old = g.boss }
        g.boss = NOBODY
        news(('%s walked away from the %s. Nobody runs them now.'):format(GetPlayerName(ESX.GetPlayerFromIdentifier(identifier) and ESX.GetPlayerFromIdentifier(identifier).source or 0) or 'The boss', g.name))
    end
    if G.mutiny then G.mutiny[identifier] = nil end
end

function BossDaily()
    for gid, b in pairs(G.pboss or {}) do
        if not gangGone(gid) then
            local cut = (G.size[gid] or 0) * MU.bossCutPerMember
            G.bossCut = G.bossCut or {}
            G.bossCut[b.id] = (G.bossCut[b.id] or 0) + cut
            local who = ESX.GetPlayerFromIdentifier(b.id)
            if who then notify(who.source, GANG[gid].name, ('The set kicked up $%d today. Collect it on your phone (Clubs > Street gangs).'):format(cut), 'success') end
        end
    end
end

-- a mutiny that's ready: the boss goes down -> the killer takes over, nobody scatters
function MutinyBossDown(src, x, gid)
    local mu = G.mutiny and G.mutiny[x.identifier]
    if not mu or mu.gang ~= gid or not mu.go then return false end
    crown(src, x, gid, 'mutiny')
    return true
end

local lastTurn = {}
lib.callback.register('gmc_gangs:boss', function(src, action, arg)
    local x = xp(src)
    if not x then return false, 'Huh?' end
    local m = G.members[x.identifier]
    if not m or gangGone(m.gang) then return false, 'You\'re not in a gang.' end
    local gid, g = m.gang, GANG[m.gang]
    local idx = rankOf(x.identifier, gid)
    G.mutiny = G.mutiny or {}
    if action == 'stepup' then
        if not leaderless(gid) then return false, ('The %s have a boss.'):format(g.name) end
        if idx < MU.stepUpRank then return false, ('You need to be a %s to step up.'):format(GR[MU.stepUpRank].title) end
        crown(src, x, gid, 'stepup')
        return true, ('You run the %s now. %s is yours.'):format(g.name, g.hood)
    elseif action == 'collect' then
        local cut = G.bossCut and G.bossCut[x.identifier] or 0
        if cut <= 0 then return false, 'Nothing to collect yet.' end
        if #(GetEntityCoords(GetPlayerPed(src)) - g.center) > g.radius + 30.0 then return false, ('Your money\'s in %s. Go get it.'):format(g.hood) end
        G.bossCut[x.identifier] = 0
        exports.ox_inventory:AddItem(src, 'black_money', cut)
        save()
        return true, ('The set hands you $%d in dirty money.'):format(cut)
    elseif action == 'start' then
        if isBoss(x.identifier, gid) then return false, 'You already run them.' end
        if idx < MU.minRank then return false, ('Nobody follows a %s. Get to %s first.'):format(GR[idx].title, GR[MU.minRank].title) end
        G.mutiny[x.identifier] = G.mutiny[x.identifier] or { gang = gid, turned = 0, backers = {}, name = x.getName() }
        save()
        return true, ('Quietly now. Turn soldiers in %s, bring in recruits of your own, and get other players in the set to back you. You need %d behind you.'):format(g.hood, needFor(gid))
    elseif action == 'turn' then
        local mu = G.mutiny[x.identifier]
        if not mu or mu.gang ~= gid then return false, 'You haven\'t started anything.' end
        if #(GetEntityCoords(GetPlayerPed(src)) - g.center) > g.radius + 30.0 then return false, ('Do it in person, in %s.'):format(g.hood) end
        if lastTurn[src] and os.time() - lastTurn[src] < MU.turnEvery then return false, 'Don\'t rush it. People talk.' end
        lastTurn[src] = os.time()
        if math.random() < MU.exposeChance then
            G.mutiny[x.identifier] = nil
            addRep(x.identifier, gid, -20)
            save()
            return false, ('Somebody ran his mouth. %s knows what you\'re up to - your people back off, and your standing drops.'):format(g.boss)
        end
        if math.random() < MU.turnChance + rep(x.identifier, gid) / 200 then
            mu.turned = math.min((G.size[gid] or 0), mu.turned + 1)
            save()
            return true, ('One more is with you. %d of %d behind you.'):format(supportOf(x.identifier, gid), needFor(gid))
        end
        return true, '"I don\'t know, man. Let me think about it." Not this one.'
    elseif action == 'back' then
        local mu = G.mutiny[arg]
        if not mu or mu.gang ~= gid or arg == x.identifier then return false, 'That\'s off.' end
        mu.backers = mu.backers or {}
        mu.backers[x.identifier] = true
        save()
        local lead = ESX.GetPlayerFromIdentifier(arg)
        if lead then notify(lead.source, g.name, ('%s is with you.'):format(x.getName()), 'success') end
        return true, ('You\'re with %s.'):format(mu.name or 'them')
    elseif action == 'move' then
        local mu = G.mutiny[x.identifier]
        if not mu or mu.gang ~= gid then return false, 'You haven\'t started anything.' end
        local have, need = supportOf(x.identifier, gid), needFor(gid)
        if have < need then return false, ('Only %d of %d are behind you. Not yet.'):format(have, need) end
        if G.pboss and G.pboss[gid] then crown(src, x, gid, 'mutiny') return true, ('It\'s done. The %s are yours.'):format(g.name) end
        if leaderless(gid) then crown(src, x, gid, 'mutiny') return true, ('Nobody was running them. Now you do.'):format() end
        mu.go = true
        save()
        TriggerClientEvent('gmc_gangs:mutinyGo', src, gid, mu.turned + (G.loyalTo and G.loyalTo[x.identifier] or 0))
        return true, ('Your people are ready. Go to %s and put %s down - they\'ll fight with you.'):format(g.hood, g.boss), 'go'
    elseif action == 'off' then
        G.mutiny[x.identifier] = nil
        save()
        return true, 'You let it go. For now.'
    end
    return false, 'Huh?'
end)

-- for gmc_prison: the set you run, if any
exports('BossOf', function(identifier)
    for gid, b in pairs(G and G.pboss or {}) do if b.id == identifier then return { gid = gid, name = GANG[gid].name, members = G.size[gid] or 0 } end end
end)
exports('LoseSoldiers', function(gid, n)
    if not G or not G.size[gid] then return 0 end
    local before = G.size[gid]
    G.size[gid] = math.max(3, before - n)
    save()
    return before - G.size[gid]
end)
