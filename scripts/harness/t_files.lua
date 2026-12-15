-- RC4 reads the first existing file, but never appends to the fallback. Keep each physical root observable.
return function(T)
    local root, dir = "mod_storage/minidoracatquestfor42/", "MinidoracatQuest/servertest/"
    local id, cfg = dir .. "identity.txt", dir .. "config.json"
    local a, b = "1\tbind\tAda\t76561198000000032\tLOGIN\t100", "1\tbind\tBo\t76561198000000096\tNEWGAME\t200"
    local function file(...) return { lines = {...}, eol = "\r\n" } end
    local function old(path) return "Lua/" .. path end
    local function new(path) return root .. path end
    local function selected(path) return T.files[new(path)] and new(path) or old(path) end
    local fault, ms = {}, {}
    function ms:exists(path) return T.files[selected(path)] ~= nil end
    function ms:reader(path)
        local reader = T.fileReader(selected(path))
        if reader and fault.decode == path then
            local nextLine = reader.readLine
            function reader:readLine()
                local line = nextLine()
                if line then return (line:gsub("\255", "\239\191\189")) end
                return nil
            end
        end
        if reader and fault.interrupt == path then
            local nextLine, first = reader.readLine, true
            function reader:readLine()
                if first then first = false; return nextLine() end
                return
            end
        end
        return reader
    end
    function ms:dataInput(path)
        if fault.blind then return nil end
        local input = T.fileInput(selected(path))
        if input and fault.shortSkip then
            input.skipBytes = function(_, n) return n - 1 end
        end
        return input
    end
    function ms:writer(path)
        local w = T.fileWriter(new(path), false)
        if w then T.files[new(path)].eol = "\r\n" end
        if w and fault.truncate == path then
            local emit = w.writeln
            function w:writeln(line)
                if #T.files[new(path)].lines == 0 then emit(self, line:match("^[^\n]+")) end
            end
        end
        return w
    end
    function ms:appender(path)
        if fault.deny == path then return nil end
        local w = T.fileWriter(new(path), true)
        local emit, f = w.writeln, T.files[new(path)]
        f.eol = "\r\n"
        function w:writeln(line)
            if fault.limit == 0 then return end
            if fault.limit then fault.limit = fault.limit - 1 end
            if fault.torn then f.torn = true; line = line:sub(1, 8) end
            emit(self, line)
            if fault.lostAck then fault.blind = true end
            if fault.shortAck then fault.shortSkip = true end
        end
        if fault.close then w.close = function() error("close failed") end end
        return w
    end
    local origStorage, origCache, origExists = getModStorage, getMyDocumentFolder, fileExists
    function getModStorage() return ms end
    function getMyDocumentFolder() return "cache" end
    function fileExists(path)
        if fault.unknown == path then return nil end
        return T.files[path:match("^cache/(.*)$")] ~= nil
    end
    local function boot(files, setup)
        return T.boot { steam = true, keepFiles = not files, keepGmd = not files, beforeStart = function()
            if files then T.files = files end
            if setup then setup() end
        end }
    end
    T.section("files: old-only, two restarts, settings and events")
    local config = '{ "exchange": { "perDay": 7 } }'
    local Q = boot({ [old(id)] = file(a,b), [old(cfg)] = file(config) })
    local rev = Q.Store.root().config.rev
    local log = Q.EventLog
    log.write("points", "Ada", { ref = "C", n = 1 })
    local ev = dir .. "events-" .. log.buffer[1].day .. ".json"
    local one, two = '{"t":1,"k":"A"}', '{"t":2,"k":"B"}'
    T.files[old(ev)] = file(one, two)
    T.check(log.flush() and #T.files[new(ev)].lines == 4, "same day: A, B, settings event and C")
    for i = 1, 2 do
        Q = boot()
        T.check(Q.Store.root().config.rev == rev and Q.Config.get().exchange.perDay == 7
            and T.files[new(cfg)].lines[1] == config, "migration and restarts do not churn config revisions")
        T.check(not T.files[new(id)] and #T.files[old(id)].lines == 2, "the retired journal stays in its original location")
        Q.EventLog.write("points", "Ada", { ref = "restart" .. i })
        T.check(Q.EventLog.flush() and #T.files[new(ev)].lines == 4+i and #T.files[old(ev)].lines == 2,
            "one more event per boot, no merge of the old copy")
    end
    local function poll()
        T.advance(Q.Config.POLL_MS); Q.Config.fileTick(T.now)
    end
    T.files[old(cfg)] = file('{"exchange":{"perDay":2}}')
    T.files[new(cfg)] = file('{"exchange":{"perDay":8}}')
    poll()
    T.check(Q.Config.get().exchange.perDay == 8 and Q.Config.file.status.ok, "only the active root is polled")
    T.unreadable[new(cfg)] = true; poll()
    T.check(Q.Config.file.status.why == "read" and not Q.Config.file.status.conflict,
        "a temporary read error on a migrated file is not a conflict")
    T.unreadable[new(cfg)] = nil; poll()
    T.check(Q.Config.file.status.ok, "recovery even when the text is unchanged")
    T.files[new(cfg)] = file("[]"); poll()
    T.check(Q.Config.file.status.why == "json" and Q.Config.get().exchange.perDay == 8, "an array must not reset the settings")
    T.files[new(cfg)] = nil; poll()
    T.check(Q.Config.file.status.why == "read" and Q.Config.get().exchange.perDay == 8 and not T.files[new(cfg)], "a missing migrated file cannot resurrect old overrides")
    T.section("files: unsafe input and incomplete adoption")
    for _, f in ipairs({ { interrupt = ev }, { unknown = "cache/" .. new(ev) }, { truncate = ev } }) do
        fault = f
        Q = boot({ [old(ev)] = file(one, two) })
        Q.EventLog.write("points", "Ada", {})
        T.check(not Q.EventLog.flush() and not T.files[new(ev .. ".migrated.txt")], "a partial or unknown journal is not adopted")
    end
    fault = { decode = ev }
    Q = boot({ [old(ev)] = file(one, (two:gsub("B", "B\255"))) })
    Q.EventLog.write("points", "Ada", {})
    T.check(not Q.EventLog.flush() and not T.files[new(ev)], "invalid event bytes are not silently replaced")
    fault = {}
    Q = boot({ [old(cfg)] = file(config) }, function() T.unreadable[old(cfg)] = true end)
    T.check(Q.Config.file.status.legacy and Q.Config.file.status.why == "read" and not T.files[new(cfg)],
        "an unreadable old file points to the old repair location")
    Q = boot({ [old(cfg)] = file("{") })
    T.check(Q.Config.file.status.legacy and not T.files[new(cfg)], "invalid old settings stay at the repair location")
    local applied, change = Q.Config.apply({ { op = "set", path = "exchange.min", value = 12 } }, "test", "admin")
    local status = Q.Config.file.status
    T.check(applied and status.legacy and status.why == "json" and status.line == 1,
        "panel changes do not mask the old file's syntax error")
    local undone = Q.Config.undo(change, "admin")
    poll()
    T.check(undone and Q.Config.file.status.line == 1 and not T.files[new(cfg)], "undo preserves the repair hint too")
    T.files[old(cfg)] = file(config); poll()
    T.check(Q.Config.file.status.ok and T.files[new(cfg)].lines[1] == config, "repair by owner then adopt")
    T.check(Q.Store.readLines(cfg, 0) == false, "an extra row is an error, not a prefix")
    Q = boot({ [old(cfg)] = file(config), [new(cfg)] = file("{}") })
    Q.Config.apply({ { op = "set", path = "exchange.min", value = 12 } }, "test", "admin")
    T.check(Q.Config.file.status.conflict and Q.Config.file.status.why == "read" and T.files[new(cfg)].lines[1] == "{}",
        "panel flags a conflict and cannot overwrite either root")
    Q.Report.start(T.now); for _ = 1, Q.Contract.SHARDS do Q.Report.tick(T.now) end
    fault.truncate = dir .. "report-" .. Q.Clock.dayKey(T.now) .. ".json"
    local out, err = Q.Report.export(T.now)
    T.check(not out and err == "FILE_ERROR" and T.files[new(fault.truncate)].lines[1] == "{", "a truncated report is not success")

    T.section("files: corpse marks and horde ids across an upgrade")
    local marks = dir .. "marks.json"
    local seq1, seq2 = dir .. "horde-seq-1.txt", dir .. "horde-seq-2.txt"
    local mark = '{"u":"Ada","key":"old","at":123,"x":1,"y":2,"z":0}'
    local function plan()
        local h = Q.Util.copy(Q.Config.get().hordes)
        h.spots = { { x = 1, y = 2, z = 0, name = "fixture" } }
        return Q.Hordes.plan(h, T.now + 600000, "admin", { preset = "default", leadMin = 1, waitMin = 5 })
    end
    fault = {}
    Q = boot({ [old(marks)] = file("[" .. mark .. "]"), [old(seq1)] = file("60"), [old(seq2)] = file("59") })
    Q.Hordes.markDeath("Bob", T.player { name = "Bob" })
    T.check(plan().id == 61 and T.files[old(seq2)].lines[1] == "59", "first plan advances the higher old id")
    Q = boot()
    T.check(Q.Hordes.markOf("Ada").key == "old" and Q.Hordes.markOf("Bob") and plan().id == 62,
        "restart keeps both corpse marks and reads the latest id")
    Q = boot({ [old(marks)] = file("[" .. mark .. ",{}]"), [old(seq1)] = file("60"), [new(seq1)] = file("2") })
    Q.Hordes.markDeath("Bob", T.player { name = "Bob" })
    local cur, code = plan()
    T.check(not T.files[new(marks)] and not cur and code == "FILE_ERROR" and not T.files[new(seq2)],
        "invalid marks and an ambiguous id file are never overwritten")

    Q = boot({ [new(seq1)] = file("4294967294") })
    T.check(plan().id == 4294967295, "last representable rotation still uses the odd slot")
    Q = boot()
    cur, code = plan()
    T.check(not cur and code == "FILE_ERROR" and T.files[new(seq1)].lines[1] == "4294967294"
        and T.files[new(seq2)].lines[1] == "4294967295", "do not wrap the Kahlua rotation index")

    T.section("files: independently retry each day's unconfirmed suffix")
    fault = {}; Q = boot({}); log = Q.EventLog
    local function emit(ref) log.write("points", "Ada", { ref = ref }) end
    emit("same"); emit("same"); emit("尾"); fault.limit = 1
    T.check(not log.flush() and #log.buffer == 2, "the committed prefix is not retried")
    fault = {}; T.check(log.flush() and #T.files[new(ev)].lines == 3, "two identical events are distinct; CRLF and UTF-8 survive")
    emit("short"); fault.shortSkip = true
    T.check(not log.flush() and #T.files[new(ev)].lines == 3, "a short skip cannot authorize the next append")
    fault = {}; T.check(log.flush() and #T.files[new(ev)].lines == 4, "retry after a short skip")
    emit("ack"); fault.lostAck = true
    T.check(not log.flush() and #log.buffer == 1, "lost readback keeps the batch")
    fault = {}; T.check(log.flush() and #T.files[new(ev)].lines == 5, "lost readback is reconciled before resend")
    emit("close"); fault.close = true
    T.check(log.flush() and #T.files[new(ev)].lines == 6, "a close error after complete delivery is verified")
    fault = {}; emit("today"); fault.deny = ev; T.advance(86400000); emit("tomorrow")
    local nextDay = dir .. "events-" .. log.buffer[2].day .. ".json"
    T.check(not log.flush() and #log.buffer == 1 and #T.files[new(nextDay)].lines == 1, "a failed day does not hold the next day back")
    fault = {}; T.check(log.flush() and #T.files[new(ev)].lines == 7, "only yesterday retried")
    emit("partial"); fault.torn = true
    T.check(not log.flush(), "partial line not acknowledged")
    fault = {}; T.check(not log.flush() and #T.files[new(nextDay)].lines == 2, "no blind append onto a torn line")
    Q = boot({ [old(nextDay)] = file(one, "{") }); Q.EventLog.write("points", "Ada", {})
    T.check(not Q.EventLog.flush() and not T.files[new(nextDay)], "broken NDJSON never gets shadowed")
    T.files[old(nextDay)] = file(one, two)
    T.advance(60000)
    T.check(not Q.EventLog.flush() and not T.files[new(nextDay)], "confirmed damage backs off longer than a file lock")
    T.advance(540000)
    T.check(Q.EventLog.flush() and #T.files[new(nextDay)].lines == 3, "a repaired day resumes after backoff")
    Q = boot({ [old(nextDay)] = { lines = {one, two}, torn = true } })
    Q.EventLog.write("points", "Ada", {})
    T.check(Q.EventLog.flush() and #T.files[new(nextDay)].lines == 3 and T.files[new(nextDay)].lines[2] == two,
        "a complete last row without a newline survives migration")
    local state = Q.Store.journal(nextDay, 3, function() return true end)
    T.check(Q.Store.append(state, {one}) == 0 and #T.files[new(nextDay)].lines == 3, "at the read limit the next write must not make the journal unreadable")
    -- cut after the CR of CRLF: BufferedReader already ends the row there, a separator would add CR CR LF (an empty row)
    T.files[new(dir .. "events-cr.json")] = { lines = { one, two .. "\r" }, eol = "\r\n", torn = true }
    state = Q.Store.journal(dir .. "events-cr.json", 10, function() return true end)
    T.check(state and state.separator == false, "a file cut after CR is not given an extra line break")
    T.files[new(dir .. "events-cr.json")] = nil
    Q = boot({ [old(nextDay)] = file(one) })
    log = Q.EventLog
    T.unreadable[old(nextDay)] = true
    emit("held")
    T.check(not log.flush() and not T.files[new(nextDay)], "a temporary first read error does not shadow the log")
    T.unreadable[old(nextDay)] = nil
    T.advance(60000)
    T.check(log.flush() and #T.files[new(nextDay)].lines == 2, "the day recovers after the read error clears")
    emit("ack-short"); fault.shortAck = true
    T.check(not log.flush(), "an incomplete skip after writing leaves the batch pending")
    fault = {}; T.check(log.flush() and #T.files[new(nextDay)].lines == 3, "readback retries without duplicating the row")
    for _, ref in ipairs({ "same", "different" }) do
        Q = boot({}); log = Q.EventLog; log.MAX_BUFFER = 2
        emit("same"); fault.lostAck = true
        T.check(not log.flush(), "delivery unconfirmed before queue eviction")
        emit(ref); emit("last")
        fault = {}; log.flush()
        local rows = T.files[new(nextDay)].lines
        T.check(log.flush() and #rows == 3 and rows[2]:find(ref, 1, true) and rows[3]:find("last", 1, true),
            "an evicted delivery does not consume a newer row: " .. ref)
    end
    -- 0.10.0 on 42.23: getFileWriter appends land in the new root (ModStorage.java:175-185) and reads stop
    -- falling back once that file exists, so both roots end up with the same name and no receipt.
    T.section("files: the old release already ran on 42.23, then this version and a restart")
    fault = {}
    local c = "1\tbind\tCyd\t76561198000000160\tNEWGAME\t300"
    local three, newer = '{"t":3,"k":"C"}', '{ "exchange": { "perDay": 9 } }'
    local evDay = dir .. "events-" .. (string.gsub(Q.Clock.dayKey(T.now), "%-", "")) .. ".json"
    local shared = { id, evDay, cfg, marks }
    local function snapshot()
        local out = {}
        for _, p in ipairs(shared) do
            for _, k in ipairs({ old(p), new(p), new(p .. ".migrated.txt") }) do
                out[k] = T.files[k] and table.concat(T.files[k].lines, "\n") or false
            end
        end
        return out
    end
    local function same(x, y)
        for k, v in pairs(x) do if y[k] ~= v then return false end end
        return true
    end
    Q = boot({ [old(id)] = file(a, b), [new(id)] = file(c), [old(evDay)] = file(one, two), [new(evDay)] = file(three),
        [old(cfg)] = file(config), [new(cfg)] = file(newer), [old(marks)] = file("[" .. mark .. "]"),
        [new(marks)] = file("[]"), [old(seq1)] = file("60"), [new(seq2)] = file("61") })
    local before = snapshot()
    for i = 1, 2 do
        T.check(Q.Identity.principal(T.player { name = "Ada" }) == "Ada", "two conflicting legacy identity files do not block login")
        Q.EventLog.write("points", "Ada", { ref = "held" .. i })
        T.check(not Q.EventLog.flush() and #Q.EventLog.buffer >= 1, "boot " .. i .. ": the day's events wait in memory")
        Q.Hordes.markDeath("Bob", T.player { name = "Bob" })
        T.check(Q.Config.file.status.conflict and Q.Config.get().exchange.perDay ~= 9 and same(before, snapshot()),
            "boot " .. i .. ": settings flag the conflict; no shared name is written in either root")
        Q = boot()
    end
    T.check(plan().id == 62, "horde ids continue from the higher slot when each root holds a different one")
    local merged = T.deepcopy(T.files)   -- what scripts/upgrade_roots.py plan + apply leave behind
    merged[new(evDay)], merged[old(evDay)] = file(one, two, three), nil
    merged[old(cfg)], merged[old(marks)] = nil, nil
    Q = boot(merged)
    for i = 1, 2 do
        Q.EventLog.write("points", "Ada", { ref = "merged" .. i })
        local had, queued = #T.files[new(evDay)].lines, #Q.EventLog.buffer
        T.check(Q.EventLog.flush() and #T.files[new(evDay)].lines == had + queued and T.files[new(evDay)].lines[3] == three,
            "merged boot " .. i .. ": the day's file keeps both halves and grows")
        T.check(Q.Config.file.status.ok and Q.Config.get().exchange.perDay == 9, "merged boot " .. i .. ": newest settings apply")
        Q = boot()
    end
    T.check(#T.files[new(id)].lines == 1 and #T.files[old(id)].lines == 2, "neither retired journal was rewritten")
    getModStorage, getMyDocumentFolder, fileExists = origStorage, origCache, origExists
end
