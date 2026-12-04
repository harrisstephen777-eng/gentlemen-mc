Config = {}

-- The clubs of Los Santos you can be taken into (all original to this server).
-- Nobody is guaranteed a patch: a club invites you when it decides it wants
-- you, and that depends on how much you show up for them (gmc_turf).
-- grim_wardens is the dominant club: it only takes officers of another club.
Config.Clubs = {
    rust_devils    = { name = 'Rust Devils MC',    leader = 'Mama Jo', clubhouse = { x = 722.0,   y = -1072.0, z = 22.2,  w = 180.0 } },
    iron_saints    = { name = 'Iron Saints MC',    leader = 'Rusty',   clubhouse = { x = 127.9,   y = -1298.5, z = 29.2,  w = 210.0 } },
    black_vultures = { name = 'Black Vultures MC', leader = 'Skeeter', clubhouse = { x = -1200.0, y = -1570.0, z = 4.6,   w = 120.0 } },
    steel_pilgrims = { name = 'Steel Pilgrims MC', leader = 'Deacon',  clubhouse = { x = 982.0,   y = -103.5,  z = 74.8,  w = 225.0 } },
    coyote_kings   = { name = 'Coyote Kings MC',   leader = 'Bishop',  clubhouse = { x = -1388.0, y = -586.0,  z = 30.2,  w = 30.0 } },
    grim_wardens   = { name = 'Grim Wardens MC',   leader = 'Big Abe', clubhouse = { x = -455.0,  y = -1705.0, z = 18.8,  w = 90.0 } },
}
Config.ClubName = 'Club' -- fallback label only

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
Config.OfficerRank = 3 -- Road Captain and up are officers

-- The club's own leaders promote you when your rep gets here (rank -> rep).
Config.RankRep = { [1] = 25, [2] = 100, [3] = 250, [4] = 400, [5] = 600 }

-- Earning a patch: a prospect needs this much rep before an officer can
-- promote them to Patched Member (admins can override).
Config.PatchedRank = 2
Config.PatchRepRequired = 100

-- Lowest rank allowed to do each thing.
Config.Permissions = {
    invite = 4, -- Sergeant at Arms and up can bring in hang-arounds
    manage = 5, -- VP and President can promote, demote and remove
}

Config.ClubhouseRadius = 2.0   -- how close to stand to use it
Config.StashMinRank = 2        -- patched members and up
Config.Stash = { slots = 50, maxWeight = 200000 } -- one stash per club: gmc_club_stash_<club id>

-- Map icon for members.
Config.Blip = { sprite = 226, colour = 1, scale = 0.9 }
