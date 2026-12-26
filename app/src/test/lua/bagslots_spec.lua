dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
-- Run from the repo root: /opt/homebrew/bin/lua app/src/test/lua/bagslots_spec.lua
local lockdown, gamepad, on = false, false, true
local created, layouts, listeners = {}, 0, {}

local function frame(name)
	local f = { name = name, points = {}, shown = true, scale = 1, level = 1, scripts = {} }
	function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
	function f:ClearAllPoints() self.points = {} end
	function f:IsShown() return self.shown end
	function f:SetShown(v) assert(type(v) == "boolean") self.shown = v end
	function f:SetScale(v) self.scale = v end
	function f:GetScale() return self.scale end
	function f:SetFrameLevel(v) self.level = v end
	function f:GetFrameLevel() return self.level end
	function f:SetFrameStrata(v) self.strata = v end
	function f:GetFrameStrata() return "MEDIUM" end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:EnableMouse(v) self.mouse = v end
	function f:RegisterForClicks(...) self.clicks = { ... } end
	function f:SetHitRectInsets(...) self.reach = { ... } end
	function f:SetAlpha(v) self.alpha = v end
	function f:SetAllPoints() end
	function f:SetColorTexture() end
	function f:RegisterForDrag(v) self.drag = v end
	function f:SetDesaturated(v) self.gray = v end
	function f:IsVisible() return self.shown end
	function f:SetTexture(v) assert(v, "a texture") self.texture = v end
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:CreateTexture() return frame() end
	return f
end

-- One of Blizzard's: reading and placing only. A field written, a script set, or a Show, Hide or SetParent from the addon taints it.
local function blizzard(name, allowed, fields)
	local real = frame(name)
	for k, v in pairs(fields or {}) do real[k] = v end
	return setmetatable({}, {
		__index = function(_, k)
			if type(real[k]) ~= "function" then return real[k] end
			assert(k:find("^Get") or k:find("^Is") or allowed[k], name .. ": " .. k .. " from the addon")
			return function(_, ...) return real[k](real, ...) end
		end,
		__newindex = function(_, k) error(name .. "." .. k .. " written") end,
	}), real
end

local KEYS = { "Bag0SlotButton", "Bag1SlotButton", "Bag2SlotButton", "Bag3SlotButton", "ReagentBag0SlotButton" }
local PLACE = { SetPoint = true, ClearAllPoints = true, RegisterForClicks = true }
local set, slots, menus = {}, {}, {}
for i, key in ipairs(KEYS) do
	local menu
	menu, menus[i] = blizzard(key .. " menu", { EnableMouse = true })
	set[key], slots[i] = blizzard(key, PLACE, { BagDropdownButton = menu })
end
local bag, bagFrame = blizzard("bag", {}, { shown = false, scale = 1.5, level = 7 })
local bar = blizzard("bar", {}, set)
_G.ContainerFrameCombinedBags, _G.GamepadBagBar = bag, bar
UIParent = frame("UIParent")
function CreateFrame(_, name)
	local f = frame(name)
	created[#created + 1] = f
	return f
end
function InCombatLockdown() return lockdown end
InputUtil = { IsGamepadUIEnabled = function() return gamepad end }
C_PaperDollInfo = { GetInventorySlotInfo = function() return 31, 136511 end }

-- What our own slots call, the game's functions.
local calls, held, worn = {}, false, { [32] = 900 }
C_Container = { ContainerIDToInventoryID = function(id) return id + 30 end }
function CursorHasItem() return held end
function PutItemInBag(id) calls[#calls + 1] = "put " .. id end
function PickupBagFromSlot(id) calls[#calls + 1] = "pick " .. id end
function GetInventoryItemTexture(_, id) return worn[id] end

ForeverGoUI = { Session = function() return true end, Get = function() return true end, DebugBox = function() return "box" end, app = {}, On = function(key) return key == "bags" and on end, Listen = function(msg, fn) listeners[msg] = fn end, LayoutBags = function() layouts = layouts + 1 end }
local ns = ForeverGoUI
local poller
local function load() created = {} assert(loadfile("app/src/main/assets/wow/addons/ForeverGo_Touch/BagSlots.lua"))() poller = created[1] end
load()
local function poll() poller.scripts.OnUpdate(poller, 1) end
local function untouched(label) for i, slot in ipairs(slots) do assert(#slot.points == 0 and not slot.clicks and menus[i].mouse == nil, label) end end
local function away(label) for _, slot in ipairs(slots) do assert(#slot.points == 1 and slot.points[1][2] == UIParent and slot.points[1][4] < 0 and slot.points[1][5] > 0, label) end end

-- Closed bags, our bag window off, or controller mode: nothing is made and no slot is touched.
poll() assert(#created == 1, "nothing before the bags open")
bagFrame.shown, on = true, false poll() assert(#created == 1, "bag window off")
on, gamepad = true, true poll() assert(#created == 1, "controller mode") gamepad = false
untouched("still as Blizzard made them")

-- Open: only the button, big enough for a finger, over the window's title; the slots wait for a tap.
poll()
local plate, toggle = created[2], created[3]
assert(toggle.shown and not plate.shown and ns.BagSlotsSize() == 0, "tucked away")
untouched("until the first tap")
local reach = toggle.reach
assert(toggle.w - reach[1] - reach[2] >= 40 and toggle.h - reach[3] - reach[4] >= 40, "40 units to hit")
assert(toggle.strata == "HIGH" and toggle.points[1][2] == bag and toggle.scale == 1.5 and toggle.icon.texture:find("Bag_08"), "over the window, whatever its parts are")
local state = ns.BagSlotsState()
for _, part in ipairs({ "button shown, box", "touch mode yes", "bags on yes", "controller UI no", "combined bag exists yes", "combined bag open yes", "Blizzard slots exist yes", "slots not used yet", "error none" }) do
	assert(state:find(part, 1, true), part .. " in: " .. state)
end

-- Out: all five, one under the other on the plate left of the window; the window makes room.
toggle.scripts.OnClick(toggle)
assert(plate.shown and layouts == 1 and plate.points[1][1] == "TOPRIGHT" and plate.points[1][2] == bag and plate.points[1][3] == "TOPLEFT" and plate.points[1][4] < 0)
assert(plate.mouse and plate.scale == 1.5, "a miss between two slots does not reach the world")
local last = 0
for i, slot in ipairs(slots) do
	local p = slot.points[1]
	assert(#slot.points == 1 and p[1] == "TOP" and p[2] == plate and p[5] <= last and p[5] - 37 >= -plate.h, "slot " .. i .. " on the plate")
	last = p[5] - 37
	assert(#slot.clicks == 1 and slot.clicks[1] == "LeftButtonUp" and menus[i].mouse == false, "a tap reaches the slot itself")
end
local w, h = ns.BagSlotsSize()
assert(w > plate.w and h == plate.h, "room for the plate and its gap")

-- The bags close and open again: the slots leave with them and come back.
bagFrame.shown = false poll() assert(not plate.shown and not toggle.shown and ns.BagSlotsSize() == 0) away("bags closed")
bagFrame.shown = true poll() assert(plate.shown and slots[1].points[1][2] == plate, "still out")

-- In a fight the same calls run: nothing here is protected, and Blizzard's frames are only placed (the mocks refuse the rest).
lockdown = true
toggle.scripts.OnClick(toggle) assert(not plate.shown) away("tucked away in a fight")
toggle.scripts.OnClick(toggle) assert(plate.shown and slots[5].points[1][2] == plate, "out in a fight")
lockdown = false

-- Bag window switched off: all of it goes.
on = false poll() assert(not plate.shown and not toggle.shown and ns.BagSlotsSize() == 0) away("switched off") on = true

-- A client without Blizzard's controller set: the button is there all the same, with slots of our own that call the game directly.
_G.GamepadBagBar = nil
load() poll()
toggle = created[3]
assert(toggle.shown and ns.BagSlotsState():find("Blizzard slots exist no", 1, true), "the button does not depend on it")
toggle.scripts.OnClick(toggle)
assert(#created == 8 and ns.BagSlotsState():find("slots ours, error none", 1, true), ns.BagSlotsState())
local first, second = created[4], created[5]
assert(first.points[1][2] == created[2] and first.w == 37 and first.icon.texture == 136511 and second.icon.texture == 900, "an empty slot, a worn bag")
first.scripts.OnClick(first) held = true first.scripts.OnClick(first) held = false
created[8].scripts.OnDragStart(created[8]) created[8].scripts.OnReceiveDrag(created[8])
assert(table.concat(calls, ",") == "pick 31,put 31,pick 35,put 35", table.concat(calls, ","))
worn[31] = 901 poll() assert(first.icon.texture == 901, "a new bag shows")
toggle.scripts.OnClick(toggle) assert(not created[2].shown)

-- What goes wrong is named in the debug line and nowhere else.
C_PaperDollInfo.GetInventorySlotInfo = function() error("boom") end
toggle.scripts.OnClick(toggle) assert(toggle.shown and ns.BagSlotsState():find("boom", 1, true), "the button stays, the error is named")

print("bagslots_spec ok")
