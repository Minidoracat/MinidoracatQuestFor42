-- MinidoracatQuest/PageContracts.lua: the Squad contracts page (plan points-play 2026-11-12 section 2, its five states;
--   texts of revision 1113; layout of the player UI redesign 2026-12-12). No contract of mine: the squads gathering
--   (Join..., their terms and the kills I need for a bonus), then the templates as a table (Start..., or how many
--   points are missing). Gathering: the members, the target at the size now, Start now (the leader) and Leave.
--   Running: time left, the squad's and my kills as bars, every member's kills. The result comes as a toast
--   (P.toastText), and stays in Recent contracts (records.contracts, Contracts.recent). Start and Join ask first
--   (Draw.askSpend): the stake, what comes back when met, the share rule, nothing back otherwise, no leaving once it
--   runs, the contracts left today; Start sends the template's sig with it (review r1 B-3). Leave (a member) and
--   Disband squad (the leader) ask too: the stake(s) come back and it uses one of today's contracts (B-4, B-5).
--   In the nav while contracts are on (never in single player, B-6) or the player is in one (state.contracts).
--   The tracker row of a running contract is Hud.contractRow.

if isServer() then return end

require "MinidoracatQuest/Client"
require "MinidoracatQuest/Draw"
require "MinidoracatQuest/Window"

local Q = MinidoracatQuest
local C, D, W = Q.Client, Q.Draw, Q.Window
local P = Q.PageContracts or {}
Q.PageContracts = P

local PAD, GAP = D.PAD, D.GAP

local function part(s) return type(s) == "table" and type(s.contracts) == "table" and s.contracts or nil end

function P.shown()
    local ct = part(C.state)
    return ct ~= nil and (ct.on == true or ct.mine ~= nil)
end

function P.name(tpl) return getText("IGUI_MQ_Contract_" .. tostring(tpl)) end

-- a member as the server named them (Contracts.state: me / anonymous, the real name only to admins / n)
function P.who(m)
    if type(m) ~= "table" then return "" end
    if m.me then return getText("IGUI_MQ_Contract_You") end
    if m.anon then return m.a ~= nil and getText("IGUI_MQ_UI_AnonReal", m.a) or getText("IGUI_MQ_UI_Anonymous") end
    return tostring(m.n)
end

-- what a met contract gives back to a member: { back, bonus, need } (same rounding as the server's Contracts.finish)
function P.payout(c)
    local stake = tonumber(c.stake) or 0
    return { back = math.floor(stake * (tonumber(c.returnPct) or 0) / 100),
        bonus = math.floor(stake * (tonumber(c.bonusPct) or 0) / 100),
        need = math.ceil((tonumber(c.perMember) or 0) * (tonumber(c.sharePct) or 0) / 100) }
end

-- ===== start / join: asked first (review 1112: no stake without a question) =====
function P.ask(page, join, c, args, cmd)
    local ct = part(C.state) or {}
    local stake, pay = tonumber(c.stake) or 0, P.payout(c)
    local text = table.concat({
        getText("IGUI_MQ_Contract_AskStake", D.num(stake), D.num(pay.back), D.num(pay.bonus)),
        getText("IGUI_MQ_Contract_AskShare", tostring(c.sharePct or 0), D.num(pay.need), D.num(pay.back)),
        getText("IGUI_MQ_Contract_AskLose"),
        getText("IGUI_MQ_Contract_Rule_Kills"),
        getText("IGUI_MQ_Contract_AskToday", tostring(math.max(0, (tonumber(ct.perDay) or 0) - (tonumber(ct.today) or 0)))),
        D.balanceAfter(stake),
    }, "\n")
    D.askSpend(page, "spendRid", { title = getText(join and "IGUI_MQ_Contract_AskJoin" or "IGUI_MQ_Contract_AskStart", P.name(c.tpl or c.id)),
        text = text, confirm = getText(join and "IGUI_MQ_Contract_JoinConfirm" or "IGUI_MQ_Contract_StartConfirm", D.num(stake)) },
        cmd, args)
end

function P.onStart(page, btn)
    local ct = part(C.state) or {}
    -- the template as the state has it now: its numbers and its sig come from the same state
    local t = btn.tpl
    for _, x in ipairs(type(ct.tpls) == "table" and ct.tpls or {}) do
        if x.id == t.id then t = x end
    end
    -- a new contract copies today's percentages (Contracts.start)
    local c = { tpl = t.id, stake = t.stake, perMember = t.perMember, returnPct = ct.returnPct, bonusPct = ct.bonusPct,
        sharePct = ct.sharePct }
    P.ask(page, false, c, { tpl = t.id, pay = t.stake, sig = tostring(t.sig or "") }, "contractStart")
end

function P.onJoin(page, btn)
    local o = btn.open
    P.ask(page, true, o, { id = o.id, pay = o.stake }, "contractJoin")
end

-- leaving and starting take no points: plain requests, the reply's state redraws the page
local function act(page, cmd, args)
    if C.isPending(page.actRid) then return end
    page.actRid = C.send(cmd, args, function(r)
        page.actRid = nil
        if not r.ok then D.toast(D.codeText(r.code), "", nil) end
        page.dirty = true
    end)
    page.dirty = true
end
-- Leave / Disband squad: asked first; either uses one of today's contracts (Contracts.leave)
function P.onLeave(page, btn)
    local c, ct = btn.mine, part(C.state) or {}
    if C.isPending(page.actRid) or type(c) ~= "table" then return end
    if not D.has(page.UI, "dialog") then
        D.toast(getText("IGUI_MQ_UI_NeedFramework"), "")
        return
    end
    local left = math.max(0, (tonumber(ct.perDay) or 0) - (tonumber(ct.today) or 0) - 1)
    local stake = D.num(c.stake or 0)
    local o = c.lead and { title = getText("IGUI_MQ_Contract_AskDisband"), confirm = getText("IGUI_MQ_Contract_Disband"),
        text = getText("IGUI_MQ_Contract_AskDisbandBody", stake), danger = true }
        or { title = getText("IGUI_MQ_Contract_AskLeave"), confirm = getText("IGUI_MQ_Contract_Leave", stake),
        text = getText("IGUI_MQ_Contract_AskLeaveBody", stake) }
    page.UI.Dialog.show({ title = o.title, text = o.text .. "\n" .. getText("IGUI_MQ_Contract_AskUsesDay", tostring(left)),
        confirmText = o.confirm, cancelText = getText("UI_Cancel"), danger = o.danger == true, theme = page.theme,
        opaque = true, onResult = function(ok) if ok then act(page, "contractLeave", { id = c.id }) end end })
end
function P.onGo(page, btn) act(page, "contractGo", { id = btn.internal }) end

-- the action of a row: a button while the balance covers the stake, else how many points are missing (no button)
local function action(page, key, title, onClick, stake, bal, pending, style)
    if bal < stake then return nil, getText("IGUI_MQ_UI_PointsShort", D.num(stake - bal)) end
    local btn = page.pool:button(key, page.UI, page.theme, title, page, onClick, style)
    btn:setEnabled(not pending)
    return btn, nil
end

local function actW(btn, short) return btn ~= nil and btn.width or (short ~= nil and D.textW(short, nil) or 0) end

-- places a row's action with the text line at y (a button 2 px higher); returns its bottom
local function putAct(b, ax, y, btn, short)
    if btn ~= nil then
        btn:setX(ax)
        btn:setY(y - 2)
        return y - 2 + btn.height
    end
    if short ~= nil then b:text(ax, y, short, "textMuted", nil) end
    return y + D.fontH(nil)
end

-- one entry of a list box: a title line with the action at its right (under the entry when the action takes more
-- than half the width: narrow window, big font), then wrapped lines { text, token }. Returns the y below
local function entry(b, x, y, w, title, lines, btn, short)
    local iw, lh = w - 16, D.fontH(nil)
    local aw = actW(btn, short)
    local below = aw > iw * 0.5
    local top = y + 6
    b:fitText(x + 8, top, title, below and iw or iw - aw - 12, "text", nil)
    local ny = top + lh + 4
    if not below and aw > 0 then ny = math.max(ny, putAct(b, x + w - 8 - aw, top, btn, short) + 4) end
    for _, l in ipairs(lines) do ny = b:para(x + 8, ny, l[1], iw, l[2], nil) end
    if below and aw > 0 then ny = putAct(b, x + 8, ny + 2, btn, short) + 2 end
    return ny + 4
end

-- the squads gathering that I can join: size and Join (stake) on the first line; leader, time left to gather, when it
-- starts or is called off; the time limit, the per-member target and the kills I need for a bonus (P.payout().need,
-- the server's Contracts.finish test)
local function openList(b, page, x, y, w, ct, can, bal, pending)
    y = b:section(x, y, x + w, getText("IGUI_MQ_Contract_OpenHead"), nil)
    local open = type(ct.open) == "table" and ct.open or {}
    if #open == 0 then return b:para(x, y, getText("IGUI_MQ_Contract_OpenNone"), w, "textMuted", nil) + GAP end
    local L = b:list(x, y, w)
    for i, o in ipairs(open) do
        if i > 1 then b:listSep(L, y) end
        local btn, short
        if can and (tonumber(o.size) or 0) < (tonumber(ct.maxSize) or 0) then
            btn, short = action(page, "join:" .. o.id, getText("IGUI_MQ_Contract_JoinFor", D.num(o.stake)), P.onJoin, o.stake,
                bal, pending, nil)
            if btn ~= nil then btn.open = o end
        end
        y = entry(b, x, y, w, getText("IGUI_MQ_Contract_Size", P.name(o.tpl), tostring(o.size), tostring(ct.maxSize or 0)), {
            { getText("IGUI_MQ_Contract_OpenLine1", P.who(o.leader), D.duration(D.left(o.openUntil)), tostring(ct.maxSize or 0),
                tostring(ct.minSize or 2)), "textMuted" },
            { getText("IGUI_MQ_Contract_OpenLine2", getText("IGUI_MQ_UI_Minutes", tostring(o.limitMin or 0)),
                D.num(o.perMember or 0), D.num(P.payout(o).need)), "text" },
        }, btn, short)
    end
    return b:listEnd(L, y) + GAP
end

-- the templates as a table: contract | time limit | per-member target | stake | Start...; when the columns leave the
-- names under 80 px, each template is an entry instead (name and action, the three values on one wrapped line)
local function startTable(b, page, x, y, w, ct, can, bal, pending)
    local rows = {}
    local hName, hLim, hGoal, hStake = getText("IGUI_MQ_Contract_Col"), getText("IGUI_MQ_Contract_ColLimit"),
        getText("IGUI_MQ_Contract_ColGoal"), getText("IGUI_MQ_Contract_ColStake")
    local nameW, limW, goalW, stakeW, aw = D.textW(hName, nil), D.textW(hLim, nil), D.textW(hGoal, nil), D.textW(hStake, nil), 0
    for _, t in ipairs(type(ct.tpls) == "table" and ct.tpls or {}) do
        local r = { name = P.name(t.id), lim = getText("IGUI_MQ_UI_Minutes", tostring(t.limitMin or 0)),
            goal = getText("IGUI_MQ_Contract_KillsN", D.num(t.perMember or 0)), stake = getText("IGUI_MQ_UI_PointsN", D.num(t.stake or 0)) }
        if can then
            r.btn, r.short = action(page, "start:" .. t.id, getText("IGUI_MQ_Contract_Start"), P.onStart, t.stake, bal, pending, nil)
            if r.btn ~= nil then r.btn.tpl = t end
        end
        r.aw = actW(r.btn, r.short)
        nameW, limW = math.max(nameW, D.textW(r.name, nil)), math.max(limW, D.textW(r.lim, nil))
        goalW, stakeW, aw = math.max(goalW, D.textW(r.goal, nil)), math.max(stakeW, D.textW(r.stake, nil)), math.max(aw, r.aw)
        rows[#rows + 1] = r
    end
    if #rows == 0 then return y end
    y = b:section(x, y, x + w, getText("IGUI_MQ_Contract_StartHead"), nil)
    local lh = D.fontH(nil)
    local sx = x + w - 8 - aw - (aw > 0 and 12 or 0) - stakeW
    local gx = sx - 12 - goalW
    local lx = gx - 12 - limW
    local L = b:list(x, y, w)
    if lx - 12 - (x + 8) < math.min(nameW, 80) then
        local dot = getText("IGUI_MQ_Contract_Dot")
        for i, r in ipairs(rows) do
            if i > 1 then b:listSep(L, y) end
            y = entry(b, x, y, w, r.name, { { r.lim .. dot .. r.goal .. dot .. r.stake, "textMuted" } }, r.btn, r.short)
        end
        return b:listEnd(L, y) + GAP
    end
    b:listHead(L, lh + 8)
    b:fitText(x + 8, y + 4, hName, lx - 12 - (x + 8), "text", nil)
    b:text(lx, y + 4, hLim, "text", nil)
    b:text(gx, y + 4, hGoal, "text", nil)
    b:text(sx, y + 4, hStake, "text", nil)
    y = y + lh + 8
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        local ty = y + 6
        b:fitText(x + 8, ty, r.name, lx - 12 - (x + 8), "text", nil)
        b:text(lx, ty, r.lim, "text", nil)
        b:text(gx, ty, r.goal, "text", nil)
        b:text(sx, ty, r.stake, D.EXTRA.gold, nil)
        y = math.max(ty + lh, putAct(b, x + w - 8 - r.aw, ty, r.btn, r.short)) + 6
    end
    return b:listEnd(L, y) + GAP
end

-- ===== no contract of mine: the rules, the squads gathering, then the templates to start one =====
local function none(b, page, x, y, w, s, ct)
    if ct.on ~= true then return b:para(x, y, D.codeText("CONTRACT_OFF"), w, "textMuted", nil) + GAP end
    -- the real rule: met gives back returnPct % of the stake, not all of it (impl-plan 2026-12-12 item 1)
    y = b:para(x, y, getText("IGUI_MQ_Contract_Rule", tostring(ct.returnPct or 0)), w, "textMuted", nil)
    y = b:para(x, y, getText("IGUI_MQ_Contract_Rule_Kills"), w, "textMuted", nil) + 6
    local bal, pending = C.balance(s), C.isPending(page.spendRid)
    local can = (tonumber(ct.today) or 0) < (tonumber(ct.perDay) or 0)
    if not can then y = b:para(x, y, getText("IGUI_MQ_Contract_DayUsed", tostring(ct.perDay or 0)), w, "warning", nil) + 4 end
    y = openList(b, page, x, y, w, ct, can, bal, pending)
    return startTable(b, page, x, y, w, ct, can, bal, pending)
end

-- "Kate (leader), You, Bob" (gathering)
local function memberText(c)
    local parts = {}
    for _, m in ipairs(type(c.members) == "table" and c.members or {}) do
        local n = P.who(m)
        parts[#parts + 1] = m.lead and getText("IGUI_MQ_Contract_Leader", n) or n
    end
    return table.concat(parts, getText("IGUI_MQ_UI_ListSep"))
end

-- ===== my gathering contract =====
local function gathering(b, page, x, y, w, ct, c)
    local L = b:list(x, y, w)
    local iw = w - 16
    local top = y + 6
    local right = b:textRight(x + w - 8, top, getText("IGUI_MQ_Contract_StartsIn", D.duration(D.left(c.openUntil))), "textMuted", nil)
    b:fitText(x + 8, top, getText("IGUI_MQ_Contract_Size", P.name(c.tpl), tostring(c.size), tostring(ct.maxSize or 0)),
        iw - right - 8, "text", nil)
    y = top + D.fontH(nil) + 4
    y = b:para(x + 8, y, getText("IGUI_MQ_Contract_MembersStaked", memberText(c), D.num(c.stake)), iw, "textMuted", nil)
    y = b:para(x + 8, y, getText("IGUI_MQ_Contract_TargetNow", tostring(c.size),
        getText("IGUI_MQ_Contract_Goal_" .. c.tpl, tostring(c.limitMin), D.num((tonumber(c.perMember) or 0) * (tonumber(c.size) or 0)))),
        iw, "textMuted", nil)
    local btns = {}
    if c.lead then
        if (tonumber(c.size) or 0) >= (tonumber(ct.minSize) or 2) then
            local go = page.pool:button("go", page.UI, page.theme, getText("IGUI_MQ_Contract_GoNow"), page, P.onGo)
            go.internal = c.id
            btns[#btns + 1] = go
        else
            y = b:para(x + 8, y, getText("IGUI_MQ_Contract_NeedMore", tostring(ct.minSize or 2)), iw, "warning", nil)
        end
    end
    local leave = c.lead and page.pool:button("disband", page.UI, page.theme, getText("IGUI_MQ_Contract_Disband"), page, P.onLeave)
        or page.pool:button("leave", page.UI, page.theme, getText("IGUI_MQ_Contract_Leave", D.num(c.stake)), page, P.onLeave)
    leave.mine = c
    btns[#btns + 1] = leave
    for _, bt in ipairs(btns) do bt:setEnabled(not C.isPending(page.actRid)) end
    y = D.placeRow(btns, x + 8, y + 6, x + w - 8) + 8
    y = b:listEnd(L, y)
    y = b:para(x, y + 6, getText("IGUI_MQ_Contract_OpenNote"), w, "textMuted", nil)
    return b:para(x, y, getText("IGUI_MQ_Contract_Rule_Kills"), w, "textMuted", nil) + GAP
end

-- a label, a 6 px progress bar and its numbers after it (under it when the bar would be shorter than 80 px: narrow
-- window, big font); returns the y below
local function barRow(b, x, y, w, label, labW, ratio, token, s, sToken)
    local lh = D.fontH(nil)
    b:text(x, y, label, "textMuted", nil)
    local bx = x + labW + 8
    local by = y + math.floor((lh - 6) / 2)
    local bw = x + w - bx - 12 - D.textW(s, nil)
    if bw >= 80 then
        b:bar(bx, by, bw, 6, ratio, token)
        b:textRight(x + w, y, s, sToken, nil)
        return y + lh + 6
    end
    b:bar(bx, by, x + w - bx, 6, ratio, token)
    return b:para(bx, y + lh + 2, s, x + w - bx, sToken, nil) + 4
end

-- ===== my running contract: the squad's kills, mine against the bonus threshold, every member, what it pays =====
local function running(b, x, y, w, c)
    local y0 = y
    local L = b:list(x, y, w)
    local iw, lh = w - 16, D.fontH(nil)
    local top = y + 6
    local right = b:textRight(x + w - 8, top, getText("IGUI_MQ_UI_Left", D.duration(D.left(c.endsAt))), D.EXTRA.gold, nil)
    b:fitText(x + 8, top, getText("IGUI_MQ_Contract_SizeRun", P.name(c.tpl), tostring(c.size)), iw - right - 8, "text", nil)
    y = top + lh + 6
    local members = type(c.members) == "table" and c.members or {}
    local mineK = 0
    for _, m in ipairs(members) do
        if m.me then mineK = tonumber(m.k) or 0 end
    end
    local pay, target = P.payout(c), tonumber(c.target) or 0
    local hTeam, hYou = getText("IGUI_MQ_Contract_ColTeam"), getText("IGUI_MQ_Contract_You")
    local labW = math.max(D.textW(hTeam, nil), D.textW(hYou, nil))
    y = barRow(b, x + 8, y, iw, hTeam, labW, target > 0 and (tonumber(c.prog) or 0) / target or 0, "accent",
        getText("IGUI_MQ_Contract_Kills", D.num(c.prog or 0), D.num(target)), "text")
    local ok = mineK >= pay.need
    y = barRow(b, x + 8, y, iw, hYou, labW, pay.need > 0 and mineK / pay.need or 1, ok and D.EXTRA.success or "warning",
        ok and getText("IGUI_MQ_Contract_MineOk", D.num(mineK), D.num(pay.need))
        or getText("IGUI_MQ_Contract_MineNeed", D.num(mineK), D.num(pay.need), D.num(pay.need - mineK)),
        ok and D.EXTRA.success or "text") + 2
    local M = b:list(x + 8, y, iw)
    b:listHead(M, lh + 8)
    b:text(x + 16, y + 4, getText("IGUI_MQ_Contract_ColMember"), "text", nil)
    b:textRight(x + w - 16, y + 4, getText("IGUI_MQ_Contract_ColKills"), "text", nil)
    y = y + lh + 8
    for i, m in ipairs(members) do
        if i > 1 then b:listSep(M, y) end
        local kw = b:textRight(x + w - 16, y + 4, D.num(m.k or 0), "text", nil)
        b:fitText(x + 16, y + 4, m.lead and getText("IGUI_MQ_Contract_Leader", P.who(m)) or P.who(m), iw - 16 - kw - 12, "text", nil)
        y = y + lh + 8
    end
    y = b:listEnd(M, y) + 6
    y = b:para(x + 8, y, getText("IGUI_MQ_Contract_RunRule", D.num(pay.back), D.num(pay.need), D.num(pay.bonus)), iw,
        "textMuted", nil) + 4
    y = b:listEnd(L, y)
    b:border(x, y0, w, y - y0, "accent", "rect")
    return b:para(x, y + 6, getText("IGUI_MQ_Contract_Rule_Kills"), w, "textMuted", nil) + GAP
end

-- an optional check / cross icon, then wrapped text; returns the y below
local function marked(b, x, y, icon, s, token, maxW)
    if icon ~= nil then
        b:icon(x, y, 14, icon, token, icon == "close" and "x" or "v")
        x, maxW = x + 20, maxW - 20
    end
    return b:para(x, y, s, maxW, token, nil)
end

-- what a recent contract did for the squad and for me. Records from before 2026-12-12 have no need: the old wording
-- (what came back, or how far the squad got)
local function recentRow(e)
    local r = { time = D.dateTime(tonumber(e.at) or 0), name = getText("IGUI_MQ_Contract_SizeRun", P.name(e.tpl), tostring(e.size)) }
    if e.won then
        r.team, r.teamTok, r.teamIcon = getText("IGUI_MQ_Contract_ResHit"), D.EXTRA.success, "check"
    else
        r.team, r.teamTok, r.teamIcon = getText("IGUI_MQ_Contract_ResLost"), "textMuted", "close"
    end
    local back, bonus = D.num(e.back or 0), tonumber(e.bonus) or 0
    if e.need ~= nil and e.won and e.full then
        r.you, r.youTok, r.youIcon = getText("IGUI_MQ_Contract_MineFull", back, D.num(bonus)), D.EXTRA.success, "check"
    elseif e.need ~= nil and e.won then
        r.you, r.youTok = getText("IGUI_MQ_Contract_MineShort", back), "warning"
    elseif e.need ~= nil then
        r.you, r.youTok = getText("IGUI_MQ_Contract_MineLost", D.num(e.stake or 0)), "textMuted"
    elseif e.won then
        r.you = bonus > 0 and getText("IGUI_MQ_Contract_ResBonus", back, D.num(bonus)) or getText("IGUI_MQ_Contract_ResBack", back)
        r.youTok = "textMuted"
    else
        r.you, r.youTok = getText("IGUI_MQ_UI_Progress", D.num(e.prog or 0), D.num(e.target or 0)), "textMuted"
    end
    return r
end

-- ===== recent contracts (records.contracts): time | contract | squad | me; when the name column would be under
-- 60 px, the squad and me go under the name =====
local function recent(page, b, x, y, w)
    y = b:section(x, y, x + w, getText("IGUI_MQ_Contract_Recent"), nil)
    local wy, ry = D.recordsWait(page, b, x, y, w)
    if wy then return wy end
    y = ry
    local list = type(C.records.contracts) == "table" and C.records.contracts or {}
    local L = b:list(x, y, w)
    if #list == 0 then
        return b:listEnd(L, b:para(x + 8, y + 6, getText("IGUI_MQ_Contract_RecentNone"), w - 16, "textMuted", nil) + 4) + GAP
    end
    local hTime, hName = getText("IGUI_MQ_UI_ColTime"), getText("IGUI_MQ_Contract_Col")
    local hTeam, hYou = getText("IGUI_MQ_Contract_ColTeam"), getText("IGUI_MQ_Contract_You")
    local rows, timeW, teamW, youW = {}, D.textW(hTime, nil), D.textW(hTeam, nil), D.textW(hYou, nil)
    for _, e in ipairs(list) do
        if type(e) == "table" then
            local r = recentRow(e)
            timeW, teamW = math.max(timeW, D.textW(r.time, nil)), math.max(teamW, 20 + D.textW(r.team, nil))
            youW = math.max(youW, (r.youIcon and 20 or 0) + D.textW(r.you, nil))
            rows[#rows + 1] = r
        end
    end
    local lh = D.fontH(nil)
    local nameX = x + 8 + timeW + 12
    local youX = x + w - 8 - youW
    local teamX = youX - 12 - teamW
    local nameW = teamX - 12 - nameX
    local wide = nameW >= 60
    if wide then
        b:listHead(L, lh + 8)
        b:text(x + 8, y + 4, hTime, "text", nil)
        b:fitText(nameX, y + 4, hName, nameW, "text", nil)
        b:text(teamX, y + 4, hTeam, "text", nil)
        b:text(youX, y + 4, hYou, "text", nil)
        y = y + lh + 8
    end
    for i, r in ipairs(rows) do
        if i > 1 then b:listSep(L, y) end
        local ty = y + 6
        b:text(x + 8, ty, r.time, "textMuted", nil)
        if wide then
            b:fitText(nameX, ty, r.name, nameW, "text", nil)
            marked(b, teamX, ty, r.teamIcon, r.team, r.teamTok, teamW)
            y = marked(b, youX, ty, r.youIcon, r.you, r.youTok, youW) + 4
        else
            local rw = x + w - 8 - nameX
            local ny = b:para(nameX, ty, r.name, rw, "text", nil)
            ny = marked(b, nameX, ny, r.teamIcon, r.team, r.teamTok, rw)
            y = marked(b, nameX, ny, r.youIcon, r.you, r.youTok, rw) + 4
        end
    end
    return b:listEnd(L, y) + GAP
end

-- a contract of mine that ended while the page is open: ask once for the records that list it
local function refresh(ct)
    local id = ct ~= nil and type(ct.mine) == "table" and ct.mine.id or nil
    if P.mineId ~= nil and id == nil then C.requestRecords(true) end
    P.mineId = id
end

function P.layout(page)
    page.pool:begin()
    local b = D.begin(page.canvas)
    local w = D.contentW(page) - 2 * PAD
    local x, y = PAD, PAD
    local s = C.state
    local ct = part(s)
    local mine = ct ~= nil and type(ct.mine) == "table" and ct.mine or nil
    local chips = nil
    if mine ~= nil and mine.state == "active" then
        chips = { { getText("IGUI_MQ_Contract_Running"), "textMuted" } }
    elseif mine ~= nil then
        chips = { { getText("IGUI_MQ_Contract_Gathering"), "warning" } }
    elseif ct ~= nil and ct.on == true then
        chips = { { getText("IGUI_MQ_Contract_TodayLeft", tostring(math.max(0, (tonumber(ct.perDay) or 0) - (tonumber(ct.today) or 0)))),
            "textMuted" } }
    end
    y = b:header(x, y, x + w, getText("IGUI_MQ_UI_NavContracts"), chips)
    if s == nil or ct == nil then
        y = D.waiting(page, b, x, y, w)
        D.finish(page, y)
        return
    end
    refresh(ct)
    if mine == nil then
        y = none(b, page, x, y, w, s, ct)
    elseif mine.state == "active" then
        y = running(b, x, y, w, mine)
    else
        y = gathering(b, page, x, y, w, ct, mine)
    end
    y = recent(page, b, x, y, w)
    D.finish(page, y)
end

-- ===== the result and refund toasts (Entry.toastText) =====
-- returns title, message, border
function P.toastText(t)
    local name = P.name(t.tpl)
    if t.ev == "won" then
        local body = t.full and getText("IGUI_MQ_Contract_ToastWonBody", tostring(t.size or 0), tostring(t.mins or 0),
            D.num(t.target or 0), D.num(t.back or 0), D.num(t.bonus or 0))
            or getText("IGUI_MQ_Contract_ToastWonShort", D.num(t.mine or 0), D.num(t.need or 0), D.num(t.back or 0))
        return getText("IGUI_MQ_Contract_ToastWon", name), body, D.EXTRA.success
    elseif t.ev == "lost" then
        return getText("IGUI_MQ_Contract_ToastLost", name),
            getText("IGUI_MQ_Contract_ToastLostBody", D.num(t.prog or 0), D.num(t.target or 0), D.num(t.stake or 0)), D.EXTRA.horde
    elseif t.ev == "refund" then
        local why = t.why == "leader" and "IGUI_MQ_Contract_ToastRefund_leader" or "IGUI_MQ_Contract_ToastRefund_small"
        return getText("IGUI_MQ_Contract_ToastRefund", name), getText(why, D.num(t.pts or 0)), D.EXTRA.gold
    end
    return nil
end

P.spec = {
    id = "contracts", label = "IGUI_MQ_UI_NavContracts", icon = "users", group = "quests", order = 27, ticking = true,
    shown = function() return MinidoracatQuest.PageContracts.shown() end,
    build = function(page) D.scrollPage(page) end,
    layout = function(page) MinidoracatQuest.PageContracts.layout(page) end,
    onShow = function() MinidoracatQuest.Client.requestRecords(true) end,
}
W.register(P.spec)
