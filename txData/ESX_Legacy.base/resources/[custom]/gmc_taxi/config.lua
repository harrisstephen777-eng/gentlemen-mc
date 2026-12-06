Config = {}

Config.CarModel = `taxi`
Config.DriverModels = { `a_m_y_stlat_01`, `a_m_m_indian_01`, `a_m_y_business_02` }

-- Fare: base + per kilometer. Cash first, then bank.
Config.BaseFare = 25
Config.PerKm = 30

Config.SpawnMin, Config.SpawnMax = 25.0, 50.0   -- how far away the cab starts (just around the corner)
Config.ArriveTimeoutSec = 12                     -- cab pulls up next to you if it takes longer
Config.Speed = 22.0                              -- m/s (about 50 mph)
Config.DriveStyle = 786603                       -- obeys traffic

-- Fixed stops (clubhouses and the Patch Maker are added automatically)
Config.Places = {
    { label = 'Legion Square', coords = vector3(195.2, -933.8, 30.7) },
    { label = 'Earl\'s Used Bikes', coords = vector3(-46.0, -1690.0, 29.4) },
    { label = 'City Hall / Job Center', coords = vector3(-540.5, -209.5, 37.65) },
    { label = 'Paint & Spray (La Mesa)', coords = vector3(731.8, -1088.8, 22.2) },
    { label = 'Pillbox Hill Medical', coords = vector3(298.6, -584.5, 43.26) },
    { label = 'Bolingbroke Penitentiary (front gate)', coords = vector3(1846.0, 2585.8, 45.67) }, -- gmc_law release spot
}
