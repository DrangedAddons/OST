---------------------------------------------------------
--  OST - the window: library, playlists, rules, now playing
--  Author: Dranged
---------------------------------------------------------
local ADDON, NS = ...
local UI = NS.UI

local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local LEFT_W, GAP = 250, 10
local BODY_W = 864
local RIGHT_W = BODY_W - LEFT_W - GAP
local BAR_H = 84

local frame
local pages, tabButtons, current = {}, {}, "library"
local Refreshers = {}       -- [tab] = function redrawing that page

---------------------------------------------------------
--  SECTION: Shared pieces
---------------------------------------------------------
local function Tip(widget, title, line)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The playlist picker: every list, then "New playlist". onPick gets the list.
local function PickPlaylist(anchor, onPick)
    local items = {}
    for _, pl in ipairs(NS.Playlists()) do
        items[#items + 1] = { value = pl, label = pl.name }
    end
    items[#items + 1] = { value = "new", label = "|cff40ff40New playlist|r" }
    UI.OpenMenu(anchor, items, nil, function(v)
        if v == "new" then v = NS.NewPlaylist() end
        onPick(v)
    end)
end

-- Turns a UI.List row into a track row: star, name, length, and the small
-- buttons in `buttons` ({ text, tip, onClick(item, row) }) on the right.
local function TrackRowSetup(row, buttons)
    row.ost = true
    row.icon:Hide()
    row.star = CreateFrame("Button", nil, row)
    row.star:SetSize(14, 14)
    row.star:SetPoint("LEFT", 3, 0)
    row.star.tex = row.star:CreateTexture(nil, "ARTWORK")
    row.star.tex:SetAllPoints()
    row.star.tex:SetTexture(STAR)
    row.star:SetScript("OnClick", function() if row.item then NS.ToggleFav(row.item.id) end end)
    Tip(row.star, "Favourite", "Click to add this track to your favourites, or take it out.")

    local anchor, x = row, -4
    row.buttons = {}
    for i = #buttons, 1, -1 do
        local def = buttons[i]
        local b = UI.Button(row, def.text, 20, row:GetHeight() - 2, function(self)
            if row.item then def.onClick(row.item, self) end
        end)
        b:SetPoint("RIGHT", anchor, anchor == row and "RIGHT" or "LEFT", x, 0)
        Tip(b, def.tip)
        row.buttons[i] = b
        anchor, x = b, -2
    end
    row.time = UI.Text(row, "", "GameFontHighlightSmall")
    row.time:SetPoint("RIGHT", anchor, anchor == row and "RIGHT" or "LEFT", -6, 0)
    row.time:SetJustifyH("RIGHT")
    row.time:SetWidth(40)
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", row.star, "RIGHT", 5, 0)
    row.text:SetPoint("RIGHT", row.time, "LEFT", -6, 0)

    row:HookScript("OnEnter", function(self)
        local item = self.item
        local t = item and NS.tracks[item.id]
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(t.name, 1, 0.82, 0)
        GameTooltip:AddLine(t.cat .. " - " .. t.group, 1, 1, 1)
        GameTooltip:AddLine(NS.FmtTime(t.len) .. "    file " .. t.id, 0.6, 0.6, 0.6)
        GameTooltip:AddLine("|cffffd100Click|r to play from here", 1, 1, 1)
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function TrackRowDraw(row, item, showGroup)
    local id = item.id
    local t = NS.tracks[id]
    local name = NS.TrackName(id)
    if showGroup and t then name = name .. "  |cff808080" .. t.cat .. "|r" end
    row.text:SetFontObject(GameFontHighlight)
    row.text:SetText(name)
    row.time:SetText(t and NS.FmtTime(t.len) or "")
    local fav = NS.IsFav(id)
    row.star.tex:SetDesaturated(not fav)
    row.star.tex:SetAlpha(fav and 1 or 0.3)
end

-- { id, index } items for a track list, and the one that is playing.
local function TrackItems(ids)
    local items, playing = {}, nil
    local now = NS.player.id
    for i, id in ipairs(ids) do
        items[i] = { id = id, index = i }
        if id == now and not playing then playing = items[i] end
    end
    return items, playing
end

local function SetTracks(list, ids)
    local items, playing = TrackItems(ids)
    list:SetData(items)
    list.selected = playing
    list:Update()
end

---------------------------------------------------------
--  SECTION: Library page
---------------------------------------------------------
local lib = { mode = "music", expanded = {}, items = {}, search = "" }

local function LibraryRoots()
    return lib.mode == "zones" and NS.regions or NS.cats
end

-- What the track list shows: search results, or the picked category or group.
local function LibraryView()
    if lib.search ~= "" then
        local ids = NS.Search(lib.search)
        return ids, "Search: " .. lib.search, true
    end
    local sel = lib.sel
    if not sel then return {}, "Pick something on the left", false end
    local label = sel.cat and (sel.cat.name .. " - " .. sel.name) or sel.name
    return sel.ids, label, sel.cat == nil
end

local function LibraryRefresh()
    local roots = LibraryRoots()
    if not lib.sel and roots[1] then
        lib.sel = roots[1]
        lib.expanded[roots[1]] = true
    end
    local data = {}
    for _, cat in ipairs(roots) do
        lib.items[cat] = lib.items[cat] or { ref = cat, depth = 0 }
        data[#data + 1] = lib.items[cat]
        if lib.expanded[cat] then
            for _, g in ipairs(cat.groups) do
                lib.items[g] = lib.items[g] or { ref = g, depth = 1 }
                data[#data + 1] = lib.items[g]
            end
        end
    end
    lib.tree:SetData(data)
    lib.tree.selected = (lib.search == "") and lib.sel and lib.items[lib.sel] or nil
    lib.tree:Update()

    local ids, label, showGroup = LibraryView()
    lib.ids, lib.label, lib.showGroup = ids, label, showGroup
    SetTracks(lib.list, ids)
    lib.info:SetText(("%s  |cff808080%d tracks, %s|r"):format(label, #ids, NS.FmtTime(NS.TotalLen(ids))))
    lib.musicBtn:SetAlpha(lib.mode == "music" and 1 or 0.6)
    lib.zoneBtn:SetAlpha(lib.mode == "zones" and 1 or 0.6)
end
Refreshers.library = LibraryRefresh

local function LibrarySetMode(mode)
    lib.mode, lib.sel = mode, nil
    lib.tree.offset = 0
    LibraryRefresh()
end

local function BuildLibrary(page)
    lib.musicBtn = UI.Button(page, "Soundtrack", 122, 22, function() LibrarySetMode("music") end)
    lib.musicBtn:SetPoint("TOPLEFT", 0, 0)
    Tip(lib.musicBtn, "Soundtrack", "Every music track in the client, by where it comes from.")
    lib.zoneBtn = UI.Button(page, "Zones", 122, 22, function() LibrarySetMode("zones") end)
    lib.zoneBtn:SetPoint("LEFT", lib.musicBtn, "RIGHT", 6, 0)
    Tip(lib.zoneBtn, "Zones", "The music the game itself plays in each zone, dungeon and raid.")

    lib.tree = UI.List(page, LEFT_W, 20, 19, function(row, item)
        local ref = item.ref
        if not row.count then
            row.count = UI.Text(row, "", "GameFontDisableSmall")
            row.count:SetPoint("RIGHT", -4, 0)
            row.text:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
        end
        row.icon:Hide()
        row.icon:SetWidth(0.1)
        row.count:SetText(#ref.ids)
        if item.depth == 0 then
            row.text:SetFontObject(GameFontNormal)
            row.text:SetText((lib.expanded[ref] and "- " or "+ ") .. ref.name)
        else
            row.text:SetFontObject(GameFontHighlight)
            row.text:SetText("      " .. ref.name)
        end
    end, function(_, item)
        local ref = item.ref
        if item.depth == 0 then
            -- A second click on the open category folds it away.
            lib.expanded[ref] = not (lib.expanded[ref] and lib.sel == ref)
        end
        lib.sel = ref
        lib.search = ""
        lib.searchBox:SetText("")
        lib.list.offset = 0
        LibraryRefresh()
    end)
    lib.tree:SetPoint("TOPLEFT", 0, -28)

    local label = UI.Text(page, "Search", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", LEFT_W + GAP, -5)
    lib.searchBox = UI.Edit(page, 170, false, function() return lib.search end, function(v)
        lib.search = v
        LibraryRefresh()
    end)
    lib.searchBox.allowEmpty = true
    lib.searchBox:SetPoint("LEFT", label, "RIGHT", 10, 0)
    -- Filter as you type, not only on Enter.
    lib.searchBox:HookScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        if self:HasFocus() and text ~= lib.search then
            lib.search = text
            lib.list.offset = 0
            LibraryRefresh()
        end
    end)

    local addAll = UI.Button(page, "Add all to...", 110, 22, function(self)
        local ids, count = lib.ids, #lib.ids
        if count == 0 then return end
        PickPlaylist(self, function(pl)
            local added = NS.AddToPlaylist(pl, ids)
            NS.Print(("Added %d of %d tracks to %s."):format(added, count, pl.name))
        end)
    end)
    addAll:SetPoint("TOPRIGHT", 0, 0)
    Tip(addAll, "Add all to a playlist", "Puts every track in the list below into a playlist.")
    local playAll = UI.Button(page, "Play all", 90, 22, function()
        if #lib.ids > 0 then NS.PlayList(lib.ids, nil, lib.label) end
    end)
    playAll:SetPoint("RIGHT", addAll, "LEFT", -6, 0)

    lib.info = UI.Text(page, "", "GameFontHighlightSmall")
    lib.info:SetPoint("LEFT", lib.searchBox, "RIGHT", 10, 0)
    lib.info:SetPoint("RIGHT", playAll, "LEFT", -8, 0)
    lib.info:SetWordWrap(false)

    lib.list = UI.List(page, RIGHT_W, 20, 19, function(row, item)
        if not row.ost then
            TrackRowSetup(row, {
                { text = "+", tip = "Add to a playlist", onClick = function(it, button)
                    PickPlaylist(button, function(pl) NS.AddToPlaylist(pl, { it.id }) end)
                end },
            })
        end
        TrackRowDraw(row, item, lib.showGroup)
    end, function(_, item)
        NS.PlayList(lib.ids, item.index, lib.label)
    end)
    lib.list:SetPoint("TOPLEFT", LEFT_W + GAP, -28)
end

---------------------------------------------------------
--  SECTION: Playlists page
---------------------------------------------------------
local pls = {}

local function PlaylistsRefresh()
    local all = NS.Playlists()
    local keep = false
    for _, pl in ipairs(all) do
        if pl == pls.sel then keep = true end
    end
    if not keep then pls.sel = all[1] end
    pls.names:SetData(all)
    pls.names.selected = pls.sel
    pls.names:Update()
    SetTracks(pls.list, pls.sel.ids)
    pls.info:SetText(("%d tracks, %s"):format(#pls.sel.ids, NS.FmtTime(NS.TotalLen(pls.sel.ids))))
    local own = pls.sel.id ~= "fav"
    pls.nameBox:SetActive(own)
    pls.delete:SetEnabled(own)
    pls.delete:SetAlpha(own and 1 or 0.5)
    pls.nameBox:Refresh()
    if pls.delete.armed and pls.delete.armed ~= pls.sel then
        pls.delete.armed = nil
        pls.delete:SetText("Delete")
    end
end
Refreshers.playlists = PlaylistsRefresh

local function BuildPlaylists(page)
    pls.names = UI.List(page, LEFT_W, 20, 19, function(row, pl)
        if not row.count then
            row.count = UI.Text(row, "", "GameFontDisableSmall")
            row.count:SetPoint("RIGHT", -4, 0)
            row.text:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
        end
        row.icon:SetWidth(pl.id == "fav" and 14 or 0.1)
        row.icon:SetHeight(14)
        row.icon:SetTexture(STAR)
        row.icon:SetShown(pl.id == "fav")
        row.text:SetFontObject(GameFontHighlight)
        row.text:SetText(pl.name)
        row.count:SetText(#pl.ids)
    end, function(_, pl)
        pls.sel = pl
        pls.list.offset = 0
        PlaylistsRefresh()
        UI.RefreshAll()
    end)
    pls.names:SetPoint("TOPLEFT", 0, 0)
    pls.names.onDouble = function(_, pl)
        if #pl.ids > 0 then NS.PlayList(pl.ids, nil, pl.name) end
    end

    local new = UI.Button(page, "New playlist", 122, 22, function()
        pls.sel = NS.NewPlaylist()
        PlaylistsRefresh()
        UI.RefreshAll()
    end)
    new:SetPoint("TOPLEFT", pls.names, "BOTTOMLEFT", 0, -8)
    -- Deleting takes a second click, since there's no undo.
    pls.delete = UI.Button(page, "Delete", 122, 22, function(self)
        local pl = pls.sel
        if not pl or pl.id == "fav" then return end
        if self.armed == pl then
            self.armed = nil
            self:SetText("Delete")
            NS.DeletePlaylist(pl)
        else
            self.armed = pl
            self:SetText("Really delete?")
        end
    end)
    pls.delete:SetPoint("LEFT", new, "RIGHT", 6, 0)

    local label = UI.Text(page, "Name", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", LEFT_W + GAP, -5)
    pls.nameBox = UI.Edit(page, 200, false, function() return pls.sel and pls.sel.name or "" end, function(v)
        if pls.sel and pls.sel.id ~= "fav" then
            pls.sel.name = v
            NS.Changed()
        end
    end)
    pls.nameBox:SetPoint("LEFT", label, "RIGHT", 10, 0)

    local play = UI.Button(page, "Play", 90, 22, function()
        if pls.sel and #pls.sel.ids > 0 then NS.PlayList(pls.sel.ids, nil, pls.sel.name) end
    end)
    play:SetPoint("TOPRIGHT", 0, 0)
    pls.info = UI.Text(page, "", "GameFontHighlightSmall")
    pls.info:SetPoint("LEFT", pls.nameBox, "RIGHT", 12, 0)

    pls.list = UI.List(page, RIGHT_W, 20, 19, function(row, item)
        if not row.ost then
            TrackRowSetup(row, {
                { text = "^", tip = "Move up", onClick = function(it) NS.MoveInPlaylist(pls.sel, it.index, -1) end },
                { text = "v", tip = "Move down", onClick = function(it) NS.MoveInPlaylist(pls.sel, it.index, 1) end },
                { text = "x", tip = "Take out of this playlist", onClick = function(it) NS.RemoveFromPlaylist(pls.sel, it.index) end },
            })
        end
        TrackRowDraw(row, item, true)
    end, function(_, item)
        NS.PlayList(pls.sel.ids, item.index, pls.sel.name)
    end)
    pls.list:SetPoint("TOPLEFT", LEFT_W + GAP, -28)

    local hint = UI.Text(page, "Add tracks from the Library tab with the + on each row, or \"Add all to...\". "
        .. "Double-click a playlist to play it.", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", new, "BOTTOMLEFT", 0, -8)
    hint:SetWidth(LEFT_W)
    hint:SetWordWrap(true)
end

---------------------------------------------------------
--  SECTION: Rules page
---------------------------------------------------------
local rul = { widgets = {} }

local function RulesLight()
    local zone, sub = NS.Where()
    local where = zone ~= "" and zone or "?"
    if sub ~= "" and sub ~= zone then where = where .. ", " .. sub end
    rul.where:SetText("You are in: |cffffffff" .. where .. "|r")
    local match = NS.MatchingRule()
    if match ~= rul.match then
        rul.match = match
        rul.list:Update()
    end
end

local function RulesRefresh()
    local rules = NS.db.rules
    local keep = false
    for _, r in ipairs(rules) do
        if r == rul.sel then keep = true end
    end
    if not keep then rul.sel = rules[1] end
    rul.match = NS.MatchingRule()
    rul.list:SetData(rules)
    rul.list.selected = rul.sel
    rul.list:Update()
    local has = rul.sel ~= nil
    for _, w in ipairs(rul.widgets) do w:SetActive(has) end
    if has then
        local isList = rul.sel.action == "list"
        rul.listDrop:SetActive(isList)
        rul.shuffle:SetActive(isList)
    end
    rul.empty:SetShown(#rules == 0)
    RulesLight()
end
Refreshers.rules = RulesRefresh

local function BuildRules(page)
    local master = UI.Check(page, "Play music by my rules", function() return NS.db.rulesOn end, function(v)
        NS.db.rulesOn = v
        NS.CheckRules(true)
        NS.Changed()
    end)
    master:SetPoint("TOPLEFT", 0, 2)
    rul.where = UI.Text(page, "", "GameFontNormalSmall")
    rul.where:SetPoint("TOPRIGHT", 0, -5)
    rul.where:SetJustifyH("RIGHT")

    local hint = UI.Text(page, "The first rule that matches wins, so put specific rules above general ones. "
        .. "While a rule's playlist plays, the zone's own music stays off. With no matching rule you hear the game's music.",
        "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 2, -26)
    hint:SetWidth(BODY_W - 4)
    hint:SetWordWrap(true)

    local LIST_W = BODY_W - 120
    rul.list = UI.List(page, LIST_W, 22, 7, function(row, rule)
        local index = 0
        for i, r in ipairs(NS.db.rules) do
            if r == rule then index = i break end
        end
        row.icon:Hide()
        row.icon:SetWidth(0.1)
        row.text:SetFontObject(GameFontHighlight)
        local text = index .. ".  " .. NS.RuleText(rule)
        if not rule.on then
            text = "|cff808080" .. index .. ".  (off)  " .. NS.RuleText(rule):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r"
        elseif rule == rul.match then
            text = "|cff40ff40" .. index .. ".|r  " .. NS.RuleText(rule) .. "  |cff40ff40matches now|r"
        end
        row.text:SetText(text)
    end, function(_, rule)
        rul.sel = rule
        RulesRefresh()
        UI.RefreshAll()
    end)
    rul.list:SetPoint("TOPLEFT", 0, -56)

    rul.empty = UI.Text(rul.list, "No rules yet. \"Add rule\" starts one for the zone you're in.", "GameFontDisable")
    rul.empty:SetPoint("CENTER")

    local function Side(text, y, fn)
        local b = UI.Button(page, text, 110, 22, fn)
        b:SetPoint("TOPLEFT", LIST_W + 10, y)
        return b
    end
    Side("Add rule", -56, function()
        rul.sel = NS.NewRule()
        RulesRefresh()
        UI.RefreshAll()
        NS.CheckRules(false)
    end)
    Side("Move up", -84, function() if rul.sel then NS.MoveRule(rul.sel, -1) end end)
    Side("Move down", -112, function() if rul.sel then NS.MoveRule(rul.sel, 1) end end)
    Side("Delete", -140, function() if rul.sel then NS.DeleteRule(rul.sel) end end)

    -- The editor for the picked rule.
    local function Sel() return rul.sel end
    local function Field(key, fallback)
        return function()
            local r = Sel()
            if r == nil then return fallback end
            return r[key]
        end
    end
    local function Setter(key)
        return function(v)
            local r = Sel()
            if not r then return end
            r[key] = v
            NS.Changed()
        end
    end
    local function Add(w) rul.widgets[#rul.widgets + 1] = w; return w end
    local function Label(text, x, y)
        local t = UI.Text(page, text, "GameFontNormalSmall")
        t:SetPoint("TOPLEFT", x, y)
        return t
    end

    local y = -226
    local on = Add(UI.Check(page, "This rule is on", Field("on", false), Setter("on")))
    on:SetPoint("TOPLEFT", 0, y)

    y = y - 32
    Label("Zone", 2, y - 5)
    local zone = Add(UI.Edit(page, 200, false, Field("zone", ""), Setter("zone")))
    zone.allowEmpty = true
    zone:SetPoint("TOPLEFT", 70, y)
    local zoneNow = Add({ SetActive = function(self, onNow) self.b:SetEnabled(onNow); self.b:SetAlpha(onNow and 1 or 0.5) end })
    zoneNow.b = UI.Button(page, "Use current", 96, 22, function()
        local r = Sel()
        if not r then return end
        r.zone = NS.Where()
        NS.Changed()
        UI.RefreshAll()
    end)
    zoneNow.b:SetPoint("LEFT", zone, "RIGHT", 8, 0)

    Label("Subzone", 420, y - 5)
    local sub = Add(UI.Edit(page, 200, false, Field("subzone", ""), Setter("subzone")))
    sub.allowEmpty = true
    sub:SetPoint("TOPLEFT", 490, y)
    local subNow = Add({ SetActive = function(self, onNow) self.b:SetEnabled(onNow); self.b:SetAlpha(onNow and 1 or 0.5) end })
    subNow.b = UI.Button(page, "Use current", 96, 22, function()
        local r = Sel()
        if not r then return end
        local z, s = NS.Where()
        r.zone, r.subzone = z, s
        NS.Changed()
        UI.RefreshAll()
    end)
    subNow.b:SetPoint("LEFT", sub, "RIGHT", 8, 0)

    y = y - 32
    Label("When", 2, y - 5)
    local when = Add(UI.Dropdown(page, 206, function()
        local items = {}
        for _, s in ipairs(NS.STATES) do items[#items + 1] = { value = s.key, label = s.label } end
        return items
    end, Field("state", "any"), Setter("state")))
    when:SetPoint("TOPLEFT", 64, y)

    Label("Do", 420, y - 5)
    local action = Add(UI.Dropdown(page, 206, function()
        local items = {}
        for _, a in ipairs(NS.ACTIONS) do items[#items + 1] = { value = a.key, label = a.label } end
        return items
    end, Field("action", "list"), Setter("action")))
    action:SetPoint("TOPLEFT", 484, y)

    y = y - 32
    Label("Playlist", 2, y - 5)
    rul.listDrop = Add(UI.Dropdown(page, 206, function()
        local items = {}
        for _, pl in ipairs(NS.Playlists()) do
            items[#items + 1] = { value = pl.id, label = pl.name .. "  (" .. #pl.ids .. ")" }
        end
        return items
    end, function()
        local r = Sel()
        return r and r.list or "fav"
    end, Setter("list")))
    rul.listDrop:SetPoint("TOPLEFT", 64, y)
    rul.shuffle = Add(UI.Check(page, "Shuffle", Field("shuffle", false), Setter("shuffle")))
    rul.shuffle:SetPoint("TOPLEFT", 290, y + 1)

    local foot = UI.Text(page, "Leave Zone and Subzone empty for a rule that applies everywhere. Names must match the "
        .. "minimap's zone text; \"Use current\" fills them in. A dungeon's name goes in Zone.", "GameFontDisableSmall")
    foot:SetPoint("TOPLEFT", 2, y - 34)
    foot:SetWidth(BODY_W - 4)
    foot:SetWordWrap(true)
end

---------------------------------------------------------
--  SECTION: Now playing
---------------------------------------------------------
local bar = {}

local function BarRefresh()
    local P = NS.player
    if P.id then
        bar.title:SetText(NS.TrackName(P.id))
    elseif P.gapUntil then
        bar.title:SetText("|cff808080A pause before the next track|r")
    elseif P.silent then
        bar.title:SetText("|cff808080Silence|r")
    else
        bar.title:SetText("|cff808080Nothing playing. The game's own music is on.|r")
    end
    local off = NS.MusicOff()
    bar.musicOn:SetShown(off)
    if off then
        bar.source:SetText("|cffff5555Music is turned off in the game's sound options.|r")
    elseif P.owner then
        local where = P.order and ("   track " .. P.pos .. " of " .. #P.order) or ""
        bar.source:SetText((P.label or "") .. where)
    else
        bar.source:SetText("")
    end
    local playing = P.owner ~= nil
    bar.stop:SetEnabled(playing)
    bar.prev:SetEnabled(P.order ~= nil)
    bar.next:SetEnabled(P.order ~= nil)
end

local function BarTick()
    local at, len = NS.Progress()
    if at then
        bar.time:SetText(NS.FmtTime(at) .. " / " .. NS.FmtTime(len))
        bar.fill:SetWidth(math.max(1, BODY_W * math.min(1, at / len)))
        bar.fill:Show()
    else
        bar.time:SetText("")
        bar.fill:Hide()
    end
end

local function GetVar(name)
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    return get and get(name)
end
local function SetVar(name, value)
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if set then pcall(set, name, value) end
end

local function BuildBar(body)
    local f = CreateFrame("Frame", nil, body)
    f:SetPoint("BOTTOMLEFT")
    f:SetPoint("BOTTOMRIGHT")
    f:SetHeight(BAR_H)
    bar.frame = f

    bar.title = UI.Text(f, "", "GameFontNormal")
    bar.title:SetPoint("TOPLEFT", 0, 0)
    bar.title:SetWidth(BODY_W - 120)
    bar.title:SetWordWrap(false)
    bar.time = UI.Text(f, "", "GameFontHighlightSmall")
    bar.time:SetPoint("TOPRIGHT", 0, -2)
    bar.source = UI.Text(f, "", "GameFontHighlightSmall")
    bar.source:SetPoint("TOPLEFT", 0, -17)
    bar.source:SetTextColor(0.7, 0.7, 0.7)
    bar.musicOn = UI.Button(f, "Turn music on", 120, 18, function()
        SetVar("Sound_EnableAllSound", "1")
        SetVar("Sound_EnableMusic", "1")
        NS.Changed()
    end)
    bar.musicOn:SetPoint("LEFT", bar.source, "RIGHT", 10, 0)

    local track = f:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("TOPLEFT", 0, -34)
    track:SetPoint("TOPRIGHT", 0, -34)
    track:SetHeight(6)
    track:SetColorTexture(0.1, 0.1, 0.11, 1)
    bar.fill = f:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT", 0, -34)
    bar.fill:SetHeight(6)
    bar.fill:SetColorTexture(NS.AccentColor())
    bar.fill:Hide()

    bar.prev = UI.Button(f, "Previous", 80, 24, function() NS.Prev() end)
    bar.prev:SetPoint("TOPLEFT", 0, -50)
    bar.stop = UI.Button(f, "Stop", 70, 24, function() NS.Stop() end)
    bar.stop:SetPoint("LEFT", bar.prev, "RIGHT", 6, 0)
    Tip(bar.stop, "Stop", "Stops what you picked and goes back to your rules. Stopping a rule's music holds "
        .. "that rule off until another one matches.")
    bar.next = UI.Button(f, "Next", 70, 24, function() NS.Next() end)
    bar.next:SetPoint("LEFT", bar.stop, "RIGHT", 6, 0)

    local shuffle = UI.Check(f, "Shuffle", function() return NS.db.shuffle end, function(v) NS.SetShuffle(v) end)
    shuffle:SetPoint("LEFT", bar.next, "RIGHT", 18, 0)
    local loop = UI.Check(f, "Repeat the list", function() return NS.db.loop end, function(v) NS.db.loop = v end)
    loop:SetPoint("LEFT", shuffle, "RIGHT", 70, 0)

    local volume = UI.Slider(f, "Music volume", 0, 100, 5, 220, function()
        local v = tonumber(GetVar("Sound_MusicVolume") or "") or 0.4
        return math.floor(v * 20 + 0.5) * 5
    end, function(v)
        SetVar("Sound_MusicVolume", tostring(v / 100))
    end)
    volume:SetPoint("TOPRIGHT", 0, -46)

    local wait, slow = 0, 0
    f:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < 0.1 then return end
        slow = slow + wait
        wait = 0
        BarTick()
        if slow >= 0.5 then
            slow = 0
            if current == "rules" then RulesLight() end
        end
    end)
end

---------------------------------------------------------
--  SECTION: Window
---------------------------------------------------------
local TABS = {
    { key = "library", text = "Library", build = BuildLibrary },
    { key = "playlists", text = "Playlists", build = BuildPlaylists },
    { key = "rules", text = "Rules", build = BuildRules },
}

local function ShowTab(key)
    current = key
    UI.CloseMenu()
    for _, t in ipairs(TABS) do
        pages[t.key]:SetShown(t.key == key)
        tabButtons[t.key].line:SetShown(t.key == key)
    end
    NS.RefreshUI()
    UI.RefreshAll()
end

function NS.RefreshUI()
    if not frame or not frame:IsShown() then return end
    BarRefresh()
    BarTick()
    Refreshers[current]()
end

local function Build()
    frame = UI.Window({ name = "OSTFrame", title = "OST", width = BODY_W + 36, height = 620 })
    local body = frame.body

    local prev
    for _, t in ipairs(TABS) do
        local b = UI.Button(body, t.text, 110, 24, function() ShowTab(t.key) end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 0, 0) end
        b.line = b:CreateTexture(nil, "OVERLAY")
        b.line:SetPoint("BOTTOMLEFT", 4, -3)
        b.line:SetPoint("BOTTOMRIGHT", -4, -3)
        b.line:SetHeight(2)
        b.line:SetColorTexture(NS.AccentColor())
        tabButtons[t.key] = b
        prev = b

        local page = CreateFrame("Frame", nil, body)
        page:SetPoint("TOPLEFT", 0, -34)
        page:SetPoint("BOTTOMRIGHT", 0, BAR_H + 8)
        pages[t.key] = page
        t.build(page)
    end
    local settings = UI.Button(body, "Settings", 90, 24, function() NS.ShowConfig() end)
    settings:SetPoint("TOPRIGHT", 0, 0)
    local count = 0
    for _ in pairs(NS.tracks) do count = count + 1 end
    local total = UI.Text(body, count .. " tracks", "GameFontDisableSmall")
    total:SetPoint("RIGHT", settings, "LEFT", -10, 0)

    BuildBar(body)
    frame:HookScript("OnShow", function()
        -- Open on the zone you're standing in: its name goes in the search box,
        -- which lists what the game plays there. A zone with no music listed
        -- leaves the search alone, or clears it if it still holds the last zone.
        if NS.db.openOnZone then
            local zone = NS.Where()
            if NS.ZoneHasMusic(zone) then
                lib.search, lib.auto = zone, zone
                lib.list.offset = 0
            elseif lib.auto and lib.search == lib.auto then
                lib.search, lib.auto = "", nil
            end
        end
        ShowTab(current)
    end)
    frame:HookScript("OnHide", function() UI.CloseMenu() end)
end

function NS.Toggle()
    if not NS.db then return end
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
end

function NS.ShowTab(key)
    if not NS.db then return end
    if not frame then Build() end
    current = key
    if frame:IsShown() then ShowTab(key) else frame:Show() end
end
