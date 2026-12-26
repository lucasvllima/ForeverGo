-- ForeverGo bag slots: the four bag slots and the reagent bag slot, in a column left of the combined bag, tucked away behind a small
-- button on its title strip. Hud.lua parks Blizzard's bags bar, the only place that shows them in touch mode.
-- The slots are Blizzard's own: the combined bag holds a second set for controllers (GamepadBagBar), shown with the window but without
-- a place outside controller mode. A tap puts the held bag in or picks the slot's bag up, a drag does the same; unlike the bags bar's
-- buttons they never open or close a bag, which addon code must not touch (Buttons.lua, bags).
-- We only place them, on a plate of our own, or off the screen: never shown, hidden, reparented or written to. None is protected, so
-- this works in a fight too.
-- Without that set, buttons of our own on the plate call the same two game functions.
local ns = ForeverGoUI
if not (ns and ns.app) then return end

local SLOTS = { "Bag0SlotButton", "Bag1SlotButton", "Bag2SlotButton", "Bag3SlotButton", "ReagentBag0SlotButton" }
-- In the bag window's units: a slot is as big as an item. REACH: how far a finger may miss the button (left, right, top, bottom).
local SLOT, GAP, PAD, POLL = 37, 6, 5, 0.1
local ICON, REACH = 22, { -2, -16, -10, -8 }
local PLATE_W, PLATE_H = SLOT + 2 * PAD, #SLOTS * (SLOT + GAP) - GAP + 2 * PAD
-- The icon is the one on the bag window's portrait, the empty slot's picture only a decoration of our own slots.
local BAG_ICON, SLOT_NAME = [[Interface\Icons\INV_Misc_Bag_08]], "BAG0SLOT"
local open, placed = false, false
local slots, ours, plate, toggle, failure
local follow, safeFollow

local function gamepadUI() return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() end

-- The combined bag while it is open. Separate bags get no slots: Blizzard's set sits in the combined one.
local function window()
	local frame = ns.On("bags") and not gamepadUI() and _G.ContainerFrameCombinedBags
	return frame and frame:IsShown() and frame or nil
end

-- What the column takes on the window's left, in its units: width, height. Bags.lua keeps that much free.
function ns.BagSlotsSize()
	if not (open and window()) then return 0, 0 end

	return PLATE_W + GAP, PLATE_H
end

local function blizzardSlots()
	local bar, found = _G.GamepadBagBar, {}
	for i, key in ipairs(SLOTS) do
		local slot = bar and bar[key]
		if not (slot and slot.BagDropdownButton) then return end

		found[i] = slot
	end
	for _, slot in ipairs(found) do
		-- Its menu button lies over it and takes the clicks. Blizzard sets the menu up in controller mode only, so no right click either.
		slot.BagDropdownButton:EnableMouse(false)
		slot:RegisterForClicks("LeftButtonUp")
	end

	return found
end

local function ownSlots()
	ours = {}
	for i = 1, #SLOTS do
		local slot, id = CreateFrame("Button", nil, plate), C_Container.ContainerIDToInventoryID(i)
		local function put() PutItemInBag(id) end
		local function pick() PickupBagFromSlot(id) end
		slot:SetSize(SLOT, SLOT)
		slot:RegisterForClicks("LeftButtonUp")
		slot:RegisterForDrag("LeftButton")
		slot:SetScript("OnClick", function() if CursorHasItem() then put() else pick() end end)
		slot:SetScript("OnDragStart", pick)
		slot:SetScript("OnReceiveDrag", put)
		slot.id, slot.icon = id, slot:CreateTexture(nil, "ARTWORK")
		slot.icon:SetAllPoints()
		ours[i] = slot
	end

	return ours
end

local function paintOwn()
	local _, empty = C_PaperDollInfo.GetInventorySlotInfo(SLOT_NAME)
	for _, slot in ipairs(ours) do slot.icon:SetTexture(GetInventoryItemTexture("player", slot.id) or empty) end
end

local function place(on)
	if on == placed then return end

	placed = on
	slots = slots or blizzardSlots() or ownSlots()
	for i, slot in ipairs(slots) do
		slot:ClearAllPoints()
		if on then slot:SetPoint("TOP", plate, "TOP", 0, -PAD - (i - 1) * (SLOT + GAP)) else slot:SetPoint("BOTTOMRIGHT", UIParent, "TOPLEFT", -100, 100) end
	end
	if ns.debugOn then ns.Debug("window", on and "bag slots out" or "bag slots tucked away") end
end

local function tapped()
	open = not open
	safeFollow()
	ns.LayoutBags()
end

local function fill(owner, layer, inset, ...)
	local texture = owner:CreateTexture(nil, layer)
	texture:SetPoint("TOPLEFT", inset, -inset)
	texture:SetPoint("BOTTOMRIGHT", -inset, inset)
	texture:SetColorTexture(...)
end

local function build()
	plate, toggle = CreateFrame("Frame", nil, UIParent), CreateFrame("Button", nil, UIParent)
	toggle:SetScript("OnClick", tapped)
	toggle:SetSize(ICON, ICON)
	toggle:SetHitRectInsets(unpack(REACH))
	plate:SetSize(PLATE_W, PLATE_H)
	plate:EnableMouse(true)
	fill(plate, "BACKGROUND", 0, 0, 0, 0, 0.6)
	-- A gold edge, so it is seen on the dark title strip.
	fill(toggle, "BACKGROUND", 0, 0.9, 0.7, 0.3, 1)
	local icon = toggle:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexture(BAG_ICON)
	toggle.icon = icon
end

function follow()
	local frame = window()
	if not (frame or plate) then return end
	if not plate then build() end

	plate:SetShown(not not (frame and open))
	toggle:SetShown(not not frame)
	place(not not (frame and open))
	if not frame then return end

	if open and ours then paintOwn() end
	local scale = frame:GetScale()
	plate:SetScale(scale)
	plate:SetFrameStrata(frame:GetFrameStrata())
	plate:SetFrameLevel(frame:GetFrameLevel())
	plate:ClearAllPoints()
	plate:SetPoint("TOPRIGHT", frame, "TOPLEFT", -GAP, 0)
	-- Over all of the window, its title and the drag handle (Bags.lua) too, right of the portrait.
	toggle:SetScale(scale)
	toggle:SetFrameStrata("HIGH")
	toggle:ClearAllPoints()
	toggle:SetPoint("TOPLEFT", frame, "TOPLEFT", 64, 0)
	toggle.icon:SetDesaturated(not open)
end

-- An error stays out of the player's way and in the debug line below.
function safeFollow()
	local ok, err = pcall(follow)
	if not ok then failure = tostring(err) end
end

-- For the debug log (Bags.lua): every condition of the button by name.
function ns.BagSlotsState()
	local frame, bar = _G.ContainerFrameCombinedBags, _G.GamepadBagBar
	local function yes(v) return v and "yes" or "no" end

	return table.concat({
		"button " .. (toggle and toggle:IsVisible() and "shown, " .. ns.DebugBox(toggle) or toggle and "made but not visible" or "not made"),
		"touch mode " .. yes(ns.Session()), "addon UI " .. yes(ns.Get("addonUi")), "bags on " .. yes(ns.On("bags")), "controller UI " .. yes(gamepadUI()),
		"combined bag exists " .. yes(frame), "combined bag open " .. yes(frame and frame:IsShown()), "Blizzard slots exist " .. yes(bar),
		"slots " .. (not slots and "not used yet" or ours and "ours" or "Blizzard's"), "error " .. (failure or "none"),
	}, ", ")
end

local elapsed = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed < POLL then return end

	elapsed = 0
	safeFollow()
end)
