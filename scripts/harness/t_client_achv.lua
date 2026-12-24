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

    -- Random play, admin edits, deaths and logins: after the next poll every card is the server's number, and no card
    -- is full without its tier.
    T.section("issue #7: random play against every card")
    local seed = 7
    local function rnd(n)
        seed = (seed * 48271) % 2147483647
        return seed % n + 1
    end
    local steps, seen, wrong, full, trk = 0, 0, {}, {}, {}
    for _ = 1, 4 do
        boot()
        local list = MQ.Achievements.list()
        local counts = { KILLS, "zombie.kills.axe", "craft.count", "walk.km", "deaths" }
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
                local a = MQ.Achievements.get(({ "kills_improvised", "life_days", "skill_axe", "walk_km" })[rnd(4)])
                if a ~= nil then
                    local by, out = rnd(12) / 8, {}
                    for i, t in ipairs(a.tiers) do out[i] = math.max((out[i - 1] or 0) + 1, math.floor(t * by)) end
                    tiers(a.id, out)
                end
            else
                T.cmd(p, "hello")
            end
            minute()
            steps = steps + 1
            local now = fresh()
            for _, a in ipairs(MQ.Achievements.list()) do
                local m = now[a.id]
                local v = (a.scope == "life" and acc.life or acc.total)[a.stat] or 0
                v = math.max(0, v - (acc.achvOff and acc.achvOff[a.id] or 0))
                seen = seen + 1
                if m == nil or m.tier ~= (acc.achv[a.id] or 0) or m.value ~= v then wrong[#wrong + 1] = a.id end
                if m ~= nil and not m.maxed and m.value >= m.target then full[#full + 1] = a.id end
                local r = row(a.id)
                if r.id ~= nil and (r.prog ~= m.value or r.target ~= m.target) then trk[#trk + 1] = a.id end
            end
        end
    end
    check(#wrong == 0, "every card shows the server's number (" .. seen .. " cards after " .. steps .. " steps; " ..
        #wrong .. " differ " .. tostring(wrong[1]) .. ")")
    check(#full == 0, "no card is full without its tier (" .. #full .. " " .. tostring(full[1]) .. ")")
    check(#trk == 0, "the tracker panel reads the same as the card (" .. #trk .. " " .. tostring(trk[1]) .. ")")
end
