-- MinidoracatQuest/Store.lua: Global ModData (shared root + 16 account shards) and the private-file helpers
-- (docs/ARCHITECTURE.md sections 3.1, 3.2, 3.5, 5.1).
-- Any logged-in client can ModData.request a whole table (GlobalModData.java:153-200), so nothing private
-- lives here: exports go to the server's private MinidoracatQuest/<serverKey>/ directory.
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
        towns = {}, achv = {}, achvSeason = {}, titles = {}, prefs = {}, anon = false,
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
-- "streak:<days>", "newbie", "season:<no>:<rank>", "first:<boardId>", "shop:<id>", "horde:<top|hold>:<id>"); revoke goes by titleSrc.
-- Returns true only for a new grant. Older titles without a recorded time or source stay that way.
function St.grantTitle(acc, id, src)
    acc.titles = acc.titles or {}
    if acc.titles[id] then return end
    acc.titles[id] = true
    acc.titleAt = acc.titleAt or {}
    acc.titleAt[id] = now()
    acc.titleSrc = acc.titleSrc or {}
    acc.titleSrc[id] = src
    return true
end

-- C30: season fields reset lazily when the account belongs to an older season
local function lazySeason(acc)
    local no = St.rootT.season.no
    if acc.sno ~= no and not St.readOnly then
        acc.sno = no
        acc.season = {}
        acc.achvSeason = {}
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
    local store = getModStorage()
    if mode == "read" then return store:reader(path) end
    if mode == "bytes" then return store:dataInput(path) end
    if mode == "copy" then return store:dataOutput(path) end
    if mode == "append" then return store:appender(path) end
    return store:writer(path)
end

-- true when either root has the name: ModStorage.exists falls back to the legacy Lua root
local function present(path)
    return getModStorage():exists(path)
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

-- true | false (the bytes are not this text) | nil (cannot be read now)
local function checkEncoding(path, lines)
    local ok, input = pcall(openFile, path, "bytes")
    if not ok or not input then return nil end
    local read, same = pcall(function()
        for _, line in ipairs(lines) do
            local raw = input:readLine()
            if not raw then return nil end
            if not Q.Util.matchesBytes(line, raw) then return false end
        end
        return input:available() == 0 or nil
    end)
    if not pcall(closeFile, input) or not read then return nil end
    return same
end

-- lines | nil: only for a confirmed absence | false, damaged: never a valid-looking prefix. damaged is true only when the
-- file was read and is not text or has over max rows; a lock or a Java I/O error proves nothing about the file.
function St.readLines(path, max)
    local opened, reader = pcall(openFile, path, "read")
    if not opened then return false, false end
    if not reader then
        local ok, exists = pcall(present, path)
        if ok and exists == false then return nil, false end
        return false, false
    end
    local ok, lines, check = pcall(function()
        local out, suspect = {}, false
        while true do
            local valid, line = readResult(reader:readLine())
            if not valid then return false, false end
            if line == nil then return out, suspect end
            if #out >= max then return false, true end
            suspect = suspect or string.find(line, replacement, 1, true)
            out[#out + 1] = line
        end
    end)
    if not pcall(closeFile, reader) or not ok then return false, false end
    if not lines then return false, check end
    local same = not check or checkEncoding(path, lines)
    if not same then return false, same == false end
    return lines, false
end

local function current(path)
    return fileExists(getMyDocumentFolder() .. "/" .. Q.Util.storageRoot() .. path)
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
        -- a file cut after the CR of a Windows line end already ends a line: writeln("") there would leave CR CR LF,
        -- an empty row on the next read that refuses the whole journal
        return size, last ~= 10 and last ~= 13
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
        local cut = left - remain <= #raw   -- no line end: a whole row takes more bytes than its text
        -- that is the end of the file, and all there was: otherwise the file grew meanwhile
        if cut and (remain > 0 or left < #raw) then return nil end
        if cut or not lines[n] or not Q.Util.matchesBytes(lines[n], raw) then return false, n - 1 end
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

-- size in bytes, true when its last line has no end | nil (it does not open) | false (2 GiB or more)
local function fileEnd(path) return inspect(path, nil, nil, false) end

-- The new root's file is the one in use as soon as it exists; the old root is read only while it does not, and never
-- written. A receipt (<file>.migrated.txt) says the pair was looked at once: from then on the old file stays out of it,
-- even if the new one goes missing. One that a crash or a full disk cut short does not count (0.11.x refuses it): it is
-- written again. Only inspect our own two physical names: ModStorage.exists and reader both include legacy files.
local function source(path)
    local new = current(path)
    local old = fileExists(getMyDocumentFolder() .. "/Lua/" .. path)
    local marked = current(path .. ".migrated.txt")
    if type(new) ~= "boolean" or type(old) ~= "boolean" or type(marked) ~= "boolean" then return nil end
    if marked then
        local size, torn = fileEnd(path .. ".migrated.txt")
        if not size then return nil end
        marked = size > 2 and not torn   -- a line end alone is no receipt
    end
    if new or marked then return "current", new, old and not marked end
    return old and "legacy" or "current", false
end

function St.hasNew(path) return current(path) == true end

-- lines | nil (no file) | false (cannot be used), read from the old root, both roots hold it and there is no receipt,
-- damaged (St.readLines)
function St.readPrivate(path, max)
    local ok, where, new, both = pcall(source, path)
    if not ok or where == nil then return false, false, false, false end
    if where == "current" and not new then return nil, false, false, false end
    local size = fileEnd(path)
    -- false: 2 GiB or more, not read at all; nil: it cannot be told now
    if not size then return false, where == "legacy", both, size == false end
    local lines, damaged = St.readLines(path, max)
    if lines == nil and where == "legacy" then lines = false end
    return lines, where == "legacy", both, damaged
end

-- The receipt of a file that is there; first: the first row of a day file. Written as 0.11.x checks it (path, how many
-- first rows are hashed, their hash), so a server can go back to it.
local function mark(path, first)
    local receipt = path .. ".migrated.txt"
    if current(path) ~= true or not St.writeLines(receipt,
        { path .. (first and "\t1\t" .. tostring(Q.Util.hash(first)) or "\t0\t0") }, false) then return false end
    local size, torn = fileEnd(receipt)   -- the text may be there without its line end, and St.source takes no such one
    return size and not torn or false
end

-- The old file copied when there is no new one (lines: its rows), then the receipt LAST: without it the next start looks
-- again.
function St.adopt(path, lines, journal)
    if St.readOnly or (current(path) == false and not (lines and St.writeLines(path, lines, false))) then return false end
    return mark(path, journal and lines[1])
end

-- A one-line file written again. With an old one and no receipt yet, the receipt follows: 0.11.x stops at such a pair.
function St.rewrite(path, line)
    if not St.writeLines(path, { line }, false) then return false end
    local _, _, both = source(path)
    if both then St.adopt(path, nil, false) end
    return true
end

local function asideName(path, kind, n) return path .. (n > 1 and "." .. n or "") .. kind .. ".txt" end

-- true while a file setAside kept is there. shortcut: the first 9 names; look further when more were ever seen
function St.hasAside(path)
    for n = 1, 9 do
        if St.hasNew(asideName(path, ".kept", n)) or St.hasNew(asideName(path, ".bad", n)) then return true end
    end
    return false
end

-- the same size, and the same rows; two that are not text: the size is all there is to go by
local function alike(a, b)
    local size = fileEnd(a)
    if not size or size ~= fileEnd(b) then return false end
    local x, notText = St.readLines(a, 1000000)
    local y, neither = St.readLines(b, 1000000)
    if type(x) ~= "table" or type(y) ~= "table" then return notText and neither end   -- a lock is no answer: one copy more
    return table.concat(x, "\n") == table.concat(y, "\n")
end

-- A file that is not used (kind ".bad": damaged, ".kept"): a byte copy goes beside the new name, and a new file is then
-- deleted, so that the old one (if any) is read next. False while it is locked or the disk takes nothing; no half copy
-- stays behind then.
function St.setAside(path, kind)
    if St.readOnly then return false end
    local store, n, stays = getModStorage(), 1, current(path) == false
    local to = asideName(path, kind, n)
    while current(to) do
        -- an old file (it stays where it is) copied before a crash, or while config.json takes nothing: one copy will do
        if stays and alike(path, to) then return true end
        n = n + 1
        to = asideName(path, kind, n)
    end
    local opened, input = pcall(openFile, path, "bytes")
    if not opened or not input then return false end
    local made, out = pcall(openFile, to, "copy")
    if made and out then
        pcall(function() input:transferTo(out) end)
        pcall(closeFile, out)
    end
    pcall(closeFile, input)
    -- current(to): without a copy the size would be that of a file of the same name in the old root
    local size = current(to) == true and fileEnd(path)
    if size and size == fileEnd(to) and (current(path) == false or store:delete(path)) then
        Q.Util.log(path .. ": not used, kept as " .. to)
        return true
    end
    store:delete(to)
    return false
end

-- parse(lines) of a one-line file, nil when neither folder has a usable one; second result false = cannot be read now.
-- A new file that parse refuses is set aside and the old one is asked.
function St.readParsed(path, parse)
    local lines, legacy, both, damaged = St.readPrivate(path, 1)
    if lines == false and not damaged then return nil, false end
    local v = lines and parse(lines)
    if v then
        -- only the old file: no receipt before a new one is written whole (St.rewrite), a crash inside that write goes back
        if both then St.adopt(path, nil, false) end
        return v, true
    end
    -- an empty file with no old one behind it: a crash emptied it for a rewrite, nothing to keep
    if lines == nil or legacy or not (both or damaged or #lines > 0) then return nil, true end
    if not St.setAside(path, ".bad") then return nil, false end
    return St.readParsed(path, parse)
end

-- state | nil, true when the file cannot be used (nil, false: it cannot be read now, or the disk takes nothing)
function St.journal(path, max)
    local lines, legacy, both, damaged = St.readPrivate(path, max)
    -- an empty new file holds nothing to keep, but it hides the old one; not deletable: the day goes on in it
    if both and lines and #lines == 0 and not St.readOnly and getModStorage():delete(path) then
        lines, legacy, both, damaged = St.readPrivate(path, max)
    end
    if lines == false then return nil, damaged end
    local state = { path = path, pos = 0, count = 0, max = max, created = lines and not legacy }
    if not lines or #lines == 0 then
        state.bare = legacy or both   -- an old file: the receipt follows the first row (St.verify)
        return state
    end
    if (legacy or both) and not St.adopt(path, lines, true) then
        if legacy then return nil, false end
        state.bare = lines[1]
    end
    state.count = #lines
    state.pos, state.separator = fileEnd(path)
    if not state.pos or state.pos == 0 then return nil, state.pos == false end   -- false: over 2 GiB
    return state
end

-- Appends the rows without reading them back. They are state.pending until St.verify, and nothing else may be appended
-- before that; state.pending stays nil when nothing was written (state.full, state.blocked, or not possible now).
function St.send(state, lines)
    local path = state.path
    if St.readOnly or state.blocked then return end
    if state.count + #lines > state.max then state.full = true; return end
    if state.pos == 0 and not state.created then
        local there = current(path)
        if there ~= false then state.blocked = there; return end   -- made by someone else meanwhile
    else
        -- gone, or changed by someone else: blocked, looked at again; nil = it cannot be read now
        local size = current(path) == true and fileEnd(path)
        if size ~= state.pos then state.blocked = size ~= nil; return end
    end
    state.pending = lines
    local ok = writeFile(path, lines, "append", state.separator)
    if not ok and state.pos == 0 and current(path) == false then state.pending = nil end
end

-- Reads state.pending back at its original position, BEFORE any retry, even if two legitimate consecutive rows are
-- identical. Returns the number of confirmed records, nil for an uncertain outcome (they stay pending). state.blocked:
-- the file has something else after the confirmed ones.
function St.verify(state)
    local path = state.path
    local there = current(path)
    if there ~= true then
        -- moved away before it was read back: it may come back with the rows in it, so they wait a minute for it
        local now = getTimestampMs()
        if there == false then state.goneAt = math.min(state.goneAt or now, now) end   -- now: the clock was set back
        state.blocked = there == false and now - state.goneAt >= 60000
        return nil
    end
    state.goneAt = nil
    local size, n = inspect(path, state.pos, state.pending, state.separator)
    if size == nil then return nil end
    -- A bounded event queue may have evicted some of this batch before readback recovered.
    local done = n and math.max(0, n - (state.evicted or 0))
    if state.bare and n and n > 0 then
        if state.bare == true then state.bare = state.pending[1] end
        if mark(path, state.bare) then state.bare = nil end
    end
    if size == false then state.blocked = true; return done end
    if size > state.pos then state.separator = false end
    state.pos, state.count, state.pending, state.created = size, state.count + n, nil, true
    state.evicted = nil
    return done
end

function St.append(state, lines)
    St.send(state, lines)
    return state.pending and St.verify(state) or 0
end
