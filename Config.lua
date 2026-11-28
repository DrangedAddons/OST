---------------------------------------------------------
--  OST - settings window, launcher, Options page
--  Author: Dranged
---------------------------------------------------------
local ADDON, NS = ...
local UI = NS.UI
local ICON = "Interface\\AddOns\\OST\\icon"
NS.ICON = ICON

local frame

local function Build()
    local db = NS.db
    frame = UI.Window({ name = "OSTConfig", title = "OST settings", width = 420, height = NS.HasEllesmere() and 392 or 342 })
    local body = frame.body

    local y = 0
    local function Row(widget, step)
        widget:SetPoint("TOPLEFT", 0, y)
        y = y - (step or 28)
        return widget
    end

    Row(UI.Check(body, "Play music by my rules", function() return db.rulesOn end, function(v)
        db.rulesOn = v
        NS.CheckRules(true)
        NS.Changed()
    end))
    Row(UI.Check(body, "Start a finished list over", function() return db.loop end,
        function(v) db.loop = v end), 36)

    Row(UI.Slider(body, "Silence between tracks (seconds)", 0, 120, 5, 240,
        function() return db.gap end, function(v) db.gap = v end), 46)

    if NS.HasEllesmere() then
        local label = UI.Text(body, "Window look", "GameFontNormalSmall")
        Row(label, 16)
        Row(UI.Dropdown(body, 240, function()
            local items = {}
            for _, o in ipairs(NS.LookOptions()) do items[#items + 1] = { value = o.value, label = o.text } end
            return items
        end, function() return db.theme end, function(v) NS.SetLook(v) end), 34)
    end

    Row(UI.Check(body, "Show minimap button", function() return not db.minimap.hide end,
        function(v) UI.SetLauncherShown(db.minimap, v) end), 34)

    local about = UI.Text(body, "The track list comes from the game's own files (WoW Forever " .. tostring(NS.DATA_BUILD)
        .. "). OST plays them on the game's music channel, so the Music volume slider and the game's music "
        .. "on/off setting apply. The game has no pause or seek for music, so there is only stop, previous and next.",
        "GameFontDisableSmall")
    about:SetPoint("TOPLEFT", 4, y)
    about:SetWidth(380)
    about:SetWordWrap(true)

    local close = UI.Button(body, "Close", 100, 24, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", 0, 0)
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
