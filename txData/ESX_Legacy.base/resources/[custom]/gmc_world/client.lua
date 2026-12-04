-- Talk to anyone on the street: walk up to a person, stop, press G.
local KEY = Config.ActionKey
local talking = nil
local scared = {} -- peds that won't talk to you any more

local GREET_DAY = {
    '"Morning. Nice bike out there, that yours?"', '"Can I help you with something?"',
    '"Hey. Hot one today, huh?"', '"You look like you\'re new around here."',
    '"Don\'t mind me, just heading to work."', '"If you\'re selling something, I\'m not buying."',
}
local GREET_NIGHT = {
    '"Kinda late to be walking up on people, man."', '"Whatever you\'re looking for, I ain\'t got it."',
    '"Heard engines all night. One of the clubs is partying."', '"Stay safe out here. Cops are everywhere tonight."',
    '"You lost? This ain\'t a nice block after dark."',
}
local SMALL_TALK = {
    '"Gas prices are killing me."', '"My cousin rides. Says it\'s the only time he feels free."',
    '"They\'re hiring at the Job Center by City Hall, if you need work."', '"Somebody hit the corner store last night. Crazy."',
    '"Earl down by Legion sells used bikes. Fair prices, mostly."', '"Cops pulled me over for nothing yesterday."',
    '"Heard the Iron Saints don\'t like new faces."', '"The fishing off Del Perro Pier is good this week."',
    '"I used to ride. Laid it down on the freeway. Never again."', '"You ever been up to Paleto? Quiet up there."',
}

local function pick(t) return t[math.random(#t)] end
local function isNight()
    local t = GMC.gameTime()
    return t and (t.hour >= 20 or t.hour < 6)
end

local function personInFront()
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    local fwd = GetEntityForwardVector(me)
    local best, bestDist = nil, Config.TalkRange
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me and not IsPedAPlayer(ped) and IsPedHuman(ped) and not IsEntityDead(ped)
            and not IsPedInAnyVehicle(ped, false) and not IsEntityAMissionEntity(ped) and not scared[ped]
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
        TaskWanderStandard(ped, 10.0, 10)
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
    say(isNight() and pick(GREET_NIGHT) or pick(GREET_DAY))

    local opts = {
        { title = 'Make small talk', icon = 'comments', onSelect = function()
            playGesture(ped, 'gestures@m@standing@casual', 'gesture_hello')
            say(pick(SMALL_TALK))
            release(ped)
        end },
        { title = 'Ask for directions', icon = 'map-signs', arrow = true, onSelect = function()
            local places = {}
            for _, pl in ipairs(Config.Places) do
                places[#places + 1] = { title = pl.label, icon = 'location-dot', onSelect = function()
                    SetNewWaypoint(pl.coords.x, pl.coords.y)
                    playGesture(ped, 'gestures@m@standing@casual', 'gesture_point')
                    say(('"%s? Sure, it\'s that way. I marked it on your map."'):format(pl.label))
                    release(ped)
                end }
            end
            lib.registerContext({ id = 'gmc_world_places', title = 'Where to?', menu = 'gmc_world_talk', options = places, onExit = function() release(ped) end })
            lib.showContext('gmc_world_places')
        end },
        { title = ('Give them $%d'):format(Config.GiveAmount), icon = 'hand-holding-dollar', onSelect = function()
            local ok, msg = lib.callback.await('gmc_world:give', false)
            if ok then say(pick({ '"For real? Thanks, man."', '"God bless you."', '"Appreciate it, brother."' }), 'success')
            else say(msg, 'error') end
            release(ped)
        end },
        { title = 'Tell them to get lost', icon = 'hand', onSelect = function()
            say(pick({ '"Alright, alright! I\'m going."', '"Psycho..."', '"Jeez, OK!"' }))
            scared[ped] = true
            SetBlockingOfNonTemporaryEvents(ped, false)
            TaskSmartFleePed(ped, PlayerPedId(), 60.0, 15000, false, false)
            talking = nil
        end },
    }

    local myClub = GetResourceState('gmc_myclub') == 'started' and exports.gmc_myclub:HasClub()
    if myClub then
        table.insert(opts, 1, { title = ('Ask them to join %s'):format(myClub), icon = 'motorcycle', onSelect = function()
            exports.gmc_myclub:AskToJoin(ped)
            scared[ped] = true -- one ask per person
            if talking == ped then release(ped) end
        end })
    end

    if IsPedArmed(PlayerPedId(), 4) then
        opts[#opts + 1] = { title = 'Rob them', icon = 'gun', onSelect = function()
            local ok, amount = lib.callback.await('gmc_world:rob', false)
            if not ok then say(amount, 'error') release(ped) return end
            if GMC.loadAnimDict('missminuteman_1ig_2') then
                TaskPlayAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 8.0, 8.0, 3000, 49, 0, false, false, false)
            end
            say(('"Don\'t shoot! Take it!" (+$%d cash)'):format(amount), 'success')
            Wait(3000)
            scared[ped] = true
            SetBlockingOfNonTemporaryEvents(ped, false)
            TaskSmartFleePed(ped, PlayerPedId(), 100.0, 20000, false, false)
            talking = nil
            if math.random(100) <= Config.Rob.wantedChance then
                local pid = PlayerId()
                if GetPlayerWantedLevel(pid) < 1 then
                    SetPlayerWantedLevel(pid, 1, false)
                    SetPlayerWantedLevelNow(pid, false)
                end
                GMC.notify('Street', 'Somebody called the cops.', 'error')
            end
        end }
    end

    lib.registerContext({ id = 'gmc_world_talk', title = 'Talking to a stranger', options = opts, onExit = function() if talking == ped then release(ped) end end })
    lib.showContext('gmc_world_talk')
end

CreateThread(function()
    while true do
        local sleep = 400
        local me = PlayerPedId()
        local prompt, target
        if not talking and not IsPedInAnyVehicle(me, false) and not IsEntityDead(me) and GetEntitySpeed(me) < 1.5 then
            target = personInFront()
            if target then prompt = '[G] Talk to this person' end
        end
        if prompt then
            sleep = 0
            GMC.prompt(prompt)
            if IsControlJustReleased(0, KEY) then GMC.prompt(nil) openMenu(target) end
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
