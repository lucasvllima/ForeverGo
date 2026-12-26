-- ForeverGo bag slots: the four bag slots and the reagent bag slot, in a column left of the combined bag, tucked away behind a small
-- button on its title strip. Hud.lua parks Blizzard's bags bar, the only place that shows them in touch mode.
-- The slots are Blizzard's own: the combined bag holds a second set for controllers (GamepadBagBar), shown with the window but without
-- a place outside controller mode. A tap puts the held bag in or picks the slot's bag up, a drag does the same; unlike the bags bar's
-- buttons they never open or close a bag, which addon code must not touch (Buttons.lua, bags).
-- We only place them, on a plate of our own, or off the screen: never shown, hidden, reparented or written to. None is protected, so
-- this works in a fight too.
local ns = ForeverGoUI
if not (ns and ns.app) then return end

local SLOTS = { "Bag0SlotButton", "Bag1SlotButton", "Bag2SlotButton", "Bag3SlotButton", "ReagentBag0SlotButton" }
-- In the bag window's units: a slot is as big as an item. REACH: how far a finger may miss the button (left, right, top, bottom).
local SLOT, GAP, PAD, POLL = 37, 6, 5, 0.1
local ICON, REACH = 22, { -2, -16, -10, -8 }
local PLATE_W, PLATE_H = SLOT + 2 * PAD, #SLOTS * (SLOT + GAP) - GAP + 2 * PAD
local open, placed = false, false
local slots, plate, toggle
local follow

local function gamepadUI() return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() end

-- The combined bag while it is open. Separate bags have no such set of slots.
local function window()
	local frame = ns.On("bags") and not gamepadUI() and _G.GamepadBagBar and _G.ContainerFrameCombinedBags
	return frame and frame:IsShown() and frame or nil
end

-- What the column takes on the window's left, in its units: width, height. Bags.lua keeps that much free.
function ns.BagSlotsSize()
	if not (open and window()) then return 0, 0 end

	return PLATE_W + GAP, PLATE_H
end

local function findSlots()
	slots = {}
	for i, key in ipairs(SLOTS) do
		local slot = _G.GamepadBagBar[key]
		slots[i] = slot
		-- Its menu button lies over it and takes the clicks. Blizzard sets the menu up in controller mode only, so no right click either.
		slot.BagDropdownButton:EnableMouse(false)
		slot:RegisterForClicks("LeftButtonUp")
	end
end

local function place(on)
	if on == placed then return end

	placed = on
	if not slots then findSlots() end
	for i, slot in ipairs(slots) do
		slot:ClearAllPoints()
		if on then slot:SetPoint("TOP", plate, "TOP", 0, -PAD - (i - 1) * (SLOT + GAP)) else slot:SetPoint("BOTTOMRIGHT", UIParent, "TOPLEFT", -100, 100) end
	end
	if ns.debugOn then ns.Debug("window", on and "bag slots out" or "bag slots tucked away") end
end

local function tapped()
	open = not open
	follow()
	ns.LayoutBags()
end

local function build()
	plate = CreateFrame("Frame", nil, UIParent)
	plate:SetSize(PLATE_W, PLATE_H)
	plate:EnableMouse(true)
	local back = plate:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(0, 0, 0, 0.6)

	toggle = CreateFrame("Button", nil, UIParent)
	toggle:SetSize(ICON, ICON)
	toggle:SetHitRectInsets(unpack(REACH))
	local icon = toggle:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexture(select(2, C_PaperDollInfo.GetInventorySlotInfo("BAG0SLOT")))
	toggle.icon = icon
	toggle:SetScript("OnClick", tapped)
end

function follow()
	local frame = window()
	if not (frame or plate) then return end
	if not plate then build() end

	plate:SetShown(not not (frame and open))
	toggle:SetShown(not not frame)
	place(not not (frame and open))
	if not frame then return end

	local title, strata, scale = frame.TitleContainer, frame:GetFrameStrata(), frame:GetScale()
	plate:SetScale(scale)
	plate:SetFrameStrata(strata)
	plate:SetFrameLevel(frame:GetFrameLevel())
	plate:ClearAllPoints()
	plate:SetPoint("TOPRIGHT", frame, "TOPLEFT", -GAP, 0)
	-- Over the window's border and the drag handle (Bags.lua), clear of the portrait.
	toggle:SetScale(scale)
	toggle:SetFrameStrata(strata)
	toggle:SetFrameLevel(title:GetFrameLevel() + 5)
	toggle:ClearAllPoints()
	toggle:SetPoint("LEFT", title, "LEFT", 6, 0)
	toggle.icon:SetAlpha(open and 1 or 0.6)
end

local elapsed = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed < POLL then return end

	elapsed = 0
	follow()
end)
