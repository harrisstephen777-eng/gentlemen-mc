local ESX = exports['es_extended']:getSharedObject()

local valid = {} -- "collection|overlay" -> true
for _, sex in ipairs({ 'M', 'F' }) do
    for _, t in ipairs(TattooList(sex)) do valid[t.collection .. '|' .. t.overlay] = true end
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_tattoos (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        identifier VARCHAR(60) NOT NULL,
        collection VARCHAR(50) NOT NULL,
        overlay VARCHAR(60) NOT NULL,
        UNIQUE KEY one_each (identifier, collection, overlay)
    )]])
    print('[gmc_tattoo] ready')
end)

local function shopOpen()
    local t = GlobalState.gmcTime
    return t ~= nil and t.hour >= Config.ShopHours[1] and t.hour < Config.ShopHours[2]
end

local function atShop(src) return #(GetEntityCoords(GetPlayerPed(src)) - Config.Shop) < 10.0 end

local function charge(x, amount, why)
    if x.getAccount('money').money >= amount then x.removeAccountMoney('money', amount, why) return true end
    if x.getAccount('bank').money >= amount then x.removeAccountMoney('bank', amount, why) return true end
    return false
end

lib.callback.register('gmc_tattoo:mine', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return {} end
    return MySQL.query.await('SELECT collection, overlay FROM gmc_tattoos WHERE identifier = ? ORDER BY id', { x.identifier }) or {}
end)

lib.callback.register('gmc_tattoo:buy', function(src, collection, overlay)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false, 'Not now.' end
    if not valid[tostring(collection) .. '|' .. tostring(overlay)] then return false, 'I don\'t do that one.' end
    if not shopOpen() or not atShop(src) then return false, 'The shop is closed.' end
    if MySQL.scalar.await('SELECT 1 FROM gmc_tattoos WHERE identifier = ? AND collection = ? AND overlay = ?', { x.identifier, collection, overlay }) then
        return false, 'You already have that one.'
    end
    if not charge(x, Config.Price, 'Tattoo') then return false, ('That\'s $%d. You can\'t cover it.'):format(Config.Price) end
    MySQL.insert.await('INSERT INTO gmc_tattoos (identifier, collection, overlay) VALUES (?, ?, ?)', { x.identifier, collection, overlay })
    return true
end)

lib.callback.register('gmc_tattoo:removeAll', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false, 'Not now.' end
    if not shopOpen() or not atShop(src) then return false, 'The shop is closed.' end
    if not MySQL.scalar.await('SELECT 1 FROM gmc_tattoos WHERE identifier = ?', { x.identifier }) then return false, 'You don\'t have any ink.' end
    if not charge(x, Config.RemovePrice, 'Tattoo removal') then return false, ('Laser costs $%d.'):format(Config.RemovePrice) end
    MySQL.update.await('DELETE FROM gmc_tattoos WHERE identifier = ?', { x.identifier })
    return true
end)
