local ESX = exports['es_extended']:getSharedObject()
local C = Config
local L, R = C.Loyalty, C.Requests

-- saved in gmc_settings 'gangs':
--   loyalty[gangId][clubKey] = -100..100   (clubKey: a club id, or own:<identifier> for a club you founded)
--   requests[identifier] = { { id, gang, item, qty, deadline (abs minutes), club } }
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
    TriggerClientEvent('gmc_basics:notify', src, { title = title, description = text, type = kind or 'inform', duration = 12000 })
end
local function save()
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'gangs', json.encode(G) })
end
local function clubOf(src) local ok, c = pcall(function() return exports.gmc_turf:ClubOf(src) end) return ok and c or nil end
local function clubNames() local ok, n = pcall(function() return exports.gmc_turf:ClubNames() end) return ok and n or {} end
local function product(item) local ok, p = pcall(function() return exports.gmc_turf:ProductInfo(item) end) return ok and p or nil end

local function loyalty(gangId, clubKey) return (G.loyalty[gangId] or {})[clubKey] or 0 end
local function stanceOf(n) return n >= L.ally and 'ally' or (n <= L.enemy and 'enemy' or 'neutral') end
local function news(text)
    table.insert(G.news, 1, text)
    while #G.news > 12 do table.remove(G.news) end
end

local function addLoyalty(gangId, clubKey, n, clubName)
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
        G = { loyalty = {}, requests = {}, news = {}, lastDay = now().abs }
        for _, g in ipairs(C.Gangs) do
            G.loyalty[g.id] = {}
            for _, c in ipairs(NPC_CLUBS) do G.loyalty[g.id][c] = math.random(-20, 35) end
            G.loyalty[g.id][NPC_CLUBS[math.random(#NPC_CLUBS)]] = math.random(60, 80)
            G.loyalty[g.id][NPC_CLUBS[math.random(#NPC_CLUBS)]] = math.random(-60, -35)
        end
        save()
    end
    G.news, G.requests = G.news or {}, G.requests or {}
    print(('[gmc_gangs] ready: %d gangs'):format(#C.Gangs))
end)

-- ------------------------------------------------------------------ requests
local function newRequest(identifier, gangId, club)
    local g = GANG[gangId]
    local item = math.random() < 0.65 and g.likes[math.random(#g.likes)] or ITEMS[math.random(#ITEMS)]
    local gun = item == 'pistol' or item == 'smg'
    local qty = gun and math.random(R.gunQty[1], R.gunQty[2]) or math.random(R.drugQty[1], R.drugQty[2])
    local list = G.requests[identifier] or {}
    local req = { id = math.random(100000, 999999), gang = gangId, item = item, qty = qty, deadline = absMin(now()) + R.deadlineHours * 60, club = club.key, clubName = club.name }
    list[#list + 1] = req
    G.requests[identifier] = list
    return req
end

local function payFor(req)
    local p = product(req.item)
    if not p then return 0 end
    local bonus = 1 + math.max(0, loyalty(req.gang, req.club)) * R.loyaltyBonus
    return math.floor(p.mc * R.premium * bonus) * req.qty
end

local function viewFor(src)
    local x = xp(src)
    if not x then return false end
    local club = clubOf(src)
    local names = clubNames()
    local t = now()
    local gangs = {}
    for _, g in ipairs(C.Gangs) do
        local mine = club and loyalty(g.id, club.key) or 0
        -- the club they're closest to, and their worst enemy
        local best, bestN, worst, worstN = nil, -999, nil, 999
        for key, n in pairs(G.loyalty[g.id] or {}) do
            if n > bestN then best, bestN = key, n end
            if n < worstN then worst, worstN = key, n end
        end
        gangs[#gangs + 1] = {
            id = g.id, mine = mine, stance = club and stanceOf(mine) or 'neutral',
            closest = best and bestN >= L.ally and (names[best] or 'a club') or nil,
            enemyOf = worst and worstN <= L.enemy and (names[worst] or 'a club') or nil,
        }
    end
    local reqs = {}
    for _, r in ipairs(G.requests[x.identifier] or {}) do
        local p = product(r.item)
        reqs[#reqs + 1] = { id = r.id, gang = r.gang, item = r.item, label = p and p.label or r.item, unit = p and p.unit or 'unit',
            qty = r.qty, hoursLeft = math.max(0, math.floor((r.deadline - absMin(t)) / 60)), pay = payFor(r),
            have = exports.gmc_turf:StashCount(x.identifier, r.item) }
    end
    return { club = club and club.name or false, gangs = gangs, requests = reqs, news = G.news }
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
    if #(GetEntityCoords(GetPlayerPed(src)) - g.center) > g.radius then return false, ('Bring it to %s, in %s.'):format(g.boss, g.hood) end
    if not exports.gmc_turf:TakeStash(x.identifier, req.item, req.qty) then
        return false, ('You need %d in your stash. Buy product at the compound.'):format(req.qty)
    end
    local pay = payFor(req)
    table.remove(list, idx)
    exports.ox_inventory:AddItem(src, 'black_money', pay)
    local changed = addLoyalty(req.gang, req.club, L.delivered, req.clubName)
    save()
    print(('[gmc_gangs] %s delivered %d %s to %s ($%d)'):format(GetPlayerName(src), req.qty, req.item, g.name, pay))
    local msg = ('%s counts it and nods. $%d dirty money. The %s won\'t forget who came through.'):format(g.boss, pay, g.name)
    if changed == 'ally' then msg = msg .. (' The %s ride with %s now.'):format(g.name, req.clubName) end
    return true, msg
end)

-- you shot one of theirs in their hood
RegisterNetEvent('gmc_gangs:killed', function(gangId)
    local src = source
    local club = clubOf(src)
    if not GANG[gangId] or not club then return end
    local changed = addLoyalty(gangId, club.key, L.killed, club.name)
    save()
    if changed == 'enemy' then
        notify(src, GANG[gangId].name, ('You\'ve spilled too much %s blood. They\'re at war with %s now - stay out of %s.'):format(GANG[gangId].name, club.name, GANG[gangId].hood), 'error')
        TriggerClientEvent('gmc_gangs:refresh', src)
    end
end)

-- ------------------------------------------------------------------ the streets, one game day at a time
local function dailyTick()
    local names = clubNames()
    -- the other clubs do business with the gangs too
    for _, g in ipairs(C.Gangs) do
        if math.random() < R.npcChancePerDay then
            local club = NPC_CLUBS[math.random(#NPC_CLUBS)]
            if stanceOf(loyalty(g.id, club)) ~= 'enemy' then
                local ok = math.random() < 0.72
                addLoyalty(g.id, club, ok and L.npcWin or L.npcFail, names[club])
            end
        end
    end
    -- and they ask your club for product
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local x = xp(src)
        local club = x and clubOf(src)
        if club then
            for _, g in ipairs(C.Gangs) do
                local open = #(G.requests[x.identifier] or {})
                if open < R.maxOpen and stanceOf(loyalty(g.id, club.key)) ~= 'enemy' and math.random() < R.chancePerDay then
                    local req = newRequest(x.identifier, g.id, club)
                    local p = product(req.item)
                    notify(src, g.name, ('%s from the %s wants %d %s%s of %s from %s within %d hours. Pays $%d. Phone > Gangs.')
                        :format(g.boss, g.name, req.qty, p.unit, req.qty == 1 and '' or 's', p.label, club.name, R.deadlineHours, payFor(req)), 'inform')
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
            -- orders that ran out of time
            local m = absMin(t)
            for identifier, list in pairs(G.requests) do
                for i = #list, 1, -1 do
                    local r = list[i]
                    if m > r.deadline then
                        table.remove(list, i)
                        addLoyalty(r.gang, r.club, L.late, r.clubName)
                        changed = true
                        local who = ESX.GetPlayerFromIdentifier(identifier)
                        if who then notify(who.source, GANG[r.gang].name, ('You never brought the %s what they asked for. They remember.'):format(GANG[r.gang].name), 'error') end
                    end
                end
            end
            if changed then save() end
        end
    end
end)

-- server console (testing): gmcgangs day | request <gang> | reset
RegisterCommand('gmcgangs', function(src, args)
    if src ~= 0 then return end
    if args[1] == 'day' then dailyTick() save()
    elseif args[1] == 'request' and GANG[args[2] or ''] then
        for _, id in ipairs(GetPlayers()) do
            local s = tonumber(id)
            local x, club = xp(s), clubOf(s)
            if x and club then local r = newRequest(x.identifier, args[2], club) notify(s, GANG[args[2]].name, ('Test order: %d %s.'):format(r.qty, r.item)) end
        end
        save()
    elseif args[1] == 'reset' then MySQL.update.await("DELETE FROM gmc_settings WHERE setting_key = 'gangs'") print('[gmc_gangs] reset - restart the resource') return end
    print('[gmc_gangs] ' .. json.encode(G.loyalty))
end, true)
