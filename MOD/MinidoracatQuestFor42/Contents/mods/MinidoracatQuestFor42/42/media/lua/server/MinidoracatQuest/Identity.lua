-- Quest accounts are keyed by the server player's exact login, not the character or display name.
if isClient() then return end

require "MinidoracatQuest/Contract"
local Q = MinidoracatQuest
local I = Q.Identity or {}
Q.Identity = I

-- Online IDs are reused. Keep the observation only for this player object, never for its successor.
local sessions = {}
local lastScan

function I.principal(player)
    if player == nil or not instanceof(player, "IsoPlayer") or player:isAnimal() or player:getPlayerNum() ~= 0 then
        return nil
    end
    local name = player:getUsername()
    if not isServer() then
        if type(name) == "string" and name ~= "" then return name end
        return nil
    end
    -- Before registration a character may already have a plausible name and ID. IDs can also be reused.
    if getPlayerByOnlineID(player:getOnlineID()) ~= player then return nil end
    local session = sessions[player]
    if session then
        if session.name ~= name then session.name = nil end
        return session.name
    end
    if not Q.Contract.validUsername(name) then return nil end
    sessions[player] = { name = name }
    return name
end

function I.tick(now)
    if not isServer() or (lastScan and now - lastScan < 1000) then return end
    local online = getOnlinePlayers()
    if not online then return end
    lastScan = now
    for i = 0, online:size() - 1 do
        local p = online:get(i)
        I.principal(p)
        local session = sessions[p]
        if session then session.seen = now end
    end
    for p, session in pairs(sessions) do
        if session.seen ~= now then sessions[p] = nil end
    end
end
