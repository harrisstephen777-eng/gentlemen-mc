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

    if job.canStart then
        local ok, why = job.canStart(src)
        if not ok then return false, why end
    end
    local s = { id = id, done = 0, lastPay = os.time(), lastPos = pos(src) }
    if job.type == 'stores' or job.type == 'armored' then
        s.stops = pickStores(job.stores == 'city' and Config.CityStores or Config.CountryStores, job.stops)
    end
    shifts[src] = s
    return true, s.stops
end)

-- Fixed stops (stores): server checks you're actually there.
lib.callback.register('gmc_jobs:storeStop', function(src, index)
    local s = shifts[src]
    local job = s and JOBS[s.id]
    if not job or (job.type ~= 'stores' and job.type ~= 'armored') or index ~= s.done + 1 then return false end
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
    if not job or (job.type ~= 'route' and job.type ~= 'tow' and job.type ~= 'repair' and job.type ~= 'bus') then return false end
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

-- ---------------------------------------------------------------------------
-- PARAMEDIC (2026-12-05). The server decides whether each patient is alive; the
-- paramedic only sees the signs and has to make the call.
-- ---------------------------------------------------------------------------
local ALIVE_SIGNS = { 'A faint pulse at the neck', 'Shallow breathing', 'Pupils react to your light', 'Skin is still warm', 'A groan when you press the chest', 'Fingers twitch' }
local DEAD_SIGNS  = { 'No pulse at the neck or wrist', 'Not breathing', 'Pupils fixed and wide', 'Skin cold to the touch', 'Jaw stiff', 'Blood has pooled under the skin' }
local NOISE       = { 'Lots of blood on the ground', 'Smells of alcohol', 'Gunshot wound', 'Head wound', 'Clothes torn up', 'Bystanders say they went down a while ago' }

local function pickFrom(list, n)
    local pool, out = { table.unpack(list) }, {}
    for i = 1, math.min(n, #pool) do local k = math.random(#pool) out[#out + 1] = table.remove(pool, k) end
    return out
end

lib.callback.register('gmc_jobs:emsCall', function(src, realBody)
    local s = shifts[src]
    if not s or s.id ~= 'paramedic' then return false end
    -- a real body that's been lying there is usually gone; a fresh 911 call could go either way
    local alive = math.random() < (realBody and 0.25 or 0.55)
    s.patient = { alive = alive, checked = false, loaded = false, at = pos(src) }
    return true
end)

lib.callback.register('gmc_jobs:emsCheck', function(src)
    local s = shifts[src]
    local pt = s and s.patient
    if not pt or pt.loaded then return false end
    pt.checked = true
    local signs = pickFrom(pt.alive and ALIVE_SIGNS or DEAD_SIGNS, 2)
    signs[#signs + 1] = pickFrom(NOISE, 1)[1]
    for i = #signs, 2, -1 do local k = math.random(i) signs[i], signs[k] = signs[k], signs[i] end
    return true, pt.alive, signs
end)

-- everybody goes to the hospital (2026-12-05). A live patient has a clock: the time it takes
-- to drive to the nearest hospital plus a little; beat it and they make it.
lib.callback.register('gmc_jobs:emsLoad', function(src)
    local s = shifts[src]
    local pt = s and s.patient
    if not pt or not pt.checked or pt.loaded then return false end
    pt.loaded = true
    if not pt.alive then return true, nil end
    local p, near = pos(src), 1e9
    for _, h in ipairs(Config.Hospitals) do near = math.min(near, #(p - h.at)) end
    local seconds = math.floor(near / 16.0) + math.random(45, 100)
    pt.deadline = os.time() + seconds
    return true, seconds
end)

lib.callback.register('gmc_jobs:emsDrop', function(src)
    local s = shifts[src]
    local job = JOBS.paramedic
    local pt = s and s.patient
    if not pt or not pt.loaded then return false end
    local p, near = pos(src), false
    for _, d in ipairs(Config.Hospitals) do if #(p - d.at) < Config.DropRadius + 15.0 then near = true end end
    if not near then return false end
    if os.time() - s.lastPay < 20 then return false end
    s.lastPay, s.done, s.patient = os.time(), s.done + 1, nil
    local amount, msg, good
    if pt.alive and os.time() <= (pt.deadline or 0) + 3 then
        amount, msg, good = job.pay, 'They made it to the ER alive. You saved a life.', true
    elseif pt.alive then
        amount, msg, good = job.deadPay, 'They died on the way in. You did what you could.', false
    else
        amount, msg, good = job.deadPay, 'Dead on arrival. The ER takes the body.', false
    end
    pay(src, amount, job.label)
    return true, amount, msg, good
end)

-- for server_extra.lua
JOBS_SV = { shifts = shifts, pay = pay, pos = pos, JOBS = JOBS }

RegisterNetEvent('gmc_jobs:quit', function()
    shifts[source] = nil
end)

AddEventHandler('playerDropped', function()
    shifts[source] = nil
end)

RegisterCommand('gmcems', function(src) if src == 0 then TriggerClientEvent('gmc_jobs:emsDiag', -1) end end, true)
