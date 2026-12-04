GmcTime = {}

-- GTA's normal speed: 1 game minute = 2 real seconds (a game day = 48 real minutes)
GmcTime.SecondsPerGameMinute = 2

-- Where the clock starts the very first time the server runs it.
GmcTime.FirstStart = { day = 4, hour = 8 } -- Thursday 08:00

GmcTime.Days = { [0] = 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday' }

function GmcTime.Format(t)
    return ('%s %02d:%02d'):format(GmcTime.Days[t.day], t.hour, t.minute)
end
