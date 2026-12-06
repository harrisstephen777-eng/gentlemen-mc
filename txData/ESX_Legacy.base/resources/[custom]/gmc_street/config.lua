Config = {}

-- Street rep: every getaway (you had the cops on you and lost them) and every
-- prison term counts. Clubs and gangs hear about it and send somebody to find you.
Config.Score = { getaway = 1, prison = 2 }   -- points each
Config.MinScore = 3                           -- nobody's heard of you before this
Config.ChancePerPoint = 0.03                  -- per check: 3% a point...
Config.MaxChance = 0.45                       -- ...up to this
Config.CheckEveryMinutes = 8                  -- real minutes between checks while you're out and about
Config.CooldownMinutes = 45                   -- after somebody approached you (yes or no)
Config.ReleaseChanceBonus = 2.0               -- walking out of Bolingbroke: twice the chance, and they're at the gate
Config.GetawayGapSeconds = 30                 -- two getaways can't be counted closer than this

-- Who comes looking. Outlaw crews like a wheelman; crews that do time respect a man who did his.
-- weight: how keen they are on someone with a record.
Config.Clubs = {
    { id = 'rust_devils',    weight = 0.75 },
    { id = 'black_vultures', weight = 0.65 },
    { id = 'coyote_kings',   weight = 0.50 },
    { id = 'iron_saints',    weight = 0.35 },
    { id = 'steel_pilgrims', weight = 0.25 },
}
Config.Gangs = {
    { id = 'reapers',  weight = 0.85 },
    { id = 'lobos',    weight = 0.65 },
    { id = 'crowns',   weight = 0.50 },
    { id = 'hermanos', weight = 0.45 },
    { id = 'dukes',    weight = 0.35 },
}
Config.PrisonGangBonus = 0.15   -- each prison term makes the gangs this much keener (x1.15, x1.30 ...)

Config.ClubModels = { `g_m_y_lost_01`, `g_m_y_lost_02`, `g_m_y_lost_03` }
