-- MinidoracatQuest/PageDaily.lua: daily page (spec 1.3, 2, 3, 5, 6; player UI redesign 2026-12-12): the horde banner,
--   header with the reset countdown, the today card (done n / total, how many more for the streak, seven weekday
--   dots), the "pick themes" hint while no preference is set, one-line event bars, the newbie card (two columns),
--   "Today's quests" with the personal quest cards (two rows: theme, name, points / bar, Track, swap; a paid swap once
--   the free ones are used, plan points-sinks 1), the server-wide card, and the streak block (the Streak shield card
--   beside the milestones, the rule). questCard / shieldCard / hordeBlock are shared with the weekly, Points and
--   Hordes pages.

if isServer() then return end

require "MinidoracatQuest/Client"
require "MinidoracatQuest/Draw"
require "MinidoracatQuest/Window"

local Q = MinidoracatQuest
local C, D, W = Q.Client, Q.Draw, Q.Window
local P = Q.PageDaily or {}
Q.PageDaily = P

local PAD, GAP = D.PAD, D.GAP
local CARD_PAD = 10

-- ===== quest card =====
-- o = { key, frame, tag, tagToken, barToken, foot = { text, token }, swap = { slot, enabled, pay? } | nil, noSwapText,
--       noSwapToken, pin = tracker id ("d1".."d4", "w1".."w3") }; swap.pay: a paid swap at that price (plan points-sinks 1)
-- Two rows (design 2026-12-12): theme text, the quest, multiplier and points on the right (done: a check and "banked
-- +N"); then the bar, the count, Track and the swap button (or the note / foot in its place). A name that leaves the
-- row too little room goes under it; a bar left too short gets a line of its own; a swap button or note wider than
-- 35 % of the card goes under the row. Returns the y below the card
function P.questCard(b, page, x, y, w, q, o)
    local lh, ch = D.fontH(nil), D.chipH()
    local inner = w - 2 * CARD_PAD
    local left, right = x + CARD_PAD, x + w - CARD_PAD
    local done = q.state == "done"
    -- ptsNow: what the server pays now (event multiplier applied, or the payout once done); older servers: pts
    local num = D.num(tonumber(q.ptsNow) or q.pts or 0)
    local pts = done and getText("IGUI_MQ_UI_QuestBanked", num) or getText("IGUI_MQ_UI_PlusPoints", num)
    local mult = (not done) and D.eventMult(q.theme) or nil
    local multText = mult and getText("IGUI_MQ_UI_Mult", D.mult(mult)) or nil
    local ptsW = D.textW(pts, nil) + (done and 20 or 0) + (multText and D.chipW(multText) + 6 or 0)
    local tag = o.tag or D.themeName(q.theme)
    local tagW = D.textW(tag, nil) + 8
    local nameX, nameW = left + tagW, inner - tagW - ptsW - 8
    local under = nameW < inner * 0.4
    if under then nameX, nameW = left, inner end
    local nameLines = D.wrap(page.UI, D.questName(q), nameW, UIFont.Small)
    local row1H = under and ch + #nameLines * (lh + 2) or math.max(ch, 3 + #nameLines * (lh + 2))
    local target = tonumber(q.target) or 0
    local prog = math.min(tonumber(q.prog) or 0, target > 0 and target or (tonumber(q.prog) or 0))
    local progText = getText("IGUI_MQ_UI_Progress", D.num(prog), D.num(target))
    local ratio = target > 0 and prog / target or (done and 1 or 0)
    local barTok = done and D.EXTRA.success or (o.barToken or "accent")
    local btn = nil
    if o.swap ~= nil and not done then
        -- normal style (framed like the Track chip next to it): swapping drops the progress, so it must read as a control
        local title = o.swap.pay and getText("IGUI_MQ_UI_SwapPay", D.num(o.swap.pay)) or getText("IGUI_MQ_UI_Swap")
        btn = page.pool:button(o.key .. "swap", page.UI, page.theme, title, page, P.onSwap)
        btn.internal = o.swap.slot
        btn.quest, btn.progText, btn.pay = q, progText, o.swap.pay
        btn:setEnabled(o.swap.enabled)
    end
    local note = (btn == nil and o.foot == nil and not done) and o.noSwapText or nil
    local below = (btn and btn.width or (note and D.textW(note, nil) or 0)) > w * 0.35
    local tailW = o.foot and D.textW(o.foot[1], nil) or ((not below) and (btn and btn.width or (note and D.textW(note, nil)))) or 0
    -- pin chip: active quests, and a pinned one after it is done (so it can be taken off the panel)
    local pinBtn = nil
    if o.pin ~= nil and (not done or C.isPinned(o.pin)) then pinBtn = D.pinChip(page, o.key .. "pin", o.pin) end
    local barW = inner - D.textW(progText, nil) - 8 - (pinBtn and pinBtn.width + 6 or 0) - (tailW > 0 and tailW + 8 or 0)
    local stack = barW < inner * 0.25
    local footH = math.max(lh, (btn and not below) and btn.height or 0, pinBtn and pinBtn.height or 0)
    local noteLines = (below and note) and D.wrap(page.UI, note, inner, UIFont.Small) or {}
    local belowH = below and ((btn and btn.height or #noteLines * (lh + 2)) + 6) or 0
    local h = CARD_PAD + row1H + 8 + (stack and 14 or 0) + footH + belowH + CARD_PAD
    b:card(x, y, w, h, o.frame or (done and D.EXTRA.success) or "border")
    local cy = y + CARD_PAD
    b:tag(left, cy, tag, o.tagToken or "textMuted")
    if done then
        local tw = b:textRight(right, cy + 3, pts, D.EXTRA.success, nil)
        b:icon(right - tw - 20, cy + 3, 16, "check", D.EXTRA.success, "v")
    else
        local tw = b:textRight(right, cy + 3, pts, D.EXTRA.gold, nil)
        if multText then b:chip(right - tw - 6 - D.chipW(multText), cy, multText, D.EXTRA.event, true) end
    end
    local ny = under and cy + ch or cy + 3
    for _, line in ipairs(nameLines) do
        b:text(nameX, ny, line, "text")
        ny = ny + lh + 2
    end
    cy = cy + row1H + 8
    if stack then
        b:bar(left, cy, inner, 6, ratio, barTok)
        cy = cy + 14
    end
    local textY = cy + math.floor((footH - lh) / 2)
    local rx = right
    if o.foot ~= nil then
        rx = right - b:textRight(right, textY, o.foot[1], o.foot[2], nil) - 8
    elseif btn ~= nil and not below then
        btn:setX(right - btn.width)
        btn:setY(cy + math.floor((footH - btn.height) / 2))
        rx = right - btn.width - 6
    elseif note ~= nil and not below then
        rx = right - b:textRight(right, textY, note, o.noSwapToken or "textFaint", nil) - 8
    end
    if pinBtn ~= nil then
        pinBtn:setX(rx - pinBtn.width)
        pinBtn:setY(cy + math.floor((footH - pinBtn.height) / 2))
        rx = rx - pinBtn.width - 6
    end
    if stack then
        b:text(left, textY, progText, "textMuted")
    else
        rx = rx - b:textRight(rx, textY, progText, "textMuted", nil) - 8
        b:bar(left, cy + math.floor((footH - 6) / 2), rx - left, 6, ratio, barTok)
    end
    local by = cy + footH + 6
    if below and btn ~= nil then
        btn:setX(left)
        btn:setY(by)
    end
    for _, l in ipairs(noteLines) do
        b:text(left, by, l, o.noSwapToken or "textFaint")
        by = by + lh + 2
    end
    return y + h + GAP
end

-- a free swap: a quest with progress asks first (the swap cannot be undone); progress 0 swaps at once.
-- A paid one always asks (plan points-sinks 1): the price in the title, which quest, the progress lost, the balance
-- before and after and the paid swaps left today; danger style while there is progress
function P.onSwap(page, btn)
    if C.isPending(page.swapRid) then return end
    local slot, q, pay = btn.internal, btn.quest, btn.pay
    local prog = (tonumber(q and q.prog) or 0) > 0
    if pay ~= nil then
        local s = C.state or {}
        local sw = C.uses(s).swap or {}
        local day = type(s.day) == "table" and s.day or {}
        local more = math.max(0, (tonumber(sw.perDay) or 0) - (tonumber(day.paid) or 0) - 1)
        local text = prog and getText("IGUI_MQ_UI_SwapPayAsk", D.questName(q), btn.progText or "")
            or getText("IGUI_MQ_UI_SwapPayAskNew", D.questName(q))
        local bal = C.balance(s)
        D.askSpend(page, "swapRid", { title = getText("IGUI_MQ_UI_SwapPayTitle", D.num(pay)), danger = prog,
            text = text .. "\n" .. getText("IGUI_MQ_UI_SwapPayLeft", D.num(bal), D.num(bal - pay), tostring(more)),
            confirm = getText("IGUI_MQ_UI_SwapPayGo", D.num(pay)) }, "swap", { slot = slot, pay = pay, at = q.startMs })
        return
    end
    -- the quest (at) and the spendSeq of the screen the player pressed on, also when a question comes first
    local args = { slot = slot, at = q and q.startMs, seq = C.spendSeq() }
    if prog and D.has(page.UI, "dialog") then
        C.showDialog(page.UI, { title = getText("IGUI_MQ_UI_Swap"),
            text = getText("IGUI_MQ_UI_SwapAsk", D.questName(q), btn.progText or ""),
            confirmText = getText("IGUI_MQ_UI_Swap"), cancelText = getText("UI_Cancel"), danger = true,
            theme = page.theme, opaque = true,
            onResult = function(ok) if ok then MinidoracatQuest.PageDaily.swap(page, args) end end })
        return
    end
    P.swap(page, args)
end

function P.swap(page, args) D.sendAction(page, "swapRid", "swap", args) end

-- ===== blocks =====
-- one line per running event: "name · theme points xN", time left on the right
local function events(b, x, y, w, s)
    local now = C.serverNow()
    local dot = getText("IGUI_MQ_Contract_Dot")
    for _, ev in ipairs(type(s.events) == "table" and s.events or {}) do
        if (tonumber(ev.endsAt) or 0) > now then
            y = b:banner(x, y, w, D.EXTRA.event,
                tostring(ev.name or "") .. dot .. getText("IGUI_MQ_UI_EventLine", D.themeName(ev.theme), D.mult(ev.mult)),
                nil, getText("IGUI_MQ_UI_Left", D.duration(ev.endsAt - now)), nil, nil)
        end
    end
    return y
end

-- horde banner (plan r10 state screens, hordes v2): announced / waiting / active / rest from state.hordes.cur, else
-- the last result for LAST_MS after it ended (waves cleared, points, the cap note). Returns token, title, body,
-- rightText, spot | nil; spot (the cur) while the vanilla map is allowed: the caller adds the Map button.
-- The page ticks every 30 s, so the countdowns here are coarse (the tracker panel counts by the second).
-- Announced counts down to the start and says the 30-tile rule, so players who stay away know when and how far
-- (design r12; a clock read as the game time). The player Hordes page shows the same banner.
P.LAST_MS = 600000
function P.hordeBanner(s, now)
    local hs = type(s) == "table" and type(s.hordes) == "table" and s.hordes or {}
    local h = D.hordeLive(hs.cur)
    if h ~= nil then
        local st = h.state
        local spot = D.HORDE_MAP[st] and D.mapAllowed() and h or nil
        if st == "announced" then
            return D.EXTRA.hordeSoon, getText("IGUI_MQ_Horde_Title_soon", D.hordePlace(h)),
                getText("IGUI_MQ_Horde_SoonBanner", D.hordeKinds(h.kinds), tostring(h.x), tostring(h.y)),
                getText("IGUI_MQ_Horde_StartsIn", D.duration((tonumber(h.startMs) or now) - now)), spot
        end
        if st == "waiting" then
            -- after a server start the horde carried over starts no wave before holdUntil: the players come back first
            local hold = (tonumber(h.holdUntil) or 0) - now
            if hold > 0 then
                return D.EXTRA.hordeSoon, getText("IGUI_MQ_Horde_Title_wait", D.hordeName(h)),
                    getText("IGUI_MQ_Horde_HoldBody", tostring(h.x), tostring(h.y)),
                    getText("IGUI_MQ_Horde_ResumesIn", D.duration(hold)), spot
            end
            return D.EXTRA.hordeSoon, getText("IGUI_MQ_Horde_Title_wait", D.hordeName(h)),
                getText("IGUI_MQ_Horde_WaitBody", tostring(h.x), tostring(h.y)),
                getText("IGUI_MQ_Horde_WaitLeft", D.duration((tonumber(h.expireAt) or now) - now)), spot
        end
        if st == "rest" then
            local w = tonumber(h.wave) or 1
            return D.EXTRA.hordeSoon, getText("IGUI_MQ_Horde_Title_rest", tostring(w), tostring(h.waves or w), D.hordePlace(h)),
                getText("IGUI_MQ_Horde_RestBody", tostring(w + 1), tostring(h.x), tostring(h.y)),
                getText("IGUI_MQ_Horde_NextIn", D.duration((tonumber(h.nextAt) or now) - now)), spot
        end
        -- cleared / wave size, who joined (1+ kill, as the tracker row), my kills
        local n = tonumber(h.size) or 0
        return D.EXTRA.horde, getText("IGUI_MQ_Horde_Title_active", D.hordeName(h)),
            getText("IGUI_MQ_Horde_ActiveLine", D.num(math.max(0, n - (tonumber(h.left) or 0))), D.num(n),
                D.num(tonumber(h.joined) or 0), D.num(tonumber(h.mine) or 0)),
            getText("IGUI_MQ_UI_Left", D.duration((tonumber(h.endsAt) or now) - now)), spot
    end
    local l = hs.last
    if type(l) ~= "table" or now - (tonumber(l.endedAt) or 0) >= P.LAST_MS then return nil end
    local place = D.hordePlace(l)
    local got, cleared, waves = tonumber(l.got) or 0, tonumber(l.cleared) or 0, tonumber(l.waves) or 1
    if l.state == "success" then
        if got <= 0 then
            return D.EXTRA.success, getText("IGUI_MQ_Horde_Title_win", place),
                getText("IGUI_MQ_Horde_WinOthers", tostring(cleared), tostring(waves), D.num(tonumber(l.killed) or 0)), nil
        end
        return D.EXTRA.success, getText("IGUI_MQ_Horde_Title_win", place),
            D.hordeCapped(getText("IGUI_MQ_Horde_WinMine", tostring(cleared), tostring(waves), D.num(tonumber(l.mine) or 0)),
                l.capped), getText("IGUI_MQ_UI_PlusPoints", D.num(got))
    end
    if l.state == "cancelled" then
        return "textMuted", getText("IGUI_MQ_Horde_Title_cancel", place), getText("IGUI_MQ_Horde_CancelBody"), nil
    end
    -- the sync has no failed wave: it is the one after the cleared ones
    return "errorText", getText("IGUI_MQ_Horde_Title_fail", place),
        D.hordeFailText(l.why, tonumber(l.wave) or cleared + 1, waves, cleared, l.pool, l.capped),
        got > 0 and getText("IGUI_MQ_UI_PlusPoints", D.num(got)) or getText("IGUI_MQ_Horde_NoReward")
end

function P.onHordeMap(page, btn) D.showOnMap(0, btn.spotX, btn.spotY) end
function P.onHordeHud(page, btn) C.setHordeHidden(btn.internal) end

-- the banner, with its buttons at the bottom right (design 5.3): Map while the vanilla map is allowed, and while a
-- horde is live the toggle that takes it off the tracker panel and mutes its server-wide toasts (Entry.onToast; the
-- reminder and the result still show) or puts it back (plan-horde-result 1; a framework Button, so keyboard and
-- gamepad reach it). While it runs the wave's progress bar fills the button row on the left. A sponsored horde
-- (cur.paid, plan points-sinks 4) gets the Sponsored chip and how many sponsored it and the most it pays. Returns the y
-- below, or nil without a horde to show. The Hordes page draws it too.
function P.hordeBlock(page, b, x, y, w, s)
    local token, title, body, right, spot = P.hordeBanner(s, C.serverNow())
    if token == nil then return nil end
    local btns = {}
    if spot ~= nil then
        local btn = page.pool:button("hordeMap", page.UI, page.theme, getText("IGUI_MQ_UI_Map"), page, P.onHordeMap)
        btn:setTooltip(getText("IGUI_MQ_UI_ShowOnMap"))
        btn.spotX, btn.spotY = spot.x, spot.y
        btns[#btns + 1] = btn
    end
    local live = D.hordeLive(s.hordes.cur)
    local chip = nil
    if live ~= nil and live.paid then
        chip = { getText("IGUI_MQ_Horde_PaidChip"), D.EXTRA.gold }
        body = getText("IGUI_MQ_Horde_Join", body,
            getText("IGUI_MQ_Horde_PaidLine", D.num(tonumber(live.sponsorN) or 0), D.num(tonumber(live.capPts) or 0)))
        -- with 2+ tiers its difficulty (plan points-play-1113)
        local tier = D.paidTierOf((s.hordes.paid or {}).tiers, live.tierName, live.tier, live.hp)
        if tier ~= nil then body = getText("IGUI_MQ_Horde_Join", body, tier) end
    end
    if live ~= nil then
        local hidden = C.hordeHidden ~= nil and live.id == C.hordeHidden
        local btn = page.pool:button("hordeHud", page.UI, page.theme,
            getText(hidden and "IGUI_MQ_Horde_UnmuteHud" or "IGUI_MQ_Horde_MuteHud"), page, P.onHordeHud)
        btn:setTooltip((not hidden) and getText("IGUI_MQ_Horde_MuteTip") or nil)
        btn.internal = not hidden and live.id or nil
        btns[#btns + 1] = btn
    end
    if #btns == 0 then return b:banner(x, y, w, token, title, body, right, nil, chip) end
    local bh, rowW, avail = 0, -6, w - 20
    for _, btn in ipairs(btns) do
        if btn.width > avail then btn:setWidth(avail) end   -- the framework Button cuts the label; its tooltip still tells
        bh, rowW = math.max(bh, btn.height), rowW + btn.width + 6
    end
    -- too wide for one row (the long mute label, a big font): one button a row, the last one at the bottom
    local rows = rowW > avail and #btns or 1
    local ny = b:banner(x, y, w, token, title, body, right, rows * (bh + 4), chip)
    local barY = ny - D.GAP - 6 - bh
    local by, bx, barX = barY, x + w - 10, x + w - 10
    for i = #btns, 1, -1 do
        if rows > 1 and i < #btns then by, bx = by - bh - 4, x + w - 10 end
        bx = bx - btns[i].width
        btns[i]:setX(bx)
        btns[i]:setY(by)
        bx = bx - 6
        if by == barY then barX = bx end   -- the bar ends left of every button on its row
    end
    local n = live ~= nil and live.state == "active" and tonumber(live.size) or 0
    if n > 0 and barX - 2 - (x + 10) >= 40 then
        b:bar(x + 10, barY + math.floor((bh - 6) / 2), barX - 2 - (x + 10), 6,
            math.max(0, n - (tonumber(live.left) or 0)) / n, D.EXTRA.horde)
    end
    return ny
end

-- seven weekday dots (1 = Monday) with their labels from (x, y); today has an accent ring. Grace, miss and shield
-- days carry an icon too, not only a color. stagger: the labels wider than a column, every second one a line lower.
-- Returns the height
local DOT = 22
local function weekDots(b, x, y, slot, st, stagger)
    local week = type(st.week) == "table" and st.week or {}
    local today = tonumber(st.today)
    local dy = y + 3   -- room for today's ring
    for i = 1, 7 do
        local cx = x + (i - 1) * slot + math.floor((slot - DOT) / 2)
        local v = week[i]
        local isToday = i == today
        if isToday then
            b:dot(cx - 3, dy - 3, DOT + 6, "accent")
            b:dot(cx - 1, dy - 1, DOT + 2, "surface")
        end
        if v == "done" then
            b:dot(cx, dy, DOT, D.EXTRA.success)
            b:icon(cx + 4, dy + 4, DOT - 8, "check", "surface", "v")
        elseif v == "grace" then
            b:dot(cx, dy, DOT, "warning")
            b:dot(cx + 3, dy + 3, DOT - 6, "surface")
            b:icon(cx + 5, dy + 5, DOT - 10, "pause", "warning", "-")
        elseif v == "miss" then
            b:dot(cx, dy, DOT, "errorText")
            b:dot(cx + 3, dy + 3, DOT - 6, "surface")
            b:icon(cx + 5, dy + 5, DOT - 10, "close", "errorText", "x")
        elseif v == "shield" then   -- a day the shield kept: the lock icon (review 1112 HIGH: not only a color)
            b:dot(cx, dy, DOT, D.EXTRA.gold)
            b:dot(cx + 3, dy + 3, DOT - 6, "surface")
            b:icon(cx + 5, dy + 5, DOT - 10, "lock", D.EXTRA.gold, "#")
        else
            b:dot(cx, dy, DOT, "border")
            b:dot(cx + 2, dy + 2, DOT - 4, "surface")
        end
        local ly = dy + DOT + 3 + ((stagger and i % 2 == 0) and D.fontH(nil) or 0)
        b:textCentre(x + (i - 1) * slot + slot / 2, ly, getText("IGUI_MQ_UI_Weekday_" .. i), isToday and "accent" or "textMuted")
    end
    return 3 + DOT + 3 + D.fontH(nil) * (stagger and 2 or 1)
end

-- today card (design 2026-12-12, plan section 4): "done n / total" (swapped and expired quests do not count), then
-- "today counts, N days" once the server counted it (streak.week[today]; servers without today: done >= need), else
-- "n more and the streak becomes N + 1" while the active quests can still get there (no promise otherwise). need is
-- the server's cfg.streak.need (the live server runs 2). Grace and the shield do not change it: the server fixed
-- yesterday at the day change (rollStreak). The weekday dots on the right, under the text when it is narrow
function P.today(b, page, x, y, w, s)
    local day = type(s.day) == "table" and s.day or {}
    local st = type(s.streak) == "table" and s.streak or {}
    local need = math.floor(tonumber((C.defs().cfg.streak or {}).need) or 3)
    local done = math.floor(tonumber(day.done) or 0)
    local total, active = 0, 0
    for _, q in ipairs(type(day.quests) == "table" and day.quests or {}) do
        if type(q) == "table" and q.state ~= "swapped" and q.state ~= "expired" then
            total = total + 1
            if q.state == "active" then active = active + 1 end
        end
    end
    local days = math.floor(tonumber(st.days) or 0)
    local counted
    if st.today ~= nil and type(st.week) == "table" then counted = st.week[tonumber(st.today)] == "done"
    else counted = done >= need end
    local left = math.max(1, need - done)
    local head = getText("IGUI_MQ_UI_TodayDone", tostring(done), tostring(total))
    local sub = nil
    if counted then sub = getText("IGUI_MQ_UI_TodayCounted", tostring(days))
    elseif left <= active then
        -- no streak yet: "start your streak", not "make your streak 1 days" (EN / DE / FR / ES / PT plurals)
        sub = days > 0 and getText("IGUI_MQ_UI_TodayNext", tostring(left), tostring(days + 1))
            or getText("IGUI_MQ_UI_TodayStart", tostring(left))
    end
    local lh, mh = D.fontH(nil), D.fontH(UIFont.Medium)
    local inner = w - 2 * CARD_PAD
    -- a column fits the widest weekday label (big fonts: "Wed" is 45 px at the largest); squeezed only when the card
    -- is narrower than seven of them
    local labelW = 0
    for i = 1, 7 do labelW = math.max(labelW, D.textW(getText("IGUI_MQ_UI_Weekday_" .. i), nil)) end
    local slot = math.max(30, labelW + 8)
    if 7 * slot > inner then slot = math.floor(inner / 7) end
    local stagger = labelW + 2 > slot   -- squeezed under the labels (TR at the largest font, the narrowest window)
    local dotsW, dotsH = 7 * slot, 3 + DOT + 3 + lh * (stagger and 2 or 1)
    local textW = inner - dotsW - 16
    local side = textW >= inner * 0.4 and D.textW(head, UIFont.Medium) <= textW
    if not side then textW = inner end
    local subLines = sub and D.wrap(page.UI, sub, textW, UIFont.Small) or {}
    local textH = mh + #subLines * (lh + 2)
    local h = 2 * CARD_PAD + (side and math.max(textH, dotsH) or textH + 8 + dotsH)
    b:card(x, y, w, h, "accent")
    local cy = y + CARD_PAD
    local ty = side and cy + math.floor((h - 2 * CARD_PAD - textH) / 2) or cy
    b:text(x + CARD_PAD, ty, head, "text", UIFont.Medium)
    ty = ty + mh + 2
    for _, l in ipairs(subLines) do
        b:text(x + CARD_PAD, ty, l, "textMuted")
        ty = ty + lh + 2
    end
    if side then
        weekDots(b, x + w - CARD_PAD - dotsW, cy + math.floor((h - 2 * CARD_PAD - dotsH) / 2), slot, st, stagger)
    else
        weekDots(b, x + CARD_PAD, cy + textH + 8, slot, st, stagger)
    end
    return y + h + GAP
end

function P.onPickPrefs() W.select("settings", "prefs") end

-- no theme picked yet: one line saying what picking does, and "Pick themes..." to the settings page's preferences
-- (wider than 35 % of the page: under the text)
local function prefsHint(b, page, x, y, w, s)
    if type(s.prefs) == "table" and #s.prefs > 0 then return y end
    local lh = D.fontH(nil)
    local btn = page.pool:button("prefsPick", page.UI, page.theme, getText("IGUI_MQ_UI_PrefsPick"), page, P.onPickPrefs)
    local side = btn.width <= w * 0.35
    local lines = D.wrap(page.UI, getText("IGUI_MQ_UI_PrefsNone", tostring(Q.Contract.LIMIT.MAX_PREFS),
        tostring(Q.Contract.LIMIT.PREF_SLOTS)), side and w - btn.width - 8 or w, UIFont.Small)
    local textH = #lines * (lh + 2) - 2
    local rowH = side and math.max(textH, btn.height) or textH
    local ty = y + math.floor((rowH - textH) / 2)
    for _, l in ipairs(lines) do
        b:text(x, ty, l, "textMuted")
        ty = ty + lh + 2
    end
    if side then
        btn:setX(x + w - btn.width)
        btn:setY(y + math.floor((rowH - btn.height) / 2))
        return y + rowH + GAP
    end
    btn:setX(x)
    btn:setY(y + textH + 6)
    return y + textH + 6 + btn.height + GAP
end

-- newbie card: title and n / m, the steps this server allows in two columns (one when a step does not fit), the reward
local function newbie(b, x, y, w, s)
    local nb = s.newbie
    if type(nb) ~= "table" then return y end
    local steps = type(nb.steps) == "table" and nb.steps or {}
    local defs = Q.Catalog.newbie
    -- only the steps this server lets players do (no sleep step with SleepAllowed off, Catalog.statOn)
    local shown, done, widest = {}, 0, 0
    for i = 1, 5 do
        if Q.Catalog.statOn((defs[i] or {}).stat) then
            local text = getText("IGUI_MQ_UI_NewbieStep_" .. i, D.num((defs[i] or {}).target or 1))
            shown[#shown + 1] = { i = i, text = text }
            widest = math.max(widest, D.textW(text, nil))
            if steps[i] == true then done = done + 1 end
        end
    end
    local lh = D.fontH(nil)
    local inner = w - 2 * CARD_PAD
    local colW = math.floor((inner - 12) / 2)
    local two = #shown > 1 and widest + 24 <= colW
    local stepW = two and colW or inner
    local rows = two and math.ceil(#shown / 2) or #shown
    local cfg = C.defs().cfg.newbie or {}
    local title = getText("IGUI_MQ_UI_Newbie")
    if tonumber(nb.startMs) then
        title = getText("IGUI_MQ_UI_NewbieDay", tostring(math.floor((C.serverNow() - nb.startMs) / 86400000) + 1))
    end
    local foot = getText("IGUI_MQ_UI_NewbieFoot", D.num(nb.pts or cfg.pts or 0),
        cfg.title and D.titleText(cfg.title) or "")
    local footLines = D.wrap(b.UI, foot, inner, UIFont.Small)
    local h = CARD_PAD + D.chipH() + 6 + rows * (lh + 6) + #footLines * (lh + 2) + CARD_PAD
    b:card(x, y, w, h, D.EXTRA.gold)
    local cy = y + CARD_PAD
    local count = getText("IGUI_MQ_UI_Count", tostring(done), tostring(#shown))
    local cw = b:tag(x + w - CARD_PAD - D.textW(count, nil), cy, count, D.EXTRA.gold)
    b:fitText(x + CARD_PAD, cy + 3, title, inner - cw - 8, "text", nil)
    cy = cy + D.chipH() + 6
    for k, st in ipairs(shown) do
        local col, row = 0, k - 1
        if two then col, row = (k - 1) % 2, math.floor((k - 1) / 2) end
        local sx, sy = x + CARD_PAD + col * (colW + 12), cy + row * (lh + 6)
        local ok = steps[st.i] == true
        if ok then
            b:icon(sx, sy, 16, "check", D.EXTRA.success, "v")
        else
            b:dot(sx + 3, sy + 3, 10, "textFaint")
            b:dot(sx + 5, sy + 5, 6, "surface")
        end
        b:fitText(sx + 24, sy, st.text, stepW - 24, ok and "textMuted" or "text", nil)
    end
    cy = cy + rows * (lh + 6)
    for _, line in ipairs(footLines) do
        b:text(x + CARD_PAD, cy, line, "textMuted")
        cy = cy + lh + 2
    end
    return y + h + GAP
end

-- the streak shield (plan points-sinks 2) while this server sells it (state carries shieldLeft from servers that do)
local function shieldOn(s, st) return C.uses(s).shield ~= nil and st.shieldLeft ~= nil end

-- whether the shield card is drawn: sold, or one held (the Points page asks the same)
function P.shieldShown(s)
    local st = type(s.streak) == "table" and s.streak or {}
    return (tonumber(st.shield) or 0) >= 1 or shieldOn(s, st)
end

function P.onBuyShield(page, btn)
    local pay = btn.pay
    D.askSpend(page, "shieldRid", { title = getText("IGUI_MQ_UI_ShieldAskTitle", D.num(pay)),
        text = getText("IGUI_MQ_UI_ShieldAsk") .. "\n" .. D.balanceAfter(pay), confirm = getText("IGUI_MQ_UI_ShieldBuyGo") },
        "buyShield", { pay = pay })
end

-- the Streak shield card: held -> "1 day held" and "buy again once it is used"; this week's bought -> next week;
-- short -> how many points; else the buy button (wider than 35 % of the card: under the title). Not drawn while the
-- shield is not sold and none is held. Drawn on its own too (the Points page's uses)
function P.shieldCard(b, page, x, y, w, s)
    local st = type(s.streak) == "table" and s.streak or {}
    if not P.shieldShown(s) then return y end
    local held = (tonumber(st.shield) or 0) >= 1
    local cfg = C.uses(s).shield or {}
    local lh, inner = D.fontH(nil), w - 2 * CARD_PAD
    local pts = math.floor(tonumber(cfg.pts) or 0)
    local right, rightTok, btn, note = nil, "textMuted", nil, nil
    if held then
        right, rightTok, note = getText("IGUI_MQ_UI_ShieldHeld"), D.EXTRA.success, getText("IGUI_MQ_UI_ShieldHeldNote")
    else
        note = getText("IGUI_MQ_UI_ShieldNote", tostring(cfg.perWeek or 1))
        local short = pts - C.balance(s)
        if (tonumber(st.shieldLeft) or 0) <= 0 then
            right = getText("IGUI_MQ_UI_ShieldWeekUsed")
        elseif short > 0 then
            right = getText("IGUI_MQ_UI_PointsShort", D.num(short))
        else
            btn = page.pool:button("shieldBuy", page.UI, page.theme, getText("IGUI_MQ_UI_ShieldBuy", D.num(pts)), page,
                P.onBuyShield)
            btn.pay = pts
            btn:setEnabled(not C.isPending(page.shieldRid))
        end
    end
    local rightW = btn and btn.width or D.textW(right, nil)
    local below = rightW > w * 0.35 or D.textW(getText("IGUI_MQ_UI_Shield"), nil) + 12 + rightW > inner
    local topH = math.max(lh, (btn and not below) and btn.height or 0)
    local rightLines = (below and btn == nil) and D.wrap(page.UI, right, inner, UIFont.Small) or {}
    local belowH = below and ((btn and btn.height or #rightLines * (lh + 2)) + 6) or 0
    local noteLines = D.wrap(page.UI, note, inner, UIFont.Small)
    local h = CARD_PAD + topH + belowH + 4 + #noteLines * (lh + 2) + CARD_PAD
    b:card(x, y, w, h)
    local cy = y + CARD_PAD
    local ty = cy + math.floor((topH - lh) / 2)
    b:text(x + CARD_PAD, ty, getText("IGUI_MQ_UI_Shield"), "text")
    if btn ~= nil and btn.width > inner then btn:setWidth(inner) end
    if btn ~= nil and not below then
        btn:setX(x + w - CARD_PAD - btn.width)
        btn:setY(cy)
    elseif not below then
        b:textRight(x + w - CARD_PAD, ty, right, rightTok, nil)
    end
    cy = cy + topH
    if below then
        cy = cy + 6
        if btn ~= nil then
            btn:setX(x + CARD_PAD)
            btn:setY(cy)
            cy = cy + btn.height
        end
        for _, l in ipairs(rightLines) do
            b:text(x + CARD_PAD, cy, l, rightTok)
            cy = cy + lh + 2
        end
    end
    cy = cy + 4
    for _, l in ipairs(noteLines) do
        b:text(x + CARD_PAD, cy, l, "textMuted")
        cy = cy + lh + 2
    end
    return y + h + GAP
end

-- streak block: the header with days, grace and shield state, the shield card beside the milestones (stacked under
-- 560 px), the rule. The weekday dots are on the today card
function P.streak(b, page, x, y, w, s)
    local st = type(s.streak) == "table" and s.streak or {}
    local days = math.floor(tonumber(st.days) or 0)
    local chips = { { getText("IGUI_MQ_UI_StreakDays", tostring(days)), "textMuted" } }
    if st.graceUsed then chips[#chips + 1] = { getText("IGUI_MQ_UI_GraceUsed"), "warning" } end
    if (tonumber(st.shield) or 0) >= 1 then chips[#chips + 1] = { getText("IGUI_MQ_UI_ShieldChip"), D.EXTRA.gold } end
    y = b:header(x, y, x + w, getText("IGUI_MQ_UI_Streak"), chips)
    local lh = D.fontH(nil)
    local cfg = C.defs().cfg.streak or {}
    local ms = type(cfg.milestones) == "table" and cfg.milestones or {}
    local shield = P.shieldShown(s)
    local side = shield and #ms > 0 and w >= 560
    local colW = side and math.floor((w - GAP) / 2) or w
    local sy = shield and P.shieldCard(b, page, x, y, colW, s) or y
    local mx, my = side and x + colW + GAP or x, side and y or sy
    local L = nil
    for _, m in ipairs(ms) do
        if L == nil then L = b:list(mx, my, colW) else b:listSep(L, my) end
        local reached = days >= (tonumber(m.days) or 0)
        local line = getText("IGUI_MQ_UI_Milestone", tostring(m.days), D.num(m.pts or 0))
        if m.title then line = getText("IGUI_MQ_UI_WithTitle", line, D.titleText(m.title)) end
        if reached then
            b:icon(mx + 8, my + 4, 16, "check", D.EXTRA.success, "v")
        else
            b:dot(mx + 12, my + 8, 8, "textFaint")
        end
        b:fitText(mx + 30, my + 4, line, colW - 38, reached and D.EXTRA.success or "text", nil)
        my = my + lh + 8
    end
    if L ~= nil then my = b:listEnd(L, my) + GAP end
    y = b:para(x, math.max(sy, my), getText(shieldOn(s, st) and "IGUI_MQ_UI_StreakRuleShield" or "IGUI_MQ_UI_StreakRule",
        tostring(cfg.need or 3), tostring(cfg.gracePerWeek or 1)), w, "textMuted")
    return y + GAP
end

-- ===== page =====
function P.layout(page)
    page.pool:begin()
    local b = D.begin(page.canvas)
    local w = D.contentW(page) - 2 * PAD
    local x, y = PAD, PAD
    local s = C.state
    if s == nil then
        y = b:header(x, y, x + w, getText("IGUI_MQ_UI_Daily"))
        y = D.waiting(page, b, x, y, w)
        D.finish(page, y)
        return
    end
    y = P.hordeBlock(page, b, x, y, w, s) or y
    local chips = {}
    if tonumber(s.resetAt) then
        chips[1] = { getText("IGUI_MQ_UI_ResetIn", D.duration(D.left(s.resetAt))), "textMuted" }
    end
    y = b:header(x, y, x + w, getText("IGUI_MQ_UI_Daily"), chips)
    y = P.today(b, page, x, y, w, s)
    y = prefsHint(b, page, x, y, w, s)
    y = events(b, x, y, w, s)
    y = newbie(b, x, y, w, s)
    local day = type(s.day) == "table" and s.day or {}
    local quests = type(day.quests) == "table" and day.quests or {}
    local swaps = math.floor(tonumber(day.swaps) or 0)
    local pending = C.isPending(page.swapRid)
    -- paid swaps once the free ones are used (plan points-sinks 1); day.paid comes from servers that sell them
    local sw, paidN = C.uses(s).swap, tonumber(day.paid)
    local swapPts = sw and math.floor(tonumber(sw.pts) or 0) or 0
    local canPay = swaps <= 0 and sw ~= nil and paidN ~= nil and paidN < (tonumber(sw.perDay) or 0) and swapPts > 0
    local short = canPay and swapPts - C.balance(s) or 0
    D.mark(page, "quests", y, nil)
    b:text(x, y, getText("IGUI_MQ_UI_TodayQuests"), "textMuted")
    y = y + D.fontH(nil) + 6
    local shared, sharedSlot = nil, nil
    for i, q in ipairs(quests) do
        if type(q) == "table" and q.state ~= "swapped" and q.state ~= "expired" then
            if q.shared then
                shared, sharedSlot = q, i
            else
                local o = { key = "q" .. i, pin = "d" .. i, noSwapText = getText("IGUI_MQ_UI_NoSwaps") }
                if q.state == "active" and swaps > 0 then
                    o.swap = { slot = i, enabled = not pending }
                elseif q.state == "active" and canPay and short <= 0 then
                    o.swap = { slot = i, enabled = not pending, pay = swapPts }
                elseif canPay then   -- not enough points: no button, how many are missing
                    o.noSwapText, o.noSwapToken = getText("IGUI_MQ_UI_SwapShort", D.num(swapPts), D.num(short)), "textMuted"
                end
                y = P.questCard(b, page, x, y, w, q, o)
            end
        end
    end
    if shared ~= nil then
        y = P.questCard(b, page, x, y, w, shared, { key = "shared", pin = "d" .. sharedSlot, frame = D.EXTRA.info,
            tag = getText("IGUI_MQ_UI_Shared"), tagToken = D.EXTRA.info, barToken = D.EXTRA.info,
            foot = { getText("IGUI_MQ_UI_SharedDone", D.num(day.sharedDone or 0)), D.EXTRA.info } })
        y = b:para(x, y - 2, getText("IGUI_MQ_UI_SharedNote"), w, "textMuted") + GAP
    end
    if #quests == 0 then y = b:para(x, y, getText("IGUI_MQ_UI_NoQuests"), w, "textMuted") + GAP end
    y = y + 4
    D.mark(page, "shield", y, nil)
    y = P.streak(b, page, x, y, w, s)
    D.finish(page, y)
end

P.spec = {
    id = "daily", label = "IGUI_MQ_UI_NavDaily", icon = "clock", group = "quests", order = 10, ticking = true,
    build = function(page) D.scrollPage(page) end,
    layout = function(page) MinidoracatQuest.PageDaily.layout(page) end,
}
W.register(P.spec)
