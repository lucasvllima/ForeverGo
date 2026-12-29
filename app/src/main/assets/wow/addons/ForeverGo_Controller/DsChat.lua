local ns = ForeverGoUI
if not (ns and ns.app and ns.DsLayout and ns.DsUtil) then return end

-- Phase 2: Native Nintendo 3DS Chat Dock (DsChat.lua)
--
-- Hardened via Claude + Codex pre-device audit:
--   - Docks REAL ChatFrame1 + ChatFrame1EditBox inside the bottom-center "Chat" tab (secret chat text safe!)
--   - On hide: ALWAYS clears ChatFrame1EditBox focus & hides it (so Android IME keyboard NEVER stays stuck open!),
--     and drops ChatFrame1 back to BACKGROUND strata so invisible chat children can NEVER steal taps from Bags/Quests!
--   - Uses HIGH strata (level 30/34/38) so GameMenuFrame & StaticPopups (DIALOG) always sit cleanly above!
--   - Captures & faithfully restores Chat chrome alpha on DS_OFF / Edit Mode.

local Ds = ns.DsLayout
local U = ns.DsUtil

local TOOLBAR_H = 34
local EDIT_H = 32

local root, toolbar, typeBtn, scrollDownBtn
local channelButtons = {}
local activeChannelIdx = 1
local lastZones = nil
local built = false
local unread = 0
local savedChromeAlpha = {}

local CHANNELS = {
	{ label = U.L("Say", "Falar"),      cmd = "/s " },
	{ label = U.L("Party", "Grupo"),    cmd = "/p " },
	{ label = U.L("Guild", "Guilda"),   cmd = "/g " },
	{ label = U.L("General", "Geral"),  cmd = "/1 " },
}

local CHAT_CHROME = {
	"GeneralDockManager",
	"ChatFrame1Tab",
	"ChatFrame2Tab",
	"ChatFrameMenuButton",
	"ChatFrameChannelButton",
	"QuickJoinToastButton",
}

local function hideChatChrome()
	for i = 1, #CHAT_CHROME do
		local f = _G[CHAT_CHROME[i]]
		if f and U.canTouch(f) and f.SetAlpha then
			if savedChromeAlpha[f] == nil and f.GetAlpha then
				savedChromeAlpha[f] = U.safeNum(U.call(f.GetAlpha, f)) or 1
			end
			pcall(f.SetAlpha, f, 0)
		end
	end
end

local function restoreChatChrome()
	for f, a in pairs(savedChromeAlpha) do
		if U.canTouch(f) and f.SetAlpha then pcall(f.SetAlpha, f, a) end
	end
	savedChromeAlpha = {}
end

local function dismissEditBox()
	local eb = _G.ChatFrame1EditBox
	if not (eb and U.canTouch(eb)) then return end
	pcall(function()
		if eb.HasFocus and eb:HasFocus() and eb.ClearFocus then eb:ClearFocus() end
		if ChatEdit_DeactivateChat then
			ChatEdit_DeactivateChat(eb)
		elseif ChatFrameUtil and ChatFrameUtil.DeactivateChat then
			ChatFrameUtil.DeactivateChat(eb)
		else
			if eb.Hide then eb:Hide() end
		end
	end)
end

local function focusChat(prefix)
	local eb = _G.ChatFrame1EditBox
	if not (eb and U.canTouch(eb)) then return end
	U.playClick()
	pcall(function()
		if ChatFrame_OpenChat then
			ChatFrame_OpenChat(prefix or "", _G.ChatFrame1)
		elseif ChatFrameUtil and ChatFrameUtil.OpenChat then
			ChatFrameUtil.OpenChat(prefix or "", _G.ChatFrame1)
		else
			eb:Show()
			eb:SetFocus()
			if prefix and prefix ~= "" then eb:SetText(prefix) end
		end
	end)
end

local function dockRealChat(z, visible)
	local chat = _G.ChatFrame1
	local eb = _G.ChatFrame1EditBox
	if not (chat and U.canTouch(chat)) then return end
	U.capture(chat)
	pcall(function()
		if chat.SetUserPlaced then chat:SetUserPlaced(true) end
		if visible then
			if chat.SetFrameStrata then U.raw(chat, "SetFrameStrata", "HIGH") end
			if chat.SetFrameLevel then chat:SetFrameLevel(34) end
			if chat.SetAlpha then chat:SetAlpha(1) end
			if chat.EnableMouse then chat:EnableMouse(true) end
			local cw = math.max(120, z.contentW - 14)
			local ch = math.max(80, z.contentH - TOOLBAR_H - EDIT_H - 36)
			U.raw(chat, "ClearAllPoints")
			U.raw(chat, "SetPoint", "TOPLEFT", UIParent, "TOPLEFT", z.contentL + 6, -(z.contentTop + TOOLBAR_H + 14))
			chat:SetSize(cw, ch)
			if chat.ScrollToBottom then chat:ScrollToBottom() end
		else
			-- Drop strata to BACKGROUND + alpha 0 so invisible chat children NEVER steal taps from Bags/Quests!
			if chat.SetFrameStrata then U.raw(chat, "SetFrameStrata", "BACKGROUND") end
			if chat.SetAlpha then chat:SetAlpha(0) end
			if chat.EnableMouse then chat:EnableMouse(false) end
			U.raw(chat, "ClearAllPoints")
			U.raw(chat, "SetPoint", "TOPLEFT", UIParent, "TOPLEFT", z.contentL + 6, -(z.contentTop + TOOLBAR_H + 6))
		end
	end)
	hideChatChrome()

	if eb and U.canTouch(eb) then
		U.capture(eb)
		pcall(function()
			if eb.SetFrameStrata then U.raw(eb, "SetFrameStrata", visible and "HIGH" or "BACKGROUND") end
			if eb.SetFrameLevel then eb:SetFrameLevel(38) end
			if eb.SetAlpha then eb:SetAlpha(visible and 1 or 0) end
			if eb.EnableMouse then eb:EnableMouse(visible) end
			U.raw(eb, "ClearAllPoints")
			U.raw(eb, "SetPoint", "BOTTOMLEFT", UIParent, "BOTTOMLEFT", z.contentL + 4, z.contentBot + 20)
			U.raw(eb, "SetPoint", "BOTTOMRIGHT", UIParent, "BOTTOMLEFT", z.contentL + z.contentW - 4, z.contentBot + 20)
		end)
		if not visible then
			dismissEditBox()
			pcall(eb.Hide, eb)
		end
	end
end

local function updateChannelHighlight()
	local T = U.THEME
	for i = 1, #channelButtons do
		local b = channelButtons[i]
		if b then
			if i == activeChannelIdx then
				b._bg:SetColorTexture(T.pillOn[1], T.pillOn[2], T.pillOn[3], 1)
				b._label:SetTextColor(T.gold[1], T.gold[2], T.gold[3])
			else
				b._bg:SetColorTexture(T.pill[1], T.pill[2], T.pill[3], 0.98)
				b._label:SetTextColor(0.86, 0.82, 0.74)
			end
		end
	end
end

local function build()
	if built or not CreateFrame then return end
	built = true

	local T = U.THEME
	root = CreateFrame("Frame", "ForeverGoDsChatPage", UIParent)
	root:SetFrameStrata("HIGH")
	root:SetFrameLevel(30)
	root:EnableMouse(true)
	U.styleBox(root, T.bg[1], T.bg[2], T.bg[3], 1.0)

	toolbar = CreateFrame("Frame", nil, root)
	toolbar:SetHeight(TOOLBAR_H)
	toolbar:SetPoint("TOPLEFT", root, "TOPLEFT", 6, -4)
	toolbar:SetPoint("TOPRIGHT", root, "TOPRIGHT", -6, -4)

	local x = 0
	for i = 1, #CHANNELS do
		local ch = CHANNELS[i]
		local b = U.makePill(toolbar, ch.label, 52, 28, function()
			activeChannelIdx = i
			updateChannelHighlight()
			focusChat(ch.cmd)
		end)
		b:SetPoint("LEFT", toolbar, "LEFT", x, 0)
		channelButtons[i] = b
		x = x + 56
	end
	updateChannelHighlight()

	typeBtn = U.makePill(toolbar, U.L("Type", "Digitar"), 64, 28, function() focusChat("") end)
	typeBtn._bg:SetColorTexture(0.28, 0.21, 0.09, 0.99)
	typeBtn._label:SetTextColor(T.gold[1], T.gold[2], T.gold[3])
	typeBtn:SetPoint("RIGHT", toolbar, "RIGHT", 0, 0)

	scrollDownBtn = U.makePill(toolbar, U.L("End", "Fim"), 38, 28, function()
		U.playClick()
		if _G.ChatFrame1 and _G.ChatFrame1.ScrollToBottom then pcall(_G.ChatFrame1.ScrollToBottom, _G.ChatFrame1) end
	end)
	scrollDownBtn:SetPoint("RIGHT", typeBtn, "LEFT", -6, 0)

	-- Tactile input tray at the bottom where ChatFrame1EditBox docks
	local tray = CreateFrame("Button", nil, root)
	tray:SetHeight(EDIT_H)
	tray:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 6, 4)
	tray:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 4)
	U.styleBox(tray, T.card[1], T.card[2], T.card[3], 0.98, T.border[1], T.border[2], T.border[3], 0.9)
	local hint = tray:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("LEFT", 10, 0)
	hint:SetText(U.L("Tap here to type in chat...", "Toque aqui para digitar no chat..."))
	hint:SetTextColor(T.sub[1], T.sub[2], T.sub[3])
	tray:SetScript("OnClick", function() focusChat("") end)

	root:Hide()
end

local function layout(z)
	lastZones = z
	if not built then build() end
	if not root then return end
	root:ClearAllPoints()
	root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.contentL - 2, -z.contentTop)
	root:SetSize(z.contentW + 4, z.contentH)
	dockRealChat(z, root:IsShown())
end

local function show(z)
	unread = 0
	Ds.SetBadge("chat", "")
	layout(z)
	if root then
		root:Show()
		dockRealChat(z, true)
	end
end

local function hide()
	dismissEditBox()
	if root then root:Hide() end
	if lastZones and Ds.IsActive() then dockRealChat(lastZones, false) end
end

local function restore()
	dismissEditBox()
	restoreChatChrome()
	local eb = _G.ChatFrame1EditBox
	if eb and U.canTouch(eb) then
		pcall(function()
			if eb.SetAlpha then eb:SetAlpha(1) end
			if eb.EnableMouse then eb:EnableMouse(true) end
		end)
	end
end

Ds.RegisterPage("chat", {
	getFrame = function() return root end,
	layout = layout,
	show = show,
	hide = hide,
	restore = restore,
	onDsApply = function(z)
		lastZones = z
		dockRealChat(z, Ds.ActiveTab() == "chat")
	end,
})

local function onChatAlert()
	if not Ds.IsActive() then return end
	if Ds.ActiveTab() == "chat" then return end
	unread = math.min(99, unread + 1)
	Ds.SetBadge("chat", tostring(unread), 1.0, 0.82, 0.25)
end

for _, ev in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_RAID", "CHAT_MSG_SAY" }) do
	ns.Listen(ev, onChatAlert)
end
ns.Listen("UPDATE_CHAT_WINDOWS", function()
	if Ds.IsActive() and lastZones then dockRealChat(lastZones, Ds.ActiveTab() == "chat") end
end)
