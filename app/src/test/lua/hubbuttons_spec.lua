-- Run from the repo root: lua app/src/test/lua/hubbuttons_spec.lua
-- Hub Buttons page: the buttons listed by cluster (not the wheel itself or HUD boxes), a card per button (size = element scale,
-- visible, action), quick buttons change action through our touch spellbook as a picker and can be removed, Bags and the targets take a spell
-- or macro, keys point to Layout, the cog cannot be hidden and is not listed on the grid, and the quick-button count, size and spacing rows.
dofile("app/src/test/lua/guard.lua")
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"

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


-- The newest frame with this label or text (a rebuilt page makes new rows).
local function row(label)
	for i = #made, 1, -1 do
		local f = made[i]
		local t = f.text
		if f.label and f.label.text == label or t == label or type(t) == "table" and t.text == label then return f end
	end
end
local function texts()
	local out = {}
	for _, f in ipairs(made) do if f.shown ~= false and f.text and f.kind == "Button" then out[#out + 1] = f.text end end
	return out
end

local custom, grid, quickN, actionSlot = {}, { slot = 32, gap = 6 }, 2, {}
ns.Buttons = {
	MAX_QUICK = 12,
	QuickGrid = function() return { slot = grid.slot, gap = grid.gap } end,
	SetQuickGrid = function(k, v) grid[k] = v end,
	QuickEntry = function(i) return actionSlot[i] end,
	SetQuick = function(i, entry) actionSlot[i] = entry return true end,
	Customizable = function(id) return id == "bags" or id:match("^target:") ~= nil end,
	ButtonAction = function(id) return custom[id] end,
	SetButtonAction = function(id, cfg) custom[id] = cfg return true end,
}
local picker, opens, bookOpens = nil, {}, 0
ns.Book = { Open = function() bookOpens = bookOpens + 1 return true end }
ns.Actions = {
	Pick = function(name, fn) picker = { name = name, fn = fn } end,
	Describe = function(item) return { kind = "spell", spell = item.spell, name = item.name } end,
}
load("HubButtons.lua")
ForeverGoDB, ForeverGoCharDB = nil, nil
ns.Fire("ADDON_LOADED", "ForeverGo")
local Hub = ns.Hub
local real = Hub.Open
Hub.Open = function(id) opens[#opens + 1] = id return real(id) end

local function el(id, name, extra)
	local def = { id = id, name = name, minScale = 0.6, maxScale = 1.4, default = { scale = 1, visible = true } }
	for k, v in pairs(extra or {}) do def[k] = v end
	ns.Element(def)
end
el("wheel", "Spellwheel")
el("chat", "Chat")
el("target:enemy", "Target enemy", { link = "wheel" })
el("menu", "Menu", { link = "wheel", gridPlace = {} })
el("bags", "Bags", { link = "wheel" })
el("key:JUMP", "Jump")
el("pet", "Pet")
el("quick:1", "Quick button 1")
el("quick:2", "Quick button 2")
ns.char.quick.n = quickN
local removed, added = {}, 0
-- As Buttons.lua: the last element leaves the list on remove, and is listed again on add.
ns.RemoveQuick = function(i)
	local n, list = ns.char.quick.n, ns.Elements()
	removed[#removed + 1] = i
	for k = #list, 1, -1 do if list[k].id == "quick:" .. n then table.remove(list, k) end end
	ns.char.quick.n = n - 1
	return true
end
ns.AddQuick = function()
	added = added + 1
	ns.char.quick.n = ns.char.quick.n + 1
	local list, id = ns.Elements(), "quick:" .. ns.char.quick.n
	list[#list + 1] = { id = id, name = "Quick button " .. ns.char.quick.n, minScale = 0.6, maxScale = 1.4, default = {} }
	return ns.char.quick.n
end

assert(Hub.Open("buttons"), "opens")
local function listed(name) local r = row(name) return r and r.kind == "Button" end
for _, name in ipairs({ "Target enemy", "Menu", "Bags", "Jump", "Quick button 1", "Quick button 2", "Pet" }) do assert(listed(name), name .. " listed") end
assert(not listed("Spellwheel") and not listed("Chat"), "the wheel has its own page; HUD boxes are not buttons")
assert(row("Spellwheel cluster") and row("Quick buttons") and row("Pet ring"), "cluster sections and toggles")

-- Bags card: size is the element scale, visible its place flag, the action its own until a spell is picked.
row("Bags"):Click()
assert(row("Size").value.text == "100%", "size as a percent")
row("Size").plus:Click()
assert(math.abs(ns.Place("bags").scale - 1.05) < 1e-9, "size -> place scale")
row("Visible"):Click()
assert(ns.Place("bags").visible == false, "visible -> place")
assert(row("Action").value.text == "Its own", "own action")
assert(row("Use its own action").enabled == false, "nothing to reset yet")
row("Choose spell or macro"):Click()
assert(picker.name == "Bags" and bookOpens == 1, "opens our spellbook as a picker")
picker.fn({ spell = 133, name = "Fireball" })
assert(custom.bags.spell == 133 and opens[#opens] == "buttons", "stores the pick and comes back")
assert(row("Action").value.text == "Fireball", "shows the pick")
assert(row("Use its own action").enabled ~= false, "reset now live")
row("Use its own action"):Click()
assert(custom.bags == nil, "own action back")

-- Rows with this label or text made since frame number from (the page as last built).
local function since(from, label)
	local n = 0
	for i = from + 1, #made do
		local f, t = made[i], made[i].text
		if f.label and f.label.text == label or t == label or type(t) == "table" and t.text == label then n = n + 1 end
	end
	return n
end

-- The cog: cannot be hidden from here, does not take an action.
local before = #made
row("Menu"):Click()
assert(row("Visible").enabled == false and row("Visible").desc.text ~= "", "the cog stays")
assert(since(before, "Choose spell or macro") == 0 and row("Does").value.text == "Opens the menu", "fixed function")

-- A key: no size or visible here (the app owns its rect).
before = #made
row("Jump"):Click()
assert(since(before, "Size") == 0 and since(before, "Visible") == 0, "no size or visible")
assert(row("Does").value.text == "Jump" and row("Does").desc.text:find("Layout"), "key card points to Layout")

-- Quick button: change action through the picker (slot-free: the entry, no pickup, no slot), remove.
local touched = 0
function PlaceAction() touched = touched + 1 end
function PickupAction() touched = touched + 1 end
ns.Slotless = { FromBook = function(item) return item.macro and { kind = "macro", id = item.macro } end }
row("Quick button 2"):Click()
assert(row("Action").value.text == "Empty", "empty button")
row("Change action"):Click()
picker.fn({ macro = "Mine", pick = function() error("no pickup") end })
assert(actionSlot[2].id == "Mine" and touched == 0, "the entry set, no action slot touched")
assert(row("Action").value.text == "Mine", "shows the new action")
before = #made
row("Remove button"):Click()
assert(#removed == 1 and removed[1] == 2, "removes that button")
assert(since(before, "Remove button") == 0 and since(before, "Quick button 1") == 1 and since(before, "Quick button 2") == 0, "card closed, list updated")

-- Count (size and spacing are on the Layout page).
local count = row("How many")
assert(count.value.text == "1", "count " .. tostring(count.value.text))
before = #made
count.plus:Click()
assert(added == 1 and ns.char.quick.n == 2 and since(before, "Quick button 2") == 1, "plus adds a quick button, listed")
row("How many").minus:Click()
assert(removed[#removed] == 2, "minus removes the last")
assert(not row("Button size") and not row("Spacing"), "quick grid rows moved to the Layout page")
row("Quick buttons"):Click()
assert(ns.Get("quickButtons") == false and row("How many").plus.enabled == false, "quick rows grey with the toggle off")
io.write("hubbuttons_spec ok\n")
