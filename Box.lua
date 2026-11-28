---------------------------------------------------------
--  OST - the track box: what just started playing, with a favourite star
--  Author: Dranged
---------------------------------------------------------
-- A small box that fades in when OST starts a track, stays a few seconds and
-- fades out. The star adds the track to Favourites; a click on the rest opens
-- the main window.
--
-- It only ever shows tracks OST itself is playing. The game has no call that
-- says which track its own zone music is on, so the game's music is never
-- named here, and OST doesn't play music in its place to have something to name.
local ADDON, NS = ...
local UI = NS.UI

local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local FADE_IN, FADE_OUT = 0.3, 1.0
local MIN_W, MAX_W = 190, 440

-- Where the presets sit, as offsets from that corner or edge of the screen.
local ANCHORS = {
    TOPLEFT = { 24, -24 }, TOP = { 0, -24 }, TOPRIGHT = { -24, -24 },
    LEFT = { 24, 0 }, RIGHT = { -24, 0 },
    BOTTOMLEFT = { 24, 24 }, BOTTOM = { 0, 24 }, BOTTOMRIGHT = { -24, 24 },
}
NS.BOX_PLACES = {
    { value = "TOPLEFT", label = "Top left" }, { value = "TOP", label = "Top" },
    { value = "TOPRIGHT", label = "Top right" }, { value = "LEFT", label = "Left" },
    { value = "RIGHT", label = "Right" }, { value = "BOTTOMLEFT", label = "Bottom left" },
    { value = "BOTTOM", label = "Bottom" }, { value = "BOTTOMRIGHT", label = "Bottom right" },
}

local box
local shownAt, holdFor, held    -- when it came up, how long it stays, kept up by the mouse

function NS.PlaceBox()
    if not box then return end
    local db = NS.db.box
    box:SetScale(math.max(0.5, (db.scale or 100) / 100))
    box:ClearAllPoints()
    local pos = db.pos
    if pos then
        box:SetPoint(pos[1], UIParent, pos[1], pos[2], pos[3])
    else
        local anchor = ANCHORS[db.anchor] and db.anchor or "TOPLEFT"
        box:SetPoint(anchor, UIParent, anchor, ANCHORS[anchor][1], ANCHORS[anchor][2])
    end
end

local function DrawStar()
    local fav = box.id and NS.IsFav(box.id)
    box.star.tex:SetDesaturated(not fav)
    box.star.tex:SetAlpha(fav and 1 or 0.35)
end

local function Build()
    box = CreateFrame("Button", "OSTBox", UIParent, "BackdropTemplate")
    box:SetSize(MIN_W, 42)
    box:SetFrameStrata("MEDIUM")
    box:SetClampedToScreen(true)
    box:SetMovable(true)
    UI.Backdrop(box, 0.04, 0.04, 0.05, 0.88)
    box:Hide()

    box.star = CreateFrame("Button", nil, box)
    box.star:SetSize(22, 22)
    box.star:SetPoint("LEFT", 9, 0)
    box.star.tex = box.star:CreateTexture(nil, "ARTWORK")
    box.star.tex:SetAllPoints()
    box.star.tex:SetTexture(STAR)
    box.star:SetScript("OnClick", function()
        if not box.id then return end
        NS.ToggleFav(box.id)
        shownAt = GetTime() - FADE_IN      -- the hold starts over, so the change can be seen
    end)
    box.star:SetScript("OnEnter", function(self)
        held = true
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine(NS.IsFav(box.id) and "Take out of Favourites" or "Add to Favourites", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    box.star:SetScript("OnLeave", function() held = false; GameTooltip:Hide() end)

    box.title = UI.Text(box, "", "GameFontNormal")
    box.title:SetPoint("TOPLEFT", box.star, "TOPRIGHT", 8, 3)
    box.title:SetPoint("RIGHT", -10, 0)
    box.title:SetWordWrap(false)
    box.sub = UI.Text(box, "", "GameFontHighlightSmall")
    box.sub:SetPoint("TOPLEFT", box.title, "BOTTOMLEFT", 0, -2)
    box.sub:SetPoint("RIGHT", -10, 0)
    box.sub:SetWordWrap(false)
    box.sub:SetTextColor(0.7, 0.7, 0.7)

    box:RegisterForClicks("LeftButtonUp")
    box:SetScript("OnClick", function() NS.Toggle() end)
    box:RegisterForDrag("LeftButton")
    box:SetScript("OnDragStart", function(self)
        if NS.db.box.movable then self:StartMoving() end
    end)
    box:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- Kept as an offset from the nearest corner, so it holds through a
        -- change of resolution or UI scale.
        local scale = self:GetScale()
        local cx, cy = self:GetCenter()
        local w, h = UIParent:GetWidth(), UIParent:GetHeight()
        if not (cx and cy and w and h) then return end
        cx, cy = cx * scale, cy * scale
        local point = (cy > h / 2 and "TOP" or "BOTTOM") .. (cx > w / 2 and "RIGHT" or "LEFT")
        local x = (cx > w / 2) and (self:GetRight() * scale - w) or (self:GetLeft() * scale)
        local y = (cy > h / 2) and (self:GetTop() * scale - h) or (self:GetBottom() * scale)
        NS.db.box.pos = { point, x / scale, y / scale }
        NS.PlaceBox()
        UI.RefreshAll()
    end)
    box:SetScript("OnEnter", function(self)
        held = true
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("OST", 1, 0.82, 0)
        GameTooltip:AddLine("|cffffd100Click|r to open the music window", 1, 1, 1)
        if NS.db.box.movable then GameTooltip:AddLine("|cffffd100Drag|r to move this box", 1, 1, 1) end
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() held = false; GameTooltip:Hide() end)

    box:SetScript("OnUpdate", function(self)
        local now = GetTime()
        if held then
            -- Under the mouse it stays, and the hold starts over when the mouse leaves.
            shownAt = now - FADE_IN
            self:SetAlpha(1)
            return
        end
        local t = now - shownAt
        if t < FADE_IN then
            self:SetAlpha(t / FADE_IN)
        elseif t < FADE_IN + holdFor then
            self:SetAlpha(1)
        elseif t < FADE_IN + holdFor + FADE_OUT then
            self:SetAlpha(1 - (t - FADE_IN - holdFor) / FADE_OUT)
        else
            self:Hide()
        end
    end)
    if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, box) end
end

-- Puts the box up for a track. line = the small text under the name.
local function Present(id, line)
    if not box then Build() end
    box.id = id
    box.title:SetText(NS.TrackName(id))
    box.sub:SetText(line or "")
    local w = math.max(box.title:GetStringWidth() or 0, box.sub:GetStringWidth() or 0) + 52
    box:SetWidth(math.max(MIN_W, math.min(MAX_W, w)))
    DrawStar()
    NS.PlaceBox()
    held = false
    holdFor = NS.db.box.seconds or 8
    -- Already up: stay solid instead of fading in again.
    shownAt = (box:IsShown() and (box:GetAlpha() or 0) > 0.9) and (GetTime() - FADE_IN) or GetTime()
    if not box:IsShown() then box:SetAlpha(0) end
    box:Show()
end

-- Player.lua calls this when a track starts.
function NS.TrackStarted(id)
    if not NS.db then return end
    local show = NS.db.box.show
    local P = NS.player
    if show == "never" or (show == "rule" and P.owner ~= "rule") then return end
    -- The main window already shows what's playing.
    if OSTFrame and OSTFrame:IsShown() then return end
    Present(id, P.label)
end

-- Core's NS.Changed: a favourite may have changed somewhere else.
function NS.RefreshBox()
    if box and box:IsShown() then DrawStar() end
end

-- For the settings window: show it now, with what's playing or a sample.
function NS.PreviewBox()
    if not NS.db then return end
    local P = NS.player
    local id = P.id
    local line = P.label
    if not id then
        id = NS.cats[1] and NS.cats[1].ids[1]
        line = "Sample"
    end
    if id then Present(id, line) end
end
