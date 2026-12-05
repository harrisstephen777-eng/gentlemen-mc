Config = {}

-- Bolingbroke Penitentiary yard (same point gmc_law puts you in)
Config.Yard = vector3(1691.6, 2565.7, 45.56)
Config.ActiveRange = 180.0   -- the prison fills up when you're this close (or locked up)

Config.InmateModels = { `s_m_y_prisoner_01`, `s_m_y_prismuscl_01`, `u_m_y_prisoner_01` }
Config.GuardModel = `s_m_m_prisguard_01`

-- Each group holds a piece of the yard. offset = from the yard point (snapped to walkable ground).
-- id matches the club / gang id elsewhere, so your own club treats you as one of theirs.
Config.Groups = {
    { id = 'crowns',         name = 'Chamberlain Crowns', offset = vector2(-28.0, 18.0),  count = 4, colour = 27 },
    { id = 'lobos',          name = 'Rancho Lobos',       offset = vector2(-30.0, -16.0), count = 4, colour = 5 },
    { id = 'hermanos',       name = 'El Burro Hermanos',  offset = vector2(0.0, -32.0),   count = 4, colour = 47 },
    { id = 'iron_saints',    name = 'Iron Saints MC',     offset = vector2(30.0, -18.0),  count = 3, colour = 40 },
    { id = 'black_vultures', name = 'Black Vultures MC',  offset = vector2(32.0, 16.0),   count = 3, colour = 1 },
    { id = 'steel_pilgrims', name = 'Steel Pilgrims MC',  offset = vector2(2.0, 34.0),    count = 3, colour = 3 },
}
Config.TurfRadius = 9.0
Config.HangOut = { 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_STAND_IMPATIENT', 'WORLD_HUMAN_MUSCLE_FREE_WEIGHTS',
    'WORLD_HUMAN_PUSH_UPS', 'WORLD_HUMAN_SIT_UPS', 'WORLD_HUMAN_DRUG_DEALER' }

Config.Roamers = 5           -- inmates walking the yard with no crew
Config.RoamRadius = 38.0

-- Guards: some posted, some walking the yard with nightsticks.
Config.Guards = {
    posted = { vector2(0.0, 0.0), vector2(-14.0, 2.0), vector2(16.0, -2.0) },
    patrols = 3,
}

-- Fights between crews
Config.Fights = {
    everyMin = 70, everyMax = 160,   -- seconds between fights
    perSide = { 2, 3 },
    lasts = 30,                      -- seconds before the guards break it up
}

-- Standing in another crew's turf: warned, then jumped.
Config.Trespass = { warnAfter = 3, jumpAfter = 12 }
