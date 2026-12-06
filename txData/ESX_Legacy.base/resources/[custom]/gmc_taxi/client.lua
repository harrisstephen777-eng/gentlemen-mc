-- Cab service. Call from the phone (D-pad Up > Phone > Call a cab) or /cab.
local KEY = GMC.KEY -- A / E
local cab = nil     -- { veh, driver, blip, dest, label, cancelled }
local skipAt, skipUsed = 0, 0
RegisterCommand('+gmc_cabskip', function() skipAt = GetGameTimer() print('[gmc_taxi] skip button') end, false)
RegisterCommand('-gmc_cabskip', function() end, false)
RegisterKeyMapping('+gmc_cabskip', 'Skip the cab ride', 'PAD_DIGITALBUTTONANY', 'RDOWN_INDEX')

local function onScreen(text)
    SetTextFont(4)
    SetTextScale(0.42, 0.42)
    SetTextColour(255, 255, 255, 255)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(GMC.buttonText(text))
    EndTextCommandDisplayText(0.5, 0.9)
end

local function places()
    local list = {}
    if IsWaypointActive() then
        local w = GetBlipInfoIdCoord(GetFirstBlipInfoId(8))
        list[#list + 1] = { label = 'My map waypoint', coords = vector3(w.x, w.y, w.z) }
    end
    if GetResourceState('gmc_myclub') == 'started' then
        local ok, c = pcall(function() return exports.gmc_myclub:PatchMakerCoords() end)
        if ok and c then list[#list + 1] = { label = 'The Patch Maker (Vinewood)', coords = c.xyz } end
    end
    if GetResourceState('gmc_story') == 'started' then
        local ok, houses = pcall(function() return exports.gmc_story:Clubhouses() end)
        if ok and houses then for _, h in ipairs(houses) do list[#list + 1] = h end end
    end
    -- (2026-12-06, user: "I want to catch a cab to skid row") the shelter door once the camp has
    -- been measured in game (gmc_skidrow); before that, the middle of the SKID zone (gmczones)
    if GetResourceState('gmc_skidrow') == 'started' then
        local sr = GlobalState.gmcSkidRow
        if sr and sr.door then
            list[#list + 1] = { label = 'Skid Row shelter (free bed)', coords = vector3(sr.door.x, sr.door.y, sr.door.z) }
        else
            local n = GMC.roadNode(vector3(367.0, -1020.0, 29.3))
            if n then list[#list + 1] = { label = 'Skid Row (Mission Row)', coords = vector3(n.x, n.y, n.z) } end
        end
    end
    for _, p in ipairs(Config.Places) do list[#list + 1] = p end
    return list
end

local function cleanup(keepCar)
    if not cab then return end
    GMC.removeBlip(cab.blip)
    local veh, driver = cab.veh, cab.driver
    cab = nil
    if keepCar and DoesEntityExist(veh) and IsPedInVehicle(PlayerPedId(), veh, false) then
        TaskLeaveVehicle(PlayerPedId(), veh, 16) -- never drive off with the passenger
        Wait(1000)
    end
    if keepCar and DoesEntityExist(driver) and DoesEntityExist(veh) then
        -- drive off, then disappear
        TaskVehicleDriveWander(driver, veh, 15.0, Config.DriveStyle)
        SetPedKeepTask(driver, true)
        SetTimeout(30000, function()
            if DoesEntityExist(driver) then DeleteEntity(driver) end
            if DoesEntityExist(veh) then DeleteEntity(veh) end
        end)
    else
        if DoesEntityExist(driver) then DeleteEntity(driver) end
        if DoesEntityExist(veh) then DeleteEntity(veh) end
    end
end

local function spawnCab(near)
    local spot = GMC.randomRoadSpot(near, Config.SpawnMin, Config.SpawnMax)
    local veh = GMC.spawnVehicleOnRoad(Config.CarModel, spot)
    if not veh then return nil end
    SetVehicleColours(veh, 88, 88)
    SetVehicleDoorsLocked(veh, 1)
    local model = Config.DriverModels[math.random(#Config.DriverModels)]
    if not GMC.loadModel(model) then DeleteEntity(veh) return nil end
    local driver = CreatePedInsideVehicle(veh, 26, model, -1, true, false)
    SetModelAsNoLongerNeeded(model)
    SetEntityAsMissionEntity(driver, true, true)
    SetBlockingOfNonTemporaryEvents(driver, true)
    SetEntityInvincible(driver, true)
    SetPedCanBeDraggedOut(driver, false)
    SetDriverAbility(driver, 1.0)
    SetDriverAggressiveness(driver, 0.0)
    local blip = AddBlipForEntity(veh)
    SetBlipSprite(blip, 198)
    SetBlipColour(blip, 5)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName('Your cab')
    EndTextCommandSetBlipName(blip)
    return veh, driver, blip
end

-- Skip: jump the cab to the destination. The road there has to load first,
-- so move the cab over, wait for the area to stream in, THEN find the curb.
local function teleportCab(pos)
    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(0) end
    FreezeEntityPosition(cab.veh, true)
    SetEntityCoords(cab.veh, pos.x, pos.y, pos.z + 2.0, false, false, false, false)
    local t0 = GetGameTimer()
    while GetGameTimer() - t0 < 3000 do
        RequestCollisionAtCoord(pos.x, pos.y, pos.z)
        Wait(100)
    end
    local node, heading = GMC.roadNode(pos)
    if #(vector2(node.x, node.y) - vector2(pos.x, pos.y)) > 100.0 then
        node, heading = vector3(pos.x, pos.y, GMC.groundZ(pos.x, pos.y, pos.z)), GetEntityHeading(cab.veh)
    end
    SetEntityCoords(cab.veh, node.x, node.y, node.z + 0.5, false, false, false, false)
    SetEntityHeading(cab.veh, heading)
    FreezeEntityPosition(cab.veh, false)
    SetVehicleOnGroundProperly(cab.veh)
    Wait(500)
    DoScreenFadeIn(800)
end

local function ride()
    local me = PlayerPedId()
    -- 1. drive to the player
    local pickup = GMC.roadNode(GetEntityCoords(me))
    TaskVehicleDriveToCoord(cab.driver, cab.veh, pickup.x, pickup.y, pickup.z, 18.0, 0, Config.CarModel, Config.DriveStyle, 6.0, true)
    SetPedKeepTask(cab.driver, true)
    GMC.notify('Downtown Cab Co.', 'A cab is on the way. It\'s on your map.', 'inform')
    local t0 = GetGameTimer()
    while cab and not cab.cancelled and #(GetEntityCoords(cab.veh) - GetEntityCoords(PlayerPedId())) > 15.0 do
        if GetGameTimer() - t0 > Config.ArriveTimeoutSec * 1000 then
            -- stuck in traffic: it shows up around the corner
            local p = GetEntityCoords(PlayerPedId())
            local node = GMC.roadNode(p)
            SetEntityCoords(cab.veh, node.x, node.y, node.z + 0.5, false, false, false, false)
            SetVehicleOnGroundProperly(cab.veh)
            break
        end
        Wait(500)
    end
    if not cab or cab.cancelled then return cleanup(true) end
    TaskVehicleTempAction(cab.driver, cab.veh, 1, 2000) -- brake

    -- 2. get in
    GMC.notify('Downtown Cab Co.', 'Your cab is here.', 'success')
    t0 = GetGameTimer()
    while cab and not cab.cancelled do
        me = PlayerPedId()
        if GetVehiclePedIsIn(me, false) == cab.veh then break end
        local d = #(GetEntityCoords(cab.veh) - GetEntityCoords(me))
        if d < 10.0 then
            -- Y (F on keyboard) = get in the back. Blocked from its normal use so you don't drag the driver out.
            DisableControlAction(0, 23, true)
            onScreen(IsUsingKeyboard(0) and '[F] Get in the cab' or '[Y] Get in the cab')
            if IsDisabledControlJustPressed(0, 23) or IsControlJustReleased(0, KEY) then
                local seat = IsVehicleSeatFree(cab.veh, 2) and 2 or 1
                TaskEnterVehicle(me, cab.veh, 10000, seat, 1.0, 1, 0)
            end
        else
            onScreen('Walk to your cab (yellow on the map)')
        end
        if GetGameTimer() - t0 > 180000 then
            GMC.notify('Downtown Cab Co.', 'The driver got tired of waiting and left.', 'error')
            return cleanup(true)
        end
        Wait(0)
    end
    if not cab or cab.cancelled then return cleanup(true) end

    -- 3. drive to the destination
    lib.callback.await('gmc_taxi:start', false)
    -- Drive toward the real destination. Road data only exists near the player,
    -- so the exact curb spot is picked once the cab is close (within 250 m).
    local target = cab.dest
    local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end
    local function driveLong()
        TaskVehicleDriveToCoordLongrange(cab.driver, cab.veh, target.x, target.y, target.z, Config.Speed, Config.DriveStyle, 20.0)
        SetPedKeepTask(cab.driver, true)
    end
    driveLong()
    print(('[gmc_taxi] ride to %s (%.0f m)'):format(cab.label, flat(GetEntityCoords(cab.veh), target)))
    GMC.notify('Driver', ('"%s? You got it."'):format(cab.label), 'inform')
    local refined, stillSince = false, nil
    -- the waypoint as it was when the ride started; set a new one and the driver changes course
    local function waypoint()
        if not IsWaypointActive() then return nil end
        local w = GetBlipInfoIdCoord(GetFirstBlipInfoId(8))
        return vector3(w.x, w.y, w.z)
    end
    local lastWp, lastWpCheck = waypoint(), 0
    while cab do
        me = PlayerPedId()
        if GetVehiclePedIsIn(me, false) ~= cab.veh then print('[gmc_taxi] passenger got out early') break end
        local pos = GetEntityCoords(cab.veh)
        if GetGameTimer() - lastWpCheck > 1000 then
            lastWpCheck = GetGameTimer()
            local wp = waypoint()
            if wp and (not lastWp or flat(wp, lastWp) > 30.0) then
                lastWp = wp
                cab.dest = vector3(wp.x, wp.y, pos.z) -- map waypoints have no real height; fixed up near the end
                cab.label = 'your new waypoint'
                target, refined, stillSince = cab.dest, false, nil
                driveLong()
                print(('[gmc_taxi] new waypoint - changing course (%.0f m)'):format(flat(pos, target)))
                GMC.notify('Driver', '"Change of plans? No problem."', 'inform')
            elseif not wp then
                lastWp = nil
            end
        end
        local d = flat(pos, target)
        if not refined and flat(pos, cab.dest) < 250.0 then
            refined = true
            cab.dest = vector3(cab.dest.x, cab.dest.y, GMC.groundZ(cab.dest.x, cab.dest.y, pos.z + 50.0))
            local node = GMC.roadNode(cab.dest)
            if flat(node, cab.dest) < 80.0 then target = node end
            TaskVehicleDriveToCoord(cab.driver, cab.veh, target.x, target.y, target.z, 12.0, 0, Config.CarModel, Config.DriveStyle, 8.0, true)
            SetPedKeepTask(cab.driver, true)
            print(('[gmc_taxi] close - pulling up at the curb (%.0f m from the spot)'):format(flat(target, cab.dest)))
            d = flat(pos, target)
        end
        if d < 25.0 then print('[gmc_taxi] arrived') break end
        if GetEntitySpeed(cab.veh) < 1.0 then
            stillSince = stillSince or GetGameTimer()
            local still = GetGameTimer() - stillSince
            if still > 4000 and flat(pos, cab.dest) < 90.0 then print('[gmc_taxi] stopped close enough') break end
            if still > 15000 then
                print(('[gmc_taxi] stuck %.0f m away - driving on'):format(d))
                if refined then
                    TaskVehicleDriveToCoord(cab.driver, cab.veh, target.x, target.y, target.z, 12.0, 0, Config.CarModel, Config.DriveStyle, 8.0, true)
                else
                    driveLong()
                end
                stillSince = nil
            end
        else
            stillSince = nil
        end
        onScreen('[G] Skip the ride')
        -- (2026-12-06) the user pressed A here and nothing happened: listen to the cab's own
        -- binding and the plain A / Enter controls as well as Interact
        local skip = IsControlJustReleased(0, KEY) or (skipAt > skipUsed and GetGameTimer() - skipAt < 500)
            or IsDisabledControlJustPressed(0, 201) or IsDisabledControlJustPressed(0, 18)
        if skip then skipUsed = skipAt end
        if skip then
            print('[gmc_taxi] ride skipped')
            teleportCab(cab.dest)
            break
        end
        Wait(0)
    end
    if not cab then return end
    -- Stop for real: cancel the drive order, brake until the cab stands still.
    ClearPedTasks(cab.driver)
    TaskVehicleTempAction(cab.driver, cab.veh, 6, 10000) -- 6 = brake hard and hold
    local tStop = GetGameTimer()
    while GetEntitySpeed(cab.veh) > 0.5 and GetGameTimer() - tStop < 6000 do Wait(100) end
    SetVehicleHandbrake(cab.veh, true)
    print(('[gmc_taxi] stopped (speed %.1f)'):format(GetEntitySpeed(cab.veh)))

    -- 4. pay and get out
    local ok, fare, how = lib.callback.await('gmc_taxi:pay', false)
    if ok then
        GMC.notify('Driver', ('"That\'s $%d." (paid by %s)'):format(fare, how), 'success')
    else
        GMC.notify('Driver', ('"$%d and you\'re broke? Get out of my cab!"'):format(fare), 'error')
    end
    me = PlayerPedId()
    if IsPedInVehicle(me, cab.veh, false) then
        TaskLeaveVehicle(me, cab.veh, 0)
        local t1 = GetGameTimer()
        while IsPedInVehicle(me, cab.veh, false) and GetGameTimer() - t1 < 6000 do Wait(200) end
        if IsPedInVehicle(me, cab.veh, false) then
            TaskLeaveVehicle(me, cab.veh, 16) -- 16 = step straight out
            Wait(1000)
        end
    end
    print(('[gmc_taxi] dropped off: %s'):format(tostring(not IsPedInVehicle(PlayerPedId(), cab.veh, false))))
    -- leave only once the passenger is clear
    Wait(1500)
    SetVehicleHandbrake(cab.veh, false)
    cleanup(true)
end

-- Where a cab can take you, with distance-based fare (or "you are here").
local function destinations()
    local list = places()
    local here = GetEntityCoords(PlayerPedId())
    for _, p in ipairs(list) do
        local m = #(vector2(here.x, here.y) - vector2(p.coords.x, p.coords.y))
        p.here = m < 150.0
        p.fare = math.floor(Config.BaseFare + m / 1000.0 * Config.PerKm)
        p.info = p.here and ('Only %d m away - walk it.'):format(math.floor(m)) or ('About $%d'):format(p.fare)
    end
    return list
end

-- Book a cab to one destination (from the phone or the menu).
local function callCabTo(p)
    if cab then
        GMC.notify('Downtown Cab Co.', 'Your cab is already coming.', 'error')
        return false
    end
    if IsPedInAnyVehicle(PlayerPedId(), false) then
        GMC.notify('Downtown Cab Co.', 'Get off your ride first.', 'error')
        return false
    end
    if p.here then
        GMC.notify('Downtown Cab Co.', ('You\'re already at %s - it\'s right here.'):format(p.label), 'inform')
        return false
    end
    local veh, driver, blip = spawnCab(GetEntityCoords(PlayerPedId()))
    if not veh then
        GMC.notify('Downtown Cab Co.', 'No cabs free right now. Try again in a minute.', 'error')
        return false
    end
    cab = { veh = veh, driver = driver, blip = blip, dest = p.coords, label = p.label }
    CreateThread(ride)
    return true
end

local function callCab()
    if cab then
        GMC.notify('Downtown Cab Co.', 'Your cab is already coming.', 'error')
        return
    end
    local list = destinations()
    local choices = {}
    for i, p in ipairs(list) do
        choices[i] = { label = p.here and (p.label .. ' (you are here)') or p.label, value = i, description = p.info }
    end
    local pick = GMC.choose('Call a cab - where to?', choices)
    if pick then callCabTo(list[pick]) end
end

local function cancelCab()
    if not cab then GMC.notify('Downtown Cab Co.', 'You don\'t have a cab coming.', 'inform') return end
    if GetVehiclePedIsIn(PlayerPedId(), false) == cab.veh then
        GMC.notify('Downtown Cab Co.', 'Ask the driver to skip instead, or just get out.', 'inform')
        return
    end
    cab.cancelled = true
    GMC.notify('Downtown Cab Co.', 'Cab cancelled.', 'inform')
end

exports('CallCab', callCab)
exports('CancelCab', cancelCab)
exports('HasCab', function() return cab ~= nil end)
-- for the phone: { {label, coords, here, fare, info} }, and book one of them
exports('Destinations', function()
    local out = {}
    for i, p in ipairs(destinations()) do out[i] = { label = p.label, coords = p.coords, here = p.here, fare = p.fare, info = p.info } end
    return out
end)
exports('CallCabTo', function(p) return callCabTo(p) end)
-- (2026-12-06, user: "the presets can stay and I need an option to make my own waypoint"):
-- the map opens, you drop a waypoint anywhere (A), close the map (B), and the cab is booked
-- to that spot. Nothing is routed for you: the waypoint is the one you put down.
local function pickOnMap()
    if cab then GMC.notify('Downtown Cab Co.', 'Your cab is already coming.', 'error') return end
    local before = IsWaypointActive() and GetBlipInfoIdCoord(GetFirstBlipInfoId(8)) or nil
    Wait(300)
    ActivateFrontendMenu(`FE_MENU_VERSION_MP_PAUSE`, false, -1)
    local t = GetGameTimer()
    while not IsPauseMenuActive() and GetGameTimer() - t < 3000 do Wait(0) end
    GMC.notify('Downtown Cab Co.', 'Put your waypoint where you want to go (A on the map), then close the map (B).', 'inform', 10000)
    while IsPauseMenuActive() do Wait(100) end
    Wait(300)
    if not IsWaypointActive() then
        GMC.notify('Downtown Cab Co.', 'No waypoint on the map - no cab booked.', 'inform')
        return
    end
    local w = GetBlipInfoIdCoord(GetFirstBlipInfoId(8))
    local p = GetEntityCoords(PlayerPedId())
    local d = #(vector2(w.x, w.y) - vector2(p.x, p.y))
    if d < 60.0 then GMC.notify('Downtown Cab Co.', ("That's only %d m away - walk it."):format(math.floor(d)), 'inform') return end
    if before and #(vector2(before.x, before.y) - vector2(w.x, w.y)) < 1.0 then
        print('[gmc_taxi] map pick: kept the waypoint that was already set')
    end
    local spot = { label = 'your waypoint', coords = vector3(w.x, w.y, p.z) }
    for _, q in ipairs(destinations()) do
        if q.label == 'My map waypoint' then spot.fare = q.fare spot.coords = q.coords break end
    end
    if callCabTo(spot) then
        GMC.notify('Downtown Cab Co.', ('Cab booked to your waypoint (%.1f km)%s.'):format(d / 1000, spot.fare and (', about $' .. spot.fare) or ''), 'success')
    end
end
exports('PickOnMap', function() CreateThread(pickOnMap) end)
RegisterCommand('cab', callCab, false)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then cleanup(false) end
end)
