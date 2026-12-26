-- Run from the repo root: lua app/src/test/lua/combatdriver_spec.lua
-- Core.lua: Edit Mode's secure "editing" state clears and restores button types; the [combat] state driver restores them in
-- restricted code. The snippets run here against fake frame handles, as SecureHandlerStateTemplate would run them.
dofile("app/src/test/lua/guard.lua")
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local lockdown, drivers = false, {}

-- SecureHandlerStateTemplate: setting "state-<id>" runs "_onstate-<id>" with self and newstate.
local function run(frame, id, value)
	local body = frame.attrs["_onstate-" .. id]
	if not body then return end

	local env = { newtable = function() return {} end, tremove = table.remove }
	assert(load("local self, stateid, newstate = ...\n" .. body, "snippet", "t", env))(frame, id, value)
end

local function newFrame(name, parent)
	local f = { name = name, attrs = {}, kids = {}, shown = true }
	function f:SetAttribute(k, v)
		self.attrs[k] = v
		local id = type(k) == "string" and k:match("^state%-(.+)$")
		if id then run(self, id, v) end
	end
	function f:GetAttribute(k) return self.attrs[k] end
	function f:GetChildList(list) for _, kid in ipairs(self.kids) do list[#list + 1] = kid end return list end
	function f:SetScript() end
	function f:RegisterEvent() end
	function f:SetShown(v) self.shown = v end
	if parent and parent.kids then parent.kids[#parent.kids + 1] = f end
	return f
end
function CreateFrame(_, name, parent) return newFrame(name, parent) end
function InCombatLockdown() return lockdown end
function RegisterStateDriver(frame, id, rule) drivers[#drivers + 1] = { frame = frame, id = id, rule = rule } end
function time() return os.time() end
function print() end
UIParent = newFrame("UIParent")
UIParent.GetHeight = function() return 768 end
UIParent.GetWidth = function() return 1664 end

local ns = {}
-- Core files from ForeverGo/, touch files from ForeverGo_Touch/.
local function load_(name) assert(loadfile((name == "Settings.lua" and "app/src/test/lua/" or io.open(TOUCH .. name) and TOUCH or DIR) .. name))("ForeverGo", ns) end
ForeverGoAppSettings = nil
load_("Settings.lua")
load_("Core.lua")
load_("TouchCore.lua")

local secure = ns.Secure
assert(#drivers == 1 and drivers[1].frame == secure and drivers[1].id == "combat" and drivers[1].rule == "[combat] 1; 0", "one [combat] driver on ns.Secure")

local header = newFrame("header", secure)
local main = newFrame("main", header)
main:SetAttribute("type", "macro")
local slot = newFrame("slot", header)
slot:SetAttribute("type", "action")
local custom = newFrame("custom", secure)
custom:SetAttribute("type", "spell")
local plain = newFrame("plain", secure)

-- The driver's state change, as SecureStateDriverManager sets it.
local function combat(on) secure:SetAttribute("state-combat", on and "1" or "0") end

-- Enter: every button under ns.Secure, at any depth, loses its type; frames without one are left alone.
ns.SetEditing(true)
assert(secure.attrs["state-editing"] == "1")
for _, b in ipairs({ main, slot, custom }) do assert(b.attrs.type == nil and b.attrs["fwt-type"], b.name .. " cleared while editing") end
assert(plain.attrs["fwt-type"] == nil, "a frame without a type keeps nothing")
assert(main.attrs["fwt-type"] == "macro" and slot.attrs["fwt-type"] == "action")

-- Entering twice keeps the first stash.
ns.SetEditing(true)
assert(main.attrs["fwt-type"] == "macro", "a second enter does not stash nil")

-- Combat: the driver alone, in restricted code, gives every button its type back and ends the editing state.
lockdown = true
combat(true)
assert(secure.attrs["state-editing"] == "0", "combat clears the editing state")
assert(main.attrs.type == "macro" and slot.attrs.type == "action" and custom.attrs.type == "spell", "combat restores each type")
assert(main.attrs["fwt-type"] == nil and slot.attrs["fwt-type"] == nil, "the stash is emptied")

-- In lockdown SetEditing changes nothing (insecure code may not touch the header).
ns.SetEditing(true)
assert(secure.attrs["state-editing"] == "0" and main.attrs.type == "macro", "SetEditing refused in lockdown")
combat(false)
lockdown = false

-- Combat with no Edit Mode open changes nothing.
combat(true)
assert(main.attrs.type == "macro" and secure.attrs["state-editing"] == "0", "combat outside Edit Mode is a no-op")
combat(false)

-- Exit restores; a type set while editing (a button given a new action) wins over the stash.
ns.SetEditing(true)
custom:SetAttribute("type", "macro")
ns.SetEditing(false)
assert(main.attrs.type == "macro" and slot.attrs.type == "action", "exit restores")
assert(custom.attrs.type == "macro" and custom.attrs["fwt-type"] == nil, "a newer type is kept")

-- The button grid's own buttons, on the real files: silent while editing, and the drivers alone bring them back when a fight starts.
local world = dofile("app/src/test/lua/grid_world.lua")
local sets, list = {}, {}
for _, s in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 21, 22 }) do sets[s] = {} for i = 1, 12 do sets[s][i] = { kind = "spell", id = s * 100 + i, name = "Spell" } end end
local char = { mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 3, pages = 2, sets = sets, targetOnly = { s3 = true, s15 = true, q1 = true, enemy = true, main = true } } }
local fg = world.boot({ char = char, forms = 3 })
world.addQuick({ kind = "spell", id = 5, name = "Spell" })
fg.Grid.Data().targetOnly.q1 = true
fg.Grid.Changed() fg.Grid.Apply()
for _, b in ipairs(fg.Grid.Bar.buttons) do list[#list + 1] = b end
for _, b in pairs(fg.Wheel.targets) do list[#list + 1] = b end
for _, name in ipairs({ "Quick1", "Stance1", "Stance2", "Stance3", "Bags" }) do list[#list + 1] = world.named["ForeverywhereTouch" .. name] end
list[#list + 1] = fg.Wheel.main
assert(#list == 36 + 3 + 5 + 1)
local types = {}
for _, b in ipairs(list) do types[b] = assert(b.attrs.type, b.name) end
local TARGETED = { fg.Grid.Bar.buttons[3], fg.Grid.Bar.buttons[15], world.named.ForeverywhereTouchQuick1, fg.Wheel.targets.enemy, fg.Wheel.main }
local function targeted(want) for _, b in ipairs(TARGETED) do assert(b:IsVisible() == want, b.name .. (want and " shows with" or " hides without") .. " a target") end end
targeted(false)
fg.SetEditing(true)
for _, b in ipairs(list) do assert(b.attrs.type == nil, b.name .. " silent while editing") end
world.fight(true)
for _, b in ipairs(list) do assert(b.attrs.type == types[b], b.name .. " works again in the fight") end

-- In a fight: targets come and go, pages and stances change, and every event the addon knows arrives. Nothing protected is touched
-- (the fake client raises on it), and "Target only" follows the target.
world.setTarget(true) targeted(true)
world.setTarget(false) targeted(false)
world.click(fg.Grid.Bar.pager)
world.setBonus(2)
local events = {}
for _, name in ipairs({ "Grid", "GridButtons", "Wheel", "Buttons", "Slotless", "Context" }) do
	local file = assert(io.open("app/src/main/assets/wow/addons/ForeverGo_Touch/" .. name .. ".lua"))
	for event in file:read("*a"):gmatch('"([A-Z][A-Z]+_[A-Z_]+)"') do events[event] = true end
	file:close()
end
events.ADDON_LOADED, events.FWT_READY, events.FWT_LIFT, events.FWT_GRID, events.PLAYER_REGEN_ENABLED, events.PLAYER_REGEN_DISABLED = nil
local fired = 0
for name in pairs(events) do fg.Fire(name, "target", 1) fired = fired + 1 end
world.check()
assert(fired > 40, "events")
assert(not fg.AddQuick({ kind = "spell", id = 6 }) and not fg.RemoveQuick(1) and not fg.Grid.SetMode("wheel"), "no edits in a fight")
world.setBonus(0)
world.setTarget(true) targeted(true)
world.fight(false)
targeted(true)

io.write("combatdriver_spec ok\n")
