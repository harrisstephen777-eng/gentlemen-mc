ESX = exports['es_extended']:getSharedObject()
local KEY = Config.ActionKey
local state = { houses = {}, clubhouse = false }
local houseBlips, clubBlip = {}, nil
local insideHouse = nil
local insideAt = nil -- where you stand inside (the high-end apartment's floor, or the studio)

-- the floor inside an interior, checked in game (ray down + the spot is inside an interior)
local function floorIn(c)
    local int = GetInteriorAtCoords(c.x, c.y, c.z)
    if int ~= 0 then
        PinInteriorInMemory(int)
        local t = GetGameTimer()
        while not IsInteriorReady(int) and GetGameTimer() - t < 5000 do Wait(50) end
    end
    for r = 0.0, 4.0, 1.0 do
        for a = 0, 315, (r == 0 and 360 or 45) do
            local x, y = c.x + math.cos(math.rad(a)) * r, c.y + math.sin(math.rad(a)) * r
            local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, c.z + 1.5, x, y, c.z - 3.0, 1, PlayerPedId(), 0)
            local _, hit, pos = GetShapeTestResult(h)
            if (hit == true or hit == 1) and GetInteriorAtCoords(pos.x, pos.y, pos.z + 0.5) ~= 0 then return vector3(pos.x, pos.y, pos.z + 1.0) end
        end
    end
end

local HOUSES = {}
for _, h in ipairs(Config.Houses) do HOUSES[h.id] = h end

local function owns(id)
    for _, h in ipairs(state.houses) do if h == id then return true end end
    return false
end

local function refresh()
    local s = lib.callback.await('gmc_property:state', false)
    if not s then return end
    state = s
    for _, b in pairs(houseBlips) do GMC.removeBlip(b) end
    houseBlips = {}
    for _, h in ipairs(Config.Houses) do
        local mine = owns(h.id)
        houseBlips[h.id] = GMC.blip(h.door, mine and 40 or 374, mine and 2 or 0, mine and 'Your home' or 'Apartment for sale')
        if not mine then SetBlipAsShortRange(houseBlips[h.id], true) end
    end
    GMC.removeBlip(clubBlip)
    clubBlip = nil
    if state.clubhouse then
        clubBlip = GMC.blip(state.clubhouse, 357, 40, 'Clubhouse Garage')
        SetBlipAsShortRange(clubBlip, true)
    end
end

CreateThread(function()
    for _, g in ipairs(Config.Garages) do
        local b = GMC.blip(g.point, 357, 3, 'Garage')
        SetBlipAsShortRange(b, true)
    end
    local b = GMC.blip(Config.Impound.point, 68, 1, Config.Impound.label)
    SetBlipAsShortRange(b, true)
    while not ESX or not ESX.IsPlayerLoaded or not ESX.IsPlayerLoaded() do Wait(1000) end
    refresh()
end)

RegisterNetEvent('esx:playerLoaded', function() SetTimeout(3000, refresh) end)
RegisterNetEvent('gmc_club:update', function() SetTimeout(1000, refresh) end)
RegisterNetEvent('gmc_club:clubhouse', function() SetTimeout(1000, refresh) end)

-- Vehicles ------------------------------------------------------------------

local function modelName(model)
    local name = model and GetDisplayNameFromVehicleModel(model) or 'Vehicle'
    local label = GetLabelText(name)
    return label ~= 'NULL' and label or name
end

local function spawnOwned(props, at, noWarp)
    local model = props.model
    if not model or not GMC.loadModel(model) then GMC.notify('Garage', 'Couldn\'t load that vehicle.', 'error') return end
    local x, y, z, h
    if at.w then
        x, y, z, h = at.x, at.y, GMC.groundZ(at.x, at.y, at.z), at.w
    else
        local node, heading = GMC.roadNode(at)
        x, y, z, h = node.x, node.y, node.z, heading
    end
    local veh = CreateVehicle(model, x, y, z + 0.5, h, true, false)
    SetVehicleOnGroundProperly(veh)
    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleHasBeenOwnedByPlayer(veh, true)
    lib.setVehicleProperties(veh, props)
    SetVehicleNumberPlateText(veh, props.plate)
    SetModelAsNoLongerNeeded(model)
    TriggerServerEvent('gmc_property:spawned', props.plate, NetworkGetNetworkIdFromEntity(veh))
    if noWarp then return veh end
    TaskWarpPedIntoVehicle(PlayerPedId(), veh, -1)
    return veh
end

local function vehicleMenu(where, spawnAt)
    local list = lib.callback.await('gmc_property:list', false, where)
    local options = {}
    for _, v in ipairs(list or {}) do
        local desc = ({ garage = 'Parked here', out = 'Out on the street - press to mark it on your map' })[v.status]
            or ('Towed. Fee $%d'):format(Config.Impound.fee)
        options[#options + 1] = {
            title = ('%s  [%s]'):format(modelName(v.model), v.plate), description = desc,
            icon = v.status == 'out' and 'location-dot' or 'car',
            onSelect = function()
                if v.status == 'out' then
                    local c = lib.callback.await('gmc_property:locate', false, v.plate)
                    if c then SetNewWaypoint(c.x, c.y) GMC.notify('Garage', 'Marked on your map.')
                    else GMC.notify('Garage', 'Can\'t find it right now. If it was wrecked it will show at the impound lot soon.', 'error') end
                    return
                end
                local ok, props = lib.callback.await('gmc_property:takeOut', false, v.plate, where)
                if ok then spawnOwned(props, spawnAt) else GMC.notify('Garage', props or 'Not now.', 'error') end
            end,
        }
    end
    if #options == 0 then
        options[1] = { title = where == 'impound' and 'Nothing of yours has been towed.' or 'You have no vehicles here.', disabled = true }
    end
    lib.registerContext({ id = 'gmc_garage', title = where == 'impound' and Config.Impound.label or 'Your vehicles', options = options })
    lib.showContext('gmc_garage')
end

local function parkCurrent()
    local veh = GetVehiclePedIsIn(PlayerPedId(), false)
    if veh == 0 then return end
    local props = lib.getVehicleProperties(veh)
    local ok, msg = lib.callback.await('gmc_property:park', false, NetworkGetNetworkIdFromEntity(veh), props)
    if ok then GMC.notify('Garage', ('Parked [%s].'):format(msg), 'success')
    else GMC.notify('Garage', msg or 'Not now.', 'error') end
end

-- Houses --------------------------------------------------------------------

local function teleport(c, heading)
    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(0) end
    local ped = PlayerPedId()
    RequestCollisionAtCoord(c.x, c.y, c.z)
    SetEntityCoords(ped, c.x, c.y, c.z, false, false, false, false)
    if heading then SetEntityHeading(ped, heading) end
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 5000 do Wait(0) end
    DoScreenFadeIn(500)
end

local function leaveHouse()
    local door = lib.callback.await('gmc_property:leave', false)
    insideHouse = nil
    if door then teleport(door) end
end

local function houseMenu(h)
    if owns(h.id) then
        if lib.callback.await('gmc_property:enter', false, h.id) then
            insideHouse = h.id
            local e = Config.Interior.enter
            insideAt = e.xyz
            if h.inside then
                teleport(h.inside)
                FreezeEntityPosition(PlayerPedId(), true)
                local f = floorIn(h.inside)
                FreezeEntityPosition(PlayerPedId(), false)
                if f then
                    SetEntityCoords(PlayerPedId(), f.x, f.y, f.z - 0.9, false, false, false, false)
                    insideAt = f
                    print(('[gmc_property] %s: high-end apartment, floor %.2f %.2f %.2f'):format(h.id, f.x, f.y, f.z))
                else
                    print(('[gmc_property] %s: apartment did not check out, using the studio'):format(h.id))
                    teleport(e.xyz, e.w)
                end
            else
                teleport(e.xyz, e.w)
            end
            GMC.notify(h.label, 'Home. Press [G] by the door for your stash or to head out.')
        end
        return
    end
    local alert = lib.alertDialog({
        header = h.label,
        content = ('Price: **$%d** (from your bank).\n\nComes with a private stash and a garage out front. You can own one home.'):format(h.price),
        centered = true, cancel = true, labels = { confirm = 'Buy it', cancel = 'Not now' },
    })
    if alert ~= 'confirm' then return end
    local ok, msg = lib.callback.await('gmc_property:buyHouse', false, h.id)
    if ok then
        GMC.notify(h.label, 'Keys are yours. Welcome home.', 'success', 10000)
        refresh()
    else
        GMC.notify(h.label, msg or 'Not now.', 'error')
    end
end

local function insideMenu()
    lib.registerContext({
        id = 'gmc_house_inside', title = HOUSES[insideHouse] and HOUSES[insideHouse].label or 'Home',
        options = {
            { title = 'Open your stash', icon = 'box-open', onSelect = function()
                exports.ox_inventory:openInventory('stash', 'gmc_house_' .. insideHouse)
            end },
            { title = 'Leave', icon = 'door-open', onSelect = leaveHouse },
        },
    })
    lib.showContext('gmc_house_inside')
end

-- Logged off inside a house? Put them back outside.
CreateThread(function()
    while not ESX.IsPlayerLoaded() do Wait(1000) end
    Wait(8000)
    local nearInside = #(GetEntityCoords(PlayerPedId()) - Config.Interior.enter.xyz) < 40.0
    for _, h in ipairs(Config.Houses) do if h.inside and #(GetEntityCoords(PlayerPedId()) - h.inside) < 30.0 then nearInside = true end end
    if not insideHouse and nearInside then
        leaveHouse()
    end
end)

-- Prompts -------------------------------------------------------------------

local function garageHere(p)
    for _, g in ipairs(Config.Garages) do
        if #(p - g.point) < 12.0 then return g.spawn end
    end
    for _, id in ipairs(state.houses) do
        if HOUSES[id] and #(p - HOUSES[id].door) < 15.0 then return HOUSES[id].door end
    end
    if state.clubhouse then
        local c = vector3(state.clubhouse.x, state.clubhouse.y, state.clubhouse.z)
        if #(p - c) < 20.0 then return c end
    end
    -- clubhouses & businesses you bought (gmc_places)
    local okP, doors = pcall(function() return exports.gmc_places:OwnedDoors() end)
    if okP and doors then for _, d in ipairs(doors) do if #(p - d) < 15.0 then return d end end end
end

CreateThread(function()
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        local inVeh = IsPedInAnyVehicle(ped, false)
        local prompt, action

        if insideHouse then
            if #(p - (insideAt or Config.Interior.enter.xyz)) < Config.Interior.menuRadius then
                prompt, action = '[G] Stash / leave', insideMenu
            end
        else
            local spawnAt = garageHere(p)
            if spawnAt then
                if inVeh and GetPedInVehicleSeat(GetVehiclePedIsIn(ped, false), -1) == ped then
                    prompt, action = '[G] Park this vehicle', parkCurrent
                elseif not inVeh then
                    prompt, action = '[G] Your vehicles', function() vehicleMenu('garage', spawnAt) end
                end
            end
            if not inVeh and #(p - Config.Impound.point) < 4.0 then
                prompt, action = '[G] Impound lot', function() vehicleMenu('impound', Config.Impound.spawn) end
            end
            if not inVeh then
                for _, h in ipairs(Config.Houses) do
                    if #(p - h.door) < 2.0 then
                        prompt = owns(h.id) and '[G] Go inside' or ('[G] For sale: $%d - look around'):format(h.price)
                        action = function() houseMenu(h) end
                        break
                    end
                end
            end
        end

        if prompt then
            sleep = 0
            GMC.prompt(prompt)
            if IsControlJustReleased(0, KEY) then GMC.prompt(nil) action() end
        else
            GMC.prompt(nil)
        end
        Wait(sleep)
    end
end)

-- Phone apps ("Homes" and "Rides") -------------------------------------------
RegisterNetEvent('gmc_property:refresh', function() refresh() end)

exports('PhoneHomes', function()
    refresh()
    local out = {}
    for _, h in ipairs(Config.Houses) do
        out[#out + 1] = { id = h.id, label = h.label, price = h.price, owned = owns(h.id), door = h.door, desc = h.desc }
    end
    return out, #state.houses, Config.MaxHouses
end)

exports('PhoneBuyHome', function(id)
    local ok, msg = lib.callback.await('gmc_property:buyHouse', false, id, true)
    refresh()
    return ok, msg
end)

exports('PhoneRides', function()
    local out = {}
    for _, where in ipairs({ 'garage', 'impound' }) do
        for _, v in ipairs(lib.callback.await('gmc_property:list', false, where) or {}) do
            out[#out + 1] = { plate = v.plate, name = modelName(v.model), status = v.status }
        end
    end
    return out, Config.Delivery.fee, Config.Impound
end)

exports('PhoneDeliver', function(plate)
    local ok, props = lib.callback.await('gmc_property:takeOut', false, plate, 'delivery')
    if not ok then GMC.notify('Rides', props or 'Not now.', 'error') return end
    GMC.notify('Rides', 'Your ride is on its way. It\'ll be parked on the nearest road in a moment.', 'success')
    Wait(6000)
    local veh = spawnOwned(props, GetEntityCoords(PlayerPedId()), true)
    if veh and DoesEntityExist(veh) then
        local b = AddBlipForEntity(veh)
        SetBlipSprite(b, GetVehicleClass(veh) == 8 and 226 or 225) SetBlipColour(b, 2)
        BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Your delivered ride') EndTextCommandSetBlipName(b)
        GMC.notify('Rides', 'Delivered - it\'s marked green on your map, on the road right near you.', 'success')
        CreateThread(function()
            while DoesEntityExist(veh) and GetVehiclePedIsIn(PlayerPedId(), false) ~= veh do Wait(1000) end
            RemoveBlip(b)
        end)
    end
end)

-- Kickstand Valet (phone "Valet" app) -----------------------------------------
-- A rider in a valet jacket brings your vehicle to you along real roads.
local valetBusy = false

local function getControl(veh)
    local t = GetGameTimer()
    NetworkRequestControlOfEntity(veh)
    while not NetworkHasControlOfEntity(veh) and GetGameTimer() - t < 3000 do
        Wait(100)
        NetworkRequestControlOfEntity(veh)
    end
    return NetworkHasControlOfEntity(veh)
end

local function dropNear(veh, target)
    -- at the curb beside you, not in the middle of the street (2026-12-06)
    local spot, heading = GMC.curbSpot(target)
    SetEntityCoords(veh, spot.x, spot.y, spot.z + 0.5, false, false, false, false)
    SetEntityHeading(veh, heading)
    SetVehicleOnGroundProperly(veh)
end

local function runValet(veh, name)
    local isBike = GetVehicleClass(veh) == 8
    local blip = AddBlipForEntity(veh)
    SetBlipSprite(blip, isBike and 226 or 225) SetBlipColour(blip, 5)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Valet: your ' .. name) EndTextCommandSetBlipName(blip)

    local driver
    local dm = joaat(Config.Valet.driverModel)
    if GMC.loadModel(dm) then
        driver = CreatePedInsideVehicle(veh, 4, dm, -1, true, false)
        SetModelAsNoLongerNeeded(dm)
    end
    if driver and DoesEntityExist(driver) then
        SetEntityAsMissionEntity(driver, true, true)
        SetBlockingOfNonTemporaryEvents(driver, true)
        SetPedKeepTask(driver, true)
        SetDriverAbility(driver, 1.0)
        SetDriverAggressiveness(driver, 0.0)
    end
    SetVehicleEngineOn(veh, true, true, false)
    SetVehicleDoorsLocked(veh, 1)

    local t0, lastTask, lastMove = GetGameTimer(), 0, GetGameTimer()
    local lastPos = GetEntityCoords(veh)
    local arrived = false
    while DoesEntityExist(veh) do
        Wait(500)
        local target = GetEntityCoords(PlayerPedId())
        local vpos = GetEntityCoords(veh)
        if #(vpos - target) < 30.0 then arrived = true break end
        if not driver or not DoesEntityExist(driver) or IsPedDeadOrDying(driver, true) or GetPedInVehicleSeat(veh, -1) ~= driver then break end
        if GetGameTimer() - lastTask > 8000 then -- re-aim at you every few seconds, in case you moved
            local node = GMC.roadNode(target)
            TaskVehicleDriveToCoordLongrange(driver, veh, node.x, node.y, node.z, 17.0, 786603, 10.0)
            lastTask = GetGameTimer()
        end
        if #(vpos - lastPos) > 4.0 then lastPos, lastMove = vpos, GetGameTimer() end
        if GetGameTimer() - lastMove > 20000 then print('[gmc_property] valet stuck, dropping near player') break end
        if GetGameTimer() - t0 > Config.Valet.maxRideSec * 1000 then print('[gmc_property] valet timed out, dropping near player') break end
    end
    if not DoesEntityExist(veh) then
        RemoveBlip(blip)
        GMC.notify('Kickstand Valet', 'Your rider had a problem on the way. Check the impound lot.', 'error')
        return
    end

    if arrived and driver and DoesEntityExist(driver) then
        -- the last bit slowly, right up to the curb beside you (2026-12-06)
        local curb, curbH = GMC.curbSpot(GetEntityCoords(PlayerPedId()))
        TaskVehicleDriveToCoord(driver, veh, curb.x, curb.y, curb.z, 5.0, 0, GetEntityModel(veh), 786603, 1.5, 0.0)
        local t1 = GetGameTimer()
        while GetGameTimer() - t1 < 15000 and #(GetEntityCoords(veh) - curb) > 2.5 do Wait(250) end
        TaskVehicleTempAction(driver, veh, 27, 2500) -- brake and stop
        Wait(1200)
        TaskLeaveVehicle(driver, veh, 0)
        local t = GetGameTimer()
        while IsPedInVehicle(driver, veh, false) and GetGameTimer() - t < 6000 do Wait(200) end
        -- didn't make it all the way (traffic, a parked car): set it right at the curb
        if #(GetEntityCoords(veh) - curb) > 2.5 and getControl(veh) then
            SetEntityCoords(veh, curb.x, curb.y, curb.z + 0.5, false, false, false, false)
            SetEntityHeading(veh, curbH)
            SetVehicleOnGroundProperly(veh)
        end
        SetVehicleEngineOn(veh, false, true, false)
        -- he walks over and hands you the keys, then heads off down the pavement
        TaskGoToEntity(driver, PlayerPedId(), 10000, 1.4, 1.2, 0, 0)
        local t2 = GetGameTimer()
        while GetGameTimer() - t2 < 10000 and DoesEntityExist(driver) and #(GetEntityCoords(driver) - GetEntityCoords(PlayerPedId())) > 1.8 do Wait(200) end
        if GMC.loadAnimDict('mp_common') then
            TaskPlayAnim(driver, 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 50, 0, false, false, false)
            TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_b', 8.0, -8.0, 2000, 50, 0, false, false, false)
        end
        Wait(1800)
        TaskWanderStandard(driver, 10.0, 10)
        GMC.notify('Kickstand Valet', ('"Here\'s your keys." Your %s is parked at the curb.'):format(name), 'success', 8000)
    else
        if getControl(veh) then
            if driver and DoesEntityExist(driver) then DeleteEntity(driver) end
            dropNear(veh, GetEntityCoords(PlayerPedId()))
        end
        GMC.notify('Kickstand Valet', ('Traffic was bad - your %s is parked at the curb right near you.'):format(name), 'success', 8000)
    end
    if driver and DoesEntityExist(driver) then
        local d = driver
        SetTimeout(30000, function() if DoesEntityExist(d) then SetEntityAsNoLongerNeeded(d) end end)
    end
    CreateThread(function()
        local t = GetGameTimer()
        while DoesEntityExist(veh) and GetVehiclePedIsIn(PlayerPedId(), false) ~= veh and GetGameTimer() - t < 300000 do Wait(1000) end
        RemoveBlip(blip)
    end)
end

exports('PhoneValet', function(plate)
    if valetBusy then GMC.notify('Kickstand Valet', 'A rider is already on the way.', 'error') return end
    if insideHouse then GMC.notify('Kickstand Valet', 'Step outside first.', 'error') return end
    valetBusy = true
    local ok, job = lib.callback.await('gmc_property:valet', false, plate)
    if not ok then valetBusy = false GMC.notify('Kickstand Valet', job or 'Not now.', 'error') return end
    local props = job.props
    local name = modelName(props.model)
    GMC.notify('Kickstand Valet', ('Got it - a rider is bringing your %s. Watch for the yellow marker.'):format(name), 'success', 8000)

    local veh
    if job.mode == 'existing' then
        local ent = NetworkDoesNetworkIdExist(job.netId) and NetToVeh(job.netId) or 0
        if ent ~= 0 and DoesEntityExist(ent) and #(GetEntityCoords(ent) - GetEntityCoords(PlayerPedId())) < 350.0 and getControl(ent) then
            veh = ent
        else
            lib.callback.await('gmc_property:valetReplace', false, props.plate)
        end
    end
    if not veh then
        local node, heading = GMC.randomRoadSpot(GetEntityCoords(PlayerPedId()), Config.Valet.startMin, Config.Valet.startMax)
        veh = spawnOwned(props, vector4(node.x, node.y, node.z, heading), true)
    end
    if not veh or not DoesEntityExist(veh) then
        TriggerServerEvent('gmc_property:valetFailed')
        GMC.notify('Kickstand Valet', 'The rider couldn\'t get it started. You weren\'t charged.', 'error')
        valetBusy = false
        return
    end
    local okRun, err = pcall(runValet, veh, name)
    if not okRun then print('[gmc_property] valet error: ' .. tostring(err)) end
    valetBusy = false
end)

exports('ValetFees', function() return Config.Valet.garageFee, Config.Valet.streetFee, Config.Impound.fee + Config.Valet.garageFee end)

exports('PhoneLocate', function(plate)
    local c = lib.callback.await('gmc_property:locate', false, plate)
    if c then SetNewWaypoint(c.x, c.y) GMC.notify('Rides', 'Marked on your map.', 'success')
    else GMC.notify('Rides', 'Can\'t find it right now. If it was wrecked it will show at the impound lot soon.', 'error') end
end)
