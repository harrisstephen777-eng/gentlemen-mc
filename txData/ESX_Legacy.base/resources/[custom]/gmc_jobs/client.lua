EXTRA = EXTRA or {} -- more job types (jobs_*.lua): { start, next, tick, stop }
local KEY = Config.ActionKey
local C = Config.Center
local shift = nil -- { job, veh, vehBlip, stops, index, target, targetBlip, car, carBlip, hooked }
local clerk = nil

local BROKEN_CARS = { `asea`, `emperor`, `glendale`, `ingot`, `premier`, `primo`, `regina`, `stanier`, `tornado`, `voodoo2` }

-- Clerk at the Job Center ----------------------------------------------------

CreateThread(function()
    GMC.blip(C.coords, 407, 2, C.label, false)
    while true do
        Wait(1000)
        local dist = #(GetEntityCoords(PlayerPedId()) - C.coords.xyz)
        if dist < 100.0 and not (clerk and DoesEntityExist(clerk)) then
            if GMC.loadModel(C.model) then
                local z = GMC.groundZ(C.coords.x, C.coords.y, C.coords.z)
                clerk = CreatePed(4, C.model, C.coords.x, C.coords.y, z, C.coords.w, false, true)
                SetEntityInvincible(clerk, true)
                FreezeEntityPosition(clerk, true)
                SetBlockingOfNonTemporaryEvents(clerk, true)
                TaskStartScenarioInPlace(clerk, C.scenario, 0, true)
                SetModelAsNoLongerNeeded(C.model)
            end
        elseif dist > 130.0 and clerk then
            DeleteEntity(clerk)
            clerk = nil
        end
    end
end)

-- Shift helpers --------------------------------------------------------------

local function clearTarget()
    if not shift then return end
    GMC.removeBlip(shift.targetBlip)
    shift.targetBlip = nil
end

local function deleteCar()
    if shift and shift.car and DoesEntityExist(shift.car) then
        if shift.veh and DoesEntityExist(shift.veh) and shift.hooked then
            DetachVehicleFromTowTruck(shift.veh, shift.car)
        end
        SetEntityAsMissionEntity(shift.car, true, true)
        DeleteVehicle(shift.car)
    end
    if shift then
        GMC.removeBlip(shift.carBlip)
        shift.car, shift.carBlip, shift.hooked = nil, nil, false
    end
end

local function endShift(msg, kind)
    if not shift then return end
    clearTarget()
    deleteCar()
    if EXTRA[shift.job.type] and EXTRA[shift.job.type].stop then pcall(EXTRA[shift.job.type].stop, shift) end
    if shift.patient and DoesEntityExist(shift.patient) then
        EMS_CLAIMED[shift.patient] = nil
        if shift.ownPatient then DeleteEntity(shift.patient) else SetEntityAsNoLongerNeeded(shift.patient) end
    end
    GMC.removeBlip(shift.vehBlip)
    if shift.veh and DoesEntityExist(shift.veh) then
        SetEntityAsMissionEntity(shift.veh, true, true)
        DeleteVehicle(shift.veh)
    end
    TriggerServerEvent('gmc_jobs:quit')
    shift = nil
    GMC.prompt(nil)
    if msg then GMC.notify('Job Center', msg, kind or 'inform') end
end

local function setTarget(coords, label)
    clearTarget()
    shift.target = coords
    shift.targetBlip = GMC.blip(coords, 1, 5, label, true)
end

local function progress(ms, label, scenario)
    local ped = PlayerPedId()
    if scenario then TaskStartScenarioInPlace(ped, scenario, 0, true) end
    local ok = lib.progressBar({
        duration = ms, label = label, canCancel = true,
        disable = { move = true, car = true, combat = true },
    })
    if scenario then ClearPedTasks(ped) end
    return ok
end

-- PARAMEDIC (2026-12-05) -----------------------------------------------------
EMS_CLAIMED = EMS_CLAIMED or {} -- bodies a paramedic is on (the city ambulances leave those alone)
local CASUALTY = { `a_m_y_genstreet_01`, `a_m_m_skater_01`, `a_f_y_tourist_01`, `a_m_m_business_01`, `a_m_y_stbla_02`, `a_f_m_downtown_01`, `a_m_m_salton_02`, `a_f_y_hipster_02` }

local function findRealBody(from, maxD)
    local best, bd = nil, maxD
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and IsPedHuman(ped) and IsPedDeadOrDying(ped, true) and not EMS_CLAIMED[ped] then
            local d = #(GetEntityCoords(ped) - from)
            if d > 60.0 and d < bd then best, bd = ped, d end
        end
    end
    return best
end

local function emsNewCall()
    local from = GetEntityCoords(PlayerPedId())
    local body = findRealBody(from, 900.0)
    shift.patient, shift.ownPatient, shift.stage, shift.dest, shift.signs = nil, false, 'drive', nil, nil
    if body then
        SetEntityAsMissionEntity(body, true, true)
        EMS_CLAIMED[body] = true
        shift.patient = body
        setTarget(GetEntityCoords(body), '911 call: somebody down')
    else
        setTarget(GMC.randomRoadSpot(from, shift.job.minDist, shift.job.maxDist), '911 call: somebody down')
    end
    lib.callback.await('gmc_jobs:emsCall', false, body ~= nil)
    GMC.notify('Dispatch', 'Person down - the call is on your map. Get there, load them up and get them to the hospital.', 'warning', 8000)
end

local function spawnCasualty()
    local model = CASUALTY[math.random(#CASUALTY)]
    if not GMC.loadModel(model) then return end
    local t = shift.target
    local ok, safe = GetSafeCoordForPed(t.x, t.y, t.z, false, 16)
    local at = ok and safe or t
    local ped = CreatePed(4, model, at.x, at.y, at.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(model)
    SetEntityAsMissionEntity(ped, true, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    ApplyPedDamagePack(ped, 'BigHitByVehicle', 0.0, 1.0)
    if GMC.loadAnimDict('dead') then TaskPlayAnim(ped, 'dead', 'dead_a', 8.0, 8.0, -1, 1, 0, false, false, false) end
    shift.patient, shift.ownPatient = ped, true
    EMS_CLAIMED[ped] = true
end

local function nearestDrop(list, from)
    local best, bd = list[1], 1e9
    for _, d in ipairs(list) do local dd = #(d.at - from) if dd < bd then best, bd = d, dd end end
    return best
end

local function emsLoad()
    local job = shift.job
    TaskTurnPedToFaceEntity(PlayerPedId(), shift.patient, 800)
    Wait(800)
    if not progress(job.checkMs, 'Checking the patient...', 'CODE_HUMAN_MEDIC_KNEEL') then return end
    local ok, alive, signs = lib.callback.await('gmc_jobs:emsCheck', false)
    if not ok then return end
    GMC.notify('Patient', ('You find: %s.'):format(table.concat(signs, '. ')), alive and 'warning' or 'inform', 9000)
    local veh = shift.veh
    if not (veh and DoesEntityExist(veh)) or #(GetEntityCoords(veh) - GetEntityCoords(shift.patient)) > 25.0 then
        GMC.notify('Paramedic', 'Bring the ambulance closer, then load them.', 'error')
        shift.stage = 'check'
        return
    end
    if not lib.progressBar({ duration = job.loadMs, label = 'Loading them onto the stretcher...', canCancel = true, disable = { move = true, car = true, combat = true } }) then
        shift.stage = 'check'
        return
    end
    local ok2, seconds, label = lib.callback.await('gmc_jobs:emsLoad', false)
    if not ok2 then return end
    EMS_CLAIMED[shift.patient] = nil
    SetEntityAsMissionEntity(shift.patient, true, true)
    DeleteEntity(shift.patient)
    shift.patient, shift.ownPatient, shift.stage = nil, false, 'deliver'
    shift.deadline = seconds and (GetGameTimer() + seconds * 1000) or nil
    local d = nearestDrop(Config.Hospitals, GetEntityCoords(PlayerPedId()))
    setTarget(d.at, d.label)
    if seconds then
        GMC.notify('Paramedic', ('They\'re hanging on. Get them to %s before they go - about %d:%02d.'):format(d.label, seconds // 60, seconds % 60), 'warning', 9000)
    else
        GMC.notify('Paramedic', ('No saving this one. Take them to %s.'):format(d.label), 'inform', 8000)
    end
end

-- the clock on the patient's life, on screen while you drive
CreateThread(function()
    while true do
        local sleep = 500
        if shift and shift.deadline and shift.stage == 'deliver' then
            sleep = 0
            local left = math.max(0, (shift.deadline - GetGameTimer()) // 1000)
            SetTextFont(4) SetTextScale(0.0, 0.62) SetTextOutline()
            SetTextColour(left > 30 and 255 or 255, left > 30 and 255 or 70, left > 30 and 255 or 70, 255)
            BeginTextCommandDisplayText('STRING')
            AddTextComponentSubstringPlayerName(left > 0 and ('PATIENT: %d:%02d'):format(left // 60, left % 60) or 'PATIENT: no pulse')
            EndTextCommandDisplayText(0.45, 0.06)
        end
        Wait(sleep)
    end
end)

local function nextTarget()
    local job = shift.job
    if job.type == 'ems' then emsNewCall() return end
    if EXTRA[job.type] then EXTRA[job.type].next(shift) return end
    if job.type == 'stores' then
        setTarget(shift.stops[shift.index], ('%s: stop %d of %d'):format(job.label, shift.index, #shift.stops))
    elseif job.type == 'route' then
        local from = shift.veh and GetEntityCoords(shift.veh) or GetEntityCoords(PlayerPedId())
        local node = GMC.randomRoadSpot(from, job.minDist, job.maxDist)
        setTarget(node, ('Garbage pickup %d of %d'):format(shift.index, job.stops))
    elseif job.type == 'tow' or job.type == 'repair' then
        local node = GMC.randomRoadSpot(GetEntityCoords(PlayerPedId()), job.minDist, job.maxDist)
        setTarget(node, job.type == 'tow' and 'Broken-down car (tow it)' or 'Stranded driver (fix the car)')
        shift.car, shift.hooked = nil, false
    elseif job.type == 'fishing' then
        setTarget(job.spot, 'Fishing spot: end of Del Perro Pier')
    end
end

local function startJob(job)
    local ok, stops = lib.callback.await('gmc_jobs:start', false, job.id)
    if not ok then GMC.notify('Job Center', stops or 'Not now.', 'error') return end
    shift = { job = job, stops = stops, index = 1 }
    if job.vehicle then
        shift.veh = GMC.spawnVehicleOnRoad(job.vehicle, C.coords.xyz, ('WORK%03d'):format(math.random(0, 999)))
        if not shift.veh then endShift('No work vehicle available right now.', 'error') return end
        shift.vehBlip = AddBlipForEntity(shift.veh)
        SetBlipSprite(shift.vehBlip, 225)
        SetBlipColour(shift.vehBlip, 2)
        GMC.notify('Job Center', ('You\'re on the clock as a %s. Your work vehicle is parked out front. Talk to me or type /quitjob to end your shift.'):format(job.label), 'success', 10000)
    elseif job.type == 'fishing' then
        GMC.notify('Job Center', 'Grab a rod at the pier. Cast with [G] at the end of Del Perro Pier and sell your catch right there.', 'success', 10000)
    else
        GMC.notify('Job Center', ("You're on the clock as a %s. Talk to me or type /quitjob to end your shift."):format(job.label), 'success', 10000)
    end
    if EXTRA[job.type] and EXTRA[job.type].start then EXTRA[job.type].start(shift) end
    nextTarget()
end

local function openMenu()
    local options = {}
    if shift then
        options[1] = {
            title = ('End your shift (%s)'):format(shift.job.label),
            icon = 'right-from-bracket',
            onSelect = function() endShift('Shift over. Your pay went to your bank.', 'success') end,
        }
    else
        for _, job in ipairs(Config.Jobs) do
            options[#options + 1] = {
                title = job.label, description = job.description, icon = job.icon,
                onSelect = function() startJob(job) end,
            }
        end
    end
    lib.registerContext({ id = 'gmc_jobcenter', title = 'Job Center - honest work, honest pay', options = options })
    lib.showContext('gmc_jobcenter')
end

RegisterCommand('quitjob', function()
    if shift then endShift('Shift over. Your pay went to your bank.', 'success') else GMC.notify('Job Center', 'You\'re not on a shift.') end
end, false)


local function paid(amount, finished)
    GMC.notify(shift.job.label, ('+$%d to your bank.'):format(amount), 'success')
    if finished then
        endShift(('Route complete. Nice work. Come back to the Job Center for another shift.'), 'success')
        return
    end
    shift.index = shift.index + 1
    nextTarget()
end

local function spawnBrokenCar()
    local model = BROKEN_CARS[math.random(#BROKEN_CARS)]
    local car = GMC.spawnVehicleOnRoad(model, shift.target)
    if not car then return end
    SetVehicleEngineHealth(car, shift.job.type == 'repair' and 150.0 or 50.0)
    SetVehicleUndriveable(car, true)
    SetVehicleDoorsLocked(car, 2)
    if shift.job.type == 'repair' then SetVehicleDoorOpen(car, 4, false, false) end
    SetVehicleIndicatorLights(car, 0, true)
    SetVehicleIndicatorLights(car, 1, true)
    shift.car = car
    clearTarget()
    shift.carBlip = AddBlipForEntity(car)
    SetBlipSprite(shift.carBlip, shift.job.type == 'tow' and 68 or 446)
    SetBlipColour(shift.carBlip, 5)
end

-- Main loop ------------------------------------------------------------------

CreateThread(function()
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        local prompt, action = nil, nil

        -- the clerk (on foot)
        if clerk and DoesEntityExist(clerk) and not IsPedInAnyVehicle(ped, false) and #(p - GetEntityCoords(clerk)) < 2.5 then
            prompt, action = '[G] Talk to the Job Center clerk', openMenu
        end

        if shift and not prompt then
            local job = shift.job
            local veh = shift.veh
            local inVeh = IsPedInAnyVehicle(ped, false)
            local driving = veh and GetVehiclePedIsIn(ped, false) == veh

            if veh and (not DoesEntityExist(veh) or IsEntityDead(veh)) then
                endShift('Your work vehicle got wrecked. Shift over.', 'error')
            elseif job.type == 'stores' then
                local d = #(p - shift.target)
                if job.onFoot and d < 6.0 and not inVeh then
                    prompt = ('[G] %s'):format(job.actionText)
                    action = function()
                        if progress(job.actionMs, job.actionText, 'PROP_HUMAN_BUM_BIN') then
                            local ok, amount, finished = lib.callback.await('gmc_jobs:storeStop', false, shift.index)
                            if ok then paid(amount, finished) else GMC.notify(job.label, 'Get inside, up to the counter.', 'error') end
                        end
                    end
                elseif job.onFoot and d < 40.0 and inVeh then
                    prompt = 'Park and carry the package inside to the counter'
                elseif not job.onFoot and driving and d < job.arriveRadius then
                    prompt = '[G] Unload the delivery'
                    action = function()
                        if progress(6000, 'Unloading...', nil) then
                            local ok, amount, finished = lib.callback.await('gmc_jobs:storeStop', false, shift.index)
                            if ok then paid(amount, finished) else GMC.notify(job.label, 'Pull in closer to the store.', 'error') end
                        end
                    end
                end
            elseif job.type == 'route' then
                local d = #(p - shift.target)
                if d < 10.0 and not inVeh then
                    if veh and #(GetEntityCoords(veh) - shift.target) > 30.0 then
                        prompt = 'Bring the garbage truck closer'
                    else
                        prompt = ('[G] %s'):format(job.actionText)
                        action = function()
                            if progress(job.actionMs, job.actionText, 'PROP_HUMAN_BUM_BIN') then
                                local ok, amount, finished = lib.callback.await('gmc_jobs:routeStop', false)
                                if ok then paid(amount, finished) else GMC.notify(job.label, 'Hold on, that one\'s not ready.', 'error') end
                            end
                        end
                    end
                end
            elseif job.type == 'tow' or job.type == 'repair' then
                if not shift.car and shift.target and #(p - shift.target) < 150.0 then
                    spawnBrokenCar()
                end
                local car = shift.car
                if car and DoesEntityExist(car) then
                    local cp = GetEntityCoords(car)
                    if job.type == 'tow' then
                        shift.hooked = IsVehicleAttachedToTowTruck(veh, car)
                        if not shift.hooked and driving and #(GetEntityCoords(veh) - cp) < 12.0 then
                            prompt = '[G] Hook the car'
                            action = function()
                                AttachVehicleToTowTruck(veh, car, false, 0.0, 0.0, 0.0)
                                Wait(500)
                                if IsVehicleAttachedToTowTruck(veh, car) then
                                    GMC.removeBlip(shift.carBlip)
                                    shift.carBlip = nil
                                    setTarget(job.impound, 'Impound lot (drop the car)')
                                    GMC.notify(job.label, 'Hooked. Haul it to the impound lot.', 'success')
                                else
                                    GMC.notify(job.label, 'Back the hook up right to the car\'s front.', 'error')
                                end
                            end
                        elseif shift.hooked and driving and #(p - job.impound) < job.dropRadius then
                            prompt = '[G] Drop it at the impound'
                            action = function()
                                DetachVehicleFromTowTruck(veh, car)
                                shift.hooked = false
                                local ok, amount = lib.callback.await('gmc_jobs:routeStop', false)
                                deleteCar()
                                if ok then paid(amount, false) else nextTarget() end
                            end
                        end
                    else -- repair
                        if not inVeh and #(p - cp) < 4.0 then
                            prompt = '[G] Fix the car'
                            action = function()
                                TaskTurnPedToFaceEntity(ped, car, 1000)
                                Wait(1000)
                                if progress(job.actionMs, 'Fixing the engine...', 'PROP_HUMAN_BUM_BIN') then
                                    SetVehicleFixed(car)
                                    SetVehicleEngineHealth(car, 1000.0)
                                    SetVehicleDoorShut(car, 4, false)
                                    local ok, amount = lib.callback.await('gmc_jobs:routeStop', false)
                                    GMC.removeBlip(shift.carBlip)
                                    local fixed = car
                                    shift.car, shift.carBlip = nil, nil
                                    SetTimeout(15000, function()
                                        if DoesEntityExist(fixed) then SetEntityAsMissionEntity(fixed, true, true) DeleteVehicle(fixed) end
                                    end)
                                    if ok then paid(amount, false) else nextTarget() end
                                end
                            end
                        end
                    end
                end
            elseif EXTRA[job.type] then
                prompt, action = EXTRA[job.type].tick(shift, p, ped, inVeh, driving)
            elseif job.type == 'ems' then
                if shift.stage == 'drive' or shift.stage == 'check' then
                    if not shift.patient and shift.target and #(p - shift.target) < 150.0 then spawnCasualty() end
                    local pt = shift.patient
                    if pt and not DoesEntityExist(pt) then
                        GMC.notify('Dispatch', 'Somebody else already took care of that one. New call coming in.', 'inform')
                        nextTarget()
                    elseif pt and not inVeh and #(p - GetEntityCoords(pt)) < 2.5 then
                        prompt, action = '[G] Check the patient and load them up', emsLoad
                    end
                elseif shift.stage == 'deliver' and driving then
                    local d = nearestDrop(Config.Hospitals, p)
                    if #(p - d.at) < Config.DropRadius then
                        prompt = '[G] Hand them over to the ER'
                        action = function()
                            if not progress(4000, 'Unloading...', nil) then return end
                            local ok, amount, msg, right = lib.callback.await('gmc_jobs:emsDrop', false)
                            if not ok then GMC.notify(job.label, 'Pull in right up to the doors.', 'error') return end
                            GMC.notify(job.label, ('%s%s'):format(msg, amount > 0 and (' +$%d to your bank.'):format(amount) or ''), right and 'success' or 'error', 9000)
                            shift.deadline = nil
                            shift.index = shift.index + 1
                            nextTarget()
                        end
                    end
                end
            elseif job.type == 'fishing' then
                if not inVeh and #(p - job.spot) < job.radius then
                    prompt = '[G] Fish / sell your catch'
                    action = function()
                        lib.registerContext({
                            id = 'gmc_fishing', title = 'Del Perro Pier',
                            options = {
                                { title = 'Cast your line', icon = 'fish', onSelect = function()
                                    if progress(math.random(job.castMin, job.castMax), 'Waiting for a bite...', 'WORLD_HUMAN_STAND_FISHING') then
                                        local ok, caught = lib.callback.await('gmc_jobs:catch', false)
                                        if not ok then GMC.notify('Fishing', caught or 'Not now.', 'error')
                                        elseif caught then GMC.notify('Fishing', 'You caught a fish!', 'success')
                                        else GMC.notify('Fishing', 'It got away.', 'inform') end
                                    end
                                end },
                                { title = 'Sell your fish', description = ('$%d each'):format(job.pricePerFish), icon = 'dollar-sign', onSelect = function()
                                    local ok, count, total = lib.callback.await('gmc_jobs:sellFish', false)
                                    if ok then GMC.notify('Fishing', ('Sold %d fish for $%d (to your bank).'):format(count, total), 'success')
                                    else GMC.notify('Fishing', count or 'Not now.', 'error') end
                                end },
                            },
                        })
                        lib.showContext('gmc_fishing')
                    end
                end
            end
        end

        if prompt then
            sleep = 0
            GMC.prompt(prompt)
            if action and IsControlJustReleased(0, KEY) then
                GMC.prompt(nil)
                action()
            end
        else
            GMC.prompt(nil)
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if clerk and DoesEntityExist(clerk) then DeleteEntity(clerk) end
    endShift()
end)

-- For the main menu: only show "End my job shift" while on a shift.
exports('OnShift', function() return shift ~= nil end)

-- for the extra job files
JOBS_API = {
    setTarget = function(c, l) setTarget(c, l) end,
    clearTarget = function() clearTarget() end,
    progress = function(ms, label, scen) return progress(ms, label, scen) end,
    endShift = function(msg, kind) endShift(msg, kind) end,
    next = function() if shift then shift.index = shift.index + 1 nextTarget() end end,
}
