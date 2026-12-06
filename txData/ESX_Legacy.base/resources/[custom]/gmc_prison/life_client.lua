-- gmc_prison: PRISON LIFE, client side (2026-12-06).
-- Your cell: Bolingbroke has no inside in this game, so the cell block is the holding-cell
-- block of the Mission Row station interior (interior 137473, its position 442.4 -985.1 29.9
-- read in game with gmcat). The cells themselves are found in game every time: the cell gate
-- props, which side of each gate is the small closed room (rays), and a floor under it.
-- Nothing here is a typed-in spot.
--  * lockdown 22:00-06:00 game time: everybody in their cell, the gate locked
--  * the rest of the day: your cell, the pod (the walkway outside the cells) or the yard
--  * Interact (A / E): in the block -> your menu; next to an inmate in the yard -> deal with him;
--    at the yard's gate spot -> back to the block
local L = Config.Life
local BLOCK_ID = 137473
local BLOCK_AT = vector3(442.4, -985.1, 29.9)
local GATE_MODELS = { `v_ilev_ph_cellgate`, `v_ilev_ph_cellgate02` }

local block = nil      -- { cells = { { spot, heading, pod, gate, door } } } once found
local myCell = nil     -- index into block.cells
local inBlock, inCell = false, false
local mates = {}       -- cellmates' peds
local lockWarnAt = 0
local breakingOut = false -- (2026-12-06) cut out of the cell with a guard's help: the guards don't put you back

local function inJail()
    if GetResourceState('gmc_law') ~= 'started' then return false end
    local ok, yes = pcall(function() return exports.gmc_law:InJail() end)
    return ok and yes
end
local function lockdown()
    local t = GlobalState.gmcTime
    if not t then return false end
    return t.hour >= L.lockdown.from or t.hour < L.lockdown.to
end
local function helpText(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end
local function setBlockState(v)
    inBlock = v
    LocalPlayer.state:set('gmcInBlock', v, false)
end

-- ------------------------------------------------------------------ find the cells (in game)
local function hitDist(a, b)
    local h = StartExpensiveSynchronousShapeTestLosProbe(a.x, a.y, a.z, b.x, b.y, b.z, 1, PlayerPedId(), 7)
    local _, hit, pos = GetShapeTestResult(h)
    if hit == 1 or hit == true then return #(pos - a), pos end
    return nil
end
local function floorUnder(p)
    local d, pos = hitDist(p, p - vector3(0.0, 0.0, 3.5))
    if d and GetInteriorAtCoords(pos.x, pos.y, pos.z + 0.5) == BLOCK_ID then return pos end
end
-- how closed-in a spot is: the sum of distances to walls in 3 directions (not back to the gate)
local function roominess(p, out, side)
    local total = 0.0
    for _, dir in ipairs({ out, side, -side }) do
        total = total + (hitDist(p, p + dir * 8.0) or 8.0)
    end
    return total
end

local function findCells()
    local found = {}
    for _, obj in ipairs(GetGamePool('CObject')) do
        local m = GetEntityModel(obj)
        for _, gm in ipairs(GATE_MODELS) do
            if m == gm and #(GetEntityCoords(obj) - BLOCK_AT) < 60.0 then found[#found + 1] = obj end
        end
    end
    local cells = {}
    for _, obj in ipairs(found) do
        local mn, mx = GetModelDimensions(GetEntityModel(obj))
        local c = GetOffsetFromEntityInWorldCoords(obj, (mn.x + mx.x) / 2, (mn.y + mx.y) / 2, (mn.z + mx.z) / 2)
        local side, fwd = GetEntityMatrix(obj)
        local a, b = c + fwd * 1.6, c - fwd * 1.6
        local fa, fb = floorUnder(a), floorUnder(b)
        if fa and fb then
            local ra, rb = roominess(a, fwd, side), roominess(b, -fwd, side)
            local cellP, podP, inDir
            if ra < rb then cellP, podP, inDir = fa, fb, fwd else cellP, podP, inDir = fb, fa, -fwd end
            if math.abs(ra - rb) > 3.0 then
                cells[#cells + 1] = { spot = cellP, pod = podP, heading = GetHeadingFromVector_2d(-inDir.x, -inDir.y),
                    gate = GetEntityCoords(obj), model = GetEntityModel(obj) }
            else
                print(('[gmc_prison] cell gate at %.1f %.1f: both sides look alike (%.1f / %.1f), skipped'):format(c.x, c.y, ra, rb))
            end
        else
            print(('[gmc_prison] cell gate at %.1f %.1f: no floor on %s'):format(c.x, c.y, fa and 'one side' or 'either side'))
        end
    end
    print(('[gmc_prison] cell block: %d gates seen, %d cells checked out'):format(#found, #cells))
    return cells
end

local function doorFor(i)
    local c = block.cells[i]
    if not c.door then
        c.door = GetHashKey(('gmc_cell_%d'):format(i))
        if not IsDoorRegisteredWithSystem(c.door) then AddDoorToSystem(c.door, c.model, c.gate.x, c.gate.y, c.gate.z, false, false, false) end
    end
    return c.door
end
local function lockMyGate(locked)
    if not block or not myCell then return end
    local d = doorFor(myCell)
    DoorSystemSetDoorState(d, locked and 1 or 0, false, true)
end

local function clearMates()
    for _, p in ipairs(mates) do if DoesEntityExist(p) then DeleteEntity(p) end end
    mates = {}
end
local function fillMates()
    clearMates()
    for i, c in ipairs(block.cells) do
        if i ~= myCell and #mates < 4 and math.random() < 0.7 then
            local m = Config.InmateModels[math.random(#Config.InmateModels)]
            lib.requestModel(m, 5000)
            local p = CreatePed(4, m, c.spot.x, c.spot.y, c.spot.z, c.heading, false, true)
            SetModelAsNoLongerNeeded(m)
            SetBlockingOfNonTemporaryEvents(p, true)
            SetPedCanRagdoll(p, false)
            TaskStartScenarioInPlace(p, math.random() < 0.5 and 'WORLD_HUMAN_LEANING' or 'WORLD_HUMAN_SMOKING', 0, true)
            mates[#mates + 1] = p
        end
    end
end

-- put me in the block: in my cell (cell = true) or out in the pod
local function toBlock(cell)
    local me = PlayerPedId()
    setBlockState(true) -- before the move, so gmc_law doesn't call it a breakout
    DoScreenFadeOut(600)
    while not IsScreenFadedOut() do Wait(0) end
    FreezeEntityPosition(me, true)
    SetEntityCoordsNoOffset(me, BLOCK_AT.x, BLOCK_AT.y, BLOCK_AT.z, false, false, false)
    PinInteriorInMemory(BLOCK_ID)
    local t = GetGameTimer()
    while not IsInteriorReady(BLOCK_ID) and GetGameTimer() - t < 8000 do Wait(100) end
    t = GetGameTimer()
    while GetGameTimer() - t < 3000 do RequestCollisionAtCoord(BLOCK_AT.x, BLOCK_AT.y, BLOCK_AT.z) Wait(100) end
    if not block or #block.cells == 0 then
        local cells = {}
        t = GetGameTimer()
        while #cells == 0 and GetGameTimer() - t < 8000 do cells = findCells() if #cells == 0 then Wait(1000) end end
        if #cells > 0 then block = { cells = cells } end
    end
    if not block then
        print('[gmc_prison] the cell block did not check out (no cell gates / floors) - back to the yard')
        setBlockState(false)
        FreezeEntityPosition(me, false)
        exports.gmc_law:ToYard()
        GMC.notify('Guard', 'Cell block\'s shut for a shakedown. You stay in the yard.', 'error')
        return false
    end
    myCell = myCell or math.random(#block.cells)
    local c = block.cells[myCell]
    local at = cell and c.spot or c.pod
    SetEntityCoordsNoOffset(me, at.x, at.y, at.z + 0.05, false, false, false)
    SetEntityHeading(me, cell and c.heading or (c.heading + 180.0) % 360.0)
    FreezeEntityPosition(me, false)
    inCell = cell
    lockMyGate(cell and lockdown())
    fillMates()
    DoScreenFadeIn(600)
    return true
end

local function leaveBlock()
    clearMates()
    lockMyGate(false)
    inCell = false
    exports.gmc_law:ToYard()
    setBlockState(false)
end

-- ------------------------------------------------------------------ menus
local function plural(n, unit) return ('%d %s%s'):format(n, unit, n == 1 and '' or 's') end
local function stashText(g)
    local parts = {}
    for _, k in ipairs({ 'cigs', 'weed', 'meth', 'coke' }) do
        if (g[k] or 0) > 0 then parts[#parts + 1] = ('%s: %s'):format(L.labels[k], plural(g[k], L.units[k])) end
    end
    return #parts > 0 and table.concat(parts, ', ') or 'Nothing. Your mattress is clean.'
end

local function smoke()
    if not lib.callback.await('gmc_prison:smoke', false) then GMC.notify('Cigarettes', 'You\'re out.', 'error') return end
    local me = PlayerPedId()
    TaskStartScenarioInPlace(me, 'WORLD_HUMAN_SMOKING', 0, true)
    SetEntityHealth(me, math.min(GetEntityMaxHealth(me), GetEntityHealth(me) + 15))
    Wait(12000)
    ClearPedTasks(me)
end

local function commissary()
    local n = GMC.choose('Commissary', {
        { label = ('1 pack  ($%d)'):format(L.cigPrice), value = 1 },
        { label = ('5 packs  ($%d)'):format(L.cigPrice * 5), value = 5 },
        { label = ('10 packs  ($%d)'):format(L.cigPrice * 10), value = 10 },
    }, 'Cigarettes are money in here. Off your books (your bank).')
    if not n then return end
    local ok, msg = lib.callback.await('gmc_prison:commissary', false, n)
    GMC.notify('Commissary', msg, ok and 'success' or 'error')
end

local function smuggle()
    local item = GMC.choose('Get something brought in', {
        { label = 'Weed', value = 'weed', description = ('From your stash outside, or $%d a bag. Plus $%d for the guard.'):format(L.buy.weed, L.bribe) },
        { label = 'Meth', value = 'meth', description = ('From your stash outside, or $%d a bag. Plus $%d for the guard.'):format(L.buy.meth, L.bribe) },
        { label = 'Coke', value = 'coke', description = ('From your stash outside, or $%d a bag. Plus $%d for the guard.'):format(L.buy.coke, L.bribe) },
    })
    if not item then return end
    local qty = GMC.choose(L.labels[item] .. ': how much?', {
        { label = '1 bag', value = 1 }, { label = '3 bags', value = 3 }, { label = ('%d bags'):format(L.smuggleMax), value = L.smuggleMax },
    }, ('%d%% of packages get caught at the gate (+%d min).'):format(L.caughtChance, L.caughtSeconds // 60))
    if not qty then return end
    local ok, msg = lib.callback.await('gmc_prison:smuggle', false, item, qty)
    GMC.notify('Guard on the take', msg, ok and 'success' or 'error', 10000)
end

-- (2026-12-06) bribe a guard to bring you the tools to break out
local function bribeGuard()
    local B = L.breakout
    local choices = {}
    for i, o in ipairs(B.offers) do
        choices[#choices + 1] = { label = ('Offer $%s'):format(tostring(o.cash):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')), value = i,
            description = i == 1 and 'Cheap. Most guards will say no.' or (i == #B.offers and 'Hard to turn down.' or 'Real money.') }
    end
    local v = GMC.choose('Lean on a guard', choices, 'Quietly ask a guard to bring you what you need to get out. If he says no, he might write you up.')
    if not v then return end
    local ok, msg = lib.callback.await('gmc_prison:bribeGuard', false, v)
    GMC.notify('Guard', msg or 'Not now.', ok and 'success' or 'error', 10000)
end
local function cutOut()
    if not lockdown() then GMC.notify('Not yet', 'Wait for lights-out. Nobody counts bunks at night.', 'error') return end
    if not inCell then GMC.notify('Not here', 'You need to be in your cell, behind your gate.', 'error') return end
    if not lib.callback.await('gmc_prison:useKit', false) then GMC.notify('Not yet', 'You don\'t have anything to cut with.', 'error') return end
    local me = PlayerPedId()
    TaskStartScenarioInPlace(me, 'WORLD_HUMAN_WELDING', 0, true)
    GMC.notify('Bolt cutters', 'Working the hinge pins on your gate, slow and quiet...', 'inform', 8000)
    Wait(9000)
    ClearPedTasks(me)
    breakingOut = true
    inCell = false
    lockMyGate(false)
    print('[gmc_prison] cut out of the cell - breaking out')
    GMC.notify('Gate\'s open', 'Change into the street clothes and walk out like you belong. The guard on the desk won\'t look up.', 'success', 10000)
end

local function blockMenu()
    local g = (lib.callback.await('gmc_prison:goods', false) or {}).goods or {}
    local locked = lockdown()
    local choices = {}
    if locked then
        choices[#choices + 1] = { label = 'Lockdown', value = 'none', description = ('Gate\'s locked until %02d:00.'):format(L.lockdown.to) }
    else
        choices[#choices + 1] = { label = 'Go out to the yard', value = 'yard' }
        if inCell then choices[#choices + 1] = { label = 'Step out into the pod', value = 'pod' }
        else choices[#choices + 1] = { label = 'Go in your cell', value = 'cell' } end
        choices[#choices + 1] = { label = 'Commissary (cigarettes)', value = 'commissary' }
    end
    choices[#choices + 1] = { label = 'Your stash', value = 'stash', description = stashText(g) }
    choices[#choices + 1] = { label = 'Get something smuggled in', value = 'smuggle' }
    if (g.cigs or 0) > 0 then choices[#choices + 1] = { label = 'Smoke a cigarette', value = 'smoke' } end
    if (g.kit or 0) > 0 then
        choices[#choices + 1] = { label = 'Cut out of your cell', value = 'cut', description = locked and 'Lights are out. Now or never.' or 'Wait for lights-out.' }
    elseif not breakingOut then
        choices[#choices + 1] = { label = 'Lean on a guard (get out)', value = 'bribe', description = 'Pay a guard to bring you what you need to break out.' }
    end
    local v = GMC.choose(inCell and 'Your cell' or 'The pod', choices)
    if v == 'yard' then leaveBlock()
    elseif v == 'pod' then toBlock(false)
    elseif v == 'cell' then toBlock(true)
    elseif v == 'commissary' then commissary()
    elseif v == 'smuggle' then smuggle()
    elseif v == 'smoke' then smoke()
    elseif v == 'bribe' then bribeGuard()
    elseif v == 'cut' then cutOut()
    elseif v == 'stash' then GMC.notify('Your stash', stashText(g), 'inform', 9000) end
end

local function nearInmate()
    local me = GetEntityCoords(PlayerPedId())
    local best, bestD = nil, 2.2
    for _, e in ipairs(PrisonPeople and PrisonPeople() or {}) do
        local p = e.ped
        if p and DoesEntityExist(p) and not IsPedDeadOrDying(p, true) and not PrisonIsKO(p) and not IsPedInCombat(p, 0) then
            local d = #(GetEntityCoords(p) - me)
            if d < bestD then best, bestD = p, d end
        end
    end
    return best
end

local function inmateMenu(ped)
    TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1500)
    local g = (lib.callback.await('gmc_prison:goods', false) or {}).goods or {}
    local choices = {}
    for _, k in ipairs({ 'weed', 'meth', 'coke', 'cigs' }) do
        if (g[k] or 0) > 0 then
            choices[#choices + 1] = { label = ('Sell him %s'):format(k == 'cigs' and 'a pack of cigarettes' or ('a bag of ' .. L.labels[k]:lower())), value = k,
                description = ('You have %s. His people outside pay $%d-%d into your account.'):format(plural(g[k], L.units[k]), L.sell[k][1], L.sell[k][2]) }
        end
    end
    choices[#choices + 1] = { label = 'Ask him to ride with you', value = 'recruit', description = 'Join your club or your set. The more respect you have in here, the more say yes.' }
    choices[#choices + 1] = { label = 'Leave him be', value = nil }
    local v = GMC.choose('Inmate', choices, #choices == 2 and 'You\'ve got nothing to sell. Get something smuggled in, or buy cigarettes at the commissary.' or nil)
    if not v then return end
    if v == 'recruit' then
        local r, a, b, title = lib.callback.await('gmc_prison:recruit', false)
        if r == 'club' then
            PlayAmbientSpeech1(ped, 'GENERIC_YES', 'SPEECH_PARAMS_FORCE')
            GMC.notify('New member', ('"%s? I heard about y\'all. I\'m in." %s joins - he\'ll be waiting on the outside.'):format(b or 'Your club', a), 'success', 10000)
        elseif r == 'gang' then
            GMC.notify('The set', ('"I\'m with %s now." The set just got bigger.'):format(a), 'success', 9000)
        elseif r == 'no_thanks' then
            PlayAmbientSpeech1(ped, 'GENERIC_NO', 'SPEECH_PARAMS_FORCE')
            GMC.notify('Inmate', ('"I don\'t know you like that." (You\'re %s in here. More respect, more yes.)'):format(title or 'a fish'), 'error')
        elseif r == 'slow' then GMC.notify('Inmate', 'Don\'t look desperate. Give it a minute.', 'error')
        else GMC.notify('Inmate', '"Ride with who? You don\'t run nothing." (You need your own club or a set.)', 'error') end
        return
    end
    local r, x = lib.callback.await('gmc_prison:sell', false, v)
    if r == 'sold' then
        PlayAmbientSpeech1(ped, 'GENERIC_THANKS', 'SPEECH_PARAMS_FORCE')
        GMC.notify('Sold', ('He takes it. His people put $%d on your account.'):format(x), 'success')
    elseif r == 'refused' then GMC.notify('Inmate', '"Nah, I\'m good."', 'error')
    elseif r == 'snitched' then
        GMC.notify('SHAKEDOWN', ('He talked. Guards tossed your cell - everything\'s gone, and %d more minutes.'):format(x // 60), 'error', 12000)
    elseif r == 'slow' then GMC.notify('Inmate', 'Easy. Guards are watching. Wait a few seconds.', 'error')
    else GMC.notify('Inmate', 'You don\'t have any.', 'error') end
end

AddEventHandler('gmc_basics:interact', function()
    if not inJail() or IsEntityDead(PlayerPedId()) then return end
    if inBlock then CreateThread(blockMenu) return end
    local ped = nearInmate()
    if ped then CreateThread(function() inmateMenu(ped) end) return end
    local y = GlobalState.gmcPrisonYard
    if y and #(GetEntityCoords(PlayerPedId()) - vector3(y.x, y.y, y.z)) < 4.0 then
        CreateThread(function()
            local v = GMC.choose('Yard gate', {
                { label = 'Go to your cell', value = 'cell' },
                { label = 'Go to the pod', value = 'pod' },
                { label = 'Your stash / smuggling', value = 'stash' },
            })
            if v == 'cell' then toBlock(true) elseif v == 'pod' then toBlock(false)
            elseif v == 'stash' then
                local g = (lib.callback.await('gmc_prison:goods', false) or {}).goods or {}
                local w = GMC.choose('Your stash', {
                    { label = 'Get something smuggled in', value = 'smuggle' },
                    { label = 'Commissary (cigarettes)', value = 'commissary' },
                    (g.cigs or 0) > 0 and { label = 'Smoke a cigarette', value = 'smoke' } or nil,
                }, stashText(g))
                if w == 'smuggle' then smuggle() elseif w == 'commissary' then commissary() elseif w == 'smoke' then smoke() end
            end
        end)
    end
end)

-- ------------------------------------------------------------------ the day: lockdown, hints
CreateThread(function()
    local wasLocked = nil
    while true do
        local sleep = 1000
        if inJail() then
            local me = PlayerPedId()
            local locked = lockdown()
            local away = #(GetEntityCoords(me) - BLOCK_AT)
            if inBlock and away > 400.0 then
                -- moved far by a script (infirmary, a guard took you to the yard): forget it
                clearMates() setBlockState(false) inCell = false
            elseif inBlock and breakingOut and away > 25.0 and GetInteriorFromEntity(me) ~= BLOCK_ID then
                -- out of the building with nobody the wiser
                breakingOut = false
                clearMates()
                if exports.gmc_law:QuietEscape() then
                    setBlockState(false)
                    inCell = false
                else
                    GMC.notify('Guard', 'Hey! Back inside.', 'error', 6000)
                    toBlock(true)
                end
            elseif inBlock and not breakingOut and away > 25.0 and GetInteriorFromEntity(me) ~= BLOCK_ID and not IsEntityDead(me) then
                -- (2026-12-06, user: "I walked right out of the police station without nothing happening")
                -- you can't walk out of the block: the guards put you back
                GMC.notify('Guard', 'Where do you think you\'re going? Back inside.', 'error', 6000)
                toBlock(inCell or lockdown())
            end
            if locked ~= wasLocked then
                if wasLocked ~= nil then
                    if locked then
                        GMC.notify('LOCKDOWN', ('It\'s %02d:00. Everybody in their cells - you have %d seconds.'):format(L.lockdown.from, L.lockdownGrace), 'error', 10000)
                        lockWarnAt = GetGameTimer()
                    else
                        GMC.notify('Bolingbroke Penitentiary', ('%02d:00. Doors open. Yard\'s open.'):format(L.lockdown.to), 'success', 8000)
                        lockMyGate(false)
                    end
                elseif locked then
                    lockWarnAt = GetGameTimer() - (L.lockdownGrace - 10) * 1000 -- already lockdown when you got here
                end
                wasLocked = locked
            end
            if breakingOut then
                -- nobody comes for you tonight
            elseif locked and not inCell and not IsEntityDead(me) and lockWarnAt > 0 and GetGameTimer() - lockWarnAt > L.lockdownGrace * 1000 then
                lockWarnAt = 0
                GMC.notify('Guard', 'Lockdown. Let\'s go - in your cell.', 'error')
                toBlock(true)
            elseif locked and inCell then
                lockMyGate(true)
            end
            if not locked then lockWarnAt = 0 end
            -- hints
            if not GMC.isMenuOpen() and not IsEntityDead(me) then
                if inBlock then
                    sleep = 0
                    helpText(locked and 'Lockdown. Press ~b~X~s~ / ~b~E~s~ for your stash.' or 'Press ~b~X~s~ / ~b~E~s~: cell, pod, yard, stash, commissary.')
                elseif nearInmate() then
                    sleep = 0
                    helpText('Press ~b~X~s~ / ~b~E~s~ to talk to this inmate.')
                else
                    local y = GlobalState.gmcPrisonYard
                    if y and #(GetEntityCoords(me) - vector3(y.x, y.y, y.z)) < 4.0 then
                        sleep = 0
                        helpText('Press ~b~X~s~ / ~b~E~s~ to go back inside (cell, pod, stash).')
                    elseif y and #(GetEntityCoords(me) - vector3(y.x, y.y, y.z)) < 30.0 then
                        sleep = 250
                    end
                end
            end
        elseif inBlock then
            clearMates() lockMyGate(false) setBlockState(false) inCell = false
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    clearMates()
    if inBlock then LocalPlayer.state:set('gmcInBlock', false, false) end
end)


-- ------------------------------------------------------------------ the uniform
-- (2026-12-06, user: "when I get to the penitentiary they make me wear the same color as the
-- other inmates") orange jumpsuit while you're locked up; your own clothes come back at the
-- gate. What you had on is kept in KVP, so a restart or reconnect inside doesn't lose it.
local UNIFORM = { [3] = { 0, 0 }, [8] = { 15, 0 }, [11] = { 146, 0 }, [4] = { 3, 7 }, [6] = { 12, 12 } } -- arms, undershirt, top, pants, shoes
local SLOTS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
local wearing = false
local function saveOwn(ped)
    local t = {}
    for _, c in ipairs(SLOTS) do t[#t + 1] = ('%d:%d:%d'):format(c, GetPedDrawableVariation(ped, c), GetPedTextureVariation(ped, c)) end
    SetResourceKvp('gmc_prison_ownclothes', table.concat(t, ','))
end
local function restoreOwn(ped)
    local raw = GetResourceKvpString('gmc_prison_ownclothes')
    if not raw then return end
    for c, d, tx in raw:gmatch('(%d+):(%d+):(%d+)') do SetPedComponentVariation(ped, tonumber(c), tonumber(d), tonumber(tx), 2) end
    DeleteResourceKvp('gmc_prison_ownclothes')
end
CreateThread(function()
    Wait(3000)
    while true do
        Wait(1500)
        local ped = PlayerPedId()
        local inside = inJail()
        if GetEntityModel(ped) == `mp_m_freemode_01` then
            if inside then
                if not GetResourceKvpString('gmc_prison_ownclothes') then saveOwn(ped) end
                local off = false
                for c, v in pairs(UNIFORM) do if GetPedDrawableVariation(ped, c) ~= v[1] or GetPedTextureVariation(ped, c) ~= v[2] then off = true end end
                if off then
                    for c, v in pairs(UNIFORM) do SetPedComponentVariation(ped, c, v[1], v[2], 2) end
                    SetPedComponentVariation(ped, 1, 0, 0, 2) SetPedComponentVariation(ped, 5, 0, 0, 2) SetPedComponentVariation(ped, 9, 0, 0, 2)
                    if not wearing then GMC.notify('Bolingbroke Penitentiary', 'You change into the orange. Same as everybody else in here.', 'inform', 7000) end
                end
                wearing = true
            elseif wearing or GetResourceKvpString('gmc_prison_ownclothes') then
                restoreOwn(ped)
                if wearing then GMC.notify('Bolingbroke Penitentiary', 'You get your own clothes back at the gate.', 'inform', 7000) end
                wearing = false
            end
        end
    end
end)


-- (2026-12-06) gmc_law: you came in on the bus after lockdown - straight to your cell
AddEventHandler('gmc_prison:toCell', function() CreateThread(function() Wait(1500) toBlock(true) end) end)

-- (2026-12-06) restarted while you're in the cell block: pick it back up where you are
CreateThread(function()
    Wait(4000)
    if inJail() and GetInteriorFromEntity(PlayerPedId()) == BLOCK_ID and not inBlock then
        print('[gmc_prison] resumed in the cell block after a restart')
        toBlock(lockdown())
    end
end)
