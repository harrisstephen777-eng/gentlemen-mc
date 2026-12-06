Config = {}

-- CLUBHOUSES & BUSINESSES for sale in the phone's Real Estate app (2026-12-06).
-- Each listing is a district of the city. Its building is NOT hand-placed: the first time
-- anyone is in that district, the game measures a real building wall next to an open lot
-- you can ride into (GMC.findLot, raycasts) and that becomes the front door, saved for good.
-- District boxes and centres were measured in game with gmczones (2026-12-06).
-- The interiors are the GTA Online ones loaded by bob74_ipl; the entry spot inside is
-- checked in game each time (floor raycast + GetInteriorAtCoords) before you're put there.
Config.Places = {
    -- clubhouses: the two biker clubhouse interiors (entry spots checked in game 2026-12-05, same as gmc_story)
    { id = 'ch_murrieta',   kind = 'clubhouse', label = 'Clubhouse - Murrieta Heights', zone = 'MURRI',   centre = vector3(1198.0, -1196.0, 35.0),
      box = { x1 = 900, x2 = 1480, y1 = -1980, y2 = -820 },   interior = 2, price = 65000 },
    { id = 'ch_strawberry', kind = 'clubhouse', label = 'Clubhouse - Strawberry',       zone = 'STRAW',   centre = vector3(44.0, -1328.0, 29.0),
      box = { x1 = -400, x2 = 500, y1 = -1680, y2 = -1160 },  interior = 1, price = 60000 },
    { id = 'ch_mirror',     kind = 'clubhouse', label = 'Clubhouse - Mirror Park',      zone = 'MIRR',    centre = vector3(1094.0, -547.0, 57.0),
      box = { x1 = 500, x2 = 1380, y1 = -820, y2 = -300 },    interior = 1, price = 85000 },
    { id = 'ch_banning',    kind = 'clubhouse', label = 'Clubhouse - Banning',          zone = 'BANNING', centre = vector3(97.0, -2238.0, 6.0),
      box = { x1 = -260, x2 = 500, y1 = -2360, y2 = -2040 },  interior = 2, price = 70000 },
    -- businesses: the biker business interiors (positions from bob74_ipl, checked in game on entry)
    { id = 'biz_weed', kind = 'business', biz = 'weed', label = 'Weed farm - El Burro Heights',      zone = 'EBURO', centre = vector3(1487.0, -1920.0, 70.0),
      box = { x1 = 1060, x2 = 1940, y1 = -2700, y2 = -980 }, price = 45000 },
    { id = 'biz_docs', kind = 'business', biz = 'docs', label = 'Document forgery - La Mesa',        zone = 'LMESA', centre = vector3(768.0, -1201.0, 25.0),
      box = { x1 = 520, x2 = 1100, y1 = -1900, y2 = -520 },  price = 55000 },
    { id = 'biz_cash', kind = 'business', biz = 'cash', label = 'Counterfeit cash - Textile City',   zone = 'TEXTI', centre = vector3(400.0, -720.0, 29.0),
      box = { x1 = 300, x2 = 500, y1 = -860, y2 = -580 },    price = 80000 },
    { id = 'biz_meth', kind = 'business', biz = 'meth', label = 'Meth lab - Cypress Flats',          zone = 'CYPRE', centre = vector3(784.0, -2252.0, 29.0),
      box = { x1 = 520, x2 = 1040, y1 = -2700, y2 = -1720 }, price = 95000 },
    { id = 'biz_coke', kind = 'business', biz = 'coke', label = 'Cocaine lockup - Elysian Island',   zone = 'ELYSIAN', centre = vector3(57.0, -2643.0, 6.0),
      box = { x1 = -560, x2 = 680, y1 = -3000, y2 = -2140 }, price = 120000 },
    -- more bob74 interiors put to use (2026-12-06, user: "use everything bob74 has to offer")
    { id = 'biz_club', kind = 'business', biz = 'club', label = 'Nightclub - East Vinewood',        zone = 'EAST_V', centre = vector3(924.0, -236.0, 69.0),
      box = { x1 = 600, x2 = 1380, y1 = -500, y2 = -40 },    price = 150000 },
    { id = 'biz_guns', kind = 'business', biz = 'guns', label = 'Gun bunker - El Burro Heights',    zone = 'EBURO', centre = vector3(1487.0, -1920.0, 70.0),
      box = { x1 = 1060, x2 = 1940, y1 = -2700, y2 = -980 }, price = 140000 },
    { id = 'biz_cars', kind = 'business', biz = 'cars', label = 'Vehicle warehouse - Banning',      zone = 'BANNING', centre = vector3(97.0, -2238.0, 6.0),
      box = { x1 = -260, x2 = 500, y1 = -2360, y2 = -2040 }, price = 110000 },
}

Config.Clubhouse = {
    [1] = vector4(1120.96, -3152.57, -37.06, 90.0),
    [2] = vector4(998.48, -3164.71, -38.90, 270.0),
}

-- what each business makes per game day (collect it inside; up to 5 days piles up)
Config.Biz = {
    weed = { inside = vector3(1051.49, -3196.54, -39.15), product = 'weed', perDay = 8,  label = 'Weed',             blip = 496 },
    meth = { inside = vector3(1009.5, -3196.6, -38.99),   product = 'meth', perDay = 5,  label = 'Meth',             blip = 499 },
    coke = { inside = vector3(1093.6, -3196.6, -39.0),    product = 'coke', perDay = 4,  label = 'Coke',             blip = 497 },
    cash = { inside = vector3(1121.9, -3195.34, -40.4),   money = 1500,                  label = 'Counterfeit cash', blip = 500 },
    docs = { inside = vector3(1165.0, -3196.6, -39.01),   money = 600, papers = true,    label = 'Forged papers',    blip = 498 },
    club = { inside = vector3(-1604.664, -3012.583, -78.0),  money = 2500,              label = 'Nightclub takings', blip = 614 }, -- After Hours
    guns = { inside = vector3(892.6384, -3245.8664, -98.2645), product = 'pistol', perDay = 2, label = 'Pistols', blip = 557 }, -- Gunrunning bunker
    cars = { inside = vector3(994.5925, -3002.594, -39.64699), money = 1800,           label = 'Export money',      blip = 524 }, -- Import/Export
}
Config.MaxDays = 5

-- never put a new door near these (measured club doors, gang spots, the shelter/camp)
Config.Avoid = {
    vector3(939.6, -1458.0, 30.45), vector3(273.3, -1825.2, 25.9), vector3(982.0, -103.5, 74.8), vector3(-1478.3, -950.4, 9.3),
    vector3(-455.0, -1705.0, 18.8), vector3(-150.0, -1620.0, 33.0), vector3(400.0, -1850.0, 27.5), vector3(850.0, -2170.0, 30.0),
    vector3(1340.0, -1640.0, 52.0), vector3(731.8, -1088.8, 22.2),
}

Config.Stash = { slots = 60, weight = 300000 }
Config.BucketBase = 8100

-- ===========================================================================
-- EVERYTHING ELSE bob74 LOADS (2026-12-06, user: "connect everything that's still not
-- connected"). Every 'inside' below is bob74_ipl's own coordinate for that interior
-- (checked in game with gmcint: the interior is really there), and the floor is found
-- by raycast each time you walk in. Doors:
--   fixedDoor = a door already measured in game (gmc_property's apartment doors)
--   building  = the interior sits inside a real building (a tower, a house): its street
--               door is measured in game (GMC.findBuildingDoor) when you first get close;
--               listings in the same building share it
--   area      = an underground interior: a building near that spot gets the door (GMC.findLot)
--   zone/box  = a district, like the listings above
-- kind: 'home' (stash, sleep, garage at the door), 'business' (makes money/product every
-- game day), 'venue' (open to everybody, nothing to buy).
-- ===========================================================================
local function add(p) Config.Places[#Config.Places + 1] = p end
local INTEGRITY, DELPERRO = vector4(-47.52, -585.86, 37.95, 0.0), vector4(-1447.06, -537.84, 34.74, 0.0) -- gmc_property doors (measured)

-- HOMES -------------------------------------------------------------------------
add({ id = 'h_integrity28', kind = 'home', label = 'Integrity Way, Apt 28', price = 70000, inside = vector3(-18.07856, -583.6725, 79.46569), fixedDoor = INTEGRITY })
add({ id = 'h_delperro4', kind = 'home', label = 'Del Perro Heights, Apt 4', price = 85000, inside = vector3(-1468.14, -541.815, 73.4442), fixedDoor = DELPERRO })
add({ id = 'h_tinsel42', kind = 'home', label = 'Tinsel Towers, Apt 42', price = 95000, inside = vector3(-614.86, 40.6783, 97.60007), building = 'tinsel', anchor = vector3(-614.86, 40.6783, 97.60007) })
local ECLIPSE = vector3(-773.407, 341.766, 211.397)
add({ id = 'h_eclipse3', kind = 'home', label = 'Eclipse Towers, Apt 3', price = 120000, inside = ECLIPSE, building = 'eclipse', anchor = ECLIPSE })
add({ id = 'h_eclipse_ph1', kind = 'home', label = 'Eclipse Towers, Penthouse Suite 1', price = 250000, inside = vector3(-787.7805, 334.9232, 215.8384), building = 'eclipse', anchor = ECLIPSE })
add({ id = 'h_eclipse_ph2', kind = 'home', label = 'Eclipse Towers, Penthouse Suite 2', price = 240000, inside = vector3(-773.2258, 322.8252, 194.8862), building = 'eclipse', anchor = ECLIPSE })
add({ id = 'h_eclipse_ph3', kind = 'home', label = 'Eclipse Towers, Penthouse Suite 3', price = 230000, inside = vector3(-787.7805, 334.9232, 186.1134), building = 'eclipse', anchor = ECLIPSE })
for _, h in ipairs({
    { 'h_wildoats', '3655 Wild Oats Drive', 180000, vector3(-169.286, 486.4938, 137.4436) },
    { 'h_conker2044', '2044 North Conker Avenue', 200000, vector3(340.9412, 437.1798, 149.3925) },
    { 'h_conker2045', '2045 North Conker Avenue', 200000, vector3(373.023, 416.105, 145.7006) },
    { 'h_hillcrest2862', '2862 Hillcrest Avenue', 220000, vector3(-676.127, 588.612, 145.1698) },
    { 'h_hillcrest2868', '2868 Hillcrest Avenue', 220000, vector3(-763.107, 615.906, 144.1401) },
    { 'h_hillcrest2874', '2874 Hillcrest Avenue', 240000, vector3(-857.798, 682.563, 152.6529) },
    { 'h_whispymound', '2677 Whispymound Drive', 260000, vector3(120.5, 549.952, 184.097) },
    { 'h_madwayne', '2133 Mad Wayne Thunder Drive', 210000, vector3(-1288.0, 440.748, 97.69459) },
}) do
    add({ id = h[1], kind = 'home', label = h[2], price = h[3], inside = h[4], building = h[1], anchor = h[4] })
end
add({ id = 'h_mid', kind = 'home', label = 'Apartment - Mission Row', price = 40000, inside = vector3(347.2686, -999.2955, -99.19622), area = vector3(347.27, -999.3, 29.0) })
add({ id = 'h_kosatka', kind = 'home', label = 'Kosatka submarine (docked, Elysian Island)', price = 350000, inside = vector3(1560.0, 400.0, -50.0),
      zone = 'ELYSIAN', centre = vector3(57.0, -2643.0, 6.0), box = { x1 = -560, x2 = 680, y1 = -3000, y2 = -2140 } })
local CASINO = vector3(976.636, 70.295, 115.164) -- the penthouse, up in the casino hotel tower
add({ id = 'h_casino_ph', kind = 'home', label = 'Diamond Casino Penthouse', price = 400000, inside = CASINO, building = 'casino', anchor = CASINO })

-- BUSINESSES --------------------------------------------------------------------
for _, o in ipairs({
    { 'biz_office1', 'CEO office - Arcadius Business Centre', vector3(-141.1987, -620.913, 168.8205), 'arcadius' },
    { 'biz_office2', 'CEO office - Maze Bank Tower', vector3(-75.8466, -826.9893, 243.3859), 'mazebank' },
    { 'biz_office3', 'CEO office - Lombank West', vector3(-1579.756, -565.0661, 108.523), 'lombank' },
    { 'biz_office4', 'CEO office - Maze Bank West', vector3(-1392.667, -480.4736, 72.04217), 'mazewest' },
}) do
    add({ id = o[1], kind = 'business', biz = 'office', label = o[2], price = 200000, inside = o[3], building = o[4], anchor = o[3] })
end
local AGENCY_GARAGE = { label = 'The agency garage', inside = vector3(-1071.4387, -77.033875, -93.525505) }
for _, o in ipairs({
    { 'biz_agency1', 'Agency - Rockford Hills', vector3(-1021.86084, -427.74564, 68.95764) },
    { 'biz_agency2', 'Agency - Vinewood', vector3(383.4156, -59.878227, 108.4595) },
    { 'biz_agency3', 'Agency - Little Seoul', vector3(-1004.23035, -761.2084, 66.99069) },
    { 'biz_agency4', 'Agency - Pillbox Hill', vector3(-587.87213, -716.84937, 118.10156) },
}) do
    add({ id = o[1], kind = 'business', biz = 'agency', label = o[2], price = 180000, inside = o[3], building = o[1], anchor = o[3], rooms = { AGENCY_GARAGE } })
end
local function under(id, biz, label, price, inside, rooms)
    add({ id = id, kind = 'business', biz = biz, label = label, price = price, inside = inside, area = vector3(inside.x, inside.y, 0.0), rooms = rooms })
end
under('biz_hangar',    'hangar',    'Hangar - LSIA',                     160000, vector3(-1267.0, -3013.135, -49.5))
under('biz_facility',  'facility',  'Doomsday facility - Grapeseed hills', 250000, vector3(372.115, 4827.504, -58.47))
under('biz_autoshop',  'autoshop',  'Auto shop - Rockford Hills',        120000, vector3(-1350.0, 160.0, -100.0))
under('biz_meth2',     'meth2',     'Meth lab - East Vinewood',          100000, vector3(981.9999, -143.0, -50.0))
under('biz_cargo',     'cargo',     'Special cargo warehouse - Port',    100000, vector3(849.1047, -3000.209, -45.974354))
under('biz_cars2',     'cars2',     'Vehicle storage - Port',             90000, vector3(800.13696, -3001.4297, -65.14074))
under('biz_acid',      'acid',      'Acid lab - Port',                    90000, vector3(483.4252, -2625.071, -50.0), { { label = 'The garage', inside = vector3(519.2477, -2618.788, -50.0) } })
under('biz_freakshop', 'freakshop', 'Freakshop - Downtown Vinewood',     130000, vector3(570.9713, -420.0727, -70.0))
under('biz_merc',      'merc',      'Mercenary club - Terminal',         150000, vector3(1202.407, -3251.251, -50.0), { { label = 'The lab', inside = vector3(-1916.119, 3749.719, -100.0) } })
under('biz_salvage',   'salvage',   'Salvage yard - Cypress Flats',      110000, vector3(1077.276, -2274.876, -50.0), { { label = 'The cartel garage', inside = vector3(1220.133, -2277.844, -50.0) } })
under('biz_bail',      'bail',      'Bail office - Port',                 80000, vector3(565.886, -2688.761, -50.0))
add({ id = 'biz_arcade', kind = 'business', biz = 'arcade', label = 'Arcade - Mirror Park', price = 100000, inside = vector3(2732.0, -380.0, -50.0),
      rooms = { { label = 'The basement', inside = vector3(2710.0, -360.780, -56.0) } },
      zone = 'MIRR', centre = vector3(1094.0, -547.0, 57.0), box = { x1 = 500, x2 = 1380, y1 = -820, y2 = -300 } })

-- what the new businesses make each game day
Config.Biz.office    = { money = 3000, label = 'Special cargo profits', blip = 475 }
Config.Biz.agency    = { money = 2800, label = 'Security contracts',    blip = 475 }
Config.Biz.hangar    = { money = 2200, label = 'Air freight money',     blip = 359 }
Config.Biz.facility  = { money = 4000, label = 'Heist planning money',  blip = 590 }
Config.Biz.autoshop  = { money = 2000, label = 'Shop takings',          blip = 446 }
Config.Biz.meth2     = { product = 'meth', perDay = 5, label = 'Meth',  blip = 499 }
Config.Biz.cargo     = { money = 2000, label = 'Cargo sales',           blip = 473 }
Config.Biz.cars2     = { money = 1600, label = 'Car sales',             blip = 524 }
Config.Biz.acid      = { money = 1800, label = 'Acid sales',            blip = 499 }
Config.Biz.freakshop = { money = 2000, label = 'Freakshop takings',     blip = 89 }
Config.Biz.merc      = { money = 2500, label = 'Mercenary contracts',   blip = 590 }
Config.Biz.salvage   = { money = 2000, label = 'Salvage money',         blip = 446 }
Config.Biz.bail      = { money = 1500, label = 'Bounty money',          blip = 525 }
Config.Biz.arcade    = { money = 1500, label = 'Arcade takings',        blip = 740 }

-- VENUES (open to everybody) ----------------------------------------------------
add({ id = 'v_casino', kind = 'venue', venue = 'casino', label = 'The Diamond Casino', inside = vector3(1100.0, 220.0, -50.0), building = 'casino', anchor = CASINO,
      rooms = { { label = 'Music Locker (nightclub)', inside = vector3(1550.0, 250.0, -50.0) } }, blip = 679 })
add({ id = 'v_carmeet', kind = 'venue', venue = 'carmeet', label = 'LS Car Meet', inside = vector3(-2000.0, 1113.211, -25.36243), blip = 777,
      zone = 'CYPRE', centre = vector3(784.0, -2252.0, 29.0), box = { x1 = 520, x2 = 1040, y1 = -2700, y2 = -1720 } })
add({ id = 'v_studio', kind = 'venue', venue = 'studio', label = 'Record A Studios', inside = vector3(-1000.7252, -70.559875, -98.10669), blip = 136,
      area = vector3(-1000.7252, -70.559875, 0.0) })

-- out at sea / on the beach: already in the world, just put on the map (bob74's coordinates)
Config.WorldBlips = {
    { label = 'Super yacht',          coords = vector3(-2043.974, -1031.582, 11.981), sprite = 455 },
    { label = 'Gunrunning yacht',     coords = vector3(-1363.724, 6734.108, 2.44598), sprite = 455 },
    { label = 'Aircraft carrier',     coords = vector3(3082.3117, -4717.1191, 15.2622), sprite = 589 },
    { label = 'Aircraft carrier (south)', coords = vector3(-3208.03, 3954.54, 14.0), sprite = 589 },
    { label = 'Cargo ship',           coords = vector3(-344.4349, -4062.832, 17.0), sprite = 410 },
    { label = 'Lifeguard HQ',         coords = vector3(-1488.153, -1021.166, 5.0), sprite = 489 },
}

-- (2026-12-06, second pass) the CEO offices' garages and workshops: positions asked from the
-- game by interior id (gmc_dev gmcintid - bob74 only lists the ids), added as rooms
local OFFICE_ROOMS = {
    biz_office1 = { { label = 'The office garage', inside = vector3(-191.01, -579.14, 135.0) }, { label = 'The vehicle workshop', inside = vector3(-146.62, -596.63, 166.0) } },
    biz_office2 = { { label = 'The office garage', inside = vector3(-84.22, -823.09, 221.0) },   { label = 'The vehicle workshop', inside = vector3(-73.9, -821.62, 284.0) } },
    biz_office3 = { { label = 'The office garage', inside = vector3(-1581.11, -567.24, 85.5) } },
    biz_office4 = { { label = 'The office garage', inside = vector3(-1388.86, -478.76, 48.1) } },
}
for _, p in ipairs(Config.Places) do if OFFICE_ROOMS[p.id] then p.rooms = OFFICE_ROOMS[p.id] end end

-- the last High Life apartment (checked in game: interior 147457)
add({ id = 'h_tinsel_lower', kind = 'home', label = 'Tinsel Towers, Apt 6 (renovated)', price = 90000, inside = vector3(-609.5669, 51.28212, -183.9808),
      building = 'tinsel', anchor = vector3(-614.86, 40.6783, 97.60007) })
-- the story-mode homes and Simeon's dealership (bob74 coordinates, checked in game)
add({ id = 'h_michael',  kind = 'home', label = "Michael's mansion - Rockford Hills", price = 500000, inside = vector3(-802.311, 175.056, 72.8446), building = 'h_michael', anchor = vector3(-802.311, 175.056, 72.8446) })
add({ id = 'h_franklin_aunt', kind = 'home', label = 'House on Forum Drive - Strawberry', price = 35000, inside = vector3(-9.96562, -1438.54, 31.1015), building = 'h_franklin_aunt', anchor = vector3(-9.96562, -1438.54, 31.1015) })
add({ id = 'h_floyd',    kind = 'home', label = 'Apartment - Vespucci Beach', price = 30000, inside = vector3(-1150.703, -1520.713, 10.633), building = 'h_floyd', anchor = vector3(-1150.703, -1520.713, 10.633) })
add({ id = 'h_trevor',   kind = 'home', label = 'Trailer - Sandy Shores', price = 15000, inside = vector3(1985.48132, 3828.76757, 32.5), building = 'h_trevor', anchor = vector3(1985.48132, 3828.76757, 32.5) })
add({ id = 'biz_dealer', kind = 'business', biz = 'dealer', label = 'Car dealership - Pillbox Hill', price = 175000, inside = vector3(-47.1617, -1115.3327, 26.5), building = 'biz_dealer', anchor = vector3(-47.1617, -1115.3327, 26.5) })
Config.Biz.dealer = { money = 2200, label = 'Car sales', blip = 225 }

-- (2026-12-06) the newest DLC interiors. bob74 only loads them on a newer game build
-- (server.cfg sv_enforceGameBuild is 3258), so they stay hidden until the game has them:
-- 'build' = needs GetGameBuildNumber() >= build, 'dlc' = needs IsDlcPresent(dlc).
-- Coordinates are bob74's; they get checked in game (gmcplacecheck) once they load.
add({ id = 'biz_agents', kind = 'business', biz = 'agents', label = 'Agents of Sabotage factory - La Mesa', price = 220000, build = 3407,
      inside = vector3(752.31, -997.24, -47.0), area = vector3(752.31, -997.24, 0.0), rooms = { { label = 'The field office', inside = vector3(2149.71, 4787.76, -47.0) } } })
add({ id = 'biz_carwash', kind = 'business', biz = 'carwash', label = 'Car wash (money front) - Strawberry', price = 150000, dlc = 'mp2025_01',
      inside = vector3(26.074, -1398.979, -75.0), area = vector3(26.074, -1398.979, 0.0) })
add({ id = 'biz_frontoffice', kind = 'business', biz = 'frontoffice', label = 'Money front office - Vespucci', price = 160000, dlc = 'mp2025_01',
      inside = vector3(-1160.493, -1538.932, -50.0), area = vector3(-1160.493, -1538.932, 0.0) })
add({ id = 'h_mansion1', kind = 'home', label = 'Mansion - Vinewood Hills', price = 1200000, dlc = 'mp2025_02', inside = vector3(543.852, 712.754, 201.0), building = 'h_mansion1', anchor = vector3(543.852, 712.754, 201.0) })
add({ id = 'h_mansion2', kind = 'home', label = 'Mansion - Richman', price = 1100000, dlc = 'mp2025_02', inside = vector3(-1630.434, 470.852, 128.0), building = 'h_mansion2', anchor = vector3(-1630.434, 470.852, 128.0) })
add({ id = 'h_mansion3', kind = 'home', label = 'Mansion - Tongva Hills', price = 1000000, dlc = 'mp2025_02', inside = vector3(-2601.712, 1874.826, 166.0), building = 'h_mansion3', anchor = vector3(-2601.712, 1874.826, 166.0) })
add({ id = 'v_kortz', kind = 'venue', venue = 'museum', label = 'Kortz Center museum', dlc = 'mp2026_01', blip = 181,
      inside = vector3(-2242.157, 270.780, 173.5), building = 'v_kortz', anchor = vector3(-2242.157, 270.780, 173.5),
      rooms = { { label = 'The exhibition', inside = vector3(2603.167, 5903.761, -50.0) }, { label = 'The basement', inside = vector3(2631.411, 5893.864, -62.0) },
                { label = 'The loading bay', inside = vector3(2693.671, 5877.493, -62.0) }, { label = 'The workshop', inside = vector3(2583.915, 5961.41, -50.0) } } })
Config.Biz.agents      = { money = 3200, label = 'Sabotage contracts', blip = 475 }
Config.Biz.carwash     = { money = 2400, label = 'Laundered money',    blip = 100 }
Config.Biz.frontoffice = { money = 2600, label = 'Laundered money',    blip = 475 }
