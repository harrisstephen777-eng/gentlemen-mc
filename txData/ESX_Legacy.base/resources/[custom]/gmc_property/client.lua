ESX = exports['es_extended']:getSharedObject()
local KEY = Config.ActionKey
local state = { houses = {}, clubhouse = false }
local houseBlips, clubBlip = {}, nil
local insideHouse = nil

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
        houseBlips[h.id] = GMC.blip(h.door, mine and 40 or 374, mine and 2 or 0, mine and ('Home: ' .. h.label) or ('For sale: %s ($%d)'):format(h.label, h.price))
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
        local b = GMC.blip(g.point, 357, 3, g.label)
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
            teleport(e.xyz, e.w)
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
    if not insideHouse and #(GetEntityCoords(PlayerPedId()) - Config.Interior.enter.xyz) < 40.0 then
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
end

CreateThread(function()
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        local inVeh = IsPedInAnyVehicle(ped, false)
        local prompt, action

        if insideHouse then
            if #(p - Config.Interior.enter.xyz) < Config.Interior.menuRadius then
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
        out[#out + 1] = { id = h.id, label = h.label, price = h.price, owned = owns(h.id), door = h.door }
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

exports('PhoneLocate', function(plate)
    local c = lib.callback.await('gmc_property:locate', false, plate)
    if c then SetNewWaypoint(c.x, c.y) GMC.notify('Rides', 'Marked on your map.', 'success')
    else GMC.notify('Rides', 'Can\'t find it right now. If it was wrecked it will show at the impound lot soon.', 'error') end
end)
