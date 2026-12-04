Config = {}

-- Coordinates are a placeholder, NOT walked-and-verified in-game - flagged
-- honestly rather than presented as confirmed. Picked a generically
-- industrial/dockside area of Los Santos as a plausible "hidden warehouse"
-- spot. If the ped lands somewhere wrong (inside geometry, floating, etc.),
-- the fix is: walk to the actual spot you want, run a coords command, and
-- report the real numbers back for a precise correction - same workflow
-- used all through this project rather than guessing again blind.
Config.NPCCoords = vector4(852.75, -2101.4, 30.46, 200.0)
-- g_m_y_mexgoon_02 - a standard vanilla GTA V ped model (cartel/gang goon),
-- already confirmed to load correctly in this same style of setup earlier -
-- avoided guessing an obscure/uncertain model name given the real crash
-- risk an invalid model caused elsewhere in this project (an unbounded
-- RequestModel wait loop with no timeout hung an entire menu system for
-- every ped after it once, on the old server).
Config.NPCModel = `g_m_y_mexgoon_02`
Config.InteractDistance = 2.5

Config.LaunderItem = 'black_money' -- stock ox_inventory item, label "Dirty Money"
Config.CutPercent = 15 -- the operation keeps this %, player gets the rest
Config.DurationMs = 5 * 60 * 1000 -- 5 minutes

-- Server allows a small grace window below the full duration when checking
-- elapsed real time, purely to absorb normal network/tick latency between
-- the client's progress bar finishing and the server processing the
-- completion event - NOT a way to shortcut the wait (see server/main.lua,
-- the check is `elapsed < DurationMs - GraceMs`, still measured against the
-- server's own clock, never the client's).
Config.GraceMs = 3000
