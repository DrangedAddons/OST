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
local DEAD = false
function UnitIsDeadOrGhost() return DEAD end
function IsIndoors() return false end
function IsInGroup() return false end
function IsInInstance() return INSTANCE ~= "none", INSTANCE end
function GetGameTime() return 12, 0 end

local NS = LoadAddon(ADDON_DIR, "OST", { "Theme.lua", "Widgets.lua", "Window.lua", "Data.lua", "Core.lua",
    "Player.lua", "Rules.lua", "Zone.lua", "Box.lua", "UI.lua", "Config.lua" })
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
local function InSet(id, set)
    local s = NS.MUSICSETS[set]
    for _, list in ipairs({ s[3], s[4] or {} }) do
        for _, v in ipairs(list) do if v == id then return true end end
    end
    return false
end
local razorHill = NS.AREAMUSIC.Durotar[3]["Razor Hill"]
Check(P.owner == "zone" and Last() == NS.INTROS[razorHill[2]][2][1], "at login, with no rules, OST plays the place's intro music")
Pass(NS.TrackLen(P.id) + 1)
Pass(P.gapUntil - NOW + 1)
Check(P.owner == "zone" and InSet(Last(), razorHill[1]), "then the zone's own music")
-- The player and rule checks below run with zone mode off; it has its own section.
OSTDB.zone.on = false
NS.CheckRules(true)
Check(P.owner == nil and STOPS == 1, "zone mode off hands the music back to the game")
PLAYED, STOPS = {}, 0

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

-- The window.
SlashCmdList.OST("")
Check(OSTFrame ~= nil and OSTFrame:IsShown(), "/ost opens the window")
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

-- Zone mode: OST plays the zone's own music and the box names it.
CVARS.Sound_EnableMusic = "1"
OSTDB.rules, OSTDB.rulesOn = {}, true
ZONE, SUBZONE = "Elwynn Forest", "Goldshire"
OSTDB.zone.on = true
NS.CheckRules(true)
local elwynn = NS.AREAMUSIC["Elwynn Forest"][1]
Check(P.owner == "zone" and InSet(Last(), elwynn), "Elwynn's own music plays")
Check(P.label == "Zone music: Goldshire", "labelled with the place: " .. tostring(P.label))
Check(OSTBox ~= nil and OSTBox:IsShown() and OSTBox.id == P.id, "the box comes up for the zone track")
Check(OSTBox.title:GetText() == NS.TrackName(P.id), "and names it")
local zoneTrack = P.id
OSTBox.star:Click()
Check(NS.IsFav(zoneTrack), "the star in the box adds a favourite")
OSTBox.star:Click()
Check(not NS.IsFav(zoneTrack), "and takes it out again")

Pass(NS.TrackLen(zoneTrack) + 1)
Check(P.owner == "zone" and P.gapUntil ~= nil and Last():find("silence.mp3", 1, true), "the game's silence after a zone track")
local gap = P.gapUntil - NOW
Check(gap > 170 and gap <= 300, "three to five minutes of it: " .. gap)
Check(not OSTBox:IsShown(), "the box has faded by then")
Pass(gap + 1)
Check(P.id ~= nil and P.id ~= zoneTrack and InSet(P.id, elwynn), "then a different track of the zone")
Check(OSTBox:IsShown() and OSTBox.id == P.id, "with the box up again")
OSTDB.zone.gaps = false
local before = P.id
Pass(NS.TrackLen(P.id) + 1)
Check(P.id ~= nil and P.id ~= before and P.gapUntil == nil, "no silence when that's turned off")
before = P.id
NS.Next()
Check(P.owner == "zone" and P.id ~= before, "Next gives another track of the zone")
OSTDB.zone.gaps = true

SUBZONE = "Lion's Pride Inn"
Pass(1)
Check(InSet(P.id, elwynn), "a new place holds for a moment")
Pass(2)
Check(InSet(P.id, NS.INTERIORS["Lion's Pride Inn"]) and P.label == "Zone music: Lion's Pride Inn", "the inn's own music inside the inn")

-- The user's pick wins, then zone music comes straight back.
local boxed = OSTBox.id
NS.PlayList(ids, 1, "manual")
Check(P.owner == "manual" and OSTBox.id == boxed, "no box for a track you picked yourself")
NS.Stop()
Check(P.owner == "zone" and InSet(P.id, NS.INTERIORS["Lion's Pride Inn"]), "after Stop the zone's music is back at once")

-- A "leave it to the game" rule keeps OST out.
local hands = NS.NewRule()
hands.action = "game"
stops = STOPS
Pass(3)
Check(P.owner == nil and STOPS == stops + 1, "a leave-it-to-the-game rule turns zone mode off there")
NS.DeleteRule(hands)
Pass(3)
Check(P.owner == "zone", "and it comes back when the rule is gone")

-- A rule's playlist over zone music, and back.
local fav = NS.NewRule()
fav.state, fav.zone = "combat", ""
COMBAT = true
Pass(1)
Check(P.owner == "rule", "a rule takes over from zone music")
COMBAT = false
stops = STOPS
Pass(3)
Check(P.owner == "zone" and PLAYED[#PLAYED] == P.id, "zone music follows when the rule lets go")
NS.DeleteRule(fav)

-- Stop on zone music hands this place back to the game.
NS.Stop()
Pass(5)
Check(P.owner == nil, "Stop keeps OST out of this place's music")
SUBZONE = "Goldshire"
Pass(3)
Check(P.owner == "zone" and InSet(P.id, elwynn), "until the music set changes")

-- Dead: the game's ghost music.
DEAD = true
Pass(3)
Check(P.owner == nil, "zone mode steps back while you're dead")
DEAD = false
Pass(3)
Check(P.owner == "zone", "and returns when you're alive")

-- Intro music, once per its delay.
ZONE, SUBZONE = "Stormwind City", "Valley of Heroes"
local intro = NS.INTROS[NS.AREAMUSIC["Stormwind City"][3]["Valley of Heroes"][2]]
Pass(3)
Check(P.id == intro[2][1], "the Valley of Heroes intro plays on the way in")
SUBZONE = "Trade District"
Pass(3)
SUBZONE = "Valley of Heroes"
played = #PLAYED
Pass(3)
Check(#PLAYED == played, "and not again within the hour")
NOW = NOW + 3700
SUBZONE = "Trade District"
Pass(3)
SUBZONE = "Valley of Heroes"
Pass(3)
Check(P.id == intro[2][1], "but again after it")
ZONE, SUBZONE = "Nowhere At All", ""
Pass(3)
Check(P.owner == nil, "a place with no music set is left to the game")

-- Box settings.
ZONE, SUBZONE = "Elwynn Forest", ""
OSTDB.box.show = "never"
OSTBox:Hide()
Pass(3)
Check(P.owner == "zone" and not OSTBox:IsShown(), "no box when it's set to never")
OSTDB.box.show = "all"
NS.PlayList(ids, 2, "picked")
Check(OSTBox:IsShown() and OSTBox.id == ids[2] and OSTBox.sub:GetText() == "picked", "set to everything, your own picks get the box too")
NS.Stop()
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
OSTDB.zone.on = false
NS.CheckRules(true)
Check(P.owner == nil, "zone mode off: back to the game's music")

FAILS = fails
