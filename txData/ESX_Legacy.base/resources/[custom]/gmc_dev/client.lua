local cam, camInfo
local function stop()
    if cam then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(cam, false)
        cam, camInfo = nil, nil
        ClearFocus()
    end
end

local function ray(x1, y1, z1, x2, y2, z2)
    local h = StartShapeTestRay(x1, y1, z1, x2, y2, z2, 1 + 16, PlayerPedId(), 0)
    local ret, hit, pos = GetShapeTestResult(h)
    while ret == 1 do Wait(0) ret, hit, pos = GetShapeTestResult(h) end
    return (hit == true or hit == 1), pos
end

-- direction through screen point (sx, sy in 0..1, top-left = 0,0) of a camera
local function screenDir(info, sx, sy)
    local p, w = math.rad(info.pitch), math.rad(info.yaw)
    local f = vector3(-math.sin(w) * math.cos(p), math.cos(w) * math.cos(p), math.sin(p))
    local r = vector3(math.cos(w), math.sin(w), 0.0)
    local up = vector3(r.y * f.z - r.z * f.y, r.z * f.x - r.x * f.z, r.x * f.y - r.y * f.x)
    local tv = math.tan(math.rad(info.fov) / 2)
    local th = tv * (16.0 / 9.0)
    local u, v = (sx * 2.0 - 1.0) * th, (1.0 - sy * 2.0) * tv
    return f + r * u + up * v
end

local function pick(sx, sy, label)
    local info = camInfo
    if not info then -- the normal gameplay camera
        local r = GetGameplayCamRot(2)
        info = { pos = GetGameplayCamCoord(), pitch = r.x, yaw = r.z, fov = GetGameplayCamFov() }
    end
    local d = screenDir(info, sx, sy)
    local o = info.pos
    local hit, pos = ray(o.x, o.y, o.z, o.x + d.x * 80.0, o.y + d.y * 80.0, o.z + d.z * 80.0)
    if not hit then TriggerServerEvent('gmc_dev:log', ('%s (%.2f,%.2f): nothing within 80 m'):format(label, sx, sy)) return end
    local ok, gz = GetGroundZFor_3dCoord(pos.x, pos.y, pos.z + 1.0, false)
    TriggerServerEvent('gmc_dev:log', ('%s (%.2f,%.2f): hit %.2f, %.2f, %.2f  ground %.2f  dist %.1f  interior %d'):format(
        label, sx, sy, pos.x, pos.y, pos.z, ok and gz or -1.0, #(pos - o), GetInteriorAtCoords(pos.x, pos.y, pos.z)))
end

RegisterNetEvent('gmc_dev:view', function(x, y, z, pitch, yaw, fov, seconds)
    stop()
    SetFocusPosAndVel(x, y, z, 0.0, 0.0, 0.0)
    RequestCollisionAtCoord(x, y, z)
    cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', x, y, z, pitch, 0.0, yaw, fov, false, 0)
    camInfo = { pos = vector3(x, y, z), pitch = pitch, yaw = yaw, fov = fov }
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)
    local mine = cam
    Wait(4000)
    if cam == mine then pick(0.5, 0.5, 'center') end
    Wait(math.max(1, seconds - 4) * 1000)
    if cam == mine then stop() end
end)

RegisterNetEvent('gmc_dev:pick', function(sx, sy) pick(sx, sy, 'pick') end)
RegisterNetEvent('gmc_dev:viewEnd', stop)
AddEventHandler('onResourceStop', function(r) if r == GetCurrentResourceName() then stop() end end)

-- gmctp x y z h : move the player there (interiors pinned + collision loaded); gmcback returns
local backPos
RegisterNetEvent('gmc_dev:tp', function(x, y, z, h)
    local ped = PlayerPedId()
    if not backPos then backPos = vector4(GetEntityCoords(ped), GetEntityHeading(ped)) end
    DoScreenFadeOut(300) Wait(300)
    local int = GetInteriorAtCoords(x, y, z)
    if int ~= 0 then PinInteriorInMemory(int) local t = 0 while not IsInteriorReady(int) and t < 100 do Wait(50) t = t + 1 end end
    RequestCollisionAtCoord(x, y, z)
    FreezeEntityPosition(ped, true)
    SetEntityCoordsNoOffset(ped, x, y, z, false, false, false)
    SetEntityHeading(ped, h or 0.0)
    local t = 0
    while not HasCollisionLoadedAroundEntity(ped) and t < 100 do Wait(50) t = t + 1 end
    FreezeEntityPosition(ped, false)
    SetGameplayCamRelativeHeading(0.0)
    SetGameplayCamRelativePitch(-5.0, 1.0)
    DoScreenFadeIn(300)
    Wait(1500)
    local p = GetEntityCoords(ped)
    TriggerServerEvent('gmc_dev:log', ('tp -> now at %.2f, %.2f, %.2f  interior %d  room %d  ground %s'):format(
        p.x, p.y, p.z, GetInteriorFromEntity(ped), GetRoomKeyFromEntity(ped), tostring(IsEntityInAir(ped) and 'falling' or 'ok')))
end)
RegisterNetEvent('gmc_dev:back', function()
    if not backPos then return end
    local b = backPos
    backPos = nil
    TriggerEvent('gmc_dev:tp', b.x, b.y, b.z, b.w)
    backPos = nil
end)

-- gmcdeco list [character]: every shop decoration, grouped (character 3 = mp male shop, 4 = female)
RegisterNetEvent('gmc_dev:decoList', function(character)
    character = character or 3
    local n = Citizen.InvokeNative(0x278F76C3B0A8F109, character, Citizen.ResultAsInteger())
    local groups, lines = {}, {}
    for i = 0, n - 1 do
        local blob = string.rep('\0\0\0\0\0\0\0\0', 16)
        Citizen.InvokeNative(0xFF56381874F82086, character, i, blob, Citizen.ReturnResultAnyway())
        local lock, id, coll, preset, cost, facing, group = string.unpack('<i4', blob, 1), string.unpack('<i4', blob, 9), string.unpack('<i4', blob, 17),
            string.unpack('<i4', blob, 25), string.unpack('<i4', blob, 33), string.unpack('<i4', blob, 41), string.unpack('<i4', blob, 49)
        local key = ('coll %d group %d facing %d'):format(coll, group, facing)
        groups[key] = (groups[key] or 0) + 1
        lines[#lines + 1] = ('%d %d %d %d %d'):format(i, coll, preset, facing, group)
    end
    TriggerServerEvent('gmc_dev:log', ('deco items for character %d: %d'):format(character, n))
    for k, v in pairs(groups) do TriggerServerEvent('gmc_dev:log', ('  %s : %d'):format(k, v)) Wait(20) end
    TriggerServerEvent('gmc_dev:decoDump', character, table.concat(lines, '\n'))
end)

-- gmcdeco show coll preset : put that decoration on the player (clears others first)
RegisterNetEvent('gmc_dev:decoShow', function(coll, preset)
    local ped = PlayerPedId()
    ClearPedDecorations(ped)
    AddPedDecorationFromHashes(ped, coll, preset)
end)

-- gmccloth comp drawable : which DLC collection + local index a freemode drawable comes from (player's model)
RegisterNetEvent('gmc_dev:cloth', function(comp, drawable)
    local ped = PlayerPedId()
    local coll = GetPedCollectionNameFromDrawable(ped, comp, drawable)
    local idx = GetPedCollectionLocalIndexFromDrawable(ped, comp, drawable)
    local nt = GetNumberOfPedTextureVariations(ped, comp, drawable)
    TriggerServerEvent('gmc_dev:log', ('comp %d drawable %d -> collection "%s" local %d, %d textures, model %d'):format(comp, drawable, tostring(coll), idx or -1, nt, GetEntityModel(ped)))
end)

-- gmcscan x1 y1 x2 y2 z : drop rays down every 0.2 m along a line, log what's underneath (floor / counter / wall)
RegisterNetEvent('gmc_dev:scan', function(x1, y1, x2, y2, z)
    local n = math.floor(#(vector2(x2, y2) - vector2(x1, y1)) / 0.2)
    local out = {}
    for i = 0, n do
        local t = n > 0 and i / n or 0
        local x, y = x1 + (x2 - x1) * t, y1 + (y2 - y1) * t
        local h = StartShapeTestRay(x, y, z + 1.2, x, y, z - 2.0, 1 + 16, PlayerPedId(), 0)
        local ret, hit, pos = GetShapeTestResult(h)
        while ret == 1 do Wait(0) ret, hit, pos = GetShapeTestResult(h) end
        out[#out + 1] = ('%.1f,%.1f:%s'):format(x, y, (hit == true or hit == 1) and ('%.2f'):format(pos.z) or '-')
    end
    TriggerServerEvent('gmc_dev:log', 'scan ' .. table.concat(out, ' '))
end)

-- gmcvests [clear] : a row of freemode peds, backs to you, one per Bikers DLC cut texture (patch calibration)
local vestPeds = {}
RegisterNetEvent('gmc_dev:vests', function(clear)
    for _, p in ipairs(vestPeds) do if DoesEntityExist(p.ped) then DeleteEntity(p.ped) end end
    vestPeds = {}
    if clear then return end
    local model = `mp_m_freemode_01`
    RequestModel(model)
    while not HasModelLoaded(model) do Wait(0) end
    local me = PlayerPedId()
    local h = GetEntityHeading(me)
    -- the club cuts (add-on pack 'gmc_cuts'), one per club, plus the plain store cut for comparison
    local cut = GetPedDrawableGlobalIndexFromCollection(me, 11, 'gmc_cuts', 0)
    print(('[gmcvests] gmc_cuts torso index %s'):format(tostring(cut)))
    local list = { { 160, 0 } }
    if cut and cut >= 0 then for t = 0, 4 do list[#list + 1] = { cut, t } end end
    for k, v in ipairs(list) do
        local x = (k - (#list + 1) / 2) * 0.9
        local p = GetOffsetFromEntityInWorldCoords(me, x, 3.2, 0.0)
        local ped = CreatePed(4, model, p.x, p.y, p.z - 0.9, h, false, true)
        SetPedHeadBlendData(ped, 0, 21, 0, 0, 21, 0, 0.5, 0.5, 0.0, false)
        SetPedComponentVariation(ped, 3, 15, 0, 2)
        SetPedComponentVariation(ped, 8, 15, 0, 2)
        SetPedComponentVariation(ped, 11, v[1], v[2], 2)
        SetPedComponentVariation(ped, 4, 4, 0, 2)
        FreezeEntityPosition(ped, true)
        SetBlockingOfNonTemporaryEvents(ped, true)
        vestPeds[#vestPeds + 1] = { ped = ped, label = ('%d%s'):format(v[1], ('abcde'):sub(v[2] + 1, v[2] + 1)) }
    end
    SetModelAsNoLongerNeeded(model)
end)
CreateThread(function()
    while true do
        if #vestPeds > 0 then
            for _, p in ipairs(vestPeds) do
                if DoesEntityExist(p.ped) then
                    local c = GetEntityCoords(p.ped)
                    SetDrawOrigin(c.x, c.y, c.z + 1.05, 0)
                    SetTextScale(0.0, 0.35) SetTextFont(4) SetTextCentre(true) SetTextOutline()
                    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(p.label) EndTextCommandDisplayText(0.0, 0.0)
                    ClearDrawOrigin()
                end
            end
            Wait(0)
        else
            Wait(500)
        end
    end
end)

RegisterNetEvent('gmc_dev:coll', function()
    local ped = PlayerPedId()
    for d = 150, 170 do
        print(('[gmccoll] torso %d -> %s local %d tex %d'):format(d,
            GetPedCollectionNameFromDrawable(ped, 11, d), GetPedCollectionLocalIndexFromDrawable(ped, 11, d),
            GetNumberOfPedTextureVariations(ped, 11, d)))
    end
end)

RegisterNetEvent('gmc_dev:count', function()
    local me = GetEntityCoords(PlayerPedId())
    local function tally(pool)
        local near, ambient, script = 0, 0, 0
        for _, e in ipairs(GetGamePool(pool)) do
            if #(GetEntityCoords(e) - me) < 150.0 and e ~= PlayerPedId() then
                near = near + 1
                if GetEntityPopulationType(e) == 7 then script = script + 1 else ambient = ambient + 1 end
            end
        end
        return #GetGamePool(pool), near, ambient, script
    end
    local pt, pn, pa, ps = tally('CPed')
    local vt, vn, va, vs = tally('CVehicle')
    print(('[gmccount] peds: %d loaded, %d within 150m (%d ambient, %d script)  vehicles: %d loaded, %d within 150m (%d ambient, %d script)  at %.0f %.0f')
        :format(pt, pn, pa, ps, vt, vn, va, vs, me.x, me.y))
end)

-- gmcpop <0-3> : try a population budget level live (3 = the most people and traffic the game allows)
RegisterNetEvent('gmc_dev:pop', function(level)
    SetPedPopulationBudget(level)
    SetVehiclePopulationBudget(level)
    print(('[gmcpop] population budget set to %d'):format(level))
end)

-- gmczones : measure where the city's neighborhoods are (centre + size) from the game's own zone map
RegisterNetEvent('gmc_dev:zones', function(names)
    local want = {}
    for _, n in ipairs(names) do want[n] = { n = 0, x = 0.0, y = 0.0, minx = 1e9, maxx = -1e9, miny = 1e9, maxy = -1e9 } end
    local k = 0
    for x = -2200.0, 2200.0, 20.0 do
        for y = -3000.0, 1200.0, 20.0 do
            local z = GetNameOfZone(x, y, 30.0)
            local w = want[z]
            if w then
                w.n = w.n + 1 w.x = w.x + x w.y = w.y + y
                w.minx = math.min(w.minx, x) w.maxx = math.max(w.maxx, x) w.miny = math.min(w.miny, y) w.maxy = math.max(w.maxy, y)
            end
            k = k + 1
            if k % 3000 == 0 then Wait(0) end
        end
    end
    for name, w in pairs(want) do
        if w.n > 0 then
            print(('[gmczones] %s centre %.0f %.0f  area %d cells  box x %.0f..%.0f y %.0f..%.0f'):format(name, w.x / w.n, w.y / w.n, w.n, w.minx, w.maxx, w.miny, w.maxy))
        else print('[gmczones] ' .. name .. ' not found') end
    end
end)

RegisterNetEvent('gmc_dev:zoneat', function(list)
    for _, p in ipairs(list) do print(('[gmczoneat] %s %s'):format(p[1], GetNameOfZone(p[2], p[3], p[4]))) end
end)

RegisterNetEvent('gmc_dev:near', function()
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    print(('[gmcnear] me at %.1f %.1f %.1f zone %s'):format(p.x, p.y, p.z, GetNameOfZone(p.x, p.y, p.z)))
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me then
            local d = #(GetEntityCoords(ped) - p)
            if d < 25.0 then
                local owner = GetEntityScript(ped)
                print(('[gmcnear] %.1fm model %d mission %s script %s'):format(d, GetEntityModel(ped), tostring(IsEntityAMissionEntity(ped)), tostring(owner)))
            end
        end
    end
end)

-- gmcgrid <cx> <cy> <floorZ> <half> : top-down height map around a point (read-only).
-- '.' bare floor, 1-9 something that high (tenths of 2 m), '#' wall / full height, ' ' no floor
RegisterNetEvent('gmc_dev:grid', function(cx, cy, fz, half)
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    cx, cy, fz, half = cx or p.x, cy or p.y, fz or (p.z - 1.0), half or 15.0
    local step = 0.5
    local rows = {}
    for y = cy + half, cy - half, -step do
        local row = {}
        for x = cx - half, cx + half, step do
            local h = StartShapeTestRay(x, y, fz + 2.2, x, y, fz - 0.6, 1 + 16, me, 0)
            local ret, hit, pos = GetShapeTestResult(h)
            while ret == 1 do Wait(0) ret, hit, pos = GetShapeTestResult(h) end
            local ch = ' '
            if hit == true or hit == 1 then
                local dz = pos.z - fz
                if dz < 0.15 then ch = '.'
                elseif dz > 2.0 then ch = '#'
                else ch = tostring(math.min(9, math.floor(dz / 0.2))) end
            end
            row[#row + 1] = ch
        end
        rows[#rows + 1] = table.concat(row)
    end
    print(('[gmcgrid] x %.1f..%.1f (left->right), y %.1f..%.1f (top->bottom), floor %.2f, step %.1f'):format(cx - half, cx + half, cy + half, cy - half, fz, step))
    for k, r in ipairs(rows) do print(('[gmcgrid] %03d %s'):format(k, r)) Wait(0) end
end)

-- gmcmodels a,b,c : which model names exist in the game files (read-only)
RegisterNetEvent('gmc_dev:models', function(list)
    local out = {}
    for name in tostring(list):gmatch('[^,]+') do
        local h = GetHashKey(name)
        local ok = IsModelInCdimage(h)
        local dims = ''
        if ok then
            local mn, mx = GetModelDimensions(h)
            dims = ('%.1fx%.1fx%.1f'):format(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
        end
        out[#out + 1] = name .. '=' .. (ok and ('yes ' .. dims) or 'no')
    end
    print('[gmcmodels] ' .. table.concat(out, ' | '))
end)

RegisterNetEvent('gmc_dev:objs', function(r)
    local p = GetEntityCoords(PlayerPedId())
    for _, o in ipairs(GetGamePool('CObject')) do
        local c = GetEntityCoords(o)
        local d = #(c - p)
        if d < r then
            print(('[gmcobjs] %.1fm %s (%d) at %.2f %.2f %.2f h%.0f'):format(d, GetEntityArchetypeName(o), GetEntityModel(o), c.x, c.y, c.z, GetEntityHeading(o)))
        end
    end
end)

RegisterNetEvent('gmc_dev:hoop', function(cx, cy, fz, half)
    local me = PlayerPedId()
    local hits = {}
    for y = cy - half, cy + half, 0.25 do
        for x = cx - half, cx + half, 0.25 do
            local h = StartShapeTestRay(x, y, fz + 4.5, x, y, fz + 2.4, 1 + 16, me, 0)
            local ret, hit, pos = GetShapeTestResult(h)
            while ret == 1 do Wait(0) ret, hit, pos = GetShapeTestResult(h) end
            if hit == true or hit == 1 then hits[#hits + 1] = pos end
        end
        Wait(0)
    end
    -- group them
    local groups = {}
    for _, p in ipairs(hits) do
        local g
        for _, gg in ipairs(groups) do if #(vector2(gg.x / gg.n, gg.y / gg.n) - vector2(p.x, p.y)) < 2.0 then g = gg break end end
        if not g then g = { x = 0, y = 0, n = 0, zmin = 99999, zmax = -99999, xmin = 1e9, xmax = -1e9, ymin = 1e9, ymax = -1e9 } groups[#groups + 1] = g end
        g.x, g.y, g.n = g.x + p.x, g.y + p.y, g.n + 1
        g.zmin, g.zmax = math.min(g.zmin, p.z), math.max(g.zmax, p.z)
        g.xmin, g.xmax, g.ymin, g.ymax = math.min(g.xmin, p.x), math.max(g.xmax, p.x), math.min(g.ymin, p.y), math.max(g.ymax, p.y)
    end
    print(('[gmchoop] %d hits, %d groups'):format(#hits, #groups))
    for _, g in ipairs(groups) do
        print(('[gmchoop] centre %.2f %.2f n%d z %.2f..%.2f box x %.2f..%.2f y %.2f..%.2f'):format(g.x / g.n, g.y / g.n, g.n, g.zmin, g.zmax, g.xmin, g.xmax, g.ymin, g.ymax))
    end
end)

RegisterNetEvent('gmc_dev:rays', function(x, y, z, len)
    local me = PlayerPedId()
    for deg = 0, 358, 2 do
        local r = math.rad(deg)
        local h = StartShapeTestRay(x, y, z, x + math.cos(r) * len, y + math.sin(r) * len, z, 1 + 16, me, 0)
        local ret, hit, pos, normal = GetShapeTestResult(h)
        while ret == 1 do Wait(0) ret, hit, pos, normal = GetShapeTestResult(h) end
        if hit == true or hit == 1 then
            print(('[gmcrays] %3d deg %.2fm at %.2f %.2f %.2f n %.2f %.2f %.2f'):format(deg, #(pos - vector3(x, y, z)), pos.x, pos.y, pos.z, normal.x, normal.y, normal.z))
        end
    end
end)

RegisterNetEvent('gmc_dev:anim', function(list)
    for _, s in ipairs(list) do
        local dict, name = s:match('^(.-):(.*)$')
        if dict then
            local ok = DoesAnimDictExist(dict)
            local dur = -1
            if ok then
                RequestAnimDict(dict)
                local t = GetGameTimer() + 3000
                while not HasAnimDictLoaded(dict) and GetGameTimer() < t do Wait(10) end
                dur = GetAnimDuration(dict, name)
            end
            print(('[gmcanim] %s : %s dict %s dur %.2f'):format(dict, name, tostring(ok), dur))
        end
    end
end)

-- gmcint: is there an interior at these spots, and its floor? (read-only, 2026-12-06)
RegisterNetEvent('gmc_dev:int', function(list)
    for _, p in ipairs(list) do
        local id = GetInteriorAtCoords(p[2], p[3], p[4])
        local ready = id ~= 0 and IsInteriorReady(id)
        local pos = nil
        if id ~= 0 then local a, b, c = GetInteriorPosition(id) pos = type(a) == 'vector3' and a or (b and vector3(a, b, c)) end
        print(('[gmcint] %s interior %d ready %s %s'):format(p[1], id, tostring(ready), pos and ('pos %.1f %.1f %.1f'):format(pos.x, pos.y, pos.z) or ''))
    end
end)

-- gmcintid: where is interior <id>? (read-only, 2026-12-06)
RegisterNetEvent('gmc_dev:intid', function(ids)
    for _, id in ipairs(ids) do
        local a, b, c = GetInteriorPosition(id)
        local pos = type(a) == 'vector3' and a or (b and vector3(a, b, c))
        local back = pos and GetInteriorAtCoords(pos.x, pos.y, pos.z) or 0
        print(('[gmcintid] %d pos %s at-coords-id %d'):format(id, pos and ('%.2f %.2f %.2f'):format(pos.x, pos.y, pos.z) or 'none', back))
    end
end)

-- gmcdoortest: run the door finders around wherever the player is (read-only raycasts)
RegisterNetEvent('gmc_dev:doortest', function()
    CreateThread(function()
        local p = GetEntityCoords(PlayerPedId())
        print(('[gmcdoortest] player at %.1f %.1f %.1f zone %s'):format(p.x, p.y, p.z, GetNameOfZone(p.x, p.y, p.z)))
        local t = GetGameTimer()
        local r = GMC.findLot({ box = { x1 = p.x - 150, x2 = p.x + 150, y1 = p.y - 150, y2 = p.y + 150 }, near = p, radius = 140.0, vehicle = true })
        print(('[gmcdoortest] findLot %s in %d ms'):format(r and ('lot %.1f %.1f %.1f door %.1f %.1f %.1f h%.0f'):format(r.lot.x, r.lot.y, r.lot.z, r.door.x, r.door.y, r.door.z, r.door.w) or 'nothing', GetGameTimer() - t))
        if r then
            -- a point 6 m inside that building, as if an interior were there
            local h = math.rad(r.door.w + 90.0)
            local anchor = vector3(r.door.x + math.cos(h) * 6.0, r.door.y + math.sin(h) * 6.0, r.door.z + 8.0)
            t = GetGameTimer()
            local d = GMC.findBuildingDoor(anchor)
            print(('[gmcdoortest] findBuildingDoor(anchor %.1f %.1f %.1f) %s in %d ms'):format(anchor.x, anchor.y, anchor.z,
                d and ('door %.1f %.1f %.1f h%.0f, %.1f m from the first'):format(d.x, d.y, d.z, d.w, #(vector3(d.x, d.y, d.z) - vector3(r.door.x, r.door.y, r.door.z))) or 'nothing', GetGameTimer() - t))
        end
    end)
end)

-- gmcwhere: where the player is and what they're in (read-only)
RegisterNetEvent('gmc_dev:where', function()
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    local v = GetVehiclePedIsIn(me, false)
    print(('[gmcwhere] %.1f %.1f %.1f zone %s vehicle %s plate %s mission %s'):format(p.x, p.y, p.z, GetNameOfZone(p.x, p.y, p.z),
        v ~= 0 and GetDisplayNameFromVehicleModel(GetEntityModel(v)) or 'none', v ~= 0 and GetVehicleNumberPlateText(v) or '-',
        v ~= 0 and tostring(IsEntityAMissionEntity(v)) or '-'))
end)

RegisterNetEvent('gmc_dev:guns', function()
    local me = PlayerPedId()
    local w = GetSelectedPedWeapon(me)
    print(('[gmcguns] holding %d (unarmed %s) ammo %d clip %s cuffed %s'):format(w, tostring(w == `WEAPON_UNARMED`), GetAmmoInPedWeapon(me, w),
        tostring(select(2, GetAmmoInClip(me, w))), tostring(IsPedCuffed(me))))
end)

-- gmcscan: what's around the player (read-only): peds by model, interesting objects
RegisterNetEvent('gmc_dev:scanAround', function(filter)
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    print(('[gmcscan] at %.1f %.1f %.1f interior %d'):format(p.x, p.y, p.z, GetInteriorFromEntity(me)))
    local models = {}
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me then
            local d = #(GetEntityCoords(ped) - p)
            if d < 90.0 then
                local n = GetEntityArchetypeName(ped)
                models[n] = (models[n] or 0) + 1
            end
        end
    end
    for n, c in pairs(models) do print(('[gmcscan] ped %s x%d'):format(n, c)) end
    local pat = filter or 'bask'
    for _, o in ipairs(GetGamePool('CObject')) do
        local n = GetEntityArchetypeName(o):lower()
        local c = GetEntityCoords(o)
        if #(c - p) < 150.0 and (n:find(pat) or n:find('bball') or n:find('hoop') or n:find('bskt')) then
            print(('[gmcscan] object %s at %.2f %.2f %.2f heading %.0f'):format(n, c.x, c.y, c.z, GetEntityHeading(o)))
        end
    end
    print('[gmcscan] done')
end)

-- gmcprops [radius]: count of every prop model around the player (read-only)
RegisterNetEvent('gmc_dev:props', function(r)
    local p = GetEntityCoords(PlayerPedId())
    r = tonumber(r) or 60.0
    local seen = {}
    for _, o in ipairs(GetGamePool('CObject')) do
        local c = GetEntityCoords(o)
        if #(c - p) < r then
            local n = GetEntityArchetypeName(o)
            local s = seen[n] or { n = 0, at = c }
            s.n = s.n + 1
            seen[n] = s
        end
    end
    for n, s in pairs(seen) do print(('[gmcprops] %s x%d e.g. %.1f %.1f %.1f'):format(n, s.n, s.at.x, s.at.y, s.at.z)) end
    -- ground right here and a ring of ground heights (is the yard flat?)
    local function gz(x, y)
        local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, p.z + 30.0, x, y, p.z - 30.0, 1, PlayerPedId(), 0)
        local _, hit, pos = GetShapeTestResult(h)
        return (hit == 1 or hit == true) and pos.z or -999
    end
    print(('[gmcprops] ground under player %.2f'):format(gz(p.x, p.y)))
    print('[gmcprops] done')
end)

-- gmcpeds <model part>: each matching ped's position (read-only)
RegisterNetEvent('gmc_dev:peds', function(part)
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    for _, ped in ipairs(GetGamePool('CPed')) do
        local n = GetEntityArchetypeName(ped)
        if ped ~= me and n:find(part or 'pris') then
            local c = GetEntityCoords(ped)
            if #(c - p) < 150.0 then
                print(('[gmcpeds] %s %.1f %.1f %.1f  %.0f m  mission %s'):format(n, c.x, c.y, c.z, #(c - p), tostring(IsEntityAMissionEntity(ped))))
            end
        end
    end
    print('[gmcpeds] done')
end)

-- gmcfence: rays across the nearest chain-link fence pieces with different flags (read-only)
RegisterNetEvent('gmc_dev:fence', function()
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    local n = 0
    for _, o in ipairs(GetGamePool('CObject')) do
        local name = GetEntityArchetypeName(o)
        if name:find('fnclink') and n < 4 and #(GetEntityCoords(o) - p) < 200.0 then
            n = n + 1
            local c = GetEntityCoords(o)
            local fwd = GetEntityForwardVector(o)
            local mn, mx = GetModelDimensions(GetEntityModel(o))
            -- across the fence: along its forward axis, through its middle
            local mid = GetOffsetFromEntityInWorldCoords(o, (mn.x + mx.x) / 2, (mn.y + mx.y) / 2, 1.0)
            for _, fl in ipairs({ 1, 16, 1 | 16, -1, 511 }) do
                for _, axis in ipairs({ { fwd.x, fwd.y }, { -fwd.y, fwd.x } }) do
                    local a = vector3(mid.x - axis[1] * 2.0, mid.y - axis[2] * 2.0, mid.z)
                    local b = vector3(mid.x + axis[1] * 2.0, mid.y + axis[2] * 2.0, mid.z)
                    local h = StartExpensiveSynchronousShapeTestLosProbe(a.x, a.y, a.z, b.x, b.y, b.z, fl, me, 0)
                    local _, hit, pos, _, ent = GetShapeTestResult(h)
                    print(('[gmcfence] %s at %.1f %.1f dims %.1fx%.1fx%.1f flags %d axis %.2f,%.2f hit %s ent %s'):format(name, c.x, c.y,
                        mx.x - mn.x, mx.y - mn.y, mx.z - mn.z, fl, axis[1], axis[2], tostring(hit), tostring(ent == o)))
                end
            end
        end
    end
    print('[gmcfence] done')
end)

-- gmcat x y z: is there an interior at this point? (read-only)
RegisterNetEvent('gmc_dev:at', function(x, y, z)
    local id = GetInteriorAtCoords(x + 0.0, y + 0.0, z + 0.0)
    local a, b, c = 0, 0, 0
    if id ~= 0 then a, b, c = GetInteriorPosition(id) if type(a) == 'vector3' then a, b, c = a.x, a.y, a.z end end
    print(('[gmcat] %.2f %.2f %.2f -> interior %d (at %.1f %.1f %.1f)'):format(x, y, z, id, a, b, c))
    if id ~= 0 then
        local ok, n = pcall(GetInteriorRoomCount, id)
        if ok and n then
            local names = {}
            for i = 0, n - 1 do local ok2, nm = pcall(GetInteriorRoomName, id, i) names[#names + 1] = ok2 and tostring(nm) or '?' end
            print(('[gmcat]   rooms (%d): %s'):format(n, table.concat(names, ', ')))
        end
    end
end)

RegisterNetEvent('gmc_dev:wear', function()
    local p = PlayerPedId()
    local out = {}
    for _, c in ipairs({ 3, 8, 11, 5, 9 }) do
        out[#out + 1] = ('c%d=%d/%d'):format(c, GetPedDrawableVariation(p, c), GetPedTextureVariation(p, c))
    end
    print(('[gmcwear] model %s %s'):format(GetEntityModel(p) == `mp_m_freemode_01` and 'male' or (GetEntityModel(p) == `mp_f_freemode_01` and 'female' or tostring(GetEntityModel(p))), table.concat(out, ' ')))
end)

-- gmcunstick: free the player from a carry / freeze left behind by a stopped script
RegisterNetEvent('gmc_dev:unstick', function()
    local me = PlayerPedId()
    local holder = GetEntityAttachedTo(me)
    DetachEntity(me, true, false)
    if holder ~= 0 and IsEntityAPed(holder) and not IsPedAPlayer(holder) then DeleteEntity(holder) end
    ClearPedTasksImmediately(me)
    FreezeEntityPosition(me, false)
    SetEntityInvincible(me, false)
    SetEntityCollision(me, true, true)
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(500) end
    print(('[gmcunstick] freed (was attached to %s)'):format(holder ~= 0 and tostring(GetEntityModel(holder)) or 'nothing'))
end)
