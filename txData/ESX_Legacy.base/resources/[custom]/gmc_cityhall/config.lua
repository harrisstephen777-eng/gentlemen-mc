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
-- The gun license is also sold at the Ammu-Nation counter (Adam's Apple Blvd), any hour the store is open.
Config.GunCounter = { coords = vector4(12.42, -1105.82, 29.79, 0.0), label = 'Ammu-Nation' }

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
    randomChance = 0.03,      -- any stop, even when your papers are fine ("routine stop")
    overdueChance = 0.20,     -- expired temporary tag (you're taking the risk riding it)
    noLicenseChance = 0.08,   -- no license for what you're driving
    stopWithin = 60,          -- seconds to pull over before it turns into a chase
    jailSeconds = 1200,       -- per problem found (no license / expired tag): jail + the vehicle is impounded (was 120; 10x)
    fine = 500,               -- per problem, from the bank
    car = `police`, officer = `s_m_y_cop_01`,
}
