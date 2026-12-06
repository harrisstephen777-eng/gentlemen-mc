Config = {}
Config.ActionKey = 51 -- E / A

-- The street gangs of South Los Santos (all original to this server). Each
-- holds a neighborhood. They don't cook or smuggle - they buy their drugs and
-- guns from the motorcycle clubs, and who they buy from decides who they ride for.
-- colour = blip colour of the territory.
Config.Gangs = {
    { id = 'crowns',   name = 'Chamberlain Crowns',  hood = 'Chamberlain Hills', center = vector3(-150.0, -1620.0, 33.0), radius = 120.0, colour = 27,
      models = { `g_m_y_ballaeast_01`, `g_m_y_ballaorig_01`, `g_m_y_ballasout_01` }, boss = 'Lil Pharaoh', likes = { 'coke', 'pistol' } },
    -- 2026-12-05: moved out of Davis (it sat between the Crowns and the Lobos) to Little Seoul; centre measured from the game's zone map
    { id = 'dukes',    name = 'Little Seoul Dukes',  hood = 'Little Seoul',      center = vector3(-649.0, -839.0, 40.0),  radius = 120.0, colour = 25,
      models = { `g_m_y_famca_01`, `g_m_y_famdnf_01`, `g_m_y_famfor_01` }, boss = 'Big Moe', likes = { 'weed', 'pistol' } },
    { id = 'lobos',    name = 'Rancho Lobos',        hood = 'Rancho',            center = vector3(480.0, -2050.0, 30.0),  radius = 120.0, colour = 5, -- moved south 2026-12-05 (was 130 m from the Iron Saints); measured: RANCHO
      models = { `g_m_y_mexgoon_01`, `g_m_y_mexgoon_02`, `g_m_y_mexgoon_03` }, boss = 'Chuy', likes = { 'meth', 'smg' } },
    -- 2026-12-06 (user: "gang territory should be somewhere they can make money and live"): out of the
    -- Cypress Flats warehouses into Strawberry - houses, corner stores, the strip. Centre = the game's zone map (STRAW)
    { id = 'reapers',  name = 'Strawberry Reapers',  hood = 'Strawberry',        center = vector3(44.0, -1328.0, 29.3),   radius = 120.0, colour = 1,
      models = { `g_m_y_salvagoon_01`, `g_m_y_salvagoon_02`, `g_m_y_salvagoon_03` }, boss = 'Ghost', likes = { 'meth', 'smg' } },
    { id = 'hermanos', name = 'El Burro Hermanos',   hood = 'El Burro Heights',  center = vector3(1340.0, -1640.0, 52.0), radius = 120.0, colour = 47,
      models = { `g_m_y_azteca_01`, `g_m_m_mexboss_02`, `g_m_y_mexgoon_02` }, boss = 'Tío Rafa', likes = { 'coke', 'weed' } },
}

-- Loyalty between a gang and a club runs -100 .. 100.
Config.Loyalty = {
    ally = 60, enemy = -30,          -- at/above ally they ride with that club; at/below enemy they shoot on sight
    delivered = 8, late = -10,       -- a request you filled / let expire
    killed = -12,                    -- you shot one of theirs
    npcWin = 5, npcFail = -8,        -- how the other clubs' deals go (random)
}

-- Gang orders: they ask a club for product, with a deadline.
Config.Requests = {
    chancePerDay = 0.45,             -- per gang per game day, for your club
    npcChancePerDay = 0.6,           -- per gang per game day, to one of the other clubs
    maxOpen = 3,
    deadlineHours = { 6, 48 },       -- game hours, random per order
    rushHours = 12, rushBonus = 0.25, -- an order due within rushHours pays this much more
    memberBonus = 0.15,              -- your own gang pays you this much more
    drugQty = { 10, 30 }, gunQty = { 2, 6 },
    premium = 1.10,                  -- they pay club prices plus this
    loyaltyBonus = 0.003,            -- +0.3% per point of loyalty above 0
}

Config.Hangers = 6                   -- gang members hanging around each territory near you

-- Gangs recruit people they've done business with. Personal standing with a gang (separate from your club's loyalty).
Config.Recruit = {
    need = 20, chancePerDay = 0.35,  -- standing needed before a gang might ask you in
    perOrder = 10, perRush = 15,     -- standing for an order you brought them (rush order)
    killed = -15, quit = -20,        -- you shot one of theirs / you left them
}

-- How violent each club is (0..1): how likely they are to kill you at a sit-down when you choose
-- the gang over the patch, and how often they send people after you once you're their enemy.
Config.Violence = {
    rust_devils = 0.75, iron_saints = 0.35, black_vultures = 0.65,
    steel_pilgrims = 0.25, coyote_kings = 0.50, grim_wardens = 0.90,
}
-- The gangs too. And the more violent a crew is, the harder it is for them to recruit anywhere:
-- every would-be recruit has a (violence x RecruitFear) chance of saying no on top of everything else.
Config.GangViolence = { crowns = 0.50, dukes = 0.35, lobos = 0.65, reapers = 0.85, hermanos = 0.45 }
Config.RecruitFear = 0.6
-- Crews this violent or worse don't care who's watching: they'll shoot with police around, even at the
-- prison gate when they're recruiting there. Calmer crews hold off while the law is close.
Config.Reckless = 0.6
Config.LawNear = 70.0
Config.Meeting = {
    hours = 12,                      -- game hours to show up at the clubhouse when your club summons you
    standingLoss = 60,               -- standing with the club you walk away from
    hitPerDay = 0.45,                -- x violence: chance per game day they send a crew after you
    bikers = { `g_m_y_lost_01`, `g_m_y_lost_02`, `g_m_y_lost_03` },
}

-- Once a club or a gang wants you dead, there's no peace: the only way out is to kill every
-- last member. Then somebody starts recruiting to rebuild it. Kill the recruiter and every
-- recruit before they reach `rebuildAt` and it's finished for good. If they reach it, the new
-- crew takes up the old one's mission - killing you.
Config.Feud = {
    gangMarkAt = -40,                -- your standing with a gang this low: they want you dead
    gangViolence = 0.6,              -- how often a gang that wants you dead sends people
    gangSize = { 18, 30 },           -- members per gang (clubs' sizes come from gmc_turf)
    onScene = 8,                     -- most of them on their feet at once (more keep coming)
    rebuildAt = 10,                  -- recruits needed to bring it back
    recruitEveryHours = 3,           -- every this many game hours the recruiter tries the street...
    streetChance = 0.25,             -- ...and usually gets nowhere: people want to stay respectable
    jailRecruits = { 1, 3 },         -- what a recruiter picks up at the Bolingbroke gate each morning
    stepUpHours = 24,                -- recruiter dead but recruits left: one of them steps up after this
    leaders = { 'Knuckles', 'Smoke', 'Lefty', 'Junior', 'Dutch', 'Bones', 'Preacher', 'Ace', 'Tank', 'Shadow', 'Rook', 'Cutter' },
}

-- Bolingbroke lets people out every morning. Nobody's waiting for most of them - so that's
-- where every club and gang (and you) finds recruits.
Config.Jail = {
    gate = vector3(1846.0, 2585.8, 45.67), hour = 9, hours = 3,   -- released at 9 AM, hang around 3 game hours
    count = { 5, 9 },
    gangGrowth = { 0, 2 }, gangMax = 35,
    models = { `a_m_y_methhead_01`, `a_m_m_salton_01`, `a_m_y_stwhi_01`, `a_m_m_eastsa_02`, `a_m_y_soucent_02`, `a_m_m_skidrow_01`, `a_m_y_salton_01`, `a_m_m_tramp_01` },
}

-- A club or gang that wants you dead pays (or asks permission from) whoever's turf you're on,
-- and sneaks people in to get you. They walk up like anybody else - until they don't.
Config.Sneak = {
    checkSec = 60,                   -- how often they check where you are (real seconds)
    chance = 0.15,                   -- each check while you're at another club's clubhouse or a gang's hood
    cooldownMin = 20,                -- real minutes between tries
    near = 90.0,                     -- how close to a clubhouse counts as "being there"
    spring = 7.0,                    -- they pull their guns this close (or when you aim at one)
}

-- TERRITORY (2026-12-05, blocks): the city is cut into blocks (Turf.cell metres square).
-- Every crew starts with the blocks right around its home (one block each way) and grows
-- a block at a time, at random - wild crews grow faster and want more. A block belongs to
-- one crew only, so territories never overlap.
-- Take blocks yourself:
--   * sell product on a block and get away clean (no cops on you, not robbed, still breathing
--     cleanSeconds later). Enough clean sales there and the block is yours.
--   * wipe out a crew: every block it held becomes yours.
-- A crew's home block only falls when the crew does.
Config.Turf = {
    cell = 80.0,                     -- one block, in metres
    maxReach = 420.0,                -- (2026-12-06) a crew's blocks stay this close to home (clubhouse / hood)
    startRadius = 1,                 -- blocks each way from home at the start (1 = 3x3)
    growEveryMin = 6,                -- every this many real minutes each crew may grow
    growBase = 0.10, growViolence = 0.45, -- chance to grow = base + violence x this
    cellsBase = 12, cellsViolence = 40,   -- most blocks a crew wants = base + violence x this
    raidViolence = 0.7,              -- crews this wild sometimes take a block off a neighbor
    raidChance = 0.15,
    claimOpen = 6,                   -- clean units sold on a block nobody holds to take it
    claimHeld = 15,                  -- ...or on somebody else's block
    cleanSeconds = 120,
    decayEveryMin = 20, decay = 0.85, -- unfinished pushes fade
    -- selling product on somebody else's ground: chance they find out, and come for you
    foreign = 0.45, enemy = 0.8, neutral = 0.10,
    repLoss = 4,
    delay = { 20, 50 },
    crew = { 3, 4 },
    -- the more ground a gang holds, the more people it can carry
    capBase = 20, capPerCell = 1.5,
    hangersBase = 4, hangersPerCells = 4, hangersMax = 12, -- +1 on the corner per this many blocks
    -- the city is hard on crews that won't fight back: every growEveryMin each crew may take a hit
    -- (chance = threatChance x (1 - violence)): members gone and, often, a block lost to a wilder neighbor.
    -- They hang on by a thread: never knocked below threatFloor this way.
    threatChance = 0.35, threatLoss = { 1, 3 }, threatBlock = 0.6, threatFloor = 6,
    -- THE DOMINANT CLUB (whoever holds the Compound) won't let anybody get as big as it is.
    -- When a crew reaches domWatch x its numbers it recruits to stay ahead (domLead more than
    -- the biggest rival) and goes after the rival: members cut, a block taken - and if the
    -- rival is YOUR crew, it may send people for you.
    domWatch = 0.75, domLead = { 5, 12 }, domRecruit = { 2, 5 },
    domHit = 0.5, domHitLoss = { 2, 5 }, domHitPlayer = 0.3,
    -- A GANG WITH NO BOSS (2026-12-05): kill the boss and it takes 3 game days to settle on a new one.
    -- Meanwhile it's at its weakest: people scatter, it can't recruit or send anybody after you,
    -- its blocks are as easy to take as open ground, each kill hurts it double, and its corner
    -- crew is thin and goes down from a punch or a bullet.
    leaderlessDays = 3, leaderlessScatter = 0.25, leaderlessDrift = { 1, 2 }, leaderlessBlock = 0.4,
}

-- BLACK MARKET on the corner: a gang's boss sells to anyone they're not at war with.
-- Dearer than the Compound, but no license and no questions.
Config.Corner = {
    markup = 1.6,                    -- x the Compound's price for product
    guns = {
        { label = 'Pistol (no serial)', weapon = 'WEAPON_PISTOL', price = 3000 },
        { label = 'Sawed-off shotgun (no serial)', weapon = 'WEAPON_SAWNOFFSHOTGUN', price = 4500 },
        { label = 'Micro SMG (no serial)', weapon = 'WEAPON_MICROSMG', price = 7500, gangs = { lobos = true, reapers = true } },
    },
    drugs = { 'weed', 'meth', 'coke' },
    lots = { 1, 5, 10 },
}

-- CLASHES (2026-12-06): crews don't just take blocks off each other in the background any
-- more. Everybody hears about it BEFORE it happens, the side being hit calls its allies,
-- and the fight really happens on the block. No club, or nobody's ally? Help either side
-- and they remember it.
Config.Clash = {
    warn = 180,          -- seconds of warning before it kicks off
    lasts = 240,         -- seconds the fight goes on
    perSide = 5,         -- fighters on each side at a time (while you're there)
    maxSpawn = 12,       -- most fighters each side brings in total
    range = 220.0,       -- the fight shows up when you're this close
    favorPerKill = 3, favorWin = 5, favorMax = 20,   -- standing you earn with the side you helped
}

-- GANG RANKS AND BOSSES (2026-12-06, user: "Players should be able to climb the ranks in the
-- gangs and become boss... recruit members to take over the gang mutiny style").
-- Your rank in your set comes from your standing with them (0-100).
Config.GangRanks = {
    { rep = 0,  title = 'Youngin' },
    { rep = 20, title = 'Soldier' },
    { rep = 40, title = 'Hitter' },      -- can start turning people for a mutiny
    { rep = 65, title = 'Lieutenant' },  -- can step up when the gang has no boss
    { rep = 85, title = 'Right hand' },
}
Config.Mutiny = {
    minRank = 3, stepUpRank = 4,       -- index into GangRanks
    turnEvery = 45,                     -- real seconds between tries
    turnChance = 0.35,                  -- + rep / 200
    exposeChance = 0.12,                -- the boss hears about it: -20 standing, start over
    playerBacker = 3,                   -- a real player backing you counts as this many soldiers
    bossCutPerMember = 40,              -- dirty money a day for the boss, per member
}
