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
                local line = ({ ally = 'They ride with your club - you\'re safe here.', enemy = 'They\'re at war with your club. Watch yourself.',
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

-- ------------------------------------------------------------------ phone "Gangs" app
exports('PhoneRows', function()
    refresh()
    if not S then return { { label = 'No signal', info = 'Try again in a moment.' } } end
    local rows = {}
    if not S.club then
        rows[#rows + 1] = { label = 'Gangs buy from clubs', info = 'They won\'t deal with you until you ride with a club.' }
    end
    for _, r in ipairs(S.requests) do
        local g = GANG[r.gang]
        rows[#rows + 1] = { label = ('! %s: %d %s'):format(g.name, r.qty, r.label), id = 'req:' .. r.gang,
            info = ('$%d - %dh left - you have %d - see %s'):format(r.pay, r.hoursLeft, r.have, g.boss) }
    end
    for _, st in ipairs(S.gangs) do
        local g = GANG[st.id]
        local mine = S.club and (({ ally = 'ALLY of your club', enemy = 'ENEMY of your club' })[st.stance] or ('Loyalty %d'):format(st.mine)) or g.hood
        local side = st.closest and (' - rides with ' .. st.closest) or ''
        if st.enemyOf then side = side .. ' - hates ' .. st.enemyOf end
        rows[#rows + 1] = { label = ('%s (%s)'):format(g.name, g.hood), id = 'gang:' .. g.id, dim = st.stance == 'enemy', info = mine .. side }
    end
    for i = 1, math.min(4, #S.news) do rows[#rows + 1] = { label = 'Street news', info = S.news[i], dim = true } end
    return rows
end)

exports('PhoneSelect', function(id)
    local gid = id:match('^req:(.+)$') or id:match('^gang:(.+)$')
    local g = gid and GANG[gid]
    if not g then return end
    SetNewWaypoint(g.center.x, g.center.y)
    say(('Route set to %s. %s hangs out in the middle of the hood.'):format(g.hood, g.boss), 'success', g.name)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(hoods) do clearHood(id) end
end)
