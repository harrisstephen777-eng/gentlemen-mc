local ESX = exports['es_extended']:getSharedObject()
local C = Config

-- Who holds the compound (saved in gmc_settings 'turf'):
--   { kind = 'npc', club, name, guards }  or
--   { kind = 'player', owner = identifier, clubKey, name, guards, pot, lastDay, nextRaid, warned }
local turf = nil
local war = nil          -- { src, kind = 'takeover' | 'raid', started }
local lastWarEnd = 0
local dealt = {}         -- identifier:club:partyDay:item -> true (one deal per party per product)

local PRODUCT, CLUB = {}, {}
for _, p in ipairs(C.Product) do PRODUCT[p.id] = p end
for _, c in ipairs(C.Clubs) do CLUB[c.id] = c end

local function now() return exports.gmc_time:GetTime() end
local function absMin(t) return t.abs * 1440 + t.hour * 60 + t.minute end
local function pos(src) return GetEntityCoords(GetPlayerPed(src)) end
local function notifyAll(title, text, kind)
    TriggerClientEvent('gmc_basics:notify', -1, { title = title, description = text, type = kind or 'inform', duration = 12000 })
end
local function notify(src, title, text, kind)
    TriggerClientEvent('gmc_basics:notify', src, { title = title, description = text, type = kind or 'inform', duration = 10000 })
end

local function npcTurf()
    return { kind = 'npc', club = C.Home.id, name = C.Home.name, guards = C.Takeover.defenders }
end

local function save()
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'turf', json.encode(turf) })
end

local function scheduleRaid()
    local t = now()
    local h = math.random(C.Raids.everyGameHours[1], C.Raids.everyGameHours[2])
    turf.nextRaid = absMin(t) + h * 60
    turf.warned = false
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_turf_stock (
        identifier VARCHAR(60) NOT NULL, item VARCHAR(20) NOT NULL, count INT NOT NULL DEFAULT 0,
        PRIMARY KEY (identifier, item))]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_turf_standing (
        identifier VARCHAR(60) NOT NULL, club_id VARCHAR(30) NOT NULL,
        standing INT NOT NULL DEFAULT 0, allied TINYINT NOT NULL DEFAULT 0,
        PRIMARY KEY (identifier, club_id))]])
    local saved = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'turf' })
    turf = saved and json.decode(saved) or npcTurf()
    if not saved then save() end
    print(('[gmc_turf] %s holds the compound'):format(turf.name))
end)

-- ------------------------------------------------------------------ players
local function xp(src) return ESX.GetPlayerFromId(src) end

-- your club: one you founded (Patch Maker), or the Gentlemen if you're patched in
local function clubOf(src)
    local xPlayer = xp(src)
    if not xPlayer then return nil end
    local id = xPlayer.identifier
    local ok, c = pcall(function() return exports.gmc_myclub:GetClub(id) end)
    if ok and c and c.name then return { key = 'own:' .. id, name = c.name } end
    local ok2, m = pcall(function() return exports.gmc_club:GetMember(id) end)
    if ok2 and m then return { key = 'gentlemen', name = 'Gentlemen MC' } end
    return nil
end

local function isMine(club) return turf and turf.kind == 'player' and club and club.key == turf.clubKey end

local function ensureStanding(identifier)
    for _, c in ipairs(C.Clubs) do
        MySQL.insert.await('INSERT IGNORE INTO gmc_turf_standing (identifier, club_id, standing, allied) VALUES (?, ?, ?, 0)',
            { identifier, c.id, c.id == 'gentlemen' and C.Alliance.startGentlemen or 0 })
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
    if not CLUB[clubId] then return end
    ensureStanding(identifier)
    MySQL.update.await('UPDATE gmc_turf_standing SET standing = LEAST(100, GREATEST(-100, standing + ?)) WHERE identifier = ? AND club_id = ?',
        { n, identifier, clubId })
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
        if #(p - c.coords) < 60.0 and GmcTime.IsPartyNight(c.night, t) then return c, GmcTime.PartyDay(t) end
    end
end

-- clubs that are not on your side when you hold the compound
local function coalitionFor(identifier, ownKey)
    local st = standings(identifier)
    local against, allies = {}, {}
    for _, c in ipairs(C.Clubs) do
        if not (ownKey == 'gentlemen' and c.id == 'gentlemen') then
            if st[c.id] and st[c.id].allied then allies[#allies + 1] = c.name else against[#against + 1] = c.name end
        end
    end
    return against, allies
end

-- ------------------------------------------------------------------ state for the phone / client
lib.callback.register('gmc_turf:state', function(src)
    local xPlayer = xp(src)
    if not xPlayer or not turf then return false end
    local club = clubOf(src)
    local mine = isMine(club)
    local t = now()
    local against, allies = coalitionFor(xPlayer.identifier, club and club.key)
    return {
        dominant = turf.name, npc = turf.kind == 'npc', mine = mine,
        club = club and club.name or false, clubKey = club and club.key or false,
        guards = turf.guards, maxGuards = C.Guards.max,
        pot = mine and (turf.pot or 0) or 0,
        raidIn = mine and turf.nextRaid and math.max(0, turf.nextRaid - absMin(t)) or false,
        stock = stock(xPlayer.identifier), standing = standings(xPlayer.identifier),
        against = against, allies = allies,
        war = war and war.kind or false, myWar = war and war.src == src or false,
    }
end)

-- ------------------------------------------------------------------ the quartermaster
local function atQuartermaster(src) return #(pos(src) - C.Compound.quartermaster.xyz) < 8.0 end
local function priceFor(src, base) return isMine(clubOf(src)) and math.floor(base * (1 - C.OwnerDiscount)) or base end

lib.callback.register('gmc_turf:buy', function(src, item, qty)
    local xPlayer = xp(src)
    local p = PRODUCT[item]
    qty = math.floor(tonumber(qty) or 0)
    if not xPlayer or not p or qty < 1 or qty > 50 then return false, 'Huh?' end
    if not atQuartermaster(src) then return false, 'Talk to the quartermaster.' end
    if war then return false, 'Not now - there\'s a war on.' end
    local total = priceFor(src, p.buy) * qty
    if not pay(src, xPlayer, total) then return false, ('That\'s $%d. Dirty money or cash.'):format(total) end
    addStock(xPlayer.identifier, item, qty)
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

lib.callback.register('gmc_turf:hire', function(src)
    local xPlayer = xp(src)
    if not xPlayer or not isMine(clubOf(src)) then return false, 'You don\'t run this place.' end
    if not atQuartermaster(src) then return false, 'Talk to the quartermaster.' end
    if turf.guards >= C.Guards.max then return false, 'The compound has all the guards it can use.' end
    if not pay(src, xPlayer, C.Guards.hire) then return false, ('A guard costs $%d.'):format(C.Guards.hire) end
    turf.guards = turf.guards + 1
    save()
    return true, ('Hired. %d guards on the compound now.'):format(turf.guards)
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

-- ------------------------------------------------------------------ selling
lib.callback.register('gmc_turf:streetSell', function(src, item)
    local xPlayer = xp(src)
    local p = PRODUCT[item]
    if not xPlayer or not p then return { result = 'none' } end
    local have = stock(xPlayer.identifier)[item] or 0
    if have < 1 then return { result = 'none' } end
    local club = partyHere(src) -- at a club party: these are bikers, not cops
    if math.random() < (club and 0.15 or C.RefuseChance) then return { result = 'refuse' } end
    if not club and math.random() < p.undercover then
        addStock(xPlayer.identifier, item, -have)
        print(('[gmc_turf] %s sold to an undercover cop (%s), lost %d'):format(GetPlayerName(src), item, have))
        return { result = 'undercover', lost = have, label = p.label }
    end
    local qty = math.random(1, math.min(C.MaxPerSale, have))
    local each = club and p.mc or math.random(p.street[1], p.street[2])
    local t = now()
    if not club and (t.hour >= 20 or t.hour < 5) then each = math.floor(each * 1.15) end -- night pays more
    local total = each * qty
    addStock(xPlayer.identifier, item, -qty)
    exports.ox_inventory:AddItem(src, 'black_money', total)
    if club then addStanding(xPlayer.identifier, club.id, 1) end
    return { result = 'sold', qty = qty, total = total, label = p.label, unit = p.unit, club = club and club.name }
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
    return true, ('%s took %d %s%s of %s: $%d dirty money. They like doing business with you.'):format(c.name, qty, p.unit, qty == 1 and '' or 's', p.label, total)
end)

lib.callback.register('gmc_turf:propose', function(src, clubId)
    local xPlayer = xp(src)
    local c = CLUB[clubId]
    if not xPlayer or not c then return false, 'Huh?' end
    local club = clubOf(src)
    if not club then return false, 'You need a club behind you before anyone allies with you.' end
    if club.key == 'gentlemen' and clubId == 'gentlemen' then return false, 'That\'s your own club.' end
    local here = partyHere(src)
    if not here or here.id ~= clubId then return false, ('Ask their leader in person - at a %s party.'):format(c.name) end
    local st = standings(xPlayer.identifier)[clubId]
    if st.allied then return false, ('%s already rides with you.'):format(c.name) end
    if st.standing < C.Alliance.need then
        return false, ('"We don\'t know you well enough." (Standing %d of %d - come to their parties and do business with them.)'):format(st.standing, C.Alliance.need)
    end
    MySQL.update.await('UPDATE gmc_turf_standing SET allied = 1 WHERE identifier = ? AND club_id = ?', { xPlayer.identifier, clubId })
    print(('[gmc_turf] %s allied with %s'):format(GetPlayerName(src), c.name))
    return true, ('%s shakes on it. They ride with %s now - they\'ll help you take and hold the compound.'):format(c.name, club.name)
end)

-- ------------------------------------------------------------------ war
lib.callback.register('gmc_turf:startWar', function(src)
    local xPlayer = xp(src)
    if not xPlayer or not turf then return false, 'Not now.' end
    local club = clubOf(src)
    if not club then return false, 'You can\'t take a compound alone. Start a club (the Patch Maker) or get patched into one.' end
    if isMine(club) then return false, 'It\'s already yours.' end
    if #(pos(src) - C.Compound.gate) > C.Compound.gateRadius + 5.0 then return false, 'Get inside the compound.' end
    if war then return false, 'There\'s already a fight going on here.' end
    if os.time() - lastWarEnd < C.Takeover.cooldownSec then return false, 'They\'re on high alert after the last fight. Give it a few minutes.' end
    local _, allies = coalitionFor(xPlayer.identifier, club.key)
    war = { src = src, kind = 'takeover', started = os.time() }
    local defenders = turf.kind == 'npc' and C.Takeover.defenders or math.max(3, turf.guards)
    print(('[gmc_turf] %s (%s) declared war on %s'):format(GetPlayerName(src), club.name, turf.name))
    notifyAll(C.Compound.label, ('%s is hitting the %s compound!'):format(club.name, turf.name), 'warning')
    return true, { defenders = defenders, allies = allies, dominant = turf.name }
end)

local function lose(reason)
    local was = turf.name
    turf = npcTurf()
    save()
    notifyAll(C.Compound.label, ('%s lost the compound (%s). %s run the city again.'):format(was, reason, turf.name), 'error')
end

lib.callback.register('gmc_turf:warResult', function(src, won, guardsLeft)
    if not war or war.src ~= src then return false end
    local w = war
    war, lastWarEnd = nil, os.time()
    local xPlayer = xp(src)
    if w.kind == 'takeover' then
        if not won or os.time() - w.started < 20 then return false end
        local club = clubOf(src)
        if not club or not xPlayer then return false end
        local was = turf.name
        turf = { kind = 'player', owner = xPlayer.identifier, clubKey = club.key, name = club.name,
            guards = C.Guards.start, pot = 0, lastDay = now().abs }
        scheduleRaid()
        save()
        notifyAll(C.Compound.label, ('%s took the compound from %s. They run the city now.'):format(club.name, was), 'success')
        print(('[gmc_turf] %s took the compound for %s'):format(GetPlayerName(src), club.name))
        return true
    else -- raid
        if won then
            turf.guards = math.max(1, math.min(turf.guards, tonumber(guardsLeft) or turf.guards))
            scheduleRaid()
            save()
            notifyAll(C.Compound.label, ('%s held the compound against the raid.'):format(turf.name), 'success')
            return true
        end
        lose('overrun in a raid')
        return false
    end
end)

AddEventHandler('playerDropped', function()
    if war and war.src == source then war, lastWarEnd = nil, os.time() end
end)

-- ------------------------------------------------------------------ the daily cut and raids
CreateThread(function()
    while true do
        Wait(15000)
        if turf and turf.kind == 'player' and not war then
            local t = now()
            local m = absMin(t)
            local owner = ESX.GetPlayerFromIdentifier(turf.owner)
            local ownerSrc = owner and owner.source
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
                    notify(ownerSrc, C.Compound.label, ('Word on the street: %s are riding on your compound in about %d hours. Get there, hire guards, call your allies.')
                        :format(#against > 0 and table.concat(against, ', ') or 'a crew', C.Raids.warnGameHours), 'error')
                end
            end
            if m >= turf.nextRaid then
                local against, allies = coalitionFor(turf.owner, turf.clubKey)
                local raiders = math.min(C.Raids.maxRaiders, C.Raids.baseRaiders + C.Raids.raidersPerClub * #against)
                if ownerSrc and #(pos(ownerSrc) - C.Compound.center) < 200.0 then
                    war = { src = ownerSrc, kind = 'raid', started = os.time() }
                    TriggerClientEvent('gmc_turf:raid', ownerSrc, { raiders = raiders, guards = turf.guards, allies = allies, against = against })
                    print(('[gmc_turf] raid on %s: %d raiders, owner is there'):format(turf.name, raiders))
                else
                    -- the guards and allies fight it out without you
                    local defense = turf.guards + 2 * #allies
                    local roll = math.random()
                    print(('[gmc_turf] raid on %s while the owner is away: defense %d vs %d raiders'):format(turf.name, defense, raiders))
                    if roll < defense / (defense + raiders) then
                        turf.guards = math.max(1, turf.guards - math.random(1, 2))
                        scheduleRaid()
                        if ownerSrc then notify(ownerSrc, C.Compound.label, ('Your guards held the compound against a raid while you were away. %d guards left - hire more.'):format(turf.guards), 'success') end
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

-- server console only (testing): gmcturf raid | reset
RegisterCommand('gmcturf', function(src, args)
    if src ~= 0 then return end
    if args[1] == 'raid' and turf.kind == 'player' then turf.nextRaid = absMin(now()) turf.warned = true print('[gmc_turf] raid now')
    elseif args[1] == 'reset' then turf = npcTurf() save() print('[gmc_turf] reset to ' .. turf.name)
    else print(('[gmc_turf] %s'):format(json.encode(turf))) end
end, true)
