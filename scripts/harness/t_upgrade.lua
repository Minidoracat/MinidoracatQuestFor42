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
        { name = "both the same", old = OLD, new = OLD, seq = 42, marks = both },
        { name = "both differ, config older than the world (0.11.1 had stopped)", old = OLDER, new = { [ev] = file(row3),
            ["config.json"] = B, ["marks.json"] = file(marksNew), ["horde-seq-1.txt"] = file("42") }, seq = 43,
            marks = { Bo = "b2", Cy = "c1" }, kept = B },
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
            return flushed
        end
        if kill then
            session("crashed")
            T.gmd, killAt = T.deepcopy(c.world or world), nil   -- the world goes back to its last save
        end
        local flushed = session("after")
        local used, bad = ops, {}
        local function want(ok, what) if not ok then bad[#bad + 1] = what end end
        local function set() return q.Config.get().exchange.perDay end
        -- config.json and marks.json are rewritten in place. A crash inside that write, with no old file to go back to: the
        -- settings hold and the panel names the line; the marks (24 h at most) are gone.
        local inPlace = kill and how ~= "none" and hit
        local cut = inPlace == new("config.json") and q.Config.file.status.why == "json"
        want(flushed and #q.EventLog.buffer == 0, "events not written")
        want(set() == (c.perDay or 5), "perDay " .. tostring(set()))
        want(q.Config.file.status.ok or cut, "config status " .. tostring(q.Config.file.status.why))
        if c.kept then want(text(T.files[new("config.json.kept.txt")]) == text(c.kept), "the unused config is not kept") end
        local id = plan(q)
        want(id and id >= c.seq, "horde id " .. tostring(id))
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
        want(q.Store.root().config.rev == rev and set() == (c.perDay or 5) and (q.Config.file.status.ok or cut),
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
                for k = 1, used do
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
    local q = start(OLD, {})
    T.boot = bootReal
    points(q, "lock"); q.EventLog.flush()
    T.advance(200000); q.EventLog.flush()
    die(q, "Zed")
    T.check(#q.EventLog.buffer == 1 and plan(q) == nil and T.files[new(ev)] == nil and T.files[new("marks.json")] == nil,
        "old files locked: held in memory, no new file hides them")
    q.Config.apply({ { op = "set", path = "exchange.perDay", value = 9 } }, "t", "admin")
    T.check(q.Config.file.status.why == "read" and T.files[new("config.json")] == nil, "a panel change meanwhile does not hide the old config.json")
    T.unreadable = {}
    minute(q)
    T.check(q.Config.get().exchange.perDay == 9 and q.Config.file.status.ok and has(T.files[new("config.json")], '"perDay": 9'),
        "the lock gone: the panel change stays, the older file is not used")
    die(q, "Yan")
    local marks = T.files[new("marks.json")]
    T.check(#q.EventLog.buffer == 0 and has(T.files[new(ev)], row1) and plan(q) == 42 and has(marks, '"Ada"') and has(marks, '"Zed"')
        and has(marks, '"Yan"'), "the lock gone: old events, marks and ids are there, with what came in between")

    -- the bytes open, the text reader refuses them (a crash cut a character)
    local broken = { [new(ev)] = true, [new(part(2))] = true, [new("config.json")] = true, [new("marks.json")] = true }
    function ms:reader(p)
        local f = T.files[p]
        if broken[p] and f and has(f, "cut") then return nil end
        return T.storage:reader(p)
    end
    q = start(OLDER, { [ev] = file(row3, "cut"), [part(2)] = file(row3, "cut"), ["config.json"] = file("{ cut"), ["marks.json"] = file("[ cut") })
    for i = 1, 4 do points(q, "e" .. i); q.EventLog.flush() end
    T.check(#q.EventLog.buffer == 0 and has(T.files[new(part(3))], '"e1"') and has(T.files[new(part(3))], '"e4"') and #T.files[new(ev)].lines == 2,
        "events and events-2 are not text: left alone, the day goes on in a third file at once")
    T.check(q.Config.get().exchange.perDay == 5 and q.Config.file.status.ok and text(T.files[new("config.json.bad.txt")]) == "{ cut",
        "config is not text: kept beside, the settings in effect stay")
    local m = q.Hordes.markOf("Ada")
    T.check(m and m.key == "a1" and text(T.files[new("marks.json.bad.txt")]) == "[ cut", "marks are not text: kept beside, the old list is used")
    ms.reader = nil

    -- the copy breaks off: nothing deleted, no half copy, both streams closed (Windows keeps an open file locked)
    q = start(OLD, { ["horde-seq-1.txt"] = file("42"), ["horde-seq-2.txt"] = file("x") })
    local open = 0
    local function counted(s) open = open + 1; local close = s.close; s.close = function(...) open = open - 1; return close(...) end; return s end
    function ms:dataInput(p)
        local s = T.storage:dataInput(p)
        if s then counted(s).transferTo = function() error("disk full") end end
        return s
    end
    function ms:dataOutput(p) return counted(T.storage:dataOutput(p)) end
    T.check(plan(q) == nil and open == 0 and has(T.files[new("horde-seq-2.txt")], "x") and T.files[new("horde-seq-2.txt.bad.txt")] == nil,
        "an id file that cannot be put aside: no horde on a guess, nothing deleted, every stream closed")
    ms.dataInput, ms.dataOutput = nil, nil
    T.check(plan(q) == 43, "once it can: the next id")

    q = start({}, { [ev] = file(row3) })
    points(q, "a"); q.EventLog.flush()
    for _, state in pairs(q.EventLog.journals) do state.max = 3 end
    for i = 1, 3 do points(q, "f" .. i) end
    q.EventLog.flush(); q.EventLog.flush()
    T.check(#q.EventLog.buffer == 0 and #T.files[new(part(2))].lines == 3, "a full day file: the day goes on in a second one")

    getModStorage = origStorage
end
