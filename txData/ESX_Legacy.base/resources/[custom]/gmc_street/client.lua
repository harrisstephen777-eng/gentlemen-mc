-- Street rep, client side: notice getaways, and play out a recruiter walking up to you.

-- ------------------------------------------------------------------ getaways
-- You had the cops on you and the wanted level ran out while you were alive and free.
-- (2026-12-06, user: "the game says I lost the cops but they killed me"): dying clears the stars,
-- and the medics revive you to carry you, so "alive 6 s later" wasn't proof. A chase that ended
-- with you dead (or with the ambulance on its way) is never a getaway.
local diedAt = 0
CreateThread(function()
    while true do
        Wait(250)
        if IsEntityDead(PlayerPedId()) or IsPedFatallyInjured(PlayerPedId()) then diedAt = GetGameTimer() end
    end
end)
local function emsBusy()
    if GetResourceState('gmc_jobs') ~= 'started' then return false end
    local ok, st = pcall(function() return exports.gmc_jobs:PlayerEms() end)
    return ok and st ~= nil and st ~= 'failed'
end
CreateThread(function()
    local peak = 0
    while true do
        Wait(500)
        local stars = GetPlayerWantedLevel(PlayerId())
        if stars > 0 then
            peak = math.max(peak, stars)
        elseif peak > 0 then
            local had = peak
            peak = 0
            local endedAt = GetGameTimer()
            Wait(6000) -- an arrest or a death clears the stars too: give jail / the hospital a moment
            local ped = PlayerPedId()
            local okJ, jailed = pcall(function() return exports.gmc_law:InJail() end)
            local died = diedAt > endedAt - 3000 or emsBusy()
            if died then print('[gmc_street] chase ended with you down - not a getaway') end
            if not died and not IsEntityDead(ped) and not (okJ and jailed) and GetPlayerWantedLevel(PlayerId()) == 0 then
                TriggerServerEvent('gmc_street:getaway', had)
            end
        end
    end
end)

-- ------------------------------------------------------------------ somebody comes looking for you
local function free()
    local ped = PlayerPedId()
    local okJ, jailed = pcall(function() return exports.gmc_law:InJail() end)
    return not IsEntityDead(ped) and GetPlayerWantedLevel(PlayerId()) == 0 and not (okJ and jailed)
        and not LocalPlayer.state.gmcShift and not GMC.isMenuOpen()
end

local function pitchOf(a)
    local record
    if a.getaways > 0 and a.prison > 0 then
        record = ('You lost the cops %d time%s and did %d bid%s in Bolingbroke without saying a word.')
            :format(a.getaways, a.getaways == 1 and '' or 's', a.prison, a.prison == 1 and '' or 's')
    elseif a.prison > 0 then
        record = ('You did %d bid%s in Bolingbroke and kept your mouth shut.'):format(a.prison, a.prison == 1 and '' or 's')
    elseif a.getaways > 0 then
        record = ('You lost the cops %d time%s. People noticed.'):format(a.getaways, a.getaways == 1 and '' or 's')
    else
        record = 'People have been talking about you.'
    end
    if a.kind == 'club' then
        local open = a.atGate and ('Welcome back to the world. %s sent me to meet you at the gate.'):format(a.leader)
            or ('%s sent me to find you.'):format(a.leader)
        return ('%s %s The %s could use somebody like you. Come hang around with us - earn a patch.'):format(open, record, a.name)
    end
    local open = a.atGate and ('Took you long enough. %s said to wait for you out here.'):format(a.leader)
        or ('%s wants you to know the %s see you.'):format(a.leader, a.name)
    return ('%s %s %s could be your hood too. You want in?'):format(open, record, a.hood or 'Our block')
end

local function answer(a, pitch, title)
    local where = a.kind == 'club' and 'phone > Clubs' or 'phone > Gangs'
    local v = GMC.choose(title, {
        { label = 'I\'m in', value = 'yes', description = pitch },
        { label = 'Let me think about it', value = 'later', description = ('Answer later in %s.'):format(where) },
        { label = 'Not interested', value = 'no', description = 'They\'ll remember you said no.' },
    }, pitch)
    if not v or v == 'later' then
        GMC.notify(a.name, ('"Don\'t take too long." Answer in %s.'):format(where), 'inform', 8000)
        return 'later'
    end
    local cb = a.kind == 'club' and 'gmc_turf:answerInvite' or 'gmc_gangs:answerRecruit'
    local ok, msg = lib.callback.await(cb, false, v == 'yes')
    if ok and v == 'yes' then PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true) end
    GMC.notify(a.name, msg or '...', ok and (v == 'yes' and 'success' or 'warning') or 'error', 10000)
    return v
end

local function spawnSpot(from)
    for _ = 1, 12 do
        local ang = math.rad(math.random(0, 359))
        local d = math.random(18, 28)
        local x, y = from.x + math.cos(ang) * d, from.y + math.sin(ang) * d
        local found, spot = GetSafeCoordForPed(x, y, from.z, true, 16)
        if found and #(spot - from) > 12.0 and #(spot - from) < 40.0 then return spot end
    end
    return nil
end

local function bubble(ped, text, ms)
    local untilAt = GetGameTimer() + ms
    CreateThread(function()
        while GetGameTimer() < untilAt and DoesEntityExist(ped) do
            local c = GetEntityCoords(ped)
            local me = PlayerPedId()
            -- only when you could actually hear them: same room, close (2026-12-06)
            if GetInteriorFromEntity(ped) == GetInteriorFromEntity(me) and #(c - GetEntityCoords(me)) < 20.0 then
                SetDrawOrigin(c.x, c.y, c.z + 1.15, 0)
                SetTextScale(0.0, 0.52) SetTextFont(4) SetTextCentre(true) SetTextOutline()
                BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(text) EndTextCommandDisplayText(0.0, 0.0)
                ClearDrawOrigin()
            end
            Wait(0)
        end
    end)
end

local function approach(a)
    local title = ('%s - %s'):format(a.kind == 'club' and 'A biker' or 'A soldier', a.name)
    local pitch = pitchOf(a)

    -- wait until you're on foot and nobody's chasing you (up to 3 minutes), else they just call
    local waited = 0
    while waited < 180 and not (free() and not IsPedInAnyVehicle(PlayerPedId(), false)) do Wait(1000) waited = waited + 1 end
    local me = PlayerPedId()
    local spot = waited < 180 and spawnSpot(GetEntityCoords(me)) or nil
    local model = a.models and a.models[math.random(#a.models)]
    if not spot or not model or not GMC.loadModel(model) then
        PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
        GMC.notify(a.name, 'Your phone rings. Somebody wants a word.', 'inform', 6000)
        while not free() do Wait(1000) end
        answer(a, pitch, ('Phone call - %s'):format(a.name))
        return
    end

    local ped = CreatePed(4, model, spot.x, spot.y, spot.z, 0.0, true, true)
    SetModelAsNoLongerNeeded(model)
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedKeepTask(ped, true)
    GMC.notify(a.name, ('Somebody from the %s is walking up to you.'):format(a.name), 'inform', 7000)

    local t0, arrived = GetGameTimer(), false
    local lastOrder = 0
    while GetGameTimer() - t0 < 75000 do
        me = PlayerPedId()
        if not DoesEntityExist(ped) or IsEntityDead(ped) then break end
        if GetPlayerWantedLevel(PlayerId()) > 0 or IsPedInAnyVehicle(me, false) then break end
        local d = #(GetEntityCoords(ped) - GetEntityCoords(me))
        if d < 2.2 then arrived = true break end
        if GetGameTimer() - lastOrder > 4000 then
            TaskGoToEntity(ped, me, -1, 1.6, d > 15.0 and 2.0 or 1.0, 1073741824, 0)
            lastOrder = GetGameTimer()
        end
        Wait(250)
    end

    if not arrived then
        -- you drove off or the law showed up: they'll call instead
        if DoesEntityExist(ped) then TaskWanderStandard(ped, 10.0, 10) SetTimeout(20000, function() if DoesEntityExist(ped) then DeleteEntity(ped) end end) end
        while not free() do Wait(1000) end
        PlaySoundFrontend(-1, 'Text_Arrive_Tone', 'Phone_SoundSet_Default', true)
        GMC.notify(a.name, 'Your phone rings. "Missed you back there."', 'inform', 6000)
        answer(a, pitch, ('Phone call - %s'):format(a.name))
        return
    end

    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, me, 1500)
    TaskLookAtEntity(ped, me, 60000, 2048, 3)
    Wait(800)
    bubble(ped, a.kind == 'club' and 'Got a minute?' or 'Ay. You got a minute?', 3500)
    PlayFacialAnim(ped, 'mic_chatter', 'mp_facial')
    local v = answer(a, pitch, title)

    local line = ({ yes = a.kind == 'club' and 'Good. Come by the clubhouse.' or 'Welcome to the set.',
        no = 'Your loss.', later = 'Don\'t make us wait.' })[v] or 'Think about it.'
    bubble(ped, line, 4000)
    Wait(1500)
    TaskWanderStandard(ped, 10.0, 10)
    SetTimeout(25000, function() if DoesEntityExist(ped) then DeleteEntity(ped) end end)
end

local busy = false
RegisterNetEvent('gmc_street:approach', function(a)
    if busy then return end
    busy = true
    CreateThread(function()
        local ok, err = pcall(approach, a)
        if not ok then print('[gmc_street] approach failed: ' .. tostring(err)) end
        busy = false
    end)
end)
