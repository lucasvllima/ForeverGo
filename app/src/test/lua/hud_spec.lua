local guard = dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
-- Run from the repo root: lua app/src/test/lua/hud_spec.lua
-- Blizzard's Edit Mode layouts are never written, created or switched: every C_EditMode write below is a guarded mock that
-- fails the spec when addon code calls it. Positions come from ns.HudRects() and "blz:*" moves in ForeverGoCharDB.layout.
local ADDON = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

Enum = { EditModeLayoutType = { Preset = 0, Account = 1, Character = 2 }, EditModeSystem = {} }

local combat, editOpen, gamepad = false, false, false

local function layout(name) return { layoutName = name, layoutType = 1, systems = { { system = 2, anchorInfo = { point = "CENTER" }, settings = {} } } } end
local state = { layouts = { layout("Desktop"), layout("Mobile Touch"), layout("Mobile Controller"), layout("Steam"), layout("Desktop Controller") }, activeLayout = 4 }

local function serialize(v)
	if type(v) ~= "table" then return tostring(v) end

	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = tostring(k) end
	table.sort(keys)
	local out = {}
	for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. serialize(v[k] == nil and v[tonumber(k)] or v[k]) end
	return "{" .. table.concat(out, ",") .. "}"
end
local before = serialize(state)

InCombatLockdown = function() return combat end
InputUtil = { IsGamepadUIEnabled = function() return gamepad end }
EditModePresetLayoutManager = { GetCopyOfPresetLayouts = function() return {} end }
EditModeManagerFrame = { IsShown = function() return editOpen end, EnterEditMode = function() end, ExitEditMode = function() end }
local blizzEM = EditModeManagerFrame
hooksecurefunc = function(t, name, fn) local o = t[name]; t[name] = function(...) o(...) fn(...) end end
MinimapCluster = { GetWidth = function() return 200 end }

local handlers = {}
local ns = {
	Dirty = function() end,
	Session = function() return true end,
	app = {},
	db = { hud = {} },
	WHEEL_REACH_DP = 231.1,
	char = { layout = {} },
	flags = { hud = true, hudUnitFrames = true, hudMinimap = true, hudTracker = true, hudBuffs = true, hudChat = true, hudMicroMenu = true, touch = true, wheel = true },
	Screen = function() return 1734, 768 end,
	Rect = function(name)
		local r = ({ wheel = { 0.731, 0.417, 1, 1 }, gear = { 0.005, 0.01, 0.04, 0.1 }, mic = { 0.014, 0.167, 0.06, 0.266 } })[name]
		if not r then return nil end
		return r[1] * 1664, r[2] * 768, r[3] * 1664, r[4] * 768
	end,
	Print = function(m) if os.getenv("DBG") then print(m) end end,
}
function ns.On(key) return not not ns.flags[key] end
function ns.Dp(v) local _, h = ns.Screen() return v * h / 384 end
function ns.WheelLeft() return ns.Screen() - ns.Dp(246) end
function ns.Cutout() return ns.Dp(37) end
function ns.Grid()
	local w, h = ns.Screen()
	return { w = w, h = h, L = ns.Cutout() + ns.Dp(10), T = ns.Dp(10), R = ns.Dp(16), B = ns.Dp(10), gap = ns.Dp(8), cluster = ns.Dp(16) }
end
function ns.Listen(event, fn) handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn) end
local waiting = {}
function ns.AfterCombat(key, fn) if combat then waiting[key] = fn else fn() end end
local function fire(event, ...) for _, fn in ipairs(handlers[event] or {}) do fn(...) end end
ns.CanTouch = function() return not combat end
-- Core.lua's helpers, as shipped.
function ns.Raw(frame, method, ...) return (frame[method .. "Base"] or frame[method])(frame, ...) end
function ns.MoveBlizz(frame, point, x, y, scale)
	if not (frame and frame.SetPoint) or not ns.CanTouch(frame) then return false end
	if frame.isManagedFrame and frame.IsInDefaultPosition and frame:IsInDefaultPosition() then return false end

	if scale then ns.Raw(frame, "SetScale", scale) end
	local s = frame.GetScale and frame:GetScale() or 1
	if not s or s == 0 then s = 1 end
	ns.Raw(frame, "ClearAllPoints")
	ns.Raw(frame, "SetPoint", point, UIParent, point, x / s, y / s)
	return true
end
local elements = {}
function ns.Element(def) elements[#elements + 1] = def return def end
ns.EditMode = {
	RectOf = function(point, x, y, w, h, W, H)
		local l = point:find("LEFT") and x or point:find("RIGHT") and W - x - w or W / 2 + x - w / 2
		local t = point:find("TOP") and y or point:find("BOTTOM") and H - y - h or H / 2 - y - h / 2
		return l, t
	end,
}

-- An Edit Mode system frame: the plain methods are Blizzard's Lua overrides and must never run from addon code.
local function systemFrame(w, h)
	local f = { scale = 1, points = { { "CENTER", nil, "CENTER", 5, 5 } }, w = w or 100, h = h or 40, parent = "home" }
	for _, m in ipairs({ "SetPoint", "ClearAllPoints", "SetScale", "Hide" }) do f[m] = function() error("override " .. m .. " called") end end
	function f:SetPointBase(...) self.points[#self.points + 1] = { ... } end
	function f:ClearAllPointsBase() self.points = {} end
	function f:SetScaleBase(s) self.scale = s end
	function f:GetScale() return self.scale end
	function f:GetPoint(i) return unpack(self.points[i or 1]) end
	function f:GetNumPoints() return #self.points end
	function f:GetWidth() return self.w end
	function f:GetHeight() return self.h end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:GetParent() return self.parent end
	function f:SetParent(p) self.parent = p end
	function f:GetFrameStrata() return "MEDIUM" end
	function f:GetFrameLevel() return 5 end
	return f
end
BuffFrame, DebuffFrame, PlayerCastingBarFrame = systemFrame(300, 120), systemFrame(200, 80), systemFrame(208, 11)
LootFrame, MainMenuBarVehicleLeaveButton = systemFrame(220, 300), systemFrame(32, 32)
MainMenuBarVehicleLeaveButton.parent, MainMenuBarVehicleLeaveButton.shown = "MainActionBar", false
function MainMenuBarVehicleLeaveButton:IsShown() return self.shown end
function MainMenuBarVehicleLeaveButton:SetParent(p) assert(not self.shown, "reparented while shown") self.parent = p end

C_EditMode = {
	GetLayouts = function() return { layouts = state.layouts, activeLayout = state.activeLayout } end,
	IsValidLayoutName = function() return true end,
	ConvertLayoutInfoToString = function() return "x" end,
	SaveLayouts = function() error("SaveLayouts") end,
	SetActiveLayout = function() error("SetActiveLayout") end,
	DeleteLayout = function() error("DeleteLayout") end,
	OnLayoutAdded = function() error("OnLayoutAdded") end,
	OnLayoutDeleted = function() error("OnLayoutDeleted") end,
}

ForeverGoUI = ns

ForeverGoUI = ns
assert(loadfile(TOUCH .. "Hud.lua"))("ForeverGo", ns)

-- Our XP bar's frames, built once like at login (the later CreateFrame mocks only cover the frames they test).
local function xpPart(name)
	local f = { name = name, points = {}, shown = true }
	function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
	function f:ClearAllPoints() self.points = {} end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:SetWidth(w) self.w = w end
	function f:SetShown(on) self.shown = not not on end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	function f:SetAtlas(a) self.atlas = a end
	function f:SetAllPoints() end
	function f:SetFrameStrata() end
	function f:CreateTexture() return xpPart() end
	function f:SetScript(_, fn) self.onEvent = fn end
	function f:RegisterEvent() end
	function f:SetStatusBarTexture(a) self.atlas = a end
	function f:SetMinMaxValues(_, hi) self.max = hi end
	function f:SetValue(v) self.value = v end
	if name then _G[name] = f end
	return f
end
CreateFrame = function(_, name) return xpPart(name) end
ns.HudXPBuild()
CreateFrame = nil

-- Every flow that used to seed, switch or reset a layout: nothing reaches C_EditMode, and the layouts are unchanged.
local function ensure() fire("PLAYER_ENTERING_WORLD") end
for _, event in ipairs({ "EDIT_MODE_LAYOUTS_UPDATED", "PLAYER_ENTERING_WORLD", "FWT_READY", "FWT_ENABLED", "FWT_SCREEN", "PLAYER_SPECIALIZATION_CHANGED" }) do fire(event) end
for _, key in ipairs({ "hud", "hudUnitFrames", "hudMinimap", "hudTracker", "hudBuffs", "hudChat", "hudMicroMenu", "hudHideBars", "touch" }) do
	ns.flags[key] = not ns.flags[key]; fire("FWT_SETTING", key)
	ns.flags[key] = not ns.flags[key]; fire("FWT_SETTING", key)
end
for _, pad in ipairs({ true, false, true, false }) do gamepad = pad; fire("CVAR_UPDATE", "InputDeviceInterfaceStyle") end
local screen = ns.Screen
ns.Screen = function() return 1472, 652 end
fire("FWT_SCREEN")
ns.Screen = screen
combat = true; ensure(); combat = false
for _, fn in pairs(waiting) do fn() end
EditModeManagerFrame.ExitEditMode()
ns.HudReset()
assert(ns.HudGroupScale(120) and ns.HudGroupScale() == 120)
assert(ns.HudGroupScale(999) and ns.HudGroupScale() == 150, "group scale clamps")
assert(ns.HudGroupScale("x") == false, "non-number refused")
ns.HudReset()
assert(ns.HudGroupScale() == 100, "hub reset clears the group scale")
assert(serialize(state) == before, "Edit Mode layouts untouched")
assert(#guard.violations == 0, "no guarded write")

-- Blizzard frames are elements of our Edit Mode, flagged so the dock and sheet fade skip them.
local ids = {}
for _, def in ipairs(elements) do ids[def.id] = def end
for _, id in ipairs({ "blz:buffs", "blz:debuffs", "blz:castbar", "blz:minimap", "blz:loot", "blz:vehicle" }) do assert(ids[id] and ids[id].blizz, id .. " registered") end

-- Own frames are moved only through the C methods, from the grid rect.
local rects, g = ns.HudRects(), ns.Grid()
local function near(a, b, what) assert(math.abs(a - b) < 1e-3, what or (a .. " ~= " .. b)) end
assert(BuffFrame.points[1][1] == "TOPRIGHT", "buffs anchored by the right edge")
near(BuffFrame.points[1][4] * BuffFrame.scale, rects.buff.r - g.w, "buff x")
near(BuffFrame.points[1][5] * BuffFrame.scale, -rects.buff.t, "buff y")
near(DebuffFrame.points[1][5] * DebuffFrame.scale, -rects.debuff.t, "debuff y")
near(BuffFrame.scale, rects.buff.frameScale, "buffs at the box's frame scale")
near(DebuffFrame.scale, 1.7, "debuffs at 170%")
assert(PlayerCastingBarFrame.points[1][1] == "BOTTOM", "cast bar by its bottom")
near(PlayerCastingBarFrame.points[1][5], ns.Dp(82), "cast bar above the wheel's bottom edge")
PlayerCastingBarFrame.attachedToPlayerFrame = true
PlayerCastingBarFrame.points = { { "TOP", "PlayerFrame", "BOTTOM", 0, 0 } }
fire("FWT_SCREEN")
assert(PlayerCastingBarFrame.points[1][2] == "PlayerFrame", "a cast bar locked to the player frame is left alone")
PlayerCastingBarFrame.attachedToPlayerFrame = nil

-- A Blizzard layout saved in Blizzard's Edit Mode (no ForeverGo record): BuffFrame at the top left, icons growing right and
-- wrapping at 20. Our box follows the frame's own layout: 20 a row in the band between the target and the minimap, the frame
-- anchored by its left edge and started as many cells left of the box's right edge as icons show, so the row still ends next
-- to the minimap. The poll re-places it when the count changes, never in combat.
BuffFrame.points, BuffFrame.scale = { { "TOPLEFT", UIParent, "TOPLEFT", 0, 0 } }, 1
BuffFrame.AuraContainer = { addIconsToRight = true, iconStride = 20, iconScale = 1, iconPadding = 4 }
local function icon(on) return { on = on, buttonInfo = {}, IsShown = function(self) return self.on end } end
local anchor = { Icon = {}, IsShown = function() return true end }
BuffFrame.auraFrames = { icon(true), icon(true), icon(false), anchor }
assert(ns.char.layout["blz:buffs"] == nil, "no ForeverGo record")
fire("FWT_SCREEN")
local grown = ns.HudRects()
local b = grown.buff
assert(b.growRight and b.limit == 20, "the box reads the layout: grows right, 20 a row")
assert(BuffFrame.points[1][1] == "TOPLEFT" and BuffFrame.points[1][3] == "TOPLEFT", "anchored by the side icons grow from")
near(BuffFrame.points[1][4] * BuffFrame.scale, b.r - 2 * b.w / b.limit, "two icons shown (a shown private-aura anchor is no cell): the row ends at the box's right")
near(BuffFrame.points[1][5] * BuffFrame.scale, -b.t, "box top")
BuffFrame.auraFrames[3].on, combat = true, true
ns.HudTick()
near(BuffFrame.points[1][4] * BuffFrame.scale, b.r - 2 * b.w / b.limit, "a buff gained in combat waits")
combat = false
ns.HudTick()
near(BuffFrame.points[1][4] * BuffFrame.scale, b.r - 3 * b.w / b.limit, "out of combat the poll shifts the row left by a cell")
local miniL = grown.minimap.artL or grown.minimap.l
assert(b.l >= grown.target.r + g.gap - 0.01 and b.r <= miniL + 0.01, "inside the band right of the target, left of the minimap")
local report = table.concat(ns.HudReport(), "\n")
assert(report:find("BuffFrame box") and report:find("growRight true") and report:find("poll o") and report:find("xp bar"), "/fgo hud reports the aura layout, the poll and the XP bar")
-- Measured grow-right: after the formula placement the icons' right edge is 250 left of the box, so the frame shifts by +250.
UIParent = UIParent or {}
function UIParent:GetEffectiveScale() return 1 end
local function measuredIcon(right, on)
	return { on = on ~= false, right = right, buttonInfo = {}, IsShown = function(self) return self.on end, GetRight = function(self) return self.right end, GetEffectiveScale = function() return 1 end }
end
local shownRight = b.r - 250
BuffFrame.auraFrames = { measuredIcon(shownRight), measuredIcon(shownRight), measuredIcon(b.r - 10, false) }
fire("FWT_SCREEN")
local formula = b.r - 2 * b.w / b.limit
near(BuffFrame.points[1][4] * BuffFrame.scale, formula, "placed by the cell count: the icons are not laid out yet")
ns.HudTick()
near(BuffFrame.points[1][4] * BuffFrame.scale, formula + 250, "the poll shifts the frame by +250 so the icons' right edge is the box")
for _, button in ipairs(BuffFrame.auraFrames) do button.right = button.right + 250 end
local before = BuffFrame.points[1]
ns.HudTick()
assert(BuffFrame.points[1] == before, "a flush row is not moved again")
assert(type(ForeverGoDB) ~= "table" or ns.HudReport() and ForeverGoDB.lastHud, "/fgo hud is saved for the phone")
for _, button in ipairs(BuffFrame.auraFrames) do button.on = false end
fire("FWT_SCREEN")
near(BuffFrame.points[1][4] * BuffFrame.scale, b.r, "no icons shown: the old formula")
assert(BuffFrame.points[1][1] == "TOPLEFT", "grow-right stays anchored by the left edge")
function BuffFrame:GetLeft() return 100 end
function BuffFrame:GetTop() return 50 end
function BuffFrame:GetEffectiveScale() return 2 end
local okHud, hudLines = pcall(ns.HudReport)
assert(okHud, "/fgo hud with a placed frame: " .. tostring(hudLines))
assert(table.concat(hudLines, "\n"):find("screen l200.0 top100.0", 1, true), "/fgo hud prints the placed frame in UIParent units")
-- Back to the account's layout (growing left, 11 a row): the right edge again.
BuffFrame.AuraContainer, BuffFrame.auraFrames = nil, nil
fire("FWT_SCREEN")
assert(BuffFrame.points[1][1] == "TOPRIGHT", "growing left: anchored by the right edge")
near(BuffFrame.points[1][4] * BuffFrame.scale, rects.buff.r - g.w, "buff x again")
-- The default rows end a few dp left of the minimap's art, so they follow it rather than leaving a slot's width empty.
local edge = ns.HudRects()
local artL = edge.minimap.artL or edge.minimap.l
near(edge.buff.r, artL - ns.Dp(4), "buff row's right edge next to the minimap")
near(edge.debuff.r, artL - ns.Dp(4), "debuff row's right edge next to the minimap")
assert(table.concat(ns.HudReport(), "\n"):find("minimap gap " .. string.format("%.1f", ns.Dp(4)), 1, true), "/fgo hud shows the gap to the minimap")

-- A managed frame in its default position belongs to its container.
local managed = systemFrame()
managed.isManagedFrame, managed.IsInDefaultPosition = true, function() return true end
assert(ns.MoveBlizz(managed, "TOP", 0, 0) == false and managed.points[1][1] == "CENTER", "managed default frame not moved")

-- A move in our Edit Mode replaces the rect's anchoring corner; its scale multiplies the frame's own.
ns.char.layout["blz:buffs"] = { point = "TOPLEFT", x = 100, y = 20, scale = 0.5 }
fire("FWT_LAYOUT", "blz:buffs")
fire("FWT_SCREEN")
local moved = ns.HudRects().buff
near(moved.r, ns.Dp(100) + rects.buff.w, "moved buffs: the right edge stays where the drop put it")
near(moved.w, rects.buff.w * 0.5, "moved buffs: rect scaled")
near(moved.t, ns.Dp(20), "moved buffs: top from the drop")
near(BuffFrame.scale, rects.buff.frameScale * 0.5, "frame scale times the move's scale")
ns.char.layout["blz:buffs"] = { scale = 2 }
local scaled = ns.HudRects().buff
near(scaled.r, rects.buff.r, "a scale-only change keeps the right edge")
ns.char.layout["blz:buffs"] = { visible = false }
local clips = {}
CreateFrame = function()
	local f = { shown = true }
	for _, m in ipairs({ "SetClipsChildren", "SetFrameStrata", "SetFrameLevel", "EnableMouse", "SetScript", "ClearAllPoints", "SetSize" }) do f[m] = function() end end
	function f:SetPoint(...) self.point = { ... } end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	clips[#clips + 1] = f
	return f
end
fire("FWT_SCREEN")
assert(BuffFrame.parent ~= "home", "hidden in our Edit Mode: parked")
local debuffClip = DebuffFrame.parent
assert(type(debuffClip) == "table" and debuffClip.shown and debuffClip.point[5] == -ns.HudRects().debuff.t, "debuffs in their row clip")
ns.flags.hudBuffs = false
fire("FWT_SETTING", "hudBuffs")
assert(DebuffFrame.parent == "home" and not debuffClip.shown, "hudBuffs off: parent back, clip hidden")
ns.flags.hudBuffs = true
CreateFrame = nil
ns.char.layout["blz:buffs"] = nil
fire("FWT_SCREEN")
assert(BuffFrame.parent == "home", "shown again: parent back")
near(BuffFrame.scale, rects.buff.frameScale, "reset: the box's frame scale")

-- HUD off: own frames go back to the active layout's anchor.
ns.flags.hud = false
fire("FWT_SETTING", "hud")
assert(BuffFrame.points[1][1] == "CENTER" and BuffFrame.points[1][4] == 5, "buff anchor restored")
ns.flags.hud = true
fire("FWT_SETTING", "hud")

-- Chat preview (the HUD's chat placement is off here; Chat.lua alone)
ns.flags.hudChat = false
local height, font = 135, 14
local scripts = {}
ChatFrame1 = {
	GetFont = function() return "f", font end,
	GetHeight = function() return height end,
	SetHeight = function(_, h) height = h end,
	ScrollToBottom = function() end,
	point = { "BOTTOMLEFT", "UIParent", "BOTTOMLEFT", 568, 8 },
	GetPoint = function(self) return unpack(self.point) end,
	ClearAllPoints = function() end,
	SetPoint = function(self, ...) self.point = { ... } end,
}
ChatFrameUtil = { ActivateChat = function() end, DeactivateChat = function() end }
ns.flags.chatPreview = true
ns.Get = function() return 3 end
ForeverGoUI = ns
assert(loadfile(TOUCH .. "Chat.lua"))("ForeverGo", ns)
fire("FWT_READY")
assert(height == 3 * 14 + 8, "folded")
ChatFrameUtil.ActivateChat()
assert(height == 135, "open while typing")
assert(ChatFrame1.point[1] == "TOP", "lifted above the keyboard while typing")
assert(ns.ChatLifted(), "the HUD leaves a lifted chat alone")
ChatFrameUtil.DeactivateChat()
assert(height == 50, "folded again")
assert(ChatFrame1.point[1] == "BOTTOMLEFT" and ChatFrame1.point[4] == 568, "back home after typing")
ns.flags.chatPreview = false
fire("FWT_SETTING", "chatPreview")
assert(height == 135, "restored when off")
ChatFrame1 = nil
ns.flags.hudChat = true

print("hud_spec ok")

local function hits(a, b)
	return a.l < b.r - 1e-4 and b.l < a.r - 1e-4 and a.t < b.b - 1e-4 and b.t < a.b - 1e-4
end
local function checkGrid(w, h)
	local old = ns.Screen
	IsInGroup = function() return true end
	ns.Screen = function() return w, h end
	local rects, g = ns.HudRects(), ns.Grid()
	near(rects.player.l, ns.Dp(10), "player in the corner: above the cutout, 10 dp in")
	assert(rects.player.b <= ns.Dp(175) + 1e-6, "player ends above the cutout band")
	near(rects.player.t, g.T - ns.Dp(8), "player 8 dp above T")
	near(rects.player.w, ns.Dp(170), "player 170 dp")
	near(rects.target.l - rects.player.r, ns.Dp(8), "target 8 dp right of the player")
	near(rects.target.t, rects.player.t, "target on the player's top")
	assert(rects.focus.l + 1e-6 >= rects.target.l and rects.focus.l + 1e-6 >= rects.tracker.r + g.gap, "focus under the target, clear of the tracker column")
	near(rects.focus.t, rects.tabs.b + g.gap, "focus under the tabs' row")
	assert(rects.focus.b < rects.stickTop, "focus above the stick zone")
	near(rects.party.l, g.L, "party in the left column")
	near(rects.party.t, rects.tracker.t, "party shares the tracker box")
	assert(rects.party.b <= rects.tracker.b + 1e-6, "party fits above the stick zone")
	near(rects.tabs.l, g.L, "tabs on L")
	near(rects.tabs.t, rects.player.b + g.gap, "tabs under the player")
	near(rects.tracker.t, rects.tabs.b + g.gap, "tracker under the tabs")
	near(rects.tracker.l, rects.player.l + 24 * rects.player.w / 232, "quest column starts under the portrait's left edge")
	near(rects.tracker.w, ns.Dp(160), "tracker 160 dp")
	near(rects.tracker.b, rects.stickTop - g.gap, "tracker above the stick zone")
	near(rects.buff.r, (rects.minimap.artL or rects.minimap.l) - ns.Dp(4), "buffs end 4 dp left of the minimap")
	near(rects.buff.t, g.T, "buffs on T")
	near(rects.debuff.r, rects.buff.r, "debuffs right-aligned with the buffs")
	near(rects.debuff.t, rects.buff.b + g.gap, "debuffs under every buff row")
	assert(rects.buff.limit == 11 and rects.debuff.limit == 8, "gamepad per-row counts")
	local fs = rects.buff.frameScale
	assert(fs <= 1.7 + 1e-9, "buffs at most 170%")
	near(rects.buff.row, 44 * fs, "aura row: icon 40 plus padding 4, at the frame scale")
	near(rects.buff.w, 11 * 34 * fs, "buff row width at the frame scale")
	assert(fs > 1.7 - 1e-9 or math.abs(rects.buff.l - (rects.target.r + g.gap)) < 1e-6, "below 170% only where a full row would reach the target")
	near(rects.debuff.frameScale, 1.7, "debuffs at 170%")
	assert(rects.buff.rows == 2 and rects.debuff.rows == 1, "row caps: 2 buff rows, 1 debuff row")
	if os.getenv("DBG") then print(("%dx%d buffs %.0f%%"):format(w, h, fs * 100)) end
	near(rects.buff.h, rects.buff.rows * rects.buff.row, "buff height includes wrapped rows")
	assert(rects.debuff.b < rects.stickTop, "debuffs above the stick zone")
	local wl, wt, wr, wb = ns.Rect("wheel")
	assert(not hits(rects.debuff, { l = wl, t = wt, r = wr, b = wb }), "debuffs clear of the Spellwheel")
	near(rects.minimap.r, g.w - g.R, "minimap on R")
	near(rects.minimap.t, g.T, "minimap on T")
	near(rects.minimap.w, ns.Dp(96), "minimap 96 dp")
	near(rects.chat.b, g.h - g.B, "chat on the bottom baseline")
	near(rects.chat.l, ns.Dp(192 + 26) + g.cluster, "chat right of the mic")
	near(rects.chat.r, g.w - ns.Dp(231.1) - math.max(g.cluster, ns.Dp(16)), "chat 16 dp left of the wheel")
	local W = ns.Screen()
	near(rects.xp.l, 0, "xp line starts at the left screen edge")
	near(rects.xp.r, W, "xp line runs the full screen width")
	near(rects.xp.t, 0, "xp line on the top edge")
	near(rects.xp.h, ns.Dp(3), "xp line a few pixels tall")
	assert(rects.tabs.l + 1e-6 >= ns.Cutout() and rects.party.l + 1e-6 >= ns.Cutout(), "the cutout band keeps its inset")
	local cluster = { "player", "buff", "debuff", "tabs", "tracker", "target", "focus", "chat", "minimap" }
	assert(not hits(rects.party, rects.tabs) and not hits(rects.party, rects.buff) and not hits(rects.party, rects.chat), "party clear of its neighbours")
	for i = 1, #cluster do
		for j = i + 1, #cluster do
			assert(not hits(rects[cluster[i]], rects[cluster[j]]), cluster[i] .. " overlaps " .. cluster[j] .. " at " .. w .. "x" .. h)
		end
	end
	local band = { l = w * 0.55, t = h * 0.48, r = w * 0.72, b = h * 0.68 }
	for i = 1, #cluster do
		assert(not hits(band, rects[cluster[i]]), cluster[i] .. " enters the centre at " .. w .. "x" .. h)
	end
	IsInGroup = nil
	local solo = ns.HudRects()
	near(solo.tracker.t, solo.player.b + g.gap, "solo: tracker right under the player")
	ns.Screen = old
end
checkGrid(1734, 768)
checkGrid(1472, 652)
-- A foldable opened: almost square, no room between the target and the minimap. SetScale refuses 0 and less.
do
	local old = ns.Screen
	ns.Screen = function() return 852, 768 end
	local open = ns.HudRects()
	assert(open.buff.frameScale > 0 and open.debuff.frameScale > 0, "aura scale stays above 0 on a near-square screen")
	ns.Screen = old
end

-- bar 1 reparent: hidden while wanted, parent restored after
local parentOf = UIParent_
local frames = {}
local menuTick
CreateFrame = function()
	local f = { shown = true }
	function f:Hide() self.shown = false end
	function f:Show() self.shown = true end
	for _, m in ipairs({ "ClearAllPoints", "SetPoint", "SetAllPoints", "SetSize", "EnableMouse", "SetFrameStrata", "SetFrameLevel" }) do f[m] = function() end end
	function f:SetScript(which, fn) if which == "OnUpdate" then menuTick = fn end end
	return f
end
-- The Blizzard micro menu and bags bar stay parked on a hidden frame while the HUD is on, open menu or not.
-- HUD off restores parent, points and scale.
local function widget(parent, scale, point)
	local f = { parent = parent, scale = scale, points = { point }, w = 1000, h = 40 }
	function f:GetParent() return self.parent end
	function f:SetParent(p) self.parent = p end
	function f:GetScale() return self.scale end
	function f:SetScale(s) self.scale = s end
	function f:GetWidth() return self.w end
	function f:GetHeight() return self.h end
	function f:GetNumPoints() return #self.points end
	function f:GetPoint(i) return unpack(self.points[i]) end
	function f:ClearAllPoints() self.points = {} end
	function f:SetPoint(...) self.points = { { ... } } end
	return f
end
local origin = {}
local micro = widget(origin, 1.25, { "TOP", origin, "TOP", 0, -8 })
local bagsParent = {}
local bagsBar = widget(bagsParent, 1.1, { "BOTTOM", bagsParent, "BOTTOM", 0, 4 })
_G.MicroMenuContainer, _G.BagsBar = micro, bagsBar
ns.flags.hud, ns.flags.hudMicroMenu = true, true
fire("FWT_READY")
assert(micro.parent ~= origin and micro.parent.shown == false and bagsBar.parent.shown == false, "both parked while the HUD is on")
fire("FWT_MENU", true)
assert(ns.menuOpen == true and micro.parent.shown == false, "an open menu sheet does not bring the micro menu back")
fire("FWT_MENU", false)
assert(micro.parent.shown == false and bagsBar.parent.shown == false, "still parked when the menu closes")

-- Blizzard re-shows the bar: the poll parks it again on the first idle tick.
micro.parent = origin
menuTick(nil, 0.2)
assert(micro.parent ~= origin and micro.parent.shown == false, "drifted micro menu is parked again")

ns.flags.hud = false
fire("FWT_SETTING", "hud")
assert(micro.parent == origin and math.abs(micro.scale - 1.25) < 1e-9 and micro.points[1][1] == "TOP", "micro menu restored")
assert(bagsBar.parent == bagsParent and math.abs(bagsBar.scale - 1.1) < 1e-9, "bags bar restored")

-- A park during Edit Mode is kept and applied on the first tick outside it.
ns.flags.hud = true
editOpen = true
fire("FWT_READY")
local stayed = micro.parent == origin
editOpen = false
menuTick(nil, 0.2)
assert(stayed and micro.parent ~= origin and micro.parent.shown == false, "edit mode park applies on the next idle tick")
ns.flags.hud = false
fire("FWT_READY")
assert(micro.parent == origin, "restored again")

-- Tracker clip: drag scrolls only after 6 units, a tap does not, combat writes nothing, parent comes back when the HUD is off.
ns.flags.hud, ns.flags.hudTracker = true, true
local scripts, scrolls = {}, 0
local function chromeFrame(name)
	local f = { name = name, parent = {}, scale = 1, points = { { "TOPLEFT", nil, "TOPLEFT", 0, 0 } }, w = 260, h = 400, shown = true, scroll = 0 }
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:GetWidth() return self.w end
	function f:GetHeight() return self.h end
	function f:SetWidth(w) self.w = w end
	function f:SetHeight(h) self.h = h end
	function f:SetPoint(...) self.points = { { ... } } end
	function f:GetPoint(i) return unpack(self.points[i or 1]) end
	function f:GetNumPoints() return #self.points end
	function f:ClearAllPoints() self.points = {} end
	function f:SetScale(s) self.scale = s end
	function f:GetScale() return self.scale end
	function f:SetParent(p) self.parent = p end
	function f:GetParent() return self.parent end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	function f:IsShown() return self.shown end
	function f:EnableMouse(on) self.mouse = on end
	function f:EnableMouseWheel() end
	function f:SetPropagateMouseClicks(on) self.propagate = on end
	function f:SetScrollChild(c) self.child = c end
	function f:GetScrollChild() return self.child end
	function f:SetVerticalScroll(y) scrolls = scrolls + 1 self.scroll = y end
	function f:GetVerticalScroll() return self.scroll end
	function f:SetScript(which, fn) scripts[which] = fn end
	function f:IsMouseOver() return self.over end
	function f:SetClipsChildren() end
	function f:CreateTexture()
		local t = {}
		function t:SetTexture() end
		function t:SetPoint() end
		function t:SetHeight() end
		function t:SetVertexColor() end
		function t:SetShown(on) self.shown = on end
		function t:SetAllPoints() end
		function t:SetColorTexture(...) self.color = { ... } end
		return t
	end
	function f:CreateFontString()
		local t = {}
		function t:SetPoint() end
		function t:SetText(v) self.text = v end
		function t:SetTextColor(...) self.color = { ... } end
		return t
	end
	function f:SetFrameStrata(v) self.strata = v end
	function f:SetFrameLevel(v) self.level = v end
	function f:SetAlpha(v) self.alpha = v end
	function f:GetAlpha() return self.alpha or 1 end
	function f:SetShown(on) self.shown = not not on end
	if name then _G[name] = f end
	return f
end
CreateFrame = function(_, name) return chromeFrame(name) end
local home = {}
ObjectiveTrackerFrame = chromeFrame(nil)
ObjectiveTrackerFrame.parent = home
ObjectiveTrackerFrame.w, ObjectiveTrackerFrame.h = 260, 800
ObjectiveTrackerFrame:SetPoint("TOPLEFT", home, "TOPLEFT", 3, -4)
local manager = chromeFrame(nil)
manager.parent = home
manager.w, manager.h = 400, 40
manager:SetPoint("TOPLEFT", home, "TOPLEFT", 7, -9)
function manager:CheckForLayoutChange() end
MainStatusTrackingBarContainer = chromeFrame(nil)
MainStatusTrackingBarContainer.parent = manager
MainStatusTrackingBarContainer.w, MainStatusTrackingBarContainer.h = 1192, 17
function MainStatusTrackingBarContainer:GetStatusTrackingManager() return self:GetParent() end
-- The layout anchors the container at the bottom of the screen, not to the manager.
MainStatusTrackingBarContainer:SetPoint("BOTTOM", "UIParent", "BOTTOM", 0, 11)
-- A bar under it that takes the mouse, and one that never did.
local nativeBar, nativeOverlay = chromeFrame(nil), chromeFrame(nil)
nativeBar.mouse = true
function nativeBar:IsMouseEnabled() return self.mouse end
function nativeOverlay:IsMouseEnabled() return self.mouse end
function nativeBar:GetChildren() return nativeOverlay end
function MainStatusTrackingBarContainer:GetChildren() return nativeBar end
local xpCur, xpMax, xpRest = 300, 1000, nil
UnitXP = function() return xpCur end
UnitXPMax = function() return xpMax end
GetXPExhaustion = function() return xpRest end
TargetFrame = chromeFrame(nil)
TargetFrame.parent = home
TargetFrame.w, TargetFrame.h = 232, 100
TargetFrame.scale = 1
TargetFrame:SetPoint("TOPLEFT", nil, "TOPLEFT", 5, -5)
Minimap = chromeFrame(nil)
Minimap.w = 200
MinimapCluster = chromeFrame(nil)
MinimapCluster.parent = home
MinimapCluster.scale = 1
MinimapCluster.w, MinimapCluster.h = 200, 200
local cy, down = 100, false
GetCursorPosition = function() return 0, cy end
IsMouseButtonDown = function() return down end
fire("FWT_SCREEN")
local clip = _G.ForeverywhereTouchTrackerClip
assert(clip and clip.mouse and clip.propagate, "tracker clip takes the drag and lets the tap through")
local okReport, lines = pcall(ns.HudReport)
assert(okReport and table.concat(lines, "\n"):find("xp bar ours shown true value 300.0/1000.0 segments 20, native alpha 0", 1, true), "/fgo hud: our XP bar and the native alpha")
assert(ObjectiveTrackerFrame.parent == clip.child, "tracker lives in the clip")
assert(math.abs(ObjectiveTrackerFrame.scale - ns.Dp(160) / 260) < 1e-6, "tracker width 160 dp")
local function managerHome(what) assert(manager.parent == home and manager.points[1][2] == home and manager.points[1][4] == 7, what) end
-- Blizzard's container is never moved or sized (that started its managed layout pass, which moved it back: the blink); it only
-- goes invisible and mouse-less. Ours draws the line: 19 dividers over 20 even segments.
local function nativeUntouched(what)
	local c = MainStatusTrackingBarContainer
	assert(c.points[1][1] == "BOTTOM" and c.points[1][5] == 11 and c.w == 1192 and c.h == 17 and c.scale == 1 and c.parent == manager, what .. ": native container untouched")
end
local function xpPlaced(what)
	local band, bar = ns.HudRects().xp, _G.ForeverGoXPBar
	assert(bar and bar.shown, what .. ": our bar shows")
	local p = bar.points[1]
	assert(p[1] == "TOPLEFT" and p[2] == UIParent and p[3] == "TOPLEFT" and math.abs(p[4] - band.l) < 1e-6 and math.abs(p[5] + band.t) < 1e-6, what .. ": on the band's corner")
	assert(math.abs(bar.w - band.w) < 1e-6 and math.abs(bar.h - band.h) < 1e-6, what .. ": the band's size")
	assert(#bar.dividers == 19, what .. ": 19 dividers")
	for i, d in ipairs(bar.dividers) do
		local dp = d.points[1]
		assert(#d.points == 1 and dp[1] == "LEFT" and dp[2] == bar and math.abs(dp[4] - (i * band.w / 20 - band.h * 0.15)) < 1e-6, what .. ": 20 even segments")
		assert(math.abs(d.h - band.h) < 1e-6 and d.atlas == "ui-hud-experiencebar-divider", what .. ": native divider, line height")
	end
	assert(bar.fill.value == xpCur and bar.fill.max == xpMax, what .. ": filled to xp/max")
	assert(MainStatusTrackingBarContainer.alpha == 0 and nativeBar.mouse == false and nativeOverlay.mouse == false, what .. ": native bar invisible, no mouse")
	nativeUntouched(what)
end
managerHome("the manager stays where Blizzard put it")
xpPlaced("HUD on")
local rect = ns.HudRects().target
assert(math.abs(TargetFrame.points[1][4] * TargetFrame.scale - rect.l) < 1e-3, "target screen x is the grid rect after scale")
assert(math.abs(TargetFrame.points[1][5] * TargetFrame.scale - -rect.t) < 1e-3, "target screen y is the grid rect after scale")
local g = ns.Grid()
assert(math.abs(MinimapCluster.points[1][4] * MinimapCluster.scale - -g.R) < 1e-3, "minimap screen x stays on the right inset")
local before = scrolls
down, clip.over, cy = true, true, 100
scripts.OnUpdate(clip)
cy = 95
scripts.OnUpdate(clip)
assert(scrolls == before, "a short drag is a tap")
cy = 80
scripts.OnUpdate(clip)
assert(scrolls > before, "a drag past 6 units scrolls")
local moved = scrolls
combat, cy = true, 40
scripts.OnUpdate(clip)
scripts.OnMouseWheel(clip, 1)
assert(scrolls == moved, "no scroll write in combat")
combat, down = false, false
scripts.OnUpdate(clip)
ns.flags.hudUnitFrames = false
fire("FWT_SETTING", "hudUnitFrames")
assert(math.abs(TargetFrame.scale - 1) < 1e-9 and TargetFrame.points[1][4] == 5, "unit frames restore when hudUnitFrames is off")
xpPlaced("unit frames off")
ns.flags.hudUnitFrames = true
fire("FWT_SETTING", "hudUnitFrames")
assert(math.abs(TargetFrame.points[1][4] * TargetFrame.scale - ns.HudRects().target.l) < 1e-3, "unit frames scale then re-anchor when the option is on")

-- PetFrame in its default spot is in PlayerFrame's bottom container: only its scale changes. Moved in the active layout
-- (the account's "Desktop" has it at BOTTOM -160, 256) Blizzard puts it on UIParent: it goes under the player frame too.
PlayerFrame, PetFrame = systemFrame(232, 100), systemFrame(120, 49)
local petHome = true
PetFrame.isManagedFrame, PetFrame.IsInDefaultPosition = true, function() return petHome end
fire("FWT_SCREEN")
local petRect = ns.HudRects().pet
near(PetFrame.scale, petRect.scale, "default pet: the container scale")
assert(PetFrame.points[1][1] == "CENTER", "default pet: its container places it")
petHome = false
PetFrame.points, PetFrame.scale = { { "BOTTOM", UIParent, "BOTTOM", -160, 256 } }, 1
fire("FWT_SCREEN")
near(PetFrame.scale, petRect.w / PetFrame.w, "moved pet: the rect's width")
assert(#PetFrame.points == 1 and PetFrame.points[1][1] == "TOPLEFT", "moved pet: anchored by its top left")
near(PetFrame.points[1][4] * PetFrame.scale, petRect.l, "moved pet: under the player frame, x")
near(PetFrame.points[1][5] * PetFrame.scale, -petRect.t, "moved pet: under the player frame, y")
ns.flags.hudUnitFrames = false
fire("FWT_SETTING", "hudUnitFrames")
ns.flags.hudUnitFrames = true
fire("FWT_SETTING", "hudUnitFrames")
PlayerFrame, PetFrame = nil, nil
ns.flags.hudMinimap = false
fire("FWT_SETTING", "hudMinimap")
assert(math.abs(MinimapCluster.scale - 1) < 1e-9, "minimap scale restores when hudMinimap is off")
ns.flags.hudMinimap = true
ns.flags.hud = false
fire("FWT_SCREEN")
assert(ObjectiveTrackerFrame.parent == home and clip.shown == false, "tracker parent restored when the HUD is off")
assert(ObjectiveTrackerFrame.points[1][2] == home and ObjectiveTrackerFrame.points[1][4] == 3, "tracker point leaves the clip when the HUD is off")
managerHome("HUD off: manager untouched")
nativeUntouched("HUD off")
assert(not ForeverGoXPBar.shown and MainStatusTrackingBarContainer.alpha == 1, "HUD off: ours hidden, the native bar shows")
assert(nativeBar.mouse == true and not nativeOverlay.mouse, "HUD off: each native frame's own mouse state back")
ns.flags.hud = true
fire("FWT_SCREEN")
assert(ObjectiveTrackerFrame.parent == clip.child, "tracker clipped again")
xpPlaced("HUD back on")
EditModeManagerFrame = { editModeActive = true }
fire("FWT_SCREEN")
assert(ObjectiveTrackerFrame.parent == home and ObjectiveTrackerFrame.points[1][2] == home and ObjectiveTrackerFrame.points[1][4] == 3, "tracker anchor restored while Edit Mode is open")
assert(not ForeverGoXPBar.shown and MainStatusTrackingBarContainer.alpha == 1, "Blizzard's Edit Mode: the native bar shows")
assert(clip.shown == false, "tracker clip hides while Edit Mode is open")
EditModeManagerFrame.editModeActive = false
fire("FWT_SCREEN")
assert(ObjectiveTrackerFrame.parent == clip.child, "tracker re-applies on Edit Mode exit")
xpPlaced("Edit Mode exit")
-- Blizzard's fade-in puts alpha back on a bar change: the poll hides it again, in combat too. Secret values keep the last paint.
MainStatusTrackingBarContainer.alpha, combat = 1, true
ns.HudTick()
assert(MainStatusTrackingBarContainer.alpha == 0, "the poll hides a faded-in native bar, in combat too")
combat = false
local onXP = ForeverGoXPBar.onEvent
issecretvalue = function(v) return v == "secret" end
xpCur = "secret"
onXP(ForeverGoXPBar, "PLAYER_XP_UPDATE")
assert(ForeverGoXPBar.fill.value == 300, "a secret XP value keeps the last paint")
issecretvalue, xpCur = nil, 450
onXP(ForeverGoXPBar, "PLAYER_XP_UPDATE")
assert(ForeverGoXPBar.fill.value == 450, "an XP gain repaints")
xpCur = 300
onXP(ForeverGoXPBar, "PLAYER_XP_UPDATE")
-- Its own element in our Edit Mode: a move puts the bar's top left where it was dropped, the scale sizes the band; Reset is full width.
ns.char.layout["blz:xp"] = { point = "TOPLEFT", x = 40, y = 30, scale = 0.5 }
fire("FWT_LAYOUT", "blz:xp")
fire("FWT_SCREEN")
local mxp = ns.HudRects().xp
assert(mxp.moved and math.abs(mxp.t - ns.Dp(30)) < 1e-6 and math.abs(mxp.h - ns.Dp(3) * 0.5) < 1e-6, "a moved XP bar keeps the drop and its scale")
xpPlaced("XP moved")
ns.char.layout["blz:xp"] = nil
fire("FWT_SCREEN")
xpPlaced("XP reset")
-- Group | Quests tabs: solo shows the tracker and no tabs; in a group the tabs pick tracker or party (alpha only).
PartyFrame = chromeFrame(nil)
local grouped = false
IsInGroup = function() return grouped end
fire("FWT_SCREEN")
local bar, tabButtons = ns.HudTabs.frame()
assert(bar and tabButtons.group and tabButtons.quests, "tabs built")
local partyHome = PartyFrame:GetParent()
-- Solo the PartyFrame height is a sliver; the scale must not come from it (it blew the frames up off-screen).
PartyFrame.h = 1
fire("FWT_SCREEN")
local pr = ns.HudRects().party
near(PartyFrame.scale, pr.scale or 1, "party scale comes from the rect, not the live height")
near(PartyFrame.points[1][4] * PartyFrame.scale, pr.l, "party screen x is the rect")
near(PartyFrame.points[1][5] * PartyFrame.scale, -pr.t, "party screen y is the rect")
assert(bar.shown == false and clip.shown ~= false, "solo: no tabs, tracker shown")
grouped = true
ns.char = ns.char or {}
ns.char.hudTab = nil
ns.HudTabs.paint()
assert(bar.shown == true and clip.shown == false and PartyFrame:GetParent() == partyHome, "group tab: party shown, tracker hidden (not just transparent)")
ns.char.hudTab = "quests"
ns.HudTabs.paint()
assert(clip.shown == true and PartyFrame:GetParent() ~= partyHome, "quests tab: tracker shown, party parked")
combat = true
ns.char.hudTab = "group"
ns.HudTabs.paint()
assert(clip.shown == true and PartyFrame:GetParent() ~= partyHome, "nothing moves in combat")
combat = false
for _, fn in pairs(waiting) do fn() end
assert(clip.shown == false and PartyFrame:GetParent() == partyHome, "applied after combat")
grouped = false
ns.HudTabs.paint()
assert(clip.shown == true and PartyFrame:GetParent() == partyHome, "leaving the group restores both")
local r = ns.HudRects().tabs
assert(bar.points[1][4] == r.l and bar.points[1][5] == -r.t, "tabs at their grid rect")
-- With the secure driver available, the Group tab hands the clip to "[group] hide; show" (works mid-combat); the Quests tab
-- removes it; hudTracker off hides the clip outright.
local drivers = {}
RegisterStateDriver = function(f, kind, v) drivers[f] = v end
UnregisterStateDriver = function(f) drivers[f] = nil end
grouped = true
ns.char.hudTab = "group"
ns.HudTabs.paint()
assert(drivers[clip] == "[group] hide; show", "group tab: secure group driver on the clip")
clip:Show()
ns.HudTabs.paint()
assert(clip.shown == false, "a Show() from placing the tracker does not cover the party frames")
EditModeManagerFrame.editModeActive = true
fire("FWT_SCREEN")
assert(drivers[clip] == nil and clip.shown == false, "Edit Mode drops the driver and hides the clip")
EditModeManagerFrame.editModeActive = false
fire("FWT_SCREEN")
ns.HudTabs.paint()
ns.char.hudTab = "quests"
ns.HudTabs.paint()
assert(drivers[clip] == nil and clip.shown == true, "quests tab: no driver, clip shown")
ns.flags.hudTracker = false
ns.HudTabs.paint()
assert(drivers[clip] == nil and clip.shown == false, "tracker option off: clip hidden")
ns.flags.hudTracker = true
-- ns.TrackerBox(): the clip unless questBox is on and Quests.lua is loaded.
assert(ns.TrackerBox() == clip, "questBox off: tabs target the tracker clip")
ns.flags.questBox = true
assert(ns.TrackerBox() == clip, "no Quests module: the clip")
ns.Quests = { frame = chromeFrame(nil) }
assert(ns.TrackerBox() == ns.Quests.frame, "questBox on: tabs target the quest box")
-- Visible off on the quest box element hides the box (Place(nil)); on, it gets the tracker rect.
local placedRect, visible = "unset", true
ns.Quests.Place = function(rect) placedRect = rect end
ns.Place = function(id) return id == "quests" and { visible = visible } or nil end
fire("FWT_SCREEN")
assert(type(placedRect) == "table" and placedRect.h > 0, "visible: the box gets the tracker rect")
visible = false
fire("FWT_SCREEN")
assert(placedRect == nil, "Visible off: the box hides")
ns.Place = nil
ns.flags.questBox, ns.Quests = nil, nil
RegisterStateDriver, UnregisterStateDriver = nil, nil
IsInGroup = nil

-- Help tips on a parked micro button go invisible and click-through (tip and its buttons); reuse elsewhere restores them.
local function tipFrame(target, mouse)
	local tip, close = { alpha = 1, mouse = mouse, relativeRegion = target }, { mouse = true }
	function close:EnableMouse(on) self.mouse = on end
	function close:IsMouseEnabled() return self.mouse end
	function tip:SetAlpha(a) self.alpha = a end
	function tip:EnableMouse(on) self.mouse = on end
	function tip:IsMouseEnabled() return self.mouse end
	function tip:GetChildren() return close end
	tip.close = close
	return tip
end
local function named(name) return { GetName = function() return name end } end
local microTip, otherTip = tipFrame(named("CollectionsMicroButton"), false), tipFrame(named("PlayerFrame"), true)
otherTip.alpha = 0.7
local active = { [microTip] = true, [otherTip] = true }
HelpTip = { framePool = { EnumerateActive = function() return pairs(active) end } }
ns.flags.hud, ns.flags.hudMicroMenu = true, true
ns.MuteMicroTips()
assert(microTip.alpha == 0 and microTip.mouse == false and microTip.close.mouse == false, "micro tip: invisible and click-through")
assert(otherTip.alpha == 0.7 and otherTip.mouse == true and otherTip.close.mouse == true, "a tip pointing elsewhere is left alone")
ns.MuteMicroTips()
assert(microTip.alpha == 0 and microTip.close.mouse == false, "stays muted")
microTip.relativeRegion = named("PlayerFrame")
ns.MuteMicroTips()
assert(microTip.alpha == 1 and microTip.mouse == false and microTip.close.mouse == true, "reused for a non-micro region: alpha 1, mouse as it was")
microTip.relativeRegion = named("CollectionsMicroButton")
ns.MuteMicroTips()
assert(microTip.alpha == 0, "muted again")
ns.flags.hudMicroMenu = false
ns.MuteMicroTips()
assert(microTip.alpha == 1 and microTip.close.mouse == true, "micro menu back: tips restored")
ns.flags.hudMicroMenu = true
HelpTip = {}
ns.MuteMicroTips()
HelpTip = nil
ns.MuteMicroTips()
-- New-aura tooltip: Blizzard's gamepad BuffFrameTooltip queue (3 at most, harmful first, 4 s each), ours in Touch mode
local timers = {}
C_Timer = { NewTimer = function(delay, fn) local t = { delay = delay, fn = fn, Cancel = function(self) self.cancelled = true end } timers[#timers + 1] = t return t end }
local function tick() local due = timers; timers = {} for _, t in ipairs(due) do if not t.cancelled then t.fn() end end end
UIParent = { GetEffectiveScale = function() return 1 end }
local tip, tipAnchorFrame
CreateFrame = function(kind, name)
	if name == "ForeverGoTipAnchor" then
		tipAnchorFrame = { SetSize = function() end, ClearAllPoints = function() end, SetPoint = function(self, ...) self.point = { ... } end }
		return tipAnchorFrame
	end
	assert(kind == "GameTooltip" and name == "ForeverGoAuraTip", "our own tooltip, not BuffFrameTooltip")
	tip = { rect = { 900, 600, 300, 100 } }
	function tip:EnableMouse(on) self.mouse = on end
	function tip:SetScript(_, fn) self.onUp = fn end
	function tip:SetClampedToScreen(on) self.clamped = on end
	function tip:SetOwner(owner, anchor) self.owner, self.anchor, self.shown, self.point = owner, anchor, true, nil end
	function tip:SetUnitAuraByAuraInstanceID(unit, id) self.unit, self.id = unit, id end
	function tip:Hide() self.shown = false end
	function tip:GetRect() return unpack(self.rect) end
	function tip:GetEffectiveScale() return 1 end
	function tip:ClearAllPoints() self.point = nil end
	function tip:SetPoint(...) self.point = { ... } end
	return tip
end
local function aura(id) return { hasValidInfo = true, buttonInfo = { auraInstanceID = id }, IsVisible = function() return true end } end
BuffFrame = { auraFrames = { aura(1), aura(2), aura(3), aura(4) } }
DebuffFrame = { auraFrames = { aura(9) } }
local Q = ns.HudAuraTip.queue
local function added(...) local list = {} for _, a in ipairs({ ... }) do list[#list + 1] = { auraInstanceID = a[1], isHarmful = a[2] } end return { addedAuras = list } end
ns.Screen = function() return 1734, 768 end
gamepad = false
fire("UNIT_AURA", "player", added({ 1 }, { 2 }, { 3 }, { 4 }))
assert(#Q == 3 and Q[1] == 1 and Q[3] == 3, "queue keeps the first 3")
assert(timers[1] and timers[1].delay == 0, "shown one frame later")
tick()
assert(tip.shown and tip.id == 1 and tip.unit == "player" and tip.anchor == "ANCHOR_NONE" and tip.owner == BuffFrame.auraFrames[1], "owned by the aura's icon")
local tp = tip.point
assert(tp and tp[1] == "TOPRIGHT" and tp[2] == BuffFrame.auraFrames[1] and tp[3] == "BOTTOMRIGHT" and tp[5] == -ns.Dp(4) and tip.clamped, "aura queue tooltip right under its icon")
assert(tip.mouse, "tappable; clear of the wheel so not moved")
assert(timers[1].delay == 4, "4 s per aura")
fire("UNIT_AURA", "player", added({ 9, true }))
assert(#Q == 3 and Q[1] == 1, "a full queue takes nothing, a debuff included (Blizzard order)")
fire("UNIT_AURA", "player", { removedAuraInstanceIDs = { 3 } })
assert(#Q == 2 and tip.shown, "a removed aura leaves the queue; the shown one stays")
fire("UNIT_AURA", "player", added({ 9, true }))
assert(Q[1] == 9 and Q[2] == 2 and not tip.shown, "a debuff jumps the queue and replaces the shown buff")
tick()
assert(tip.shown and tip.id == 9 and tip.owner == DebuffFrame.auraFrames[1], "debuff shown")
assert(tip.point[1] == "TOPRIGHT" and tip.point[2] == DebuffFrame.auraFrames[1] and tip.point[3] == "BOTTOMRIGHT", "a debuff's tooltip sits under its icon too")
tick()
assert(Q[1] == 2 and timers[1].delay == 0, "after 4 s the next one")
tip.rect = { 1100, 300, 300, 200 }
tick()
local function besideWheel(left, what)
	assert(tip.point and tip.point[1] == "TOPRIGHT" and math.abs(tip.point[4] - (left - ns.Grid().gap)) < 1e-6 and tip.point[5] == -268, what)
	tip.onUp()
end
besideWheel((ns.Rect("wheel")), "over the wheel: moved left of where the player has it")
ns.GridSpot = function() return {} end
fire("UNIT_AURA", "player", added({ 1 }))
tick()
besideWheel(ns.WheelLeft(), "the grid: left of the default wheel's place")
ns.GridSpot = nil
assert(#Q == 0 and not tip.shown, "a tap clears the queue")
fire("UNIT_AURA", "target", added({ 1 }))
fire("UNIT_AURA", "player", { isFullUpdate = true, addedAuras = { { auraInstanceID = 1 } } })
assert(#Q == 0, "other units and full updates are ignored")
gamepad = true
fire("UNIT_AURA", "player", added({ 1 }))
assert(#Q == 0, "gamepad UI: Blizzard's own tooltip runs")
gamepad = false
C_CVar = { GetCVar = function() return "0" end }
fire("UNIT_AURA", "player", added({ 1 }))
assert(#Q == 0, "GamepadShowAutoAuraTooltip off")
C_CVar = nil
fire("UNIT_AURA", "player", { addedAuras = { { auraInstanceID = 1 } }, removedAuraInstanceIDs = { 1 } })
assert(#Q == 0, "removed in the same update")
for _, t in ipairs(timers) do t.cancelled = true end

-- Only a frame of ours is shown and hidden, by a state driver, and a snippet moves the bars there once (actionbars_spec runs both).
UIParent.GetFrameLevel = function() return 0 end
CreateFrame = function() return { SetAllPoints = function() end, SetFrameLevel = function() end } end
local frameRefs, barDriver = {}, {}
ns.Secure = { SetFrameRef = function(_, key, f) frameRefs[key] = f end, Execute = function() assert(not combat) frameRefs.bar.parent = frameRefs.holder end }
RegisterStateDriver = function(f, state, value) assert(not combat and state == "visibility") barDriver[f] = value end
local function stockBar() return setmetatable({ parent = UIParent, GetParent = function(self) return self.parent end }, { __index = function(_, k) error("called from our code: " .. k) end }) end
MainActionBar, MultiBarRight, PetActionBar = stockBar(), stockBar(), stockBar()
ns.flags.hudHideBars = true
waiting = {}
fire("FWT_SETTING", "hudHideBars")
local bars, own = MainActionBar.parent, PetActionBar.parent
assert(bars ~= UIParent and MultiBarRight.parent == bars and barDriver[bars] == "hide", "the bars hidden in one frame, so the Spellbook shows no empty grids")
assert(own ~= UIParent and own ~= bars and barDriver[own] == "hide", "the pet bar in its own")
ns.flags.wheel = false
fire("FWT_SETTING", "wheel")
assert(barDriver[bars] == "show" and barDriver[own] == "hide", "Action bars off: the game's bars, without the pet bar")
ns.flags.wheel = true
fire("FWT_SETTING", "wheel")
ns.flags.hudHideBars = false
combat = true
fire("FWT_SETTING", "hudHideBars")
assert(barDriver[bars] == "hide", "not in combat")
combat = false
for _, fn in pairs(waiting) do fn() end
assert(barDriver[bars] == "show" and barDriver[own] == "show" and MainActionBar.parent == bars, "bars back")

print("hud_spec v2 ok")

-- Held tooltips: every shown GameTooltip sits bottom-centre on the screen's centre line, just above the chat, at the chat's
-- width (60% of the screen at most). Not while Edit Mode is open, or the touch session is off.
local anchorFrame
CreateFrame = function()
	anchorFrame = { SetSize = function() end, ClearAllPoints = function() end, SetPoint = function(self, ...) self.point = { ... } end }
	return anchorFrame
end
local function heldTip(owner)
	local t = { shown = true, owner = owner, points = { { "BOTTOMLEFT", owner, "TOPRIGHT", 0, 0 } }, moves = 0 }
	function t:IsShown() return self.shown end
	function t:GetOwner() return self.owner end
	function t:GetPoint(i) return unpack(self.points[i or 1] or {}) end
	function t:GetNumPoints() return #self.points end
	function t:ClearAllPoints() self.points = {} end
	function t:SetPoint(...) self.points[#self.points + 1] = { ... } self.moves = self.moves + 1 end
	function t:SetOwner() error("SetOwner would clear Blizzard's lines") end
	function t:Show() self.reshown = true end
	function t:GetEffectiveScale() return 1 end
	function t:SetMinimumWidth(w) self.minW = w end
	return t
end
GameTooltip = heldTip(named("ForeverywhereTouchWheel3"))
ns.HudHeldTip()
anchorFrame = GameTooltip.points[1][2]
local uiScale = UIParent.GetEffectiveScale
UIParent.GetEffectiveScale = uiScale or function() return 1 end
local chatRect, grid = ns.HudRects().chat, ns.Grid()
assert(GameTooltip.points[1][1] == "BOTTOM" and GameTooltip.points[1][2] == anchorFrame and #GameTooltip.points == 1, "wheel hold: on our anchor")
local ap = anchorFrame.point
local gap = ns.Dp(4)
assert(ap[1] == "BOTTOM" and ap[3] == "TOPLEFT" and math.abs(ap[4] - ns.Screen() / 2) < 1e-6 and math.abs(ap[5] - -(chatRect.t - gap)) < 1e-6, "anchor at screen centre, just above the chat")
assert(GameTooltip.minW == nil, "Blizzard's own width: never widened")
assert(GameTooltip.reshown, "shown again at the new spot")
ns.HudHeldTip()
assert(GameTooltip.moves == 1, "already placed: left alone")
GameTooltip = heldTip(BuffFrame.auraFrames[2])
ns.HudHeldTip()
assert(GameTooltip.moves == 1 and GameTooltip.points[1][1] == "BOTTOM" and GameTooltip.points[1][2] == anchorFrame, "a non-ForeverGo owner is re-pointed")
GameTooltip = heldTip(named("WorldFrame"))
ns.HudHeldTip()
assert(GameTooltip.moves == 1, "any shown tooltip is re-pointed")
EditModeManagerFrame.editModeActive = true
GameTooltip = heldTip(named("PlayerFrame"))
ns.HudHeldTip()
assert(GameTooltip.moves == 0, "Edit Mode open: left alone")
EditModeManagerFrame.editModeActive = false
local sessionWas = ns.Session
ns.Session = function() return false end
GameTooltip = heldTip(named("WorldFrame"))
ns.HudHeldTip()
assert(GameTooltip.moves == 0, "touch session off: left alone")
ns.Session = sessionWas
GameTooltip = heldTip(named("ForeverywhereTouchQuick1"))
ns.flags.hud = false
ns.HudHeldTip()
assert(GameTooltip.moves == 0, "HUD off: untouched")
ns.flags.hud = true
UIParent.GetEffectiveScale = uiScale
GameTooltip, CreateFrame = nil, nil
assert(#guard.violations == 0, "no guarded write")

-- Loot window: top centre under the minimap row, back there a frame after every open; moved per character in our Edit Mode.
UIParent = UIParent or {}
local after = {}
C_Timer = { After = function(_, fn) after[#after + 1] = fn end }
local function flush() local due = after; after = {} for _, fn in ipairs(due) do fn() end end
for _, size in ipairs({ { 1734, 768 }, { 1664, 768 }, { 1472, 652 } }) do
	ns.Screen = function() return size[1], size[2] end
	local r, gg = ns.HudRects(), ns.Grid()
	near(r.loot.l + r.loot.w / 2, gg.w / 2, "loot centred")
	near(r.loot.t, r.minimap.b + gg.gap, "loot under the minimap row")
	local wl, wt, wr, wb = ns.Rect("wheel")
	assert(not hits(r.loot, { l = wl, t = wt, r = wr, b = wb }), "loot clear of the wheel")
	assert(not hits(r.vehicle, r.chat) and r.vehicle.b <= gg.h, "leave vehicle on screen, clear of chat")
	assert(r.buff.b + gg.gap + r.debuff.h <= wt, "aura rows end above the wheel at " .. size[1] .. "x" .. size[2])
end
ns.Screen = function() return 1734, 768 end
local lr = ns.HudRects().loot
fire("FWT_SCREEN")
assert(LootFrame.points[1][1] == "TOPLEFT" and LootFrame.points[1][2] == UIParent, "loot on UIParent by its top-left")
near(LootFrame.points[1][4], lr.l, "loot x")
near(LootFrame.points[1][5], -lr.t, "loot y")
LootFrame.points = { { "CENTER", nil, "CENTER", 0, 0 } }
fire("LOOT_OPENED")
assert(LootFrame.points[1][1] == "CENTER", "not in the same frame as Blizzard's own open")
flush()
near(LootFrame.points[1][5], -lr.t, "a frame later: back on our rect")
ns.char.layout["blz:loot"] = { point = "TOPLEFT", x = 50, y = 60 }
fire("LOOT_OPENED")
flush()
near(LootFrame.points[1][4], ns.Dp(50), "moved in our Edit Mode: x")
near(LootFrame.points[1][5], -ns.Dp(60), "moved in our Edit Mode: y")
ns.char.layout["blz:loot"] = nil
local emf = EditModeManagerFrame
EditModeManagerFrame = { editModeActive = true }
fire("LOOT_OPENED")
assert(#after == 0, "Blizzard's Edit Mode open: left alone")
EditModeManagerFrame = emf

-- Leave vehicle: out of the parked bar, above the idle stick; reparented only while hidden.
local vb = MainMenuBarVehicleLeaveButton
fire("FWT_SCREEN")
local vr, gg = ns.HudRects().vehicle, ns.Grid()
assert(vb.parent == UIParent, "moved out of the parked action bar")
near(vb.points[1][4], vr.l, "vehicle x")
near(vb.points[1][5], -vr.t, "vehicle y")
local zoneTop, zoneH = gg.h * 0.58, gg.h * 0.42
near(vr.l + vr.w / 2, gg.w * 0.38 * 0.3, "centred over the idle stick")
near(vr.b, zoneTop + zoneH * 0.6 - ns.Dp(56) - gg.gap, "a gap above the stick ring")
ns.char.layout["blz:vehicle"] = { point = "BOTTOMLEFT", x = 300, y = 120 }
fire("FWT_LAYOUT", "blz:vehicle")
fire("FWT_SCREEN")
near(vb.points[1][4], ns.Dp(300), "moved in our Edit Mode")
ns.char.layout["blz:vehicle"] = nil
vb.shown = true
ns.flags.hud = false
fire("FWT_SETTING", "hud")
assert(vb.parent == UIParent, "shown: no reparent from our code")
vb.shown = false
fire("UNIT_EXITED_VEHICLE", "player")
flush()
assert(vb.parent == "MainActionBar" and vb.points[1][1] == "CENTER", "hidden again: back in the bar, anchor restored")
ns.flags.hud = true
fire("FWT_SETTING", "hud")
assert(vb.parent == UIParent, "HUD on: out again")
C_Timer = nil
assert(#guard.violations == 0, "no guarded write")

-- Chat stops short of the Jump button wherever our Edit Mode moved it, on the wheel.
ns.Screen = function() return 1664, 768 end
local baseRect, jump = ns.Rect, nil
ns.Rect = function(name) if name == "key:JUMP" and jump then return unpack(jump) end return baseRect(name) end
local base = ns.HudRects().chat
ForeverywhereTouchKeyJUMP = { shown = true, IsShown = function(self) return self.shown end }
jump = { 900, 700, 984, 764 }
local cr = ns.HudRects().chat
near(cr.r, 900 - ns.Dp(6), "chat ends 6 dp left of the Jump button")
near(cr.l, base.l, "left edge unchanged")
jump = { 1400, 700, 1484, 764 }
near(ns.HudRects().chat.r, base.r, "Jump right of the wheel limit: the wheel limit holds")
jump = { 900, 100, 984, 160 }
near(ns.HudRects().chat.r, base.r, "Jump above the chat row: no cap")
jump = { 900, 700, 984, 764 }
ForeverywhereTouchKeyJUMP.shown = false
near(ns.HudRects().chat.r, base.r, "Jump hidden: no cap")
ForeverywhereTouchKeyJUMP.shown = true
ns.GridSpot = function() return {} end
near(ns.HudRects().chat.r, 1664 - ns.Dp(231.1) - math.max(ns.Grid().cluster, ns.Dp(16)), "the grid: one place, whatever Jump does")
ns.GridSpot = nil
jump = { 200, 700, 284, 764 }
assert(ns.HudRects().chat.w >= ns.Dp(80), "never narrower than 80 dp")
ns.Rect, ForeverywhereTouchKeyJUMP = baseRect, nil

-- A hold on a buff is a right click from the app (GestureReducer): a shield of ours takes it, and shows the tooltip instead.
CancelUnitBuff = function() error("a buff was cancelled") end
local made = {}
CreateFrame = function()
	local f = { shown = true, scripts = {} }
	for _, m in ipairs({ "SetClipsChildren", "ClearAllPoints", "SetFrameStrata" }) do f[m] = function() end end
	function f:SetPoint(...) self.point = { ... } end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:SetFrameLevel(v) self.level = v end
	function f:EnableMouse(on) self.mouse = on end
	function f:SetScript(which, fn) self.scripts[which] = fn end
	function f:IsMouseOver() return self.over end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false if self.scripts.OnHide then self.scripts.OnHide(self) end end
	made[#made + 1] = f
	return f
end
local function auraButton(id, over)
	return { hasValidInfo = true, buttonInfo = { auraInstanceID = id }, over = over, IsVisible = function() return true end, IsMouseOver = function(self) return self.over end }
end
BuffFrame = systemFrame(300, 120)
BuffFrame.auraFrames = { auraButton(11), auraButton(12) }
DebuffFrame = systemFrame(200, 80)
DebuffFrame.auraFrames = {}
GameTooltip = { shown = false }
function GameTooltip:SetOwner(owner, anchor) self.owner, self.anchor, self.point, self.shown = owner, anchor, nil, false end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:ClearAllPoints() self.point = nil end
function GameTooltip:SetPoint(...) self.point = { ... } end
function GameTooltip:SetUnitAuraByAuraInstanceID(unit, id) self.unit, self.id = unit, id end
function GameTooltip:Show() self.shown = true end
function GameTooltip:Hide() self.shown = false end
function GameTooltip:IsShown() return self.shown end
ns.flags.hud, ns.flags.hudBuffs = true, true
fire("FWT_SCREEN")
local shield
for _, f in ipairs(made) do if f.mouse and f.aura == BuffFrame then shield = f end end
local br = ns.HudRects().buff
assert(shield and shield.shown and shield.level > BuffFrame:GetFrameLevel(), "a mouse-enabled shield above the buffs")
near(shield.point[4], br.l, "shield over the buff box: x")
near(shield.point[5], -br.t, "shield over the buff box: y")
near(shield.w, br.w, "shield width")
near(shield.h, br.h, "shield height: the rows that show")
shield.over, BuffFrame.auraFrames[2].over = true, true
shield.scripts.OnUpdate(shield)
assert(GameTooltip.shown and GameTooltip.owner == shield and GameTooltip.id == 12, "held buff: its tooltip, owned by our shield")
local tp = GameTooltip.point
assert(tp[1] == "TOPRIGHT" and tp[2] == BuffFrame.auraFrames[2] and tp[3] == "BOTTOMRIGHT", "held buff: tooltip under its icon")
ns.HudHeldTip()
assert(GameTooltip.point[2] == BuffFrame.auraFrames[2], "the held-tip watcher leaves an aura shield's tooltip under the icon")
GameTooltip.id = nil
shield.scripts.OnUpdate(shield)
assert(GameTooltip.id == nil, "same icon: not rebuilt every frame")
BuffFrame.auraFrames[2].over, shield.over = false, false
shield.scripts.OnUpdate(shield)
assert(not GameTooltip.shown, "finger off: tooltip gone")
shield.over, BuffFrame.auraFrames[1].over = true, true
shield.scripts.OnUpdate(shield)
ns.flags.hudBuffs = false
fire("FWT_SETTING", "hudBuffs")
assert(not shield.shown and not GameTooltip.shown, "hudBuffs off: shield and its tooltip gone")
ns.flags.hudBuffs = true
-- Minimap: its art (zone bar, clock, round map), not the padded cluster frame, sits 4 dp off the right edge and 2 dp off the top.
local function rectChild(l, b, w, h, shown)
	return { IsShown = function() return shown ~= false end, GetRect = function() return l, b, w, h end, GetEffectiveScale = function() return 1 end }
end
function MinimapCluster:GetRight() return 1000 end
function MinimapCluster:GetTop() return 700 end
function MinimapCluster:GetEffectiveScale() return 1 end
function MinimapCluster:GetChildren() return rectChild(800, 676, 152, 23), rectChild(780, 450, 215, 226), rectChild(0, 0, 2000, 2000, false) end
fire("FWT_SCREEN")
local rs, gm = ns.HudRects(), ns.Grid()
local m, ms = rs.minimap, rs.minimap.w / Minimap.w
near(m.r, gm.w - ns.Dp(4), "minimap art 4 dp off the right edge")
near(m.t, ns.Dp(2), "minimap art 2 dp under the top edge")
near(m.frameR, m.r + 5 * ms, "cluster frame right: the art's right inset past the art")
near(m.frameT, m.t - 1 * ms, "cluster frame top: the art's top inset above the art")
near(m.artL, m.r - 215 * ms, "art box spans the shown children; a hidden child is ignored")
local mp = MinimapCluster.points[1]
assert(mp[1] == "TOPRIGHT" and mp[3] == "TOPRIGHT", "cluster anchored by its top right")
near(mp[4] * MinimapCluster.scale, m.frameR - gm.w, "cluster frame x puts the art on the corner")
near(mp[5] * MinimapCluster.scale, -m.frameT, "cluster frame y puts the art on the corner")
near(rs.buff.r, m.artL - ns.Dp(4), "buff row 4 dp left of the minimap art")
assert(rs.buff.r <= m.artL, "buffs stay left of the minimap art")
local _, wt = ns.Rect("wheel")
assert(m.b < wt, "minimap clear of the wheel cluster's top")
ns.char.layout["blz:minimap"] = { scale = 1 }
fire("FWT_SCREEN")
m = ns.HudRects().minimap
near(MinimapCluster.points[1][4] * MinimapCluster.scale, m.r - gm.w, "a saved move places the frame's own corner")
ns.char.layout["blz:minimap"] = nil
MinimapCluster.GetChildren = nil
fire("FWT_SCREEN")
near(ns.HudRects().minimap.r, gm.w - gm.R, "unmeasured art: the frame keeps the grid corner")
-- Blizzard's Edit Mode (the player moves one of its own systems): every frame we place shows on the layout's anchor while it is
-- open, nothing of ours is placed then (layout saves included), and on exit Blizzard's own late re-layout is undone: each frame
-- is back exactly where we had it. A layout update after exit re-applies too.
local placed = { BuffFrame = BuffFrame, DebuffFrame = DebuffFrame, TargetFrame = TargetFrame, MinimapCluster = MinimapCluster }
local function points() local out = {} for name, f in pairs(placed) do out[name] = serialize({ f.points, f.scale }) end return out end
local function sameAs(want, what) local now = points() for name in pairs(placed) do assert(now[name] == want[name], what .. ": " .. name) end end
EditModeManagerFrame = blizzEM
local queue = {}
C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
local function runTimers() local due = queue; queue = {} for _, fn in ipairs(due) do fn() end end
fire("FWT_SCREEN")
local ours = points()
local layoutSpot = serialize({ { { "TOPLEFT", nil, "TOPLEFT", 0, 0 } }, 1 })
editOpen = true
EditModeManagerFrame.EnterEditMode()
local opened = points()
for name in pairs(placed) do assert(opened[name] ~= ours[name], "Edit Mode shows the layout's anchor: " .. name) end
fire("EDIT_MODE_LAYOUTS_UPDATED")
runTimers()
sameAs(opened, "a layout save while open places nothing of ours")
editOpen = false
EditModeManagerFrame.ExitEditMode()
for _, f in pairs(placed) do f.points, f.scale = { { "TOPLEFT", nil, "TOPLEFT", 0, 0 } }, 1 end
assert(points().BuffFrame == layoutSpot, "Blizzard's late pass moved them")
runTimers()
sameAs(ours, "after exit every frame is back on our rect")
for _, f in pairs(placed) do f.points, f.scale = { { "TOPLEFT", nil, "TOPLEFT", 0, 0 } }, 1 end
fire("EDIT_MODE_LAYOUTS_UPDATED")
runTimers()
sameAs(ours, "a layout update re-applies")
C_Timer = nil

-- Drift: Blizzard re-anchors our frames whenever it likes (the managed containers on an XP gain, aura systems, a layout apply
-- after Edit Mode, past any fixed re-apply). The poll puts each one back, default rect or saved move alike, and leaves them
-- alone while Blizzard's Edit Mode is open or in combat.
EditModeManagerFrame = blizzEM
ns.char.layout["blz:debuffs"] = { point = "TOPRIGHT", x = 300, y = 120, scale = 1 }
fire("FWT_SCREEN")
local home = points()
assert(not ns.HudDrifted(), "nothing moved yet")
local blizzSpot = { { "TOPLEFT", nil, "TOPLEFT", 0, 0 } }
for name, f in pairs(placed) do
	f.points, f.scale = { blizzSpot[1] }, 1
	assert(ns.HudDrifted(), "drift seen: " .. name)
	editOpen = true
	ns.HudTick()
	assert(f.points[1] == blizzSpot[1], "Edit Mode open: left alone: " .. name)
	editOpen, combat = false, true
	ns.HudTick()
	assert(f.points[1] == blizzSpot[1], "combat: left alone: " .. name)
	combat = false
	ns.HudTick()
	sameAs(home, "re-applied after drift of " .. name)
	assert(not ns.HudDrifted(), "settled: " .. name)
end
ns.char.layout["blz:debuffs"] = nil
fire("FWT_SCREEN")

CreateFrame, GameTooltip, CancelUnitBuff = nil, nil, nil
assert(#guard.violations == 0, "no guarded write")
