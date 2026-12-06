Config = {}

-- Courts and their rims. Only MEASURED spots (2026-12-06, runtime raycasts on the court:
-- backboard faces + their normals, board bottom between 75.30 and 75.45, rim 0.40 m out
-- from the board face at board bottom + 0.15).
Config.Courts = {
    {
        label = 'Vinewood court',
        centre = vector3(67.0, 51.4, 72.52), radius = 15.0,
        hoops = {
            vector3(70.13, 59.96, 75.55), -- north end (board face 70.27 60.34, faces -0.35 -0.94)
            vector3(63.93, 42.90, 75.55), -- south end (board face 63.79 42.52, faces 0.35 0.94)
        },
    },
}

Config.ThreePoint = 6.0   -- metres from the rim
Config.MaxShot = 11.0     -- can't shoot from further than this
