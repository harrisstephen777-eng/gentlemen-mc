local ESX = exports['es_extended']:getSharedObject()
local C = Config
local CW = C.World

-- Who holds the compound (saved in gmc_settings 'turf'):
--   { kind = 'npc', club, name, members, stock }  or
--   { kind = 'player', owner = identifier, clubKey, name, guards, pot, lastDay, nextRaid, warned, stock }
local turf = nil
-- The rest of the city (saved in 'turf_world'):
--   clubs[id] = { members, stance = 'neutral' | 'ally' | 'patched' | 'enemy' (toward the dominant club), lastSit }
--   own[identifier] = { stance, lastSit } for clubs players founded
--   lastDay, sit = pending sit-down for a player { [identifier] = { clubId|own, name, offer, expires } }
local W = nil
local war = nil          -- { src, kind = 'takeover' | 'raid' | 'clubhouse', started, clubId }
local lastWarEnd = 0
local dealt = {}         -- identifier:club:partyDay:item -> true (one deal per party per product)
local invites = {}       -- identifier -> { clubId, name, leader, grim }

local PRODUCT, CLUB = {}, {}
for _, p in ipairs(C.Product) do PRODUCT[p.id] = p end
for _, c in ipairs(C.Clubs) do CLUB[c.id] = c end
local HOME = { id = C.Home.id, name = C.Home.name, leader = C.Home.leader, coords = C.Compound.center }
local function clubInfo(id) return CLUB[id] or (id == HOME.id and HOME) or nil end

local function now() return exports.gmc_time:GetTime() end
local function absMin(t) return t.abs * 1440 + t.hour * 60 + t.minute end
local function pos(src) return GetEntityCoords(GetPlayerPed(src)) end
local function notifyAll(title, text, kind)
    TriggerClientEvent('gmc_basics:notify', -1, { title = title, description = text, type = kind or 'inform', duration = 12000 })
end
local function notify(src, title, text, kind)
    TriggerClientEvent('gmc_basics:notify', src, { title = title, description = text, type = kind or 'inform', duration = 12000 })
end
local function xp(src) return ESX.GetPlayerFromId(src) end
local function srcOf(identifier) local x = ESX.GetPlayerFromIdentifier(identifier) return x and x.source end
local function rnd(r) return math.random(r[1], r[2]) end

local function freshStock() local s = {} for k, v in pairs(C.StartStock) do s[k] = v end return s end
local function npcTurf()
    return { kind = 'npc', club = C.Home.id, name = C.Home.name, members = CW.homeMembers, stock = freshStock() }
end

local function save()
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'turf', json.encode(turf) })
end
local function saveWorld()
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'turf_world', json.encode(W) })
end

local function newWorld(day)
    local w = { clubs = {}, own = {}, sit = {}, lastDay = day }
    for _, c in ipairs(C.Clubs) do w.clubs[c.id] = { members = rnd(CW.startMembers), stance = 'neutral', lastSit = day } end
    return w
end

local function scheduleRaid()
    local t = now()
    local h = math.random(C.Raids.everyGameHours[1], C.Raids.everyGameHours[2])
    turf.nextRaid = absMin(t) + h * 60
    turf.warned = false
end

local function defenders() return turf.kind == 'npc' and (turf.members or CW.homeMembers) or (turf.guards or 0) end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_turf_stock (
        identifier VARCHAR(60) NOT NULL, item VARCHAR(20) NOT NULL, count INT NOT NULL DEFAULT 0,
        PRIMARY KEY (identifier, item))]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_turf_standing (
        identifier VARCHAR(60) NOT NULL, club_id VARCHAR(30) NOT NULL,
        standing INT NOT NULL DEFAULT 0, allied TINYINT NOT NULL DEFAULT 0,
        PRIMARY KEY (identifier, club_id))]])
    MySQL.query.await('ALTER TABLE gmc_turf_standing ADD COLUMN IF NOT EXISTS last_day INT NOT NULL DEFAULT 0')
    -- the Gentlemen MC is gone: that clubhouse belongs to the Steel Pilgrims now
    MySQL.query.await("UPDATE IGNORE gmc_turf_standing SET club_id = 'steel_pilgrims', standing = 0, allied = 0 WHERE club_id = 'gentlemen'")
    MySQL.query.await("DELETE FROM gmc_turf_standing WHERE club_id = 'gentlemen'")
    pcall(function() MySQL.query.await("UPDATE IGNORE gmc_party_log SET club_id = 'steel_pilgrims' WHERE club_id = 'gentlemen'") end)
    pcall(function() MySQL.query.await("UPDATE IGNORE gmc_story SET mission = 'a1_club_steel_pilgrims' WHERE mission = 'a1_club_gentlemen'") end)

    local saved = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'turf' })
    turf = saved and json.decode(saved) or npcTurf()
    if turf.clubKey == 'gentlemen' then turf = npcTurf() end
    if turf.kind == 'npc' and not (W and W.wiped and W.wiped[HOME.id]) then turf.members = math.max(turf.members or 0, CW.homeMembers) end
    turf.stock = turf.stock or freshStock()
    save()
    local savedW = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'turf_world' })
    W = savedW and json.decode(savedW) or newWorld(now().abs)
    W.own, W.sit, W.wiped = W.own or {}, W.sit or {}, W.wiped or {}
    for _, c in ipairs(C.Clubs) do
        W.clubs[c.id] = W.clubs[c.id] or { members = rnd(CW.startMembers), stance = 'neutral', lastSit = W.lastDay }
    end
    W.clubs.gentlemen = nil
    saveWorld()
    print(('[gmc_turf] %s holds the compound with %d members'):format(turf.name, defenders()))
end)

-- ------------------------------------------------------------------ players and their clubs
-- your club: one you founded (Patch Maker), or the club that took you in (gmc_club)
local function clubOf(src)
    local xPlayer = xp(src)
    if not xPlayer then return nil end
    local id = xPlayer.identifier
    local ok, c = pcall(function() return exports.gmc_myclub:GetClub(id) end)
    if ok and c and c.name then return { key = 'own:' .. id, name = c.name, own = true, members = #(c.members or {}), rank = 6, officer = true } end
    local ok2, m = pcall(function() return exports.gmc_club:GetMember(id) end)
    if ok2 and m then return { key = m.clubId, name = m.clubName, rank = m.rank, officer = m.officer, rankLabel = m.rankLabel } end
    return nil
end

local function dominantKey() return turf.kind == 'npc' and turf.club or turf.clubKey end
local function isMine(club) return turf and turf.kind == 'player' and club and club.key == turf.clubKey end
-- members of the dominant club: the owner's crew, or Grim Wardens patches while they hold it
local function isDominantMember(club) return club ~= nil and club.key == dominantKey() end

local ALL_IDS = {}
for _, c in ipairs(C.Clubs) do ALL_IDS[#ALL_IDS + 1] = c.id end
ALL_IDS[#ALL_IDS + 1] = HOME.id

local function ensureStanding(identifier)
    for _, id in ipairs(ALL_IDS) do
        MySQL.insert.await('INSERT IGNORE INTO gmc_turf_standing (identifier, club_id, standing, allied) VALUES (?, ?, 0, 0)', { identifier, id })
    end
end

local function standings(identifier)
    ensureStanding(identifier)
    local out = {}
    for _, r in ipairs(MySQL.query.await('SELECT club_id, standing, allied FROM gmc_turf_standing WHERE identifier = ?', { identifier }) or {}) do
        out[r.club_id] = { standing = r.standing, allied = r.allied == 1 }
    end
    return out
end

local function addStanding(identifier, clubId, n)
    if not clubInfo(clubId) then return end
    ensureStanding(identifier)
    MySQL.update.await([[UPDATE gmc_turf_standing SET standing = LEAST(100, GREATEST(-100, standing + ?)),
        last_day = IF(? > 0, ?, last_day) WHERE identifier = ? AND club_id = ?]], { n, n, now().abs, identifier, clubId })
end
exports('AddStanding', addStanding)

local function stock(identifier)
    local out = {}
    for _, r in ipairs(MySQL.query.await('SELECT item, count FROM gmc_turf_stock WHERE identifier = ?', { identifier }) or {}) do
        out[r.item] = r.count
    end
    return out
end

local function addStock(identifier, item, n)
    MySQL.update.await([[INSERT INTO gmc_turf_stock (identifier, item, count) VALUES (?, ?, GREATEST(0, ?))
        ON DUPLICATE KEY UPDATE count = GREATEST(0, count + ?)]], { identifier, item, n, n })
end

-- pay with dirty money first, then cash
local function pay(src, xPlayer, amount)
    local dirty = exports.ox_inventory:GetItemCount(src, 'black_money') or 0
    local cash = xPlayer.getAccount('money').money
    if dirty + cash < amount then return false end
    local fromDirty = math.min(dirty, amount)
    if fromDirty > 0 then exports.ox_inventory:RemoveItem(src, 'black_money', fromDirty) end
    if amount - fromDirty > 0 then xPlayer.removeAccountMoney('money', amount - fromDirty, C.Compound.label) end
    return true
end

local function partyHere(src)
    local t = now()
    local p = pos(src)
    for _, c in ipairs(C.Clubs) do
        -- at the clubhouse door, or inside an indoor clubhouse (gmc_story sets gmcInside)
        if (Player(src).state.gmcInside == c.id or #(p - c.coords) < 60.0) and GmcTime.IsPartyNight(c.night, t) then return c, GmcTime.PartyDay(t) end
    end
end

-- a club's stance toward the dominant club (patched/ally = on its side)
local function stanceOf(id) return W.clubs[id] and W.clubs[id].stance or 'neutral' end
local function sidesWithDominant(id) local s = stanceOf(id) return s == 'ally' or s == 'patched' end

-- clubs that are not on your side when you hold the compound
local function coalitionFor(identifier, ownKey)
    local st = standings(identifier)
    local against, allies, enemies = {}, {}, 0
    for _, c in ipairs(C.Clubs) do
        if c.id ~= ownKey then
            if (st[c.id] and st[c.id].allied) or (turf.kind == 'player' and sidesWithDominant(c.id)) then
                allies[#allies + 1] = c.name
            else
                against[#against + 1] = c.name
                if stanceOf(c.id) == 'enemy' then enemies = enemies + 1 end
            end
        end
    end
    return against, allies, enemies
end

-- ------------------------------------------------------------------ state for the phone / client
lib.callback.register('gmc_turf:state', function(src)
    local xPlayer = xp(src)
    if not xPlayer or not turf then return false end
    local club = clubOf(src)
    local mine = isMine(club)
    local t = now()
    local against, allies = coalitionFor(xPlayer.identifier, club and club.key)
    local world = {}
    for _, c in ipairs(C.Clubs) do world[c.id] = { members = W.clubs[c.id].members, stance = W.clubs[c.id].stance } end
    local inv = invites[xPlayer.identifier]
    local sit = W.sit[xPlayer.identifier]
    return {
        dominant = turf.name, dominantKey = dominantKey(), npc = turf.kind == 'npc', mine = mine, member = isDominantMember(club),
        club = club and club.name or false, clubKey = club and club.key or false,
        rankLabel = club and club.rankLabel or false, officer = club and club.officer or false,
        ownStance = club and club.own and (W.own[xPlayer.identifier] or {}).stance or nil, ownMembers = club and club.own and club.members or nil,
        members = defenders(), need = C.Guards.need, maxGuards = C.Guards.max, guards = turf.guards or 0,
        shelf = turf.stock,
        pot = mine and (turf.pot or 0) or 0,
        raidIn = mine and turf.nextRaid and math.max(0, turf.nextRaid - absMin(t)) or false,
        stock = stock(xPlayer.identifier), standing = standings(xPlayer.identifier), world = world,
        against = against, allies = allies,
        invite = inv and { clubId = inv.clubId, name = inv.name, leader = inv.leader } or false,
        sit = sit and { name = sit.name, offer = sit.offer } or false,
        war = war and war.kind or false, myWar = war and war.src == src or false,
    }
end)

-- ------------------------------------------------------------------ the quartermaster
local function atQuartermaster(src) return #(pos(src) - C.Compound.quartermaster.xyz) < 8.0 end
local function priceFor(src, base)
    local club = clubOf(src)
    if isMine(club) or isDominantMember(club) then return math.floor(base * (1 - C.OwnerDiscount)) end
    if club and sidesWithDominant(club.key) then return math.floor(base * 0.85) end
    return base
end

lib.callback.register('gmc_turf:buy', function(src, item, qty)
    local xPlayer = xp(src)
    local p = PRODUCT[item]
    qty = math.floor(tonumber(qty) or 0)
    if not xPlayer or not p or qty < 1 or qty > 50 then return false, 'Huh?' end
    if not atQuartermaster(src) then return false, 'Talk to the quartermaster.' end
    if war then return false, 'Not now - there\'s a war on.' end
    local shelf = turf.stock[item] or 0
    if shelf < qty then
        return false, shelf == 0 and ('Out of %s. The next shipment hasn\'t come in.'):format(p.label)
            or ('Only %d %s%s of %s left on the shelf.'):format(shelf, p.unit, shelf == 1 and '' or 's', p.label)
    end
    local club = clubOf(src)
    if isMine(club) then
        -- it's your product: take it off the shelf for nothing
        turf.stock[item] = shelf - qty
        save()
        addStock(xPlayer.identifier, item, qty)
        return true, ('You take %d %s%s of %s off the shelf. It\'s in your stash.'):format(qty, p.unit, qty == 1 and '' or 's', p.label)
    end
    local total = priceFor(src, p.buy) * qty
    if not pay(src, xPlayer, total) then return false, ('That\'s $%d. Dirty money or cash.'):format(total) end
    turf.stock[item] = shelf - qty
    save()
    addStock(xPlayer.identifier, item, qty)
    if turf.kind == 'npc' then addStanding(xPlayer.identifier, HOME.id, 1) end
    return true, ('%d %s%s of %s for $%d. It\'s in your stash.'):format(qty, p.unit, qty == 1 and '' or 's', p.label, total)
end)

lib.callback.register('gmc_turf:buyGun', function(src, index)
    local xPlayer = xp(src)
    local g = C.CarryGuns[index]
    if not xPlayer or not g then return false, 'Huh?' end
    if not atQuartermaster(src) then return false, 'Talk to the quartermaster.' end
    if war then return false, 'Not now - there\'s a war on.' end
    if not exports.ox_inventory:CanCarryItem(src, g.weapon, 1) then return false, 'You can\'t carry that.' end
    local price = priceFor(src, g.price)
    if not pay(src, xPlayer, price) then return false, ('That\'s $%d. Dirty money or cash.'):format(price) end
    exports.ox_inventory:AddItem(src, g.weapon, 1, { registered = false })
    return true, ('%s. No serial number - don\'t get caught with it.'):format(g.label)
end)

lib.callback.register('gmc_turf:hire', function(src, n)
    local xPlayer = xp(src)
    n = math.max(1, math.min(10, math.floor(tonumber(n) or 1)))
    if not xPlayer or not isMine(clubOf(src)) then return false, 'You don\'t run this place.' end
    if not atQuartermaster(src) then return false, 'Talk to the quartermaster.' end
    n = math.min(n, C.Guards.max - turf.guards)
    if n <= 0 then return false, 'The compound has all the members it can hold.' end
    if not pay(src, xPlayer, C.Guards.hire * n) then return false, ('%d new members cost $%d.'):format(n, C.Guards.hire * n) end
    turf.guards = turf.guards + n
    save()
    return true, ('%d more members at the compound: %d now%s.'):format(n, turf.guards,
        turf.guards < C.Guards.need and (' - you need %d to really hold it'):format(C.Guards.need) or '')
end)

lib.callback.register('gmc_turf:collect', function(src)
    if not isMine(clubOf(src)) then return false, 'You don\'t run this place.' end
    if not atQuartermaster(src) then return false, 'Talk to the quartermaster.' end
    local pot = turf.pot or 0
    if pot <= 0 then return false, 'Nothing collected yet. The cut comes in every day.' end
    exports.ox_inventory:AddItem(src, 'black_money', pot)
    turf.pot = 0
    save()
    return true, ('You collect $%d in dirty money.'):format(pot)
end)

-- gmc_supply: who may run product for the compound, and putting it on the shelf
exports('SupplyRole', function(src)
    local club = clubOf(src)
    if isMine(club) then return 'owner', turf.name end
    if isDominantMember(club) then return 'member', turf.name end
    return nil, turf and turf.name
end)
exports('AddShelf', function(item, qty)
    if not PRODUCT[item] then return 0 end
    local room = (C.MaxStock[item] or 999) - (turf.stock[item] or 0)
    local add = math.max(0, math.min(room, qty))
    turf.stock[item] = (turf.stock[item] or 0) + add
    save()
    return add
end)
exports('Shelf', function() return turf.stock end)

-- ------------------------------------------------------------------ selling
-- REGULAR CUSTOMERS (2026-12-06, user: "the more I sell drugs the more I have regular customers,
-- and when I don't have any drugs to sell them they are less likely to keep coming").
-- A buyer you've sold to can become a regular. Regulars call you and come to you, buy more
-- and pay a little more. Each time one calls and you're dry, their loyalty drops; at 0 they
-- find somebody else. The more regulars you have, the more often somebody calls.
local REG_MAX, REG_LOYAL_MAX = 14, 10
local regulars = {}   -- identifier -> { [id] = row }
local nextCall = {}   -- src -> os.time()
local STREET_NAMES = { 'Lil Dre', 'Tasha', 'Smoke', 'Big Mike', 'Nina', 'Juice', 'Tweak', 'Rico', 'Shay', 'Dollar', 'Peanut', 'Keisha',
    'Cuz', 'Slim', 'Bones', 'Trina', 'Moose', 'Lefty', 'Candy', 'Pops' }
MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_turf_regulars (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        identifier VARCHAR(60) NOT NULL,
        name VARCHAR(40) NOT NULL,
        model BIGINT NOT NULL,
        loyalty INT NOT NULL DEFAULT 3,
        buys INT NOT NULL DEFAULT 0,
        usual VARCHAR(20) NULL,
        INDEX (identifier)
    )]])
end)
local function regsOf(identifier)
    if not regulars[identifier] then
        local t = {}
        for _, r in ipairs(MySQL.query.await('SELECT * FROM gmc_turf_regulars WHERE identifier = ?', { identifier }) or {}) do t[r.id] = r end
        regulars[identifier] = t
    end
    return regulars[identifier]
end
local function regCount(identifier) local n = 0 for _ in pairs(regsOf(identifier)) do n = n + 1 end return n end
local function regSave(r)
    MySQL.update('UPDATE gmc_turf_regulars SET loyalty = ?, buys = ?, usual = ? WHERE id = ?', { r.loyalty, r.buys, r.usual, r.id })
end
local function regDrop(identifier, r)
    regsOf(identifier)[r.id] = nil
    MySQL.update('DELETE FROM gmc_turf_regulars WHERE id = ?', { r.id })
end
-- after a street sale: a regular comes back happier; a stranger may become one
local function regAfterSale(identifier, buyer, item)
    if type(buyer) ~= 'table' then return nil end
    local list = regsOf(identifier)
    local r = buyer.regular and list[tonumber(buyer.regular)]
    if r then
        r.loyalty = math.min(REG_LOYAL_MAX, r.loyalty + 1)
        r.buys = r.buys + 1
        r.usual = item
        regSave(r)
        return nil
    end
    local n = regCount(identifier)
    if n >= REG_MAX or math.random() > 0.35 then return nil end
    local name = type(buyer.name) == 'string' and buyer.name ~= 'them' and buyer.name:sub(1, 40) or STREET_NAMES[math.random(#STREET_NAMES)]
    local model = math.floor(tonumber(buyer.model) or 0)
    if model == 0 then return nil end
    local id = MySQL.insert.await('INSERT INTO gmc_turf_regulars (identifier, name, model, loyalty, buys, usual) VALUES (?, ?, ?, 3, 1, ?)',
        { identifier, name, model, item })
    if not id then return nil end
    list[id] = { id = id, identifier = identifier, name = name, model = model, loyalty = 3, buys = 1, usual = item }
    return ('%s liked it. "Save my number." %s is a regular now (%d regulars).'):format(name, name, n + 1)
end

-- a regular is calling: pick who (the more loyal, the more they call)
CreateThread(function()
    while true do
        Wait(30000)
        local t = os.time()
        for _, src in ipairs(GetPlayers()) do
            src = tonumber(src)
            local x = xp(src)
            if x then
                local list = regsOf(x.identifier)
                local n = regCount(x.identifier)
                if n > 0 then
                    if not nextCall[src] then nextCall[src] = t + math.random(120, 300) end
                    if t >= nextCall[src] then
                        -- 14 regulars: about every 2.5 min; 1 regular: about every 9 min
                        nextCall[src] = t + math.max(150, 560 - n * 30) + math.random(0, 120)
                        local total = 0
                        for _, r in pairs(list) do total = total + r.loyalty end
                        local roll, pick = math.random() * total, nil
                        for _, r in pairs(list) do roll = roll - r.loyalty if roll <= 0 then pick = r break end end
                        pick = pick or next(list) and list[next(list)]
                        if pick then
                            TriggerClientEvent('gmc_turf:regular', src, { id = pick.id, name = pick.name, model = pick.model, loyalty = pick.loyalty, usual = pick.usual })
                        end
                    end
                end
            end
        end
    end
end)
-- busy right now (in a fight, in a car...): they try again in a minute or two, no harm done
RegisterNetEvent('gmc_turf:regularLater', function() nextCall[source] = os.time() + math.random(60, 150) end)
-- you were dry (or never met them): loyalty drops; at 0 they're gone
lib.callback.register('gmc_turf:regularMissed', function(src, id, why)
    local x = xp(src)
    if not x then return nil end
    local r = regsOf(x.identifier)[tonumber(id)]
    if not r then return nil end
    r.loyalty = r.loyalty - (why == 'dry' and 2 or 1)
    if r.loyalty <= 0 then
        regDrop(x.identifier, r)
        return ('%s found a new plug. Lost a regular (%d left).'):format(r.name, regCount(x.identifier))
    end
    regSave(r)
    return ('%s is losing patience with you (loyalty %d/%d).'):format(r.name, r.loyalty, REG_LOYAL_MAX)
end)
lib.callback.register('gmc_turf:regulars', function(src)
    local x = xp(src)
    if not x then return {} end
    local out = {}
    for _, r in pairs(regsOf(x.identifier)) do out[#out + 1] = { name = r.name, loyalty = r.loyalty, buys = r.buys, usual = r.usual } end
    table.sort(out, function(a, b) return a.loyalty > b.loyalty end)
    return out
end)
AddEventHandler('playerDropped', function() nextCall[source] = nil end)

lib.callback.register('gmc_turf:streetSell', function(src, item, copId, zone, buyer)
    local xPlayer = xp(src)
    local p = PRODUCT[item]
    if not xPlayer or not p then return { result = 'none' } end
    local have = stock(xPlayer.identifier)[item] or 0
    if have < 1 then return { result = 'none' } end
    local club = partyHere(src) -- at a club party: these are bikers, not cops
    -- the city's undercover cops are always the same people (gmc_undercover); everyone else is a real buyer
    local isCop = not club and copId and GetResourceState('gmc_undercover') == 'started' and exports.gmc_undercover:IsCop(copId)
    if isCop then
        addStock(xPlayer.identifier, item, -have)
        exports.gmc_undercover:Burn(xPlayer.identifier, copId)
        print(('[gmc_turf] %s sold to undercover cop %s (%s), lost %d'):format(GetPlayerName(src), copId, item, have))
        return { result = 'undercover', lost = have, label = p.label }
    end
    local isRegular = not club and type(buyer) == 'table' and buyer.regular and regsOf(xPlayer.identifier)[tonumber(buyer.regular)]
    if not isRegular and math.random() < (club and 0.15 or C.RefuseChance) then return { result = 'refuse' } end
    -- regulars buy more and pay a little more
    local hi = math.min(C.MaxPerSale + (isRegular and 2 or 0), have)
    local qty = math.random(math.min(isRegular and 2 or 1, hi), hi) -- (2026-12-06 fix: a regular when you hold just 1)
    qty = math.min(qty, have)
    local each = club and p.mc or math.random(p.street[1], p.street[2])
    if isRegular then each = math.floor(each * 1.15) end
    local t = now()
    if not club and (t.hour >= 20 or t.hour < 5) then each = math.floor(each * 1.15) end -- night pays more
    local total = each * qty
    addStock(xPlayer.identifier, item, -qty)
    exports.ox_inventory:AddItem(src, 'black_money', total)
    if club then addStanding(xPlayer.identifier, club.id, 1) end
    -- whose ground is this? selling on somebody else's corner gets you robbed or killed (gmc_gangs)
    local turfNote = nil
    if not club and GetResourceState('gmc_gangs') == 'started' then
        local ok, t = pcall(function() return exports.gmc_gangs:TurfSale(src, item, qty, zone) end)
        if ok and t then turfNote = t.text end
    end
    local regNote = not club and regAfterSale(xPlayer.identifier, buyer, item) or nil
    return { result = 'sold', qty = qty, total = total, label = p.label, unit = p.unit, club = club and club.name, turf = turfNote, regular = regNote }
end)

-- a club buys in bulk at its party
lib.callback.register('gmc_turf:clubDeal', function(src, clubId, item)
    local xPlayer = xp(src)
    local c, p = CLUB[clubId], PRODUCT[item]
    if not xPlayer or not c or not p then return false, 'Huh?' end
    local here, pd = partyHere(src)
    if not here or here.id ~= clubId then return false, ('Do it face to face - at a %s party.'):format(c.name) end
    local key = ('%s:%s:%d:%s'):format(xPlayer.identifier, clubId, pd, item)
    if dealt[key] then return false, ('%s already bought %s from you tonight.'):format(c.name, p.label) end
    local have = stock(xPlayer.identifier)[item] or 0
    if have < 1 then return false, ('You have no %s.'):format(p.label) end
    local qty = math.min(have, C.ClubDemand)
    local total = qty * p.mc
    dealt[key] = true
    addStock(xPlayer.identifier, item, -qty)
    exports.ox_inventory:AddItem(src, 'black_money', total)
    addStanding(xPlayer.identifier, clubId, C.Alliance.dealGain)
    if isDominantMember(clubOf(src)) then addStanding(xPlayer.identifier, HOME.id, 1) end
    return true, ('%s took %d %s%s of %s: $%d dirty money. They like doing business with you.'):format(c.name, qty, p.unit, qty == 1 and '' or 's', p.label, total)
end)

lib.callback.register('gmc_turf:propose', function(src, clubId)
    local xPlayer = xp(src)
    local c = CLUB[clubId]
    if not xPlayer or not c then return false, 'Huh?' end
    local club = clubOf(src)
    if not club then return false, 'You need a club behind you before anyone allies with you.' end
    if club.key == clubId then return false, 'That\'s your own club.' end
    local here = partyHere(src)
    if not here or here.id ~= clubId then return false, ('Ask their leader in person - at a %s party.'):format(c.name) end
    local st = standings(xPlayer.identifier)[clubId]
    if st.allied then return false, ('%s already rides with you.'):format(c.name) end
    if st.standing < C.Alliance.need then
        return false, ('"We don\'t know you well enough." (Standing %d of %d - come to their parties and do business with them.)'):format(st.standing, C.Alliance.need)
    end
    MySQL.update.await('UPDATE gmc_turf_standing SET allied = 1 WHERE identifier = ? AND club_id = ?', { xPlayer.identifier, clubId })
    print(('[gmc_turf] %s allied with %s'):format(GetPlayerName(src), c.name))
    return true, ('%s shakes on it. They ride with %s now - as long as you keep showing up for them.'):format(c.name, club.name)
end)

-- ------------------------------------------------------------------ invitations (nobody is guaranteed)
local function offerInvite(src, identifier, clubId, inPerson)
    local c = clubInfo(clubId)
    invites[identifier] = { clubId = clubId, name = c.name, leader = c.leader or C.Home.leader, grim = clubId == HOME.id }
    local inv = invites[identifier]
    local cfgLeader = ({ rust_devils = 'Mama Jo', iron_saints = 'Rusty', black_vultures = 'Skeeter', steel_pilgrims = 'Deacon', coyote_kings = 'Bishop' })[clubId]
    inv.leader = cfgLeader or C.Home.leader
    TriggerClientEvent('gmc_turf:invite', src, { clubId = clubId, name = c.name, leader = inv.leader, grim = inv.grim, inPerson = inPerson })
    print(('[gmc_turf] %s was invited by %s'):format(GetPlayerName(src), c.name))
end

local function lookingForClub(src)
    local okV, vest = pcall(function() return exports.gmc_story:HasVest(src) end)
    return okV and vest and clubOf(src) == nil
end

-- gmc_story calls this after you hang out at a party: maybe a club decides it wants you
exports('Participated', function(src, partyClubId)
    local xPlayer = xp(src)
    if not xPlayer or invites[xPlayer.identifier] or not lookingForClub(src) then return end
    local st = standings(xPlayer.identifier)
    -- the clubs that know you well enough, weighted by how much you've done with them
    local pool, total = {}, 0
    for _, c in ipairs(C.Clubs) do
        local need = C.Join.minStanding[c.id] or C.Join.minStanding.default
        local s = st[c.id] and st[c.id].standing or 0
        if s >= need and not W.wiped[c.id] then pool[#pool + 1] = { id = c.id, w = s, s = s, need = need } total = total + s end
    end
    if total <= 0 then return end
    local roll, pick = math.random() * total, nil
    for _, p in ipairs(pool) do roll = roll - p.w if roll <= 0 then pick = p break end end
    pick = pick or pool[#pool]
    local chance = math.min(C.Join.max, C.Join.base + C.Join.perPoint * (pick.s - pick.need))
    if math.random() < chance then offerInvite(src, xPlayer.identifier, pick.id, pick.id == partyClubId) end
end)

-- the Grim Wardens only look at officers of another club
local function maybeGrimInvite(src)
    local xPlayer = xp(src)
    if not xPlayer or invites[xPlayer.identifier] or turf.kind ~= 'npc' then return end
    local club = clubOf(src)
    if not club or club.own or club.key == HOME.id or not club.officer then return end
    local s = standings(xPlayer.identifier)[HOME.id]
    if not s or s.standing < C.Join.grimStanding or W.wiped[HOME.id] then return end
    if math.random() < C.Join.grimChance then offerInvite(src, xPlayer.identifier, HOME.id, false) end
end

lib.callback.register('gmc_turf:answerInvite', function(src, yes)
    local xPlayer = xp(src)
    local inv = xPlayer and invites[xPlayer.identifier]
    if not inv then return false, 'Nobody\'s asking.' end
    invites[xPlayer.identifier] = nil
    if not yes then
        addStanding(xPlayer.identifier, inv.clubId, -C.Join.declinePenalty)
        return true, ('You told %s no. They won\'t forget it, and they might not ask again soon.'):format(inv.name)
    end
    local club = clubOf(src)
    if inv.grim then
        if not club or not club.officer or club.own then return false, 'Big Abe only takes officers of another club.' end
        exports.gmc_club:JoinClub(src, HOME.id, C.Join.grimRank)
        notifyAll(C.Compound.label, ('%s took off the %s patch and rides for the Grim Wardens now.'):format(xPlayer.getName(), club.name), 'warning')
        return true, 'You\'re a Grim Warden. The compound, the product, the city - you\'re part of it now. Ask the quartermaster about supply runs.'
    end
    if club then return false, 'You already ride with a club.' end
    exports.gmc_club:JoinClub(src, inv.clubId, 0)
    pcall(function() exports.gmc_club:AddRep(xPlayer.identifier, 5) end)
    pcall(function() exports.gmc_story:MarkJoined(src) end)
    return true, ('You\'re a hang-around with %s. Show up, ride with them, and earn your patch.'):format(inv.name)
end)

-- ------------------------------------------------------------------ sit-downs (the player decides)
lib.callback.register('gmc_turf:answerSit', function(src, choice)
    local xPlayer = xp(src)
    local sit = xPlayer and W.sit[xPlayer.identifier]
    if not sit then return false, 'There\'s no sit-down on the table.' end
    W.sit[xPlayer.identifier] = nil
    local msg
    if sit.kind == 'own' then
        -- your own club sat down with the dominant club
        W.own[xPlayer.identifier] = { stance = choice, lastSit = now().abs }
        msg = ({ patch = ('Your club patched over to %s\'s side: product at a better price, and they leave you alone.'):format(turf.name),
                 ally = ('You and %s are allies now.'):format(turf.name),
                 enemy = ('You walked out on %s. You\'re enemies now - expect them at your door.'):format(turf.name) })[choice]
        notifyAll(C.Compound.label, ('%s sat down with %s: %s.'):format(sit.name, turf.name, ({ patch = 'they patched over', ally = 'alliance', enemy = 'they\'re enemies now' })[choice]), 'inform')
    else
        -- you hold the compound and a big club came to the table
        local wc = W.clubs[sit.clubId]
        if not wc then return false, 'They left.' end
        if choice == 'accept' then
            if sit.offer == 'patch' then
                local join = math.floor(wc.members * 0.6)
                turf.guards = math.min(C.Guards.max, (turf.guards or 0) + join)
                wc.members, wc.stance = 15, 'patched'
                save()
                msg = ('%s patched over: %d of them ride for you at the compound now (%d members).'):format(sit.name, join, turf.guards)
            else
                wc.stance = 'ally'
                msg = ('%s is your ally now. They won\'t raid you, and they\'ll ride with you.'):format(sit.name)
            end
        else
            wc.stance = 'enemy'
            msg = ('You sent %s away. They\'re your enemies now - and your crew will hit them when it can.'):format(sit.name)
        end
        wc.lastSit = now().abs
        notifyAll(C.Compound.label, ('%s sat down with %s: %s.'):format(sit.name, turf.name, wc.stance == 'enemy' and 'it went bad - they\'re enemies' or (wc.stance == 'patched' and 'they patched over' or 'alliance')), 'inform')
    end
    saveWorld()
    return true, msg
end)

-- ------------------------------------------------------------------ war
lib.callback.register('gmc_turf:startWar', function(src)
    local xPlayer = xp(src)
    if not xPlayer or not turf then return false, 'Not now.' end
    local club = clubOf(src)
    if not club then return false, 'You can\'t take a compound alone. Start a club (the Patch Maker) or get patched into one.' end
    if isDominantMember(club) then return false, 'It\'s already your club\'s.' end
    if not club.own and not club.officer then return false, ('You\'re a %s. Only an officer can take %s to war.'):format(club.rankLabel or 'member', club.name) end
    if #(pos(src) - C.Compound.gate) > C.Compound.gateRadius + 5.0 then return false, 'Get inside the compound.' end
    if war then return false, 'There\'s already a fight going on here.' end
    if os.time() - lastWarEnd < C.Takeover.cooldownSec then return false, 'They\'re on high alert after the last fight. Give it a few minutes.' end
    local _, allies = coalitionFor(xPlayer.identifier, club.key)
    war = { src = src, kind = 'takeover', started = os.time() }
    print(('[gmc_turf] %s (%s) declared war on %s (%d defenders)'):format(GetPlayerName(src), club.name, turf.name, defenders()))
    notifyAll(C.Compound.label, ('%s is hitting the %s compound!'):format(club.name, turf.name), 'warning')
    return true, { defenders = defenders(), allies = allies, dominant = turf.name, ownMembers = club.members or 0 }
end)

local function lose(reason)
    local was = turf.name
    local keepStock = turf.stock
    turf = npcTurf()
    turf.stock = keepStock
    for _, wc in pairs(W.clubs) do if wc.stance ~= 'enemy' then wc.stance = 'neutral' end end
    save() saveWorld()
    notifyAll(C.Compound.label, ('%s lost the compound (%s). %s run the city again.'):format(was, reason, turf.name), 'error')
end

lib.callback.register('gmc_turf:warResult', function(src, won, alive)
    if not war or war.src ~= src then return false end
    local w = war
    war, lastWarEnd = nil, os.time()
    local xPlayer = xp(src)
    alive = math.max(0, math.floor(tonumber(alive) or 0))
    if w.kind == 'takeover' then
        if not won or os.time() - w.started < 20 then
            if turf.kind == 'npc' then turf.members = math.max(CW.homeMin, (turf.members or 0) - 5) save() end
            return false
        end
        local club = clubOf(src)
        if not club or not xPlayer then return false end
        local was = turf.name
        turf = { kind = 'player', owner = xPlayer.identifier, clubKey = club.key, name = club.name,
            guards = math.min(C.Guards.max, C.Guards.start + math.floor((club.members or 0) / 2)), pot = 0, lastDay = now().abs, stock = turf.stock }
        -- a new club on top: everybody re-thinks where they stand
        for id, wc in pairs(W.clubs) do wc.stance = (id == club.key) and 'neutral' or (wc.stance == 'enemy' and 'enemy' or 'neutral') end
        scheduleRaid()
        save() saveWorld()
        notifyAll(C.Compound.label, ('%s took the compound from %s. They run the city now.'):format(club.name, was), 'success')
        print(('[gmc_turf] %s took the compound for %s'):format(GetPlayerName(src), club.name))
        return true
    elseif w.kind == 'raid' then
        if won then
            turf.guards = math.max(1, math.min(turf.guards, alive))
            scheduleRaid()
            save()
            notifyAll(C.Compound.label, ('%s held the compound against the raid.'):format(turf.name), 'success')
            return true
        end
        lose('overrun in a raid')
        return false
    else -- the dominant club hit a clubhouse you were defending
        local wc = W.clubs[w.clubId]
        if wc then
            wc.members = math.max(5, wc.members - (won and 1 or rnd(CW.attackLoss)))
            saveWorld()
        end
        if won and xPlayer then pcall(function() exports.gmc_club:AddRep(xPlayer.identifier, 15) end) end
        return won
    end
end)

AddEventHandler('playerDropped', function()
    if war and war.src == source then war, lastWarEnd = nil, os.time() end
end)

-- ------------------------------------------------------------------ the city, one game day at a time
local function playerInClub(clubId)
    -- online players who ride with this NPC club
    local out = {}
    for _, id in ipairs(GetPlayers()) do
        local s = tonumber(id)
        local c = clubOf(s)
        if c and c.key == clubId then out[#out + 1] = { src = s, club = c } end
    end
    return out
end

local function sitDownNpc(id)
    local wc = W.clubs[id]
    local c = CLUB[id]
    local r = math.random()
    local o = CW.outcomes
    local offer = r < o.patch and 'patch' or (r < o.patch + o.ally and 'ally' or 'enemy')
    wc.lastSit = W.lastDay
    if turf.kind == 'player' then
        -- you hold the compound: they come to you
        local owner = srcOf(turf.owner)
        if offer == 'enemy' then
            wc.stance = 'enemy'
            notifyAll(C.Compound.label, ('%s (%d strong) sat down with %s and walked out. They\'re enemies now.'):format(c.name, wc.members, turf.name), 'warning')
        elseif owner then
            W.sit[turf.owner] = { kind = 'npc', clubId = id, name = c.name, offer = offer, expires = W.lastDay + 2 }
            TriggerClientEvent('gmc_turf:sitDown', owner, { name = c.name, members = wc.members, offer = offer, kind = 'npc' })
        end
        return
    end
    -- the Grim Wardens decide
    if offer == 'patch' then
        turf.members = math.min(CW.maxMembers + 20, (turf.members or 0) + math.floor(wc.members * 0.6))
        wc.members, wc.stance = 15, 'patched'
    else
        wc.stance = offer
    end
    local what = ({ patch = 'patched over to the Grim Wardens', ally = 'made an alliance with the Grim Wardens', enemy = 'walked out - they\'re enemies of the Grim Wardens now' })[offer]
    notifyAll(C.Compound.label, ('%s (%d strong) sat down with %s and %s.'):format(c.name, wc.members, turf.name, what), offer == 'enemy' and 'warning' or 'inform')
    for _, p in ipairs(playerInClub(id)) do
        notify(p.src, p.club.name, offer == 'enemy' and 'Our club is at war with the Grim Wardens now. They\'ll come for the clubhouse - be there.' or ('Our club %s.'):format(what), offer == 'enemy' and 'error' or 'inform')
    end
end

local function attackEnemy(id)
    local wc = W.clubs[id]
    local c = CLUB[id]
    -- if one of their members is at the clubhouse, it's a fight they can join
    for _, p in ipairs(playerInClub(id)) do
        if not war and #(pos(p.src) - c.coords) < 300.0 then
            war = { src = p.src, kind = 'clubhouse', started = os.time(), clubId = id }
            TriggerClientEvent('gmc_turf:clubAttack', p.src, { clubId = id, name = c.name, coords = c.coords, attackers = math.min(20, 6 + math.floor(wc.members / 6)), by = turf.name })
            return
        end
    end
    local loss = rnd(CW.attackLoss)
    wc.members = math.max(5, wc.members - loss)
    notifyAll(C.Compound.label, ('%s hit the %s clubhouse: %d of their members are out of action.'):format(turf.name, c.name, loss), 'warning')
end

-- a club can only carry as many members as its territory supports (gmc_gangs blocks)
local function clubCap(id)
    if GetResourceState('gmc_gangs') ~= 'started' then return CW.maxMembers end
    local ok, n = pcall(function() return exports.gmc_gangs:CrewCap(id) end)
    return ok and n or CW.maxMembers
end

-- ===========================================================================
-- CLUB LIFE (2026-12-06, user rule for EVERY club): a club needs 5 members to throw
-- parties. Members quit when the club isn't active (parties, rides, robberies) or
-- doesn't fit them, and some of them go prospect for another club.
-- ===========================================================================
local function publishMembers()
    local m = {}
    for id, wc in pairs(W.clubs) do m[id] = (W.wiped and W.wiped[id]) and 0 or (wc.members or 0) end
    GlobalState.gmcClubMembers = m
end

local function newsSay(text)
    pcall(function() exports.gmc_gangs:AddNews(text) end)
end

function clubChurn(day)
    local ids = {}
    for id in pairs(W.clubs) do if not (W.wiped and W.wiped[id]) then ids[#ids + 1] = id end end
    for _, id in ipairs(ids) do
        local wc = W.clubs[id]
        local m = wc.members or 0
        -- how active they are: a club with 5+ throws its weekly party and rides most days
        local partied = m >= 5
        wc.rodeDays = (math.random() < (partied and 0.75 or 0.35)) and 0 or ((wc.rodeDays or 0) + 1)
        local q = 0.008
        if not partied then q = q + 0.05 end              -- no parties, no money, no fun
        if (wc.rodeDays or 0) >= 3 then q = q + 0.02 end   -- they stopped riding together
        if wc.stance == 'enemy' then q = q + 0.006 end     -- pressure from the dominant club
        local quit = 0
        for _ = 1, m do if math.random() < q then quit = quit + 1 end end
        quit = math.min(quit, math.max(0, m - 1))
        if quit > 0 then
            wc.members = m - quit
            local moved, to = 0, nil
            for _ = 1, quit do
                if math.random() < 0.4 and #ids > 1 then
                    local other = ids[math.random(#ids)]
                    if other ~= id and W.clubs[other].members < clubCap(other) then
                        W.clubs[other].members = W.clubs[other].members + 1
                        moved, to = moved + 1, other
                    end
                end
            end
            local name = CLUB[id] and CLUB[id].name or id
            if moved > 0 and to then
                newsSay(('%d %s turned in their patches. %s went to prospect for the %s.'):format(quit, name, moved == 1 and 'One of them' or (moved .. ' of them'), CLUB[to] and CLUB[to].name or to))
            elseif quit >= 2 then
                newsSay(('%d members walked away from the %s.'):format(quit, name))
            end
            print(('[gmc_turf] club life: %s lost %d (%d switched), %d left'):format(id, quit, moved, wc.members))
        end
    end
    publishMembers()
end

exports('ClubIds', function()
    local out = {}
    for id in pairs(W.clubs) do if not (W.wiped and W.wiped[id]) then out[#out + 1] = { id = id, name = CLUB[id] and CLUB[id].name or id, members = W.clubs[id].members } end end
    return out
end)
-- a member walks away from an NPC club (to ride with somebody else). Returns the club name.
exports('TakeClubMember', function(id)
    local wc = W.clubs[id]
    if not wc or (W.wiped and W.wiped[id]) or (wc.members or 0) <= 6 then return false end
    wc.members = wc.members - 1
    publishMembers()
    return CLUB[id] and CLUB[id].name or id
end)
exports('AddClubMember', function(id)
    local wc = W.clubs[id]
    if not wc or (W.wiped and W.wiped[id]) or wc.members >= clubCap(id) then return false end
    wc.members = wc.members + 1
    publishMembers()
    return CLUB[id] and CLUB[id].name or id
end)

CreateThread(function()
    while not W do Wait(1000) end
    publishMembers()
end)

local function dailyTick(day)
    -- clubs grow (or don't)
    for id, wc in pairs(W.clubs) do
        if id ~= dominantKey() and not W.wiped[id] then
            local okV, v = pcall(function() return exports.gmc_gangs:Violence(id) end)
            local n = rnd(CW.growth)
            if n > 0 and okV and v and math.random() < v * 0.6 then n = 0 end -- people are scared of them
            wc.members = math.min(clubCap(id), wc.members + n)
        end
    end
    clubChurn(day)
    if turf.kind == 'npc' then
        if not W.wiped[HOME.id] then
            local n = (turf.members or 0) + CW.homeRecover
            if n >= 20 then n = math.max(CW.homeMin, n) end -- a rebuilt club grows back slowly at first
            turf.members = math.min(math.max(CW.homeMembers + 10, turf.members or 0), n) -- (may sit higher: it keeps the most numbers in the city)
        end
        -- the cartel's boats come in... most days
        if math.random() < C.NpcShipment.chance then
            for item, r in pairs(C.NpcShipment) do
                if type(r) == 'table' then turf.stock[item] = math.min(C.MaxStock[item], (turf.stock[item] or 0) + rnd(r)) end
            end
        end
    end
    -- alliances with you fade if you don't show up
    MySQL.update.await('UPDATE gmc_turf_standing SET standing = GREATEST(0, standing - ?) WHERE last_day < ? AND standing > 0',
        { C.Alliance.decay, day - 1 })
    for _, r in ipairs(MySQL.query.await('SELECT identifier, club_id FROM gmc_turf_standing WHERE allied = 1 AND standing < ?', { C.Alliance.keep }) or {}) do
        MySQL.update.await('UPDATE gmc_turf_standing SET allied = 0 WHERE identifier = ? AND club_id = ?', { r.identifier, r.club_id })
        local s = srcOf(r.identifier)
        local c = clubInfo(r.club_id)
        if s and c then notify(s, c.name, ('%s dropped your alliance. You stopped coming around - an alliance only lasts as long as you show up.'):format(c.name), 'error') end
    end
    -- clubs that stop riding with the dominant club drift away
    for id, wc in pairs(W.clubs) do
        if wc.stance == 'ally' and math.random() < CW.allyDrift then
            wc.stance = 'neutral'
            notifyAll(C.Compound.label, ('%s and %s have drifted apart - the alliance is over.'):format(CLUB[id].name, turf.name), 'inform')
        end
    end
    -- big clubs get a sit-down with the dominant club
    for id, wc in pairs(W.clubs) do
        if id ~= dominantKey() and not W.wiped[id] and wc.members >= CW.sitDownAt and wc.stance ~= 'enemy' and wc.stance ~= 'patched'
            and day - (wc.lastSit or 0) >= CW.sitDownEveryDays and math.random() < CW.sitDownChance then
            sitDownNpc(id)
        end
    end
    -- clubs players founded: 50+ members gets them a seat at the table too
    for _, pid in ipairs(GetPlayers()) do
        local s = tonumber(pid)
        local x = xp(s)
        local club = x and clubOf(s)
        if club and club.own and not isMine(club) and club.members >= CW.sitDownAt and not W.sit[x.identifier] then
            local o = W.own[x.identifier] or {}
            if o.stance ~= 'enemy' and day - (o.lastSit or 0) >= CW.sitDownEveryDays and math.random() < CW.sitDownChance then
                W.sit[x.identifier] = { kind = 'own', name = club.name, offer = 'choose', expires = day + 2 }
                TriggerClientEvent('gmc_turf:sitDown', s, { name = club.name, members = club.members, kind = 'own', dominant = turf.name })
            end
        end
        maybeGrimInvite(s)
    end
    -- unanswered sit-downs: walking away from the table makes enemies
    for identifier, sit in pairs(W.sit) do
        if day > sit.expires then
            W.sit[identifier] = nil
            if sit.kind == 'own' then W.own[identifier] = { stance = 'enemy', lastSit = day }
            elseif W.clubs[sit.clubId] then W.clubs[sit.clubId].stance = 'enemy' end
            local s = srcOf(identifier)
            if s then notify(s, C.Compound.label, ('Nobody showed up for the sit-down with %s. That\'s an insult - you\'re enemies now.'):format(sit.name), 'error') end
        end
    end
    -- the dominant club hits the clubs that chose to be its enemy
    for id, wc in pairs(W.clubs) do
        if wc.stance == 'enemy' and math.random() < CW.attackChance then attackEnemy(id) end
    end
    for identifier, o in pairs(W.own) do
        if o.stance == 'enemy' and math.random() < CW.attackChance then
            local loss = rnd(CW.attackLoss)
            local okL, lost = pcall(function() return exports.gmc_myclub:LoseMembers(identifier, loss) end)
            local s = srcOf(identifier)
            if s and okL and lost and lost > 0 then
                notify(s, C.Compound.label, ('%s hit your club last night: %d of your members won\'t ride again.'):format(turf.name, lost), 'error')
            end
        end
    end
end

CreateThread(function()
    while not W or not turf do Wait(1000) end
    while true do
        Wait(15000)
        local t = now()
        if W and t and t.abs > (W.lastDay or t.abs) then
            for day = W.lastDay + 1, math.min(t.abs, W.lastDay + 3) do dailyTick(day) end
            W.lastDay = t.abs
            save() saveWorld()
        end
        if turf and turf.kind == 'player' and not war then
            local m = absMin(t)
            local ownerSrc = srcOf(turf.owner)
            local changed = false
            if t.abs > (turf.lastDay or t.abs) then
                turf.pot = (turf.pot or 0) + C.DailyCut * (t.abs - turf.lastDay)
                turf.lastDay = t.abs
                changed = true
            end
            if not turf.nextRaid then scheduleRaid() changed = true end
            if not turf.warned and m >= turf.nextRaid - C.Raids.warnGameHours * 60 then
                turf.warned = true
                changed = true
                if ownerSrc then
                    local against = coalitionFor(turf.owner, turf.clubKey)
                    notify(ownerSrc, C.Compound.label, ('Word on the street: %s are riding on your compound in about %d hours. Get there, recruit members, call your allies.')
                        :format(#against > 0 and table.concat(against, ', ') or 'a crew', C.Raids.warnGameHours), 'error')
                end
            end
            if m >= turf.nextRaid then
                local against, allies, enemies = coalitionFor(turf.owner, turf.clubKey)
                local raiders = math.min(C.Raids.maxRaiders, C.Raids.baseRaiders + C.Raids.raidersPerClub * #against + C.Raids.enemyBonus * enemies)
                if #against == 0 then
                    scheduleRaid()
                elseif ownerSrc and #(pos(ownerSrc) - C.Compound.center) < 200.0 then
                    war = { src = ownerSrc, kind = 'raid', started = os.time() }
                    TriggerClientEvent('gmc_turf:raid', ownerSrc, { raiders = raiders, guards = turf.guards, allies = allies, against = against })
                    print(('[gmc_turf] raid on %s: %d raiders, owner is there'):format(turf.name, raiders))
                else
                    -- the members and allies fight it out without you
                    local defense = turf.guards + 4 * #allies
                    print(('[gmc_turf] raid on %s while the owner is away: defense %d vs %d raiders'):format(turf.name, defense, raiders))
                    if math.random() < defense / (defense + raiders) then
                        turf.guards = math.max(1, turf.guards - math.random(2, 6))
                        scheduleRaid()
                        if ownerSrc then notify(ownerSrc, C.Compound.label, ('Your members held the compound against a raid while you were away. %d left - recruit more.'):format(turf.guards), 'success') end
                    else
                        lose('raided while the president was away')
                    end
                end
                changed = true
            end
            if changed and turf.kind == 'player' then save() end
        end
    end
end)

-- server console only (testing): gmcturf raid | reset | day | invite <club> | grim | sit <club>
RegisterCommand('gmcturf', function(src, args)
    if src ~= 0 then return end
    local a = args[1]
    if a == 'raid' and turf.kind == 'player' then turf.nextRaid = absMin(now()) turf.warned = true print('[gmc_turf] raid now')
    elseif a == 'reset' then turf = npcTurf() W = newWorld(now().abs) save() saveWorld() print('[gmc_turf] reset to ' .. turf.name)
    elseif a == 'day' then dailyTick(W.lastDay) saveWorld() save() print('[gmc_turf] ran one day: ' .. json.encode(W.clubs))
    elseif (a == 'invite' or a == 'grim') then
        for _, id in ipairs(GetPlayers()) do
            local s = tonumber(id)
            local x = xp(s)
            if x then invites[x.identifier] = nil offerInvite(s, x.identifier, a == 'grim' and HOME.id or (args[2] or 'steel_pilgrims'), false) end
        end
    elseif a == 'sit' and W.clubs[args[2] or ''] then W.clubs[args[2]].members = 55 sitDownNpc(args[2]) saveWorld() print('[gmc_turf] sit-down: ' .. json.encode(W.clubs[args[2]]))
    elseif a == 'attack' and W.clubs[args[2] or ''] then W.clubs[args[2]].stance = 'enemy' attackEnemy(args[2]) saveWorld()
    else print(('[gmc_turf] %s | world %s'):format(json.encode(turf), json.encode(W))) end
end, true)

-- gmc_gangs: your club, and product out of your stash
exports('ClubOf', function(src)
    local c = clubOf(src)
    return c and { key = c.key, name = c.name, officer = c.officer } or nil
end)
exports('StashCount', function(identifier, item) return stock(identifier)[item] or 0 end)
exports('TakeStash', function(identifier, item, qty)
    if (stock(identifier)[item] or 0) < qty then return false end
    addStock(identifier, item, -qty)
    return true
end)
exports('ProductInfo', function(item) return PRODUCT[item] end)
exports('AddStash', function(identifier, item, qty) if PRODUCT[item] and qty > 0 then addStock(identifier, item, qty) return true end return false end)
exports('ClubNames', function()
    local out = {}
    for _, c in ipairs(C.Clubs) do out[c.id] = c.name end
    out[HOME.id] = HOME.name
    return out
end)

-- gmc_gangs: wiping a club out (and it rebuilding)
exports('ClubMembers', function(id)
    if id == HOME.id then return turf.kind == 'npc' and (turf.members or 0) or 0 end
    return W.clubs[id] and W.clubs[id].members or 0
end)
exports('SetClubMembers', function(id, n, wiped)
    W.wiped[id] = wiped or nil
    if id == HOME.id then
        if turf.kind == 'npc' then turf.members = n save() end
    elseif W.clubs[id] then
        W.clubs[id].members = n
        if wiped then W.clubs[id].stance = 'neutral' end
    end
    saveWorld()
end)

-- gmc_gangs: Bolingbroke let people out this morning - the clubs were waiting at the gate
-- violence: { clubId = 0..1 }, fear: how much violence scares recruits off
local function joins(id, n, violence, fear)
    local k = 0
    for _ = 1, n do if math.random() >= ((violence or {})[id] or 0.3) * (fear or 0.6) then k = k + 1 end end
    return k
end
exports('JailRelease', function(violence, fear)
    for id, wc in pairs(W.clubs) do
        if not W.wiped[id] then wc.members = math.min(clubCap(id), wc.members + joins(id, math.random(0, 2), violence, fear)) end
    end
    if turf.kind == 'npc' and not W.wiped[HOME.id] then turf.members = (turf.members or 0) + joins(HOME.id, math.random(0, 2), violence, fear) save() end
    saveWorld()
end)


-- gmc_street: a club heard about your record and sends somebody to find you.
-- Sets up the invite (answered with gmc_turf:answerInvite) and returns who's asking, or nil.
exports('StreetInvite', function(src, clubId)
    local xPlayer = xp(src)
    local c = clubInfo(clubId)
    if not xPlayer or not c or clubId == HOME.id or invites[xPlayer.identifier] or clubOf(src) or W.wiped[clubId] then return nil end
    local leader = ({ rust_devils = 'Mama Jo', iron_saints = 'Rusty', black_vultures = 'Skeeter', steel_pilgrims = 'Deacon', coyote_kings = 'Bishop' })[clubId] or c.leader
    invites[xPlayer.identifier] = { clubId = clubId, name = c.name, leader = leader, grim = false }
    print(('[gmc_turf] %s was sought out by %s (street rep)'):format(GetPlayerName(src), c.name))
    return { name = c.name, leader = leader }
end)


-- the quartermaster is dead (2026-12-05): the club that runs the Compound loses an officer and wants you dead
local qmDead = 0
RegisterNetEvent('gmc_turf:officerKilled', function()
    local src = source
    local x = xp(src)
    if not x or os.time() - qmDead < 120 then return end
    if isMine(clubOf(src)) then return end
    qmDead = os.time()
    if turf.kind == 'npc' then turf.members = math.max(0, (turf.members or 0) - 1) save() end
    local who = turf.kind == 'npc' and HOME.id or nil
    if who and GetResourceState('gmc_gangs') == 'started' then
        pcall(function() exports.gmc_gangs:MarkFor(x.identifier, who, 'You killed their quartermaster.') end)
    end
    print(('[gmc_turf] %s killed the quartermaster'):format(GetPlayerName(src)))
end)


-- gmc_gangs: who runs the city right now (2026-12-05) - the dominant club watches everybody's numbers
exports('Dominant', function()
    if not turf then return nil end
    return { key = dominantKey(), kind = turf.kind, name = turf.name, members = turf.kind == 'npc' and (turf.members or 0) or nil }
end)


-- gmc_gangs dealers (2026-12-05): your club, your alliances, and whether the dominant
-- club counts you as an enemy (then nobody will sell to you).
exports('DealerRules', function(src)
    local x = xp(src)
    if not x or not turf then return nil end
    local club = clubOf(src)
    local st = standings(x.identifier)
    local dom = dominantKey()
    local enemy = false
    if club and club.key ~= dom and CLUB[club.key] and stanceOf(club.key) == 'enemy' then enemy = true end
    if dom and st[dom] and (st[dom].standing or 0) <= -40 then enemy = true end
    local allied, sides = {}, {}
    for id, v in pairs(st) do if v.allied then allied[id] = true end end
    for _, c in ipairs(C.Clubs) do if sidesWithDominant(c.id) then sides[c.id] = true end end
    return { club = club and club.key or nil, enemy = enemy, allied = allied, sides = sides, dominant = dom,
             dominantName = turf.kind == 'npc' and HOME.name or turf.name }
end)


-- ===========================================================================
-- CLUB POLITICS (2026-12-05)
--  * a club is in the dominant club's alliance (it, or stance ally/patched), in the
--    alliance against it (stance enemy), or NEUTRAL: in no alliance
--  * any club can have enemies of its own (feuds) - neutral ones too. A feud is not an alliance.
--  * allies go to each other's parties. EVERY club goes to a neutral club's party - they
--    respect that it's neutral - but enemies who see each other there sometimes fight.
--  * after a fight at its party, the neutral club decides: join the side that got jumped,
--    hold a grudge against whoever started it, or stay neutral.
-- ===========================================================================
local function sideOfClub(id)
    if id == dominantKey() then return 'dom' end
    local st = stanceOf(id)
    if st == 'ally' or st == 'patched' then return 'dom' end
    if st == 'enemy' then return 'against' end
    return nil
end
local function feudsOf(id) local wc = W.clubs[id] if not wc then return {} end wc.feuds = wc.feuds or {} return wc.feuds end
local function areEnemies(a, b)
    local sa, sb = sideOfClub(a), sideOfClub(b)
    if sa and sb and sa ~= sb then return true end
    return feudsOf(a)[b] == true or feudsOf(b)[a] == true
end
local function setFeud(a, b, on)
    if W.clubs[a] then feudsOf(a)[b] = on or nil end
    if W.clubs[b] then feudsOf(b)[a] = on or nil end
end
local function cname(id) local c = clubInfo(id) return c and c.name or id end

local function partyCheck()
    if not W or not turf then return end
    local t = now()
    if not t then return end
    W.partyFight = W.partyFight or {}
    local pd = GmcTime.PartyDay(t)
    for _, host in ipairs(C.Clubs) do
        local f = W.partyFight[host.id]
        local tonight = pd and GmcTime.IsPartyNight(host.night, t) and not W.wiped[host.id]
        -- once per party: will enemies clash at this neutral club's party?
        if tonight and not sideOfClub(host.id) and not (f and f.pd == pd) then
            local pairs_ = {}
            for i, a in ipairs(C.Clubs) do
                for j = i + 1, #C.Clubs do
                    local b = C.Clubs[j]
                    if a.id ~= host.id and b.id ~= host.id and not W.wiped[a.id] and not W.wiped[b.id] and areEnemies(a.id, b.id) then
                        pairs_[#pairs_ + 1] = { a.id, b.id }
                    end
                end
            end
            f = { pd = pd }
            if #pairs_ > 0 and math.random() < 0.4 then
                local pr = pairs_[math.random(#pairs_)]
                if math.random() < 0.5 then pr = { pr[2], pr[1] } end
                -- breaks out between 22:00 and 01:00
                f.a, f.b = pr[1], pr[2]
                f.at = pd * 1440 + 22 * 60 + math.random(0, 180)
            end
            W.partyFight[host.id] = f
            saveWorld()
        elseif f and f.a and not f.done and absMin(t) >= f.at and not f.told then
            f.told = true
            notifyAll(host.name, ('A fight broke out at the %s party: the %s jumped the %s.'):format(host.name, cname(f.a), cname(f.b)), 'warning')
            saveWorld()
        elseif f and f.a and not f.done and not tonight and f.told then
            -- the morning after: the neutral club decides
            f.done = true
            local r = math.random()
            local side = sideOfClub(f.b)
            if r < 0.3 and side then
                W.clubs[host.id].stance = side == 'dom' and 'ally' or 'enemy'
                notifyAll(host.name, ('After the fight at their party, the %s are done sitting on the fence: they joined %s.'):format(host.name,
                    side == 'dom' and ('the ' .. cname(dominantKey()) .. ' alliance') or 'the clubs against the ' .. cname(dominantKey())), 'warning')
            elseif r < 0.6 then
                setFeud(host.id, f.a, true)
                notifyAll(host.name, ('The %s stay neutral - but they won\'t forget the %s started trouble in their house.'):format(host.name, cname(f.a)), 'inform')
            else
                notifyAll(host.name, ('The %s sat down after the fight at their party. They\'re staying neutral.'):format(host.name), 'inform')
            end
            print(('[gmc_turf] party fight at %s: %s vs %s -> stance %s'):format(host.id, f.a, f.b, stanceOf(host.id)))
            saveWorld()
        end
    end
    -- now and then a new grudge between two clubs (once a game day)
    if (W.feudDay or 0) < t.abs then
        W.feudDay = t.abs
        if math.random() < 0.15 then
            local a, b = C.Clubs[math.random(#C.Clubs)].id, C.Clubs[math.random(#C.Clubs)].id
            if a ~= b and not areEnemies(a, b) and not W.wiped[a] and not W.wiped[b] then
                setFeud(a, b, true)
                notifyAll('Street', ('Bad blood: the %s and the %s are at each other\'s throats.'):format(cname(a), cname(b)), 'inform')
            end
        end
        saveWorld()
    end
end
CreateThread(function()
    while not W or not turf do Wait(1000) end
    while true do
        local ok, err = pcall(partyCheck)
        if not ok then print('[gmc_turf] partyCheck: ' .. tostring(err)) end
        Wait(20000)
    end
end)

lib.callback.register('gmc_turf:clubSides', function()
    local out = { dominant = turf and dominantKey() or nil, stance = {}, feuds = {}, fights = {}, gangs = {} }
    for _, c in ipairs(C.Clubs) do
        out.stance[c.id] = stanceOf(c.id)
        -- gangs that ride with this club come to its parties (2026-12-06)
        local okG, gl = pcall(function() return exports.gmc_gangs:GangAllies(c.id) end)
        out.gangs[c.id] = okG and gl or {}
        local fl = {}
        for k in pairs(feudsOf(c.id)) do fl[#fl + 1] = k end
        out.feuds[c.id] = fl
    end
    local t = now()
    local pd = t and GmcTime.PartyDay(t)
    for host, f in pairs(W.partyFight or {}) do
        if f.a and f.pd == pd and not f.done then out.fights[host] = { a = f.a, b = f.b, at = f.at } end
    end
    return out
end)

-- test: gmcfeud <a> <b> [off] | gmcfeud fight <host> <a> <b>  (fight starts in 1 game minute)
RegisterCommand('gmcfeud', function(src, a)
    if src ~= 0 then return end
    if a[1] == 'fight' and W.clubs[a[2] or ''] then
        local t = now()
        W.partyFight = W.partyFight or {}
        W.partyFight[a[2]] = { pd = GmcTime.PartyDay(t) or t.abs, a = a[3], b = a[4], at = absMin(t) + 1 }
        saveWorld() print('[gmc_turf] fight set: ' .. json.encode(W.partyFight[a[2]]))
    elseif W.clubs[a[1] or ''] and W.clubs[a[2] or ''] then
        setFeud(a[1], a[2], a[3] ~= 'off') saveWorld() print(('[gmc_turf] feud %s - %s: %s'):format(a[1], a[2], a[3] ~= 'off'))
    else
        for id in pairs(W.clubs) do print(('[gmc_turf] %s side=%s feuds=%s'):format(id, tostring(sideOfClub(id)), json.encode(feudsOf(id)))) end
    end
end, true)


-- USING YOUR STASH (2026-12-05): take a bag for yourself, or pull a gun out of it
local GUN_ITEM = { pistol = 'WEAPON_PISTOL', smg = 'WEAPON_MICROSMG' }
local lastUse = {}
lib.callback.register('gmc_turf:useStash', function(src, item)
    local x = xp(src)
    if not x or not PRODUCT[item] then return false end
    if lastUse[src] and os.clock() - lastUse[src] < 5 then return false, 'Easy. One at a time.' end
    if (stock(x.identifier)[item] or 0) < 1 then return false, ('You\'re out of %s.'):format(PRODUCT[item].label) end
    local gun = GUN_ITEM[item]
    if gun then
        if not exports.ox_inventory:CanCarryItem(src, gun, 1) then return false, 'You can\'t carry that.' end
        addStock(x.identifier, item, -1)
        exports.ox_inventory:AddItem(src, gun, 1, { registered = false })
        local ammo = item == 'smg' and 'ammo-45' or 'ammo-9' -- the micro SMG takes .45 (2026-12-06 fix)
        exports.ox_inventory:AddItem(src, ammo, 24)
        lastUse[src] = os.clock()
        return true, 'gun'
    end
    addStock(x.identifier, item, -1)
    lastUse[src] = os.clock()
    return true, 'drug'
end)

-- businesses you own (gmc_property) put product into your stash
exports('AddStock', function(identifier, item, n) if PRODUCT[item] then addStock(identifier, item, n) end end)
