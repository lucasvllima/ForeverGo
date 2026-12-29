local ns = ForeverGoUI
if not (ns and ns.app and ns.DsLayout and ns.DsUtil) then return end

-- Phase 2: Native Nintendo 3DS HOME / System Quick-Launcher Tab (DsMenu.lua)
--
-- Zero-taint implementation matching ForeverGo_Touch/Buttons.lua:
--   Every tile overlays a UIParent-hosted SecureActionButtonTemplate that clicks Blizzard's OWN micro-button
--   (CharacterMicroButton, TalentMicroButton, SpellbookMicroButton, ProfessionMicroButton, AchievementMicroButton,
--   LFDMicroButton, GuildMicroButton, MainMenuMicroButton) so opening ANY panel NEVER triggers ADDON_ACTION_BLOCKED!

local Ds = ns.DsLayout
local U = ns.DsUtil

local COLS = 2
local GAP = 8
local HEADER_H = 34

local root, headerTitle, hintsBtn, combatNote
local tileHolders = {}
local secureTiles = {}
local lastZones = nil
local built = false

local TILES = {
	{
		id = "character",
		label = U.L("Character", "Personagem"),
		sub = U.L("Gear and stats", "Equipamento e atributos"),
		icon = [[Interface\Icons\INV_Helmet_03]],
		names = { "CharacterMicroButton" },
	},
	{
		id = "talents",
		label = U.L("Talents", "Talentos"),
		sub = U.L("Tree and spec", "Árvore e especialização"),
		icon = [[Interface\Icons\Ability_Marksmanship]],
		names = { "TalentMicroButton", "PlayerSpellsMicroButton" },
	},
	{
		id = "spellbook",
		label = U.L("Spellbook", "Grimório"),
		sub = U.L("Spells and abilities", "Magias e habilidades"),
		icon = [[Interface\Icons\INV_Misc_Book_09]],
		names = { "SpellbookMicroButton", "PlayerSpellsMicroButton" },
	},
	{
		id = "professions",
		label = U.L("Professions", "Profissões"),
		sub = U.L("Crafts and recipes", "Ofícios e receitas"),
		icon = [[Interface\Icons\Trade_BlackSmithing]],
		names = { "ProfessionMicroButton", "ForeverGoDsToggleProfessions" },
	},
	{
		id = "achievements",
		label = U.L("Achievements", "Conquistas"),
		sub = U.L("Progress and titles", "Progresso e títulos"),
		icon = [[Interface\Icons\Achievement_Level_60]],
		names = { "AchievementMicroButton" },
	},
	{
		id = "lfg",
		label = U.L("Dungeons", "Masmorras"),
		sub = U.L("Group finder", "Localizador de grupos"),
		icon = [[Interface\Icons\INV_Misc_GroupLooking]],
		names = { "LFDMicroButton", "LFGMicroButton" },
	},
	{
		id = "social",
		label = "Social",
		sub = U.L("Friends and guild", "Amigos e guilda"),
		icon = [[Interface\Icons\INV_Letter_15]],
		names = { "SocialsMicroButton", "QuickJoinToastButton", "GuildMicroButton" },
	},
	{
		id = "settings",
		label = U.L("Menu / Options", "Menu / Opções"),
		sub = U.L("ESC menu and settings", "Menu ESC e configurações"),
		icon = [[Interface\Icons\Trade_Engineering]],
		names = { "ForeverGoDsGameMenu" },
	},
}

local function syncSecureTiles()
	if InCombatLockdown and InCombatLockdown() then return end
	local shown = built and root and root:IsShown()
	for i = 1, #TILES do
		local sec = secureTiles[i]
		local holder = tileHolders[i]
		if sec then
			if shown and holder then
				U.bindSecureClick(sec, TILES[i].names)
				pcall(function()
					sec:ClearAllPoints()
					sec:SetAllPoints(holder)
					sec:Show()
				end)
			else
				pcall(sec.Hide, sec)
			end
		end
	end
end

local function updateHintsLabel()
	if not hintsBtn then return end
	local hidden = Ds.AreHintsHidden and Ds.AreHintsHidden()
	hintsBtn._label:SetText(hidden and U.L("Hints: Off", "Dicas: Off") or U.L("Hints: On", "Dicas: On"))
	if hidden then
		hintsBtn._bg:SetColorTexture(0.15, 0.13, 0.10, 0.98)
		hintsBtn._label:SetTextColor(0.76, 0.72, 0.64)
	else
		hintsBtn._bg:SetColorTexture(0.28, 0.21, 0.10, 0.99)
		hintsBtn._label:SetTextColor(1.0, 0.85, 0.35)
	end
end

local function updateTileStates()
	if not built then return end
	local T = U.THEME
	local inCombat = InCombatLockdown and InCombatLockdown()
	if combatNote then combatNote:SetShown(inCombat) end
	updateHintsLabel()
	for i = 1, #tileHolders do
		local b = tileHolders[i]
		if b then
			if inCombat then
				b._bg:SetColorTexture(0.07, 0.06, 0.055, 0.72)
				b._title:SetTextColor(0.44, 0.40, 0.36)
				b._sub:SetTextColor(0.34, 0.31, 0.28)
				b._icon:SetDesaturated(true)
			else
				b._bg:SetColorTexture(T.card[1], T.card[2], T.card[3], T.card[4])
				b._title:SetTextColor(T.gold[1], T.gold[2], T.gold[3])
				b._sub:SetTextColor(T.sub[1], T.sub[2], T.sub[3])
				b._icon:SetDesaturated(false)
			end
		end
	end
	syncSecureTiles()
end

local function layoutTiles(z)
	if not (built and root) then return end
	local padX = 10
	local topY = HEADER_H + 8
	local availW = math.max(120, (z.contentW + 4) - padX * 2)
	local availH = math.max(120, z.contentH - topY - 10)
	local rows = math.ceil(#TILES / COLS)
	local tileW = math.floor((availW - (COLS - 1) * GAP) / COLS)
	local tileH = math.max(52, math.min(96, math.floor((availH - (rows - 1) * GAP) / rows)))

	for i = 1, #tileHolders do
		local b = tileHolders[i]
		local col = (i - 1) % COLS
		local row = math.floor((i - 1) / COLS)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", root, "TOPLEFT", padX + col * (tileW + GAP), -(topY + row * (tileH + GAP)))
		b:SetSize(tileW, tileH)
	end
	updateTileStates()
end

local function build()
	if built or not CreateFrame then return end
	built = true

	-- Helper fallback for Professions if ProfessionMicroButton is absent on this client flavor.
	if not _G.ForeverGoDsToggleProfessions then
		local ph = CreateFrame("Button", "ForeverGoDsToggleProfessions", UIParent)
		if ph.RegisterForClicks then pcall(ph.RegisterForClicks, ph, "AnyUp") end
		ph:SetScript("OnClick", function()
			if not (InCombatLockdown and InCombatLockdown()) and ToggleProfessionsBook then pcall(ToggleProfessionsBook) end
		end)
	end

	-- SecureHandlerClickTemplate for GameMenuFrame (identical to ForeverGo_Touch/Buttons.lua:692 —
	-- MainMenuMicroButton ignores clicks when IsMouseOver() is false, so a secure frame ref shows GameMenuFrame cleanly!).
	if not _G.ForeverGoDsGameMenu and not (InCombatLockdown and InCombatLockdown()) then
		local gm = CreateFrame("Button", "ForeverGoDsGameMenu", UIParent, "SecureHandlerClickTemplate")
		U.armSecureButton(gm)
		if _G.GameMenuFrame and gm.SetFrameRef then pcall(gm.SetFrameRef, gm, "gamemenu", _G.GameMenuFrame) end
		pcall(gm.SetAttribute, gm, "_onclick", [[
			local menu = self:GetFrameRef("gamemenu")
			if menu and not PlayerInCombat() then menu:Show(true) end
		]])
	end

	local T = U.THEME
	root = CreateFrame("Frame", "ForeverGoDsMenuPage", UIParent)
	root:SetFrameStrata("HIGH")
	root:SetFrameLevel(30)
	root:EnableMouse(true)
	U.styleBox(root, T.bg[1], T.bg[2], T.bg[3], 1.0)

	local header = CreateFrame("Frame", nil, root)
	header:SetHeight(HEADER_H)
	header:SetPoint("TOPLEFT", root, "TOPLEFT", 10, -4)
	header:SetPoint("TOPRIGHT", root, "TOPRIGHT", -10, -4)

	headerTitle = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	headerTitle:SetPoint("LEFT", 0, 0)
	headerTitle:SetText(U.L("3DS Menu", "Menu 3DS"))
	headerTitle:SetTextColor(T.gold[1], T.gold[2], T.gold[3])

	-- Quick access to ForeverGo app Quick Menu (clearly labeled ForeverGo!)
	local fgoBtn = U.makePill(header, "ForeverGo", 82, 28, function()
		U.playClick()
		if ns.BeaconMenu then pcall(ns.BeaconMenu) end
	end)
	fgoBtn._bg:SetColorTexture(0.28, 0.21, 0.09, 0.99)
	fgoBtn._label:SetTextColor(1.0, 0.85, 0.35)
	fgoBtn:SetPoint("RIGHT", header, "RIGHT", 0, 0)

	-- 1-tap toggle for Blizzard's top-left Gamepad Hint box (hidden by default for a clean 3D top screen)
	hintsBtn = U.makePill(header, U.L("Hints: Off", "Dicas: Off"), 76, 28, function()
		U.playClick()
		if Ds.SetHintsHidden and Ds.AreHintsHidden then
			Ds.SetHintsHidden(not Ds.AreHintsHidden())
			updateHintsLabel()
		end
	end)
	hintsBtn:SetPoint("RIGHT", fgoBtn, "LEFT", -6, 0)

	combatNote = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	combatNote:SetPoint("RIGHT", hintsBtn, "LEFT", -8, 0)
	combatNote:SetText(U.L("In combat", "Em combate"))
	combatNote:SetTextColor(0.95, 0.40, 0.35)
	combatNote:Hide()

	for i = 1, #TILES do
		local def = TILES[i]
		local b = CreateFrame("Frame", nil, root)
		local bg = U.styleBox(b, T.card[1], T.card[2], T.card[3], T.card[4], T.border[1], T.border[2], T.border[3], 0.88)
		b._bg = bg

		local icon = b:CreateTexture(nil, "ARTWORK")
		icon:SetSize(36, 36)
		icon:SetPoint("LEFT", 10, 0)
		icon:SetTexture(def.icon)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b._icon = icon

		local title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
		title:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		title:SetJustifyH("LEFT")
		title:SetWordWrap(false)
		title:SetText(def.label)
		b._title = title

		local sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sub:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 3)
		sub:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		sub:SetJustifyH("LEFT")
		sub:SetWordWrap(false)
		sub:SetText(def.sub)
		b._sub = sub

		tileHolders[i] = b

		if not (InCombatLockdown and InCombatLockdown()) then
			local sec = CreateFrame("Button", "ForeverGoDsMenuBtn_" .. def.id, UIParent, "SecureActionButtonTemplate")
			sec:SetFrameStrata("HIGH")
			sec:SetFrameLevel(36)
			U.armSecureButton(sec)
			local hl = sec:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetColorTexture(1, 1, 1, 0.08)
			sec:SetScript("PostClick", function() U.playClick() end)
			sec:Hide()
			secureTiles[i] = sec
		end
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
	layoutTiles(z)
end

local function show(z)
	layout(z)
	if root then
		root:Show()
		updateTileStates()
	end
end

local function hide()
	if root then root:Hide() end
	syncSecureTiles()
end

Ds.RegisterPage("menu", {
	getFrame = function() return root end,
	layout = layout,
	show = show,
	hide = hide,
	onDsApply = function(z) lastZones = z end,
})

ns.Listen("PLAYER_REGEN_DISABLED", function()
	for i = 1, #secureTiles do
		if secureTiles[i] then pcall(secureTiles[i].Hide, secureTiles[i]) end
	end
	updateTileStates()
end)

ns.Listen("PLAYER_REGEN_ENABLED", updateTileStates)
