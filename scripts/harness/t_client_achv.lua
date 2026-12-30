-- Client slice, issue #7: an achievement card and its tracker row show what the server counts toward the next tier,
-- also after a revoke, a lowered threshold, a death and a new login. One process (single player) with the real
-- server, Client.receive and page layout, on the UI fakes of t_client_ui.lua. The polls are in t_systems_achv.lua.
return function(T)
    local check = T.check
    local KILLS = "zombie.kills.improvised"
    local MQ, C, p, acc

    local function boot(o)
        o = o or {}
        MQ = T.boot({ sp = true })
        C = MQ.Client
        p = T.player({ name = "solo", hours = o.hours or 0, kills = o.kills or 0 })
        T.fire("OnGameStart")
        T.tick(3)
        MQ.Window.open("achievements")
        MQ.Window.select("achievements")
        acc = MQ.Store.account("solo", false)
    end
    local function minute() T.advance(60000) T.tick(2) end
    local function settle() T.advance(3000) T.tick(2) end   -- the server's collected push goes out
    local function push(stat, n)
        local ceil = MQ.Stats.def(stat).ceil
        while n > 0 do
            local step = math.min(n, ceil)
            MQ.Stats.add("solo", stat, step)
            n = n - step
            T.advance(61000)
        end
    end
    local function admin(op, args)
        args.op = op
        T.advance(700)
        local r = T.cmd(p, "admin", args)
        return r ~= nil and r.ok == true
    end
    local function revoke(id, tier) return admin("achv.revoke", { user = "solo", achId = id, tier = tier, reason = "t" }) end
    local function tiers(id, list)
        return admin("cfg.apply", { summary = "t",
            changes = MQ.Util.encode({ { op = "set", path = "achievements." .. id .. ".tiers", value = list } }) })
    end
    -- the model of every card, as the page lays it out (all categories, whatever the server settings hide)
    local function cards()
        settle()
        local PA, out = MQ.PageAchievements, {}
        local model, visible = PA.model, PA.visible
        PA.model = function(a, ...)
            local m = model(a, ...)
            out[a.id] = m
            return m
        end
        PA.visible = function(defs) return { achievements = defs.achievements } end
        local page = MQ.Window.pages.achievements
        page.cat, page.filter = "all", "all"
        PA.layout(page)
        PA.model, PA.visible = model, visible
        return out
    end
    local function fresh() settle() C.requestRecords(true) return cards() end
    -- pins and what the server counts for each, whatever the panel makes of them
    local function pinned()
        local out = {}
        for _, id in ipairs(acc.pins or {}) do out[string.match(id, "^a:(.+)$") or id] = true end
        return out
    end
    local function row(id)
        for _, r in ipairs(MQ.Hud.rows(C.state, C.defs())) do if r.id == "a:" .. id then return r end end
        return {}
    end
    local function reads(m, value, target) return m ~= nil and m.value == value and m.target == target end

    T.section("issue #7: the card and the tracker after a revoke")
    boot()
    push(KILLS, 2800)
    T.cmd(p, "pin", { id = "a:kills_improvised", on = true })
    check(reads(fresh().kills_improvised, 2800, 5000), "2800 improvised kills: tier III, 2800 / 5000")
    push(KILLS, 200)
    check(revoke("kills_improvised", 2), "revoked to tier II at 3000")
    check(reads(cards().kills_improvised, 250, 1000), "the open page reads 250 / 1000, with the 200 kills it had not asked for")
    check(row("kills_improvised").prog == 250 and row("kills_improvised").target == 1000, "the tracker panel the same")
    push(KILLS, 749)
    T.cmd(p, "hello")
    check(reads(fresh().kills_improvised, 999, 1000) and row("kills_improvised").prog == 999, "749 kills and a new login later: 999 / 1000")
    push(KILLS, 1)
    check(acc.achv.kills_improvised == 3 and reads(fresh().kills_improvised, 1000, 5000), "one more: tier III")
    check(revoke("kills_improvised", 0) and reads(cards().kills_improvised, 0, 25) and row("kills_improvised").prog == 0,
        "everything revoked: 0 / 25")

    T.section("issue #7: a server without state.achvOff")
    revoke("kills_improvised", 0)
    local st = T.deepcopy(C.state)
    for _, off in ipairs({ false, "x" }) do
        st.achvOff = off or nil
        C.receive("state", T.deepcopy(st))
        check(reads(cards().kills_improvised, acc.total[KILLS], 25), "achvOff " .. tostring(st.achvOff) .. ": the lifetime total, no error")
    end

    -- the page stays open and nobody asks for the totals: the pushes alone must bring them
    T.section("issue #7: a catch-up while the page is open")
    boot()
    push(KILLS, 800)
    acc.total["achv.tiers"], acc.season["achv.tiers"], acc.achv.achv_tiers = 149, 149, 2
    T.cmd(p, "hello")
    T.cmd(p, "pin", { id = "a:achv_tiers", on = true })
    check(reads(fresh().achv_tiers, 149, 150), "149 tiers: 149 / 150")
    check(tiers("kills_improvised", { 25, 250, 500, 5000, 12500 }) and reads(cards().achv_tiers, 149, 150), "a threshold is lowered")
    minute()
    check(acc.achv.achv_tiers == 3 and reads(cards().achv_tiers, 151, 300) and row("achv_tiers").prog == 151,
        "a minute later the card and the tracker both read 151 / 300")

    -- the last revoke takes the tier away and leaves state.achvOff as it was: a key that is gone is a change too
    T.section("the count of tiers itself revoked to nothing while the page is open")
    boot()
    check(tiers("achv_tiers", { 1, 50, 150, 300, 450 }), "the first tier at 1")
    push(KILLS, 25)
    revoke("achv_tiers", 0)
    push("zombie.kills.axe", 25)
    revoke("kills_axe", 0)
    T.cmd(p, "pin", { id = "a:achv_tiers", on = true })
    check(acc.achv.achv_tiers == 1 and acc.total["achv.tiers"] == 2 and acc.achvOff.achv_tiers == 1
        and reads(fresh().achv_tiers, 1, 50), "2 counted, 1 of them taken off: 1 / 50")
    check(revoke("achv_tiers", 0) and acc.total["achv.tiers"] == 1 and acc.achvOff.achv_tiers == 1, "revoked, the same taken off")
    check(reads(cards().achv_tiers, 0, 1) and row("achv_tiers").prog == 0, "the card and the tracker both read 0 / 1")

    T.section("issue #7: a one-life achievement revoked, then a new character")
    boot({ hours = 120 * 24 })
    check(acc.achv.life_days == 3 and revoke("life_days", 2) and reads(cards().life_days, 30, 100), "day 120, revoked to tier II: 30 / 100")
    T.die(p)
    T.disconnect(p)
    p = T.player({ name = "solo", hours = 99 * 24 })
    minute()
    check(reads(fresh().life_days, 9, 100), "the next character on day 99: 9 / 100")
    p.hours = 189 * 24
    minute()
    check(acc.achv.life_days == 2 and reads(fresh().life_days, 99, 100), "day 189: 99 / 100")
    p.hours = 190 * 24
    minute()
    check(acc.achv.life_days == 3, "day 190: tier III")

    T.section("issue #7: a revoke while neither the window nor the tracker panel is open")
    boot()
    push(KILLS, 3000)
    T.cmd(p, "pin", { id = "a:kills_improvised", on = true })
    settle()
    check(row("kills_improvised").prog == 3000, "pinned: 3000 toward tier IV")
    MQ.Window.close()
    MQ.Hud.setShown(false)
    T.advance(700)
    check(revoke("kills_improvised", 2), "revoked to tier II")
    settle()
    MQ.Hud.setShown(true)
    settle()
    check(row("kills_improvised").prog == 250 and row("kills_improvised").target == 1000, "the panel back on: 250 / 1000 at once")
    MQ.Stats.add("solo", KILLS, 1)
    settle()
    check(row("kills_improvised").prog == 251, "one more: 251")

    -- the rest of what the panel shows: the quests pinned on it, their points while an event runs
    T.section("issue #7: quests move while neither the window nor the tracker panel is open")
    boot()
    T.cmd(p, "pin", { id = "d1", on = true })
    T.cmd(p, "pin", { id = "w1", on = true })
    settle()
    local function quest(id)
        for _, r in ipairs(MQ.Hud.rows(C.state, C.defs())) do if r.id == id then return r end end
        return {}
    end
    local d1, w1, pts = quest("d1").prog, quest("w1").prog, quest("d1").pts
    MQ.Window.close()
    MQ.Hud.setShown(false)
    settle()
    acc.day.quests[1].prog, acc.week.quests[1].prog = d1 + 1, w1 + 2
    MQ.Sync.dirty("solo", "day")
    MQ.Sync.dirty("solo", "week")
    check(MQ.Quests.addEvent("Double", "all", 2, T.now - 1000, T.now + 86400000, T.now, "solo") == true, "a double points event starts")
    settle()
    check(quest("d1").prog == d1 and quest("d1").pts == pts, "both off: nothing is sent")
    MQ.Hud.setShown(true)
    settle()
    check(quest("d1").prog == d1 + 1 and quest("w1").prog == w1 + 2 and quest("d1").pts == 2 * pts,
        "the panel back on: daily, weekly and the doubled points at once (" .. tostring(quest("d1").prog) .. ", "
        .. tostring(quest("w1").prog) .. ", " .. tostring(quest("d1").pts) .. ")")

    -- single player answers inside the send: what that reply sets off can already want newer rows
    T.section("issue #7: records wanted again from inside their own reply (single player)")
    settle()
    local replies, again = 0, true
    C.on("records", "t", function(r)
        if r == nil then return end
        replies = replies + 1
        if again then
            again = false
            C.requestRecords(true)
        end
    end)
    MQ.Window.open("achievements")
    settle()
    replies, again = 0, true
    C.requestRecords(true)
    check(replies == 1 and C.recordsStale == true, "the mark set inside the reply stays")
    settle()
    check(replies == 2 and not C.recordsStale, "asked once more, then quiet (" .. replies .. ")")
    C.on("records", "t", nil)

    -- MP: the reply to a request from before the revoke comes after the state that carries it
    T.section("issue #7: a revoke while the totals are on their way (multiplayer)")
    do
        local st, cat = T.deepcopy(C.state), T.deepcopy(C.catalog)
        local ui = MinidoracatUI
        MQ = T.bootClient()
        MinidoracatUI = ui
        C = MQ.Client
        T.player({ name = "solo" })
        T.fire("OnGameStart")
        T.tick(1)
        local function push(cmd, a) T.fire("OnServerCommand", MQ.Contract.MODULE, cmd, T.deepcopy(a)) end
        local function asked()
            local n = 0
            for _, m in ipairs(T.clientSent) do if m.command == "records" then n = n + 1 end end
            return n
        end
        local function rows(n) push("records", { rows = { { stat = KILLS, season = n, life = n, total = n } } }) end
        push("catalog", cat)
        st.achv, st.achvOff = { kills_improvised = 2 }, nil
        push("state", st)
        MQ.Window.open("achievements")
        MQ.Window.select("achievements")
        T.tick(1)
        local before = asked()
        check(before >= 1 and C.recordsSentAt ~= nil, "the page asked for the totals")
        st.achvOff = { kills_improvised = 2750 }
        push("state", st)
        rows(2999)
        MQ.Window.select("records")   -- asks whatever the age of the rows
        MQ.Window.select("achievements")
        T.tick(2)
        check(asked() == before, "not again within the server's cooldown, on another tab either: it would be dropped")
        T.advance(1000)
        T.tick(1)
        check(asked() == before + 1, "then once more")
        rows(3000)
        T.advance(3000)
        T.tick(5)
        check(asked() == before + 1 and reads(cards().kills_improvised, 250, 1000), "and only once: 250 / 1000")
        st.achv.kills_improvised = 3
        push("state", st)
        MQ.Window.close()
        T.advance(3000)
        T.tick(5)
        check(asked() == before + 1, "a closed window asks for nothing")
        MQ.Window.open("achievements")
        T.tick(1)
        check(asked() == before + 2, "opened again within the 30 s the totals are kept: asked anew, a tier came in between")

        -- a page that always asks, right after a reply: the server would drop it, and 5 s later the page would show an error
        rows(3000)
        T.advance(100)
        MQ.Window.select("records")
        T.tick(1)
        check(asked() == before + 2 and C.recordsSentAt == nil, "another tab 100 ms after the reply: not asked within the cooldown")
        T.advance(900)
        T.tick(1)
        check(asked() == before + 3, "asked once the second is over")
        C.requestRecords(true)   -- a horde or a contract ended while that one is on its way
        check(asked() == before + 3, "one request at a time")
        rows(3000)
        T.advance(1000)
        T.tick(1)
        check(asked() == before + 4, "the reply is from before it ended: asked again")
        rows(3000)
        T.advance(6000)
        T.tick(5)
        check(asked() == before + 4 and C.recordsError == nil, "then quiet, no error")
        C.recordsAskedAt = T.now + 3600000
        C.requestRecords(true)
        check(asked() == before + 5, "the system clock set back an hour: asked all the same")

        -- the server ran that one late: a second after the request can still be within its cooldown
        T.advance(880)
        C.requestRecords(true)
        T.advance(20)
        rows(3000)
        T.advance(100)
        C.onTick()
        check(asked() == before + 5, "a second after the request, 100 ms after its reply: not yet")
        T.advance(899)
        C.onTick()
        check(asked() == before + 5, "nor 999 ms after the reply")
        T.advance(1)
        C.onTick()
        check(asked() == before + 6, "a second after the reply: asked")

        -- given up on, asked again, and then the replies come in the wrong order
        local function reply(m, n)
            push("records", { requestId = m.args.requestId, rows = { { stat = KILLS, season = n, life = n, total = n } } })
        end
        local function last()
            for i = #T.clientSent, 1, -1 do if T.clientSent[i].command == "records" then return T.clientSent[i] end end
        end
        local a = last()
        C.requestRecords(true)
        T.advance(5000)
        T.tick(1)
        local b = last()
        check(asked() == before + 7 and b.args.requestId ~= a.args.requestId, "no reply for 5 s: asked again")
        reply(b, 3002)
        reply(a, 3001)
        check(C.statRow(KILLS).total == 3002, "the older reply comes last: the newer rows stay")
        T.advance(1000)
        T.tick(1)
        check(asked() == before + 7, "and nothing more is asked")
        C.requestRecords(true)
        -- the same, 1050 ms after the newer reply and 100 ms after the older one
        a = last()
        C.requestRecords(true)
        T.advance(5000)
        C.onTick()
        b = last()
        reply(b, 3002)
        T.advance(950)
        reply(a, 3001)
        T.advance(100)
        local m = asked()
        MQ.Window.select("achievements")
        MQ.Window.select("records")
        C.onTick()
        check(asked() == m, "the server has only just run the older one: another tab waits out its cooldown too")
        T.advance(900)
        C.onTick()
        check(asked() == m + 1, "then asks")

        -- the older reply first, and the newer request lost to the cooldown
        a = last()
        C.requestRecords(true)
        T.advance(5000)
        C.onTick()
        b = last()
        reply(a, 3001)
        T.advance(1500)
        C.onTick()
        check(C.statRow(KILLS).total == 3001 and C.recordsError == nil and asked() == m + 2,
            "the older reply first: shown, and still one request at a time")
        T.advance(3500)
        C.onTick()
        check(asked() == m + 3 and last() ~= b and C.recordsError == nil, "the newer one never answered: asked again, no error in between")
        reply(last(), 3003)
        reply(b, 3002)
        T.advance(6000)
        T.tick(5)
        check(asked() == m + 3 and C.statRow(KILLS).total == 3003 and C.recordsError == nil, "then quiet, the newest rows")

        -- an answer older than the rows here goes unused, but the request on its way can be lost to it all the same
        C.requestRecords(true)
        a = last()
        C.requestRecords(true)
        T.advance(5000)
        C.onTick()
        reply(last(), 3002)
        T.advance(1000)
        C.requestRecords(true)
        T.advance(4900)
        reply(a, 3001)
        T.advance(100)
        C.onTick()
        check(C.statRow(KILLS).total == 3002 and C.recordsError == nil and asked() == m + 6,
            "given up on while a second has not passed: no error, not asked yet")
        T.advance(900)
        C.onTick()
        check(asked() == m + 7, "then asked")
        reply(last(), 3003)
        T.advance(1000)
        m = asked() - 3

        -- the same on a line where every reply takes 2 s from then on
        C.requestRecords(true)
        a = last()
        C.requestRecords(true)
        T.advance(5000)
        C.onTick()
        reply(a, 3003)
        local waiting = {}
        for _ = 1, 100 do
            local r = last()
            if waiting[r] == nil then waiting[r] = T.now + 2000 end
            T.advance(100)
            for req, at in pairs(waiting) do
                if at and T.now >= at then
                    waiting[req] = false
                    reply(req, 3003)
                end
            end
            C.onTick()
        end
        check(asked() == m + 6 and C.recordsError == nil and not C.recordsStale, "one more after it, then quiet: "
            .. (asked() - m))
        m = asked() - 3

        -- refusals out of order
        C.requestRecords(true)
        a = last()
        C.requestRecords(true)
        T.advance(5000)
        C.onTick()
        b = last()
        local function refuse(r) push("result", { command = "records", ok = false, code = "NOT_READY", requestId = r.args.requestId }) end
        refuse(a)
        check(C.recordsError == nil and C.recordsSentAt ~= nil, "the older one refused: the newer one is still waited for")
        reply(b, 3003)
        T.advance(1000)
        C.onTick()
        check(asked() == m + 6, "and one more follows")
        reply(last(), 3003)
        refuse(a)
        T.advance(6000)
        T.tick(5)
        check(asked() == m + 6 and C.recordsError == nil, "refused after the newer rows came: nothing changes")
        m = asked() - 3

        -- refused: the cooldown counts from that answer too
        C.requestRecords(true)
        T.advance(980)
        push("result", { command = "records", ok = false, code = "NOT_READY", requestId = last().args.requestId })
        T.advance(100)
        C.requestRecords(true)
        check(C.recordsError == "NOT_READY" and asked() == m + 4, "refused: not again 100 ms later")
        T.advance(900)
        C.onTick()
        check(asked() == m + 5, "a second later: asked")
        reply(last(), 3003)
        T.advance(1000)
        C.requestRecords(true)
        T.advance(5000)
        T.tick(1)
        check(C.recordsError == "NO_REPLY", "no reply, nothing marked: the page says so")
        reply(last(), 3003)
        check(C.recordsError == nil and C.statRow(KILLS).total == 3003, "its reply after all: taken")

        -- no player at that moment (loading, respawn)
        local get = getSpecificPlayer
        T.advance(1000)
        getSpecificPlayer = function() return nil end
        C.requestRecords(true)
        getSpecificPlayer = get
        local n = asked()
        T.advance(1000)
        T.tick(1)
        check(asked() == n + 1, "no player yet: asked once there is one")
    end

    -- Random play, admin edits, deaths and logins: after the next poll every card is the server's number, and no card
    -- is full without its tier.
    T.section("issue #7: random play against every card")
    local seed = 7
    local function rnd(n)
        seed = (seed * 48271) % 2147483647
        return seed % n + 1
    end
    local steps, seen, wrong, full, trk, rowsSeen = 0, 0, {}, {}, {}, 0
    for _ = 1, 4 do
        boot()
        local list = MQ.Achievements.list()
        local counts = { KILLS, "zombie.kills.axe", "craft.count", "walk.km", "deaths" }
        local known = 0
        for _, id in ipairs({ "kills_improvised", "life_days", "skill_axe", "walk" }) do
            if MQ.Achievements.get(id) ~= nil then known = known + 1 end
        end
        assert(known == 4, "the thresholds below name real achievements")
        local perks = { Perks.Axe, Perks.Cooking, Perks.Fitness }
        for _, id in ipairs({ "kills_improvised", "life_days", "skill_axe" }) do
            T.cmd(p, "pin", { id = "a:" .. id, on = true })
        end
        for _ = 1, 45 do
            local op = rnd(8)
            if op <= 2 then
                local s = counts[rnd(#counts)]
                push(s, rnd(4) * MQ.Stats.def(s).ceil)
            elseif op == 3 then
                p.perks[perks[rnd(#perks)]] = rnd(10)
            elseif op == 4 then
                p.hours = p.hours + rnd(40) * 24
            elseif op == 5 then
                T.die(p)
                T.disconnect(p)
                p = T.player({ name = "solo", hours = 0, perks = p.perks })
            elseif op == 6 then
                local held = {}
                for _, a in ipairs(list) do if (acc.achv[a.id] or 0) > 0 then held[#held + 1] = a.id end end
                if #held > 0 then
                    local id = held[rnd(#held)]
                    revoke(id, rnd(acc.achv[id]) - 1)
                end
            elseif op == 7 then
                local a = MQ.Achievements.get(({ "kills_improvised", "life_days", "skill_axe", "walk" })[rnd(4)])
                local by, out = rnd(12) / 8, {}
                for i, t in ipairs(a.tiers) do out[i] = math.max((out[i - 1] or 0) + 1, math.floor(t * by)) end
                tiers(a.id, out)
            else
                T.cmd(p, "hello")
            end
            minute()
            steps = steps + 1
            local now, pins = fresh(), pinned()
            for _, a in ipairs(MQ.Achievements.list()) do
                local m = now[a.id]
                local v = (a.scope == "life" and acc.life or acc.total)[a.stat] or 0
                v = math.max(0, v - (acc.achvOff and acc.achvOff[a.id] or 0))
                seen = seen + 1
                if m == nil or m.tier ~= (acc.achv[a.id] or 0) or m.value ~= v then wrong[#wrong + 1] = a.id end
                if m ~= nil and not m.maxed and m.value >= m.target then full[#full + 1] = a.id end
                if pins[a.id] then
                    local r = row(a.id)
                    rowsSeen = rowsSeen + 1
                    if r.prog ~= m.value or r.target ~= m.target then trk[#trk + 1] = a.id end
                end
            end
        end
    end
    check(#wrong == 0, "every card shows the server's number (" .. seen .. " cards after " .. steps .. " steps; " ..
        #wrong .. " differ " .. tostring(wrong[1]) .. ")")
    check(#full == 0, "no card is full without its tier (" .. #full .. " " .. tostring(full[1]) .. ")")
    check(#trk == 0 and rowsSeen > 0, "every pinned one reads the same in the tracker panel (" .. rowsSeen .. " rows; " ..
        #trk .. " differ " .. tostring(trk[1]) .. ")")
end
