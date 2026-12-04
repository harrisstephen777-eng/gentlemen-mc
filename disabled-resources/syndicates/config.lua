Config = {}

-- Turf coordinates are placeholders, NOT walked-and-verified in-game - same
-- caveat as every other coordinate in this project (see cartel_laundering's
-- config.lua). If a turf zone lands somewhere wrong, walk to the real spot,
-- run a coords command, and report the real numbers back for a correction.
Config.Syndicates = {
    {
        name = 'marabunta',
        label = 'Marabunta Grande',
        turf = {
            id = 'turf_grovest',
            coords = vector3(103.0, -1957.0, 21.0),
            radius = 40.0,
            blipColor = 1, -- red
        },
        hq = {
            coords = vector3(114.0, -1961.0, 21.0),
            radius = 2.5,
        },
        stash = { slots = 50, weight = 200000 },
        grades = {
            [0] = { name = 'associate',  label = 'Associate',  salary = 50 },
            [1] = { name = 'enforcer',   label = 'Enforcer',   salary = 75 },
            [2] = { name = 'lieutenant', label = 'Lieutenant', salary = 100 },
            [3] = { name = 'boss',       label = 'Boss',       salary = 150 },
        },
    },
    {
        name = 'vespucci_cartel',
        label = 'Vespucci Cartel',
        turf = {
            id = 'turf_vespucci',
            coords = vector3(-1156.0, -1520.0, 4.0),
            radius = 40.0,
            blipColor = 5, -- yellow (blue blended into the ocean right next to this HQ)
        },
        hq = {
            coords = vector3(-1159.1, -1520.0, 10.6), -- reported live in-game by the player
            radius = 2.5,
        },
        stash = { slots = 50, weight = 200000 },
        grades = {
            [0] = { name = 'associate',  label = 'Associate',  salary = 50 },
            [1] = { name = 'enforcer',   label = 'Enforcer',   salary = 75 },
            [2] = { name = 'lieutenant', label = 'Lieutenant', salary = 100 },
            [3] = { name = 'boss',       label = 'Boss',       salary = 150 },
        },
    },
}

Config.CaptureMs = 60 * 1000              -- how long you must hold a turf zone alone to capture it
Config.CaptureGraceMs = 3000              -- absorbs network/tick latency in the server's elapsed-time check, same role as cartel_laundering's Config.GraceMs
Config.CaptureCheckIntervalMs = 2000      -- server re-validates position/job at this cadence during an active capture
Config.TurfIncome = 500                   -- passive income per tick, paid to whichever syndicate currently owns a turf
Config.TurfIncomeTickMs = 5 * 60 * 1000   -- 5 minutes

-- Recruited NPCs are paid for out of the syndicate's balance (the same pot
-- turf income feeds), capped per type so a syndicate can't spawn an
-- unbounded number of peds. They are NOT persisted in the database - a
-- resource restart resets everyone's count back to 0 and any peds still
-- physically in the world get cleaned up on stop. That's an accepted
-- limitation for what's meant to be a flavor feature, not a deliberate
-- design goal.
Config.NpcTypes = {
    follower = { label = 'Enforcer', cost = 1000, max = 2, model = `g_m_y_mexgoon_02` }, -- follows you, fights with you
    guard    = { label = 'Guard',    cost = 750,  max = 2, model = `g_m_y_mexgoon_02` }, -- stationed at the turf, fights if attacked
    flavor   = { label = 'Associate', cost = 250, max = 3, model = `g_m_y_mexgoon_02` }, -- ambient, wanders near the turf, no combat
}
