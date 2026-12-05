local C = Config
local COMPOUND = vector3(-455.0, -1705.0, 18.8)
local O = nil            -- my shipment (view from the server) or nil
local scene = nil        -- what's spawned for the drop
local blip, boatBlip = nil, nil

local function say(text, kind) GMC.notify('Cartel shipment', text, kind or 'inform', 10000) end

local _, RIVAL = AddRelationshipGroup('GMC_SUPPLY_RIVAL')
SetRelationshipBetweenGroups(5, RIVAL, `PLAYER`) SetRelationshipBetweenGroups(5, `PLAYER`, RIVAL)

local function loadFirst(list)
    for _, m in ipairs(list) do
        if IsModelInCdimage(m) and GMC.loadModel(m) then return m end
    end
end

local function removeBlips()
    if blip then RemoveBlip(blip) blip = nil end
    if boatBlip then RemoveBlip(boatBlip) boatBlip = nil end
end

local function clearScene(keepBoat)
    if scene then
        for _, e in ipairs(scene.ents or {}) do
            if DoesEntityExist(e) and not (keepBoat and e == scene.boat) then
                if IsEntityAPed(e) then SetPedAsNoLongerNeeded(e) else DeleteEntity(e) end
            end
        end
        if scene.boat and DoesEntityExist(scene.boat) then SetEntityAsNoLongerNeeded(scene.boat) end
        if scene.fx then StopParticleFxLooped(scene.fx, false) end
    end
    scene = nil
end

local function spotOf(o)
    local m = C.Methods[o.method]
    return m and m.spots[o.spot]
end

local function dropCoords(o)
    local s = spotOf(o)
    if not s then return nil end
    if o.method == 'water' then return s.drop end
    return vector3(s.x, s.y, s.z)
end

-- open water near a point (searches outward)
local function findWater(x, y, maxR)
    for r = 0, maxR, 15 do
        for a = 0, 330, 30 do
            local px, py = x + math.cos(math.rad(a)) * r, y + math.sin(math.rad(a)) * r
            local ok, h = GetWaterHeight(px, py, 40.0)
            if ok then return vector3(px, py, h) end
            if r == 0 then break end
        end
    end
end

local function setBlip(coords, label, sprite, colour)
    removeBlips()
    blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(blip, sprite or 478) SetBlipColour(blip, colour or 5) SetBlipScale(blip, 1.0)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName(label) EndTextCommandSetBlipName(blip)
end

local function refresh()
    local r = lib.callback.await('gmc_supply:info', false)
    O = r and r.order or nil
    return r
end

-- Only when the player asks for it (phone): GPS route to the current marker.
local function routeToBlip()
    if blip and DoesBlipExist(blip) then local c = GetBlipCoords(blip) SetNewWaypoint(c.x, c.y) end
end

local function track()
    if not O then removeBlips() clearScene() return end
    if O.status == 'ready' then
        local s = spotOf(O)
        if O.method == 'water' then
            setBlip(s.boat, 'Cartel shipment: the boat waiting for you', 410, 5)
        else
            setBlip(dropCoords(O), 'Cartel shipment: ' .. C.Methods[O.method].label, 478, 5)
        end
    elseif O.status == 'picked' then
        setBlip(COMPOUND, 'Bring the shipment to the compound', 84, 2)
    else
        removeBlips()
    end
end

RegisterNetEvent('gmc_supply:update', function(v)
    O = v or nil
    if not O then clearScene() end
    track()
end)

-- ------------------------------------------------------------------ the drops
local function crateAt(c)
    local m = loadFirst(C.Props.crate)
    if not m then return nil end
    local z = GMC.groundZ(c.x, c.y, c.z)
    local obj = CreateObject(m, c.x, c.y, z, false, false, false)
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    SetModelAsNoLongerNeeded(m)
    return obj
end

local function smoke(at)
    RequestNamedPtfxAsset('core')
    local t = GetGameTimer()
    while not HasNamedPtfxAssetLoaded('core') and GetGameTimer() - t < 3000 do Wait(0) end
    UseParticleFxAssetNextCall('core')
    return StartParticleFxLoopedAtCoord('exp_grd_flare', at.x, at.y, at.z + 0.2, 0.0, 0.0, 0.0, 1.5, false, false, false, false)
end

local function rivals(near)
    local out = {}
    for i = 1, math.random(3, 5) do
        local m = C.Props.rivals[math.random(#C.Props.rivals)]
        if GMC.loadModel(m) then
            local a = math.rad(math.random(0, 359))
            local x, y = near.x + math.cos(a) * 45.0, near.y + math.sin(a) * 45.0
            local ped = CreatePed(4, m, x, y, GMC.groundZ(x, y, near.z), 0.0, false, true)
            GiveWeaponToPed(ped, i % 2 == 0 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`, 200, false, true)
            SetPedRelationshipGroupHash(ped, RIVAL)
            SetPedCombatAttributes(ped, 46, true)
            SetPedAccuracy(ped, 25)
            TaskCombatPed(ped, PlayerPedId(), 0, 16)
            out[#out + 1] = ped
            SetModelAsNoLongerNeeded(m)
        end
    end
    return out
end

local function buildScene()
    local o = O
    local s = spotOf(o)
    scene = { ents = {}, stage = 'grab' }
    if o.method == 'dock' then
        scene.crate = crateAt(dropCoords(o))
        scene.ents[#scene.ents + 1] = scene.crate
        for i = 1, 3 do
            local m = C.Props.crew[i]
            if GMC.loadModel(m) then
                local a = math.rad(i * 120)
                local x, y = s.x + math.cos(a) * 3.0, s.y + math.sin(a) * 3.0
                local ped = CreatePed(4, m, x, y, GMC.groundZ(x, y, s.z), s.w, false, true)
                SetBlockingOfNonTemporaryEvents(ped, true)
                SetEntityInvincible(ped, true)
                TaskStartScenarioInPlace(ped, i == 1 and 'WORLD_HUMAN_SMOKING' or 'WORLD_HUMAN_GUARD_STAND', 0, true)
                scene.ents[#scene.ents + 1] = ped
            end
        end
    elseif o.method == 'plane' then
        scene.stage = 'incoming'
        local at = dropCoords(o)
        local pm = GMC.loadModel(C.Props.plane) and C.Props.plane
        if pm and GMC.loadModel(C.Props.pilot) then
            local sx, sy, sz = at.x - 900.0, at.y - 300.0, at.z + 170.0
            local hdg = (math.deg(math.atan(-(at.x - sx), at.y - sy)) + 360.0) % 360.0
            local plane = CreateVehicle(pm, sx, sy, sz, hdg, false, false)
            local pilot = CreatePedInsideVehicle(plane, 4, C.Props.pilot, -1, false, true)
            SetVehicleEngineOn(plane, true, true, false)
            ControlLandingGear(plane, 3)
            SetVehicleForwardSpeed(plane, 55.0)
            TaskPlaneMission(pilot, plane, 0, 0, at.x + 900.0, at.y + 300.0, sz, 4, 55.0, 0.0, hdg, 2000.0, 300.0)
            scene.ents[#scene.ents + 1] = plane
            scene.ents[#scene.ents + 1] = pilot
        end
        CreateThread(function()
            Wait(16000)
            if not scene then return end
            scene.crate = crateAt(at)
            scene.ents[#scene.ents + 1] = scene.crate
            if scene.crate then scene.fx = smoke(GetEntityCoords(scene.crate)) end
            scene.stage = 'grab'
            say('The crate is down. Follow the red smoke.', 'success')
        end)
    elseif o.method == 'water' then
        local boatAt = findWater(s.boat.x, s.boat.y, 250)
        local dropAt = findWater(s.drop.x, s.drop.y, 300) or s.drop
        if boatAt and GMC.loadModel(C.Props.boat) then
            scene.boat = CreateVehicle(C.Props.boat, boatAt.x, boatAt.y, boatAt.z + 0.5, 0.0, true, false)
            SetVehicleHasBeenOwnedByPlayer(scene.boat, true)
            SetEntityAsMissionEntity(scene.boat, true, true)
            scene.ents[#scene.ents + 1] = scene.boat
        end
        local m = loadFirst(C.Props.crate)
        if m then
            scene.crate = CreateObject(m, dropAt.x, dropAt.y, dropAt.z - 0.3, false, false, false)
            FreezeEntityPosition(scene.crate, true)
            scene.ents[#scene.ents + 1] = scene.crate
            scene.fx = smoke(vector3(dropAt.x, dropAt.y, dropAt.z + 0.5))
        end
        scene.dropAt = dropAt
        setBlip(dropAt, 'Cartel shipment: floating crate', 478, 5)
        if boatAt then
            boatBlip = AddBlipForCoord(boatAt.x, boatAt.y, boatAt.z)
            SetBlipSprite(boatBlip, 410) SetBlipColour(boatBlip, 3)
            BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Your boat') EndTextCommandSetBlipName(boatBlip)
        end
        say('Your boat is at the shore (blue on the map). The crate is floating out at sea - the red smoke.', 'inform')
    elseif o.method == 'container' then
        scene.stage = 'lock'
        local m = loadFirst(C.Props.container)
        if m then
            local z = GMC.groundZ(s.x, s.y, s.z)
            scene.container = CreateObject(m, s.x, s.y, z, false, false, false)
            SetEntityHeading(scene.container, s.w)
            PlaceObjectOnGroundProperly(scene.container)
            FreezeEntityPosition(scene.container, true)
            scene.ents[#scene.ents + 1] = scene.container
            local mn, mx = GetModelDimensions(m)
            scene.door = GetOffsetFromEntityInWorldCoords(scene.container, 0.0, mn.y - 0.8, 0.0)
            SetModelAsNoLongerNeeded(m)
        else
            scene.door = vector3(s.x, s.y, s.z)
        end
    end
end

local function hud(text)
    SetTextFont(4) SetTextScale(0.55, 0.55) SetTextColour(255, 210, 60, 255) SetTextOutline() SetTextCentre(true)
    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(text) EndTextCommandDisplayText(0.5, 0.06)
end

local function cutLock()
    local ped = PlayerPedId()
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_WELDING', 0, true)
    local start, need = GetGameTimer(), 8000
    while GetGameTimer() - start < need do
        Wait(0)
        hud(('Cutting the lock... %d%%'):format(math.floor((GetGameTimer() - start) / need * 100)))
        if IsEntityDead(ped) or #(GetEntityCoords(ped) - scene.door) > 3.0 then ClearPedTasks(ped) return false end
    end
    ClearPedTasks(ped)
    if math.random() < C.Cartel.containerAlarm then
        SetPlayerWantedLevel(PlayerId(), 2, false) SetPlayerWantedLevelNow(PlayerId(), false)
        say('An alarm! Port security called it in. Grab the crates and go.', 'error')
    end
    scene.crate = crateAt(scene.door)
    scene.ents[#scene.ents + 1] = scene.crate
    scene.stage = 'grab'
    return true
end

local function grab()
    local ok, msg = lib.callback.await('gmc_supply:pickup', false)
    if not ok then say(msg, 'error') return end
    local ped = PlayerPedId()
    if not IsPedInAnyVehicle(ped, false) and GMC.loadAnimDict('anim@heists@box_carry@') then
        TaskPlayAnim(ped, 'anim@heists@box_carry@', 'idle', 8.0, -8.0, 1500, 49, 0, false, false, false)
    end
    Wait(1200)
    local at = scene.crate and DoesEntityExist(scene.crate) and GetEntityCoords(scene.crate) or GetEntityCoords(ped)
    if scene.crate and DoesEntityExist(scene.crate) then DeleteEntity(scene.crate) end
    if scene.fx then StopParticleFxLooped(scene.fx, false) scene.fx = nil end
    O.status = 'picked'
    if O.ambush then
        local list = rivals(at)
        for _, p in ipairs(list) do scene.ents[#scene.ents + 1] = p end
        say('You got it - but somebody talked. Another crew is here for the shipment!', 'error')
    else
        say(('You have %d %s. Get it to the compound.'):format(O.qty, O.label), 'success')
    end
    track()
end

CreateThread(function()
    Wait(5000)
    refresh()
    track()
    local shown = nil
    while true do
        local sleep = 1000
        local prompt, action = nil, nil
        if O and O.status == 'ready' then
            local ped = PlayerPedId()
            local p = GetEntityCoords(ped)
            local s = spotOf(O)
            local near = O.method == 'water' and #(p - s.boat) < 300.0 or #(p - dropCoords(O)) < 250.0
            if near and not scene then buildScene() end
            if scene then
                sleep = 0
                if scene.stage == 'lock' and scene.door and #(p - scene.door) < 2.0 and not IsPedInAnyVehicle(ped, false) then
                    prompt, action = '[E] Cut the lock', cutLock
                elseif scene.stage == 'grab' and scene.crate and DoesEntityExist(scene.crate) then
                    local d = #(p - GetEntityCoords(scene.crate))
                    if (O.method == 'water' and d < 7.0) or (d < 2.5 and not IsPedInAnyVehicle(ped, false)) then
                        prompt, action = O.method == 'water' and '[E] Haul the crate aboard' or '[E] Take the crates', grab
                    end
                end
            end
        elseif O and O.status == 'picked' then
            sleep = 0
            local ped = PlayerPedId()
            if IsEntityDead(ped) then
                lib.callback.await('gmc_supply:lost', false, 'dead')
                say('You went down and the shipment is gone.', 'error')
                O = nil clearScene() track()
            else
                hud(('Bring %d %s to the compound'):format(O.qty, O.label))
                if #(GetEntityCoords(ped) - COMPOUND) < 30.0 then
                    local ok, msg = lib.callback.await('gmc_supply:deliver', false)
                    if ok then
                        PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
                        say(msg, 'success')
                        O = nil clearScene(true) track()
                        pcall(function() exports.gmc_turf:Refresh() end)
                    end
                end
            end
        end
        if prompt then
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if action and IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil action() end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ menus (from the quartermaster and the phone)
local function statusText(o)
    if not o then return nil end
    if o.status == 'waiting' then return ('%d %s coming - ready in about %d game hours'):format(o.qty, o.label, math.max(1, math.ceil(o.readyIn / 60))) end
    if o.status == 'ready' then return ('%s: %d %s waiting for you'):format(C.Methods[o.method].label, o.qty, o.label) end
    return ('You have %d %s - bring it to the compound'):format(o.qty, o.label)
end

exports('Menu', function()
    local info = refresh()
    if not info or not info.role then say('Only the club that runs the compound deals with the cartel.', 'error') return end
    if O then
        local pick = GMC.choose('Cartel shipment', {
            { label = statusText(O), value = 'route', description = O.status ~= 'waiting' and 'Set the route' or 'They\'ll call when it\'s ready.' },
            { label = 'Walk away from it', value = 'drop', description = 'The product and the money are gone.' },
        })
        if pick == 'route' then track() routeToBlip()
        elseif pick == 'drop' then lib.callback.await('gmc_supply:lost', false, 'cancel') O = nil clearScene() track() say('You walked away from the shipment.', 'warning') end
        return
    end
    if info.role == 'owner' then
        local opts = {}
        for _, id in ipairs({ 'weed', 'meth', 'coke', 'pistol', 'smg' }) do
            opts[#opts + 1] = { label = ('%s - $%d each from the cartel  (shelf: %d)'):format((id:gsub('^%l', string.upper)), info.prices[id], info.shelf[id] or 0), value = id }
        end
        local item = GMC.choose(('Order from %s'):format(C.Cartel.name), opts)
        if not item then return end
        local sizes = {}
        for _, n in ipairs(C.Cartel.sizes) do
            local q = (item == 'pistol' or item == 'smg') and math.max(2, math.floor(n / 5)) or n
            sizes[#sizes + 1] = { label = ('%d  ($%d)'):format(q, q * info.prices[item]), value = q }
        end
        local qty = GMC.choose('How much?', sizes)
        if not qty then return end
        local ok, msg = lib.callback.await('gmc_supply:order', false, item, qty)
        say(msg, ok and 'success' or 'error')
    else
        local yes = GMC.choose('Supply run for the club', {
            { label = 'Take the run', value = true, description = 'The cartel picks the drop: docks, air drop, water or a container. You get a cut and rep.' },
            { label = 'Not now', value = false },
        })
        if not yes then return end
        local ok, msg = lib.callback.await('gmc_supply:job', false)
        say(msg, ok and 'success' or 'error')
    end
    refresh()
end)

exports('PhoneRow', function()
    if not O then return nil end
    return { label = 'Cartel shipment', info = statusText(O) }
end)
exports('PhoneSelect', function()
    refresh()
    if not O then return end
    if O.status == 'waiting' then say(statusText(O)) else track() routeToBlip() say('Route set.', 'success') end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    removeBlips()
    if scene then for _, e in ipairs(scene.ents or {}) do if DoesEntityExist(e) then DeleteEntity(e) end end end
end)
