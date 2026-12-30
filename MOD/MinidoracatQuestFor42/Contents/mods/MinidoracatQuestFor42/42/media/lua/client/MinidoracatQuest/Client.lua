-- MinidoracatQuest/Client.lua: client-side state cache and transport (ARCHITECTURE.md sections 6 and 7).
--   receive(cmd, payload) is the single entry for server pushes: MP via OnServerCommand, SP via a direct call
--   from the server's Net.send (sendServerCommand is a no-op in SP).
--   Every command carries protocol + requestId; result/admin replies are matched by requestId, 10 s without a
--   reply delivers { ok = false, code = "NO_REPLY" } once.
--   defs(): effective definitions = shared Catalog defaults merged with the catalog push (overrides, custom
--   achievements, facade packs). Pure model helpers (board page state machine, exchange quote, points uses, points
--   history, pledge quote) live here so the offline harness can test them without UI classes.

if isServer() then return end

require "MinidoracatQuest/Contract"
require "MinidoracatQuest/Catalog"

MinidoracatQuest = MinidoracatQuest or {}
local Q = MinidoracatQuest
local first = Q.Client == nil
local C = Q.Client or {}
Q.Client = C

C.TIMEOUT_MS = 10000        -- result / admin reply
C.BOARD_TIMEOUT_MS = 5000   -- board page error state (spec 12.4)
C.BOARD_GAP_MS = 600        -- server board cooldown is 0.5 s and drops silently
C.RECORDS_TIMEOUT_MS = 5000
C.RECORDS_TTL_MS = 30000    -- achievements page reuses records this fresh
C.HELLO_RETRY_MS = 10000
C.HELLO_TRIES = 6

C.pending = C.pending or {}
C.listeners = C.listeners or {}
C.boards = C.boards or {}
C.seq = C.seq or 0
C.skew = C.skew or 0

local function K() return Q.Contract or {} end

function C.log(msg)
    print("[MinidoracatQuestFor42] client: " .. tostring(msg))
end

-- ===== events (pages, dock, admin pages listen; same key replaces) =====
function C.on(event, key, fn)
    local l = C.listeners[event]
    if l == nil then
        l = {}
        C.listeners[event] = l
    end
    l[key] = fn
end

function C.off(event, key)
    if C.listeners[event] then C.listeners[event][key] = nil end
end

function C.emit(event, a, b)
    local l = C.listeners[event]
    if l == nil then return end
    for key, fn in pairs(l) do
        local ok, err = pcall(fn, a, b)
        if not ok then C.log("listener " .. tostring(event) .. "/" .. tostring(key) .. ": " .. tostring(err)) end
    end
end

-- ===== time =====
function C.now() return getTimestampMs() end
-- server wall clock estimate (state.now vs local clock at receipt)
function C.serverNow() return getTimestampMs() + C.skew end

-- ===== send =====
local function newRequestId()
    C.seq = C.seq + 1
    return string.format("mq-%08d-%d", math.floor(getTimestampMs() % 100000000), C.seq)
end

-- args.requestId already set = resend of the same request (server replays the cached result).
-- cb(reply) is called once: the matching result/admin push, or NO_REPLY after TIMEOUT_MS.
-- admin commands are always tracked so NO_REPLY also reaches the admin listeners.
function C.send(command, args, cb)
    if C.helloCode == "IDENTITY_UNVERIFIED" then return nil end
    local player = getSpecificPlayer(0)
    if player == nil then return nil end
    args = args or {}
    args.protocol = K().PROTOCOL
    local rid = args.requestId or newRequestId()
    args.requestId = rid
    if cb ~= nil or command == "admin" then
        C.pending[rid] = { command = command, args = args, sentAt = getTimestampMs(), cb = cb }
    end
    sendClientCommand(player, K().MODULE, command, args)
    return rid
end

-- A request that spends (a command the server defines with spend = true) names in args.seq the spendSeq of the state
-- the player decided on; the server runs it only while that is still the account's, and moves it on. So of the
-- requests made on one screen at most one is ever run, and nothing is sent again from here: after NO_REPLY the
-- player decides again on the state shown then (a request whose screen is old gets STALE and the new state).
-- spendSeq comes only with the full state, never from a reply: a reply can arrive before the state it belongs to.
function C.spendSeq() return C.state ~= nil and tonumber(C.state.spendSeq) or 0 end

-- the requestId, or nil: no player yet, or a spend still waits for its reply. args.seq is set here only when the
-- caller did not take it earlier (a question that stays open takes it as it opens: Draw.askSpend)
function C.sendSpend(command, args, cb)
    if C.isPending(C.spendRid) then return nil end
    if args.seq == nil then args.seq = C.spendSeq() end
    C.spendRid = C.send(command, args, cb)
    return C.spendRid
end

function C.isPending(rid) return rid ~= nil and C.pending[rid] ~= nil end

local function deliver(p, reply)
    if p.cb == nil then return end
    local ok, err = pcall(p.cb, reply)
    if not ok then C.log("callback " .. tostring(p.command) .. ": " .. tostring(err)) end
end

function C.settle(reply)
    local rid = reply.requestId
    local p = rid ~= nil and C.pending[rid] or nil
    if p == nil then return end
    if reply.command ~= nil and reply.command ~= p.command then return end
    C.pending[rid] = nil
    deliver(p, reply)
end

function C.checkTimeouts(now)
    if C.lastCheck ~= nil and now - C.lastCheck < 500 then return end
    C.lastCheck = now
    local late = {}
    for rid, p in pairs(C.pending) do
        if now - p.sentAt >= C.TIMEOUT_MS then late[#late + 1] = rid end
    end
    for _, rid in ipairs(late) do
        local p = C.pending[rid]
        C.pending[rid] = nil
        local reply = { ok = false, code = "NO_REPLY", command = p.command, requestId = rid, op = p.args.op }
        deliver(p, reply)
        if p.command == "admin" then C.emit("admin", reply) end
    end
end

-- ===== hello =====
function C.hello()
    if C.helloCode == "IDENTITY_UNVERIFIED" then return end
    C.helloCode = nil
    C.helloWaiting, C.helloAt, C.helloTries = true, getTimestampMs(), (C.helloTries or 0) + 1
    C.send("hello", {})
    C.emit("hello")
end

local function pumpHello(now)
    if not C.helloWaiting or now - (C.helloAt or 0) < C.HELLO_RETRY_MS then return end
    if (C.helloTries or 0) >= C.HELLO_TRIES then
        C.helloWaiting = false
        return
    end
    C.hello()
end

-- ===== effective definitions =====
local function isArray(t) return type(t) == "table" and t[1] ~= nil end

-- overrides win; arrays (tier lists, rotations) replace whole; maps merge per key
function C.merge(base, over)
    if type(over) ~= "table" or isArray(over) then
        if over == nil then return base end
        return over
    end
    if type(base) ~= "table" or isArray(base) then base = nil end
    local out = {}
    if base then for k, v in pairs(base) do out[k] = v end end
    for k, v in pairs(over) do out[k] = C.merge(base and base[k], v) end
    return out
end

-- insertion sort on strings (few custom ids; no table.sort in Kahlua)
local function sortedKeys(map)
    local keys = {}
    for k in pairs(map) do
        if type(k) == "string" then
            local i = #keys + 1
            while i > 1 and keys[i - 1] > k do
                keys[i] = keys[i - 1]
                i = i - 1
            end
            keys[i] = k
        end
    end
    return keys
end

-- difficulty multiplier on thresholds; same rule as server Achievements.lua A.scale (<100 round, else 2
-- significant digits, strictly increasing; stats with a ceiling keep their thresholds)
function C.scale(tiers, mult, stat)
    if stat ~= nil and not Q.Catalog.scalable(stat) then mult = 1 end
    local out, prev = {}, 0
    for i, v in ipairs(tiers) do
        local s = tonumber(v) or 0
        if mult ~= 1 then
            s = s * mult
            if s < 100 then
                s = math.floor(s + 0.5)
            else
                local mag = 1
                while s / mag >= 100 do mag = mag * 10 end
                s = math.floor(s / mag + 0.5) * mag
            end
        end
        if s <= prev then s = prev + 1 end
        out[i] = s
        prev = s
    end
    return out
end

local function achEntry(src, d, id, kind, mult)
    d = d or {}
    local base = d.tiers or src.tiers or {}
    local pts = Q.Catalog.fillPts(d.pts or src.pts or {}, src.pts, #base)
    return {
        id = id, kind = kind, cat = src.cat, stat = src.stat, base = base, tiers = C.scale(base, mult, src.stat),
        pts = pts, titles = d.titles or src.titles or {}, defTitles = src.titles,
        icon = src.icon, hidden = src.hidden == true, hint = src.hint, scope = src.scope,
        name = src.name, nameKey = src.nameKey, descKey = src.descKey,
    }
end

function C.invalidate() C._defs = nil end

function C.defs()
    if C._defs ~= nil then return C._defs end
    local Cat = Q.Catalog or {}
    local push = C.catalog or {}
    local cfg = C.merge(Cat.DEFAULTS or {}, type(push.overrides) == "table" and push.overrides or nil) or {}
    -- allAch: every achievement, the switched-off ones too (off = true): owned titles still name their source
    local d = { cfg = cfg, achievements = {}, achById = {}, allAch = {}, stats = {}, daily = {}, weekly = {}, boards = {},
        boardById = {}, packs = type(push.packs) == "table" and push.packs or {} }
    for id, s in pairs(Cat.stats or {}) do d.stats[id] = s end
    local function addAch(a, off)
        a.off = off or nil
        d.allAch[#d.allAch + 1] = a
        if not off and d.achById[a.id] == nil then
            d.achievements[#d.achievements + 1] = a
            d.achById[a.id] = a
        end
    end
    local mult = type(cfg.difficulty) == "table" and tonumber(cfg.difficulty.mult) or 1
    if mult == nil or mult <= 0 then mult = 1 end
    -- the raw overrides, not cfg: C.merge would merge a titles map into the default one per key, but an override
    -- replaces it whole (a cleared tier grants no title, server Config SCHEMA; owner 2026-10-27)
    local ov = type(push.overrides) == "table" and push.overrides or {}
    local cfgAch = type(ov.achievements) == "table" and ov.achievements or {}
    for _, a in ipairs(Cat.achievements or {}) do
        local o = cfgAch[a.id]
        addAch(achEntry(a, o, a.id, "builtin", mult), type(o) == "table" and o.enabled == false)
    end
    local custom = type(cfg.custom) == "table" and cfg.custom or {}
    for _, cid in ipairs(sortedKeys(custom)) do
        local c = custom[cid]
        if type(c) == "table" and type(c.tiers) == "table" and #c.tiers > 0 then
            local id = string.sub(cid, 1, 2) == "c:" and cid or ("c:" .. cid)
            addAch(achEntry(c, nil, id, "custom", mult), c.enabled == false)
        end
    end
    for _, pack in ipairs(d.packs) do
        if type(pack) == "table" then
            for sid, s in pairs(type(pack.stats) == "table" and pack.stats or {}) do d.stats[sid] = s end
            for _, a in ipairs(type(pack.achievements) == "table" and pack.achievements or {}) do
                if type(a) == "table" and type(a.id) == "string" then
                    local o = cfgAch[a.id]
                    addAch(achEntry(a, o, a.id, "pack", mult), type(o) == "table" and o.enabled == false)
                end
            end
            -- facade quests carry their own nameKey (API.lua stores it; Sync.catalog sends pack.quests)
            for _, q in ipairs(type(pack.quests) == "table" and pack.quests or {}) do
                if type(q) == "table" and type(q.tid) == "string" then d.daily[q.tid] = q end
            end
            for _, b in ipairs(type(pack.boards) == "table" and pack.boards or {}) do
                if type(b) == "table" and type(b.id) == "string" then d.boards[#d.boards + 1] = b end
            end
        end
    end
    for _, t in ipairs(Cat.daily or {}) do d.daily[t.tid] = t end
    for _, t in ipairs(Cat.weekly or {}) do d.weekly[t.tid] = t end
    local builtin = {}
    for _, b in ipairs(Cat.boards or {}) do builtin[#builtin + 1] = b end
    for _, b in ipairs(d.boards) do builtin[#builtin + 1] = b end
    d.boards = builtin
    for _, b in ipairs(d.boards) do d.boardById[b.id] = b end
    C._defs = d
    return d
end

-- ===== per-theme quest list (Settings) =====
-- Built from defs(): the shared Catalog ships to every client and the catalog push carries the whole overrides
-- tree to every player, so a server-side gate would hide nothing; config quests.playerList only decides who is
-- shown the list (admins always). A config apply re-sends catalog, which rebuilds it.
function C.questListShown()
    local s = C.state
    if s == nil then return false end
    local q = C.defs().cfg.quests
    return s.admin == true or (type(q) == "table" and q.playerList == true)
end

-- the lowest and highest target a template can roll: same rounding as server Quests.lua rollTarget
function C.targetRange(t, o, mult)
    local range = type(o) == "table" and type(o.target) == "table" and o.target or t.target
    local a = tonumber(range[1]) or 1
    local b = tonumber(range[2]) or a
    local step = t.step or 1
    local n = math.max(0, math.floor((b - a) / step))
    local function round(v)
        v = math.floor(v * mult / step + 0.5) * step
        return v < 1 and 1 or v
    end
    return round(a), round(a + step * n)
end

-- nil while hidden; else { { theme, daily = { { tid, lo, hi, pts, rare } }, weekly = { ... } } } in theme order,
-- enabled templates only (facade quests after the built-in ones), themes without any left out
function C.questList()
    if not C.questListShown() then return nil end
    local Cat, d = Q.Catalog or {}, C.defs()
    local cfg = d.cfg
    local mult = type(cfg.difficulty) == "table" and tonumber(cfg.difficulty.mult) or 1
    if mult == nil or mult <= 0 then mult = 1 end
    local byTheme = {}
    local function add(kind, t, pc)
        local o = type(pc.pool) == "table" and pc.pool[t.tid] or nil
        if type(t.theme) ~= "string" or (type(o) == "table" and o.enabled == false) then return end
        local pts = type(o) == "table" and tonumber(o.pts) or nil
        if pts == nil and kind == "daily" then pts = tonumber(t.pts) or (t.rare and pc.rarePts or pc.pts) end
        local lo, hi = C.targetRange(t, o, mult)
        local e = byTheme[t.theme] or { theme = t.theme, daily = {}, weekly = {} }
        byTheme[t.theme] = e
        e[kind][#e[kind] + 1] = { tid = t.tid, lo = lo, hi = hi, pts = pts or pc.pts or 0, rare = t.rare == true }
    end
    local dc = type(cfg.daily) == "table" and cfg.daily or {}
    local wc = type(cfg.weekly) == "table" and cfg.weekly or {}
    for _, t in ipairs(Cat.daily or {}) do add("daily", t, dc) end
    for _, pack in ipairs(d.packs) do
        for _, t in ipairs(type(pack) == "table" and type(pack.quests) == "table" and pack.quests or {}) do
            if type(t) == "table" and type(t.target) == "table" then add("daily", t, dc) end
        end
    end
    for _, t in ipairs(Cat.weekly or {}) do add("weekly", t, wc) end
    local out = {}
    for _, th in ipairs(Cat.themes or {}) do
        if byTheme[th] then out[#out + 1] = byTheme[th] end
    end
    return out
end

-- ===== delta merge =====
local function mergeInto(dst, src)
    for k, v in pairs(src) do dst[k] = v end
end

local function mergeQuests(list, delta)
    if type(list) ~= "table" or type(delta) ~= "table" then return end
    for i, q in pairs(delta) do
        local idx = tonumber(i)
        local target = idx and list[idx]
        if type(target) == "table" and type(q) == "table" then mergeInto(target, q) end
    end
end

function C.applyDelta(state, delta)
    for k, v in pairs(delta) do
        if k == "day" or k == "week" then
            local part = state[k]
            if type(part) == "table" and type(v) == "table" then
                -- delta.day = { [i] = { prog, state } } plus optional scalar fields (swaps, done, sharedDone)
                mergeQuests(part.quests, v)
                for f, fv in pairs(v) do
                    if type(f) == "string" then part[f] = fv end
                end
            end
        elseif (k == "goal" or k == "points") and type(v) == "table" and type(state[k]) == "table" then
            mergeInto(state[k], v)
        else
            state[k] = v
        end
    end
end

-- ===== board page state machine (spec 12.4): loading -> ready | empty | error; error/ready/empty -> loading =====
function C.boardKey(board, period) return tostring(board) .. "|" .. tostring(period) end

function C.board(board, period) return C.boards[C.boardKey(board, period)] end

function C.requestBoard(board, period)
    local key = C.boardKey(board, period)
    local e = C.boards[key]
    if e == nil then
        e = { board = board, period = period }
        C.boards[key] = e
    end
    e.status, e.sentAt, e.code = "loading", nil, nil
    C.boardQueue = e    -- latest ask wins; older queued asks are dropped
    C.pumpBoard(getTimestampMs())
    C.emit("board", key)
    return e
end

-- sentAt is set before sending: in SP the reply arrives inside sendClientCommand
function C.pumpBoard(now)
    local e = C.boardQueue
    if e == nil then return end
    if C.boardSentAt ~= nil and now - C.boardSentAt < C.BOARD_GAP_MS then return end
    C.boardQueue, C.boardSentAt, C.boardInFlight = nil, now, e
    if e.status == "loading" then e.sentAt = now end
    if C.send("board", { board = e.board, period = e.period }) == nil then
        C.boardQueue, C.boardSentAt, C.boardInFlight, e.sentAt = e, nil, nil, nil
    end
end

local function boardTimeouts(now)
    for key, e in pairs(C.boards) do
        if e.status == "loading" and e.sentAt ~= nil and now - e.sentAt >= C.BOARD_TIMEOUT_MS then
            e.status, e.code, e.sentAt = "error", "NO_REPLY", nil
            C.emit("board", key)
        end
    end
end

function C.onBoard(p)
    if p.board == nil or p.period == nil then return end
    local key = C.boardKey(p.board, p.period)
    local e = C.boards[key]
    if e == nil then
        e = { board = p.board, period = p.period }
        C.boards[key] = e
    end
    e.sentAt = nil
    if p.status ~= "ok" then
        e.status, e.code = "error", p.code or p.status
    else
        e.data = p
        local rows = type(p.rows) == "table" and p.rows or {}
        e.status = (#rows == 0 and p.me == nil) and "empty" or "ready"
    end
    C.emit("board", key)
end

-- ===== records (my records table, achievement progress) =====
-- the order the requests went out in (newRequestId); nil: a server that does not send the id back
local function seqOf(rid) return tonumber(string.match(tostring(rid), "(%d+)$") or "") end

-- An answer (rows or a refusal) can come after its request was given up on (NO_REPLY), out of order. The server has
-- just run it, so its cooldown counts from here. The newest request stays the one waited for; an older answer that comes
-- before its own can mean it reached the server within that cooldown and is lost, so one more follows it.
local function recordsAnswered(rid)
    local seq, asked = seqOf(rid) or C.seq, C.recordsAskedSeq or 0
    C.recordsAskedAt = getTimestampMs()
    if seq >= asked then C.recordsSentAt = nil
    elseif (C.recordsSeq or 0) < asked then C.recordsStale = true end
    return seq
end

-- C.recordsStale: neither the rows here nor a reply still on its way will do: a state newer than the last request
-- changed what the cards count with (H.state, onCreatePlayer), or a page wants new ones (force). They are asked for
-- again, clear of the server's cooldown (it drops a query that comes too soon): a second after the last request and
-- after its reply, which can have reached the server late. Until then the mark stays and onTick asks while the window
-- is open.
function C.requestRecords(force)
    local now = getTimestampMs()
    if force then C.recordsStale = true end
    if C.recordsSentAt ~= nil then return end
    if not C.recordsStale and C.records ~= nil and C.recordsAt ~= nil and now - C.recordsAt < C.RECORDS_TTL_MS then return end
    local since = now - (C.recordsAskedAt or 0)
    if since >= 0 and since < 1000 then   -- below 0: the system clock was set back
        C.recordsStale = true
        return
    end
    -- the mark goes before the send: single player gets the reply inside it, and what that brings can set it again
    C.recordsSentAt, C.recordsAskedAt, C.recordsError, C.recordsStale = now, now, nil, nil
    local rid = C.send("records", {})
    if rid == nil then   -- no player yet
        C.recordsSentAt, C.recordsStale = nil, true
        return
    end
    C.recordsAskedSeq = seqOf(rid)
    C.emit("records")
end

-- queries answer with their own payload and send "result" only on failure
function C.onQueryFailed(p)
    if p.command == "board" then
        local e = C.boardInFlight
        if e ~= nil and e.status == "loading" then
            e.status, e.code, e.sentAt = "error", p.code, nil
            C.emit("board", C.boardKey(e.board, e.period))
        end
    elseif p.command == "records" then
        if recordsAnswered(p.requestId) < (C.recordsAskedSeq or 0) then return end
        C.recordsError = p.code or "INTERNAL"
        C.emit("records")
    elseif p.command == "hello" then
        C.helloCode = p.code
        C.emit("state")
    elseif p.command == "hordeResult" and Q.Draw ~= nil then
        -- the log keeps the last Hordes.LOG; the Hordes page can list one that just dropped out
        Q.Draw.toast(p.code == "NOT_FOUND" and getText("IGUI_MQ_Horde_ResultGone") or Q.Draw.codeText(p.code), "", nil)
    end
end

local function recordsTimeout(now)
    if C.recordsSentAt ~= nil and now - C.recordsSentAt >= C.RECORDS_TIMEOUT_MS then
        C.recordsSentAt = nil
        if C.recordsStale then return end   -- asked again anyway: an error only when that gets no answer either
        C.recordsError = "NO_REPLY"
        C.emit("records")
    end
end

-- stat id -> { season, life, total }
function C.statRow(stat)
    return C.recordsBy ~= nil and C.recordsBy[stat] or nil
end

-- ===== exchange quote (spec 10.1, C33): all-in = min(balance, today's remaining) =====
-- returns { amount, coins, max, left, balance, after, min, rate, ok, reason }
function C.exchangeQuote(state, text)
    local ex = state and type(state.exchange) == "table" and state.exchange or {}
    local pts = state and type(state.points) == "table" and state.points or {}
    local balance = math.max(0, math.floor(tonumber(pts.balance) or 0))
    local left = math.max(0, math.floor((tonumber(ex.perDay) or 0) - (tonumber(ex.used) or 0)))
    local q = { balance = balance, left = left, max = math.min(balance, left), min = math.floor(tonumber(ex.min) or 0),
        rate = tonumber(ex.rate) or 1 }
    local amount = math.floor(tonumber(text) or 0)
    if amount < 0 then amount = 0 end
    q.amount, q.coins, q.after = amount, math.floor(amount * q.rate), balance - amount
    if not (ex.available == true and ex.enabled ~= false) then
        q.reason = "EXCHANGE_OFF"
    elseif amount <= 0 then
        q.reason = "EMPTY"
    elseif amount > balance then
        q.reason = "NOT_ENOUGH_POINTS"
    elseif amount > left then
        q.reason = "EXCHANGE_DAY_LIMIT"
    elseif amount < q.min then
        q.reason = "EXCHANGE_MIN"
    end
    q.ok = q.reason == nil
    return q
end

-- ===== points uses (plan points-sinks 2026-11-12, contract 1 and 7) =====
local function balance(s)
    local pts = s and type(s.points) == "table" and s.points or {}
    return math.max(0, math.floor(tonumber(pts.balance) or 0))
end
C.balance = balance

local function part(t, k) return type(t) == "table" and type(t[k]) == "table" and t[k] or nil end

-- the uses on now: { swap, shield, titles, color } = their cfg.shop table while enabled, horde = state.hordes.paid while
-- on (enabled with a spot), donate = state.donate while on (enabled with a spot), contract = state.contracts while on;
-- a missing part reads as off
function C.uses(s)
    local sh, out = part(C.defs().cfg, "shop"), {}
    for _, k in ipairs({ "swap", "shield", "titles", "color" }) do
        local p = part(sh, k)
        if p ~= nil and p.enabled ~= false then out[k] = p end
    end
    local hp = part(part(s, "hordes"), "paid")
    if hp ~= nil and hp.on == true then out.horde = hp end
    local dn = part(s, "donate")
    if dn ~= nil and dn.on == true then out.donate = dn end
    local ct = part(s, "contracts")
    if ct ~= nil and ct.on == true then out.contract = ct end
    return out
end

-- the titles sold for points, in shop order: the four fixed ids at their list price, then s<no>_patron while
-- season > 0 (contract 7). t = cfg.shop.titles (the admin passes its draft); -> { { id, pts, season? } }
C.SHOP_TITLES = { "spend_1", "spend_2", "spend_3", "spend_4" }
function C.titleShop(t, no)
    local out = {}
    if type(t) ~= "table" then return out end
    local list = type(t.list) == "table" and t.list or {}
    for _, id in ipairs(C.SHOP_TITLES) do
        local pts = tonumber(list[id])
        if pts ~= nil and pts > 0 then out[#out + 1] = { id = id, pts = pts } end
    end
    local sp = tonumber(t.season) or 0
    if tonumber(no) ~= nil and sp > 0 then out[#out + 1] = { id = "s" .. math.floor(no) .. "_patron", pts = sp, season = true } end
    return out
end

-- what the Points page lists: {} while titles are off
function C.shopTitles(s)
    local t = C.uses(s).titles
    if t == nil then return {} end
    return C.titleShop(t, s and type(s.season) == "table" and s.season.no or nil)
end

-- Points history: state.exchange.hist and state.spent merged newest first, at most LOG_MAX rows;
-- each { at, ex = hist row } or { at, spent = { at, what, n, ref } }
C.LOG_MAX = 10
function C.pointsLog(s)
    local rows = {}
    local function add(list, key)
        for _, r in ipairs(type(list) == "table" and list or {}) do
            if type(r) == "table" then
                local e = { at = tonumber(r.at) or 0 }
                e[key] = r
                local i = #rows + 1   -- insertion sort, newest first (no table.sort in Kahlua)
                while i > 1 and rows[i - 1].at < e.at do
                    rows[i] = rows[i - 1]
                    i = i - 1
                end
                rows[i] = e
            end
        end
    end
    add(part(s, "exchange") and s.exchange.hist, "ex")
    add(s and s.spent, "spent")
    for i = #rows, C.LOG_MAX + 1, -1 do rows[i] = nil end
    return rows
end

-- the pledge dialog (sponsored hordes, contract 4 and 6; tiers plan points-play-1113). tier: the one picked for a new
-- fund (nil = 1, kept within paid.tiers); an open fund plays its own (fund.tier). target: the fund's pts, or that
-- tier's with no fund (what the server checks `total` against); left: what it still needs; min = min(minPledge,
-- left); dflt = min(left, 100, balance); sig: that tier's sig in paid.tiers (what the server checks a new fund
-- against: the tier still plays what this client shows; sent when joining too, for a fund that expired this second
-- and is opened anew). text nil = the default amount. Returns
-- { balance, tier, target, sig, got, left, min, dflt, amount, after, ok, reason }
function C.pledgeQuote(s, text, tier)
    local hs = part(s, "hordes") or {}
    local paid, fund = part(hs, "paid") or {}, part(hs, "fund")
    local tiers = part(paid, "tiers") or {}
    local q = { balance = balance(s) }
    q.tier = fund and math.floor(tonumber(fund.tier) or 1) or math.max(1, math.min(math.floor(tonumber(tier) or 1), #tiers))
    q.target = math.floor(tonumber(fund and fund.pts or (part(tiers, q.tier) or {}).pts) or 0)
    q.sig = (part(tiers, q.tier) or {}).sig
    q.got = fund and math.floor(tonumber(fund.total) or 0) or 0
    q.left = math.max(0, q.target - q.got)
    q.min = math.max(1, math.min(math.floor(tonumber(paid.minPledge) or 1), q.left))
    q.dflt = math.max(0, math.min(q.left, 100, q.balance))
    local amount = text == nil and q.dflt or math.floor(tonumber(text) or 0)
    if amount < 0 then amount = 0 end
    q.amount, q.after = amount, q.balance - amount
    if paid.on ~= true then
        q.reason = "FUND_OFF"
    elseif q.left <= 0 or (fund and fund.state == "ready") then
        q.reason = "FUND_FULL"
    elseif fund == nil and (tonumber(paid.left) or 0) <= 0 then
        q.reason = "FUND_DAY"
    elseif amount <= 0 then
        q.reason = "EMPTY"
    elseif amount > q.balance then
        q.reason = "NOT_ENOUGH_POINTS"
    elseif amount > q.left then
        q.reason = "PLEDGE_MAX"
    elseif amount < q.min then
        q.reason = "PLEDGE_MIN"
    end
    q.ok = q.reason == nil
    return q
end

-- the donation dialog (plan points-play-1112 claim 3): state.donate; min = the least one may give; dflt = min(100,
-- balance), at least min. Returns { balance, target, min, dflt, amount, after, ok, reason }
function C.donateQuote(s, text)
    local d = part(s, "donate") or {}
    local q = { balance = balance(s), target = math.floor(tonumber(d.target) or 0) }
    q.min = math.max(1, math.floor(tonumber(d.min) or 1))
    q.dflt = math.max(q.min, math.min(100, q.balance))
    local amount = text == nil and q.dflt or math.floor(tonumber(text) or 0)
    if amount < 0 then amount = 0 end
    q.amount, q.after = amount, q.balance - amount
    if d.on ~= true then
        q.reason = "DONATE_OFF"
    elseif amount <= 0 then
        q.reason = "EMPTY"
    elseif amount > q.balance then
        q.reason = "NOT_ENOUGH_POINTS"
    elseif amount < q.min then
        q.reason = "DONATE_MIN"
    end
    q.ok = q.reason == nil
    return q
end

-- ===== tracker pins (state.pins: "d1".."d4" daily slots, "w1".."w3" weekly slots, "a:<achId>") =====
function C.pins() return C.state ~= nil and type(C.state.pins) == "table" and C.state.pins or {} end

function C.isPinned(id)
    for _, p in ipairs(C.pins()) do
        if p == id then return true end
    end
    return false
end

-- the mutation's fresh state redraws the pages and the panel; a refusal (TOO_MANY_PINS) shows why
function C.setPin(id, on)
    return C.send("pin", { id = id, on = on == true }, function(r)
        if not r.ok and Q.Draw ~= nil then Q.Draw.toast(Q.Draw.codeText(r.code), "", nil) end
    end)
end

-- the horde a player took off the tracker panel (its x, or the banner toggle): this horde only, in memory only, so a
-- relogin or the next horde (a new id) shows it again; its server-wide toasts stay quiet meanwhile (Entry.onToast)
function C.setHordeHidden(id)
    C.hordeHidden = id
    if Q.Hud ~= nil then Q.Hud.onData() end
    if Q.Window ~= nil then Q.Window.onData() end
end

-- ===== receive =====
local H = {}
C.handlers = H

function H.catalog(p)
    C.catalog = p
    C.invalidate()
    C.emit("catalog", p)
end

local function changed(old, new)
    if type(new) ~= "table" then return false end
    if type(old) ~= "table" then old = {} end
    for id, n in pairs(new) do
        if old[id] ~= n then return true end
    end
    for id in pairs(old) do
        if new[id] == nil then return true end   -- all tiers revoked; achvOff can stay the same then
    end
    return false
end

function H.state(p)
    -- states are not sure to come in the order sent: one from before a spend must not replace the one after it
    -- (the deltas that follow are for the newer one: H.delta). spendSeq only grows while connected.
    if C.state ~= nil and (tonumber(p.spendSeq) or 0) < C.spendSeq() then return end
    -- a tier or a revoke since the last state: with older totals the card would lag behind its tier, or come out too low
    local last = C.state or {}
    if changed(last.achv, p.achv) or changed(last.achvOff, p.achvOff) then C.recordsStale = true end
    C.state = p
    if type(p.now) == "number" then C.skew = p.now - getTimestampMs() end
    C.helloWaiting, C.helloTries, C.helloCode = false, 0, nil
    C.emit("state", p)
end

function H.delta(p)
    if C.state == nil then
        if not C.helloWaiting then C.hello() end
        return
    end
    -- a delta is for the state of its spendSeq only (server Sync), and never brings a spendSeq itself
    local seq = p.spendSeq
    p.spendSeq = nil
    if seq ~= nil and seq ~= C.spendSeq() then return end
    C.applyDelta(C.state, p)
    C.emit("delta", p)
end

-- Framework confirmations outlive their parent window. Only cancel the one opened by Quest.
local activeDialog, dialogApi
function C.showDialog(UI, opts)
    local reply = opts.onResult
    opts.onResult = function(ok, text)
        activeDialog, dialogApi = nil, nil
        reply(ok, text)
    end
    activeDialog, dialogApi = UI.Dialog.show(opts), UI.Dialog
end

local function clearAccount()
    if activeDialog then dialogApi.close(activeDialog, false) end
    if Q.Admin then Q.Admin.reset() end
    if Q.ExchangeDialog then Q.ExchangeDialog.close() end
    if Q.DonateDialog then Q.DonateDialog.close() end
    if Q.PledgeDialog then Q.PledgeDialog.close() end
    if Q.HordeResult then
        Q.HordeResult.pending, Q.HordeResult.s = nil, nil
        Q.HordeResult.close()
    end
    C.state, C.catalog, C.records, C.recordsBy, C.recordsAt, C.recordsSentAt, C.recordsError = nil, nil, nil, nil, nil, nil, nil
    C.recordsStale, C.recordsAskedAt = nil, nil
    C.boards, C.boardQueue, C.boardSentAt, C.boardInFlight, C.pending = {}, nil, nil, nil, {}
    C.spendRid, C.helloWaiting, C.helloCode, C.helloTries = nil, false, nil, 0
    C.invalidate()
    if Q.CorpseMark and (Q.CorpseMark.mark or Q.CorpseMark.body) then
        Q.CorpseMark.receive({ mark = false })
    elseif Q.HordeMap and Q.HordeMap.markers then
        Q.HordeMap.refresh()
    end
end

function H.result(p)
    -- The server throttles refusals per name: watch or track may get the only reply, before hello.
    if p.ok == false and p.code == "IDENTITY_UNVERIFIED" then
        clearAccount()
        C.helloCode = p.code
        C.emit("state", nil, nil)
        return
    end
    if p.ok == false and (p.command == "board" or p.command == "records" or p.command == "hello"
        or p.command == "hordeResult") then
        C.onQueryFailed(p)
    end
    C.settle(p)
    C.emit("result", p)
end

function H.admin(p)
    p.command = p.command or "admin"
    C.settle(p)
    C.emit("admin", p)
end

function H.board(p) C.onBoard(p) end

function H.records(p)
    local seq = recordsAnswered(p.requestId)
    if seq < (C.recordsSeq or 0) then return end   -- newer rows are here already
    C.recordsSeq, C.records, C.recordsAt, C.recordsError = seq, p, getTimestampMs(), nil
    local by = {}
    for _, r in ipairs(type(p.rows) == "table" and p.rows or {}) do
        if type(r) == "table" and r.stat ~= nil then by[r.stat] = r end
    end
    C.recordsBy = by
    -- the points only into the state they belong to (like a delta: H.delta)
    if C.state ~= nil and type(p.points) == "table" and p.spendSeq == C.spendSeq() then C.state.points = p.points end
    C.emit("records", p)
end

function H.toast(p) C.emit("toast", p) end

-- a horde's results (plan-horde-result 1029, item 2): pushed at the end to the players at the spot (push = true,
-- opens once the player is safe) or the answer to the Hordes page's View results (opens at once)
function H.hordeResult(p) if Q.HordeResult ~= nil then Q.HordeResult.receive(p) end end

-- { mark } or { mark = false }: this player's own corpse mark (CorpseMark.lua)
function H.corpseMark(p) if Q.CorpseMark ~= nil then Q.CorpseMark.receive(p) end end

-- { full, map = { user -> titleId } } at hello, { u, t } on a change (Titles.lua keeps the table)
function H.titles(p) C.emit("titles", p) end

-- { ids }: online ids of horde zombies the server just cleared (Hordes.finish). The server's removeFromWorld sends
-- no delete, so this client would keep them as remote zombies until lastRemoteUpdate passes 5000, counted
-- 1000 / LockFPS per update (IsoZombie.java:3294-3295, :3466-3469): 200 stayed 15-91 s at a 244 cap and ~85 fps
-- (quest-hclear-pre-1027a), longer the lower the frame rate.
-- Removed here like the engine's own ZombieDeleteOnClient does (ZombieDeleteOnClientPacket.java:44-47 ->
-- VirtualZombieManager.removeZombieFromWorld, VirtualZombieManager.java:70-76); owned ones too (the next
-- simulation packet just finds no zombie for that id, NetworkZombieSimulator.java:100-105, :294-298).
function H.hordeClear(p)
    if type(p.ids) ~= "table" then return end
    local want = {}
    for _, id in ipairs(p.ids) do want[id] = true end
    local list = getCell():getZombieList()
    for i = list:size() - 1, 0, -1 do   -- removeFromWorld takes it out of this list (IsoZombie.java:4366)
        local z = list:get(i)
        if want[z:getOnlineID()] then
            z:getEmitter():unregister()
            z:removeFromWorld()
            z:removeFromSquare()
        end
    end
end

function C.receive(cmd, payload)
    -- Do not let delayed state, deltas or records undo an explicit refusal before a new handshake.
    if C.helloCode == "IDENTITY_UNVERIFIED" or type(payload) ~= "table" then return end
    local h = H[cmd]
    if h == nil then return end
    local ok, err = pcall(h, payload)
    if not ok then C.log("receive " .. tostring(cmd) .. ": " .. tostring(err)) end
end

function C.onServerCommand(module, command, args)
    if module ~= K().MODULE then return end
    C.receive(command, args)
end

function C.onTick()
    local now = getTimestampMs()
    C.checkTimeouts(now)
    pumpHello(now)
    C.pumpBoard(now)
    boardTimeouts(now)
    recordsTimeout(now)
    if C.recordsStale and Q.Window ~= nil and Q.Window.visible() then C.requestRecords(false) end
end

-- first hello waits for the first OnTick after OnGameStart (MP: sending inside OnGameStart takes the
-- SinglePlayerClient path; ARCHITECTURE 6.4)
local function firstTick()
    Events.OnTick.Remove(firstTick)
    C.started = true
    C.hello()
end

function C.onGameStart()
    clearAccount()
    C.started = false
    Events.OnTick.Add(firstTick)
end

-- respawn comes through OnCreatePlayer after the session has started
function C.onCreatePlayer(playerNum)
    if playerNum == 0 and C.started then
        C.helloTries = 0
        C.recordsStale = true   -- the one-life counts start over
        C.hello()
    end
end

if first then
    Events.OnServerCommand.Add(function(module, command, args) MinidoracatQuest.Client.onServerCommand(module, command, args) end)
    Events.OnTick.Add(function() MinidoracatQuest.Client.onTick() end)
    Events.OnGameStart.Add(function() MinidoracatQuest.Client.onGameStart() end)
    Events.OnCreatePlayer.Add(function(playerNum) MinidoracatQuest.Client.onCreatePlayer(playerNum) end)
end
