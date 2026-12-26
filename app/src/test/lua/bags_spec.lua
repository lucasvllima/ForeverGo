dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
-- Run from the repo root: /opt/homebrew/bin/lua app/src/test/lua/bags_spec.lua
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local function newFrame(w, h)
	local f = { w = w, h = h, scale = 1, points = {}, protected = false, visible = true, scripts = {} }
	function f:GetWidth() return self.w end
	function f:GetHeight() return self.h end
	function f:SetScale(s) self.scale = s end
	function f:ClearAllPoints() self.points = {} end
	function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
	function f:IsProtected() return self.protected end
	function f:IsCombinedBagContainer() return self.combined end
	function f:Raise() self.raised = true end
	function f:SetAllPoints() end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:Hide() self.visible = false end
	function f:IsShown() return self.visible end
	function f:GetRect() end
	function f:RegisterEvent() end
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:GetScale() return self.scale end
	function f:GetEffectiveScale() return 1 end
	function f:EnableMouse() end
	function f:SetFrameStrata() end
	function f:GetFrameStrata() return "MEDIUM" end
	function f:SetFrameLevel() end
	function f:GetFrameLevel() return 1 end
	function f:SetShown(on) self.visible = not not on end
	function f:SetHeight(h) self.h = h end
	return f
end

local lockdown, cvars, shown = false, { combinedBags = "0" }, {}
UIParent = newFrame(1664, 768)
local created = {}
local named = {}
function CreateFrame(_, name, _, template)
	local f = newFrame(0, 0)
	created[#created + 1] = f
	if name then named[name] = f end
	if template == "SecureActionButtonTemplate" then
		f.attrs, f.hooks = {}, {}
		function f:GetAttribute(k) return self.attrs[k] end
		function f:SetAttribute(k, v) assert(not lockdown, "attribute set in combat") self.attrs[k] = v end
		function f:HookScript(k, fn) self.hooks[k] = fn end
		function f:SetPoint(...) assert(not lockdown and select(2, ...) == UIParent, "anchored to UIParent, out of combat") self.points[#self.points + 1] = { ... } end
		function f:SetShown(on) assert(not lockdown, "shown in combat") self.visible = on end
	end
	return f
end
local drivers = {}
function RegisterStateDriver(f, state, rule) drivers[f] = state .. " " .. rule end
local cursorX, cursorY, now = 0, 0, 100
function GetCursorPosition() return cursorX, cursorY end
function GetTime() return now end
function InCombatLockdown() return lockdown end
function time() return os.time() end
function GetCVar(k) return cvars[k] end
function SetCVar(k, v) cvars[k] = v end
-- Like Blizzard's: the first call stores its list, so a call from addon code leaves a tainted field behind.
ContainerFrameSettingsManager = { GetBagsShown = function(self)
	self.bagsShown = self.bagsShown or shown
	return self.bagsShown
end }
ContainerFrameContainer = { ContainerFrames = shown }
local restored = 0
function UpdateContainerFrameAnchors() restored = restored + 1 end
local hook
function hooksecurefunc(_, fn) hook = fn end

local ns = {}
-- Core files from ForeverGo/, touch files from ForeverGo_Touch/.
local function load(name) assert(loadfile((name == "Settings.lua" and "app/src/test/lua/" or io.open(TOUCH .. name) and TOUCH or DIR) .. name))("ForeverGo", ns) end
load("Settings.lua")
load("Core.lua")
load("TouchCore.lua")

-- Two wheel buttons and a quick button, as Slotless.lua makes them (its own PreClick clears "type" for a tap that fills the slot).
local function slotButton(index, entry)
	local f = newFrame(40, 40)
	f.fwtIndex, f.fgEntry, f.attrs, f.hooks = index, entry, { type = "spell", spell = entry.id }, {}
	function f:GetAttribute(k) return self.attrs[k] end
	function f:SetAttribute(k, v) assert(not lockdown, "attribute set in combat") self.attrs[k] = v end
	function f:HookScript(k, fn) self.hooks[k] = fn end
	return f
end
-- Any rank has the profession's name, in the client's language: here not English, and not the base spell's ID.
local NAMES = { [7411] = "Verzauberkunst", [7412] = "Verzauberkunst", [3908] = "Schneiderei", [13262] = "Entzaubern", [1804] = "Schloss knacken", [6991] = "Tier füttern" }
-- The hand: the spell that waits for an item (nil: none), and whether the client calls it an enchant.
local hand, usable, casting, count = nil, true, nil, 1
C_Spell = {
	GetSpellName = function(id) return NAMES[id] end, IsSpellUsable = function() return usable end,
	TargetSpellIsEnchanting = function() return hand == "enchant" end, GetTargetSpellID = function() return tonumber(hand) or 0 end,
}
C_Item = { GetItemCount = function() return count end }
function SpellIsTargeting() return hand ~= nil end
function SpellCanTargetItem() return hand ~= nil and hand ~= "unit" end
function UnitCastingInfo() return casting end
Enum = { TradeskillRecipeType = { Enchant = 3 } }
local enchant = slotButton(1, { kind = "spell", id = 7412, name = "Enchanting" })
local tailor = slotButton(2, { kind = "spell", id = 3908, name = "Schneiderei" })
local quick = slotButton(nil, { kind = "spell", id = 7411, name = "Verzauberkunst" })
local disenchant = slotButton(3, { kind = "spell", id = 13262 })
local pickLock, feedPet = slotButton(4, { kind = "spell", id = 1804 }), slotButton(nil, { kind = "spell", id = 6991 })
local function itemButton(index, id)
	local f = slotButton(index, { kind = "item", id = id })
	f.attrs = { type = "item", item = "item:" .. id }
	return f
end
local stone, poison, unknown, potion = itemButton(5, 2862), itemButton(nil, 6947), itemButton(6, 99999), itemButton(7, 118)
local ownMacro = slotButton(8, { kind = "macro", id = "Stone" })
ownMacro.attrs = { type = "macro", macro = "Stone" }
ns.Slotless = { buttons = { enchant, tailor, quick, disenchant, pickLock, feedPet, stone, poison, unknown, potion, ownMacro }, Release = function() end }
ns.Buttons = { BAGS_MACRO = "/click AllBags LeftButton 1" }
ns.LeftInset = function() return 150 end
local slots, line = {}, 0
function GetUIPanel(key) return slots[key] end
C_TradeSkillUI = { GetBaseProfessionInfo = function() return { professionID = line } end }
load("Bags.lua")
ForeverGoDB = nil
ns.Fire("ADDON_LOADED", "ForeverGo")

local function near(a, b, msg) assert(math.abs(a - b) < 0.01, (msg or "") .. " got " .. tostring(a) .. " want " .. tostring(b)) end
local function bag()
	for i = 2, #shown do shown[i] = nil end
	shown[1] = newFrame(430, 330)
	shown[1].combined = true
	return shown[1]
end

assert(cvars.combinedBags == "0", "the addon never sets CVars (the app writes combinedBags to Config.wtf)")

-- 40 dp slot cap times bagScale inside it; width <= 46% of the screen (less beside a left sheet); height <= the sheet height.
local function sheetScale(w, h, panelRight)
	local W, H = ns.Screen()
	local top, bottom, gutter = ns.Dp(10), ns.Dp(10), ns.Dp(16)
	local cap = ns.Dp(40) / 37
	local s = math.min(cap, cap * ns.Get("bagScale"))
	if w > 0 and h > 0 then
		local room = W * 0.46
		if panelRight then room = math.min(room, W - panelRight - 2 * gutter) end
		s = math.min(s, (H - top - bottom) / h, room / w)
	end

	return s, top, gutter
end

local function assertRight(b, label)
	local s, top, gutter = sheetScale(b.w, b.h, ns.PanelRight())
	local point = b.points[1]
	near(b.scale, s, label .. " scale")
	assert(point[1] == "TOPRIGHT" and point[2] == UIParent and point[3] == "TOPRIGHT", label .. " anchor")
	assert(point[1] ~= "BOTTOMLEFT" and point[1] ~= "BOTTOMRIGHT", label .. " not a bottom dock")
	near(point[4], -gutter / s, label .. " x")
	near(point[5], -top / s, label .. " y")
	assert(point[5] < 0, label .. " top, not the bottom")
	local rightEdge = ns.Screen() + point[4] * b.scale
	local leftEdge = rightEdge - b.w * b.scale
	local panelRight = ns.PanelRight()
	if panelRight then assert(leftEdge >= panelRight + gutter - 0.05, label .. " overlaps the left sheet") end

	return leftEdge
end

-- Solo: top-right sheet. A 330-tall bag is clamped by the sheet height, not parked at the bottom.
local b = bag()
hook()
assertRight(b, "solo")
assert(not b.raised)

-- Beside a docked panel ending at 541: still top-right, and it stays clear of the panel.
b = bag()
ns.SetPanelRight(541)
assertRight(b, "beside")

-- Narrow gap (panel ends at 900): shrink so the 16 dp gap and the right inset both survive.
b = bag()
ns.SetPanelRight(900)
local leftEdge = assertRight(b, "narrow")
near(leftEdge, 900 + ns.Dp(16), "16 dp gap")
assert(b.scale < ns.Dp(40) / 37, "shrunk below the slot cap")

-- The bag slots are out (BagSlots.lua), left of the window: they too stay clear of the panel, of a reagent bag and of the screen's edge.
ns.BagSlotsSize = function() return 53, 219 end
b = bag()
hook()
near(ns.Screen() + b.points[1][4] * b.scale - (b.w + 53) * b.scale, 900 + ns.Dp(16), "the slots clear the panel")
ns.SetPanelRight(nil)
shown[2] = newFrame(200, 100)
hook()
assert(shown[2].points[1][2] == b and shown[2].points[1][4] == -11 - 53, "the reagent bag starts left of the slots")
b = bag()
b.h = 180
ns.char.bagPos = { right = 5000, top = 5000 }
hook()
near(-b.points[1][4] * b.scale, ns.Screen() - ns.Cutout() - (b.w + 53) * b.scale, "room on the left")
near(-b.points[1][5] * b.scale, select(2, ns.Screen()) - 219 * b.scale, "and below a small bag")
ns.char.bagPos, ns.BagSlotsSize = nil, nil

-- bagScale multiplies the 40 dp slot cap but never exceeds it.
ns.SetPanelRight(nil)
for i = 2, #shown do shown[i] = nil end
shown[1] = newFrame(80, 40)
shown[1].combined = true
ns.Set("bagScale", 2)
hook()
near(shown[1].scale, ns.Dp(40) / 37, "bagScale stays inside the 40 dp cap")
ns.Set("bagScale", 0.5)
hook()
near(shown[1].scale, ns.Dp(40) / 37 * 0.5, "bagScale multiplies the fitted slot")
ns.Set("bagScale", 1.5)

-- Separate bags stack downward from the top-right at the same scale.
shown[1] = newFrame(200, 100)
shown[2] = newFrame(200, 100)
hook()
assert(shown[1].points[1][1] == "TOPRIGHT", "column starts at the top-right")
assert(shown[1].points[1][1] ~= "BOTTOMLEFT" and shown[1].points[1][1] ~= "BOTTOMRIGHT", "column is not a bottom dock")
assert(shown[2].scale == shown[1].scale and shown[2].points[1][2] == shown[1] and shown[2].points[1][3] == "BOTTOMRIGHT")
assert(shown[2].points[1][1] == "TOPRIGHT", "stacked bag hangs from the one above")

-- Combat: protected frame in lockdown is untouched.
b = bag()
b.protected, lockdown = true, true
hook()
assert(#b.points == 0 and b.scale == 1, "no change in combat")
lockdown = false

-- Disabled: Blizzard's anchor function is not called from addon code, and the hook no longer places.
b = bag()
ns.Set("bags", false)
assert(restored == 0 and cvars.combinedBags == "0")
hook()
assert(#b.points == 0, "no placement when off")
ns.Set("bags", true)

-- The bag window is no Edit Mode element.
for _, d in ipairs(ns.Elements()) do assert(d.id ~= "bagwindow", "no bagwindow element") end

-- Drag handle: found by its OnMouseDown script; the poller by its OnUpdate.
local poller
for _, f in ipairs(created) do if f.scripts.OnUpdate then poller = f end end
local function handle()
	poller.scripts.OnUpdate(poller, 1)
	for _, f in ipairs(created) do if f.scripts.OnMouseDown and f.visible and f.window == shown[1] then return f end end
end
local function drag(h, dx, dy)
	cursorX, cursorY = 500, 400
	h.scripts.OnMouseDown(h)
	cursorX, cursorY = 500 + dx, 400 + dy
	if h.scripts.OnUpdate then h.scripts.OnUpdate(h, 0.016) end
	h.scripts.OnMouseUp(h)
end
b = bag()
hook()
local h = handle()
assert(h, "a handle follows the open window")
local s1 = b.scale
local startX = b.points[1][4]
drag(h, -100, -50)
local saved = ns.char.bagPos
near(saved.right, ns.Dp(16) + 100, "drag left grows the right offset")
near(saved.top, ns.Dp(10) + 50, "drag down grows the top offset")
near(b.points[1][4], -saved.right / s1, "window follows the drag")
local savedRight = saved.right

-- Reopen: hook restores the saved spot, even beside a docked panel.
ns.SetPanelRight(541)
b = bag()
hook()
near(b.points[1][4], -savedRight / b.scale, "reopen restores")
ns.SetPanelRight(nil)

-- Clamp: far past every edge stays fully on screen and right of the cutout.
b = bag()
hook()
h = handle()
drag(h, 5000, 5000)
local W, H = ns.Screen()
saved = ns.char.bagPos
assert(saved.right == 0 and saved.top == 0, "clamped to the top-right corner")
drag(h, -9000, -9000)
saved = ns.char.bagPos
near(saved.right, W - ns.Cutout() - b.w * b.scale, "left edge stops at the cutout")
near(saved.top, H - b.h * b.scale, "bottom edge stops at the screen bottom")

-- Double-tap the title strip: back to the default spot.
cursorX, cursorY = 500, 400
h.scripts.OnMouseDown(h) h.scripts.OnMouseUp(h)
now = now + 0.2
h.scripts.OnMouseDown(h) h.scripts.OnMouseUp(h)
assert(ns.char.bagPos == nil, "double-tap resets")
near(b.points[1][4], -ns.Dp(16) / b.scale, "default x again")
near(b.points[1][5], -ns.Dp(10) / b.scale, "default y again")
now = now + 5

-- Combat: no drag.
lockdown = true
drag(h, -50, -50)
lockdown = false
assert(ns.char.bagPos == nil, "no move in combat")

-- Both phone sizes, alone and beside a left sheet at 60% of the width.
for _, wh in ipairs({ { 1472, 652 }, { 1734, 768 } }) do
	UIParent.w, UIParent.h = wh[1], wh[2]
	local label = wh[1] .. "x" .. wh[2]
	ns.SetPanelRight(nil)
	b = bag()
	hook()
	assertRight(b, label .. " solo")
	assert(b.w * b.scale <= wh[1] * 0.46 + 0.01, label .. " bag sheet is at most 46% of the width")
	local panelRight = wh[1] * 0.6
	ns.SetPanelRight(panelRight)
	b = bag()
	hook()
	leftEdge = assertRight(b, label .. " beside")
	near(leftEdge, panelRight + ns.Dp(16), label .. " gap")
end

-- Enchanting from the spell wheel ------------------------------------------------------------------------------------------------
UIParent.w, UIParent.h = 1706, 768
ns.SetPanelRight(nil)
ns.Set("bags", true)
ProfessionsFrame = newFrame(673, 594)
ProfessionsFrame.visible = false
for i = #shown, 1, -1 do shown[i] = nil end
local theBags, casts, secureHides, cantOpen = { newFrame(430, 430) }, {}, 0, false
theBags[1].combined = true
local function setBags(on)
	for i, f in ipairs(theBags) do f.visible, shown[i] = on, f end
	if on then hook() end
end
setBags(false)
local charMoves = 0
-- SecureHandlers: the only way the addon may hide a bag frame, and only out of combat.
local ref
ns.Secure.SetFrameRef = function(_, label, f) assert(not lockdown, "frame ref in combat") ref = f end
ns.Secure.Execute = function(_, body)
	assert(not lockdown, "snippet in combat")
	local show = body:find("Show(true)", 1, true)
	assert(show or body:find("Hide(true)", 1, true), "no attribute written on the window")
	ref.visible = not not show
	if ref == CharacterFrame then charMoves = charMoves + 1 elseif not show then secureHides = secureHides + 1 end
end
local function bagsUp() return #ns.BagsShown() > 0 end
local function poll(seconds) now = now + (seconds or 0.1) poller.scripts.OnUpdate(poller, 1) end
-- Blizzard's ToggleCharacter("PaperDollFrame"), through the panel manager.
local function pressCharacter()
	if CharacterFrame.visible and PaperDollFrame.visible then CharacterFrame.visible, slots.left = false, nil return end
	CharacterFrame.visible, PaperDollFrame.visible, slots.left = true, true, CharacterFrame
end
-- A tap: PreClick, the secure action, PostClick.
local function tap(button)
	if button.hooks.PreClick then button.hooks.PreClick(button, "LeftButton") end
	local attrs = button.attrs
	if attrs.type == "macro" and attrs.macrotext then
		for text in attrs.macrotext:gmatch("[^\n]+") do
			if text == ns.Buttons.BAGS_MACRO then if not cantOpen then setBags(not bagsUp()) end
			elseif text == "/click CharacterMicroButton" then pressCharacter()
			elseif text == "/click ForeverGoEnchantPress" then created.clicked = named.ForeverGoEnchantPress.attrs.clickbutton
			else casts[#casts + 1] = text end
		end
	elseif attrs.type == "spell" then
		casts[#casts + 1] = attrs.spell
	end
	if button.hooks.PostClick then button.hooks.PostClick(button, "LeftButton") end
end
local function openWindow(skill) line, ProfessionsFrame.visible, slots.left = skill or 333, true, ProfessionsFrame poll() end
local function closeWindow() line, ProfessionsFrame.visible, slots.left = 0, false, nil poll() end
local function boxes()
	local s = theBags[1].scale
	return s, theBags[1].points[1]
end

-- The tap casts by name and presses the Bags button; the slot is a plain spell again after it.
tap(enchant)
assert(casts[1] == "/cast Verzauberkunst", "casts the profession in the client's language")
assert(bagsUp(), "the bags open with it")
assert(enchant.attrs.type == "spell" and enchant.attrs.spell == 7412 and enchant.attrs.macrotext == nil, "the slot is a spell again")
local s, point = boxes()
assert(point[1] == "TOPLEFT" and point[3] == "TOPLEFT", "bags on the left")
near(point[4] * s, 150, "right of the Shift/Ctrl/Alt keys")
-- The window comes (Windows.lua puts it right and says where it starts): the bags end before it.
openWindow()
assert(ns.bagsLeft, "still beside the window")
ns.panelLeft = 750
ns.SetPanelRight(1676)
s, point = boxes()
near(point[4] * s, 150, "still on the left")
assert(150 + 430 * s <= 750 - ns.Dp(16) + 0.01, "clear of the window")
-- With the bag slots out, those stand between the keys and the bags.
ns.BagSlotsSize = function() return 53, 219 end
ns.LayoutBags()
s, point = boxes()
near((point[4] - 53) * s, 150, "the slots start right of the keys")
assert(150 + (53 + 430) * s <= 750 - ns.Dp(16) + 0.01, "bags still clear of the window")
ns.BagSlotsSize = nil
ns.LayoutBags()
-- A drag would overwrite the player's own spot.
cursorX, cursorY = 500, 400
h = handle()
h.scripts.OnMouseDown(h) cursorX = 700 if h.scripts.OnUpdate then h.scripts.OnUpdate(h, 0.016) end h.scripts.OnMouseUp(h)
assert(ns.char.bagPos == nil, "no drag while beside the window")
now = now + 5
-- A second tap: the window is open, so it only casts, as before.
tap(enchant) assert(casts[2] == 7412 and bagsUp(), "a tap with the window open is the plain spell")
closeWindow()
assert(not bagsUp() and secureHides == 1, "closing the window closes the bags it opened")
assert(ns.bagsLeft == nil and ns.panelLeft == nil, "side given back")
ns.SetPanelRight(nil)
setBags(true) assert(select(2, boxes())[1] == "TOPRIGHT", "the usual place again") setBags(false)

-- The player's own spot is ignored meanwhile and comes back.
ns.char.bagPos = { right = 300, top = 90 }
tap(enchant) openWindow() assert(select(2, boxes())[1] == "TOPLEFT", "left, not the saved spot") closeWindow()
setBags(true) s, point = boxes() near(point[4] * s, -300, "the saved spot is back") setBags(false)
ns.char.bagPos = nil

-- Bags the player opened stay open and where they are.
setBags(true)
tap(enchant) openWindow()
assert(bagsUp() and select(2, boxes())[1] == "TOPRIGHT" and not ns.bagsLeft, "already open: left alone")
closeWindow() assert(bagsUp(), "and they stay open") setBags(false)
-- Closed and opened again by the player while the window is open: theirs now.
tap(enchant) openWindow() setBags(false) poll() setBags(true) poll() closeWindow()
assert(bagsUp() and not ns.bagsLeft and select(2, boxes())[1] == "TOPRIGHT", "reopened by the player: stay, usual place") setBags(false)

-- Another profession, a quick button, a slot that is being filled, controller mode: the plain spell.
local n = #casts
tap(tailor) assert(casts[n + 1] == 3908 and not bagsUp(), "Tailoring opens no bags")
tap(quick) assert(casts[n + 2] == 7411 and not bagsUp(), "only the wheel")
enchant.attrs.type = nil tap(enchant) assert(#casts == n + 2 and not bagsUp(), "a tap that fills the slot") enchant.attrs.type = "spell"
ns.SetSessionOff(true) tap(enchant) assert(casts[n + 3] == 7412 and not bagsUp(), "touch mode only") ns.SetSessionOff(false)

-- Tailoring's window is open: the tap switches it to Enchanting, with the bags.
openWindow(197) tap(enchant) assert(bagsUp(), "another profession's window is open") line = 333 poll() closeWindow() assert(not bagsUp())

-- The window never comes (the cast failed): the bags close again.
tap(enchant) poll(1) assert(bagsUp(), "still waiting") poll(3) assert(not bagsUp() and not ns.bagsLeft, "given up")

-- Combat: the tap is the plain spell, and nothing is closed until it ends.
n = #casts
lockdown = true tap(enchant) assert(casts[n + 1] == 7412 and not bagsUp(), "in combat: only the spell") lockdown = false
tap(enchant) openWindow() lockdown = true closeWindow() poll() assert(bagsUp(), "not closed in combat")
lockdown = false poll() assert(not bagsUp(), "closed after it")

-- Another window: usual places. One that is open when Enchanting closes may need the bags (merchant, trade).
slots.center = newFrame(300, 400)
tap(enchant) assert(bagsUp() and not ns.bagsLeft, "another window may be on the left") slots.center = nil
openWindow() assert(ns.bagsLeft, "it closed: side by side")
slots.center = newFrame(300, 400) poll() assert(not ns.bagsLeft and select(2, boxes())[1] == "TOPRIGHT", "it opened: usual place")
closeWindow() assert(bagsUp(), "left open for it") slots.center = nil setBags(false)

-- Docking off: the bags open, where they always do.
ns.Set("dockLeft", false) tap(enchant) openWindow() assert(bagsUp() and not ns.bagsLeft) closeWindow() assert(not bagsUp()) ns.Set("dockLeft", true)
-- The Bags button does nothing (its window rules): no error, nothing to close.
cantOpen = true local before = secureHides tap(enchant) openWindow() closeWindow() assert(secureHides == before) cantOpen = false

-- Separate bags: columns grow to the right and all of them stay between the keys and the window, on every width.
theBags = { newFrame(190, 260), newFrame(190, 260), newFrame(190, 340), newFrame(190, 260), newFrame(190, 340) }
for i = #shown, 1, -1 do shown[i] = nil end
for _, edge in ipairs({ 500, 750, 1000 }) do
	tap(enchant) openWindow()
	ns.panelLeft = edge ns.Fire("FWT_DOCK_CHANGED")
	local at = {}
	for i, f in ipairs(theBags) do
		local p = f.points[1]
		local x, y = 150 / f.scale, ns.Dp(10) / f.scale
		if i > 1 then x, y = at[p[2]].x + (p[3] == "TOPRIGHT" and p[2].w + p[4] or 0), at[p[2]].y + (p[3] == "BOTTOMRIGHT" and p[2].h + 4 or 0) end
		at[f] = { x = x, y = y }
		assert((x + f.w) * f.scale <= edge - ns.Dp(16) + 0.05, "bag " .. i .. " clear of the window at " .. edge)
		assert((y + f.h) * f.scale <= 768 + 0.05, "bag " .. i .. " on the screen at " .. edge)
	end
	closeWindow() assert(not bagsUp(), "every bag frame closed")
end
ns.SetPanelRight(nil)
for i = #shown, 1, -1 do shown[i] = nil end

-- Gear for a spell or item ---------------------------------------------------------------------------------------------------------
theBags = { newFrame(430, 430) }
theBags[1].combined = true
setBags(false)
CharacterFrame, PaperDollFrame, StaticPopup1 = newFrame(540, 600), newFrame(540, 600), newFrame(300, 100)
CharacterFrame.visible, StaticPopup1.visible = false, false
function CharacterFrame:IsMouseOver() return self.touched end
theBags[1].IsMouseOver = CharacterFrame.IsMouseOver
local function charUp() return CharacterFrame.visible end
local function both(label) assert(bagsUp() and charUp(), label .. ": bags and character screen open") end
local function none(label) assert(not bagsUp() and not charUp(), label .. ": both closed") end
local function closeChar() CharacterFrame.visible, slots.left = false, nil end
-- A tap whose cast brings the hand, as the client does inside the click.
local function tapHand(button, what)
	local post = button.hooks.PostClick
	button.hooks.PostClick = function(...) hand = what if post then post(...) end end
	tap(button)
	button.hooks.PostClick = post
	poll()
end
local function settle() hand, casting = nil, nil poll() poll(2) end

-- Disenchant: both windows, then the cast, by name; the slot is the plain spell again.
n = #casts
tapHand(disenchant, 13262)
both("Disenchant")
assert(casts[n + 1] == "/cast Entzaubern" and #casts == n + 1 and disenchant.attrs.type == "spell" and disenchant.attrs.macrotext == nil)
assert(select(2, boxes())[1] == "TOPRIGHT" and not ns.bagsLeft, "bags on the right")
-- It waits as long as the player does, and through the cast.
poll(60) both("still waiting")
hand, casting = nil, "Entzaubern" poll() poll(3) both("casting")
casting = nil poll() poll(1) both("a moment longer")
-- The next one before they close: the plain spell, nothing opens or closes.
local moves, hides = charMoves, secureHides
tapHand(disenchant, 13262) both("the next item")
assert(casts[#casts] == 13262 and charMoves == moves and secureHides == hides, "no flicker")
settle() none("done")

-- Cancelled at once, or the cast never came.
tapHand(disenchant, 13262) settle() none("cancelled")
tap(disenchant) poll() both("no hand yet") poll(1.1) none("no hand came")

-- Items, on the wheel and on a quick button. One that is used up, one that targets nothing.
tapHand(stone, "enchant") both("sharpening stone") assert(casts[#casts] == "/use item:2862" and stone.attrs.type == "item" and stone.attrs.item == "item:2862") settle() none("stone")
tapHand(poison, "enchant") both("poison on a quick button") settle() none("poison")
count = 0 tap(stone) none("none left") count = 1
usable = false tap(disenchant) none("not usable") usable = true
tap(potion) poll() none("a potion") assert(casts[#casts] ~= "/use item:118")

-- An item that is not on the list: the hand shows the character screen, and from then on a tap opens both.
tapHand(unknown, "enchant") assert(charUp() and not bagsUp(), "the first time without the bags") settle() none("unknown")
tapHand(unknown, "enchant") both("known now") settle()
-- The player's own macro keeps its tap.
tapHand(ownMacro, "enchant") assert(ownMacro.attrs.macro == "Stone" and charUp() and not bagsUp(), "macro") settle() none("macro")

-- Pick Lock and Feed Pet: the bags only. A key or a spell for a unit: nothing.
tapHand(pickLock, 1804) poll(5) assert(bagsUp() and not charUp(), "Pick Lock") settle() none("Pick Lock")
tapHand(feedPet, 6991) poll(5) assert(bagsUp() and not charUp(), "Feed Pet") settle() none("Feed Pet")
hand = "key" poll() none("key") hand = "unit" poll() none("unit") settle()

-- What the player had open stays; only the other one is ours.
setBags(true) poll() tapHand(disenchant, 13262) both("bags were open") settle() assert(bagsUp() and not charUp(), "the player's bags stay") setBags(false)
pressCharacter() poll() tapHand(disenchant, 13262) both("character screen was open") settle() assert(charUp() and not bagsUp(), "the player's character screen stays") closeChar()
-- Its reputation page was open: the gear page comes up, the window stays.
pressCharacter() PaperDollFrame.visible = false poll() tapHand(disenchant, 13262) assert(PaperDollFrame.visible) settle() assert(charUp(), "stays") closeChar() poll()
-- An item used from the bags: the game opens the character screen itself, with the hand.
setBags(true) poll() pressCharacter() hand = "enchant" poll() settle() assert(bagsUp() and not charUp(), "opened for the pick, closed after it") setBags(false)
-- Closed by the player while it waits: not opened again. Reopened: theirs.
tapHand(disenchant, 13262) closeChar() poll() poll() assert(not charUp(), "stays closed") pressCharacter() settle() assert(charUp() and not bagsUp(), "reopened by the player") closeChar() poll()
-- Touched after the pick: theirs. The pick itself, or an answer to the game's question, is no such touch.
tapHand(disenchant, 13262) theBags[1].touched = true ns.Fire("GLOBAL_MOUSE_DOWN") settle() none("the pick")
tapHand(disenchant, 13262) hand = nil StaticPopup1.visible = true poll() ns.Fire("GLOBAL_MOUSE_DOWN") poll(9) both("a question is open") StaticPopup1.visible = false settle() none("answered")
tapHand(disenchant, 13262) hand = nil poll() ns.Fire("GLOBAL_MOUSE_DOWN") poll(2) both("used meanwhile") theBags[1].touched = nil setBags(false) closeChar() poll()

-- Combat: the plain tap, nothing opens, nothing closes until it ends.
n = #casts
lockdown = true tapHand(disenchant, 13262) assert(casts[n + 1] == 13262) poll(5) none("in combat") settle() lockdown = false
tapHand(disenchant, 13262) lockdown = true settle() both("combat started") lockdown = false poll() none("after it")
tapHand(disenchant, 13262) lockdown, hand = true, nil theBags[1].touched = true ns.Fire("GLOBAL_MOUSE_DOWN") theBags[1].touched = nil lockdown = false poll(3) both("used in combat") setBags(false) closeChar() poll()
-- Closed in a fight and opened again by the player's keys: theirs, nothing closes after it.
tapHand(disenchant, 13262) lockdown = true setBags(false) closeChar() poll() setBags(true) pressCharacter() poll() lockdown = false settle()
both("reopened in combat") setBags(false) closeChar() poll()
lockdown = true pressCharacter() hand = "enchant" poll() lockdown = false poll() settle() assert(charUp(), "opened by the player in combat, a hand waiting") closeChar() poll()

-- Another window: the tap is the plain one. One that opens meanwhile keeps the bags.
for _, slot in ipairs({ "left", "center", "doublewide" }) do
	slots[slot] = newFrame(300, 400) tapHand(disenchant, 13262) none("beside another window") settle() slots[slot] = nil
end
tapHand(disenchant, 13262) slots.center = newFrame(300, 400) poll() assert(bagsUp() and not charUp(), "a merchant opened") slots.center = nil settle() setBags(false)
-- The loot of the item is no such window. A slot still holding a hidden window is free.
LootFrame = newFrame(200, 200)
tapHand(disenchant, 13262) hand, casting, slots.right = nil, "x", LootFrame poll() both("loot") slots.right = nil settle() none("loot")
slots.left = CharacterFrame tapHand(disenchant, 13262) both("hidden window in a slot") settle() none("hidden window in a slot")
ns.Book = { Right = function() return 500 end } tapHand(disenchant, 13262) none("our spellbook") settle() ns.Book = nil
ns.Hub = { IsOpen = function() return true end } tapHand(disenchant, 13262) none("the hub") settle() ns.Hub = nil
disenchant.attrs.type = nil tap(disenchant) poll() none("Edit Mode") disenchant.attrs.type = "spell"
ns.SetSessionOff(true) tapHand(disenchant, 13262) none("touch mode only") settle() ns.SetSessionOff(false)
-- Docked windows off: the press still opens both, in Blizzard's places; the snippet shows nothing it could not place.
ns.Set("dockLeft", false) tapHand(disenchant, 13262) both("docking off") settle() none("docking off") hand = "enchant" poll() none("no place") settle() ns.Set("dockLeft", true)
ns.Set("bags", false) tapHand(disenchant, 13262) both("bags layout off") settle() none("bags layout off") ns.Set("bags", true)
-- A saved bag position is used and kept.
ns.char.bagPos = { right = 300, top = 90 } tapHand(disenchant, 13262) s, point = boxes() near(point[4] * s, -300, "the saved spot") settle() assert(ns.char.bagPos.right == 300) ns.char.bagPos = nil

-- The Enchanting window, opened from the wheel with the bags on the left: the hand puts the character screen there and the bags back on
-- the right, the window (moved away by Windows.lua) comes back after it, the bags beside it again.
tap(enchant) openWindow() assert(ns.bagsLeft)
hand = "enchant" poll() both("an enchant waits") assert(ProfessionsFrame.visible and slots.left == ProfessionsFrame, "never hidden, its slot kept")
assert(ns.gearOpen and not ns.bagsLeft and select(2, boxes())[1] == "TOPRIGHT", "character screen left, bags right")
poll(30) both("still waiting")
hand, casting = nil, "enchant" poll() poll(1.6) assert(bagsUp() and not charUp() and not ns.gearOpen and ns.bagsLeft, "back in the window while it casts") casting = nil
moves = charMoves hand = "enchant" poll() both("the next enchant") settle() assert(charMoves == moves + 2)
hand = "enchant" poll() lockdown = true poll() assert(ns.gearOpen) CharacterFrame.visible = false poll() assert(not ns.gearOpen, "closed in combat: the window is back") lockdown = false settle()
closeWindow() none("the window closed")

-- A slot still holding the character screen we hid is no other window: the bags go beside the Enchanting window as ever.
slots.center = CharacterFrame tap(enchant) openWindow() assert(ns.bagsLeft, "a hidden window in a slot") closeWindow() none("closed with it") slots.center = nil

-- Opened any other way, with the bags closed: our button over its Enchant button presses that one and the bags.
local cover
for _, f in ipairs(created) do if f.attrs and f.attrs.type == "macro" then cover = f end end
local create, transaction = newFrame(80, 22), { type = 3 }
function create:IsVisible() return self.visible end
function create:IsEnabled() return not self.off end
function create:GetLeft() return self.left or 600 end
function create:GetBottom() return 40 end
-- Where the finger is, as the client measures it: the button's own rectangle, whatever lies over it.
function create:IsMouseOver()
	local x, y = GetCursorPosition()
	local left, bottom = self:GetLeft(), self:GetBottom()
	return x >= left and x <= left + self.w and y >= bottom and y <= bottom + self.h
end
function transaction:IsRecipeType(t) return self.type == t end
function transaction:GetEnchantAllocation() return self.item end
ProfessionsFrame.CraftingPage = { CreateButton = create, IsVisible = function() return true end, SchematicForm = { GetTransaction = function() return transaction end } }
poll() assert(not cover.visible, "no window")
openWindow() assert(cover.visible and cover.w == 80 and cover.h == 22 and cover.points[1][4] == 600 and cover.points[1][5] == 40, "over the button")
local combatParent = false
for _, rule in pairs(drivers) do combatParent = combatParent or rule == "visibility [combat] hide; show" end
assert(combatParent, "combat hides it")
local function tapCover(what) cursorX, cursorY, created.clicked = cover.points[1][4] + 40, cover.points[1][5] + 11, nil tapHand(cover, what) end
tapCover("enchant") assert(created.clicked == create, "presses Blizzard's button") both("enchant from the window") assert(not cover.visible, "gone while it waits")
settle() none("enchant from the window") assert(not ns.gearOpen and ProfessionsFrame.visible) poll() assert(cover.visible, "ready for the next one")
for _, case in ipairs({ { transaction, "type", 1 }, { transaction, "item", {} }, { create, "off", true }, { create, "visible", false } }) do
	local t, key, value = case[1], case[2], case[3]
	local old = t[key]
	t[key] = value poll() assert(not cover.visible, "not for " .. key) t[key] = old poll() assert(cover.visible)
end
setBags(true) poll() assert(not cover.visible, "bags open: Blizzard's own button") setBags(false)
-- Changed since the last look: a tap checks again. What lies under the finger is pressed, open bags are never closed by it.
poll() transaction.type = 1 tapCover() assert(created.clicked == create and not bagsUp(), "another recipe: its own Create, no bags") transaction.type = 3 settle()
poll() setBags(true) tapCover("enchant") assert(created.clicked == create and bagsUp(), "bags opened meanwhile stay open") settle() assert(bagsUp() and not charUp()) setBags(false)
poll() create.left = 900 tapCover() assert(not created.clicked and not bagsUp(), "the window moved: nothing") create.left = nil
poll() lockdown = true tapCover() assert(not created.clicked and not bagsUp(), "a fight began: nothing until it is gone") lockdown = false settle() assert(cover.visible)
-- The window closes while it waits, or after the hand was cancelled: both go, the window is not called back.
poll() tapCover("enchant") closeWindow() assert(not charUp() and not ns.gearOpen) none("window closed while it waits") settle() none("and after")
openWindow() tapCover("enchant") hand = nil poll() closeWindow() settle() none("cancelled, then the window closed")
openWindow() tapCover("enchant") slots.center = newFrame(300, 400) closeWindow() assert(bagsUp() and not charUp(), "a merchant keeps the bags")
slots.center = nil settle() setBags(false) openWindow() poll()

-- The debug log gets one line per opening on the bag slots, also when their file is missing.
setBags(false) poll()
local lines, debugWas = {}, ns.Debug
ns.DebugBox = function() return "box" end
ns.debugOn, ns.Debug = true, function(_, text) if text:find("^bag slots") then lines[#lines + 1] = text end end
setBags(true) for _ = 1, 9 do poll() end
assert(#lines == 1 and lines[1] == "bag slots: BagSlots.lua is not loaded", "once, and named")
ns.BagSlotsState = function() return "all of it" end
setBags(false) poll() setBags(true) for _ = 1, 9 do poll() end
assert(#lines == 2 and lines[2] == "bag slots: all of it", "again at the next opening")
ns.debugOn, ns.Debug, ns.BagSlotsState = nil, debugWas, nil
setBags(false) poll()

-- The list itself: the combined bag first, hidden frames left out, and Blizzard's own cache never written.
ContainerFrameCombinedBags = newFrame(430, 330)
shown[1], shown[2] = newFrame(200, 100), newFrame(200, 100)
shown[1].visible = false
local open = ns.BagsShown()
assert(#open == 2 and open[1] == ContainerFrameCombinedBags and open[2] == shown[2], "combined bag first, hidden bags skipped")
assert(ContainerFrameSettingsManager.bagsShown == nil, "Blizzard's bag list is never written from addon code")

print("bags_spec ok")
