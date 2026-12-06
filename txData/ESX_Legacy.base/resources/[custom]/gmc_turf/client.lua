local C = Config
local CP = C.Compound
local T = C.Takeover
local S = nil              -- state from the server
local compound = { peds = {}, qm = nil, key = nil }
local W = nil              -- the fight in progress
local offered = {}         -- peds you already offered product to
local blip = nil

local function say(text, kind, title) GMC.notify(title or CP.label, text, kind or 'inform', 9000) end

local function refresh()
    local r = lib.callback.await('gmc_turf:state', false)
    if r then S = r end
    if blip then
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName('Black market (Compound)')
        EndTextCommandSetBlipName(blip)
        SetBlipColour(blip, (S and S.member) and 2 or CP.blip.colour)
    end
    return S
end

local function stashText()
    if not S then return 'Empty' end
    local parts = {}
    for _, p in ipairs(C.Product) do
        local n = S.stock[p.id] or 0
        if n > 0 then parts[#parts + 1] = ('%s %d'):format(p.label, n) end
    end
    return #parts > 0 and table.concat(parts, ', ') or 'Empty - buy at the compound'
end

local function shelfText()
    if not S or not S.shelf then return '?' end
    local parts = {}
    for _, p in ipairs(C.Product) do parts[#parts + 1] = ('%s %d'):format(p.label, S.shelf[p.id] or 0) end
    return table.concat(parts, ', ')
end

local function hasStock()
    if not S then return false end
    for _, n in pairs(S.stock) do if n > 0 then return true end end
    return false
end

local function supply(fn, ...)
    if GetResourceState('gmc_supply') ~= 'started' then return nil end
    local args = { ... }
    local ok, r = pcall(function() return exports.gmc_supply[fn](nil, table.unpack(args)) end)
    return ok and r or nil
end

-- relationship groups for fights
local _, ENEMY = AddRelationshipGroup('GMC_TURF_ENEMY')
local _, FRIEND = AddRelationshipGroup('GMC_TURF_FRIEND')
local PLAYER_GROUP = `PLAYER`
SetRelationshipBetweenGroups(5, ENEMY, PLAYER_GROUP) SetRelationshipBetweenGroups(5, PLAYER_GROUP, ENEMY)
SetRelationshipBetweenGroups(5, ENEMY, FRIEND) SetRelationshipBetweenGroups(5, FRIEND, ENEMY)
SetRelationshipBetweenGroups(1, FRIEND, PLAYER_GROUP) SetRelationshipBetweenGroups(1, PLAYER_GROUP, FRIEND)

local function pick(list) return list[math.random(#list)] end

local function makePed(models, x, y, z, h)
    local model = pick(models)
    if not GMC.loadModel(model) then return nil end
    local gz = GMC.groundZ(x, y, z)
    local ped = CreatePed(4, model, x, y, gz, h or 0.0, false, true)
    SetModelAsNoLongerNeeded(model)
    return ped
end

local function arm(ped, group)
    GiveWeaponToPed(ped, pick(C.GuardWeapons), 250, false, true)
    SetPedArmour(ped, 40)
    SetPedAccuracy(ped, 30)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedCombatAttributes(ped, 46, true) -- always fight
    SetPedCombatAttributes(ped, 5, true)
    SetPedCombatAbility(ped, 1)
    SetPedCombatRange(ped, 2)
    SetPedRelationshipGroupHash(ped, group)
    SetPedKeepTask(ped, true)
end

-- spots around the compound yard: the guard ring plus jittered copies (50+ members live here)
local SPOTS = {}
for _, g in ipairs(CP.guards) do SPOTS[#SPOTS + 1] = g end
for i = 1, 20 do
    local g = CP.guards[(i - 1) % #CP.guards + 1]
    local a = math.rad(i * 37)
    SPOTS[#SPOTS + 1] = vector4(g.x + math.cos(a) * 2.5, g.y + math.sin(a) * 2.5, g.z, g.w)
end

-- ------------------------------------------------------------------ the compound when nobody's fighting
local function clearCompound()
    for _, p in ipairs(compound.peds) do if DoesEntityExist(p) then DeleteEntity(p) end end
    if compound.qm and DoesEntityExist(compound.qm) then DeleteEntity(compound.qm) end
    compound = { peds = {}, qm = nil, key = nil }
end

local function fillCompound()
    clearCompound()
    if not S then return end
    compound.key = ('%s:%d'):format(S.dominant, S.members)
    local q = CP.quartermaster
    if GMC.loadModel(C.QuartermasterModel) then
        compound.qm = CreatePed(4, C.QuartermasterModel, q.x, q.y, GMC.groundZ(q.x, q.y, q.z), q.w, false, true)
        SetEntityInvincible(compound.qm, true)
        FreezeEntityPosition(compound.qm, true)
        SetBlockingOfNonTemporaryEvents(compound.qm, true)
        TaskStartScenarioInPlace(compound.qm, 'WORLD_HUMAN_CLIPBOARD', 0, true)
        -- the quartermaster is an officer of the club that runs the Compound: he can die (2026-12-05)
        if not S.member then
            GMC.fighter(compound.qm, 'compound', { weapon = `WEAPON_PISTOL`, onKilled = function() TriggerServerEvent('gmc_turf:officerKilled') end })
        end
    end
    local acts = { 'WORLD_HUMAN_GUARD_STAND', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_STAND_IMPATIENT', 'WORLD_HUMAN_HANG_OUT_STREET' }
    local n = math.min(C.IdleMembers, S.members, #SPOTS)
    for i = 1, n do
        local g = SPOTS[i]
        local ped = makePed(C.GuardModels, g.x, g.y, g.z, g.w)
        if ped then
            GiveWeaponToPed(ped, `WEAPON_PISTOL`, 100, true, false)
            SetBlockingOfNonTemporaryEvents(ped, true)
            if S.member then SetPedRelationshipGroupHash(ped, FRIEND) else GMC.fighter(ped, 'compound', { weapon = `WEAPON_PISTOL` }) end
            TaskStartScenarioInPlace(ped, acts[(i - 1) % #acts + 1], 0, true)
            compound.peds[#compound.peds + 1] = ped
        end
    end
end

CreateThread(function()
    blip = AddBlipForCoord(CP.center.x, CP.center.y, CP.center.z)
    SetBlipSprite(blip, CP.blip.sprite) SetBlipColour(blip, CP.blip.colour) SetBlipScale(blip, 0.9) SetBlipAsShortRange(blip, false)
    Wait(4000)
    refresh()
    while true do
        local d = #(GetEntityCoords(PlayerPedId()) - CP.center)
        if not W then
            if d < 160.0 then
                local key = S and ('%s:%d'):format(S.dominant, S.members)
                if not compound.qm or not DoesEntityExist(compound.qm) or compound.key ~= key then fillCompound() end
            elseif d > 200.0 and compound.qm then
                clearCompound()
            end
        end
        Wait(3000)
    end
end)

CreateThread(function()
    while true do
        Wait(20000)
        if not W then refresh() end
    end
end)

-- ------------------------------------------------------------------ quartermaster
local function buyMenu()
    local opts = {}
    for _, p in ipairs(C.Product) do
        local price = S.member and math.floor(p.buy * (1 - C.OwnerDiscount)) or p.buy
        local shelf = S.shelf and S.shelf[p.id] or 0
        opts[#opts + 1] = {
            title = S.mine and ('%s - take it (%d on the shelf)'):format(p.label, shelf) or ('%s - $%d a %s (%d on the shelf)'):format(p.label, price, p.unit, shelf),
            description = ('Sells for $%d-%d on the street, $%d to a club at its party. You have %d.'):format(p.street[1], p.street[2], p.mc, S.stock[p.id] or 0),
            disabled = shelf <= 0,
            onSelect = function()
                local qty = GMC.choose(('How many %ss of %s?'):format(p.unit, p.label), {
                    { label = S.mine and '1' or ('1  ($%d)'):format(price), value = 1 }, { label = S.mine and '5' or ('5  ($%d)'):format(price * 5), value = 5 },
                    { label = S.mine and '10' or ('10  ($%d)'):format(price * 10), value = 10 }, { label = S.mine and '25' or ('25  ($%d)'):format(price * 25), value = 25 },
                })
                if not qty then return end
                local ok, msg = lib.callback.await('gmc_turf:buy', false, p.id, qty)
                say(msg, ok and 'success' or 'error')
                refresh()
            end,
        }
    end
    lib.registerContext({ id = 'gmc_qm_buy', title = S.mine and 'Take product from the shelf' or 'Product (for selling)', menu = 'gmc_qm', options = opts })
    lib.showContext('gmc_qm_buy')
end

local function quartermaster()
    refresh()
    if not S then return end
    local opts = {
        { title = S.mine and 'Take product to sell' or 'Buy product to sell', description = ('On the shelf: %s. Your stash: %s'):format(shelfText(), stashText()), arrow = true, onSelect = buyMenu },
    }
    if S.mine or S.member then
        opts[#opts + 1] = { title = S.mine and 'Order from the cartel' or 'Do a supply run',
            description = 'The product comes from a cartel in another city. Somebody has to go get it: a dock, an air drop, the water, or a shipping container.',
            arrow = true, onSelect = function() supply('Menu') end }
    end
    for i, g in ipairs(C.CarryGuns) do
        local price = S.member and math.floor(g.price * (1 - C.OwnerDiscount)) or g.price
        opts[#opts + 1] = { title = ('%s - $%d'):format(g.label, price), description = 'For you to carry. No license, no serial - illegal.',
            onSelect = function() local ok, msg = lib.callback.await('gmc_turf:buyGun', false, i) say(msg, ok and 'success' or 'error') end }
    end
    if S.mine then
        opts[#opts + 1] = { title = ('Recruit members - $%d each  (%d at the compound)'):format(C.Guards.hire, S.guards),
            description = ('A dominant club needs %d+ members at the compound to hold it against the other clubs.'):format(S.need),
            onSelect = function()
                local n = GMC.choose('How many?', { { label = '1', value = 1 }, { label = '5', value = 5 }, { label = '10', value = 10 } })
                if not n then return end
                local ok, msg = lib.callback.await('gmc_turf:hire', false, n) say(msg, ok and 'success' or 'error') refresh()
            end }
        opts[#opts + 1] = { title = ('Collect the cut - $%d'):format(S.pot), description = ('Every dealer in the city pays the compound. $%d a day.'):format(C.DailyCut),
            disabled = S.pot <= 0,
            onSelect = function() local ok, msg = lib.callback.await('gmc_turf:collect', false) say(msg, ok and 'success' or 'error') refresh() end }
    end
    lib.registerContext({ id = 'gmc_qm', title = ('%s - quartermaster'):format(S.dominant), options = opts })
    lib.showContext('gmc_qm')
end

-- ------------------------------------------------------------------ selling on the street / at parties
local function nearParty()
    local t = GlobalState.gmcTime
    local p = GetEntityCoords(PlayerPedId())
    for _, c in ipairs(C.Clubs) do
        if (LocalPlayer.state.gmcInside == c.id or #(p - c.coords) < 60.0) and GmcTime.IsPartyNight(c.night, t) then return c end
    end
end

local function buyerNearby()
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    local party = nearParty()
    local best, bestD = nil, 1.8
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me and not offered[ped] and IsPedHuman(ped) and not IsPedAPlayer(ped) and not IsPedDeadOrDying(ped, true)
            and not IsPedInAnyVehicle(ped, true) then
            local d = #(GetEntityCoords(ped) - p)
            if d < bestD then
                local t = GetPedType(ped)
                local scripted = IsEntityAMissionEntity(ped)
                -- strangers on the street, or the crowd at a club party; never cops, guards, shopkeepers
                local uc = GetResourceState('gmc_undercover') == 'started' and exports.gmc_undercover:IsOurPed(ped)
                if t ~= 6 and t ~= 27 and t ~= 29 and (not scripted or party or uc) and ped ~= compound.qm then
                    best, bestD = ped, d
                end
            end
        end
    end
    return best
end

local function handoff(ped)
    if GMC.loadAnimDict('mp_common') then
        TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 50, 0, false, false, false)
        TaskPlayAnim(ped, 'mp_common', 'givetake1_b', 8.0, -8.0, 2000, 50, 0, false, false, false)
    end
end

local function whoIs(ped)
    if GetResourceState('gmc_undercover') ~= 'started' then return 'them', nil end
    local ok, name, copId = pcall(function() return exports.gmc_undercover:NameOf(ped) end)
    if ok and name then return name, copId end
    return 'them', nil
end

local function offer(ped)
    offered[ped] = true
    local name, copId = whoIs(ped)
    local choices = {}
    for _, p in ipairs(C.Product) do
        local n = S.stock[p.id] or 0
        if n > 0 then choices[#choices + 1] = { label = ('%s  (you have %d)'):format(p.label, n), value = p.id } end
    end
    local item = GMC.choose(('Offer %s what?'):format(name), choices)
    if not item or not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return end
    local me = PlayerPedId()
    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, me, 1500)
    TaskTurnPedToFaceEntity(me, ped, 1500)
    Wait(1300)
    local here = GetEntityCoords(PlayerPedId())
    local r = lib.callback.await('gmc_turf:streetSell', false, item, copId, GetNameOfZone(here.x, here.y, here.z))
    if not r or r.result == 'none' then return end
    if r.result == 'refuse' then
        PlayAmbientSpeech1(ped, 'GENERIC_NO', 'SPEECH_PARAMS_FORCE_NORMAL')
        say(('%s: "Get away from me."'):format(name), 'error', 'No sale')
        TaskSmartFleePed(ped, me, 40.0, 15000, false, false)
    elseif r.result == 'undercover' then
        PlayAmbientSpeech1(ped, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
        say(('%s: "LSPD! You\'re under arrest!" %s is an undercover cop - and always will be. They took all %d of your %s. RUN.'):format(name, name, r.lost, r.label), 'error', 'Undercover!')
        SetPlayerWantedLevel(PlayerId(), 3, false)
        SetPlayerWantedLevelNow(PlayerId(), false)
        GiveWeaponToPed(ped, `WEAPON_PISTOL`, 60, false, true)
        TaskCombatPed(ped, me, 0, 16)
    else
        handoff(ped)
        Wait(2000)
        say(('Sold %d %s%s of %s to %s for $%d (dirty money).%s%s'):format(r.qty, r.unit, r.qty == 1 and '' or 's', r.label, name, r.total,
            r.club and (' ' .. r.club .. ' won\'t forget it.') or '', r.turf and (' ' .. r.turf) or ''), 'success', 'Sale')
        TaskWanderStandard(ped, 10.0, 10)
    end
    refresh()
end

-- ------------------------------------------------------------------ fights (in waves)
local function hud(text)
    SetTextFont(4) SetTextScale(0.6, 0.6) SetTextColour(255, 210, 60, 255) SetTextOutline() SetTextCentre(true)
    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(text) EndTextCommandDisplayText(0.5, 0.06)
end

-- a side: `pool` still to come, at most `max` on their feet at once
local function newSide(pool, max, spawn)
    return { pool = math.max(0, pool), max = max, spawn = spawn, peds = {}, dead = {} }
end

local function tickSide(side)
    local alive = 0
    for i = #side.peds, 1, -1 do
        local p = side.peds[i]
        if not DoesEntityExist(p) or IsPedDeadOrDying(p, true) then
            table.remove(side.peds, i)
            side.dead[#side.dead + 1] = p
        else
            alive = alive + 1
        end
    end
    while alive < side.max and side.pool > 0 do
        side.pool = side.pool - 1
        local p = side.spawn()
        if p then side.peds[#side.peds + 1] = p alive = alive + 1 end
    end
    -- keep the yard from filling with bodies
    while #side.dead > 12 do
        local p = table.remove(side.dead, 1)
        if DoesEntityExist(p) then DeleteEntity(p) end
    end
    return alive
end

local function left(side) return #side.peds + side.pool end

local function spotAwayFrom(list, minDist)
    local me = GetEntityCoords(PlayerPedId())
    for _ = 1, 8 do
        local s = pick(list)
        if #(vector3(s.x, s.y, s.z) - me) > minDist then return s end
    end
    return pick(list)
end

local function fighter(models, group, at, spread)
    local x, y = at.x + math.random(-spread, spread) / 10.0, at.y + math.random(-spread, spread) / 10.0
    local ped = makePed(models, x, y, at.z, at.w or 0.0)
    if not ped then return nil end
    arm(ped, group)
    SetEntityAsMissionEntity(ped, true, true)
    TaskCombatHatedTargetsAroundPed(ped, 150.0, 0)
    return ped
end

local function endFight(won, alive)
    local w = W
    if not w then return end
    W = nil
    SetMaxWantedLevel(5)
    SetDispatchCopsForPlayer(PlayerId(), true)
    lib.callback.await('gmc_turf:warResult', false, won, alive or 0)
    for _, side in ipairs({ w.enemies, w.friends }) do
        if side then
            for _, p in ipairs(side.peds) do
                if DoesEntityExist(p) then ClearPedTasks(p) TaskWanderStandard(p, 10.0, 10) SetPedAsNoLongerNeeded(p) end
            end
            for _, p in ipairs(side.dead) do if DoesEntityExist(p) then SetPedAsNoLongerNeeded(p) end end
        end
    end
    refresh()
end

-- keep the cops out of club business while the shooting lasts
local function noCops()
    ClearPlayerWantedLevel(PlayerId())
    SetMaxWantedLevel(0)
    SetDispatchCopsForPlayer(PlayerId(), false)
end

local function fightLoop(kind, center, onTick)
    CreateThread(function()
        local nextTick = 0
        while W and W.kind == kind do
            Wait(0)
            if GetGameTimer() >= nextTick then
                nextTick = GetGameTimer() + 1000
                tickSide(W.enemies)
                if W.friends then tickSide(W.friends) end
            end
            local ped = PlayerPedId()
            if IsEntityDead(ped) or #(GetEntityCoords(ped) - center) > 250.0 then
                onTick('lost')
                break
            end
            if onTick('tick') == 'done' then break end
        end
    end)
end

local function takeover()
    local ok, res = lib.callback.await('gmc_turf:startWar', false)
    if not ok then say(res, 'error') return end
    clearCompound()
    noCops()
    local me = GetEntityCoords(PlayerPedId())
    W = { kind = 'takeover', started = GetGameTimer(), hold = 0 }
    W.enemies = newSide(res.defenders, T.maxAlive, function() return fighter(C.GuardModels, ENEMY, spotAwayFrom(SPOTS, 15.0), 20) end)
    local friendPool = #res.allies * T.alliesPerClub + math.floor((res.ownMembers or 0) / 3)
    W.friends = newSide(friendPool, T.maxFriends, function() return fighter(C.RaiderModels, FRIEND, vector4(me.x, me.y, me.z, 0.0), 50) end)
    PlaySoundFrontend(-1, 'CHECKPOINT_PERFECT', 'HUD_MINI_GAME_SOUNDSET', true)
    say(('War on %s! %d members are dug in at the compound - they come in waves. Kill them all, then hold the clubhouse door.%s'):format(res.dominant, res.defenders,
        friendPool > 0 and (' %d riders came with you%s.'):format(friendPool, #res.allies > 0 and (' (allies: ' .. table.concat(res.allies, ', ') .. ')') or '')
        or ' Nobody came with you - you\'re on your own.'), 'error', 'Takeover')
    fightLoop('takeover', CP.center, function(ev)
        if ev == 'lost' then say('The takeover failed. They still hold the compound.', 'error', 'Takeover') endFight(false) return 'done' end
        local secs = math.max(0, T.timeLimit - (GetGameTimer() - W.started) // 1000)
        if secs <= 0 then say('Out of time. They held the compound.', 'error', 'Takeover') endFight(false) return 'done' end
        local n = left(W.enemies)
        if n > 0 then
            hud(('Defenders left: %d      Your side: %d      %d:%02d'):format(n, left(W.friends) + 1, secs // 60, secs % 60))
        else
            local f = CP.flag
            DrawMarker(1, f.x, f.y, f.z - 1.0, 0, 0, 0, 0, 0, 0, 4.0, 4.0, 1.2, 255, 200, 40, 120, false, false, 2, false, nil, nil, false)
            if #(GetEntityCoords(PlayerPedId()) - f) < 4.0 then W.hold = W.hold + GetFrameTime() end
            hud(('Hold the door: %d / %d seconds'):format(math.floor(W.hold), T.holdSeconds))
            if W.hold >= T.holdSeconds then
                PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
                endFight(true, left(W.friends))
                say('The compound is yours. Your club runs the city now: every drug and gun goes through you. Recruit members (50+), make allies, and keep the cartel shipments coming.', 'success', 'Takeover')
                return 'done'
            end
        end
    end)
end

RegisterNetEvent('gmc_turf:raid', function(r)
    if W then return end
    clearCompound()
    noCops()
    W = { kind = 'raid', started = GetGameTimer() }
    W.friends = newSide(r.guards + #r.allies * T.alliesPerClub, T.maxFriends, function() return fighter(C.GuardModels, FRIEND, pick(SPOTS), 15) end)
    W.enemies = newSide(r.raiders, T.maxAlive, function()
        local from = pick(CP.raidFrom)
        local ped = fighter(C.RaiderModels, ENEMY, vector4(from.x, from.y, from.z, 0.0), 40)
        if ped then TaskGoToCoordAnyMeans(ped, CP.flag.x, CP.flag.y, CP.flag.z, 3.0, 0, false, 786603, 0.0) end
        return ped
    end)
    PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
    say(('RAID! %s are hitting your compound with %d riders. Hold it!'):format(table.concat(r.against, ', '), r.raiders), 'error', 'Raid')
    fightLoop('raid', CP.center, function(ev)
        if ev == 'lost' then say('You went down / left - the raiders overran the compound.', 'error', 'Raid') endFight(false) return 'done' end
        local n = left(W.enemies)
        hud(('Raiders left: %d      Your members: %d'):format(n, left(W.friends)))
        if n == 0 then
            PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
            endFight(true, left(W.friends))
            say('You held the compound. They\'ll be back - keep your numbers up.', 'success', 'Raid')
            return 'done'
        end
    end)
end)

-- the dominant club hits your clubhouse (your club chose to be its enemy)
RegisterNetEvent('gmc_turf:clubAttack', function(a)
    if W then return end
    noCops()
    local c = a.coords
    W = { kind = 'clubhouse', started = GetGameTimer() }
    W.friends = newSide(6, 4, function() return fighter(C.RaiderModels, FRIEND, vector4(c.x, c.y, c.z, 0.0), 40) end)
    W.enemies = newSide(a.attackers, 10, function()
        local ang = math.rad(math.random(0, 359))
        local ped = fighter(C.GuardModels, ENEMY, vector4(c.x + math.cos(ang) * 55.0, c.y + math.sin(ang) * 55.0, c.z, 0.0), 30)
        if ped then TaskGoToCoordAnyMeans(ped, c.x, c.y, c.z, 3.0, 0, false, 786603, 0.0) end
        return ped
    end)
    PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
    say(('%s are hitting the %s clubhouse - %d of them. Defend it!'):format(a.by, a.name, a.attackers), 'error', a.name)
    fightLoop('clubhouse', c, function(ev)
        if ev == 'lost' then say('They wrecked the clubhouse. Brothers got hurt.', 'error', a.name) endFight(false) return 'done' end
        local n = left(W.enemies)
        hud(('%s attackers left: %d'):format(a.by, n))
        if n == 0 then
            PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
            endFight(true, left(W.friends))
            say('You drove them off. The club won\'t forget you stood your ground.', 'success', a.name)
            return 'done'
        end
    end)
end)

-- ------------------------------------------------------------------ invitations and sit-downs
local function answerInvite(inv)
    local choice = GMC.choose(('%s wants you'):format(inv.name), {
        { label = ('Accept - ride with %s'):format(inv.name), value = 'yes',
          description = inv.grim and 'Leave your club and patch in with the dominant club.' or 'Start as a hang-around. Earn your patch and climb the ranks.' },
        { label = 'Turn them down', value = 'no', description = 'They\'ll remember. Your standing with them drops.' },
        { label = 'Think about it', value = 'later', description = 'Answer later in phone > Clubs.' },
    })
    if not choice or choice == 'later' then say('Answer when you\'re ready: phone > Clubs.', 'inform', inv.name) return end
    local ok, msg = lib.callback.await('gmc_turf:answerInvite', false, choice == 'yes')
    if ok and choice == 'yes' then PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true) end
    say(msg, ok and (choice == 'yes' and 'success' or 'warning') or 'error', inv.name)
    refresh()
end

RegisterNetEvent('gmc_turf:invite', function(inv)
    local text
    if inv.grim then
        text = ('%s calls you. "You\'ve made a name for yourself, officer. The Grim Wardens could use a man like you at the compound. Think about it - but don\'t think too long."'):format(inv.leader)
    elseif inv.inPerson then
        text = ('%s pulls you aside. "We\'ve been watching you. You keep showing up, you don\'t cause trouble. You want to hang around with us for real?"'):format(inv.leader)
    else
        text = ('Your phone rings. It\'s %s from %s: "Word gets around. You\'ve been good to us. Come hang around with %s - if you want it."'):format(inv.leader, inv.name, inv.name)
    end
    lib.alertDialog({ header = ('%s - %s'):format(inv.leader, inv.name), content = text, centered = true })
    answerInvite(inv)
end)

local function answerSit(sit)
    local choice
    if sit.kind == 'own' then
        choice = GMC.choose(('Sit-down with %s'):format(sit.dominant or (S and S.dominant) or 'the dominant club'), {
            { label = 'Patch over to their side', value = 'patch', description = 'Better prices on product. They leave your club alone.' },
            { label = 'Alliance', value = 'ally', description = 'Partners, not puppets.' },
            { label = 'Walk out - become enemies', value = 'enemy', description = 'They will hit your club from time to time.' },
            { label = 'Decide later', value = 'later', description = 'Phone > Clubs. Not showing up at all makes you enemies.' },
        })
    else
        local what = sit.offer == 'patch' and 'want to patch over and ride for you' or 'want an alliance'
        choice = GMC.choose(('%s (%d members) %s'):format(sit.name, sit.members or 0, what), {
            { label = 'Accept', value = 'accept' },
            { label = 'Refuse - make them enemies', value = 'refuse', description = 'Your crew will hit them from time to time, and they\'ll raid you.' },
            { label = 'Decide later', value = 'later', description = 'Phone > Clubs. Leaving them waiting makes enemies.' },
        })
    end
    if not choice or choice == 'later' then return end
    local ok, msg = lib.callback.await('gmc_turf:answerSit', false, choice)
    say(msg, ok and 'success' or 'error', 'Sit-down')
    refresh()
end

RegisterNetEvent('gmc_turf:sitDown', function(sit)
    PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
    if sit.kind == 'own' then
        lib.alertDialog({ header = 'A sit-down', centered = true, content = ('%s has %d members now. That gets noticed. %s wants a sit-down: patch over, make an alliance, or be their enemy.')
            :format(sit.name, sit.members, sit.dominant) })
    else
        lib.alertDialog({ header = 'A sit-down', centered = true, content = ('%s (%d members) came to the compound to sit down with you. They %s.')
            :format(sit.name, sit.members, sit.offer == 'patch' and 'want to patch over and ride for your club' or 'want an alliance') })
    end
    answerSit(sit)
end)

-- ------------------------------------------------------------------ prompts
CreateThread(function()
    local shown = nil
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        local prompt, action = nil, nil
        if S and not W and not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            if #(p - CP.quartermaster.xyz) < 2.5 and compound.qm then
                prompt, action = ('[E] %s quartermaster'):format(S.member and 'Your' or S.dominant), quartermaster
            elseif #(p - CP.gate) < CP.gateRadius and not S.member and not S.war then
                prompt = S.club and ('[E] Declare war on %s (%d members)'):format(S.dominant, S.members) or ('%s compound - you need a club to take it'):format(S.dominant)
                action = S.club and takeover or nil
            end
        end
        if prompt then
            sleep = 0
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
            if action and IsControlJustReleased(0, C.ActionKey) then GMC.prompt(nil) shown = nil action() end
        elseif shown then
            GMC.prompt(nil) shown = nil
        end
        -- street sales: D-pad Left next to someone, with product in your stash
        if S and not W and not prompt and hasStock() and not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            local buyer = buyerNearby()
            OfferShownAt = buyer and GetGameTimer() or OfferShownAt
            if buyer then
                sleep = 0
                BeginTextCommandDisplayHelp('STRING')
                AddTextComponentSubstringPlayerName(('~INPUT_DETONATE~ Offer product to %s'):format((whoIs(buyer))))
                EndTextCommandDisplayHelp(0, false, false, -1)
                if IsControlJustReleased(0, 47) then offer(buyer) end
            else
                sleep = math.min(sleep, 250)
            end
        end
        Wait(sleep)
    end
end)

-- D-pad Left is "offer product" next to a buyer; the phone stays in your pocket then
OfferShownAt = 0
exports('OfferingProduct', function() return GetGameTimer() - OfferShownAt < 500 end)

-- ------------------------------------------------------------------ phone "Clubs" app
local STANCE = { ally = 'allied with %s', patched = 'patched over to %s', enemy = 'ENEMY of %s' }

exports('PhoneRows', function()
    refresh()
    if not S then return { { label = 'No signal', info = 'Try again in a moment.' } } end
    local rows = {}
    if S.invite then
        rows[#rows + 1] = { label = ('! %s wants you'):format(S.invite.name), info = ('%s is waiting for an answer'):format(S.invite.leader), id = 'invite' }
    end
    if S.sit then
        rows[#rows + 1] = { label = '! Sit-down waiting', info = S.sit.name .. ' - answer before it\'s too late', id = 'sit' }
    end
    rows[#rows + 1] = { label = 'Runs the city: ' .. S.dominant, id = 'route',
        info = ('%d members at the compound%s'):format(S.members, S.member and ' - YOUR club' or '') }
    rows[#rows + 1] = { label = 'Compound shelf', info = shelfText() }
    local run = supply('PhoneRow')
    if run then rows[#rows + 1] = { label = run.label, info = run.info, id = 'supply' } end
    if S.mine then
        local h = S.raidIn and math.floor(S.raidIn / 60) or nil
        rows[#rows + 1] = { label = ('Members at the compound: %d (need %d)'):format(S.guards, S.need),
            info = h and ('Next raid in about %d hours (%d clubs against you)'):format(h, #S.against) or 'Quiet for now.' }
        rows[#rows + 1] = { label = 'The cut', info = ('$%d waiting at the quartermaster'):format(S.pot) }
    elseif #S.allies > 0 then
        rows[#rows + 1] = { label = 'Your allies', info = table.concat(S.allies, ', ') }
    end
    rows[#rows + 1] = { label = 'Your stash', info = stashText(), id = 'stash' }
    if S.club then
        local extra = S.ownMembers and (' - %d members%s'):format(S.ownMembers, S.ownStance and (' - ' .. (STANCE[S.ownStance] or S.ownStance):format(S.dominant)) or '')
            or (S.rankLabel and (' - ' .. S.rankLabel) or '')
        rows[#rows + 1] = { label = 'Your club: ' .. S.club, info = (S.officer and 'Officer' or 'Member') .. extra }
    else
        rows[#rows + 1] = { label = 'Your club: none', info = 'Show up for the clubs - one may ask you in. Or start your own (Patch Maker).' }
    end
    for _, c in ipairs(C.Clubs) do
        if c.id ~= S.clubKey then
            local st = S.standing[c.id] or { standing = 0, allied = false }
            local w = S.world and S.world[c.id] or { members = 0, stance = 'neutral' }
            local stance = STANCE[w.stance] and (' - ' .. STANCE[w.stance]:format(S.dominant)) or ''
            rows[#rows + 1] = { label = c.name, id = 'club:' .. c.id, dim = not st.allied and st.standing < 5,
                info = (st.allied and 'YOUR ALLY' or ('Standing %d/%d'):format(st.standing, C.Alliance.need))
                    .. (' - %d members%s - %s'):format(w.members, stance, GmcTime.Days[c.night]) }
        end
    end
    if S.npc and S.clubKey ~= S.dominantKey then
        local g = S.standing[C.Home.id] or { standing = 0 }
        rows[#rows + 1] = { label = C.Home.name .. ' (dominant)', info = S.officer and ('Standing %d - they look at officers like you'):format(g.standing)
            or ('Standing %d - they only patch in officers of other clubs'):format(g.standing) }
    end
    if GetResourceState('gmc_undercover') == 'started' then
        local ok, uc = pcall(function() return exports.gmc_undercover:PhoneRows() end)
        if ok and uc then for _, row in ipairs(uc) do rows[#rows + 1] = row end end
    end
    return rows
end)

exports('PhoneSelect', function(id)
    if id == 'stash' then CreateThread(function() Wait(250) UseStash() end) return end
    if id == 'route' then
        SetNewWaypoint(CP.center.x, CP.center.y)
        say('Route set to the compound.', 'success')
        return
    end
    if id == 'invite' and S and S.invite then
        answerInvite({ clubId = S.invite.clubId, name = S.invite.name, leader = S.invite.leader, grim = S.invite.clubId == C.Home.id })
        return
    end
    if id == 'sit' and S and S.sit then
        answerSit({ kind = S.sit.offer == 'choose' and 'own' or 'npc', name = S.sit.name, offer = S.sit.offer, dominant = S.dominant })
        return
    end
    if id == 'supply' then supply('PhoneSelect') return end
    local clubId = id:match('^club:(.+)$')
    local c
    for _, x in ipairs(C.Clubs) do if x.id == clubId then c = x end end
    if not c then return end
    local what = GMC.choose(c.name, {
        { label = 'Sell them product', value = 'sell', description = 'In person, at their party. They pay club prices.' },
        { label = 'Propose an alliance', value = 'ally', description = ('Needs standing %d. Ask in person at their party. It lasts while you keep showing up.'):format(C.Alliance.need) },
        { label = 'Route to their clubhouse', value = 'route' },
    })
    if what == 'route' then
        SetNewWaypoint(c.coords.x, c.coords.y)
        say(('Route set. They party on %s nights, 20:00 - 04:00, and on every holiday.'):format(GmcTime.Days[c.night]), 'success', c.name)
    elseif what == 'ally' then
        local ok, msg = lib.callback.await('gmc_turf:propose', false, c.id)
        say(msg, ok and 'success' or 'error', c.name)
    elseif what == 'sell' then
        local choices = {}
        for _, p in ipairs(C.Product) do
            local n = S and S.stock[p.id] or 0
            if n > 0 then choices[#choices + 1] = { label = ('%s  (you have %d, they pay $%d each)'):format(p.label, n, p.mc), value = p.id } end
        end
        if #choices == 0 then say('Your stash is empty. Buy product at the compound.', 'error', c.name) return end
        local item = GMC.choose('Sell what?', choices)
        if not item then return end
        local ok, msg = lib.callback.await('gmc_turf:clubDeal', false, c.id, item)
        say(msg, ok and 'success' or 'error', c.name)
    end
    refresh()
end)

-- phone Maps app: clubhouses and the compound
exports('MapPlaces', function()
    local out = { { label = ('The Compound (%s)'):format(S and S.dominant or 'dominant club'), coords = CP.center, info = 'Drugs and untraceable guns' } }
    for _, c in ipairs(C.Clubs) do
        out[#out + 1] = { label = c.name .. ' clubhouse', coords = c.coords, info = ('Parties %s nights'):format(GmcTime.Days[c.night]) }
    end
    return out
end)

exports('Refresh', refresh)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    clearCompound()
    if W then
        SetMaxWantedLevel(5)
        SetDispatchCopsForPlayer(PlayerId(), true)
        for _, side in ipairs({ W.enemies, W.friends }) do
            if side then
                for _, p in ipairs(side.peds) do if DoesEntityExist(p) then DeleteEntity(p) end end
                for _, p in ipairs(side.dead) do if DoesEntityExist(p) then DeleteEntity(p) end end
            end
        end
    end
end)

-- ===========================================================================
-- BUYERS COME TO YOU (2026-12-05): carry product on foot and now and then somebody
-- on the street walks up and asks if you're holding. D-pad Left to sell to them.
-- ===========================================================================
local ASKS = { '"Psst. You holding?"', '"Hey... you got anything?"', '"Yo, you selling? I got cash."', '"Somebody said you\'re the guy. You got something?"', '"You straight? I need a little something."' }
CreateThread(function()
    local nextAt = GetGameTimer() + 30000
    while true do
        Wait(3000)
        local me = PlayerPedId()
        if GetGameTimer() > nextAt and S and not W and hasStock() and not IsPedInAnyVehicle(me, false) and not IsEntityDead(me)
            and not GMC.isMenuOpen() and GetPlayerWantedLevel(PlayerId()) == 0 then
            nextAt = GetGameTimer() + math.random(45000, 100000)
            local p = GetEntityCoords(me)
            local pick = nil
            for _, ped in ipairs(GetGamePool('CPed')) do
                if ped ~= me and not offered[ped] and IsPedHuman(ped) and not IsPedAPlayer(ped) and not IsPedDeadOrDying(ped, true)
                    and not IsPedInAnyVehicle(ped, true) and not IsEntityAMissionEntity(ped) then
                    local t = GetPedType(ped)
                    local d = #(GetEntityCoords(ped) - p)
                    if t ~= 6 and t ~= 27 and t ~= 29 and d > 12.0 and d < 45.0 then pick = ped break end
                end
            end
            if pick then
                SetBlockingOfNonTemporaryEvents(pick, true)
                ClearPedTasks(pick)
                TaskGoToEntity(pick, me, 25000, 1.3, 1.2, 0, 0)
                local untilT = GetGameTimer() + 25000
                while GetGameTimer() < untilT and DoesEntityExist(pick) and #(GetEntityCoords(pick) - GetEntityCoords(PlayerPedId())) > 1.8 do Wait(300) end
                if DoesEntityExist(pick) and #(GetEntityCoords(pick) - GetEntityCoords(PlayerPedId())) <= 2.2 then
                    ClearPedTasks(pick)
                    TaskTurnPedToFaceEntity(pick, PlayerPedId(), -1)
                    GMC.notify('Street', ASKS[math.random(#ASKS)] .. '  (D-pad Left to sell)', 'inform', 8000)
                    local waitUntil = GetGameTimer() + 20000
                    while GetGameTimer() < waitUntil and DoesEntityExist(pick) and not offered[pick] do Wait(500) end
                end
                if DoesEntityExist(pick) and not offered[pick] then
                    SetBlockingOfNonTemporaryEvents(pick, false)
                    ClearPedTasks(pick)
                    TaskWanderStandard(pick, 10.0, 10)
                end
            end
        end
    end
end)


-- ===========================================================================
-- USING YOUR STASH (2026-12-05). Phone > Clubs > Your stash.
--  weed: slows everything down, takes the pain away (some health back)
--  meth: you run faster and don't get tired, for a while
--  coke: you hit harder and shrug off hits, for a while
--  too much in a short time and you fall out
--  guns: pull one out (no serial number) with a magazine
-- ===========================================================================
local high = { uses = {}, untilT = 0 }
local USE = {
    weed = { verb = 'Roll one up and smoke it', anim = 'WORLD_HUMAN_SMOKING_POT', ms = 9000, fx = 'DrugsMichaelAliensFightIn',
             text = 'Everything slows down. The aches fade.' },
    meth = { verb = 'Take a hit', anim = nil, ms = 3000, fx = 'DrugsTrevorClownsFightIn',
             text = 'Your heart is pounding. You could run forever.' },
    coke = { verb = 'Do a line', anim = nil, ms = 3000, fx = 'DrugsDrivingIn',
             text = 'You feel ten feet tall. Bring it on.' },
}

local function wearOff()
    local pid, me = PlayerId(), PlayerPedId()
    SetRunSprintMultiplierForPlayer(pid, 1.0)
    SetPlayerMeleeWeaponDamageModifier(pid, 1.0)
    SetPlayerWeaponDefenseModifier(pid, 1.0)
    SetPlayerMeleeWeaponDefenseModifier(pid, 1.0)
    AnimpostfxStopAll()
    SetPedMotionBlur(me, false)
end

local function takeIt(item)
    local u = USE[item]
    local me, pid = PlayerPedId(), PlayerId()
    if u.anim then
        TaskStartScenarioInPlace(me, u.anim, 0, true)
        Wait(u.ms)
        ClearPedTasks(me)
    else
        RequestAnimDict('switch@trevor@trev_smoking_meth')
        local t0 = GetGameTimer()
        while not HasAnimDictLoaded('switch@trevor@trev_smoking_meth') and GetGameTimer() - t0 < 2000 do Wait(0) end
        if HasAnimDictLoaded('switch@trevor@trev_smoking_meth') then
            TaskPlayAnim(me, 'switch@trevor@trev_smoking_meth', 'trev_smoking_meth_loop', 8.0, -8.0, u.ms, 49, 0, false, false, false)
        end
        Wait(u.ms)
    end
    -- how much you've had lately
    local now = GetGameTimer()
    local recent = {}
    for _, t in ipairs(high.uses) do if now - t < 600000 then recent[#recent + 1] = t end end
    recent[#recent + 1] = now
    high.uses = recent
    if #recent >= 4 and item ~= 'weed' then
        GMC.notify('Your stash', 'Too much. Your chest locks up and the world goes black.', 'error', 9000)
        AnimpostfxPlay('DeathFailOut', 0, false)
        SetPedToRagdoll(me, 20000, 20000, 0, false, false, false)
        SetEntityHealth(me, math.max(110, GetEntityHealth(me) - 60))
        Wait(20000)
        AnimpostfxStopAll()
        high.uses = {}
        return
    end
    AnimpostfxPlay(u.fx, 3000, false)
    SetPedMotionBlur(me, true)
    if item == 'weed' then
        SetEntityHealth(me, math.min(GetEntityMaxHealth(me), GetEntityHealth(me) + 25))
    elseif item == 'meth' then
        SetRunSprintMultiplierForPlayer(pid, 1.25)
        RestorePlayerStamina(pid, 1.0)
    elseif item == 'coke' then
        SetPlayerMeleeWeaponDamageModifier(pid, 1.4)
        SetPlayerWeaponDefenseModifier(pid, 0.8)
        SetPlayerMeleeWeaponDefenseModifier(pid, 0.8)
    end
    GMC.notify('Your stash', u.text, 'success', 7000)
    high.untilT = GetGameTimer() + 120000
    local mine = high.untilT
    CreateThread(function()
        while GetGameTimer() < mine do
            if item == 'meth' then RestorePlayerStamina(pid, 1.0) end
            Wait(1000)
        end
        if high.untilT == mine then wearOff() GMC.notify('Your stash', 'It\'s wearing off.', 'inform', 5000) end
    end)
end

function UseStash()
    refresh()
    if not S then return end
    local opts = {}
    for _, p in ipairs(C.Product) do
        local n = S.stock[p.id] or 0
        if n > 0 then
            local u = USE[p.id]
            opts[#opts + 1] = { label = ('%s (%d)'):format(p.label, n), value = p.id,
                description = u and (u.verb .. '. Or sell it: walk around with it and buyers find you (D-pad Left), fill a gang\'s order, or sell at a club party.')
                    or 'Take one out of the stash: no serial number, comes with a magazine.' }
        end
    end
    if #opts == 0 then say('Your stash is empty. Buy product from a club dealer or at the compound.', 'inform') return end
    local item = GMC.choose('Your stash', opts, 'What do you want to do with it?')
    if not item then return end
    local actions = USE[item] and { { label = USE[item].verb, value = 'use' }, { label = 'How do I sell it?', value = 'sell' } }
        or { { label = 'Take one out', value = 'use' } }
    local what = GMC.choose(item:sub(1, 1):upper() .. item:sub(2), actions)
    if what == 'sell' then
        say('Walk around on foot with it in your stash: people come up asking "You holding?" - press D-pad Left to sell. Gangs post orders on your phone (Clubs > Street gangs). At a club party, the club pays the best price.', 'inform')
        return
    end
    if what ~= 'use' then return end
    if IsPedInAnyVehicle(PlayerPedId(), false) and USE[item] then say('Not while you\'re driving.', 'error') return end
    local ok, kind = lib.callback.await('gmc_turf:useStash', false, item)
    if not ok then say(kind or 'Not now.', 'error') return end
    if kind == 'gun' then say('You pull it out of the stash and check the clip. It\'s in your inventory.', 'success') return end
    takeIt(item)
end
