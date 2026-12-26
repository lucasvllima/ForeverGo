-- Run: lua app/src/test/lua/windows_spec.lua (from the repo root). Stubs only the WoW API Windows.lua touches.
dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack

local settings = { dockLeft = true, oneWindow = true, windowScale = 1, dim = true, dimAlpha = 0.35, bigClose = true, bags = true, winCharacter = true, winMap = true, winMenus = true, winOther = true, winSideFit = true }
local lockdown, handlers, queued, timers, calls = false, {}, {}, {}, {}
local panelRight, right = "unset", nil

local function newFrame(name, w, h, protected)
	local f = { name = name, w = w, h = h, shown = false, scale = 1, hooks = {}, attrs = {}, protected = protected, strata = "MEDIUM", level = 1 }
	function f:GetAttribute(k) return self.attrs[k] end
	function f:SetAttribute() error("attribute written on " .. self.name) end
	function f:GetParent() return self.parent end
	function f:SetParent(p) self.parent = p end
	function f:GetPoint() return unpack(self.point or {}) end
	function f:HookScript(event, fn) self.hooks[event] = self.hooks[event] or {}; table.insert(self.hooks[event], fn) end
	function f:IsShown() return self.shown end
	function f:Show() self.shown = true; for _, fn in ipairs(self.hooks.OnShow or {}) do fn() end end
	function f:Hide() self.shown = false; for _, fn in ipairs(self.hooks.OnHide or {}) do fn() end end
	function f:GetScale() return self.scale end
	function f:GetEffectiveScale() return self.scale end
	function f:SetScale(s) if lockdown and self.protected then error("protected SetScale") end; self.scale = s; calls.SetScale = (calls.SetScale or 0) + 1 end
	function f:GetWidth() return self.w end
	function f:GetHeight() return self.h end
	function f:IsProtected() return self.protected end
	function f:GetFrameStrata() return self.strata end
	function f:SetFrameStrata(s) self.strata = s end
	function f:GetFrameLevel() return self.level end
	function f:SetFrameLevel(l) self.level = l end
	function f:ClearAllPoints() if lockdown and self.protected then error("protected ClearAllPoints") end; self.point = nil end
	function f:SetPoint(...) self.point = { ... } end
	function f:GetName() return self.name end
	function f:GetLeft() return self.left end
	function f:GetRight() return self.right end
	function f:GetTop() return self.top end
	function f:GetBottom() return self.bottom end
	function f:IsVisible() return self.shown and (not self.parent or self.parent.shown ~= false) end
	function f:GetChildren() return table.unpack(self.children or {}) end
	function f:SetAllPoints() end
	function f:SetSize() end
	function f:EnableMouse(on) self.mouse = on end
	function f:SetAlpha(a) self.alpha = a end
	function f:SetScript(_, fn) self.click = fn end
	function f:CreateTexture() return newFrame("tex") end
	function f:CreateFontString() return newFrame("fs") end
	function f:SetTexture() end
	function f:SetVertexColor(_, _, _, a) self.alpha = a end
	return f
end

local char = newFrame("CharacterFrame", 338, 424, true)
char.CloseButton = newFrame("close", 32, 32)
char.CloseButton.insets = { 0, 0, 0, 0 }
function char.CloseButton:GetHitRectInsets() return unpack(self.insets) end
function char.CloseButton:SetHitRectInsets(...) self.insets = { ... } end

local function hitButton(name, w, h, kind, parent)
	local f = newFrame(name, w, h)
	f.parent, f.insets = parent, { 0, 0, 0, 0 }
	function f:GetHitRectInsets() return unpack(self.insets) end
	function f:SetHitRectInsets(...)
		self.insets = { ... }
		calls.Hit = (calls.Hit or 0) + 1
	end
	function f:GetObjectType() return kind end
	return f
end

local tab = hitButton("CharacterFrameTab1", 80, 28, "CheckButton", char)
local side = hitButton("CharacterFrameSideTab1", 32, 48, "CheckButton", char)
local small = hitButton("CharacterFrameFilterButton", 22, 22, "Button", char)
local slider = hitButton("HonorFrameSlider", 18, 120, "Slider", char)
local content = newFrame("PaperDollFrame", 300, 400)
content.parent = char
local scroll = hitButton("PaperDollFrameScrollBar", 16, 200, "Slider", content)
local up = hitButton("PaperDollFrameScrollBarScrollUpButton", 16, 16, "Button", scroll)
local spell = hitButton("SpellButton1", 32, 32, "Button", content)
scroll.children = { up }
content.children = { spell, scroll }
char.children = { char.CloseButton, tab, side, small, slider, content }
_G.CharacterFrame = char
_G.UIPanelWindows = { CharacterFrame = { area = "left", pushable = 3, xoffset = 0, yoffset = 0, checkFit = 1 } }

-- Blizzard's manager in miniature: slots, a stock TOPLEFT placement, then Show. The addon must never call these itself.
local slots, hookCalls = {}, 0
local function forbidden(n) return function() error(n .. " called from addon code") end end
_G.SetUIPanelAttribute, _G.GetUIPanelWidthUnscaled, _G.GetUIPanelHeightUnscaled = forbidden("SetUIPanelAttribute"), forbidden("GetUIPanelWidthUnscaled"), forbidden("GetUIPanelHeightUnscaled")
function _G.UpdateUIPanelPositions(f)
	if slots.left then slots.left:SetPoint("TOPLEFT", "UIParent", "TOPLEFT", 16 / slots.left.scale, -116 / slots.left.scale) end
	if slots.center then slots.center:SetPoint("TOPLEFT", "UIParent", "TOPLEFT", 400 / slots.center.scale, -116 / slots.center.scale) end
end
function _G.GetUIPanel(key) return slots[key] end
function _G.hooksecurefunc(name, fn)
	local orig = _G[name]
	_G[name] = function(...) orig(...); hookCalls = hookCalls + 1; fn(...) end
end
local poller
-- One poll of Windows.lua's OnUpdate reader (it replaced the OnShow/OnHide/OnSizeChanged hooks).
local function tick() if poller then poller.click(poller, 1) end end
local function blizzShow(f, key) slots[key or "left"] = f; UpdateUIPanelPositions(f); f:Show(); tick() end
local function blizzHide(f) for k, v in pairs(slots) do if v == f then slots[k] = nil end end; f:Hide(); UpdateUIPanelPositions(); tick() end
local addonCalling = false
function _G.HideUIPanel(f) assert(not addonCalling, "addon HideUIPanel"); blizzHide(f) end
function _G.InCombatLockdown() return lockdown end
local created = {}
function _G.CreateFrame(_, _, parent, template) local f = newFrame("own"); f.parent, f.template = parent, template; table.insert(created, f); return f end
_G.UIParent = newFrame("UIParent", 1664, 768)
_G.C_Timer = { After = function(_, fn) table.insert(timers, fn) end }

local menuCloses, sheetFires, sheetArg, cutDepth = 0, 0, "unset", 0
local wheelEl, hudEl = newFrame("wheelEl"), newFrame("hudEl")
local elements = { { id = "wheel", frame = wheelEl }, { id = "mic", frame = hudEl } }
local shownBags = {}
local keys
local ns = {
	WINDOW_SCALE_MIN = 0.7,
	Buttons = { latchEdges = function() if keys then return keys[1], keys[2] end end },
	BagsShown = function() return shownBags end,
	app = {},
	WHEEL_REACH_DP = 231.1,
	Print = print,
	Get = function(k) return settings[k] end,
	On = function(k) return not not settings[k] end,
	Listen = function(e, fn) handlers[e] = handlers[e] or {}; table.insert(handlers[e], fn) end,
	AfterCombat = function(key, fn) if lockdown then queued[key] = fn else fn() end end,
	CanTouch = function(f) return not (lockdown and f:IsProtected()) end,
	Dock = function() return { left = 8, right = 1132, top = 8, topWide = 84, narrowRight = 603, bottom = 760 } end,
	Fit = function(w, h, target)
		return math.max(math.min(target, 752 / h), 0.75), 8
	end,
	Screen = function() return UIParent:GetWidth(), UIParent:GetHeight() end,
	Dp = function(v) return v * UIParent:GetHeight() / 384 end,
	Cutout = function() return cutDepth end,
	Grid = function() return { R = 16 * UIParent:GetHeight() / 384 } end,
	Elements = function() return elements end,
	SetPanelRight = function(x) panelRight = x end,
	Fire = function(event, arg)
		if event == "FWT_MENU" and arg == false then menuCloses = menuCloses + 1 end
		if event == "FWT_SHEET" then sheetArg, sheetFires = arg, sheetFires + 1 end
	end,
}
local function fire(e, ...) for _, fn in ipairs(handlers[e] or {}) do fn(...) end end

local FLOOR = 0.75
local function leftSheet(w, h, union)
	union = union or w
	local W, H = ns.Screen()
	local top, bottom = ns.Dp(10), ns.Dp(10)
	local left = ns.Cutout() + ns.Dp(10)
	local s = math.max(FLOOR, math.min((H - top - bottom) / h, 0.6 * W / union))

	return s, left, top
end

-- Map and quest log: 5% of the height above and below, cutout + 10 dp to the right margin, centred when narrower.
local function mapSheet(w, h, union, talent)
	union = union or w
	local W, H = ns.Screen()
	local left = ns.Cutout() + ns.Dp(10)
	local space = W - ns.Dp(talent and 231.1 + 8 or 16) - left
	local s = math.min(H * 0.9 / h, space / union)

	return s, talent and left or left + math.max(0, (space - union * s) / 2), H * 0.05
end

local function assertMap(frame, w, h, union, label, talent)
	local scale, x, y = mapSheet(w, h, union, talent)
	assert(math.abs(frame.scale - scale) < 1e-6, label .. " scale " .. tostring(frame.scale) .. " want " .. tostring(scale))
	assert(frame.point[1] == "TOPLEFT" and frame.point[2] == UIParent and frame.point[3] == "TOPLEFT", label .. " anchor")
	assert(math.abs(frame.point[4] - x / scale) < 1e-6 and math.abs(frame.point[5] + y / scale) < 1e-6, label .. " position")
	assert(math.abs(panelRight - (x + (union or w) * scale)) < 1e-6, label .. " right")
	local W, H = ns.Screen()
	assert(x >= ns.Cutout() + ns.Dp(10) - 1e-6 and x + (union or w) * scale <= W - ns.Dp(16) + 1e-6, label .. " between the cutout and the right margin")
	assert(y + h * scale <= H * 0.95 + 1e-6, label .. " keeps 5% below")
end

-- The hit rect that spans 44 dp on screen for a button at this scale.
local function closeInset(button, scale) return -(ns.Dp(44) / scale - button.w) / 2 end

local function dimmer()
	for i = 1, #created do
		if created[i].texture then return created[i] end
	end
end

ForeverGoUI = ns

ForeverGoUI = ns
assert(loadfile("app/src/main/assets/wow/addons/ForeverGo_Touch/Windows.lua"))("ForeverGo", ns)
fire("PLAYER_LOGIN")
for _, f in ipairs(created) do if f.click then poller = f end end
assert(poller, "poller frame")

-- show through Blizzard's manager: height-filled sheet, top-left, no attribute written
blizzShow(char)
local s, left, top = leftSheet(338, 424)
assert(menuCloses == 1, "docked panel closes the micro menu")
assert(next(char.attrs) == nil, "no attributes")
assert(hookCalls == 0, "nothing hooks the panel path")
assert(math.abs(char.scale - s) < 1e-9, "scale fills the sheet height")
local p = char.point
assert(p[1] == "TOPLEFT" and p[2] == UIParent and p[3] == "TOPLEFT", "sheet anchor")
assert(math.abs(p[4] - left / s) < 1e-9 and math.abs(p[5] + top / s) < 1e-9, "insets are cutout+10 and 10 dp")
assert(math.abs(panelRight - (left + 338 * char.scale)) < 1e-9, "panel right while shown")
assert(sheetFires == 1 and sheetArg == true, "sheet opens once")
tick()
assert(sheetFires == 1, "staying open does not re-fire")
local dim = dimmer()
assert(dim and dim.shown and dim.parent == UIParent and dim.mouse == false, "dim is our frame and passes taps")
assert(dim.strata == "LOW" and dim.texture.alpha == 0.45, "dim sits under the panel at 0.45")
assert(wheelEl.alpha == 0.25 and hudEl.alpha == 0.25, "hud fades behind the sheet")
assert(char.alpha == nil, "blizzard frames stay put")
assert(char.CloseButton.scale == 1.5 and math.abs(char.CloseButton.insets[1] - closeInset(char.CloseButton, 1.5)) < 1e-6, "close is 1.5x with a 44 dp hit")
assert(char.CloseButton.insets[1] == char.CloseButton.insets[4] and char.CloseButton.insets[2] == char.CloseButton.insets[3], "close hit grows evenly")
assert(tab.insets[1] == -4 and tab.insets[3] == -14, "tab hit grows on the short axis")
assert(side.insets[1] == -14 and side.insets[3] == -4, "side tab hit grows sideways")
assert(scroll.insets[1] == -14 and scroll.insets[3] == -4, "scrollbar hit")
assert(up.insets[1] == -14 and up.insets[4] == -14, "scroll arrow hit")
assert(small.insets[1] == -14 and small.scale == 1, "small chrome hit, stock scale")
assert(slider.insets[1] == -14 and slider.insets[3] == -4, "slider hit")
assert(spell.insets[1] == 0 and spell.scale == 1, "grid button stays stock")
assert(tab.hits == nil and scroll.extra == nil and next(tab.hooks) == nil, "no fields or hooks on Blizzard buttons")
assert(next(char.hooks) == nil, "no script hooks on a Blizzard frame")

-- the left inset is the camera cutout plus 10 dp; the height scale does not move
cutDepth = 37
fire("FWT_SETTING", "dockLeft")
s, left, top = leftSheet(338, 424)
assert(math.abs(char.scale - s) < 1e-9, "cutout does not change the height scale")
assert(math.abs(char.point[4] - left / s) < 1e-9, "left inset is cutout plus 10 dp")
assert(math.abs(char.point[5] + top / s) < 1e-9, "top inset 10 dp")
assert(char.CloseButton.scale == 1.5 and tab.insets[3] == -14, "close and tabs unchanged")
cutDepth = 0
fire("FWT_SETTING", "dockLeft")
s, left = leftSheet(338, 424)
assert(math.abs(char.scale - s) < 1e-9 and math.abs(char.point[4] - left / s) < 1e-9, "cutout cleared")

-- a later Blizzard update (another panel moving) re-docks instead of leaving Blizzard's stock point
UpdateUIPanelPositions()
tick()
assert(math.abs(char.point[4] - left / char.scale) < 1e-9, "re-docked after a Blizzard update")

-- tall window (Spellbook-like): height scale, floored, and the wheel stays solid while it is open
local book = newFrame("PlayerSpellsFrame", 1600, 1100)
_G.PlayerSpellsFrame = book
_G.UIPanelWindows.PlayerSpellsFrame = { area = "left", pushable = 0 }
settings.winSpells = true
fire("ADDON_LOADED")
blizzHide(char)
assert(sheetArg == false and wheelEl.alpha == 1 and hudEl.alpha == 1, "sheet closes and the hud returns")
assert(dimmer() and not dimmer().shown, "dim hides with the sheet")
blizzShow(book)
s = leftSheet(1600, 1100)
assert(math.abs(book.scale - s) < 1e-9, "spellbook uses the sheet scale " .. book.scale)
assert(book.point[1] == "TOPLEFT", "spellbook sheet anchor")
assert(wheelEl.alpha == 1 and hudEl.alpha == 0.25, "wheel stays while the spellbook is open")
blizzHide(book)

-- Loot: one row is 46 dp on screen (row height measured from LootButton1), top-left like the sheet, never above the sheet scale
local loot = newFrame("LootFrame", 250, 300)
_G.LootFrame, _G.LootButton1 = loot, newFrame("LootButton1", 200, 41)
_G.UIPanelWindows.LootFrame = { area = "left", pushable = 7 }
settings.winNpc = true
fire("ADDON_LOADED")
blizzShow(loot)
s = leftSheet(250, 300)
assert(math.abs(loot.scale - ns.Dp(46) / 41) < 1e-9 and loot.scale < s, "loot row is 46 dp " .. loot.scale)
assert(loot.point[1] == "TOPLEFT" and math.abs(loot.point[5] + ns.Dp(10) / loot.scale) < 1e-9, "loot stays on the top-left dock")
blizzHide(loot)
_G.LootFrame, _G.LootButton1, _G.UIPanelWindows.LootFrame = nil, nil, nil

-- Talents hosted as a PlayerSpellsFrame page docks like the map; the Spellbook page keeps the sheet
local talents = newFrame("TalentsFrame", 1600, 1100)
book.TalentsFrame = talents
talents.shown = true
blizzShow(book)
assertMap(book, 1600, 1100, 1600, "talents page", true)
talents.shown = false
tick()
s = leftSheet(1600, 1100)
assert(math.abs(book.scale - s) < 1e-9 and book.point[5] == -ns.Dp(10) / s, "spellbook page back on the sheet")
talents.shown = true
tick()
assertMap(book, 1600, 1100, 1600, "talents page again", true)
blizzHide(book)
book.TalentsFrame = nil

-- a talent window of its own, with or without a UIPanelWindows entry, docks like the map
for _, frameName in ipairs({ "PlayerTalentFrame", "TalentFrame", "ClassTalentFrame" }) do
	local own = newFrame(frameName, 900, 600)
	_G[frameName] = own
	_G.UIPanelWindows[frameName] = frameName == "TalentFrame" and nil or { area = "left", pushable = 0 }
	fire("ADDON_LOADED")
	blizzShow(own)
	assertMap(own, 900, 600, 900, frameName, true)
	blizzHide(own)
end

-- the minimap's left edge caps the talent window's right edge; the map keeps the wide margin
do
	local own, W = _G.ClassTalentFrame, ns.Screen()
	_G.MinimapCluster = { GetLeft = function() return W * 0.6 end }
	own.w = 2400
	blizzShow(own)
	assert(math.abs(panelRight - (W * 0.6 - ns.Dp(8))) < 1e-6 and panelRight < W - ns.Dp(16), "talent right edge capped at the minimap, below the map margin " .. panelRight)
	assert(panelRight <= W * 0.6 - ns.Dp(8) + 1e-6, "talent right edge stays left of the minimap " .. panelRight)
	assert(math.abs(own.point[4] * own.scale - (ns.Cutout() + ns.Dp(10))) < 1e-6, "talents stay left aligned")
	blizzHide(own)
	_G.MinimapCluster = nil
end

-- on the wheel the talents end 8 dp left of the player's own wheel, on the grid left of the default one
do
	local own, W = _G.ClassTalentFrame, ns.Screen()
	own.w = 2400
	ns.Wheel = { GEO = {}, Reach = function() return 300 end }
	for reach, spot in pairs({ [300] = false, [231.1] = {} }) do
		ns.GridSpot = function() return spot or nil end
		blizzShow(own)
		assert(math.abs(panelRight - (W - ns.Dp(reach + 8))) < 1e-6, "talents right edge " .. panelRight)
		blizzHide(own)
	end
	ns.Wheel, ns.GridSpot = nil, nil
end

-- width from the layout attribute when Blizzard set one (read only)
char.attrs["UIPanelLayout-width"] = 400
blizzShow(char)
s, left = leftSheet(400, 424)
assert(math.abs(panelRight - (left + 400 * char.scale)) < 1e-9, "layout width attribute used")
assert(math.abs(char.scale - s) < 1e-9, "layout width still fills the height")
char.attrs["UIPanelLayout-width"] = nil
blizzHide(char)

-- a secret width is never compared: frame is left alone
_G.issecretvalue = function(v) return v == "secret" end
book.w = "secret"
blizzShow(book)
assert(math.abs(book.point[4] * book.scale - 16) < 1e-9, "secret size skipped")
book.w = 1600
_G.issecretvalue = nil
blizzHide(book)

-- only Blizzard's leftmost panel docks; a pushed center panel keeps Blizzard's point
blizzShow(char)
slots.center = book
book.shown = true
UpdateUIPanelPositions(book)
tick()
assert(book.scale == 1 and math.abs(book.point[4] - 400) < 1e-9, "center panel back to stock scale at Blizzard's spot")
s, left = leftSheet(338, 424)
assert(math.abs(char.point[4] - left / s) < 1e-9, "left panel still docked")
book.shown, slots.center = false, nil

-- hide clears panel right
blizzHide(char)
assert(panelRight == nil, "panel right cleared on hide")

-- disable restores the scale and insets, nothing else
settings.dockLeft = false
fire("FWT_SETTING", "dockLeft")
assert(char.scale == 1, "scale restored")
assert(char.CloseButton.insets[1] == 0 and char.CloseButton.scale == 1, "close restored")
assert(tab.insets[1] == 0 and tab.insets[3] == 0, "tab insets restored")
assert(scroll.insets[1] == 0 and up.insets[1] == 0 and small.insets[1] == 0, "chrome insets restored")
assert(spell.insets[1] == 0, "grid button still stock")
assert(panelRight == nil, "panel right nil when disabled")
local scales = calls.SetScale
fire("FWT_SETTING", "dockLeft")
assert(calls.SetScale == scales, "restore is idempotent")

-- protected frame in combat: nothing touched, deferred
settings.dockLeft = true
local scaleCalls = calls.SetScale or 0
local hitCalls = calls.Hit or 0
lockdown = true
slots.left = char
char.shown = true
UpdateUIPanelPositions(char)
tick()
fire("FWT_SETTING", "dockLeft")
assert((calls.SetScale or 0) == scaleCalls, "no calls in combat")
assert((calls.Hit or 0) == hitCalls, "no hit growth in combat")
assert(queued["win:CharacterFrame"], "deferred to after combat")
lockdown = false
queued["win:CharacterFrame"]()
assert(char.scale > 1 and char.point[1] == "TOPLEFT", "applied after combat")
assert(tab.insets[3] == -14 and (calls.Hit or 0) > hitCalls, "tab hit after combat")
for _, fn in ipairs(timers) do fn() end
timers = {}

assert(panelRight, "panel right after combat")
for _, f in ipairs(created) do assert(f.template ~= "UIPanelCloseButton", "no extra close tab") end
blizzHide(char)
assert(not char.shown and panelRight == nil, "hide clears the panel right")
-- game menu is never touched (Log Out/Quit are protected), even when listed as a UIPanel
local menu = newFrame("GameMenuFrame", 300, 400)
_G.GameMenuFrame = menu
_G.UIPanelWindows.GameMenuFrame = { area = "center", pushable = 0 }
fire("ADDON_LOADED")
local closes = menuCloses
blizzShow(menu, "center")
assert(menuCloses == closes + 1, "game menu closes the micro menu")
assert(next(menu.hooks) == nil and menu.scale == 1 and menu.point[4] == 400, "game menu stock")
blizzHide(menu)

-- AddOns list: height sheet, then the floor once the frame is taller than the sheet allows
local addons = newFrame("AddonList", 500, 900)
_G.AddonList = addons
_G.UIPanelWindows.AddonList = { area = "center", pushable = 0 }
fire("ADDON_LOADED")
blizzShow(addons, "center")
s, left, top = leftSheet(500, 900)
assert(math.abs(addons.scale - s) < 1e-9, "addons sheet " .. addons.scale)
assert(math.abs(addons.point[5] + top / addons.scale) < 1e-9, "top inset")
addons.h = 1000
tick()
s = leftSheet(500, 1000)
assert(math.abs(addons.scale - s) < 1e-9, "refit after a size change " .. addons.scale)
blizzHide(addons)

-- side panel: the union width shares the 60% cap and the floor
lockdown = false
_G.UIPanelWindows.WorldMapFrame = { area = "left", pushable = 3, xoffset = 0, yoffset = 0, checkFit = 1 }
local map = newFrame("WorldMapFrame", 1098, 500)
map.left = 100
_G.WorldMapFrame = map
local side = newFrame("SidePanel", 370, 500)
side.right = 100 + 1098 + 370
map.children = { side }
fire("ADDON_LOADED")
side.shown = true
blizzShow(map)
assertMap(map, 1098, 500, 1468, "side panel")
assert(next(side.hooks) == nil, "no hooks on side panels")
local withSide = map.scale
side.shown = false
tick()
fire("FWT_SETTING", "windowScale")
assert(map.scale > withSide, "refit without the panel")
side.shown, side.right = true, 100 + 1098 + 800
fire("FWT_SETTING", "windowScale")
assertMap(map, 1098, 500, 1898, "wide side panel")
blizzHide(map)

-- popup: scale 1.3, centred on the screen
local popup = newFrame("StaticPopup1", 320, 200)
_G.StaticPopup1 = popup
fire("ADDON_LOADED")
popup:Show()
tick()
assert(popup.scale == 1.3, "popup scale")
local pt = popup.point
assert(pt[1] == "CENTER" and pt[3] == "CENTER" and pt[4] == 0 and pt[5] == 0, "popup anchor")

-- unprotected panel still docks in combat, but hit rects wait for AfterCombat
local plain = newFrame("PetStableFrame", 300, 320, false)
_G.PetStableFrame = plain
_G.UIPanelWindows.PetStableFrame = { area = "left", pushable = 0 }
local gtab = hitButton("PetStableFrameTab1", 70, 26, "CheckButton", plain)
plain.children = { gtab }
fire("ADDON_LOADED")
lockdown = true
blizzShow(plain)
assert(gtab.insets[1] == 0 and gtab.insets[3] == 0, "no hit growth in combat")
assert(queued["winhit:PetStableFrame"], "hit growth waits for AfterCombat")
assert(plain.scale > 1, "unprotected panel still docks in combat")
lockdown = false
queued["winhit:PetStableFrame"]()
assert(gtab.insets[1] == -4 and gtab.insets[3] == -14, "tab hit after combat")
assert(gtab.hits == nil and next(gtab.hooks) == nil, "no fields or hooks on the tab")
blizzHide(plain)

local beforeBags = menuCloses
shownBags[1] = true
tick()
assert(menuCloses == beforeBags + 1, "bags opening closes the micro menu")
tick()
assert(menuCloses == beforeBags + 1, "bags staying open does not re-close")
shownBags[1] = nil
tick()
local bagsClosed = menuCloses == beforeBags + 2
local beforeChar = menuCloses
blizzShow(char)
blizzHide(char)
assert(bagsClosed and menuCloses == beforeChar + 2, "closing bags or character dismisses the micro menu")

-- both phone sizes: height sheet, 60% union cap, dim, and the spellbook wheel exception
local function assertDock(frame, w, h, union, label)
	local scale, x, y = leftSheet(w, h, union)
	assert(math.abs(frame.scale - scale) < 1e-6, label .. " scale " .. tostring(frame.scale) .. " want " .. tostring(scale))
	assert(frame.point[1] == "TOPLEFT" and frame.point[2] == UIParent and frame.point[3] == "TOPLEFT", label .. " anchor")
	assert(math.abs(frame.point[4] - x / scale) < 1e-6, label .. " x")
	assert(math.abs(frame.point[5] + y / scale) < 1e-6, label .. " y")
	assert(math.abs(panelRight - (x + union * scale)) < 1e-6, label .. " right")
end

for _, wh in ipairs({ { 1472, 652 }, { 1734, 768 } }) do
	UIParent.w, UIParent.h = wh[1], wh[2]
	local label = wh[1] .. "x" .. wh[2]
	side.shown = false
	blizzShow(char)
	assertDock(char, 338, 424, 338, label .. " character")
	assert(char.scale * 424 <= (wh[2] - ns.Dp(20)) + 1e-6 or char.scale == FLOOR, label .. " height")
	dim = dimmer()
	assert(dim.shown and dim.texture.alpha == 0.45 and dim.mouse == false, label .. " dim")
	assert(wheelEl.alpha == 0.25 and hudEl.alpha == 0.25 and char.alpha == nil, label .. " hud fade")
	assert(sheetArg == true, label .. " sheet")
	blizzHide(char)
	blizzShow(book)
	assert(wheelEl.alpha == 1 and hudEl.alpha == 0.25, label .. " wheel stays for the spellbook")
	blizzHide(book)
	blizzShow(map)
	assertMap(map, 1098, 500, 1098, label .. " map")
	blizzHide(map)
	map.w = 600
	blizzShow(map)
	assertMap(map, 600, 500, 600, label .. " narrow map centred")
	assert(map.point[4] * map.scale > ns.Dp(10) + 1, label .. " narrow map is centred, not left-aligned")
	blizzHide(map)
	map.w = 1098
	side.shown, side.right = true, 100 + 1098 + 370
	blizzShow(map)
	assertMap(map, 1098, 500, 1468, label .. " union")
	blizzHide(map)
	side.shown = false
	assert(sheetArg == false and wheelEl.alpha == 1, label .. " sheet closed")
end
-- every shown top-level frame with a close button gets the big close, registered as a panel or not
UIParent.w, UIParent.h = 1472, 652
local finder = newFrame("LFGDialogLike", 400, 300)
local finderClose = hitButton("LFGDialogLikeCloseButton", 32, 32, "Button", finder)
finder.children = { newFrame("Body", 10, 10), finderClose }
local keyed = newFrame("KeyedWindow", 400, 300)
keyed.CloseButton = hitButton("KeyedClose", 24, 24, "Button", keyed)
local hiddenWin = newFrame("HiddenWindow", 400, 300)
hiddenWin.CloseButton = hitButton("HiddenClose", 24, 24, "Button", hiddenWin)
local ours = newFrame("ForeverywhereTouchThing", 100, 100)
ours.CloseButton = hitButton("OurClose", 24, 24, ours)
local bare = newFrame("BareFrame", 100, 100)
UIParent.children = { finder, keyed, hiddenWin, ours, bare }
for _, f in ipairs({ finder, keyed, ours, bare }) do f.shown = true end
tick()
assert(finderClose.scale == 1.5 and math.abs(finderClose.insets[1] - closeInset(finderClose, 1.5)) < 1e-6, "close found by its name on an unregistered window")
assert(keyed.CloseButton.scale == 1.5 and math.abs(keyed.CloseButton.insets[2] - closeInset(keyed.CloseButton, 1.5)) < 1e-6, "close found by its parentKey")
assert(hiddenWin.CloseButton.scale == 1 and ours.CloseButton.scale == 1, "hidden and our own frames are left alone")
assert(finderClose.hits == nil and next(finder.hooks) == nil, "no fields or hooks on Blizzard frames")
tick()
assert(finderClose.scale == 1.5, "a second scan does not grow it again")
hiddenWin.shown = true
tick()
assert(hiddenWin.CloseButton.scale == 1.5, "a window that shows later is picked up")

lockdown = true
local lateWin = newFrame("LateWindow", 100, 100)
lateWin.CloseButton = hitButton("LateClose", 24, 24, lateWin)
lateWin.CloseButton.protected, lateWin.shown = true, true
UIParent.children[#UIParent.children + 1] = lateWin
tick()
assert(lateWin.CloseButton.scale == 1, "a protected close button waits out combat")
lockdown = false
tick()
assert(lateWin.CloseButton.scale == 1.5, "grown after combat")

local tainted = newFrame("TaintedWindow", 200, 200)
local bad = newFrame("ForbiddenChild", 10, 10)
function bad:GetName() error("forbidden") end
local good = hitButton("XCloseButton", 24, 24, "Button", tainted)
tainted.children = { bad, good }
tainted.shown = true
UIParent.children[#UIParent.children + 1] = tainted
local forbiddenPrints = {}
local oldPrint = ns.Print
ns.Print = function(msg) forbiddenPrints[#forbiddenPrints + 1] = tostring(msg) end
tick()
ns.Print = oldPrint
assert(#forbiddenPrints == 0, "forbidden child skipped: " .. table.concat(forbiddenPrints, "; "))
assert(good.scale == 1.5, "XCloseButton still found")

settings.bigClose = false
fire("FWT_SETTING", "bigClose")
assert(finderClose.scale == 1 and finderClose.insets[1] == 0 and keyed.CloseButton.scale == 1 and lateWin.CloseButton.insets[1] == 0, "bigClose off restores every close button")
settings.bigClose = true

-- Mailbox with a letter open. OpenMailFrame sits on UIParent: 46 units right of the mailbox in WoW Forever and retail, at the
-- right edge of the wider InboxFrame in Blizzard's Classic file.
for _, classic in ipairs({ false, true }) do
	for frame in pairs(slots) do slots[frame] = nil end
	cutDepth = 0
	local mail, letter = _G.MailFrame or newFrame("MailFrame", 338, 424), _G.OpenMailFrame or newFrame("OpenMailFrame", 338, 424)
	local inbox = newFrame("InboxFrame", classic and 384 or 338, classic and 512 or 424)
	inbox.parent = mail
	local beside, gap = classic and inbox or mail, classic and 0 or 46
	letter.point = { "TOPLEFT", beside, "TOPRIGHT", gap, 0 }
	_G.MailFrame, _G.OpenMailFrame, _G.InboxFrame = mail, letter, inbox
	_G.UIPanelWindows.MailFrame = { area = "left", pushable = 0 }
	settings.winNpc, settings.dim = true, true
	fire("ADDON_LOADED")
	local pair = beside.w + gap + 338
	local function check(scale, label)
		local inset = ns.Cutout() + ns.Dp(10)
		assert(math.abs(mail.scale - scale) < 1e-9 and math.abs(letter.scale - scale) < 1e-9, (classic and "classic " or "forever ") .. label .. " scale " .. mail.scale .. " and " .. letter.scale .. " want " .. scale)
		assert(math.abs(mail.point[4] * scale - inset) < 1e-6, label .. " left inset")
		assert(math.abs(panelRight - (inset + 338 * scale)) < 1e-6, label .. " right edge")
		assert(dimmer().shown, label .. " dim")
		return inset + pair * scale
	end
	local function poll(label)
		tick()
		local before = calls.SetScale
		for _ = 1, 3 do tick() end
		assert(calls.SetScale == before, label .. " settles in one poll")
	end

	-- A wide phone: both fit at the sheet scale, so nothing changes.
	blizzShow(mail)
	local sheet = leftSheet(338, 424)
	check(sheet, "wide, closed")
	letter.shown = true
	poll("wide")
	assert(check(sheet, "wide, letter") <= UIParent.w, "wide phone already fits both")
	letter.shown = false
	poll("wide closed")
	check(sheet, "wide, closed again")

	-- Unfolded, 2448x1848.
	UIParent.w = 768 * 2448 / 1848
	fire("FWT_SCREEN")
	sheet = leftSheet(338, 424)
	check(sheet, "fold, closed")
	assert(ns.Dp(10) + pair * sheet > UIParent.w, "the sheet scale alone would cut the letter off")
	-- The letter's own scale can still be stock in the frame it opens.
	letter.shown, letter.scale = true, 1
	poll("fold")
	local fit = (UIParent.w - ns.Dp(10)) / pair
	assert(fit < sheet and check(fit, "fold, letter") <= UIParent.w + 1e-6, "both fit on the fold")
	-- Another letter, shown in the same frame.
	letter.shown = false
	letter.shown = true
	poll("fold, next letter")
	check(fit, "fold, next letter")
	letter.shown = false
	poll("fold closed")
	check(sheet, "fold, closed again")

	-- Too narrow for the floor: ending on the screen wins.
	UIParent.w, letter.shown = 500, true
	fire("FWT_SCREEN")
	assert(mail.scale < FLOOR and check((500 - ns.Dp(10)) / pair, "narrow, letter") <= 500 + 1e-6, "under the floor, still on the screen")
	letter.shown = false
	poll("narrow closed")
	check(leftSheet(338, 424), "narrow, closed keeps the floor")

	-- A secret width is unknown, and a letter someone else moved is not beside the mailbox.
	UIParent.w = 768 * 2448 / 1848
	fire("FWT_SCREEN")
	_G.issecretvalue = function(v) return v == "secret" end
	letter.shown, letter.w = true, "secret"
	poll("secret")
	check(sheet, "secret letter width")
	letter.w, letter.point[4] = 338, "secret"
	poll("secret offset")
	check(sheet, "secret letter offset")
	_G.issecretvalue, letter.point[4] = nil, gap
	letter.point[2] = UIParent
	poll("moved")
	check(sheet, "letter moved away")
	letter.point[2] = beside
	poll("back")
	check(fit, "letter back")

	-- In combat a protected mailbox waits.
	mail.protected, lockdown, letter.shown = true, true, false
	tick()
	assert(math.abs(mail.scale - fit) < 1e-9 and queued["win:MailFrame"], "waits for the end of combat")
	lockdown, mail.protected = false, false
	queued["win:MailFrame"]()
	check(sheet, "after combat")

	-- Docking off with a letter open: both back to stock.
	letter.shown = true
	poll("open again")
	settings.dockLeft = false
	fire("FWT_SETTING", "dockLeft")
	assert(mail.scale == 1 and letter.scale == 1 and panelRight == nil, "stock scale with docking off")
	settings.dockLeft = true
	fire("FWT_SETTING", "dockLeft")
	check(fit, "docking back on")
	letter.shown = false
	blizzHide(mail)
	assert(panelRight == nil and next(mail.hooks) == nil and next(letter.hooks) == nil and next(letter.attrs) == nil, "no hooks, no attributes, edge cleared")
	UIParent.w = 1664
end
-- Bottom tabs: buttons that hang below the window count in the height fit; a page that is taller than its window does not.
local function settles(label)
	tick()
	local before = calls.SetScale
	for _ = 1, 3 do tick() end
	assert(calls.SetScale == before, label .. " settles in one poll")
end
local function near(a, b, label) assert(math.abs(a - b) < 1e-6, label .. ": " .. tostring(a) .. " want " .. tostring(b)) end

slots, cutDepth = {}, 0
UIParent.w, UIParent.h = 1690, 768
settings.winBank = true
fire("FWT_SCREEN")
local bottomTab = hitButton("MerchantFrameTab1", 80, 32, "Button")
local shop, page = newFrame("MerchantFrame", 336, 444), newFrame("MerchantPage", 384, 512)
shop.top, shop.bottom, shop.left, bottomTab.bottom, page.bottom = 600, 156, 0, 600 - 475, 600 - 512
function page:GetObjectType() return "Frame" end
bottomTab.shown, page.shown, shop.children = false, true, { page, bottomTab }
_G.MerchantFrame, _G.UIPanelWindows.MerchantFrame = shop, { area = "left", pushable = 0 }
fire("ADDON_LOADED")
blizzShow(shop)
near(shop.scale, leftSheet(336, 444), "no tab: the window alone fills the height")
bottomTab.shown = true
settles("a tab that appears")
near(shop.scale, leftSheet(336, 475), "the tab counts")
assert(ns.Dp(10) + 475 * shop.scale <= 768 - ns.Dp(10) + 1e-6, "the tab ends above the bottom inset")
bottomTab.shown = false
settles("a tab that goes")
near(shop.scale, leftSheet(336, 444), "back to the full size")
bottomTab.shown = true
tick()

-- The app's Shift/Ctrl/Alt keys on the left edge: windows start right of them. Anywhere else, off or hidden: the old place.
local function startsAt(want, label) near(shop.point[4] * shop.scale, want, label) near(panelRight, want + 336 * shop.scale, label .. ", right edge") end
local old = ns.Dp(10)
startsAt(old, "keys off or hidden")
for _, case in ipairs({ { { ns.Dp(3), ns.Dp(33) }, ns.Dp(39), "at home" }, { { ns.Dp(50), ns.Dp(110) }, ns.Dp(116), "larger and a little inward" }, { { ns.Dp(60), ns.Dp(90) }, old, "moved inward" } }) do
	keys = case[1]
	fire("FWT_SCREEN")
	startsAt(case[2], "keys " .. case[3])
end
cutDepth = ns.Dp(36)
keys = { 0, ns.Dp(30) }
fire("FWT_SCREEN")
startsAt(cutDepth + old, "keys on the cutout itself leave the window where it was")
cutDepth, keys = 0, { ns.Dp(3), ns.Dp(33) }
fire("FWT_SCREEN")

-- Window scale: a share of the size that fits, applied to an open window at once; old and broken values are 100%.
local full = leftSheet(336, 475)
for _, case in ipairs({ { 1, 1 }, { 0.8, 0.8 }, { 0.7, 0.7 }, { 0.1, 0.7 }, { 1.15, 1 }, { 2.4, 1 }, { "x", 1 } }) do
	settings.windowScale = case[1]
	fire("FWT_SETTING", "windowScale")
	near(shop.scale, full * case[2], "window scale " .. tostring(case[1]))
	startsAt(ns.Dp(39), "window scale " .. tostring(case[1]))
	near(shop.point[5] * shop.scale, -ns.Dp(10), "same top")
end
settings.windowScale = 0.7
fire("FWT_SETTING", "windowScale")
settles("a smaller window")
near(bottomTab.insets[3], -14, "the tab keeps its larger hit area")
-- In combat a protected window waits.
shop.protected, lockdown, settings.windowScale = true, true, 1
fire("FWT_SETTING", "windowScale")
near(shop.scale, full * 0.7, "no change in combat")
lockdown, shop.protected = false, false
queued["win:MerchantFrame"]()
near(shop.scale, full, "applied after combat")
settings.windowScale = 0.7
blizzHide(shop)
-- A tall window stops where a unit is half a dp; loot keeps its 46 dp rows.
blizzShow(book)
near(book.scale, math.min(leftSheet(1600, 1100), math.max(ns.Dp(0.5), leftSheet(1600, 1100) * 0.7)), "tall window")
blizzHide(book)
_G.LootFrame, _G.LootButton1, _G.UIPanelWindows.LootFrame = loot, newFrame("LootButton1", 200, 41), { area = "left", pushable = 7 }
blizzShow(loot)
near(loot.scale, ns.Dp(46) / 41, "loot rows")
blizzHide(loot)
blizzShow(map)
near(map.scale, math.max(ns.Dp(0.5), 0.7 * math.min(768 * 0.9 / 500, (1690 - ns.Dp(16) - ns.Dp(39)) / 1098)), "the map follows the setting")
blizzHide(map)
settings.windowScale = 1

-- An icon popup beside its window: the pair ends on the screen, under the floor if it must, and the window grows back.
local bank, picker = newFrame("GuildBankFrame", 750, 428), newFrame("GuildBankPopupFrame", 525, 495)
bank.left, picker.right, picker.parent = 100, 100 + 1275, bank
_G.GuildBankFrame, _G.GuildBankPopupFrame, _G.UIPanelWindows.GuildBankFrame = bank, picker, { area = "doublewide", pushable = 0 }
fire("ADDON_LOADED")
UIParent.w = 852
fire("FWT_SCREEN")
blizzShow(bank)
near(bank.scale, FLOOR, "bank on the floor")
picker.shown = true
settles("popup")
near(bank.scale, (852 - ns.Dp(39)) / 1275, "popup fits")
assert(bank.scale < FLOOR and ns.Dp(39) + 1275 * bank.scale <= 852 + 1e-6, "under the floor, on the screen")
picker.shown = false
settles("popup closed")
near(bank.scale, FLOOR, "back to the normal size")
blizzHide(bank)
-- The equipment set popup sits under a page of the character window, and goes with that page while its own flag stays on.
local gear, gearPage = newFrame("GearManagerPopupFrame", 525, 495), newFrame("PaperDollFrame", 338, 424)
gear.parent, gearPage.shown, char.left, gear.right = gearPage, true, 0, 863
_G.GearManagerPopupFrame = gear
blizzShow(char)
local alone = char.scale
gear.shown = true
settles("equipment popup")
near(char.scale, (852 - ns.Dp(39)) / 863, "equipment popup fits")
gearPage.shown = false
settles("another page")
near(char.scale, alone, "another page: the normal size")
gear.shown = false
blizzHide(char)

-- A window wider than the floor allows ends on the screen: the enlarged spellbook.
book.w, book.h = 1154, 720
blizzShow(book)
near(book.scale, (852 - ns.Dp(39)) / 1154, "wide window under the floor")
blizzHide(book)

-- Debug Log: one line with the share and the scale a window ended up with, again only when the result changes.
local logged = {}
ns.debugOn, ns.Debug, ns.DebugBox = true, function(part, text) logged[#logged + 1] = part .. " " .. text end, function(f) return ("scale %.3f"):format(f:GetScale()) end
settings.windowScale = 0.8
blizzShow(shop)
for _ = 1, 5 do tick() end
fire("FWT_SCREEN")
assert(#logged == 1 and logged[1] == ("window MerchantFrame docked, size 80%%: scale %.3f"):format(shop.scale), "one line: " .. table.concat(logged, "; "))
settings.windowScale = 0.7
fire("FWT_SETTING", "windowScale")
assert(#logged == 2 and logged[2]:find("size 70%%: scale"), "a new size is a new line")
blizzHide(shop)
blizzShow(shop)
assert(#logged == 3, "opened again")
blizzHide(shop)
blizzShow(loot)
assert(logged[4]:find("^window LootFrame docked: scale"), "loot has no share: " .. tostring(logged[4]))
blizzHide(loot)
ns.debugOn = nil

-- Docking off: Blizzard's size, whatever the setting says.
settings.windowScale = 0.7
blizzShow(shop)
settings.dockLeft = false
fire("FWT_SETTING", "dockLeft")
assert(shop.scale == 1 and panelRight == nil, "stock size with docking off")
settings.dockLeft = true

-- What our own windows have to cover: the highest strata of the game's open ones; a popup stays above it.
assert(ns.WindowStrata() == "MEDIUM", "the shop: " .. tostring(ns.WindowStrata()))
shop.strata = "HIGH"
blizzShow(char)
assert(ns.WindowStrata() == "HIGH", "the highest of two")
blizzHide(shop)
assert(ns.WindowStrata() == "MEDIUM", "only open ones count")
popup.strata = "DIALOG"
popup:Show()
assert(ns.WindowStrata() == "MEDIUM", "not a popup")
blizzHide(char)
popup:Hide()
assert(ns.WindowStrata() == nil, "none open")

blizzHide(shop)

-- Bags.lua put the bags on the left (ns.bagsLeft): the Enchanting window keeps its size and goes to the right edge, at every shape and
-- Window scale. It says where it starts, once per change. Only that window, and it goes back when the flag does.
local prof = newFrame("ProfessionsFrame", 673, 594)
prof.attrs["UIPanelLayout-width"] = 750
_G.ProfessionsFrame, UIPanelWindows.ProfessionsFrame, settings.winSpells = prof, { area = "left" }, true
fire("ADDON_LOADED")
local docked, plainFire = 0, ns.Fire
ns.Fire = function(event, ...) if event == "FWT_DOCK_CHANGED" then docked = docked + 1 end plainFire(event, ...) end
local oldW, oldH = UIParent.w, UIParent.h
for _, wh in ipairs({ { 1706, 768 }, { 1365, 768 }, { 1024, 768 }, { 852, 768 } }) do
	for _, share in ipairs({ 1, 0.85, 0.7 }) do
		UIParent.w, UIParent.h, settings.windowScale = wh[1], wh[2], share
		local label = wh[1] .. " wide at " .. share
		blizzShow(prof)
		local size = prof.scale
		near(prof.point[4] * size, ns.LeftInset(), label .. ": left without the bags")
		ns.bagsLeft, docked = true, 0
		tick()
		near(prof.scale, size, label .. ": same size")
		near(prof.point[4] * size + 750 * size, wh[1] - ns.Dp(16), label .. ": ends at the right margin")
		near(ns.panelLeft, prof.point[4] * size, label .. ": its left edge")
		assert(ns.panelLeft > ns.LeftInset() + ns.Dp(16), label .. ": room for the bags")
		tick() tick()
		assert(docked == 1, label .. ": told once")
		ns.bagsLeft, ns.panelLeft = nil, nil
		tick()
		near(prof.point[4] * size, ns.LeftInset(), label .. ": left again")
		blizzHide(prof)
	end
end
UIParent.w, UIParent.h, ns.Fire, settings.windowScale = oldW, oldH, plainFire, 1
ns.bagsLeft = true
blizzShow(shop)
near(shop.point[4] * shop.scale, ns.LeftInset(), "no other window moves")
blizzHide(shop)
ns.bagsLeft = nil

-- ns.gearOpen (Bags.lua: an enchant waits for its item): the character screen, which no panel slot holds, docks on the left and the
-- Enchanting window goes off the screen, still shown. It comes back when the flag goes.
local charFrame = _G.CharacterFrame or char
settings.winCharacter = true
blizzShow(prof)
near(prof.point[4] * prof.scale, ns.LeftInset(), "docked")
ns.gearOpen = true
charFrame:Show()
tick()
near(charFrame.point[4] * charFrame.scale, ns.LeftInset(), "character screen on the left")
assert(prof:IsShown() and prof.point[4] * prof.scale >= UIParent.w, "off the screen, not hidden")
assert(panelRight and panelRight < UIParent.w, "the bags keep their room: the window away does not count")
charFrame:Hide()
ns.gearOpen = nil
tick()
near(prof.point[4] * prof.scale, ns.LeftInset(), "back in its place")
blizzHide(prof)
print("windows_spec ok")
