---------------------------------------------------------
--  OST - rules: which playlist plays where and when
--  Author: Dranged
---------------------------------------------------------
-- A rule is a place (zone, subzone, or anywhere), a condition (in combat,
-- resting, mounted, ...) and what to do there: play a playlist, play nothing,
-- or leave the game's own music alone. Rules are checked top to bottom twice a
-- second and the first one that matches wins. While a rule's playlist plays,
-- PlayMusic keeps the zone's default music out.
--
-- Saved shape: { on, zone, subzone, state, action = "list" | "silence" | "game",
--                list = playlist id, shuffle }
local ADDON, NS = ...

local issecret = issecretvalue or function() return false end

-- A game call that should give a plain true/false; anything else counts as false.
local function Flag(fn, ...)
    if not fn then return false end
    local ok, v = pcall(fn, ...)
    if not ok or v == nil or issecret(v) then return false end
    return v and true or false
end

NS.Flag = Flag

local function InstanceType()
    if not IsInInstance then return "none" end
    local ok, _, kind = pcall(IsInInstance)
    if not ok or kind == nil or issecret(kind) then return "none" end
    return kind
end

local function Hour()
    if not GetGameTime then return 12 end
    local ok, h = pcall(GetGameTime)
    if not ok or type(h) ~= "number" or issecret(h) then return 12 end
    return h
end

-- Day for the "Day" and "Night" conditions and for a zone's day and night music.
function NS.IsDay()
    local h = Hour()
    return h >= 6 and h < 18
end

-- In the order the "When" dropdown lists them.
NS.STATES = {
    { key = "any",      label = "Any time",              test = function() return true end },
    { key = "combat",   label = "In combat",             test = function() return Flag(UnitAffectingCombat, "player") end },
    { key = "resting",  label = "Resting (inn or city)", test = function() return Flag(IsResting) end },
    { key = "mounted",  label = "Mounted",               test = function() return Flag(IsMounted) end },
    { key = "taxi",     label = "On a flight path",      test = function() return Flag(UnitOnTaxi, "player") end },
    { key = "swimming", label = "Swimming",              test = function() return Flag(IsSwimming) end },
    { key = "stealth",  label = "Stealthed",             test = function() return Flag(IsStealthed) end },
    { key = "dead",     label = "Dead or a ghost",       test = function() return Flag(UnitIsDeadOrGhost, "player") end },
    { key = "indoors",  label = "Indoors",               test = function() return Flag(IsIndoors) end },
    { key = "group",    label = "In a party or raid",    test = function() return Flag(IsInGroup) end },
    { key = "dungeon",  label = "In a dungeon",          test = function() return InstanceType() == "party" end },
    { key = "raid",     label = "In a raid instance",    test = function() return InstanceType() == "raid" end },
    { key = "pvp",      label = "In a battleground",     test = function() local t = InstanceType(); return t == "pvp" or t == "arena" end },
    { key = "day",      label = "Day (6:00 to 18:00)",   test = function() return NS.IsDay() end },
    { key = "night",    label = "Night (18:00 to 6:00)", test = function() return not NS.IsDay() end },
}
local stateByKey = {}
for _, s in ipairs(NS.STATES) do stateByKey[s.key] = s end

NS.ACTIONS = {
    { key = "list",    label = "Play a playlist" },
    { key = "silence", label = "Play nothing" },
    { key = "game",    label = "Leave it to the game" },
}

---------------------------------------------------------
--  SECTION: Where the player is
---------------------------------------------------------
local function Text(fn)
    if not fn then return "" end
    local ok, v = pcall(fn)
    if not ok or type(v) ~= "string" or issecret(v) then return "" end
    return v
end

-- Zone and subzone as the minimap names them.
function NS.Where()
    local zone = Text(GetRealZoneText)
    if zone == "" then zone = Text(GetZoneText) end
    return zone, Text(GetSubZoneText)
end

local function Same(a, b)
    return a:lower():match("^%s*(.-)%s*$") == b:lower():match("^%s*(.-)%s*$")
end

---------------------------------------------------------
--  SECTION: Matching
---------------------------------------------------------
local function CanAct(rule)
    if rule.action ~= "list" then return true end
    local pl = NS.GetPlaylist(rule.list)
    if not pl then return false end
    for _, id in ipairs(pl.ids) do
        if NS.tracks[id] then return true end
    end
    return false
end

local function Matches(rule, zone, sub, zoneAlt)
    if not rule.on then return false end
    if rule.zone ~= "" and not (Same(rule.zone, zone) or Same(rule.zone, zoneAlt)) then return false end
    if rule.subzone ~= "" and not Same(rule.subzone, sub) then return false end
    local state = stateByKey[rule.state] or stateByKey.any
    return state.test()
end

-- The first rule that matches and has something to do.
local function Winner()
    local zone, sub = NS.Where()
    local zoneAlt = Text(GetZoneText)
    for i, rule in ipairs(NS.db.rules) do
        if Matches(rule, zone, sub, zoneAlt) and CanAct(rule) then return rule, i end
    end
end

-- "In combat, in Elwynn Forest: play Battle"
function NS.RuleText(rule)
    local parts = {}
    local state = stateByKey[rule.state] or stateByKey.any
    if state.key ~= "any" then parts[#parts + 1] = state.label end
    if rule.subzone ~= "" and rule.zone ~= "" then
        parts[#parts + 1] = "in " .. rule.subzone .. ", " .. rule.zone
    elseif rule.subzone ~= "" then
        parts[#parts + 1] = "in " .. rule.subzone
    elseif rule.zone ~= "" then
        parts[#parts + 1] = "in " .. rule.zone
    end
    local when = #parts > 0 and table.concat(parts, ", ") or "Everywhere, any time"
    local what
    if rule.action == "silence" then
        what = "play nothing"
    elseif rule.action == "game" then
        what = "leave it to the game"
    else
        local pl = NS.GetPlaylist(rule.list)
        if not pl then
            what = "|cffff5555its playlist was deleted|r"
        else
            what = "play " .. pl.name .. (rule.shuffle and " (shuffled)" or "")
            if #pl.ids == 0 then what = what .. " |cffff5555(empty)|r" end
        end
    end
    return when .. ": " .. what
end

---------------------------------------------------------
--  SECTION: Applying the winner
---------------------------------------------------------
local places = setmetatable({}, { __mode = "k" })   -- [rule] = where its queue stood
local active        -- the rule in effect
local activeSig     -- what it said when it was applied
local held          -- a rule the user pressed Stop on; skipped until another one wins
local pending, pendingAt, hasPending
local didApply      -- a rule was applied or let go in this check

local function Sig(rule)
    return rule and (rule.action .. ":" .. tostring(rule.list) .. ":" .. tostring(rule.shuffle)) or ""
end

-- Remember where the playing rule's queue stands, before something replaces it.
function NS.SavePlace()
    local P = NS.player
    if P.owner == "rule" and P.rule then places[P.rule] = NS.Place() end
end

local function SameList(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local function Apply(rule)
    NS.SavePlace()
    active, activeSig = rule, Sig(rule)
    hasPending = false
    didApply = true
    if not rule then
        NS.Release()
    elseif rule.action == "game" then
        -- Hands off entirely: not even OST's own playing of the zone's music.
        NS.Release()
        NS.ReleaseZone()
    elseif rule.action == "silence" then
        NS.SilenceForRule(rule, "Rule: " .. NS.RuleText(rule))
    else
        local pl = NS.GetPlaylist(rule.list)
        NS.PlayForRule(rule, pl.ids, "Rule: " .. pl.name, rule.shuffle, places[rule])
    end
end

function NS.HoldRule(rule)
    held, active, activeSig = rule, nil, nil
end

-- The rule that matches right now (for the window), whether or not it is playing.
function NS.MatchingRule()
    if not (NS.db and NS.db.rulesOn) then return nil end
    return Winner()
end

-- True while a "leave it to the game" rule is in effect.
function NS.GameRuleActive()
    return active ~= nil and active.action == "game"
end

-- force = act now; otherwise a change has to hold for a moment first, so
-- hopping on and off a mount or brushing a zone border doesn't restart the music.
local function Check(force)
    local P = NS.player
    local win = NS.db.rulesOn and Winner() or nil
    if held then
        if win == held then win = nil else held = nil end
    end
    if P.owner == "manual" then
        active, activeSig, hasPending = nil, nil, false
        return
    end
    if win == active then
        hasPending = false
        if win then
            -- Same rule as before: act again only if it was edited, its playlist
            -- changed, or the player isn't on it any more.
            local edited = Sig(win) ~= activeSig or (win.action ~= "game" and P.rule ~= win)
            local listChanged = win.action == "list" and P.rule == win and P.src and not SameList(P.src, P.ids)
            if edited or listChanged then
                if listChanged then places[win] = nil end
                Apply(win)
            end
        elseif P.owner == "rule" then
            NS.Release()
        end
        return
    end
    if force or (win and win.state == "combat") then
        Apply(win)
        return
    end
    if not hasPending or pending ~= win then
        pending, pendingAt, hasPending = win, GetTime() + 2, true
    elseif GetTime() >= pendingAt then
        Apply(win)
    end
end

-- Rules first, then the zone's own music for when no rule is playing. A rule
-- letting go hands over in the same frame, so the game's music doesn't slip in.
function NS.CheckRules(force)
    if not NS.db then return end
    didApply = false
    Check(force)
    NS.ZoneCheck(force or didApply)
end

---------------------------------------------------------
--  SECTION: Editing
---------------------------------------------------------
function NS.NewRule()
    local zone = NS.Where()
    local rule = { on = true, zone = zone, subzone = "", state = "any", action = "list", list = "fav", shuffle = true }
    table.insert(NS.db.rules, rule)
    NS.Changed()
    return rule
end

function NS.DeleteRule(rule)
    for i, r in ipairs(NS.db.rules) do
        if r == rule then table.remove(NS.db.rules, i) break end
    end
    NS.Changed()
end

function NS.MoveRule(rule, dir)
    local rules = NS.db.rules
    for i, r in ipairs(rules) do
        if r == rule then
            local to = i + dir
            if to >= 1 and to <= #rules then rules[i], rules[to] = rules[to], rules[i] end
            break
        end
    end
    NS.Changed()
end

---------------------------------------------------------
--  SECTION: Events
---------------------------------------------------------
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:SetScript("OnEvent", function(_, event)
    NS.CheckRules(event == "PLAYER_ENTERING_WORLD")
end)
local wait = 0
watcher:SetScript("OnUpdate", function(_, elapsed)
    wait = wait + elapsed
    if wait < 0.5 then return end
    wait = 0
    NS.CheckRules(false)
end)
