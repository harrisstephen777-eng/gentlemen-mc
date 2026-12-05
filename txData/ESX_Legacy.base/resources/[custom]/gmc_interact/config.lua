Config = {}

Config.Range = 1.8          -- how close you need to be (meters)
Config.ScanMs = 300         -- how often to look for things around you

-- Seats. z = height of the seat above the prop's origin, h = turn (180 = face away from the backrest)
-- scenario: what the character does while sitting.
Config.Seats = {
    bench = {
        scenario = 'PROP_HUMAN_SEAT_BENCH', z = 0.5, h = 180.0, label = 'Sit on the bench',
        models = {
            'prop_bench_01a', 'prop_bench_01b', 'prop_bench_01c', 'prop_bench_02', 'prop_bench_03', 'prop_bench_04',
            'prop_bench_05', 'prop_bench_06', 'prop_bench_07', 'prop_bench_08', 'prop_bench_09', 'prop_bench_10',
            'prop_bench_11', 'prop_fib_3b_bench', 'prop_ld_bench01', 'prop_wait_bench_01',
        },
    },
    chair = {
        scenario = 'PROP_HUMAN_SEAT_CHAIR_MP_PLAYER', z = 0.5, h = 180.0, label = 'Sit down',
        models = {
            'prop_chair_01a', 'prop_chair_01b', 'prop_chair_02', 'prop_chair_03', 'prop_chair_04a', 'prop_chair_04b',
            'prop_chair_05', 'prop_chair_06', 'prop_chair_07', 'prop_chair_08', 'prop_chair_09', 'prop_chair_10',
            'prop_chateau_chair_01', 'prop_clown_chair', 'prop_cs_office_chair', 'prop_direct_chair_01', 'prop_direct_chair_02',
            'prop_gc_chair02', 'prop_off_chair_01', 'prop_off_chair_03', 'prop_off_chair_04', 'prop_off_chair_04b',
            'prop_off_chair_05', 'prop_old_deck_chair', 'prop_old_wood_chair', 'prop_rock_chair_01', 'prop_skid_chair_01',
            'prop_skid_chair_02', 'prop_skid_chair_03', 'prop_sol_chair', 'prop_wheelchair_01', 'prop_yaught_chair_01',
            'prop_table_01_chr_a', 'prop_table_01_chr_b', 'prop_table_02_chr', 'prop_table_03_chr', 'prop_table_03b_chr',
            'prop_table_04_chr', 'prop_table_05_chr', 'prop_table_06_chr', 'v_ilev_chair02_ped', 'v_club_officechair',
            'v_corp_bk_chair3', 'v_corp_cd_chair', 'v_corp_offchair', 'v_ilev_leath_chr', 'v_ilev_p_easychair',
            'v_ret_gc_chair03', 'v_res_fh_dineeamesa', 'v_res_fh_dineeamesb', 'v_res_fh_dineeamesc', 'v_res_jarmchair',
            'v_res_m_dinechair', 'v_res_mp_stripchair', 'v_res_trev_framechair', 'v_ret_chair', 'v_ret_chair_white',
            'prop_bar_stool_01', 'v_ilev_m_dinechair', 'v_res_tre_chair', 'v_res_mbchair', 'hei_prop_hei_skid_chair',
            'prop_cafe_chair_01',
        },
    },
}

-- Trash: throw away anything you carry. Dumpsters can also be searched.
Config.Bins = {
    'prop_bin_01a', 'prop_bin_02a', 'prop_bin_03a', 'prop_bin_04a', 'prop_bin_05a', 'prop_bin_06a', 'prop_bin_07a',
    'prop_bin_07b', 'prop_bin_07c', 'prop_bin_07d', 'prop_bin_08a', 'prop_bin_08open', 'prop_bin_10a', 'prop_bin_10b',
    'prop_bin_11a', 'prop_bin_11b', 'prop_bin_12a', 'prop_bin_13a', 'prop_bin_14a', 'prop_bin_14b', 'prop_bin_beach_01a',
    'prop_bin_beach_01d', 'prop_bin_delpiero', 'prop_bin_delpiero_b', 'prop_cs_bin_01', 'prop_cs_bin_02', 'prop_cs_bin_03',
    'prop_recyclebin_01a', 'prop_recyclebin_02a', 'prop_recyclebin_02b', 'prop_recyclebin_02_c', 'prop_recyclebin_02_d',
    'prop_recyclebin_03_a', 'prop_recyclebin_04_a', 'prop_recyclebin_04_b', 'prop_recyclebin_05_a', 'zprop_bin_01a_old',
}
Config.Dumpsters = {
    'prop_dumpster_01a', 'prop_dumpster_02a', 'prop_dumpster_02b', 'prop_dumpster_3a', 'prop_dumpster_4a', 'prop_dumpster_4b',
}
-- Never offered in the trash list (so you can't toss your money by accident)
Config.KeepItems = { money = true, black_money = true }

-- Digging through a dumpster: each dumpster once per 15 real minutes, you once a minute.
Config.Dig = {
    seconds = 6,
    dumpsterCooldown = 15 * 60,
    playerCooldown = 60,
    -- chance out of 100, checked top to bottom
    loot = {
        { chance = 12, cash = { 2, 25 },   text = 'Somebody threw away a wallet. $%d still in it.' },
        { chance = 8,  item = 'stolen_goods', count = 1, text = 'A bag of somebody\'s stuff. Could fence it.' },
        { chance = 10, item = 'water', count = 1, text = 'A sealed bottle of water. Score.' },
        { chance = 6,  item = 'burger', count = 1, text = 'Half a burger, still wrapped. Sure.' },
    },
    nothing = { 'Nothing but garbage.', 'Smells like death. Nothing in it.', 'Somebody beat you to it.', 'Old pizza boxes. That\'s it.' },
}

-- Vending machines (pay cash). item must exist in ox_inventory.
Config.Vending = {
    soda   = { label = 'Buy a Sprunk',  item = 'sprunk', price = 3, models = { 'prop_vend_soda_01', 'prop_vend_soda_02' } },
    snack  = { label = 'Buy a burger',  item = 'burger', price = 6, models = { 'prop_vend_snak_01', 'prop_vend_snak_01_tu' } },
    water  = { label = 'Buy a water',   item = 'water',  price = 2, models = { 'prop_vend_water_01' } },
    coffee = { label = 'Buy a coffee (warms you up)', item = 'water', price = 4, models = { 'prop_vend_coffe_01' } },
}

-- Water coolers / fountains: a free drink, heals a little.
Config.Drink = { heal = 5, models = { 'prop_watercooler', 'prop_watercooler_dark' } }

-- GYM: work out to get stronger. Strength 0-100, saved per character.
--   punches/melee hit harder (up to +75% at 100), GTA's own strength stat goes up,
--   and the neck/shoulders thicken (the only body-size control GTA's online character has).
Config.Gym = {
    setSeconds = 20,        -- one set
    perSet = 1,             -- strength per set
    max = 100,
    perHour = 20,           -- most strength you can gain per real hour (muscles need rest)
    meleeBonus = 0.75,      -- damage multiplier added at max strength
    -- Outdoor gyms: walk in and press D-pad Right to pick an exercise.
    zones = {
        { label = 'Muscle Beach', center = vector3(-1200.0, -1570.0, 4.6), radius = 22.0 },
    },
    -- Gym equipment anywhere in the city (fitness props). Press D-pad Right next to one.
    equipment = {
        'prop_muscle_bench_01', 'prop_muscle_bench_02', 'prop_muscle_bench_03', 'prop_muscle_bench_04',
        'prop_muscle_bench_05', 'prop_muscle_bench_06', 'prop_weight_bench_02', 'prop_barbell_01', 'prop_barbell_02',
        'prop_barbell_10kg', 'prop_barbell_20kg', 'prop_barbell_30kg', 'prop_barbell_40kg', 'prop_barbell_50kg',
        'prop_barbell_60kg', 'prop_barbell_80kg', 'prop_barbell_100kg', 'prop_weight_squat', 'prop_beach_bars_01',
        'prop_beach_bars_02', 'prop_pris_bars_01',
    },
    exercises = {
        { label = 'Free weights',  scenario = 'WORLD_HUMAN_MUSCLE_FREE_WEIGHTS' },
        { label = 'Push-ups',      scenario = 'WORLD_HUMAN_PUSH_UPS' },
        { label = 'Sit-ups',       scenario = 'WORLD_HUMAN_SIT_UPS' },
        { label = 'Chin-ups',      scenario = 'PROP_HUMAN_MUSCLE_CHIN_UPS', needBar = true },
    },
}
