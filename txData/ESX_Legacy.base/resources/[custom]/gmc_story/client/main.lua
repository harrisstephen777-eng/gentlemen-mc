local ESX = exports['es_extended']:getSharedObject()
local A, M = Config.Arc1, Config.TestRide
local CLUBS = A.clubs
local DEACON_INDEX, DEACON = nil, CLUBS[#CLUBS] -- your club's leader (set from the state)

local state = nil          -- from server: { bikeRegistered, hasVest, ownClub, visited, joined, testRideDone, active }
local leaders = {}         -- club index -> { ped, bike }
local objectiveBlip = nil
local mission = nil        -- test ride: { phase, deadline, bike, pickupBlip, bikeBlip }
local textShown = nil
local updateClubBlips      -- defined further down (forward declaration)

-- Helpers -------------------------------------------------------------------

-- Re-request until loaded: GTA can drop a single request when the slow
-- drive is busy (this is what caused the black screen at character select).
local function loadModel(model, timeoutMs)
    local t0 = GetGameTimer()
    RequestModel(model)
    while not HasModelLoaded(model) do
        Wait(200)
        RequestModel(model)
        if GetGameTimer() - t0 > (timeoutMs or 30000) then
            print(('[gmc_story] model %s failed to load'):format(model))
            return false
        end
    end
    return true
end

local function groundZ(x, y, z)
    RequestCollisionAtCoord(x, y, z)
    for _ = 1, 20 do
        -- search down from just above head height first: starting high (z + 5)
        -- lands people on porch roofs and awnings above the spot
        local found, gz = GetGroundZFor_3dCoord(x, y, z + 1.0, false)
        if found and gz > z - 3.0 then return gz end
        found, gz = GetGroundZFor_3dCoord(x, y, z + 5.0, false)
        if found then return gz end
        Wait(50)
    end
    return z
end

local function say(who, text, kind)
    lib.notify({ title = who, description = text, type = kind or 'inform', duration = 9000 })
end

local function setText(text)
    if text == textShown then return end
    textShown = text
    if text then lib.showTextUI(text, { position = 'left-center' }) else lib.hideTextUI() end
end

local function removeBlip(b) if b and DoesBlipExist(b) then RemoveBlip(b) end end

local function nameBlip(blip, label)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label)
    EndTextCommandSetBlipName(blip)
end

local function now() return GlobalState.gmcTime end

local function partyLabel(c)
    return ('%s night, 20:00-04:00'):format(GmcTime.Days[c.night])
end

-- What's on: the party running right now (until 04:00), otherwise the one starting at 20:00 today.
local function partyText(t)
    local runningPd = GmcTime.PartyDay(t)
    if runningPd then
        local h = GmcTime.HolidayOn(runningPd)
        if h then return ('%s party is on right now at every clubhouse - until 04:00.'):format(h) end
        for _, c in ipairs(Config.Arc1.clubs) do
            if IsPartyNight(c, t) then
                local s = ('%s party is on right now - until 04:00.'):format(c.club)
                if t.hour < GmcTime.PartyEnd then
                    for _, c2 in ipairs(Config.Arc1.clubs) do
                        if c2.night == t.day then s = s .. (' Tonight at 20:00: %s.'):format(c2.club) end
                    end
                end
                return s
            end
        end
    end
    local today = t.abs and GmcTime.HolidayOn(t.abs)
    if today then return ('%s! Every club parties tonight, 20:00-04:00.'):format(today) end
    for _, c in ipairs(Config.Arc1.clubs) do
        if c.night == t.day then return ('%s party tonight, 20:00-04:00.'):format(c.club) end
    end
    return 'No club party tonight.'
end

RegisterCommand('time', function()
    local t = now()
    if not t then return end
    local tonight = partyText(t)
    lib.notify({
        title = GmcTime.Format(t),
        description = ('%s\nShops %s.'):format(tonight, ShopsOpen(t) and 'open until 20:00' or 'closed (open 06:00)'),
        type = 'inform', duration = 9000,
    })
end, false)

-- For the phone's calendar: tonight's party and the week's party nights.
exports('Tonight', function()
    local t = now()
    local out = { party = 'No club party tonight.', shops = '', week = {}, history = {} }
    if not t then return out end
    out.party = partyText(t)
    for _, c in ipairs(Config.Arc1.clubs) do
        out.week[#out.week + 1] = { night = c.night, label = ('%s: %s'):format(GmcTime.Days[c.night], c.club) }
    end
    table.sort(out.week, function(a, b) return ((a.night - t.day) % 7) < ((b.night - t.day) % 7) end)
    out.shops = ShopsOpen(t) and 'Shops open until 20:00' or 'Shops closed - open at 06:00'
    if t.abs then
        out.date = GmcTime.FormatDate(t.abs)
        local name, inDays, day = GmcTime.NextHoliday(t.abs)
        if name then
            out.nextHoliday = inDays == 0 and ('%s - today!'):format(name)
                or ('%s (%s) - in %d day%s'):format(name, GmcTime.FormatDate(day), inDays, inDays == 1 and '' or 's')
        end
        out.history = lib.callback.await('gmc_story:partyHistory', false, 14) or {}
    end
    return out
end)

local function syncLeader()
    DEACON_INDEX = nil
    for i, c in ipairs(CLUBS) do
        if type(state) == 'table' and c.id == state.clubId then DEACON_INDEX, DEACON = i, c end
    end
end

local function refreshState()
    state = lib.callback.await('gmc_story:getState', false)
    syncLeader()
    return state
end

-- Mission 0 map markers: Earl's lot (with route), City Hall, Paint & Spray
local Z = Config.Arc0
local m0Blips = {}

local function clearM0Blips()
    for _, b in ipairs(m0Blips) do removeBlip(b) end
    m0Blips = {}
end

local function showM0Blips(route)
    clearM0Blips()
    local d = Z.dealer.coords
    local b = AddBlipForCoord(d.x, d.y, d.z)
    SetBlipSprite(b, 226) SetBlipColour(b, 5)
    nameBlip(b, 'Getting a Ride: Earl\'s Used Bikes')
    m0Blips[#m0Blips + 1] = b
    for _, r in pairs(Z.registration) do
        local rb = AddBlipForCoord(r.coords.x, r.coords.y, r.coords.z)
        SetBlipSprite(rb, r.blip.sprite) SetBlipColour(rb, r.blip.colour)
        nameBlip(rb, ('Register bike: %s ($%d)'):format(r.label, r.fee))
        m0Blips[#m0Blips + 1] = rb
    end
end

-- Objective marker: Patch Maker (no vest yet) or Deacon (mission 2).
-- The five clubhouses are always on the map (updateClubBlips).
local function patchMakerCoords()
    if GetResourceState('gmc_myclub') ~= 'started' then return nil end
    local ok, c = pcall(function() return exports.gmc_myclub:PatchMakerCoords() end)
    return ok and c or nil
end

local function updateObjective()
    removeBlip(objectiveBlip)
    objectiveBlip = nil
    clearM0Blips()
    if updateClubBlips then updateClubBlips() end
    if not state or mission then return end

    -- Order: Patch Maker first (take a cab), then a registered bike, then the clubs.
    local target, label
    local needPatchMaker = not state.hasVest and not state.ownClub
    if not state.hasBike then
        showM0Blips(not needPatchMaker) -- bike shops on the map; route only once the Patch Maker is done
    end
    if needPatchMaker then
        target, label = patchMakerCoords(), 'Start here: the Patch Maker (call a cab: D-pad Up > Phone)'
    elseif state.ownClub or not state.hasBike then
        return
    elseif state.joined and not state.testRideDone then
        target, label = DEACON.coords, ('The Test Ride: talk to %s at the %s clubhouse'):format(DEACON.leader, DEACON.club)
    end
    if not target then return end
    objectiveBlip = AddBlipForCoord(target.x, target.y, target.z)
    SetBlipSprite(objectiveBlip, 226)
    SetBlipColour(objectiveBlip, 5)
    SetBlipScale(objectiveBlip, 1.0)
    nameBlip(objectiveBlip, label)
end

-- Story start ---------------------------------------------------------------

local function showArc1Intro()
    lib.alertDialog({
        header = 'Mission 1 - Looking for a Home',
        content = A.intro .. '\n\nThe Patch Maker is marked on your map (open 06:00 - 20:00).',
        centered = true,
    })
end

local function showClubsIntro()
    lib.alertDialog({ header = 'The Clubs of Los Santos', content = A.clubsIntro, centered = true })
end

-- gmc_myclub tells us when the Patch Maker gave you a vest or set up your own club
RegisterNetEvent('gmc_story:refresh'); AddEventHandler('gmc_story:refresh', function(what)
    if not refreshState() then return end
    updateObjective()
    if what == 'vest' then
        showClubsIntro()
        if not state.hasBike then
            lib.alertDialog({ header = 'Mission 0 - Getting a Ride', content = 'The clubs will not talk to you without a bike under you.\n\n' .. Z.intro, centered = true })
        end
    end
end)

local function beginStory(quiet)
    Wait(4000) -- let the spawn fade finish
    if not refreshState() then return end
    if quiet then updateObjective() return end -- script reloaded mid-game: no intro popups
    if not state.hasVest and not state.ownClub then
        showArc1Intro()
    elseif not state.hasBike then
        lib.alertDialog({ header = 'Mission 0 - Getting a Ride', content = Z.intro, centered = true })
    end
    updateObjective()
end

-- Mission 0: Earl, buying, registering, /bike ------------------------------

local earlPed, earlShow = nil, {}
local saleBikes = {} -- every bike on the lot: { veh, model, label, price, note, key }
local soldFromLot = {} -- lot spots you bought from (stay empty until the script restarts)
local saleCars = {}  -- [index in Z.dealer.cars] = the car on the lot
local myBike = nil -- the registered bike entity, once spawned with /bike

-- a point beside Earl's spot: ox = to his right, oy = in front of him
local function besideEarl(ox, oy)
    local c = Z.dealer.coords
    local h = math.rad(c.w)
    return c.x + ox * math.cos(h) - oy * math.sin(h), c.y + ox * math.sin(h) + oy * math.cos(h)
end

-- The bikes for sale stay parked on the lot day and night (locked, not drivable).
local function spawnShowBikes()
    local d = Z.dealer
    local z = groundZ(d.coords.x, d.coords.y, d.coords.z)
    local catalog = (d.lot and d.lot.bikeCatalog) or {}
    local function forSaleBike(v, model, key)
        local c = catalog[model]
        if not v or not c then return end
        saleBikes[#saleBikes + 1] = { veh = v, model = model, label = c.label, price = c.price, note = c.note, key = key }
        SetVehicleNumberPlateText(v, ('$%d'):format(c.price))
    end
    for i, b in ipairs(d.bikes) do
        if not soldFromLot['front' .. i] and loadModel(b.model, 15000) then
            -- side by side (wheels pointing the same way), 1.8 m apart, west of Earl
            local x, y = besideEarl(2.0 + i * 1.8, 1.0)
            local v = CreateVehicle(b.model, x, y, z + 0.5, d.coords.w, false, false)
            SetVehicleOnGroundProperly(v)
            SetVehicleDoorsLocked(v, 2)
            FreezeEntityPosition(v, true)
            SetEntityInvincible(v, true)
            SetModelAsNoLongerNeeded(b.model)
            earlShow[#earlShow + 1] = v
            saleBikes[#saleBikes + 1] = { veh = v, model = b.model, label = b.label, price = b.price, note = b.note, key = 'front' .. i }
            SetVehicleNumberPlateText(v, ('$%d'):format(b.price))
        end
    end
    -- the rest of the lot: rows of used cars + a few more bikes (all locked, decoration)
    local L = d.lot
    if L then
        local function park(model, x, y, heading)
            if not loadModel(model, 15000) then return end
            local v = CreateVehicle(model, x, y, z + 0.6, heading, false, false)
            SetVehicleOnGroundProperly(v)
            local c = L.colors[math.random(#L.colors)]
            SetVehicleColours(v, c, c)
            SetVehicleDirtLevel(v, math.random() * 4.0)
            SetVehicleNumberPlateText(v, 'FOR SALE')
            SetVehicleDoorsLocked(v, 2)
            SetVehicleUndriveable(v, true)
            FreezeEntityPosition(v, true)
            SetEntityInvincible(v, true)
            SetModelAsNoLongerNeeded(model)
            earlShow[#earlShow + 1] = v
            return v
        end
        for _, row in ipairs(L.rows) do
            local models = row.bikes and L.bikeModels or L.carModels
            for n, x in ipairs(row.xs or {}) do
                local forSale = row.forSale and d.cars and d.cars[n]
                local v = park(forSale and forSale.model or models[math.random(#models)], x, row.y, row.heading)
                if forSale and v then
                    saleCars[n] = v
                    SetVehicleNumberPlateText(v, ('$%d'):format(forSale.price))
                end
            end
            for n, sp in ipairs(row.spots or {}) do
                local key = ('row%.0f_%d'):format(sp[2], n)
                if not soldFromLot[key] then
                    local m = models[math.random(#models)]
                    local v = park(m, sp[1], sp[2], row.heading)
                    if row.bikes then forSaleBike(v, m, key) end
                end
            end
        end
        for n, b in ipairs(L.extraBikes) do -- side by side like the others
            if not soldFromLot['extra' .. n] then forSaleBike(park(b.model, b.x, b.y, d.coords.w), b.model, 'extra' .. n) end
        end
    end
    print(('[gmc_story] Earl\'s lot: %d vehicles on display'):format(#earlShow))
    -- sanity check: a fence between the middle of the lot and a vehicle = it's outside
    local c = d.coords
    for _, v in ipairs(earlShow) do
        local p = GetEntityCoords(v)
        local h = StartShapeTestRay(c.x, c.y, z + 0.6, p.x, p.y, z + 0.6, 1 + 16, 0, 0)
        local ret, hit, at = GetShapeTestResult(h)
        while ret == 1 do Wait(0) ret, hit, at = GetShapeTestResult(h) end
        if hit == true or hit == 1 then
            print(('[gmc_story] WARNING lot vehicle outside the fence at %.1f, %.1f (fence at %.1f, %.1f)'):format(p.x, p.y, at.x, at.y))
        end
    end
end

-- Earl's rounds: walk up to a vehicle, check it (clipboard, tires, wipe it down),
-- move on. When you walk up to him he stops and turns to you.
local earlBusy = false -- true while you're talking to him
CreateThread(function()
    local state, untilT, target = nil, 0, nil
    local checks = (Z.dealer.lot and Z.dealer.lot.checks) or { 'WORLD_HUMAN_CLIPBOARD' }
    local home = Z.dealer.coords
    while true do
        Wait(500)
        local ped = earlPed
        if not (ped and DoesEntityExist(ped)) then
            state = nil
        else
            local now = GetGameTimer()
            local me = PlayerPedId()
            local myDist = #(GetEntityCoords(me) - GetEntityCoords(ped))
            if earlBusy or myDist < 4.0 then
                if state ~= 'customer' then
                    state = 'customer'
                    ClearPedTasks(ped)
                    TaskTurnPedToFaceEntity(ped, me, -1)
                    PlayAmbientSpeech1(ped, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE_NORMAL')
                end
            elseif state == 'customer' then
                if myDist > 6.0 then state, untilT = nil, 0 end
            elseif state == 'walking' then
                if now > untilT or #(GetEntityCoords(ped) - target.pos) < 1.0 then
                    state, untilT = 'checking', now + math.random(10000, 18000)
                    ClearPedTasks(ped)
                    if DoesEntityExist(target.veh) then TaskTurnPedToFaceEntity(ped, target.veh, 1200) end
                    Wait(1300)
                    TaskStartScenarioInPlace(ped, checks[math.random(#checks)], 0, true)
                end
            elseif now > untilT then
                -- next vehicle on the lot (stand on the aisle side of it)
                local veh = earlShow[math.random(#earlShow)]
                if veh and DoesEntityExist(veh) then
                    local vp = GetEntityCoords(veh)
                    local side = (home.y > vp.y) and 1 or -1
                    local pos = vector3(vp.x + (math.random() - 0.5), vp.y + side * 2.6, vp.z)
                    if math.abs(vp.y - home.y) < 3.0 then pos = vector3(vp.x, vp.y + 1.6, vp.z) end -- bikes in the aisle
                    target = { veh = veh, pos = pos }
                    state, untilT = 'walking', now + 15000
                    ClearPedTasks(ped)
                    TaskGoStraightToCoord(ped, pos.x, pos.y, pos.z, 1.0, 15000, 0.0, 0.5)
                end
            end
        end
    end
end)

-- Earl himself is only there in opening hours.
local function spawnEarl()
    local d = Z.dealer
    if not loadModel(d.model) then return end
    local z = groundZ(d.coords.x, d.coords.y, d.coords.z)
    earlPed = CreatePed(4, d.model, d.coords.x, d.coords.y, z, d.coords.w, false, true)
    SetEntityInvincible(earlPed, true)
    SetBlockingOfNonTemporaryEvents(earlPed, true)
    SetPedCanRagdoll(earlPed, false)
    TaskStartScenarioInPlace(earlPed, d.scenario, 0, true)
    SetModelAsNoLongerNeeded(d.model)
    print('[gmc_story] Earl is at his lot')
end

local function despawnEarl()
    if earlPed and DoesEntityExist(earlPed) then DeleteEntity(earlPed) end
    earlPed = nil
end

local function removeShowBikes()
    for _, v in ipairs(earlShow) do if DoesEntityExist(v) then DeleteEntity(v) end end
    earlShow, saleBikes, saleCars = {}, {}, {}
end

CreateThread(function()
    local toldClosed = false
    while true do
        Wait(1000)
        local dist = #(GetEntityCoords(PlayerPedId()) - Z.dealer.coords.xyz)
        local t = now()
        local open = ShopsOpen(t)
        if dist < 120.0 and #earlShow == 0 then spawnShowBikes()
        elseif dist > 150.0 and #earlShow > 0 then removeShowBikes() end
        if open and dist < 120.0 and not (earlPed and DoesEntityExist(earlPed)) then
            spawnEarl()
        elseif (dist > 150.0 or not open) and earlPed then
            despawnEarl() -- Earl goes home at night
        end
        -- tell you when you show up after hours
        if not open and dist < 30.0 and not toldClosed then
            toldClosed = true
            say(Z.dealer.title, ('Closed for the night - the gate is locked. Earl opens at %02d:00 (it\'s %02d:%02d). Type /time to check the clock.')
                :format(Config.ShopHours.open, t and t.hour or 0, t and t.minute or 0), 'error')
        elseif dist > 60.0 then
            toldClosed = false
        end
    end
end)

-- Buy from Earl (bike = an entry in saleBikes, car = index in Z.dealer.cars).
-- You drive off on a temporary tag: City Hall within 24 game hours.
local function deliver(model, spot, plate, c1, c2)
    if not loadModel(model) then return nil end
    local z = groundZ(spot.x, spot.y, spot.z)
    local v = CreateVehicle(model, spot.x, spot.y, z + 0.5, spot.w, true, false)
    SetVehicleOnGroundProperly(v)
    SetVehicleNumberPlateText(v, plate)
    if c1 then SetVehicleColours(v, c1, c2) end
    SetEntityAsMissionEntity(v, true, true)
    SetVehicleHasBeenOwnedByPlayer(v, true)
    SetModelAsNoLongerNeeded(model)
    TriggerServerEvent('gmc_story:boughtSpawned', plate, NetworkGetNetworkIdFromEntity(v), c1, c2)
    return v
end

local TAG_NOTE = 'Comes with a temporary tag - get it registered at City Hall within 24 hours, or the cops can tow it. You\'ll need a driver\'s license for that.'

local function buyBike(entry)
    local ok = lib.alertDialog({
        header = ('Buy the %s?'):format(entry.label),
        content = ('**$%d** from your bank.\n\nEarl: "%s %s"'):format(entry.price, entry.note or '', TAG_NOTE),
        centered = true, cancel = true,
        labels = { confirm = 'Buy it', cancel = 'Never mind' },
    })
    if ok ~= 'confirm' then return end
    local paid, plate = lib.callback.await('gmc_story:buyBike', false, entry.model)
    if not paid then say('Earl', plate or 'No deal.', 'error') return end
    local c1, c2
    if entry.veh and DoesEntityExist(entry.veh) then
        c1, c2 = GetVehicleColours(entry.veh)
        DeleteEntity(entry.veh) -- off the lot, onto the street
    end
    for i, e in ipairs(saleBikes) do if e == entry then table.remove(saleBikes, i) break end end
    soldFromLot[entry.key] = true
    if not deliver(entry.model, Z.dealer.soldBikeSpot, plate, c1, c2) then say('Earl', 'Bike won\'t start. Come back later.', 'error') return end
    say('Earl', ('She\'s parked right there. Plate %s on a temporary tag - City Hall within 24 hours.'):format(plate), 'success')
    local hadBike = state and state.hasBike
    refreshState()
    if not hadBike and state and state.hasBike then
        PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
        say('Mission passed', 'Getting a Ride. Still to do: register it at City Hall and get your motorcycle license there.', 'success')
        updateObjective()
    end
end

local function buyCar(index)
    local c = Z.dealer.cars[index]
    local ok = lib.alertDialog({
        header = ('Buy the %s?'):format(c.label),
        content = ('**$%d** from your bank.\n\nEarl: "%s %s"'):format(c.price, c.note, TAG_NOTE),
        centered = true, cancel = true,
        labels = { confirm = 'Buy it', cancel = 'Never mind' },
    })
    if ok ~= 'confirm' then return end
    local paid, plate = lib.callback.await('gmc_story:buyCar', false, index)
    if not paid then say('Earl', plate or 'No deal.', 'error') return end
    if not deliver(c.model, Z.dealer.soldCarSpot, plate) then say('Earl', 'Car won\'t start. Come back later.', 'error') return end
    say('Earl', ('Keys are in it - parked right there. Plate %s on a temporary tag - City Hall within 24 hours.'):format(plate), 'success')
end

-- While a bike is highlighted in Earl's menu: outline it, bounce an arrow over it
-- and show its name and price above it, so you can see which one you're picking.
local outlined = nil
local function setOutline(v)
    if outlined == v then return end
    if outlined and DoesEntityExist(outlined) then SetEntityDrawOutline(outlined, false) end
    outlined = v
    if v then
        SetEntityDrawOutlineColor(255, 200, 40, 255)
        SetEntityDrawOutlineShader(1)
        SetEntityDrawOutline(v, true)
    end
end

local function text3d(x, y, z, text)
    SetDrawOrigin(x, y, z, 0)
    SetTextFont(4)
    SetTextScale(0.42, 0.42)
    SetTextColour(255, 210, 60, 255)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

local function highlightVehicle(v, b)
    if not (v and DoesEntityExist(v)) then return end
    setOutline(v)
    local p = GetEntityCoords(v)
    local bob = math.sin(GetGameTimer() / 250.0) * 0.12
    DrawMarker(2, p.x, p.y, p.z + 1.45 + bob, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.35, 0.35, 0.35, 255, 200, 40, 220, false, true, 2, false, nil, nil, false)
    text3d(p.x, p.y, p.z + 1.95, ('%s  $%d'):format(b.label, b.price))
end
local function highlightBike(i) local e = saleBikes[i] if e then highlightVehicle(e.veh, e) end end
local function highlightCar(i) highlightVehicle(saleCars[i], Z.dealer.cars[i]) end

-- outline off as soon as the menu closes
CreateThread(function()
    while true do
        Wait(200)
        if outlined and not GMC.isMenuOpen() then setOutline(nil) end
    end
end)

-- Earl asks first: a motorcycle or a car? Then that list comes up. Moving through
-- the list marks the matching vehicle on the lot. Every bike on the lot is for sale.
local function talkToEarl()
    local bikes = {}
    -- cheapest first, so you can see what you can afford
    local list = {}
    for _, e in ipairs(saleBikes) do if e.veh and DoesEntityExist(e.veh) then list[#list + 1] = e end end
    table.sort(list, function(a, b) return a.price < b.price end)
    for i, e in ipairs(list) do
        bikes[#bikes + 1] = {
            title = ('%s - $%d'):format(e.label, e.price),
            description = (e.note or '') .. ' Temporary tag: register it at City Hall within 24 hours.',
            icon = 'motorcycle',
            onSelect = function() buyBike(e) end,
            onHover = function() highlightVehicle(e.veh, e) end,
        }
    end
    if #bikes == 0 then bikes[1] = { title = 'Sold out - come back later', disabled = true } end
    local cars = {}
    for i, c in ipairs(Z.dealer.cars or {}) do
        cars[#cars + 1] = {
            title = ('%s - $%d'):format(c.label, c.price),
            description = c.note .. ' Temporary tag: register it at City Hall within 24 hours.',
            icon = 'car',
            onSelect = function() buyCar(i) end,
            onHover = function() highlightCar(i) end,
        }
    end
    lib.registerContext({ id = 'gmc_earl_bikes', title = 'Earl - Motorcycles', menu = 'gmc_earl', options = bikes })
    lib.registerContext({ id = 'gmc_earl_cars', title = 'Earl - Cars', menu = 'gmc_earl', options = cars })
    lib.registerContext({ id = 'gmc_earl', title = Z.dealer.title, options = {
        { title = ('A motorcycle  (%d on the lot)'):format(#list), icon = 'motorcycle', arrow = true,
          description = 'Any bike on the lot. Every club wants to see you on one.', menu = 'gmc_earl_bikes' },
        { title = 'A car', icon = 'car', arrow = true, description = 'Four cars on the front row.', menu = 'gmc_earl_cars' },
    } })
    PlayAmbientSpeech1(earlPed, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE_NORMAL')
    lib.showContext('gmc_earl')
end

local function registerBike(where)
    local ok, result = lib.callback.await('gmc_story:registerBike', false, where)
    if not ok then say(Z.registration[where].label, result or 'Not now.', 'error') return end
    local veh = GetVehiclePedIsIn(PlayerPedId(), false)
    if veh ~= 0 then
        SetVehicleNumberPlateText(veh, result.plate)
        SetVehicleColours(veh, result.color1, result.color2)
        SetEntityAsMissionEntity(veh, true, true)
        SetVehicleHasBeenOwnedByPlayer(veh, true)
        myBike = veh
    end
    PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
    lib.alertDialog({
        header = 'Mission passed: Getting a Ride',
        content = (where == 'spray'
            and 'Fresh paint, new plates, no questions asked. Nobody will recognize her now.'
            or 'The clerk stamps your papers. She\'s legally yours.')
            .. ('\n\nPlate: **%s**  -  if you ever lose your bike, type **/bike** to bring it to you.'):format(result.plate),
        centered = true,
    })
    refreshState()
    if state and state.hasVest and not state.ownClub then showClubsIntro()
    elseif state and not state.ownClub then showArc1Intro() end
    updateObjective()
end

RegisterCommand('bike', function()
    if myBike and DoesEntityExist(myBike) and not IsEntityDead(myBike) then
        local p = GetEntityCoords(myBike)
        SetNewWaypoint(p.x, p.y)
        say('Your bike', 'Marked on your map.')
        return
    end
    -- Bikes live in garages now: park with [G] at any garage, take it out there.
    say('Your bike', 'Your bike is in a garage or at the impound lot. Garages and the impound are on your map - walk up and press [G].')
end, false)

-- Prompts: talk to Earl (on foot), register (riding a bike at City Hall / spray)
CreateThread(function()
    while true do
        local sleep = 500
        local prompt, action = nil, nil
        -- Earl sells cars to anyone, any time he's open (bikes until you have one)
        if state and not mission and GetVehiclePedIsIn(PlayerPedId(), false) == 0
            and earlPed and DoesEntityExist(earlPed) and #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(earlPed)) < 2.5
            and not GMC.isMenuOpen() then
            prompt, action = '[E] Talk to Earl (bikes & cars)', talkToEarl
        end
        if not prompt and state and not state.bikeRegistered and not mission then
            local ped = PlayerPedId()
            local pos = GetEntityCoords(ped)
            local veh = GetVehiclePedIsIn(ped, false)
            if veh ~= 0 and GetVehicleClass(veh) == 8 and GetPedInVehicleSeat(veh, -1) == ped then
                for where, r in pairs(Z.registration) do
                    if #(pos - r.coords) <= r.radius then
                        if not ShopsOpen(now()) then
                            prompt = ('%s - Closed (opens 06:00)'):format(r.label)
                            action = function() say(r.label, 'Closed for the night. Come back after 06:00.', 'error') end
                        else
                            prompt = where == 'spray'
                                and ('[E] Respray + new plates ($%d)'):format(r.fee)
                                or ('[E] Register bike ($%d, needs bill of sale)'):format(r.fee)
                            action = function() registerBike(where) end
                        end
                        break
                    end
                end
            end
        end
        if prompt then
            sleep = 0
            setText(prompt)
            if IsControlJustReleased(0, 51) then
                setText(nil)
                action()
            end
        elseif textShown and (textShown:find('Earl') or textShown:find('Respray') or textShown:find('Register bike') or textShown:find('Closed')) then
            setText(nil)
        end
        Wait(sleep)
    end
end)

-- City Hall registered a bike you bought from Earl
RegisterNetEvent('gmc_story:bikeRegistered', function()
    local wasDone = state and state.bikeRegistered
    local hadBike = state and state.hasBike
    refreshState()
    if wasDone then return end
    if hadBike then -- Mission 0 was already passed when the bike was bought
        say('City Hall', 'Registered. She\'s legally yours - /bike brings her to you.', 'success')
        updateObjective()
        return
    end
    PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
    lib.alertDialog({
        header = 'Mission passed: Getting a Ride',
        content = 'The clerk stamps your papers. She\'s legally yours.\n\nIf you ever lose your bike, type **/bike** to bring it to you.',
        centered = true,
    })
    if state and state.hasVest and not state.ownClub then showClubsIntro()
    elseif state and not state.ownClub then showArc1Intro() end
    updateObjective()
end)

RegisterNetEvent('esx:playerLoaded', function()
    CreateThread(beginStory)
end)

AddEventHandler('onClientResourceStart', function(res)
    if res == GetCurrentResourceName() and ESX.IsPlayerLoaded() then
        CreateThread(function() beginStory(true) end)
    end
end)

-- Club leaders (spawned only when you're nearby) ----------------------------

-- Club members are freemode characters in a leather cut (same vest as the
-- Patch Maker's, checked in game: male torso 160 over a black tee, bare arms).
-- Each club wears its own vest shade. Ambient peds can't wear cuts, so the
-- women at parties stay regular party guests.
local BIKER = `mp_m_freemode_01`

local function dressBiker(ped, clubIndex, slot)
    -- client/life.lua gives every member his own face, clothes and tattoos (the same ones every time)
    if StoryLife and StoryLife.dress then return StoryLife.dress(ped, clubIndex, slot) end
    SetPedHeadBlendData(ped, math.random(0, 20), math.random(0, 20), 0, math.random(0, 11), math.random(0, 11), 0, 0.5, 0.5, 0.0, false)
    SetPedComponentVariation(ped, 2, math.random(1, 18), 0, 2)                   -- hair
    SetPedHairColor(ped, math.random(0, 20), 0)
    SetPedHeadOverlay(ped, 1, math.random(0, 18), 1.0)                          -- beard
    SetPedHeadOverlayColor(ped, 1, 1, math.random(0, 20), 0)
    SetPedComponentVariation(ped, 3, 15, 0, 2)                                  -- bare arms
    SetPedComponentVariation(ped, 8, 0, 2, 2)                                   -- black tee
    local nt = GetNumberOfPedTextureVariations(ped, 11, 160)
    SetPedComponentVariation(ped, 11, 160, nt > 0 and ((clubIndex - 1) % nt) or 0, 2) -- the cut, club shade
    SetPedComponentVariation(ped, 4, 4, math.random(0, 2), 2)                   -- jeans
    SetPedComponentVariation(ped, 6, 24, 0, 2)                                  -- boots
    SetPedComponentVariation(ped, 7, 0, 0, 2)
    if math.random() < 0.5 then SetPedPropIndex(ped, 1, math.random(0, 5), 0, true) else ClearPedProp(ped, 1) end -- shades
end

-- every member in a scene gets the next roster slot (slot 0 = the leader), so the
-- same guys - same faces, names and personalities - are at the clubhouse every time
local nextSlot = 1
local function spawnBiker(clubIndex, x, y, z, heading, scenario, slot, role)
    if not loadModel(BIKER, 30000) then return nil end
    local ped = CreatePed(4, BIKER, x, y, z, heading, false, true)
    if not DoesEntityExist(ped) then return nil end
    if not slot then slot = nextSlot nextSlot = nextSlot + 1 end
    dressBiker(ped, clubIndex, slot)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    if scenario then TaskStartScenarioInPlace(ped, scenario, 0, true) end
    if StoryLife then StoryLife.register(ped, clubIndex, slot, role or 'member') end
    -- put hands on one of them and the whole club comes at you (2026-12-05)
    local club = CLUBS[clubIndex]
    if club then
        GMC.fighter(ped, 'club:' .. club.id, { weapon = `WEAPON_PISTOL`,
            onProvoke = function(_, why) TriggerServerEvent('gmc_story:assault', club.id, false) end,
            onKilled = function() TriggerServerEvent('gmc_story:assault', club.id, true, role == 'leader') end })
    end
    return ped
end

local function isFemale(model)
    return model == `a_f_m_salton_01` or model == `a_f_y_hippie_01` or model == `a_f_y_rurmeth_01` or model == `mp_f_freemode_01`
        or model == `g_f_y_lost_01`
end

-- how far you can go from (x, y, z) towards (x2, y2) before hitting something
local function freeDistance(x, y, z, x2, y2)
    local h = StartShapeTestRay(x, y, z, x2, y2, z, 1 + 16, PlayerPedId(), 0)
    local ret, hit, pos = GetShapeTestResult(h)
    while ret == 1 do Wait(0) ret, hit, pos = GetShapeTestResult(h) end
    if hit == true or hit == 1 then return #(vector2(pos.x, pos.y) - vector2(x, y)) end
    return #(vector2(x2, y2) - vector2(x, y))
end

-- Where the club parks: a row beside your bike (set with the console command
-- gmcbikerow); at an indoor clubhouse's door, a row along the wall beside the
-- door (on the side with room); otherwise a row out front of the leader.
local function bikeSpots(i, c, count)
    local rows = GlobalState.gmcBikeRows or {}
    local r = rows[c.id]
    local z = c.coords.z
    local spots = {}
    if not r and c.inside then
        local w = math.rad(c.coords.w)
        local fx, fy = -math.sin(w), math.cos(w)   -- towards the wall
        local ax, ay = math.cos(w), math.sin(w)    -- along the wall
        local bx, by = c.coords.x - fx * 0.3, c.coords.y - fy * 0.3
        local need = 3.0 + 2.2 * count
        local best, bestFree = 1, -1
        for _, s in ipairs({ 1, -1 }) do
            local free = freeDistance(bx + ax * s * 1.0, by + ay * s * 1.0, z + 0.6, bx + ax * s * need, by + ay * s * need)
            if free > bestFree then best, bestFree = s, free end
        end
        for k = 1, count do
            local d = 3.0 + 2.2 * (k - 1)
            local x, y = bx + ax * best * d, by + ay * best * d
            -- the wall isn't straight everywhere (recesses, pillars, corners): measure it
            -- from 3 m out and park so the front wheel stops 0.3 m short of it
            local sx, sy = x - fx * 3.0, y - fy * 3.0
            local free = freeDistance(sx, sy, z + 0.5, sx + fx * 8.0, sy + fy * 8.0)
            local free2 = freeDistance(sx, sy, z + 0.9, sx + fx * 8.0, sy + fy * 8.0)
            free = math.min(free, free2)
            if free < 8.0 then
                local back = math.max(-0.5, 3.0 - (free - 1.4)) -- how far the bike centre must move back out (never more than 0.5 m in)
                x, y = x - fx * back, y - fy * back
            end
            spots[k] = { x = x, y = y, z = z, h = c.coords.w }
        end
        return spots
    end
    local ox, oy, h
    if r then ox, oy, h = r.x, r.y, r.h z = r.z or z
    else
        -- a row 4 m behind or in front of the leader: take the side that is clear
        -- (behind the leader is often his own building)
        local w = math.rad(c.coords.w)
        local fx, fy = -math.sin(w), math.cos(w)
        local half = 1.1 * count + 1.0
        local bestScore = -1
        for _, d in ipairs({ -4.0, 4.0, -6.0, 6.0, -8.0, 8.0 }) do
            local cx, cy = c.coords.x + fx * d, c.coords.y + fy * d
            local score = math.min(
                freeDistance(c.coords.x, c.coords.y, z + 0.6, cx, cy) / math.abs(d),               -- can you walk there from the leader
                freeDistance(cx, cy, z + 0.6, cx + math.cos(w) * half, cy + math.sin(w) * half) / half, -- room along the row
                freeDistance(cx, cy, z + 0.6, cx - math.cos(w) * half, cy - math.sin(w) * half) / half)
            -- the ground must be level along the whole row (not half on a porch, half in the yard)
            local g1 = groundZ(cx + math.cos(w) * half * 0.8, cy + math.sin(w) * half * 0.8, z)
            local g2 = groundZ(cx - math.cos(w) * half * 0.8, cy - math.sin(w) * half * 0.8, z)
            local g0 = groundZ(cx, cy, z)
            if math.abs(g1 - g0) > 0.35 or math.abs(g2 - g0) > 0.35 then score = score * 0.3 end
            if score > bestScore + 0.01 then bestScore, ox, oy = score, cx, cy end
            if score >= 0.99 then break end
        end
        h = c.coords.w -- bikes side by side across the leader's view, all facing his way
    end
    local right = math.rad(h)
    local rx, ry = math.cos(right), math.sin(right) -- across the row (bikes park side by side)
    for k = 1, count do
        -- your bike is slot 0 (when set): the club fills both sides of it, 2.2 m apart
        local slot = r and ((k % 2 == 1) and ((k + 1) // 2) or -(k // 2)) or (k - (count + 1) / 2)
        local x, y = ox + rx * 2.2 * slot, oy + ry * 2.2 * slot
        spots[k] = { x = x, y = y, z = z, h = h }
    end
    return spots
end

local function parkBike(model, s)
    if not loadModel(model, 15000) then return nil end
    local z = groundZ(s.x, s.y, s.z or 60.0)
    local v = CreateVehicle(model, s.x, s.y, z + 0.5, s.h, false, false)
    SetVehicleOnGroundProperly(v)
    SetVehicleDoorsLocked(v, 2)
    FreezeEntityPosition(v, true)
    SetModelAsNoLongerNeeded(model)
    return v
end

-- Which club's clubhouse interior you are standing in (club index), or nil.
local insideClub = nil

local function spawnPed(i, model, x, y, z, heading, scenario)
    if isFemale(model) then
        if not loadModel(model, 15000) then return nil end
        local e = CreatePed(4, model, x, y, z, heading, false, true)
        SetPedRandomComponentVariation(e, 0) -- every woman looks different
        SetPedRandomProps(e)
        SetEntityInvincible(e, true)
        SetBlockingOfNonTemporaryEvents(e, true)
        TaskStartScenarioInPlace(e, scenario, 0, true)
        SetModelAsNoLongerNeeded(model)
        if StoryLife then StoryLife.register(e, i, nil, 'woman') end
        return e
    end
    return spawnBiker(i, x, y, z, heading, scenario)
end

-- mode 'open'    : an outdoor clubhouse (leader, crew and bikes out front)
-- mode 'outside' : the street door of an indoor clubhouse (bikes + two members smoking by the door)
-- mode 'inside'  : you're in the clubhouse: leader + crew (party crowd on party night)
local function spawnLeader(i, party, mode)
    local c = CLUBS[i]
    print(('[gmc_story] clubhouse scene: %s (%s, %s) at %.1f, %.1f'):format(c.club, party and 'party' or 'day', mode, c.coords.x, c.coords.y))
    local extras = {}
    local ped, bike
    nextSlot = 1
    -- the bikes out front (worked out first, so the guys at the door stand on the other side)
    local models = { c.bike }
    if mode ~= 'inside' then
        for _, m in ipairs(party and A.partyBikes or { A.partyBikes[1] }) do models[#models + 1] = m end
        -- party night: the guest clubs rode in too - their bikes are out front (2026-12-06)
        if party and PartyGuests then
            for _, _ in ipairs(PartyGuests(i)) do
                for _ = 1, 2 do if #models < 11 then models[#models + 1] = A.partyBikes[math.random(#A.partyBikes)] end end
            end
        end
        local pdNow = GmcTime.PartyDay(now())
        if mode == 'open' and party and pdNow and GmcTime.HolidayOn(pdNow) then
            for _, m in ipairs({ `daemon`, `zombiea`, `wolfsbane` }) do models[#models + 1] = m end
        end
    end
    local spots = mode ~= 'inside' and bikeSpots(i, c, #models) or {}

    if mode == 'outside' then
        -- two members talking beside the door (on the side away from the bikes)
        local back = math.rad(c.coords.w)
        local bx, by = c.coords.x + math.sin(back) * 0.4, c.coords.y - math.cos(back) * 0.4
        local side = math.rad(c.coords.w) -- along the wall
        local ox, oy = math.sin(back), -math.cos(back) -- out from the wall
        local bs = 1
        if spots[1] then
            bs = ((spots[1].x - bx) * math.cos(side) + (spots[1].y - by) * math.sin(side)) >= 0 and -1 or 1
        end
        local talk = { { along = 1.5, out = 0.3 }, { along = 1.5, out = 1.6 } }
        local made = {}
        for k, g in ipairs(A.dayCrowd) do
            local t = talk[k] or talk[1]
            local x = bx + math.cos(side) * bs * t.along + ox * t.out
            local y = by + math.sin(side) * bs * t.along + oy * t.out
            local e = spawnPed(i, g.model, x, y, groundZ(x, y, c.coords.z), c.coords.w + 180.0, g.scenario)
            if e then FreezeEntityPosition(e, true) extras[#extras + 1] = e made[#made + 1] = e end
        end
        if made[2] then
            local a, b = GetEntityCoords(made[1]), GetEntityCoords(made[2])
            SetEntityHeading(made[1], GetHeadingFromVector_2d(b.x - a.x, b.y - a.y))
            SetEntityHeading(made[2], GetHeadingFromVector_2d(a.x - b.x, a.y - b.y))
        end
        local women = party and A.women.party or A.women.day
        for k, g in ipairs(women) do
            -- beside the door, never in front of it: alternate sides, 2.6 m and further out
            local along = ((k % 2 == 1) and -1 or 1) * (2.6 + 1.2 * ((k - 1) // 2))
            local x = bx + math.sin(back) * 2.2 + math.cos(side) * along
            local y = by - math.cos(back) * 2.2 + math.sin(side) * along
            local e = spawnPed(i, A.women.model, x, y, groundZ(x, y, c.coords.z), c.coords.w + (k % 2 == 0 and 40.0 or -40.0), g.scenario)
            if e then FreezeEntityPosition(e, true) extras[#extras + 1] = e end
        end
    else
        local at = c.coords
        local crowd = party and A.partyCrowd or A.dayCrowd
        if mode == 'inside' then
            at = A.interiors[c.inside].leader
            crowd = party and A.insidePartyCrowd or A.insideCrowd
        end
        local z = groundZ(at.x, at.y, at.z)
        if isFemale(c.model) then
            if not loadModel(c.model) then return end
            ped = CreatePed(4, c.model, at.x, at.y, z, at.w, false, true)
            SetEntityInvincible(ped, true)
            SetBlockingOfNonTemporaryEvents(ped, true)
            TaskStartScenarioInPlace(ped, c.scenario, 0, true)
            SetModelAsNoLongerNeeded(c.model)
        else
            ped = spawnBiker(i, at.x, at.y, z, at.w, c.scenario, 0, 'leader')
            if not ped then return end
        end
        FreezeEntityPosition(ped, true)

        for _, g in ipairs(crowd) do
            local p = GetOffsetFromEntityInWorldCoords(ped, g.offset.x, g.offset.y, 0.0)
            local e = spawnPed(i, g.model, p.x, p.y, groundZ(p.x, p.y, z), math.random(0, 359) + 0.0, g.scenario)
            if e then extras[#extras + 1] = e end
        end
        if mode == 'open' then
            local spots = { vector2(1.4, 1.6), vector2(-1.3, 2.3), vector2(2.4, 3.2) }
            for k, g in ipairs(party and A.women.party or A.women.day) do
                local o = spots[k]
                local p = GetOffsetFromEntityInWorldCoords(ped, o.x, o.y, 0.0)
                local e = spawnPed(i, A.women.model, p.x, p.y, groundZ(p.x, p.y, z), math.random(0, 359) + 0.0, g.scenario)
                if e then extras[#extras + 1] = e end
            end
        end
        -- holiday night: a bigger crowd (outdoor clubhouses only - no room indoors)
        local pdNow = GmcTime.PartyDay(now())
        local holiday = party and pdNow and GmcTime.HolidayOn(pdNow)
        if holiday and mode == 'open' then
            local acts = { 'WORLD_HUMAN_PARTYING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_CHEERING' }
            for k = 1, 6 do
                local ang = k * 60.0
                local p = GetOffsetFromEntityInWorldCoords(ped, math.cos(math.rad(ang)) * (6.0 + k % 3), math.sin(math.rad(ang)) * (6.0 + k % 3), 0.0)
                local e = spawnBiker(i, p.x, p.y, groundZ(p.x, p.y, z), math.random(0, 359) + 0.0, acts[k % #acts + 1])
                if e then extras[#extras + 1] = e end
            end
        end
        -- PARTY NIGHT (2026-12-05): music, dancing, a packed house - the host's members,
        -- their women, and every club that's coming (allies; everybody at a neutral club's)
        if party and PartyLife then PartyLife(i, ped, mode, z, extras, holiday) end
    end
    -- gangs that ride with the host: their cars at the curb out front (2026-12-06)
    if party and mode ~= 'inside' and PartyGangCars then PartyGangCars(i, extras) end

    local wrenchOn = {} -- bikes somebody is working on
    -- the garage clubhouse: bikes up on the shop floor
    if mode == 'inside' and A.interiors[c.inside].bikes then
        for k, s in ipairs(A.interiors[c.inside].bikes) do
            local v = parkBike(k == 1 and c.bike or A.partyBikes[(k % #A.partyBikes) + 1], { x = s.x, y = s.y, z = s.z, h = s.w })
            if v then extras[#extras + 1] = v wrenchOn[#wrenchOn + 1] = v end
        end
    end
    -- the bikes: one row, spaced out, all facing the same way (never inside)
    if mode ~= 'inside' then
        for k, m in ipairs(models) do
            if m then
                local v = parkBike(m, spots[k])
                if v then
                    if k == 1 then bike = v else extras[#extras + 1] = v end
                    table.insert(wrenchOn, 1, v) -- the far end of the row first
                end
            end
        end
    end
    -- guys working on a bike together: one down on his knees at it, the other leaning
    -- in from the other side, talking it through (just one guy on party night)
    local nMech = (#wrenchOn > 0) and (party and A.mechanics.party or A.mechanics.day) or 0
    local v = wrenchOn[1]
    local mechs = {}
    for k = 1, math.min(nMech, 2) do
        local right = (k == 1)
        local p = GetOffsetFromEntityInWorldCoords(v, right and 0.85 or -0.8, right and 0.0 or 0.15, 0.0)
        local e = spawnBiker(i, p.x, p.y, groundZ(p.x, p.y, p.z), GetEntityHeading(v) + (right and 90.0 or -90.0),
            right and A.mechanics.scenarios[1] or nil, nil, right and 'mechA' or 'mechB')
        if e then FreezeEntityPosition(e, true) extras[#extras + 1] = e mechs[#mechs + 1] = e end
    end
    SetModelAsNoLongerNeeded(BIKER)
    leaders[i] = { ped = ped, bike = bike, extras = extras, party = party, mode = mode, mechs = mechs, workBike = v }
    if StoryLife then StoryLife.sceneBuilt(i, leaders[i]) end
end

local function despawnLeader(i)
    local l = leaders[i]
    if not l then return end
    if StopPartyMusic and l.party then StopPartyMusic() end
    if l.ped and DoesEntityExist(l.ped) then DeleteEntity(l.ped) end
    if l.bike and DoesEntityExist(l.bike) then DeleteEntity(l.bike) end
    for _, e in ipairs(l.extras or {}) do if DoesEntityExist(e) then DeleteEntity(e) end end
    leaders[i] = nil
end

-- the server moved a bike row: rebuild the scenes you're standing in
RegisterNetEvent('gmc_story:rebuildScenes', function()
    for k in pairs(leaders) do despawnLeader(k) end
end)

-- Every clubhouse is open all day: the leader and members are there whenever you're near.
-- On the club's party night the party crowd shows up (and leaves at 04:00).
CreateThread(function()
    while true do
        Wait(1000)
        local pos = GetEntityCoords(PlayerPedId())
        local t = now()
        for i, c in ipairs(CLUBS) do
            local party = IsPartyNight(c, t)
            local l = leaders[i]
            local dist = #(pos - c.coords.xyz)
            local want = nil
            if c.inside and insideClub == i then
                want = 'inside'
            elseif dist < ((l and l.mode ~= 'inside') and 150.0 or 120.0) then
                want = c.inside and 'outside' or 'open'
            end
            if l and (l.mode ~= want or l.party ~= party or (l.ped and not DoesEntityExist(l.ped))) then
                despawnLeader(i) -- left the area, walked in/out, or the party started / ended: rebuild the scene
            end
            if want and not leaders[i] then
                spawnLeader(i, party, want)
            end
        end
    end
end)

-- Clubhouse doors: walk in (A / E) and you're inside that club's clubhouse.
local function goTo(v, heading)
    local ped = PlayerPedId()
    DoScreenFadeOut(400)
    while not IsScreenFadedOut() do Wait(0) end
    local int = GetInteriorAtCoords(v.x, v.y, v.z)
    if int ~= 0 then
        PinInteriorInMemory(int)
        local t = 0
        while not IsInteriorReady(int) and t < 100 do Wait(50) t = t + 1 end
    end
    RequestCollisionAtCoord(v.x, v.y, v.z)
    FreezeEntityPosition(ped, true)
    SetEntityCoordsNoOffset(ped, v.x, v.y, v.z, false, false, false)
    SetEntityHeading(ped, heading)
    local t = 0
    while not HasCollisionLoadedAroundEntity(ped) and t < 100 do Wait(50) t = t + 1 end
    FreezeEntityPosition(ped, false)
    SetGameplayCamRelativeHeading(0.0)
    Wait(300)
    DoScreenFadeIn(400)
end

local function setInside(i)
    insideClub = i
    TriggerServerEvent('gmc_story:inside', i and CLUBS[i].id or false)
end
-- after a resource restart: still standing in a clubhouse? pick up where we were (2026-12-05)
CreateThread(function()
    Wait(1500)
    local id = LocalPlayer.state.gmcInside
    if id and not insideClub then
        for k, c in ipairs(CLUBS) do
            if c.id == id and c.inside and #(GetEntityCoords(PlayerPedId()) - A.interiors[c.inside].entry.xyz) < 40.0 then insideClub = k end
        end
    end
end)

CreateThread(function()
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        if not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped) and not (StoryLife and StoryLife.onShift()) then
            local pos = GetEntityCoords(ped)
            if insideClub then
                local c = CLUBS[insideClub]
                local e = A.interiors[c.inside].entry
                local d = #(pos - e.xyz)
                -- the way out: the spot you came in at, 2.4 m wide (no floor marker - user 2026-12-05)
                AtClubExit = d < 2.4
                if d > 60.0 then
                    setInside(nil) -- left some other way (died, cab, teleport)
                elseif d < 2.4 then
                    sleep = 0
                    setText(('[E] Leave the %s clubhouse'):format(c.club))
                    if IsControlJustReleased(0, 51) then
                        setText(nil)
                        setInside(nil)
                        goTo(c.coords, c.coords.w + 180.0)
                    end
                elseif textShown and textShown:find('^%[E%] Leave the') then
                    setText(nil)
                end
            else
                local near = nil
                for i, c in ipairs(CLUBS) do
                    if c.inside and #(pos - c.coords.xyz) < 1.6 then near = i break end
                end
                if near then
                    sleep = 0
                    local c = CLUBS[near]
                    setText(('[E] Go inside the %s clubhouse'):format(c.club))
                    if IsControlJustReleased(0, 51) then
                        setText(nil)
                        local e = A.interiors[c.inside].entry
                        goTo(e, e.w)
                        setInside(near) -- only once you're in (the check above would undo it mid-fade)
                    end
                elseif textShown and textShown:find('^%[E%] Go inside the') then
                    setText(nil)
                end
            end
        end
        Wait(sleep)
    end
end)

exports('InsideClub', function() return insideClub and CLUBS[insideClub].id or nil end)

-- The five clubhouses are always on the map, with their party night
local clubBlips = {}
AddTextEntry('BLIP_CAT_12', 'MC clubhouse')
updateClubBlips = function()
    for _, b in ipairs(clubBlips) do removeBlip(b) end
    clubBlips = {}
    local B = A.clubhouseBlip
    for i, c in ipairs(CLUBS) do
        local b = AddBlipForCoord(c.coords.x, c.coords.y, c.coords.z)
        SetBlipSprite(b, B.sprite)
        SetBlipColour(b, B.colour)
        SetBlipScale(b, B.scale)
        SetBlipAsShortRange(b, false)
        -- one line in the map list (category 12 = 'MC clubhouse'); scroll left/right for each club's name
        SetBlipCategory(b, 12)
        nameBlip(b, c.club or 'MC clubhouse')
        clubBlips[#clubBlips + 1] = b
    end
end
CreateThread(function() Wait(3000) updateClubBlips() end)

-- Day/night reminders
CreateThread(function()
    local lastHour = nil
    while true do
        Wait(2000)
        local t = now()
        if t and state and t.hour ~= lastHour then
            lastHour = t.hour
            if not state.hasBike then
                if t.hour == 18 then
                    say('Clock', 'Two hours until nightfall. Earl, City Hall and the paint & spray close at 20:00.', 'warning')
                elseif t.hour == Config.ShopHours.close then
                    say('Clock', 'Night fell and you still don\'t have a registered bike. Everything\'s closed until 06:00 - you\'ll miss the parties until you\'re riding legit.', 'error')
                elseif t.hour == Config.ShopHours.open then
                    say('Clock', 'Morning. Shops are open - get that bike sorted before 20:00.', 'inform')
                end
            elseif state.hasVest and not state.joined and not state.ownClub and t.hour == Config.PartyHours.start then
                for _, c in ipairs(CLUBS) do
                    if t.day == c.night and not state.visited[c.id] then
                        say(c.club, ('The %s party just started at their clubhouse. %s is there until 04:00.'):format(c.club, c.leader), 'success')
                    end
                end
            end
        end
    end
end)

-- Mission 2: The Test Ride ---------------------------------------------------

local function cleanupRide(deleteBike)
    if not mission then return end
    removeBlip(mission.pickupBlip)
    removeBlip(mission.bikeBlip)
    removeBlip(mission.returnBlip)
    if deleteBike and mission.bike and DoesEntityExist(mission.bike) then
        SetEntityAsMissionEntity(mission.bike, true, true)
        DeleteVehicle(mission.bike)
    end
    mission = nil
    setText(nil)
end

local function failRide(reason)
    TriggerServerEvent('gmc_story:failTestRide')
    say(DEACON.leader, reason .. ' Come see me when you want another shot.', 'error')
    PlaySoundFrontend(-1, 'ScreenFlash', 'MissionFailedSounds', true)
    cleanupRide(true)
    updateObjective()
end

local function spawnRideBike()
    if not loadModel(M.bikeModel) then return end
    local p = M.pickup
    local z = groundZ(p.x, p.y, p.z)
    local bike = CreateVehicle(M.bikeModel, p.x, p.y, z + 0.5, p.w, true, false)
    SetVehicleOnGroundProperly(bike)
    SetVehicleNumberPlateText(bike, M.plate)
    SetVehicleColours(bike, 0, 0)
    SetEntityAsMissionEntity(bike, true, true)
    SetModelAsNoLongerNeeded(M.bikeModel)
    mission.bike = bike
    TriggerServerEvent('gmc_story:bikeSpawned', NetworkGetNetworkIdFromEntity(bike))

    removeBlip(mission.pickupBlip)
    mission.pickupBlip = nil
    mission.bikeBlip = AddBlipForEntity(bike)
    SetBlipSprite(mission.bikeBlip, 226)
    SetBlipColour(mission.bikeBlip, 5)
    nameBlip(mission.bikeBlip, '' .. DEACON.leader .. '\'s bike')
end

local function passRide(ped, bike)
    TaskLeaveVehicle(ped, bike, 0)
    Wait(2500)
    cleanupRide(true)
    PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
    lib.alertDialog({
        header = 'Mission passed: The Test Ride',
        content = ('"Not a scratch on her." ' .. DEACON.leader .. ' pockets the keys and almost smiles.\n\n'
            .. '"Alright, hang-around. You can follow orders. Keep showing up and the club will notice."\n\n'
            .. '**+%d club rep  |  +$%d**  -  type **/club** to see your standing.'):format(M.rewardRep, M.rewardMoney),
        centered = true,
    })
    refreshState()
    updateObjective()
end

local function startTestRide()
    removeBlip(objectiveBlip)
    objectiveBlip = nil
    mission = { phase = 'pickup', deadline = GetGameTimer() + M.timeLimit * 1000 }
    mission.pickupBlip = AddBlipForCoord(M.pickup.x, M.pickup.y, M.pickup.z)
    SetBlipSprite(mission.pickupBlip, 226)
    SetBlipColour(mission.pickupBlip, 5)
    nameBlip(mission.pickupBlip, 'Pick up ' .. DEACON.leader .. '\'s bike')
    say(DEACON.leader, 'Black Daemon, parked outside the custom shop in Burton. It\'s on your map.')

    CreateThread(function()
        while mission do
            Wait(250)
            local ped = PlayerPedId()
            local left = math.floor((mission.deadline - GetGameTimer()) / 1000)
            local bike = mission.bike

            if left <= 0 then failRide('Too slow. ' .. DEACON.leader .. ' doesn\'t wait.') break end
            if IsEntityDead(ped) then failRide('You got yourself killed.') break end
            if bike and not DoesEntityExist(bike) then failRide('His bike is gone.') break end
            if bike and (IsEntityDead(bike) or GetVehicleBodyHealth(bike) < M.minBodyHealth
                or GetVehicleEngineHealth(bike) < M.minEngineHealth) then
                failRide('You wrecked his bike.') break
            end

            local mins, secs = math.floor(left / 60), left % 60
            if mission.phase == 'pickup' then
                setText(('Get ' .. DEACON.leader .. '\'s bike - %d:%02d'):format(mins, secs))
                if not bike and #(GetEntityCoords(ped) - M.pickup.xyz) < 150.0 then
                    spawnRideBike()
                elseif bike and GetVehiclePedIsIn(ped, false) == bike then
                    mission.phase = 'return'
                    removeBlip(mission.bikeBlip)
                    mission.bikeBlip = nil
                    mission.returnBlip = AddBlipForCoord(DEACON.coords.x, DEACON.coords.y, DEACON.coords.z)
                    SetBlipSprite(mission.returnBlip, 226)
                    SetBlipColour(mission.returnBlip, 5)
                    nameBlip(mission.returnBlip, 'Bring it to ' .. DEACON.leader .. '')
                    say(DEACON.leader, 'Got it? Now ride it back to me. Easy on the paint.')
                end
            else
                setText(('Ride it back to ' .. DEACON.leader .. ' - %d:%02d  |  bike %d%%'):format(
                    mins, secs, math.floor(math.max(0, GetVehicleBodyHealth(bike)) / 10)))
                if GetVehiclePedIsIn(ped, false) == bike
                    and #(GetEntityCoords(ped) - DEACON.coords.xyz) <= M.deliverRadius then
                    local ok, msg = lib.callback.await('gmc_story:completeTestRide', false)
                    if ok then passRide(ped, bike) break end
                    if msg then say(DEACON.leader, msg, 'error') end
                    if not refreshState().active then cleanupRide(true) updateObjective() break end
                    Wait(3000)
                end
            end
        end
    end)
end

-- Talking to club leaders ----------------------------------------------------

local function testRideOffer()
    if state.testRideDone then
        say(DEACON.leader, 'Keep your nose clean, hang-around. More work soon.')
        return
    end
    if mission then return end
    local choice = lib.alertDialog({
        header = '' .. DEACON.leader .. ' - The Test Ride',
        content = '"Words are cheap. Let\'s see if you can follow orders."\n\n'
            .. '"One of our bikes is sitting outside the custom shop in Burton. Bring it back here in **8 minutes**. '
            .. 'Scratch it up and don\'t bother coming back."',
        centered = true,
        cancel = true,
        labels = { confirm = 'On my way', cancel = 'Not now' },
    })
    if choice ~= 'confirm' then return end
    local ok, msg = lib.callback.await('gmc_story:startTestRide', false)
    if ok then startTestRide() else say(DEACON.leader, msg or 'Not now.', 'error') end
end

local function talkTo(i)
    if not refreshState() then return end
    local c = CLUBS[i]

    if state.ownClub then
        say(c.leader, ('The president of %s. Ride safe, brother.'):format(state.ownClub))
        return
    end
    if not state.hasBike then
        say(c.leader, 'No bike, no business. Come back when you\'re riding.')
        return
    end
    if not state.hasVest then
        say(c.leader, 'Who are you? No vest, no business. The Patch Maker in Vinewood sets up prospects.')
        return
    end

    if i == DEACON_INDEX and state.joined then
        testRideOffer()
        return
    end

    if not state.visited[c.id] then
        lib.alertDialog({
            header = ('%s - %s'):format(c.leader, c.title),
            content = c.dialog,
            centered = true,
            labels = { confirm = c.button },
        })
        local newState = lib.callback.await('gmc_story:visitClub', false, i)
        if not newState then say(c.leader, 'Get closer.', 'error') return end
        state = newState
        syncLeader()
        say('Objective', ('%s knows your face now. Keep stopping by, coming to their parties and doing business with them - when a club wants you, they\'ll reach out. Phone > Clubs shows where you stand.'):format(c.club), 'inform')
        updateObjective()
        return
    end

    if state.clubId == c.id then
        if StoryLife and StoryLife.clubTalk(i, state) then return end
        say(c.leader, 'Good to see you, brother.')
    elseif state.clubId then
        say(c.leader, 'You ride with another club now. Enjoy the party - and behave.')
    else
        local lines = { 'Back again? Grab a beer.', 'Still around, huh. Good.', 'We see you. Keep showing up.', 'Not tonight. Maybe someday.' }
        say(c.leader, lines[math.random(#lines)])
    end
end

CreateThread(function()
    while true do
        local sleep = 500
        local near = nil
        if not mission then
            local ped = PlayerPedId()
            local pos = GetEntityCoords(ped)
            for i, l in pairs(leaders) do
                if l.ped and DoesEntityExist(l.ped) and #(pos - GetEntityCoords(l.ped)) < 2.5 and not IsPedInAnyVehicle(ped, false) then
                    near = i
                    break
                end
            end
        end
        if near then
            sleep = 0
            setText(('[E] Talk to %s'):format(CLUBS[near].leader))
            if IsControlJustReleased(0, 51) then
                setText(nil)
                talkTo(near)
            end
        elseif textShown and textShown:find('^%[E%] Talk to') then
            setText(nil)
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for i in pairs(leaders) do despawnLeader(i) end
    despawnEarl()
    removeShowBikes()
    clearM0Blips()
    for _, b in ipairs(clubBlips) do removeBlip(b) end
    cleanupRide(true)
    removeBlip(objectiveBlip)
    setText(nil)
end)

-- Clubhouses for other resources (cab destinations)
exports('Clubhouses', function()
    local list = {}
    for _, c in ipairs(CLUBS) do
        list[#list + 1] = { label = c.club .. ' clubhouse', coords = vector3(c.coords.x, c.coords.y, c.coords.z) }
    end
    return list
end)

-- For the main menu: only show "Find my bike" once you have a registered bike.
exports('HasBike', function() return state ~= nil and state.bikeRegistered == true end)

-- Party attendance: hang out at a clubhouse during its party for a minute
-- (about half a game hour) and it goes on your calendar as attended.
CreateThread(function()
    local here, reported = {}, {}
    while true do
        Wait(5000)
        local t = now()
        local pd = GmcTime.PartyDay(t)
        if pd then
            local pos = GetEntityCoords(PlayerPedId())
            for i, c in ipairs(CLUBS) do
                local key = c.id .. ':' .. pd
                if not reported[key] and IsPartyNight(c, t) and (insideClub == i or #(pos - c.coords.xyz) < 50.0) then
                    here[key] = (here[key] or 0) + 5
                    if here[key] >= 60 then
                        reported[key] = true
                        local ok, first = lib.callback.await('gmc_story:attend', false, i)
                        if ok and first then
                            local h = GmcTime.HolidayOn(pd)
                            say(c.club, ('You showed up to the %s%s party. It\'s on your calendar.'):format(c.club, h and (' ' .. h) or ''), 'success')
                        end
                    end
                end
            end
        end
    end
end)

-- Holiday nights: every club throws a big party
CreateThread(function()
    local told = nil
    while true do
        Wait(5000)
        local t = now()
        if t and t.abs and t.hour == GmcTime.PartyStart and told ~= t.abs then
            local h = GmcTime.HolidayOn(t.abs)
            if h then
                told = t.abs
                PlaySoundFrontend(-1, 'Event_Start_Text', 'GTAO_FM_Events_Soundset', true)
                say(h, ('It\'s %s! Every club in the city is throwing a big party tonight, 20:00 - 04:00. Clubhouses are on your map.'):format(h), 'success')
            end
        end
    end
end)

-- console test (gmcenter <clubId> / gmcenter out): walk through a clubhouse door without pressing anything
RegisterNetEvent('gmc_story:devEnter', function(clubId)
    if clubId == 'out' then
        if insideClub then
            local c = CLUBS[insideClub]
            setInside(nil)
            goTo(c.coords, c.coords.w + 180.0)
        end
        return
    end
    for i, c in ipairs(CLUBS) do
        if c.id == clubId and c.inside then
            local e = A.interiors[c.inside].entry
            goTo(e, e.w)
            setInside(i)
        end
    end
end)

-- ===========================================================================
-- CLUB RIDES (2026-12-05). The clubs are out on the road:
--  * any time: a pack (2-6 bikes) or a lone member cruising, in their cuts
--  * party night 19:00-22:00: packs riding TO the party - the host club and every club
--    on the same side as the host (allies go to each other's parties)
--  * party night 03:00-05:00: the same packs riding home again
--  * now and then an independent rider (no club) - stop next to him and ask him to join
-- Two clubs are on the same side when both back the dominant club (or are it), or
-- both are its enemies. Neutral clubs ride alone.
-- ===========================================================================
local sides = { stance = {} }
CreateThread(function()
    while true do
        local ok, r = pcall(function() return lib.callback.await('gmc_turf:clubSides', false) end)
        if ok and r then sides = r end
        Wait(120000)
    end
end)
local function sideOf(id)
    if sides.dominant == id then return 'dom' end
    local st = sides.stance[id]
    if st == 'ally' or st == 'patched' then return 'dom' end
    if st == 'enemy' then return 'against' end
    return nil
end
PartyPeds = {} -- host index -> guest club index -> peds at the party
-- who comes to club i's party: its allies - or, if it's neutral, every club
function PartyGuests(i)
    if CLUBS[i] and not sideOf(CLUBS[i].id) then
        local out = {}
        for j in ipairs(CLUBS) do if j ~= i then out[#out + 1] = j end end
        if sides.dominant == 'grim_wardens' then out[#out + 1] = #CLUBS + 1 end
        return out
    end
    return ClubAllies(i)
end
-- The Grim Wardens aren't one of the five story clubs, but when they run the city they
-- come to their side's parties: guest index GW, dressed in their own shade.
local GW = #CLUBS + 1
local function clubLabel(ci) return ci == GW and 'Grim Wardens MC' or (CLUBS[ci] and CLUBS[ci].club) or 'club' end

local DANCE = {
    male = { dict = 'anim@amb@nightclub@mini@dance@dance_solo@male@var_a@', clips = { 'high_center', 'med_center', 'low_center' } },
    female = { dict = 'anim@amb@nightclub@mini@dance@dance_solo@female@var_a@', clips = { 'high_center', 'med_center', 'low_center' } },
}
local function dance(ped)
    if not DoesEntityExist(ped) then return end
    local d = IsPedMale(ped) and DANCE.male or DANCE.female
    RequestAnimDict(d.dict)
    for _ = 1, 50 do if HasAnimDictLoaded(d.dict) then break end Wait(20) end
    ClearPedTasks(ped)
    if HasAnimDictLoaded(d.dict) then
        TaskPlayAnim(ped, d.dict, d.clips[math.random(#d.clips)], 4.0, -4.0, -1, 1, 0, false, false, false)
    else
        TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_PARTYING', 0, true)
    end
end

-- the music: a boombox on the floor by the leader, playing loud
local MUSIC_EMITTER = 'SE_Script_Placed_Prop_Emitter_Boombox'
local STATION = { rust_devils = 'RADIO_04_PUNK', iron_saints = 'RADIO_01_CLASS_ROCK', black_vultures = 'RADIO_06_COUNTRY',
                  steel_pilgrims = 'RADIO_06_COUNTRY', coyote_kings = 'RADIO_01_CLASS_ROCK' }
local function startMusic(i, leaderPed, z, extras)
    local p = GetOffsetFromEntityInWorldCoords(leaderPed, -1.2, 1.0, 0.0)
    if not loadModel(`prop_boombox_01`, 5000) then return end
    local box = CreateObject(`prop_boombox_01`, p.x, p.y, groundZ(p.x, p.y, z), false, false, false)
    PlaceObjectOnGroundProperly(box)
    FreezeEntityPosition(box, true)
    SetModelAsNoLongerNeeded(`prop_boombox_01`)
    extras[#extras + 1] = box
    SetStaticEmitterEnabled(MUSIC_EMITTER, true)
    SetEmitterRadioStation(MUSIC_EMITTER, STATION[CLUBS[i].id] or 'RADIO_01_CLASS_ROCK')
    LinkStaticEmitterToEntity(MUSIC_EMITTER, box)
    -- the clubhouse interiors' own speakers too, where the interior has them
    for _, e in ipairs({ 'SE_bkr_biker_dlc_int_01_BAR', 'SE_bkr_biker_dlc_int_01_GRG', 'SE_bkr_biker_dlc_int_02_GRG', 'SE_bkr_biker_dlc_int_02_REC' }) do
        SetStaticEmitterEnabled(e, true)
        SetEmitterRadioStation(e, STATION[CLUBS[i].id] or 'RADIO_01_CLASS_ROCK')
    end
end
function StopPartyMusic() SetStaticEmitterEnabled(MUSIC_EMITTER, false) end

-- somewhere to stand: r metres out from the leader at angle ang, on the floor, not in a wall
local function crowdSpot(leaderPed, ang, r, z)
    local p = GetOffsetFromEntityInWorldCoords(leaderPed, math.cos(math.rad(ang)) * r, math.sin(math.rad(ang)) * r, 0.0)
    if insideClub then
        local e = A.interiors[CLUBS[insideClub].inside].entry
        if #(vector2(p.x, p.y) - vector2(e.x, e.y)) < 3.0 then return nil end
    end
    local lp = GetEntityCoords(leaderPed)
    local ray = StartShapeTestRay(lp.x, lp.y, lp.z + 0.3, p.x, p.y, lp.z + 0.3, 1 + 16, leaderPed, 0)
    local ret, hit = GetShapeTestResult(ray)
    while ret == 1 do Wait(0) ret, hit = GetShapeTestResult(ray) end
    if hit == true or hit == 1 then return nil end
    return vector3(p.x, p.y, groundZ(p.x, p.y, z))
end

function PartyLife(i, leaderPed, mode, z, extras, holiday)
    startMusic(i, leaderPed, z, extras)
    PartyPeds[i] = {}
    local inside = mode == 'inside'
    local acts = { 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_PARTYING', 'WORLD_HUMAN_SMOKING_POT', 'WORLD_HUMAN_CHEERING' }
    local made = 0
    local function place(ci, k, r, dancer)
        local spot = crowdSpot(leaderPed, k * 37.0 + math.random(-12, 12), r, z)
        if not spot then return nil end
        local e = spawnBiker(ci, spot.x, spot.y, spot.z, math.random(0, 359) + 0.0, not dancer and acts[k % #acts + 1] or nil, 40 + ci * 10 + k)
        if not e then return nil end
        if ci == GW then
            GMC.fighter(e, 'club:grim_wardens', { weapon = `WEAPON_PISTOL` })
        end
        if dancer then dance(e) end
        extras[#extras + 1] = e
        made = made + 1
        return e
    end
    -- the host's own people: more of them than a normal night
    local k = 0
    for n = 1, (inside and 4 or 6) do
        k = k + 1
        place(i, k, inside and (2.5 + n % 3) or (4.0 + n % 4), n % 2 == 0)
    end
    -- women on the floor, dancing
    for n = 1, (inside and 3 or 4) do
        k = k + 1
        local spot = crowdSpot(leaderPed, k * 37.0, inside and 2.8 or 4.5, z)
        if spot then
            local e = spawnPed(i, A.women.model, spot.x, spot.y, spot.z, math.random(0, 359) + 0.0, 'WORLD_HUMAN_PARTYING')
            if e then dance(e) extras[#extras + 1] = e end
        end
    end
    -- the guests, in their own cuts
    if not holiday then
        local guests = PartyGuests(i)
        local each = #guests >= 3 and 2 or 3
        for _, ci in ipairs(guests) do
            PartyPeds[i][ci] = {}
            for n = 1, each do
                k = k + 1
                local e = place(ci, k, inside and (3.0 + n % 2) or (5.0 + n % 3), n == 2)
                if e then table.insert(PartyPeds[i][ci], e) end
            end
        end
        -- your own club, on a mandatory: every member is here (2026-12-06)
        local okM, mine, myName = pcall(function() return exports.gmc_myclub:MandatoryFor(CLUBS[i].id, GmcTime.PartyDay(now())) end)
        if okM and mine then
            for n, m in ipairs(mine) do
                k = k + 1
                local spot = crowdSpot(leaderPed, k * 37.0 + math.random(-12, 12), inside and (2.5 + n % 3) or (4.0 + n % 4), z)
                if spot and m.model then
                    local e = spawnPed(i, m.model, spot.x, spot.y, spot.z, math.random(0, 359) + 0.0, acts[(k % #acts) + 1])
                    if e then extras[#extras + 1] = e end
                end
            end
            say(myName or 'Your club', ('Mandatory: all %d of your members are here.'):format(#mine), 'success')
        end
        -- gangs that ride with the host come too, in their own colors (2026-12-06)
        local gangs = PartyGangs(i)
        for _, g in ipairs(gangs) do
            for n = 1, 2 do
                k = k + 1
                local spot = crowdSpot(leaderPed, k * 37.0 + math.random(-12, 12), inside and (3.0 + n % 2) or (5.0 + n % 3), z)
                local m = g.models and g.models[math.random(#g.models)]
                if spot and m then
                    local e = spawnPed(i, m, spot.x, spot.y, spot.z, math.random(0, 359) + 0.0, acts[(k % #acts) + 1])
                    if e then extras[#extras + 1] = e end
                end
            end
        end
        if #guests > 0 or #gangs > 0 then
            local names = {}
            for _, ci in ipairs(guests) do names[#names + 1] = clubLabel(ci) end
            for _, g in ipairs(gangs) do names[#names + 1] = g.name end
            say(CLUBS[i].club, ('Party night. In the house tonight: %s.'):format(table.concat(names, ', ')), 'inform')
        end
    end
end

-- club indexes allied with club index i
function ClubAllies(i)
    local out = {}
    local mine = CLUBS[i] and sideOf(CLUBS[i].id)
    if not mine then return out end
    for j, c in ipairs(CLUBS) do
        if j ~= i and sideOf(c.id) == mine then out[#out + 1] = j end
    end
    if mine == 'dom' and sides.dominant == 'grim_wardens' then out[#out + 1] = GW end
    return out
end

local RIDE_BIKES = A.partyBikes or { `hexer`, `daemon`, `zombiea`, `wolfsbane` }
local LONER_BIKES = { `bati`, `akuma`, `pcj`, `sanchez`, `hexer`, `bagger` }
local LONER_MODELS = { `a_m_y_motox_01`, `a_m_y_motox_02`, `a_m_y_stbla_02`, `a_m_m_salton_01`, `a_m_y_hipster_02` }
local rides = {} -- { peds, vehs, untilT }

local function partyHost(t)
    for i, c in ipairs(CLUBS) do if IsPartyNight(c, t) then return i end end
end

local function spawnRide(clubIndex, count, dest, homeAfter)
    local me = PlayerPedId()
    local from, heading = GMC.randomRoadSpot(GetEntityCoords(me), 180.0, 320.0)
    if not from then return end
    -- not in sight of the player when they appear
    if IsSphereVisible(from.x, from.y, from.z, 3.0) and #(from - GetEntityCoords(me)) < 220.0 then return end
    local ride = { peds = {}, vehs = {}, untilT = GetGameTimer() + 7 * 60000 }
    local lead = nil
    for n = 1, count do
        local model = clubIndex and RIDE_BIKES[math.random(#RIDE_BIKES)] or LONER_BIKES[math.random(#LONER_BIKES)]
        if not loadModel(model, 10000) then break end
        local h = math.rad(heading or 0.0)
        local back = (n - 1) * 5.0
        local side = (n % 2 == 0) and 1.2 or -1.2
        local x = from.x + math.sin(h) * back + math.cos(h) * side
        local y = from.y - math.cos(h) * back + math.sin(h) * side
        local veh = CreateVehicle(model, x, y, from.z + 0.5, heading or 0.0, false, false)
        if not DoesEntityExist(veh) then break end
        SetVehicleOnGroundProperly(veh)
        SetEntityAsMissionEntity(veh, true, true)
        SetModelAsNoLongerNeeded(model)
        local ped
        if clubIndex then
            ped = spawnBiker(clubIndex, x, y, from.z + 1.0, heading or 0.0, nil, 80 + math.random(0, 40))
            if ped then SetEntityInvincible(ped, false) SetBlockingOfNonTemporaryEvents(ped, false) end
        else
            local pm = LONER_MODELS[math.random(#LONER_MODELS)]
            if loadModel(pm, 10000) then ped = CreatePed(4, pm, x, y, from.z + 1.0, heading or 0.0, false, true) SetModelAsNoLongerNeeded(pm) end
        end
        if not ped then DeleteVehicle(veh) break end
        SetPedIntoVehicle(ped, veh, -1)
        SetPedHelmet(ped, false)
        SetPedConfigFlag(ped, 35, false) -- no helmet: these guys don't wear one
        if not lead then
            lead = veh
            if dest then TaskVehicleDriveToCoordLongrange(ped, veh, dest.x, dest.y, dest.z, 17.0, 786603, 15.0)
            else TaskVehicleDriveWander(ped, veh, 16.0, 786603) end
        else
            TaskVehicleEscort(ped, veh, lead, -1, 22.0, 786603, 4.0 + n, 0, 20.0)
        end
        ride.peds[#ride.peds + 1] = ped
        ride.vehs[#ride.vehs + 1] = veh
    end
    if #ride.peds == 0 then return end
    -- independent riders are ordinary people: you can stop next to one and talk
    if not clubIndex then
        for _, p in ipairs(ride.peds) do SetEntityAsMissionEntity(p, false, false) SetPedAsNoLongerNeeded(p) end
        ride.loner = true
    end
    rides[#rides + 1] = ride
end

local function clearRide(r)
    for _, p in ipairs(r.peds) do if DoesEntityExist(p) and not r.loner then DeleteEntity(p) end end
    for _, v in ipairs(r.vehs) do
        if DoesEntityExist(v) then
            if r.loner then SetEntityAsMissionEntity(v, false, false) SetVehicleAsNoLongerNeeded(v)
            else DeleteEntity(v) end
        end
    end
end

-- tidy up: gone far away, or done
CreateThread(function()
    while true do
        Wait(5000)
        local p = GetEntityCoords(PlayerPedId())
        for k = #rides, 1, -1 do
            local r = rides[k]
            local v = r.vehs[1]
            local far = not DoesEntityExist(v) or #(GetEntityCoords(v) - p) > 450.0
            if far or GetGameTimer() > r.untilT then clearRide(r) table.remove(rides, k) end
        end
    end
end)

-- the schedule
CreateThread(function()
    Wait(30000)
    while true do
        Wait(math.random(45, 90) * 1000)
        local me = PlayerPedId()
        if #rides < 3 and not insideClub and GetInteriorFromEntity(me) == 0 and not IsEntityDead(me) then
            local t = now()
            local host = t and partyHost(t)
            local hour = t and t.hour or 12
            if host and hour >= 19 and hour < 22 then
                -- on the way to the party: the host club or one of its allies
                local guests = { host }
                for _, a in ipairs(PartyGuests(host)) do guests[#guests + 1] = a end
                local g = guests[math.random(#guests)]
                spawnRide(g, math.random(3, 6), CLUBS[host].coords.xyz)
            elseif host and (hour >= 3 and hour < 5) then
                -- heading home after the party
                local guests = { host }
                for _, a in ipairs(PartyGuests(host)) do guests[#guests + 1] = a end
                local g = guests[math.random(#guests)]
                spawnRide(g, math.random(2, 5), g == GW and vector3(-455.0, -1705.0, 18.0) or CLUBS[g].coords.xyz)
            else
                local r = math.random()
                if r < 0.25 then
                    spawnRide(nil, 1) -- an independent rider
                else
                    local ci = math.random(#CLUBS)
                    if r < 0.5 then spawnRide(ci, 1) -- a member on his own
                    else spawnRide(ci, math.random(2, 5), math.random() < 0.5 and CLUBS[ci].coords.xyz or nil) end
                end
            end
        end
    end
end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, r in ipairs(rides) do clearRide(r) end
end)

-- a fight between enemy clubs at a neutral club's party (gmc_turf decides when)
local fought = {}
CreateThread(function()
    while true do
        Wait(2000)
        local t = now()
        for hostId, f in pairs(sides.fights or {}) do
            local key = hostId .. ':' .. tostring(f.at)
            local hi, ai, bi
            for k, c in ipairs(CLUBS) do
                if c.id == hostId then hi = k end
                if c.id == f.a then ai = k end
                if c.id == f.b then bi = k end
            end
            local here = hi and PartyPeds[hi]
            if not fought[key] and t and t.abs and (t.abs * 1440 + t.hour * 60 + t.minute) >= f.at and here and here[ai] and here[bi] then
                local A, B = {}, {}
                for _, p in ipairs(here[ai]) do if DoesEntityExist(p) then A[#A + 1] = p end end
                for _, p in ipairs(here[bi]) do if DoesEntityExist(p) then B[#B + 1] = p end end
                if #A > 0 and #B > 0 then
                    fought[key] = true
                    for _, list in ipairs({ A, B }) do
                        for _, p in ipairs(list) do
                            ClearPedTasksImmediately(p)
                            SetEntityInvincible(p, false)
                            RemoveAllPedWeapons(p, true)
                            SetPedCombatAttributes(p, 46, true)
                            SetBlockingOfNonTemporaryEvents(p, true)
                        end
                    end
                    for n, p in ipairs(A) do TaskCombatPed(p, B[(n - 1) % #B + 1], 0, 16) end
                    for n, p in ipairs(B) do TaskCombatPed(p, A[(n - 1) % #A + 1], 0, 16) end
                    say(CLUBS[hi].club, ('Fight! The %s just jumped the %s - in the middle of the party.'):format(clubLabel(ai), clubLabel(bi)), 'error')
                end
            end
        end
    end
end)
-- the server's word on who's fighting tonight comes every 2 minutes; check sooner during a party
CreateThread(function()
    while true do
        Wait(30000)
        local t = now()
        if t and GmcTime.PartyDay(t) then
            local ok, r = pcall(function() return lib.callback.await('gmc_turf:clubSides', false) end)
            if ok and r then sides = r end
        end
    end
end)
RegisterCommand('gmcride', function(_, a)
    local ci = tonumber(a[1])
    if a[1] == 'solo' then spawnRide(nil, 1) else spawnRide(ci or math.random(#CLUBS), tonumber(a[2]) or 4) end
end, false)

-- for client/life.lua (club members' lives and the prospect jobs)
StoryAPI = {
    clubs = CLUBS, leaders = leaders, say = say, groundZ = groundZ, loadModel = loadModel,
    freeDistance = freeDistance, goTo = goTo, now = now, spawnBiker = spawnBiker,
    setText = setText, textShown = function() return textShown end,
    insideClub = function() return insideClub end, setInside = setInside,
    refreshState = function() refreshState() return state end,
}


-- (2026-12-06) gangs riding with a party's host: who they are, and their cars at the curb
function PartyGangs(i)
    local c = CLUBS[i]
    return (c and sides.gangs and sides.gangs[c.id]) or {}
end
local GANG_CARS = { `buccaneer2`, `faction`, `chino`, `manana`, `emperor2`, `primo2`, `voodoo`, `baller` }
function PartyGangCars(i, extras)
    local c = CLUBS[i]
    local gangs = PartyGangs(i)
    if #gangs == 0 then return end
    local base, h = GMC.curbSpot(c.coords.xyz)
    local r = math.rad(h + 90.0) -- along the road
    local dx, dy = math.cos(r), math.sin(r)
    local placed, n = 0, 0
    local want = math.min(5, #gangs * 2)
    for k = 1, 14 do
        if placed >= want then break end
        local d = (k % 2 == 1 and 1 or -1) * (6.0 + 6.0 * ((k - 1) // 2))
        local spot, sh = GMC.curbSpot(vector3(base.x + dx * d, base.y + dy * d, base.z))
        if spot and #(spot - c.coords.xyz) < 45.0 and not IsAnyVehicleNearPoint(spot.x, spot.y, spot.z, 3.0) then
            n = n + 1
            local m = GANG_CARS[(n + i) % #GANG_CARS + 1]
            if loadModel(m, 8000) then
                local v = CreateVehicle(m, spot.x, spot.y, spot.z + 0.5, sh, false, false)
                SetModelAsNoLongerNeeded(m)
                SetVehicleOnGroundProperly(v)
                SetVehicleDoorsLocked(v, 2)
                SetVehicleEngineOn(v, false, true, false)
                extras[#extras + 1] = v
                placed = placed + 1
            end
        end
    end
    print(('[gmc_story] party %s: %d gang cars at the curb'):format(c.id, placed))
end


-- for /myclub "Call a mandatory": the party going on now, and the next party evening (2026-12-06)
exports('PartyClubs', function()
    local t = now()
    if not t or not t.abs then return {} end
    local out = {}
    local cur = GmcTime.PartyDay(t)                      -- a party evening in progress (or nil in the daytime)
    local nextDay = t.hour >= GmcTime.PartyStart and t.abs + 1 or t.abs  -- the next evening that hasn't started
    local days = {}
    if cur then days[#days + 1] = cur end
    if nextDay ~= cur then days[#days + 1] = nextDay end
    for _, d in ipairs(days) do
        local tt = { abs = d, hour = 22, minute = 0, day = d % 7 }
        local when = d == cur and 'NOW' or (d == t.abs and 'tonight' or 'tomorrow night')
        for _, c in ipairs(CLUBS) do
            if IsPartyNight(c, tt) then
                out[#out + 1] = { id = c.id, name = c.club, pd = d, label = ('%s - %s'):format(c.club, when),
                    info = d == cur and 'The party is on right now.' or 'Starts at 20:00, runs till 04:00.' }
            end
        end
    end
    return out
end)
