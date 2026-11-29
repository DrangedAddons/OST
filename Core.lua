---------------------------------------------------------
--  OST - saved settings, the track library, favourites, playlists
--  Author: Dranged
---------------------------------------------------------
-- Data.lua lists every music file in the client with its length. This file
-- turns it into lookups, and keeps the user's favourites and playlists.
-- Playback is in Player.lua, the zone and condition rules in Rules.lua, the
-- pop-up track box in Box.lua.
local ADDON, NS = ...

local DEFAULTS = {
    theme = "auto",
    minimap = { hide = false },
    favorites = {},     -- file IDs, in the order they were starred
    playlists = {},     -- { id = n, name = "", ids = { file IDs } }
    nextList = 1,       -- the next playlist's id
    rules = {},         -- see Rules.lua
    rulesOn = true,     -- play by the rules
    openOnZone = true,  -- the window opens with the search set to the zone you're in
    shuffle = false,
    loop = true,        -- start a finished list over
    gap = 0,            -- seconds of silence between tracks
    box = {             -- the small "now playing" box (Box.lua)
        show = "all",   -- "all" = every track OST plays, "rule" = only what a rule started, "never"
        anchor = "TOPLEFT",
        movable = true,
        seconds = 8,
        scale = 100,    -- percent
        -- pos = { point, x, y } once dragged
    },
}

function NS.Print(msg)
    print("|cffffd100OST:|r " .. tostring(msg))
end

-- Windows that show player or list state set this; everything that changes
-- state calls NS.Changed().
function NS.Changed()
    if NS.RefreshUI then NS.RefreshUI() end
    if NS.RefreshBox then NS.RefreshBox() end
end

---------------------------------------------------------
--  SECTION: Library
---------------------------------------------------------
NS.tracks = {}      -- [file ID] = { id, name, len, cat, group }
NS.cats = {}        -- { name, ids = { all }, groups = { { name, ids } } }
NS.regions = {}     -- { name, ids = { all }, groups = { { name, ids } } } from the zone tables

local function BuildLibrary()
    for _, c in ipairs(NS.LIBRARY or {}) do
        local cat = { name = c[1], ids = {}, groups = {} }
        for _, g in ipairs(c[2]) do
            local group = { name = g[1], ids = {}, cat = cat }
            local flat = g[2]
            for i = 1, #flat, 3 do
                local id = flat[i]
                NS.tracks[id] = { id = id, len = flat[i + 1], name = flat[i + 2], cat = cat.name, group = group.name }
                group.ids[#group.ids + 1] = id
                cat.ids[#cat.ids + 1] = id
            end
            cat.groups[#cat.groups + 1] = group
        end
        NS.cats[#NS.cats + 1] = cat
    end
    for _, r in ipairs(NS.ZONES or {}) do
        local region = { name = r[1], ids = {}, groups = {} }
        local seen = {}
        for _, z in ipairs(r[2]) do
            local zone = { name = z[1], ids = {}, cat = region }
            for _, id in ipairs(z[2]) do
                if NS.tracks[id] then
                    zone.ids[#zone.ids + 1] = id
                    if not seen[id] then
                        seen[id] = true
                        region.ids[#region.ids + 1] = id
                    end
                end
            end
            if #zone.ids > 0 then region.groups[#region.groups + 1] = zone end
        end
        NS.regions[#NS.regions + 1] = region
    end
    NS.LIBRARY, NS.ZONES = nil, nil
end

-- A saved list can hold a file a later client no longer has.
function NS.TrackName(id)
    local t = NS.tracks[id]
    return t and t.name or ("Unknown track " .. tostring(id))
end

function NS.TrackLen(id)
    local t = NS.tracks[id]
    return (t and t.len and t.len > 0) and t.len or 90
end

function NS.FmtTime(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    if sec >= 3600 then
        return ("%d:%02d:%02d"):format(sec / 3600, sec % 3600 / 60, sec % 60)
    end
    return ("%d:%02d"):format(sec / 60, sec % 60)
end

function NS.TotalLen(ids)
    local total = 0
    for _, id in ipairs(ids) do total = total + NS.TrackLen(id) end
    return total
end

-- What the game plays in every zone whose name contains the text, then every
-- track whose own name, group or category contains it.
function NS.Search(text)
    text = text:lower()
    local out, seen = {}, {}
    for _, region in ipairs(NS.regions) do
        for _, zone in ipairs(region.groups) do
            if zone.name:lower():find(text, 1, true) then
                for _, id in ipairs(zone.ids) do
                    if not seen[id] then
                        seen[id] = true
                        out[#out + 1] = id
                    end
                end
            end
        end
    end
    for _, cat in ipairs(NS.cats) do
        for _, id in ipairs(cat.ids) do
            local t = NS.tracks[id]
            if not seen[id] and (t.name:lower():find(text, 1, true) or t.group:lower():find(text, 1, true)
                or t.cat:lower():find(text, 1, true)) then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    return out
end

-- True when the Zones list has music for a zone of exactly this name.
function NS.ZoneHasMusic(name)
    name = name:lower()
    if name == "" then return false end
    for _, region in ipairs(NS.regions) do
        for _, zone in ipairs(region.groups) do
            if zone.name:lower() == name then return true end
        end
    end
    return false
end

---------------------------------------------------------
--  SECTION: Favourites and playlists
---------------------------------------------------------
-- Favourites are a playlist with the fixed id "fav".
local favSet = {}
local favList = { id = "fav", name = "Favourites" }

function NS.IsFav(id) return favSet[id] == true end

function NS.ToggleFav(id)
    local favs = NS.db.favorites
    if favSet[id] then
        favSet[id] = nil
        for i, v in ipairs(favs) do
            if v == id then table.remove(favs, i) break end
        end
    else
        favSet[id] = true
        favs[#favs + 1] = id
    end
    NS.Changed()
end

-- Favourites first, then the user's lists in the order they were made.
function NS.Playlists()
    local out = { favList }
    for _, pl in ipairs(NS.db.playlists) do out[#out + 1] = pl end
    return out
end

function NS.GetPlaylist(id)
    if id == "fav" then return favList end
    for _, pl in ipairs(NS.db.playlists) do
        if pl.id == id then return pl end
    end
end

function NS.FindPlaylist(name)
    name = name:lower()
    for _, pl in ipairs(NS.Playlists()) do
        if pl.name:lower() == name then return pl end
    end
end

function NS.NewPlaylist(name)
    local db = NS.db
    local pl = { id = db.nextList, name = name or ("Playlist " .. db.nextList), ids = {} }
    db.nextList = db.nextList + 1
    db.playlists[#db.playlists + 1] = pl
    NS.Changed()
    return pl
end

function NS.DeletePlaylist(pl)
    for i, v in ipairs(NS.db.playlists) do
        if v == pl then table.remove(NS.db.playlists, i) break end
    end
    NS.Changed()
end

-- Adds the IDs the list doesn't have yet; returns how many went in.
function NS.AddToPlaylist(pl, ids)
    local have, added = {}, 0
    for _, id in ipairs(pl.ids) do have[id] = true end
    for _, id in ipairs(ids) do
        if not have[id] then
            have[id] = true
            pl.ids[#pl.ids + 1] = id
            if pl == favList then favSet[id] = true end
            added = added + 1
        end
    end
    NS.Changed()
    return added
end

function NS.RemoveFromPlaylist(pl, index)
    local id = table.remove(pl.ids, index)
    if pl == favList and id then favSet[id] = nil end
    NS.Changed()
end

function NS.MoveInPlaylist(pl, index, dir)
    local to = index + dir
    if to < 1 or to > #pl.ids then return end
    pl.ids[index], pl.ids[to] = pl.ids[to], pl.ids[index]
    NS.Changed()
end

---------------------------------------------------------
--  SECTION: Load
---------------------------------------------------------
local function Fill(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            Fill(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

BuildLibrary()

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    OSTDB = OSTDB or {}
    Fill(OSTDB, DEFAULTS)
    NS.db = OSTDB
    favList.ids = NS.db.favorites
    for _, id in ipairs(favList.ids) do favSet[id] = true end
end)

SLASH_OST1 = "/ost"
SlashCmdList.OST = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "" then
        NS.Toggle()
    elseif cmd == "config" or cmd == "settings" or cmd == "options" then
        NS.ShowConfig()
    elseif cmd == "box" then
        NS.PreviewBox()
    elseif cmd == "stop" then
        NS.Stop()
    elseif cmd == "next" or cmd == "skip" then
        NS.Next()
    elseif cmd == "prev" or cmd == "back" then
        NS.Prev()
    elseif cmd == "play" and rest ~= "" then
        local pl = NS.FindPlaylist(rest)
        if not pl then
            NS.Print("No playlist called \"" .. rest .. "\".")
        elseif #pl.ids == 0 then
            NS.Print(pl.name .. " is empty.")
        else
            NS.PlayList(pl.ids, 1, pl.name)
        end
    elseif cmd == "rules" and (rest == "on" or rest == "off") then
        NS.db.rulesOn = rest == "on"
        NS.Print("Rules are " .. rest .. ".")
        NS.CheckRules(true)
        if NS.UI.RefreshAll then NS.UI.RefreshAll() end
        NS.Changed()
    else
        NS.Print("/ost opens the window. /ost play <playlist>, /ost next, /ost prev, /ost stop, "
            .. "/ost rules on|off, /ost box, /ost config.")
    end
end
