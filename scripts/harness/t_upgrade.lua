-- The first start after PZ 42.23 moved the data folder (docs/ARCHITECTURE.md 3.5): every pair of old and new files, with
-- a crash at each single file operation. Asked for by name (lua scripts/smoke_harness.lua upgrade) every case crashes
-- (a minute), in the whole run only the ones marked crash.
return function(T)
    local dir = "MinidoracatQuest/servertest/"
    local function old(p) return "Lua/" .. dir .. p end
    local function new(p) return dir .. p end
    local function file(...) return { lines = { ... }, eol = "\r\n" } end
    local function torn(...) return { lines = { ... }, eol = "\r\n", torn = true } end
    local function text(f) return f and table.concat(f.lines, "\n") or "" end
    local function has(f, part) return string.find(text(f), part, 1, true) ~= nil end

    -- Every open for writing and every delete is one operation. The one a crash hits does nothing ("none"), empties or
    -- creates its file ("empty") or leaves half of its first line ("half"); none after it reaches the disk.
    local ops, killAt, mode, hit, deny = 0, nil, nil, nil, {}
    local function op(p)
        ops = ops + 1
        if killAt == nil or ops < killAt then return "ok" end
        if ops > killAt then return "none" end
        hit = p
        return mode
    end
    local dead = { writeln = function() end, copy = function() end, close = function() end }
    local function half(line) return string.sub(line, 1, math.floor(#line / 2)) end
    local ms = setmetatable({}, { __index = T.storage })
    local function writer(p, append)
        if deny[p] then return nil end
        local how = op(p)
        if how == "none" then return dead end
        local w = T.fileWriter(p, append)
        T.files[p].eol = "\r\n"
        if how == "ok" then return w end
        local todo = how == "half"
        return { close = function() end, writeln = function(_, line)
            if not todo then return end
            if line == "" then return w:writeln("") end   -- ends a cut line
            todo = false
            w:writeln(half(line))
            T.files[p].torn = true
        end }
    end
    function ms:writer(p) return writer(p, false) end
    function ms:appender(p) return writer(p, true) end
    function ms:dataOutput(p)
        if deny[p] then return nil end
        local how = op(p)
        if how == "none" then return dead end
        local out = T.fileOutput(p)
        if how ~= "ok" then
            out.copy = function(f) if how == "half" then T.files[p] = torn(half(f.lines[1] or "")) end end
        end
        return out
    end
    function ms:delete(p)
        if deny[p] or not T.files[p] or op(p) ~= "ok" then return false end
        return T.storage:delete(p)
    end
    local origStorage = getModStorage
    function getModStorage() return ms end

    local function boot(files)
        return T.boot({ steam = true, keepFiles = files == nil, keepGmd = files == nil,
            beforeStart = function() if files then T.files = files end end })
    end
    local function plan(Q)
        local h = Q.Util.copy(Q.Config.get().hordes)
        h.spots = { { x = 1, y = 2, z = 0, name = "fixture" } }
        local cur = Q.Hordes.plan(h, T.now + 600000, "admin", { preset = "default", leadMin = 1, waitMin = 5 })
        Q.Store.root().hordes.cur = nil
        return cur and cur.id
    end
    local function points(Q, ref) Q.EventLog.write("points", "Ada", { ref = ref }) end
    local function waits(Q, ref) Q.EventLog.write("over", "Ada", { ref = ref }) end   -- a kind that waits for the flush
    local function die(Q, name) Q.Hordes.markDeath(name, T.player({ name = name })) end

    -- a world whose settings went perDay 2 -> 3 -> 5; A, B and E are config.json after each of them
    local Q = boot({})
    local function set(v)
        Q.Config.apply({ { op = "set", path = "exchange.perDay", value = v } }, "t", "admin")
        return T.files[new("config.json")]
    end
    local A, B, E = set(2), set(3), set(5)
    local world = T.deepcopy(T.gmd)
    points(Q, "x")
    local ev = "events-" .. Q.EventLog.buffer[1].day .. ".json"
    local function part(n) return (string.gsub(ev, "%.json", "-" .. n .. ".json")) end
    local row1, row2, row3 = '{"t":1,"k":"A"}', '{"t":2,"k":"B"}', '{"t":3,"k":"C"}'
    local at = string.format("%.0f", T.now - 3600000)
    local function mark(u, key) return '{"u":"' .. u .. '","key":"' .. key .. '","at":' .. at .. ',"x":1,"y":2,"z":0}' end
    local marksOld = "[" .. mark("Ada", "a1") .. "," .. mark("Bo", "b1") .. "]"
    local marksNew = "[" .. mark("Bo", "b2") .. "," .. mark("Cy", "c1") .. "]"
    local function settings(v) return file(Q.Util.encode({ exchange = { perDay = v } }, true)) end
    -- worlds with other histories: full of rows that change no setting, and with a season length and an event in it
    local function after(fn)
        T.gmd, T.files = T.deepcopy(world), {}
        local q = boot()
        fn(q.Config.addHistory)
        return T.deepcopy(T.gmd)
    end
    local full = after(function(add) for _ = 1, 25 do add("admin", "horde.now 1 x", {}, false) end end)
    local season = after(function(add)
        add("admin", "season.length 40", { { path = "season.lengthDays", before = 28, after = 40 } }, false)
        add("admin", "event.remove 1", { { path = "events.e1", before = { a = 1 } } }, false)
    end)

    -- settings in shapes that change on the way: a group left empty, a preset with a decimal hp of its own
    local odd1, odd2 = file('{ "exchange": {} }'), nil
    local odd = after(function()
        T.files[new("config.json")] = T.deepcopy(odd1)
        T.advance(Q.Config.POLL_MS)
        MinidoracatQuest.Config.fileTick(T.now)
        local function apply(path, v)
            local ok, code, detail = MinidoracatQuest.Config.apply({ { op = "set", path = path, value = v } }, "t", "admin")
            assert(ok, tostring(code) .. " " .. tostring(detail))
        end
        local p2 = Q.Util.copy(MinidoracatQuest.Config.get().hordes.presets.default)
        p2.name, p2.hp = "Hard", { vanilla = 1.23456789 }
        apply("hordes", { presets = { p2 = p2 } })
        odd2 = T.deepcopy(T.files[new("config.json")])
        apply("hordes.presets.p2.hp", { vanilla = 2.5 })
        apply("exchange.perDay", 5)
    end)
    -- an empty list is a setting: no streak rewards, a preset with nothing but regular zombies
    local noStreak, plain = file('{ "streak": { "milestones": [] } }'), T.deepcopy(odd2)
    local p2 = Q.Util.decode(text(odd2), 1000000)
    p2.hordes.presets.p2.kinds = {}
    plain = file(Q.Util.encode(p2, true))
    local off = after(function()
        MinidoracatQuest.Config.apply({ { op = "del", path = "exchange" } }, "t", "admin")
        MinidoracatQuest.Config.apply({ { op = "set", path = "streak.milestones", value = {} } }, "t", "admin")
    end)
    -- a history row on a key that has moved since (hordes.paid.pts, before 0.8.0)
    local moved = after(function(add)
        MinidoracatQuest.Store.root().config.overrides = { hordes = { paid = { pts = 900 } } }
        add("admin", "t", { { path = "hordes.paid.pts", before = 800, after = 900 } }, true)
    end)
    local function streakOff(q) return #q.Config.get().streak.milestones == 0 end
    local paid800, split = file('{ "hordes": { "paid": { "pts": 800 } } }'), file('{ "hordes": { "split": 1 } }')
    local typo, typo9 = file('{ "exchange": { "perDay": 7 }'), file('{ "exchange": { "perDay": 9 }')

    local function files(config)
        return { [ev] = file(row1, row2), ["config.json"] = config, ["marks.json"] = file(marksOld),
            ["horde-seq-1.txt"] = file("40"), ["horde-seq-2.txt"] = file("41") }
    end
    local OLD, OLDER = files(E), files(A)
    local both, ada = { Ada = "a1", Bo = "b1" }, { Ada = "a1" }
    local cases = {
        { name = "only old", old = OLD, seq = 42, marks = both, crash = true },
        { name = "only new", new = OLD, seq = 42, marks = both },
        { name = "only old, config edited by hand", old = files(settings(7)), perDay = 7, seq = 42, marks = both },
        -- a crash inside the copy: which of the two it was cannot be told any more, so the edit is at least kept
        { name = "only old, a full history, config edited by hand", world = full, old = files(settings(7)), perDay = 7, seq = 42,
            marks = both, edit = settings(7), crash = true },
        { name = "both the same", old = OLD, new = OLD, seq = 42, marks = both },
        { name = "both differ, config older than the world (0.11.1 had stopped)", old = OLDER, new = { [ev] = file(row3),
            ["config.json"] = B, ["marks.json"] = file(marksNew), ["horde-seq-1.txt"] = file("42") }, seq = 43,
            marks = { Bo = "b2", Cy = "c1" }, kept = B },
        -- a crash after the new one was set aside: the old one, now alone, must not count as an edit
        { name = "both, new config older than the world, old one unknown", old = files(settings(7)), new = { ["config.json"] = B },
            seq = 42, marks = both, kept = B, crash = true },
        { name = "both, new config edited by hand", old = OLD, new = { ["config.json"] = settings(7) }, perDay = 7, seq = 42, marks = both },
        { name = "both, new files empty", old = OLD, new = { [ev] = file(), ["config.json"] = file(), ["marks.json"] = file(),
            ["horde-seq-1.txt"] = file(), ["horde-seq-2.txt"] = file() }, seq = 42, marks = both },
        { name = "both, new files cut short", old = OLD, new = { [ev] = torn(row3, '{"t":4,"k'), ["config.json"] = torn("{", '  "exchange'),
            ["marks.json"] = torn(half(marksNew)), ["horde-seq-1.txt"] = file(), ["horde-seq-2.txt"] = file("x") }, seq = 42,
            marks = both, crash = true },
        { name = "both cut short", old = { [ev] = torn(row1, '{"t":2'), ["config.json"] = file("{"), ["marks.json"] = file("["),
            ["horde-seq-1.txt"] = file(""), ["horde-seq-2.txt"] = file("y") }, new = { [ev] = torn('{"t"'), ["config.json"] = file("{"),
            ["marks.json"] = file("["), ["horde-seq-1.txt"] = file("z"), ["horde-seq-2.txt"] = file("x") }, seq = 1, marks = {} },
        { name = "a receipt but no new file", old = OLD, new = { [ev .. ".migrated.txt"] = file("r"),
            ["config.json.migrated.txt"] = file("r"), ["marks.json.migrated.txt"] = file("r"),
            ["horde-seq-1.txt.migrated.txt"] = file("r") }, seq = 42, marks = {} },
        { name = "the state of the new config dropped out of the history", world = full, old = OLDER, new = { ["config.json"] = B },
            seq = 42, marks = ada, kept = B },
        { name = "a full history and a new config edited by hand: the settings in effect win, the edit is kept", world = full, old = OLDER,
            new = { ["config.json"] = settings(7) }, seq = 42, marks = ada, kept = settings(7) },
        { name = "a full history and a new config cut short", world = full, old = OLDER,
            new = { ["config.json"] = torn("{", '  "exch') }, seq = 42, marks = ada },
        { name = "a season length in the history", world = season, old = OLDER, new = { ["config.json"] = B }, seq = 42, marks = ada, kept = B },
        { name = "an earlier state with an empty group", world = odd, old = OLDER, new = { ["config.json"] = odd1 }, seq = 42, marks = ada, kept = odd1 },
        { name = "an earlier state with a decimal in a preset", world = odd, old = OLDER, new = { ["config.json"] = odd2 }, seq = 42, marks = ada, kept = odd2 },
        { name = "an earlier state in an old shape", old = OLDER, new = { ["config.json"] = split }, seq = 42, marks = ada, kept = split },
        { name = "the streak rewards emptied by hand", old = OLDER, new = { ["config.json"] = noStreak }, perDay = 100, seq = 42, marks = ada,
            check = streakOff },
        { name = "the streak rewards emptied in the panel, the new config from before that", world = off, old = OLDER,
            new = { ["config.json"] = file("{}") }, perDay = 100, seq = 42, marks = ada, kept = file("{}"), check = streakOff },
        { name = "the kinds of a preset emptied by hand", world = odd, old = OLDER, new = { ["config.json"] = plain }, perDay = 100, seq = 42,
            marks = ada, check = function(q) return Q.Store.isEmpty(q.Config.get().hordes.presets.p2.kinds) end },
        { name = "a history from before the paid tiers", world = moved, old = OLDER, new = { ["config.json"] = paid800 }, perDay = 100, seq = 42,
            marks = ada, kept = paid800, check = function(q) return q.Config.get().hordes.paid.tiers[1].pts == 900 end },
        { name = "only old, with a typo", old = files(typo), seq = 42, marks = both, bad = typo, crash = true },
        { name = "typos in both, of one size", old = files(typo), new = { ["config.json"] = typo9 }, seq = 42, marks = both, bad = typo },
        { name = "a new config cut short, a typo in the old one", world = full, old = files(typo), new = { ["config.json"] = torn("{", '  "exch') },
            seq = 42, marks = both, bad = typo, crash = true },
        { name = "a new config cut short, the old one edited by hand", world = full, old = files(settings(7)),
            new = { ["config.json"] = torn("{", '  "exch') }, seq = 42, marks = both, kept = settings(7), crash = true },
        { name = "only old, its events empty", old = { [ev] = file() }, seq = 1, marks = {}, crash = true },
        { name = "the new config is a list", old = OLDER, new = { ["config.json"] = file("[]") }, seq = 42, marks = ada },
        { name = "the new config has a value out of range", old = OLDER, new = { ["config.json"] = settings(-4) }, seq = 42, marks = ada },
        { name = "new events empty, no old file", new = { [ev] = file() }, seq = 1, marks = {} },
        { name = "new events empty with a receipt", old = OLD, new = { [ev] = file(), [ev .. ".migrated.txt"] = file("r") }, seq = 42, marks = ada },
    }

    local runs, marksLost = 0, 0
    -- what is wrong after a start (after a crash at operation kill: after the start that follows), the operations it took
    local function run(c, kill, how)
        runs = runs + 1
        T.gmd, T.files = T.deepcopy(c.world or world), {}
        for p, f in pairs(c.old or {}) do T.files[old(p)] = T.deepcopy(f) end
        for p, f in pairs(c.new or {}) do T.files[new(p)] = T.deepcopy(f) end
        local before = T.deepcopy(T.files)
        ops, killAt, mode, hit = 0, kill, how, nil
        local q
        local function session(tag)
            q = boot()
            points(q, tag)
            local flushed = q.EventLog.flush()
            q.Hordes.markOf("Ada")
            die(q, "Zed")
            return flushed, plan(q)
        end
        local acked, issued
        if kill then
            acked, issued = session("crashed")
            T.gmd, killAt = T.deepcopy(c.world or world), nil   -- the world goes back to its last save
        end
        local flushed, id = session("after")
        local used, bad = ops, {}
        local function want(ok, what) if not ok then bad[#bad + 1] = what end end
        want(not acked or has(T.files[new(ev)], '"ref":"crashed"'), "a row reported as written before the crash is gone")
        want(id and id > (issued or 0), "horde id " .. tostring(id) .. " after " .. tostring(issued))
        if not kill then want(id == c.seq, "horde id " .. tostring(id)) end
        local function set() return q.Config.get().exchange.perDay end
        -- config.json and marks.json are rewritten in place. A crash inside that write, with no old file to go back to: the
        -- settings hold and the panel names the line; the marks (24 h at most) are gone.
        local inPlace = kill and how ~= "none" and hit
        local cut = inPlace == new("config.json") and q.Config.file.status.why == "json"
            and (not before[old("config.json")] or before[new("config.json.migrated.txt")] ~= nil)
        want(flushed and #q.EventLog.buffer == 0, "events not written")
        local perDay = c.perDay or 5
        local function kept(f, kind)   -- a crash inside the first copy leaves it cut short: the whole one is the second
            for _, n in ipairs({ "", ".2", ".3" }) do
                local copy = T.files[new("config.json" .. n .. (kind or ".kept") .. ".txt")]
                if copy and not copy.torn and text(copy) == text(f) then return true end
            end
        end
        if kill and c.edit and kept(c.edit) then perDay = 5 end
        want(not c.check or c.check(q), "the settings")
        want(not c.bad or kept(c.bad, ".bad"), "the broken config is not kept whole")
        want(set() == perDay, "perDay " .. tostring(set()))
        want(q.Config.file.status.ok or cut, "config status " .. tostring(q.Config.file.status.why))
        if c.kept then want(kept(c.kept), "the unused config is not kept") end
        want(id and id >= c.seq, "horde id " .. tostring(id))
        -- 0.11.1 stops at two files without one
        for _, p in ipairs({ ev, "config.json", "marks.json", "horde-seq-1.txt", "horde-seq-2.txt" }) do
            local r, first = T.files[new(p .. ".migrated.txt")], T.files[new(p)] and T.files[new(p)].lines[1]
            local whole = before[new(p .. ".migrated.txt")]
            whole = whole and text(whole) or new(p) .. (p == ev and "\t1\t" .. tostring(q.Util.hash(first or "")) or "\t0\t0")
            want(not T.files[old(p)] or not T.files[new(p)] or r and not r.torn and text(r) == whole, "no receipt: " .. p)
        end
        for u, k in pairs(c.marks) do
            local m = q.Hordes.markOf(u)
            if inPlace == new("marks.json") and m == nil then marksLost = marksLost + 1
            else want(m and m.key == k, "mark " .. u .. " " .. tostring(m and m.key)) end
        end
        for p, f in pairs(before) do
            if string.sub(p, 1, 4) == "Lua/" then want(T.files[p] and text(T.files[p]) == text(f), "old file changed: " .. p) end
        end
        for _, row in ipairs({ row1, row2, row3 }) do
            if has(before[old(ev)], row) or has(before[new(ev)], row) then
                want(has(T.files[old(ev)], row) or has(T.files[new(ev)], row), "row lost " .. row)
            end
        end
        want(has(T.files[new(ev)], '"ref":"after"'), "today's row not in the new file")
        local rev = q.Store.root().config.rev
        q = boot()
        want(q.Store.root().config.rev == rev and set() == perDay and (q.Config.file.status.ok or cut),
            "the next start changed settings")
        return bad, used
    end

    T.section("upgrade: old and new files at the first start")
    local every = arg and arg[1]
    for _, c in ipairs(cases) do
        local bad, used = run(c)
        T.check(#bad == 0, c.name .. (#bad > 0 and ": " .. table.concat(bad, "; ") or ""))
        if c.crash or every then
            for _, how in ipairs({ "none", "empty", "half" }) do
                local worst = {}
                for k = 1, used + 1 do   -- the last one: every write is done, only the world goes back
                    local b = run(c, k, how)
                    if #b > 0 then worst[#worst + 1] = "at " .. k .. " " .. tostring(hit) .. ": " .. table.concat(b, "; ") end
                end
                T.check(#worst == 0, "  a crash at each of its " .. used .. " file operations, " .. how
                    .. (#worst > 0 and "\n      " .. table.concat(worst, "\n      ") or ""))
            end
        end
    end
    io.write("  " .. runs .. " starts, " .. marksLost .. " marks gone with a crash inside the write of marks.json\n")

    T.section("upgrade: a file the new folder does not take, one that is locked, one that is not text")
    local function start(oldFiles, newFiles, denied)
        T.gmd, killAt, deny, T.files = T.deepcopy(world), nil, denied or {}, {}
        for p, f in pairs(oldFiles) do T.files[old(p)] = T.deepcopy(f) end
        for p, f in pairs(newFiles) do T.files[new(p)] = T.deepcopy(f) end
        return boot()
    end
    local function minute(q)
        T.advance(61000)
        q.Config.fileTick(T.now)
        q.EventLog.flush()
        T.square = function() return nil end   -- nobody near the corpses: a mark is not looked for, so none goes
        q.Hordes.markTick(T.now)
        T.square = nil
    end
    for _, name in ipairs({ ev, "config.json", "marks.json", "horde-seq-1.txt" }) do
        local q = start(OLD, {}, { [new(name)] = true })
        points(q, "held"); q.EventLog.flush()
        die(q, "Zed")
        plan(q)
        deny = {}
        minute(q)
        T.check(#q.EventLog.buffer == 0 and has(T.files[new(ev)], row1) and q.Config.file.status.ok and plan(q) ~= nil
            and has(T.files[new("marks.json")], '"Zed"') and has(T.files[new("marks.json")], '"Ada"'), "not written at first: " .. name .. " is there a minute later")
    end

    local lock = {}
    for p in pairs(OLD) do lock[old(p)] = true end
    local bootReal = T.boot
    T.boot = function(o)   -- locked before the first look
        local place = o.beforeStart
        o.beforeStart = function() place(); T.unreadable = lock end
        return bootReal(o)
    end
    local q = start(files(E), {})
    T.boot = bootReal
    local bo = T.player{ name = "Bo" }
    points(q, "lock"); q.EventLog.flush()
    T.advance(200000); q.EventLog.flush()
    die(q, "Zed")
    T.check(#q.EventLog.buffer == 1 and plan(q) == nil and T.files[new(ev)] == nil and T.files[new("marks.json")] == nil,
        "old files locked: held in memory, no new file hides them")
    die(q, "Ada")
    T.advance(q.Hordes.MARK_WAIT_MS)
    q.Hordes.markTick(T.now)   -- both corpses are nowhere
    T.check(q.Hordes.markOf("Ada") == nil, "a mark goes while the file is locked")
    die(q, "Zed")
    q.Config.apply({ { op = "set", path = "exchange.perDay", value = 9 } }, "t", "admin")
    T.check(q.Config.file.status.why == "read" and T.files[new("config.json")] == nil, "a panel change meanwhile does not hide the old config.json")
    T.unreadable = {}
    T.clearOutbox(bo)
    minute(q)
    local told = T.lastOf(bo, "corpseMark")
    T.check(told and told.mark and told.mark.key == "b1", "the lock gone: a player already online gets the mark from the file")
    T.check(q.Config.get().exchange.perDay == 9 and q.Config.file.status.ok and has(T.files[new("config.json")], '"perDay": 9'),
        "the lock gone: the panel change stays, the older file is not used")
    die(q, "Yan")
    local marks = T.files[new("marks.json")]
    T.check(#q.EventLog.buffer == 0 and has(T.files[new(ev)], row1) and plan(q) == 42 and has(marks, '"b1"') and has(marks, '"Zed"')
        and has(marks, '"Yan"') and not has(marks, '"Ada"') and T.files[new("marks.json.migrated.txt")],
        "the lock gone: old events, marks and ids are there, with what came and went in between")

    -- not text: a byte that is no UTF-8 reads as U+FFFD (a crash cut a character, another program wrote it)
    local fail
    function ms:reader(p)
        local r = T.storage:reader(p)
        local real = r and r.readLine
        if r then
            r.readLine = function()
                if fail == p then return end   -- no value: readLine threw
                local line = real()
                return line and (string.gsub(line, "\255", "\239\191\189")) or nil
            end
        end
        return r
    end
    local cutText = "cut\255"
    local damaged = { [ev] = file(row3, cutText), [part(2)] = file(row3, cutText), ["config.json"] = file("{ " .. cutText),
        ["marks.json"] = file("[ " .. cutText) }
    for _, name in ipairs({ "config.json", "marks.json", ev }) do
        fail = new(name)
        q = start(OLDER, { [name] = files(E)[name] })
        points(q, "wait"); q.EventLog.flush(); q.Hordes.markOf("Ada")
        T.check(T.files[new(name .. ".bad.txt")] == nil and T.files[new(part(2))] == nil and text(T.files[new(name)]) == text(files(E)[name]),
            "a read that breaks off proves nothing: left alone, " .. name)
        fail = nil
        minute(q)
        T.check(#q.EventLog.buffer == 0 and q.Config.file.status.ok and q.Hordes.markOf("Ada").key == "a1", "  a minute later it is used")
    end
    q = start(damaged, {})
    points(q, "on")
    for _ = 1, 3 do q.EventLog.flush() end
    T.check(T.files[new(ev)] == nil and has(T.files[new(part(3))], '"on"'), "old day files that are not text: the day goes on in a new one")
    q = start(OLDER, damaged)
    for i = 1, 4 do points(q, "e" .. i); q.EventLog.flush() end
    T.check(#q.EventLog.buffer == 0 and has(T.files[new(part(3))], '"e1"') and has(T.files[new(part(3))], '"e4"') and #T.files[new(ev)].lines == 2,
        "events and events-2 are not text: left alone, the day goes on in a third file at once")
    T.check(q.Config.get().exchange.perDay == 5 and q.Config.file.status.ok and text(T.files[new("config.json.bad.txt")]) == "{ " .. cutText,
        "config is not text: kept beside, the settings in effect stay")
    local m = q.Hordes.markOf("Ada")
    T.check(m and m.key == "a1" and text(T.files[new("marks.json.bad.txt")]) == "[ " .. cutText, "marks are not text: kept beside, the old list is used")
    -- both reads break off while the old file is compared with a copy of the same size: that does not make them the same
    local looks = 0
    function ms:reader(p)
        local r = T.storage:reader(p)
        if p == new("config.json") then looks = looks + 1 end
        if r and (p == new("config.json.kept.txt") or p == new("config.json") and looks == 2) then r.readLine = function() end end
        return r
    end
    q = start({ ["config.json"] = settings(7) }, { ["config.json.kept.txt"] = settings(3) })
    ms.reader = nil
    T.check(q.Config.get().exchange.perDay == 5 and text(T.files[new("config.json.2.kept.txt")]) == text(settings(7)),
        "an old config that cannot be compared with the copy beside it: kept as well")

    -- a copy kept before stays; the note on the History tab goes with the files
    q = start(OLDER, { ["config.json"] = B, ["config.json.kept.txt"] = settings(8) })
    T.check(text(T.files[new("config.json.kept.txt")]) == text(settings(8)) and text(T.files[new("config.json.2.kept.txt")]) == text(B),
        "a second unused config is kept under a name of its own")
    local admin = T.player{ name = "admin", admin = true }
    T.check(T.cmd(admin, "admin", { op = "cfg.get" }).file.kept == true, "the panel is told")
    T.files[new("config.json.kept.txt")] = nil
    T.check(T.cmd(admin, "admin", { op = "cfg.get" }).file.kept == true, "one of them deleted by the owner: the note stays")
    T.files[new("config.json.2.kept.txt")] = nil
    T.check(T.cmd(admin, "admin", { op = "cfg.get" }).file.kept == nil, "both deleted: the note goes")

    q = start({ ["config.json"] = typo }, {}, { [new("config.json")] = true })
    for _ = 1, 3 do minute(q) end
    T.check(not q.Config.file.status.ok and T.files[new("config.json.bad.txt")] and not T.files[new("config.json.2.bad.txt")],
        "config.json takes nothing for minutes: the broken old one is copied once")

    -- the new folder's empty day file cannot be deleted: the day goes on in it, with a receipt 0.11.x takes
    local delete = ms.delete
    function ms:delete(p) return p ~= new(ev) and delete(self, p) end
    q = start(OLD, { [ev] = file() })
    points(q, "in"); q.EventLog.flush()
    ms.delete = delete
    T.check(#q.EventLog.buffer == 0 and has(T.files[new(ev)], '"in"')
        and text(T.files[new(ev .. ".migrated.txt")]) == new(ev) .. "\t1\t" .. tostring(q.Util.hash(T.files[new(ev)].lines[1])),
        "an empty day file that cannot be deleted: used, and marked as looked at")

    -- its receipt cannot be written (a restart between or not): it follows once it can, with the first row; a blank one
    -- does not count
    local receipt = new(ev .. ".migrated.txt")
    for _, blank in ipairs({ false, true }) do
        q = start({ [ev] = file() }, blank and { [ev .. ".migrated.txt"] = file("") } or {}, { [receipt] = true })
        points(q, "r1"); points(q, "r2"); q.EventLog.flush()
        if blank then q = boot() end
        points(q, "r3"); q.EventLog.flush()
        local rows = T.files[new(ev)].lines
        T.check(#rows == 3 and (not T.files[receipt] or text(T.files[receipt]) == ""), "the receipt of a day file cannot be written: the rows are")
        deny = {}
        points(q, "r4"); q.EventLog.flush()
        T.check(#rows == 4 and text(T.files[receipt]) == new(ev) .. "\t1\t" .. tostring(q.Util.hash(rows[1])), "  it follows once it can")
    end
    -- the disk takes its text but not the line end
    local plain = ms.writer
    function ms:writer(p)
        local w = plain(self, p)
        if w and p == receipt then
            local close = w.close
            w.close = function(...) T.files[receipt].torn = true; return close(...) end
        end
        return w
    end
    q = start({ [ev] = file() }, {})
    points(q, "l1"); q.EventLog.flush()
    ms.writer = plain
    T.check(T.files[receipt].torn, "a receipt without its line end")
    points(q, "l2"); q.EventLog.flush()
    T.check(not T.files[receipt].torn and text(T.files[receipt]) == new(ev) .. "\t1\t" .. tostring(q.Util.hash(T.files[new(ev)].lines[1])),
        "  is written again")
    -- the day file goes away between the read back and the receipt, and comes back: no row of it is written over
    q = start({ [ev] = file() }, {})
    waits(q, "g1"); waits(q, "g2")
    local exists, looked = fileExists, 0
    function fileExists(p)
        if string.sub(p, -#new(ev)) == new(ev) and not string.find(p, "/Lua/", 1, true) and T.files[new(ev)] then
            looked = looked + 1
            if looked == 2 then return false end   -- 1: the read back, 2: the receipt
        end
        return exists(p)
    end
    q.EventLog.flush()
    fileExists = exists
    T.check(looked >= 2 and #T.files[new(ev)].lines == 2 and has(T.files[new(ev)], '"g2"'), "a day file away for a moment is not written over")

    -- the old hordes keys: the file is written again only at a start whose world has its settings
    local shape = '{ "exchange": { "perDay": 7 }, "hordes": { "split": 1 } }'
    q = start(OLDER, { ["config.json"] = file(shape) })
    T.check(q.Config.get().exchange.perDay == 7 and text(T.files[new("config.json")]) == shape, "an edit in an old shape is used as it is")
    local saved = T.deepcopy(T.gmd)
    T.gmd = T.deepcopy(world)
    q = boot()
    T.check(q.Config.get().exchange.perDay == 7 and text(T.files[new("config.json")]) == shape, "  a crash before the world was saved: still as it is")
    T.gmd = T.deepcopy(world)
    T.boot = function(o) o.beforeStart = function() T.unreadable = { [new("config.json")] = true } end; return bootReal(o) end
    q = boot()
    T.boot = bootReal
    T.check(q.Config.file.status.why == "read" and q.Config.get().exchange.perDay == 5, "  again, and it cannot be read at the start")
    T.unreadable = {}
    minute(q)
    T.check(q.Config.get().exchange.perDay == 7 and text(T.files[new("config.json")]) == shape, "  read a minute later: used, still as it is")
    T.gmd = saved
    q = boot()
    T.check(q.Config.get().exchange.perDay == 7 and q.Config.file.status.ok and not has(T.files[new("config.json")], "split"),
        "  and brought into shape once the world has it")

    -- the copy breaks off: nothing deleted, no half copy, both streams closed (Windows keeps an open file locked)
    q = start(OLD, { ["horde-seq-1.txt"] = file("42"), ["horde-seq-2.txt"] = file("x") })
    local open = 0
    local function counted(s) open = open + 1; local close = s.close; s.close = function(...) open = open - 1; return close(...) end; return s end
    function ms:dataInput(p)
        local s = T.storage:dataInput(p)
        if s then counted(s).transferTo = function() error("disk full") end end
        return s
    end
    local output = ms.dataOutput
    function ms:dataOutput(p) return counted(T.storage:dataOutput(p)) end
    T.check(plan(q) == nil and open == 0 and has(T.files[new("horde-seq-2.txt")], "x") and T.files[new("horde-seq-2.txt.bad.txt")] == nil,
        "an id file that cannot be put aside: no horde on a guess, nothing deleted, every stream closed")
    ms.dataInput, ms.dataOutput = nil, output
    -- the old folder has a file of the name the copy would get, as large as the copied one: that is no copy
    T.files[old("horde-seq-2.txt.bad.txt")] = file("o")
    deny = { [new("horde-seq-2.txt.bad.txt")] = true }
    T.check(plan(q) == nil and has(T.files[new("horde-seq-2.txt")], "x"), "a file of the same name in the old folder is not taken for the copy")
    deny = {}
    T.check(plan(q) == 43, "once it can: the next id")

    -- a day file that appears, or goes, behind the mod's back: noticed, the rows wait and then go on in what is there
    q = start({}, {})
    waits(q, "first"); deny = { [new(ev)] = true }; q.EventLog.flush(); deny = {}
    T.files[new(ev)] = file(row3)
    q.EventLog.flush(); minute(q)
    T.check(#q.EventLog.buffer == 0 and has(T.files[new(ev)], row3) and has(T.files[new(ev)], '"first"'), "a day file made by someone else: the rows go after what it has")

    q = start({}, { [ev] = file(row3) })
    points(q, "a"); q.EventLog.flush()
    for _, state in pairs(q.EventLog.journals) do state.max = 3 end
    for i = 1, 3 do waits(q, "f" .. i) end
    q.EventLog.flush(); q.EventLog.flush()
    T.check(#q.EventLog.buffer == 0 and #T.files[new(part(2))].lines == 3, "a full day file: the day goes on in a second one")
    q = start({}, { [ev] = file(row3) })
    points(q, "a")
    for _, state in pairs(q.EventLog.journals) do state.max = 2 end
    points(q, "b"); q.EventLog.flush()
    T.check(#q.EventLog.buffer == 0 and #T.files[new(ev)].lines == 2 and has(T.files[new(part(2))], '"b"'), "  full with a row not read back yet: that one is not written again")

    getModStorage = origStorage
end
