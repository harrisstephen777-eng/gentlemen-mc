Config = {}

-- Where you found your club: the Patch Maker (leather & patch shop, Vinewood). Open shop hours only.
Config.PatchMaker = {
    model = `u_m_y_tattoo_01`, scenario = 'WORLD_HUMAN_SMOKING',
    -- what he does between customers (switches every 20-30 seconds)
    idle = { 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_CLIPBOARD', 'WORLD_HUMAN_STAND_MOBILE', 'WORLD_HUMAN_AA_COFFEE' },
    coords = vector4(322.1, 180.5, 103.6, 160.0),
}
-- Foot traffic at the shop (only while it's open and you're around).
-- Everyone walks in from down the street (out of your sight) and walks off
-- again when they're done - nobody pops in or out.
Config.Customers = {
    max = 4,                 -- customers inside at once
    checkEvery = 15,         -- seconds between "does someone come in?" rolls
    chance = 0.6,            -- odds someone heads for the shop on each roll
    friendChance = 0.3,      -- odds they bring a friend
    passersby = 4,           -- people just walking past outside
    door = vector3(320.6, 175.6, 103.6),                 -- they walk in/out here
    chair = vector4(323.4, 179.3, 103.6, 70.0),          -- where the one getting inked stands
    artist = vector4(322.3, 180.2, 103.6, 250.0),        -- where the Patch Maker works on them
    browse = { vector3(320.8, 181.8, 103.6), vector3(321.2, 179.0, 103.6), vector3(323.8, 181.6, 103.6), vector3(321.6, 177.4, 103.6) },
    tattooSeconds = { 40, 70 },
    models = {
        `a_m_y_hipster_01`, `a_m_y_hipster_02`, `a_f_y_hipster_02`, `a_f_y_hipster_04`, `a_m_y_beach_01`, `a_f_y_tourist_01`,
        `a_m_m_salton_02`, `a_m_y_stwhi_01`, `a_f_y_genhot_01`, `a_m_y_vinewood_01`, `a_f_y_vinewood_02`, `a_m_y_skater_01`,
        `a_m_m_tattoo_01`, `a_m_y_methhead_01`, `a_f_y_scdressy_01`, `a_m_y_genstreet_01`,
    },
    walkMale = { 'move_m@casual@a', 'move_m@casual@d', 'move_m@hipster@a', 'move_m@confident', 'move_m@hurry@a' },
    walkFemale = { 'move_f@generic', 'move_f@sexy@a', 'move_f@heels@c', 'move_f@arrogant@a' },
}
Config.ShopHours = { 6, 20 }
Config.FoundingCost = 5000          -- bank: patches, colors, paperwork
Config.MaxMembers = 60 -- 50+ members gets you a sit-down with the dominant club

-- Center patches you can pick when you start your own club (original designs)
Config.Patches = {
    'Winged Skull', 'Grim Reaper', 'Eagle', 'Wolf Head', 'Ace of Spades', 'Rattlesnake',
    'Flaming Wheel', 'Crow', 'Lion', 'Bulldog', 'Piston & Wrenches', 'Iron Horse',
}

-- The biker vest (cut) is a torso piece (component 11). Drawable numbers differ
-- by game build, so the Patch Maker lets you flip through them and pick the one
-- that looks like a vest, starting here. Change 'start' once you know a good one.
Config.Vest = {
    component = 11,
    start = { [0] = 160, [1] = 161 }, -- [0] male, [1] female (male 160 = open black vest, checked in game)
    -- under the vest: a plain T-shirt (undershirt slot, component 8) and bare arms
    -- (component 3). The fitting starts here; X cycles the color.
    shirt = { [0] = 0, [1] = 0 },
    shirtTex = { [0] = 2, [1] = 0 },  -- male: undershirt 0 color 2 = black crew-neck T-shirt
    arms = { [0] = 15, [1] = 0 },     -- male 15 = full bare arms incl. shoulders (checked in game)
}
-- What every prospect walks out of the Patch Maker's shop wearing (checked in
-- game): open black vest, black crew-neck T-shirt, bare arms, nothing at the neck.
-- [0] = male character. Female characters don't have a checked outfit yet: they
-- get the fitting instead.
Config.StarterOutfit = {
    [0] = { torso_1 = 160, torso_2 = 0, tshirt_1 = 0, tshirt_2 = 2, arms = 15, arms_2 = 0, chain_1 = 0, chain_2 = 0 },
}

-- Clothing stores: once you have your blank vest, buy a different blank one.
-- Same black T-shirt and arms underneath; X picks the color.
Config.VestShop = {
    price = 250,
    radius = 2.0,
    stores = {
        vector3(72.3, -1399.1, 29.4),   vector3(-703.8, -152.3, 37.4),  vector3(-167.9, -299.0, 39.7),
        vector3(428.7, -800.1, 29.5),   vector3(-829.4, -1073.7, 11.3), vector3(-1447.8, -242.5, 49.8),
        vector3(11.6, 6514.2, 31.9),    vector3(123.6, -219.4, 54.6),   vector3(1696.3, 4829.3, 42.1),
        vector3(618.1, 2759.6, 42.1),   vector3(1190.6, 2713.4, 38.2),  vector3(-1193.4, -772.3, 17.3),
        vector3(-3172.5, 1048.1, 20.9), vector3(-1108.4, 2708.9, 19.1),
    },
    vests = {
        [0] = {
            { label = 'Open leather vest', torso = 160 },
            { label = 'Zip-up vest', torso = 180 },
            { label = 'Closed vest', torso = 158 },
            { label = 'Square-neck vest', torso = 159 },
            { label = 'Sleeveless work shirt', torso = 157 },
            { label = 'Navy vest', torso = 177 },
        },
    },
}

Config.MaxRiders = 3                -- members riding with you at once (keep low on a weak PC)

Config.Colors = {
    { label = 'Black',  bike = 0,   blip = 40 },
    { label = 'Red',    bike = 27,  blip = 1 },
    { label = 'White',  bike = 111, blip = 0 },
    { label = 'Orange', bike = 38,  blip = 17 },
    { label = 'Blue',   bike = 64,  blip = 3 },
    { label = 'Green',  bike = 53,  blip = 2 },
    { label = 'Purple', bike = 145, blip = 27 },
    { label = 'Yellow', bike = 88,  blip = 5 },
}

-- NPC member ranks (you are always the President)
Config.Ranks = { [0] = 'Prospect', [1] = 'Patched Member', [2] = 'Road Captain', [3] = 'Sergeant at Arms', [4] = 'Vice President' }

-- Recruiting
-- Most people in the city want to stay respectable citizens: strangers rarely say yes.
-- People walking out of Bolingbroke are a different story (gmc_gangs, every morning at 9).
Config.RecruitBaseChance = 6       -- % when you ask a stranger
Config.RecruitPerMember = 0.2      -- +% per member you already have (a bigger club is more attractive)
Config.RecruitMaxChance = 15
-- somebody who already rides (on a bike when you ask) is far more likely to say yes (2026-12-05)
Config.RecruitRiderChance = 30
Config.RecruitRiderMax = 55
Config.ExconChance = 70           -- % for someone who just got out of Bolingbroke
Config.RecruitCooldownSec = 15     -- between asks
Config.ApproachEveryMin = 6        -- real minutes between strangers walking up to ask to join (at most)
Config.ApproachChance = 8          -- % chance each time that check comes up

Config.RiderBikes = { `daemon`, `hexer`, `zombiea`, `bagger`, `wolfsbane` }

Config.Nicknames = {
    'Tank', 'Smokey', 'Rooster', 'Gravel', 'Ghost', 'Wrench', 'Preacher', 'Bones', 'Doc', 'Diesel',
    'Moose', 'Sparky', 'Hollywood', 'Cuz', 'Tiny', 'Shadow', 'Buck', 'Hammer', 'Rebel', 'Spider',
    'Chief', 'Kickstand', 'Mudflap', 'Torch', 'Bear', 'Lucky', 'Patch', 'Stitch', 'Dutch', 'Grizz',
    'Sully', 'Pistol', 'Crow', 'Badger', 'Cowboy', 'Hoss', 'Jinx', 'Rusty', 'Slim', 'Wheels',
}
