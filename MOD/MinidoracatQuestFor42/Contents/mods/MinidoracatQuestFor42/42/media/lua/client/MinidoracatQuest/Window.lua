-- MinidoracatQuest/Window.lua: the main window (ARCHITECTURE 7): at the top of the nav column the points balance
--   button W.balBtn (opens the points page; shown while that page is listed), below it the NavList W.nav with two
--   titled groups ("Quests": daily, weekly, hordes, contracts; "Results": achievements, boards, my records, points)
--   and, anchored to the bottom of the nav column, a second NavList W.navAdmin with settings and the admin rows (those
--   only when state.admin; one selection across both lists), right content, opaque window (design 2026-12-12).
--   Pages register a spec { id, label (translation key), icon, group = "quests" | "results" | "tail" | "admin",
--   admin?, build(page), layout(page), onShow(page)?, onHide(page)?, ticking? }. Layout runs only when data
--   changed, the window was resized, or (ticking pages) every 30 s for countdown text - never per frame.
--   W.select(id, anchor) opens a page scrolled to a section its layout marked with D.mark (page.want = anchor
--   while that layout runs: the points page takes a tab id).
--   Admin pages hook in with MinidoracatQuest.ClientUI.registerAdminPage(spec): spec.show(host), spec.hide(),
--   spec.resize(w, h), spec.onReply(payload); host = { UI, theme, parent, x, y, width, height, D }.
--   Opening sends watch {on=true}, closing {on=false}; showing daily or achievements sends seen.

if isServer() then return end

require "MinidoracatQuest/Client"
require "MinidoracatQuest/Draw"

local Q = MinidoracatQuest
local C, D = Q.Client, Q.Draw
local first = Q.Window == nil
local W = Q.Window or {}
Q.Window = W
Q.ClientUI = Q.ClientUI or {}
local CUI = Q.ClientUI

W.CAPS = { "window", "controls", "scrollPanel", "navList" }
W.TICK_MS = 30000
W.specs = W.specs or {}
W.current = W.current or "daily"

-- ===== registry =====
function W.register(spec)
    for i, s in ipairs(W.specs) do
        if s.id == spec.id then
            W.specs[i] = spec
            return
        end
    end
    W.specs[#W.specs + 1] = spec
end

function W.spec(id)
    for _, s in ipairs(W.specs) do
        if s.id == id then return s end
    end
    return nil
end

-- admin pages (AdminUI slice); several may register, each becomes one row of the bottom list (W.navAdmin)
function CUI.registerAdminPage(adm)
    if type(adm) ~= "table" then return false end
    local id = adm.id or "admin"
    W.register({
        id = id, admin = true, group = "admin", label = adm.label or "IGUI_MQ_UI_NavAdmin", icon = adm.icon or "shieldCheck",
        impl = adm,
        build = function() end,
        layout = function() end,
        onShow = function(page)
            if adm.show then adm.show({ UI = page.UI, theme = page.theme, parent = page.parent, x = 0, y = 0,
                width = page.width, height = page.height, D = D }) end
        end,
        onHide = function() if adm.hide then adm.hide() end end,
        onResize = function(page) if adm.resize then adm.resize(page.width, page.height) end end,
    })
    W.navDirty = true
    return true
end

local function adminReply(p)
    for _, s in ipairs(W.specs) do
        if s.admin and s.impl and s.impl.onReply then
            local ok, err = pcall(s.impl.onReply, p)
            if not ok then C.log("admin onReply: " .. tostring(err)) end
        end
    end
end

-- ===== nav =====
local function isAdmin() return C.state ~= nil and C.state.admin == true end

-- a page is in the nav unless it is admin-only for a non-admin or its spec.shown() says no (Exchange)
local function listed(s) return (not s.admin or isAdmin()) and (s.shown == nil or s.shown()) end

local function navKey()
    local ids = {}
    for _, s in ipairs(W.specs) do if listed(s) then ids[#ids + 1] = s.id end end
    return table.concat(ids, ",")
end

-- the balance button (design 2026-12-12): the label on the left, the balance in gold on the right. The framework
-- Button centres one title, so this one has none and draws both here; the label is cut first, never the number
function W.balRender(btn)
    local font, lh = UIFont.Small, D.fontH(UIFont.Small)
    local ty = math.floor((btn.height - lh) / 2)
    local amt = C.state and D.num(C.balance(C.state)) or "--"
    local aw = D.textW(amt, font)
    local c, g = W.theme.colors.text, D.EXTRA.gold
    btn:drawText(D.fit(W.UI, getText("IGUI_MQ_UI_Balance"), btn.width - 28 - aw, font), 8, ty, c.r, c.g, c.b, c.a or 1, font)
    btn:drawTextRight(amt, btn.width - 8, ty, g.r, g.g, g.b, g.a or 1, font)
end

function W.navWidth()
    -- - 6: navW is w + 46 and the balance button navW - 12, so it holds 8 + label + 12 + "999,999" + 8
    local w = D.textW(getText("IGUI_MQ_UI_Balance"), UIFont.Small) + D.textW("999,999", UIFont.Small) - 6
    for _, k in ipairs({ "IGUI_MQ_UI_NavGroupQuests", "IGUI_MQ_UI_NavGroupResults" }) do
        w = math.max(w, D.textW(getText(k), UIFont.Small))
    end
    for _, s in ipairs(W.specs) do w = math.max(w, D.textW(getText(s.label), UIFont.Small)) end
    local cap = math.max(240, math.min(10 * D.fontH(UIFont.Small), math.floor(getCore():getScreenWidth() / 4)))
    return math.max(120, math.min(cap, w + 8 + 16 + 6 + 16))
end

-- ===== window =====
function W.visible() return W.win ~= nil and W.win:isVisible() end

local function insertByOrder(list, item, order)
    local i = #list + 1
    while i > 1 and list[i - 1].order > order do
        list[i] = list[i - 1]
        i = i - 1
    end
    list[i] = item
end

-- load order is alphabetical (Admin*.lua first), so rows are placed by spec.order, not registration order
local function navItems()
    local by = { quests = {}, results = {}, tail = {}, admin = {} }
    for _, s in ipairs(W.specs) do
        if listed(s) then
            local item = { id = s.id, label = getText(s.label), icon = s.icon, order = s.order or 100 }
            insertByOrder(by[s.group] or by.results, item, item.order)
        end
    end
    return by
end

-- W.nav: the "Quests" and "Results" groups, each with its title (an empty group is left out)
function W.navGroups()
    local by, out = navItems(), {}
    if #by.quests > 0 then out[#out + 1] = { title = getText("IGUI_MQ_UI_NavGroupQuests"), items = by.quests } end
    if #by.results > 0 then out[#out + 1] = { title = getText("IGUI_MQ_UI_NavGroupResults"), items = by.results } end
    return out
end

-- W.navAdmin: settings, then the admin rows (state.admin only), a list of their own at the bottom of the nav column
-- (the framework NavList has no bottom anchoring or spacer row)
function W.adminNavGroups()
    local by = navItems()
    local items = by.tail
    for _, it in ipairs(by.admin) do items[#items + 1] = it end
    return #items > 0 and { { items = items } } or {}
end

W.ADMIN_GAP = 12   -- at least this far below the last nav row; else anchored 6 px above the bottom

-- the balance button on top (while the points page is listed), the main list below it, the settings / admin list at
-- the bottom of the nav column, never over the rows above it
function W.placeNav()
    local nav, adm, win, bal = W.nav, W.navAdmin, W.win, W.balBtn
    if nav == nil or adm == nil or win == nil then return end
    local top = win:contentTop() + 6
    if bal ~= nil then
        local ex = W.spec("exchange")
        local on = ex ~= nil and listed(ex)
        bal:setVisible(on)
        bal:setWidth(W.navW - 12)
        if on then top = top + bal.height + 8 end
    end
    nav:setY(top)
    local h = adm:getHeight()
    local low = nav:getY() + nav:getHeight() + W.ADMIN_GAP
    adm:setX(0)
    adm:setY(math.max(low, win.height - h - 6))
    -- the window is never shorter than the nav column (the balance, two group titles, the bottom list), so the
    -- settings / admin rows stay on it; as far as the screen allows
    win.minHeight = math.max(W.baseMinH or 0, math.min(low + h + 6, getCore():getScreenHeight() - 40))
    if win.height < win.minHeight then
        win:setHeight(win.minHeight)
        W.layout()   -- the pages get the new height; its placeNav finds the window tall enough
    end
end

-- one selection across both lists: the one holding the page gets it, the other is cleared (silent; NavList
-- ignores an id it does not list)
local function markNav(id)
    local spec = W.spec(id)
    local onAdmin = spec ~= nil and (spec.group == "admin" or spec.group == "tail")
    W.nav:setSelected((not onAdmin) and id or nil, true)
    W.navAdmin:setSelected(onAdmin and id or nil, true)
end

-- Down past W.nav's last row lands on W.navAdmin's first row; Up past W.navAdmin's first row lands on W.nav's
-- last row; Up past W.nav's first row lands on the balance button and Down from it on W.nav's first row. A NavList
-- returns false at its edge and the Focus engine then stays on it for the keyboard (Focus.lua handle: moveInGroup on
-- a single target), so the hop is wrapped onto our instances only; the joypad asks the same onFocusKey first
-- (Focus.onJoypadDir). Anything else, and a hidden target, keeps the control's own behaviour.
local function hopAtEdge(from, to, edgeKey, landKey)
    local own = from.onFocusKey
    from.onFocusKey = function(self, key)
        if type(own) == "function" and own(self, key) then return true end
        if key ~= edgeKey or not to:isVisible() then return false end
        local Focus = W.UI and W.UI.Focus
        if not (Focus and Focus.focusControl and Focus.focusControl(to, true)) then return false end
        if landKey ~= nil then to:onFocusKey(landKey) end   -- Home / End: the first / last usable row
        return true
    end
end

-- default size: content half the screen width (640..1000 px) beside the nav and 82 % of the screen height
-- (460..1000 px). The content width does not depend on the nav labels (FR / DE nav is ~240 px: admin tables
-- and the points card were squeezed at a fixed 760 px window, quest-ui-fr-1023g). A size the player dragged
-- to is kept by ISLayoutManager until "Reset size".
function W.defaultSize()
    local core = getCore()
    local sw, sh = core:getScreenWidth(), core:getScreenHeight()
    local content = math.max(640, math.min(1000, math.floor(sw * 0.5)))
    local h = math.max(460, math.min(1000, math.floor(sh * 0.82)))
    if W.win ~= nil and W.win.minHeight ~= nil then h = math.max(h, W.win.minHeight) end   -- the nav column (W.placeNav)
    return math.min(content + W.navWidth(), sw - 40), math.min(h, sh - 40)
end

-- the "Reset size" chip sits left of the close button and shows only while the size is not the default
function W.placeReset()
    local b, win = W.resetBtn, W.win
    if b == nil or win == nil then return end
    local dw, dh = W.defaultSize()
    b:setVisible(win.width ~= dw or win.height ~= dh)
    local th = win:titleBarHeight()
    b:setX(win.width - th - 6 - b.width)
    b:setY(math.floor((th - b.height) / 2))
end

function W.resetSize()
    local win = W.win
    if win == nil then return end
    local w, h = W.defaultSize()
    local core = getCore()
    win:setWidth(w)
    win:setHeight(h)
    win:setX(math.floor((core:getScreenWidth() - w) / 2))
    win:setY(math.floor((core:getScreenHeight() - h) / 2))
    W.layout()
end

function W.build(UI)
    local theme = D.theme(UI)
    local core = getCore()
    local sw, sh = core:getScreenWidth(), core:getScreenHeight()
    local w, h = W.defaultSize()
    W.navW = W.navWidth()
    local win = UI.Window.new({ x = math.floor((sw - w) / 2), y = math.floor((sh - h) / 2), width = w, height = h,
        title = getText("IGUI_MQ_Name"), icon = "markerCrown", theme = theme, resizable = true,
        minWidth = math.min(math.max(640, W.navW + 400), w), minHeight = math.min(460, h), opaque = D.has(UI, "opaqueWindow") or nil,
        onResize = function() MinidoracatQuest.Window.layout() end,
        onClose = function() MinidoracatQuest.Window.onClosed() end })
    win.onEscape = function() win:close() end
    W.win, W.UI, W.theme, W.pages = win, UI, theme, {}
    W.baseMinH = win.minHeight
    local top = win:contentTop()
    W.balBtn = UI.Button.new({ x = 6, y = top + 6, width = W.navW - 12, title = "",
        theme = theme, target = W, onClick = function() MinidoracatQuest.Window.select("exchange") end })
    W.balBtn.render = W.balRender
    win:addChild(W.balBtn)
    W.nav = UI.NavList.new({ x = 0, y = top + 6, width = W.navW, groups = W.navGroups(), selected = W.current,
        theme = theme, target = W, onSelect = function(_, id) MinidoracatQuest.Window.select(id) end })
    win:addChild(W.nav)
    local adminGroups = W.adminNavGroups()
    W.navAdmin = UI.NavList.new({ x = 0, y = top + 6, width = W.navW, groups = adminGroups, theme = theme, target = W,
        onSelect = function(_, id) MinidoracatQuest.Window.select(id) end })
    W.navAdmin:setVisible(#adminGroups > 0)
    win:addChild(W.navAdmin)
    markNav(W.current)
    hopAtEdge(W.nav, W.navAdmin, Keyboard.KEY_DOWN, Keyboard.KEY_HOME)
    hopAtEdge(W.navAdmin, W.nav, Keyboard.KEY_UP, Keyboard.KEY_END)
    hopAtEdge(W.nav, W.balBtn, Keyboard.KEY_UP, nil)
    hopAtEdge(W.balBtn, W.nav, Keyboard.KEY_DOWN, Keyboard.KEY_HOME)
    W.navKey = navKey()
    W.divider = ISPanel:new(W.navW, top, 1, h - top)
    W.divider:initialise()
    W.divider.backgroundColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
    W.divider.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    win:addChild(W.divider)
    W.resetBtn = UI.Button.new({ x = 0, y = 0, height = win:titleBarHeight() - 8, title = getText("IGUI_MQ_UI_ResetSize"),
        style = "chip", theme = theme, target = W, onClick = function() MinidoracatQuest.Window.resetSize() end })
    win:addChild(W.resetBtn)
    win:addToUIManager()
    if ISLayoutManager and ISLayoutManager.RegisterWindow then
        pcall(ISLayoutManager.RegisterWindow, "MinidoracatQuestWindow", UI.Window, win)
    end
    W.placeNav()
    W.placeReset()   -- after the nav: its minimum height is part of the default
end

local function contentRect()
    local win = W.win
    local top = win:contentTop()
    return W.navW + 1, top, win.width - W.navW - 1, win.height - top
end

local function newPage(spec)
    local x, y, w, h = contentRect()
    local panel = ISPanel:new(x, y, w, h)
    panel:initialise()
    panel.background = false
    panel.border = false
    W.win:addChild(panel)
    local page = { id = spec.id, spec = spec, UI = W.UI, theme = W.theme, win = W.win, parent = panel,
        width = w, height = h, dirty = true }
    local ok, err = pcall(spec.build, page)
    if not ok then C.log("page build " .. spec.id .. ": " .. tostring(err)) end
    W.pages[spec.id] = page
    return page
end

function W.page(id) return W.pages ~= nil and W.pages[id] or nil end

local function call(page, fname)
    local fn = page.spec[fname]
    if fn == nil then return end
    local ok, err = pcall(fn, page)
    if not ok then C.log("page " .. page.id .. "." .. fname .. ": " .. tostring(err)) end
end

function W.layoutPage(page)
    page.dirty, page.laidAt, page.anchors, page.recordsLoading = false, getTimestampMs(), nil, nil
    call(page, "layout")
    -- a jump made while this page waited for its records: the page was short and the scroll clamped. Jump again once
    -- they are in, unless the player scrolled since (D.recordsWait sets recordsLoading)
    local j = page.jumpLater
    if j ~= nil and not page.recordsLoading then
        page.jumpLater = nil
        if C.records ~= nil and page.sp:getYScroll() == j.scroll then D.jump(page, j.anchor) end
    end
end

-- W.select(id) or W.select(id, anchor): the optional anchor comes through ... (Kahlua does not fill a fixed parameter
-- a caller left out with nil; verify_mod 1c)
function W.select(id, ...)
    local anchor = ...
    local spec = W.spec(id) or W.specs[1]
    if spec == nil or W.win == nil then return end
    if spec.admin and not isAdmin() then spec = W.spec("daily") or W.specs[1] end
    local old = W.pages[W.current]
    if old ~= nil and old.id ~= spec.id then
        if W.UI.Dropdown and W.UI.Dropdown.close then pcall(W.UI.Dropdown.close, old.parent) end
        old.parent:setVisible(false)
        call(old, "onHide")
    end
    W.current = spec.id
    markNav(spec.id)
    local page = W.pages[spec.id] or newPage(spec)
    page.parent:setVisible(true)
    page.want, page.jumpLater = anchor, nil
    W.layoutPage(page)
    local waiting = page.recordsLoading
    if C.helloCode ~= "IDENTITY_UNVERIFIED" then call(page, "onShow") end
    if anchor ~= nil then D.jump(page, anchor) end
    page.want = nil
    page.jumpLater = (anchor ~= nil and waiting) and { anchor = anchor, scroll = page.sp:getYScroll() } or nil
    W.maybeSeen()
end

W.go = W.select

function W.open(id)
    local UI = D.ui(W.CAPS)
    if UI == nil then
        D.toast(getText("IGUI_MQ_UI_NeedFramework"), "")
        return false
    end
    if W.win == nil or W.UI ~= UI then W.build(UI) end
    W.win:setVisible(true)
    W.win:bringToTop()
    if C.helloCode ~= "IDENTITY_UNVERIFIED" then
        if C.state == nil and not C.helloWaiting then C.hello() else C.send("watch", { on = true }) end
    end
    W.syncNav()
    W.placeNav()
    W.placeReset()   -- the default follows the screen size, the nav width (admin entry) and its height
    W.select(id or W.current)
    return true
end

function W.close()
    if W.visible() then W.win:close() end
end

function W.toggle()
    if W.visible() then W.close() else W.open() end
end

function W.onClosed()
    C.send("watch", { on = false })
    local page = W.pages and W.pages[W.current]
    if page ~= nil then
        if W.UI.Dropdown and W.UI.Dropdown.close then pcall(W.UI.Dropdown.close, W.win) end
        call(page, "onHide")
    end
end

-- window resized: every built page gets the new size; the visible one relayouts on the next tick
function W.layout()
    if W.win == nil then return end
    local x, y, w, h = contentRect()
    W.divider:setHeight(h)
    for _, page in pairs(W.pages) do
        page.parent:setX(x)
        page.parent:setY(y)
        page.parent:setWidth(w)
        page.parent:setHeight(h)
        page.width, page.height, page.dirty = w, h, true
        D.resizePage(page)
        call(page, "onResize")
    end
    W.placeNav()
    W.placeReset()
end

function W.syncNav()
    if W.nav == nil then return end
    local key = navKey()
    if W.navDirty or W.navKey ~= key then
        W.navDirty, W.navKey = false, key
        W.navW = W.navWidth()
        W.nav:setWidth(W.navW)
        W.navAdmin:setWidth(W.navW)
        W.divider:setX(W.navW)
        W.nav:setGroups(W.navGroups())
        local adminGroups = W.adminNavGroups()
        W.navAdmin:setGroups(adminGroups)
        W.navAdmin:setVisible(#adminGroups > 0)
        markNav(W.current)
        W.layout()
        local spec = W.spec(W.current)
        if spec ~= nil and not listed(spec) then W.select("daily") end
    end
end

-- seen: opening daily or achievements clears the dock badge (one request in flight)
function W.maybeSeen()
    if not W.visible() or (W.current ~= "daily" and W.current ~= "achievements") then return end
    local s = C.state
    if s == nil or (tonumber(s.unseen) or 0) <= 0 or C.isPending(W.seenRid) then return end
    W.seenRid = C.send("seen", {}, function() end)
end

function W.onData()
    if W.win == nil then return end
    W.syncNav()
    local page = W.pages[W.current]
    if page ~= nil then page.dirty = true end
    W.maybeSeen()
end

function W.onTick()
    if not W.visible() then return end
    local page = W.pages[W.current]
    if page == nil then return end
    if not page.dirty and page.spec.ticking and getTimestampMs() - (page.laidAt or 0) >= W.TICK_MS then page.dirty = true end
    if page.dirty then W.layoutPage(page) end
end

if first then
    for _, ev in ipairs({ "state", "delta", "catalog", "records", "board" }) do
        C.on(ev, "window", function() MinidoracatQuest.Window.onData() end)
    end
    C.on("admin", "window", function(p) adminReply(p) end)
    C.on("hello", "window", function()
        if MinidoracatQuest.Window.visible() then MinidoracatQuest.Client.send("watch", { on = true }) end
    end)
    Events.OnTick.Add(function() MinidoracatQuest.Window.onTick() end)
end
