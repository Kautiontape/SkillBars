-------------------------------------------------------------------------------
--  DeadSimpleSkillbar: movable bars that fill as a skill goes up. WoW Forever only.
--
--  Each bar follows one skill line, read by its ID (C_SkillInfo). Blizzard's
--  Skills window leaves out class skills such as Lockpicking, and a collapsed
--  header there hides the skills under it, so the skills this addon knows by
--  ID are asked for directly as well as read from the list.
--
--  The bar art is Blizzard's own (ColoredProgressBarTemplate, the bar in the
--  Skills window). Settings are saved per character, as skills are.
-------------------------------------------------------------------------------
local floor, min = math.floor, math.min

local DEFAULT_WIDTH, DEFAULT_SCALE, DEFAULT_COLOR = 220, 1, "blue"
local DEFAULT_Y = 150       -- above the middle of the screen
local BAR_HEIGHT = 29       -- the template's
local MAX_BARS = 12

local PROFESSION, SECONDARY, CLASS, WEAPON = 11, 9, 7, 6   -- skill line categories
local GROUPS = {
    { id = PROFESSION, label = "Professions" },
    { id = SECONDARY,  label = "Secondary skills" },
    { id = CLASS,      label = "Class skills" },
    { id = WEAPON,     label = "Weapon skills" },
}

-- Skill line IDs to ask for by ID (SkillLine.db2), with the group each goes in.
local KNOWN = {
    [164] = PROFESSION, [165] = PROFESSION, [171] = PROFESSION, [182] = PROFESSION, [186] = PROFESSION,
    [197] = PROFESSION, [202] = PROFESSION, [333] = PROFESSION, [393] = PROFESSION,
    [129] = SECONDARY, [185] = SECONDARY, [356] = SECONDARY,   -- First Aid, Cooking, Fishing
    [633] = CLASS, [40] = CLASS,                               -- Lockpicking, Poisons
}

local CT = ColoredProgressBarMixin.ColorType
local COLORS = {
    { key = "blue",   label = "Blue",   type = CT.Blue },
    { key = "green",  label = "Green",  type = CT.Green },
    { key = "red",    label = "Red",    type = CT.Red },
    { key = "purple", label = "Purple", type = CT.White, r = 0.68, g = 0.40, b = 1.00 },
    { key = "pink",   label = "Pink",   type = CT.White, r = 1.00, g = 0.45, b = 0.75 },
    { key = "orange", label = "Orange", type = CT.White, r = 1.00, g = 0.55, b = 0.15 },
    { key = "gold",   label = "Gold",   type = CT.White, r = 1.00, g = 0.82, b = 0.20 },
    { key = "teal",   label = "Teal",   type = CT.White, r = 0.20, g = 0.85, b = 0.80 },
    { key = "white",  label = "White",  type = CT.White },
}
local COLOR_BY_KEY = {}
for _, c in ipairs(COLORS) do COLOR_BY_KEY[c.key] = c end

local WIDTHS = { { 160, "Short" }, { 220, "Medium" }, { 300, "Long" }, { 400, "Extra long" } }
local SCALES = { { 0.8, "Small" }, { 1, "Normal" }, { 1.25, "Large" }, { 1.5, "Extra large" }, { 2, "Huge" } }

local db
local frames = {}           -- frames[i] shows db.bars[i]

-------------------------------------------------------------------------------
--  Skills
-------------------------------------------------------------------------------
-- A rank to show: headers and unlearned skills have none, and the lines capped
-- at 1 (a rogue's Assassination, a druid's Feral Combat) never go up.
local function Learned(info)
    return info and info.name and info.name ~= "" and (info.maxRank or 0) > 1
end

-- { [group id] = { {id, name}, ... sorted by name } }
local function SkillsByGroup()
    local groups, seen = {}, {}
    for _, g in ipairs(GROUPS) do groups[g.id] = {} end
    local function Add(info, group)
        if not Learned(info) or seen[info.skillID] or not groups[group] then return end
        seen[info.skillID] = true
        table.insert(groups[group], { id = info.skillID, name = info.name })
    end
    for id, group in pairs(KNOWN) do Add(C_SkillInfo.GetSkillLineInfoByID(id), group) end
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        -- A parent means a part of another skill (an expansion's tier of a profession).
        if info and (info.parentSkillLineID or 0) == 0 then Add(info, info.skillLineCategoryID) end
    end
    for _, list in pairs(groups) do table.sort(list, function(a, b) return a.name < b.name end) end
    return groups
end

-------------------------------------------------------------------------------
--  Bars
-------------------------------------------------------------------------------
local OpenMenu

local function Label(bar, value)
    if bar.hideName then return value end
    return (bar.name or "Skill") .. "  " .. value
end

local function Paint(frame, bar)
    local color = COLOR_BY_KEY[bar.color] or COLOR_BY_KEY[DEFAULT_COLOR]
    frame:SetFillTextureByColorType(color.type)
    frame.Fill:SetVertexColor(color.r or 1, color.g or 1, color.b or 1)

    local percent, text = 0, nil
    if not bar.skill then
        text = "Right-click to pick a skill"
    else
        local info = C_SkillInfo.GetSkillLineInfoByID(bar.skill)
        if Learned(info) then
            bar.name = info.name
            percent = min(1, info.rank / info.maxRank)
            local bonus = info.modifier or 0
            local rank = bonus > 0 and ("%d |cff20ff20(+%d)|r"):format(info.rank, bonus) or tostring(info.rank)
            text = Label(bar, rank .. " / " .. info.maxRank)
        else
            text = Label(bar, "not learned")
        end
    end
    -- After the texture: setting its atlas puts the fill back to full width.
    frame:SetFillPercent(percent)
    frame:SetText(text)
end

-- Positions are saved as the bar's center, from the middle of the screen in
-- UIParent's units, so a bar grows and shrinks in place.
local function Place(frame, bar)
    local scale = bar.scale or DEFAULT_SCALE
    frame:SetScale(scale)
    frame:SetSize(bar.width or DEFAULT_WIDTH, BAR_HEIGHT)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", (bar.x or 0) / scale, (bar.y or DEFAULT_Y) / scale)
end

local function SavePosition(frame)
    local bar = db.bars[frame.index]
    local x, y = frame:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (bar and x and ux) then return end
    local scale = frame:GetScale()
    bar.x, bar.y = floor(x * scale - ux + 0.5), floor(y * scale - uy + 0.5)
end

local function StopDrag(frame)
    if not frame.dragging then return end
    frame.dragging = nil
    frame:StopMovingOrSizing()
    SavePosition(frame)
    if db.bars[frame.index] then Place(frame, db.bars[frame.index]) end
end

local function CreateBar(index)
    local frame = CreateFrame("Frame", nil, UIParent, "ColoredProgressBarTemplate")
    frame.index = index
    frame:SetFrameStrata("LOW")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if db.locked then return end
        GameTooltip:Hide()
        self.dragging = true
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", StopDrag)
    frame:SetScript("OnHide", StopDrag)
    frame:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            GameTooltip:Hide()
            OpenMenu(self, self.index)
        end
    end)
    frame:SetScript("OnEnter", function(self)
        if db.locked then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Dead Simple Skillbar")
        GameTooltip:AddLine("Drag to move", 1, 1, 1)
        GameTooltip:AddLine("Right-click for options", 1, 1, 1)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return frame
end

local function PaintAll()
    for i, bar in ipairs(db.bars) do
        if frames[i] then Paint(frames[i], bar) end
    end
end

-- Bars added, removed, moved or resized.
local function Rebuild()
    for i, bar in ipairs(db.bars) do
        frames[i] = frames[i] or CreateBar(i)
        Place(frames[i], bar)
        Paint(frames[i], bar)
        frames[i]:Show()
    end
    for i = #db.bars + 1, #frames do frames[i]:Hide() end
end

-- A new bar goes under the last one and looks like it.
local function AddBar()
    local last = db.bars[#db.bars]
    local bar = {}
    if last then
        bar.color, bar.width, bar.scale, bar.hideName = last.color, last.width, last.scale, last.hideName
        bar.x = last.x
        bar.y = (last.y or DEFAULT_Y) - (BAR_HEIGHT + 3) * (last.scale or DEFAULT_SCALE)
    end
    table.insert(db.bars, bar)
    Rebuild()
end

-------------------------------------------------------------------------------
--  Menu
-------------------------------------------------------------------------------
-- One choice out of a list, saved in bar[field]. The menu stays open, to try a few.
local function AddChoices(menu, label, bar, field, default, choices)
    local sub = menu:CreateButton(label)
    for _, c in ipairs(choices) do
        local value = c.key or c[1]
        sub:CreateRadio(c.label or c[2],
            function() return (bar[field] or default) == value end,
            function()
                bar[field] = value
                Rebuild()
                return MenuResponse.Refresh
            end)
    end
end

local function AddSkillChoices(menu, bar)
    local groups, any = SkillsByGroup(), false
    for _, g in ipairs(GROUPS) do
        if #groups[g.id] > 0 then
            any = true
            menu:CreateTitle(g.label)
            for _, skill in ipairs(groups[g.id]) do
                menu:CreateRadio(skill.name,
                    function() return bar.skill == skill.id end,
                    function()
                        bar.skill, bar.name = skill.id, skill.name
                        Rebuild()
                    end)
            end
        end
    end
    if not any then menu:CreateTitle("No skills learned yet") end
end

local function AddBarOptions(menu, index)
    local bar = db.bars[index]
    AddSkillChoices(menu:CreateButton("Skill"), bar)
    AddChoices(menu, "Color", bar, "color", DEFAULT_COLOR, COLORS)
    AddChoices(menu, "Length", bar, "width", DEFAULT_WIDTH, WIDTHS)
    AddChoices(menu, "Size", bar, "scale", DEFAULT_SCALE, SCALES)
    menu:CreateCheckbox("Show skill name",
        function() return not bar.hideName end,
        function() bar.hideName = not bar.hideName or nil; PaintAll() end)
    menu:CreateButton("Remove this bar", function()
        table.remove(db.bars, index)
        Rebuild()
    end)
end

-- On a bar: that bar's options. From /skillbar: every bar's, each in a submenu.
function OpenMenu(owner, index)
    MenuUtil.CreateContextMenu(owner, function(_, menu)
        menu:CreateTitle("Dead Simple Skillbar")
        if index then
            AddBarOptions(menu, index)
        else
            for i, bar in ipairs(db.bars) do
                AddBarOptions(menu:CreateButton(bar.name or ("Bar " .. i)), i)
            end
        end
        menu:CreateDivider()
        if #db.bars < MAX_BARS then menu:CreateButton("Add another bar", AddBar) end
        menu:CreateCheckbox("Lock bars in place",
            function() return db.locked end,
            function() db.locked = not db.locked or nil end)
    end)
end

function DeadSimpleSkillbar_OnAddonCompartmentClick()
    if db then OpenMenu(UIParent) end
end

SLASH_SKILLBAR1 = "/skillbar"
SLASH_SKILLBAR2 = "/skillbars"
SlashCmdList.SKILLBAR = function(msg)
    if not db then return end
    if msg:lower():match("^%s*reset%s*$") then
        -- Bars lost off-screen or behind something: stack them in the middle again.
        for i, bar in ipairs(db.bars) do
            bar.x, bar.y = nil, DEFAULT_Y - (i - 1) * (BAR_HEIGHT + 3) * (bar.scale or DEFAULT_SCALE)
        end
        db.locked = nil
        if #db.bars == 0 then AddBar() end
        Rebuild()
        return
    end
    OpenMenu(UIParent)
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local queued = false

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        DeadSimpleSkillbarDB = DeadSimpleSkillbarDB or { bars = { {} } }
        db = DeadSimpleSkillbarDB
        db.bars = db.bars or {}
        Rebuild()
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("SKILL_LINES_CHANGED")
        self:RegisterEvent("CHAT_MSG_SKILL")
        return
    end
    -- One repaint for a burst of events, on the next frame.
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        PaintAll()
    end)
end)
