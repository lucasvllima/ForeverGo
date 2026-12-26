-- The ways into the game menu, run end to end: Buttons.lua and GoActions.lua over a small client that runs macros, /click, secure
-- clicks and restricted snippets as Blizzard's code does (SlashCommands.lua, SecureTemplates.lua, SecureHandlers.lua).
dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"
local function eq(a, b, msg) if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

local combat, over, printed, handlers, jobs = false, nil, {}, {}, {}

-- Frames ------------------------------------------------------------------------------------------------------------------
local M, VERBS = {}, { "^Set%u", "^Clear%u", "^Enable%u", "^Register%u", "^Add%u", "^Wrap%u" }
local function frame(name, parent, template)
	local f = { name = name, parent = parent, template = template or "", shown = true, attrs = {}, scripts = {}, refs = {}, clicks = { "LeftButtonUp" }, drags = {} }
	return setmetatable(f, { __index = function(_, k)
		if M[k] then return M[k] end
		for _, verb in ipairs(VERBS) do if k:find(verb) then return function() end end end
	end })
end
local function isProtected(f) return f.template:find("Secure", 1, true) ~= nil end
-- Addon code may not change a protected frame in combat; a restricted snippet may (it goes through a handle instead).
local function write(f, what) if combat and isProtected(f) then error("blocked in combat: " .. what .. " " .. tostring(f.name), 3) end end
local function setShown(f, on)
	if f.shown == on then return end

	f.shown = on
	local script = f.scripts[on and "OnShow" or "OnHide"]
	if script then script(f) end
end
function M.Show(f) write(f, "Show") setShown(f, true) end
function M.Hide(f) write(f, "Hide") setShown(f, false) end
function M.SetShown(f, on) write(f, "SetShown") setShown(f, not not on) end
function M.IsShown(f) return f.shown end
function M.SetAttribute(f, k, v) write(f, "SetAttribute") f.attrs[k] = v end
function M.GetAttribute(f, k) return f.attrs[k] end
function M.SetFrameRef(f, k, v) write(f, "SetFrameRef") f.refs[k] = v end
function M.SetScript(f, k, fn) f.scripts[k] = fn end
function M.HookScript(f, k, fn) local old = f.scripts[k] f.scripts[k] = old and function(...) old(...) fn(...) end or fn end
function M.GetScript(f, k) return f.scripts[k] end
function M.RegisterForClicks(f, ...) f.clicks = { ... } end
function M.RegisterForDrag(f, ...) f.drags = { ... } end
function M.CreateTexture(f) return frame(nil, f) end
M.CreateFontString, M.CreateMaskTexture = M.CreateTexture, M.CreateTexture
function M.SetPoint(f, ...) f.point = { ... } end
function M.SetAllPoints(f, on) f.covers = on end
function M.GetHeight() return 10 end
function M.GetFrameLevel() return 1 end
M.GetWidth, M.GetVerticalScroll, M.GetEffectiveScale = M.GetHeight, function() return 0 end, function() return 1 end
function M.GetAtlas(f) return f.atlas end
function M.SetAtlas(f, v) f.atlas = v end
function M.GetTexture(f) return f.texture end
function M.SetTexture(f, v) f.texture = v end
function M.GetTexCoord() return 0, 1, 0, 1 end
function M.SetText(f, v) f.text = v end
function M.IsMouseOver(f) return over == f end
local frames = {}
CreateFrame = function(_, name, parent, template)
	local f = frame(name, parent, template)
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end
local wraps = {}
SecureHandlerWrapScript = function(f, _, header, pre, post) wraps[f] = { header = header, pre = pre, post = post } end

-- Restricted code: handles only. GetPossiblyForbiddenHandleFrame refuses an unprotected frame in combat.
local runSnippet
local function handle(f)
	local function check() if combat and not isProtected(f) then error("Invalid frame handle", 3) end end
	local h = {}
	function h:IsShown() return f.shown end
	function h:Show() check() setShown(f, true) end
	function h:Hide() check() setShown(f, false) end
	function h:GetAttribute(k) return f.attrs[k] end
	function h:GetFrameRef(k) return f.refs[k] and handle(f.refs[k]) or nil end
	function h:RunAttribute(k, ...) check() return runSnippet(f, f.attrs[k], f, ...) end
	return h
end
function runSnippet(control, body, self, ...)
	local env = { control = handle(control), PlayerInCombat = function() return combat end }
	return assert(load("local self, button, down = ...\n" .. body, "snippet", "t", env))(handle(self), ...)
end

-- Button:Click(): PreClick, OnClick, PostClick, whatever the button is registered for.
local click
local function secureClick(f, mouse, down)
	local kind = f.attrs.type
	if kind == "click" and f.attrs.clickbutton then return click(f.attrs.clickbutton, mouse) end
	if kind ~= "macro" then return end

	local body = f.attrs.macro and GetMacroBody(f.attrs.macro) or f.attrs.macrotext or ""
	for line in body:gmatch("[^\n]+") do
		local name, with = line:match("^/click (%S+)%s*(%S*)")
		if name and _G[name] then click(_G[name], with ~= "" and with or "LeftButton", false) end
	end
end
function click(f, mouse, down)
	local s, t, wrap = f.scripts, f.template, wraps[f]
	if s.PreClick then s.PreClick(f, mouse, down) end
	if s.OnClick then s.OnClick(f, mouse, down) end
	if t:find("SecureActionButtonTemplate", 1, true) then secureClick(f, mouse, down) end
	if t:find("SecureHandlerClickTemplate", 1, true) and f.attrs._onclick then runSnippet(f, f.attrs._onclick, f, mouse, down) end
	if wrap and wrap.post then runSnippet(wrap.header, wrap.post, f, mouse, down) end
	if s.PostClick then s.PostClick(f, mouse, down) end
end

-- What the finger is on: the list's catcher and slots (DIALOG) lie over the cog while it is open.
local function visible(f)
	while f do
		if f.shown == false then return false end
		f = f.parent
	end
	return true
end
local function registered(f, mouse)
	for _, c in ipairs(f.clicks) do if c == mouse .. "Up" or c == "AnyUp" then return true end end
	return false
end
local function moveTo(f)
	if over == f then return end

	local from = over
	over = f
	if from and from.scripts.OnLeave then from.scripts.OnLeave(from) end
	if f and f.scripts.OnEnter then f.scripts.OnEnter(f) end
end
local function press(f, mouse) if visible(f) and registered(f, mouse) then click(f, mouse, false) end end

-- The client ----------------------------------------------------------------------------------------------------------------
UIParent = frame("UIParent")
InCombatLockdown = function() return combat end
GetTime = function() return 0 end
RegisterStateDriver, RegisterAttributeDriver, hooksecurefunc, ClearCursor = function() end, function() end, function() end, function() end
GetCursorInfo, GetPetActionInfo, GetActionInfo = function() end, function() end, function() end
GetPetActionCooldown, SetPortraitTexture = function() end, function() end
GetCursorPosition = function() return 0, 0 end
-- No glyph or vignette atlas: the plain icon files.
C_Texture = { GetAtlasInfo = function() end }
for _, name in ipairs({ "CharacterMicroButton", "SpellbookMicroButton", "TalentMicroButton", "QuestLogMicroButton", "GuildMicroButton", "LFDMicroButton", "CollectionsMicroButton" }) do _G[name] = frame(name) end
GameMenuFrame = frame("GameMenuFrame")
GameMenuFrame.shown = false
-- MainMenuMicroButtonMixin:OnClick: a click passed on from another button finds no mouse over this one, and does nothing.
MainMenuMicroButton = frame("MainMenuMicroButton")
MainMenuMicroButton.scripts.OnClick = function(self) if self:IsMouseOver() then setShown(GameMenuFrame, not GameMenuFrame.shown) end end

local macros, edits = {}, 0
local function macroAt(key)
	if type(key) == "number" then return macros[key] end
	for _, m in ipairs(macros) do if m.name == key then return m end end
end
GetMacroIndexByName = function(name) for i, m in ipairs(macros) do if m.name == name then return i end end return 0 end
GetMacroInfo = function(key) local m = macroAt(key) if m then return m.name, m.icon, m.body end end
GetMacroBody = function(key) local m = macroAt(key) return m and m.body end
local function fire(event, ...) for _, fn in ipairs(handlers[event] or {}) do fn(...) end end
CreateMacro = function(name, icon, body) macros[#macros + 1] = { name = name, icon = icon, body = body } fire("UPDATE_MACROS") return #macros end
EditMacro = function(index, name, icon, body)
	assert(not combat, "EditMacro in combat")
	local m = macros[index]
	m.name, m.icon, m.body, edits = name or m.name, icon or m.icon, body or m.body, edits + 1
	fire("UPDATE_MACROS")
	return index
end

-- The addon -------------------------------------------------------------------------------------------------------------------
local layout = {}
local ns = {
	app = { keysStamp = 0, keys = {} }, char = { quick = { n = 0, slotless = 1 }, layout = layout }, db = {}, Secure = frame("Secure", UIParent, "SecureHandlerStateTemplate"),
	Dp = function(v) return v end, Screen = function() return 800, 400 end, Cutout = function() return 0 end, On = function() return true end, Dirty = function() end,
	Print = function(m) printed[#printed + 1] = m end, Session = function() return true end, Elements = function() return {} end,
	Grid = function() return { w = 800, h = 400, L = 0, T = 0, R = 0, B = 0, gap = 8, cluster = 8 } end,
	Listen = function(e, fn) handlers[e] = handlers[e] or {} table.insert(handlers[e], fn) end, Fire = fire,
	Place = function() return { link = "wheel", x = 0, y = 0, scale = 1, visible = true } end,
	AfterCombat = function(key, fn) if combat then jobs[key] = fn else fn() end end,
	Link = { Add = function() end, Anchor = function() end, Rect = function() return 700, 300 end, Offset = function() return 0, 0 end },
	Slotless = {
		Make = function(name, parent) local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate") b.icon = frame() return b end,
		Set = function(b, e) b.attrs.type, b.attrs.macro = e and e.kind, e and e.id return true end,
		Clear = function(b) b.attrs.type = nil end, HoldTip = function() end, Castable = function(id) return id end,
		Macro = function(e) return e.macro or e.id end, BarsLoaded = function() return true end,
		Release = function(b) b:RegisterForClicks("LeftButtonUp") b:SetAttribute("useOnKeyDown", false) end,
	},
}
ns.Slot = setmetatable({ Skin = function(f, icon) f.icon = icon or f.icon or frame() return { icon = f.icon } end, Secret = function() return false end }, { __index = function() return function() end end })
function ns.Element(def) def.apply(ns.Place(def.id)) return def end
local function target(name) local b = CreateFrame("Button", name, ns.Secure, "SecureActionButtonTemplate") b.icon = frame() b.attrs.type = "macro" return b end
ns.Wheel = { header = frame(), GEO = {}, targets = { enemy = target("TargetEnemy") } }
ForeverGoUI = ns
assert(loadfile(TOUCH .. "Buttons.lua"))("ForeverGo", ns)
assert(loadfile(TOUCH .. "GoActions.lua"))("ForeverGo", ns)
fire("FWT_READY") fire("PLAYER_ENTERING_WORLD")

local menu, rail, outside = ForeverywhereTouchMenu, ns.Buttons.rail, ns.Buttons.railOutside
local function endCombat() combat = false local list = jobs jobs = {} for _, fn in pairs(list) do fn() end end
local function reset() if rail.shown then rail:Hide() end setShown(GameMenuFrame, false) over = nil printed = {} end
local function saved() return macroAt("FG:GameMenu") end

-- 1. The "Game menu" action ------------------------------------------------------------------------------------------------------
local entry
for _, item in ipairs(ns.GoActions.List()) do if item.entry[1] == "GameMenu" then entry = item.entry end end
eq(entry[3], "/click ForeverGoGameMenu", "not the micro button")
eq(ns.GoActions.EnsureMacro(entry, "INV_Misc_Gear_01"), "FG:GameMenu")
-- The stub is worth something: a passed-on click does nothing, a real one with the mouse on it opens the menu.
click(MainMenuMicroButton, "LeftButton") eq(GameMenuFrame.shown, false, "the micro button ignores a passed-on click")
over = MainMenuMicroButton click(MainMenuMicroButton, "LeftButton") eq(GameMenuFrame.shown, true, "and takes a real one") reset()

-- Everything that runs the action runs its macro: a quick button, a target button, a wheel slot or action bar alike.
local quick, enemy = ForeverywhereTouchQuick1, TargetEnemy
quick.shown = true
ns.Buttons.SetQuick(1, { kind = "macro", id = "FG:GameMenu" })
ns.Buttons.SetButtonAction("target:enemy", { kind = "macro", macro = "FG:GameMenu", name = "Game menu", icon = 1 })
for _, button in ipairs({ quick, enemy }) do
	press(button, "LeftButton")
	eq(GameMenuFrame.shown, true, button.name .. " opens the game menu") eq(#printed, 0)
	press(button, "LeftButton")
	eq(GameMenuFrame.shown, true, "again leaves it open, as the list entry does")
	reset()
end
-- The list's own entry, through the same button: the list closes, the menu stays.
press(menu, "LeftButton") eq(rail.shown, true)
press(ns.Buttons.railEntries.gamemenu, "LeftButton") eq(GameMenuFrame.shown, true) eq(rail.shown, false) eq(ns.railOpen, false) eq(#printed, 0)
reset()
-- In combat the game refuses: nothing is blocked or thrown, and the player is told the way that works, as from the list.
combat = true
press(quick, "LeftButton")
eq(GameMenuFrame.shown, false) eq(#printed, 1) eq(printed[1], "Game Menu: press Back in combat.")
endCombat() reset()

-- A macro saved by an earlier version still names the micro button: it is mended once, out of combat, its icon kept.
local old = "/click MainMenuMicroButton"
saved().body, saved().icon, edits = old, 777, 0
combat = true fire("UPDATE_MACROS") eq(edits, 0, "not in combat") endCombat()
eq(edits, 1, "mended after combat, once") eq(saved().icon, 777, "its icon stays") eq(saved().body, "/click ForeverGoGameMenu")
press(quick, "LeftButton") eq(GameMenuFrame.shown, true, "a quick button saved before the fix works as it is") reset()
saved().body, edits = old .. "\n", 0
fire("PLAYER_ENTERING_WORLD") eq(edits, 1, "at login, a line break after it too")
fire("PLAYER_ENTERING_WORLD") fire("UPDATE_MACROS") eq(edits, 1, "never again")
-- One the player edited is theirs: kept as they wrote it, every time.
for _, body in ipairs({ "/stopcasting\n" .. old, old .. "\n/s MainMenuMicroButton is the cog", "/click MainMenuMicroButton RightButton" }) do
	saved().body, edits = body, 0
	fire("UPDATE_MACROS") fire("PLAYER_ENTERING_WORLD") eq(edits, 0, body) eq(saved().body, body)
end
saved().body = "/click ForeverGoGameMenu"
macros[#macros + 1] = { name = "Mine", icon = 1, body = old }
fire("UPDATE_MACROS") eq(macroAt("Mine").body, old, "the player's own macros are left alone")

-- 2. The cog: a tap opens the list, a hold the game menu ------------------------------------------------------------------------------
-- What a finger there touches: the open list's own layer over the cog (a button laid on it, else the tap-outside catcher).
local function atCog()
	for _, f in ipairs(frames) do if f.covers == menu and visible(f) then return f end end
	return visible(outside) and outside or menu
end
local function lift() moveTo(nil) end
-- What the app sends (GestureReducer.kt). A tap: the left click at release. A still finger: the right click at 450 ms, nothing at
-- release. A finger that moves on after that hold drags with the left button: let go on the cog it is a left click there.
local function tap() moveTo(atCog()) press(atCog(), "LeftButton") lift() end
local function hold(drift)
	moveTo(atCog())
	press(atCog(), "RightButton")
	moveTo(atCog())
	if drift then press(atCog(), "LeftButton") end
	lift()
end
-- Past the slop before 450 ms it is a left drag from the first: released elsewhere, it clicks nothing.
local function slideOff() moveTo(atCog()) lift() end
-- A two-finger turn holds the right button down from the first finger's place. The client sends no click after a drag.
local function turn()
	local f = atCog()
	moveTo(f)
	local drags = false
	for _, b in ipairs(f.drags) do drags = drags or b == "RightButton" end
	if not drags then press(f, "RightButton") end
	lift()
end
local function state(game, list, msg) eq(GameMenuFrame.shown, game, msg .. ": game menu") eq(rail.shown, list, msg .. ": list") eq(ns.railOpen or false, list, msg .. ": HUD told") end

tap() state(false, true, "a tap opens the list") tap() state(false, false, "another closes it")
local shows = 0
GameMenuFrame.scripts.OnShow = function() shows = shows + 1 end
hold() state(true, false, "a hold opens the game menu") eq(shows, 1, "once") eq(#printed, 0)
hold() state(true, false, "a second hold leaves it open, as the list entry does") eq(shows, 1)
reset() hold(true) state(true, false, "a finger that drifts on the cog after the hold does not open the list too")
reset() tap() state(false, true, "the next tap works") reset()
slideOff() state(false, false, "sliding off cancels") tap() state(false, true, "and leaves the next tap alone") reset()
turn() state(false, false, "a two-finger turn is not a hold")
-- With the list open: it goes, and the game menu comes.
tap() state(false, true, "the list") hold() state(true, false, "a hold over the open list") eq(outside.shown, false, "its catcher too")
reset() tap() slideOff() state(false, true, "sliding off the cog leaves the list") turn() state(false, true, "so does a turn") reset()

-- In combat the list is gone (its parent's driver) and the game refuses the menu: no blocked call, the same words as the action.
tap()
combat = true setShown(ns.Buttons.railParent, false) fire("PLAYER_REGEN_DISABLED")
hold() eq(GameMenuFrame.shown, false) eq(#printed, 1) eq(printed[1], "Game Menu: press Back in combat.") eq(ns.railOpen, false)
tap() eq(ns.railOpen, false, "a tap opens nothing in combat, as before") eq(#printed, 1)
setShown(ns.Buttons.railParent, true) endCombat() reset()
hold() state(true, false, "after combat") reset()

-- 3. Game Menu is the list's first entry, the others keep their order ---------------------------------------------------------------------
do
	local rows, names = {}, {}
	for _, b in pairs(ns.Buttons.railEntries) do rows[#rows + 1] = b end
	table.sort(rows, function(a, b) return a.point[5] > b.point[5] end)
	for i, b in ipairs(rows) do names[i] = b.name end
	eq(table.concat(names, ", "), "Game Menu, ForeverGo, Quick Options, Character, Spellbook, Professions, Talents, World Map, Quest Log, Social, Group Finder, Collections")
end

print("gamemenu_spec ok")
