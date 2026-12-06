-- gmc_prison server (2026-12-06): the measured yard (shared with gmc_law), prison rep,
-- a guard's gun, riots.
local ESX = exports['es_extended']:getSharedObject()
local function xp(src) return ESX.GetPlayerFromId(src) end
local function jailed(src)
    local ok, yes = pcall(function() return exports.gmc_law:IsJailed(src) end)
    return ok and yes
end
local function rankOf(wins)
    local r = Config.Ranks[1]
    for _, k in ipairs(Config.Ranks) do if wins >= k.wins then r = k end end
    return r.title
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_prison_rep (
        identifier VARCHAR(80) PRIMARY KEY, wins INT NOT NULL DEFAULT 0, guards INT NOT NULL DEFAULT 0)]])
    local y = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'prison_yard' })
    if y then GlobalState.gmcPrisonYard = json.decode(y) end
    print(('[gmc_prison] ready, yard %s'):format(y and 'measured' or 'not measured yet'))
end)

-- the client measured the yard: spawn spot + how far it reaches
RegisterNetEvent('gmc_prison:yard', function(y)
    if type(y) ~= 'table' or not y.x or not y.r or y.r > 150 then return end
    local cur = GlobalState.gmcPrisonYard
    if cur and math.abs(cur.x - y.x) < 3 and math.abs(cur.y - y.y) < 3 then return end
    GlobalState.gmcPrisonYard = y
    MySQL.query.await('INSERT INTO gmc_settings (setting_key, setting_value) VALUES (?, ?) ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)',
        { 'prison_yard', json.encode(y) })
    print(('[gmc_prison] yard measured: spawn %.1f %.1f %.1f, reaches %.0f m'):format(y.x, y.y, y.z, y.r))
end)

lib.callback.register('gmc_prison:rep', function(src)
    local x = xp(src)
    if not x then return nil end
    local r = MySQL.single.await('SELECT wins, guards FROM gmc_prison_rep WHERE identifier = ?', { x.identifier })
    local wins = r and r.wins or 0
    return { wins = wins, guards = r and r.guards or 0, title = rankOf(wins) }
end)

local lastWin = {}
lib.callback.register('gmc_prison:win', function(src, kind)
    local x = xp(src)
    if not x or not jailed(src) then return nil end
    if lastWin[src] and GetGameTimer() - lastWin[src] < 2500 then return nil end
    lastWin[src] = GetGameTimer()
    local before = MySQL.scalar.await('SELECT wins FROM gmc_prison_rep WHERE identifier = ?', { x.identifier }) or 0
    MySQL.query.await([[INSERT INTO gmc_prison_rep (identifier, wins, guards) VALUES (?, 1, ?)
        ON DUPLICATE KEY UPDATE wins = wins + 1, guards = guards + VALUES(guards)]], { x.identifier, kind == 'guard' and 1 or 0 })
    local wins = before + 1
    local t0, t1 = rankOf(before), rankOf(wins)
    if t1 ~= t0 and t1 == 'Prison boss' then
        pcall(function() exports.gmc_gangs:AddNews(('Word out of Bolingbroke: %s runs the yard now.'):format(x.getName())) end)
    end
    return { wins = wins, title = t1, up = t1 ~= t0 }
end)

local lastGun = {}
lib.callback.register('gmc_prison:takeGun', function(src)
    if not jailed(src) then return false end
    if lastGun[src] and os.time() - lastGun[src] < 45 then return false end
    if not exports.ox_inventory:CanCarryItem(src, 'WEAPON_PISTOL', 1) then return false end
    lastGun[src] = os.time()
    exports.ox_inventory:AddItem(src, 'WEAPON_PISTOL', 1, { registered = false, serial = 'BOLINGBROKE' })
    exports.ox_inventory:AddItem(src, 'ammo-9', 12)
    print(('[gmc_prison] %s took a guard\'s pistol'):format(GetPlayerName(src)))
    return true
end)

local lastRiot = {}
lib.callback.register('gmc_prison:riot', function(src)
    if not jailed(src) then return nil end
    if lastRiot[src] and os.time() - lastRiot[src] < Config.Riot.calmAfter then return nil end
    lastRiot[src] = os.time()
    local left = exports.gmc_law:AddJailTime(src, Config.Riot.extraSeconds)
    print(('[gmc_prison] %s started a riot: +%ds'):format(GetPlayerName(src), Config.Riot.extraSeconds))
    return left
end)

-- console: gmcyardreset - measure the yard again next time it fills up
RegisterCommand('gmcyardreset', function(src)
    if src ~= 0 then return end
    GlobalState.gmcPrisonYard = nil
    MySQL.query.await('DELETE FROM gmc_settings WHERE setting_key = ?', { 'prison_yard' })
    print('[gmc_prison] yard forgotten')
end, true)
