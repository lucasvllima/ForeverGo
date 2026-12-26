-- Run from the repo root: lua app/src/test/lua/hubsettings_spec.lua
-- Hub pages Windows/HUD, Feel, App link: pages register, rows bind to ns.Get/Set, parent greying, app keys read-only, save.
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
local reloads = 0
function ReloadUI() reloads = reloads + 1 end
unpack = unpack or table.unpack

local ns = { WindowStrata = function() end }
-- Core files from ForeverGo/, touch files from ForeverGo_Touch/.
local function load(name) assert(loadfile((name == "Settings.lua" and "app/src/test/lua/" or io.open(TOUCH .. name) and TOUCH or DIR) .. name))("ForeverGo", ns) end
for _, name in ipairs({ "Settings.lua", "Core.lua", "TouchCore.lua", "Control.lua", "Options.lua", "Hub.lua" }) do load(name) end
ForeverGoDB, ForeverGoCharDB = nil, nil
ns.Fire("ADDON_LOADED", "ForeverGo")
local Hub = ns.Hub

-- Every row a page builds through the real widgets, by its key, or label for Info, Button and Section.
local rows = {}
local addPage = Hub.AddPage
function Hub.AddPage(id, spec)
	local build = spec.build
	rows[id] = {}
	spec.build = function(page, ui)
		local spy = {}
		for name, fn in pairs(ui) do
			spy[name] = function(a, b, ...)
				local row = fn(a, b, ...)
				rows[id][a] = row
				row.args = { name, a, b, ... }
				return row
			end
		end
		build(page, spy)
	end
	addPage(id, spec)
end
load("HubSettings.lua")

local function open(id)
	assert(Hub.Open(id), "opens " .. id)
	return rows[id]
end

-- Windows/HUD: rows bind to ns.Get/Set, steppers take Options.lua ranges, children grey under every master above them.
local w = open("windows")
for _, key in ipairs({ "dockLeft", "windowScale", "winBank", "bags", "bagScale", "hudTracker", "questBox", "hudUnitFrames", "chatPreviewLines" }) do assert(w[key], "windows row " .. key) end
-- Window scale reads in percent of the size that fits: 70 to 100, 100 by default.
local scaleRow = w.windowScale
assert(scaleRow.kind == "stepper" and scaleRow.args[4].min == 70 and scaleRow.args[4].max == 100 and scaleRow.value.text == "100%", "window scale range " .. tostring(scaleRow.value.text))
assert(not scaleRow.plus.enabled, "100% is the largest")
for _ = 1, 8 do scaleRow.minus:Click() end
assert(scaleRow.value.text == "70%" and math.abs(ns.Get("windowScale") - 0.7) < 1e-9 and not scaleRow.minus.enabled, "down to 70%")
for _ = 1, 8 do scaleRow.plus:Click() end
assert(scaleRow.value.text == "100%" and ns.Get("windowScale") == 1, "and back")
-- /fgo scale: the same percent; the older way to type it (1 to 2.4) is 100%.
for _, case in ipairs({ { "80", 0.8 }, { "10", 0.7 }, { "300", 1 }, { "1.4", 1 }, { "0.75", 0.75 }, { "100", 1 } }) do
	SlashCmdList.FTUI("scale " .. case[1])
	assert(math.abs(ns.Get("windowScale") - case[2]) < 1e-9, "/fgo scale " .. case[1] .. " gave " .. tostring(ns.Get("windowScale")))
end
w.winBank:Click()
assert(ns.Get("winBank") == false and ns.IsDirty(), "toggle sets the key")
w.dockLeft:Click()
Hub.Refresh()
assert(ns.Get("dockLeft") == false and not w.winBank:IsEnabled() and not w.dimAlpha.plus.enabled, "dockLeft off greys its tree")
w.dockLeft:Click()
w.dim:Click()
Hub.Refresh()
assert(w.winBank:IsEnabled() and not w.dimAlpha.plus.enabled and w.dimAlpha.label.fontObject == "GameFontDisable", "dim off greys only dim strength")
w.dim:Click()
w.hud:Click()
Hub.Refresh()
assert(not w.questBox:IsEnabled() and w.hudUnitFrames:IsEnabled(), "questBox greys through hudTracker under hud")
w.hud:Click()
Hub.Refresh()
assert(w.questBox:IsEnabled(), "hud on again")
w.bagScale.plus:Click()
assert(math.abs(ns.Get("bagScale") - 1.55) < 1e-9, "stepper sets the key: " .. tostring(ns.Get("bagScale")))

-- Feel: launch CVar keys are editable and say when they apply; haptics is the app's.
local f = open("feel")
assert(f.autoLoot.kind == "toggle" and f.autoLoot.desc.text == "Applies next time the game starts", "launch key note")
assert(f.touchStyle.desc.text ~= "Applies next time the game starts", "live key has no launch note")
f.autoLoot:Click()
assert(ns.Get("autoLoot") == false and ns.db.settings.at.autoLoot, "shared key stamped")
ns.Set("bags", false)
Hub.Refresh()
assert(not f.combinedBags:IsEnabled(), "combined bags greys with bags")
ns.Set("bags", true)
assert(f.haptics.kind == "info", "haptics read-only")

-- App link: read-only, every app-owned key shown with its value but kbSwipe, whose choice in the app is more than On or Off; Save & reload only when dirty and out of combat.
local a = open("app")
local shown = {}
for _, row in pairs(a) do if row.kind == "info" then shown[row.args[2]] = row end end
local appCount, infoCount = 0, 0
for _, owner in pairs(ns.OWNER) do if owner == "app" then appCount = appCount + 1 end end
for _, row in pairs(shown) do if row.desc.text:find("Touch controls") then infoCount = infoCount + 1 end end
assert(not shown["Keyboard swipe"], "no On or Off for a choice of taps and buttons")
assert(infoCount == appCount - 1, "one read-only row per app key: " .. infoCount .. " vs " .. appCount)
assert(shown["Movement stick"].value.text == "On" and shown["UI mode"].value.text == "auto", "app values")
for _, row in pairs(a) do assert(row.kind ~= "toggle" and row.kind ~= "stepper" and row.kind ~= "choice", "nothing editable on App link") end
assert(ns.Set("stick", false) == false, "app key refused")

local saveRow = a["Save & reload"]
ns.Dirty(false)
Hub.Refresh()
assert(not saveRow.button.enabled and shown.Changes.value.text == "All saved", "clean: save off")
ns.Dirty(true)
Hub.Refresh()
assert(saveRow.button.enabled and shown.Changes.value.text == "Not saved yet", "dirty: save on")
lockdown = true
saveRow.button:Click()
assert(reloads == 0, "no reload in combat")
lockdown = false
local asked, accept
ns.Confirm = function(text, onAccept) asked, accept = text, onAccept end
saveRow.button:Click()
assert(asked and accept == ReloadUI and reloads == 0, "save asks first: the confirm's secure /reload button takes the tap (ReloadUI is forbidden to addons)")
io.write("hubsettings_spec ok\n")
