-- RC4 reads the first existing file, but never appends to the fallback. Keep each physical root observable.
return function(T)
    local root, dir = "mod_storage/minidoracatquestfor42/", "MinidoracatQuest/servertest/"
    local id, cfg = dir .. "identity.txt", dir .. "config.json"
    local sid = 76561198000000032.0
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
    T.section("files: old-only, two restarts, private identity and settings")
    local config = '{ "exchange": { "perDay": 7 } }'
    local Q = boot({ [old(id)] = file(a,b), [old(cfg)] = file(config) })
    local function login(name, steam)
        local p = T.player { name = name, sid = steam }
        Q.Identity.onNewGame(p)
        return Q.Identity.principal(p)
    end
    local rev = Q.Store.root().config.rev
    T.check(login("Cyd", sid+128) == "Cyd" and login("Cyd", sid+128) == "Cyd", "new binding verified; retry idempotent")
    local log = Q.EventLog
    log.write("points", "Ada", { ref = "C", n = 1 })
    local ev = dir .. "events-" .. log.buffer[1].day .. ".json"
    local one, two = '{"t":1,"k":"A"}', '{"t":2,"k":"B"}'
    T.files[old(ev)] = file(one, two)
    T.check(log.flush() and #T.files[new(ev)].lines == 4, "same day: A, B, settings event and C")
    for i = 1, 2 do
        Q = boot()
        T.check(login("Ada", sid) == "Ada" and login("Bo", sid+64) == "Bo" and login("Cyd", sid+128) == "Cyd"
            and not login("Ada", sid+64) and not login("Bo", sid+128), "restart " .. i .. ": each name accepts only its own SID")
        local fake = T.player { name = "Ada", sid = sid+64 }
        T.check(T.cmd(fake, "hello", {}).code == "IDENTITY_UNVERIFIED" and not Q.Stats.add(fake, "mech.repair", 1), "impersonation cannot reach account stats")
        T.check(Q.Store.root().config.rev == rev and Q.Config.get().exchange.perDay == 7
            and T.files[new(cfg)].lines[1] == config, "migration and restarts do not churn config revisions")
        local rows = T.files[new(id)].lines
        T.check(#rows == 3 and rows[1] == a and rows[2] == b and #T.files[old(id)].lines == 2, "exactly three rows; old bindings untouched")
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
    local intact = T.deepcopy(T.files)
    T.files[new(id)].lines[1] = b
    Q = boot()
    T.check(not login("Ada", sid+64) and Q.Identity.privateUnreadable, "receipt rejects a changed historical prefix")
    T.files = intact; T.files[new(id)] = nil; Q = boot()
    T.check(not login("Cyd", sid+64) and not T.files[new(id)], "missing migrated file cannot rebind newer names")

    T.section("files: unsafe input and incomplete adoption")
    for _, files in ipairs({ { [old(id)] = file() }, { [new(id)] = file() }, { [old(id)] = file(a, "bad") },
        { [old(id)] = file(a,b), [new(id)] = file(a) }, { [old(id)] = file(a), [new(id)] = file(b) },
        { [old(id)] = file(a,b), [new(id)] = file() }, { [new(id)] = file(a,a:gsub("000032", "000096", 1):sub(1)) },
        { [new(id)] = file(a), [new(id .. ".migrated.txt")] = file("torn") } }) do
        local original = files[new(id)] and table.concat(files[new(id)].lines, "\n")
        Q = boot(files)
        T.check(Q.Identity.privateUnreadable and not login("X", sid+64) and not Q.Identity.binding("Ada")
            and (T.files[new(id)] and table.concat(T.files[new(id)].lines, "\n")) == original, "empty, conflicting or malformed identity data stays untouched")
    end
    fault.decode = id
    Q = boot({ [old(id)] = file(a,(b:gsub("Bo", "B\255"))) })
    T.check(not login("Bo", sid) and not T.files[new(id)], "a replacement character from decoder damage locks the whole table")
    local literal = "B\239\191\189"
    Q = boot({ [old(id)] = file(a,(b:gsub("Bo", literal))) })
    T.check(Q.Identity.binding(literal) and not login(literal, sid), "an actual UTF-8 replacement character retains its binding")
    fault = {}
    local oldPolicy = isValidUserName
    isValidUserName = function(name) return name ~= "Ada" and oldPolicy(name) end
    Q = boot({ [old(id)] = file(a,b) })
    T.check(login("Bo", sid+64) == "Bo" and not login("Ada", sid+64) and Q.Identity.binding("Ada"),
        "a changed username policy cannot invalidate historical names")
    isValidUserName = oldPolicy
    Q.Identity.journal.max = 2
    T.check(not login("New", sid+128) and login("Ada", sid) == "Ada" and #T.files[new(id)].lines == 2,
        "a full journal refuses additions, not verified players")
    fault.interrupt = id; Q = boot({ [old(id)] = file(a,b) })
    T.check(not login("Bo", sid) and not T.files[new(id)], "zero return values midway are not EOF; do not copy a prefix")
    fault = {}
    fault.unknown = "cache/" .. new(id); Q = boot({})
    T.check(not login("X", sid) and not T.files[new(id)], "unknown presence is not absence")
    fault = {}; Q = boot({ [old(id)] = file(a,b) }, function() T.unreadable[old(id)] = true end)
    T.check(not login("X", sid) and not T.files[new(id)], "unreadable old history is not shadowed")
    fault.truncate = id; Q = boot({ [old(id)] = file(a,b) }); fault = {}
    T.check(not login("X", sid) and #T.files[new(id)].lines == 1 and not T.files[new(id .. ".migrated.txt")], "partial copy earns no receipt")
    Q = boot(); T.check(not login("Bo", sid), "even a valid-looking partial copy stays locked after reboot")
    Q = boot({ [old(cfg)] = file(config) }, function() T.unreadable[old(cfg)] = true end)
    T.check(Q.Config.file.status.legacy and Q.Config.file.status.why == "read" and not T.files[new(cfg)],
        "an unreadable old file points to the old repair location")
    Q = boot({ [new(id)] = file(a), [old(cfg)] = file("{") })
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
    T.check(Q.Store.readLines(id, 0) == false, "an extra row is an error, not a prefix")
    fault.limit = 0
    T.check(not login("Bob", sid+64) and not Q.Identity.binding("Bob") and login("Ada", sid) == "Ada", "silent append does not grant a name")
    fault = {}; T.check(login("Bob", sid+64) == "Bob" and #T.files[new(id)].lines == 2, "retry after zero rows")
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
        T.check(Q.Identity.privateUnreadable and not login("Ada", sid) and not login("Cyd", sid+128) and not login("Dee", sid+192),
            "boot " .. i .. ": same-name identity in both roots blocks Steam access instead of trusting either half")
        Q.EventLog.write("points", "Ada", { ref = "held" .. i })
        T.check(not Q.EventLog.flush() and #Q.EventLog.buffer >= 1, "boot " .. i .. ": the day's events wait in memory")
        Q.Hordes.markDeath("Bob", T.player { name = "Bob" })
        T.check(Q.Config.file.status.conflict and Q.Config.get().exchange.perDay ~= 9 and same(before, snapshot()),
            "boot " .. i .. ": settings flag the conflict; no shared name is written in either root")
        Q = boot()
    end
    T.check(plan().id == 62, "horde ids continue from the higher slot when each root holds a different one")
    local merged = T.deepcopy(T.files)   -- what scripts/upgrade_roots.py plan + apply leave behind
    merged[new(id)], merged[old(id)] = file(a, b, c), nil
    merged[new(evDay)], merged[old(evDay)] = file(one, two, three), nil
    merged[old(cfg)], merged[old(marks)] = nil, nil
    Q = boot(merged)
    for i = 1, 2 do
        T.check(not Q.Identity.privateUnreadable and login("Ada", sid) == "Ada" and login("Bo", sid+64) == "Bo"
            and login("Cyd", sid+128) == "Cyd" and not login("Ada", sid+128) and not login("Cyd", sid),
            "merged boot " .. i .. ": bindings from before and after the engine update both hold")
        Q.EventLog.write("points", "Ada", { ref = "merged" .. i })
        local had, queued = #T.files[new(evDay)].lines, #Q.EventLog.buffer
        T.check(Q.EventLog.flush() and #T.files[new(evDay)].lines == had + queued and T.files[new(evDay)].lines[3] == three,
            "merged boot " .. i .. ": the day's file keeps both halves and grows")
        T.check(Q.Config.file.status.ok and Q.Config.get().exchange.perDay == 9, "merged boot " .. i .. ": newest settings apply")
        Q = boot()
    end
    T.check(login("Dee", sid+192) == "Dee" and #T.files[new(id)].lines == 4, "new players bind after the merge")
    getModStorage, getMyDocumentFolder, fileExists = origStorage, origCache, origExists
end
