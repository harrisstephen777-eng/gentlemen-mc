-- ===========================================================================
-- CITY AMBULANCES (2026-12-05): a body left lying near you gets picked up. An
-- ambulance drives in with its lights on, two medics get out, kneel over the body,
-- load it up, and drive off. One ambulance at a time. Bodies a player paramedic
-- is on (EMS_CLAIMED) are left for them.
-- ===========================================================================
EMS_CLAIMED = EMS_CLAIMED or {}
local E = Config.CityEMS
local firstSeen = {}   -- ped -> GetGameTimer() when we first saw it dead
local busy = false

local MEDIC = `s_m_m_paramedic_01`
local AMBULANCE = `ambulance`

local function cleanup(veh, medics, body)
    for _, m in ipairs(medics) do if DoesEntityExist(m) then DeleteEntity(m) end end
    if veh and DoesEntityExist(veh) then SetEntityAsMissionEntity(veh, true, true) DeleteVehicle(veh) end
    if body and DoesEntityExist(body) then EMS_CLAIMED[body] = nil SetEntityAsMissionEntity(body, true, true) DeleteEntity(body) end
end

-- drive the crew off and get rid of them once nobody is looking
local function leave(veh, medics)
    local driver = medics[1]
    if DoesEntityExist(driver) and DoesEntityExist(veh) then
        SetVehicleSiren(veh, false)
        TaskVehicleDriveWander(driver, veh, 16.0, 786603)
    end
    local untilT = GetGameTimer() + 90000
    while GetGameTimer() < untilT do
        Wait(1000)
        if not DoesEntityExist(veh) then break end
        local far = #(GetEntityCoords(veh) - GetEntityCoords(PlayerPedId())) > 180.0
        if far or (not IsEntityOnScreen(veh) and #(GetEntityCoords(veh) - GetEntityCoords(PlayerPedId())) > 60.0) then break end
    end
    cleanup(veh, medics, nil)
end

local function pickUp(body)
    busy = true
    EMS_CLAIMED[body] = true
    SetEntityAsMissionEntity(body, true, true)
    local bodyAt = GetEntityCoords(body)
    local me = GetEntityCoords(PlayerPedId())
    local from = GMC.randomRoadSpot(me, E.spawnMin, E.spawnMax)
    if not (GMC.loadModel(MEDIC) and GMC.loadModel(AMBULANCE)) then EMS_CLAIMED[body] = nil busy = false return end
    local node, heading = GMC.roadNode(from)
    local veh = CreateVehicle(AMBULANCE, node.x, node.y, node.z + 0.5, heading, false, false)
    SetVehicleOnGroundProperly(veh)
    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleSiren(veh, true)
    SetVehicleHasMutedSirens(veh, false)
    local medics = {}
    for seat = -1, 0 do
        local m = CreatePedInsideVehicle(veh, 4, MEDIC, seat, false, true)
        SetEntityAsMissionEntity(m, true, true)
        SetBlockingOfNonTemporaryEvents(m, true)
        SetPedKeepTask(m, true)
        medics[#medics + 1] = m
    end
    SetModelAsNoLongerNeeded(MEDIC) SetModelAsNoLongerNeeded(AMBULANCE)
    local driver = medics[1]
    local stop = GMC.roadNode(bodyAt)
    TaskVehicleDriveToCoordLongrange(driver, veh, stop.x, stop.y, stop.z, 22.0, 786603, 12.0)
    print(('[gmc_jobs] city ambulance sent from %.0f m away'):format(#(vector3(node.x, node.y, node.z) - bodyAt)))
    local giveUp = GetGameTimer() + E.giveUpSeconds * 1000
    local arrived = false
    local stuckSince, lastPos = nil, GetEntityCoords(veh)
    while GetGameTimer() < giveUp do
        Wait(500)
        if not DoesEntityExist(veh) or not DoesEntityExist(body) or IsEntityDead(driver) then break end
        local vp = GetEntityCoords(veh)
        local d = #(vp - bodyAt)
        -- close enough: pull over (busy boulevards never let it stop right on the node)
        if (d < 30.0 and GetEntitySpeed(veh) < 3.0) or d < 14.0 then arrived = true break end
        -- stuck in traffic nearby: the medics get out and walk
        if #(vp - lastPos) < 1.0 then stuckSince = stuckSince or GetGameTimer() else stuckSince = nil end
        lastPos = vp
        if stuckSince and GetGameTimer() - stuckSince > 15000 and d < 80.0 then arrived = true break end
    end
    if arrived then TaskVehicleTempAction(driver, veh, 27, 3000) end -- brake hard
    print(('[gmc_jobs] city ambulance %s'):format(arrived and 'arrived' or 'gave up'))
    if not arrived or not DoesEntityExist(body) then
        EMS_CLAIMED[body] = nil
        if DoesEntityExist(body) then SetEntityAsNoLongerNeeded(body) end
        leave(veh, medics)
        busy = false
        return
    end
    SetVehicleSiren(veh, false)
    SetVehicleIndicatorLights(veh, 0, true) SetVehicleIndicatorLights(veh, 1, true)
    -- both medics go to the body and kneel over it
    for i, m in ipairs(medics) do
        TaskLeaveVehicle(m, veh, 0)
    end
    Wait(2000)
    local at = GetEntityCoords(body)
    for i, m in ipairs(medics) do
        TaskGoToCoordAnyMeans(m, at.x + (i == 1 and 0.8 or -0.8), at.y, at.z, 2.0, 0, false, 786603, 0.0)
    end
    local reach = GetGameTimer() + 45000
    while GetGameTimer() < reach do
        Wait(400)
        if not DoesEntityExist(body) then break end
        if #(GetEntityCoords(medics[1]) - at) < 2.0 then break end
    end
    for _, m in ipairs(medics) do
        TaskTurnPedToFaceCoord(m, at.x, at.y, at.z, 800)
    end
    Wait(900)
    for _, m in ipairs(medics) do TaskStartScenarioInPlace(m, 'CODE_HUMAN_MEDIC_KNEEL', 0, true) end
    Wait(8000)
    -- loaded up
    if DoesEntityExist(body) then EMS_CLAIMED[body] = nil SetEntityAsMissionEntity(body, true, true) DeleteEntity(body) end
    for i, m in ipairs(medics) do
        ClearPedTasks(m)
        TaskEnterVehicle(m, veh, 10000, i == 1 and -1 or 0, 1.5, 1, 0)
    end
    local back = GetGameTimer() + 15000
    while GetGameTimer() < back do
        Wait(500)
        if IsPedInVehicle(medics[1], veh, false) and (not medics[2] or IsPedInVehicle(medics[2], veh, false)) then break end
    end
    SetVehicleIndicatorLights(veh, 0, false) SetVehicleIndicatorLights(veh, 1, false)
    leave(veh, medics)
    busy = false
end

CreateThread(function()
    while true do
        Wait(3000)
        local me = PlayerPedId()
        local p = GetEntityCoords(me)
        local now = GetGameTimer()
        local ready = nil
        for _, ped in ipairs(GetGamePool('CPed')) do
            -- (2026-12-06) not inside Bolingbroke: the guards take care of the yard (gmc_prison)
            local bp = GetEntityCoords(ped)
            if not IsPedAPlayer(ped) and IsPedHuman(ped) and IsPedDeadOrDying(ped, true) and not EMS_CLAIMED[ped] and GetNameOfZone(bp.x, bp.y, bp.z) ~= 'JAIL' then
                firstSeen[ped] = firstSeen[ped] or now
                if not ready and now - firstSeen[ped] > E.waitSeconds * 1000 and #(GetEntityCoords(ped) - p) < E.searchRadius then
                    ready = ped
                end
            end
        end
        for ped in pairs(firstSeen) do if not DoesEntityExist(ped) then firstSeen[ped] = nil end end
        if ready and not busy and not IsEntityDead(me) then
            CreateThread(function()
                local ok, err = pcall(pickUp, ready)
                if not ok then print('[gmc_jobs] city ambulance: ' .. tostring(err)) busy = false end
            end)
        end
    end
end)

-- console: gmcems -> what the city ambulance sees right now (client log)
RegisterNetEvent('gmc_jobs:emsDiag', function()
    local p = GetEntityCoords(PlayerPedId())
    local now = GetGameTimer()
    local out = {}
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and IsPedHuman(ped) and IsPedDeadOrDying(ped, true) then
            out[#out + 1] = ('%.0fm seen %ss claimed=%s mission=%s'):format(#(GetEntityCoords(ped) - p),
                firstSeen[ped] and math.floor((now - firstSeen[ped]) / 1000) or 'never', tostring(EMS_CLAIMED[ped] == true), tostring(IsEntityAMissionEntity(ped)))
        end
    end
    print(('[gmcems] busy=%s dead=%d | %s'):format(tostring(busy), #out, table.concat(out, ' | ')))
end)

-- ===========================================================================
-- EMS FOR YOU (2026-12-06, user: "they killed me and I just sat there and EMS didn't come
-- and get me. Then I just woke up in the hospital"). When you go down an ambulance is
-- dispatched to you: it drives in with lights and siren, the medics run over and work
-- on you, and gmc_law takes you to the hospital once they've loaded you up.
-- state: nil | 'coming' (dist) | 'working' | 'loaded' | 'failed'
-- ===========================================================================
local forMe = nil
local function myState() return forMe and forMe.state or nil, forMe and forMe.dist or nil end
exports('PlayerEms', myState)

local function comeForMe()
    local me = PlayerPedId()
    local at = GetEntityCoords(me)
    local job = { state = 'coming', dist = nil }
    forMe = job
    if not (GMC.loadModel(MEDIC) and GMC.loadModel(AMBULANCE)) then job.state = 'failed' return end
    -- close enough to get there in about a minute, far enough to hear it coming
    local node, heading = GMC.randomRoadSpot(at, 110.0, 200.0)
    local veh = CreateVehicle(AMBULANCE, node.x, node.y, node.z + 0.5, heading, false, false)
    SetVehicleOnGroundProperly(veh)
    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleSiren(veh, true) SetVehicleHasMutedSirens(veh, false)
    local medics = {}
    for seat = -1, 0 do
        local m = CreatePedInsideVehicle(veh, 4, MEDIC, seat, false, true)
        SetEntityAsMissionEntity(m, true, true)
        SetBlockingOfNonTemporaryEvents(m, true)
        SetPedKeepTask(m, true)
        SetEntityInvincible(m, true)
        medics[#medics + 1] = m
    end
    SetModelAsNoLongerNeeded(MEDIC) SetModelAsNoLongerNeeded(AMBULANCE)
    local blip = AddBlipForEntity(veh)
    SetBlipSprite(blip, 56) SetBlipColour(blip, 1)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Ambulance') EndTextCommandSetBlipName(blip)
    local driver = medics[1]
    local stop = GMC.roadNode(at)
    TaskVehicleDriveToCoordLongrange(driver, veh, stop.x, stop.y, stop.z, 24.0, 786603, 10.0)
    print(('[gmc_jobs] ambulance coming for you from %.0f m'):format(#(vector3(node.x, node.y, node.z) - at)))
    local giveUp = GetGameTimer() + 100000
    local stuckSince, lastPos = nil, GetEntityCoords(veh)
    local arrived = false
    while GetGameTimer() < giveUp and forMe == job do
        Wait(500)
        if not DoesEntityExist(veh) then break end
        local vp = GetEntityCoords(veh)
        local d = #(vp - at)
        job.dist = d
        if (d < 30.0 and GetEntitySpeed(veh) < 3.0) or d < 14.0 then arrived = true break end
        if #(vp - lastPos) < 1.0 then stuckSince = stuckSince or GetGameTimer() else stuckSince = nil end
        lastPos = vp
        if stuckSince and GetGameTimer() - stuckSince > 12000 then
            if d < 90.0 then arrived = true break end
            -- jammed up far away: it finds another way round (moved to the road behind it, out of sight)
            local n2, h2 = GMC.randomRoadSpot(at, 60.0, 110.0)
            SetEntityCoords(veh, n2.x, n2.y, n2.z + 0.5, false, false, false, false)
            SetEntityHeading(veh, h2)
            TaskVehicleDriveToCoordLongrange(driver, veh, stop.x, stop.y, stop.z, 24.0, 786603, 10.0)
            stuckSince = nil
            print('[gmc_jobs] ambulance was stuck - rerouted')
        end
    end
    print(('[gmc_jobs] ambulance for you %s'):format(arrived and 'arrived' or 'did not make it'))
    if not arrived or forMe ~= job then
        if forMe == job then job.state = 'failed' end
        RemoveBlip(blip)
        leave(veh, medics)
        return
    end
    TaskVehicleTempAction(driver, veh, 27, 3000)
    Wait(1200)
    SetVehicleSiren(veh, false)
    SetVehicleIndicatorLights(veh, 0, true) SetVehicleIndicatorLights(veh, 1, true)
    for _, m in ipairs(medics) do TaskLeaveVehicle(m, veh, 0) end
    Wait(2000)
    at = GetEntityCoords(PlayerPedId())
    for i, m in ipairs(medics) do
        TaskGoToCoordAnyMeans(m, at.x + (i == 1 and 0.8 or -0.8), at.y, at.z, 3.0, 0, false, 786603, 0.0)
    end
    local reach = GetGameTimer() + 30000
    while GetGameTimer() < reach and forMe == job do
        Wait(400)
        if #(GetEntityCoords(medics[1]) - at) < 2.0 then break end
    end
    if #(GetEntityCoords(medics[1]) - at) > 6.0 then
        -- they could not get to you on foot (fence, wall): they come round
        SetEntityCoords(medics[1], at.x + 0.8, at.y, at.z - 0.9, false, false, false, false)
        if medics[2] then SetEntityCoords(medics[2], at.x - 0.8, at.y, at.z - 0.9, false, false, false, false) end
    end
    job.state = 'working'
    for _, m in ipairs(medics) do TaskTurnPedToFaceCoord(m, at.x, at.y, at.z, 800) end
    Wait(900)
    for _, m in ipairs(medics) do TaskStartScenarioInPlace(m, 'CODE_HUMAN_MEDIC_TEND_TO_DEAD', 0, true) end
    Wait(9000)
    if forMe ~= job then leave(veh, medics) RemoveBlip(blip) return end
    -- (2026-12-06, user: "they should pick me up and put me in the ambulance and drive me to
    -- the hospital") over the shoulder, into the back, lights and siren to the hospital
    job.state = 'carrying'
    local ok, err = pcall(function()
        local me = PlayerPedId()
        local p = GetEntityCoords(me)
        NetworkResurrectLocalPlayer(p.x, p.y, p.z, GetEntityHeading(me), true, false)
        me = PlayerPedId()
        SetEntityInvincible(me, true)
        SetEntityHealth(me, 120)
        ClearPedTasksImmediately(me)
        local carrier = medics[1]
        ClearPedTasks(carrier)
        if GMC.loadAnimDict('missfinale_c2mcs_1') and GMC.loadAnimDict('nm') then
            TaskPlayAnim(carrier, 'missfinale_c2mcs_1', 'fin_c2_mcs_1_camman', 8.0, -8.0, -1, 49, 0, false, false, false)
            AttachEntityToEntity(me, carrier, 0, 0.27, 0.15, 0.63, 0.5, 0.5, 180.0, false, false, false, false, 2, false)
            TaskPlayAnim(me, 'nm', 'firemans_carry', 8.0, -8.0, -1, 33, 0, false, false, false)
        else
            AttachEntityToEntity(me, carrier, 0, 0.27, 0.15, 0.63, 0.5, 0.5, 180.0, false, false, false, false, 2, false)
        end
        local back = GetOffsetFromEntityInWorldCoords(veh, 0.0, -4.2, 0.0)
        TaskGoStraightToCoord(carrier, back.x, back.y, back.z, 1.0, 20000, GetEntityHeading(veh), 0.5)
        if medics[2] then TaskGoStraightToCoord(medics[2], back.x + 0.8, back.y, back.z, 1.0, 20000, GetEntityHeading(veh), 0.5) end
        local walk = GetGameTimer() + 20000
        while GetGameTimer() < walk and DoesEntityExist(carrier) and #(GetEntityCoords(carrier) - back) > 1.2 do
            DisableAllControlActions(0) Wait(0)
            if not IsEntityPlayingAnim(me, 'nm', 'firemans_carry', 3) and HasAnimDictLoaded('nm') then
                TaskPlayAnim(me, 'nm', 'firemans_carry', 8.0, -8.0, -1, 33, 0, false, false, false)
            end
        end
        -- into the back of the rig
        SetVehicleDoorOpen(veh, 2, false, false) SetVehicleDoorOpen(veh, 3, false, false)
        Wait(800)
        DetachEntity(me, true, false)
        ClearPedTasksImmediately(me)
        TaskWarpPedIntoVehicle(me, veh, 1)
        ClearPedTasks(carrier)
        SetVehicleDoorsShut(veh, false)
        for i, m in ipairs(medics) do TaskEnterVehicle(m, veh, 10000, i == 1 and -1 or 0, 2.0, 1, 0) end
        local seated = GetGameTimer() + 12000
        while GetGameTimer() < seated and GetPedInVehicleSeat(veh, -1) ~= driver do DisableAllControlActions(0) Wait(0) end
        if GetPedInVehicleSeat(veh, -1) ~= driver then TaskWarpPedIntoVehicle(driver, veh, -1) end
        if medics[2] and GetPedInVehicleSeat(veh, 0) ~= medics[2] then TaskWarpPedIntoVehicle(medics[2], veh, 0) end
        -- to the hospital
        job.state = 'riding'
        local h = exports.gmc_law:NearestHospital()
        local dest = GMC.roadNode(h.coords.xyz)
        SetVehicleIndicatorLights(veh, 0, false) SetVehicleIndicatorLights(veh, 1, false)
        SetVehicleSiren(veh, true) SetVehicleHasMutedSirens(veh, false)
        TaskVehicleDriveToCoordLongrange(driver, veh, dest.x, dest.y, dest.z, 28.0, 786603, 15.0)
        print(('[gmc_jobs] riding to %s, %.0f m'):format(h.label, #(GetEntityCoords(veh) - h.coords.xyz)))
        local rideEnd = GetGameTimer() + Config.EmsRideSeconds * 1000
        local skipMsgAt = 0
        while GetGameTimer() < rideEnd and DoesEntityExist(veh) do
            Wait(0)
            DisableControlAction(0, 75, true) -- no climbing out
            if GetGameTimer() > skipMsgAt then
                skipMsgAt = GetGameTimer() + 1000
                if #(GetEntityCoords(veh) - h.coords.xyz) < 45.0 then break end
            end
            BeginTextCommandDisplayHelp('STRING')
            AddTextComponentSubstringPlayerName(('Riding to %s. Press ~b~A~s~ to skip the ride.'):format(h.label))
            EndTextCommandDisplayHelp(0, false, false, -1)
            if IsControlJustReleased(0, 191) or IsDisabledControlJustReleased(0, 191) then break end -- A / Enter
            if GetPedInVehicleSeat(veh, 1) ~= me and not IsPedInVehicle(me, veh, false) then TaskWarpPedIntoVehicle(me, veh, 1) end
        end
        print('[gmc_jobs] ambulance reached the hospital')
    end)
    if not ok then print('[gmc_jobs] ambulance ride: ' .. tostring(err)) end
    -- gmc_law takes it from here: fade out, hospital bed, nurse (a cop if you're wanted)
    DoScreenFadeOut(800)
    while not IsScreenFadedOut() do Wait(0) end
    local me = PlayerPedId()
    DetachEntity(me, true, false)
    if IsPedInAnyVehicle(me, false) then ClearPedTasksImmediately(me) end
    SetEntityInvincible(me, false)
    job.state = 'loaded'
    RemoveBlip(blip)
    Wait(3000)
    leave(veh, medics)
end

exports('ComeForPlayer', function()
    if forMe and (forMe.state == 'coming' or forMe.state == 'working' or forMe.state == 'carrying' or forMe.state == 'riding') then return end
    CreateThread(function()
        local ok, err = pcall(comeForMe)
        if not ok then print('[gmc_jobs] ambulance for you: ' .. tostring(err)) if forMe then forMe.state = 'failed' end end
    end)
end)
exports('CancelPlayerEms', function() forMe = nil end)

-- (2026-12-06, user: "the paramedic has been walking around with me on the shoulder for 3 to 5
-- minutes" - the script was reloaded mid-carry and nobody let go) if this script stops while
-- you're being carried or driven, you're let go of on the spot and can move again.
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() or not forMe then return end
    if forMe.state == 'carrying' or forMe.state == 'riding' then
        local me = PlayerPedId()
        DetachEntity(me, true, false)
        if IsPedInAnyVehicle(me, false) then TaskLeaveAnyVehicle(me, 0, 16) end
        ClearPedTasksImmediately(me)
        SetEntityInvincible(me, false)
        FreezeEntityPosition(me, false)
        if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(500) end
    end
end)
