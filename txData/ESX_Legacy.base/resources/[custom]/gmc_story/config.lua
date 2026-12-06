Config = {}

-- TIME RULES (clock comes from gmc_time; day 0 = Sunday ... 6 = Saturday)
-- Shops (Earl, City Hall, Paint & Spray) are open in daylight only.
-- Each club parties on its own night - never two on the same night - and
-- its leader can only be found at that party.
Config.ShopHours = { open = 6, close = 20 }   -- 06:00 - 20:00
Config.PartyHours = { start = 20, finish = 4 } -- 20:00 - 04:00 next morning

function ShopsOpen(t)
    return t ~= nil and t.hour >= Config.ShopHours.open and t.hour < Config.ShopHours.close
end

-- A party "on Thursday night" runs Thursday 20:00 to Friday 04:00. On every
-- holiday night ALL clubs party (gmc_time/shared.lua has the calendar).
function IsPartyNight(club, t)
    if not club.night then return false end
    -- a club needs 5 members to throw a party (user rule 2026-12-06)
    local m = GlobalState and GlobalState.gmcClubMembers
    if m and club.id and m[club.id] and m[club.id] < 5 then return false end
    return GmcTime.IsPartyNight(club.night, t)
end

-- MISSION 0 - "GETTING A RIDE"
-- Get a motorcycle (buy one from Earl or steal one off the street), then
-- register it: City Hall (legal, needs a bill of sale) or the paint & spray
-- (new paint + plates, no questions asked).
Config.Arc0 = {
    intro = 'You can\'t ride with a club without a bike under you - and the clubs only come out at night.\n\n'
        .. '**Get a bike before night falls (20:00).** Buy one at Earl\'s Used Bikes (the used car lot in Strawberry, by the Albany sign) - or **take one** off the street.\n\n'
        .. 'A bike from Earl comes with a **temporary tag**: register it at **City Hall within 24 hours** (one game day) or the police can pull you over and tow it. '
        .. 'You need a **driver\'s license** to register - City Hall does those too (and gun licenses).\n\n'
        .. 'Took one off the street? The paint & spray in La Mesa gives it new paint and plates, no questions asked.\n\n'
        .. 'Earl, City Hall and the paint & spray are only open **06:00 - 20:00**. Type **/time** to check the clock.',

    dealer = {
        name = 'Earl', title = 'Earl\'s Used Bikes',
        model = `s_m_m_autoshop_01`, scenario = 'WORLD_HUMAN_CLIPBOARD',
        coords = vector4(-46.0, -1690.0, 29.4, 180.0), -- used car lot (pennant flags, Albany sign), Strawberry - checked in game
        soldBikeSpot = vector4(-42.5, -1689.0, 29.4, 90.0), -- where a bike you buy is parked (open aisle, east end)
        -- The rest of the lot: used cars and bikes for sale (decoration - locked).
        -- Fence lines were measured in game: the lot runs north to about y -1674,
        -- the back (south) fence slants from (-40, -1692) to (-55, -1697), west fence about x -59.
        lot = {
            rows = {
                -- front row = the cars Earl sells (Z.dealer.cars, in order), facing the street (west corner curves in: no car at -56)
                { y = -1677.5, heading = 0.0,   xs = { -52.5, -49.0, -45.5, -42.0 }, forSale = true },
                { y = -1684.0, heading = 180.0, xs = { -56.0, -52.5, -49.0, -45.5, -42.0, -38.5 } },   -- second row, facing the aisle
                -- bikes along the slanted back fence (each spot 1.8 m inside it)
                { bikes = true, heading = 0.0, spots = {
                    { -55.0, -1695.3 }, { -53.2, -1695.0 }, { -51.4, -1694.8 }, { -49.6, -1694.4 }, { -47.8, -1693.6 }, { -46.0, -1692.9 } } },
            },
            bikeModels = { `sanchez`, `pcj`, `faggio`, `bati`, `nemesis`, `ruffian`, `vader`, `daemon2`, `nightblade`, `zombieb`, `wolfsbane`, `sovereign`, `enduro`, `akuma` },
            carModels = { `emperor`, `primo`, `washington`, `tornado`, `manana`, `glendale`, `regina`, `asea`, `ingot`,
                `stanier`, `minivan`, `sadler`, `bobcatxl`, `rancherxl`, `peyote`, `buccaneer`, `virgo`, `blista` },
            extraBikes = { -- parked in the aisle by the three Earl sells
                { model = `sanchez`, x = -55.6, y = -1691.0 }, { model = `pcj`, x = -57.4, y = -1691.0 },
            },
            -- every bike parked on the lot is for sale too (price by model)
            bikeCatalog = {
                [`sanchez`]    = { label = 'Maibatsu Sanchez',  price = 3500,  note = 'Dirt bike. Light and quick.' },
                [`pcj`]        = { label = 'Shitzu PCJ 600',    price = 4500,  note = 'Sport bike, a few miles on it.' },
                [`faggio`]     = { label = 'Pegassi Faggio',    price = 1200,  note = 'A scooter. The clubs will laugh.' },
                [`bati`]       = { label = 'Pegassi Bati 801',  price = 9500,  note = 'Fast. Too fast for most.' },
                [`nemesis`]    = { label = 'Principe Nemesis',  price = 7000,  note = 'Street bike. Handles nice.' },
                [`ruffian`]    = { label = 'Pegassi Ruffian',   price = 8000,  note = 'Naked sport bike.' },
                [`vader`]      = { label = 'Shitzu Vader',      price = 6000,  note = 'Comfortable road bike.' },
                [`daemon2`]    = { label = 'Western Daemon Custom', price = 15000, note = 'Custom Daemon. Turns heads.' },
                [`nightblade`] = { label = 'Western Nightblade', price = 16500, note = 'Blacked-out cruiser. Club bike.' },
                [`zombieb`]    = { label = 'Western Zombie Chopper', price = 13000, note = 'Long front end, loud pipes.' },
                [`wolfsbane`]  = { label = 'Western Wolfsbane', price = 9000,  note = 'Old-school bobber.' },
                [`sovereign`]  = { label = 'Western Sovereign', price = 12500, note = 'Big touring cruiser.' },
                [`enduro`]     = { label = 'Dinka Enduro',      price = 4000,  note = 'Goes anywhere, paved or not.' },
                [`akuma`]      = { label = 'Dinka Akuma',       price = 8500,  note = 'Light sport bike.' },
            },
            colors = { 0, 1, 4, 12, 27, 29, 38, 64, 70, 88, 111, 112, 131, 134, 145 },
            -- what Earl does at each vehicle (one picked at random each stop)
            checks = { 'WORLD_HUMAN_CLIPBOARD', 'CODE_HUMAN_MEDIC_KNEEL', 'WORLD_HUMAN_MAID_CLEAN', 'WORLD_HUMAN_CLIPBOARD', 'WORLD_HUMAN_STAND_IMPATIENT' },
        },
        -- Cars Earl sells (parked in the front row). Like the bikes they come with a
        -- temporary tag: register at City Hall within 24 game hours.
        cars = {
            { model = `emperor`,  label = 'Albany Emperor',    price = 5500,  note = 'Big old sedan. Floats like a boat.' },
            { model = `tornado`,  label = 'Declasse Tornado',  price = 6500,  note = 'Classic. Rust is just character.' },
            { model = `peyote`,   label = 'Vapid Peyote',      price = 9000,  note = 'Convertible. Top down, music up.' },
            { model = `rancherxl`, label = 'Declasse Rancher XL', price = 12000, note = 'Truck. Hauls anything, goes anywhere.' },
        },
        soldCarSpot = vector4(-36.5, -1688.4, 29.4, 90.0), -- where a car you buy is parked (east end of the aisle, open to the driveway)
        bikes = {
            { model = `bagger`, label = 'Western Bagger', price = 7500, note = 'Old touring bike. Slow, but it runs.' },
            { model = `hexer`, label = 'LCC Hexer', price = 11000, note = 'Classic chopper. Real biker\'s bike.' },
            { model = `daemon`, label = 'Western Daemon', price = 14500, note = 'Club favorite. Loud and mean.' },
        },
    },

    registration = {
        -- City Hall (licenses + registering what you bought) lives in gmc_cityhall.
        spray = {
            label = 'Paint & Spray', fee = 500,
            coords = vector3(731.8, -1088.8, 22.2), radius = 12.0, -- La Mesa
            blip = { sprite = 72, colour = 1 },
            colours = { 0, 12, 27, 39, 64, 88, 111, 131, 147 },  -- random new paint
        },
    },
}

-- ARC 1 - "HANG-AROUND"
-- The Patch Maker (Vinewood) gives you a blank vest if you want to prospect
-- for a club - or sets you up with your own club. With the blank vest on, you
-- can visit the five clubs of Los Santos (any order) on their party nights.
-- Only one of them lives by a code worth wearing.
-- All clubs and characters are original to this server.
-- Coordinates: best known spots, ground height is found at runtime.
Config.Arc1 = {
    intro = 'You\'ve been riding alone too long. You need a family.\n\n'
        .. 'Go see the **Patch Maker** in Vinewood (on your map). Tell him you want to prospect and he\'ll give you a **blank vest** - '
        .. 'no club wears you yet. Or tell him you want to **start your own club**.\n\n'
        .. 'No ride? Open the **phone** (D-pad Up > Phone) and **call a cab**.',
    clubsIntro = 'Five motorcycle clubs run this city - and a sixth, the **Grim Wardens**, runs all of them from their compound. The clubhouses are **on your map**.\n\n'
        .. 'Every clubhouse is open all day, every day - the leader and some members are always around. Each club throws its party one night a week, **20:00 - 04:00**:\n'
        .. '- Rust Devils MC: **Tuesday**\n- Iron Saints MC: **Thursday**\n- Black Vultures MC: **Friday**\n'
        .. '- Steel Pilgrims MC: **Saturday**\n- Coyote Kings MC: **Sunday**\n\n'
        .. '**Nobody owes you a patch.** Stop by, show up at their parties, do business with them, be around. '
        .. 'When a club decides it wants you, its leader will reach out - which club that is, is up to them. Check phone > Clubs to see where you stand.',
    joinRep = 5,
    clubhouseBlip = { sprite = 492, colour = 4, scale = 0.9 }, -- 492 = biker clubhouse icon
    -- members hanging around the clubhouse any time of day (vanilla peds)
    dayCrowd = {
        { model = `a_m_m_salton_02`, scenario = 'WORLD_HUMAN_SMOKING', offset = vector3(2.5, 2.5, 0.0) },
        { model = `a_m_y_salton_01`, scenario = 'WORLD_HUMAN_STAND_MOBILE', offset = vector3(-2.5, 2.0, 0.0) },
    },
    -- party-goers spawned around each leader on party night (vanilla peds)
    partyCrowd = {
        { model = `a_m_y_hippy_01`,     scenario = 'WORLD_HUMAN_PARTYING', offset = vector3(3.0, 2.0, 0.0) },
        { model = `a_m_m_salton_01`,    scenario = 'WORLD_HUMAN_DRINKING', offset = vector3(-2.5, 3.0, 0.0) },
        { model = `a_f_y_hippie_01`,    scenario = 'WORLD_HUMAN_PARTYING', offset = vector3(1.0, 4.5, 0.0) },
        { model = `a_m_m_salton_02`,    scenario = 'WORLD_HUMAN_SMOKING_POT', offset = vector3(4.5, 5.0, 0.0) },
        { model = `a_f_y_rurmeth_01`,   scenario = 'WORLD_HUMAN_PARTYING', offset = vector3(-1.0, 6.0, 0.0) },
        { model = `a_m_m_hillbilly_02`, scenario = 'WORLD_HUMAN_DRINKING', offset = vector3(-4.0, 5.5, 0.0) },
        { model = `a_m_y_salton_01`,    scenario = 'WORLD_HUMAN_CHEERING', offset = vector3(2.0, 7.0, 0.0) },
        { model = `a_f_m_salton_01`,    scenario = 'WORLD_HUMAN_DRINKING', offset = vector3(5.5, 2.5, 0.0) },
    },
    partyBikes = { `bagger`, `hexer`, `daemon`, `zombiea`, `wolfsbane` },
    -- The two GTA Online biker clubhouse interiors (loaded by bob74_ipl). A club with
    -- 'inside = n' has its door at 'coords' (bikes + a couple of members out front);
    -- walking in puts you in interior n with the leader and the crew.
    -- entry = where you stand after walking in (checked in game 2026-12-05).
    interiors = {
        [1] = { entry = vector4(1120.96, -3152.57, -37.06, 90.0), leader = vector4(1116.6, -3152.6, -37.06, 270.0) },
        -- interior 2 is the garage: bikes up on the shop floor, guys working on them
        [2] = { entry = vector4(998.48, -3164.71, -38.90, 270.0), leader = vector4(1004.5, -3164.7, -38.90, 90.0),
                bikes = { vector4(1003.0, -3169.0, -38.90, 0.0), vector4(1006.5, -3169.0, -38.90, 0.0) } },
    },
    -- Biker women (the Lost MC girl model, leather + tattoos) and guys working on bikes.
    -- Placed by the club's door / leader; more women on party night.
    women = {
        day   = { { scenario = 'WORLD_HUMAN_SMOKING' } },
        party = { { scenario = 'WORLD_HUMAN_PARTYING' }, { scenario = 'WORLD_HUMAN_DRINKING' }, { scenario = 'WORLD_HUMAN_SMOKING' } },
        model = `g_f_y_lost_01`,
    },
    mechanics = { day = 2, party = 1, scenarios = { 'CODE_HUMAN_MEDIC_KNEEL', 'CODE_HUMAN_MEDIC_KNEEL' } },
    -- members inside on a normal day / on party night (offsets from the leader: x = his right, y = in front of him)
    insideCrowd = {
        { model = `a_m_m_salton_02`, scenario = 'WORLD_HUMAN_SMOKING', offset = vector3(1.8, 0.8, 0.0) },
        { model = `a_m_y_salton_01`, scenario = 'WORLD_HUMAN_DRINKING', offset = vector3(-1.8, 0.6, 0.0) },
        { model = `g_f_y_lost_01`, scenario = 'WORLD_HUMAN_SMOKING', offset = vector3(0.9, 2.0, 0.0) },
    },
    insidePartyCrowd = {
        { model = `a_m_y_hippy_01`,     scenario = 'WORLD_HUMAN_PARTYING', offset = vector3(1.8, 0.8, 0.0) },
        { model = `a_m_m_salton_01`,    scenario = 'WORLD_HUMAN_DRINKING', offset = vector3(-1.8, 0.6, 0.0) },
        { model = `g_f_y_lost_01`,      scenario = 'WORLD_HUMAN_PARTYING', offset = vector3(2.2, -1.5, 0.0) },
        { model = `a_m_m_salton_02`,    scenario = 'WORLD_HUMAN_SMOKING_POT', offset = vector3(-2.2, -1.5, 0.0) },
        { model = `g_f_y_lost_01`,      scenario = 'WORLD_HUMAN_DRINKING', offset = vector3(0.8, -2.8, 0.0) },
        { model = `a_m_y_salton_01`,    scenario = 'WORLD_HUMAN_CHEERING', offset = vector3(-0.8, -2.8, 0.0) },
        { model = `g_f_y_lost_01`,      scenario = 'WORLD_HUMAN_PARTYING', offset = vector3(0.9, 2.0, 0.0) },
    },
    -- First meeting with each leader. No club takes you in on the spot:
    -- invitations come later (gmc_turf), from how much you show up for them.
    clubs = {
        {
            id = 'rust_devils', night = 2, club = 'Rust Devils MC', leader = 'Mama Jo', title = 'President, Rust Devils MC',
            model = `a_f_m_salton_01`, scenario = 'WORLD_HUMAN_SMOKING',
            -- La Mesa clubhouse (GTA Online clubhouse door, measured in game 2026-12-05): door -> clubhouse interior 2
            coords = vector4(939.6, -1458.0, 30.45, 180.0), inside = 2,
            bike = `zombiea`,
            dialog = 'A gray-haired woman in a greasy cut looks at your blank vest and laughs.\n\n'
                .. '"Prospect, huh? We run the paint shop. Half the bikes that roll in here got lifted off other riders - '
                .. 'we strip \'em, paint \'em, sell \'em back."\n\n'
                .. '"We don\'t patch strangers. Hang around, make yourself useful, and maybe I\'ll remember your name."',
            button = 'We\'ll see',
        },
        {
            id = 'iron_saints', night = 4, club = 'Iron Saints MC', leader = 'Rusty', title = 'President, Iron Saints MC',
            model = `a_m_m_salton_02`, scenario = 'WORLD_HUMAN_DRINKING',
            -- Rancho clubhouse, side door of the Hayes Auto building (GTA Online clubhouse door, measured 2026-12-05) -> interior 1
            coords = vector4(273.3, -1825.2, 25.9, 38.7), inside = 1,
            bike = `hexer`,
            dialog = 'A wiry old biker blocks your way before you get close.\n\n'
                .. '"Blank vest. Cute. Saints don\'t take walk-ins - you get vouched for or you get lost."\n\n'
                .. 'He spits on the ground. "Nobody here knows you. Keep showing your face and that might change. Might."',
            button = 'Leave',
        },
        {
            id = 'black_vultures', night = 5, club = 'Black Vultures MC', leader = 'Skeeter', title = 'Black Vultures MC',
            model = `a_m_y_methhead_01`, scenario = 'WORLD_HUMAN_SMOKING_POT',
            coords = vector4(1997.5, 3060.1, 47.0, 260.0), inside = 2, -- roadhouse door, Sandy Shores (Route 68) - measured in game; party inside clubhouse interior 2 (user 2026-12-06: the party was out in the lot)
            bike = `zombiea`,
            dialog = 'Skeeter grins with half his teeth. "Fresh meat!"\n\n'
                .. '"We lean on every gas station and liquor store up Route 68, take a cut, and anybody who don\'t pay gets their window busted. '
                .. 'Old ladies pay the fastest."\n\n'
                .. '"Come party with us a few times. If the boys like you, we\'ll talk."',
            button = 'Maybe',
        },
        {
            id = 'coyote_kings', night = 0, club = 'Coyote Kings MC', leader = 'Bishop', title = 'President, Coyote Kings MC',
            model = `a_m_m_og_boss_01`, scenario = 'WORLD_HUMAN_DRINKING',
            -- Del Perro Beach clubhouse (GTA Online clubhouse door, measured 2026-12-05) -> interior 1
            coords = vector4(-1478.3, -950.4, 9.3, 0.0), inside = 1,
            bike = `daemon`,
            dialog = 'A big man in a pressed cut hears you out.\n\n'
                .. '"You seem all right. But the Kings are picky - we keep our numbers tight. '
                .. 'A man earns a seat at our table by being around a long time."\n\n'
                .. '"The Steel Pilgrims are old school too. Deacon will tell you straight."',
            button = 'Thanks',
        },
        {
            id = 'steel_pilgrims', night = 6, club = 'Steel Pilgrims MC', leader = 'Deacon', title = 'Road Captain, Steel Pilgrims MC',
            model = `a_m_m_hillbilly_01`, scenario = 'WORLD_HUMAN_SMOKING',
            coords = vector4(982.0, -103.5, 74.8, 225.0), -- clubhouse, East Vinewood
            bike = `daemon`,
            dialog = 'A heavy-set biker in a worn leather cut looks at your blank vest, then at you.\n\n'
                .. '"Heard you\'ve been shopping around. Some clubs won\'t take a stranger. Some take anybody - and that\'s worse."\n\n'
                .. '"The Steel Pilgrims run on three things: **respect, loyalty, family.** Nobody walks in here. '
                .. 'You show up, you listen, you earn it - and one day we decide."',
            button = 'Fair enough',
        },
    },
}

-- No club is fixed: the test ride comes from whichever club takes you in.
Config.JoinClubId = nil

-- Mission 2 "The Test Ride" - given by Deacon (last club above) after joining.
Config.TestRide = {
    id = 'm2_test_ride',
    bikeModel = `daemon`,                -- vanilla Western Daemon
    plate = 'GMC TEST',
    pickup = vector4(-337.4, -136.9, 39.0, 0.0), -- outside the custom shop in Burton
    timeLimit = 8 * 60,                  -- seconds, pickup + ride back
    minBodyHealth = 550,                 -- out of 1000: below this the bike is "wrecked"
    minEngineHealth = 300,
    deliverRadius = 8.0,
    rewardRep = 10,
    rewardMoney = 250,
}
