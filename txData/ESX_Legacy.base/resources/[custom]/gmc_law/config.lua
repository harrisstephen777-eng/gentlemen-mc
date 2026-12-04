Config = {}

-- HOSPITAL: when you go down you wake up at the nearest hospital and get a bill.
Config.Hospitals = {
    { label = 'Pillbox Hill Medical', coords = vector4(298.6, -584.5, 43.26, 70.0) },
    { label = 'Sandy Shores Medical', coords = vector4(1839.6, 3672.9, 34.3, 210.0) },
    { label = 'Paleto Bay Medical',   coords = vector4(-247.8, 6331.5, 32.4, 225.0) },
}
Config.DownSeconds = 20      -- how long you lie there before waking up at the hospital
Config.HospitalBill = 300    -- taken from the bank (only what you can afford)

-- POLICE: GTA's own AI cops chase you when you're wanted.
-- Give up: hold X (hands up) near a cop. Or a cop reaches you and you stop moving.
Config.SurrenderControl = 48 -- Z on keyboard, D-pad Down on controller
Config.SurrenderSeconds = 3
Config.CopSeeRange = 25.0    -- a cop must be this close to accept your surrender
Config.CuffRange = 2.5       -- a cop this close while you stand still = cuffed
Config.CuffSeconds = 4

-- CONSEQUENCES per wanted star
Config.FinePerStar = 500           -- bank
Config.JailMinutesPerStar = 2      -- real minutes, only counts down while you're online
Config.DeathFineMultiplier = 1.0   -- dying while wanted: the fine still applies, no jail
Config.ConfiscateWeapons = true    -- arrested = guns taken

-- JAIL: Bolingbroke Penitentiary yard. Leave the area and you're put back.
Config.Jail = {
    yard = vector4(1691.6, 2565.7, 45.56, 180.0),
    radius = 70.0,
    release = vector4(1846.0, 2585.8, 45.67, 270.0), -- outside the front gate
}
