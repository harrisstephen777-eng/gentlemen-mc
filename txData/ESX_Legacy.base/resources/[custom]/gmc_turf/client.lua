local C = Config
local CP = C.Compound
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
        AddTextComponentSubstringPlayerName(('The Compound (%s)'):format(S and S.dominant or '?'))
        EndTextCommandSetBlipName(blip)
        SetBlipColour(blip, (S and S.mine) and 2 or CP.blip.colour)
    end
    return S
end

local function productLabel(id) for _, p in ipairs(C.Product) do if p.id == id then return p end end end

local function stashText()
    if not S then return 'Empty' end
    local parts = {}
    for _, p in ipairs(C.Product) do
        local n = S.stock[p.id] or 0
        if n > 0 then parts[#parts + 1] = ('%s %d'):format(p.label, n) end
    end
    return #parts > 0 and table.concat(parts, ', ') or 'Empty - buy at the compound'
end

local function hasStock()
    if not S then return false end
    for _, n in pairs(S.stock) do if n > 0 then return true end end
    return false
end

-- relationship groups for fights
local _, ENEMY = AddRelationshipGroup('GMC_TURF_ENEMY')
local _, FRIEND = AddRelationshipGroup('GMC_TURF_FRIEND')
local PLAYER_GROUP = `PLAYER`
SetRelationshipBetweenGroups(5, ENEMY, PLAYER_GROUP) SetRelationshipBetweenGroups(5, PLAYER_GROUP, ENEMY)
SetRelationshipBetweenGroups(5, ENEMY, FRIEND) SetRelationshipBetweenGroups(5, FRIEND, ENEMY)
SetRelationshipBetweenGroups(1, FRIEND, PLAYER_GROUP) SetRelationshipBetweenGroups(1, PLAYER_GROUP, FRIEND)

local function pick(list) return list[math.random(#list)] end

local function makePed(models, x, y, z, h, networked)
    local model = pick(models)
    if not GMC.loadModel(model) then return nil end
    local gz = GMC.groundZ(x, y, z)
    local ped = CreatePed(4, model, x, y, gz, h or 0.0, networked or false, true)
    SetModelAsNoLongerNeeded(model)
    return ped
end

local function arm(ped, group)
    GiveWeaponToPed(ped, pick(C.GuardWeapons), 250, false, true)
    SetPedArmour(ped, 40)
    SetPedAccuracy(ped, 35)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedCombatAttributes(ped, 46, true) -- always fight
    SetPedCombatAttributes(ped, 5, true)
    SetPedCombatAbility(ped, 1)
    SetPedCombatRange(ped, 2)
    SetPedRelationshipGroupHash(ped, group)
    SetPedKeepTask(ped, true)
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
    compound.key = ('%s:%d'):format(S.dominant, S.guards)
    local q = CP.quartermaster
    if GMC.loadModel(C.QuartermasterModel) then
        compound.qm = CreatePed(4, C.QuartermasterModel, q.x, q.y, GMC.groundZ(q.x, q.y, q.z), q.w, false, true)
        SetEntityInvincible(compound.qm, true)
        FreezeEntityPosition(compound.qm, true)
        SetBlockingOfNonTemporaryEvents(compound.qm, true)
        TaskStartScenarioInPlace(compound.qm, 'WORLD_HUMAN_CLIPBOARD', 0, true)
    end
    local acts = { 'WORLD_HUMAN_GUARD_STAND', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_STAND_IMPATIENT' }
    local n = math.min(S.npc and 6 or S.guards, #CP.guards)
    for i = 1, n do
        local g = CP.guards[i]
        local ped = makePed(C.GuardModels, g.x, g.y, g.z, g.w)
        if ped then
            GiveWeaponToPed(ped, `WEAPON_PISTOL`, 100, true, false)
            SetBlockingOfNonTemporaryEvents(ped, true)
            if S.mine then SetPedRelationshipGroupHash(ped, FRIEND) end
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
                local key = S and ('%s:%d'):format(S.dominant, S.guards)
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
        local price = S.mine and math.floor(p.buy * (1 - C.OwnerDiscount)) or p.buy
        opts[#opts + 1] = {
            title = ('%s - $%d a %s'):format(p.label, price, p.unit),
            description = ('Sells for $%d-%d on the street, $%d to a club at its party. You have %d.'):format(p.street[1], p.street[2], p.mc, S.stock[p.id] or 0),
            onSelect = function()
                local qty = GMC.choose(('How many %ss of %s?'):format(p.unit, p.label), {
                    { label = ('1  ($%d)'):format(price), value = 1 }, { label = ('5  ($%d)'):format(price * 5), value = 5 },
                    { label = ('10  ($%d)'):format(price * 10), value = 10 }, { label = ('25  ($%d)'):format(price * 25), value = 25 },
                })
                if not qty then return end
                local ok, msg = lib.callback.await('gmc_turf:buy', false, p.id, qty)
                say(msg, ok and 'success' or 'error')
                refresh()
            end,
        }
    end
    lib.registerContext({ id = 'gmc_qm_buy', title = 'Product (for selling)', menu = 'gmc_qm', options = opts })
    lib.showContext('gmc_qm_buy')
end

local function quartermaster()
    refresh()
    if not S then return end
    local opts = {
        { title = 'Buy product to sell', description = ('Weed, meth, coke and guns. Your stash: %s'):format(stashText()), arrow = true, onSelect = buyMenu },
    }
    for i, g in ipairs(C.CarryGuns) do
        local price = S.mine and math.floor(g.price * (1 - C.OwnerDiscount)) or g.price
        opts[#opts + 1] = { title = ('%s - $%d'):format(g.label, price), description = 'For you to carry. No license, no serial - illegal.',
            onSelect = function() local ok, msg = lib.callback.await('gmc_turf:buyGun', false, i) say(msg, ok and 'success' or 'error') end }
    end
    if S.mine then
        opts[#opts + 1] = { title = ('Hire a guard - $%d  (%d / %d)'):format(C.Guards.hire, S.guards, S.maxGuards),
            description = 'More guards = a better chance when the other clubs raid you.',
            onSelect = function() local ok, msg = lib.callback.await('gmc_turf:hire', false) say(msg, ok and 'success' or 'error') refresh() end }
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
        if #(p - c.coords) < 60.0 and GmcTime.IsPartyNight(c.night, t) then return c end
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
                if t ~= 6 and t ~= 27 and t ~= 29 and (not scripted or party) and ped ~= compound.qm then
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

local function offer(ped)
    offered[ped] = true
    local choices = {}
    for _, p in ipairs(C.Product) do
        local n = S.stock[p.id] or 0
        if n > 0 then choices[#choices + 1] = { label = ('%s  (you have %d)'):format(p.label, n), value = p.id } end
    end
    local item = GMC.choose('Offer them what?', choices)
    if not item or not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return end
    local me = PlayerPedId()
    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, me, 1500)
    TaskTurnPedToFaceEntity(me, ped, 1500)
    Wait(1300)
    local r = lib.callback.await('gmc_turf:streetSell', false, item)
    if not r or r.result == 'none' then return end
    if r.result == 'refuse' then
        PlayAmbientSpeech1(ped, 'GENERIC_NO', 'SPEECH_PARAMS_FORCE_NORMAL')
        say('"Get away from me."', 'error', 'No sale')
        TaskSmartFleePed(ped, me, 40.0, 15000, false, false)
    elseif r.result == 'undercover' then
        PlayAmbientSpeech1(ped, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
        say(('"LSPD! You\'re under arrest!" It was an undercover cop. They took all %d of your %s. RUN.'):format(r.lost, r.label), 'error', 'Undercover!')
        SetPlayerWantedLevel(PlayerId(), 3, false)
        SetPlayerWantedLevelNow(PlayerId(), false)
        GiveWeaponToPed(ped, `WEAPON_PISTOL`, 60, false, true)
        TaskCombatPed(ped, me, 0, 16)
    else
        handoff(ped)
        Wait(2000)
        say(('Sold %d %s%s of %s for $%d (dirty money).%s'):format(r.qty, r.unit, r.qty == 1 and '' or 's', r.label, r.total,
            r.club and (' ' .. r.club .. ' won\'t forget it.') or ''), 'success', 'Sale')
        TaskWanderStandard(ped, 10.0, 10)
    end
    refresh()
end

-- ------------------------------------------------------------------ fights
local function hud(text)
    SetTextFont(4) SetTextScale(0.5, 0.5) SetTextColour(255, 210, 60, 255) SetTextOutline() SetTextCentre(true)
    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(text) EndTextCommandDisplayText(0.5, 0.06)
end

local function alive(list)
    local n = 0
    for _, p in ipairs(list) do if DoesEntityExist(p) and not IsPedDeadOrDying(p, true) then n = n + 1 end end
    return n
end

local function spawnFighters(count, spots, models, group, near)
    local out = {}
    for i = 1, count do
        local s = spots[(i - 1) % #spots + 1]
        local x, y = s.x + math.random(-30, 30) / 10.0, s.y + math.random(-30, 30) / 10.0
        if near then x, y = near.x + math.random(-40, 40) / 10.0, near.y + math.random(-40, 40) / 10.0 end
        local ped = makePed(models, x, y, s.z, s.w or 0.0, true)
        if ped then
            arm(ped, group)
            SetEntityAsMissionEntity(ped, true, true)
            TaskCombatHatedTargetsAroundPed(ped, 120.0, 0)
            out[#out + 1] = ped
        end
    end
    return out
end

local function endFight(won)
    local w = W
    if not w then return end
    W = nil
    SetMaxWantedLevel(5)
    SetDispatchCopsForPlayer(PlayerId(), true)
    lib.callback.await('gmc_turf:warResult', false, won, alive(w.guards or {}) + 0)
    -- the living walk off, the bodies are cleaned up after a while
    for _, list in ipairs({ w.enemies or {}, w.friends or {}, w.guards or {} }) do
        for _, p in ipairs(list) do
            if DoesEntityExist(p) and not IsPedDeadOrDying(p, true) then
                ClearPedTasks(p) TaskWanderStandard(p, 10.0, 10)
            end
            SetPedAsNoLongerNeeded(p)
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

local function takeover()
    local ok, res = lib.callback.await('gmc_turf:startWar', false)
    if not ok then say(res, 'error') return end
    clearCompound()
    noCops()
    local me = GetEntityCoords(PlayerPedId())
    W = { kind = 'takeover', started = GetGameTimer(), hold = 0 }
    W.enemies = spawnFighters(res.defenders, CP.guards, C.GuardModels, ENEMY)
    W.friends = spawnFighters(#res.allies * C.Takeover.alliesPerClub, CP.guards, C.RaiderModels, FRIEND, me)
    PlaySoundFrontend(-1, 'CHECKPOINT_PERFECT', 'HUD_MINI_GAME_SOUNDSET', true)
    say(('War on %s! Kill every defender, then hold the clubhouse door.%s'):format(res.dominant,
        #res.allies > 0 and (' Your allies came: ' .. table.concat(res.allies, ', ') .. '.') or ' No allies came - you\'re on your own.'), 'error', 'Takeover')
    CreateThread(function()
        while W and W.kind == 'takeover' do
            Wait(0)
            local ped = PlayerPedId()
            local left = alive(W.enemies)
            local secs = math.max(0, C.Takeover.timeLimit - (GetGameTimer() - W.started) // 1000)
            if IsEntityDead(ped) or #(GetEntityCoords(ped) - CP.center) > 250.0 or secs <= 0 then
                say('The takeover failed. They still hold the compound.', 'error', 'Takeover')
                endFight(false)
                break
            end
            if left > 0 then
                hud(('Defenders left: %d      %d:%02d'):format(left, secs // 60, secs % 60))
            else
                local f = CP.flag
                DrawMarker(1, f.x, f.y, f.z - 1.0, 0, 0, 0, 0, 0, 0, 4.0, 4.0, 1.2, 255, 200, 40, 120, false, false, 2, false, nil, nil, false)
                if #(GetEntityCoords(ped) - f) < 4.0 then W.hold = W.hold + GetFrameTime() end
                hud(('Hold the door: %d / %d seconds'):format(math.floor(W.hold), C.Takeover.holdSeconds))
                if W.hold >= C.Takeover.holdSeconds then
                    PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
                    endFight(true)
                    say('The compound is yours. Your club runs the city now: every drug and gun goes through you. The other clubs will come for it - hire guards and make allies.', 'success', 'Takeover')
                    break
                end
            end
        end
    end)
end

RegisterNetEvent('gmc_turf:raid', function(r)
    if W then return end
    clearCompound()
    noCops()
    W = { kind = 'raid', started = GetGameTimer() }
    W.guards = spawnFighters(r.guards, CP.guards, C.GuardModels, FRIEND)
    W.friends = spawnFighters(#r.allies * C.Takeover.alliesPerClub, CP.guards, C.RaiderModels, FRIEND, CP.flag)
    W.enemies = {}
    for i = 1, r.raiders do
        local from = CP.raidFrom[(i - 1) % #CP.raidFrom + 1]
        local list = spawnFighters(1, { vector4(from.x, from.y, from.z, 0.0) }, C.RaiderModels, ENEMY)
        if list[1] then
            TaskGoToCoordAnyMeans(list[1], CP.flag.x, CP.flag.y, CP.flag.z, 3.0, 0, false, 786603, 0.0)
            CreateThread(function() Wait(6000) if DoesEntityExist(list[1]) then TaskCombatHatedTargetsAroundPed(list[1], 120.0, 0) end end)
            W.enemies[#W.enemies + 1] = list[1]
        end
    end
    PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
    say(('RAID! %s are hitting your compound with %d riders. Hold it!'):format(table.concat(r.against, ', '), r.raiders), 'error', 'Raid')
    CreateThread(function()
        while W and W.kind == 'raid' do
            Wait(0)
            local ped = PlayerPedId()
            local left = alive(W.enemies)
            if IsEntityDead(ped) or #(GetEntityCoords(ped) - CP.center) > 250.0 then
                say('You went down / left - the raiders overran the compound.', 'error', 'Raid')
                endFight(false)
                break
            end
            hud(('Raiders left: %d      Your guards: %d'):format(left, alive(W.guards)))
            if left == 0 then
                PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
                endFight(true)
                say('You held the compound. They\'ll be back - keep your guards up.', 'success', 'Raid')
                break
            end
        end
    end)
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
                prompt, action = ('[E] %s quartermaster'):format(S.mine and 'Your' or S.dominant), quartermaster
            elseif #(p - CP.gate) < CP.gateRadius and not S.mine and not S.war then
                prompt = S.club and ('[E] Declare war on %s'):format(S.dominant) or ('%s compound - you need a club to take it'):format(S.dominant)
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
            if buyer then
                sleep = 0
                BeginTextCommandDisplayHelp('STRING')
                AddTextComponentSubstringPlayerName('~INPUT_DETONATE~ Offer product')
                EndTextCommandDisplayHelp(0, false, false, -1)
                if IsControlJustReleased(0, 47) then offer(buyer) end
            else
                sleep = math.min(sleep, 250)
            end
        end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ phone "Clubs" app
exports('PhoneRows', function()
    refresh()
    if not S then return { { label = 'No signal', info = 'Try again in a moment.' } } end
    local rows = {}
    rows[#rows + 1] = { label = 'Runs the city: ' .. S.dominant, id = 'route',
        info = S.mine and 'That\'s YOUR club. Hold the compound.' or 'All drugs and untraceable guns come from them. Select for a route to their compound.' }
    if S.mine then
        local h = S.raidIn and math.floor(S.raidIn / 60) or nil
        rows[#rows + 1] = { label = ('Guards on the compound: %d / %d'):format(S.guards, S.maxGuards),
            info = h and ('Next raid expected in about %d hours (%d clubs against you)'):format(h, #S.against) or 'Quiet for now.' }
        rows[#rows + 1] = { label = 'The cut', info = ('$%d waiting at the quartermaster'):format(S.pot) }
    elseif #S.allies > 0 then
        rows[#rows + 1] = { label = 'Your allies', info = table.concat(S.allies, ', ') }
    end
    rows[#rows + 1] = { label = 'Your stash', info = stashText() }
    rows[#rows + 1] = { label = 'Your club', info = S.club or 'None - start one at the Patch Maker, or get patched in' }
    for _, c in ipairs(C.Clubs) do
        if not (S.clubKey == 'gentlemen' and c.id == 'gentlemen') then
            local st = S.standing[c.id] or { standing = 0, allied = false }
            rows[#rows + 1] = { label = c.name, id = 'club:' .. c.id, dim = not st.allied and st.standing < 0,
                info = st.allied and ('ALLY - parties %s'):format(GmcTime.Days[c.night])
                    or ('Standing %d / %d - parties %s'):format(st.standing, C.Alliance.need, GmcTime.Days[c.night]) }
        end
    end
    return rows
end)

exports('PhoneSelect', function(id)
    if id == 'route' then
        SetNewWaypoint(CP.center.x, CP.center.y)
        say('Route set to the compound.', 'success')
        return
    end
    local clubId = id:match('^club:(.+)$')
    local c
    for _, x in ipairs(C.Clubs) do if x.id == clubId then c = x end end
    if not c then return end
    local what = GMC.choose(c.name, {
        { label = 'Sell them product', value = 'sell', description = 'In person, at their party. They pay club prices.' },
        { label = 'Propose an alliance', value = 'ally', description = ('Needs standing %d. Ask in person at their party.'):format(C.Alliance.need) },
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

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    clearCompound()
    if W then
        SetMaxWantedLevel(5)
        SetDispatchCopsForPlayer(PlayerId(), true)
        for _, list in ipairs({ W.enemies or {}, W.friends or {}, W.guards or {} }) do
            for _, p in ipairs(list) do if DoesEntityExist(p) then DeleteEntity(p) end end
        end
    end
end)

-- phone Maps app: clubhouses and the compound
exports('MapPlaces', function()
    local out = { { label = ('The Compound (%s)'):format(S and S.dominant or 'dominant club'), coords = CP.center, info = 'Drugs and untraceable guns' } }
    for _, c in ipairs(C.Clubs) do
        out[#out + 1] = { label = c.name .. ' clubhouse', coords = c.coords, info = ('Parties %s nights'):format(GmcTime.Days[c.night]) }
    end
    return out
end)
