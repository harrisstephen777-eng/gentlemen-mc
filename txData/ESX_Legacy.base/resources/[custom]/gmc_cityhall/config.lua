Config = {}

-- City Hall, Rockford Hills. The clerk stands outside the front doors.
Config.CityHall = {
    label = 'City Hall',
    clerk = vector4(-543.0, -206.4, 38.2, 225.0), -- just outside the main doors (checked in game)
    model = `a_f_y_business_02`,
    hours = { 6, 20 },                             -- open 06:00 - 20:00 game time
    blip = { sprite = 419, colour = 0 },
}

-- Licenses (user_licenses types; Ammu-Nation's pistol needs 'weapon')
Config.DriverLicense = { price = 350, types = { 'drive', 'drive_bike' } } -- one card: car + motorcycle
Config.GunLicense = { price = 2000, type = 'weapon' }                      -- needs a driver's license (ID) and a clean record right now

-- The written test for a driver's license: 3 questions, need 2 right.
Config.DriverTest = {
    { q = 'A cop turns on the lights behind you. What do you do?',
      a = { 'Pull over and stop', 'Speed up', 'Wave and keep going' }, right = 1 },
    { q = 'How long do you have to register a vehicle you just bought?',
      a = { 'A week', '24 hours', 'Whenever' }, right = 2 },
    { q = 'A red light means...',
      a = { 'Go faster', 'Stop', 'Honk' }, right = 2 },
}

-- Registration: every vehicle bought gets a temporary tag. Register it here
-- within 24 game hours (one game day = 48 real minutes).
Config.Registration = {
    fee = 150,
    hours = 24,
}

-- Police pull-overs
Config.PullOver = {
    checkEvery = 45,          -- seconds between rolls while you're driving
    overdueChance = 0.35,     -- expired temporary tag
    noLicenseChance = 0.10,   -- no driver's license (any vehicle you drive)
    stopWithin = 60,          -- seconds to pull over before it turns into a chase
    ticket = 250,             -- driving without a license
    car = `police`, officer = `s_m_y_cop_01`,
}
