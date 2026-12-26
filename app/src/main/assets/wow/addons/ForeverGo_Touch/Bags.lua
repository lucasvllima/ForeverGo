-- ForeverGo bags: the combined bag, or a column of bag frames, opens top-right (16 dp from the right, 10 dp from the top)
-- unless the player dragged it: drag the empty title strip, double-tap it to go back. The dropped spot is saved per character
-- (ns.char.bagPos = distances of the window's top-right corner from the screen's top-right, UIParent units).
-- Never call UpdateContainerFrameAnchors or SetCVar from here: both taint Blizzard's bag layout. Blizzard frames are only read and
-- anchored; the drag handles are our own frames.
-- Enchanting tapped in the spell wheel opens the bags too: on the left, with the Enchanting window on the right (ns.bagsLeft, read by
-- Windows.lua), until that window closes. A drag is off meanwhile, so the player's own spot stays as it was.
-- A spell or item that waits for gear opens the bags and the character screen (see "Gear for a spell or item").
local ns = ForeverGoUI
if not (ns and ns.app) then return end

local COLUMN_GAP = 11
local DRAG_SLOP, DOUBLE_TAP, POLL = 6, 0.35, 0.1
-- Title strip when the frame has no TitleContainer: clear of the portrait (left) and the close button (right), in frame units.
local STRIP = { left = 64, right = 34, top = 2, height = 24 }
local hooked
local refresh

local function clamp(right, top, w, h)
	local W, H = ns.Screen()

	return math.min(math.max(right, 0), math.max(0, W - ns.Cutout() - w)), math.min(math.max(top, 0), math.max(0, H - h))
end

-- Width of the columns the bags fill at scale s, in frame units.
local function columnsWidth(frames, s, height)
	local total, column, avail = -COLUMN_GAP, 0, 0
	for i, frame in ipairs(frames) do
		local w, h = frame:GetWidth(), frame:GetHeight()
		if i == 1 or frames[i - 1]:IsCombinedBagContainer() or avail / s < h then total, column, avail = total + column + COLUMN_GAP, 0, height end
		column, avail = math.max(column, w), avail - (h + 4) * s
	end

	return total + column
end

local function layout()
	if not ns.On("bags") then return end

	-- SetPoint/SetScale on a bag frame waits out of combat. A later layout replaces the waiting one.
	ns.AfterCombat("bags", function()
		if not ns.On("bags") then return end

		local frames = ns.BagsShown()
		local first = frames[1]
		if not first then return end

		for i = 1, #frames do
			if not ns.CanTouch(frames[i]) then
				if ns.debugOn then ns.Debug("window", "bags left alone: locked") end
				return
			end
		end

		local W, H = ns.Screen()
		local onLeft = ns.bagsLeft
		local saved = not onLeft and ns.char and ns.char.bagPos
		local top, bottom, gutter = ns.Dp(10), ns.Dp(10), ns.Dp(16)
		local w, h = first:GetWidth(), first:GetHeight()
		-- 37-unit slot, at most 40 dp, times bagScale inside that cap. The sheet takes at most 46% of the width
		-- (10 columns at 44 dp covered the player frame), the full height, and clears a left sheet.
		local cap = ns.Dp(40) / 37
		-- The bag slots stand left of the first window while they are out (BagSlots.lua).
		local side, sideH = 0, 0
		if ns.BagSlotsSize then side, sideH = ns.BagSlotsSize() end
		local s = math.min(cap, cap * ns.Get("bagScale"))
		if w > 0 and h > 0 then
			local room = W * 0.46
			local panelRight = not onLeft and ns.PanelRight()
			local free = onLeft and (ns.panelLeft or W) - gutter - ns.LeftInset() or panelRight and not saved and W - panelRight - gutter - gutter
			if free then room = math.min(room, free) end
			s = math.min(s, (H - top - bottom) / math.max(h, sideH))
			if room > 0 then s = math.min(s, room / w) end
			if free and free > 0 then s = math.min(s, free / (w + side)) end
			-- Smaller bags can also stack into fewer columns, so step down instead of dividing once.
			while onLeft and room > 0 and (columnsWidth(frames, s, H - top - bottom) + side) * s > room + 0.01 do s = s * 0.98 end
		end

		local right, down = gutter, top
		if saved then right, down = clamp(saved.right, saved.top, (w + side) * s, math.max(h, sideH) * s) end
		local avail = H - top - bottom
		local previous, columnStart
		for i = 1, #frames do
			local frame = frames[i]
			local height = frame:GetHeight()
			frame:SetScale(s)
			frame:ClearAllPoints()
			if i == 1 then
				if onLeft then frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", ns.LeftInset() / s + side, -top / s)
				else frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -right / s, -down / s) end
				columnStart = frame
			elseif previous:IsCombinedBagContainer() or avail / s < height then
				if onLeft then frame:SetPoint("TOPLEFT", columnStart, "TOPRIGHT", COLUMN_GAP, 0)
				else frame:SetPoint("TOPRIGHT", columnStart, "TOPLEFT", -COLUMN_GAP - (columnStart == first and side or 0), 0) end
				columnStart, avail = frame, H - top - bottom
			else
				frame:SetPoint("TOPRIGHT", previous, "BOTTOMRIGHT", 0, -4)
			end
			previous, avail = frame, avail - (height + 4) * s
		end
		if ns.debugOn then ns.Debug("window", ("%d bags docked%s, first %s"):format(#frames, saved and " where the player put them" or "", ns.DebugBox(first))) end
	end)
end

-- Off: Blizzard re-anchors the bags itself the next time they open (calling its anchor function from here would taint it).
function refresh()
	if ns.On("bags") then return layout() end
end

ns.LayoutBags = refresh

-- Drag handles: one invisible frame per open bag frame over its title strip, anchored to the window so it follows it. A drag moves
-- the whole column through the first frame; nothing happens in combat.
local handles, press, lastTap = {}, nil, 0

local function cursor()
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale() or 1

	return x / scale, y / scale
end

local function dragStep()
	if not press or ns.bagsLeft or InCombatLockdown() then return end

	local x, y = cursor()
	local dx, dy = x - press.x, y - press.y
	if not press.moved and math.abs(dx) < DRAG_SLOP and math.abs(dy) < DRAG_SLOP then return end

	press.moved = true
	local first = press.first
	local s = first:GetScale() or 1
	local right, top = clamp(press.right - dx, press.top - dy, first:GetWidth() * s, first:GetHeight() * s)
	ns.char.bagPos = { right = right, top = top }
	ns.Dirty(true)
	layout()
end

local function released(handle)
	local was = press
	press = nil
	handle:SetScript("OnUpdate", nil)
	if not was or was.moved then return end

	local now = GetTime()
	if now - lastTap <= DOUBLE_TAP then
		lastTap = 0
		if ns.char then
			ns.char.bagPos = nil
			ns.Dirty(true)
		end
		return layout()
	end

	lastTap = now
end

local function pressed(handle)
	if not ns.char or ns.bagsLeft or InCombatLockdown() then return end

	local first = ns.BagsShown()[1]
	if not first then return end

	local saved = ns.char.bagPos
	local right, top = ns.Dp(16), ns.Dp(10)
	if saved then right, top = saved.right, saved.top end

	local x, y = cursor()
	press = { x = x, y = y, right = right, top = top, first = first }
	handle:SetScript("OnUpdate", dragStep)
end

local function handleAt(i)
	if handles[i] then return handles[i] end

	local handle = CreateFrame("Frame", nil, UIParent)
	handle:EnableMouse(true)
	handle:SetScript("OnMouseDown", pressed)
	handle:SetScript("OnMouseUp", released)
	handles[i] = handle

	return handle
end

local function cover(handle, frame)
	local s = frame:GetScale() or 1
	if handle.window == frame and handle.scale == s then return end

	handle.window, handle.scale = frame, s
	handle:SetScale(s)
	handle:SetFrameStrata(frame:GetFrameStrata())
	handle:SetFrameLevel(frame:GetFrameLevel() + 20)
	handle:ClearAllPoints()
	local title = frame.TitleContainer
	if title then
		handle:SetPoint("TOPLEFT", title, "TOPLEFT", 0, 0)
		handle:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT", 0, 0)
		return
	end

	handle:SetPoint("TOPLEFT", frame, "TOPLEFT", STRIP.left, -STRIP.top)
	handle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -STRIP.right, -STRIP.top)
	handle:SetHeight(STRIP.height)
end

local function follow()
	local frames = ns.On("bags") and ns.BagsShown() or {}
	for i = 1, math.max(#frames, #handles) do
		local frame = frames[i]
		if frame then cover(handleAt(i), frame) elseif handles[i].window then handles[i].window = nil end
		if handles[i] then handles[i]:SetShown(not not frame) end
	end
end

-- Enchanting from the spell wheel -----------------------------------------------------------------------------------------------
-- The bags only open and close in Blizzard's own execution (see Buttons.lua, bags): the tap runs as a macro that casts and presses the
-- same button the Bags button does, and a secure snippet hides the frames again. Both out of combat only.
-- ENCHANTING: any rank has this spell's name in the client's language. SKILL_LINE: what the open window reports. WAIT: seconds.
local ENCHANTING, SKILL_LINE, WAIT = 7411, 333, 3
local PANEL_SLOTS = { "left", "center", "right", "doublewide", "fullscreen" }
local HIDE, SHOW = [[self:GetFrameRef("window"):Hide(true)]], [[self:GetFrameRef("window"):Show(true)]]
-- From the tap until the Enchanting window closes: { till, shown = the window came, ours = the bags are still the ones the tap opened }.
local run

local function nameOf(id) return (C_Spell and C_Spell.GetSpellName or GetSpellInfo)(id) end

local function isEnchanting(entry)
	local name = entry and entry.kind == "spell" and nameOf(entry.id)
	return name and name == nameOf(ENCHANTING) and name
end

local function shown(frame) return not not (frame and frame:IsShown()) end

local function windowShown() return shown(_G.ProfessionsFrame) end

local function enchantingOpen()
	local info = windowShown() and C_TradeSkillUI.GetBaseProfessionInfo()
	return info and info.professionID == SKILL_LINE
end

-- No other window is open: one (or our spellbook) may sit on the left, and a merchant or trade still needs the bags. forGear: the
-- character screen and a disenchanted item's loot are no other window either. A slot keeps a window hidden by HIDE until the next opens.
local function alone(forGear)
	for _, slot in ipairs(PANEL_SLOTS) do
		local frame = GetUIPanel(slot)
		local expected = frame == _G.ProfessionsFrame or forGear and (frame == _G.CharacterFrame or frame == _G.LootFrame)
		if shown(frame) and not expected then return false end
	end

	return not (ns.Book and ns.Book.Right() > 0)
end

-- Windows.lua has to be the one placing the Enchanting window, else the bags keep their usual place.
local function syncSide()
	local left = run and not ns.gearOpen and ns.On("bags") and ns.On("dockLeft") and ns.On("winSpells") and alone() or nil
	if left == ns.bagsLeft then return end

	ns.bagsLeft, ns.panelLeft = left, nil
	layout()
end

-- Out of combat only. The snippet runs in Blizzard's secure execution, so the window's own OnShow and OnHide do too.
local function secureWindow(frame, snippet)
	ns.Secure:SetFrameRef("window", frame)
	ns.Secure:Execute(snippet)
end

local function closeBags() for _, frame in ipairs(ns.BagsShown()) do secureWindow(frame, HIDE) end end

local function watch()
	if not run then return end

	local open = #ns.BagsShown() > 0
	run.ours = open and (run.ours or not run.shown)
	run.shown = run.shown or windowShown()
	if ns.Session() and (windowShown() or not run.shown and GetTime() < run.till) then return syncSide() end
	if InCombatLockdown() then return end

	if run.ours and ns.Session() and alone() then closeBags() end
	run = nil
	syncSide()
end

local function enchantingTap(button)
	if not button.fwtIndex or button:GetAttribute("type") ~= "spell" or #ns.BagsShown() > 0 then return end

	local name = isEnchanting(button.fgEntry)
	if not name or enchantingOpen() then return end

	run = { till = GetTime() + WAIT }
	syncSide()
	return "/cast " .. name .. "\n" .. ns.Buttons.BAGS_MACRO
end

-- Gear for a spell or item --------------------------------------------------------------------------------------------------------
-- While the game waits for an item (the glowing hand), the bags and the character screen are open, so worn gear can be tapped too.
-- The bags only open right through a press (Blizzard fills their slots before it shows them), which has to be part of the tap: our
-- buttons press them with the cast, for the IDs below. The character screen needs no tap: whatever the hand came from, a snippet
-- shows it. Never through ShowUIPanel while the Enchanting window is open, which can close that one to make room and drop its
-- enchant; Windows.lua moves it off the screen instead (ns.gearOpen) and back.
local DISENCHANT, PICK_LOCK, FEED_PET = 13262, 1804, 6991
-- A tap waits CAST_WAIT seconds for its hand. After the pick and its cast the windows stay KEEP seconds, for the next item.
local CAST_WAIT, KEEP = 1, 1.5
local CHARACTER_MACRO = "/click CharacterMicroButton"
-- Items used on gear. One that is not here is added for the session when a tap on it brings an enchant's hand.
local GEAR_ITEMS = {}
for _, id in ipairs({
	2862, 2863, 2871, 7964, 12404, 18262, 23122, 3239, 3240, 3241, 7965, 12643, -- sharpening stones, weightstones
	3824, 3829, 20744, 20745, 20746, 20747, 20748, 20749, 20750, 23123, -- oils
	6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844, 3775, 3776, 5237, 6951, 9186, 10918, 10920, 10921, 10922, -- poisons
	2304, 2313, 4265, 8173, 15564, 18251, -- armor kits
	6529, 6530, 6532, 6533, 6811, 7307, -- fishing lures
	6041, 6042, 6043, 7967, 7969, 12645, 4405, 4406, 4407, 10546, 10548, 18283, -- spikes, spurs, chains, scopes
}) do GEAR_ITEMS[id] = true end
-- From the tap or the hand until the windows may go: { till, waited = the hand came, prof = the Enchanting window was open,
-- bags and char = that window opened with it and is still the same one }.
local gear
local charWas = false

-- An enchant or a disenchant: the only hands that can take worn gear. Pick Lock, Feed Pet and keys want an item in the bags.
local function forWornGear() return SpellCanTargetItem() and (C_Spell.TargetSpellIsEnchanting() or C_Spell.GetTargetSpellID() == DISENCHANT) end

local function free() return alone(true) and not (ns.Hub and ns.Hub.IsOpen()) end

-- The cast as macro text, and whether it can be for worn gear; nil for any other button.
local function gearCast(button)
	local entry, kind = button.fgEntry, button:GetAttribute("type")
	if not entry or entry.kind ~= kind then return end

	local id = entry.id
	if kind == "item" then return GEAR_ITEMS[id] and C_Item.GetItemCount(id) > 0 and "/use item:" .. id, true end
	if kind ~= "spell" then return end

	local name = nameOf(id)
	local worn = name == nameOf(DISENCHANT)
	if not name or not (worn or name == nameOf(PICK_LOCK) or name == nameOf(FEED_PET)) then return end

	return C_Spell.IsSpellUsable(id) and "/cast " .. name, worn
end

local function expectHand(bags, char)
	gear = gear or { prof = windowShown() }
	gear.till, gear.bags, gear.char = GetTime() + CAST_WAIT, gear.bags or bags, gear.char or char
end

local function gearTap(button)
	local cast, worn = gearCast(button)
	if not cast or SpellIsTargeting() or not free() then return end

	local bags = #ns.BagsShown() == 0
	local char = worn and not windowShown() and not (shown(_G.CharacterFrame) and shown(_G.PaperDollFrame))
	if not (bags or char) then return end

	-- The windows first: the game may open the character screen itself with the cast, and a second press would close it again.
	local lines = {}
	if char then lines[1] = CHARACTER_MACRO end
	if bags then lines[#lines + 1] = ns.Buttons.BAGS_MACRO end
	lines[#lines + 1] = cast
	expectHand(bags, char and not shown(_G.CharacterFrame))
	return table.concat(lines, "\n")
end

-- Windows.lua can give both windows a place. The character screen opens on its last page, so only when that shows the gear.
local function canShowCharacter()
	return _G.CharacterFrame and shown(_G.PaperDollFrame) and ns.On("dockLeft") and ns.On("winCharacter") and (ns.On("winSpells") or not windowShown())
end

local function gearWatch()
	local now, waiting, char = GetTime(), SpellCanTargetItem(), shown(_G.CharacterFrame)
	local opened = char and not charWas
	-- What opens or closes is seen in a fight too: a window closed then is no longer ours, one opened by the player's keys is theirs.
	if gear then gear.bags, gear.char = gear.bags and #ns.BagsShown() > 0, gear.char and char and shown(_G.PaperDollFrame) else charWas = char end
	if InCombatLockdown() then
		-- Closed by the player in a fight: the Enchanting window comes back now, not after it.
		if not char then ns.gearOpen = nil end
		return
	end

	if not gear then
		if not (waiting and ns.Session() and free()) then return end

		gear = { prof = windowShown(), char = opened and shown(_G.PaperDollFrame) }
	end
	gear.waited = gear.waited or waiting
	-- Another window, or the Enchanting window opened: the bags may be for that one now. The Enchanting window the hand came from
	-- closed: nothing needs them.
	local other, gone = not alone(true) or windowShown() and not gear.prof, gear.prof and not windowShown()
	if waiting and not other and not char and not gear.tried and forWornGear() and canShowCharacter() then
		secureWindow(_G.CharacterFrame, SHOW)
		gear.char, char = true, true
	end
	gear.tried = gear.tried or waiting
	-- A cast started from the Enchanting window goes on there, so the player gets that window back without waiting for it.
	local busy = waiting or gear.waited and (shown(_G.StaticPopup1) or not gear.prof and UnitCastingInfo("player"))
	if busy then gear.till = now + KEEP end
	if other or gone or not ns.Session() or now >= gear.till then
		if gear.char then secureWindow(_G.CharacterFrame, HIDE) end
		if gear.bags and not other then closeBags() end
		gear, charWas = nil, shown(_G.CharacterFrame)
	end
	ns.gearOpen = gear and char and windowShown() and canShowCharacter() or nil
end

-- A touch in one of the windows with no hand waiting, or in a fight: the player uses them, so they stay.
ns.Listen("GLOBAL_MOUSE_DOWN", function()
	if not (gear and gear.waited) or shown(_G.StaticPopup1) or not InCombatLockdown() and SpellCanTargetItem() then return end

	local frames = ns.BagsShown()
	if shown(_G.CharacterFrame) then frames[#frames + 1] = _G.CharacterFrame end
	for _, frame in ipairs(frames) do if frame:IsMouseOver() then gear.bags, gear.char = nil, nil end end
end)

-- Not while "type" is cleared: Edit Mode, or a tap that only fills the slot (Slotless.lua, which runs first).
local function beforeTap(button)
	if InCombatLockdown() or not ns.Session() then return end

	local macro = enchantingTap(button) or gearTap(button)
	if not macro then return end

	button.fgType = button:GetAttribute("type")
	button:SetAttribute("macrotext", macro)
	button:SetAttribute("type", "macro")
end

local function afterTap(button)
	if InCombatLockdown() then return end

	local entry = button.fgEntry
	if entry and entry.kind == "item" and forWornGear() then GEAR_ITEMS[entry.id] = true end
	if not button.fgType then return end

	button:SetAttribute("type", button.fgType)
	button:SetAttribute("macrotext", nil)
	button.fgType = nil
end

for _, button in ipairs(ns.Slotless.buttons) do
	button:HookScript("PreClick", beforeTap)
	button:HookScript("PostClick", afterTap)
end

-- The Enchanting window's own Enchant button, while the bags are closed: ours lies over it and presses it and the bags. Placed on
-- UIParent, never anchored to Blizzard's button, which would make that window protected. Combat hides it.
local coverParent = CreateFrame("Frame", nil, ns.Secure, "SecureHandlerStateTemplate")
RegisterStateDriver(coverParent, "visibility", "[combat] hide; show")
local press = CreateFrame("Button", "ForeverGoEnchantPress", coverParent, "SecureActionButtonTemplate")
ns.Slotless.Release(press)
press:SetAttribute("type", "click")
press:Hide()
local enchantCover = CreateFrame("Button", nil, coverParent, "SecureActionButtonTemplate")
ns.Slotless.Release(enchantCover)
enchantCover:SetAttribute("type", "macro")
enchantCover:SetFrameStrata("HIGH")
enchantCover:Hide()

-- Blizzard's Create button, while it can be pressed.
local function createButton()
	local page = windowShown() and _G.ProfessionsFrame.CraftingPage
	local button = page and page:IsVisible() and page.CreateButton
	return button and button:IsVisible() and button:IsEnabled() and button, page
end

-- The same, when a press on it will wait for an item and the bags can open with it: an enchant with no item chosen yet.
local function enchantButton()
	local button, page = createButton()
	if not (button and ns.Session() and #ns.BagsShown() == 0 and not SpellIsTargeting() and free()) then return end

	local transaction = page.SchematicForm:GetTransaction()
	local isEnchant = transaction and transaction:IsRecipeType(Enum.TradeskillRecipeType.Enchant)
	return isEnchant and not transaction:GetEnchantAllocation() and button
end

-- The window may have changed since the last poll, so a press looks again: Blizzard's button only while it is under the finger, the
-- bags only with an enchant and only while closed. The macro is empty otherwise, also in the moment a fight starts before the
-- driver hides us, when nothing may be written.
enchantCover:HookScript("PreClick", function(self)
	if InCombatLockdown() then return end

	local button = createButton()
	local hit = button and button:IsMouseOver()
	local bags = hit and enchantButton()
	if bags then expectHand(true) end
	if ns.debugOn then ns.Debug("window", "enchant cover: " .. (bags and "enchant and bags" or hit and "button only" or "moved, nothing")) end
	self:SetAttribute("macrotext", hit and "/click ForeverGoEnchantPress" .. (bags and "\n" .. ns.Buttons.BAGS_MACRO or "") or nil)
end)
enchantCover:HookScript("PostClick", function(self) if not InCombatLockdown() then self:SetAttribute("macrotext", nil) end end)

local function coverEnchant()
	if InCombatLockdown() then return end

	local button = enchantButton()
	local left = button and button:GetLeft()
	if left then
		local s = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
		press:SetAttribute("clickbutton", button)
		enchantCover:ClearAllPoints()
		enchantCover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * s, button:GetBottom() * s)
		enchantCover:SetSize(button:GetWidth() * s, button:GetHeight() * s)
	end
	enchantCover:SetShown(not not left)
end

-- Once per opening, a few polls in, so that BagSlots.lua had its turn. From here, because that file may be what is missing.
local openPolls = 0
local function reportSlots()
	openPolls = #ns.BagsShown() > 0 and openPolls + 1 or 0
	if openPolls == 3 and ns.debugOn then ns.Debug("window", "bag slots: " .. (ns.BagSlotsState and ns.BagSlotsState() or "BagSlots.lua is not loaded")) end
end

local elapsed = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed < POLL then return end

	elapsed = 0
	gearWatch()
	watch()
	coverEnchant()
	follow()
	reportSlots()
end)

ns.Listen("FWT_READY", function()
	if not hooked and UpdateContainerFrameAnchors then
		hooked = true
		hooksecurefunc("UpdateContainerFrameAnchors", layout)
	end
	refresh()
end)

for _, msg in ipairs({ "FWT_DOCK_CHANGED", "FWT_SETTING", "FWT_SCREEN", "FWT_ENABLED" }) do ns.Listen(msg, refresh) end
