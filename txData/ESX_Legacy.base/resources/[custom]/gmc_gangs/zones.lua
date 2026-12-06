-- The city's neighborhoods, MEASURED from the game's own zone map (2026-12-05, gmc_dev gmczones:
-- every 20 m the game was asked which zone a spot is in). c = centre, cells = size (20x20 m cells),
-- box = min/max x and y. Territory is held neighborhood by neighborhood.
Zones = {
    CHAMH   = { label = 'Chamberlain Hills',  c = vector2(-180, -1600),  cells = 187,  box = { -280, -80, -1760, -1440 } },
    DAVIS   = { label = 'Davis',              c = vector2(111, -1757),   cells = 455,  box = { -120, 340, -2020, -1440 } },
    RANCHO  = { label = 'Rancho',             c = vector2(410, -1838),   cells = 613,  box = { 140, 600, -2160, -1440 } },
    CYPRE   = { label = 'Cypress Flats',      c = vector2(784, -2252),   cells = 1210, box = { 520, 1040, -2700, -1720 } },
    EBURO   = { label = 'El Burro Heights',   c = vector2(1487, -1920),  cells = 2693, box = { 1060, 1940, -2700, -980 } },
    KOREAT  = { label = 'Little Seoul',       c = vector2(-649, -839),   cells = 1043, box = { -1120, -360, -1420, -480 } },
    STRAW   = { label = 'Strawberry',         c = vector2(44, -1328),    cells = 748,  box = { -400, 500, -1680, -1160 } },
    LMESA   = { label = 'La Mesa',            c = vector2(768, -1201),   cells = 1378, box = { 520, 1100, -1900, -520 } },
    MURRI   = { label = 'Murrieta Heights',   c = vector2(1198, -1196),  cells = 863,  box = { 900, 1480, -1980, -820 } },
    MIRR    = { label = 'Mirror Park',        c = vector2(1094, -547),   cells = 726,  box = { 500, 1380, -820, -300 } },
    EAST_V  = { label = 'East Vinewood',      c = vector2(924, -236),    cells = 558,  box = { 600, 1380, -500, -40 } },
    VCANA   = { label = 'Vespucci Canals',    c = vector2(-1055, -1039), cells = 579,  box = { -1300, -780, -1420, -740 } },
    BEACH   = { label = 'Vespucci Beach',     c = vector2(-1307, -1448), cells = 474,  box = { -1580, -1100, -1960, -960 } },
    DELSOL  = { label = 'Puerto Del Sol',     c = vector2(-877, -1469),  cells = 663,  box = { -1140, -580, -1800, -1160 } },
    LOSPUER = { label = 'La Puerta',          c = vector2(-611, -1768),  cells = 813,  box = { -1080, -300, -2120, -1440 } },
    BANNING = { label = 'Banning',            c = vector2(97, -2238),    cells = 481,  box = { -260, 500, -2360, -2040 } },
    ELYSIAN = { label = 'Elysian Island',     c = vector2(57, -2643),    cells = 1585, box = { -560, 680, -3000, -2140 } },
    SKID    = { label = 'Mission Row',        c = vector2(367, -1020),   cells = 196,  box = { 200, 500, -1140, -880 } },
    TEXTI   = { label = 'Textile City',       c = vector2(400, -720),    cells = 165,  box = { 300, 500, -860, -580 } },
    PBOX    = { label = 'Pillbox Hill',       c = vector2(-49, -853),    cells = 798,  box = { -340, 280, -1140, -580 } },
    LEGSQU  = { label = 'Legion Square',      c = vector2(200, -930),    cells = 56,   box = { 140, 260, -1000, -860 } },
    DOWNT   = { label = 'Downtown',           c = vector2(-63, -572),    cells = 194,  box = { -400, 500, -720, -520 } },
    ALTA    = { label = 'Alta',               c = vector2(253, -324),    cells = 359,  box = { -40, 580, -440, -220 } },
    HAWICK  = { label = 'Hawick',             c = vector2(320, -110),    cells = 370,  box = { -40, 680, -200, -20 } },
    BURTON  = { label = 'Burton',             c = vector2(-292, -188),   cells = 464,  box = { -580, -60, -440, 0 } },
    DTVINE  = { label = 'Downtown Vinewood',  c = vector2(370, 220),     cells = 736,  box = { 60, 680, 0, 440 } },
    WVINE   = { label = 'West Vinewood',      c = vector2(-344, 223),    cells = 905,  box = { -740, 40, -20, 440 } },
    ROCKF   = { label = 'Rockford Hills',     c = vector2(-870, -126),   cells = 1366, box = { -1400, -260, -500, 440 } },
    MORN    = { label = 'Morningwood',        c = vector2(-1457, -260),  cells = 195,  box = { -1620, -1300, -400, -120 } },
    DELPE   = { label = 'Del Perro',          c = vector2(-1506, -637),  cells = 684,  box = { -1860, -1140, -960, -420 } },
    DELBE   = { label = 'Del Perro Beach',    c = vector2(-1701, -953),  cells = 437,  box = { -2040, -1420, -1280, -580 } },
    RICHM   = { label = 'Richman',            c = vector2(-1668, 200),   cells = 692,  box = { -1980, -1420, -100, 440 } },
}

-- where each club's territory starts: its clubhouse (measured, same as gmc_turf Config.Clubs / the Compound).
-- Gangs start from their hood centre in config.lua.
ClubBases = {
    rust_devils = vector2(939.6, -1458.0), iron_saints = vector2(273.3, -1825.2), black_vultures = vector2(1997.5, 3060.1),
    steel_pilgrims = vector2(982.0, -103.5), coyote_kings = vector2(-1478.3, -950.4), grim_wardens = vector2(-455.0, -1705.0),
}
-- crews out past the city map can grow anywhere this close to home
OutOfTown = { black_vultures = 700.0 }

-- map colours for the clubs (gangs use their own colour from config)
ClubColour = { rust_devils = 17, iron_saints = 4, black_vultures = 40, steel_pilgrims = 38, coyote_kings = 46, grim_wardens = 76 }
ZoneOwnColour = 3 -- a club you founded yourself
