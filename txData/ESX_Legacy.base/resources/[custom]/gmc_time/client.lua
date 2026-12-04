-- Keep this player's sky/clock on the server's time.
CreateThread(function()
    while true do
        local t = GlobalState.gmcTime
        if t then NetworkOverrideClockTime(t.hour, t.minute, 0) end
        Wait(GmcTime.SecondsPerGameMinute * 1000)
    end
end)
