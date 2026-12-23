-- Stubbed WoW API tests for DeadSimpleSkillbar.lua under lua5.1, run from the addon's folder:
--   lua5.1 tests/harness.lua
-- This checks the addon's own logic, not that the game's API behaves as stubbed.
local failures, checks = 0, 0
local function check(name, got, want)
    checks = checks + 1
    if got ~= want then
        failures = failures + 1
        print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
    end
end

-- The game ------------------------------------------------------------------
local byID, list = {}, {}
C_SkillInfo = {
    GetSkillLineInfoByID = function(id) return byID[id] end,
    GetNumSkillLines = function() return #list end,
    GetSkillLineInfo = function(i) return list[i] end,
}
local function Skill(id, name, rank, maxRank, category, extra)
    local s = { skillID = id, name = name, rank = rank, maxRank = maxRank, modifier = 0,
        parentSkillLineID = 0, skillLineCategoryID = category }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

ColoredProgressBarMixin = { ColorType = { Red = 1, Green = 2, Blue = 3, White = 4 } }
MenuResponse = { Refresh = 2 }
GameTooltip = setmetatable({}, { __index = function() return function() end end })
SlashCmdList = {}
UIParent = { GetCenter = function() return 960, 540 end }

local made = {}
function CreateFrame(_, _, parent, template)
    local f = { scripts = {}, events = {}, template = template, parent = parent, scale = 1, shown = true }
    f.Fill = { SetVertexColor = function(_, r, g, b) f.tint = { r, g, b } end }
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetFillTextureByColorType(t) self.fillType = t; self.percent = "atlas" end
    function f:SetFillPercent(p) self.percent = p end
    function f:SetText(t) self.text = t end
    function f:SetScale(s) self.scale = s end
    function f:GetScale() return self.scale end
    function f:SetSize(w) self.width = w end
    function f:SetPoint(_, _, _, x, y) self.x, self.y = x, y end
    function f:GetCenter() return 960 / self.scale + self.x, 540 / self.scale + self.y end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
    function f:StartMoving() self.moving = true end
    function f:StopMovingOrSizing() self.moving = false end
    for _, k in ipairs({ "SetFrameStrata", "SetClampedToScreen", "SetMovable", "EnableMouse", "RegisterForDrag",
        "ClearAllPoints" }) do f[k] = function() end end
    made[#made + 1] = f
    return f
end

local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function RunTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end

local function Node(text) -- a menu description that records what was put in it
    local n = { text = text, items = {} }
    local function Add(kind) return function(self, label, a, b)
        local c = Node(label)
        c.kind = kind
        if kind == "button" then c.click = a else c.selected, c.click = a, b end
        self.items[#self.items + 1] = c
        return c
    end end
    n.CreateButton, n.CreateRadio, n.CreateCheckbox = Add("button"), Add("radio"), Add("checkbox")
    n.CreateTitle, n.CreateDivider = Add("title"), Add("divider")
    return n
end
local menu
MenuUtil = { CreateContextMenu = function(owner, generator) menu = Node(); generator(owner, menu) end }
local function Item(node, ...)
    for _, label in ipairs({ ... }) do
        local found
        for _, c in ipairs(node.items) do if c.text == label then found = c end end
        if not found then return nil end
        node = found
    end
    return node
end

-- Load and log in -----------------------------------------------------------
byID[633] = Skill(633, "Lockpicking", 43, 85, 7)   -- by ID only: not in the list, like Blizzard's window
byID[164] = Skill(164, "Blacksmithing", 143, 150, 11)
byID[185] = Skill(185, "Cooking", 0, 0, 9)          -- not learned
list = {
    Skill(11, "Professions", 0, 0, 0, { isHeader = true }),
    byID[164],
    Skill(2437, "Classic Blacksmithing", 143, 150, 11, { parentSkillLineID = 164 }),
    Skill(253, "Assassination", 1, 1, 7),
    Skill(173, "Daggers", 80, 85, 6),
    Skill(98, "Common", 300, 300, 10),
}
assert(loadfile("DeadSimpleSkillbar.lua"))("DeadSimpleSkillbar", {})
local events = made[1]
SlashCmdList.SKILLBAR("")                          -- before login: nothing, and no error
check("no menu before login", menu, nil)
events.scripts.OnEvent(events, "PLAYER_LOGIN")
local bar = made[2]
check("first bar uses the game's art", bar.template, "ColoredProgressBarTemplate")
check("first bar prompts", bar.text, "Right-click to pick a skill")
check("first bar is empty", bar.percent, 0)

-- Picking a skill -----------------------------------------------------------
bar.scripts.OnMouseUp(bar, "LeftButton")
check("left click opens nothing", menu, nil)
bar.scripts.OnMouseUp(bar, "RightButton")
local labels = {}
for _, c in ipairs(Item(menu, "Skill").items) do labels[#labels + 1] = c.text end
check("skills offered", table.concat(labels, ","),
    "Professions,Blacksmithing,Class skills,Lockpicking,Weapon skills,Daggers")
Item(menu, "Skill", "Lockpicking").click()
check("lockpicking text", bar.text, "Lockpicking  43 / 85")
check("lockpicking fill", bar.percent, 43 / 85)
check("saved skill", DeadSimpleSkillbarDB.bars[1].skill, 633)
check("picked radio on", Item(menu, "Skill", "Lockpicking").selected(), true)
check("other radio off", Item(menu, "Skill", "Blacksmithing").selected(), false)

-- Skill-ups -----------------------------------------------------------------
byID[633].rank = 44
events.scripts.OnEvent(events, "CHAT_MSG_SKILL")
events.scripts.OnEvent(events, "SKILL_LINES_CHANGED")
check("one repaint for two events", #timers, 1)
RunTimers()
check("skill-up text", bar.text, "Lockpicking  44 / 85")
events.scripts.OnEvent(events, "SKILL_LINES_CHANGED")
check("later events still repaint", #timers, 1)
byID[633].modifier = 5
RunTimers()
check("bonus shown", bar.text, "Lockpicking  44 |cff20ff20(+5)|r / 85")
byID[633].modifier, byID[633].rank = 0, 85
events.scripts.OnEvent(events, "SKILL_LINES_CHANGED"); RunTimers()
check("full at the cap", bar.percent, 1)

-- Looks ---------------------------------------------------------------------
check("menu stays open for colors", Item(menu, "Color", "Purple").click(), MenuResponse.Refresh)
check("purple tints white art", bar.fillType, 4)
check("purple tint", bar.tint[1], 0.68)
check("fill kept after color change", bar.percent, 1)
Item(menu, "Color", "Green").click()
check("green art", bar.fillType, 2)
check("green is untinted", bar.tint[1], 1)
Item(menu, "Length", "Long").click()
check("width", bar.width, 300)
Item(menu, "Show skill name").click()
check("name hidden", bar.text, "85 / 85")
Item(menu, "Show skill name").click()
check("name back", bar.text, "Lockpicking  85 / 85")

-- Moving --------------------------------------------------------------------
bar.scripts.OnDragStart(bar)
check("drag starts", bar.moving, true)
bar.x, bar.y = -200, 90
bar.scripts.OnDragStop(bar)
check("saved x", DeadSimpleSkillbarDB.bars[1].x, -200)
check("saved y", DeadSimpleSkillbarDB.bars[1].y, 90)
Item(menu, "Size", "Huge").click()
local cx, cy = bar:GetCenter()
check("center x kept when scaled", cx * bar.scale - 960, -200)
check("center y kept when scaled", cy * bar.scale - 540, 90)
bar.scripts.OnDragStart(bar); bar.x = bar.x + 10; bar.scripts.OnDragStop(bar)
check("scaled drag saves in screen units", DeadSimpleSkillbarDB.bars[1].x, -180)
Item(menu, "Lock bars in place").click()
bar.scripts.OnDragStart(bar)
check("locked bars don't drag", bar.moving, false)
bar.scripts.OnMouseUp(bar, "RightButton")
check("locked bars still open the menu", Item(menu, "Lock bars in place").selected(), true)

-- More bars -----------------------------------------------------------------
Item(menu, "Add another bar").click()
local second = made[3]
check("second bar copies the look", second.fillType, 2)
check("second bar is lower", DeadSimpleSkillbarDB.bars[2].y, 90 - 64)
check("second bar has no skill", second.text, "Right-click to pick a skill")
second.scripts.OnMouseUp(second, "RightButton")
Item(menu, "Skill", "Blacksmithing").click()
check("second bar's skill", second.text, "Blacksmithing  143 / 150")
check("first bar untouched", bar.text, "Lockpicking  85 / 85")
SlashCmdList.SKILLBAR("")
check("slash lists both", (Item(menu, "Lockpicking") and Item(menu, "Blacksmithing")) ~= nil, true)
Item(menu, "Lockpicking", "Remove this bar").click()
check("one left", #DeadSimpleSkillbarDB.bars, 1)
check("remaining bar moves up", bar.text, "Blacksmithing  143 / 150")
check("spare frame hidden", second.shown, false)

-- Unlearned, reset, relog ----------------------------------------------------
byID[164] = nil
events.scripts.OnEvent(events, "SKILL_LINES_CHANGED"); RunTimers()
check("unlearned", bar.text, "Blacksmithing  not learned")
check("unlearned is empty", bar.percent, 0)
SlashCmdList.SKILLBAR(" Reset ")
check("reset centers", bar.x, 0)
check("reset unlocks", DeadSimpleSkillbarDB.locked, nil)
Item(menu, "Blacksmithing")
SlashCmdList.SKILLBAR("")
Item(menu, "Blacksmithing", "Remove this bar").click()
check("all removed", bar.shown, false)
DeadSimpleSkillbar_OnAddonCompartmentClick()
Item(menu, "Add another bar").click()
check("can add from none", bar.shown, true)
byID, list = {}, {}
bar.scripts.OnMouseUp(bar, "RightButton")
check("no skills yet", Item(menu, "Skill").items[1].text, "No skills learned yet")

made = {}
DeadSimpleSkillbarDB = { bars = { { skill = 633, name = "Lockpicking", x = 5, y = 6, scale = 2, color = "gone" } } }
byID[633] = Skill(633, "Lockpicking", 50, 90, 7)
assert(loadfile("DeadSimpleSkillbar.lua"))("DeadSimpleSkillbar", {})
made[1].scripts.OnEvent(made[1], "PLAYER_LOGIN")
check("saved bar comes back", made[2].text, "Lockpicking  50 / 90")
check("saved place", made[2].x, 2.5)
check("unknown color falls back", made[2].fillType, 3)

print(("%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
