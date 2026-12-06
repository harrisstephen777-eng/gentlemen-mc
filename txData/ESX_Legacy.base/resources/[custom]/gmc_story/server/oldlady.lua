-- Old ladies (2026-12-05): one per player, kept in the resource KVP store.
-- happy 0-100: drops every game day you're on; money and time together bring it up.
-- At 0 she leaves you.
local ESX = exports['es_extended']:getSharedObject()
local function key(identifier) return 'oldlady:' .. identifier end
local function load(identifier)
    local s = GetResourceKvpString(key(identifier))
    return s and json.decode(s) or nil
end
local function store(identifier, d)
    if d then SetResourceKvp(key(identifier), json.encode(d)) else DeleteResourceKvp(key(identifier)) end
end
local function today() local t = exports.gmc_time:GetTime() return t and t.abs or 0 end
local function moodOf(d) return d.happy >= 70 and 'happy' or (d.happy >= 40 and 'okay' or (d.happy >= 20 and 'unhappy' or 'about to leave you')) end

lib.callback.register('gmc_story:womanDrink', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false end
    if x.getAccount('money').money < 10 then return false, '"You can\'t even buy a girl a drink?"' end
    x.removeAccountMoney('money', 10, 'Bought her a drink')
    return true
end)

lib.callback.register('gmc_story:claimWoman', function(src, name, kind, comps)
    local x = ESX.GetPlayerFromId(src)
    if not x or type(name) ~= 'string' then return false end
    if load(x.identifier) then return false, 'You already have an old lady. She\'d kill you both.' end
    store(x.identifier, { name = name:sub(1, 20), kind = kind, comps = comps, happy = 75, lastDay = today(), since = today() })
    print(('[gmc_story] %s took %s as their old lady'):format(GetPlayerName(src), name))
    return true
end)

lib.callback.register('gmc_story:oldLady', function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return nil end
    local d = load(x.identifier)
    if not d then return nil end
    if d.hurtUntil and d.hurtUntil > today() then d.away = ('%s is still laid up at Pillbox. Give her a day.'):format(d.name) end
    return d
end)

lib.callback.register('gmc_story:oldLadyCare', function(src, what)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false end
    local d = load(x.identifier)
    if not d then return false, 'You don\'t have an old lady.' end
    local msg
    if what == 'release' then store(x.identifier, nil) return true end
    if what == 100 or what == 300 then
        if x.getAccount('money').money < what then return false, '"With what money, baby?"' end
        x.removeAccountMoney('money', what, 'For your old lady')
        local up = (what == 300 and 30 or 12) + (d.kind == 'gold' and 8 or 0)
        d.happy = math.min(100, d.happy + up)
        msg = what == 300 and '"Ooh. Somebody\'s getting spoiled tonight."' or '"Thanks, baby."'
    elseif what == 'time' then
        if d.lastTime and os.time() - d.lastTime < 240 then return false end
        d.lastTime = os.time()
        d.happy = math.min(100, d.happy + ((d.kind == 'loyal' or d.kind == 'wild') and 6 or 4))
    elseif what == 'heal' then
        if d.healDay == today() then return false, '"I already patched you up today. Be more careful."' end
        d.healDay = today()
        msg = 'She cleans you up and wraps the worst of it. "Stop getting shot."'
    elseif what == 'hurt' then
        d.happy = math.max(0, d.happy - 30)
        d.hurtUntil = today() + 1
    else
        return false
    end
    store(x.identifier, d)
    return true, msg
end)

-- every game day you play, she needs looking after
CreateThread(function()
    while true do
        Wait(30000)
        local day = today()
        for _, sid in ipairs(GetPlayers()) do
            local s = tonumber(sid)
            local x = ESX.GetPlayerFromId(s)
            local d = x and load(x.identifier)
            if d and (d.lastDay or day) < day then
                local drop = math.min(3, day - d.lastDay) * (d.kind == 'gold' and 14 or 10)
                d.happy = d.happy - drop
                d.lastDay = day
                if d.happy <= 0 then
                    store(x.identifier, nil)
                    local cash = x.getAccount('money').money
                    local took = math.min(cash, math.random(50, 300))
                    if took > 0 then x.removeAccountMoney('money', took, 'She left') end
                    TriggerClientEvent('gmc_story:oldLadyLeft', s, d.name,
                        ('%s left you. Her patch is in the trash%s. You didn\'t take care of her.'):format(d.name, took > 0 and (' and $' .. took .. ' of your cash went with her') or ''))
                else
                    store(x.identifier, d)
                    if d.happy < 30 then
                        TriggerClientEvent('gmc_story:oldLadyMood', s, d.name, ('"You forget about me? I\'m not waiting around forever." (%s is %s)'):format(d.name, moodOf(d)))
                    end
                end
            end
        end
    end
end)
