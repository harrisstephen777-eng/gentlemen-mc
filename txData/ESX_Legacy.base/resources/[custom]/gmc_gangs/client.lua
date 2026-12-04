local C = Config
local S = nil                 -- state from the server
local hoods = {}              -- gangId -> { peds = {}, boss, group, stance, reported = {} }
local GANG = {}
for _, g in ipairs(C.Gangs) do GANG[g.id] = g end

local function say(text, kind, title) GMC.notify(title or 'Gangs', text, kind or 'inform', 10000) end

local feudFor = nil
local releaseOpen = nil
local tagged = {}            -- ped -> { key, role }  (people in a feud; their deaths are counted)

local function gangState(id)
    if not S then return nil end
    for _, g in ipairs(S.gangs) do if g.id == id then return g end end
end

local function refresh()
    local r = lib.callback.await('gmc_gangs:state', false)
    if r then S = r end
    return S
end
RegisterNetEvent('gmc_gangs:refresh', function() refresh() end)

-- territory blips: a tinted area plus a name
CreateThread(function()
    for _, g in ipairs(C.Gangs) do
        local area = AddBlipForRadius(g.center.x, g.center.y, g.center.z, g.radius)
        SetBlipColour(area, g.colour) SetBlipAlpha(area, 90)
        local b = AddBlipForCoord(g.center.x, g.center.y, g.center.z)
        SetBlipSprite(b, 84) SetBlipColour(b, g.colour) SetBlipScale(b, 0.8) SetBlipAsShortRange(b, true)
        BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName(('%s (%s)'):format(g.name, g.hood)) EndTextCommandSetBlipName(b)
    end
    Wait(6000)
    refresh()
    while true do
        Wait(30000)
        refresh()
    end
end)

-- ------------------------------------------------------------------ the people on the corner
local function walkable(c, spread)
    for _ = 1, 6 do
        local x, y = c.x + math.random(-spread, spread), c.y + math.random(-spread, spread)
        local z = GMC.groundZ(x, y, c.z + 20.0)
        local ok, safe = GetSafeCoordForPed(x, y, z, true, 16)
        if ok then return safe end
    end
end

local function groupFor(g)
    local _, grp = AddRelationshipGroup('GMC_GANG_' .. g.id:upper())
    return grp
end

local function applyStance(h, stance)
    h.stance = stance
    local rel = stance == 'ally' and 1 or (stance == 'enemy' and 5 or 3)
    SetRelationshipBetweenGroups(rel, h.group, `PLAYER`)
    SetRelationshipBetweenGroups(rel, `PLAYER`, h.group)
end

local function clearHood(id)
    local h = hoods[id]
    if not h then return end
    for _, p in ipairs(h.peds) do if DoesEntityExist(p) then DeleteEntity(p) end end
    hoods[id] = nil
end

local function makeGangPed(g, at, h)
    local model = g.models[math.random(#g.models)]
    if not IsModelInCdimage(model) or not GMC.loadModel(model) then model = `g_m_y_mexgoon_01` GMC.loadModel(model) end
    local ped = CreatePed(4, model, at.x, at.y, at.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(model)
    SetPedRelationshipGroupHash(ped, h.group)
    GiveWeaponToPed(ped, math.random() < 0.3 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`, 120, false, false)
    SetPedAccuracy(ped, 25)
    SetPedCombatAttributes(ped, 46, true)
    SetPedDropsWeaponsWhenDead(ped, false)
    return ped
end

local function fillHood(g)
    local st = gangState(g.id)
    local h = { peds = {}, group = groupFor(g), reported = {} }
    hoods[g.id] = h
    applyStance(h, st and st.stance or 'neutral')
    local acts = { 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_SMOKING_POT' }
    local spot = walkable(g.center, 8)
    if spot then
        h.boss = makeGangPed(g, spot, h)
        SetBlockingOfNonTemporaryEvents(h.boss, true)
        SetEntityInvincible(h.boss, true)
        TaskStartScenarioInPlace(h.boss, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
        h.peds[#h.peds + 1] = h.boss
        h.bossAt = spot
    end
    for i = 1, C.Hangers do
        local at = walkable(g.center, math.floor(g.radius * 0.45))
        if at then
            local ped = makeGangPed(g, at, h)
            TaskStartScenarioInPlace(ped, acts[(i - 1) % #acts + 1], 0, true)
            h.peds[#h.peds + 1] = ped
        end
    end
end

CreateThread(function()
    local inside = nil
    while true do
        Wait(1500)
        local p = GetEntityCoords(PlayerPedId())
        local nowIn = nil
        for _, g in ipairs(C.Gangs) do
            local d = #(p - g.center)
            local gst = gangState(g.id)
            local quiet = gst and (gst.wiped or (gst.stance == 'enemy' and feudFor and feudFor('gang:' .. g.id)))
            if quiet and hoods[g.id] then clearHood(g.id) end
            if d < g.radius + 90.0 and not quiet then
                if not hoods[g.id] then fillHood(g) end
            elseif d > g.radius + 140.0 and hoods[g.id] then
                clearHood(g.id)
            end
            if d < g.radius then nowIn = g end
            local h = hoods[g.id]
            if h then
                local st = gangState(g.id)
                local stance = st and st.stance or 'neutral'
                if h.stance ~= stance then applyStance(h, stance) end
                for _, ped in ipairs(h.peds) do
                    if DoesEntityExist(ped) then
                        if IsPedDeadOrDying(ped, true) then
                            if not h.reported[ped] and GetPedSourceOfDeath(ped) == PlayerPedId() then
                                h.reported[ped] = true
                                TriggerServerEvent('gmc_gangs:killed', g.id)
                            end
                        elseif stance == 'enemy' and ped ~= h.boss and #(GetEntityCoords(ped) - p) < 35.0 and not IsPedInCombat(ped, PlayerPedId()) then
                            ClearPedTasks(ped)
                            TaskCombatPed(ped, PlayerPedId(), 0, 16)
                        end
                    end
                end
            end
        end
        if nowIn ~= inside then
            inside = nowIn
            if nowIn then
                local st = gangState(nowIn.id)
                local stance = st and st.stance or 'neutral'
                local line = st and st.member and 'This is your set. Welcome home.' or ({ ally = 'They ride with your club - you\'re safe here.', enemy = 'They\'re at war with your club. Watch yourself.',
                    neutral = 'Keep your business polite.' })[stance]
                say(('%s turf. %s'):format(nowIn.name, line), stance == 'enemy' and 'error' or (stance == 'ally' and 'success' or 'inform'), nowIn.hood)
            end
        end
    end
end)

-- ------------------------------------------------------------------ deliveries to the boss
local function ordersFor(gangId)
    local out = {}
    for _, r in ipairs(S and S.requests or {}) do if r.gang == gangId then out[#out + 1] = r end end
    return out
end

local function deliver(gangId)
    refresh()
    local list = ordersFor(gangId)
    local g = GANG[gangId]
    if #list == 0 then say(('%s: "You got nothing for me. When we need something, your phone will ring."'):format(g.boss), 'inform', g.name) return end
    local opts = {}
    for _, r in ipairs(list) do
        opts[#opts + 1] = { label = ('%d %s%s of %s - $%d'):format(r.qty, r.unit, r.qty == 1 and '' or 's', r.label, r.pay), value = r.id,
            description = ('You have %d in your stash. %d hours left.'):format(r.have, r.hoursLeft) }
    end
    local id = GMC.choose(('%s - %s'):format(g.boss, g.name), opts)
    if not id then return end
    local ok, msg = lib.callback.await('gmc_gangs:deliver', false, id)
    if ok and GMC.loadAnimDict('mp_common') then
        TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 50, 0, false, false, false)
        PlaySoundFrontend(-1, 'PROPERTY_PURCHASE', 'HUD_AWARDS', true)
    end
    say(msg, ok and 'success' or 'error', g.name)
    refresh()
end

CreateThread(function()
    local shown = nil
    while true do
        local sleep = 500
        local prompt, gid = nil, nil
        local ped = PlayerPedId()
        if not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            for id, h in pairs(hoods) do
                if h.boss and DoesEntityExist(h.boss) and #(GetEntityCoords(ped) - GetEntityCoords(h.boss)) < 2.5 then
                    local g = GANG[id]
                    if h.stance ~= 'enemy' then
                        local n = #ordersFor(id)
                        prompt = n > 0 and ('[E] %s (%s): bring the order'):format(g.boss, g.name) or ('[E] Talk to %s (%s)'):format(g.boss, g.name)
                        gid = id
                    end
                end
            end
        end
        if prompt then
            sleep = 0
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil deliver(gid) end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ a gang asks you in
local function answerRecruit()
    refresh()
    if not S or not S.offer then return end
    local g = GANG[S.offer]
    local warn = S.offerWarn and ('%s doesn\'t ride with them - your club will want a word.'):format(S.offerWarn) or 'You can wear a patch and their colors as long as your club and they are allies.'
    local pick = GMC.choose(('%s wants you in the %s'):format(g.boss, g.name), {
        { label = 'Claim the set', value = 'yes', description = warn },
        { label = 'Turn them down', value = 'no', description = 'They\'ll take it personally, a little.' },
        { label = 'Think about it', value = nil, description = 'Answer later from Phone > Gangs.' },
    })
    if not pick then return end
    local ok, msg = lib.callback.await('gmc_gangs:answerRecruit', false, pick == 'yes')
    say(msg, ok and (pick == 'yes' and 'success' or 'inform') or 'error', g.name)
    refresh()
end

RegisterNetEvent('gmc_gangs:recruit', function(gid)
    local g = GANG[gid]
    if not g then return end
    PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
    say(('%s: "You been looking out for us. The %s could use somebody like you." Phone > Gangs to answer.'):format(g.boss, g.name), 'success', g.name)
    refresh()
end)

-- ------------------------------------------------------------------ bikers (sit-downs and hit crews)
local _, CLUBREL = AddRelationshipGroup('GMC_GANGS_CLUB')
local meeting = nil          -- { peds = {}, leader }
local meetBlip = nil

local function biker(at, heading, key)
    local list = C.Meeting.bikers
    if key and key:sub(1, 5) == 'gang:' and GANG[key:sub(6)] then list = GANG[key:sub(6)].models end
    local m = list[math.random(#list)]
    if not GMC.loadModel(m) then return nil end
    local ped = CreatePed(4, m, at.x, at.y, at.z, heading or 0.0, false, true)
    SetModelAsNoLongerNeeded(m)
    SetPedRelationshipGroupHash(ped, CLUBREL)
    SetPedAccuracy(ped, 35)
    SetPedCombatAttributes(ped, 46, true)
    SetPedDropsWeaponsWhenDead(ped, false)
    return ped
end

local function attack(peds)
    SetRelationshipBetweenGroups(5, CLUBREL, `PLAYER`)
    SetRelationshipBetweenGroups(5, `PLAYER`, CLUBREL)
    for i, p in ipairs(peds) do
        if DoesEntityExist(p) then
            SetEntityInvincible(p, false)
            SetBlockingOfNonTemporaryEvents(p, false)
            GiveWeaponToPed(p, i % 3 == 0 and `WEAPON_SAWNOFFSHOTGUN` or (i % 2 == 0 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`), 250, false, true)
            ClearPedTasksImmediately(p)
            TaskCombatPed(p, PlayerPedId(), 0, 16)
        end
    end
end

local function clearMeeting()
    if not meeting then return end
    for _, p in ipairs(meeting.peds) do if DoesEntityExist(p) then DeleteEntity(p) end end
    meeting = nil
end

local function releaseLater(peds)
    CreateThread(function()
        Wait(240000)
        for _, p in ipairs(peds) do if DoesEntityExist(p) then SetPedAsNoLongerNeeded(p) end end
    end)
end

local function buildMeeting(sm)
    local at = vector3(sm.at.x, sm.at.y, sm.at.z)
    meeting = { peds = {} }
    SetRelationshipBetweenGroups(3, CLUBREL, `PLAYER`)
    SetRelationshipBetweenGroups(3, `PLAYER`, CLUBREL)
    local spot = walkable(at, 4) or at
    meeting.leader = biker(spot, 0.0)
    if meeting.leader then
        SetBlockingOfNonTemporaryEvents(meeting.leader, true)
        SetEntityInvincible(meeting.leader, true)
        TaskStartScenarioInPlace(meeting.leader, 'WORLD_HUMAN_SMOKING', 0, true)
        meeting.peds[#meeting.peds + 1] = meeting.leader
        meeting.at = GetEntityCoords(meeting.leader)
    end
    for i = 1, 5 do
        local p = walkable(at, 10)
        local ped = p and biker(p, math.random(0, 359) + 0.0)
        if ped then
            SetBlockingOfNonTemporaryEvents(ped, true)
            TaskStartScenarioInPlace(ped, i % 2 == 0 and 'WORLD_HUMAN_GUARD_STAND' or 'WORLD_HUMAN_DRINKING', 0, true)
            meeting.peds[#meeting.peds + 1] = ped
        end
    end
end

local function sitDown()
    local sm = S and S.summons
    if not sm then return end
    local g = GANG[sm.gang]
    local pick = GMC.choose(('%s - %s'):format(sm.leader, sm.clubName), {
        { label = ('Burn your %s colors'):format(g.name), value = 'gang', description = 'Stay in the club. The gang won\'t like it.' },
        { label = 'Turn in your patch', value = 'club', description = ('Ride with the %s. You become an enemy of %s. %s'):format(g.name, sm.clubName, sm.mood) },
        { label = 'Not yet', value = nil, description = ('You have %d hours.'):format(sm.hoursLeft) },
    })
    if not pick then return end
    local r = lib.callback.await('gmc_gangs:meeting', false, pick)
    if not r then say('Get to the clubhouse.', 'error') return end
    say(r.text, r.kill and 'error' or (pick == 'gang' and 'success' or 'warning'), sm.clubName)
    if meetBlip then RemoveBlip(meetBlip) meetBlip = nil end
    local peds = meeting and meeting.peds or {}
    meeting = nil
    if r.kill then
        -- more of them walk in from outside
        local here = GetEntityCoords(PlayerPedId())
        for _ = #peds + 1, r.crew do
            local p = walkable(here, 14)
            local ped = p and biker(p, 0.0)
            if ped then peds[#peds + 1] = ped end
        end
        Wait(1500)
        attack(peds)
        for _, p in ipairs(peds) do if p ~= nil then tagged[p] = { key = r.key, role = 'member' } end end
        say('Fight your way out!', 'error', sm.clubName)
    end
    releaseLater(peds)
    refresh()
end

-- a crew from a club you walked away from comes for you
RegisterNetEvent('gmc_gangs:hit', function(clubName, n, key)
    local ped = PlayerPedId()
    local here = GetEntityCoords(ped)
    local fwd = GetEntityForwardVector(ped)
    local peds = {}
    for i = 1, n or 3 do
        local base = vector3(here.x - fwd.x * 45.0 + math.random(-8, 8), here.y - fwd.y * 45.0 + math.random(-8, 8), here.z)
        local p = walkable(base, 6)
        local b = p and biker(p, 0.0, key)
        if b then peds[#peds + 1] = b if key then tagged[b] = { key = key, role = 'member' } end end
    end
    PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
    say(('A text from an unknown number: "%s says hi." Watch your back.'):format(clubName), 'error', clubName)
    Wait(3000)
    attack(peds)
    releaseLater(peds)
end)

CreateThread(function()
    local shown = nil
    while true do
        local sleep = 1000
        local sm = S and S.summons
        local prompt = nil
        if sm then
            local at = vector3(sm.at.x, sm.at.y, sm.at.z)
            if not meetBlip then
                meetBlip = AddBlipForCoord(at.x, at.y, at.z)
                SetBlipSprite(meetBlip, 348) SetBlipColour(meetBlip, 1) SetBlipScale(meetBlip, 1.0)
                BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Sit-down: ' .. sm.clubName) EndTextCommandSetBlipName(meetBlip)
            end
            local d = #(GetEntityCoords(PlayerPedId()) - at)
            if d < 80.0 and not meeting then buildMeeting(sm) end
            if meeting and meeting.at then
                sleep = 0
                if #(GetEntityCoords(PlayerPedId()) - meeting.at) < 2.5 and not IsPedInAnyVehicle(PlayerPedId(), false) then
                    prompt = ('[E] Sit down with %s'):format(sm.leader)
                end
            end
            if d > 160.0 and meeting then clearMeeting() end
        else
            if meetBlip then RemoveBlip(meetBlip) meetBlip = nil end
            if meeting then clearMeeting() end
        end
        if prompt then
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil sitDown() end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ feuds: they keep coming until every last one is dead
local squads = {}            -- key -> { peds = {} }        (members defending their clubhouse / hood)
local rebuilds = {}          -- key -> { peds = {}, leader } (the recruiter and the recruits)

feudFor = function(key)
    for _, f in ipairs(S and S.feuds or {}) do if f.key == key then return f end end
end
local function deadFor(key)
    for _, d in ipairs(S and S.dead or {}) do if d.key == key then return d end end
end

local function alive(list)
    local n = 0
    for i = #list, 1, -1 do
        if DoesEntityExist(list[i]) and not IsPedDeadOrDying(list[i], true) then n = n + 1 else table.remove(list, i) end
    end
    return n
end

local _, HOLDREL = AddRelationshipGroup('GMC_GANGS_HOLD')
local PRISON_GUARD = `s_m_m_prisguard_01`
local function lawNear(pos)
    if GetPlayerWantedLevel(PlayerId()) > 0 then return true end
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and not IsPedDeadOrDying(ped, true) then
            local t = GetPedType(ped)
            if (t == 6 or t == 27 or t == 29 or GetEntityModel(ped) == PRISON_GUARD) and #(GetEntityCoords(ped) - pos) < C.LawNear then return true end
        end
    end
    return false
end
local warnedHold, warnedReckless = {}, {}

local function fighter(key, at, role)
    local p = walkable(at, role == 'member' and 35 or 15)
    if not p then return nil end
    local ped = biker(p, math.random(0, 359) + 0.0, key)
    if not ped then return nil end
    tagged[ped] = { key = key, role = role }
    return ped
end

local function hostile(peds, v, key, name)
    SetRelationshipBetweenGroups(5, CLUBREL, `PLAYER`)
    SetRelationshipBetweenGroups(5, `PLAYER`, CLUBREL)
    SetRelationshipBetweenGroups(3, HOLDREL, `PLAYER`)
    SetRelationshipBetweenGroups(3, `PLAYER`, HOLDREL)
    local me = GetEntityCoords(PlayerPedId())
    local law = lawNear(me)
    local hold = law and (v or 0) < C.Reckless
    if key and law then
        local close = false
        for _, p in ipairs(peds) do if DoesEntityExist(p) and #(GetEntityCoords(p) - me) < 60.0 then close = true break end end
        if close and hold and not warnedHold[key] then
            warnedHold[key] = true
            say(('The %s are watching you - but they won\'t try anything with the law this close.'):format(name or 'crew'), 'warning')
        elseif close and not hold and not warnedReckless[key] then
            warnedReckless[key] = true
            say(('The %s don\'t care who\'s watching. They\'re coming anyway.'):format(name or 'crew'), 'error')
        end
    end
    for i, p in ipairs(peds) do
        if DoesEntityExist(p) and not IsPedDeadOrDying(p, true) then
            SetPedRelationshipGroupHash(p, hold and HOLDREL or CLUBREL)
        end
        if hold and DoesEntityExist(p) and IsPedInCombat(p, PlayerPedId()) then
            ClearPedTasks(p)
            TaskWanderInArea(p, GetEntityCoords(p).x, GetEntityCoords(p).y, GetEntityCoords(p).z, 15.0, 2.0, 3.0)
        elseif hold then
            -- keep their distance
        elseif DoesEntityExist(p) and not IsPedInCombat(p, PlayerPedId()) then
            if not HasPedGotWeapon(p, `WEAPON_PISTOL`, false) and not HasPedGotWeapon(p, `WEAPON_MICROSMG`, false) then
                GiveWeaponToPed(p, i % 2 == 0 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`, 250, false, true)
            end
            if #(GetEntityCoords(p) - GetEntityCoords(PlayerPedId())) < 60.0 then TaskCombatPed(p, PlayerPedId(), 0, 16)
            else TaskWanderInArea(p, GetEntityCoords(p).x, GetEntityCoords(p).y, GetEntityCoords(p).z, 15.0, 2.0, 3.0) end
        end
    end
end

local function clearList(t)
    for key, sq in pairs(t) do
        for _, p in ipairs(sq.peds) do if DoesEntityExist(p) then DeleteEntity(p) tagged[p] = nil end end
        t[key] = nil
    end
end

-- deaths in a feud get counted
CreateThread(function()
    while true do
        Wait(500)
        local me = PlayerPedId()
        for ped, t in pairs(tagged) do
            if not DoesEntityExist(ped) then
                tagged[ped] = nil
            elseif IsPedDeadOrDying(ped, true) then
                tagged[ped] = nil
                local by = GetPedSourceOfDeath(ped)
                if by == me or (IsPedInAnyVehicle(me, false) and by == GetVehiclePedIsIn(me, false)) then
                    local r = lib.callback.await('gmc_gangs:feudKill', false, t.key, t.role)
                    if r and t.role == 'member' then
                        local f = feudFor(t.key)
                        if f then f.left = r.left end
                        if r.left == 0 then say('That was the last of them.', 'success')
                        elseif r.left <= 5 or r.left % 5 == 0 then say(('%d left.'):format(r.left), 'warning') end
                    elseif r then
                        local d = deadFor(t.key)
                        if d then d.recruits, d.leaderAlive, d.stage = r.recruits, r.leaderAlive, r.stage end
                        if r.stage == 'gone' then say('It\'s over. Nobody is left to rebuild.', 'success')
                        elseif t.role == 'leader' then say(('The recruiter is dead. %d recruits left - kill them before one steps up.'):format(r.recruits), 'warning')
                        else say(('%d recruits left%s.'):format(r.recruits, r.leaderAlive and ' plus the recruiter' or ''), 'warning') end
                    end
                    if r and (r.left == 0 or r.stage) then refresh() end
                end
            end
        end
    end
end)

CreateThread(function()
    while true do
        Wait(2500)
        local p = GetEntityCoords(PlayerPedId())
        -- members defending their clubhouse / hood, as many as are left (a few at a time)
        for _, f in ipairs(S and S.feuds or {}) do
            if f.at and (f.left or 0) > 0 then
                local at = vector3(f.at.x, f.at.y, f.at.z)
                local d = #(p - at)
                local sq = squads[f.key]
                if d < 160.0 then
                    if not sq then sq = { peds = {} } squads[f.key] = sq end
                    local want = math.min(C.Feud.onScene, f.left)
                    local n = alive(sq.peds)
                    for _ = n + 1, want do
                        local ped = fighter(f.key, at, 'member')
                        if ped then sq.peds[#sq.peds + 1] = ped end
                    end
                    hostile(sq.peds, f.violence, f.key, f.name)
                elseif d > 240.0 and sq then
                    for _, ped in ipairs(sq.peds) do if DoesEntityExist(ped) then DeleteEntity(ped) tagged[ped] = nil end end
                    squads[f.key] = nil
                end
            end
        end
        local rel = releaseOpen()
        for _, f in ipairs(S and S.feuds or {}) do
            local gk = f.key .. '@gate'
            local sq = squads[gk]
            local d = #(p - C.Jail.gate)
            if rel and (f.left or 0) > 0 and d < 160.0 then
                if not sq then
                    sq = { peds = {}, gate = true }
                    squads[gk] = sq
                    for _ = 1, math.min(4, f.left) do
                        local ped = fighter(f.key, C.Jail.gate, 'member')
                        if ped then sq.peds[#sq.peds + 1] = ped end
                    end
                end
                alive(sq.peds)
                hostile(sq.peds, f.violence, f.key, f.name)
            elseif sq and (not rel or d > 240.0) then
                for _, ped in ipairs(sq.peds) do if DoesEntityExist(ped) then DeleteEntity(ped) tagged[ped] = nil end end
                squads[gk] = nil
            end
        end
        for key, sq in pairs(squads) do
            local f = feudFor((key:gsub('@gate$', '')))
            if not f or (f.left or 0) <= 0 then
                for _, ped in ipairs(sq.peds) do if DoesEntityExist(ped) then SetPedAsNoLongerNeeded(ped) tagged[ped] = nil end end
                squads[key] = nil
            end
        end
        -- somebody rebuilding a crew you wiped out
        for _, dd in ipairs(S and S.dead or {}) do
            if dd.stage == 'rebuilding' and dd.at then
                local atGate = releaseOpen() ~= nil
                local at = atGate and (C.Jail.gate + vector3(math.random(-20, 20), math.random(-20, 20), 0.0)) or vector3(dd.at.x, dd.at.y, dd.at.z)
                local d = #(p - (atGate and C.Jail.gate or at))
                local rb = rebuilds[dd.key]
                if rb and rb.gate ~= atGate then
                    for _, ped in ipairs(rb.peds) do if DoesEntityExist(ped) then DeleteEntity(ped) tagged[ped] = nil end end
                    rebuilds[dd.key], rb = nil, nil
                end
                if d < 160.0 then
                    if not rb then
                        rb = { peds = {}, gate = atGate }
                        if atGate then say(('%s from the %s is at the gate, recruiting.'):format(dd.leader, dd.name), 'warning') end
                        rebuilds[dd.key] = rb
                        if dd.leaderAlive then rb.leader = fighter(dd.key, at, 'leader') if rb.leader then rb.peds[#rb.peds + 1] = rb.leader end end
                        for _ = 1, dd.recruits do local ped = fighter(dd.key, at, 'recruit') if ped then rb.peds[#rb.peds + 1] = ped end end
                    end
                    alive(rb.peds)
                    hostile(rb.peds, dd.violence, dd.key, dd.name)
                elseif d > 240.0 and rb then
                    for _, ped in ipairs(rb.peds) do if DoesEntityExist(ped) then DeleteEntity(ped) tagged[ped] = nil end end
                    rebuilds[dd.key] = nil
                end
            end
        end
        for key, rb in pairs(rebuilds) do
            local dd = deadFor(key)
            if not dd or dd.stage ~= 'rebuilding' then
                for _, ped in ipairs(rb.peds) do if DoesEntityExist(ped) then SetPedAsNoLongerNeeded(ped) tagged[ped] = nil end end
                rebuilds[key] = nil
            end
        end
    end
end)

-- ------------------------------------------------------------------ Bolingbroke lets people out every morning
local excons = { day = nil, peds = {}, talked = {} }

releaseOpen = function()
    local rel, t = GlobalState.gmcRelease, GlobalState.gmcTime
    if not rel or not t then return nil end
    local m = t.abs * 1440 + t.hour * 60 + t.minute
    if t.abs == rel.day and m < rel.untilMin then return rel end
end

local function nameOf(ped)
    if GetResourceState('gmc_undercover') == 'started' then
        local ok, n = pcall(function() return exports.gmc_undercover:NameOf(ped) end)
        if ok and n then return n end
    end
    return 'him'
end

local function talkExcon(ped)
    excons.talked[ped] = true
    local name = nameOf(ped)
    local opts = {}
    local own = GetResourceState('gmc_myclub') == 'started' and exports.gmc_myclub:HasClub()
    if own then opts[#opts + 1] = { label = ('Offer %s a patch in %s'):format(name, own), value = 'own' }
    elseif S and S.club then opts[#opts + 1] = { label = ('Bring %s around to %s'):format(name, S.club), value = 'club', description = 'Your club gets a prospect, you get the credit.' } end
    if S and S.myGang then opts[#opts + 1] = { label = ('Bring %s to the %s'):format(name, GANG[S.myGang].name), value = 'gang' } end
    if #opts == 0 then
        say(('%s: "You ain\'t with nobody? Then what do you want with me?"'):format(name), 'inform', 'Bolingbroke')
        return
    end
    opts[#opts + 1] = { label = 'Never mind', value = nil }
    local pick = GMC.choose(('%s - just got out'):format(name), opts)
    if not pick then excons.talked[ped] = nil return end
    TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1500)
    local yes
    if pick == 'own' then
        yes = exports.gmc_myclub:AskExcon(ped)
    else
        local ok, msg, scared = lib.callback.await('gmc_gangs:excon', false, pick)
        if ok and msg then say(msg, 'success', 'Bolingbroke') yes = true
        elseif ok and scared then say(('%s: "The %s? I heard what they do to people. I just got out - I ain\'t going back in a box."'):format(name, scared), 'inform', 'Bolingbroke')
        elseif ok then say(('%s: "I just got out. Let me breathe."'):format(name), 'inform', 'Bolingbroke')
        else say(msg, 'error', 'Bolingbroke') end
    end
    if yes then TaskWanderStandard(ped, 10.0, 10) end
end

CreateThread(function()
    local shown = nil
    while true do
        local sleep = 1500
        local rel = releaseOpen()
        local p = GetEntityCoords(PlayerPedId())
        local gate = C.Jail.gate
        local prompt, target = nil, nil
        if rel and #(p - gate) < 150.0 then
            if excons.day ~= rel.day then
                excons = { day = rel.day, peds = {}, talked = {} }
                for i = 1, rel.count do
                    local m = C.Jail.models[(rel.seed + i) % #C.Jail.models + 1]
                    if GMC.loadModel(m) then
                        local at = walkable(gate, 10) or gate
                        local ped = CreatePed(4, m, at.x, at.y, at.z, 270.0, false, true)
                        SetModelAsNoLongerNeeded(m)
                        TaskWanderInArea(ped, gate.x, gate.y, gate.z, 30.0, 4.0, 6.0)
                        excons.peds[#excons.peds + 1] = ped
                    end
                end
            end
            sleep = 0
            if not IsPedInAnyVehicle(PlayerPedId(), false) and not GMC.isMenuOpen() then
                for _, ped in ipairs(excons.peds) do
                    if DoesEntityExist(ped) and not excons.talked[ped] and not IsPedDeadOrDying(ped, true) and #(GetEntityCoords(ped) - p) < 2.5 then
                        prompt, target = ('[E] Talk to %s (just got out)'):format(nameOf(ped)), ped
                        break
                    end
                end
            end
        elseif excons.day and #excons.peds > 0 and (not rel or #(p - gate) > 250.0) then
            for _, ped in ipairs(excons.peds) do if DoesEntityExist(ped) then SetPedAsNoLongerNeeded(ped) end end
            excons.peds = {}
        end
        if prompt then
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil talkExcon(target) end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ they paid somebody to let them get close to you
local _, SNEAKREL = AddRelationshipGroup('GMC_GANGS_SNEAK')

RegisterNetEvent('gmc_gangs:sneak', function(key, name, n, hostName, how, v)
    local me = PlayerPedId()
    local here = GetEntityCoords(me)
    local fwd = GetEntityForwardVector(me)
    SetRelationshipBetweenGroups(3, SNEAKREL, `PLAYER`)
    SetRelationshipBetweenGroups(3, `PLAYER`, SNEAKREL)
    local peds = {}
    for i = 1, n do
        local base = vector3(here.x - fwd.x * 55.0 + math.random(-15, 15), here.y - fwd.y * 55.0 + math.random(-15, 15), here.z)
        local p = walkable(base, 10)
        local ped = p and biker(p, 0.0, key)
        if ped then
            SetPedRelationshipGroupHash(ped, SNEAKREL)
            GiveWeaponToPed(ped, i % 2 == 0 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`, 250, false, false)
            SetCurrentPedWeapon(ped, `WEAPON_UNARMED`, true)
            SetBlockingOfNonTemporaryEvents(ped, true)
            tagged[ped] = { key = key, role = 'member' }
            peds[#peds + 1] = ped
        end
    end
    if #peds == 0 then return end
    CreateThread(function()
        local started, sprung = GetGameTimer(), false
        while not sprung and GetGameTimer() - started < 240000 do
            local ped = PlayerPedId()
            local pp = GetEntityCoords(ped)
            local living = 0
            for _, e in ipairs(peds) do
                if DoesEntityExist(e) and not IsPedDeadOrDying(e, true) then
                    living = living + 1
                    local d = #(GetEntityCoords(e) - pp)
                    local provoked = IsPlayerFreeAimingAtEntity(PlayerId(), e) or HasEntityBeenDamagedByEntity(e, ped, true)
                    if provoked or (d < C.Sneak.spring and ((v or 0) >= C.Reckless or not lawNear(pp))) then sprung = true end
                    if not sprung then TaskGoToEntity(e, ped, -1, 3.0, 1.2, 1073741824, 0) end
                end
            end
            if living == 0 then return end
            if not sprung then Wait(2500) end
        end
        if not sprung then
            for _, e in ipairs(peds) do if DoesEntityExist(e) then SetPedAsNoLongerNeeded(e) end end
            return
        end
        SetRelationshipBetweenGroups(5, SNEAKREL, `PLAYER`)
        SetRelationshipBetweenGroups(5, `PLAYER`, SNEAKREL)
        for i, e in ipairs(peds) do
            if DoesEntityExist(e) and not IsPedDeadOrDying(e, true) then
                SetBlockingOfNonTemporaryEvents(e, false)
                SetCurrentPedWeapon(e, i % 2 == 0 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`, true)
                TaskCombatPed(e, PlayerPedId(), 0, 16)
            end
        end
        PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
        say(('%s! The %s %s to let them get close to you.'):format(name, how == 'paid' and 'paid off' or 'got the nod from', hostName), 'error', 'Ambush')
        CreateThread(function() Wait(240000) for _, e in ipairs(peds) do if DoesEntityExist(e) then SetPedAsNoLongerNeeded(e) end end end)
    end)
end)

-- ------------------------------------------------------------------ phone "Gangs" app
exports('PhoneRows', function()
    refresh()
    if not S then return { { label = 'No signal', info = 'Try again in a moment.' } } end
    local rows = {}
    if S.summons then
        local sm = S.summons
        rows[#rows + 1] = { label = ('! Sit-down with %s'):format(sm.leader), id = 'summons',
            info = ('%s wants you at the clubhouse about the %s - %dh left. %s'):format(sm.clubName, GANG[sm.gang].name, sm.hoursLeft, sm.mood) }
    end
    if S.offer then
        rows[#rows + 1] = { label = ('! The %s want you in'):format(GANG[S.offer].name), id = 'offer', info = 'Select to answer.' }
    end
    if S.myGang then
        rows[#rows + 1] = { label = ('Your set: %s'):format(GANG[S.myGang].name), id = 'leave', info = 'Select to leave the gang.' }
    end
    for _, f in ipairs(S.feuds or {}) do
        rows[#rows + 1] = { label = ('! Wanted dead by the %s'):format(f.name), id = 'place:' .. f.key,
            info = ('%d of them left. No peace - kill every last one. Select for a route to their %s.'):format(f.left or 0, f.gang and 'hood' or 'clubhouse') }
    end
    for _, d in ipairs(S.dead or {}) do
        if d.stage == 'rebuilding' then
            rows[#rows + 1] = { label = ('! %s: rebuilding'):format(d.name), id = 'place:' .. d.key,
                info = ('%s%s has %d of %d recruits. Kill them all first or they come back for you.'):format(d.leader, d.leaderAlive and '' or ' (dead) -', d.recruits, S.rebuildAt) }
        else
            rows[#rows + 1] = { label = ('%s: finished'):format(d.name), info = 'Wiped out, and nobody is left to rebuild.', dim = true }
        end
    end
    if not S.club and not S.myGang then
        rows[#rows + 1] = { label = 'Gangs buy from clubs', info = 'They won\'t deal with you until you ride with a club.' }
    end
    for _, r in ipairs(S.requests) do
        local g = GANG[r.gang]
        rows[#rows + 1] = { label = ('! %s%s: %d %s'):format(r.rush and 'RUSH ' or '', g.name, r.qty, r.label), id = 'req:' .. r.gang,
            info = ('$%d - %dh left - you have %d - see %s'):format(r.pay, r.hoursLeft, r.have, g.boss) }
    end
    for _, st in ipairs(S.gangs) do
        local g = GANG[st.id]
        local mine
        if st.wiped then mine = 'WIPED OUT'
        elseif st.member then mine = 'YOUR SET'
        elseif S.club then mine = ({ ally = 'ALLY of your club', enemy = 'ENEMY of your club' })[st.stance] or ('Club loyalty %d'):format(st.mine)
        else mine = g.hood end
        local side = (' - your standing %d'):format(st.rep)
        if st.closest then side = side .. ' - rides with ' .. st.closest end
        if st.enemyOf then side = side .. ' - hates ' .. st.enemyOf end
        rows[#rows + 1] = { label = ('%s (%s)'):format(g.name, g.hood), id = 'gang:' .. g.id, dim = st.stance == 'enemy', info = mine .. side }
    end
    for i = 1, math.min(4, #S.news) do rows[#rows + 1] = { label = 'Street news', info = S.news[i], dim = true } end
    if releaseOpen() then
        rows[#rows + 1] = { label = '! Bolingbroke is letting people out now', id = 'place:jail', info = 'Nobody wants to join a club on the street - people fresh out of prison do. Select for a route to the gate.' }
    else
        rows[#rows + 1] = { label = 'Bolingbroke gate', id = 'place:jail', dim = true, info = ('Every morning at %d AM they let people out. That\'s where clubs and gangs find recruits.'):format(C.Jail.hour) }
    end
    return rows
end)

exports('PhoneSelect', function(id)
    if id == 'offer' then answerRecruit() return end
    if id == 'summons' and S and S.summons then
        SetNewWaypoint(S.summons.at.x, S.summons.at.y)
        say('Route set to the clubhouse. Come alone.', 'warning', S.summons.clubName)
        return
    end
    local pk = id:match('^place:(.+)$')
    if pk == 'jail' then SetNewWaypoint(C.Jail.gate.x, C.Jail.gate.y) say('Route set to the Bolingbroke gate.', 'success', 'Bolingbroke') return end
    if pk then
        local f = feudFor(pk) or deadFor(pk)
        if f and f.at then SetNewWaypoint(f.at.x, f.at.y) say('Route set. Bring a lot of ammo.', 'warning', f.name) end
        return
    end
    if id == 'leave' then
        local yes = GMC.choose('Leave your gang?', { { label = 'Yes, I\'m done', value = true, description = 'They won\'t forget it.' }, { label = 'No', value = false } })
        if yes then local ok, msg = lib.callback.await('gmc_gangs:leaveGang', false) say(msg, ok and 'warning' or 'error') refresh() end
        return
    end
    local gid = id:match('^req:(.+)$') or id:match('^gang:(.+)$')
    local g = gid and GANG[gid]
    if not g then return end
    SetNewWaypoint(g.center.x, g.center.y)
    say(('Route set to %s. %s hangs out in the middle of the hood.'):format(g.hood, g.boss), 'success', g.name)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(hoods) do clearHood(id) end
    clearMeeting()
    clearList(squads)
    clearList(rebuilds)
    for _, ped in ipairs(excons.peds or {}) do if DoesEntityExist(ped) then DeleteEntity(ped) end end
    if meetBlip then RemoveBlip(meetBlip) end
end)
