-- ===========================================================================
-- TAXI DRIVER and BUS DRIVER (2026-12-05)
-- ===========================================================================
local A = function() return JOBS_API end
local FARES = { `a_m_y_business_01`, `a_f_y_business_01`, `a_m_m_bevhills_01`, `a_f_y_tourist_01`, `a_m_y_hipster_02`, `a_f_m_downtown_01`, `a_m_y_genstreet_02`, `a_f_y_eastsa_03` }

local function spawnPedNear(at, scenario)
    local model = FARES[math.random(#FARES)]
    if not GMC.loadModel(model) then return nil end
    local ok, safe = GetSafeCoordForPed(at.x + math.random(-4, 4), at.y + math.random(-4, 4), at.z, false, 16)
    local p = ok and safe or at
    local ped = CreatePed(4, model, p.x, p.y, p.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(model)
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    if scenario then TaskStartScenarioInPlace(ped, scenario, 0, true) end
    return ped
end

local function walkOff(ped, after)
    if not DoesEntityExist(ped) then return end
    TaskWanderStandard(ped, 10.0, 10)
    SetTimeout(after or 25000, function() if DoesEntityExist(ped) then DeleteEntity(ped) end end)
end

local function stopped(veh) return GetEntitySpeed(veh) < 1.5 end

-- TAXI ----------------------------------------------------------------------
EXTRA.taxi = {
    next = function(shift)
        local job = shift.job
        local from = shift.veh and GetEntityCoords(shift.veh) or GetEntityCoords(PlayerPedId())
        local spot = GMC.randomRoadSpot(from, job.minDist, job.maxDist)
        shift.t = { stage = 'pickup', spot = spot }
        A().setTarget(spot, 'Taxi fare waiting')
        GMC.notify('Dispatch', 'Somebody called a cab. The pickup is on your map.', 'inform')
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local t, veh = shift.t, shift.veh
        if not t then return end
        if t.stage == 'pickup' then
            if not t.ped and #(p - t.spot) < 150.0 then t.ped = spawnPedNear(t.spot, 'WORLD_HUMAN_STAND_MOBILE') end
            if t.ped and driving and #(GetEntityCoords(veh) - GetEntityCoords(t.ped)) < 18.0 and stopped(veh) then
                return '[G] Honk - pick up your fare', function()
                    StartVehicleHorn(veh, 600, `HELDDOWN`, false)
                    ClearPedTasks(t.ped)
                    TaskEnterVehicle(t.ped, veh, 15000, 2, 1.2, 1, 0)
                    local untilT = GetGameTimer() + 15000
                    while GetGameTimer() < untilT and not IsPedInVehicle(t.ped, veh, false) do Wait(300) end
                    if not IsPedInVehicle(t.ped, veh, false) then TaskWarpPedIntoVehicle(t.ped, veh, 2) end
                    if not lib.callback.await('gmc_jobs:taxiPickup', false) then return end
                    local dest = GMC.randomRoadSpot(GetEntityCoords(veh), shift.job.tripMin, shift.job.tripMax)
                    t.stage, t.dest, t.health = 'ride', dest, GetVehicleBodyHealth(veh)
                    A().setTarget(dest, 'Drop your fare here')
                    GMC.notify('Fare', 'They tell you where they\'re going - it\'s on your map. Drive smooth for a tip.', 'inform')
                end
            end
        elseif t.stage == 'ride' then
            if not DoesEntityExist(t.ped) or IsEntityDead(t.ped) then
                GMC.notify('Taxi', 'You lost your fare.', 'error') shift.t = nil A().next() return
            end
            if driving and #(p - t.dest) < 22.0 and stopped(veh) then
                return '[G] Let your fare out', function()
                    local smooth = (t.health - GetVehicleBodyHealth(veh)) < 40.0
                    TaskLeaveVehicle(t.ped, veh, 0)
                    Wait(1500)
                    local ok, fare, tip = lib.callback.await('gmc_jobs:taxiDrop', false, smooth)
                    walkOff(t.ped)
                    if ok then
                        GMC.notify('Taxi', tip > 0 and ('Fare $%d + $%d tip. Smooth ride.'):format(fare, tip) or ('Fare $%d. No tip - they didn\'t like the ride.'):format(fare), 'success')
                    else
                        GMC.notify('Taxi', 'That\'s not far enough to charge for.', 'error')
                    end
                    shift.t = nil
                    A().next()
                end
            end
        end
    end,
    stop = function(shift)
        if shift.t and shift.t.ped and DoesEntityExist(shift.t.ped) then DeleteEntity(shift.t.ped) end
        shift.t = nil
    end,
}

-- BUS -----------------------------------------------------------------------
local function freeSeat(veh)
    for seat = 0, GetVehicleMaxNumberOfPassengers(veh) - 1 do
        if IsVehicleSeatFree(veh, seat) then return seat end
    end
end

EXTRA.bus = {
    next = function(shift)
        local job = shift.job
        shift.b = shift.b or { riders = {} }
        local from = shift.veh and GetEntityCoords(shift.veh) or GetEntityCoords(PlayerPedId())
        local spot = GMC.randomRoadSpot(from, job.minDist, job.maxDist)
        shift.b.spot, shift.b.waiting = spot, nil
        A().setTarget(spot, ('Bus stop %d of %d'):format(shift.index, job.stops))
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local b, veh = shift.b, shift.veh
        if not b or not b.spot then return end
        if not b.waiting and #(p - b.spot) < 130.0 then
            b.waiting = {}
            for _ = 1, math.random(0, 3) do
                local w = spawnPedNear(b.spot, 'PROP_HUMAN_SEAT_BUS_STOP_WAIT')
                if w then b.waiting[#b.waiting + 1] = w end
            end
        end
        if driving and #(p - b.spot) < 20.0 and stopped(veh) then
            return '[G] Open the doors', function()
                -- some get off
                for i = #b.riders, 1, -1 do
                    local r = b.riders[i]
                    if not DoesEntityExist(r) then table.remove(b.riders, i)
                    elseif math.random() < 0.5 then
                        TaskLeaveVehicle(r, veh, 0)
                        table.remove(b.riders, i)
                        SetTimeout(2500, function() walkOff(r) end)
                    end
                end
                -- the ones waiting get on
                for _, w in ipairs(b.waiting or {}) do
                    local seat = freeSeat(veh)
                    if DoesEntityExist(w) and seat then
                        ClearPedTasks(w)
                        TaskEnterVehicle(w, veh, 9000, seat, 1.0, 1, 0)
                        b.riders[#b.riders + 1] = w
                    elseif DoesEntityExist(w) then DeleteEntity(w) end
                end
                if not A().progress(7000, 'Doors open...', nil) then return end
                for _, r in ipairs(b.riders) do
                    if DoesEntityExist(r) and not IsPedInVehicle(r, veh, false) then
                        local seat = freeSeat(veh)
                        if seat then TaskWarpPedIntoVehicle(r, veh, seat) else DeleteEntity(r) end
                    end
                end
                b.waiting = nil
                local ok, amount, finished = lib.callback.await('gmc_jobs:routeStop', false)
                if ok then
                    GMC.notify('Bus', ('+$%d to your bank.'):format(amount), 'success')
                    if finished then A().endShift('Route complete. Bring it back anytime - talk to the Job Center for another route.', 'success') return end
                else
                    GMC.notify('Bus', 'That stop doesn\'t count - too close to the last one.', 'error')
                end
                A().next()
            end
        end
    end,
    stop = function(shift)
        local b = shift.b
        if not b then return end
        for _, r in ipairs(b.riders or {}) do if DoesEntityExist(r) then DeleteEntity(r) end end
        for _, w in ipairs(b.waiting or {}) do if DoesEntityExist(w) then DeleteEntity(w) end end
        shift.b = nil
    end,
}
