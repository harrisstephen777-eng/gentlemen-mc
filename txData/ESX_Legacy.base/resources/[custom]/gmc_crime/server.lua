local ESX = exports['es_extended']:getSharedObject()
local UNARMED = `WEAPON_UNARMED`

local cooldown = {}   -- key -> os.time() when it's ready again
local active = {}     -- src -> { kind, key, started, ... }
local lastBreakIn = {}
local smashed = {}    -- case index -> true during a jewelry job
local drugRuns = {}   -- src -> { dest, deadline }

local function pos(src) return GetEntityCoords(GetPlayerPed(src)) end
local function armed(src) return GetSelectedPedWeapon(GetPlayerPed(src)) ~= UNARMED end
local function isNight()
    local t = GlobalState.gmcTime
    return t ~= nil and (t.hour >= 20 or t.hour < 5)
end
local function ready(key)
    local t = cooldown[key]
    return not t or os.time() >= t, t and math.ceil((t - os.time()) / 60) or 0
end
local function giveDirty(src, amount)
    exports.ox_inventory:AddItem(src, Config.DirtyItem, amount)
end

-- Start a timed crime (holdup, vault). The client shows the progress bar;
-- the server only pays if enough real time passed and you're still there.
lib.callback.register('gmc_crime:begin', function(src, kind, index)
    if active[src] then return false, 'Finish what you started.' end
    if not armed(src) then return false, 'You\'re going to need a gun out for this.' end
    local key, spot
    if kind == 'store' then
        spot = Config.Stores[index]
        key = 'store' .. tostring(index)
    elseif kind == 'fleeca' then
        spot, key = Config.Fleeca.vault, 'fleeca'
    else
        return false, 'No.'
    end
    if not spot or #(pos(src) - spot) > 4.0 then return false, 'Get to the right spot.' end
    local ok, mins = ready(key)
    if not ok then return false, ('This place was hit recently. Come back in about %d min.'):format(mins) end
    active[src] = { kind = kind, key = key, spot = spot, started = os.time() }
    print(('[gmc_crime] %s started %s'):format(GetPlayerName(src), key))
    return true
end)

lib.callback.register('gmc_crime:finish', function(src, completed)
    local a = active[src]
    active[src] = nil
    if not a or not completed then return false end
    local cfg = a.kind == 'store' and Config.StoreHoldup or Config.Fleeca
    local need = a.kind == 'store' and cfg.seconds or cfg.drillSeconds
    if os.time() - a.started < need - 2 then return false end
    if #(pos(src) - a.spot) > 6.0 then return false end
    cooldown[a.key] = os.time() + cfg.cooldownMin * 60
    local amount = math.random(cfg.min, cfg.max)
    giveDirty(src, amount)
    pcall(function() exports.gmc_myclub:ClubActivity(src, 'rob') end) -- club life: a robbery counts
    return true, amount
end)

-- Car break-in
lib.callback.register('gmc_crime:breakIn', function(src, netId)
    local now = os.time()
    if lastBreakIn[src] and now - lastBreakIn[src] < Config.BreakIn.cooldownSec then return false, 'Lay low a second.' end
    if (exports.ox_inventory:GetItemCount(src, 'lockpick') or 0) < 1 then return false, 'You need a lockpick. YouTool sells them.' end
    local veh = NetworkGetEntityFromNetworkId(netId or 0)
    if not veh or veh == 0 or not DoesEntityExist(veh) or #(pos(src) - GetEntityCoords(veh)) > 5.0 then return false, 'No car there.' end
    lastBreakIn[src] = now
    local broke = math.random(100) <= Config.BreakIn.breakChance
    if broke then exports.ox_inventory:RemoveItem(src, 'lockpick', 1) end
    local goods = math.random(Config.BreakIn.minGoods, Config.BreakIn.maxGoods)
    if exports.ox_inventory:CanCarryItem(src, 'stolen_goods', goods) then
        exports.ox_inventory:AddItem(src, 'stolen_goods', goods)
    else
        goods = 0
    end
    return true, goods, broke
end)

-- Fence
lib.callback.register('gmc_crime:fence', function(src)
    if not isNight() then return false, 'Nobody\'s here. Come back after dark.' end
    if #(pos(src) - Config.Fence.coords.xyz) > 6.0 then return false, 'Too far.' end
    local total, sold = 0, {}
    for item, price in pairs(Config.Fence.prices) do
        local n = exports.ox_inventory:GetItemCount(src, item) or 0
        if n > 0 and exports.ox_inventory:RemoveItem(src, item, n) then
            total = total + n * price
            sold[#sold + 1] = ('%d %s'):format(n, item == 'jewels' and 'jewels' or 'stolen goods')
        end
    end
    if total == 0 then return false, 'You got nothing I want.' end
    giveDirty(src, total)
    return true, table.concat(sold, ', '), total
end)

-- The fence also cleans dirty money (replaces the old cartel laundering spot).
local laundering = {} -- src -> os.time() started
lib.callback.register('gmc_crime:launderStart', function(src)
    if not isNight() then return false, 'Nobody is here. Come back after dark.' end
    if #(pos(src) - Config.Fence.coords.xyz) > 6.0 then return false, 'Too far.' end
    local n =exports.ox_inventory:GetItemCount(src, Config.DirtyItem) or 0
    if n <= 0 then return false, 'You got no dirty money.' end
    laundering[src] = os.time()
    return true, n
end)

lib.callback.register('gmc_crime:launderFinish', function(src, completed)
    local started = laundering[src]
    laundering[src] = nil
    if not started or not completed then return false, 'Deal is off.' end
    if os.time() - started < Config.Launder.seconds - 3 then return false, 'Too fast.' end
    if #(pos(src) - Config.Fence.coords.xyz) > 8.0 then return false, 'You walked off.' end
    local n = exports.ox_inventory:GetItemCount(src, Config.DirtyItem) or 0
    if n <= 0 or not exports.ox_inventory:RemoveItem(src, Config.DirtyItem, n) then return false, 'You got no dirty money.' end
    local clean = math.floor(n * (100 - Config.Launder.cutPercent) / 100)
    local x = ESX.GetPlayerFromId(src)
    if x then x.addAccountMoney('bank', clean, 'Fence: cleaned money') end
    return true, n, clean
end)

AddEventHandler('playerDropped', function() laundering[source] = nil end)

-- Vangelico
lib.callback.register('gmc_crime:smash', function(src, index)
    local J = Config.Jewelry
    local case = J.cases[index]
    if not case or #(pos(src) - case) > 2.5 then return false, 'Get to the case.' end
    if not armed(src) then return false, 'Gun out.' end
    local ok, mins = ready('jewelry')
    if not ok then return false, ('Vangelico is on high alert. Wait about %d min.'):format(mins) end
    if smashed[index] then return false, 'Already empty.' end
    smashed[index] = true
    local n = math.random(J.minJewels, J.maxJewels)
    if exports.ox_inventory:CanCarryItem(src, 'jewels', n) then exports.ox_inventory:AddItem(src, 'jewels', n) else n = 0 end
    local left = 0
    for i = 1, #J.cases do if not smashed[i] then left = left + 1 end end
    if left == 0 then
        cooldown.jewelry = os.time() + J.cooldownMin * 60
        smashed = {}
    end
    return true, n, left
end)

-- Reset half-done jewelry jobs if nobody finishes them
CreateThread(function()
    while true do
        Wait(15 * 60 * 1000)
        if next(smashed) then
            smashed = {}
            cooldown.jewelry = os.time() + Config.Jewelry.cooldownMin * 60
        end
    end
end)

-- Drug runs
lib.callback.register('gmc_crime:drugStart', function(src, dest)
    local D = Config.DrugRun
    if not isNight() then return false, 'Not in daylight. Come back after 8 PM.' end
    if drugRuns[src] then return false, 'You\'re already holding a package.' end
    local ok, mins = ready('drug' .. src)
    if not ok then return false, ('Lay low. Come back in about %d min.'):format(mins) end
    if #(pos(src) - D.coords.xyz) > 6.0 then return false, 'Too far.' end
    if type(dest) ~= 'vector3' then return false, 'No drop spot.' end
    local dist = #(dest - D.coords.xyz)
    if dist < D.minDist * 0.6 then return false, 'Bad drop spot.' end
    local seconds = math.floor(60 + dist / 1000 * D.secondsPerKm)
    drugRuns[src] = { dest = dest, deadline = os.time() + seconds }
    return true, seconds
end)

lib.callback.register('gmc_crime:drugDeliver', function(src)
    local r = drugRuns[src]
    if not r then return false, 'You\'re not carrying anything.' end
    if #(pos(src) - r.dest) > 15.0 then return false, 'This isn\'t the drop.' end
    drugRuns[src] = nil
    cooldown['drug' .. src] = os.time() + Config.DrugRun.cooldownMin * 60
    if os.time() > r.deadline then return false, 'Too late. The buyer bailed and the package is worthless.' end
    giveDirty(src, Config.DrugRun.pay)
    return true, Config.DrugRun.pay
end)

RegisterNetEvent('gmc_crime:drugFail', function()
    local src = source
    if drugRuns[src] then
        drugRuns[src] = nil
        cooldown['drug' .. src] = os.time() + Config.DrugRun.cooldownMin * 60
    end
end)

AddEventHandler('playerDropped', function()
    active[source], drugRuns[source], lastBreakIn[source] = nil, nil, nil
end)
