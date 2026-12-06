-- Gentlemen-MC phone. Everything is drawn with game natives (no NUI, no mouse):
-- D-pad moves, A opens, B goes back / puts the phone away.

local isOpen, closing = false, false
local openedAt, closedAt = 0, 0
local app = nil        -- nil = home screen, else { id, title, color, rows, sel, top, info }
local homeSel = 1
local prop = nil

local ALL_APPS = {
    { id = 'cab',      label = 'Cab',      glyph = 'TAXI', color = { 250, 196, 32 },  fg = { 25, 25, 25 } },
    { id = 'bank',     label = 'Bank',     glyph = '$',    color = { 34, 170, 92 },   fg = { 255, 255, 255 } },
    { id = 'calendar', label = 'Calendar', glyph = nil,    color = { 250, 250, 250 }, fg = { 225, 45, 45 } },
    { id = 'clubs',    label = 'Clubs',    glyph = 'MC',   color = { 30, 30, 34 },    fg = { 230, 180, 60 } },
    { id = 'homes',    label = 'Real Estate', glyph = 'HOME', color = { 236, 110, 50 },  fg = { 255, 255, 255 } },
    { id = 'rides',    label = 'Garage',   glyph = 'KEYS', color = { 120, 60, 200 },  fg = { 255, 255, 255 } }, -- your vehicles + Kickstand Valet; shows once you own one
}
local APPS = ALL_APPS
local COLS = 3

-- ---------------------------------------------------------------- helpers
local function clock()
    local t = GlobalState.gmcTime
    if not t then return '--:--', '', nil end
    local days = { [0] = 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday' }
    local h = t.hour % 12
    return ('%d:%02d'):format(h == 0 and 12 or h, t.minute), (t.hour < 12 and 'AM' or 'PM'), days[t.day], t
end

local function money()
    local cash, bank = 0, 0
    local ok, data = pcall(function() return exports['es_extended']:getSharedObject().GetPlayerData() end)
    if ok and data and data.accounts then
        for _, a in ipairs(data.accounts) do
            if a.name == 'money' then cash = a.money elseif a.name == 'bank' then bank = a.money end
        end
    end
    return cash, bank
end

local function commas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    return (out:gsub('^,', ''))
end

local function sound(name) PlaySoundFrontend(-1, name, 'Phone_SoundSet_Default', true) end

local function text(s, x, y, scale, c, align, font, wrapL, wrapR)
    SetTextFont(font or 4)
    SetTextScale(scale, scale)
    SetTextColour(math.floor(c[1]), math.floor(c[2]), math.floor(c[3]), math.floor(c[4] or 255))
    if align == 'c' then SetTextCentre(true)
    elseif align == 'r' then SetTextRightJustify(true) SetTextWrap(0.0, x) end
    if wrapL then SetTextWrap(wrapL, wrapR) end
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(tostring(s))
    EndTextCommandDisplayText(align == 'r' and 0.0 or x, y)
end

local function rect(cx, cy, w, h, c, a)
    DrawRect(cx, cy, w, h, math.floor(c[1]), math.floor(c[2]), math.floor(c[3]), math.floor(a or c[4] or 255))
end

-- rounded-looking box (stepped corners); ry is the corner size in screen height
local function roundRect(cx, cy, w, h, ry, c, aspect)
    local rx = ry / aspect
    -- stack of rects that trace a quarter circle at each corner
    for _, f in ipairs({ { 1.0, 0.0 }, { 0.98, 0.29 }, { 0.92, 0.6 }, { 0.8, 0.8 }, { 0.6, 0.92 }, { 0.29, 0.98 }, { 0.0, 1.0 } }) do
        local ix, iy = (1 - f[1]) * rx, (1 - f[2]) * ry
        rect(cx, cy, w - 2 * ix, h - 2 * iy, c)
    end
end

-- ---------------------------------------------------------------- phone in hand
local function handOut()
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) or IsPedSwimming(ped) or IsPedRagdoll(ped) then return end
    local model = nil
    for _, m in ipairs({ `prop_amb_phone`, `prop_npc_phone_02`, `prop_phone_ing` }) do
        if IsModelInCdimage(m) then model = m break end
    end
    if model and GMC.loadModel(model) then
        local p = GetEntityCoords(ped)
        prop = CreateObject(model, p.x, p.y, p.z, false, false, false)
        AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, false, 2, true)
        SetModelAsNoLongerNeeded(model)
    end
    if GMC.loadAnimDict('cellphone@') then
        TaskPlayAnim(ped, 'cellphone@', 'cellphone_text_in', 4.0, -1.0, -1, 50, 0, false, false, false)
        CreateThread(function()
            Wait(450)
            if isOpen and not closing then
                TaskPlayAnim(PlayerPedId(), 'cellphone@', 'cellphone_text_read_base', 4.0, -1.0, -1, 49, 0, false, false, false)
            end
        end)
    end
end

local function handAway()
    local ped = PlayerPedId()
    if prop then
        if IsEntityPlayingAnim(ped, 'cellphone@', 'cellphone_text_read_base', 3) then
            TaskPlayAnim(ped, 'cellphone@', 'cellphone_text_out', 4.0, -1.0, -1, 50, 0, false, false, false)
            Wait(550)
        end
        if DoesEntityExist(prop) then DeleteEntity(prop) end
        prop = nil
    end
    StopAnimTask(ped, 'cellphone@', 'cellphone_text_read_base', 2.0)
    StopAnimTask(ped, 'cellphone@', 'cellphone_text_out', 2.0)
end

-- ---------------------------------------------------------------- apps
local function places()
    if GetResourceState('gmc_taxi') ~= 'started' then return {} end
    local ok, list = pcall(function() return exports.gmc_taxi:Destinations() end)
    return ok and list or {}
end

local close -- forward

-- ---------------------------------------------------------------- Maps / Homes / Rides
local function ex(res, fn, ...)
    if GetResourceState(res) ~= 'started' then return nil end
    local args = { ... }
    local ok, a, b, c = pcall(function() return exports[res][fn](nil, table.unpack(args)) end)
    if not ok then print(('[gmc_phone] %s:%s - %s'):format(res, fn, tostring(a))) return nil end
    return a, b, c
end

local DIRS = { 'N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW' }
local function where(coords)
    local p = GetEntityCoords(PlayerPedId())
    local dx, dy = coords.x - p.x, coords.y - p.y
    local m = math.sqrt(dx * dx + dy * dy)
    if m < 120.0 then return 'You are here', true, m end
    local deg = (math.deg(math.atan(dx, dy)) + 360.0) % 360.0
    return ('%.1f mi %s'):format(m / 1609.0, DIRS[math.floor((deg + 22.5) / 45.0) % 8 + 1]), false, m
end

local function routeTo(label, c)
    SetNewWaypoint(c.x, c.y)
    GMC.notify('Maps', ('Route set: %s'):format(label), 'success')
end

-- a list of places, nearest first
local function placeRows(list)
    local rows = {}
    for _, p in ipairs(list) do
        local dist, here, m = where(p.coords)
        rows[#rows + 1] = { label = p.label, info = p.info and (dist .. '  -  ' .. p.info) or dist, dim = here, m = m,
            act = function() routeTo(p.label, p.coords) end }
    end
    table.sort(rows, function(a, b) return a.m < b.m end)
    return rows
end

local function category(label, info, list, empty)
    return { label = label, info = info, more = true, sub = function()
        local rows = placeRows(list)
        if #rows == 0 then rows[1] = { label = empty or 'Nothing here yet' } end
        return { title = label, rows = rows, info = 'Pick one: it goes on your map with a route.' }
    end }
end

local function mapsRows()
    local rows = {}
    -- things you need to take care of first
    local todo = {}
    local mine = lib.callback.await('gmc_cityhall:mine', false)
    if mine then
        local unreg = 0
        for _, p in ipairs(mine.papers or {}) do if not p.registered then unreg = unreg + 1 end end
        if unreg > 0 then todo[#todo + 1] = { label = 'City Hall - register your ride', coords = vector3(-543.0, -206.4, 38.2), info = ('%d unregistered'):format(unreg) } end
        if not mine.drive then todo[#todo + 1] = { label = 'City Hall - driver\'s license', coords = vector3(-543.0, -206.4, 38.2), info = 'You don\'t have one' } end
    end
    for _, r in ipairs(placeRows(todo)) do r.label = '! ' .. r.label rows[#rows + 1] = r end

    local homes = {}
    local list = ex('gmc_property', 'PhoneHomes') or {}
    for _, h in ipairs(list) do if h.owned then homes[#homes + 1] = { label = 'Home: ' .. h.label, coords = h.door } end end
    for _, r in ipairs(placeRows(homes)) do rows[#rows + 1] = r end

    local town = {}
    for _, p in ipairs(places()) do town[#town + 1] = { label = p.label, coords = p.coords } end
    rows[#rows + 1] = category('Around town', 'Earl\'s, City Hall, the hospital, the garage...', town)
    rows[#rows + 1] = category('Clubhouses', 'Every MC in the city, and the compound', ex('gmc_turf', 'MapPlaces') or {})
    local venues = {}
    for _, v in ipairs(ex('gmc_places', 'PhonePlaces') or {}) do
        if v.kind == 'venue' then
            local c = v.door and vector3(v.door.x, v.door.y, v.door.z) or v.centre
            if c then venues[#venues + 1] = { label = v.label, coords = c, info = v.door and 'Open to everybody' or 'Go there - the door shows up when you are close' } end
        end
    end
    rows[#rows + 1] = category('Nightlife & venues', 'The Diamond Casino, the LS Car Meet, Record A Studios', venues)
    rows[#rows + 1] = category('Services', 'Guns, hospital, impound, garage', {
        { label = 'Ammu-Nation', coords = vector3(12.4, -1105.8, 29.8), info = 'Guns, gun license' },
        { label = 'City Hall', coords = vector3(-543.0, -206.4, 38.2), info = 'Licenses, registration, jobs' },
        { label = 'Pillbox Hill Medical', coords = vector3(298.6, -584.5, 43.3) },
        { label = 'Impound Lot', coords = vector3(409.6, -1623.2, 29.3), info = 'Towed vehicles' },
        { label = 'Legion Square Garage', coords = vector3(213.8, -808.5, 31.0) },
        { label = 'The Patch Maker (tattoos)', coords = vector3(322.1, 180.5, 103.6), info = 'Start your own club' },
    })
    if IsWaypointActive() then
        rows[#rows + 1] = { label = 'Clear my route', info = 'Removes the waypoint', act = function() SetWaypointOff() GMC.notify('Maps', 'Route cleared.', 'inform') end }
    end
    return rows, 'Nearest first. A = route there, B = back.'
end

local function homesRows()
    local list, have, max = ex('gmc_property', 'PhoneHomes')
    local rows = {}
    for _, h in ipairs(list or {}) do
        local dist = where(h.door)
        rows[#rows + 1] = { label = h.label, more = true,
            info = h.owned and ('YOURS  -  ' .. dist) or ('$%s  -  %s'):format(commas(h.price), dist),
            sub = function()
                local opts = {}
                if not h.owned then
                    opts[#opts + 1] = { label = ('Buy it now - $%s'):format(commas(h.price)), info = 'Paid from your bank account. Stash and garage at the door.',
                        act = function()
                            local ok, msg = exports.gmc_property:PhoneBuyHome(h.id)
                            if ok then
                                PlaySoundFrontend(-1, 'PROPERTY_PURCHASE', 'HUD_AWARDS', true)
                                GMC.notify('Homes', ('The %s is yours. It\'s on your map.'):format(h.label), 'success')
                            else GMC.notify('Homes', msg or 'Not now.', 'error') end
                        end }
                end
                opts[#opts + 1] = { label = 'Route to it', info = dist, act = function() routeTo(h.label, h.door) end }
                return { title = h.label, rows = opts, info = h.owned and 'Your home.' or ((h.desc or 'Studio apartment.') .. ' Stash inside, garage at the door.') }
            end }
    end
    if #rows == 0 then rows[1] = { label = 'No listings right now' } end
    table.insert(rows, 1, { label = 'APARTMENTS', info = 'Stash and garage at the door' })
    -- homes, clubhouses & businesses (gmc_places, 2026-12-06): everything bob74 loads
    local places = ex('gmc_places', 'PhonePlaces') or {}
    local GROUPS = { { 'home', 'MORE HOMES', 'Apartments, penthouses, houses in the hills' }, { 'clubhouse', 'CLUBHOUSES', 'Stash inside, garage at the door' },
        { 'business', 'BUSINESSES', 'They make money every game day' } }
    for _, g in ipairs(GROUPS) do
        local first = true
        for _, p in ipairs(places) do
            if p.kind == g[1] then
                if first then rows[#rows + 1] = { label = g[2], info = g[3] } first = false end
                local spot = p.door and vector3(p.door.x, p.door.y, p.door.z) or p.centre
                local dist = spot and where(spot) or ''
                rows[#rows + 1] = { label = p.label, more = true,
                    info = p.mine and ('YOURS  -  ' .. dist) or p.taken and 'SOLD' or ('$%s  -  %s'):format(commas(p.price or 0), dist),
                    sub = function()
                        local opts = {}
                        if not p.mine and not p.taken then
                            opts[#opts + 1] = { label = ('Buy it now - $%s'):format(commas(p.price or 0)), info = 'Paid from your bank account.',
                                act = function()
                                    local ok, msg = exports.gmc_places:PhoneBuyPlace(p.id)
                                    if ok then
                                        PlaySoundFrontend(-1, 'PROPERTY_PURCHASE', 'HUD_AWARDS', true)
                                        GMC.notify('Real Estate', p.door and ('The %s is yours. It is on your map.'):format(p.label)
                                            or ('The %s is yours. Go there - the door shows on your map once you are close.'):format(p.label), 'success', 10000)
                                    else GMC.notify('Real Estate', msg or 'Not now.', 'error') end
                                end }
                        end
                        if spot then opts[#opts + 1] = { label = p.door and 'Route to the door' or 'Route to the area', info = dist, act = function() routeTo(p.label, spot) end } end
                        return { title = p.label, rows = opts, info = p.desc or '' }
                    end }
            end
        end
    end
    return rows, ('You own %d of %d. Buy straight from the phone - paid from your bank.'):format(have or 0, max or 1)
end

local function ridesRows()
    local list, fee, impound = ex('gmc_property', 'PhoneRides')
    local papers = {}
    local mine = lib.callback.await('gmc_cityhall:mine', false)
    for _, p in ipairs(mine and mine.papers or {}) do papers[p.plate] = p end
    local rows = {}
    for _, v in ipairs(list or {}) do
        local p = papers[v.plate]
        local paper = not p and '' or (p.registered and '  -  registered' or (p.overdue and '  -  TAG EXPIRED' or ('  -  tag: %d game hours left'):format(math.max(0, math.floor((p.left or 0) / (60 * (GmcTime and GmcTime.SecondsPerGameMinute or 2)) + 0.5)))))
        local status = ({ garage = 'In the garage', out = 'Out on the street', impound = 'At the impound lot' })[v.status] or v.status
        rows[#rows + 1] = { label = ('%s  [%s]'):format(v.name, v.plate), info = status .. paper, dim = v.status == 'impound', more = true,
            sub = function()
                local opts = {}
                local gFee, sFee, iFee = ex('gmc_property', 'ValetFees')
                local vFee = ({ garage = gFee, out = sFee, impound = iFee })[v.status]
                opts[#opts + 1] = { label = ('Bring it to me - $%d'):format(vFee or fee or 0),
                    info = v.status == 'impound' and 'Kickstand Valet pays the impound and rides it to you.' or 'Kickstand Valet rides it to you.',
                    act = function() exports.gmc_property:PhoneValet(v.plate) end }
                if v.status == 'out' then
                    opts[#opts + 1] = { label = 'Where is it?', info = 'Marks it on your map', act = function() exports.gmc_property:PhoneLocate(v.plate) end }
                else
                    opts[#opts + 1] = { label = 'Route to the impound lot', info = ('Release fee $%d%s'):format(impound and impound.fee or 0, p and not p.registered and ' - register it at City Hall first' or ''),
                        act = function() routeTo('Impound Lot', impound.point) end }
                end
                if p and not p.registered then
                    opts[#opts + 1] = { label = 'Route to City Hall (register it)', info = p.overdue and 'Tag expired: police can arrest you and impound it' or 'Register before the tag runs out',
                        act = function() routeTo('City Hall', vector3(-543.0, -206.4, 38.2)) end }
                end
                return { title = v.name, rows = opts, info = ('Plate %s'):format(v.plate) }
            end }
    end
    if #rows == 0 then rows[1] = { label = 'No vehicles yet', info = 'Buy one at Earl\'s Used Bikes' } end
    return rows, 'Pick a vehicle: Kickstand Valet brings it to you, or find it on the map.'
end

local hasRides = false
local function checkRides()
    local list = ex('gmc_property', 'PhoneRides')
    hasRides = list ~= nil and #list > 0
end

local function buildApps()
    local list = {}
    for _, a in ipairs(ALL_APPS) do if a.id ~= 'rides' or hasRides then list[#list + 1] = a end end
    APPS = list
end

local function openApp(a)
    local rows, info = {}, nil
    if a.id == 'cab' then
        local coming = GetResourceState('gmc_taxi') == 'started' and exports.gmc_taxi:HasCab()
        if coming then
            rows[1] = { label = 'Cancel my cab', info = 'Your cab is on the way.', act = function() exports.gmc_taxi:CancelCab() end }
        else
            rows[1] = { label = 'Pick a spot on the map', info = 'Put your own waypoint down', act = function() exports.gmc_taxi:PickOnMap() end }
            for _, p in ipairs(places()) do
                rows[#rows + 1] = { label = p.label, info = p.here and 'You are here' or ('About $%d'):format(p.fare), dim = p.here,
                    act = function() exports.gmc_taxi:CallCabTo(p) end }
            end
        end
        info = 'Downtown Cab Co. - pick where you\'re going. Pay cash or card.'
    elseif a.id == 'maps' then
        rows, info = mapsRows()
    elseif a.id == 'homes' then
        rows, info = homesRows()
    elseif a.id == 'rides' then
        rows, info = ridesRows()
    elseif a.id == 'bank' then
        local cash, bank = money()
        rows = {
            { label = 'Bank account', info = '$' .. commas(bank), big = true },
            { label = 'Cash on you', info = '$' .. commas(cash), big = true },
        }
        info = 'Take out or put in cash at any ATM (A at the machine).'
    elseif a.id == 'calendar' then
        local t = { party = 'No club party tonight.', shops = '', week = {}, history = {} }
        if GetResourceState('gmc_story') == 'started' then
            local ok, r = pcall(function() return exports.gmc_story:Tonight() end)
            if ok and r then t = r else print('[gmc_phone] calendar: ' .. tostring(r)) end
        end
        if t.date then rows[#rows + 1] = { label = 'Today', info = t.date, big = true } end
        rows[#rows + 1] = { label = 'Tonight', info = t.party }
        -- the week's club parties, soonest first (2026-12-05: up top so they're easy to find)
        local today = GlobalState.gmcTime and GlobalState.gmcTime.day
        rows[#rows + 1] = { label = 'Club party nights', info = '20:00 - 04:00 at the clubhouse', big = true }
        for _, w in ipairs(t.week) do
            local d, club = w.label:match('^(.-): (.+)$')
            local inDays = today and ((w.night - today) % 7) or nil
            local when = inDays == 0 and 'TONIGHT' or (inDays == 1 and 'tomorrow' or (inDays and ('in %d days'):format(inDays) or ''))
            rows[#rows + 1] = { label = ('%s  -  %s'):format(d or '?', club or w.label), info = when }
        end
        if t.nextHoliday then rows[#rows + 1] = { label = 'Next holiday (every club parties)', info = t.nextHoliday } end
        if t.shops ~= '' then rows[#rows + 1] = { label = 'Shops', info = t.shops } end

        if t.history and #t.history > 0 then
            local went = 0
            for _, h in ipairs(t.history) do if h.status == 'attended' then went = went + 1 end end
            rows[#rows + 1] = { label = 'Past parties', info = ('Went to %d of the last %d'):format(went, #t.history), big = true }
            for i, h in ipairs(t.history) do
                if i > 5 then break end
                local mark = ({ attended = 'WENT', missed = 'MISSED', tonight = 'TONIGHT' })[h.status] or h.status
                rows[#rows + 1] = { label = ('%s  -  %s'):format(mark, h.club),
                    info = h.date .. (h.holiday and ('  (' .. h.holiday .. ')') or ''), dim = h.status == 'missed' }
            end
        end
        info = 'Scroll with the D-pad. A party counts once you hang out there a while.'
    elseif a.id == 'clubs' then
        if GetResourceState('gmc_turf') == 'started' then
            local ok, r = pcall(function() return exports.gmc_turf:PhoneRows() end)
            if ok and r then
                for _, row in ipairs(r) do
                    local id = row.id
                    rows[#rows + 1] = { label = row.label, info = row.info, dim = row.dim,
                        act = id and function() exports.gmc_turf:PhoneSelect(id) end or nil }
                end
            end
        end
        if GetResourceState('gmc_gangs') == 'started' then
            rows[#rows + 1] = { label = 'Street gangs', info = 'Their orders, their hoods, who wants you dead', more = true,
                sub = function()
                    local g = {}
                    local ok, r = pcall(function() return exports.gmc_gangs:PhoneRows() end)
                    if ok and r then
                        for _, row in ipairs(r) do
                            local id = row.id
                            g[#g + 1] = { label = row.label, info = row.info, dim = row.dim,
                                act = id and function() exports.gmc_gangs:PhoneSelect(id) end or nil }
                        end
                    end
                    if #g == 0 then g[1] = { label = 'No signal', info = 'Try again in a moment.' } end
                    return { title = 'Street gangs', rows = g, info = 'Gangs buy product from the clubs. Fill their orders and they ride with you.' }
                end }
        end
        if GetResourceState('gmc_story') == 'started' then
            local ok, r = pcall(function() return exports.gmc_story:OldLadyRow() end)
            if ok and r then rows[#rows + 1] = { label = r.label, info = r.info, act = r.act } end
        end
        info = 'Clubs, street gangs, your stash - and where you stand with everyone.'
    end
    app = { id = a.id, title = a.label, color = a.color, fg = a.fg, rows = rows, sel = 1, top = 1, info = info,
        pickable = a.id ~= 'bank', stack = {} }
    sound('Menu_Accept')
end

-- ---------------------------------------------------------------- drawing
local drawErr = false
local testPos = false -- console test only: draw the phone mid-screen so a screenshot can see it
local function draw()
    local aspect = GetAspectRatio(false)
    local now = GetGameTimer()
    local k = closing and (1.0 - math.min(1.0, (now - closedAt) / 220.0)) or math.min(1.0, (now - openedAt) / 260.0)
    local ease = 1.0 - (1.0 - k) ^ 3

    local H = 0.54
    local W = H * 0.48 / aspect
    local CX = testPos and 0.45 or (1.0 - 0.03 - W / 2)
    local CY = (testPos and 0.33 or (1.0 - 0.035 - H / 2)) + (1.0 - ease) * (H + 0.1)

    -- body + screen
    roundRect(CX, CY, W + 0.006 / aspect, H + 0.006, 0.03, { 70, 70, 76 }, aspect)  -- metal rim
    roundRect(CX, CY, W, H, 0.028, { 8, 8, 10 }, aspect)                           -- bezel
    local by = 0.010
    local SW, SH = W - 2 * by / aspect, H - 2 * by
    local SX0, SY0 = CX - SW / 2, CY - SH / 2
    local SX1, SY1 = SX0 + SW, SY0 + SH

    -- wallpaper: night-to-sunset gradient
    local top, mid, bot = { 22, 14, 48 }, { 150, 46, 104 }, { 246, 140, 64 }
    local bands = 28
    for i = 0, bands - 1 do
        local f = i / (bands - 1)
        local a, b, t
        if f < 0.55 then a, b, t = top, mid, f / 0.55 else a, b, t = mid, bot, (f - 0.55) / 0.45 end
        local c = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
        local bh = SH / bands
        local inset = (i == 0 or i == bands - 1) and 0.012 / aspect or 0.0
        rect(CX, SY0 + bh * (i + 0.5), SW - inset, bh + 0.0006, c)
    end

    -- status bar: time, signal, battery; and the camera "island"
    local hm, ap, day, t = clock()
    text(hm, SX0 + 0.014 / aspect, SY0 + 0.006, 0.34, { 255, 255, 255 })
    rect(CX, SY0 + 0.016, 0.05 / aspect, 0.014, { 0, 0, 0 })
    local bx = SX1 - 0.016 / aspect
    rect(bx - 0.006 / aspect, SY0 + 0.0165, 0.022 / aspect, 0.010, { 255, 255, 255 })        -- battery
    rect(bx - 0.006 / aspect + 0.012 / aspect, SY0 + 0.0165, 0.002 / aspect, 0.005, { 255, 255, 255 })
    for i = 1, 4 do                                                                         -- signal bars
        local h = 0.003 + i * 0.0025
        rect(bx - (0.036 - i * 0.0045) / aspect, SY0 + 0.0215 - h / 2, 0.003 / aspect, h, { 255, 255, 255 })
    end

    if not app then
        -- lock-screen style clock + day
        text(hm, CX, SY0 + 0.05, 1.25, { 255, 255, 255 }, 'c', 4)
        text(('%s  %s'):format(day or '', ap or ''), CX, SY0 + 0.122, 0.42, { 255, 235, 220 }, 'c')

        -- app grid
        local isz = 0.06
        local iw = isz / aspect
        local gap = (SW - COLS * iw) / (COLS + 1)
        for i, a in ipairs(APPS) do
            local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
            local ix = SX0 + gap + col * (iw + gap) + iw / 2
            local iy = SY0 + 0.200 + row * (isz + 0.037)
            if i == homeSel then roundRect(ix, iy, iw + 0.008 / aspect, isz + 0.008, 0.016, { 255, 255, 255 }, aspect) end
            roundRect(ix, iy, iw, isz, 0.014, a.color, aspect)
            if a.id == 'calendar' then
                text('TODAY', ix, iy - 0.025, 0.22, a.fg, 'c')
                text(day and day:sub(1, 3):upper() or '', ix, iy - 0.012, 0.5, { 30, 30, 30 }, 'c')
            else
                local sc = #a.glyph > 2 and 0.40 or 0.75
                text(a.glyph, ix, iy - (sc > 0.5 and 0.024 or 0.014), sc, a.fg, 'c', 4)
            end
            text(a.label, ix, iy + isz / 2 + 0.004, 0.3, { 255, 255, 255 }, 'c')
        end

        -- hint + home bar
        text('A open     B put away', CX, SY1 - 0.045, 0.28, { 255, 255, 255, 220 }, 'c')
        rect(CX, SY1 - 0.012, 0.07 / aspect, 0.004, { 255, 255, 255, 230 })
        return
    end

    -- app screen
    local hy = SY0 + 0.032
    rect(CX, hy + 0.028, SW, 0.056, app.color)
    text(app.title, SX0 + 0.012 / aspect, hy + 0.008, 0.55, app.fg)
    local listTop = hy + 0.062
    rect(CX, (listTop + SY1) / 2, SW - 0.012 / aspect, SY1 - listTop, { 246, 246, 248 }) -- page
    rect(CX, SY1 - 0.003, SW - 0.024 / aspect, 0.006, { 246, 246, 248 })

    local rowH = 0.05
    local infoH = app.info and 0.095 or 0.04
    local maxRows = math.max(1, math.floor((SY1 - listTop - infoH) / rowH))
    local n = #app.rows
    if app.sel < app.top then app.top = app.sel end
    if app.sel >= app.top + maxRows then app.top = app.sel - maxRows + 1 end
    if n == 0 then
        text('Nothing here right now.', CX, listTop + 0.02, 0.34, { 110, 110, 110 }, 'c')
    end
    local y = listTop
    local lx, rx = SX0 + 0.014 / aspect, SX1 - 0.014 / aspect
    for i = app.top, math.min(n, app.top + maxRows - 1) do
        local r = app.rows[i]
        local sel = app.pickable and i == app.sel
        if sel then rect(CX, y + rowH / 2, SW - 0.02 / aspect, rowH - 0.004, app.color) end
        local main = sel and app.fg or (r.dim and { 150, 150, 150 } or { 20, 20, 24 })
        local sub = sel and app.fg or { 120, 120, 128 }
        -- one line per row: long text is cut here and shown in full at the bottom when selected
        local function fit(str, n) str = tostring(str or '') return #str > n and (str:sub(1, n - 3) .. '...') or str end
        if r.more then text('>', rx, y + 0.010, 0.45, sub, 'r') end
        if r.big then
            text(r.label, lx, y + 0.005, 0.3, { 120, 120, 128 })
            text(fit(r.info, 30), lx, y + 0.019, 0.46, { 20, 20, 24 })
        else
            text(fit(r.label, 40), lx, y + 0.006, 0.38, main)
            text(fit(r.info, 50), lx, y + 0.027, 0.29, sub)
        end
        rect(CX, y + rowH, SW - 0.03 / aspect, 0.0012, { 220, 220, 226 })
        y = y + rowH
    end
    if n > maxRows then
        text(('%d / %d'):format(app.sel, n), rx, y + 0.002, 0.26, { 140, 140, 140 }, 'r')
    end
    local selRow = app.pickable and app.rows[app.sel]
    local bottom = app.info
    if selRow and selRow.info and (#tostring(selRow.info) > 50 or (selRow.big and #tostring(selRow.info) > 30)) then bottom = selRow.info end
    if bottom then
        text(bottom, lx, SY1 - infoH + 0.004, 0.27, { 100, 100, 108 }, nil, 4, lx, rx)
    end
    text(app.pickable and 'A select     B back' or 'B back', CX, SY1 - 0.026, 0.27, { 120, 120, 128 }, 'c')
end

-- ---------------------------------------------------------------- open / close / input
local BLOCK = { 172, 173, 174, 175, 176, 177, 27, 37, 24, 25, 44, 45, 47, 51, 140, 141, 142, 143, 80, 85, 99, 100, 157, 158, 160, 164, 165 }

close = function()
    if not isOpen or closing then return end
    closing, closedAt = true, GetGameTimer()
    sound('Put_Away')
    CreateThread(function()
        handAway()
        Wait(250)
        isOpen, closing, app = false, false, nil
    end)
end

local function open()
    if isOpen or IsEntityDead(PlayerPedId()) then return end
    isOpen, closing, app, homeSel = true, false, nil, 1
    openedAt = GetGameTimer()
    buildApps()
    CreateThread(function() checkRides() buildApps() end)
    sound('Pull_Out')
    CreateThread(handOut)
    CreateThread(function()
        Wait(150) -- don't count the button that opened it
        while isOpen do
            for _, c in ipairs(BLOCK) do DisableControlAction(0, c, true) end
            local ok, e = pcall(draw)
            if not ok and not drawErr then drawErr = true print('[gmc_phone] draw error: ' .. tostring(e)) end
            if IsPauseMenuActive() or IsEntityDead(PlayerPedId()) then close() end
            if not closing then
                local up, down = IsDisabledControlJustPressed(0, 172), IsDisabledControlJustPressed(0, 173)
                local left, right = IsDisabledControlJustPressed(0, 174), IsDisabledControlJustPressed(0, 175)
                local a, b = IsDisabledControlJustPressed(0, 176), IsDisabledControlJustPressed(0, 177)
                if not app then
                    local n = #APPS
                    if left then homeSel = homeSel > 1 and homeSel - 1 or n sound('Menu_Navigate')
                    elseif right then homeSel = homeSel < n and homeSel + 1 or 1 sound('Menu_Navigate')
                    elseif up and homeSel - COLS >= 1 then homeSel = homeSel - COLS sound('Menu_Navigate')
                    elseif down and homeSel + COLS <= n then homeSel = homeSel + COLS sound('Menu_Navigate')
                    elseif a then openApp(APPS[homeSel])
                    elseif b then close() end
                else
                    local n = #app.rows
                    if app.pickable and n > 0 and up then app.sel = app.sel > 1 and app.sel - 1 or n sound('Menu_Navigate')
                    elseif app.pickable and n > 0 and down then app.sel = app.sel < n and app.sel + 1 or 1 sound('Menu_Navigate')
                    elseif a and app.pickable and app.rows[app.sel] and app.rows[app.sel].sub then
                        local r = app.rows[app.sel]
                        local ok, page = pcall(r.sub)
                        if ok and page then
                            app.stack[#app.stack + 1] = { title = app.title, rows = app.rows, sel = app.sel, top = app.top, info = app.info }
                            app.title, app.rows, app.sel, app.top, app.info = page.title or app.title, page.rows or {}, 1, 1, page.info
                            sound('Menu_Accept')
                        elseif not ok then print('[gmc_phone] ' .. tostring(page)) end
                    elseif a and app.pickable and app.rows[app.sel] and app.rows[app.sel].act then
                        local act = app.rows[app.sel].act
                        sound('Menu_Accept')
                        close()
                        CreateThread(act)
                    elseif b then
                        local prev = app.stack and table.remove(app.stack)
                        if prev then app.title, app.rows, app.sel, app.top, app.info = prev.title, prev.rows, prev.sel, prev.top, prev.info
                        else app = nil end
                        sound('Menu_Back')
                    end
                end
            end
            Wait(0)
        end
    end)
end

exports('Open', open)
exports('Close', close)
exports('IsOpen', function() return isOpen end)
RegisterCommand('phone', function() if isOpen then close() else open() end end, false)

-- D-pad Left is also "offer product" when a buyer is next to you (gmc_turf): that wins.
local function offering()
    if GetResourceState('gmc_turf') ~= 'started' then return false end
    local ok, yes = pcall(function() return exports.gmc_turf:OfferingProduct() end)
    return ok and yes
end

-- D-pad Left (Q on keyboard, control 52) pulls the phone out. B puts it away.
CreateThread(function()
    while true do
        Wait(0)
        if not isOpen and not closing and IsControlJustReleased(0, 52)
            and not IsPauseMenuActive() and not GMC.isMenuOpen()
            and UpdateOnscreenKeyboard() ~= 0 and not IsEntityDead(PlayerPedId())
            and GetGameTimer() - (closedAt or 0) > 400 and not offering() then
            open()
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and prop and DoesEntityExist(prop) then DeleteEntity(prop) end
end)

-- console test hook (server console: gmcphone [1-4 | close | test = draw mid-screen for screenshots])
RegisterNetEvent('gmc_phone:debug', function(arg)
    if arg == 'close' then close() return end
    if arg == 'test' then testPos = not testPos return end
    local row = tonumber(arg and arg:match('^sub(%d+)$'))
    if row and app and app.rows[row] and app.rows[row].sub then
        local page = app.rows[row].sub()
        app.stack[#app.stack + 1] = { title = app.title, rows = app.rows, sel = app.sel, top = app.top, info = app.info }
        app.title, app.rows, app.sel, app.top, app.info = page.title or app.title, page.rows or {}, 1, 1, page.info
        return
    end
    if not isOpen then open() Wait(300) end
    local i = tonumber(arg)
    if i and APPS[i] then homeSel = i openApp(APPS[i]) elseif isOpen then app = nil end
end)
