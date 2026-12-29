local ns = ForeverGoUI
if not (ns and ns.app and ns.DsLayout and ns.DsUtil) then return end

-- Phase 2: Native Nintendo 3DS Live Walkable Map & Radar (DsMap.lua)
--
-- Two 100% walkable, jumpable (A button), combat-safe live map modes inside the 3DS bottom screen:
--   1. [Zona] (Full Zone Map via BattlefieldMapFrame):
--        - Authentic Blizzard-art round Quest pins (QuestTurnin '?' / QuestNormal '!' / circular gold badges),
--          soft blue quest-area halos, transparent native AreaPOI/NPC icons (no boxy squares!),
--          and a crisp glowing dotted path from your live position to the active quest!
--   2. [Radar] (Expanded Live Minimap Radar):
--        - Scales Blizzard's real Minimap cleanly into the 3DS bottom screen so ALL Questie/addon quest icons,
--          NPCs, vendors, trainers, mailboxes, herbs/ore, and route arrows appear natively at full 3DS size!
--   3. [Mapa-Mundi]: Opens Blizzard's full Azeroth WorldMapFrame on demand.

local Ds = ns.DsLayout
local U = ns.DsUtil

local FOOTER_H = 38
local MAX_PINS = 28
local ROUTE_DOTS = 14
local MASK = [[Interface\CharacterFrame\TempPortraitAlphaMask]]
local ICON_TURNIN = [[Interface\GossipFrame\ActiveQuestIcon]]
local ICON_QUEST = [[Interface\GossipFrame\AvailableQuestIcon]]
local ICON_RING = [[Interface\Minimap\MiniMap-TrackingBorder]]

local root, pinOverlay, radarBezel, footer, zoneText, modeBtn, zoomInBtn, zoomOutBtn, worldMapHolder, secureWorldMapBtn
local pinButtons = {}
local routeDots = {}
local selectedPinText = nil
local selectedPinUntil = 0
local mapMode = "zone" -- "zone" | "radar"
local lastZones = nil
local built = false
local savedMap = nil
local radarActive = false
local savedMinimap = nil
local hiddenChrome = {} -- { frame = frame, alpha = number, mouse = bool|nil }

local function hasAtlas(name)
	if not (name and C_Texture and C_Texture.GetAtlasInfo) then return false end
	return type(U.call(C_Texture.GetAtlasInfo, name)) == "table"
end

local function ensureBattlefieldMap()
	if _G.BattlefieldMapFrame then return _G.BattlefieldMapFrame end
	if BattlefieldMap_LoadUI then
		pcall(BattlefieldMap_LoadUI)
	elseif C_AddOns and C_AddOns.LoadAddOn then
		pcall(C_AddOns.LoadAddOn, "Blizzard_BattlefieldMap")
	elseif LoadAddOn then
		pcall(LoadAddOn, "Blizzard_BattlefieldMap")
	end
	return _G.BattlefieldMapFrame
end

local function playerMapPos()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil, nil, nil end
	local mapID = U.call(C_Map.GetBestMapForUnit, "player")
	if not mapID then return nil, nil, nil end
	local pos = U.call(C_Map.GetPlayerMapPosition, mapID, "player")
	if pos and pos.GetXY then
		local x, y = U.call(pos.GetXY, pos)
		return mapID, U.safeNum(x), U.safeNum(y)
	end
	return mapID, nil, nil
end

local function updateFooter(px, py)
	if not (zoneText and root and root:IsShown()) then return end
	local now = GetTime and GetTime() or 0
	if selectedPinText and now < selectedPinUntil then
		zoneText:SetText(selectedPinText)
		return
	end
	local zone = U.call(GetRealZoneText) or U.call(GetZoneText) or ""
	local sub = U.call(GetSubZoneText) or ""
	local label = (sub ~= "" and sub ~= zone) and (zone .. " - " .. sub) or zone
	if px and py and (px > 0 or py > 0) then
		label = ("%s (%.1f, %.1f)"):format(label, px * 100, py * 100)
	end
	zoneText:SetText(label)
end

local function setCircleColor(tex, r, g, b, a)
	if not tex then return end
	if tex._dsMask then
		tex:SetColorTexture(r, g, b, a)
	else
		tex:SetVertexColor(r, g, b, a)
	end
end

-- Apply a smooth circular alpha mask to a Texture using WoW's real MaskTexture API (Texture:SetMask does not exist!).
local function applyCircleMask(parent, tex)
	if not (parent and tex and parent.CreateMaskTexture and tex.AddMaskTexture) then return false end
	local ok = pcall(function()
		local mask = parent:CreateMaskTexture()
		mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(tex)
		tex:AddMaskTexture(mask)
		tex._dsMask = mask
	end)
	return ok
end

local function ensurePin(idx)
	if pinButtons[idx] then return pinButtons[idx] end
	local b = CreateFrame("Button", nil, pinOverlay)
	b:SetSize(22, 22)

	-- Soft translucent circular quest-zone halo (masked cleanly to a circle — zero boxy squares!)
	local halo = b:CreateTexture(nil, "BACKGROUND")
	halo:SetSize(38, 38)
	halo:SetPoint("CENTER", 0, 0)
	if applyCircleMask(b, halo) then
		halo:SetColorTexture(0.24, 0.56, 0.95, 0.24)
	else
		halo:SetTexture(MASK)
		halo:SetVertexColor(0.24, 0.56, 0.95, 0.24)
	end
	halo:Hide()
	b._halo = halo

	-- Circular badge backing (used only for super-tracked gold badge or fallback pin — always round!)
	local disc = b:CreateTexture(nil, "BORDER")
	disc:SetSize(18, 18)
	disc:SetPoint("CENTER", 0, 0)
	if applyCircleMask(b, disc) then
		disc:SetColorTexture(0.08, 0.09, 0.12, 0.88)
	else
		disc:SetTexture(MASK)
		disc:SetVertexColor(0.08, 0.09, 0.12, 0.88)
	end
	disc:Hide()
	b._disc = disc

	-- Crisp Blizzard native icon / atlas
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER", 0, 0)
	b._icon = icon

	local txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	txt:SetPoint("CENTER", 0, 0)
	b._txt = txt

	b:SetScript("OnClick", function(self)
		if self._label then
			U.playClick()
			selectedPinText = self._label
			selectedPinUntil = (GetTime and GetTime() or 0) + 4.5
			if zoneText then zoneText:SetText(self._label) end
		end
	end)

	b:Hide()
	pinButtons[idx] = b
	return b
end

local function ensureRouteDot(idx)
	if routeDots[idx] then return routeDots[idx] end
	local t = pinOverlay:CreateTexture(nil, "ARTWORK")
	t:SetSize(6, 6)
	if applyCircleMask(pinOverlay, t) then
		t:SetColorTexture(0.35, 0.88, 1.0, 0.86)
	else
		t:SetTexture(MASK)
		t:SetVertexColor(0.35, 0.88, 1.0, 0.86)
	end
	t:Hide()
	routeDots[idx] = t
	return t
end

-- Find the actual drawn map canvas rectangle inside BattlefieldMapFrame (in UIParent coordinates).
local function mapCanvasRect(bm)
	local target = (bm and bm.ScrollContainer and bm.ScrollContainer.Child) or (bm and bm.ScrollContainer) or bm
	if not (target and not U.isForbidden(target) and target.GetRect) then return nil end
	local ok, l, b, w, h = pcall(target.GetRect, target)
	l, b, w, h = U.safeNum(l), U.safeNum(b), U.safeNum(w), U.safeNum(h)
	if not (ok and l and b and w and h and w > 40 and h > 30) then return nil end
	local uiScale = U.safeNum(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
	if uiScale <= 0 then uiScale = 1 end
	local es = (U.safeNum(target.GetEffectiveScale and target:GetEffectiveScale()) or uiScale) / uiScale
	return l * es, b * es, w * es, h * es
end

local function refreshPinsAndRoute()
	if not (built and pinOverlay and root and root:IsShown()) then return end
	local mapID, px, py = playerMapPos()
	updateFooter(px, py)

	if mapMode == "radar" then
		pinOverlay:Hide()
		return
	end

	local bm = _G.BattlefieldMapFrame
	if not U.isShown(bm) then
		pinOverlay:Hide()
		return
	end
	local cl, cb, cw, ch = mapCanvasRect(bm)
	if not (cl and mapID) then
		pinOverlay:Hide()
		return
	end

	pinOverlay:ClearAllPoints()
	pinOverlay:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", cl, cb)
	pinOverlay:SetSize(cw, ch)
	pinOverlay:Show()

	local used = 0
	local superID = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and U.call(C_SuperTrack.GetSuperTrackedQuestID) or nil
	local targetX, targetY = nil, nil

	-- 1. Blizzard-art round Quest objective pins + soft blue quest-area halos
	if C_QuestLog and C_QuestLog.GetQuestsOnMap then
		local quests = U.call(C_QuestLog.GetQuestsOnMap, mapID)
		if type(quests) == "table" then
			for i = 1, #quests do
				if used >= MAX_PINS then break end
				local q = quests[i]
				local qx, qy = type(q) == "table" and U.safeNum(q.x), type(q) == "table" and U.safeNum(q.y)
				if qx and qy and qx >= 0 and qx <= 1 and qy >= 0 and qy <= 1 then
					used = used + 1
					local pin = ensurePin(used)
					local qid = q.questID
					local isSuper = (superID and qid == superID)
					local isComplete = qid and C_QuestLog.IsComplete and U.call(C_QuestLog.IsComplete, qid) == true
					local title = (qid and C_QuestLog.GetTitleForQuestID and U.safeStr(U.call(C_QuestLog.GetTitleForQuestID, qid))) or U.L("Quest", "Missão")

					if isSuper or not targetX then
						targetX, targetY = qx, qy
					end

					pin:ClearAllPoints()
					pin:SetPoint("CENTER", pinOverlay, "TOPLEFT", qx * cw, -qy * ch)
					pin:SetSize(24, 24)
					if isComplete then
						if pin._halo._dsMask then pin._halo:SetColorTexture(0.95, 0.80, 0.20, 0.24) else pin._halo:SetVertexColor(0.95, 0.80, 0.20, 0.24) end
						pin._halo:SetSize(28, 28)
						pin._halo:Show()
						pin._disc:Hide()
						if hasAtlas("QuestTurnin") and pin._icon.SetAtlas then
							pcall(pin._icon.SetAtlas, pin._icon, "QuestTurnin")
						else
							pin._icon:SetTexture(ICON_TURNIN)
						end
						pin._icon:SetSize(22, 22)
						pin._txt:SetText("")
					elseif isSuper then
						if pin._halo._dsMask then pin._halo:SetColorTexture(0.28, 0.64, 1.0, 0.26) else pin._halo:SetVertexColor(0.28, 0.64, 1.0, 0.26) end
						pin._halo:SetSize(44, 44)
						pin._halo:Show()
						if pin._disc._dsMask then pin._disc:SetColorTexture(0.94, 0.74, 0.14, 0.96) else pin._disc:SetVertexColor(0.94, 0.74, 0.14, 0.96) end
						pin._disc:SetSize(18, 18)
						pin._disc:Show()
						pin._icon:SetTexture(nil)
						pin._txt:SetText("!")
						pin._txt:SetTextColor(0.08, 0.05, 0.02)
					else
						if pin._halo._dsMask then pin._halo:SetColorTexture(0.24, 0.56, 0.95, 0.20) else pin._halo:SetVertexColor(0.24, 0.56, 0.95, 0.20) end
						pin._halo:SetSize(32, 32)
						pin._halo:Show()
						pin._disc:Hide()
						if hasAtlas("QuestNormal") and pin._icon.SetAtlas then
							pcall(pin._icon.SetAtlas, pin._icon, "QuestNormal")
							pin._icon:SetSize(18, 18)
							pin._txt:SetText("")
						else
							pin._icon:SetTexture(ICON_QUEST)
							pin._icon:SetSize(18, 18)
							pin._txt:SetText("")
						end
					end
					pin._label = ("%s (%.0f, %.0f)"):format(title, qx * 100, qy * 100)
					pin:Show()
				end
			end
		end
	end

	-- 2. User waypoint pin (if set) overrides route target
	if C_Map and C_Map.HasUserWaypoint and U.call(C_Map.HasUserWaypoint) == true and C_Map.GetUserWaypoint then
		local wp = U.call(C_Map.GetUserWaypoint)
		if type(wp) == "table" and wp.uiMapID == mapID and wp.position and wp.position.GetXY then
			local wx, wy = U.call(wp.position.GetXY, wp.position)
			wx, wy = U.safeNum(wx), U.safeNum(wy)
			if wx and wy and wx >= 0 and wx <= 1 and wy >= 0 and wy <= 1 then
				targetX, targetY = wx, wy
				if used < MAX_PINS then
					used = used + 1
					local pin = ensurePin(used)
					pin:ClearAllPoints()
					pin:SetPoint("CENTER", pinOverlay, "TOPLEFT", wx * cw, -wy * ch)
					pin:SetSize(22, 22)
					setCircleColor(pin._halo, 0.25, 0.85, 1.0, 0.25)
					pin._halo:SetSize(32, 32)
					pin._halo:Show()
					pin._disc:Hide()
					if hasAtlas("Waypoint-MapPin-Tracked") and pin._icon.SetAtlas then
						pcall(pin._icon.SetAtlas, pin._icon, "Waypoint-MapPin-Tracked")
						pin._icon:SetSize(20, 20)
						pin._txt:SetText("")
					else
						setCircleColor(pin._disc, 0.15, 0.65, 0.90, 0.95)
						pin._disc:SetSize(16, 16)
						pin._disc:Show()
						pin._icon:SetTexture(nil)
						pin._txt:SetText("*")
						pin._txt:SetTextColor(1, 1, 1)
					end
					pin._label = (U.L("Waypoint", "Marcador") .. " (%.1f, %.1f)"):format(wx * 100, wy * 100)
					pin:Show()
				end
			end
		end
	end

	-- 3. Area POIs / Flight Masters / Cities / Dungeons (pure native atlas, transparent background!)
	if C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap and C_AreaPoiInfo.GetAreaPOIInfo then
		local pois = U.call(C_AreaPoiInfo.GetAreaPOIForMap, mapID)
		if type(pois) == "table" then
			for i = 1, #pois do
				if used >= MAX_PINS then break end
				local info = U.call(C_AreaPoiInfo.GetAreaPOIInfo, mapID, pois[i])
				if type(info) == "table" and info.position and info.position.GetXY then
					local ax, ay = U.call(info.position.GetXY, info.position)
					ax, ay = U.safeNum(ax), U.safeNum(ay)
					if ax and ay and ax >= 0 and ax <= 1 and ay >= 0 and ay <= 1 then
						used = used + 1
						local pin = ensurePin(used)
						pin:ClearAllPoints()
						pin:SetPoint("CENTER", pinOverlay, "TOPLEFT", ax * cw, -ay * ch)
						pin:SetSize(20, 20)
						pin._halo:Hide()
						pin._disc:Hide()
						if info.atlasName and hasAtlas(info.atlasName) and pin._icon.SetAtlas then
							pcall(pin._icon.SetAtlas, pin._icon, info.atlasName)
							pin._icon:SetSize(18, 18)
							pin._txt:SetText("")
						else
							setCircleColor(pin._disc, 0.18, 0.28, 0.45, 0.88)
							pin._disc:SetSize(12, 12)
							pin._disc:Show()
							pin._icon:SetTexture(nil)
							pin._txt:SetText("")
						end
						local name = U.safeStr(info.name) or U.L("Point of Interest", "Ponto de Interesse")
						pin._label = ("%s (%.0f, %.0f)"):format(name, ax * 100, ay * 100)
						pin:Show()
					end
				end
			end
		end
	end

	for i = used + 1, #pinButtons do
		pinButtons[i]:Hide()
	end

	-- 4. Crisp circular dotted route from player (px, py) to active quest/waypoint (targetX, targetY)
	if px and py and targetX and targetY and (px > 0 or py > 0) then
		local dx, dy = targetX - px, targetY - py
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist > 0.02 then
			for i = 1, ROUTE_DOTS do
				local t = i / (ROUTE_DOTS + 1)
				local dot = ensureRouteDot(i)
				dot:ClearAllPoints()
				dot:SetPoint("CENTER", pinOverlay, "TOPLEFT", (px + dx * t) * cw, -(py + dy * t) * ch)
				dot:Show()
			end
		else
			for i = 1, #routeDots do routeDots[i]:Hide() end
		end
	else
		for i = 1, #routeDots do routeDots[i]:Hide() end
	end
end

local MINIMAP_CHROME_NAMES = {
	"MinimapBorderTop", "MinimapBorder", "MinimapCompassTexture", "MinimapBackdrop",
	"MinimapZoneTextButton", "MinimapToggleButton", "MiniMapTracking", "MiniMapTrackingFrame",
	"MiniMapTrackingButton", "GameTimeFrame", "TimeManagerClockButton",
	"MinimapZoomIn", "MinimapZoomOut", "MiniMapWorldMapButton", "MiniMapMailFrame",
	"MiniMapInstanceDifficulty", "GuildInstanceDifficulty",
	"ExpansionLandingPageMinimapButton", "AddonCompartmentFrame", "GarrisonLandingPageMinimapButton",
}

local function silenceChromeFrame(f, seen)
	if not f or seen[f] or U.isForbidden(f) then return end
	if f == _G.Minimap or f == _G.MinimapCluster then return end
	local mmc = _G.MinimapCluster
	if mmc and f == mmc.MinimapContainer then return end
	seen[f] = true
	local a = U.safeNum(f.GetAlpha and U.call(f.GetAlpha, f)) or 1
	local m = f.IsMouseEnabled and U.call(f.IsMouseEnabled, f) or nil
	hiddenChrome[#hiddenChrome + 1] = { frame = f, alpha = a, mouse = m }
	pcall(function()
		if f.SetAlpha then f:SetAlpha(0) end
		if f.EnableMouse then f:EnableMouse(false) end
	end)
end

local function hideMinimapChromeForRadar()
	if #hiddenChrome > 0 then return end
	local seen = {}
	for i = 1, #MINIMAP_CHROME_NAMES do
		silenceChromeFrame(_G[MINIMAP_CHROME_NAMES[i]], seen)
	end
	local mmc = _G.MinimapCluster
	if mmc and not U.isForbidden(mmc) then
		local fields = { "BorderTop", "ZoneTextButton", "Tracking", "IndicatorFrame", "InstanceDifficulty", "Header" }
		for i = 1, #fields do
			local ok, sub = pcall(function() return mmc[fields[i]] end)
			if ok and sub then silenceChromeFrame(sub, seen) end
		end
		if mmc.GetChildren then
			local ok, kids = pcall(function() return { mmc:GetChildren() } end)
			if ok and kids then
				for i = 1, #kids do silenceChromeFrame(kids[i], seen) end
			end
		end
	end
	local mm = _G.Minimap
	if mm and not U.isForbidden(mm) and mm.GetChildren then
		local ok, kids = pcall(function() return { mm:GetChildren() } end)
		if ok and kids then
			for i = 1, #kids do
				local ch = kids[i]
				local nm = U.safeName(ch)
				if nm:find("^LibDBIcon") or nm:find("Border") or nm:find("Compass") or nm:find("Backdrop")
					or nm:find("Tracking") or nm:find("Zoom") or nm:find("Clock") or nm:find("Time")
					or nm:find("Mail") or nm:find("Calendar") or nm:find("LandingPage") or nm:find("Addon") then
					silenceChromeFrame(ch, seen)
				end
			end
		end
	end
end

local function restoreMinimapChrome()
	for i = #hiddenChrome, 1, -1 do
		local e = hiddenChrome[i]
		local f = e.frame
		if f and not U.isForbidden(f) then
			pcall(function()
				if f.SetAlpha then f:SetAlpha(e.alpha or 1) end
				if e.mouse ~= nil and f.EnableMouse then f:EnableMouse(e.mouse) end
			end)
		end
		hiddenChrome[i] = nil
	end
end

local function nudgeMinimapZoom()
	local mm = _G.Minimap
	if not (mm and mm.GetZoom and mm.SetZoom) then return end
	pcall(function()
		local z = U.safeNum(mm:GetZoom()) or 0
		local maxZ = (mm.GetZoomLevels and U.safeNum(mm:GetZoomLevels()) or 6) - 1
		if maxZ < 1 then maxZ = 5 end
		local alt = (z > 0) and (z - 1) or math.min(maxZ, z + 1)
		mm:SetZoom(alt)
		mm:SetZoom(z)
	end)
end

local function restoreRadarMinimap()
	if not radarActive then return end
	radarActive = false
	if radarBezel then radarBezel:Hide() end
	restoreMinimapChrome()

	local mm = _G.Minimap
	if mm and U.canTouch(mm) and savedMinimap then
		pcall(function()
			if mm.SetMaskTexture then mm:SetMaskTexture(MASK) end
			U.raw(mm, "SetScale", savedMinimap.scale or 1)
			if savedMinimap.w and savedMinimap.h then
				U.raw(mm, "SetSize", savedMinimap.w, savedMinimap.h)
			end
			U.raw(mm, "ClearAllPoints")
			for i = 1, #savedMinimap.points do
				local pt = savedMinimap.points[i]
				U.raw(mm, "SetPoint", pt[1], pt[2], pt[3], pt[4], pt[5])
			end
		end)
		nudgeMinimapZoom()
		savedMinimap = nil
	end

	local mmc = _G.MinimapCluster
	if mmc and U.canTouch(mmc) and lastZones then
		-- Return MinimapCluster cleanly to its compact top-right spot in the top 3D screen.
		local mmH = U.safeNum(mmc.GetHeight and mmc:GetHeight()) or 200
		if mmH < 60 then mmH = 200 end
		local s = math.max(0.55, math.min((lastZones.topH * 0.40) / mmH, 0.76))
		pcall(function()
			U.raw(mmc, "SetScale", s)
			U.raw(mmc, "ClearAllPoints")
			U.raw(mmc, "SetPoint", "TOPRIGHT", UIParent, "TOPRIGHT", -4 / s, -4 / s)
		end)
	end
end

local function showRadarMinimap(z)
	local mmc = _G.MinimapCluster
	local mm = _G.Minimap
	if not (mmc and mm and U.canTouch(mmc) and U.canTouch(mm)) then return false end
	U.capture(mmc)

	if not savedMinimap then
		local pts = {}
		local nPts = U.safeNum(mm.GetNumPoints and U.call(mm.GetNumPoints, mm)) or 0
		for i = 1, math.max(1, nPts) do
			local ok, p, rel, rp, x, y = pcall(mm.GetPoint, mm, i)
			if ok and p then
				pts[#pts + 1] = { p, rel, rp, U.safeNum(x) or 0, U.safeNum(y) or 0 }
			end
		end
		savedMinimap = {
			w = U.safeNum(mm.GetWidth and mm:GetWidth()) or 140,
			h = U.safeNum(mm.GetHeight and mm:GetHeight()) or 140,
			scale = U.safeNum(mm.GetScale and mm:GetScale()) or 1,
			points = pts,
		}
	end

	hideMinimapChromeForRadar()

	-- Sleek borderless square live tactical radar (SexyMap / 3DS RPG style) with native Questie/NPC pins!
	local availW = math.max(140, z.contentW - 12)
	local availH = math.max(140, z.contentH - FOOTER_H - 12)
	local side = math.floor(math.min(availW, availH))
	local cx = z.contentL + z.contentW * 0.5
	local cy = z.contentBot + FOOTER_H + 6 + availH * 0.5

	pcall(function()
		U.raw(mmc, "SetScale", 1)
		if mmc.SetAlpha then mmc:SetAlpha(1) end
		mmc:Show()
		if mm.SetMaskTexture then mm:SetMaskTexture([[Interface\BUTTONS\WHITE8X8]]) end
		U.raw(mm, "SetScale", 1)
		U.raw(mm, "SetSize", side, side)
		U.raw(mm, "ClearAllPoints")
		U.raw(mm, "SetPoint", "CENTER", UIParent, "BOTTOMLEFT", cx, cy)
		if mm.SetAlpha then mm:SetAlpha(1) end
		mm:Show()
	end)
	nudgeMinimapZoom()

	if radarBezel then
		radarBezel:ClearAllPoints()
		radarBezel:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
		radarBezel:SetSize(side + 4, side + 4)
		radarBezel:Show()
	end

	radarActive = true
	return true
end

local function fitZoneMap(z)
	local bm = ensureBattlefieldMap()
	if not (bm and U.canTouch(bm)) then return false end
	if not savedMap then
		U.capture(bm)
		savedMap = true
	end
	local targetW = math.max(120, z.contentW - 8)
	local targetH = math.max(90, z.contentH - FOOTER_H - 10)
	local natW = U.safeNum(bm.GetWidth and bm:GetWidth()) or 225
	local natH = U.safeNum(bm.GetHeight and bm:GetHeight()) or 150
	if natW < 50 then natW = 225 end
	if natH < 40 then natH = 150 end

	local fitS = math.max(0.50, math.min(targetW / natW, targetH / natH, 2.40))
	local cx = z.contentL + z.contentW * 0.5
	local cy = z.contentBot + FOOTER_H + 4 + targetH * 0.5

	pcall(function()
		bm:Show()
		U.raw(bm, "SetScale", fitS)
		U.raw(bm, "ClearAllPoints")
		U.raw(bm, "SetPoint", "CENTER", UIParent, "BOTTOMLEFT", cx / fitS, cy / fitS)
		if bm.SetAlpha then bm:SetAlpha(1) end
		if bm.BorderFrame then
			if bm.BorderFrame.SetAlpha then bm.BorderFrame:SetAlpha(0.75) end
			-- Hide Blizzard's redundant red [X] close button while embedded in our 3DS Mapa tab
			-- so tapping it never hides the map terrain under our quest pins!
			local cb = bm.BorderFrame.CloseButton or _G.BattlefieldMapCloseButton
			if cb and not U.isForbidden(cb) then
				if cb.SetAlpha then cb:SetAlpha(0) end
				if cb.EnableMouse then cb:EnableMouse(false) end
			end
		end
	end)
	return true
end

local function hideZoneMap()
	local bm = _G.BattlefieldMapFrame
	if bm and U.canTouch(bm) and bm.Hide then
		pcall(bm.Hide, bm)
	end
	if pinOverlay then pinOverlay:Hide() end
end

local function applyActiveMapMode(z)
	if not z then return end
	local isRadar = (mapMode == "radar")
	if modeBtn then modeBtn._label:SetText(isRadar and U.L("Zone", "Zona") or "Radar") end
	if zoomInBtn then zoomInBtn:SetShown(isRadar) end
	if zoomOutBtn then zoomOutBtn:SetShown(isRadar) end
	if zoneText then
		zoneText:ClearAllPoints()
		zoneText:SetPoint("LEFT", 8, 0)
		zoneText:SetPoint("RIGHT", footer, "RIGHT", isRadar and -226 or -158, 0)
	end
	if isRadar then
		hideZoneMap()
		showRadarMinimap(z)
	else
		restoreRadarMinimap()
		fitZoneMap(z)
	end
	pcall(refreshPinsAndRoute)
end

local function syncSecureWorldMapBtn()
	if InCombatLockdown and InCombatLockdown() then return end
	if not secureWorldMapBtn then return end
	local shown = built and root and root:IsShown() and worldMapHolder and worldMapHolder:IsShown()
	if shown then
		U.bindSecureClick(secureWorldMapBtn, { "WorldMapMicroButton", "MiniMapWorldMapButton", "ForeverGoDsSecureWorldMap" })
		pcall(function()
			secureWorldMapBtn:ClearAllPoints()
			secureWorldMapBtn:SetAllPoints(worldMapHolder)
			secureWorldMapBtn:Show()
		end)
	else
		pcall(secureWorldMapBtn.Hide, secureWorldMapBtn)
	end
end

local function build()
	if built or not CreateFrame then return end
	built = true

	-- Transparent container (pure OLED black void behind it!) so BACKGROUND/LOW MinimapCluster & BattlefieldMapFrame
	-- are NEVER covered by our own background!
	root = CreateFrame("Frame", "ForeverGoDsMapPage", UIParent)
	root:SetFrameStrata("BACKGROUND")
	root:SetFrameLevel(1)

	pinOverlay = CreateFrame("Frame", "ForeverGoDsMapPins", UIParent)
	pinOverlay:SetFrameStrata("HIGH")
	pinOverlay:SetFrameLevel(28)
	pinOverlay:Hide()

	-- Sleek border-only tactical bezel + subtle N/S/L/O compass ticks around the square Live Radar
	radarBezel = CreateFrame("Frame", "ForeverGoDsRadarBezel", UIParent)
	radarBezel:SetFrameStrata("HIGH")
	radarBezel:SetFrameLevel(26)
	local edges = {
		{ "TOPLEFT", "TOPRIGHT", 0, 1 },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1 },
		{ "TOPLEFT", "BOTTOMLEFT", 1, 0 },
		{ "TOPRIGHT", "BOTTOMRIGHT", 1, 0 },
	}
	for i = 1, #edges do
		local e = edges[i]
		local line = radarBezel:CreateTexture(nil, "OVERLAY")
		line:SetColorTexture(0.45, 0.36, 0.24, 0.90)
		line:SetPoint(e[1], 0, 0)
		line:SetPoint(e[2], 0, 0)
		if e[3] > 0 then line:SetWidth(e[3]) end
		if e[4] > 0 then line:SetHeight(e[4]) end
	end
	local compass = {
		{ "N", "TOP", 0, -4, 0.98, 0.83, 0.34 },
		{ "S", "BOTTOM", 0, 4, 0.74, 0.68, 0.58 },
		{ U.L("W", "O"), "LEFT", 5, 0, 0.74, 0.68, 0.58 },
		{ U.L("E", "L"), "RIGHT", -5, 0, 0.74, 0.68, 0.58 },
	}
	for i = 1, #compass do
		local c = compass[i]
		local fs = radarBezel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint(c[2], c[3], c[4])
		fs:SetText(c[1])
		fs:SetTextColor(c[5], c[6], c[7], 0.85)
	end
	radarBezel:Hide()

	local T = U.THEME
	footer = CreateFrame("Frame", nil, root)
	footer:SetFrameStrata("HIGH")
	footer:SetFrameLevel(32)
	footer:SetHeight(FOOTER_H)
	footer:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 6, 4)
	footer:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 4)
	U.styleBox(footer, T.bar[1], T.bar[2], T.bar[3], 0.99, T.border[1], T.border[2], T.border[3], 0.92)

	zoneText = footer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	zoneText:SetPoint("LEFT", 8, 0)
	zoneText:SetPoint("RIGHT", footer, "RIGHT", -158, 0)
	zoneText:SetJustifyH("LEFT")
	zoneText:SetWordWrap(false)
	zoneText:SetTextColor(T.gold[1], T.gold[2], T.gold[3])

	worldMapHolder = CreateFrame("Frame", nil, footer)
	worldMapHolder:SetSize(74, 30)
	worldMapHolder:SetPoint("RIGHT", footer, "RIGHT", -5, 0)

	-- 1-tap toggle between [Radar] (sleek square live Minimap with ALL Questie/NPC icons!) and [Zona] (full zone map + pins)
	modeBtn = U.makePill(footer, "Radar", 64, 30, function()
		if InCombatLockdown and InCombatLockdown() then return end
		U.playClick()
		mapMode = (mapMode == "zone") and "radar" or "zone"
		if lastZones then applyActiveMapMode(lastZones) end
	end)
	modeBtn._bg:SetColorTexture(0.18, 0.28, 0.16, 0.98)
	modeBtn:SetPoint("RIGHT", worldMapHolder, "LEFT", -6, 0)

	zoomInBtn = U.makePill(footer, "+", 30, 30, function()
		U.playClick()
		if Minimap_ZoomIn then pcall(Minimap_ZoomIn) elseif _G.Minimap and _G.Minimap.GetZoom and _G.Minimap.SetZoom then
			local z0 = U.safeNum(_G.Minimap:GetZoom()) or 0
			pcall(_G.Minimap.SetZoom, _G.Minimap, math.min(5, z0 + 1))
		end
	end)
	zoomInBtn:SetPoint("RIGHT", modeBtn, "LEFT", -6, 0)
	zoomInBtn:Hide()

	zoomOutBtn = U.makePill(footer, "-", 30, 30, function()
		U.playClick()
		if Minimap_ZoomOut then pcall(Minimap_ZoomOut) elseif _G.Minimap and _G.Minimap.GetZoom and _G.Minimap.SetZoom then
			local z0 = U.safeNum(_G.Minimap:GetZoom()) or 0
			pcall(_G.Minimap.SetZoom, _G.Minimap, math.max(0, z0 - 1))
		end
	end)
	zoomOutBtn:SetPoint("RIGHT", zoomInBtn, "LEFT", -4, 0)
	zoomOutBtn:Hide()

	if not (InCombatLockdown and InCombatLockdown()) then
		secureWorldMapBtn = CreateFrame("Button", "ForeverGoDsWorldMapBtn", UIParent, "SecureActionButtonTemplate")
		secureWorldMapBtn:SetFrameStrata("HIGH")
		secureWorldMapBtn:SetFrameLevel(42)
		U.armSecureButton(secureWorldMapBtn)
		U.styleBox(secureWorldMapBtn, 0.24, 0.19, 0.11, 0.98, T.border[1], T.border[2], T.border[3], 0.85)
		local hl = secureWorldMapBtn:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1.0, 0.88, 0.48, 0.14)
		local fs = secureWorldMapBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 0)
		fs:SetText(U.L("World", "Mundi"))
		fs:SetTextColor(T.gold[1], T.gold[2], T.gold[3])
		secureWorldMapBtn:SetScript("PostClick", function() U.playClick() end)
		secureWorldMapBtn:Hide()
	end

	local acc = 0
	root:SetScript("OnUpdate", function(_, dt)
		acc = acc + (dt or 0)
		if acc < 0.45 then return end
		acc = 0
		pcall(refreshPinsAndRoute)
	end)

	root:Hide()
end

local function layout(z)
	lastZones = z
	if not built then build() end
	if not root then return end
	root:ClearAllPoints()
	root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.contentL - 2, -z.contentTop)
	root:SetSize(z.contentW + 4, z.contentH)
	if root:IsShown() then applyActiveMapMode(z) end
	syncSecureWorldMapBtn()
end

local function show(z)
	layout(z)
	if root then
		root:Show()
		applyActiveMapMode(z)
		syncSecureWorldMapBtn()
	end
end

local function hide()
	hideZoneMap()
	restoreRadarMinimap()
	if root then root:Hide() end
	syncSecureWorldMapBtn()
end

local function restore()
	hideZoneMap()
	restoreRadarMinimap()
	local bm = _G.BattlefieldMapFrame
	if bm then
		local cb = (bm.BorderFrame and bm.BorderFrame.CloseButton) or _G.BattlefieldMapCloseButton
		if cb and not U.isForbidden(cb) then
			pcall(function()
				if cb.SetAlpha then cb:SetAlpha(1) end
				if cb.EnableMouse then cb:EnableMouse(true) end
			end)
		end
		U.restoreFrame(bm)
	end
	savedMap = nil
end

Ds.RegisterPage("map", {
	getFrame = function() return root end,
	isRadar = function() return radarActive end,
	coverMode = "clear",
	layout = layout,
	show = show,
	hide = hide,
	restore = restore,
	onDsApply = function(z) lastZones = z end,
})

ns.Listen("PLAYER_REGEN_DISABLED", function()
	if secureWorldMapBtn then pcall(secureWorldMapBtn.Hide, secureWorldMapBtn) end
end)

ns.Listen("PLAYER_REGEN_ENABLED", function()
	if Ds.IsActive() then syncSecureWorldMapBtn() end
end)
