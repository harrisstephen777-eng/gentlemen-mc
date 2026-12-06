-- Bolingbroke comes alive while you're locked up (or close by):
-- crews of inmates holding their own part of the yard, inmates walking around,
-- guards posted and on patrol, fights breaking out between crews.
-- (2026-12-06 rework, user: "prisoners on the wrong side of the fence", "nobody in here",
-- "no officers came to break up nothing", "the more fights I win the more I become the
-- prison boss", "I knocked the guard out and should be able to take his gun")
--  * the yard is MEASURED in game every time it fills up (see config.lua Config.Survey):
--    everybody stands on open yard ground inside the fences
--  * guards come and break up fights you're in
--  * prison rep: inmates and guards you put down count; titles up to Prison boss
--  * guards carry a pistol: put one down and take it; firing it starts a riot
local C = Config

local active = false
local yard = nil     -- { cells = { vector3 ground }, centre, spawn, reach }
local crews = {}     -- { g, rel, center, members = { {ped, home} }, blips = {} }
local roamers, guards = {}, {}
local fight = nil
local REL_GUARD = nil
local rep = { wins = 0, title = 'Fish' }
local down = {}      -- ped -> true once counted (knocked out / dead)
local riot = nil     -- { untilT }
local gunTaken = {}  -- guard ped -> true
local ko = {}        -- ped -> wake time (knocked out, see below)

local function inJail()
    if GetResourceState('gmc_law') ~= 'started' then return false end
    local ok, yes = pcall(function() return exports.gmc_law:InJail() end)
    return ok and yes
end

local function myClub()
    if GetResourceState('gmc_club') ~= 'started' then return nil end
    local ok, me = pcall(function() return exports.gmc_club:Me() end)
    return ok and me and me.clubId or nil
end

local function pick(t) return t[math.random(#t)] end
local function alive(ped) return DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) end
local function rankAt(title)
    for i, r in ipairs(C.Ranks) do if r.title == title then return i end end
    return 1
end

-- ------------------------------------------------------------------ measuring the yard
local function ray(a, b, flags)
    local h = StartExpensiveSynchronousShapeTestLosProbe(a.x, a.y, a.z, b.x, b.y, b.z, flags or (1 | 16), PlayerPedId(), 0)
    local _, hit = GetShapeTestResult(h)
    return hit == 1 or hit == true
end
local function groundAt(x, y, z)
    local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, z + 2.5, x, y, z - 3.0, 1, PlayerPedId(), 7)
    local _, hit, pos = GetShapeTestResult(h)
    if hit == 1 or hit == true then return pos.z end
    return nil
end

-- Chain-link fences can't be seen by ray tests (bullets and rays go through them; people
-- don't). So the fences are taken from the game's own fence objects: each one's position,
-- rotation and size give a line on the ground the survey won't step across.
local function fenceLines(near, r)
    local lines = {}
    for _, o in ipairs(GetGamePool('CObject')) do
        local n = GetEntityArchetypeName(o)
        if (n:find('fnclink') or n:find('fence') or n:find('pris_bars')) and #(GetEntityCoords(o) - near) < r then
            local mn, mx = GetModelDimensions(GetEntityModel(o))
            local a, b
            if (mx.x - mn.x) >= (mx.y - mn.y) then
                local cy = (mn.y + mx.y) / 2
                a, b = GetOffsetFromEntityInWorldCoords(o, mn.x - 0.3, cy, 0.0), GetOffsetFromEntityInWorldCoords(o, mx.x + 0.3, cy, 0.0)
            else
                local cx = (mn.x + mx.x) / 2
                a, b = GetOffsetFromEntityInWorldCoords(o, cx, mn.y - 0.3, 0.0), GetOffsetFromEntityInWorldCoords(o, cx, mx.y + 0.3, 0.0)
            end
            lines[#lines + 1] = { a.x, a.y, b.x, b.y }
        end
    end
    return lines
end
local function cross(ax, ay, bx, by, cx, cy, dx, dy)
    local function o(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
    local d1, d2 = o(ax, ay, bx, by, cx, cy), o(ax, ay, bx, by, dx, dy)
    local d3, d4 = o(cx, cy, dx, dy, ax, ay), o(cx, cy, dx, dy, bx, by)
    return ((d1 > 0) ~= (d2 > 0)) and ((d3 > 0) ~= (d4 > 0))
end

local function survey()
    local S = C.Survey
    local seedObj = GetClosestObjectOfType(S.seedNear.x, S.seedNear.y, S.seedNear.z, S.seedSearch, S.seedModel, false, false, false)
    if seedObj == 0 then print('[gmc_prison] survey: the yard bench is not loaded yet') return nil end
    local b = GetEntityCoords(seedObj)
    -- start a couple of metres off the bench, on open ground
    local seed
    for _, off in ipairs({ { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 }, { 3, 3 }, { -3, -3 } }) do
        local gz = groundAt(b.x + off[1], b.y + off[2], b.z + 1.0)
        if gz and not ray(vector3(b.x + off[1], b.y + off[2], gz + 1.0), vector3(b.x + off[1], b.y + off[2], gz + 12.0), 1) then
            seed = vector3(b.x + off[1], b.y + off[2], gz) break
        end
    end
    if not seed then print('[gmc_prison] survey: no open ground next to the bench') return nil end
    local fences = fenceLines(seed, S.maxRange + 20.0)
    local function fenced(x, y, nx, ny)
        for _, f in ipairs(fences) do if cross(x, y, nx, ny, f[1], f[2], f[3], f[4]) then return true end end
        return false
    end
    local step = S.step
    local cells, seen, queue, head, rays = {}, { ['0:0'] = true }, { { 0, 0, seed.z } }, 1, 0
    local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    while head <= #queue and #cells < S.maxCells do
        local q = queue[head]
        head = head + 1
        local x, y, z = seed.x + q[1] * step, seed.y + q[2] * step, q[3]
        cells[#cells + 1] = vector3(x, y, z)
        for _, d in ipairs(DIRS) do
            local ni, nj = q[1] + d[1], q[2] + d[2]
            local k = ni .. ':' .. nj
            if not seen[k] then
                local nx, ny = seed.x + ni * step, seed.y + nj * step
                if #(vector2(nx, ny) - vector2(seed.x, seed.y)) < S.maxRange then
                    local nz = groundAt(nx, ny, z)
                    rays = rays + 1
                    if nz and math.abs(nz - z) < 0.7 and not fenced(x, y, nx, ny)
                        and not ray(vector3(x, y, z + 1.0), vector3(nx, ny, nz + 1.0))
                        and not ray(vector3(x, y, z + 0.45), vector3(nx, ny, nz + 0.45))
                        and not ray(vector3(nx, ny, nz + 1.0), vector3(nx, ny, nz + 12.0), 1) then
                        seen[k] = true
                        queue[#queue + 1] = { ni, nj, nz }
                    end
                    rays = rays + 3
                    if rays % 60 == 0 then Wait(0) end
                end
            end
        end
    end
    if #cells < 40 then print(('[gmc_prison] survey: only %d cells - not trusting it'):format(#cells)) return nil end
    local sx, sy, sz = 0.0, 0.0, 0.0
    for _, c in ipairs(cells) do sx, sy, sz = sx + c.x, sy + c.y, sz + c.z end
    local centre = vector3(sx / #cells, sy / #cells, sz / #cells)
    local spawn, best, reach = cells[1], 1e9, 0.0
    for _, c in ipairs(cells) do
        local d = #(c - centre)
        if d < best then spawn, best = c, d end
    end
    for _, c in ipairs(cells) do reach = math.max(reach, #(vector2(c.x, c.y) - vector2(spawn.x, spawn.y))) end
    local x1, x2, y1, y2 = 1e9, -1e9, 1e9, -1e9
    for _, c in ipairs(cells) do x1, x2, y1, y2 = math.min(x1, c.x), math.max(x2, c.x), math.min(y1, c.y), math.max(y2, c.y) end
    print(('[gmc_prison] yard measured: %d cells (%.0f m2), %d fence pieces, from the bench at %.1f %.1f, spawn %.1f %.1f %.2f, reaches %.0f m, box x %.0f..%.0f y %.0f..%.0f'):format(
        #cells, #cells * step * step, #fences, b.x, b.y, spawn.x, spawn.y, spawn.z, reach, x1, x2, y1, y2))
    if C.SurveyDump then
        for _, f in ipairs(fences) do print(('[yarddump] F %.2f %.2f %.2f %.2f'):format(f[1], f[2], f[3], f[4])) end
        local buf = {}
        for i, c in ipairs(cells) do
            buf[#buf + 1] = ('%.1f,%.1f'):format(c.x, c.y)
            if #buf == 150 or i == #cells then print('[yarddump] C ' .. table.concat(buf, ' ')) buf = {} end
        end
        for _, o in ipairs(GetGamePool('CPed')) do
            local n = GetEntityArchetypeName(o)
            if n:find('pris') and not IsEntityAMissionEntity(o) then local c = GetEntityCoords(o) print(('[yarddump] P %.1f %.1f'):format(c.x, c.y)) end
        end
        local me = GetEntityCoords(PlayerPedId())
        print(('[yarddump] ME %.1f %.1f'):format(me.x, me.y))
    end
    if #cells >= S.maxCells then print('[gmc_prison] survey: hit the cell limit - the yard is not closed off, not trusting it') return nil end
    TriggerServerEvent('gmc_prison:yard', { x = spawn.x, y = spawn.y, z = spawn.z, h = 0.0, r = reach + 12.0 })
    return { cells = cells, centre = centre, spawn = spawn, reach = reach }
end

local function nearestCell(p)
    local best, bd = yard.cells[1], 1e9
    for _, c in ipairs(yard.cells) do
        local d = #(vector2(c.x, c.y) - vector2(p.x, p.y))
        if d < bd then best, bd = c, d end
    end
    return best
end
local function cellsNear(p, r)
    local out = {}
    for _, c in ipairs(yard.cells) do if #(vector2(c.x, c.y) - vector2(p.x, p.y)) < r then out[#out + 1] = c end end
    return out
end
-- spots spread out over the yard: each as far as possible from the ones already picked
local function spreadSpots(n, minRoom, taken)
    local chosen = {}
    for _, t in ipairs(taken or {}) do chosen[#chosen + 1] = t end
    local start = #chosen
    -- only cells with room around them (not a narrow strip by the fence)
    local roomy = {}
    for i, c in ipairs(yard.cells) do
        if i % 3 == 0 and #cellsNear(c, 3.5) >= minRoom then roomy[#roomy + 1] = c end
    end
    if #roomy == 0 then roomy = yard.cells end
    if #chosen == 0 then chosen[1] = roomy[math.random(#roomy)] start = 0 end
    while #chosen - start < n do
        local best, bd = nil, -1
        for _, c in ipairs(roomy) do
            local md = 1e9
            for _, o in ipairs(chosen) do md = math.min(md, #(vector2(c.x, c.y) - vector2(o.x, o.y))) end
            if md > bd then best, bd = c, md end
        end
        chosen[#chosen + 1] = best
    end
    local out = {}
    for i = start + 1, #chosen do out[#out + 1] = chosen[i] end
    return out
end

-- ------------------------------------------------------------------ people
local function makePed(model, pos, heading, rel)
    if not GMC.loadModel(model) then return nil end
    local ped = CreatePed(4, model, pos.x, pos.y, pos.z, heading or math.random(0, 359) + 0.0, false, true)
    if not DoesEntityExist(ped) then return nil end
    SetEntityAsMissionEntity(ped, true, true)
    SetPedRandomComponentVariation(ped, 0)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 46, true) -- always fight, never run
    SetPedCombatAbility(ped, 1)
    SetPedMaxHealth(ped, 300)
    SetEntityHealth(ped, 300)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedSuffersCriticalHits(ped, false) -- no one-punch / one-shot deaths: they get knocked out (below)
    if rel then SetPedRelationshipGroupHash(ped, rel) end
    return ped
end

local function hangOut(ped)
    if alive(ped) then TaskStartScenarioInPlace(ped, pick(C.HangOut), 0, true) end
end

local function walkTo(ped, c, speed)
    if alive(ped) then TaskFollowNavMeshToCoord(ped, c.x, c.y, c.z + 1.0, speed or 1.0, 30000, 1.0, 0, 0.0) end
end

local function blipRadius(center, colour, name)
    local r = AddBlipForRadius(center.x, center.y, center.z, C.TurfRadius)
    SetBlipColour(r, colour) SetBlipAlpha(r, 110)
    local b = AddBlipForCoord(center.x, center.y, center.z)
    SetBlipSprite(b, 84) SetBlipColour(b, colour) SetBlipScale(b, 0.6) SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Yard: ' .. name) EndTextCommandSetBlipName(b)
    return { r, b }
end

-- how the crews feel about you: your own club's people back you; a prison boss is backed by all
local function applyRelations()
    local mine = myClub()
    local boss = rankAt(rep.title) >= rankAt('Prison boss')
    for _, c in ipairs(crews) do
        local rel = (c.g.id == mine or boss) and 1 or 3
        SetRelationshipBetweenGroups(rel, c.rel, `PLAYER`)
        SetRelationshipBetweenGroups(rel, `PLAYER`, c.rel)
    end
    if REL_GUARD and not riot then
        SetRelationshipBetweenGroups(3, REL_GUARD, `PLAYER`)
        SetRelationshipBetweenGroups(3, `PLAYER`, REL_GUARD)
    end
end

-- (2026-12-06, user: "when it's dark no inmates should be on the yard - all on the pod or in
-- their cell") lockdown hours (Config.Life.lockdown): the yard is empty but for the guards
local function yardNight()
    local t = GlobalState.gmcTime
    local L = Config.Life and Config.Life.lockdown
    if not t or not L then return false end
    return t.hour >= L.from or t.hour < L.to
end
local yardWasNight = nil

local function populate()
    yardWasNight = yardNight()
    yard = survey()
    if not yard then return false end
    REL_GUARD = REL_GUARD or select(2, AddRelationshipGroup('GMCP_GUARD'))
    local centres = spreadSpots(#C.Groups, 8)
    for i, g in ipairs(C.Groups) do
        local _, rel = AddRelationshipGroup('GMCP_' .. g.id)
        local center = centres[i]
        local crew = { g = g, rel = rel, center = center, members = {}, blips = blipRadius(center, g.colour, g.name) }
        local spots = cellsNear(center, 6.0)
        local count = yardWasNight and 0 or g.count * (C.YardCrowd or 1)
        for n = 1, count do
            if n % 6 == 0 then Wait(0) end
            local home = spots[(n - 1) % #spots + 1]
            local ped = makePed(pick(C.InmateModels), vector3(home.x, home.y, home.z + 1.0), nil, rel)
            if ped then
                TaskTurnPedToFaceCoord(ped, center.x, center.y, center.z, 1000)
                SetTimeout(1200, function() hangOut(ped) end)
                crew.members[#crew.members + 1] = { ped = ped, home = home }
            end
        end
        crews[#crews + 1] = crew
    end
    for n = 1, yardWasNight and 0 or C.Roamers * (C.YardCrowd or 1) do
        if n % 6 == 0 then Wait(0) end
        local c = pick(yard.cells)
        local ped = makePed(pick(C.InmateModels), vector3(c.x, c.y, c.z + 1.0))
        if ped then roamers[#roamers + 1] = ped walkTo(ped, pick(yard.cells)) end
    end
    local function guard(c, posted)
        local ped = makePed(C.GuardModel, vector3(c.x, c.y, c.z + 1.0), nil, REL_GUARD)
        if not ped then return end
        GiveWeaponToPed(ped, `WEAPON_PISTOL`, 60, true, false)       -- on the hip
        GiveWeaponToPed(ped, `WEAPON_NIGHTSTICK`, 1, false, true)    -- in hand
        SetPedArmour(ped, 50)
        if posted then TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_GUARD_STAND', 0, true) else walkTo(ped, pick(yard.cells)) end
        guards[#guards + 1] = { ped = ped, home = c, posted = posted }
    end
    for _, c in ipairs(spreadSpots(#C.Guards.posted, 6, centres)) do guard(c, true) end
    for _ = 1, C.Guards.patrols do guard(pick(yard.cells), false) end
    applyRelations()
    print(('[gmc_prison] yard filled: %d crews, %d roamers, %d guards'):format(#crews, #roamers, #guards))
    return true
end

local fightBlip = nil
local function clear()
    for _, c in ipairs(crews) do
        for _, m in ipairs(c.members) do if DoesEntityExist(m.ped) then DeleteEntity(m.ped) end end
        for _, b in ipairs(c.blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    end
    for _, p in ipairs(roamers) do if DoesEntityExist(p) then DeleteEntity(p) end end
    for _, g in ipairs(guards) do if DoesEntityExist(g.ped) then DeleteEntity(g.ped) end end
    if fightBlip then RemoveBlip(fightBlip) fightBlip = nil end
    crews, roamers, guards, fight, down, gunTaken = {}, {}, {}, nil, {}, {}
end

-- ------------------------------------------------------------------ crew fights
local function sideOf(crew, n)
    local out = {}
    for _, m in ipairs(crew.members) do if #out < n and alive(m.ped) then out[#out + 1] = m end end
    return out
end

local function startFight()
    if #crews < 2 then return end
    local me = GetEntityCoords(PlayerPedId())
    local byDist = {}
    for _, c in ipairs(crews) do byDist[#byDist + 1] = c end
    table.sort(byDist, function(x, y) return #(x.center - me) < #(y.center - me) end)
    local a = byDist[1]
    local b = byDist[math.random(2, math.min(3, #byDist))]
    local n = math.random(C.Fights.perSide[1], C.Fights.perSide[2])
    local sa, sb = sideOf(a, n), sideOf(b, n)
    if #sa == 0 or #sb == 0 then return end
    SetRelationshipBetweenGroups(5, a.rel, b.rel)
    SetRelationshipBetweenGroups(5, b.rel, a.rel)
    local mid = nearestCell((a.center + b.center) / 2)
    local fighters = {}
    local function charge(list, enemies)
        for i, m in ipairs(list) do
            ClearPedTasks(m.ped)
            SetPedCombatMovement(m.ped, 3)
            SetPedCombatRange(m.ped, 0)
            m.hp0 = GetEntityHealth(m.ped)
            walkTo(m.ped, vector3(mid.x + math.random(-2, 2), mid.y + math.random(-2, 2), mid.z), 3.0)
            m.target = enemies[(i - 1) % #enemies + 1].ped
            fighters[#fighters + 1] = m
        end
    end
    charge(sa, sb)
    charge(sb, sa)
    CreateThread(function()
        local t = GetGameTimer()
        local engaged = {}
        while fight and GetGameTimer() - t < 20000 do
            local left = 0
            for _, m in ipairs(fighters) do
                if not engaged[m] and alive(m.ped) then
                    left = left + 1
                    if #(GetEntityCoords(m.ped) - mid) < 7.0 or GetGameTimer() - t > 12000 then
                        engaged[m] = true
                        TaskCombatPed(m.ped, alive(m.target) and m.target or pick(fighters).ped, 0, 16)
                    end
                end
            end
            if left == 0 then break end
            Wait(250)
        end
    end)
    local responding = {}
    SetTimeout(8000, function()
        if not fight then return end
        table.sort(guards, function(x, y) return #(GetEntityCoords(x.ped) - mid) < #(GetEntityCoords(y.ped) - mid) end)
        for i = 1, math.min(3, #guards) do
            local gd = guards[i]
            if alive(gd.ped) then
                ClearPedTasks(gd.ped)
                TaskCombatPed(gd.ped, pick(fighters).ped, 0, 16)
                responding[#responding + 1] = gd
            end
        end
    end)
    if fightBlip then RemoveBlip(fightBlip) end
    fightBlip = AddBlipForCoord(mid.x, mid.y, mid.z)
    SetBlipSprite(fightBlip, 437) SetBlipColour(fightBlip, 1) SetBlipFlashes(fightBlip, true) SetBlipScale(fightBlip, 0.9)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Yard fight') EndTextCommandSetBlipName(fightBlip)
    fight = { a = a, b = b, fighters = fighters, guards = responding, mid = mid, untilT = GetGameTimer() + (C.Fights.lasts + 12) * 1000 }
    PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
    local mine = myClub()
    local extra = (a.g.id == mine or b.g.id == mine) and ' Your people are in it.' or ''
    local d = #(mid - me)
    GMC.notify('Yard', ('Fight! %s and %s are going at it %s. Guards are coming.%s'):format(a.g.name, b.g.name,
        d < 25.0 and 'right next to you' or ('%d m from you (flashing on your map)'):format(math.floor(d)), extra), 'warning', 8000)
    print(('[gmc_prison] fight: %s vs %s, %d+%d fighters, %.0f m from the player'):format(a.g.id, b.g.id, #sa, #sb, d))
end

local function goHome(ped, home, after)
    if not alive(ped) then return end
    ClearPedTasks(ped)
    walkTo(ped, home, 1.0)
    CreateThread(function()
        local t = GetGameTimer()
        while alive(ped) and #(GetEntityCoords(ped) - vector3(home.x, home.y, home.z + 1.0)) > 1.8 and GetGameTimer() - t < 25000 do Wait(500) end
        if after then after(ped) end
    end)
end

local function endFight()
    local f = fight
    fight = nil
    if fightBlip then RemoveBlip(fightBlip) fightBlip = nil end
    if not f then return end
    local hits = 0
    for _, m in ipairs(f.fighters) do
        if not alive(m.ped) or (m.hp0 and GetEntityHealth(m.ped) < m.hp0) then hits = hits + 1 end
    end
    SetRelationshipBetweenGroups(3, f.a.rel, f.b.rel)
    SetRelationshipBetweenGroups(3, f.b.rel, f.a.rel)
    for _, m in ipairs(f.fighters) do
        if alive(m.ped) then SetEntityHealth(m.ped, math.max(GetEntityHealth(m.ped), 200)) goHome(m.ped, m.home, hangOut) end
    end
    for _, gd in ipairs(f.guards) do
        if alive(gd.ped) then
            if gd.posted then goHome(gd.ped, gd.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end)
            else ClearPedTasks(gd.ped) walkTo(gd.ped, pick(yard.cells)) end
        end
    end
    print(('[gmc_prison] fight over: %d of %d fighters got hurt'):format(hits, #f.fighters))
    if hits > 0 then
        GMC.notify('Yard', ('Guards broke it up. %s and %s are back in their corners - for now.'):format(f.a.g.name, f.b.g.name), 'inform', 6000)
    else
        GMC.notify('Yard', ('The guards got between %s and %s before it went anywhere.'):format(f.a.g.name, f.b.g.name), 'inform', 6000)
    end
end

local function restock()
    for _, c in ipairs(crews) do
        for _, m in ipairs(c.members) do
            if not alive(m.ped) and not (DoesEntityExist(m.ped) and #(GetEntityCoords(m.ped) - GetEntityCoords(PlayerPedId())) < 40.0) then
                if DoesEntityExist(m.ped) then DeleteEntity(m.ped) end
                down[m.ped] = nil
                local ped = makePed(pick(C.InmateModels), vector3(m.home.x, m.home.y, m.home.z + 1.0), nil, c.rel)
                if ped then m.ped = ped hangOut(ped) end
            end
        end
    end
end

-- ------------------------------------------------------------------ main loop
CreateThread(function()
    local nextFight = GetGameTimer() + 30000
    local lastRestock, lastRoam, tryAt = 0, 0, 0
    while true do
        Wait(1000)
        local here = #(GetEntityCoords(PlayerPedId()) - C.Survey.seedNear) < C.ActiveRange
        local want = here or inJail()
        if want and not active and GetGameTimer() > tryAt then
            if populate() then
                active = true
                nextFight = GetGameTimer() + math.random(20, 45) * 1000
                local r = lib.callback.await('gmc_prison:rep', false)
                if r then rep = r applyRelations() end
            else
                clear()
                tryAt = GetGameTimer() + 10000 -- the yard isn't loaded yet; try again shortly
            end
        elseif not want and active then
            active = false
            clear()
        elseif active and not fight and not riot and yardWasNight ~= yardNight() then
            -- lockdown starts or ends: everybody goes in (or comes back out)
            print(('[gmc_prison] %s - yard %s'):format(yardNight() and 'lockdown' or 'doors open', yardNight() and 'emptied' or 'filling'))
            active = false
            clear()
        end
        if active then
            local now = GetGameTimer()
            if fight and now > fight.untilT then endFight() nextFight = now + math.random(C.Fights.everyMin, C.Fights.everyMax) * 1000 end
            if not fight and not riot and now > nextFight then startFight() end
            if not fight and now - lastRestock > 90000 then lastRestock = now restock() end
            if now - lastRoam > 15000 then
                lastRoam = now
                for _, p in ipairs(roamers) do if alive(p) and not IsPedInCombat(p, 0) and math.random() < 0.5 then walkTo(p, pick(yard.cells)) end end
                for _, g in ipairs(guards) do if not g.posted and alive(g.ped) and not IsPedInCombat(g.ped, 0) and math.random() < 0.4 then walkTo(g.ped, pick(yard.cells)) end end
            end
        end
    end
end)

-- ------------------------------------------------------------------ you, in the yard
local function everyone()
    local out = {}
    for _, c in ipairs(crews) do for _, m in ipairs(c.members) do out[#out + 1] = { ped = m.ped, crew = c, home = m.home } end end
    for _, p in ipairs(roamers) do out[#out + 1] = { ped = p } end
    return out
end

local function addWin(kind)
    local r = lib.callback.await('gmc_prison:win', false, kind)
    if not r then return end
    local prev = rep.title
    rep.wins, rep.title = r.wins, r.title
    if r.up then
        PlaySoundFrontend(-1, 'RANK_UP', 'HUD_AWARDS', true)
        local what = ({ Known = 'People in the yard know your name now.', Respected = 'The crews let you walk through their part of the yard now.',
            ['Shot caller'] = 'Nobody steps to you first any more.', ['Prison boss'] = 'You run the yard. Every crew in here backs you.' })[r.title] or ''
        GMC.notify('Prison rep: ' .. r.title, what .. (' (%d wins)'):format(r.wins), 'success', 10000)
        applyRelations()
    else
        GMC.notify('Yard', ('Put him down. Prison rep: %s (%d wins)'):format(prev, r.wins), 'success', 4000)
    end
end

-- guards break up YOUR fights; your wins count; a downed guard's gun; riots
CreateThread(function()
    local fightingSince, warned, warnedAt = nil, false, 0
    local shown = nil
    while true do
        local sleep = 500
        if active then
            local me = PlayerPedId()
            local pos = GetEntityCoords(me)
            local inFight = false
            -- inmates
            for _, e in ipairs(everyone()) do
                local ped = e.ped
                if DoesEntityExist(ped) then
                    local hitByMe = HasEntityBeenDamagedByEntity(ped, me, true)
                    if hitByMe or (alive(ped) and IsPedInCombat(ped, me)) then inFight = true end
                    local isDown = not alive(ped) or (IsPedRagdoll(ped) and GetEntityHealth(ped) <= 170) or ko[ped] ~= nil
                    if hitByMe and isDown and not down[ped] then
                        down[ped] = true
                        ClearEntityLastDamageEntity(ped)
                        CreateThread(function() addWin('inmate') end)
                    end
                end
            end
            -- guards
            local nearGun = nil
            for _, g in ipairs(guards) do
                local ped = g.ped
                if DoesEntityExist(ped) then
                    local hitByMe = HasEntityBeenDamagedByEntity(ped, me, true)
                    local isDown = not alive(ped) or (IsPedRagdoll(ped) and GetEntityHealth(ped) <= 170) or ko[ped] ~= nil
                    if hitByMe and isDown and not down[ped] then
                        down[ped] = true
                        CreateThread(function() addWin('guard') end)
                    end
                    if down[ped] and not gunTaken[ped] and #(GetEntityCoords(ped) - pos) < 1.8 then nearGun = ped end
                end
            end
            if nearGun and not IsPedInAnyVehicle(me, false) then
                sleep = 0
                if shown ~= 'gun' then GMC.prompt('[E] Take the guard\'s gun') shown = 'gun' end
                if IsControlJustReleased(0, 51) then
                    GMC.prompt(nil) shown = nil
                    gunTaken[nearGun] = true
                    if lib.callback.await('gmc_prison:takeGun', false) then
                        RemoveWeaponFromPed(nearGun, `WEAPON_PISTOL`)
                        GMC.notify('Yard', 'You pull the pistol off his belt. 12 rounds. Fire it and the whole prison comes down on you.', 'warning', 9000)
                    else
                        GMC.notify('Yard', 'His holster is empty.', 'error')
                    end
                end
            elseif shown == 'gun' then
                GMC.prompt(nil) shown = nil
            end
            -- the guards come and break up your fight
            if inFight and not riot then
                fightingSince = fightingSince or GetGameTimer()
                if GetGameTimer() - fightingSince > C.GuardResponse.after * 1000 and not warned then
                    warned, warnedAt = true, GetGameTimer()
                    table.sort(guards, function(x, y) return #(GetEntityCoords(x.ped) - pos) < #(GetEntityCoords(y.ped) - pos) end)
                    for i = 1, math.min(2, #guards) do
                        local g = guards[i]
                        if alive(g.ped) and not down[g.ped] then
                            ClearPedTasks(g.ped)
                            TaskGoToEntity(g.ped, me, 20000, 2.0, 3.0, 0, 0)
                        end
                    end
                    CreateThread(function()
                        local t = GetGameTimer()
                        local g = guards[1]
                        while GetGameTimer() - t < 20000 and g and alive(g.ped) and #(GetEntityCoords(g.ped) - GetEntityCoords(PlayerPedId())) > C.GuardResponse.warnRadius do Wait(300) end
                        GMC.notify('Guard', '"BREAK IT UP! Everybody back to your corners!"', 'error', 6000)
                        for _, e in ipairs(everyone()) do
                            if alive(e.ped) and IsPedInCombat(e.ped, PlayerPedId()) then
                                if e.home then goHome(e.ped, e.home, hangOut) else ClearPedTasks(e.ped) walkTo(e.ped, pick(yard.cells)) end
                            end
                            if DoesEntityExist(e.ped) then ClearEntityLastDamageEntity(e.ped) end
                        end
                        warnedAt = GetGameTimer()
                    end)
                elseif warned and GetGameTimer() - warnedAt > 2500 and GetGameTimer() - warnedAt < 15000 then
                    -- kept swinging after the warning: the nightsticks come out
                    for i = 1, math.min(2, #guards) do
                        local g = guards[i]
                        if alive(g.ped) and not down[g.ped] and not IsPedInCombat(g.ped, me) then
                            SetRelationshipBetweenGroups(5, REL_GUARD, `PLAYER`)
                            TaskCombatPed(g.ped, me, 0, 16)
                        end
                    end
                end
            elseif not inFight and fightingSince and GetGameTimer() - (warnedAt or 0) > 15000 then
                fightingSince, warned = nil, false
                if not riot then
                    SetRelationshipBetweenGroups(3, REL_GUARD, `PLAYER`)
                    for _, g in ipairs(guards) do
                        if alive(g.ped) and IsPedInCombat(g.ped, me) then
                            ClearPedTasks(g.ped)
                            if g.posted then goHome(g.ped, g.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end) end
                        end
                    end
                end
            end
            -- a gun goes off in the yard: RIOT
            if IsPedShooting(me) and not riot then
                riot = { untilT = GetGameTimer() + C.Riot.calmAfter * 1000 }
                CreateThread(function()
                    local left = lib.callback.await('gmc_prison:riot', false)
                    GMC.notify('RIOT', ('Shots in the yard. Every guard is coming for you.%s'):format(left and (' (+%d min on your sentence)'):format(C.Riot.extraSeconds // 60) or ''), 'error', 10000)
                end)
                PlaySoundFrontend(-1, 'Out_Of_Area', 'DLC_Lowrider_Relay_Race_Sounds', true)
                SetRelationshipBetweenGroups(5, REL_GUARD, `PLAYER`)
                SetRelationshipBetweenGroups(5, `PLAYER`, REL_GUARD)
                for _, g in ipairs(guards) do
                    if alive(g.ped) and not down[g.ped] then
                        ClearPedTasks(g.ped)
                        SetCurrentPedWeapon(g.ped, `WEAPON_PISTOL`, true)
                        TaskCombatPed(g.ped, me, 0, 16)
                    end
                end
                for _, e in ipairs(everyone()) do if alive(e.ped) and not IsPedInCombat(e.ped, me) then ClearPedTasks(e.ped) TaskCower(e.ped, 15000) end end
            elseif riot and (IsEntityDead(me) or (GetGameTimer() > riot.untilT and not IsPedShooting(me))) then
                riot = nil
                SetRelationshipBetweenGroups(3, REL_GUARD, `PLAYER`)
                SetRelationshipBetweenGroups(3, `PLAYER`, REL_GUARD)
                for _, g in ipairs(guards) do
                    if alive(g.ped) then
                        ClearPedTasks(g.ped)
                        SetCurrentPedWeapon(g.ped, `WEAPON_NIGHTSTICK`, true)
                        if g.posted then goHome(g.ped, g.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end) end
                    end
                end
                if not IsEntityDead(me) then GMC.notify('Yard', 'The riot burns out. The guards go back to their posts - for now.', 'inform', 7000) end
            elseif riot and IsPedShooting(me) then
                riot.untilT = GetGameTimer() + C.Riot.calmAfter * 1000
            end
        end
        Wait(sleep)
    end
end)

-- Walking into another crew's part of the yard -----------------------------
CreateThread(function()
    local inCrew, timer, told = nil, 0, false
    while true do
        Wait(1000)
        if active and #crews > 0 then
            local ped = PlayerPedId()
            local p = GetEntityCoords(ped)
            local here = nil
            for _, c in ipairs(crews) do if #(p - c.center) < C.TurfRadius then here = c break end end
            if here ~= inCrew then inCrew, timer, told = here, 0, false end
            if here and not IsEntityDead(ped) then
                timer = timer + 1
                local r = rankAt(rep.title)
                if here.g.id == myClub() then
                    if not told then told = true GMC.notify(here.g.name, 'Your people. Nobody touches you over here.', 'success', 6000) end
                elseif r >= rankAt('Respected') then
                    if not told then told = true GMC.notify(here.g.name, ('They nod at you and let you through. (%s)'):format(rep.title), 'inform', 5000) end
                elseif timer == C.Trespass.warnAfter then
                    GMC.notify(here.g.name, ('"This is %s yard. Keep walking."'):format(here.g.name), 'error', 6000)
                elseif timer == C.Trespass.jumpAfter then
                    GMC.notify(here.g.name, '"Told you."', 'error', 4000)
                    local n = 0
                    for _, m in ipairs(here.members) do
                        if n < 2 and alive(m.ped) then
                            n = n + 1
                            ClearPedTasks(m.ped)
                            TaskCombatPed(m.ped, ped, 0, 16)
                            local mp = m
                            SetTimeout(20000, function() goHome(mp.ped, mp.home, hangOut) end)
                        end
                    end
                    timer = -25
                end
            end
        end
    end
end)

-- ------------------------------------------------------------------ knocked out, not dead
-- (2026-12-06, user: "there are dead men everywhere in the jail and nobody came to pick them
-- up, and they shouldn't be dead they should just be knocked out"). Anybody in the yard who
-- drops low goes down for 20-35 s, then gets up and goes back to his spot. Somebody who still
-- ends up dead (shot in a riot) gets carried off by two guards.
local KO_AT = 160
local collecting = {} -- dead ped -> true
local function allPeople()
    local out = {}
    for _, e in ipairs(everyone()) do out[#out + 1] = e end
    for _, g in ipairs(guards) do out[#out + 1] = { ped = g.ped, guard = g } end
    return out
end
local function wakeUp(e)
    local ped = e.ped
    ko[ped] = nil
    if not DoesEntityExist(ped) then return end
    SetEntityInvincible(ped, false)
    SetEntityHealth(ped, 230)
    ClearPedTasksImmediately(ped)
    down[ped] = nil
    ClearEntityLastDamageEntity(ped)
    if e.guard then
        if e.guard.posted then goHome(ped, e.guard.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end)
        else walkTo(ped, pick(yard.cells)) end
    elseif e.home then goHome(ped, e.home, hangOut)
    else walkTo(ped, pick(yard.cells)) end
end
local function carryOff(body)
    collecting[body] = true
    CreateThread(function()
        Wait(math.random(25000, 40000))
        if not DoesEntityExist(body) then collecting[body] = nil return end
        local at = GetEntityCoords(body)
        local crew = {}
        table.sort(guards, function(x, y) return #(GetEntityCoords(x.ped) - at) < #(GetEntityCoords(y.ped) - at) end)
        for _, g in ipairs(guards) do
            if #crew < 2 and alive(g.ped) and not ko[g.ped] and not IsPedInCombat(g.ped, 0) then crew[#crew + 1] = g end
        end
        for i, g in ipairs(crew) do
            ClearPedTasks(g.ped)
            TaskGoToCoordAnyMeans(g.ped, at.x + (i == 1 and 0.8 or -0.8), at.y, at.z, 1.5, 0, false, 786603, 0.0)
        end
        local t = GetGameTimer()
        while #crew > 0 and GetGameTimer() - t < 30000 and DoesEntityExist(crew[1].ped) and #(GetEntityCoords(crew[1].ped) - at) > 2.2 do Wait(400) end
        for _, g in ipairs(crew) do if alive(g.ped) then TaskStartScenarioInPlace(g.ped, 'CODE_HUMAN_MEDIC_KNEEL', 0, true) end end
        Wait(7000)
        if DoesEntityExist(body) then
            for a = 255, 0, -25 do SetEntityAlpha(body, a, false) Wait(60) end
            DeleteEntity(body)
        end
        for _, g in ipairs(crew) do
            if alive(g.ped) then
                ClearPedTasks(g.ped)
                if g.posted then goHome(g.ped, g.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end)
                else walkTo(g.ped, pick(yard.cells)) end
            end
        end
        collecting[body] = nil
    end)
end
-- the game's own inmates who die in the yard get carried off too
CreateThread(function()
    while true do
        Wait(3000)
        if active and yard then
            for _, ped in ipairs(GetGamePool('CPed')) do
                if not IsPedAPlayer(ped) and IsPedHuman(ped) and IsPedDeadOrDying(ped, true) and not collecting[ped]
                    and #(GetEntityCoords(ped) - yard.spawn) < yard.reach + 10.0 then
                    carryOff(ped)
                end
            end
        end
    end
end)
CreateThread(function()
    while true do
        if active and yard then
            local now = GetGameTimer()
            for _, e in ipairs(allPeople()) do
                local ped = e.ped
                if DoesEntityExist(ped) then
                    if IsPedDeadOrDying(ped, true) then
                        if not collecting[ped] then carryOff(ped) end
                    elseif ko[ped] then
                        if now > ko[ped] then wakeUp(e)
                        elseif not IsPedRagdoll(ped) then SetPedToRagdoll(ped, 6000, 6000, 0, false, false, false) end
                    elseif GetEntityHealth(ped) <= KO_AT then
                        ko[ped] = now + math.random(20000, 35000)
                        SetEntityHealth(ped, KO_AT)
                        SetEntityInvincible(ped, true)
                        ClearPedTasksImmediately(ped)
                        SetPedToRagdoll(ped, 6000, 6000, 0, false, false, false)
                    end
                end
            end
            Wait(0)
        else
            Wait(1000)
        end
    end
end)

-- (2026-12-06) somebody's going over the fence: the guards who can, run him down
AddEventHandler('gmc_law:escapeAttempt', function()
    if not active then return end
    local me = PlayerPedId()
    SetRelationshipBetweenGroups(5, REL_GUARD, `PLAYER`)
    for _, g in ipairs(guards) do
        if alive(g.ped) and not ko[g.ped] then ClearPedTasks(g.ped) TaskCombatPed(g.ped, me, 0, 16) end
    end
    SetTimeout(45000, function()
        if riot then return end
        SetRelationshipBetweenGroups(3, REL_GUARD, `PLAYER`)
        for _, g in ipairs(guards) do
            if alive(g.ped) and IsPedInCombat(g.ped, PlayerPedId()) then
                ClearPedTasks(g.ped)
                if g.posted then goHome(g.ped, g.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end)
                else walkTo(g.ped, pick(yard.cells)) end
            end
        end
    end)
end)

-- /prisonrep: where you stand in the yard
RegisterCommand('prisonrep', function()
    local r = lib.callback.await('gmc_prison:rep', false)
    if r then rep = r GMC.notify('Prison rep', ('%s - %d wins (%d guards)'):format(r.title, r.wins, r.guards), 'inform', 7000) end
end, false)

exports('Rep', function() return rep end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then GMC.prompt(nil) clear() end
end)

-- (2026-12-06) for life_client.lua: the people in the yard and your standing
function PrisonPeople() return active and everyone() or {} end
function PrisonTitle() return rep.title end
function PrisonIsKO(ped) return ko[ped] ~= nil end
