-- MinidoracatQuest/EventLog.lua: private daily event file MinidoracatQuest/<serverKey>/events-YYYYMMDD.json
-- (docs/ARCHITECTURE.md C14, section 3.5): one JSON object per line {"t":ms,"k":kind,"u":user,...}.
-- Lines are buffered and appended every FLUSH_MS from the server tick, never written inside game event handlers.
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
L.buffer = L.buffer or {}   -- { day = "YYYYMMDD", line }
L.dropped = L.dropped or 0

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
end

local function validEvent(line)
    local event = U.decode(line, #line)
    return type(event) == "table" and Q.Contract.isFinite(event.t) and type(event.k) == "string" and event.k ~= ""
end

function L.flush()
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
        local path = Q.Store.path("events-" .. day .. ".json")
        local state = L.journals and L.journals[path]
        if not state or (state.retryAt and getTimestampMs() >= state.retryAt) then
            local damaged
            state, damaged = Q.Store.journal(path, 1000000, validEvent)
            if not state then
                U.log("event file unreadable or migration incomplete: " .. path)
                -- Don't repeatedly parse a whole day's history while it needs operator repair.
                state = { retryAt = getTimestampMs() + (damaged and 600000 or 60000) }
            end
        end
        journals[path] = state
        local rows = byDay[day]
        local done = not state.retryAt and Q.Store.append(state, rows) or 0
        local waiting = state.pending and (#state.pending - (state.evicted or 0)) or 0
        for i = done + 1, #rows do
            keep[#keep + 1] = { day = day, line = rows[i], pending = i <= waiting and state or nil }
        end
    end
    L.buffer, L.journals = keep, journals
    if #keep > 0 then
        Q.Audit.throttled("EVENTLOG_WRITE", 600000, "FILE_ERROR", { detail = "events buffered=" .. #keep }, getTimestampMs())
    end
    return #keep == 0
end

function L.tick(now)
    if L.lastFlush ~= nil and now - L.lastFlush < L.FLUSH_MS then return end
    L.lastFlush = now
    L.flush()
end
