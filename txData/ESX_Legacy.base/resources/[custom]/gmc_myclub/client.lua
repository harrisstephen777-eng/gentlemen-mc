local KEY = 51 -- E / A
local P = Config.PatchMaker
local club = false      -- { name, color, members }
local patchPed = nil
local riders = {}       -- { {ped, bike, memberId, blip} }
local approacher = nil

local function color() return club and Config.Colors[club.color] or Config.Colors[1] end
local function shopsOpen()
    local t = GMC.gameTime()
    return t ~= nil and t.hour >= Config.ShopHours[1] and t.hour < Config.ShopHours[2]
end

-- your club's cut gets its name and center patch painted on (gmc_patches, 2026-12-06)
local function paintCut()
    if GetResourceState('gmc_patches') ~= 'started' then return end
    if club then exports.gmc_patches:OwnCut(club.name, club.patch, (Config.Colors[club.color] or Config.Colors[1]).label)
    else exports.gmc_patches:OwnCut(nil) end
end
RegisterNetEvent('gmc_myclub:update', function(c) club = c paintCut() end)
AddEventHandler('onClientResourceStart', function(r) if r == 'gmc_patches' then Wait(1000) paintCut() end end)
CreateThread(function() Wait(5000) TriggerServerEvent('gmc_myclub:sync') end)

-- Patch Maker ---------------------------------------------------------------

CreateThread(function()
    local b = GMC.blip(P.coords, 75, 40, 'Patch Maker')
    SetBlipAsShortRange(b, true)
    while true do
        Wait(2000)
        local near = #(GetEntityCoords(PlayerPedId()) - P.coords.xyz) < 100.0
        if near and shopsOpen() and not (patchPed and DoesEntityExist(patchPed)) then
            -- fall back to a common ped if the chosen model isn't in this game build
            local model = IsModelInCdimage(P.model) and P.model or `a_m_y_hippy_01`
            if GMC.loadModel(model) then
                -- He's indoors: look for the floor just below his spot, not from above
                -- (searching from above lands him on the shop's roof).
                RequestCollisionAtCoord(P.coords.x, P.coords.y, P.coords.z)
                local z = P.coords.z -- if no floor is found he drops onto it (never below it)
                for _ = 1, 20 do
                    local found, gz = GetGroundZFor_3dCoord(P.coords.x, P.coords.y, P.coords.z + 0.5, false)
                    if found and gz < P.coords.z + 0.5 and gz > P.coords.z - 3.0 then z = gz break end
                    Wait(50)
                end
                patchPed = CreatePed(4, model, P.coords.x, P.coords.y, z, P.coords.w, false, true)
                print(('[gmc_myclub] Patch Maker is in (z %.1f)'):format(z))
                SetEntityInvincible(patchPed, true)
                SetBlockingOfNonTemporaryEvents(patchPed, true)
                SetModelAsNoLongerNeeded(P.model)
            end
        elseif (not near or not shopsOpen()) and patchPed then
            DeleteEntity(patchPed)
            patchPed = nil
        end
    end
end)

exports('PatchMakerCoords', function() return P.coords end)

-- His routine: works through his idle activities; when you walk up he stops,
-- turns to you and says hi; when you leave he goes back to work.
local talking = false

-- Foot traffic ----------------------------------------------------------------
-- customers: { ped, role = 'browse'|'client', state, untilT, spot, inkLeft, done, buddy }
-- walkers:   people walking past outside (never come in)
local CU = Config.Customers
local customers, walkers = {}, {}
local fled = false

local function shopFloor() return patchPed and DoesEntityExist(patchPed) and GetEntityCoords(patchPed).z - 1.0 or CU.door.z end

local function walkTo(ped, v, inside)
    ClearPedTasks(ped)
    local z = inside and shopFloor() or v.z
    TaskFollowNavMeshToCoord(ped, v.x, v.y, z, 1.0, 60000, 0.4, 0, 0.0)
end

local function say(ped, line) PlayAmbientSpeech1(ped, line, 'SPEECH_PARAMS_FORCE_NORMAL') end

local function seatedClient()
    for _, c in ipairs(customers) do
        if c.role == 'client' and c.state == 'seated' and not c.done then return c end
    end
end

local function chairTaken()
    for _, c in ipairs(customers) do if c.role == 'client' and c.state ~= 'leaving' and c.state ~= 'gone' and c.state ~= 'fleeing' then return true end end
    return false
end

local function delPed(ped) if ped and DoesEntityExist(ped) then DeleteEntity(ped) end end

local function clearCustomers()
    for _, c in ipairs(customers) do delPed(c.ped) end
    for _, w in ipairs(walkers) do delPed(w.ped) end
    customers, walkers = {}, {}
end

local function unseen(pos)
    return #(pos - GetEntityCoords(PlayerPedId())) > 25.0 and not IsSphereVisible(pos.x, pos.y, pos.z, 1.5)
end

-- A spot on the sidewalk 35-70 m from the shop that you can't see.
local function streetSpot(awayFrom)
    for _ = 1, 25 do
        local ang = math.random() * 2.0 * math.pi
        local r = 35.0 + math.random() * 35.0
        local x, y = CU.door.x + math.cos(ang) * r, CU.door.y + math.sin(ang) * r
        local ok, pos = GetSafeCoordForPed(x, y, CU.door.z + 1.0, true, 16) -- 16 = pavement only
        if ok and math.abs(pos.z - CU.door.z) < 10.0 and unseen(pos)
            and (not awayFrom or #(pos - awayFrom) > 40.0) then
            return pos
        end
    end
end

local function makePed(pos)
    local model = CU.models[math.random(#CU.models)]
    if not IsModelInCdimage(model) or not GMC.loadModel(model) then return nil end
    local ped = CreatePed(4, model, pos.x, pos.y, pos.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(model)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedKeepTask(ped, true)
    local styles = IsPedMale(ped) and CU.walkMale or CU.walkFemale
    local style = styles[math.random(#styles)]
    RequestAnimSet(style)
    local t = GetGameTimer() + 1000
    while not HasAnimSetLoaded(style) and GetGameTimer() < t do Wait(0) end
    if HasAnimSetLoaded(style) then SetPedMovementClipset(ped, style, 0.25) end
    return ped
end

local function leave(c)
    c.state, c.untilT = 'leaving', GetGameTimer() + 30000
    c.away = streetSpot()
    if math.random() < 0.6 then say(c.ped, 'GENERIC_BYE') end
    walkTo(c.ped, CU.door, true)
end

-- someone (maybe with a friend) heads over from down the street
local function sendCustomer()
    local pos = streetSpot()
    if not pos then return end
    local first = makePed(pos)
    if not first then return end
    local wantsInk = not chairTaken() and math.random() < 0.5
    local c = { ped = first, role = wantsInk and 'client' or 'browse', state = 'coming', untilT = GetGameTimer() + 60000 }
    c.leaveAt = GetGameTimer() + math.random(90000, 180000)
    walkTo(first, CU.door)
    customers[#customers + 1] = c
    local group = 1
    if #customers < CU.max and math.random() < CU.friendChance then
        local friend = makePed(pos + vector3(0.8, 0.6, 0.0))
        if friend then
            local f = { ped = friend, role = 'browse', state = 'coming', untilT = c.untilT, leaveAt = c.leaveAt, buddy = c }
            c.buddy = f
            walkTo(friend, CU.door)
            customers[#customers + 1] = f
            group = 2
        end
    end
    print(('[gmc_myclub] %d heading to the shop (%s)'):format(group, c.role))
end

-- passers-by: walk along the street past the shop, sometimes stop at the window
local function sendWalker()
    local from = streetSpot()
    if not from then return end
    local to = streetSpot(from)
    if not to then return end
    local ped = makePed(from)
    if not ped then return end
    local w = { ped = ped, to = to, state = 'walking', untilT = GetGameTimer() + 90000 }
    if math.random() < 0.35 then
        local ok, win = GetSafeCoordForPed(CU.door.x + math.random(-3, 3), CU.door.y - 2.0, CU.door.z + 1.0, true, 16)
        if ok then w.window = win end
    end
    walkTo(ped, w.window or to)
    walkers[#walkers + 1] = w
end

-- what a customer does inside, picked fresh every time they settle somewhere
local function browseActivity(c)
    local me = PlayerPedId()
    local roll = math.random()
    ClearPedTasks(c.ped)
    if c.buddy and DoesEntityExist(c.buddy.ped) and c.buddy.state == 'seated' and roll < 0.6 then
        -- friend is under the needle: watch and film it
        TaskTurnPedToFaceEntity(c.ped, c.buddy.ped, 1500)
        Wait(0)
        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_MOBILE_FILM_SHOCKING', 0, true)
        if math.random() < 0.4 then say(c.ped, 'GENERIC_HOWS_IT_GOING') end
    elseif c.buddy and DoesEntityExist(c.buddy.ped) and c.buddy.state == 'looking' and roll < 0.5 then
        -- chat with their friend
        TaskTurnPedToFaceEntity(c.ped, c.buddy.ped, 2000)
        TaskLookAtEntity(c.ped, c.buddy.ped, 8000, 2048, 3)
        say(c.ped, 'CHAT_STATE')
    elseif roll < 0.55 then
        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_WINDOW_SHOP_BROWSE', 0, true)  -- studying the flash on the wall
    elseif roll < 0.75 then
        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_STAND_MOBILE', 0, true)       -- texting / showing a design on the phone
    elseif roll < 0.88 then
        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_TOURIST_MOBILE', 0, true)     -- snapping a photo of a design
    else
        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
    end
end

-- everyone runs if you pull a gun or start swinging in here
local function panic(me)
    fled = true
    for _, list in ipairs({ customers, walkers }) do
        for _, x in ipairs(list) do
            if DoesEntityExist(x.ped) then
                ClearPedTasksImmediately(x.ped)
                say(x.ped, 'GENERIC_FRIGHTENED_HIGH')
                TaskSmartFleePed(x.ped, me, 150.0, -1, false, false)
                x.state, x.untilT = 'fleeing', GetGameTimer() + 20000
            end
        end
    end
    print('[gmc_myclub] shop panicked')
end

local function threatened(me)
    local nearShop = #(GetEntityCoords(me) - CU.door) < 30.0
    if not nearShop then return false end
    if IsPedShooting(me) or (IsPlayerFreeAiming(PlayerId()) and IsPedArmed(me, 4)) then return true end
    for _, list in ipairs({ customers, walkers }) do
        for _, x in ipairs(list) do
            if DoesEntityExist(x.ped) and HasEntityBeenDamagedByEntity(x.ped, me, true) then return true end
        end
    end
    return false
end

CreateThread(function()
    local nextRoll, nextWalker, lastLook = 0, 0, 0
    while true do
        Wait(500)
        local me = PlayerPedId()
        local open = patchPed and DoesEntityExist(patchPed) and shopsOpen()
        local dist = #(GetEntityCoords(me) - P.coords.xyz)
        if not open or dist > 90.0 then
            if #customers > 0 or #walkers > 0 then clearCustomers() end
            fled = false
        else
            local now = GetGameTimer()
            if not fled and threatened(me) then panic(me) end
            if fled then
                -- nobody comes back until things calm down and you've left
                if dist > 60.0 then fled = false end
            else
                if now >= nextRoll then
                    nextRoll = now + CU.checkEvery * 1000
                    if #customers < CU.max and math.random() < CU.chance then sendCustomer() end
                end
                if now >= nextWalker then
                    nextWalker = now + math.random(6000, 12000)
                    if #walkers < CU.passersby then sendWalker() end
                end
            end

            -- customers
            for i = #customers, 1, -1 do
                local c = customers[i]
                local pos = DoesEntityExist(c.ped) and GetEntityCoords(c.ped)
                if not pos then
                    table.remove(customers, i)
                elseif c.state == 'fleeing' or c.state == 'gone' then
                    if now > c.untilT and unseen(pos) then delPed(c.ped) table.remove(customers, i) end
                elseif c.state == 'leaving' then
                    if #(pos - CU.door) < 1.5 or now > c.untilT then
                        -- out the door and off down the street
                        c.state, c.untilT = 'gone', now + 15000
                        walkTo(c.ped, c.away or (CU.door + vector3(0.0, -25.0, 0.0)))
                    end
                elseif c.state == 'coming' then
                    if #(pos - CU.door) < 2.0 then
                        say(c.ped, 'GENERIC_HI')
                        if patchPed and math.random() < 0.6 then TaskLookAtEntity(patchPed, c.ped, 2500, 2048, 3) end
                        if c.role == 'client' then
                            c.state, c.untilT = 'to_chair', now + 15000
                            walkTo(c.ped, CU.chair.xyz, true)
                        else
                            c.spot = CU.browse[math.random(#CU.browse)]
                            c.state, c.untilT = 'walking', now + 15000
                            walkTo(c.ped, c.spot, true)
                        end
                    elseif now > c.untilT then
                        -- never made it (blocked?): give up quietly
                        if unseen(pos) then delPed(c.ped) table.remove(customers, i) else leave(c) end
                    end
                elseif c.role == 'client' then
                    if c.state == 'to_chair' and (now > c.untilT or #(pos - CU.chair.xyz) < 1.0) then
                        c.state = 'seated'
                        c.inkLeft = math.random(CU.tattooSeconds[1], CU.tattooSeconds[2]) * 1000
                        ClearPedTasks(c.ped)
                        SetEntityHeading(c.ped, CU.chair.w)
                        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
                    elseif c.state == 'seated' and c.done then
                        -- check out the new ink, show it off, then go
                        c.state, c.untilT = 'admiring', now + 7000
                        ClearPedTasks(c.ped)
                        say(c.ped, 'GENERIC_THANKS')
                        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_TOURIST_MOBILE', 0, true)
                    elseif c.state == 'admiring' and now > c.untilT then
                        leave(c)
                        if c.buddy and DoesEntityExist(c.buddy.ped) and c.buddy.state ~= 'leaving' then leave(c.buddy) end
                    end
                else -- browsing
                    if c.state == 'walking' and (now > c.untilT or #(pos - c.spot) < 1.0) then
                        c.state = 'looking'
                        c.untilT = now + math.random(10000, 20000)
                        browseActivity(c)
                    elseif c.state == 'looking' then
                        -- notice you when you get in their space
                        if #(pos - GetEntityCoords(me)) < 2.0 and now > lastLook then
                            lastLook = now + 8000
                            TaskLookAtEntity(c.ped, me, 3000, 2048, 3)
                            if math.random() < 0.3 then say(c.ped, 'GENERIC_HI') end
                        end
                        if now > c.untilT then
                            local buddyBusy = c.buddy and DoesEntityExist(c.buddy.ped) and c.buddy.role == 'client' and c.buddy.state ~= 'leaving'
                            if buddyBusy then
                                c.untilT = now + math.random(10000, 20000)
                                browseActivity(c)
                            elseif now > c.leaveAt then
                                if not chairTaken() and math.random() < 0.4 then
                                    -- found one they like
                                    c.role, c.state, c.untilT = 'client', 'to_chair', now + 15000
                                    walkTo(c.ped, CU.chair.xyz, true)
                                else
                                    leave(c)
                                end
                            else
                                c.spot = CU.browse[math.random(#CU.browse)]
                                c.state, c.untilT = 'walking', now + 15000
                                walkTo(c.ped, c.spot, true)
                            end
                        end
                    end
                end
            end

            -- passers-by
            for i = #walkers, 1, -1 do
                local w = walkers[i]
                local pos = DoesEntityExist(w.ped) and GetEntityCoords(w.ped)
                if not pos then
                    table.remove(walkers, i)
                elseif w.state == 'window' then
                    if now > w.untilT then w.state = 'walking' walkTo(w.ped, w.to) end
                elseif w.state == 'walking' and w.window and #(pos - w.window) < 1.5 then
                    w.window = nil
                    w.state, w.untilT = 'window', now + math.random(4000, 9000)
                    ClearPedTasks(w.ped)
                    TaskTurnPedToFaceCoord(w.ped, P.coords.x, P.coords.y, P.coords.z, 1000)
                    TaskStartScenarioInPlace(w.ped, 'WORLD_HUMAN_WINDOW_SHOP_BROWSE', 0, true)
                elseif (#(pos - w.to) < 3.0 or now > w.untilT or w.state == 'fleeing') and unseen(pos) then
                    delPed(w.ped)
                    table.remove(walkers, i)
                elseif #(pos - w.to) < 3.0 and w.state == 'walking' then
                    -- reached the end while you're watching: keep strolling
                    w.to = streetSpot(pos) or w.to
                    walkTo(w.ped, w.to)
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearCustomers() end
end)
-- His day: walk around the shop for a bit, then do a job (smoke, clipboard,
-- phone, coffee), repeat. Says hi when you come in but keeps working; only
-- stops and turns to you when you actually talk to him. Stays near his spot.
CreateThread(function()
    local mode, nextSwitch, idleIndex, greeted = nil, 0, 0, false
    local home = P.coords.xyz
    while true do
        Wait(500)
        local ped = patchPed
        if ped and DoesEntityExist(ped) then
            local me = PlayerPedId()
            local d = #(GetEntityCoords(me) - GetEntityCoords(ped))
            local client = seatedClient()
            if talking then
                if mode ~= 'customer' then
                    mode = 'customer'
                    ClearPedTasks(ped)
                    TaskTurnPedToFaceEntity(ped, me, -1)
                end
            elseif mode == 'tattoo' then
                -- inking a customer: count down, then they pay and go
                if not client then
                    mode, nextSwitch = nil, 0
                else
                    client.inkLeft = client.inkLeft - 500
                    if client.inkLeft <= 0 then
                        client.done = true
                        print('[gmc_myclub] Patch Maker: tattoo finished')
                        mode, nextSwitch = nil, 0
                        ClearPedTasks(ped)
                    end
                end
            elseif mode == 'to_chair' then
                if not client then mode, nextSwitch = nil, 0
                elseif GetGameTimer() >= nextSwitch or #(GetEntityCoords(ped) - CU.artist.xyz) < 0.8 then
                    mode = 'tattoo'
                    ClearPedTasks(ped)
                    SetEntityHeading(ped, CU.artist.w)
                    TaskStartScenarioInPlace(ped, 'PROP_HUMAN_PARKING_METER', 0, true) -- bent over, hands working
                    -- customer holds still while the needle is going
                    client.interrupted = false
                    ClearPedTasks(client.ped)
                    SetEntityHeading(client.ped, CU.chair.w)
                    print(('[gmc_myclub] Patch Maker: inking a customer (%ds)'):format(math.floor(client.inkLeft / 1000)))
                end
            else
                if mode == 'customer' then mode, nextSwitch = nil, 0 end
                if client and mode ~= 'return' then
                    -- someone's waiting in the chair: drop what he's doing
                    mode, nextSwitch = 'to_chair', GetGameTimer() + 6000
                    ClearPedTasks(ped)
                    TaskGoStraightToCoord(ped, CU.artist.x, CU.artist.y, CU.artist.z, 1.0, 6000, CU.artist.w, 0.3)
                end
                if d < 5.0 and not greeted then
                    greeted = true
                    TaskLookAtEntity(ped, me, 4000, 2048, 3)
                    PlayAmbientSpeech1(ped, 'GENERIC_HI', 'SPEECH_PARAMS_FORCE')
                elseif d > 12.0 and greeted then
                    greeted = false
                end
                if mode == 'to_chair' then
                    -- on his way to the customer (handled above next tick)
                elseif d < 4.5 and not IsPedInAnyVehicle(me, false) then
                    -- (2026-12-06, user: "I can't talk to the Patch Maker") you walked up: he stops
                    -- what he's doing and waits on you, so he's there when you press A
                    if mode ~= 'waiting' then
                        mode = 'waiting'
                        ClearPedTasks(ped)
                        TaskTurnPedToFaceEntity(ped, me, -1)
                    end
                    nextSwitch = GetGameTimer() + 4000
                elseif #(GetEntityCoords(ped) - home) > 6.0 and mode ~= 'return' then
                    -- wandered off: walk back to his spot
                    mode = 'return'
                    ClearPedTasks(ped)
                    TaskGoStraightToCoord(ped, home.x, home.y, home.z, 1.0, 8000, P.coords.w, 0.5)
                    nextSwitch = GetGameTimer() + 8000
                elseif GetGameTimer() >= nextSwitch then
                    ClearPedTasks(ped)
                    if mode == 'work' then
                        mode = 'walk'
                        -- walk to a spot near his work area (plain walk; area-wander
                        -- was ruled out after a game crash right after one started)
                        local ang = math.random() * 2.0 * math.pi
                        local r = 1.0 + math.random() * 1.5
                        local to = vector3(home.x + math.cos(ang) * r, home.y + math.sin(ang) * r, home.z)
                        TaskGoStraightToCoord(ped, to.x, to.y, to.z, 1.0, 6000, math.random(0, 359) + 0.0, 0.5)
                        nextSwitch = GetGameTimer() + math.random(6000, 9000)
                    else
                        mode = 'work'
                        idleIndex = idleIndex % #P.idle + 1
                        TaskStartScenarioInPlace(ped, P.idle[idleIndex], 0, true)
                        nextSwitch = GetGameTimer() + math.random(18000, 28000)
                    end
                    print(('[gmc_myclub] Patch Maker: %s%s'):format(mode, mode == 'work' and (' ' .. P.idle[idleIndex]) or ''))
                end
            end
        else
            mode, nextSwitch, greeted = nil, 0, false
        end
    end
end)

-- Vest fitting: flip through torso pieces (D-pad Left/Right, LB/RB jump 10),
-- A takes it, B puts your old top back. Saved to your character's clothes.
local function drawLine(text, y, scale)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextColour(255, 255, 255, 255)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.5, y)
end

local function getSkin()
    local p = promise.new()
    TriggerEvent('skinchanger:getSkin', function(skin) p:resolve(skin) end)
    return Citizen.Await(p)
end

-- One piece of clothing in the fitting: which ped component, which skinchanger
-- keys save it, and where to start browsing.
local PIECES = {
    { name = 'Vest',                 comp = 11, key = 'torso_1', tex = 'torso_2', start = function(sex) return Config.Vest.start[sex] end },
    { name = 'Shirt under the vest', comp = 8,  key = 'tshirt_1', tex = 'tshirt_2', hint = 'X changes the color - pick a plain black T-shirt',
      start = function(sex) return Config.Vest.shirt[sex] end, startTex = function(sex) return Config.Vest.shirtTex[sex] end },
    { name = 'Arms',                 comp = 3,  key = 'arms', tex = 'arms_2', start = function(sex) return Config.Vest.arms[sex] end,
      hint = 'Pick the one where your arms show and fit the shirt sleeves' },
}

-- Browse one piece. Returns drawable, texture - or nil if cancelled.
local function browsePiece(ped, piece, sex, step, steps, title)
    local comp = piece.comp
    local count = GetNumberOfPedDrawableVariations(ped, comp)
    local d = GetPedDrawableVariation(ped, comp)
    local tx = GetPedTextureVariation(ped, comp)
    if piece.fresh then
        d = math.min(piece.start(sex) or 0, math.max(count - 1, 0))
        tx = piece.startTex and piece.startTex(sex) or 0
    end
    local function show()
        local nt = GetNumberOfPedTextureVariations(ped, comp, d)
        if tx >= nt then tx = 0 end
        SetPedComponentVariation(ped, comp, d, tx, 2)
    end
    show()
    local keys = { 172, 173, 174, 175, 176, 177, 203, 205, 206, 22, 27, 37, 44, 51, 24, 25, 140, 141, 142, 143 }
    Wait(200)
    while true do
        for _, k in ipairs(keys) do DisableControlAction(0, k, true) end
        DrawRect(0.5, 0.855, 0.52, 0.13, 0, 0, 0, 190)
        drawLine(('%s  -  step %d of %d: %s'):format(title, step, steps, piece.name), 0.8, 0.5)
        drawLine(('#%d of %d   color %d of %d'):format(d, count - 1, tx + 1, GetNumberOfPedTextureVariations(ped, comp, d)), 0.835, 0.4)
        drawLine((piece.hint and (piece.hint .. '~n~') or '') .. 'D-pad Left/Right: next   LB/RB: jump 10   X: next color   A: OK   B: back', 0.865, 0.34)
        if IsDisabledControlJustPressed(0, 175) then d = (d + 1) % count tx = 0 show()
        elseif IsDisabledControlJustPressed(0, 174) then d = (d - 1) % count tx = 0 show()
        elseif IsDisabledControlJustPressed(0, 206) then d = (d + 10) % count tx = 0 show()
        elseif IsDisabledControlJustPressed(0, 205) then d = (d - 10) % count tx = 0 show()
        elseif IsDisabledControlJustPressed(0, 203) then
            tx = (tx + 1) % math.max(GetNumberOfPedTextureVariations(ped, comp, d), 1) show()
        elseif IsDisabledControlJustPressed(0, 176) then return d, tx
        elseif IsDisabledControlJustPressed(0, 177) then return nil end
        Wait(0)
    end
end

-- Vest fitting: takes off the tie / bow tie, then vest -> T-shirt under it -> arms.
-- A = OK (next step), B = back a step (B on the first step cancels everything).
local function fitVest(title, refit)
    local ped = PlayerPedId()
    local skin = getSkin() or {}
    local sex = (skin.sex == 1) and 1 or 0
    local before = {}
    for _, c in ipairs({ 3, 7, 8, 11 }) do before[c] = { GetPedDrawableVariation(ped, c), GetPedTextureVariation(ped, c) } end
    -- ties, bow ties and chains (neck slot) come off under a cut
    SetPedComponentVariation(ped, 7, 0, 0, 2)
    local picked, i = {}, 1
    for n, p in ipairs(PIECES) do p.fresh = not (refit and n == 1) end -- refit: start from the vest you wear
    while i >= 1 and i <= #PIECES do
        local d, tx = browsePiece(ped, PIECES[i], sex, i, #PIECES, title)
        if d then
            picked[i] = { d, tx }
            PIECES[i].fresh = false
            i = i + 1
        else
            i = i - 1
            if i >= 1 then PIECES[i].fresh = false end
        end
    end
    if i < 1 then
        for c, v in pairs(before) do SetPedComponentVariation(ped, c, v[1], v[2], 2) end
        return false
    end
    for n, p in ipairs(PIECES) do
        TriggerEvent('skinchanger:change', p.key, picked[n][1])
        TriggerEvent('skinchanger:change', p.tex, picked[n][2])
    end
    TriggerEvent('skinchanger:change', 'chain_1', 0)
    TriggerEvent('skinchanger:change', 'chain_2', 0)
    local newSkin = getSkin()
    if newSkin then TriggerServerEvent('esx_skin:save', newSkin) end
    PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    print(('[gmc_myclub] fitted: vest %d/%d shirt %d/%d arms %d/%d'):format(picked[1][1], picked[1][2], picked[2][1], picked[2][2], picked[3][1], picked[3][2]))
    return true
end

-- Put on a set of clothes (skinchanger keys) and save them to the character.
local function wearOutfit(o)
    for k, v in pairs(o) do TriggerEvent('skinchanger:change', k, v) end
    Wait(300)
    local skin = getSkin()
    if skin then TriggerServerEvent('esx_skin:save', skin) end
end

-- Put on your own club's cut (torso 158 colour 1, painted by gmc_patches) over a black tee.
local function wearClubCut()
    local skin = getSkin() or {}
    local d, t = 158, 1
    if GetResourceState('gmc_patches') == 'started' then d, t = exports.gmc_patches:OwnCutDrawable() end
    local o = { torso_1 = d, torso_2 = t, chain_1 = 0, chain_2 = 0 }
    local starter = Config.StarterOutfit[skin.sex == 1 and 1 or 0]
    if starter then o.tshirt_1, o.tshirt_2, o.arms, o.arms_2 = starter.tshirt_1, starter.tshirt_2, starter.arms, starter.arms_2 end
    wearOutfit(o)
end

local function prospect()
    local sure = GMC.choose('Prospect for a club?', {
        { label = 'Yes - give me a blank vest', value = 'yes', description = 'You go knock on the five clubs\' doors as a prospect.' },
        { label = 'No, not yet', value = 'no' },
    })
    if sure ~= 'yes' then return end
    local ok, msg = lib.callback.await('gmc_myclub:blankVest', false)
    if not ok then lib.alertDialog({ header = 'Patch Maker', content = ('"%s"'):format(msg or 'Not now.'), centered = true }) return end
    local starter = Config.StarterOutfit[(getSkin() or {}).sex == 1 and 1 or 0]
    lib.alertDialog({
        header = 'Patch Maker',
        content = '"A prospect, huh? Here - a blank vest. No patches, no colors. Nobody owns you yet."\n\n'
            .. '"Five clubs ride in this city. Their clubhouses are on your map. Wear this and go introduce yourself on their party night. '
            .. 'Some will laugh at you. One might take you in."'
            .. (starter and '\n\nYou put on the vest over a black tee. Want a different blank vest later? Any **clothing store** sells them.'
                or '\n\nTry it on - pick the one that fits.'),
        centered = true,
    })
    if starter then
        wearOutfit(starter)
    elseif not fitVest('Blank vest') then
        GMC.notify('Patch Maker', 'It\'s yours. Come back any time to try it on.', 'inform')
    end
    TriggerEvent('gmc_story:refresh', 'vest')
end

local function foundClub()
    local colors, patches = {}, {}
    for i, c in ipairs(Config.Colors) do colors[#colors + 1] = { value = i, label = c.label } end
    for i, p in ipairs(Config.Patches) do patches[#patches + 1] = { value = i, label = p } end
    local input = lib.inputDialog(('Start your own club ($%d)'):format(Config.FoundingCost), {
        { type = 'input', label = 'Club name', description = 'Make it your own: 3-30 letters', required = true, min = 3, max = 30 },
        { type = 'select', label = 'Center patch', description = 'The big patch on the back of every member\'s vest', options = patches, default = 1, required = true },
        { type = 'select', label = 'Club color', options = colors, default = 1, required = true },
    })
    if not input then return end
    local name, patch, colorIdx = input[1], input[2], input[3]
    local ok, msg = lib.callback.await('gmc_myclub:found', false, name, colorIdx, patch, false)
    if not ok and msg == 'leave' then
        local cur = GetResourceState('gmc_club') == 'started' and exports.gmc_club:Me() or nil
        local cn = cur and cur.clubName or 'your club'
        local a = lib.alertDialog({
            header = ('Leave %s?'):format(cn),
            content = ('You\'re riding with %s right now. Starting your own club means taking off their patch for good. %s won\'t forget it.'):format(cn, cur and cur.leader or 'Their president'),
            centered = true, cancel = true, labels = { confirm = 'Start my own club', cancel = ('Stay with %s'):format(cn) },
        })
        if a ~= 'confirm' then return end
        ok, msg = lib.callback.await('gmc_myclub:found', false, name, colorIdx, patch, true)
    end
    if ok then
        GMC.notify('Patch Maker', ('Here are your colors: the %s center patch. %s is born, and you\'re the President. Ask people on the street to join (walk up and press X), and some will come to you. D-pad Up > My own club to run it.'):format(Config.Patches[patch] or '', name), 'success', 15000)
        Wait(500)
        wearClubCut()
        GMC.notify('Patch Maker', ('"There. %s on the top rocker, the %s in the middle. Wear it proud."'):format(name, Config.Patches[patch] or ''), 'inform', 10000)
        TriggerEvent('gmc_story:refresh', 'own')
    else
        -- he says it to your face, on screen until you press A (a corner notice was easy to miss)
        lib.alertDialog({ header = 'Patch Maker - no club today', content = ('"%s"\n\nNothing was charged.'):format(msg or 'Not now.'), centered = true })
    end
end

local function tattooOption()
    if GetResourceState('gmc_tattoo') ~= 'started' then return nil end
    return { label = 'Get a tattoo', value = 'tattoo', description = 'Biker, classic and beach designs. See it on you before you pay.' }
end

local function openTattoos() exports.gmc_tattoo:OpenShop() end

local function talkToPatchMakerMenu()
    if club then
        local opts = { { label = 'Put on my club cut', value = 'cut', description = ('%s with the %s center patch'):format(club.name, club.patch or '') },
            { label = 'Refit my vest', value = 'fit' } }
        opts[#opts + 1] = tattooOption()
        opts[#opts + 1] = { label = 'Never mind', value = 'bye' }
        local c = GMC.choose(('Patch Maker - %s'):format(club.name), opts,
            ('"The %s patch is looking good on you, President."'):format(club.patch or ''))
        if c == 'cut' then wearClubCut()
        elseif c == 'fit' then fitVest(('%s cut'):format(club.name), true) elseif c == 'tattoo' then openTattoos() end
        return
    end
    local opts = {
        { label = 'I want to join a club (blank vest)', value = 'join', description = 'Free. Wear it to the clubhouses on their party nights.' },
        { label = ('Start my own club ($%d)'):format(Config.FoundingCost), value = 'own', description = 'Pick a name, a center patch and colors. You need your own registered bike.' },
    }
    opts[#opts + 1] = { label = 'Fix my vest and shirt', value = 'fit', description = 'Try the vest, the shirt under it and the arms again. Free.' }
    opts[#opts + 1] = tattooOption()
    opts[#opts + 1] = { label = 'Just looking', value = 'bye' }
    local c = GMC.choose('Patch Maker', opts, '"Join a club, start your own - or get some ink?"')
    if c == 'join' then prospect() elseif c == 'own' then foundClub() elseif c == 'tattoo' then openTattoos()
    elseif c == 'fit' then fitVest('Blank vest', true) end
end

local function talkToPatchMaker()
    talking = true
    local c = seatedClient()
    if c and DoesEntityExist(c.ped) then
        -- you're pulling him off a job: the customer has to wait
        c.interrupted = true
        ClearPedTasks(c.ped)
        TaskStartScenarioInPlace(c.ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
        PlayAmbientSpeech1(c.ped, 'GENERIC_CURSE_MED', 'SPEECH_PARAMS_FORCE')
        GMC.notify('Patch Maker', 'He sets the needle down. "Don\'t move, I\'ll be right back." He turns to you. "Make it quick, I got a customer."', 'inform')
        Wait(1200)
    end
    talkToPatchMakerMenu()
    talking = false
    if c and not c.done then
        GMC.notify('Patch Maker', '"Alright, where were we..." He goes back to work.', 'inform')
    end
end

-- Riders (members riding with you) -------------------------------------------

local GROUP = `GMC_MYCLUB`
AddRelationshipGroup('GMC_MYCLUB')
SetRelationshipBetweenGroups(0, GROUP, `PLAYER`)
SetRelationshipBetweenGroups(0, `PLAYER`, GROUP)

local function removeRider(r)
    GMC.removeBlip(r.blip)
    if DoesEntityExist(r.ped) then DeleteEntity(r.ped) end
    if r.bike and DoesEntityExist(r.bike) then DeleteEntity(r.bike) end
end

local function dismissRiders()
    for _, r in ipairs(riders) do removeRider(r) end
    riders = {}
end

-- a member's own look, from his id (the same face whenever he rides in), in the club cut
function dressInColors(ped, seed)
    local n = tonumber(seed) or 1
    local function r(a, b, k) return a + ((n * 7919 + k * 104729) % (b - a + 1)) end
    SetPedDefaultComponentVariation(ped)
    SetPedHeadBlendData(ped, r(0, 20, 1), r(0, 20, 2), 0, r(0, 20, 3), r(0, 20, 4), 0, r(30, 90, 5) / 100, r(20, 80, 6) / 100, 0.0, false)
    SetPedComponentVariation(ped, 2, r(0, 20, 7), 0, 2)          -- hair
    SetPedHairColor(ped, r(0, 20, 8), 0)
    SetPedHeadOverlay(ped, 1, r(0, 18, 9), 1.0) SetPedHeadOverlayColor(ped, 1, 1, r(0, 20, 8), 0) -- beard
    SetPedComponentVariation(ped, 3, 15, 0, 2)                    -- bare arms (as the player wears the cut)
    SetPedComponentVariation(ped, 8, 15, 0, 2)                    -- no undershirt
    SetPedComponentVariation(ped, 11, 158, 1, 2)                  -- the club cut
    SetPedComponentVariation(ped, 4, 4, 0, 2)                     -- jeans
    SetPedComponentVariation(ped, 6, 24, 0, 2)                    -- boots
end
exports('DressInColors', function(ped, seed) dressInColors(ped, seed) end)

local function callRiders(list)
    dismissRiders()
    local me = PlayerPedId()
    local base = GetEntityCoords(me)
    for i, m in ipairs(list) do
        if i > Config.MaxRiders then break end
        local spot = GMC.randomRoadSpot(base, 60.0, 140.0)
        local bikeModel = Config.RiderBikes[math.random(#Config.RiderBikes)]
        local bike = GMC.spawnVehicleOnRoad(bikeModel, spot)
        -- (2026-12-06, user: "the next time I see them or I call them from my phone they need to
        -- have my colors on") every member rides in wearing the club's cut (torso 158/1, which
        -- gmc_patches paints with the club's name and center patch), same face every time
        local model = `mp_m_freemode_01`
        if bike and GMC.loadModel(model) then
            SetVehicleColours(bike, color().bike, color().bike)
            local ped = CreatePedInsideVehicle(bike, 4, model, -1, true, false)
            SetModelAsNoLongerNeeded(model)
            dressInColors(ped, m.id or i)
            SetEntityAsMissionEntity(ped, true, true)
            SetPedRelationshipGroupHash(ped, GROUP)
            SetPedHelmet(ped, false)
            GiveWeaponToPed(ped, `WEAPON_PISTOL`, 120, false, false)
            SetPedCombatAttributes(ped, 46, true) -- always fight
            SetPedCombatAbility(ped, 2)
            SetPedKeepTask(ped, true)
            SetBlockingOfNonTemporaryEvents(ped, false)
            local blip = AddBlipForEntity(ped)
            SetBlipSprite(blip, 348)
            SetBlipColour(blip, color().blip)
            SetBlipScale(blip, 0.7)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(m.nickname)
            EndTextCommandSetBlipName(blip)
            riders[#riders + 1] = { ped = ped, bike = bike, memberId = m.id, nickname = m.nickname, blip = blip, mode = nil }
        end
    end
    if #riders > 0 then
        GMC.notify(club.name, ('%d brothers are riding to you.'):format(#riders), 'success')
    end
end

-- keep riders with you: escort on the road, follow on foot
CreateThread(function()
    while true do
        Wait(1500)
        if #riders > 0 then
            local me = PlayerPedId()
            local myVeh = GetVehiclePedIsIn(me, false)
            for i = #riders, 1, -1 do
                local r = riders[i]
                if not DoesEntityExist(r.ped) or IsEntityDead(r.ped) then
                    GMC.notify(club.name, ('%s is down.'):format(r.nickname), 'error')
                    removeRider(r)
                    table.remove(riders, i)
                elseif not IsPedInCombat(r.ped, 0) then
                    local onBike = r.bike and DoesEntityExist(r.bike) and GetVehiclePedIsIn(r.ped, false) == r.bike
                    local dist = #(GetEntityCoords(me) - GetEntityCoords(r.ped))
                    if myVeh ~= 0 then
                        if onBike then
                            -- pack run, staggered (2026-12-06): two by two, left then right, the
                            -- highest ranks closest to you; they hold your speed (cruise or not)
                            if r.mode ~= 'escort' then
                                local side = (i % 2 == 1) and 3 or 4        -- escort mode: 3 = back-left, 4 = back-right
                                local row = math.ceil(i / 2)
                                TaskVehicleEscort(r.ped, r.bike, myVeh, side, 70.0, 786603, 3.5 + row * 5.0, 20, 15.0)
                                r.mode = 'escort'
                            end
                        elseif r.bike and DoesEntityExist(r.bike) and r.mode ~= 'mount' then
                            TaskEnterVehicle(r.ped, r.bike, 15000, -1, 2.0, 1, 0)
                            r.mode = 'mount'
                        end
                    else
                        if onBike and dist > 40.0 then
                            if r.mode ~= 'drive' then
                                local p = GetEntityCoords(me)
                                TaskVehicleDriveToCoordLongrange(r.ped, r.bike, p.x, p.y, p.z, 30.0, 786603, 15.0)
                                r.mode = 'drive'
                            end
                        elseif onBike then
                            if r.mode ~= 'dismount' then TaskLeaveVehicle(r.ped, r.bike, 0) r.mode = 'dismount' end
                        elseif r.mode ~= 'follow' or dist > 12.0 then
                            TaskFollowToOffsetOfEntity(r.ped, me, (i - 2) * 1.5, -2.0, 0.0, 2.0, -1, 2.5, true)
                            r.mode = 'follow'
                        end
                    end
                end
            end
        end
    end
end)

-- Club menu (/myclub) -------------------------------------------------------

local function memberMenu(m)
    local opts = {}
    for rank = 0, 4 do
        if rank ~= m.rank then
            opts[#opts + 1] = { title = ('Make %s'):format(Config.Ranks[rank]), icon = 'id-badge', onSelect = function()
                lib.callback.await('gmc_myclub:setRank', false, m.id, rank)
                GMC.notify(club.name, ('%s is now %s.'):format(m.nickname, Config.Ranks[rank]), 'success')
            end }
        end
    end
    opts[#opts + 1] = { title = 'Kick out of the club', icon = 'user-xmark', onSelect = function()
        lib.callback.await('gmc_myclub:setRank', false, m.id, -1)
        GMC.notify(club.name, ('%s is out.'):format(m.nickname), 'warning')
    end }
    lib.registerContext({ id = 'gmc_myclub_member', title = ('"%s" - %s'):format(m.nickname, Config.Ranks[m.rank]), menu = 'gmc_myclub_roster', options = opts })
    lib.showContext('gmc_myclub_member')
end

TRAIT_TEXT = {
    rider = { 'Rider', 'Lives to ride - keep the club riding together or he walks' },
    wild = { 'Wild', 'Here for the parties' },
    outlaw = { 'Outlaw', 'Wants to put in work - robberies, vans, scores' },
    hothead = { 'Hothead', 'Wants action - gets bored fast without a robbery' },
    loyal = { 'Loyal', 'Rides with you no matter what - just keep the club alive' },
}
local function rosterMenu()
    local opts = {}
    local sorted = {}
    for _, m in ipairs(club.members) do sorted[#sorted + 1] = m end
    table.sort(sorted, function(a, b) return a.rank > b.rank end)
    for _, m in ipairs(sorted) do
        local tr = TRAIT_TEXT[m.trait or 'loyal'] or TRAIT_TEXT.loyal
        opts[#opts + 1] = { title = ('%s - %s'):format(m.nickname, tr[1]), description = ('%s. %s'):format(Config.Ranks[m.rank], tr[2]), icon = 'user', arrow = true, onSelect = function() memberMenu(m) end }
    end
    if #opts == 0 then opts[1] = { title = 'No members yet. Walk up to people and press X to ask them.', disabled = true } end
    lib.registerContext({ id = 'gmc_myclub_roster', title = club.name .. ' - Roster', menu = 'gmc_myclub', options = opts })
    lib.showContext('gmc_myclub_roster')
end

local function openClubMenu()
    if not club then
        GMC.notify('Your club', 'You don\'t run a club. The Patch Maker in Vinewood (on your map) can set you up.', 'error')
        return
    end
    local function ago(d) if not d or not club.today then return 'never' end local n = club.today - d return n == 0 and 'today' or n == 1 and 'yesterday' or (n .. ' days ago') end
    local status
    if club.partyOk then status = 'You can throw parties (5+ members).'
    elseif club.recognized == false then status = ('Nobody takes you seriously - no parties until 5 members (you have %d).'):format(#club.members)
    elseif club.deadline and club.today and club.today < club.deadline and #club.members < 3 then status = ('%d game days left to reach 3 members. Parties need 5.'):format(club.deadline - club.today)
    else status = ('Parties need 5 members (you have %d).'):format(#club.members) end
    local last = club.last or {}
    local opts = {
        { title = status, description = ('Last party: %s. Last ride together: %s. Last robbery: %s. Members quit when the club sits still or isn\'t what they joined for.'):format(ago(last.party), ago(last.ride), ago(last.rob)), icon = 'info', disabled = true },
        { title = ('Roster (%d / %d)'):format(#club.members, Config.MaxMembers), icon = 'users', arrow = true, onSelect = rosterMenu },
        { title = club.mandatory and ('Mandatory: %s party'):format(club.mandatory.name) or 'Call a mandatory (another club\'s party)',
          description = club.mandatory and 'Every member will be there. Select to cancel it.' or 'All your members show up at that party with you. It counts as club activity.',
          icon = 'flag', onSelect = function()
            if club.mandatory then
                lib.callback.await('gmc_myclub:cancelMandatory', false)
                GMC.notify(club.name, 'Mandatory called off.', 'inform')
                return
            end
            if #club.members == 0 then GMC.notify(club.name, 'You have no members yet.', 'error') return end
            local ok, list = pcall(function() return exports.gmc_story:PartyClubs() end)
            if not ok or not list or #list == 0 then GMC.notify(club.name, 'No club is throwing a party tonight or tomorrow night.', 'error') return end
            local rows = {}
            for _, p in ipairs(list) do rows[#rows + 1] = { label = p.label, description = p.info, value = p } end
            local p = GMC.choose('Call a mandatory - whose party?', rows, 'Every member shows up there with you.')
            if not p then return end
            local ok2, msg = lib.callback.await('gmc_myclub:mandatory', false, p.id, p.name, p.pd)
            GMC.notify(club.name, msg, ok2 and 'success' or 'error', 10000)
        end },
        { title = 'Call brothers to ride with you', description = ('Up to %d at a time, highest ranks first'):format(Config.MaxRiders), icon = 'motorcycle', onSelect = function()
            if #club.members == 0 then GMC.notify(club.name, 'You have no members yet.', 'error') return end
            local list = {}
            for _, m in ipairs(club.members) do list[#list + 1] = m end
            table.sort(list, function(a, b) return a.rank > b.rank end)
            callRiders(list)
        end },
        { title = 'Send the riders home', icon = 'house', onSelect = function()
            dismissRiders()
            GMC.notify(club.name, 'They rode off.')
        end },
        { title = 'Disband the club', icon = 'skull', onSelect = function()
            local a = lib.alertDialog({ header = 'Disband ' .. club.name .. '?', content = 'Every member is gone and the name is dead. This can\'t be undone.', centered = true, cancel = true })
            if a == 'confirm' then
                dismissRiders()
                lib.callback.await('gmc_myclub:disband', false)
                GMC.notify('Your club', 'The club is no more.', 'warning')
            end
        end },
    }
    lib.registerContext({ id = 'gmc_myclub', title = ('%s (%s) - President'):format(club.name, club.patch or ''), options = opts })
    lib.showContext('gmc_myclub')
end

RegisterCommand('myclub', openClubMenu, false)

-- Recruiting (called by gmc_world when you talk to someone) -------------------

exports('HasClub', function() return club and club.name or false end)

exports('AskToJoin', function(ped)
    if not club then return end
    -- already rides? (on a bike right now, or a Lost-style biker)
    local veh = GetVehiclePedIsIn(ped, false)
    local rider = (veh ~= 0 and GetVehicleClass(veh) == 8) or GetPedRelationshipGroupHash(ped) == `AMBIENT_GANG_LOST`
    local ok, result = lib.callback.await('gmc_myclub:recruit', false, GetEntityModel(ped), rider)
    if not ok then GMC.notify(club.name, result, 'error') return end
    if result then
        GMC.notify(club.name, ('"Hell yeah, I\'m in. Let me go get my cut on." Welcome your new Prospect, "%s". Call him from your phone and he rides in wearing your colors.'):format(result), 'success', 12000)
        if veh ~= 0 then TaskVehicleDriveWander(ped, veh, 14.0, 786603) else TaskWanderStandard(ped, 10.0, 10) end
        SetPedAsNoLongerNeeded(ped)
    elseif rider then
        local rl = { '"I ride alone, man. Always have."', '"Patch? I\'ve been burned by clubs before. Not yet."', '"Let me see your guys ride first."', '"Maybe. Find me again sometime."' }
        GMC.notify(club.name, rl[math.random(#rl)], 'inform')
    else
        local lines = { '"I\'m a respectable citizen. No."', '"I got a job and a mortgage, man."', '"Bikers? Not my scene, man."', '"I got a family, I can\'t."', '"Never heard of you. Prove yourself first."', '"Maybe when your club is bigger."', '"No thanks."' }
        GMC.notify(club.name, lines[math.random(#lines)], 'inform')
    end
end)

-- Strangers who come to you asking to join -----------------------------------

local function pickStranger()
    local me = PlayerPedId()
    local p = GetEntityCoords(me)
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me and not IsPedAPlayer(ped) and IsPedHuman(ped) and not IsEntityDead(ped)
            and not IsPedInAnyVehicle(ped, false) and not IsEntityAMissionEntity(ped) then
            local t = GetPedType(ped)
            local d = #(p - GetEntityCoords(ped))
            if d > 8.0 and d < 35.0 and t ~= 6 and t ~= 27 and t ~= 29 and not GMC.crossesRoad(GetEntityCoords(ped), p) then return ped end
        end
    end
end

CreateThread(function()
    while true do
        Wait(60000)
        local me = PlayerPedId()
        if club and not approacher and not IsPedInAnyVehicle(me, false) and not IsEntityDead(me) then
            local ped = pickStranger()
            if ped and lib.callback.await('gmc_myclub:mayApproach', false) then
                approacher = ped
                SetEntityAsMissionEntity(ped, true, true)
                SetBlockingOfNonTemporaryEvents(ped, true)
                TaskGoToEntity(ped, me, -1, 1.5, 1.6, 1073741824, 0)
                GMC.notify(club.name, 'Someone is walking up to you...', 'inform')
                local t0 = GetGameTimer()
                while DoesEntityExist(ped) and not IsEntityDead(ped) and #(GetEntityCoords(ped) - GetEntityCoords(PlayerPedId())) > 2.5 and GetGameTimer() - t0 < 45000 do
                    Wait(500)
                end
                if DoesEntityExist(ped) and not IsEntityDead(ped) and GetGameTimer() - t0 < 45000 then
                    TaskTurnPedToFaceEntity(ped, PlayerPedId(), -1)
                    local a = lib.alertDialog({
                        header = 'A stranger',
                        content = ('"You\'re with %s, right? I\'ve seen you ride. I want in. Whatever it takes."'):format(club.name),
                        centered = true, cancel = true, labels = { confirm = 'Take him on as a Prospect', cancel = 'Not interested' },
                    })
                    if a == 'confirm' then
                        local ok, nick = lib.callback.await('gmc_myclub:acceptApproach', false, GetEntityModel(ped))
                        if ok then GMC.notify(club.name, ('New Prospect: "%s".'):format(nick), 'success') end
                    else
                        TriggerServerEvent('gmc_myclub:declineApproach')
                    end
                else
                    TriggerServerEvent('gmc_myclub:declineApproach')
                end
                if DoesEntityExist(ped) then
                    SetBlockingOfNonTemporaryEvents(ped, false)
                    TaskWanderStandard(ped, 10.0, 10)
                    SetPedAsNoLongerNeeded(ped)
                end
                approacher = nil
            end
        end
    end
end)

-- Prompt at the Patch Maker --------------------------------------------------

CreateThread(function()
    while true do
        local sleep = 500
        local prompt
        if patchPed and DoesEntityExist(patchPed) and not IsPedInAnyVehicle(PlayerPedId(), false)
            and #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(patchPed)) < 4.0 then
            prompt = '[G] Talk to the Patch Maker'
        end
        if prompt then
            sleep = 0
            GMC.prompt(prompt)
            if IsControlJustReleased(0, KEY) and not GMC.isMenuOpen() then GMC.prompt(nil) talkToPatchMaker() end
        else
            GMC.prompt(nil)
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    dismissRiders()
    if patchPed then DeleteEntity(patchPed) end
end)

-- Clothing set from the server console (gmcoutfit), saved to the character.
RegisterNetEvent('gmc_myclub:outfit', function(changes)
    for k, v in pairs(changes) do TriggerEvent('skinchanger:change', k, v) end
    Wait(300)
    local skin = getSkin()
    if skin then TriggerServerEvent('esx_skin:save', skin) end
    local ped = PlayerPedId()
    print(('[gmc_myclub] outfit now: torso %d/%d tshirt %d/%d arms %d/%d neck %d'):format(
        GetPedDrawableVariation(ped, 11), GetPedTextureVariation(ped, 11), GetPedDrawableVariation(ped, 8), GetPedTextureVariation(ped, 8),
        GetPedDrawableVariation(ped, 3), GetPedTextureVariation(ped, 3), GetPedDrawableVariation(ped, 7)))
end)

-- Console check (gmcmirror): a camera in front of you for a few seconds.
RegisterNetEvent('gmc_myclub:mirror', function(seconds)
    local ped = PlayerPedId()
    local p = GetOffsetFromEntityInWorldCoords(ped, 0.0, 2.2, 0.3)
    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', p.x, p.y, p.z, 0.0, 0.0, 0.0, 50.0, false, 0)
    PointCamAtEntity(cam, ped, 0.0, 0.0, 0.0, true)
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)
    Wait((seconds or 6) * 1000)
    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(cam, false)
end)

-- Clothing stores: blank vests ---------------------------------------------------
-- Only for prospects who already got their blank vest from the Patch Maker.
local VS = Config.VestShop

CreateThread(function()
    for _, c in ipairs(VS.stores) do
        local b = GMC.blip(c, 73, 0, 'Clothing store')
        SetBlipAsShortRange(b, true)
        SetBlipScale(b, 0.7)
    end
end)

local function vestShop()
    local skin = getSkin() or {}
    local sex = skin.sex == 1 and 1 or 0
    local list = VS.vests[sex]
    local starter = Config.StarterOutfit[sex]
    if not list or not starter then
        -- no checked vests for this character yet: free browse of tops
        if fitVest('Blank vest', true) then GMC.notify('Clothing store', 'Looking sharp.', 'success') end
        return
    end
    local ped = PlayerPedId()
    local before = {}
    for _, c in ipairs({ 3, 7, 8, 11 }) do before[c] = { GetPedDrawableVariation(ped, c), GetPedTextureVariation(ped, c) } end
    -- the same tee and arms under every vest
    SetPedComponentVariation(ped, 8, starter.tshirt_1, starter.tshirt_2, 2)
    SetPedComponentVariation(ped, 3, starter.arms, starter.arms_2, 2)
    SetPedComponentVariation(ped, 7, 0, 0, 2)
    local i, tx = 1, 0
    for n, v in ipairs(list) do if v.torso == before[11][1] then i, tx = n, before[11][2] end end
    local function show()
        local nt = GetNumberOfPedTextureVariations(ped, 11, list[i].torso)
        if tx >= nt then tx = 0 end
        SetPedComponentVariation(ped, 11, list[i].torso, tx, 2)
    end
    show()
    local keys = { 172, 173, 174, 175, 176, 177, 203, 205, 206, 22, 27, 37, 44, 51, 24, 25, 140, 141, 142, 143 }
    Wait(200)
    local bought = false
    while true do
        for _, k in ipairs(keys) do DisableControlAction(0, k, true) end
        local v = list[i]
        local wearing = v.torso == before[11][1] and tx == before[11][2]
        DrawRect(0.5, 0.855, 0.52, 0.11, 0, 0, 0, 190)
        drawLine(('Blank vests  -  %s  (%d of %d)'):format(v.label, i, #list), 0.808, 0.5)
        drawLine(('Color %d of %d   -   %s'):format(tx + 1, GetNumberOfPedTextureVariations(ped, 11, v.torso), wearing and 'YOU\'RE WEARING THIS' or ('$' .. VS.price)), 0.843, 0.4)
        drawLine('D-pad Left/Right: next vest   X: next color   A: buy   B: leave', 0.875, 0.34)
        if IsDisabledControlJustPressed(0, 175) then i = i % #list + 1 tx = 0 show()
        elseif IsDisabledControlJustPressed(0, 174) then i = (i - 2) % #list + 1 tx = 0 show()
        elseif IsDisabledControlJustPressed(0, 203) then
            tx = (tx + 1) % math.max(GetNumberOfPedTextureVariations(ped, 11, v.torso), 1) show()
        elseif IsDisabledControlJustPressed(0, 176) then
            if wearing then
                GMC.notify('Clothing store', 'You\'re already wearing that one.', 'inform')
            else
                local ok, msg = lib.callback.await('gmc_myclub:buyVest', false, i, tx)
                if ok then
                    local o = {}
                    for k, val in pairs(starter) do o[k] = val end
                    o.torso_1, o.torso_2 = v.torso, tx
                    wearOutfit(o)
                    PlaySoundFrontend(-1, 'PURCHASE', 'HUD_LIQUOR_STORE_SOUNDSET', true)
                    GMC.notify('Clothing store', ('%s - $%d. Wear it well, prospect.'):format(v.label, VS.price), 'success')
                    bought = true
                    break
                else
                    GMC.notify('Clothing store', msg or 'Not now.', 'error')
                end
            end
        elseif IsDisabledControlJustPressed(0, 177) then break end
        Wait(0)
    end
    if not bought then
        for c, val in pairs(before) do SetPedComponentVariation(ped, c, val[1], val[2], 2) end
    end
end

CreateThread(function()
    local allowedUntil, allowed = 0, false
    while true do
        local sleep = 500
        local pos = GetEntityCoords(PlayerPedId())
        local here = nil
        for _, c in ipairs(VS.stores) do
            if #(pos - c) < VS.radius then here = c break end
        end
        if here and not IsPedInAnyVehicle(PlayerPedId(), false) then
            sleep = 0
            if GetGameTimer() > allowedUntil then
                -- blank-vest prospects only (club presidents wear their own cut)
                local st = lib.callback.await('gmc_story:getState', false)
                allowed = st and st.hasVest and not st.ownClub or false
                allowedUntil = GetGameTimer() + 15000
            end
            if allowed then
                if not shopsOpen() then
                    GMC.prompt('Clothing store - closed (opens 06:00)')
                else
                    GMC.prompt('[G] Browse blank vests')
                    if IsControlJustReleased(0, KEY) and not GMC.isMenuOpen() then
                        GMC.prompt(nil)
                        vestShop()
                    end
                end
            end
        elseif allowedUntil > 0 then
            GMC.prompt(nil)
            allowedUntil = 0
        end
        Wait(sleep)
    end
end)

-- Console check (gmccam x y z heading seconds): look at a spot on the map from above.
RegisterNetEvent('gmc_myclub:cam', function(x, y, z, h, seconds, up)
    SetFocusPosAndVel(x, y, z, 0.0, 0.0, 0.0)
    local rad = math.rad(h)
    local cx, cy = x - math.sin(-rad) * (up and 2.0 or 14.0), y - math.cos(-rad) * (up and 2.0 or 14.0)
    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', cx, cy, z + (up or 7.0), 0.0, 0.0, 0.0, 60.0, false, 0)
    PointCamAtCoord(cam, x, y, z)
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)
    Wait((seconds or 5) * 1000)
    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(cam, false)
    ClearFocus()
end)

-- Console check (gmcprobe x y z): how far are walls/fences from a point, in 16 directions.
RegisterNetEvent('gmc_myclub:probe', function(x, y, z)
    for i = 0, 15 do
        local a = i * math.pi / 8
        local dx, dy = math.sin(a), math.cos(a)
        local h = StartShapeTestRay(x, y, z + 0.6, x + dx * 30.0, y + dy * 30.0, z + 0.6, 497, 0, 0)
        local ret, hit, pos = GetShapeTestResult(h)
        while ret == 1 do Wait(0) ret, hit, pos = GetShapeTestResult(h) end
        hit = (hit == true or hit == 1)
        if hit then
            print(('[probe] dir %5.1f deg (dx %.2f dy %.2f): hit at %.1f, %.1f (%.1f m)'):format(i * 22.5, dx, dy, pos.x, pos.y, #(vector2(pos.x, pos.y) - vector2(x, y))))
        else
            print(('[probe] dir %5.1f deg: nothing within 30 m'):format(i * 22.5))
        end
    end
end)

-- For the main menu: only show "My own club" if you founded one.
exports('HasClub', function() return club ~= nil and club ~= false end)

-- gmc_gangs: someone who just walked out of Bolingbroke
exports('AskExcon', function(ped)
    if not club then return nil end
    local ok, result = lib.callback.await('gmc_myclub:recruitExcon', false, GetEntityModel(ped))
    if not ok then GMC.notify(club.name, result, 'error') return nil end
    if result then
        GMC.notify(club.name, ('"Three years inside and nobody came for me. You did. I\'m in." Welcome your new Prospect, "%s".'):format(result), 'success', 10000)
        return true
    end
    GMC.notify(club.name, '"I just got out. I need a minute to breathe."', 'inform')
    return false
end)


-- CLUB LIFE (2026-12-06): riding around with your members counts as a club ride (once a game day)
CreateThread(function()
    local rodeMs, sentDay = 0, nil
    while true do
        Wait(2000)
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)
        local out = 0
        for _, r in ipairs(riders) do if r.ped and DoesEntityExist(r.ped) and IsPedInAnyVehicle(r.ped, false) then out = out + 1 end end
        if club and out >= 1 and veh ~= 0 and GetVehicleClass(veh) == 8 and GetEntitySpeed(veh) > 6.0 then
            rodeMs = rodeMs + 2000
            local t = GlobalState.gmcTime
            if rodeMs >= 120000 and t and sentDay ~= t.abs then
                sentDay = t.abs
                rodeMs = 0
                TriggerServerEvent('gmc_myclub:activity', 'ride')
                GMC.notify(club.name, 'Good ride. The brothers needed that.', 'success', 5000)
            end
        end
    end
end)


-- gmc_story asks: is a mandatory on for this club's party? -> the members to put there
exports('MandatoryFor', function(clubId, pd)
    if not club or not club.mandatory or club.mandatory.club ~= clubId or club.mandatory.pd ~= pd then return nil end
    return club.members, club.name
end)

-- gmc_places: your members hang out in a clubhouse you own
exports('Members', function() return club and club.members or nil, club and club.name or nil end)

-- CLUBHOUSE VOTE (2026-12-06): at a clubhouse that's for sale (phone > Real Estate), press A
-- to put it to the club. Unanimous = you can buy it.
local saleDoors, saleAt = {}, 0
local function nearSale()
    if not club then return nil end
    if GetGameTimer() - saleAt > 20000 then
        saleAt = GetGameTimer()
        local ok, list = pcall(function() return lib.callback.await('gmc_places:list', false) end)
        saleDoors = {}
        for _, p in ipairs(ok and list or {}) do
            if p.kind == 'clubhouse' and not p.taken and p.door then saleDoors[#saleDoors + 1] = p end
        end
    end
    local me = GetEntityCoords(PlayerPedId())
    for _, p in ipairs(saleDoors) do
        if #(me - vector3(p.door.x, p.door.y, p.door.z)) < 25.0 then return p end
    end
end
CreateThread(function()
    while true do
        local sleep = 2000
        if club and not GMC.isMenuOpen() then
            local p = nearSale()
            if p then
                sleep = 0
                BeginTextCommandDisplayHelp('STRING')
                AddTextComponentSubstringPlayerName(('%s - $%d. Press ~b~X~s~ / ~b~E~s~ to put it to a club vote.'):format(p.label, p.price or 0))
                EndTextCommandDisplayHelp(0, false, false, -1)
            end
        end
        Wait(sleep)
    end
end)
AddEventHandler('gmc_basics:interact', function()
    if not club or GMC.isMenuOpen() then return end
    local p = nearSale()
    if not p then return end
    CreateThread(function()
        GMC.notify(club.name, ('You call the club together: "%s. $%d. What do we think?"'):format(p.label, p.price or 0), 'inform', 6000)
        local ok, r = lib.callback.await('gmc_myclub:vote', false, p.id)
        if not ok then GMC.notify(club.name, r, 'error') return end
        local rows = {}
        for _, v in ipairs(r.votes) do
            rows[#rows + 1] = { label = ('%s  -  %s'):format(v.name, v.yes and 'YES' or 'NO'), value = 'none', description = v.why }
        end
        if r.unanimous then
            rows[#rows + 1] = { label = ('Buy it  ($%d from the bank)'):format(r.price or 0), value = 'buy', description = 'Unanimous. It\'s yours if you want it.' }
        else
            rows[#rows + 1] = { label = 'Ride on and look at another one', value = nil, description = 'Every vote that fails makes them a little less picky.' }
        end
        local v
        repeat
            v = GMC.choose(('Vote: %d of %d say yes%s'):format(r.yes, r.total, r.unanimous and ' - UNANIMOUS' or ''), rows)
        until v ~= 'none'
        if v == 'buy' then
            local bought, msg = lib.callback.await('gmc_places:buy', false, p.id)
            if bought then
                lib.callback.await('gmc_myclub:voteBought', false)
                GMC.notify(club.name, ('%s is the club\'s now. The brothers cheer.'):format(p.label), 'success', 10000)
                saleAt = 0
            else GMC.notify('Real Estate', msg or 'Could not buy it.', 'error') end
        end
    end)
end)
