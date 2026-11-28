---------------------------------------------------------
--  OST - settings window, launcher, Options page
--  Author: Dranged
---------------------------------------------------------
local ADDON, NS = ...
local UI = NS.UI
local ICON = "Interface\\AddOns\\OST\\icon"
NS.ICON = ICON

local frame
local COL_W = 340

local function Build()
    local db = NS.db
    frame = UI.Window({ name = "OSTConfig", title = "OST settings", width = 760, height = 470 })
    local body = frame.body

    -- Two columns: music on the left, the track box on the right.
    local x, y = 0, 0
    local function Row(widget, step)
        widget:SetPoint("TOPLEFT", x, y)
        y = y - (step or 28)
        return widget
    end
    local function Header(text)
        Row(UI.Text(body, text, "GameFontNormal"), 24)
    end
    local function Label(text)
        Row(UI.Text(body, text, "GameFontNormalSmall"), 16)
    end

    Header("Music")
    Row(UI.Check(body, "Play music by my rules", function() return db.rulesOn end, function(v)
        db.rulesOn = v
        NS.CheckRules(true)
        NS.Changed()
    end))
    Row(UI.Check(body, "Start a finished list over", function() return db.loop end,
        function(v) db.loop = v end), 34)
    Row(UI.Slider(body, "Silence between tracks of a list (seconds)", 0, 120, 5, 260,
        function() return db.gap end, function(v) db.gap = v end), 48)

    local zoneOn = Row(UI.Check(body, "Play the zone's own music through OST", function() return db.zone.on end, function(v)
        db.zone.on = v
        NS.CheckRules(true)
        NS.Changed()
    end))
    local gaps = Row(UI.Check(body, "Keep the game's silences between zone tracks", function() return db.zone.gaps end,
        function(v) db.zone.gaps = v end), 30)
    local why = UI.Text(body, "The game doesn't tell addons which track its zone music is on. With the first box "
        .. "ticked, OST plays the zone's own tracks itself when none of your rules is playing, so it can name them. "
        .. "The game leaves 3 to 5 minutes of silence between zone tracks; untick the second box for music without a break.",
        "GameFontDisableSmall")
    Row(why, 76)
    why:SetWidth(COL_W)
    why:SetWordWrap(true)

    if NS.HasEllesmere() then
        Label("Window look")
        Row(UI.Dropdown(body, 260, function()
            local items = {}
            for _, o in ipairs(NS.LookOptions()) do items[#items + 1] = { value = o.value, label = o.text } end
            return items
        end, function() return db.theme end, function(v) NS.SetLook(v) end), 32)
    end
    Row(UI.Check(body, "Show minimap button", function() return not db.minimap.hide end,
        function(v) UI.SetLauncherShown(db.minimap, v) end))

    x, y = COL_W + 40, 0
    Header("Track box")
    Label("Pop up the track's name")
    Row(UI.Dropdown(body, 260, function()
        return {
            { value = "game", label = "For the zone's own music" },
            { value = "all", label = "For everything that plays" },
            { value = "never", label = "Never" },
        }
    end, function() return db.box.show end, function(v) db.box.show = v end), 34)

    Label("Where")
    Row(UI.Dropdown(body, 260, function()
        local items = {}
        for _, p in ipairs(NS.BOX_PLACES) do items[#items + 1] = p end
        if db.box.pos then items[#items + 1] = { value = "custom", label = "Where I dragged it" } end
        return items
    end, function() return db.box.pos and "custom" or db.box.anchor end, function(v)
        if v == "custom" then return end
        db.box.anchor, db.box.pos = v, nil
        NS.PlaceBox()
        NS.PreviewBox()
    end), 34)

    Row(UI.Check(body, "Let me drag the box", function() return db.box.movable end,
        function(v) db.box.movable = v end), 34)
    Row(UI.Slider(body, "Seconds on screen", 3, 60, 1, 260,
        function() return db.box.seconds end, function(v) db.box.seconds = v end), 46)
    Row(UI.Slider(body, "Box size (%)", 60, 200, 5, 260,
        function() return db.box.scale end, function(v) db.box.scale = v; NS.PlaceBox() end), 46)

    local preview = Row(UI.Button(body, "Show it now", 120, 22, function() NS.PreviewBox() end), 0)
    local reset = UI.Button(body, "Reset position", 130, 22, function()
        db.box.pos = nil
        NS.PlaceBox()
        NS.PreviewBox()
        UI.RefreshAll()
    end)
    reset:SetPoint("LEFT", preview, "RIGHT", 8, 0)
    y = y - 34
    local boxHelp = UI.Text(body, "The star in the box adds the track to your Favourites. Click the box to open the "
        .. "music window. \"Show it now\" brings it up so you can drag it.", "GameFontDisableSmall")
    Row(boxHelp, 0)
    boxHelp:SetWidth(COL_W)
    boxHelp:SetWordWrap(true)

    local about = UI.Text(body, "Track list from WoW Forever " .. tostring(NS.DATA_BUILD)
        .. ". There is no pause or seek: the game has neither for music.", "GameFontDisableSmall")
    about:SetPoint("BOTTOMLEFT", 2, 6)
    about:SetWidth(560)
    about:SetWordWrap(true)

    local close = UI.Button(body, "Close", 100, 24, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", 0, 0)

    -- The silences only matter while OST plays the zone's music.
    local oldRefresh = gaps.Refresh
    function gaps:Refresh()
        oldRefresh(self)
        self:SetActive(db.zone.on)
    end
end

function NS.ShowConfig()
    if not NS.db then return end
    if not frame then Build() end
    frame:Show()
end

function OST_OnCompartmentClick()
    NS.Toggle()
end

UI.RegisterSettingsPage(ICON, "/ost config", NS.ShowConfig)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if not NS.db then return end
    UI.Launcher({
        icon = ICON,
        db = NS.db.minimap,
        onLeft = NS.Toggle,
        onRight = NS.ShowConfig,
        lines = { "|cffffd100/ost|r opens the window" },
    })
end)
