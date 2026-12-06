-- CHOP SHOP (2026-12-06, user: "a chop shop in the city where I can take my stolen cars and
-- get paid for them, or register them"). Drive a stolen ride into the yard on Elysian Island:
-- the crew strips it for dirty money, or sells you papers (clean plate + registration).
local KEY = 51
local scene = { ents = {}, peds = {} }
local blip = nil
local measuring, triedAt = false, nil

local function setBlip(s)
    if blip then RemoveBlip(blip) end
    local c = s and vector3(s.lot.x, s.lot.y, s.lot.z) or Config.Zone.centre
    blip = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(blip, 446) SetBlipColour(blip, s and 1 or 4) SetBlipScale(blip, 0.8) SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(s and 'Chop Shop' or 'Chop Shop (somewhere on Elysian Island)')
    EndTextCommandSetBlipName(blip)
end
CreateThread(function() Wait(3000) setBlip(GlobalState.gmcChopShop) end)
AddStateBagChangeHandler('gmcChopShop', 'global', function(_, _, v) SetTimeout(200, function() setBlip(v) end) end)

local function prop(m, x, y, z, h)
    if not GMC.loadModel(m) then return end
    local o = CreateObject(m, x, y, z, false, false, false)
    SetEntityHeading(o, h)
    PlaceObjectOnGroundProperly(o)
    FreezeEntityPosition(o, true)
    SetModelAsNoLongerNeeded(m)
    scene.ents[#scene.ents + 1] = o
end

local function build(s)
    local l, d = s.lot, s.door
    -- along the wall: the shop's gear; the middle of the yard stays open for the car
    local wx, wy = d.x - l.x, d.y - l.y
    local len = math.sqrt(wx * wx + wy * wy)
    wx, wy = wx / len, wy / len
    local sx, sy = -wy, wx -- along the wall
    local function wall(off, back) return d.x - wx * (back or 1.2) + sx * off, d.y - wy * (back or 1.2) + sy * off end
    local gear = { `prop_tool_bench02`, `prop_toolchest_05`, `prop_engine_hoist`, `prop_compressor_03`, `prop_worklight_03b` }
    for k, m in ipairs(gear) do
        local x, y = wall((k - 3) * 2.6)
        prop(m, x, y, l.z, GetHeadingFromVector_2d(-wx, -wy))
    end
    -- parts piled off to the sides
    local junk = { `prop_car_engine_01`, `prop_rub_tyre_01`, `prop_rub_tyre_01`, `prop_rub_carpart_02`, `prop_rub_carpart_03`, `prop_rub_wheel_01`, `prop_carcreeper` }
    for k, m in ipairs(junk) do
        local side = k % 2 == 0 and 1 or -1
        local x, y = l.x + sx * side * (5.5 + k % 3), l.y + sy * side * (5.5 + k % 3)
        prop(m, x + wx * (k % 3), y + wy * (k % 3), l.z, math.random(0, 359) + 0.0)
    end
    -- the crew
    local crew = { { `g_m_m_chicold_01`, 'WORLD_HUMAN_SMOKING', 0.0 }, { `s_m_y_xmech_02`, 'WORLD_HUMAN_WELDING', 3.5 }, { `s_m_y_xmech_01`, 'WORLD_HUMAN_VEHICLE_MECHANIC', -3.5 } }
    for _, c in ipairs(crew) do
        if GMC.loadModel(c[1]) then
            local x, y = wall(c[3], 2.4)
            local ok, gz = GetGroundZFor_3dCoord(x, y, l.z + 5.0, false)
            local p = CreatePed(4, c[1], x, y, ok and gz or l.z, GetHeadingFromVector_2d(-wx, -wy), false, true)
            SetModelAsNoLongerNeeded(c[1])
            SetBlockingOfNonTemporaryEvents(p, true)
            SetEntityInvincible(p, true)
            TaskStartScenarioInPlace(p, c[2], 0, true)
            scene.peds[#scene.peds + 1] = p
        end
    end
    scene.built = true
    print(('[gmc_chopshop] yard built: %d props, %d crew'):format(#scene.ents, #scene.peds))
end

local function teardown()
    for _, e in ipairs(scene.ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    for _, p in ipairs(scene.peds) do if DoesEntityExist(p) then DeleteEntity(p) end end
    scene = { ents = {}, peds = {} }
end

local function deal(veh)
    if GetPlayerWantedLevel(PlayerId()) > 0 then
        GMC.notify('Chop Shop', '"Are you STUPID? You brought the cops to my yard? Get out of here and lose them first!"', 'error', 8000)
        return
    end
    local netId = NetworkGetNetworkIdFromEntity(veh)
    local class = GetVehicleClass(veh)
    local ok, q = lib.callback.await('gmc_chopshop:quote', false, netId, class)
    if not ok then GMC.notify('Chop Shop', q or 'Not now.', 'error', 7000) return end
    local rows = {}
    if q.left > 0 then
        rows[#rows + 1] = { label = ('Chop it - about $%d dirty money'):format(q.value), value = 'chop', description = 'They strip it for parts. Wrecked cars pay less. The car is gone.' }
    else
        rows[#rows + 1] = { label = 'Chop it (yard is full today)', value = 'full' }
    end
    rows[#rows + 1] = { label = ('Get papers - $%d'):format(q.papers), value = 'papers',
        description = q.docs and 'Your forgery shop does the paperwork - 75% off. New plate, and it\'s registered to you.' or 'New plate, and it\'s registered to you. It goes in your garages like any ride you own.' }
    rows[#rows + 1] = { label = 'Never mind', value = nil }
    local pick = GMC.choose('Chop Shop', rows, '"Nice ride. Where\'d you get it? ...Never mind, don\'t tell me. What do you want done?"')
    if pick == 'full' then GMC.notify('Chop Shop', '"Yard\'s full today. Come back tomorrow."', 'error') return end
    if pick == 'chop' then
        local okC, pay = lib.callback.await('gmc_chopshop:chop', false, netId, class)
        if not okC then GMC.notify('Chop Shop', pay or 'Not now.', 'error', 7000) return end
        Wait(2500)
        DoScreenFadeOut(800) while not IsScreenFadedOut() do Wait(0) end
        Wait(1500)
        DoScreenFadeIn(800)
        GMC.notify('Chop Shop', ('Twenty minutes and it\'s gone - doors, wheels, engine, all of it. $%d dirty money.'):format(pay), 'success', 9000)
    elseif pick == 'papers' then
        local props = lib.getVehicleProperties(veh)
        if not props then return end
        local okP, plate, fee = lib.callback.await('gmc_chopshop:papers', false, netId, class, props)
        if not okP then GMC.notify('Chop Shop', plate or 'Not now.', 'error', 7000) return end
        GMC.notify('Chop Shop', ('"Done. Plate %s, and the papers say it\'s been yours for years." ($%d) It\'s in your Rides / Valet apps now.'):format(plate, fee), 'success', 10000)
    end
end

CreateThread(function()
    local shown = nil
    while true do
        local sleep = 1000
        local me = PlayerPedId()
        local pos = GetEntityCoords(me)
        local s = GlobalState.gmcChopShop
        local prompt = nil
        if not s then
            -- measure the yard the first time somebody's on Elysian Island
            if not measuring and GetNameOfZone(pos.x, pos.y, pos.z) == Config.Zone.code and (not triedAt or #(triedAt - pos) > 120.0) then
                measuring, triedAt = true, pos
                CreateThread(function()
                    local avoid = {}
                    for _, d in pairs(GlobalState.gmcPlaceDoors or {}) do avoid[#avoid + 1] = vector3(d.x, d.y, d.z) end
                    local r = GMC.findLot({ zone = Config.Zone.code, box = Config.Zone.box, near = pos, radius = 140.0, vehicle = true, avoid = avoid })
                    if r then
                        TriggerServerEvent('gmc_chopshop:measured', { x = r.lot.x, y = r.lot.y, z = r.lot.z }, { x = r.door.x, y = r.door.y, z = r.door.z, h = r.door.w })
                    else
                        print(('[gmc_chopshop] no good yard near %.0f %.0f yet'):format(pos.x, pos.y))
                    end
                    measuring = false
                end)
            end
        else
            local l = vector3(s.lot.x, s.lot.y, s.lot.z)
            local d = #(pos - l)
            if d < 150.0 and not scene.built then build(s) elseif d > 220.0 and scene.built then teardown() end
            if d < Config.Radius then
                sleep = 0
                local veh = GetVehiclePedIsIn(me, false)
                if veh ~= 0 and GetPedInVehicleSeat(veh, -1) == me then
                    if GetEntitySpeed(veh) < 1.0 then
                        prompt = '[E] Talk to the chop shop'
                        if IsControlJustReleased(0, KEY) and not GMC.isMenuOpen() then GMC.prompt(nil) shown = nil deal(veh) end
                    else
                        prompt = 'Chop Shop - stop in the yard'
                    end
                else
                    prompt = 'Chop Shop - drive a ride in here to chop it or get papers'
                end
            elseif d < 60.0 then sleep = 250 end
        end
        if prompt ~= shown then GMC.prompt(prompt) shown = prompt end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(r)
    if r ~= GetCurrentResourceName() then return end
    GMC.prompt(nil)
    teardown()
    if blip then RemoveBlip(blip) end
end)
