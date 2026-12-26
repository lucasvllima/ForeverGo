-- Run from the repo root: /opt/homebrew/bin/lua app/src/test/lua/hubwheel_spec.lua
-- Hub Spellwheel page: each stepper reads Wheel.GetGeo and writes its own key through Wheel.SetGeo within Wheel.LIMITS, a refusal
-- keeps the value and shows why, the link toggle switches one size stepper for two, Reset calls ResetGeo.
dofile("app/src/test/lua/guard.lua")
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local noop = function() end
local made = {}
local frame
local methods = {
	Show = function(self) self.shown = true end,
	Hide = function(self) self.shown = false end,
	IsShown = function(self) return self.shown end,
	SetShown = function(self, v) self.shown = not not v end,
	SetScript = function(self, k, fn) self.scripts[k] = fn end,
	SetSize = function(self, w, h) self.w, self.h = w, h end,
	SetHeight = function(self, h) self.h = h end,
	SetWidth = function(self, w) self.w = w end,
	GetHeight = function(self) return self.h or 0 end,
	GetWidth = function(self) return self.w or 0 end,
	SetText = function(self, t) self.text = t end,
	GetText = function(self) return self.text end,
	SetFontObject = function(self, f) self.fontObject = f end,
	SetEnabled = function(self, v) self.enabled = not not v end,
	IsEnabled = function(self) return self.enabled ~= false end,
	LockHighlight = function(self) self.lit = true end,
	UnlockHighlight = function(self) self.lit = false end,
	SetVerticalScroll = function(self, y) self.scroll = y end,
	GetVerticalScroll = function(self) return self.scroll or 0 end,
	SetPoint = function(self, ...) self.point = { ... } end,
	GetTexCoord = function() return 0, 0, 0, 1, 1, 0, 1, 1 end,
	GetFrameLevel = function() return 1 end,
	IsMouseOver = function() return false end,
	Click = function(self) self.scripts.OnClick(self) end,
}
local function create() return frame() end
frame = function(template)
	local f = setmetatable({ shown = true, scripts = {}, template = template }, {
		__index = function(_, k)
			if methods[k] then return methods[k] end
			if type(k) ~= "string" or not k:find("^%u") then return nil end
			if k:find("^Create") then return create end
			return noop
		end,
	})
	if template == "SettingsFrameTemplate" then
		f.Bg, f.NineSlice, f.ClosePanelButton = frame(), frame(), frame()
		f.NineSlice.Text = frame()
	end
	if template == "InsetFrameTemplate" then f.Bg = frame() end
	return f
end

function CreateFrame(kind, name, parent, template)
	local f = frame(template)
	f.kind, f.name, f.parent = kind, name, parent
	made[#made + 1] = f
	return f
end
local lockdown, prints, timers = false, {}, {}
function InCombatLockdown() return lockdown end
function time() return os.time() end
function print(msg) prints[#prints + 1] = msg end
function GetCursorPosition() return 0, 0 end
C_Timer = { After = function(t, fn) if t == 0 then fn() else timers[#timers + 1] = fn end end }
SlashCmdList = {}
UIParent = frame()
UIParent.h, UIParent.w = 768, 1664
UIParent.GetEffectiveScale = function() return 1 end
function ClearOverrideBindings() end
function SetOverrideBindingClick() end
function GetCVar() end

local ns = { WindowStrata = function() end }
-- Core files from ForeverGo/, touch files from ForeverGo_Touch/.
local function load(name) assert(loadfile((name == "Settings.lua" and "app/src/test/lua/" or io.open(TOUCH .. name) and TOUCH or DIR) .. name))("ForeverGo", ns) end
for _, name in ipairs({ "Settings.lua", "Core.lua", "TouchCore.lua", "Control.lua", "Options.lua", "Hub.lua" }) do load(name) end

-- A fake Wheel API with limits unlike the real ones, so the page must read them from LIMITS.
local geo = { mainSize = 64, innerSlot = 32.4, outerSlot = 32.4, linkSlots = true, innerN = 5, outerN = 7, innerGap = 24.8, rowGap = 19.6,
	arcStart = 164, arcSpan = 126, pages = 4, scale = 1 }
local calls, refuse, resets = {}, nil, 0
local syncs, syncRefuse = 0, nil
ns.Wheel = {
	CanUndo = function() return false end,
	LIMITS = { mainSize = { 50, 70, 4 }, innerSlot = { 30, 34, 0.8 }, outerSlot = { 30, 34, 0.8 }, innerN = { 3, 5, 1 }, outerN = { 0, 7, 1 },
		innerGap = { 4, 40, 0.4 }, rowGap = { 4, 40, 0.4 }, arcStart = { 140, 200, 2 }, arcSpan = { 90, 150, 2 }, pages = { 1, 4, 1 },
		scale = { 0.6, 1.4, 0.05 } },
	GetGeo = function()
		local copy = {}
		for k, v in pairs(geo) do copy[k] = v end
		return copy
	end,
	SetGeo = function(partial)
		calls[#calls + 1] = partial
		if refuse then return false, refuse end
		for k, v in pairs(partial) do geo[k] = v end
		return true, geo
	end,
	ResetGeo = function() resets = resets + 1 end,
	SyncBars = function()
		syncs = syncs + 1
		if syncRefuse then return false, syncRefuse end
		return true
	end,
}
load("HubWheel.lua")
ForeverGoDB, ForeverGoCharDB = nil, nil
ns.Fire("ADDON_LOADED", "ForeverGo")
local Hub = ns.Hub

local function near(a, b) return math.abs(a - b) < 1e-9 end
-- The newest row with this label (a rebuilt page makes new rows).
local function row(label)
	for i = #made, 1, -1 do
		local f = made[i]
		if f.label and f.label.text == label then return f end
	end
end
local function only(partial, key, v)
	local n = 0
	for _ in pairs(partial) do n = n + 1 end
	return n == 1 and (partial[key] == v or type(v) == "number" and near(partial[key], v))
end

assert(Hub.Open("wheel"), "opens")
local hub
for _, f in ipairs(made) do if f.name == "ForeverGoHub" then hub = f end end
assert(hub.NineSlice.Text.text == "ForeverGo · Spellwheel", "page title")
assert(hub.hint.text:find("after combat"), "combat hint")

-- Each stepper: + writes the next step of its own key on the LIMITS grid (64 + 4 snaps to 50 + 5 * 4).
local steps = {
	{ "Main button size", "mainSize", 70, "64 dp" },
	{ "Spell button size", "innerSlot", 32.4 + 0.8, "32 dp" },
	{ "Inner row buttons", "innerN", 5, "5" },
	{ "Outer row buttons", "outerN", 7, "7" },
	{ "Main to inner row", "innerGap", 25.2, "25 dp" },
	{ "Between rows", "rowGap", 20, "20 dp" },
	{ "Arc start", "arcStart", 166, "164°" },
	{ "Arc span", "arcSpan", 128, "126°" },
	{ "Pages", "pages", 4, "4" },
}
for _, s in ipairs(steps) do
	local label, key, want, shown = s[1], s[2], s[3], s[4]
	local r = assert(row(label), label)
	assert(r.value.text == shown, label .. " shows " .. tostring(r.value.text))
	local before = #calls
	r.plus:Click()
	if want == geo[key] and #calls == before then
		assert(not r.plus.enabled, label .. " plus off at max")
	else
		assert(only(calls[#calls], key, want), label .. " -> SetGeo " .. key)
	end
end
row("Inner row buttons").minus:Click()
assert(only(calls[#calls], "innerN", 4), "inner count down")
row("Outer row buttons").minus:Click()
assert(only(calls[#calls], "outerN", 6), "outer count down")

-- Limits: at LIMITS max the plus greys; the min greys the minus.
geo.mainSize = 70
Hub.Refresh()
assert(not row("Main button size").plus.enabled and row("Main button size").minus.enabled, "mainSize max from LIMITS")
geo.outerN = 0
Hub.Refresh()
assert(not row("Outer row buttons").minus.enabled, "outerN min 0")

-- Cluster scale is a percent of the place scale.
local scale = row("Cluster scale")
assert(scale.value.text == "100%", "scale shows " .. tostring(scale.value.text))
scale.plus:Click()
assert(only(calls[#calls], "scale", 1.05), "scale -> 1.05")
assert(scale.value.text == "105%", "scale 105%")

-- Refusal: the value stays and the reason shows red under the label.
refuse = "Rows would overlap (2 dp)"
local gap = row("Between rows")
local was = gap.value.text
gap.minus:Click()
assert(gap.value.text == was and gap.desc.text == refuse and gap.desc.fontObject == "GameFontRed", "refusal shown")
assert(gap.minus.enabled, "a refusal does not lock the stepper")
refuse = nil
gap.plus:Click()
assert(gap.desc.text == "Gap, edge to edge", "reason clears on the next good step")

-- Unlinking shows one stepper per row; linking goes back to one.
row("Same size for both rows"):Click()
assert(only(calls[#calls], "linkSlots", false), "link off")
local inner, outer = row("Inner row size"), row("Outer row size")
assert(inner and outer and inner.shown ~= false, "two size steppers")
outer.plus:Click()
assert(calls[#calls].outerSlot and not calls[#calls].innerSlot, "outer stepper -> outerSlot")
-- A refused link change leaves the page and prints why.
refuse = "Rows would overlap"
row("Same size for both rows"):Click()
assert(not geo.linkSlots and row("Same size for both rows").enabled ~= false, "refused link keeps the toggle live")
refuse = nil
row("Same size for both rows"):Click()
assert(geo.linkSlots and row("Spell button size"), "linked again")

-- Display toggles keep their settings keys; the Spellwheel toggle is the shared key.
row("Hide inner row with no target"):Click()
assert(ns.Get("wheelFold") == true, "wheelFold")
row("Hide outer row with no target"):Click()
assert(ns.Get("wheelRow3Hide") == false, "wheelRow3Hide")
row("Show empty slots faintly"):Click()
assert(ns.Get("wheelEmptyFade") == false, "wheelEmptyFade")
assert(ns.Get("wheelShadow") == true, "background shadow on by default")
row("Background shadow"):Click()
assert(ns.Get("wheelShadow") == false, "wheelShadow off")
row("Action bars"):Click()
assert(ns.Get("wheel") == false, "wheel off")
assert(row("Lock wheel and quick buttons"), "lockButtons toggle")
assert(ns.Get("wheelHoldMove") == true, "hold to move by default")
row("Hold to move wheel spells"):Click()
assert(ns.Get("wheelHoldMove") == false, "outward drag available")
assert(ns.Get("lockButtons") == false, "lock off by default")
row("Lock wheel and quick buttons"):Click()
assert(ns.Get("lockButtons") == true, "lockButtons on")

-- Sync: asks first, copies on accept only, says how it went (combat may have started under the dialog).
CANCEL = "Cancel"
local syncButton
for _, f in ipairs(made) do if f.text == "Sync from Action Bars" then syncButton = f end end
syncButton:Click()
local confirm
for _, f in ipairs(made) do if f.name == "ForeverGoConfirm" then confirm = f end end
assert(confirm.shown and confirm.text.text:find("^Copy the spells on your action bars") and syncs == 0, "asks, copies nothing yet")
assert(confirm.yes.text == "Sync" and confirm.no.text == "Cancel", "Sync / Cancel")
confirm.no:Click()
assert(not confirm.shown and syncs == 0, "cancel copies nothing")
syncButton:Click()
confirm.yes:Click()
assert(syncs == 1 and not confirm.shown and prints[#prints]:find("Spellwheel synced from your action bars", 1, true), "accept syncs once")
syncRefuse = "Sync after combat"
syncButton:Click()
confirm.yes:Click()
assert(syncs == 2 and prints[#prints]:find(syncRefuse, 1, true), "a refusal prints why")

-- Reset.
local resetButton
for i = #made, 1, -1 do if made[i].text == "Reset wheel" then resetButton = made[i] break end end
resetButton:Click()
assert(resets == 1 and Hub.IsOpen(), "reset")
io.write("hubwheel_spec ok\n")
