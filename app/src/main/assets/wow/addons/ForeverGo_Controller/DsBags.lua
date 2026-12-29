local ns = ForeverGoUI
if not (ns and ns.app and ns.DsLayout and ns.DsUtil) then return end

-- Phase 2: Native Nintendo 3DS Compact Bags Panel (DsBags.lua)
--
-- Hardened via Claude + Codex pre-device audit:
--   - Real one-finger drag-anywhere scrolling on EVERY item tile + scrollbar thumb indicator (U.attachDragScroll)
--   - Zero-taint SecureActionButtonTemplate [Usar] button (parented to UIParent, NOT root, so root Show/Hide stays
--     100% combat-safe; preconfigured out of combat with type="item", item="<bag> <slot>")
--   - Zero-taint SecureActionButtonTemplate [Blizz] button reusing Buttons.lua's native controller bags click macro
--   - Dual-screen Vendor synergy: when MerchantFrame is open on Top Screen, DsBags opens automatically on Bottom
--     Screen with [Vender] + one-tap [Vender Lixo] (sells all grey quality-0 items with value!)

local Ds = ns.DsLayout
local U = ns.DsUtil

local COLS = 7
local GAP = 5
local HEADER_H = 34
local DETAIL_H = 58
local MAX_BAGS = 4

local root, scrollFrame, scrollChild, headerSlots, headerGold, sortBtn, junkBtn, blizzHolder
local detailBar, detailIcon, detailName, detailSub, useHolder, sellBtn, pickupBtn
local secureUseBtn, secureBlizzBtn
local cells = {}
local selected = nil -- { bag, slot, link, icon, quality, count }
local lastZones = nil
local built = false

-- Hybrid C_Container / Classic bag API adapter
local function numSlots(bag)
	if C_Container and C_Container.GetContainerNumSlots then
		return U.safeNum(U.call(C_Container.GetContainerNumSlots, bag)) or 0
	end
	return U.safeNum(U.call(GetContainerNumSlots, bag)) or 0
end

local function itemInfo(bag, slot)
	if C_Container and C_Container.GetContainerItemInfo then
		local info = U.call(C_Container.GetContainerItemInfo, bag, slot)
		if type(info) == "table" and info.iconFileID then
			return {
				icon = info.iconFileID,
				count = U.safeNum(info.stackCount) or 1,
				quality = U.safeNum(info.quality) or 1,
				link = info.hyperlink,
				id = U.safeNum(info.itemID),
				locked = info.isLocked == true,
				noValue = info.hasNoValue == true,
			}
		end
		return nil
	end
	local tex, count, locked, quality, _, _, link, _, noValue, id = U.call(GetContainerItemInfo, bag, slot)
	if not tex then return nil end
	return {
		icon = tex,
		count = U.safeNum(count) or 1,
		quality = U.safeNum(quality) or 1,
		link = link,
		id = U.safeNum(id),
		locked = locked == true,
		noValue = noValue == true,
	}
end

local function qualityRGB(q)
	if C_Item and C_Item.GetItemQualityColor then
		local r, g, b = U.call(C_Item.GetItemQualityColor, q or 1)
		if r and g and b then return r, g, b end
	end
	if ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1] then
		local c = ITEM_QUALITY_COLORS[q or 1]
		return c.r or 1, c.g or 1, c.b or 1
	end
	return 0.85, 0.85, 0.85
end

local function formatGold(copper)
	copper = U.safeNum(copper) or 0
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	if g > 0 then
		return ("|cffffd700%dg|r |cffc7c7cf%ds|r"):format(g, s)
	elseif s > 0 then
		return ("|cffc7c7cf%ds|r |cffeda55f%dc|r"):format(s, c)
	end
	return ("|cffeda55f%dc|r"):format(c)
end

local function scanInventory()
	local filled, empty = {}, {}
	local totalSlots, freeSlots, junkCount = 0, 0, 0
	for bag = 0, MAX_BAGS do
		local n = numSlots(bag)
		totalSlots = totalSlots + n
		for slot = 1, n do
			local info = itemInfo(bag, slot)
			if info then
				info.bag = bag
				info.slot = slot
				info.empty = false
				filled[#filled + 1] = info
				if info.quality == 0 and not info.noValue then junkCount = junkCount + 1 end
			else
				freeSlots = freeSlots + 1
				empty[#empty + 1] = { bag = bag, slot = slot, empty = true }
			end
		end
	end
	-- Occupied items first, followed by visual empty slot tiles so every free slot is clearly visible & tappable!
	for i = 1, #empty do filled[#filled + 1] = empty[i] end
	return filled, freeSlots, totalSlots, junkCount
end

local function updateBadgeOnly()
	if not Ds.IsActive() then return end
	local _, free = scanInventory()
	if free <= 2 then
		Ds.SetBadge("bags", tostring(free), 1.0, 0.35, 0.30)
	elseif free <= 6 then
		Ds.SetBadge("bags", tostring(free), 1.0, 0.78, 0.25)
	else
		Ds.SetBadge("bags", tostring(free), 0.60, 0.85, 0.65)
	end
end

local function useContainerSlot(bag, slot)
	if InCombatLockdown and InCombatLockdown() then return end
	if C_Container and C_Container.UseContainerItem then
		pcall(C_Container.UseContainerItem, bag, slot)
	elseif UseContainerItem then
		pcall(UseContainerItem, bag, slot)
	end
end

local function pickupContainerSlot(bag, slot)
	if InCombatLockdown and InCombatLockdown() then return end
	if C_Container and C_Container.PickupContainerItem then
		pcall(C_Container.PickupContainerItem, bag, slot)
	elseif PickupContainerItem then
		pcall(PickupContainerItem, bag, slot)
	end
end

local function sellAllJunk()
	if InCombatLockdown and InCombatLockdown() then return end
	if not U.isShown(_G.MerchantFrame) then return end
	U.playClick()
	for bag = 0, MAX_BAGS do
		local n = numSlots(bag)
		for slot = 1, n do
			local info = itemInfo(bag, slot)
			if info and info.quality == 0 and not info.noValue and not info.locked then
				useContainerSlot(bag, slot)
			end
		end
	end
end

-- Sync our two UIParent-hosted secure buttons (kept OUTSIDE `root` so `root:Show()/Hide()` never taints in combat!).
local function syncSecureButtons()
	if InCombatLockdown and InCombatLockdown() then return end
	local shown = built and root and root:IsShown()

	if secureBlizzBtn then
		if shown and blizzHolder then
			local allBagsBtn = "GamepadMainActionBarFramePageUnitShortcutsActionBarActionButton7"
			local macro = _G[allBagsBtn] and ("/click " .. allBagsBtn .. " LeftButton 1") or "/click MainMenuBarBackpackButton"
			pcall(function()
				secureBlizzBtn:SetAttribute("type", "macro")
				secureBlizzBtn:SetAttribute("macrotext", macro)
				secureBlizzBtn:ClearAllPoints()
				secureBlizzBtn:SetAllPoints(blizzHolder)
				secureBlizzBtn:Show()
			end)
		else
			pcall(secureBlizzBtn.Hide, secureBlizzBtn)
		end
	end

	if secureUseBtn then
		local atMerchant = U.isShown(_G.MerchantFrame)
		if shown and selected and not atMerchant and useHolder then
			pcall(function()
				secureUseBtn:SetAttribute("type", "item")
				secureUseBtn:SetAttribute("item", selected.bag .. " " .. selected.slot)
				secureUseBtn:ClearAllPoints()
				secureUseBtn:SetAllPoints(useHolder)
				secureUseBtn:Show()
			end)
		else
			pcall(secureUseBtn.Hide, secureUseBtn)
		end
	end
end

local function updateDetailBar()
	if not detailBar then return end
	local inCombat = InCombatLockdown and InCombatLockdown()
	local atMerchant = U.isShown(_G.MerchantFrame)

	if not selected then
		detailIcon:SetTexture(nil)
		detailName:SetText(atMerchant and U.L("Tap an item to sell", "Toque em um item para vender") or U.L("Tap an item for details", "Toque em um item para ver detalhes"))
		detailName:SetTextColor(0.62, 0.66, 0.74)
		detailSub:SetText(atMerchant and U.L("Or use Junk in the header", "Ou use Vender Lixo no topo") or U.L("Drag to scroll | Tap Use to equip", "Arraste para rolar | Toque em Usar para equipar"))
		useHolder:Hide()
		sellBtn:Hide()
		pickupBtn:Hide()
		syncSecureButtons()
		return
	end

	local info = itemInfo(selected.bag, selected.slot)
	if not info then
		selected = nil
		return updateDetailBar()
	end

	detailIcon:SetTexture(info.icon)
	local name, itemType, itemSubType
	if info.link and C_Item and C_Item.GetItemInfo then
		local n, _, _, _, _, t, st = U.call(C_Item.GetItemInfo, info.link)
		name, itemType, itemSubType = n, t, st
	elseif info.link and GetItemInfo then
		local n, _, _, _, _, t, st = U.call(GetItemInfo, info.link)
		name, itemType, itemSubType = n, t, st
	end
	local r, g, b = qualityRGB(info.quality)
	detailName:SetText(name or (info.link and info.link:match("%[(.-)%]")) or "Item")
	detailName:SetTextColor(r, g, b)
	local sub = itemSubType or itemType or (U.L("Bag ", "Bolsa ") .. selected.bag .. " #" .. selected.slot)
	if info.count > 1 then sub = sub .. "  x" .. info.count end
	detailSub:SetText(sub)

	if atMerchant then
		useHolder:Hide()
		sellBtn:SetShown(not inCombat and not info.noValue)
		pickupBtn:ClearAllPoints()
		pickupBtn:SetPoint("RIGHT", sellBtn:IsShown() and sellBtn or detailBar, sellBtn:IsShown() and "LEFT" or "RIGHT", sellBtn:IsShown() and -4 or -6, 0)
		pickupBtn:SetShown(not inCombat)
	else
		sellBtn:Hide()
		useHolder:SetShown(not inCombat)
		pickupBtn:ClearAllPoints()
		pickupBtn:SetPoint("RIGHT", useHolder, "LEFT", -4, 0)
		pickupBtn:SetShown(not inCombat)
	end
	syncSecureButtons()
end

local function selectCellItem(it)
	if not it then return end
	if it.empty then
		-- Tapping an empty slot while holding a cursor item drops it cleanly into that bag slot!
		if GetCursorInfo and U.call(GetCursorInfo) ~= nil then
			U.playClick()
			pickupContainerSlot(it.bag, it.slot)
		else
			selected = nil
			for i = 1, #cells do
				if cells[i]._sel then cells[i]._sel:Hide() end
			end
			updateDetailBar()
		end
		return
	end
	U.playClick()
	selected = it
	for i = 1, #cells do
		local c = cells[i]
		if c._sel then
			c._sel:SetShown(c._item and selected and c._item.bag == selected.bag and c._item.slot == selected.slot)
		end
	end
	updateDetailBar()
	if GameTooltip and GameTooltip.SetOwner and GameTooltip.SetBagItem then
		pcall(function()
			GameTooltip:SetOwner(root, "ANCHOR_NONE")
			GameTooltip:ClearAllPoints()
			GameTooltip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -10, (lastZones and lastZones.botH or 380) + 8)
			GameTooltip:SetBagItem(it.bag, it.slot)
			GameTooltip:Show()
		end)
	end
end

local function ensureCell(idx)
	if cells[idx] then return cells[idx] end
	local b = CreateFrame("Button", nil, scrollChild)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.10, 0.085, 0.07, 0.96)
	b._bg = bg

	local border = b:CreateTexture(nil, "BORDER")
	border:SetAllPoints()
	border:SetColorTexture(0.32, 0.25, 0.17, 0.9)
	b._border = border

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", -2, 2)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b._icon = icon

	local sel = b:CreateTexture(nil, "OVERLAY")
	sel:SetAllPoints()
	sel:SetColorTexture(1.0, 0.85, 0.25, 0.28)
	sel:Hide()
	b._sel = sel

	local cnt = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	cnt:SetPoint("BOTTOMRIGHT", -3, 3)
	b._count = cnt

	local junk = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	junk:SetPoint("TOPLEFT", 3, -2)
	junk:SetText("$")
	junk:SetTextColor(0.75, 0.75, 0.75)
	junk:Hide()
	b._junk = junk

	-- Drag-anywhere scrolling on EVERY item tile; crisp tap selects item (zero accidental consume on scroll!).
	U.attachDragScroll(b, scrollFrame, function(self)
		selectCellItem(self._item)
	end)

	cells[idx] = b
	return b
end

local function refresh()
	updateBadgeOnly()
	if not (built and root and root:IsShown()) then return end

	local items, freeSlots, totalSlots, junkCount = scanInventory()
	headerSlots:SetText((U.L("Bags %d/%d", "Bolsas %d/%d")):format(freeSlots, totalSlots))
	headerGold:SetText(formatGold(U.call(GetMoney) or 0))

	local atMerchant = U.isShown(_G.MerchantFrame)
	local inCombat = InCombatLockdown and InCombatLockdown()
	if junkBtn then
		junkBtn:SetShown(atMerchant and junkCount > 0 and not inCombat)
		if junkCount > 0 then junkBtn._label:SetText((U.L("Junk (%d)", "Lixo (%d)")):format(junkCount)) end
	end

	local w = (lastZones and lastZones.contentW or 440) - 20
	local cellSize = math.max(38, math.min(62, math.floor((w - (COLS - 1) * GAP) / COLS)))

	for i = 1, #items do
		local it = items[i]
		local cell = ensureCell(i)
		cell._item = it
		local col = (i - 1) % COLS
		local row = math.floor((i - 1) / COLS)
		cell:ClearAllPoints()
		cell:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", col * (cellSize + GAP), -row * (cellSize + GAP))
		cell:SetSize(cellSize, cellSize)
		if it.empty then
			cell._bg:SetColorTexture(0.05, 0.06, 0.08, 0.92)
			cell._border:SetColorTexture(0.16, 0.19, 0.25, 0.72)
			cell._icon:SetTexture(nil)
			cell._count:SetText("")
			cell._junk:Hide()
			cell._sel:Hide()
		else
			cell._bg:SetColorTexture(0.09, 0.11, 0.15, 0.96)
			cell._icon:SetTexture(it.icon)
			local r, g, b = qualityRGB(it.quality)
			if it.quality <= 1 then r, g, b = 0.28, 0.31, 0.38 end
			cell._border:SetColorTexture(r, g, b, 0.95)
			cell._count:SetText(it.count > 1 and tostring(it.count) or "")
			cell._junk:SetShown(it.quality == 0)
			cell._sel:SetShown(selected and selected.bag == it.bag and selected.slot == it.slot)
		end
		cell:Show()
	end
	for i = #items + 1, #cells do
		cells[i]._item = nil
		cells[i]:Hide()
	end

	local rows = math.max(1, math.ceil(#items / COLS))
	scrollChild:SetSize(w, rows * (cellSize + GAP) + 8)
	if scrollFrame._dsUpdateThumb then scrollFrame._dsUpdateThumb() end
	updateDetailBar()
end

local function makeSecureOverlayButton(name, text, r, g, b)
	local btn = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
	btn:SetFrameStrata("HIGH")
	btn:SetFrameLevel(42)
	U.armSecureButton(btn)
	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(r, g, b, 0.98)
	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.12)
	local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetText(text)
	btn:Hide()
	return btn
end

local function build()
	if built or not CreateFrame then return end
	built = true

	local T = U.THEME
	root = CreateFrame("Frame", "ForeverGoDsBagsPage", UIParent)
	root:SetFrameStrata("HIGH")
	root:SetFrameLevel(30)
	root:EnableMouse(true)
	U.styleBox(root, T.bg[1], T.bg[2], T.bg[3], 1.0)

	-- Header strip
	local header = CreateFrame("Frame", nil, root)
	header:SetHeight(HEADER_H)
	header:SetPoint("TOPLEFT", root, "TOPLEFT", 6, -4)
	header:SetPoint("TOPRIGHT", root, "TOPRIGHT", -6, -4)

	headerSlots = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	headerSlots:SetPoint("LEFT", 2, 0)
	headerSlots:SetTextColor(T.gold[1], T.gold[2], T.gold[3])

	headerGold = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	headerGold:SetPoint("LEFT", headerSlots, "RIGHT", 10, 0)

	-- Placeholder rect for zero-taint secure Blizz bag button
	blizzHolder = CreateFrame("Frame", nil, header)
	blizzHolder:SetSize(48, 28)
	blizzHolder:SetPoint("RIGHT", header, "RIGHT", 0, 0)

	sortBtn = U.makePill(header, U.L("Sort", "Org"), 46, 28, function()
		if not (InCombatLockdown and InCombatLockdown()) and C_Container and C_Container.SortBags then
			U.playClick()
			pcall(C_Container.SortBags)
		end
	end)
	sortBtn:SetPoint("RIGHT", blizzHolder, "LEFT", -6, 0)

	junkBtn = U.makePill(header, U.L("Junk", "Lixo"), 68, 28, sellAllJunk)
	junkBtn._bg:SetColorTexture(0.42, 0.24, 0.08, 0.98)
	junkBtn._label:SetTextColor(1.0, 0.86, 0.42)
	junkBtn:SetPoint("RIGHT", sortBtn, "LEFT", -8, 0)
	junkBtn:Hide()

	-- Scrollable grid + visible scrollbar indicator
	scrollFrame = CreateFrame("ScrollFrame", "ForeverGoDsBagsScroll", root)
	scrollFrame:SetPoint("TOPLEFT", root, "TOPLEFT", 8, -(HEADER_H + 8))
	scrollFrame:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, DETAIL_H + 6)
	scrollFrame:EnableMouse(true)
	scrollFrame:EnableMouseWheel(true)
	scrollChild = CreateFrame("Frame", nil, scrollFrame)
	scrollFrame:SetScrollChild(scrollChild)
	U.addScrollIndicator(scrollFrame)

	scrollFrame:SetScript("OnMouseWheel", function(self, delta)
		local cur = U.safeNum(self:GetVerticalScroll()) or 0
		local maxS = U.safeNum(self:GetVerticalScrollRange()) or 0
		self:SetVerticalScroll(math.max(0, math.min(maxS, cur - (delta or 0) * 42)))
		if self._dsUpdateThumb then self._dsUpdateThumb() end
	end)
	U.attachDragScroll(scrollFrame, scrollFrame, nil)

	-- Bottom item inspection + action bar
	detailBar = CreateFrame("Frame", nil, root)
	detailBar:SetHeight(DETAIL_H)
	detailBar:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 6, 4)
	detailBar:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 4)
	U.styleBox(detailBar, T.card[1], T.card[2], T.card[3], 0.98, T.border[1], T.border[2], T.border[3], 0.9)

	detailIcon = detailBar:CreateTexture(nil, "ARTWORK")
	detailIcon:SetSize(40, 40)
	detailIcon:SetPoint("LEFT", 8, 0)
	detailIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	detailName = detailBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	detailName:SetPoint("TOPLEFT", detailIcon, "TOPRIGHT", 8, -3)
	detailName:SetPoint("RIGHT", detailBar, "RIGHT", -124, 0)
	detailName:SetJustifyH("LEFT")
	detailName:SetWordWrap(false)

	detailSub = detailBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	detailSub:SetPoint("BOTTOMLEFT", detailIcon, "BOTTOMRIGHT", 8, 4)
	detailSub:SetPoint("RIGHT", detailBar, "RIGHT", -124, 0)
	detailSub:SetJustifyH("LEFT")
	detailSub:SetTextColor(T.sub[1], T.sub[2], T.sub[3])
	detailSub:SetWordWrap(false)

	-- Placeholder rect for zero-taint secure Usar button
	useHolder = CreateFrame("Frame", nil, detailBar)
	useHolder:SetSize(54, 34)
	useHolder:SetPoint("RIGHT", detailBar, "RIGHT", -6, 0)
	useHolder:Hide()

	sellBtn = U.makePill(detailBar, U.L("Sell", "Vender"), 60, 34, function()
		if selected and U.isShown(_G.MerchantFrame) then
			U.playClick()
			useContainerSlot(selected.bag, selected.slot)
		end
	end)
	sellBtn._bg:SetColorTexture(0.42, 0.24, 0.08, 0.98)
	sellBtn:SetPoint("RIGHT", detailBar, "RIGHT", -6, 0)
	sellBtn:Hide()

	pickupBtn = U.makePill(detailBar, U.L("Pick", "Pegar"), 52, 34, function()
		if selected then
			U.playClick()
			pickupContainerSlot(selected.bag, selected.slot)
		end
	end)
	pickupBtn:SetPoint("RIGHT", useHolder, "LEFT", -6, 0)
	pickupBtn:Hide()

	-- Build the two UIParent-hosted secure buttons out of combat
	if not (InCombatLockdown and InCombatLockdown()) then
		secureUseBtn = makeSecureOverlayButton("ForeverGoDsBagsUseBtn", U.L("Use", "Usar"), 0.16, 0.34, 0.18)
		secureBlizzBtn = makeSecureOverlayButton("ForeverGoDsBagsBlizzBtn", "Blizz", T.pill[1], T.pill[2], T.pill[3])
	end

	root:Hide()
end

local function layout(z)
	lastZones = z
	if not built then build() end
	if not root then return end
	root:ClearAllPoints()
	root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.contentL - 2, -z.contentTop)
	root:SetSize(z.contentW + 4, z.contentH)
	if root:IsShown() then refresh() else syncSecureButtons() end
end

local function show(z)
	layout(z)
	if root then
		root:Show()
		refresh()
	end
end

local function hide()
	if root then root:Hide() end
	syncSecureButtons()
	if GameTooltip and GameTooltip.IsOwned and root and U.call(GameTooltip.IsOwned, GameTooltip, root) then
		pcall(GameTooltip.Hide, GameTooltip)
	end
end

Ds.RegisterPage("bags", {
	getFrame = function() return root end,
	layout = layout,
	show = show,
	hide = hide,
	onDsApply = function(z) lastZones = z; updateBadgeOnly() end,
})

for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
	ns.Listen(ev, function()
		if not Ds.IsActive() then return end
		if built and root and root:IsShown() then refresh() else updateBadgeOnly() end
	end)
end

ns.Listen("PLAYER_REGEN_DISABLED", function()
	if secureUseBtn then pcall(secureUseBtn.Hide, secureUseBtn) end
	if secureBlizzBtn then pcall(secureBlizzBtn.Hide, secureBlizzBtn) end
end)
