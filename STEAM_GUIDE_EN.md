<!-- 指南網址：https://steamcommunity.com/sharedfiles/filedetails/?id=3827763966 -->
<!-- Steam guide source (English): the full reference for this mod; the Workshop description only summarizes. Format and sync: pz-family-docs/release.md「完整說明：Steam 指南」 -->
<!-- 標題：📖 Quests & Achievements Mod Guide: Quests, Achievements, Leaderboards & Admin Panel -->
<!-- 摘要：Illustrated guide to Minidoracat Quests & Achievements: daily and weekly quests, the server-wide quest and weekly server goal, streaks, newcomer quests, timed events, hordes, sponsored hordes and the server-wide donation, squad contracts, achievements and titles, leaderboards and seasons, My records, uses for points (quest swaps, streak shields, point titles, title colours, sponsored hordes, the server-wide donation, squad contracts, Survivor Coins) and player settings, plus installation, sandbox options, the admin panel, season payouts, Economy integration, data and backups for hosts, and the API for other mod authors. -->
=== 🚀 Quick start
[b]繁體中文版：[/b][url=https://steamcommunity.com/sharedfiles/filedetails/?id=3827763929]Minidoracat Quests & Achievements 完整說明[/url]

The mod on Steam Workshop:
https://steamcommunity.com/sharedfiles/filedetails/?id=3827762894
Daily and weekly quests, achievements, season leaderboards and titles; pair it with the Economy mod to exchange points for Survivor Coins.
{{img:quest-done-en.gif}}
[i]The fifth zombie goes down, the quest completes on the spot and the points are paid.[/i]
[olist]
[*] [b]Open the window[/b]: click the trophy icon (Quests & Achievements) on the family toolbar.
[*] [b]Check today's quests[/b]: the Daily quests page has today's 4 quests; they advance as you play. Press "Track" to show the progress at the top left of the screen.
[*] [b]Earn points[/b]: completing quests, unlocking achievements and keeping a streak all give points.
[*] [b]See your rank[/b]: the Leaderboards page shows Season and All-time ranks.
[*] [b]Spend points[/b]: on the Points page; prices and limits of every use are in the "Points" chapter.
[/olist]
[h3]Requirements[/h3]
[list]
[*] [b]Required[/b]: [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3789836701]Minidoracat UI Library[/url]
[*] [b]Optional[/b]: [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3801482125]Minidoracat Economy[/url], to exchange points for Survivor Coins (dedicated multiplayer servers only).
[*] [b]Optional[/b]: [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3763913359]Minidoracat MiniMap[/url], to show the horde area and your own corpse from a horde on the minimap.
[/list]
[h3]Where it works[/h3]
[list]
[*] [b]Works in single player and multiplayer[/b]: squad contracts and title colours need multiplayer. Survivor Coins need a dedicated multiplayer server with the Economy mod; a game you Host yourself does not work.
[*] [b]Adding it mid-save[/b]: fine; see the FAQ for how earlier progress counts.
[/list]
[h3]Opening and sizing the window[/h3]
[list]
[*] [b]Hotkey[/b]: unbound by default. Set "Toggle Quests & Achievements" under "Minidoracat Quests & Achievements" in Options > Key Bindings; "Collapse / expand the tracker panel" in the same group folds the tracker panel.
[*] [b]Number on the toolbar icon[/b]: completions and unlocks you have not seen yet; it clears when you open the Daily quests or Achievements page.
[*] [b]Window size[/b]: drag the bottom-right corner and the game remembers it; when the size differs from the default, "Reset size" in the title bar brings it back.
[/list]
=== 🧰 Daily quests
{{img:01-daily-en.jpg}}
[h3]Today's 4 quests[/h3]
[list]
[*] [b]3 personal quests[/b]: drawn from 11 themes, never two on the same stat in one day.
[*] [b]1 server-wide quest[/b]: one a day with the same target for everyone, picked only from quests anyone can do. Skill XP, set weapon types, running zombies over, hunting, night fishing and livestock are never picked; driving distance can be.
[*] [b]Progress[/b]: counts from the moment the quest appears; earlier play does not count.
[*] [b]Reset[/b]: at the daily reset; unfinished quests expire.
[/list]
[h3]Points[/h3]
[table]
[tr][th]Quest[/th][th]Default points[/th][/tr]
[tr][td]Regular daily quest[/td][td]15[/td][/tr]
[tr][td]Rare quest (fishing, trapping, animal care, tailoring, foraging)[/td][td]20[/td][/tr]
[tr][td]Server-wide quest[/td][td]20[/td][/tr]
[/table]
[h3]Swaps and preferences[/h3]
{{img:swap-en.gif}}
[i]The free swap is used up, so 50 points replace this quest with "Chop down 4 trees".[/i]
[list]
[*] [b]Swap quest[/b]: swap 1 personal quest per day for free; the progress of the quest you swap away cannot be restored; the server-wide quest cannot be swapped.
[*] [b]Swap again for points[/b]: once the free swap is used you can still swap; price and limit are under "Points".
[*] [b]XP quests[/b]: "Earn N XP" quests only go to a skill with a profession or trait XP bonus that is below level 10; otherwise another quest of the same theme comes, also when you swap.
[*] [b]Preferred themes[/b]: pick up to 3 themes under Settings; each day 2 quests come from your themes and 1 from all themes. When a preferred theme has no quest left for the day, that slot draws from your other preferred themes.
[*] [b]No preferences[/b]: the three slots draw one each from Combat, Production (Building, Crafting, Cooking, Tailoring, Mechanics & Electrical) and Outdoors (Farming, Animal Care, Fishing & Trapping, Foraging, Exploration).
[*] [b]When it applies[/b]: change preferences as often as you like; if today's quests already exist, the change applies from the next reset.
[/list]
[h3]Streaks[/h3]
{{img:shield-en.gif}}
[i]Buying 1 day of streak shield in advance; the streak milestones are on the right.[/i]
[list]
[*] [b]A day counts[/b]: when you finish 3 of the 4 quests (the server-wide quest counts).
[*] [b]Grace day[/b]: you may miss 1 day per week and it still counts toward the streak; grace resets on Monday.
[*] [b]Break[/b]: a missed day after the grace is used, with no streak shield held, resets the streak at the next reset.
[*] [b]Milestones[/b]: each paid once per streak; after a reset you can earn them again.
[*] [b]Streak shield[/b]: buy 1 shield day for points in advance. When you miss a day and this week's grace day is already used, the shield is used up at the reset and the day still counts toward your streak. Price, limits and where to buy it are under "Points".
[*] [b]Shield limits[/b]: at most 2 days are covered in a row (1 grace day plus 1 shield day), so missing 3 days still resets the streak, and an unused shield is kept. A day already missed cannot be covered afterwards.
[/list]
[table]
[tr][th]Streak[/th][th]Reward[/th][/tr]
[tr][td]3 days[/td][td]15 points[/td][/tr]
[tr][td]7 days[/td][td]40 points[/td][/tr]
[tr][td]14 days[/td][td]80 points[/td][/tr]
[tr][td]30 days[/td][td]150 points + title[/td][/tr]
[/table]
[h3]Newcomer quests[/h3]
[list]
[*] [b]Who gets them[/b]: new accounts, from their first appearance. If the character has already survived 24 in-game hours or killed 5 zombies by then, they are skipped.
[*] [b]5 steps, any order[/b]: kill 5 zombies, craft 1 item, finish reading 1 book, leave your starting town with a weapon in hand, sleep indoors once. On a multiplayer server that does not allow sleeping (the vanilla multiplayer default) there is no sleep step, so 4 steps finish them.
[*] [b]How long[/b]: shown at the top of the Daily quests page until all are done or 7 days pass.
[*] [b]Reward[/b]: 100 points and the title "Rookie Survivor".
[*] [b]Death[/b]: does not restart them; progress is kept.
[/list]
[h3]Timed events[/h3]
[list]
[*] [b]During an event[/b]: in a period the admin schedules, daily and weekly quest points for one theme (or all quests) are multiplied; running events are listed on the Daily quests page.
[*] [b]Not affected[/b]: achievement and server goal points.
[/list]
=== 🧰 Weekly quests and server goal
{{img:02-weekly-en.jpg}}
[h3]Weekly quests[/h3]
[list]
[*] [b]How many[/b]: 3 a week, 60 points each.
[*] [b]Reset[/b]: at the daily reset time on Monday.
[*] [b]Themes[/b]: one slot each from Combat, Production and Outdoors; preferences are not used. All 11 themes have weekly quests.
[/list]
[h3]This week's server goal[/h3]
[list]
[*] [b]What it is[/b]: the whole server works toward one total, rotating weekly: kills, crafting, distance driven, fishing, harvesting.
[*] [b]Target[/b]: 1.1 times last week's server total, kept between a minimum and maximum per stat; the first week uses the minimum.
[*] [b]Reward[/b]: when the goal is reached, everyone whose contribution this week meets the minimum gets 50 points.
[*] [b]Late is fine[/b]: if you reach the minimum contribution after the goal is reached, you are paid when you do.
[/list]
=== 🧰 Hordes
{{img:horde-tracker-en.gif}}
[i]The horde row on the tracker panel: wave 2 running, a rest, wave 3 waiting for players, then "Results" once it is cleared.[/i]
Once an admin sets up spots, the server can start a horde during its time windows: zombies come at a spot in waves, and every wave cleared in time pays points for its kills.
[h3]How to take part[/h3]
[olist]
[*] [b]The warning[/b]: before it starts, everyone gets a "Horde warning". When an admin starts one with a warning of 0, the message says it starts now.
[*] [b]Reminder[/b]: when the warning is longer than 2 minutes, players within 30 tiles of the spot get one more notice 2 minutes before the start. If you do not want to take part, leave then: the first wave comes when someone is within 30 tiles.
[*] [b]Get there[/b]: once it has started, a wave comes as soon as someone is within 30 tiles of the spot, and the wave's timer starts. Each wave waits only so long for players (set per time window); if nobody comes, the horde fails.
[*] [b]How big a wave is[/b]: it depends on how many living players are within 30 tiles when it starts: the admin sets a base count and how many % of it each extra player adds.
[*] [b]Where it comes from[/b]: the zombies appear 30 to 40 tiles from the spot, from up to 8 directions and at least 25 tiles from every player, and a sound at the spot draws them in. In very heavy rain (or rain with thick fog), or with sandbox zombie hearing set to Poor or either Random option, the sound does not carry that far and the wave appears right at the spot.
[*] [b]Not all at once[/b]: only so many horde zombies are on the field at a time; more come in as they die.
[*] [b]Clear it[/b]: kill every zombie of the wave within its time limit while a player is within 50 tiles of the spot, so chasing the last ones out to the edges is fine. Zombies killed by others or burnt count as cleared too. After a short rest the next wave comes, again once someone is within 30 tiles; clearing the last wave clears the horde.
[*] [b]Get points[/b]: only players with a kill get points; see "Reward" below.
[/olist]
[h3]Where to see it[/h3]
[list]
[*] [b]Tracker panel[/b]: the horde row does not use one of the 5 slots and shows even when you track nothing; "Show the tracker panel" in the mod options must be on.
[*] [b]Hide this horde[/b]: press the ✕ at the right end of the horde row's first line. The row goes away and this horde's server-wide notices (warning, waves, cleared, failed, cancelled, deaths, MVP) stop; the reminder 2 minutes before the start, your "Horde reward" and the results still come. The next horde shows again, and so does this one after you log in again.
[*] [b]Daily quests page[/b]: a horde banner sits at the top and shows the result for 10 minutes after the end. "Hide and mute this horde's notices" on the banner also hides this horde (press again to undo), with a keyboard or controller too.
[*] [b]Map button[/b]: on the tracker row and the banner, it opens the world map on the spot. It is hidden when the server turns the world map off.
[*] [b]Minimap[/b]: with Minidoracat MiniMap installed, the minimap marks the area around the spot.
[*] [b]Notices[/b]: the warning, each wave appearing, rests, cleared, failed and cancelled go to everyone; points you get come with a "Horde reward" notice.
[/list]
[h3]Hordes page[/h3]
{{img:15-hordes-en.jpg}}
Once the server has automatic or sponsored hordes or the server-wide donation on, or has had a horde, a "Hordes" page appears on the left; sponsored hordes and the server-wide donation sit here too (see "Sponsored hordes and server-wide donation").
[list]
[*] [b]Your totals[/b]: one kill counts as joining.
[*] [b]Last 10 hordes[/b]: older ones only count in your totals. Hordes where someone got a kill have a "View results" button that anyone can press.
[/list]
[h3]Reward[/h3]
[list]
[*] [b]Points per kill[/b]: each kill earns that kind's points (by default Regular zombies 5, Sprinters 8; a kind without its own points pays like a regular zombie).
[*] [b]Only cleared waves pay[/b]: kills in a wave that fails earn nothing; the waves cleared before it still pay, whatever the result.
[*] [b]Cap[/b]: one horde pays at most a set total (500 by default; each preset can differ). When the kills add up to more, everyone's share shrinks in proportion.
[*] [b]Where it counts[/b]: season, all-time and balance, so it can be exchanged.
[*] [b]Horde achievements[/b]: the achievements page gets a "Hordes" category on the same servers as the Hordes page: hordes cleared, horde kills and top killer (cleared hordes with 2 or more players, ties count for all), five tiers each. The first horde you help clear also unlocks a hidden achievement and the title "Horde Hunter".
[*] [b]Kills still count[/b]: horde kills count for kill stats, quests and achievements as usual.
[/list]
[h3]Failing[/h3]
[list]
[*] [b]Time runs out[/b]: the zombies left in that wave are removed; the waves already cleared still pay.
[*] [b]Other reasons[/b]: nobody came within 30 tiles in time, an admin stopped it, or the wave could not appear at the spot.
[*] [b]Zombies that wander off[/b]: horde zombies that follow someone far away and get stored by the game become normal zombies; they no longer count for the horde, so there is no need to chase them.
[*] [b]A server restart is not a failure[/b]: the horde carries on from the last world save: in the wave that was cut off, the zombies that were left come back and kills from before the restart still count. No wave starts for 10 minutes after the start (admins can change this) so everyone can get back. The zombies that were out become normal zombies and do not count.
[/list]
[h3]Horde corpses[/h3]
[list]
[*] [b]Removed on their own[/b]: at most 500 horde corpses are kept, the oldest go first; 10 minutes after a horde ends, the rest around the spot are removed with everything on them. Loot them before that.
[*] [b]Moved corpses stay[/b]: horde corpses dragged, or picked up and put down elsewhere, stay.
[*] [b]Player corpses stay[/b]: only corpses of zombies this mod spawned for a horde are removed; player corpses and other zombies' corpses never are.
[*] [b]Find your own corpse[/b]: die within 50 tiles of the spot between the first wave and the end of the horde, and your corpse gets a gold outline (seen through walls) and a light red tint. With Minidoracat MiniMap installed, the maps also show a "My corpse" marker. Only you see them. If the corpse reanimates, the marker stays at its last place, faded; once that zombie is killed, the marker moves to where it fell. The mark goes 24 hours (real time) after the death or once the corpse is gone, and cannot be turned off. Anyone can loot the corpse.
[/list]
[b]Admins[/b]: spots, time windows and presets (waves, kinds and the reward) are set up as described in "Horde settings".
=== 🧰 Horde results and notices
{{img:horde-result-en.gif}}
[i]Pressing "Results" on the tracker panel after a clear: players joined, kills, points paid, the MVP and the ranking.[/i]
[h3]Results[/h3]
[list]
[*] [b]Who gets them[/b]: players online, alive and within 50 tiles of the spot the moment the horde is cleared or fails. Everyone else presses "View results" on the Hordes page; the server keeps only the last 20 hordes.
[*] [b]When they open[/b]: once no living zombie has been within 20 tiles of you for 3 seconds in a row; if the quest window or another Minidoracat window is open then, they wait until you close it. To see them sooner, press "Results" on the tracker panel. If they cannot open for 10 minutes (zombies stay around or the window stays open), or you die meanwhile, they no longer open on their own.
[*] [b]Playing with a controller[/b]: no window opens on its own; you get a "Horde results" notice instead. For the details, press "View results" on the Hordes page.
[*] [b]Ranking[/b]: up to 100 rows; if you rank lower, your row is added at the end. Anonymous players show as "Anonymous survivor"; admins see "name (anonymous)".
[*] [b]Single-horde titles[/b]: clear a horde to earn either or both. For "Horde Vanguard", at least two players must score above zero. Each zombie type is worth a set number of points. Everyone tied for the highest score before the cap earns the title. For "Stalwart", kill at least 10 horde zombies in that run, including at least one in every wave. Leaving does not erase your kills. Rejoin on the same account to continue, or earn the title offline when the horde clears. See the conditions on the Hordes page and wear your title in My records.
[*] [b]Close[/b]: Esc or "Close"; if you opened it with a controller ("View results"), press B. Only one is open at a time.
[/list]
[h3]Death and MVP notices[/h3]
[list]
[*] [b]Death notices[/b]: from the first wave until the horde ends, when anyone dies within 50 tiles of the spot, everyone gets a "… died in the horde" notice; deaths within 2 seconds share one notice. Only a player's first death in a horde counts.
[*] [b]MVP notice[/b]: when a horde with 2 or more players is cleared, everyone gets "Horde MVP: …"; ties count for all.
[*] [b]Anonymous players[/b]: show as "Anonymous survivor" in death and MVP notices, for admins too.
[/list]
=== 🧰 Sponsored hordes and server-wide donation
Players can spend points on extra hordes: a few of them pool points for a "sponsored horde", or the whole server donates toward a "server-wide donation" horde. Both need an admin to turn them on and a horde spot on the server; they play, notify and report results like any horde (see "Hordes").
[h3]Sponsor a horde[/h3]
{{img:fund-en.gif}}
[i]250 points to go: press "Sponsor..." and fill it. The sponsored horde is announced once the horde now running ends.[/i]
When an admin turns on "Players can sponsor a horde" under "Admin > Hordes", the Hordes page gets a "Sponsor a horde" block.
[olist]
[*] [b]Pick a difficulty and start[/b]: anyone presses "Start a fund...", picks a difficulty and puts in some points (at least 50 by default; when less than that is left, you can give just what is left).
[*] [b]Chip in[/b]: others press "Sponsor..." to add theirs; the fund keeps the difficulty it was started with.
[*] [b]Full means an extra horde[/b]: with no other horde on, it is announced and starts at a random spot 15 minutes later by default, and anyone can fight it. If another horde is on, the announcement waits for that one to end. It names the sponsors (anonymous ones are only counted).
[/olist]
[table]
[tr][th]Difficulty[/th][th]Price[/th][th]Zombies as tough[/th][th]Points each (Regular / Sprinter)[/th][th]Per wave[/th][th]Pays at most[/th][/tr]
[tr][td]Normal[/td][td]600 points[/td][td]1×[/td][td]5 / 8[/td][td]15 min[/td][td]300 points[/td][/tr]
[tr][td]Hard[/td][td]1,200 points[/td][td]2×[/td][td]10 / 16[/td][td]20 min[/td][td]600 points[/td][/tr]
[tr][td]Nightmare[/td][td]2,500 points[/td][td]3×[/td][td]15 / 24[/td][td]25 min[/td][td]1,250 points[/td][/tr]
[/table]
[list]
[*] [b]These are the defaults[/b]: all difficulties have the same waves and zombie counts; a harder one has tougher zombies, more points per kill and a higher total it can pay. The host can set 1 to 4 tiers and the page shows this server's; with one tier there is no difficulty to pick.
[*] [b]The terms are fixed when the fund opens[/b]: difficulty, preset and reward percentages stay as they were, even if an admin changes the settings later. The warning time and the wait for players use the settings at the moment the horde is scheduled.
[*] [b]10% back on a clear[/b]: when every wave is cleared, each sponsor gets 10% of their share back, even without being there. Nothing comes back if it is not cleared.
[*] [b]Nightmare's own achievement[/b]: clearing the top difficulty with a kill of your own counts for the "Nightmare Conqueror" achievement.
[*] [b]Not filled: full refund[/b]: a fund has a time limit (30 minutes by default); if it is not full by then, everyone gets all their points back, offline players too.
[*] [b]Could not start: refund too[/b]: if the horde cannot happen after the fund is full (no spot, cancelled by an admin, nobody came), all points come back as well; once the zombies appear there is no refund.
[*] [b]Points always go down[/b]: the horde pays at most half of the pooled points, shared by kills; with the 10% back on a clear, still less comes back than went in. Kills, joining and clearing still count for horde stats and achievements, plus a "Hordes sponsored" stat.
[*] [b]How many[/b]: 1 a day at most, not counted with automatic hordes.
[*] [b]Server restart[/b]: an open fund is kept; one that ran out while the server was down is refunded at start.
[/list]
[h3]Server-wide donation[/h3]
{{img:20-donate-en.jpg}}
Once an admin turns the donation on (off by default), the Hordes page gets a "Server-wide donation" card next to sponsored hordes: everyone donates points, and a full round brings an extra server-wide horde.
[list]
[*] [b]Donate[/b]: press "Donate...", at least 10 points each time.
[*] [b]When a horde is already set[/b]: points you donate then count toward the next round.
[*] [b]Full means a horde[/b]: at 10,000 points an extra horde is set for Saturday 21:00 (sandbox time zone), at least 24 hours after the round fills, otherwise the Saturday after; everyone is told when it fills.
[*] [b]That horde[/b]: a random spot, a warning 30 minutes before, anyone can fight it. Zombies are 3× as tough and pay 3× the points (Regular 15, Sprinter 24); it pays 1,500 points at most, always less than the target.
[*] [b]No refunds[/b]: a round not full stays and keeps filling; anything over the target counts toward the next round.
[*] [b]Moved if it does not happen[/b]: if that horde ends before any zombie comes (cancelled, nobody came), it moves to the next Saturday and everyone is told. Once zombies came, it is not moved.
[*] [b]Achievement[/b]: the points you donate count for the "Open Handed" achievement.
[*] [b]These are the defaults[/b]: the host can change the target, weekday, time and toughness; the page shows this server's settings.
[/list]
=== 🧰 Squad contracts
{{img:contract-join-en.gif}}
[i]"Stake 100 and join..." shows the rules and your balance first; the points are only taken, and you only join, after "Join and stake 100 points".[/i]
A few players each stake points as a squad and meet a kill target together within a time limit. The page is on the left of the window; multiplayer servers only.
[h3]Three contracts[/h3]
[table]
[tr][th]Contract[/th][th]Target[/th][th]Time limit[/th][th]Stake[/th][/tr]
[tr][td]Hunt[/td][td]Kill 150 × players[/td][td]60 min[/td][td]100 points[/td][/tr]
[tr][td]Melee hunt[/td][td]Melee-kill 100 × players[/td][td]60 min[/td][td]150 points[/td][/tr]
[tr][td]Long haul[/td][td]Kill 400 × players[/td][td]120 min[/td][td]250 points[/td][/tr]
[/table]
[list]
[*] [b]These are the defaults[/b]: the host can change targets, time limits and stakes or turn a contract off; the page shows this server's settings.
[*] [b]The target grows with the squad[/b]: it is one player's share times the players at the start, so more players do not make it easier.
[/list]
[h3]Starting and joining[/h3]
[olist]
[*] [b]Start[/b]: press "Start..." on a contract under "Start a new contract", then "Start and stake N points": this takes the stake and makes you the leader.
[*] [b]Gather[/b]: the squad shows under "Squads gathering" for others for 10 minutes, 2 to 6 players a squad. Others press "Stake N and join...", read the rules, then "Join and stake N points" takes the same points and puts them in the squad.
[*] [b]Go[/b]: the clock starts when 6 players are in, or when the leader presses "Start now" (2 players at least). When the 10 minutes run out with 2 or more players it starts too; with fewer the squad breaks up and everyone gets the stake back in full.
[*] [b]Play together[/b]: the target is met when the squad's kills add up to it in time.
[/olist]
[list]
[*] [b]No leaving once it starts[/b]: you can only leave while the squad is gathering.
[*] [b]Leave while gathering[/b]: a member presses "Leave and get N points back" for the whole stake.
[*] [b]Disband[/b]: the leader presses "Disband squad" (a leader leaving also disbands it); every member gets their stake back in full.
[*] [b]Uses one for the day[/b]: leaving, or disbanding as the leader, uses one of your contracts for the day, and the game asks first; members of a disbanded squad and squads that break up for lack of players do not.
[*] [b]How many[/b]: 3 contracts per player per day, counted when one starts, with the same day change as daily quests; one contract at a time. At most 10 contracts gather or run on the server at once.
[/list]
[h3]Results[/h3]
[table]
[tr][th]Result[/th][th]What comes back[/th][/tr]
[tr][td]Met, you pulled your weight[/td][td]Half the stake back, plus 30% of the stake as a points bonus[/td][/tr]
[tr][td]Met, you did not[/td][td]Half the stake back only[/td][/tr]
[tr][td]Not met[/td][td]The stake is lost[/td][/tr]
[/table]
[list]
[*] [b]Pulling your weight[/b]: kills of your own of at least 30% of one player's share: 45 for Hunt, 30 for Melee hunt, 120 for Long haul.
[*] [b]Example[/b]: a met Hunt with a 100 stake gives 50 back plus a 30 bonus, 80 in all, to those who pulled their weight, and 50 to the rest.
[*] [b]The bonus counts as earned points[/b]: season, all-time and balance, so it counts for ranks; the stake that comes back only returns to your balance. A met contract where you pulled your weight also counts for the "Contractor" achievement.
[/list]
[h3]Which kills count[/h3]
[list]
[*] [b]The same as daily quests[/b]: kills in a horde count too; Melee hunt counts melee kills only.
[*] [b]Running zombies over[/b]: they count for the driver, not for passengers.
[*] [b]Fire does not count[/b]: a zombie that burns to death has no attacker, so it counts for nobody.
[*] [b]Time up means stop[/b]: kills after the time limit do not count.
[/list]
[h3]While it runs[/h3]
{{img:17-contract-active-en.jpg}}
[list]
[*] [b]Tracker panel[/b]: a running contract adds a row; it does not use one of the 5 slots.
[*] [b]Server restart[/b]: time while the server is down does not count, so no time is lost; the clock goes on as soon as the server is up.
[/list]
{{img:18-contract-tracker-en.jpg}}
=== 🧰 Achievements and titles
{{img:one-hit-three-en.gif}}
[i]One swing of the axe completes a daily quest, a weekly quest and a Platinum IV achievement, and the three notices follow.[/i]
[h3]Categories[/h3]
{{img:03-achievements-en.jpg}}
[table]
[tr][th]Category[/th][th]Covers[/th][/tr]
[tr][td]Combat[/td][td]Total kills, melee, firearms, vehicles, each weapon type, at night, indoors, hunting[/td][/tr]
[tr][td]Survival[/td][td]Days survived in one life, total days survived, bandaging, medical care, sleeping indoors (listed where the server allows sleeping, or once unlocked), barricading, clearing corpses, washing[/td][/tr]
[tr][td]Skills[/td][td]All 35 skills that can level up, total skill level, total XP[/td][/tr]
[tr][td]Production & Building[/td][td]Crafting, building, cooking, tailoring, smithing, knapping, carving, vehicle repair, installing parts, connecting power, scrapping[/td][/tr]
[tr][td]Farming & Wilds[/td][td]Planting, harvesting, fishing, foraging, trapping, butchering, milking, shearing, collecting eggs from henhouses, chopping trees[/td][/tr]
[tr][td]Exploration[/td][td]Towns visited, walking, driving, reading, placing furniture[/td][/tr]
[tr][td]Quests[/td][td]Daily, weekly, longest streak, server goals, seasons joined, achievement tiers, squad contracts (multiplayer only)[/td][/tr]
[tr][td]Hordes[/td][td]Hordes cleared, horde kills, top killer, top-tier sponsored hordes cleared, points donated (listed only on servers that run hordes)[/td][/tr]
[tr][td]Hidden[/td][td]17 achievements, only a hint until unlocked[/td][/tr]
[tr][td]Professions[/td][td]None built in; other mods add them through the API[/td][/tr]
[/table]
[h3]Tiers and points[/h3]
[table]
[tr][th]Tier[/th][th]Default points[/th][/tr]
[tr][td]Bronze I[/td][td]10[/td][/tr]
[tr][td]Silver II[/td][td]20[/td][/tr]
[tr][td]Gold III[/td][td]30[/td][/tr]
[tr][td]Platinum IV[/td][td]50 + title[/td][/tr]
[tr][td]Legend V[/td][td]80[/td][/tr]
[tr][td]Hidden achievement (1 tier)[/td][td]30, some give a title[/td][/tr]
[/table]
[list]
[*] [b]About 115 in total[/b]: 114 built in; a server may add custom achievements or achievements from other mods.
[*] [b]Filters[/b]: "Upgradable" lists achievements below their top tier; hidden ones not yet unlocked are left out.
[*] [b]How the five tiers work[/b]: for most counts, Legend V is 2.5 times Platinum IV. Skill achievements are skill levels 2 / 4 / 6 / 8 / 10, or 6 to 10 for Fitness and Strength. Admins can add up to 10 tiers.
[*] [b]One-life achievements[/b]: cards marked "One life" show this life's stats and start over after death. Unlocking goes by your best life, so after a threshold is lowered an earlier life counts too. The rest use your all-time totals across characters.
[*] [b]Raised thresholds[/b]: unlocked achievements are never taken back. When thresholds are lowered or an update adds tiers, the tiers you already reached are added: within about a minute if you are online, otherwise at your next login (points paid as usual, only you get the notice).
[/list]
[h3]Group play achievements[/h3]
[table]
[tr][th]Achievement[/th][th]For[/th][th]Five tiers[/th][th]Tier IV title[/th][/tr]
[tr][td]Contractor[/td][td]Squad contracts met with your share of the kills (multiplayer only)[/td][td]1 / 5 / 15 / 40 / 100[/td][td]Contract Veteran[/td][/tr]
[tr][td]Nightmare Conqueror[/td][td]Top-tier sponsored hordes cleared with a kill of your own[/td][td]1 / 3 / 10 / 25 / 50[/td][td]Nightmare Slayer[/td][/tr]
[tr][td]Open Handed[/td][td]Points given to the server-wide donation[/td][td]500 / 2,000 / 5,000 / 15,000 / 40,000[/td][td]Server Benefactor[/td][/tr]
[/table]
[h3]Notifications[/h3]
[list]
[*] [b]Your own[/b]: quest completions, achievement unlocks, streak milestones, the server goal, exchange results and season payouts.
[*] [b]Merged[/b]: several unlocks within 2 seconds become one "N achievements unlocked" notice.
[*] [b]Server-wide notices[/b]: when someone unlocks Gold III or higher (or a hidden achievement), every online player sees it, at most 1 per player per minute; anonymous players are not named, admins see "Name (anonymous)".
[*] [b]Turn server-wide notices off[/b]: untick "Show server-wide unlock notices" in Options > MODS > Quests & Achievements.
[/list]
[h3]Titles[/h3]
[list]
[*] [b]From achievements[/b]: built-in five-tier achievements give their title at Platinum IV (skill level 8, or 9 for Fitness and Strength); Legend V gives points only. Some hidden achievements give one too.
[*] [b]Other ways[/b]: a 30-day streak, newcomer quests, hordes and season rewards, or bought with points (see "Points").
[*] [b]Use one[/b]: pick one from the title menu at the top of My records (titles bought with points can also be worn with "Wear" under "Titles & colours" on the Points page); one at a time. Choose "No title" to take it off.
[*] [b]My titles[/b]: My records lists how and when you got each title; early ones without a recorded time show "Early".
[*] [b]All titles for admins[/b]: the admin panel's read-only Titles tab lists every title and what earns it; titles of switched-off achievements show "(off)", changed text "(custom)", and hidden achievements add the hint players see. To change a title's text, press Edit on the Achievements tab.
[*] [b]Revoked or cleared[/b]: when an admin revokes achievement tiers, the titles those tiers gave go too (also after the text was changed, or the achievement switched off); a tier whose title is left empty in the achievement editor gives no title.
[*] [b]Titles added later[/b]: when an admin sets a title on a tier afterwards, players already at that tier get it at their next login, with no points and no server-wide notice; changing the text again later does not give a second one.
[*] [b]Where it shows[/b]: next to your name on leaderboards, one line above your name over your head, and after your name in chat (multiplayer only). Head and chat titles are gold, and you can spend points on another colour (see "Points").
[*] [b]When the head title is hidden[/b]: it follows the vanilla name rules: hidden when the server does not show names, when the player is invisible or disguised, or out of sight; when the server shows names only on mouse-over, the title also shows only when you point at that player. It steps aside while the player speaks or sits in a vehicle. Your own title follows the vanilla option Options > Multiplayer > Show your username.
[*] [b]Turn them off[/b]: Options > MODS > Quests & Achievements has separate ticks for head and chat titles; the host can also turn each off for everyone in the admin panel.
[/list]
=== 🧰 Tracker panel
{{img:tracker-en.gif}}
[i]Point at a row and press × to untrack it; the arrow in the title row folds the panel to one line.[/i]
[list]
[*] [b]Add[/b]: press "Track" on a daily or weekly quest card or an achievement card (press again to stop), up to 5.
[*] [b]Hordes and squad contracts[/b]: each adds its own row, see "Hordes" and "Squad contracts".
[*] [b]Move and fold[/b]: drag the panel to move it and the game remembers where; the arrow in its title row folds it to one line, and so can a hotkey (see "Opening and sizing the window").
[*] [b]Width[/b]: fits its contents. Drag the right edge to the left to limit the width, and the game remembers it; double-click the edge to restore automatic width.
[*] [b]Background opacity and turning the panel off[/b]: see "Settings".
[*] [b]Removed on its own[/b]: daily quests at the daily reset, weekly quests at the weekly reset, a swapped quest, and an achievement that reached its top tier.
[*] [b]When it steps aside[/b]: while the game UI is hidden, the Esc menu is up, or your character is dead.
[/list]
=== 🧰 Leaderboards and seasons
{{img:boards-tabs-en.gif}}
[i]The same board on "Season" and "All-time", then "Season rewards" for what this season pays.[/i]
[h3]Boards[/h3]
[table]
[tr][th]Category[/th][th]Boards[/th][/tr]
[tr][td]Overall[/td][td]Points earned[/td][/tr]
[tr][td]Combat[/td][td]Kills, melee kills, firearm kills[/td][/tr]
[tr][td]Survival[/td][td]Days survived in one life[/td][/tr]
[tr][td]Skills[/td][td]Total skill level (All-time only), XP earned[/td][/tr]
[tr][td]Life[/td][td]Items crafted, structures built, crops harvested, fish caught, distance driven[/td][/tr]
[tr][td]Exploration[/td][td]Towns visited[/td][/tr]
[tr][td]Quests[/td][td]Daily quests completed, longest streak, achievement tiers[/td][/tr]
[tr][td]Professions[/td][td]Boards added by other mods[/td][/tr]
[/table]
[list]
[*] [b]Each page[/b]: the top 50.
[*] [b]Updates[/b]: Season boards every 5 minutes, All-time boards every 30 minutes.
[*] [b]Not ranked[/b]: accounts offline for 180 days (data is kept) and accounts an admin removed from the leaderboards.
[*] [b]Appearing anonymous[/b]: turn it on under Settings, see "Settings".
[/list]
[h3]Seasons[/h3]
[list]
[*] [b]Length[/b]: 28 days by default (real time), ending at a daily reset.
[*] [b]What ranks you[/b]: points earned this season on the Overall board. Exchanging does not lower your rank.
[*] [b]Season end[/b]: ranks freeze and a new season starts at once, so points earned during the payout count for the new season.
[*] [b]Payout[/b]: after the admin confirms, and automatically within 24 hours at the latest; you do not need to do anything.
[/list]
[h3]Season rewards (the Season rewards tab on Leaderboards)[/h3]
[table]
[tr][th]Rank[/th][th]Default reward[/th][/tr]
[tr][td]1st[/td][td]600 points + title[/td][/tr]
[tr][td]2nd-3rd[/td][td]400 points + title[/td][/tr]
[tr][td]4th-10th[/td][td]200 points + title[/td][/tr]
[tr][td]Earned 250+ this season (participation, stacks with rank rewards)[/td][td]100 points[/td][/tr]
[tr][td]1st on any other board[/td][td]Title only[/td][/tr]
[/table]
[list]
[*] [b]Reward points go to your balance only[/b]: you can exchange them, but they do not count toward any ranking.
[/list]
=== 🧰 My records and points
{{img:05-records-en.jpg}}
[h3]Three point numbers[/h3]
[table]
[tr][th]Number[/th][th]Used for[/th][/tr]
[tr][td]Earned this season[/td][td]Overall Season rank and the participation reward[/td][/tr]
[tr][td]Earned all-time[/td][td]All-time ranks[/td][/tr]
[tr][td]Balance[/td][td]Spending, see "Points" for the uses[/td][/tr]
[/table]
[table]
[tr][th]Source or use[/th][th]Season[/th][th]All-time[/th][th]Balance[/th][/tr]
[tr][td]Quests, achievements, streaks, server goal, newcomer quests, hordes, squad contract bonuses[/td][td]+[/td][td]+[/td][td]+[/td][/tr]
[tr][td]Achievements, when the admin turned on "Achievement points do not count toward season rank"[/td][td]-[/td][td]+[/td][td]+[/td][/tr]
[tr][td]Achievements imported when the mod was added mid-save[/td][td]-[/td][td]+[/td][td]-[/td][/tr]
[tr][td]Season rewards[/td][td]-[/td][td]-[/td][td]+[/td][/tr]
[tr][td]Exchanging for Survivor Coins[/td][td]-[/td][td]-[/td][td]minus[/td][/tr]
[tr][td]Paid quest swaps, streak shields, point titles, title colours, sponsored hordes, the server-wide donation, squad contract stakes[/td][td]-[/td][td]-[/td][td]minus[/td][/tr]
[tr][td]Refunds of a horde fund not filled or a sponsored horde that could not start, the 10% back on a cleared sponsored horde, squad contract stakes coming back[/td][td]-[/td][td]-[/td][td]+[/td][/tr]
[/table]
[h3]Stats table[/h3]
[list]
[*] [b]This life[/b]: resets when your character dies.
[*] [b]Season[/b]: this season's amount.
[*] [b]All-time[/b]: kept across characters; achievements use this column.
[/list]
=== 🧰 Points
{{img:06-exchange-en.jpg}}
[list]
[*] [b]Open it[/b]: "Points" on the left of the window, or press the points balance at the top of the left column.
[*] [b]Servers without the Economy mod and single player have it too[/b]: it is listed while any use for points is on, the server can exchange, or you have points history.
[*] [b]Points history[/b]: keeps your last 10 entries only.
[/list]
[h3]Uses for points[/h3]
[table]
[tr][th]Use[/th][th]Default price[/th][th]How often[/th][th]Where[/th][/tr]
[tr][td]Swap quest[/td][td]50 points[/td][td]Up to 3 more a day after the free one[/td][td]The quest cards on Daily quests[/td][/tr]
[tr][td]Streak shield[/td][td]200 points[/td][td]Hold 1 day at most, buy 1 a week at most[/td][td]The streak area on Daily quests, or Uses on the Points page[/td][/tr]
[tr][td]Point titles[/td][td]1,000 / 2,000 / 3,500 / 5,000 points; this season's title 1,500 points[/td][td]Once per title[/td][td]Titles & colours on the Points page[/td][/tr]
[tr][td]Title colour[/td][td]300 points[/td][td]Lasts 7 days (multiplayer only)[/td][td]Titles & colours on the Points page[/td][/tr]
[tr][td]Sponsor a horde[/td][td]600 / 1,200 / 2,500 points (three difficulties) pooled by several players[/td][td]1 a day at most[/td][td]The Hordes page (once an admin turns it on)[/td][/tr]
[tr][td]Server-wide donation[/td][td]At least 10 points each; 10,000 from the server brings a horde[/td][td]No limit[/td][td]The Hordes page (once an admin turns it on)[/td][/tr]
[tr][td]Squad contracts[/td][td]A 100 / 150 / 250 point stake[/td][td]3 per player per day[/td][td]The Squad contracts page (multiplayer only)[/td][/tr]
[tr][td]Survivor Coins[/td][td]1 point = 1 Survivor Coin[/td][td]Up to 100 points per player per day[/td][td]Uses on the Points page (Economy mod, dedicated servers only)[/td][/tr]
[/table]
[list]
[*] [b]Ranks stay[/b]: spent points only come off your points balance; points earned this season and all-time stay the same, so your leaderboard ranks do not change.
[*] [b]The host decides[/b]: these are the defaults; the host can turn any use off and change prices and counts, and the page shows this server's settings.
[*] [b]Rules of each use[/b]: see "Daily quests", "Sponsored hordes and server-wide donation" and "Squad contracts".
[/list]
[h3]Point titles[/h3]
[list]
[*] [b]Which ones[/b]: four fixed titles, plus one title each season that can only be bought during that season.
[*] [b]No refunds[/b]: the points are not refunded once you have the title.
[*] [b]Wearing it[/b]: a bought title is not put on for you; press "Wear" on the same page or pick it on My records.
[/list]
[h3]Title colour[/h3]
{{img:title-color-en.gif}}
[i]300 points turn the title over your head and in chat from gold to blue for 7 days.[/i]
[list]
[*] [b]Colours[/b]: Blue, Green, Purple, Coral and White.
[*] [b]Multiplayer only[/b]: single player draws no title over your head, so you cannot rent one there.
[*] [b]Wear a title first[/b]: with no title on, choose one first.
[*] [b]Ending[/b]: after 7 days it goes back to gold by itself. With less than a day left, you get one reminder when you log in.
[*] [b]Changing again[/b]: picking another colour before then starts a new 7 days from that moment; the time left is not paid back.
[*] [b]Back to gold[/b]: any time, free; the time left is not paid back.
[/list]
[h3]Exchanging for Survivor Coins[/h3]
Only on a dedicated multiplayer server with Minidoracat Economy; not in single player or a game you Host yourself. Press "Exchange for survivor coins..." on the Uses tab of the Points page.
[list]
[*] [b]Smallest exchange[/b]: 10 points by default; the rate and the daily limit are in the table above.
[*] [b]Queued[/b]: the points are taken when you send the exchange. When the Economy mod's daily allowance is used up, or it is busy, not ready or not answering, the exchange queues and is paid later by itself; you do not need to exchange again (retried every hour and right after the Economy mod's daily reset).
[*] [b]Refunded[/b]: any other refusal, for example an economy account that cannot receive coins, gives the points back; contact an admin. Results are in "Points history".
[*] [b]No reply[/b]: press "Ask again" to check the result; asking again never exchanges twice.
[*] [b]Its name in the Economy mod[/b]: the ledger, your wallet statement and receipts all read "Quest points exchange".
[/list]
=== 🧰 Settings
{{img:07-settings-en.jpg}}
[h3]Settings in the window[/h3]
[list]
[*] [b]Where[/b]: "Settings" at the bottom left of the window.
[*] [b]Quest preferences[/b]: pick up to 3 themes and press Apply; rules under "Daily quests".
[*] [b]Appear anonymous on leaderboards[/b]: you are still ranked, others see "Anonymous survivor", and server-wide notices do not name you; admins can still see who you are. Only applies to this mod's leaderboards and notices: your title over your head and in chat still shows.
[*] [b]Quests by theme[/b]: at the bottom of the page, "Show" lists each theme's quests with their target ranges and points. By default only admins see it; once the server owner turns it on under Admin > Quests, players see it too.
[/list]
[h3]Mod options (Options > MODS > Quests & Achievements)[/h3]
[list]
[*] [b]Show the toolbar entry[/b]: when hidden, the hotkey still opens the window.
[*] [b]Show server-wide unlock notices[/b]: when off, other players' unlocks are not shown.
[*] [b]Show the tracker panel[/b]: when off, the horde and squad contract rows are gone too.
[*] [b]Tracker panel background opacity (%)[/b]: 50 to 100, 80 by default.
[*] [b]Show titles above heads[/b]: other players' (and your own) head titles.
[*] [b]Show titles in chat[/b]: the title after the name in chat lines.
[/list]
=== ⚙️ Installation and load order
[list]
[*] [b]Multiplayer server[/b]: in Mods= put MinidoracatQuestFor42 after MinidoracatUIFor42, and add both Workshop IDs to WorkshopItems=; add the Economy mod for exchanges (dedicated servers only; its position does not matter to this mod).
[*] [b]Same version[/b]: the server and every player need the same version.
[*] [b]Single player[/b]: subscribe and enable it in the mod list; in single player you are always an admin and see the Admin page.
[/list]
=== ⚙️ Sandbox options and defaults
The sandbox page "Minidoracat Quests & Achievements" has three options; everything else is set in the in-game admin panel or directly in config.json on the server (see "Settings file config.json").
[table]
[tr][th]Option[/th][th]Default[/th][th]Notes[/th][/tr]
[tr][td]Time zone (UTC offset, hours)[/td][td]8[/td][td]-12 to 14; time zone for the daily reset, times on screen and the horde time windows[/td][/tr]
[tr][td]Daily reset hour[/td][td]0[/td][td]0-23; local hour when daily quests reset; weekly quests reset at this hour on Monday[/td][/tr]
[tr][td]Admin roles[/td][td]admin[/td][td]Role names that can open the admin panel, separated by commas or semicolons, case-sensitive; use English names, as non-English characters are corrupted on every server restart[/td][/tr]
[/table]
[list]
[*] [b]With the Economy mod[/b]: when the Economy mod provides its day-change API, the daily and weekly reset follow the Economy mod's daily reward reset and the first two options no longer decide it; the horde time windows still use this time zone.
[/list]
[h3]Main admin panel defaults[/h3]
[table]
[tr][th]Setting[/th][th]Default[/th][/tr]
[tr][td]Daily quest points / rare / server-wide[/td][td]15 / 20 / 20[/td][/tr]
[tr][td]Free swaps per day[/td][td]1[/td][/tr]
[tr][td]Paid swaps, streak shield, point titles, title colour[/td][td]All on; prices and limits are in the table under "Points"[/td][/tr]
[tr][td]Weekly quests[/td][td]3, 60 points each[/td][/tr]
[tr][td]Server goal[/td][td]On, 50 points when reached, target ×1.1 of last week[/td][/tr]
[tr][td]Streaks[/td][td]3 quests count as a day, 1 grace day per week[/td][/tr]
[tr][td]Players see the quests by theme[/td][td]Off (admins only)[/td][/tr]
[tr][td]Newcomer quests[/td][td]On, 100 points + title[/td][/tr]
[tr][td]Achievement points[/td][td]10 / 20 / 30 / 50 / 80 per tier, hidden 30[/td][/tr]
[tr][td]Difficulty[/td][td]Normal (Easy ×0.6, Hard ×1.6; only thresholds and quest targets; skill levels and towns visited have a ceiling and stay as they are)[/td][/tr]
[tr][td]Season length[/td][td]28 days (7-180)[/td][/tr]
[tr][td]Exchange[/td][td]On, 1 point = 1 Survivor Coin, 100 points per player per day, at least 10[/td][/tr]
[tr][td]Sponsored hordes, server-wide donation[/td][td]Both off; the other defaults are under "Sponsored horde and donation settings"[/td][/tr]
[tr][td]Squad contracts[/td][td]On (multiplayer only); numbers under "Squad contracts"[/td][/tr]
[tr][td]Server-wide notices[/td][td]On, from tier 3, 1 per player per minute[/td][/tr]
[tr][td]Hordes[/td][td]Automatic hordes off (settings in "Horde settings")[/td][/tr]
[tr][td]Not ranked[/td][td]Offline for 180 days[/td][/tr]
[/table]
=== ⚙️ Admin panel
{{img:08-admin-basic-en.jpg}}
Open "Admin" under "Settings" at the bottom left of the window. It is always there in single player; in multiplayer only roles listed in the "Admin roles" sandbox option can use it, and the server checks the role on every action.
[h3]How changes work[/h3]
{{img:admin-apply-en.gif}}
[i]Edits wait as pending changes; press "Apply" at the bottom, check old and new values, and confirm.[/i]
[list]
[*] [b]Instant buttons[/b]: timed events, season length, horde start/cancel/stop, the payout review and account actions skip that confirmation.
[*] [b]Unlocks are kept[/b]: higher thresholds only affect what comes next.
[*] [b]Times[/b]: shown in the sandbox time zone.
[/list]
[h3]General[/h3]
Steps 1-5 cover the common settings. Difficulty changes thresholds and quest targets only, not points.
[h3]Achievements[/h3]
[list]
[*] [b]Batch edits[/b]: act on every achievement in the category shown; multiply thresholds or points, or add a tier.
[*] [b]Single edit[/b]: threshold, points and title for each tier, up to 10 tiers; you can also turn the achievement off, so players no longer see it on the achievements page and cannot unlock it.
[*] [b]Custom achievements[/b]: add one from an existing stat (name, category, thresholds, points), or delete it.
[*] [b]Hidden achievements[/b]: pick the Hidden category to see what unlocks each one. Edit changes their thresholds, points and titles. A custom achievement cannot be made hidden, and the hint text cannot be changed.
[*] [b]Announcements and title display[/b]: announcements on/off, starting tier, announcements per player per minute; one server-wide switch each for head and chat titles, off means nobody sees them.
[*] [b]Count only levels the character gained itself[/b] (at the bottom, off by default): when on, the levels a character starts with do not count toward skill achievements, the total skill level or the highest skill level; a skill counts, at its current level, once that character has raised it by at least one level. Levels already recorded and achievements already unlocked stay; characters already in play start from the levels they have when it is turned on. An account whose character had already survived 24 hours at its first login keeps all the levels it had then.
[/list]
[h3]Quests[/h3]
[list]
[*] [b]Players see each theme's quests[/b]: the switch at the top of the tab, off by default; see "Quests by theme" under "Settings".
[*] [b]Theme filter[/b]: with a theme picked, you can turn the whole group on or off, or multiply its targets by 0.8 or 1.25.
[*] [b]Daily and weekly pools[/b]: on/off, target range and points per template; of two templates with the same name, the bigger one shows "(bulk)".
[*] [b]Daily and weekly settings[/b]: points for the server-wide quest, swaps per day, weekly quests.
[*] [b]Community goal[/b]: on/off, reward, growth over last week, and the minimum, maximum and minimum contribution of each stat in the rotation.
[*] [b]Streak rewards[/b]: quests needed per day, grace days per week, milestones.
[*] [b]Newcomer quests[/b]: on/off and reward.
[*] [b]Timed events[/b]: name, quest theme (or all quests), multiplier (1-5), start and end date (inclusive); up to 3 at a time, removable. Adding and removing take effect at once and cannot be undone from History.
[/list]
[h3]Points[/h3]
{{img:11-admin-exchange-en.jpg}}
[list]
[*] [b]Exchange settings[/b]: open or closed, Survivor Coins per point, daily limit per player and minimum per exchange.
[*] [b]Today[/b]: exchanged, estimated and the Economy mod's daily limit are all server-wide totals.
[*] [b]Warnings[/b]: shown at the top when the Economy limit is 0, cannot be read, this mod is disabled in the Economy mod, or the estimate exceeds the limit; see "Economy integration".
[*] [b]Change the limit[/b]: the button opens the Economy mod's "Integration sources" page.
[*] [b]Uses for points[/b]: on the same tab, no Economy mod needed; a price of 0 for the season title means it is not sold.
[*] [b]Turning one off[/b]: titles and shield days players already bought are kept. Sponsored hordes and the server-wide donation are set on the Hordes tab; see "Sponsored horde and donation settings".
[/list]
[h3]Title colour and squad contracts[/h3]
{{img:22-admin-contracts-en.jpg}}
[list]
[*] [b]Title colour[/b]: lasts 1 to 90 days. With it off, players can still go back to gold for free.
[*] [b]Less comes back than goes in[/b]: stake back plus bonus may be 95% at most, or Apply refuses it; the fewest players cannot be more than the most.
[*] [b]Contracts already started keep their terms[/b]: stake, target, time limit and percentages are fixed when a contract is started.
[/list]
[h3]Towns[/h3]
[list]
[*] [b]12 built in[/b]: Muldraugh, West Point, Riverside, Rosewood, Louisville, Brandenburg, Ekron, Irvington, Echo Creek, Fallas Lake, March Ridge, Valley Station; each can be disabled.
[*] [b]Custom towns[/b]: a name and two corners; "Use my position" fills in coordinates.
[*] [b]Used for[/b]: town achievements, the Towns visited board and the newcomer step "leave your starting town".
[/list]
=== ⚙️ Admin panel: operations tabs
The four tabs after the divider: Players, Report, Balance, History.
[h3]Players[/h3]
[list]
[*] [b]Anomalies[/b]: today or the last 7 days, records of a stat going over its per-minute limit (120 zombie kills by default, for example). The excess is not counted, so it does not advance quests or achievements.
[*] [b]Per-minute limits[/b]: "Per-minute limits..." at the bottom of the page lists the stats that have one (1-1,000,000); changes go into pending changes like any other. Personal bests have no such limit.
[*] [b]Look up an account[/b]: press View on a row, or type the account.
[*] [b]Revoke achievements[/b]: down to a chosen tier, or all of it; titles from the removed tiers are taken back too.
[*] [b]Points a revoke takes[/b]: what those tiers are worth now comes off the season and all-time points (never below 0), not the balance. Tiers kept out of the season by "Achievement points do not count toward season rank" take nothing off it (tiers imported at the first login are not among them). Progress starts again from the threshold of the tier that is kept, and the player's Achievements page and tracker panel show it that way. On a one-life achievement the days taken off stay off for later characters, so a new one starts at 0.
[*] [b]A revoke lowers the tier count too[/b]: the all-time number on the "Achievement tiers" board drops by the tiers revoked (not by those the per-minute limit left out since the MOD was updated); the season number only by those earned this season, not by tiers from earlier seasons or imported at the first login (in the season the MOD was updated, tiers from before the update cannot be told apart and may lower it).
[*] [b]Remove from or return to the leaderboards[/b]: data is kept. Revoking and removing require a reason and record who did it.
[/list]
[h3]Report[/h3]
[list]
[*] [b]Scope[/b]: totals for the last 7 or 30 days, counts only, no individual players; recounted when the page opens and kept for 5 minutes.
[*] [b]Contents[/b]: usage, points paid out and spent, the share of squad contracts met, and players per achievement tier.
[*] [b]Points spent[/b]: horde refunds, the 10% back and contract stakes that came back are already taken off; Survivor Coin exchanges are listed apart.
[*] [b]Export JSON[/b]: report-YYYY-MM-DD.json beside config.json, one per day, with no player names or accounts.
[/list]
[h3]Balance[/h3]
[list]
[*] [b]Completion rate[/b]: for each quest template, times given, completion, median time to finish and times swapped away; daily quests over the last 7 days, weekly quests over the last week that ended. Completion leaves out swapped quests.
[*] [b]Suggestions[/b]: quests given 10+ times, not counting swapped ones, with completion under 30% or over 90% may show their current and suggested target range.
[*] [b]Applying them[/b]: press "Apply N suggestions...", check each change and confirm; nothing changes before that.
[/list]
[h3]History[/h3]
[list]
[*] [b]Undo[/b]: lists the last 20 changes; those with an "Undo" button can write the old values back, and an undo counts as a change itself.
[*] [b]Settings file state[/b]: when config.json has an error and was not applied, the line or the field shows below the list.
[*] [b]File-only settings[/b]: leaderboards (boards), community goal rotation (goal.rotation), newcomer title and days (newbie.title, newbie.days); see "Settings file config.json".
[/list]
=== ⚙️ Horde settings
{{img:14-admin-hordes-en.jpg}}
The "Admin > Hordes" tab runs from top to bottom in this order:
[list]
[*] [b]Now[/b]: "Cancel this horde" before it starts, "Stop this horde" after (it fails, the cleared waves still pay, its zombies on the field are removed).
[*] [b]Start a horde[/b]: skips the roll and starts a horde at a random spot, even with automatic hordes off; it does not count toward the daily limit. On the same row pick the "Preset" and fill in "Warning" (0 to 120 min, 0 starts it now) and "Wait for players" (1 to 240 min); they start at 15 and 60 and keep what you type. The preset list shows only applied presets, and changes still waiting for "Apply" are not used. With a horde already planned or running, cancel or stop it first. Starting and stopping are listed in History but cannot be undone.
[*] [b]Spots[/b]: stand where a horde should appear, fill in "Spot name" and press "Add my current position"; up to 32 spots, one picked at random for each horde. Each row has a "Map" button that opens the world map on the spot; "Remove" asks first, since you have to go back to the place to add it again. Automatic hordes and "Start a horde" need at least one spot. The zombies walk in from 30-40 tiles around the spot, so keep spots more than 60 tiles from player bases.
[*] [b]Horde corpses[/b]: "Most corpses kept (0 = keep all)" and "Remove the rest after the end (min)", 500 and 10 by default. Only the corpses of zombies this mod spawned for a horde are removed, with everything on them; player and other zombie corpses stay. Over the limit the oldest go first; after a horde ends (cleared, failed or stopped) and the minutes pass, once a player is near the spot, the corpses of that horde and older ones within 60 tiles are removed, at most 100 a second. When parts of that area are not loaded yet, it is gone over again every minute, up to 30 times. Corpses dragged more than 60 tiles away stay.
[*] [b]Time windows[/b]: "Automatic hordes" (off by default), then one entry per window: the start and end time (HH:MM in the sandbox time zone; an end earlier than the start runs past midnight and belongs to the day it starts, equal means all day) and "chance per hour"; the window's "Preset", "Warning" and "Wait for players" minutes (how long each wave waits for someone within 30 tiles before the horde fails); the seven weekday buttons (pick at least one) and "Remove". "Add a window" up to 8. Each window rolls once an hour during its time and, on a hit, schedules a horde within that hour; identical windows each roll on their own, and only one horde runs at a time. Below: "Hordes per day at most (all windows)" and "Wait after a server start (min)": after a restart or a crash a horde carries on from the last world save, and a horde planned or running before the restart starts no wave during this wait (0 to 60, 0 = no wait); start and waiting times that passed while the server was down count from the end of the wait. Hordes planned after the start keep their own warning.
[*] [b]Sponsored hordes and the server-wide donation[/b]: below the time windows and above the presets; see "Sponsored horde and donation settings".
[*] [b]Horde presets[/b]: each preset is a set of waves, kinds and reward. A window's hordes play the preset that window picks. "Edit preset" picks the one the three sections below change, and their titles name it; "Copy as new preset" copies every setting of the current one (named like "Default 2"), up to 8 presets; "Preset name" takes up to 32 characters, every preset but "Default" needs one, and no two may share a name (the server checks too). "Delete preset" lists the windows that will use "Default" instead and asks first; "Default" cannot be deleted. Below: "Used by" and the windows that use this preset.
[*] [b]Waves · preset name[/b]: one row per wave with "Base" and "Per extra player" (%), and the wave's size for 1 and 4 players; "Add a wave" up to 10 (it copies the last row), at least one stays. Below: "Rest between waves (s)", "Time limit per wave (min)" and "Most alive at once (zombies)", with the server's sandbox delete threshold next to it: keep "Most alive at once" below it, or the game may delete far zombies, which do not count as kills.
[*] [b]Kinds · preset name[/b]: one row per kind above 0 with "Weight", "Share", "Points each", "Toughness (×)" and "Remove". Weights are relative and need not add up to 100; only kinds above 0 appear, and the warning lists only those. Toughness runs from 0.1 to 10 (a comma works as the decimal point, as in 0,5): the built-in kinds spawn at 1× health whatever the zombie Toughness in the server sandbox, frailer than zombies out in the world (a zombie at sandbox Toughness "Normal" is about 2×); 2× takes twice the damage to bring down. Kinds from other mods are multiplied on their own health, and health tops out at 30 after the multiplier. Players do not see toughness. Add others from the "Add a kind..." dropdown: they start at weight 10 and, without points of their own, at the regular zombies' points. A kind whose mod was removed shows "Not installed" and can be removed. Sprinters are made sprinters as they spawn, whatever the sandbox "Speed": they appear even when the sandbox has no sprinters, so remove their row if you want none. With the sandbox "Day/Night Zombie Speed Effect" set to Night or Day, they go back to the sandbox speed when day and night switch.
[*] [b]Reward · preset name[/b]: "Points cap per horde" and the preset's estimate box (every wave cleared) for 1, 4 and 8 players, marked "(cap)" where the cap cuts it. The wave sizes, shares and estimate follow what you type.
[*] [b]Like other settings[/b]: spots, windows, presets and fields go into pending changes and take effect with "Apply" at the bottom; they are kept in History and written to config.json (see "Settings file config.json"). A horde already scheduled keeps the preset and settings it was planned with.
[/list]
[table]
[tr][th]Setting[/th][th]Default[/th][/tr]
[tr][td]Time windows[/td][td]Every day 19:00 to 23:00, 30% per hour, "Default" preset, 15 min warning, 60 min wait for players per wave; 1 horde per day at most[/td][/tr]
[tr][td]Wait after a server start[/td][td]10 min[/td][/tr]
[tr][td]Horde corpses[/td][td]500 kept at most; the rest near the spot removed 10 min after a horde ends[/td][/tr]
[tr][td]"Default" preset waves[/td][td]1 wave of 30 zombies, +50% per extra player; 30 s rest between waves; 15 min per wave; 200 alive at once at most[/td][/tr]
[tr][td]"Default" preset kinds (weight / points each / toughness)[/td][td]Regular zombies 80 / 5 / 1×, Sprinters 20 / 8 / 1×[/td][/tr]
[tr][td]"Default" preset reward[/td][td]Points cap of 500 per horde[/td][/tr]
[/table]
=== ⚙️ Sponsored horde and donation settings
{{img:23-admin-donate-en.jpg}}
Both sections sit on the "Admin > Hordes" tab; for the rules players see, read "Sponsored hordes and server-wide donation". Like other settings, changes take effect with "Apply".
[h3]Sponsored hordes[/h3]
[list]
[*] [b]Fields[/b]: "Players can sponsor a horde" (off by default), smallest pledge, most per day, most paid back (%, 0-90), back to sponsors on a clear (%, 0-50), fund time limit, warning and wait-for-players minutes.
[*] [b]Difficulty tiers[/b]: up to 4, cheapest first, one row each: name, preset, price (points), toughness and minutes per wave. "Add tier" adds one, each row's "Remove" takes it away.
[*] [b]Names[/b]: normal, hard and nightmare show as Normal, Hard and Nightmare in each player's language; a blank name shows "Tier N"; no two may share a name.
[*] [b]Toughness[/b]: multiplies the preset's toughness, and the points per kill and the cap with it. Horde zombies start from 1× health; the sandbox zombie Toughness does not change them.
[*] [b]Minutes per wave[/b]: the same value as the preset means it follows the preset; another value is used for that tier.
[*] [b]With one tier[/b]: players see no difficulty. With 2 or more, clearing the last tier counts for the "Nightmare Conqueror" achievement.
[*] [b]Cap[/b]: a horde pays at most the pooled points × most paid back %, or the preset's cap × toughness if lower. Most paid back plus back to sponsors may not be over 90%, so less comes back than goes in.
[*] [b]Open funds keep their terms[/b]: a fund plays the tier, preset and percentages it opened with; later changes or a deleted preset do not affect it. Only the warning time and the wait for players use the settings when it is scheduled. Deleting a preset moves the tiers that use it to "Default". Turned off after a fund is full, that horde still starts.
[/list]
[table]
[tr][th]Tier (default)[/th][th]Preset[/th][th]Price[/th][th]Toughness[/th][th]Minutes per wave[/th][/tr]
[tr][td]normal (Normal)[/td][td]Default[/td][td]600[/td][td]1[/td][td]The preset's (15)[/td][/tr]
[tr][td]hard (Hard)[/td][td]Default[/td][td]1,200[/td][td]2[/td][td]20[/td][/tr]
[tr][td]nightmare (Nightmare)[/td][td]Default[/td][td]2,500[/td][td]3[/td][td]25[/td][/tr]
[/table]
[list]
[*] [b]Other defaults[/b]: smallest pledge 50, 1 a day at most, 50% most paid back, 10% back on a clear, 30 min fund time limit, 15 min warning, 60 min wait for players.
[/list]
[h3]Server-wide donation[/h3]
[list]
[*] [b]Fields[/b]: "Players can donate points (server-wide)" (off by default), target (points), smallest donation, weekday and time of the horde (sandbox time zone), preset, toughness, warning and wait-for-players minutes. Defaults: 10,000 points, 10, Saturday 21:00, "Default" preset, toughness 3, warning 30, wait 60.
[*] [b]Cap[/b]: that horde pays at most the preset's cap × toughness, which must be under the target, or Apply refuses it.
[*] [b]After a round fills[/b]: its horde keeps the toughness, target, warning and wait from then and still comes if the donation is turned off; only the preset's id is kept, so changes to that preset's content apply. Deleting the preset moves it to "Default".
[*] [b]Not counted per day[/b]: sponsored and donation hordes do not count toward the automatic hordes per day.
[/list]
=== ⚙️ Settings file config.json
You can edit admin settings (except timed events and season length) without joining. Check History or the console's settings files: line. Paths start in the server's user folder (~/Zomboid, %USERPROFILE%\Zomboid on Windows, or the folder set with -cachedir).
mod_storage/minidoracatquestfor42/MinidoracatQuest/<server name>/ (42.23.0 and later)
Old location Lua/MinidoracatQuest/<server name>/ (42.22.2 and earlier): copied to the new location the first time it is needed after the upgrade, then only a backup.
In single player replace the last folder with sp_<save name>, for example sp_Riverside/config.json.
[table]
[tr][th]File[/th][th]Use[/th][/tr]
[tr][td]config.json[/td][td]The settings that differ from the defaults; edit this one[/td][/tr]
[tr][td]defaults.json[/td][td]Read-only: every default value, written the same way as config.json, so you can copy a block over and change it; rewritten at each start[/td][/tr]
[tr][td]status.json[/td][td]Read-only: the result of the last read or write (time, success, the line or field with the error)[/td][/tr]
[/table]
[list]
[*] [b]Applies within about a minute[/b]: the server reads the file every 60 seconds; when the text changed it checks and applies it and records a change "Applied from config.json", which you can undo in the panel. Edits made while the server is down apply at the next start.
[*] [b]Write only what you change[/b]: anything not written uses the default; removing a whole group (for example "exchange") puts that group back to the defaults. Lists such as tiers or the goal rotation are always written whole; so are achievement titles: a tier left out has no title.
[*] [b]An error stops the whole file[/b]: with broken JSON, a value out of range or a misspelt name, the current settings stay; status.json, the server console and the panel's History tab show the line where the JSON stopped or the field with the error (for example daily.pool.d_kill.target).
[*] [b]Apply and undo[/b] overwrite manual edits not yet read. To reset, write {} instead of deleting the file. A config.json.kept.txt or .bad.txt beside it holds settings the upgrade did not use; to use them, paste the text into config.json.
[*] [b]When the file applies while the panel is open[/b]: an open admin panel switches to the new settings. Changes not applied yet that touch a setting the file changed are refused at Apply and dropped (the bar says how many), so make them again on the reloaded settings; changes to other settings apply as usual. An Undo on the History tab after that is refused and reloads the same way. The same happens when another admin changes settings in the panel.
[*] [b]Not in the panel[/b]: leaderboards (boards), community goal rotation (goal.rotation), newcomer title and days (newbie.title, newbie.days) change only in this file.
[*] [b]Hordes (hordes)[/b]: every setting of the Hordes tab: enabled, windows (up to 8 {days, from, to, chance, preset, leadMin, waitMin}: days such as "12345", 1 = Monday; from and to "HH:MM"; chance per hour; preset = the id of the window's preset; always written whole), maxPerDay, resumeMin (minutes after a server start before a horde from before the restart starts a wave, 0 to 60), corpses ({max, afterMin}: horde corpses kept at most, 0 to 5000, 0 = none removed; minutes after the end before the rest go, 0 to 240), presets (preset id to preset, up to 8, default is always there; an id starts with a letter and has only letters, digits, _ and -; each has name, waves (up to 10 {base, perPlayer}, perPlayer = % of base per extra player; always written whole), kinds (kind id to weight; built in: vanilla, runner), points (kind id to points per kill; a kind left out pays like vanilla), hp (kind id to toughness, 0.1 to 10), limitMin, restSec, maxAlive, cap), spots (up to 32 {name, x, y, z}, always written whole). A window whose preset does not exist, or a preset name that is blank (default may be) or shared, stops the whole file. Keys left out of a preset other than default (except name and hp) are filled from the defaults on read and written back at the next start; no hp means 1× for all. Ranges and an example are in the GitHub README.
[*] [b]Uses for points (shop)[/b]: swap ({enabled, pts, perDay}: price per paid swap 1-10000, at most 1-10 a day), shield ({enabled, pts, perWeek}: price of a shield day 1-10000, bought at most 1-7 times a week), titles ({enabled, season, list}: list = the prices of the four titles spend_1 to spend_4, 1-100000 each; season = the season title's price 0-100000, 0 = not sold), color ({enabled, pts, days}: title colour price 1-100000, lasting 1-90 days). Turning one off ("enabled": false) keeps the titles and shield days players already bought.
[*] [b]Sponsored hordes (hordes.paid)[/b]: {enabled, minPledge, fundMin, maxPerDay, rewardPct, backPct, tiers, leadMin, waitMin}, off by default. minPledge 1-10000, fundMin 5-240, maxPerDay 1-24 (apart from hordes.maxPerDay), rewardPct 0-90 (0 = no points), backPct 0-50 (% back to each sponsor on a clear; rewardPct + backPct at most 90), leadMin 0-120, waitMin 1-240. tiers: 1 to 4 {name, preset, pts, hp, limitMin}, always written whole: name up to 32 characters, may be blank, no two alike; preset must be in presets; pts 100-100000, never below the tier before; hp 0.1-10; limitMin 1-120, left out = the preset's.
[*] [b]0.7.0 sponsor settings[/b]: hordes.paid's pts and preset became tiers. A file still written that way is converted at start into one tier (name normal, hp 1) and written back at the next start; a rewardPct of 81-90 gets backPct = 90 - rewardPct.
[*] [b]Server-wide donation (donate)[/b]: {enabled, target, min, day, time, preset, hp, leadMin, waitMin}, off by default. target 100-10000000, min 1-10000, day 1-7 (1 = Monday), time "HH:MM" (sandbox time zone), preset must be in presets, hp 0.1-10, leadMin 0-120, waitMin 1-240; while on, the preset's cap × hp must be under target.
[*] [b]Squad contracts (contracts)[/b]: {enabled, returnPct, bonusPct, sharePct, perDay, joinMin, minSize, maxSize, maxActive, list}. returnPct, bonusPct, sharePct 0-100 (returnPct + bonusPct at most 95), perDay 1-20, joinMin 1-60, minSize 2-6, maxSize 2-12 (not below minSize), maxActive 1-50; list holds hunt, melee and long, each {enabled, perMember, limitMin, stake}: perMember 1-100000, limitMin 5-600, stake 1-100000.
[*] [b]Older horde settings[/b]: 0.2.0's from, to, chance, count, perZombie and split are gone, and waves, kinds, points, time limits and the like moved from hordes into presets. A file still written the old way is converted at start or on the next read and written back at the next start: from/to/chance become one window on every day, count becomes one wave of its middle value that does not grow with players, perZombie becomes every kind's points, and split is dropped; these settings become the "Default" preset (presets.default), and leadMin and waitMin go into every window. An old key is kept, not moved or dropped, when its new key is already in the file (say a window has its own leadMin and hordes has one too) or its value was not valid before either (say "leadMin": false); then the file is not applied and status.json names that key, so fix it by hand.
[*] [b]Restoring a world save[/b]: the server applies config.json at start, so the settings follow the file, not the older save.
[*] [b]Settings from the 4-tier days still work[/b]: an achievement whose tiers list has 4 numbers keeps 4 tiers; a pts list of 4 numbers (points changed, tiers not) pays the default 80 for tier 5.
[/list]
Example: the daily quest "Kill N zombies" (d_kill) gets a target of 30 to 60 and 20 points, the "Zombie Slayer" achievement (zombie_kills) gets doubled thresholds, and the exchange rate becomes 1 point for 2 Survivor Coins:
[code]{
  "achievements": {
    "zombie_kills": { "tiers": [200, 2000, 10000, 40000, 100000] }
  },
  "daily": {
    "pool": {
      "d_kill": { "target": [30, 60], "pts": 20 }
    }
  },
  "exchange": { "rate": 2 }
}[/code]
=== ⚙️ Season settings and payout
{{img:09-admin-season-en.jpg}}
[h3]Changing the season length[/h3]
[list]
[*] [b]Range[/b]: 7-180 days, real time.
[*] [b]How to change it[/b]: type the days, press "Preview", check the new season end, then press "Apply" under the preview. The new end must be at least 24 hours away.
[*] [b]Applies now[/b]: it changes the current season at once and cannot be undone from the change history.
[/list]
[h3]Season end and payout[/h3]
[olist]
[*] [b]Freeze[/b]: ranks freeze at the season end and a new season starts at once.
[*] [b]Review[/b]: the admin page lists the frozen ranks; accounts with anomalies are only flagged, never excluded automatically. Players who are not on that list but are #1 on another board come after it, with "-" as their rank.
[*] [b]Exclude[/b]: press "Exclude from rewards" on a row and write a reason; "Include again" puts them back. These buttons act at once. An excluded player does not get the title for #1 on another board either, and it does not pass to #2.
[*] [b]Pay[/b]: press "Confirm and pay..." and confirm again; payouts cannot be undone.
[*] [b]Automatic payout[/b]: if nobody acts within 24 hours, the frozen list minus excluded accounts is paid automatically.
[/olist]
[list]
[*] [b]Season rewards[/b]: on the "Season" tab, set the points for 1st, 2nd-3rd and 4th-10th place and for taking part, the points needed to take part, and whether first place on other boards gets a title.
[*] [b]History[/b]: the last 12 seasons with dates, top 10 and first place on each board.
[*] [b]Achievement points do not count toward season rank[/b] (off by default): when on, points from newly unlocked achievements still go to the balance (spendable and exchangeable) and still count toward all-time points and the All-time board, but not toward points earned this season: the rank on the season's overall board, the top 10 rewards and titles and the participation reward ignore them. It starts the moment it is applied: points already counted are not taken back, and turning it off does not add the ones left out. To keep a whole season fair, turn it on right after a new season starts. Other boards are not affected. While it is on, the season's overall board and the achievements page say so in one line.
[*] [b]A death clears this season's results[/b] (off by default): when on, any death of a player's character (hordes included) sets that player's season stats and season points to zero at once: every season board counts them from 0, and the season rank and the participation reward only look at points earned after the death. Not touched: the points balance (still spendable and exchangeable), all-time stats and boards, unlocked achievements and titles, quest progress, the streak. What is cleared cannot be restored; the player gets a notice on death and the season boards say so at the top.
[/list]
=== ⚙️ Economy integration
[list]
[*] [b]Registers itself[/b]: once the server is up, this mod registers with the Economy mod as the integration source "Quests & Achievements" and pays in Survivor Coins.
[*] [b]The limit you must set[/b]: the Economy mod gives every integration source a daily mint limit of 0 by default, shared by all players on the server. Open the Economy admin's "Integration sources" page and set the "Daily issue cap" for Quests & Achievements; until you do, every exchange is queued and nothing is paid.
[*] [b]Choosing the limit[/b]: roughly players who exchange per day × per-player daily limit × rate; the estimate on this mod's "Points" admin tab helps.
[*] [b]Queue and retries[/b]: an exchange is queued when the allowance is used up, it is rate-limited, or the Economy mod is not ready or does not answer; retry times and refunds are under "Points".
[*] [b]Day change[/b]: follows the Economy mod, see "Sandbox options and defaults".
[*] [b]Version mismatch[/b]: Exchanges require a version of Economy that uses server login names. If you update only Quests & Achievements, exchanges pause. If points were already deducted, the exchange stays in the queue and resumes under its original transaction ID once Economy is updated. You do not need to submit it again.
[/list]
=== ⚙️ Data and backups
[table]
[tr][th]Contents[/th][th]Location[/th][/tr]
[tr][td]Setting overrides, seasons, server-wide quest and server goal, timed events, hordes (the current one and the last 20 results, each with everyone's kills, players joined, MVPs and deaths), horde funds, the server-wide donation, squad contracts, audit (last 500)[/td][td]Global ModData shared table MinidoracatQuest in the world save[/td][/tr]
[tr][td]Each account's stats, quests, points, achievements, titles, preferences, tracked items, exchange queue and recent points history[/td][td]Global ModData account tables MinidoracatQuest_A00-A15 (16 tables)[/td][/tr]
[tr][td]Daily event log (one line per event)[/td][td]Same folder, events-YYYYMMDD.json, one per day[/td][/tr]
[tr][td]The admin panel settings file, every default value, the result of the last read[/td][td]Same folder, config.json, defaults.json, status.json[/td][/tr]
[tr][td]Audit log[/td][td]*_MinidoracatQuest.txt in Zomboid/Logs[/td][/tr]
[/table]
[list]
[*] [b]17 Global ModData tables[/b]: backed up and rolled back with the world save; they hold no Steam accounts or private data.
[*] [b]Upgrade[/b]: start the server as usual; there is nothing to move, merge or set. Settings are copied at startup, today's events on the first write that day. Old files stay in place. Archive earlier daily logs yourself. Never add both copies of the same day together.
[*] [b]The old version already ran on 42.23[/b]: both folders then hold files with the same name. Start the server as usual here too; a server that 42.23.0-0.10.1 to 0.11.1 had paused recovers by itself. Events go on in the new folder's file (the first half of that day is in the old folder), horde numbers continue from the highest one, and the settings in effect are kept. The old folder is never changed.
[*] [b]Backups and rollback[/b]: stop the server and back up server accounts, the world and both folders, including the files ending in .migrated.txt. A game rolled back to 42.22.2 or earlier reads the old folder again: first restore the latest files to the old location with the matching world save. A later upgrade does not read the old folder again, so carry over the records and settings made meanwhile yourself.
[/list]
=== ⚙️ For mod authors
Other mods can add stats, achievements, daily quests, Professions leaderboards and horde kinds on the server through MinidoracatQuest.v1. For a full example and field limits, see "給其他 MOD 的 API" (API for other mods) in the GitHub README:
https://github.com/Minidoracat/MinidoracatQuestFor42#給其他-mod-的-api
[list]
[*] [b]Detect[/b]: use it only when MinidoracatQuest.v1 exists and API_MAJOR == 1; skip it when the mod is not installed.
[*] [b]Register[/b]: call registerPack in OnServerStarted (multiplayer) or OnGameStart (single player); register again on every server start.
[*] [b]Report progress[/b]: on the server with pack.add(player, statId, n); clients have no way to report progress.
[*] [b]Limits[/b]: per mod 32 stats, 64 achievements and 32 quests; 50 pack.add calls per tick; n up to 1000.
[*] [b]Translations[/b]: names use translation keys your mod ships, so clients need your mod too.
[*] [b]Admins[/b]: can tune or disable your achievements and quests in the admin panel like any other.
[*] [b]Horde kinds[/b]: registerHordeKind (from API_REVISION 2; check with type that it is a function) registers a kind of zombie; your mod only spawns them, this mod handles timing, counting and clearing. 8 kinds per mod, 32 in all; a new kind's weight starts at 0 until an admin adds it from the Hordes tab's dropdown, and until it has points of its own a kill pays what a regular zombie pays. The toughness an admin sets in a preset multiplies the health you set (up to 30; 1× leaves it alone). When the zombies it takes die, their corpses and everything on them are removed by the host's Horde corpses settings, so spawn should return only the zombies it just spawned; if your kind carries special loot, tell hosts in your description.
[*] [b]Your own build flow[/b]: built(player) (from API_REVISION 3; check with type that it is a function). If your mod puts things into the world through its own flow, call it once on the server after the build is done and the materials are taken: it counts as 1 build (achievement, daily and weekly quests, leaderboard), at most 30 a minute. Do not call it for builds that took no materials. Recipes that go through vanilla building need no call; this mod counts them itself.
[*] [b]Spawned zombies[/b]: only appearance, health, walk type and speed and some state flags of a server-spawned zombie reach clients, so set them when you spawn it; strength, sight and hearing are worked out on each computer, and modData does not sync. The engine reuses zombie objects without clearing useless from their last life (such a zombie ignores sounds and players), so call setUseless(false) at spawn if your kind should be drawn in.
[/list]
=== ⚠️ Known limitations
[list]
[*] [b]Anonymity only applies on this mod's leaderboard screens[/b]: the game lets clients read the save's shared data, so a modified client can see who is anonymous and every account's points.
[*] [b]The character who finishes an action comes from the client[/b]: which character crafting, building, repairs or fishing are credited to follows the character the client sent in the vanilla action; the server still checks the primary player's login name and applies per-minute limits.
[*] [b]Distance is a straight line per minute[/b]: detours and back-and-forth count less; only the driver earns driving distance, not passengers; a jump too large for one minute (teleport) is ignored.
[*] [b]Per-minute limits[/b]: for stats that have a limit, anything above it does not count; personal bests have none.
[*] [b]Corpses burnt on a campfire do not count[/b]: a campfire burns corpses on its square, but nobody can be credited with it; clearing corpses counts burials and corpses burnt with petrol and a lighter.
[*] [b]Split screen[/b]: players 2-4 do not earn progress; the tracker panel and head titles are for player 1 only.
[*] [b]Head titles can be one square off[/b]: when the server shows names only on mouse-over (the vanilla default) and you point at a wall or a tall object, the place that brings up the title can be one square off from the one that brings up the vanilla name.
[*] [b]Chat titles[/b]: only lines that arrive while the author wears a title get one; a title changed or taken off later does not always update lines already shown. A mod that rewrites the whole vanilla chat window may keep them from appearing.
[*] [b]A crash sets progress back[/b]: every Quest record returns to the last world save. Vanilla does not save on a timer (SaveWorldEveryMinutes 0), so hosts should set it to 15 to 30 minutes.
[*] [b]Wild zombies near the spot come too[/b]: a horde's sound reaches at most 49 tiles, and wild zombies that hear it walk in as well; they do not count for the horde.
[*] [b]Removed zombies can linger for a few seconds[/b]: when time runs out or an admin stops a horde, the closest player may still see them for up to about 8 seconds.
[*] [b]Horde deaths do not look at the cause[/b]: a bite, a fall and bleeding all count for the death notice and the results. At most 50 deaths are kept per horde.
[*] [b]Multiplayer logins[/b]: sign in to the same server account from another Steam account to keep your progress, spending rights and notifications; different server logins keep separate quests and points. Leave the old identity.txt in your backups; there is nothing to verify or move.
[*] [b]Keep login names private to their owners[/b]: do not reassign a deleted login. Recreating it can give the new player the original progress. Lua cannot always confirm the original login when respawning or using Host. If the name changes during play, reconnect.
[*] [b]Event logs keep growing[/b]: see "Data and backups".
[/list]
=== ❓ FAQ
[h3]My quest is not advancing?[/h3]
[list]
[*] Progress counts from the moment the quest appears; earlier play does not count.
[*] Split screen players 2-4 do not earn progress.
[*] Burning a corpse counts only when the fire starts: with fire turned off on the server, in a safehouse that does not allow fire, on water or on a square already burning, the petrol and the lighter are used but it does not count.
[*] Eggs count only when taken with "Grab Eggs" from a henhouse nest box; milking and shearing count when the action ends by itself after taking some (the animal has no more milk or wool, the container is full, or the animal gets scared and runs off), not when you cancel it.
[*] On a multiplayer server, if you see "Your identity could not be verified", rejoin the server; if it continues, contact an admin.
[/list]
[h3]Does single player have leaderboards?[/h3]
[list]
[*] Yes. The boards list only you, for this save; seasons still end and pay points and titles.
[*] Squad contracts and title colours need multiplayer. Survivor Coins need a dedicated multiplayer server with the Economy mod; a game you Host yourself does not work.
[/list]
[h3]I added the mod to an old save. Does my earlier progress count?[/h3]
[list]
[*] Your current character's zombie kills, days survived in this life and skill levels are imported the first time each account appears, and matching achievements unlock quietly; for a character without zombie kills, the days without a kill count too. Everything else counts from the day the mod is added.
[*] Points from imported achievements only go to "earned all-time"; they do not count for the season and cannot be exchanged.
[*] If the character has already survived 24 in-game hours or killed 5 zombies, the newcomer quests are skipped.
[/list]
[h3]What happens if I remove the mod?[/h3]
[list]
[*] The mod adds no items, buildings or recipes, so removing it does not break the save.
[*] Progress stays in the save and the server folder and comes back when you reinstall. Kills and other counts made while it is removed are not added; skill levels and the days your current character has survived may still raise your personal bests afterwards.
[/list]
[h3]My exchange keeps saying "Queued"?[/h3]
[list]
[*] The Economy mod's daily limit for this mod is 0 by default; the host must set it on the Economy admin's "Integration sources" page.
[*] When the limit is used up, the coins are paid automatically later; you do not need to exchange again.
[/list]
[h3]Does spending points lower my rank?[/h3]
[list]
[*] No. Ranks use points earned; spending only takes from your balance.
[/list]
[h3]What if a horde fund is not filled?[/h3]
[list]
[*] Everyone gets all their points back, offline players too; the time limit and the other refunds are under "Sponsored hordes and server-wide donation".
[/list]
[h3]I cannot see sponsored hordes or a use for points?[/h3]
[list]
[*] Sponsored hordes and the server-wide donation are off by default: an admin turns them on under "Admin > Hordes", and the server needs a horde spot. The host can also turn the other uses off one by one; the Points page lists only the ones this server has on.
[/list]
[h3]Why can I not see squad contracts?[/h3]
[list]
[*] Squad contracts are only on multiplayer servers; single player has no such page.
[*] On a multiplayer server the host may have turned them off ("Players can start squad contracts" under "Admin > Points").
[/list]
[h3]Where does the stake go when a contract is not met?[/h3]
[list]
[*] It is lost: it is not given to anyone or turned into another reward.
[*] Even a met contract does not return the whole stake (numbers under "Squad contracts"): it is a way to spend points, not a shortcut to earn them.
[/list]
[h3]When is the daily reset?[/h3]
[list]
[*] The top of the Daily quests page shows the time left. Without the Economy mod it follows the sandbox time zone and daily reset hour; with it, the Economy mod's daily reward reset.
[/list]
[h3]I am anonymous. Can others still see me?[/h3]
[list]
[*] Other players do not see your name or title on this mod's leaderboards or in server-wide notices; admins do. A modified client can also read the save data; see "Known limitations".
[/list]
[h3]The horde never appears?[/h3]
[list]
[*] After the start time, a wave only comes once someone is within 30 tiles of the spot, and the same goes for every later wave; the zombies then walk in from 30 to 40 tiles away (in very heavy rain they appear right at the spot).
[*] Admins: automatic hordes are off by default and need at least one spot; "Admin > Hordes" shows today's count and the next roll.
[/list]
[h3]How do I become an admin?[/h3]
[list]
[*] Multiplayer: your server role name must be in the "Admin roles" sandbox option (admin by default). In single player you are always an admin.
[*] Hosting from the Host menu: the game does not make you an admin by itself, so the Admin page is missing. Type /setaccesslevel "your name" admin in chat and it appears.
[/list]
=== 💬 Feedback
[list]
[*] [b][url=https://github.com/Minidoracat/MinidoracatQuestFor42/issues]GitHub Issues[/url][/b]
[*] [b][url=https://discord.gg/Gur2V67]Discord community[/url][/b]: when reporting, please include
[list]
[*] Game mode (single player / multiplayer)
[*] What happened and the steps to reproduce it
[*] Error messages (if any)
[/list]
[/list]
