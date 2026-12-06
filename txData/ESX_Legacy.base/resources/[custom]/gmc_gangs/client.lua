local C = Config
local S = nil                 -- state from the server
local builtLeaderless = {}    -- gang id -> leaderless when its corner crew was put out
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

-- territory: every held neighborhood is shaded in its owner's colour (2026-12-05)
local ZONES = {}            -- code -> owner key
local zoneBlips = {}
local function ownerColour(key)
    if not key then return 0 end
    if key:sub(1, 5) == 'gang:' then local g = GANG[key:sub(6)] return g and g.colour or 0 end
    return ClubColour[key] or ZoneOwnColour
end
local function ownerLabel(key)
    if not key then return 'nobody' end
    if key:sub(1, 5) == 'gang:' then local g = GANG[key:sub(6)] return g and g.name or key end
    local names = { rust_devils = 'Rust Devils MC', iron_saints = 'Iron Saints MC', black_vultures = 'Black Vultures MC',
        steel_pilgrims = 'Steel Pilgrims MC', coyote_kings = 'Coyote Kings MC', grim_wardens = 'Grim Wardens MC' }
    return names[key] or 'your club'
end
-- territory is blocks (2026-12-05): each held block is a square in its owner's colour
local CELLS = {}
local cellBlips = {}
local CELL = C.Turf.cell
local function drawCells(list)
    list = list or {}
    -- only touch what changed
    for k, b in pairs(cellBlips) do
        if list[k] ~= CELLS[k] then if DoesBlipExist(b) then RemoveBlip(b) end cellBlips[k] = nil end
    end
    for k, key in pairs(list) do
        if not cellBlips[k] then
            local ix, iy = k:match('^(-?%d+):(-?%d+)$')
            ix, iy = tonumber(ix), tonumber(iy)
            local b = AddBlipForArea((ix + 0.5) * CELL, (iy + 0.5) * CELL, 30.0, CELL, CELL)
            SetBlipColour(b, ownerColour(key)) SetBlipAlpha(b, 110) SetBlipRotation(b, 0)
            SetBlipDisplay(b, 3)
            cellBlips[k] = b
        end
    end
    CELLS = list
end
RegisterNetEvent('gmc_gangs:cells', function(list) drawCells(list) end)
local function drawArea() end -- (the old circles; territory is neighborhoods now)

local function refresh()
    local r = lib.callback.await('gmc_gangs:state', false)
    if r then
        S = r
        -- territories grow and shrink (server works it out)
        for _, st in ipairs(S.gangs or {}) do
            local g = GANG[st.id]
            -- (hood size is fixed; territory comes from the neighborhoods)
            if g and st.boss then g.boss = st.boss end
        end
    end
    return S
end
RegisterNetEvent('gmc_gangs:refresh', function() refresh() end)

-- territory blips: a tinted area plus a name
CreateThread(function()
    for _, g in ipairs(C.Gangs) do
        local b = AddBlipForCoord(g.center.x, g.center.y, g.center.z)
        SetBlipSprite(b, 84) SetBlipColour(b, g.colour) SetBlipScale(b, 0.8) SetBlipAsShortRange(b, false)
        BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Gang hood (black market)') EndTextCommandSetBlipName(b)
        SetBlipHiddenOnLegend(b, true) -- the coloured blocks show the hoods; keep the map list short
    end
    Wait(6000)
    refresh()
    drawCells(lib.callback.await('gmc_gangs:cells', false))
    while true do
        Wait(30000)
        refresh()
    end
end)

-- whose turf you just walked into
CreateThread(function()
    local last = nil
    while true do
        Wait(1500)
        local p = GetEntityCoords(PlayerPedId())
        local k = math.floor(p.x / CELL) .. ':' .. math.floor(p.y / CELL)
        local owner = CELLS[k] or 'open'
        if owner ~= last then
            local was = last
            last = owner
            if was then
                if owner == 'open' then GMC.notify('Open ground', 'Nobody holds this block. Sell here clean and it can be yours.', 'success', 4000)
                else GMC.notify(ownerLabel(owner), ('%s turf.'):format(ownerLabel(owner)), 'inform', 4000) end
            end
        end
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
    local w = math.random() < 0.3 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`
    GiveWeaponToPed(ped, w, 120, false, false)
    SetPedAccuracy(ped, 25)
    SetPedCombatAttributes(ped, 46, true)
    SetPedDropsWeaponsWhenDead(ped, false)
    GMC.fighter(ped, 'gang:' .. g.id, { weapon = w, onProvoke = function(_, why)
        if why ~= 'killed' then say(('You started something with the %s. They\'re all coming.'):format(g.name), 'error', g.hood) end
    end })
    return ped
end

local function fillHood(g)
    local st = gangState(g.id)
    local h = { peds = {}, group = groupFor(g), reported = {} }
    hoods[g.id] = h
    applyStance(h, st and st.stance or 'neutral')
    local acts = { 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_SMOKING_POT' }
    local spot = walkable(g.center, 8)
    local weak = st and st.leaderless or false
    local playerRun = st and st.pboss ~= nil
    builtLeaderless[g.id] = weak
    if spot and not weak and not playerRun then
        h.boss = makeGangPed(g, spot, h)
        SetBlockingOfNonTemporaryEvents(h.boss, true)
        -- the boss can be killed now (2026-12-05): somebody steps up, and the gang wants you dead
        SetEntityMaxHealth(h.boss, 300) SetEntityHealth(h.boss, 300)
        GMC.fighter(h.boss, 'gang:' .. g.id, { weapon = `WEAPON_PISTOL`, onKilled = function()
            TriggerServerEvent('gmc_gangs:bossKilled', g.id)
        end })
        TaskStartScenarioInPlace(h.boss, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
        h.peds[#h.peds + 1] = h.boss
        h.bossAt = spot
    end
    local held = st and st.held or 9
    local hangers = math.min(C.Turf.hangersMax, C.Turf.hangersBase + math.floor(held / C.Turf.hangersPerCells))
    if weak then hangers = math.max(2, hangers // 2) end -- no boss: half of them stopped showing up
    for i = 1, hangers do
        local at = walkable(g.center, math.floor(g.radius * 0.45))
        if at then
            local ped = makeGangPed(g, at, h)
            if weak then
                -- shaken and sloppy: a punch puts them down, a bullet finishes them
                SetEntityMaxHealth(ped, 140) SetEntityHealth(ped, 140)
                SetPedAccuracy(ped, 8)
                SetPedArmour(ped, 0)
            end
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
            -- the boss died, or a new one stepped up: put the corner crew out again
            if hoods[g.id] and (gst and gst.leaderless or false) ~= (builtLeaderless[g.id] or false) then clearHood(g.id) end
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
                        elseif stance == 'enemy' and ped ~= h.boss and not GMC.isDown(ped) and #(GetEntityCoords(ped) - p) < 35.0 and not IsPedInCombat(ped, PlayerPedId()) then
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
                if stance == 'enemy' or (st and st.member) then say(('%s hood. %s'):format(nowIn.name, line), stance == 'enemy' and 'error' or 'success', nowIn.hood) end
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

-- the black market on the corner: product and guns with no serial number, no license needed
local function cornerBuy(gid)
    local g = GANG[gid]
    local m = lib.callback.await('gmc_gangs:cornerMenu', false, gid)
    if not m then return end
    local opts = {}
    for _, d in ipairs(m.drugs) do
        opts[#opts + 1] = { label = ('%s - $%d a %s'):format(d.label, d.each, d.unit), value = { kind = 'drug', d = d },
            description = 'Goes in your stash. Sell it on your own corners - selling on somebody else\'s gets you robbed or worse.' }
    end
    for _, gn in ipairs(m.guns) do
        opts[#opts + 1] = { label = ('%s - $%d'):format(gn.label, gn.price), value = { kind = 'gun', gun = gn },
            description = 'No serial number and no license needed. Illegal - if the police catch you with it, it\'s gone and so are you.' }
    end
    local pick = GMC.choose(('%s - %s'):format(g.boss, 'what do you need?'), opts, 'Cash or dirty money.')
    if not pick then return end
    local ok, msg
    if pick.kind == 'gun' then
        ok, msg = lib.callback.await('gmc_gangs:cornerBuy', false, gid, 'gun', pick.gun.index)
    else
        local lots = {}
        for _, n in ipairs(m.lots) do lots[#lots + 1] = { label = ('%d %s%s - $%d'):format(n, pick.d.unit, n == 1 and '' or 's', n * pick.d.each), value = n } end
        local qty = GMC.choose(('How much %s?'):format(pick.d.label), lots)
        if not qty then return end
        ok, msg = lib.callback.await('gmc_gangs:cornerBuy', false, gid, 'drug', pick.d.item, qty)
    end
    if ok and GMC.loadAnimDict('mp_common') then
        TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 50, 0, false, false, false)
    end
    say(msg, ok and 'success' or 'error', g.name)
end

local function talkToBoss(gid)
    local g = GANG[gid]
    local n = #ordersFor(gid)
    local pick = GMC.choose(('%s - %s'):format(g.boss, g.name), {
        { label = 'Buy guns or product', value = 'buy', description = 'No license, no questions. Dearer than the Compound.' },
        { label = n > 0 and ('Bring the order (%d open)'):format(n) or 'Anything you need?', value = 'order' },
    })
    if pick == 'buy' then cornerBuy(gid) elseif pick == 'order' then deliver(gid) end
end

CreateThread(function()
    local shown = nil
    while true do
        local sleep = 500
        local prompt, gid = nil, nil
        local ped = PlayerPedId()
        if not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            for id, h in pairs(hoods) do
                if h.boss and DoesEntityExist(h.boss) and not IsPedDeadOrDying(h.boss, true) and #(GetEntityCoords(ped) - GetEntityCoords(h.boss)) < 2.5 then
                    local g = GANG[id]
                    if h.stance ~= 'enemy' then
                        local n = #ordersFor(id)
                        prompt = n > 0 and ('[E] %s (%s): bring the order, or buy'):format(g.boss, g.name) or ('[E] Talk to %s (%s): buy guns and product'):format(g.boss, g.name)
                        gid = id
                    end
                end
            end
        end
        if prompt then
            sleep = 0
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil talkToBoss(gid) end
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
-- the prison on the map (user couldn't find it, 2026-12-06); ex-cons walk out the front gate 9 AM - noon
CreateThread(function()
    local b = AddBlipForCoord(C.Jail.gate.x, C.Jail.gate.y, C.Jail.gate.z)
    SetBlipSprite(b, 60) SetBlipColour(b, 0) SetBlipScale(b, 0.9) SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('Bolingbroke Penitentiary') EndTextCommandSetBlipName(b)
end)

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
        local b = S.boss or {}
        local g = GANG[S.myGang]
        rows[#rows + 1] = { label = ('Your set: %s - %s'):format(g.name, b.isBoss and 'BOSS' or (b.rank or 'member')), id = 'leave',
            info = b.isBoss and "You run them. Select to walk away (they'll be leaderless)."
                or (('Standing %d.%s Select to leave the gang.'):format(b.rep or 0, b.nextRank and (' %s at %d.'):format(b.nextRank, b.nextAt) or '')) }
        if b.isBoss then
            rows[#rows + 1] = { label = ('Your cut: $%d'):format(b.cut or 0), id = 'boss:collect', info = ('The set kicks up every day. Collect it in %s.'):format(g.hood) }
        end
        if b.canStepUp then
            rows[#rows + 1] = { label = ('! Step up and run the %s'):format(g.name), id = 'boss:stepup', info = "Nobody runs them. You're senior enough to take it." }
        end
        if b.mutiny then
            rows[#rows + 1] = { label = ('! Mutiny: %d of %d behind you'):format(b.mutiny.support, b.mutiny.need), id = 'boss:mutiny',
                info = b.mutiny.go and ('Go put %s down in %s.'):format(g.boss, g.hood) or 'Turn soldiers in the hood, recruit your own people, get players to back you.' }
        elseif b.canMutiny then
            rows[#rows + 1] = { label = ('Take over the %s'):format(g.name), id = 'boss:mutiny', info = ('Start a mutiny against %s.'):format(b.playerBoss or g.boss) }
        end
        for _, o in ipairs(b.others or {}) do
            rows[#rows + 1] = { label = ('%s is moving on the boss'):format(o.name), id = 'boss:back:' .. o.id,
                info = o.backing and "You're backing them." or 'Select to back their move.' }
        end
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
    if id:sub(1, 5) == 'boss:' then
        local what = id:sub(6)
        local ok, msg
        if what == 'mutiny' then
            local b = S.boss or {}
            if not b.mutiny then
                local yes = GMC.choose('Start a mutiny?', { { label = "Yes. It's time.", value = true, description = 'If the boss hears about it, it costs you.' }, { label = 'No', value = false } })
                if not yes then return end
                ok, msg = lib.callback.await('gmc_gangs:boss', false, 'start')
            else
                local opts = {
                    { label = 'Turn a soldier', value = 'turn', description = ('Talk to one of them in %s, quietly.'):format(GANG[S.myGang].hood) },
                    { label = ('Make your move (%d of %d)'):format(b.mutiny.support, b.mutiny.need), value = 'move', description = 'Needs half the gang behind you.' },
                    { label = 'Call it off', value = 'off' },
                }
                local v = GMC.choose('Mutiny', opts, 'Recruits you bring in yourself (street, Bolingbroke) are loyal to you. Other players can back you from their phones.')
                if not v then return end
                ok, msg = lib.callback.await('gmc_gangs:boss', false, v)
            end
        elseif what:sub(1, 5) == 'back:' then
            ok, msg = lib.callback.await('gmc_gangs:boss', false, 'back', what:sub(6))
        else
            ok, msg = lib.callback.await('gmc_gangs:boss', false, what)
        end
        say(msg, ok and 'success' or 'error', GANG[S.myGang] and GANG[S.myGang].name or 'Gang')
        refresh()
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


-- ===========================================================================
-- SOLD ON THE WRONG CORNER (2026-12-05): the owners send a crew. Rob = they want
-- the product and the money; kill = they came to make an example of you.
-- ===========================================================================
RegisterNetEvent('gmc_gangs:turfHit', function(h)
    local me = PlayerPedId()
    -- wait until you're on foot (they catch up with you, not your bike)
    local waited = 0
    while IsPedInAnyVehicle(me, false) and waited < 120 do Wait(1000) waited = waited + 1 me = PlayerPedId() end
    if IsPedInAnyVehicle(me, false) or IsEntityDead(me) then TriggerServerEvent('gmc_gangs:turfHitDone') return end
    local p = GetEntityCoords(me)
    local key = h.gang and ('gang:' .. h.gang) or h.key
    local n = math.random(C.Turf.crew[1], C.Turf.crew[2])
    -- they walk up calm; nobody swings until it's time
    SetRelationshipBetweenGroups(1, CLUBREL, `PLAYER`)
    SetRelationshipBetweenGroups(1, `PLAYER`, CLUBREL)
    local crew = {}
    for i = 1, n do
        local ang = math.rad(math.random(0, 359))
        local at = walkable(vector3(p.x + math.cos(ang) * 30.0, p.y + math.sin(ang) * 30.0, p.z), 6)
        if at then
            local ped = biker(at, 0.0, key)
            if ped then
                local w = i == 1 and `WEAPON_PISTOL` or (i % 2 == 0 and `WEAPON_MICROSMG` or `WEAPON_PISTOL`)
                GiveWeaponToPed(ped, w, 200, false, false)
                SetBlockingOfNonTemporaryEvents(ped, true)
                SetPedKeepTask(ped, true)
                TaskGoToEntity(ped, me, -1, 3.0, 2.0, 0, 0)
                GMC.fighter(ped, 'turfhit', { weapon = w, onKilled = function()
                    if h.gang then TriggerServerEvent('gmc_gangs:killed', h.gang) else TriggerServerEvent('gmc_gangs:clubCrewKilled', h.key) end
                end })
                crew[#crew + 1] = ped
            end
        end
    end
    if #crew == 0 then TriggerServerEvent('gmc_gangs:turfHitDone') return end
    PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
    say(('Somebody from the %s is walking up on you. You sold on their ground.'):format(h.name), 'error', h.name)
    -- they close in
    local t0 = GetGameTimer()
    local lead = crew[1]
    while GetGameTimer() - t0 < 60000 do
        Wait(250)
        me = PlayerPedId()
        if not DoesEntityExist(lead) or IsPedDeadOrDying(lead, true) or GMC.crewAngry('turfhit') then break end
        if #(GetEntityCoords(lead) - GetEntityCoords(me)) < (h.kind == 'kill' and 12.0 or 3.5) then break end
    end
    local function release()
        for _, ped in ipairs(crew) do if DoesEntityExist(ped) then SetPedKeepTask(ped, false) SetBlockingOfNonTemporaryEvents(ped, false) end end
        releaseLater(crew)
        TriggerServerEvent('gmc_gangs:turfHitDone')
    end
    if GMC.crewAngry('turfhit') or not DoesEntityExist(lead) or IsPedDeadOrDying(lead, true) then release() return end
    if h.kind == 'kill' then
        PlayAmbientSpeech1(lead, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
        say(('"You sell on %s corners? Now you\'re an example."'):format(h.name), 'error', h.name)
        attack(crew)
        GMC.provoke('turfhit', 'hit')
        release()
        return
    end
    -- a stick-up: guns on you
    for _, ped in ipairs(crew) do
        if DoesEntityExist(ped) then
            ClearPedTasks(ped)
            local _, w = GetCurrentPedWeapon(ped, true)
            for _, wh in ipairs({ `WEAPON_MICROSMG`, `WEAPON_PISTOL` }) do if HasPedGotWeapon(ped, wh, false) then SetCurrentPedWeapon(ped, wh, true) break end end
            TaskAimGunAtEntity(ped, me, -1, false)
        end
    end
    PlayAmbientSpeech1(lead, 'GENERIC_INSULT_MED', 'SPEECH_PARAMS_FORCE_SHOUTED')
    local pick = GMC.choose(('%s - stick-up'):format(h.name), {
        { label = 'Hand it over', value = 'give', description = 'They take every bag in your stash and half your dirty money. You walk away.' },
        { label = 'Fight', value = 'fight', description = ('%d of them, guns already out.'):format(#crew) },
    }, ('"This is %s ground. Run it - all of it."'):format(h.name))
    if pick == 'give' then
        local ok, lost = lib.callback.await('gmc_gangs:turfRobbed', false)
        if ok then
            if GMC.loadAnimDict('mp_common') then TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 50, 0, false, false, false) end
            say(('They took %s. "Stay off our corners."'):format(lost), 'error', h.name)
        end
        for _, ped in ipairs(crew) do if DoesEntityExist(ped) then ClearPedTasks(ped) TaskWanderStandard(ped, 10.0, 10) end end
        release()
    else
        attack(crew)
        GMC.provoke('turfhit', 'hit')
        release()
    end
end)


-- ===========================================================================
-- CLUBHOUSE DEALERS (2026-12-05, v3). The dealer is inside the clubhouse.
--  * clubs with a GTA Online clubhouse interior: next to the leader's measured spot
--  * Steel Pilgrims: the spot measured inside their East Vinewood clubhouse
--  * Black Vultures: their roadhouse has no interior, so out front by the door
-- Talk to him = buy. Pull a gun on him = a robbery, and what he does depends on who
-- he is: a nervous kid hands it over, a hothead swings at you, a stone killer shoots first.
-- (The Grim Wardens sell from the Compound's quartermaster instead.)
-- ===========================================================================
local DEALER_MODELS = { `a_m_m_salton_02`, `a_m_m_hillbilly_02`, `a_m_m_salton_04` }
local CLUB_LABEL = {
    rust_devils = 'Rust Devils MC', iron_saints = 'Iron Saints MC', black_vultures = 'Black Vultures MC',
    steel_pilgrims = 'Steel Pilgrims MC', coyote_kings = 'Coyote Kings MC',
}
-- how wild each club is (gmc_gangs Violence) decides what kind of man they put on the stash
local CLUB_WILD = { rust_devils = 0.75, iron_saints = 0.35, black_vultures = 0.65, steel_pilgrims = 0.25, coyote_kings = 0.5 }
local INTERIOR_LEADER = { [1] = vector4(1116.6, -3152.6, -37.06, 270.0), [2] = vector4(1004.5, -3164.7, -38.90, 90.0) }
local DEALER_SPOT = {
    rust_devils = { inside = 2 }, iron_saints = { inside = 1 }, coyote_kings = { inside = 1 },
    steel_pilgrims = { at = vector3(990.7, -97.7, 74.8) },  -- measured inside the clubhouse 2026-12-05
    black_vultures = { at = vector3(1997.5, 3060.1, 47.0) }, -- the roadhouse door (no interior)
}

-- who's on the stash. The personality shows in how he talks AND what he does with a gun in his face.
local PERSONALITY = {
    nervous = {
        hello = { '"Uh - hey. You buying? Make it quick, man, I don\'t like standing here with all this."', '"You looking? Keep it low. They count every bag."' },
        sold = { '"Cool, cool. You didn\'t get it from me."', '"There. Now go, before somebody sees."' },
        noGuns = '"Guns? Nah, man, I can\'t - they\'d kill me. Product only."',
        robbed = '"Okay! OKAY! Take it, take all of it - just don\'t shoot me, man!"',
        react = { fold = 0.85, fight = 0.10, shoot = 0.05 },
    },
    businessman = {
        hello = { '"What do you need? Prices are what they are, no haggling."', '"Cash or dirty money, I don\'t care which. What\'ll it be?"' },
        sold = { '"Pleasure doing business."', '"Come back when you run dry."' },
        noGuns = '"The hardware goes to our people and our friends. You\'re neither. Product, I can do."',
        robbed = '"Easy. It\'s not my money. Take it - but you know they\'re going to find you."',
        react = { fold = 0.65, fight = 0.15, shoot = 0.20 },
    },
    hothead = {
        hello = { '"Yeah? What? You buying or just breathing my air?"', '"Hurry up. I got better things to do than babysit your wallet."' },
        sold = { '"Now get outta my face."', '"Yeah, yeah. Next."' },
        noGuns = '"Guns? For YOU? Get outta here before I laugh."',
        robbed = '"You pull that on ME? You\'re dead, you hear me? DEAD!"',
        react = { fold = 0.20, fight = 0.55, shoot = 0.25 },
    },
    killer = {
        hello = { '"...What do you want."', '"Say what you need. Then leave."' },
        sold = { '"Don\'t come back too often."', '(He just nods.)' },
        noGuns = '"No."',
        robbed = '(He doesn\'t even blink. His hand goes to his waistband.)',
        react = { fold = 0.10, fight = 0.10, shoot = 0.80 },
    },
}
local function personalityFor(clubId)
    local wild = CLUB_WILD[clubId] or 0.5
    local r = math.random()
    if r < 0.45 - wild * 0.35 then return 'nervous' end
    if r < 0.75 - wild * 0.25 then return 'businessman' end
    if r < 0.92 - wild * 0.12 then return 'hothead' end
    return 'killer'
end

local dealers = {} -- clubId -> { ped, kind, state = 'idle'|'robbed'|'fighting'|'down' }
-- every club's stash man is the same guy every time: his name and his nature
local DEALER_WHO = {
    rust_devils    = { name = 'Knuckles', kind = 'hothead' },
    iron_saints    = { name = 'Deacon Ray', kind = 'businessman' },
    black_vultures = { name = 'Cutter', kind = 'killer' },
    steel_pilgrims = { name = 'Little Abe', kind = 'nervous' },
    coyote_kings   = { name = 'Smoke', kind = 'businessman' },
}
local function dealerName(clubId) return (DEALER_WHO[clubId] or {}).name or 'The dealer' end

local function spotFor(clubId)
    local d = DEALER_SPOT[clubId]
    if not d then return nil end
    if d.inside then
        if LocalPlayer.state.gmcInside ~= clubId then return nil end
        local L = INTERIOR_LEADER[d.inside]
        local h = math.rad(L.w)
        local fwd = vector3(-math.sin(h), math.cos(h), 0.0)
        local right = vector3(math.cos(h), math.sin(h), 0.0)
        return vector3(L.x, L.y, L.z) + right * 2.2 - fwd * 1.5, L.w
    end
    return d.at, 0.0
end

local function pickOne(t) return t[math.random(#t)] end

local function clubShop(clubId, d)
    local name = ('%s, %s'):format(dealerName(clubId), CLUB_LABEL[clubId] or 'the club')
    local P = PERSONALITY[d.kind]
    local m, why = lib.callback.await('gmc_gangs:clubShopMenu', false, clubId)
    if not m then say(why or 'He doesn\'t want to talk to you.', 'error', name) return end
    local opts = {}
    for _, it in ipairs(m.drugs) do
        opts[#opts + 1] = { label = ('%s - $%d a %s'):format(it.label, it.each, it.unit), value = { kind = 'drug', d = it },
            description = 'Goes in your stash. Sell it where you won\'t get robbed for it.' }
    end
    for _, gn in ipairs(m.guns) do
        opts[#opts + 1] = { label = ('%s - $%d'):format(gn.label, gn.price), value = { kind = 'gun', gun = gn },
            description = 'No serial number and no license needed. Illegal - get caught with it and it\'s gone, and so are you.' }
    end
    local intro = pickOne(P.hello) .. (m.gunNote and ('  ' .. P.noGuns) or '')
    local pick = GMC.choose(name, opts, intro)
    if not pick then return end
    local ok, msg
    if pick.kind == 'gun' then
        ok, msg = lib.callback.await('gmc_gangs:clubShopBuy', false, clubId, 'gun', pick.gun.index)
    else
        local lots = {}
        for _, n in ipairs(m.lots) do lots[#lots + 1] = { label = ('%d %s%s - $%d'):format(n, pick.d.unit, n == 1 and '' or 's', n * pick.d.each), value = n } end
        local qty = GMC.choose(('How much %s?'):format(pick.d.label), lots)
        if not qty then return end
        ok, msg = lib.callback.await('gmc_gangs:clubShopBuy', false, clubId, 'drug', pick.d.item, qty)
    end
    if ok and GMC.loadAnimDict('mp_common') then
        TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 50, 0, false, false, false)
        TaskPlayAnim(d.ped, 'mp_common', 'givetake1_b', 8.0, -8.0, 2000, 50, 0, false, false, false)
    end
    say(ok and (msg .. '  ' .. pickOne(P.sold)) or msg, ok and 'success' or 'error', name)
end

-- a gun in his face
local function startRobbery(clubId, d)
    local name = ('%s, %s'):format(dealerName(clubId), CLUB_LABEL[clubId] or 'the club')
    local ok, why = lib.callback.await('gmc_gangs:robStart', false, clubId)
    if not ok then say(why or 'Not now.', 'error', name) return end
    local P = PERSONALITY[d.kind]
    local r, react = math.random(), 'fold'
    if r > P.react.fold then react = (r > P.react.fold + P.react.fight) and 'shoot' or 'fight' end
    local ped = d.ped
    ClearPedTasksImmediately(ped)
    say(P.robbed, react == 'fold' and 'warning' or 'error', name)
    if react == 'fold' then
        d.state = 'robbed'
        if GMC.loadAnimDict('missminuteman_1ig_2') then
            TaskPlayAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 8.0, 8.0, -1, 49, 0, false, false, false)
        end
        Wait(2500)
        local ok2, what = lib.callback.await('gmc_gangs:robClub', false, clubId)
        if ok2 then say(('He hands over the stash: %s. Get out - the whole club will be after you.'):format(what), 'success', name) end
        if GMC.provoke then GMC.provoke('club:' .. clubId, 'rob') end
    else
        d.state = 'fighting'
        SetEntityInvincible(ped, false)
        SetBlockingOfNonTemporaryEvents(ped, true)
        SetPedCombatAttributes(ped, 46, true)
        if react == 'shoot' then
            GiveWeaponToPed(ped, `WEAPON_PISTOL`, 60, false, true)
            SetPedAccuracy(ped, d.kind == 'killer' and 45 or 25)
        else
            RemoveAllPedWeapons(ped, true)
        end
        TaskCombatPed(ped, PlayerPedId(), 0, 16)
        if GMC.provoke then GMC.provoke('club:' .. clubId, react == 'shoot' and 'gun' or 'hit') end
    end
end

CreateThread(function()
    local shown = nil
    local aimSince, aimAt = nil, nil
    while true do
        local sleep = 1000
        local me = PlayerPedId()
        local p = GetEntityCoords(me)
        local prompt, act = nil, nil
        for clubId in pairs(DEALER_SPOT) do
            local spot, heading = spotFor(clubId)
            local d = dealers[clubId]
            local near = spot and #(p - spot) < 60.0
            if near and not (d and DoesEntityExist(d.ped)) then
                local model = DEALER_MODELS[math.random(#DEALER_MODELS)]
                if GMC.loadModel(model) then
                    -- the floor under the spot (searching down from head height, so never a shelf or the ceiling)
                    RequestCollisionAtCoord(spot.x, spot.y, spot.z)
                    local gz = nil
                    for _ = 1, 20 do
                        local found, z = GetGroundZFor_3dCoord(spot.x, spot.y, spot.z + 1.0, false)
                        if found and z > spot.z - 3.0 then gz = z break end
                        Wait(50)
                    end
                    local ped = CreatePed(4, model, spot.x, spot.y, gz or spot.z, heading + 0.0, false, true)
                    SetModelAsNoLongerNeeded(model)
                    SetEntityAsMissionEntity(ped, true, true)
                    SetBlockingOfNonTemporaryEvents(ped, true)
                    SetEntityInvincible(ped, true)
                    PlaceObjectOnGroundProperly(ped)
                    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_SMOKING', 0, true)
                    if GMC.fighter then GMC.fighter(ped, 'club:' .. clubId, { weapon = `WEAPON_PISTOL` }) end
                    d = { ped = ped, kind = (DEALER_WHO[clubId] or {}).kind or personalityFor(clubId), state = 'idle' }
                    dealers[clubId] = d
                end
            elseif not near and d and DoesEntityExist(d.ped) then
                DeleteEntity(d.ped)
                dealers[clubId] = nil
                d = nil
            end
            if near then sleep = 0 end
            if d and DoesEntityExist(d.ped) and not IsPedInAnyVehicle(me, false) then
                local dist = #(p - GetEntityCoords(d.ped))
                local down = IsPedDeadOrDying(d.ped, true) or (GMC.isDown and GMC.isDown(d.ped))
                if d.state == 'idle' then
                    -- pulled a gun on him and held it there: that's a robbery
                    local okAim, target = GetEntityPlayerIsFreeAimingAt(PlayerId())
                    if okAim and target == d.ped and dist < 10.0 and IsPedArmed(me, 4) then
                        if aimAt ~= clubId then aimSince, aimAt = GetGameTimer(), clubId end
                        if GetGameTimer() - aimSince > 900 then
                            aimSince, aimAt = nil, nil
                            local dd, cid = d, clubId
                            CreateThread(function() startRobbery(cid, dd) end)
                        end
                    elseif aimAt == clubId then
                        aimSince, aimAt = nil, nil
                    end
                    if dist < 2.5 and not IsPlayerFreeAiming(PlayerId()) then
                        prompt = ('[E] Talk to %s (%s dealer)'):format(dealerName(clubId), CLUB_LABEL[clubId])
                        local dd, cid = d, clubId
                        act = function() clubShop(cid, dd) end
                    end
                elseif d.state == 'fighting' and down and dist < 2.5 then
                    prompt = '[E] Take the stash off him'
                    local dd, cid = d, clubId
                    act = function()
                        if not lib.progressBar({ duration = 3000, label = 'Going through his stash...', canCancel = true, disable = { move = true, car = true } }) then return end
                        local ok2, what = lib.callback.await('gmc_gangs:robClub', false, cid)
                        if ok2 then say(('You took their stash: %s. Get out of there.'):format(what), 'success', CLUB_LABEL[cid]) end
                        dd.state = 'down'
                    end
                end
            end
        end
        if prompt and not GMC.isMenuOpen() then
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil act() end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

-- ===========================================================================
-- DELIVERY VANS (2026-12-05): now and then the dominant club runs a van of product
-- and guns past you. Stop it - shoot the tires, take out the driver - and grab the load.
-- ===========================================================================
local van = nil
-- (2026-12-06) The van runs with two bikes riding escort. Its crew and the escort fight
-- back the moment you make a move on it: guns out, shooting at them, trying to get in,
-- ramming it, or walking up on it when it's stopped. Take the van and it's yours to
-- drive off with - lose whoever comes after you, then stop somewhere and unload it
-- from the back into your stash. It never vanishes while you've got it.
local VAN_BIKES = { `hexer`, `daemon`, `zombiea` }
local VAN_RIDERS = { `g_m_y_lost_01`, `g_m_y_lost_02`, `g_m_y_lost_03` }

local function vanGroup()
    local _, g = AddRelationshipGroup('GMC_VAN')
    return g
end

local function armPed(ped, key)
    SetEntityAsMissionEntity(ped, true, true)
    GiveWeaponToPed(ped, `WEAPON_PISTOL`, 120, false, true)
    SetPedAccuracy(ped, 30)
    SetPedArmour(ped, 30)
    SetPedCombatAttributes(ped, 46, true) -- always fight
    SetPedCombatAttributes(ped, 5, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedRelationshipGroupHash(ped, vanGroup())
    SetBlockingOfNonTemporaryEvents(ped, true)
    if GMC.fighter then GMC.fighter(ped, 'club:' .. tostring(key), { weapon = `WEAPON_PISTOL` }) end
end

local function goHostile(v, why)
    if v.hostile then return end
    v.hostile = true
    local g = vanGroup()
    SetRelationshipBetweenGroups(5, g, `PLAYER`)
    SetRelationshipBetweenGroups(5, `PLAYER`, g)
    local me = PlayerPedId()
    for _, ped in ipairs(v.peds) do
        if DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) then
            SetBlockingOfNonTemporaryEvents(ped, false)
            ClearPedTasks(ped)
            if IsPedInAnyVehicle(ped, false) then TaskLeaveAnyVehicle(ped, 0, 256) end
            TaskCombatPed(ped, me, 0, 16)
        end
    end
    say(why or ('The %s crew is fighting for their van!'):format(v.name), 'error', 'Street')
end

local function spawnRider(v, n, at, heading, escortOf)
    local bm = VAN_BIKES[math.random(#VAN_BIKES)]
    local rm = VAN_RIDERS[math.random(#VAN_RIDERS)]
    if not (GMC.loadModel(bm) and GMC.loadModel(rm)) then return end
    local bike = CreateVehicle(bm, at.x, at.y, at.z + 0.5, heading, true, false)
    SetVehicleOnGroundProperly(bike)
    SetEntityAsMissionEntity(bike, true, true)
    local ped = CreatePedInsideVehicle(bike, 4, rm, -1, true, false)
    armPed(ped, v.key)
    SetModelAsNoLongerNeeded(bm) SetModelAsNoLongerNeeded(rm)
    v.peds[#v.peds + 1] = ped
    v.bikes[#v.bikes + 1] = bike
    return ped, bike
end

local function vanCleanup(v)
    RemoveBlip(v.blip)
    for _, c in ipairs(v.peds) do if DoesEntityExist(c) then DeleteEntity(c) end end
    for _, b in ipairs(v.bikes) do if DoesEntityExist(b) then DeleteEntity(b) end end
    if DoesEntityExist(v.veh) then
        if v.unloaded then SetEntityAsNoLongerNeeded(v.veh) -- an empty van: yours to keep or dump
        elseif GetVehiclePedIsIn(PlayerPedId(), false) ~= v.veh then SetEntityAsMissionEntity(v.veh, true, true) DeleteVehicle(v.veh) end
    end
end

RegisterNetEvent('gmc_gangs:deliveryVan', function(info)
    if van then return end
    local me = PlayerPedId()
    if IsEntityDead(me) then return end
    local from = GMC.randomRoadSpot(GetEntityCoords(me), 250.0, 600.0)
    local veh = GMC.spawnVehicleOnRoad(`burrito3`, from)
    if not veh then return end
    local v = { veh = veh, peds = {}, bikes = {}, key = info.key, name = info.name, untilT = GetGameTimer() + 10 * 60000 }
    local model = VAN_RIDERS[math.random(#VAN_RIDERS)]
    GMC.loadModel(model)
    for seat = -1, 0 do
        local ped = CreatePedInsideVehicle(veh, 4, model, seat, true, false)
        armPed(ped, info.key)
        v.peds[#v.peds + 1] = ped
    end
    v.driver = v.peds[1]
    SetVehicleDoorsLocked(veh, 1)
    TaskVehicleDriveWander(v.driver, veh, 15.0, 786603)
    -- two bikes riding escort behind it
    for n = 1, 2 do
        local back = GetOffsetFromEntityInWorldCoords(veh, (n == 1) and -1.2 or 1.2, -8.0 * n, 0.0)
        local rider, bike = spawnRider(v, n, back, GetEntityHeading(veh))
        if rider then TaskVehicleEscort(rider, bike, veh, -1, 25.0, 786603, 6.0 + n * 4.0, 0, 20.0) end
    end
    -- a big red van icon on the map and the minimap, with a GPS route (the user asked for one, 2026-12-06)
    local blip = AddBlipForEntity(veh)
    SetBlipSprite(blip, 67) SetBlipColour(blip, 1) SetBlipScale(blip, 1.1)
    SetBlipAsShortRange(blip, false) SetBlipFlashes(blip, true) SetBlipPriority(blip, 12)
    SetBlipRoute(blip, true) SetBlipRouteColour(blip, 1)
    SetTimeout(10000, function() if DoesBlipExist(blip) then SetBlipFlashes(blip, false) end end)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName(('%s delivery van'):format(info.name)) EndTextCommandSetBlipName(blip)
    v.blip = blip
    van = v
    local vp = GetEntityCoords(veh)
    print(('[gmc_gangs] delivery van at %.0f %.0f, %.0f m away, %d crew'):format(vp.x, vp.y, #(vp - GetEntityCoords(me)), #v.peds))
    say(('Word on the street: a %s delivery van is running product and guns through the area, two bikes riding with it. Your GPS is set on it. Take it if you dare - they\'ll fight for it.'):format(info.name), 'warning', 'Street')

    CreateThread(function()
        local shown = nil
        local farSince = nil
        while van == v do
            local sleep = 250
            local me2 = PlayerPedId()
            local p = GetEntityCoords(me2)
            local alive = DoesEntityExist(veh) and not IsEntityDead(veh)
            local vpos = DoesEntityExist(veh) and GetEntityCoords(veh) or p
            local dist = #(p - vpos)
            local driving = alive and GetPedInVehicleSeat(veh, -1) == me2
            -- they fight back when you make a move on it
            if not v.hostile and dist < 30.0 then
                sleep = 0
                local myVeh = GetVehiclePedIsIn(me2, false)
                if (IsPlayerFreeAiming(PlayerId()) and dist < 25.0) or IsPedShooting(me2)
                    or GetVehiclePedIsTryingToEnter(me2) == veh or driving
                    or HasEntityBeenDamagedByEntity(veh, me2, true) or (myVeh ~= 0 and HasEntityBeenDamagedByEntity(veh, myVeh, true))
                    or (not IsPedInAnyVehicle(me2, false) and GetEntitySpeed(veh) < 1.0 and dist < 7.0) then
                    goHostile(v)
                end
                for _, ped in ipairs(v.peds) do
                    if not v.hostile and DoesEntityExist(ped) and HasEntityBeenDamagedByEntity(ped, me2, true) then goHostile(v) end
                end
            end
            -- you took it
            if driving and not v.stolen then
                v.stolen = true
                SetBlipRoute(blip, false)
                SetBlipColour(blip, 2)
                BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('The stolen van') EndTextCommandSetBlipName(blip)
                lib.callback.await('gmc_gangs:vanTaken', false)
                say(('You\'ve got the %s van and everything in it. Lose anybody following you, then stop somewhere, get out and unload it from the back (A) into your stash.'):format(v.name), 'success', 'Street')
                -- they send people after it
                SetTimeout(20000, function()
                    if van ~= v or v.unloaded or not DoesEntityExist(veh) then return end
                    local from2 = GMC.randomRoadSpot(GetEntityCoords(veh), 120.0, 200.0)
                    for n = 1, 2 do
                        local rider, bike = spawnRider(v, n, from2 + vector3(n * 2.0, 0.0, 0.0), 0.0)
                        if rider then
                            SetBlockingOfNonTemporaryEvents(rider, false)
                            TaskVehicleChase(rider, PlayerPedId())
                            SetRelationshipBetweenGroups(5, vanGroup(), `PLAYER`)
                        end
                    end
                    say(('The %s found out. Two bikes are coming for their van.'):format(v.name), 'error', 'Street')
                end)
            end
            -- unloading: van stopped, you on foot at the back, nobody from their crew close
            local promptText = nil
            if alive and not v.unloaded and not IsPedInAnyVehicle(me2, false) and GetEntitySpeed(veh) < 1.0 then
                local behind = GetOffsetFromEntityInWorldCoords(veh, 0.0, -3.2, 0.0)
                if #(p - behind) < 2.5 then
                    sleep = 0
                    local threat = false
                    for _, ped in ipairs(v.peds) do
                        if DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) and not (GMC.isDown and GMC.isDown(ped))
                            and #(GetEntityCoords(ped) - p) < 50.0 then threat = true end
                    end
                    promptText = threat and 'Their crew is still here - deal with them first' or '[E] Unload the van into your stash'
                    if not threat and IsControlJustReleased(0, C.ActionKey) then
                        GMC.prompt(nil) shown = nil
                        SetVehicleDoorOpen(veh, 2, false, false) SetVehicleDoorOpen(veh, 3, false, false)
                        if lib.progressBar({ duration = 8000, label = 'Unloading the van...', canCancel = true, disable = { move = true, car = true } }) then
                            local ok, what = lib.callback.await('gmc_gangs:robDelivery', false)
                            if ok then say(('It\'s all in your stash: %s. The %s will want blood for this.'):format(what, v.name), 'success', 'Street')
                            else say('There\'s nothing left in it.', 'error', 'Street') end
                            v.unloaded = true
                            SetVehicleDoorShut(veh, 2, false) SetVehicleDoorShut(veh, 3, false)
                            break
                        end
                    end
                end
            end
            if promptText then
                if shown ~= promptText then GMC.prompt(promptText) shown = promptText end
            elseif shown then GMC.prompt(nil) shown = nil end
            -- when to let it go
            if not alive then
                if GetGameTimer() > v.untilT or dist > 250.0 then break end
            elseif v.stolen then
                -- yours until you unload it; if you walk away from it for 3 minutes it's gone
                if dist > 300.0 and not driving then farSince = farSince or GetGameTimer() else farSince = nil end
                if farSince and GetGameTimer() - farSince > 180000 then say('You left the van too long. Somebody else got it.', 'error', 'Street') break end
            elseif GetGameTimer() > v.untilT and dist > 150.0 then
                break
            end
            Wait(sleep)
        end
        if shown then GMC.prompt(nil) end
        -- the crew and bikes go once you're away from them; an unloaded van is yours
        local vv = v
        CreateThread(function()
            local t = GetGameTimer()
            while GetGameTimer() - t < 120000 do
                local near = false
                for _, ped in ipairs(vv.peds) do
                    if DoesEntityExist(ped) and #(GetEntityCoords(ped) - GetEntityCoords(PlayerPedId())) < 120.0 then near = true end
                end
                if not near then break end
                Wait(2000)
            end
            vanCleanup(vv)
        end)
        RemoveBlip(blip)
        van = nil
    end)
end)

AddEventHandler('onResourceStop', function(r)
    if r ~= GetCurrentResourceName() then return end
    for _, d in pairs(dealers) do if d and DoesEntityExist(d.ped) then DeleteEntity(d.ped) end end
    if van then vanCleanup(van) end
end)


-- ------------------------------------------------------------------ RECOGNIZED ON THE STREET (2026-12-06, user rule)
-- A gang or club with a beef against you (marked / feud) can recognize you on the street.
-- In your cut, they think twice - a whole club stands behind you. Without it, they
-- come at you a lot more often.
local function wearingCut()
    local d = GetPedDrawableVariation(PlayerPedId(), 11)
    return d >= 157 and d <= 161
end
CreateThread(function()
    local lastCut, nextSpot = nil, 0
    while true do
        Wait(3000)
        local cut = wearingCut()
        if cut ~= lastCut then lastCut = cut LocalPlayer.state:set('gmcCut', cut, true) end
        local me = PlayerPedId()
        if S and S.feuds and #S.feuds > 0 and GetGameTimer() > nextSpot and not IsEntityDead(me) and not IsPedInAnyVehicle(me, false) then
            local p = GetEntityCoords(me)
            local byKey, modelKey = {}, {}
            for _, f in ipairs(S.feuds) do
                if (f.left or 0) > 0 then
                    byKey[f.key] = f
                    if f.gang and GANG[f.gang] then for _, m in ipairs(GANG[f.gang].models or {}) do modelKey[m] = f.key end end
                end
            end
            local spotted = {}
            for _, ped in ipairs(GetGamePool('CPed')) do
                if ped ~= me and not IsPedAPlayer(ped) and not IsPedDeadOrDying(ped, true) and not IsPedInAnyVehicle(ped, false)
                    and #(GetEntityCoords(ped) - p) < 22.0 then
                    local key = (tagged[ped] and tagged[ped].key) or modelKey[GetEntityModel(ped)]
                    if key and byKey[key] then
                        spotted[key] = spotted[key] or {}
                        spotted[key][#spotted[key] + 1] = ped
                    end
                end
            end
            for key, peds in pairs(spotted) do
                local seen = false
                for _, ped in ipairs(peds) do if HasEntityClearLosToEntity(ped, me, 17) then seen = true break end end
                if seen and math.random() < (cut and 0.06 or 0.18) then
                    nextSpot = GetGameTimer() + 180000
                    local f = byKey[key]
                    for _, ped in ipairs(peds) do
                        if not tagged[ped] then tagged[ped] = { key = key, role = 'member' } end
                    end
                    say(cut and ('The %s recognized you. Your colors did not scare them off this time.'):format(f.name)
                        or ('The %s recognized you - out here without your cut, no club behind you. They are coming.'):format(f.name), 'error')
                    print(('[gmc_gangs] recognized by %s (%d of them), cut %s'):format(key, #peds, tostring(cut)))
                    hostile(peds, f.violence, key, f.name)
                    break
                end
            end
        end
    end
end)

-- ===========================================================================
-- CLASHES (2026-12-06): one crew rolling on another, announced first (see server.lua).
-- On the map while it's coming; when it kicks off and you're close, both crews are
-- really there fighting. Your crew's side and its allies' side treat you as one of
-- theirs; if you have no side, the first side you shoot at decides it.
-- ===========================================================================
local CLC = C.Clash
local clash = nil          -- the server's view + { blips, scene }
local _, RELA = AddRelationshipGroup('GMC_CLASH_ATT')
local _, RELD = AddRelationshipGroup('GMC_CLASH_DEF')

local function clashSide(side)
    SetRelationshipBetweenGroups(5, RELA, RELD) SetRelationshipBetweenGroups(5, RELD, RELA)
    SetRelationshipBetweenGroups(0, RELA, RELA) SetRelationshipBetweenGroups(0, RELD, RELD)
    local a = side == 'att' and 1 or (side == 'def' and 5 or 3)
    local d = side == 'def' and 1 or (side == 'att' and 5 or 3)
    SetRelationshipBetweenGroups(a, RELA, `PLAYER`) SetRelationshipBetweenGroups(a, `PLAYER`, RELA)
    SetRelationshipBetweenGroups(d, RELD, `PLAYER`) SetRelationshipBetweenGroups(d, `PLAYER`, RELD)
end

local function clearClashBlips()
    if clash and clash.blips then for _, b in ipairs(clash.blips) do if DoesBlipExist(b) then RemoveBlip(b) end end clash.blips = nil end
end

local function clearScene(walkAway)
    if not (clash and clash.scene) then return end
    for _, side in ipairs({ 'att', 'def' }) do
        for _, ped in ipairs(clash.scene[side].peds) do
            if DoesEntityExist(ped) then
                if walkAway and not IsPedDeadOrDying(ped, true) then
                    ClearPedTasks(ped) TaskWanderStandard(ped, 10.0, 10) SetPedAsNoLongerNeeded(ped)
                elseif not walkAway then
                    DeleteEntity(ped)
                else
                    SetPedAsNoLongerNeeded(ped) -- the bodies stay (the city ambulance comes for them)
                end
            end
        end
    end
    clash.scene = nil
end

local function clashBlips()
    clearClashBlips()
    local r = AddBlipForRadius(clash.at.x, clash.at.y, 0.0, 90.0)
    SetBlipColour(r, clash.phase == 'live' and 1 or 47) SetBlipAlpha(r, 120)
    local b = AddBlipForCoord(clash.at.x, clash.at.y, 0.0)
    SetBlipSprite(b, 84) SetBlipColour(b, 1) SetBlipScale(b, 1.0) SetBlipAsShortRange(b, false)
    if clash.phase == 'live' then SetBlipFlashes(b, true) end
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(('%s: %s vs %s'):format(clash.phase == 'live' and 'FIGHT' or 'Coming', clash.attName, clash.defName))
    EndTextCommandSetBlipName(b)
    clash.blips = { r, b }
end

RegisterNetEvent('gmc_gangs:clash', function(v)
    if v.phase == 'over' then
        if clash and clash.id == v.id then clearClashBlips() clearScene(true) clash = nil end
        return
    end
    if clash and clash.id ~= v.id then clearClashBlips() clearScene(false) clash = nil end
    local keep = clash
    clash = v
    if keep then
        clash.scene = keep.scene
        clash.picked = keep.picked
        clash.mySide = keep.picked or v.mySide
    end
    clashSide(clash.mySide)
    clashBlips()
end)

local GUNS = { `WEAPON_PISTOL`, `WEAPON_MICROSMG`, `WEAPON_PISTOL`, `WEAPON_SAWNOFFSHOTGUN` }
local function clashFighter(side, spot)
    local key = side == 'att' and clash.att or clash.def
    local p = walkable(spot, 8)
    if not p then return end
    local ped = biker(p, math.random(0, 359) + 0.0, key)
    if not ped then return end
    SetPedRelationshipGroupHash(ped, side == 'att' and RELA or RELD)
    GiveWeaponToPed(ped, GUNS[math.random(#GUNS)], 250, false, true)
    SetPedArmour(ped, 25)
    SetPedCombatAttributes(ped, 5, true)   -- fight armed people even when they could run
    SetPedCombatMovement(ped, 2)           -- advance
    SetPedCombatRange(ped, 1)
    TaskCombatHatedTargetsAroundPed(ped, 120.0, 0)
    local s = clash.scene[side]
    s.peds[#s.peds + 1] = ped
    s.spawned = s.spawned + 1
end

local function buildScene(me)
    local ang = math.rad(math.random(0, 359))
    local z = GMC.groundZ(clash.at.x, clash.at.y, me.z + 60.0)
    local c = vector3(clash.at.x, clash.at.y, z)
    clash.scene = {
        att = { peds = {}, spawned = 0, spot = vector3(c.x + math.cos(ang) * 22.0, c.y + math.sin(ang) * 22.0, z) },
        def = { peds = {}, spawned = 0, spot = vector3(c.x - math.cos(ang) * 22.0, c.y - math.sin(ang) * 22.0, z) },
        counted = {},
    }
    for _, side in ipairs({ 'att', 'def' }) do
        local sp = clash.scene[side].spot
        clash.scene[side].spot = vector3(sp.x, sp.y, GMC.groundZ(sp.x, sp.y, me.z + 60.0))
        for _ = 1, CLC.perSide do clashFighter(side, clash.scene[side].spot) end
    end
    print(('[gmc_gangs] clash %d on screen: %d vs %d fighters'):format(clash.id, #clash.scene.att.peds, #clash.scene.def.peds))
end

CreateThread(function()
    while true do
        Wait(500)
        if clash and clash.phase == 'live' then
            local me = PlayerPedId()
            local pos = GetEntityCoords(me)
            local d = #(vector2(pos.x, pos.y) - vector2(clash.at.x, clash.at.y))
            if not clash.scene and d < CLC.range then
                buildScene(pos)
            elseif clash.scene and d > CLC.range + 150.0 then
                clearScene(false)
            end
            local sc = clash.scene
            if sc then
                for _, side in ipairs({ 'att', 'def' }) do
                    local alive = 0
                    for _, ped in ipairs(sc[side].peds) do
                        if DoesEntityExist(ped) then
                            if IsPedDeadOrDying(ped, true) then
                                if not sc.counted[ped] then
                                    sc.counted[ped] = true
                                    if GetPedSourceOfDeath(ped) == me then TriggerServerEvent('gmc_gangs:clashKill', clash.id, side) end
                                end
                            else
                                alive = alive + 1
                                -- no side yet: whoever you shoot at becomes your enemy
                                if not clash.mySide and HasEntityBeenDamagedByEntity(ped, me, true) then
                                    clash.picked = side == 'att' and 'def' or 'att'
                                    clash.mySide = clash.picked
                                    clashSide(clash.mySide)
                                    GMC.notify('Clash', ('You picked a side: you are with the %s now.'):format(clash.mySide == 'att' and clash.attName or clash.defName), 'warning', 7000)
                                end
                                if not IsPedInCombat(ped, 0) then TaskCombatHatedTargetsAroundPed(ped, 120.0, 0) end
                            end
                        end
                    end
                    -- reinforcements keep coming while the fight is on
                    if alive < math.ceil(CLC.perSide / 2) and sc[side].spawned < CLC.maxSpawn then clashFighter(side, sc[side].spot) end
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(r)
    if r == GetCurrentResourceName() and clash then clearClashBlips() clearScene(false) end
end)


-- (2026-12-06) mutiny: your people turn on the boss with you
RegisterNetEvent('gmc_gangs:mutinyGo', function(gid, turned)
    local g = GANG[gid]
    local h = hoods[gid]
    say(('Your people are ready. Get to %s and put %s down.'):format(g.hood, g.boss), 'warning', g.name)
    CreateThread(function()
        local t = GetGameTimer()
        while GetGameTimer() - t < 1800000 do
            h = hoods[gid]
            if h and h.boss and DoesEntityExist(h.boss) and #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(h.boss)) < 60.0 then break end
            Wait(2000)
        end
        if not h or not h.boss or not DoesEntityExist(h.boss) then return end
        local _, bossGrp = AddRelationshipGroup('GMC_MUTINY_BOSS')
        SetRelationshipBetweenGroups(5, bossGrp, `PLAYER`) SetRelationshipBetweenGroups(5, `PLAYER`, bossGrp)
        SetRelationshipBetweenGroups(5, bossGrp, h.group) SetRelationshipBetweenGroups(5, h.group, bossGrp)
        SetPedRelationshipGroupHash(h.boss, bossGrp)
        SetBlockingOfNonTemporaryEvents(h.boss, false)
        TaskCombatPed(h.boss, PlayerPedId(), 0, 16)
        local n = 0
        for _, p in ipairs(h.peds) do
            if p ~= h.boss and DoesEntityExist(p) and not IsPedDeadOrDying(p, true) and n < math.max(2, turned) then
                n = n + 1
                SetBlockingOfNonTemporaryEvents(p, false)
                TaskCombatPed(p, h.boss, 0, 16)
            end
        end
        say(('%d of them pull on %s with you. Finish it.'):format(n, g.boss), 'warning', g.name)
    end)
end)
