-- SKID ROW + THE SHELTER (2026-12-06)
-- A homeless camp in Mission Row: tents, carts, a burning barrel, a dozen people living
-- there. A great place to sell (most of them are buying) - and a violent one: fights
-- break out, and somebody may come at you with a knife.
-- Next to it, the shelter: a free bed to sleep and rest (heals you, sobers you up). Fights
-- break out in there too - and whoever is fighting gets thrown out for the night.
local KEY = 51 -- Interact (A)
local camp = { ents = {}, peds = {} }
local campPed = {}          -- ped -> true (they buy drugs - see gmc_turf)
local dorm = nil            -- { ents, peds, bags, staff, playerBag }
local measuring = false

local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function ray(x1, y1, z1, x2, y2, z2)
    local h = StartExpensiveSynchronousShapeTestLosProbe(x1, y1, z1, x2, y2, z2, 1 + 16, PlayerPedId(), 0)
    local _, hit, pos, normal = GetShapeTestResult(h)
    return hit == true or hit == 1, pos, normal
end

local function ground(x, y, z)
    local ok, gz = GetGroundZFor_3dCoord(x, y, (z or 40.0) + 8.0, false)
    return ok, gz
end

-- ------------------------------------------------------------------ measuring the camp (once)
local function findDoor(x, y, gz)
    local best, bd
    for a = 0, 345, 15 do
        local r = math.rad(a)
        local hit, pos, n = ray(x, y, gz + 1.2, x + math.cos(r) * 28.0, y + math.sin(r) * 28.0, gz + 1.2)
        if hit and math.abs(n.z) < 0.3 then
            local d = flat(pos, vector3(x, y, gz))
            if d > 7.0 and (not bd or d < bd) then
                local dx, dy = pos.x + n.x * 0.9, pos.y + n.y * 0.9
                local ok, dz = ground(dx, dy, gz)
                if ok and math.abs(dz - gz) < 1.5 and not IsPointOnRoad(dx, dy, dz, 0) then
                    best, bd = { x = dx, y = dy, z = dz + 1.0, h = GetHeadingFromVector_2d(-n.x, -n.y) }, d
                end
            end
        end
    end
    return best
end

local function measure()
    measuring = true
    local Z = Config.Zone
    local s = Z.search
    local best, bestScore = nil, nil
    for x = s.x1, s.x2, 8.0 do
        for y = s.y1, s.y2, 8.0 do
            if GetNameOfZone(x, y, 30.0) == Z.code then
                local ok, gz = ground(x, y, 60.0)
                if ok and not IsPointOnRoad(x, y, gz, 0) and GetInteriorAtCoords(x, y, gz + 1.0) == 0 then
                    local node = GMC.roadNode(vector3(x, y, gz))
                    if node and math.abs(node.z - gz) < 4.0 then -- street level, not a rooftop
                        local good, open = true, 0
                        for a = 0, 315, 45 do
                            local r = math.rad(a)
                            local cx, cy = math.cos(r), math.sin(r)
                            for _, d in ipairs({ 4.0, 8.0 }) do
                                local ok2, z2 = ground(x + cx * d, y + cy * d, gz)
                                if not ok2 or math.abs(z2 - gz) > 0.6 or IsPointOnRoad(x + cx * d, y + cy * d, z2, 0) then good = false end
                            end
                            if not ray(x, y, gz + 1.0, x + cx * 9.0, y + cy * 9.0, gz + 1.0) then open = open + 1 end
                            if not good then break end
                        end
                        if good and open >= 7 then
                            local door = findDoor(x, y, gz)
                            if door then
                                local score = flat(door, vector3(x, y, gz)) + flat(vector3(x, y, gz), Z.centre) * 0.05
                                if not bestScore or score < bestScore then best, bestScore = { camp = { x = x, y = y, z = gz }, door = door }, score end
                            end
                        end
                    end
                end
            end
            Wait(0)
        end
    end
    if best then
        TriggerServerEvent('gmc_skidrow:measured', best.camp, best.door)
        print(('[gmc_skidrow] measured camp %.1f %.1f %.1f, door %.1f %.1f %.1f'):format(best.camp.x, best.camp.y, best.camp.z, best.door.x, best.door.y, best.door.z))
    else
        print('[gmc_skidrow] no open lot found yet (will try again closer in)')
    end
    measuring = false
end

-- ------------------------------------------------------------------ the camp
local SCEN = { 'WORLD_HUMAN_BUM_SLUMPED', 'WORLD_HUMAN_BUM_STANDING', 'WORLD_HUMAN_BUM_FREEWAY', 'WORLD_HUMAN_DRINKING',
    'WORLD_HUMAN_SMOKING_POT', 'WORLD_HUMAN_BUM_WASH', 'WORLD_HUMAN_STAND_IMPATIENT' }
local _, SKIDREL = AddRelationshipGroup('GMC_SKIDROW')

local function prop(model, x, y, z, h)
    if not GMC.loadModel(model) then return end
    local ok, gz = ground(x, y, z)
    if not ok or math.abs(gz - z) > 1.0 or IsPointOnRoad(x, y, gz, 0) then return end
    local o = CreateObject(model, x, y, gz, false, false, false)
    SetEntityHeading(o, h)
    PlaceObjectOnGroundProperly(o)
    FreezeEntityPosition(o, true)
    SetModelAsNoLongerNeeded(model)
    camp.ents[#camp.ents + 1] = o
    return o
end

local function tramp(x, y, z, h, scenario)
    local m = Config.Tramps[math.random(#Config.Tramps)]
    if not GMC.loadModel(m) then return end
    local ok, gz = ground(x, y, z)
    if not ok then return end
    local ped = CreatePed(4, m, x, y, gz, h, false, true)
    SetModelAsNoLongerNeeded(m)
    SetPedRelationshipGroupHash(ped, SKIDREL)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 46, true)
    if scenario then TaskStartScenarioInPlace(ped, scenario, 0, true) end
    campPed[ped] = true
    camp.peds[#camp.peds + 1] = ped
    return ped
end

local function buildCamp(s)
    local c = s.camp
    local cx, cy, cz = c.x, c.y, c.z
    local function at(ang, r) local a = math.rad(ang) return cx + math.cos(a) * r, cy + math.sin(a) * r end
    local tents = { `prop_skid_tent_01`, `prop_skid_tent_01b`, `prop_skid_tent_03` }
    for k = 0, 5 do
        local x, y = at(k * 60 + 15, 7.0 + (k % 2) * 1.5)
        prop(tents[k % 3 + 1], x, y, cz, GetHeadingFromVector_2d(cx - x, cy - y))
    end
    for k, m in ipairs({ `prop_skid_sleepbag_1`, `prop_skid_box_01`, `prop_rub_cardpile_01`, `prop_skid_trolley_1`, `prop_rub_trolley01a`,
        `prop_rub_couch01`, `prop_skid_chair_01`, `prop_hobo_seat_01`, `prop_skid_sleepbag_1`, `prop_beggers_sign_01` }) do
        local x, y = at(k * 36 + 40, 3.5 + (k % 3) * 1.2)
        prop(m, x, y, cz, math.random(0, 359) + 0.0)
    end
    -- the burning barrel in the middle
    local barrel = prop(`prop_barrel_03a`, cx, cy, cz, 0.0)
    if barrel then
        RequestNamedPtfxAsset('core')
        for _ = 1, 50 do if HasNamedPtfxAssetLoaded('core') then break end Wait(20) end
        UseParticleFxAssetNextCall('core')
        camp.fire = StartParticleFxLoopedAtCoord('ent_amb_barrel_fire', cx, cy, cz + 0.85, 0.0, 0.0, 0.0, 0.8, false, false, false, false)
    end
    for k = 1, Config.CampPeople do
        local x, y = at(k * (360 / Config.CampPeople) + math.random(-10, 10), 2.5 + math.random() * 7.0)
        local ped = tramp(x, y, cz, GetHeadingFromVector_2d(cx - x, cy - y), k % 4 ~= 0 and SCEN[(k % #SCEN) + 1] or nil)
        if ped and k % 4 == 0 then TaskWanderInArea(ped, cx, cy, cz, 12.0, 3.0, 5.0) end
    end
    camp.built = true
    print(('[gmc_skidrow] camp built: %d props, %d people'):format(#camp.ents, #camp.peds))
end

local function teardownCamp()
    for _, e in ipairs(camp.ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    for _, p in ipairs(camp.peds) do if DoesEntityExist(p) then DeleteEntity(p) end campPed[p] = nil end
    if camp.fire then StopParticleFxLooped(camp.fire, false) end
    camp = { ents = {}, peds = {} }
end

exports('IsCampPed', function(ped) return campPed[ped] == true end)

local function aliveCampPeds()
    local out = {}
    for _, p in ipairs(camp.peds) do if DoesEntityExist(p) and not IsPedDeadOrDying(p, true) then out[#out + 1] = p end end
    return out
end

-- trouble in the camp
local function campFight()
    local list = aliveCampPeds()
    if #list < 2 then return end
    local a, b = list[math.random(#list)], list[math.random(#list)]
    if a == b then return end
    ClearPedTasks(a) ClearPedTasks(b)
    if math.random() < 0.35 then GiveWeaponToPed(a, `WEAPON_KNIFE`, 1, false, true) end
    TaskCombatPed(a, b, 0, 16)
    TaskCombatPed(b, a, 0, 16)
    PlayAmbientSpeech1(a, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
    GMC.notify('Skid Row', 'A fight broke out by the tents.', 'warning', 5000)
    SetTimeout(25000, function()
        for _, p in ipairs({ a, b }) do
            if DoesEntityExist(p) and not IsPedDeadOrDying(p, true) then ClearPedTasks(p) TaskWanderInArea(p, GetEntityCoords(p).x, GetEntityCoords(p).y, GetEntityCoords(p).z, 10.0, 3.0, 5.0) end
        end
    end)
end

local function mugger()
    local list = aliveCampPeds()
    if #list == 0 then return end
    local m = list[math.random(#list)]
    local me = PlayerPedId()
    ClearPedTasks(m)
    GiveWeaponToPed(m, `WEAPON_KNIFE`, 1, false, true)
    TaskGoToEntity(m, me, 20000, 1.6, 2.0, 0, 0)
    local t = GetGameTimer()
    while GetGameTimer() - t < 20000 and DoesEntityExist(m) and not IsPedDeadOrDying(m, true) and #(GetEntityCoords(m) - GetEntityCoords(me)) > 2.2 do
        if IsPlayerFreeAiming(PlayerId()) then
            TaskSmartFleePed(m, me, 60.0, 15000, false, false)
            GMC.notify('Skid Row', 'He saw your gun and backed off.', 'inform', 4000)
            return
        end
        Wait(250)
    end
    if not DoesEntityExist(m) or IsPedDeadOrDying(m, true) or #(GetEntityCoords(m) - GetEntityCoords(me)) > 2.2 then return end
    TaskTurnPedToFaceEntity(m, me, 1000)
    PlayAmbientSpeech1(m, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
    local pick = GMC.choose('A man with a knife', {
        { label = 'Give him $20', value = 'pay' },
        { label = '"Back off."', value = 'warn' },
        { label = 'Hit him first', value = 'hit' },
    }, '"Gimme what you got. Now. Don\'t make me cut you."')
    if pick == 'pay' then
        local ok = lib.callback.await('gmc_skidrow:pay', false, 20)
        if ok then
            GMC.notify('Skid Row', 'He snatches the money and walks off.', 'inform', 4000)
            TaskWanderInArea(m, GetEntityCoords(m).x, GetEntityCoords(m).y, GetEntityCoords(m).z, 10.0, 3.0, 5.0)
            return
        end
        GMC.notify('Skid Row', '"You ain\'t got $20? Then I\'ll take it out of you."', 'error', 4000)
    elseif pick == 'warn' and math.random() < 0.5 then
        GMC.notify('Skid Row', 'He looks at you a long second... and walks away.', 'inform', 4000)
        TaskWanderInArea(m, GetEntityCoords(m).x, GetEntityCoords(m).y, GetEntityCoords(m).z, 10.0, 3.0, 5.0)
        return
    end
    TaskCombatPed(m, me, 0, 16)
end

local function begging()
    local list = aliveCampPeds()
    if #list == 0 then return end
    local b = list[math.random(#list)]
    local me = PlayerPedId()
    ClearPedTasks(b)
    TaskGoToEntity(b, me, 15000, 1.8, 1.2, 0, 0)
    local t = GetGameTimer()
    while GetGameTimer() - t < 15000 and DoesEntityExist(b) and #(GetEntityCoords(b) - GetEntityCoords(me)) > 2.4 do Wait(250) end
    if not DoesEntityExist(b) or #(GetEntityCoords(b) - GetEntityCoords(me)) > 2.4 then return end
    local pick = GMC.choose('Somebody from the camp', {
        { label = 'Give him $5', value = 'give' },
        { label = '"Not today."', value = 'no' },
    }, '"Hey... hey man. You got a couple dollars? Anything. I ain\'t ate since yesterday."')
    if pick == 'give' and lib.callback.await('gmc_skidrow:pay', false, 5) then
        GMC.notify('Skid Row', '"God bless you, man. I won\'t forget it."', 'success', 4000)
    end
    TaskWanderInArea(b, GetEntityCoords(b).x, GetEntityCoords(b).y, GetEntityCoords(b).z, 10.0, 3.0, 5.0)
end

-- ------------------------------------------------------------------ the shelter
local function fadeTo(x, y, z, h)
    DoScreenFadeOut(600)
    while not IsScreenFadedOut() do Wait(10) end
    RequestCollisionAtCoord(x, y, z)
    SetEntityCoords(PlayerPedId(), x, y, z, false, false, false, false)
    if h then SetEntityHeading(PlayerPedId(), h) end
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(PlayerPedId()) and GetGameTimer() - t < 4000 do Wait(10) end
    Wait(400)
    DoScreenFadeIn(600)
end

local function teardownDorm()
    if not dorm then return end
    for _, e in ipairs(dorm.ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    for _, p in ipairs(dorm.peds) do if DoesEntityExist(p) then DeleteEntity(p) end end
    if dorm.staff and DoesEntityExist(dorm.staff) then DeleteEntity(dorm.staff) end
    dorm = nil
end

local function buildDorm()
    local E = Config.Dorm.enter
    dorm = { ents = {}, peds = {}, bags = {}, nextFight = GetGameTimer() + math.random(Config.FightEvery[1], Config.FightEvery[2]) * 1000 }
    -- floor spots with room for a bedroll (measured with rays, not placed by hand)
    local found = {}
    for dx = -6.0, 6.0, 1.0 do
        for dy = -6.0, 6.0, 1.0 do
            local x, y = E.x + dx, E.y + dy
            local hit, pos = ray(x, y, E.z + 0.8, x, y, E.z - 2.0)
            if hit and math.abs(pos.z - (E.z - 1.0)) < 0.7 and flat(pos, E) > 2.0 then
                local fz = pos.z
                local roomy = true
                for _, d in ipairs({ { 1.1, 0 }, { -1.1, 0 }, { 0, 0.6 }, { 0, -0.6 } }) do
                    if ray(x, y, fz + 0.35, x + d[1], y + d[2], fz + 0.35) then roomy = false break end
                end
                local spaced = true
                for _, f in ipairs(found) do if flat(f, pos) < 1.6 then spaced = false break end end
                if roomy and spaced then found[#found + 1] = pos end
            end
        end
    end
    GMC.loadModel(`prop_skid_sleepbag_1`)
    for k = 1, math.min(6, #found) do
        local f = found[k]
        local o = CreateObject(`prop_skid_sleepbag_1`, f.x, f.y, f.z, false, false, false)
        SetEntityHeading(o, 0.0)
        PlaceObjectOnGroundProperly(o)
        FreezeEntityPosition(o, true)
        dorm.ents[#dorm.ents + 1] = o
        dorm.bags[#dorm.bags + 1] = { pos = f, taken = false }
    end
    -- people already in for the night
    for k = 1, math.min(#dorm.bags - 1, 4) do
        local bag = dorm.bags[k]
        local m = Config.Tramps[math.random(#Config.Tramps)]
        if GMC.loadModel(m) then
            local p = CreatePed(4, m, bag.pos.x, bag.pos.y, bag.pos.z, math.random(0, 359) + 0.0, false, true)
            SetModelAsNoLongerNeeded(m)
            SetPedRelationshipGroupHash(p, SKIDREL)
            TaskStartScenarioInPlace(p, k % 2 == 0 and 'WORLD_HUMAN_BUM_SLUMPED' or 'WORLD_HUMAN_BUM_STANDING', 0, true)
            dorm.peds[#dorm.peds + 1] = p
            bag.taken = true
        end
    end
    -- security by the door
    if GMC.loadModel(Config.Staff) then
        local p = GetOffsetFromEntityInWorldCoords(PlayerPedId(), 1.2, 0.8, 0.0)
        dorm.staff = CreatePed(4, Config.Staff, p.x, p.y, E.z - 1.0, E.w + 180.0, false, true)
        SetBlockingOfNonTemporaryEvents(dorm.staff, true)
        SetEntityInvincible(dorm.staff, true)
        TaskStartScenarioInPlace(dorm.staff, 'WORLD_HUMAN_GUARD_STAND', 0, true)
    end
    print(('[gmc_skidrow] shelter: %d bedrolls, %d people'):format(#dorm.bags, #dorm.peds))
end

local function enterShelter()
    local ok, msg = lib.callback.await('gmc_skidrow:enter', false)
    if not ok then GMC.notify('Shelter', msg or 'Not now.', 'error', 6000) return end
    local E = Config.Dorm.enter
    fadeTo(E.x, E.y, E.z, E.w)
    buildDorm()
    GMC.notify('Shelter', '"Beds are first come, first served. No fighting, no using, no stealing. You fight, you\'re out for the night."', 'inform', 10000)
end

local function leaveShelter(kicked)
    local s = GlobalState.gmcSkidRow
    if kicked then lib.callback.await('gmc_skidrow:kickOut', false) else lib.callback.await('gmc_skidrow:leave', false) end
    teardownDorm()
    if s then fadeTo(s.door.x, s.door.y, s.door.z, (s.door.h + 180.0) % 360.0) end
end

local function sleep(bag)
    local me = PlayerPedId()
    bag.taken = true
    SetEntityCoords(me, bag.pos.x, bag.pos.y, bag.pos.z, false, false, false, false)
    TaskStartScenarioInPlace(me, 'WORLD_HUMAN_BUM_SLUMPED', 0, true)
    Wait(1500)
    DoScreenFadeOut(1500)
    while not IsScreenFadedOut() do Wait(10) end
    local t0 = GetGameTimer()
    while GetGameTimer() - t0 < Config.Rest.seconds * 1000 do
        SetTextFont(4) SetTextScale(0.0, 0.6) SetTextCentre(true) SetTextOutline()
        BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName('Sleeping...') EndTextCommandDisplayText(0.5, 0.45)
        Wait(0)
    end
    -- rested: healed, sober, steady
    SetEntityHealth(me, GetEntityMaxHealth(me))
    ClearTimecycleModifier()
    StopGameplayCamShaking(true)
    ResetPedMovementClipset(me, 0.0)
    SetPedIsDrunk(me, false)
    RestorePlayerStamina(PlayerId(), 1.0)
    ClearPedTasks(me)
    DoScreenFadeIn(1500)
    GMC.notify('Shelter', 'You slept a few hours. You wake up rested - and your shoes are still on your feet.', 'success', 8000)
    bag.taken = false
end

-- a fight in the dorm: whoever fights is out
local function dormFight()
    local list = {}
    for _, p in ipairs(dorm.peds) do if DoesEntityExist(p) and not IsPedDeadOrDying(p, true) then list[#list + 1] = p end end
    if #list == 0 then return end
    local me = PlayerPedId()
    local a = list[math.random(#list)]
    local staff = dorm.staff
    local function throwOut(peds, msg)
        if staff and DoesEntityExist(staff) then
            ClearPedTasks(staff)
            PlayAmbientSpeech1(staff, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
        end
        GMC.notify('Shelter', msg, 'warning', 7000)
        local E = Config.Dorm.enter
        for _, p in ipairs(peds) do
            if DoesEntityExist(p) then
                ClearPedTasks(p)
                TaskGoStraightToCoord(p, E.x, E.y, E.z, 1.4, 8000, 0.0, 0.5)
                SetTimeout(7000, function() if DoesEntityExist(p) then DeleteEntity(p) end end)
            end
        end
    end
    if #list >= 2 and math.random() < 0.7 then
        -- two of them go at it
        local b = list[math.random(#list)]
        if a == b then return end
        ClearPedTasks(a) ClearPedTasks(b)
        TaskCombatPed(a, b, 0, 16)
        TaskCombatPed(b, a, 0, 16)
        PlayAmbientSpeech1(a, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
        GMC.notify('Shelter', '"That\'s MY spot!" Two guys are swinging at each other.', 'warning', 5000)
        Wait(7000)
        throwOut({ a, b }, 'Security: "Both of you - OUT! Don\'t come back tonight."')
        return
    end
    -- one comes at you
    ClearPedTasks(a)
    PlayAmbientSpeech1(a, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
    GMC.notify('Shelter', '"You looking at me? You took my stuff!" He comes at you. Hit back and security throws you out too.', 'error', 7000)
    ClearEntityLastDamageEntity(a)
    TaskCombatPed(a, me, 0, 16)
    local t = GetGameTimer()
    local hitBack = false
    while GetGameTimer() - t < 8000 do
        if DoesEntityExist(a) and HasEntityBeenDamagedByEntity(a, me, true) then hitBack = true break end
        Wait(100)
    end
    if hitBack then
        throwOut({ a }, 'Security: "I don\'t care who started it. Both of you - OUT!"')
        Wait(1500)
        leaveShelter(true)
        GMC.notify('Shelter', 'You got thrown out for fighting. No bed for you tonight.', 'error', 8000)
    else
        throwOut({ a }, 'You kept your hands down. Security drags him out by the collar.')
    end
end

-- ------------------------------------------------------------------ main loop
CreateThread(function()
    local blipCamp, blipDoor = nil, nil
    local shown = nil
    local nextEvent = 0
    while true do
        local sleepMs = 1000
        local me = PlayerPedId()
        local p = GetEntityCoords(me)
        local s = GlobalState.gmcSkidRow
        local prompt = nil
        -- measure the camp the first time somebody's close enough for the map to be loaded
        if not s and not measuring and flat(p, Config.Zone.centre) < 160.0 and GetInteriorFromEntity(me) == 0 then
            CreateThread(measure)
        end
        if s then
            local c = vector3(s.camp.x, s.camp.y, s.camp.z)
            local door = vector3(s.door.x, s.door.y, s.door.z)
            if not blipCamp then
                blipCamp = AddBlipForCoord(c.x, c.y, c.z)
                SetBlipSprite(blipCamp, 51) SetBlipColour(blipCamp, 1) SetBlipScale(blipCamp, 0.8) SetBlipAsShortRange(blipCamp, true)
                BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Skid Row') EndTextCommandSetBlipName(blipCamp)
                blipDoor = AddBlipForCoord(door.x, door.y, door.z)
                SetBlipSprite(blipDoor, 40) SetBlipColour(blipDoor, 0) SetBlipScale(blipDoor, 0.8) SetBlipAsShortRange(blipDoor, true)
                BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Shelter (free bed)') EndTextCommandSetBlipName(blipDoor)
            end
            local dCamp = flat(p, c)
            if not dorm then
                if dCamp < 130.0 and not camp.built then buildCamp(s)
                elseif dCamp > 200.0 and camp.built then teardownCamp() end
                -- trouble in the camp while you're in it
                if camp.built and dCamp < 35.0 and GetGameTimer() > nextEvent and not GMC.isMenuOpen() then
                    if nextEvent > 0 then
                        local r = math.random()
                        if r < 0.45 then campFight() elseif r < 0.75 then CreateThread(mugger) else CreateThread(begging) end
                    end
                    nextEvent = GetGameTimer() + math.random(Config.CampEventEvery[1], Config.CampEventEvery[2]) * 1000
                end
                if #(p - door) < 1.8 and not IsPedInAnyVehicle(me, false) then
                    sleepMs = 0
                    prompt = '[E] Go into the shelter (free bed)'
                    if IsControlJustReleased(0, KEY) then GMC.prompt(nil) shown = nil enterShelter() end
                elseif dCamp < 60.0 then sleepMs = 250 end
            end
        end
        if dorm then
            sleepMs = 0
            local E = Config.Dorm.enter
            -- you start a fight: you're out
            for _, ped in ipairs(dorm.peds) do
                if DoesEntityExist(ped) and HasEntityBeenDamagedByEntity(ped, me, true) and not dorm.fighting then
                    ClearEntityLastDamageEntity(ped)
                    GMC.notify('Shelter', 'Security: "No fighting in here. OUT."', 'error', 7000)
                    leaveShelter(true)
                    break
                end
            end
            if dorm then
                if flat(p, E) < 1.5 then
                    prompt = '[E] Leave the shelter'
                    if IsControlJustReleased(0, KEY) then GMC.prompt(nil) shown = nil leaveShelter(false) end
                else
                    for _, bag in ipairs(dorm.bags) do
                        if not bag.taken and flat(p, bag.pos) < 1.3 then
                            prompt = '[E] Lie down and sleep'
                            if IsControlJustReleased(0, KEY) then GMC.prompt(nil) shown = nil sleep(bag) end
                            break
                        end
                    end
                end
                if dorm and GetGameTimer() > dorm.nextFight and not GMC.isMenuOpen() then
                    dorm.nextFight = GetGameTimer() + math.random(Config.FightEvery[1], Config.FightEvery[2]) * 1000
                    dorm.fighting = true
                    dormFight()
                    if dorm then dorm.fighting = false end
                end
            end
        end
        if prompt then
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleepMs)
    end
end)

AddEventHandler('onResourceStop', function(r)
    if r ~= GetCurrentResourceName() then return end
    GMC.prompt(nil)
    teardownCamp()
    if dorm then
        teardownDorm()
        local s = GlobalState.gmcSkidRow
        if s then SetEntityCoords(PlayerPedId(), s.door.x, s.door.y, s.door.z, false, false, false, false) end
    end
end)
