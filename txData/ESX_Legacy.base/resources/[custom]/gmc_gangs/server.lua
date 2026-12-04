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
exports('IsWiped', isWiped)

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
local function wipe(key)
    local enemies = {}
    for identifier, list in pairs(G.marked) do
        if list[key] then enemies[#enemies + 1] = identifier list[key] = nil end
    end
    G.dead[key] = { stage = 'rebuilding', leader = FD.leaders[math.random(#FD.leaders)], leaderAlive = true, recruits = 0,
        enemies = enemies, at = keyPlace(key), lastGrow = absMin(now()) }
    setMembers(key, 0, true)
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
        if not gangGone(g.id) then
            local k = 0
            for _ = 1, math.random(C.Jail.gangGrowth[1], C.Jail.gangGrowth[2]) do if willJoin('gang:' .. g.id) then k = k + 1 end end
            G.size[g.id] = math.min(C.Jail.gangMax, (G.size[g.id] or 0) + k)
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
        G.size[m.gang] = math.min(C.Jail.gangMax + 10, (G.size[m.gang] or 0) + 1)
        addRep(x.identifier, m.gang, 3)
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
                if host and math.random() < C.Sneak.chance then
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
        local left = math.max(0, membersOf(key) - 1)
        setMembers(key, left, false)
        if left == 0 then wipe(key) end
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
            id = g.id, mine = mine, stance = stance, member = myGang == g.id, rep = rep(id, g.id), wiped = gangGone(g.id), size = G.size[g.id],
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
    return { clubOwn = club and isOwn(club.key) or false, club = club and club.name or false, gangs = gangs, requests = reqs, news = G.news, myGang = myGang or false,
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
