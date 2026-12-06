-- ===========================================================================
-- POLICE OFFICER (2026-12-05). Calls come over the radio: a suspicious car, a
-- street fight, an armed robber. When you roll up the suspect does what the
-- server decided - gives up, runs, swings at you or shoots. Run them down,
-- cuff them, put them in the back and book them at Bolingbroke.
-- ===========================================================================
local A = function() return JOBS_API end
EMS_CLAIMED = EMS_CLAIMED or {}
local SUSPECTS = { `g_m_y_mexgoon_02`, `a_m_y_stbla_01`, `a_m_y_methhead_01`, `a_m_m_hillbilly_01`, `g_m_y_ballaorig_01`, `a_m_y_genstreet_01`, `a_m_y_soucent_02`, `a_m_m_tramp_01` }
local CARS = { `asea`, `emperor`, `primo`, `stanier`, `tornado`, `voodoo2`, `buccaneer`, `manana`, `peyote` }

local function loadDict(d) return GMC.loadAnimDict and GMC.loadAnimDict(d) end

local function makeSuspect(at, inCar)
    local model = SUSPECTS[math.random(#SUSPECTS)]
    if not GMC.loadModel(model) then return nil end
    local ped
    if inCar then
        ped = CreatePedInsideVehicle(inCar, 4, model, -1, false, true)
    else
        local ok, safe = GetSafeCoordForPed(at.x, at.y, at.z, false, 16)
        local p = ok and safe or at
        ped = CreatePed(4, model, p.x, p.y, p.z, math.random(0, 359) + 0.0, false, true)
    end
    SetModelAsNoLongerNeeded(model)
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedKeepTask(ped, true)
    EMS_CLAIMED[ped] = true -- the city ambulance leaves your suspect alone
    return ped
end

local function cleanupCall(c)
    if not c then return end
    for _, e in ipairs({ c.ped, c.other }) do
        if e and DoesEntityExist(e) then EMS_CLAIMED[e] = nil DeleteEntity(e) end
    end
    if c.car and DoesEntityExist(c.car) then
        local car = c.car
        SetTimeout(30000, function() if DoesEntityExist(car) then SetEntityAsMissionEntity(car, true, true) DeleteVehicle(car) end end)
    end
end

local function handsUp(ped)
    ClearPedTasks(ped)
    TaskHandsUp(ped, -1, PlayerPedId(), -1, true)
end

local function subdue(c, how)
    c.stage = 'subdued'
    RemoveAllPedWeapons(c.ped, true)
    SetEntityInvincible(c.ped, true)
    if how == 'down' then
        SetPedToRagdoll(c.ped, 5000, 5000, 0, false, false, false)
        SetTimeout(5000, function() if DoesEntityExist(c.ped) and c.stage == 'subdued' then handsUp(c.ped) end end)
    else
        handsUp(c.ped)
    end
end

local function resolve(shift, what)
    local ok, amount, msg = lib.callback.await('gmc_jobs:policeResolve', false, what)
    if ok then
        GMC.notify('Police', ('%s%s'):format(msg, amount > 0 and (' +$%d.'):format(amount) or ''), amount > 0 and 'success' or 'error', 9000)
    end
    cleanupCall(shift.c)
    shift.c = nil
    A().next()
end

local function drop(shift, why)
    lib.callback.await('gmc_jobs:policeDrop', false)
    GMC.notify('Dispatch', why, 'inform')
    cleanupCall(shift.c)
    shift.c = nil
    A().next()
end

-- the suspect reacts once you roll up
local function react(c)
    local me = PlayerPedId()
    c.reacted = true
    if c.other and DoesEntityExist(c.other) then
        ClearPedTasks(c.other)
        TaskSmartFleePed(c.other, me, 200.0, -1, false, false)
        SetTimeout(30000, function() if c.other and DoesEntityExist(c.other) then DeleteEntity(c.other) end end)
    end
    SetEntityInvincible(c.ped, false)
    if c.outcome == 'surrender' then
        if c.car then TaskLeaveVehicle(c.ped, c.car, 0) Wait(1500) end
        subdue(c, 'hands')
        GMC.notify('Police', 'They put their hands up.', 'inform')
    elseif c.outcome == 'run' then
        if c.car and IsPedInVehicle(c.ped, c.car, false) then
            SetVehicleEngineOn(c.car, true, true, false)
            TaskVehicleDriveWander(c.ped, c.car, 38.0, 1074528293)
            c.stage = 'pursuit'
            GMC.notify('Police', 'They floor it! Stay on them.', 'warning')
        else
            TaskSmartFleePed(c.ped, me, 600.0, -1, false, false)
            c.stage = 'chase'
            GMC.notify('Police', 'Runner! Get close and tackle them.', 'warning')
        end
    elseif c.outcome == 'fight' then
        RemoveAllPedWeapons(c.ped, true)
        SetPedCombatAttributes(c.ped, 46, true)
        TaskCombatPed(c.ped, me, 0, 16)
        c.stage = 'fighting'
        GMC.notify('Police', 'They\'re squaring up to you. Put them down.', 'warning')
    elseif c.outcome == 'shoot' then
        GiveWeaponToPed(c.ped, `WEAPON_PISTOL`, 60, false, true)
        SetPedAccuracy(c.ped, 20)
        SetPedCombatAttributes(c.ped, 46, true)
        TaskCombatPed(c.ped, me, 0, 16)
        c.stage = 'fighting'
        GMC.notify('Police', 'SHOTS FIRED!', 'error')
    end
end

local function spawnScene(shift)
    local c = shift.c
    if c.kind == 'stop' then
        local model = CARS[math.random(#CARS)]
        c.car = GMC.spawnVehicleOnRoad(model, c.spot)
        if not c.car then return end
        SetVehicleEngineOn(c.car, true, true, false)
        c.ped = makeSuspect(c.spot, c.car)
    else
        c.ped = makeSuspect(c.spot)
        SetEntityInvincible(c.ped, true) -- until you get there
        if c.kind == 'fight' then
            c.other = makeSuspect(GetEntityCoords(c.ped) + vector3(1.5, 0.0, 0.0))
            if c.other then
                SetEntityInvincible(c.other, true)
                TaskCombatPed(c.ped, c.other, 0, 16)
                TaskCombatPed(c.other, c.ped, 0, 16)
            end
        else
            GiveWeaponToPed(c.ped, `WEAPON_PISTOL`, 60, false, false)
            TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_DRUG_DEALER_HARD', 0, true)
        end
    end
    c.stage = 'waiting'
end

EXTRA.police = {
    start = function(shift)
        SetMaxWantedLevel(0)
        ClearPlayerWantedLevel(PlayerId())
        SetPoliceIgnorePlayer(PlayerId(), true)
        lib.callback.await('gmc_jobs:policeGear', false)
        GMC.notify('Police', 'You\'re sworn in for the shift: cruiser out front, a taser and a nightstick on your belt. Calls come over the radio.', 'success', 10000)
    end,
    next = function(shift)
        local ok, kind, outcome, text = lib.callback.await('gmc_jobs:policeCall', false)
        if not ok then return end
        local from = shift.veh and GetEntityCoords(shift.veh) or GetEntityCoords(PlayerPedId())
        local spot = GMC.randomRoadSpot(from, shift.job.minDist, shift.job.maxDist)
        shift.c = { kind = kind, outcome = outcome, spot = spot, stage = 'respond' }
        A().setTarget(spot, kind == 'stop' and 'Call: suspicious vehicle' or (kind == 'fight' and 'Call: street fight' or 'Call: armed robbery suspect'))
        GMC.notify('Dispatch', text, 'warning', 9000)
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local c, veh, job = shift.c, shift.veh, shift.job
        if not c then return end
        if c.stage == 'respond' and #(p - c.spot) < 150.0 then spawnScene(shift) end
        if not c.ped or not DoesEntityExist(c.ped) then
            if c.stage ~= 'respond' then drop(shift, 'Dispatch lost track of that one. Next call.') end
            return
        end
        local sp = GetEntityCoords(c.ped)
        local d = #(p - sp)
        -- dead suspect
        if IsEntityDead(c.ped) and c.stage ~= 'transport' then
            resolve(shift, 'killed')
            return
        end
        if c.stage == 'waiting' then
            if c.kind == 'stop' then
                if not inVeh and d < 3.5 then
                    return '[G] Talk to the driver', function()
                        if not A().progress(4000, 'License and registration...', 'CODE_HUMAN_POLICE_INVESTIGATE') then return end
                        if c.outcome == 'clean' then
                            TaskVehicleDriveWander(c.ped, c.car, 12.0, 786603)
                            resolve(shift, 'clean')
                        else
                            GMC.notify('Police', 'The name comes back with a warrant.', 'warning')
                            A().clearTarget()
                            react(c)
                        end
                    end
                end
            elseif d < 25.0 then
                A().clearTarget()
                react(c)
            end
        elseif c.stage == 'pursuit' then
            if d > 450.0 then drop(shift, 'You lost them. They\'ll turn up again. Next call.') return end
            local speed = c.car and DoesEntityExist(c.car) and GetEntitySpeed(c.car) or 0.0
            if speed < 1.0 then c.still = (c.still or 0) + 1 else c.still = 0 end
            if (c.still or 0) > 6 or (c.car and GetVehicleEngineHealth(c.car) < 200.0) then
                TaskLeaveVehicle(c.ped, c.car, 256)
                Wait(1200)
                if math.random() < 0.5 then
                    subdue(c, 'hands')
                    GMC.notify('Police', 'They give up.', 'inform')
                else
                    TaskSmartFleePed(c.ped, PlayerPedId(), 600.0, -1, false, false)
                    c.stage = 'chase'
                    GMC.notify('Police', 'Bailed out on foot! Go get them.', 'warning')
                end
            end
        elseif c.stage == 'chase' then
            if d > 300.0 then drop(shift, 'They got away on foot. Next call.') return end
            if not inVeh and d < 3.0 then
                return '[G] Tackle them', function()
                    if #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(c.ped)) > 3.5 then return end
                    subdue(c, 'down')
                    GMC.notify('Police', 'Down they go.', 'success')
                end
            end
        elseif c.stage == 'fighting' then
            local hp = GetEntityHealth(c.ped)
            if hp < 150 then
                subdue(c, 'down')
                GMC.notify('Police', 'Suspect is down. Cuff them.', 'success')
            end
        elseif c.stage == 'subdued' then
            if not inVeh and d < 2.0 then
                return '[G] Cuff them', function()
                    if not A().progress(3000, 'Cuffing...', nil) then return end
                    ClearPedTasksImmediately(c.ped)
                    SetEnableHandcuffs(c.ped, true)
                    if loadDict('mp_arresting') then TaskPlayAnim(c.ped, 'mp_arresting', 'idle', 8.0, -8.0, -1, 49, 0, false, false, false) end
                    TaskFollowToOffsetOfEntity(c.ped, PlayerPedId(), 0.0, -1.2, 0.0, 1.0, -1, 1.0, true)
                    c.stage = 'cuffed'
                    GMC.notify('Police', 'Cuffed. Walk them to the cruiser.', 'success')
                end
            end
        elseif c.stage == 'cuffed' then
            if veh and not inVeh and #(p - GetEntityCoords(veh)) < 6.0 then
                return '[G] Put them in the back', function()
                    TaskEnterVehicle(c.ped, veh, 8000, 1, 1.0, 1, 0)
                    local untilT = GetGameTimer() + 8000
                    while GetGameTimer() < untilT and not IsPedInVehicle(c.ped, veh, false) do Wait(300) end
                    if not IsPedInVehicle(c.ped, veh, false) then TaskWarpPedIntoVehicle(c.ped, veh, 1) end
                    c.stage = 'transport'
                    A().setTarget(job.booking.at, job.booking.label)
                    GMC.notify('Police', 'Take them to Bolingbroke for booking - it\'s on your map.', 'inform')
                end
            end
        elseif c.stage == 'transport' then
            if driving and #(p - job.booking.at) < job.bookRadius then
                return '[G] Book the suspect', function()
                    if not A().progress(5000, 'Booking...', nil) then return end
                    resolve(shift, 'book')
                end
            end
        end
    end,
    stop = function(shift)
        cleanupCall(shift.c)
        shift.c = nil
        SetMaxWantedLevel(5)
        SetPoliceIgnorePlayer(PlayerId(), false)
    end,
}
