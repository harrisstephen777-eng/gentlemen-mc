-- ===========================================================================
-- Job Center, part 3 (2026-12-05): mechanic shop, news reporter, armored truck
-- guard, lumberjack, miner, farmer, hunter, helicopter pilot.
-- ===========================================================================
local S = JOBS_SV
local shifts, pay, pos, JOBS = S.shifts, S.pay, S.pos, S.JOBS

local function onShift(src, id)
    local s = shifts[src]
    if s and s.id == id then return s end
end

-- WORK SITES (lumber, mine, farm, hunt, pilot) --------------------------------
local SITE_JOBS = { lumber = true, mine = true, farm = true, hunt = true, pilot = true }

lib.callback.register('gmc_jobs:siteSet', function(src, center)
    local s = shifts[src]
    if not s or not SITE_JOBS[s.id] or type(center) ~= 'vector3' then return false end
    s.site, s.siteDone, s.lastWorkPos, s.lastWork = center, 0, nil, 0
    return true
end)

lib.callback.register('gmc_jobs:siteWork', function(src)
    local s = shifts[src]
    local job = s and JOBS[s.id]
    if not job or not SITE_JOBS[s.id] or not s.site or s.id == 'hunt' then return false end
    local p, now = pos(src), os.time()
    if now - (s.lastWork or 0) < (job.workGap or 5) then return false end
    if s.siteDone >= job.perSite then return false end
    if s.id == 'pilot' then
        if s.lastWorkPos and #(p - s.lastWorkPos) < 300.0 then return false end
    else
        if #(p - s.site) > 160.0 then return false end
        if s.lastWorkPos and #(p - s.lastWorkPos) < (s.id == 'farm' and 8.0 or 2.5) then return false end
    end
    s.lastWork, s.lastWorkPos, s.siteDone, s.done = now, p, s.siteDone + 1, s.done + 1
    local amount, extra = job.pay, nil
    if s.id == 'mine' and math.random() < job.goldChance then
        amount = amount + job.goldPay
        extra = 'gold'
    end
    pay(src, amount, job.label)
    return true, amount, s.siteDone >= job.perSite, extra
end)

lib.callback.register('gmc_jobs:pilotLand', function(src)
    local s = onShift(src, 'pilot')
    local job = JOBS.pilot
    if not s or not s.site or s.siteDone < job.perSite then return false end
    if #(pos(src) - s.site) > 80.0 then return false end
    s.siteDone = 0
    s.lastWorkPos = nil
    pay(src, job.landPay, job.label)
    return true, job.landPay
end)

lib.callback.register('gmc_jobs:huntSkin', function(src, animal)
    local s = onShift(src, 'hunt')
    local job = JOBS.hunt
    local value = job.animals[animal]
    if not s or not s.site or not value then return false end
    local now = os.time()
    if now - (s.lastWork or 0) < job.workGap then return false end
    if #(pos(src) - s.site) > 500.0 then return false end
    s.lastWork, s.done = now, s.done + 1
    pay(src, value, job.label)
    return true, value
end)

-- MECHANIC SHOP ---------------------------------------------------------------
local CAR_CASES = {
    { fix = 'engine',  says = 'It started knocking and then smoke came out.',   signs = { 'Smoke from under the hood', 'Engine knocks at idle', 'Oil all over the block' } },
    { fix = 'brakes',  says = 'I almost rear-ended somebody.',                   signs = { 'Grinding when it stops', 'Pedal goes to the floor', 'Brake pads worn to the metal' } },
    { fix = 'tires',   says = 'It pulls to one side and shakes.',                signs = { 'Bald front tire', 'Wobbles over 40', 'A nail in the tread' } },
    { fix = 'trans',   says = 'It slips when I hit the gas.',                    signs = { 'Revs but barely moves', 'Clunks going into drive', 'Burnt-smelling red fluid' } },
    { fix = 'battery', says = 'It just clicks. Won\'t start.',                   signs = { 'Clicks when you turn the key', 'Dash lights flicker', 'Corrosion on the terminals' } },
    { fix = 'body',    says = 'Somebody backed into me. Runs fine.',              signs = { 'Crushed rear quarter panel', 'Taillight smashed', 'Engine sounds healthy' } },
    { fix = 'oil',     says = 'The oil light keeps coming on.',                  signs = { 'Dipstick comes out dry', 'Oil is black and gritty', 'No leaks underneath' } },
}
local CAR_FIXES = {
    engine = 'Rebuild the engine', brakes = 'Brake job', tires = 'New tires and an alignment', trans = 'Transmission work',
    battery = 'New battery', body = 'Bodywork and paint', oil = 'Oil change',
}

lib.callback.register('gmc_jobs:mechOpen', function(src)
    local s = onShift(src, 'mechshop')
    if not s then return false end
    s.shop = pos(src)
    return true
end)

lib.callback.register('gmc_jobs:mechCase', function(src)
    local s = onShift(src, 'mechshop')
    if not s or not s.shop or #(pos(src) - s.shop) > 30.0 then return false end
    local c = CAR_CASES[math.random(#CAR_CASES)]
    s.case = c
    local signs = { table.unpack(c.signs) }
    table.remove(signs, math.random(#signs))
    local list = {}
    for k, label in pairs(CAR_FIXES) do list[#list + 1] = { value = k, label = label } end
    table.sort(list, function(a, b) return a.label < b.label end)
    return true, c.says, signs, list
end)

lib.callback.register('gmc_jobs:mechFix', function(src, choice)
    local s = onShift(src, 'mechshop')
    local job = JOBS.mechshop
    if not s or not s.case or #(pos(src) - s.shop) > 30.0 then return false end
    if os.time() - s.lastPay < 12 then return false end
    local right = choice == s.case.fix
    local should = CAR_FIXES[s.case.fix]
    s.case, s.lastPay, s.done = nil, os.time(), s.done + 1
    local amount = right and job.pay or job.wrongPay
    pay(src, amount, job.label)
    return true, right, amount, should
end)

-- NEWS REPORTER ---------------------------------------------------------------
lib.callback.register('gmc_jobs:newsScene', function(src, center)
    local s = onShift(src, 'news')
    if not s or type(center) ~= 'vector3' then return false end
    s.scene, s.photos, s.interviewed = center, {}, false
    return true
end)

lib.callback.register('gmc_jobs:newsPhoto', function(src)
    local s = onShift(src, 'news')
    local job = JOBS.news
    if not s or not s.scene or #s.photos >= 3 then return false end
    local p = pos(src)
    if #(p - s.scene) > 40.0 then return false, 'Get closer to the scene.' end
    for _, q in ipairs(s.photos) do
        if #(p - q) < 6.0 then return false, 'You already have that angle. Move around.' end
    end
    s.photos[#s.photos + 1] = p
    pay(src, job.photoPay, job.label)
    return true, job.photoPay, #s.photos
end)

lib.callback.register('gmc_jobs:newsInterview', function(src)
    local s = onShift(src, 'news')
    local job = JOBS.news
    if not s or not s.scene or s.interviewed or #(pos(src) - s.scene) > 40.0 then return false end
    s.interviewed, s.done = true, s.done + 1
    pay(src, job.interviewPay, job.label)
    return true, job.interviewPay
end)

-- ARMORED TRUCK ---------------------------------------------------------------
lib.callback.register('gmc_jobs:armoredDrop', function(src)
    local s = onShift(src, 'armored')
    local job = JOBS.armored
    if not s or not s.stops or s.done < #s.stops or s.delivered then return false end
    if #(pos(src) - Config.Center.coords.xyz) > 45.0 then return false end
    s.delivered = true
    pay(src, job.deliverPay, job.label)
    return true, job.deliverPay
end)
