-- Clubhouse lounge (2026-12-05): the bar and money games at the pool table.
local ESX = exports['es_extended']:getSharedObject()
local PRICES = { beer = 6, whiskey = 12, shot = 10, round = 80 }
local LINES = {
    beer = { '"Here you go."', '"Cold one."' },
    whiskey = { '"Neat. Like a man."', '"Sip it, don\'t shoot it."' },
    shot = { '"Down the hatch."', '"Lime\'s extra. Kidding."' },
    round = { 'The whole room raises a bottle to you.', '"Drinks are on the Prospect!" - the room cheers.' },
}
local lastDrink, roundNight, bets = {}, {}, {}

local function cash(x) return x.getAccount('money').money end

lib.callback.register('gmc_story:drink', function(src, clubId, kind)
    local x = ESX.GetPlayerFromId(src)
    local price = PRICES[kind]
    if not x or not price then return false end
    if lastDrink[src] and os.clock() - lastDrink[src] < 3 then return false, '"Slow down, you just had one."' end
    if cash(x) < price then return false, ('"That\'s $%d. Cash."'):format(price) end
    x.removeAccountMoney('money', price, 'Clubhouse bar')
    lastDrink[src] = os.clock()
    local msg = LINES[kind][math.random(#LINES[kind])]
    if kind == 'round' then
        -- buying the house a round once a night earns you some goodwill
        local t = exports.gmc_time:GetTime()
        local key = x.identifier .. ':' .. clubId
        if t and roundNight[key] ~= t.abs then
            roundNight[key] = t.abs
            pcall(function() exports.gmc_turf:AddStanding(x.identifier, clubId, 3) end)
            msg = msg .. ' (They\'ll remember that.)'
        end
    end
    return true, msg
end)

lib.callback.register('gmc_story:poolBet', function(src, clubId, amount)
    local x = ESX.GetPlayerFromId(src)
    amount = tonumber(amount)
    if not x or (amount ~= 0 and amount ~= 50 and amount ~= 200) then return false end
    if bets[src] and os.time() - bets[src].at < 600 then return false, 'Finish the game you\'re in.' end
    local fee = 5 -- the table: $5 a rack
    if cash(x) < amount + fee then return false, ('"That\'s $%d on the rail. You ain\'t got it."'):format(amount + fee) end
    x.removeAccountMoney('money', amount + fee, amount > 0 and 'Pool bet + table' or 'Pool table')
    bets[src] = amount > 0 and { amount = amount, at = os.time() } or nil
    return true
end)

lib.callback.register('gmc_story:poolSettle', function(src, won)
    local x = ESX.GetPlayerFromId(src)
    local b = bets[src]
    bets[src] = nil
    if not x or not b then return false, 'No bet on this game.' end
    -- a game takes a while: a "win" a few seconds after the bet isn't a game
    if won and os.time() - b.at >= 20 then
        x.addAccountMoney('money', b.amount * 2, 'Pool winnings')
        return true, ('You sink the eight. He slaps $%d on the rail. "Run it back."'):format(b.amount)
    end
    return true, ('He sinks the eight and pockets your $%d. "Thanks for the donation."'):format(b.amount)
end)

AddEventHandler('playerDropped', function() bets[source] = nil lastDrink[source] = nil end)
