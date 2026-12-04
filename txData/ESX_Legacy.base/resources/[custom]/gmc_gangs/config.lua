Config = {}
Config.ActionKey = 51 -- E / D-pad Right

-- The street gangs of South Los Santos (all original to this server). Each
-- holds a neighborhood. They don't cook or smuggle - they buy their drugs and
-- guns from the motorcycle clubs, and who they buy from decides who they ride for.
-- colour = blip colour of the territory.
Config.Gangs = {
    { id = 'crowns',   name = 'Chamberlain Crowns',  hood = 'Chamberlain Hills', center = vector3(-150.0, -1620.0, 33.0), radius = 170.0, colour = 27,
      models = { `g_m_y_ballaeast_01`, `g_m_y_ballaorig_01`, `g_m_y_ballasout_01` }, boss = 'Lil Pharaoh', likes = { 'coke', 'pistol' } },
    { id = 'dukes',    name = 'Davis Dukes',         hood = 'Davis',             center = vector3(60.0, -1900.0, 21.5),   radius = 160.0, colour = 25,
      models = { `g_m_y_famca_01`, `g_m_y_famdnf_01`, `g_m_y_famfor_01` }, boss = 'Big Moe', likes = { 'weed', 'pistol' } },
    { id = 'lobos',    name = 'Rancho Lobos',        hood = 'Rancho',            center = vector3(400.0, -1850.0, 27.5),  radius = 170.0, colour = 5,
      models = { `g_m_y_mexgoon_01`, `g_m_y_mexgoon_02`, `g_m_y_mexgoon_03` }, boss = 'Chuy', likes = { 'meth', 'smg' } },
    { id = 'reapers',  name = 'Cypress Reapers',     hood = 'Cypress Flats',     center = vector3(850.0, -2170.0, 30.0),  radius = 180.0, colour = 1,
      models = { `g_m_y_salvagoon_01`, `g_m_y_salvagoon_02`, `g_m_y_salvagoon_03` }, boss = 'Ghost', likes = { 'meth', 'smg' } },
    { id = 'hermanos', name = 'El Burro Hermanos',   hood = 'El Burro Heights',  center = vector3(1340.0, -1640.0, 52.0), radius = 170.0, colour = 47,
      models = { `g_m_y_azteca_01`, `g_m_m_mexboss_02`, `g_m_y_mexgoon_02` }, boss = 'Tío Rafa', likes = { 'coke', 'weed' } },
}

-- Loyalty between a gang and a club runs -100 .. 100.
Config.Loyalty = {
    ally = 60, enemy = -30,          -- at/above ally they ride with that club; at/below enemy they shoot on sight
    delivered = 8, late = -10,       -- a request you filled / let expire
    killed = -12,                    -- you shot one of theirs
    npcWin = 5, npcFail = -8,        -- how the other clubs' deals go (random)
}

-- Gang orders: they ask a club for product, with a deadline.
Config.Requests = {
    chancePerDay = 0.45,             -- per gang per game day, for your club
    npcChancePerDay = 0.6,           -- per gang per game day, to one of the other clubs
    maxOpen = 3,
    deadlineHours = 24,              -- game hours
    drugQty = { 10, 30 }, gunQty = { 2, 6 },
    premium = 1.10,                  -- they pay club prices plus this
    loyaltyBonus = 0.003,            -- +0.3% per point of loyalty above 0
}

Config.Hangers = 6                   -- gang members hanging around each territory near you
