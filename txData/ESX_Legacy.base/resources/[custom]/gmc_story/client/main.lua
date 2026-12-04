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
        local found, gz = GetGroundZFor_3dCoord(x, y, z + 5.0, false)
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

RegisterCommand('time', function()
    local t = now()
    if not t then return end
    local tonight = 'No club party tonight.'
    for _, c in ipairs(Config.Arc1.clubs) do
        if IsPartyNight(c, t) or t.day == c.night then
            tonight = ('%s party tonight (20:00-04:00).'):format(c.club)
        end
    end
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
    -- tonight = the party running now, or the one starting this evening
    local pd = GmcTime.PartyDay(t) or (t.abs and t.hour >= GmcTime.PartyEnd and t.abs)
    local holiday = pd and GmcTime.HolidayOn(pd)
    if holiday then
        out.party = ('%s! Every club is partying tonight, 20:00-04:00.'):format(holiday)
    else
        for _, c in ipairs(Config.Arc1.clubs) do
            if IsPartyNight(c, t) or t.day == c.night then out.party = ('%s party tonight, 20:00-04:00.'):format(c.club) end
        end
    end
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
    SetBlipSprite(b, 226) SetBlipColour(b, 5) SetBlipRoute(b, route == true)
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
    if not state.bikeRegistered then
        showM0Blips(not needPatchMaker) -- bike shops on the map; route only once the Patch Maker is done
    end
    if needPatchMaker then
        target, label = patchMakerCoords(), 'Start here: the Patch Maker (call a cab: D-pad Up > Phone)'
    elseif state.ownClub or not state.bikeRegistered then
        return
    elseif state.joined and not state.testRideDone then
        target, label = DEACON.coords, ('The Test Ride: talk to ' .. DEACON.leader .. ' (%s)'):format(partyLabel(DEACON))
    end
    if not target then return end
    objectiveBlip = AddBlipForCoord(target.x, target.y, target.z)
    SetBlipSprite(objectiveBlip, 226)
    SetBlipColour(objectiveBlip, 5)
    SetBlipScale(objectiveBlip, 1.0)
    SetBlipRoute(objectiveBlip, true)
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
        if not state.bikeRegistered then
            lib.alertDialog({ header = 'Mission 0 - Getting a Ride', content = 'The clubs will not talk to you without a bike under you.\n\n' .. Z.intro, centered = true })
        end
    end
end)

local function beginStory()
    Wait(4000) -- let the spawn fade finish
    if not refreshState() then return end
    if not state.hasVest and not state.ownClub then
        showArc1Intro()
    elseif not state.bikeRegistered then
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
    refreshState()
    if wasDone then return end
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
        CreateThread(beginStory)
    end
end)

-- Club leaders (spawned only when you're nearby) ----------------------------

local function spawnLeader(i)
    local c = CLUBS[i]
    if not loadModel(c.model) then return end
    local z = groundZ(c.coords.x, c.coords.y, c.coords.z)
    local ped = CreatePed(4, c.model, c.coords.x, c.coords.y, z, c.coords.w, false, true)
    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskStartScenarioInPlace(ped, c.scenario, 0, true)
    SetModelAsNoLongerNeeded(c.model)

    local bike = nil
    if c.bike and loadModel(c.bike, 15000) then
        local p = GetOffsetFromEntityInWorldCoords(ped, 2.0, -1.0, 0.0)
        bike = CreateVehicle(c.bike, p.x, p.y, z + 0.5, c.coords.w + 90.0, false, false)
        SetVehicleOnGroundProperly(bike)
        SetVehicleDoorsLocked(bike, 2)
        FreezeEntityPosition(bike, true)
        SetModelAsNoLongerNeeded(c.bike)
    end

    -- the party: a few bikers hanging out, and their bikes
    local extras = {}
    for _, g in ipairs(A.partyCrowd) do
        if loadModel(g.model, 15000) then
            local p = GetOffsetFromEntityInWorldCoords(ped, g.offset.x, g.offset.y, 0.0)
            local e = CreatePed(4, g.model, p.x, p.y, groundZ(p.x, p.y, z), math.random(0, 359) + 0.0, false, true)
            SetEntityInvincible(e, true)
            SetBlockingOfNonTemporaryEvents(e, true)
            TaskStartScenarioInPlace(e, g.scenario, 0, true)
            SetModelAsNoLongerNeeded(g.model)
            extras[#extras + 1] = e
        end
    end
    -- holiday night: a major party - a bigger crowd and more bikes
    local pdNow = GmcTime.PartyDay(now())
    local holiday = pdNow and GmcTime.HolidayOn(pdNow)
    if holiday then
        local more = { `a_m_y_hippy_01`, `a_m_m_salton_01`, `a_f_y_hippie_01`, `a_m_m_salton_03`, `a_f_m_salton_01`, `a_m_y_salton_01`, `a_m_m_hillbilly_02`, `a_f_y_rurmeth_01` }
        local acts = { 'WORLD_HUMAN_PARTYING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_CHEERING' }
        for k = 1, 9 do
            local model = more[(k - 1) % #more + 1]
            if loadModel(model, 15000) then
                local ang = k * 40.0
                local p = GetOffsetFromEntityInWorldCoords(ped, math.cos(math.rad(ang)) * (5.0 + k % 3), math.sin(math.rad(ang)) * (5.0 + k % 3), 0.0)
                local e = CreatePed(4, model, p.x, p.y, groundZ(p.x, p.y, z), math.random(0, 359) + 0.0, false, true)
                SetEntityInvincible(e, true)
                SetBlockingOfNonTemporaryEvents(e, true)
                TaskStartScenarioInPlace(e, acts[k % #acts + 1], 0, true)
                SetModelAsNoLongerNeeded(model)
                extras[#extras + 1] = e
            end
        end
        for n, model in ipairs({ `daemon`, `zombiea`, `wolfsbane`, `nightblade` }) do
            if loadModel(model, 15000) then
                local p = GetOffsetFromEntityInWorldCoords(ped, 3.0 + n * 1.6, -3.5, 0.0)
                local v = CreateVehicle(model, p.x, p.y, z + 0.5, c.coords.w + 90.0, false, false)
                SetVehicleOnGroundProperly(v)
                SetVehicleDoorsLocked(v, 2)
                FreezeEntityPosition(v, true)
                SetModelAsNoLongerNeeded(model)
                extras[#extras + 1] = v
            end
        end
    end
    for n, model in ipairs(A.partyBikes) do
        if loadModel(model, 15000) then
            local p = GetOffsetFromEntityInWorldCoords(ped, -2.0 - n * 1.6, -2.0, 0.0)
            local v = CreateVehicle(model, p.x, p.y, z + 0.5, c.coords.w + 90.0, false, false)
            SetVehicleOnGroundProperly(v)
            SetVehicleDoorsLocked(v, 2)
            FreezeEntityPosition(v, true)
            SetModelAsNoLongerNeeded(model)
            extras[#extras + 1] = v
        end
    end
    leaders[i] = { ped = ped, bike = bike, extras = extras }
end

local function despawnLeader(i)
    local l = leaders[i]
    if not l then return end
    if DoesEntityExist(l.ped) then DeleteEntity(l.ped) end
    if l.bike and DoesEntityExist(l.bike) then DeleteEntity(l.bike) end
    for _, e in ipairs(l.extras or {}) do if DoesEntityExist(e) then DeleteEntity(e) end end
    leaders[i] = nil
end

-- Leaders only exist at their own club's party night (and when you're near)
CreateThread(function()
    while true do
        Wait(1000)
        local pos = GetEntityCoords(PlayerPedId())
        local t = now()
        for i, c in ipairs(CLUBS) do
            local dist = #(pos - c.coords.xyz)
            local party = IsPartyNight(c, t)
            if party and dist < 120.0 and not (leaders[i] and DoesEntityExist(leaders[i].ped)) then
                spawnLeader(i)
            elseif leaders[i] and (dist > 150.0 or not party) then
                despawnLeader(i)
            end
        end
    end
end)

-- The five clubhouses are always on the map, with their party night
local clubBlips = {}
updateClubBlips = function()
    for _, b in ipairs(clubBlips) do removeBlip(b) end
    clubBlips = {}
    local B = A.clubhouseBlip
    for i, c in ipairs(CLUBS) do
        local b = AddBlipForCoord(c.coords.x, c.coords.y, c.coords.z)
        SetBlipSprite(b, B.sprite)
        SetBlipColour(b, (state and state.visited and state.visited[c.id]) and 39 or B.colour)
        SetBlipScale(b, B.scale)
        SetBlipAsShortRange(b, false)
        nameBlip(b, ('%s clubhouse (party %s)'):format(c.club, partyLabel(c)))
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
            if not state.bikeRegistered then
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
    SetBlipRoute(mission.bikeBlip, true)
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
    SetBlipRoute(mission.pickupBlip, true)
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
                    SetBlipRoute(mission.returnBlip, true)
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
    if not state.bikeRegistered then
        say(c.leader, 'No bike, no business. Come back when you\'re riding something with papers.')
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
        say('Objective', ('%s knows your face now. Keep coming to their parties and doing business with them - when a club wants you, they\'ll reach out. Phone > Clubs shows where you stand.'):format(c.club), 'inform')
        updateObjective()
        return
    end

    if state.clubId == c.id then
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
                if DoesEntityExist(l.ped) and #(pos - GetEntityCoords(l.ped)) < 2.5 and not IsPedInAnyVehicle(ped, false) then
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
                if not reported[key] and IsPartyNight(c, t) and #(pos - c.coords.xyz) < 50.0 then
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
