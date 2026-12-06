-- Shoot hoops (2026-12-06). On a court: Interact (A) grabs a ball. Walk anywhere with it;
-- near a hoop Interact lines up a shot - stop the marker in the green with A / Enter.
-- The closer you are, the bigger the green. Pick the ball back up where it lands.
-- A court regular hangs around every court: talk to him for H-O-R-S-E, 21 or 1-on-1,
-- for fun or for $50 / $200 (like the pool table).
local KEY = 51 -- Interact (gmc_basics maps it to the rebindable "Interact" button)
local BALL = `prop_bskball_01`
local ball = nil         -- the ball object
local holding = false
local flying = false
local game = nil         -- the game being played, if any
local stats = { made = 0, shots = 0, points = 0, streak = 0 }

local function courtAt(p)
    for _, c in ipairs(Config.Courts) do
        if #(vector2(p.x, p.y) - vector2(c.centre.x, c.centre.y)) < c.radius and math.abs(p.z - c.centre.z) < 4.0 then return c end
    end
end

local function nearestHoop(c, p)
    local best, bd
    for _, h in ipairs(c.hoops) do
        local d = #(vector2(p.x, p.y) - vector2(h.x, h.y))
        if not bd or d < bd then best, bd = h, d end
    end
    return best, bd
end

local function flatDist(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function drawText(x, y, scale, text)
    SetTextFont(4) SetTextScale(0.0, scale) SetTextColour(255, 255, 255, 255) SetTextCentre(true)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(text) EndTextCommandDisplayText(x, y)
end

local function dropBall()
    if ball and DoesEntityExist(ball) then DeleteEntity(ball) end
    ball, holding, flying = nil, false, false
end

-- put the ball in somebody's right hand (the player by default)
local function giveBall(ped)
    ped = ped or PlayerPedId()
    if not (ball and DoesEntityExist(ball)) then
        if not GMC.loadModel(BALL) then return end
        local p = GetEntityCoords(ped)
        ball = CreateObject(BALL, p.x, p.y, p.z, false, false, false)
        SetModelAsNoLongerNeeded(BALL)
    end
    DetachEntity(ball, true, false)
    FreezeEntityPosition(ball, false)
    AttachEntityToEntity(ball, ped, GetPedBoneIndex(ped, 28422), 0.12, 0.02, -0.02, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    holding = (ped == PlayerPedId())
end

-- the timing bar: true if stopped in the green (and whether it was dead centre)
local function meter(zone, speed, status, help)
    local zc = 0.25 + math.random() * 0.5
    local t0 = GetGameTimer()
    while true do
        DisableControlAction(0, 24, true) DisableControlAction(0, 25, true)
        DisableControlAction(0, 30, true) DisableControlAction(0, 31, true)
        DisableControlAction(0, 21, true) DisableControlAction(0, 22, true)
        local t = (GetGameTimer() - t0) * speed
        local pos = (math.sin(t) + 1) / 2
        DrawRect(0.5, 0.86, 0.32, 0.03, 20, 20, 20, 210)
        DrawRect(0.34 + zc * 0.32, 0.86, zone * 0.32, 0.03, 60, 190, 80, 230)
        DrawRect(0.34 + pos * 0.32, 0.86, 0.004, 0.045, 255, 255, 255, 255)
        drawText(0.5, 0.80, 0.45, status)
        drawText(0.5, 0.89, 0.35, help or 'A: let it go - stop it in the green.  B: hold it')
        -- the A press that started the shot is not the one that takes it
        if GetGameTimer() - t0 > 350 and (IsControlJustPressed(0, 201) or IsControlJustPressed(0, 191)) then
            local off = math.abs(pos - zc)
            return off <= zone / 2, off <= zone / 6
        end
        if IsControlJustPressed(0, 202) or IsControlJustPressed(0, 194) then return nil end
        Wait(0)
    end
end

-- fly the ball from the hand to `target` on an arc, then let physics take it
local function flight(from, target, apex, secs, make)
    flying = true
    DetachEntity(ball, true, false)
    SetEntityCollision(ball, false, false)
    FreezeEntityPosition(ball, true)
    local t0 = GetGameTimer()
    while true do
        local t = math.min(1.0, (GetGameTimer() - t0) / (secs * 1000))
        local x = from.x + (target.x - from.x) * t
        local y = from.y + (target.y - from.y) * t
        local z = from.z + (target.z - from.z) * t + 4.0 * apex * t * (1.0 - t)
        SetEntityCoordsNoOffset(ball, x, y, z, false, false, false)
        if t >= 1.0 then break end
        Wait(0)
    end
    if make then -- through the net
        local t1 = GetGameTimer()
        while GetGameTimer() - t1 < 300 do
            local k = (GetGameTimer() - t1) / 300
            SetEntityCoordsNoOffset(ball, target.x, target.y, target.z - 0.55 * k, false, false, false)
            Wait(0)
        end
    end
    FreezeEntityPosition(ball, false)
    SetEntityCollision(ball, true, true)
    ActivatePhysics(ball)
    local away = vector3(from.x - target.x, from.y - target.y, 0.0)
    local len = #away
    if len > 0.01 then away = away / len end
    if make then
        SetEntityVelocity(ball, away.x * 0.8, away.y * 0.8, -1.5)
    else -- off the rim
        local side = (math.random() - 0.5) * 2.0
        SetEntityVelocity(ball, away.x * 2.2 + away.y * side, away.y * 2.2 - away.x * side, 2.2)
    end
    flying = false
end

-- somebody (holding the ball) puts it up; make decides where it goes
local function release(ped, rim, dist, make)
    local p = GetEntityCoords(ped)
    SetEntityHeading(ped, GetHeadingFromVector_2d(rim.x - p.x, rim.y - p.y))
    if GMC.loadAnimDict('weapons@projectile@') then
        TaskPlayAnim(ped, 'weapons@projectile@', 'throw_h_fb_stand', 8.0, -8.0, 1400, 48, 0, false, false, false)
        Wait(520)
    end
    holding = false
    local from = GetEntityCoords(ball)
    local target = rim
    if not make then -- clank: hits the front or a side of the rim
        local a = math.random() * math.pi * 2
        target = vector3(rim.x + math.cos(a) * 0.32, rim.y + math.sin(a) * 0.32, rim.z + 0.05)
    end
    local apex = math.max(0.6, rim.z - from.z) + 0.9 + dist * 0.07
    flight(from, target, apex, 0.75 + dist * 0.06, make)
end

-- the player's shot. contest (0..1) shrinks the green. Returns made, swish (nil = held it)
local function playerShot(rim, dist, status, contest)
    local ped = PlayerPedId()
    local p = GetEntityCoords(ped)
    SetEntityHeading(ped, GetHeadingFromVector_2d(rim.x - p.x, rim.y - p.y))
    local zone = math.max(0.05, 0.24 - dist * 0.017)
    if dist < 2.0 then zone = 0.30 end
    zone = zone * (1.0 - (contest or 0.0))
    local speed = 0.0016 + dist * 0.00012
    local make, swish = meter(math.max(0.04, zone), speed, status)
    if make == nil then return nil end
    release(ped, rim, dist, make)
    if make then PlaySoundFrontend(-1, 'CHECKPOINT_PERFECT', 'HUD_MINI_GAME_SOUNDSET', true) end
    return make, swish
end

local function shootAround(rim, dist)
    local three = dist >= Config.ThreePoint
    local status = ('%s from %.0f m  |  %d of %d  |  %d pts'):format(three and 'Three' or 'Jumper', dist, stats.made, stats.shots, stats.points)
    if dist < 2.0 then status = ('Lay-up  |  %d of %d  |  %d pts'):format(stats.made, stats.shots, stats.points) end
    local make, swish = playerShot(rim, dist, status)
    if make == nil then return end
    stats.shots = stats.shots + 1
    if make then
        local pts = three and 3 or 2
        stats.made, stats.points, stats.streak = stats.made + 1, stats.points + pts, stats.streak + 1
        local call = swish and 'Swish!' or 'Bucket!'
        if three then call = swish and 'Splash! Nothing but net from downtown.' or 'Three ball - good!' end
        if stats.streak == 3 then call = call .. ' You\'re heating up.' elseif stats.streak >= 5 then call = call .. ' ON FIRE.' end
        GMC.notify('Court', ('%s +%d  (%d of %d, %d pts)'):format(call, pts, stats.made, stats.shots, stats.points), 'success', 3500)
    else
        stats.streak = 0
        GMC.notify('Court', ('Clank. Off the rim.  (%d of %d, %d pts)'):format(stats.made, stats.shots, stats.points), 'inform', 3000)
    end
end

-- ===========================================================================
-- THE COURT REGULAR: a local who's always out there shooting around
-- ===========================================================================
local REG_MODELS = { `a_m_y_stbla_01`, `a_m_y_stbla_02`, `a_m_y_soucent_02`, `a_m_y_beach_01`, `a_m_y_mexthug_01`, `a_m_y_stwhi_01` }
local REG_NAMES = { 'Dre', 'Big Tone', 'Lil Mike', 'Hector', 'Jamal', 'Kev', 'Ricky', 'Smitty', 'Junior', 'Bones' }
local regular = nil -- { ped, name, skill, court }

local function trashTalk(kind)
    local lines = {
        make = { '"Cash."', '"Too easy."', '"You see that? Count it."', '"Get that weak stuff outta here."' },
        miss = { '"Rim was crooked."', '"Ah, front iron."', '"That one\'s on the wind."' },
        youMake = { '"Lucky."', '"Okay, okay. I see you."', '"Don\'t get used to it."' },
        youMiss = { '"Brick!"', '"You shoot like you ride - all over the place."', '"Air ball city."' },
    }
    local l = lines[kind]
    return l[math.random(#l)]
end

local function spawnRegular(court)
    local m = REG_MODELS[math.random(#REG_MODELS)]
    if not GMC.loadModel(m) then return end
    -- he stands near the court centre, on the court floor
    local a = math.random() * math.pi * 2
    local x, y = court.centre.x + math.cos(a) * 3.0, court.centre.y + math.sin(a) * 3.0
    local ped = CreatePed(4, m, x, y, court.centre.z, math.random(0, 359) + 0.0, false, true)
    SetModelAsNoLongerNeeded(m)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, true)
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_HANG_OUT_STREET', 0, true)
    regular = { ped = ped, name = REG_NAMES[math.random(#REG_NAMES)], skill = 0.40 + math.random() * 0.25, court = court }
end

local function regularAlive() return regular and DoesEntityExist(regular.ped) and not IsPedDeadOrDying(regular.ped, true) end

-- his shot: chance from distance and his skill; contest from the player's defence
local function npcShot(rim, dist, contest)
    local ped = regular.ped
    giveBall(ped)
    Wait(400)
    local chance = regular.skill * (1.15 - dist / 12.0) - (contest or 0.0)
    chance = math.max(0.08, math.min(0.85, chance))
    local make = math.random() < chance
    release(ped, rim, dist, make)
    return make
end

-- walk somebody to a spot (players get told where; the regular just goes)
local function walkTo(ped, spot, timeoutMs)
    ClearPedTasks(ped)
    TaskGoStraightToCoord(ped, spot.x, spot.y, spot.z, 1.2, timeoutMs or 8000, 0.0, 0.3)
    local t = GetGameTimer()
    while GetGameTimer() - t < (timeoutMs or 8000) and flatDist(GetEntityCoords(ped), spot) > 0.7 do Wait(100) end
end

-- a spot on the court `dist` from the rim, out toward the court
local function spotFor(court, rim, dist)
    local dx, dy = court.centre.x - rim.x, court.centre.y - rim.y
    local l = math.sqrt(dx * dx + dy * dy)
    dx, dy = dx / l, dy / l
    for _ = 1, 12 do
        local a = math.rad(math.random(-65, 65))
        local cx, cy = dx * math.cos(a) - dy * math.sin(a), dx * math.sin(a) + dy * math.cos(a)
        local s = vector3(rim.x + cx * dist, rim.y + cy * dist, court.centre.z)
        if flatDist(s, court.centre) < court.radius - 2.0 then return s end
    end
    return vector3(rim.x + dx * dist, rim.y + dy * dist, court.centre.z)
end

-- ===========================================================================
-- GAMES
-- ===========================================================================
local function board(lines)
    DrawRect(0.5, 0.075, 0.34, 0.075, 10, 10, 12, 200)
    drawText(0.5, 0.045, 0.42, lines[1])
    drawText(0.5, 0.078, 0.36, lines[2] or '')
end

-- keeps the scoreboard up while a game runs
CreateThread(function()
    while true do
        if game and game.board then board(game.board) Wait(0) else Wait(250) end
    end
end)

-- the player's turn: walk wherever (or to `mustAt`), press Interact to shoot. Returns made, dist
local function playerTurn(court, rim, label, mustAt, contest)
    giveBall(PlayerPedId())
    local shown = nil
    while true do
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        if not courtAt(p) or IsEntityDead(ped) then return 'quit' end
        local d = flatDist(p, rim)
        local prompt
        if mustAt and flatDist(p, mustAt) > 1.2 then
            prompt = 'Get to his spot (the ring) to shoot'
            DrawMarker(25, mustAt.x, mustAt.y, mustAt.z + 0.03, 0, 0, 0, 0, 0, 0, 1.6, 1.6, 1.0, 255, 200, 60, 160, false, false, 2, false, nil, nil, false)
        elseif d > Config.MaxShot then
            prompt = 'Get closer to the hoop'
        else
            prompt = ('[E] %s (%.0f m%s)'):format(label, d, d >= Config.ThreePoint and ', three' or '')
            if IsControlJustReleased(0, KEY) then
                GMC.prompt(nil)
                local make = playerShot(rim, d, label, contest)
                if make ~= nil then return make, d end
                giveBall(PlayerPedId())
            end
        end
        if mustAt and flatDist(p, mustAt) <= 1.2 then
            DrawMarker(25, mustAt.x, mustAt.y, mustAt.z + 0.03, 0, 0, 0, 0, 0, 0, 1.6, 1.6, 1.0, 80, 200, 80, 160, false, false, 2, false, nil, nil, false)
        end
        DisableControlAction(0, 24, true) DisableControlAction(0, 140, true) DisableControlAction(0, 141, true) DisableControlAction(0, 142, true)
        if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
        Wait(0)
    end
end

local function settle(won, betAmt, name)
    if betAmt > 0 then
        local _, msg = lib.callback.await('gmc_hoops:settle', false, won)
        GMC.notify('Court', msg or '', won and 'success' or 'error', 9000)
    else
        GMC.notify('Court', won and ('%s: "Run it back. I wasn\'t warmed up."'):format(name) or ('%s: "Anytime you want another lesson."'):format(name), won and 'success' or 'inform', 7000)
    end
end

-- H-O-R-S-E: make it and he has to match from your spot; miss the match, take a letter.
local function horse(court, rim, betAmt)
    local WORD = 'HORSE'
    local me, him = 0, 0
    local leader = 'me'
    local name = regular.name
    local function upd(msg) game.board = { ('H-O-R-S-E vs %s%s'):format(name, betAmt > 0 and (' - $' .. betAmt) or ''), ('You: %s   %s: %s   %s'):format(WORD:sub(1, me) .. ('_'):rep(5 - me), name, WORD:sub(1, him) .. ('_'):rep(5 - him), msg or '') } end
    while me < 5 and him < 5 do
        if leader == 'me' then
            upd('your shot - pick your spot')
            local made, d = playerTurn(court, rim, 'Set the shot')
            if made == 'quit' then return 'quit' end
            local spot = GetEntityCoords(PlayerPedId())
            if made then
                GMC.notify('Court', ('Good. %s has to match it from there.'):format(name), 'inform', 3500)
                Wait(1500)
                walkTo(regular.ped, vector3(spot.x, spot.y, court.centre.z))
                local m2 = npcShot(rim, d)
                if not m2 then him = him + 1 GMC.notify('Court', ('%s misses - he takes an %s. %s'):format(name, WORD:sub(him, him), trashTalk('miss')), 'success', 4000)
                else GMC.notify('Court', ('%s matches it. %s'):format(name, trashTalk('make')), 'inform', 3500) end
            else
                leader = 'him'
                GMC.notify('Court', ('Missed - %s takes control. %s'):format(name, trashTalk('youMiss')), 'inform', 3500)
            end
        else
            local d = 2.0 + math.random() * 6.0
            local spot = spotFor(court, rim, d)
            upd(('%s picks a spot'):format(name))
            walkTo(regular.ped, spot)
            local made = npcShot(rim, flatDist(GetEntityCoords(regular.ped), rim))
            Wait(800)
            if made then
                GMC.notify('Court', ('%s hits it. %s Match it from his spot.'):format(name, trashTalk('make')), 'inform', 4000)
                upd('match his shot from the ring')
                local m2 = playerTurn(court, rim, 'Match it', spot)
                if m2 == 'quit' then return 'quit' end
                if not m2 then me = me + 1 GMC.notify('Court', ('You miss - you get an %s. %s'):format(WORD:sub(me, me), trashTalk('youMiss')), 'error', 4000)
                else GMC.notify('Court', ('Matched. %s'):format(trashTalk('youMake')), 'success', 3500) end
            else
                leader = 'me'
                GMC.notify('Court', ('%s misses. Your shot. %s'):format(name, trashTalk('miss')), 'success', 3500)
            end
        end
        Wait(1200)
    end
    upd(me >= 5 and 'you spelled it' or 'he spelled it')
    return him >= 5
end

-- 21: take turns, 2s and 3s (6 m+), first to exactly 21. Go over and you drop back to 13.
local function twentyOne(court, rim, betAmt)
    local me, him = 0, 0
    local name = regular.name
    local function upd(msg) game.board = { ('21 vs %s%s'):format(name, betAmt > 0 and (' - $' .. betAmt) or ''), ('You %d   %s %d   %s'):format(me, name, him, msg or '') } end
    local function add(score, pts)
        score = score + pts
        if score > 21 then return 13, true end
        return score, false
    end
    while me < 21 and him < 21 do
        upd('your shot')
        local made, d = playerTurn(court, rim, 'Shoot')
        if made == 'quit' then return 'quit' end
        if made then
            local bust
            me, bust = add(me, d >= Config.ThreePoint and 3 or 2)
            GMC.notify('Court', bust and 'Too many - you go back to 13.' or ('Good. You have %d.'):format(me), bust and 'error' or 'success', 3000)
        end
        if me == 21 then break end
        Wait(1200)
        upd(('%s shoots'):format(name))
        -- he plays the numbers: needs 2 or 3?
        local need = 21 - him
        local d = (need == 3 or (need > 4 and math.random() < 0.35)) and (Config.ThreePoint + 0.5 + math.random()) or (2.0 + math.random() * 3.5)
        walkTo(regular.ped, spotFor(court, rim, d))
        local dd = flatDist(GetEntityCoords(regular.ped), rim)
        local m2 = npcShot(rim, dd)
        if m2 then
            local bust
            him, bust = add(him, dd >= Config.ThreePoint and 3 or 2)
            GMC.notify('Court', bust and ('%s goes over - back to 13.'):format(name) or ('%s hits. He has %d. %s'):format(name, him, trashTalk('make')), bust and 'success' or 'inform', 3000)
        else
            GMC.notify('Court', ('%s misses. %s'):format(name, trashTalk('miss')), 'success', 2500)
        end
        Wait(1200)
    end
    upd(me == 21 and 'you hit 21' or 'he hit 21')
    return me == 21
end

-- 1-on-1 to 11, 1s and 2s (6 m+), possessions alternate. He guards you; you guard him.
local function oneOnOne(court, rim, betAmt)
    local me, him = 0, 0
    local name = regular.name
    local function upd(msg) game.board = { ('1-on-1 to 11 vs %s%s'):format(name, betAmt > 0 and (' - $' .. betAmt) or ''), ('You %d   %s %d   %s'):format(me, name, him, msg or '') } end
    local myBall = true
    while me < 11 and him < 11 do
        if myBall then
            upd('your ball')
            local move = GMC.choose(('Your ball (%d - %d)'):format(me, him), {
                { label = 'Drive to the rim (1)', value = 'drive', description = 'Close and easy - if you get past him.' },
                { label = 'Pull-up jumper (1)', value = 'pull', description = 'Mid-range, a hand in your face.' },
                { label = 'Step back from deep (2)', value = 'deep', description = 'Worth 2. Hard.' },
                { label = 'Quit the game', value = 'quit' },
            })
            if move == 'quit' or move == nil then return 'quit' end
            local d = move == 'drive' and 1.6 or move == 'pull' and 4.5 or (Config.ThreePoint + 0.6)
            local spot = spotFor(court, rim, d)
            giveBall(PlayerPedId())
            walkTo(PlayerPedId(), spot, 6000)
            -- he closes out on you
            local p = GetEntityCoords(PlayerPedId())
            local k = 0.8 / math.max(0.8, flatDist(p, rim))
            walkTo(regular.ped, vector3(p.x + (rim.x - p.x) * k, p.y + (rim.y - p.y) * k, court.centre.z), 2500)
            local contest = (move == 'drive') and (regular.skill * 0.6) or (regular.skill * 0.45)
            local made = playerShot(rim, flatDist(p, rim), 'He\'s on you - get it off', contest)
            if made == nil then made = false end
            if made then me = me + (move == 'deep' and 2 or 1) GMC.notify('Court', ('Bucket. %s'):format(trashTalk('youMake')), 'success', 2500)
            else GMC.notify('Court', ('No good. %s'):format(trashTalk('youMiss')), 'inform', 2500) end
        else
            upd(('%s\'s ball - guard him'):format(name))
            local r = math.random()
            local d = r < 0.4 and 1.6 or r < 0.8 and 4.5 or (Config.ThreePoint + 0.6)
            local spot = spotFor(court, rim, d)
            walkTo(regular.ped, spot, 6000)
            -- you get a hand up: a good contest takes a lot off his shot
            local ok = meter(0.16, 0.0024, ('%s rises up - contest it!'):format(name), 'A: jump at the shot - stop it in the green.  B: let him shoot')
            local contest = ok and 0.30 or 0.0
            if ok then
                local me2 = PlayerPedId()
                TaskJump(me2, false, false, false)
            end
            local made = npcShot(rim, flatDist(GetEntityCoords(regular.ped), rim), contest)
            if made then him = him + (d > Config.ThreePoint and 2 or 1) GMC.notify('Court', ('%s scores. %s'):format(name, trashTalk('make')), 'error', 2500)
            else GMC.notify('Court', ok and 'You got a hand on it - no good!' or ('%s misses. %s'):format(name, trashTalk('miss')), 'success', 2500) end
        end
        myBall = not myBall
        Wait(1500)
    end
    upd(me >= 11 and 'you win' or 'he wins')
    return me >= 11
end

local GAMES = {
    horse = { label = 'H-O-R-S-E', run = horse },
    ['21'] = { label = '21', run = twentyOne },
    one = { label = '1-on-1 to 11', run = oneOnOne },
}

local function playWith(court)
    local name = regular.name
    local pick = GMC.choose(('%s - shooting around'):format(name), {
        { label = 'H-O-R-S-E', value = 'horse', description = 'Make a shot and he has to match it from the same spot. Miss a match, take a letter.' },
        { label = '21', value = '21', description = 'Take turns. 2s and 3s. First to exactly 21 - go over and you drop to 13.' },
        { label = '1-on-1 to 11', value = 'one', description = 'Ones and twos. He guards you, you guard him.' },
        { label = 'Never mind', value = nil },
    }, ('"You wanna run one? I\'m %s."'):format(name))
    if not pick then return end
    local bet = GMC.choose(GAMES[pick].label, {
        { label = 'Just for fun', value = 0 },
        { label = 'For $50', value = 50 },
        { label = 'For $200', value = 200 },
    }, ('"%s. What are we playing for?"'):format(GAMES[pick].label))
    if bet == nil then return end
    if bet > 0 then
        local ok, msg = lib.callback.await('gmc_hoops:bet', false, bet)
        if not ok then GMC.notify('Court', msg or 'Not now.', 'error') return end
    end
    ClearPedTasks(regular.ped)
    local rim = nearestHoop(court, GetEntityCoords(PlayerPedId()))
    game = { kind = pick, bet = bet, board = { GAMES[pick].label, '' } }
    local result = GAMES[pick].run(court, rim, bet)
    GMC.prompt(nil)
    if result == 'quit' then
        GMC.notify('Court', bet > 0 and ('You walked off. %s keeps your $%d.'):format(name, bet) or ('%s: "Scared money don\'t make money."'):format(name), 'error', 6000)
        if bet > 0 then lib.callback.await('gmc_hoops:settle', false, false) end
    else
        Wait(1500)
        settle(result == true, bet, name)
    end
    game = nil
    dropBall()
    if regularAlive() then TaskStartScenarioInPlace(regular.ped, 'WORLD_HUMAN_HANG_OUT_STREET', 0, true) end
end

-- ===========================================================================
-- MAIN LOOP: free shooting, the ball, the court regular
-- ===========================================================================
CreateThread(function()
    local shown = nil
    while true do
        local sleep = 1000
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        local court = courtAt(p)
        local prompt = nil
        -- the regular shows up when you're around and goes when you leave
        local near = nil
        for _, c in ipairs(Config.Courts) do if flatDist(p, c.centre) < 60.0 then near = c end end
        if near and not regularAlive() and not game then spawnRegular(near)
        elseif not near and regular and not game then
            if DoesEntityExist(regular.ped) then DeleteEntity(regular.ped) end
            regular = nil
        end
        if not court and ball and not game then
            -- walked off the court: the ball stays behind
            if holding then dropBall() GMC.notify('Court', 'You left the ball on the court.', 'inform', 3000) end
            if ball and #(GetEntityCoords(ball) - p) > 40.0 then dropBall() end
        end
        if court and not game and not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped) and not GMC.isMenuOpen() and not flying then
            sleep = 0
            if regularAlive() and #(GetEntityCoords(regular.ped) - p) < 2.2 then
                prompt = ('[E] Talk to %s (play for money?)'):format(regular.name)
                if IsControlJustReleased(0, KEY) then
                    GMC.prompt(nil) shown = nil
                    dropBall()
                    playWith(court)
                    prompt = nil
                end
            elseif holding then
                DisableControlAction(0, 24, true) DisableControlAction(0, 140, true) DisableControlAction(0, 141, true) DisableControlAction(0, 142, true)
                local rim, d = nearestHoop(court, p)
                if d <= Config.MaxShot then prompt = ('[E] Shoot (%s, %.0f m)'):format(d >= Config.ThreePoint and 'three' or 'two', d)
                else prompt = 'Get closer to a hoop to shoot' end
                if d <= Config.MaxShot and IsControlJustReleased(0, KEY) then
                    GMC.prompt(nil) shown = nil
                    shootAround(rim, d)
                end
            elseif ball and DoesEntityExist(ball) and #(GetEntityCoords(ball) - p) < 1.8 then
                prompt = '[E] Pick up the ball'
                if IsControlJustReleased(0, KEY) then giveBall() end
            elseif not ball or not DoesEntityExist(ball) or #(GetEntityCoords(ball) - p) > 25.0 then
                prompt = '[E] Grab a basketball'
                if IsControlJustReleased(0, KEY) then dropBall() giveBall()
                    GMC.notify('Court', 'Walk up to a hoop and press X to shoot. Further out is worth 3 but harder.', 'inform', 7000) end
            end
        end
        if game then prompt = nil end
        if prompt then
            if shown ~= prompt then GMC.prompt(prompt) shown = prompt end
        elseif shown then GMC.prompt(nil) shown = nil end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(r)
    if r == GetCurrentResourceName() then
        dropBall() GMC.prompt(nil)
        if regular and DoesEntityExist(regular.ped) then DeleteEntity(regular.ped) end
    end
end)
