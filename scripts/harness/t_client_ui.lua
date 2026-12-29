-- Client slice, UI layer: runs every player page layout and the canvas render against a minimal fake of the
-- MinidoracatUI framework (rev 22) and the vanilla ISUIElement / ISPanel surface the pages use. Catches nil
-- fields and wrong call shapes in layout code; it does not check pixels (E2E screenshots do that).
return function(T)
    local check = T.check
    local draws = 0

    -- ===== fake vanilla UI =====
    local El = {}
    El.__index = El
    local function make(cls, x, y, w, h)
        return setmetatable({ x = x or 0, y = y or 0, width = w or 0, height = h or 0, children = {}, visible = true }, cls)
    end
    function El:initialise() end
    function El:addChild(c) c.parent = self; self.children[#self.children + 1] = c end
    function El:setX(v) self.x = v end
    function El:setY(v) self.y = v end
    function El:getX() return self.x end
    function El:getY() return self.y end
    function El:setWidth(v) self.width = v end
    function El:setHeight(v) self.height = v end
    function El:getWidth() return self.width end
    function El:getHeight() return self.height end
    function El:setVisible(v) self.visible = v == true end
    function El:isVisible() return self.visible end
    function El:getIsVisible() return self.visible end
    function El:addToUIManager() end
    function El:removeFromUIManager() end
    function El:bringToTop() end
    function El:backMost() end
    function El:getYScroll() return 0 end
    function El:setYScroll() end
    function El:isMouseOver() return true end
    function El:getMouseX() return 60 end
    function El:getMouseY() return 60 end
    for _, f in ipairs({ "drawText", "drawTextRight", "drawTextCentre", "drawRect", "drawRectBorder",
        "drawTextureScaledAspect", "drawTextureScaled" }) do
        El[f] = function() draws = draws + 1 end
    end
    local function derive(base)
        local c = setmetatable({}, { __index = base })
        c.__index = c
        c.derive = function(self) return derive(self) end
        c.new = function(cls, x, y, w, h) return make(cls, x, y, w, h) end
        return c
    end
    ISUIElement = derive(El)
    ISPanel = derive(El)
    UIFont = { Small = 1, Medium = 2 }
    Keyboard = { KEY_NONE = 0, KEY_UP = 200, KEY_DOWN = 208, KEY_LEFT = 203, KEY_RIGHT = 205, KEY_HOME = 199,
        KEY_END = 207, KEY_RETURN = 28, KEY_NUMPADENTER = 156, KEY_SPACE = 57 }
    function getTextManager()
        return { MeasureStringX = function(_, _, s) return #tostring(s) * 7 end, getFontHeight = function(_, f) return f == 2 and 20 or 15 end }
    end
    function getCore()
        return { getScreenWidth = function() return 1920 end, getScreenHeight = function() return 1080 end,
            getKey = function() return 0 end }
    end
    function getTexture() return nil end

    -- ===== fake framework =====
    local function control(opts, w, h)
        local o = make(El, opts.x, opts.y, opts.width or w, opts.height or h)
        for k, v in pairs(opts) do if o[k] == nil then o[k] = v end end
        return o
    end
    local toasts = {}
    local fake = { API_MAJOR = 1, API_REVISION = 22, CAPABILITIES = {} }
    for _, cap in ipairs({ "window", "controls", "scrollPanel", "navList", "dropdown", "textWrap", "toast", "dock",
        "dialog", "opaqueWindow", "table", "virtualList", "tileGrid" }) do fake.CAPABILITIES[cap] = true end
    local tokens = { "surface", "well", "border", "text", "textMuted", "textFaint", "textDisabled", "accent", "hover",
        "selected", "errorText", "warning", "card" }
    fake.Theme = { create = function(o)
        local colors = {}
        for _, t in ipairs(tokens) do colors[t] = { r = 1, g = 1, b = 1, a = 1 } end
        for k, v in pairs(o and o.colors or {}) do colors[k] = v end
        return { colors = colors }
    end }
    local function paint() draws = draws + 1 end
    fake.Skin = { fill = paint, border = paint, dot = paint, arrow = paint }
    fake.Icons = { draw = function() draws = draws + 1 return false end }
    fake.Text = { fit = function(s) return s end, wrap = function(s) return { s } end }
    fake.Button = { new = function(o)
        local b = control(o, #tostring(o.title) * 7 + 20, 25)
        function b:setTitle(t) self.title = t end
        function b:fitWidth() self.width = #tostring(self.title) * 7 + 20 end
        function b:setActive(v) self.active = v end
        function b:setEnabled(v) self.enabled = v end
        function b:setTooltip(t) self.tooltip = t end
        return b
    end }
    fake.ScrollPanel = { new = function(o)
        local p = control(o, 200, 200)
        function p:contentWidth() return self.width - 12 end
        p._scrollPanel = true
        function p:scrollTo(el) self.scrolledTo = el end
        function p:setScrollHeight(h) self.scrollH = h end
        function p:setYScroll(y) self.yScroll = y end
        function p:getYScroll() return self.yScroll or 0 end
        return p
    end }
    -- the framework Tabs (Draw.tabs): items shown / hidden, the selection; 80 px wide unless given, so it fits
    fake.Tabs = { new = function(o)
        local t = control(o, 80, 25)
        t.selected, t.shown = o.selected, {}
        function t:setItemVisible(id, v) self.shown[id] = v end
        function t:setSelected(id) self.selected = id end
        return t
    end }
    -- like the framework: height omitted = content height (24 px rows, 6 px between untitled groups); setSelected
    -- ignores an id it does not list, nil clears
    fake.NavList = { new = function(o)
        local n = control(o, 160, 0)
        n.selected = nil
        function n:setGroups(g)
            self.groups = g
            local h = 0
            for i, gr in ipairs(g or {}) do h = h + (i > 1 and 6 or 0) + 24 * #gr.items end
            if o.height == nil then self.height = h end
            if self.selected ~= nil and not self:has(self.selected) then self.selected = nil end
        end
        function n:has(id)
            for _, gr in ipairs(self.groups or {}) do
                for _, it in ipairs(gr.items) do if it.id == id then return true end end
            end
            return false
        end
        function n:setSelected(id) if id == nil or self:has(id) then self.selected = id end end
        function n:getSelected() return self.selected end
        function n:getContentHeight() return self.height end
        -- cursor over the rows like the framework: Up / Down step and return false at the edge, Home / End jump
        function n:rowCount()
            local c = 0
            for _, gr in ipairs(self.groups or {}) do c = c + #gr.items end
            return c
        end
        function n:onFocusKey(key)
            local cnt, cur = self:rowCount(), self.cursor
            if key == Keyboard.KEY_DOWN or key == Keyboard.KEY_UP then
                local nxt = (cur or (key == Keyboard.KEY_DOWN and 0 or cnt + 1)) + (key == Keyboard.KEY_DOWN and 1 or -1)
                if nxt < 1 or nxt > cnt then return false end
                self.cursor = nxt
                return true
            elseif key == Keyboard.KEY_HOME or key == Keyboard.KEY_END then
                if cnt > 0 then self.cursor = key == Keyboard.KEY_HOME and 1 or cnt end
                return true
            end
            return false
        end
        n:setGroups(o.groups)
        if o.selected ~= nil and n:has(o.selected) then n.selected = o.selected end
        return n
    end }
    fake.Window = { new = function(o)
        local w = control(o, 400, 400)
        function w:contentTop() return 24 end
        function w:titleBarHeight() return 24 end
        function w:close() self.visible = false if self.onClose then self.onClose(self) end end
        return w
    end }
    fake.Checkbox = { new = function(o)
        local c = control(o, 100, 20)
        function c:setLabel(l) self.label = l end
        function c:setChecked(v) self.checked = v end
        function c:setEnabled(v) self.enabled = v end
        return c
    end }
    fake.Dropdown = { new = function(o)
        local d = control(o, 120, 25)
        function d:setOptions(x) self.options = x end
        function d:setSelected(id) self.selected = id end
        function d:setEnabled(v) self.enabled = v end
        return d
    end, close = function() end }
    fake.TextField = { new = function(o)
        local f = control(o, 120, 25)
        f.text = ""
        function f:setText(s) self.text = s end
        function f:getText() return self.text end
        function f:focus() end
        function f:setEnabled(v) self.enabled = v end
        return f
    end }
    fake.Toast = { show = function(o) toasts[#toasts + 1] = o end }
    fake.Dock = { register = function(spec) fake.dockSpec = spec return true end, refresh = function() end }
    MinidoracatUI = { v1 = fake }

    T.section("client UI: MOD options backup (framework rev 23, flag-probed)")
    local trace = {}
    PZAPI = { ModOptions = {
        create = function(_, modId)
            trace[#trace + 1] = "create"
            local o = { modId = modId }
            function o:addTickBox() trace[#trace + 1] = "tick" end
            function o:addSlider() trace[#trace + 1] = "slider" end
            return o
        end,
        load = function() trace[#trace + 1] = "load" end,
    } }
    fake.ModOptionsBackup = { protect = function(o)
        trace[#trace + 1] = "protect:" .. tostring(o and o.modId)
        return 0
    end }
    fake.CAPABILITIES.modOptionsBackup = true
    T.bootClient()
    PZAPI.ModOptions:load() -- the vanilla load in MainOptions:create comes after every MOD file loaded
    check(table.concat(trace, ",") == "create,tick,tick,tick,slider,tick,tick,protect:MinidoracatQuestFor42,load",
        "flag on: protect once, after every option, before the vanilla load (" .. table.concat(trace, ",") .. ")")
    trace = {}
    fake.CAPABILITIES.modOptionsBackup = nil
    T.bootClient()
    check(table.concat(trace, ",") == "create,tick,tick,tick,slider,tick,tick", "flag off: protect not called (" .. table.concat(trace, ",") .. ")")
    PZAPI, fake.ModOptionsBackup = nil, nil

    local MQ = T.bootClient()
    local C, D, W, E = MQ.Client, MQ.Draw, MQ.Window, MQ.Entry
    local errors = {}
    C.log = function(m) errors[#errors + 1] = m end
    T.player({ name = "alice" })
    local K = MQ.Contract
    local function push(cmd, args) T.fire("OnServerCommand", K.MODULE, cmd, args) end

    T.section("client UI: framework missing -> no window, notice instead")
    MinidoracatUI = nil
    check(W.open() == false and W.win == nil, "no framework: window does not open")
    MinidoracatUI = { v1 = fake }

    T.section("client UI: dock entry")
    T.fire("OnGameStart")
    check(E.docked == true and fake.dockSpec.id == "quest" and fake.dockSpec.order == 70
        and fake.dockSpec.bind == "MinidoracatQuest_Toggle" and fake.dockSpec.isAvailable() == true, "dock spec registered")

    T.section("client UI: every page lays out without state, then with a full state")
    check(W.open("daily") == true and W.visible(), "window opens")
    local watch = T.clientSent[#T.clientSent - 0]
    local sawWatch = false
    for _, s in ipairs(T.clientSent) do if s.command == "watch" and s.args.on == true then sawWatch = true end end
    check(sawWatch, "opening sends watch on")
    local dw, dh = W.defaultSize()
    check(dw > 640 + W.navWidth() and dh > 640 and W.win.width == dw and W.win.height == dh and not W.resetBtn:isVisible(),
        "opens larger than before at the default size, Reset size hidden")
    W.win:setWidth(dw - 100)
    W.win:setHeight(dh - 80)
    W.layout()
    check(W.resetBtn:isVisible(), "a resized window shows Reset size")
    W.resetBtn.onClick(W.resetBtn.target, W.resetBtn)
    check(W.win.width == dw and W.win.height == dh and not W.resetBtn:isVisible(), "Reset size restores the default and hides itself")
    local ids = { "daily", "weekly", "achievements", "boards", "records", "exchange", "settings" }
    for _, id in ipairs(ids) do W.select(id) end
    check(#errors == 0, "no-state layouts ran clean " .. tostring(errors[1]))
    local function drew(page, s)
        for i = 1, page.canvas.n do if page.canvas.ops[i].s == s then return true end end
        return false
    end
    getPlayerScreenLeft, getPlayerScreenTop, getPlayerData = function() return 0 end, function() return 0 end, function() end
    do
        for _, withCorpse in ipairs({ false, true }) do
            push("state", { v = 1, user = "alice", now = T.now, points = { balance = 9 },
                hordes = { cur = { id = "h", state = "active", x = 21, y = 9, wave = 1 } } })
            if withCorpse then push("corpseMark", { mark = { x = 12, y = 9, z = 0, state = "walker" } }) end
            check(MQ.HordeMap.zoneProvider()[1], "the previous login sees the active zone")
            C.onGameStart()
            check(not MQ.HordeMap.zoneProvider()[1] and not MQ.HordeMap.markerProvider(0), "no previous map data at login")
            T.tick(1)
        end
        push("state", { v = 1, user = "alice", admin = false, now = T.now, points = { balance = 77 }, achv = {} })
        push("corpseMark", { mark = { x = 12, y = 9, z = 0, state = "walker" } })
        check(C.state.points.balance == 77 and MQ.CorpseMark.mark, "a logged-in player sees a balance and a map mark")
        push("result", { ok = false, command = "hello", code = "IDENTITY_UNVERIFIED" })
        for _, id in ipairs(ids) do
            W.select(id)
            local page = W.pages[id]
            check(drew(page, D.codeText("IDENTITY_UNVERIFIED")) and not drew(page, getText("IGUI_MQ_UI_Loading")),
                id .. ": a rejected login shows the error instead of loading indefinitely")
        end
        local ach = W.pages.achievements.canvas
        local count = false
        for i = 1, ach.n do
            if string.find(ach.ops[i].s or "", "IGUI_MQ_UI_Count", 1, true) then count = true end
        end
        check(not count and not C.state and not MQ.CorpseMark.mark, "no invented achievement count or old corpse after refusal")
        local text
        W.balRender({ width = 180, height = 28, drawText = function() end, drawTextRight = function(_, s) text = s end })
        check(text == "--", "an unavailable balance must not look like a zero balance")
        W.open("settings")
        check(C.helloCode == "IDENTITY_UNVERIFIED" and not C.helloWaiting, "reopening a window does not restart a refused hello")
        local sent = #T.clientSent
        W.close()
        check(#T.clientSent == sent, "closing after a refusal sends no more requests")
        W.open("daily")
        C.onGameStart()
        T.tick(1)
    end
    local cat = MQ.Catalog
    local a2 = cat.achievements[2]
    local now = T.now
    push("catalog", { rev = 1, overrides = {}, packs = {} })
    push("state", { v = 1, user = "alice", admin = true, now = now, dayKey = "2026-09-21", resetAt = now + 5 * 3600000,
        weekKey = "2026-W39", weekResetAt = now + 4 * 86400000, unseen = 2,
        points = { season = 640, total = 1240, balance = 840 },
        day = { quests = {
            { tid = cat.daily[1].tid, theme = cat.daily[1].theme, stat = cat.daily[1].stat, target = 20, prog = 12, pts = 15, state = "active" },
            { tid = cat.daily[2].tid, theme = cat.daily[2].theme, stat = cat.daily[2].stat, target = 5, prog = 5, pts = 15, state = "done" },
            { tid = cat.daily[3].tid, theme = cat.daily[3].theme, stat = cat.daily[3].stat, target = 3, prog = 0, pts = 20, state = "active" },
            { tid = cat.daily[4].tid, theme = cat.daily[4].theme, stat = cat.daily[4].stat, target = 10, prog = 3, pts = 20, state = "active", shared = true },
        }, swaps = 1, done = 1, sharedDone = 12 },
        week = { quests = { { tid = cat.weekly[1].tid, theme = cat.weekly[1].theme, target = 150, prog = 72, pts = 60, state = "active" } }, goalPart = 812 },
        goal = { stat = "zombie.kills", target = 30000, progress = 18640, minContrib = 50, pts = 50, endsAt = now + 3 * 86400000, reached = false },
        streak = { days = 5, graceUsed = true, week = { "done", "done", "grace", "done", "done", "", "" }, next = { days = 7, pts = 40 } },
        newbie = { steps = { true, true, false, false, false }, pts = 100, startMs = now - 3600000 },
        achv = { [a2.id] = 2 }, titles = { "newbie", "s3_top1" }, title = "newbie", prefs = { "combat", "farm" }, anon = false,
        season = { no = 3, startMs = now - 86400000, endsAt = now + 12 * 86400000, state = "review", reviewNo = 2 },
        exchange = { available = true, enabled = true, rate = 1, perDay = 100, used = 0, min = 10, queued = 20,
            hist = { { at = now - 60000, amount = 20, coins = 20, state = "queued" },
                { at = now - 3600000, amount = 40, coins = 40, state = "paid" },
                { at = now - 7200000, amount = 30, coins = 30, state = "refunded" } } },
        events = { { id = 1, name = "Halloween", theme = "combat", mult = 2, endsAt = now + 2 * 86400000 } } })
    push("records", { rows = { { stat = a2.stat, season = 3, life = 2, total = 9 }, { stat = "zombie.kills", season = 1, life = 1, total = 2 } },
        points = { season = 640, total = 1240, balance = 840 } })
    push("board", { board = "points", period = "season", status = "ok", season = { no = 3, endsAt = now + 86400000 }, at = now,
        rows = { { r = 1, n = "OldJoe", v = 1530, d = 0 }, { r = 2, n = "Marcus", v = 1204, d = 1 }, { r = 3, n = nil, v = 980, d = -1 },
            { r = 4, n = "Lena_Wanderer_of_Muldraugh", v = 876, d = 2, t = "s3_top1" }, { r = 5, n = "Ricky", v = 850 } },
        me = { r = 12, v = 640, d = 3 }, count = 40 })
    local seenSent = false
    for _, id in ipairs(ids) do
        W.select(id)
        W.onTick()
        D.Canvas.render(W.pages[id].canvas)
    end
    for _, s in ipairs(T.clientSent) do if s.command == "seen" then seenSent = true end end
    check(#errors == 0, "full-state layouts and canvas render ran clean " .. tostring(errors[1]))
    check(seenSent, "opening daily / achievements with unseen > 0 sends seen")
    check(draws > 100, "canvas issued draw calls (" .. draws .. ")")
    local nav, na = W.nav.groups, W.navAdmin
    local adminId = MQ.Admin and MQ.Admin.id or "admin"
    check(#nav == 2 and nav[1].title == "IGUI_MQ_UI_NavGroupQuests" and nav[1].items[1].id == "daily"
        and nav[2].title == "IGUI_MQ_UI_NavGroupResults" and nav[2].items[1].id == "achievements"
        and not W.nav:has("settings") and not W.nav:has(adminId),
        "W.nav: the titled Quests and Results groups; no Settings or admin row in it")
    check(na ~= nil and na:isVisible() and #na.groups == 1 and na.groups[1].items[1].id == "settings"
        and na.groups[1].items[2].id == adminId, "Settings, then the admin row, in the bottom list W.navAdmin")
    local bal = W.balBtn
    local drawn = {}
    W.balRender({ width = bal.width, height = bal.height,
        drawText = function(_, s, x) drawn[#drawn + 1] = { s = s, x = x } end,
        drawTextRight = function(_, s, x) drawn[#drawn + 1] = { s = s, x = x, right = true } end })
    check(bal ~= nil and bal:isVisible() and W.nav.y == bal.y + bal.height + 8 and bal.title == "" and #drawn == 2
        and drawn[1].s == "IGUI_MQ_UI_Balance" and drawn[1].x == 8 and drawn[2].right and drawn[2].x == bal.width - 8
        and drawn[2].s == D.num(C.balance(C.state)),
        "the balance button sits above the nav: the label on the left, the balance on the right")
    local navBottom = W.nav.y + W.nav.height
    check(na.y > navBottom + 6 and na.y + na.height == W.win.height - 6,
        "W.navAdmin sits at the bottom of the nav column, well below Settings (more than the group gap)")
    W.win:setHeight(navBottom + 20)
    W.layout()
    check(W.win.height == 460 and W.win.minHeight == 460 and na.y + na.height == W.win.height - 6,
        "a window shorter than the nav grows back to its minimum: the bottom list stays on it")
    local baseMin = W.baseMinH
    W.baseMinH = 0   -- a small screen: no 460 floor, the nav column sets the minimum
    W.win:setHeight(navBottom + 20)
    W.layout()
    check(na.y == navBottom + W.ADMIN_GAP and W.win.height == na.y + na.height + 6 and W.win.minHeight == W.win.height,
        "no floor: the window fits the nav column, Settings and admin right under it, on the window")
    W.baseMinH = dh + 50   -- a nav taller than the default (a small screen, the biggest font)
    W.layout()
    W.resetSize()
    check(W.win.height == dh + 50 and not W.resetBtn:isVisible(), "Reset size with a tall nav: the nav's height, no Reset left")
    W.baseMinH = baseMin
    W.win:setHeight(dh)
    W.layout()
    check(na.y + na.height == W.win.height - 6, "and goes back to the bottom when the window grows")
    -- the admin panel itself needs framework Tabs this fake lacks (t_admin_ui.lua drives it); only the nav here
    local admSpec = W.spec(adminId)
    local admShow, admHide = admSpec.onShow, admSpec.onHide
    admSpec.onShow, admSpec.onHide = function() end, function() end
    W.select(adminId)
    check(W.current == adminId and na:getSelected() == adminId and W.nav:getSelected() == nil,
        "selecting Admin marks only the admin list")
    W.select("settings")
    check(na:getSelected() == "settings" and W.nav:getSelected() == nil, "selecting Settings marks only the bottom list")
    na.onSelect(na.target, adminId, na)
    check(W.current == adminId and W.nav:getSelected() == nil, "a click in the admin list goes through Window.select")
    W.nav.onSelect(W.nav.target, "daily", W.nav)
    check(W.current == "daily" and na:getSelected() == nil and W.nav:getSelected() == "daily",
        "a click in the main list clears the admin one")
    admSpec.onShow, admSpec.onHide = admShow, admHide
    check(#errors == 0, "selection across the two lists ran clean " .. tostring(errors[1]))
    local focusedTo = nil
    fake.Focus = { focusControl = function(c) if c:isVisible() then focusedTo = c return true end return false end }
    W.nav:onFocusKey(Keyboard.KEY_END)
    check(W.nav:onFocusKey(Keyboard.KEY_DOWN) == true and focusedTo == na and na.cursor == 1,
        "keyboard / joypad Down on Settings (last row) moves focus to the admin list's first row")
    focusedTo = nil
    check(na:onFocusKey(Keyboard.KEY_UP) == true and focusedTo == W.nav and W.nav.cursor == W.nav:rowCount(),
        "Up on the admin row moves focus back to Settings")
    W.nav.cursor = 1
    focusedTo = nil
    check(W.nav:onFocusKey(Keyboard.KEY_DOWN) == true and W.nav.cursor == 2 and focusedTo == nil,
        "Down inside the main list stays the list's own step")
    check(na:onFocusKey(Keyboard.KEY_DOWN) == true and na.cursor == 2 and focusedTo == nil
        and na:onFocusKey(Keyboard.KEY_DOWN) == false, "Down in the bottom list: Settings to Admin, then its edge")
    W.nav.cursor = 1
    check(W.nav:onFocusKey(Keyboard.KEY_UP) == true and focusedTo == bal, "Up on the first nav row moves focus to the balance button")
    focusedTo = nil
    check(bal:onFocusKey(Keyboard.KEY_DOWN) == true and focusedTo == W.nav and W.nav.cursor == 1,
        "Down on the balance button moves focus to the first nav row")
    bal.onClick(bal.target, bal)
    check(W.current == "exchange", "the balance button opens the Points page")
    C.state.admin = false
    W.onData()
    check(#W.nav.groups == 2 and #na.groups == 1 and #na.groups[1].items == 1 and na.groups[1].items[1].id == "settings"
        and na:isVisible(), "a player's bottom list is Settings alone, still shown")
    W.nav:onFocusKey(Keyboard.KEY_END)
    focusedTo = nil
    check(W.nav:onFocusKey(Keyboard.KEY_DOWN) == true and focusedTo == na,
        "a player: Down on the last nav row moves focus to Settings")
    fake.Focus = nil
    C.state.admin = true
    W.onData()
    local function navHas(id)
        for _, g in ipairs(W.nav.groups) do
            for _, it in ipairs(g.items) do if it.id == id then return true end end
        end
        return false
    end
    check(navHas("exchange"), "Exchange is in the nav while exchange is available")
    local ex0 = C.state.exchange
    C.state.exchange = { available = false, hist = ex0.hist }
    W.onData()
    check(navHas("exchange"), "Exchange stays in the nav while exchange is off but there is history")
    -- the Points page (plan points-sinks 2026-11-12) also stays while any use of points is on: switch them all off
    push("catalog", { rev = 8, packs = {}, overrides = { shop = { swap = { enabled = false }, shield = { enabled = false },
        titles = { enabled = false }, color = { enabled = false } } } })
    C.state.exchange = { available = false }
    W.select("exchange")
    W.onData()
    check(not navHas("exchange") and W.current == "daily",
        "with exchange off, no history and every use of points off the Points entry leaves the nav and the window leaves its page")
    check(not W.balBtn:isVisible() and W.nav.y == W.win:contentTop() + 6, "and the balance button goes with it; the nav moves up")
    push("catalog", { rev = 9, overrides = {}, packs = {} })
    C.state.exchange = ex0
    W.onData()
    check(navHas("exchange") and W.balBtn:isVisible(), "Exchange and the balance button come back when exchange is available again")

    T.section("client UI: player pages - swap ask, thousands separator, pins, prefs cap, import note")
    W.select("daily")
    local dp = W.pages.daily
    MQ.PageDaily.layout(dp)
    local asked = {}
    fake.Dialog = { show = function(o) asked[#asked + 1] = o end }
    local swap1, swap3 = dp.pool.items.q1swap, dp.pool.items.q3swap
    check(swap1 ~= nil and swap1.style == nil and swap3 ~= nil, "swap is a normal (framed) button, not ghost")
    local sent0 = #T.clientSent
    swap1.onClick(swap1.target, swap1)
    check(#asked == 1 and asked[1].danger == true and asked[1].text == "IGUI_MQ_UI_SwapAsk" and #T.clientSent == sent0,
        "a quest with progress asks first (danger dialog) and sends nothing yet")
    asked[1].onResult(true)
    local last = T.clientSent[#T.clientSent]
    check(#T.clientSent == sent0 + 1 and last.command == "swap" and last.args.slot == 1, "confirming sends the swap")
    C.pending[dp.swapRid] = nil   -- no reply in this test: drop the request so no NO_REPLY toast later
    dp.swapRid = nil
    swap3.onClick(swap3.target, swap3)
    last = T.clientSent[#T.clientSent]
    check(#asked == 1 and last.command == "swap" and last.args.slot == 3, "progress 0 swaps without asking")
    C.pending[dp.swapRid] = nil
    dp.swapRid = nil
    check(drew(dp, "pause"), "a grace day carries an icon, not only a color")
    -- the newbie card lists only the steps this server allows: no sleep step with SleepAllowed off (owner 2026-10-29)
    local gtNb = getText
    getText = function(key, ...)
        local s = key
        for i = 1, select("#", ...) do s = s .. "|" .. tostring((select(i, ...))) end
        return s
    end
    MQ.PageDaily.layout(dp)
    local sleepOn = drew(dp, "IGUI_MQ_UI_Count|2|5") and drew(dp, "IGUI_MQ_UI_NewbieStep_5|1")
    T.serverOptions.SleepAllowed = false
    MQ.PageDaily.layout(dp)
    local sleepOff = drew(dp, "IGUI_MQ_UI_Count|2|4") and drew(dp, "IGUI_MQ_UI_NewbieStep_4|1")
        and not drew(dp, "IGUI_MQ_UI_NewbieStep_5|1")
    T.serverOptions.SleepAllowed = true
    getText = gtNb
    MQ.PageDaily.layout(dp)
    check(sleepOn and sleepOff, "newbie card: 5 steps while sleeping is allowed; without it no sleep step and n/4")
    local gtSep = getText
    getText = function(key, ...) if key == "IGUI_MQ_UI_ThousandSep" then return "\194\160" end return gtSep(key, ...) end
    local spaced = D.num(1234567)
    getText = gtSep
    check(spaced == "1\194\160234\194\160567" and D.num(1234567) == "1,234,567" and D.num(1234.5) == "1,234.5",
        "D.num uses IGUI_MQ_UI_ThousandSep (no-break space), comma without the key, decimal point stays")
    local AMs = MQ.AdminModel
    AMs.SEP = "\194\160"
    local amSpaced = AMs.num(1234567)
    AMs.SEP = ","
    check(amSpaced == "1\194\160234\194\160567" and AMs.num(1234567) == "1,234,567", "AM.num uses AM.SEP")
    W.select("settings")
    local sp = W.pages.settings
    sp.draft = { "combat", "farm" }
    MQ.PageSettings.layout(sp)
    check(not drew(sp, "IGUI_MQ_Code_TOO_MANY_PREFS"), "no prefs reason line below the cap")
    sp.draft = { "combat", "farm", "cook" }
    MQ.PageSettings.layout(sp)
    check(drew(sp, "IGUI_MQ_Code_TOO_MANY_PREFS"), "at 3/3 the reason line is drawn under the chips")
    sp.draft = nil

    T.section("client UI: daily page (design 2026-12-12) - today card, pick themes, anchors; weekly without the donation")
    local gtA = getText
    getText = function(key, ...)
        local s = key
        for i = 1, select("#", ...) do s = s .. "|" .. tostring((select(i, ...))) end
        return s
    end
    local st0 = C.state
    W.select("daily")
    -- full state: 1 of 4 done, 3 active, need 3 (Catalog default), no streak.today (an older server): done < need
    MQ.PageDaily.layout(dp)
    check(drew(dp, "IGUI_MQ_UI_TodayDone|1|4") and drew(dp, "IGUI_MQ_UI_TodayNext|2|6")
        and not drew(dp, "IGUI_MQ_UI_TodayCounted|5"), "today: 1 of 4 done; 2 more and the streak becomes 6")
    local days0 = st0.streak.days
    st0.streak.days = 0
    MQ.PageDaily.layout(dp)
    check(drew(dp, "IGUI_MQ_UI_TodayStart|2") and not drew(dp, "IGUI_MQ_UI_TodayNext|2|1"),
        "no streak yet: '2 more to start your streak', never 'your streak 1 days'")
    st0.streak.days = days0
    st0.streak.today = 1   -- the server counted today (week[1] = done)
    MQ.PageDaily.layout(dp)
    check(drew(dp, "IGUI_MQ_UI_TodayCounted|5") and not drew(dp, "IGUI_MQ_UI_TodayNext|2|6"), "today counted: the streak days, no 'n more'")
    st0.streak.today = 6   -- week[6] is empty: not counted yet
    local qs0 = st0.day.quests
    st0.day.quests = { qs0[1], qs0[2], { state = "swapped" }, { state = "expired" } }
    MQ.PageDaily.layout(dp)
    check(drew(dp, "IGUI_MQ_UI_TodayDone|1|2") and not drew(dp, "IGUI_MQ_UI_TodayNext|2|6")
        and not drew(dp, "IGUI_MQ_UI_TodayCounted|5"), "1 active left cannot reach 2 more: no promise; swapped and expired do not count")
    st0.day.quests, st0.streak.today = qs0, nil
    MQ.PageDaily.layout(dp)
    local aq, ash = dp.anchors and dp.anchors.quests, dp.anchors and dp.anchors.shield
    check(dp.pool.items.prefsPick == nil or not dp.pool.items.prefsPick:isVisible(), "themes picked: no Pick themes button")
    check(aq ~= nil and ash ~= nil and aq > D.PAD and ash > aq, "anchors: quests, then shield below it")
    W.select("daily", "quests")
    check(dp.sp.yScroll == -math.max(0, dp.anchors.quests - D.PAD), "W.select(daily, quests) scrolls the quests to the top")
    dp.sp.yScroll = 77
    W.select("daily", "nope")
    check(dp.sp.yScroll == 77, "an anchor the layout did not mark scrolls nothing")
    local prefs0 = st0.prefs
    st0.prefs = nil
    MQ.PageDaily.layout(dp)
    local pick = dp.pool.items.prefsPick
    check(pick ~= nil and pick:isVisible() and drew(dp, "IGUI_MQ_UI_PrefsNone|" .. K.LIMIT.MAX_PREFS .. "|" .. K.LIMIT.PREF_SLOTS),
        "no themes picked: the hint and Pick themes...")
    local selA, selW = {}, W.select
    W.select = function(id, ...) selA[#selA + 1] = { id, ... } return selW(id, ...) end
    pick.onClick(pick.target, pick)
    W.select = selW
    check(#selA == 1 and selA[1][1] == "settings" and selA[1][2] == "prefs" and W.current == "settings",
        "Pick themes... opens Settings at its preferences")
    st0.prefs = prefs0
    W.select("daily")
    st0.hordes = { cur = { id = 3, state = "active", name = "Gas", town = "muldraugh", x = 1, y = 2, size = 30, left = 13,
        mine = 9, joined = 4, wave = 1, waves = 1, endsAt = T.now + 600000 } }
    MQ.PageDaily.layout(dp)
    local hh = dp.pool.items.hordeHud
    check(drew(dp, "IGUI_MQ_Horde_ActiveLine|17|30|4|9") and hh ~= nil and hh.title == "IGUI_MQ_Horde_MuteHud"
        and hh.tooltip == "IGUI_MQ_Horde_MuteTip" and not drew(dp, "IGUI_MQ_Horde_ActiveBody|17|30|9"),
        "an active horde: cleared / size, who joined, my kills; Mute alerts with its hover text")
    st0.hordes = nil
    MQ.PageDaily.layout(dp)
    st0.donate = { on = true, total = 6400, target = 10000, min = 10, mine = 300, n = 42, hp = 3 }
    W.select("weekly")
    local wpA = W.pages.weekly
    check(drew(wpA, "IGUI_MQ_UI_GoalTitle") and not drew(wpA, "IGUI_MQ_UI_Donate") and wpA.pool.items.donate == nil,
        "weekly: the goal card, no donation card (it is on the Hordes page)")
    st0.donate = nil
    getText = gtA
    W.select("daily")
    check(#errors == 0, "daily / weekly redesign ran clean " .. tostring(errors[1]))

    T.section("client UI: per-theme quest list at the bottom of Settings")
    local function opIndex(page, s)
        for i = 1, page.canvas.n do if page.canvas.ops[i].s == s then return i end end
        return nil
    end
    sp.listOpen = nil
    MQ.PageSettings.layout(sp)
    local hi, ni = opIndex(sp, "IGUI_MQ_UI_QuestList"), opIndex(sp, "IGUI_MQ_UI_ModOptionsNote")
    local qb = sp.pool.items.questList
    check(hi ~= nil and ni ~= nil and hi > ni and qb ~= nil and qb.visible and qb.title == "IGUI_MQ_UI_ListShow"
        and not drew(sp, "IGUI_MQ_UI_QuestListRow"), "admin, setting off: the list is the last section, folded")
    check(drew(sp, "IGUI_MQ_UI_QuestListAdminOnly") and opIndex(sp, "IGUI_MQ_UI_QuestListAdminOnly") > hi,
        "while off the admin sees the only-admins note under the heading")
    qb.onClick(qb.target, qb)
    MQ.PageSettings.layout(sp)
    check(sp.listOpen and drew(sp, "IGUI_MQ_UI_QuestListRow") and drew(sp, "IGUI_MQ_UI_QuestListRare")
        and drew(sp, "IGUI_MQ_UI_QuestListCount") and sp.pool.items.questList.title == "IGUI_MQ_UI_ListHide",
        "opened: theme lines with counts, then the quests with points, rare ones marked")
    C.state.admin = false
    MQ.PageSettings.layout(sp)
    check(C.questList() == nil and not drew(sp, "IGUI_MQ_UI_QuestList") and not sp.pool.items.questList.visible,
        "a player sees no list while the setting is off")
    push("catalog", { rev = 2, packs = {}, overrides = { quests = { playerList = true }, difficulty = { mult = 1.6 },
        daily = { pool = { d_kill = { target = { 20, 40 } }, d_kill_melee = { enabled = false } } } } })
    MQ.PageSettings.layout(sp)
    local ql = C.questList()
    check(ql ~= nil and drew(sp, "IGUI_MQ_UI_QuestList") and not drew(sp, "IGUI_MQ_UI_QuestListAdminOnly"),
        "setting on: the player gets the list, without the admins-only note")
    local byTheme = {}
    for _, e in ipairs(ql) do byTheme[e.theme] = e end
    local combat, kill, melee = byTheme.combat, nil, false
    for _, t in ipairs(combat.daily) do
        if t.tid == "d_kill" then kill = t end
        if t.tid == "d_kill_melee" then melee = true end
    end
    check(ql[1].theme == "combat" and #combat.daily == 9 and #combat.weekly == 4 and not melee,
        "theme order; a disabled template leaves the list")
    check(kill and kill.lo == 30 and kill.hi == 65 and kill.pts == 15,
        "ranges come after the admin target override and the difficulty x1.6, on the template step (Quests rollTarget)")
    check(byTheme.tailor.daily[1].rare == true and byTheme.tailor.daily[1].pts == 20, "rare templates carry their higher points")
    push("catalog", { rev = 3, overrides = {}, packs = {} })
    C.state.admin = true
    sp.listOpen = nil
    W.select("records")
    MQ.PageRecords.layout(W.pages.records)
    check(drew(W.pages.records, "IGUI_MQ_UI_ImportNote"), "records page draws the import note")

    T.section("client UI: the shared title list and My titles on Records (plan r13)")
    local function rowOf(rows, id)
        for _, r in ipairs(rows) do if r.id == id then return r end end
        return nil
    end
    local rows = D.titleSources(C.defs().allAch, C.defs().cfg, 3)
    local axe, unarmed = rowOf(rows, "skill_axe_4"), rowOf(rows, "h_unarmed")
    check(axe and axe.group == "skill" and axe.cond == "IGUI_MQ_UI_TitleCond" and not axe.custom and not axe.off and axe.hint == nil,
        "an achievement title: its category, the tier condition, no flags")
    check(unarmed and unarmed.group == "hidden" and unarmed.cond == "IGUI_MQ_UI_TitleCondOne" and unarmed.hint ~= nil,
        "a hidden achievement's title carries the hint the players see")
    check(rowOf(rows, "streak_30").group == "other" and rowOf(rows, "newbie").group == "other"
        and rowOf(rows, "s3_top1").group == "season" and rowOf(rows, "s3_first_kills") ~= nil
        and rowOf(rows, "s3_first_points") == nil and rowOf(rows, "s3_first_skill_total") == nil,
        "streak, newbie and this season's titles; no board-first for the points board or a total-only board")
    -- h_unarmed (hidden, not unlocked by this player) given the newbie title's id: an admin may reuse a text
    push("catalog", { rev = 4, overrides = { achievements = { skill_axe = { enabled = false, titles = { [4] = "Axeman" } },
        h_unarmed = { titles = { [1] = "newbie" } } }, rewards = { firstTitles = false } }, packs = {} })
    rows = D.titleSources(C.defs().allAch, C.defs().cfg, 3)
    local renamed = rowOf(rows, "Axeman")
    check(C.defs().achById.skill_axe == nil and renamed and renamed.off and renamed.custom and renamed.alt == "skill_axe_4"
        and rowOf(rows, "s3_first_kills").off and not rowOf(rows, "s3_top1").off,
        "switched off and renamed: still listed, flagged, with the default id; board-first titles off with the switch")
    check(D.seasonTitle("s1_first_gone_board", C.defs().cfg) == nil and D.seasonTitle("s1_top3", C.defs().cfg) ~= nil,
        "a board-first title of a board no longer defined (a removed pack) has no source row")
    local st = C.state
    local st0 = { titles = st.titles, titleAt = st.titleAt, title = st.title }
    st.titles = { "newbie", "s3_top1", "skill_axe_4", "s1_first_kills", "gone_title" }
    st.titleAt = { s3_top1 = now - 1000, s1_first_kills = now - 5000 }
    st.title = "skill_axe_4"
    local rp = W.pages.records
    MQ.PageRecords.layout(rp)
    local order = { "IGUI_MQ_Title_season_top1", "IGUI_MQ_Title_season_first_kills", "IGUI_MQ_Title_skill_axe_4",
        "IGUI_MQ_Title_newbie", "IGUI_MQ_Title_gone_title" }
    local prev, sorted = 0, true
    for _, s in ipairs(order) do
        local i = opIndex(rp, s)
        if i == nil or i <= prev then sorted = false end
        prev = i or prev
    end
    check(sorted, "My titles: newest first, then the ones without a time in catalog order, an unknown one last")
    check(drew(rp, "IGUI_MQ_UI_MyTitles") and drew(rp, "IGUI_MQ_UI_DateYMD") and drew(rp, "IGUI_MQ_UI_TitleEarly")
        and drew(rp, "IGUI_MQ_UI_TitleWorn") and drew(rp, "IGUI_MQ_UI_TitleNoSource"),
        "dates with the year, early for no time, the worn one marked, a removed source said so")
    check(drew(rp, "IGUI_MQ_UI_TitleCondNewbie") and not drew(rp, "IGUI_MQ_UI_TitleCondOne"),
        "a title id shared with a hidden achievement the player has not unlocked shows the reached source, not the secret")
    check(opIndex(rp, "IGUI_MQ_UI_MyTitles") < opIndex(rp, "IGUI_MQ_UI_Balance"), "the list sits above the points card")
    st.achv.h_unarmed = 1
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_TitleCondOne"), "once the player unlocked that hidden achievement, it is the source shown")
    st.achv.h_unarmed = nil
    st.titles = {}
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_MyTitlesEmpty"), "no titles: the box says how to get one")
    -- owner 2026-10-27: the recorded source (state.titleSrc) names the condition after the admin renamed the title
    -- twice (the default-id fallback only covers one rename)
    push("catalog", { rev = 6, overrides = { achievements = { skill_axe = { titles = { [4] = "Axe B" } } } }, packs = {} })
    st.titles, st.titleAt, st.title = { "Axe A" }, {}, nil
    st.titleSrc = { ["Axe A"] = "a:skill_axe:4" }
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_TitleCond") and not drew(rp, "IGUI_MQ_UI_TitleNoSource"),
        "a title renamed twice since the grant: the recorded source gives its condition")
    st.titles, st.titleSrc = { "Old streak" }, { ["Old streak"] = "streak:30" }
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_TitleCondStreak") and not drew(rp, "IGUI_MQ_UI_TitleNoSource"),
        "a renamed streak title: the recorded source gives its condition")
    st.titles, st.titleSrc = { "Old rookie" }, { ["Old rookie"] = "newbie" }
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_TitleCondNewbie") and not drew(rp, "IGUI_MQ_UI_TitleNoSource"),
        "a renamed newbie title: the recorded source gives its condition")
    st.titles = { "Old lead", "Old hold" }
    st.titleSrc = { ["Old lead"] = "horde:top:5", ["Old hold"] = "horde:hold:5" }
    MQ.PageRecords.layout(rp)
    check(rowOf(rows, "horde_top").group == "horde" and rowOf(rows, "horde_hold").group == "horde"
        and drew(rp, "IGUI_MQ_UI_TitleCondHordeTop") and drew(rp, "IGUI_MQ_UI_TitleCondHordeHold")
        and not drew(rp, "IGUI_MQ_UI_TitleNoSource"), "both single-horde title conditions in the catalog and on Records")
    st.titles, st.titleSrc = { "Unknown" }, { Unknown = "horde:other:5" }
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_TitleNoSource"), "an unknown horde source is not a challenge title")
    st.titleSrc = nil
    -- owner 2026-10-27: an override replaces the whole titles map, so a cleared tier grants (and lists) no title
    push("catalog", { rev = 7, overrides = { achievements = { skill_axe = { titles = {} } } }, packs = {} })
    check(C.defs().achById.skill_axe.titles[4] == nil
        and rowOf(D.titleSources(C.defs().allAch, C.defs().cfg, 3), "skill_axe_4") == nil,
        "a tier title cleared in the editor: no title on that tier")
    st.titles, st.achv.skill_axe = { "skill_axe_4" }, 4
    MQ.PageRecords.layout(rp)
    check(drew(rp, "IGUI_MQ_UI_TitleCond") and not drew(rp, "IGUI_MQ_UI_TitleNoSource"),
        "a default title held from before titleSrc, its tier since cleared: the reached tier still names it")
    st.achv.skill_axe = nil
    st.titles, st.titleAt, st.title = st0.titles, st0.titleAt, st0.title
    push("catalog", { rev = 5, overrides = {}, packs = {} })

    T.section("client UI: the player Hordes page (design r12)")
    check(not MQ.PageHordes.shown(), "no hordes part: the page is not in the nav")
    local PA = MQ.PageAchievements
    local function hordeCat(defs)
        for _, c in ipairs(PA.categories(defs)) do if c == "horde" then return true end end
        return false
    end
    local _, allN = PA.counts(C.defs(), {})
    local _, offN = PA.counts(PA.visible(C.defs()), {})
    check(hordeCat(C.defs()) and not hordeCat(PA.visible(C.defs())) and offN == allN - 5,
        "hordes off: the achievements page leaves out the horde category and its 5 from the count")
    C.state.hordes = { on = true }
    check(MQ.PageHordes.shown(), "on: the page is in the nav")
    check(hordeCat(PA.visible(C.defs())), "on: the horde achievements are listed")
    -- SleepAllowed off: nobody can sleep, so the two sleep achievements leave the page (owner 2026-10-29)
    local function listed(defs, id)
        for _, a in ipairs(defs.achievements) do if a.id == id then return true end end
        return false
    end
    local _, sleepOnN = PA.counts(PA.visible(C.defs()), {})
    T.serverOptions.SleepAllowed = false
    local noSleep = PA.visible(C.defs())
    local _, sleepOffN = PA.counts(noSleep, {})
    local earned = PA.visible(C.defs(), { sleep_indoor = 2 })
    T.serverOptions.SleepAllowed = true
    check(not listed(noSleep, "sleep_indoor") and not listed(noSleep, "h_outdoor_sleep") and listed(noSleep, "zombie_kills")
        and sleepOffN == sleepOnN - 2 and listed(PA.visible(C.defs()), "sleep_indoor"),
        "sleeping off: the achievements page leaves out the two sleep achievements and their 2 from the count")
    check(listed(earned, "sleep_indoor") and not listed(earned, "h_outdoor_sleep"),
        "sleeping off: a sleep achievement the player already unlocked stays on the page")
    -- NoFire on an MP server: no fire starts, so the corpse achievement says bury only (owner 2026-10-29)
    local corpses = C.defs().achById.corpses
    local plainDesc = D.achDesc(corpses, 1)
    T.serverOptions.NoFire = true
    local buryDesc = D.achDesc(corpses, 1)
    T.serverOptions.NoFire = nil
    check(plainDesc == "IGUI_MQ_AchDesc_corpses" and buryDesc == "IGUI_MQ_AchDesc_corpses_bury",
        "the corpse achievement says burn or bury, and bury only under NoFire")
    local gtH = getText
    getText = function(key, ...)
        local s = key
        for i = 1, select("#", ...) do s = s .. "|" .. tostring((select(i, ...))) end
        return s
    end
    push("records", { rows = { { stat = "horde.joined", season = 2, life = 0, total = 12 }, { stat = "horde.kills", season = 5, life = 0, total = 214 } },
        points = { season = 640, total = 1240, balance = 840 },
        hordes = { { id = 9, name = "Gas", state = "success", endedAt = now - 3600000, waves = 3, cleared = 3, spawned = 30, killed = 30, mine = 18, got = 72 },
            { id = 8, name = "School", state = "failed", why = "time", endedAt = now - 86400000, waves = 1, cleared = 0, spawned = 20, killed = 12, mine = 0, got = 0 },
            { id = 6, name = "Mall", state = "failed", why = "time", endedAt = now - 90000000, waves = 3, cleared = 2, spawned = 90, killed = 80, mine = 5, got = 20 },
            { id = 7, name = "Clinic", state = "cancelled", endedAt = now - 2 * 86400000, spawned = 0, killed = 0, mine = 0, got = 0 } } })
    W.select("hordes")
    local hp = W.pages.hordes
    MQ.PageHordes.layout(hp)
    check(drew(hp, "IGUI_MQ_UI_HordesNone") and drew(hp, "12") and drew(hp, "214") and drew(hp, "0"),
        "no horde now: the note; the tiles show the all-time totals, 0 for a stat never counted")
    check(drew(hp, "IGUI_MQ_UI_HordeRes_success|3|3") and drew(hp, "18") and drew(hp, "+72"), "a win: waves cleared n/n, my kills, +points")
    check(drew(hp, "IGUI_MQ_UI_HordeRes_failed|IGUI_MQ_Admin_HordeWhy_time") and drew(hp, "IGUI_MQ_UI_HordeAbsent"),
        "a one-wave fail without me: the reason and Absent")
    check(drew(hp, "IGUI_MQ_UI_HordeRes_failedWave|3|IGUI_MQ_Admin_HordeWhy_time|2") and drew(hp, "+20"),
        "a fail in wave 3 of 3: the wave, the reason and the 2 cleared waves; their points")
    check(drew(hp, "IGUI_MQ_UI_HordeRes_cancelled") and drew(hp, "IGUI_MQ_UI_HordesNote"), "a cancel; the note under the list")
    C.state.hordes = { on = true, cur = { id = 10, name = "Gas", x = 10620, y = 9810, state = "announced", kinds = {}, startMs = now + 600000 },
        last = { id = 11, name = "Gas", state = "success", endedAt = now - 60000, spawned = 4, killed = 4, mine = 0 } }
    local function asked()
        local n = 0
        for _, m in ipairs(T.clientSent) do if m.command == "records" then n = n + 1 end end
        return n
    end
    C.recordsSentAt = nil
    T.advance(1000)   -- clear of the request the page made when it opened
    local before = asked()
    MQ.PageHordes.layout(hp)
    check(drew(hp, "IGUI_MQ_Horde_Title_soon|Gas") and not drew(hp, "IGUI_MQ_UI_HordesNone"), "a warned horde: the daily page banner on top")
    check(asked() == before + 1, "a result newer than the list: the records are asked again")
    MQ.PageHordes.layout(hp)
    push("records", { rows = {}, points = { season = 640, total = 1240, balance = 840 }, hordes = {} })
    T.advance(1000)
    MQ.PageHordes.layout(hp)
    C.onTick()
    check(asked() == before + 1, "asked once for that result")
    check(drew(hp, "IGUI_MQ_UI_HordesEmpty") and drew(hp, "0"), "no result yet: the empty line; the tiles read 0")
    getText = gtH
    C.state.hordes = nil
    W.select("daily")

    T.section("client UI: leaderboard focus walks my card -> rank 1 -> 50")
    local long = "Lena_Wanderer_of_Muldraugh_and_the_Whole_County"
    local rows50 = {}
    for r = 1, 50 do
        rows50[r] = { r = r, n = (r == 4) and long or (r ~= 5 and r ~= 6 and ("p" .. r) or nil), v = 2000 - r, d = 0,
            t = (r == 4) and "s3_top1" or nil, a = (r == 5) and "Mei" or nil }
    end
    push("board", { board = "points", period = "season", status = "ok", season = { no = 3, endsAt = now + 86400000 },
        at = now, rows = rows50, me = { r = 57, v = 640, d = 3 }, count = 80 })
    W.select("boards")
    W.onTick()
    local rk = W.pages.boards.ranks
    check(rk ~= nil and rk.visible and rk._focusKind == "button" and rk.wantMouseEvents == false,
        "ranks are one focus target that lets the mouse through")
    check(#rk.stops == 51 and rk.cursor == 1 and rk.stops[1].rank == 57 and rk.stops[2].rank == 1 and rk.stops[3].rank == 2
        and rk.stops[4].rank == 3, "stops: my card (above the podium) first, then rank 1, 2, 3")
    local fx, fy, fw, fh = rk:focusRect()
    check(fx ~= nil and fw > 0 and fh > 0, "focus ring framed on the current stop")
    check(rk:onFocusKey(Keyboard.KEY_UP) == false, "Up on my card hands focus to the previous target")
    for _ = 1, 4 do rk:onFocusKey(Keyboard.KEY_DOWN) end
    check(rk.stops[rk.cursor].rank == 4 and string.find(rk:focusLabel(), long, 1, true) ~= nil
        and string.find(rk:focusLabel(), "IGUI_MQ_UI_TitleBracket", 1, true) ~= nil,
        "the truncated long name gets its full name and title in the focus caption")
    rk:onFocusKey(Keyboard.KEY_DOWN)
    local l5 = rk:focusLabel()
    rk:onFocusKey(Keyboard.KEY_DOWN)
    check(string.find(l5, "IGUI_MQ_UI_AnonReal", 1, true) ~= nil
        and string.find(rk:focusLabel(), "IGUI_MQ_UI_Anonymous", 1, true) ~= nil,
        "an anonymous row shows the real name only when the reply carries it (admins)")
    local steps = 0
    while rk.stops[rk.cursor].rank ~= 50 and steps < 100 do
        rk:onFocusKey(Keyboard.KEY_DOWN)
        steps = steps + 1
    end
    check(rk.stops[rk.cursor].rank == 50 and W.pages.boards.sp.scrolledTo == rk, "Down walks to rank 50 and scrolls to it")
    check(rk:onFocusKey(Keyboard.KEY_DOWN) == false, "Down on rank 50 hands focus to the next target")
    check(rk:onFocusKey(Keyboard.KEY_HOME) and rk.cursor == 1 and rk:onFocusKey(Keyboard.KEY_END) and rk.cursor == 51,
        "Home / End jump to the first / last stop")
    rk:onFocusKey(Keyboard.KEY_HOME)
    rk:onFocusKey(Keyboard.KEY_DOWN)
    check(rk:onFocusKey(Keyboard.KEY_UP) and rk.stops[rk.cursor].rank == 57, "Up on rank 1 goes back to my card")
    check(#errors == 0, "leaderboard with 50 rows ran clean " .. tostring(errors[1]))

    T.section("client UI: board states")
    local BP = W.pages.boards
    for _, st in ipairs({ "error", "empty", "loading" }) do
        local e = C.board("points", "season")
        e.status = st
        if st == "loading" then e.data = nil end
        W.select("boards")
        BP.dirty = true
        W.onTick()
    end
    local PB = MQ.PageBoards
    PB.onPeriod(BP, { internal = "rewards" })
    W.onTick()
    PB.onCat(BP, { internal = "combat" })
    W.onTick()
    check(#errors == 0, "board error / empty / loading / rewards / category layouts ran clean " .. tostring(errors[1]))

    T.section("client UI: exchange dialog")
    local X = MQ.ExchangeDialog
    X.open()
    check(X.visible() and X.text == "100", "opens with the default amount (min(100, max))")
    X.onText("30")
    X.onSubmit()
    local ex = T.clientSent[#T.clientSent]
    check(ex.command == "exchange" and ex.args.amount == 30 and X.phase == "held", "submit sends exchange and shows held")
    push("result", { ok = true, code = "OK", command = "exchange", requestId = ex.args.requestId, state = "queued", coins = 30 })
    check(X.phase == "queued", "queued result shown")
    C.state.spendSeq = 7
    X.open()
    X.onText("20")
    X.onSubmit()
    local ex2 = T.clientSent[#T.clientSent]
    T.advance(10000)
    T.tick(6)
    check(X.phase == "noreply", "no reply -> ask again state")
    check(ex2.args.seq == 7, "the exchange names the state's spendSeq")
    C.state.spendSeq = 8   -- the first packet did run: its state comes while the dialog says no reply
    X.onSubmit()
    check(T.clientSent[#T.clientSent].args.requestId == ex2.args.requestId, "ask again reuses the requestId")
    check(T.clientSent[#T.clientSent].args.seq == 7, "ask again is the same packet: the spendSeq of the first send, not the state's now")
    -- the server says what that exchange became (Exchange.made), long after its result cache forgot the packet
    push("result", { ok = true, code = "OK", command = "exchange", requestId = ex2.args.requestId, replay = true, state = "paid", coins = 20 })
    check(X.phase == "paid" and X.result.coins == 20, "asked again: the server's answer for that exchange is shown")
    do
        local gt, wrap = getText, fake.Text.wrap
        local amount, title = string.rep("A", 52), string.rep("B", 70)
        getText = function(key, ...)
            if key == "IGUI_MQ_UI_ExArrowCoins" then return amount end
            if key == "IGUI_MQ_UI_ExPaid" then return title end
            if key == "IGUI_MQ_UI_ExPaidBody" then return "balance" end
            return gt(key, ...)
        end
        fake.Text.wrap = function(s, w)
            local n = math.floor(w / 7)
            if #s > n then return { s:sub(1, n), s:sub(n + 1) } end
            return { s }
        end
        X.layout()
        getText, fake.Text.wrap = gt, wrap
        local coins, lines, body = nil, {}, nil
        for i = 1, X.canvas.n do
            local op = X.canvas.ops[i]
            if op.s == amount then coins = op end
            if type(op.s) == "string" and op.s:match("^B+$") then lines[#lines + 1] = op end
            if op.s == "balance" then body = op end
        end
        check(coins and coins.y + X.win:contentTop() >= X.field.y + X.field.height
            and coins.x + D.textW(coins.s) <= X.win.width, "long conversion goes below the field, inside the window")
        check(#lines == 2 and lines[1].s .. lines[2].s == title and lines[2].y >= lines[1].y + D.fontH()
            and body and body.y >= lines[2].y + D.fontH() and X.pool.items.submit.y >= X.win:contentTop() + body.y + D.fontH(),
            "the entire wrapped success title fits above the balance and Close")
    end
    -- STALE: the request made no exchange (first send or asked again); nothing in the log the client shows changes that
    X.open()
    X.onText("20")
    X.onSubmit()
    local ex3 = T.clientSent[#T.clientSent]
    push("result", { ok = false, code = "STALE", command = "exchange", requestId = ex3.args.requestId })
    C.state.exchange.hist = { { at = C.serverNow() + 500, amount = 20, coins = 20, state = "paid" } }
    X.layout()
    check(X.phase == "error" and X.code == "STALE", "STALE stays not done, whatever other exchange of that amount the log has")
    -- a reply is for the dialog that sent it: closed and opened again, the old request's answer does not touch it
    X.open()
    X.onText("20")
    X.onSubmit()
    local ex4 = T.clientSent[#T.clientSent]
    X.close()
    X.open()
    push("result", { ok = false, code = "STALE", command = "exchange", requestId = ex4.args.requestId })
    X.layout()
    check(X.phase == "input" and X.code == nil and #errors == 0, "an old request's reply leaves the reopened dialog alone " .. tostring(errors[1]))
    X.close()
    C.state.spendSeq = nil   -- the states pushed below carry none
    D.Canvas.render(X.canvas)
    check(#errors == 0, "exchange layouts ran clean " .. tostring(errors[1]))

    T.section("client UI: toasts and close")
    push("toast", { kind = "achv", id = a2.id, tier = 3, pts = 30 })
    push("toast", { kind = "broadcast", who = "OldJoe", id = a2.id, tier = 4, titleId = "s3_top1" })
    check(#toasts == 2 and toasts[1].title ~= nil, "toasts go to the framework Toast")
    W.close()
    local off = false
    for _, s in ipairs(T.clientSent) do if s.command == "watch" and s.args.on == false then off = true end end
    check(off and not W.visible(), "closing sends watch off")

    T.section("client UI: tracker panel")
    local Hd = MQ.Hud
    local inv = { shown = true, x = 200 }
    function inv:isVisible() return self.shown end
    function inv:getX() return self.x end
    function inv:getRight() return self.x + 640 end
    function inv:getY() return 0 end
    function inv:titleBarHeight() return 17 end
    getPlayerData = function() return { playerInventory = inv } end
    local _, yUnder = Hd.defaultXY()
    inv.shown = false
    local _, yFree = Hd.defaultXY()
    inv.shown, inv.x = true, 900
    local _, yAside = Hd.defaultXY()
    check(yUnder == 23 and yFree == 10 and yAside == 10,
        "the panel starts below the vanilla inventory's title bar only when it would run under it")
    getPlayerData = function() end
    push("delta", { pins = { "d1", "w1" } })
    local hp = Hd.panel
    check(hp ~= nil and hp:isVisible() and #hp.rows == 2 and #errors == 0,
        "pins with the window closed: the panel shows a row for each")
    hp:render()
    local h1 = hp.hits[1]
    Hd.onMouseDown(hp, h1.xx + 2, h1.y0 + 2)
    local unpin = T.clientSent[#T.clientSent]
    check(unpin.command == "pin" and unpin.args.id == "d1" and unpin.args.on == false, "a row's x unpins it")
    local fullH = hp.height
    Hd.onMouseDown(hp, hp.width - 10, 4)
    check(hp.collapsed and hp.height < fullH and hp.height <= Hd.titleH() + Hd.PAD, "the arrow folds the panel to its title row")
    Hd.onMouseDown(hp, hp.width - 10, 4)
    check(not hp.collapsed and hp.height == fullH, "and opens it again")

    T.section("client UI: tracker panel width follows its rows (plan hud-width, user 2026-10-29)")
    local gtFit, nameLen = getText, 2
    getText = function(key, a, b)   -- short texts, real counts (12/20 and 72/150 differ), names nameLen long
        if key == "IGUI_MQ_UI_Progress" then return tostring(a) .. "/" .. tostring(b) end
        return string.sub(key, 1, 10) == "IGUI_MQ_Q_" and string.rep("n", nameLen) or "ab"
    end
    local function widthFor(n)
        nameLen = n
        Hd.onData()
        return hp.width
    end
    local wFloor, w30, w31 = widthFor(2), widthFor(30), widthFor(31)
    local whole, ends, countL = true, {}, math.huge
    for _, r in ipairs(hp.rows) do
        local drawn = false
        for i = 1, hp.n do if hp.ops[i].s == r.name then drawn = true end end
        whole = whole and drawn
    end
    for i = 1, hp.n do
        local o = hp.ops[i]
        if o.k == 8 and o.c == hp.theme.colors.well then ends[#ends + 1] = o.x + o.w end
        if o.k == 4 and string.find(tostring(o.s), "^%d+/%d+$") then countL = math.min(countL, o.x - o.w) end
    end
    check(wFloor == Hd.minWidth() and w30 > wFloor and w31 == w30 + 7 and w31 < Hd.width() and whole,
        "short rows: the floor (12 x font); a longer name widens the panel by its own width, shown in full, under H.width()")
    check(#ends == 2 and ends[1] == ends[2] and ends[1] + 8 == countL, "every bar ends 8 px left of the widest count")
    check(widthFor(200) == Hd.width(), "a name too long for any width: the cap, H.width()")
    hp.x = 1500   -- the player moved it to the right half
    local right = hp.x + hp.width
    check(widthFor(30) == w30 and hp.x + hp.width == right, "in the right half a narrower panel keeps its right edge")
    hp.x = 100
    check(widthFor(31) == w31 and hp.x == 100, "in the left half it keeps its left edge")

    T.section("client UI: tracker panel right edge sets the widest it gets (plan hud-width)")
    local mx, gy = 0, Hd.titleH() + 4
    hp.getMouseX = function() return mx end
    isMouseButtonDown = function() return true end
    T.advance(1000)
    Hd.onMouseDown(hp, hp.width - 2, gy)
    mx = 198
    hp:onMouseMove(0, 0)
    hp:onMouseUp(mx, gy)
    check(hp.maxW == 200 and hp.width == 200 and hp.sizing == nil, "a drag on the right edge: the cap follows the mouse")
    check(widthFor(2) == wFloor and widthFor(30) == 200, "under the cap the panel still fits its rows")
    local ini = {}
    hp:SaveLayout(Hd.LAYOUT_KEY, ini)
    for k, v in pairs(ini) do ini[k] = tostring(v) end   -- layout.ini gives strings back
    ini.moved = "true"
    local fresh = getmetatable(hp):new(0, 0, Hd.width(), 10)
    fresh:RestoreLayout(Hd.LAYOUT_KEY, ini)
    check(fresh.maxW == 200 and fresh.width == 200 and fresh.x == hp.x, "the cap and the width go to layout.ini and come back")
    T.advance(1000)
    Hd.onMouseDown(hp, hp.width - 2, gy)
    hp:onMouseUp(mx, gy)
    T.advance(200)
    Hd.onMouseDown(hp, hp.width - 2, gy)
    check(hp.maxW == nil and hp.width == w30 and hp.sizing == nil, "a double click on the edge: the automatic width again")
    T.advance(1000)
    Hd.onMouseDown(hp, hp.width - 2, gy)
    mx = 40
    hp:onMouseMove(0, 0)
    local held = hp.width
    mx = 2000
    hp:onMouseMove(0, 0)
    local past = hp.maxW
    isMouseButtonDown = function() return false end
    hp:onMouseMove(0, 0)
    check(held == Hd.minWidth() and past == nil and hp.width == w30 and hp.sizing == nil,
        "a drag stops at 12 x font; past H.width() it is automatic again; a release the panel missed ends the drag")
    hp.getMouseX, isMouseButtonDown = nil, nil

    T.section("client UI: tracker panel key (MinidoracatQuest_Hud, unbound by default)")
    local kb = keyBinding
    keyBinding = {}
    E.initBinds()
    local hudBind = nil
    for _, b in ipairs(keyBinding) do if b.value == E.BIND_HUD then hudBind = b end end
    keyBinding = kb
    local coreFn = getCore
    getCore = function()
        local c = coreFn()
        c.getKey = function(_, bind) return bind == E.BIND_HUD and 44 or 0 end
        return c
    end
    E.onKeyPressed(44)
    local folded = hp.collapsed and hp.height <= Hd.titleH() + Hd.PAD
    E.onKeyPressed(44)
    local opened = not hp.collapsed
    hp:setVisible(false)
    E.onKeyPressed(44)
    check(hudBind ~= nil and hudBind.key == 0 and folded and opened and not hp.collapsed,
        "registered unbound; the key folds the panel and opens it again, and does nothing while it is hidden")
    hp:setVisible(true)
    getCore = coreFn

    T.section("client UI: tracker panel background opacity (HudOpacity, 50-100)")
    local optVal, opts = 50, E.options
    E.options = { getOption = function(_, id)   -- tick boxes: nil reads as on
        if id == "HudOpacity" then return { getValue = function() return optVal end } end
    end }
    local function bgAlpha()
        for i = 1, hp.n do if hp.ops[i].k == 1 then return hp.ops[i].c.a end end
    end
    local function drawn()
        local d0 = draws
        D.renderOps(hp)
        return draws - d0
    end
    E.applyOptions()
    local a50, shadow50, drawn50 = bgAlpha(), hp.textShadow, drawn()
    optVal = 999   -- a hand-edited ModOptions.ini
    E.applyOptions()
    local aHigh = bgAlpha()
    optVal = 80
    E.applyOptions()
    check(a50 == 0.5 and shadow50 and aHigh == 1 and bgAlpha() == 0.8 and not hp.textShadow and drawn() < drawn50,
        "50 %: a 0.5 background and every text drawn again as its shadow; over 100 held to 1; 80 % (the default): none")
    E.options = opts
    getText = gtFit
    Hd.onData()
    W.open("daily")
    check(hp:isVisible(), "the panel stays while the main window is open")
    W.close()
    ISUIHandler = { allUIVisible = false }
    Hd.sync()
    check(not hp:isVisible(), "hidden while V hides the UI")
    ISUIHandler = nil
    W.open("daily")
    push("delta", { pins = { "d1", "d2", "d3", "d4", "w1" } })
    W.onTick()
    check(hp:isVisible() and #hp.rows == 5, "a pin made with the window open shows in the panel at once")
    local dchip = W.pages.daily.pool.items.q1pin
    W.select("achievements")
    W.onTick()
    local achChip = nil
    for key, el in pairs(W.pages.achievements.pool.items) do
        if string.sub(key, 1, 4) == "pin:" and el.visible then achChip = el end
    end
    check(dchip and dchip.active and dchip.enabled ~= false and achChip and achChip.enabled ~= false
        and achChip.tooltip == "IGUI_MQ_Code_TOO_MANY_PINS",
        "five pinned: every Track chip stays enabled (focusable); the unpinned ones say why on hover")
    W.close()
    push("delta", { pins = {} })
    check(not hp:isVisible() and #errors == 0, "nothing pinned: no panel")

    -- design 2026-12-12: what a draw op with text s looks like (substring; getText here is the key|args fake)
    local function drewS(page, s)
        for i = 1, page.canvas.n do
            local o = page.canvas.ops[i]
            if o.s and string.find(tostring(o.s), s, 1, true) then return o end
        end
        return nil
    end

    T.section("client UI: leaderboard my card above the podium; period tabs")
    local rows10 = {}
    for r = 1, 10 do rows10[r] = { r = r, n = "p" .. r, v = 2000 - r * 10, d = 0 } end
    push("board", { board = "points", period = "season", status = "ok", season = { no = 3, endsAt = C.serverNow() + 86400000 },
        at = C.serverNow(), rows = rows10, me = { r = 5, v = 1950, d = 1 }, count = 10 })
    W.select("boards")
    W.onTick()
    local BPc = W.pages.boards
    BPc.ptab, BPc.cat, BPc.boardOf = "season", nil, {}
    MQ.PageBoards.layout(BPc)
    MQ.PageBoards.layout(BPc)
    local card, podium1 = drewS(BPc, "IGUI_MQ_UI_BoardMeRank"), nil
    for i = 1, BPc.canvas.n do
        if BPc.canvas.ops[i].s == "1" then podium1 = BPc.canvas.ops[i] end
    end
    check(card ~= nil and drewS(BPc, "IGUI_MQ_UI_BoardGap") ~= nil and podium1 ~= nil and card.y < podium1.y,
        "my card (rank, gap to the one above) sits above the podium")
    check(BPc.ranks.stops[1].rank == 5 and BPc.ranks.stops[2].rank == 1, "focus: my card, then rank 1")
    rows10[1] = { r = 1, n = "me", v = 3000 }
    push("board", { board = "points", period = "season", status = "ok", rows = rows10, me = { r = 1, v = 3000, d = 0 }, count = 10,
        at = C.serverNow() })
    MQ.PageBoards.layout(BPc)
    check(drewS(BPc, "IGUI_MQ_UI_BoardMeRank") ~= nil and drewS(BPc, "IGUI_MQ_UI_BoardGap") == nil, "rank 1: no gap line")
    push("board", { board = "points", period = "season", status = "ok", rows = rows10, count = 10, at = C.serverNow() })
    MQ.PageBoards.layout(BPc)
    check(drewS(BPc, "IGUI_MQ_UI_BoardNotRanked") ~= nil and drewS(BPc, "IGUI_MQ_UI_BoardGap") == nil
        and BPc.ranks.stops[1].rank == 1, "not ranked: the card says so, no gap, focus starts on rank 1")
    BPc.ptab = "total"
    MQ.PageBoards.layout(BPc)
    check(BPc.period == "total" and BPc.view == "board", "the Total tab switches the period")
    BPc.ptab = "rewards"
    MQ.PageBoards.layout(BPc)
    check(BPc.view == "rewards", "the Season rewards tab opens the rewards view")
    BPc.ptab = "season"
    MQ.PageBoards.layout(BPc)
    MQ.PageBoards.layout(BPc)
    local cwB = BPc.sp.contentWidth
    BPc.sp.contentWidth = function() return 180 end
    MQ.PageBoards.layout(BPc)
    BPc.sp.contentWidth = cwB
    check(#errors == 0, "leaderboard card and tabs ran clean at 180 px " .. tostring(errors[1]))
    -- the Tabs strip wider than the page (long translation, big font): a row of chips with the same ids
    local strip = BPc.pool.items.period
    strip.width = 2000
    MQ.PageBoards.layout(BPc)
    local cTotal, cSeason = BPc.pool.items["period:total"], BPc.pool.items["period:season"]
    check(strip.visible == false and cTotal ~= nil and cTotal.visible and cSeason.active == true and cTotal.active ~= true,
        "too wide: the strip hides, a chip per tab, the selected one lit")
    BPc.sp.yScroll = -120
    cTotal.onClick(cTotal.target, cTotal)
    MQ.PageBoards.layout(BPc)
    check(BPc.ptab == "total" and BPc.period == "total" and BPc.pool.items["period:total"].active == true
        and BPc.sp.yScroll == 0, "a chip switches the period like the tab, lit, back at the top")
    strip.width = 80
    BPc.ptab = "season"
    MQ.PageBoards.layout(BPc)
    MQ.PageBoards.layout(BPc)
    check(strip.visible ~= false and BPc.pool.items["period:season"].visible == false and BPc.period == "season",
        "wide again: the strip back, the chips gone")

    T.section("client UI: rules.achvNoRank is said on this season's overall board and the achievements page only")
    do
        local LINE, NOTE, BODY = "IGUI_MQ_UI_AchvNoRank", "IGUI_MQ_UI_BoardEmptyNoAchv", "IGUI_MQ_UI_BoardEmptyBody"
        local function board(ptab, id)
            BPc.ptab, BPc.boardOf = ptab, {}
            if id then
                for _, b in ipairs(C.defs().boards) do if b.id == id then BPc.cat = b.cat BPc.boardOf[b.cat] = id end end
            else
                BPc.cat = nil
            end
            MQ.PageBoards.layout(BPc)
            MQ.PageBoards.layout(BPc)
            return drewS(BPc, LINE) ~= nil
        end
        local function achvPage()
            MQ.PageAchievements.layout(W.pages.achievements)
            return drewS(W.pages.achievements, LINE) ~= nil
        end
        W.select("achievements")
        W.onTick()
        check(not board("season") and not achvPage(), "off: no line on either page")
        push("catalog", { rev = 11, overrides = { rules = { achvNoRank = true } }, packs = {} })
        check(board("season") and achvPage(), "on: one line on each")
        check(not board("total") and not board("season", "kills") and BPc.period == "season", "on: not on the all-time tab, not on another board")
        C.board("points", "season").status = "empty"
        board("season")
        check(drewS(BPc, NOTE) ~= nil and drewS(BPc, BODY) == nil, "on, empty board: only daily quests are named")
        push("catalog", { rev = 12, overrides = {}, packs = {} })
        check(not board("season") and drewS(BPc, NOTE) == nil and drewS(BPc, BODY) ~= nil, "off again: the old empty text")
        push("board", { board = "points", period = "season", status = "ok", rows = rows10, count = 10, at = C.serverNow() })
        board("season")
        check(#errors == 0, "ran clean " .. tostring(errors[1]))
    end

    T.section("client UI: achievement filters; records error")
    W.select("achievements")
    W.onTick()
    local APf = W.pages.achievements
    for _, f in ipairs({ "up", "pinned", "all" }) do
        MQ.PageAchievements.onFilter(APf, { internal = f })
        MQ.PageAchievements.layout(APf)
    end
    push("delta", { pins = {} })
    MQ.PageAchievements.onFilter(APf, { internal = "pinned" })
    MQ.PageAchievements.layout(APf)
    check(drewS(APf, "IGUI_MQ_UI_AchFilterNone") ~= nil, "Tracking with nothing pinned: the filter's empty line")
    MQ.PageAchievements.onFilter(APf, { internal = "all" })
    -- "Can level up": a tier left, but never a hidden one still locked (it would tell what is there to progress)
    local PA = MQ.PageAchievements
    local aT = { tiers = { 10, 50 }, pts = { 5, 10 } }
    local aH = { tiers = { 10, 50 }, pts = { 5, 10 }, hidden = true }
    check(PA.passes("up", aT, PA.model(aT, 0, { total = 4 })) and PA.passes("up", aT, PA.model(aT, 1, nil))
        and not PA.passes("up", aT, PA.model(aT, 2, nil)) and not PA.passes("up", aH, PA.model(aH, 0, { total = 9 }))
        and PA.passes("up", aH, PA.model(aH, 1, nil)),
        "up: locked and half-way pass, maxed out, a hidden one only once unlocked")
    local recSave = C.records
    C.records, C.recordsError = nil, "NO_REPLY"
    MQ.PageAchievements.layout(APf)
    check(drewS(APf, "IGUI_MQ_UI_RecordsError") ~= nil and APf.pool.items.recordsRetry.visible,
        "records failed: an error line and a Refresh button (the cards still draw)")
    -- a refresh failed while older records are in: the error and Refresh above, the cards still read the older ones
    C.records, C.recordsError = recSave, "NO_REPLY"
    MQ.PageAchievements.layout(APf)
    local errOp = drewS(APf, "IGUI_MQ_UI_RecordsError")
    local retry = APf.pool.items.recordsRetry
    local seen, after, below = false, 0, true   -- every text drawn after the error line: the cards, under Refresh
    for i = 1, APf.canvas.n do
        local o = APf.canvas.ops[i]
        if seen and o.s ~= nil then after, below = after + 1, below and o.y >= retry.y + retry.height end
        seen = seen or o == errOp
    end
    check(recSave ~= nil and errOp ~= nil and retry.visible and retry.y + 1 > errOp.y and after >= 1 and below,
        "a failed refresh with older records: the error line and Refresh, the older cards under them")
    C.records, C.recordsError = recSave, nil
    check(#errors == 0, "achievement filters ran clean " .. tostring(errors[1]))

    T.section("client UI: settings draft survives a page switch")
    W.select("settings")
    W.onTick()
    local SPd = W.pages.settings
    SPd.draft = { "combat" }
    W.select("daily")
    W.onTick()
    W.select("settings")
    W.onTick()
    check(SPd.draft ~= nil and drewS(SPd, "IGUI_MQ_UI_PrefsDirty") ~= nil, "the draft stays after a page switch, marked not applied")
    SPd.draft = {}
    for _, v in ipairs(C.state.prefs or {}) do SPd.draft[#SPd.draft + 1] = v end
    MQ.PageSettings.layout(SPd)
    check(SPd.draft == nil and drewS(SPd, "IGUI_MQ_UI_PrefsDirty") == nil, "a draft equal to the server's is dropped")
    local realSend, applied = C.send, nil
    C.send = function(_, _, f) applied = f; return "rid-prefs" end
    SPd.draft = { "combat" }
    MQ.PageSettings.onApply(SPd)
    SPd.draft = MQ.PageSettings.toggle(SPd.draft, "farming")   -- changed while the apply is on its way
    applied({ ok = true })
    local keptRace = SPd.draft ~= nil and #SPd.draft == 2
    MQ.PageSettings.onApply(SPd)
    applied({ ok = true })
    C.send = realSend
    check(keptRace and SPd.draft == nil, "a choice changed while Apply was on its way stays a draft; the applied one clears")
    W.select("settings", "prefs")
    check(SPd.anchors and SPd.anchors.prefs ~= nil, "the prefs anchor is marked")
    check(#errors == 0, "settings draft ran clean " .. tostring(errors[1]))

    T.section("client UI: chip and tag (design 2026-12-12: state is text, a chip is something to press)")
    local cvc = { UI = SPd.UI, theme = SPd.theme }
    local bc = D.begin(cvc)
    bc:chip(0, 0, "x", "accent", nil)
    local kinds = {}
    for i = 1, cvc.n do kinds[cvc.ops[i].k] = (kinds[cvc.ops[i].k] or 0) + 1 end
    check(kinds[2] == 1 and kinds[1] == nil and kinds[3] == 1, "an unfilled chip: an outline and its text, no fill")
    bc = D.begin(cvc)
    bc:chip(0, 0, "x", "accent", true)
    kinds = {}
    for i = 1, cvc.n do kinds[cvc.ops[i].k] = (kinds[cvc.ops[i].k] or 0) + 1 end
    check(kinds[1] == 1 and kinds[2] == nil, "a filled chip (the event multiplier): a tint, no outline")
    bc = D.begin(cvc)
    bc:tag(5, 10, "x", "textMuted")
    check(cvc.n == 1 and cvc.ops[1].k == 3 and cvc.ops[1].y == 13, "a tag: plain text on the chip baseline, nothing around it")
    -- today card: weekday labels wider than a column (TR at the largest font, the narrowest window) step down
    local function weekdayY(w)
        local cv = { UI = SPd.UI, theme = SPd.theme }
        MQ.PageDaily.today(D.begin(cv), SPd, 0, 0, w, { day = {}, streak = {} })
        local y = {}
        for i = 1, cv.n do
            local d = cv.ops[i].s and string.match(tostring(cv.ops[i].s), "^IGUI_MQ_UI_Weekday_(%d)$")
            if d then y[tonumber(d)] = cv.ops[i].y end
        end
        return y
    end
    local lw = D.textW(getText("IGUI_MQ_UI_Weekday_3"), nil)
    local yw, yn = weekdayY(7 * (lw + 8) + 400), weekdayY(math.floor(7 * lw * 0.7))
    check(yw[1] ~= nil and yw[1] == yw[2] and yn[1] ~= nil and yn[2] > yn[1] and yn[3] == yn[1],
        "weekday labels: one line when the columns fit them, every second one a line lower when squeezed")
    dofile("scripts/harness/t_client_achv.lua")(T)   -- boots its own world on these fakes
    MinidoracatUI = nil
end
