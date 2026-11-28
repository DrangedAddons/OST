---------------------------------------------------------
--  OST - zone mode: playing the zone's own music, so it can be named
--  Author: Dranged
---------------------------------------------------------
-- The game doesn't tell an addon which track its zone music is on. So when no
-- rule and no pick of the user's is playing, OST plays the zone's own music
-- itself: the same set the game uses for the place (Data.lua, from the game's
-- AreaTable, ZoneMusic and WMOAreaTable), a random track of it, the day or
-- night half, the game's silence between tracks, and the intro music some
-- places have. Then the track is known, and the box (Box.lua) can show it.
--
-- What this can't match: a building interior with no name of its own keeps the
-- music of the place around it, and music the server starts by script is
-- covered while OST's track plays. A "leave it to the game" rule turns zone
-- mode off wherever that matters.
local ADDON, NS = ...

local Z = { introAt = {} }      -- set, intro, place, last, stopped, pending, pendingAt
NS.zone = Z

-- The music set and intro for where the player stands, and that place's name.
local function Lookup()
    local zone, sub = NS.Where()
    local set, intro = 0, 0
    local area = NS.AREAMUSIC and NS.AREAMUSIC[zone]
    local own = area and area[3] and area[3][sub]
    if area then set, intro = area[1], area[2] end
    if own then
        set, intro = own[1], own[2]
    elseif sub ~= "" and NS.INTERIORS and NS.INTERIORS[sub] then
        set = NS.INTERIORS[sub]
    end
    if set == 0 or not NS.MUSICSETS[set] then return nil end
    if intro == 0 or not NS.INTROS[intro] then intro = nil end
    return set, intro, (sub ~= "" and sub or zone)
end

local function Pick(ids)
    if #ids == 1 then return ids[1] end
    local id
    repeat id = ids[math.random(#ids)] until id ~= Z.last
    return id
end

local function Label()
    return "Zone music: " .. tostring(Z.place)
end

-- A track of the current set. withIntro: the place's intro, when it is due.
local function Play(withIntro)
    local set = NS.MUSICSETS[Z.set]
    local id
    local intro = withIntro and Z.intro and NS.INTROS[Z.intro]
    if intro then
        local last = Z.introAt[Z.intro]
        if not last or GetTime() - last >= intro[1] * 60 then
            Z.introAt[Z.intro] = GetTime()
            id = intro[2][math.random(#intro[2])]
        end
    end
    if not id then
        local ids = (not NS.IsDay() and set[4]) or set[3]
        id = Pick(ids)
    end
    Z.last = id
    NS.PlayForZone(id, Label())
end

-- Player.lua: the zone track ran out.
function NS.ZoneEnded()
    local set = Z.set and NS.MUSICSETS[Z.set]
    if not set then return NS.ReleaseZone() end
    local gap = 0
    if NS.db.zone.gaps and set[2] > 0 then
        gap = math.random(math.min(set[1], set[2]), math.max(set[1], set[2]))
    end
    if gap > 0 then NS.ZoneGap(gap, Label()) else Play(false) end
end

-- Player.lua: the silence is over, or Next was pressed.
function NS.ZoneNext()
    if Z.set and NS.MUSICSETS[Z.set] then Play(false) else NS.ReleaseZone() end
end

-- Player.lua: Stop was pressed on zone music. OST stays out of this set.
function NS.ZoneStopped()
    Z.stopped, Z.set, Z.intro, Z.pending = Z.set or false, nil, nil, nil
end

local function Apply(set, intro, place)
    Z.pending = nil
    Z.set, Z.intro, Z.place = set, intro, place
    if set then Play(true) else NS.ReleaseZone() end
end

-- Called by NS.CheckRules after the rules have had their say. force = act now.
function NS.ZoneCheck(force)
    local P = NS.player
    if P.owner == "manual" or P.owner == "rule" then
        Z.set, Z.intro, Z.pending, Z.stopped = nil, nil, nil, nil
        return
    end
    local set, intro, place
    if NS.db.zone.on and not NS.GameRuleActive() and not NS.Flag(UnitIsDeadOrGhost, "player") then
        set, intro, place = Lookup()
    end
    if Z.stopped ~= nil then
        if (set or false) == Z.stopped then return end
        Z.stopped = nil
    end
    local playing = P.owner == "zone"
    if set == Z.set and (playing or not set) then
        Z.pending = nil
        if set then
            Z.place = place
            -- Same music, but a place with an intro of its own (Valley of Heroes).
            if intro ~= Z.intro then
                Z.intro = intro
                local data = intro and NS.INTROS[intro]
                local last = intro and Z.introAt[intro]
                if data and (not last or GetTime() - last >= data[1] * 60) then Play(true) end
            end
        end
        return
    end
    -- A different set, or the same one with nothing of OST's playing.
    local key = set or false
    if force or (set == Z.set and not playing) then
        Apply(set, intro, place)
    elseif Z.pending ~= key then
        Z.pending, Z.pendingAt = key, GetTime() + 2
    elseif GetTime() >= Z.pendingAt then
        Apply(set, intro, place)
    end
end
