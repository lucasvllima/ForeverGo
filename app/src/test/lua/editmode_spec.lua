-- Run from the repo root: lua app/src/test/lua/editmode_spec.lua
dofile("app/src/test/lua/guard.lua")
local ADDON = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"
local W, H = 1664, 768
unpack = unpack or table.unpack

local stub
stub = setmetatable({}, { __call = function() return stub end })
local function frame()
	return setmetatable({ shown = false, checked = true }, {
		__index = function(t, k)
			if k == "Show" then return function(self) self.shown = true end end
			if k == "Hide" then return function(self) self.shown = false end end
			if k == "IsShown" then return function(self) return self.shown end end
			if k == "SetShown" then return function(self, v) self.shown = v end end
			if k == "SetEnabled" then return function(self, v) self.enabled = v end end
			if k == "SetText" then return function(self, v) self.text = v end end
			if k == "GetChecked" then return function(self) return self.checked end end
			if k == "SetChecked" then return function(self, v) self.checked = v end end
			if k == "SetSize" then return function(self, w, h) self.w, self.h = w, h end end
			if k == "SetPoint" then return function(self, ...) local list = rawget(self, "points") or {}; self.points = list; list[#list + 1] = { ... } end end
			if k == "SetColorTexture" then return function(self, ...) self.color = { ... } end end
			if k == "SetScript" then return function(self, n, fn) self[n] = fn end end
			if type(k) == "string" and k:find("^Get") then return function() return 1 end end
			if type(k) == "string" and k:find("^Create") then return function() return frame() end end
			if type(k) == "string" and k:find("^%l") then return nil end
			return function() end
		end,
	})
end

local made = {}
CreateFrame = function(kind, name, parent, template) local f = frame(); f.kind, f.name, f.template, f.parent = kind, name, template, parent; made[#made + 1] = f; return f end
UIParent = frame()
local combat, popups, cvars = false, 0, {}
InCombatLockdown = function() return combat end
GetTime = function() return 0 end
GetCursorPosition = function() return 0, 0 end
GetRealmName = function() return "Realm" end
UnitName = function() return "Me" end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 80 end
time = os.time
CANCEL, YES, NO = "Cancel", "Yes", "No"
local shownPopup, popupText, reloads = nil, nil, 0
ReloadUI = function() reloads = reloads + 1 end
IsControlKeyDown = function() return false end

local handlers, prints, fired = {}, {}, {}
local layout = {}
local def = { id = "wheel", name = "Wheel", frame = frame(), default = { point = "BOTTOMRIGHT", x = 0, y = 0, scale = 1, visible = true }, minScale = 0.6, maxScale = 1.4 }
local saved = {}
local jump = { id = "key:JUMP", name = "Jump", frame = frame(), default = { point = "BOTTOMRIGHT", x = 168.5, y = 22, scale = 1, visible = true }, minScale = 0.7, maxScale = 1.2, onSave = function(place) saved[#saved + 1] = place end }
local defs = { wheel = def, ["key:JUMP"] = jump }
local list = { def, jump }
local rects = { wheel = { 1400, 500, 1600, 700 }, ["key:JUMP"] = { 1453, 704, 1495, 746 } }
local ns = {
	app = {},
	char = { layout = layout }, db = {},
	Screen = function() return W, H end, Dp = function(v) return v end, Unit = function(v) return v end,
	Fixed = function() end,
	Session = function() return true end, Cutout = function() return 0 end, Print = function(m) prints[#prints + 1] = m end,
	Elements = function() return list end,
	Place = function(id) local s = layout[id] or defs[id].default; local o = {}; for k, v in pairs(s) do o[k] = v end; return o end,
	Rect = function(id) local r = rects[id]; if not r then return end return r[1], r[2], r[3], r[4] end,
	AfterCombat = function(_, fn) if not combat then fn() end end,
	SaveCVar = function(_, name, v) cvars[name] = v end, RestoreCVars = function() cvars = {} end,
	Dirty = function(on) if on then dirtyMarks = (dirtyMarks or 0) + 1 end end,
	Confirm = function(text, onAccept, accept) popups = popups + 1; popupText, shownPopup = text, accept; onAccept() end,
}
local editing = {}
function ns.SetEditing(on) editing[#editing + 1] = on end
function ns.SetPlace(id, place)
	local o = {}; for k, v in pairs(place) do o[k] = v end
	layout[id] = o
	ns.Fire("FWT_LAYOUT", id)
end
function ns.Fire(msg, ...) fired[#fired + 1] = msg .. ":" .. tostring((...)); for _, fn in ipairs(handlers[msg] or {}) do fn(...) end end
function ns.Listen(e, fn) handlers[e] = handlers[e] or {}; table.insert(handlers[e], fn) end
SlashCmdList = {}
-- ns.Link (Wheel.lua): linked places are dp from the wheel's main centre, which sits 91 / 105 from the wheel rect's bottom-right.
local function mainCentre() local r = rects.wheel return r[3] - 91, r[4] - 105 end
ns.Link = {
	Rect = function(place, w, h) local cx, cy = mainCentre() return cx + place.x - w / 2, cy - place.y - h / 2 end,
	Offset = function(l, t, w, h) local cx, cy = mainCentre() return l + w / 2 - cx, cy - t - h / 2 end,
}

ForeverGoUI = ns
ns.Slot = { Skin = function() return { icon = frame() } end, Size = function() end, Shape = function() end }
ns.Grid = { Has = function(id) return id == "wheel" or id == "bags" end, Bars = function() return true end }
assert(loadfile(TOUCH .. "EditBar.lua"))("x", ns)
assert(loadfile(TOUCH .. "EditMode.lua"))("x", ns)
local EM = ns.EditMode

-- Geometry: nearest of 9 anchors and the plain rule for x, y toward the centre.
local point, x, y = EM.Anchor(1400, 500, 1600, 700, W, H)
assert(point == "BOTTOMRIGHT" and x == W - 1600 and y == H - 700, point)
point, x, y = EM.Anchor(10, 10, 110, 60, W, H)
assert(point == "TOPLEFT" and x == 10 and y == 10)
point, x, y = EM.Anchor(W / 2 - 50, H / 2 - 20, W / 2 + 50, H / 2 + 20, W, H)
assert(point == "CENTER" and x == 0 and y == 0)
point, x, y = EM.Anchor(W / 2 - 50, 4, W / 2 + 50, 44, W, H)
assert(point == "TOP" and x == 0 and y == 4)
local l, t = EM.RectOf("BOTTOMRIGHT", 64, 68, 200, 200, W, H)
assert(l == W - 64 - 200 and t == H - 68 - 200)
local cl, ct = EM.Clamp(-30, 900, 200, 200, W, H)
assert(cl == 0 and ct == H - 200)

-- Refused in combat.
combat = true
EM.Enter()
assert(not EM.IsOpen() and prints[#prints] == "You can't edit the HUD in combat.")
combat = false

-- The bar and the row of the selected element (EditBar.lua), as the wheel uses them.
local function named(name) for _, f in ipairs(made) do if f.name == name then return f end end end
local function button(label) for _, f in ipairs(made) do if f.kind == "Button" and f.label.text == label then return f end end end
local function lit(b) return b.edge.color[1] == 1 end
EM.Enter()
local bar, row = named("ForeverywhereTouchEditBar"), named("ForeverywhereTouchEditRow")
local exitB, saveB, cancelB, undoB = button("Exit"), bar.save, bar.cancel, bar.undo
local visible, reset = button("Visible"), button("Reset position")
assert(bar.shown and exitB.shown and lit(bar.switch.list[1]) and not lit(bar.switch.list[2]), "the wheel's view")
assert(not saveB.enabled and not cancelB.enabled and not undoB.enabled, "nothing to save, cancel or undo yet")
EM.Exit()
assert(not bar.shown)

-- Move: stored against the nearest anchor, clamped, and Undo / Cancel restore.
layout.wheel = { point = "BOTTOMRIGHT", x = 10, y = 10, scale = 1, visible = true }
EM.Enter()
assert(EM.IsOpen() and cvars.lockActionBars == nil, "lockActionBars is Config.wtf")
local sawEdit = false
for _, m in ipairs(fired) do if m == "FWT_EDIT:true" then sawEdit = true end end
assert(sawEdit)
EM.MoveTo("wheel", 20, -50)
assert(layout.wheel.point == "TOPLEFT" and layout.wheel.x == 20 and layout.wheel.y == 0, layout.wheel.point)
EM.MoveTo("wheel", 1500, 700)
assert(layout.wheel.point == "BOTTOMRIGHT" and layout.wheel.x == 0 and layout.wheel.y == 0)
EM.Cancel()
assert(popups == 0, "not dirty without push")
assert(EM.IsOpen() and layout.wheel.x == 10, "Cancel reverts in place")
EM.Exit()
assert(not EM.IsOpen())

EM.Enter()
EM.MoveTo("wheel", 20, 20)
EM.Undo()
EM.Discard()
assert(layout.wheel.x == 10 and layout.wheel.point == "BOTTOMRIGHT", "discard restores the saved place")
EM.Exit()

-- Combat mid-session writes a draft, restores the saved layout and exits; resume hint after combat.
EM.Enter()
assert(editing[#editing] == true, "Enter sets the secure editing state")
EM.SetScale("wheel", 100)
EM.MoveTo("wheel", 100, 100)
combat = true
for _, fn in ipairs(handlers.PLAYER_REGEN_DISABLED) do fn() end
assert(not EM.IsOpen() and ns.char.draft and ns.char.draft.layout.wheel.x == 100)
assert(layout.wheel.x == 10)
assert(editing[#editing] == false, "the combat exit clears the editing state (Core skips it in lockdown; the combat driver has it)")
combat = false
for _, fn in ipairs(handlers.PLAYER_REGEN_ENABLED) do fn() end
assert(prints[#prints] == "Resume editing: /ftui edit")

-- Draft resumes, Save persists per character and writes the index.
EM.Enter()
assert(ns.char.draft == nil and layout.wheel.x == 100)
EM.Save()
assert(EM.IsOpen() and not EM.IsDirty() and layout.wheel.x == 100, "Save keeps the session")
EM.Exit()
assert(ns.db.layouts["Realm-Me"].layout.wheel.x == 100 and ns.db.layouts["Realm-Me"].class == "MAGE")
assert(#EM.Characters() == 0)

-- Copy from another character and Reset.
ns.db.layouts["Realm-Other"] = { name = "Other", realm = "Realm", class = "ROGUE", level = 70, layout = { wheel = { point = "TOP", x = 5, y = 5, scale = 9, visible = true } } }
assert(#EM.Characters() == 1)
EM.CopyFrom("Realm-Other")
assert(layout.wheel.point == "TOP" and layout.wheel.scale == 1.4, "scale clamped to the element range")
EM.ResetAll()
assert(next(layout) == nil)
assert(#saved == 1 and saved[1].x == 168.5 and saved[1].point == "BOTTOMRIGHT", "global reset hands Jump's default to the app")
saved = {}

-- Moving Jump: Save hands the place to the module once and asks for a reload; the app reads SavedVariables only from disk.
popups = 0
EM.Enter()
EM.Save()
assert(#saved == 0 and popups == 0, "no key moved, no hand-off and no reload prompt")
EM.Enter()
EM.MoveTo("key:JUMP", 1300, 700)
EM.Save()
assert(#saved == 1 and saved[1].point == "BOTTOMRIGHT" and saved[1].x == layout["key:JUMP"].x, "Save hands the moved key to onSave")
assert(shownPopup == "Reload UI" and popupText == "Reload UI to apply the new Jump position?" and reloads == 1, "reload prompt")
assert(EM.ReloadText({ "Jump", "Use" }) == "Reload UI to apply the new Jump and Use positions?")
EM.Enter()
EM.MoveTo("key:JUMP", 1200, 700)
EM.Cancel()
assert(#saved == 1 and layout["key:JUMP"].x == saved[1].x, "Cancel keeps the saved key place and writes nothing")
EM.Exit()
EM.ResetAll()
assert(layout["key:JUMP"] == nil and layout.wheel == nil and saved[#saved].x == 168.5, "reset brings the key home and tells the app")
saved = {}

-- A hidden element has no rect. Its real size is what keeps the mover grabbable beside its neighbours.
rects.wheel = nil
def.frame.GetWidth = function() return 45 end
def.frame.GetHeight = function() return 45 end
EM.MoveTo("wheel", 530, 10)
assert(layout.wheel.point == "TOPLEFT" and layout.wheel.x == 530, layout.wheel.point .. " " .. tostring(layout.wheel.x))

-- Linked elements: a drag saves an offset from the wheel's main button, the wheel carries them, Reset returns the default.
rects.wheel = { 1400, 500, 1600, 700 }
local menuDef = { id = "menu", name = "Menu", frame = frame(), link = "wheel", default = { link = "wheel", x = 59, y = -79, scale = 1, visible = true }, minScale = 0.6, maxScale = 1.4 }
local mic = { id = "key:MIC", name = "Voice", frame = frame(), link = "wheel", default = { link = "wheel", x = -64, y = -82, scale = 1, visible = true }, minScale = 0.5, maxScale = 2, onSave = function(place) saved[#saved + 1] = place end }
defs.menu, defs["key:MIC"] = menuDef, mic
list[#list + 1] = menuDef
list[#list + 1] = mic
rects.menu = { 1520, 642, 1552, 674 }
EM.Enter()
EM.MoveTo("menu", 1480, 600)
local cx, cy = mainCentre()
assert(layout.menu.link == "wheel" and layout.menu.point == nil, "drag keeps the link")
assert(layout.menu.x == 1480 + 16 - cx and layout.menu.y == cy - 600 - 16, "drag saves the offset from the main button")
rects.menu = nil
menuDef.frame.GetWidth = function() return 32 end
menuDef.frame.GetHeight = function() return 32 end
rects.wheel = { 1300, 450, 1500, 650 }
local l, t = ns.Link.Rect(ns.Place("menu"), 32, 32)
assert(l == 1480 - 100 and t == 600 - 50, "wheel moved: the menu box follows")
-- Moving the wheel alone hands the linked key's new screen place to the module on Save.
layout.wheel = { point = "BOTTOMRIGHT", x = 64, y = 68, scale = 1, visible = true }
saved = {}
EM.Save()
assert(#saved == 1 and saved[1].link == "wheel" and saved[1].x == -64, "wheel move re-syncs the linked mic")
-- Per-element Reset in the panel.
EM.Select("menu")
reset.OnClick()
assert(layout.menu == nil and ns.Place("menu").x == 59 and ns.Place("menu").y == -79, "reset: back to the default cluster spot")
EM.Discard()

-- Smaller boxes stack higher: a tap where a big box (the wheel) and a small one (Menu) overlap lands on the small one.
local movers = { { def = { id = "wheel" }, area = 200 * 200 }, { def = { id = "menu" }, area = 32 * 32 }, { def = { id = "key:JUMP" }, area = 42 * 42 } }
EM.Levels(movers)
assert(movers[2].level > movers[3].level and movers[3].level > movers[1].level, "smaller area, higher level")
local function pick(x, y, boxes)
	local best
	for _, b in ipairs(boxes) do
		if x >= b.l and x <= b.l + b.w and y >= b.t and y <= b.t + b.h and (not best or b.m.level > best.m.level) then best = b end
	end
	return best and best.m.def.id
end
assert(pick(1500, 620, { { m = movers[1], l = 1400, t = 500, w = 200, h = 200 }, { m = movers[2], l = 1480, t = 600, w = 32, h = 32 } }) == "menu", "the tap reaches the small box")

local hub = { opened = {}, closed = 0 }
ns.Hub = { Open = function(id) hub.opened[#hub.opened + 1] = id end, Close = function() hub.closed = hub.closed + 1 end }
local leftDef = { id = "left", name = "Left", frame = frame(), default = { point = "TOPLEFT", x = 20, y = 100, scale = 1, visible = true }, minScale = 0.6, maxScale = 1.4 }
defs.left, rects.left = leftDef, { 20, 100, 80, 160 }
list[#list + 1] = leftDef
EM.Exit()
local closedBefore = hub.closed
EM.Enter()
assert(EM.IsOpen() and bar.shown and hub.closed == closedBefore + 1, "Edit Mode replaces the hub on screen")
EM.Select("left")
assert(row.shown and row.title.text == "Left" and not row.remove.shown and visible.shown and lit(visible) and reset.shown and not row.label.shown, "size, Visible, Reset position")
assert(row.size.value.text.text == "100%")
row.size.more.OnClick()
assert(layout.left.scale == 1.05 and row.size.value.text.text == "105%", "5 % larger")
row.size.less.OnClick() row.size.less.OnClick()
assert(layout.left.scale == 0.95)
visible.OnClick()
assert(layout.left.visible == false and not lit(visible))
visible.OnClick()
assert(layout.left.visible == true and lit(visible))
EM.SetScale("left", 60)
assert(not row.size.less.enabled and row.size.more.enabled, "the smallest")
EM.Discard()
assert(layout.left == nil)
named("ForeverywhereTouchEditRoot").OnMouseDown()
assert(EM.Selected() == nil and not row.shown, "tapping empty space deselects")

-- Scale, Visible, Undo; the bar enables Undo, Cancel and Save as work appears.
EM.Select("left")
EM.SetScale("left", 400)
assert(layout.left.scale == 1.4 and EM.IsDirty() and EM.CanUndo(), "scale clamped to the element range")
assert(undoB.enabled and cancelB.enabled and saveB.enabled, "bar buttons live once dirty")
local pct = EM.ScaleRange(leftDef)
assert(pct == 60, "whole percents")
EM.SetVisible("left", false)
assert(layout.left.visible == false, "hidden")
EM.Undo()
assert(layout.left.visible == true)
EM.Save()
assert(EM.IsOpen() and not EM.IsDirty() and layout.left.scale == 1.4 and not saveB.enabled and not undoB.enabled, "Save keeps the session")
EM.SetScale("left", 100)
EM.Cancel()
assert(EM.IsOpen() and not EM.IsDirty() and layout.left.scale == 1.4 and EM.Selected() == nil, "Cancel reverts in place")

-- Exit: unsaved work becomes the draft and the hub comes back on the Layout page; the next Enter resumes it.
EM.Reset("left")
assert(EM.Exit() == true and not EM.IsOpen() and ns.char.draft and layout.left.scale == 1.4, "Exit keeps a draft, the saved place stays")
assert(prints[#prints] == "Unsaved layout kept: tap Edit Mode to finish it." and hub.opened[#hub.opened] == "layout", "Exit reopens Layout")
EM.Enter()
assert(EM.IsDirty() and layout.left == nil and ns.char.draft == nil, "the next Enter resumes the draft")
EM.Discard()
local printed = #prints
assert(EM.Exit() == false and ns.char.draft == nil and #prints == printed and hub.opened[#hub.opened] == "layout", "nothing to keep")
-- Escape (Back on the phone) deselects first, then exits.
EM.Enter()
EM.Select("left")
bar.OnKeyDown(bar, "ESCAPE")
assert(EM.IsOpen() and EM.Selected() == nil, "Escape deselects")
bar.OnKeyDown(bar, "ESCAPE")
assert(not EM.IsOpen(), "Escape again exits")
-- Entered from the spellbook: Exit (and Escape) runs its back function instead of opening the hub; the next Enter forgets it.
local backs, opened = 0, #hub.opened
EM.Enter(function() backs = backs + 1 end)
EM.Exit()
assert(backs == 1 and #hub.opened == opened, "Exit returns to the book, never the hub")
EM.Enter(function() backs = backs + 1 end)
bar.OnKeyDown(bar, "ESCAPE")
assert(backs == 2 and #hub.opened == opened, "Escape too")
EM.Enter()
EM.Exit()
assert(backs == 2 and hub.opened[#hub.opened] == "layout", "from the hub: back to Layout")
-- Combat: an untouched session leaves no draft; touched work does.
EM.Enter()
combat = true
for _, fn in ipairs(handlers.PLAYER_REGEN_DISABLED) do fn() end
assert(not EM.IsOpen() and ns.char.draft == nil, "untouched session: no draft")
combat = false
EM.Enter()
EM.SetScale("left", 80)
combat = true
for _, fn in ipairs(handlers.PLAYER_REGEN_DISABLED) do fn() end
combat = false
assert(ns.char.draft.layout.left.scale == 0.8 and layout.left.scale == 1.4, "combat: the session becomes the draft")
ns.char.draft = nil

-- The draft is only what the session changed, against the place it started from. A place changed outside Edit Mode since
-- (the hub's Buttons page) is the live one and wins, so Edit Mode opens with every box on its live element.
EM.Enter()
EM.SetScale("left", 100)
EM.Exit()
local draft = ns.char.draft
assert(draft.layout.left and draft.base.left.scale == 1.4 and draft.layout.wheel == nil, "draft: just the moved element and its base")
layout.left = { point = "TOPLEFT", x = 50, y = 50, scale = 1, visible = true }
EM.Enter()
assert(layout.left.x == 50 and not EM.IsDirty() and ns.char.draft == nil, "changed outside since: the live place stays")
EM.SetScale("left", 100)
EM.Reset("wheel")
EM.Exit()
assert(ns.char.draft.layout.wheel == false, "a reset is kept as false")
EM.Enter()
assert(layout.left.x == 50 and layout.left.scale == 1 and layout.wheel == nil and EM.IsDirty(), "untouched since: the draft resumes, reset included")
EM.Discard()
EM.Exit()
-- A pre-.49 whole-layout draft (no base) would put back stale places: it is dropped.
ns.char.draft = { layout = { left = { point = "TOPLEFT", x = 999, y = 1, scale = 1, visible = true } }, t = 0 }
EM.Enter()
assert(layout.left.x == 50 and not EM.IsDirty() and ns.char.draft == nil, "old draft dropped")
EM.Exit()

-- Quick buttons come and go outside Edit Mode (a spell dropped on the screen, the Buttons page): movers follow the list.
local quick2 = { id = "quick:2", name = "Quick button 2", frame = frame(), removable = true, default = { point = "BOTTOMRIGHT", x = 300, y = 20, scale = 1, visible = true } }
quick2.frame.shown, defs["quick:2"], rects["quick:2"] = true, quick2, { 1000, 700, 1040, 740 }
local function moverOf(d) for _, f in ipairs(made) do if rawget(f, "def") == d and f:IsShown() then return f end end end
EM.Enter()
list[#list + 1] = quick2
ns.Fire("FWT_LAYOUT", "quick:2")
assert(moverOf(quick2), "a quick button added outside Edit Mode gets a mover")
EM.Select("quick:2")
assert(EM.Selected() == quick2 and row.remove.shown and row.remove.enabled, "quick buttons can be removed")
list[#list] = nil
ns.Fire("FWT_LAYOUT", "quick:2")
assert(not moverOf(quick2) and EM.Selected() == nil, "a removed quick button leaves no mover and no selection")
EM.Exit()

-- Remove in Edit Mode: the count and actions change at once (Buttons.RemoveQuick renumbers the places down), so Cancel and
-- Exit must not put quick:1 back on the removed button's spot: the saved places renumber too.
local q = {}
for i = 1, 3 do
	q[i] = { id = "quick:" .. i, name = "Quick button " .. i, frame = frame(), removable = true, default = { point = "BOTTOMRIGHT", x = 100 * i, y = 20, scale = 1, visible = true } }
	q[i].frame.shown, defs[q[i].id], rects[q[i].id] = true, q[i], { 1000 - 100 * i, 700, 1040 - 100 * i, 740 }
	list[#list + 1] = q[i]
	layout[q[i].id] = { point = "BOTTOMRIGHT", x = 100 * i, y = 20, scale = 1, visible = true }
end
ns.RemoveQuick = function(i)
	for j = i, 2 do layout["quick:" .. j] = layout["quick:" .. (j + 1)] end
	layout["quick:3"] = nil
	for k = #list, 1, -1 do if list[k] == q[3] then table.remove(list, k) end end
	return true
end
EM.Enter()
EM.SetScale("quick:3", 150)
local moved3 = layout["quick:3"]
EM.Remove("quick:1")
assert(layout["quick:1"].x == 200 and layout["quick:2"] == moved3, "live: renumbered down")
EM.Undo()
assert(layout["quick:2"].scale == 1 and layout["quick:2"].x == 300 and layout["quick:1"].x == 200, "Undo of the old quick:3 move lands on quick:2")
EM.SetScale("quick:2", 150)
EM.Cancel()
assert(layout["quick:1"].x == 200 and layout["quick:2"].x == 300 and layout["quick:2"].scale == 1 and layout["quick:3"] == nil, "Cancel: each remaining button keeps its own saved place")
EM.SetScale("quick:1", 150)
EM.Exit()
assert(layout["quick:1"].x == 200 and layout["quick:1"].scale == 1 and layout["quick:2"].x == 300 and ns.char.draft.layout["quick:1"].scale == 1.5 and ns.char.draft.layout["quick:2"] == nil, "Exit: renumbered saved places, the move in the draft")
ns.char.draft = nil
for i = 1, 3 do layout[q[i].id] = nil end
for k = #list, 1, -1 do if list[k].id:match("^quick:") then table.remove(list, k) end end
ns.RemoveQuick = nil

-- The stick zone carries its own setting: "Lock stick" is the hub's stickLock (ns.Set, not the layout), Remove is hidden.
local settings, setCalls = { stickLock = false }, 0
ns.Get = function(k) return settings[k] end
ns.Set = function(k, v) setCalls = setCalls + 1; settings[k] = v; ns.Fire("FWT_SETTING", k) end
local stick = { id = "key:STICK", name = "Movement stick", frame = frame(), option = { key = "stickLock", label = "Lock stick" }, default = { point = "BOTTOMLEFT", x = 0, y = 0, scale = 1, visible = true } }
defs["key:STICK"], rects["key:STICK"] = stick, { 0, 445, 632, 768 }
list[#list + 1] = stick
EM.Enter()
EM.Select("key:STICK")
local option = button("Lock stick")
assert(option.shown and not lit(option) and not row.remove.shown, "Lock stick, off")
option.OnClick()
assert(settings.stickLock == true and setCalls == 1 and not EM.IsDirty() and layout["key:STICK"] == nil, "a setting, not a layout edit")
settings.stickLock = false
ns.Fire("FWT_SETTING", "stickLock")
assert(not lit(option), "the hub's change shows in the row")
EM.Select("key:JUMP")
assert(row.title.text == "Jump" and not option.shown, "other elements: no option")
EM.SetOption("key:JUMP", true)
assert(setCalls == 1, "no option on this element: nothing set")
EM.Exit()
list[#list] = nil

-- The stance bar's option is a flag in its own place: a layout edit, with Undo, Cancel and the draft, never a setting.
do
	local stance = { id = "stance", name = "Stances", frame = frame(), link = "wheel", linkPoint = "BOTTOMRIGHT", option = { place = "vertical", label = "Vertical layout" },
		default = { link = "wheel", x = -155, y = -39, scale = 1, visible = true } }
	defs.stance, setCalls = stance, 0
	list[#list + 1] = stance
	local function shape() rects.stance = layout.stance and layout.stance.vertical and { 170, 194, 200, 300 } or { 94, 270, 200, 300 } end
	table.insert(handlers.FWT_LAYOUT, 1, shape)
	shape()
	local function tick(on) assert(lit(option) ~= on) option.OnClick() end
	local function vertical() return layout.stance and layout.stance.vertical end
	local function open() EM.Enter() EM.Select("stance") end
	open()
	assert(option.shown and option.label.text == "Vertical layout" and not lit(option), "Vertical layout, off")
	tick(true)
	assert(vertical() == true and EM.IsDirty() and EM.CanUndo(), "on: in the place, a layout edit")
	local mover
	for _, f in ipairs(made) do if rawget(f, "def") == stance and rawget(f, "OnMouseDown") then mover = f end end
	assert(mover.w == 30 and mover.h == 106, "the selection box takes the column's shape at once")
	EM.SetScale("stance", 120)
	assert(vertical() == true and layout.stance.scale == 1.2, "scaling keeps the column")
	EM.MoveTo("stance", 300, 100)
	assert(vertical() == true, "so does moving")
	assert(lit(option), "the row shows the flag")
	tick(false)
	assert(vertical() == nil and layout.stance.scale == 1.2, "off: the flag is cleared, the rest stays")
	EM.Undo()
	assert(vertical() == true and lit(option), "Undo brings it back, in the row too")
	EM.Undo()
	EM.Undo()
	assert(layout.stance == nil and not lit(option), "Undo to the start: a row")
	tick(true)
	EM.Cancel()
	assert(layout.stance == nil and not EM.IsDirty(), "Cancel: a row again")
	EM.Exit()

	-- With a saved place of its own the flag is the only difference, so the draft depends on it.
	local function savedRow() layout.stance = { link = "wheel", x = -200, y = -39, scale = 1, visible = true } shape() end
	savedRow()
	open()
	tick(true)
	assert(EM.Exit() == true and ns.char.draft.layout.stance.vertical == true and vertical() == nil, "a draft with only this change is kept")
	open()
	assert(vertical() == true and lit(option), "and resumed")
	EM.Save()
	EM.Cancel()
	assert(vertical() == true and ns.db.layouts["Realm-Me"].layout.stance.vertical == true, "Save keeps it, for other characters too")
	EM.Select("stance")
	EM.Reset("stance")
	assert(layout.stance == nil and not lit(option), "Reset position: a row")
	EM.Undo()
	assert(vertical() == true, "and Undo of it")
	EM.Exit()
	ns.db.layouts["Realm-Column"] = { name = "Column", realm = "Realm", layout = { stance = layout.stance } }
	savedRow()
	EM.CopyFrom("Realm-Column")
	assert(vertical() == true, "Copy from another character carries it")
	assert(setCalls == 0, "never a setting")
	table.remove(handlers.FWT_LAYOUT, 1)
	ns.db.layouts["Realm-Column"], layout.stance, ns.char.draft, list[#list] = nil, nil, nil, nil
end

-- The quest box: the size is its background opacity (questBg, a setting in 0..1), the option its faded edges, a note says it
-- does not move; a drag leaves it where it is, Reset puts both settings back to their defaults.
ns.DEFAULTS = { questBg = 0.35, questBgFade = true }
settings.questBg, settings.questBgFade, setCalls = 0.35, true, 0
local quests = { id = "quests", name = "Quest box", frame = frame(), default = {}, fixed = "Position follows the left column.",
	setting = { key = "questBg", label = "Background" }, option = { key = "questBgFade", label = "Faded edges" }, resets = { "questBg", "questBgFade" } }
defs.quests, rects.quests = quests, { 40, 200, 340, 500 }
list[#list + 1] = quests
EM.Enter()
EM.Select("quests")
local note
for _, it in ipairs(row.items) do if type(it) == "table" and it.text == quests.fixed then note = it end end
assert(row.label.shown and row.label.text == "Background" and row.size.value.text.text == "35%" and option.label.text == "Faded edges" and lit(option) and note.shown, "Background 35 %, Faded edges, the note")
EM.SetScale("quests", 62)
assert(settings.questBg == 0.6 and layout.quests == nil and not EM.IsDirty(), "the size sets questBg on the 5% grid, not the layout")
EM.SetScale("quests", 0)
assert(settings.questBg == 0 and row.size.value.text.text == "0%" and not row.size.less.enabled, "0 = off")
local mover
for _, f in ipairs(made) do if rawget(f, "def") == quests and rawget(f, "OnMouseDown") then mover = f end end
local cx = 0
GetCursorPosition = function() return cx, 0 end
mover.OnMouseDown(mover, "LeftButton")
cx = 300
mover.OnUpdate(mover)
mover.OnMouseUp(mover)
assert(layout.quests == nil and not EM.IsDirty(), "a drag does not move it")
EM.Reset("quests")
assert(settings.questBg == 0.35 and settings.questBgFade == true, "Reset: the defaults")
EM.Select("key:JUMP")
assert(not row.label.shown and not note.shown, "other elements: the scale, no note")
GetCursorPosition = function() return 0, 0 end
EM.Exit()
list[#list] = nil

-- Saved data: an untouched session marks nothing (no reload when the app stops the game); a kept draft and a Save do.
ns.char.draft = nil
dirtyMarks = 0
EM.Enter()
EM.Exit()
assert(dirtyMarks == 0, "open and close: nothing to save")
EM.Enter()
EM.SetScale("wheel", 120)
EM.Exit()
assert(dirtyMarks > 0 and ns.char.draft, "a kept draft marks dirty")
dirtyMarks = 0
EM.Enter()
EM.Save()
EM.Exit()
assert(dirtyMarks > 0 and ns.char.draft == nil, "dropping the draft on Save marks dirty")
layout.wheel = nil

-- The Layout page (HubLayout.lua, M1): Edit Mode and global rows only; no element rows, no list, no red hints.
local page
local grid, added = { slot = 32, gap = 6 }, 0
ns.Hub.AddPage = function(id, spec) page = { id = id, spec = spec } end
ns.Buttons = { QuickGrid = function() return { slot = grid.slot, gap = grid.gap } end, SetQuickGrid = function(k, v) grid[k] = v end }
ns.AddQuick = function() added = added + 1 end
ForeverGoUI = ns
assert(loadfile(TOUCH .. "HubLayout.lua"))("x", ns)
assert(page.id == "layout" and page.spec.order == 10 and page.spec.icon == "Interface\\AddOns\\ForeverGo\\Art\\tab_layout")
page.content = frame()
page.content.GetParent = function() return frame() end
local rows, labels = {}, {}
local function row(kind, label, opts, fn)
	local r = { kind = kind, label = label, opts = opts or {}, fn = fn }
	rows[#rows + 1], labels[#labels + 1] = r, label
	return r
end
local ui = {
	Section = function(t) return row("section", t) end,
	Info = function(l, _, o) return row("info", l, o) end,
	Stepper = function(_, l, o) return row("stepper", l, o) end,
	Toggle = function(_, l, o) return row("toggle", l, o) end,
	Button = function(l, fn, o) return row("button", l, o, fn) end,
}
page.spec.build(page, ui)
local want = "Edit the HUD,Edit Mode,,Global,Quick button size,Quick button gap,+ Quick button,Reset whole layout"
assert(table.concat(labels, ",") == want, table.concat(labels, ","))
assert(rows[3].opts.desc == "Move, scale or hide any touch button. Tap one on screen to change just that one.", "grey hint under Edit Mode")
for _, r in ipairs(rows) do assert(not (r.opts.desc or ""):find("Tap an element"), "no red element hint") end
local size, gap = rows[5].opts, rows[6].opts
assert(size.step == 1 and gap.step == 1 and size.min == 26 and size.max == 44 and size.unit == " dp", "1 dp steps")
size.set(33)
assert(grid.slot == 33 and size.get() == 33, "size reaches Buttons.SetQuickGrid")
rows[7].fn()
assert(added == 1, "+ Quick button adds one")
closedBefore = hub.closed
rows[2].fn()
assert(EM.IsOpen() and hub.closed == closedBefore + 1, "Edit Mode opens the session and closes the hub")
EM.Exit()
layout.left = { point = "TOPLEFT", x = 1, y = 1, scale = 1, visible = true }
local hudResets = 0
ns.HudReset = function() hudResets = hudResets + 1 end
rows[8].fn()
assert(popupText == "Reset every touch button to its default place, size and visibility?" and layout.left == nil, "Reset whole layout asks, then resets")
assert(hudResets == 1, "and reseeds the active Mobile Touch layout")
print("editmode_spec ok")
