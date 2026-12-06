Config = {}
Config.ActionKey = 51 -- E on keyboard, A on controller

-- The club that runs the city when the server starts (original to this server).
-- Whoever holds the compound is the dominant club: every drug and every
-- untraceable gun in the city comes through them.
Config.Home = { id = 'grim_wardens', name = 'Grim Wardens MC', leader = 'Big Abe' }
-- The Grim Wardens only patch in officers (Road Captain and up) of another club.

-- The other clubs (same ids as gmc_story). They party at their clubhouse on
-- their night (and every holiday) - that's where you do business with them.
Config.Clubs = {
    { id = 'rust_devils',    name = 'Rust Devils MC',    coords = vector3(939.6, -1458.0, 30.45), night = 2 },
    { id = 'iron_saints',    name = 'Iron Saints MC',    coords = vector3(273.3, -1825.2, 25.9),  night = 4 },
    { id = 'black_vultures', name = 'Black Vultures MC', coords = vector3(1997.5, 3060.1, 47.0), night = 5 },
    { id = 'steel_pilgrims', name = 'Steel Pilgrims MC', coords = vector3(982.0, -103.5, 74.8),   night = 6 },
    { id = 'coyote_kings',   name = 'Coyote Kings MC',   coords = vector3(-1478.3, -950.4, 9.3),  night = 0 },
}

-- The compound: the scrapyard in La Puerta, behind its fence.
Config.Compound = {
    label = 'The Compound',
    center = vector3(-455.0, -1705.0, 18.8), radius = 70.0,
    -- the open yard in the middle (walls measured in game: about 18 m clear all round)
    gate = vector3(-455.0, -1705.0, 18.8), gateRadius = 22.0, -- declare war anywhere in the yard
    flag = vector3(-458.0, -1699.0, 18.8),              -- hold this spot to take it
    quartermaster = vector4(-451.0, -1708.0, 18.8, 60.0),
    guards = {                                          -- a ring on open ground, 10-12 m out
        vector4(-455.0, -1693.0, 18.8, 180.0), vector4(-450.4, -1694.0, 18.8, 200.0), vector4(-444.0, -1700.4, 18.8, 245.0),
        vector4(-443.0, -1705.0, 18.8, 270.0), vector4(-444.0, -1709.6, 18.8, 290.0), vector4(-446.5, -1713.5, 18.8, 315.0),
        vector4(-455.0, -1717.0, 18.8, 0.0),   vector4(-459.6, -1716.0, 18.8, 20.0),  vector4(-466.0, -1709.6, 18.8, 70.0),
        vector4(-459.0, -1695.0, 18.8, 160.0),
    },
    raidFrom = { vector3(-422.0, -1705.0, 19.0), vector3(-455.0, -1736.0, 18.8), vector3(-428.0, -1722.0, 19.0) }, -- open sides: east and south
    blip = { sprite = 84, colour = 1 },
}

Config.GuardModels = { `a_m_m_salton_02`, `a_m_m_hillbilly_02`, `a_m_y_salton_01`, `g_m_m_armgoon_01`, `a_m_m_salton_04`, `s_m_m_bouncer_01` }
Config.RaiderModels = { `a_m_m_salton_01`, `a_m_y_methhead_01`, `a_m_m_hillbilly_01`, `a_m_y_hippy_01`, `a_m_m_salton_03` }
Config.QuartermasterModel = `g_m_m_armboss_01`
Config.GuardWeapons = { `WEAPON_PISTOL`, `WEAPON_MICROSMG`, `WEAPON_PUMPSHOTGUN`, `WEAPON_PISTOL` }

-- Product: bought only from the dominant club's quartermaster, sold anywhere.
-- Paid in dirty money (launder it at the night fence).
-- street = what a stranger pays per unit; mc = what a club pays at its party.
Config.Product = {
    { id = 'weed',   label = 'Weed',   unit = 'bag',  buy = 40,   street = { 80, 140 },    mc = 110 },
    { id = 'meth',   label = 'Meth',   unit = 'bag',  buy = 100,  street = { 180, 300 },   mc = 240 },
    { id = 'coke',   label = 'Coke',   unit = 'bag',  buy = 150,  street = { 260, 420 },   mc = 330 },
    { id = 'pills',  label = 'Pills',  unit = 'bottle', buy = 80, street = { 150, 240 },   mc = 190 }, -- (2026-12-06) painkillers off the books
    { id = 'pistol', label = 'Pistol', unit = 'gun',  buy = 1500, street = { 2400, 3400 }, mc = 2900 },
    { id = 'smg',    label = 'SMG',    unit = 'gun',  buy = 4000, street = { 6000, 8000 }, mc = 7200 },
}
Config.RefuseChance = 0.30          -- a stranger says no
Config.MaxPerSale = 3               -- a stranger buys 1-3 units
Config.ClubDemand = 10              -- a club buys up to this many units of one thing per party
Config.OwnerDiscount = 0.4          -- 40% off when your club holds the compound
-- Guns to carry yourself (no serial, no license needed - and that's illegal)
Config.CarryGuns = {
    { label = 'Pistol (no serial)',    weapon = 'WEAPON_PISTOL',   price = 2000 },
    { label = 'Micro SMG (no serial)', weapon = 'WEAPON_MICROSMG', price = 5500 },
}

-- Taking the compound: kill every defender, then hold the flag.
-- The dominant club keeps 50+ members at the compound. Fights come in waves:
-- at most maxAlive of them are on their feet at once, the rest come running.
Config.Takeover = { holdSeconds = 30, timeLimit = 1800, cooldownSec = 600, alliesPerClub = 3, maxAlive = 14, maxFriends = 10 }
Config.IdleMembers = 20             -- members you see hanging around the compound

-- Holding it: the clubs that aren't your allies gang up and raid you.
Config.Raids = {
    everyGameHours = { 36, 60 },  -- between raids (a game day = 48 real minutes)
    warnGameHours = 3,            -- heads-up before they ride
    baseRaiders = 6, raidersPerClub = 6, enemyBonus = 6, maxRaiders = 45,
}
-- Your members at the compound once you hold it (the old crew scatters).
Config.Guards = { start = 20, need = 50, max = 70, hire = 1000 }
Config.DailyCut = 1500              -- dirty money the compound earns you each game day

-- Alliances: get to know a club (go to their parties, do business), then ask
-- their leader at a party.
-- Standing fades if you stop showing up: -decay a game day after a day with
-- no parties or business with them. An ally below 'keep' drops the alliance.
Config.Alliance = { need = 30, keep = 20, decay = 2, partyGain = 5, dealGain = 3 }

-- Getting into a club: nobody is guaranteed. After each party you attend, the
-- club you've done the most with may decide to invite you (random, weighted by
-- standing). Picky clubs need more.
Config.Join = {
    minStanding = { default = 15, iron_saints = 30, coyote_kings = 35 },
    base = 0.06, perPoint = 0.012, max = 0.5,
    declinePenalty = 5,
    grimStanding = 25, grimChance = 0.25, grimRank = 2, -- the dominant club: officers of another club only
}

-- The city's clubs as a whole (saved): members, and where they stand with the dominant club.
Config.World = {
    startMembers = { 26, 46 }, growth = { 0, 1 }, maxMembers = 80,   -- respectable citizens don't join; most recruits come out of Bolingbroke
    homeMembers = 60, homeMin = 50, homeRecover = 3,        -- the dominant club keeps 50+ at the compound
    sitDownAt = 50, sitDownChance = 0.35, sitDownEveryDays = 4,
    outcomes = { patch = 0.30, ally = 0.35, enemy = 0.35 }, -- a sit-down: patch over (join), alliance, or enemies
    attackChance = 0.30, attackLoss = { 3, 8 },             -- the dominant club hits its enemies
    allyDrift = 0.08,                                       -- clubs that stop riding together drift apart
}

-- What the compound has on the shelf. Product comes from a cartel in another
-- city and has to be picked up (gmc_supply). While an NPC club runs the
-- compound, shipments just show up - or don't (shortages happen).
Config.StartStock = { weed = 150, meth = 90, coke = 60, pistol = 10, smg = 5 }
Config.MaxStock = { weed = 400, meth = 250, coke = 200, pistol = 30, smg = 15 }
Config.NpcShipment = { chance = 0.7, weed = { 40, 120 }, meth = { 20, 70 }, coke = { 15, 50 }, pistol = { 2, 8 }, smg = { 1, 4 } }
