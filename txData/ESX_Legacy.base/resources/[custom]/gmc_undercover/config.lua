Config = {}

-- The undercover cops of Los Santos. Once a cop, always a cop: these people never
-- change their name, face or clothes. Each game day they work a different street and
-- may add a disguise piece (a hat, glasses or a jacket). Everybody else on the street
-- is a real buyer. Sell to one of these and you're busted - recognizing them is on you.
-- seed = fixes their face and clothes forever.
Config.Cops = {
    { id = 'uc01', name = 'Dana Whitlock',   model = `a_f_y_hipster_02`,  seed = 1187 },
    { id = 'uc02', name = 'Marcus Teague',   model = `a_m_y_stbla_02`,    seed = 2291 },
    { id = 'uc03', name = 'Ray Okafor',      model = `a_m_m_soucent_01`,  seed = 3307 },
    { id = 'uc04', name = 'Lena Voss',       model = `a_f_m_downtown_01`, seed = 4421 },
    { id = 'uc05', name = 'Tommy Calloway',  model = `a_m_y_skater_01`,   seed = 5539 },
    { id = 'uc06', name = 'Gil Ferraro',     model = `a_m_m_eastsa_01`,   seed = 6653 },
    { id = 'uc07', name = 'Nikki Shaw',      model = `a_f_y_soucent_02`,  seed = 7717 },
    { id = 'uc08', name = 'Wade Pruitt',     model = `a_m_m_salton_02`,   seed = 8831 },
    { id = 'uc09', name = 'Jess Moreno',     model = `a_f_y_eastsa_03`,   seed = 9949 },
    { id = 'uc10', name = 'Calvin Reed',     model = `a_m_y_genstreet_01`,seed = 1061 },
    { id = 'uc11', name = 'Brooke Hanley',   model = `a_f_y_tourist_01`,  seed = 1177 },
    { id = 'uc12', name = 'Eddie Kowalski',  model = `a_m_y_downtown_01`, seed = 1283 },
}

-- Where they work. Each day every cop gets a different one of these.
Config.Spots = {
    vector3(195.0, -935.0, 30.7),     -- Legion Square
    vector3(220.0, -1500.0, 29.3),    -- Strawberry
    vector3(1100.0, -640.0, 56.8),    -- Mirror Park
    vector3(300.0, 180.0, 104.3),     -- Vinewood Blvd
    vector3(-1630.0, -1015.0, 13.1),  -- Del Perro Pier
    vector3(-1350.0, -1050.0, 4.4),   -- Vespucci boardwalk
    vector3(-660.0, -880.0, 24.6),    -- Little Seoul
    vector3(-750.0, -160.0, 37.3),    -- Rockford Hills
    vector3(800.0, -1000.0, 26.2),    -- La Mesa
    vector3(300.0, -600.0, 43.3),     -- Pillbox Hill
    vector3(-1400.0, -300.0, 40.0),   -- Morningwood
    vector3(420.0, -800.0, 29.4),     -- Textile City
    vector3(-30.0, -1460.0, 30.5),    -- Strawberry Ave
    vector3(-1210.0, -760.0, 17.6),   -- Vespucci Canals
    vector3(1960.0, 3740.0, 32.3),    -- Sandy Shores
    vector3(-150.0, 6300.0, 31.5),    -- Paleto Bay
    vector3(1200.0, -1600.0, 34.7),   -- El Burro
    vector3(-500.0, -60.0, 39.7),     -- Burton
}

-- Disguise pieces a cop might add for the day (never a whole new outfit).
Config.Disguises = { 'none', 'none', 'hat', 'glasses', 'hat+glasses', 'jacket', 'jacket+hat', 'jacket+glasses' }

-- Names for regular people (buyers), so every face you deal with has a name.
Config.FirstM = { 'Andre', 'Bobby', 'Carlos', 'Darnell', 'Eli', 'Frankie', 'Hector', 'Jamal', 'Kenny', 'Luis', 'Mikey', 'Nate', 'Omar', 'Pete', 'Rico', 'Sammy', 'Trey', 'Vince', 'Wes', 'Zeke' }
Config.FirstF = { 'Alicia', 'Bree', 'Carmen', 'Destiny', 'Erin', 'Gina', 'Imani', 'Jade', 'Kayla', 'Lupe', 'Mia', 'Nadia', 'Rosa', 'Shay', 'Tasha', 'Val', 'Yolanda' }
Config.Last = { 'Alvarez', 'Banks', 'Carter', 'Diaz', 'Ellis', 'Fox', 'Grant', 'Hayes', 'Irving', 'Jenkins', 'Lopez', 'Mack', 'Nunez', 'Owens', 'Price', 'Quinn', 'Rivera', 'Simms', 'Tate', 'Vega', 'Webb', 'Young' }
