-- Prospect jobs at your own club's party:
--   door : people walk up wanting in. Pat them down, ask why they're here, then let them
--          in or turn them away. Some are undercover cops - let one in and you're done.
--   bar  : members walk up and order drinks and food. Get the order right.
-- The server decides who is a cop and what they're carrying, and hands out the rep.
local ESX = exports['es_extended']:getSharedObject()
local A = Config.Arc1

local REP_CAP = 30         -- most rep one party night of work can earn
local GAP = 12             -- seconds between guests / orders

local jobs = {}            -- src -> { kind, index, earned, pending, lastAt, pd, nextId }
local earnedOn = {}        -- identifier .. party day -> rep earned (survives quitting and restarting the shift)

local FIRST_M = { 'Cody', 'Travis', 'Wade', 'Dale', 'Earl', 'Luis', 'Marcus', 'Tyrone', 'Hank', 'Jesse', 'Ray', 'Billy', 'Kurt', 'Darnell', 'Victor', 'Shane' }
local FIRST_F = { 'Crystal', 'Tammy', 'Brandi', 'Destiny', 'Rosa', 'Kayla', 'Shawna', 'Leanne', 'Monique', 'Dottie' }
local LAST = { 'Dawson', 'Pruitt', 'Ochoa', 'Briggs', 'McCoy', 'Tate', 'Holloway', 'Reyes', 'Coyle', 'Barnes', 'Fenton', 'Lusk' }

local GUEST_M = { `a_m_m_hillbilly_01`, `a_m_m_hillbilly_02`, `a_m_m_salton_01`, `a_m_m_salton_03`, `a_m_m_salton_04`, `a_m_y_hipster_01`,
    `a_m_y_methhead_01`, `a_m_m_rurmeth_01`, `a_m_y_stwhi_01`, `a_m_y_stwhi_02`, `a_m_m_afriamer_01`, `a_m_y_salton_01` }
local GUEST_F = { `a_f_y_rurmeth_01`, `a_f_m_salton_01`, `a_f_y_hipster_01`, `a_f_y_hippie_01`, `a_f_m_fatwhite_01` }
-- cops nobody has met yet: a little too clean for a biker party
local NEW_COP = { `a_m_y_business_02`, `a_m_y_genstreet_02`, `a_m_y_downtown_01`, `a_m_m_business_01`, `a_f_y_business_02` }

local REAL_ANSWERS = {
    'My cousin rides with you guys. He said come by.',
    '%s said the party\'s open tonight.',
    'Just want a cold beer and some loud music, man.',
    'I\'m here with my girl - she knows half the club.',
    'I fix bikes over on Elysian. Couple of your guys told me to come.',
    'Heard this is the best party on this side of town.',
    'Same as every week. You new?',
}
local COP_ANSWERS = {
    'I\'m looking to talk to whoever runs things around here.',
    'Heard you guys can get... anything. Is that true?',
    'Just a big fan of motorcycles. All kinds. Love \'em.',
    'Who\'s in charge tonight? Just curious.',
    'The party? Oh - yeah. Yeah, the party. Definitely here for the party.',
    'You guys do business out of here, or...?',
}

-- what a pat-down turns up
local REAL_FINDS = { { 55, 'nothing' }, { 20, 'knife' }, { 10, 'gun' }, { 15, 'weed' } }
local COP_FINDS = { { 40, 'wire' }, { 20, 'badge' }, { 40, 'nothing' } }
local FIND_TEXT = {
    nothing = 'Clean. Nothing on them.',
    knife = 'A pocket knife. Plenty of people carry one.',
    gun = 'A loaded pistol tucked in the waistband.',
    weed = 'A bag of weed and a lighter.',
    wire = 'A wire taped under the shirt - a microphone.',
    badge = 'A police badge hidden in the boot.',
}

-- the bar menu
local MENU = {
    beer = { one = 'a beer', many = '%d beers' },
    whiskey = { one = 'a whiskey', many = '%d whiskeys' },
    tequila = { one = 'a tequila shot', many = '%d tequila shots' },
    burger = { one = 'a burger', many = '%d burgers' },
    wings = { one = 'some wings', many = '%d orders of wings' },
    nachos = { one = 'nachos', many = '%d plates of nachos' },
}
local MENU_KEYS = { 'beer', 'beer', 'beer', 'whiskey', 'tequila', 'burger', 'wings', 'nachos' } -- beer is popular
local WORDS = { [2] = 'two', [3] = 'three' }

local function pickWeighted(list)
    local r = math.random(100)
    for _, e in ipairs(list) do
        r = r - e[1]
        if r <= 0 then return e[2] end
    end
    return list[#list][2]
end

local function gameTime() return exports.gmc_time:GetTime() end

local function memberOf(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return nil end
    local ok, m = pcall(function() return exports.gmc_club:GetMember(x.identifier) end)
    return ok and m or nil, x
end

local function addRep(src, j, amount)
    local x = ESX.GetPlayerFromId(src)
    if not x or amount == 0 then return 0 end
    if j.test then return amount end -- console test shift: nothing is really awarded
    local key = x.identifier .. ':' .. tostring(j.pd)
    if amount > 0 then
        local room = REP_CAP - (earnedOn[key] or 0)
        if room <= 0 then return 0 end
        amount = math.min(amount, room)
        earnedOn[key] = (earnedOn[key] or 0) + amount
    end
    pcall(function() exports.gmc_club:AddRep(x.identifier, amount) end)
    return amount
end

local function orderText(items)
    local count, order = {}, {}
    for _, k in ipairs(items) do
        if not count[k] then order[#order + 1] = k end
        count[k] = (count[k] or 0) + 1
    end
    local parts = {}
    for _, k in ipairs(order) do
        parts[#parts + 1] = count[k] == 1 and MENU[k].one or MENU[k].many:format(count[k]):gsub('^%d+', WORDS[count[k]] or tostring(count[k]))
    end
    if #parts == 1 then return parts[1] end
    return table.concat(parts, ', ', 1, #parts - 1) .. ' and ' .. parts[#parts]
end

-- Start a shift. Only a prospect of this club, at the clubhouse, during the club's party.
lib.callback.register('gmc_story:jobStart', function(src, index, kind)
    local club = A.clubs[index]
    if not club or (kind ~= 'door' and kind ~= 'bar') then return false, 'No.' end
    local t = gameTime()
    if not IsPartyNight(club, t) then return false, 'Prospects work the parties. Come back on party night.' end
    local m = memberOf(src)
    if not m or m.clubId ~= club.id then return false, 'You don\'t ride with us.' end
    if m.rank ~= 1 then return false, m.rank == 0 and 'Hang-arounds just hang around. Prospects work the parties.' or 'Patched members don\'t work the door. That\'s what prospects are for.' end
    if not StoryNearClub(src, club, 30.0) then return false, 'Get over here first.' end
    jobs[src] = { kind = kind, index = index, pd = GmcTime.PartyDay(t), lastAt = os.time() - GAP + 4, nextId = 1 }
    return true
end)

RegisterNetEvent('gmc_story:jobStop', function() jobs[source] = nil end)
AddEventHandler('playerDropped', function() jobs[source] = nil end)

-- The next guest at the door or customer at the bar (the same one until you deal with them).
lib.callback.register('gmc_story:jobNext', function(src)
    local j = jobs[src]
    if not j then return { over = 'You\'re not on a shift.' } end
    local club = A.clubs[j.index]
    if not j.test and not IsPartyNight(club, gameTime()) then jobs[src] = nil return { over = 'The party\'s over. Good work tonight, prospect.' } end
    if not StoryNearClub(src, club, 40.0) then jobs[src] = nil return { over = 'You walked off the job.' } end
    if j.pending then return j.pending.public end
    local wait = GAP - (os.time() - j.lastAt)
    if wait > 0 then return { wait = wait } end

    local id = j.nextId
    j.nextId = id + 1
    local g
    if j.kind == 'door' then
        local cop = math.random() < 0.3
        local female = math.random() < 0.3
        local p = { id = id }
        g = { cop = cop, issued = os.time() }
        if cop then
            local copId, copName
            if math.random() < 0.5 then
                local ok, a, b = pcall(function() return exports.gmc_undercover:RandomCop() end)
                if ok then copId, copName = a, b end
            end
            if copId then
                p.copId, p.name = copId, copName
            else
                p.model = NEW_COP[math.random(#NEW_COP)]
                p.name = FIRST_M[math.random(#FIRST_M)] .. ' ' .. LAST[math.random(#LAST)]
            end
            p.answer = math.random() < 0.3 and REAL_ANSWERS[math.random(#REAL_ANSWERS)] or COP_ANSWERS[math.random(#COP_ANSWERS)]
            g.find = pickWeighted(COP_FINDS)
            g.copId = copId
        else
            p.model = female and GUEST_F[math.random(#GUEST_F)] or GUEST_M[math.random(#GUEST_M)]
            p.name = (female and FIRST_F[math.random(#FIRST_F)] or FIRST_M[math.random(#FIRST_M)]) .. ' ' .. LAST[math.random(#LAST)]
            p.answer = REAL_ANSWERS[math.random(#REAL_ANSWERS)]
            g.find = pickWeighted(REAL_FINDS)
        end
        p.answer = p.answer:format(club.leader)
        p.find = FIND_TEXT[g.find]
        p.seed = math.random(1, 99999)
        g.public = p
    else
        local items = {}
        for _ = 1, math.random(1, 3) do items[#items + 1] = MENU_KEYS[math.random(#MENU_KEYS)] end
        local p = { id = id, slot = math.random(1, 12), order = orderText(items), items = items }
        g = { items = items, issued = os.time(), public = p }
    end
    j.pending = g
    return g.public
end)

local function sameOrder(want, got)
    if type(got) ~= 'table' or #got ~= #want then return false end
    local c = {}
    for _, k in ipairs(want) do c[k] = (c[k] or 0) + 1 end
    for _, k in ipairs(got) do
        if not c[k] or c[k] == 0 then return false end
        c[k] = c[k] - 1
    end
    return true
end

-- What you did with them. door: answer = { decision = 'in' | 'out', searched = bool }
--                         bar : answer = { 'beer', 'burger', ... } (what you served)
lib.callback.register('gmc_story:jobResult', function(src, id, answer)
    local j = jobs[src]
    if not j or not j.pending or j.pending.public.id ~= id then return nil end
    local g = j.pending
    j.pending = nil
    j.lastAt = os.time()
    local club = A.clubs[j.index]
    local res = { rep = 0 }

    if j.kind == 'door' then
        local decision = type(answer) == 'table' and answer.decision
        local searched = type(answer) == 'table' and answer.searched == true
        if g.cop then
            if decision == 'in' then
                res.rep = addRep(src, j, -20)
                res.who, res.msg = club.leader, ('%s was a COP. You let a cop into my house! Get off my door - we\'ll talk about this.'):format(g.public.name)
                res.fired = true
                jobs[src] = nil
                if not j.test then
                    local x = ESX.GetPlayerFromId(src)
                    if x then
                        local ok, r = pcall(function() return exports.gmc_club:AddStrike(x.identifier, 'You let a cop into the clubhouse.') end)
                        res.strike = ok and r or nil
                    end
                end
            else
                res.rep = addRep(src, j, 12)
                res.who, res.msg = club.leader, ('Word just came back - %s is a cop. Good eye, prospect.'):format(g.public.name)
                if g.copId and not j.test then
                    local x = ESX.GetPlayerFromId(src)
                    if x then pcall(function() exports.gmc_undercover:Burn(x.identifier, g.copId) end) end
                end
            end
        else
            if decision == 'in' then
                if g.find == 'gun' and (searched or math.random() < 0.5) then
                    res.rep = addRep(src, j, -4)
                    res.who, res.msg = club.leader, searched and 'You KNEW they had a gun and let them in? Use your head.'
                        or 'Somebody you let in just pulled a gun inside. Search people, prospect.'
                else
                    res.rep = addRep(src, j, searched and 3 or 2)
                    res.who, res.msg = 'Door', ('%s is in.'):format(g.public.name)
                end
            else
                if g.find == 'gun' and searched then
                    res.rep = addRep(src, j, 2)
                    res.who, res.msg = 'Door', 'Nobody needs a loaded gun at the party. Good call.'
                else
                    res.rep = addRep(src, j, -2)
                    res.who, res.msg = club.leader, ('You turned away %s? They\'re a regular. Don\'t scare off the guests.'):format(g.public.name)
                end
            end
        end
    else
        local late = os.time() - g.issued > 60
        if sameOrder(g.items, answer) then
            res.rep = addRep(src, j, late and 1 or 2)
            local tip = late and 0 or math.random(5, 25)
            if tip > 0 and not j.test then
                local x = ESX.GetPlayerFromId(src)
                if x then x.addAccountMoney('money', tip, 'Bar tip') end
            end
            res.tip = tip
            res.ok = true
            res.msg = late and 'Took you long enough.' or nil
        else
            res.rep = addRep(src, j, -1)
            res.ok = false
            res.msg = ('That ain\'t what I ordered. I said %s.'):format(g.public.order)
        end
    end
    return res
end)

-- console: gmcjob <playerId> <clubIndex> door|bar   (test a shift: no rank / party checks, no rep or tips paid)
RegisterCommand('gmcjob', function(src, args)
    if src ~= 0 then return end
    local pid, index, kind = tonumber(args[1]), tonumber(args[2]), args[3]
    if not pid or not A.clubs[index or 0] or (kind ~= 'door' and kind ~= 'bar') then
        print('[gmc_story] usage: gmcjob <playerId> <clubIndex 1-' .. #A.clubs .. '> door|bar') return
    end
    jobs[pid] = { kind = kind, index = index, pd = 0, lastAt = os.time() - GAP + 4, nextId = 1, test = true }
    TriggerClientEvent('gmc_story:jobTest', pid, index, kind)
    print(('[gmc_story] test %s shift for player %d at %s'):format(kind, pid, A.clubs[index].club))
end, true)


-- Church: the members vote on patching in a prospect (at your own clubhouse).
local churchTest = {} -- src -> 'pass' | 'fail' (console dry run: nobody's rank changes)
RegisterCommand('gmcchurch', function(src, a)
    if src ~= 0 then return end
    local pid, ci = tonumber(a[1]), tonumber(a[2])
    if not pid or not A.clubs[ci or 0] then print('usage: gmcchurch <playerId> <clubIndex> [fail]') return end
    churchTest[pid] = a[3] == 'fail' and 'fail' or 'pass'
    TriggerClientEvent('gmc_story:churchTest', pid, ci)
end, true)

lib.callback.register('gmc_story:church', function(src, clubIndex)
    if churchTest[src] then
        local t = churchTest[src]
        churchTest[src] = nil
        return t == 'pass' and { pass = true, yes = 5, no = 1, test = true } or { pass = false, yes = 2, no = 4, test = true }
    end
    local club = A.clubs[clubIndex]
    local x = ESX.GetPlayerFromId(src)
    if not club or not x then return nil, 'No.' end
    local m = exports.gmc_club:GetMember(x.identifier)
    if not m or m.clubId ~= club.id then return nil, "You don't ride with us." end
    if not StoryNearClub(src, club, 30) then return nil, 'Church is at the clubhouse.' end
    local ok, res, why = pcall(function() return exports.gmc_club:ChurchVote(x.identifier) end)
    if not ok then return nil, 'Church is off today.' end
    return res, why
end)
