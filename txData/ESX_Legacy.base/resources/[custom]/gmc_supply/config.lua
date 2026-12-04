Config = {}
Config.ActionKey = 51 -- E / D-pad Right

-- Where the product comes from: a cartel in another city (original to this server).
Config.Cartel = {
    name = 'the Ochoa cartel', city = 'Puerto Azul',
    costFactor = 0.35,         -- the dominant club pays this much of the compound price
    waitGameHours = { 1, 3 },  -- after ordering, the drop is ready in this many game hours (2 real s = 1 game min)
    sizes = { 10, 25, 50 },
    memberCut = 0.12,          -- a member who runs it for the club gets this share of the value (dirty money)
    memberRep = 15,
    ambushChance = 0.30,       -- another crew heard about the drop
    containerAlarm = 0.35,     -- port security notices the cut lock: 2 stars
    pickupWithin = 60,         -- game minutes after it's ready before the cartel gives up (x game hours)
}
Config.PickupWindowHours = 8

Config.Methods = {
    dock = {
        label = 'Boat drop at the docks',
        text = 'A cartel boat ties up at the docks for a few minutes. Meet the crew, take the crates, and get back to the compound.',
        spots = { vector4(1182.0, -2990.0, 5.9, 90.0), vector4(588.0, -3170.0, 6.1, 0.0), vector4(-1610.0, -1145.0, 2.1, 140.0) },
    },
    plane = {
        label = 'Air drop',
        text = 'A plane comes in low and kicks the crate out over open country. Follow the red smoke.',
        spots = { vector3(1720.0, 3285.0, 41.1), vector3(2133.0, 4782.0, 40.9), vector3(2370.0, 3130.0, 48.0), vector3(-1150.0, 2700.0, 18.0) },
    },
    water = {
        label = 'Water drop',
        text = 'The crate is floating off the coast on a buoy. You need a boat - there\'s one waiting for you at the shore. Pull up alongside and grab it.',
        -- drop: out at sea (the script finds open water near it). boat: near shore.
        spots = {
            { drop = vector3(-1950.0, -1300.0, 0.0), boat = vector3(-1830.0, -1250.0, 0.0) },
            { drop = vector3(900.0, -3500.0, 0.0),   boat = vector3(900.0, -3330.0, 0.0) },
            { drop = vector3(-2900.0, 200.0, 0.0),   boat = vector3(-2750.0, 150.0, 0.0) },
        },
    },
    container = {
        label = 'Shipping container',
        text = 'The product is hidden in a container at the port. Cut the lock, grab the crates, and get out before security notices.',
        spots = { vector4(1020.0, -3110.0, 5.9, 0.0), vector4(880.0, -2980.0, 5.9, 90.0), vector4(1220.0, -3115.0, 5.9, 0.0) },
    },
}

Config.Props = {
    crate = { `prop_drop_crate_01`, `prop_box_wood05a`, `prop_boxpile_06b` },
    container = { `prop_container_05a`, `prop_container_01a`, `prop_container_03a` },
    boat = `dinghy`, plane = `cuban800`, pilot = `s_m_m_pilot_01`,
    crew = { `g_m_y_mexgoon_01`, `g_m_y_mexgoon_02`, `g_m_m_mexboss_01` },
    rivals = { `g_m_y_lost_01`, `g_m_y_lost_02`, `a_m_m_salton_01`, `a_m_y_methhead_01` },
}
