local C = Config
local S = nil                 -- state from the server
local hoods = {}              -- gangId -> { peds = {}, boss, group, stance, reported = {} }
local GANG = {}
for _, g in ipairs(C.Gangs) do GANG[g.id] = g end

local function say(text, kind, title) GMC.notify(title or 'Gangs', text, kind or 'inform', 10000) end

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
            if d < g.radius + 90.0 then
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

local function biker(at, heading)
    local list = C.Meeting.bikers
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
        say('Fight your way out!', 'error', sm.clubName)
    end
    releaseLater(peds)
    refresh()
end

-- a crew from a club you walked away from comes for you
RegisterNetEvent('gmc_gangs:hit', function(clubName, n)
    local ped = PlayerPedId()
    local here = GetEntityCoords(ped)
    local fwd = GetEntityForwardVector(ped)
    local peds = {}
    for i = 1, n or 3 do
        local base = vector3(here.x - fwd.x * 45.0 + math.random(-8, 8), here.y - fwd.y * 45.0 + math.random(-8, 8), here.z)
        local p = walkable(base, 6)
        local b = p and biker(p, 0.0)
        if b then peds[#peds + 1] = b end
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
    for _, name in ipairs(S.marked or {}) do
        rows[#rows + 1] = { label = ('Wanted dead by %s'):format(name), info = 'You walked away from them. They send people.', dim = true }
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
        if st.member then mine = 'YOUR SET'
        elseif S.club then mine = ({ ally = 'ALLY of your club', enemy = 'ENEMY of your club' })[st.stance] or ('Club loyalty %d'):format(st.mine)
        else mine = g.hood end
        local side = (' - your standing %d'):format(st.rep)
        if st.closest then side = side .. ' - rides with ' .. st.closest end
        if st.enemyOf then side = side .. ' - hates ' .. st.enemyOf end
        rows[#rows + 1] = { label = ('%s (%s)'):format(g.name, g.hood), id = 'gang:' .. g.id, dim = st.stance == 'enemy', info = mine .. side }
    end
    for i = 1, math.min(4, #S.news) do rows[#rows + 1] = { label = 'Street news', info = S.news[i], dim = true } end
    return rows
end)

exports('PhoneSelect', function(id)
    if id == 'offer' then answerRecruit() return end
    if id == 'summons' and S and S.summons then
        SetNewWaypoint(S.summons.at.x, S.summons.at.y)
        say('Route set to the clubhouse. Come alone.', 'warning', S.summons.clubName)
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
    if meetBlip then RemoveBlip(meetBlip) end
end)
