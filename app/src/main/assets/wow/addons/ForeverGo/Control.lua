local _, ns = ...
if not ns.app then return end

-- App -> addon live control (D14). The app sends CTRL-SHIFT-<key>; a click binding on an insecure button runs the command.
-- Bound whenever the app runs a touch session, also while the session is off, so the app can switch it back on.
local KEYS = {
	SESSION_TOUCH = "CTRL-SHIFT-;", SESSION_PAD = "CTRL-SHIFT-'", SESSION_DESKTOP = "CTRL-SHIFT-,", RESYNC = "CTRL-SHIFT-.", RELOAD = "CTRL-SHIFT-/",
	WHEEL_ON = "CTRL-SHIFT-[", WHEEL_OFF = "CTRL-SHIFT-]", OPEN_HUB = "CTRL-SHIFT-\\",
	DEBUG_ON = "CTRL-SHIFT-=", DEBUG_OFF = "CTRL-SHIFT--", DEBUG_MARK = "CTRL-SHIFT-`", SCREEN = "CTRL-SHIFT-F5",
	DS_ON = "CTRL-SHIFT-F6", DS_OFF = "CTRL-SHIFT-F7",
	DS_G0 = "CTRL-SHIFT-F8", DS_G1 = "CTRL-SHIFT-F9", DS_G2 = "CTRL-SHIFT-F10", DS_G3 = "CTRL-SHIFT-F11",
}
-- Live 2-bit base-4 geometry packet from Android (4 digits before DS_ON: topCode 0..15, centerCode 0..15).
local dsGeomBuf = {}
local function pushDsDigit(d)
	dsGeomBuf[#dsGeomBuf + 1] = d
	if #dsGeomBuf > 4 then table.remove(dsGeomBuf, 1) end
end
local function consumeDsGeom()
	if #dsGeomBuf < 4 then dsGeomBuf = {}; return nil, nil end
	local topCode = dsGeomBuf[1] * 4 + dsGeomBuf[2]
	local centerCode = dsGeomBuf[3] * 4 + dsGeomBuf[4]
	dsGeomBuf = {}
	return (34 + topCode * 2) / 100, (42 + centerCode * 2) / 100
end
-- Desktop = session off like the pad, but mouse+keyboard interface style. Kind is already restored (Core) before this file runs.
local function mkb() return ns.Session() or ns.SessionKind() == "desktop" end
local COMMANDS = {
	SESSION_TOUCH = function() ns.SetSession(true, "touch") end,
	SESSION_PAD = function() ns.SetSession(false, "pad") end,
	SESSION_DESKTOP = function() ns.SetSession(false, "desktop") end,
	RESYNC = function() ns.Fire("FWT_ENABLED", ns.Session()) end,
	-- Quick menu Action bars switch; Settings.lua only carries it from the next launch.
	WHEEL_ON = function() ns.Set("wheel", true) end,
	WHEEL_OFF = function() ns.Set("wheel", false) end,
	-- Quick menu "Open ForeverGo settings"; the hub refuses in combat. In controller mode it is the voice button's Edit Mode.
	OPEN_HUB = function()
		local open = ns.Hub or ns.PadEdit
		if open then open.Open() end
	end,
	-- The app's Debug Log switch, and Mark problem in its Quick Menu.
	DEBUG_ON = function() ns.SetDebug(true) end,
	DEBUG_OFF = function() ns.SetDebug(false) end,
	DEBUG_MARK = function() ns.DebugDump("problem marked") end,
	-- The game's window has the size of the phone's other screen.
	SCREEN = function() ns.ScreenChanged() end,
	-- Nintendo DS dual-screen viewport toggle + live Android geometry sync (handled by ForeverGo_Controller).
	DS_G0 = function() pushDsDigit(0) end,
	DS_G1 = function() pushDsDigit(1) end,
	DS_G2 = function() pushDsDigit(2) end,
	DS_G3 = function() pushDsDigit(3) end,
	DS_ON = function()
		local topFrac, centerFrac = consumeDsGeom()
		if ns.SetDsViewport then ns.SetDsViewport(true, topFrac, centerFrac) end
	end,
	DS_OFF = function()
		dsGeomBuf = {}
		if ns.SetDsViewport then ns.SetDsViewport(false) end
	end,
}

-- Reload. C_UI.Reload is forbidden to addon code on this client (ADDON_ACTION_FORBIDDEN "Reload()", 2026-12-11), from a key or a
-- click alike. A secure macro button's /reload runs Blizzard's own slash handler on the player's key or tap, which is allowed:
-- the app's RELOAD key clicks it, and ns.CoverReload lays it over an addon "Reload UI" button. Parked off screen when unused.
local reload = CreateFrame("Button", "ForeverGoReload", UIParent, "SecureActionButtonTemplate")
reload:RegisterForClicks("AnyUp", "AnyDown")
local function park()
	reload:SetParent(UIParent)
	reload:ClearAllPoints()
	reload:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", -10, 10)
	reload:SetSize(1, 1)
end
local function arm()
	if InCombatLockdown() then return ns.AfterCombat("reload-arm", arm) end

	reload:SetAttribute("type", "macro")
	reload:SetAttribute("macrotext", "/reload")
	park()
end
arm()

-- Out of combat only: covers [target] so a tap on it reloads. False in combat, where the caller's own click would be blocked.
function ns.CoverReload(target)
	if InCombatLockdown() then return false end

	reload:SetParent(target)
	reload:ClearAllPoints()
	reload:SetAllPoints(target)
	reload:SetFrameLevel(target:GetFrameLevel() + 5)
	return true
end

function ns.UncoverReload()
	if not InCombatLockdown() then park() end
end

local ctlOwner = CreateFrame("Frame", "ForeverywhereTouchCtlOwner")
local button = CreateFrame("Button", "ForeverywhereTouchCtl")
button:RegisterForClicks("AnyDown")
button:SetScript("OnClick", function(_, command)
	local run = COMMANDS[command]
	if ns.debugOn then ns.Debug("app", "asks for " .. tostring(command)) end
	if run then run() end
end)

local function bind()
	if InCombatLockdown() then return ns.AfterCombat("ctl-bind", bind) end
	ClearOverrideBindings(ctlOwner)
	if not ns.Get("touch") then return end

	for command, key in pairs(KEYS) do
		if command == "RELOAD" then SetOverrideBindingClick(ctlOwner, true, key, "ForeverGoReload", "LeftButton") else SetOverrideBindingClick(ctlOwner, true, key, "ForeverywhereTouchCtl", command) end
	end
end

-- Escape clicks the button named [target] until a call without one. The owner frame never takes the keyboard itself.
function ns.BindEscape(owner, target)
	if InCombatLockdown() then return ns.AfterCombat("escape-bind:" .. tostring(owner), function() ns.BindEscape(owner, target) end) end

	ClearOverrideBindings(owner)
	if target then SetOverrideBindingClick(owner, true, "ESCAPE", target) end
end

-- Temp CVars only (C_CVar.SetTempCVar): the client never saves a temp value, so it reaches neither Config.wtf nor the account copy
-- the player's PC loads. No plain SetCVar when it is missing or refuses: that would change the PC's camera.
local function setTemp(name, want)
	if tostring(GetCVar(name)) == want then return end

	if ns.debugOn then ns.DebugCVar(name) end
	pcall(C_CVar.SetTempCVar, name, want)
end

-- Runtime pad/touch handoff. Set only when the value differs. pcall: an unknown CVar must not break the session switch.
-- Camera Following Style: touch wants "never" so the camera only turns on a drag; with a pad the left stick should swing it in
-- behind the character like Blizzard's controller default ("smart": only while moving). Click-to-move has a style of its own.
local function setFollow()
	if not (GetCVar and C_CVar and C_CVar.SetTempCVar and ns.Get("feelCamera")) then return end

	setTemp("cameraSmoothStyle", mkb() and "0" or "1")
	setTemp("cameraSmoothTrackingStyle", "0")
end

-- A style written after FWT_READY leaves this load's UI built for the other style (the gamepad UI comes up tainted), so it asks
-- for a reload (ns.styleWritten). Plain SetCVar, not temp: the reload must find the new value, or it would write and ask again.
-- The app rewrites Config.wtf for the mode at every launch, so a saved value never outlives the session.
local styleReady

local function setStyle(live)
	if not GetCVar then return end

	local mouse = mkb()
	if not ns.Get(mouse and "touchStyle" or "padStyle") then return end

	local types = Enum and Enum.InputDeviceInterfaceType
	local want = tostring(mouse and (types and types.Mkb or 0) or (types and types.Gamepad or 1))
	local have = GetCVar("InputDeviceInterfaceStyle")
	if tostring(have) == want then return end

	if ns.debugOn then ns.DebugCVar("InputDeviceInterfaceStyle") end
	pcall(SetCVar, "InputDeviceInterfaceStyle", want)
	if not live then return end

	ns.styleWritten = true
	ns.UpdateReload()
end

ns.Listen("PLAYER_LOGIN", bind)
ns.Listen("FWT_SETTING", function(key) if key == "touch" then bind() end end)

ns.Listen("FWT_ENABLED", function(on)
	-- ns.Secure is ForeverGo_Touch's.
	if ns.Secure then
		ns.AfterCombat("secure", function()
			ns.Secure:SetAttribute("session", on and 1 or 0)
			ns.Secure:SetShown(on)
		end)
	end
	local live = styleReady
	ns.AfterCombat("style", function() setStyle(live) end)
	ns.AfterCombat("follow", setFollow)
end)

-- Once saved variables are in (FWT_READY): the mode is known only then, and a style written from a wrong guess reloads the UI on
-- this client. A CVar that already matches is not written. In combat (a /reload mid-fight) it waits.
ns.Listen("FWT_READY", function()
	styleReady = true
	ns.AfterCombat("style", function() setStyle(false) end)
	ns.AfterCombat("follow", setFollow)
end)

-- The client is closing: the player's own CVars go back into the phone's saved copy, for a later launch with touch off. The PC is kept
-- safe by synchronizeConfig 0 (TouchCVars), not by this. Not PLAYER_LOGOUT: a /reload fires that too and then plays on with these
-- values. closingClient is false on /reload and on logout to character select. The UI is torn down by now, so no Blizzard code reads
-- them tainted. false = the client default.
ns.Listen("ADDONS_UNLOADING", function(closingClient)
	if not closingClient then return end

	for name, value in pairs(type(ns.app.cvarRestore) == "table" and ns.app.cvarRestore or {}) do
		local want = value or GetCVarDefault(name)
		if want ~= nil and tostring(GetCVar(name)) ~= tostring(want) then pcall(SetCVar, name, want) end
	end
end)
