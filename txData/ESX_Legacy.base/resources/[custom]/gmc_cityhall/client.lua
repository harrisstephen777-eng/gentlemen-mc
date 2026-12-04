local C = Config
local CH = C.CityHall
local mine = { papers = {}, drive = false, weapon = false, open = false }
local byPlate = {}
local clerk = nil
local busy = false -- in a pull-over

local function trim(p) return p and (p:gsub('^%s+', ''):gsub('%s+$', '')) or '' end
local function say(text, kind) GMC.notify(CH.label, text, kind or 'inform', 8000) end

-- game hours left on a temporary tag
local function hoursLeft(sec) return math.max(0, math.floor(sec / (60 * GmcTime.SecondsPerGameMinute) + 0.5)) end

local function refresh()
    local r = lib.callback.await('gmc_cityhall:mine', false)
    if not r then return end
    mine = r
    byPlate = {}
    for _, p in ipairs(r.papers) do byPlate[p.plate] = p end
end

exports('HasLicense', function(t) if t == 'weapon' then return mine.weapon end return mine.drive end)

-- ------------------------------------------------------------ tag reminders
local warned = {}
CreateThread(function()
    Wait(5000)
    while true do
        refresh()
        for _, p in ipairs(mine.papers) do
            if not p.registered then
                local h = hoursLeft(p.left)
                if p.overdue and warned[p.plate] ~= 'over' then
                    warned[p.plate] = 'over'
                    say(('The temporary tag on your %s (%s) has EXPIRED. Police can pull you over and tow it. Register it at City Hall.'):format(p.label, p.plate), 'error')
                elseif not p.overdue and h <= 6 and not warned[p.plate] then
                    warned[p.plate] = 'soon'
                    say(('Your %s (%s): temporary tag runs out in about %d hours. Register it at City Hall.'):format(p.label, p.plate, h), 'warning')
                end
            end
        end
        Wait(30000)
    end
end)

RegisterNetEvent('gmc_cityhall:refresh', function(msg)
    refresh()
    if msg then
        say(('%s. Register it at City Hall within %d hours (one day) or the police can tow it. You need a driver\'s license to register.'):format(msg, C.Registration.hours), 'warning')
    end
end)

-- ------------------------------------------------------------ City Hall clerk
local function quiz()
    local right = 0
    for i, q in ipairs(C.DriverTest) do
        local choices = {}
        for n, a in ipairs(q.a) do choices[n] = { label = a, value = n } end
        local pick = GMC.choose(('Written test %d/%d: %s'):format(i, #C.DriverTest, q.q), choices)
        if not pick then return nil end
        if pick == q.right then right = right + 1 end
    end
    return right
end

local function buyLicense(which)
    if which == 'drive' then
        local right = quiz()
        if not right then return end
        if right < 2 then
            say(('You got %d of %d right. Study up and try again - the test is free.'):format(right, #C.DriverTest), 'error')
            return
        end
    end
    local ok, msg = lib.callback.await('gmc_cityhall:license', false, which)
    if not ok then say(msg, 'error') return end
    PlaySoundFrontend(-1, 'PROPERTY_PURCHASE', 'HUD_AWARDS', true)
    if which == 'drive' then
        say('Passed! Here\'s your driver\'s license - good for cars and motorcycles.', 'success')
    else
        say('Background check clean. Here\'s your gun license - Ammu-Nation will sell you a pistol now.', 'success')
    end
    refresh()
end

local function registerMenu()
    refresh()
    local opts = {}
    for _, p in ipairs(mine.papers) do
        if not p.registered then
            local status = p.overdue and 'TAG EXPIRED - may be towed' or ('Temporary tag: about %d hours left'):format(hoursLeft(p.left))
            opts[#opts + 1] = {
                title = ('%s  [%s]'):format(p.label, p.plate),
                description = ('%s. Registration $%d.'):format(status, C.Registration.fee),
                icon = p.kind == 'bike' and 'motorcycle' or 'car',
                onSelect = function()
                    local ok, kind = lib.callback.await('gmc_cityhall:register', false, p.plate)
                    if not ok then say(kind, 'error') return end
                    PlaySoundFrontend(-1, 'Mission_Pass_Notify', 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS', true)
                    say(('Stamped. Your %s (%s) is registered and legally yours. If it was towed, the impound lot will release it now.'):format(p.label, p.plate), 'success')
                    warned[p.plate] = nil
                    refresh()
                end,
            }
        end
    end
    if #opts == 0 then opts[1] = { title = 'Nothing to register', description = 'Vehicles you buy show up here with their temporary tag.', disabled = true } end
    lib.registerContext({ id = 'gmc_ch_register', title = 'Register a vehicle', menu = 'gmc_ch', options = opts })
    lib.showContext('gmc_ch_register')
end

local function talkToClerk()
    refresh()
    if not mine.open then
        say(('Closed. City Hall is open %02d:00 - %02d:00.'):format(CH.hours[1], CH.hours[2]), 'error')
        return
    end
    local unreg = 0
    for _, p in ipairs(mine.papers) do if not p.registered then unreg = unreg + 1 end end
    lib.registerContext({ id = 'gmc_ch', title = 'City Hall', options = {
        { title = mine.drive and 'Driver\'s license - you have one' or ('Driver\'s license - $%d'):format(C.DriverLicense.price),
          description = 'Cars and motorcycles. Short written test (3 questions), then pay. Without one, police can arrest you and impound your ride.',
          icon = 'id-card', disabled = mine.drive, onSelect = function() buyLicense('drive') end },
        { title = mine.weapon and 'Gun license - you have one' or ('Gun license - $%d'):format(C.GunLicense.price),
          description = 'Lets you buy a pistol at Ammu-Nation. Needs a driver\'s license as ID and a clean background check (not wanted).',
          icon = 'gun', disabled = mine.weapon, onSelect = function() buyLicense('weapon') end },
        { title = ('Register a vehicle - $%d'):format(C.Registration.fee) .. (unreg > 0 and ('  (%d waiting)'):format(unreg) or ''),
          description = 'Bring your bill of sale (you get one when you buy). Needs a driver\'s license.',
          icon = 'file-signature', arrow = true, onSelect = registerMenu },
    } })
    lib.showContext('gmc_ch')
end

CreateThread(function()
    local b = AddBlipForCoord(CH.clerk.x, CH.clerk.y, CH.clerk.z)
    SetBlipSprite(b, CH.blip.sprite) SetBlipColour(b, CH.blip.colour) SetBlipScale(b, 0.85) SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName('City Hall (licenses & registration)') EndTextCommandSetBlipName(b)
end)

CreateThread(function()
    local shown = false
    while true do
        local sleep = 1000
        local ped = PlayerPedId()
        local d = #(GetEntityCoords(ped) - CH.clerk.xyz)
        if d < 80.0 and not (clerk and DoesEntityExist(clerk)) and GMC.loadModel(CH.model) then
            local z = GMC.groundZ(CH.clerk.x, CH.clerk.y, CH.clerk.z)
            clerk = CreatePed(4, CH.model, CH.clerk.x, CH.clerk.y, z, CH.clerk.w, false, true)
            SetEntityInvincible(clerk, true)
            SetBlockingOfNonTemporaryEvents(clerk, true)
            FreezeEntityPosition(clerk, true)
            TaskStartScenarioInPlace(clerk, 'WORLD_HUMAN_CLIPBOARD', 0, true)
            SetModelAsNoLongerNeeded(CH.model)
        elseif d > 120.0 and clerk and DoesEntityExist(clerk) then
            DeleteEntity(clerk) clerk = nil
        end
        if d < 2.5 and not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            sleep = 0
            if not shown then GMC.prompt('[E] City Hall: licenses & registration') shown = true end
            if IsControlJustReleased(0, 51) then GMC.prompt(nil) shown = false talkToClerk() end
        elseif shown then
            GMC.prompt(nil) shown = false
        end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------ police pull-over
local function loadAll(...)
    for _, m in ipairs({ ... }) do if not GMC.loadModel(m) then return false end end
    return true
end

local function pullOver(veh, plate, why)
    busy = true
    local ped = PlayerPedId()
    local pos = GetEntityCoords(veh)
    local back = pos - GetEntityForwardVector(veh) * 80.0
    local found, node, heading = GetClosestVehicleNodeWithHeading(back.x, back.y, back.z, 1, 3.0, 0)
    if not found or #(node - pos) < 40.0 or not loadAll(C.PullOver.car, C.PullOver.officer) then busy = false return end

    local cop = CreateVehicle(C.PullOver.car, node.x, node.y, node.z + 0.5, heading, true, false)
    local officer = CreatePedInsideVehicle(cop, 6, C.PullOver.officer, -1, true, false)
    SetModelAsNoLongerNeeded(C.PullOver.car) SetModelAsNoLongerNeeded(C.PullOver.officer)
    SetEntityAsMissionEntity(cop, true, true) SetEntityAsMissionEntity(officer, true, true)
    SetBlockingOfNonTemporaryEvents(officer, true)
    SetVehicleSiren(cop, true)
    local blip = AddBlipForEntity(cop)
    SetBlipSprite(blip, 56) SetBlipColour(blip, 3) SetBlipFlashes(blip, true)
    TaskVehicleEscort(officer, cop, veh, -1, 45.0, 786603, 6.0, 0, 20.0)
    GMC.notify('Police', 'Lights and siren behind you. Pull over and STOP.', 'error', 10000)

    local start, stoppedFor, result = GetGameTimer(), 0, nil
    while not result do
        Wait(250)
        if not DoesEntityExist(cop) or IsEntityDead(officer) or IsEntityDead(ped) then result = 'gone' break end
        local myVeh = GetVehiclePedIsIn(ped, false)
        local dist = #(GetEntityCoords(cop) - GetEntityCoords(ped))
        local speed = myVeh ~= 0 and GetEntitySpeed(myVeh) or 0.0
        if dist < 30.0 and speed < 1.0 then stoppedFor = stoppedFor + 250 else stoppedFor = 0 end
        if stoppedFor >= 2000 then result = 'stopped'
        elseif GetGameTimer() - start > C.PullOver.stopWithin * 1000 or (dist > 300.0 and GetGameTimer() - start > 15000) then result = 'fled' end
    end

    local function release()
        RemoveBlip(blip)
        if DoesEntityExist(officer) then
            SetBlockingOfNonTemporaryEvents(officer, false)
            SetPedKeepTask(officer, false)
            if DoesEntityExist(cop) then
                SetVehicleSiren(cop, false)
                TaskVehicleDriveWander(officer, cop, 15.0, 786603)
            end
            SetPedAsNoLongerNeeded(officer)
        end
        if DoesEntityExist(cop) then SetVehicleAsNoLongerNeeded(cop) end
        busy = false
    end

    if result == 'fled' then
        GMC.notify('Police', 'You didn\'t stop. Now they\'re chasing you.', 'error', 8000)
        SetPlayerWantedLevel(PlayerId(), 2, false)
        SetPlayerWantedLevelNow(PlayerId(), false)
        release()
        return
    elseif result ~= 'stopped' then
        release()
        return
    end

    -- the officer walks up to your window
    TaskVehicleTempAction(officer, cop, 27, 2000)
    Wait(1500)
    TaskLeaveVehicle(officer, cop, 0)
    Wait(2000)
    TaskGoToEntity(officer, ped, -1, 1.6, 1.0, 1073741824, 0)
    local t0 = GetGameTimer()
    while #(GetEntityCoords(officer) - GetEntityCoords(ped)) > 2.5 and GetGameTimer() - t0 < 20000 do
        Wait(250)
        local myVeh = GetVehiclePedIsIn(ped, false)
        if myVeh ~= 0 and GetEntitySpeed(myVeh) > 4.0 then
            GMC.notify('Police', 'You drove off on the officer. Now they\'re chasing you.', 'error', 8000)
            SetPlayerWantedLevel(PlayerId(), 2, false) SetPlayerWantedLevelNow(PlayerId(), false)
            release()
            return
        end
    end
    TaskTurnPedToFaceEntity(officer, ped, 2000)
    PlayAmbientSpeech1(officer, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE_NORMAL')
    Wait(1000)

    local isBike = GetVehicleClass(veh) == 8
    local overdue = byPlate[plate] and byPlate[plate].overdue
    local licensed = isBike and mine.drive_bike or (not isBike and mine.drive)
    local lines = { 'Officer: "License and registration."' }
    if overdue then lines[#lines + 1] = '"This temporary tag is expired - this vehicle was never registered."' end
    if not licensed then lines[#lines + 1] = ('"And you don\'t have a license to drive a %s."'):format(isBike and 'motorcycle' or 'car') end
    local busted = overdue or not licensed
    if busted then
        lines[#lines + 1] = '"Step out of the vehicle. You\'re under arrest. Your ride is going to the impound lot."'
    else
        lines[#lines + 1] = '"...Everything checks out. Drive safe."'
    end
    lib.alertDialog({ header = 'Traffic stop', content = table.concat(lines, '\n\n'), centered = true })

    if busted then
        TaskLeaveVehicle(ped, veh, 0)
        Wait(2500)
        DoScreenFadeOut(600) Wait(700)
    end
    local res = lib.callback.await('gmc_cityhall:pulledOver', false, plate, DoesEntityExist(veh) and NetworkGetNetworkIdFromEntity(veh) or 0, isBike)
    if busted then
        Wait(800) DoScreenFadeIn(800)
        if res and res.jailed and res.jailed > 0 then
            GMC.notify('Arrested', ('%d minutes in Bolingbroke and a $%d fine. Your %s is at the impound lot - %s'):format(
                math.ceil(res.jailed / 60), res.fine or 0, isBike and 'bike' or 'car',
                overdue and 'register it at City Hall first, then pick it up.' or 'get a license at City Hall before you drive it again.'), 'error', 15000)
        else
            GMC.notify('Police', 'Your vehicle was towed to the impound lot.', 'error', 10000)
        end
    end

    TaskEnterVehicle(officer, cop, 10000, -1, 1.0, 1, 0)
    Wait(6000)
    release()
    refresh()
end

CreateThread(function()
    while true do
        Wait(C.PullOver.checkEvery * 1000)
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)
        if not busy and veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped and GetPlayerWantedLevel(PlayerId()) == 0
            and GetVehicleClass(veh) ~= 13 and GetVehicleClass(veh) ~= 18 and GetVehicleClass(veh) < 14 then
            local plate = trim(GetVehicleNumberPlateText(veh))
            local p = byPlate[plate]
            local roll = math.random()
            local licensed = GetVehicleClass(veh) == 8 and mine.drive_bike or (GetVehicleClass(veh) ~= 8 and mine.drive)
            if roll < C.PullOver.randomChance or (p and p.overdue and roll < C.PullOver.overdueChance)
                or (not licensed and roll < C.PullOver.noLicenseChance) then
                pullOver(veh, plate)
            end
        end
    end
end)

-- console test: gmcpullover (server console) starts a stop now
RegisterNetEvent('gmc_cityhall:testStop', function()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 and not busy then pullOver(veh, trim(GetVehicleNumberPlateText(veh))) else print('[gmc_cityhall] test stop: not driving') end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and clerk and DoesEntityExist(clerk) then DeleteEntity(clerk) end
end)

-- ------------------------------------------------------------ gun license at Ammu-Nation
CreateThread(function()
    local shown = false
    local spot = C.GunCounter.coords.xyz
    while true do
        local sleep = 1000
        local ped = PlayerPedId()
        local d = #(GetEntityCoords(ped) - spot)
        if d < 15.0 then sleep = 0 DrawMarker(2, spot.x, spot.y, spot.z, 0, 0, 0, 0, 0, 0, 0.3, 0.2, 0.15, 30, 150, 30, 200, false, false, 0, true, false, false, false) end
        if d < 1.6 and not IsPedInAnyVehicle(ped, false) and not GMC.isMenuOpen() then
            if not shown then
                refresh()
                GMC.prompt(mine.weapon and 'Gun license counter - you have one' or ('[E] Gun license - $%d'):format(C.GunLicense.price))
                shown = true
            end
            if not mine.weapon and IsControlJustReleased(0, 51) then
                GMC.prompt(nil) shown = false
                local yes = GMC.choose(('Gun license - $%d'):format(C.GunLicense.price), {
                    { label = 'Buy it', value = true, description = 'Needs a driver\'s license as ID and a clean background check (not wanted).' },
                    { label = 'Not now', value = false },
                })
                if yes then buyLicense('weapon') end
            end
        elseif shown then
            GMC.prompt(nil) shown = false
        end
        Wait(sleep)
    end
end)
