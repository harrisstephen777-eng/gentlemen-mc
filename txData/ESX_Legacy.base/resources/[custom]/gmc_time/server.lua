-- The server owns the clock. Game time is computed from the real clock plus
-- a saved offset, so it keeps running smoothly across server restarts.
local SPM = GmcTime.SecondsPerGameMinute
local WEEK = 7 * 24 * 60
local offset = nil

local function now()
    local total = math.floor(os.time() / SPM) + (offset or 0) -- game minutes
    return {
        abs = total // 1440,
        day = (total // 1440) % 7,
        hour = (total // 60) % 24,
        minute = total % 60,
    }
end

exports('GetTime', now)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS gmc_settings (
        setting_key VARCHAR(50) NOT NULL PRIMARY KEY,
        setting_value TEXT NOT NULL
    )]])
    local saved = MySQL.scalar.await('SELECT setting_value FROM gmc_settings WHERE setting_key = ?', { 'clock_offset' })
    if saved then
        offset = tonumber(saved)
    else
        local base = math.floor(os.time() / SPM) % WEEK
        local target = GmcTime.FirstStart.day * 1440 + GmcTime.FirstStart.hour * 60
        offset = target - base
        MySQL.insert.await('INSERT INTO gmc_settings (setting_key, setting_value) VALUES (?, ?)', { 'clock_offset', tostring(offset) })
    end
    print(('[gmc_time] clock running: %s'):format(GmcTime.Format(now())))

    CreateThread(function()
        while true do
            GlobalState.gmcTime = now()
            Wait(SPM * 1000)
        end
    end)
end)
