local ESX = exports['es_extended']:getSharedObject()
local lastRob = {}
local lastGive = {}

lib.callback.register('gmc_world:rob', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false end
    if GetSelectedPedWeapon(GetPlayerPed(src)) == `WEAPON_UNARMED` then return false, 'You need a weapon out.' end
    local now = os.time()
    if lastRob[src] and now - lastRob[src] < Config.Rob.cooldownSec then return false, 'Too soon. People are watching.' end
    lastRob[src] = now
    local amount = math.random(Config.Rob.min, Config.Rob.max)
    x.addAccountMoney('money', amount, 'Street robbery')
    return true, amount
end)

lib.callback.register('gmc_world:give', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false end
    local now = os.time()
    if lastGive[src] and now - lastGive[src] < 5 then return false, 'Easy there, big spender.' end
    lastGive[src] = now
    if x.getAccount('money').money < Config.GiveAmount then return false, ('You don\'t have $%d cash on you.'):format(Config.GiveAmount) end
    x.removeAccountMoney('money', Config.GiveAmount, 'Gave to a stranger')
    return true
end)

AddEventHandler('playerDropped', function() lastRob[source], lastGive[source] = nil, nil end)


-- street talk context (2026-12-05): the latest news and who runs things
lib.callback.register('gmc_world:context', function(src)
    local out = {}
    local ok, news = pcall(function() return exports.gmc_gangs:News(4) end)
    if ok and news then out.news = news end
    local ok2, dom = pcall(function() return exports.gmc_turf:Dominant() end)
    if ok2 and dom and dom.name then out.dominant = dom.name end
    local ok3, club = pcall(function() return exports.gmc_turf:ClubOf(src) end)
    if ok3 and club and club.name then out.myClub = club.name end
    return out
end)
