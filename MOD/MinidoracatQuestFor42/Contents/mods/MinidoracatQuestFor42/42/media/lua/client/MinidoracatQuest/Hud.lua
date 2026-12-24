-- MinidoracatQuest/Hud.lua: the tracker panel (design round 7: a floating panel, only what the player pinned).
--   Up to LIMIT.MAX_PINS pinned quests / achievements with their progress, top left beside the vanilla sidebar,
--   and above them one horde row while a horde is announced, waits for players, runs or rests between waves (not a
--   pin, not counted); a Map button on its second line, an x on its first that takes this horde off the panel
--   (C.hordeHidden; the next horde shows again). After a horde, while its pushed results wait for the player to be
--   safe (HordeResult.pending), that row says so and has a Results button. A running squad contract of the player's
--   has a row after it (H.contractRow: not a pin, not counted, no x; plan points-play 2026-11-12 section 2).
--   Drag to move; the arrow or the MinidoracatQuest_Hud key (Entry.lua) collapses it to the title row (both go to
--   layout.ini); hovering a pin row shows an x that unpins it. Hidden while there is nothing to show, the player is
--   dead, the Esc menu is up or V hid the UI; it stays while the main window is open, so a Track press shows up at
--   once (user 2026-10-24), and windows draw over it (backMost). It never shows itself while the UI is hidden: the
--   vanilla V / Esc toggle restores what it hid.
--   Width (plan hud-width, user 2026-10-29): as wide as the widest row needs, between H.minWidth() and H.width(); a
--   horde or results row takes all of H.width(). Dragging the right edge sets a smaller cap (layout.ini maxW), a
--   double click or a drag past H.width() clears it; a panel in the right half keeps its right edge when the width
--   changes. With the automatic width a text the cap cuts wraps instead (D.wrap; up to 3 lines, the row grows; a
--   dragged cap still cuts them). The background alpha is the HudOpacity MOD option; under 80 % the text gets a
--   shadow (Draw.renderOps).
--   Data: state.pins, state.trk, state.hordes and state.contracts, kept fresh by the server while the panel is on
--   ("track"; Sync.lua).
--   Texts and widths are laid out when the data changes; render only walks the op list (Draw canvas).

if isServer() then return end

require "MinidoracatQuest/Client"
require "MinidoracatQuest/Draw"
require "MinidoracatQuest/Window"
require "MinidoracatQuest/PageAchievements"
require "MinidoracatQuest/HordeResult"
require "MinidoracatQuest/PageContracts"

local Q = MinidoracatQuest
local C, D, W = Q.Client, Q.Draw, Q.Window
local first = Q.Hud == nil
local H = Q.Hud or {}
Q.Hud = H

H.LAYOUT_KEY = "MinidoracatQuestHud"
H.SYNC_MS = 500
H.PAD = 8
H.show = H.show ~= false     -- MOD option "ShowHud" (Entry.lua)
H.opacity = H.opacity or 0.8 -- MOD option "HudOpacity" / 100 (Entry.lua); 0.8 is the framework's surface alpha
H.SHADOW_BELOW = 0.8         -- a lighter background than this gives the text a shadow
H.GRIP = 8                   -- the right edge that resizes
H.DOUBLE_MS = 500            -- two presses on that edge this close: back to the automatic width

-- ===== model (harness tests these) =====
-- the live horde the panel shows: not the one the player took off it
local function shownHorde(state)
    local hs = type(state) == "table" and type(state.hordes) == "table" and state.hordes or nil
    local h = hs and D.hordeLive(hs.cur)
    if h == nil or (C.hordeHidden ~= nil and h.id == C.hordeHidden) then return nil end
    return h
end

-- the horde row: { id = "horde", horde = true, hordeId, tag, name, time, line, prog?, target?, mapX?, mapY? } or nil.
-- Every countdown says what it counts to (design 1): announced "4:29 to the start", waiting "Waiting 52:10" (after a
-- server start, until holdUntil: "Resumes in 9:30"), active "52:10 left", rest "0:24 to the next wave". When N > 1 the
-- name is "Wave W/N - <spot>", the spot without its town
-- (D.hordeName spotOnly; the design mock), so the prefix and the countdown leave room for the spot. Line 2 starts with
-- the coordinates, so a long language cuts the rule, not the spot (design 5.2); active shows who joined (1+ kill) and
-- cleared / wave size. mapX / mapY: the Map button (every live state, while the vanilla map is allowed)
function H.hordeRow(state, now)
    local h = shownHorde(state)
    if h == nil then return nil end
    now = now or C.serverNow()
    local st = h.state
    local r = { id = "horde", horde = true, hordeId = h.id, tag = getText("IGUI_MQ_Horde_Tag"), name = D.hordeName(h, true),
        state = st }
    if st == "active" then
        local n = tonumber(h.size) or 0
        r.prog, r.target = math.max(0, n - (tonumber(h.left) or 0)), n
        r.time = getText("IGUI_MQ_UI_Left", D.countdown((tonumber(h.endsAt) or now) - now))
        r.line = getText("IGUI_MQ_Horde_HudActive", D.num(tonumber(h.joined) or 0), D.num(r.prog), D.num(n))
    elseif st == "waiting" then
        local hold = (tonumber(h.holdUntil) or 0) - now
        r.time = hold > 0 and getText("IGUI_MQ_Horde_ResumesIn", D.countdown(hold))
            or getText("IGUI_MQ_Horde_WaitLeft", D.countdown((tonumber(h.expireAt) or now) - now))
        -- a wave a restart cut off (h.resume) says how many come back; none left: it clears as someone comes near
        if hold > 0 and h.resume and (tonumber(h.left) or 0) > 0 then
            r.line = getText("IGUI_MQ_Horde_HudResume", tostring(h.x), tostring(h.y), D.num(tonumber(h.left) or 0))
        else
            r.line = getText("IGUI_MQ_Horde_HudWait", tostring(h.x), tostring(h.y))
        end
    elseif st == "rest" then
        r.time = getText("IGUI_MQ_Horde_NextIn", D.countdown((tonumber(h.nextAt) or now) - now))
        r.line = getText("IGUI_MQ_Horde_HudRest", tostring((tonumber(h.wave) or 1) + 1))
    else
        r.time = getText("IGUI_MQ_Horde_StartsIn", D.countdown((tonumber(h.startMs) or now) - now))
        r.line = getText("IGUI_MQ_Horde_HudSoon", tostring(h.x), tostring(h.y))
    end
    if D.HORDE_MAP[st] and D.mapAllowed() then r.mapX, r.mapY = tonumber(h.x), tonumber(h.y) end
    return r
end

-- pushed results waiting for the player to be safe (no live horde row): { id = "result", horde = true, result, tag,
-- name, line, state } or nil; the chip is green for a cleared horde
function H.resultRow()
    local s = Q.HordeResult.pending
    if s == nil then return nil end
    local key = s.state == "success" and "IGUI_MQ_Horde_HudDone_success" or "IGUI_MQ_Horde_HudDone_failed"
    return { id = "result", horde = true, result = s, tag = getText("IGUI_MQ_Horde_Tag"), name = getText(key, D.hordePlace(s)),
        line = getText("IGUI_MQ_Horde_HudResultWait"), state = s.state }
end

-- the player's running squad contract: { id = "contract", contract = true, tag, name, time, prog, target, color } or
-- nil; time counts down by the second like the horde row's
function H.contractRow(state, now)
    local ct = type(state) == "table" and type(state.contracts) == "table" and state.contracts or nil
    local c = ct ~= nil and type(ct.mine) == "table" and ct.mine or nil
    if c == nil or c.state ~= "active" then return nil end
    now = now or C.serverNow()
    return { id = "contract", contract = true, tag = getText("IGUI_MQ_Contract_Tag"), name = Q.PageContracts.name(c.tpl),
        time = getText("IGUI_MQ_UI_Left", D.countdown((tonumber(c.endsAt) or now) - now)), prog = tonumber(c.prog) or 0,
        target = tonumber(c.target) or 0, color = D.EXTRA.gold }
end

-- the horde row first, then the contract row, then one row per pin that still names something: { id, tag, name, prog,
-- target, done, pts, color }
function H.rows(state, defs, now)
    local out = {}
    if type(state) ~= "table" then return out end
    out[1] = H.hordeRow(state, now) or H.resultRow()
    out[#out + 1] = H.contractRow(state, now)
    local trk = type(state.trk) == "table" and state.trk or {}
    local achv = type(state.achv) == "table" and state.achv or {}
    for _, id in ipairs(type(state.pins) == "table" and state.pins or {}) do
        local kind, n = string.match(tostring(id), "^([dw])(%d)$")
        if kind ~= nil then
            local list = state[kind == "d" and "day" or "week"]
            local q = type(list) == "table" and type(list.quests) == "table" and list.quests[tonumber(n)] or nil
            if type(q) == "table" and (q.state == "active" or q.state == "done") then
                local tag = q.shared and "IGUI_MQ_UI_Shared" or (kind == "d" and "IGUI_MQ_UI_HudDaily" or "IGUI_MQ_UI_HudWeekly")
                out[#out + 1] = { id = id, tag = getText(tag), name = D.questName(q), prog = tonumber(q.prog) or 0,
                    target = tonumber(q.target) or 0, done = q.state == "done",
                    pts = tonumber(q.ptsNow) or tonumber(q.pts) or 0 }
            end
        else
            local aid = string.match(tostring(id), "^a:(.+)$")
            local a = aid ~= nil and defs.achById[aid] or nil
            if a ~= nil then
                local t = type(trk[aid]) == "table" and trk[aid] or {}
                -- off 0: the server already took a revoke off trk (Sync.trk)
                local m = Q.PageAchievements.model(a, tonumber(t.t) or achv[aid] or 0, { life = t.v, total = t.v }, 0)
                if not m.maxed and m.nextTier ~= nil then
                    out[#out + 1] = { id = id, tag = getText("IGUI_MQ_UI_HudAch"),
                        name = D.achName(a) .. " " .. D.tierName(m.nextTier), prog = m.value or 0, target = m.target or 0,
                        color = D.tierColor(m.nextTier) }
                end
            end
        end
    end
    return out
end

-- ===== geometry =====
-- the cap: wider with the font and the screen (the spot name and line 2's count and Map button need the room), never
-- narrower than 0.3.1's min(360, 20 x font) (1024 wide at 16 px: 320, not 260; review 1029 r1, C3)
function H.width()
    local fh = D.fontH()
    return math.max(260, math.min(360, 20 * fh), math.min(24 * fh, math.floor(getCore():getScreenWidth() / 4)))
end
-- the narrowest the panel gets, also the narrowest cap a drag sets (192 px at 16 px)
function H.minWidth() return 12 * D.fontH() end
function H.countText(r) return getText("IGUI_MQ_UI_Progress", D.num(math.min(r.prog, r.target)), D.num(r.target)) end
-- the widest count of the open pin rows: the counts share one right-aligned column and every bar ends left of it
function H.countW(rows)
    local w = 0
    for _, r in ipairs(rows) do
        if not r.horde and not r.done then w = math.max(w, D.textW(H.countText(r))) end
    end
    return w
end
-- what the widest row needs, between H.minWidth() and the cap (H.width(), or maxW when the player dragged a smaller
-- one; a maxW under the floor, saved with a smaller font or edited in layout.ini, is held to it). A horde or results
-- row takes the whole cap: its layout was checked at H.width() in 12 languages (review 1029: long spot names). The
-- sums follow H.layout: the title row (star 20, gap 8, arrow 16), line 1 of a row (chip, 6, name, 16 for the hover
-- x), line 2 (a bar of 4 x font, 8, the count column), a done row (name, 24, points, 16)
function H.fitWidth(rows, maxW)
    local cap, fh, pad = H.width(), D.fontH(), H.PAD
    local least = math.min(H.minWidth(), cap)
    if maxW ~= nil then cap = math.max(least, math.min(cap, maxW)) end
    if rows[1] ~= nil and rows[1].horde then return cap end
    local need = 2 * pad + 44 + D.textW(getText("IGUI_MQ_UI_HudTitle"))
        + D.textW(getText("IGUI_MQ_UI_Count", tostring(#rows), tostring(Q.Contract.LIMIT.MAX_PINS)))
    local countW = H.countW(rows)
    for _, r in ipairs(rows) do
        local name = D.chipW(r.tag) + 6 + D.textW(r.name)
        -- the contract countdown: its widest form, so the panel does not move as the digits change
        if r.contract then need = math.max(need, 2 * pad + name + 8 + D.textW(getText("IGUI_MQ_UI_Left", "00:00:00"))) end
        if r.done then
            need = math.max(need, 2 * pad + name + 40 + D.textW(getText("IGUI_MQ_UI_PlusPoints", D.num(r.pts))))
        else
            need = math.max(need, 2 * pad + name + 16, 2 * pad + countW + 8 + 4 * fh)
        end
    end
    return math.min(cap, math.max(least, need))
end
-- a new width: a panel in the right half keeps its right edge, except while the player drags that edge. A panel
-- that was never moved sits at H.defaultXY(), in the left half
function H.fit(p, w)
    if w == p.width then return end
    if p.sizing == nil and p.x + p.width / 2 > getCore():getScreenWidth() / 2 then p:setX(p.x + p.width - w) end
    p:setWidth(w)
end
function H.titleH() return D.fontH() + 10 end
-- an open row: tag + name, then bar + progress (long DE / FR / RU names keep the full width); a done row: one line.
-- The horde row is 4 px taller: its Map hit box spans line 2 (24 px and more) without reaching the next row's unpin.
-- r.more: the lines its wrapped texts added (H.layout sets it, so the hit boxes and the scenario's rowH agree)
function H.rowH(r)
    local lh = D.fontH(nil)
    return D.chipH() + (r.done and 6 or (2 + lh + (r.horde and 10 or 6))) + (r.more or 0) * (lh + 2)
end

function H.defaultXY()
    local data = getPlayerData and getPlayerData(0) or nil
    local eq = data and data.equipped or nil
    local x = eq ~= nil and eq.getRight ~= nil and (eq:getRight() + 12) or (getPlayerScreenLeft(0) + 70)
    local y = getPlayerScreenTop(0) + 10
    -- the vanilla inventory starts as a title bar across the top (ISPlayerDataObject: x = w / 2 - w / 3, y = 0):
    -- when the panel would run under that bar, it starts below it
    local inv = data and data.playerInventory or nil
    if inv ~= nil and inv:isVisible() and inv:getX() < x + H.width() and inv:getRight() > x
        and inv:getY() < y + H.titleH() then
        y = math.max(y, inv:getY() + inv:titleBarHeight() + 6)
    end
    return x, y
end

function H.clamp(p)
    local core = getCore()
    local x = math.max(0, math.min(p.x, core:getScreenWidth() - p.width))
    local y = math.max(0, math.min(p.y, core:getScreenHeight() - p.height))
    if x ~= p.x then p:setX(x) end
    if y ~= p.y then p:setY(y) end
end

-- layout.ini now (the path the game runs on every save; the Dock does the same)
function H.persist()
    local LM = ISLayoutManager
    if LM ~= nil and type(LM.windows) == "table" and LM.windows[H.LAYOUT_KEY] ~= nil and LM.OnPostSave then
        pcall(LM.OnPostSave)
    end
end

-- ===== layout: background, title row (star, name, pin count, arrow), the horde row, one row per pin =====
-- the horde row is not a pin (no unpin x) and only an active horde draws in the horde red, the others in its orange;
-- p.hordeTime is what onTick compares. Its x sits at the right of line 1, always shown (red under the mouse, render):
-- hit box p.hideHit, at least 20 px wide and the line's height, the countdown left of it. The Map button sits at the
-- right of line 2: hit box p.mapHit, the whole line 2 (24 px and more) up to the next row; while it runs line 2
-- puts the count text and the button first and the bar takes what is left (none under 24 px). Neither hit box is
-- in p.hits (those are unpin targets); their hover texts go through the canvas tips. In the rest the countdown
-- opens line 2 instead: "Next wave in 0:38" beside "Wave 2/3 cleared" left no room for the spot even in English
-- (quest-hui-en-1027a; ES kept "Oleada 2..."). The results row: a Results button at the right of line 1
-- (p.resultHit), the wait note on line 2. With the automatic width (wrap) a name that would take more than 2 lines
-- beside the countdown moves the countdown to line 2 like the rest (TR at font size 5), and a text that does not
-- fit beside a countdown on line 2 starts on the next line; the texts stay left of the Map button.
local function tip(b, x, y, w, h, text)
    local tips = b.cv.tips
    tips[#tips + 1] = { x = x, y = y, w = w, h = h, text = text, tw = D.textW(text), th = D.fontH() }
end

-- s at x, y in maxW: one line cut to fit (fitText: it fits, a dragged cap, or no framework wrap), else up to `most`
-- lines (D.wrap), the last one cut with the whole text as its hover tip; returns the number of lines
local function textLines(b, x, y, s, maxW, token, wrap, most, lines)
    if not lines and (not wrap or D.textW(s, nil) <= maxW or not D.has(b.UI, "textWrap")) then
        b:fitText(x, y, s, maxW, token)
        return 1
    end
    local ls, step = lines or D.wrap(b.UI, s, maxW, nil), D.fontH(nil) + 2
    local n = math.min(#ls, most)
    for i = 1, n - 1 do b:text(x, y + (i - 1) * step, ls[i], token, nil) end
    local last = n < #ls and table.concat(ls, " ", n) or ls[n]
    local shown = D.fit(b.UI, last, maxW, nil)
    local tw = b:text(x, y + (n - 1) * step, shown, token, nil)
    if shown ~= last then tip(b, x, y + (n - 1) * step, math.max(tw, 1), step - 2, s) end
    return n
end

local function resultRowOps(b, r, y, w, pad, lh, wrap)
    local nameX = pad + b:chip(pad, y, r.tag, r.state == "success" and D.EXTRA.success or "textMuted") + 6
    local label = getText("IGUI_MQ_Horde_ResultBtn")
    local bw = D.textW(label) + 12
    local bx = w - pad - bw
    b:border(bx, y + 1, bw, lh + 2, "textMuted")
    b:text(bx + 6, y + 3, label, "text")
    b.cv.resultHit = { x0 = bx, y0 = y, x1 = bx + bw, y1 = y + D.chipH() }
    local n = textLines(b, nameX, y + 3, r.name, bx - 6 - nameX, "text", wrap, 3, nil)
    local n2 = textLines(b, pad, y + D.chipH() + 2 + (n - 1) * (lh + 2), r.line, w - 2 * pad, "textMuted", wrap, 3, nil)
    r.more = n + n2 - 2
end

local function hordeRowOps(b, r, y, w, pad, lh, wrap)
    if r.result then return resultRowOps(b, r, y, w, pad, lh, wrap) end
    local tok = r.state == "active" and D.EXTRA.horde or D.EXTRA.hordeSoon
    local nameX = pad + b:chip(pad, y, r.tag, tok) + 6
    local ch, step = D.chipH(), lh + 2
    local xr = w - pad - 18
    b.cv.hideHit = { x0 = xr, y0 = y, x1 = w, y1 = y + ch, xx = w - pad - 12, ty = y + 3, id = r.hordeId }
    -- the short label (one line on the panel); the long MuteTip is on the daily / hordes page button
    tip(b, xr, y, w - xr, ch, getText("IGUI_MQ_Horde_MuteHud"))
    local down, lines = r.state == "rest", nil
    if not down and wrap and D.has(b.UI, "textWrap") then
        local room = xr - 12 - D.textW(r.time, nil) - nameX
        if D.textW(r.name, nil) > room then
            if room > 0 then lines = D.wrap(b.UI, r.name, room, nil) end
            if not lines or #lines > 2 then down, lines = true, nil end
        end
    end
    local tw = down and 0 or b:textRight(xr - 4, y + 3, r.time, tok) + 8
    local n = textLines(b, nameX, y + 3, r.name, xr - 4 - tw - nameX, "text", wrap, 3, lines)
    local ly = y + ch + 2 + (n - 1) * step
    local top2 = ly
    local right, bx, bw = w - pad, nil, nil
    if r.mapX ~= nil then
        local label = getText("IGUI_MQ_UI_Map")
        local bh = lh + 2
        bw = D.textW(label) + 12
        bx = w - pad - bw
        b:border(bx, ly - 1, bw, bh, "textMuted")
        b:text(bx + 6, ly, label, "text")
        tip(b, bx, ly - 1, bw, bh, getText("IGUI_MQ_UI_ShowOnMap"))
        right = bx - 6
    end
    local lx = down and pad + b:text(pad, ly, r.time, tok) + 6 or pad
    local moved = 0
    local lineW = D.textW(r.line, nil)
    if wrap and lx > pad and lineW > right - lx then ly, lx, moved = ly + step, pad, 1 end
    local n2 = 1
    if r.target == nil or lineW > right - lx then
        -- a count that does not fit is wrapped or cut from the left edge (right-aligned it would draw past it), no bar (C5)
        n2 = textLines(b, lx, ly, r.line, right - lx, "textMuted", wrap, 3, nil)
    else
        local pw = b:textRight(right, ly, r.line, "textMuted")
        local barW = right - lx - pw - 8
        if barW >= 24 then
            b:bar(lx, ly + math.floor((lh - 4) / 2), barW, 4, r.target > 0 and r.prog / r.target or 0, D.EXTRA.horde)
        end
    end
    r.more = n - 1 + moved + n2 - 1
    if bx ~= nil then
        b.cv.mapHit = { x0 = bx, y0 = top2 - 2, x1 = bx + bw, y1 = y + H.rowH(r) - 2, x = r.mapX, y = r.mapY }
    end
end

-- cut: lay out without wrapping (wrapped rows came out taller than the screen)
function H.layout(p, cut)
    H.dirty = false
    local rows = H.rows(C.state, C.defs())
    local pins = 0
    for _, r in ipairs(rows) do if not r.horde and not r.contract then pins = pins + 1 end end
    p.rows, p.hits, p.mapHit, p.hideHit, p.resultHit = rows, {}, nil, nil, nil
    p.hordeTime = rows[1] ~= nil and rows[1].horde and rows[1].time or nil
    local cr = H.contractRow(C.state)
    p.contractTime = cr ~= nil and cr.time or nil
    H.fit(p, H.fitWidth(rows, p.maxW))
    p.textShadow = H.opacity < H.SHADOW_BELOW
    local b = D.begin(p)
    local pad, w, lh = H.PAD, p.width, D.fontH()
    local th = H.titleH()
    local wrap = p.maxW == nil and not cut   -- a cap the player dragged cuts the texts (hover shows them whole)
    local s = b.colors.surface
    b:fill(0, 0, w, 0, { r = s.r, g = s.g, b = s.b, a = H.opacity })
    b:border(0, 0, w, 0, "border")
    local bg = p.n - 1   -- background and frame: their height is known once the (maybe wrapped) rows are laid out
    b:icon(pad, pad - 1, 14, "markerStar", D.EXTRA.gold, "*")
    local tw = b:text(pad + 20, pad - 3, getText("IGUI_MQ_UI_HudTitle"), "text")
    b:text(pad + 28 + tw, pad - 3, getText("IGUI_MQ_UI_Count", tostring(pins), tostring(Q.Contract.LIMIT.MAX_PINS)),
        "textMuted")
    b:arrow(w - pad - 8, pad + math.floor(lh / 2) - 4, not p.collapsed, "textMuted")
    local y = th
    if not p.collapsed then
        local xRight = w - pad - 16   -- room for the hover x
        local countW = H.countW(rows)
        for _, r in ipairs(rows) do
            local top = y
            local nameX = not r.horde and pad + b:chip(pad, y, r.tag, r.contract and D.EXTRA.gold or "textMuted") + 6
            if r.horde then
                hordeRowOps(b, r, y, w, pad, lh, wrap)
            elseif r.done then
                local pw = b:textRight(xRight, y + 3, getText("IGUI_MQ_UI_PlusPoints", D.num(r.pts)), D.EXTRA.success)
                b:icon(xRight - pw - 16, y + 3, 14, "check", D.EXTRA.success, "v")
                b:fitText(nameX, y + 3, r.name, xRight - pw - 24 - nameX, "textMuted")
            else
                local tw = r.time ~= nil and b:textRight(w - pad, y + 3, r.time, D.EXTRA.gold) + 8 or 0
                local nameW = (r.time ~= nil and w - pad - tw or xRight) - nameX
                -- At very narrow widths a column of single letters is no more useful than a tip.
                r.more = textLines(b, nameX, y + 3, r.name, nameW, "text", wrap and nameW >= 3 * lh, 3, nil) - 1
                local ly = y + D.chipH() + 2 + r.more * (lh + 2)
                b:textRight(w - pad, ly, H.countText(r), "textMuted")
                b:bar(pad, ly + math.floor((lh - 4) / 2), w - 2 * pad - countW - 8, 4, r.target > 0 and r.prog / r.target or 0,
                    r.color or "accent")
            end
            y = y + H.rowH(r)
            if not r.horde and not r.contract then
                p.hits[#p.hits + 1] = { id = r.id, y0 = top - 2, y1 = y - 2, xx = w - pad - 12, ty = top + 3 }
            end
        end
    end
    local h = y + pad
    if wrap and h > getCore():getScreenHeight() then return H.layout(p, true) end
    p.ops[bg].h, p.ops[bg + 1].h = h, h
    p.gripTip = getText("IGUI_MQ_UI_HudResize")
    p.gripTipW = D.textW(p.gripTip) + 12
    p:setHeight(h)
    H.clamp(p)
end

-- ===== panel (derived on first use so the offline harness can load this file) =====
local Panel = nil

local function panelClass()
    if Panel ~= nil then return Panel end
    Panel = ISPanel:derive("MinidoracatQuestHud")
    function Panel:prerender() end
    function Panel:render() MinidoracatQuest.Hud.render(self) end
    function Panel:onMouseDown(x, y) return MinidoracatQuest.Hud.onMouseDown(self, x, y) end
    function Panel:onMouseUp(x, y) return MinidoracatQuest.Hud.onMouseUp(self, x, y, false) end
    function Panel:onMouseUpOutside(x, y) return MinidoracatQuest.Hud.onMouseUp(self, x, y, true) end
    -- while the right edge is dragged the moves resize it; otherwise ISPanel moves the panel
    function Panel:onMouseMove(dx, dy)
        if self.sizing ~= nil then return MinidoracatQuest.Hud.onSizing(self) end
        return ISPanel.onMouseMove(self, dx, dy)
    end
    function Panel:onMouseMoveOutside(dx, dy)
        if self.sizing ~= nil then return MinidoracatQuest.Hud.onSizing(self) end
        return ISPanel.onMouseMoveOutside(self, dx, dy)
    end
    function Panel:onRightMouseDown() return false end
    function Panel:onRightMouseUp() return false end
    function Panel:SaveLayout(name, layout)
        layout.x, layout.y, layout.width = self.x, self.y, self.width
        layout.moved = tostring(self.moved == true)
        layout.collapsed = tostring(self.collapsed == true)
        layout.maxW = self.maxW   -- the dragged cap; nil (automatic) drops the key
    end
    function Panel:RestoreLayout(name, layout)
        self.collapsed = layout.collapsed == "true"
        self.maxW = tonumber(layout.maxW)
        local x, y, w = tonumber(layout.x), tonumber(layout.y), tonumber(layout.width)
        if layout.moved == "true" and x ~= nil and y ~= nil then
            self.moved = true
            self:setX(x)
            self:setY(y)
            -- the width x was saved with (0.4.0 saved none: it was H.width(), what H.build made the panel), so
            -- H.fit keeps a right-half panel's right edge
            if w ~= nil then self:setWidth(w) end
        end
        MinidoracatQuest.Hud.dirty = true
    end
    return Panel
end

local function drawX(p, xx, ty, c)
    if not p.UI.Icons.draw(p, "close", xx, ty + 1, 12, c) then
        p:drawTextCentre("x", xx + 6, ty, c.r, c.g, c.b, 1, UIFont.Small)
    end
end

local function inside(m, x, y) return m ~= nil and x >= m.x0 and x < m.x1 and y >= m.y0 and y < m.y1 end

-- the right edge below the title row, outside the horde row's buttons: a drag sets the cap, a double click clears it
function H.onGrip(p, x, y)
    return not p.collapsed and x >= p.width - H.GRIP and y >= H.titleH()
        and not inside(p.hideHit, x, y) and not inside(p.resultHit, x, y) and not inside(p.mapHit, x, y)
end

-- the handle, only while the mouse is on the edge or drags it (plan hud-width). On the edge a hover text beside the
-- panel, on the side with room: the canvas tips draw inside the panel, which may be narrower than the text
local function drawGrip(p)
    local top = H.titleH()
    local gh = math.min(2 * D.fontH(), p.height - top - H.PAD)
    local c = p.theme.colors.text
    if gh > 0 then p:drawRect(p.width - 5, top + math.floor((p.height - top - gh) / 2), 3, gh, 1, c.r, c.g, c.b) end
    if p.sizing ~= nil or p.gripTip == nil then return end
    local w, th = p.gripTipW, D.fontH()
    local x = p.width + 6
    if p.x + x + w > getCore():getScreenWidth() then x = -w - 6 end
    local y = math.max(0, p:getMouseY() - math.floor(th / 2) - 3)
    p:drawRect(x, y, w, th + 6, 0.95, 0.05, 0.05, 0.05)
    p:drawRectBorder(x, y, w, th + 6, 1, 0.4, 0.4, 0.4)
    p:drawText(p.gripTip, x + 6, y + 3, 1, 1, 1, 1, UIFont.Small)
end

function H.render(p)
    D.renderOps(p)
    if p.collapsed then return end
    local over = p:isMouseOver()
    local mx, my = p:getMouseX(), p:getMouseY()
    local colors = p.theme.colors
    local hx = p.hideHit
    if hx ~= nil then drawX(p, hx.xx, hx.ty, over and inside(hx, mx, my) and colors.errorText or colors.textMuted) end
    if p.sizing ~= nil or over and H.onGrip(p, mx, my) then
        drawGrip(p)   -- a press here resizes: no red x that says it unpins
        return
    end
    if not over then return end
    for _, r in ipairs(p.hits or {}) do
        if my >= r.y0 and my < r.y1 then
            drawX(p, r.xx, r.ty, mx >= r.xx - 4 and colors.errorText or colors.textMuted)
            return
        end
    end
end

function H.onMouseDown(p, x, y)
    if y < H.titleH() and x >= p.width - H.PAD - 20 then
        H.toggleCollapsed(p)
        return true
    end
    if not p.collapsed then
        if inside(p.hideHit, x, y) then
            C.setHordeHidden(p.hideHit.id)
            return true
        end
        if inside(p.resultHit, x, y) then
            Q.HordeResult.open(Q.HordeResult.pending)
            return true
        end
        local m = p.mapHit
        if inside(m, x, y) then
            D.showOnMap(0, m.x, m.y)
            return true
        end
        if H.onGrip(p, x, y) then
            local now = getTimestampMs()
            if p.gripAt ~= nil and now - p.gripAt < H.DOUBLE_MS then
                p.gripAt, p.maxW = nil, nil   -- a double click: the automatic width again
                H.layout(p, false)
                H.persist()
            else
                p.gripAt, p.sizing = now, { dx = p.width - x }
            end
            return true
        end
        for _, r in ipairs(p.hits or {}) do
            if y >= r.y0 and y < r.y1 and x >= r.xx - 4 then
                C.setPin(r.id, false)
                return true
            end
        end
    end
    p.dragX, p.dragY = p.x, p.y
    ISPanel.onMouseDown(p, x, y)
    return true
end

-- while the right edge is dragged: the cap follows the mouse, a drag past H.width() makes it automatic again; a
-- release the panel missed (the button is up) ends it
function H.onSizing(p)
    if not isMouseButtonDown(0) then return H.endSizing(p) end
    local cap, w = H.width(), math.floor(p:getMouseX() + p.sizing.dx)
    if w >= cap then p.maxW = nil else p.maxW = math.max(math.min(H.minWidth(), cap), w) end
    H.layout(p, false)
end

function H.endSizing(p)
    p.sizing = nil
    H.persist()
end

function H.onMouseUp(p, x, y, outside)
    if p.sizing ~= nil then
        H.endSizing(p)
        return true
    end
    local moving = p.moving
    if outside then ISPanel.onMouseUpOutside(p, x, y) else ISPanel.onMouseUp(p, x, y) end
    if moving and (p.x ~= p.dragX or p.y ~= p.dragY) then
        p.moved = true
        H.clamp(p)
        H.persist()
    end
    return true
end

function H.build()
    local UI = D.ui(W.CAPS)
    if UI == nil then return nil end
    local cls = panelClass()
    local x, y = H.defaultXY()
    local p = cls:new(x, y, H.width(), 40)
    p:initialise()
    p.UI, p.theme, p.ops, p.n, p.tips, p.hits = UI, D.theme(UI), {}, 0, {}, {}
    p.moveWithMouse = true
    p.background = false
    p:addToUIManager()
    -- a passive overlay under every window, also the ones built before it (inventory, a character window left open):
    -- the engine moves back-most elements to the bottom on every update, after a drag's bringToTop too
    -- (UIManager.java:562-568)
    p:backMost()
    p:setVisible(false)
    H.panel = p
    if ISLayoutManager and ISLayoutManager.RegisterWindow then
        pcall(ISLayoutManager.RegisterWindow, H.LAYOUT_KEY, cls, p)
    end
    H.dirty = true
    return p
end

-- ===== visibility =====
local function uiHidden()
    if ISUIHandler ~= nil and ISUIHandler.allUIVisible == false then return true end
    local ms = MainScreen and MainScreen.instance
    return ms ~= nil and ms.inGame == true and ms:isReallyVisible() == true
end

-- something to show: a pin, a horde players can see (not the one taken off the panel) or results waiting for the
-- player to be safe (same hide rules for all)
function H.wanted()
    if not H.show or C.state == nil or uiHidden() then return false end
    if #C.pins() == 0 and shownHorde(C.state) == nil and Q.HordeResult.pending == nil and H.contractRow(C.state) == nil then
        return false
    end
    local p = getSpecificPlayer(0)
    return p ~= nil and not p:isDead()
end

function H.sync()
    local want = H.wanted()
    local p = H.panel
    if want and p == nil then p = H.build() end
    if p == nil then return end
    if want and H.dirty then H.layout(p, false) end
    want = want and #(p.rows or {}) > 0
    if want ~= (p:isVisible() == true) then p:setVisible(want) end
end

function H.onData()
    H.dirty = true
    H.sync()
end

-- the option changed: the server stops or starts the deltas for the panel
function H.setShown(on)
    H.show = on ~= false
    if C.state ~= nil then C.send("track", { on = H.show }) end
    H.sync()
end

-- the arrow and the MinidoracatQuest_Hud key (Entry.lua): fold to the title row and back (layout.ini right away);
-- the key does nothing while the panel is not shown
function H.toggleCollapsed(p)
    p = p or H.panel
    if p == nil or not p:isVisible() then return false end
    p.collapsed = not p.collapsed
    H.layout(p, false)
    H.persist()
    return true
end

-- the HudOpacity MOD option (Entry.lua) as an alpha: the next layout repaints the background and turns the shadow on
function H.setOpacity(a)
    if a == H.opacity then return end
    H.opacity = a
    H.dirty = true
    H.sync()
end

-- every 500 ms; a shown horde countdown lays the panel out again only when its text changed (once a second while it runs)
function H.onTick()
    local now = getTimestampMs()
    if H.lastSync ~= nil and now - H.lastSync < H.SYNC_MS then return end
    H.lastSync = now
    local p = H.panel
    if p ~= nil and p.hordeTime ~= nil then
        local r = H.hordeRow(C.state)
        if r == nil or r.time ~= p.hordeTime then H.dirty = true end
    end
    if p ~= nil and p.contractTime ~= nil then
        local r = H.contractRow(C.state)
        if r == nil or r.time ~= p.contractTime then H.dirty = true end
    end
    H.sync()
end

function H.onResolutionChange()
    local p = H.panel
    if p == nil then return end
    H.dirty = true   -- the next layout takes the new H.width() (H.fitWidth)
    if not p.moved then
        local x, y = H.defaultXY()
        p:setX(x)
        p:setY(y)
    end
    H.clamp(p)
end

if first then
    for _, ev in ipairs({ "state", "delta", "catalog" }) do
        C.on(ev, "hud", function() MinidoracatQuest.Hud.onData() end)
    end
    C.on("hello", "hud", function()
        if MinidoracatQuest.Hud.show then MinidoracatQuest.Client.send("track", { on = true }) end
    end)
    Events.OnTick.Add(function() MinidoracatQuest.Hud.onTick() end)
    Events.OnResolutionChange.Add(function() MinidoracatQuest.Hud.onResolutionChange() end)
end
