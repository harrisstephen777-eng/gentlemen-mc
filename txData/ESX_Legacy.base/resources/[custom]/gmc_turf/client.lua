local C = Config
local CP = C.Compound
local T = C.Takeover
local S = nil              -- state from the server
local compound = { peds = {}, qm = nil, key = nil }
local W = nil              -- the fight in progress
local offered = {}         -- peds you already offered product to
local asked = {}           -- ped -> true: they walked up and asked you first (no need to feel them out)
local regularOf = {}       -- ped -> regular row (they came to you)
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

-- (2026-12-06, user: "somebody asked me if I was holding but I'm in the penitentiary")
-- locked up: your stash is outside, nobody comes to buy, no regulars
local function lockedUp()
    if GetResourceState('gmc_law') ~= 'started' then return false end
    local ok, yes = pcall(function() return exports.gmc_law:InJail() end)
    return ok and yes
end
local function hasStock()
    if not S or lockedUp() then return false end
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
    if lockedUp() then return nil end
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
                -- the people living in the Skid Row camp buy (2026-12-06)
                local skid = GetResourceState('gmc_skidrow') == 'started' and exports.gmc_skidrow:IsCampPed(ped)
                if t ~= 6 and t ~= 27 and t ~= 29 and (not scripted or party or uc or skid or regularOf[ped]) and ped ~= compound.qm then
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

-- (2026-12-06, user: "I need to ask him if he wants some drugs first") you feel them out
-- before you show anything. Some aren't interested and walk off; the ones who are ask
-- what you've got. Returns true if they want to see what you're holding.
local OPENERS = {
    { label = '"You looking for anything?"', value = 'straight', description = 'Straight to it.' },
    { label = '"You party?"', value = 'party', description = 'Easy, friendly.' },
    { label = '"You look like you could use something to take the edge off."', value = 'edge', description = 'Read them first.' },
    { label = 'Never mind', value = nil },
}
local YES = {
    straight = { [["...Depends. What you got?"]], [["Maybe. Whatcha holding?"]], [["Keep your voice down. Yeah. What is it?"]] },
    party = { [["Ha. Sometimes. You got something?"]], [["Who don't? What you got on you?"]] },
    edge = { [["Man, you have no idea. What you got?"]], [["That obvious, huh? Yeah. Show me."]] },
}
local NO = {
    straight = { [["Nah, man. I'm good."]], [["What? No. Get away from me."]], [["I don't do that stuff."]] },
    party = { [["Not like that I don't."]], [["I'm good, thanks."]] },
    edge = { [["I'm fine. Mind your business."]], [["Do I know you?"]] },
}
local function feelOut(ped, name)
    local me = PlayerPedId()
    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, me, -1)
    TaskTurnPedToFaceEntity(me, ped, 1500)
    local how = GMC.choose(('Talk to %s'):format(name), OPENERS, ('%s looks you over.'):format(name))
    if not how or not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return false end
    -- street people and hood types are more likely to be buying; the way you ask matters a little
    local t = GetPedType(ped)
    local chance = 0.45
    if t == 26 or t == 7 then chance = 0.55 end                 -- young street guys / hood types
    if GetPedRelationshipGroupHash(ped) == `AMBIENT_GANG_BALLAS` or GetPedRelationshipGroupHash(ped) == `AMBIENT_GANG_FAMILY`
        or GetPedRelationshipGroupHash(ped) == `AMBIENT_GANG_MEXICAN` or GetPedRelationshipGroupHash(ped) == `AMBIENT_GANG_LOST` then chance = 0.75 end
    -- Skid Row: almost everybody there is buying
    if GetResourceState('gmc_skidrow') == 'started' and exports.gmc_skidrow:IsCampPed(ped) then chance = 0.85 end
    if how == 'edge' then chance = chance + 0.08 elseif how == 'straight' then chance = chance - 0.05 end
    if math.random() < chance then
        local l = YES[how]
        PlayAmbientSpeech1(ped, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE_NORMAL')
        say(('%s: %s'):format(name, l[math.random(#l)]), 'inform', name)
        Wait(900)
        return true
    end
    -- (2026-12-06, user) a "no" is not the end: back off and they just carry on. Only if
    -- you keep forcing it do they walk off - and some get mad and swing on you.
    local l = NO[how]
    PlayAmbientSpeech1(ped, 'GENERIC_NO', 'SPEECH_PARAMS_FORCE_NORMAL')
    local said = l[math.random(#l)]
    local gang = chance >= 0.75 and chance < 0.85
    local temper = gang and 0.7 or (t == 26 or t == 7) and 0.45 or 0.3  -- how likely forcing it starts a fight
    local PUSH = {
        { [["Come on, man. First one's on me."]], [["Just try it. You'll thank me."]], [["Everybody says that. Come on."]] },
        { [["I'm not leaving till you buy something."]], [["What, you too good for my stuff?"]], [["Don't be like that. Just take it."]] },
    }
    local REPLY = { [["I SAID no. Back up."]], [["Are you deaf? No."]], [["Man, I said I'm good. Drop it."]] }
    for push = 1, 2 do
        local pick = GMC.choose(name, {
            { label = PUSH[push][math.random(#PUSH[push])], value = 'push', description = push == 1 and 'Push it.' or 'Force it. They might not take this well.' },
            { label = [["Aight, my bad. Have a good one."]], value = 'back' },
        }, ('%s: %s'):format(name, said))
        if not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return false end
        if pick ~= 'push' then
            -- no harm done: they go back to what they were doing
            say(('%s: %s'):format(name, ({ [["No problem."]], [["Yeah. You too."]], [["Mm-hm."]] })[math.random(3)]), 'inform', name)
            ClearPedTasks(ped)
            return false
        end
        -- sometimes pushing works
        if math.random() < (push == 1 and 0.2 or 0.1) then
            PlayAmbientSpeech1(ped, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE_NORMAL')
            say(('%s: %s'):format(name, [["...Fine. What you got? Just this once."]]), 'inform', name)
            Wait(900)
            return true
        end
        if push == 1 then
            PlayAmbientSpeech1(ped, 'GENERIC_FRIGHTENED_MED', 'SPEECH_PARAMS_FORCE_NORMAL')
            said = REPLY[math.random(#REPLY)]
        end
    end
    -- forced it twice: they're done with you
    if math.random() < temper then
        PlayAmbientSpeech1(ped, 'GENERIC_INSULT_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED')
        say(('%s: %s'):format(name, [["You don't listen, huh? I'll MAKE you listen!"]]), 'error', name)
        SetPedFleeAttributes(ped, 0, false)
        SetPedCombatAttributes(ped, 46, true)
        TaskCombatPed(ped, me, 0, 16)
    else
        PlayAmbientSpeech1(ped, 'GENERIC_INSULT_MED', 'SPEECH_PARAMS_FORCE_SHOUTED')
        say(('%s: %s'):format(name, [["Get the hell away from me, creep."]]), 'error', name)
        TaskWanderStandard(ped, 10.0, 10)
        SetPedMoveRateOverride(ped, 1.25)
    end
    return false
end

-- (2026-12-06, user: "it just jumps to the option to sell them something without having a
-- conversation of what they're looking for or if they are an undercover cop"). Before you
-- show anything you talk: ask what they want, how much, whether they're a cop. Cops lie
-- about it, but some give themselves away; a few honest buyers are just nervous.
-- Returns the product they asked for, or false (you walked away).
local COP_TELLS = {
    [["Me? Nah. Why - are YOU a cop?"]] , [["No. Look, I'm not a cop, okay? Can we do this?"]],
    [["Ha. No. So... how much for an eight-ball? And where'd you get it?"]],
    [["Cops can't lie about being cops, right? So no."]], [["No, no. Just - stand over here, by the car."]],
}
local COP_CLEAN = { [["Do I look like a cop? Look at my shoes, man."]], [["Hell no. Cops wish they had my problems."]], [["Nah. You want to see my track marks?"]] }
local NERVOUS = { [["W-what? No! Why would you ask that?"]], [["...No. You're freaking me out, man."]] }
local WANTS = {
    weed = { [["Just some weed. Something to mellow out."]], [["Green. Whatever you got."]] },
    meth = { [["Crystal. I gotta stay up, got a long shift."]], [["Ice, if you got it."]] },
    coke = { [["A little blow. Party tonight."]], [["Snow. Good stuff, not stepped on."]] },
}
local function talkFirst(ped, name, copId)
    local me = PlayerPedId()
    -- what they're after (often something you carry, not always)
    local have, all = {}, {}
    for _, p in ipairs(C.Product) do
        if WANTS[p.id] then all[#all + 1] = p.id if (S.stock[p.id] or 0) > 0 then have[#have + 1] = p.id end end
    end
    local want = (#have > 0 and math.random() < 0.75) and have[math.random(#have)] or all[math.random(#all)]
    local asked = {}
    while true do
        if not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return false end
        TaskTurnPedToFaceEntity(ped, me, -1)
        local opts = {}
        if not asked.what then opts[#opts + 1] = { label = '"What you looking for?"', value = 'what' } end
        if asked.what and not asked.much then opts[#opts + 1] = { label = '"How much you need?"', value = 'much' } end
        if not asked.cop then opts[#opts + 1] = { label = '"You a cop?"', value = 'cop', description = 'They might lie. Watch how they answer.' } end
        if not asked.cash then opts[#opts + 1] = { label = '"Let me see the money first."', value = 'cash' } end
        opts[#opts + 1] = { label = 'Show them what you got', value = 'show' }
        opts[#opts + 1] = { label = '"Nah. Not today." (walk away)', value = 'leave' }
        -- (2026-12-06, user: "their responses should appear in the same place and the same way the
        -- city news appear") every answer also goes to the message box, top right
        if asked.last and asked.last ~= asked.shown then asked.shown = asked.last GMC.notify(name, asked.last, 'inform', 9000) end
        local v = GMC.choose(('Talking to %s'):format(name), opts, asked.last)
        if v == nil or v == 'leave' then
            say(('%s: %s'):format(name, ({ [["Whatever, man."]], [["Your loss."]], [["Fine. I'll find somebody else."]] })[math.random(3)]), 'inform', name)
            ClearPedTasks(ped) TaskWanderStandard(ped, 10.0, 10)
            return false
        elseif v == 'show' then
            return want
        elseif v == 'what' then
            asked.what = true
            local l = WANTS[want]
            asked.last = ('%s: %s'):format(name, l[math.random(#l)])
            PlayAmbientSpeech1(ped, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE_NORMAL')
        elseif v == 'much' then
            asked.much = true
            asked.last = ('%s: %s'):format(name, ({ [["Just one. If it's good I'll be back."]], [["One, maybe two. Depends on the price."]], [["Whatever I can get for what I got on me."]] })[math.random(3)])
        elseif v == 'cop' then
            asked.cop = true
            local line
            if copId then
                line = math.random() < 0.55 and COP_TELLS[math.random(#COP_TELLS)] or COP_CLEAN[math.random(#COP_CLEAN)]
            else
                line = math.random() < 0.15 and NERVOUS[math.random(#NERVOUS)] or COP_CLEAN[math.random(#COP_CLEAN)]
            end
            asked.last = ('%s: %s'):format(name, line)
            PlayAmbientSpeech1(ped, 'GENERIC_CURSE_MED', 'SPEECH_PARAMS_FORCE_NORMAL')
        elseif v == 'cash' then
            asked.cash = true
            if copId and math.random() < 0.4 then
                asked.last = ('%s: %s'):format(name, [["It's... in the car. Come with me, it's right over here."]])
            else
                asked.last = ('%s flashes a fold of bills. "It\'s here. Relax."'):format(name)
            end
        end
    end
end

-- (2026-12-06, user: "before I can finish the dialogue Kenny Jenkins walked away") a buyer
-- you're talking to stays put until the whole conversation is over
Dealing = {}
local function offerInner(ped)
    local name, copId = whoIs(ped)
    local reg = regularOf[ped]
    if reg then name, copId = reg.name, nil end
    if not reg and not asked[ped] and not feelOut(ped, name) then return end
    local want = talkFirst(ped, name, copId)
    if not want then return end
    local choices = {}
    for _, p in ipairs(C.Product) do
        local n = S.stock[p.id] or 0
        if n > 0 then
            local row = { label = ('%s  (you have %d)%s'):format(p.label, n, p.id == want and '  - what they want' or ''), value = p.id }
            if p.id == want then table.insert(choices, 1, row) else choices[#choices + 1] = row end
        end
    end
    if #choices == 0 then say("You're out. Nothing to show.", 'error') return end
    local item = GMC.choose(('Show %s what you got'):format(name), choices, ('%s is waiting.'):format(name))
    if not item or not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return end
    if item ~= want and WANTS[want] and math.random() < 0.4 then
        say(('%s: "That\'s not what I asked for. Forget it."'):format(name), 'error', name)
        TaskWanderStandard(ped, 10.0, 10)
        return
    end
    local me = PlayerPedId()
    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, me, -1)
    TaskTurnPedToFaceEntity(me, ped, 1500)
    Wait(1300)
    local here = GetEntityCoords(PlayerPedId())
    local buyer = { name = name, model = GetEntityModel(ped), regular = reg and reg.id or nil }
    local r = lib.callback.await('gmc_turf:streetSell', false, item, copId, GetNameOfZone(here.x, here.y, here.z), buyer)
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
        if r.regular then Wait(1500) say(r.regular, 'success', 'New regular') end
        TaskWanderStandard(ped, 10.0, 10)
    end
    refresh()
end

local function offer(ped)
    offered[ped] = true
    Dealing[ped] = true
    -- (2026-12-06, user: "Bobby Fox just walked away before we finish the dialogue") a street
    -- ped with nothing to do goes back to wandering, so while you talk he's held: kept by
    -- the script and turned back to you whenever he drifts
    local wasMission = IsEntityAMissionEntity(ped)
    if not wasMission then SetEntityAsMissionEntity(ped, true, true) end
    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, PlayerPedId(), -1)
    CreateThread(function()
        while Dealing[ped] do
            Wait(1000)
            if Dealing[ped] and GMC.isMenuOpen() and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true)
                and (GetEntitySpeed(ped) > 0.3 or GetScriptTaskStatus(ped, GetHashKey('SCRIPT_TASK_TURN_PED_TO_FACE_ENTITY')) == 7) then -- walking off / not facing you
                ClearPedTasks(ped)
                TaskTurnPedToFaceEntity(ped, PlayerPedId(), -1)
            end
        end
    end)
    print(('[gmc_turf] talking to %s'):format((whoIs(ped))))
    local ok, err = pcall(offerInner, ped)
    if not ok then print('[gmc_turf] offer error: ' .. tostring(err)) end
    Dealing[ped] = nil
    print(('[gmc_turf] done talking to %s'):format((whoIs(ped))))
    if not wasMission and DoesEntityExist(ped) then SetPedAsNoLongerNeeded(ped) end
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
                -- (2026-12-06, user: "the left direction button is for my phone and to talk to people and
                -- that gets confusing") talking to people is A (Interact); D-pad Left is only the phone
                AddTextComponentSubstringPlayerName(('Press ~b~X~s~ / ~b~E~s~ to talk to %s'):format((whoIs(buyer))))
                EndTextCommandDisplayHelp(0, false, false, -1)
                if IsControlJustReleased(0, 51) then offer(buyer) end
            else
                sleep = math.min(sleep, 250)
            end
        end
        Wait(sleep)
    end
end)

-- D-pad Left is "offer product" next to a buyer; the phone stays in your pocket then
OfferShownAt = 0
exports('OfferingProduct', function() return false end) -- (2026-12-06) D-pad Left is only the phone now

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
                    if t ~= 6 and t ~= 27 and t ~= 29 and d > 12.0 and d < 45.0 and not GMC.crossesRoad(GetEntityCoords(ped), p) then pick = ped break end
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
                    asked[pick] = true
                    GMC.notify('Street', ASKS[math.random(#ASKS)] .. '  (press X to talk)', 'inform', 10000)
                    local waitUntil = GetGameTimer() + 45000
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
    pills = { verb = 'Pop a couple of pills', anim = nil, ms = 2000, fx = 'DrugsMichaelAliensFightIn',
             text = 'Warm and numb. The pain drains out of you.' },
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
    if item == 'pills' then
        -- painkillers: you heal up slowly for a while
        CreateThread(function()
            for _ = 1, 20 do
                local p = PlayerPedId()
                if IsEntityDead(p) then break end
                SetEntityHealth(p, math.min(GetEntityMaxHealth(p), GetEntityHealth(p) + 4))
                Wait(3000)
            end
        end)
    end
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
                description = u and (u.verb .. '. Or sell it: walk around with it and buyers find you (press X), fill a gang\'s order, or sell at a club party.')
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
        say('Walk around on foot with it in your stash: people come up asking "You holding?" - press X to talk to them. Gangs post orders on your phone (Clubs > Street gangs). At a club party, the club pays the best price.', 'inform')
        return
    end
    if what ~= 'use' then return end
    if IsPedInAnyVehicle(PlayerPedId(), false) and USE[item] then say('Not while you\'re driving.', 'error') return end
    local ok, kind = lib.callback.await('gmc_turf:useStash', false, item)
    if not ok then say(kind or 'Not now.', 'error') return end
    if kind == 'gun' then say('You pull it out of the stash and check the clip. It\'s in your inventory.', 'success') return end
    takeIt(item)
end


-- ===========================================================================
-- REGULAR CUSTOMERS (2026-12-06): they call, then come find you. Holding: they buy
-- (more than strangers, at a better price). Dry: they're disappointed, and after a
-- few times they find somebody else. (Server: gmc_turf:regular / regularMissed.)
-- ===========================================================================
local USUAL = { '"You around? I need my usual."', '"Yo, it\'s me. You holding? I\'m close."', '"Need to see you. Same as last time."',
    '"You up? I got cash, come on."', '"Where you at? I\'m coming to you."' }
local DRY = { '"You dry AGAIN? Man..."', '"Nothing? For real? Aight. I\'ll figure it out."', '"You keep doing me like this I\'m going somewhere else."' }
local regularBusy = false

local function regularSpot(from)
    for _ = 1, 16 do
        local ang = math.rad(math.random(0, 359))
        local d = math.random(22, 38) + 0.0
        local found, spot = GetSafeCoordForPed(from.x + math.cos(ang) * d, from.y + math.sin(ang) * d, from.z, true, 16)
        if found and not GMC.crossesRoad(spot, from) then return spot end
    end
    return nil
end

RegisterNetEvent('gmc_turf:regular', function(r)
    local me = PlayerPedId()
    if regularBusy or W or lockedUp() or GMC.isMenuOpen() or IsEntityDead(me) or IsPedInAnyVehicle(me, false) or GetInteriorFromEntity(me) ~= 0
        or GetPlayerWantedLevel(PlayerId()) > 0 then
        TriggerServerEvent('gmc_turf:regularLater')
        return
    end
    regularBusy = true
    PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
    GMC.notify(r.name .. ' (text)', USUAL[math.random(#USUAL)], 'inform', 8000)
    if not hasStock() then
        Wait(9000)
        PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
        GMC.notify(r.name .. ' (text)', DRY[math.random(#DRY)], 'error', 8000)
        local msg = lib.callback.await('gmc_turf:regularMissed', false, r.id, 'dry')
        if msg then Wait(1500) say(msg, 'warning', 'Regulars') end
        regularBusy = false
        return
    end
    local spot = regularSpot(GetEntityCoords(me))
    if not spot or not GMC.loadModel(r.model) then TriggerServerEvent('gmc_turf:regularLater') regularBusy = false return end
    local ped = CreatePed(4, r.model, spot.x, spot.y, spot.z, 0.0, true, true)
    SetModelAsNoLongerNeeded(r.model)
    SetBlockingOfNonTemporaryEvents(ped, true)
    regularOf[ped] = r
    local blip = AddBlipForEntity(ped)
    SetBlipSprite(blip, 480) SetBlipColour(blip, 2) SetBlipScale(blip, 0.7)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName(r.name) EndTextCommandSetBlipName(blip)
    TaskGoToEntity(ped, PlayerPedId(), 60000, 1.3, 1.6, 0, 0)
    local untilT = GetGameTimer() + 60000
    while GetGameTimer() < untilT and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true)
        and #(GetEntityCoords(ped) - GetEntityCoords(PlayerPedId())) > 1.9 do Wait(300) end
    local met = DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) and #(GetEntityCoords(ped) - GetEntityCoords(PlayerPedId())) <= 2.4
    if met then
        ClearPedTasks(ped)
        TaskTurnPedToFaceEntity(ped, PlayerPedId(), -1)
        local usual = nil
        for _, p in ipairs(C.Product) do if p.id == r.usual then usual = p.label end end
        GMC.notify(r.name, (usual and ('"Same as usual - %s. What you got?"'):format(usual) or '"What you got for me?"') .. '  (press X to sell)', 'inform', 9000)
        local waitUntil = GetGameTimer() + 30000
        while GetGameTimer() < waitUntil and DoesEntityExist(ped) and not offered[ped] do Wait(400) end
        if not offered[ped] then
            local msg = lib.callback.await('gmc_turf:regularMissed', false, r.id, 'ignored')
            GMC.notify(r.name, '"So you just gonna leave me standing here? Aight."', 'error', 6000)
            if msg then say(msg, 'warning', 'Regulars') end
        end
        -- wait out the sale if one is happening
        local t2 = GetGameTimer() + 300000
        while Dealing[ped] and GetGameTimer() < t2 do Wait(500) end
    end
    RemoveBlip(blip)
    if DoesEntityExist(ped) then
        SetBlockingOfNonTemporaryEvents(ped, false)
        TaskWanderStandard(ped, 10.0, 10)
        SetPedAsNoLongerNeeded(ped)
    end
    regularOf[ped] = nil
    regularBusy = false
end)

-- /regulars: who buys from you
RegisterCommand('regulars', function()
    local list = lib.callback.await('gmc_turf:regulars', false) or {}
    if #list == 0 then say('No regulars yet. Keep selling on the street - some buyers come back.', 'inform', 'Regulars') return end
    local rows = {}
    for _, r in ipairs(list) do
        rows[#rows + 1] = { label = ('%s  -  loyalty %d/10'):format(r.name, r.loyalty), description = ('%d buys%s'):format(r.buys, r.usual and (', usually ' .. r.usual) or '') }
    end
    GMC.choose(('Your regulars (%d)'):format(#list), rows, 'Keep product on you. Every time one calls and you are dry, they lose patience.')
end, false)

-- ===========================================================================
-- CONTROLLER: GUN AND STASH WHEEL (2026-12-06, user: "Left trigger should be to pull the gun
-- and left button should be the inventory wheel or the stash wheel", "the right button to
-- shoot and reload").
--  * LT with no gun out: pulls your gun (the last one you had, or the first in your pockets).
--    Hold LT to aim like always. A quick tap of LT with the gun out puts it away.
--  * LB (hold): the wheel - every gun you carry and everything in your stash (drugs, pills,
--    guns). Push the left stick at what you want, let go of LB to take it.
--  * RT: shoot (GTA's own). RB: reload.
-- Keyboard: right mouse = LT, X = the wheel, R = reload (ox_inventory).
-- ===========================================================================
local lastGun = nil
local function armedNow()
    local w = GetSelectedPedWeapon(PlayerPedId())
    return w ~= `WEAPON_UNARMED` and w ~= 0
end
local function myGuns()
    local out = {}
    local ok, inv = pcall(function() return exports.ox_inventory:GetPlayerItems() end)
    for _, it in pairs(ok and inv or {}) do
        if type(it) == 'table' and it.name and it.name:sub(1, 7) == 'WEAPON_' then out[#out + 1] = { name = it.name, label = it.label or it.name, slot = it.slot } end
    end
    table.sort(out, function(a, b) return a.slot < b.slot end)
    return out
end
local function holster()
    local ok, cur = pcall(function() return exports.ox_inventory:getCurrentWeapon() end)
    if ok and cur then lastGun = cur.name end
    TriggerEvent('ox_inventory:disarm')
end
local function drawGun(name)
    local guns = myGuns()
    if #guns == 0 then return false end
    local pick = guns[1]
    for _, g in ipairs(guns) do if g.name == (name or lastGun) then pick = g break end end
    lastGun = pick.name
    exports.ox_inventory:useSlot(pick.slot)
    return true
end
local function useStashItem(item)
    local ok, kind = lib.callback.await('gmc_turf:useStash', false, item)
    if not ok then say(kind or 'Not now.', 'error') return end
    if kind == 'gun' then say('You pull it out of the stash and check the clip. It\'s in your pockets.', 'success') return end
    takeIt(item)
    refresh()
end

local function openWheel(isHeld)
    refresh()
    local items = {}
    for _, g in ipairs(myGuns()) do items[#items + 1] = { label = g.label, kind = 'gun', name = g.name } end
    for _, p in ipairs(C.Product) do
        local n = S and S.stock and S.stock[p.id] or 0
        if n > 0 then items[#items + 1] = { label = ('%s (%d)'):format(p.label, n), kind = USE[p.id] and 'drug' or 'stashgun', item = p.id } end
    end
    if armedNow() then items[#items + 1] = { label = 'Put it away', kind = 'away' } end
    if #items == 0 then GMC.notify('Stash', 'Nothing on you and nothing in the stash.', 'inform') return end
    local sel, n = nil, #items
    while isHeld() do
        DisableControlAction(0, 30, true) DisableControlAction(0, 31, true) -- don't walk
        DisableControlAction(0, 24, true) DisableControlAction(0, 25, true) DisableControlAction(0, 37, true)
        DisableControlAction(0, 1, true) DisableControlAction(0, 2, true)
        local sx, sy = GetDisabledControlNormal(0, 30), GetDisabledControlNormal(0, 31)
        if math.abs(sx) + math.abs(sy) > 0.5 then
            local a = (math.deg(math.atan(sx, -sy)) + 360) % 360
            sel = math.floor((a + 180 / n) / (360 / n)) % n + 1
        end
        local cx, cy = 0.5, 0.5
        DrawRect(cx, cy, 0.42, 0.62, 0, 0, 0, 110)
        for i, it in ipairs(items) do
            local ang = math.rad((i - 1) * 360 / n)
            local x, y = cx + math.sin(ang) * 0.15, cy - math.cos(ang) * 0.24
            local on = i == sel
            DrawRect(x, y, 0.105, 0.045, on and 230 or 25, on and 170 or 25, on and 40 or 25, on and 230 or 200)
            SetTextFont(4) SetTextScale(0.0, 0.34) SetTextCentre(true) SetTextOutline() SetTextColour(255, 255, 255, 255)
            BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(it.label) EndTextCommandDisplayText(x, y - 0.013)
        end
        SetTextFont(4) SetTextScale(0.0, 0.36) SetTextCentre(true) SetTextOutline()
        BeginTextCommandDisplayText('STRING')
        AddTextComponentSubstringPlayerName(sel and items[sel].label or 'Push the stick, let go of LB')
        EndTextCommandDisplayText(cx, cy - 0.015)
        Wait(0)
    end
    local it = sel and items[sel]
    if not it then return end
    if it.kind == 'gun' then drawGun(it.name)
    elseif it.kind == 'away' then holster()
    else
        if IsPedInAnyVehicle(PlayerPedId(), false) and it.kind == 'drug' then say('Not while you\'re driving.', 'error') return end
        useStashItem(it.item)
    end
end

local lbDown = false
RegisterCommand('+gmc_wheel', function()
    if GMC.isMenuOpen() or IsPauseMenuActive() or IsEntityDead(PlayerPedId()) or lbDown then return end
    lbDown = true
    CreateThread(function() openWheel(function() return lbDown end) end)
end, false)
RegisterCommand('-gmc_wheel', function() lbDown = false end, false)
RegisterKeyMapping('+gmc_wheel', 'Stash wheel (hold)', 'keyboard', 'X')
-- (2026-12-06, user: "the left button should open up the stash wheel") LB is read straight
-- from the game: it is GTA's own weapon-wheel button (control 37), which stays switched off
-- for GTA so it only ever opens the stash wheel
RegisterCommand('+gmc_wheel_pad', function() end, false)
RegisterCommand('-gmc_wheel_pad', function() end, false)
CreateThread(function()
    while true do
        Wait(0)
        DisableControlAction(0, 37, true)
        -- (2026-12-06, user: "one button is doing two different things") on foot only: in a
        -- vehicle LB is GTA's radio wheel and stays that
        if not lbDown and IsDisabledControlJustPressed(0, 37) and not GMC.isMenuOpen() and not IsPauseMenuActive()
            and not IsEntityDead(PlayerPedId()) and not IsPedInAnyVehicle(PlayerPedId(), false) then
            lbDown = true
            print('[gmc_turf] stash wheel opened (LB)')
            CreateThread(function()
                openWheel(function() return IsDisabledControlPressed(0, 37) end)
                lbDown = false
            end)
        end
    end
end)

RegisterCommand('+gmc_reload', function()
    if not armedNow() or GMC.isMenuOpen() then return end
    ExecuteCommand('+reloadweapon')
    SetTimeout(100, function() ExecuteCommand('-reloadweapon') end)
end, false)
RegisterCommand('-gmc_reload', function() end, false)
RegisterCommand('+gmc_reload_pad', function() end, false) -- (2026-12-06) RB is read from the game below
RegisterCommand('-gmc_reload_pad', function() end, false)
RegisterKeyMapping('+gmc_reload_pad', 'Reload - controller', 'PAD_DIGITALBUTTONANY', 'R1_INDEX')

-- LT: pull the gun / quick tap puts it away. GTA's weapon wheel (LB) and cover (RB, with a
-- gun out) are kept out of the way.
CreateThread(function()
    local ltAt, wasArmed = 0, false
    while true do
        DisableControlAction(0, 37, true)
        local me = PlayerPedId()
        local armed = armedNow()
        if armed then
            DisableControlAction(0, 44, true)
            -- RB with a gun out, on foot: reload (read straight from the game - it's GTA's cover button)
            if not IsPedInAnyVehicle(me, false) and not IsUsingKeyboard(0) and IsDisabledControlJustPressed(0, 44) then ExecuteCommand('+gmc_reload') end
        end
        if not IsPedInAnyVehicle(me, false) and not IsEntityDead(me) and not GMC.isMenuOpen() and not lbDown then
            -- LT only pulls the gun (and then aims, as in GTA). The quick-tap holster is gone: it
            -- put the gun away on quick aims. Put it away from the stash wheel (LB).
            if IsControlJustPressed(0, 25) and not armed then drawGun() end
        end
        -- (2026-12-06, user: "if the right trigger is the gas, how can I shoot on my motorcycle?")
        -- GTA's drive-by: hold LB to aim, RB to shoot. Holding LB with no gun out pulls yours
        if IsPedInAnyVehicle(me, false) and not IsEntityDead(me) and not GMC.isMenuOpen() and not armed
            and IsControlJustPressed(0, 68) then
            if drawGun() then print('[gmc_turf] drive-by: pulled a gun (LB)') end
        end
        Wait(0)
    end
end)
