Config = {}

-- Each business: opening hours (game clock, 24h) and where it is.
-- open == close means open all day. close < open means it closes after midnight.
-- You count as "inside" when you're in a building interior within `radius`
-- meters of one of its spots, so no door coordinates are needed.
Config.Businesses = {
    {
        label = 'The Patch Maker', open = 6, close = 20, radius = 12.0,
        spots = { vector3(322.1, 180.5, 103.6) },
    },
    {
        label = 'Ammu-Nation', open = 8, close = 20, radius = 18.0,
        spots = {
            vector3(-662.18, -934.96, 21.83), vector3(810.25, -2157.60, 29.62), vector3(1693.44, 3760.16, 34.71),
            vector3(-330.24, 6083.88, 31.45), vector3(252.63, -50.00, 69.94), vector3(22.56, -1109.89, 29.80),
            vector3(2567.69, 294.38, 108.73), vector3(-1117.58, 2698.61, 18.55), vector3(842.44, -1033.42, 28.19),
        },
    },
    {
        label = 'Rob\'s Liquor', open = 6, close = 2, radius = 12.0,
        spots = {
            vector3(1135.81, -982.28, 46.42), vector3(-1222.92, -906.98, 12.33), vector3(-1487.55, -379.11, 40.16),
            vector3(-2968.24, 390.91, 15.04), vector3(1166.02, 2708.93, 38.16), vector3(1392.56, 3604.68, 34.98),
            vector3(-1393.41, -606.62, 30.32),
        },
    },
    {
        label = 'YouTool', open = 6, close = 20, radius = 25.0,
        spots = { vector3(2748.0, 3473.0, 55.67), vector3(342.99, -1298.26, 32.51) },
    },
    -- 24/7 stores are open all day, so they are not listed.
}
