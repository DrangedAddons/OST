---------------------------------------------------------
--  OST - the player: queue, shuffle, moving on when a track ends
--  Author: Dranged
---------------------------------------------------------
-- PlayMusic(fileID) plays a file on the music channel in place of the zone's
-- own music, and loops it until StopMusic(). The game doesn't say when a track
-- ends, so the lengths in Data.lua time the move to the next one.
--
-- Three things can own the player: the user ("manual": a click in the window
-- or /ost play), a rule (Rules.lua), and the zone's own music played by OST
-- ("zone", Zone.lua). Manual playback wins until it finishes or is stopped;
-- then the rules are asked again, and with no rule the zone's music plays.
local ADDON, NS = ...

local SILENCE = "Interface\\AddOns\\" .. ADDON .. "\\silence.mp3"
local EARLY = 0.4       -- move on this long before the end, ahead of the loop restart

local P = {}            -- owner, ids, src, order, pos, id, started, ends, label, rule, gapUntil, silent
NS.player = P

local function Now() return GetTime() end

-- True when the game's own sound options keep music from being heard.
function NS.MusicOff()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return false end
    return get("Sound_EnableMusic") == "0" or get("Sound_EnableAllSound") == "0"
end

---------------------------------------------------------
--  SECTION: Queue order
---------------------------------------------------------
-- order holds indexes into ids; tracks the client doesn't have are left out.
-- first, when given, is the index to start on.
local function BuildOrder(ids, shuffle, first)
    local order = {}
    for i, id in ipairs(ids) do
        if NS.tracks[id] and i ~= first then order[#order + 1] = i end
    end
    if shuffle then
        for i = #order, 2, -1 do
            local j = math.random(i)
            order[i], order[j] = order[j], order[i]
        end
    elseif first then
        -- Not shuffled: carry on from the picked track and wrap round.
        local after, before = {}, {}
        for _, i in ipairs(order) do
            if i > first then after[#after + 1] = i else before[#before + 1] = i end
        end
        order = after
        for _, i in ipairs(before) do order[#order + 1] = i end
    end
    if first and NS.tracks[ids[first]] then table.insert(order, 1, first) end
    return order
end

local function Clear()
    for k in pairs(P) do P[k] = nil end
end

local function PlayAt(pos)
    P.pos = pos
    P.id = P.ids[P.order[pos]]
    P.gapUntil = nil
    P.started = Now()
    P.ends = P.started + math.max(3, NS.TrackLen(P.id) - EARLY)
    PlayMusic(P.id)
    NS.Changed()
    if NS.TrackStarted then NS.TrackStarted(P.id) end
end

-- owner "manual" or "rule". ids is copied, so editing a playlist doesn't
-- disturb what is playing; src keeps the original for Rules.lua to compare.
local function Start(owner, ids, first, label, shuffle, resume)
    local copy = {}
    for i, id in ipairs(ids) do copy[i] = id end
    local order, pos = nil, 1
    if resume and resume.count == #copy then
        order = resume.order
        pos = resume.pos % #order + 1
    else
        order = BuildOrder(copy, shuffle, first)
    end
    if #order == 0 then return false end
    Clear()
    P.owner, P.ids, P.src, P.order, P.label, P.shuffle = owner, copy, ids, order, label, shuffle
    PlayAt(pos)
    return true
end

---------------------------------------------------------
--  SECTION: Moving through the queue
---------------------------------------------------------
local function Loops()
    return P.owner == "rule" or NS.db.loop
end

local function Finish()
    local wasManual = P.owner == "manual"
    Clear()
    StopMusic()
    NS.Changed()
    if wasManual then NS.CheckRules(true) end
end

local function Advance(dir)
    if P.owner == "zone" then
        -- Zone music has no queue: forward is another track of the zone, back
        -- starts this one again.
        if dir > 0 or not P.order then NS.ZoneNext() else PlayAt(1) end
        return
    end
    if not P.order then return end
    local pos = P.pos + dir
    if pos < 1 then
        pos = #P.order
    elseif pos > #P.order then
        if not Loops() then return Finish() end
        if P.shuffle and #P.order > 2 then
            -- A new shuffle for the next pass, not starting on the track just heard.
            local last = P.order[#P.order]
            P.order = BuildOrder(P.ids, true)
            if P.order[1] == last then P.order[1], P.order[2] = P.order[2], P.order[1] end
        end
        pos = 1
    end
    PlayAt(pos)
end

function NS.Next() Advance(1) end
function NS.Prev() Advance(-1) end

local function TrackEnded()
    if P.owner == "zone" then return NS.ZoneEnded() end
    local gap = NS.db.gap or 0
    if gap > 0 and not (P.pos >= #P.order and not Loops()) then
        -- Silence between tracks. StopMusic() would let the zone's music back in,
        -- so a silent file holds the channel.
        P.gapUntil = Now() + gap
        P.id = nil
        PlayMusic(SILENCE)
        NS.Changed()
    else
        Advance(1)
    end
end

local driver = CreateFrame("Frame")
local wait = 0
driver:SetScript("OnUpdate", function(_, elapsed)
    wait = wait + elapsed
    if wait < 0.2 then return end
    wait = 0
    if P.gapUntil then
        if Now() >= P.gapUntil then Advance(1) end
    elseif P.id and Now() >= P.ends then
        TrackEnded()
    end
end)

---------------------------------------------------------
--  SECTION: What the rest of the addon calls
---------------------------------------------------------
-- The user picks something to hear. first = index in ids to start on.
function NS.PlayList(ids, first, label)
    if NS.SavePlace then NS.SavePlace() end
    if not Start("manual", ids, first, label, NS.db.shuffle) then
        NS.Print("Nothing in that list can be played.")
        return
    end
    if NS.MusicOff() then
        NS.Print("Music is turned off in the game's sound options, so you won't hear this.")
    end
end

-- A rule takes the player. resume = the place it left off last time, if any.
function NS.PlayForRule(rule, ids, label, shuffle, resume)
    if not Start("rule", ids, nil, label, shuffle, resume) then return false end
    P.rule = rule
    return true
end

-- A rule that wants no music at all.
function NS.SilenceForRule(rule, label)
    Clear()
    P.owner, P.rule, P.label, P.silent = "rule", rule, label, true
    PlayMusic(SILENCE)
    NS.Changed()
end

-- Rules.lua lets go: the game's own music comes back.
function NS.Release()
    if P.owner ~= "rule" then return end
    Clear()
    StopMusic()
    NS.Changed()
end

-- Zone.lua plays one track of the zone's own music.
function NS.PlayForZone(id, label)
    Clear()
    P.owner, P.ids, P.order, P.label = "zone", { id }, { 1 }, label
    PlayAt(1)
end

-- The game's silence between zone tracks, held with the silent file so the
-- game's own (unnamed) zone music doesn't start in it.
function NS.ZoneGap(seconds, label)
    Clear()
    P.owner, P.label, P.gapUntil = "zone", label, Now() + seconds
    PlayMusic(SILENCE)
    NS.Changed()
end

function NS.ReleaseZone()
    if P.owner ~= "zone" then return end
    Clear()
    StopMusic()
    NS.Changed()
end

-- Where a rule's queue stands, so it can pick up there later.
function NS.Place()
    if P.owner == "rule" and P.order then
        return { order = P.order, pos = P.pos, count = #P.ids }
    end
end

-- The Stop button. Manual playback ends and the rules are asked again. If a
-- rule was playing, that rule is held off until a different one matches. If
-- OST was playing the zone's music, it stays out until the music set changes.
function NS.Stop()
    if not P.owner then return end
    local owner = P.owner
    local rule = owner == "rule" and P.rule or nil
    Clear()
    StopMusic()
    NS.Changed()
    if owner == "zone" then
        NS.ZoneStopped()
    elseif rule then
        NS.HoldRule(rule)
        NS.CheckRules(true)
    else
        NS.CheckRules(true)
    end
end

function NS.SetShuffle(on)
    NS.db.shuffle = on
    if P.owner == "manual" and P.order then
        local current = P.order[P.pos]
        P.shuffle = on
        P.order = BuildOrder(P.ids, on, current)
        P.pos = 1
    end
    NS.Changed()
end

-- For the window: seconds into the track and its length, or nil.
function NS.Progress()
    if not P.id then return nil end
    local len = NS.TrackLen(P.id)
    return math.min(len, Now() - P.started), len
end
