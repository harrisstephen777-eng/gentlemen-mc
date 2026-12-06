Config = {}

Config.ActionKey = 51 -- E on keyboard, A on controller

-- PUBLIC GARAGES: ride/drive up and press G to park; walk up and press G to take a vehicle out.
Config.Garages = {
    { id = 'legion', label = 'Legion Square Garage', point = vector3(213.8, -808.5, 31.0), spawn = vector4(229.7, -800.1, 30.6, 157.8) },
}

-- Vehicles left out when you log off (or wrecked) end up here.
Config.Impound = {
    label = 'Impound Lot', fee = 150,
    point = vector3(409.6, -1623.2, 29.3),
    spawn = vector4(401.9, -1647.4, 29.2, 323.3),
}

-- Phone "Rides" app: a driver brings a vehicle from your garage to the nearest road.
Config.Delivery = { fee = 200 }

-- Phone "Valet" app (Kickstand Valet): a rider in a valet jacket rides/drives your vehicle to you.
Config.Valet = {
    garageFee = 200,       -- from any garage
    streetFee = 100,       -- from wherever you left it
    minDistance = 40.0,    -- closer than this: "it's right here"
    startMin = 120.0, startMax = 220.0, -- fresh copies start this far away, on a road
    maxRideSec = 150,      -- if the rider isn't there by then, it's dropped on the nearest road
    driverModel = 's_m_y_valet_01',
}

-- HOUSES: walk up to the door. Every house comes with a stash and a garage at the door.
-- All use the same studio-apartment interior (each house is its own private copy).
Config.Houses = {
    -- (2026-12-06) three of these buildings have the real GTA Online high-end apartment
    -- upstairs (bob74_ipl): 'inside' is that apartment (bob74's coordinates; the floor is
    -- checked in game every time you walk in, else you get the studio).
    { id = 'integrity',  label = 'Integrity Way Apartment',    door = vector3(-47.52, -585.86, 37.95),  price = 20000,
      inside = vector3(-35.31277, -580.4199, 88.71221), desc = '4 Integrity Way, Apt 30 - high-end, city view.' },
    { id = 'weazel',     label = 'Weazel Plaza Apartment',     door = vector3(-914.38, -455.19, 39.6),  price = 22000 },
    { id = 'richards',   label = 'Richards Majestic Apartment', door = vector3(-936.36, -378.6, 38.96), price = 24000,
      inside = vector3(-915.811, -379.432, 113.6748), desc = 'Richards Majestic, Apt 2 - high-end.' },
    { id = 'delperro',   label = 'Del Perro Heights Apartment', door = vector3(-1447.06, -537.84, 34.74), price = 28000,
      inside = vector3(-1477.14, -538.7499, 55.5264), desc = 'Del Perro Heights, Apt 7 - high-end, ocean view.' },
}
Config.MaxHouses = 4 -- own as many as are listed, like GTA (user 2026-12-06)
Config.Interior = { enter = vector4(261.46, -998.82, -99.0, 0.0), menuRadius = 3.0 }
Config.Stash = { slots = 40, weight = 150000 }

-- MC CLUBHOUSE: once the club's clubhouse is set (/gmcsetclubhouse), members get a garage there.
Config.ClubhouseGarageMinRank = 0
