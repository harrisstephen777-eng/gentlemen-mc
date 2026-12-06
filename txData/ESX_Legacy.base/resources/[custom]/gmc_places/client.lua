-- Clubhouses, homes, businesses & venues (2026-12-06): every interior bob74_ipl loads,
-- connected. Bought in the phone's Real Estate app (venues are open to everybody).
-- Doors are measured in game the first time anyone gets close (see config.lua).
local KEY = 51 -- Interact (A)
local list = {}          -- from the server (owned flags, doors)
local blips, worldBlips = {}, {}
local here = nil         -- while inside: { id, spots = { {pos, label} }, peds = {} ... }
local measuring, tried = false, {}

-- the newest DLC interiors only exist on a newer game build: hide them until they do
local function available(p)
    if p.build and GetGameBuildNumber() < p.build then return false end
    if p.dlc and not IsDlcPresent(joaat(p.dlc)) then return false end
    return true
end
local PLACE = {}
for _, p in ipairs(Config.Places) do if available(p) then PLACE[p.id] = p end end
local function keyOf(p) return p.building and ('b_' .. p.building) or p.id end

local VENUE_SPRITE = { casino = 679, carmeet = 777, studio = 136 }
local function blipFor(p, c, mine)
    local cfg = PLACE[p.id]
    local b = AddBlipForCoord(c.x, c.y, c.z)
    local sprite = p.kind == 'clubhouse' and 492 or p.kind == 'home' and 40 or p.kind == 'venue' and (cfg.blip or VENUE_SPRITE[p.venue] or 89)
        or (Config.Biz[p.biz] and Config.Biz[p.biz].blip) or 475
    SetBlipSprite(b, sprite)
    SetBlipColour(b, mine and 2 or (p.kind == 'venue' and 5 or 0))
    SetBlipScale(b, p.kind == 'venue' and 0.8 or 0.85)
    SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName(p.label) EndTextCommandSetBlipName(b)
    blips[#blips + 1] = b
end

local function refresh()
    local all = lib.callback.await('gmc_places:list', false) or {}
    list = {}
    for _, p in ipairs(all) do if PLACE[p.id] then list[#list + 1] = p end end
    for _, b in pairs(blips) do RemoveBlip(b) end
    blips = {}
    local shared = {}
    for _, p in ipairs(list) do
        if p.door and (p.mine or p.kind == 'venue') then
            -- one marker per door (the Eclipse Towers apartments share one)
            local k = ('%.0f:%.0f'):format(p.door.x, p.door.y)
            if not shared[k] or p.kind == 'venue' then shared[k] = true blipFor(p, p.door, p.mine) end
        elseif p.kind == 'venue' and p.centre then
            blipFor(p, p.centre, false)
        end
    end
    if #worldBlips == 0 then
        for _, w in ipairs(Config.WorldBlips or {}) do
            local b = AddBlipForCoord(w.coords.x, w.coords.y, w.coords.z)
            SetBlipSprite(b, w.sprite) SetBlipColour(b, 0) SetBlipScale(b, 0.75) SetBlipAsShortRange(b, true)
            BeginTextCommandSetBlipName('STRING') AddTextComponentSubstringPlayerName(w.label) EndTextCommandSetBlipName(b)
            worldBlips[#worldBlips + 1] = b
        end
    end
end
CreateThread(function() Wait(4000) refresh() end)
AddStateBagChangeHandler('gmcPlaceDoors', 'global', function() SetTimeout(500, refresh) end)
RegisterNetEvent('esx:playerLoaded', function() SetTimeout(3000, refresh) end)

local function fade(out)
    if out then DoScreenFadeOut(500) while not IsScreenFadedOut() do Wait(0) end
    else DoScreenFadeIn(500) end
end

local function putAt(c, h)
    local ped = PlayerPedId()
    RequestCollisionAtCoord(c.x, c.y, c.z)
    SetEntityCoords(ped, c.x, c.y, c.z, false, false, false, false)
    if h then SetEntityHeading(ped, h) end
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 5000 do Wait(0) end
end

-- the floor inside an interior, checked in game (ray down + the spot is in an interior)
local function floorIn(c, maxR)
    local ped = PlayerPedId()
    local int = GetInteriorAtCoords(c.x, c.y, c.z)
    if int ~= 0 then
        PinInteriorInMemory(int)
        local t = GetGameTimer()
        while not IsInteriorReady(int) and GetGameTimer() - t < 5000 do Wait(50) end
    end
    for r = 0.0, maxR or 10.0, 1.0 do
        local step = r == 0 and 360 or (r < 5 and 45 or 30)
        for a = 0, 359, step do
            local x, y = c.x + math.cos(math.rad(a)) * r, c.y + math.sin(math.rad(a)) * r
            local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, c.z + 3.0, x, y, c.z - 6.0, 1, ped, 0)
            local _, hit, pos = GetShapeTestResult(h)
            if (hit == true or hit == 1) and GetInteriorAtCoords(pos.x, pos.y, pos.z + 0.5) ~= 0 then
                -- standing room: nothing solid at chest height right there
                local h2 = StartExpensiveSynchronousShapeTestLosProbe(pos.x, pos.y, pos.z + 0.3, pos.x, pos.y, pos.z + 1.8, 1, ped, 0)
                local _, blocked = GetShapeTestResult(h2)
                if not (blocked == true or blocked == 1) then return vector3(pos.x, pos.y, pos.z + 1.0) end
            end
        end
    end
    return nil
end

local function insideOf(p)
    local cfg = PLACE[p.id]
    if cfg.inside then return cfg.inside, nil end
    if cfg.kind == 'clubhouse' then local v = Config.Clubhouse[cfg.interior] return vector3(v.x, v.y, v.z), v.w end
    return Config.Biz[cfg.biz].inside, nil
end

local function clearPeds()
    if here then for _, e in ipairs(here.peds) do if DoesEntityExist(e) then DeleteEntity(e) end end here.peds = {} end
end

local function leave()
    clearPeds()
    fade(true)
    local door = lib.callback.await('gmc_places:leave', false)
    here = nil
    if door then putAt(vector3(door.x, door.y, door.z), ((door.h or 0.0) + 180.0) % 360.0) end
    fade(false)
end

-- people around a spot inside (a club's members, a casino crowd...)
local function crowd(entry, models, count, scenarios)
    for n = 1, count do
        local spot
        for _ = 1, 8 do
            local a = math.rad(math.random(0, 359))
            local d = 2.5 + math.random() * 6.0
            local s = floorIn(vector3(entry.x + math.cos(a) * d, entry.y + math.sin(a) * d, entry.z), 1.0)
            if s and #(s - entry) > 1.8 then spot = s break end
        end
        local m = models[(n - 1) % #models + 1]
        if spot and m and GMC.loadModel(m) then
            local e = CreatePed(4, m, spot.x, spot.y, spot.z - 1.0, math.random(0, 359) + 0.0, false, true)
            SetModelAsNoLongerNeeded(m)
            SetBlockingOfNonTemporaryEvents(e, true)
            TaskStartScenarioInPlace(e, scenarios[n % #scenarios + 1], 0, true)
            here.peds[#here.peds + 1] = e
        end
    end
end

local VENUE_CROWD = {
    casino = { models = { `a_m_y_business_01`, `a_f_y_business_02`, `a_m_m_bevhills_01`, `a_f_y_bevhills_02`, `a_m_y_vinewood_02`, `a_f_y_vinewood_03` },
               scen = { 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_STAND_IMPATIENT', 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_STAND_MOBILE' }, n = 10 },
    carmeet = { models = { `a_m_y_stbla_01`, `a_m_y_hipster_01`, `a_f_y_hipster_02`, `a_m_y_motox_01`, `a_m_y_latino_01` },
                scen = { 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_DRINKING' }, n = 10 },
    studio = { models = { `a_m_y_hiphop_01`, `a_f_y_vinewood_02`, `a_m_y_vinewood_01` },
               scen = { 'WORLD_HUMAN_PARTYING', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_SMOKING' }, n = 6 },
}

local function arrive(target, heading)
    putAt(target, heading)
    FreezeEntityPosition(PlayerPedId(), true)
    local floor = floorIn(target)
    FreezeEntityPosition(PlayerPedId(), false)
    if floor then SetEntityCoords(PlayerPedId(), floor.x, floor.y, floor.z - 0.9, false, false, false, false) end
    return floor
end

local function enter(p)
    if not lib.callback.await('gmc_places:enter', false, p.id) then GMC.notify(p.label, 'Not now.', 'error') return end
    local cfg = PLACE[p.id]
    fade(true)
    local target, heading = insideOf(p)
    local floor = arrive(target, heading)
    if not floor then
        print(('[gmc_places] %s: interior did not check out at %.1f %.1f %.1f'):format(p.id, target.x, target.y, target.z))
        lib.callback.await('gmc_places:leave', false)
        putAt(vector3(p.door.x, p.door.y, p.door.z), p.door.h)
        fade(false)
        GMC.notify(p.label, 'The building would not open (the interior did not load). Tell Claude.', 'error', 9000)
        return
    end
    here = { id = p.id, spots = { { pos = floor, main = true } }, peds = {}, kind = cfg.kind, biz = cfg.biz, venue = cfg.venue, label = p.label, rooms = cfg.rooms }
    print(('[gmc_places] inside %s, floor %.2f %.2f %.2f'):format(p.id, floor.x, floor.y, floor.z))
    if cfg.kind == 'clubhouse' then
        local ok, members = pcall(function() return exports.gmc_myclub:Members() end)
        if ok and members then
            local models = {}
            for n, m in ipairs(members) do if n <= 6 then models[#models + 1] = m.model end end
            if #models > 0 then crowd(floor, models, #models, { 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_DRINKING', 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_SMOKING_POT' }) end
        end
    elseif cfg.kind == 'venue' and VENUE_CROWD[cfg.venue] then
        local v = VENUE_CROWD[cfg.venue]
        crowd(floor, v.models, v.n, v.scen)
    end
    fade(false)
    if cfg.kind == 'business' then
        local n = lib.callback.await('gmc_places:pending', false, p.id) or 0
        GMC.notify(p.label, n > 0 and ('%d day%s of work ready. Press X where you came in to collect.'):format(n, n == 1 and '' or 's') or 'Nothing ready yet. It makes money every game day.', 'inform', 8000)
    elseif cfg.kind == 'venue' then
        GMC.notify(p.label, 'Press X where you came in for the bar' .. (cfg.venue == 'casino' and ', the tables' or '') .. ' or to leave.', 'inform', 8000)
    else
        GMC.notify(p.label, 'Press X where you came in for the stash' .. (cfg.kind == 'home' and ', a bed' or '') .. ' or to head out.', 'inform', 8000)
    end
end

-- ------------------------------------------------------------------ inside: games, drinks, rooms
local function slots()
    local bet = GMC.choose('Slot machine', { { label = '$10', value = 10 }, { label = '$50', value = 50 }, { label = '$100', value = 100 }, { label = '$500', value = 500 } }, 'Three of a kind pays. Two of a kind gives you a little back.')
    if not bet then return end
    local ok, r = lib.callback.await('gmc_places:gamble', false, 'slots', bet)
    if not ok then GMC.notify('Casino', r or 'No.', 'error') return end
    PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    GMC.notify('Slots', ('[ %s ]  [ %s ]  [ %s ]\n%s'):format(r.reels[1], r.reels[2], r.reels[3], r.win > 0 and ('You win $%d!'):format(r.win) or 'Nothing.'), r.win > 0 and 'success' or 'inform', 6000)
end
local function roulette()
    local pick = GMC.choose('Roulette', { { label = 'Red (pays 2x)', value = 'red' }, { label = 'Black (pays 2x)', value = 'black' }, { label = 'Green zero (pays 36x)', value = 'green' } })
    if not pick then return end
    local bet = GMC.choose('Roulette - your bet', { { label = '$10', value = 10 }, { label = '$50', value = 50 }, { label = '$100', value = 100 }, { label = '$500', value = 500 } })
    if not bet then return end
    local ok, r = lib.callback.await('gmc_places:gamble', false, 'roulette', bet, pick)
    if not ok then GMC.notify('Casino', r or 'No.', 'error') return end
    GMC.notify('Roulette', ('The ball lands on %d %s.\n%s'):format(r.number, r.colour:upper(), r.win > 0 and ('You win $%d!'):format(r.win) or 'The house takes it.'), r.win > 0 and 'success' or 'inform', 6000)
end
local function drink()
    if not lib.callback.await('gmc_places:pay', false, 10, 'Bar') then GMC.notify('Bar', '"Ten bucks. Cash."', 'error') return end
    local me = PlayerPedId()
    SetEntityHealth(me, math.min(GetEntityMaxHealth(me), GetEntityHealth(me) + 10))
    TaskStartScenarioInPlace(me, 'WORLD_HUMAN_DRINKING', 0, true)
    GMC.notify('Bar', 'You knock one back. ($10)', 'success', 4000)
    SetTimeout(6000, function() ClearPedTasks(PlayerPedId()) end)
end
local function sleep()
    local me = PlayerPedId()
    DoScreenFadeOut(1500) while not IsScreenFadedOut() do Wait(0) end
    local t = GetGameTimer()
    while GetGameTimer() - t < 8000 do
        SetTextFont(4) SetTextScale(0.0, 0.6) SetTextCentre(true) SetTextOutline()
        BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName('Sleeping...') EndTextCommandDisplayText(0.5, 0.45)
        Wait(0)
    end
    SetEntityHealth(me, GetEntityMaxHealth(me))
    SetPedIsDrunk(me, false) ClearTimecycleModifier() ResetPedMovementClipset(me, 0.0)
    DoScreenFadeIn(1500)
    TriggerEvent('gmc_needs:slept') -- (2026-12-06) gmc_needs: rested
    GMC.notify(here.label, 'You slept in your own bed. Fully rested.', 'success', 6000)
end

local function goRoom(room)
    clearPeds()
    fade(true)
    local floor = arrive(room.inside)
    if not floor then
        fade(false)
        print(('[gmc_places] room %s did not check out'):format(room.label))
        GMC.notify(here.label, 'That door is stuck (the room did not load). Tell Claude.', 'error', 8000)
        -- back where you were
        local main = here.spots[1].pos
        SetEntityCoords(PlayerPedId(), main.x, main.y, main.z - 0.9, false, false, false, false)
        return
    end
    here.spots[#here.spots + 1] = { pos = floor, label = room.label }
    fade(false)
    GMC.notify(here.label, room.label .. '. Press X here to go back.', 'inform', 6000)
end

local function insideMenu(spot)
    if not spot.main then
        -- a side room: back to the main room
        fade(true)
        local main = here.spots[1].pos
        SetEntityCoords(PlayerPedId(), main.x, main.y, main.z - 0.9, false, false, false, false)
        fade(false)
        return
    end
    local rows = {}
    if here.kind == 'business' then rows[#rows + 1] = { label = ('Collect: %s'):format(Config.Biz[here.biz].label:lower()), value = 'collect' } end
    if here.venue == 'casino' then
        rows[#rows + 1] = { label = 'Play the slots', value = 'slots' }
        rows[#rows + 1] = { label = 'Play roulette', value = 'roulette' }
    end
    if here.kind == 'venue' then rows[#rows + 1] = { label = 'Get a drink at the bar ($10)', value = 'drink' } end
    if here.kind == 'home' then rows[#rows + 1] = { label = 'Sleep', value = 'sleep', description = 'Heals you and sobers you up.' } end
    if here.kind ~= 'venue' then rows[#rows + 1] = { label = 'Open the stash', value = 'stash' } end
    for i, r in ipairs(here.rooms or {}) do rows[#rows + 1] = { label = 'Go to: ' .. r.label, value = 'room' .. i } end
    rows[#rows + 1] = { label = 'Leave', value = 'leave' }
    local pick = GMC.choose(here.label, rows)
    if not pick then return end
    if pick == 'collect' then
        local ok, msg = lib.callback.await('gmc_places:collect', false, here.id)
        GMC.notify(here.label, msg, ok and 'success' or 'error', 9000)
        if ok then pcall(function() exports.gmc_turf:Refresh() end) end
    elseif pick == 'slots' then slots()
    elseif pick == 'roulette' then roulette()
    elseif pick == 'drink' then drink()
    elseif pick == 'sleep' then sleep()
    elseif pick == 'stash' then exports.ox_inventory:openInventory('stash', 'gmc_place_' .. here.id)
    elseif pick == 'leave' then leave()
    elseif pick:sub(1, 4) == 'room' then goRoom(here.rooms[tonumber(pick:sub(5))])
    end
end

-- ------------------------------------------------------------------ measuring doors
local function avoidList(doors)
    local avoid = {}
    for _, a in ipairs(Config.Avoid) do avoid[#avoid + 1] = a end
    for _, d in pairs(doors) do avoid[#avoid + 1] = vector3(d.x, d.y, d.z) end
    local s = GlobalState.gmcSkidRow
    if s then avoid[#avoid + 1] = vector3(s.camp.x, s.camp.y, s.camp.z) avoid[#avoid + 1] = vector3(s.door.x, s.door.y, s.door.z) end
    local c = GlobalState.gmcChopShop
    if c then avoid[#avoid + 1] = vector3(c.lot.x, c.lot.y, c.lot.z) end
    return avoid
end

local function measureCheck(pos)
    if measuring then return end
    local doors = GlobalState.gmcPlaceDoors or {}
    local zone = GetNameOfZone(pos.x, pos.y, pos.z)
    for _, p in ipairs(Config.Places) do
        local key = keyOf(p)
        if PLACE[p.id] and not p.fixedDoor and not doors[key] then
            local mode
            if p.anchor and #(vector2(pos.x, pos.y) - vector2(p.anchor.x, p.anchor.y)) < 120.0 then mode = 'building'
            elseif p.area and #(vector2(pos.x, pos.y) - vector2(p.area.x, p.area.y)) < 140.0 then mode = 'area'
            elseif p.zone and p.zone == zone then mode = 'zone' end
            local last = tried[key]
            if mode and (not last or #(last - pos) > 60.0) then
                tried[key] = pos
                measuring = true
                CreateThread(function()
                    local door
                    if mode == 'building' then
                        door = GMC.findBuildingDoor(p.anchor)
                    else
                        local box = p.box or { x1 = p.area.x - 160, x2 = p.area.x + 160, y1 = p.area.y - 160, y2 = p.area.y + 160 }
                        local r = GMC.findLot({ zone = p.zone, box = box, near = pos, radius = 140.0, vehicle = true, avoid = avoidList(doors) })
                        door = r and r.door
                    end
                    if door then
                        TriggerServerEvent('gmc_places:measured', key, { x = door.x, y = door.y, z = door.z, h = door.w })
                        print(('[gmc_places] measured %s (%s): door %.1f %.1f %.1f'):format(key, mode, door.x, door.y, door.z))
                    else
                        print(('[gmc_places] %s (%s): no good door near %.0f %.0f yet'):format(key, mode, pos.x, pos.y))
                    end
                    measuring = false
                end)
                return
            end
        end
    end
end

-- ------------------------------------------------------------------ main loop
CreateThread(function()
    local shown = nil
    local lastMeasure = 0
    while true do
        local sleepMs = 1000
        local me = PlayerPedId()
        local pos = GetEntityCoords(me)
        local prompt, act = nil, nil
        if here then
            sleepMs = 0
            for _, s in ipairs(here.spots) do
                if #(pos - s.pos) < 1.8 then
                    prompt = s.main and ('[E] ' .. here.label) or ('[E] Back from ' .. s.label)
                    act = function() insideMenu(s) end
                    break
                end
            end
        else
            if GetGameTimer() > lastMeasure and GetInteriorFromEntity(me) == 0 then
                lastMeasure = GetGameTimer() + 5000
                measureCheck(pos)
            end
            local seen = {}
            local options = {}
            for _, p in ipairs(list) do
                if p.door then
                    local d = #(pos - vector3(p.door.x, p.door.y, p.door.z))
                    if d < 30.0 then sleepMs = 0 end
                    if d < 2.0 and not IsPedInAnyVehicle(me, false) then
                        if p.kind == 'venue' or p.mine then options[#options + 1] = p
                        elseif not p.taken and not seen[p.id] then seen[p.id] = true
                            prompt = prompt or ('%s - FOR SALE $%d (Real Estate app)'):format(p.label, p.price)
                        end
                    end
                end
            end
            if #options == 1 then
                prompt, act = '[E] Go into ' .. options[1].label, function() enter(options[1]) end
            elseif #options > 1 then
                -- one street door, several places upstairs (Eclipse Towers, the casino hotel)
                prompt = '[E] Go in (' .. #options .. ' places)'
                act = function()
                    local rows = {}
                    for _, p in ipairs(options) do rows[#rows + 1] = { label = p.label, value = p } end
                    local pk = GMC.choose('Where to?', rows)
                    if pk then enter(pk) end
                end
            end
        end
        if prompt ~= shown then GMC.prompt(prompt) shown = prompt end
        if prompt and act and IsControlJustReleased(0, KEY) and not GMC.isMenuOpen() then
            GMC.prompt(nil) shown = nil
            act()
        end
        Wait(sleepMs)
    end
end)

-- logged off inside one of these? -> back out at its door
CreateThread(function()
    Wait(12000)
    if here then return end
    local pos = GetEntityCoords(PlayerPedId())
    for _, p in ipairs(list) do
        local cfg = PLACE[p.id]
        local inPos = cfg and (cfg.inside or (cfg.kind == 'clubhouse' and Config.Clubhouse[cfg.interior]) or (cfg.biz and Config.Biz[cfg.biz] and Config.Biz[cfg.biz].inside))
        if inPos and p.door and #(pos - vector3(inPos.x, inPos.y, inPos.z)) < 40.0 then
            putAt(vector3(p.door.x, p.door.y, p.door.z), p.door.h)
            return
        end
    end
end)

-- console gmcplacecheck: every interior point and room (read-only)
RegisterNetEvent('gmc_places:check', function()
    local bad = 0
    local function chk(label, c)
        local id = GetInteriorAtCoords(c.x, c.y, c.z)
        if id == 0 then bad = bad + 1 end
        print(('[gmcplacecheck] %s interior %d'):format(label, id))
    end
    local hidden = 0
    for _, p in ipairs(Config.Places) do
        if not PLACE[p.id] then hidden = hidden + 1 goto continue end
        local inPos = p.inside or (p.kind == 'clubhouse' and Config.Clubhouse[p.interior]) or (p.biz and Config.Biz[p.biz] and Config.Biz[p.biz].inside)
        if inPos then chk(p.id, inPos) end
        for _, r in ipairs(p.rooms or {}) do chk(p.id .. ' / ' .. r.label, r.inside) end
        ::continue::
    end
    print(('[gmcplacecheck] done, %d with no interior, %d hidden (game build %d too old for them)'):format(bad, hidden, GetGameBuildNumber()))
end)

-- phone (gmc_phone Real Estate app)
exports('PhonePlaces', function() refresh() return list end)
exports('PhoneBuyPlace', function(id)
    local ok, msg = lib.callback.await('gmc_places:buy', false, id)
    refresh()
    return ok, msg
end)
-- garages (gmc_property): the doors of the places you own
exports('OwnedDoors', function()
    local out = {}
    for _, p in ipairs(list) do if p.mine and p.door then out[#out + 1] = vector3(p.door.x, p.door.y, p.door.z) end end
    return out
end)

AddEventHandler('onResourceStop', function(r)
    if r ~= GetCurrentResourceName() then return end
    GMC.prompt(nil)
    for _, b in pairs(blips) do RemoveBlip(b) end
    for _, b in pairs(worldBlips) do RemoveBlip(b) end
    if here then clearPeds() end
end)
