-- Run from the repo root: lua app/src/test/lua/buttons_spec.lua
dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
local ADDON = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local combat = false
local function fail(msg) error(msg, 3) end
local function eq(a, b, msg) if a ~= b then fail((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a)) end end

local frames = {}
local frameMethods = {}
local fields = {}
for _, k in ipairs({ "NormalTexture", "PushedTexture", "HighlightTexture", "CheckedTexture", "SlotArt", "SlotBackground", "Border", "NewActionTexture", "Name", "TextOverlayContainer", "HotKey", "Count", "IconMask", "AutoCastOverlay", "icon", "cooldown", "fwtRing", "scripts", "drivers", "hooks", "refs", "text", "Text", "clicks", "face", "hit" }) do fields[k] = true end
local function newFrame(name, parent, template)
	local f = { name = name, parent = parent, shown = true, attrs = {}, points = {}, protected = not not (template and template:find("Secure")) }
	f.icon, f.cooldown, f.NormalTexture = nil, nil, nil
	return setmetatable(f, { __index = function(_, k)
		if fields[k] then return nil end
		return frameMethods[k] or function() end
	end })
end
local function guard(f, what) if combat and f.protected then error("protected call in combat: " .. what .. " on " .. tostring(f.name)) end end
function frameMethods.Show(f) guard(f, "Show") f.shown = true end
function frameMethods.Hide(f) guard(f, "Hide") f.shown = false end
function frameMethods.SetShown(f, v) guard(f, "SetShown") f.shown = not not v end
function frameMethods.IsShown(f) return f.shown end
function frameMethods.SetAttribute(f, k, v) guard(f, "SetAttribute") f.attrs[k] = v end
function frameMethods.GetAttribute(f, k) return f.attrs[k] end
function frameMethods.SetPoint(f, ...) guard(f, "SetPoint") f.points[#f.points + 1] = { ... } end
function frameMethods.ClearAllPoints(f) guard(f, "ClearAllPoints") f.points = {} end
function frameMethods.SetSize(f, w, h) guard(f, "SetSize") f.w, f.h = w, h end
function frameMethods.SetWidth(f, w) f.w = w end
function frameMethods.SetHeight(f, h) f.h = h end
function frameMethods.SetFrameLevel(f, l) f.level = l end
function frameMethods.SetColorTexture(f, ...) f.color = { ... } end
function frameMethods.SetGradient(f, o, a, b) f.gradient = { o, a, b } end
function frameMethods.EnableMouse(f, v) f.mouse = v end
function frameMethods.LockHighlight(f) f.lit = true end
function frameMethods.UnlockHighlight(f) f.lit = false end
function frameMethods.GetHeight(f) return f.h end
function frameMethods.SetEnabled(f, v) f.enabled = v end
function frameMethods.SetVerticalScroll(f, y) f.vscroll = y end
function frameMethods.GetVerticalScroll(f) return f.vscroll or 0 end
function frameMethods.SetScrollChild(f, c) f.scrollChild = c end
function frameMethods.SetFrameStrata(f, s) f.strata = s end
function frameMethods.SetScale(f, s) guard(f, "SetScale") f.scale = s end
function frameMethods.SetID(f, id) f.id = id end
function frameMethods.CreateTexture(f) local t = newFrame("tex", f) local list = rawget(f, "textures") or {} rawset(f, "textures", list) list[#list + 1] = t return t end
function frameMethods.CreateMaskTexture(f) return newFrame("mask", f) end
function frameMethods.CreateAnimationGroup(f) return newFrame("anims", f) end
function frameMethods.CreateAnimation(f) return newFrame("anim", f) end
-- Like WoW: a mouse script turns the frame's mouse on, also on a plain Frame, until EnableMouse(false).
local MOUSE_SCRIPTS = { OnEnter = true, OnLeave = true, OnMouseDown = true, OnMouseUp = true }
function frameMethods.SetScript(f, name, fn)
	f.scripts = f.scripts or {}
	f.scripts[name] = fn
	if MOUSE_SCRIPTS[name] then f.mouse = true end
end
-- Like WoW: a hook runs after the script already set, or becomes the script.
function frameMethods.HookScript(f, name, fn)
	f.hooks = f.hooks or {}
	f.hooks[name] = fn
	f.scripts = f.scripts or {}
	local old = f.scripts[name]
	f.scripts[name] = old and function(...) old(...) fn(...) end or fn
	if MOUSE_SCRIPTS[name] then f.mouse = true end
end
function frameMethods.SetFrameRef(f, k, v) f.refs = f.refs or {} f.refs[k] = v end
function frameMethods.CreateFontString(f) return newFrame("label", f) end
function frameMethods.SetText(f, t) f.text = t end
function frameMethods.SetTexture(f, path) f.texture, f.atlas = path, nil end
function frameMethods.GetAtlas(f) return f.atlas end
function frameMethods.GetTexture(f) return f.texture end
function frameMethods.SetAtlas(f, name) f.atlas = name end
function frameMethods.SetTexCoord(f, ...) f.coords = { ... } end
function frameMethods.RegisterForClicks(f, ...) f.clicks = { ... } end
function frameMethods.Setup(f, t) f.Text:SetText(t) end
function frameMethods.EnableMouseMotion(f, v) f.motion = v end
function frameMethods.SetPassThroughButtons(f, ...) guard(f, "SetPassThroughButtons") f.pass = { ... } end
function frameMethods.RegisterForDrag(f, ...) f.drags = { ... } end
function frameMethods.SetHitRectInsets(f, ...) f.hit = { ... } end
function frameMethods.SetAlpha(f, a) f.alpha = a end
local wraps = {}
SecureHandlerWrapScript = function(frame, script, header, pre, post)
	if type(pre) ~= "string" then error("Invalid pre-handler body") end
	wraps[frame] = { script = script, header = header, pre = pre, post = post }
end
-- One finger tap on a secure action button as the client runs it. The engine sends the down and the up click the button is
-- registered for, while it is visible. SecureHandlers' Wrapped_Click runs pre, the button's OnClick, then post. SecureActionButton_OnClick
-- (SecureTemplates.lua) acts on the down click when the "useOnKeyDown" attribute, or else the ActionButtonUseKeyDown CVar, says so,
-- else on the up click; addon buttons never get isSecureAction. Returns how many times the secure action ran.
local cvarKeyDown = true
local function visible(f)
	while f do
		if rawget(f, "shown") == false then return false end
		f = rawget(f, "parent")
	end
	return true
end
local function registered(f, which)
	for _, c in ipairs(rawget(f, "clicks") or {}) do
		if c == which or (c == "AnyUp" and which == "LeftButtonUp") or (c == "AnyDown" and which == "LeftButtonDown") then return true end
	end
	return false
end
local function tap(f)
	local acted = 0
	for _, down in ipairs({ true, false }) do
		if visible(f) and registered(f, down and "LeftButtonDown" or "LeftButtonUp") then
			local onDown = f.attrs.useOnKeyDown
			if onDown == nil then onDown = cvarKeyDown end
			if down == onDown and f.attrs.type then acted = acted + 1 end
			local wrap = wraps[f]
			if wrap and wrap.post:find("control:Hide()", 1, true) then wrap.header.shown = false end
			local scripts = rawget(f, "scripts")
			if scripts and scripts.PostClick then scripts.PostClick() end
		end
	end
	return acted
end

hooksecurefunc = function(obj, name, fn)
	if type(obj) == "string" then obj, name, fn = _G, obj, name end
	local orig = obj[name]
	obj[name] = function(...) if orig then orig(...) end fn(...) end
end
local jumped = 0
JumpOrAscendStart = function() jumped = jumped + 1 end
AscendStop = function() end

CreateFrame = function(kind, name, parent, template)
	local f = newFrame(name, parent, template)
	f.template, f.kind = template, kind
	if template and template:find("DialogHeaderTemplate") then f.Text = newFrame("headerText", f) end
	if template and template:find("ButtonFrameTemplate") then
		f.TitleContainer, f.CloseButton = { TitleText = newFrame("titleText", f) }, newFrame("blizzClose", f)
		function f:SetTitle(t) self.TitleContainer.TitleText.text = t end
	end
	if template and (template:find("ActionBarButtonTemplate") or template:find("PetActionButtonTemplate")) then
		f.icon, f.cooldown, f.NormalTexture = newFrame("icon"), newFrame("cd"), newFrame("normal")
	end
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end
UIParent = newFrame("UIParent")
InCombatLockdown = function() return combat end
RegisterStateDriver = function(f, state, cond) f.drivers = f.drivers or {} f.drivers[state] = cond end
SetPortraitTexture = function() end
GetPetActionInfo = function(i) if i <= 4 then return "act" .. i end end
GetPetActionCooldown = function() return 0, 0, 1 end
CooldownFrame_Set = function() end
ClearCursor = function() end
-- Action slots and the cursor, as the client keeps them. The quick path must never call these outside the one-time migration.
local picked, actions, cursor = {}, {}, nil
ClearCursor = function() cursor = nil end
GetCursorInfo = function() if cursor then return cursor[1], cursor[2] end end
HasAction = function(slot) return actions[slot] ~= nil end
GetActionInfo = function(slot) picked[#picked + 1] = "read" .. slot local a = actions[slot] if a then return a[1], a[2] end end
PickupAction = function(slot) picked[#picked + 1] = "pick" .. slot cursor, actions[slot] = actions[slot], cursor end
PlaceAction = function(slot) picked[#picked + 1] = "place" .. slot actions[slot], cursor = cursor, actions[slot] end
GetSpellInfo = function(id) return "spell" .. id end
GetMacroInfo = function(i) return "macro" .. i end

CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
local handlers, jobs, elements, byId, layout, fired = {}, {}, {}, {}, {}, {}
local ns = {
	char = { quick = { n = 2 }, layout = layout },
	db = {},
	app = { keysStamp = 4, keys = {
		{ rect = { 0.62, 0.85, 0.655, 0.925 }, key = "JUMP", point = "BOTTOMRIGHT", x = 168.5, y = 22, scale = 1, size = 42, minScale = 0.7, maxScale = 1.2 },
		{ rect = { 0.62, 0.75, 0.655, 0.825 }, key = "USE", point = "BOTTOMRIGHT", x = 59, y = 73, scale = 1.68, size = 38, minScale = 1, maxScale = 2.2 },
		{ rect = { 0, 0, 1, 1 }, key = "NOPE", point = "CENTER", x = 0, y = 0, scale = 1, size = 40 },
		{ rect = { 0.23, 0.9, 0.26, 0.97 }, key = "MIC", point = "BOTTOMLEFT", x = 192, y = 10, scale = 1, size = 26, minScale = 0.5, maxScale = 2 },
		{ rect = { 0, 0.58, 0.38, 1 }, key = "STICK", point = "BOTTOMLEFT", x = 0, y = 0, scale = 1, size = 316, height = 161, minScale = 0.5, maxScale = 1.5 },
		{ rect = { 0.62, 0.85, 0.655, 0.925 }, key = "JUMP" },
		{ key = "LATCH", point = "BOTTOMLEFT", x = 3, y = 8, scale = 1, size = 30, height = 114, minScale = 0.5, maxScale = 2 },
	} },
	opts = { wheel = true, quickButtons = true, petCluster = true },
	Secure = newFrame("Secure", UIParent, "SecureHandlerStateTemplate"),
	Dp = function(v) return v * 2 end,
	Screen = function() return 1664, 768 end,
	Print = function() end,
	dirty = 0,
}
function ns.Dirty(on) if on then ns.dirty = ns.dirty + 1 end end
function ns.On(k) return not not ns.opts[k] end
function ns.Cutout() return ns.Dp(37) end
function ns.Grid()
	local w, h = ns.Screen()
	return { w = w, h = h, L = ns.Cutout() + ns.Dp(10), T = ns.Dp(10), R = ns.Dp(16), B = ns.Dp(10), gap = ns.Dp(8), cluster = ns.Dp(16) }
end
function ns.Listen(e, fn) handlers[e] = handlers[e] or {} table.insert(handlers[e], fn) end
function ns.Fire(e, ...) fired[#fired + 1] = e for _, fn in ipairs(handlers[e] or {}) do fn(...) end end
function ns.Elements() return elements end
function ns.Place(id)
	local def = byId[id]
	local saved = layout[id] or def.default
	local out = {} for k, v in pairs(saved) do out[k] = v end
	return out
end
local function applyDef(def) ns.AfterCombat("layout:" .. def.id, function() def.apply(ns.Place(def.id)) end) end
function ns.Element(def)
	if not byId[def.id] then elements[#elements + 1] = def end
	byId[def.id] = def
	applyDef(def)
	return def
end
function ns.AfterCombat(key, fn) if combat then jobs[key] = fn else fn() end end
local function endCombat() combat = false local j = jobs jobs = {} for _, fn in pairs(j) do fn() end end
ns.Listen("FWT_LAYOUT", function(id) if byId[id] then applyDef(byId[id]) end end)

local ATLASES = {
	["UI-HUD-MicroMenu-GameMenu-Up"] = true,
	["UI-HUD-MicroMenu-SpellbookAbilities-Up"] = true,
	["UI-HUD-MicroMenu-SpecTalents-Up"] = true,
	["UI-HUD-MicroMenu-Questlog-Up"] = true,
	["UI-HUD-MicroMenu-GuildCommunities-Up"] = true,
	["UI-HUD-MicroMenu-Groupfinder-Up"] = true,
	["questlog-icon-setting"] = true, ["gamepad-radial-icon-bags"] = true, ["gamepad-ability-icon-jump"] = true,
}
-- The live menu atlas is the red "?". GetAtlasInfo returning that file must be rejected.
C_Texture = { GetAtlasInfo = function(name)
	if name == "UI-HUD-MicroMenu-GameMenu-Up" then return { file = [[Interface\Buttons\UI-MicroButton-WoW]] } end
	if name == "charactercreate-vignette-sides" then return { file = 1253496, leftTexCoord = 0.28, rightTexCoord = 0.62, topTexCoord = 0.28, bottomTexCoord = 0.29 } end
	if ATLASES[name] then return { w = 1 } end
end }
local function blizz(name)
	local f = newFrame(name)
	_G[name] = f
	return f
end
-- Frames the 16001 camelot client actually creates. Socials, QuickJoin, LFG and the map buttons are absent.
blizz("MainMenuBarBackpackButton")
blizz("GamepadMainActionBarFramePageUnitShortcutsActionBarActionButton7")
local characterBtn = blizz("CharacterMicroButton")
local spellbookBtn = blizz("SpellbookMicroButton")
blizz("PlayerSpellsMicroButton")
local talentBtn = blizz("TalentMicroButton")
local questBtn = blizz("QuestLogMicroButton")
local guildBtn = blizz("GuildMicroButton")
local lfdBtn = blizz("LFDMicroButton")
local gameMenuBtn = blizz("MainMenuMicroButton")
blizz("GameMenuFrame")
local function liveNormal(btn, atlas, texture, ...)
	local tex = newFrame("normal")
	local coords = { ... }
	function tex:GetAtlas() return atlas end
	function tex:GetTexture() return texture end
	function tex:GetTexCoord() return coords[1], coords[2], coords[3], coords[4] end
	function btn:GetNormalTexture() return tex end
end
liveNormal(gameMenuBtn, nil, [[Interface\Buttons\UI-MicroButton-WoW]], 0.1, 0.9, 0.2, 0.8)
liveNormal(spellbookBtn, "spellbook-live", nil)

-- ns.Slot lives in Wheel.lua (wheel_spec covers the look); here it records which frames wear it.
local skinned = {}
local function slotOf(owner) return skinned[owner] end
ns.Slot = {
	Skin = function(owner, icon)
		local s = skinned[owner] or { icon = icon or newFrame("icon", owner), selected = false, empty = true }
		skinned[owner] = s
		-- The real one hooks OnEnter and OnMouseDown, which turns the owner's mouse on.
		if rawget(owner, "mouse") == nil then owner.mouse = true end
		return s
	end,
	Size = function(owner, d, inset, dy) local s = skinned[owner] if s then s.d, s.inset, s.dy = d, inset, dy end end,
	Cooldown = function(owner, cooldown, units, swipe) local s = skinned[owner] if s then s.cooldown, s.swipe = cooldown, swipe end end,
	Shape = function() end,
	Selected = function(owner, on) local s = skinned[owner] if s then s.selected = not not on end end,
	Empty = function(owner, empty) local s = skinned[owner] if s then s.empty = empty end end,
	Press = function(owner, down) local s = skinned[owner] if s then s.down = down end end,
	Flash = function(owner, on) local s = skinned[owner] if s then s.flash = on end end,
	Secret = function(...) for i = 1, select("#", ...) do if select(i, ...) == "secret" then return true end end return false end,
	SetCooldown = function(cd, start, duration) if cd then cd.cd = { start, duration } end end,
}
ns.Slot.SkinAction = function(button) local s = ns.Slot.Skin(button, button.icon) s.action = true return s end
local function target(name) local f = newFrame(name) f.icon = ns.Slot.Skin(f).icon f.attrs.type, f.attrs.macrotext = "macro", "/" .. name return f end
ns.Wheel = { header = newFrame("wheelHeader"), targets = { enemy = target("tEnemy"), friend = target("tFriend"), clear = target("tClear") }, GEO = {}, Reach = function() return 230 end, Jump = function() return { x = 168.5, y = 22, size = 42 } end }
local forms = {}
GetNumShapeshiftForms = function() return #forms end
GetShapeshiftFormInfo = function(i) local f = forms[i] if f then return f.icon, f.active, true, f.spell end end
GetShapeshiftFormCooldown = function() return 0, 0, 1 end
-- ns.Link lives in Wheel.lua (wheel_spec covers it); the same rules here around a main-button centre the spec can move.
local center = { 1664 - 2 * 91, 768 - 2 * 105 }
local function corner(point, w, h)
	return point:find("LEFT") and 0 or point:find("RIGHT") and w or w / 2, point:find("TOP") and 0 or point:find("BOTTOM") and h or h / 2
end
ns.Link = { ids = {} }
function ns.Link.Center() return center[1], center[2] end
function ns.Link.Add(id) table.insert(ns.Link.ids, id) end
function ns.Link.Rect(place, w, h, point)
	local dx, dy = corner(point or "CENTER", w, h)
	return center[1] + ns.Dp(place.x) - dx, center[2] - ns.Dp(place.y) - dy
end
function ns.Link.Offset(l, t, w, h, point)
	local dx, dy = corner(point or "CENTER", w, h)
	return (l + dx - center[1]) / ns.Dp(1), (center[2] - t - dy) / ns.Dp(1)
end
function ns.Link.Anchor(frame, place, point)
	local scale = place.scale or 1
	frame:SetScale(scale)
	frame:ClearAllPoints()
	frame:SetPoint(point or "CENTER", UIParent, "TOPLEFT", (center[1] + ns.Dp(place.x)) / scale, -(center[2] - ns.Dp(place.y)) / scale)
end
ns.Wheel.GEO = { insetX = 91, insetY = 105 }
-- Slotless.lua (slotless_spec covers it): records each button's entry; refuses in combat like the real one.
ns.Slotless = {
	Make = function(name, parent, onSet) local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate") _G[name] = b b.onSet = onSet ns.Slot.Skin(b) return b end,
	Set = function(b, entry) if combat then return false end b.entry = entry b.attrs.type = entry and entry.kind return true end,
	Clear = function(b) b.entry = nil b.attrs.type = nil return true end,
	Key = function(entry) return entry and entry.kind .. ":" .. tostring(entry.id) end,
}
-- The migration's slot reads are the real ones.
local real
do
	real = { app = {}, Listen = function(e, fn) if e == "UPDATE_MACROS" then ns.Listen(e, fn) end end, Dirty = function() end, AfterCombat = ns.AfterCombat, Fire = ns.Fire }
	ForeverGoUI = real
	assert(loadfile(TOUCH .. "Slotless.lua"))("ForeverGo", real)
	ns.Slotless.FromSlot, ns.Slotless.BarsLoaded, ns.Slotless.Release, ns.Slotless.HoldTip = real.Slotless.FromSlot, real.Slotless.BarsLoaded, real.Slotless.Release, real.Slotless.HoldTip
	ns.Slotless.Macro, ns.Slotless.MacroEntry, ns.Slotless.Castable = real.Slotless.Macro, real.Slotless.MacroEntry, real.Slotless.Castable
end
local chunk = assert(loadfile(TOUCH .. "Buttons.lua"))
ForeverGoUI = ns
chunk("ForeverGo", ns)
ns.Fire("FWT_READY")

local api = ns.Buttons
local quickBtn = function(i) return _G["ForeverywhereTouchQuick" .. i] end

-- elements registered: quick 1-2, pet, menu, bags, stance and the keys. No chat button, no top shortcut row, no Game Menu button.
local ids = {}
for _, d in ipairs(elements) do assert(not ids[d.id], d.id .. " listed once") ids[d.id] = true end
assert(ids["quick:1"] and ids["quick:2"] and not ids["quick:3"], "quick elements by count")
assert(ids.pet and ids.menu and ids.bags and ids.stance and not ids.gear, "standing elements; Settings lives in the menu sheet")
for _, id in ipairs({ "chat", "character", "spellbook", "talents", "map", "quest", "social", "lfg", "gamemenu" }) do
	assert(not ids[id], id .. " is gone")
end
assert(not _G.ForeverywhereTouchChat and not _G.ForeverywhereTouchGameMenu and not _G.ForeverywhereTouchCharacter, "no ghost frames")

-- count show/hide
eq(quickBtn(1).shown, true) eq(quickBtn(2).shown, true) eq(quickBtn(3).shown, false, "quick 3 hidden")
-- Slot-free: secure action buttons with no action slot; a pool of 24.
eq(quickBtn(1).attrs.action, nil) eq(quickBtn(1).template, "SecureActionButtonTemplate") assert(quickBtn(24) and not quickBtn(25))

-- default column: second quick button one pitch above the first
eq(api.quickDefault(2).y - api.quickDefault(1).y, 38)
eq(api.quickDefault(7).x - api.quickDefault(1).x, 38, "second column")

-- Quick buttons, their grid, key saves and button actions are saved data: each marks it dirty so the app reloads before it
-- stops the game (SavedVariables reach disk only then).
local function marks(fn) local before = ns.dirty fn() return ns.dirty > before end
assert(marks(function() ns.AddQuick() end) and marks(function() ns.RemoveQuick(ns.char.quick.n) end), "add and remove mark dirty")
assert(marks(function() api.SetQuickGrid("gap", 6) end), "grid marks dirty")
assert(marks(function() api.saveKey("JUMP", { point = "BOTTOMRIGHT", x = 1, y = 2 }) end), "a key save marks dirty")
ns.db.keys = nil
assert(marks(function() api.SetButtonAction("bags", nil) end), "a button action marks dirty")
local quickBefore = ns.char.quick.n
-- Slot-free quick data: an add with an entry, a set and a remove of the middle each mark it; a refused change in combat does not.
assert(marks(function() ns.AddQuick({ kind = "spell", id = 772, name = "Rend" }) end), "add with an entry marks dirty")
assert(marks(function() api.SetQuick(1, { kind = "item", id = 929 }) end), "a set marks dirty")
assert(marks(function() ns.AddQuick() ns.AddQuick() ns.RemoveQuick(ns.char.quick.n - 1) end), "removing a middle one marks dirty")
combat = true
assert(not marks(function() api.SetQuick(1, nil) ns.RemoveQuick(1) ns.AddQuick() end), "refused in combat: nothing marked")
combat = false
while ns.char.quick.n > quickBefore do ns.RemoveQuick(ns.char.quick.n) end

-- add / remove bounds
for _ = 3, 24 do assert(ns.AddQuick()) end
eq(ns.char.quick.n, 24) eq(ns.AddQuick(), false, "add past 24")
eq(quickBtn(24).shown, true)
for _ = 24, 1, -1 do assert(ns.RemoveQuick(1)) end
eq(ns.char.quick.n, 0) eq(ns.RemoveQuick(1), false, "remove from empty") eq(ns.RemoveQuick(0), false, "remove 0")
eq(quickBtn(1).shown, false)
for i = 1, 12 do assert(not ids["quick:" .. i] or true) end
eq(#elements, 8, "standing elements stay after quick buttons are removed")
assert(ns.AddQuick() == 1) eq(#elements, 9, "re-added element listed again") eq(quickBtn(1).shown, true)

-- remove shifts places and entries together
local REND, SUNDER, CHARGE = { kind = "spell", id = 772, name = "Rend" }, { kind = "spell", id = 7386, name = "Sunder Armor" }, { kind = "spell", id = 100, name = "Charge" }
ns.AddQuick() ns.AddQuick()
api.SetQuick(2, SUNDER)
layout["quick:2"] = { point = "TOP", x = 5, y = 6, scale = 1, visible = true }
picked = {}
assert(ns.RemoveQuick(1))
eq(layout["quick:1"].point, "TOP", "place shifted down") eq(rawget(quickBtn(1), "entry"), SUNDER, "the entry with it")
eq(ns.char.quick.n, 2)
-- Three buttons with their own spells; the middle one goes: the others keep spell and place, nothing jumps, no slot touched.
ns.RemoveQuick(2) ns.RemoveQuick(1)
local v = ns.char.quick.v or 0
eq(ns.AddQuick(REND), 1) eq(ns.AddQuick(SUNDER), 2) eq(ns.AddQuick(CHARGE), 3)
assert(ns.char.quick.v > v, "every change counts")
layout["quick:1"] = { point = "BOTTOMRIGHT", x = 1, y = 1, scale = 1, visible = true }
layout["quick:2"] = { point = "BOTTOMRIGHT", x = 2, y = 2, scale = 1, visible = true }
layout["quick:3"] = { point = "BOTTOMRIGHT", x = 3, y = 3, scale = 1, visible = true }
picked = {}
assert(ns.RemoveQuick(2))
eq(api.QuickEntry(1), REND) eq(rawget(quickBtn(1), "entry"), REND) eq(layout["quick:1"].x, 1, "first: same spell, same place")
eq(api.QuickEntry(2), CHARGE) eq(rawget(quickBtn(2), "entry"), CHARGE) eq(layout["quick:2"].x, 3, "third, now second: spell and place together")
eq(api.QuickEntry(3), nil) eq(rawget(quickBtn(3), "entry"), nil, "the freed button holds nothing") eq(ns.char.quick.n, 2)
assert(api.RestoreQuick(2, SUNDER, { point = "BOTTOMRIGHT", x = 2, y = 2, scale = 1, visible = true }))
eq(api.QuickEntry(2), SUNDER) eq(layout["quick:2"].x, 2)
eq(api.QuickEntry(3), CHARGE) eq(layout["quick:3"].x, 3, "undo restores numbering and positions")
assert(ns.RemoveQuick(2))
eq(ns.AddQuick(), 3) eq(rawget(quickBtn(3), "entry"), nil, "a new button starts empty")
eq(#picked, 0, "no action slot read, picked up or placed in the quick path")
-- A native drop on a button stores its entry.
rawget(quickBtn(1), "onSet")(quickBtn(1), SUNDER) eq(api.QuickEntry(1), SUNDER)
ns.RemoveQuick(3) ns.RemoveQuick(2)
api.SetQuick(1, nil)
-- Migration: the .49 slot buttons (37, 38, 39) become entries; their slots are emptied; empty ones go; once only.
ns.char.quick.slotless = nil ns.char.quick.list = nil
ns.AddQuick() ns.AddQuick() ns.char.quick.slotless = nil
ns.AddQuick()
ns.char.quick.slotless = nil
ns.Actions = { MaxSlots = function() return { [37] = "Rend" } end }
actions = { [1] = { "spell", 6603 }, [37] = { "spell", 772 }, [39] = { "macro", 4 }, [61] = { "spell", 78 } }
layout["quick:3"] = { point = "BOTTOMRIGHT", x = 9, y = 9, scale = 1, visible = true }
local dirtyBefore = ns.dirty
eq(api.MigrateQuick(), true)
assert(ns.dirty > dirtyBefore, "the migration marks the data dirty")
eq(ns.char.quick.n, 2, "the empty one (old slot 38) went")
eq(api.QuickEntry(1).id, 772) eq(api.QuickEntry(1).max, true, "a Max Rank slot stays Max") eq(api.QuickEntry(1).name, "spell772")
eq(api.QuickEntry(2).kind, "macro") eq(api.QuickEntry(2).id, "macro4") eq(layout["quick:2"].x, 9, "its place came with it")
eq(actions[37], nil) eq(actions[39], nil, "our old slots emptied") eq(actions[1][2], 6603) eq(actions[61][2], 78, "the player's bars untouched")
eq(cursor, nil) eq(api.MigrateQuick(), false, "once only")
-- Not before the bars load.
ns.char.quick.slotless = nil actions = {} eq(api.MigrateQuick(), false) ns.char.quick.slotless = 1
ns.Actions = nil
ns.RemoveQuick(2) ns.RemoveQuick(1)
ns.AddQuick() ns.AddQuick()
layout["quick:2"] = { point = "TOP", x = 5, y = 6, scale = 1, visible = true }
ns.RemoveQuick(1)
eq(ns.char.quick.n, 1) ns.AddQuick()

-- option off hides
ns.opts.quickButtons = false ns.Fire("FWT_SETTING", "quickButtons")
eq(quickBtn(1).shown, false, "quickButtons off")
ns.opts.quickButtons = true ns.Fire("FWT_SETTING", "quickButtons")
eq(quickBtn(1).shown, true)

-- pet ring: 10 slots on radius, slot 1 on top, clockwise
local slots = api.petSlots(44, 10)
eq(#slots, 10) assert(math.abs(slots[1].x) < 1e-9 and math.abs(slots[1].y - 44) < 1e-9, "slot 1 top")
assert(slots[2].x > 0, "clockwise")
for _, s in ipairs(slots) do assert(math.abs(math.sqrt(s.x ^ 2 + s.y ^ 2) - 44) < 1e-9) end
local minPitch = math.huge
for i = 1, 10 do local a, b = slots[i], slots[i % 10 + 1] minPitch = math.min(minPitch, math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)) end
assert(minPitch >= 26, "slots do not overlap")
eq(api.petCondition(true, false), "[pet] show; hide") eq(api.petCondition(false, false), "hide") eq(api.petCondition(true, true), "show")
eq(_G.ForeverywhereTouchPet.drivers.visibility, "[pet] show; hide")
ns.Fire("FWT_EDIT", true) eq(_G.ForeverywhereTouchPet.drivers.visibility, "show", "edit forces pet")
ns.Fire("FWT_EDIT", false)
ns.opts.petCluster = false ns.Fire("FWT_SETTING", "petCluster") eq(_G.ForeverywhereTouchPet.drivers.visibility, "hide")
ns.opts.petCluster = true ns.Fire("FWT_SETTING", "petCluster")
ns.Fire("PET_BAR_UPDATE")
eq(_G.ForeverywhereTouchPet1.shown, true) eq(_G.ForeverywhereTouchPet5.shown, false, "empty pet slot hidden")

local function placed(id)
	for _, d in ipairs(elements) do if d.id == id then return d.default, d end end
end

local function near(a, b, msg) if math.abs(a - b) > 1e-6 then fail((msg or "") .. " expected " .. b .. " got " .. a) end end
local function centreOf(frame) local p = frame.points[#frame.points] return p[4] * (frame.scale or 1), -p[5] * (frame.scale or 1) end

-- Android keys: Use follows the live wheel, never an independently draggable element.
eq(#api.keyFrames, 4)
local jumpKey, micKey = api.keyFrames[1], api.keyFrames[2]
eq(jumpKey.key, "JUMP")
assert(ids["key:JUMP"] and not ids["key:USE"] and not ids["key:NOPE"], "key elements")
-- Jump: the crossbar's reserved Jump glyph on the black disc. The mic: no face, the app draws it. One voice element only.
eq(slotOf(jumpKey.face).icon.atlas, "gamepad-ability-icon-jump", "native Jump icon")
eq(micKey.key, "MIC") assert(ids["key:MIC"], "mic element")
local voices = 0
for _, d in ipairs(elements) do if d.name == "Voice" or d.id == "chat" then voices = voices + 1 end end
eq(voices, 1, "one voice element")
eq(micKey.frame.w, ns.Dp(26), "mic holder fills the app's 26 dp rect") assert(not micKey.face, "the app draws the mic")
local jumpPlace, jumpDef = placed("key:JUMP")
eq(jumpPlace.link, "wheel", "Jump linked to the cluster") eq(jumpPlace.x, -98.5) eq(jumpPlace.y, -62)
eq(jumpDef.link, "wheel") eq(jumpDef.minScale, 0.7) eq(jumpDef.maxScale, 1.2)
local micPlace = placed("key:MIC")
eq(micPlace.link, "wheel") eq(micPlace.x, -64) eq(micPlace.y, -82)
eq(jumpKey.frame.parent, ns.Secure, "key frames under the session header")
eq(jumpKey.frame.strata, "LOW")
eq(jumpKey.frame.w, ns.Dp(42), "holder is the app rect's base size")
-- On load the app's own place becomes a linked offset: the icon sits over the app's touch rect.
local jl = layout["key:JUMP"]
eq(jl.link, "wheel") near(jl.x, -98.5) near(jl.y, -62)
local jx, jy = centreOf(jumpKey.frame)
near(jx, 1664 - ns.Dp(168.5 + 21)) near(jy, 768 - ns.Dp(22 + 21), "Jump drawn on the app's rect")
assert(jumpKey.face and jumpKey.face.w == ns.Dp(42) * 0.9, "Jump icon inside the holder")
-- Jump presses like a wheel slot: the JUMP binding's functions still run, the face shows press depth, pushed frame, highlight
-- and the press flash until AscendStop; the face never takes the touch.
eq(jumpKey.face.mouse, false, "the app owns the touch")
JumpOrAscendStart()
local js = slotOf(jumpKey.face)
eq(jumped, 1, "Blizzard's jump still runs") eq(js.down, true, "pressed") eq(js.flash, true, "press flash") eq(jumpKey.face.lit, true, "highlight")
AscendStop()
eq(js.down, false, "released") eq(js.flash, false) eq(jumpKey.face.lit, false)
local ml = layout["key:MIC"]
near(ml.x, (ns.Dp(192 + 13) - center[1]) / 2) near(ml.y, (center[2] - (768 - ns.Dp(10 + 13))) / 2, "mic keeps the app's place")
-- Linked and screen places convert both ways; the app gets a screen place.
local back = api.keyScreen(jumpKey, jl)
eq(back.point, "BOTTOMRIGHT") near(back.x, 168.5) near(back.y, 22, "Jump round-trips to the app's place")
local micBack = api.keyScreen(micKey, ml)
eq(micBack.point, "BOTTOMLEFT") near(micBack.x, 192) near(micBack.y, 10)

-- The stick zone: an unlinked element with no icon, its holder the zone's own width and height. A move and a resize in Edit Mode
-- go to ForeverGoDB.keys like a key (guard.lua fails any C_EditMode write).
local stickKey = api.keyFrames[3]
eq(stickKey.key, "STICK") assert(ids["key:STICK"], "stick element") assert(not stickKey.face, "the app draws the stick")
assert(stickKey.def.option.key == "stickLock" and stickKey.def.option.label == "Lock stick", "the stick's panel gets Lock stick")
assert(jumpKey.def.option == nil, "no option on Jump")
local stickPlace, stickDef = placed("key:STICK")
eq(stickPlace.point, "BOTTOMLEFT") eq(stickPlace.link, nil, "the stick zone is a screen place") eq(stickDef.minScale, 0.5) eq(stickDef.maxScale, 1.5)
eq(stickKey.frame.w, ns.Dp(316)) eq(stickKey.frame.h, ns.Dp(161), "holder is the zone, not a square")
stickDef.onSave({ point = "BOTTOMLEFT", x = 40, y = 12, scale = 1.2, visible = true })
eq(ns.db.keys.stamp, 5, "stamp past the app's keysStamp") eq(ns.db.keys.STICK.point, "BOTTOMLEFT")
eq(ns.db.keys.STICK.x, 40) eq(ns.db.keys.STICK.y, 12) eq(ns.db.keys.STICK.scale, 1.2, "moved and resized")
local sb = api.keyScreen(stickKey, { point = "BOTTOMRIGHT", x = 30, y = 20, scale = 1.2 })
eq(sb.point, "BOTTOMRIGHT") near(sb.x, 30) near(sb.y, 20, "a screen place round-trips with a non-square size")
ns.db.keys = nil

-- Saving a move writes ForeverGoDB.keys with a stamp past the app's; the holder keeps that place until the app applied it.
api.saveKey("JUMP", { point = "BOTTOM", x = 40, y = 30, scale = 1.1, visible = true })
eq(ns.db.keys.stamp, 5, "stamp past the app's keysStamp") eq(ns.db.keys.JUMP.point, "BOTTOM") eq(ns.db.keys.JUMP.scale, 1.1)
api.saveKey("JUMP", { point = "BOTTOMRIGHT", x = 100, y = 30 })
eq(ns.db.keys.stamp, 6, "monotonic") eq(ns.db.keys.JUMP.scale, 1, "defaults filled")
assert(api.pendingKeys() == ns.db.keys)
layout["key:JUMP"] = nil
ns.Fire("FWT_READY")
local pend = layout["key:JUMP"]
eq(pend.link, "wheel") near(api.keyScreen(jumpKey, pend).x, 100, "a character loads the pending key place")
ns.app.keysStamp = 6
eq(api.pendingKeys(), nil, "applied by the app")
ns.db.keys = nil

-- Where the app has the Shift/Ctrl/Alt keys (Windows.lua starts docked windows right of them): the launch place from Settings.lua,
-- then a place saved in Edit Mode, once a reload gave it to the app.
local function latchAt(l, r, label)
	local a, b = api.latchEdges()
	if not l then return eq(a, nil, label) end
	near(a, l, label) near(b, r, label .. " right")
end
local atLaunch
local cutout = ns.Cutout
ns.Rect = function(name) if name == "latch" and atLaunch then return atLaunch[1], 500, atLaunch[2], 700 end end
ns.Cutout = function() return ns.Dp(36) end
latchAt(nil, nil, "off in the app")
atLaunch = { ns.Dp(36), ns.Dp(66) }
latchAt(ns.Dp(36), ns.Dp(66), "the launch place, off the cutout")
local function saveLatch(place)
	ns.app.keysStamp = 4
	api.saveKey("LATCH", place)
end
saveLatch({ point = "BOTTOMLEFT", x = 100, y = 8 })
latchAt(ns.Dp(36), ns.Dp(66), "saved, not reloaded: the app still has the old place")
local function reload() ns.Fire("FWT_READY") end
reload()
latchAt(ns.Dp(100), ns.Dp(130), "moved")
saveLatch({ point = "BOTTOMLEFT", x = 3, y = 8, scale = 2 }) reload()
latchAt(ns.Dp(36), ns.Dp(96), "only resized: still off the cutout")
saveLatch({ point = "BOTTOMRIGHT", x = 10, y = 8 }) reload()
latchAt(1664 - ns.Dp(40), 1664 - ns.Dp(10), "on the right")
saveLatch({ point = "BOTTOMLEFT", x = 3, y = 8, visible = false }) reload()
latchAt(nil, nil, "hidden in Edit Mode")
atLaunch = nil
saveLatch({ point = "BOTTOMLEFT", x = 3, y = 8 }) reload()
latchAt(ns.Dp(36), ns.Dp(66), "hidden at launch, shown since")
ns.app.keysStamp = 99 reload()
latchAt(nil, nil, "the app applied the save: its own rect counts again")
ns.db.keys, ns.app.keysStamp, ns.Cutout = nil, 6, cutout
-- Edit Mode Save hands the linked place to onSave: the app receives a screen place.
jumpDef.onSave({ link = "wheel", x = -98.5, y = -62, scale = 1, visible = true })
eq(ns.db.keys.JUMP.point, "BOTTOMRIGHT") near(ns.db.keys.JUMP.x, 168.5) near(ns.db.keys.JUMP.y, 22, "reset Jump syncs the app's default spot")
-- The wheel moved 50 dp left: Jump's linked place follows, and the app is told the new screen place.
center[1] = center[1] - ns.Dp(50)
jumpDef.onSave(jumpDef.default)
near(ns.db.keys.JUMP.x, 168.5 + 50, "Jump follows the wheel to the app")
center[1] = center[1] + ns.Dp(50)
ns.db.keys = nil
ns.app.keysStamp = 4
ns.Fire("FWT_READY")

-- One source of truth for the linked keys. Screen places saved before the wheel link (the S26's .45 state: Jump 196.2 / 29,
-- the mic 164.3 / 17, stamp 2) go once per account; Use is not linked and keeps its place.
ns.db.keysLinked = nil
ns.db.keys = { stamp = 2, JUMP = { point = "BOTTOMRIGHT", x = 196.2, y = 29, scale = 1 }, MIC = { point = "BOTTOMLEFT", x = 164.3, y = 17, scale = 1 }, USE = { point = "BOTTOMRIGHT", x = 60, y = 70, scale = 1.68 } }
ns.Fire("FWT_READY")
eq(ns.db.keys.JUMP, nil, "stale Jump place dropped") eq(ns.db.keys.MIC, nil, "stale mic place dropped") eq(ns.db.keys.USE.x, 60, "Use kept") eq(ns.db.keysLinked, 1)
ns.db.keys.JUMP = { point = "BOTTOMRIGHT", x = 196.2, y = 29, scale = 1 }
ns.Fire("FWT_READY")
eq(ns.db.keys.JUMP.x, 196.2, "the migration runs once")
ns.db.keys = nil
-- The app holds a Jump place the wheel does not put it at: laid out at its linked spot, Jump sends that spot to the app.
local appJump = jumpKey.app
jumpKey.app = { point = "BOTTOMRIGHT", x = 196.2, y = 29, scale = 1, visible = true }
layout["key:JUMP"] = nil
ns.Fire("FWT_LAYOUT", "key:JUMP")
eq(ns.db.keys.stamp, 5, "past the app's keysStamp") eq(ns.db.keys.JUMP.point, "BOTTOMRIGHT")
near(ns.db.keys.JUMP.x, 168.5) near(ns.db.keys.JUMP.y, 22, "the app gets the linked spot")
ns.db.keys = nil
jumpKey.app = appJump
ns.Fire("FWT_LAYOUT", "key:JUMP")
eq(ns.db.keys, nil, "nothing written while the app's rect matches the icon")
jumpKey.app = { point = "BOTTOMRIGHT", x = 196.2, y = 29, scale = 1, visible = true }
ns.EditMode = { IsOpen = function() return true end }
ns.Fire("FWT_LAYOUT", "key:JUMP")
eq(ns.db.keys, nil, "Edit Mode hands places off only on Save")
ns.EditMode = nil
jumpKey.app = appJump

-- The phone is folded while playing: the wheel keeps its distance from the right edge, so the mic's offset from it lands elsewhere
-- from the left. Nothing is saved, and the mic is back on the app's place, also after folding again.
do
	local W, H = ns.Screen()
	local oldScreen, oldX = ns.Screen, center[1]
	for _, w in ipairs({ W * 0.5, W, W * 0.5, W }) do
		ns.Screen = function() return w, H end
		center[1] = oldX - W + w
		ns.Fire("FWT_LAYOUT", "key:MIC")
		eq(ns.db.keys, nil, "another screen width is no move of the mic")
		ns.Fire("FWT_SCREEN")
		eq(ns.db.keys, nil, "nothing saved after the change")
		near(api.keyScreen(micKey, layout["key:MIC"]).x, micKey.app.x, "mic back on the app's place")
	end
	ns.Screen, center[1] = oldScreen, oldX
end

-- The other screen's stick zone has another size: the element takes it with the app's places.
do
	local oldScreen, key = ns.Screen, nil
	for _, k in ipairs(api.keyFrames) do if k.key == "STICK" then key = k end end
	local size, height = key.entry.size, key.entry.height
	local W, H = ns.Screen()
	ns.Screen = function() return W * 0.5, H end
	key.entry.size, key.entry.height = 316, 315
	ns.Fire("FWT_SCREEN")
	eq(key.size, 316, "stick zone width") eq(key.h, 315, "stick zone height") near(key.frame.w, ns.Dp(316), "drawn at it")
	eq(ns.db.keys, nil, "nothing saved")
	ns.Screen, key.entry.size, key.entry.height = oldScreen, size, height
	ns.Fire("FWT_SCREEN")
	eq(key.size, size, "and back")
end

-- Menu: the settings cog on the black disc; Bags: the gamepad radial bag glyph. Both linked to the cluster.
local menuPlace, menuDef = placed("menu")
eq(menuPlace.visible, true) eq(menuPlace.link, "wheel", "menu linked") eq(menuPlace.x, 59) eq(menuPlace.y, -79)
assert(menuDef.frame == _G.ForeverywhereTouchMenu, "menu element")
eq(_G.ForeverywhereTouchMenu.icon.atlas, "questlog-icon-setting", "native cog")
eq(slotOf(_G.ForeverywhereTouchMenu).empty, true, "cog on the black disc") eq(slotOf(_G.ForeverywhereTouchMenu).inset, 0.2)
eq(slotOf(_G.ForeverywhereTouchMenu).dy, -0.005, "cog moved to its measured centre")
eq(_G.ForeverywhereTouchMenu.w, ns.Dp(32), "32 dp")
ATLASES["questlog-icon-setting"] = true
local bagsPlace, bagsDef = placed("bags")
eq(bagsPlace.link, "wheel", "bags linked") eq(bagsPlace.x, 9) eq(bagsPlace.y, -77)
eq(bagsDef.frame, _G.ForeverywhereTouchBags) eq(_G.ForeverywhereTouchBags.icon.atlas, "gamepad-radial-icon-bags")
-- The cluster spots keep >= 4 dp from each other and from the wheel's main button, targets and Jump (dp from the main centre).
do
	local spots = {
		{ 0, 0, 64 }, { 55, 38, 32 }, { -47, -52, 32 }, { 59 * math.cos(math.rad(45)), -59 * math.sin(math.rad(45)), 32 }, { -98.5, -62, 42 },
		{ 59, -79, 32 }, { 9, -77, 36 }, { -64, -82, 26 },
	}
	for i = 1, #spots do
		for j = i + 1, #spots do
			local a, b = spots[i], spots[j]
			local gap = math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) - (a[3] + b[3]) / 2
			assert(gap >= 4, "cluster spots " .. i .. " and " .. j .. " only " .. gap .. " dp apart")
		end
		local a = spots[i]
		assert(a[2] - a[3] / 2 >= 10 - 105 - 1e-9 and a[1] + a[3] / 2 <= 91 - 16 + 1e-9, "spot " .. i .. " inside the grid")
	end
end
-- Linked buttons follow the main button.
local mx, my = centreOf(_G.ForeverywhereTouchMenu)
near(mx, center[1] + ns.Dp(59)) near(my, center[2] + ns.Dp(79))
center[2] = center[2] - ns.Dp(30)
ns.Fire("FWT_LAYOUT", "menu")
local mx2, my2 = centreOf(_G.ForeverywhereTouchMenu)
near(mx2, mx) near(my2, my - ns.Dp(30), "menu moved with the wheel")
center[2] = center[2] + ns.Dp(30)
ns.Fire("FWT_LAYOUT", "menu")
for _, id in ipairs({ "menu", "bags", "stance", "key:JUMP", "key:MIC" }) do
	local listed = false
	for _, have in ipairs(ns.Link.ids) do listed = listed or have == id end
	assert(listed, id .. " re-laid with the wheel")
end

-- The rail: the cog closes an open rail from a secure snippet; an insecure post-click opens a closed one, out of combat only.
local rail = api.rail
local menuBtn = _G.ForeverywhereTouchMenu
assert(menuBtn.protected and menuBtn.refs.rail == rail and menuBtn.attrs._onclick:find("Hide") and not menuBtn.attrs._onclick:find(":Show(", 1, true), "cog closes the rail securely")
assert(rail.protected and rail.shown == false, "rail is a hidden secure frame")
local function tapMenu()
	menuBtn.scripts.PreClick()
	if rail.shown then rail.shown = false rail.scripts.OnHide() end
	menuBtn.scripts.PostClick()
end
eq(api.railParent.drivers.visibility, "[combat] hide; show", "the rail's secure parent is hidden by combat")
assert(rail.parent == api.railParent and api.railParent.parent == ns.Secure, "rail under its secure parent")
-- The UI underneath is never faded or hidden: no SetAlpha on the cluster or the minimap while the rail is open.
local alphaWrites = 0
for _, f in ipairs({ ns.Wheel.header, _G.ForeverywhereTouchBags, api.stanceRoot, ns.Wheel.targets.enemy }) do
	f.SetAlpha = function() alphaWrites = alphaWrites + 1 end
end
tapMenu()
eq(rail.shown, true, "cog opens the rail") eq(ns.railOpen, true) eq(ns.menuOpen, true)
eq(alphaWrites, 0, "nothing under the rail is faded")
eq(rawget(_G.ForeverywhereTouchMenu, "alpha") or 1, 1, "the cog stays")
local relaid = {} for _, e in ipairs(fired) do relaid[e] = true end
eq(relaid.FWT_MENU, true, "HUD told")
tapMenu()
eq(rail.shown, false, "cog closes the rail") eq(ns.railOpen, false)
combat = true tapMenu() eq(rail.shown, false, "no opening in combat") eq(ns.railOpen or false, false) combat = false
ns.Fire("FWT_MENU", true) eq(rail.shown, true, "FWT_MENU true opens") ns.Fire("FWT_MENU", false) eq(rail.shown, false, "FWT_MENU false closes")
-- Combat starts with the rail open: it counts as closed at once and stays closed after combat.
tapMenu()
combat = true ns.Fire("PLAYER_REGEN_DISABLED")
eq(ns.railOpen, false, "marked closed") eq(ns.menuOpen, false) eq(alphaWrites, 0)
endCombat()
eq(rail.shown, false, "stays closed after combat") eq(ns.railOpen, false)

-- No secure action of their own.
local PLAIN = { forevergo = true, quickoptions = true, spellbook = true }
local taps = 0
ns.BeaconMenu = function()
	eq(ns.railOpen, false, "closed before the app is told")
	taps = taps + 1
end
local expect = { "forevergo", "quickoptions", "character", "spellbook", "professions", "talents", "map", "quest", "social", "lfg", "gamemenu" }
local made = 0 for _ in pairs(api.railEntries) do made = made + 1 end
eq(made, #expect, "no Achievements, Adventure Guide, Collections or Shop without a micro button")
-- Every button acts exactly once per tap and closes the rail, with ActionButtonUseKeyDown on (the client default) and off.
for _, keyDown in ipairs({ true, false }) do
	cvarKeyDown = keyDown
	for _, id in ipairs(expect) do
		local button = api.railEntries[id]
		assert(button and button.parent == api.railChild and button.protected and button.template == "SecureActionButtonTemplate", id)
		assert(slotOf(button) and slotOf(button).empty == (id == "quickoptions") and button.icon and button.icon.parent == button, id .. " round slot with its micro icon")
		assert(wraps[button] and wraps[button].header == rail and wraps[button].pre == "return nil, true" and wraps[button].post:find("control:Hide()", 1, true), id .. " hides the rail securely")
		eq(button.clicks[1], "LeftButtonUp", id) eq(button.attrs.useOnKeyDown, false, id .. " acts on release")
		if not PLAIN[id] then eq(button.attrs.type == "click" or button.attrs.type == "macro", true, id) end
		assert(button.name and button.text.text == button.name, id .. " has its name label")
		tapMenu()
		eq(rail.shown, true, id)
		eq(tap(button), PLAIN[id] and 0 or 1, id .. " fires once (key down " .. tostring(keyDown) .. ")")
		eq(ns.railOpen, false, id .. " closed the rail")
		rail.shown = false
	end
end
cvarKeyDown = true
eq(api.railEntries.forevergo.attrs.type, nil, "ForeverGo runs no secure action")
eq(api.railEntries.quickoptions.attrs.type, nil) eq(taps, 2, "Quick Options: once for each tap, for no other entry")
eq(api.railEntries.gamemenu.attrs.clickbutton, _G.ForeverGoGameMenu, "Game Menu: the shared button, not MainMenuMicroButton (IsMouseOver gate)")
local opened, openedPage = nil, "unset"
ns.Hub = { Open = function(page) opened, openedPage = ns.railOpen, page end }
api.railEntries.forevergo.scripts.PostClick()
eq(opened, false, "ForeverGo opens the hub after the rail released the cluster") eq(openedPage, nil, "on its last page")
eq(api.railEntries.forevergo.name, "ForeverGo")
eq(api.railEntries.forevergo.icon.texture, api.CREST, "the crest")
assert(not api.railEntries.actions and not api.railEntries.settings, "no Actions or Edit HUD entries")
eq(api.railEntries.map.name, "World Map")
eq(api.railEntries.lfg.name, "Group Finder")
-- Spellbook opens our touch book (no secure action); Blizzard's spellbook stays on its own key.
eq(api.railEntries.spellbook.attrs.clickbutton, nil) eq(api.railEntries.spellbook.attrs.type, nil)
local bookOpens = 0
ns.Book = { Open = function() bookOpens = bookOpens + 1 end }
api.railEntries.spellbook.scripts.PostClick()
eq(bookOpens, 1, "the rail's Spellbook opens our book") ns.Book = nil
eq(api.railEntries.character.attrs.clickbutton, characterBtn)
eq(api.railEntries.map.attrs.type, "click") eq(api.railEntries.map.attrs.clickbutton, _G.ForeverGoToggleWorldMap) eq(api.railEntries.map.attrs.macrotext, nil)
eq(api.railEntries.professions.attrs.type, "click") eq(api.railEntries.professions.attrs.clickbutton, _G.ForeverGoToggleProfessions, "Professions without its micro button: the Professions helper") eq(api.railEntries.professions.attrs.macrotext, nil)
do
	local maps, profs = 0, 0
	ToggleWorldMap = function() maps = maps + 1 end
	ToggleProfessionsBook = function() profs = profs + 1 end
	_G.ForeverGoToggleWorldMap.scripts.OnClick()
	_G.ForeverGoToggleProfessions.scripts.OnClick()
	eq(maps, 1, "map helper calls ToggleWorldMap")
	eq(profs, 1, "professions helper calls ToggleProfessionsBook")
	ToggleWorldMap, ToggleProfessionsBook = nil, nil
end
-- The Game Menu snippet in a restricted-like environment: the menu shows out of combat only (gamemenu_spec runs it end to end).
do
	local button, shown = _G.ForeverGoGameMenu, nil
	assert(button.protected and button.refs.gamemenu == GameMenuFrame, "a secure button with a ref to GameMenuFrame")
	local menuHandle = { Show = function(_, skip) shown = skip end }
	local function run(inCombat)
		shown = false
		local env = { PlayerInCombat = function() return inCombat end }
		assert(load("local self, button, down = ...\n" .. button.attrs._onclick, "game", "t", env))({ GetFrameRef = function(_, label) return label == "gamemenu" and menuHandle or nil end }, "LeftButton", false)
		return shown
	end
	eq(run(false), true, "Game Menu opens without writing statehidden")
	eq(run(true), false, "no Show of an unprotected frame in combat")
end

-- Labels are always there (no hold-to-show): the name to the button's left, right-justified, and the icon sits in the round slot.
for id, button in pairs(api.railEntries) do
	local pt = button.text.points[1]
	eq(pt[1], "RIGHT") eq(pt[2], button) eq(pt[3], "LEFT") assert(pt[4] < 0, id .. " label left of the slot")
	assert(not (button.scripts and button.scripts.OnMouseDown), id .. " no hold-to-show tooltip")
	assert(slotOf(button) and slotOf(button).icon == button.icon and (slotOf(button).empty == false or id == "quickoptions"), id .. " icon inside the ns.Slot circle")
	assert(type(button.icon.atlas) ~= "string", id .. " not a micro-menu atlas")
end
eq(rawget(api.railEntries.character.icon, "coords")[2], 1, "Character: the player portrait, uncropped")
assert(api.railEntries.spellbook.icon.texture:find("Interface\\Icons\\", 1, true), "file icons for the rest")
assert(api.railScrim and api.railScrim.parent == UIParent and rawget(api.railScrim, "mouse") ~= true, "scrim on UIParent (not under the combat-hidden secure parent), no mouse")
assert(api.railScrim.strata == "DIALOG" and type(rawget(api.railScrim, "level")) == "number" and api.railScrim.level < api.railEntries.character.level, "scrim at DIALOG, under the buttons")
do
	local textures = rawget(api.railScrim, "textures")
	eq(#textures, 1, "one smooth texture, no stepped strips")
	local vig = textures[1]
	eq(vig.texture, 1253496, "the character-create side vignette file") eq(rawget(vig, "color"), nil, "not a plain colour")
	local c = vig.coords
	eq(c[1], 0.62) eq(c[2], 0.28, "mirrored: dark end on the right")
	assert(c[3] == c[4] and math.abs(c[3] - 0.285) < 1e-9, "sampled on the vignette's own texel row, no atlas bleed")
	eq(vig.points[1][1], "TOPRIGHT") eq(vig.points[2][1], "BOTTOMRIGHT")
end
-- The scrim follows the rail out of combat and is hidden at once when combat starts.
eq(api.railScrim.shown, false, "hidden while the rail is closed")
tapMenu() rail.scripts.OnShow() eq(api.railScrim.shown, true, "shown with the rail")
rail.shown = false rail.scripts.OnHide() eq(api.railScrim.shown, false, "hidden with the rail")
tapMenu() rail.scripts.OnShow() combat = true ns.Fire("PLAYER_REGEN_DISABLED") eq(api.railScrim.shown, false, "combat hides it at once")
endCombat() rail.shown = false
local diag = table.concat(api.RailDebug(), "\n")
assert(diag:find("scrim:", 1, true) and diag:find("strata", 1, true) and diag:find("level", 1, true) and diag:find("rail:", 1, true), "/fwtouch rail lines")
local bar = api.railStrip
eq(bar.w, ns.Dp(4), "thin 4 dp scrollbar") eq(bar.points[1][2], api.railScroll, "hugging the column") eq(bar.points[1][3], "TOPRIGHT")
assert(api.railChild.parent == api.railScroll and api.railScroll.scrollChild == api.railChild and api.railScroll.mouse == true, "a mouse-enabled ScrollFrame holds the buttons")

-- Tap outside: our full-screen button under the rail, shown with it out of combat only; in combat it never shows.
local outside = api.railOutside
assert(outside.parent == UIParent and outside.strata == "DIALOG" and not outside.protected, "own insecure catcher")
tapMenu() rail.scripts.OnShow() eq(outside.shown, true, "shown with the rail")
outside.scripts.OnClick() eq(rail.shown, false, "tap outside closes") eq(ns.railOpen, false)
rail.scripts.OnHide() eq(outside.shown, false, "goes with the rail")
tapMenu() combat = true outside.shown = false rail.scripts.OnShow() eq(outside.shown, false, "not shown in combat")
outside.shown = true outside.scripts.OnClick() eq(rail.shown, true, "in combat a stray tap does nothing")
ns.Fire("PLAYER_REGEN_DISABLED") eq(outside.shown, false, "combat hides the catcher")
endCombat() eq(rail.shown, false)

blizz("CollectionsMicroButton")
ns.Fire("PLAYER_ENTERING_WORLD")
assert(api.railEntries.collections and not api.railEntries.shop, "Collections appears once its micro button exists")
eq(api.railEntries.collections.attrs.clickbutton, _G.CollectionsMicroButton)
for _, name in ipairs({ "ProfessionMicroButton", "AchievementMicroButton", "EJMicroButton", "StoreMicroButton" }) do blizz(name) end
ns.Fire("PLAYER_ENTERING_WORLD")
eq(api.railEntries.professions.attrs.clickbutton, _G.ProfessionMicroButton)
eq(api.railEntries.achievements.attrs.clickbutton, _G.AchievementMicroButton)
eq(api.railEntries.guide.attrs.clickbutton, _G.EJMicroButton)
eq(api.railEntries.guide.name, "Adventure Guide")
do
	local want = { "Game Menu", "ForeverGo", "Quick Options", "Character", "Spellbook", "Professions", "Talents", "World Map", "Quest Log", "Achievements", "Social", "Group Finder", "Adventure Guide", "Collections", "Shop" }
	local rows = {}
	for _, button in pairs(api.railEntries) do
		if button.shown then rows[#rows + 1] = button end
	end
	table.sort(rows, function(a, b) return a.points[1][5] > b.points[1][5] end)
	eq(#rows, #want, "every live micro button in the rail")
	for i, name in ipairs(want) do eq(rows[i].name, name, "rail row " .. i) end
	for _, button in ipairs(rows) do assert(button.name == "Character" or button.name == "ForeverGo" or button.name == "Quick Options" or button.icon.texture:find("Interface\\Icons\\", 1, true), button.name .. ": file icon") end
end

-- A rebuild never opens or closes the rail on its own.
for _, event in ipairs({ "FWT_READY", "PLAYER_ENTERING_WORLD", "FWT_SCREEN" }) do
	rail.shown = false
	ns.Fire(event)
	eq(rail.shown, false, event .. " keeps the rail closed")
	rail.shown = true
	ns.Fire(event)
	eq(rail.shown, true, event .. " leaves an open rail open")
end
rail.shown = false

local function railAt(w, h)
	local oldS, oldD = ns.Screen, ns.Dp
	ns.Screen = function() return w, h end
	ns.Dp = function(v) return v * h / 384 end
	center[1], center[2] = w - ns.Dp(91), h - ns.Dp(105)
	ns.Fire("FWT_SCREEN")
	local g, dp = ns.Grid(), ns.Dp
	local list = {}
	for _, id in ipairs({ "gamemenu", "forevergo", "quickoptions", "character", "spellbook", "professions", "talents", "map", "quest", "achievements", "social", "lfg", "guide", "collections", "shop" }) do
		if api.railEntries[id] then list[#list + 1] = api.railEntries[id] end
	end
	local scroll, child = api.railScroll, api.railChild
	local d, step = dp(40), dp(46)
	for i, button in ipairs(list) do
		eq(button.w, d, "40 dp slots " .. w) eq(button.h, d)
		local p = button.points[1]
		eq(p[1], "TOPRIGHT") eq(p[2], child) eq(p[3], "TOPRIGHT") eq(p[4], 0)
		assert(math.abs(p[5] + (i - 1) * step) < 1e-6, "6 dp gaps, top to bottom " .. w)
	end
	local sp = scroll.points[1]
	eq(sp[1], "TOPRIGHT") eq(sp[2], UIParent) eq(sp[4], -g.R, "column flush to the right safe edge " .. w)
	assert(math.abs(sp[5] + g.T + dp(6)) < 1e-6, "starts 6 dp under the top safe edge " .. w)
	local _, t = ns.Link.Rect(ns.Place("menu"), dp(32), dp(32))
	assert(math.abs(-sp[5] + scroll.h - (t - dp(6))) < 1e-6, "ends 6 dp above the cog " .. w)
	assert(math.abs(child.h - (#list * step - dp(6))) < 1e-6, "child holds every entry " .. w)
	assert(child.h > scroll.h and api.railStrip.shown == true, "overflow: scrollbar hint shown " .. w)
	assert(math.abs(api.railScrim.w - w * 0.45) < 1e-6, "scrim 45% wide " .. w)
	assert(math.abs(rawget(api.railScrim, "textures")[1].w - w * 0.45 / 0.73) < 1e-6, "vignette fade spans the scrim " .. w)
	-- Clamp at both ends.
	local max = child.h - scroll.h
	api.RailScrollTo(-50) eq(scroll.vscroll, 0, "clamped at the top " .. w)
	api.RailScrollTo(1e9) assert(math.abs(scroll.vscroll - max) < 1e-6, "clamped at the bottom " .. w)
	api.RailScrollTo(0)
	-- Tap vs drag: under the 8 dp slop nothing scrolls and the buttons stay enabled; past it the column follows the finger and the
	-- buttons are disabled until the finger lifts.
	api.RailTrack(true, true, 500)
	api.RailTrack(true, true, 500 + dp(8) - 1)
	eq(scroll.vscroll, 0, "a tap does not scroll " .. w) eq(list[1].enabled ~= false, true, "buttons stay live for a tap")
	api.RailTrack(false, true, 500 + dp(8) - 1)
	api.RailTrack(true, true, 500)
	api.RailTrack(true, true, 500 + dp(30))
	eq(list[3].name, "Quick Options") eq(list[3].enabled, false, "a scroll that ends on it sends nothing " .. w)
	eq(list[1].enabled, false, "a drag disables the buttons so the release does not activate " .. w)
	assert(math.abs(scroll.vscroll - dp(30)) < 1e-6, "finger up scrolls the content up " .. w)
	api.RailTrack(true, true, 500 + dp(1e6))
	assert(math.abs(scroll.vscroll - max) < 1e-6, "drag clamped " .. w)
	api.RailTrack(false, true, 0)
	eq(list[1].enabled, true, "buttons live again after release " .. w)
	api.RailScrollTo(0)
	ns.Screen, ns.Dp = oldS, oldD
	center[1], center[2] = 1664 - 2 * 91, 768 - 2 * 105
	ns.Fire("FWT_SCREEN")
end
railAt(1472, 652)
railAt(1734, 768)
eq(taps, 2, "scrolling and laying out count nothing")

local function secure(frame, target)
	if target then
		eq(frame.attrs.type, "click", frame.name)
		eq(frame.attrs.clickbutton, target, frame.name)
	end
	eq(frame.clicks[1], "LeftButtonUp", frame.name) eq(#frame.clicks, 1, frame.name) eq(frame.attrs.useOnKeyDown, false, frame.name)
	for _, keyDown in ipairs({ true, false }) do
		cvarKeyDown = keyDown
		local was = frame.shown
		frame.shown = true
		eq(tap(frame), target and 1 or 0, frame.name .. " fires once per tap")
		frame.shown = was
	end
	cvarKeyDown = true
	assert(frame.protected, frame.name)
	eq(frame.w, ns.Dp(36), frame.name)
	assert(slotOf(frame) and slotOf(frame).d == ns.Dp(36), frame.name .. " wears the slot look")
end
-- Bags presses the Bags button of Blizzard's hidden controller shortcuts bar, whose own code opens or closes every bag: doing that
-- from addon code would taint the next bank visit. It needs the down click ("1"). Never "/run"; once per tap, in combat too.
local bags = _G.ForeverywhereTouchBags
local BAGS_MACRO = "/click GamepadMainActionBarFramePageUnitShortcutsActionBarActionButton7 LeftButton 1"
eq(bags.attrs.type, "macro") eq(bags.attrs.macrotext, BAGS_MACRO) eq(bags.attrs.clickbutton, nil)
eq(api.BAGS_MACRO, BAGS_MACRO, "the same press for the Enchanting slot (Bags.lua)")
assert(bags.protected and not (rawget(bags, "scripts") or {}).OnClick, "a secure button with no addon click handler")
for _, keyDown in ipairs({ true, false }) do
	cvarKeyDown = keyDown
	eq(tap(bags), 1, "bags fires once per tap")
end
cvarKeyDown = true
eq(bags.clicks[1], "LeftButtonUp") eq(bags.attrs.useOnKeyDown, false)
assert(slotOf(bags) and slotOf(bags).d == ns.Dp(36), "bags wears the slot look")
eq(_G.ForeverywhereTouchBags.shown, true)

-- Screen places from before the cluster link and places of removed elements are dropped once, with any draft.
ns.char.buttonPlaces = 3
for _, id in ipairs({ "menu", "bags", "stance", "chat", "character", "gamemenu", "gear" }) do layout[id] = { point = "TOPRIGHT", x = 178, y = 13, scale = 1, visible = true } end
ns.char.draft = { layout = { chat = { x = 1 } } }
ns.Fire("FWT_READY")
for _, id in ipairs({ "menu", "bags", "stance", "chat", "character", "gamemenu", "gear" }) do eq(layout[id], nil, id .. " reset once") end
eq(ns.char.draft, nil, "no ghost box from a draft")
eq(ns.char.buttonPlaces, 4)
layout.menu = { x = 1, y = 0 }
ns.Fire("FWT_READY")
eq(layout.menu.x, 1, "migration runs once")
layout.menu = nil

-- Every round button wears the slot look.
for _, name in ipairs({ "ForeverywhereTouchBags", "ForeverywhereTouchMenu", "ForeverywhereTouchQuick1", "ForeverywhereTouchPet1", "ForeverywhereTouchPet", "ForeverywhereTouchStance1" }) do
	assert(slotOf(_G[name]), name .. " wears the slot look")
end
assert(slotOf(_G.ForeverywhereTouchPet1).action, "pet buttons skinned as action slots")

-- Pet slots: empty ones go by alpha in combat (pet buttons are protected), Show/Hide waits for combat to end.
for i = 1, 10 do rawset(_G["ForeverywhereTouchPet" .. i], "protected", true) end
_G.ForeverywhereTouchPet.shown = true
GetPetActionInfo = function(i) if i <= 6 then return "act" .. i end end
combat = true
ns.Fire("PET_BAR_UPDATE")
eq(_G.ForeverywhereTouchPet5.alpha, 1, "slot 5 filled") eq(_G.ForeverywhereTouchPet5.shown, false, "no Show in combat")
eq(_G.ForeverywhereTouchPet8.alpha, 0, "empty slot faded")
endCombat()
eq(_G.ForeverywhereTouchPet5.shown, true, "shown after combat") eq(_G.ForeverywhereTouchPet8.shown, false)

-- Pet range dot: the stock bar's poll (GetPetActionInfo 8 and 9 -> ActionButton_UpdateRangeIndicator) on our pet buttons, every
-- TOOLTIP_UPDATE_TIME while the cluster shows; secret values skipped.
do
	local poller
	for _, f in ipairs(frames or {}) do if f.parent == _G.ForeverywhereTouchPetRing and f.scripts and f.scripts.OnUpdate then poller = f end end
	assert(poller, "a range poller under the pet ring, so it stops while collapsed")
	local calls = {}
	ActionButton_UpdateRangeIndicator = function(button, checksRange, inRange) calls[#calls + 1] = { button, checksRange, inRange } end
	TOOLTIP_UPDATE_TIME = 0.2
	GetPetActionInfo = function(i)
		if i == 1 then return "act1", nil, nil, nil, nil, nil, 1, true, false end
		if i == 2 then return "act2", nil, nil, nil, nil, nil, 2, "secret", "secret" end
	end
	local tick = poller.scripts.OnUpdate
	tick(poller, 1)
	local got
	for _, c in ipairs(calls) do if c[1] == _G.ForeverywhereTouchPet1 then got = c end end
	assert(got and got[2] == true and got[3] == false, "pet slot 1: checks range, out of range")
	for _, c in ipairs(calls) do assert(c[1] ~= _G.ForeverywhereTouchPet2, "secret values skipped") end
	local n = #calls
	tick(poller, 0.1)
	eq(#calls, n, "waits TOOLTIP_UPDATE_TIME")
	tick(poller, 0.2)
	assert(#calls > n, "polls again")
	ActionButton_UpdateRangeIndicator, TOOLTIP_UPDATE_TIME = nil, nil
	GetPetActionInfo = function(i) if i <= 6 then return "act" .. i end end
end

-- Hold the portrait to collapse the pet ring. The app's hold is a right click; the snippet runs as restricted code, so its Show
-- and Hide are allowed in combat, while every insecure write to a protected frame still throws there (guard).
local function petHoldOnce()
	local hold, ring = _G.ForeverywhereTouchPetHold, _G.ForeverywhereTouchPetRing
	if not (visible(hold) and registered(hold, "RightButtonUp")) then return false end
	local handle = { IsShown = function() return ring.shown end, Show = function() ring.shown = true end, Hide = function() ring.shown = false end }
	assert(hold.refs.ring == ring and ring.protected and hold.protected, "the snippet may drive the ring in combat")
	assert(load("local self, button, down = ...\n" .. hold.attrs._onclick, "hold", "t", {}))({ GetFrameRef = function(_, label) return label == "ring" and handle or nil end }, "RightButton", false)
	hold.scripts.PostClick(hold)
	return true
end
-- Every frame of the pet cluster that takes a finger: shown with its mouse on, which a Button has from the start.
local function petCatchers()
	local out = {}
	for _, f in ipairs(frames) do
		local mouse, name = rawget(f, "mouse"), rawget(f, "name") or ""
		if mouse == nil then mouse = (rawget(f, "kind") or ""):find("Button") ~= nil end
		if mouse and visible(f) and name:find("^ForeverywhereTouchPet") then out[#out + 1] = name:match("^ForeverywhereTouchPet(.*)") end
	end
	table.sort(out, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
	return table.concat(out, " ")
end
local function petSeen(i) return visible(_G["ForeverywhereTouchPet" .. i]) end
do
	local root, hold, ring = _G.ForeverywhereTouchPet, _G.ForeverywhereTouchPetHold, _G.ForeverywhereTouchPetRing
	ns.Fire("PET_BAR_UPDATE")
	eq(ns.char.petCollapsed, nil, "nothing saved until the first hold") eq(petSeen(1), true, "expanded by default")
	eq(hold.parent, root, "the hold area stays when the ring goes") eq(hold.w, ns.Dp(40), "portrait sized")
	-- The box spans the portrait, the ring and the gaps. With mouse on, it swallows taps and the beacon calls a camera drag UI.
	eq(not rawget(root, "mouse"), true, "the box lets taps and camera drags through") eq(rawget(ring, "mouse"), nil, "so does the ring")
	eq(petCatchers(), "Hold 1 2 3 4 5 6", "only the portrait and the visible buttons take a finger")
	eq(registered(hold, "LeftButtonUp"), false, "a tap does nothing here") eq(hold.pass[1], "LeftButton", "taps and camera drags pass to the world")
	eq(hold.motion, false, "not a mouse focus: the app keeps its camera drag")

	-- Collapse and expand: the portrait's frame is untouched.
	local w, points, size, dirty = root.w, root.points, slotOf(root).d, ns.dirty
	assert(petHoldOnce()) eq(ns.char.petCollapsed, true) eq(ns.dirty, dirty + 1, "unsaved until a reload")
	for i = 1, 10 do eq(petSeen(i), false, "collapsed " .. i) end
	eq(petCatchers(), "Hold", "hidden buttons leave their place to the world")
	eq(visible(root), true, "portrait stays") eq(visible(hold), true) eq(root.w, w) eq(root.points, points) eq(slotOf(root).d, size)

	-- Pet events, a resummon and a swap while collapsed leave it collapsed; the slots keep up underneath.
	GetPetActionInfo = function(i) if i <= 3 then return "new" .. i end end
	for _, event in ipairs({ "PET_BAR_UPDATE", "UNIT_PET", "UPDATE_VEHICLE_ACTIONBAR", "PET_BAR_UPDATE_COOLDOWN" }) do ns.Fire(event) end
	root.shown = false root.shown = true root.scripts.OnShow(root)
	for i = 1, 10 do eq(petSeen(i), false, "still collapsed " .. i) end
	assert(petHoldOnce()) eq(ns.char.petCollapsed, false)
	for i = 1, 10 do eq(petSeen(i), i <= 3, "expanded without empty slots " .. i) end

	-- Combat: both ways, with a pet change in between, and the state kept when the fight ends.
	combat = true
	assert(petHoldOnce()) eq(petSeen(1), false, "collapsed in combat")
	GetPetActionInfo = function(i) if i <= 2 then return "act" .. i end end
	ns.Fire("PET_BAR_UPDATE") ns.Fire("FWT_LAYOUT", "pet")
	eq(petSeen(1), false)
	assert(petHoldOnce()) eq(petSeen(1), true, "back in combat") eq(_G.ForeverywhereTouchPet3.alpha, 0, "emptied slot faded")
	assert(petHoldOnce())
	endCombat()
	eq(petSeen(1), false, "still collapsed after combat") eq(_G.ForeverywhereTouchPet3.shown, false)

	-- Edit Mode: the full ring, no hold, then the saved state.
	ns.Fire("FWT_EDIT", true)
	eq(petSeen(1), true, "Edit Mode shows the ring") eq(petSeen(3), false, "empty slots stay hidden") eq(petHoldOnce(), false, "no hold in Edit Mode")
	ns.Fire("FWT_EDIT", false)
	eq(petSeen(1), false, "saved state back") eq(ns.char.petCollapsed, true) eq(visible(hold), true)

	-- A right-button camera drag (auto-run) turns the camera; the engine sends no click after a drag.
	local look = {}
	MouselookStart = function() look[#look + 1] = "start" end
	MouselookStop = function() look[#look + 1] = "stop" end
	hold.scripts.OnHide(hold) eq(#look, 0, "hiding leaves the player's own mouselook alone")
	eq(hold.drags[1], "RightButton") hold.scripts.OnDragStart(hold) hold.scripts.OnDragStop(hold) hold.scripts.OnHide(hold)
	eq(table.concat(look, " "), "start stop") eq(ns.char.petCollapsed, true, "a drag is not a hold")

	assert(petHoldOnce())
	GetPetActionInfo = function(i) if i <= 6 then return "act" .. i end end
	ns.Fire("PET_BAR_UPDATE")
end

-- Stance row: 30 dp slots above the chat, ending at the chat's right end, hidden with fewer than two forms.
local stanceRoot = api.stanceRoot
local stancePlace, stanceDef = placed("stance")
eq(stanceDef.frame, stanceRoot) eq(stancePlace.link, "wheel") eq(stanceDef.linkPoint, "BOTTOMRIGHT")
eq(stancePlace.x, 91 - (230 + 16)) eq(stancePlace.y, 10 + 48 + 8 - 105)
eq(stanceRoot.parent, ns.Secure)
forms = { { icon = "bear", spell = 5487 } }
ns.Fire("UPDATE_SHAPESHIFT_FORMS")
eq(stanceRoot.drivers.visibility, "hide", "one form: no row")
forms = { { icon = "bear", spell = 5487, active = true }, { icon = "cat", spell = 768 }, { icon = "travel", spell = 783 } }
combat = true
ns.Fire("UPDATE_SHAPESHIFT_FORMS")
eq(api.stance[2].attrs.spell, nil, "spells wait for combat to end")
endCombat()
eq(stanceRoot.drivers.visibility, "[petbattle][vehicleui][overridebar] hide; show", "row shown with 3 forms")
for i = 1, 3 do
	local b = api.stance[i]
	eq(b.attrs.type, "spell") eq(b.attrs.spell, forms[i].spell) eq(b.shown, true) eq(b.w, ns.Dp(30))
	eq(b.clicks[1], "LeftButtonUp") eq(#b.clicks, 1) eq(b.attrs.useOnKeyDown, false, "on release: a swipe over the row casts nothing")
	eq(slotOf(b).icon.texture, forms[i].icon) eq(slotOf(b).d, ns.Dp(30))
end
eq(api.stance[4].shown, false)
eq(slotOf(api.stance[1]).selected, true, "active form selected") eq(slotOf(api.stance[2]).selected, false)
eq(stanceRoot.w, 3 * ns.Dp(30) + 2 * ns.Dp(8), "row width")
local sp = api.stance[3].points[1]
eq(sp[1], "BOTTOMRIGHT") eq(sp[4], 0, "last form at the row's right end")
eq(api.stance[1].points[1][4], -2 * (ns.Dp(30) + ns.Dp(8)))
local rootPt = stanceRoot.points[#stanceRoot.points]
eq(rootPt[1], "BOTTOMRIGHT") eq(rootPt[2], UIParent) eq(rootPt[3], "TOPLEFT")
near(rootPt[4], 1664 - ns.Dp(246)) near(rootPt[5], -(768 - ns.Dp(66)), "row's corner where it was, linked to the wheel")
-- Vertical: a column up from the same corner, first form on top; a change in combat waits for its end.
do
	eq(stanceDef.option.place, "vertical") eq(stancePlace.vertical, nil, "a row by default")
	local d, pitch = ns.Dp(30), ns.Dp(30) + ns.Dp(8)
	local function check(vertical, msg)
		local long = 3 * d + 2 * ns.Dp(8)
		eq(stanceRoot.w, vertical and d or long, msg .. ": width") eq(stanceRoot.h, vertical and long or d, msg .. ": height")
		for i = 1, 3 do
			local p, offset = api.stance[i].points[1], (3 - i) * pitch
			eq(p[1], "BOTTOMRIGHT") eq(p[2], stanceRoot) eq(p[3], "BOTTOMRIGHT")
			eq(p[4], vertical and 0 or -offset, msg .. ": x " .. i) eq(p[5], vertical and offset or 0, msg .. ": y " .. i)
			eq(api.stance[i].w, d) eq(api.stance[i].attrs.spell, forms[i].spell)
		end
		local corner = stanceRoot.points[#stanceRoot.points]
		eq(corner[1], "BOTTOMRIGHT") near(corner[4], rootPt[4], msg .. ": corner x") near(corner[5], rootPt[5], msg .. ": corner y")
	end
	check(false, "row")
	local column = {}
	for k, v in pairs(stancePlace) do column[k] = v end
	column.vertical = true
	combat = true
	ns.char.layout.stance = column
	ns.Fire("FWT_LAYOUT", "stance")
	check(false, "in combat")
	endCombat()
	check(true, "column")
	ns.char.layout.stance = nil
	ns.Fire("FWT_LAYOUT", "stance")
	check(false, "row again")
end
forms[1].active, forms[2].active = false, true
ns.Fire("UPDATE_SHAPESHIFT_FORM")
eq(slotOf(api.stance[2]).selected, true, "selection follows the form, in combat too")
-- In combat the form answers may be secret: the ring and tint keep their last state, the cooldown gets the values untouched.
do
	local info, cooldown = GetShapeshiftFormInfo, GetShapeshiftFormCooldown
	GetShapeshiftFormInfo = function(i) local f = forms[i] if f then return f.icon, "secret", "secret", f.spell end end
	GetShapeshiftFormCooldown = function() return "secret", "secret", "secret" end
	ns.Fire("UPDATE_SHAPESHIFT_FORM")
	eq(slotOf(api.stance[2]).selected, true, "a secret answer keeps the ring")
	eq(api.stance[2].cooldown.cd[2], "secret", "the cooldown widget gets the secret duration")
	GetShapeshiftFormInfo, GetShapeshiftFormCooldown = info, cooldown
end

-- combat: nothing protected is touched, work runs after combat
combat = true
local before = quickBtn(1).points
eq(ns.AddQuick(), false, "a quick button can't be added in combat") eq(api.SetQuick(1, REND), false, "nor changed")
assert(ns.RemoveQuick(2) == false, "nor removed")
ns.Fire("FWT_LAYOUT", "quick:1")
ns.Fire("FWT_ENABLED", true)
ns.Fire("FWT_SCREEN")
endCombat()
eq(ns.AddQuick(), 3) eq(quickBtn(3).shown, true, "added after combat")

-- Quick grid: size and spacing per character; buttons on their default place follow, the def defaults with them.
eq(api.QuickGrid().slot, 32) eq(api.QuickGrid().gap, 6)
api.SetQuickGrid("gap", 10)
eq(ns.char.quick.gap, 10) eq(api.quickDefault(2).y - api.quickDefault(1).y, 42, "pitch = size + spacing")
for _, d in ipairs(elements) do if d.id == "quick:2" then eq(d.default.y, api.quickDefault(2).y, "registered default follows") end end
api.SetQuickGrid("slot", 40)
eq(quickBtn(1).w, ns.Dp(40), "quick buttons resize")
eq(api.SetQuickGrid("pitch", 1), false, "only slot and gap")
api.SetQuickGrid("slot", 32) api.SetQuickGrid("gap", 6)

-- Edit Mode's box for a quick button is the rect of its place (EditMode.RectOf: x, y toward the centre, w x h on screen). The live
-- button must land on exactly that rect: SetPoint offsets are in the button's own (scaled) units, its size grows with the scale.
local function liveRect(b)
	local p, s, W, H = b.points[1], b.scale or 1, ns.Screen()
	local point, x, y, w, h = p[1], p[4] * s, p[5] * s, b.w * s, b.h * s
	local l = point:find("LEFT") and x or point:find("RIGHT") and W + x - w or W / 2 + x - w / 2
	local t = point:find("TOP") and -y or point:find("BOTTOM") and H - y - h or H / 2 - y - h / 2
	return l, t, w, h
end
local function boxRect(id, slot)
	local place, W, H = ns.Place(id), ns.Screen()
	local w = ns.Dp(slot) * (place.scale or 1)
	local x, y, point = ns.Dp(place.x), ns.Dp(place.y), place.point
	local l = point:find("LEFT") and x or point:find("RIGHT") and W - x - w or W / 2 + x - w / 2
	local t = point:find("TOP") and y or point:find("BOTTOM") and H - y - w or H / 2 - y - w / 2
	return l, t, w, w
end
local function same(id, i, slot)
	local a = { liveRect(quickBtn(i)) }
	local b = { boxRect(id, slot) }
	for k = 1, 4 do assert(math.abs(a[k] - b[k]) < 1e-6, id .. " box " .. k .. ": " .. a[k] .. " vs " .. b[k]) end
end
layout["quick:2"] = { point = "BOTTOMRIGHT", x = 250, y = 140, scale = 1.3, visible = true }
for _, grid in ipairs({ { 32, 6 }, { 40, 10 } }) do
	api.SetQuickGrid("slot", grid[1]) api.SetQuickGrid("gap", grid[2])
	for i = 1, ns.char.quick.n do same("quick:" .. i, i, grid[1]) end
end
assert(ns.AddQuick()) ns.Fire("FWT_LAYOUT", "quick:" .. ns.char.quick.n)
same("quick:" .. ns.char.quick.n, ns.char.quick.n, 40)
layout["quick:2"] = nil
api.SetQuickGrid("slot", 32) api.SetQuickGrid("gap", 6)

-- Per-button actions: Bags and the targets take a spell or macro; the cog never does. Reset puts their own action and art back.
local bagsBtn = _G.ForeverywhereTouchBags
assert(api.Customizable("bags") and api.Customizable("target:enemy") and not api.Customizable("menu") and not api.Customizable("quick:1"), "which buttons")
eq(api.SetButtonAction("menu", { kind = "spell", spell = 1 }), false, "the cog keeps opening the menu")
local bagsArt = bagsBtn.icon.atlas
assert(bagsArt and bagsBtn.attrs.macrotext == BAGS_MACRO and bagsBtn.attrs.type == "macro", "bags' own action and glyph")
combat = true
assert(api.SetButtonAction("bags", { kind = "spell", spell = 133, name = "Fireball", icon = "fire" }))
eq(bagsBtn.attrs.type, "macro", "attributes wait for combat to end")
endCombat()
eq(bagsBtn.attrs.type, "spell") eq(bagsBtn.attrs.spell, 133) eq(bagsBtn.attrs.clickbutton, nil) eq(bagsBtn.attrs.macrotext, nil) eq(bagsBtn.icon.texture, "fire")
eq(slotOf(bagsBtn).empty, false, "full icon, no black disc") eq(ns.char.buttons.bags.spell, 133, "stored per character")
eq(api.ButtonAction("bags").name, "Fireball")
api.SetButtonAction("target:enemy", { kind = "macro", macro = "Mine", name = "Mine", icon = "m" })
local enemy = ns.Wheel.targets.enemy
eq(enemy.attrs.type, "macro") eq(enemy.attrs.macro, "Mine") eq(enemy.attrs.macrotext, nil, "the macro, not its own text")
api.SetButtonAction("bags", nil) api.SetButtonAction("target:enemy", nil)
eq(bagsBtn.attrs.type, "macro") eq(bagsBtn.attrs.clickbutton, nil) eq(bagsBtn.attrs.macrotext, BAGS_MACRO) eq(bagsBtn.attrs.spell, nil) eq(bagsBtn.icon.atlas, bagsArt, "own art back")
eq(enemy.attrs.macrotext, "/tEnemy") eq(enemy.attrs.macro, nil) eq(ns.char.buttons.bags, nil)

-- A mount goes by name: the game ignores one cast by ID.
C_MountJournal = { GetMountFromSpell = function(id) return id == 18990 and 7 or nil end, GetMountInfoByID = function(id) if id == 7 then return "Brown Kodo", 18990 end end }
api.SetButtonAction("bags", { kind = "spell", spell = 18990, name = "Brown Kodo", icon = "kodo" })
eq(bagsBtn.attrs.type, "spell") eq(bagsBtn.attrs.spell, "spell18990", "the client's name") eq(ns.char.buttons.bags.spell, 18990, "stored by ID")
api.SetButtonAction("bags", nil) eq(bagsBtn.attrs.spell, nil)
-- The same on a quick button, however the mount got there; the random mount is a macro like every Go action.
do
	local S, stub, old = real.Slotless, ns.Slotless.Set, ns.char.quick
	ns.Slotless.Set = function(b, entry)
		local attrs = S.Attributes(entry)
		for _, key in ipairs({ "type", "spell", "item", "macro" }) do b.attrs[key] = attrs[key] end
		return stub(b, entry)
	end
	local function mount(i, how) eq(quickBtn(i).attrs.type, "spell", how) eq(quickBtn(i).attrs.spell, "spell18990", how) eq(api.QuickEntry(i).id, 18990, how) end
	ns.char.quick = { n = 1, v = 0, slotless = 1, list = { { kind = "spell", id = 18990, name = "Brown Kodo" } } }
	ns.Fire("FWT_READY") mount(1, "already saved")
	local kodo = S.FromBook({ spell = 18990, name = "Brown Kodo" })
	eq(ns.AddQuick(kodo), 2) mount(2, "our book, dropped on the world")
	eq(ns.AddQuick(), 3) quickBtn(3).onSet(quickBtn(3), kodo) mount(3, "our book, dropped on a button")
	eq(ns.AddQuick(), 4) cursor = { "mount", 7 } quickBtn(4).onSet(quickBtn(4), S.FromCursor()) cursor = nil mount(4, "Collections, dropped on a button")
	assert(ns.RemoveQuick(1)) mount(1, "renumbered")
	local savedInfo = GetActionInfo
	GetActionInfo = function() return "summonmount", 7 end
	api.SetQuick(1, S.FromSlot(1)) mount(1, "an old action slot") GetActionInfo = savedInfo
	real.GoActions = { EnsureMacro = function(entry) return "FG:" .. entry[1] end }
	api.SetQuick(1, S.FromBook({ entry = { "RandomMount" } })) eq(quickBtn(1).attrs.type, "macro") eq(quickBtn(1).attrs.macro, "FG:RandomMount") eq(quickBtn(1).attrs.spell, nil)
	while ns.char.quick.n > 0 do ns.RemoveQuick(ns.char.quick.n) end
	ns.Slotless.Set, ns.char.quick = stub, old
end
C_MountJournal = nil

-- Macros with one name (issue #5): Bags and the targets run their own, also after the indexes move; attributes wait for combat.
do
	local list = { { " ", "/cast A" }, { " ", "/cast B" }, { "Mine", "/cast M" } }
	GetNumMacros = function() return #list, 0 end
	GetMacroInfo = function(i) local m = list[i] if m then return m[1], 7, m[2] end end
	ns.Fire("UPDATE_MACROS")
	local function pick(name, i) local c = ns.Slotless.MacroEntry(name, i) c.macro, c.name, c.icon = name, name, 7 return c end
	api.SetButtonAction("bags", pick(" ", 1)) api.SetButtonAction("target:enemy", pick(" ", 2))
	eq(bagsBtn.attrs.macro, 1) eq(enemy.attrs.macro, 2) eq(bagsBtn.attrs.macrotext, nil)
	combat = true
	table.insert(list, 1, { " ", "/cast New" }) ns.Fire("UPDATE_MACROS")
	eq(bagsBtn.attrs.macro, 1, "in combat nothing is set")
	endCombat()
	eq(bagsBtn.attrs.macro, 2, "follows its macro") eq(enemy.attrs.macro, 3)
	table.remove(list, 2) ns.Fire("UPDATE_MACROS")
	eq(bagsBtn.attrs.macro, nil, "deleted: no other macro in its place") eq(enemy.attrs.macro, 2)
	api.SetButtonAction("bags", nil) api.SetButtonAction("target:enemy", nil)
	eq(bagsBtn.attrs.macrotext, BAGS_MACRO, "its own action back") eq(enemy.attrs.macrotext, "/tEnemy")
end

-- A reload or relog: the file runs again over the saved state, with new frames. A combat reload applies it after the fight.
for _, inCombat in ipairs({ false, true }) do
	for _, collapsed in ipairs({ true, false }) do
		local before = _G.ForeverywhereTouchPetRing
		ns.char.petCollapsed, ns.opts.petCluster = collapsed, true
		ForeverGoUI = ns
		chunk("ForeverGo", ns)
		combat = inCombat
		ns.Fire("FWT_READY") ns.Fire("FWT_LAYOUT", "pet")
		endCombat()
		assert(_G.ForeverywhereTouchPetRing ~= before, "new frames")
		eq(petSeen(1), not collapsed, "saved state after a reload") eq(visible(_G.ForeverywhereTouchPetHold), true)
		assert(petHoldOnce()) eq(petSeen(1), collapsed, "one hold flips it") eq(ns.char.petCollapsed, not collapsed)
	end
end
print("buttons_spec ok")
