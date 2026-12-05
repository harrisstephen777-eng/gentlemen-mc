local C = Config
local COP = {}
for _, c in ipairs(C.Cops) do COP[c.id] = c end
local spawned = {}       -- copId -> ped
local byPed = {}         -- ped -> copId
local names = {}         -- ped -> name (regular people)
local TAKEN = {}
for _, c in ipairs(C.Cops) do TAKEN[c.name] = true end

-- a fixed random sequence per cop, so the same face and clothes come back every time
local function rng(seed)
    local s = seed
    return function(n)
        s = (s * 1103515245 + 12345) % 2147483648
        return n > 0 and (s // 65536) % n or 0
    end
end

local function dress(ped, cop, a)
    local r = rng(cop.seed)
    for comp = 0, 11 do
        local n = GetNumberOfPedDrawableVariations(ped, comp)
        if n > 0 then
            local d = r(n)
            local t = GetNumberOfPedTextureVariations(ped, comp, d)
            if IsPedComponentVariationValid(ped, comp, d, 0) then SetPedComponentVariation(ped, comp, d, r(math.max(1, t)), 0) end
        end
    end
    ClearAllPedProps(ped)
    -- today's disguise piece
    local dz = a.disguise or 'none'
    local dr = rng(a.dseed or 1)
    local function prop(slot)
        local n = GetNumberOfPedPropDrawableVariations(ped, slot)
        if n > 0 then
            local d = dr(n)
            SetPedPropIndex(ped, slot, d, dr(math.max(1, GetNumberOfPedPropTextureVariations(ped, slot, d))), true)
        end
    end
    if dz:find('hat') then prop(0) end
    if dz:find('glasses') then prop(1) end
    if dz:find('jacket') then
        -- a different top layer over the same clothes
        for _, comp in ipairs({ 11, 3 }) do
            local n = GetNumberOfPedDrawableVariations(ped, comp)
            if n > 1 then
                local cur = GetPedDrawableVariation(ped, comp)
                local d = (cur + 1 + dr(n - 1)) % n
                if IsPedComponentVariationValid(ped, comp, d, 0) then SetPedComponentVariation(ped, comp, d, 0, 0) break end
            end
        end
    end
end

local function safeNear(c)
    for _ = 1, 8 do
        local x, y = c.x + math.random(-12, 12), c.y + math.random(-12, 12)
        local ok, safe = GetSafeCoordForPed(x, y, GMC.groundZ(x, y, c.z + 10.0), true, 16)
        if ok then return safe end
    end
    return c
end

local ACTS = { 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_AA_COFFEE', 'WORLD_HUMAN_LEANING' }

local function spawnCop(cop, a)
    if not GMC.loadModel(cop.model) then return end
    local at = safeNear(C.Spots[a.spot])
    local ped = CreatePed(4, cop.model, at.x, at.y, at.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(cop.model)
    dress(ped, cop, a)
    SetPedKeepTask(ped, true)
    TaskStartScenarioInPlace(ped, ACTS[(cop.seed % #ACTS) + 1], 0, true)
    spawned[cop.id] = ped
    byPed[ped] = cop.id
end

local function despawn(id)
    local ped = spawned[id]
    if ped and DoesEntityExist(ped) then DeleteEntity(ped) end
    if ped then byPed[ped] = nil end
    spawned[id] = nil
end

CreateThread(function()
    local day = nil
    while true do
        Wait(2000)
        local st = GlobalState.gmcUndercover
        if st then
            if st.day ~= day then
                for id in pairs(spawned) do despawn(id) end
                day = st.day
            end
            local p = GetEntityCoords(PlayerPedId())
            for _, cop in ipairs(C.Cops) do
                local a = st.cops[cop.id]
                if a then
                    local d = #(p - C.Spots[a.spot])
                    local ped = spawned[cop.id]
                    if d < 140.0 and not ped then spawnCop(cop, a)
                    elseif d > 220.0 and ped then despawn(cop.id)
                    elseif ped and not DoesEntityExist(ped) then spawned[cop.id] = nil byPed[ped] = nil end
                end
            end
        end
    end
end)

-- ------------------------------------------------------------------ for gmc_turf: who is this person?
exports('NameOf', function(ped)
    local id = byPed[ped]
    if id then return COP[id].name, id end
    if not names[ped] then
        local first = IsPedMale(ped) and C.FirstM or C.FirstF
        local n
        repeat n = first[math.random(#first)] .. ' ' .. C.Last[math.random(#C.Last)] until not TAKEN[n]
        names[ped] = n
    end
    return names[ped], nil
end)
exports('IsOurPed', function(ped) return byPed[ped] ~= nil end)

-- phone: the faces you've learned the hard way
exports('PhoneRows', function()
    local list = lib.callback.await('gmc_undercover:burned', false) or {}
    local rows = {}
    for _, id in ipairs(list) do
        local c = COP[id]
        if c then rows[#rows + 1] = { label = ('Cop: %s'):format(c.name), info = 'Busted you once. Same face and clothes every day - only a hat, glasses or jacket changes.', dim = true } end
    end
    return rows
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(spawned) do despawn(id) end
end)

-- gmc_story: an undercover cop trying to get into a club party (same face and clothes as on the street)
exports('CopModel', function(id) return COP[id] and COP[id].model or nil end)
exports('DressAs', function(ped, id)
    if COP[id] then dress(ped, COP[id], { disguise = 'none' }) end
end)
