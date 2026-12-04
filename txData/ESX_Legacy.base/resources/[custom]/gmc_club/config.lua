Config = {}

Config.ClubName = 'Gentlemen MC'

-- Ladder every member climbs. Rank numbers are what's stored in the
-- database, so add new ranks at the end rather than renumbering.
Config.Ranks = {
    [0] = { label = 'Hang-around' },
    [1] = { label = 'Prospect' },
    [2] = { label = 'Patched Member' },
    [3] = { label = 'Road Captain' },
    [4] = { label = 'Sergeant at Arms' },
    [5] = { label = 'Vice President' },
    [6] = { label = 'President' },
}
Config.MaxRank = 6

-- Earning a patch: a prospect needs this much rep before an officer can
-- promote them to Patched Member (admins can override).
Config.PatchedRank = 2
Config.PatchRepRequired = 100

-- Lowest rank allowed to do each thing.
Config.Permissions = {
    invite = 4, -- Sergeant at Arms and up can bring in hang-arounds
    manage = 5, -- VP and President can promote, demote and remove
}

-- The clubhouse location is NOT hard-coded: stand where you want it in
-- game and run /gmcsetclubhouse (admin). It's saved in the database.
-- Used until an admin sets one with /gmcsetclubhouse: the clubhouse in East Vinewood.
Config.DefaultClubhouse = { x = 982.0, y = -103.5, z = 74.8, w = 225.0 }
Config.ClubhouseRadius = 2.0   -- how close to stand to use it
Config.StashMinRank = 2        -- patched members and up
Config.Stash = {
    id = 'gmc_club_stash',
    label = 'Clubhouse Stash',
    slots = 50,
    maxWeight = 200000,
}

-- Map icon for members. 226 should be the motorbike icon - if it shows
-- as something else in game, change the number here.
Config.Blip = { sprite = 226, colour = 1, scale = 0.9 }
