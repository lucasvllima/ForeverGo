-- Reads every addon lua file as text. Comments may name these calls; only code is checked.
-- HookScript( on a frame this addon created (a lowercase local) stays: the secure header must not replace
-- SecureHandlerStateTemplate's OnAttributeChanged. A Blizzard frame is a global, so that receiver is refused.
dofile("app/src/test/lua/guard.lua")
local ADDONS = "app/src/main/assets/wow/addons/"
local DIRS = { ADDONS .. "ForeverGo/", ADDONS .. "ForeverGo_Touch/", ADDONS .. "ForeverGo_Controller/" }

local function listLua(dir)
	local pipe = assert(io.popen('ls "' .. dir .. '"'))
	local names = {}
	for name in pipe:lines() do
		if name:match("%.lua$") then names[#names + 1] = name end
	end
	pipe:close()
	table.sort(names)
	return names
end

local function codeLines(src)
	local lines, block = {}, false
	local n = 0
	for line in (src .. "\n"):gmatch("(.-)\n") do
		n = n + 1
		if block then
			if line:find("]]", 1, true) then block = false end
		elseif line:match("^%s*%-%-%[%[") and not line:find("]]", 1, true) then
			block = true
		elseif not line:match("^%s*%-%-") then
			lines[#lines + 1] = { n = n, text = line }
		end
	end
	return lines
end

local function badHookScript(line)
	local i = 1
	while true do
		local s, e = line:find("HookScript%s*%(", i)
		if not s then return false end
		local ident = line:sub(1, s - 1):match("([%a_][%w_]*)%s*:%s*$")
		if not (ident and ident:match("^[%l_]")) then return true end
		i = e + 1
	end
end

-- GetBagsShown looks like a read but stores its list for Blizzard's own code (ns.BagsShown in Core.lua).
local CALLS = { "ShowUIPanel(", "HideUIPanel(", "UpdateContainerFrameAnchors(", ":GetBagsShown(" }
-- Opening or closing the bags from addon code writes Blizzard's bag setup, which taints the next bank visit (Buttons.lua, bags).
local BAGS = { "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack", "OpenBackpack", "CloseBackpack", "ToggleBag", "OpenBag", "CloseBag", "CloseAllWindows" }
-- Edit Mode layouts sync to the player's PC: no layout write, import or switch, and no Blizzard Edit Mode dialog driven from code.
local EDIT_MODE = { "SaveLayouts", "SetActiveLayout", "DeleteLayout", "ImportLayout", "OnLayoutAdded", "OnLayoutDeleted", "ShowImportLayoutDialog", "MakeNewLayout" }

-- HelpTip's functions taint. Code may only test that HelpTip exists and read HelpTip.framePool into a local; a call, a write,
-- an alias of HelpTip or indexing the pool in place is refused.
local function badHelpTip(line)
	local i = 1
	while true do
		local s, e = line:find("%f[%w_]HelpTip%f[^%w_]", i)
		if not s then return false end
		local rest = line:sub(e + 1)
		local ok = rest:match("^%s+and%s") or rest:match("^%.framePool%f[^%w_]") and not rest:match("^%.framePool%s*[%.:%[%(]") and not rest:match("^%.framePool%s*=[^=]")
		if not ok then return true end
		i = e + 1
	end
end

local function badExpr(expr)
	if not expr then return false end
	if expr:find("MicroButton", 1, true) then return true end
	if expr:find("BagsBar", 1, true) then return true end
	if expr:find("MicroMenuContainer", 1, true) then return true end
	return false
end

local function skipSpace(src, i)
	while i <= #src and src:sub(i, i):match("%s") do i = i + 1 end
	return i
end

-- One argument starting at i. Returns the text and the index just after it.
local function readArg(src, i)
	i = skipSpace(src, i)
	local start, depth, n = i, 0, #src
	while i <= n do
		local c = src:sub(i, i)
		if c == '"' or c == "'" then
			local q = c
			i = i + 1
			while i <= n and src:sub(i, i) ~= q do i = i + 1 end
		elseif c == "(" or c == "[" or c == "{" then
			depth = depth + 1
		elseif c == ")" or c == "]" or c == "}" then
			if depth == 0 then break end
			depth = depth - 1
		elseif c == "," and depth == 0 then
			break
		end
		i = i + 1
	end
	return src:sub(start, i - 1):gsub("%s+$", ""), i
end

local function callArgs(line, after)
	local i = skipSpace(line, after)
	local ch = line:sub(i, i)
	if ch ~= "(" and ch ~= "," then return nil end
	i = i + 1
	local first, j = readArg(line, i)
	local second
	if line:sub(j, j) == "," then second = readArg(line, j + 1) end
	return first, second
end

local function problems(name, src)
	local lines = codeLines(src)
	local code, aliases, out = {}, {}, {}
	for i = 1, #lines do code[i] = lines[i].text end
	local joined = table.concat(code, "\n")
	for ident, expr in joined:gmatch("local%s+([%a_][%w_]*)%s*=%s*([^\n]+)") do
		if badExpr(expr) then aliases[ident] = true end
	end
	local function targetBad(expr)
		if badExpr(expr) then return true end
		local ident = expr and expr:match("^([%a_][%w_]*)$")
		return ident and aliases[ident] or false
	end
	local fileHasMicro = joined:find("MicroButton", 1, true) ~= nil
	for i = 1, #lines do
		local line, where = lines[i].text, name .. ":" .. lines[i].n
		if badHookScript(line) then out[#out + 1] = where .. " HookScript(" end
		if badHelpTip(line) then out[#out + 1] = where .. " HelpTip" end
		for c = 1, #CALLS do
			if line:find(CALLS[c], 1, true) then out[#out + 1] = where .. " " .. CALLS[c] end
		end
		if name ~= "Control.lua" and line:find("SetCVar%s*[%(%:,]") then out[#out + 1] = where .. " SetCVar(" end
		for _, fn in ipairs(BAGS) do
			if line:find("%f[%w_]" .. fn .. "%f[^%w_]") then out[#out + 1] = where .. " " .. fn end
		end
		for _, fn in ipairs(EDIT_MODE) do
			if line:find("%f[%w_]" .. fn .. "%f[^%w_]") then out[#out + 1] = where .. " " .. fn end
		end
		local from = 1
		while true do
			local s, e = line:find("hooksecurefunc", from, true)
			if not s then break end
			local first, second = callArgs(line, e + 1)
			local click = second and second:match("^['\"]Click['\"]$")
			if targetBad(first) or (click and (targetBad(first) or fileHasMicro)) then
				out[#out + 1] = where .. " hooksecurefunc("
			end
			from = e + 1
		end
	end
	return out
end

local function assertBad(name, src)
	assert(#problems(name, src) > 0, name .. " should fail")
end
local function assertOk(name, src)
	local found = problems(name, src)
	assert(#found == 0, name .. " should pass: " .. table.concat(found, "; "))
end

assertBad("X.lua", 'BagsBar:HookScript("OnShow", function() end)\n')
assertBad("X.lua", 'HelpTip:ForceHideAll()\n')
assertBad("X.lua", 'HelpTip.Hide(HelpTip, frame)\n')
assertBad("X.lua", 'pcall(HelpTip.HideAll, HelpTip)\n')
assertBad("X.lua", 'local tips = HelpTip\n')
assertBad("X.lua", 'HelpTip.framePool:ReleaseAll()\n')
assertBad("X.lua", 'HelpTip.framePool.activeObjects = {}\n')
assertBad("X.lua", 'HelpTip["framePool"]\n')
assertBad("X.lua", 'HelpTip.framePool = nil\n')
assertBad("X.lua", "ShowUIPanel(frame)\n")
assertBad("X.lua", "HideUIPanel(frame)\n")
assertBad("X.lua", "UpdateContainerFrameAnchors()\n")
assertBad("X.lua", "local frames = ContainerFrameSettingsManager:GetBagsShown()\n")
assertBad("X.lua", "bags = function() OpenAllBags() end,\n")
assertBad("X.lua", "if ToggleAllBags then pcall(ToggleAllBags) end\n")
assertBad("Core.lua", "SetCVar(name, value)\n")
assertBad("Core.lua", 'pcall(SetCVar, name, value)\n')
assertBad("Hud.lua", 'pcall(hooksecurefunc, _G.BagsBar, "SetParent", function() end)\n')
assertBad("Hud.lua", 'local micro = _G.MicroMenuContainer\npcall(hooksecurefunc, micro, "ApplySystemAnchor", function() end)\n')
assertBad("Buttons.lua", 'pcall(hooksecurefunc, frame, "Click", close)\nwatch("MainMenuMicroButton")\n')
assertBad("Hud.lua", "C_EditMode.SaveLayouts(info)\n")
assertBad("Hud.lua", "pcall(C_EditMode.SetActiveLayout, 3)\n")
assertBad("HubLayout.lua", "EditModeManagerFrame:ShowImportLayoutDialog()\n")
assertOk("Hud.lua", "local ok, data = pcall(C_EditMode.GetLayouts)\n")
assertOk("Wheel.lua", 'header:HookScript("OnAttributeChanged", function() end)\n')
assertOk("Buttons.lua", 'frame:HookScript("OnMouseDown", function() end)\n')
assertOk("Feel.lua", "-- No HelpTip calls from here\n")
assertOk("Hud.lua", "local pool = HelpTip and HelpTip.framePool\n")
assertOk("Control.lua", 'pcall(SetCVar, "InputDeviceInterfaceStyle", want)\n')
assertOk("Hud.lua", 'hooksecurefunc(EditModeManagerFrame, "ExitEditMode", request)\n')
assertOk("Hud.lua", 'pcall(hooksecurefunc, ObjectiveTrackerFrame, "ApplySystemAnchor", function() end)\n')
assertOk("Bags.lua", 'hooksecurefunc("UpdateContainerFrameAnchors", layout)\n')

-- The core and ForeverGo_Controller run in controller mode, where any hook or move of a Blizzard frame taints Edit Mode and the
-- gamepad UI: their only hooks are the core beacon's read-only post-hooks on the chat edit box (owner = ChatFrameUtil).
-- The core and ForeverGo_Controller hook nothing (ForeverGo_Touch hooks chat for the beacon; the core polls instead) and add no
-- chat filter.
local function controllerProblems(name, src)
	local out = {}
	for _, line in ipairs(codeLines(src)) do
		local where = name .. ":" .. line.n
		for _, word in ipairs({ "hooksecurefunc", "HookScript", "AddMessageEventFilter", "ns.Raw", "MoveBlizz", "C_EditMode", "EditModeManagerFrame:" }) do
			if line.text:find(word, 1, true) then out[#out + 1] = where .. " " .. word end
		end
	end
	return out
end

assert(#controllerProblems("Beacon.lua", 'hooksecurefunc(EditModeManagerFrame, "EnterEditMode", refresh)\n') > 0)
assert(#controllerProblems("Beacon.lua", 'if type(owner[activate]) == "function" then hooksecurefunc(owner, activate, refresh) end\n') > 0)
assert(#controllerProblems("Control.lua", 'if addFilter then addFilter("CHAT_MSG_SYSTEM", padNotice) end\nlocal f = ChatFrameUtil.AddMessageEventFilter\n') > 0)
assert(#controllerProblems("Control.lua", "pcall(C_EditMode.GetLayouts)\n") > 0)
assert(#controllerProblems("Beacon.lua", "local manager = EditModeManagerFrame\nreturn manager.editModeActive\n") == 0)

-- The grid's files are among those read. What they do to protected buttons in a fight is run in combatdriver_spec and gridapply_spec.
-- CloseAllWindows closes the bags too, which taints them as the calls in BAGS do.
local GRID_FILES = { ["Grid.lua"] = 0, ["GridButtons.lua"] = 0, ["GridEdit.lua"] = 0, ["GridChoose.lua"] = 0, ["GridCopy.lua"] = 0 }
assertBad("X.lua", "CloseAllWindows()\n")

local found = 0
for d, dir in ipairs(DIRS) do
	local names = listLua(dir)
	for i = 1, #names do
		found = found + 1
		GRID_FILES[names[i]] = GRID_FILES[names[i]] and 1
		local f = assert(io.open(dir .. names[i]))
		local src = f:read("*a")
		f:close()
		local bad = problems(names[i], src)
		if d ~= 2 then for _, p in ipairs(controllerProblems(names[i], src)) do bad[#bad + 1] = p end end
		if #bad > 0 then error(table.concat(bad, "\n")) end
	end
end
for name, read in pairs(GRID_FILES) do assert(read == 1, name .. " is read") end
assert(found > 25, "addon lua in all three folders")
print("forbidden_spec ok")
