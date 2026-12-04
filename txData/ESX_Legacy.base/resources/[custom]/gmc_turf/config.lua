Config = {}
Config.ActionKey = 51 -- E on keyboard, D-pad Right on controller

-- The club that runs the city when the server starts (original to this server).
-- Whoever holds the compound is the dominant club: every drug and every
-- untraceable gun in the city comes through them.
Config.Home = { id = 'grim_wardens', name = 'Grim Wardens MC', leader = 'Big Abe' }

-- The other clubs (same ids as gmc_story). They party at their clubhouse on
-- their night (and every holiday) - that's where you do business with them.
Config.Clubs = {
    { id = 'rust_devils',    name = 'Rust Devils MC',    coords = vector3(722.0, -1072.0, 22.2),  night = 2 },
    { id = 'iron_saints',    name = 'Iron Saints MC',    coords = vector3(127.9, -1298.5, 29.2),  night = 4 },
    { id = 'black_vultures', name = 'Black Vultures MC', coords = vector3(-1200.0, -1570.0, 4.6), night = 5 },
    { id = 'gentlemen',      name = 'Gentlemen MC',      coords = vector3(982.0, -103.5, 74.8),   night = 6 },
    { id = 'coyote_kings',   name = 'Coyote Kings MC',   coords = vector3(-1388.0, -586.0, 30.2), night = 0 },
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
    { id = 'weed',   label = 'Weed',   unit = 'bag',  buy = 40,   street = { 80, 140 },    mc = 110,  undercover = 0.05 },
    { id = 'meth',   label = 'Meth',   unit = 'bag',  buy = 100,  street = { 180, 300 },   mc = 240,  undercover = 0.07 },
    { id = 'coke',   label = 'Coke',   unit = 'bag',  buy = 150,  street = { 260, 420 },   mc = 330,  undercover = 0.08 },
    { id = 'pistol', label = 'Pistol', unit = 'gun',  buy = 1500, street = { 2400, 3400 }, mc = 2900, undercover = 0.15 },
    { id = 'smg',    label = 'SMG',    unit = 'gun',  buy = 4000, street = { 6000, 8000 }, mc = 7200, undercover = 0.18 },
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
Config.Takeover = { defenders = 8, holdSeconds = 30, timeLimit = 720, cooldownSec = 600, alliesPerClub = 2 }

-- Holding it: the clubs that aren't your allies gang up and raid you.
Config.Raids = {
    everyGameHours = { 36, 60 },  -- between raids (a game day = 48 real minutes)
    warnGameHours = 3,            -- heads-up before they ride
    baseRaiders = 2, raidersPerClub = 2, maxRaiders = 12,
}
Config.Guards = { start = 4, max = 10, hire = 2500 }
Config.DailyCut = 1500              -- dirty money the compound earns you each game day

-- Alliances: get to know a club (go to their parties, do business), then ask
-- their leader at a party.
Config.Alliance = { need = 30, startGentlemen = 20, partyGain = 5, dealGain = 3 }
