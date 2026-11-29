-- Runs OST against the mock. Globals in: ADDON_DIR, MOCK, LOOK
dofile(MOCK)

local fails = 0
local function Check(cond, what)
    if cond then Say("  ok   " .. what) else fails = fails + 1; Say("  FAIL " .. what) end
end

-- The parts of the client OST reads.
local NOW = 1000
local ZONE, SUBZONE = "Durotar", "Razor Hill"
local COMBAT, MOUNTED, INSTANCE = false, false, "none"
local CVARS = { Sound_EnableMusic = "1", Sound_EnableAllSound = "1", Sound_MusicVolume = "0.4" }
local PLAYED, STOPS = {}, 0
function GetTime() return NOW end
function PlayMusic(what) PLAYED[#PLAYED + 1] = what end
function StopMusic() STOPS = STOPS + 1 end
function GetCVar(name) return CVARS[name] end
function SetCVar(name, value) CVARS[name] = tostring(value) end
function GetRealZoneText() return ZONE end
function GetZoneText() return ZONE end
function GetSubZoneText() return SUBZONE end
function UnitAffectingCombat() return COMBAT end
function IsMounted() return MOUNTED end
function IsResting() return false end
function UnitOnTaxi() return false end
function IsSwimming() return false end
function IsStealthed() return false end
function UnitIsDeadOrGhost() return false end
function IsIndoors() return false end
function IsInGroup() return false end
function IsInInstance() return INSTANCE ~= "none", INSTANCE end
function GetGameTime() return 12, 0 end

local NS = LoadAddon(ADDON_DIR, "OST", { "Theme.lua", "Widgets.lua", "Window.lua", "Data.lua", "Core.lua",
    "Player.lua", "Rules.lua", "Box.lua", "UI.lua", "Config.lua" })
FireEvent("ADDON_LOADED", "OST")
FireEvent("PLAYER_LOGIN")
FireEvent("PLAYER_ENTERING_WORLD")
FlushTimers()

-- Time passes: every frame's OnUpdate runs in half-second steps.
local function Pass(seconds)
    local left = seconds
    while left > 0 do
        local step = math.min(0.5, left)
        NOW = NOW + step
        RunUpdates(step)
        left = left - step
    end
end
local function Last() return PLAYED[#PLAYED] end
local P = NS.player

Say("look " .. LOOK)
Check(OSTDB.rulesOn == true and OSTDB.theme == "auto" and OSTDB.loop == true, "defaults filled")
local count = 0
for _ in pairs(NS.tracks) do count = count + 1 end
Check(count > 900, "library loaded: " .. count .. " tracks")
Check(#NS.cats >= 10 and #NS.regions >= 5, "categories and zone regions built")
Check(NS.LIBRARY == nil, "raw data dropped after indexing")
Check(NS.FmtTime(67) == "1:07" and NS.FmtTime(3700) == "1:01:40", "time format")
Check(#NS.Search("stormwind") > 3, "search finds Stormwind tracks")
Check(#PLAYED == 0 and STOPS == 0, "silent at login with no rules")

-- Manual play from a category.
local cat = NS.cats[1]
local ids = cat.groups[1].ids
NS.PlayList(ids, 2, "test")
Check(Last() == ids[2] and P.owner == "manual", "plays the picked track")
Pass(NS.TrackLen(ids[2]) + 1)
Check(Last() == ids[3] or (#ids == 2 and Last() == ids[1]), "moves to the next track when the length is up")
NS.Prev()
Check(Last() == ids[2], "previous goes back")
NS.Next()
local at, len = NS.Progress()
Check(at == 0 and len == NS.TrackLen(P.id), "progress reads from the start of the new track")

-- A list that isn't repeated ends and hands back to the game.
OSTDB.loop = false
NS.PlayList({ ids[1] }, 1, "one")
local stops = STOPS
Pass(NS.TrackLen(ids[1]) + 1)
Check(P.owner == nil and STOPS == stops + 1, "a finished list stops when Repeat is off")
OSTDB.loop = true

-- Silence between tracks.
OSTDB.gap = 10
NS.PlayList(ids, 1, "gap")
Pass(NS.TrackLen(ids[1]) + 1)
Check(type(Last()) == "string" and Last():find("silence.mp3", 1, true) and P.gapUntil ~= nil, "a silent file holds the channel between tracks")
Pass(10.5)
Check(Last() == ids[2], "next track after the pause")
OSTDB.gap = 0
NS.Stop()
Check(P.owner == nil, "stop clears the player")

-- Shuffle keeps every track in the pass.
OSTDB.shuffle = true
local big = cat.ids
NS.PlayList(big, 5, "shuffled")
Check(Last() == big[5], "shuffle still starts on the picked track")
local seen = {}
for _, i in ipairs(P.order) do seen[i] = true end
local all = true
for i = 1, #big do if not seen[i] then all = false end end
Check(all and #P.order == #big, "shuffled order holds every track once")
OSTDB.shuffle = false
NS.Stop()

-- Favourites and playlists.
NS.ToggleFav(ids[1])
NS.ToggleFav(ids[2])
Check(NS.IsFav(ids[1]) and #OSTDB.favorites == 2, "favourites added")
NS.ToggleFav(ids[1])
Check(not NS.IsFav(ids[1]) and #OSTDB.favorites == 1, "favourite removed")
local battle = NS.NewPlaylist("Battle")
Check(NS.AddToPlaylist(battle, { ids[1], ids[2], ids[1] }) == 2, "duplicates aren't added twice")
local calm = NS.NewPlaylist()
Check(calm.name == "Playlist 2" and calm.id == 2, "new playlists get a name and an id")
NS.AddToPlaylist(calm, { ids[3], ids[4] or ids[1], 999999999 })
NS.MoveInPlaylist(battle, 1, 1)
Check(battle.ids[1] == ids[2] and battle.ids[2] == ids[1], "move down swaps")
Check(NS.FindPlaylist("battle") == battle and NS.GetPlaylist("fav").name == "Favourites", "lookups")
Check(#NS.Playlists() == 3, "favourites plus two lists")

-- Rules: a zone playlist, with combat above it.
local zoneRule = NS.NewRule()
Check(zoneRule.zone == "Durotar" and zoneRule.list == "fav", "a new rule starts on the zone you're in")
zoneRule.list, zoneRule.shuffle = calm.id, false
local played = #PLAYED
Pass(1)
Check(#PLAYED == played, "a rule waits a moment before it takes over")
Pass(2)
Check(P.owner == "rule" and P.rule == zoneRule and Last() == calm.ids[1], "the zone rule plays its playlist")
Check(#P.order == 2, "a track the client doesn't have is left out of the queue")

local combatRule = NS.NewRule()
combatRule.zone, combatRule.state, combatRule.list, combatRule.shuffle = "", "combat", battle.id, false
NS.MoveRule(combatRule, -1)
Check(OSTDB.rules[1] == combatRule, "combat rule moved to the top")
COMBAT = true
FireEvent("PLAYER_REGEN_DISABLED")
Check(P.rule == combatRule and Last() == battle.ids[1], "combat switches at once")
COMBAT = false
Pass(1)
Check(P.rule == combatRule, "leaving combat doesn't switch back within a second")
Pass(2)
Check(P.rule == zoneRule and Last() == calm.ids[2], "back to the zone playlist, on its next track")

-- Picking something by hand overrides the rules until it's stopped.
NS.PlayList(ids, 1, "manual")
Pass(5)
Check(P.owner == "manual" and Last() == ids[1], "manual play holds against the rules")
NS.Stop()
Check(P.owner == "rule" and P.rule == zoneRule, "stop hands back to the matching rule at once")

-- Stop on a rule holds it off.
stops = STOPS
NS.Stop()
Pass(5)
Check(P.owner == nil and STOPS == stops + 1, "stopping a rule's music holds that rule off")
COMBAT = true
Pass(1)
COMBAT = false
Pass(4)
Check(P.rule == zoneRule, "the held rule comes back after another rule has had its turn")

-- Editing the playlist under a playing rule restarts it with the new list.
NS.AddToPlaylist(calm, { ids[2] })
Pass(1)
Check(#P.ids == 4 and P.rule == zoneRule, "the playing rule picks up a playlist edit")

-- Silence and "the game's music".
zoneRule.action = "silence"
Pass(1)
Check(P.silent and Last():find("silence.mp3", 1, true), "a silence rule plays the silent file")
zoneRule.action = "game"
stops = STOPS
Pass(1)
Check(P.owner == nil and STOPS == stops + 1, "a game-music rule lets the zone music back")
Pass(5)
Check(STOPS == stops + 1 and P.owner == nil, "and stays put")
zoneRule.action = "list"
Pass(1)
Check(P.rule == zoneRule, "back to a playlist when the rule says so")

-- Leaving the zone ends the rule.
ZONE, SUBZONE = "The Barrens", ""
stops = STOPS
Pass(1)
Check(P.rule == zoneRule, "a zone change holds for a moment")
Pass(2)
Check(P.owner == nil and STOPS == stops + 1, "no rule for the new zone: the game's music returns")
ZONE = "durotar"
Pass(3)
Check(P.rule == zoneRule, "zone names match without case")

-- Rules off.
OSTDB.rulesOn = false
NS.CheckRules(true)
Check(P.owner == nil, "rules off releases the player")
OSTDB.rulesOn = true
NS.CheckRules(true)
Check(P.rule == zoneRule, "rules on takes it again")
Check(NS.RuleText(combatRule) == "In combat: play Battle", "rule text: " .. NS.RuleText(combatRule))
Check(NS.RuleText(zoneRule):find("in Durotar: play Playlist 2", 1, true) ~= nil, "rule text: " .. NS.RuleText(zoneRule))

-- A rule whose playlist is empty or gone is passed over.
NS.DeletePlaylist(calm)
Pass(3)
Check(P.owner == nil, "a rule with a deleted playlist does nothing")
Check(NS.RuleText(zoneRule):find("deleted", 1, true) ~= nil, "and says so")
zoneRule.list = "fav"
Pass(3)
Check(P.rule == zoneRule and Last() == OSTDB.favorites[1], "favourites work as a rule's playlist")

-- The window. It opens on the zone you're in.
Check(#NS.Search("durotar") > 0 and NS.ZoneHasMusic("DUROTAR") and not NS.ZoneHasMusic("Nowhere"), "search finds a zone's music by the zone's name")
local durotar
for _, region in ipairs(NS.regions) do
    for _, zone in ipairs(region.groups) do
        if zone.name == "Durotar" then durotar = zone end
    end
end
local found = NS.Search("durotar")
local lead = true
for i, id in ipairs(durotar.ids) do if found[i] ~= id then lead = false end end
Check(lead and #found >= #durotar.ids, "the zone's own tracks lead the results, in the zone's order")
SlashCmdList.OST("")
Check(OSTFrame ~= nil and OSTFrame:IsShown(), "/ost opens the window")
local function Listed()
    local n = 0
    for _ in pairs(NS.Search(ZONE)) do n = n + 1 end
    return n
end
local function SearchText()
    for _, f in ipairs({ OSTFrame.body:GetChildren() }) do
        for _, page in ipairs({ f:GetChildren() }) do
            if page._type == "EditBox" and page:GetText() == ZONE then return page:GetText() end
        end
    end
end
Check(SearchText() == "durotar" and Listed() > 0, "the search box opens on the zone you're in")
SlashCmdList.OST("")
ZONE = "Nowhere At All"
SlashCmdList.OST("")
Check(SearchText() == nil, "a zone with no music listed clears the auto-filled search")
OSTDB.openOnZone = false
SlashCmdList.OST("")
ZONE = "Durotar"
SlashCmdList.OST("")
Check(SearchText() == nil, "and nothing is filled in with the setting off")
OSTDB.openOnZone = true
ZONE = "durotar"
NS.ShowTab("playlists")
NS.ShowTab("rules")
NS.ShowTab("library")
NS.ToggleFav(ids[3])
NS.Changed()
Pass(1)
SlashCmdList.OST("config")
Check(OSTConfig ~= nil and OSTConfig:IsShown(), "/ost config opens the settings")
SlashCmdList.OST("play battle")
Check(P.owner == "manual" and Last() == battle.ids[1], "/ost play <name>")
SlashCmdList.OST("next")
Check(Last() == battle.ids[2], "/ost next")
SlashCmdList.OST("stop")
Check(P.owner == "rule", "/ost stop goes back to the rules")
SlashCmdList.OST("rules off")
Check(OSTDB.rulesOn == false and P.owner == nil, "/ost rules off")
CVARS.Sound_EnableMusic = "0"
Check(NS.MusicOff(), "sees that music is off in the sound options")
NS.Changed()
SlashCmdList.OST("")
Check(not OSTFrame:IsShown(), "/ost closes the window")
OST_OnCompartmentClick()
Check(OSTFrame:IsShown(), "compartment click opens it")

-- The track box: only for tracks OST itself plays.
CVARS.Sound_EnableMusic = "1"
OSTDB.rules, OSTDB.rulesOn = {}, true
NS.Stop()
played, stops = #PLAYED, STOPS
ZONE, SUBZONE = "Elwynn Forest", "Goldshire"
Pass(10)
Check(P.owner == nil and #PLAYED == played and STOPS == stops, "with no rule and no pick, OST plays nothing and leaves the game's music alone")
Check(OSTBox == nil or not OSTBox:IsShown(), "and no box comes up for the game's music")

NS.PlayList(ids, 1, "picked")
Check(OSTBox == nil or not OSTBox:IsShown(), "no box while the main window is open")
SlashCmdList.OST("")
NS.Next()
Check(OSTBox ~= nil and OSTBox:IsShown() and OSTBox.id == ids[2], "the box comes up when OST starts a track")
Check(OSTBox.title:GetText() == NS.TrackName(ids[2]) and OSTBox.sub:GetText() == "picked", "with the track's name and where it's from")
local wasFav = NS.IsFav(ids[2])
OSTBox.star:Click()
Check(NS.IsFav(ids[2]) == not wasFav, "the star in the box toggles the favourite")
OSTBox.star:Click()
Check(NS.IsFav(ids[2]) == wasFav, "and back again")
Pass(12)
Check(not OSTBox:IsShown(), "the box fades after its time")

OSTDB.box.show = "rule"
NS.Next()
Check(not OSTBox:IsShown(), "set to rules only, a pick of your own gets no box")
NS.Stop()
local boxRule = NS.NewRule()
boxRule.list, boxRule.zone = battle.id, "Elwynn Forest"
Pass(3)
Check(P.owner == "rule" and OSTBox:IsShown() and OSTBox.id == P.id, "a track a rule starts gets the box")
OSTDB.box.show = "never"
OSTBox:Hide()
NS.Next()
Check(not OSTBox:IsShown(), "no box when it's set to never")
OSTDB.box.show = "all"

OSTDB.box.anchor = "BOTTOMRIGHT"
NS.PlaceBox()
Check(OSTBox:GetPoint() == "BOTTOMRIGHT", "the box moves to the chosen corner")
OSTDB.box.pos = { "TOPLEFT", 300, -200 }
NS.PlaceBox()
local point, _, _, bx, by = OSTBox:GetPoint()
Check(point == "TOPLEFT" and bx == 300 and by == -200, "a dragged position wins over the preset")
OSTBox:Hide()
SlashCmdList.OST("box")
Check(OSTBox:IsShown(), "/ost box shows it")
SlashCmdList.OST("config")
NS.DeleteRule(boxRule)
Pass(3)
Check(P.owner == nil, "the rule gone, the game's music is back")

FAILS = fails
