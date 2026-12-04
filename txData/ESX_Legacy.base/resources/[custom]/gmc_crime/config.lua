Config = {}

Config.ActionKey = 51 -- E on keyboard, D-pad Right on controller
Config.DirtyItem = 'black_money' -- the night fence cleans it into your bank

-- LAUNDERING at the fence (night only): he keeps a cut, the rest goes to your bank.
Config.Launder = { seconds = 45, cutPercent = 15 }

-- STORE HOLDUPS: gun out, walk up to the register, press G.
Config.Stores = {
    vector3(24.5, -1345.6, 29.5), vector3(-47.4, -1758.7, 29.4), vector3(-706.1, -914.5, 19.2),
    vector3(1134.2, -982.5, 46.4), vector3(-1222.0, -908.3, 12.3), vector3(-1486.3, -377.9, 40.2),
    vector3(372.6, 326.4, 103.6), vector3(1164.8, -322.6, 69.2), vector3(-1820.5, 794.3, 138.1),
    vector3(1959.9, 3740.0, 32.3), vector3(1697.9, 4922.9, 42.1), vector3(1728.8, 6416.7, 35.0),
}
Config.StoreHoldup = { seconds = 25, min = 600, max = 1400, wanted = 2, cooldownMin = 20 }

-- CAR BREAK-INS: lockpick a parked, empty car, grab what's inside (and the car is open).
Config.BreakIn = { seconds = 8, breakChance = 25, alarmChance = 35, minGoods = 1, maxGoods = 3, cooldownSec = 30 }

-- FENCE: only out after dark (20:00 - 05:00). Pays dirty money.
Config.Fence = {
    model = `g_m_m_chicold_01`, coords = vector4(1240.3, -3172.4, 7.1, 270.0),
    prices = { stolen_goods = 120, jewels = 350 },
}

-- DRUG RUNS: pick up a package, deliver it across town before the clock runs out. Night only.
Config.DrugRun = {
    model = `g_m_y_salvagoon_01`, coords = vector4(-1153.0, -1426.0, 4.95, 35.0),
    minDist = 900.0, maxDist = 1800.0, secondsPerKm = 150, pay = 2500, cooldownMin = 10,
    wantedChance = 30, -- % chance a cop spots the handoff
}

-- FLEECA VAULT (Legion Square branch). Gun out, drill the vault, grab the cash.
Config.Fleeca = {
    vault = vector3(146.9, -1046.1, 29.37),
    drillSeconds = 60, min = 15000, max = 25000, wanted = 4, cooldownMin = 60,
}

-- VANGELICO JEWELRY (Rockford Hills). Gun out, smash the cases.
Config.Jewelry = {
    entrance = vector3(-630.0, -236.5, 38.0),
    cases = {
        vector3(-626.83, -235.35, 38.05), vector3(-625.81, -234.70, 38.05), vector3(-626.95, -233.14, 38.05),
        vector3(-628.00, -233.86, 38.05), vector3(-625.70, -237.80, 38.05), vector3(-626.70, -238.58, 38.05),
        vector3(-624.55, -231.06, 38.05), vector3(-623.13, -232.94, 38.05), vector3(-620.29, -234.44, 38.05),
        vector3(-619.15, -233.66, 38.05), vector3(-617.63, -230.58, 38.05), vector3(-620.95, -228.60, 38.05),
    },
    smashSeconds = 5, minJewels = 1, maxJewels = 3, wanted = 3, cooldownMin = 45,
}
