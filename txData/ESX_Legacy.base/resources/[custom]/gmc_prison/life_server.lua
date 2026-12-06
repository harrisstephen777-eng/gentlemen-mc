-- gmc_prison: PRISON LIFE, server side (2026-12-06).
--  * contraband you hold inside (cigarettes, weed, meth, coke) - table gmc_prison_goods
--  * commissary: cigarettes from your bank
--  * smuggling: a paid guard carries a package in - from your stash outside (gmc_turf), or bought
--  * selling to inmates: their people outside pay into your bank; some refuse, a few snitch
--  * recruiting: inmates join your club (gmc_myclub) or your set (gmc_gangs)
--  * the boss is away: club presidents locked up too long pay for protection and lose members
local ESX = exports['es_extended']:getSharedObject()
local L = Config.Life
local function xp(src) return ESX.GetPlayerFromId(src) end
local function jailed(src)
    local ok, yes = pcall(function() return exports.gmc_law:IsJailed(src) end)
    return ok and yes
end
local function tell(src, title, text, kind, ms)
    TriggerClientEvent('gmc_basics:notify', src, { title = title, description = text, type = kind or 'inform', duration = ms or 9000 })
end
local function news(text) pcall(function() exports.gmc_gangs:AddNews(text) end) end
local function addTime(src, s) pcall(function() exports.gmc_law:AddJailTime(src, s) end) end
local function srcOf(identifier)
    for _, id in ipairs(GetPlayers()) do
        local x = xp(tonumber(id))
        if x and x.identifier == identifier then return tonumber(id) end
    end
end
local function rankIndex(identifier)
    local wins = MySQL.scalar.await('SELECT wins FROM gmc_prison_rep WHERE identifier = ?', { identifier }) or 0
    local idx, title = 1, Config.Ranks[1].title
    for i, k in ipairs(Config.Ranks) do if wins >= k.wins then idx, title = i, k.title end end
    return idx, title
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_prison_goods (
        identifier VARCHAR(80) NOT NULL, item VARCHAR(20) NOT NULL, count INT NOT NULL DEFAULT 0,
        PRIMARY KEY (identifier, item))]])
end)

local function goods(identifier)
    local t = { cigs = 0, weed = 0, meth = 0, coke = 0 }
    for _, r in ipairs(MySQL.query.await('SELECT item, count FROM gmc_prison_goods WHERE identifier = ?', { identifier }) or {}) do t[r.item] = r.count end
    return t
end
local function addGoods(identifier, item, n)
    MySQL.update.await([[INSERT INTO gmc_prison_goods (identifier, item, count) VALUES (?, ?, GREATEST(0, ?))
        ON DUPLICATE KEY UPDATE count = GREATEST(0, count + ?)]], { identifier, item, n, n })
end

lib.callback.register('gmc_prison:goods', function(src)
    local x = xp(src)
    if not x then return nil end
    return { goods = goods(x.identifier), bank = x.getAccount('bank').money }
end)

lib.callback.register('gmc_prison:commissary', function(src, packs)
    local x = xp(src)
    packs = math.floor(tonumber(packs) or 0)
    if not x or not jailed(src) or packs < 1 or packs > 10 then return false, 'Not now.' end
    local cost = packs * L.cigPrice
    if x.getAccount('bank').money < cost then return false, ('That\'s $%d. Your books don\'t have it.'):format(cost) end
    x.removeAccountMoney('bank', cost, 'Prison commissary')
    addGoods(x.identifier, 'cigs', packs)
    return true, ('%d pack%s of cigarettes, $%d off your books.'):format(packs, packs == 1 and '' or 's', cost)
end)

-- smuggling: one package on its way at a time
local pending = {} -- identifier -> true
lib.callback.register('gmc_prison:smuggle', function(src, item, qty)
    local x = xp(src)
    qty = math.floor(tonumber(qty) or 0)
    if not x or not jailed(src) or not L.buy[item] or qty < 1 or qty > L.smuggleMax then return false, 'Not now.' end
    if pending[x.identifier] then return false, 'You already have a package coming. Be patient.' end
    local have = MySQL.scalar.await('SELECT count FROM gmc_turf_stock WHERE identifier = ? AND item = ?', { x.identifier, item }) or 0
    local fromStash = math.min(have, qty)
    local cost = L.bribe + (qty - fromStash) * L.buy[item]
    if x.getAccount('bank').money < cost then return false, ('The guard wants $%d all in. Your account doesn\'t have it.'):format(cost) end
    x.removeAccountMoney('bank', cost, 'Paid a guard')
    if fromStash > 0 then pcall(function() exports.gmc_turf:AddStock(x.identifier, item, -fromStash) end) end
    pending[x.identifier] = true
    local identifier, label = x.identifier, L.labels[item]
    local eta = math.random(L.smuggleEta[1], L.smuggleEta[2])
    SetTimeout(eta * 1000, function()
        pending[identifier] = nil
        local s = srcOf(identifier)
        if math.random(100) <= L.caughtChance then
            if s then
                tell(s, 'Bolingbroke Penitentiary', ('The package got caught at the gate. The %s is gone, and you get %d more minutes for it.'):format(label:lower(), L.caughtSeconds // 60), 'error', 12000)
                if jailed(s) then addTime(s, L.caughtSeconds) end
            end
            print(('[gmc_prison] smuggle caught: %s %dx %s'):format(identifier, qty, item))
            return
        end
        addGoods(identifier, item, qty)
        if s then tell(s, 'Package', ('Your guard came through: %d %s of %s, under the mattress.'):format(qty, qty == 1 and L.units[item] or L.units[item] .. 's', label:lower()), 'success', 10000) end
        print(('[gmc_prison] smuggle delivered: %s %dx %s'):format(identifier, qty, item))
    end)
    print(('[gmc_prison] smuggle: %s %dx %s (%d from stash, $%d), eta %ds'):format(x.identifier, qty, item, fromStash, cost, eta))
    return true, ('Paid $%d. %s. It\'ll reach you in a few minutes - if it gets past the gate.'):format(cost,
        fromStash > 0 and ('%d come out of your stash outside'):format(fromStash) or 'Your people are buying it'), eta
end)

local lastSale, lastRecruit = {}, {}
lib.callback.register('gmc_prison:sell', function(src, item)
    local x = xp(src)
    if not x or not jailed(src) or not L.sell[item] then return 'no' end
    local now = os.time()
    if lastSale[src] and now - lastSale[src] < L.sellEvery then return 'slow' end
    lastSale[src] = now
    local g = goods(x.identifier)
    if (g[item] or 0) < 1 then return 'none' end
    if math.random(100) <= L.refuse then return 'refused' end
    if math.random(100) <= L.snitch then
        MySQL.update.await('DELETE FROM gmc_prison_goods WHERE identifier = ?', { x.identifier })
        addTime(src, L.snitchSeconds)
        print(('[gmc_prison] %s got snitched on: shakedown'):format(x.identifier))
        return 'snitched', L.snitchSeconds
    end
    addGoods(x.identifier, item, -1)
    local price = math.random(L.sell[item][1], L.sell[item][2])
    x.addAccountMoney('bank', price, 'Inside business')
    return 'sold', price
end)

lib.callback.register('gmc_prison:smoke', function(src)
    local x = xp(src)
    if not x or goods(x.identifier).cigs < 1 then return false end
    addGoods(x.identifier, 'cigs', -1)
    return true
end)

lib.callback.register('gmc_prison:recruit', function(src)
    local x = xp(src)
    if not x or not jailed(src) then return 'no' end
    local now = os.time()
    if lastRecruit[src] and now - lastRecruit[src] < L.recruitEvery then return 'slow' end
    lastRecruit[src] = now
    local idx, title = rankIndex(x.identifier)
    local chance = L.recruitBase + (idx - 1) * L.recruitPerRank
    local ok, a, b = pcall(function() return exports.gmc_myclub:RecruitInmate(src, chance) end)
    if ok and a ~= nil then
        if a then
            news(('Word from Bolingbroke: %s is still signing people up from inside.'):format(b or 'a club'))
            return 'club', a, b, title
        end
        return 'no_thanks', nil, nil, title
    end
    ok, a, b = pcall(function() return exports.gmc_gangs:InmateRecruit(src, chance) end)
    if ok and a ~= nil then return a and 'gang' or 'no_thanks', a and b or nil, nil, title end
    return 'nothing', nil, nil, title
end)

-- ---------------------------------------------------------------- the boss is away
-- Running a club from a cell costs. After graceSec inside, every everySec: the club pays for
-- protection on its corners (bank). Can't pay, and members walk. The longer you're gone, the
-- more of them start looking elsewhere anyway.
local heldSince, lastBill = {}, {}
local function leaderOf(identifier)
    local ok, c = pcall(function() return exports.gmc_myclub:GetClub(identifier) end)
    if ok and c then return { name = c.name, members = #(c.members or {}), own = true } end
    local okG, gb = pcall(function() return exports.gmc_gangs:BossOf(identifier) end)
    if okG and gb then return { name = gb.name, members = gb.members, gang = gb.gid } end
    local r = MySQL.single.await('SELECT club_id, rank_level FROM gmc_members WHERE identifier = ?', { identifier })
    if r and r.rank_level >= 5 then return { name = r.club_id, members = 20, own = false, vp = r.rank_level == 5 } end
end
CreateThread(function()
    while true do
        Wait(60000)
        local now = os.time()
        for _, id in ipairs(GetPlayers()) do
            local src = tonumber(id)
            local x = xp(src)
            if x then
                if not jailed(src) then
                    heldSince[x.identifier] = nil
                else
                    heldSince[x.identifier] = heldSince[x.identifier] or now
                    local away = now - heldSince[x.identifier]
                    if away > L.Boss.graceSec and now - (lastBill[x.identifier] or 0) > L.Boss.everySec then
                        local lead = leaderOf(x.identifier)
                        if lead then
                            lastBill[x.identifier] = now
                            local cost = L.Boss.base + lead.members * L.Boss.perMember
                            local paid = x.getAccount('bank').money >= cost
                            if paid then x.removeAccountMoney('bank', cost, 'Protection while you\'re inside') end
                            local walk = 0
                            local worry = math.min(L.Boss.walkMax, (away - L.Boss.graceSec) / 3600 * L.Boss.walkMax)
                            if lead.own then
                                if not paid then walk = math.random(1, 2)
                                elseif math.random() < worry then walk = 1 end
                                if walk > 0 then walk = exports.gmc_myclub:LoseMembers(x.identifier, walk) or 0 end
                            end
                            if lead.gang then
                                if not paid then walk = math.random(2, 3) elseif math.random() < worry then walk = 1 end
                                if walk > 0 then walk = exports.gmc_gangs:LoseSoldiers(lead.gang, walk) or 0 end
                            end
                            local msg = paid and ('With you inside, the club paid $%d for protection on its corners this week. The money\'s drying up.'):format(cost)
                                or ('With you inside, nobody could pay the $%d for protection. The corners are getting hit.'):format(cost)
                            if walk > 0 then msg = msg .. (' %d member%s walked - they say nobody\'s running things.'):format(walk, walk == 1 and '' or 's') end
                            tell(src, 'From the street', msg, 'error', 14000)
                            if walk > 0 then news(('With its president in Bolingbroke, %s is coming apart: %d gone this week.'):format(lead.name, walk)) end
                            print(('[gmc_prison] boss away: %s (%s) %ds inside, bill $%d paid %s, %d walked'):format(x.identifier, lead.name, away, cost, tostring(paid), walk))
                        end
                    end
                end
            end
        end
    end
end)


-- ------------------------------------------------------------------ BREAKOUT BRIBE (2026-12-06)
local B = L.breakout
local deals = {} -- identifier -> 'coming' while the tools are on their way
lib.callback.register('gmc_prison:bribeGuard', function(src, which)
    local x = xp(src)
    local o = B.offers[tonumber(which) or 0]
    if not x or not jailed(src) or not o then return false, 'Not now.' end
    local g = goods(x.identifier)
    if (g.kit or 0) > 0 then return false, 'You already have the tools. Wait for lights-out.' end
    if deals[x.identifier] then return false, 'Your guard already took the money. He\'ll bring it on his shift.' end
    if x.getAccount('bank').money < o.cash then return false, ('$%d? Your people outside don\'t have that in your account.'):format(o.cash) end
    if math.random(100) > o.chance then
        if math.random(100) <= B.reportChance then
            addTime(src, B.reportSeconds)
            print(('[gmc_prison] bribe refused and reported: %s ($%d)'):format(x.identifier, o.cash))
            return false, ('He looks at you a long time. "You just bought yourself a write-up." %d more minutes.'):format(B.reportSeconds // 60), 'reported'
        end
        print(('[gmc_prison] bribe refused: %s ($%d)'):format(x.identifier, o.cash))
        return false, '"I didn\'t hear that. Walk away." He won\'t do it - not for that money.', 'refused'
    end
    x.removeAccountMoney('bank', o.cash, 'Paid off a guard')
    deals[x.identifier] = true
    local identifier = x.identifier
    local setup = math.random(100) <= B.setupChance
    local eta = math.random(B.eta[1], B.eta[2])
    SetTimeout(eta * 1000, function()
        deals[identifier] = nil
        local s = srcOf(identifier)
        if setup then
            if s then
                tell(s, 'Shakedown', ('Guards toss your cell and find bolt cutters under the mattress. Your guard set you up. %d more minutes.'):format(B.setupSeconds // 60), 'error', 12000)
                if jailed(s) then addTime(s, B.setupSeconds) end
            end
            print(('[gmc_prison] bribe was a setup: %s'):format(identifier))
            return
        end
        addGoods(identifier, 'kit', 1)
        if s then tell(s, 'Your guard', 'On his rounds he slides a bag under your bunk: bolt cutters and street clothes. Wait for lights-out.', 'success', 12000) end
        print(('[gmc_prison] breakout tools delivered: %s'):format(identifier))
    end)
    print(('[gmc_prison] bribe taken: %s $%d, eta %ds, setup %s'):format(identifier, o.cash, eta, tostring(setup)))
    return true, ('He pockets the $%d without looking at you. "Tonight or tomorrow. Don\'t make me regret it."'):format(o.cash)
end)
lib.callback.register('gmc_prison:useKit', function(src)
    local x = xp(src)
    if not x or not jailed(src) then return false end
    if (goods(x.identifier).kit or 0) < 1 then return false end
    addGoods(x.identifier, 'kit', -1)
    print(('[gmc_prison] %s is cutting out of the cell'):format(x.identifier))
    return true
end)
