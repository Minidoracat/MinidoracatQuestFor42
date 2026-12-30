-- Systems slice, issue #7 on a dedicated server: a lowered threshold reaches the players who stay online (once, and
-- nobody else is told), and what a character brings along at its first login. The cards are in t_client_achv.lua.
-- Then issue #8, rules.achvNoRank: achievement points that add to the balance and the lifetime number, not the season.
return function(T)
    local check = T.check
    local DAY = 86400000
    local KILLS = "zombie.kills.improvised"

    local function boot()
        local Q = T.boot({ sandbox = { AdminRoles = "admin" } })
        T.now = Q.Clock.weekResetMs(T.now) + 60000
        local s = Q.Store.root().season
        s.startMs, s.endMs = Q.Clock.dayStartMs(T.now), nil
        T.tick(2)
        return Q
    end
    local function join(o)
        local p = T.player(o)
        T.cmd(p, "hello")
        return p, MinidoracatQuest.Store.account(o.name, false)
    end
    local function push(stat, n, user)   -- one per-minute ceiling a minute, like real play
        local Q = MinidoracatQuest
        local ceil = Q.Stats.def(stat).ceil
        while n > 0 do
            local step = math.min(n, ceil)
            Q.Stats.add(user or "alice", stat, step)
            n = n - step
            T.advance(61000)
        end
    end
    local function lower(boss, id, tiers)
        T.advance(700)
        local r = T.cmd(boss, "admin", { op = "cfg.apply", summary = "t", changes = MinidoracatQuest.Util.encode(
            { { op = "set", path = "achievements." .. id .. ".tiers", value = tiers } }) })
        return r ~= nil and r.ok == true
    end
    local function minute() T.advance(60000) T.tick(2) end      -- every online player is polled once
    local function settle() T.advance(3000) T.tick(2) end       -- the merged toasts go out
    local function notices(p, kind)
        local n = 0
        for _, t in ipairs(T.sentTo(p, "toast")) do if t.kind == kind then n = n + 1 end end
        return n
    end
    local function points(acc) return { acc.points.season, acc.points.total, acc.points.balance } end
    local function gained(acc, was)
        local now = points(acc)
        return now[1] - was[1], now[2] - was[2], now[3] - was[3]
    end

    -- alice at 800 improvised kills (tier II of 25/250/1000/5000/12500), bob and the admin online
    local function scene()
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local bob = join{ name = "bob" }
        local alice, acc = join{ name = "alice", hours = 0 }
        push(KILLS, 800)
        minute()
        settle()
        T.clearOutbox()
        return Q, boss, bob, alice, acc
    end

    T.section("issue #7: a lowered threshold reaches the players online")
    do
        local Q, boss, bob, alice, acc = scene()
        local was = points(acc)
        check(acc.achv.kills_improvised == 2, "alice is at tier II with 800 kills")
        check(lower(boss, "kills_improvised", { 25, 250, 500, 5000, 12500 }) and acc.achv.kills_improvised == 2,
            "the admin lowers tier III to 500")
        minute()
        settle()
        local s, t, b = gained(acc, was)
        check(acc.achv.kills_improvised == 3 and s == 30 and t == 30 and b == 30,
            "within a minute she has tier III and its 30 points (" .. s .. "/" .. t .. "/" .. b .. ")")
        check(notices(alice, "achv") == 1 and notices(alice, "broadcast") == 0 and notices(bob, "broadcast") == 0
            and notices(boss, "broadcast") == 0, "only she is told")
        for _ = 1, 5 do minute() end
        settle()
        s, t, b = gained(acc, was)
        check(s == 30 and t == 30 and b == 30 and notices(alice, "achv") == 1, "five more minutes pay nothing again")

        -- a kill between the change and the next poll sets the catch-up off instead: still nobody else's news
        Q, boss, bob, alice, acc = scene()
        lower(boss, "kills_improvised", { 25, 250, 500, 801, 12500 })
        push(KILLS, 1)
        settle()
        local cast = {}
        for _, x in ipairs(T.sentTo(bob, "toast")) do if x.kind == "broadcast" then cast[#cast + 1] = x.tier end end
        check(acc.achv.kills_improvised == 4 and #cast == 1 and cast[1] == 4,
            "a kill at 800: the tier already met is quiet, the one this kill reaches (801) is announced")

        Q, boss, bob, alice, acc = scene()
        push(KILLS, 200)
        settle()
        check(acc.achv.kills_improvised == 3 and notices(bob, "broadcast") == 1, "played to tier III: everyone is told")
    end

    T.section("issue #7: achv_tiers unlocked by a catch-up")
    do
        -- one tier short of achv_tiers III (150)
        local function nearly(acc)
            acc.total["achv.tiers"], acc.season["achv.tiers"], acc.achv.achv_tiers = 149, 149, 2
        end
        local Q, boss, bob, alice, acc = scene()
        nearly(acc)
        lower(boss, "kills_improvised", { 25, 250, 500, 5000, 12500 })
        minute()
        settle()
        check(acc.achv.achv_tiers == 3 and notices(bob, "broadcast") == 0, "online: the tier it unlocks in turn is quiet too")

        Q, boss, bob, alice, acc = scene()
        nearly(acc)
        lower(boss, "kills_improvised", { 25, 250, 500, 5000, 12500 })
        T.cmd(alice, "hello")
        settle()
        check(acc.achv.kills_improvised == 3 and acc.achv.achv_tiers == 3 and notices(bob, "broadcast") == 0,
            "at login: quiet as well")

        Q, boss, bob, alice, acc = scene()
        nearly(acc)
        push("zombie.kills.axe", 25)   -- tier I, below broadcast.minTier
        settle()
        check(acc.achv.achv_tiers == 3 and notices(bob, "broadcast") == 1, "reached by playing: announced as before")

        local function told(who)
            local cast = {}
            for _, x in ipairs(T.sentTo(who, "toast")) do
                if x.kind == "broadcast" then cast[#cast + 1] = x.id .. ":" .. x.tier end
            end
            return table.concat(cast, " ")
        end
        -- one kill brings a tier already met (I, lowered to 20) and one it reaches (II, 25), both below broadcast.minTier:
        -- achv_tiers III is news only when the played one is the 150th. sum: achv.tiers after it (the two and achv_tiers III)
        local function mixed(count, ceiling, sum)
            Q = boot()
            boss, bob = join{ name = "boss", admin = true }, join{ name = "bob" }
            alice, acc = join{ name = "alice", hours = 0 }
            push(KILLS, 24)
            minute()
            acc.total["achv.tiers"], acc.season["achv.tiers"], acc.achv.achv_tiers = count, count, 2
            lower(boss, "kills_improvised", { 20, 25, 1000, 5000, 12500 })
            if ceiling ~= nil then Q.Config.get().ceilings["achv.tiers"] = ceiling end
            settle()
            T.clearOutbox()
            local was = points(acc)
            push(KILLS, 1)
            minute()
            settle()
            local s, t, b = gained(acc, was)
            local kp, due = Q.Achievements.get("kills_improvised").pts, Q.Achievements.get("achv_tiers").pts[3]
            due = due + kp[1] + kp[2]
            check(s == due and t == due and b == due and acc.total["achv.tiers"] == sum and acc.season["achv.tiers"] == sum,
                count .. " before: each tier paid once (" .. s .. "/" .. t .. "/" .. b .. " of " .. due .. "), "
                .. acc.total["achv.tiers"] .. " tiers counted")
            return acc.achv.kills_improvised, acc.achv.achv_tiers, told(bob)
        end
        local k, a, cast = mixed(149, nil, 152)
        check(k == 2 and a == 3 and cast == "", "149 before: the caught-up tier is the 150th, nobody else is told (" .. cast .. ")")
        k, a, cast = mixed(148, nil, 151)
        check(k == 2 and a == 3 and cast == "achv_tiers:3", "148 before: the played one is the 150th, announced (" .. cast .. ")")
        k, a, cast = mixed(149, 1, 150)
        check(k == 2 and a == 3 and cast == "", "149 before, a ceiling of 1 a minute: quiet (" .. cast .. ")")

        -- the same over two achievements of one stat: zombie_kills I and h_extinction already met, zombie_kills II played
        local function across(count)
            Q = boot()
            boss, bob = join{ name = "boss", admin = true }, join{ name = "bob" }
            alice, acc = join{ name = "alice", hours = 0 }
            push("zombie.kills", 99)
            minute()   -- the poll is done: the kill below comes before the next one
            lower(boss, "zombie_kills", { 90, 100, 1000, 5000, 12500 })
            lower(boss, "h_extinction", { 99 })
            acc.total["achv.tiers"], acc.season["achv.tiers"], acc.achv.achv_tiers = count, count, 2
            settle()
            T.clearOutbox()
            push("zombie.kills", 1)
            settle()
            check(acc.achv.zombie_kills == 2 and acc.achv.h_extinction == 1 and acc.achv.achv_tiers == 3,
                count .. " before, two achievements of one stat: all unlocked")
            return told(bob)
        end
        cast = across(148)
        check(cast == "", "the two caught-up ones reach 150: quiet (" .. cast .. ")")
        cast = across(147)
        check(cast == "achv_tiers:3", "the played one is the 150th: announced (" .. cast .. ")")

        -- achv_tiers itself lowered: its caught-up tier III counts in achv.tiers too, and must not take the played one along
        local function collector(count)
            Q = boot()
            boss, bob = join{ name = "boss", admin = true }, join{ name = "bob" }
            alice, acc = join{ name = "alice", hours = 0 }
            minute()   -- the poll is done: the kills below come before the next one
            acc.total["achv.tiers"], acc.season["achv.tiers"], acc.achv.achv_tiers = count, count, 2
            lower(boss, "achv_tiers", { 10, 50, 140, 150, 450 })
            settle()
            T.clearOutbox()
            for _, list in ipairs({ acc.day.quests, acc.week.quests }) do   -- only the achievements may pay
                for _, q in pairs(list) do q.state = "done" end
            end
            local was = points(acc)
            push("zombie.kills.axe", 25)   -- one tier, below broadcast.minTier
            minute()   -- and a poll after it pays nothing more
            settle()
            local s, t, b = gained(acc, was)
            local due, d = Q.Achievements.get("kills_axe").pts[1], Q.Achievements.get("achv_tiers")
            for i = 3, acc.achv.achv_tiers do due = due + d.pts[i] end
            check(s == due and t == due and b == due, count .. " before: each tier paid once (" .. s .. "/" .. t .. "/" .. b
                .. " of " .. due .. ")")
            return acc.achv.achv_tiers, acc.total["achv.tiers"], told(bob)
        end
        local tier, sum
        tier, sum, cast = collector(148)
        check(tier == 4 and sum == 151 and cast == "achv_tiers:4",
            "148 before, tier III lowered to 140: III is quiet, IV reached by playing (150) is announced (" .. cast .. ")")
        tier, sum, cast = collector(147)
        check(tier == 3 and sum == 149 and cast == "", "147 before: only the caught-up III, quiet (" .. cast .. ")")

        -- a second achievement of achv.tiers, met by the same played tier: the first one's unlock must not make it a catch-up
        Q, boss, bob, alice, acc = scene()
        nearly(acc)
        T.advance(700)
        local r = T.cmd(boss, "admin", { op = "cfg.apply", summary = "t", changes = Q.Util.encode({ { op = "set", path = "custom.twin",
            value = { name = "Twin", cat = "quest", stat = "achv.tiers", tiers = { 150 }, pts = { 10 } } } }) })
        Q.Config.get().broadcast.perMinute = 5
        settle()
        T.clearOutbox()
        push("zombie.kills.axe", 25)
        settle()
        cast = told(bob)
        check(r ~= nil and r.ok and acc.achv["c:twin"] == 1 and string.find(cast, "achv_tiers:3", 1, true) ~= nil
            and string.find(cast, "c:twin:1", 1, true) ~= nil, "two achievements of achv.tiers: both announced (" .. cast .. ")")
    end

    T.section("issue #7: a stat at its ceiling, the tracker panel, players the poll leaves alone")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local alice, acc = join{ name = "alice", hours = 0 }
        alice.perks[Perks.Axe] = 9
        minute()
        check(acc.total["level.Axe"] == 9 and acc.achv.skill_axe == 4, "axe level 9: tier IV")
        lower(boss, "skill_axe", { 2, 4, 6, 8, 9 })
        minute()
        check(acc.achv.skill_axe == 5, "tier V lowered to 9: no level left to gain, no new login needed")

        Q, boss, _, alice, acc = scene()
        T.cmd(alice, "pin", { id = "a:kills_improvised", on = true })
        T.cmd(alice, "track", { on = true })   -- the tracker panel only: she never opened the window
        lower(boss, "kills_improvised", { 25, 250, 500, 5000, 12500 })
        settle()   -- the settings change itself sends a full state
        T.clearOutbox(alice)
        minute()
        settle()
        local d = T.lastOf(alice, "delta")
        check(T.lastOf(alice, "state") == nil and d ~= nil and d.trk ~= nil and d.trk.kills_improvised.t == 3
            and d.trk.kills_improvised.v == 800, "the tracker panel hears of it with the window closed")
        T.die(alice)
        check(Q.Sync.dirtyMap.alice ~= nil and Q.Sync.dirtyMap.alice.trk, "a death refreshes the tracker (one-life progress)")

        local function held(name, set)
            local _, b, _, a, ac = scene()
            lower(b, "kills_improvised", { 25, 250, 500, 5000, 12500 })
            set(a, ac)
            minute()
            check(ac.achv.kills_improvised == 2, name .. ": the poll changes nothing")
        end
        held("read-only save", function() MinidoracatQuest.Store.readOnly = true end)
        held("not imported yet", function(_, ac) ac.imported = nil end)
        held("dead", function(a) a.dead = true end)

        Q, boss, bob, alice, acc = scene()
        lower(boss, "kills_improvised", { 25, 250, 500, 5000, 12500 })
        local was, start = Q.Util.encode({ acc.achv, acc.points, acc.titles or {} }), points(acc)
        Q.Store.readOnly = true
        T.cmd(alice, "hello")
        check(Q.Util.encode({ acc.achv, acc.points, acc.titles or {} }) == was, "read-only save: a login catches nothing up")
        Q.Store.readOnly = false
        for _ = 1, 2 do T.cmd(alice, "hello") end
        local s, t, b = gained(acc, start)
        local due = Q.Achievements.get("kills_improvised").pts[3]
        check(acc.achv.kills_improvised == 3 and s == due and t == due and b == due, "writable again: tier III, paid once")
    end

    T.section("issue #7: a revoked tier is not handed back; state.achvOff and trk")
    do
        local _, boss, _, alice, acc = scene()
        push(KILLS, 2200)   -- 3000: tier III
        T.cmd(alice, "pin", { id = "a:kills_improvised", on = true })
        T.cmd(alice, "watch", { on = true })
        T.advance(700)
        local r = T.cmd(boss, "admin", { op = "achv.revoke", user = "alice", achId = "kills_improvised", tier = 2, reason = "t" })
        local was = points(acc)
        for _ = 1, 3 do minute() end
        local s, t, b = gained(acc, was)
        check(r ~= nil and r.ok and acc.achv.kills_improvised == 2 and s == 0 and t == 0 and b == 0,
            "revoked to tier II: three polls later still tier II, no points")
        T.cmd(alice, "watch", { on = true })
        local st = T.lastOf(alice, "state")
        check(st.achvOff ~= nil and st.achvOff.kills_improvised == 2750 and st.trk.kills_improvised.v == 3000
            and st.trk.kills_improvised.off == 2750,
            "the state carries what was taken off (2750); trk.v stays the count (3000), as an older client reads it")
        push(KILLS, 749)
        check(acc.achv.kills_improvised == 2, "749 more: not yet")
        push(KILLS, 1)
        check(acc.achv.kills_improvised == 3, "750 more: tier III again")
    end

    T.section("issue #7: one-life achievements, first login of an old character")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local alice, acc = join{ name = "alice", hours = 50 * 24 }
        minute()
        check(acc.achv.life_days == 2, "50 days: tier II (30)")
        T.die(alice)
        T.disconnect(alice)
        alice = join{ name = "alice", hours = 5 * 24 }
        minute()
        check(acc.life["life.days"] == 5 and acc.total["life.days"] == 50, "a new character on day 5")
        lower(boss, "life_days", { 7, 30, 40, 365, 730 })
        minute()
        check(acc.achv.life_days == 3, "tier III lowered to 40: the earlier life of 50 days still counts")

        local old, oa = join{ name = "oldie", hours = 40 * 24, kills = 5 }
        T.cmd(old, "records", {})
        local row
        for _, x in ipairs(T.lastOf(old, "records").rows) do if x.stat == "life.days" then row = x end end
        check(row ~= nil and row.life == 40 and row.total == 40, "a 40-day character's first login: this life reads 40 at once")
        check(oa.achv.h_pacifist == nil and oa.total["pacifist.days"] == nil, "with kills: no days without killing")
    end

    T.section("issue #7: Pacifist at the first login pays no exchangeable points")
    do
        local Q = boot()
        local bob = join{ name = "bob" }
        local vet, acc = join{ name = "vet", hours = 10 * 24 }
        for _ = 1, 2 do minute() end
        settle()
        check(acc.achv.h_pacifist == 1 and acc.titles.h_pacifist == true, "10 days, no kills: unlocked with its title")
        local once = Q.Achievements.get("life_days").pts[1] + Q.Achievements.get("h_pacifist").pts[1]
        local function lifetimeOnly()
            return acc.points.season == 0 and acc.points.balance == 0 and acc.points.total == once
        end
        check(lifetimeOnly(), "the points are lifetime only (" .. acc.points.season .. "/" .. acc.points.total .. "/" ..
            acc.points.balance .. ")")
        T.cmd(vet, "hello")
        minute()
        settle()
        check(lifetimeOnly(), "another login and poll add nothing")
        check(notices(vet, "achv") == 0 and notices(vet, "achvMany") == 0 and notices(bob, "broadcast") == 0,
            "and nobody is told, like the rest of the import")

        -- a save this version must not write (Store.readOnly): the login leaves the account for a later one
        local ro, ra = join{ name = "ro", hours = 0 }
        ra.imported, ro.hours = nil, 10 * 24
        local was0 = Q.Util.encode(ra)
        Q.Store.readOnly = true
        T.cmd(ro, "hello")
        check(Q.Util.encode(ra) == was0, "read-only save: a first login changes nothing")
        Q.Store.readOnly = false
        for _ = 1, 2 do T.cmd(ro, "hello") end
        check(ra.achv.h_pacifist == 1 and ra.points.total == once and ra.points.balance == 0,
            "writable again: imported once (" .. ra.points.total .. ")")

        local young, ya = join{ name = "young", hours = 5 * 24 }
        minute()
        local was = points(ya)
        young.hours = 7 * 24
        minute()
        local lifeI = Q.Achievements.get("life_days").pts[1]
        local s, _, b = gained(ya, was)
        check(ya.achv.h_pacifist == 1 and s == 30 + lifeI and b == 30 + lifeI,
            "joined on day 5, day 7 reached by playing: season and balance as before")
    end

    -- ===== issue #8: rules.achvNoRank =====
    local ACH = "kills_improvised"   -- tiers 25 / 250 / 1000 for 10 / 20 / 30 points
    local function set(boss, path, value)
        T.advance(700)
        local r = T.cmd(boss, "admin", { op = "cfg.apply", summary = "t",
            changes = MinidoracatQuest.Util.encode({ { op = "set", path = path, value = value } }) })
        return r ~= nil and r.ok == true and r or nil
    end
    local function noRank(boss, on) return set(boss, "rules.achvNoRank", on) ~= nil end
    local function revoke(boss, user, id, tier)
        T.advance(700)
        local r = T.cmd(boss, "admin", { op = "achv.revoke", user = user, achId = id, tier = tier, reason = "t" })
        return r ~= nil and r.ok == true
    end
    local function is(acc, was, s, t, b)
        local s1, t1, b1 = gained(acc, was)
        return s1 == s and t1 == t and b1 == b, " (" .. s1 .. "/" .. t1 .. "/" .. b1 .. ")"
    end
    local function marks(acc, id) return acc.achvNoRank and acc.achvNoRank[id] or nil end
    local function capture(Q)   -- the "points" and "revoke" rows written from here on
        local rows, write = {}, Q.EventLog.write
        Q.EventLog.write = function(kind, user, f)
            if kind == "points" or kind == "revoke" then rows[#rows + 1] = { k = kind, u = user, f = f } end
            return write(kind, user, f)
        end
        return rows
    end

    T.section("issue #8: off, on, off again: each tier keeps the rule it was unlocked under")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local _, acc = join{ name = "alice", hours = 0 }
        check(Q.Config.get().rules.achvNoRank == false, "off by default")
        local rows = capture(Q)
        local was = points(acc)
        push(KILLS, 25)
        local ok, got = is(acc, was, 10, 10, 10)
        check(ok and marks(acc, ACH) == nil and rows[#rows].f.noRank == nil, "off: tier I adds 10 to all three" .. got)
        was = points(acc)
        check(noRank(boss, true) and is(acc, was, 0, 0, 0), "switching it on changes none of the three numbers")
        push(KILLS, 225)
        ok, got = is(acc, was, 0, 20, 20)
        check(ok and marks(acc, ACH) == 2, "on: tier II adds 20 to the balance and the lifetime number, not the season" .. got)
        local ev = rows[#rows]
        check(ev.k == "points" and ev.f.kind == "achv" and ev.f.n == 20 and ev.f.noRank == true, "its event row says so")
        Q.Points.award(acc, "alice", 40, "quest", "t")
        ok, got = is(acc, was, 40, 60, 60)
        check(ok and rows[#rows].f.noRank == nil, "on: quest points still add to all three" .. got)
        was = points(acc)
        check(noRank(boss, false) and is(acc, was, 0, 0, 0), "switching it off adds nothing back")
        push(KILLS, 750)
        ok, got = is(acc, was, 30, 30, 30)
        check(ok and marks(acc, ACH) == 2, "off again: tier III adds 30 to all three" .. got)

        -- the save keeps what each tier did: revoked one by one after a restart, with the option on or off
        Q = T.boot({ sandbox = { AdminRoles = "admin" }, keepGmd = true, keepFiles = true })
        T.tick(2)
        boss = join{ name = "boss", admin = true }
        _, acc = join{ name = "alice" }
        rows = capture(Q)
        check(noRank(boss, true), "on for the revokes")
        was = points(acc)
        check(revoke(boss, "alice", ACH, 2) and is(acc, was, -30, -30, 0) and marks(acc, ACH) == 2
            and rows[#rows].f.pts == 30 and rows[#rows].f.noRank == nil, "tier III back: 30 off the season and the lifetime number")
        was = points(acc)
        check(revoke(boss, "alice", ACH, 1) and is(acc, was, 0, -20, 0) and marks(acc, ACH) == nil
            and rows[#rows].f.pts == 20 and rows[#rows].f.noRank == 20, "tier II back: 20 off the lifetime number, the season keeps its points")
        was = points(acc)
        check(revoke(boss, "alice", ACH, 0) and is(acc, was, -10, -10, 0) and acc.achv[ACH] == nil, "tier I back: 10 off both")

        -- earned again under the other rule
        was = points(acc)
        push(KILLS, 250)
        ok, got = is(acc, was, 0, 30, 30)
        check(ok and marks(acc, ACH) == 3, "earned again while on: tiers I and II stay out of the season" .. got)
        noRank(boss, false)
        push(KILLS, 750)
        was = points(acc)
        check(revoke(boss, "alice", ACH, 0) and is(acc, was, -30, -60, 0) and marks(acc, ACH) == nil
            and rows[#rows].f.pts == 60 and rows[#rows].f.noRank == 30, "three tiers back at once: only tier III's 30 leaves the season")
        was = points(acc)
        push(KILLS, 1000)
        check(is(acc, was, 60, 60, 60) and marks(acc, ACH) == nil, "earned again while off: all three, nothing marked")
    end

    T.section("issue #8: several tiers at once, login catch-up, first login")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local alice, acc = join{ name = "alice", hours = 0 }
        push(KILLS, 100)   -- tier I while off
        noRank(boss, true)
        local was = points(acc)
        check(lower(boss, ACH, { 25, 50, 75, 5000, 12500 }) and is(acc, was, 0, 0, 0), "thresholds lowered: nothing yet")
        minute()
        local ok, got = is(acc, was, 0, 50, 50)
        check(ok and acc.achv[ACH] == 3 and marks(acc, ACH) == 6, "tiers II and III in one step: both marked" .. got)

        T.disconnect(alice)
        T.advance(700)
        was = points(acc)
        lower(boss, ACH, { 25, 50, 75, 90, 12500 })
        join{ name = "alice" }
        minute()
        ok, got = is(acc, was, 0, 50, 50)
        check(ok and acc.achv[ACH] == 4 and marks(acc, ACH) == 14, "tier IV reached while away, unlocked at login: not in the season" .. got)
        was = points(acc)
        check(revoke(boss, "alice", ACH, 0) and is(acc, was, -10, -110, 0), "all four back: only tier I leaves the season")

        local rows = capture(Q)
        local _, vet = join{ name = "vet", hours = 60 * 24, kills = 5000 }
        minute()
        check(vet.imported and vet.achv.zombie_kills ~= nil and vet.points.season == 0 and vet.points.balance == 0
            and vet.points.total > 0 and marks(vet, "zombie_kills") == nil, "an old character's first login: lifetime points only, as ever")
        local marked = 0
        for _, r in ipairs(rows) do if r.u == "vet" and r.f.noRank ~= nil then marked = marked + 1 end end
        check(marked == 0, "its import rows carry no noRank")
    end

    T.section("issue #8: season rank, participation reward, next season")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        check(noRank(boss, true), "on for the whole season")
        local acc = {}
        for _, u in ipairs({ "ann", "ben", "cat" }) do
            local _, a = join{ name = u, hours = 0 }
            acc[u] = a
        end
        push(KILLS, 1000, "ann")            -- 60 achievement points and no quest
        Q.Points.award(acc.ben, "ben", 249, "quest", "t")
        push(KILLS, 250, "ben")             -- 249 + 30 achievement points
        Q.Points.award(acc.cat, "cat", 250, "quest", "t")
        check(acc.ann.points.season == 0 and acc.ann.points.total >= 60 and acc.ben.points.season == 249
            and acc.ben.points.total >= 279, "season points: 0 / 249 / 250")
        local pb, tb = Q.Boards.rebuild("points", "season", T.now), Q.Boards.rebuild("points", "total", T.now)
        check(pb.rank.cat == 1 and pb.rank.ben == 2 and pb.rank.ann == nil, "season board: cat, ben; ann is not on it")
        check(tb.rank.ben == 1 and tb.rank.cat == 2 and tb.rank.ann == 3, "all-time board: ben is ahead, ann is on it")
        local s = Q.Store.root().season
        T.now = s.endMs + 1000
        T.tick(15)
        check(s.state == "review" and #s.frozen.rows == 2 and s.frozen.rows[1].user == "cat" and s.frozen.rows[1].pts == 250
            and s.frozen.rows[2].pts == 249, "frozen: 250 and 249, no row for ann")
        noRank(boss, false)
        check(#s.frozen.rows == 2 and s.frozen.rows[2].pts == 249, "switched off during the review: the frozen list stays")
        noRank(boss, true)
        local a, b = Q.Store.account("ben"), Q.Store.account("cat")
        local wa, wb = points(a), points(b)
        T.advance(700)
        local r = T.cmd(boss, "admin", { op = "season.confirm" })
        local joined = Q.Achievements.get("season").pts[1]   -- the payout unlocks "season joined" tier I too
        local sa, _, ba = gained(a, wa)
        local sb, _, bb = gained(b, wb)
        check(r and r.ok and a.achv.season == 1 and ba - joined == 400 and bb - joined == 700,
            "paid: 249 gets rank 2 only (400), 250 gets rank 1 and participation (700) (" .. ba .. "/" .. bb .. ")")
        check(sa == 0 and sb == 0, "an achievement unlocked by the payout stays out of the new season")
        push(KILLS, 750, "ben")
        Q.Points.award(a, "ben", 15, "quest", "t")
        check(a.sno == s.no and a.points.season == 15, "the new season follows the option too")
    end

    T.section("issue #8: a daily quest done in play; the achievement for achievement tiers")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local _, acc = join{ name = "alice", hours = 0 }
        noRank(boss, true)
        local rows, was = capture(Q), points(acc)
        for i = 1, 3 do push(acc.day.quests[i].stat, acc.day.quests[i].target) end
        local ranked, all, quests = 0, 0, 0
        for _, r in ipairs(rows) do
            if r.f.kind ~= "achv" then
                quests, ranked = quests + 1, ranked + r.f.n
                check(r.f.noRank == nil, "a " .. r.f.kind .. " row carries no noRank")
            end
            all = all + r.f.n
        end
        local ok, got = is(acc, was, ranked, all, all)
        check(quests >= 3 and ranked > 0 and ok, "three daily quests: their points count in the season, achievements do not" .. got)

        local at = Q.Achievements.get("achv_tiers")
        local cur = acc.achv.achv_tiers or 0
        acc.total["achv.tiers"] = at.tiers[cur + 1] - 1
        was = points(acc)
        push(KILLS, 1000)
        check(acc.achv.achv_tiers == cur + 1 and points(acc)[1] == was[1] and math.floor(marks(acc, "achv_tiers") / 2 ^ cur) % 2 == 1,
            "unlocked through another achievement: outside the season too, and marked")
        was = points(acc)
        local revoked = revoke(boss, "alice", "achv_tiers", cur)
        ok, got = is(acc, was, 0, -at.pts[cur + 1], 0)
        check(revoked and ok, "revoked: the season keeps its points" .. got)
    end

    T.section("issue #8: with the death wipe on; config.json, undo, a wrong value")
    do
        local Q = boot()
        local boss = join{ name = "boss", admin = true }
        local alice, acc = join{ name = "alice", hours = 0 }
        noRank(boss, true)
        check(set(boss, "rules.deathWipe", true) ~= nil, "both options on")
        push(KILLS, 250)
        Q.Points.award(acc, "alice", 50, "quest", "t")
        local was = points(acc)
        T.die(alice)
        local firstDeath = Q.Achievements.get("h_first_death").pts[1]
        local ok, got = is(acc, was, -50, firstDeath, firstDeath)
        check(ok and acc.points.season == 0, "a death empties the season; the first-death achievement does not refill it" .. got)
        Q.Points.award(acc, "alice", 40, "quest", "t")
        check(revoke(boss, "alice", ACH, 0) and acc.points.season == 40, "a tier revoked after it takes nothing off the points earned since")

        local file = "MinidoracatQuest/servertest/config.json"
        local function edit(text)
            T.files[file] = { lines = { text } }
            T.advance(Q.Config.POLL_MS)
            T.tick(1)
            return Q.Config.file.status.ok, Q.Config.get().rules.achvNoRank
        end
        local ok1, v1 = edit('{ "rules": { "achvNoRank": false } }')
        check(ok1 == true and v1 == false and Q.Config.get().rules.deathWipe == false, "config.json turns it off, the key it leaves out is the default")
        local okOn, vOn = edit('{ "rules": { "achvNoRank": true } }')
        check(okOn == true and vOn == true, "config.json turns it on")
        edit('{ "rules": { "achvNoRank": false } }')
        local ok2, v2 = edit('{ "rules": { "achvNoRank": 1 } }')
        check(ok2 == false and Q.Config.file.status.path == "rules.achvNoRank" and v2 == false, "a value that is not true or false is refused with its path")
        local r = set(boss, "rules.achvNoRank", true)
        T.advance(700)
        local u = T.cmd(boss, "admin", { op = "cfg.undo", historyId = r and r.historyId })
        check(r ~= nil and u ~= nil and u.ok and Q.Config.get().rules.achvNoRank == false, "undo in the change history turns it off again")
    end

    T.section("season review: the #1 of another board is listed and can be excluded")
    do
        -- ten accounts fill the top 10; dan has points below the participation minimum, ann none at all
        local function frozen()
            local Q = boot()
            local boss = join{ name = "boss", admin = true }
            noRank(boss, true)
            for i = 1, 10 do
                local _, acc = join{ name = "p" .. i, hours = 0 }
                Q.Points.award(acc, "p" .. i, 300 + i, "quest", "t")
            end
            local _, ann = join{ name = "ann", hours = 0 }
            local _, dan = join{ name = "dan", hours = 0 }
            push(KILLS, 1000, "ann")
            push("fish.caught", 2, "dan")
            push("build.count", 2, "dan")
            push("craft.count", 2, "p10")
            Q.Points.award(dan, "dan", 40, "quest", "t")
            ann.anomalies = 2
            local s = Q.Store.root().season
            T.now = s.endMs + 1000
            T.tick(15)
            return Q, boss, s, ann, dan
        end
        local function admin(boss, op, args)
            T.advance(700)
            args = args or {}
            args.op = op
            return T.cmd(boss, "admin", args) or {}
        end
        local function by(list, user)
            for _, r in ipairs(list or {}) do if r.user == user then return r end end
        end
        local function ids(r) return r and r.boards and table.concat(r.boards, ",") or "" end

        local Q, boss, s, ann, dan = frozen()
        check(s.state == "review" and #s.frozen.rows == 10 and by(s.frozen.rows, "ann") == nil, "ten overall ranks, ann not among them")
        ann, dan = Q.Store.account("ann"), Q.Store.account("dan")
        Q.Points.award(dan, "dan", 7, "quest", "t")
        check(ann.anomalies == 0 and dan.points.season == 7, "their accounts are in the next season already")
        local r = admin(boss, "season.review")
        local a, d = by(r.firsts, "ann"), by(r.firsts, "dan")
        check(#r.rows == 10 and #r.firsts == 2 and a and d and a.rank == nil, "both listed after the ranks, without one")
        check(a.pts == 0 and a.anomalies == 2 and d.pts == 40 and d.anomalies == 0, "with the points and anomalies of the season reviewed")
        check(ids(d) == "built,fish" and string.find(ids(a), "achv_tiers", 1, true) ~= nil, "all their boards on one entry: " .. ids(d) .. " / " .. ids(a))
        check(ids(by(r.rows, "p10")) == "crafted" and by(r.firsts, "p10") == nil and by(r.rows, "p9").boards == nil,
            "who has an overall rank gets the board on that row")

        check(admin(boss, "season.exclude", { user = "ann", on = true, reason = "" }).code == "BAD_ARGS", "a reason is needed here too")
        check(admin(boss, "season.exclude", { user = "boss", on = true, reason = "x" }).code == "NOT_FOUND", "an account on neither list is refused")
        check(admin(boss, "season.exclude", { user = "dan", on = true, reason = "x" }).ok and admin(boss, "season.exclude", { user = "dan", on = false }).ok,
            "excluded and included again")
        r = admin(boss, "season.exclude", { user = "ann", on = true, reason = "duped kills" })
        check(r.ok == true, "ann can be excluded (" .. tostring(r.code) .. ")")
        a = by(admin(boss, "season.review").firsts, "ann")
        check(a.excluded == true and a.reason == "duped kills", "the list shows it")
        check(admin(boss, "season.confirm").ok and ann.titles.s1_first_achv_tiers == nil and ann.titles.s1_first_kills == nil,
            "her board titles are not granted")
        local h = Q.Store.root().seasons[1].firsts
        check(h.achv_tiers == nil and h.fish == "dan" and dan.titles.s1_first_fish == true, "nor passed on to #2; dan keeps his")
        check(Q.Store.account("p10").titles.s1_top1 == true and dan.titles.s1_top10 == nil and dan.points.balance == 47,
            "the overall ranks are paid as before, a #1 without a rank gets the title only")

        -- a season an older version froze, a board removed since, and the titles switched off
        Q, boss, s = frozen()
        s.frozen.firstInfo = nil
        s.frozen.firsts.gone_board = "ann"
        check(set(boss, "rewards.firstTitles", false) ~= nil, "titles for #1 off")
        r = admin(boss, "season.review")
        a = by(r.firsts, "ann")
        check(a and a.pts == nil and a.anomalies == nil and string.find(ids(a), "gone_board", 1, true) ~= nil,
            "still listed, points unknown, the removed board by its id")
        check(admin(boss, "season.exclude", { user = "ann", on = true, reason = "x" }).ok and admin(boss, "season.confirm").ok
            and Q.Store.root().seasons[1].firsts.achv_tiers == nil, "and excluded from the history")
    end

    T.section("a revoke takes the tiers off the achievement count too")
    do
        local TIERS = "achv.tiers"
        local function counts(acc) return acc.total[TIERS] or 0, acc.season[TIERS] or 0 end
        local function expect(acc, total, season, msg)
            local t, s = counts(acc)
            check(t == total and s == season, msg .. " (" .. t .. "/" .. s .. ", expected " .. total .. "/" .. season .. ")")
        end
        local function sum(acc)
            local n = 0
            for _, t in pairs(acc.achv) do n = n + t end
            return n
        end
        local function start(o)
            local Q = boot()
            local boss = join{ name = "boss", admin = true }
            o = o or {}
            o.name, o.hours = "alice", o.hours or 0
            local p, acc = join(o)
            return Q, boss, acc, p
        end

        local Q, boss, acc = start()
        push(KILLS, 1000)
        expect(acc, 3, 3, "three tiers")
        check(revoke(boss, "alice", ACH, 1), "two revoked")
        expect(acc, 1, 1, "both numbers drop by two")
        push(KILLS, 1000)
        check(acc.achv[ACH] == 3, "earned again")
        expect(acc, 3, 3, "counted once")
        check(revoke(boss, "alice", ACH, 0), "all revoked")
        expect(acc, 0, 0, "nothing left")

        -- tiers of an earlier season
        Q, boss, acc = start()
        push(KILLS, 1000)
        local before = sum(acc)
        T.now = Q.Store.root().season.endMs + 1000
        T.tick(15)
        acc = Q.Store.account("alice")
        push("zombie.kills.axe", 25)
        local new = acc.season[TIERS]
        check(new >= 1 and acc.total[TIERS] == before + new, "a new season with " .. new .. " new")
        check(revoke(boss, "alice", ACH, 1), "two tiers of the last season revoked")
        expect(acc, before + new - 2, new, "off the lifetime number only")
        push(KILLS, 1000)
        expect(acc, before + new, new + 2, "earned again in this season")
        check(revoke(boss, "alice", ACH, 0), "all three revoked")
        expect(acc, before + new - 3, new, "the season loses the two earned in it")

        -- tiers imported at the first login; tiers from before a death with rules.deathWipe
        Q, boss, acc = start{ kills = 1000, hours = 24 * 40 }
        local imported = sum(acc)
        check(imported > 1 and acc.total[TIERS] == imported and acc.season[TIERS] == nil, imported .. " imported tiers, none in the season")
        push(KILLS, 25)
        expect(acc, imported + 1, 1, "one earned")
        check(revoke(boss, "alice", "zombie_kills", 0), "the imported kills revoked")
        expect(acc, sum(acc), 1, "the season keeps the one earned")

        local p
        Q, boss, acc, p = start()
        check(set(boss, "rules.deathWipe", true) ~= nil, "the death wipe on")
        push(KILLS, 1000)
        T.die(p)
        push("zombie.kills.axe", 25)
        local s = acc.season[TIERS]
        check(revoke(boss, "alice", ACH, 0), "tiers from before the death revoked")
        expect(acc, sum(acc), s, "the season keeps those since")

        -- a season that began under an older version: whose tiers its number is made of is not known, so they may come
        -- off it; what is earned after the update is known, and stays
        Q, boss, acc = start()
        push(KILLS, 1000)
        acc.achvSeason = nil
        check(revoke(boss, "alice", ACH, 1), "no record, two revoked")
        expect(acc, 1, 1, "off both")
        push("zombie.kills.axe", 25)
        expect(acc, 2, 2, "one earned after the update")
        check(revoke(boss, "alice", ACH, 0), "the last one revoked")
        expect(acc, 1, 1, "off both")
        Q, boss, acc = start()
        push(KILLS, 1000)
        acc.achvSeason = nil
        push("zombie.kills.axe", 25)
        check(revoke(boss, "alice", "kills_axe", 0) and revoke(boss, "alice", ACH, 0), "one from after the update, then the three from before")
        expect(acc, 0, 0, "nothing left")
        Q, boss, acc = start()
        push(KILLS, 1000)
        acc.achvSeason, acc.season[TIERS] = nil, nil     -- all of an earlier season
        push("zombie.kills.axe", 25)
        check(revoke(boss, "alice", ACH, 0), "three of an earlier season revoked")
        expect(acc, 1, 1, "the season keeps the one earned after the update")
        check(revoke(boss, "alice", "kills_axe", 0), "that one revoked")
        expect(acc, 0, 0, "nothing left")

        -- a tier over the ceiling a minute (ceilings, lowered by the owner) is not counted: a revoke must not take it off
        local alice
        local function capped(n, tiers)
            Q, boss, acc, alice = start()
            if tiers then check(lower(boss, ACH, tiers), "thresholds lowered") end
            Q.Config.get().ceilings[TIERS] = n
        end
        local function two()   -- in the same minute
            Q.Stats.add("alice", KILLS, 25)
            Q.Stats.add("alice", "zombie.kills.axe", 25)
        end
        capped(1)
        two()
        check(acc.achv.kills_axe == 1 and acc.achv[ACH] == 1, "two tiers in a minute")
        expect(acc, 1, 1, "one counted")
        check(revoke(boss, "alice", "kills_axe", 0), "the uncounted one revoked")
        expect(acc, 1, 1, "nothing comes off")
        T.advance(60000)
        push("zombie.kills.axe", 25)
        expect(acc, 2, 2, "earned again, counted")
        check(revoke(boss, "alice", "kills_axe", 0), "revoked again")
        expect(acc, 1, 1, "and now it comes off")
        capped(2, { 25, 26, 27, 5000, 12500 })
        push(KILLS, 27)
        expect(acc, 2, 2, "three tiers at once, two counted")
        check(revoke(boss, "alice", ACH, 2), "tier III revoked")
        expect(acc, 2, 2, "the one over the ceiling")
        check(revoke(boss, "alice", ACH, 1), "tier II revoked")
        expect(acc, 1, 1, "counted")
        capped(1)
        two()
        T.now = Q.Store.root().season.endMs + 1000
        T.tick(15)
        acc = Q.Store.account("alice")
        push("zombie.kills.spear", 25)
        expect(acc, 2, 1, "a new season, one earned")
        check(revoke(boss, "alice", "kills_axe", 0), "the uncounted one of the last season revoked")
        expect(acc, 2, 1, "nothing comes off")
        -- an account made only to be paid (a contract), its first login later: the import adds its own tiers and no others
        capped(1)
        two()
        acc.imported, alice.kills = nil, 1000
        T.cmd(alice, "hello")
        check(sum(acc) > 2, "tiers imported at the first login after them")
        expect(acc, sum(acc) - 1, 1, "all but the uncounted one")

        -- the achievements that look at the count
        local function progress(id)
            local d = Q.Achievements.get(id)
            return acc.total[d.stat] - (acc.achvOff and acc.achvOff[id] or 0)
        end
        Q, boss, acc = start()
        push(KILLS, 250)
        acc.total[TIERS], acc.achv.achv_tiers = 55, 2     -- planted: 55 counted, tier II held
        check(revoke(boss, "alice", "achv_tiers", 1), "the collector's own tier II revoked")
        check(acc.total[TIERS] == 54 and progress("achv_tiers") == 10, "its progress restarts at tier I's 10 (" .. progress("achv_tiers") .. ")")
        check(revoke(boss, "alice", ACH, 0) and acc.total[TIERS] == 52 and progress("achv_tiers") == 10 and acc.achv.achv_tiers == 1,
            "two tiers of another one revoked: still 10, tier I stays (" .. progress("achv_tiers") .. ")")
        T.advance(60000)
        T.tick(2)
        check(acc.achv.achv_tiers == 1, "and the poll gives nothing back")

        Q, boss, acc = start()
        push(KILLS, 250)
        acc.total[TIERS], acc.achv.achv_tiers, acc.achvOff = 100, 1, { achv_tiers = 40 }
        check(lower(boss, "achv_tiers", { 80, 90, 150, 300, 450 }) and progress("achv_tiers") == 60, "tier I raised to 80 with 60 counted for it")
        check(revoke(boss, "alice", ACH, 1) and progress("achv_tiers") <= 60 and acc.achv.achv_tiers == 1,
            "a revoke elsewhere does not raise it (" .. progress("achv_tiers") .. ")")
        T.advance(60000)
        T.tick(2)
        check(acc.achv.achv_tiers == 1, "nor unlock the next tier")

        -- revoked to nothing, then another one: it has no tier to keep
        Q, boss, acc = start()
        push(KILLS, 1000)
        acc.total[TIERS], acc.achv.achv_tiers = 14, 1
        check(revoke(boss, "alice", "achv_tiers", 0) and progress("achv_tiers") == 0, "the collector revoked to nothing")
        push("zombie.kills.axe", 25)
        check(progress("achv_tiers") == 1 and revoke(boss, "alice", ACH, 1), "one earned, two of another one revoked")
        check(acc.total[TIERS] == 12 and progress("achv_tiers") == 0 and acc.achv.achv_tiers == nil,
            "its progress stops at 0, not below (" .. progress("achv_tiers") .. ")")
    end
end
