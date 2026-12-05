local ESX = exports['es_extended']:getSharedObject()
local C = Config
local COP = {}
for _, c in ipairs(C.Cops) do COP[c.id] = c end

-- burned[identifier] = { [copId] = true }  : cops who've busted you (you know their face now)
local burned = {}

local function now() return exports.gmc_time:GetTime() end

local function assign(day)
    -- every cop works a different spot today, maybe wearing a disguise piece
    local spots = {}
    for i = 1, #C.Spots do spots[i] = i end
    for i = #spots, 2, -1 do local j = math.random(i) spots[i], spots[j] = spots[j], spots[i] end
    local list = {}
    for i, c in ipairs(C.Cops) do
        list[c.id] = { spot = spots[(i - 1) % #spots + 1], disguise = C.Disguises[math.random(#C.Disguises)], dseed = math.random(1, 999999) }
    end
    GlobalState.gmcUndercover = { day = day, cops = list }
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'undercover_day', json.encode(GlobalState.gmcUndercover) })
end

MySQL.ready(function()
    local s = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'undercover_burned' })
    burned = s and json.decode(s) or {}
    local d = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'undercover_day' })
    local saved = d and json.decode(d)
    local day = now().abs
    if saved and saved.day == day then GlobalState.gmcUndercover = saved else assign(day) end
    print(('[gmc_undercover] ready: %d undercover cops on the street'):format(#C.Cops))
    while true do
        Wait(20000)
        local t = now()
        if t and t.abs ~= (GlobalState.gmcUndercover or {}).day then assign(t.abs) end
    end
end)

exports('IsCop', function(id) return id ~= nil and COP[id] ~= nil end)
exports('Burn', function(identifier, id)
    if not COP[id] then return end
    burned[identifier] = burned[identifier] or {}
    burned[identifier][id] = true
    MySQL.update('REPLACE INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'undercover_burned', json.encode(burned) })
end)

lib.callback.register('gmc_undercover:burned', function(src)
    local x = ESX.GetPlayerFromId(src)
    local out = {}
    for id in pairs(x and burned[x.identifier] or {}) do out[#out + 1] = id end
    return out
end)

-- server console (testing): gmcuc  -> where everyone is today | gmcuc shuffle
RegisterCommand('gmcuc', function(src, args)
    if src ~= 0 then return end
    if args[1] == 'shuffle' then assign(now().abs) end
    for _, c in ipairs(C.Cops) do
        local a = GlobalState.gmcUndercover.cops[c.id]
        local p = C.Spots[a.spot]
        print(('[gmc_undercover] %s %-16s at %.0f, %.0f  disguise: %s'):format(c.id, c.name, p.x, p.y, a.disguise))
    end
end, true)

-- gmc_story: one of the known undercover cops (id, name), for the club door
exports('RandomCop', function()
    local c = C.Cops[math.random(#C.Cops)]
    return c.id, c.name
end)
