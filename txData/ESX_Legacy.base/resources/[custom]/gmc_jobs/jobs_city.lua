-- ===========================================================================
-- MECHANIC SHOP, NEWS REPORTER, ARMORED TRUCK GUARD (2026-12-05)
-- ===========================================================================
local A = function() return JOBS_API end
local CUSTOMER_CARS = { `asea`, `emperor`, `glendale`, `ingot`, `premier`, `primo`, `regina`, `stanier`, `tornado`, `voodoo2`, `minivan`, `rancherxl` }
local PEOPLE = { `a_m_y_business_01`, `a_f_y_business_01`, `a_m_m_bevhills_01`, `a_f_y_tourist_01`, `a_m_y_hipster_02`, `a_f_m_downtown_01`, `a_m_y_genstreet_02`, `a_m_m_salton_02` }

local function person(at, scenario)
    local model = PEOPLE[math.random(#PEOPLE)]
    if not GMC.loadModel(model) then return nil end
    local ok, safe = GetSafeCoordForPed(at.x, at.y, at.z, false, 16)
    local p = ok and safe or at
    local ped = CreatePed(4, model, p.x, p.y, p.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(model)
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    if scenario then TaskStartScenarioInPlace(ped, scenario, 0, true) end
    return ped
end

local function gone(e) return not e or not DoesEntityExist(e) end
local function del(e) if e and DoesEntityExist(e) then SetEntityAsMissionEntity(e, true, true) if IsEntityAVehicle(e) then DeleteVehicle(e) else DeleteEntity(e) end end end
local function later(e, ms) SetTimeout(ms or 40000, function() del(e) end) end

-- MECHANIC SHOP ---------------------------------------------------------------
local function customerArrives(m)
    local from = GMC.randomRoadSpot(m.shop, 120.0, 260.0)
    local car = GMC.spawnVehicleOnRoad(CUSTOMER_CARS[math.random(#CUSTOMER_CARS)], from)
    if not car then m.nextAt = GetGameTimer() + 15000 return end
    SetVehicleDamage(car, 0.0, 1.2, 0.2, 260.0, 120.0, true)
    SetVehicleEngineHealth(car, 450.0)
    local model = PEOPLE[math.random(#PEOPLE)]
    GMC.loadModel(model)
    local driver = CreatePedInsideVehicle(car, 4, model, -1, false, true)
    SetEntityAsMissionEntity(driver, true, true)
    SetBlockingOfNonTemporaryEvents(driver, true)
    SetPedKeepTask(driver, true)
    TaskVehicleDriveToCoord(driver, car, m.shop.x, m.shop.y, m.shop.z, 10.0, 0, GetEntityModel(car), 786603, 6.0, true)
    m.car, m.driver, m.stage, m.since = car, driver, 'arriving', GetGameTimer()
    GMC.notify('Mechanic Shop', 'A customer is pulling in.', 'inform')
end

local function serveCustomer(shift)
    local m, job = shift.m, shift.job
    SetVehicleDoorOpen(m.car, 4, false, false)
    local ok, says, signs, list = lib.callback.await('gmc_jobs:mechCase', false)
    if not ok then GMC.notify('Mechanic Shop', 'Work on it at your shop.', 'error') return end
    local pick = GMC.choose('What does it need?', list, ('Customer: "%s"  You find: %s.'):format(says, table.concat(signs, '. ')))
    if not pick then GMC.notify('Mechanic Shop', 'Take another look when you\'re ready.', 'inform') return end
    if not A().progress(job.workMs, 'Working on the car...', 'PROP_HUMAN_BUM_BIN') then return end
    local ok2, right, amount, should = lib.callback.await('gmc_jobs:mechFix', false, pick)
    if not ok2 then return end
    SetVehicleFixed(m.car)
    SetVehicleEngineHealth(m.car, 1000.0)
    SetVehicleDoorShut(m.car, 4, false)
    if right then
        GMC.notify('Mechanic Shop', ('Fixed it right. The customer pays $%d.'):format(amount), 'success')
    else
        GMC.notify('Mechanic Shop', ('That wasn\'t it - it needed: %s. They only pay $%d and won\'t be back.'):format(should, amount), 'error', 9000)
    end
    -- the customer drives off
    local car, driver = m.car, m.driver
    ClearPedTasks(driver)
    TaskEnterVehicle(driver, car, 10000, -1, 1.0, 1, 0)
    SetTimeout(9000, function()
        if DoesEntityExist(driver) and DoesEntityExist(car) then
            if not IsPedInVehicle(driver, car, false) then TaskWarpPedIntoVehicle(driver, car, -1) end
            TaskVehicleDriveWander(driver, car, 14.0, 786603)
        end
        later(car, 40000) later(driver, 40000)
    end)
    m.car, m.driver, m.stage, m.nextAt = nil, nil, nil, GetGameTimer() + math.random(12000, 30000)
end

EXTRA.mechshop = {
    start = function(shift)
        GMC.notify('Mechanic Shop', 'Go wherever you want your shop - a lot, a garage, the side of a road - and open it there. Customers will drive in.', 'inform', 10000)
    end,
    next = function(shift) shift.m = shift.m or {} end,
    tick = function(shift, p, ped, inVeh, driving)
        local m = shift.m
        if not m then return end
        if not m.shop then
            if not inVeh then
                return '[G] Open your shop right here', function()
                    if not lib.callback.await('gmc_jobs:mechOpen', false) then return end
                    m.shop = GetEntityCoords(PlayerPedId())
                    m.blip = GMC.blip(m.shop, 446, 5, 'Your mechanic shop', false)
                    m.nextAt = GetGameTimer() + 6000
                    GMC.notify('Mechanic Shop', 'You\'re open for business. Stay close - customers only come while you\'re here.', 'success')
                end
            end
            return
        end
        local atShop = #(p - m.shop) < 40.0
        if not m.car and atShop and GetGameTimer() > (m.nextAt or 0) then customerArrives(m) return end
        if m.car and (gone(m.car) or gone(m.driver)) then
            del(m.car) del(m.driver)
            m.car, m.driver, m.stage, m.nextAt = nil, nil, nil, GetGameTimer() + 15000
            return
        end
        if m.stage == 'arriving' then
            local cp = GetEntityCoords(m.car)
            local close = #(cp - m.shop) < 12.0 and GetEntitySpeed(m.car) < 1.0
            if not close and GetGameTimer() - m.since > 70000 then
                -- stuck in traffic: it shows up anyway
                local ok, safe = GetSafeCoordForPed(m.shop.x + 5.0, m.shop.y, m.shop.z, false, 16)
                local at = ok and safe or (m.shop + vector3(5.0, 0.0, 0.0))
                SetEntityCoords(m.car, at.x, at.y, at.z, false, false, false, false)
                close = true
            end
            if close then
                TaskLeaveVehicle(m.driver, m.car, 0)
                SetTimeout(2500, function()
                    if DoesEntityExist(m.driver or 0) then TaskStartScenarioInPlace(m.driver, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true) end
                end)
                m.stage = 'waiting'
            end
        elseif m.stage == 'waiting' and not inVeh and #(p - GetEntityCoords(m.car)) < 4.0 then
            return '[G] Look the car over', function() serveCustomer(shift) end
        end
    end,
    stop = function(shift)
        local m = shift.m
        if not m then return end
        del(m.car) del(m.driver)
        GMC.removeBlip(m.blip)
        shift.m = nil
    end,
}

-- NEWS REPORTER ---------------------------------------------------------------
local STORIES = { 'Bad wreck - get pictures before they tow it', 'Crash with injuries - the desk wants it for the 6 o\'clock', 'Pile-up - get the shot and a witness', 'Hit and run - find somebody who saw it' }

local function buildScene(n)
    local spot = n.spot
    n.car = GMC.spawnVehicleOnRoad(CUSTOMER_CARS[math.random(#CUSTOMER_CARS)], spot)
    if n.car then
        SetVehicleDamage(n.car, 0.0, 1.5, 0.3, 900.0, 600.0, true)
        SetVehicleDamage(n.car, -0.6, 1.2, 0.2, 700.0, 400.0, true)
        SetVehicleEngineHealth(n.car, 150.0)
        SetVehicleDoorBroken(n.car, 4, false)
        SetVehicleIndicatorLights(n.car, 0, true) SetVehicleIndicatorLights(n.car, 1, true)
        n.center = GetEntityCoords(n.car)
    else
        n.center = spot
    end
    n.people = {}
    for i = 1, 3 do
        local a = (i / 3) * 2 * math.pi
        local q = person(n.center + vector3(math.cos(a) * 7.0, math.sin(a) * 7.0, 0.0), i == 1 and 'WORLD_HUMAN_STAND_MOBILE' or 'WORLD_HUMAN_STAND_IMPATIENT')
        if q then
            TaskTurnPedToFaceCoord(q, n.center.x, n.center.y, n.center.z, 1000)
            n.people[#n.people + 1] = q
        end
    end
    lib.callback.await('gmc_jobs:newsScene', false, n.center)
    n.photos = 0
end

local function clearScene(n)
    if not n then return end
    later(n.car, 20000)
    for _, q in ipairs(n.people or {}) do later(q, 20000) end
end

EXTRA.news = {
    start = function(shift)
        local v = shift.veh
        if v and DoesEntityExist(v) and GetVehicleLiveryCount(v) > 0 then SetVehicleLivery(v, 0) end
    end,
    next = function(shift)
        clearScene(shift.n)
        local from = shift.veh and GetEntityCoords(shift.veh) or GetEntityCoords(PlayerPedId())
        local spot = GMC.randomRoadSpot(from, shift.job.minDist, shift.job.maxDist)
        shift.n = { spot = spot }
        A().setTarget(spot, 'Weazel News: the story')
        GMC.notify('Weazel News desk', STORIES[math.random(#STORIES)] .. '. It\'s on your map.', 'warning', 9000)
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local n = shift.n
        if not n then return end
        if not n.center and #(p - n.spot) < 150.0 then buildScene(n) return end
        if not n.center or inVeh then return end
        local d = #(p - n.center)
        if d > 40.0 then return end
        if n.photos < 3 then
            return ('[G] Take a photo (%d of 3)'):format(n.photos + 1), function()
                TaskTurnPedToFaceCoord(PlayerPedId(), n.center.x, n.center.y, n.center.z, 800)
                Wait(800)
                if not A().progress(3500, 'Framing the shot...', 'WORLD_HUMAN_PAPARAZZI') then return end
                local ok, amount, count = lib.callback.await('gmc_jobs:newsPhoto', false)
                if ok then
                    n.photos = count
                    GMC.notify('Weazel News', count < 3 and ('Got it. +$%d. Move around for a different angle.'):format(amount) or ('Got it. +$%d. Now find a witness to talk to.'):format(amount), 'success')
                else
                    GMC.notify('Weazel News', amount or 'Try another angle.', 'error')
                end
            end
        end
        for _, q in ipairs(n.people or {}) do
            if DoesEntityExist(q) and not IsEntityDead(q) and #(p - GetEntityCoords(q)) < 2.5 then
                return '[G] Interview the witness', function()
                    TaskTurnPedToFaceEntity(PlayerPedId(), q, 800)
                    TaskTurnPedToFaceEntity(q, PlayerPedId(), 800)
                    if not A().progress(6000, 'Getting their story...', 'WORLD_HUMAN_CLIPBOARD') then return end
                    local ok, amount = lib.callback.await('gmc_jobs:newsInterview', false)
                    if ok then
                        GMC.notify('Weazel News', ('Story filed. +$%d. The desk has another one for you.'):format(amount), 'success')
                        A().next()
                    end
                end
            end
        end
        return 'Find a witness and interview them'
    end,
    stop = function(shift) clearScene(shift.n) shift.n = nil end,
}

-- ARMORED TRUCK GUARD ---------------------------------------------------------
local ROBBERS = { `g_m_y_lost_01`, `g_m_y_mexgoon_03`, `a_m_y_stbla_01`, `g_m_y_ballasout_01` }

local function ambush(shift)
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    GMC.notify('Armored Truck', 'ROBBERY! They\'re coming for the bags!', 'error')
    shift.robbers = shift.robbers or {}
    for i = 1, 2 do
        local model = ROBBERS[math.random(#ROBBERS)]
        if GMC.loadModel(model) then
            local a = math.random() * 2 * math.pi
            local ok, safe = GetSafeCoordForPed(p.x + math.cos(a) * 30.0, p.y + math.sin(a) * 30.0, p.z, false, 16)
            local at = ok and safe or (p + vector3(25.0, 0.0, 0.0))
            local r = CreatePed(4, model, at.x, at.y, at.z, 0.0, false, true)
            SetModelAsNoLongerNeeded(model)
            SetEntityAsMissionEntity(r, true, true)
            GiveWeaponToPed(r, `WEAPON_PISTOL`, 60, false, true)
            SetPedAccuracy(r, 22)
            SetPedCombatAttributes(r, 46, true)
            TaskCombatPed(r, me, 0, 16)
            shift.robbers[#shift.robbers + 1] = r
            later(r, 150000)
        end
    end
end

EXTRA.armored = {
    start = function(shift) lib.callback.await('gmc_jobs:gear', false) end,
    next = function(shift)
        if shift.index <= #(shift.stops or {}) then
            A().setTarget(shift.stops[shift.index], ('Cash pickup %d of %d'):format(shift.index, #shift.stops))
        else
            A().setTarget(Config.Center.coords.xyz, 'City Hall cash office (drop the bags)')
            GMC.notify('Armored Truck', 'That\'s all the bags. Get them to the cash office at City Hall.', 'inform')
        end
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local job = shift.job
        if shift.index <= #(shift.stops or {}) then
            local stop = shift.stops[shift.index]
            if not inVeh and #(p - stop) < 6.0 then
                return '[G] Collect the cash bag', function()
                    if not A().progress(5000, 'Signing for the bag...', 'PROP_HUMAN_BUM_BIN') then return end
                    local ok, amount = lib.callback.await('gmc_jobs:storeStop', false, shift.index)
                    if not ok then GMC.notify(job.label, 'Get inside, up to the counter.', 'error') return end
                    GMC.notify(job.label, ('Bag collected. +$%d.'):format(amount), 'success')
                    if math.random() < job.ambush then ambush(shift) end
                    shift.index = shift.index + 1
                    EXTRA.armored.next(shift)
                end
            elseif inVeh and #(p - stop) < 40.0 then
                return 'Park and walk the bag out of the store'
            end
        elseif driving and #(p - Config.Center.coords.xyz) < 40.0 then
            return '[G] Drop the cash at the cash office', function()
                if not A().progress(5000, 'Unloading the bags...', nil) then return end
                local ok, amount = lib.callback.await('gmc_jobs:armoredDrop', false)
                if ok then A().endShift(('All the cash is in. +$%d. Your pistol goes back in the locker.'):format(amount), 'success')
                else GMC.notify(job.label, 'Pull up closer to City Hall.', 'error') end
            end
        end
    end,
    stop = function(shift)
        for _, r in ipairs(shift.robbers or {}) do if DoesEntityExist(r) and not IsEntityDead(r) then del(r) end end
        shift.robbers = nil
    end,
}
