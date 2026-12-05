-- Use things around the city: walk up, press D-pad Right (E).
-- Benches and chairs (sit, B or D-pad Right to stand), trash cans (throw
-- something away), dumpsters (throw away / dig through), vending machines,
-- water coolers.
local KEY = GMC.KEY or 51
local BACK = 177

-- model hash -> what it is
local KIND = {}
for name, s in pairs(Config.Seats) do
    for _, m in ipairs(s.models) do KIND[joaat(m)] = { type = 'seat', seat = s, wide = name == 'bench' } end
end
for _, m in ipairs(Config.Bins) do KIND[joaat(m)] = { type = 'bin' } end
for _, m in ipairs(Config.Dumpsters) do KIND[joaat(m)] = { type = 'dumpster' } end
for id, v in pairs(Config.Vending) do
    for _, m in ipairs(v.models) do KIND[joaat(m)] = { type = 'vend', id = id, vend = v } end
end
for _, m in ipairs(Config.Drink.models) do KIND[joaat(m)] = { type = 'drink' } end

-- Other scripts' prompts: if one is up (shop, ATM, NPC...), that one owns the button.
local others = {}
local ME = GetCurrentResourceName()
AddEventHandler('gmc_basics:prompt', function(res, text) if res ~= ME then others[res] = text end end)
AddEventHandler('onClientResourceStop', function(res) others[res] = nil end)
local function otherPrompt() for _, t in pairs(others) do if t then return true end end return false end

local function phoneOpen()
    if GetResourceState('gmc_phone') ~= 'started' then return false end
    local ok, open = pcall(function() return exports.gmc_phone:IsOpen() end)
    return ok and open
end

local function say(title, text, kind) GMC.notify(title, text, kind or 'inform', 6000) end

local busy = false   -- in the middle of an action
local showing = false -- this file's prompt is up
local seated = nil   -- { obj } while sitting
local target = nil   -- { obj, info } nearest usable thing

-- shared with gym_client.lua: an object in front of you beats the gym prompt
function InteractBusy() return target ~= nil or busy or seated ~= nil end

-- Find the nearest usable object -------------------------------------------
CreateThread(function()
    while true do
        Wait(Config.ScanMs)
        local ped = PlayerPedId()
        if busy or seated or IsPedInAnyVehicle(ped, false) or IsEntityDead(ped) then
            target = nil
        else
            local p = GetEntityCoords(ped)
            local best, bestD, bestInfo = nil, 99.0, nil
            for _, obj in ipairs(GetGamePool('CObject')) do
                local info = KIND[GetEntityModel(obj)]
                if info then
                    local o = GetEntityCoords(obj)
                    local d = #(vector2(p.x, p.y) - vector2(o.x, o.y))
                    local reach = Config.Range + (info.wide and 0.7 or 0.0) + (info.type == 'dumpster' and 0.8 or 0.0)
                    if d < reach and d < bestD and math.abs(p.z - o.z) < 2.5 then
                        best, bestD, bestInfo = obj, d, info
                    end
                end
            end
            target = best and { obj = best, info = bestInfo } or nil
        end
    end
end)

-- Sitting ------------------------------------------------------------------
local function seatPoint(obj, info)
    local lx = 0.0
    if info.wide then -- benches: sit at the spot along the bench nearest to you
        local rel = GetOffsetFromEntityGivenWorldCoords(obj, GetEntityCoords(PlayerPedId()))
        lx = math.max(-0.8, math.min(0.8, rel.x))
    end
    local pos = GetOffsetFromEntityInWorldCoords(obj, lx, 0.0, info.seat.z)
    return pos, (GetEntityHeading(obj) + info.seat.h) % 360.0
end

local function seatTaken(pos)
    local me = PlayerPedId()
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me and #(GetEntityCoords(ped) - pos) < 0.55 then return true end
    end
    return false
end

local function sit(obj, info)
    local pos, heading = seatPoint(obj, info)
    if seatTaken(pos) then say('Seat', 'Somebody is already sitting there.', 'error') return end
    local ped = PlayerPedId()
    TaskStartScenarioAtPosition(ped, info.seat.scenario, pos.x, pos.y, pos.z, heading, 0, true, true)
    seated = { obj = obj }
    CreateThread(function()
        Wait(800)
        while seated do
            Wait(0)
            GMC.prompt('[E] Stand up')
            DisableControlAction(0, BACK, true)
            local ped2 = PlayerPedId()
            if IsControlJustReleased(0, KEY) or IsDisabledControlJustReleased(0, BACK) or IsEntityDead(ped2)
                or IsPedRagdoll(ped2) or not IsPedUsingAnyScenario(ped2) then
                if IsPedUsingAnyScenario(ped2) then ClearPedTasks(ped2) end
                seated = nil
            end
        end
        GMC.prompt(nil)
    end)
end

-- Trash --------------------------------------------------------------------
local function playOnce(dict, clip, ms)
    if not GMC.loadAnimDict(dict) then Wait(ms) return end
    TaskPlayAnim(PlayerPedId(), dict, clip, 8.0, -8.0, ms, 48, 0, false, false, false)
    Wait(ms)
    RemoveAnimDict(dict)
end

local function throwAway()
    local list = {}
    local ok, inv = pcall(function() return exports.ox_inventory:GetPlayerItems() end)
    for _, it in pairs(ok and inv or {}) do
        if it and it.name and it.count and it.count > 0 and not Config.KeepItems[it.name] then
            list[#list + 1] = it
        end
    end
    if #list == 0 then say('Trash', 'You\'re not carrying anything to throw away.') return end
    table.sort(list, function(a, b) return (a.slot or 0) < (b.slot or 0) end)
    local choices = {}
    for _, it in ipairs(list) do
        choices[#choices + 1] = { label = ('%s  x%d'):format(it.label or it.name, it.count), value = it }
    end
    local it = GMC.choose('Throw away what?', choices, 'A to throw it away, B to keep everything')
    if not it then return end
    local count = 1
    if it.count > 1 then
        count = GMC.choose(it.label or it.name, {
            { label = 'Just one', value = 1 },
            { label = ('All %d'):format(it.count), value = it.count },
        })
        if not count then return end
    end
    playOnce('pickup_object', 'putdown_low', 1200)
    local done, msg = lib.callback.await('gmc_interact:discard', false, it.name, count, it.slot)
    if done then say('Trash', ('Threw away %s%s.'):format(count > 1 and (count .. ' x ') or '', it.label or it.name), 'success')
    else say('Trash', msg or 'Couldn\'t throw that away.', 'error') end
end

local function dig(obj)
    local ped = PlayerPedId()
    TaskStartScenarioInPlace(ped, 'PROP_HUMAN_BUM_BIN', 0, true)
    local t0, stopped = GetGameTimer(), false
    while GetGameTimer() - t0 < Config.Dig.seconds * 1000 do
        Wait(0)
        GMC.prompt('Digging... [B] stop')
        DisableControlAction(0, BACK, true)
        if IsDisabledControlJustReleased(0, BACK) or IsEntityDead(ped) then stopped = true break end
    end
    GMC.prompt(nil)
    ClearPedTasks(ped)
    if stopped then return end
    local o = GetEntityCoords(obj)
    local ok, text, kind = lib.callback.await('gmc_interact:dig', false, { x = o.x, y = o.y, z = o.z })
    say('Dumpster', text or 'Nothing.', ok and (kind or 'success') or 'error')
end

-- Vending + water ------------------------------------------------------------
local function vend(v)
    playOnce('mp_common', 'givetake1_a', 1500)
    local ok, msg = lib.callback.await('gmc_interact:vend', false, v)
    say('Vending machine', msg, ok and 'success' or 'error')
end

local function drink()
    playOnce('mp_player_intdrink', 'loop_bottle', 2500)
    local ped = PlayerPedId()
    SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + Config.Drink.heal))
    say('Water', 'Cold water. That hits the spot.', 'success')
end

-- What to show and do for the thing in front of you -------------------------
local function promptFor(info)
    if info.type == 'seat' then return '[E] ' .. info.seat.label end
    if info.type == 'bin' then return '[E] Throw something away' end
    if info.type == 'dumpster' then return '[E] Dumpster' end
    if info.type == 'vend' then return ('[E] %s - $%d'):format(info.vend.label, info.vend.price) end
    if info.type == 'drink' then return '[E] Get a drink of water' end
end

local function use(obj, info)
    busy = true
    GMC.prompt(nil)
    if info.type == 'seat' then sit(obj, info)
    elseif info.type == 'bin' then throwAway()
    elseif info.type == 'dumpster' then
        local pick = GMC.choose('Dumpster', {
            { label = 'Throw something away', value = 'trash' },
            { label = 'Dig through it', value = 'dig', description = 'Gross. But people throw away good stuff.' },
        })
        if pick == 'trash' then throwAway() elseif pick == 'dig' then dig(obj) end
    elseif info.type == 'vend' then vend(info.id)
    elseif info.type == 'drink' then drink() end
    busy = false
end

CreateThread(function()
    while true do
        local t = target
        if t and not busy and not seated and not (GymWorking and GymWorking()) and DoesEntityExist(t.obj) and not otherPrompt() and not GMC.isMenuOpen()
            and not LocalPlayer.state.gmcShift -- working the door / bar at a club party
            and not phoneOpen() and not IsPauseMenuActive() then
            GMC.prompt(promptFor(t.info))
            showing = true
            if IsControlJustReleased(0, KEY) then
                local obj, info = t.obj, t.info
                CreateThread(function() use(obj, info) end)
                Wait(300)
            end
            Wait(0)
        else
            if showing and not seated and not busy then GMC.prompt(nil) end
            showing = false
            Wait(200)
        end
    end
end)
