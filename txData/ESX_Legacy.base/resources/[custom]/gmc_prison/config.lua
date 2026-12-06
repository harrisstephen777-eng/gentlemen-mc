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
-- (2026-12-06, user: "in the daytime there should be 10 times more inmates on the yard"): every
-- crew and the roamers are multiplied by this. 10x (about 260 people) is past what GTA can run
-- as scripted people at once, so it's set where the game stays smooth; raise it if it does.
Config.YardCrowd = 4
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

-- (2026-12-06) THE REAL YARD, measured in game. The point above (and gmc_law's old yard
-- point) is on a raised, roofed platform 5 m above the exercise yard, which is why crews
-- ended up on rooftops and behind fences. Now the yard is found every time it fills up:
-- start at the yard's own weight bench (prop_pris_bench_01, found in the game), then walk a
-- 2 m grid outward over open ground only - same level (< 0.7 m step), nothing in the way at
-- knee and chest height (fences stop it), open sky above. Everybody stands on those cells.
Config.Survey = {
    seedModel = `prop_pris_bench_01`, seedNear = vector3(1691.6, 2565.7, 45.56), seedSearch = 120.0,
    step = 2.0, maxRange = 45.0, maxCells = 3500,   -- the yard: 45 m round the weight cage (2026-12-06, from the survey picture)
}

-- (2026-12-06) PRISON REP: every inmate (or guard) you put down counts. Enough wins and you
-- run the yard.
Config.Ranks = {
    { wins = 0,  title = 'Fish' },
    { wins = 3,  title = 'Known' },
    { wins = 8,  title = 'Respected' },     -- crews let you walk through their part of the yard
    { wins = 15, title = 'Shot caller' },   -- nobody steps to you first
    { wins = 25, title = 'Prison boss' },   -- the yard is yours: every crew backs you
}

-- (2026-12-06) GUARDS carry a pistol on the hip. Put one down and you can take it - firing it
-- starts a riot: every guard in the yard comes for you, and it puts time on your sentence.
Config.Riot = { extraSeconds = 600, calmAfter = 180 }
Config.GuardResponse = { after = 3, warnRadius = 5.0 }   -- seconds before guards come to break up YOUR fight
Config.SurveyDump = false -- (debug) log the fences and the walked yard

-- PRISON LIFE (2026-12-06, user: "some people have penitentiary sentences of life... smuggle
-- drugs and sell drugs and cigarettes... a lockdown time and your own cell... if you are a
-- club president or a gang boss you can't stay in jail too long... ask people to join my club")
Config.Life = {
    lockdown = { from = 20, to = 6 },  -- game hours: everybody in their cell (2026-12-06: from dark, 20:00)
    lockdownGrace = 30,                -- real seconds to get there before the guards walk you
    cigPrice = 15,                     -- a pack at the commissary (from your bank)
    labels = { cigs = 'Cigarettes', weed = 'Weed', meth = 'Meth', coke = 'Coke' },
    units = { cigs = 'pack', weed = 'bag', meth = 'bag', coke = 'bag' },
    sell = { cigs = { 20, 35 }, weed = { 150, 220 }, meth = { 320, 450 }, coke = { 420, 600 } }, -- paid by his people outside
    buy = { weed = 60, meth = 150, coke = 225 },  -- smuggling cost per unit when your stash outside is empty
    bribe = 400,                        -- the guard who carries it in
    smuggleMax = 5,                     -- units per package
    smuggleEta = { 90, 180 },           -- real seconds until it reaches you
    caughtChance = 15, caughtSeconds = 600,
    -- (2026-12-06, user: "escape may not be impossible if I can bribe one of the officers; if they
    -- agree they bring me whatever I need to break out, and it won't be noticed I'm gone until the
    -- next day"). Offer a guard money (bank). The more, the likelier he takes it. A guard who says
    -- no may write you up; a few take the money and set you up. Once the tools are in your cell,
    -- cut out after lights-out; nobody notices until the morning count (lockdown's end).
    breakout = {
        offers = { { cash = 5000, chance = 35 }, { cash = 10000, chance = 60 }, { cash = 20000, chance = 85 } },
        reportChance = 30, reportSeconds = 900,   -- a guard who refuses writes you up (+15 min)
        setupChance = 10,                         -- takes the money, then a shakedown finds the tools (+20 min)
        setupSeconds = 1200,
        eta = { 120, 300 },                       -- real seconds until the tools reach your cell
    },
    refuse = 20,                        -- % an inmate says no
    snitch = 6, snitchSeconds = 300,    -- % he talks: shakedown, contraband gone, time added
    sellEvery = 5,                      -- seconds between sales
    recruitBase = 15, recruitPerRank = 12, recruitEvery = 20,
    -- the boss is away: after graceSec inside, every everySec the club pays for protection
    Boss = { graceSec = 900, everySec = 600, base = 250, perMember = 40, walkMax = 0.5 },
}
