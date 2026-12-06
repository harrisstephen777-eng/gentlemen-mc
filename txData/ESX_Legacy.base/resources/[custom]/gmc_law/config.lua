Config = {}

-- HOSPITAL: when you go down you wake up at the nearest hospital and get a bill.
Config.Hospitals = {
    { label = 'Pillbox Hill Medical', coords = vector4(298.6, -584.5, 43.26, 70.0) },
    { label = 'Sandy Shores Medical', coords = vector4(1839.6, 3672.9, 34.3, 210.0) },
    { label = 'Paleto Bay Medical',   coords = vector4(-247.8, 6331.5, 32.4, 225.0) },
}
Config.DownSeconds = 20      -- how long you lie there before waking up at the hospital
Config.EmsMaxSeconds = 150   -- (2026-12-06) longest you wait for the ambulance before waking up anyway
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
Config.JailMinutesPerStar = 20     -- real minutes per star (was 2; user asked for 10x), only counts down while you're online
Config.DeathFineMultiplier = 1.0   -- dying while wanted: the fine still applies, no jail
Config.ConfiscateWeapons = true    -- arrested = guns taken

-- JAIL: Bolingbroke Penitentiary yard. Leave the area and you're put back.
Config.Jail = {
    yard = vector4(1691.6, 2565.7, 45.56, 180.0),
    radius = 70.0,
    release = vector4(1846.0, 2585.8, 45.67, 270.0), -- outside the front gate
}

-- REPEAT OFFENDERS: every arrest goes on your record and makes the next sentence longer.
-- Sentence x (1 + perPrior x priors), up to maxMultiplier. A clean stretch wipes the record.
Config.Record = {
    perPrior = 0.5,          -- 2nd arrest x1.5, 3rd x2, 4th x2.5 ...
    maxMultiplier = 4.0,
    cleanAfterDays = 7,      -- real days with no arrest -> record wiped
}

-- CHECK IN (2026-12-05): walk into a hospital and check yourself in at the front desk to get patched up.
-- Pillbox: the lobby interior bob74_ipl opens (its documented point 307.17, -590.81, 43.28), plus the front door.
-- Sandy Shores / Paleto: at the door (the measured hospital spots above).
Config.CheckIn = {
    spots = {
        { label = 'Pillbox Hill Medical', at = vector3(307.17, -590.81, 43.28), radius = 7.0 },
        { label = 'Pillbox Hill Medical', at = vector3(298.6, -584.5, 43.26), radius = 3.0 },
        { label = 'Sandy Shores Medical', at = vector3(1839.6, 3672.9, 34.3), radius = 7.0 },
        { label = 'Paleto Bay Medical',   at = vector3(-247.8, 6331.5, 32.4), radius = 7.0 },
    },
    price = 150,        -- bank first, then cash; if you can't pay they treat you anyway and take what you have
    seconds = 12,       -- how long the treatment takes (screen goes dark)
}

-- BREAKOUTS (2026-12-06): get clear of Bolingbroke and you're out - wanted, and the time you
-- still owed waits for you (plus a penalty) the next time you're arrested.
Config.Escape = { stars = 4, penaltySeconds = 1200 }

-- (2026-12-06) Bolingbroke lockdown hours (keep in step with gmc_prison Config.Life.lockdown): arrive then -> your cell
Config.Lockdown = { from = 20, to = 6 }
