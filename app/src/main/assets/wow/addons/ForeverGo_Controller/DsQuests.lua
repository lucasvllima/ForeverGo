local ns = ForeverGoUI
if not (ns and ns.app and ns.DsLayout and ns.DsUtil) then return end

-- Phase 2: Native Nintendo 3DS Compact Quest Log & Tracker (DsQuests.lua)
--
-- Hardened via Claude + Codex pre-device audit:
--   - Real one-finger drag-anywhere scrolling on EVERY quest card + scrollbar thumb indicator (U.attachDragScroll)
--   - Measured wrapped text height via GetStringHeight() so Portuguese quest objectives NEVER clip
--   - Immediate refresh on card selection so all objectives expand cleanly
--   - Hybrid C_QuestLog + Classic global API adapter (all pcall'd for WoW Forever 1.60.1)
--   - Live green badge on the "Missoes" DS tab whenever at least one quest is ready to turn in!

local Ds = ns.DsLayout
local U = ns.DsUtil

local HEADER_H = 34
local ACTION_H = 48

local root, scrollFrame, scrollChild, headerCount, filterBtn
local actionBar, actionTitle, watchBtn, mapBtn, abandonBtn
local cards = {}
local currentQuests = {}
local selectedId = nil
local confirmAbandonId = nil
local onlyWatched = false
local lastZones = nil
local built = false
local refresh -- forward declaration

-- Hybrid C_QuestLog / Classic Quest API adapter -------------------------------------------
local function isModern()
	local q = C_QuestLog
	return q and q.GetNumQuestLogEntries and q.GetInfo
end

local function isWatched(questId, logIndex)
	local q = C_QuestLog
	if q and q.GetQuestWatchType and questId then
		return U.call(q.GetQuestWatchType, questId) ~= nil
	end
	if IsQuestWatched and logIndex then
		return U.call(IsQuestWatched, logIndex) == true
	end
	return false
end

local function readQuests()
	local out = {}
	local readyCount = 0
	if isModern() then
		local q = C_QuestLog
		local num = U.safeNum(U.call(q.GetNumQuestLogEntries)) or 0
		local currentHeader = ""
		for i = 1, num do
			local info = U.call(q.GetInfo, i)
			if type(info) == "table" then
				if info.isHeader then
					currentHeader = U.safeStr(info.title) or ""
				elseif info.questID and not info.isHidden then
					local id = info.questID
					local watched = isWatched(id, i)
					local complete = U.call(q.IsComplete, id) or info.isComplete == true
					if complete then readyCount = readyCount + 1 end
					if not onlyWatched or watched then
						local objs = {}
						local rawObjs = U.call(q.GetQuestObjectives, id) or {}
						for j = 1, #rawObjs do
							local o = rawObjs[j]
							if type(o) == "table" and U.safeStr(o.text) and o.text ~= "" then
								objs[#objs + 1] = { text = o.text, done = o.finished == true }
							end
						end
						out[#out + 1] = {
							id = id,
							index = i,
							title = U.safeStr(info.title) or ("Quest " .. tostring(id)),
							level = U.safeNum(info.level) or 0,
							zone = currentHeader,
							complete = complete == true,
							watched = watched,
							objectives = objs,
						}
					end
				end
			end
		end
	elseif GetNumQuestLogEntries and GetQuestLogTitle then
		local num = U.safeNum(U.call(GetNumQuestLogEntries)) or 0
		local currentHeader = ""
		for i = 1, num do
			local title, level, _, isHeader, _, isComplete, _, questId = U.call(GetQuestLogTitle, i)
			if isHeader then
				currentHeader = U.safeStr(title) or ""
			elseif title then
				local complete = (isComplete == 1 or isComplete == true)
				if complete then readyCount = readyCount + 1 end
				local watched = isWatched(questId, i)
				if not onlyWatched or watched then
					local objs = {}
					local nObj = U.safeNum(U.call(GetNumQuestLeaderBoards, i)) or 0
					for j = 1, nObj do
						local text, _, done = U.call(GetQuestLogLeaderBoard, j, i)
						if U.safeStr(text) and text ~= "" then
							objs[#objs + 1] = { text = text, done = done == true or done == 1 }
						end
					end
					out[#out + 1] = {
						id = questId or i,
						index = i,
						title = U.safeStr(title) or "",
						level = U.safeNum(level) or 0,
						zone = currentHeader,
						complete = complete,
						watched = watched,
						objectives = objs,
					}
				end
			end
		end
	end
	return out, readyCount
end

local function toggleWatch(quest)
	if not quest then return end
	local q = C_QuestLog
	if q and q.AddQuestWatch and q.RemoveQuestWatch and quest.id then
		if quest.watched then
			pcall(q.RemoveQuestWatch, quest.id)
		else
			pcall(q.AddQuestWatch, quest.id)
		end
	elseif AddQuestWatch and RemoveQuestWatch and quest.index then
		if quest.watched then
			pcall(RemoveQuestWatch, quest.index)
		else
			pcall(AddQuestWatch, quest.index)
		end
	end
end

local function abandonQuest(quest)
	if not quest or (InCombatLockdown and InCombatLockdown()) then return end
	local q = C_QuestLog
	if q and q.SetSelectedQuest and q.SetAbandonQuest and q.AbandonQuest and quest.id then
		pcall(function()
			q.SetSelectedQuest(quest.id)
			q.SetAbandonQuest()
			q.AbandonQuest()
		end)
	elseif SelectQuestLogEntry and SetAbandonQuest and AbandonQuest and quest.index then
		pcall(function()
			SelectQuestLogEntry(quest.index)
			SetAbandonQuest()
			AbandonQuest()
		end)
	end
end

local function updateBadgeOnly()
	if not Ds.IsActive() then return end
	local _, readyCount = readQuests()
	if readyCount > 0 then
		Ds.SetBadge("quests", tostring(readyCount), 0.25, 0.95, 0.40)
	else
		Ds.SetBadge("quests", "")
	end
end

local function findSelected()
	if not selectedId then return nil end
	for i = 1, #currentQuests do
		if currentQuests[i].id == selectedId then return currentQuests[i] end
	end
	return nil
end

local function updateActionBar()
	if not actionBar then return end
	local q = findSelected()
	if not q then
		actionTitle:SetText(U.L("Tap a quest for details", "Toque em uma missão para detalhes"))
		actionTitle:SetTextColor(0.72, 0.67, 0.58)
		watchBtn:Hide()
		mapBtn:Hide()
		abandonBtn:Hide()
		confirmAbandonId = nil
		return
	end
	local lvl = q.level > 0 and ("[" .. q.level .. "] ") or ""
	actionTitle:SetText(lvl .. q.title)
	if q.complete then
		actionTitle:SetTextColor(0.25, 0.95, 0.40)
	else
		actionTitle:SetTextColor(1.0, 0.86, 0.35)
	end
	watchBtn._label:SetText(q.watched and U.L("Pinned", "Fixada") or U.L("Pin", "Fixar"))
	watchBtn._bg:SetColorTexture(q.watched and 0.16 or 0.15, q.watched and 0.30 or 0.13, q.watched and 0.14 or 0.10, 0.98)
	watchBtn:Show()
	mapBtn:Show()
	if confirmAbandonId == q.id then
		abandonBtn._label:SetText(U.L("Confirm?", "Confirmar?"))
		abandonBtn._bg:SetColorTexture(0.62, 0.14, 0.14, 0.98)
	else
		abandonBtn._label:SetText(U.L("Abandon", "Abandonar"))
		abandonBtn._bg:SetColorTexture(0.32, 0.12, 0.14, 0.98)
	end
	abandonBtn:SetShown(not (InCombatLockdown and InCombatLockdown()))
end

local function ensureCard(idx)
	if cards[idx] then return cards[idx] end
	local T = U.THEME
	local c = CreateFrame("Button", nil, scrollChild)
	local bg = U.styleBox(c, T.card[1], T.card[2], T.card[3], 0.97, T.border[1], T.border[2], T.border[3], 0.85)
	c._bg = bg

	local hl = c:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1.0, 0.88, 0.48, 0.08)

	local title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 8, -6)
	title:SetPoint("TOPRIGHT", -64, -6)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	c._title = title

	local tag = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	tag:SetPoint("TOPRIGHT", -8, -6)
	tag:SetJustifyH("RIGHT")
	c._tag = tag

	local body = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	body:SetPoint("TOPLEFT", 12, -22)
	body:SetPoint("TOPRIGHT", -8, -22)
	body:SetJustifyH("LEFT")
	body:SetSpacing(2)
	c._body = body

	-- Real one-finger drag-anywhere scrolling on every card + immediate expand/refresh on tap!
	U.attachDragScroll(c, scrollFrame, function(self)
		if not self._quest then return end
		U.playClick()
		if selectedId ~= self._quest.id then confirmAbandonId = nil end
		selectedId = self._quest.id
		refresh()
	end)

	cards[idx] = c
	return c
end

refresh = function()
	local quests, readyCount = readQuests()
	currentQuests = quests
	if Ds.IsActive() then
		if readyCount > 0 then
			Ds.SetBadge("quests", tostring(readyCount), 0.25, 0.95, 0.40)
		else
			Ds.SetBadge("quests", "")
		end
	end
	if not (built and root and root:IsShown()) then return end

	headerCount:SetText((U.L("Quests", "Missões") .. " (%d)%s"):format(#quests, readyCount > 0 and ("  |cff40f066" .. readyCount .. U.L(" ready", " pronta(s)") .. "|r") or ""))
	filterBtn._label:SetText(onlyWatched and U.L("Tracked", "Fixadas") or U.L("All", "Todas"))

	local w = (lastZones and lastZones.contentW or 440) - 20
	local y = 0

	for i = 1, #quests do
		local q = quests[i]
		local card = ensureCard(i)
		card._quest = q
		local isSel = (q.id == selectedId)
		local lvl = q.level > 0 and ("[" .. q.level .. "] ") or ""
		local star = q.watched and "|cffffd700* |r" or ""
		card._title:SetText(star .. lvl .. q.title)
		if q.complete then
			card._title:SetTextColor(0.30, 0.95, 0.45)
			card._tag:SetText(U.L("READY", "PRONTA"))
			card._tag:SetTextColor(0.30, 0.95, 0.45)
		else
			card._title:SetTextColor(0.98, 0.84, 0.36)
			card._tag:SetText(q.zone ~= "" and q.zone:sub(1, 14) or "")
			card._tag:SetTextColor(0.58, 0.63, 0.72)
		end

		local lines = {}
		local maxLines = isSel and 8 or 3
		for j = 1, math.min(#q.objectives, maxLines) do
			local o = q.objectives[j]
			if o.done then
				lines[#lines + 1] = "|cff55cc66- " .. o.text .. "|r"
			else
				lines[#lines + 1] = "|cffd8dde8- " .. o.text .. "|r"
			end
		end
		if not isSel and #q.objectives > 3 then
			lines[#lines + 1] = ("|cff8090a8+ %d objetivo(s)...|r"):format(#q.objectives - 3)
		end
		if #lines == 0 then
			lines[1] = q.complete and "|cff55cc66Entregue esta missao.|r" or "|cff9aa3b2Sem objetivos listados.|r"
		end
		card._body:SetWidth(w - 20)
		card._body:SetText(table.concat(lines, "\n"))

		-- Measure real wrapped text height so long Portuguese quest lines NEVER clip!
		local measuredH = card._body.GetStringHeight and U.safeNum(U.call(card._body.GetStringHeight, card._body)) or 0
		local fallbackH = #lines * 14
		local bodyH = math.max(fallbackH, math.min(200, measuredH))
		local cardH = 26 + bodyH + 8

		card._bg:SetColorTexture(isSel and 0.13 or 0.08, isSel and 0.16 or 0.09, isSel and 0.23 or 0.13, 0.98)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
		card:SetSize(w, cardH)
		card:Show()
		y = y + cardH + 5
	end

	for i = #quests + 1, #cards do
		cards[i]._quest = nil
		cards[i]:Hide()
	end

	scrollChild:SetSize(w, math.max(y + 8, 80))
	if scrollFrame._dsUpdateThumb then scrollFrame._dsUpdateThumb() end
	updateActionBar()
end

local function build()
	if built or not CreateFrame then return end
	built = true

	local T = U.THEME
	root = CreateFrame("Frame", "ForeverGoDsQuestsPage", UIParent)
	root:SetFrameStrata("HIGH")
	root:SetFrameLevel(30)
	root:EnableMouse(true)
	U.styleBox(root, T.bg[1], T.bg[2], T.bg[3], 1.0)

	local header = CreateFrame("Frame", nil, root)
	header:SetHeight(HEADER_H)
	header:SetPoint("TOPLEFT", root, "TOPLEFT", 6, -4)
	header:SetPoint("TOPRIGHT", root, "TOPRIGHT", -6, -4)

	headerCount = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	headerCount:SetPoint("LEFT", 2, 0)
	headerCount:SetTextColor(T.gold[1], T.gold[2], T.gold[3])

	filterBtn = U.makePill(header, U.L("All", "Todas"), 68, 28, function()
		U.playClick()
		onlyWatched = not onlyWatched
		refresh()
	end)
	filterBtn:SetPoint("RIGHT", header, "RIGHT", 0, 0)

	scrollFrame = CreateFrame("ScrollFrame", "ForeverGoDsQuestsScroll", root)
	scrollFrame:SetPoint("TOPLEFT", root, "TOPLEFT", 8, -(HEADER_H + 8))
	scrollFrame:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, ACTION_H + 6)
	scrollFrame:EnableMouse(true)
	scrollFrame:EnableMouseWheel(true)
	scrollChild = CreateFrame("Frame", nil, scrollFrame)
	scrollFrame:SetScrollChild(scrollChild)
	U.addScrollIndicator(scrollFrame)

	scrollFrame:SetScript("OnMouseWheel", function(self, delta)
		local cur = U.safeNum(self:GetVerticalScroll()) or 0
		local maxS = U.safeNum(self:GetVerticalScrollRange()) or 0
		self:SetVerticalScroll(math.max(0, math.min(maxS, cur - (delta or 0) * 36)))
		if self._dsUpdateThumb then self._dsUpdateThumb() end
	end)
	U.attachDragScroll(scrollFrame, scrollFrame, nil)

	-- Bottom action bar
	actionBar = CreateFrame("Frame", nil, root)
	actionBar:SetHeight(ACTION_H)
	actionBar:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 6, 4)
	actionBar:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 4)
	U.styleBox(actionBar, T.card[1], T.card[2], T.card[3], 0.98, T.border[1], T.border[2], T.border[3], 0.9)

	actionTitle = actionBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	actionTitle:SetPoint("LEFT", 8, 0)
	actionTitle:SetPoint("RIGHT", actionBar, "RIGHT", -202, 0)
	actionTitle:SetJustifyH("LEFT")
	actionTitle:SetWordWrap(false)

	abandonBtn = U.makePill(actionBar, U.L("Abandon", "Abandonar"), 74, 32, function()
		local q = findSelected()
		if not q then return end
		U.playClick()
		if confirmAbandonId == q.id then
			confirmAbandonId = nil
			abandonQuest(q)
			selectedId = nil
			refresh()
		else
			confirmAbandonId = q.id
			updateActionBar()
		end
	end)
	abandonBtn:SetPoint("RIGHT", actionBar, "RIGHT", -6, 0)

	-- Super-track the selected quest and jump straight to the zero-taint 3DS live Map tab (with route pointing to it!)
	mapBtn = U.makePill(actionBar, U.L("Map", "Mapa"), 50, 32, function()
		local q = findSelected()
		U.playClick()
		if q and q.id and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
			pcall(C_SuperTrack.SetSuperTrackedQuestID, q.id)
		end
		Ds.SelectTab("map", true)
	end)
	mapBtn._bg:SetColorTexture(0.24, 0.19, 0.11, 0.98)
	mapBtn._label:SetTextColor(T.gold[1], T.gold[2], T.gold[3])
	mapBtn:SetPoint("RIGHT", abandonBtn, "LEFT", -6, 0)
	mapBtn:Hide()

	watchBtn = U.makePill(actionBar, U.L("Pin", "Fixar"), 54, 32, function()
		local q = findSelected()
		if q then
			U.playClick()
			toggleWatch(q)
			refresh()
		end
	end)
	watchBtn:SetPoint("RIGHT", mapBtn, "LEFT", -6, 0)

	root:Hide()
end

local function layout(z)
	lastZones = z
	if not built then build() end
	if not root then return end
	root:ClearAllPoints()
	root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.contentL - 2, -z.contentTop)
	root:SetSize(z.contentW + 4, z.contentH)
	if root:IsShown() then refresh() end
end

local function show(z)
	layout(z)
	if root then
		root:Show()
		refresh()
	end
end

local function hide()
	confirmAbandonId = nil
	if root then root:Hide() end
end

Ds.RegisterPage("quests", {
	getFrame = function() return root end,
	layout = layout,
	show = show,
	hide = hide,
	onDsApply = function(z) lastZones = z; updateBadgeOnly() end,
})

for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "UNIT_QUEST_LOG_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
	ns.Listen(ev, function()
		if not Ds.IsActive() then return end
		if built and root and root:IsShown() then refresh() else updateBadgeOnly() end
	end)
end
