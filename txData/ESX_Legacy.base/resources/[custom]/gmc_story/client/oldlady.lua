-- ===========================================================================
-- OLD LADIES (2026-12-05). Talk to the women at the clubhouses for real: what you say
-- lands differently depending on who she is. Get it right and she may offer to be
-- your property - your old lady. Then she's yours to look after: she needs money and
-- your time, or she walks. Call her from the phone (Clubs > Your old lady): she rides
-- on the back of your bike, comes to the parties with you, and patches you up.
-- Some of the women already belong to a member. Push it with one of them and the
-- club deals with you.
-- ===========================================================================
local KINDS = { 'loyal', 'gold', 'wild', 'tough' }
local MEN = { 'Tank', 'Boomer', 'Diesel', 'Hoss', 'Moose', 'Bulldog', 'Gator', 'Shovel' }
local info = {} -- ped -> { kind, taken, interest, rounds }

local function say(name, text, kind) GMC.notify(name, text, kind or 'inform', 9000) end

-- what you can say, and how each kind of woman takes it: { change, her answer }
local TALK = {
    looks = { label = 'Tell her she looks good tonight',
        loyal = { 8, '"Sweet talker. Say it like you mean it."' }, gold = { 5, '"I know. Tell me something I don\'t know."' },
        wild = { 10, '"Oh yeah? Keep looking, cowboy."' }, tough = { -6, '"I\'m not a bike on a showroom floor, honey."' } },
    ask = { label = 'Ask about her - where she\'s from, how she ended up here',
        loyal = { 15, '"Grapeseed. Ran off with a rider at seventeen. Long story... you really want it?"' },
        gold = { 0, '"Here and there. Mostly where the money is."' },
        wild = { -4, '"Ugh, what is this, a job interview? Buy me a drink."' },
        tough = { 10, '"Rode my own bike till some idiot put me in a ditch. I still ride better than half these guys."' } },
    drink = { label = 'Buy her a drink ($10)', cost = 10,
        loyal = { 6, '"Thanks. That\'s sweet."' }, gold = { 12, '"Now we\'re talking. Top shelf next time."' },
        wild = { 15, '"Yes! Shots! Keep \'em coming!"' }, tough = { 4, '"Beer. Not that fruity crap."' } },
    bikes = { label = 'Talk bikes',
        loyal = { 2, '"He talks about bikes all night too. You guys are all the same."' }, gold = { -6, '"Is your bike paid off? No? Then don\'t talk to me about it."' },
        wild = { 4, '"Is it fast? I like fast."' }, tough = { 16, '"Finally, somebody who knows what a primary chain is. What are you running?"' } },
    brag = { label = 'Brag about the money you\'re making',
        loyal = { -10, '"Money talk. Every guy in here\'s rich after three beers."' }, gold = { 16, '"Oh really? Tell me more about that."' },
        wild = { 2, '"Then why am I still thirsty?"' }, tough = { -8, '"Nobody likes a show-off. Especially in here."' } },
    joke = { label = 'Crack a joke',
        loyal = { 5, '"Ha. Okay, that was funny."' }, gold = { -2, '"...Was that supposed to be funny?"' },
        wild = { 12, '"HA! Oh my god. Okay, you\'re alright."' }, tough = { 6, '"Heh. Dumb. I like it."' } },
    ride = { label = 'Ask her to take a ride with you some time', minInterest = 35,
        loyal = { 12, '"Just us? Yeah... I\'d like that."' }, gold = { 6, '"Depends on the bike. And where we\'re going for dinner."' },
        wild = { 14, '"Tonight? Let\'s go RIGHT now."' }, tough = { 12, '"Only if I don\'t have to hold on to you for dear life."' } },
}
local PROPOSE = {
    loyal = '"I\'ve been waiting for somebody who actually listens. I\'d wear your name on my back. But you look after me - you hear?"',
    gold = '"You know what? I could be your old lady. I\'m expensive. But I\'m worth it."',
    wild = '"Screw it - make me your old lady! Just don\'t ever let it get boring."',
    tough = '"I don\'t say this often. I\'d ride on the back of your bike. Don\'t make me regret it."',
}

local function infoFor(ped)
    local i = info[ped]
    if not i then
        i = { kind = KINDS[math.random(#KINDS)], interest = 0, rounds = 0 }
        if math.random() < 0.35 then i.taken = MEN[math.random(#MEN)] end
        info[ped] = i
    end
    return i
end

-- she's already somebody's: walk away, or don't
local function takenTalk(ped, w, i)
    local c = StoryAPI.clubs[w.club]
    say(w.name, ('"I\'m %s\'s old lady. See the patch? Walk away, honey."'):format(i.taken))
    local pick = GMC.choose(w.name, {
        { label = 'Apologize and back off', value = 'off' },
        { label = 'Keep pushing', value = 'push', description = 'She belongs to a member. The club won\'t take that lightly.' },
    })
    if pick ~= 'push' then return end
    say(w.name, ('"%s! This guy won\'t leave me alone!"'):format(i.taken), 'error')
    if c then
        TriggerServerEvent('gmc_story:assault', c.id, false)
        GMC.provoke('club:' .. c.id, 'hit')
    end
end

function WomanTalk(ped, w)
    local i = infoFor(ped)
    TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1500)
    TaskLookAtEntity(ped, PlayerPedId(), 8000, 2048, 3)
    if i.taken then return takenTalk(ped, w, i) end
    local mine = OldLady and OldLady.data
    if mine and mine.name then
        if math.random() < 0.5 then say(w.name, ('"Aren\'t you %s\'s man? She\'d scratch my eyes out."'):format(mine.name)) return end
    end
    say(w.name, i.interest >= 40 and '"Back again? Hey, you."' or '"Hey. You with the club?"')
    for _ = 1, 3 do
        local opts = {}
        for id, t in pairs(TALK) do
            if not t.minInterest or i.interest >= t.minInterest then opts[#opts + 1] = { label = t.label, value = id } end
        end
        table.sort(opts, function(a, b) return a.label < b.label end)
        opts[#opts + 1] = { label = 'That\'s all - see you around', value = 'bye' }
        local pick = GMC.choose(('%s (%s)'):format(w.name, i.interest >= 60 and 'into you' or (i.interest >= 30 and 'warming up' or (i.interest < 0 and 'not impressed' or 'sizing you up'))), opts)
        if not pick or pick == 'bye' then return end
        local t = TALK[pick]
        if t.cost then
            local ok, msg = lib.callback.await('gmc_story:womanDrink', false)
            if not ok then say(w.name, msg or '"Broke? Cute."', 'error') return end
        end
        local r = t[i.kind]
        -- saying the same thing twice in a row is boring
        local change = r[1]
        if i.last == pick then change = math.min(change, 0) - 3 end
        i.last = pick
        i.interest = i.interest + change + math.random(-2, 2)
        i.rounds = i.rounds + 1
        say(w.name, r[2], change > 0 and 'success' or (change < 0 and 'error' or 'inform'))
        if i.interest <= -15 then say(w.name, '"We\'re done here."', 'error') return end
        if i.interest >= 70 and i.rounds >= 4 and not (OldLady and OldLady.data) then
            Wait(1200)
            say(w.name, PROPOSE[i.kind], 'success')
            local yes = GMC.choose(('%s wants to be your old lady'):format(w.name), {
                { label = 'Yes - you\'re my property now', value = true,
                  description = 'She wears your name. You look after her: money, time, the parties. Neglect her and she leaves.' },
                { label = 'Not ready for that', value = false },
            })
            if yes then
                local comps = {}
                for k = 0, 11 do comps[#comps + 1] = { k, GetPedDrawableVariation(ped, k), GetPedTextureVariation(ped, k) } end
                local ok, msg = lib.callback.await('gmc_story:claimWoman', false, w.name, i.kind, comps)
                if ok then
                    say(w.name, ('She grins and turns around: her cut says PROPERTY OF %s. Call her from your phone (Clubs > Your old lady).'):format(GetPlayerName(PlayerId()):upper()), 'success')
                    if OldLady then OldLady.refresh() end
                    SetPedAsNoLongerNeeded(ped)
                    DeleteEntity(ped)
                else
                    say(w.name, msg or 'Not now.', 'error')
                end
            else
                say(w.name, '"Your loss, sweetheart."')
                i.interest = 40
            end
            return
        end
    end
end

-- ------------------------------------------------------------------ your old lady
OldLady = { data = nil, ped = nil }
local MODEL = `g_f_y_lost_01`

function OldLady.refresh()
    OldLady.data = lib.callback.await('gmc_story:oldLady', false)
end

local function dismiss(silent)
    local p = OldLady.ped
    OldLady.ped = nil
    if p and DoesEntityExist(p) then
        RemovePedFromGroup(p)
        TaskWanderStandard(p, 10.0, 10)
        SetTimeout(15000, function() if DoesEntityExist(p) then DeleteEntity(p) end end)
    end
    if not silent and OldLady.data then say(OldLady.data.name, '"See you at home, baby."') end
end

local function callHer()
    local d = OldLady.data
    if OldLady.ped and DoesEntityExist(OldLady.ped) then say(d.name, '"I\'m right here, baby."') return end
    if d.away then say(d.name, d.away, 'error') return end
    local me = PlayerPedId()
    if not StoryAPI.loadModel(MODEL, 5000) then return end
    local back = GetOffsetFromEntityInWorldCoords(me, 0.0, -8.0, 0.0)
    local ok, spot = GetSafeCoordForPed(back.x, back.y, back.z, true, 16)
    if not ok then spot = back end
    local ped = CreatePed(4, MODEL, spot.x, spot.y, spot.z, GetEntityHeading(me), false, true)
    for _, c in ipairs(d.comps or {}) do SetPedComponentVariation(ped, c[1], c[2], c[3], 2) end
    SetEntityAsMissionEntity(ped, true, true)
    SetPedAsGroupMember(ped, GetPedGroupIndex(me))
    SetPedNeverLeavesGroup(ped, true)
    SetPedCanBeTargetted(ped, false)
    SetPedRelationshipGroupHash(ped, GetPedRelationshipGroupHash(me))
    SetModelAsNoLongerNeeded(MODEL)
    OldLady.ped = ped
    say(d.name, ({ '"On my way, baby."', '"About time you called."', '"Where we riding?"' })[math.random(3)], 'success')
end

function OldLadyMenu()
    OldLady.refresh()
    local d = OldLady.data
    if not d then say('Old lady', 'You don\'t have one. Talk to the women at the clubhouses - really talk.') return end
    local here = OldLady.ped and DoesEntityExist(OldLady.ped)
    local opts = {
        here and { label = 'Send her home', value = 'home' } or { label = 'Call her to you', value = 'call', description = 'She comes to you and rides on the back of your bike.' },
        { label = 'Give her $100', value = 100 },
        { label = 'Give her $300', value = 300 },
    }
    if here then opts[#opts + 1] = { label = 'Ask her to patch you up', value = 'heal', description = 'Once a day.' } end
    opts[#opts + 1] = { label = 'Let her go', value = 'release', description = 'She takes her patch off. For good.' }
    local mood = d.happy >= 70 and 'happy' or (d.happy >= 40 and 'okay' or (d.happy >= 20 and 'unhappy' or 'about to leave you'))
    local pick = GMC.choose(('%s - your old lady (%s)'):format(d.name, mood), opts,
        ('She needs you to look after her: money now and then, and time together. Right now she\'s %s.'):format(mood))
    if not pick then return end
    if pick == 'call' then callHer()
    elseif pick == 'home' then dismiss()
    elseif pick == 'release' then
        local ok = lib.callback.await('gmc_story:oldLadyCare', false, 'release')
        if ok then dismiss(true) say(d.name, '"Fine. Your loss." She peels the patch off and walks away.', 'error') OldLady.data = nil end
    else
        local ok, msg = lib.callback.await('gmc_story:oldLadyCare', false, pick)
        if ok and pick == 'heal' then
            local me = PlayerPedId()
            SetEntityHealth(me, math.min(GetEntityMaxHealth(me), GetEntityHealth(me) + 50))
        end
        say(d.name, msg or 'Not now.', ok and 'success' or 'error')
        OldLady.refresh()
    end
end

exports('OldLadyRow', function()
    OldLady.refresh()
    local d = OldLady.data
    if not d then return { label = 'Your old lady: none', info = 'Talk to the women at the clubhouses' } end
    local mood = d.happy >= 70 and 'happy' or (d.happy >= 40 and 'okay' or (d.happy >= 20 and 'unhappy' or 'about to leave you'))
    return { label = 'Your old lady: ' .. d.name, info = ('She\'s %s - call her, give her money'):format(mood), act = OldLadyMenu }
end)

-- time together counts; if she gets hurt she has to recover
CreateThread(function()
    Wait(8000)
    OldLady.refresh()
    local together = 0
    while true do
        Wait(60000)
        local p = OldLady.ped
        if p and DoesEntityExist(p) then
            if IsEntityDead(p) then
                OldLady.ped = nil
                lib.callback.await('gmc_story:oldLadyCare', false, 'hurt')
                say(OldLady.data and OldLady.data.name or 'Your old lady', 'She got hurt bad. She\'s at Pillbox - she won\'t forgive you for a while.', 'error')
                SetTimeout(20000, function() if DoesEntityExist(p) then DeleteEntity(p) end end)
            elseif #(GetEntityCoords(p) - GetEntityCoords(PlayerPedId())) < 25.0 then
                together = together + 1
                if together >= 5 then together = 0 lib.callback.await('gmc_story:oldLadyCare', false, 'time') end
            end
        end
    end
end)

RegisterNetEvent('gmc_story:oldLadyLeft', function(name, why)
    dismiss(true)
    OldLady.data = nil
    say(name, why, 'error')
end)
RegisterNetEvent('gmc_story:oldLadyMood', function(name, text) say(name, text, 'warning') end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and OldLady.ped and DoesEntityExist(OldLady.ped) then DeleteEntity(OldLady.ped) end
end)
