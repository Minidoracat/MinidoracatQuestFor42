-- MinidoracatQuest/PageExchange.lua: the Points page (page id still "exchange"; user 2026-10-24 split it from My
--   records, plan points-sinks 2026-11-12 made it the page for every use of points, design 2026-12-12 split it in
--   three tabs): the balance card, then the tabs
--   * Uses: "use here" (the streak shield, the daily page's own card, and the exchange row that opens ExchangeDialog,
--     the page's only primary button) and "use on its page" (swap / sponsored horde / donation / squad contracts open
--     their page at their section, W.select anchor; the titles row switches to the Titles tab);
--   * Titles and colour (shown while titles or the colour are sold, or a colour still runs): the point titles (buy,
--     wear) and the title colour for rent (plan points-play 2026-11-12 section 4);
--   * Points history (state.exchange.hist and state.spent merged, C.pointsLog).
--   W.select("exchange", tab id) opens a tab. In the nav while any use is on, exchange works, or there is history
--   (spec.shown, Window.navGroups).

if isServer() then return end

require "MinidoracatQuest/Client"
require "MinidoracatQuest/Draw"
require "MinidoracatQuest/Window"
require "MinidoracatQuest/PageDaily"

local Q = MinidoracatQuest
local C, D, W = Q.Client, Q.Draw, Q.Window
local P = Q.PageExchange or {}
Q.PageExchange = P

local PAD, GAP = D.PAD, D.GAP

local function ex(s) return type(s) == "table" and type(s.exchange) == "table" and s.exchange or {} end
local function open(e) return e.available == true and e.enabled ~= false end
-- the colour for rent: multiplayer only. Single player draws no title over the head nor in chat (Titles.lua), so
-- there the colour section is only the note why (user 2026-12-12)
local function colorUse(u) return isClient() and u.color or nil end

function P.shown()
    local s = C.state
    for k in pairs(C.uses(s)) do if k ~= "color" or isClient() then return true end end
    local e = ex(s)
    return open(e) or (type(e.hist) == "table" and #e.hist > 0) or (s ~= nil and type(s.spent) == "table" and #s.spent > 0)
end

function P.onExchange() if Q.ExchangeDialog then Q.ExchangeDialog.open() end end
-- the uses on other pages: open the page at the use's section (W.select anchor, D.mark on that page)
function P.onGo(page, btn) W.select(btn.go, btn.anchor) end
function P.onTitlesTab(page) D.pickTab(page, "tab", "titles") end

local TABS = { uses = true, titles = true, log = true }

-- the Titles and colour tab: titles on sale, the colour for rent, or a rented colour still running (back to gold
-- stays possible after the colour was switched off)
local function titlesShown(s, u)
    return #C.shopTitles(s) > 0 or colorUse(u) ~= nil or D.titleColorId(s.titleColor, nil) ~= nil
end

-- ===== balance card: the label and the big balance on one line, the season and all-time sums on the right when they
-- fit (else a line under), the spend note =====
local function card(b, page, x, y, w, s)
    local pts = type(s.points) == "table" and s.points or {}
    local pad = 10
    local mh, lh = D.fontH(UIFont.Medium), D.fontH(nil)
    local label, num = getText("IGUI_MQ_UI_Balance"), D.num(C.balance(s))
    local sub = getText("IGUI_MQ_UI_PointsSub", D.num(pts.season or 0), D.num(pts.total or 0))
    local labW, numW = D.textW(label, nil), D.textW(num, UIFont.Medium)
    local inline = x + pad + labW + 8 + numW <= x + w - pad
    local numX = inline and x + pad + labW + 8 or x + pad
    local topH = inline and mh or lh + 2 + mh
    local side = inline and numX + numW + 16 + D.textW(sub, nil) <= x + w - pad
    local subLines = side and {} or D.wrap(page.UI, sub, w - 2 * pad, UIFont.Small)
    local noteLines = D.wrap(page.UI, getText("IGUI_MQ_UI_PointsSpendNote"), w - 2 * pad, UIFont.Small)
    local h = pad + topH + 4 + (#subLines + #noteLines) * (lh + 2) + pad
    b:card(x, y, w, h, D.EXTRA.gold)
    local cy = y + pad
    local ly = inline and cy + mh - lh or cy   -- the label on the big number's baseline
    b:text(x + pad, ly, label, "textMuted", nil)
    b:text(numX, inline and cy or cy + lh + 2, num, D.EXTRA.gold, UIFont.Medium)
    if side then b:textRight(x + w - pad, ly, sub, "textMuted", nil) end
    cy = cy + topH + 4
    for _, l in ipairs(subLines) do
        b:text(x + pad, cy, l, "textMuted", nil)
        cy = cy + lh + 2
    end
    for _, l in ipairs(noteLines) do
        b:text(x + pad, cy, l, "textMuted", nil)
        cy = cy + lh + 2
    end
    return y + h + GAP
end

-- one list box, a row per use: its name, muted lines, its button on the right (under the text when wider than 35 %
-- of the list). rows = { { name, { { text, token } }, button } }; returns the y below
local function useList(b, x, y, w, rows)
    local L = b:list(x, y, w)
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        local btn = r[3]
        local below = btn.width > w * 0.35
        local tw = w - 16 - (below and 0 or btn.width + 12)
        local ty = b:para(x + 8, y + 6, r[1], tw, "text", nil)
        for _, l in ipairs(r[2]) do ty = b:para(x + 8, ty, l[1], tw, l[2], nil) end
        if below then
            btn:setX(x + 8)
            btn:setY(ty + 2)
            ty = ty + 2 + btn.height + 4
        else
            btn:setX(x + w - 8 - btn.width)
            btn:setY(y + 4)
            ty = math.max(ty, y + 4 + btn.height + 2)
        end
        y = ty + 4
    end
    return b:listEnd(L, y) + GAP
end

-- ===== Uses tab: what this page buys right here, then the uses on their own page =====
local function uses(b, page, x, y, w, s)
    local u, here, away = C.uses(s), {}, {}
    local function go(key, label, pageId, anchor)
        local btn = page.pool:button(key, page.UI, page.theme, getText(label), page, P.onGo, nil, nil)
        btn.go, btn.anchor = pageId, anchor
        return btn
    end
    local shield = Q.PageDaily.shieldShown(s)
    local e = ex(s)
    if open(e) then
        local q = C.exchangeQuote(s, "")
        local sub = { { getText("IGUI_MQ_UI_ExLeft", D.num(q.left)), "textMuted" },
            { getText("IGUI_MQ_UI_ExRateNote", D.mult(q.rate)), "textMuted" } }
        local queued = math.floor(tonumber(e.queued) or 0)
        if queued > 0 then sub[#sub + 1] = { getText("IGUI_MQ_UI_ExQueuedNote", D.num(queued)), "warning" } end
        here[#here + 1] = { getText("IGUI_MQ_UI_ExTitle"), sub, page.pool:button("exchange", page.UI, page.theme,
            getText("IGUI_MQ_UI_ExchangeOpen"), page, P.onExchange, "primary", nil) }
    end
    if u.swap then
        -- day.swaps: free swaps left today; day.paid: paid swaps made today (servers that sell them)
        local day = type(s.day) == "table" and s.day or {}
        local paidLeft = math.max(0, math.floor(tonumber(u.swap.perDay) or 0) - math.floor(tonumber(day.paid) or 0))
        away[#away + 1] = { getText("IGUI_MQ_UI_Swap"), { { getText("IGUI_MQ_UI_UseSwapNow",
            tostring(math.floor(tonumber(day.swaps) or 0)), D.num(u.swap.pts or 0), tostring(paidLeft)), "textMuted" } },
            go("useSwap", "IGUI_MQ_UI_GoDaily", "daily", "quests") }
    end
    if u.horde then
        -- a fund collecting: its target and how far; else the cheapest tier (hordes.paid.tiers go by price)
        local f = type(s.hordes.fund) == "table" and s.hordes.fund or nil
        local sub
        if f ~= nil and f.state ~= "ready" then
            sub = getText("IGUI_MQ_UI_UseHordeOpen", D.num(f.pts or 0), D.num(f.total or 0), D.num(f.pts or 0))
        else
            local t1 = type(u.horde.tiers) == "table" and u.horde.tiers[1] or {}
            sub = getText("IGUI_MQ_UI_UseFundSub", D.num(t1.pts or 0))
        end
        away[#away + 1] = { getText("IGUI_MQ_UI_Fund"), { { sub, "textMuted" } },
            go("useHorde", "IGUI_MQ_UI_GoHordes", "hordes", "fund") }
    end
    if u.donate then
        away[#away + 1] = { getText("IGUI_MQ_UI_Donate"), { { getText("IGUI_MQ_UI_UseDonateSub", D.num(u.donate.target or 0)),
            "textMuted" } }, go("useDonate", "IGUI_MQ_UI_GoHordes", "hordes", "donate") }
    end
    if u.contract then
        away[#away + 1] = { getText("IGUI_MQ_UI_NavContracts"), { { getText("IGUI_MQ_UI_UseContractSub"), "textMuted" } },
            go("useContract", "IGUI_MQ_UI_GoContracts", "contracts", nil) }
    end
    local jumps = #away > 0   -- the "Go to..." note: only rows that open another page
    local list, col = C.shopTitles(s), colorUse(u)
    if #list > 0 or col ~= nil then
        local from = nil
        for _, t in ipairs(list) do if from == nil or t.pts < from then from = t.pts end end
        local cdays = col ~= nil and D.days(tonumber(col.days) or 0) or nil
        local sub
        if from ~= nil and cdays ~= nil then
            sub = getText("IGUI_MQ_UI_UseTitlesSub", D.num(from), D.num(col.pts or 0), cdays)
        elseif from ~= nil then
            sub = getText("IGUI_MQ_UI_UseTitlesSubT", D.num(from))
        else
            sub = getText("IGUI_MQ_UI_UseTitlesSubC", D.num(col.pts or 0), cdays)
        end
        away[#away + 1] = { getText("IGUI_MQ_UI_UseTitles"), { { sub, "textMuted" } }, page.pool:button("useTitles",
            page.UI, page.theme, getText("IGUI_MQ_UI_GoTitles"), page, P.onTitlesTab, nil, nil) }
    end
    if not shield and #here == 0 and #away == 0 then
        local L = b:list(x, y, w)
        return b:listEnd(L, b:para(x + 8, y + 6, getText("IGUI_MQ_UI_UsesEmpty"), w - 16, "textMuted", nil) + 4) + GAP
    end
    local lh = D.fontH(nil)
    if shield or #here > 0 then
        b:text(x, y, getText("IGUI_MQ_UI_UsesHere"), "textMuted", nil)
        y = Q.PageDaily.shieldCard(b, page, x, y + lh + 4, w, s)
        if #here > 0 then y = useList(b, x, y, w, here) end
    end
    if #away > 0 then
        b:text(x, y, getText("IGUI_MQ_UI_UsesElsewhere"), "textMuted", nil)
        y = useList(b, x, y + lh + 4, w, away)
        if jumps then y = b:para(x, y, getText("IGUI_MQ_UI_UsesJumpNote"), w, "textMuted", nil) + GAP end
    end
    return y
end

-- ===== point titles (plan points-sinks 3): wear the owned ones, buy the ones the balance covers, else how many short
function P.onBuyTitle(page, btn)
    local pay, id = btn.pay, btn.internal
    D.askSpend(page, "titleRid", { title = getText("IGUI_MQ_UI_TitleBuyAsk", D.num(pay), D.titleText(id)),
        text = getText("IGUI_MQ_UI_TitleBuyNote") .. "\n" .. D.balanceAfter(pay), confirm = getText("IGUI_MQ_UI_TitleBuy") },
        "buyTitle", { id = id, pay = pay })
end

-- wearing costs nothing: a plain request like My records' (PageRecords.setTitle), not a spend
function P.onWear(page, btn)
    if C.isPending(page.titleRid) then return end
    page.titleRid = C.send("title", { id = btn.internal }, function(r)
        page.titleRid = nil
        if not r.ok then D.toast(D.codeText(r.code), "", nil) end
        page.dirty = true
    end)
    page.dirty = true
end

local function titles(b, page, x, y, w, s)
    local list = C.shopTitles(s)
    if #list == 0 then return y end
    y = b:section(x, y, x + w, getText("IGUI_MQ_UI_ShopTitles"), nil)
    local owned = {}
    for _, id in ipairs(type(s.titles) == "table" and s.titles or {}) do owned[id] = true end
    local bal, pending = C.balance(s), C.isPending(page.titleRid)
    local lh = D.fontH()
    local hName, hPts, hAct = getText("IGUI_MQ_UI_TitleLabel"), getText("IGUI_MQ_UI_ColPoints"), getText("IGUI_MQ_UI_ColAction")
    local worn = getText("IGUI_MQ_UI_TitleWorn")
    local ptsW, actW, rows = D.textW(hPts, nil), D.textW(hAct, nil), {}
    for _, t in ipairs(list) do
        local r = { t = t, price = D.num(t.pts) }
        if owned[t.id] and s.title == t.id then
            r.worn, r.actW = true, 20 + D.textW(worn, nil)
        elseif owned[t.id] then
            r.btn = page.pool:button("tw:" .. t.id, page.UI, page.theme, getText("IGUI_MQ_UI_TitleUse"), page, P.onWear, nil, nil)
        elseif bal >= t.pts then
            r.btn = page.pool:button("tb:" .. t.id, page.UI, page.theme, getText("IGUI_MQ_UI_TitleBuyFor", D.num(t.pts)), page,
                P.onBuyTitle, nil, nil)
            r.btn.pay = t.pts
        else
            r.short = getText("IGUI_MQ_UI_PointsShort", D.num(t.pts - bal))
            r.actW = D.textW(r.short, nil)
        end
        if r.btn then
            r.btn.internal = t.id
            r.btn:setEnabled(not pending)
            r.actW = r.btn.width
        end
        ptsW, actW = math.max(ptsW, D.textW(r.price, nil)), math.max(actW, r.actW)
        rows[#rows + 1] = r
    end
    -- a wide action column (a long translation) goes under the name, so names keep room to wrap
    local below = actW > w * 0.35
    local ptsR = x + w - 8 - (below and 0 or actW + 12)
    local nameW = ptsR - ptsW - 12 - (x + 8)
    local rh = lh + 8
    local L = b:list(x, y, w)
    b:listHead(L, rh)
    b:fitText(x + 8, y + 4, hName, nameW, "text", nil)
    b:textRight(ptsR, y + 4, hPts, "text", nil)
    if not below then b:textRight(x + w - 8, y + 4, hAct, "text", nil) end
    y = y + rh
    local endsAt = type(s.season) == "table" and tonumber(s.season.endsAt) or nil
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        local name = D.titleText(r.t.id)
        local ny = b:para(x + 8, y + 4, name, nameW, D.EXTRA.gold, nil)   -- wraps, never cut
        -- the season-only note: under the action at the right (design 2026-12-12) while the name keeps one line and
        -- the note fits the row, else under the name
        local note = r.t.season and endsAt ~= nil and getText("IGUI_MQ_UI_TitleSeasonOnly", D.duration(D.left(endsAt))) or nil
        local noteRight = note ~= nil and not below and D.textW(name, nil) <= nameW and D.textW(note, nil) <= w - 16
        if note ~= nil and not noteRight then ny = b:para(x + 8, ny, note, nameW, "textMuted", nil) end
        b:textRight(ptsR, y + 4, r.price, "text", nil)
        local ay, ax = y + 4, x + w - 8 - r.actW
        if below then ay, ax = ny + 2, x + 8 end
        local bottom = ay + lh
        if r.btn then
            r.btn:setX(ax)
            r.btn:setY(ay - 2)
            bottom = ay - 2 + r.btn.height
        elseif r.worn then
            b:icon(ax, ay, 16, "check", D.EXTRA.success, "v")
            b:text(ax + 20, ay, worn, D.EXTRA.success, nil)
        else
            b:text(ax, ay, r.short, "textMuted", nil)
        end
        if noteRight then
            b:textRight(x + w - 8, bottom + 2, note, "textMuted", nil)
            bottom = bottom + 2 + lh
        end
        y = math.max(ny, bottom) + 4
    end
    return b:listEnd(L, y) + GAP
end

-- ===== title colour (plan points-play 2026-11-12 section 4): a preview with the worn title, gold and the five colours,
-- each row a swatch, its name and its button (review 1112: never the colour alone); every change asks first =====
function P.onColor(page, btn)
    local c, s = btn.internal, C.state
    if c == "" then
        D.askSpend(page, "colorRid", { title = getText("IGUI_MQ_UI_ColorBackAsk"), text = getText("IGUI_MQ_UI_ColorBackNote"),
            confirm = getText("IGUI_MQ_UI_ColorBack") }, "titleColor", { c = "", pay = 0 })
        return
    end
    local cfg = C.uses(s).color or {}
    local name, days = getText("IGUI_MQ_UI_Color_" .. c), D.days(tonumber(cfg.days) or 0)
    local text = getText("IGUI_MQ_UI_ColorAskNote", D.num(btn.pay), days)
    if D.titleColorId(s and s.titleColor, nil) ~= nil then text = text .. "\n" .. getText("IGUI_MQ_UI_ColorAskRestart", days) end
    D.askSpend(page, "colorRid", { title = getText("IGUI_MQ_UI_ColorAsk", name), text = text .. "\n" .. D.balanceAfter(btn.pay),
        confirm = getText("IGUI_MQ_UI_ColorUse", name) }, "titleColor", { c = c, pay = btn.pay })
end

-- the preview card: "Preview", the worn title in the colour in use (or "pick a title first"), and on the right the
-- colour in use with its time left (under the title when the row is too narrow). Returns the y below
local function preview(b, page, x, y, w, s, cur, tc)
    local pad, lh = 10, D.fontH(nil)
    local label = getText("IGUI_MQ_UI_ColorPreview")
    local right = cur ~= nil and getText("IGUI_MQ_UI_ColorLeft", getText("IGUI_MQ_UI_Color_" .. cur),
        D.duration(D.left(tc.untilMs))) or nil
    local worn = s.title ~= nil and s.title ~= ""
    local font = worn and UIFont.Medium or UIFont.Small
    local fh = D.fontH(font)
    local tx = x + pad + D.textW(label, nil) + 12
    local rw = right ~= nil and D.textW(right, nil) + 12 or 0
    local rightBelow = right ~= nil and x + w - pad - rw - tx < 80
    if rightBelow then rw = 0 end
    local text = worn and getText("IGUI_MQ_UI_ChatTitle", D.titleText(s.title)) or getText("IGUI_MQ_UI_ColorNoTitle")
    local lines = D.wrap(page.UI, text, x + w - pad - rw - tx, font)
    local h = pad + math.max(lh, #lines * (fh + 2)) + (rightBelow and lh + 4 or 0) + pad
    b:card(x, y, w, h, nil)
    local my = y + pad + math.floor((fh - lh) / 2)   -- the small texts centred on the title's first line
    b:text(x + pad, my, label, "textMuted", nil)
    local ly = y + pad
    for _, l in ipairs(lines) do
        b:text(tx, ly, l, worn and D.TITLE_RGB[cur or "gold"] or "textMuted", font)
        ly = ly + fh + 2
    end
    if rightBelow then
        b:text(tx, ly + 2, right, "textMuted", nil)
    elseif right ~= nil then
        b:textRight(x + w - pad, my, right, "textMuted", nil)
    end
    return y + h + 6
end

-- the colour section: the price on the right of its title, the rule and the multiplayer-only note before the choice,
-- the preview, then a table colour | cost | action (a narrow row stacks the cost under the name, a wide action
-- under both)
local function colors(b, page, x, y, w, s)
    local cfg = C.uses(s).color
    local tc = type(s.titleColor) == "table" and s.titleColor or nil
    local cur = D.titleColorId(tc, nil)
    if cfg == nil and cur == nil then return y end
    if not isClient() then
        y = b:section(x, y, x + w, getText("IGUI_MQ_UI_ColorHead"), nil)
        return b:para(x, y, getText("IGUI_MQ_UI_ColorMpOnly"), w, "warning", nil) + GAP
    end
    local pts = cfg ~= nil and tonumber(cfg.pts) or nil
    local days = cfg ~= nil and D.days(tonumber(cfg.days) or 0) or nil
    local chips = nil
    if cfg ~= nil then chips = { { getText("IGUI_MQ_UI_ColorPrice", D.num(pts or 0), days), D.EXTRA.gold } } end
    y = b:section(x, y, x + w, getText("IGUI_MQ_UI_ColorHead"), chips)
    if cfg ~= nil then y = b:para(x, y, getText("IGUI_MQ_UI_ColorRule", days), w, "textMuted", nil) end
    y = b:para(x, y, getText("IGUI_MQ_UI_ColorMpOnly"), w, "textMuted", nil) + 6
    y = preview(b, page, x, y, w, s, cur, tc)
    local lh = D.fontH(nil)
    local bal, pending = C.balance(s), C.isPending(page.colorRid)
    local worn = getText("IGUI_MQ_UI_TitleWorn")
    local hColor, hCost, hAct = getText("IGUI_MQ_UI_ColColor"), getText("IGUI_MQ_UI_ColCost"), getText("IGUI_MQ_UI_ColAction")
    local rows, nameW, costW, actW = {}, D.textW(hColor, nil), D.textW(hCost, nil), D.textW(hAct, nil)
    local ids = { "gold" }
    for _, c in ipairs(Q.Contract.TITLE_COLORS) do ids[#ids + 1] = c end
    for _, c in ipairs(ids) do
        local r = { c = c, name = getText("IGUI_MQ_UI_Color_" .. c) }
        if c == "gold" then
            r.cost = getText("IGUI_MQ_UI_ColorFree")
        elseif pts ~= nil then
            r.cost = getText("IGUI_MQ_UI_ColorCost", D.num(pts), days)
        end
        if c == (cur or "gold") then
            r.worn, r.actW = true, 20 + D.textW(worn, nil)
        elseif c == "gold" then
            r.btn = page.pool:button("col:gold", page.UI, page.theme, getText("IGUI_MQ_UI_ColorBack"), page, P.onColor, nil, nil)
            r.btn.internal = ""
        elseif pts ~= nil and bal >= pts then
            r.btn = page.pool:button("col:" .. c, page.UI, page.theme, getText("IGUI_MQ_UI_ColorRent", days, D.num(pts)), page,
                P.onColor, nil, nil)
            r.btn.internal, r.btn.pay = c, pts
        elseif pts ~= nil then
            r.short = getText("IGUI_MQ_UI_PointsShort", D.num(pts - bal))
            r.actW = D.textW(r.short, nil)
        end
        if r.btn then
            r.btn:setEnabled(not pending)
            r.actW = r.btn.width
        end
        nameW = math.max(nameW, 22 + D.textW(r.name, nil))
        costW = math.max(costW, r.cost ~= nil and D.textW(r.cost, nil) or 0)
        actW = math.max(actW, r.actW or 0)
        rows[#rows + 1] = r
    end
    local inline = 16 + nameW + 16 + costW + 12 + actW <= w
    local below = not inline and actW > w * 0.35
    local costX = x + 8 + nameW + 16
    local textW = inline and nameW - 22 or w - 16 - 22 - (below and 0 or actW + 12)
    local rh = lh + 8
    local L = b:list(x, y, w)
    b:listHead(L, rh)
    b:fitText(x + 8, y + 4, hColor, inline and nameW or textW + 22, "text", nil)
    if inline then b:fitText(costX, y + 4, hCost, costW, "text", nil) end
    if not below then b:textRight(x + w - 8, y + 4, hAct, "text", nil) end
    y = y + rh
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        b:rect(x + 8, y + 4 + math.floor((lh - 14) / 2), 14, 14, D.TITLE_RGB[r.c])   -- the swatch
        local ny = b:para(x + 30, y + 4, r.name, textW, "text", nil)
        if r.cost ~= nil then
            if inline then
                b:text(costX, y + 4, r.cost, r.c == "gold" and "textMuted" or "text", nil)
            else
                ny = b:para(x + 30, ny, r.cost, textW, "textMuted", nil)
            end
        end
        local ay, ax = y + 4, x + w - 8 - (r.actW or 0)
        if below then ay, ax = ny + 2, x + 30 end
        local bottom = ay + lh
        if r.btn then
            r.btn:setX(ax)
            r.btn:setY(ay - 2)
            bottom = ay - 2 + r.btn.height
        elseif r.worn then
            b:icon(ax, ay, 16, "check", D.EXTRA.success, "v")
            b:text(ax + 20, ay, worn, D.EXTRA.success, nil)
        elseif r.short then
            b:text(ax, ay, r.short, "textMuted", nil)
        end
        y = math.max(ny, bottom) + 4
    end
    return b:listEnd(L, y) + GAP
end

-- ===== points history: exchanges (their state in words and color) and spends / refunds, newest first =====
local EX_STATE = { paid = { "IGUI_MQ_UI_ExStatePaid", "success" }, queued = { "IGUI_MQ_UI_ExQueued", "warning" },
    refunded = { "IGUI_MQ_UI_ExStateRefunded", "errorText" } }
local SPENT = { swap = "IGUI_MQ_UI_LogSwap", shield = "IGUI_MQ_UI_LogShield", title = "IGUI_MQ_UI_LogTitle",
    horde = "IGUI_MQ_UI_LogHorde", hordeRefund = "IGUI_MQ_UI_LogHordeRefund", hordeBack = "IGUI_MQ_UI_LogHordeBack",
    donate = "IGUI_MQ_UI_LogDonate", contract = "IGUI_MQ_UI_LogContract",
    contractRefund = "IGUI_MQ_UI_LogContractRefund", contractBack = "IGUI_MQ_UI_LogContractBack",
    contractBonus = "IGUI_MQ_UI_LogContractBonus", color = "IGUI_MQ_UI_LogColor" }
-- what a history row names: the title, the contract or the colour (Points.pay / unpay ref)
local function refText(what, ref)
    if what == "title" then return D.titleText(ref) end
    if string.sub(what, 1, 8) == "contract" then return getText("IGUI_MQ_Contract_" .. tostring(ref)) end
    if what == "color" then return getText("IGUI_MQ_UI_Color_" .. tostring(ref)) end
    return nil
end

local function logRow(e)
    local r = { time = D.dateTime(e.at) }
    if e.ex ~= nil then
        local h = e.ex
        local st = EX_STATE[h.state] or EX_STATE.paid
        r.detail, r.state, r.stateTok = getText("IGUI_MQ_UI_LogExchange", D.num(h.coins or 0)), getText(st[1]), st[2]
        if h.state == "refunded" then
            r.pts, r.ptsTok = "0", "textMuted"   -- the points came back
        else
            r.pts, r.ptsTok = D.num(-(tonumber(h.amount) or 0)), "text"
        end
        return r
    end
    local sp = e.spent
    local key = SPENT[sp.what]
    local ref = key ~= nil and refText(sp.what, sp.ref) or nil
    r.detail = key == nil and tostring(sp.what) or (ref ~= nil and getText(key, ref) or getText(key))
    local n = tonumber(sp.n) or 0
    if n > 0 then r.pts, r.ptsTok = "+" .. D.num(n), D.EXTRA.success else r.pts, r.ptsTok = D.num(n), "text" end
    return r
end

local function history(b, x, y, w, s)
    local log = C.pointsLog(s)
    local L = b:list(x, y, w)
    if #log == 0 then
        return b:listEnd(L, b:para(x + 8, y + 6, getText("IGUI_MQ_UI_PointsLogEmpty"), w - 16, "textMuted") + 4) + GAP
    end
    local hTime, hDetail, hPts = getText("IGUI_MQ_UI_ColTime"), getText("IGUI_MQ_UI_ColDetail"), getText("IGUI_MQ_UI_ColPoints")
    local rows, timeW, ptsW = {}, D.textW(hTime), D.textW(hPts)
    for _, e in ipairs(log) do
        local r = logRow(e)
        timeW, ptsW = math.max(timeW, D.textW(r.time)), math.max(ptsW, D.textW(r.pts))
        rows[#rows + 1] = r
    end
    local lh = D.fontH()
    local rh = lh + 8
    local midX = x + 8 + timeW + 16
    local midW = x + w - 8 - ptsW - 16 - midX
    b:listHead(L, rh)
    b:text(x + 8, y + 4, hTime, "text")
    b:fitText(midX, y + 4, hDetail, midW, "text")
    b:textRight(x + w - 8, y + 4, hPts, "text")
    y = y + rh
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        b:text(x + 8, y + 4, r.time, "textMuted")
        b:textRight(x + w - 8, y + 4, r.pts, r.ptsTok)
        local lines = D.wrap(b.UI, r.detail, midW, UIFont.Small)
        local ly = y + 4
        for _, l in ipairs(lines) do
            b:text(midX, ly, l, "text")
            ly = ly + lh + 2
        end
        if r.state ~= nil then
            -- the state word stays whole: after the detail when it fits, else on the next line
            local lastW = D.textW(lines[#lines] or "")
            if #lines > 0 and lastW + 8 + D.textW(r.state) <= midW then
                b:text(midX + lastW + 8, ly - lh - 2, r.state, r.stateTok)
            else
                b:text(midX, ly, r.state, r.stateTok)
                ly = ly + lh + 2
            end
        end
        y = math.max(y + rh, ly + 2)
    end
    return b:listEnd(L, y) + GAP
end

function P.layout(page)
    page.pool:begin()
    local b = D.begin(page.canvas)
    local w = D.contentW(page) - 2 * PAD
    local x, y = PAD, PAD
    local s = C.state
    y = b:header(x, y, x + w, getText("IGUI_MQ_UI_NavExchange"))
    if s == nil then
        y = D.waiting(page, b, x, y, w)
        D.finish(page, y)
        return
    end
    y = card(b, page, x, y, w, s)
    if TABS[page.want] then page.tab = page.want end   -- W.select("exchange", tab id)
    local tabsY = y
    y = D.tabs(page, "tabs", {
        { id = "uses", label = getText("IGUI_MQ_UI_TabUses") },
        { id = "titles", label = getText("IGUI_MQ_UI_TabTitles"), hidden = not titlesShown(s, C.uses(s)) },
        { id = "log", label = getText("IGUI_MQ_UI_PointsLog") },
    }, "tab", x, y, w)
    D.mark(page, page.tab, tabsY, nil)
    if page.tab == "titles" then
        y = titles(b, page, x, y, w, s)
        y = colors(b, page, x, y, w, s)
    elseif page.tab == "log" then
        y = history(b, x, y, w, s)
    else
        y = uses(b, page, x, y, w, s)
    end
    D.finish(page, y)
end

P.spec = {
    id = "exchange", label = "IGUI_MQ_UI_NavExchange", icon = "coins", group = "results", order = 60,
    shown = function() return MinidoracatQuest.PageExchange.shown() end,
    build = function(page) D.scrollPage(page) end,
    layout = function(page) MinidoracatQuest.PageExchange.layout(page) end,
}
W.register(P.spec)
