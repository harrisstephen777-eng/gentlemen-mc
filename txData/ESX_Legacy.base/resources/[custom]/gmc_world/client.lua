-- Talk to anyone on the street: walk up to a person, stop, press G.
local KEY = Config.ActionKey
local talking = nil
local scared = {} -- peds that won't talk to you any more
local function pick(t) return t[math.random(#t)] end -- (2026-12-06) up here: greeting() used it before it existed, so talking crashed

-- (2026-12-05) What people say comes from what's actually going on around you: where
-- you are, the hour, the weather, the state you're in, your patch, the club that runs
-- the city and the latest street news (gmc_gangs). The few generic lines are fallbacks.
local FALLBACK = {
    '"Gas prices are killing me."', '"They\'re hiring at the Job Center by City Hall, if you need work."',
    '"Cops pulled me over for nothing yesterday."', '"I used to ride. Laid it down on the freeway. Never again."',
}
local ctx = nil -- latest server context: { news = {...}, dominant = name, myClub = name }
local function refreshCtx() ctx = lib.callback.await('gmc_world:context', false) or {} end

local function zoneLabel()
    local p = GetEntityCoords(PlayerPedId())
    local z = GetNameOfZone(p.x, p.y, p.z)
    local l = GetLabelText(z)
    return (l and l ~= 'NULL') and l or nil
end

-- the greeting: how they react to YOU, right now
local function greeting()
    local me = PlayerPedId()
    local hour = GetClockHours()
    local night = hour >= 21 or hour < 5
    if GetPlayerWantedLevel(PlayerId()) > 0 then
        return pick({ '"Whoa - cops are looking for you, man. Don\'t bring that over here."', '"I didn\'t see nothing. I don\'t know you."' })
    end
    if GetEntityHealth(me) < 140 then
        return pick({ '"Jesus, you\'re bleeding. Pillbox is up on Elgin, get yourself looked at."', '"You look like hell. Somebody work you over?"' })
    end
    if IsPedArmed(me, 4) and GetSelectedPedWeapon(me) ~= `WEAPON_UNARMED` then
        return pick({ '"Hey, hey - put that away, I don\'t want trouble."', '"Why you walking around with that out, man?"' })
    end
    if ctx and ctx.myClub then
        return pick({ ('"You ride with the %s? Respect. I don\'t want no problems."'):format(ctx.myClub),
                      ('"%s, huh? I\'ve heard about you guys."'):format(ctx.myClub) })
    end
    if GetRainLevel() > 0.2 then return pick({ '"Hell of a day to be out walking, huh?"', '"You\'re getting soaked, man."' }) end
    if night then
        return pick({ '"Kinda late to be walking up on people, man."', '"Whatever you\'re looking for, I ain\'t got it."', '"You lost? This ain\'t a nice block after dark."' })
    end
    if hour < 11 then return pick({ '"Morning. Can I help you?"', '"Make it quick, I\'m late for work."' }) end
    return pick({ '"Can I help you with something?"', '"Yeah?"', '"If you\'re selling something, I\'m not buying."' })
end

-- small talk: the neighborhood and the news
local function smallTalk()
    local lines = {}
    local zone = zoneLabel()
    for _, n in ipairs((ctx and ctx.news) or {}) do
        lines[#lines + 1] = ('"You hear? %s"'):format(n)
        lines[#lines + 1] = ('"Everybody\'s talking about it - %s"'):format(n:sub(1, 1):lower() .. n:sub(2))
    end
    if ctx and ctx.dominant then
        lines[#lines + 1] = ('"The %s run this city now. Everybody knows it."'):format(ctx.dominant)
        lines[#lines + 1] = ('"Don\'t get crossways with the %s. People who do end up in the river."'):format(ctx.dominant)
    end
    if ctx and ctx.partyTonight then lines[#lines + 1] = ('"The %s are throwing a party tonight. You\'ll hear the bikes from here."'):format(ctx.partyTonight) end
    if ctx and ctx.leaderless then lines[#lines + 1] = ('"Somebody took out the %s\'s boss. They\'re falling apart."'):format(ctx.leaderless) end
    if zone then
        local hour = GetClockHours()
        if hour >= 21 or hour < 5 then lines[#lines + 1] = ('"%s ain\'t the place to be this late. Watch yourself."'):format(zone)
        else lines[#lines + 1] = ('"I\'ve lived in %s my whole life. It\'s changed, man."'):format(zone) end
    end
    if GetRainLevel() > 0.2 then lines[#lines + 1] = '"This rain\'s supposed to last all day."' end
    if #lines < 3 then for _, l in ipairs(FALLBACK) do lines[#lines + 1] = l end end
    return pick(lines)
end

local function isNight()
    local t = GMC.gameTime()
    return t and (t.hour >= 20 or t.hour < 6)
end

local function personInFront()
    local me = PlayerPedId()
    local meInCar = IsPedInAnyVehicle(me, false)
    local p = GetEntityCoords(me)
    local fwd = GetEntityForwardVector(me)
    local best, bestDist = nil, Config.TalkRange
    for _, ped in ipairs(GetGamePool('CPed')) do
        -- people on foot, or somebody stopped on a motorcycle (2026-12-05: riders are good recruits)
        local pv = GetVehiclePedIsIn(ped, false)
        local onBike = pv ~= 0 and GetVehicleClass(pv) == 8 and GetEntitySpeed(pv) < 2.0
        if ped ~= me and not IsPedAPlayer(ped) and IsPedHuman(ped) and not IsEntityDead(ped)
            and (pv == 0 or onBike) and not (meInCar and not onBike) and not IsEntityAMissionEntity(ped) and not scared[ped]
            and GetEntityModel(ped) ~= `mp_m_shopkeep_01` then -- store clerks belong to the holdup system
            local to = GetEntityCoords(ped) - p
            local d = #to
            if d < bestDist and d > 0.1 and (fwd.x * to.x + fwd.y * to.y) / d > 0.5 then
                best, bestDist = ped, d
            end
        end
    end
    return best
end

local function say(text, kind) GMC.notify('Stranger', text, kind or 'inform', 7000) end

local function release(ped)
    if DoesEntityExist(ped) then
        SetBlockingOfNonTemporaryEvents(ped, false)
        ClearPedTasks(ped)
        local v = GetVehiclePedIsIn(ped, false)
        if v ~= 0 then TaskVehicleDriveWander(ped, v, 14.0, 786603) else TaskWanderStandard(ped, 10.0, 10) end
    end
    talking = nil
end

local function playGesture(ped, dict, clip)
    if GMC.loadAnimDict(dict) then TaskPlayAnim(ped, dict, clip, 4.0, -4.0, 2500, 48, 0, false, false, false) end
end

local function openMenu(ped)
    talking = ped
    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, PlayerPedId(), -1)
    TaskTurnPedToFaceEntity(PlayerPedId(), ped, 1000)
    refreshCtx()
    say(greeting())

    -- (2026-12-06, user: "I'm standing next to someone I'm trying to make a prospect but I
    -- can't talk to him") a controller menu (D-pad, A picks, B leaves) instead of the mouse list
    CreateThread(function()
        local myClub = GetResourceState('gmc_myclub') == 'started' and exports.gmc_myclub:HasClub()
        local rows = {}
        if myClub then rows[#rows + 1] = { label = ('Ask them to join %s'):format(myClub), value = 'join' } end
        rows[#rows + 1] = { label = 'Make small talk', value = 'talk' }
        rows[#rows + 1] = { label = 'Ask for directions', value = 'dir' }
        rows[#rows + 1] = { label = 'Tell them to get lost', value = 'lost' }
        local v = GMC.choose('Talking to a stranger', rows)
        if v == 'join' then
            exports.gmc_myclub:AskToJoin(ped)
            scared[ped] = true -- one ask per person
            if talking == ped then release(ped) end
        elseif v == 'talk' then
            playGesture(ped, 'gestures@m@standing@casual', 'gesture_hello')
            say(smallTalk())
            release(ped)
        elseif v == 'dir' then
            local places = {}
            for _, pl in ipairs(Config.Places) do places[#places + 1] = { label = pl.label, value = pl } end
            local pl = GMC.choose('Where to?', places)
            if pl then
                SetNewWaypoint(pl.coords.x, pl.coords.y)
                playGesture(ped, 'gestures@m@standing@casual', 'gesture_point')
                say(('"%s? Sure, it\'s that way. I marked it on your map."'):format(pl.label))
            end
            release(ped)
        elseif v == 'lost' then
            say(pick({ '"Alright, alright! I\'m going."', '"Psycho..."', '"Jeez, OK!"' }))
            scared[ped] = true
            SetBlockingOfNonTemporaryEvents(ped, false)
            TaskSmartFleePed(ped, PlayerPedId(), 60.0, 15000, false, false)
            talking = nil
        else
            if talking == ped then release(ped) end
        end
    end)
end

CreateThread(function()
    while true do
        local sleep = 400
        local me = PlayerPedId()
        local prompt, target
        if not talking and not IsEntityDead(me) and GetEntitySpeed(me) < 1.5 and (not IsPedInAnyVehicle(me, false) or GetVehicleClass(GetVehiclePedIsIn(me, false)) == 8) then
            target = personInFront()
            if target then prompt = '[X / E] Talk to this person' end
        end
        if prompt then
            sleep = 0
            GMC.prompt(prompt)
            if IsControlJustReleased(0, KEY) and not GMC.isMenuOpen() then GMC.prompt(nil) openMenu(target) end
        else
            GMC.prompt(nil)
        end
        Wait(sleep)
    end
end)

-- forget peds that are gone
CreateThread(function()
    while true do
        Wait(30000)
        for ped in pairs(scared) do if not DoesEntityExist(ped) then scared[ped] = nil end end
    end
end)


-- ===========================================================================
-- STICK-UPS (2026-12-05): hold a gun on somebody for a second and it's a robbery. Who
-- they are decides what they do: most people hand it over, some swing at you, and the
-- street guys (gang members) might pull on you first.
-- ===========================================================================
local GANG_GROUPS = {
    [`AMBIENT_GANG_LOST`] = true, [`AMBIENT_GANG_MEXICAN`] = true, [`AMBIENT_GANG_FAMILY`] = true,
    [`AMBIENT_GANG_BALLAS`] = true, [`AMBIENT_GANG_MARABUNTE`] = true, [`AMBIENT_GANG_SALVA`] = true,
    [`AMBIENT_GANG_WEICHENG`] = true, [`AMBIENT_GANG_HILLBILLY`] = true, [`AMBIENT_GANG_CULT`] = true,
}
local function stickUp(ped)
    scared[ped] = true
    local gang = GANG_GROUPS[GetPedRelationshipGroupHash(ped)]
    local male = IsPedMale(ped)
    local r = math.random()
    local react
    if gang then react = r < 0.35 and 'fold' or (r < 0.55 and 'fight' or 'shoot')
    elseif male then react = r < 0.75 and 'fold' or (r < 0.93 and 'fight' or 'shoot')
    else react = r < 0.93 and 'fold' or 'fight' end
    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)
    if react == 'fold' then
        TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1000)
        if GMC.loadAnimDict('missminuteman_1ig_2') then
            TaskPlayAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 8.0, 8.0, 3000, 49, 0, false, false, false)
        end
        local ok, amount = lib.callback.await('gmc_world:rob', false)
        if ok then
            say(pick({ '"Don\'t shoot! Take it, take it!"', '"Please, man - here, it\'s all I got!"', '"Okay, okay! Just take it and go!"' }) .. (' (+$%d cash)'):format(amount), 'success')
        else
            say(amount or '"I don\'t have anything, I swear!"', 'error')
        end
        Wait(3000)
        SetBlockingOfNonTemporaryEvents(ped, false)
        TaskSmartFleePed(ped, PlayerPedId(), 100.0, 20000, false, false)
        if ok and math.random(100) <= Config.Rob.wantedChance then
            local pid = PlayerId()
            if GetPlayerWantedLevel(pid) < 1 then SetPlayerWantedLevel(pid, 1, false) SetPlayerWantedLevelNow(pid, false) end
            GMC.notify('Street', 'Somebody called the cops.', 'error')
        end
    else
        say(react == 'shoot' and pick({ '"You picked the wrong one."', '"Oh, you wanna play?"' })
            or pick({ '"Get that outta my face!"', '"You think I\'m scared of you?"' }), 'error')
        if react == 'shoot' then GiveWeaponToPed(ped, `WEAPON_PISTOL`, 40, false, true) SetPedAccuracy(ped, 20)
        else RemoveAllPedWeapons(ped, true) end
        SetPedCombatAttributes(ped, 46, true)
        TaskCombatPed(ped, PlayerPedId(), 0, 16)
    end
end

CreateThread(function()
    local aimAt, aimSince = nil, 0
    while true do
        local sleep = 250
        local pid = PlayerId()
        if IsPlayerFreeAiming(pid) and not talking then
            sleep = 0
            local ok, ent = GetEntityPlayerIsFreeAimingAt(pid)
            local me = PlayerPedId()
            if ok and ent and IsEntityAPed(ent) and not IsPedAPlayer(ent) and IsPedHuman(ent) and not IsEntityDead(ent)
                and not IsEntityAMissionEntity(ent) and not scared[ent] and not IsPedInAnyVehicle(ent, false)
                and GetSelectedPedWeapon(me) ~= `WEAPON_UNARMED` and #(GetEntityCoords(me) - GetEntityCoords(ent)) < 8.0 then
                if aimAt ~= ent then aimAt, aimSince = ent, GetGameTimer() end
                if GetGameTimer() - aimSince > 1000 then aimAt = nil stickUp(ent) end
            else
                aimAt = nil
            end
        else
            aimAt = nil
        end
        Wait(sleep)
    end
end)
