-- MinidoracatQuestFor42 - daily quests (preferences), shared quest, swaps, streak, weekly quests,
-- community goal, newbie steps and timed events (server authority, contract 5.8).
if isClient() then return end

MinidoracatQuest = MinidoracatQuest or {}
local MQ = MinidoracatQuest
require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Util"
require "MinidoracatQuest/Catalog"
require "MinidoracatQuest/Store"
require "MinidoracatQuest/Clock"
require "MinidoracatQuest/Config"
require "MinidoracatQuest/Stats"
require "MinidoracatQuest/Points"
require "MinidoracatQuest/EventLog"
require "MinidoracatQuest/Sync"
require "MinidoracatQuest/Server"
require "MinidoracatQuest/Balance"

local first = MQ.Quests == nil
local Q = MQ.Quests or {}
MQ.Quests = Q

local DAY = 86400000
local INACTIVE_MS = 30 * DAY        -- C32: drop day/week scratch after 30 days offline
-- contract 4.1: without preferences the three slots draw from these groups in order
Q.GROUPS = MQ.Contract.THEME_GROUPS
-- quest-type stats fed here (ids owned by Catalog; skipped when Catalog has no such stat)
Q.STAT = { daily = "quest.daily", weekly = "quest.weekly", streak = "streak.best", goal = "goal.done" }

local function code(name) return MQ.Contract.CODE[name] end
-- admin report day counters (Report.lua loads after this file)
local function report(field, key, n)
    if MQ.Report then MQ.Report.add(field, key, n) end
end

-- Feed a quest-type stat if the catalog defines it (Stats.add re-enters the listeners; these
-- stats are never daily/weekly targets, so the recursion stops after one level).
function Q.feed(user, id, n, isMax)
    if not MQ.Stats.def(id) then return end
    if isMax then MQ.Stats.max(user, id, n) else MQ.Stats.add(user, id, n) end
end

-- ---------- keys (hot path: no strings built while the day lasts) ----------

local cur = { dayStart = 0, dayEnd = 0, weekEnd = 0 }

function Q.keys(now)
    if now >= cur.dayEnd or now < cur.dayStart then
        cur.day = MQ.Clock.dayKey(now)
        cur.dayEnd = MQ.Clock.nextResetMs(now)
        cur.dayStart = cur.dayEnd - DAY
        cur.week = MQ.Clock.weekKey(now)
        cur.weekEnd = MQ.Clock.weekResetMs(now)
    end
    return cur.day, cur.week
end

-- ---------- pools ----------

local function packList(field)
    local ids, out = {}, {}
    for modId in pairs(MQ.Packs or {}) do ids[#ids + 1] = modId end
    MQ.Util.sort(ids, function(a, b) return a < b end)
    for _, modId in ipairs(ids) do
        for _, t in ipairs(MQ.Packs[modId][field] or {}) do out[#out + 1] = t end
    end
    return out
end

-- Enabled templates in a stable order: Catalog first, then packs by modId.
local function pool(list, overrides, packs)
    local out = {}
    overrides = overrides or {}
    for _, t in ipairs(list or {}) do
        local o = overrides[t.tid]
        if not (o and o.enabled == false) then out[#out + 1] = t end
    end
    for _, t in ipairs(packs or {}) do
        local o = overrides[t.tid]
        if not (o and o.enabled == false) then out[#out + 1] = t end
    end
    return out
end

function Q.dailyPool(cfg) return pool(MQ.Catalog.daily, cfg.daily.pool, packList("quests")) end
function Q.weeklyPool(cfg) return pool(MQ.Catalog.weekly, cfg.weekly.pool) end

-- Owner 2026-10-27: an xp.<Perk> daily goes only to a player whose skill has a profession or trait XP boost and is
-- below level 10. At 10 the engine gives no XP and fires no AddXP (42.21.0 IsoGameCharacter.java:17455-17456);
-- without a boost most skills get x0.25 (:17464-17479; the engine spares a few such as Fitness and Strength, the owner's
-- rule does not). nil player (not online) = not eligible.
function Q.xpEligible(player, perkName)
    if player == nil then return false end
    local perk = Perks.FromString(perkName)
    if perk == nil or perk == Perks.None or perk == Perks.MAX then return false end
    return player:getXp():getPerkBoost(perk) >= 1 and player:getPerkLevel(perk) < 10
end

-- "xp.<Perk>" -> perk name; nil for any other stat (xp.total is no perk)
local function xpPerk(stat)
    local perk = string.match(stat, "^xp%.(.+)$")
    if perk == "total" then return nil end
    return perk
end

-- the daily pool without the xp.<Perk> templates player may not get (pickT then falls back within the theme)
local function playerPool(cfg, player)
    local out = {}
    for _, t in ipairs(Q.dailyPool(cfg)) do
        local perk = xpPerk(t.stat)
        if perk == nil or Q.xpEligible(player, perk) then out[#out + 1] = t end
    end
    return out
end

local function diffMult(cfg)
    local m = cfg.difficulty and cfg.difficulty.mult
    return type(m) == "number" and m > 0 and m or 1
end
Q.diffMult = diffMult

-- rng nil = middle of the range (shared quest)
local function rollTarget(t, o, rng, mult)
    local range = (o and o.target) or t.target
    local a = range[1]
    local b = range[2] or a
    local step = t.step or 1
    local n = math.floor((b - a) / step)
    if n < 0 then n = 0 end
    local v = a + step * (rng and rng:int(0, n) or math.floor(n / 2))
    v = math.floor(v * mult / step + 0.5) * step
    if v < 1 then v = 1 end
    return v
end

-- alts: themes the slot may use when its own theme has nothing left (the other preferred themes, or the slot's
-- group), before any theme. Without it a preferred slot whose theme the shared quest used up went to a random theme.
local function pickT(list, theme, rng, used, alts)
    local c = {}
    for _, t in ipairs(list) do
        if t.theme == theme and not used[t.stat] then c[#c + 1] = t end
    end
    if #c == 0 and alts then
        local ok = {}
        for _, th in ipairs(alts) do ok[th] = true end
        for _, t in ipairs(list) do
            if ok[t.theme] and not used[t.stat] then c[#c + 1] = t end
        end
    end
    if #c == 0 then
        for _, t in ipairs(list) do
            if not used[t.stat] then c[#c + 1] = t end
        end
    end
    if #c == 0 then return nil end
    return c[rng:int(1, #c)]
end

local function newQuest(t, target, pts, now)
    return { tid = t.tid, stat = t.stat, theme = t.theme, target = target, prog = 0, pts = pts,
        state = "active", startMs = now }
end

local function dailyPts(cfg, t)
    local o = cfg.daily.pool and cfg.daily.pool[t.tid]
    if o and type(o.pts) == "number" then return o.pts end
    if type(t.pts) == "number" then return t.pts end      -- pack quests carry their own points
    return t.rare and cfg.daily.rarePts or cfg.daily.pts
end

-- LIMIT.PREF_SLOTS (two) slots from the player's themes and one from all themes; else one per group (contract 4.1).
function Q.slots(prefs, rng)
    local U = MQ.Util
    if prefs and #prefs > 0 then
        local out = {}
        for i = 1, 3 do out[i] = U.pick(i <= MQ.Contract.LIMIT.PREF_SLOTS and prefs or MQ.Contract.THEMES, rng) end
        return out
    end
    return { U.pick(Q.GROUPS[1], rng), U.pick(Q.GROUPS[2], rng), U.pick(Q.GROUPS[3], rng) }
end

-- the themes slot i may fall back to (see pickT); nil = any theme
local function slotAlts(prefs, i)
    if prefs and #prefs > 0 then return i <= MQ.Contract.LIMIT.PREF_SLOTS and prefs or nil end
    return Q.GROUPS[i]
end

-- ---------- shared quest (seeded by the day only) ----------

function Q.sharedToday(day, cfg)
    local root = MQ.Store.root()
    local s = root.shared
    if s and s.day == day then return s end
    s = { day = day, done = 0 }
    local list = {}
    -- an xp.<Perk> template never: one quest for everyone, but only some may get it (Q.xpEligible); built-in ones say
    -- shared = false, pack quests carry no such flag
    for _, t in ipairs(Q.dailyPool(cfg)) do
        if t.shared ~= false and xpPerk(t.stat) == nil then list[#list + 1] = t end
    end
    if #list > 0 then
        local rng = MQ.Util.rng(MQ.Util.hash(day))
        local t = list[rng:int(1, #list)]
        local o = cfg.daily.pool and cfg.daily.pool[t.tid]
        s.tid, s.stat, s.theme = t.tid, t.stat, t.theme
        s.target = rollTarget(t, o, nil, diffMult(cfg))
        s.pts = cfg.daily.sharedPts
    end
    root.shared = s
    return s
end

-- ---------- generation ----------

-- the day's quests count as given (Balance, report) once the player can see them
local function countGiven(d, now)
    local n = 0
    for i = 1, 4 do
        local q = d.quests[i]
        if q then
            MQ.Balance.given(q.tid, now)
            n = n + 1
        end
    end
    d.offline = nil
    report("dGiven", nil, n)
end

-- player nil: drawn while the player is away (a goal or season payout feeds stats to offline accounts). Such a day
-- has no xp daily and is not counted as given yet (day.offline): Q.ensure draws it again once the player is online,
-- unless a quest made progress first (Q.onStat counts it then and keeps it).
local function genDay(acc, user, day, now, cfg)
    local player = MQ.Net.playerOf(user)
    local list = playerPool(cfg, player)
    local mult = diffMult(cfg)
    local rng = MQ.Util.rng(MQ.Util.hash(user .. "|" .. day))
    local used, quests = {}, {}
    local sh = Q.sharedToday(day, cfg)
    if sh.stat then used[sh.stat] = true end
    for i, theme in ipairs(Q.slots(acc.prefs, rng)) do
        local t = pickT(list, theme, rng, used, slotAlts(acc.prefs, i))
        if t then
            used[t.stat] = true
            quests[i] = newQuest(t, rollTarget(t, cfg.daily.pool and cfg.daily.pool[t.tid], rng, mult), dailyPts(cfg, t), now)
        end
    end
    if sh.stat then
        quests[4] = { tid = sh.tid, stat = sh.stat, theme = sh.theme, target = sh.target, prog = 0, pts = sh.pts,
            state = "active", shared = true, startMs = now }
    end
    acc.day = { key = day, quests = quests, swaps = cfg.daily.swapsPerDay, paid = 0, done = 0, offline = true }
    if player then countGiven(acc.day, now) end
end

local function genWeek(acc, user, week, now, cfg)
    local list = Q.weeklyPool(cfg)
    local mult = diffMult(cfg)
    local rng = MQ.Util.rng(MQ.Util.hash(user .. "|" .. week))
    local used, quests = {}, {}
    for i = 1, cfg.weekly.count or 3 do
        local g = Q.GROUPS[(i - 1) % 3 + 1]
        local t = pickT(list, MQ.Util.pick(g, rng), rng, used, g)
        if not t then break end
        used[t.stat] = true
        local o = cfg.weekly.pool and cfg.weekly.pool[t.tid]
        quests[#quests + 1] = newQuest(t, rollTarget(t, o, rng, mult), o and o.pts or cfg.weekly.pts, now)
        MQ.Balance.given(t.tid, now)
    end
    acc.week = { key = week, quests = quests, goalPart = 0 }
    report("wGiven", nil, #quests)
end

-- ---------- streak (C23) ----------

-- shield / shieldWeek / shieldN (Shop.buyShield) are absent until the first purchase
local function streakOf(acc)
    local s = acc.streak
    if not s then
        s = { days = 0, best = 0, graceUsed = false, paid = {} }
        acc.streak = s
    end
    s.paid = s.paid or {}
    s.marks = s.marks or {}
    return s
end
Q.streakOf = streakOf

local function mark(s, day, what, now)
    s.marks[day] = what
    local oldest = MQ.Clock.dayKey(now - 8 * DAY)
    local stale = {}
    for k in pairs(s.marks) do
        if k < oldest then stale[#stale + 1] = k end
    end
    for _, k in ipairs(stale) do s.marks[k] = nil end
end

local function countDay(acc, user, s, day, now, cfg, what)
    s.days = (s.days or 0) + 1
    s.last = day
    if s.days > (s.best or 0) then s.best = s.days end
    mark(s, day, what, now)
    Q.feed(user, Q.STAT.streak, s.best, true)
    for _, m in ipairs(cfg.streak.milestones or {}) do
        if s.days >= m.days and not s.paid[m.days] then
            s.paid[m.days] = true
            MQ.Points.award(acc, user, m.pts, "streak", m.days)
            if m.title then MQ.Store.grantTitle(acc, m.title, "streak:" .. m.days) end
            acc.unseen = (acc.unseen or 0) + 1
            MQ.EventLog.write("streak", user, { days = m.days, pts = m.pts })
            MQ.Sync.toast(user, { kind = "streak", days = m.days, pts = m.pts })
        end
    end
    MQ.Sync.dirty(user, "streak")
end

-- Day change: missed days are covered by the weekly grace (yesterday only, once per week) and then by shield days,
-- at most 2 days; when they cannot cover every missed day the streak resets and the shield is kept (plan
-- points-sinks 2026-11-12). Without a shield this is the old rule: one missed day with the grace free, else reset.
function Q.rollStreak(acc, user, now, cfg)
    local s = streakOf(acc)
    if (s.days or 0) == 0 or not s.last then return end
    local missed = {}
    for k = 1, 3 do
        local ms = now - k * DAY
        if MQ.Clock.dayKey(ms) <= s.last then break end
        missed[#missed + 1] = ms
    end
    if #missed == 0 then return end
    local wk = MQ.Clock.weekKey(missed[1])
    local grace = (cfg.streak.gracePerWeek or 0) > 0 and s.graceWeek ~= wk
    local need = #missed - (grace and 1 or 0)
    if #missed > 2 or need > (s.shield or 0) then
        s.days, s.paid = 0, {}
        MQ.Sync.dirty(user, "streak")
        return
    end
    for k = #missed, 1, -1 do   -- oldest first; missed[1] is yesterday
        local day = MQ.Clock.dayKey(missed[k])
        -- countDay feeds the best-streak stat, whose listener runs Q.ensure again before the day key moves: that
        -- inner roll already counted the days after this one
        if day > s.last then
            if k == 1 and grace then
                s.graceWeek, s.graceUsed = wk, true
                countDay(acc, user, s, day, now, cfg, "grace")
            else
                s.shield = s.shield - 1
                countDay(acc, user, s, day, now, cfg, "shield")
            end
        end
    end
end

-- ---------- newbie (C18, C35) ----------

-- every step this server lets players do is done: a step nobody can do here (sleeping with SleepAllowed off,
-- Catalog.statOn) does not hold the track (owner 2026-10-29)
local function newbieDone(nb)
    for i, step in ipairs(MQ.Catalog.newbie or {}) do
        if not nb.steps[i] and MQ.Catalog.statOn(step.stat) then return false end
    end
    return true
end

local function finishNewbie(acc, user, cfg)
    acc.newbie = nil
    MQ.Sync.dirty(user, "newbie")
    MQ.Points.award(acc, user, cfg.newbie.pts, "newbie", "newbie")
    if cfg.newbie.title then MQ.Store.grantTitle(acc, cfg.newbie.title, "newbie") end
    acc.unseen = (acc.unseen or 0) + 1
    MQ.Sync.toast(user, { kind = "newbie", pts = cfg.newbie.pts })
end

-- ---------- ensure ----------

function Q.ensure(acc, user, now)
    local day, week = Q.keys(now)
    local cfg = MQ.Config.get()
    local changed = false
    if not acc.day or acc.day.key ~= day then
        if acc.day then
            for i = 1, 4 do
                local q = acc.day.quests and acc.day.quests[i]
                if q and q.state == "active" then q.state = "expired" end
            end
        end
        Q.rollStreak(acc, user, now, cfg)
        genDay(acc, user, day, now, cfg)
        MQ.Sync.unpin(acc, user, "d", true)   -- tracker pins name yesterday's slots
        changed = true
        -- a new list (tid / target) is not in a delta, which only carries progress: an open window gets a full state
        MQ.Sync.dirty(user, "all")
    elseif acc.day.offline and MQ.Net.playerOf(user) ~= nil then
        -- drawn while away and still untouched (progress clears the flag): draw again now that xp dailies may come
        genDay(acc, user, day, now, cfg)
        MQ.Sync.unpin(acc, user, "d", true)
        MQ.Sync.dirty(user, "all")
        changed = true
    end
    if not acc.week or acc.week.key ~= week then
        Q.goalFor(week, now, cfg)
        genWeek(acc, user, week, now, cfg)
        MQ.Sync.unpin(acc, user, "w", true)
        changed = true
        MQ.Sync.dirty(user, "all")
    end
    local s = streakOf(acc)
    if s.graceWeek ~= week and s.graceUsed then s.graceUsed = false end
    local nb = acc.newbie
    if nb and (cfg.newbie.enabled == false or now - (nb.startMs or now) >= (cfg.newbie.days or 7) * DAY) then
        acc.newbie = nil
        changed = true
        MQ.Sync.dirty(user, "newbie")
    elseif nb and not MQ.Store.readOnly and newbieDone(nb) then
        -- only steps this server turned off are left (a track at 4/5 from before the sleep rule): finish it now.
        -- Not on a read-only store (newer schema): Points.award refuses there and the track would be spent unpaid
        finishNewbie(acc, user, cfg)
        changed = true
    end
    return changed
end

-- ---------- timed events (C9) ----------

function Q.eventMult(theme, now)
    local m = 1
    for _, e in ipairs(MQ.Store.root().events or {}) do
        if e.startMs <= now and now < e.endMs and (e.theme == "all" or e.theme == theme) and e.mult > m then
            m = e.mult
        end
    end
    return m
end

-- points a quest pays: the stored payout once done, otherwise base x the event multiplier now (same rounding)
function Q.questPts(q, now)
    if q.state == "done" then return q.got end
    return math.floor(q.pts * Q.eventMult(q.theme, now) + 0.5)
end

-- ---------- completion ----------

local function complete(acc, user, q, kind, now, cfg)
    local pts = Q.questPts(q, now)   -- before state = "done" (questPts returns the stored payout then)
    q.state, q.doneMs, q.prog, q.got = "done", now, q.target, pts
    MQ.Points.award(acc, user, pts, kind, q.tid)
    acc.unseen = (acc.unseen or 0) + 1
    MQ.Balance.done(q.tid, q.startMs, now)
    local week = kind == "week"
    MQ.EventLog.write(week and "week_done" or "quest_done", user, { tid = q.tid, pts = pts })
    MQ.Sync.toast(user, { kind = week and "week" or "quest", tid = q.tid, target = q.target, pts = pts })
    if week then
        report("wDone")
        Q.feed(user, Q.STAT.weekly, 1)
        return
    end
    report("dDone")
    local d = acc.day
    d.done = (d.done or 0) + 1
    if d.done == 1 then report("dPlayers") end
    if q.shared then
        local sh = MQ.Store.root().shared
        if sh and sh.day == d.key then sh.done = (sh.done or 0) + 1 end
    end
    Q.feed(user, Q.STAT.daily, 1)
    if d.done >= (cfg.streak.need or 3) then
        local s = streakOf(acc)
        if s.last ~= d.key then countDay(acc, user, s, d.key, now, cfg, "done") end
    end
end

local function advance(acc, user, list, stat, delta, kind, now, cfg, part)
    for i = 1, #list do
        local q = list[i]
        if q and q.state == "active" and q.stat == stat then
            q.prog = q.prog + delta
            MQ.Sync.dirty(user, part)
            if q.prog >= q.target then complete(acc, user, q, kind, now, cfg) end
        end
    end
end

function Q.onStat(acc, user, stat, delta, opts)
    if opts and opts.quiet then return end
    local now = MQ.Clock.now()
    Q.ensure(acc, user, now)
    local cfg = MQ.Config.get()
    local qs = acc.day.quests
    for i = 1, 4 do
        local q = qs[i]
        if q and q.state == "active" and q.stat == stat then
            if acc.day.offline and delta > 0 then countGiven(acc.day, now) end   -- progress keeps a day drawn while away
            q.prog = q.prog + delta
            MQ.Sync.dirty(user, "day")
            if q.prog >= q.target then complete(acc, user, q, q.shared and "shared" or "quest", now, cfg) end
        end
    end
    advance(acc, user, acc.week.quests, stat, delta, "week", now, cfg, "week")
end

-- ---------- community goal ----------

function Q.goalFor(week, now, cfg)
    local root = MQ.Store.root()
    local g = root.goal
    if g and g.week == week then return g end
    if g and g.reached and not g.paid then Q.payAll(g) end
    if not (cfg.goal and cfg.goal.enabled ~= false and cfg.goal.rotation and #cfg.goal.rotation > 0) then
        root.goal = nil
        root.weekTotals = { week = week, totals = {} }
        return nil
    end
    local rot = cfg.goal.rotation
    local wn = tonumber(string.match(week, "W(%d+)")) or 1
    local stat = rot[wn % #rot + 1]
    local lim = (cfg.goal.limits or {})[stat] or {}
    local lo, hi = lim.min or 1, lim.max or 1000000000
    local wt = root.weekTotals
    local last = nil
    if wt and wt.week == MQ.Clock.weekKey(now - 7 * DAY) and wt.totals then last = wt.totals[stat] end
    local target = lo
    if last then target = MQ.Util.clamp(math.floor(last * (cfg.goal.growth or 1)), lo, hi) end
    g = { week = week, stat = stat, target = target, progress = 0, pts = cfg.goal.pts, reached = false, paid = false,
        minContrib = math.max(lim.minContrib or 1, math.floor((last or 0) * 0.001)) }
    root.goal = g
    root.weekTotals = { week = week, totals = {} }
    return g
end

local function payOne(user, acc, g)
    acc.week.goalPaid = true
    MQ.Points.award(acc, user, g.pts, "goal", g.stat)
    acc.unseen = (acc.unseen or 0) + 1
    MQ.EventLog.write("goal_paid", user, { stat = g.stat, pts = g.pts })
    MQ.Sync.toast(user, { kind = "goal", stat = g.stat, pts = g.pts })
    MQ.Sync.dirty(user, "goal")
    Q.feed(user, Q.STAT.goal, 1)
end

function Q.payAll(g)
    g.paid = true
    MQ.Store.each(function(user, acc)
        local w = acc.week
        if w and w.key == g.week and not w.goalPaid and (w.goalPart or 0) >= g.minContrib then payOne(user, acc, g) end
    end)
end

function Q.onGoalStat(acc, user, stat, delta, opts)
    if opts and opts.quiet then return end
    local root = MQ.Store.root()
    Q.ensure(acc, user, MQ.Clock.now())
    local cfg = MQ.Config.get()
    local wt = root.weekTotals
    if wt and cfg.goal and cfg.goal.rotation then
        for _, s in ipairs(cfg.goal.rotation) do
            if s == stat then wt.totals[stat] = (wt.totals[stat] or 0) + delta break end
        end
    end
    local g = root.goal
    if not (g and g.stat == stat and acc.week.key == g.week) then return end
    g.progress = g.progress + delta
    acc.week.goalPart = (acc.week.goalPart or 0) + delta
    MQ.Sync.dirty(user, "goal")
    if g.reached then
        if not acc.week.goalPaid and acc.week.goalPart >= g.minContrib then payOne(user, acc, g) end
    elseif g.progress >= g.target then
        g.reached = true
        Q.payAll(g)
    end
end

function Q.onNewbieStat(acc, user, stat, delta, opts)
    local nb = acc.newbie
    if not nb or (opts and opts.quiet) then return end
    local cfg = MQ.Config.get()
    if cfg.newbie.enabled == false then return end
    local changed = false
    for i, step in ipairs(MQ.Catalog.newbie or {}) do
        if not nb.steps[i] and step.stat == stat and (acc.total[stat] or 0) >= step.target then
            nb.steps[i] = true
            changed = true
        end
    end
    if not changed then return end
    if newbieDone(nb) then finishNewbie(acc, user, cfg) else MQ.Sync.dirty(user, "newbie") end
end

-- ---------- swap and preferences ----------

-- Free swaps first (pay ignored); then paid ones (shop.swap): pay must be the price the player saw (PRICE_CHANGED),
-- the new quest is made before the points are taken, so NOT_FOUND (or an error making it) costs nothing.
-- at: the startMs of the quest the player saw in that slot; another one there now (the day changed while the request
-- was on its way) is STALE.
function Q.swap(acc, user, slot, pay, at)
    if type(slot) ~= "number" or slot ~= math.floor(slot) or slot < 1 or slot > 3 then return false, code("BAD_SLOT") end
    local now = MQ.Clock.now()
    Q.ensure(acc, user, now)
    local d = acc.day
    local q = d.quests[slot]
    if not q or q.state ~= "active" then return false, code("BAD_SLOT") end
    if at ~= nil and q.startMs ~= at then return false, code("STALE") end
    local cfg = MQ.Config.get()
    local free = (d.swaps or 0) > 0
    local seed = user .. "|" .. d.key .. "|swap|" .. tostring(d.swaps)
    local price = nil
    if not free then
        local sc = cfg.shop.swap
        if not sc.enabled or (d.paid or 0) >= sc.perDay then return false, code("NO_SWAPS") end
        if pay ~= sc.pts then return false, code("PRICE_CHANGED") end
        price = sc.pts
        seed = seed .. "|paid|" .. tostring(d.paid or 0)   -- d.swaps stays 0: each paid swap needs its own draw
    end
    local used = {}
    for i = 1, 4 do
        if d.quests[i] then used[d.quests[i].stat] = true end
    end
    local rng = MQ.Util.rng(MQ.Util.hash(seed))
    local t = pickT(playerPool(cfg, MQ.Net.playerOf(user)), q.theme, rng, used, slotAlts(acc.prefs, slot))
    if not t then return false, code("NOT_FOUND") end
    local fresh = newQuest(t, rollTarget(t, cfg.daily.pool and cfg.daily.pool[t.tid], rng, diffMult(cfg)), dailyPts(cfg, t), now)
    if price ~= nil and not MQ.Points.pay(acc, user, price, "swap", q.tid) then return false, code("NOT_ENOUGH_POINTS") end
    q.state = "swapped"
    d.quests[slot] = fresh
    if free then d.swaps = d.swaps - 1 else d.paid = (d.paid or 0) + 1 end
    MQ.Balance.swapped(q.tid, now)
    MQ.Balance.given(t.tid, now)
    report("swaps", q.tid)
    report("dGiven")
    MQ.Sync.unpin(acc, user, "d" .. slot)   -- the pin was for the quest swapped out
    MQ.Sync.dirty(user, "day")
    return true
end

-- C4: unlimited changes; today's quests stay, the next day uses the new list.
function Q.setPrefs(acc, list)
    if type(list) ~= "table" then return false, code("BAD_ARGS") end
    local out, seen = {}, {}
    for _, id in ipairs(list) do
        if not MQ.Contract.isTheme(id) then return false, code("BAD_THEME") end
        if not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if #out > 3 then return false, code("TOO_MANY_PREFS") end
    acc.prefs = out
    return true
end


-- ---------- tick ----------

Q.lastTick = Q.lastTick or 0

function Q.tick(now)
    if now - Q.lastTick < 1000 or not MQ.Store.ready() then return end
    Q.lastTick = now
    local day, week = Q.keys(now)
    if Q.tickDay == day and Q.tickWeek == week then return Q.watchEvents(now) end
    local cfg = MQ.Config.get()
    Q.sharedToday(day, cfg)
    Q.goalFor(week, now, cfg)
    local root = MQ.Store.root()
    local live = {}
    for _, e in ipairs(root.events or {}) do
        if e.endMs > now then live[#live + 1] = e end
    end
    root.events = live
    if Q.tickDay ~= nil and Q.tickDay ~= day then
        MQ.Store.each(function(_, acc)
            if (acc.seenMs or now) < now - INACTIVE_MS then acc.day, acc.week = nil, nil end
        end)
        -- open windows switch to the new day now, not at the player's next stat event
        for user in pairs(MQ.Sync.watchers) do
            local acc = MQ.Store.account(user, false)
            if acc then Q.ensure(acc, user, now) end
        end
    end
    Q.tickDay, Q.tickWeek = day, week
    Q.watchEvents(now)
end

-- an event starting or ending changes ptsNow and the banner: full state to every open window
function Q.watchEvents(now)
    local sig = ""
    for _, e in ipairs(MQ.Store.root().events or {}) do
        if e.startMs <= now and now < e.endMs then sig = sig .. e.id .. "," end
    end
    if sig ~= (Q.eventSig or "") then
        Q.eventSig = sig
        MQ.Sync.dirty(nil, "events")
    end
end

-- ---------- state parts ----------

local function copyQuest(q, now)
    return { tid = q.tid, stat = q.stat, theme = q.theme, target = q.target, prog = q.prog, pts = q.pts,
        ptsNow = Q.questPts(q, now), state = q.state, shared = q.shared, startMs = q.startMs, doneMs = q.doneMs }
end

local function copyQuests(list, now)
    local out = {}
    for i = 1, #(list or {}) + 1 do
        local q = list and list[i]
        if q then out[i] = copyQuest(q, now) end
    end
    return out
end

function Q.stateDay(acc, user, now)
    Q.ensure(acc, user, now)
    local sh = MQ.Store.root().shared
    local d = acc.day
    local out = { quests = {}, swaps = d.swaps, paid = d.paid or 0, done = d.done,
        sharedDone = sh and sh.day == d.key and sh.done or 0 }
    for i = 1, 4 do
        local q = d.quests[i]
        if q then out.quests[i] = copyQuest(q, now) end
    end
    return out
end

function Q.stateWeek(acc, user, now)
    Q.ensure(acc, user, now)
    return { quests = copyQuests(acc.week.quests, now), goalPart = acc.week.goalPart or 0 }
end

function Q.stateGoal(acc, user, now)
    local g = MQ.Store.root().goal
    if not g then return nil end
    return { stat = g.stat, target = g.target, progress = g.progress, minContrib = g.minContrib, pts = g.pts,
        endsAt = MQ.Clock.weekResetMs(now), reached = g.reached }
end

function Q.stateStreak(acc, user, now)
    local s = streakOf(acc)
    local cfg = MQ.Config.get()
    local wd = MQ.Clock.weekday(now)
    local week = {}
    for i = 1, 7 do
        local m = s.marks[MQ.Clock.dayKey(now + (i - wd) * DAY)]
        week[i] = m or (i < wd and "miss" or "")
    end
    local nextM = nil
    for _, m in ipairs(cfg.streak.milestones or {}) do
        if not s.paid[m.days] then
            nextM = { days = m.days, pts = m.pts }
            break
        end
    end
    -- shield: days held (0 / 1); shieldLeft: purchases left this week
    local bought = s.shieldWeek == MQ.Clock.weekKey(now) and (s.shieldN or 0) or 0
    return { days = s.days or 0, graceUsed = s.graceUsed == true, week = week, today = wd, next = nextM,
        shield = s.shield or 0, shieldLeft = math.max(0, cfg.shop.shield.perWeek - bought) }
end

function Q.stateNewbie(acc, user, now)
    local nb = acc.newbie
    if not nb then return nil end
    local steps = {}
    for i = 1, #(MQ.Catalog.newbie or {}) do steps[i] = nb.steps[i] == true end
    return { steps = steps, pts = MQ.Config.get().newbie.pts }
end

function Q.stateEvents(acc, user, now)
    local out = {}
    for _, e in ipairs(MQ.Store.root().events or {}) do
        if e.startMs <= now and now < e.endMs then
            out[#out + 1] = { id = e.id, name = e.name, theme = e.theme, mult = e.mult, endsAt = e.endMs }
        end
    end
    return out
end

-- ---------- admin: timed events ----------

function Q.addEvent(name, theme, mult, startMs, endMs, now, actor)
    local okTheme = theme == "all" or MQ.Contract.isTheme(theme)
    if not okTheme then return false, code("BAD_THEME") end
    if type(name) ~= "string" or name == "" or mult < 1 or mult > 5 or endMs <= startMs or endMs <= now then
        return false, code("BAD_ARGS")
    end
    local root = MQ.Store.root()
    root.events = root.events or {}
    local live, id = 0, 0
    for _, e in ipairs(root.events) do
        if e.endMs > now then live = live + 1 end
        if e.id > id then id = e.id end
    end
    if live >= 3 then return false, code("BAD_ARGS") end
    id = id + 1
    root.events[#root.events + 1] = { id = id, name = name, theme = theme, mult = mult, startMs = startMs, endMs = endMs }
    -- summary "event.add <id> <name>": the client formats it (AdminPanel.summaryText); older rows have no name
    MQ.Config.addHistory(actor, "event.add " .. id .. " " .. name, { { path = "events." .. id, after = mult } }, false)
    return true, id
end

function Q.removeEvent(id, actor)
    local root = MQ.Store.root()
    for i, e in ipairs(root.events or {}) do
        if e.id == id then
            table.remove(root.events, i)
            MQ.Config.addHistory(actor, "event.remove " .. id .. " " .. tostring(e.name or ""),
                { { path = "events." .. id, before = e.mult } }, false)
            return true
        end
    end
    return false, code("NOT_FOUND")
end

-- ---------- registration ----------

local function accOf(ctx) return MQ.Store.account(ctx.user, true) end

MQ.Server.define("swap", { kind = "mutation", spend = true, fields = { slot = "int", pay = "int?", at = "int?" },
    run = function(ctx) return Q.swap(accOf(ctx), ctx.user, ctx.args.slot, ctx.args.pay, ctx.args.at) end })

MQ.Server.define("prefs", { kind = "mutation", fields = { themes = "str?" },
    run = function(ctx) return Q.setPrefs(accOf(ctx), MQ.Util.split(ctx.args.themes or "", ",")) end })

MQ.Server.defineAdmin("event.add", { kind = "mutation",
    fields = { name = "text", theme = "str", mult = "num", startMs = "num", endMs = "num" },
    run = function(ctx)
        local a = ctx.args
        local ok, res = Q.addEvent(a.name, a.theme, a.mult, a.startMs, a.endMs, ctx.now, ctx.user)
        if not ok then return false, res end
        return true, { id = res }
    end })

MQ.Server.defineAdmin("event.remove", { kind = "mutation", fields = { id = "int" },
    run = function(ctx) return Q.removeEvent(ctx.args.id, ctx.user) end })

MQ.Stats.listen("quests", Q.onStat)
MQ.Stats.listen("goal", Q.onGoalStat)
MQ.Stats.listen("newbie", Q.onNewbieStat)
MQ.Sync.provider("day", Q.stateDay)
MQ.Sync.provider("week", Q.stateWeek)
MQ.Sync.provider("goal", Q.stateGoal)
MQ.Sync.provider("streak", Q.stateStreak)
MQ.Sync.provider("newbie", Q.stateNewbie)
MQ.Sync.provider("events", Q.stateEvents)

if first then
    Events.OnTickEvenPaused.Add(function() MQ.EventLog.batch(MQ.Quests.tick, getTimestampMs()) end)
end

return Q
