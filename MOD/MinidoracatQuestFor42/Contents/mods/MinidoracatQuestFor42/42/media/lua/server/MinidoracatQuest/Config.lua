-- MinidoracatQuest/Config.lua: effective settings = Catalog.DEFAULTS deep-merged with root.config.overrides
-- (docs/ARCHITECTURE.md section 3.4). A change is { op = "set" | "del", path = "a.b.c", value }.
-- "set" stores value as the override at path (replacing that override subtree); "del" removes the override so the
-- default shows again. Paths use dots, so families keyed by stat id (stat ids contain dots: goal.limits, ceilings)
-- and list values (milestones, rotation, tiers, achievement titles, towns.custom) are whole-set only: SCHEMA marks them as leaves and
-- the merge replaces leaves instead of merging into the default.
-- Every apply records { path, before, after } of the overrides in root.history (last 20); undo writes "before"
-- back and is itself a history entry.

if isClient() then return end

require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Util"
require "MinidoracatQuest/Store"
require "MinidoracatQuest/Audit"
require "MinidoracatQuest/Clock"

local Q = MinidoracatQuest
local Cf = Q.Config or {}
Q.Config = Cf
local C, U = Q.Contract, Q.Util
local CODE = C.CODE

Cf.MAX_CHANGES = 200
Cf.MAX_CUSTOM = 200

-- ===== validators: function(v) -> true | false, why =====

local function isArray(t, max)
    if type(t) ~= "table" then return false end
    local n = 0
    for k in pairs(t) do
        if not C.isInt(k) or k < 1 then return false end
        n = n + 1
    end
    return n == #t and n <= max
end

local function int(lo, hi)
    return function(v)
        if not C.isInt(v) or v < lo or v > hi then return false, "range" end
        return true
    end
end
local function num(lo, hi)
    return function(v)
        if not C.isFinite(v) or v < lo or v > hi then return false, "range" end
        return true
    end
end
local function bool(v)
    if type(v) ~= "boolean" then return false, "type" end
    return true
end
local function str(max)
    return function(v)
        if type(v) ~= "string" or #v < 1 or #v > max or string.find(v, "%c") then return false, "type" end
        return true
    end
end
local function oneOf(list)
    return function(v)
        for _, x in ipairs(list) do if x == v then return true end end
        return false, "value"
    end
end

local statId = str(96)
local titleId = str(64)
local ptsV = int(0, 10000)

local function tiers(v)
    if not isArray(v, 10) or #v < 1 then return false, "tiers" end
    for i, x in ipairs(v) do
        if not C.isInt(x) or x < 1 or x > 1e9 or (i > 1 and x <= v[i - 1]) then return false, "tiers" end
    end
    return true
end
local function ptsList(v)
    if not isArray(v, 10) or #v < 1 then return false, "pts" end
    for _, x in ipairs(v) do if not ptsV(x) then return false, "pts" end end
    return true
end
local function titlesMap(v)
    if type(v) ~= "table" then return false, "titles" end
    for k, x in pairs(v) do
        if not C.isInt(k) or k < 1 or k > 10 or not titleId(x) then return false, "titles" end
    end
    return true
end
local function target(v)
    if not isArray(v, 2) or #v ~= 2 then return false, "target" end
    if not C.isInt(v[1]) or not C.isInt(v[2]) or v[1] < 1 or v[2] > 1e9 or v[1] > v[2] then return false, "target" end
    return true
end
local function statList(v)
    if not isArray(v, 16) or #v < 1 then return false, "rotation" end
    for _, s in ipairs(v) do if not statId(s) then return false, "rotation" end end
    return true
end
local function limitsMap(v)
    if type(v) ~= "table" then return false, "limits" end
    for k, x in pairs(v) do
        if not statId(k) or type(x) ~= "table" then return false, "limits" end
        if not C.isInt(x.min) or not C.isInt(x.max) or x.min < 1 or x.max > 1e9 or x.min > x.max then return false, "limits" end
        if x.minContrib ~= nil and (not C.isInt(x.minContrib) or x.minContrib < 0 or x.minContrib > 1e9) then
            return false, "limits"
        end
    end
    return true
end
local function ceilingsMap(v)
    if type(v) ~= "table" then return false, "ceilings" end
    for k, x in pairs(v) do
        if not statId(k) or not C.isInt(x) or x < 1 or x > 1e6 then return false, "ceilings" end
    end
    return true
end
local function milestones(v)
    if not isArray(v, 10) then return false, "milestones" end
    for i, m in ipairs(v) do
        if type(m) ~= "table" or not C.isInt(m.days) or m.days < 1 or m.days > 365 then return false, "milestones" end
        if i > 1 and m.days <= v[i - 1].days then return false, "milestones" end
        if not ptsV(m.pts) or (m.title ~= nil and not titleId(m.title)) then return false, "milestones" end
    end
    return true
end
local LOWER_ID = "^[a-z0-9_]+$"
local function lowerId(s) return type(s) == "string" and #s >= 1 and #s <= 32 and string.find(s, LOWER_ID) ~= nil end
local function customDef(v)
    if type(v) ~= "table" then return false, "custom" end
    for k in pairs(v) do
        if k ~= "name" and k ~= "cat" and k ~= "stat" and k ~= "tiers" and k ~= "pts" and k ~= "titles" and k ~= "enabled" then
            return false, "custom"
        end
    end
    if not str(64)(v.name) or not oneOf(C.ACH_CATS)(v.cat) or not statId(v.stat) then return false, "custom" end
    if not tiers(v.tiers) or not ptsList(v.pts) or #v.pts ~= #v.tiers then return false, "custom" end
    if v.titles ~= nil and not titlesMap(v.titles) then return false, "custom" end
    if v.enabled ~= nil and type(v.enabled) ~= "boolean" then return false, "custom" end
    return true
end
local function townsCustom(v)
    if not isArray(v, 64) then return false, "towns" end
    local seen = {}
    for _, t in ipairs(v) do
        if type(t) ~= "table" or not lowerId(t.id) or seen[t.id] or not str(64)(t.name) then return false, "towns" end
        seen[t.id] = true
        if not isArray(t.rects, 16) or #t.rects < 1 then return false, "towns" end
        for _, r in ipairs(t.rects) do
            if type(r) ~= "table" then return false, "towns" end
            for _, k in ipairs({ "x1", "y1", "x2", "y2" }) do
                if not C.isInt(r[k]) or r[k] < 0 or r[k] > 100000 then return false, "towns" end
            end
            if r.x1 > r.x2 or r.y1 > r.y2 then return false, "towns" end
        end
    end
    return true
end
local function townsDisabled(v)
    if type(v) ~= "table" then return false, "towns" end
    for k, x in pairs(v) do
        if type(k) ~= "string" or #k > 64 or x ~= true then return false, "towns" end
    end
    return true
end

-- "HH:MM", hour 0-23, minute 0-59 (horde window)
local function clock(v)
    local h, m = string.match(type(v) == "string" and v or "", "^(%d%d?):(%d%d)$")
    if h == nil or tonumber(h) > 23 or tonumber(m) > 59 then return false, "time" end
    return true
end
-- true when t has exactly the keys in names (a set)
local function onlyKeys(t, names)
    if type(t) ~= "table" then return false end
    for k in pairs(t) do if not names[k] then return false end end
    for k in pairs(names) do if t[k] == nil then return false end end
    return true
end
local WINDOW_KEYS = { days = true, from = true, to = true, chance = true, preset = true, leadMin = true, waitMin = true }
local chanceV, leadV, waitV = int(0, 100), int(0, C.LIMIT.MAX_LEAD), int(1, 240)
-- a hordes.presets id (the "*id" key rule of child() below): a letter, then letters, digits, "_" or "-", <= 64. A
-- digit first would not survive: JSON decodes an all-digit key to a number and parsePath turns one into an index.
local function presetId(v)
    return type(v) == "string" and #v <= 64 and string.find(v, "^%a[%w_%-]*$") ~= nil
end
-- a preset name: "" (the default preset's, shown as the translated "Default") .. 32 characters (UTF-16 units: that is
-- what # counts on Kahlua, family pitfalls.md), no control characters. validateAll refuses a blank or repeated name.
local function presetName(v)
    if type(v) ~= "string" or #v > 32 or string.find(v, "%c") then return false, "type" end
    return true
end
-- the knobs every preset has (besides name; hp may be left out = x 1): Config.migrate fills them from the default
-- preset of Catalog.DEFAULTS, validateAll refuses a preset without one
local PRESET_KEYS = { "waves", "kinds", "points", "cap", "limitMin", "restSec", "maxAlive" }
-- weekdays "1".."7" (1 = Monday), each at most once
local function weekdays(v)
    if type(v) ~= "string" or #v < 1 or #v > 7 or not string.find(v, "^[1-7]+$") then return false end
    for i = 1, #v do
        if string.find(v, string.sub(v, i, i), i + 1) then return false end   -- digits: no pattern magic
    end
    return true
end
local function hordeWindows(v)
    if not isArray(v, 8) or #v < 1 then return false, "windows" end
    for _, w in ipairs(v) do
        if not onlyKeys(w, WINDOW_KEYS) or not weekdays(w.days) or not clock(w.from) or not clock(w.to)
            or not chanceV(w.chance) or not presetId(w.preset) or not leadV(w.leadMin) or not waitV(w.waitMin) then
            return false, "windows"
        end
    end
    return true
end
local WAVE_KEYS = { base = true, perPlayer = true }
local waveBase, wavePer = int(1, 9999), int(0, 1000)
local function hordeWaves(v)
    if not isArray(v, 10) or #v < 1 then return false, "waves" end
    for _, w in ipairs(v) do
        if not onlyKeys(w, WAVE_KEYS) or not waveBase(w.base) or not wavePer(w.perPlayer) then return false, "waves" end
    end
    return true
end
local function presetRef(v)
    if not presetId(v) then return false, "value" end
    return true
end
local spotName, spotXY, spotZ = str(64), int(0, 100000), int(-32, 31)
local function hordeSpots(v)
    if not isArray(v, 32) then return false, "spots" end
    for _, s in ipairs(v) do
        if type(s) ~= "table" then return false, "spots" end
        for k in pairs(s) do
            if k ~= "name" and k ~= "x" and k ~= "y" and k ~= "z" then return false, "spots" end
        end
        if not spotName(s.name) or not spotXY(s.x) or not spotXY(s.y) or not spotZ(s.z) then return false, "spots" end
    end
    return true
end
-- hordes.paid.tiers (plan points-play-1113 claim 1): 1 to 4 tiers, each { name, preset, pts, hp, limitMin? }; a
-- name like a preset's ("normal" / "hard" / "nightmare" are translated, "" reads "Tier N"). validateAll checks the
-- rest: the presets exist, pts never go down, no two names alike
local TIER_KEYS = { name = true, preset = true, pts = true, hp = true, limitMin = true }
local tierPts, tierHp, tierLimit = int(100, 100000), num(0.1, 10), int(1, 120)
local function paidTiers(v)
    if not isArray(v, 4) or #v < 1 then return false, "tiers" end
    for _, t in ipairs(v) do
        if type(t) ~= "table" then return false, "tiers" end
        for k in pairs(t) do if not TIER_KEYS[k] then return false, "tiers" end end
        if not presetName(t.name) or not presetId(t.preset) or not tierPts(t.pts) or not tierHp(t.hp)
            or (t.limitMin ~= nil and not tierLimit(t.limitMin)) then
            return false, "tiers"
        end
    end
    return true
end

-- Branch tables: named children, "*" = any id key ([%w_:-], <= 64), "*lower" = lowerId, "*id" = presetId, "#" = tier
-- key 1..10. Functions are leaves.
local POOL = { ["*"] = { enabled = bool, target = target, pts = ptsV } }
local CONTRACT = { enabled = bool, perMember = int(1, 100000), limitMin = int(5, 600), stake = int(1, 100000) }
Cf.SCHEMA = {
    daily = { swapsPerDay = int(0, 10), pts = ptsV, rarePts = ptsV, sharedPts = ptsV, pool = POOL },
    weekly = { count = int(1, 3), pts = ptsV, pool = POOL },
    quests = { playerList = bool },
    goal = { enabled = bool, pts = ptsV, growth = num(0.1, 10), rotation = statList, limits = limitsMap },
    streak = { need = int(1, 4), gracePerWeek = int(0, 7), milestones = milestones },
    newbie = { enabled = bool, pts = ptsV, title = titleId, days = int(1, 60) },
    -- titles is whole-map like the editor and Client.defs: a tier left out grants no title (owner 2026-10-27)
    achievements = { ["*"] = { enabled = bool, tiers = tiers, pts = ptsList, titles = titlesMap } },
    custom = { ["*lower"] = customDef },
    difficulty = { preset = oneOf({ "easy", "normal", "hard", "custom" }), mult = num(0.1, 10) },
    rewards = { top1 = ptsV, top3 = ptsV, top10 = ptsV, participation = ptsV, participationMin = ptsV, firstTitles = bool },
    exchange = { enabled = bool, rate = num(0.01, 1000), perDay = int(0, 1e6), min = int(1, 1e6) },
    -- point sinks (Shop.lua, Quests.swap); titles.list has exactly the four fixed ids, each a path of its own
    shop = { swap = { enabled = bool, pts = int(1, 10000), perDay = int(1, 10) },
        shield = { enabled = bool, pts = int(1, 10000), perWeek = int(1, 7) },
        titles = { enabled = bool, season = int(0, 100000),
            list = { spend_1 = int(1, 100000), spend_2 = int(1, 100000), spend_3 = int(1, 100000), spend_4 = int(1, 100000) } },
        color = { enabled = bool, pts = int(1, 100000), days = int(1, 90) } },
    -- squad contracts (Contracts.lua); validateAll: returnPct + bonusPct <= 95 (what goes back stays under the stakes),
    -- minSize <= maxSize
    contracts = { enabled = bool, returnPct = int(0, 100), bonusPct = int(0, 100), sharePct = int(0, 100),
        perDay = int(1, 20), joinMin = int(1, 60), minSize = int(2, 6), maxSize = int(2, 12), maxActive = int(1, 50),
        list = { hunt = CONTRACT, melee = CONTRACT, long = CONTRACT } },
    broadcast = { enabled = bool, minTier = int(1, 10), perMinute = int(0, 60) },
    titles = { head = bool, chat = bool },
    boards = { inactiveDays = int(7, 365), rebuildSeasonMs = int(60000, 86400000), rebuildTotalMs = int(60000, 86400000) },
    rules = { deathWipe = bool, ownLevels = bool, achvNoRank = bool },
    towns = { custom = townsCustom, disabled = townsDisabled },
    -- timed hordes (Hordes.lua); presets: id -> one set of horde knobs a window (or horde.now) plays, kinds: kindId
    -- ("vanilla", "runner", "<modId>:<id>") -> weight, points: kindId -> points per kill, hp: kindId -> health
    -- multiplier; windows, waves and spots are whole-set only. validateAll checks the result: at most
    -- C.LIMIT.MAX_PRESETS presets, each but "default" whole (hp may be left out) with a name of its own, and every
    -- window's preset exists, and so does every paid tier's; tiers by price, no two names alike; rewardPct + backPct
    -- <= 90 (a sponsored horde pays back less than it took, plan points-play-1113).
    hordes = { enabled = bool, windows = hordeWindows, maxPerDay = int(1, 24), resumeMin = int(0, 60),
        corpses = { max = int(0, 5000), afterMin = int(0, 240) },
        presets = { ["*id"] = { name = presetName, waves = hordeWaves, kinds = { ["*"] = int(0, 100) },
            points = { ["*"] = int(0, 1000) }, hp = { ["*"] = num(0.1, 10) }, limitMin = int(1, 120),
            restSec = int(0, 600), maxAlive = int(10, 2000), cap = int(1, 1000000) } },
        spots = hordeSpots,
        paid = { enabled = bool, minPledge = int(1, 10000), fundMin = int(5, 240), maxPerDay = int(1, 24),
            rewardPct = int(0, 90), backPct = int(0, 50), tiers = paidTiers, leadMin = leadV, waitMin = waitV } },
    -- the server-wide donation (Donate.lua); validateAll: the preset exists and, while on, its horde pays less than
    -- the target (cap x hp)
    donate = { enabled = bool, target = int(100, 10000000), min = int(1, 10000), day = int(1, 7), time = clock,
        preset = presetRef, hp = num(0.1, 10), leadMin = leadV, waitMin = waitV },
    ceilings = ceilingsMap,
    -- season.lengthDays only changes through the season ops (section 3.4); not a config path
}

local function child(node, key)
    if type(node) ~= "table" then return nil end
    if node[key] ~= nil then return node[key] end
    if node["*"] ~= nil and type(key) == "string" and #key <= 64 and string.find(key, "^[%w_:%-]+$") then return node["*"] end
    if node["*lower"] ~= nil and lowerId(key) then return node["*lower"] end
    if node["*id"] ~= nil and presetId(key) then return node["*id"] end
    if node["#"] ~= nil and C.isInt(key) and key >= 1 and key <= 10 then return node["#"] end
    return nil
end

-- true | false, why, the key path below node where it failed ("pool.d_kill.target")
local function checkNode(node, v)
    if type(node) == "function" then return node(v) end
    if type(v) ~= "table" then return false, "type" end
    for k, x in pairs(v) do
        local c = child(node, k)
        if c == nil then return false, "unknown", tostring(k) end
        local ok, why, at = checkNode(c, x)
        if not ok then return false, why, at and (tostring(k) .. "." .. at) or tostring(k) end
    end
    return true
end

-- "a.b.4" -> { "a", "b", 4 }; nil when malformed
function Cf.parsePath(path)
    if type(path) ~= "string" or #path < 1 or #path > 200 or string.find(path, "%.%.") or string.find(path, "^%.")
        or string.find(path, "%.$") then
        return nil
    end
    local segs = {}
    for seg in string.gmatch(path, "[^%.]+") do
        if not string.find(seg, "^[%w_:%-]+$") then return nil end
        segs[#segs + 1] = string.find(seg, "^%d+$") and tonumber(seg) or seg
    end
    if #segs == 0 or #segs > 6 then return nil end
    return segs
end

-- the schema node of a path, nil when there is none (any more)
local function nodeAt(segs)
    local node = Cf.SCHEMA
    for _, seg in ipairs(segs) do node = child(node, seg) end
    return node
end

-- true | false, why, the key path below change.path where it failed
function Cf.validate(change)
    if type(change) ~= "table" then return false, "change" end
    for k in pairs(change) do
        if k ~= "op" and k ~= "path" and k ~= "value" then return false, "change" end
    end
    local segs = Cf.parsePath(change.path)
    if segs == nil then return false, "path" end
    local node = nodeAt(segs)
    if node == nil then return false, "path" end
    if change.op == "del" then
        if change.value ~= nil then return false, "change" end
        return true
    end
    if change.op ~= "set" or change.value == nil then return false, "change" end
    return checkNode(node, change.value)
end

-- ===== overrides tree =====

local function getAt(tree, segs)
    local t = tree
    for _, s in ipairs(segs) do
        if type(t) ~= "table" then return nil end
        t = t[s]
    end
    return t
end

local function setAt(tree, segs, value)
    local t = tree
    for i = 1, #segs - 1 do
        if type(t[segs[i]]) ~= "table" then t[segs[i]] = {} end
        t = t[segs[i]]
    end
    t[segs[#segs]] = value
end

local function delAt(tree, segs)
    local chain, t = {}, tree
    for i = 1, #segs - 1 do
        t = t[segs[i]]
        if type(t) ~= "table" then return end
        chain[i] = t
    end
    t[segs[#segs]] = nil
    -- empty tables go too, up the path. A preset's own maps stay ({} is still the preset's: no kinds = all regular,
    -- validateAll presetPart); the default one's go, the Catalog fills them key by key
    for i = #segs - 1, 1, -1 do
        if i >= 4 and segs[1] == "hordes" and segs[2] == "presets" and segs[3] ~= "default" then break end
        if not Q.Store.isEmpty(chain[i]) then break end
        local parent = i == 1 and tree or chain[i - 1]
        parent[segs[i]] = nil
    end
end

local function merge(dst, src, node)
    for k, v in pairs(src) do
        local c = child(node, k)
        if type(v) == "table" and type(dst[k]) == "table" and type(c) == "table" then
            merge(dst[k], v, c)
        else
            dst[k] = U.copy(v)
        end
    end
    return dst
end

function Cf.defaults()
    return Q.Catalog and Q.Catalog.DEFAULTS or {}
end

function Cf.overrides()
    local St = Q.Store
    if not St.ready() then return {} end
    return St.root().config.overrides
end

local function effective(overrides)
    return merge(U.copy(Cf.defaults()), overrides, Cf.SCHEMA)
end

-- Effective settings; cached until the next apply. Callers must not modify the result.
function Cf.get()
    local St = Q.Store
    local rev = St.ready() and St.root().config.rev or -1
    local defaults = Cf.defaults()
    if Cf.cache == nil or Cf.cacheRev ~= rev or Cf.cacheDefaults ~= defaults then
        Cf.cache = effective(Cf.overrides())
        Cf.cacheRev, Cf.cacheDefaults = rev, defaults
    end
    return Cf.cache
end

function Cf.invalidate()
    Cf.cache = nil
end

local function validateAll(changes)
    if not isArray(changes, Cf.MAX_CHANGES) or #changes < 1 then return false, { why = "changes" } end
    for i, ch in ipairs(changes) do
        local ok, why, at = Cf.validate(ch)
        if not ok then
            local path = type(ch) == "table" and type(ch.path) == "string" and ch.path or nil
            if path and at then path = path .. "." .. at end
            return false, { index = i, path = path, why = why }
        end
    end
    -- custom achievement count limit on the resulting overrides
    local after = U.copy(Cf.overrides())
    for _, ch in ipairs(changes) do
        local segs = Cf.parsePath(ch.path)
        if ch.op == "set" then setAt(after, segs, U.copy(ch.value)) else delAt(after, segs) end
    end
    local n = 0
    for _ in pairs(after.custom or {}) do n = n + 1 end
    if n > Cf.MAX_CUSTOM then return false, { why = "custom count" } end
    -- hordes: at most MAX_PRESETS presets; every one but "default" (Catalog.DEFAULTS fills that one, a del of its
    -- override only brings them back) has every knob and a name; no two names alike; every window plays one that exists
    local eff = effective(after)
    local hz = eff.hordes
    local ids = {}
    for id in pairs(hz.presets) do ids[#ids + 1] = id end
    if #ids > C.LIMIT.MAX_PRESETS then return false, { why = "presets" } end
    U.sort(ids, function(a, b) return a < b end)
    local named = {}
    for _, id in ipairs(ids) do
        local p, at = hz.presets[id], "hordes.presets." .. id .. "."
        if id ~= "default" then
            for _, k in ipairs(PRESET_KEYS) do
                if p[k] == nil then return false, { why = "presetPart", path = at .. k } end
            end
            if p.name == nil or not string.find(p.name, "%S") then return false, { why = "presetName", path = at .. "name" } end
        end
        if p.name ~= nil and p.name ~= "" then
            if named[p.name] then return false, { why = "presetSame", path = at .. "name" } end
            named[p.name] = true
        end
    end
    for i, w in ipairs(hz.windows) do
        if hz.presets[w.preset] == nil then return false, { why = "preset", path = "hordes.windows." .. i .. ".preset" } end
    end
    local paid, low, tierNamed = hz.paid, 0, {}
    for i, t in ipairs(paid.tiers) do
        local at = "hordes.paid.tiers." .. i .. "."
        if hz.presets[t.preset] == nil then return false, { why = "preset", path = at .. "preset" } end
        if t.pts < low then return false, { why = "tierOrder", path = at .. "pts" } end
        low = t.pts
        if t.name ~= "" then
            if tierNamed[t.name] then return false, { why = "tierSame", path = at .. "name" } end
            tierNamed[t.name] = true
        end
    end
    if paid.rewardPct + paid.backPct > 90 then return false, { why = "paidBack", path = "hordes.paid.backPct" } end
    -- the donation's horde: its preset exists; while on it pays at most cap x hp, which must stay under the target
    local dn = eff.donate
    if hz.presets[dn.preset] == nil then return false, { why = "preset", path = "donate.preset" } end
    if dn.enabled and Q.Catalog.hordeScale(hz.presets[dn.preset].cap, dn.hp) >= dn.target then
        return false, { why = "donateCap", path = "donate.target" }
    end
    -- squad contracts: every member gets back less than the stake, met or not (owner 2026-11-13: no way to farm points)
    local ct = effective(after).contracts
    if ct.returnPct + ct.bonusPct > 95 then return false, { why = "contractPct", path = "contracts.bonusPct" } end
    if ct.minSize > ct.maxSize then return false, { why = "contractSize", path = "contracts.minSize" } end
    return true, after
end

-- true, rows | false, BAD_CONFIG, detail. rows = { { path, before, after } } on effective values.
function Cf.preview(changes)
    local ok, after = validateAll(changes)
    if not ok then return false, CODE.BAD_CONFIG, after end
    local nowEff, nextEff = Cf.get(), effective(after)
    local rows = {}
    for _, ch in ipairs(changes) do
        local segs = Cf.parsePath(ch.path)
        rows[#rows + 1] = { path = ch.path, before = U.copy(getAt(nowEff, segs)), after = U.copy(getAt(nextEff, segs)) }
    end
    return true, rows
end

local function pushHistory(actor, summary, changes, undoable)
    local root = Q.Store.root()
    local cfg = root.config
    cfg.histSeq = (cfg.histSeq or 0) + 1
    local h = root.history
    h[#h + 1] = { id = cfg.histSeq, at = getTimestampMs(), actor = actor, summary = summary, changes = changes,
        undoable = undoable ~= false }
    while #h > C.LIMIT.HISTORY do table.remove(h, 1) end
    return cfg.histSeq
end

function Cf.addHistory(actor, summary, changes, undoable)
    if not Q.Store.ready() or Q.Store.readOnly then return nil end
    return pushHistory(actor, summary, changes or {}, undoable)
end

-- writes changes (already validated); returns history id, rev
local function write(changes, summary, actor)
    local root = Q.Store.root()
    local ov = root.config.overrides
    local rec, boards = {}, false
    for _, ch in ipairs(changes) do
        local segs = Cf.parsePath(ch.path)
        local before = U.copy(getAt(ov, segs))
        if ch.op == "set" then setAt(ov, segs, U.copy(ch.value)) else delAt(ov, segs) end
        rec[#rec + 1] = { path = ch.path, before = before, after = U.copy(getAt(ov, segs)) }
        if segs[1] == "boards" then boards = true end
    end
    root.config.rev = root.config.rev + 1
    Cf.invalidate()
    local id = pushHistory(actor, summary, rec, true)
    if Q.Sync and Q.Sync.catalogChanged then Q.Sync.catalogChanged() end
    -- rebuild every board on the next ticks, so a new interval / inactiveDays applies now instead of after the
    -- rebuild already scheduled with the old interval (up to 24 h)
    if boards and Q.Boards then Q.Boards.dirtyAll() end
    return id, root.config.rev
end

-- validated write; leaves config.json alone (file applies come from the file)
local function applyChanges(changes, summary, actor)
    if not Q.Store.ready() or Q.Store.readOnly then return false, CODE.NOT_READY end
    local ok, detail = validateAll(changes)
    if not ok then return false, CODE.BAD_CONFIG, detail end
    local id, rev = write(changes, type(summary) == "string" and summary or "", actor)
    return true, id, rev
end

-- ===== config.json: the overrides as a file the owner can edit (section 3.5) =====
-- The private config.json holds the overrides tree (only values that differ from the
-- defaults). The server reads it at start and every POLL_MS (Server.onTick runs with nobody online too); a changed,
-- valid file is applied like a panel change: a history entry by "config.json" that can be undone. A file that does
-- not parse or validate is left as it is and the settings in effect stay; status.json, the server log and the
-- History tab say where it failed. Every other apply and undo rewrites the file, so it shows the settings in
-- effect. defaults.json, rewritten at start, holds every default value in the same shape.
Cf.FILE, Cf.STATUS_FILE, Cf.DEFAULTS_FILE = "config.json", "status.json", "defaults.json"
Cf.FILE_ACTOR = "config.json"      -- history actor and summary of a file apply
Cf.POLL_MS = 60000
Cf.FILE_BYTES = 1000000
Cf.file = Cf.file or {}            -- { last = text applied or written, nextPoll, status }

local function pad2(n) return n < 10 and ("0" .. n) or tostring(n) end

local function stripBom(text)
    -- the byte order mark some editors write: one char in Kahlua (Java strings), three bytes in standard Lua
    local b = string.byte(text, 1)
    if b == 65279 then return string.sub(text, 2) end
    if b == 239 and string.sub(text, 1, 3) == "\239\187\191" then return string.sub(text, 4) end
    return text
end

local function writeText(name, text)
    return text ~= nil and Q.Store.writeLines(Q.Store.path(name), { text }, false)
end

-- a file the first look did not use (syncFile) is still there: the History tab says where. nil once the owner deletes it
function Cf.kept()
    return Q.Store.hasAside(Q.Store.path(Cf.FILE)) or nil
end

-- st = { ok, source = "boot" | "file" | "panel", changed? (a read), why?, path?, line? }: kept for cfg.get, written to
-- status.json, and logged unless it is a panel change written fine
local function setStatus(st)
    local t = getTimestampMs()
    local y, m, d = Q.Clock.civil(math.floor(t / 86400000))
    local s = math.floor(t / 1000) % 86400
    st.at, st.rev = t, Q.Store.root().config.rev
    st.time = string.format("%d-%s-%s %s:%s:%s UTC", y, pad2(m), pad2(d), pad2(math.floor(s / 3600)),
        pad2(math.floor(s / 60) % 60), pad2(s % 60))
    st.kept = Cf.kept()
    Cf.file.status = st
    if not writeText(Cf.STATUS_FILE, U.encode(st, true)) then U.log("status.json write failed") end
    if st.why == "read" or st.why == "write" then
        U.log("config.json could not be " .. (st.why == "read" and "read" or "written") .. " (" .. st.source .. ")")
    elseif not st.ok then
        U.log("config.json not applied (" .. st.source .. "): " .. U.logSafe(st.why)
            .. (st.line and (" near line " .. st.line) or "") .. (st.path and (" at " .. U.logSafe(st.path)) or ""))
    elseif st.changed ~= nil then
        U.log("config.json read (" .. st.source .. "): " .. st.changed .. " changed, rev " .. st.rev)
    elseif st.source ~= "panel" then
        U.log("config.json written (" .. st.source .. "), rev " .. st.rev)
    end
end

local syncFile

-- writes the settings in effect to config.json; replace: whatever file is there was looked at
local function mirror(source, replace)
    if not replace then
        local lines, legacy, both = Q.Store.readPrivate(Q.Store.path(Cf.FILE), 100000)
        if legacy or both then return syncFile(source) end   -- not looked at yet (locked, or the folder took no file)
        if lines == false then return setStatus({ ok = false, source = source, why = "read" }) end
    end
    local text = U.encode(Cf.overrides(), true)
    if writeText(Cf.FILE, text) then
        Cf.file.last = text
        setStatus({ ok = true, source = source })
    else
        setStatus({ ok = false, source = source, why = "write" })
    end
end

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not same(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

-- t without the empty groups; an empty list (no streak milestones) is a setting and stays
local function compact(t, node)
    local out = {}
    for k, v in pairs(t) do
        local c = child(node, k)
        if type(v) == "table" and type(c) == "table" then
            v = compact(v, c)
            if Q.Store.isEmpty(v) then v = nil end
        end
        out[k] = v
    end
    return out
end

-- an overrides tree as a file had it: numbers as they are written, the old hordes keys of a history from before them
-- moved, and no empty groups (undoing a change can leave one that was not there, or drop one that was). compact comes
-- last: migrate fills the kinds / points a preset lacks, so without them there it can only be a preset's empty ones.
local function asFile(tree)
    local t = U.copy(tree)
    Cf.migrate(t)
    return U.encode(compact(t, Cf.SCHEMA), true)
end

-- Takes changes back out of state; false at a key that has moved since: its old value has no place in today's settings.
local function takeBack(state, changes)
    for i = #changes, 1, -1 do
        local c = changes[i]
        local segs = Cf.parsePath(c.path)
        if nodeAt(segs) == nil then return false end
        if c.before == nil then delAt(state, segs) else setAt(state, segs, U.copy(c.before)) end
    end
    return true
end

-- How a file stands to the settings in effect. nil: use it, it is them or an edit. "past": what they were before one of
-- the changes the history still holds. "unsure": two files (two) and a history that does not go back all the way, so an
-- earlier state may be missing from it, or settled: this one was not used, and a crash came before the receipt. What is
-- not known to be newer counts as earlier.
local function past(tree, two, settled)
    local state, h, text = U.copy(Cf.overrides()), Q.Store.root().history, asFile(tree)
    if text == asFile(state) then return nil end
    local whole = #h < C.LIMIT.HISTORY
    for i = #h, 1, -1 do
        if h[i].undoable ~= false then   -- horde.now, season.length: not settings
            if not takeBack(state, h[i].changes or {}) then whole = false; break end
            if text == asFile(state) then return "past" end
        end
    end
    return (settled or two and not whole) and "unsure" or nil
end

-- changes that turn the overrides into tree: set each family that differs, del each family the file leaves out
local function changesTo(tree)
    local ov, changes = Cf.overrides(), {}
    for k, v in pairs(tree) do
        if not same(v, ov[k]) then changes[#changes + 1] = { op = "set", path = tostring(k), value = v } end
    end
    for k in pairs(ov) do
        if tree[k] == nil then changes[#changes + 1] = { op = "del", path = tostring(k) } end
    end
    U.sort(changes, function(a, b) return a.path < b.path end)
    return changes
end

-- Rewrites the old hordes keys of an overrides-shaped tree in place; true when anything changed. Keys the old tree did
-- not override keep the new defaults. An old key that does not convert stays, so the tree fails validation on its path
-- (status.json names it): a value the old validation would have refused (no silent new default), or one next to its
-- new key (an edit in the old shape is not dropped).
-- 1. Before 2026-10-27 (0.2.0, design plan-hordes-1027): from / to / chance -> the first window (every weekday),
--    count { a, b } -> one wave of their average with no per-player growth, perZombie -> the points of vanilla, runner
--    and every kind with a weight; split goes (only the kill-value share is left).
-- 2. Before the presets (2026-10-28, design plan-presets-1028): waves, kinds, points, cap, limitMin, restSec and
--    maxAlive move to presets.default. A top-level leadMin / waitMin the old validation took goes into every window
--    (a tree without windows gets the default ones first) unless a window has its own already (the old key next to
--    the new one stays); every window still without them gets OLD_LEAD / OLD_WAIT, the old defaults, and plays
--    "default".
-- 3. Every preset but "default" is whole (review r1, 2026-10-28): the knobs it leaves out (not name, not hp) come from
--    the default preset of Catalog.DEFAULTS, so config.json is written back whole.
-- 4. Before the paid tiers (0.8.0, plan points-play-1113): hordes.paid.pts / preset -> one tier { name "normal", that
--    preset ("default" when only pts was set), those pts (OLD_PAID_PTS when only preset was set), hp 1 }. A tree
--    that set neither gets the default tiers. A 0.7.0 rewardPct (0..90) that set no backPct and would go over 90 with
--    the default backPct (validation paidBack) gets backPct = 90 - rewardPct: what it paid before plus the share back
--    stays within 90, and the tree still applies.
local oldChance, oldCount, oldPer, oldReward = int(0, 100), int(1, 100), int(0, 1000), int(0, 90)
local OLD_LEAD, OLD_WAIT, OLD_PAID_PTS = 15, 60, 600
function Cf.migrate(tree)
    local h = type(tree) == "table" and tree.hordes or nil
    if type(h) ~= "table" then return false end
    local changed = false
    if h.from ~= nil or h.to ~= nil or h.chance ~= nil then
        -- only a missing key takes the default: false is a value, and the old validation refused it
        local from, to, chance = h.from, h.to, h.chance
        if from == nil then from = "19:00" end
        if to == nil then to = "23:00" end
        if chance == nil then chance = 30 end
        if h.windows == nil and clock(from) and clock(to) and oldChance(chance) then
            h.windows = { { days = "1234567", from = from, to = to, chance = chance } }
            h.from, h.to, h.chance, changed = nil, nil, nil, true
        end
    end
    if h.count ~= nil then
        local c = h.count
        if h.waves == nil and isArray(c, 2) and #c == 2 and oldCount(c[1]) and oldCount(c[2]) and c[1] <= c[2] then
            h.waves = { { base = math.floor((c[1] + c[2]) / 2 + 0.5), perPlayer = 0 } }
            h.count, changed = nil, true
        end
    end
    if h.perZombie ~= nil then
        local p = h.perZombie
        if h.points == nil and oldPer(p) then
            h.points = { vanilla = p, runner = p }
            if type(h.kinds) == "table" then
                for k in pairs(h.kinds) do h.points[k] = p end
            end
            h.perZombie, changed = nil, true
        end
    end
    if h.split ~= nil then h.split, changed = nil, true end
    -- 2. presets
    for _, k in ipairs(PRESET_KEYS) do
        if h[k] ~= nil and (h.presets == nil or type(h.presets) == "table") then
            h.presets = h.presets or {}
            if h.presets.default == nil then h.presets.default = {} end
            local d = h.presets.default
            if type(d) == "table" and d[k] == nil then d[k], h[k], changed = h[k], nil, true end
        end
    end
    -- moves only a value the old validation took, and only when no window has its own
    local function movable(key, v, ok)
        if v == nil or not ok(v) or (h.windows ~= nil and type(h.windows) ~= "table") then return false end
        for _, w in ipairs(h.windows or {}) do
            if type(w) == "table" and w[key] ~= nil then return false end
        end
        return true
    end
    local lead, wait = h.leadMin, h.waitMin
    local moveLead, moveWait = movable("leadMin", lead, leadV), movable("waitMin", wait, waitV)
    if (moveLead or moveWait) and h.windows == nil then
        h.windows, changed = U.copy(Cf.defaults().hordes.windows), true
    end
    if type(h.windows) == "table" then
        for _, w in ipairs(h.windows) do
            if type(w) == "table" then
                if w.preset == nil then w.preset, changed = "default", true end
                if moveLead then w.leadMin, changed = lead, true elseif w.leadMin == nil then w.leadMin, changed = OLD_LEAD, true end
                if moveWait then w.waitMin, changed = wait, true elseif w.waitMin == nil then w.waitMin, changed = OLD_WAIT, true end
            end
        end
    end
    if moveLead then h.leadMin, changed = nil, true end
    if moveWait then h.waitMin, changed = nil, true end
    -- 3. whole presets
    if type(h.presets) == "table" then
        local def = Cf.defaults().hordes.presets.default
        for id, p in pairs(h.presets) do
            if id ~= "default" and type(p) == "table" then
                for _, k in ipairs(PRESET_KEYS) do
                    if p[k] == nil then p[k], changed = U.copy(def[k]), true end
                end
            end
        end
    end
    -- 4. paid tiers
    local p = h.paid
    if type(p) == "table" and (p.pts ~= nil or p.preset ~= nil) and p.tiers == nil then
        local pts, preset = p.pts, p.preset
        if pts == nil then pts = OLD_PAID_PTS end
        if preset == nil then preset = "default" end
        if tierPts(pts) and presetId(preset) then
            p.tiers = { { name = "normal", preset = preset, pts = pts, hp = 1 } }
            p.pts, p.preset, changed = nil, nil, true
        end
    end
    if type(p) == "table" and p.backPct == nil and oldReward(p.rewardPct)
        and p.rewardPct + Cf.defaults().hordes.paid.backPct > 90 then
        p.backPct, changed = 90 - p.rewardPct, true
    end
    return changed
end

-- source "boot" | "file" | "panel"; first: lines are from the first look at a file of before the folder moved
local function applyFile(text, source, lines, first)
    local tree, why, line = U.decode(text, Cf.FILE_BYTES)
    if type(tree) ~= "table" or not string.find(text, "^%s*{") then
        return setStatus({ ok = false, source = source, why = why == "TOO_LARGE" and "too large" or "json", line = line })
    end
    local migrated = Cf.migrate(tree)
    local changes = changesTo(tree)
    if #changes > 0 then
        local ok, code, detail = applyChanges(changes, Cf.FILE_ACTOR, Cf.FILE_ACTOR)
        if not ok then
            detail = type(detail) == "table" and detail or {}
            return setStatus({ ok = false, source = source, why = detail.why or code, path = detail.path })
        end
        Q.Audit.add("admin", Cf.FILE_ACTOR, nil, { op = "cfg.file" })
        if Q.EventLog then Q.EventLog.write("admin", Cf.FILE_ACTOR, { op = "cfg.file" }) end
    end
    if first and not Q.Store.adopt(Q.Store.path(Cf.FILE), lines, false) then
        Cf.file.last = nil
        return setStatus({ ok = false, source = source, why = "write" })
    end
    -- a crash inside the write loses the file, so the new shape is written only at a start whose world was saved with these
    -- settings: anywhere else the file may be the only place an edit is in
    if migrated and not first and source == "boot" and #changes == 0 then mirror(source, false)
    else setStatus({ ok = true, source = source, changed = #changes }) end
end

-- the overrides tree of a file that would apply, else nil
local function parse(lines)
    local text = stripBom(table.concat(lines, "\n"))
    local tree = string.find(text, "^%s*{") and U.decode(text, Cf.FILE_BYTES)
    if type(tree) ~= "table" then return nil end
    Cf.migrate(tree)
    local changes = changesTo(tree)
    return (#changes == 0 or validateAll(changes)) and tree or nil
end

function syncFile(source)
    local f, path = Cf.file, Q.Store.path(Cf.FILE)
    local lines, legacy, both, damaged = Q.Store.readPrivate(path, 100000)
    local first = legacy or both
    if lines == false and not (first and damaged) then
        f.last = nil
        return setStatus({ ok = false, source = source, why = "read" })
    end
    if first then
        -- The first look at files from before the folder moved. The settings in effect are in the world, so a file that
        -- would not apply, or that is one of their earlier states, is not used: it is kept and they are written out.
        -- Anything else is an owner's edit (or the settings themselves) and applies below.
        local tree = lines and parse(lines)
        -- only the old file, but another beside it: a crash after a new one was set aside. With .kept.txt it was settled.
        local old = tree and past(tree, both or Q.Store.hasNew(path .. ".bad.txt"),
            legacy and Q.Store.hasNew(path .. ".kept.txt"))
        if not tree or old then
            -- an old file stays where it is; it gets a copy only when it is damaged or may be an edit
            if (both or old == "unsure" or not tree) and not Q.Store.setAside(path, tree and ".kept" or ".bad") then
                f.last = nil
                return setStatus({ ok = false, source = source, why = "write" })
            end
            -- cut short: by the game, or by a crash while the old file was being copied; the old one decides
            if not tree and both then return syncFile(source) end
            U.log("config.json: the " .. (both and "new" or "old")
                .. " file does not apply or is older than the settings in effect; not used, settings written again")
            mirror(source, true)
            -- the receipt last: a crash in between leaves two files, and the new one is the settings in effect or cut short
            if f.status.ok then Q.Store.adopt(path, nil, false) end
            return
        end
    end
    if not lines then return mirror(source, true) end
    local text = stripBom(table.concat(lines, "\n"))
    if text == f.last and not first then return end
    f.last = text
    if legacy then U.log("legacy settings source: Zomboid/Lua/" .. path) end
    applyFile(text, source, lines, first)
end

-- true, historyId, rev | false, code, detail
function Cf.apply(changes, summary, actor)
    local ok, id, rev = applyChanges(changes, summary, actor)
    if ok then mirror("panel", false) end
    return ok, id, rev
end

function Cf.undo(historyId, actor)
    if not Q.Store.ready() or Q.Store.readOnly then return false, CODE.NOT_READY end
    local entry
    for _, h in ipairs(Q.Store.root().history) do if h.id == historyId then entry = h end end
    if entry == nil then return false, CODE.NOT_FOUND end
    if entry.undoable == false then return false, CODE.BAD_CONFIG end
    local changes = {}
    for i = #entry.changes, 1, -1 do
        local r = entry.changes[i]
        if r.before == nil then changes[#changes + 1] = { op = "del", path = r.path }
        else changes[#changes + 1] = { op = "set", path = r.path, value = r.before } end
    end
    if #changes == 0 then return false, CODE.BAD_CONFIG end
    -- a change from before a schema change (old hordes keys) no longer validates: refused like a bad apply
    local ok, detail = validateAll(changes)
    if not ok then return false, CODE.BAD_CONFIG, detail end
    local id, rev = write(changes, "undo #" .. tostring(historyId), actor)
    mirror("panel", false)
    return true, id, rev
end

function Cf.historyRows()
    local rows = {}
    if not Q.Store.ready() then return rows end
    for _, h in ipairs(Q.Store.root().history) do
        rows[#rows + 1] = { id = h.id, at = h.at, actor = h.actor, summary = h.summary, n = #(h.changes or {}),
            undoable = h.undoable }
    end
    return rows
end

-- Server.onInitGlobalModData, after Store.init: rewrites defaults.json, then applies config.json, or writes it
-- when there is none yet
function Cf.fileBoot()
    Cf.file = { nextPoll = getTimestampMs() + Cf.POLL_MS }
    if not Q.Store.ready() or Q.Store.readOnly then return end
    U.log("settings files: Zomboid/" .. U.storageRoot() .. Q.Store.path(""))
    if Cf.migrate(Q.Store.root().config.overrides) then
        Cf.invalidate()
        U.log("config: hordes settings moved to the windows / presets shape")
    end
    local defaults, all = {}, Cf.defaults()
    for k in pairs(Cf.SCHEMA) do defaults[k] = all[k] end
    if not writeText(Cf.DEFAULTS_FILE, U.encode(defaults, true)) then U.log("defaults.json write failed") end
    syncFile("boot")
end

-- Server.onTick: poll for manual edits.
function Cf.fileTick(now)
    local f = Cf.file
    if f.nextPoll == nil or now < f.nextPoll then return end
    f.nextPoll = now + Cf.POLL_MS
    if not Q.Store.ready() or Q.Store.readOnly then return end
    syncFile("file")
end
