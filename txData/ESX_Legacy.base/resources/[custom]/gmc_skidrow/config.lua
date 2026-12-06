Config = {}

-- SKID ROW (2026-12-06): a homeless community in Mission Row (the game's own zone code is
-- SKID; box measured with gmczones: x 200..500, y -1140..-880, centre 367 -1020).
-- The camp and the shelter door are NOT hand-placed: the first time the player comes near,
-- the client measures an open, flat lot off the road (raycasts) in the south part of the
-- zone, away from the police station, and the nearest building wall next to it for the
-- shelter door. The result is saved (gmc_settings 'skidrow') and used from then on.
Config.Zone = { code = 'SKID', centre = vector3(367.0, -1020.0, 29.3), search = { x1 = 210.0, x2 = 490.0, y1 = -1135.0, y2 = -1050.0 } }

-- The shelter's dorm: the low-end apartment interior (same measured spot gmc_property uses),
-- in its own routing bucket so it's never somebody's home.
Config.Dorm = { enter = vector4(261.46, -998.82, -99.0, 0.0), bucket = 7700 }

Config.Rest = { seconds = 20, heal = true }
Config.FightEvery = { 120, 300 }      -- seconds between fights in the shelter
Config.CampEventEvery = { 60, 150 }   -- seconds between trouble in the camp
Config.CampPeople = 12

Config.Tramps = { `a_m_m_tramp_01`, `a_m_o_tramp_01`, `a_m_m_trampbeac_01`, `a_f_m_trampbeac_01`, `a_f_m_tramp_01`, `a_m_o_soucent_02`, `a_m_m_hillbilly_01` }
Config.Staff = `s_m_m_security_01`
