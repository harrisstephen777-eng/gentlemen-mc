# Gentlemen-MC — FiveM Roleplay Server: What's Built (handoff summary)

Updated 2026-12-04. Written so another developer or AI assistant can pick up the work.

## 1. The project in one paragraph

A single-player-first **FiveM (GTA V) roleplay server** built on **ESX Legacy**, telling an
**outlaw motorcycle club (MC / 1%-er) story**. You arrive in Los Santos with nothing, see the
**Patch Maker** (tattoo/patch shop), either prospect for one of **five motorcycle clubs** or start
your **own club**, get a bike, and work your way up. Around that core there's a living city:
a shared game clock with opening hours, cabs, legal jobs, crime, police/jail/hospital,
property, tattoos, and street NPCs you can talk to. Every original club and character is
made up for this server. Cartels were removed for now.

**Hard rule: the player uses an Xbox controller only.** No mouse menus. Every menu is a
D-pad menu, and every prompt shows controller buttons.

## 2. Stack and where things live

| Item | Value |
|---|---|
| Framework | ESX Legacy 1.14.0 (`es_extended`), OneSync on, max 48 players |
| Libraries | `ox_lib` (callbacks, notify), `ox_inventory`, `oxmysql` |
| Database | MariaDB 12.3, database `es_extended`, local root user |
| Game build | `sv_enforceGameBuild 3258` (matches the b3258 exe FiveM runs) |
| Voice / phone | `pma-voice`, `npwd` smartphone (mouse-only, so a controller phone menu replaces it day to day) |
| Server folder | `C:\fivem-server` |
| Resources | `C:\fivem-server\txData\ESX_Legacy.base\resources\` and custom code in `[custom]\` |
| Config | `C:\fivem-server\txData\ESX_Legacy.base\server.cfg` (ensures `[core]`, then `[custom]` last) |
| Start | `C:\fivem-server\start-gentlemen-mc.bat` (starts MariaDB + FXServer, logs to `server-live.log`) |
| Join | open `fivem://connect/127.0.0.1:30120` (via Explorer, not directly) |
| Turned off | `C:\fivem-server\disabled-resources\` → `syndicates`, `cartel_laundering` (old cartel stuff, kept but not loaded) |

**Live editing:** rcon is enabled (password is in `server.cfg`; keep it there and don't paste it
anywhere). Over rcon, `restart <resource>` hot-reloads one script without kicking the
player. Client logs: `%LOCALAPPDATA%\FiveM\FiveM.app\logs\CitizenFX_log_*.log`.
Most scripts print `[resource_name] ...` lines there for debugging.

## 3. Controller conventions (follow these in new code)

- **Interact:** control 51 = **D-pad Right** (E on keyboard). Some prompts are written as "[G]",
  and `GMC.buttonText` converts them to the controller button.
- **Menus:** never call ox_lib's NUI menus directly. `gmc_basics/util.lua` overrides
  `lib.registerContext`, `lib.showContext`, `lib.alertDialog` and `lib.inputDialog` with native
  D-pad menus. Use **`GMC.choose(title, {{label, value, description}}, desc)`** for a pick list.
- **Main menu:** D-pad Up. It holds the Phone submenu (call or cancel a cab, clock, bank/cash,
  smartphone).
- **"Browsers"** (vests, tattoos, clothing): D-pad Left/Right = next, LB/RB = jump 10,
  X = next color, A = choose/buy, B = back/cancel. Text is drawn on screen.
- **Shared helpers** (`@gmc_basics/util.lua`):
  - `GMC.notify`, `GMC.prompt`, `GMC.blip`, `GMC.removeBlip`
  - `GMC.loadModel`, `GMC.groundZ`, `GMC.roadNode`, `GMC.randomRoadSpot`, `GMC.spawnVehicleOnRoad`
  - `GMC.gameTime()` (the shared clock), `GMC.isMenuOpen`, `GMC.KEY`
- **Shops are open 06:00–20:00 game time** unless configured otherwise.

## 4. Custom resources (`resources/[custom]/`)

### gmc_basics — shared foundation
- Controller menu system and the ox_lib menu overrides.
- Main menu (D-pad Up), ATMs (withdraw/deposit), and license granting.
- Every other resource loads `util.lua`.

### gmc_time — one clock for everyone
- `GlobalState.gmcTime = {day, hour, minute}` (day 0 = Sunday).
- Drives shop hours, party nights and the fence. `/time` shows it.

### gmc_story — the main storyline
- **Order of play:**
  1. **Patch Maker first.** With no vest and no own club, the map routes you to him. The intro
     says to call a cab if you have no ride.
  2. **Get a bike** (Mission 0). Buy from **Earl's Used Bikes**, or steal one.
     - Earl stands at the used-car lot in **Strawberry** (flags, "Albany" sign; `-46, -1690`).
     - He sells 3 bikes: Western Bagger $7,500, LCC Hexer $11,000, Western Daemon $14,500.
     - Then **register** it, either legally at City Hall ($150, needs the bill of sale) or at
       the Paint & Spray in La Mesa ($500, new paint and plates, no questions).
  3. **Visit the five clubs** (Arc 1, any order). You need a bike and the blank vest. Each
     club's leader is only at the clubhouse on that club's **party night (20:00–04:00)**:

     | Club | Party night | Location | Leader | Outcome |
     |---|---|---|---|---|
     | Rust Devils MC | Tuesday | La Mesa | Mama Jo | Declines: they rob other riders |
     | Iron Saints MC | Thursday | Strawberry | Rusty | Rejects walk-ins |
     | Black Vultures MC | Friday | Vespucci Beach | Skeeter | Declines: they prey on locals |
     | Gentlemen MC | Saturday | East Vinewood | Deacon | **Takes you in** (`Config.JoinClubId`) |
     | Coyote Kings MC | Sunday | Del Perro | Bishop | Full, points you to the Gentlemen |

  4. **Mission 2 "The Test Ride"** (from Deacon). Pick up Deacon's bike in Burton and bring
     it back undamaged within 8 minutes. Reward: +10 rep, $250.
- **Map:** all 5 clubhouses always show (biker clubhouse icon 492). Visited clubs turn a
  different color.
- **Data:** progress is stored in the `gmc_story` table (`identifier`, `mission`), with keys
  `a0_bike_registered`, `a1_blank_vest`, `a1_club_<id>`, `a1_m1_done`, `m2_test_ride`.
- **Exports:** `GiveBlankVest(src)` (server), `Clubhouses()` (client).
  Client event: `gmc_story:refresh`.
- **Commands:** `/bike` marks your bike.

### gmc_myclub — the Patch Maker and your own club
- **The Patch Maker:**
  - Model `u_m_y_tattoo_01`, at the **Blazing Tattoo** shop on Vinewood Blvd (`322.1, 180.5, 103.6`).
  - Open 06:00–20:00.
  - Never frozen. He alternates walking around the shop with working: smoking, clipboard,
    phone, coffee.
  - He greets you when you come in.
- **His menu:**
  - **Join a club.** He asks "are you sure?", then gives the blank vest. Every male character
    automatically gets the checked starter outfit (`Config.StarterOutfit`):
    - open black vest: torso 160
    - black crew-neck tee: undershirt 0, color 2
    - full arms: arms 15
    - nothing at the neck

    Female characters get a pick-it-yourself fitting (vest → shirt → arms), because their
    outfit hasn't been checked yet.
  - **Start my own club** ($5,000). Pick a name, one of 12 original center patches, and a color.
  - **Get a tattoo** (opens gmc_tattoo).
  - **Fix my vest and shirt.**
  - Presidents of their own club get **Refit vest** and the tattoo option.
- **Foot traffic in the shop:**
  - People walk in from down the street, where you can't see them spawn. Up to 4 customers
    at once, sometimes in pairs of friends.
  - Browsers look at the flash on the walls, text, take photos, chat with friends and glance
    at you.
  - Some customers get tattooed: the Patch Maker goes over and works on them for 40–70
    seconds. They admire the work, thank him and walk off.
  - Passers-by walk past outside, and some stop at the window.
  - Pulling a gun, aiming or hitting someone makes everyone flee.
  - **Interrupting:** talk to him mid-tattoo and he says "Don't move, I'll be right back."
    The customer waits impatiently, and he resumes when you're done.
  - Settings: `Config.Customers`.
- **Clothing stores** (14 standard GTA store locations, shirt icon on the map):
  - Prospects who already have the blank vest can buy a **different blank vest** for $250.
  - 6 vests with colors (X). Same black tee and arms underneath.
  - Settings: `Config.VestShop`. The store coordinates are standard ones that haven't been
    walked to in game yet.
- **Your own club:**
  - Recruit NPCs off the street.
  - NPCs approach you asking to join.
  - Members ride with you as an escort (max 3).
  - `/myclub`.
- **Exports:** `PatchMakerCoords()`.
- **Console-only debug commands:**
  - `gmcoutfit key=value …` (sets clothing on every player)
  - `gmcmirror <sec>` (front camera)
  - `gmccam x y z heading sec` (looks at a map spot)

  They only work from the server console or rcon, and can be removed later.

### gmc_tattoo — tattoos (sold by the Patch Maker)
- Three sets:
  - Biker (`mpbiker_overlays`)
  - Classic (`multiplayer_overlays`)
  - Beach (`mpbeach_overlays`)
- Designs the game build doesn't have are filtered out.
- **Browsing:** you preview each tattoo on your character (shirt off for male characters).
  It's $350 each. Laser removal of all tattoos is $500.
- Saved in the `gmc_tattoos` table and re-applied on load, respawn and model change.
- **Export:** `OpenShop()`.

### gmc_taxi — cabs
- **Calling:** Phone → Call a cab, or `/cab`.
- **Destinations:**
  - your map waypoint
  - the Patch Maker
  - the 5 clubhouses
  - Legion Square, Earl's, City Hall, Paint & Spray, Pillbox
- Places within 150 m show as "(you are here)" and aren't driven to.
- **Fare:** $25 base + $30 per km, computed on the server, paid from cash and then bank.
- **Arrival:** the cab drives to you. If it takes longer than about 12 seconds, it shows up
  around the corner.
- **Getting in:** press **Y** (F on keyboard) or D-pad Right, and you take a back seat.
- **The ride:**
  - It drives to the destination, picks the curb spot when close, brakes and sets the
    handbrake.
  - You pay, step out, and the cab drives off.
- **D-pad Right during the ride skips it:** the screen fades and you arrive.
- **Exports:** `CallCab`, `CancelCab`, `HasCab`.

### gmc_hours — closed means closed
- Listed businesses have opening hours. If you walk into one while it's closed, the screen
  fades and you're put back outside with "Closed. Opens at …".
- Hours:
  - Patch Maker: 6–20
  - Ammu-Nation: 8–20
  - Rob's Liquor: 6–2
  - YouTool: 6–20
  - 24/7 stores aren't listed, so they're always open.
- **Export:** `IsOpen(label)`.

### gmc_club — club ranks and clubhouse
- **Ranks:** Hang-around → Prospect → Patched Member → Road Captain → Sergeant at Arms →
  Vice President → President.
- Rep system: 100 rep is needed to be patched.
- **Clubhouse:** set with `/gmcsetclubhouse` (admin). The default is East Vinewood
  (`982, -103.5, 74.8`).
- Club stash for patched members and up. `/club` shows your standing.

### gmc_crime — the outlaw side
- **Store holdups:** gun out at the register; 2 wanted stars.
- **Car break-ins:** lockpick a parked car.
- **The fence** (night only, 20:00–05:00):
  - Sells stolen goods.
  - **Launders dirty money** (`black_money`): 45 seconds, 15% cut, the rest to your bank.
- **Drug runs** (night only).
- **Fleeca vault heist** (Legion Square) and **Vangelico jewelry heist** (Rockford Hills).

### gmc_jobs — legal work
- Job Center at City Hall.
- Jobs: delivery, trucking, garbage, tow truck, roadside mechanic, fishing (Del Perro Pier).
- `/quitjob`.

### gmc_law — police and consequences
- GTA's AI cops chase you.
- **Surrender:** hold D-pad Down near a cop, or get cuffed if you stand still.
- Per wanted star: $500 fine and 2 real minutes of jail at Bolingbroke. Arrest takes your guns.
- **Going down:** you wake up at the nearest hospital (Pillbox, Sandy, Paleto) with a $300 bill.

### gmc_property — vehicles and homes
- **Garages:** park or take out with D-pad Right (Legion Square, plus others).
- **Impound lot:** $150 fee.
- **Houses:** 4 apartments, $20k–$28k, with a stash and garage each, using a shared
  instanced interior. Max 1 house per player.
- **Clubhouse garage** for members.

### gmc_world — talk to anyone
- Walk up to any street NPC to chat, ask directions (a list of key places), give money, rob,
  scare them off, or recruit them into your own club.

### gmc_safespawn
- Rescues players who spawn off the map or fall through the world.

### _debug
- Temporary client-to-server debug relay. Remove when no longer needed.

## 5. Database tables added by custom code
- `gmc_story`
- `gmc_myclubs` (with a `patch` column), `gmc_myclub_members`
- `gmc_members`
- `gmc_settings` (clubhouse location etc.)
- `gmc_houses`
- `gmc_jail`
- `gmc_tattoos`
- Clothing is saved in ESX's `users.skin` (skinchanger keys: `torso_1/2`, `tshirt_1/2`,
  `arms/arms_2`, `chain_1/2`, …).

## 6. Known issues and open items
- **Not yet checked in game:**
  - female vest outfit
  - clothing-store coordinates
  - clubhouse spots for the 5 clubs (best-known coordinates; ground height found at runtime)
  - shop-customer spots inside the tattoo parlor (`Config.Customers`)
  - whether gmc_hours detects the interior of every business
- **The NPWD smartphone needs a mouse.** The controller Phone submenu covers cabs, clock and money.
- **Crashes:**
  - One game crash (access violation) happened about 20 seconds after an NPC used
    `TaskWanderInArea`. That task was removed from the Patch Maker as a precaution; the cause
    isn't proven.
  - One crash was a GPU driver hang (`DXGI_ERROR_DEVICE_HUNG`) after sitting on character
    select for about 2 hours. That's not a script problem.
- **Recent fix:** Earl was wrongly placed in the Legion Square parking lot; he's now at the
  Strawberry used-car lot.

## 7. Ideas / next steps (not built yet)
- Gentlemen MC story after the Test Ride: prospect missions, earning the patch, club
  business and rival-club conflict.
- Club cut / patch visuals for patched members (a vest with the club patch).
- Checked female starter outfit.
- Party-night atmosphere at each clubhouse: more crowd, music, bikes.
- Bring the cartels back later as a separate storyline (the files are in `disabled-resources`).

## 8. Working rules for whoever continues
- **Controller only:** no mouse/NUI menus; use the `GMC.*` helpers.
- **Keep it original:** clubs, characters and patches are made up for this server, so don't
  copy other games' or shows' characters or logos.
- **Check Lua syntax** before reloading. Be careful with apostrophes in single-quoted Lua strings.
- **Reload one resource at a time** with rcon `restart <name>`, then check the client log for
  `SCRIPT ERROR` or `Error parsing script`.
- **Never copy the rcon password** out of `server.cfg`.

## Added 2026-12-04 (later)
- **gmc_phone** - controller phone (no NUI): Cab, Maps, Bank, Calendar, Clubs apps. Console test: `gmcphone [1-5|close|test]`.
- **gmc_cityhall** - City Hall clerk (Rockford Hills): driver's license (3-question test, `drive` + `drive_bike`), gun license (`weapon`, needs ID + not wanted), vehicle registration. Everything bought from Earl gets a 24-game-hour temporary tag (`gmc_vehicle_papers`); expired tags -> police pull-overs (`Config.PullOver`) -> tow to the impound, which won't release unregistered vehicles. Console: `gmcpullover`.
- **Calendar** (gmc_time/shared.lua): `t.abs` = game day number, 365-day game year (~12 real days), 12 holidays. On every holiday night ALL clubs party (bigger crowds). `gmc_party_log` records attended parties; the phone shows attended/missed.
- **gmc_turf** - the dominant club (starts as the original Grim Wardens MC) holds the compound (La Puerta scrapyard). Only its quartermaster sells drugs (weed/meth/coke) and untraceable guns; product lives in `gmc_turf_stock` (not ox items). Sell with D-pad Left next to a stranger (undercover cop chance) or to the crowd/club at a party (club prices, raises standing). Take the compound: declare war in the yard, kill the defenders, hold the door. Holding it: raids by every club that isn't your ally (`Config.Raids`), guards, a daily cut. Alliances: standing (parties +5, deals) -> propose at their party. Console: `gmcturf [raid|reset]`.

## Added 2026-12-04 (evening)
- **Big messages/prompts** (gmc_basics/client.lua): every GMC.notify / lib.notify / server 'gmc_basics:notify' and every GMC.prompt / lib.showTextUI is drawn natively, large, top-right (messages) and bottom-centre (prompts). Console test: `gmcnote on|off`.
- **Traffic stops** (gmc_cityhall): small random chance anytime, higher with an expired tag or no license for that vehicle class (`drive` car, `drive_bike` bike). Any problem = jail (`exports.gmc_law:Jail`) + fine + impound.
- **Gun license** also at the Ammu-Nation counter (gmc_cityhall `Config.GunCounter`); ox_inventory's own license point is off (data/licenses.lua empty).
- **Phone apps**: Maps (to-dos, home, categories nearest-first with distance + direction), Homes (buy straight from the phone), Rides (shows once you own a vehicle: papers, delivery from the garage, find it, impound). Rows can open sub-pages (`sub`), B goes back. Console: `gmcphone <n>` / `gmcphone sub<row>`.
- Console `gmcheal`: prints health/death info and patches the player up.

## Added 2026-12-04 (night): clubs are earned, the dominant club, cartel supply
- **Gentlemen MC is gone.** Its clubhouse (East Vinewood) belongs to the **Steel Pilgrims MC** (leader Deacon). DB rows were migrated (`gentlemen` -> `steel_pilgrims`).
- **gmc_club is multi-club**: `gmc_members.club_id`, one stash per club (`gmc_club_stash_<id>`), clubhouse per club in `Config.Clubs`. Rank-ups are automatic from rep (`Config.RankRep`); officer = rank 3+.
- **No guaranteed patch**: meeting a leader only adds standing. After each party you attend, gmc_turf `Participated` may roll an invitation from one club (weighted by standing; `Config.Join`). Accept/decline (decline costs standing). The test ride comes from whichever club takes you in.
- **Grim Wardens (dominant)** only invite **officers of another club** (`maybeGrimInvite`, daily). Joining them makes you a dominant-club member: discount + supply runs.
- **World** (`gmc_settings.turf_world`): each club's members and stance toward the dominant club. Daily tick: growth, standing decay (alliances drop below `keep`), ally drift, **sit-downs at 50+ members** (patch over / ally / enemy; the player decides when it's their club or they hold the compound), and the dominant club **attacks its enemies** (live fight if you're at that clubhouse).
- **Compound**: 60 members (NPC), fights come in waves (`Config.Takeover.maxAlive`). Holding it yourself: recruit members ($1000, need 50).
- **gmc_supply** (new): the compound shelf is finite. Owner orders from the cartel (paid up front); members take runs. Drop is random: docks, air drop (plane + smoke), water (boat provided) or a port container (cut the lock, alarm chance). Ambush chance. Deliver to the compound. Console: `gmcsupply ready|clear|method <m> <spot>`, `gmcturf day|invite <club>|grim|sit <club>|attack <club>`.

## gmc_gangs (2026-12-04, late)
- Five original street gangs with territories (tinted radius blips): Chamberlain Crowns, Davis Dukes, Rancho Lobos, Cypress Reapers, El Burro Hermanos. Each has a boss who stands in the middle of the hood.
- Loyalty per (gang, club key) in `gmc_settings.gangs`: >= 60 ally (respect), <= -30 enemy (members attack you in their hood). Starts random, with one trusted and one hated club per gang.
- Gangs buy product from clubs: daily random orders to your club (deadline 24 game hours; pay = club price x1.1 + loyalty bonus, dirty money; product comes out of your gmc_turf stash). Filled +8, missed -10, killing their members -12. Other clubs' deals with gangs are simulated daily (street news in phone > Gangs).
- Console: `gmcgangs [day|request <gang>|reset]`.

## gmc_undercover (2026-12-04)
- Fixed cast of 12 undercover cops (`Config.Cops`): same name, model and seeded clothes forever. Each game day (`GlobalState.gmcUndercover`) they get a new street spot and maybe a disguise piece (hat / glasses / different top). Random street buyers are never cops now (the per-item `undercover` odds in gmc_turf were removed).
- Every person you can sell to has a name (prompt "Offer product to <name>"); cops keep theirs. Selling to a cop: lose that product, 3 stars, and the cop is listed under phone > Clubs as a face you know.
- Console: `gmcuc` (today's posts), `gmcuc shuffle`.

## Feuds (gmc_gangs, 2026-12-04)
- A club (`G.marked[id][clubId]`) or gang (`G.marked[id]['gang:<id>']`, set when your standing with it drops to -40) that wants you dead never forgives. The only end is killing every member: gang sizes in `G.size`, club sizes from gmc_turf (`ClubMembers` / `SetClubMembers`, `W.wiped` stops growth, sit-downs, invites).
- Members defend their clubhouse/hood up to 8 at a time and refill from the remaining count; hit crews and sit-down killers count too (client tags peds, reports kills via `gmc_gangs:feudKill`).
- At 0 the feud ends (`G.dead[key]`): a recruiter starts rebuilding (+1 recruit / 3 game hours). Kill the recruiter and every recruit before 10 -> finished for good. Recruiter dead with recruits left -> one steps up after 24 game hours. At 10 the club/gang returns with 10 members and re-marks everyone who had the feud.
- Console: `gmcgangs feud <key> | unfeud <key> | size <key> <n> | grow <key>`.

## Recruiting, Bolingbroke, sneak attacks, one launcher (2026-12-04)
- Recruiting is hard: street odds in gmc_myclub cut (6-15%), NPC club growth {0,1}/day, rebuild recruiters only 25% per 3 game hours. Violence (`Config.Violence`, `Config.GangViolence`) x `RecruitFear` 0.6 scares recruits off everywhere.
- Bolingbroke releases 5-9 people at 9 AM daily (`Config.Jail`, `GlobalState.gmcRelease`). Clubs/gangs/rebuilders pick up recruits; the player can talk to them (own club via gmc_myclub `AskExcon`, NPC club/gang via `gmc_gangs:excon`). Console `gmcgangs release`.
- Crews with violence >= `Config.Reckless` (0.6) fight with police/prison guards near; calmer ones hold (HOLDREL). Feud and rebuild crews show up at the gate on release mornings.
- Sneak attacks (`Config.Sneak`): at another club's clubhouse or a gang hood, a feud crew paid/asked the host and walks up unarmed, springs within 7 m. Console `gmcgangs sneak <key> [n]`.
- `C:\fivem-server\Play Gentlemen-MC.bat` = one-click: starts server if needed, waits for /info.json, opens Epic + FiveM connect. Desktop: "PLAY Gentlemen-MC"; older shortcuts moved to "Gentlemen-MC old shortcuts".
