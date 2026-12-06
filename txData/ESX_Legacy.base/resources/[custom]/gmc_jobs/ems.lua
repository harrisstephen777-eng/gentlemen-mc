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
    local giveUp = GetGameTimer() + E.giveUpSeconds * 1000
    local arrived = false
    while GetGameTimer() < giveUp do
        Wait(500)
        if not DoesEntityExist(veh) or not DoesEntityExist(body) or IsEntityDead(driver) then break end
        if #(GetEntityCoords(veh) - stop) < 18.0 and GetEntitySpeed(veh) < 2.0 then arrived = true break end
    end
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
        TaskGoStraightToCoord(m, at.x + (i == 1 and 0.8 or -0.8), at.y, at.z, 1.6, 15000, 0.0, 0.3)
    end
    local reach = GetGameTimer() + 20000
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
            if not IsPedAPlayer(ped) and IsPedHuman(ped) and IsPedDeadOrDying(ped, true) and not EMS_CLAIMED[ped] then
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
