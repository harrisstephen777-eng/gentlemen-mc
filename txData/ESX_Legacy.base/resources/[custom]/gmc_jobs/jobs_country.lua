-- ===========================================================================
-- LUMBERJACK, MINER, FARMER, HUNTER, HELICOPTER PILOT (2026-12-05)
-- Work sites come from Config.WorkAreas: a random road spot inside a measured
-- box, kept only if the game says it really is in that area (GetNameOfZone).
-- ===========================================================================
local A = function() return JOBS_API end
local CUR = nil -- the active site, for the marker drawing thread

local function findSpot(key)
    local area = Config.WorkAreas[key]
    for _ = 1, 40 do
        local b = area.boxes[math.random(#area.boxes)]
        local x = b[1] + math.random() * (b[2] - b[1])
        local y = b[3] + math.random() * (b[4] - b[3])
        local untilT = GetGameTimer() + 1500
        while not AreNodesLoadedForArea(x - 150.0, y - 150.0, x + 150.0, y + 150.0) and GetGameTimer() < untilT do
            RequestPathNodesInAreaThisFrame(x - 150.0, y - 150.0, x + 150.0, y + 150.0)
            Wait(0)
        end
        local ok, node = GetClosestVehicleNode(x + 0.0, y + 0.0, 100.0, 1, 3.0, 0)
        if ok and node and #(vector2(node.x, node.y) - vector2(x, y)) < 400.0 then
            if area.zones[GetNameOfZone(node.x + 0.0, node.y + 0.0, node.z + 0.0)] then return node end
        end
    end
    return nil
end

local function groundAt(x, y, zHint)
    local ok, z = GetGroundZFor_3dCoord(x + 0.0, y + 0.0, zHint + 60.0, false)
    if ok then return vector3(x, y, z) end
    return nil
end

local function placeAround(center, n, rMin, rMax)
    local out = {}
    for _ = 1, n * 6 do
        if #out >= n then break end
        local a = math.random() * 2 * math.pi
        local r = rMin + math.random() * (rMax - rMin)
        local g = groundAt(center.x + math.cos(a) * r, center.y + math.sin(a) * r, center.z)
        if g and math.abs(g.z - center.z) < 25.0 and not TestVerticalProbeAgainstAllWater(g.x, g.y, g.z + 2.0, 0) then
            local spaced = true
            for _, o in ipairs(out) do if #(o - g) < 7.0 then spaced = false end end
            if spaced then out[#out + 1] = g end
        end
    end
    return out
end

local function del(e) if e and DoesEntityExist(e) then SetEntityAsMissionEntity(e, true, true) if IsEntityAVehicle(e) then DeleteVehicle(e) else DeleteEntity(e) end end end

local function clearSite(c)
    if not c then return end
    for _, t in ipairs(c.things or {}) do del(t.ent) GMC.removeBlip(t.blip) end
    GMC.removeBlip(c.areaBlip)
    if CUR == c then CUR = nil end
end

-- pick a site, tell the server, mark it
local function newSite(shift, key, label)
    clearSite(shift.c)
    local spot = findSpot(key)
    if not spot then
        shift.c = { retryAt = GetGameTimer() + 10000 }
        GMC.notify(shift.job.label, 'Couldn\'t find work out there just now. Trying again...', 'error')
        return
    end
    lib.callback.await('gmc_jobs:siteSet', false, spot)
    shift.c = { site = spot, things = {}, stage = 'travel' }
    CUR = shift.c
    A().setTarget(spot, label)
    GMC.notify(shift.job.label, ('Your next %s is on the map.'):format(label:lower()), 'inform')
end

-- props to work (trees, rocks)
local function spawnProps(c, model, n)
    if not GMC.loadModel(model) then return end
    for _, g in ipairs(placeAround(c.site, n, 12.0, 45.0)) do
        local o = CreateObject(model, g.x, g.y, g.z, false, false, false)
        PlaceObjectOnGroundProperly(o)
        FreezeEntityPosition(o, true)
        SetEntityAsMissionEntity(o, true, true)
        local b = AddBlipForEntity(o)
        SetBlipSprite(b, 1) SetBlipColour(b, 2) SetBlipScale(b, 0.6)
        BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Work here') EndTextCommandSetBlipName(b)
        c.things[#c.things + 1] = { ent = o, blip = b }
    end
    SetModelAsNoLongerNeeded(model)
    c.stage = 'work'
    A().clearTarget()
end

local function propJob(key, label, model, actionText, scenario, ms)
    return {
        start = function(shift) lib.callback.await('gmc_jobs:gear', false) end,
        next = function(shift) newSite(shift, key, label) end,
        tick = function(shift, p, ped, inVeh, driving)
            local c = shift.c
            if not c then return end
            if c.retryAt then if GetGameTimer() > c.retryAt then A().next() end return end
            if c.stage == 'travel' and #(p - c.site) < 120.0 then spawnProps(c, model, shift.job.perSite) return end
            if c.stage ~= 'work' or inVeh then return end
            for i, t in ipairs(c.things) do
                if t.ent and DoesEntityExist(t.ent) and #(p - GetEntityCoords(t.ent)) < 3.5 then
                    return ('[G] %s'):format(actionText), function()
                        TaskTurnPedToFaceEntity(PlayerPedId(), t.ent, 700)
                        Wait(700)
                        if not A().progress(ms, actionText .. '...', scenario) then return end
                        local ok, amount, done, extra = lib.callback.await('gmc_jobs:siteWork', false)
                        if not ok then GMC.notify(shift.job.label, 'Easy - catch your breath first.', 'error') return end
                        del(t.ent) GMC.removeBlip(t.blip)
                        t.ent, t.blip = nil, nil
                        GMC.notify(shift.job.label, extra == 'gold' and ('There\'s GOLD in it! +$%d.'):format(amount) or ('+$%d.'):format(amount), 'success')
                        local left = 0
                        for _, o in ipairs(c.things) do if o.ent then left = left + 1 end end
                        if done or left == 0 then A().next() end
                    end
                end
            end
        end,
        stop = function(shift) clearSite(shift.c) shift.c = nil end,
    }
end

EXTRA.lumber = propJob('lumber', 'Logging site', `prop_tree_pine_02`, 'Chop it down', 'WORLD_HUMAN_HAMMERING', 8000)
EXTRA.mine = propJob('mine', 'Spot in the quarry', `prop_rock_4_c`, 'Break the rock', 'WORLD_HUMAN_CONST_DRILL', 8000)

-- FARMER: drive the tractor over every marker in the field ---------------------
EXTRA.farm = {
    next = function(shift) newSite(shift, 'farm', 'Field to work') end,
    tick = function(shift, p, ped, inVeh, driving)
        local c = shift.c
        if not c then return end
        if c.retryAt then if GetGameTimer() > c.retryAt then A().next() end return end
        if c.stage == 'travel' and #(p - c.site) < 120.0 then
            if not (shift.veh and DoesEntityExist(shift.veh)) then
                shift.veh = GMC.spawnVehicleOnRoad(shift.job.tractor or `tractor2`, c.site, ('FARM%03d'):format(math.random(0, 999)))
                if shift.veh then
                    shift.vehBlip = AddBlipForEntity(shift.veh) SetBlipSprite(shift.vehBlip, 225) SetBlipColour(shift.vehBlip, 2)
                end
            end
            c.points = placeAround(c.site, shift.job.perSite, 15.0, 70.0)
            c.at = 1
            c.stage = 'work'
            A().clearTarget()
            GMC.notify('Farmer', 'Your tractor is by the field. Drive over every yellow marker.', 'inform')
            return
        end
        if c.stage ~= 'work' then return end
        local pt = c.points[c.at]
        if not pt then A().next() return end
        local onTractor = shift.veh and GetVehiclePedIsIn(ped, false) == shift.veh
        if onTractor and #(p - pt) < 5.0 and not c.busy then
            c.busy = true
            CreateThread(function()
                local ok, amount, done = lib.callback.await('gmc_jobs:siteWork', false)
                if ok then
                    GMC.notify('Farmer', ('+$%d.'):format(amount), 'success')
                    c.at = c.at + 1
                    if done or c.at > #c.points then A().next() end
                end
                c.busy = false
            end)
        elseif not onTractor and #(p - pt) < 60.0 then
            return 'Get on the tractor'
        end
    end,
    stop = function(shift) clearSite(shift.c) shift.c = nil end,
}
EXTRA.farm.start = function(shift)
    GMC.notify('Farmer', 'Head out to Grapeseed. Your tractor will be waiting at the field.', 'inform', 9000)
end

-- HUNTER ----------------------------------------------------------------------
local GAME = { { model = `a_c_deer`, kind = 'deer' }, { model = `a_c_boar`, kind = 'boar' }, { model = `a_c_coyote`, kind = 'coyote' } }

EXTRA.hunt = {
    start = function(shift) lib.callback.await('gmc_jobs:gear', false) end,
    next = function(shift) newSite(shift, 'hunt', 'Hunting ground') end,
    tick = function(shift, p, ped, inVeh, driving)
        local c = shift.c
        if not c then return end
        if c.retryAt then if GetGameTimer() > c.retryAt then A().next() end return end
        if c.stage == 'travel' and #(p - c.site) < 200.0 then
            for _, g in ipairs(placeAround(c.site, shift.job.perSite, 40.0, 90.0)) do
                local pick = GAME[math.random(#GAME)]
                if GMC.loadModel(pick.model) then
                    local a = CreatePed(28, pick.model, g.x, g.y, g.z, math.random(0, 359) + 0.0, false, true)
                    SetEntityAsMissionEntity(a, true, true)
                    TaskWanderInArea(a, c.site.x, c.site.y, c.site.z, 90.0, 2, 5.0)
                    c.things[#c.things + 1] = { ent = a, kind = pick.kind }
                end
            end
            c.areaBlip = AddBlipForRadius(c.site.x, c.site.y, c.site.z, 120.0)
            SetBlipColour(c.areaBlip, 2) SetBlipAlpha(c.areaBlip, 90)
            c.stage = 'work'
            A().clearTarget()
            GMC.notify('Hunter', 'You\'re on the hunting ground. Find the game, take your shot, then skin it.', 'inform')
            return
        end
        if c.stage ~= 'work' then return end
        local left = 0
        for _, t in ipairs(c.things) do
            if t.ent and DoesEntityExist(t.ent) then
                left = left + 1
                if IsEntityDead(t.ent) and not inVeh and #(p - GetEntityCoords(t.ent)) < 2.5 then
                    return ('[G] Skin the %s'):format(t.kind), function()
                        if not A().progress(6000, 'Skinning...', 'CODE_HUMAN_MEDIC_KNEEL') then return end
                        local ok, amount = lib.callback.await('gmc_jobs:huntSkin', false, t.kind)
                        if ok then GMC.notify('Hunter', ('Good %s. +$%d.'):format(t.kind, amount), 'success')
                        else GMC.notify('Hunter', 'Hold on a second.', 'error') return end
                        del(t.ent)
                        t.ent = nil
                    end
                end
            end
        end
        if left == 0 then A().next() end
    end,
    stop = function(shift) clearSite(shift.c) shift.c = nil end,
}

-- HELICOPTER PILOT ------------------------------------------------------------
EXTRA.pilot = {
    start = function(shift)
        GMC.notify('Pilot', 'Your helicopter is waiting at LSIA. Head to the airport.', 'inform', 9000)
    end,
    next = function(shift)
        if not shift.c or not shift.c.site then
            newSite(shift, 'pilot', 'Your helicopter at LSIA')
            if shift.c and shift.c.site then shift.c.stage = 'goto' end
        end
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local c = shift.c
        if not c then return end
        if c.retryAt then if GetGameTimer() > c.retryAt then shift.c = nil A().next() end return end
        local heli = shift.veh
        if c.stage == 'goto' then
            if not heli and #(p - c.site) < 200.0 then
                shift.veh = GMC.spawnVehicleOnRoad(`frogger`, c.site, ('TOUR%03d'):format(math.random(0, 999)))
                if shift.veh then
                    shift.vehBlip = AddBlipForEntity(shift.veh) SetBlipSprite(shift.vehBlip, 43) SetBlipColour(shift.vehBlip, 2)
                    c.site = GetEntityCoords(shift.veh)
                    lib.callback.await('gmc_jobs:siteSet', false, c.site)
                end
            end
            if heli and GetVehiclePedIsIn(ped, false) == heli then
                c.stage, c.cp, c.count = 'tour', nil, 0
                GMC.notify('Pilot', 'Passengers are aboard. Fly through the 5 checkpoints, then bring them back here.', 'inform', 9000)
            end
            return
        end
        if not heli or not DoesEntityExist(heli) then return end
        if c.stage == 'tour' then
            if not c.cp then
                local node = GMC.randomRoadSpot(GetEntityCoords(heli), 700.0, 1600.0)
                c.cp = vector3(node.x, node.y, node.z + 120.0)
                A().setTarget(c.cp, ('Tour checkpoint %d of %d'):format(c.count + 1, shift.job.perSite))
            end
            if #(GetEntityCoords(heli) - c.cp) < 70.0 and not c.busy then
                c.busy = true
                CreateThread(function()
                    local ok, amount, done = lib.callback.await('gmc_jobs:siteWork', false)
                    if ok then
                        c.count = c.count + 1
                        GMC.notify('Pilot', ('The passengers love it. +$%d.'):format(amount), 'success')
                        c.cp = nil
                        if done or c.count >= shift.job.perSite then
                            c.stage = 'land'
                            A().setTarget(c.site, 'Land back at LSIA')
                            GMC.notify('Pilot', 'Tour\'s done. Land back at the airport.', 'inform')
                        end
                    end
                    c.busy = false
                end)
            end
        elseif c.stage == 'land' then
            if driving and #(p - c.site) < 70.0 and not IsEntityInAir(heli) and GetEntitySpeed(heli) < 2.0 then
                return '[G] Let the passengers off', function()
                    if not A().progress(5000, 'Passengers getting off...', nil) then return end
                    local ok, amount = lib.callback.await('gmc_jobs:pilotLand', false)
                    if not ok then GMC.notify('Pilot', 'Set it down closer to where you picked them up.', 'error') return end
                    GMC.notify('Pilot', ('Smooth landing. +$%d. Next group is boarding.'):format(amount), 'success')
                    c.stage, c.cp, c.count = 'tour', nil, 0
                end
            end
        end
    end,
    stop = function(shift) clearSite(shift.c) shift.c = nil end,
}

-- markers for the farm points and the pilot checkpoints
CreateThread(function()
    while true do
        local c = CUR
        local sleep = 500
        if c and c.stage == 'work' and c.points and c.points[c.at] then
            sleep = 0
            local pt = c.points[c.at]
            DrawMarker(1, pt.x, pt.y, pt.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 5.0, 5.0, 1.5, 255, 210, 0, 140, false, false, 2, false, nil, nil, false)
        elseif c and c.stage == 'tour' and c.cp then
            sleep = 0
            DrawMarker(6, c.cp.x, c.cp.y, c.cp.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 60.0, 60.0, 60.0, 80, 200, 255, 120, false, true, 2, false, nil, nil, false)
        end
        Wait(sleep)
    end
end)
