Config = {}

-- CHOP SHOP (2026-12-06): the docks on Elysian Island (district box measured with gmczones:
-- x -560..680, y -3000..-2140). The yard itself is measured in game the first time you're
-- there (GMC.findLot: an open lot you can drive into, next to a building) and saved.
Config.Zone = { code = 'ELYSIAN', centre = vector3(57.0, -2643.0, 6.0), box = { x1 = -560, x2 = 680, y1 = -3000, y2 = -2140 } }
Config.Radius = 9.0          -- drive into the yard this close to its middle
Config.PerDay = 6            -- cars the crew will take in one game day
Config.Hours = nil           -- open all hours (it's a chop shop)

-- what a stripped car is worth (dirty money), by vehicle class
Config.Value = {
    [0] = 800,   -- compacts
    [1] = 1200,  -- sedans
    [2] = 1600,  -- SUVs
    [3] = 1500,  -- coupes
    [4] = 1700,  -- muscle
    [5] = 3000,  -- sports classics
    [6] = 3500,  -- sports
    [7] = 6000,  -- super
    [8] = 900,   -- motorcycles
    [9] = 1300,  -- off-road
    [10] = 700,  -- industrial
    [11] = 600,  -- utility
    [12] = 900,  -- vans
    [17] = 500,  -- service
    [20] = 1000, -- commercial
}
Config.PapersShare = 0.6     -- papers (a clean plate + registration) cost 60% of what it strips for, min $400
Config.PapersMin = 400
Config.DocsDiscount = 0.75   -- own the document forgery business: 75% off papers
