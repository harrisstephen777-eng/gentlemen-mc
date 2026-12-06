-- Clubhouses & businesses: who owns what, where the doors are (measured in game), production.
local ESX = exports['es_extended']:getSharedObject()
local PLACE, INDEX, KEYS = {}, {}, {}
-- the door a listing uses: its own, or its building's (listings in one tower share a door)
local function keyOf(p) return p.building and ('b_' .. p.building) or p.id end
for i, p in ipairs(Config.Places) do PLACE[p.id] = p INDEX[p.id] = i KEYS[keyOf(p)] = true end
local owner = {}   -- placeId -> { identifier, collected = game day }
local doors = {}   -- door key -> { x, y, z, h } (measured in game)
local function doorOf(p)
    if p.fixedDoor then return { x = p.fixedDoor.x, y = p.fixedDoor.y, z = p.fixedDoor.z, h = p.fixedDoor.w } end
    return doors[keyOf(p)]
end
local inside = {}  -- src -> placeId

local function xp(src) return ESX.GetPlayerFromId(src) end
local function today() return GlobalState.gmcTime and GlobalState.gmcTime.abs or 0 end
local function publish() GlobalState.gmcPlaceDoors = doors end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_places (
        place_id VARCHAR(40) NOT NULL PRIMARY KEY,
        door TEXT NULL,
        owner VARCHAR(60) NULL,
        collected INT NULL
    )]])
    for _, r in ipairs(MySQL.query.await('SELECT * FROM gmc_places') or {}) do
        if KEYS[r.place_id] and r.door then doors[r.place_id] = json.decode(r.door) end
        if PLACE[r.place_id] and r.owner then owner[r.place_id] = { identifier = r.owner, collected = r.collected or today() } end
    end
    for _, p in ipairs(Config.Places) do
        if p.kind ~= 'venue' then
            exports.ox_inventory:RegisterStash('gmc_place_' .. p.id, p.label .. ' - Stash', Config.Stash.slots, Config.Stash.weight, true)
        end
    end
    publish()
    local n = 0 for _ in pairs(doors) do n = n + 1 end
    print(('[gmc_places] ready: %d listings, %d buildings measured'):format(#Config.Places, n))
end)

-- a row per listing (owner) and per door key (door); for a listing with its own door they're the same row
local function save(id)
    local o = owner[id]
    MySQL.query.await([[INSERT INTO gmc_places (place_id, door, owner, collected) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE door = VALUES(door), owner = VALUES(owner), collected = VALUES(collected)]],
        { id, doors[id] and json.encode(doors[id]) or nil, o and o.identifier or nil, o and o.collected or nil })
end

-- a client measured a building for a listing
RegisterNetEvent('gmc_places:measured', function(id, door)
    local src = source
    if not KEYS[id] or doors[id] or type(door) ~= 'table' or not door.x then return end
    local d = vector3(door.x + 0.0, door.y + 0.0, door.z + 0.0)
    if #(GetEntityCoords(GetPlayerPed(src)) - d) > 300.0 then return end
    for oid, o in pairs(doors) do
        if #(vector3(o.x, o.y, o.z) - d) < 40.0 then print(('[gmc_places] %s too close to %s, ignored'):format(id, oid)) return end
    end
    doors[id] = { x = door.x, y = door.y, z = door.z, h = door.h or 0.0 }
    save(id)
    publish()
    print(('[gmc_places] %s: building measured, door %.1f %.1f %.1f h%.0f'):format(id, door.x, door.y, door.z, door.h or 0))
    for pid, p in pairs(PLACE) do
        local o = owner[pid]
        if o and keyOf(p) == id then
            local x = ESX.GetPlayerFromIdentifier(o.identifier)
            if x then TriggerClientEvent('gmc_basics:notify', x.source, { title = p.label, description = 'Your building is on the map now.', type = 'success', duration = 9000 }) end
        end
    end
end)

local function describe(p)
    if p.kind == 'clubhouse' then return 'Biker clubhouse: bar, lounge, your members hang out there. Stash inside, garage at the door.' end
    if p.kind == 'home' then return 'Home: a bed (sleep heals you), a stash, and your garage at the street door.' end
    if p.kind == 'venue' then return 'Open to everybody.' end
    local b = Config.Biz[p.biz] or {}
    local make = b.product and ('%d %s every game day (into your product stash)'):format(b.perDay, b.label)
        or ('$%s %s every game day'):format(b.money or 0, b.label and b.label:lower() or 'dirty money')
    local extra = b.papers and ' The chop shop papers your stolen rides 75%% off.' or ''
    local rooms = p.rooms and #p.rooms > 0 and (' Includes ' .. p.rooms[1].label:lower() .. '.') or ''
    return ('Business: makes %s. Collect it inside.%s%s'):format(make, extra, rooms)
end

lib.callback.register('gmc_places:list', function(src)
    local x = xp(src)
    local out = {}
    for _, p in ipairs(Config.Places) do
        local o = owner[p.id]
        out[#out + 1] = { id = p.id, label = p.label, kind = p.kind, biz = p.biz, price = p.price, venue = p.venue,
            centre = p.centre or p.anchor or p.area, door = doorOf(p), desc = describe(p), mine = o and x and o.identifier == x.identifier or false, taken = o ~= nil }
    end
    return out
end)

lib.callback.register('gmc_places:buy', function(src, id)
    local x = xp(src)
    local p = PLACE[id]
    if not x or not p or p.kind == 'venue' or not p.price then return false, 'Not for sale.' end
    if owner[id] then return false, owner[id].identifier == x.identifier and 'It\'s already yours.' or 'Somebody already bought it.' end
    if x.getAccount('bank').money < p.price then return false, ('You need $%d in the bank.'):format(p.price) end
    x.removeAccountMoney('bank', p.price, 'Bought ' .. p.label)
    owner[id] = { identifier = x.identifier, collected = today() }
    save(id)
    print(('[gmc_places] %s bought %s for $%d'):format(GetPlayerName(src), id, p.price))
    return true
end)

lib.callback.register('gmc_places:enter', function(src, id)
    local x = xp(src)
    local p = PLACE[id]
    local d, o = p and doorOf(p), owner[id]
    if not x or not p or not d then return false end
    if #(GetEntityCoords(GetPlayerPed(src)) - vector3(d.x, d.y, d.z)) > 8.0 then return false end
    inside[src] = id
    -- venues are open to everybody (the shared world); what you own is your own private copy
    if p.kind == 'venue' then return true end
    if not o or o.identifier ~= x.identifier then inside[src] = nil return false end
    SetPlayerRoutingBucket(src, Config.BucketBase + INDEX[id])
    return true
end)

lib.callback.register('gmc_places:leave', function(src)
    local id = inside[src]
    inside[src] = nil
    SetPlayerRoutingBucket(src, 0)
    return id and PLACE[id] and doorOf(PLACE[id]) or nil
end)

-- businesses: what has piled up since you last collected
local function pending(id)
    local p, o = PLACE[id], owner[id]
    if not p or not o or p.kind ~= 'business' then return 0 end
    return math.min(Config.MaxDays, math.max(0, today() - (o.collected or today())))
end
lib.callback.register('gmc_places:pending', function(src, id)
    local x = xp(src)
    local o = owner[id]
    if not x or not o or o.identifier ~= x.identifier then return 0 end
    return pending(id)
end)
lib.callback.register('gmc_places:collect', function(src, id)
    local x = xp(src)
    local p, o = PLACE[id], owner[id]
    if not x or not p or not o or o.identifier ~= x.identifier or inside[src] ~= id then return false, 'Not here.' end
    local days = pending(id)
    if days < 1 then return false, 'Nothing ready yet - come back tomorrow (game day).' end
    local b = Config.Biz[p.biz]
    o.collected = today()
    save(id)
    if b.product then
        local n = b.perDay * days
        exports.gmc_turf:AddStock(x.identifier, b.product, n)
        return true, ('Collected %d x %s (%d day%s of work). It\'s in your product stash.'):format(n, b.label, days, days == 1 and '' or 's')
    end
    local cash = b.money * days
    exports.ox_inventory:AddItem(src, 'black_money', cash)
    return true, ('Collected $%d in %s (%d day%s of work).'):format(cash, b.label:lower(), days, days == 1 and '' or 's')
end)

AddEventHandler('playerDropped', function() inside[source] = nil end)

-- other resources: is this player at the door of a place they own? (garages) / do they own a business?
exports('OwnedDoorNear', function(identifier, pos, r)
    for id, o in pairs(owner) do
        local d = PLACE[id] and doorOf(PLACE[id])
        if o.identifier == identifier and d and #(pos - vector3(d.x, d.y, d.z)) < (r or 25.0) then return vector3(d.x, d.y, d.z) end
    end
end)
exports('OwnsBiz', function(identifier, biz)
    for id, o in pairs(owner) do if o.identifier == identifier and PLACE[id].biz == biz then return true end end
    return false
end)

-- console: gmcplacereset <id> - forget a measured building (re-measured on the next visit)
RegisterCommand('gmcplacereset', function(src, a)
    if a[1] and PLACE[a[1]] then a[1] = keyOf(PLACE[a[1]]) end
    if src ~= 0 or not a[1] or not KEYS[a[1]] then print('usage: gmcplacereset <place id>') return end
    doors[a[1]] = nil
    save(a[1])
    publish()
    print('[gmc_places] door cleared for ' .. a[1])
end, true)

-- house money: games and drinks at the venues (cash only)
lib.callback.register('gmc_places:pay', function(src, amount, why)
    local x = xp(src)
    amount = math.floor(tonumber(amount) or 0)
    if not x or amount < 1 or amount > 1000 or not inside[src] then return false end
    if x.getAccount('money').money < amount then return false end
    x.removeAccountMoney('money', amount, tostring(why or 'Venue'))
    return true
end)
-- the house pays out: rolled HERE, never trusted from the client
lib.callback.register('gmc_places:gamble', function(src, game, bet, pick)
    local x = xp(src)
    bet = math.floor(tonumber(bet) or 0)
    local p = PLACE[inside[src] or '']
    if not x or not p or p.venue ~= 'casino' or (bet ~= 10 and bet ~= 50 and bet ~= 100 and bet ~= 500) then return false, 'No.' end
    if x.getAccount('money').money < bet then return false, ("You don't have $%d on you."):format(bet) end
    x.removeAccountMoney('money', bet, 'Casino')
    if game == 'slots' then
        local SYM = { 'Cherry', 'Cherry', 'Cherry', 'Lemon', 'Lemon', 'Bell', 'Bell', 'Bar', 'Seven', 'Diamond' }
        local r = { SYM[math.random(#SYM)], SYM[math.random(#SYM)], SYM[math.random(#SYM)] }
        local mult = 0
        if r[1] == r[2] and r[2] == r[3] then
            mult = ({ Cherry = 4, Lemon = 6, Bell = 10, Bar = 20, Seven = 40, Diamond = 100 })[r[1]]
        elseif r[1] == r[2] or r[2] == r[3] or r[1] == r[3] then mult = 1.5 end
        local win = math.floor(bet * mult)
        if win > 0 then x.addAccountMoney('money', win, 'Casino win') end
        return true, { reels = r, win = win }
    elseif game == 'roulette' then
        local n = math.random(0, 36)
        local REDS = { [1]=1,[3]=1,[5]=1,[7]=1,[9]=1,[12]=1,[14]=1,[16]=1,[18]=1,[19]=1,[21]=1,[23]=1,[25]=1,[27]=1,[30]=1,[32]=1,[34]=1,[36]=1 }
        local colour = n == 0 and 'green' or (REDS[n] and 'red' or 'black')
        local win = 0
        if (pick == 'red' or pick == 'black') and pick == colour then win = bet * 2 end
        if pick == 'green' and n == 0 then win = bet * 36 end
        if win > 0 then x.addAccountMoney('money', win, 'Casino win') end
        return true, { number = n, colour = colour, win = win }
    end
    x.addAccountMoney('money', bet, 'Casino refund')
    return false, 'Pick a game.'
end)

-- console: gmcplacecheck - every interior point and room, checked in the game (read-only)
RegisterCommand('gmcplacecheck', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_places:check', -1)
end, true)

-- (2026-12-06) gmc_myclub: a clubhouse the club is voting on
exports('PlaceInfo', function(id)
    local p = PLACE[id]
    if not p then return nil end
    return { id = id, label = p.label, kind = p.kind, price = p.price, zone = p.zone, door = doorOf(p), taken = owner[id] ~= nil, centre = p.centre }
end)
