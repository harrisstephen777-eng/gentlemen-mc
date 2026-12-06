local jailRemaining = 0   -- seconds, >0 while in jail
local busy = false        -- arrest / hospital in progress

local function respawnAt(c)
    DoScreenFadeOut(800)
    while not IsScreenFadedOut() do Wait(0) end
    local z = GMC.groundZ(c.x, c.y, c.z)
    NetworkResurrectLocalPlayer(c.x, c.y, z, c.w, true, false)
    local ped = PlayerPedId()
    SetEntityCoordsNoOffset(ped, c.x, c.y, z, false, false, false)
    SetEntityHeading(ped, c.w)
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ClearPedTasksImmediately(ped)
    ClearPlayerWantedLevel(PlayerId())
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 5000 do Wait(0) end
    TriggerServerEvent('esx:onPlayerSpawn')
    TriggerEvent('esx:onPlayerSpawn')
    DoScreenFadeIn(800)
end

local function nearestHospital()
    local pos = GetEntityCoords(PlayerPedId())
    local best, bestDist = Config.Hospitals[1], math.huge
    for _, h in ipairs(Config.Hospitals) do
        local d = #(pos - h.coords.xyz)
        if d < bestDist then best, bestDist = h, d end
    end
    return best
end

-- Jail ----------------------------------------------------------------------

local function goToJail(seconds)
    jailRemaining = seconds
    ClearPlayerWantedLevel(PlayerId())
    respawnAt(Config.Jail.yard)
    GMC.notify('Bolingbroke Penitentiary', ('You\'re serving %d:%02d. Time only counts down while you\'re here.'):format(seconds // 60, seconds % 60), 'error', 10000)
end

RegisterNetEvent('gmc_law:jail', function(seconds)
    -- on login the character may still be spawning: wait until we're in the world
    CreateThread(function()
        while not IsScreenFadedIn() or IsEntityDead(PlayerPedId()) do Wait(500) end
        Wait(2000)
        goToJail(seconds)
    end)
end)

RegisterNetEvent('gmc_law:release', function()
    jailRemaining = 0
    GMC.prompt(nil)
    respawnAt(Config.Jail.release)
    GMC.notify('Bolingbroke Penitentiary', 'Time served. You\'re free to go. Your guns are not coming back.', 'success', 10000)
end)

CreateThread(function()
    local sync = 0
    while true do
        Wait(1000)
        if jailRemaining > 0 then
            jailRemaining = jailRemaining - 1
            sync = sync + 1
            if sync >= 15 then -- the server is the real timer; resync now and then
                sync = 0
                jailRemaining = lib.callback.await('gmc_law:jailRemaining', false) or jailRemaining
            end
            local ped = PlayerPedId()
            ClearPlayerWantedLevel(PlayerId())
            if not IsEntityDead(ped) then
                GMC.prompt(('JAIL  -  %d:%02d left'):format(math.max(0, jailRemaining) // 60, math.max(0, jailRemaining) % 60))
            end
            if not IsEntityDead(ped) and #(GetEntityCoords(ped) - Config.Jail.yard.xyz) > Config.Jail.radius then
                GMC.notify('Guard', 'Nice try. Back in the yard.', 'error')
                respawnAt(Config.Jail.yard)
            end
        end
    end
end)

CreateThread(function() -- no shooting in jail
    while true do
        if jailRemaining > 0 then
            DisablePlayerFiring(PlayerId(), true)
            Wait(0)
        else
            Wait(1000)
        end
    end
end)

-- Hospital ------------------------------------------------------------------

CreateThread(function()
    local deadSince, starsAtDeath = nil, 0
    local lastStars = 0
    while true do
        Wait(250)
        local ped = PlayerPedId()
        if not IsEntityDead(ped) then
            lastStars = GetPlayerWantedLevel(PlayerId())
            if deadSince then deadSince = nil; GMC.prompt(nil) end
        elseif not busy then
            if not deadSince then
                deadSince = GetGameTimer()
                starsAtDeath = lastStars
            end
            local left = Config.DownSeconds - (GetGameTimer() - deadSince) // 1000
            GMC.prompt(('You\'re down. Waking up %s in %ds'):format(jailRemaining > 0 and 'in the prison infirmary' or 'at the hospital', math.max(0, left)))
            if left <= 0 then
                busy = true
                GMC.prompt(nil)
                if jailRemaining > 0 then
                    respawnAt(Config.Jail.yard)
                else
                    local h = nearestHospital()
                    local r = lib.callback.await('gmc_law:hospital', false, starsAtDeath)
                    respawnAt(h.coords)
                    if r then
                        local msg = ('You woke up at %s. Hospital bill: $%d.'):format(h.label, r.bill)
                        if r.fine > 0 then msg = msg .. (' The cops fined you $%d while you were out.'):format(r.fine) end
                        GMC.notify('Hospital', msg, 'inform', 10000)
                    end
                end
                deadSince = nil
                busy = false
            end
        end
    end
end)

-- Police: surrender / get cuffed ------------------------------------------

local function nearestCopDistance()
    local me = PlayerPedId()
    local pos = GetEntityCoords(me)
    local best = math.huge
    for _, p in ipairs(GetGamePool('CPed')) do
        if p ~= me and not IsPedAPlayer(p) and not IsEntityDead(p) then
            local t = GetPedType(p)
            if t == 6 or t == 27 then -- cop, SWAT
                local d = #(pos - GetEntityCoords(p))
                if d < best then best = d end
            end
        end
    end
    return best
end

local function arrest(stars)
    busy = true
    GMC.prompt(nil)
    ClearPedTasks(PlayerPedId())
    local r = lib.callback.await('gmc_law:arrest', false, stars)
    if r then
        local msg = ('Busted. Fine: $%d. Sentence: %d min.'):format(r.fine, r.seconds // 60)
        if r.confiscated > 0 then msg = msg .. ' Your weapons were confiscated.' end
        GMC.notify('LSPD', msg, 'error', 10000)
    end
    busy = false
end

local handsUp = false
local function setHandsUp(on)
    local ped = PlayerPedId()
    if on and not handsUp then
        if GMC.loadAnimDict('missminuteman_1ig_2') then
            TaskPlayAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 8.0, 8.0, -1, 49, 0, false, false, false)
        end
    elseif not on and handsUp then
        ClearPedSecondaryTask(ped)
    end
    handsUp = on
end

CreateThread(function()
    local surrenderMs, cuffMs = 0, 0
    while true do
        Wait(250)
        local ped = PlayerPedId()
        local onFoot = not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped)
        local wanted = GetPlayerWantedLevel(PlayerId())

        -- hands up works any time (hold X on foot)
        local holding = IsControlPressed(0, Config.SurrenderControl) or IsControlPressed(0, 45) or IsDisabledControlPressed(0, 45)
        setHandsUp(onFoot and not busy and jailRemaining == 0 and holding)
        SetEveryoneIgnorePlayer(PlayerId(), handsUp and wanted > 0) -- hands up: nobody shoots you

        if wanted > 0 and onFoot and not busy and jailRemaining == 0 then
            local copDist = nearestCopDistance()
            if handsUp and copDist <= Config.CopSeeRange then
                surrenderMs = surrenderMs + 250
                GMC.prompt(('Surrendering... %d'):format(math.max(0, Config.SurrenderSeconds - surrenderMs // 1000)))
            else
                surrenderMs = 0
            end
            if copDist <= Config.CuffRange and GetEntitySpeed(ped) < 1.0 then
                cuffMs = cuffMs + 250
            else
                cuffMs = 0
            end
            if surrenderMs >= Config.SurrenderSeconds * 1000 or cuffMs >= Config.CuffSeconds * 1000 then
                surrenderMs, cuffMs = 0, 0
                setHandsUp(false)
                arrest(wanted)
            elseif surrenderMs == 0 and copDist <= Config.CopSeeRange then
                GMC.prompt('Wanted - hold X (or D-pad Down) to put your hands up and surrender')
            elseif surrenderMs == 0 then
                GMC.prompt(nil)
            end
        elseif jailRemaining == 0 and not IsEntityDead(ped) then
            surrenderMs, cuffMs = 0, 0
            GMC.prompt(nil)
        end
    end
end)

-- console (gmcheal): what happened to you, then heal in place
RegisterNetEvent('gmc_law:debugHeal', function()
    local ped = PlayerPedId()
    local killer = GetPedSourceOfDeath(ped)
    print(('[gmc_law] heal check: health %d/%d dead=%s ragdoll=%s cause=%s killer=%s (ped type %s, is player %s) wanted=%d jail=%d busy=%s'):format(
        GetEntityHealth(ped), GetEntityMaxHealth(ped), tostring(IsEntityDead(ped)), tostring(IsPedRagdoll(ped)),
        tostring(GetPedCauseOfDeath(ped)), tostring(killer), killer ~= 0 and tostring(GetPedType(killer)) or '-',
        killer ~= 0 and tostring(IsPedAPlayer(killer)) or '-', GetPlayerWantedLevel(PlayerId()), jailRemaining, tostring(busy)))
    if IsEntityDead(ped) then
        local c = GetEntityCoords(ped)
        NetworkResurrectLocalPlayer(c.x, c.y, c.z, GetEntityHeading(ped), true, false)
        ped = PlayerPedId()
    end
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ClearPedTasksImmediately(ped)
    busy = false
    GMC.prompt(nil)
    GMC.notify('Patched up', 'You\'re back on your feet.', 'success', 8000)
end)

-- for gmc_prison (inmates, guards, yard turf)
exports('InJail', function() return jailRemaining > 0 end)

-- ===========================================================================
-- CHECK IN AT THE HOSPITAL (2026-12-05): walk up to the front desk, press D-pad Right,
-- get treated (screen goes dark for a moment) and walk out at full health.
-- ===========================================================================
local function checkIn()
    local ped = PlayerPedId()
    if GetPlayerWantedLevel(PlayerId()) > 0 then
        GMC.notify('Front desk', 'The police are looking for you - they\'ll be waiting in the lobby. Lose them first.', 'error')
        return
    end
    local ok, paid, label = lib.callback.await('gmc_law:checkIn', false)
    if not ok then GMC.notify('Front desk', paid or 'Not now.', 'error') return end
    DoScreenFadeOut(800)
    while not IsScreenFadedOut() do Wait(50) end
    FreezeEntityPosition(ped, true)
    local endAt = GetGameTimer() + Config.CheckIn.seconds * 1000
    while GetGameTimer() < endAt do
        DrawRect(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 255)
        SetTextFont(4) SetTextScale(0.0, 0.8) SetTextColour(255, 255, 255, 255) SetTextCentre(true)
        BeginTextCommandDisplayText('STRING')
        AddTextComponentSubstringPlayerName(('%s - getting patched up...'):format(label or 'Hospital'))
        EndTextCommandDisplayText(0.5, 0.45)
        DoScreenFadeIn(0)
        Wait(0)
    end
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ResetPedVisibleDamage(ped)
    FreezeEntityPosition(ped, false)
    GMC.notify(label or 'Hospital', paid > 0 and ('You\'re patched up. The bill was $%d.'):format(paid) or 'You\'re patched up. You couldn\'t pay - they treated you anyway.', 'success')
end

CreateThread(function()
    local shown = false
    while true do
        local sleep = 750
        local ped = PlayerPedId()
        local near = false
        if jailRemaining <= 0 and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            local p = GetEntityCoords(ped)
            for _, s in ipairs(Config.CheckIn.spots) do
                if #(p - s.at) < s.radius then near = true break end
            end
        end
        if near then
            sleep = 0
            local hurt = GetEntityHealth(ped) < GetEntityMaxHealth(ped)
            local text = hurt and ('[E] Check in at the front desk ($%d)'):format(Config.CheckIn.price) or 'Front desk - you\'re not hurt'
            if shown ~= text then GMC.prompt(text) shown = text end
            if hurt and IsControlJustReleased(0, 51) then GMC.prompt(nil) shown = false checkIn() end
        elseif shown then
            GMC.prompt(nil) shown = false
        end
        Wait(sleep)
    end
end)
