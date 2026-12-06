-- Basketball bets (2026-12-06), same as the pool table: $50 or $200 cash, winner takes double.
local ESX = exports['es_extended']:getSharedObject()
local bets = {}

lib.callback.register('gmc_hoops:bet', function(src, amount)
    local x = ESX.GetPlayerFromId(src)
    amount = tonumber(amount)
    if not x or (amount ~= 50 and amount ~= 200) then return false end
    if bets[src] then return false, 'Finish the game you\'re in.' end
    if x.getAccount('money').money < amount then return false, ('"You ain\'t got $%d on you. Come back with cash."'):format(amount) end
    x.removeAccountMoney('money', amount, 'Basketball bet')
    bets[src] = { amount = amount, at = os.time() }
    return true
end)

lib.callback.register('gmc_hoops:settle', function(src, won)
    local x = ESX.GetPlayerFromId(src)
    local b = bets[src]
    bets[src] = nil
    if not x or not b then return false, 'No bet on this game.' end
    -- a real game takes a while
    if won and os.time() - b.at >= 30 then
        x.addAccountMoney('money', b.amount * 2, 'Basketball winnings')
        return true, ('You win. He peels off $%d and slaps it in your hand. "Run it back tomorrow."'):format(b.amount)
    end
    return true, ('You lose. He pockets your $%d. "Good game. Thanks for the money."'):format(b.amount)
end)

AddEventHandler('playerDropped', function() bets[source] = nil end)
