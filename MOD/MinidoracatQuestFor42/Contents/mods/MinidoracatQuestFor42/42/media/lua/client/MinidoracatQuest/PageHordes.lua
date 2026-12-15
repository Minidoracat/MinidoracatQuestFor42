-- MinidoracatQuest/PageHordes.lua: the player Hordes page (design r12, 2026-12-12): the current horde (the daily page
--   banner), "Spend points on extra hordes": the Sponsor card (plan points-sinks 4: no fund / fund open / fund full;
--   the sponsored horde itself is the banner; anchor "fund") and the server-wide donation card (state.donate, plan
--   points-play-1112 claim 3; booked: its horde, then the next round; anchor "donate") side by side, one alone full
--   width, stacked under 600 px; my horde totals (stats horde.joined / wins / kills / mvp from the records query) and
--   the recent results (records.hordes: the last announced ones on the server, newest first, each with my kills and
--   points; Hordes.recent), each one somebody joined with a View results button (the hordeResult query; it opens at
--   once, anyone may look). In the nav while automatic or sponsored hordes are on or there are results
--   (state.hordes.on), or while the donation card shows.
--   Every call passes all fixed arguments (nil for the optional ones): Kahlua does not pad missing ones with nil
--   (family pitfalls.md, verify_mod 1c).

if isServer() then return end

require "MinidoracatQuest/Client"
require "MinidoracatQuest/Draw"
require "MinidoracatQuest/Window"
require "MinidoracatQuest/PledgeDialog"
require "MinidoracatQuest/DonateDialog"

local Q = MinidoracatQuest
local C, D, W = Q.Client, Q.Draw, Q.Window
local P = Q.PageHordes or {}
Q.PageHordes = P

local PAD, GAP = D.PAD, D.GAP

P.TILES = { "horde.joined", "horde.wins", "horde.kills", "horde.mvp" }

-- the donation card: on, or off with its booked horde still to come
local function donateOf(s)
    local d = type(s.donate) == "table" and s.donate or nil
    if d == nil or (d.on ~= true and tonumber(d.hordeAt) == nil) then return nil end
    return d
end

function P.shown()
    local s = C.state
    if type(s) ~= "table" then return false end
    -- the server's hordes.on counts the donation too; an older one does not
    return (type(s.hordes) == "table" and s.hordes.on == true) or donateOf(s) ~= nil
end

function P.onResult(page, btn) C.send("hordeResult", { id = btn.internal }, nil) end

-- ===== the current horde (the daily page banner and its Map button) =====
local function now(page, b, x, y, w, s)
    return Q.PageDaily.hordeBlock(page, b, x, y, w, s)
        or b:para(x, y, getText("IGUI_MQ_UI_HordesNone"), w, "textMuted", nil) + GAP
end

-- ===== Spend points on extra hordes: the Sponsor and donation cards =====
function P.onPledge() Q.PledgeDialog.open() end
function P.onDonate() Q.DonateDialog.open() end

local CPAD = 10   -- card padding

-- a card whose height is known only after its content (and its neighbour's): the frame ops now, the height later
-- (B:list's way). shortcut: local to this page; move to Draw (B:cardOpen / B:cardClose) when a second page needs it
local function openCard(b, x, y, w)
    b:card(x, y, w, 0, nil)
    local ops, n = b.cv.ops, b.cv.n
    return { ops[n - 1], ops[n] }
end

local function title(b, x, y, s)
    b:text(x, y, s, "text", UIFont.Medium)
    return y + D.fontH(UIFont.Medium) + 4
end

-- the bar with "got / target points" after it; a narrow card puts the figure under the bar
local function progress(b, x, y, w, got, target, token)
    local s = getText("IGUI_MQ_UI_FundProgress", D.num(got), D.num(target))
    local lh, tw = D.fontH(nil), D.textW(s, nil)
    local ratio = target > 0 and got / target or 0
    if w - tw - 8 >= 80 then
        b:bar(x, y + math.floor((lh - 6) / 2), w - tw - 8, 6, ratio, token)
        b:textRight(x + w, y, s, "text", nil)
        return y + lh + 4
    end
    b:bar(x, y, w, 6, ratio, token)
    b:text(x, y + 10, s, "text", nil)
    return y + 10 + lh + 4
end

-- one rule line with a small bullet
local function rule(b, x, y, w, s)
    b:dot(x + 2, y + math.floor(D.fontH(nil) / 2) - 2, 4, "text", nil)
    return b:para(x + 12, y, s, w - 12, "text", nil)
end

-- the button at the foot of a card, or why there is none (fewer points than the least amount)
local function foot(page, key, label, onClick, style, q)
    if q.balance < q.min then return { text = getText("IGUI_MQ_UI_PointsShort", D.num(q.min - q.balance)) } end
    return { btn = page.pool:button(key, page.UI, page.theme, getText(label), page, onClick, style, nil) }
end

-- the fund (state.hordes.paid / fund, contract 6): no fund / open / full. Returns the y below and the foot
local function fundBody(b, page, x, y, w, s)
    local hs = type(s.hordes) == "table" and s.hordes or {}
    local paid = type(hs.paid) == "table" and hs.paid or {}
    local f = type(hs.fund) == "table" and hs.fund or nil
    local tiers = type(paid.tiers) == "table" and paid.tiers or {}
    local q = C.pledgeQuote(s, nil, nil)
    -- the share back this fund settles with (copied when it opened); no fund yet: today's setting
    local back = math.floor(tonumber(f ~= nil and f.backPct or paid.backPct) or 0)
    local tl = f ~= nil and D.paidTierOf(tiers, f.name, f.tier, f.hp) or nil
    local label
    y = title(b, x, y, getText("IGUI_MQ_UI_Fund"))
    if f == nil then
        local left = math.floor(tonumber(paid.left) or 0)
        if left <= 0 then return b:para(x, y, getText("IGUI_MQ_UI_FundDayUsed"), w, "textMuted", nil), nil end
        y = b:para(x, y, getText("IGUI_MQ_UI_FundLeftToday", tostring(left)), w, "textMuted", nil)
        if #tiers > 1 then
            -- the tiers and what each pays are in the dialog: the price range here
            y = b:para(x, y, getText("IGUI_MQ_UI_FundIdleTiers", D.num(tiers[1].pts or 0), D.num(tiers[#tiers].pts or 0),
                tostring(paid.leadMin or 0)), w, "textMuted", nil)
        else
            -- the tier's cap: the server's figure (the preset's cap may be lower than the share of the fund)
            local cap = math.floor(tonumber((tiers[1] or {}).cap) or q.target * (tonumber(paid.rewardPct) or 0) / 100)
            y = b:para(x, y, getText("IGUI_MQ_UI_FundIdle", D.num(q.target), tostring(paid.leadMin or 0), D.num(cap)), w,
                "textMuted", nil)
        end
        label = "IGUI_MQ_UI_FundStart"
    elseif f.state == "ready" then
        y = b:para(x, y, getText("IGUI_MQ_UI_FundFull"), w, D.EXTRA.gold, nil)
        if tl ~= nil then y = b:para(x, y, tl, w, "text", nil) end
        y = b:para(x, y, getText("IGUI_MQ_UI_FundFullBody", tostring(f.n or 0), D.num(f.pts or 0)), w, "text", nil)
        return b:para(x, y, getText(D.hordeLive(hs.cur) and "IGUI_MQ_UI_FundFullWait" or "IGUI_MQ_UI_FundFullSoon"), w,
            "textMuted", nil), nil
    else
        y = b:para(x, y, getText("IGUI_MQ_UI_FundOpenIn", D.duration(D.left(f.expireAt))), w, "warning", nil)
        if tl ~= nil then y = b:para(x, y, tl, w, "text", nil) end
        y = progress(b, x, y + 2, w, q.got, q.target, "warning")
        y = b:para(x, y, getText("IGUI_MQ_UI_FundMine", tostring(f.n or 0), D.num(f.mine or 0)), w, "textMuted", nil)
        label = "IGUI_MQ_UI_FundPledge"
    end
    y = rule(b, x, y + 2, w, getText("IGUI_MQ_UI_FundRuleShort"))
    y = rule(b, x, y, w, getText("IGUI_MQ_UI_FundRuleFull"))
    if back > 0 then y = rule(b, x, y, w, getText("IGUI_MQ_UI_FundRuleBack", tostring(back))) end
    -- a fund left open after the admin switched sponsoring off: no new pledges
    if paid.on ~= true then return y, nil end
    return y, foot(page, "pledge", label, P.onPledge, "primary", q)
end

-- the donation: not booked, one part (target and when, progress, my share); booked (hordeAt: Donate.fill moved the
-- total over), its horde and toughness, then the next round (no toughness: d.hp is the booked horde's). Switched off
-- with its horde still to come: that horde only. Returns the y below and the foot
local function donateBody(b, page, x, y, w, s)
    local d = s.donate
    local at = tonumber(d.hordeAt)
    local target, total = tonumber(d.target) or 0, tonumber(d.total) or 0
    local hp = (tonumber(d.hp) or 1) ~= 1 and getText("IGUI_MQ_UI_DonateHp", D.mult(d.hp)) or nil
    y = title(b, x, y, getText("IGUI_MQ_UI_Donate"))
    if at ~= nil then
        y = b:para(x, y, getText("IGUI_MQ_UI_DonateBooked", D.dateTime(at)), w, D.EXTRA.info, nil)
        if hp ~= nil then y = b:para(x, y, hp, w, "textMuted", nil) end
        if d.on ~= true then return y, nil end
        y = b:para(x, y + 4, getText("IGUI_MQ_UI_DonateNext"), w, "textMuted", nil)
    else
        local cfg = C.defs().cfg.donate or {}
        y = b:para(x, y, getText("IGUI_MQ_UI_DonateGoal", D.num(target),
            getText("IGUI_MQ_UI_Weekday_" .. tostring(cfg.day or 6)), tostring(cfg.time or "")), w, D.EXTRA.info, nil)
        if hp ~= nil then y = b:para(x, y, hp, w, "textMuted", nil) end
    end
    y = progress(b, x, y + 2, w, total, target, D.EXTRA.info)
    y = b:para(x, y, getText("IGUI_MQ_UI_DonateMine", D.num(d.mine or 0)), w, "textMuted", nil)
    y = b:para(x, y, getText("IGUI_MQ_UI_DonateRule"), w, "text", nil)
    return y, foot(page, "donate", at ~= nil and "IGUI_MQ_UI_DonateOpenNext" or "IGUI_MQ_UI_DonateOpen", P.onDonate, nil,
        C.donateQuote(s, nil))
end

local function footH(f)
    if f == nil then return 0 end
    return 6 + (f.btn ~= nil and f.btn.height or D.fontH(nil))
end

-- the card's frame at height h and its foot at the bottom (side by side: both feet on one line)
local function closeCard(b, c, h)
    c.ops[1].h, c.ops[2].h = h, h
    local f = c.foot
    if f == nil then return end
    local fy = c.y + h - CPAD - footH(f) + 6
    if f.btn ~= nil then
        -- side by side a long label (RU, DE, big font) is cut to the card; the framework Button shows it whole on hover
        if f.btn.width > c.w - 2 * CPAD then f.btn:setWidth(c.w - 2 * CPAD) end
        f.btn:setX(c.x + CPAD)
        f.btn:setY(fy)
    else
        b:fitText(c.x + CPAD, fy, f.text, c.w - 2 * CPAD, "textMuted", nil)
    end
end

local function spend(b, page, x, y, w, s)
    local hs = type(s.hordes) == "table" and s.hordes or {}
    local list = {}
    if (type(hs.paid) == "table" and hs.paid.on == true) or type(hs.fund) == "table" then
        list[#list + 1] = { "fund", fundBody }
    end
    if donateOf(s) ~= nil then list[#list + 1] = { "donate", donateBody } end
    if #list == 0 then return y end
    y = b:section(x, y, x + w, getText("IGUI_MQ_UI_HordeSpend"), nil)
    local side = #list == 2 and w >= 600
    if side and s.donate.on then
        local label = tonumber(s.donate.hordeAt) and "IGUI_MQ_UI_DonateOpenNext" or "IGUI_MQ_UI_DonateOpen"
        -- Button text has 10 px padding on each side, in addition to the card padding.
        side = D.textW(getText(label), nil) + 20 + 2 * CPAD <= math.floor((w - GAP) / 2)
    end
    local cw = side and math.floor((w - GAP) / 2) or w
    local row, h = {}, 0
    for i, it in ipairs(list) do
        local c = { x = side and x + (i - 1) * (cw + GAP) or x, y = y, w = cw }
        D.mark(page, it[1], y, c.x)
        c.ops = openCard(b, c.x, y, cw)
        local bottom
        bottom, c.foot = it[2](b, page, c.x + CPAD, y + CPAD, cw - 2 * CPAD, s)
        c.h = bottom - y + footH(c.foot) + CPAD
        if side then
            row[#row + 1], h = c, math.max(h, c.h)
        else
            closeCard(b, c, c.h)
            y = y + c.h + GAP
        end
    end
    for _, c in ipairs(row) do closeCard(b, c, h) end
    return side and y + h + GAP or y
end

-- ===== my totals: one tile per stat, the all-time value; two a row when narrow =====
local function tiles(b, page, x, y, w)
    y = b:section(x, y, x + w, getText("IGUI_MQ_UI_HordesMine"), nil)
    local wy, ry = D.recordsWait(page, b, x, y, w)
    if wy ~= nil then return wy end
    y = ry
    local n = #P.TILES
    local mh, lh, pad = D.fontH(UIFont.Medium), D.fontH(nil), 8
    local cols = w >= math.max(480, n * (6 * lh + 2 * pad) + (n - 1) * GAP) and n or 2
    local tw = math.floor((w - (cols - 1) * GAP) / cols)
    local h = pad + lh + 2 + mh + pad
    for i, stat in ipairs(P.TILES) do
        local tx = x + ((i - 1) % cols) * (tw + GAP)
        local ty = y + math.floor((i - 1) / cols) * (h + GAP)
        local r = C.statRow(stat)
        b:card(tx, ty, tw, h, nil)
        b:fitText(tx + pad, ty + pad, D.statName(stat), tw - 2 * pad, "textMuted", nil)
        b:text(tx + pad, ty + pad + lh + 2, D.num(r and r.total or 0), D.EXTRA.gold, UIFont.Medium)
    end
    return y + math.ceil(n / cols) * (h + GAP)
end

-- ===== recent results: waves cleared; a failed one of several waves names the wave it failed in =====
local function result(e)
    local waves, cleared = tonumber(e.waves) or 1, tonumber(e.cleared) or 0
    if e.state == "success" then
        return getText("IGUI_MQ_UI_HordeRes_success", tostring(cleared), tostring(waves)), "success"
    end
    if e.state == "cancelled" then return getText("IGUI_MQ_UI_HordeRes_cancelled"), "textMuted" end
    local why = getText("IGUI_MQ_Admin_HordeWhy_" .. tostring(e.why))
    if waves > 1 then
        return getText("IGUI_MQ_UI_HordeRes_failedWave", tostring(cleared + 1), why, tostring(cleared)), "errorText"
    end
    return getText("IGUI_MQ_UI_HordeRes_failed", why), "errorText"
end

-- a cancel came before any spawn, so nobody took part in it
local function mine(e)
    local k = tonumber(e.mine) or 0
    if e.state == "cancelled" then return "-", "textFaint" end
    if k >= 1 then return D.num(k), "text" end
    return getText("IGUI_MQ_UI_HordeAbsent"), "textFaint"
end

local function points(e)
    local got = tonumber(e.got) or 0
    if got > 0 then return "+" .. D.num(got), D.EXTRA.gold end
    return "-", "textFaint"
end

-- nothing while the records load or failed: the totals above say which (no "no horde has ended yet" before we know)
local function recent(page, b, x, y, w)
    if C.records == nil then return y end
    y = b:section(x, y, x + w, getText("IGUI_MQ_UI_HordesRecent"), nil)
    local list = C.records.hordes
    local L = b:list(x, y, w)
    if type(list) ~= "table" or #list == 0 then
        return b:listEnd(L, b:para(x + 8, y + 6, getText("IGUI_MQ_UI_HordesEmpty"), w - 16, "textMuted", nil) + 4) + GAP
    end
    local hTime, hPlace, hRes = getText("IGUI_MQ_UI_ColTime"), getText("IGUI_MQ_UI_ColPlace"), getText("IGUI_MQ_UI_ColResult")
    local hMine, hPts = getText("IGUI_MQ_UI_ColMyKills"), getText("IGUI_MQ_UI_ColPoints")
    local rows = {}
    local timeW, placeW, mineW, ptsW = D.textW(hTime, nil), D.textW(hPlace, nil), D.textW(hMine, nil), D.textW(hPts, nil)
    local btnW = 0
    for i, e in ipairs(list) do
        if type(e) == "table" then
            local r = { D.dateTime(tonumber(e.endedAt) or 0), D.hordePlace(e) }
            r[3], r[4] = result(e)
            r[5], r[6] = mine(e)
            r[7], r[8] = points(e)
            -- nobody killed anything (cancelled, nobody came, the spawn failed): no results to show
            if (tonumber(e.joined) or 0) > 0 then
                local btn = page.pool:button("res:" .. i, page.UI, page.theme, getText("IGUI_MQ_UI_ViewResult"), page,
                    P.onResult, nil, nil)
                btn.internal = e.id
                btnW, r.btn = math.max(btnW, btn.width), btn
            end
            timeW, placeW = math.max(timeW, D.textW(r[1], nil)), math.max(placeW, D.textW(r[2], nil))
            mineW, ptsW = math.max(mineW, D.textW(r[5], nil)), math.max(ptsW, D.textW(r[7], nil))
            rows[#rows + 1] = r
        end
    end
    placeW = math.min(placeW, math.floor(w / 4))
    local rh = D.fontH(nil) + 8
    local placeX = x + 8 + timeW + 12
    local resX = placeX + placeW + 12
    local ptsR = x + w - 8 - (btnW > 0 and btnW + 12 or 0)
    local mineR = ptsR - ptsW - 12
    local resW = mineR - mineW - 12 - resX
    -- Keep the result readable when the other columns leave only a few characters.
    local below = resW < math.max(D.textW(hRes, nil), 8 * D.fontH(nil))
    if below then
        ptsR = x + w - 8
        mineR = ptsR - ptsW - 12
        placeW = mineR - mineW - 12 - placeX
        resX, resW = x + 8, w - 16
    end
    b:listHead(L, rh)
    b:text(x + 8, y + 4, hTime, "text", nil)
    b:fitText(placeX, y + 4, hPlace, placeW, "text", nil)
    if not below then b:text(resX, y + 4, hRes, "text", nil) end
    b:textRight(mineR, y + 4, hMine, "text", nil)
    b:textRight(ptsR, y + 4, hPts, "text", nil)
    y = y + rh
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        b:text(x + 8, y + 4, r[1], "textMuted", nil)
        b:textRight(mineR, y + 4, r[5], r[6], nil)
        b:textRight(ptsR, y + 4, r[7], r[8], nil)
        local bottom = b:para(placeX, y + 4, r[2], placeW, "text", nil) + 2
        local ry, rw = below and bottom or y, resW
        if r.btn ~= nil then
            r.btn:setX(x + w - 8 - r.btn.width)
            r.btn:setY(ry + 2)
            bottom = math.max(bottom, ry + r.btn.height + 4)
            if below then rw = rw - r.btn.width - 12 end
        end
        y = math.max(bottom, b:para(resX, ry + 4, r[3], rw, r[4], nil) + 2)
    end
    y = b:listEnd(L, y)
    return b:para(x, y + 6, getText("IGUI_MQ_UI_HordesNote"), w, "textMuted", nil) + GAP
end

-- a horde that ended while the page is open: ask once for the records that list it
local function refresh(s)
    local last = type(s.hordes) == "table" and s.hordes.last or nil
    local id = type(last) == "table" and last.id or nil
    if id == nil or id == P.askedFor then return end
    local list = C.records and C.records.hordes
    local top = type(list) == "table" and list[1] or nil
    if type(top) == "table" and top.id == id then return end
    P.askedFor = id
    C.requestRecords(true)
end

function P.layout(page)
    page.pool:begin()
    local b = D.begin(page.canvas)
    local w = D.contentW(page) - 2 * PAD
    local x, y = PAD, PAD
    local s = C.state
    y = b:header(x, y, x + w, getText("IGUI_MQ_UI_NavHordes"), nil)
    if s == nil then
        y = D.waiting(page, b, x, y, w)
        D.finish(page, y)
        return
    end
    refresh(s)
    y = now(page, b, x, y, w, s)
    y = spend(b, page, x, y, w, s)
    y = tiles(b, page, x, y, w)
    for _, id in ipairs(D.hordeTitles) do
        local rule = getText("IGUI_MQ_UI_TitleCondOne", D.titleText(id), D.hordeTitleCond(id))
        y = b:para(x, y, rule, w, "textMuted", nil) + 4
    end
    y = recent(page, b, x, y, w)
    D.finish(page, y)
end

P.spec = {
    id = "hordes", label = "IGUI_MQ_UI_NavHordes", icon = "skull", group = "quests", order = 25, ticking = true,
    shown = function() return MinidoracatQuest.PageHordes.shown() end,
    build = function(page) D.scrollPage(page) end,
    layout = function(page) MinidoracatQuest.PageHordes.layout(page) end,
    onShow = function() MinidoracatQuest.Client.requestRecords(true) end,
}
W.register(P.spec)
