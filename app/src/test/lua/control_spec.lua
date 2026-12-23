-- Run from the repo root: /opt/homebrew/bin/lua app/src/test/lua/control_spec.lua
dofile("app/src/test/lua/guard.lua")
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local lockdown, cvars, binds, clears, scripts = false, { InputDeviceInterfaceStyle = "1" }, {}, {}, {}
local function newFrame(name)
	local f = { name = name, attrs = {}, shown = true }
	function f:SetScript(k, fn) scripts[name or "?"] = scripts[name or "?"] or {}; scripts[name or "?"][k] = fn end
	function f:RegisterEvent() end
	function f:RegisterForClicks() end
	function f:SetAttribute(k, v) self.attrs[k] = v end
	function f:SetShown(v) self.shown = v end
	function f:IsProtected() return false end
	function f:SetParent(p) self.parent = p end
	function f:ClearAllPoints() self.points = {} end
	function f:SetPoint(...) self.points = self.points or {}; table.insert(self.points, { ... }) end
	function f:SetAllPoints(t) self.allPoints = t end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:SetFrameLevel(l) self.level = l end
	function f:GetFrameLevel() return self.level or 1 end
	return f
end
function CreateFrame(_, name) return newFrame(name) end
function InCombatLockdown() return lockdown end
function time() return os.time() end
function GetCVar(k) return cvars[k] end
function SetCVar(k, v) cvars[k] = tostring(v) end
function ClearOverrideBindings(o) clears[o] = true; binds[o] = {} end
function SetOverrideBinding(o, _, key, action) binds[o][key] = action end
function SetOverrideBindingClick(o, _, key, btn, cmd) binds[o][key] = btn .. ":" .. tostring(cmd) end
function GetBindingAction(key) return nil end
Enum = { InputDeviceInterfaceType = { Mkb = 0, Gamepad = 1 } }
SlashCmdList = {}
UIParent = newFrame("UIParent")
UIParent.GetHeight = function() return 768 end
UIParent.GetWidth = function() return 1664 end
function hooksecurefunc() end
function print() end

local ns = {}
-- Core files from ForeverGo/, touch files from ForeverGo_Touch/.
local function load(name) assert(loadfile((name == "Settings.lua" and "app/src/test/lua/" or io.open(TOUCH .. name) and TOUCH or DIR) .. name))("ForeverGo", ns) end
ForeverGoAppSettings = nil
load("Settings.lua")
load("Core.lua")
load("TouchCore.lua")
load("Control.lua")
load("ForeverGo.lua")
ForeverGoDB = nil
ns.Fire("ADDON_LOADED", "ForeverGo")
assert(ns.Get("touch"), "touch app settings")
ns.Fire("PLAYER_LOGIN")

local ctlOwner, owner
for o, list in pairs(binds) do
	if list["CTRL-SHIFT-;"] then ctlOwner = o else owner = o end
end
local ctl = binds[ctlOwner]
assert(ctl["CTRL-SHIFT-;"] == "ForeverywhereTouchCtl:SESSION_TOUCH" and ctl["CTRL-SHIFT-'"] == "ForeverywhereTouchCtl:SESSION_PAD"
	and ctl["CTRL-SHIFT-."] == "ForeverywhereTouchCtl:RESYNC", "ctl chords bound")
assert(ctl["CTRL-SHIFT-/"] == "ForeverGoReload:LeftButton", "RELOAD clicks the secure /reload button: ReloadUI is forbidden to addon code")

-- Only USE and AUTORUN remain; slot and utility chords are not bound.
local use = binds[owner]
assert(use["CTRL-SHIFT-F1"] == "INTERACTTARGET" and use["CTRL-SHIFT-F3"] == "TOGGLEAUTORUN", "use + autorun")
local count = 0
for _ in pairs(use) do count = count + 1 end
assert(count == 2, "only two bindings, got " .. count)
assert(cvars.GamePadEnable == nil, "GamePadEnable is Config.wtf")

local click = scripts.ForeverywhereTouchCtl.OnClick

-- Pad session: ctl chords survive, USE/AUTORUN cleared, style -> Gamepad, secure header hidden.
click(nil, "SESSION_PAD")
assert(not ns.Session())
assert(next(binds[owner]) == nil, "bindings cleared while session off")
assert(binds[ctlOwner]["CTRL-SHIFT-;"], "ctl chords survive session off")
assert(ns.Secure.attrs.session == 0 and ns.Secure.shown == false)
assert(cvars.InputDeviceInterfaceStyle == "1", "gamepad style")

-- Touch session: style -> Mkb, bindings back.
click(nil, "SESSION_TOUCH")
assert(ns.Session() and ns.Secure.attrs.session == 1 and ns.Secure.shown == true)
assert(cvars.InputDeviceInterfaceStyle == "0", "mkb style")
assert(binds[owner]["CTRL-SHIFT-F1"] == "INTERACTTARGET")

-- RESYNC re-fires FWT_ENABLED with the current state.
local fired
ns.Listen("FWT_ENABLED", function(on) fired = on end)
click(nil, "RESYNC")
assert(fired == true, "resync refires")
click(nil, "BOGUS")

-- Combat: nothing protected or CVar-related runs in lockdown; it applies once at combat end.
lockdown = true
click(nil, "SESSION_PAD")
assert(ns.Secure.attrs.session == 1 and cvars.InputDeviceInterfaceStyle == "0", "deferred in lockdown")
assert(binds[owner]["CTRL-SHIFT-F1"], "bindings untouched in lockdown")
lockdown = false
ns.Fire("PLAYER_REGEN_ENABLED")
assert(ns.Secure.attrs.session == 0 and ns.Secure.shown == false and cvars.InputDeviceInterfaceStyle == "1", "applied after combat")
assert(next(binds[owner]) == nil)

-- Desktop: session off (bindings cleared, header hidden) but mouse+keyboard style; bound on its own chord.
assert(binds[ctlOwner]["CTRL-SHIFT-,"] == "ForeverywhereTouchCtl:SESSION_DESKTOP", "desktop chord bound")
click(nil, "SESSION_DESKTOP")
assert(not ns.Session() and ns.Secure.attrs.session == 0 and ns.Secure.shown == false, "desktop session off")
assert(next(binds[owner]) == nil, "desktop clears touch bindings")
assert(cvars.InputDeviceInterfaceStyle == "0", "desktop mkb style")
click(nil, "SESSION_PAD")
assert(cvars.InputDeviceInterfaceStyle == "1", "pad after desktop -> gamepad style")
click(nil, "SESSION_DESKTOP")
assert(cvars.InputDeviceInterfaceStyle == "0", "desktop after pad -> mkb style")

-- Spellwheel switch from the quick menu: a live override the wheel listens to.
local wheelKey
ns.Listen("FWT_SETTING", function(key) wheelKey = key end)
assert(binds[ctlOwner]["CTRL-SHIFT-["] == "ForeverywhereTouchCtl:WHEEL_ON" and binds[ctlOwner]["CTRL-SHIFT-]"] == "ForeverywhereTouchCtl:WHEEL_OFF")
click(nil, "WHEEL_OFF")
assert(ns.Get("wheel") == false and wheelKey == "wheel", "wheel off live")
click(nil, "WHEEL_ON")
assert(ns.Get("wheel") == true, "wheel on live")

-- Quick menu "Open ForeverGo settings": the hub's own Open (it refuses in combat itself).
local hubOpens = 0
ns.Hub = { Open = function() hubOpens = hubOpens + 1 end }
assert(binds[ctlOwner]["CTRL-SHIFT-\\"] == "ForeverywhereTouchCtl:OPEN_HUB", "open hub chord bound")
click(nil, "OPEN_HUB")
assert(hubOpens == 1, "open hub")

-- The phone was folded: the game is asked once to take its window's new size and the measures of that screen replace the current
-- ones, without a reload. Only a screen the app has never seen needs one, after combat.
do
	local updates, later, screens = 0, {}, 0
	local oldTimer, app = C_Timer, ns.app
	local screen, rects, dp, cutout = app.screen, app.rects, ns.Dp(1), ns.Cutout()
	local launchStick, w, h = app.rects.stick, 3120, 1440
	local function run() local jobs = later later = {} for _, fn in ipairs(jobs) do fn() end end
	GetPhysicalScreenSize = function() return w, h end
	UpdateWindow = function() updates = updates + 1 end
	C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
	screen.follows = true
	ns.Listen("FWT_SCREEN", function() screens = screens + 1 end)
	assert(binds[ctlOwner]["CTRL-SHIFT-F5"] == "ForeverywhereTouchCtl:SCREEN", "screen chord bound")

	-- The game's event comes first (its caption makes the size it tells a little lower), the app's request may follow it.
	w, h = 1010, 888
	ns.Fire("DISPLAY_SIZE_CHANGED")
	assert(app.screen == screen and screen.w == 2184 and screen.density == 2.625, "the other screen's measures, in the same table")
	assert(app.rects == rects and rects.stick[2] == 0.58 and rects.latch[2] == 0.837, "and its touch rects")
	assert(math.abs(ns.Dp(1) - 768 / (1968 / 2.625)) < 1e-6 and ns.Cutout() == 0, "dp follows")
	click(nil, "SCREEN")
	assert(updates == 1, "one request")
	run()
	assert(not ns.screenWanted and screens == 2, "no reload, the HUD is laid out again")

	-- Half-way sizes while it changes are no screen of the phone.
	w, h = 1010, 628
	ns.Fire("DISPLAY_SIZE_CHANGED")
	assert(screen.w == 2184, "kept while the window changes")
	w, h = 1466, 676
	ns.Fire("DISPLAY_SIZE_CHANGED")
	assert(screen.w == 3120 and rects.stick == launchStick and ns.Dp(1) == dp and ns.Cutout() == cutout, "back as launched")
	w, h = 1010, 910
	ns.Fire("DISPLAY_SIZE_CHANGED")
	assert(screen.w == 2184, "and open again")

	-- A shape nobody told it about.
	w, h = 1600, 900
	click(nil, "SCREEN")
	lockdown = true
	run()
	assert(not ns.screenWanted, "no reload in combat")
	lockdown = false
	ns.Fire("PLAYER_REGEN_ENABLED")
	assert(ns.screenWanted and ns.reloadWanted, "an unknown screen asks for a reload after combat")

	w, h = 3120, 1440
	ns.Fire("DISPLAY_SIZE_CHANGED")
	assert(screen.w == 3120, "as launched for the rest of this spec")
	screen.follows, ns.screenWanted = nil, nil
	ns.UpdateReload()
	C_Timer, UpdateWindow, GetPhysicalScreenSize = oldTimer, nil, nil
end

-- padStyle off: style left alone.
click(nil, "SESSION_TOUCH")
ns.Set("padStyle", false)
click(nil, "SESSION_PAD")
assert(cvars.InputDeviceInterfaceStyle == "0", "padStyle off keeps style")
-- InputDeviceInterfaceStyle is a plain SetCVar even where the client has C_CVar.SetTempCVar: the reload it asks for must find it.
local temps, plainSets, realSet = {}, 0, SetCVar
SetCVar = function(k, v) if k == "InputDeviceInterfaceStyle" then plainSets = plainSets + 1 end realSet(k, v) end
C_CVar = { SetTempCVar = function(k, v) temps[k] = v; cvars[k] = tostring(v) end }
ns.Set("padStyle", true)
click(nil, "SESSION_PAD")
assert(temps.InputDeviceInterfaceStyle == nil and cvars.InputDeviceInterfaceStyle == "1" and plainSets == 1, "pad style saved, not temp")
click(nil, "SESSION_TOUCH")
assert(cvars.InputDeviceInterfaceStyle == "0" and plainSets == 2, "touch style saved")
C_CVar, SetCVar = nil, realSet
-- Every one of those was a live write after FWT_READY: the gamepad UI needs a fresh load.
assert(ns.styleWritten == true and ns.reloadWanted == true, "a live style write asks for a reload")

-- The camera style only ever goes in as a temp value: a saved one reaches the player's PC. Without SetTempCVar it is left alone.
cvars.cameraSmoothStyle, cvars.cameraSmoothTrackingStyle = "4", "4"
click(nil, "SESSION_PAD")
assert(cvars.cameraSmoothStyle == "4" and cvars.cameraSmoothTrackingStyle == "4", "no plain camera write")
local follow = {}
SetCVar = function(k, v) assert(not k:find("^cameraSmooth"), "saved camera write") realSet(k, v) end
C_CVar = { SetTempCVar = function(k, v) follow[k] = v; cvars[k] = tostring(v) end }
click(nil, "SESSION_TOUCH")
assert(follow.cameraSmoothStyle == "0" and follow.cameraSmoothTrackingStyle == "0", "touch: never follow, temp")
click(nil, "SESSION_PAD")
assert(follow.cameraSmoothStyle == "1", "controller: smart follow, temp")
click(nil, "SESSION_TOUCH")
C_CVar, SetCVar = nil, realSet

-- The client closing gives the player's own CVars back (false = the client default); a /reload keeps the touch values.
function GetCVarDefault(k) return ({ SoftTargetIconEnemy = "0" })[k] end
cvars.SoftTargetEnemy, cvars.SoftTargetIconEnemy, cvars.autoLootDefault = "3", "1", "1"
ns.app.cvarRestore = { SoftTargetEnemy = "1", SoftTargetIconEnemy = false, autoLootDefault = "1" }
local sets, set = 0, SetCVar
SetCVar = function(k, v) sets = sets + 1; set(k, v) end
ns.Fire("ADDONS_UNLOADING", false)
assert(cvars.SoftTargetEnemy == "3" and sets == 0, "reload keeps the touch values")
ns.Fire("ADDONS_UNLOADING", true)
assert(cvars.SoftTargetEnemy == "1" and cvars.SoftTargetIconEnemy == "0" and sets == 2, "close restores; an unchanged one is not set")
-- Controller mode: a controller connecting and leaving hides and brings back every touch piece under the session header,
-- and never writes an Edit Mode layout (the style switch only activates one, in Hud.lua).
local layoutWrites = 0
C_EditMode = setmetatable({}, { __index = function(_, key) return function() if key ~= "GetLayouts" then layoutWrites = layoutWrites + 1 end end end })
ns.Set("padStyle", true)
for _ = 1, 2 do
	click(nil, "SESSION_PAD")
	assert(ns.Secure.shown == false and ns.Secure.attrs.session == 0 and cvars.InputDeviceInterfaceStyle == "1", "controller: touch UI hidden")
	click(nil, "SESSION_TOUCH")
	assert(ns.Secure.shown == true and ns.Secure.attrs.session == 1 and cvars.InputDeviceInterfaceStyle == "0", "touch back")
end
assert(layoutWrites == 0, "no Edit Mode writes (GetLayouts reads are fine)")

-- The character remembers the mode SetSession changed to. The same mode again does not move its epoch.
local clock = 8000
function time() return clock end
click(nil, "SESSION_PAD")
assert(ForeverGoCharDB.session.v == "pad" and ForeverGoCharDB.session.at == clock, "pad stored on the character")
click(nil, "SESSION_PAD")
assert(ForeverGoCharDB.session.at == clock, "the same mode does not bump the epoch")
clock = 9000
click(nil, "SESSION_DESKTOP")
assert(ForeverGoCharDB.session.v == "desktop" and ForeverGoCharDB.session.at == clock, "desktop stored")

-- /reload: a newer saved mode boots before any chord. A matching InputDeviceInterfaceStyle is not written.
-- A newer Settings.lua launch mode wins (a tie goes to the launch, same as a shared key).
local function bootSession(char, launch, style)
	-- A reload starts a fresh Lua state: no db until ADDON_LOADED.
	ForeverGoCharDB, ns.db, ns.char = nil, nil, nil
	ns.styleWritten, ns.saveWanted, ns.reloadWanted = nil, nil, nil
	ForeverGoAppSettings.session = launch
	cvars.InputDeviceInterfaceStyle = style
	local writes = 0
	local set = SetCVar
	SetCVar = function(k, v)
		if k == "InputDeviceInterfaceStyle" then writes = writes + 1 end
		set(k, v)
	end
	load("Core.lua")
	load("Control.lua")
	-- Core loads the mode's addon at ADDON_LOADED; ForeverGo_Touch starts with TouchCore.lua (ns.Secure).
	C_AddOns = { LoadAddOn = function(name) if name == "ForeverGo_Touch" then load("TouchCore.lua") end return true end }
	-- The client loads saved variables after the files run, then fires ADDON_LOADED.
	ForeverGoCharDB = char
	ns.Fire("ADDON_LOADED", "ForeverGo")
	SetCVar = set
	return writes
end

local writes = bootSession({ session = { v = "pad", at = 2000 } }, { v = "touch", at = 1000 }, "1")
assert(writes == 0 and cvars.InputDeviceInterfaceStyle == "1", "reload in pad writes nothing when the style already matches")
assert(not ns.Session() and ns.SessionKind() == "pad" and ns.Secure.attrs.session == 0 and ns.Secure.shown == false, "reload boots straight into pad")

writes = bootSession({ session = { v = "pad", at = 2000 } }, { v = "touch", at = 1000 }, "0")
assert(writes == 1 and cvars.InputDeviceInterfaceStyle == "1", "a different style is still written once")
assert(not ns.styleWritten and not ns.reloadWanted, "the boot write asks for no reload (no loop)")

writes = bootSession({ session = { v = "pad", at = 1000 } }, { v = "touch", at = 3000 }, "0")
assert(writes == 0 and ns.Session() and ns.SessionKind() == "touch" and ns.Secure.shown == true, "a newer launch mode wins")

writes = bootSession({ session = { v = "pad", at = 3000 } }, { v = "desktop", at = 3000 }, "0")
assert(writes == 0 and not ns.Session() and ns.SessionKind() == "desktop", "a tie goes to the launch mode")
-- Escape bindings wait out a fight per owner: the book shown and the hub hidden in one fight both land after it.
local book, hub = newFrame("book"), newFrame("hub")
binds[hub] = { ESCAPE = "ForeverGoHubEscape:nil" }
lockdown = true
ns.BindEscape(book, "ForeverGoBookEscape")
ns.BindEscape(hub)
assert(binds[book] == nil and binds[hub].ESCAPE, "nothing changes in the fight")
lockdown = false
ns.Fire("PLAYER_REGEN_ENABLED")
assert(binds[book] and binds[book].ESCAPE == "ForeverGoBookEscape:nil", "the book's Escape is bound after the fight")
assert(next(binds[hub]) == nil, "the hub's Escape is let go after the fight")

io.write("control_spec ok\n")
