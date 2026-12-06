-- ===========================================================================
-- More Job Center work (2026-12-05): taxi, bus, doctor, police.
-- The server decides what's really going on (the patient's problem, whether a
-- suspect runs) and checks distances and timing before paying.
-- ===========================================================================
ESX = ESX or exports['es_extended']:getSharedObject()
local S = JOBS_SV
local shifts, pay, pos, JOBS = S.shifts, S.pay, S.pos, S.JOBS

local function onShift(src, id)
    local s = shifts[src]
    if s and s.id == id then return s end
end

-- TAXI ----------------------------------------------------------------------
lib.callback.register('gmc_jobs:taxiPickup', function(src)
    local s = onShift(src, 'taxi')
    if not s then return false end
    s.fareFrom, s.fareAt = pos(src), os.time()
    return true
end)

lib.callback.register('gmc_jobs:taxiDrop', function(src, smooth)
    local s = onShift(src, 'taxi')
    local job = JOBS.taxi
    if not s or not s.fareFrom then return false end
    local dist = #(pos(src) - s.fareFrom)
    if dist < 300.0 or os.time() - s.fareAt < 25 then return false end
    s.fareFrom = nil
    local fare = math.min(job.maxFare, math.floor(job.base + job.perKm * dist / 1000.0))
    local tip = smooth and math.floor(fare * (0.1 + math.random() * 0.15)) or 0
    s.done = s.done + 1
    pay(src, fare + tip, job.label)
    return true, fare, tip
end)

-- BUS (stops paid through gmc_jobs:routeStop) -------------------------------

-- DOCTOR --------------------------------------------------------------------
local AILMENTS = {
    { fix = 'stitches',    says = 'I cut myself bad.',            signs = { 'Deep gash on the forearm', 'Blood soaking through a towel', 'Wound edges gape open' } },
    { fix = 'cast',        says = 'I fell off my bike.',          signs = { 'Wrist bent the wrong way', 'Screams when you touch it', 'Swollen and purple' } },
    { fix = 'antibiotics', says = 'This thing won\'t heal.',      signs = { 'Running a fever', 'Red, swollen wound that smells', 'Pus around an old cut' } },
    { fix = 'narcan',      says = '(a friend dragged them in)',   signs = { 'Pinpoint pupils', 'Barely breathing', 'Lips turning blue' } },
    { fix = 'surgery',     says = 'I got shot, man!',             signs = { 'Bullet hole in the side', 'No exit wound', 'Getting pale and cold' } },
    { fix = 'ct',          says = 'I hit my head.',               signs = { 'Confused about what day it is', 'Threw up twice', 'One pupil bigger than the other' } },
    { fix = 'burn',        says = 'Grease fire at work.',         signs = { 'Blistered skin on the hands', 'Smells like smoke', 'Skin peeling off in sheets' } },
}
local TREATMENTS = {
    stitches = 'Clean it and stitch it up', cast = 'X-ray and set it in a cast', antibiotics = 'Antibiotics and a dressing',
    narcan = 'Narcan, now', surgery = 'Rush them into surgery', ct = 'CT scan and keep them overnight', burn = 'Burn cream and dressings',
}

local function atHospital(src)
    local p = pos(src)
    for _, h in ipairs(Config.Hospitals) do if #(p - h.at) < JOBS.doctor.workRadius + 15.0 then return true end end
    return false
end

lib.callback.register('gmc_jobs:doctorPatient', function(src)
    local s = onShift(src, 'doctor')
    if not s or not atHospital(src) then return false end
    local a = AILMENTS[math.random(#AILMENTS)]
    s.ailment = a
    -- two signs, in a random order
    local signs = { table.unpack(a.signs) }
    table.remove(signs, math.random(#signs))
    if math.random() < 0.5 then signs[1], signs[2] = signs[2], signs[1] end
    local list = {}
    for k, label in pairs(TREATMENTS) do list[#list + 1] = { value = k, label = label } end
    table.sort(list, function(x, y) return x.label < y.label end)
    return true, a.says, signs, list
end)

lib.callback.register('gmc_jobs:doctorTreat', function(src, choice)
    local s = onShift(src, 'doctor')
    local job = JOBS.doctor
    if not s or not s.ailment or not atHospital(src) then return false end
    if os.time() - s.lastPay < 15 then return false end
    local right = choice == s.ailment.fix
    local should = TREATMENTS[s.ailment.fix]
    s.ailment, s.lastPay, s.done = nil, os.time(), s.done + 1
    local amount = right and job.pay or job.wrongPay
    pay(src, amount, job.label)
    return true, right, amount, should
end)

-- POLICE --------------------------------------------------------------------
JOBS.police.canStart = function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return false, 'Not now.' end
    local okC, m = pcall(function() return exports.gmc_club:GetMember(x.identifier) end)
    if okC and m then return false, ('The department won\'t swear in a patched %s member. Leave the club first.'):format(m.clubName or 'club') end
    local okG, g = pcall(function() return exports.gmc_gangs:GangOf(x.identifier) end)
    if okG and g then return false, 'You run with a street gang. The department won\'t touch you.' end
    if GetResourceState('gmc_law') == 'started' and exports.gmc_law:IsJailed(src) then return false, 'Not from a cell.' end
    return true
end

local CALLS = {
    stop    = { text = 'Suspicious vehicle parked on the street. Check out the driver.', out = { { 60, 'clean' }, { 20, 'surrender' }, { 20, 'run' } } },
    fight   = { text = 'Fight in the street. Break it up.',                              out = { { 40, 'surrender' }, { 40, 'run' }, { 20, 'fight' } } },
    robbery = { text = 'Armed robbery suspect on foot. Approach with care.',             out = { { 35, 'surrender' }, { 30, 'run' }, { 35, 'shoot' } } },
}
local CALL_KEYS = { 'stop', 'stop', 'fight', 'robbery' }

local function weighted(list)
    local r, acc = math.random(100), 0
    for _, o in ipairs(list) do acc = acc + o[1] if r <= acc then return o[2] end end
    return list[#list][2]
end

lib.callback.register('gmc_jobs:policeCall', function(src)
    local s = onShift(src, 'police')
    if not s then return false end
    local kind = CALL_KEYS[math.random(#CALL_KEYS)]
    s.call = { kind = kind, outcome = weighted(CALLS[kind].out), at = os.time() }
    return true, kind, s.call.outcome, CALLS[kind].text
end)

-- what = 'clean' (let a clean driver go), 'book' (suspect booked), 'killed' (suspect died)
lib.callback.register('gmc_jobs:policeResolve', function(src, what)
    local s = onShift(src, 'police')
    local job = JOBS.police
    local c = s and s.call
    if not c or os.time() - c.at < 10 then return false end
    local amount, msg = 0, nil
    if what == 'clean' then
        if c.outcome ~= 'clean' then return false end
        amount, msg = job.stopPay, 'License and registration check out. You sent them on their way.'
    elseif what == 'book' then
        if c.outcome == 'clean' then return false end
        if #(pos(src) - job.booking.at) > job.bookRadius + 15.0 then return false end
        amount, msg = job.arrestPay, 'Suspect booked. Good collar.'
    elseif what == 'killed' then
        if c.outcome == 'shoot' or c.outcome == 'fight' then
            amount, msg = job.killedPay, 'The suspect is dead. It was a clean shoot - they came at you.'
        else
            amount, msg = 0, 'The suspect is dead and they never fought back. Internal Affairs wants a word. No pay.'
        end
    else
        return false
    end
    s.call, s.done = nil, s.done + 1
    if amount > 0 then pay(src, amount, job.label) end
    return true, amount, msg
end)

lib.callback.register('gmc_jobs:policeDrop', function(src)
    local s = onShift(src, 'police')
    if s then s.call = nil end
    return true
end)

-- the duty belt: handed out at the start of a shift, taken back at the end
local geared = {}
-- what each job lends you: { item, count }
local GEAR = {
    police  = { { 'WEAPON_STUNGUN', 1 }, { 'WEAPON_NIGHTSTICK', 1 } },
    armored = { { 'WEAPON_PISTOL', 1 }, { 'ammo-9', 36 } },
    lumber  = { { 'WEAPON_HATCHET', 1 } },
    hunt    = { { 'WEAPON_SNIPERRIFLE', 1 }, { 'ammo-sniper', 20 } },
}
local function giveGear(src)
    local s = shifts[src]
    local list = s and GEAR[s.id]
    if not list or geared[src] then return false end
    geared[src] = {}
    for _, g in ipairs(list) do
        local item, n = g[1], g[2]
        local weapon = item:sub(1, 7) == 'WEAPON_'
        if (not weapon or (exports.ox_inventory:GetItemCount(src, item) or 0) == 0) and exports.ox_inventory:CanCarryItem(src, item, n) then
            exports.ox_inventory:AddItem(src, item, n)
            geared[src][#geared[src] + 1] = { item, n }
        end
    end
    return true
end
lib.callback.register('gmc_jobs:policeGear', function(src) return giveGear(src) end)
lib.callback.register('gmc_jobs:gear', function(src) return giveGear(src) end)
local function takeGear(src)
    local g = geared[src]
    if not g then return end
    for _, it in ipairs(g) do
        local have = exports.ox_inventory:GetItemCount(src, it[1]) or 0
        if have > 0 then exports.ox_inventory:RemoveItem(src, it[1], math.min(have, it[2])) end
    end
    geared[src] = nil
end
RegisterNetEvent('gmc_jobs:quit', function() takeGear(source) end)
AddEventHandler('playerDropped', function() takeGear(source) end)
