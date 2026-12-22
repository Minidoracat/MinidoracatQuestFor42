-- MinidoracatQuest/EventLog.lua: private daily event file MinidoracatQuest/<serverKey>/events-YYYYMMDD.json
-- (docs/ARCHITECTURE.md C14, section 3.5): one JSON object per line {"t":ms,"k":kind,"u":user,...}.
-- Points spent and paid and admin commands (AT_ONCE) are appended when the operation that made them ends (L.batch), the
-- other kinds every FLUSH_MS from the server tick. Reading back what was appended is the slow part and waits for that
-- tick too; nothing is appended after rows that were not read back yet.
-- A failed append keeps the buffer (bounded by MAX_BUFFER, oldest dropped and counted).

if isClient() then return end

require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Util"
require "MinidoracatQuest/Store"
require "MinidoracatQuest/Clock"

local Q = MinidoracatQuest
local L = Q.EventLog or {}
Q.EventLog = L
local U = Q.Util

-- A dedicated server has no Lua event on shutdown (OnSave/OnPostSave fire only in GameWindow, i.e. client/SP), so
-- whatever is still buffered at RCON quit is lost: keep the window short. Empty buffers cost nothing (flush returns).
-- (E2E persist-mp 2026-10-23: with 10 s an event written a few seconds before quit was missing after the restart.)
L.FLUSH_MS = 1000
L.MAX_BUFFER = 2000
L.buffer = L.buffer or {}   -- { day = "YYYYMMDD", line, pending = its journal once appended but not read back }
L.dropped = L.dropped or 0
L.depth, L.due = 0, false   -- operations open (L.batch); an AT_ONCE row waits for the end of the outermost

-- Not at the end of the frame: after a quit the server takes one more batch of client commands, then exits before any
-- tick (ServerMap.java:438, :544, 42.23.0).
local AT_ONCE = { spend = true, exchange = true, points = true, quest_done = true, week_done = true, goal_paid = true,
    streak = true, achv = true, season = true, admin = true, revoke = true, hide = true }
local save

function L.write(kind, user, fields)
    local t = getTimestampMs()
    local parts = { '{"t":', string.format("%.0f", t), ',"k":', U.encode(tostring(kind)) }
    if user ~= nil then
        parts[#parts + 1] = ',"u":'
        parts[#parts + 1] = U.encode(tostring(user))
    end
    for k, v in pairs(fields or {}) do
        local text = U.encode(v)
        if type(k) == "string" and text ~= nil then
            parts[#parts + 1] = "," .. U.encode(k) .. ":" .. text
        end
    end
    parts[#parts + 1] = "}"
    local buf = L.buffer
    if #buf >= L.MAX_BUFFER then
        local removed = table.remove(buf, 1)
        local journal = removed.pending
        if journal then journal.evicted = (journal.evicted or 0) + 1 end
        L.dropped = L.dropped + 1
    end
    buf[#buf + 1] = { day = string.gsub(Q.Clock.dayKey(t), "%-", ""), line = table.concat(parts) }
    if not AT_ONCE[kind] then return end
    if L.depth > 0 then L.due = true else save(true) end
end

-- Runs fn(...), one operation: its rows go to the file in one append when it ends, also when it fails.
function L.batch(fn, ...)
    L.depth = L.depth + 1
    local ok, err, trace = pcall(fn, ...)
    L.depth = L.depth - 1
    if L.depth == 0 and L.due then
        L.due = false
        save(true)
    end
    -- Kahlua: error's second argument is the stack trace pcall gave, not a level (BaseLib.java:248)
    if not ok then error(err, trace or 0) end
end

-- late: what is appended now is read back by the next call. Returns true when every row is in the file for certain.
function save(late)
    local buf = L.buffer
    if #buf == 0 then return true end
    local byDay, order = {}, {}
    for _, e in ipairs(buf) do
        if byDay[e.day] == nil then byDay[e.day] = {}; order[#order + 1] = e.day end
        local lines = byDay[e.day]
        lines[#lines + 1] = e.line
    end
    local keep, journals = {}, {}
    for _, day in ipairs(order) do
        L.part = L.part or {}
        local now = getTimestampMs()
        local path = Q.Store.path("events-" .. day .. (L.part[day] and "-" .. L.part[day] or "") .. ".json")
        local state = L.journals and L.journals[path]
        if state and state.retryAt then
            state.retryAt = math.min(state.retryAt, now + 60000)   -- the clock was set back: a minute from now
            if now >= state.retryAt then state = nil end
        end
        if not state then
            local unusable
            state, unusable = Q.Store.journal(path, 1000000)
            if not state then
                U.log("event file cannot be " .. (unusable and "used, the day goes on in another: "
                    or "read or copied, trying again in a minute: ") .. path)
                state = { retryAt = now + 60000, unusable = unusable }
            end
        end
        local rows, done = byDay[day], 0
        local function unread() return state.pending and #state.pending - (state.evicted or 0) or 0 end
        if not state.retryAt and not (late and unread() == #rows) then
            if state.pending then done = Q.Store.verify(state) or 0 end
            if not state.pending and not state.blocked and done < #rows then
                local rest = rows
                if done > 0 then
                    rest = {}
                    for i = done + 1, #rows do rest[#rest + 1] = rows[i] end
                end
                -- the receipt of an old file follows its first row at once (Store.verify)
                if late and not state.bare then Q.Store.send(state, rest)
                else done = done + (Q.Store.append(state, rest) or 0) end
            end
        end
        local waiting = unread()
        if state.full or state.unusable then
            L.part[day], waiting = (L.part[day] or 1) + 1, 0
        elseif state.blocked then
            -- its end is not what was written here: read again in a minute, then the rows go after what is there (a row may
            -- stand twice). Not at once: a disk that keeps doing this would be filled with copies. One that went away was
            -- waited for already: the next write opens it anew.
            state, waiting = not state.goneAt and { retryAt = now + 60000 } or nil, 0
        end
        journals[path] = state
        for i = done + 1, #rows do
            keep[#keep + 1] = { day = day, line = rows[i], pending = i <= done + waiting and state or nil }
        end
    end
    L.buffer, L.journals = keep, journals
    if #keep > 0 and not late then
        Q.Audit.throttled("EVENTLOG_WRITE", 600000, "FILE_ERROR", { detail = "events buffered=" .. #keep }, getTimestampMs())
    end
    return #keep == 0
end

function L.flush() return save(false) end

function L.tick(now)
    -- now < lastFlush: the clock was set back
    if L.lastFlush ~= nil and now >= L.lastFlush and now - L.lastFlush < L.FLUSH_MS then return end
    L.lastFlush = now
    L.flush()
end
