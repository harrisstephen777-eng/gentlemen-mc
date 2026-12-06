-- gmc_arms server: checks you're at the counter, takes cash (then bank), hands it over
local ESX = exports['es_extended']:getSharedObject()
local GUN, AMMO, ARMOR = {}, {}, {}
for _, c in ipairs(Config.Catalog) do for _, it in ipairs(c.items) do GUN[it[1]] = it end end
for _, a in ipairs(Config.Ammo) do AMMO[a[1]] = a end
for i, a in ipairs(Config.Armor) do ARMOR[i] = a end

local function atStore(src)
    local p = GetEntityCoords(GetPlayerPed(src))
    for _, s in ipairs(Config.Stores) do if #(p - s) < Config.Range + 3.0 then return true end end
    return false
end
local function pay(x, price)
    if x.getMoney() >= price then x.removeMoney(price, 'Ammu-Nation') return true end
    if x.getAccount('bank').money >= price then x.removeAccountMoney('bank', price, 'Ammu-Nation') return true end
    return false
end

lib.callback.register('gmc_arms:buy', function(src, kind, id, n)
    local x = ESX.GetPlayerFromId(src)
    if not x or not atStore(src) then return false, 'You need to be at the counter.' end
    if kind == 'gun' then
        local g = GUN[id]
        if not g then return false, 'Not in stock.' end
        if exports.ox_inventory:Search(src, 'count', id) > 0 then return false, 'You already have one of those.' end
        if not exports.ox_inventory:CanCarryItem(src, id, 1) then return false, 'You can\'t carry it.' end
        if not pay(x, g[2]) then return false, ('That\'s $%d. You don\'t have it.'):format(g[2]) end
        exports.ox_inventory:AddItem(src, id, 1, { registered = x.getName() })
        if g[3] and (g[4] or 0) > 0 then exports.ox_inventory:AddItem(src, g[3], g[4]) end
        print(('[gmc_arms] %s bought %s for $%d'):format(x.getName(), id, g[2]))
        return true, g[2]
    elseif kind == 'ammo' then
        local a = AMMO[id]
        n = math.max(1, math.min(10, math.floor(tonumber(n) or 1)))
        if not a then return false, 'Not in stock.' end
        local count, price = a[3] * n, a[4] * n
        if not exports.ox_inventory:CanCarryItem(src, id, count) then return false, 'You can\'t carry that much.' end
        if not pay(x, price) then return false, ('That\'s $%d. You don\'t have it.'):format(price) end
        exports.ox_inventory:AddItem(src, id, count)
        return true, price, count
    elseif kind == 'armor' then
        local a = ARMOR[tonumber(id)]
        if not a then return false, 'Not in stock.' end
        if not pay(x, a.price) then return false, ('That\'s $%d. You don\'t have it.'):format(a.price) end
        return true, a.price, a.amount
    end
    return false, 'Huh?'
end)
