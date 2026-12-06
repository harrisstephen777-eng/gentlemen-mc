-- Club life: who every member is (his own face, clothes, tattoos, name and personality -
-- the same guy every time you come by), what the guys talk about with each other, the
-- two mechanics working one bike together, and the prospect jobs at your club's party
-- (working the door or the bar). client/main.lua builds the scenes and calls in here.
StoryLife = {}
local L = StoryLife

-- ------------------------------------------------------------------ who's who
local function rng(seed)
    local s = math.floor(seed) % 2147483648
    return function(n)
        s = (s * 1103515245 + 12345) % 2147483648
        return n > 0 and (s // 65536) % n or 0
    end
end

local NICKS = { 'Tank', 'Bones', 'Shorty', 'Moose', 'Smokey', 'Diesel', 'Hound', 'Gravel', 'Tiny', 'Doc', 'Knuckles', 'Red',
    'Wrench', 'Ghost', 'Buck', 'Spider', 'Chains', 'Pops', 'Rooster', 'Mud', 'Hammer', 'Blue', 'Patches', 'Snake', 'Lefty',
    'Grease', 'Torch', 'Cowboy', 'Slim', 'Boomer' }
local WOMEN = { 'Crystal', 'Tammy', 'Brandi', 'Roxy', 'Dee', 'Lacey', 'Starla', 'Jolene', 'Raven', 'Sugar', 'Misty', 'Dot' }
local TRAITS = { 'joker', 'grump', 'oldtimer', 'quiet', 'hothead', 'sweet', 'preacher', 'gearhead' }
local TRAIT_LABEL = { joker = 'the joker', grump = 'the grump', oldtimer = 'the old-timer', quiet = 'the quiet one',
    hothead = 'the hothead', sweet = 'the big softie', preacher = 'the philosopher', gearhead = 'the gearhead' }

local idCache = {}
-- every club has its own lineup: a shuffled nickname list, one per roster slot
local function identity(clubIndex, slot)
    local key = clubIndex .. ':' .. slot
    if idCache[key] then return idCache[key] end
    local order = {}
    for k = 1, #NICKS do order[k] = NICKS[k] end
    local r = rng(clubIndex * 7919 + 3)
    for k = #order, 2, -1 do
        local j = r(k) + 1
        order[k], order[j] = order[j], order[k]
    end
    local r2 = rng(clubIndex * 7919 + slot * 104729 + 11)
    local id = { name = order[(slot - 1) % #order + 1], trait = TRAITS[r2(#TRAITS) + 1], seed = clubIndex * 7919 + slot * 104729 }
    idCache[key] = id
    return id
end
L.identity = identity

local HAIR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 24, 25, 26, 27, 28, 30, 31, 32, 33, 34, 35, 36, 37 }
local HATS = { 2, 4, 5, 7, 12, 13, 14, 15, 20, 26 }
local DADS = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 42, 43, 44 }

-- club -> { freemode torso drawable, texture } carrying that club's back patch
local CUTS = {
    rust_devils = { 160, 0 }, iron_saints = { 160, 1 }, black_vultures = { 159, 0 },
    coyote_kings = { 159, 1 }, steel_pilgrims = { 158, 0 },
}

local function setComp(ped, comp, d, t)
    if IsPedComponentVariationValid(ped, comp, d, t) then SetPedComponentVariation(ped, comp, d, t, 2) return true end
    return false
end

-- A member's look: always the same for the same club + slot. The cut (torso 160) stays,
-- in the club's shade; everything else is his own.
function L.dress(ped, clubIndex, slot)
    local id = slot and slot > 0 and identity(clubIndex, slot) or nil
    local r = rng(id and id.seed + 17 or math.random(1, 9999999))
    local old = id and id.trait == 'oldtimer'

    local dad, mum = DADS[r(#DADS) + 1], 21 + r(21)
    SetPedHeadBlendData(ped, dad, mum, 0, dad, mum, 0, 0.55 + r(45) / 100, r(100) / 100, 0.0, false)
    for f = 0, 19 do
        if r(3) == 0 then SetPedFaceFeature(ped, f, (r(120) - 60) / 100) end
    end
    local nh = GetNumberOfPedDrawableVariations(ped, 2)
    local hair = HAIR[r(#HAIR) + 1]
    if hair >= nh then hair = r(math.max(1, nh)) end
    setComp(ped, 2, hair, 0)
    local hc = old and (26 + r(3)) or r(20)
    SetPedHairColor(ped, hc, r(20))
    if r(7) == 0 then SetPedHeadOverlay(ped, 1, 255, 0.0)                              -- clean shaven
    else SetPedHeadOverlay(ped, 1, r(29), 0.7 + r(30) / 100) end                       -- beard
    SetPedHeadOverlayColor(ped, 1, 1, hc, hc)
    SetPedHeadOverlay(ped, 2, r(34), 1.0)                                              -- eyebrows
    SetPedHeadOverlayColor(ped, 2, 1, hc, hc)
    if old then SetPedHeadOverlay(ped, 3, r(15), 0.9)                                  -- lines on his face
    elseif r(3) == 0 then SetPedHeadOverlay(ped, 3, r(8), 0.5) end
    if r(3) == 0 then SetPedHeadOverlay(ped, 7, r(11), 0.6) end                       -- sun-beaten

    setComp(ped, 3, 15, 0)                                                             -- bare arms
    if r(4) == 0 then setComp(ped, 8, 15, 0)                                           -- nothing under the cut
    else setComp(ped, 8, 0, r(math.max(1, GetNumberOfPedTextureVariations(ped, 8, 0)))) end -- a tee, his colour
    -- the club's cut: each club's patch is painted on its own cut (gmc_patches/stream)
    local cut = CUTS[StoryAPI.clubs[clubIndex] and StoryAPI.clubs[clubIndex].id] or { 160, 0 }
    SetPedComponentVariation(ped, 11, cut[1], cut[2], 2)
    setComp(ped, 4, 4, r(3))                                                          -- jeans (blue, black, grey)
    local boots = ({ 24, 25 })[r(2) + 1]
    if not setComp(ped, 6, boots, r(math.max(1, GetNumberOfPedTextureVariations(ped, 6, boots)))) then setComp(ped, 6, 24, 0) end
    setComp(ped, 7, 0, 0)

    ClearAllPedProps(ped)
    if r(10) < 4 then
        local hat = HATS[r(#HATS) + 1]
        if hat < GetNumberOfPedPropDrawableVariations(ped, 0) then
            SetPedPropIndex(ped, 0, hat, r(math.max(1, GetNumberOfPedPropTextureVariations(ped, 0, hat))), true)
        end
    end
    if r(2) == 0 then SetPedPropIndex(ped, 1, r(10), 0, true) end                     -- shades

    ClearPedDecorations(ped)
    for _ = 1, r(6) do                                                                 -- biker ink on his arms
        AddPedDecorationFromHashes(ped, `mpbiker_overlays`, GetHashKey(('MP_MP_Biker_Tat_%03d_M'):format(r(61))))
    end
end

-- ------------------------------------------------------------------ what they say
local GREET = {
    joker = {
        stranger = { 'You lost, friend? Bathroom\'s that way. Kidding. Mostly.', 'Nice boots. You steal \'em off a mannequin?' },
        prospect = { 'Hey prospect, the ice machine\'s lonely. Go keep it company.', 'You\'re doing great, kid. I\'m lying. But you\'re doing okay.' },
        brother = { 'There you are! Thought you fell off that bike.', 'Brother! Wanna hear a joke? Too bad, you\'re getting one.' },
    },
    grump = {
        stranger = { 'What.', 'Don\'t touch the bikes.' },
        prospect = { 'Did I say you could talk to me?', 'Get me a beer. Cold. Not warm. COLD.' },
        brother = { 'Yeah, yeah. Good to see you.', 'Everybody\'s too loud tonight.' },
    },
    oldtimer = {
        stranger = { 'Been riding since before you were born, kid.', 'This club was here before the freeway was.' },
        prospect = { 'I prospected in \'88. Washed bikes in the rain for a year. Builds character.', 'Keep your head down and your eyes open. That\'s the whole secret.' },
        brother = { 'Pull up a chair. Did I ever tell you about the run to Sandy in \'96?', 'Proud to ride with you.' },
    },
    quiet = {
        stranger = { '...', '*looks you over, says nothing*' },
        prospect = { 'Watch the door.', '*nods once*' },
        brother = { '*fist bump*', 'Good ride today.' },
    },
    hothead = {
        stranger = { 'You got a problem?', 'Keep walking, pal.' },
        prospect = { 'You screw up tonight, it\'s on me. So don\'t.', 'Eyes on the street, prospect. ALWAYS.' },
        brother = { 'Anybody gives you trouble, you call me. Anybody.', 'Ready to ride. Always ready.' },
    },
    sweet = {
        stranger = { 'Welcome! Grab a plate, there\'s plenty.', 'Any friend of the club\'s a friend of mine.' },
        prospect = { 'Hang in there, kid. It gets easier.', 'You eat today? Go get a burger.' },
        brother = { 'Get over here, give me a hug!', 'Love you, brother. Ride safe tonight.' },
    },
    preacher = {
        stranger = { 'The road don\'t care who you were. Only who you are.', 'Freedom\'s got a price, friend. Ask anybody here.' },
        prospect = { 'A patch is earned in the little things, prospect.', 'Loyalty\'s the only money that never loses value.' },
        brother = { 'Wind in our faces and family at our backs. We\'re blessed.', 'Every mile\'s a prayer, brother.' },
    },
    gearhead = {
        stranger = { 'That your bike out there? Your chain needs oil.', 'Ask me about torque specs. Go on, ask.' },
        prospect = { 'Prospect, go wipe down the bikes. ALL of \'em.', 'You know how to change a tire? You will by morning.' },
        brother = { 'Swapped the cam in mine. Listen to her idle later.', 'Bring your bike by Sunday, I\'ll tune it for you.' },
    },
}
local WOMAN_LINES = { 'Hey, you with the club?', 'Don\'t spill that beer on my boots.', 'Best party in town, huh?',
    'These boys never shut up about bikes.', 'If you\'re looking for the bar, follow the noise.', 'Ride safe out there, okay?' }

-- the guys talking to each other (lines alternate between the two)
local TALK = {
    { 'You see that kid on the freeway today?', 'Lane-split me at ninety. He\'s gonna be a hood ornament.', 'Not around here he won\'t. Somebody\'ll have a word.' },
    { 'Who\'s riding up to Paleto Sunday?', 'Count me in if it don\'t rain.', 'It\'s Los Santos. It don\'t rain.', 'Then I\'m in.' },
    { 'My old lady wants me home by midnight.', 'Midnight? Party don\'t start till midnight.', 'You tell her that.' },
    { 'How\'s the knee?', 'Doc says no riding for a month.', 'And?', 'And I rode here. Don\'t tell nobody.' },
    { 'Prospect left the gate open again.', 'Which one?', 'The one with the face.', 'They all got faces, brother.' },
    { 'Somebody pay the light bill this month?', 'I thought you did.', 'Then somebody better, or we party in the dark.' },
    { 'I\'m telling you, carbs beat fuel injection.', 'Here we go again.', 'Fix it with a screwdriver on the side of the road!', 'Fix it twice a week, you mean.' },
    { 'Remember Hollis?', 'Best road captain we ever had.', 'Raise one for him tonight.', 'Every night, brother.' },
    { 'Cops rolled by twice today.', 'Same car?', 'Same car. Same guy eating the same donut.', 'Let \'em look. Nothing to see.' },
    { 'You still owe me twenty bucks.', 'For what?', 'The burger. Tuesday.', 'That burger was terrible. We\'re even.' },
    { 'New paint on your bike looks sharp.', 'Took me three weekends.', 'Looks like it took four.' },
    { 'My kid wants a dirt bike.', 'Good. Start \'em young.', 'She\'s six.', 'So? I was five.' },
    { 'You ever think about getting out of the life?', 'Every Monday morning.', 'And?', 'Then Friday comes.' },
    { 'This song again?', 'Best song ever written.', 'You said that about the last one.', 'And I was right then too.' },
    { 'Grill\'s almost out of propane.', 'So go get some.', 'I\'m drinking. You go get some.', '...PROSPECT!' },
    { 'Heard one of the other clubs is hurting for members.', 'Can\'t imagine why.', 'Bad coffee, I heard.', 'That\'ll do it.' },
}
local MECH_TALK = {
    { 'Hand me the ten mil.', 'Which one?', 'The one in your hand, genius.' },
    { 'She\'s running rich.', 'Told you to rejet it.', 'Nobody likes a told-you-so.', 'Nobody likes fouled plugs either.' },
    { 'Chain\'s stretched.', 'We got a spare?', 'Somewhere under the beer cans.' },
    { 'Hold the light steady.', 'It IS steady.', 'It\'s dancing like it\'s at the party.', 'Then hurry up.' },
    { 'Clutch cable\'s frayed.', 'How long\'s it been like that?', 'Since he bought it, probably.' },
    { 'Try it now.', 'Still nothing.', 'Did you turn the key?', '...Try it now.' },
    { 'Who stripped this bolt?', 'Not me.', 'It\'s always not you.', 'Because it\'s always Tiny.' },
    { 'Battery\'s dead.', 'Dead dead, or just tired?', 'Dead like disco, brother.' },
    { 'Pass me the torque wrench.', 'You don\'t need a torque wrench.', 'That\'s why your wheel fell off last spring.' },
}

-- ------------------------------------------------------------------ the people in the scenes
local who = {}      -- ped -> { club, slot, role, name, trait }
local pairs_ = {}   -- { a, b, mech, script, line, nextAt, gestures }
local bubbles = {}  -- ped -> { text, untilAt }

function L.register(ped, clubIndex, slot, role)
    local e = { club = clubIndex, slot = slot, role = role }
    if role == 'woman' then
        e.name, e.trait = WOMEN[math.random(#WOMEN)], 'woman'
    elseif role == 'leader' then
        e.name, e.trait = StoryAPI.clubs[clubIndex].leader, 'leader'
    elseif slot and slot > 0 then
        local id = identity(clubIndex, slot)
        e.name, e.trait = id.name, id.trait
    end
    who[ped] = e
end

local function loadDict(d)
    if HasAnimDictLoaded(d) then return true end
    RequestAnimDict(d)
    local t = GetGameTimer() + 3000
    while not HasAnimDictLoaded(d) and GetGameTimer() < t do Wait(0) end
    return HasAnimDictLoaded(d)
end

local function faceEachOther(a, b)
    local pa, pb = GetEntityCoords(a), GetEntityCoords(b)
    SetEntityHeading(a, GetHeadingFromVector_2d(pb.x - pa.x, pb.y - pa.y))
    SetEntityHeading(b, GetHeadingFromVector_2d(pa.x - pb.x, pa.y - pb.y))
    TaskLookAtEntity(a, b, -1, 2048, 3)
    TaskLookAtEntity(b, a, -1, 2048, 3)
end

-- standing and talking with his hands (instead of his scenario)
local function standAndTalk(ped)
    local d = 'amb@world_human_hang_out_street@male_b@base'
    if not loadDict(d) then return false end
    ClearPedTasksImmediately(ped)
    TaskPlayAnim(ped, d, 'base', 8.0, -8.0, -1, 1, 0.0, false, false, false)
    return true
end

-- the scene is up: pair the guys off so they talk to each other
function L.sceneBuilt(i, l)
    for k = #pairs_, 1, -1 do
        if not DoesEntityExist(pairs_[k].a) or not DoesEntityExist(pairs_[k].b) then table.remove(pairs_, k) end
    end
    -- the two mechanics on the same bike
    if l.mechs and l.mechs[2] then
        local b = l.mechs[2]
        if loadDict('mini@repair') then TaskPlayAnim(b, 'mini@repair', 'fixing_a_ped', 8.0, -8.0, -1, 1, 0.0, false, false, false) end
        TaskLookAtEntity(l.mechs[1], b, -1, 2048, 3)
        pairs_[#pairs_ + 1] = { a = l.mechs[1], b = b, mech = true, nextAt = GetGameTimer() + math.random(1500, 5000) }
    end
    -- everybody else: pair each guy with the nearest free guy close by
    local list = {}
    for _, e in ipairs(l.extras or {}) do
        local w = who[e]
        if w and w.role == 'member' and IsEntityAPed(e) then list[#list + 1] = e end
    end
    local used = {}
    for _, a in ipairs(list) do
        if not used[a] then
            local best, bestD = nil, 4.6
            local pa = GetEntityCoords(a)
            for _, b in ipairs(list) do
                if b ~= a and not used[b] then
                    local d = #(GetEntityCoords(b) - pa)
                    if d < bestD then best, bestD = b, d end
                end
            end
            if best then
                used[a], used[best] = true, true
                if bestD > 1.7 then
                    -- step him in closer (along the open floor between them)
                    local pb = GetEntityCoords(best)
                    local f = 1.3 / bestD
                    local x, y = pa.x + (pb.x - pa.x) * f, pa.y + (pb.y - pa.y) * f
                    SetEntityCoords(best, x, y, StoryAPI.groundZ(x, y, pb.z), false, false, false, false)
                end
                faceEachOther(a, best)
                local gest = standAndTalk(best)
                pairs_[#pairs_ + 1] = { a = a, b = best, gestures = gest, nextAt = GetGameTimer() + math.random(1500, 6000) }
            end
        end
    end
end

local GESTURES = { 'gesture_point', 'gesture_shrug', 'gesture_why', 'gesture_damn', 'gesture_no_way', 'gesture_easy_now',
    'gesture_you_soft', 'gesture_pleased', 'gesture_nod_yes_hard', 'gesture_head_no', 'gesture_hand_down', 'gesture_me' }

local function wrap(text, width)
    local out, line = {}, ''
    for word in text:gmatch('%S+') do
        if #line + #word + 1 > width and #line > 0 then out[#out + 1] = line line = word
        else line = (#line > 0) and (line .. ' ' .. word) or word end
    end
    if #line > 0 then out[#out + 1] = line end
    return table.concat(out, '~n~')
end

local function speak(ped, text, ms)
    local w = who[ped]
    bubbles[ped] = { text = ('~y~%s~w~: %s'):format(w and w.name or '?', wrap(text, 30)), untilAt = GetGameTimer() + (ms or 4500) }
    PlayFacialAnim(ped, 'mic_chatter', 'mp_facial')
end
L.speak = speak

-- the conversations
CreateThread(function()
    local lastScript = {}
    while true do
        Wait(500)
        local me = GetEntityCoords(PlayerPedId())
        local t = GetGameTimer()
        for k = #pairs_, 1, -1 do
            local p = pairs_[k]
            if not DoesEntityExist(p.a) or not DoesEntityExist(p.b) then
                table.remove(pairs_, k)
            elseif t >= p.nextAt and #(GetEntityCoords(p.a) - me) < 30.0 then
                if not p.script then
                    local pool = p.mech and MECH_TALK or TALK
                    local n
                    repeat n = math.random(#pool) until n ~= lastScript[pool] or #pool < 2
                    lastScript[pool] = n
                    p.script, p.line = pool[n], 1
                end
                local speaker = (p.line % 2 == 1) and p.a or p.b
                speak(speaker, p.script[p.line], 4200)
                if p.gestures and speaker == p.b and loadDict('gestures@m@standing@casual') then
                    TaskPlayAnim(p.b, 'gestures@m@standing@casual', GESTURES[math.random(#GESTURES)], 4.0, -4.0, -1, 48, 0.0, false, false, false)
                end
                p.line = p.line + 1
                if p.line > #p.script then
                    p.script = nil
                    p.nextAt = t + math.random(9000, 20000)   -- quiet for a bit, then something new
                else
                    p.nextAt = t + 4600
                end
            end
        end
    end
end)

-- speech over their heads (only close up)
CreateThread(function()
    while true do
        local sleep = 300
        if next(bubbles) then
            sleep = 0
            local me = GetEntityCoords(PlayerPedId())
            local t = GetGameTimer()
            -- line of sight, rechecked twice a second
            if t > (L.losAt or 0) then
                L.losAt = t + 500
                local mePed = PlayerPedId()
                for ped, b in pairs(bubbles) do
                    if DoesEntityExist(ped) and HasEntityClearLosToEntity(mePed, ped, 17) then b.seenAt = t end
                end
            end
            for ped, b in pairs(L.inChurch and {} or bubbles) do
                if t > b.untilAt or not DoesEntityExist(ped) then
                    bubbles[ped] = nil
                else
                    local h = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0) -- head
                    -- only people in the same room as you (not through the clubhouse walls)
                    if #(h - me) < 14.0 and GetInteriorFromEntity(ped) == GetInteriorFromEntity(PlayerPedId())
                        and (b.seenAt or 0) + 600 > t then
                        SetDrawOrigin(h.x, h.y, h.z + 0.62, 0)
                        SetTextScale(0.0, 0.52)
                        SetTextFont(4)
                        SetTextCentre(true)
                        SetTextOutline()
                        SetTextColour(255, 255, 255, 235)
                        BeginTextCommandDisplayText(#b.text > 90 and 'CELL_EMAIL_BCON' or 'STRING')
                        for k = 1, #b.text, 90 do AddTextComponentSubstringPlayerName(b.text:sub(k, k + 89)) end
                        EndTextCommandDisplayText(0.0, 0.0)
                        ClearDrawOrigin()
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ talking to a member yourself
local shift = nil -- your prospect job tonight: { kind, club, post, ents = {} }

-- what the members say about a prospect on the way to a patch
local TALK_CLOSE = {
    'Heard you\'ve been holding down the door. People notice that.',
    'Keep it up, prospect. Couple more good nights and folks start talking.',
    'You\'re getting there. Don\'t get cocky now - that\'s when prospects screw up.',
    'The old man asked about you yesterday. That\'s a good sign. Usually.',
}
local TALK_STRIKE = {
    'You let a cop walk in here. Nobody forgets that, kid.',
    'One more slip like that and you\'re gone. You know that, right?',
    'I\'m watching you, prospect. We all are now.',
}
local TALK_READY = {
    'Go see the president. Now. Church is waiting on you.',
    'Why are you talking to me? Church is being called about YOU.',
    'Big day, prospect. Go on - the president\'s waiting.',
}

local function greet(ped)
    local w = who[ped]
    local c = StoryAPI.clubs[w.club]
    TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1500)
    TaskLookAtEntity(ped, PlayerPedId(), 5000, 2048, 3)
    local line
    if w.trait == 'woman' and WomanTalk then return WomanTalk(ped, w) end
    if w.trait == 'woman' then
        line = WOMAN_LINES[math.random(#WOMAN_LINES)]
    else
        local me = L.me or {}
        local rel = 'stranger'
        if me.clubId == c.id then rel = (me.rank or 0) <= 1 and 'prospect' or 'brother' end
        local pool = GREET[w.trait] and GREET[w.trait][rel] or { 'Hey.' }
        if rel == 'prospect' then
            if me.churchReady then pool = TALK_READY
            elseif (me.strikes or 0) > 0 and math.random() < 0.5 then pool = TALK_STRIKE
            elseif (me.rep or 0) >= 70 and math.random() < 0.6 then pool = TALK_CLOSE end
        end
        line = pool[math.random(#pool)]
    end
    speak(ped, line, 5000)
    StoryAPI.say(w.trait ~= 'woman' and ('%s (%s)'):format(w.name, TRAIT_LABEL[w.trait] or w.trait) or w.name, line)
end

-- keep a copy of where you stand (club + rank) for the greetings
CreateThread(function()
    Wait(5000)
    while true do
        local ok, s = pcall(StoryAPI.refreshState)
        if ok and s then L.me = s end
        Wait(60000)
    end
end)

local CHAT = '^%[E%] Chat with'
CreateThread(function()
    while true do
        local sleep = 400
        local ped = PlayerPedId()
        local near = nil
        if not shift and not GMC.isMenuOpen() and not AtClubExit then -- (no chatting while you're working, in a menu, or at the way out)
            local pos = GetEntityCoords(ped)
            local leaderNear = false
            for _, l in pairs(StoryAPI.leaders) do
                if l.ped and DoesEntityExist(l.ped) and #(pos - GetEntityCoords(l.ped)) < 2.5 then leaderNear = true end
            end
            if not leaderNear and not IsPedInAnyVehicle(ped, false) then
                local bestD = 1.8
                for e, w in pairs(who) do
                    if not DoesEntityExist(e) then who[e] = nil
                    elseif w.name and w.role ~= 'leader' and w.role ~= 'guest' then
                        local d = #(pos - GetEntityCoords(e))
                        if d < bestD then near, bestD = e, d end
                    end
                end
            end
        end
        local shown = StoryAPI.textShown()
        if near then
            sleep = 0
            local txt = ('[E] Chat with %s'):format(who[near].name)
            if shown ~= txt then StoryAPI.setText(txt) end
            if IsControlJustReleased(0, 51) then greet(near) Wait(800) end
        elseif shown and shown:find(CHAT) then
            StoryAPI.setText(nil)
        end
        Wait(sleep)
    end
end)

-- ------------------------------------------------------------------ prospect jobs
-- the bar in the small clubhouse (Iron Saints / Coyote Kings), measured in game
local BAR1 = { tender = vector4(1121.0, -3144.0, -37.06, 270.0), customer = vector4(1123.0, -3144.0, -37.06, 90.0) }

local function fadeOutDelete(e)
    if not e or not DoesEntityExist(e) then return end
    for a = 255, 0, -25 do SetEntityAlpha(e, a, false) Wait(30) end
    DeleteEntity(e)
end

local function cleanupShift()
    LocalPlayer.state:set('gmcShift', false, false)
    if not shift then return end
    for _, e in ipairs(shift.ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
    shift = nil
end

local function stopShift(msg)
    if shift then
        TriggerServerEvent('gmc_story:jobStop')
        if msg then StoryAPI.say(StoryAPI.clubs[shift.club].leader, msg) end
    end
    cleanupShift()
end

local function prompt(text) StoryAPI.setText(text) end

-- wait for [E], or nil if you walked away from your post
local function waitForE(text, post, maxDist)
    prompt(text)
    while shift do
        if IsControlJustReleased(0, 51) then prompt(nil) return true end
        if #(GetEntityCoords(PlayerPedId()) - post) > maxDist then prompt(nil) return false end
        Wait(0)
    end
    prompt(nil)
    return false
end

local function fwdOf(h) local r = math.rad(h) return -math.sin(r), math.cos(r) end

local function walkTo(ped, x, y, z, heading, timeout)
    TaskGoStraightToCoord(ped, x, y, z, 1.0, timeout, heading, 0.3)
    local t = GetGameTimer() + timeout
    while GetGameTimer() < t and DoesEntityExist(ped) do
        if #(GetEntityCoords(ped).xy - vector2(x, y)) < 0.6 then break end
        Wait(200)
    end
end

-- one person at the door
local function handleGuest(i, g, post, h)
    local c = StoryAPI.clubs[i]
    local fx, fy = fwdOf(h)
    local rx, ry = fy, -fx
    local sx, sy = post.x + fx * 1.3, post.y + fy * 1.3
    local sz = StoryAPI.groundZ(sx, sy, post.z)
    -- they come along the street from whichever side has the most room
    local best, bestFree, bdx, bdy = nil, -1, 0, 0
    for _, d in ipairs({ { rx, ry }, { -rx, -ry }, { fx, fy } }) do
        local free = StoryAPI.freeDistance(sx, sy, sz + 0.5, sx + d[1] * 14.0, sy + d[2] * 14.0)
        if free > bestFree then bestFree, bdx, bdy = free, d[1], d[2] end
    end
    local dist = math.max(3.0, math.min(14.0, bestFree - 1.0))
    local ax, ay = sx + bdx * dist, sy + bdy * dist

    local model = g.copId and exports.gmc_undercover:CopModel(g.copId) or g.model
    if not model or not StoryAPI.loadModel(model, 15000) then return lib.callback.await('gmc_story:jobResult', false, g.id, { decision = 'in' }) end
    local guest = CreatePed(4, model, ax, ay, StoryAPI.groundZ(ax, ay, sz), GetHeadingFromVector_2d(sx - ax, sy - ay), false, true)
    SetModelAsNoLongerNeeded(model)
    shift.ents[#shift.ents + 1] = guest
    if g.copId then exports.gmc_undercover:DressAs(guest, g.copId) else SetPedRandomComponentVariation(guest, 0) SetPedRandomProps(guest) end
    SetEntityInvincible(guest, true)
    SetBlockingOfNonTemporaryEvents(guest, true)
    who[guest] = { name = g.name, role = 'guest' }
    walkTo(guest, sx, sy, sz, h + 180.0, 20000)
    if not shift then return end
    if #(GetEntityCoords(guest).xy - vector2(sx, sy)) > 1.5 then SetEntityCoords(guest, sx, sy, sz, false, false, false, false) end
    TaskTurnPedToFaceEntity(guest, PlayerPedId(), 1500)
    speak(guest, 'Hey. I\'m here for the party.', 3500)

    local searched, asked, notes = false, false, {}
    local decision
    while shift and not decision do
        if not waitForE(('[E] Deal with %s at the door'):format(g.name), post, 25.0) then return end
        shift.busy = true
        while shift and not decision do
            local choices = {}
            if not searched then choices[#choices + 1] = { label = 'Pat them down', value = 'search' } end
            if not asked then choices[#choices + 1] = { label = 'Ask why they\'re here', value = 'ask' } end
            choices[#choices + 1] = { label = 'Let them in', value = 'in' }
            choices[#choices + 1] = { label = 'Turn them away', value = 'out' }
            local desc = ('%s wants in.'):format(g.name)
            if #notes > 0 then desc = desc .. '\n' .. table.concat(notes, '\n') end
            local v = GMC.choose(g.name, choices, desc)
            if not v then break end
            if v == 'search' then
                searched = true
                local me = PlayerPedId()
                TaskTurnPedToFaceEntity(me, guest, 800)
                Wait(800)
                if loadDict('random@mugging3') then
                    TaskPlayAnim(guest, 'random@mugging3', 'handsup_standing_base', 4.0, -4.0, 3500, 49, 0.0, false, false, false)
                end
                if loadDict('mp_arresting') then
                    TaskPlayAnim(me, 'mp_arresting', 'a_uncuff', 4.0, -4.0, 3000, 0, 0.0, false, false, false)
                end
                Wait(3200)
                notes[#notes + 1] = 'Pat-down: ' .. g.find
            elseif v == 'ask' then
                asked = true
                speak(guest, g.answer, 6000)
                notes[#notes + 1] = ('They say: "%s"'):format(g.answer)
                Wait(1500)
            else
                decision = v
            end
        end
        if shift then shift.busy = false end
    end
    if not shift then return end

    local res = lib.callback.await('gmc_story:jobResult', false, g.id, { decision = decision, searched = searched })
    if res and res.msg then StoryAPI.say(res.who or 'Door', res.msg, res.rep < 0 and 'error' or 'success') end
    local fired = res and res.fired
    CreateThread(function()
        if decision == 'in' then
            -- past you and inside
            local l = StoryAPI.leaders[i]
            local tx, ty, tz = post.x - fx * 1.0 + rx * 0.8, post.y - fy * 1.0 + ry * 0.8, post.z
            if not c.inside and l and l.ped and DoesEntityExist(l.ped) then
                local lp = GetEntityCoords(l.ped)
                tx, ty, tz = lp.x + 2.0, lp.y + 2.0, lp.z
            end
            TaskGoStraightToCoord(guest, tx, ty, tz, 1.0, 8000, 0.0, 0.5)
            Wait(c.inside and 2500 or 7000)
        else
            TaskGoStraightToCoord(guest, ax, ay, sz, 1.0, 10000, 0.0, 0.5)
            Wait(6000)
        end
        fadeOutDelete(guest)
    end)
    if fired then stopShift() end
end

local function doorShift(i)
    local c = StoryAPI.clubs[i]
    if c.inside then
        -- out the front door, facing the street
        if StoryAPI.insideClub() == i then
            StoryAPI.goTo(c.coords, c.coords.w + 180.0)
            StoryAPI.setInside(nil)
        else
            StoryAPI.goTo(c.coords, c.coords.w + 180.0)
        end
    end
    local me = PlayerPedId()
    local post, h = GetEntityCoords(me), GetEntityHeading(me)
    shift = { kind = 'door', club = i, post = post, ents = {} }
    LocalPlayer.state:set('gmcShift', true, false)
    StoryAPI.say(c.leader, 'You\'re on the door tonight. Pat people down, ask questions - and DON\'T let a cop in. Stay at your post.')
    while shift do
        local n = lib.callback.await('gmc_story:jobNext', false)
        if not shift then break end
        if not n or n.over then stopShift(n and n.over) break end
        if n.wait then
            local t = GetGameTimer() + n.wait * 1000
            while shift and GetGameTimer() < t do
                if #(GetEntityCoords(PlayerPedId()) - post) > 25.0 then stopShift('You walked off the door. Not cool, prospect.') break end
                Wait(500)
            end
        else
            handleGuest(i, n, post, h)
            if shift and #(GetEntityCoords(PlayerPedId()) - post) > 25.0 then stopShift('You walked off the door. Not cool, prospect.') end
        end
    end
end

local ITEMS = {
    { key = 'beer', label = 'Beer' }, { key = 'whiskey', label = 'Whiskey' }, { key = 'tequila', label = 'Tequila shot' },
    { key = 'burger', label = 'Burger' }, { key = 'wings', label = 'Wings' }, { key = 'nachos', label = 'Nachos' },
}
local ORDER_STYLE = {
    joker = 'Surprise me. Kidding - %s.', grump = '%s. And make it quick.', oldtimer = 'Same as always, kid: %s.',
    quiet = '%s.', hothead = '%s! Today, prospect!', sweet = 'Could I get %s, please? Thanks, kid.',
    preacher = '%s, if you\'d be so kind.', gearhead = '%s. Fuel for the machine.',
}

local function barShift(i)
    local c = StoryAPI.clubs[i]
    local post, cust
    local ents = {}
    if c.inside == 1 and StoryAPI.insideClub() == i then
        StoryAPI.goTo(BAR1.tender, BAR1.tender.w)
        post, cust = BAR1.tender, BAR1.customer
    else
        -- a cooler of beer on the floor in front of you: the bar for tonight
        local me = PlayerPedId()
        local p, h = GetEntityCoords(me), GetEntityHeading(me)
        for _ = 1, 4 do
            local fx, fy = fwdOf(h)
            if StoryAPI.freeDistance(p.x, p.y, p.z, p.x + fx * 3.0, p.y + fy * 3.0) >= 2.8 then break end
            h = h + 90.0
        end
        SetEntityHeading(me, h)
        local fx, fy = fwdOf(h)
        if StoryAPI.loadModel(`prop_coolbox_01`, 5000) then
            local x, y = p.x + fx * 0.8, p.y + fy * 0.8
            local o = CreateObject(`prop_coolbox_01`, x, y, StoryAPI.groundZ(x, y, p.z), false, false, false)
            SetEntityHeading(o, h)
            PlaceObjectOnGroundProperly(o)
            FreezeEntityPosition(o, true)
            ents[#ents + 1] = o
        end
        post = vector4(p.x, p.y, p.z, h)
        cust = vector4(p.x + fx * 1.9, p.y + fy * 1.9, p.z, h + 180.0)
    end
    shift = { kind = 'bar', club = i, post = post.xyz, ents = ents }
    LocalPlayer.state:set('gmcShift', true, false)
    StoryAPI.say(c.leader, 'You\'re on the bar tonight. Get the orders right and they\'ll tip you. Get \'em wrong and you\'ll hear about it.')

    while shift do
        local n = lib.callback.await('gmc_story:jobNext', false)
        if not shift then break end
        if not n or n.over then stopShift(n and n.over) break end
        if n.wait then
            local t = GetGameTimer() + n.wait * 1000
            while shift and GetGameTimer() < t do
                if #(GetEntityCoords(PlayerPedId()) - post.xyz) > 8.0 then stopShift('You walked away from the bar. Who\'s pouring now?') break end
                Wait(500)
            end
        else
            -- one of the guys walks up (the roster member for that slot)
            local z = StoryAPI.groundZ(cust.x, cust.y, cust.z)
            local guy = StoryAPI.spawnBiker(i, cust.x, cust.y, z, cust.w, nil, n.slot, 'customer')
            if guy then
                shift.ents[#shift.ents + 1] = guy
                SetEntityAlpha(guy, 0, false)
                for a = 0, 255, 25 do SetEntityAlpha(guy, a, false) Wait(30) end
                ResetEntityAlpha(guy)
                FreezeEntityPosition(guy, true)
            end
            local w = guy and who[guy]
            local name = w and w.name or 'A member'
            local line = (ORDER_STYLE[w and w.trait] or '%s.'):format(n.order)
            line = line:sub(1, 1):upper() .. line:sub(2)
            if guy then speak(guy, line, 7000) end
            StoryAPI.say(name, line)

            local served, done = {}, false
            local ok = waitForE(('[E] Make %s\'s order'):format(name), post.xyz, 8.0)
            if not ok then
                if guy then DeleteEntity(guy) end
                stopShift('You walked away from the bar. Who\'s pouring now?')
                break
            end
            shift.busy = true
            while shift and not done do
                local choices = {}
                local count = {}
                for _, k in ipairs(served) do count[k] = (count[k] or 0) + 1 end
                for _, it in ipairs(ITEMS) do
                    choices[#choices + 1] = { label = count[it.key] and ('%s  (%d on the tray)'):format(it.label, count[it.key]) or it.label, value = it.key }
                end
                choices[#choices + 1] = { label = 'Serve it', value = '_serve' }
                choices[#choices + 1] = { label = 'Start over', value = '_clear' }
                local v = GMC.choose(('%s wants: %s'):format(name, n.order), choices, #served > 0 and ('On the tray: %d item(s)'):format(#served) or 'The tray is empty.')
                if not v then
                    -- B: back out of the menu, he waits
                    shift.busy = false
                    if not waitForE(('[E] Make %s\'s order'):format(name), post.xyz, 8.0) then break end
                    shift.busy = true
                elseif v == '_clear' then served = {}
                elseif v == '_serve' then done = true
                else served[#served + 1] = v end
            end
            if not shift or not done then
                if guy and DoesEntityExist(guy) then DeleteEntity(guy) end
                stopShift('You walked away from the bar. Who\'s pouring now?')
                break
            end
            shift.busy = false
            local me = PlayerPedId()
            if loadDict('mp_common') then
                TaskPlayAnim(me, 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 0, 0.0, false, false, false)
                if guy then TaskPlayAnim(guy, 'mp_common', 'givetake1_b', 8.0, -8.0, 2000, 0, 0.0, false, false, false) end
            end
            Wait(1500)
            local res = lib.callback.await('gmc_story:jobResult', false, n.id, served)
            if res then
                if res.ok then
                    local t = res.msg or 'Thanks, prospect.'
                    if guy then speak(guy, t, 4000) end
                    StoryAPI.say(name, res.tip and res.tip > 0 and ('%s (tipped you $%d)'):format(t, res.tip) or t, 'success')
                else
                    if guy then speak(guy, res.msg, 5000) end
                    StoryAPI.say(name, res.msg, 'error')
                end
            end
            if guy then
                CreateThread(function()
                    FreezeEntityPosition(guy, false)
                    TaskStartScenarioInPlace(guy, 'WORLD_HUMAN_DRINKING', 0, true)
                    Wait(5000)
                    fadeOutDelete(guy)
                end)
            end
        end
    end
    -- the cooler goes when the shift ends
    for _, e in ipairs(ents) do if DoesEntityExist(e) then DeleteEntity(e) end end
end


-- ------------------------------------------------------------------ church: the patch vote
local CHURCH_YES = { 'He earned it. Yes.', 'Held the door when it counted. Yes.', 'Yes. Don\'t make me regret it.',
    'I\'ve seen worse prospects. Yes.', 'Yes.', 'Kid\'s solid. Yes.', 'He\'s family already. Yes.', 'Yes. Pour him a drink.' }
local CHURCH_NO = { 'No. He\'s still green.', 'No. I don\'t trust what I don\'t know yet.', 'No. Ask me again in a month.' }
local CHURCH_NO_STRIKE = { 'No. He let the law in my house.', 'No. A cop walked through that door on his watch.' }

local function blackText(lines, title)
    -- lines appear one by one on a black screen while the members vote behind closed doors
    local shown, done = 0, false
    L.inChurch = true
    CreateThread(function()
        while not done do
            HideHudAndRadarThisFrame()
            DrawRect(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 255) -- our own black backdrop (a screen fade would hide the text too)
            SetTextFont(4) SetTextScale(0.0, 0.9) SetTextColour(220, 180, 60, 255) SetTextCentre(true) SetTextOutline()
            BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(title) EndTextCommandDisplayText(0.5, 0.16)
            for k = 1, shown do
                local l = lines[k]
                SetTextFont(4) SetTextScale(0.0, 0.5) SetTextColour(l.r or 255, l.g or 255, l.b or 255, 255) SetTextCentre(true) SetTextOutline()
                BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName(l.text) EndTextCommandDisplayText(0.5, 0.28 + k * 0.055)
            end
            Wait(0)
        end
    end)
    Wait(50)
    DoScreenFadeIn(0) -- the backdrop takes over from the fade
    for k = 1, #lines do
        shown = k
        PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        Wait(lines[k].wait or 1900)
    end
    Wait(2200)
    DoScreenFadeOut(0)
    Wait(50)
    done = true
    L.inChurch = false
end

local function putOnCut(clubId)
    if GetEntityModel(PlayerPedId()) ~= `mp_m_freemode_01` then return false end
    local cut = CUTS[clubId]
    if not cut then return false end
    for k, v in pairs({ torso_1 = cut[1], torso_2 = cut[2], arms = 15, arms_2 = 0, tshirt_1 = 15, tshirt_2 = 0 }) do
        TriggerEvent('skinchanger:change', k, v)
    end
    local p = promise.new()
    TriggerEvent('skinchanger:getSkin', function(skin) p:resolve(skin) end)
    SetTimeout(3000, function() if p.state == 0 then p:resolve(nil) end end)
    local skin = Citizen.Await(p)
    if skin then TriggerServerEvent('esx_skin:save', skin) end
    return true
end

local function church(i)
    local c = StoryAPI.clubs[i]
    local v = GMC.choose(c.leader, {
        { label = 'I\'m ready', value = 'go', description = 'Wait outside while the members vote on your patch.' },
        { label = 'Give me a minute', value = 'wait' },
    }, 'The members have been talking about you, prospect. We\'re calling church. You wait outside while we vote.')
    if v ~= 'go' then StoryAPI.say(c.leader, 'Don\'t keep us waiting long.') return end

    -- who votes: the members around the clubhouse, topped up from the roster
    local voters, seen = {}, {}
    for e, w in pairs(who) do
        if DoesEntityExist(e) and w.club == i and w.name and (w.role == 'member' or w.role == 'mechA' or w.role == 'mechB') and not seen[w.name] then
            voters[#voters + 1] = { ped = e, name = w.name, trait = w.trait } seen[w.name] = true
        end
    end
    local slot = 1
    while #voters < 6 and slot < 30 do
        local id = identity(i, slot)
        if not seen[id.name] then voters[#voters + 1] = { name = id.name, trait = id.trait } seen[id.name] = true end
        slot = slot + 1
    end
    while #voters > 6 do table.remove(voters, math.random(#voters)) end

    DoScreenFadeOut(900)
    while not IsScreenFadedOut() do Wait(0) end
    local res, why = lib.callback.await('gmc_story:church', false, i)
    if not res then
        DoScreenFadeIn(600)
        StoryAPI.say(c.leader, why or 'Not today.', 'error')
        return
    end

    -- the grumps and hotheads are the first to say no
    table.sort(voters, function(a, b)
        local ra = (a.trait == 'grump' or a.trait == 'hothead') and 0 or 1
        local rb = (b.trait == 'grump' or b.trait == 'hothead') and 0 or 1
        return ra < rb
    end)
    local lines = { { text = ('%s bangs the gavel. "Prospect\'s patch. Vote."'):format(c.leader), r = 200, g = 200, b = 200, wait = 2600 } }
    local order = {}
    for k = 1, #voters do order[k] = { v = voters[k], yes = k > res.no } end
    for k = #order, 2, -1 do local j = math.random(k) order[k], order[j] = order[j], order[k] end
    local used = {}
    for _, o in ipairs(order) do
        local pool = o.yes and CHURCH_YES or (((L.me or {}).strikes or 0) > 0 and math.random() < 0.6 and CHURCH_NO_STRIKE or CHURCH_NO)
        local said = pool[math.random(#pool)]
        for _ = 1, 8 do if not used[said] then break end said = pool[math.random(#pool)] end
        used[said] = true
        lines[#lines + 1] = { text = ('%s: "%s"'):format(o.v.name, said),
            r = o.yes and 120 or 230, g = o.yes and 220 or 90, b = o.yes and 120 or 90 }
    end
    lines[#lines + 1] = { text = ('%d yes, %d no.'):format(res.yes, res.no), r = 220, g = 180, b = 60, wait = 2400 }
    blackText(lines, 'CHURCH')

    local l = StoryAPI.leaders[i]
    DoScreenFadeIn(900)
    if not res.pass then
        if l and l.ped then speak(l.ped, 'Not this time, kid. Keep working. We\'ll vote again.', 6000) end
        StoryAPI.say(c.leader, 'The vote didn\'t go your way. Keep working the parties - we\'ll vote again when you\'ve earned more.', 'warning')
        L.me = StoryAPI.refreshState()
        return
    end

    PlaySoundFrontend(-1, 'RACE_PLACED', 'HUD_AWARDS', true)
    if l and l.ped and DoesEntityExist(l.ped) then
        TaskTurnPedToFaceEntity(l.ped, PlayerPedId(), 1500)
        TaskTurnPedToFaceEntity(PlayerPedId(), l.ped, 1500)
        Wait(1200)
        speak(l.ped, 'Welcome to the family, brother. You earned this.', 6000)
        loadDict('mp_common')
        TaskPlayAnim(l.ped, 'mp_common', 'givetake1_a', 8.0, -8.0, 2000, 0, 0, false, false, false)
        TaskPlayAnim(PlayerPedId(), 'mp_common', 'givetake1_b', 8.0, -8.0, 2000, 0, 0, false, false, false)
        Wait(2200)
    end
    -- the members around you cheer
    for _, vv in ipairs(voters) do
        if vv.ped and DoesEntityExist(vv.ped) and #(GetEntityCoords(vv.ped) - GetEntityCoords(PlayerPedId())) < 25.0 then
            TaskTurnPedToFaceEntity(vv.ped, PlayerPedId(), 1500)
            speak(vv.ped, ({ 'About time!', 'Welcome, brother!', 'Somebody get this man a beer!', 'Patched! Hell yeah!' })[math.random(4)], 5000)
        end
    end
    StoryAPI.say(c.leader, ('You\'re a Patched Member of %s now. You don\'t work the door anymore - that\'s for prospects.'):format(c.club), 'success')

    local w = GMC.choose(c.leader, {
        { label = 'Put on my cut', value = 'wear', description = 'Wear the club\'s cut with the full back patch.' },
        { label = 'Later', value = 'later' },
    }, 'Here\'s your cut. Wear it right.')
    if res.test then
        StoryAPI.say('Test', ('Dry run - nothing saved. Would have put on cut %s.'):format(json.encode(CUTS[c.id])))
    elseif w == 'wear' and not putOnCut(c.id) then
        StoryAPI.say(c.leader, 'We\'ll get one sewn up in your size.')
    end
    L.me = StoryAPI.refreshState()
end

-- console test (gmcchurch): run the church scene at the clubhouse you're at
RegisterNetEvent('gmc_story:churchTest', function(i) church(i) end)

-- Talking to your own club's leader on party night (main.lua asks first).
-- Returns true if this handled the conversation.
function L.onShift() return shift ~= nil end

function L.clubTalk(i, st)
    local c = StoryAPI.clubs[i]
    L.me = st
    if st.rank == 1 and st.churchReady and not shift then church(i) return true end
    if not IsPartyNight(c, StoryAPI.now()) then return false end
    if st.rank ~= 1 then return false end
    if shift then
        local v = GMC.choose(c.leader, {
            { label = 'Back to work', value = 'keep' },
            { label = 'I\'m done for tonight', value = 'stop' },
        }, ('You\'re on the %s tonight.'):format(shift.kind))
        if v == 'stop' then stopShift('Alright. Go grab a beer - you earned one.') end
        return true
    end
    local v = GMC.choose(c.leader, {
        { label = 'Work the door', value = 'door', description = 'Search people at the door. Keep the cops out.' },
        { label = 'Work the bar', value = 'bar', description = 'Serve beer, liquor and food to the members.' },
        { label = 'Just here to party', value = 'party' },
    }, 'Party\'s on, prospect. Where do you want to be tonight?')
    if v == 'door' or v == 'bar' then
        local ok, msg = lib.callback.await('gmc_story:jobStart', false, i, v)
        if not ok then StoryAPI.say(c.leader, msg or 'Not now.', 'error') return true end
        CreateThread(function()
            if v == 'door' then doorShift(i) else barShift(i) end
            cleanupShift()
        end)
    elseif v == 'party' then
        StoryAPI.say(c.leader, 'Enjoy it. Next time you\'re working.')
    end
    return true
end

-- console test (gmcjob): start a shift without the rank / party checks; earns nothing
RegisterNetEvent('gmc_story:jobTest', function(i, kind)
    if shift then return end
    CreateThread(function()
        if kind == 'door' then doorShift(i) else barShift(i) end
        cleanupShift()
    end)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if shift then TriggerServerEvent('gmc_story:jobStop') end
    cleanupShift()
end)
