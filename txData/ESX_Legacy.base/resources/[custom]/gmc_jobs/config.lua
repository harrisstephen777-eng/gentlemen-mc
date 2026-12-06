Config = {}

-- Job Center: at City Hall (Rockford Hills). Talk to the clerk to take a shift.
Config.Center = {
    label = 'Job Center',
    model = `a_f_y_business_01`,
    scenario = 'WORLD_HUMAN_CLIPBOARD',
    coords = vector4(-540.5, -209.5, 37.65, 210.0),
}

Config.ActionKey = 51 -- E on keyboard, A on controller

-- Store counters (from ox_inventory shops) used as delivery stops.
Config.CityStores = {
    vector3(25.7, -1347.3, 29.49), vector3(373.55, 325.56, 103.56),
    vector3(1135.81, -982.28, 46.42), vector3(-1222.92, -906.98, 12.33),
    vector3(-1487.55, -379.11, 40.16), vector3(-1393.41, -606.62, 30.32),
    vector3(-2968.24, 390.91, 15.04), vector3(-3038.71, 585.9, 7.9),
}
Config.CountryStores = {
    vector3(1961.48, 3739.96, 32.34), vector3(547.79, 2671.79, 42.15),
    vector3(2679.25, 3280.12, 55.24), vector3(1728.66, 6414.16, 35.03),
    vector3(1697.99, 4924.4, 42.06), vector3(2557.94, 382.05, 108.62),
    vector3(1166.02, 2708.93, 38.16), vector3(1392.56, 3604.68, 34.98),
}

Config.Jobs = {
    {
        id = 'delivery', label = 'Delivery Driver', icon = 'box',
        description = 'Drop packages at 5 corner stores around the city. $150 a stop.',
        type = 'stores', stores = 'city', stops = 5, vehicle = `speedo`, pay = 150,
        onFoot = true, actionText = 'Deliver the package', actionMs = 4000,
    },
    {
        id = 'trucking', label = 'Trucker', icon = 'truck',
        description = 'Long haul: restock 3 stores out in the county. $450 a stop.',
        type = 'stores', stores = 'country', stops = 3, vehicle = `mule`, pay = 450,
        onFoot = false, arriveRadius = 40.0,
    },
    {
        id = 'garbage', label = 'Garbage Collector', icon = 'trash',
        description = 'Work a garbage route: 6 pickups. $110 a pickup.',
        type = 'route', stops = 6, vehicle = `trash`, pay = 110,
        minDist = 250.0, maxDist = 700.0, actionText = 'Load the trash bags', actionMs = 5000,
    },
    {
        id = 'tow', label = 'Tow Truck Driver', icon = 'truck-pickup',
        description = 'Hook broken-down cars and haul them to the impound lot. $400 a tow.',
        type = 'tow', vehicle = `towtruck`, pay = 400,
        minDist = 500.0, maxDist = 1400.0,
        impound = vector3(401.9, -1647.4, 29.2), dropRadius = 25.0,
    },
    {
        id = 'mechanic', label = 'Roadside Mechanic', icon = 'wrench',
        description = 'Fix stranded drivers\' cars on the side of the road. $300 a fix.',
        type = 'repair', vehicle = `utillitruck3`, pay = 300,
        minDist = 400.0, maxDist = 1300.0, actionMs = 12000,
    },
    {
        -- PARAMEDIC (2026-12-05): answer calls, everybody goes to the hospital - alive ones on the clock.
        id = 'paramedic', label = 'Paramedic', icon = 'truck-medical',
        description = 'Answer 911 calls in the ambulance and get everybody to the hospital. Get them there before they die: $450. Bring in a body: $150.',
        type = 'ems', vehicle = `ambulance`, pay = 450, deadPay = 150,
        minDist = 350.0, maxDist = 1200.0, checkMs = 6000, loadMs = 5000,
    },
    {
        id = 'taxi', label = 'Taxi Driver', icon = 'taxi',
        description = "Pick up people who call a cab and drive them where they're going. $40 + $35 a km, plus tips for a smooth ride.",
        type = 'taxi', vehicle = `taxi`, base = 40, perKm = 35, maxFare = 400,
        minDist = 250.0, maxDist = 900.0, tripMin = 600.0, tripMax = 2200.0,
    },
    {
        id = 'bus', label = 'Bus Driver', icon = 'bus',
        description = 'Drive a city bus route: 8 stops. Pull up, open the doors, let people on and off. $90 a stop.',
        type = 'bus', vehicle = `bus`, pay = 90, stops = 8, minDist = 250.0, maxDist = 550.0,
    },
    {
        id = 'doctor', label = 'Doctor', icon = 'user-doctor',
        description = "Work the ER at any hospital. Patients come to you: figure out what's wrong and treat it. $250 a patient done right.",
        type = 'doctor', pay = 250, wrongPay = 40, workRadius = 45.0, checkMs = 5000, treatMs = 7000,
    },
    {
        id = 'police', label = 'Police Officer', icon = 'shield-halved',
        description = "Patrol in a cruiser and answer calls: stops, fights, robberies. Cuff and book suspects. Cops don't wear patches - you can't be in a club or gang.",
        type = 'police', vehicle = `police`, arrestPay = 450, stopPay = 120, killedPay = 100,
        minDist = 300.0, maxDist = 1100.0,
        -- booking: the measured front gate of Bolingbroke (same spot gmc_law releases people)
        booking = { label = 'Bolingbroke Penitentiary (booking)', at = vector3(1846.0, 2585.8, 45.67) },
        bookRadius = 25.0,
    },
    {
        id = 'mechshop', label = 'Mechanic Shop', icon = 'wrench',
        description = "Open your own shop wherever you park. Customers drive in with problems: figure out what's wrong and fix it. $300 a job done right.",
        type = 'mechshop', pay = 300, wrongPay = 60, workMs = 10000,
    },
    {
        id = 'news', label = 'News Reporter', icon = 'camera',
        description = 'Weazel News sends you to the story: get 3 photos from different angles and interview a witness. $70 a photo, $150 for the interview.',
        type = 'news', vehicle = `rumpo`, photoPay = 70, interviewPay = 150, minDist = 400.0, maxDist = 1400.0,
    },
    {
        id = 'armored', label = 'Armored Truck Guard', icon = 'vault',
        description = 'Collect the cash bags from 4 stores and bring them to the cash office at City Hall. A pistol is on loan. Watch for robbers. $200 a bag, $450 when it is all delivered.',
        type = 'armored', stores = 'city', stops = 4, vehicle = `stockade`, pay = 200, deliverPay = 450,
        onFoot = true, ambush = 0.2,
    },
    {
        id = 'lumber', label = 'Lumberjack', icon = 'tree',
        description = 'Head up to the forest by Paleto and fell the marked trees. A hatchet is on loan. $80 a tree.',
        type = 'lumber', vehicle = `bison`, pay = 80, perSite = 5, workGap = 6,
    },
    {
        id = 'mine', label = 'Miner', icon = 'gem',
        description = 'Break rock at the Davis Quartz quarry with a jackhammer. $75 a rock, and sometimes there is gold in it.',
        type = 'mine', vehicle = `bison`, pay = 75, goldChance = 0.12, goldPay = 250, perSite = 6, workGap = 6,
    },
    {
        id = 'farm', label = 'Farmer', icon = 'tractor',
        description = 'Work the fields out in Grapeseed: drive the tractor over every marker in the field. $50 a marker.',
        type = 'farm', tractor = `tractor2`, pay = 50, perSite = 8, workGap = 3,
    },
    {
        id = 'hunt', label = 'Hunter', icon = 'crosshairs',
        description = 'Hunt deer, boar and coyote in the wilderness and skin what you take. A rifle is on loan. $90 to $220 an animal.',
        type = 'hunt', vehicle = `sandking`, perSite = 3, workGap = 5,
        animals = { deer = 220, boar = 160, coyote = 90 },
    },
    {
        id = 'pilot', label = 'Helicopter Pilot', icon = 'helicopter',
        description = 'Fly sightseeing tours out of LSIA: 5 checkpoints over the city, then land back at the airport. $180 a checkpoint, $300 for a clean landing.',
        type = 'pilot', pay = 180, landPay = 300, perSite = 5, workGap = 4,
    },
    {
        id = 'fishing', label = 'Fisherman', icon = 'fish',
        description = 'Fish off the end of Del Perro Pier and sell your catch there. $45 a fish.',
        type = 'fishing', spot = vector3(-1850.0, -1250.0, 8.6), radius = 35.0,
        pricePerFish = 45, castMin = 8000, castMax = 15000, catchChance = 75,
    },
}

-- Where the ambulance takes people. Hospitals: the measured hospital doors (same as gmc_law).
Config.Hospitals = {
    { label = 'Pillbox Hill Medical', at = vector3(298.6, -584.5, 43.26) },
    { label = 'Sandy Shores Medical', at = vector3(1839.6, 3672.9, 34.3) },
    { label = 'Paleto Bay Medical',   at = vector3(-247.8, 6331.5, 32.4) },
}
Config.DropRadius = 20.0

-- City ambulances: bodies left lying near you get picked up.
Config.EmsRideSeconds = 75 -- (2026-12-06) longest ambulance ride to the hospital before it cuts to the bed (A skips)

Config.CityEMS = {
    waitSeconds = 45,      -- how long a body lies there first (time to go through their pockets)
    searchRadius = 140.0,  -- bodies this close to you
    spawnMin = 160.0, spawnMax = 320.0,
    giveUpSeconds = 180,
}

-- Where the country jobs look for work. Boxes were measured in game on 2026-12-05 by
-- sampling GetNameOfZone over the whole map on a 400 m grid; every spot picked inside
-- one is checked again in game (the zone has to match) before it's used.
Config.WorkAreas = {
    lumber = { zones = { PALFOR = true, CMSW = true },
               boxes = { { -1000, -200, 5400, 6200 }, { -1800, -200, 4600, 5400 } } },
    mine   = { zones = { ZQ_UAR = true },
               boxes = { { 2550, 3050, 2550, 3050 } } },
    farm   = { zones = { GRAPES = true },
               boxes = { { 1800, 2600, 4600, 5400 } } },
    hunt   = { zones = { CMSW = true, PALFOR = true, MTGORDO = true, TONGVAH = true },
               boxes = { { -1800, -200, 4600, 6200 }, { 2000, 3400, 5000, 6600 }, { -2900, -1500, 1500, 2100 } } },
    pilot  = { zones = { AIRP = true },
               boxes = { { -1800, -600, -3400, -1800 } } },
}
