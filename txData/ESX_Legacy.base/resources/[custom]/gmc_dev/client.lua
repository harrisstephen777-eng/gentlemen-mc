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
