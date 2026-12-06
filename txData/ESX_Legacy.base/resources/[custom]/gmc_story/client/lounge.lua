-- ===========================================================================
-- CLUBHOUSE LOUNGE (2026-12-05): every clubhouse gets a bar you can drink at, a pool
-- table you can shoot on (for money if you want), and tables with chairs to sit at.
-- Nothing is placed at a guessed spot: each piece looks for open floor near the
-- clubhouse's measured leader spot (indoors) or door (outdoors) - every square of its
-- footprint is ray-tested for flat, empty floor in the same room - and is skipped if
-- there's no room for it.
-- ===========================================================================
local A = Config.Arc1
local KEY = 51 -- E / A

local function prompt(text) GMC.prompt(text) end
local function note(title, text, kind) GMC.notify(title, text, kind or 'inform', 8000) end

-- ------------------------------------------------------------------ the pieces
local PIECES = {
    { id = 'bar',   w = 4.2, d = 3.4 },  -- counter, fridge behind it, stools in front, a bartender
    { id = 'pool',  w = 5.0, d = 4.0 },  -- the table plus room to walk round it with a cue
    { id = 'table', w = 3.0, d = 2.6 },  -- a table and four chairs
    { id = 'table', w = 3.0, d = 2.6 },
    { id = 'juke',  w = 1.4, d = 1.2 },
}

-- one ray straight down: the floor height here, or nil if something's in the way
local function floorAt(x, y, z, down)
    local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, z + 1.9, x, y, z - (down or 0.6), 1 + 2 + 16, PlayerPedId(), 7)
    local _, hit, pos = GetShapeTestResult(h)
    if hit == 1 or hit == true then return pos.z end
    return nil
end
local function clearLine(a, b)
    local h = StartExpensiveSynchronousShapeTestLosProbe(a.x, a.y, a.z, b.x, b.y, b.z, 1 + 2 + 16, PlayerPedId(), 7)
    local _, hit = GetShapeTestResult(h)
    return not (hit == 1 or hit == true)
end

-- is a w x d rectangle centred at c, turned to heading h, all flat empty floor?
local rays = 0
local function fits(c, h, w, d, floorZ)
    local r = math.rad(h)
    local fx, fy = -math.sin(r), math.cos(r)   -- forward
    local rx, ry = math.cos(r), math.sin(r)    -- right
    local cz = floorAt(c.x, c.y, floorZ)
    if not cz or math.abs(cz - floorZ) > 1.0 then return nil end
    for a = -w / 2, w / 2 + 0.01, 0.6 do
        for b = -d / 2, d / 2 + 0.01, 0.6 do
            local x, y = c.x + rx * a + fx * b, c.y + ry * a + fy * b
            local z = floorAt(x, y, cz)
            rays = rays + 1
            if rays % 150 == 0 then Wait(0) end
            if not z or math.abs(z - cz) > 0.12 then return nil end
        end
    end
    return cz
end

-- lay out the lounge around an anchor (vector4): returns { {id, x, y, z, h}, ... }
local function layout(anchor, avoid)
    local out, used = {}, {}
    for _, a in ipairs(avoid) do used[#used + 1] = { x = a.x, y = a.y, r = a.r } end
    local az = anchor.z
    -- the anchor spots are standing height (about 1 m up): find the floor under them
    local gz = floorAt(anchor.x, anchor.y, az - 0.9, 1.6)
    if gz then az = gz end
    local eye = vector3(anchor.x, anchor.y, az + 0.6)
    for _, pc in ipairs(PIECES) do
        local rad = math.sqrt(pc.w * pc.w + pc.d * pc.d) / 2
        local placed = false
        for ring = 4.5, 16.0, 1.5 do
            for step = 0, 17 do
                local ang = anchor.w + step * 20.0
                local x = anchor.x + math.cos(math.rad(ang)) * ring
                local y = anchor.y + math.sin(math.rad(ang)) * ring
                local free = true
                for _, u in ipairs(used) do
                    if #(vector2(x, y) - vector2(u.x, u.y)) < rad + u.r + 0.3 then free = false break end
                end
                if free and clearLine(eye, vector3(x, y, az + 0.6)) then
                    for _, hh in ipairs({ anchor.w, anchor.w + 90.0 }) do
                        local z = fits(vector3(x, y, az), hh, pc.w, pc.d, az)
                        if z then
                            out[#out + 1] = { id = pc.id, x = x, y = y, z = z, h = hh }
                            used[#used + 1] = { x = x, y = y, r = rad }
                            placed = true
                            break
                        end
                    end
                end
                if placed then break end
            end
            if placed then break end
        end
    end
    return out
end

-- ------------------------------------------------------------------ building it
local built = nil -- { key, ents = {}, spots = { bar = {...}, pool = {...}, seats = {...} } }

local function prop(model, x, y, z, h, ents)
    if not StoryAPI.loadModel(model, 5000) then return nil end
    local o = CreateObject(model, x, y, z, false, false, false)
    SetEntityHeading(o, h)
    PlaceObjectOnGroundProperly(o)
    FreezeEntityPosition(o, true)
    SetModelAsNoLongerNeeded(model)
    ents[#ents + 1] = o
    return o
end
local function off(p, a, b) -- a metres right, b metres forward of piece p
    local r = math.rad(p.h)
    return p.x + math.cos(r) * a - math.sin(r) * b, p.y + math.sin(r) * a + math.cos(r) * b
end
local function sitPed(ped, s)
    ClearPedTasksImmediately(ped)
    TaskStartScenarioAtPosition(ped, 'PROP_HUMAN_SEAT_CHAIR_MP_PLAYER', s.x, s.y, s.z + 0.5, s.h, -1, true, true)
end

local function build(i, key, anchor, avoid, party)
    local ents, spots = {}, { seats = {} }
    local plan = layout(anchor, avoid)
    local parts = {}
    for _, q in ipairs(plan) do parts[#parts + 1] = ('%s@%.1f,%.1f,%.2f h%.0f'):format(q.id, q.x, q.y, q.z, q.h) end
    print(('[gmclounge] %s: %d pieces placed: %s'):format(key, #plan, table.concat(parts, ' ')))
    for _, p in ipairs(plan) do
        if p.id == 'bar' then
            -- counter facing forward; the fridge and the bartender behind it, stools in front
            prop(`prop_ff_counter_02`, p.x, p.y, p.z, p.h, ents)
            local fx, fy = off(p, 0.0, -1.3)
            prop(`prop_bar_beerfridge_01`, fx, fy, p.z, p.h, ents)
            local tx, ty = off(p, 0.6, 0.0)
            local tap = prop(`prop_bar_pump_06`, tx, ty, p.z, p.h, ents)
            if tap then FreezeEntityPosition(tap, false) SetEntityCoords(tap, tx, ty, p.z + 1.0) FreezeEntityPosition(tap, true) end
            for k = -1, 1 do
                local sx, sy = off(p, k * 0.8, 1.0)
                prop(`prop_bar_stool_01`, sx, sy, p.z, p.h + 180.0, ents)
            end
            local bx, by = off(p, 0.0, -0.7)
            if StoryAPI.loadModel(A.women.model, 5000) then
                local bt = CreatePed(4, A.women.model, bx, by, p.z, p.h, false, true)
                SetPedRandomComponentVariation(bt, 0)
                SetEntityInvincible(bt, true)
                SetBlockingOfNonTemporaryEvents(bt, true)
                FreezeEntityPosition(bt, true)
                TaskStartScenarioInPlace(bt, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
                ents[#ents + 1] = bt
            end
            local cx, cy = off(p, 0.0, 1.1)
            spots.bar = vector3(cx, cy, p.z)
        elseif p.id == 'pool' then
            prop(`prop_pooltable_02`, p.x, p.y, p.z, p.h, ents)
            local cx, cy = off(p, 0.0, 2.0)
            spots.pool = vector4(cx, cy, p.z, p.h + 180.0)
            -- somebody's always running the table
            local mx, my = off(p, 1.4, -0.4)
            local m = StoryAPI.spawnBiker(i, mx, my, p.z, p.h - 90.0, nil, 90)
            if m then
                TaskStartScenarioInPlace(m, 'PROP_HUMAN_BUM_SHOPPING_CART', 0, true)
                ents[#ents + 1] = m
            end
        elseif p.id == 'table' then
            prop(`prop_table_03`, p.x, p.y, p.z, p.h, ents)
            local around = { { 0.0, 0.95, 180.0 }, { 0.0, -0.95, 0.0 }, { 1.25, 0.0, 90.0 }, { -1.25, 0.0, 270.0 } }
            for k, c in ipairs(around) do
                local sx, sy = off(p, c[1], c[2])
                prop(`bkr_prop_clubhouse_chair_01`, sx, sy, p.z, p.h + c[3], ents)
                local seat = { x = sx, y = sy, z = p.z, h = p.h + c[3] }
                -- a couple of members sitting, more on party night
                if k <= (party and 3 or 1) then
                    local m = StoryAPI.spawnBiker(i, sx, sy, p.z, seat.h, nil, 91 + k + #spots.seats)
                    if m then sitPed(m, seat) ents[#ents + 1] = m end
                else
                    spots.seats[#spots.seats + 1] = seat
                end
            end
        elseif p.id == 'juke' then
            prop(`bkr_prop_clubhouse_jukebox_01a`, p.x, p.y, p.z, p.h, ents)
        end
    end
    built = { key = key, ents = ents, spots = spots, club = i }
end

local function teardown()
    if not built then return end
    for _, e in ipairs(built.ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    built = nil
end

-- ------------------------------------------------------------------ the bar
local drunk = { level = 0, last = 0 }
local DRINKS = {
    { id = 'beer', label = 'Beer', price = 6, hit = 1, prop = `prop_amb_beer_bottle` },
    { id = 'whiskey', label = 'Whiskey, neat', price = 12, hit = 2, prop = `p_whiskey_bottle_s` },
    { id = 'shot', label = 'Shot of tequila', price = 10, hit = 2, prop = `prop_shot_glass` },
    { id = 'round', label = 'Buy a round for the house', price = 80, hit = 1, prop = `prop_amb_beer_bottle`,
      description = 'Everybody drinks on you. The club remembers who buys.' },
}
local function setDrunk()
    local me = PlayerPedId()
    if drunk.level >= 3 then
        RequestAnimSet('move_m@drunk@slightlydrunk')
        while not HasAnimSetLoaded('move_m@drunk@slightlydrunk') do Wait(0) end
        SetPedMovementClipset(me, drunk.level >= 6 and 'move_m@drunk@verydrunk' or 'move_m@drunk@slightlydrunk', 1.0)
        if drunk.level >= 6 then RequestAnimSet('move_m@drunk@verydrunk') end
        ShakeGameplayCam('DRUNK_SHAKE', math.min(2.0, drunk.level * 0.25))
        SetTimecycleModifier('Drunk')
        SetTimecycleModifierStrength(math.min(1.0, drunk.level * 0.12))
    else
        ResetPedMovementClipset(me, 1.0)
        StopGameplayCamShaking(true)
        ClearTimecycleModifier()
    end
end
-- it wears off: one drink every two minutes
CreateThread(function()
    while true do
        Wait(120000)
        if drunk.level > 0 then drunk.level = drunk.level - 1 setDrunk() end
    end
end)

local function drinkAnim(model)
    local me = PlayerPedId()
    if not StoryAPI.loadModel(model, 3000) then return end
    local p = GetEntityCoords(me)
    local o = CreateObject(model, p.x, p.y, p.z, true, true, false)
    AttachEntityToEntity(o, me, GetPedBoneIndex(me, 18905), 0.12, 0.008, 0.03, 240.0, -60.0, 0.0, true, true, false, true, 1, true)
    RequestAnimDict('mp_player_intdrink')
    while not HasAnimDictLoaded('mp_player_intdrink') do Wait(0) end
    TaskPlayAnim(me, 'mp_player_intdrink', 'loop_bottle', 8.0, -8.0, 4000, 49, 0, false, false, false)
    Wait(4000)
    DeleteEntity(o)
    SetModelAsNoLongerNeeded(model)
end

local function bar(i)
    local c = A.clubs[i]
    local opts = {}
    for _, d in ipairs(DRINKS) do
        opts[#opts + 1] = { label = ('%s - $%d'):format(d.label, d.price), value = d, description = d.description }
    end
    local d = GMC.choose(('The bar - %s'):format(c.club), opts, ({ '"What\'ll it be?"', '"Cash only, sugar."', '"You look like you need one."' })[math.random(3)])
    if not d then return end
    local ok, msg = lib.callback.await('gmc_story:drink', false, c.id, d.id)
    if not ok then note(c.club, msg or 'Not now.', 'error') return end
    drinkAnim(d.prop)
    drunk.level = drunk.level + d.hit
    -- a drink takes the edge off
    local me = PlayerPedId()
    SetEntityHealth(me, math.min(GetEntityMaxHealth(me), GetEntityHealth(me) + 5))
    if drunk.level >= 9 then
        note(c.club, 'The room spins... and the floor comes up to meet you.', 'error')
        SetPedToRagdoll(me, 12000, 12000, 0, false, false, false)
        drunk.level = 6
    elseif msg then
        note(c.club, msg, 'success')
    end
    setDrunk()
end

-- ------------------------------------------------------------------ pool
local function drawText(x, y, scale, text)
    SetTextFont(4) SetTextScale(0.0, scale) SetTextColour(255, 255, 255, 255) SetTextCentre(true)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(text) EndTextCommandDisplayText(x, y)
end
-- one shot: stop the marker in the green. Returns true if you sink it.
local function shoot(status)
    local zone = 0.08 + math.random() * 0.06
    local zc = 0.2 + math.random() * 0.6
    local t0 = GetGameTimer()
    local speed = 0.0011 + math.random() * 0.0006
    while true do
        DisableControlAction(0, 24, true) DisableControlAction(0, 25, true)
        local t = (GetGameTimer() - t0) * speed
        local pos = (math.sin(t) + 1) / 2
        DrawRect(0.5, 0.86, 0.32, 0.03, 20, 20, 20, 210)
        DrawRect(0.34 + zc * 0.32, 0.86, zone * 0.32, 0.03, 60, 190, 80, 230)
        DrawRect(0.34 + pos * 0.32, 0.86, 0.004, 0.045, 255, 255, 255, 255)
        drawText(0.5, 0.80, 0.45, status)
        drawText(0.5, 0.89, 0.35, 'A / Enter: take the shot - stop it in the green')
        if IsControlJustPressed(0, 201) or IsControlJustPressed(0, 191) then
            return math.abs(pos - zc) <= zone / 2
        end
        Wait(0)
    end
end

local function pool(i, spot)
    local c = A.clubs[i]
    local bet = GMC.choose('Shoot pool - $5 a rack', {
        { label = 'Just a game ($5 table)', value = 0 },
        { label = 'For $50 (+ $5 table)', value = 50 },
        { label = 'For $200 (+ $5 table)', value = 200 },
    }, '"Five bucks a rack. Eight ball, call your pocket."')
    if bet == nil then return end
    -- it costs money to play (user 2026-12-06): $5 a rack, plus the bet
    local ok, msg = lib.callback.await('gmc_story:poolBet', false, c.id, bet)
    if not ok then note(c.club, msg or 'Not now.', 'error') return end
    local me = PlayerPedId()
    SetEntityCoords(me, spot.x, spot.y, spot.z + 0.95, false, false, false, false)
    SetEntityHeading(me, spot.w)
    local cue = nil
    if StoryAPI.loadModel(`prop_pool_cue`, 3000) then
        cue = CreateObject(`prop_pool_cue`, spot.x, spot.y, spot.z, true, true, false)
        AttachEntityToEntity(cue, me, GetPedBoneIndex(me, 57005), 0.1, 0.0, 0.0, 0.0, 90.0, 0.0, true, true, false, true, 1, true)
    end
    TaskStartScenarioInPlace(me, 'PROP_HUMAN_BUM_SHOPPING_CART', 0, true)
    local mine, theirs, need = 0, 0, 8 -- seven of yours and the eight
    local yourTurn = math.random() < 0.5
    note(c.club, yourTurn and 'You break.' or 'He breaks.', 'inform')
    while mine < need and theirs < need do
        if yourTurn then
            -- the drink in you makes the green smaller
            local status = ('You %d - %d Him   (%s)'):format(mine, theirs, mine == need - 1 and 'the eight ball' or 'your shot')
            if drunk.level >= 3 and math.random() < 0.15 * drunk.level / 3 then
                shoot(status) note(c.club, 'You scratch. Too many drinks.', 'error') yourTurn = false
            elseif shoot(status) then
                mine = mine + 1
                PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
            else
                yourTurn = false
            end
        else
            Wait(1500)
            if math.random() < 0.55 then theirs = theirs + 1 else yourTurn = true end
        end
    end
    ClearPedTasks(me)
    if cue then DeleteEntity(cue) end
    local won = mine >= need
    if bet > 0 then
        local _, msg = lib.callback.await('gmc_story:poolSettle', false, won)
        note(c.club, msg, won and 'success' or 'error')
    else
        note(c.club, won and '"Lucky shot. Run it back."' or '"Pay attention, Prospect. That\'s how it\'s done."', won and 'success' or 'inform')
    end
end

-- ------------------------------------------------------------------ sitting
local sitting = false
local function sit(s)
    sitting = true
    sitPed(PlayerPedId(), s)
    note('Clubhouse', 'Press E / A again to get up.', 'inform')
end

-- ------------------------------------------------------------------ the loop
CreateThread(function()
    while not StoryAPI do Wait(500) end
    local shown = nil
    while true do
        local sleep = 1000
        local me = PlayerPedId()
        local p = GetEntityCoords(me)
        local inside = StoryAPI.insideClub()
        local want, anchor, avoid = nil, nil, {}
        local t = StoryAPI.now()
        if inside then
            local c = A.clubs[inside]
            local L = A.interiors[c.inside].leader
            local E = A.interiors[c.inside].entry
            want, anchor = 'in' .. c.inside .. ':' .. inside, L
            avoid = { { x = L.x, y = L.y, r = 4.0 }, { x = E.x, y = E.y, r = 3.0 } }
            if A.interiors[c.inside].bikes then
                for _, b in ipairs(A.interiors[c.inside].bikes) do avoid[#avoid + 1] = { x = b.x, y = b.y, r = 1.6 } end
            end
        else
            -- (2026-12-06) no bar, pool table or tables out in the open any more: the user found them
            -- sitting in the bushes of a parking lot. Lounges are only built inside a clubhouse.
            for i, c in ipairs({}) do
                if not c.inside and #(p - c.coords.xyz) < 70.0 then
                    want, anchor = 'out' .. i, c.coords
                    avoid = { { x = c.coords.x, y = c.coords.y, r = 5.0 } }
                    inside = i
                end
            end
        end
        local party = t and inside and IsPartyNight(A.clubs[inside], t) or false
        if want then want = want .. (party and ':party' or '') end
        if (built and built.key ~= want) then teardown() end
        if want and not built then
            Wait(1500) -- let the room's collision load
            build(inside, want, anchor, avoid, party)
        end
        local promptText, act = nil, nil
        if built and not IsPedInAnyVehicle(me, false) and not GMC.isMenuOpen() and not AtClubExit then
            sleep = 0
            local s = built.spots
            if sitting then
                promptText, act = '[E] Get up', function() sitting = false ClearPedTasks(me) end
            elseif s.bar and #(p - s.bar) < 1.6 then
                promptText, act = '[E] Buy a drink', function() bar(built.club) end
            elseif s.pool and #(p - s.pool.xyz) < 2.5 then
                promptText, act = '[E] Shoot pool', function() pool(built.club, s.pool) end
            else
                for _, seat in ipairs(s.seats) do
                    if #(p - vector3(seat.x, seat.y, seat.z)) < 1.3 then
                        promptText, act = '[E] Sit down', function() sit(seat) end
                        break
                    end
                end
            end
        end
        if promptText then
            if shown ~= promptText then prompt(promptText) shown = promptText end
            if IsControlJustReleased(0, KEY) then prompt(nil) shown = nil act() end
        elseif shown then prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    teardown()
    if drunk.level > 0 then StopGameplayCamShaking(true) ClearTimecycleModifier() end
end)
