--[[
Fake PZ environment: loads the REAL mod Lua so scenario files can assert behaviour
(scripts/smoke_harness.lua runs t_*.lua in order). Shape follows MinidoracatSafehouseFor42 scripts/harness/env.lua.
This is standard Lua, not Kahlua: next/xpcall/table.sort misuse is verify_mod.py's job; Lua 5.4 prints 5.0 as
"5.0" while Kahlua prints "5" -- never assert on strings built from floats.
Fake objects implement only what the mod calls; add missing engine pieces here, not in scenario files.

Quick reference
  T.boot{ sandbox = { Key = v }, sp = bool, steam = bool, keepGmd = bool, keepFiles = bool, beforeStart = fn, noStart = bool }
      server boot (MP dedicated by default): loads shared+server, then OnInitGlobalModData -> OnLoadedMapZones ->
      OnServerStarted. sp = true: single player, loads shared+server+client in one process (isServer/isClient both
      false); replies reach MinidoracatQuest.Client.receive and are also recorded in T.outbox.
  T.bootClient{}           MP client: loads shared+client (T.mode = "client").
  T.player{ name, admin, role, sid, x, y, z, num, oid, dead, noRole, offline }  online IsoPlayer (p.veh, p.hand)
  T.zombie{ oid, outfit, attacker, inWorld, owner, useless, cell, x, y, z, health }  IsoZombie; addZombiesInOutfitArea makes these at (x1, y1) with T.spawnHealth (default 2) (T.spawnCap limits
      how many it returns, like unloaded squares; T.spawnCalls records the calls; they report isExistInTheWorld() false
      like fresh zombies on a dedicated server, quest-hz-1026e; T.staleOwner = p makes them still owned by p,
      T.staleUseless = true keeps them useless (42.21; since 42.22 addZombiesInOutfit* clears it itself) and
      T.staleAttacker = p keeps p as their attacker, like a reused engine
      object); z:Kill(killer) fires OnZombieDead, sets z:isOnKillDone(), then (unless T.lateCorpse) z:becomeCorpse(): a zombie's corpse with
      a copy of its modData, its online id, its inventory (z:getInventory(), T.container: the corpse becomes its
      parent, IsoDeadBody.java:328, and the zombie gets a new one, :334) and the world age (T.worldAge, default 100) as
      death time, then the zombie's removeFromWorld (IsoDeadBody.java:298-424); z:die() is Kill(getAttackedBy()) (IsoGameCharacter.java:14623-14626: the
      server's path when the owner client reports the death, NetworkZombiePacker.java:92-93);
      cell = true: also in getCell():getZombieList() (T.cellZombies, a client's list; removeFromWorld takes it out,
      z.unregistered after z:getEmitter():unregister()).
      T.boot{ sp = true }: online id -1 (only the dedicated server hands them out) and spawns join the cell's list.
      Spawns fire OnZombieCreate; T.reuseZombie(z): the engine hands the object out again (OnZombieCreate, back in the
      cell's list, a new online id on the dedicated server, modData cleared: IsoZombie.java:4470-4471, isOnKillDone()
      false: VirtualZombieManager.java:280; the attacker and the inventory stay, resetForReuse never touches them:
      :4357-4476, VirtualZombieManager.java:271-329); T.poolCorpse(z, x, y): the engine makes a corpse of the object
      there straight from its pool (:193-200: reset the same way, no OnZombieCreate, no online id)
  T.body{ x, y, z, modData, oid, zombie, charId, deathTime, container } IsoDeadBody on that square (a player's corpse:
      the player's modData copied, :386); getSquare() is getCell()'s; oid = its ObjectID (default a new one; server and
      client share it); charId its online id
      (-1, and -1 after a keepGmd restart: not saved); highlight setters record into b.lit.
      T.bodiesAt(x, y, z), T.allBodies(), T.removed (removeCorpse calls { body, remote }); corpses stay over a
      T.boot{ keepGmd = true } restart, like the world save keeps them
  T.die(p): OnCharacterDeath, then p's corpse with a copy of p's modData and p's online id (IsoDeadBody.java:386);
      returns it.
  T.reanimate(b): the corpse leaves its square, a zombie in the cell's list takes its modData (:1989) and its inventory
      (:1977-1980, setInventory points it at the zombie: IsoGameCharacter.java:3360; also how a drag starts); returns it.
  T.square(x, y, z) -> nil | "water" | "solid" | other: getCell():getGridSquare for horde exits; T.sounds: addSound calls
  T.cmd(p, cmd, args, requestId)   fills protocol (+ requestId for mutations / admin mutation ops), advances 300 ms,
      fires OnClientCommand and returns the "result" or "admin" reply sent for it (nil when none).
  T.lastOf(p, cmd), T.sentTo(p, cmd), T.broadcastsOf(cmd), T.clientSent (sendClientCommand records)
  T.advance(ms), T.tick(n) (100 ms + OnTick + OnTickEvenPaused per step), T.fire(event, ...)
  T.files[path] = { lines }, T.failWrites, T.silentWrites, T.unreadable[path], T.logs, T.logged(fragment)
  T.gmd (Global ModData), T.missing (requires that found no file)
]]

local T = {}
T.MEDIA = "MOD/MinidoracatQuestFor42/Contents/mods/MinidoracatQuestFor42/42/media/lua"

-- ===== results =====
T.failures, T.passes = 0, 0
function T.check(ok, label)
    if ok then
        T.passes = T.passes + 1
        io.write("  PASS  " .. label .. "\n")
    else
        T.failures = T.failures + 1
        io.write("  FAIL  " .. label .. "\n")
    end
    return ok
end
function T.section(title) io.write(title .. "\n") end

-- ===== time, mode, log =====
T.now = 1790000000000
function getTimestampMs() return T.now end
function T.advance(ms) T.now = T.now + ms end

T.mode = "server"   -- "server" (MP dedicated) | "client" (MP client) | "sp"
function isServer() return T.mode == "server" end
function isClient() return T.mode == "client" end
-- the server options the MOD reads (MP: clients get every public option at connect); each boot resets them
T.serverOptions = { SleepAllowed = true }
function getServerOptions() return { getBoolean = function(_, k) return T.serverOptions[k] == true end } end

T.logs, T.prints = {}, {}
function writeLog(_, text) T.logs[#T.logs + 1] = text end
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    T.prints[#T.prints + 1] = table.concat(parts, " ")
    if T.verbose then io.write("    | " .. T.prints[#T.prints] .. "\n") end
end
function getText(key, ...) return key end
function getTextOrNull(key) return key end
function T.logged(fragment)
    for _, line in ipairs(T.logs) do
        if string.find(line, fragment, 1, true) then return true end
    end
    return false
end
function T.printed(fragment)
    for _, line in ipairs(T.prints) do
        if string.find(line, fragment, 1, true) then return true end
    end
    return false
end

-- ===== java-style list (size()/get(i), 0-based) =====
function T.javaList(items)
    items = items or {}
    local l = { _raw = items }
    function l:size() return #items end
    function l:get(i) return items[i + 1] end
    function l:add(v) items[#items + 1] = v return true end
    function l:isEmpty() return #items == 0 end
    function l:contains(v)
        for _, x in ipairs(items) do if x == v then return true end end
        return false
    end
    return l
end
ArrayList = { new = function() return T.javaList({}) end }

-- instanceof is Java isInstance (LuaManager.java:2948-2952): fake objects carry __class
function instanceof(obj, cls)
    return type(obj) == "table" and rawget(obj, "__class") == cls
end

Capability = setmetatable({}, { __index = function(_, k) return k end })

-- ===== events =====
T.handlers = {}
Events = setmetatable({}, {
    __index = function(_, name)
        return {
            Add = function(fn)
                local l = T.handlers[name] or {}
                l[#l + 1] = fn
                T.handlers[name] = l
            end,
            Remove = function(fn)
                local l = T.handlers[name] or {}
                for i, f in ipairs(l) do if f == fn then table.remove(l, i) break end end
            end,
        }
    end,
})
-- the network layer exists only from OnServerStarted (GameServer.java:1509 / :1533)
function T.fire(name, ...)
    if name == "OnServerStarted" then T.netUp = true end
    local l = T.handlers[name] or {}
    local copy = {}
    for i, f in ipairs(l) do copy[i] = f end
    for _, fn in ipairs(copy) do fn(...) end
end

-- ===== Global ModData (GlobalModData.java) =====
T.gmd = {}
ModData = {
    getOrCreate = function(tag)
        if T.gmd[tag] == nil then T.gmd[tag] = {} end
        return T.gmd[tag]
    end,
    get = function(tag) return T.gmd[tag] end,
    exists = function(tag) return T.gmd[tag] ~= nil end,
    remove = function(tag) T.gmd[tag] = nil end,
    request = function() end,
}

function T.deepcopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[T.deepcopy(k)] = T.deepcopy(x) end
    return out
end

-- ===== files: 42.23 ModStorage. T.files[path] is the mod's own root, T.files["Lua/" .. path] the legacy root =====
T.files = {}
T.failWrites = false
T.silentWrites = false   -- opens and closes fine but writes nothing (PrintWriter swallows IOException)
T.unreadable = {}
-- physical files by T.files key; t_files layers its own fault injection on these
function T.fileWriter(path, append)
    if T.failWrites then return nil end
    local f = T.files[path]
    if f == nil or not append then
        f = { lines = {} }
        T.files[path] = f
    end
    if T.silentWrites then
        return { writeln = function() end, write = function() end, close = function() end }
    end
    return {
        writeln = function(_, line)
            local cut = f.torn and #f.lines   -- a last line without its end: the text goes on in it
            f.torn = nil
            if cut and cut > 0 then f.lines[cut] = f.lines[cut] .. line else f.lines[#f.lines + 1] = line end
        end,
        write = function(_, text) f.lines[#f.lines + 1] = text end,
        close = function() end,
    }
end
function T.fileReader(path)
    local f = T.files[path]
    if f == nil or T.unreadable[path] then return nil end
    local i = 0
    return {
        readLine = function()
            i = i + 1
            return f.lines[i]
        end,
        close = function() end,
    }
end
function T.fileInput(path)
    local f = T.files[path]
    if not f or T.unreadable[path] then return nil end
    local eol = f.eol or "\n"
    local data = table.concat(f.lines, eol) .. (#f.lines > 0 and not f.torn and eol or "")
    local pos = 1
    return {
        available = function() return #data - pos + 1 end,
        skipBytes = function(_, n)
            local skipped = math.min(n, #data - pos + 1)
            pos = pos + skipped
            return skipped
        end,
        read = function() pos = pos + 1; return data:byte(pos - 1) or -1 end,
        readLine = function()
            if pos > #data then return nil end
            local nl = data:find("\n", pos, true) or #data + 1
            local line = data:sub(pos, nl - 1):gsub("\r$", "")
            pos = math.min(nl + 1, #data + 1)
            return line
        end,
        transferTo = function(_, out) out.copy(f) end,
        close = function() end,
    }
end
-- DataOutputStream; the mod only copies into it (transferTo)
function T.fileOutput(path)
    if T.failWrites then return nil end
    T.files[path] = { lines = {} }
    return {
        copy = function(f) if not T.silentWrites then T.files[path] = T.deepcopy(f) end end,
        close = function() end,
    }
end

-- ModStorage.java:217-231: reads fall back to the legacy root; writes only go to the mod's own root
local function selected(path)
    if T.files[path] == nil and T.files["Lua/" .. path] ~= nil then return "Lua/" .. path end
    return path
end
T.storage = {
    exists = function(_, path) return T.files[selected(path)] ~= nil end,
    reader = function(_, path) return T.fileReader(selected(path)) end,
    dataInput = function(_, path) return T.fileInput(selected(path)) end,
    writer = function(_, path) return T.fileWriter(path, false) end,
    appender = function(_, path) return T.fileWriter(path, true) end,
    dataOutput = function(_, path) return T.fileOutput(path) end,
    delete = function(_, path)   -- ModStorage.java:157-160: the mod's own root only
        local had = T.files[path] ~= nil
        T.files[path] = nil
        return had
    end,
}
function getModStorage() return T.storage end
function getMyDocumentFolder() return "cache" end
function fileExists(path)
    local own = string.match(path, "^cache/mod_storage/minidoracatquestfor42/(.*)$")
    if own then return T.files[own] ~= nil end
    local legacy = string.match(path, "^cache/(Lua/.*)$")
    return legacy ~= nil and T.files[legacy] ~= nil
end

function getServerName() return T.mode == "server" and "servertest" or "" end   -- LuaManager.java:4099-4105
T.world = "Riverside test"
function getWorld() return { getWorld = function() return T.world end } end    -- Core.gameSaveWorld
T.steam = false
function getSteamModeActive() return T.steam end

-- ServerWorldDatabase.java:766-788 (no profanity filter)
function isValidUserName(user)
    if type(user) ~= "string" then return false end
    local trimmed = string.gsub(string.gsub(user, "^%s+", ""), "%s+$", "")
    if trimmed == "" or string.find(user, "[;@%$,\\/%.'%?\"]") or #trimmed < 2 or #user > 32 then return false end
    return true
end

-- ===== sandbox =====
function T.resetSandbox()
    SandboxVars = { MinidoracatQuest = {} }
    local SB = MinidoracatQuest and MinidoracatQuest.Sandbox
    if SB then
        for k, o in pairs(SB.OPTIONS) do SandboxVars.MinidoracatQuest[k] = o.default end
    end
end
function T.sandbox(key, value) SandboxVars.MinidoracatQuest[key] = value end

-- ===== random =====
T.randQueue = {}
function ZombRand(a, b)
    local v = table.remove(T.randQueue, 1) or 0
    if b ~= nil then return a + v % (b - a) end
    return v % a
end

-- ===== players (IsoPlayer) =====
T.online, T.outbox, T.broadcasts = {}, {}, {}
T.nextOnlineId = 0

-- ===== engine enums (Perks, WeaponCategory): any member exists; Perks.FromString(id) =====
function T.enum(cls)
    return setmetatable({}, { __index = function(t, k)
        local v = { __class = cls, id = k }
        function v:getId() return self.id end
        function v:name() return self.id end
        rawset(t, k, v)
        return v
    end })
end
Perks = T.enum("Perk")
rawset(Perks, "FromString", function(id) return Perks[id] end)
WeaponCategory = T.enum("WeaponCategory")
function T.player(o)
    o = o or {}
    local p = {
        __class = "IsoPlayer",
        name = o.name or "alice", x = o.x or 10000, y = o.y or 10000, z = o.z or 0,
        sid = o.sid or 76561198000000000, admin = o.admin or false, role = o.role, dead = o.dead or false,
        num = o.num or 0, hours = o.hours or 100, kills = o.kills or 0, noRole = o.noRole, perks = o.perks or {},
        boosts = o.boosts or {},   -- perk -> profession/trait XP boost level (descriptor XPBoostMap)
    }
    if o.oid ~= nil then p.oid = o.oid else p.oid = T.nextOnlineId; T.nextOnlineId = T.nextOnlineId + 4 end
    function p:getUsername() return self.name end
    function p:getPlayerNum() return self.num end
    function p:getSteamID() return self.sid end
    function p:getOnlineID() return self.oid end
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    function p:isDead() return self.dead end
    function p:getModData()
        self.modData = self.modData or {}
        return self.modData
    end
    function p:isAnimal() return false end
    function p:getHoursSurvived() return self.hours end
    function p:getZombieKills() return self.kills end
    function p:getVehicle() return self.veh end
    function p:getPrimaryHandItem() return self.hand end
    function p:getPerkLevel(perk) return self.perks[perk] or 0 end
    -- IsoGameCharacter.XP.getPerkBoost (IsoGameCharacter.java:17364): 0 when the map has no entry
    function p:getXp()
        local boosts = self.boosts
        return { getPerkBoost = function(_, perk) return boosts[perk] or 0 end }
    end
    -- Role.getName (IsoPlayer.java:7562 getRole, Role.java:41); SP getRole() is nil (pitfalls.md:124)
    function p:getRole()
        if self.noRole or T.mode == "sp" then return nil end
        local name = self.role or (self.admin and "admin" or "user")
        return { getName = function() return name end, hasCapability = function() return self.admin end }
    end
    if not o.offline then T.online[#T.online + 1] = p end
    T.outbox[p.name] = T.outbox[p.name] or {}
    return p
end
function T.disconnect(p)
    for i, x in ipairs(T.online) do if x == p then table.remove(T.online, i) break end end
end

-- ===== zombies (IsoZombie) =====
T.zombies, T.cellZombies, T.spawnCalls, T.spawnCap = {}, {}, {}, nil
T.nextZombieId = 1000
function T.zombie(o)
    o = o or {}
    -- single player: no online id (VirtualZombieManager.java:207-221 sets it on GameServer only; quest-hsp-pre-1027a)
    local z = { __class = "IsoZombie", oid = o.oid or (T.mode == "sp" and -1 or T.nextZombieId), outfit = o.outfit or 655360, attacker = o.attacker,
        dead = false, inWorld = o.inWorld ~= false, onSquare = true, sprinter = false, owner = o.owner, ownerPlayer = o.owner,
        x = o.x or 0, y = o.y or 0, z = o.z or 0, useless = o.useless == true, health = o.health or 2, inv = T.container() }
    T.nextZombieId = T.nextZombieId + 1
    function z:getOnlineID() return self.oid end
    function z:getInventory() return self.inv end
    function z:getX() return self.x end
    function z:getY() return self.y end
    function z:getZ() return self.z end
    function z:getModData()
        self.modData = self.modData or {}
        return self.modData
    end
    function z:hasModData() return self.modData ~= nil and next(self.modData) ~= nil end
    function z:getPersistentOutfitID() return self.outfit end
    function z:isDead() return self.dead end
    function z:isExistInTheWorld() return self.inWorld end
    function z:getAttackedBy() return self.attacker end
    function z:setAttackedBy(c) self.attacker = c end
    function z:getCurrentSquare() return nil end
    function z:doSprinter() self.sprinter = true end
    -- network owner (IsoZombie.java:634-646): a reused zombie object keeps the one of its last life (quest-hz-1026j)
    function z:getOwnerPlayer() return self.ownerPlayer end
    function z:setOwner(c) self.owner = c end
    function z:setOwnerPlayer(p) self.ownerPlayer = p end
    -- useless (IsoZombie.java:4764-4770): a reused zombie object keeps it from its last life (quest-hz-1027l)
    function z:isUseless() return self.useless end
    function z:setUseless(b) self.useless = b end
    function z:getHealth() return self.health end
    function z:setHealth(h) self.health = h end
    -- the server zombie's online id goes to -1 (IsoZombie.java:4335-4370, GameServer only); it leaves the cell's
    -- zombie list (:4366)
    function z:removeFromWorld()
        self.inWorld = false
        if T.mode ~= "client" then self.oid = -1 end
        for i, c in ipairs(T.cellZombies) do if c == self then table.remove(T.cellZombies, i) break end end
    end
    function z:removeFromSquare() self.onSquare = false end
    function z:getEmitter() return { unregister = function() z.unregistered = true end } end
    -- IsoGameCharacter.Kill: attacker set, then OnZombieDead (IsoZombie.onKilled); die() then makes the corpse
    -- (T.lateCorpse: not yet, the test calls becomeCorpse later, as after a fall)
    function z:Kill(killer)
        self.attacker, self.dead = killer, true
        T.fire("OnZombieDead", self)
        self.killDone = true   -- after onKilled (IsoGameCharacter.java:14863-14866)
        if not T.lateCorpse then self:becomeCorpse() end
    end
    function z:isOnKillDone() return self.killDone == true end
    -- IsoDeadBody's constructor: the modData copied (IsoDeadBody.java:386), a zombie's (:298) with its online id
    -- (:317), dated at the world age (:424); then the zombie leaves the world (:394, removeFromWorld)
    function z:becomeCorpse()
        local b = T.body{ x = math.floor(self.x), y = math.floor(self.y), z = self.z, modData = T.deepcopy(self.modData),
            zombie = true, charId = self.oid, container = self.inv }
        self.inv = T.container()
        self:removeFromWorld()
        return b
    end
    function z:die()
        if not self.dead then self:Kill(self.attacker) end
    end
    T.zombies[#T.zombies + 1] = z
    if o.cell then T.cellZombies[#T.cellZombies + 1] = z end
    return z
end
-- the engine reuses a zombie object that left the world (VirtualZombieManager.java:78-99, :272): OnZombieCreate (:203),
-- then the cell's zombie list (:206) and, on the dedicated server, a new online id (:211-212)
function T.reuseZombie(z)
    z:removeFromWorld()
    z.dead, z.killDone, z.inWorld, z.modData = false, false, true, nil
    if T.mode ~= "sp" then z.oid, T.nextZombieId = T.nextZombieId, T.nextZombieId + 1 end
    T.fire("OnZombieCreate", z)
    T.cellZombies[#T.cellZombies + 1] = z
end
function T.poolCorpse(z, x, y)
    z.dead, z.killDone, z.modData, z.x, z.y = false, false, nil, x, y
    return z:becomeCorpse()
end
-- LuaManager.java:10433; returns an ArrayList, fewer when squares are not loaded (T.spawnCap). On the dedicated server
-- these report isExistInTheWorld() false (their square's moving objects do not list them) for at least 1.5 s after the
-- spawn: quest-hz-1026e HZDBG, online id and outfit id unchanged. Single player: false in the spawn frame too, but in
-- the cell's zombie list from the start (quest-hsp-pre-1027a). T.staleOwner: they come out of the engine's reuse
-- pool still owned by that player (VirtualZombieManager.java:271-329)
function addZombiesInOutfitArea(x1, y1, x2, y2, z, n, outfit, femaleChance)
    T.spawnCalls[#T.spawnCalls + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, z = z, n = n, outfit = outfit, female = femaleChance }
    local list = {}
    for i = 1, T.spawnCap and math.min(n, T.spawnCap) or n do
        list[i] = T.zombie{ inWorld = false, owner = T.staleOwner, useless = T.staleUseless, attacker = T.staleAttacker,
            x = x1, y = y1, cell = T.mode == "sp",
            health = T.spawnHealth }
        T.fire("OnZombieCreate", list[i])   -- createRealZombieAlways fires it before the caller gets the list
    end
    return T.javaList(list)
end
-- ===== horde server mocks (Hordes.lua exits, lure and corpses) =====
-- getCell():getGridSquare(x, y, z): the server's square (IsoCell.java:3190-3192, nil when the cell is not loaded).
-- T.square(x, y, z) -> nil (not loaded) | "water" | "solid" | anything else (a free floor); default: every square free.
-- Its corpses: getStaticMovingObjects (only size() is read), getDeadBodys (a copy, IsoGridSquare.java:3044),
-- removeCorpse(body, bRemote) (:3010; records { body, remote } in T.removed).
-- addSound (LuaManager.java:11753-11758) records { x, y, z, radius, volume } in T.sounds.
T.sounds, T.square = {}, nil
T.bodies, T.removed = {}, {}   -- "x,y,z" -> { IsoDeadBody }
T.nextObjectId = 1
-- ItemContainer: getParent (ItemContainer.java:2702), the corpse once one holds it (IsoObject.java:1919-1922)
function T.container() return { getParent = function(self) return self.parent end } end
local function bodyKey(x, y, z) return x .. "," .. y .. "," .. (z or 0) end
function T.body(o)
    local b = { __class = "IsoDeadBody", x = o.x or 0, y = o.y or 0, z = o.z or 0, modData = o.modData,
        objId = o.oid or T.nextObjectId, lit = {}, zombie = o.zombie == true, charId = o.charId or -1,
        deathTime = o.deathTime or T.worldAge or 100, container = o.container }
    if o.container ~= nil then o.container.parent = b end
    T.nextObjectId = T.nextObjectId + 1
    -- IsoObject.java:1037: a table that is not empty
    function b:hasModData() return self.modData ~= nil and next(self.modData) ~= nil end
    function b:getModData()
        self.modData = self.modData or {}
        return self.modData
    end
    function b:getObjectIDAsLong() return self.objId end
    function b:isZombie() return self.zombie end
    function b:getCharacterOnlineID() return self.charId end
    function b:getDeathTime() return self.deathTime end
    function b:getSquare() return getCell():getGridSquare(self.x, self.y, self.z) end
    function b:getX() return self.x + 0.5 end
    function b:getY() return self.y + 0.5 end
    function b:setOutlineHighlight(pn, on) self.lit.outline = on end
    function b:setOutlineHighlightCol(pn, r, g, bl, a) self.lit.outlineCol = { r, g, bl, a } end
    function b:setHighlighted(pn, on, once) self.lit.tint = on end
    function b:setHighlightColor(pn, r, g, bl, a) self.lit.tintCol = { r, g, bl, a } end
    local key = bodyKey(b.x, b.y, b.z)
    T.bodies[key] = T.bodies[key] or {}
    table.insert(T.bodies[key], b)
    return b
end
function T.die(p)
    p.dead = true
    T.fire("OnCharacterDeath", p)
    return T.body{ x = math.floor(p.x), y = math.floor(p.y), z = p.z, modData = T.deepcopy(p.modData), charId = p.oid }
end
function T.reanimate(b)
    local list = T.bodies[bodyKey(b.x, b.y, b.z)] or {}
    for i, x in ipairs(list) do if x == b then table.remove(list, i) break end end
    local z = T.zombie{ x = b.x, y = b.y, z = b.z, cell = true }
    z.modData = T.deepcopy(b.modData)
    if b.container ~= nil then z.inv, b.container.parent, b.container = b.container, z, nil end
    return z
end
function T.bodiesAt(x, y, z) return T.bodies[bodyKey(x, y, z)] or {} end
function T.allBodies()
    local out = {}
    for _, list in pairs(T.bodies) do for _, b in ipairs(list) do out[#out + 1] = b end end
    return out
end
function getCell()
    return { getZombieList = function() return T.javaList(T.cellZombies) end, getGridSquare = function(_, x, y, z)
        local kind = "free"
        if T.square then kind = T.square(x, y, z) end
        if kind == nil then return nil end
        local key = bodyKey(x, y, z)
        return {
            getX = function() return x end,
            getY = function() return y end,
            getZ = function() return z or 0 end,
            isFree = function() return kind ~= "solid" end,
            isWaterSquare = function() return kind == "water" end,
            getStaticMovingObjects = function() return T.javaList(T.bodies[key] or {}) end,
            getDeadBodys = function()
                local copy = {}
                for i, b in ipairs(T.bodies[key] or {}) do copy[i] = b end
                return T.javaList(copy)
            end,
            removeCorpse = function(_, body, remote)
                local list = T.bodies[key] or {}
                for i, b in ipairs(list) do if b == body then table.remove(list, i) break end end
                T.removed[#T.removed + 1] = { body = body, remote = remote }
            end,
        }
    end }
end
function addSound(source, x, y, z, radius, volume)
    T.sounds[#T.sounds + 1] = { x = x, y = y, z = z, radius = radius, volume = volume }
end
T.netEarly = {}
local function early(what)
    if T.mode ~= "server" or T.netUp then return false end
    T.netEarly[#T.netEarly + 1] = what
    return true
end
function getOnlinePlayers()
    if early("getOnlinePlayers") then return nil end
    return T.javaList(T.online)
end
function getPlayerByOnlineID(id)
    for _, p in ipairs(T.online) do if p.oid == id then return p end end
end
function getSpecificPlayer(i) return T.online[i + 1] end
function getPlayer() return T.online[1] end

local function record(name, cmd, payload)
    local box = T.outbox[name] or {}
    T.outbox[name] = box
    box[#box + 1] = { command = cmd, args = payload }
end

-- LuaManager.java:3881-3886 returns IsoPlayer.numPlayers (local split-screen seats); harness: local players = online list
function getNumActivePlayers() return #T.online end
function sendServerCommand(a, b, c, d)
    if early("sendServerCommand") then return end
    if T.mode == "sp" then return end   -- SP: no-op (LuaManager.java:8952-8970)
    if type(a) == "string" then
        T.broadcasts[#T.broadcasts + 1] = { module = a, command = b, args = c }
    else
        -- an empty table goes as "no args": the client's OnServerCommand gets nil (GameServer.java:3501,
        -- GameClient.java:1059-1071)
        if type(d) == "table" and next(d) == nil then d = nil end
        record(a.name, c, d)
    end
end
T.clientSent = {}
-- SP routes sendClientCommand(player, ...) into the same process's OnClientCommand (LuaManager.java:8924-8939)
function sendClientCommand(player, module, command, args)
    T.clientSent[#T.clientSent + 1] = { player = player, module = module, command = command, args = args }
    if T.mode == "sp" then T.fire("OnClientCommand", module, command, player, args) end
end

-- ===== vanilla world map (ISWorldMap.lua:1491 IsAllowed, :1500 ShowWorldMap; horde Map buttons) =====
-- T.mapAllowed (default true) is what IsAllowed returns; T.mapShown records every ShowWorldMap call
T.mapAllowed, T.mapShown = true, {}
ISWorldMap = {
    IsAllowed = function() return T.mapAllowed end,
    ShowWorldMap = function(playerNum, x, y, zoom)
        T.mapShown[#T.mapShown + 1] = { playerNum = playerNum, x = x, y = y, zoom = zoom }
    end,
}

-- ===== loading the mod =====
local loaded = {}
T.missing = {}
-- PZ's require of a missing file does not raise; record it instead
function require(name)
    if loaded[name] then return true end
    for _, dir in ipairs({ "shared", "server", "client" }) do
        local chunk = loadfile(T.MEDIA .. "/" .. dir .. "/" .. name .. ".lua")
        if chunk then
            loaded[name] = true
            chunk()
            return true
        end
    end
    T.missing[name] = true
    return false
end

T.MODULES = dofile("scripts/harness/modules.lua")

local function loadModules(dirs)
    for _, entry in ipairs(T.MODULES) do
        if dirs[entry.dir] then
            local f = io.open(T.MEDIA .. "/" .. entry.dir .. "/" .. entry.name .. ".lua", "r")
            if f then
                f:close()
                require(entry.name)
            end
        end
    end
end

local function resetWorld(opts)
    T.handlers = {}
    T.online, T.outbox, T.broadcasts, T.clientSent = {}, {}, {}, {}
    T.netUp, T.netEarly = false, {}
    T.logs, T.prints = {}, {}
    if not opts.keepGmd then T.gmd = {} end
    if not opts.keepFiles then T.files = {} end
    T.unreadable = {}
    T.failWrites, T.silentWrites = false, false
    T.randQueue = {}
    T.serverOptions = opts.serverOptions or { SleepAllowed = true }
    T.zombies, T.cellZombies, T.spawnCalls, T.spawnCap, T.staleOwner, T.staleUseless, T.staleAttacker, T.spawnHealth =
        {}, {}, {}, nil, nil, nil, nil, nil
    T.sounds, T.square, T.lateCorpse = {}, nil, nil   -- horde server mocks
    if not opts.keepGmd then
        T.bodies = {}
    else   -- the world save keeps corpses like Global ModData, not their online id (IsoDeadBody.java:317, not saved)
        for _, list in pairs(T.bodies) do for _, b in ipairs(list) do b.charId = -1 end end
    end
    T.removed = {}
    T.steam = opts.steam or false
    T.nextOnlineId = 0
    T.missing = {}
    MinidoracatQuest = nil
    MinidoracatEconomy = opts.economy
    for k in pairs(loaded) do loaded[k] = nil end
end

-- SP: replies go through Client.receive; record them under the local player's name
local function spCapture()
    local Q = MinidoracatQuest
    Q.Client = Q.Client or {}
    local orig = Q.Client.receive
    Q.Client.receive = function(cmd, payload)
        local p = getPlayer()
        record(p and p.name or "_sp", cmd, payload)
        if orig then return orig(cmd, payload) end
    end
end

function T.boot(opts)
    opts = opts or {}
    resetWorld(opts)
    T.mode = opts.sp and "sp" or "server"
    loadModules(opts.sp and { shared = true, server = true, client = true } or { shared = true, server = true })
    T.resetSandbox()
    for k, v in pairs(opts.sandbox or {}) do SandboxVars.MinidoracatQuest[k] = v end
    if opts.sp then spCapture() end
    if opts.beforeStart then opts.beforeStart(T) end
    if not opts.noStart then
        T.fire("OnInitGlobalModData", false)
        T.fire("OnLoadedMapZones")
        if not opts.sp then T.fire("OnServerStarted") end
    end
    -- scenarios call Points.spend / pay directly; inside a command the server sets this itself (spend = true only)
    if MinidoracatQuest.Points then MinidoracatQuest.Points.open = true end
    return MinidoracatQuest
end

function T.bootClient(opts)
    opts = opts or {}
    resetWorld(opts)
    T.mode = "client"
    loadModules({ shared = true, client = true })
    T.resetSandbox()
    return MinidoracatQuest
end

function T.tick(n)
    for _ = 1, n or 1 do
        T.advance(100)
        T.fire("OnTick")
        T.fire("OnTickEvenPaused")
    end
end

-- ===== commands =====
T.reqSeq = 0
function T.newRequestId()
    T.reqSeq = T.reqSeq + 1
    return string.format("req-%08d", T.reqSeq)
end

local function specOf(command, args)
    local S = MinidoracatQuest.Server
    if command == "admin" then return S.adminOps[args.op] end
    return S.commands[command]
end

-- Sends one command; returns the "result" (or "admin") reply produced for it, nil when none.
-- requestId: nil = auto (mutations only), false = omit, string = use it.
function T.cmd(player, command, args, requestId)
    args = args or {}
    if args.protocol == nil then args.protocol = MinidoracatQuest.Contract.PROTOCOL end
    if requestId == nil then
        local spec = specOf(command, args)
        if spec == nil or spec.kind == "mutation" then args.requestId = T.newRequestId() end
    elseif requestId ~= false then
        args.requestId = requestId
    end
    -- a spend command names the account's spendSeq, as an up-to-date client does (give args.seq to send another)
    local sp = specOf(command, args)
    if sp ~= nil and sp.spend and args.seq == nil then
        local acc = MinidoracatQuest.Store.ready() and MinidoracatQuest.Store.account(player.name, false) or nil
        args.seq = acc ~= nil and acc.spendSeq or 0
    end
    T.advance(300)
    local box = T.outbox[player.name] or {}
    T.outbox[player.name] = box
    local before = #box
    T.fire("OnClientCommand", MinidoracatQuest.Contract.MODULE, command, player, args)
    local want = command == "admin" and "admin" or "result"
    for i = #box, before + 1, -1 do
        if box[i].command == want then return box[i].args end
    end
    return nil
end

function T.lastOf(player, command)
    local box = T.outbox[player.name] or {}
    for i = #box, 1, -1 do
        if box[i].command == command then return box[i].args end
    end
    return nil
end

function T.sentTo(player, command)
    local out = {}
    for _, e in ipairs(T.outbox[player.name] or {}) do
        if command == nil or e.command == command then out[#out + 1] = e.args end
    end
    return out
end

function T.clearOutbox(player)
    if player then T.outbox[player.name] = {} else
        for k in pairs(T.outbox) do T.outbox[k] = {} end
        T.broadcasts = {}
    end
end

function T.broadcastsOf(command)
    local out = {}
    for _, b in ipairs(T.broadcasts) do if b.command == command then out[#out + 1] = b.args end end
    return out
end

return T
