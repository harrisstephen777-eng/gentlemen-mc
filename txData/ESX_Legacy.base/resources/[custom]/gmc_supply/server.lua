local ESX = exports['es_extended']:getSharedObject()
local C = Config

-- identifier -> { item, label, qty, method, spot, readyAt, expires, status = 'waiting' | 'ready' | 'picked', role, ambush }
local orders = {}

local PRODUCTS = {
    weed = { label = 'Weed', unit = 'bag', buy = 40 }, meth = { label = 'Meth', unit = 'bag', buy = 100 },
    coke = { label = 'Coke', unit = 'bag', buy = 150 }, pistol = { label = 'Pistols', unit = 'gun', buy = 1500 },
    smg = { label = 'SMGs', unit = 'gun', buy = 4000 },
}
local ORDER = { 'weed', 'meth', 'coke', 'pistol', 'smg' }

local function now() return exports.gmc_time:GetTime() end
local function absMin(t) return t.abs * 1440 + t.hour * 60 + t.minute end
local function xp(src) return ESX.GetPlayerFromId(src) end
local function pos(src) return GetEntityCoords(GetPlayerPed(src)) end
local function notify(src, text, kind)
    TriggerClientEvent('gmc_basics:notify', src, { title = 'Cartel shipment', description = text, type = kind or 'inform', duration = 12000 })
end
local function save()
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'supply_orders', json.encode(orders) })
end

MySQL.ready(function()
    local saved = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'supply_orders' })
    orders = saved and json.decode(saved) or {}
    local n = 0 for _ in pairs(orders) do n = n + 1 end
    print(('[gmc_supply] ready, %d shipments in progress'):format(n))
end)

local function role(src) return exports.gmc_turf:SupplyRole(src) end

local function spotOf(o)
    local m = C.Methods[o.method]
    return m and m.spots[o.spot]
end
local function spotCoords(o)
    local s = spotOf(o)
    if not s then return nil end
    if o.method == 'water' then return s.drop end
    return vector3(s.x, s.y, s.z)
end

local function view(o)
    if not o then return false end
    local t = now()
    return {
        item = o.item, label = o.label, qty = o.qty, method = o.method, methodLabel = C.Methods[o.method].label,
        text = C.Methods[o.method].text, spot = o.spot, status = o.status, ambush = o.ambush,
        readyIn = o.status == 'waiting' and math.max(0, o.readyAt - absMin(t)) or 0,
        leftMin = o.status == 'ready' and math.max(0, o.expires - absMin(t)) or nil,
    }
end

local function newOrder(identifier, item, qty, who)
    local methods = { 'dock', 'plane', 'water', 'container' }
    local method = methods[math.random(#methods)]
    local t = now()
    local o = {
        item = item, label = PRODUCTS[item].label, qty = qty, method = method,
        spot = math.random(#C.Methods[method].spots),
        readyAt = absMin(t) + math.random(C.Cartel.waitGameHours[1], C.Cartel.waitGameHours[2]) * 60,
        status = 'waiting', role = who, ambush = math.random() < C.Cartel.ambushChance,
    }
    orders[identifier] = o
    save()
    return o
end

lib.callback.register('gmc_supply:info', function(src)
    local x = xp(src)
    if not x then return false end
    local r, dominant = role(src)
    local prices = {}
    for _, id in ipairs(ORDER) do prices[id] = math.floor(PRODUCTS[id].buy * C.Cartel.costFactor) end
    return { role = r or false, dominant = dominant, order = view(orders[x.identifier]), prices = prices, shelf = exports.gmc_turf:Shelf() }
end)

-- the president of the dominant club orders what the compound needs
lib.callback.register('gmc_supply:order', function(src, item, qty)
    local x = xp(src)
    local p = PRODUCTS[item]
    qty = math.floor(tonumber(qty) or 0)
    if not x or not p or qty < 1 or qty > 100 then return false, 'Huh?' end
    if role(src) ~= 'owner' then return false, 'Only the club that holds the compound deals with the cartel.' end
    if orders[x.identifier] then return false, 'One shipment at a time. Finish the one you have.' end
    local cost = math.floor(p.buy * C.Cartel.costFactor) * qty
    local dirty = exports.ox_inventory:GetItemCount(src, 'black_money') or 0
    local cash = x.getAccount('money').money
    if dirty + cash < cost then return false, ('%s wants $%d up front. Dirty money or cash.'):format(C.Cartel.name, cost) end
    local fromDirty = math.min(dirty, cost)
    if fromDirty > 0 then exports.ox_inventory:RemoveItem(src, 'black_money', fromDirty) end
    if cost - fromDirty > 0 then x.removeAccountMoney('money', cost - fromDirty, 'Cartel order') end
    local o = newOrder(x.identifier, item, qty, 'owner')
    print(('[gmc_supply] %s ordered %d %s ($%d), %s'):format(GetPlayerName(src), qty, item, cost, o.method))
    return true, ('Paid $%d. %s will send %d %s%s of %s up from %s. They\'ll call when it\'s ready - delivery is their choice.')
        :format(cost, C.Cartel.name, qty, p.unit, qty == 1 and '' or 's', p.label, C.Cartel.city)
end)

-- a member of the dominant club takes a run for the club (the club pays)
lib.callback.register('gmc_supply:job', function(src)
    local x = xp(src)
    if not x then return false, 'Huh?' end
    if role(src) ~= 'member' and role(src) ~= 'owner' then return false, 'Only the dominant club\'s members run product.' end
    if orders[x.identifier] then return false, 'Finish the run you have first.' end
    -- whatever the shelf is lowest on
    local shelf = exports.gmc_turf:Shelf()
    local item, low = 'weed', math.huge
    for _, id in ipairs(ORDER) do
        local frac = (shelf[id] or 0) / (id == 'smg' and 15 or (id == 'pistol' and 30 or 200))
        if frac < low then item, low = id, frac end
    end
    local qty = (item == 'pistol' or item == 'smg') and math.random(4, 10) or math.random(3, 8) * 10
    local o = newOrder(x.identifier, item, qty, 'member')
    return true, ('The quartermaster needs %d %s%s of %s. %s will call when it\'s ready.'):format(qty, PRODUCTS[item].unit, qty == 1 and '' or 's', PRODUCTS[item].label, C.Cartel.name)
end)

lib.callback.register('gmc_supply:pickup', function(src)
    local x = xp(src)
    local o = x and orders[x.identifier]
    if not o or o.status ~= 'ready' then return false, 'Nothing to pick up.' end
    local at = spotCoords(o)
    if not at or #(pos(src) - at) > (o.method == 'water' and 40.0 or 25.0) then return false, 'Get to the drop.' end
    o.status = 'picked'
    save()
    return true
end)

lib.callback.register('gmc_supply:deliver', function(src)
    local x = xp(src)
    local o = x and orders[x.identifier]
    if not o or o.status ~= 'picked' then return false, 'You have nothing to deliver.' end
    if #(pos(src) - vector3(-455.0, -1705.0, 18.8)) > 40.0 then return false, 'Bring it to the compound.' end
    orders[x.identifier] = nil
    save()
    local put = exports.gmc_turf:AddShelf(o.item, o.qty)
    local p = PRODUCTS[o.item]
    local msg = ('%d %s%s of %s are on the compound shelf.'):format(put, p.unit, put == 1 and '' or 's', p.label)
    if put < o.qty then msg = msg .. (' The shelf was full - %d went to waste.'):format(o.qty - put) end
    if o.role == 'member' then
        local cut = math.floor(o.qty * p.buy * C.Cartel.memberCut)
        exports.ox_inventory:AddItem(src, 'black_money', cut)
        pcall(function() exports.gmc_club:AddRep(x.identifier, C.Cartel.memberRep) end)
        pcall(function() exports.gmc_turf:AddStanding(x.identifier, 'grim_wardens', 5) end)
        msg = msg .. (' Your cut: $%d dirty money.'):format(cut)
    end
    print(('[gmc_supply] %s delivered %d %s'):format(GetPlayerName(src), o.qty, o.item))
    return true, msg
end)

lib.callback.register('gmc_supply:lost', function(src, why)
    local x = xp(src)
    local o = x and orders[x.identifier]
    if not o then return false end
    orders[x.identifier] = nil
    save()
    return true
end)

-- the cartel calls when it's ready; unpicked drops are gone after a while
CreateThread(function()
    while true do
        Wait(15000)
        local t = now()
        if t then
            local m = absMin(t)
            local changed = false
            for identifier, o in pairs(orders) do
                local who = ESX.GetPlayerFromIdentifier(identifier)
                if o.status == 'waiting' and m >= o.readyAt then
                    o.status = 'ready'
                    o.expires = m + C.PickupWindowHours * 60
                    changed = true
                    if who then
                        notify(who.source, ('%s calls: "It\'s there." %s. It\'s on your map - you have %d hours.'):format(C.Cartel.name, C.Methods[o.method].label, C.PickupWindowHours), 'success')
                        TriggerClientEvent('gmc_supply:update', who.source, view(o))
                    end
                elseif o.status == 'ready' and o.expires and m >= o.expires then
                    orders[identifier] = nil
                    changed = true
                    if who then
                        notify(who.source, 'Nobody came for the drop. The cartel pulled it - that shipment is gone.', 'error')
                        TriggerClientEvent('gmc_supply:update', who.source, false)
                    end
                end
            end
            if changed then save() end
        end
    end
end)

-- server console (testing): gmcsupply ready | clear
RegisterCommand('gmcsupply', function(src, args)
    if src ~= 0 then return end
    for identifier, o in pairs(orders) do
        if args[1] == 'ready' then o.readyAt = 0
        elseif args[1] == 'clear' then orders[identifier] = nil end
        if args[1] == 'method' and args[2] and C.Methods[args[2]] then o.method = args[2] o.spot = tonumber(args[3]) or 1 o.status = 'waiting' o.readyAt = 0 end
    end
    save()
    print('[gmc_supply] ' .. json.encode(orders))
end, true)
