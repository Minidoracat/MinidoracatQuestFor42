-- AdminUI: drive every admin tab through a fake UI framework and check the ops and fields that are sent
-- (ARCHITECTURE.md 6.2). Layout and handler errors surface here instead of in game. The fakes below only model
-- what the admin files call; they are installed for this file and removed at the end.
return function(T)
    local saved = { ISUIElement = ISUIElement, ISPanel = ISPanel, getTextManager = getTextManager, UIFont = UIFont }

    -- ===== fake engine elements =====
    local Base = {}
    Base.__index = Base
    function Base:initialise() end
    function Base:setX(x) self.x = x end
    function Base:setY(y) self.y = y end
    function Base:getX() return self.x end
    function Base:getY() return self.y end
    function Base:setWidth(w) self.width = w end
    function Base:setHeight(h) self.height = h end
    function Base:getWidth() return self.width end
    function Base:getHeight() return self.height end
    function Base:setVisible(v) self.visible = v end
    function Base:isVisible() return self.visible ~= false end
    function Base:addChild(c) self.children = self.children or {}; self.children[#self.children + 1] = c; c.parent = self end
    function Base:removeChild(c)
        for i, item in ipairs(self.children) do if item == c then table.remove(self.children, i); return end end
    end
    function Base:setYScroll(y) self.yscroll = y end
    function Base:getYScroll() return self.yscroll or 0 end
    function Base:setTooltip(s) self.tooltip = s end
    function Base:setEnabled(b) self.enabled = b end
    function Base:isEnabled() return self.enabled ~= false end
    function Base:setWantMouseEvents(b) self.wantMouse = b end
    local function class(parent)
        local cls = setmetatable({}, { __index = parent })
        cls.__index = cls
        function cls:derive() return class(self) end
        function cls:new(x, y, w, h) return setmetatable({ x = x, y = y, width = w, height = h }, self) end
        return cls
    end
    ISUIElement, ISPanel = class(Base), class(Base)
    UIFont = { Small = "Small", Medium = "Medium" }
    getTextManager = function()
        return { MeasureStringX = function(_, _, s) return #tostring(s) * 7 end, getFontHeight = function() return 14 end }
    end

    -- ===== fake framework =====
    local function widget(extra)
        local W = setmetatable(extra or {}, { __index = Base })
        W.__index = W
        return function(opts)
            return setmetatable({ opts = opts, x = opts.x or 0, y = opts.y or 0, width = opts.width or 80, height = opts.height or 20 }, W)
        end
    end
    -- ISButton.new keeps target and onclick on the button itself and onMouseUp/forceClick call
    -- self.onclick(self.target, self): a consumer field named target replaces what a click is sent to
    local button = widget({ setTitle = function(self, s) self.opts.title = s end,
        fitWidth = function(self) self.width = #tostring(self.opts.title) * 7 + 20 end,
        setActive = function(self, b) self.active = b end, setStyle = function(self, s) self.style = s end })
    local dialogs = {}
    local UI = {
        CAPABILITIES = { textFieldInvalid = true, datePicker = false },
        Text = { fit = function(s) return s end, wrap = function(s) return { s } end },
        Button = { new = function(opts)
            local b = button(opts)
            b.target, b.onclick = opts.target, opts.onClick
            return b
        end },
        Checkbox = { new = widget({ setLabel = function() end, setChecked = function(self, b) self.opts.checked = b end,
            getChecked = function(self) return self.opts.checked == true end }) },
        TextField = { new = widget({ getText = function(self) return self.text or "" end, setText = function(self, s) self.text = s end,
            setInvalid = function(self, b, m) self.invalid = b and (m or true) or nil end }) },
        Dropdown = { new = widget({ setOptions = function(self, o) self.opts.options = o end,
            setSelected = function(self, id) self.selected = id end, getSelected = function(self) return self.selected end }),
            close = function() end },
        Tabs = { new = widget({ getWidth = function() return 400 end, setSelected = function() end }) },
        -- the framework ScrollPanel: Draw.reveal finds it by _scrollPanel up the parents
        ScrollPanel = { new = widget({ contentWidth = function(self) return self.width - 12 end, _scrollPanel = true,
            scrollTo = function(self, el) self.scrolledTo = el end }) },
        Dialog = {
            show = function(opts) dialogs[#dialogs + 1] = opts; return opts end,
            close = function(d, ok) d.closed = true; d.onResult(ok) end,
        },
    }
    -- every token reads white; .token tells which one a label was given
    local colors = setmetatable({}, { __index = function(_, k) return { r = 1, g = 1, b = 1, a = 1, token = k } end })

    local Q = T.bootClient({})
    local A, AM, C = Q.Admin, Q.AdminModel, Q.Catalog
    local now = getTimestampMs()
    local tid = C.daily[1].tid
    local sent = {}
    local function last(op)
        for i = #sent, 1, -1 do if sent[i].op == op then return sent[i] end end
        return nil
    end
    local exWarn = "over_cap"
    local balanceReply = { rows = { { tid = tid, given = 10, done = 2, rate = 0.2, medianMin = 55,
        suggest = { kind = "hard", path = "daily.pool." .. tid .. ".target", value = { 2, 3 } } },
        { tid = C.daily[2].tid, given = 3, done = 0, rate = 0 } } }
    local firsts, noTitles   -- season.review: none from an older server
    local replies = {
        ["cfg.get"] = function() return { overrides = {}, history = { { id = 3, at = now, actor = "boss", summary = "x", n = 2 } }, rev = 3,
            file = { ok = false, at = now, source = "file", why = "target", path = "daily.pool.d_kill.target" },
            dir = "MinidoracatQuest/servertest/" } end,
        ["cfg.preview"] = function(args)
            local rows = {}
            for i, c in ipairs(Q.Util.decode(args.changes)) do rows[i] = { path = c.path, before = 1, after = c.value } end
            return { rows = rows }
        end,
        ["cfg.apply"] = function() return { historyId = 4, rev = 4 } end,
        ["diff.preview"] = function(args) return { changes = { { op = "set", path = "difficulty.preset", value = args.preset } },
            rows = { { path = "achievements.zombie_kills.tiers", before = { 100, 1000 }, after = { 160, 1600 } } },
            estimate = { { key = "IGUI_MQ_Est_Tier3", easy = 3000, normal = 5000, hard = 8000 },
                { key = "IGUI_MQ_Est_Reached", easy = 9, normal = 5, hard = 3 } } } end,
        ["season.review"] = function() return { state = "review", no = 3, frozenNo = 2, startMs = now, endMs = now + 86400000 * 28, lengthDays = 28,
            frozenAt = now, rows = { { rank = 1, user = "OldJoe", pts = 1530, anomalies = 0, excluded = false },
                { rank = 3, user = "Ricky", pts = 1120, anomalies = 2, excluded = true, reason = "dupe", boards = { "kills" } } },
            firsts = firsts, noTitles = noTitles } end,
        ["season.preview"] = function(args) return { endMs = now + args.days * 86400000, nextStartMs = now + args.days * 86400000 } end,
        ["season.apply"] = function(args) return { endMs = now + args.days * 86400000 } end,
        ["ex.status"] = function() return { enabled = true, rate = 1, perDay = 100, min = 10, todayCoins = 2140, estimate = 4800,
            ecAvailable = true, ecCap = 3000, ecUsed = 2140, ecEnabled = true, warn = exWarn,
            events = { { id = 1, name = "Halloween", theme = "combat", mult = 2, startMs = now, endMs = now + 86400000 } } } end,
        ["anom.list"] = function() return { rows = { { at = now, user = "Ricky", stat = "zombie.kills", n = 340, ceil = 120 } } } end,
        ["acct.view"] = function(args) return { user = args.user, points = { season = 1, total = 2, balance = 3 }, achvCount = 5,
            anomalies = 2, achv = { zombie_kills = 3 } } end,
        -- a server before swaps: no swaps, no minGiven (the page assumes 10); the second row has too few samples
        ["balance.report"] = function() return balanceReply end,
        ["towns.here"] = function() return { x = 10500, y = 9800, z = 0 } end,
    }
    Q.Client.send = function(cmd, args, cb)
        T.check(cmd == "admin", "admin page only sends the admin command")
        sent[#sent + 1] = args
        local res = replies[args.op] and replies[args.op](args) or {}
        res.ok, res.op = res.ok ~= false, args.op
        cb(res)
        return "req"
    end

    local parent = ISPanel:new(0, 0, 640, 480)
    A.show({ UI = UI, theme = { colors = colors }, parent = parent, x = 0, y = 0, width = 640, height = 480 })
    local P = A.instance
    T.check(P ~= nil and last("cfg.get") ~= nil and P.S.overrides ~= nil, "showing the admin page loads cfg.get")
    local function pool(id) return P.pages[id].flow.pool end
    -- every list box a layout opens is closed again (design r11): A.paintLists skips an open one, so it shows no box
    local Flow = getmetatable(P.pages[P.current].flow)
    local finish, unclosed = Flow.finish, {}
    function Flow.finish(self)
        local open = self.L and self.L.key
        for _, L in ipairs(self.lists) do open = open or (L.h == nil and L.key) end
        if open then unclosed[#unclosed + 1] = tostring(P.current) .. ":" .. tostring(open) end
        return finish(self)
    end
    -- a press goes through the button's own onclick(target, button), the way the engine sends a click
    local function click(b) b.onclick(b.target, b) end
    local function press(id, key) local b = pool(id)[key]; T.check(b ~= nil and b:isVisible(), "button shown: " .. id .. "/" .. key); click(b) end
    local function barPress(key) local b = P.barFlow.pool[key]; T.check(b ~= nil and b:isVisible(), "bar button shown: " .. key); click(b) end
    local function answer(ok, text) local d = dialogs[#dialogs]; dialogs[#dialogs] = nil; d.onResult(ok, text) end

    T.section("admin ui: every tab lays out and loads its data")
    T.check(P.current == "basic" and last("season.review") ~= nil and last("ex.status") ~= nil,
        "the admin page opens on Basic, which loads the season and the exchange status")
    local loads = { quests = "ex.status", season = "season.review", exchange = "ex.status", players = "anom.list", balance = "balance.report" }
    for _, id in ipairs(A.TABS) do
        A.select(P, id)
        if loads[id] then T.check(last(loads[id]) ~= nil, "tab " .. id .. " sends " .. loads[id]) end
    end
    T.check(not T.printed("admin layout"), "no tab raised during layout")
    -- a number field without its own width fits its largest value with the error mark shown (A.FIELD_CHROME), the
    -- rule the hordes tab used: "10,000" + 20 cut the marked text on Basic
    T.check(pool("basic")["f:rewards.top1"].width == math.max(60, A.textW(AM.num(AM.RANGE.pts[2])) + A.FIELD_CHROME),
        "a number field's default width is its largest value plus the error mark")

    T.section("admin ui: rules.achvNoRank sits on the season tab (issue #8)")
    do
        A.select(P, "season")
        local box = pool("season")["f:rules.achvNoRank"]
        T.check(box ~= nil and box:isVisible() and box:getChecked() == false and pool("season")["l:rules.achvNoRank"] ~= nil
            and pool("season")["nrn"] ~= nil, "the switch, its label and its note; off")
        T.check(pool("basic")["f:rules.achvNoRank"] == nil and pool("achv")["f:rules.achvNoRank"] == nil, "on that tab only")
        box:setChecked(true)
        A.onPreview(P)
        local pv = last("cfg.preview")
        local ch = pv and Q.Util.decode(pv.changes) or {}
        T.check(#ch == 1 and ch[1].op == "set" and ch[1].path == "rules.achvNoRank" and ch[1].value == true, "ticked: the preview sends that one change")
        A.discard(P)
    end

    T.section("admin ui: a status message that wraps grows the bar")
    local sp = P.pages[P.current].sp
    local barH, viewH = P.bar:getHeight(), sp:getHeight()
    UI.Text.wrap = function(s) return { s, s } end
    A.say(P, "two lines", "text")
    local grew = P.bar:getHeight() - barH
    T.check(grew > 0 and sp:getHeight() == viewH - grew and P.bar:getY() + P.bar:getHeight() == P.root:getHeight(),
        "two lines: the bar grows by the second line, the page view gives up the same room (quest-ui-de-1026w)")
    UI.Text.wrap = function(s) return { s } end
    A.say(P, "one line", "text")
    T.check(P.bar:getHeight() == barH and sp:getHeight() == viewH, "one line again: the bar and the page view are back")

    T.section("admin ui: batch on the category shown -> preview -> apply")
    A.select(P, "achv")
    local cat = pool("achv")["cat"]
    cat.handler(P, "combat", cat)
    local combat = {}
    for _, a in ipairs(C.achievements) do if a.cat == "combat" then combat[#combat + 1] = a.id end end
    T.check(P.barFlow.pool["preview"].style == "normal" and pool("achv")["c1"] == nil,
        "nothing to preview: the bar button is not the gold one; rows have no select switches")
    press("achv", "b:m2")
    T.check(AM.draftCount(P.S.draft) == #combat and P.barFlow.pool["preview"].style == "primary",
        "x1.25 drafts every achievement of the category (" .. #combat .. "), the preview button turns primary")
    T.check(pool("achv")["r1"].cells[1].text == "IGUI_MQ_Admin_Changed", "a changed row says so in its name, not only in gold")
    A.onPreview(P)
    local pv = last("cfg.preview")
    local changes = pv and Q.Util.decode(pv.changes)
    T.check(changes and changes[1].path == "achievements." .. combat[1] .. ".tiers" and P.confirm ~= nil, "preview sent, confirm view shown")
    T.check(pool("achv")["cf:r1"] ~= nil and pool("achv")["cf:r1"].cells[2].strike == true, "old value struck through")
    local bar = P.barFlow.pool
    T.check(bar["apply"]:isVisible() and bar["apply"].style == "primary" and bar["apply"]:isEnabled()
        and bar["cancel"]:isVisible() and bar["cancel"].style == "normal" and not bar["preview"]:isVisible()
        and not bar["reload"]:isVisible() and pool("achv")["cf:apply"] == nil,
        "the confirm view's Apply (primary) and Cancel (normal) sit in the bar instead of preview and reload")
    T.check(pool("achv")["cf:n"].y < pool("achv")["cf:r1"].y, "the note comes before the diff rows")
    barPress("apply")
    T.check(bar["preview"]:isVisible() and not bar["apply"]:isVisible(), "after apply the bar is back to preview and reload")
    local ap = last("cfg.apply")
    T.check(ap ~= nil and ap.changes == pv.changes and ap.summary == "IGUI_MQ_Admin_SumScale", "cfg.apply sends the previewed changes and a summary")
    T.check(P.confirm == nil and AM.draftCount(P.S.draft) == 0, "draft cleared after apply")

    T.section("admin ui: tier editor and new achievement")
    A.AchvPage.onEdit(P, { achId = "zombie_kills" })
    local apg = P.pages.achv
    T.check(#apg.rows == 5 and pool("achv")["e:t1"]:getText() == tostring(apg.rows[1].tier), "editor filled from the achievement")
    press("achv", "e:add")
    T.check(#apg.rows == 6 and pool("achv")["e:t6"]:getText() ~= "", "add tier fills the default")
    -- a bad row: the bar names the topmost wrong field and the page scrolls to it, like a bad form field
    local keepT2, keepP4 = pool("achv")["e:t2"]:getText(), pool("achv")["e:p4"]:getText()
    pool("achv")["e:t2"]:setText("abc")
    pool("achv")["e:p4"]:setText("-1")
    apg.sp.scrolledTo = nil
    press("achv", "e:save")
    T.check(apg.edit == "zombie_kills" and P.msg == "IGUI_MQ_Admin_FixErrorsWhy" and P.msgToken == "errorText"
        and apg.sp.scrolledTo == pool("achv")["e:t2"] and pool("achv")["e:t2"].invalid == "IGUI_MQ_Admin_ErrNumber"
        and pool("achv")["e:p4"].invalid ~= nil, "the tier editor with two bad rows: the bar names the top one and the page scrolls to it")
    pool("achv")["e:t2"]:setText(keepT2)
    pool("achv")["e:p4"]:setText(keepP4)
    pool("achv")["e:n6"]:setText("Undying")
    local onBox = pool("achv")["e:on"]
    onBox.handler(P, false, onBox)
    press("achv", "e:save")
    local tiers = AM.get(P.S, "achievements.zombie_kills.tiers")
    local titles = AM.get(P.S, "achievements.zombie_kills.titles")
    T.check(#tiers == 6 and titles[6] == "Undying" and apg.edit == nil, "editor result is in the draft")
    T.check(AM.get(P.S, "achievements.zombie_kills.enabled") == false, "the editor's switch turns the achievement off in the draft")
    A.onDiscard(P)
    T.check(#dialogs == 1 and dialogs[1].danger and dialogs[1].confirmText == "IGUI_MQ_Admin_Discard" and AM.draftCount(P.S.draft) > 0,
        "Discard changes asks first and names the action")
    answer(false)
    T.check(AM.draftCount(P.S.draft) > 0, "cancelling keeps the draft")
    A.onDiscard(P)
    answer(true, "")
    T.check(AM.draftCount(P.S.draft) == 0, "confirmed: the draft is empty")
    press("achv", "n:open")
    pool("achv")["n:name"]:setText("Pest control")
    pool("achv")["n:tiers"]:setText("10, 100")
    pool("achv")["n:pts"]:setText("5, 10")
    press("achv", "n:add")
    local customPath = P.S.draft.order[1]
    T.check(customPath ~= nil and string.match(customPath, "^custom%.c[a-z0-9]+$") ~= nil, "new achievement drafted under custom.<id>")
    A.discard(P)

    T.section("admin ui: the Titles tab lists every title through the draft (plan r13)")
    T.check(A.TABS[2] == "achv" and A.TABS[3] == "titles", "the Titles tab comes right after Achievements")
    AM.draftSet(P.S.draft, "achievements.zombie_kills.titles", { [4] = "Undying" })
    AM.draftSet(P.S.draft, "achievements.zombie_kills.enabled", false)
    AM.draftSet(P.S.draft, "difficulty.mult", 2)
    local gtt = getText   -- arguments kept in the text, so the thresholds and the wrapped name can be read
    getText = function(key, ...)
        local s = key
        for i = 1, select("#", ...) do s = s .. "|" .. tostring((select(i, ...))) end
        return s
    end
    A.select(P, "titles")
    getText = gtt
    local groupN, offRow, hints = 0, nil, 0
    for k, el in pairs(pool("titles")) do
        if el:isVisible() then
            if string.match(k, "^g%d+$") then groupN = groupN + 1 end
            if string.match(k, "^h%d+$") then hints = hints + 1 end
            if string.match(k, "^r%d+$") and string.find(el.cells[1].text, "IGUI_MQ_Admin_Disabled|", 1, true) == 1 then offRow = el end
        end
    end
    local zk
    for _, a in ipairs(C.achievements) do if a.id == "zombie_kills" then zk = a end end
    local want = "|" .. Q.Draw.num(Q.Client.scale(zk.tiers, 2, zk.stat)[4])
    local hiddenTitled = 0
    for _, a in ipairs(C.achievements) do if a.hidden and a.titles[1] then hiddenTitled = hiddenTitled + 1 end end
    T.check(groupN >= 4 and hints == hiddenTitled, "grouped rows; each titled hidden achievement shows the players' hint ("
        .. hints .. "/" .. hiddenTitled .. ")")
    T.check(offRow ~= nil and offRow.cells[1].token == "textMuted" and offRow.cells[2].token == "textMuted"
        and string.find(offRow.cells[1].text, "IGUI_MQ_Admin_TitleCustom|IGUI_MQ_Title_Undying", 1, true) ~= nil,
        "a switched-off, renamed title is listed grey with both marks (draft edits show before Apply)")
    T.check(offRow ~= nil and string.find(offRow.cells[2].text, want, 1, true) ~= nil,
        "the condition carries the draft difficulty x2 (" .. want .. "), not the base threshold")
    T.check(#unclosed == 0, "the Titles list box is closed")
    A.discard(P)

    T.section("admin ui: quick difficulty on Basic")
    A.select(P, "basic")
    pool("basic")["f:rewards.top1"]:setText("700")
    local hard
    for _, el in pairs(pool("basic")) do if el.preset == "hard" then hard = el end end
    hard.handler(P, hard)
    T.check(last("diff.preview").preset == "hard" and P.confirm and P.confirm.estimate ~= nil, "diff.preview -> confirm with estimate")
    T.check(AM.get(P.S, "rewards.top1") == 700, "a value typed on Basic went into the draft before the difficulty preview")
    T.check(pool("basic")["cf:eh"].y < pool("basic")["cf:r1"].y, "the estimate table comes before the diff rows")
    local shownRev = P.rev
    barPress("apply")
    T.check(Q.Util.decode(last("cfg.apply").changes)[1].path == "difficulty.preset" and shownRev ~= nil
        and last("cfg.apply").rev == shownRev, "difficulty applied through cfg.apply, on the settings shown (review r1: unchecked)")
    T.check(AM.get(P.S, "rewards.top1") == 700 and pool("basic")["f:rewards.top1"]:getText() == "700",
        "applying the difficulty keeps the typed reward (still in the draft)")
    A.discard(P)

    T.section("admin ui: Basic and the other tabs edit the same settings")
    pool("basic")["f:exchange.rate"]:setText("3")
    A.select(P, "exchange")
    T.check(pool("exchange")["f:exchange.rate"]:getText() == "3", "the exchange tab shows the rate typed on Basic")
    A.onPreview(P)
    changes = Q.Util.decode(last("cfg.preview").changes)
    T.check(#changes == 1 and changes[1].path == "exchange.rate" and changes[1].value == 3, "a preview there keeps it")
    A.select(P, "basic")
    T.check(P.confirm == nil and P.msg == "IGUI_MQ_Admin_ConfirmClosed", "switching tabs closes the confirm view and says so")
    A.discard(P)

    T.section("admin ui: quest templates by theme")
    A.select(P, "quests")
    local th = pool("quests")["th"]
    pool("quests")["f:daily.pool.d_kill.target.1"]:setText("25")
    th.handler(P, "tailor", th)
    T.check(P.pages.quests.theme == "tailor" and not pool("quests")["f:daily.pool.d_kill.enabled"]:isVisible()
        and pool("quests")["f:daily.pool.d_sew.enabled"]:isVisible() and pool("quests")["f:weekly.pool.w_sew.enabled"]:isVisible(),
        "a theme shows only its daily and weekly templates")
    T.check(P.S.draft.by["daily.pool.d_kill.target"] ~= nil and P.S.draft.by["daily.pool.d_kill.target"][1] == 25,
        "a value typed before picking a theme is in the draft")
    T.check(pool("quests")["tb:o1"]:isVisible() and pool("quests")["tb:o1"].y < pool("quests")["hd"].y,
        "the whole-theme buttons sit with the filter, above the daily table")
    local gtq = getText
    getText = function(key, ...)
        local s = key
        for i = 1, select("#", ...) do s = s .. "|" .. tostring((select(i, ...))) end
        return s
    end
    press("quests", "tb:o2")
    local off = 0
    for _, path in ipairs(P.S.draft.order) do if string.match(path, "%.enabled$") and P.S.draft.by[path] == false then off = off + 1 end end
    T.check(off == 5 and pool("quests")["f:daily.pool.d_sew.enabled"]:getChecked() == false,
        "Disable all: the 3 daily and 2 weekly tailoring templates, and the switches show it")
    T.check(string.find(P.msg, "IGUI_MQ_Admin_InDraftWhat|IGUI_MQ_Admin_SumThemeOff|", 1, true) == 1
        and string.find(P.msg, "|5", 1, true) ~= nil, "the bar says what Disable all did: theme and count")
    local sewName = pool("quests")["n:daily.pool.d_sew"]
    T.check(string.find(sewName.lines[1], "IGUI_MQ_Admin_Changed|", 1, true) == 1 and sewName.color.token == "info",
        "a row with a drafted value is marked in its name and not in the gold of controls")
    press("quests", "tb:m2")
    local sew = AM.get(P.S, "daily.pool.d_sew.target")
    T.check(sew[1] == 3 and sew[2] == 5 and pool("quests")["f:daily.pool.d_sew.target.1"]:getText() == "3",
        "targets x1.25 on the template step; the fields show the draft")
    local once = P.msg
    T.check(string.find(once, "IGUI_MQ_Admin_SumThemeMult|", 1, true) ~= nil and string.find(once, "|1.25", 1, true) ~= nil
        and string.find(once, "MultTotal", 1, true) == nil, "the bar says x1.25 and on how many quests")
    press("quests", "tb:m2")
    T.check(P.msg ~= once and string.find(P.msg, "IGUI_MQ_Admin_MultTotal|", 1, true) ~= nil and string.find(P.msg, "|1.56", 1, true) ~= nil,
        "x1.25 twice: the bar gives the total x1.56, not the same message again")
    getText = gtq
    for _, k in ipairs({ "hg", "hs", "hn", "he" }) do
        T.check(pool("quests")["j:" .. k] ~= nil and pool("quests")["j:" .. k]:isVisible(), "jump button to " .. k)
    end
    press("quests", "j:he")
    local sy = P.pages.quests.sp:getYScroll()
    T.check(sy < 0 and sy == -(pool("quests")["he"]:getY() - A.PAD), "the events jump scrolls their heading to the top")
    A.discard(P)
    th.handler(P, "all", th)

    T.section("admin ui: players-see-the-list switch on the quests tab")
    local plSw = pool("quests")["f:quests.playerList"]
    T.check(plSw ~= nil and plSw:isVisible() and plSw:getChecked() == false and plSw.y < th.y,
        "the switch sits at the top of the quests tab, above the theme filter, off by default")
    plSw:setChecked(true)
    A.onPreview(P)
    changes = Q.Util.decode(last("cfg.preview").changes)
    T.check(#changes == 1 and changes[1].path == "quests.playerList" and changes[1].value == true and P.confirm ~= nil,
        "turning it on goes through the draft and the preview")
    A.onConfirmCancel(P)
    A.discard(P)

    T.section("admin ui: quest form checks before sending")
    A.select(P, "quests")
    local before = #sent
    local fa = pool("quests")["f:daily.pool." .. tid .. ".target.1"]
    local fb = pool("quests")["f:daily.pool." .. tid .. ".target.2"]
    fa:setText("0")
    A.onPreview(P)
    T.check(#sent == before and fa.invalid ~= nil, "target 0 blocked on the client")
    fa:setText("50")
    fb:setText("40")
    A.onPreview(P)
    T.check(#sent == before and fb.invalid ~= nil, "min > max blocked on the client")
    fa:setText("3")
    fb:setText("4")
    A.onPreview(P)
    changes = Q.Util.decode(last("cfg.preview").changes)
    T.check(#sent == before + 1 and changes[1].path == "daily.pool." .. tid .. ".target" and changes[1].value[1] == 3, "valid edit previewed")
    A.onConfirmCancel(P)
    A.discard(P)
    -- typed values used to stay on the page: a Preview on another tab missed them and the next resync reverted them
    local tpath = "daily.pool." .. tid .. ".target"
    pool("quests")["f:" .. tpath .. ".1"]:setText("2")
    A.select(P, "season")
    T.check(P.current == "season" and AM.draftCount(P.S.draft) == 1 and P.S.draft.by[tpath][1] == 2,
        "leaving a tab folds its typed values into the draft")
    A.select(P, "quests")
    pool("quests")["f:" .. tpath .. ".1"]:setText("0")
    A.select(P, "season")
    T.check(P.current == "quests" and pool("quests")["f:" .. tpath .. ".1"].invalid ~= nil, "a tab with an invalid value stays open")
    pool("quests")["f:" .. tpath .. ".1"]:setText("2")
    A.onPreview(P)
    A.onDiscard(P)
    answer(true, "")
    T.check(P.confirm == nil and AM.draftCount(P.S.draft) == 0, "discarding closes the confirm view, so Apply cannot send the discarded changes")

    T.section("admin ui: season length, exclusion, payout")
    A.select(P, "season")
    pool("season")["len"]:setText("6")
    before = #sent
    press("season", "pv")
    T.check(#sent == before and pool("season")["len"].invalid ~= nil, "length 6 blocked on the client")
    pool("season")["len"]:setText("35")
    press("season", "pv")
    T.check(last("season.preview").days == 35 and pool("season")["pvb"]:isVisible(), "season.preview -> info banner")
    press("season", "pva")
    T.check(last("season.apply").days == 35, "season.apply with the previewed length")
    press("season", "rx1")
    T.check(#dialogs == 1 and dialogs[1].confirmText == "IGUI_MQ_Admin_Exclude"
        and string.find(dialogs[1].text, "IGUI_MQ_Admin_Reason", 1, true) ~= nil,
        "exclude is a button; the dialog names the action and says a reason is needed")
    answer(true, "  ")
    T.check(#dialogs == 1 and dialogs[1].danger, "empty reason asks again")
    answer(true, "alt account")
    local ex = last("season.exclude")
    T.check(ex.user == "OldJoe" and ex.on == true and ex.reason == "alt account", "season.exclude with user and reason")
    press("season", "rx2")
    ex = last("season.exclude")
    T.check(#dialogs == 0 and ex.user == "Ricky" and ex.on == false, "Include again on an excluded row sends at once")
    press("season", "pay")
    T.check(dialogs[1].danger == true, "payout asks once more with a danger dialog")
    answer(true, "")
    T.check(last("season.confirm") ~= nil, "season.confirm sent after the second confirmation")

    T.section("admin ui: the #1 of another board in the settlement list")
    do
        local real = getText
        getText = function(key, ...)
            local t = { key, ... }
            for i = 1, #t do t[i] = tostring(t[i]) end
            return table.concat(t, "|")
        end
        local function review(list, off)
            firsts, noTitles = list, off
            P.pages.season.loaded = false
            A.select(P, "season")
        end
        local function cell(i, n) return pool("season")["rr" .. i].cells[n].text end
        local function shown(key) local el = pool("season")[key]; return el ~= nil and el:isVisible() end
        local function pay() press("season", "pay"); local t = dialogs[#dialogs].text; answer(false, ""); return t end

        review(nil)
        T.check(not shown("rr3") and shown("rb2") and string.find(pay(), "PayAsk|2|1|1", 1, true) ~= nil,
            "an older server: the two ranked rows, one of two is paid")
        local list = { { user = "Ann", pts = 0, anomalies = 0, excluded = false, boards = { "achv_tiers", "gone_board" } },
            { user = "Dan", excluded = true, reason = "bot", boards = { "fish" } } }
        review(list)
        T.check(cell(3, 1) == "-" and cell(3, 2) == "Ann" and cell(3, 3) == "0" and cell(4, 3) == "-",
            "after the ranks, no rank, 0 points and unknown points apart")
        local line = pool("season")["rb3"].lines[1]
        T.check(string.find(line, "IGUI_MQ_Board_achv_tiers", 1, true) ~= nil and string.find(line, "gone_board", 1, true) ~= nil
            and shown("rw4") and not shown("rb1"), "the boards are under the name, a removed one by its id (" .. line .. ")")
        T.check(string.find(pay(), "PayAsk|2|2|2", 1, true) ~= nil, "they count in the payout question")
        A.layout(P)
        T.check(not shown("rr5"), "laid out again: no row twice")
        press("season", "rx3")
        T.check(string.find(dialogs[#dialogs].text, "ExcludeAsk|Ann|0", 1, true) ~= nil, "excluding names the player and the points")
        answer(true, "duped")
        ex = last("season.exclude")
        T.check(ex.user == "Ann" and ex.on == true and ex.reason == "duped", "season.exclude sent for her")
        review(list, true)
        T.check(shown("rr3") and string.find(pay(), "PayAsk|2|1|1", 1, true) ~= nil, "titles off: listed, not counted as paid")
        getText = real
        review(nil)
    end

    T.section("admin ui: exchange status; timed events on the quests tab")
    A.select(P, "exchange")
    local warnEl = pool("exchange")["warn"]
    T.check(warnEl ~= nil and warnEl:isVisible() and warnEl.lines[1] == "IGUI_MQ_Admin_Warn_over_cap_Head",
        "warn=over_cap shows the over-cap banner")
    T.check(pool("exchange")["s7"] ~= nil and pool("exchange")["s7"]:isVisible(), "economy limit and paid-today rows shown")
    for _, w in ipairs({ "cap_zero", "disabled", "unknown" }) do
        exWarn = w
        P.pages.exchange.loaded = false
        A.select(P, "exchange")
        T.check(pool("exchange")["warn"]:isVisible() and pool("exchange")["warn"].lines[1] == "IGUI_MQ_Admin_Warn_" .. w .. "_Head",
            "warn=" .. w .. " shows its banner")
    end
    exWarn = nil
    P.pages.exchange.loaded = false
    A.select(P, "exchange")
    T.check(not pool("exchange")["warn"]:isVisible(), "no warn -> no banner")
    -- the economy client's shortcut to its sources page (EC.v1.Client rev 7): offered only when it can, sends this mod's id
    local function ecButton(id, key) local b = pool(id)[key]; return b ~= nil and b:isVisible() end
    T.check(not ecButton("exchange", "ecsrc"), "no economy client: no button to its sources page")
    local asked, openOk, openErr = {}, true, nil
    MinidoracatEconomy = { v1 = { Client = { API_MAJOR = 1, API_REVISION = 6, CAPABILITIES = { adminSources = true },
        openAdminSources = function(id) asked[#asked + 1] = id; return openOk, openErr end } } }
    A.layout(P)
    T.check(not ecButton("exchange", "ecsrc"), "an economy client before rev 7: no button")
    MinidoracatEconomy.v1.Client.API_REVISION = 7
    local xd = P.pages.exchange.data
    xd.ecAvailable, xd.ecOutdated = false, true
    A.layout(P)
    T.check(pool("exchange").noec.lines[1] == "IGUI_MQ_Admin_EconomyUpdate" and not ecButton("exchange", "ecsrc"),
        "an outdated economy needs an update, not an integration cap change")
    A.select(P, "basic")
    T.check(pool("basic").s4x.lines[1] == "IGUI_MQ_Admin_EconomyUpdate", "Basic: an old economy requires an update")
    xd.ecOutdated = nil
    A.layout(P)
    T.check(pool("basic").s4x.lines[1] == "IGUI_MQ_Admin_NoEconomy", "Basic: a missing economy is not an old economy")
    xd.ecAvailable = true
    A.select(P, "exchange")
    press("exchange", "ecsrc")
    T.check(#asked == 1 and asked[1] == "MinidoracatQuestFor42", "the button asks the economy client for this mod's source")
    openOk, openErr = false, "forbidden"
    press("exchange", "ecsrc")
    T.check(P.msg == "IGUI_MQ_Admin_EcOpenDenied", "no economy admin right: the bar says so")
    openErr = "unavailable"
    press("exchange", "ecsrc")
    T.check(P.msg == "IGUI_MQ_Admin_EcOpenFailed", "any other refusal: the window could not open")
    A.select(P, "basic")
    T.check(not ecButton("basic", "s4e"), "Basic: no limit warning, no button")
    exWarn = "cap_zero"
    P.pages.basic.loaded = false
    A.select(P, "exchange")
    A.select(P, "basic")
    T.check(ecButton("basic", "s4e"), "Basic: the limit warning comes with the button")
    MinidoracatEconomy, exWarn = nil, nil
    A.select(P, "quests")
    local qsp = P.pages.quests.sp
    pool("quests")["ev:mult"]:setText("9")
    qsp.scrolledTo = nil
    press("quests", "ev:add")
    T.check(last("event.add") == nil and P.msg == "IGUI_MQ_Admin_FixErrorsWhy" and qsp.scrolledTo == pool("quests")["ev:name"]
        and pool("quests")["ev:name"].invalid == "IGUI_MQ_Admin_ErrName" and pool("quests")["ev:mult"].invalid ~= nil,
        "an event without a name and with a bad multiplier: both marked, the bar and the scroll go to the name (the top one)")
    pool("quests")["ev:name"]:setText("Fest")
    qsp.scrolledTo = nil
    press("quests", "ev:add")
    T.check(last("event.add") == nil and qsp.scrolledTo == pool("quests")["ev:mult"] and pool("quests")["ev:name"].invalid == nil,
        "named: the multiplier is the one the bar and the scroll go to")
    pool("quests")["ev:mult"]:setText("2")
    pool("quests")["ev:name"]:setText("Fest")
    pool("quests")["ev:start"]:setText("2099-01-01")
    pool("quests")["ev:end"]:setText("2099-01-03")
    press("quests", "ev:add")
    local ev = last("event.add")
    T.check(ev and ev.name == "Fest" and ev.theme == "all" and ev.mult == 2 and ev.startMs == AM.dayStartMs("2099-01-01")
        and ev.endMs == AM.dayStartMs("2099-01-03") + 86400000, "event.add with day range in the sandbox timezone")
    press("quests", "er1")
    T.check(dialogs[#dialogs].confirmText == "IGUI_MQ_Admin_EventRemoveConfirm" and dialogs[#dialogs].title == "IGUI_MQ_Admin_EventRemoveConfirm",
        "the remove dialog names the action")
    local er1, e1 = pool("quests")["er1"], pool("quests")["e1"]
    T.check(math.abs((er1.y + er1.height / 2) - (e1.y + e1.height / 2)) <= 1, "the remove button is on its event's line")
    answer(true, "")
    T.check(last("event.remove").id == 1, "event.remove by id")

    T.section("admin ui: anomalies, account, revoke, hide")
    A.select(P, "players")
    press("players", "d2")
    T.check(last("anom.list").days == 7, "7-day chip")
    press("players", "v1")
    T.check(last("acct.view").user == "Ricky" and P.pages.players.acct ~= nil, "view account from an anomaly row")
    before = #sent
    press("players", "a:revoke")
    T.check(#dialogs == 1 and dialogs[1].danger == true and dialogs[1].input ~= nil, "revoke: danger dialog asking for a reason")
    answer(true, "")
    T.check(#sent == before, "no revoke without a reason")
    answer(true, "duped kills")
    local rv = last("achv.revoke")
    T.check(rv and rv.user == "Ricky" and rv.achId == "zombie_kills" and rv.tier == 0 and rv.reason == "duped kills", "achv.revoke fields")
    press("players", "a:hide")
    T.check(dialogs[#dialogs].confirmText == "IGUI_MQ_Admin_HideNow", "the hide dialog names the action")
    answer(true, "cheating")
    local hd = last("board.hide")
    T.check(hd and hd.user == "Ricky" and hd.on == true and hd.reason == "cheating", "board.hide fields")
    press("players", "ceil")
    local zf = pool("players")["f:ceil:zombie.kills"]
    T.check(zf ~= nil and zf:isVisible() and zf:getText() == tostring(C.stats["zombie.kills"].ceil), "per-minute limits open with the defaults")
    zf:setText("200")
    A.onPreview(P)
    changes = Q.Util.decode(last("cfg.preview").changes)
    local keys = 0
    for _ in pairs(changes[1].value) do keys = keys + 1 end
    T.check(#changes == 1 and changes[1].path == "ceilings" and changes[1].value["zombie.kills"] == 200 and keys == 1,
        "one ceilings change holding only the stat that changed")
    A.onConfirmCancel(P)
    A.discard(P)

    T.section("admin ui: balance suggestions, towns, history")
    A.select(P, "balance")
    local bp = pool("balance")
    local hd = bp["hd"].cells
    T.check(#hd == 5 and hd[2].text == "IGUI_MQ_Admin_ColGiven" and hd[3].text == "IGUI_MQ_Admin_ColRate"
        and hd[4].text == "IGUI_MQ_Admin_ColMedian" and hd[5].text == "IGUI_MQ_Admin_ColSwaps", "balance columns: given, rate, time, swapped")
    T.check(bp["r1"].cells[2].text == "10" and bp["r1"].cells[3].text == "20%" and bp["r1"].cells[5].text == "0"
        and bp["sg1"].lines[1] == "IGUI_MQ_Admin_TooHard" and bp["sg2"]:isVisible() and bp["sg2"].lines[1] == "IGUI_MQ_Admin_FewSamples"
        and bp["apply"].opts.title == "IGUI_MQ_Admin_ApplySuggest1",
        "an older reply (no swaps, no minGiven): swaps 0, 10 assumed, the 3-sample row says why it has no suggestion")
    balanceReply = { minGiven = 2, rows = { { tid = tid, given = 14, done = 1, swaps = 4, rate = 0.1, medianMin = 30,
        suggest = { kind = "hard", path = "daily.pool." .. tid .. ".target", value = { 2, 3 } } },
        { tid = C.daily[2].tid, given = 3, done = 0, swaps = 0, rate = 0 }, { tid = C.daily[3].tid, given = 2, done = 0, swaps = 2 } } }
    P.pages.balance.loaded = false
    A.select(P, "balance")
    T.check(bp["r1"].cells[2].text == "14" and bp["r1"].cells[3].text == "10%" and bp["r1"].cells[5].text == "4"
        and not bp["sg2"]:isVisible() and bp["r3"].cells[3].text == "-" and bp["sg3"].lines[1] == "IGUI_MQ_Admin_FewSamples",
        "with swaps and minGiven: the server's rate, swaps shown, the threshold from the reply; all swapped away = no rate")
    press("balance", "apply")
    changes = Q.Util.decode(last("cfg.preview").changes)
    T.check(changes[1].path == "daily.pool." .. tid .. ".target" and changes[1].value[2] == 3 and P.confirm ~= nil, "suggestions previewed")
    A.select(P, "towns")
    T.check(P.confirm == nil, "leaving the tab closed the suggestions' confirm view")
    press("towns", "t:here1")
    T.check(pool("towns")["t:x1"]:getText() == "10500", "towns.here fills the corner")
    pool("towns")["t:name"]:setText("Camp")
    pool("towns")["t:x2"]:setText("10400")
    pool("towns")["t:y2"]:setText("9900")
    local tsp = P.pages.towns.sp
    pool("towns")["t:name"]:setText("")
    pool("towns")["t:x2"]:setText("abc")
    tsp.scrolledTo = nil
    press("towns", "t:add")
    T.check(#(AM.get(P.S, "towns.custom") or {}) == 0 and P.msg == "IGUI_MQ_Admin_FixErrorsWhy" and tsp.scrolledTo == pool("towns")["t:name"]
        and pool("towns")["t:name"].invalid == "IGUI_MQ_Admin_ErrName" and pool("towns")["t:x2"].invalid ~= nil,
        "a town without a name and with a bad corner: both marked, the bar and the scroll go to the name")
    pool("towns")["t:name"]:setText("Camp")
    tsp.scrolledTo = nil
    press("towns", "t:add")
    T.check(#(AM.get(P.S, "towns.custom") or {}) == 0 and tsp.scrolledTo == pool("towns")["t:x2"], "named: the bad corner is the one")
    pool("towns")["t:x2"]:setText("10400")
    press("towns", "t:add")
    local ct = AM.get(P.S, "towns.custom")
    T.check(#ct == 1 and ct[1].rects[1].x1 == 10400 and ct[1].rects[1].y2 == 9900, "custom town drafted with a normalised rectangle")
    local tb = pool("towns")["b1"]
    tb.handler(P, false, tb)
    T.check(AM.get(P.S, "towns.disabled")[C.towns[1].id] == true, "built-in town disabled in the draft")
    A.discard(P)
    A.select(P, "history")
    press("history", "u1")
    answer(true, "")
    T.check(last("cfg.undo").historyId == 3 and last("cfg.undo").rev == 3, "cfg.undo with the history id, on the rev its list was loaded on")
    T.check(pool("history")["ios"] ~= nil and pool("history")["export"] == nil, "history tab shows the config.json state, no export/import")
    T.check(P.dir == "MinidoracatQuest/servertest/" and pool("history")["ioo"]:isVisible(),
        "the History tab gets the server's folder from cfg.get and lists what only the file can change")
    T.check(A.summaryText("event.add 3") == "IGUI_MQ_Admin_HistEventAdd" and A.summaryText("season.length 35") == "IGUI_MQ_Admin_HistSeasonLength"
        and A.summaryText("undo #2") == "IGUI_MQ_Admin_HistUndo" and A.summaryText("config.json") == "IGUI_MQ_Admin_HistFile"
        and A.summaryText("Tiers of X") == "Tiers of X",
        "server-written history summaries get translated, admin-typed ones stay")
    local gt = getText
    local savedFile, storage, notice = P.file, getModStorage
    getModStorage = function() error("only the server opens files") end
    getText = function(key, a, b)
        if key == "IGUI_MQ_Admin_FileKept" then notice = a end
        return key .. "|" .. tostring(a) .. "|" .. tostring(b)
    end
    P.file = { ok = true, at = now }
    A.layout(P)
    T.check(notice == nil, "no config.json was put aside: no line about it")
    P.file = { ok = true, kept = true, at = now }
    A.layout(P)
    T.check(notice == "Zomboid/mod_storage/minidoracatquestfor42/" .. P.dir and pool("history")["ios"]:isVisible(),
        "one was put aside at the update: the history tab says where it is, and still shows the last sync")
    P.file, getModStorage = savedFile, storage
    T.check(A.summaryText("event.add 3 Weekend Rush") == "IGUI_MQ_Admin_HistEventAdd|Weekend Rush|nil"
        and A.summaryText("event.remove 3") == "IGUI_MQ_Admin_HistEventRemove|#3|nil",
        "event summaries show the event name, older rows the id")
    local json = A.fileText({ ok = false, at = now, why = "json", line = 4 })
    -- a reason with a text says how to fix it; the others keep the server's word (getTextOrNull is nil for them)
    local gton = getTextOrNull
    getTextOrNull = function(key) if key ~= "IGUI_MQ_Admin_Why_preset" and string.find(key, "^IGUI_MQ_Admin_Why_") then return nil end return gton(key) end
    local bad = A.fileText({ ok = false, at = now, why = "target", path = "daily.pool.d_kill.target" })
    local badPreset = A.fileText({ ok = false, at = now, why = "preset", path = "hordes.windows.2.preset" })
    getTextOrNull = gton
    T.check(string.find(json, "^IGUI_MQ_Admin_FileBad|") and string.find(json, "IGUI_MQ_Admin_FileJson|4", 1, true)
        and string.find(bad, "IGUI_MQ_Admin_BadConfig|daily.pool.d_kill.target|target", 1, true)
        and string.find(badPreset, "IGUI_MQ_Admin_BadConfig|hordes.windows.2.preset|IGUI_MQ_Admin_Why_preset", 1, true),
        "a rejected config.json names the line, or the key path as written in the file and why (translated when it says how to fix it)")
    getText = gt
    -- uses for points, sponsored hordes, spent points, point titles (plan points-sinks-1112): its own file, same fakes
    dofile("scripts/harness/t_admin_shop.lua")(T, { Q = Q, P = P, pool = pool, press = press, answer = answer, last = last,
        dialogs = dialogs, replies = replies, unclosed = unclosed, now = now })
    -- the tier editor keeps its own copy: a push changing the achievement while it is open, then Save, would put the old
    -- tiers back on the new settings, and no Apply would refuse them (review r2)
    A.select(P, "achv")
    A.AchvPage.onEdit(P, { achId = "zombie_kills" })
    local doubled = {}
    for i, t in ipairs(AM.get(P.S, "achievements.zombie_kills.tiers")) do doubled[i] = t * 2 end
    Q.Client.emit("catalog", { rev = P.rev + 1, overrides = { achievements = { zombie_kills = { tiers = doubled } } } })
    pool("achv")["e:p1"]:setText("99")
    press("achv", "e:save")
    T.check(P.pages.achv.edit == "zombie_kills" and string.find(P.msg or "", "CONFIG_CHANGED", 1, true) ~= nil
        and AM.draftCount(P.S.draft) == 0 and pool("achv")["e:t1"]:getText() == tostring(doubled[1]),
        "the achievement changed while its editor was open: Save refused, nothing drafted, the editor opens on the new tiers")
    T.check(not T.printed("admin layout"), "no layout error during the flows")
    Flow.finish = finish
    T.check(#unclosed == 0, "every list box opened in a layout was closed: " .. table.concat(unclosed, ", "))
    P.waits["report.get"] = true
    local confirmed = false
    A.ask(P, { title = "Revoke", text = "old account", onOk = function() confirmed = true end })
    local prompt = dialogs[#dialogs]
    Q.Client.receive("result", { command = "watch", ok = false, code = "IDENTITY_UNVERIFIED" })
    T.check(prompt.closed and not confirmed, "a refusal cancels the old account confirmation without applying it")
    T.check(not A.instance and not P.root:isVisible() and #parent.children == 0,
        "a login refusal discards the admin view, outstanding requests and cached reports")
    for k, v in pairs(saved) do _G[k] = v end
end
