-- MinidoracatQuest/Store.lua: Global ModData (shared root + 16 account shards) and the private-file helpers
-- (docs/ARCHITECTURE.md sections 3.1, 3.2, 3.5, 5.1).
-- Any logged-in client can ModData.request a whole table (GlobalModData.java:153-200), so nothing private
-- lives here: bindings and exports go to the server's private MinidoracatQuest/<serverKey>/ directory.
-- A table whose schema is newer than this code makes the whole store read-only (no rewrites, no creates).

if isClient() then return end

require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Util"

local Q = MinidoracatQuest
local St = Q.Store or {}
Q.Store = St
local C = Q.Contract

local function now() return getTimestampMs() end

local function isEmpty(t)
    for _ in pairs(t) do return false end
    return true
end

local function ensure(t, k, v)
    if t[k] == nil then t[k] = v end
    return t[k]
end

-- schema check; returns true when the table is usable for writes
local function prepare(t)
    if t.schema == nil then
        t.schema = C.SCHEMA
        return true
    end
    if type(t.schema) ~= "number" or t.schema > C.SCHEMA then return false end
    -- schema 1 is the first version: nothing to upgrade yet
    return true
end

local function fillRoot(r, t)
    ensure(r, "config", { overrides = {}, rev = 0 })
    ensure(r.config, "overrides", {})
    ensure(r.config, "rev", 0)
    ensure(r, "history", {})
    ensure(r, "season", { no = 1, startMs = t, lengthDays = 28, state = "running", excluded = {} })
    ensure(r.season, "excluded", {})
    ensure(r, "seasons", {})
    ensure(r, "shared", {})
    ensure(r, "goal", {})
    ensure(r, "weekTotals", { totals = {} })
    ensure(r, "audit", { head = 0, items = {} })
    ensure(r, "balance", {})
    ensure(r, "exchange", { coins = 0, days = {} })
    ensure(r, "events", {})
    ensure(r, "daily", {})
    ensure(r, "hordes", {})                  -- timed hordes (Hordes.lua): cur = the one horde, log = last 20 results
    local h = r.hordes
    ensure(h, "seq", 0)
    -- one roll per window (roll[winKey]) and the day count apart (perDay) since 2026-10-27; the old single roll
    -- { day, ws, slot, n } keeps its count
    if type(h.roll) == "table" and (h.roll.day ~= nil or h.roll.slot ~= nil) then
        h.perDay = h.roll.day ~= nil and { [h.roll.day] = h.roll.n or 0 } or {}
        h.roll = {}
    end
    ensure(h, "roll", {})
    ensure(h, "perDay", {})
    ensure(h, "log", {})
    ensure(h, "corpses", {})                 -- listed horde corpses { x, y, z, h, o, t }, oldest first (Hordes.corpseTick)
    ensure(h, "parked", {})                  -- listed corpses the cut met unloaded, left to a sweep (Hordes.corpseTick)
    -- entries from before 42.22.2-0.9.3 have no ObjectID (o) or death time (t): their corpses are no longer removed
    for _, e in ipairs(h.corpses) do
        if type(e) ~= "table" or e.o == nil or e.t == nil then
            local kept = {}
            for _, f in ipairs(h.corpses) do
                if type(f) == "table" and f.o ~= nil and f.t ~= nil then kept[#kept + 1] = f end
            end
            h.corpses = kept
            break
        end
    end
    ensure(h, "sweeps", {})                  -- one pending corpse sweep per spot (Hordes.sweepAdd)
    -- results from before 2026-10-27 had one wave, a pool of perZombie x spawned whatever the result, pay only on a
    -- win and "each" paying that pool to everyone: one wave, cleared on a win, pool = what was actually paid
    for _, e in ipairs(h.log) do
        if type(e) == "table" and e.waves == nil then
            local paid = 0
            for _, v in pairs(type(e.paid) == "table" and e.paid or {}) do paid = paid + (tonumber(v) or 0) end
            e.waves, e.cleared, e.pool, e.split = 1, e.state == "success" and 1 or 0, paid, nil
        end
    end
end

function St.shardTag(user)
    return string.format("%s%02d", C.ACCOUNT_TAG, Q.Util.hash(user) % C.SHARDS)
end

-- Called from OnInitGlobalModData (Server). Safe to call again (hot reload / harness reboot).
function St.init()
    local t = now()
    St.readOnly = false
    local root = ModData.getOrCreate(C.ROOT_TAG)
    if not prepare(root) then St.readOnly = true end
    St.shards = {}
    for i = 0, C.SHARDS - 1 do
        local s = ModData.getOrCreate(string.format("%s%02d", C.ACCOUNT_TAG, i))
        if not prepare(s) then St.readOnly = true end
        St.shards[i] = s
    end
    if St.readOnly then
        Q.Util.log("Global ModData schema is newer than this version: store is read-only")
    else
        fillRoot(root, t)
        for i = 0, C.SHARDS - 1 do ensure(St.shards[i], "accounts", {}) end
    end
    St.rootT = root
end

function St.ready()
    return St.rootT ~= nil and St.rootT.season ~= nil
end

function St.root()
    return St.rootT
end

-- bare: an account made only to pay someone back (Contracts, Hordes): no newbie quest
local function newAccount(t, sno, bare)
    local acc = {
        v = C.ACCOUNT_V, firstMs = t, seenMs = t,
        total = {}, life = {}, season = {}, sno = sno,
        points = { season = 0, total = 0, balance = 0 },
        day = { quests = {}, swaps = 0, done = 0 },
        week = { quests = {}, goalPart = 0 },
        streak = { days = 0, best = 0, graceUsed = false, paid = {} },
        towns = {}, achv = {}, titles = {}, prefs = {}, anon = false,
        ex = { used = 0, seq = 0, queue = {} },
        unseen = 0, imported = false, anomalies = 0,
    }
    local cfg = Q.Config and Q.Config.get and Q.Config.get() or nil
    local nb = cfg and cfg.newbie or nil
    if not bare and (nb == nil or nb.enabled ~= false) then
        acc.newbie = { startMs = t, steps = { false, false, false, false, false } }
    end
    return acc
end

-- Every title grant goes through here: titleAt keeps the first grant time, titleSrc what granted it ("a:<achId>:<tier>",
-- "streak:<days>", "newbie", "season:<no>:<rank>", "first:<boardId>", "shop:<id>"); revoke goes by titleSrc (owner 2026-10-27).
-- Titles granted before titleAt / titleSrc existed have neither and stay without them.
function St.grantTitle(acc, id, src)
    acc.titles = acc.titles or {}
    if acc.titles[id] then return end
    acc.titles[id] = true
    acc.titleAt = acc.titleAt or {}
    acc.titleAt[id] = now()
    acc.titleSrc = acc.titleSrc or {}
    acc.titleSrc[id] = src
end

-- C30: season fields reset lazily when the account belongs to an older season
local function lazySeason(acc)
    local no = St.rootT.season.no
    if acc.sno ~= no and not St.readOnly then
        acc.sno = no
        acc.season = {}
        acc.points.season = 0
        acc.anomalies = 0
    end
end

-- create: make it when it is not there. bare (with create): the account is made only to pay points owed to someone who
-- staked them (a squad contract, a sponsored horde) and whose account is gone; not a new player, so no "fresh" in the
-- report and no newbie quest (review 2026-11-14 round 2 B2-1).
function St.account(user, create, bare)
    if not St.ready() or type(user) ~= "string" then return nil end
    local accounts = St.shards[Q.Util.hash(user) % C.SHARDS].accounts
    if accounts == nil then return nil end
    local acc = accounts[user]
    if acc == nil then
        if not create or St.readOnly then return nil end
        acc = newAccount(now(), St.rootT.season.no, bare == true)
        accounts[user] = acc
        if Q.Report and bare ~= true then Q.Report.add("fresh") end
        return acc
    end
    lazySeason(acc)
    return acc
end

function St.touch(user, acc)
    if St.readOnly or acc == nil then return end
    acc.seenMs = now()
    lazySeason(acc)
end

-- fn(user, acc) for every account of shard i (0..SHARDS-1): the report snapshot walks one shard per tick
function St.eachIn(i, fn)
    local accounts = St.shards[i].accounts
    if accounts then
        for user, acc in pairs(accounts) do
            lazySeason(acc)
            fn(user, acc)
        end
    end
end

-- fn(user, acc) for every account in all 16 shards (board rebuild, settlement, admin queries only)
function St.each(fn)
    if not St.ready() then return end
    for i = 0, C.SHARDS - 1 do St.eachIn(i, fn) end
end

St.isEmpty = isEmpty

-- ===== private files (paths relative to the calling mod's storage root) =====

-- the server name on a dedicated server; sp_<save name> in single player, where getServerName() is ""
-- and all saves on the machine share the same storage root
function St.serverKey()
    local name
    if isServer() then name = getServerName and getServerName() or nil
    elseif getWorld and getWorld() then name = "sp_" .. tostring(getWorld():getWorld()) end
    if type(name) ~= "string" or name == "" or name == "sp_" then name = "default" end
    return (string.gsub(name, "[^%w_%-]", "_"))
end

function St.path(file)
    return "MinidoracatQuest/" .. St.serverKey() .. "/" .. file
end

local function openFile(path, mode)
    if getModStorage ~= nil then
        local store = getModStorage()
        if mode == "read" then return store:reader(path) end
        if mode == "bytes" then return store:dataInput(path) end
        if mode == "append" then return store:appender(path) end
        return store:writer(path)
    end
    -- compat-4222: drop these three calls when stable; keep ModStorage above.
    if mode == "read" then return getFileReader(path, false) end
    if mode == "bytes" then return getFileInput(path) end
    return getFileWriter(path, true, mode == "append")
end

local function present(path)
    if getModStorage ~= nil then return getModStorage():exists(path) end
    -- compat-4222: drop this call when stable; keep ModStorage.exists.
    return cacheFileExists(path)
end

local function closeFile(f) f:close() end

local function writeFile(path, lines, mode, separator)
    local opened, writer = pcall(openFile, path, mode)
    if not opened or not writer then return false end
    local written = pcall(function()
        if separator then writer:writeln("") end
        for _, line in ipairs(lines) do writer:writeln(line) end
    end)
    local closed = pcall(closeFile, writer)
    return written and closed
end

-- BufferedReader EOF returns one nil. A Java exception can return zero values without raising in Lua.
local function readResult(...)
    return select("#", ...) == 1, (...)
end

-- InputStreamReader silently replaces malformed UTF-8. Reopen the raw stream only when the decoded
-- file contains U+FFFD, so an actual U+FFFD can still round-trip without accepting a damaged name.
local replacement = string.format("%c", 65533)
if string.byte(replacement) ~= 65533 then replacement = "\239\191\189" end

local function checkEncoding(path, lines)
    local ok, input = pcall(openFile, path, "bytes")
    if not ok or not input then return false end
    local read, same = pcall(function()
        for _, line in ipairs(lines) do
            local raw = input:readLine()
            if not raw or not Q.Util.matchesBytes(line, raw) then return false end
        end
        return input:available() == 0
    end)
    return pcall(closeFile, input) and read and same
end

-- nil only for a confirmed absence. Never publish a valid-looking prefix on overflow or a Java I/O error.
function St.readLines(path, max)
    local opened, reader = pcall(openFile, path, "read")
    if not opened then return false end
    if not reader then
        local ok, exists = pcall(present, path)
        if ok and exists == false then return nil end
        return false
    end
    local ok, lines, check = pcall(function()
        local out, suspect = {}, false
        while true do
            local valid, line = readResult(reader:readLine())
            if not valid then return false end
            if line == nil then return out, suspect end
            if #out >= max then return false end
            suspect = suspect or string.find(line, replacement, 1, true)
            out[#out + 1] = line
        end
    end)
    if not pcall(closeFile, reader) or not ok then return false end
    if check and not checkEncoding(path, lines) then return false end
    return lines
end

local function current(path)
    if getModStorage ~= nil then return fileExists(getMyDocumentFolder() .. "/" .. Q.Util.storageRoot() .. path) end
    -- compat-4222: drop the shared-root case when stable; keep the physical current-root check.
    return cacheFileExists(path)
end

-- Whole-file replacements only. PrintWriter can swallow failures; a fallback read is not proof of a write.
function St.writeLines(path, lines, append)
    if append or not writeFile(path, lines, "write", false) or current(path) ~= true then return false end
    local back = St.readLines(path, 1000000)
    if type(back) ~= "table" then return false end
    if #lines == 1 then return table.concat(back, "\n") == lines[1] end
    if #lines ~= #back then return false end
    for i, line in ipairs(lines) do if back[i] ~= line then return false end end
    return true
end

-- A receipt is written LAST. Two roots without it may be a crashed copy or a one-line shadow.
-- Only inspect our own two physical names: ModStorage.exists and reader both include legacy files.
local function receipt(path, lines, n)
    local hash = 0
    for i = 1, n do hash = (hash * 31 + Q.Util.hash(lines[i])) % 4294967296 end
    return path .. "\t" .. tostring(n) .. "\t" .. tostring(hash)
end

local function source(path)
    -- compat-4222: drop only the outer guard after stable, keep the physical checks below.
    if getModStorage ~= nil then
        local new = current(path)
        local old = fileExists(getMyDocumentFolder() .. "/Lua/" .. path)
        local marked = current(path .. ".migrated.txt")
        if type(new) ~= "boolean" or type(old) ~= "boolean" or type(marked) ~= "boolean" then return nil end
        if present(path) ~= (new or old) then return false end
        if marked then
            if not new then return false end
            local r = St.readLines(path .. ".migrated.txt", 1)
            if r == false then return nil end
            if not r or not r[1] then return false end
            return "current", r[1]
        end
        if old then
            if new then return false end
            return "legacy"
        end
    end
    return "current"
end

-- Mutable config gets a completion receipt only; journals must still contain the entire adopted prefix.
function St.readPrivate(path, max, journal)
    local ok, where, stamp = pcall(source, path)
    if not ok or where == nil then return false end
    if where == false then return false, nil, true end
    local lines = St.readLines(path, max)
    if stamp then
        if lines == false then return false end
        local count = string.match(stamp, "\t(%d+)\t%d+$")
        local n = count and tonumber(count)
        if not lines or not n or n > #lines or (n > 0) ~= journal or stamp ~= receipt(path, lines, n) then
            return false, nil, true
        end
    elseif where == "legacy" and not lines then
        return false, true
    end
    return lines, where == "legacy"
end

function St.adopt(path, lines, journal)
    if St.readOnly or current(path) ~= false or not St.writeLines(path, lines, false) then return false end
    return St.writeLines(path .. ".migrated.txt", { receipt(path, lines, journal and #lines or 0) }, false)
end

-- Positions are real byte offsets, not Lua string lengths (UTF-16 in Kahlua). Check only the appended
-- bytes on subsequent flushes. A complete prefix can be acknowledged; a torn row must not be extended.
local function tail(input, pos, lines, separator)
    local size = input:available()
    if size == nil then return nil end
    if size >= 2147483647 then return false end
    if pos == nil then
        if size == 0 then return 0, false end
        if input:skipBytes(size - 1) ~= size - 1 then return nil end
        local last = input:read()
        if not last or last < 0 then return nil end
        return size, last ~= 10
    end
    if size < pos then return false end
    if size == pos then return pos, 0 end
    if input:skipBytes(pos) ~= pos then return nil end
    if separator then
        local sep = input:readLine()
        if not sep then return nil end
        if sep ~= "" then return false end
    end
    local n, left = 0, input:available()
    while left > 0 do
        local raw = input:readLine()
        local remain = input:available()
        n = n + 1
        if not raw or not remain then return nil end
        if not lines[n] or left - remain <= #raw or not Q.Util.matchesBytes(lines[n], raw) then return false end
        left = remain
    end
    return size, n
end

local function inspect(path, pos, lines, separator)
    local ok, input = pcall(openFile, path, "bytes")
    if not ok or not input then return nil end
    local read, size, result = pcall(tail, input, pos, lines, separator)
    if not pcall(closeFile, input) or not read then return nil end
    return size, result
end

function St.journal(path, max, accept)
    local lines, legacy, conflict = St.readPrivate(path, max, true)
    if lines == false then return nil, conflict end
    if lines and #lines == 0 then return nil, true end
    local state = { path = path, pos = 0, count = 0, max = max }
    if not lines then return state end
    for _, line in ipairs(lines) do if not accept(line) then return nil, true end end
    if legacy and not St.adopt(path, lines, true) then return nil end
    state.count = #lines
    state.pos, state.separator = inspect(path, nil, nil, false)
    if not state.pos or state.pos == 0 then return nil end
    return state
end

-- Returns the number of confirmed records, nil for an uncertain outcome. Reconcile an unconfirmed
-- write at its original position BEFORE retrying, even if two legitimate consecutive rows are identical.
function St.append(state, lines)
    local path = state.path
    if St.readOnly or state.blocked then return nil end
    if not state.pending then
        if state.count + #lines > state.max then return 0 end
        if state.pos == 0 and not state.created then
            if present(path) ~= false then return nil end
        else
            if current(path) ~= true then return nil end
            local size = inspect(path, nil, nil, false)
            if size ~= state.pos then return nil end
        end
        state.pending = lines
        local ok = writeFile(path, lines, "append", state.separator)
        if not ok and state.pos == 0 and present(path) == false then state.pending = nil; return 0 end
    end
    if current(path) ~= true then return nil end
    local size, n = inspect(path, state.pos, state.pending, state.separator)
    if size == nil then return nil end
    if size == false then state.blocked = true; return nil end
    -- A bounded event queue may have evicted some of this batch before readback recovered.
    local evicted = state.evicted or 0
    if size > state.pos then state.separator = false end
    state.pos, state.count, state.pending, state.created = size, state.count + n, nil, true
    state.evicted = nil
    return math.max(0, n - evicted)
end
