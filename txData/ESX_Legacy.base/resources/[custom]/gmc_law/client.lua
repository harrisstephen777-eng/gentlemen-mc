local jailRemaining = 0   -- seconds, >0 while in jail
local busy = false        -- arrest / hospital in progress
local outside, alarmAt = 0, 0 -- escape watch
local infirmaryBusy = false

local function respawnAt(c)
    DoScreenFadeOut(800)
    while not IsScreenFadedOut() do Wait(0) end
    local z = GMC.groundZ(c.x, c.y, c.z)
    NetworkResurrectLocalPlayer(c.x, c.y, z, c.w, true, false)
    local ped = PlayerPedId()
    SetEntityCoordsNoOffset(ped, c.x, c.y, z, false, false, false)
    SetEntityHeading(ped, c.w)
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ClearPedTasksImmediately(ped)
    ClearPlayerWantedLevel(PlayerId())
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 5000 do Wait(0) end
    TriggerServerEvent('esx:onPlayerSpawn')
    TriggerEvent('esx:onPlayerSpawn')
    DoScreenFadeIn(800)
end

local function nearestHospital()
    local pos = GetEntityCoords(PlayerPedId())
    local best, bestDist = Config.Hospitals[1], math.huge
    for _, h in ipairs(Config.Hospitals) do
        local d = #(pos - h.coords.xyz)
        if d < bestDist then best, bestDist = h, d end
    end
    return best
end
exports('NearestHospital', nearestHospital)
-- (2026-12-06) the ambulance has you over a medic's shoulder or in the back of the rig
local function emsRide()
    if jailRemaining > 0 or GetResourceState('gmc_jobs') ~= 'started' then return nil end
    local ok, st = pcall(function() return exports.gmc_jobs:PlayerEms() end)
    return ok and (st == 'carrying' or st == 'riding' or st == 'loaded') and st or nil
end

-- Jail ----------------------------------------------------------------------
-- (2026-12-06) the real yard: gmc_prison measures it in game (open ground inside the
-- fences, around the weight benches) and shares it; the old config point was on a raised,
-- roofed platform 5 m above the yard
local function yardSpot()
    local y = GlobalState.gmcPrisonYard
    if y then return vector4(y.x, y.y, y.z + 1.0, y.h or 0.0), y.r end
    return Config.Jail.yard, Config.Jail.radius
end

local placing = false -- being put in the yard: don't mistake the trip for an escape
local transporting = false -- (2026-12-06) on the patrol car / prison bus to Bolingbroke
local tripToPrisonFn = nil -- set where tripToPrison is
local function goToJail(seconds)
    placing = true
    jailRemaining = seconds
    ClearPlayerWantedLevel(PlayerId())
    respawnAt((yardSpot()))
    placing = false
    GMC.notify('Bolingbroke Penitentiary', ('You\'re serving %d:%02d. Time only counts down while you\'re here.'):format(seconds // 60, seconds % 60), 'error', 10000)
end

RegisterNetEvent('gmc_law:jail', function(seconds)
    -- (2026-12-06) on the way there (patrol car, bus): only the clock starts; you're placed at the end
    if transporting then jailRemaining = seconds return end
    -- already inside the walls (a restart): the clock picks up, nobody moves you
    if (#(GetEntityCoords(PlayerPedId()) - Config.Jail.release.xyz) < 300.0 or GetInteriorFromEntity(PlayerPedId()) == 137473)
        and not IsEntityDead(PlayerPedId()) and IsScreenFadedIn() then
        jailRemaining = seconds
        return
    end
    -- (2026-12-06) sentenced but out in the city (a restart mid-trip, a login): the bus takes you
    if #(GetEntityCoords(PlayerPedId()) - Config.Jail.release.xyz) > 600.0 and not IsEntityDead(PlayerPedId()) and tripToPrisonFn then
        jailRemaining = seconds
        CreateThread(function()
            busy = true
            tripToPrisonFn(false, true)
            respawnAt((yardSpot()))
            placing = false
            busy = false
            local t = GlobalState.gmcTime
            local L = Config.Lockdown
            if t and L and (t.hour >= L.from or t.hour < L.to) then TriggerEvent('gmc_prison:toCell') end
        end)
        return
    end
    -- on login the character may still be spawning: wait until we're in the world
    CreateThread(function()
        while not IsScreenFadedIn() or IsEntityDead(PlayerPedId()) do Wait(500) end
        Wait(2000)
        goToJail(seconds)
    end)
end)

RegisterNetEvent('gmc_law:release', function()
    jailRemaining = 0
    GMC.prompt(nil)
    respawnAt(Config.Jail.release)
    GMC.notify('Bolingbroke Penitentiary', 'Time served. You\'re free to go. Your guns are not coming back.', 'success', 10000)
end)

CreateThread(function()
    local sync = 0
    while true do
        Wait(1000)
        if jailRemaining > 0 then
            jailRemaining = jailRemaining - 1
            sync = sync + 1
            if sync >= 15 then -- the server is the real timer; resync now and then
                sync = 0
                jailRemaining = lib.callback.await('gmc_law:jailRemaining', false) or jailRemaining
            end
            local ped = PlayerPedId()
            ClearPlayerWantedLevel(PlayerId())
            if not IsEntityDead(ped) then
                GMC.prompt(('JAIL  -  %d:%02d left'):format(math.max(0, jailRemaining) // 60, math.max(0, jailRemaining) % 60))
            end
            -- (2026-12-06, user: "I should be able to walk anywhere in the penitentiary. And I
            -- should be able to break out of jail"). Anywhere inside Bolingbroke is fine (the
            -- game's own JAIL zone: the compound plus the ground round the walls). Get clear of
            -- it and you've broken out.
            local p = GetEntityCoords(ped)
            -- (the cell block, interior 137473, counts as inside even while gmc_prison restarts)
            if not IsEntityDead(ped) and not infirmaryBusy and not placing and not LocalPlayer.state.gmcInBlock and GetNameOfZone(p.x, p.y, p.z) ~= 'JAIL'
                and GetInteriorFromEntity(ped) ~= 137473 then
                outside = outside + 1
                if outside >= 3 then
                    outside = 0
                    local ok = lib.callback.await('gmc_law:escape', false)
                    if ok then
                        jailRemaining = 0
                        GMC.prompt(nil)
                        SetPlayerWantedLevel(PlayerId(), Config.Escape.stars, false)
                        SetPlayerWantedLevelNow(PlayerId(), false)
                        PlaySoundFrontend(-1, 'Out_Of_Area', 'DLC_Lowrider_Relay_Race_Sounds', true)
                        GMC.notify('BREAKOUT', ('You are out of Bolingbroke! Every cop in the county is looking for you. Get caught and the %d min you still owed comes back - plus %d more for the escape.'):format(
                            math.ceil(ok / 60), Config.Escape.penaltySeconds // 60), 'warning', 12000)
                    end
                end
            else
                outside = 0
            end
            -- climbing the fences sets off the alarm
            if not IsEntityDead(ped) and IsPedClimbing(ped) and GetGameTimer() > alarmAt then
                alarmAt = GetGameTimer() + 60000
                PlaySoundFrontend(-1, 'Beep_Red', 'DLC_HEIST_HACKING_SNAKE_SOUNDS', true)
                GMC.notify('ALARM', 'An inmate is going over the fence! The guards are coming.', 'error', 8000)
                TriggerEvent('gmc_law:escapeAttempt')
            end
        end
    end
end)

-- (2026-12-06) no blanket "no shooting in jail" any more: your guns are taken at the gate,
-- but a gun you take off a guard fires (gmc_prison: that starts a riot)

-- PRISON INFIRMARY (2026-12-06, user: "I'm supposed to be in the prison infirmary right now
-- but that's not what it looks like"). Bolingbroke has no inside in this game, so the
-- infirmary is a ward room: the hospital interior bob74_ipl loads (its own point, checked
-- in game every time - interior present + floor found by raycast), a bed, a nurse and a
-- guard watching you. Then back out to the yard. Anything you had on you is taken.
local INFIRMARY = vector3(307.17, -590.81, 43.28)
-- (2026-12-06) the same ward bed serves the hospital: you wake up there after going down
-- or passing out (no sleep), with a nurse - and a cop at the bed if you were wanted.
-- o = { prison, title, text, guard = model, seconds, label = 'text with %ds' }
-- (2026-12-06, user: "the bed appears in the middle of the wall") measure the room around the
-- floor point: rays out at waist height in 8 directions from spots on a grid; the bed goes
-- where it fits with room to spare on every side, lengthwise along the open direction,
-- and the nurse stands on the roomier side
local function clearance(at, me)
    local d = {}
    for i = 0, 7 do
        local a = math.rad(i * 45)
        local dir = vector3(-math.sin(a), math.cos(a), 0.0)
        local from = at + vector3(0.0, 0.0, 0.6)
        local to = from + dir * 4.0
        local h = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 17, me, 0)
        local _, hit, pos = GetShapeTestResult(h)
        d[i] = (hit == 1 or hit == true) and #(pos - from) or 4.0
    end
    return d
end
local function bedSpot(floor, model, me)
    local mn, mx = GetModelDimensions(model)
    local halfLen = math.max(mx.y - mn.y, mx.x - mn.x) / 2 + 0.25
    local halfWid = math.min(mx.y - mn.y, mx.x - mn.x) / 2 + 0.25
    local long = (mx.y - mn.y) >= (mx.x - mn.x) -- bed's long side is its own y axis
    local best, bestScore = nil, -1
    for r = 0.0, 5.0, 0.75 do
        for a = 0, 359, r == 0 and 360 or 30 do
            local x, y = floor.x + math.cos(math.rad(a)) * r, floor.y + math.sin(math.rad(a)) * r
            local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, floor.z + 1.2, x, y, floor.z - 1.5, 1, me, 0)
            local _, hit, pos = GetShapeTestResult(h)
            if (hit == 1 or hit == true) and math.abs(pos.z - floor.z) < 0.4 and GetInteriorAtCoords(pos.x, pos.y, pos.z + 0.5) ~= 0 then
                local d = clearance(pos, me)
                for i = 0, 7 do
                    local fwd, back = d[i], d[(i + 4) % 8]
                    local left, right = d[(i + 2) % 8], d[(i + 6) % 8]
                    local side = math.max(left, right)
                    if fwd >= halfLen and back >= halfLen and left >= halfWid and right >= halfWid and side >= halfWid + 0.9 then
                        local score = math.min(fwd - halfLen, back - halfLen, left - halfWid, right - halfWid) + math.min(side - halfWid - 0.9, 1.0)
                        if score > bestScore then
                            bestScore = score
                            best = { pos = pos, heading = (i * 45 + (long and 0 or 90)) % 360, nurseLeft = left >= right, halfWid = halfWid }
                        end
                    end
                end
            end
        end
    end
    if best then print(('[gmc_law] ward bed spot %.2f %.2f %.2f h%d (room to spare %.2f m)'):format(best.pos.x, best.pos.y, best.pos.z, best.heading, bestScore)) end
    return best
end

local function wardBed(o)
    infirmaryBusy = true
    DoScreenFadeOut(800)
    while not IsScreenFadedOut() do Wait(0) end
    local taken = o.prison and (lib.callback.await('gmc_law:infirmary', false) or 0) or 0
    local me = PlayerPedId()
    NetworkResurrectLocalPlayer(INFIRMARY.x, INFIRMARY.y, INFIRMARY.z, 0.0, true, false)
    me = PlayerPedId()
    SetEntityCoordsNoOffset(me, INFIRMARY.x, INFIRMARY.y, INFIRMARY.z, false, false, false)
    FreezeEntityPosition(me, true)
    local int = GetInteriorAtCoords(INFIRMARY.x, INFIRMARY.y, INFIRMARY.z)
    local floor = nil
    if int ~= 0 then
        PinInteriorInMemory(int)
        local t = GetGameTimer()
        while not IsInteriorReady(int) and GetGameTimer() - t < 5000 do Wait(50) end
        -- (2026-12-06 fix) ask for the room's collision and keep looking for its floor for a while
        t = GetGameTimer()
        while not floor and GetGameTimer() - t < 8000 do
            RequestCollisionAtCoord(INFIRMARY.x, INFIRMARY.y, INFIRMARY.z)
            for r = 0.0, 6.0, 1.5 do
                for a = 0, 359, r == 0 and 360 or 45 do
                    local x, y = INFIRMARY.x + math.cos(math.rad(a)) * r, INFIRMARY.y + math.sin(math.rad(a)) * r
                    local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, INFIRMARY.z + 1.5, x, y, INFIRMARY.z - 4.0, 1, me, 0)
                    local _, hit, pos = GetShapeTestResult(h)
                    if (hit == 1 or hit == true) and GetInteriorAtCoords(pos.x, pos.y, pos.z + 0.5) ~= 0 then floor = pos break end
                end
                if floor then break end
            end
            if not floor then Wait(250) end
        end
    end
    local ents = {}
    if floor then
        print(('[gmc_law] infirmary: interior %d, floor %.2f'):format(int, floor.z))
        -- (2026-12-06, user: "the bed is still sitting in the middle of the air inside of the wall")
        -- no bed is placed any more: one of the room's OWN beds is used (found in the game's
        -- object pool around the ward). No bed found -> you come to standing on the floor.
        local BEDS = { [`v_med_bed1`] = true, [`v_med_bed2`] = true, [`v_med_emptybed`] = true, [`v_med_cor_emblmtable`] = true,
            [`gabz_pillbox_diagnostics_bed_01`] = true, [`gabz_pillbox_diagnostics_bed_02`] = true, [`gabz_pillbox_diagnostics_bed_03`] = true,
            [`v_med_cor_medbed`] = true, [`prop_hospital_bed`] = true }
        local bed, bestD = nil, 40.0
        local seen = {}
        for _, obj in ipairs(GetGamePool('CObject')) do
            local d = #(GetEntityCoords(obj) - INFIRMARY)
            if d < 40.0 then
                local m = GetEntityModel(obj)
                seen[#seen + 1] = m
                if BEDS[m] and d < bestD then bed, bestD = obj, d end
            end
        end
        local top = floor.z
        local nurseAt, guardAt = vector3(floor.x + 1.1, floor.y + 0.4, floor.z), vector3(floor.x - 1.8, floor.y - 1.2, floor.z)
        local spot = nil
        if bed then
            local bp = GetEntityCoords(bed)
            local mn, mx = GetModelDimensions(GetEntityModel(bed))
            spot = { heading = GetEntityHeading(bed) }
            floor = vector3(bp.x, bp.y, floor.z)
            top = bp.z + mx.z
            local hr = math.rad(spot.heading)
            local side = vector3(math.cos(hr), math.sin(hr), 0.0)
            local half = (mx.x - mn.x) / 2
            nurseAt = vector3(bp.x, bp.y, floor.z) + side * (half + 0.5)
            guardAt = vector3(bp.x, bp.y, floor.z) - side * (half + 1.0)
            print(("[gmc_law] ward: using the room's own bed %d at %.2f %.2f %.2f h%.0f"):format(GetEntityModel(bed), bp.x, bp.y, bp.z, spot.heading))
        else
            local list = {}
            for i = 1, math.min(#seen, 25) do list[#list + 1] = tostring(seen[i]) end
            print(('[gmc_law] ward: no bed in the room - waking up standing. Objects near: %s'):format(table.concat(list, ',')))
        end
        if bed then
            SetEntityCoordsNoOffset(me, floor.x, floor.y, top + 0.05, false, false, false)
            SetEntityHeading(me, spot.heading)
            if GMC.loadAnimDict('anim@gangops@morgue@table@') then
                TaskPlayAnim(me, 'anim@gangops@morgue@table@', 'body_search', 8.0, 8.0, -1, 1, 0, false, false, false)
            else
                TaskStartScenarioInPlace(me, 'WORLD_HUMAN_SUNBATHE_BACK', 0, false)
            end
        else
            SetEntityCoordsNoOffset(me, floor.x, floor.y, floor.z + 0.05, false, false, false) -- standing on the measured floor
        end
        local function person(model, at, scen)
            if not GMC.loadModel(model) then return end
            local p = CreatePed(4, model, at.x, at.y, at.z, 0.0, false, true)
            SetModelAsNoLongerNeeded(model)
            SetBlockingOfNonTemporaryEvents(p, true)
            SetEntityInvincible(p, true)
            TaskTurnPedToFaceEntity(p, me, 1500)
            SetTimeout(1600, function() if DoesEntityExist(p) then TaskStartScenarioInPlace(p, scen, 0, true) end end)
            ents[#ents + 1] = p
        end
        person(`s_f_y_scrubs_01`, nurseAt, 'CODE_HUMAN_MEDIC_TIME_OF_DEATH')
        if o.guard then person(o.guard, guardAt, 'WORLD_HUMAN_GUARD_STAND') end
        DoScreenFadeIn(800)
        GMC.notify(o.title, o.text .. (taken > 0 and ' Whatever you had on you is gone.' or ''), 'inform', 9000)
        local t = GetGameTimer()
        while GetGameTimer() - t < o.seconds * 1000 do
            DisableAllControlActions(0)
            EnableControlAction(0, 1, true) EnableControlAction(0, 2, true) -- look around
            local left = o.seconds - (GetGameTimer() - t) // 1000
            SetTextFont(4) SetTextScale(0.0, 0.5) SetTextCentre(true) SetTextOutline()
            BeginTextCommandDisplayText('STRING')
            AddTextComponentSubstringPlayerName(o.label:format(left))
            EndTextCommandDisplayText(0.5, 0.88)
            Wait(0)
        end
        DoScreenFadeOut(800)
        while not IsScreenFadedOut() do Wait(0) end
    else
        print('[gmc_law] ward bed: the ward did not check out (no interior/floor) - skipping the bed')
    end
    for _, e in ipairs(ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    ClearPedTasksImmediately(me)
    FreezeEntityPosition(me, false)
    if int ~= 0 then UnpinInterior(int) end
    infirmaryBusy = false
end
local function infirmary()
    wardBed({ prison = true, title = 'Bolingbroke infirmary', text = 'You come to on a bed in the infirmary. A guard is watching you.',
        guard = `s_m_m_prisguard_01`, seconds = 18, label = 'Prison infirmary - patched up in %ds' })
    respawnAt((yardSpot()))
    GMC.notify('Guard', 'Back in the yard. Try not to end up in there again.', 'inform', 6000)
end

-- (2026-12-06, user: "if I'm wanted by the police for any reason then the hospital releases
-- me straight to the police department") wake in a hospital bed; wanted -> booked.
local arrestFn = nil -- set below, where arrest() is
local function hospitalWake(stars, why)
    local h = nearestHospital()
    local r = lib.callback.await('gmc_law:hospital', false, 0) -- wanted: the arrest fines you, not the hospital
    wardBed({ title = h.label, text = why or 'You come to in a hospital bed. A nurse is checking on you.',
        guard = stars > 0 and `s_m_y_cop_01` or nil, seconds = 14,
        label = stars > 0 and 'A cop is waiting by your bed - %ds' or 'Hospital - back on your feet in %ds' })
    if stars > 0 and arrestFn then
        GMC.notify('LSPD', 'The officer by your bed cuffs you as the nurse signs you out. Straight to Mission Row.', 'error', 9000)
        respawnAt(h.coords)
        arrestFn(stars, true)
        return
    end
    respawnAt(h.coords)
    if r then
        local msg = ('You walked out of %s. Hospital bill: $%d.'):format(h.label, r.bill)
        if r.fine > 0 then msg = msg .. (' The cops fined you $%d while you were out.'):format(r.fine) end
        GMC.notify('Hospital', msg, 'inform', 10000)
    end
end
-- gmc_needs: you went too long without sleep and fell down
exports('PassOut', function()
    if busy then return end
    busy = true
    local stars = GetPlayerWantedLevel(PlayerId())
    if jailRemaining > 0 then infirmary()
    else hospitalWake(stars, 'You passed out from exhaustion. You come to in a hospital bed, a nurse checking your drip.') end
    busy = false
end)

-- Hospital ------------------------------------------------------------------

CreateThread(function()
    local deadSince, starsAtDeath = nil, 0
    local lastStars = 0
    while true do
        Wait(250)
        local ped = PlayerPedId()
        local ride = deadSince and emsRide() or nil
        if ride and not busy then
            if ride == 'loaded' then
                pcall(function() exports.gmc_jobs:CancelPlayerEms() end)
                busy = true
                GMC.prompt(nil)
                hospitalWake(starsAtDeath)
                deadSince = nil
                busy = false
            else
                GMC.prompt(ride == 'carrying' and 'The medics are carrying you to the ambulance...' or nil)
            end
        elseif not IsEntityDead(ped) then
            lastStars = GetPlayerWantedLevel(PlayerId())
            if deadSince then deadSince = nil; GMC.prompt(nil) end
        elseif not busy then
            if not deadSince then
                deadSince = GetGameTimer()
                starsAtDeath = lastStars
                -- (2026-12-06) an ambulance comes for you (gmc_jobs); in prison the infirmary does
                if jailRemaining <= 0 and GetResourceState('gmc_jobs') == 'started' then
                    pcall(function() exports.gmc_jobs:ComeForPlayer() end)
                end
            end
            local waited = (GetGameTimer() - deadSince) // 1000
            local st, dist = nil, nil
            if jailRemaining <= 0 and GetResourceState('gmc_jobs') == 'started' then
                local ok, a, b = pcall(function() return exports.gmc_jobs:PlayerEms() end)
                if ok then st, dist = a, b end
            end
            local left
            if st == 'carrying' or st == 'riding' then
                left = 1
            elseif st == 'coming' or st == 'working' then
                left = waited >= Config.EmsMaxSeconds and 0 or 1 -- wait for them
                GMC.prompt(st == 'working' and 'You\'re down. The medics are working on you...'
                    or (dist and ('You\'re down. EMS is on the way (%d m)'):format(math.floor(dist)) or 'You\'re down. EMS is on the way'))
            elseif st == 'loaded' then
                left = 0
            else
                left = Config.DownSeconds - waited
                GMC.prompt(('You\'re down. Waking up %s in %ds'):format(jailRemaining > 0 and 'in the prison infirmary' or 'at the hospital', math.max(0, left)))
            end
            if left <= 0 then
                if st then pcall(function() exports.gmc_jobs:CancelPlayerEms() end) end
                busy = true
                GMC.prompt(nil)
                if jailRemaining > 0 then
                    infirmary()
                else
                    hospitalWake(starsAtDeath)
                end
                deadSince = nil
                busy = false
            end
        end
    end
end)

-- Police: surrender / get cuffed ------------------------------------------

local function nearestCopDistance()
    local me = PlayerPedId()
    local pos = GetEntityCoords(me)
    local best = math.huge
    for _, p in ipairs(GetGamePool('CPed')) do
        if p ~= me and not IsPedAPlayer(p) and not IsEntityDead(p) then
            local t = GetPedType(p)
            if t == 6 or t == 27 then -- cop, SWAT
                local d = #(pos - GetEntityCoords(p))
                if d < best then best = d end
            end
        end
    end
    return best
end


-- ===========================================================================
-- THE TRIP TO BOLINGBROKE (2026-12-06, user: "when the police get me from the hospital I should
-- see them putting me in the back of the police car and taking me to the police station, and
-- then a bus should take all the inmates from the police station to the penitentiary, and when
-- we get there, depending on the time, I either go in my cell or to the yard"). Every ride plays
-- out in full; A skips ahead. Only measured spots: the road nodes nearest where you are,
-- nearest Mission Row (the station's interior point, checked in game) and nearest the
-- prison's front gate (Config.Jail.release).
-- ===========================================================================
local MRPD = vector3(442.4, -985.1, 29.9)
local function skipPressed()
    return IsControlJustPressed(0, 191) or IsDisabledControlJustPressed(0, 191) or IsControlJustPressed(0, 201)
end
local function rideTo(veh, driver, dest, label, maxMs)
    local node = GMC.roadNode(dest) or dest
    TaskVehicleDriveToCoordLongrange(driver, veh, node.x, node.y, node.z, 22.0, 786603, 15.0)
    local untilT = GetGameTimer() + (maxMs or 600000)
    local stuckSince, last = nil, GetEntityCoords(veh)
    local nextCheck = 0
    while GetGameTimer() < untilT and DoesEntityExist(veh) do
        Wait(0)
        DisableControlAction(0, 75, true) -- no getting out
        BeginTextCommandDisplayHelp('STRING')
        AddTextComponentSubstringPlayerName(('%s. Press ~b~A~s~ to skip the ride.'):format(label))
        EndTextCommandDisplayHelp(0, false, false, -1)
        if skipPressed() then print('[gmc_law] ride skipped') return 'skipped' end
        if GetGameTimer() > nextCheck then
            nextCheck = GetGameTimer() + 1000
            local p = GetEntityCoords(veh)
            if #(vector2(p.x, p.y) - vector2(node.x, node.y)) < 30.0 then return 'arrived' end
            if #(p - last) < 1.0 then stuckSince = stuckSince or GetGameTimer() else stuckSince = nil end
            last = p
            if stuckSince and GetGameTimer() - stuckSince > 15000 then
                -- jammed: it finds another way round, out of sight
                local n2, h2 = GMC.randomRoadSpot(p, 40.0, 90.0)
                if n2 then SetEntityCoords(veh, n2.x, n2.y, n2.z + 0.5, false, false, false, false) SetEntityHeading(veh, h2) end
                TaskVehicleDriveToCoordLongrange(driver, veh, node.x, node.y, node.z, 22.0, 786603, 15.0)
                stuckSince = nil
                print('[gmc_law] ride was stuck - rerouted')
            end
        end
    end
    return 'timeout'
end
local function fade(out)
    if out then DoScreenFadeOut(700) while not IsScreenFadedOut() do Wait(0) end
    else DoScreenFadeIn(700) end
end
local function cuffs(on)
    local me = PlayerPedId()
    if on and GMC.loadAnimDict('mp_arresting') then
        TaskPlayAnim(me, 'mp_arresting', 'idle', 8.0, -8.0, -1, 49, 0, false, false, false)
        SetEnableHandcuffs(me, true)
    else
        SetEnableHandcuffs(me, false)
        ClearPedSecondaryTask(me)
    end
end

local function policeCar()
    local me = PlayerPedId()
    local pos = GetEntityCoords(me)
    if not (GMC.loadModel(`police`) and GMC.loadModel(`s_m_y_cop_01`)) then return nil end
    local node, heading = GMC.randomRoadSpot(pos, 10.0, 35.0)
    if not node then node, heading = GMC.roadNode(pos), 0.0 end
    local car = CreateVehicle(`police`, node.x, node.y, node.z + 0.5, heading or 0.0, false, false)
    SetVehicleOnGroundProperly(car)
    SetEntityAsMissionEntity(car, true, true)
    SetVehicleDoorsLocked(car, 0)
    local driver = CreatePedInsideVehicle(car, 4, `s_m_y_cop_01`, -1, false, true)
    SetEntityAsMissionEntity(driver, true, true)
    SetBlockingOfNonTemporaryEvents(driver, true)
    -- the arresting officer walks you over
    local officer = CreatePed(4, `s_m_y_cop_01`, pos.x + 0.9, pos.y, pos.z - 0.9, GetEntityHeading(me), false, true)
    SetEntityAsMissionEntity(officer, true, true)
    SetBlockingOfNonTemporaryEvents(officer, true)
    SetModelAsNoLongerNeeded(`police`) SetModelAsNoLongerNeeded(`s_m_y_cop_01`)
    return car, driver, officer
end

-- the whole trip; returns when you're at Bolingbroke (the caller puts you in the yard or a cell)
local function tripToPrison(fromHospital, busOnly)
    transporting = true
    placing = true
    local me = PlayerPedId()
    local ents = {}
    local ok, err = pcall(function()
        if not busOnly then
        -- 1. cuffed, walked to the patrol car, into the back
        cuffs(true)
        local car, driver, officer = policeCar()
        if not car then error('no police car') end
        ents[#ents + 1] = car ents[#ents + 1] = driver ents[#ents + 1] = officer
        SetVehicleIndicatorLights(car, 0, true) SetVehicleIndicatorLights(car, 1, true)
        SetVehicleSiren(car, false)
        GMC.notify('LSPD', fromHospital and 'The officer walks you out of the hospital in cuffs, to the patrol car.' or 'You\'re in cuffs. The officer walks you to the patrol car.', 'error', 8000)
        local door = GetOffsetFromEntityInWorldCoords(car, -1.4, -0.6, 0.0)
        TaskGoToCoordAnyMeans(me, door.x, door.y, door.z, 1.0, 0, false, 786603, 0.0)
        TaskGoToEntity(officer, me, -1, 1.0, 1.0, 1073741824, 0)
        local t = GetGameTimer() + 25000
        while GetGameTimer() < t and #(GetEntityCoords(me) - door) > 1.5 do
            DisableAllControlActions(0) EnableControlAction(0, 1, true) EnableControlAction(0, 2, true)
            if not IsEntityPlayingAnim(me, 'mp_arresting', 'idle', 3) then cuffs(true) end
            Wait(0)
        end
        TaskEnterVehicle(me, car, 8000, 1, 1.0, 1, 0)
        t = GetGameTimer() + 9000
        while GetGameTimer() < t and not IsPedInVehicle(me, car, false) do DisableAllControlActions(0) Wait(0) end
        if not IsPedInVehicle(me, car, false) then TaskWarpPedIntoVehicle(me, car, 1) end
        TaskEnterVehicle(officer, car, 10000, 0, 1.0, 1, 0)
        Wait(2500)
        if not IsPedInVehicle(officer, car, false) then TaskWarpPedIntoVehicle(officer, car, 0) end
        SetVehicleIndicatorLights(car, 0, false) SetVehicleIndicatorLights(car, 1, false)
        -- 2. to Mission Row
        print('[gmc_law] patrol car to Mission Row')
        rideTo(car, driver, MRPD, 'Riding to Mission Row in the back of the patrol car')
        -- 3. booking
        fade(true)
        for _, e in ipairs(ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
        ents = {}
        GMC.notify('Mission Row - booking', 'Fingerprints. Mugshot. Your property in a bag. Then a holding cell until the bus to Bolingbroke.', 'inform', 10000)
        Wait(4000)
        else fade(true) end
        -- 4. the prison bus, with whoever else got booked today
        if not (GMC.loadModel(`pbus`) and GMC.loadModel(`s_m_m_prisguard_01`)) then error('no prison bus') end
        local node, heading = GMC.randomRoadSpot(MRPD, 15.0, 45.0)
        if not node then node, heading = GMC.roadNode(MRPD), 0.0 end
        local bus = CreateVehicle(`pbus`, node.x, node.y, node.z + 0.5, heading or 0.0, false, false)
        SetVehicleOnGroundProperly(bus)
        SetEntityAsMissionEntity(bus, true, true)
        ents[#ents + 1] = bus
        local guardDriver = CreatePedInsideVehicle(bus, 4, `s_m_m_prisguard_01`, -1, false, true)
        SetBlockingOfNonTemporaryEvents(guardDriver, true)
        ents[#ents + 1] = guardDriver
        local guard2 = CreatePedInsideVehicle(bus, 4, `s_m_m_prisguard_01`, 0, false, true)
        SetBlockingOfNonTemporaryEvents(guard2, true)
        ents[#ents + 1] = guard2
        local seats = GetVehicleModelNumberOfSeats(`pbus`)
        local others = { `s_m_y_prisoner_01`, `s_m_y_prismuscl_01`, `u_m_y_prisoner_01` }
        for seat = 2, math.min(seats - 2, 7) do
            local m = others[math.random(#others)]
            if GMC.loadModel(m) then
                local p = CreatePedInsideVehicle(bus, 4, m, seat, false, true)
                SetBlockingOfNonTemporaryEvents(p, true)
                ents[#ents + 1] = p
            end
        end
        cuffs(false)
        ClearPedTasksImmediately(me)
        TaskWarpPedIntoVehicle(me, bus, 1)
        cuffs(true)
        fade(false)
        GMC.notify('Bolingbroke transport', 'Shackled to the seat, on the bus with the rest of today\'s bookings. Next stop: Bolingbroke.', 'inform', 9000)
        print('[gmc_law] prison bus to Bolingbroke')
        rideTo(bus, guardDriver, Config.Jail.release.xyz, 'On the prison bus to Bolingbroke')
        fade(true)
    end)
    if not ok then print('[gmc_law] trip to prison: ' .. tostring(err)) if not IsScreenFadedOut() then fade(true) end end
    for _, e in ipairs(ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    me = PlayerPedId()
    if IsPedInAnyVehicle(me, false) then ClearPedTasksImmediately(me) end
    cuffs(false)
    transporting = false
end

tripToPrisonFn = tripToPrison
local function arrest(stars, fromHospital)
    busy = true
    GMC.prompt(nil)
    ClearPedTasks(PlayerPedId())
    ClearPlayerWantedLevel(PlayerId())
    -- the sentence starts now (server); the trip plays out, then you're placed inside
    transporting = true
    local r = lib.callback.await('gmc_law:arrest', false, stars)
    if r then
        local msg = ('Busted. Fine: $%d. Sentence: %d min.'):format(r.fine, r.seconds // 60)
        if r.confiscated > 0 then msg = msg .. ' Your weapons were confiscated.' end
        GMC.notify('LSPD', msg, 'error', 10000)
    end
    tripToPrison(fromHospital)
    -- inside: a cell at lockdown, the yard otherwise (gmc_prison handles the cell)
    respawnAt((yardSpot()))
    placing = false
    local t = GlobalState.gmcTime
    local L = Config.Lockdown
    if t and L and (t.hour >= L.from or t.hour < L.to) then
        GMC.notify('Bolingbroke Penitentiary', ('Processed in after dark. Lockdown - straight to your cell.'):format(), 'error', 9000)
        TriggerEvent('gmc_prison:toCell')
    else
        GMC.notify('Bolingbroke Penitentiary', 'Processed in. Orange on, and out to the yard.', 'inform', 9000)
    end
    busy = false
end

arrestFn = arrest

local handsUp = false
local function setHandsUp(on)
    local ped = PlayerPedId()
    if on and not handsUp then
        if GMC.loadAnimDict('missminuteman_1ig_2') then
            TaskPlayAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 8.0, 8.0, -1, 49, 0, false, false, false)
        end
    elseif not on and handsUp then
        ClearPedSecondaryTask(ped)
    end
    handsUp = on
end

CreateThread(function()
    local surrenderMs, cuffMs = 0, 0
    while true do
        Wait(250)
        local ped = PlayerPedId()
        local onFoot = not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped)
        local wanted = GetPlayerWantedLevel(PlayerId())

        -- hands up: hold D-pad Down (Z) on foot. (2026-12-06) B / R no longer does it - that is
        -- reload, and holding it put your hands up too
        local holding = IsControlPressed(0, Config.SurrenderControl)
        setHandsUp(onFoot and not busy and jailRemaining == 0 and holding)
        SetEveryoneIgnorePlayer(PlayerId(), handsUp and wanted > 0) -- hands up: nobody shoots you

        if wanted > 0 and onFoot and not busy and jailRemaining == 0 then
            local copDist = nearestCopDistance()
            if handsUp and copDist <= Config.CopSeeRange then
                surrenderMs = surrenderMs + 250
                GMC.prompt(('Surrendering... %d'):format(math.max(0, Config.SurrenderSeconds - surrenderMs // 1000)))
            else
                surrenderMs = 0
            end
            if copDist <= Config.CuffRange and GetEntitySpeed(ped) < 1.0 then
                cuffMs = cuffMs + 250
            else
                cuffMs = 0
            end
            if surrenderMs >= Config.SurrenderSeconds * 1000 or cuffMs >= Config.CuffSeconds * 1000 then
                surrenderMs, cuffMs = 0, 0
                setHandsUp(false)
                arrest(wanted)
            elseif surrenderMs == 0 and copDist <= Config.CopSeeRange then
                GMC.prompt('Wanted - hold X (or D-pad Down) to put your hands up and surrender')
            elseif surrenderMs == 0 then
                GMC.prompt(nil)
            end
        elseif jailRemaining == 0 and not IsEntityDead(ped) then
            surrenderMs, cuffMs = 0, 0
            GMC.prompt(nil)
        end
    end
end)

-- console (gmcheal): what happened to you, then heal in place
RegisterNetEvent('gmc_law:debugHeal', function()
    local ped = PlayerPedId()
    local killer = GetPedSourceOfDeath(ped)
    print(('[gmc_law] heal check: health %d/%d dead=%s ragdoll=%s cause=%s killer=%s (ped type %s, is player %s) wanted=%d jail=%d busy=%s'):format(
        GetEntityHealth(ped), GetEntityMaxHealth(ped), tostring(IsEntityDead(ped)), tostring(IsPedRagdoll(ped)),
        tostring(GetPedCauseOfDeath(ped)), tostring(killer), killer ~= 0 and tostring(GetPedType(killer)) or '-',
        killer ~= 0 and tostring(IsPedAPlayer(killer)) or '-', GetPlayerWantedLevel(PlayerId()), jailRemaining, tostring(busy)))
    if IsEntityDead(ped) then
        local c = GetEntityCoords(ped)
        NetworkResurrectLocalPlayer(c.x, c.y, c.z, GetEntityHeading(ped), true, false)
        ped = PlayerPedId()
    end
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ClearPedTasksImmediately(ped)
    busy = false
    GMC.prompt(nil)
    GMC.notify('Patched up', 'You\'re back on your feet.', 'success', 8000)
end)

-- for gmc_prison (inmates, guards, yard turf)
exports('InJail', function() return jailRemaining > 0 end)

-- ===========================================================================
-- CHECK IN AT THE HOSPITAL (2026-12-05): walk up to the front desk, press A,
-- get treated (screen goes dark for a moment) and walk out at full health.
-- ===========================================================================
local function checkIn()
    local ped = PlayerPedId()
    if GetPlayerWantedLevel(PlayerId()) > 0 then
        GMC.notify('Front desk', 'The police are looking for you - they\'ll be waiting in the lobby. Lose them first.', 'error')
        return
    end
    local ok, paid, label = lib.callback.await('gmc_law:checkIn', false)
    if not ok then GMC.notify('Front desk', paid or 'Not now.', 'error') return end
    DoScreenFadeOut(800)
    while not IsScreenFadedOut() do Wait(50) end
    FreezeEntityPosition(ped, true)
    local endAt = GetGameTimer() + Config.CheckIn.seconds * 1000
    while GetGameTimer() < endAt do
        DrawRect(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 255)
        SetTextFont(4) SetTextScale(0.0, 0.8) SetTextColour(255, 255, 255, 255) SetTextCentre(true)
        BeginTextCommandDisplayText('STRING')
        AddTextComponentSubstringPlayerName(('%s - getting patched up...'):format(label or 'Hospital'))
        EndTextCommandDisplayText(0.5, 0.45)
        DoScreenFadeIn(0)
        Wait(0)
    end
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ResetPedVisibleDamage(ped)
    FreezeEntityPosition(ped, false)
    GMC.notify(label or 'Hospital', paid > 0 and ('You\'re patched up. The bill was $%d.'):format(paid) or 'You\'re patched up. You couldn\'t pay - they treated you anyway.', 'success')
end

CreateThread(function()
    local shown = false
    while true do
        local sleep = 750
        local ped = PlayerPedId()
        local near = false
        if jailRemaining <= 0 and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            local p = GetEntityCoords(ped)
            for _, s in ipairs(Config.CheckIn.spots) do
                if #(p - s.at) < s.radius then near = true break end
            end
        end
        if near then
            sleep = 0
            local hurt = GetEntityHealth(ped) < GetEntityMaxHealth(ped)
            local text = hurt and ('[E] Check in at the front desk ($%d)'):format(Config.CheckIn.price) or 'Front desk - you\'re not hurt'
            if shown ~= text then GMC.prompt(text) shown = text end
            if hurt and IsControlJustReleased(0, 51) then GMC.prompt(nil) shown = false checkIn() end
        elseif shown then
            GMC.prompt(nil) shown = false
        end
        Wait(sleep)
    end
end)

-- (2026-12-06) restarted while locked up? pick the sentence back up from the server
CreateThread(function()
    Wait(9000)
    if jailRemaining > 0 then return end
    local left = lib.callback.await('gmc_law:jailRemaining', false)
    if left and left > 0 then
        jailRemaining = left
        print(('[gmc_law] still serving: %ds left'):format(left))
    end
end)

-- (2026-12-06, user: "I pulled out my gun and aimed it but there was no way to shoot")
-- A gun from the inventory comes with an empty magazine. Pull the trigger on an empty gun
-- and it loads itself from the ammo you carry - or tells you what ammo it takes.
local AMMO_LABEL = { ['ammo-9'] = '9mm', ['ammo-45'] = '.45', ['ammo-shotgun'] = 'shotgun shells', ['ammo-rifle'] = '5.56 rifle rounds',
    ['ammo-rifle2'] = '7.62 rifle rounds', ['ammo-22'] = '.22', ['ammo-38'] = '.38', ['ammo-44'] = '.44', ['ammo-50'] = '.50', ['ammo-sniper'] = 'sniper rounds' }
CreateThread(function()
    local lastTry = 0
    while true do
        local sleep = 300
        local ped = PlayerPedId()
        if IsPedArmed(ped, 4) then
            sleep = 0
            local w = GetSelectedPedWeapon(ped)
            local _, clip = GetAmmoInClip(ped, w)
            if clip == 0 and GetAmmoInPedWeapon(ped, w) == 0 and (IsControlJustPressed(0, 24) or IsDisabledControlJustPressed(0, 24))
                and GetGameTimer() - lastTry > 1500 then
                lastTry = GetGameTimer()
                local ok, cur = pcall(function() return exports.ox_inventory:getCurrentWeapon() end)
                if ok and cur and cur.ammo then
                    local okS, slot = pcall(function() return exports.ox_inventory:GetSlotIdWithItem(cur.ammo, nil, false) end)
                    if okS and slot then
                        pcall(function() exports.ox_inventory:useSlot(slot) end)
                        GMC.notify('Reloading', 'Empty mag - you load it up.', 'inform', 3000)
                    else
                        GMC.notify('Click.', ([[It is empty and you have no %s on you. Buy ammo at Ammu-Nation or from a corner.]]):format(AMMO_LABEL[cur.ammo] or cur.ammo), 'error', 6000)
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

RegisterNetEvent('gmc_law:jailTime', function(left) jailRemaining = left end)

-- (2026-12-06) bribed breakout: gmc_prison calls this once you're out of the building
exports('QuietEscape', function()
    local owed = lib.callback.await('gmc_law:escape', false, true)
    if not owed then return false end
    jailRemaining = 0
    GMC.prompt(nil)
    ClearPlayerWantedLevel(PlayerId())
    GMC.notify('You\'re out', ('Nobody\'s looking. Your guard turned his back. They\'ll find your bunk empty at the %02d:00 count - be far away by then.'):format(Config.Lockdown.to), 'success', 12000)
    return true
end)
RegisterNetEvent('gmc_law:missed', function()
    SetPlayerWantedLevel(PlayerId(), Config.Escape.stars, false)
    SetPlayerWantedLevelNow(PlayerId(), false)
    PlaySoundFrontend(-1, 'Out_Of_Area', 'DLC_Lowrider_Relay_Race_Sounds', true)
    GMC.notify('MORNING COUNT', ('Bolingbroke just found your bunk empty. Every cop in the county is looking for you. Get caught and the time you owed comes back - plus %d more for the escape.'):format(Config.Escape.penaltySeconds // 60), 'warning', 12000)
end)

-- (2026-12-06) gmc_prison: walk out of the cell block into the yard
exports('ToYard', function()
    placing = true
    respawnAt((yardSpot()))
    placing = false
end)
