-- Run from the repo root: lua app/src/test/lua/appguard_spec.lua
-- ForeverGo runs only while the app's Settings.lua heartbeat is fresh (Core.lua HEARTBEAT_MAX_AGE, 600 s). The checked-in,
-- neutral Settings.lua (a start by hand, or this folder copied to a PC), a missing heartbeat or one 11 min old: every file of
-- the TOC loads inert. It reads no WoW API but the clock and print, writes no global and prints one line, so nothing registers
-- an event, frame, hook, slash command, binding, CVar or Edit Mode layout write. The inert core never loads ForeverGo_Touch or
-- ForeverGo_Controller, and their files return at the top while ForeverGoUI is unset.
dofile("app/src/test/lua/guard.lua")
local ADDONS = "app/src/main/assets/wow/addons/"
local DIR = ADDONS .. "ForeverGo/"
local NOW = 1765300000

local function toc(folder)
	local out = {}
	for line in io.lines(ADDONS .. folder .. "/" .. folder .. ".toc") do
		if line:match("%.lua$") then out[#out + 1] = line end
	end
	return out
end

local files = toc("ForeverGo")
assert(files[1] == "Settings.lua" and #files > 5, "core TOC read")
local touchFiles, padFiles = toc("ForeverGo_Touch"), toc("ForeverGo_Controller")
assert(touchFiles[1] == "TouchCore.lua" and #touchFiles > 15, "touch TOC read")
assert(padFiles[1] == "Controller.lua" and #padFiles >= 1, "controller TOC read")

local function boot(settings)
	local touched, printed = {}, {}
	local globals = { ForeverGoAppSettings = settings, GetServerTime = function() return NOW end, type = type, tonumber = tonumber, print = function(m) printed[#printed + 1] = m end }
	local env = setmetatable({}, {
		__index = function(_, key)
			if globals[key] == nil and key ~= "ForeverGoAppSettings" then touched[#touched + 1] = "read " .. tostring(key) end
			return globals[key]
		end,
		__newindex = function(_, key) touched[#touched + 1] = "wrote " .. tostring(key) end,
	})
	local ns = {}
	-- The checked-in Settings.lua first, as the client loads it; the app's file is a table handed in its place.
	for i, name in ipairs(files) do
		if not (i == 1 and settings) then assert(loadfile(DIR .. name, "t", env))("ForeverGo", ns) end
	end
	return ns, touched, printed
end

local function inert(settings, what)
	local ns, touched, printed = boot(settings)
	assert(#touched == 0, what .. ": inert addon touched " .. table.concat(touched, ", "))
	assert(next(ns) == nil, what .. ": namespace stays empty")
	assert(#printed == 1 and printed[1]:find("ForeverGo app did not start this game"), what .. ": one chat line")
end

-- A mode addon without the core's namespace reads ForeverGoUI and nothing else.
for _, entry in ipairs({ { "ForeverGo_Touch", touchFiles }, { "ForeverGo_Controller", padFiles } }) do
	for _, name in ipairs(entry[2]) do
		local reads = {}
		local env = setmetatable({}, {
			__index = function(_, key) reads[#reads + 1] = key end,
			__newindex = function(_, key) reads[#reads + 1] = "wrote " .. tostring(key) end,
		})
		assert(loadfile(ADDONS .. entry[1] .. "/" .. name, "t", env))()
		assert(#reads == 1 and reads[1] == "ForeverGoUI", name .. " without the core touched " .. table.concat(reads, ", "))
	end
end

inert(nil, "checked-in Settings.lua")
inert({ v = 4, stamp = 1 }, "no heartbeat")
inert({ v = 4, stamp = 1, heartbeat = NOW - 11 * 60 }, "11 min stale")
inert({ v = 4, stamp = 1, heartbeat = NOW - 601 }, "one second past the window")

-- Fresh heartbeat: Core loads for real (stubs only for what it touches at load).
local function frame() return { SetScript = function() end, RegisterEvent = function() end, SetAttribute = function() end, SetShown = function() end } end
CreateFrame, InCombatLockdown, print = function() return frame() end, function() return false end, function() end
UIParent = frame()
UIParent.GetHeight, UIParent.GetWidth = function() return 768 end, function() return 1664 end
GetServerTime = function() return NOW end
for _, age in ipairs({ 0, 300, 600 }) do
	ForeverGoAppSettings = { v = 4, stamp = 1, heartbeat = NOW - age }
	local ns = {}
	assert(loadfile(DIR .. "Core.lua"))("ForeverGo", ns)
	assert(ns.app == ForeverGoAppSettings and ns.Listen, "heartbeat " .. age .. " s old: active")
end

print("appguard_spec ok")
