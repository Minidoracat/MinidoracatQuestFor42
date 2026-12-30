-- MinidoracatQuestFor42 - achievements: effective list (built-in + overrides + custom "c:" + packs),
-- tier unlocks with points and titles, broadcasts (C27), revoke, and Import.baseline (spec A.6).
if isClient() then return end

MinidoracatQuest = MinidoracatQuest or {}
local MQ = MinidoracatQuest
require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Util"
require "MinidoracatQuest/Catalog"
require "MinidoracatQuest/Store"
require "MinidoracatQuest/Config"
require "MinidoracatQuest/Stats"
require "MinidoracatQuest/Points"
require "MinidoracatQuest/Audit"
require "MinidoracatQuest/EventLog"
require "MinidoracatQuest/Sync"
require "MinidoracatQuest/Server"

local A = MQ.Achievements or {}
MQ.Achievements = A
local Imp = MQ.Import or {}
MQ.Import = Imp

A.TIER_STAT = "achv.tiers"

local function code(name) return MQ.Contract.CODE[name] end

-- Difficulty scales thresholds (C11): below 100 round to an integer, above to 2 significant digits;
-- the result stays strictly ascending. Stats with a ceiling (Catalog.scalable) keep their thresholds.
function A.scale(tiers, mult, stat)
    if stat ~= nil and not MQ.Catalog.scalable(stat) then mult = 1 end
    local out, prev = {}, 0
    for i, v in ipairs(tiers) do
        local s = v
        if mult ~= 1 then
            s = v * mult
            if s < 100 then
                s = math.floor(s + 0.5)
            else
                local mag = 1
                while s / mag >= 100 do mag = mag * 10 end
                s = math.floor(s / mag + 0.5) * mag
            end
        end
        if s <= prev then s = prev + 1 end
        out[i] = s
        prev = s
    end
    return out
end

-- tiers = effective thresholds (difficulty applied); base = thresholds before difficulty. titles: the override replaces
-- the whole map (a cleared tier grants no title, owner 2026-10-27); defTitles: the definition's own, for revoke.
local function merge(base, o, mult)
    o = o or {}
    local tiers = o.tiers or base.tiers
    return { id = base.id, cat = base.cat, stat = base.stat, icon = base.icon, hidden = base.hidden,
        scope = base.scope, name = base.name, nameKey = base.nameKey, custom = base.custom, base = tiers,
        tiers = A.scale(tiers, mult, base.stat), pts = MQ.Catalog.fillPts(o.pts or base.pts or {}, base.pts, #tiers),
        titles = o.titles or base.titles or {}, defTitles = base.titles or {} }
end

-- ---------- effective list (cached per effective config table and pack count) ----------

A.cache = A.cache or {}

local function packCount()
    local n = 0
    for _, p in pairs(MQ.Packs or {}) do n = n + #(p.achievements or {}) end
    return n
end

-- list: the enabled ones in order; byStat: stat -> list; all: id -> definition, the switched-off ones too (revoke)
function A.list()
    local cfg, packs = MQ.Config.get(), packCount()
    local c = A.cache
    if c.list and c.cfg == cfg and c.packs == packs then return c.list, c.byStat, c.all end
    local mult = cfg.difficulty and cfg.difficulty.mult
    if type(mult) ~= "number" or mult <= 0 then mult = 1 end
    local ov = cfg.achievements or {}
    local list, all = {}, {}
    local function add(d, on)
        all[d.id] = d
        if on then list[#list + 1] = d end
    end
    for _, d in ipairs(MQ.Catalog.achievements) do
        local o = ov[d.id]
        add(merge(d, o, mult), not (o and o.enabled == false))
    end
    local keys = {}
    for k in pairs(cfg.custom or {}) do keys[#keys + 1] = k end
    MQ.Util.sort(keys, function(a, b) return a < b end)
    for _, k in ipairs(keys) do
        local d = cfg.custom[k]
        if type(d) == "table" and type(d.tiers) == "table" and #d.tiers > 0 then
            add(merge({ id = "c:" .. k, cat = d.cat, stat = d.stat, name = d.name, custom = true,
                tiers = d.tiers, pts = d.pts, titles = d.titles }, nil, mult), d.enabled ~= false)
        end
    end
    local mods = {}
    for m in pairs(MQ.Packs or {}) do mods[#mods + 1] = m end
    MQ.Util.sort(mods, function(a, b) return a < b end)
    for _, m in ipairs(mods) do
        for _, d in ipairs(MQ.Packs[m].achievements or {}) do
            local o = ov[d.id]
            add(merge(d, o, mult), not (o and o.enabled == false))
        end
    end
    local byStat = {}
    for _, d in ipairs(list) do
        byStat[d.stat] = byStat[d.stat] or {}
        local b = byStat[d.stat]
        b[#b + 1] = d
    end
    A.cache = { list = list, byStat = byStat, all = all, cfg = cfg, packs = packs }
    return list, byStat, all
end

function A.get(id)
    for _, d in ipairs((A.list())) do
        if d.id == id then return d end
    end
    return nil
end

-- ---------- evaluation ----------

local function broadcastable(cfg, d, tier)
    local b = cfg.broadcast or {}
    if b.enabled == false then return false end
    local min = b.minTier or 3
    return tier >= min or (#d.tiers < min and tier == #d.tiers)
end

-- acc.achvSeason: how many tiers of each achievement this season's count holds, for revoke; a new season and the death
-- wipe empty it. In a season begun under an older version nobody knows whose the ones so far are: they go under UNKNOWN.
local UNKNOWN = "*"   -- no achievement id
local function seasonTiers(acc)
    if acc.achvSeason == nil then acc.achvSeason = { [UNKNOWN] = acc.season[A.TIER_STAT] } end
    return acc.achvSeason
end

-- rules.achvNoRank (issue #8, owner 2026-12-30, off by default): the points of what is unlocked while it is on stay out
-- of the season. acc.achvNoRank remembers those tiers for revoke, one number per achievement (tier t = 2^(t-1));
-- acc.achvOver, the same way, the tiers the achievement count left out (more in a minute than its ceiling).
local function unlock(acc, user, d, from, to, cfg, quiet, noBroadcast, rise)
    local noRank = not quiet and cfg.rules and cfg.rules.achvNoRank
    for t = from + 1, to do
        local pts = d.pts[t] or 0
        if pts > 0 then
            MQ.Points.award(acc, user, pts, quiet and "import" or "achv", d.id .. ":" .. t, { noRank = noRank })
        end
        local title = d.titles[t]
        if title then MQ.Store.grantTitle(acc, title, "a:" .. d.id .. ":" .. t) end
        if not quiet then
            acc.unseen = (acc.unseen or 0) + 1
            MQ.EventLog.write("achv", user, { id = d.id, tier = t, pts = pts })
            MQ.Sync.toast(user, { kind = "achv", id = d.id, tier = t, pts = pts })
            if not noBroadcast and broadcastable(cfg, d, t) then
                MQ.Sync.broadcastToast({ kind = "broadcast", who = not acc.anon and user or nil, id = d.id, tier = t,
                    titleId = title }, user)
            end
        end
    end
    acc.achv[d.id] = to
    if noRank then
        acc.achvNoRank = acc.achvNoRank or {}
        acc.achvNoRank[d.id] = (acc.achvNoRank[d.id] or 0) % 2 ^ from + 2 ^ to - 2 ^ from   -- tiers from+1 .. to
    end
    if to >= #d.tiers then MQ.Sync.unpin(acc, user, "a:" .. d.id) end   -- nothing left to track
    if not quiet and MQ.Report then MQ.Report.add("tiers", nil, to - from) end
    MQ.Sync.dirty(user, "achv")
    MQ.Sync.dirty(user, "trk")   -- "achv" alone sends nothing to a tracker panel whose window is closed
    if quiet then
        local total = 0
        for _, n in pairs(acc.achv) do total = total + n end
        MQ.Stats.seed(acc, user, A.TIER_STAT, total)
    elseif MQ.Stats.def(A.TIER_STAT) then
        -- the count can unlock achv_tiers in turn: what a catch-up unlocks is no server-wide news either
        local season = seasonTiers(acc)
        local ok, n = MQ.Stats.add(user, A.TIER_STAT, to - from,
            { noBroadcast = noBroadcast, rise = d.stat == A.TIER_STAT and rise or nil })
        n = ok and n or 0
        if n > 0 then season[d.id] = (season[d.id] or 0) + n end
        if n < to - from then   -- over the ceiling a minute; added to: an unlock in the call above may have marked higher ones
            acc.achvOver = acc.achvOver or {}
            acc.achvOver[d.id] = (acc.achvOver[d.id] or 0) + 2 ^ to - 2 ^ (from + n)
        end
    end
end

-- opts = { stat = id (only that stat's achievements), quiet = true (import: lifetime points only),
--   noBroadcast = true (catch-up: tiers a new default or a lowered threshold already gives; toast only),
--   less = n (count this much less: the value before the rise that is being handled),
--   rise = n (played, still being handled; an unlock hands it on only when stat is the count of tiers itself) }
function A.evaluate(acc, user, opts)
    if MQ.Store.readOnly then return 0 end   -- Points.award pays nothing then: the tier would be lost without its points
    opts = opts or {}
    local list, byStat = A.list()
    if opts.stat then list = byStat[opts.stat] end
    if not list then return 0 end
    local cfg = MQ.Config.get()
    local off, less = acc.achvOff or {}, opts.less or 0
    local n = 0
    for _, d in ipairs(list) do
        local cur = acc.achv[d.id] or 0
        local nextT = d.tiers[cur + 1]
        if nextT then
            local v = (acc.total[d.stat] or 0) - (off[d.id] or 0) - less
            if v >= nextT then
                local to = cur
                while d.tiers[to + 1] and v >= d.tiers[to + 1] do to = to + 1 end
                unlock(acc, user, d, cur, to, cfg, opts.quiet, opts.noBroadcast, opts.rise)
                n = n + to - cur
            end
        end
    end
    return n
end

function A.onStat(acc, user, stat, delta, opts)
    local quiet, noBroadcast = opts and opts.quiet, opts and opts.noBroadcast
    -- a tier of achv_tiers counts in achv.tiers itself, so this runs again inside its own unlock: rise is what was
    -- played further out, and a catch-up in here must not take that in (its tier would come without the notice)
    local rise = opts and opts.rise or 0
    -- what every achievement of this stat had met before the rise goes first, as a catch-up (issue #7): one pass over
    -- all of them, or a played tier of the first could take achv_tiers past a threshold the catch-ups alone reach
    if not quiet and not noBroadcast then
        rise = rise + delta
        A.evaluate(acc, user, { stat = stat, less = rise, rise = rise, noBroadcast = true })
    end
    A.evaluate(acc, user, { stat = stat, quiet = quiet, noBroadcast = noBroadcast, less = noBroadcast and rise or 0, rise = rise })
end

-- A title set on a tier after the player reached it (admin panel; issue #4, owner 2026-12-19): hello grants it quietly,
-- no points, toast or notice. One title per tier: a tier whose grant is on record (titleSrc, renamed since) or whose
-- default is owned without a record (granted before titleSrc) is done. Revoked tiers sit above acc.achv; tiers the
-- config no longer has are skipped. A read-only store (newer schema) is not rewritten.
function A.backfillTitles(acc)
    if MQ.Store.readOnly then return 0 end
    local done = {}
    for _, s in pairs(acc.titleSrc or {}) do done[s] = true end
    local n, seen = 0, {}
    for _, d in ipairs((A.list())) do
        -- a pack may list an id twice: the first one counts, as in A.get
        if not seen[d.id] then
            seen[d.id] = true
            for t = 1, math.min(acc.achv[d.id] or 0, #d.tiers) do
                local title, def, key = d.titles[t], d.defTitles[t], "a:" .. d.id .. ":" .. t
                -- read live: the first grant creates acc.titles / acc.titleSrc
                local owned, src = acc.titles or {}, acc.titleSrc or {}
                if title and not done[key] and not owned[title] and not (def and owned[def] and src[def] == nil)
                    and MQ.Store.grantTitle(acc, title, key) then
                    n = n + 1
                end
            end
        end
    end
    return n
end

-- Revoke down to toTier (0 = all); a switched-off achievement too (owner 2026-10-27). Titles of the removed tiers and
-- their points go away (lifetime, and season but for the tiers in acc.achvNoRank, which never entered it; the balance
-- may be spent already); progress restarts from the toTier threshold so the same stat value does not unlock it
-- again. Titles go by titleSrc, so a title the admin renamed after the grant goes as well; a title without a record
-- (granted before titleSrc) goes by the configured id and the definition's default id of the tier.
-- The tiers also leave the achievement count (A.TIER_STAT) as far as they were counted: the lifetime number but for the
-- tiers in acc.achvOver, the season's what seasonTiers knows of this achievement, then of no achievement in particular.
function A.revoke(user, achId, toTier, reason, actor)
    local acc = MQ.Store.account(user, false)
    if not acc then return false, code("NOT_FOUND") end
    local _, _, all = A.list()
    local d = all[achId]
    local cur = acc.achv[achId] or 0
    if not d or cur == 0 then return false, code("NOT_FOUND") end
    if type(toTier) ~= "number" or toTier < 0 or toTier >= cur then return false, code("BAD_ARGS") end
    local lost, noRank = 0, 0   -- noRank: the part of lost that never entered the season
    local marks = acc.achvNoRank and acc.achvNoRank[achId] or 0
    local over = acc.achvOver and acc.achvOver[achId] or 0
    local n = cur - toTier   -- the tiers that were counted
    local worn = acc.title
    local src = acc.titleSrc or {}
    local gone, drop = {}, {}
    for t = toTier + 1, cur do
        local pts = d.pts[t] or 0
        lost = lost + pts
        if math.floor(marks / 2 ^ (t - 1)) % 2 == 1 then noRank = noRank + pts end
        if math.floor(over / 2 ^ (t - 1)) % 2 == 1 then n = n - 1 end
        gone["a:" .. achId .. ":" .. t] = true
        local set, def = d.titles[t], d.defTitles[t]
        if set ~= nil and src[set] == nil then drop[#drop + 1] = set end
        if def ~= nil and def ~= set and src[def] == nil then drop[#drop + 1] = def end
    end
    for id, s in pairs(src) do
        if gone[s] then drop[#drop + 1] = id end
    end
    for _, id in ipairs(drop) do
        if acc.titles then acc.titles[id] = nil end
        if acc.titleAt then acc.titleAt[id] = nil end
        src[id] = nil
        if acc.title == id then acc.title = nil end
    end
    if acc.title ~= worn then MQ.Sync.titleChanged(user, acc) end
    local p = acc.points
    p.season = math.max(0, p.season - (lost - noRank))
    p.total = math.max(0, p.total - lost)
    if marks > 0 then
        local kept = marks % 2 ^ toTier
        acc.achvNoRank[achId] = kept > 0 and kept or nil
    end
    if over > 0 then
        local kept = over % 2 ^ toTier
        acc.achvOver[achId] = kept > 0 and kept or nil
    end
    acc.achv[achId] = toTier > 0 and toTier or nil
    acc.achvOff = acc.achvOff or {}
    local season, inSeason = seasonTiers(acc), 0
    for _, id in ipairs({ achId, UNKNOWN }) do
        local have = season[id] or 0
        local take = math.min(n - inSeason, have)
        season[id] = have > take and have - take or nil
        inSeason = inSeason + take
    end
    local count = acc.total[A.TIER_STAT] or 0
    local left = math.max(0, count - n)
    acc.total[A.TIER_STAT] = left
    acc.season[A.TIER_STAT] = math.max(0, (acc.season[A.TIER_STAT] or 0) - inSeason)
    -- another achievement on the count, revoked before: its progress falls no lower than the threshold of the tier it
    -- keeps, else the tiers revoked here would have to be earned twice for it
    for id, off in pairs(acc.achvOff) do
        local o = all[id]
        if o and o.stat == A.TIER_STAT then
            local floor = math.min(o.tiers[acc.achv[id] or 0] or 0, math.max(0, count - off))
            acc.achvOff[id] = math.min(off, math.max(0, left - floor))
        end
    end
    acc.achvOff[achId] = math.max(0, (acc.total[d.stat] or 0) - (toTier > 0 and d.tiers[toTier] or 0))
    if MQ.Boards then MQ.Boards.dirty("@points") MQ.Boards.dirty(A.TIER_STAT) end
    MQ.Audit.add("revoke", actor, user, { id = achId, from = cur, to = toTier, reason = reason, pts = lost })
    MQ.EventLog.write("revoke", user, { id = achId, from = cur, to = toTier, pts = lost, noRank = noRank > 0 and noRank or nil,
        actor = actor })
    MQ.Sync.dirty(user, "all")
    return true
end

-- ---------- import (spec A.6): once per account, lifetime only, silent ----------

function Imp.baseline(acc, user, player)
    if acc.imported or MQ.Store.readOnly then return end
    acc.imported = true
    local S = MQ.Stats
    local hours = player:getHoursSurvived() or 0
    local days = math.floor(hours / 24)
    -- the vanilla count is this character's, so it is this life's too: pacifist.days must not see a killer as clean
    S.seed(acc, user, "zombie.kills", player:getZombieKills() or 0, true)
    S.seed(acc, user, "life.days", days, true)
    -- the rule of Trackers.pollPlayer, which would otherwise count these days as play: exchangeable points (issue #7)
    if (acc.life["zombie.kills"] or 0) == 0 then S.seed(acc, user, "pacifist.days", days, true) end
    -- rules.ownLevels: a fresh character's levels are the ones it started with; the first poll makes them its base
    local rules = MQ.Config.get().rules
    if not (rules and rules.ownLevels and hours < 24) then
        local sum, best = 0, 0
        for _, id in ipairs(MQ.Catalog.perks or {}) do
            local perk = Perks.FromString(id)
            local lv = perk and player:getPerkLevel(perk) or 0
            if lv > 0 then S.seed(acc, user, "level." .. id, lv) end
            sum = sum + lv
            if lv > best then best = lv end
        end
        S.seed(acc, user, "skill.total", sum)
        S.seed(acc, user, "skill.max", best)
    end
    A.evaluate(acc, user, { quiet = true })
    local veteran = hours >= 24
    for _, step in ipairs(MQ.Catalog.newbie or {}) do
        if (acc.total[step.stat] or 0) >= step.target then veteran = true end
    end
    if veteran then acc.newbie = nil end
    MQ.Sync.dirty(user, "all")
end

MQ.Server.defineAdmin("achv.revoke", { kind = "mutation",
    fields = { user = "str", achId = "str", tier = "int", reason = "text" },
    run = function(ctx)
        local a = ctx.args
        if a.reason == "" then return false, code("BAD_ARGS") end
        return A.revoke(a.user, a.achId, a.tier, a.reason, ctx.user)
    end })

MQ.Stats.listen("achievements", A.onStat)

return A
