-- Bolingbroke comes alive while you're locked up (or close by):
-- crews of inmates holding their own part of the yard, inmates walking around,
-- guards posted and on patrol, and fights breaking out between crews.
local C = Config
local YARD = C.Yard

local active = false
local crews = {}     -- { g, center, members = { {ped, home} }, blips = {} }
local roamers, guards = {}, {}
local fight = nil    -- { a, b, fighters = {}, guards = {}, untilT }

local REL_GUARD = nil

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

local function snap(x, y, z)
    local ok, p = GetSafeCoordForPed(x, y, z + 1.0, true, 16)
    if ok and #(vector2(p.x, p.y) - vector2(x, y)) < 12.0 then return p end
    return vector3(x, y, GMC.groundZ(x, y, z))
end

local function pick(t) return t[math.random(#t)] end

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
    if rel then SetPedRelationshipGroupHash(ped, rel) end
    return ped
end

local function hangOut(ped)
    if DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) then
        TaskStartScenarioInPlace(ped, pick(C.HangOut), 0, true)
    end
end

local function blipRadius(center, colour, name)
    local r = AddBlipForRadius(center.x, center.y, center.z, C.TurfRadius)
    SetBlipColour(r, colour) SetBlipAlpha(r, 110)
    local b = AddBlipForCoord(center.x, center.y, center.z)
    SetBlipSprite(b, 84) SetBlipColour(b, colour) SetBlipScale(b, 0.6) SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Yard: ' .. name) EndTextCommandSetBlipName(b)
    return { r, b }
end

-- Fill the prison ----------------------------------------------------------
local function populate()
    local mine = myClub()
    REL_GUARD = REL_GUARD or select(2, AddRelationshipGroup('GMCP_GUARD'))
    for _, g in ipairs(C.Groups) do
        local _, rel = AddRelationshipGroup('GMCP_' .. g.id)
        SetRelationshipBetweenGroups(g.id == mine and 1 or 3, rel, `PLAYER`)
        SetRelationshipBetweenGroups(g.id == mine and 1 or 3, `PLAYER`, rel)
        local center = snap(YARD.x + g.offset.x, YARD.y + g.offset.y, YARD.z)
        local crew = { g = g, rel = rel, center = center, members = {}, blips = blipRadius(center, g.colour, g.name) }
        for n = 1, g.count do
            local a = math.rad(n * (360 / g.count) + math.random(-20, 20))
            local home = snap(center.x + math.cos(a) * 3.0, center.y + math.sin(a) * 3.0, center.z)
            local ped = makePed(pick(C.InmateModels), home, nil, rel)
            if ped then
                TaskTurnPedToFaceCoord(ped, center.x, center.y, center.z, 1000)
                SetTimeout(1200, function() hangOut(ped) end)
                crew.members[#crew.members + 1] = { ped = ped, home = home }
            end
        end
        crews[#crews + 1] = crew
    end
    for _ = 1, C.Roamers do
        local a = math.rad(math.random(0, 359))
        local p = snap(YARD.x + math.cos(a) * 15.0, YARD.y + math.sin(a) * 15.0, YARD.z)
        local ped = makePed(pick(C.InmateModels), p)
        if ped then
            TaskWanderInArea(ped, YARD.x, YARD.y, YARD.z, C.RoamRadius, 2.0, 6.0)
            roamers[#roamers + 1] = ped
        end
    end
    local function guard(pos, posted)
        local ped = makePed(C.GuardModel, pos, nil, REL_GUARD)
        if not ped then return end
        GiveWeaponToPed(ped, `WEAPON_NIGHTSTICK`, 1, false, true)
        SetPedArmour(ped, 50)
        if posted then TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_GUARD_STAND', 0, true)
        else TaskWanderInArea(ped, YARD.x, YARD.y, YARD.z, C.RoamRadius, 3.0, 8.0) end
        guards[#guards + 1] = { ped = ped, home = pos, posted = posted }
    end
    for _, o in ipairs(C.Guards.posted) do guard(snap(YARD.x + o.x, YARD.y + o.y, YARD.z), true) end
    for n = 1, C.Guards.patrols do
        local a = math.rad(n * 120)
        guard(snap(YARD.x + math.cos(a) * 20.0, YARD.y + math.sin(a) * 20.0, YARD.z), false)
    end
    print(('[gmc_prison] yard filled: %d crews, %d roamers, %d guards'):format(#crews, #roamers, #guards))
end

local function clear()
    for _, c in ipairs(crews) do
        for _, m in ipairs(c.members) do if DoesEntityExist(m.ped) then DeleteEntity(m.ped) end end
        for _, b in ipairs(c.blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    end
    for _, p in ipairs(roamers) do if DoesEntityExist(p) then DeleteEntity(p) end end
    for _, g in ipairs(guards) do if DoesEntityExist(g.ped) then DeleteEntity(g.ped) end end
    crews, roamers, guards, fight = {}, {}, {}, nil
end

-- Fights -------------------------------------------------------------------
local function alive(ped) return DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) end

local function sideOf(crew, n)
    local out = {}
    for _, m in ipairs(crew.members) do
        if #out < n and alive(m.ped) then out[#out + 1] = m end
    end
    return out
end

local function startFight()
    if #crews < 2 then return end
    local a = crews[math.random(#crews)]
    local b
    repeat b = crews[math.random(#crews)] until b ~= a
    local n = math.random(C.Fights.perSide[1], C.Fights.perSide[2])
    local sa, sb = sideOf(a, n), sideOf(b, n)
    if #sa == 0 or #sb == 0 then return end
    SetRelationshipBetweenGroups(5, a.rel, b.rel)
    SetRelationshipBetweenGroups(5, b.rel, a.rel)
    local fighters = {}
    for _, m in ipairs(sa) do ClearPedTasks(m.ped) TaskCombatPed(m.ped, pick(sb).ped, 0, 16) fighters[#fighters + 1] = m end
    for _, m in ipairs(sb) do ClearPedTasks(m.ped) TaskCombatPed(m.ped, pick(sa).ped, 0, 16) fighters[#fighters + 1] = m end
    -- the closest guards come running
    local mid = (a.center + b.center) / 2
    table.sort(guards, function(x, y) return #(GetEntityCoords(x.ped) - mid) < #(GetEntityCoords(y.ped) - mid) end)
    local responding = {}
    for i = 1, math.min(3, #guards) do
        local gd = guards[i]
        if alive(gd.ped) then
            ClearPedTasks(gd.ped)
            TaskCombatPed(gd.ped, pick(fighters).ped, 0, 16)
            responding[#responding + 1] = gd
        end
    end
    fight = { a = a, b = b, fighters = fighters, guards = responding, untilT = GetGameTimer() + C.Fights.lasts * 1000 }
    PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
    local mine = myClub()
    local extra = (a.g.id == mine or b.g.id == mine) and ' Your people are in it.' or ''
    GMC.notify('Yard', ('Fight! %s and %s are going at it. Guards are coming.%s'):format(a.g.name, b.g.name, extra), 'warning', 8000)
end

local function goHome(ped, home, after)
    if not alive(ped) then return end
    ClearPedTasks(ped)
    TaskGoStraightToCoord(ped, home.x, home.y, home.z, 1.0, 20000, 0.0, 0.5)
    CreateThread(function()
        local t = GetGameTimer()
        while alive(ped) and #(GetEntityCoords(ped) - home) > 1.5 and GetGameTimer() - t < 20000 do Wait(500) end
        if after then after(ped) end
    end)
end

local function endFight()
    local f = fight
    fight = nil
    if not f then return end
    SetRelationshipBetweenGroups(3, f.a.rel, f.b.rel)
    SetRelationshipBetweenGroups(3, f.b.rel, f.a.rel)
    for _, m in ipairs(f.fighters) do
        if alive(m.ped) then
            SetEntityHealth(m.ped, math.max(GetEntityHealth(m.ped), 200))
            goHome(m.ped, m.home, hangOut)
        end
    end
    for _, gd in ipairs(f.guards) do
        if alive(gd.ped) then
            if gd.posted then goHome(gd.ped, gd.home, function(p) TaskStartScenarioInPlace(p, 'WORLD_HUMAN_GUARD_STAND', 0, true) end)
            else ClearPedTasks(gd.ped) TaskWanderInArea(gd.ped, YARD.x, YARD.y, YARD.z, C.RoamRadius, 3.0, 8.0) end
        end
    end
    GMC.notify('Yard', ('Guards broke it up. %s and %s are back in their corners - for now.'):format(f.a.g.name, f.b.g.name), 'inform', 6000)
end

-- Replace inmates who got carried off (dead or knocked out cold)
local function restock()
    for _, c in ipairs(crews) do
        for _, m in ipairs(c.members) do
            if not alive(m.ped) then
                if DoesEntityExist(m.ped) then DeleteEntity(m.ped) end
                local ped = makePed(pick(C.InmateModels), m.home, nil, c.rel)
                if ped then m.ped = ped hangOut(ped) end
            end
        end
    end
end

-- Main loop ------------------------------------------------------------------
CreateThread(function()
    local nextFight = GetGameTimer() + 30000
    local lastRestock = 0
    while true do
        Wait(1000)
        local near = #(GetEntityCoords(PlayerPedId()) - YARD) < C.ActiveRange
        local want = near or inJail()
        if want and not active then
            active = true
            populate()
            nextFight = GetGameTimer() + math.random(20, 45) * 1000
        elseif not want and active then
            active = false
            clear()
        end
        if active then
            local now = GetGameTimer()
            if fight and now > fight.untilT then endFight() nextFight = now + math.random(C.Fights.everyMin, C.Fights.everyMax) * 1000 end
            if not fight and now > nextFight then startFight() end
            if not fight and now - lastRestock > 90000 then lastRestock = now restock() end
        end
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
                if here.g.id == myClub() then
                    if not told then told = true GMC.notify(here.g.name, 'Your people. Nobody touches you over here.', 'success', 6000) end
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
                    timer = -25 -- they let it go for a bit after that
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clear() end
end)
