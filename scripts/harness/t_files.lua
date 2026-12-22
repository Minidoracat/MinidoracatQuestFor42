-- RC4 reads the first existing file, but never appends to the fallback. Keep each physical root observable.
return function(T)
    local root, dir = "mod_storage/minidoracatquestfor42/", "MinidoracatQuest/servertest/"
    local id, cfg = dir .. "identity.txt", dir .. "config.json"
    local a, b = "1\tbind\tAda\t76561198000000032\tLOGIN\t100", "1\tbind\tBo\t76561198000000096\tNEWGAME\t200"
    local function file(...) return { lines = {...}, eol = "\r\n" } end
    local function old(path) return "Lua/" .. path end
    local function new(path) return root .. path end
    local function selected(path) return T.files[new(path)] and new(path) or old(path) end
    local fault, ms, opens = {}, {}, 0   -- opens: times an event file was opened for appending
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
        if input and fault.grow then   -- a row is appended while the first one is read
            local available, readLine, more = input.available, input.readLine, 0
            input.available = function() return available() + more end
            input.readLine = function() more = #fault.grow + 2; return readLine() end
        end
        if input and fault.late then   -- the end of the last row is not there yet when the read starts
            local available, readLine, late = input.available, input.readLine, fault.late
            input.available = function() return available() - late end
            input.readLine = function() late = 0; return readLine() end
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
        if path:find("events-", 1, true) then opens = opens + 1 end
        if fault.deny == path then return nil end
        local w = T.fileWriter(new(path), true)
        local emit, f = w.writeln, T.files[new(path)]
        f.eol = "\r\n"
        function w:writeln(line)
            if fault.limit == 0 then return end
            if fault.limit then fault.limit = fault.limit - 1 end
            emit(self, fault.torn and line:sub(1, 8) or line)
            if fault.torn then f.torn = true end
            if fault.lostAck then fault.blind = true end
            if fault.shortAck then fault.shortSkip = true end
        end
        if fault.close then w.close = function() error("close failed") end end
        return w
    end
    function ms:dataOutput(path) return T.fileOutput(new(path)) end
    function ms:delete(path)
        local had = T.files[new(path)] ~= nil
        T.files[new(path)] = nil
        return had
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
    local one, two = '{"t":1,"k":"A"}', '{"t":2,"k":"B"}'
    local Q = boot({})
    local function dayFile() return dir .. "events-" .. (string.gsub(Q.Clock.dayKey(T.now), "%-", "")) .. ".json" end
    local ev = dayFile()
    Q = boot({ [old(id)] = file(a,b), [old(cfg)] = file(config), [old(ev)] = file(one, two) })
    local rev = Q.Store.root().config.rev
    local log = Q.EventLog
    T.check(#T.files[new(ev)].lines == 3, "the settings event of the start is in the file at once, after A and B")
    log.write("points", "Ada", { ref = "C", n = 1 })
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
    T.check(Q.Config.file.status.why == "read" and Q.Config.get().exchange.perDay == 8, "a temporary read error changes no setting")
    T.unreadable[new(cfg)] = nil; poll()
    T.check(Q.Config.file.status.ok, "recovery even when the text is unchanged")
    T.files[new(cfg)] = file("[]"); poll()
    T.check(Q.Config.file.status.why == "json" and Q.Config.get().exchange.perDay == 8, "an array must not reset the settings")
    T.files[new(cfg)] = nil; poll()
    T.check(Q.Config.file.status.ok and Q.Config.get().exchange.perDay == 8 and T.files[new(cfg)].lines[1]:find('"perDay": 8', 1, true),
        "a missing migrated file is written again from the settings in effect, the old one is not asked")
    T.section("files: old files that cannot be used, or not copied")
    for _, f in ipairs({ { unknown = "cache/" .. new(ev) }, { truncate = ev } }) do
        fault = f
        Q = boot({ [old(ev)] = file(one, two) })
        Q.EventLog.write("points", "Ada", {})
        T.check(not Q.EventLog.flush() and not T.files[new(ev .. ".migrated.txt")], "a partial or unknown journal is not adopted")
    end
    fault = { decode = ev }
    local notText, second = two:gsub("B", "B\255"), ev:gsub("%.json", "-2.json")
    Q = boot({ [old(ev)] = file(one, notText) })
    Q.EventLog.write("over", "Ada", { ref = "on" })
    T.check(not Q.EventLog.flush() and Q.EventLog.flush() and not T.files[new(ev)] and #T.files[new(second)].lines == 1
        and T.files[old(ev)].lines[2] == notText,
        "not text: the old day stays as it is, the rest of the day starts a new file")
    fault = { interrupt = ev }
    Q = boot({ [old(ev)] = file(one, two) })
    Q.EventLog.write("points", "Ada", { ref = "on" })
    T.check(not Q.EventLog.flush() and not T.files[new(ev)] and not T.files[new(second)], "a read that breaks off: the rows wait")
    fault = {}; T.advance(60000)
    T.check(Q.EventLog.flush() and #T.files[new(ev)].lines == 3, "  a minute later the old day is copied, they go after it")
    Q = boot({ [old(cfg)] = file(config) }, function() T.unreadable[old(cfg)] = true end)
    T.check(Q.Config.file.status.why == "read" and not T.files[new(cfg)], "a locked old file is not hidden by a new one")
    T.unreadable = {}; poll()
    T.check(Q.Config.file.status.ok and Q.Config.get().exchange.perDay == 7 and T.files[new(cfg)].lines[1] == config, "the lock gone: read and copied")
    Q = boot({ [old(cfg)] = file("{") })
    local bad = new(cfg .. ".bad.txt")
    T.check(Q.Config.file.status.ok and Q.Config.file.status.kept and T.files[new(cfg)].lines[1] == "{}"
        and T.files[bad].lines[1] == "{" and T.files[old(cfg)].lines[1] == "{",
        "old settings that do not parse: the ones in effect go on, the file is kept beside and the panel is told")
    Q.Config.apply({ { op = "set", path = "exchange.min", value = 12 } }, "test", "admin")
    T.check(Q.Config.file.status.ok and T.files[new(cfg)].lines[1]:find('"min": 12', 1, true), "panel changes reach the file")
    T.files[new(cfg)] = T.deepcopy(T.files[bad]); T.files[new(cfg)].lines[1] = config; poll()
    T.check(Q.Config.get().exchange.perDay == 7, "the owner's repaired text pasted into config.json applies")
    T.check(Q.Store.readLines(cfg, 0) == false, "an extra row is an error, not a prefix")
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
    Q = boot({ [old(marks)] = file("[" .. mark .. ",{}]"), [old(seq1)] = file("60"), [new(seq1)] = file("x") })
    Q.Hordes.markDeath("Bob", T.player { name = "Bob" })
    T.check(Q.Hordes.markOf("Ada") and T.files[new(marks)].lines[1]:find('"old"', 1, true), "an entry that is no mark is left out, the others stay")
    local cur, code = plan()
    T.check(cur and cur.id == 61 and T.files[new(seq1 .. ".bad.txt")].lines[1] == "x", "a new id file without a number: kept beside, the old one counts")

    Q = boot({ [new(seq1)] = file("4294967294") })
    T.check(plan().id == 4294967295, "last representable rotation still uses the odd slot")
    Q = boot()
    cur, code = plan()
    T.check(not cur and code == "FILE_ERROR" and T.files[new(seq1)].lines[1] == "4294967294"
        and T.files[new(seq2)].lines[1] == "4294967295", "do not wrap the Kahlua rotation index")
    Q = boot({ [old(seq1)] = file("60"), [new(seq1)] = file("99999999999") })
    T.check(plan().id == 61, "an id no horde can have had: the file is damaged, the old one counts")

    T.section("files: independently retry each day's unconfirmed suffix")
    fault = {}; Q = boot({}); log = Q.EventLog
    local function emit(ref) log.write("over", "Ada", { ref = ref }) end   -- a kind that waits for the tick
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
    T.advance(60000)
    local rows = T.files[new(nextDay)].lines
    T.check(log.flush() and #rows == 3 and #rows[2] == 8 and rows[3]:find("partial", 1, true), "a minute later the row goes on its own line after it")
    Q = boot({ [old(nextDay)] = file(one, "{") }); Q.EventLog.write("points", "Ada", {})
    T.check(Q.EventLog.flush() and #T.files[new(nextDay)].lines == 3 and T.files[new(nextDay)].lines[2] == "{", "a row that is no JSON is copied as it is")
    Q = boot({ [old(nextDay)] = { lines = {one, two}, torn = true } })
    Q.EventLog.write("points", "Ada", {})
    T.check(Q.EventLog.flush() and #T.files[new(nextDay)].lines == 3 and T.files[new(nextDay)].lines[2] == two,
        "a complete last row without a newline survives migration")
    local state = Q.Store.journal(nextDay, 3)
    T.check(Q.Store.append(state, {one}) == 0 and #T.files[new(nextDay)].lines == 3, "at the read limit the next write must not make the journal unreadable")
    -- cut after the CR of CRLF: BufferedReader already ends the row there, a separator would add CR CR LF (an empty row)
    T.files[new(dir .. "events-cr.json")] = { lines = { one, two .. "\r" }, eol = "\r\n", torn = true }
    state = Q.Store.journal(dir .. "events-cr.json", 10)
    T.check(state and state.separator == false, "a file cut after CR is not given an extra line break")
    T.files[new(dir .. "events-cr.json")] = nil
    local dataInput, read = ms.dataInput, 0
    function ms:dataInput(path)
        local input = dataInput(self, path)
        if input and path == nextDay then input.available = function() return 2147483647 end end
        return input
    end
    T.unreadable = setmetatable({}, { __index = function(_, p) if p == new(nextDay) then read = read + 1 end end })
    local huge, unusable = Q.Store.journal(nextDay, 1000000)
    T.check(not huge and unusable == true and read == 1, "a day file of 2 GiB or more: not read, the day goes on in another")
    T.unreadable, ms.dataInput = {}, dataInput
    -- the same behind an empty new one
    Q = boot({ [old(nextDay)] = file(one), [new(nextDay)] = file() })
    function ms:dataInput(path)
        local input = dataInput(self, path)
        if input and not T.files[new(path)] then input.available = function() return 2147483647 end end
        return input
    end
    huge, unusable = Q.Store.journal(nextDay, 1000000)
    T.check(not huge and unusable == true and not T.files[new(nextDay)], "an old day file of 2 GiB behind an empty new one: not read or copied")
    -- looked at once, the new one gone: the old one is not asked, whatever its size
    T.files[new(nextDay .. ".migrated.txt")] = file("receipt")
    huge = Q.Store.journal(nextDay, 1000000)
    T.check(huge and huge.count == 0, "with a receipt and no new file the size of the old one does not matter")
    -- its size cannot be told: not read as text either
    ms.dataInput = function(self, path) return path ~= nextDay and dataInput(self, path) or nil end
    Q = boot({ [old(nextDay)] = file(one) })
    huge, unusable = Q.Store.journal(nextDay, 1000000)
    T.check(not huge and unusable == false and not T.files[new(nextDay)], "a day file whose size cannot be told: tried again later")
    ms.dataInput = dataInput
    Q = boot({ [old(nextDay)] = file(one) })
    log = Q.EventLog
    T.unreadable[old(nextDay)] = true
    emit("held")
    T.check(not log.flush() and not T.files[new(nextDay)], "a temporary first read error does not shadow the log")
    T.unreadable[old(nextDay)] = nil
    T.advance(60000)
    T.check(log.flush() and #T.files[new(nextDay)].lines == 2, "the day recovers after the read error clears")
    emit("moved"); fault.lostAck = true
    T.check(not log.flush(), "written, not read back")
    local away = T.files[new(nextDay)]
    T.files[new(nextDay)], fault = nil, {}
    T.check(not log.flush() and #log.buffer == 1, "  and the file is moved away meanwhile")
    T.files[new(nextDay)] = away
    local n = #away.lines
    T.check(log.flush() and #away.lines == n, "  back within a minute: the row in it is not written twice")
    emit("moved"); fault.lostAck = true; log.flush()
    T.files[new(nextDay)], fault = nil, {}
    T.check(not log.flush() and #log.buffer == 1, "  moved away again, for good")
    T.advance(60000); log.flush()
    T.advance(1000)
    T.check(log.flush() and T.files[new(nextDay)].lines[1]:find("moved", 1, true), "  a minute later the row is written again")
    T.files[new(nextDay)].lines = { one, two }
    log.journals = {}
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
    local evDay = dayFile()
    Q = boot({ [old(id)] = file(a, b), [new(id)] = file(c), [old(evDay)] = file(one, two), [new(evDay)] = file(three),
        [old(cfg)] = file(config), [new(cfg)] = file(newer), [old(marks)] = file("[" .. mark .. "]"),
        [new(marks)] = file("[]"), [old(seq1)] = file("60"), [new(seq2)] = file("61") })
    for i = 1, 2 do
        T.check(Q.Identity.principal(T.player { name = "Ada" }) == "Ada", "two retired identity files do not block login")
        local had = #T.files[new(evDay)].lines
        Q.EventLog.write("points", "Ada", { ref = "go" .. i })
        T.check(Q.EventLog.flush() and #T.files[new(evDay)].lines == had + 1 and T.files[new(evDay)].lines[1] == three,
            "boot " .. i .. ": the day goes on in the new file")
        Q.Hordes.markDeath("Bob", T.player { name = "Bob" })
        T.check(Q.Config.file.status.ok and Q.Config.get().exchange.perDay == 9 and Q.Hordes.markOf("Ada") == nil,
            "boot " .. i .. ": the new settings and marks are the ones in use")
        Q = boot()
    end
    T.check(plan().id == 62, "horde ids continue from the higher slot when each root holds a different one")
    T.check(#T.files[old(evDay)].lines == 2 and T.files[old(cfg)].lines[1] == config and T.files[old(marks)].lines[1] == "[" .. mark .. "]"
        and T.files[old(seq1)].lines[1] == "60", "the old folder is as it was")
    T.check(#T.files[new(id)].lines == 1 and #T.files[old(id)].lines == 2, "neither retired journal was rewritten")

    -- issue #6: after a quit the server still takes a batch of client commands, then exits without another tick
    T.section("files: what an operation wrote is in the file when it ends, a restart right after loses and repeats nothing")
    local function rows(part)
        local n = 0
        for path, f in pairs(T.files) do
            if path:find(root .. dir .. "events-", 1, true) then
                for _, line in ipairs(f.lines) do if line:find(part, 1, true) then n = n + 1 end end
            end
        end
        return n
    end
    local function paid(ref) log.write("points", "Ada", { ref = ref }) end
    local function start(files) fault = {}; Q = boot(files); log = Q.EventLog; ev = dayFile(); opens = 0 end
    -- the process ends here, and the next one writes and reads back once
    local function restart() start(); paid("next"); return log.flush() end
    start({})
    emit("before")
    T.check(opens == 0 and rows("before") == 0, "a kind that is not points or an admin command waits for the tick")
    log.batch(function() paid("p1"); paid("p1"); log.write("admin", "Ada", { op = "p2" }) end)
    local text = table.concat(T.files[new(ev)].lines, "\n")
    T.check(opens == 1 and #T.files[new(ev)].lines == 4 and text:find("before.*p1.*p1.*p2"), "one operation: one append, with what waited before it")
    T.check(#log.buffer == 4 and log.buffer[1].pending and log.buffer[4].pending, "  not read back yet")
    T.check(restart() and rows("before") == 1 and rows("p1") == 2 and rows("p2") == 1 and rows("next") == 1,
        "  no tick before the restart: all there, none twice")
    paid("late")
    T.advance(1000); log.tick(T.now)
    T.check(opens == 2 and #log.buffer == 0 and rows("late") == 1 and not T.logged("events buffered"),
        "the tick reads it back, nothing is written again and nobody is told of an error")

    start({}); paid("a"); paid("b")
    T.check(opens == 2 and #log.buffer == 1 and rows('"a"') == 1 and rows('"b"') == 1, "a second operation in the same second reads the first one back, then writes")
    fault.limit = 0; paid("c"); fault = {}; paid("d")
    T.check(rows('"c"') == 1 and rows('"d"') == 1 and T.files[new(ev)].lines[3]:find('"c"', 1, true), "  the first one never reached the file: it goes first, once")
    paid("e"); fault.blind = true; paid("f")
    T.check(rows('"e"') == 1 and rows('"f"') == 0 and #log.buffer == 2, "  the first one cannot be read back: nothing goes after it")
    T.advance(1000); log.tick(T.now)
    T.check(T.logged("events buffered=2"), "  and the tick tells")
    fault = {}; T.advance(1000); log.tick(T.now)
    T.check(rows('"e"') == 1 and rows('"f"') == 1 and #log.buffer == 0, "  readable again: both are there once")
    fault.torn = true; paid("cut"); fault = {}; paid("after")
    T.check(rows('"after"') == 0 and #log.buffer == 2, "  a row cut in the middle: nothing is glued to it")
    T.advance(60000); log.tick(T.now)
    T.check(rows('"cut"') == 1 and rows('"after"') == 1 and #log.buffer == 0, "  a minute later both rows are whole")
    log.MAX_BUFFER = 2
    paid("g"); emit("h"); emit("i")
    T.check(log.flush() and rows('"g"') == 1 and rows('"h"') == 1 and rows('"i"') == 1, "a written row pushed out of the queue does not stand in for a newer one")
    log.batch(function() paid("j1"); paid("j2") end); paid("j3")
    T.check(rows('"j1"') == 1 and rows('"j3"') == 1, "  and does not hold the next operation back")
    paid("k1"); paid("k2"); log.batch(function() paid("k3"); paid("k4") end)
    T.check(log.flush() and rows('"k1"') == 1 and rows('"k2"') == 1 and rows('"k3"') == 1 and rows('"k4"') == 1,
        "  also one written right after another was read back")

    start({}); log.batch(function() paid("m1"); paid("m2") end)
    local day = T.files[new(ev)].lines
    fault = { grow = one }; T.advance(1000); log.tick(T.now)
    fault = {}
    T.check(#log.buffer == 2, "a file that grows while it is read back")
    T.advance(1000); log.tick(T.now)
    T.check(#log.buffer == 0 and #day == 2, "  is read again a second later")
    start({}); paid("late")
    fault = { late = 3 }; T.advance(1000); log.tick(T.now)
    T.check(#log.buffer == 1, "  also when all it gains is the end of that row")
    fault = {}; T.advance(1000); log.tick(T.now)
    T.check(#log.buffer == 0 and rows('"late"') == 1, "  which is there once")
    start({}); log.batch(function() paid("m1"); paid("m2") end)
    day = T.files[new(ev)].lines
    day[3] = one   -- by someone else
    T.advance(1000); log.tick(T.now); paid("m3")
    T.check(#day == 3 and #log.buffer == 1, "a row of someone else before the read back: a minute's wait")
    T.advance(60000); log.tick(T.now)
    T.check(log.flush() and #day == 4 and day[3] == one and day[4]:find("m3", 1, true), "  then the new row goes after it, the ones that were there are not written again")
    start({ [old(ev)] = file() }); fault.lostAck = true; paid("m4"); fault = {}
    T.files[new(ev)].lines[2] = one
    T.check(log.flush() and rows('"m4"') == 1 and T.files[new(ev .. ".migrated.txt")], "  an old file gets its receipt all the same")

    start({})
    local ok, err = pcall(log.batch, function()
        log.batch(paid, "inner")
        T.check(opens == 0, "an operation inside another waits for the outer one")
        error("boom", 0)
    end)
    T.check(not ok and err == "boom" and opens == 1 and rows("inner") == 1, "an operation that fails: what it wrote is in the file, the error goes on")
    log.batch(emit, "quiet")
    T.check(opens == 1 and rows("quiet") == 0, "  and the next one is on its own: nothing that cannot wait, no write")
    paid("alone")
    T.check(opens == 2 and rows("alone") == 1 and rows("quiet") == 1, "a row written outside of any operation does not wait")

    start({}); paid("today")
    T.advance(86400000)
    paid("tomorrow")
    T.check(rows("today") == 1 and rows("tomorrow") == 1 and #log.buffer == 2 and log.flush() and rows("today") == 1 and rows("tomorrow") == 1,
        "the day changes before the row was read back: it is still known as written")
    paid("evening"); T.advance(86400000); paid("morning")
    T.check(restart() and rows("evening") == 1 and rows("morning") == 1, "  and with a restart instead")

    start({ [old(ev)] = file() })
    paid("first")
    T.check(rows("first") == 1 and T.files[new(ev .. ".migrated.txt")] ~= nil and #log.buffer == 0, "the receipt of an old day file follows its first row at once")
    start({ [old(ev)] = file(one, two) }); fault.deny = ev
    paid("held"); T.check(rows("held") == 0 and #log.buffer == 1, "a file that cannot be written: the row waits")
    fault = {}; T.advance(1000); log.tick(T.now)
    T.check(rows("held") == 1 and #log.buffer == 0, "  for the next tick")

    start({}); log.tick(T.now)
    T.now = T.now - 3600000
    emit("back"); T.advance(100); log.tick(T.now)
    T.check(rows("back") == 1, "the clock set back an hour does not stop the tick for an hour")
    while Q.Clock.dayKey(T.now - 3600000) ~= Q.Clock.dayKey(T.now) do T.advance(3600000) end
    start({ [old(dayFile())] = file(one) }); T.unreadable[old(ev)] = true
    paid("wait"); T.unreadable = {}
    T.now = T.now - 3600000; log.tick(T.now)
    T.check(rows("wait") == 0, "  nor the retry of a file that could not be read: a minute from then")
    T.advance(60000); log.tick(T.now)
    T.check(rows("wait") == 1 and #log.buffer == 0, "    and it is written")
    paid("gone"); T.files[new(ev)] = nil; T.advance(1000); log.tick(T.now)
    T.now = T.now - 3600000; log.tick(T.now)
    T.check(rows("gone") == 0, "  nor the minute a file moved away is waited for")
    T.advance(60000); log.tick(T.now)
    T.now = T.now - 30000; log.tick(T.now)
    T.check(rows("gone") == 1 and #log.buffer == 0, "    which starts again, and is not waited for twice")

    T.section("files: real operations write once, before the next tick")
    local vanilla = ISHandcraftAction
    ISHandcraftAction = { performRecipe = function(self) return self.logic:performCurrentRecipe() end }
    start({})
    local ada, boss = T.player { name = "Ada" }, T.player { name = "Boss", admin = true }
    T.cmd(ada, "hello"); T.cmd(boss, "hello"); T.tick(12)
    local function op(name, fn, ...)
        T.advance(1000); log.tick(T.now)
        opens = 0
        local had, before, all = rows('"k"'), {}, true
        for _, k in ipairs({ ... }) do before[k] = rows('"k":"' .. k .. '"') end
        fn()
        local n = rows('"k"') - had
        for k, was in pairs(before) do all = all and rows('"k":"' .. k .. '"') > was end
        T.check(opens == 1 and n >= select("#", ...) and all, name .. ": " .. n .. " rows, " .. opens .. " append")
        return n
    end
    op("admin command", function() T.cmd(boss, "admin", { op = "season.apply", days = 7 }) end, "season", "admin")
    op("achievements unlocked by one record", function() Q.Stats.max(ada, "life.days", 60) end, "achv", "points")
    Q.Store.account("Ada", false).points.balance = 5000
    op("streak shield bought", function() T.cmd(ada, "buyShield", { pay = Q.Config.get().shop.shield.pts }) end, "spend")
    local s = Q.Store.root().season
    T.advance(s.endMs - T.now); T.tick(12)
    T.check(s.state == "review" and #log.buffer <= 1, "the season is over")
    T.advance(s.reviewDeadlineMs - T.now - 1100); T.tick(1)
    s.reviewDeadlineMs = T.now + 1050
    op("season paid by the tick, nobody asked", function() T.tick(2) end, "season", "points")
    T.check(s.state == "running", "  paid")
    for _, name in ipairs({ "Quests", "Exchange", "Seasons", "Contracts", "Hordes", "Sync", "Trackers" }) do
        local tick = Q[name].tick
        Q[name].tick = function() paid(name); paid(name) end
        opens = 0; T.tick(1)
        Q[name].tick = tick
        T.check(opens == 1 and rows('"' .. name .. '"') == 2, "two players paid in one tick of " .. name .. ": one append")
    end
    for event, name in pairs({ OnZombieDead = "onZombieDead", AddXP = "onAddXP", LevelPerk = "onLevelPerk" }) do
        local record = Q.Trackers[name]
        Q.Trackers[name] = function() paid(event); paid(event) end
        opens = 0; T.fire(event)
        Q.Trackers[name] = record
        T.check(opens == 1 and rows('"' .. event .. '"') == 2, "two records in one " .. event .. ": one append")
    end
    ada.isAnimal = function() return false end
    local action = { complete = function() return true end }
    Q.Trackers.wrap("Action", action, "complete", function() paid("Action"); paid("Action") end)
    opens = 0; action.complete({ character = ada })
    T.check(opens == 1 and rows('"Action"') == 2, "two records of one finished action: one append")
    Q.Stats.add(ada, "craft.count", 24); Q.Stats.add(ada, "cook.count", 9)
    op("a dish that unlocks two achievements", function()
        ISHandcraftAction.performRecipe({ character = ada, logic = { performCurrentRecipe = function() return true end },
            craftRecipe = { getCategory = function() return "Cooking" end, isSmithing = function() return false end,
                involvesSkill = function() return false end } })
    end, "achv", "points")
    T.check(rows('"id":"craft"') == 1 and rows('"id":"cook"') == 1, "  both")
    ISHandcraftAction = vanilla
    local before = rows('"k"')
    T.cmd(boss, "admin", { op = "season.apply", days = 14 })   -- the batch of commands after the last tick
    T.check(rows('"k"') == before + 2 and restart() and rows('"k"') == before + 3, "a command after the last tick is there after the restart, once")
    getModStorage, getMyDocumentFolder, fileExists = origStorage, origCache, origExists
end
