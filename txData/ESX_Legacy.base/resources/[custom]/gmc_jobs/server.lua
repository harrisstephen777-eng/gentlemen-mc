local ESX = exports['es_extended']:getSharedObject()

local JOBS = {}
for _, j in ipairs(Config.Jobs) do JOBS[j.id] = j end

-- src -> { id, stops = {vector3...}, done = n, lastPay = os.time(), lastPos = vector3 }
local shifts = {}

local function pos(src) return GetEntityCoords(GetPlayerPed(src)) end

local function pickStores(list, n)
    local pool = {}
    for i, v in ipairs(list) do pool[i] = v end
    local out = {}
    for i = 1, math.min(n, #pool) do
        local k = math.random(i, #pool)
        pool[i], pool[k] = pool[k], pool[i]
        out[i] = pool[i]
    end
    return out
end

local function pay(src, amount, why)
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return end
    xPlayer.addAccountMoney('bank', amount, why)
end

lib.callback.register('gmc_jobs:start', function(src, id)
    local job = JOBS[id]
    if not job then return false, 'No such job.' end
    if shifts[src] then return false, 'Finish your current shift first.' end
    if #(pos(src) - Config.Center.coords.xyz) > 10.0 then return false, 'Talk to the clerk.' end

    local s = { id = id, done = 0, lastPay = os.time(), lastPos = pos(src) }
    if job.type == 'stores' then
        s.stops = pickStores(job.stores == 'city' and Config.CityStores or Config.CountryStores, job.stops)
    end
    shifts[src] = s
    return true, s.stops
end)

-- Fixed stops (stores): server checks you're actually there.
lib.callback.register('gmc_jobs:storeStop', function(src, index)
    local s = shifts[src]
    local job = s and JOBS[s.id]
    if not job or job.type ~= 'stores' or index ~= s.done + 1 then return false end
    local stop = s.stops[index]
    local radius = job.onFoot and 8.0 or (job.arriveRadius + 10.0)
    if #(pos(src) - stop) > radius then return false end
    s.done = index
    pay(src, job.pay, job.label)
    return true, job.pay, s.done >= #s.stops
end)

-- Random-location work (garbage, tow, repair): rate-limited, must have moved.
lib.callback.register('gmc_jobs:routeStop', function(src)
    local s = shifts[src]
    local job = s and JOBS[s.id]
    if not job or (job.type ~= 'route' and job.type ~= 'tow' and job.type ~= 'repair') then return false end
    local now, p = os.time(), pos(src)
    if now - s.lastPay < 20 then return false end
    if #(p - s.lastPos) < 150.0 and job.type ~= 'tow' then return false end
    if job.type == 'tow' and #(p - job.impound) > job.dropRadius + 15.0 then return false end
    s.lastPay, s.lastPos, s.done = now, p, s.done + 1
    pay(src, job.pay, job.label)
    local finished = job.stops and s.done >= job.stops or false
    return true, job.pay, finished
end)

-- Fishing
local function fishingJob() return JOBS.fishing end

lib.callback.register('gmc_jobs:catch', function(src)
    local job = fishingJob()
    local s = shifts[src]
    if not s or s.id ~= 'fishing' then return false, 'Take the fishing job first.' end
    if #(pos(src) - job.spot) > job.radius + 10.0 then return false, 'Go to the end of the pier.' end
    if os.time() - (s.lastCast or 0) < math.floor(job.castMin / 1000) - 1 then return false, 'Easy, one line at a time.' end
    s.lastCast = os.time()
    if math.random(100) > job.catchChance then return true, false end
    if not exports.ox_inventory:CanCarryItem(src, 'fish', 1) then return false, 'Your pockets are full of fish.' end
    exports.ox_inventory:AddItem(src, 'fish', 1)
    return true, true
end)

lib.callback.register('gmc_jobs:sellFish', function(src)
    local job = fishingJob()
    if #(pos(src) - job.spot) > job.radius + 10.0 then return false, 'Sell on the pier.' end
    local count = exports.ox_inventory:GetItemCount(src, 'fish') or 0
    if count <= 0 then return false, 'You don\'t have any fish.' end
    if not exports.ox_inventory:RemoveItem(src, 'fish', count) then return false, 'Couldn\'t take the fish.' end
    local total = count * job.pricePerFish
    pay(src, total, 'Fish sold')
    return true, count, total
end)

RegisterNetEvent('gmc_jobs:quit', function()
    shifts[source] = nil
end)

AddEventHandler('playerDropped', function()
    shifts[source] = nil
end)
