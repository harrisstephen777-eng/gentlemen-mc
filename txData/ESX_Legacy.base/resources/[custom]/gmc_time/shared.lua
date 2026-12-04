GmcTime = {}

-- GTA's normal speed: 1 game minute = 2 real seconds (a game day = 48 real minutes)
GmcTime.SecondsPerGameMinute = 2

-- Where the clock starts the very first time the server runs it.
GmcTime.FirstStart = { day = 4, hour = 8 } -- Thursday 08:00

GmcTime.Days = { [0] = 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday' }

function GmcTime.Format(t)
    return ('%s %02d:%02d'):format(GmcTime.Days[t.day], t.hour, t.minute)
end

-- ---------------------------------------------------------------------------
-- Calendar. t.abs = game days since the clock began (t.day = t.abs % 7).
-- A game year is 365 game days (about 12 real days), so holidays come around
-- every real day or two. CalendarShift lines the game date up with the real
-- date on the day this was added (Dec 4).
GmcTime.CalendarShift = 0
GmcTime.Months = { 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec' }
local monthDays = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- Every club throws a major party on the night of each holiday.
GmcTime.Holidays = {
    { 1, 1, 'New Year\'s Day' }, { 2, 14, 'Valentine\'s Day' }, { 3, 17, 'St. Patrick\'s Day' },
    { 5, 25, 'Memorial Day' }, { 7, 4, 'Independence Day' }, { 9, 7, 'Labor Day' },
    { 10, 31, 'Halloween' }, { 11, 11, 'Veterans Day' }, { 11, 26, 'Thanksgiving' },
    { 12, 24, 'Christmas Eve' }, { 12, 25, 'Christmas' }, { 12, 31, 'New Year\'s Eve' },
}

function GmcTime.Date(abs)
    local doy = (abs + GmcTime.CalendarShift) % 365
    for m = 1, 12 do
        if doy < monthDays[m] then return m, doy + 1 end
        doy = doy - monthDays[m]
    end
    return 12, 31
end

function GmcTime.FormatDate(abs)
    local m, d = GmcTime.Date(abs)
    return ('%s %s %d'):format(GmcTime.Days[abs % 7]:sub(1, 3), GmcTime.Months[m], d)
end

function GmcTime.HolidayOn(abs)
    local m, d = GmcTime.Date(abs)
    for _, h in ipairs(GmcTime.Holidays) do
        if h[1] == m and h[2] == d then return h[3] end
    end
    return nil
end

-- the next holiday from today: name, days away, abs day
function GmcTime.NextHoliday(abs)
    for i = 0, 365 do
        local h = GmcTime.HolidayOn(abs + i)
        if h then return h, i, abs + i end
    end
end

-- Parties run 20:00 - 04:00. The party "day" is the evening it started.
GmcTime.PartyStart, GmcTime.PartyEnd = 20, 4
function GmcTime.PartyDay(t)
    if not t or not t.abs then return nil end
    if t.hour >= GmcTime.PartyStart then return t.abs end
    if t.hour < GmcTime.PartyEnd then return t.abs - 1 end
    return nil
end

-- Is it this club's party right now? (its weekly night, or any holiday night)
function GmcTime.IsPartyNight(night, t)
    if not t then return false end
    if not t.abs then -- old clock data: weekly nights only
        if t.day == night and t.hour >= GmcTime.PartyStart then return true end
        return t.day == (night + 1) % 7 and t.hour < GmcTime.PartyEnd
    end
    local pd = GmcTime.PartyDay(t)
    if not pd then return false end
    return pd % 7 == night or GmcTime.HolidayOn(pd) ~= nil
end
