local ESX = exports['es_extended']:getSharedObject()

-- Throw an item away (trash can or dumpster)
lib.callback.register('gmc_interact:discard', function(src, name, count, slot)
    if type(name) ~= 'string' or Config.KeepItems[name] then return false, 'You can\'t throw that away.' end
    count = math.floor(tonumber(count) or 0)
    if count < 1 then return false end
    local have = exports.ox_inventory:GetItemCount(src, name, nil, true) or 0
    if have < count then return false, 'You don\'t have that many.' end
    local ok = exports.ox_inventory:RemoveItem(src, name, count, nil, tonumber(slot))
    if not ok then ok = exports.ox_inventory:RemoveItem(src, name, count) end
    return ok and true or false
end)

-- Dig through a dumpster
local dumpsterUsed, playerUsed = {}, {}

lib.callback.register('gmc_interact:dig', function(src, at)
    local now = os.time()
    if playerUsed[src] and now - playerUsed[src] < Config.Dig.playerCooldown then
        return false, 'You just did that. Give it a minute.'
    end
    if type(at) ~= 'table' or not at.x then return false end
    local p = GetEntityCoords(GetPlayerPed(src))
    if #(p - vector3(at.x, at.y, at.z)) > 6.0 then return false, 'Too far away.' end
    local key = ('%d:%d'):format(math.floor(at.x), math.floor(at.y))
    playerUsed[src] = now
    if dumpsterUsed[key] and now - dumpsterUsed[key] < Config.Dig.dumpsterCooldown then
        return true, 'Already picked clean. Try another one later.', 'inform'
    end
    dumpsterUsed[key] = now
    local roll, sum = math.random(100), 0
    for _, l in ipairs(Config.Dig.loot) do
        sum = sum + l.chance
        if roll <= sum then
            if l.cash then
                local amt = math.random(l.cash[1], l.cash[2])
                local xPlayer = ESX.GetPlayerFromId(src)
                if xPlayer then xPlayer.addAccountMoney('money', amt, 'Found in a dumpster') end
                return true, l.text:format(amt), 'success'
            elseif l.item then
                if exports.ox_inventory:CanCarryItem(src, l.item, l.count) then
                    exports.ox_inventory:AddItem(src, l.item, l.count)
                    return true, l.text, 'success'
                end
                return true, 'Found something, but your pockets are full.', 'inform'
            end
        end
    end
    local n = Config.Dig.nothing
    return true, n[math.random(#n)], 'inform'
end)

AddEventHandler('playerDropped', function() playerUsed[source] = nil end)

-- Vending machines (cash)
lib.callback.register('gmc_interact:vend', function(src, id)
    local v = Config.Vending[id]
    local xPlayer = ESX.GetPlayerFromId(src)
    if not v or not xPlayer then return false, 'Out of order.' end
    if xPlayer.getAccount('money').money < v.price then return false, ('It takes cash. You need $%d.'):format(v.price) end
    if not exports.ox_inventory:CanCarryItem(src, v.item, 1) then return false, 'Your pockets are full.' end
    xPlayer.removeAccountMoney('money', v.price, 'Vending machine')
    exports.ox_inventory:AddItem(src, v.item, 1)
    return true, ('Clunk. $%d.'):format(v.price)
end)

-- GYM: strength per character -------------------------------------------------
local G = Config.Gym
local lastSet, gainLog = {}, {} -- src -> os.time(); identifier -> { times }

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_strength (
        identifier VARCHAR(60) NOT NULL PRIMARY KEY,
        strength INT NOT NULL DEFAULT 0
    )]])
end)

local function getStrength(identifier)
    return MySQL.scalar.await('SELECT strength FROM gmc_strength WHERE identifier = ?', { identifier }) or 0
end

lib.callback.register('gmc_interact:getStrength', function(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    return xPlayer and getStrength(xPlayer.identifier) or 0
end)

lib.callback.register('gmc_interact:workoutSet', function(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end
    local now = os.time()
    if lastSet[src] and now - lastSet[src] < G.setSeconds - 3 then return false, 'Slow down.' end
    lastSet[src] = now
    local id = xPlayer.identifier
    local s = getStrength(id)
    if s >= G.max then return false, ('You\'re at max strength (%d). Nobody hits harder than you.'):format(G.max) end
    local log, keep = gainLog[id] or {}, {}
    for _, t in ipairs(log) do if now - t < 3600 then keep[#keep + 1] = t end end
    if #keep >= G.perHour then
        gainLog[id] = keep
        return false, 'Your muscles are done for now. Rest up and come back in a while.'
    end
    keep[#keep + 1] = now
    gainLog[id] = keep
    s = math.min(G.max, s + G.perSet)
    MySQL.query.await('INSERT INTO gmc_strength (identifier, strength) VALUES (?, ?) ON DUPLICATE KEY UPDATE strength = VALUES(strength)', { id, s })
    return true, s
end)

AddEventHandler('playerDropped', function() lastSet[source] = nil end)
