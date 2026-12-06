Config = {}

-- Ammu-Nation counters: ox_inventory's own Ammunation shop points (data/shops.lua)
Config.Stores = {
    vector3(-662.180, -934.961, 21.829), vector3(810.25, -2157.60, 29.62), vector3(1693.44, 3760.16, 34.71),
    vector3(-330.24, 6083.88, 31.45), vector3(252.63, -50.00, 69.94), vector3(22.56, -1109.89, 29.80),
    vector3(2567.69, 294.38, 108.73), vector3(-1117.58, 2698.61, 18.55), vector3(842.44, -1033.42, 28.19),
}
Config.Range = 4.0

-- (2026-12-06, user: "go to Ammu-Nation and buy everything like in GTA 6")
-- Every gun comes with one magazine's worth of ammo.
Config.Catalog = {
    { cat = 'Pistols', items = {
        { 'WEAPON_PISTOL', 1200, 'ammo-9', 12 }, { 'WEAPON_COMBATPISTOL', 1600, 'ammo-9', 12 }, { 'WEAPON_SNSPISTOL', 750, 'ammo-45', 6 },
        { 'WEAPON_VINTAGEPISTOL', 1400, 'ammo-9', 7 }, { 'WEAPON_HEAVYPISTOL', 2100, 'ammo-45', 18 }, { 'WEAPON_PISTOL50', 2800, 'ammo-50', 9 },
        { 'WEAPON_CERAMICPISTOL', 2000, 'ammo-9', 12 }, { 'WEAPON_REVOLVER', 3200, 'ammo-44', 6 }, { 'WEAPON_DOUBLEACTION', 2600, 'ammo-38', 6 },
        { 'WEAPON_NAVYREVOLVER', 3000, 'ammo-44', 6 }, { 'WEAPON_APPISTOL', 4200, 'ammo-9', 18 }, { 'WEAPON_STUNGUN', 900, nil, 0 },
    } },
    { cat = 'SMGs', items = {
        { 'WEAPON_MICROSMG', 4000, 'ammo-45', 16 }, { 'WEAPON_MINISMG', 4300, 'ammo-9', 20 }, { 'WEAPON_MACHINEPISTOL', 3800, 'ammo-9', 12 },
        { 'WEAPON_SMG', 5500, 'ammo-9', 30 }, { 'WEAPON_COMBATPDW', 6200, 'ammo-9', 30 }, { 'WEAPON_ASSAULTSMG', 7500, 'ammo-rifle', 30 },
        { 'WEAPON_GUSENBERG', 8000, 'ammo-45', 30 },
    } },
    { cat = 'Shotguns', items = {
        { 'WEAPON_SAWNOFFSHOTGUN', 2600, 'ammo-shotgun', 8 }, { 'WEAPON_DBSHOTGUN', 3000, 'ammo-shotgun', 2 }, { 'WEAPON_PUMPSHOTGUN', 3500, 'ammo-shotgun', 8 },
        { 'WEAPON_BULLPUPSHOTGUN', 5000, 'ammo-shotgun', 14 }, { 'WEAPON_HEAVYSHOTGUN', 6500, 'ammo-shotgun', 6 }, { 'WEAPON_ASSAULTSHOTGUN', 8500, 'ammo-shotgun', 8 },
    } },
    { cat = 'Rifles', items = {
        { 'WEAPON_COMPACTRIFLE', 7000, 'ammo-rifle2', 30 }, { 'WEAPON_ASSAULTRIFLE', 8500, 'ammo-rifle2', 30 }, { 'WEAPON_CARBINERIFLE', 9500, 'ammo-rifle', 30 },
        { 'WEAPON_SPECIALCARBINE', 11000, 'ammo-rifle', 30 }, { 'WEAPON_BULLPUPRIFLE', 10500, 'ammo-rifle', 30 }, { 'WEAPON_ADVANCEDRIFLE', 12000, 'ammo-rifle', 30 },
        { 'WEAPON_TACTICALRIFLE', 12500, 'ammo-rifle', 30 }, { 'WEAPON_MILITARYRIFLE', 14000, 'ammo-rifle', 30 },
    } },
    { cat = 'Snipers', items = {
        { 'WEAPON_MUSKET', 4000, 'ammo-musket', 1 }, { 'WEAPON_MARKSMANRIFLE', 15000, 'ammo-sniper', 8 }, { 'WEAPON_SNIPERRIFLE', 18000, 'ammo-sniper', 10 },
        { 'WEAPON_PRECISIONRIFLE', 20000, 'ammo-sniper', 5 }, { 'WEAPON_HEAVYSNIPER', 30000, 'ammo-heavysniper', 6 },
    } },
    { cat = 'Melee', items = {
        { 'WEAPON_KNIFE', 150 }, { 'WEAPON_SWITCHBLADE', 200 }, { 'WEAPON_DAGGER', 250 }, { 'WEAPON_KNUCKLE', 120 }, { 'WEAPON_BAT', 100 },
        { 'WEAPON_CROWBAR', 90 }, { 'WEAPON_HAMMER', 80 }, { 'WEAPON_HATCHET', 300 }, { 'WEAPON_MACHETE', 350 }, { 'WEAPON_BATTLEAXE', 500 },
        { 'WEAPON_NIGHTSTICK', 150 }, { 'WEAPON_FLASHLIGHT', 60 },
    } },
    { cat = 'Throwables', items = {
        { 'WEAPON_MOLOTOV', 300 }, { 'WEAPON_SMOKEGRENADE', 250 }, { 'WEAPON_FLARE', 40 },
    } },
}
-- ammo, per box
Config.Ammo = {
    { 'ammo-9', 'Pistol / SMG 9mm', 24, 60 }, { 'ammo-45', '.45 ACP', 24, 70 }, { 'ammo-38', '.38', 12, 60 }, { 'ammo-44', '.44 Magnum', 12, 90 },
    { 'ammo-50', '.50', 12, 110 }, { 'ammo-shotgun', 'Shotgun shells', 12, 80 }, { 'ammo-rifle', '5.56 rifle', 30, 150 },
    { 'ammo-rifle2', '7.62 rifle', 30, 160 }, { 'ammo-sniper', 'Sniper rounds', 10, 200 }, { 'ammo-heavysniper', '.50 BMG', 6, 300 },
    { 'ammo-musket', 'Musket balls', 10, 50 },
}
Config.Armor = { { label = 'Light vest (50)', amount = 50, price = 700 }, { label = 'Heavy vest (100)', amount = 100, price = 1500 } }
