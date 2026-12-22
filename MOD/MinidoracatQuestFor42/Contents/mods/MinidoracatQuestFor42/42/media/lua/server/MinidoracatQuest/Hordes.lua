-- MinidoracatQuest/Hordes.lua: timed horde events (docs/ARCHITECTURE.md section 5.10).
-- Settings are Config hordes.* (config.json covers them); live state is root.hordes (section 3.1).
-- Schedule: every window (its weekdays, from-to in the sandbox TimezoneOffset, not the reward day) rolls once an hour
-- with its chance; hordes.maxPerDay counts the hordes of all windows of a local day; one horde at a time. A window
-- plays one of hordes.presets (a named set of waves, kinds, points, hp, cap, limitMin, restSec, maxAlive; H.presetOf)
-- and has its own leadMin and waitMin. A planned horde copies its preset, is announced leadMin before its start, then
-- runs its waves: each waits up to waitMin for a verified player within RANGE tiles, is sized by the players near
-- (Catalog.hordeWaveSize) and comes in batches from exits on a ring around the spot, at most maxAlive alive at once,
-- more as they die, each with its kind's health times hp (at most HP_MAX). The engine spawns only on loaded squares
-- (addZombiesInOutfit returns an empty list for a nil square, 42.21.0 LuaManager.java:10626-10630) and the server keeps
-- at least 48 tiles loaded around a player, so an exit stays within REACH of a player and GAP away from every player.
-- The server runs no zombie AI: a sound at the spot every LURE_MS goes to the clients that own the zombies (addSound,
-- WorldSoundManager) and draws them in. A wave all gone while a player is near = cleared (its kill value is kept),
-- restSec of rest, the next wave; the last one cleared = success. endsAt (limitMin per wave) reached = failed, the rest
-- cleared (H.clearZombie). Every end pays the kill value of the cleared waves (points per kind), at most cap a horde,
-- split by it.
-- IsoZombie objects are reused by the engine (VirtualZombieManager.java:728-742), so H.live is memory only and an
-- entry counts while the zombie keeps the online id it spawned with (single player: while the cell lists it, see
-- same): removeFromWorld (virtualised, walked away) sets it to -1 and a reuse hands out a new one; a reused object
-- also loses its entry at OnZombieCreate (H.onZombieCreate). Those stop counting and stay as normal zombies. A boot
-- (a restart, or a crash back to the last save) carries a horde on: an active wave waits again with what was left,
-- and on a dedicated server that horde starts no wave for hordes.resumeMin (H.boot, H.hold; plan
-- quest-horde-restart-corpses-1101). A horde planned after the boot keeps its own lead.
-- Corpses (hordes.corpses): the server lists a horde zombie's corpse as it sees it made (the corpse that got the
-- zombie's inventory: its square, ObjectID and death time); over max the oldest go, afterMin after the end a sweep of
-- the spot removes the listed rest (H.corpseTick). Corpses not listed are never removed.
-- Kinds: built-in vanilla and runner (z:doSprinter() at spawn, IsoZombie.java:5563; never doZombieSpeed(1), which
-- rolls); other mods add "<modId>:<id>" kinds through v1.registerHordeKind. Quest owns timing, counting, clearing.
-- Manual starts (horde.now, design r12 and plan-presets-1028) play a preset (default "default"), announce lead minutes
-- ahead (0 = at once) and wait wait minutes for players (default 60). Players within RANGE get one
-- personal reminder REMIND_MS before the start. Participants' stats (horde.joined / kills / mvp) feed achievements and
-- the player Hordes page, which lists the recent results from root.hordes.log (H.recent, in the records reply).
-- Players dying near a spawned horde are listed and announced (H.onDeath); at a success or failure the ones still
-- there (online, alive, within CLEAR_RANGE) get the full result (H.result, command hordeResult), anyone can ask for it.
-- Such a death also marks that player's corpse, for them only (marks.json, H.markTick; plan quest-corpse-highlight-1102).
-- Sponsored hordes (hordes.paid, plan points-sinks-1112; tiers plan points-play-1113): players pledge balance points
-- into root.hordes.fund for one tier (its preset, price, toughness hp); full, it is planned once no horde is on (actor
-- "fund", health and points x hp, cap at most rewardPct of the fund, not counted in perDay but in paidDay); a fund not
-- full by its expiry, or that cannot be planned, is paid back to everyone (H.fundTick); cleared, every sponsor gets
-- backPct of their share back (H.finish). The server-wide donation (Donate.lua) plans its horde through H.plan too.

if isClient() then return end

MinidoracatQuest = MinidoracatQuest or {}
local MQ = MinidoracatQuest
require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Util"
require "MinidoracatQuest/Catalog"
require "MinidoracatQuest/Sandbox"
require "MinidoracatQuest/Store"
require "MinidoracatQuest/Clock"
require "MinidoracatQuest/Config"
require "MinidoracatQuest/Identity"
require "MinidoracatQuest/EventLog"
require "MinidoracatQuest/Stats"
require "MinidoracatQuest/Points"
require "MinidoracatQuest/Net"
require "MinidoracatQuest/Sync"
require "MinidoracatQuest/Server"
require "MinidoracatQuest/Towns"

local first = MQ.Hordes == nil
local H = MQ.Hordes or {}
MQ.Hordes = H
local C, U = MQ.Contract, MQ.Util
local CODE = C.CODE

local MIN, HOUR, DAY = 60000, 3600000, 86400000
H.RANGE = 30              -- tiles (2D) from the spot: players this close start a wave, size it and get the reminder
H.MAX_TRIES = 10          -- batches in a row that gave no zombie: none of the wave yet = failed "spawn", else the rest go
H.BATCH = 40              -- zombies spawned per tick at most
H.EXITS = 8               -- exit directions around the spot, from the wave's random angle
H.RING_MIN, H.RING_MAX = 30, 40   -- exit distance from the spot (tiles)
H.GAP = 25                -- an exit is at least this far (2D) from every living player
H.REACH = 43              -- and within this many tiles (Chebyshev) of one: 48 loaded (smallest client) minus the 5 of
                          -- the 11 x 11 spawn area
H.LURE_MS = 5000          -- the lure sound at the spot repeats this often while horde zombies are alive
H.LURE_REACH = 48         -- tiles the lure should carry after the hearing cuts: RING_MAX plus SPREAD
H.LURE_MAX = 49           -- radius cap: from 50 the sound also stirs the virtual (unloaded) population, wild zombies
                          -- past maxAlive (ZombiePopulationManager.java:489-505); loaded wild ones in range come anyway
H.SPREAD = 8              -- a spawn lands up to this far (2D) from its exit: the 11 x 11 area's corner (5 x sqrt 2)
H.CLEAR_RANGE = 50        -- a wave counts as cleared with a player this close (2D): the exits, the scatter and a chase
H.LAST_MS = 10 * MIN      -- players see the last result this long after it ended
H.LOG = 20                -- root.hordes.log entries kept
H.RECENT = 10             -- results in the records reply (the player Hordes page)
H.DEATHS_MAX = 50         -- deaths listed per horde (the first of each account)
H.DEATH_MS = 2000         -- deaths within this long of the first one go out as one toast
H.RESULT_ROWS = 100       -- rows of a result by kills; a player further down gets their own row appended
H.REMIND_MS = 2 * MIN     -- the personal reminder to players near the spot comes this long before the start
H.HP_MAX = 30             -- spawn health cap: the zombie packet sends health x 1000 as a short, so above 32.767 it
                          -- wraps negative on the clients (42.21.0 NetworkZombieAI.java:169, NetworkZombiePacker.java:243)
H.MAX_PER_MOD, H.MAX_PACK = 8, 32
H.CORPSE_BATCH = 100      -- listed corpses removed per tick at most: one burst of 2,750 held a client frame 461 ms
                          -- (quest-cperf-main-1101a); squares looked up per tick: about twice this
H.SWEEP_R = 60            -- a sweep removes the listed corpses up to this many tiles (each axis) from the spot
H.SWEEPS = 32             -- pending sweeps kept (one per spot)
H.SWEEP_RETRY_MS, H.SWEEP_TRIES = MIN, 30   -- a pass that met listed corpses on squares not loaded goes again this
                          -- much later, this many times at most
H.SEQ_FILES = { "horde-seq-1.txt", "horde-seq-2.txt" }   -- the highest horde id, the two files in turn: Global
                          -- ModData goes back with a crash, these files do not
H.kinds = H.kinds or {}   -- id -> { id, nameKey, spawn = fn(x, y, z, n) -> ArrayList | Lua array, modId? }
H.live = H.live or {}     -- IsoZombie -> { horde, onlineId, kind }; memory only
H.dying = H.dying or {}   -- inventory (ItemContainer) of a dead horde zombie -> { h, z, onlineId }: corpse not listed
                          -- yet; memory only
H.passSeen = H.passSeen or {}   -- sweep -> { [entry] = true }: entries its current pass found not loaded; memory only
H.lastTick = H.lastTick or 0
H.lureAt = H.lureAt or 0  -- next lure sound (ms); memory only
H.spawnErr = H.spawnErr or {}   -- kind id -> the horde id its spawn error was logged for; memory only
-- H.deathQ = { horde, due, users }: the deaths not announced yet (H.onDeath, flushed by H.step / H.finish); memory only

local function hordes() return MQ.Store.root().hordes end
local function settings() return MQ.Config.get().hordes end
local function dirty() MQ.Sync.dirty(nil, "hordes") end

-- fn(item) over a Java list (size/get) or a Lua array
local function each(list, fn)
    if type(list) == "table" and list.size == nil then
        for i = 1, #list do fn(list[i]) end
    elseif list ~= nil then
        for i = 0, list:size() - 1 do fn(list:get(i)) end
    end
end

-- ---------- kinds ----------

-- LuaManager.java:10433: each zombie on a random square of the 11 x 11 area; unloaded squares give fewer. A reused
-- zombie object keeps useless from its last life (VirtualZombieManager.java:271-329 does not reset it; only setUseless
-- and the debug "Useless" outfits write it, IsoZombie.java:3220-3221, :4768) and a useless zombie ignores every sound
-- and drops its target (:1594, :2060), so it stands at its exit through the lure (quest-hz-1027h-l). Since 42.22
-- addZombiesInOutfit* itself calls setUseless(isUseless) (default false, 42.22.2 LuaManager.addZombiesInOutfit); the
-- call below stays as the 42.21 guard. The built-in kinds want ordinary zombies; registered kinds set their own flags.
local function area(x, y, z, n)
    local list = addZombiesInOutfitArea(x - 5, y - 5, x + 5, y + 5, z, n, nil, 50)
    each(list, function(zed) if instanceof(zed, "IsoZombie") then zed:setUseless(false) end end)
    return list
end

H.kinds.vanilla = { id = "vanilla", nameKey = "IGUI_MQ_Horde_Kind_vanilla", spawn = area }
H.kinds.runner = { id = "runner", nameKey = "IGUI_MQ_Horde_Kind_runner", spawn = function(x, y, z, n)
    local list = area(x, y, z, n)
    -- fixed sprinter (speedType 1, lunger); the walk type reaches every client in the zombie packet
    each(list, function(zed) if instanceof(zed, "IsoZombie") then zed:doSprinter() end end)
    return list
end }

local function idOk(s, max, pattern)
    return type(s) == "string" and #s >= 1 and #s <= max and string.find(s, pattern) ~= nil
end

-- v1.registerHordeKind: spec = { modId, id, nameKey, spawn }; key "<modId>:<id>" (<= 64 chars: the config weight
-- key limit); <= MAX_PER_MOD per modId, <= MAX_PACK in all; registering a key again replaces it.
function H.registerKind(spec)
    if type(spec) ~= "table" or not idOk(spec.modId, 64, "^[%w_%-]+$") or not idOk(spec.id, 32, "^[%w_%-]+$")
        or not idOk(spec.nameKey, 128, "^[%w_]+$") or type(spec.spawn) ~= "function" then
        return nil, "invalid_args"
    end
    local key = spec.modId .. ":" .. spec.id
    if #key > 64 then return nil, "invalid_args" end
    if H.kinds[key] == nil then
        local mine, all = 0, 0
        for _, k in pairs(H.kinds) do
            if k.modId ~= nil then
                all = all + 1
                if k.modId == spec.modId then mine = mine + 1 end
            end
        end
        if mine >= H.MAX_PER_MOD or all >= H.MAX_PACK then return nil, "invalid_args" end
    end
    H.kinds[key] = { id = key, nameKey = spec.nameKey, spawn = spec.spawn, modId = spec.modId }
    return true
end

-- { { id, nameKey, builtin } }: built-in kinds in Contract order, then registered kinds by id
function H.kindList()
    local out, packs = {}, {}
    for _, id in ipairs(C.HORDE_KINDS) do
        out[#out + 1] = { id = id, nameKey = H.kinds[id].nameKey, builtin = true }
    end
    for id, k in pairs(H.kinds) do
        if k.modId ~= nil then packs[#packs + 1] = { id = id, nameKey = k.nameKey, builtin = false } end
    end
    U.sort(packs, function(a, b) return a.id < b.id end)
    for _, k in ipairs(packs) do out[#out + 1] = k end
    return out
end

-- { { kind, n, nameKey } } over the registered kinds with weight > 0 (Catalog.hordeMix: n sums to count, floors then
-- the remainder to the largest weights). No usable weight: all vanilla.
function H.mix(weights, count)
    local ids = {}
    for i, k in ipairs(H.kindList()) do ids[i] = k.id end
    local out = MQ.Catalog.hordeMix(ids, weights, count)
    for _, m in ipairs(out) do m.nameKey = H.kinds[m.kind].nameKey end
    return out
end

-- ---------- windows and hourly rolls (pure; tz = hours east of UTC) ----------

function H.hm(s)
    local h, m = string.match(tostring(s), "^(%d%d?):(%d%d)$")
    if h == nil then return nil end
    return tonumber(h) * 60 + tonumber(m)
end

local function localDay(now, tz)
    return math.floor((now + tz * HOUR) / DAY)
end

local function dayKey(d)
    local y, m, dd = MQ.Clock.civil(d)
    return string.format("%d-%02d-%02d", y, m, dd)
end

-- 1 = Monday .. 7 = Sunday of local day d (day 0, 1970-01-01, was a Thursday)
function H.weekday(d)
    return (d + 3) % 7 + 1
end

local function onDay(win, d)
    return string.find(win.days, tostring(H.weekday(d))) ~= nil
end

function H.winKey(win)
    return win.from .. "-" .. win.to .. "-" .. win.days
end

-- one roll key per window: winKey, with #2, #3 on a repeat, so identical windows keep their own slots and chances
function H.winKeys(windows)
    local keys, seen = {}, {}
    for i, win in ipairs(windows) do
        local key = H.winKey(win)
        seen[key] = (seen[key] or 0) + 1
        keys[i] = seen[key] > 1 and key .. "#" .. seen[key] or key
    end
    return keys
end

-- start and end ms of local day d's window; to < from runs past midnight, to == from is all day
function H.windowOf(win, d, tz)
    local from, to = H.hm(win.from) or 0, H.hm(win.to) or 0
    local len = to - from
    if len <= 0 then len = len + 1440 end
    local ws = d * DAY - tz * HOUR + from * MIN
    return ws, ws + len * MIN
end

-- the day of win that now belongs to (its rolls start win.leadMin before it opens; only its weekdays): d, ws, we, slot
-- count; nil outside. The later day wins, so an all-day window's next day starts rolling lead minutes before midnight
-- (no slot of the earlier day rolls that late).
function H.window(win, now, tz)
    local lead = win.leadMin * MIN
    local d0 = localDay(now, tz)
    for d = d0 + 1, d0 - 1, -1 do
        if onDay(win, d) then
            local ws, we = H.windowOf(win, d, tz)
            if ws - lead <= now and now < we then return d, ws, we, math.ceil((we - ws) / HOUR) end
        end
    end
    return nil
end

-- slot k (0-based): start, end (the window end caps the last one), roll time
function H.slot(ws, we, k, leadMin)
    local s = ws + k * HOUR
    return s, math.min(s + HOUR, we), s - leadMin * MIN
end

-- A window's roll state for local day `key` starting at ws (pure). Slot numbers count from the window start, so a
-- start moved by an admin (a new winKey too) restarts them at 0; the day's count lives apart in perDay.
local function rollFor(roll, key, ws)
    if roll ~= nil and roll.day == key and roll.ws == ws then return roll end
    return { day = key, ws = ws, slot = 0 }
end

-- one more on local day key of map (perDay, paidDay); keeps the last 3 days
local function countDay(map, key)
    map[key] = (map[key] or 0) + 1
    local keys = {}
    for k in pairs(map) do keys[#keys + 1] = k end
    if #keys <= 3 then return end
    U.sort(keys, function(a, b) return a > b end)
    for i = 4, #keys do map[keys[i]] = nil end
end

-- Takes every slot of every window whose roll time has passed. A slot that already ended (server down) is skipped,
-- not rolled late. Rolls of windows no longer in the settings are dropped.
function H.roll(now, cfg, tz)
    local h = hordes()
    local rolls, keep, keys = h.roll, {}, H.winKeys(cfg.windows)
    for i, win in ipairs(cfg.windows) do
        local key = keys[i]
        keep[key] = true
        local d, ws, we, K = H.window(win, now, tz)
        if d ~= nil then
            local dk = dayKey(d)
            local r = rollFor(rolls[key], dk, ws)
            rolls[key] = r
            while r.slot < K do
                local s, e, at = H.slot(ws, we, r.slot, win.leadMin)
                if now < at then break end
                r.slot = r.slot + 1
                if now < e and cfg.enabled and #cfg.spots > 0 and h.cur == nil and (h.perDay[dk] or 0) < cfg.maxPerDay
                    and ZombRand(100) < win.chance then
                    -- a whole minute in [max(slot start, now + lead), slot end): the announcement keeps its lead
                    local lo = math.ceil(math.max(s, now + win.leadMin * MIN) / MIN)
                    local hi = math.ceil(e / MIN) - 1
                    if hi >= lo and H.plan(cfg, (lo + ZombRand(hi - lo + 1)) * MIN, nil, win) ~= nil then
                        countDay(h.perDay, dk)
                    end
                end
            end
        end
    end
    local old = {}
    for key in pairs(rolls) do
        if not keep[key] then old[#old + 1] = key end
    end
    for _, key in ipairs(old) do rolls[key] = nil end
end

-- the next roll time of one window, nil when none in the next week
local function nextOf(win, cfg, now, tz, roll, perDay)
    local from
    local d, ws, we, K = H.window(win, now, tz)
    if d ~= nil then
        local r = rollFor(roll, dayKey(d), ws)
        if r.slot < K and (perDay[dayKey(d)] or 0) < cfg.maxPerDay then
            local _, _, at = H.slot(ws, we, r.slot, win.leadMin)
            return at
        end
        from = d + 1
    else
        from = localDay(now, tz)
    end
    for dd = from, from + 7 do
        if onDay(win, dd) and (perDay[dayKey(dd)] or 0) < cfg.maxPerDay then
            local at = H.windowOf(win, dd, tz) - win.leadMin * MIN
            if at > now then return at end
        end
    end
    return nil
end

-- next roll ms over all windows for the admin page, nil when off or without spots
function H.nextRoll(cfg, now, tz, rolls, perDay)
    if not cfg.enabled or #cfg.spots == 0 then return nil end
    local best, keys = nil, H.winKeys(cfg.windows)
    for i, win in ipairs(cfg.windows) do
        local at = nextOf(win, cfg, now, tz, rolls[keys[i]], perDay)
        if at ~= nil and (best == nil or at < best) then best = at end
    end
    return best
end

-- ---------- one horde ----------

-- a preset of cfg (Config hordes), "default" when id names none. Every preset is whole: the default one merges
-- Catalog.DEFAULTS, the others are filled when config.json is read (Config.migrate) and refused without a knob
-- (Config validateAll); only hp may be left out (= x 1). The tables are cfg's: copy before keeping them.
function H.presetOf(cfg, id)
    return cfg.presets[id] or cfg.presets.default
end

-- the highest horde id in the private files (0 when none): h.seq is in Global ModData and goes back with a crash,
-- the event log does not (quest-rs-1101a: ref horde:1 twice). Ids go to the two files in turn: a crash while one is
-- rewritten (emptied, not written yet) leaves the previous id in the other, and that + 1 is the id being written,
-- which was never handed out (H.plan hands an id out only once it is read back).
local function seqFile()
    local best = 0
    for _, f in ipairs(H.SEQ_FILES) do
        local path = MQ.Store.path(f)
        -- a slot without a number in either folder counts for nothing: the other slot and h.seq are there, and a
        -- repeated id only makes two log refs alike
        local id, readable = MQ.Store.readParsed(path, function(lines)
            local n = tonumber(lines[1])
            return C.isInt(n) and n >= 1 and n <= 4294967295 and n   -- H.plan hands out none above that
        end)
        if not readable then return nil end   -- locked: no horde now, the next try reads again
        best = math.max(best, id or 0)
    end
    return best
end

-- win = { preset, leadMin, waitMin, terms? }: the window that rolled it, or horde.now's; actor nil = an automatic
-- roll. terms: a preset table copied earlier (a sponsored fund's, review r2 A2-1), played instead of win.preset's
-- today. The preset's knobs are copied so later setting changes leave it alone; cur.preset is its name ("" = the
-- default one). Returns the new cur, or nil, CODE.FILE_ERROR when its id did not reach its file: an id handed out
-- without it could come again after a crash before the next world save (review 2026-11-02).
function H.plan(cfg, startMs, actor, win)
    local h, p = hordes(), win.terms or H.presetOf(cfg, win.preset)
    local last = seqFile()
    -- Kahlua's modulo uses a signed 32-bit quotient. Don't let the slot index wrap.
    if not last or math.max(h.seq or 0, last) >= 4294967295 then
        U.log("horde not planned, cannot verify horde id files")
        return nil, CODE.FILE_ERROR
    end
    local spot = cfg.spots[ZombRand(#cfg.spots) + 1]
    local id = math.max(h.seq or 0, last) + 1
    local f = MQ.Store.path(H.SEQ_FILES[id % 2 + 1])
    if not MQ.Store.rewrite(f, tostring(id)) then
        U.log("horde not planned, horde id file not written: " .. f)
        return nil, CODE.FILE_ERROR
    end
    h.seq = id
    h.cur = { id = id, auto = actor == nil, actor = actor or "auto", name = spot.name, x = spot.x, y = spot.y,
        z = spot.z, town = MQ.Towns.at(spot.x, spot.y), state = "planned", preset = p.name,
        announceAt = startMs - win.leadMin * MIN, startMs = startMs, expireAt = startMs + win.waitMin * MIN,
        waves = U.copy(p.waves), wave = 1, weights = U.copy(p.kinds), points = U.copy(p.points), hp = U.copy(p.hp or {}),
        cap = p.cap, limitMin = p.limitMin, waitMin = win.waitMin, restSec = p.restSec, maxAlive = p.maxAlive,
        size = 0, queued = 0, spawned = 0, left = 0, killed = 0, mix = {}, queue = {}, angle = 0, tries = 0,
        totalSpawned = 0, totalKilled = 0, cleared = 0, kills = {}, waveGot = {}, got = {}, waveKills = {}, gotKills = {}, held = {},
        deaths = {} }
    dirty()
    return h.cur
end

-- A planned horde made tougher by hp (a paid tier, the donation; plan points-play-1113): every kind's health x hp at
-- the spawn (cur.hpMult, still capped at HP_MAX), its points per kill x hp (rounded, at least 1 where it paid any) and
-- its cap x hp (rounded). hp 1 leaves it as planned.
function H.toughen(cur, hp)
    if hp == nil or hp == 1 then return end
    local scale = MQ.Catalog.hordeScale
    cur.hpMult = hp
    for k, v in pairs(cur.points) do
        if v > 0 then cur.points[k] = math.max(1, scale(v, hp)) end
    end
    cur.cap = scale(cur.cap, hp)
end

-- A horde planned before the waves update (0.2.0, no cur.waves; it has its limitMin and waitMin) carries on as one
-- wave of its count; one cut by a restart keeps what it spawned (all at once in 0.2.0) as its size, so the resumed
-- wave counts kills out of it. What it did not copy comes from today's default preset, at health x 1.
local function upgrade(cur)
    local p = H.presetOf(settings(), "default")
    local weights = {}
    for _, m in ipairs(cur.mix or {}) do weights[m.kind] = m.n end
    cur.waves = { { base = math.max(1, cur.count or 1), perPlayer = 0 } }
    cur.wave, cur.weights, cur.points, cur.cap, cur.hp, cur.preset = 1, weights, U.copy(p.points), p.cap, {}, p.name
    cur.restSec, cur.maxAlive, cur.size, cur.queued, cur.queue, cur.angle = p.restSec, p.maxAlive, cur.spawned or 0, 0, {}, 0
    cur.totalSpawned, cur.totalKilled, cur.cleared = cur.spawned or 0, cur.killed or 0, 0
    cur.firstSpawnAt, cur.kills, cur.waveGot, cur.got = cur.spawnAt, cur.kills or {}, {}, {}
    cur.waveKills, cur.gotKills = {}, {}
    cur.count, cur.perZombie, cur.split, cur.spawnAt = nil, nil, nil, nil
end

-- the kinds a horde can bring ({ id, nameKey }, weight > 0): announcements list them without counts
local function kindsOf(cur)
    local out = {}
    for _, m in ipairs(H.mix(cur.weights, 0)) do out[#out + 1] = { id = m.kind, nameKey = m.nameKey } end
    return out
end

local function toast(cur, ev, fields)
    local t = { kind = "horde", ev = ev, id = cur.id, name = cur.name, town = cur.town }
    for k, v in pairs(fields) do t[k] = v end
    MQ.Net.broadcast("toast", t)
end

-- the users who show their name, and how many are anonymous (acc.anon, as on the boards: Boards.page)
local function names(users)
    local out, anon = {}, 0
    for _, u in ipairs(users) do
        local acc = MQ.Store.account(u, false)
        if acc ~= nil and acc.anon then anon = anon + 1 else out[#out + 1] = u end
    end
    return out, anon
end

-- the deaths waiting in H.deathQ as one toast (H.step when due; H.finish before the result toast)
local function flushDeaths(cur)
    local q = H.deathQ
    H.deathQ = nil
    if q == nil or q.horde ~= cur.id then return end
    local list, anon = names(q.users)
    toast(cur, "death", { names = list, anon = anon, wave = cur.wave, waves = #cur.waves })
end

-- a sponsored horde's sponsors as its notices name them: { names, anon } (anonymous ones only counted, as death)
local function sponsorsOf(cur)
    local users = {}
    for u in pairs(cur.sponsors) do users[#users + 1] = u end
    U.sort(users, function(a, b) return a < b end)
    local list, anon = names(users)
    return { names = list, anon = anon }
end

-- verified, living online players within range (default RANGE) tiles (2D)
function H.nearCount(cur, range)
    local r = range or H.RANGE
    local n, r2 = 0, r * r
    MQ.Net.eachOnline(function(p)
        if not p:isDead() then
            local dx, dy = p:getX() - cur.x, p:getY() - cur.y
            if dx * dx + dy * dy <= r2 then n = n + 1 end
        end
    end)
    return n
end

-- one personal reminder REMIND_MS before the start to the living players within RANGE (design r12): the start
-- spawns the horde if anyone is near, so the ones who stay away can still leave
local function remind(cur)
    cur.reminded = true
    local r2 = H.RANGE * H.RANGE
    local t = { kind = "horde", ev = "remind", id = cur.id, name = cur.name, town = cur.town, startMs = cur.startMs }
    MQ.Net.eachOnline(function(p)
        if not p:isDead() then
            local dx, dy = p:getX() - cur.x, p:getY() - cur.y
            if dx * dx + dy * dy <= r2 then MQ.Net.send(p, "toast", t) end
        end
    end)
end

-- still the zombie that was spawned: removeFromWorld sets the online id to -1 (IsoZombie.java:4335-4370) and a reused
-- object gets a new one (VirtualZombieManager.createRealZombieAlways). Not isExistInTheWorld(): on the dedicated server
-- a fresh horde zombie's square does not list it (quest-hz-1026e: false 0-1.5 s after the spawn), so with that check
-- every horde "won" on the next tick with 0 kills (quest-hz-1026c/d). Nor the persistent outfit id: spawned without an
-- outfit name a zombie is flagged to dress at random later (LuaManager.java:10661-10665), which would give it a new one.
-- Single player has no online ids (only the dedicated server hands them out, VirtualZombieManager.java:207-221: all
-- -1, quest-hsp-pre-1027a cleared every wave on the next tick with 0 kills) and isExistInTheWorld() is false there
-- too in the spawn frame; the cell's zombie list holds a zombie from its spawn (same frame) until removeFromWorld
-- (IsoZombie.java:4366), and still in OnZombieDead (onKilled fires it before DoDeath, IsoZombie.java:5409).
-- A reused object (unloaded, then handed out again within the 1 s tick) loses its entry at OnZombieCreate first.
local function same(z, t)
    if not isServer() then return getCell():getZombieList():contains(z) end
    local id = z:getOnlineID()
    return id ~= -1 and id == t.onlineId
end

-- The one way a horde zombie leaves the world (time out, admin stop). Callers drop its H.live entry first, so a
-- clear never counts as a kill.
-- E2E quest-hz-1026a (42.21.0 dedicated): after removeFromWorld + removeFromSquare on the server the owner client
-- turns the zombies remote at once, but no client drops them until their stale timeout (lastRemoteUpdate > 5000 in
-- 1000 / LockFPS steps per update, IsoZombie.java:3294-3295): 6 zombies went by 8 s, 200 in a crowd stayed 15-91 s
-- (quest-hclear-pre-1027a). So H.finish sends their ids once (hordeClear) and the clients near them remove them.
-- z:Kill(nil) on the server is not a substitute: those zombies stayed isDead() false / isExistInTheWorld() false on
-- the server and alive and owned on the owner client 30 s later.
function H.clearZombie(z)
    z:removeFromWorld()
    z:removeFromSquare()
end


-- A square a zombie can stand on: loaded (on the server getGridSquare is ServerMap's, nil outside the loaded cells,
-- IsoCell.java:3190-3192), a floor without solid / tree (IsoGridSquare.isFree, :3394) and not water (spawns refuse
-- water, VirtualZombieManager.java:254-255).
local function standable(x, y, z)
    local cell = getCell()
    local sq = cell ~= nil and cell:getGridSquare(x, y, z) or nil
    return sq ~= nil and sq:isFree(false) and not sq:isWaterSquare()
end

-- The exits of the current wave: EXITS directions from cur.angle, each RING_MIN..H.exitMax() tiles from the spot,
-- kept when they are GAP or more (2D) from every living online player, within REACH (Chebyshev) of at least one, and
-- standable. { { x, y } }, maybe empty; empty too when the lure cannot carry RING_MIN (heavy rain and fog, poor
-- hearing): the wave then comes at the spot (spawnBatch), as before the exits.
function H.exits(cur)
    local hi = H.exitMax()
    if hi < H.RING_MIN then return {} end
    local px, py = {}, {}
    MQ.Net.eachOnline(function(p)
        if not p:isDead() then px[#px + 1], py[#py + 1] = p:getX(), p:getY() end
    end)
    local out, gap2 = {}, H.GAP * H.GAP
    for i = 0, H.EXITS - 1 do
        local a = math.rad(cur.angle + i * 360 / H.EXITS)
        local r = H.RING_MIN + ZombRand(hi - H.RING_MIN + 1)
        local ex, ey = math.floor(cur.x + r * math.cos(a) + 0.5), math.floor(cur.y + r * math.sin(a) + 0.5)
        local ok, reach = true, false
        for j = 1, #px do
            local dx, dy = math.abs(px[j] - ex), math.abs(py[j] - ey)
            if dx * dx + dy * dy < gap2 then
                ok = false
                break
            end
            if math.max(dx, dy) <= H.REACH then reach = true end
        end
        if ok and reach and standable(ex, ey, cur.z) then out[#out + 1] = { x = ex, y = ey } end
    end
    return out
end

-- up to n zombies of one kind at (x, y); returns how many were real, new IsoZombies
local function spawnAt(cur, kind, x, y, n)
    local got = 0
    local ok, err = pcall(function()
        each(kind.spawn(x, y, cur.z, n), function(z)
            if got < n and instanceof(z, "IsoZombie") and H.live[z] == nil then
                -- the engine reuses zombie objects without clearing the network owner of their last life, and
                -- that owner's list no longer holds them: no client is sent the zombie until ownership moves
                -- (quest-hz-1026h / 1026j; NetworkZombieManager.java:172, :208, VirtualZombieManager.java:271-329).
                -- With no owner the next auth pass picks one (NetworkZombieManager.updateAuth).
                z:setOwner(nil)
                z:setOwnerPlayer(nil)
                H.live[z] = { horde = cur.id, onlineId = z:getOnlineID(), kind = kind.id }
                got = got + 1
                -- the preset's toughness: x the health the kind spawned with, x the tier's or the donation's hp
                -- (cur.hpMult); set at the spawn it reaches the clients (quest-hz-1027k). The built-in kinds spawn
                -- at health 1.0 whatever the sandbox ZombieLore.Toughness: addZombiesInOutfit sets it (42.22.2
                -- LuaManager.java:10398, :10681, the short overload passes 1.0F; E2E horde-hp-mp: 54 of 54 at 1.000)
                local mult = (cur.hp and cur.hp[kind.id] or 1) * (cur.hpMult or 1)
                if mult ~= 1 then z:setHealth(math.min(z:getHealth() * mult, H.HP_MAX)) end
            end
        end)
    end)
    -- once per horde and kind: a broken spawn would otherwise log on every exit of every batch
    if not ok and H.spawnErr[kind.id] ~= cur.id then
        H.spawnErr[kind.id] = cur.id
        U.log("horde kind " .. U.logSafe(kind.id) .. " failed: " .. U.logSafe(err))
    end
    return got
end

-- n zombies from the queue (each kind's share of what is left, in mix order) over the exits in turn; no exit = at the
-- spot. Returns how many came.
local function spawnBatch(cur, n)
    local ok, exits = pcall(H.exits, cur)
    if not ok then
        U.log("horde exits failed: " .. U.logSafe(exits))
        exits = {}
    end
    if #exits == 0 then exits = { { x = cur.x, y = cur.y } } end
    local ids = {}
    for i, m in ipairs(cur.mix) do ids[i] = m.kind end
    local got, e = 0, 0
    for _, m in ipairs(MQ.Catalog.hordeMix(ids, cur.queue, n)) do
        local kind, per = H.kinds[m.kind], {}
        for _ = 1, m.n do
            e = e % #exits + 1
            per[e] = (per[e] or 0) + 1
        end
        for i = 1, #exits do
            if kind ~= nil and per[i] ~= nil then
                local g = spawnAt(cur, kind, exits[i].x, exits[i].y, per[i])
                cur.queue[m.kind] = cur.queue[m.kind] - g
                got = got + g
            end
        end
    end
    return got
end

-- the lure's hearing multiplier: sandbox lore hearing (WorldSoundManager.java:511-523: 1 = x3, 2 = x1, 3 = x0.45)
-- times the weather (IsoGameCharacter.java:15224-15227: 1 - rain x0.33 - fog x0.1). 4 and 5 roll each zombie's own
-- (IsoZombie.java:3904-3907: 4 = 1-3, 5 = 2-3), so some of them hear poorly: sized for poor like 3. Unknown = the
-- sandbox default, normal.
function H.lureMult()
    local lore = SandboxVars and SandboxVars.ZombieLore and SandboxVars.ZombieLore.Hearing
    local mult = lore == 1 and 3 or ((lore == 3 or lore == 4 or lore == 5) and 0.45 or 1)
    local ok, cm = pcall(getClimateManager)
    if ok and cm ~= nil then
        local okR, rain = pcall(cm.getRainIntensity, cm)
        local okF, fog = pcall(cm.getFogIntensity, cm)
        mult = mult * (1 - (okR and tonumber(rain) or 0) * 0.33 - (okF and tonumber(fog) or 0) * 0.1)
    end
    return math.max(mult, 0)
end

-- the radius that carries LURE_REACH after the hearing cuts, within LURE_REACH..LURE_MAX. Lure E2E quest-lure-1027b/c
-- (42.21.0, speed 2): 45/45 every 5 s brought 32/32 from 30-40 tiles within 60 s; 30/30 (heavy rain) only 7/32
function H.lureRadius()
    local mult = H.lureMult()
    if mult <= 0 then return H.LURE_MAX end
    return math.max(H.LURE_REACH, math.min(H.LURE_MAX, math.ceil(H.LURE_REACH / mult)))
end

-- the farthest exit (tiles from the spot) whose zombies, scattered SPREAD around it, still hear the lure
function H.exitMax()
    return math.min(H.RING_MAX, math.floor(H.lureRadius() * H.lureMult()) - H.SPREAD)
end

-- the lure: a sound at the spot the owner clients' zombies walk to (the server runs no zombie AI)
local function lure(cur, now)
    H.lureAt = now + H.LURE_MS
    local r = H.lureRadius()
    local ok, err = pcall(addSound, nil, cur.x, cur.y, cur.z, r, r)
    if not ok and H.lureErr ~= cur.id then
        H.lureErr = cur.id
        U.log("horde lure failed: " .. U.logSafe(err))
    end
end

-- n zombies over the kinds of mix, by their counts there: a resumed wave's queue (what was left at the restart)
local function queueOf(mix, n)
    local ids, weights, q = {}, {}, {}
    for i, m in ipairs(mix) do ids[i], weights[m.kind] = m.kind, m.n end
    for _, m in ipairs(MQ.Catalog.hordeMix(ids, weights, n)) do q[m.kind] = (q[m.kind] or 0) + m.n end
    return q
end

-- waiting -> active: the wave's size by the players near now, its kind mix and a fresh exit angle. A wave resumed
-- after a boot (cur.resume, H.boot) keeps its size, kills and waveGot; what was left comes again.
local function startWave(cur, now, players)
    if cur.resume then
        cur.resume = nil
        cur.queue = queueOf(cur.mix, cur.left)
        cur.queued, cur.spawned, cur.tries = cur.left, cur.size - cur.left, 0
        cur.angle = ZombRand(360)
        cur.state, cur.endsAt = "active", now + cur.limitMin * MIN
        H.lureAt = 0
        -- none left (all killed before the save, nobody near to clear it then): active clears it this tick
        if cur.left > 0 then
            toast(cur, "resume", { wave = cur.wave, waves = #cur.waves, left = cur.left, endsAt = cur.endsAt,
                limitMin = cur.limitMin })
        end
        dirty()
        return
    end
    local w = cur.waves[cur.wave]
    cur.size = MQ.Catalog.hordeWaveSize(w.base, w.perPlayer, players)
    cur.mix = H.mix(cur.weights, cur.size)
    cur.queue = {}
    for _, m in ipairs(cur.mix) do cur.queue[m.kind] = m.n end
    cur.queued, cur.spawned, cur.killed, cur.left, cur.tries = cur.size, 0, 0, cur.size, 0
    cur.angle = ZombRand(360)
    cur.state, cur.endsAt, cur.waveGot = "active", now + cur.limitMin * MIN, {}
    H.lureAt = 0
    toast(cur, "spawn", { wave = cur.wave, waves = #cur.waves, size = cur.size, endsAt = cur.endsAt,
        limitMin = cur.limitMin })
    dirty()
end

-- a wave all gone with a player near: its kill value (and kills, for the paid toast) become payable; rest before the
-- next, or success
local function cleared(cur, now)
    for user, pts in pairs(cur.waveGot) do cur.got[user] = (cur.got[user] or 0) + pts end
    for user, n in pairs(cur.waveKills) do
        cur.gotKills[user] = (cur.gotKills[user] or 0) + n
        -- Hordes planned before this field existed lack the per-wave history.
        if cur.held then cur.held[user] = (cur.held[user] or 0) + 1 end
    end
    cur.waveGot, cur.waveKills, cur.cleared = {}, {}, cur.cleared + 1
    if cur.wave >= #cur.waves then return H.finish("success", nil, now) end
    cur.state, cur.nextAt = "rest", now + cur.restSec * 1000
    toast(cur, "rest", { wave = cur.wave, waves = #cur.waves, nextAt = cur.nextAt })
    dirty()
end

local function active(cur, now)
    local alive, gone = 0, {}
    for z, t in pairs(H.live) do
        if t.horde == cur.id then
            if same(z, t) and not z:isDead() then alive = alive + 1 else gone[#gone + 1] = z end
        end
    end
    for _, z in ipairs(gone) do H.live[z] = nil end
    local room = math.min(cur.maxAlive - alive, cur.queued, H.BATCH)
    if room > 0 then
        local got = spawnBatch(cur, room)
        if got > 0 then
            cur.firstSpawnAt = cur.firstSpawnAt or now
            cur.tries, cur.queued, alive = 0, cur.queued - got, alive + got
            cur.spawned, cur.totalSpawned = cur.spawned + got, cur.totalSpawned + got
            dirty()
        else
            cur.tries = cur.tries + 1
            if cur.tries >= H.MAX_TRIES then
                if cur.spawned == 0 then return H.finish("failed", "spawn", now) end
                cur.queued, cur.queue = 0, {}   -- the squares will not take more: the wave is the ones that came
            end
        end
    end
    if alive + cur.queued ~= cur.left then
        cur.left = alive + cur.queued
        dirty()
    end
    if alive > 0 and now >= H.lureAt then lure(cur, now) end
    if cur.queued == 0 and alive == 0 and H.nearCount(cur, H.CLEAR_RANGE) > 0 then return cleared(cur, now) end
    if now >= cur.endsAt then return H.finish("failed", "time", now) end
end

-- participants: >= 1 kill, by name
local function participants(cur)
    local users = {}
    for user, k in pairs(cur.kills) do
        if k >= 1 then users[#users + 1] = user end
    end
    U.sort(users, function(a, b) return a < b end)
    return users
end

-- Pays the kill value of the cleared waves (cur.got): pool = min(value, cap), split by it. Floors first, then the
-- remainder one point each to the largest fractions (ties by name), so the total is exactly pool. Points kind
-- "horde" and a personal toast for each payee. Returns paid, pool, capped.
local function pay(cur)
    local users, value, paid, frac = {}, 0, {}, {}
    for user, g in pairs(cur.got) do
        if g > 0 then
            users[#users + 1] = user
            value = value + g
        end
    end
    if value == 0 then return paid, 0, false end
    local pool, capped = math.min(value, cur.cap), value > cur.cap
    local left = pool
    for _, user in ipairs(users) do
        local num = pool * cur.got[user]
        paid[user] = math.floor(num / value)
        frac[user] = num - paid[user] * value
        left = left - paid[user]
    end
    U.sort(users, function(a, b)
        if frac[a] ~= frac[b] then return frac[a] > frac[b] end
        return a < b
    end)
    for i = 1, left do paid[users[i]] = paid[users[i]] + 1 end
    for _, user in ipairs(users) do
        local pts = paid[user]
        if pts > 0 then
            MQ.Points.award(MQ.Store.account(user, true), user, pts, "horde", "horde:" .. cur.id)
            -- kills of the cleared waves only: the ones these points are for (cur.kills also has the failed wave's)
            MQ.Sync.toast(user, { kind = "hordePaid", id = cur.id, name = cur.name, town = cur.town, pts = pts,
                kills = cur.gotKills[user] or 0, capped = capped })
        end
    end
    return paid, pool, capped
end

-- the top killers of a cleared horde with 2+ participants (all of them on a tie): horde.mvp + 1. Returns them (by
-- name, {} when none) and their kills.
local function mvp(cur, users)
    local tops = {}
    if #users < 2 then return tops, 0 end
    local top = 0
    for _, u in ipairs(users) do top = math.max(top, cur.kills[u]) end
    for _, u in ipairs(users) do
        if cur.kills[u] == top then
            MQ.Stats.add(u, "horde.mvp", 1)
            tops[#tops + 1] = u
        end
    end
    return tops, top
end

local function grantHordeTitle(user, kind, id)
    local acc = MQ.Store.account(user, false, nil)
    local title = MQ.Catalog.HORDE_TITLES[kind]
    if acc and MQ.Store.grantTitle(acc, title, "horde:" .. kind .. ":" .. id) then
        acc.unseen = (acc.unseen or 0) + 1
        MQ.Sync.dirty(user, "all")
        MQ.Sync.toast(user, { kind = "hordeTitle", id = id, title = title })
    end
end

-- The cap can break a tie by account name. Rank the original values, not paid points or the MVP kill count.
local function awardHordeTitles(cur, users)
    local count, best = 0, 0
    for _, user in ipairs(users) do
        local value = cur.got[user] or 0
        if value > 0 then count, best = count + 1, math.max(best, value) end
    end
    for _, user in ipairs(users) do
        if count >= 2 and cur.got[user] == best then grantHordeTitle(user, "top", cur.id) end
        if cur.held and cur.held[user] == #cur.waves and (cur.gotKills[user] or 0) >= MQ.Catalog.HORDE_HOLD_KILLS then
            grantHordeTitle(user, "hold", cur.id)
        end
    end
end

-- result "success" | "failed" | "cancelled"; why for failed: time | nobody | admin | spawn (restart: older log
-- entries, when a restart still failed the horde). Any result pays the cleared waves (a failed wave's kills count for
-- stats, not points).
function H.finish(result, why, now)
    local h = hordes()
    local cur = h.cur
    if cur == nil then return end
    h.cur = nil   -- first: an error further down must not finish (and pay) it again on the next tick
    -- A sponsored horde that ended before its first zombie came (cancelled, stopped, nobody came, nothing could
    -- spawn) gave its sponsors nothing: they get their points back, before anything below can fail. The day's count
    -- stays, so it cannot be done over and over for the notices. One that did play counts for them; cleared, each
    -- gets backPct of their share back (plan points-play-1113 claim 3; cur is nil already, so never twice). The
    -- donation's horde that never played goes back on the calendar (Donate.unplayed): its round was paid for.
    if cur.sponsors ~= nil then
        if cur.firstSpawnAt == nil then
            H.refund(cur.sponsors, "ended")
        else
            for user in pairs(cur.sponsors) do MQ.Stats.add(user, "horde.sponsored", 1) end
            if result == "success" then H.payBack(cur) end
        end
    elseif cur.actor == "donate" and cur.firstSpawnAt == nil and MQ.Donate ~= nil then
        MQ.Donate.unplayed(cur, now)
    end
    local users = participants(cur)
    local paid, pool, capped = pay(cur)
    local tops, top = {}, 0
    if result == "success" then
        for _, user in ipairs(users) do
            MQ.Stats.add(user, "horde.wins", 1)
            if cur.elite then MQ.Stats.add(user, "horde.eliteWins", 1) end
        end
        tops, top = mvp(cur, users)
    end
    -- every participant counts, whatever the result (a cancel comes before the spawn, so it has none)
    for _, user in ipairs(users) do MQ.Stats.add(user, "horde.joined", 1) end
    local mine = {}
    for z, t in pairs(H.live) do
        if t.horde == cur.id then mine[#mine + 1] = { z = z, t = t } end
    end
    local clear = result == "failed" and cur.state == "active"
    local ids, x1, y1, x2, y2 = {}, nil, nil, nil, nil
    for _, e in ipairs(mine) do
        H.live[e.z] = nil
        if clear and same(e.z, e.t) and not e.z:isDead() then
            local x, y = e.z:getX(), e.z:getY()
            local ok, err = pcall(H.clearZombie, e.z)
            if ok then
                ids[#ids + 1] = e.t.onlineId
                x1, y1 = math.min(x1 or x, x), math.min(y1 or y, y)
                x2, y2 = math.max(x2 or x, x), math.max(y2 or y, y)
            else
                U.log("horde clear failed: " .. U.logSafe(err))
            end
        end
    end
    -- once, after the clear: the clients that can hold them remove their copies (Client.lua handler hordeClear).
    -- Like ZombieDeleteOnClient (ZombieDeleteOnClientPacket.java:32-35) only to players they are relevant to: a
    -- client gets zombies within relevantRange * 8 <= 96 tiles (GameServer.java:2808-2809, UdpConnection.java:224-226),
    -- and online ids are a wrapping short counter (IsoObjectID.java:48-54), so a far client may hold another zombie
    -- with one of these ids. Dedicated server only: single player has one world (cleared above) and every id is -1,
    -- which the handler would match on every zombie of the cell.
    if isServer() and #ids > 0 then
        local msg, pad = { ids = ids }, 120
        MQ.Net.eachOnline(function(p)
            local px, py = p:getX(), p:getY()
            if px >= x1 - pad and px <= x2 + pad and py >= y1 - pad and py <= y2 + pad then
                MQ.Net.send(p, "hordeClear", msg)
            end
        end)
    end
    local waves = #cur.waves
    flushDeaths(cur)   -- the deaths come before the result
    if result == "success" then
        toast(cur, "win", { waves = waves, spawned = cur.totalSpawned, killed = cur.totalKilled, pool = pool,
            capped = capped, n = #users })
        if #tops > 0 then
            local list, anon = names(tops)
            toast(cur, "mvp", { names = list, anon = anon, kills = top })
        end
    elseif result == "failed" then
        -- the wave it failed in is the one after the cleared ones (in the rest: the next wave), as the records show
        toast(cur, "fail", { why = why, wave = cur.cleared + 1, waves = waves, cleared = cur.cleared, pool = pool,
            capped = capped })
    elseif cur.state ~= "planned" then
        toast(cur, "cancel", {})
    end
    MQ.EventLog.write("horde", nil, { id = cur.id, state = result, why = why, spawned = cur.totalSpawned,
        killed = cur.totalKilled })
    local log = h.log
    local e = { id = cur.id, auto = cur.auto, name = cur.name, town = cur.town, state = result, why = why,
        startMs = cur.startMs, spawnAt = cur.firstSpawnAt, endedAt = now, waves = waves, cleared = cur.cleared,
        spawned = cur.totalSpawned, killed = cur.totalKilled, pool = pool, capped = capped, paid = paid,
        kills = cur.kills, announced = cur.state ~= "planned", joined = #users, mvp = tops, deaths = cur.deaths or {} }
    log[#log + 1] = e
    while #log > H.LOG do table.remove(log, 1) end
    dirty()
    -- the corpses left at the spot go afterMin later (H.corpseTick)
    if cur.firstSpawnAt ~= nil then H.sweepAdd(cur, now) end
    -- the result pops up only for the ones there at the end (2026-10-29): online, alive, within CLEAR_RANGE; the
    -- others open it from the Hordes page (hordeResult)
    if result ~= "cancelled" and cur.firstSpawnAt ~= nil then
        local r2 = H.CLEAR_RANGE * H.CLEAR_RANGE
        MQ.Net.eachOnline(function(p, user)
            local dx, dy = p:getX() - cur.x, p:getY() - cur.y
            if not p:isDead() and dx * dx + dy * dy <= r2 then
                local s = H.result(e, user, MQ.Server.isAdmin(p))
                s.push = true
                MQ.Net.send(p, "hordeResult", s)
            end
        end)
    end
    if result == "success" then awardHordeTitles(cur, users) end
end

-- planned -> announced (or waiting) -> waiting -> active -> rest -> waiting ... -> finish
function H.step(now)
    local cur = hordes().cur
    if cur == nil then return end
    if H.deathQ ~= nil and now >= H.deathQ.due then flushDeaths(cur) end
    if cur.state == "planned" and now >= cur.announceAt then
        local open = now >= cur.startMs
        cur.state = open and "waiting" or "announced"
        -- a warning this short is its own reminder
        cur.reminded = cur.startMs - now <= H.REMIND_MS
        local t = { startMs = cur.startMs, kinds = kindsOf(cur), waves = #cur.waves }
        if cur.sponsors ~= nil then t.sponsors, t.capPts = sponsorsOf(cur), cur.cap end
        toast(cur, open and "open" or "soon", t)
        dirty()
    end
    if cur.state == "announced" then
        if now >= cur.startMs then
            cur.state = "waiting"
            dirty()
        elseif not cur.reminded and now >= cur.startMs - H.REMIND_MS then
            remind(cur)
        end
    end
    if cur.state == "rest" and now >= cur.nextAt then
        cur.wave, cur.state, cur.expireAt = cur.wave + 1, "waiting", now + cur.waitMin * MIN
        dirty()
    end
    if cur.state == "waiting" then
        if now >= cur.expireAt then return H.finish("failed", "nobody", now) end
        -- after a boot the horde carried over starts no wave before holdUntil (H.hold)
        if now >= (cur.holdUntil or 0) then
            local n = H.nearCount(cur)
            if n > 0 then startWave(cur, now, n) end
        end
    end
    if cur.state == "active" then active(cur, now) end
end

-- After a boot the players reconnect and come back first (owner 2026-11-01: 10 minutes by default): the horde carried
-- over starts no wave before holdUntil = now + hordes.resumeMin, and its deadlines that passed while the server was
-- down start again from there. A horde planned after the boot keeps its own lead. Single player has nobody to wait for.
function H.hold(cur, now)
    local mins = isServer() and (tonumber(settings().resumeMin) or 0) or 0
    local hold = now + mins * MIN
    cur.holdUntil = hold
    if cur.state == "planned" or cur.state == "announced" then
        local late = math.max(0, hold - cur.startMs)
        cur.startMs, cur.announceAt = cur.startMs + late, cur.announceAt + late
        cur.expireAt = cur.startMs + cur.waitMin * MIN
    elseif cur.state == "waiting" then
        cur.expireAt = hold + cur.waitMin * MIN
    elseif cur.state == "rest" then
        cur.nextAt = math.max(cur.nextAt, hold)
    end
    dirty()
end

-- First tick after the store is ready: a restart, or a crash back to the last save (Global ModData is written only
-- by a world save, quit included: ServerMap.java:409, quest-rs-1101a). The zombies of an active wave were not kept
-- (H.live is memory; the engine brings them back as normal ones, ZombiePopulationManager.java:638-696), so that
-- wave waits again with what was left (alive at the save + not spawned); its kills stay in waveGot until it clears.
function H.boot(now)
    H.booted = true
    H.live, H.dying, H.passSeen = {}, {}, {}
    local cur = hordes().cur
    if cur == nil then return end
    if cur.waves == nil then upgrade(cur) end
    if cur.state == "active" then
        -- the ones alive at the save come again: out of the spawned total until they do
        local alive = math.max(0, (cur.left or 0) - (cur.queued or 0))
        cur.totalSpawned = math.max(0, (cur.totalSpawned or 0) - alive)
        cur.state, cur.resume = "waiting", true
    end
    H.hold(cur, now)
end

-- ---------- sponsored hordes (hordes.paid; root.hordes.fund / paidDay) ----------
-- The fund lives in Global ModData with the accounts, so a crash takes both back together; its expiry is wall clock,
-- so one that expired while the server was down is paid back on the first tick after the boot.

local function paidToday(h, now, tz)
    return (h.paidDay or {})[dayKey(localDay(now, tz))] or 0
end

-- every sponsor in by gets their points back (online or not; an account that is not there is made, as Points.award's
-- callers do: the points must not vanish); why: expired | spots | file | ended (H.finish)
function H.refund(by, why)
    for user, pts in pairs(by) do
        local acc = MQ.Store.account(user, true, true)   -- bare: made only to pay back, not a new player
        if acc == nil or not MQ.Points.unpay(acc, user, pts, "hordeRefund", nil) then
            U.log("horde fund: " .. pts .. " points not paid back to " .. U.logSafe(user))
        else
            MQ.Sync.toast(user, { kind = "fundRefund", pts = pts, why = why })
        end
    end
end

local function refundAll(h, why)
    local f = h.fund
    h.fund = nil   -- first: an error further down must not pay it back twice
    H.refund(f.by, why)
    dirty()
end

-- A cleared sponsored horde (H.finish, result success): every sponsor gets floor(share x backPct / 100) back, online or
-- not (Points.unpay "hordeBack", ref horde:<id>), and a personal toast fundBack { pts, mine }. backPct is the one
-- copied when it was planned (a horde planned before 0.8.0 has none: today's).
function H.payBack(cur)
    local pct = cur.backPct or settings().paid.backPct
    for user, mine in pairs(cur.sponsors) do
        local back = math.floor(mine * pct / 100)
        if back > 0 then
            local acc = MQ.Store.account(user, true, true)   -- made when missing, bare (H.refund)
            if acc == nil or not MQ.Points.unpay(acc, user, back, "hordeBack", "horde:" .. cur.id) then
                U.log("horde fund: " .. back .. " points not given back to " .. U.logSafe(user))
            else
                MQ.Sync.toast(user, { kind = "fundBack", pts = back, mine = mine })
            end
        end
    end
end

-- What tier i plays at these settings, as the players see it (state.hordes.paid.tiers[i]): name, pts, hp, waves,
-- kinds { id, nameKey }, limitMin per wave, cap (the preset's x hp, at most rewardPct of its price), elite (the last of
-- 2+ tiers: its own achievement, review r2 A2-2) and sig, a hash of all of them. A pledge that opens a fund sends the
-- sig its dialog showed: the tier must still play what it showed.
function H.tierView(cfg, p, t, i)
    local pre = H.presetOf(cfg, t.preset)
    local kinds, ids = {}, {}
    for _, m in ipairs(H.mix(pre.kinds, 0)) do
        kinds[#kinds + 1] = { id = m.kind, nameKey = m.nameKey }
        ids[#ids + 1] = m.kind
    end
    local v = { name = t.name, pts = t.pts, hp = t.hp, waves = #pre.waves, kinds = kinds,
        limitMin = t.limitMin or pre.limitMin,
        cap = math.min(MQ.Catalog.hordeScale(pre.cap, t.hp), math.floor(t.pts * p.rewardPct / 100)),
        elite = i == #p.tiers and i >= 2 }
    v.sig = tostring(U.hash(table.concat({ tostring(v.name), tostring(v.pts), tostring(v.hp), tostring(v.waves),
        table.concat(ids, ","), tostring(v.limitMin), tostring(v.cap), tostring(v.elite) }, "|")))
    return v
end

-- Command pledge: n points into the fund whose goal the client saw (total). With no fund the pledge opens one for tier
-- (nil = 1) of hordes.paid.tiers at that tier's pts and sig (H.tierView), and the fund keeps a copy of what the
-- players confirmed (review r2 A2-1): the tier (tier, name, preset, pts, hp, limitMin, elite as in its view), the whole
-- preset it plays (terms) and rewardPct / backPct. An open fund takes total = its pts and, when given, tier = its tier
-- (its sig is not compared: the fund plays its copy). A tier out of range, another price or another sig:
-- PRICE_CHANGED. The last pledge takes only what is missing. Returns true, { n = taken } | false, code.
function H.pledge(acc, user, n, total, now, tier, sig)
    local h, cfg = hordes(), settings()
    -- past its expiry but before this second's tick: paid back first, so a late pledge cannot fill it; the pledge
    -- then opens a new fund like any first one
    if h.fund ~= nil and h.fund.state == "open" and now >= h.fund.expireAt then refundAll(h, "expired") end
    local p, f = cfg.paid, h.fund
    if not p.enabled or #cfg.spots == 0 then return false, CODE.FUND_OFF end
    if f == nil and paidToday(h, now, MQ.Sandbox.get("TimezoneOffset")) >= p.maxPerDay then
        return false, CODE.FUND_DAY
    end
    if f ~= nil and f.state ~= "open" then return false, CODE.FUND_FULL end
    local t, view
    if f == nil then
        t = p.tiers[tier or 1]
        view = t and H.tierView(cfg, p, t, tier or 1)
        if t == nil or total ~= t.pts or sig ~= view.sig then return false, CODE.PRICE_CHANGED end
    elseif total ~= f.pts or (tier ~= nil and tier ~= (f.tier or 1)) then
        return false, CODE.PRICE_CHANGED
    end
    local goal = f and f.pts or t.pts
    local rest = goal - (f and f.total or 0)
    local take = math.min(n, rest)
    if take < math.min(p.minPledge, rest) then return false, CODE.BAD_ARGS end
    if not MQ.Points.pay(acc, user, take, "horde", nil) then return false, CODE.NOT_ENOUGH_POINTS end
    local new = f == nil
    if new then
        local i = tier or 1
        f = { by = {}, total = 0, pts = goal, startMs = now, expireAt = now + p.fundMin * MIN, state = "open", tier = i,
            name = t.name, preset = t.preset, hp = t.hp, limitMin = t.limitMin, elite = view.elite,
            terms = U.copy(H.presetOf(cfg, t.preset)), rewardPct = p.rewardPct, backPct = p.backPct }
        h.fund = f
    end
    f.by[user] = (f.by[user] or 0) + take
    f.total = f.total + take
    if f.total >= f.pts then f.state = "ready" end
    if new then
        -- tier and tiers: the clients name the tier when there are 2 or more (Entry.hordeToast)
        MQ.Net.broadcast("toast", { kind = "horde", ev = "fund", total = f.total, pts = f.pts, expireAt = f.expireAt,
            name = f.name, tier = f.tier, tiers = #p.tiers })
    end
    dirty()
    return true, { n = take }
end

-- Each tick after the rolls: an open fund past its expiry is paid back; a full one waits for no horde on, then is
-- planned like horde.now on the preset copied when it opened (f.terms; a fund from before the copies: its tier's
-- preset today, before the tiers the first tier's) and hordes.paid's lead and wait (even if paid was switched off
-- since: its points are in), made tougher by the tier's hp (H.toughen), the tier's limitMin per wave when it has one,
-- its cap cut to the copied rewardPct of the fund, the copied backPct for the share back. No spot or no id file: paid
-- back.
function H.fundTick(now, cfg, tz)
    local h = hordes()
    local f = h.fund
    if f == nil then return end
    if f.state == "open" then
        if now >= f.expireAt then refundAll(h, "expired") end
        return
    end
    if h.cur ~= nil then return end
    if #cfg.spots == 0 then return refundAll(h, "spots") end
    local p = cfg.paid
    local cur = H.plan(cfg, now + p.leadMin * MIN, "fund", { preset = f.preset or p.tiers[1].preset, terms = f.terms,
        leadMin = p.leadMin, waitMin = p.waitMin })
    if cur == nil then return refundAll(h, "file") end
    H.toughen(cur, f.hp)
    if f.limitMin ~= nil then cur.limitMin = f.limitMin end
    cur.cap = math.min(cur.cap, math.floor(f.total * (f.rewardPct or p.rewardPct) / 100))
    cur.sponsors, cur.backPct, cur.elite = f.by, f.backPct or p.backPct, f.elite
    cur.tier, cur.tierName = f.tier or 1, f.name
    h.fund = nil
    h.paidDay = h.paidDay or {}
    countDay(h.paidDay, dayKey(localDay(now, tz)))
    dirty()
end

function H.tick(now)
    if now - H.lastTick < 1000 or not MQ.Store.ready() or MQ.Store.readOnly then return end
    H.lastTick = now
    if not H.booted then H.boot(now) end
    local cfg, tz = settings(), MQ.Sandbox.get("TimezoneOffset")
    H.roll(now, cfg, tz)
    H.fundTick(now, cfg, tz)
    -- the donation's horde waits for a full fund (Donate.lua)
    if MQ.Donate ~= nil then MQ.Donate.tick(now, MQ.Config.get(), tz) end
    H.step(now)
    H.corpseTick(now)
    H.markTick(now)
end

-- OnZombieCreate (VirtualZombieManager.java:202, its only trigger): the engine hands out a zombie, maybe an object that
-- left the world and is reused (:78-99, :272). It is no longer ours; spawnAt lists a new horde zombie after this event
-- (single player has no online id to tell the two apart, see same).
function H.onZombieCreate(z)
    if z == nil then return end
    H.live[z] = nil
    -- out of the world with no corpse and handed out again: the object keeps its inventory (resetForReuse,
    -- IsoZombie.java:4357-4476), so a corpse it makes later is not a horde zombie's
    H.dying[z:getInventory()] = nil
end

function H.onZombieDead(z)
    if z ~= nil then H.markZombieDead(z) end
    local t = z ~= nil and H.live[z] or nil
    if t == nil then
        -- dropping a dragged corpse kills the zombie dragging it, which holds the corpse's inventory (IsoDeadBody.java:1979,
        -- ZombieOnGroundState.java:85): a dead horde zombie's corpse dragged before H.corpseTick listed it is not listed
        local inv = z ~= nil and z:getInventory() or nil
        local d = inv ~= nil and H.dying[inv] or nil
        if d ~= nil and d.z ~= z then H.dying[inv] = nil end
        return   -- not ours, or the second event of a burning death
    end
    H.live[z] = nil
    if not same(z, t) then return end   -- a reused object: no longer the one Quest spawned
    H.corpseDied(z, t)   -- its corpse is listed once made (H.corpseTick)
    local cur = hordes().cur
    if cur == nil or cur.id ~= t.horde or cur.state ~= "active" then return end
    cur.killed, cur.totalKilled = cur.killed + 1, cur.totalKilled + 1
    if cur.left > 0 then cur.left = cur.left - 1 end
    -- the last hit of this life: Kill() sets it before the event; a death the owner client reports runs die() ->
    -- Kill(getAttackedBy()), and Trackers.onZombieCreate clears the one a reused object brings along; fire deaths
    -- have none: cleared, no kill
    local killer = z:getAttackedBy()
    local user = killer ~= nil and instanceof(killer, "IsoPlayer") and MQ.Identity.principal(killer) or nil
    if user ~= nil then
        cur.kills[user] = (cur.kills[user] or 0) + 1
        cur.waveKills[user] = (cur.waveKills[user] or 0) + 1
        cur.waveGot[user] = (cur.waveGot[user] or 0) + (cur.points[t.kind] or cur.points.vanilla or 0)
        MQ.Stats.add(user, "horde.kills", 1)
    end
    dirty()
end

-- OnCharacterDeath (the server gets it; OnPlayerDeath does not fire on a dedicated server): a player dying within
-- CLEAR_RANGE of a horde that has spawned (waiting / active / rest) is listed in cur.deaths once per account, at most
-- DEATHS_MAX, and announced: deaths within DEATH_MS of the first go out as one toast (H.step). Animals are IsoPlayers
-- too (Trackers.onCharacterDeath).
function H.onDeath(c)
    if c == nil or not instanceof(c, "IsoPlayer") or c:isAnimal() or not MQ.Store.ready() or MQ.Store.readOnly then
        return   -- read only: H.tick does not run, so a queued toast would never go out
    end
    local cur = hordes().cur
    if cur == nil or cur.firstSpawnAt == nil
        or not (cur.state == "active" or cur.state == "rest" or cur.state == "waiting") then return end
    local dx, dy = c:getX() - cur.x, c:getY() - cur.y
    if dx * dx + dy * dy > H.CLEAR_RANGE * H.CLEAR_RANGE then return end
    local user = MQ.Identity.principal(c)
    if user == nil then return end
    H.markDeath(user, c)   -- before the once-per-account return: a second death there moves the mark to the new corpse
    cur.deaths = cur.deaths or {}   -- a horde planned before the death list
    if #cur.deaths >= H.DEATHS_MAX then return end
    for _, d in ipairs(cur.deaths) do
        if d.u == user then return end
    end
    local now = getTimestampMs()
    cur.deaths[#cur.deaths + 1] = { u = user, wave = cur.wave, at = now }
    local q = H.deathQ
    if q == nil or q.horde ~= cur.id then
        q = { horde = cur.id, due = now + H.DEATH_MS, users = {} }
        H.deathQ = q
    end
    q.users[#q.users + 1] = user
end

-- ---------- player corpse marks (marks.json; plan quest-corpse-highlight-1102) ----------
-- marks()[user] = { key, at, t, state, x, y, z, oid, dt }: the player's own corpse after a death at a spawned horde,
-- seen by that player only (sent with Net.toUser at each change and at hello). The key goes into the dying player's
-- modData before die() builds the corpse, which copies it (IsoDeadBody.java:386); a reanimated corpse hands it to its
-- zombie (:1989), whose corpse copies it again. state: "body" / "zbody" (a corpse; oid its ObjectID and dt its death
-- time once read, and from then on the server finds it by those and the client by the ObjectID alone: the client has no
-- modData of a corpse made where its area was loaded, quest-hrs-1102i) or "walker" (the reanimated zombie, last known
-- square); t = when the state began. A mark goes after MARK_MS or once its corpse is gone.
-- The marks live in a private file, not in Global ModData: any logged-in client may ask the server for a whole Global
-- ModData table (GlobalModDataRequestPacket.java:15, GlobalModData.java:171-191) and a mark is the owner's alone.
H.MARK_MS = DAY
H.MARK_WAIT_MS = 30000    -- the corpse may come this long after the death event: Kill fires it, die() makes the corpse
                          -- later, a player's once the fall ends (PlayerOnGroundState.java:28-33), a zombie's likewise
H.MARKS_FILE = "marks.json"

local function saveMarks()
    if H.marksUnreadable then return end   -- marks() reads again in a minute and saves what came in between
    local list = {}   -- an array: JSON gives an all-digit user name back as a number key (Config.lua:184)
    for u, m in pairs(H.marksT) do
        m.u = u
        list[#list + 1] = m
    end
    -- encode gives {} for an empty table
    local ok = MQ.Store.rewrite(MQ.Store.path(H.MARKS_FILE), #list > 0 and U.encode(list) or "[]")
    H.marksSaveAt = not ok and getTimestampMs() + 60000 or nil
    if not ok then U.log("corpse marks: " .. H.MARKS_FILE .. " not written, trying again in a minute") end
end

local function marks()
    if H.marksT == nil or (H.marksUnreadable and getTimestampMs() >= H.marksRetry) then
        local live, since = H.marksT, H.marksSince   -- since: whose mark changed or went while the file could not be read
        H.marksT = {}
        local list, readable = MQ.Store.readParsed(MQ.Store.path(H.MARKS_FILE), function(lines)
            local t = lines[1] and string.find(lines[1], "^%s*%[") and U.decode(lines[1], 1000000)
            return type(t) == "table" and t
        end)
        H.marksUnreadable, H.marksRetry = not readable, getTimestampMs() + 60000
        if not readable then U.log("corpse marks: " .. H.MARKS_FILE .. " cannot be read, trying again in a minute") end
        for _, m in ipairs(list or {}) do
            if type(m) == "table" and type(m.u) == "string" and type(m.key) == "string" and C.isFinite(m.at)
                and C.isFinite(m.x) and C.isFinite(m.y) and C.isFinite(m.z) then
                m.t = C.isFinite(m.t) and m.t or m.at
                H.marksT[m.u] = m
            end
        end
        H.marksSince = not readable and (since or {}) or nil
        if since then
            for u in pairs(since) do H.marksT[u] = live[u] end
            if readable then
                if not MQ.Store.isEmpty(since) then saveMarks() end
                -- who logged in meanwhile was told that there is none
                for u, m in pairs(H.marksT) do
                    if not since[u] then MQ.Net.toUser(u, "corpseMark", { mark = m }) end
                end
            end
        end
    end
    return H.marksT
end

function H.markOf(user) return marks()[user] end

-- a mark of user changed or went: the file written again, the owner told
local function changed(user)
    if H.marksSince then H.marksSince[user] = true end
    marks()
    saveMarks()
    -- false, never an empty table: that goes as "no args" and the client gets nil (GameServer.java:3501)
    MQ.Net.toUser(user, "corpseMark", { mark = marks()[user] or false })
end

-- OnCharacterDeath, before die() makes the corpse: a new mark replaces the user's last one
function H.markDeath(user, c)
    local now = getTimestampMs()
    -- no user name in it: other clients get the corpse's modData once they load its area (anonymous players too);
    -- %.0f keeps every digit of the ms, the count tells two deaths of one ms apart
    H.markSeq = (H.markSeq or 0) + 1
    local key = string.format("%.0f-%d", now, H.markSeq)
    c:getModData()[C.MARK_KEY] = key
    marks()[user] = { key = key, at = now, t = now, state = "body", x = math.floor(c:getX()), y = math.floor(c:getY()),
        z = math.floor(c:getZ()) }
    changed(user)
end

-- OnZombieDead of a marked (reanimated) zombie: its corpse comes next, at its square
function H.markZombieDead(z)
    if not z:hasModData() or not MQ.Store.ready() or MQ.Store.readOnly then return end
    local key = z:getModData()[C.MARK_KEY]
    if key == nil then return end
    for user, m in pairs(marks()) do
        if m.key == key then
            m.state, m.oid, m.dt, m.t = "zbody", nil, nil, getTimestampMs()
            m.x, m.y, m.z = math.floor(z:getX()), math.floor(z:getY()), math.floor(z:getZ())
            changed(user)
            return
        end
    end
end

-- the object of class cls in list (a Java list) whose modData carries key, nil when none; a dead zombie (killed, its
-- corpse not made yet) does not count
local function keyIn(list, cls, key)
    for i = 0, (list ~= nil and list:size() or 0) - 1 do
        local o = list:get(i)
        if instanceof(o, cls) and o:hasModData() and o:getModData()[C.MARK_KEY] == key
            and (cls ~= "IsoZombie" or not o:isDead()) then return o end
    end
end

-- the corpse of mark m in list (a Java list), nil when none: by its ObjectID and death time once read (an ObjectID
-- alone comes round again), else by the key; a mark from 0.9.2 has no death time and needs the ObjectID and the key.
-- The death time is kept as text: marks.json writes 6 decimals.
local function markBody(list, m)
    if m.oid == nil then return keyIn(list, "IsoDeadBody", m.key) end
    for i = 0, (list ~= nil and list:size() or 0) - 1 do
        local o = list:get(i)
        if instanceof(o, "IsoDeadBody") and o:getObjectIDAsLong() == m.oid then
            if m.dt ~= nil then
                if string.format("%.6f", o:getDeathTime()) == m.dt then return o end
            elseif o:hasModData() and o:getModData()[C.MARK_KEY] == m.key then return o end
        end
    end
end

-- Each H.tick: a mark past MARK_MS goes. A corpse mark whose square is loaded looks for its corpse within 1 square
-- (markBody): found, the mark follows its ObjectID and square; gone with a living zombie carrying the key in the
-- cell, it reanimated ("walker"); else the mark goes, unless its corpse was never seen and MARK_WAIT_MS has not passed
-- since the death. A walker waits for H.markZombieDead.
-- ponytail: a walker's square is the one where it got up; the server learns its new one only at its death. A dragged
-- corpse (reanimateZombieForGrapple) is a walker too until its drop kills the dragging zombie (ZombieOnGroundState.java:85)
function H.markTick(now)
    local cell, gone = getCell(), {}
    if H.marksSaveAt and now >= H.marksSaveAt then saveMarks() end
    for user, m in pairs(marks()) do
        if now - m.at >= H.MARK_MS then
            gone[#gone + 1] = user
        elseif m.state ~= "walker" and cell:getGridSquare(m.x, m.y, m.z) ~= nil then
            local b
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local sq = b == nil and cell:getGridSquare(m.x + dx, m.y + dy, m.z) or nil
                    if sq ~= nil then b = markBody(sq:getStaticMovingObjects(), m) end
                end
            end
            if b ~= nil then
                local oid, x, y = b:getObjectIDAsLong(), math.floor(b:getX()), math.floor(b:getY())
                if oid ~= m.oid or x ~= m.x or y ~= m.y or m.dt == nil then
                    m.oid, m.dt, m.x, m.y = oid, string.format("%.6f", b:getDeathTime()), x, y
                    changed(user)
                end
            elseif keyIn(cell:getZombieList(), "IsoZombie", m.key) ~= nil then
                m.state, m.oid, m.dt, m.t = "walker", nil, nil, now
                changed(user)
            elseif m.oid ~= nil or now - m.t >= H.MARK_WAIT_MS then
                gone[#gone + 1] = user
            end
        end
    end
    for _, user in ipairs(gone) do
        marks()[user] = nil
        changed(user)
    end
end

-- ---------- horde corpses (hordes.corpses; plan quest-horde-restart-corpses-1101) ----------

local function corpsesOn()
    local c = settings().corpses
    return type(c) == "table" and (tonumber(c.max) or 0) > 0, c
end

-- A horde zombie died while clearing is on: die() hands its inventory to the corpse it makes, in the same call or
-- after the fall (IsoDeadBody.java:328; IsoObject.java:1919-1922 points the container at the corpse), and gives the
-- zombie a new one (:334). H.corpseTick lists that corpse.
function H.corpseDied(z, t)
    if corpsesOn() then H.dying[z:getInventory()] = { h = t.horde, z = z, onlineId = t.onlineId } end
end

-- Dead horde zombie d (H.dying[inv]) at a tick: true once settled, false while it lies in the world with no corpse
-- yet. Its corpse is the one holding inv: listed in root.hordes.corpses with its square, ObjectID and death time
-- (H.removeListed). Not listed: gone from the world with inv on no corpse (out with no corpse, or the corpse picked up
-- for dragging since the last tick, which hands inv on: IsoDeadBody.java:1979), and a corpse made from the object once
-- the engine reused it (that resets its kill state, VirtualZombieManager.java:280; a corpse made there, :193-200,
-- 229-236, fires no OnZombieCreate).
local function corpseSeen(inv, d)
    local b = inv:getParent()
    if b == nil or not instanceof(b, "IsoDeadBody") then return not same(d.z, d) end
    local sq = b:getSquare()
    if sq ~= nil and d.z:isOnKillDone() then
        local listed = hordes().corpses
        listed[#listed + 1] = { x = sq:getX(), y = sq:getY(), z = sq:getZ(), h = d.h, o = b:getObjectIDAsLong(),
            t = b:getDeathTime() }
    end
    return true
end

-- Removes the corpse of list entry e from sq: the one with its ObjectID and death time (an ObjectID alone comes round
-- again, 16 bits, ObjectIDManager.java:104-125); 1 when it was there, else 0. removeCorpse(body, false) on the server
-- sends RemoveCorpseFromMap to the clients near (IsoGridSquare.java:3010-3032); removeFromWorld does not. The
-- corpse's items go with it, as with the sandbox corpse removal.
function H.removeListed(sq, e)
    local list = sq:getStaticMovingObjects()
    for i = 0, (list ~= nil and list:size() or 0) - 1 do
        local b = list:get(i)
        if instanceof(b, "IsoDeadBody") and b:getObjectIDAsLong() == e.o and b:getDeathTime() == e.t then
            sq:removeCorpse(b, false)
            return 1
        end
    end
    return 0
end

-- The square of list entry e and the looks left after looking it up; away is true when the square is not loaded. A
-- nil square off z = 0 is not loaded, or never built (no corpse there): a loaded chunk has every z = 0 square
-- (IsoChunk.java:2404-2406) but above or below only the built ones, so that takes a second look.
local function lookUp(cell, e, looks)
    local sq = cell:getGridSquare(e.x, e.y, e.z)
    if sq ~= nil or e.z == 0 then return sq, sq == nil, looks - 1 end
    return nil, cell:getGridSquare(e.x, e.y, 0) == nil, looks - 2
end

-- the end of a spawned horde: one sweep of its spot afterMin later, replacing an earlier one at the same spot. It
-- removes the listed corpses of this horde and older ones, not those of a newer horde started there meanwhile.
function H.sweepAdd(cur, now)
    local on, c = corpsesOn()
    if not on then return end
    local sweeps = hordes().sweeps
    for i = #sweeps, 1, -1 do
        local s = sweeps[i]
        if s.x == cur.x and s.y == cur.y and s.z == cur.z then
            H.passSeen[s] = nil
            table.remove(sweeps, i)
        end
    end
    sweeps[#sweeps + 1] = { x = cur.x, y = cur.y, z = cur.z, h = cur.id, at = now + (tonumber(c.afterMin) or 0) * MIN }
    while #sweeps > H.SWEEPS do H.passSeen[table.remove(sweeps, 1)] = nil end
end

-- One walk of list (corpses or parked) for sweep s: its entries of horde s.h or older within SWEEP_R of the spot go,
-- their corpses removed while budget lasts and squares looked up while looks last. An entry this pass found not
-- loaded (seen) is not looked up again before the next pass. Returns the entries kept, the budget and looks left,
-- how many stayed because their square is not loaded, and whether some stayed for want of budget or looks.
local function sweepList(list, s, budget, looks, cell, seen)
    local keep, miss, left, R = {}, 0, false, H.SWEEP_R
    for _, e in ipairs(list) do
        if e.h > s.h or e.z ~= s.z or math.abs(e.x - s.x) > R or math.abs(e.y - s.y) > R then
            keep[#keep + 1] = e
        elseif seen[e] then
            keep[#keep + 1] = e
            miss = miss + 1
        elseif budget <= 0 or looks <= 0 then
            keep[#keep + 1] = e
            left = true
        else
            local sq, away
            sq, away, looks = lookUp(cell, e, looks)
            if sq ~= nil then
                budget = budget - H.removeListed(sq, e)
            elseif away then
                keep[#keep + 1] = e
                miss = miss + 1
                seen[e] = true
            end
        end
    end
    return keep, budget, looks, miss, left
end

-- a dead zombie of horde hid or older whose corpse is not listed yet (H.dying)
local function dyingUpTo(hid)
    for _, d in pairs(H.dying) do
        if d.h <= hid then return true end
    end
    return false
end

-- Each tick: the corpses made of dead horde zombies get listed, then the oldest entries over max go, then the first
-- due sweep whose spot is loaded (a player near) walks the list and the parked; at most CORPSE_BATCH removals and
-- about 2 x CORPSE_BATCH squares looked up in all. An entry whose corpse is gone (dragged, or picked up and put down
-- on another square) is dropped. One the cut meets on a square not loaded is parked: not counted in max (the oldest
-- parked go over max), left to the sweep of its spot. Off (max 0): nothing is kept or pending.
function H.corpseTick(now)
    local h = hordes()
    local on, c = corpsesOn()
    if not on then
        if #h.corpses > 0 then h.corpses = {} end
        if #h.parked > 0 then h.parked = {} end
        if #h.sweeps > 0 then h.sweeps = {} end
        for _ in pairs(H.dying) do H.dying = {} break end
        for _ in pairs(H.passSeen) do H.passSeen = {} break end
        return
    end
    local out
    for inv, d in pairs(H.dying) do
        if corpseSeen(inv, d) then
            out = out or {}
            out[#out + 1] = inv
        end
    end
    if out ~= nil then
        for _, inv in ipairs(out) do H.dying[inv] = nil end
    end
    local cell, budget, looks = getCell(), H.CORPSE_BATCH, 2 * H.CORPSE_BATCH
    local list, max = h.corpses, math.floor(tonumber(c.max) or 0)
    local i = 0
    -- the ones whose corpse is gone cost no budget, only a look
    while #list - i > max and budget > 0 and looks > 0 do
        i = i + 1
        local e = list[i]
        local sq, away
        sq, away, looks = lookUp(cell, e, looks)
        if sq ~= nil then
            budget = budget - H.removeListed(sq, e)
        elseif away then
            h.parked[#h.parked + 1] = e
        end
    end
    if i > 0 then
        local rest = {}
        for k = i + 1, #list do rest[#rest + 1] = list[k] end
        h.corpses = rest
    end
    local p = h.parked
    if #p > max then
        local kept = {}
        for k = #p - max + 1, #p do kept[#kept + 1] = p[k] end
        h.parked = kept
    end
    for k, s in ipairs(h.sweeps) do
        if budget <= 0 or looks <= 0 then return end
        if now >= s.at then
            looks = looks - 1
            if cell:getGridSquare(s.x, s.y, s.z) ~= nil then
                local seen, m1, m2, l1, l2 = H.passSeen[s] or {}
                H.passSeen[s] = seen
                h.corpses, budget, looks, m1, l1 = sweepList(h.corpses, s, budget, looks, cell, seen)
                h.parked, budget, looks, m2, l2 = sweepList(h.parked, s, budget, looks, cell, seen)
                if l1 or l2 then return end   -- out of budget or looks: the rest next tick
                H.passSeen[s] = nil
                if (m1 + m2 > 0 or dyingUpTo(s.h)) and (s.tries or 0) < H.SWEEP_TRIES then
                    -- listed corpses on squares not loaded (the server loads about 48 tiles around a player,
                    -- ServerMap.java:260, onlineChunkGridWidth / 2 x 8; the area reaches 60 from the spot), or
                    -- corpses of the horde not made yet
                    s.tries, s.at = (s.tries or 0) + 1, now + H.SWEEP_RETRY_MS
                else
                    table.remove(h.sweeps, k)   -- given up: the entries not loaded stay (the cut, the parked cap)
                end
                return
            end
        end
    end
end

-- ---------- state part, admin ops ----------

-- players with 1+ kill: a horde (cur.kills) or a result (older logs have no joined)
local function joinedOf(e)
    if e.joined ~= nil then return e.joined end
    local n = 0
    for _, k in pairs(e.kills or {}) do
        if k >= 1 then n = n + 1 end
    end
    return n
end

-- Sync provider "hordes": { on, cur, last, paid, fund }; a planned horde is secret, the last result shows for LAST_MS.
-- on: the player Hordes page is in the nav (automatic or sponsored hordes on, a fund, or results to list). fund shows
-- the total, the sponsor count and this player's share, never the others' shares. paid.tiers: what each tier plays
-- at these settings (waves, kinds, hp, limitMin per wave) and the most it pays (cap: the preset's x hp, at most
-- rewardPct of its price). A sponsored horde's view names its tier (tierName) and toughness (hp).
function H.stateHordes(acc, user, now)
    local h, cfg = hordes(), settings()
    local p, f = cfg.paid, h.fund
    local out, cur = {}, h.cur
    if cur ~= nil and cur.state ~= "planned" and cur.waves ~= nil then
        out.cur = { id = cur.id, name = cur.name, town = cur.town, x = cur.x, y = cur.y, z = cur.z, state = cur.state,
            kinds = kindsOf(cur), announceAt = cur.announceAt, startMs = cur.startMs, expireAt = cur.expireAt,
            endsAt = cur.endsAt, nextAt = cur.nextAt, wave = cur.wave, waves = #cur.waves, size = cur.size,
            left = cur.left, killed = cur.killed, limitMin = cur.limitMin, mine = cur.kills[user] or 0,
            got = cur.got[user] or 0, joined = joinedOf(cur), holdUntil = cur.holdUntil, resume = cur.resume }
        if cur.sponsors ~= nil then
            local n = 0
            for _ in pairs(cur.sponsors) do n = n + 1 end
            out.cur.paid, out.cur.sponsorN, out.cur.capPts = true, n, cur.cap
            out.cur.tier, out.cur.tierName, out.cur.hp = cur.tier, cur.tierName, cur.hpMult or 1
        end
    end
    local e = h.log[#h.log]
    if e ~= nil and e.announced ~= false and now - e.endedAt < H.LAST_MS then
        out.last = { id = e.id, name = e.name, town = e.town, state = e.state, why = e.why, endedAt = e.endedAt,
            waves = e.waves, cleared = e.cleared, spawned = e.spawned, killed = e.killed, pool = e.pool,
            capped = e.capped, mine = e.kills and e.kills[user] or 0, got = e.paid and e.paid[user] }
    end
    local paidOn = p.enabled == true and #cfg.spots > 0
    local tiers = {}
    for i, t in ipairs(p.tiers) do tiers[i] = H.tierView(cfg, p, t, i) end
    out.paid = { on = paidOn, tiers = tiers, minPledge = p.minPledge, rewardPct = p.rewardPct, backPct = p.backPct,
        leadMin = p.leadMin, left = math.max(0, p.maxPerDay - paidToday(h, now, MQ.Sandbox.get("TimezoneOffset"))) }
    if f ~= nil then
        local n = 0
        for _ in pairs(f.by) do n = n + 1 end
        -- backPct: the share back this fund settles with (copied by the pledge that opened it, H.pledge), not today's
        -- setting (an older fund without the copy: today's)
        out.fund = { total = f.total, pts = f.pts, n = n, mine = f.by[user] or 0, expireAt = f.expireAt, state = f.state,
            tier = f.tier or 1, name = f.name, hp = f.hp or 1, backPct = f.backPct or p.backPct }
    end
    -- the donation on (Donate.lua) lists the page too: its horde and its achievement are in the horde category
    out.on = cfg.enabled == true or paidOn or f ~= nil or #h.log > 0 or out.cur ~= nil
        or (MQ.Config.get().donate.enabled == true and #cfg.spots > 0)
    return out
end

-- the last n announced results, newest first, with this player's kills and points (the records reply, design r12)
function H.recent(user, n)
    local out, log = {}, hordes().log
    for i = #log, 1, -1 do
        local e = log[i]
        if e.announced ~= false then
            out[#out + 1] = { id = e.id, name = e.name, town = e.town, state = e.state, why = e.why,
                endedAt = e.endedAt, waves = e.waves, cleared = e.cleared, spawned = e.spawned, killed = e.killed,
                mine = e.kills and e.kills[user] or 0, got = e.paid and e.paid[user] or 0, joined = joinedOf(e) }
            if #out >= n then break end
        end
    end
    return out
end

-- the announced log entry of horde id, or nil (hordeResult)
function H.logged(id)
    for _, e in ipairs(hordes().log) do
        if e.id == id and e.announced ~= false then return e end
    end
    return nil
end

-- One log entry as this user sees it (hordeResult): the participants by kills (ties by name, as Boards' less), at
-- most RESULT_ROWS, the user's own row appended when further down (me = its row, nil without a kill). An anonymous
-- account (acc.anon) shows no name, admins get it in `a` (as Boards.page).
function H.result(e, user, admin)
    local function who(u, row)
        local acc = MQ.Store.account(u, false)
        if acc ~= nil and acc.anon then
            row.anon, row.a = true, admin and u or nil
        else
            row.n = u
        end
        return row
    end
    local tops, dead, all = {}, {}, {}
    for _, u in ipairs(e.mvp or {}) do tops[u] = true end
    for _, d in ipairs(e.deaths or {}) do dead[d.u] = true end
    for u, k in pairs(e.kills or {}) do
        if k >= 1 then all[#all + 1] = { u = u, k = k } end
    end
    U.sort(all, function(a, b)
        if a.k ~= b.k then return a.k > b.k end
        return a.u < b.u
    end)
    local s = { id = e.id, name = e.name, town = e.town, state = e.state, why = e.why, spawnAt = e.spawnAt,
        endedAt = e.endedAt, waves = e.waves, cleared = e.cleared, spawned = e.spawned, killed = e.killed,
        pool = e.pool, capped = e.capped, joined = #all, rows = {}, deaths = {} }
    for i, r in ipairs(all) do
        if i <= H.RESULT_ROWS or r.u == user then
            s.rows[#s.rows + 1] = who(r.u, { r = i, k = r.k, p = e.paid and e.paid[r.u] or 0, mvp = tops[r.u],
                dead = dead[r.u] })
            if r.u == user then s.me = #s.rows end
        end
    end
    for i, d in ipairs(e.deaths or {}) do s.deaths[i] = who(d.u, { wave = d.wave }) end
    return s
end

-- sandbox ZombieConfig.ZombiesCountBeforeDelete as the server has it (42.21.0 SandboxOptions.java:2044, 0..5000,
-- 0 = off; toLua puts it under SandboxVars.ZombieConfig): above it the engine deletes far zombies without a target
-- near a player. nil when it cannot be read.
function H.cull()
    local zc = type(SandboxVars) == "table" and SandboxVars.ZombieConfig or nil
    local v = type(zc) == "table" and zc.ZombiesCountBeforeDelete or nil
    if C.isFinite(v) then return math.floor(v) end
    return nil
end

function H.status(now)
    local h, cfg = hordes(), settings()
    local tz = MQ.Sandbox.get("TimezoneOffset")
    local log = {}
    for i = #h.log, math.max(1, #h.log - 9), -1 do log[#log + 1] = h.log[i] end
    return { cur = h.cur, log = log, kinds = H.kindList(), cull = H.cull(), fund = h.fund,
        paid = { n = paidToday(h, now, tz), max = cfg.paid.maxPerDay },
        donate = MQ.Donate ~= nil and MQ.Donate.root() or nil,
        roll = { n = h.perDay[dayKey(localDay(now, tz))] or 0, max = cfg.maxPerDay, enabled = cfg.enabled,
            nextAt = H.nextRoll(cfg, now, tz, h.roll, h.perDay) } }
end

-- manual start (design r12, plan-presets-1028): announced at once, starting lead minutes later (nil / 0 = now,
-- announced as "open"), playing presetId (nil = "default"), each wave waiting wait minutes (nil = 60); not counted in
-- perDay
function H.startNow(actor, now, lead, presetId, wait)
    local h, cfg = hordes(), settings()
    if h.cur ~= nil then return false, CODE.HORDE_BUSY end
    if #cfg.spots == 0 then return false, CODE.NO_SPOTS end
    lead = lead or 0
    local cur, err = H.plan(cfg, now + lead * MIN, actor, { preset = presetId or "default", leadMin = lead,
        waitMin = wait or 60 })
    if cur == nil then return false, err end
    MQ.Config.addHistory(actor, "horde.now " .. cur.id .. " " .. cur.name, {}, false)
    H.step(now)
    return true, cur.id
end

-- planned / announced -> cancelled; waiting / active / rest -> failed "admin" (active ones are cleared)
function H.stop(id, actor, now)
    local cur = hordes().cur
    if cur == nil or cur.id ~= id then return false, CODE.NOT_FOUND end
    local name = cur.name
    if cur.state == "planned" or cur.state == "announced" then
        H.finish("cancelled", "admin", now)
    else
        H.finish("failed", "admin", now)
    end
    MQ.Config.addHistory(actor, "horde.stop " .. id .. " " .. name, {}, false)
    return true
end

MQ.Server.defineAdmin("horde.status", { kind = "query", run = function(ctx) return true, H.status(ctx.now) end })

MQ.Server.defineAdmin("horde.now", { kind = "mutation", fields = { lead = "int?", wait = "int?", preset = "str?" },
    run = function(ctx)
    local a = ctx.args
    if a.lead ~= nil and (a.lead < 0 or a.lead > C.LIMIT.MAX_LEAD) then return false, CODE.BAD_ARGS end
    if a.wait ~= nil and (a.wait < 1 or a.wait > 240) then return false, CODE.BAD_ARGS end
    if a.preset ~= nil and settings().presets[a.preset] == nil then return false, CODE.BAD_ARGS end
    local ok, res = H.startNow(ctx.user, ctx.now, a.lead, a.preset, a.wait)
    if not ok then return false, res end
    return true, { id = res }
end })

MQ.Server.defineAdmin("horde.stop", { kind = "mutation", fields = { id = "int" },
    run = function(ctx) return H.stop(ctx.args.id, ctx.user, ctx.now) end })

-- a player's pledge to the sponsored horde fund (H.pledge); total = the goal the client showed, tier = the tier picked
-- (a new fund) or the open fund's, sig = that tier's sig the dialog showed (a new fund only)
MQ.Server.define("pledge", { kind = "mutation", spend = true,
    fields = { n = "int", total = "int", tier = "int?", sig = "str?" },
    run = function(ctx)
        local a = ctx.args
        return H.pledge(MQ.Store.account(ctx.user, true), ctx.user, a.n, a.total, ctx.now, a.tier, a.sig)
    end })

MQ.Sync.provider("hordes", H.stateHordes)

if first then
    Events.OnTickEvenPaused.Add(function() MQ.EventLog.batch(MQ.Hordes.tick, getTimestampMs()) end)
    Events.OnZombieDead.Add(function(z) MinidoracatQuest.Hordes.onZombieDead(z) end)
    Events.OnZombieCreate.Add(function(z) MinidoracatQuest.Hordes.onZombieCreate(z) end)
    Events.OnCharacterDeath.Add(function(c) MinidoracatQuest.Hordes.onDeath(c) end)
end

return H
