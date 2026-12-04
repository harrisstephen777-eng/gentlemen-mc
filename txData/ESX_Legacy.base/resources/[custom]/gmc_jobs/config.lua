Config = {}

-- Job Center: at City Hall (Rockford Hills). Talk to the clerk to take a shift.
Config.Center = {
    label = 'Job Center',
    model = `a_f_y_business_01`,
    scenario = 'WORLD_HUMAN_CLIPBOARD',
    coords = vector4(-540.5, -209.5, 37.65, 210.0),
}

Config.ActionKey = 51 -- E on keyboard, D-pad Right on controller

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
        id = 'fishing', label = 'Fisherman', icon = 'fish',
        description = 'Fish off the end of Del Perro Pier and sell your catch there. $45 a fish.',
        type = 'fishing', spot = vector3(-1850.0, -1250.0, 8.6), radius = 35.0,
        pricePerFish = 45, castMin = 8000, castMax = 15000, catchChance = 75,
    },
}
