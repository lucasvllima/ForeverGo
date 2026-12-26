local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- Spellwheel "1·5·7": a context button bottom-right, an inner arc of 5 and an outer arc of 7 slot-free action buttons
-- (Slotless.lua: secure attributes from our own entries, ActionButtonTemplate's art and effects), 4 looping quarter pages.
-- Each page shows one stored set (ns.char.wheelSets, see Wheel actions); the page snippet copies its attributes onto the 12
-- buttons, in combat too.
-- Pattern: ConsolePort's Pager (state driver pushes, restricted snippet replicates ActionBarController_UpdateAll),
-- FCT Touch.lua's header + secure buttons. Everything that changes in combat is a state driver or a restricted snippet:
-- page (dots, flick), fold, main button macro.

-- Slot look (ns.Slot) --------------------------------------------------------------------------------------------------
-- One look for every round button of the addon: Blizzard's gamepad crossbar circle slot (Blizzard_GamepadActionBars
-- ActionBarButton.lua SetShapeToCircle / castingAnimData, ActionBarStyles.lua PUSHED offsets; FCT SlotView.lua). Drop shadow
-- out 4, icon under CircleMask inset 3, the bronze frame over it, selected art out 4, hover art, swipe 0,0,0,0.64 on the
-- portrait mask, a press shows the pressed frame and moves the slot 1 down and 2 smaller (half of Blizzard's 2 and 4, by request). Here because this file loads first.
-- Textures only: they hang off one empty "box" texture, so a press re-points one region, which a protected button allows in
-- combat. Atlases are checked once with C_Texture.GetAtlasInfo; a client without them keeps the old ring look.
-- Action buttons also get the crossbar's round interrupt, AOE reticle and pet autocast art and its range dot (the template's
-- HotKey, which Blizzard already drives with ActionButton_UpdateRangeIndicator), never GamepadActionBarButtonTemplate itself:
-- its OnLoad and key-down click are tainted from an addon.
local SLOT_ART = {
	normal = "gamepad-actionbar-circleslot-border-normal", pushed = "gamepad-actionbar-circleslot-border-pressed",
	hover = "gamepad-actionbar-circleslot-border-hover", selected = "gamepad-actionbar-circleslot-border-selected",
	equipped = "gamepad-actionbar-circleslot-iconframe-border", shadow = "gamepad-actionbar-circleslot-dropshadow", mask = "CircleMask",
}
local SLOT_CAST = {
	glow = "gamepad-actionbar-circleslot-casting", channelGlow = "gamepad-actionbar-circleslot-channel",
	fill = "gamepad-hud-actionbar-cast-fill", channelFill = "gamepad-hud-actionbar-channel-fill",
	done = "gamepad-hud-actionbar-casting-complete-glow", channelDone = "gamepad-hud-actionbar-channel-complete-glow",
	endMask = "gamepad-actionbar-circleslot-castend-mask",
}
local MASK_FILE, CLAMP = [[Interface\CharacterFrame\TempPortraitAlphaMask]], "CLAMPTOBLACKADDITIVE"
-- Native offsets for the 30-unit collapsed circle slot (CIRCULAR_BUTTON_COLLAPSED_SIZE); ours scale with the slot's size, except
-- the CircleMask and the cooldowns: GamepadActionBarButtonTemplate anchors them 3 units in at every size (24 of 30 collapsed, 32 of
-- 38 expanded), so the icon reaches the frame's inner edge on a big slot too.
local SLOT_UNITS, MASK_INSET, SHADOW_OUT, SELECTED_OUT, PRESS_DY, PRESS_DS, SWIPE_ALPHA = 30, 3, 4, 4, 1, 2, 0.64
local OLD_RING, OLD_RING_OUT = "talents-node-circle-yellow", 1
-- SetShapeToCircle / OnLoad art. Each group is used only when all its atlases exist; otherwise the template's art stays.
local SLOT_FX = {
	interrupt = { base = "gamepad-actionbar-circleslot-interrupt", mask = "gamepad-actionbar-circleslot-interrupt-mask", glow = "gamepad-actionbar-interrupt-overlayglow" },
	reticle = { base = "gamepad-actionbar-circleslot-aoetarget", mask = "gamepad-actionbar-circleslot-aoetarget-mask", glow = "gamepad-actionbar-targeting-overlayglow" },
	autocast = { corners = "gamepad-actionbar-circleslot-petautocastcorners", mask = "gamepad-actionbar-circleslot-petautocast-mask", shine = "gamepad-actionbar-petautocast-ants" },
}
-- SetShapeToSquare / SetSquareCastingTextures: the same regions with the square crossbar art, for square buttons on the grid.
local SQUARE_ART = {
	normal = "gamepad-actionbar-squareslot-border-normal", pushed = "gamepad-actionbar-squareslot-border-pressed",
	hover = "gamepad-actionbar-squareslot-border-hover", selected = "gamepad-actionbar-squareslot-border-selected",
	equipped = "UI-HUD-ActionBar-IconFrame-Border", shadow = "gamepad-actionbar-squareslot-dropshadow", mask = "SquareMask",
}
local SQUARE_CAST = setmetatable({
	glow = "gamepad-actionbar-squareslot-casting", channelGlow = "gamepad-actionbar-squareslot-channel", endMask = "gamepad-actionbar-squareslot-castend-mask",
}, { __index = SLOT_CAST })
local SQUARE_FX = {
	interrupt = { base = "gamepad-actionbar-squareslot-interrupt", mask = "gamepad-actionbar-squareslot-interrupt_mask", glow = SLOT_FX.interrupt.glow },
	reticle = { base = "gamepad-actionbar-squareslot-aoetarget", mask = "gamepad-actionbar-squareslot-aoetarget-mask", glow = SLOT_FX.reticle.glow },
	autocast = { corners = "gamepad-actionbar-squareslot-petautocastcorners", mask = "gamepad-actionbar-squareslot-petautocast-mask", shine = SLOT_FX.autocast.shine },
}
local SQUARE_FILL_MASK, PLAIN = "UI-HUD-ActionBar-IconFrame-Mask", [[Interface\Buttons\WHITE8X8]]
-- ApplyGamepadInterruptAnchorPoints (circle 3 / 3), ApplyGamepadAOETargetAnchorPoints (7 / 5), SetShapeToCircle corners 3,
-- UpdateAutoCastAnchors collapsed 2: fixed units at every size, as native.
-- Square: interrupt 1 / 4, corners 4.
local INTERRUPT_IN, INTERRUPT_MASK_OUT, RETICLE_GLOW_OUT, RETICLE_MASK_OUT, AUTOCAST_IN, AUTOCAST_MASK_OUT = 3, 3, 7, 5, 3, 2
-- MainActionBarFrame's attack Flash: centred, scale 1.5 on the circle mask, ATTACK_BUTTON_FLASH_TIME on and off.
local FLASH_ATLAS, FLASH_OUT, FLASH_TIME = "UI-HUD-ActionBar-IconFrame-Flash", -7.5, 0.4
-- The RangeIndicator: 32 x 10 natively, centre +10, +10 of the 30-unit slot; drawn 1.5x (board phone40).
local DOT_W, DOT_H, DOT_XY, DOT_SCALE = 48, 15, 10, 1.5
local skinned, fxOk, squareOk = {}, {}, {}

local Slot = {}
ns.Slot = Slot

local function atlasOk(name)
	if not (C_Texture and C_Texture.GetAtlasInfo) then return false end

	local ok, info = pcall(C_Texture.GetAtlasInfo, name)
	return ok and type(info) == "table"
end

local function allAtlases(list)
	for _, atlas in pairs(list) do
		if not atlasOk(atlas) then return false end
	end

	return true
end

Slot.Atlas = atlasOk

local native, castNative, squareNative
function Slot.Native()
	if native == nil then
		native, castNative = allAtlases(SLOT_ART), allAtlases(SLOT_CAST)
		for key, list in pairs(SLOT_FX) do fxOk[key] = native and allAtlases(list) end
		squareNative = native and allAtlases(SQUARE_ART)
		for key, list in pairs(SQUARE_FX) do squareOk[key] = squareNative and allAtlases(list) end
	end

	return native
end

local function secret(...)
	if not issecretvalue then return false end

	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then return true end
	end

	return false
end
Slot.Secret = secret

-- A cooldown from values that may be secret in combat (spell, item, action, pet, form APIs): an addon may not compare or test
-- them, and SetCooldown refuses secrets from addon code. A secret answer leaves the swipe as it was (spells and actions use
-- duration objects instead, Slotless.lua); plain ones keep CooldownFrame_Set's rule: enabled, a positive duration, else cleared.
function Slot.SetCooldown(cd, start, duration, enable)
	if not cd or secret(start, duration, enable) then return end
	if enable ~= false and enable ~= 0 and start and duration and duration > 0 then return cd:SetCooldown(start, duration) end

	cd:Clear()
end

local function outset(region, to, d)
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", to, "TOPLEFT", -d, d)
	region:SetPoint("BOTTOMRIGHT", to, "BOTTOMRIGHT", d, -d)
end

local function inset(region, box, d)
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", box, "TOPLEFT", d, -d)
	region:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -d, d)
end
Slot.Inset = inset

-- Regions laid out against the box (or the icon) at a native offset; Slot.Size re-lays them for the slot's size.
local function hang(s, region, to, units, fixed) s.hung[#s.hung + 1] = { region = region, to = to, units = units, fixed = fixed } end

-- owner: our own frame. icon: its icon texture (nil creates one). The black masked backdrop is shown (the reserved-slot look)
-- until Slot.Empty says otherwise.
function Slot.Skin(owner, icon)
	local had = rawget(owner, "fwtSlot")
	if had then return had end

	local s = { owner = owner, d = 0, down = false, inset = 0, hung = {} }
	owner.fwtSlot = s
	local box = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
	box:SetPoint("CENTER", owner, "CENTER", 0, 0)
	s.box = box
	s.icon = icon or owner:CreateTexture(nil, "ARTWORK")
	s.mask = owner:CreateMaskTexture()
	s.shadow = owner:CreateTexture(nil, "BACKGROUND", nil, -7)
	s.backdrop = owner:CreateTexture(nil, "BACKGROUND", nil, -6)
	s.backdrop:SetColorTexture(0, 0, 0, 1)
	s.border = owner:CreateTexture(nil, "OVERLAY", nil, 0)
	s.selected = owner:CreateTexture(nil, "OVERLAY", nil, 3)
	s.selected:Hide()
	s.hover = owner:CreateTexture(nil, "HIGHLIGHT")
	if Slot.Native() then
		s.mask:SetAtlas(SLOT_ART.mask, false, nil, nil, CLAMP, CLAMP)
		s.shadow:SetAtlas(SLOT_ART.shadow)
		s.border:SetAtlas(SLOT_ART.normal)
		s.selected:SetAtlas(SLOT_ART.selected)
		s.hover:SetAtlas(SLOT_ART.hover)
		s.hover:SetBlendMode("ADD")
		hang(s, s.mask, box, MASK_INSET, true)
		hang(s, s.shadow, box, -SHADOW_OUT)
		hang(s, s.selected, box, -SELECTED_OUT)
	else
		s.mask:SetTexture(MASK_FILE, CLAMP, CLAMP)
		s.shadow:Hide()
		s.border:SetAtlas(OLD_RING)
		s.selected:SetAtlas("talents-node-circle-red")
		s.hover:Hide()
		hang(s, s.mask, box, 0)
		hang(s, s.border, box, -OLD_RING_OUT)
		hang(s, s.selected, box, -OLD_RING_OUT)
	end
	if Slot.Native() then inset(s.border, box, 0) end
	inset(s.hover, box, 0)
	inset(s.icon, box, 0)
	s.icon:AddMaskTexture(s.mask)
	s.backdrop:SetAllPoints(box)
	s.backdrop:AddMaskTexture(s.mask)
	-- The finger's touch-down moves the cursor here (OnEnter) but the button down waits for release or the slop: press then.
	owner:HookScript("OnEnter", function() Slot.Press(owner, true) end)
	owner:HookScript("OnLeave", function() Slot.Press(owner, false) end)
	owner:HookScript("OnMouseDown", function() Slot.Press(owner, true) end)
	owner:HookScript("OnMouseUp", function() Slot.Press(owner, false) end)
	owner:HookScript("OnHide", function() Slot.Press(owner, false) end)
	-- The tap is the click, not the touch-down: a swipe that pages the wheel or scrolls a list also lands on a slot, but it
	-- never goes down and up on the same button. A face with no mouse of its own (Jump's mirror) never clicks.
	-- Owners add their own PostClick with HookScript: a later SetScript would drop this one.
	if owner.HasScript and owner:HasScript("PostClick") then owner:HookScript("PostClick", function() if ns.HapticTap then ns.HapticTap() end end) end

	return s
end

-- The frame: normal or pressed. Without the square art a square button has none.
local function frameArt(s)
	if not Slot.Native() or s.square and not squareNative then return end

	local art = s.square and SQUARE_ART or SLOT_ART
	s.border:SetAtlas(s.down and art.pushed or art.normal)
end

-- The box only: everything else hangs off it, so a press (in combat too) re-points one texture.
local function place(s)
	local u = s.d / SLOT_UNITS
	local d = s.down and s.d - PRESS_DS * u or s.d
	s.box:SetSize(d, d)
	s.box:SetPoint("CENTER", s.owner, "CENTER", 0, s.down and -PRESS_DY * u or 0)
end

-- d: slot size in UIParent units, out of combat. iconInset: a share of d keeping a small glyph off the frame (the mic, the cog),
-- or a negative share drawing it past the mask (the Back disc, SpecialActionIcon out 6 of 30). iconDy: a share of d moving the
-- glyph up (negative: down), for art whose drawing is off its box's centre.
function Slot.Size(owner, d, iconInset, iconDy)
	local s = rawget(owner, "fwtSlot")
	if not s then return end

	s.d, s.inset, s.dy = d, iconInset or s.inset, iconDy or s.dy or 0
	local u = d / SLOT_UNITS
	for _, h in ipairs(s.hung) do inset(h.region, h.to, h.fixed and h.units or h.units * u) end
	local i, dy = d * s.inset, d * s.dy
	s.icon:ClearAllPoints()
	s.icon:SetPoint("TOPLEFT", s.box, "TOPLEFT", i, -i + dy)
	s.icon:SetPoint("BOTTOMRIGHT", s.box, "BOTTOMRIGHT", -i, i + dy)
	place(s)
	local dot, interrupt, alert = s.dot, rawget(owner, "InterruptDisplay"), rawget(owner, "SpellActivationAlert")
	if dot then
		dot:ClearAllPoints()
		dot:SetPoint("CENTER", s.box, "CENTER", DOT_XY * u, DOT_XY * u)
	end
	-- UpdateInterruptHighlightAnimAnchors: the glow starts a slot above and sweeps down 2.5 slots.
	if s.interrupt and interrupt then
		interrupt.Highlight.HighlightTexture:SetPoint("CENTER", 0, d)
		interrupt.Highlight.AnimIn.Translation:SetOffset(0, -2.5 * d)
	end
	if alert then alert:SetSize(d * 1.4, d * 1.4) end
end

function Slot.Press(owner, down)
	local s = rawget(owner, "fwtSlot")
	if not s or s.down == down then return end

	s.down = down
	place(s)
	frameArt(s)
end

function Slot.Selected(owner, on)
	local s = rawget(owner, "fwtSlot")
	if s then s.selected:SetShown(not not on) end
end

function Slot.Empty(owner, empty)
	local s = rawget(owner, "fwtSlot")
	if s then s.backdrop:SetShown(not not empty) end
end

-- The blinking red attack flash (texture and animation only, so in combat too); no flash atlas: the selected frame instead.
function Slot.Flash(owner, on)
	local s = rawget(owner, "fwtSlot")
	if not s then return end
	if not atlasOk(FLASH_ATLAS) then return Slot.Selected(owner, on) end

	local flash = s.flash
	if not flash then
		flash = owner:CreateTexture(nil, "ARTWORK", nil, 7)
		flash:SetAtlas(FLASH_ATLAS)
		flash:AddMaskTexture(s.mask)
		hang(s, flash, s.box, FLASH_OUT)
		inset(flash, s.box, FLASH_OUT * s.d / SLOT_UNITS)
		local blink = flash:CreateAnimationGroup()
		blink:SetLooping("REPEAT")
		for order, alpha in ipairs({ 1, 0 }) do
			local step = blink:CreateAnimation("Alpha")
			step:SetOrder(order)
			step:SetDuration(FLASH_TIME)
			step:SetFromAlpha(alpha)
			step:SetToAlpha(alpha)
		end
		flash:Hide()
		s.flash, s.blink = flash, blink
	end
	flash:SetShown(not not on)
	if not on then return s.blink:Stop() end
	if not s.blink:IsPlaying() then s.blink:Play() end
end

-- ActionButtonTemplate's cooldowns: swipe on the portrait mask at 0.64 (others keep their colour), inset 3 from the icon.
-- bling: the charge cooldown keeps the template's bling; the XML turns it off on the main and loss-of-control ones.
function Slot.Cooldown(owner, cooldown, units, swipe, bling)
	local s = rawget(owner, "fwtSlot")
	if not (s and cooldown) then return end

	hang(s, cooldown, s.icon, units, true)
	s.swipes = s.swipes or {}
	s.swipes[cooldown] = swipe and 0 or 0.17
	if cooldown.SetSwipeTexture then cooldown:SetSwipeTexture(MASK_FILE) end
	if swipe and cooldown.SetSwipeColor then cooldown:SetSwipeColor(0, 0, 0, SWIPE_ALPHA) end
	if cooldown.SetDrawBling then cooldown:SetDrawBling(not not bling) end
end

-- castingAnimData, circle: collapsed (30) glow and fill -6, fill mask -6, end mask +2; expanded (38) -8, -8, -6, +3. Other
-- sizes follow the line through both. Square: collapsed (32) -4, -4, +10, +11; expanded (40) -6, -6, +10, +17, and a larger one
-- keeps the expanded one's shares.
function Slot.CastOffsets(w, square)
	if square then
		local t = (w - 32) / 8
		local glow = math.max(-4 - 2 * t, -0.15 * w)
		return glow, glow, 10, math.min(11 + 6 * t, 0.425 * w)
	end

	local t = (w - 30) / 8

	return -6 - 2 * t, -6 - 2 * t, -6, 2 + t
end

local function castTextures(button, channel, square)
	local anim, art = button.SpellCastAnimFrame, square and SQUARE_CAST or SLOT_CAST
	local fill, burst = anim.Fill, anim.EndBurst
	fill.FillMask:SetAtlas(square and SQUARE_FILL_MASK or SLOT_ART.mask)
	burst.EndMask:SetAtlas(art.endMask)
	fill.InnerGlowTexture:SetAtlas(channel and art.channelGlow or art.glow, true)
	fill.CastFill:SetAtlas(channel and art.channelFill or art.fill)
	burst.GlowRing:SetAtlas(channel and art.channelDone or art.done)
end

-- GamepadActionBarButtonMixin:SetCircleCastingTextures or SetSquareCastingTextures (a plain call: it reads SpellCastAnimFrame only) +
-- UpdateCastingAnimSizeAndPositioning on our own button's cast frame, after SetupAnimAtlases put the square art back.
local function castArt(button, channel)
	local s, mixin = rawget(button, "fwtSlot"), GamepadActionBarButtonMixin
	local set = mixin and (s.square and mixin.SetSquareCastingTextures or not s.square and mixin.SetCircleCastingTextures)
	if not (set and pcall(set, button, channel)) then castTextures(button, channel, s.square) end
	local anim = button.SpellCastAnimFrame
	local fill, burst = anim.Fill, anim.EndBurst
	local w = button:GetWidth()
	local glow, cast, mask, done = Slot.CastOffsets(w, s.square)
	local from = channel and w or -w
	fill.InnerGlowTexture:SetPoint("CENTER", button)
	fill.InnerGlowTexture:SetSize(w + glow, w + glow)
	fill.CastFill:ClearAllPoints()
	fill.CastFill:SetPoint("CENTER", button, from, 0)
	fill.CastingAnim.CastFillTranslation:SetOffset(-from, 0)
	fill.CastFill:SetSize(w + cast, w + cast)
	fill.FillMask:SetPoint("CENTER", button)
	fill.FillMask:SetSize(w + mask, w + mask)
	burst.EndMask:SetPoint("CENTER", button)
	burst.EndMask:SetSize(w + done, w + done)
end

-- SetShapeToCircle or SetShapeToSquare + ApplyGamepadInterruptAnchorPoints: the interrupt flash.
local function interruptArt(s, display)
	local fx = (s.square and SQUARE_FX or SLOT_FX).interrupt
	local base, highlight = display.Base, display.Highlight
	base.Base:SetAtlas(fx.base)
	highlight.Mask:SetAtlas(fx.mask)
	highlight.HighlightTexture:SetAtlas(fx.glow)
	base.Base:ClearAllPoints()
	base.Base:SetAllPoints(base)
	inset(base, display, s.square and 1 or INTERRUPT_IN)
	highlight:ClearAllPoints()
	highlight:SetAllPoints(display)
	outset(highlight.Mask, highlight, s.square and 4 or INTERRUPT_MASK_OUT)
	s.interrupt = true
end

-- SetShapeToCircle or SetShapeToSquare + ApplyGamepadAOETargetAnchorPoints (a plain call: it reads TargetReticleAnimFrame only).
local function reticleArt(button, reticle)
	local fx = (rawget(button, "fwtSlot").square and SQUARE_FX or SLOT_FX).reticle
	reticle.Base:SetAtlas(fx.base)
	reticle.Mask:SetAtlas(fx.mask)
	reticle.Highlight:SetAtlas(fx.glow)
	local mixin = GamepadActionBarButtonMixin
	if mixin and mixin.ApplyGamepadAOETargetAnchorPoints and pcall(mixin.ApplyGamepadAOETargetAnchorPoints, button) then return end

	reticle:ClearAllPoints()
	reticle:SetAllPoints(button)
	reticle.Base:ClearAllPoints()
	reticle.Base:SetAllPoints(reticle)
	outset(reticle.Highlight, reticle, RETICLE_GLOW_OUT)
	outset(reticle.Mask, reticle, RETICLE_MASK_OUT)
end

-- The shape's corners, UpdateAutoCastAnchors (collapsed), OnLoad's radial ants.
local function autocastArt(overlay, square)
	local fx = (square and SQUARE_FX or SLOT_FX).autocast
	overlay.Corners:SetAtlas(fx.corners)
	inset(overlay.Corners, overlay, square and 4 or AUTOCAST_IN)
	overlay.Mask:SetAtlas(fx.mask)
	outset(overlay.Mask, overlay, AUTOCAST_MASK_OUT)
	overlay.Shine:SetAtlas(fx.shine)
	overlay.Shine:ClearAllPoints()
	overlay.Shine:SetAllPoints(overlay)
end

-- An ActionBarButtonTemplate / PetActionButtonTemplate button of ours: Blizzard's square art off, the slot look on its own
-- regions, the template's checked / equipped / spell highlight / flash / interrupt / reticle / autocast regions given the
-- circle art, the HotKey as the range dot. Proc alerts stay the template's own (ActionButtonSpellAlertManager), as on the
-- crossbar. Macro names show, as native; the square new-action mark stays off.
function Slot.SkinAction(button)
	for _, key in ipairs({ "NormalTexture", "PushedTexture", "HighlightTexture", "SlotArt", "SlotBackground", "NewActionTexture" }) do
		local region = button[key]
		if region then region:SetAlpha(0) end
	end
	local overlay = button.TextOverlayContainer
	local hotkey, count = button.HotKey or (overlay and overlay.HotKey), button.Count or (overlay and overlay.Count)
	local icon = button.icon
	if button.IconMask then icon:RemoveMaskTexture(button.IconMask) end
	icon:SetTexCoord(0, 1, 0, 1)
	local s = Slot.Skin(button, icon)
	s.action = true
	if hotkey then
		hotkey:SetSize(DOT_W, DOT_H)
		hotkey:SetJustifyH("CENTER")
		local font, size, flags = hotkey:GetFont()
		if font and size then hotkey:SetFont(font, size * DOT_SCALE, flags) end
		s.dot = hotkey
	end
	if count then
		count:ClearAllPoints()
		count:SetPoint("BOTTOMRIGHT", s.box, "BOTTOMRIGHT", -5, 5)
		count:SetJustifyH("RIGHT")
	end
	local checked = button.CheckedTexture
	if Slot.Native() then
		if button.Border then
			button.Border:SetAtlas(SLOT_ART.equipped)
			inset(button.Border, s.box, 0)
		end
		if checked then
			checked:SetAtlas(SLOT_ART.selected)
			hang(s, checked, s.box, -SELECTED_OUT)
		end
		if button.SpellHighlightTexture then
			button.SpellHighlightTexture:SetAtlas(SLOT_ART.hover)
			inset(button.SpellHighlightTexture, s.box, 0)
		end
	end
	if button.Flash then
		button.Flash:AddMaskTexture(s.mask)
		inset(button.Flash, s.box, 0)
	end
	Slot.Cooldown(button, button.cooldown, MASK_INSET, true)
	Slot.Cooldown(button, button.lossOfControlCooldown, MASK_INSET, false)
	Slot.Cooldown(button, button.chargeCooldown, MASK_INSET - 1, false, true)
	if button.CooldownFlash then button.CooldownFlash:SetAlpha(0) end
	if fxOk.interrupt and button.InterruptDisplay then interruptArt(s, button.InterruptDisplay) end
	if fxOk.reticle and button.TargetReticleAnimFrame then reticleArt(button, button.TargetReticleAnimFrame) end
	if fxOk.autocast and button.AutoCastOverlay then autocastArt(button.AutoCastOverlay) end
	local cast = button.SpellCastAnimFrame
	if Slot.Native() and castNative and cast and cast.SetupAnimAtlases then
		hooksecurefunc(cast, "SetupAnimAtlases", function(_, channel) pcall(castArt, button, channel) end)
	end
	skinned[#skinned + 1] = button

	return s
end

-- Square or round, out of combat. A button that never was square is not touched. Its place, press and cooldown stay as they are.
function Slot.Shape(owner, square)
	local s = rawget(owner, "fwtSlot")
	square = square and true or nil
	if not s or s.square == square then return end

	s.square = square
	local art = square and SQUARE_ART or SLOT_ART
	s.border:SetShown(not square or squareNative)
	frameArt(s)
	if squareNative then
		s.mask:SetAtlas(art.mask, false, nil, nil, CLAMP, CLAMP)
		s.shadow:SetAtlas(art.shadow)
		s.selected:SetAtlas(art.selected)
		s.hover:SetAtlas(art.hover)
	elseif native and not square then
		s.mask:SetAtlas(art.mask, false, nil, nil, CLAMP, CLAMP)
	else
		s.mask:SetTexture(square and PLAIN or MASK_FILE, CLAMP, CLAMP)
	end
	for cooldown, red in pairs(s.swipes or {}) do
		if cooldown.SetSwipeTexture then cooldown:SetSwipeTexture(square and PLAIN or MASK_FILE, red, 0, 0, SWIPE_ALPHA) end
	end
	if not (s.action and squareNative) then return end

	if owner.Border then owner.Border:SetAtlas(art.equipped) end
	if owner.CheckedTexture then owner.CheckedTexture:SetAtlas(art.selected) end
	if owner.SpellHighlightTexture then owner.SpellHighlightTexture:SetAtlas(art.hover) end
	if fxOk.interrupt and squareOk.interrupt and owner.InterruptDisplay then interruptArt(s, owner.InterruptDisplay) end
	if fxOk.reticle and squareOk.reticle and owner.TargetReticleAnimFrame then reticleArt(owner, owner.TargetReticleAnimFrame) end
	if fxOk.autocast and squareOk.autocast and owner.AutoCastOverlay then autocastArt(owner.AutoCastOverlay, square) end
end

-- GamepadActionBarMixin:OnEvent: a new soft enemy can make a spell usable.
ns.Listen("PLAYER_SOFT_ENEMY_CHANGED", function()
	for _, button in ipairs(skinned) do
		if button.UpdateUsable then pcall(button.UpdateUsable, button) end
	end
end)

-- LH-SLOT (dp). Slot k of n sits at start + sector * (k - 0.5) / n degrees, screen angles: 180 = left, 270 = up.
-- Lasthavens Spellwheel, measured from its 832x384 dp HUD: main centre 91 dp from the right edge, 105 dp from the bottom.
-- Outer: 7 slots on r 125 from 173 to 281 degrees. Inner: 5 slots on r 73, spread so its first slot shares the outer first
-- slot's horizontal line and its last slot the outer last slot's vertical line (73 sin = 125 sin 173, 73 cos = 125 cos 281).
-- The geometry is per character (ns.char.wheel, see Wheel.Geo); these are its defaults, so a character without one keeps this wheel.
local MAIN_X, MAIN_Y, OUTER_R, INNER_R = 91, 105, 125, 73
-- 32 dp target buttons. Clear (the pad's circle: stop, clear) on r 59 at 45 degrees. Enemy up-right and Friend down-left are
-- dp offsets from the main centre (x right, y down). Friend sits about 12 dp (edge to edge) from its nearest slot, Charge. Enemy
-- was 5 dp from its slot; it moved 7 dp down-right (the same ray would cross the 16 dp right inset) to about the same gap,
-- still >= 4 dp from main and Clear (wheel_spec checks the two gaps agree within 0.5 dp).
local TARGET = { r = 59, size = 32, clear = 45, enemy = { 55, -38 }, friend = { -47, 52 } }
-- 32 dp slots, 2 dp over the 30 dp Lasthavens slot. Gaps are edge to edge: main to inner row, inner row to outer row.
local DEFAULTS = {
	mainSize = 64, innerSlot = 32, outerSlot = 32, linkSlots = true, innerN = 5, outerN = 7, arcStart = 164, arcSpan = 126, pages = 4, scale = 1,
	innerGap = INNER_R - 64 / 2 - 32 / 2, rowGap = OUTER_R - INNER_R - 32,
}
-- { min, max, step } per stepper; a step of 1 keeps the value whole (dp sizes and counts). scale is the wheel element's place
-- scale (Edit Mode's range).
local LIMITS = {
	mainSize = { 48, 80, 1 }, innerSlot = { 26, 44, 1 }, outerSlot = { 26, 44, 1 }, innerN = { 3, 5, 1 }, outerN = { 0, 7, 1 },
	innerGap = { 4, 40, 1 }, rowGap = { 4, 40, 1 }, arcStart = { 140, 200, 2 }, arcSpan = { 90, 150, 2 }, pages = { 1, 4, 1 },
	scale = { 0.6, 1.4, 0.05 },
}
local MIN_GAP, MAX_PAGES, INNER_SLOTS, SLOTS, BAR_SIZE = 4, 4, 5, 12, 12
-- Sets 1-10: main bar pages 1-6 and the stance / form bonus pages 7-10, numbered as their old action bar pages.
local OWN_SETS = 10

local function clamp1(v) return math.max(-1, math.min(1, v)) end

-- The inner row spreads so its first slot shares the outer first slot's horizontal line and its last slot the outer last slot's
-- vertical line (73 sin = 125 sin 173, 73 cos = 125 cos 281). The outer ends are those of a nominal 7-slot row, so the inner row
-- does not move with the outer count (0 would leave it no ends).
local function innerArc(innerR, outerR, start, sector, n)
	local first = 180 - math.deg(math.asin(clamp1(outerR * math.sin(math.rad(start + sector / 14)) / innerR)))
	local last = 360 - math.deg(math.acos(clamp1(outerR * math.cos(math.rad(start + sector * 13 / 14)) / innerR)))
	local step = (last - first) / (n - 1)

	return first - step / 2, n * step
end

-- A validated flat config (Wheel.Validate) -> the GEO Wheel.Layout reads.
local function build(cfg)
	local main, innerSlot = cfg.mainSize, cfg.innerSlot
	local outerSlot = cfg.linkSlots and innerSlot or cfg.outerSlot
	local innerR = main / 2 + cfg.innerGap + innerSlot / 2
	local outerR = innerR + (innerSlot + outerSlot) / 2 + cfg.rowGap
	local start, sector = innerArc(innerR, outerR, cfg.arcStart, cfg.arcSpan, cfg.innerN)

	return {
		main = main, slot = innerSlot, insetX = MAIN_X, insetY = MAIN_Y,
		inner = { r = innerR, n = cfg.innerN, slot = innerSlot, start = start, sector = sector },
		outer = { r = outerR, n = cfg.outerN, slot = outerSlot, start = cfg.arcStart, sector = cfg.arcSpan },
		start = 176, sector = 96,                          -- page dots, tucked up-left of the main button
		pages = cfg.pages, dot = 6, dotOn = 8, dotHit = 18, dotR = main / 2 + 13,
		turn = 0.10, turnDeg = 14,                         -- page turn duration and angle
		target = TARGET,
	}
end

local GEO = build(DEFAULTS)
-- Quarter page -> action bar page: 1 = main bar (paged by Blizzard's rules), 2 = bottom-left, 3 = bottom-right, 4 = right.
local PAGE_BARS = { [2] = 6, [3] = 5, [4] = 3 }
-- No hostile target: attack the soft enemy (native's "TargetUnit(softenemy); AttackTarget()" row, as a macro: /startattack on
-- a unit targets it); without one, /targetenemy as before. An unknown @softenemy reads as noexists, so the old tap stays.
local SOFT_ATTACK = "/targetenemy [@softenemy,noexists]\n/startattack [@softenemy,harm,nodead]"
local CTX_MACRO = { none = SOFT_ATTACK, harm = "/startattack", help = SOFT_ATTACK }
local CTX_DRIVER = "[@target,noexists] none; [@target,harm] harm; help"
-- Values only need to differ: each change runs the page snippet, which asks the restricted API for the real page. The
-- plain [bonusbar] answers no on this client (FCT Face.lua), the numbered ones work.
local MAIN_DRIVER = "[vehicleui] 1; [possessbar] 2; [overridebar] 3; [shapeshift] 4; [bar:2] 5; [bar:3] 6; [bar:4] 7; [bar:5] 8; [bar:6] 9; "
	.. "[bonusbar:1] 10; [bonusbar:2] 11; [bonusbar:3] 12; [bonusbar:4] 13; [bonusbar:5] 14; 15"

local TARGET_INSET = 0.1
-- Page dots: one Blizzard item quality colour per page (ITEM_QUALITY_COLORS Artifact gold, Rare blue, Uncommon green, Epic
-- purple). Small (GEO dot 6 dp) and dimmed with a dark 1 dp edge; the current page 8 dp, full, in a 1 dp gold ring with the
-- slot's hover glow. The dot button keeps its 18 dp hit box. Empty slots draw at EMPTY_ALPHA.
local DOT_COLORS = { { 0.90, 0.80, 0.50 }, { 0, 0.44, 0.87 }, { 0.12, 1, 0 }, { 0.64, 0.21, 0.93 } }
local DOT_OFF_ALPHA, EMPTY_ALPHA, DOT_EDGE, DOT_GLOW = 0.55, 0.5, 1, 2
local DOT_GOLD, DOT_DARK = { 1, 0.82, 0 }, { 0, 0, 0 }
-- Background shadow (wheelShadow): Blizzard's shop token bloom (shop-toast-token-glow, 1000x1000, a smooth bell with no plateau
-- or ring: 89% at the centre, half at 41% of the radius, 0 at the edge) tinted black, centred on the main button. The talent
-- shadow it replaces had a flat top whose knee read as a circle. SHADOW_EDGE: the outer row's outer edge sits at this fraction of
-- the shadow's radius, so the whole cluster is under the dark half and the rest is falloff (~2.3x upscale at 3.75 px/dp).
local SHADOW_ATLAS, SHADOW_ALPHA, SHADOW_EDGE = "shop-toast-token-glow", 0.65, 0.45
-- The Back slot's red exit disc (UpdateBackIcons, SpecialActionIcon out 6 of 30); the soft-target crosshairs (SetShoulderIcons) sit on the same round slot.
local TARGET_ART = { enemy = "gamepad-targeting-hostile", friend = "gamepad-targeting-friendly" }
local BACK_ATLAS, BACK_OUT = "128-redbutton-exit", -6 / 30

local Wheel = { DOT_COLORS = DOT_COLORS, EMPTY_ALPHA = EMPTY_ALPHA, GEO = GEO, LIMITS = LIMITS, DEFAULTS = DEFAULTS, PAGE_BARS = PAGE_BARS, CTX_MACRO = CTX_MACRO, CTX_DRIVER = CTX_DRIVER, MAIN_DRIVER = MAIN_DRIVER }
ns.Wheel = Wheel

-- Positions in units from the header's bottom-left (a square box), for a dp -> units function.
-- Slot k of the inner row is button k, slot k of the outer row button 5 + k; buttons past a row's count hide.
function Wheel.Layout(geo, dp)
	local box = dp(math.max(geo.insetX, geo.insetY) + geo.outer.r + math.max(geo.inner.slot or geo.slot, geo.outer.slot or geo.slot) / 2)
	local cx, cy = box - dp(geo.insetX), dp(geo.insetY)
	local function at(r, degrees) return cx + r * math.cos(math.rad(degrees)), cy - r * math.sin(math.rad(degrees)) end
	local out = { box = box, main = { x = cx, y = cy, size = dp(geo.main) }, slots = {}, dots = {} }
	for _, arc in ipairs({ "inner", "outer" }) do
		local ring = geo[arc]
		local r, n, size, first = dp(ring.r), ring.n, dp(ring.slot or geo.slot), arc == "inner" and 0 or INNER_SLOTS
		for k = 1, n do
			local deg = (ring.start or geo.start) + (ring.sector or geo.sector) * (k - 0.5) / n
			local x, y = at(r, deg)
			out.slots[#out.slots + 1] = { arc = arc, i = first + k, x = x, y = y, size = size, deg = deg, r = r }
		end
	end
	for p = 1, geo.pages do
		local x, y = at(dp(geo.dotR), geo.start + geo.sector * (p - 0.5) / geo.pages)
		out.dots[p] = { x = x, y = y, size = dp(geo.dot), on = dp(geo.dotOn or geo.dot), hit = dp(geo.dotHit) }
	end

	local t = geo.target
	if t then
		for _, kind in ipairs({ "enemy", "friend", "clear" }) do
			local spot = t[kind]
			local x, y
			if type(spot) == "table" then x, y = cx + dp(spot[1]), cy - dp(spot[2]) else x, y = at(dp(t.r), spot) end
			out[kind] = { x = x, y = y, size = dp(t.size) }
		end
	end

	return out
end

-- Gap guard: every two discs (main, shown slots, the target buttons at their default spots, the page dots while there are
-- pages to turn) at least MIN_GAP dp apart edge to edge. The targets among themselves and the dots among themselves are fixed.
local GAP_NAMES = { main = "Main button", inner = "Inner row", outer = "Outer row", target = "Target buttons", dot = "Page dots" }
local FIXED_PAIRS = { target = true, dot = true }

local function gapProblem(geo)
	local spec = Wheel.Layout(geo, function(v) return v end)
	local discs = { { x = spec.main.x, y = spec.main.y, size = spec.main.size, kind = "main" } }
	for _, s in ipairs(spec.slots) do discs[#discs + 1] = { x = s.x, y = s.y, size = s.size, kind = s.arc } end
	for _, kind in ipairs({ "enemy", "friend", "clear" }) do discs[#discs + 1] = { x = spec[kind].x, y = spec[kind].y, size = spec[kind].size, kind = "target" } end
	if geo.pages > 1 then
		for _, d in ipairs(spec.dots) do discs[#discs + 1] = { x = d.x, y = d.y, size = d.size, kind = "dot" } end
	end
	for i, a in ipairs(discs) do
		for j = i + 1, #discs do
			local b = discs[j]
			local gap = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) - (a.size + b.size) / 2
			if gap < MIN_GAP - 1e-6 and not (a.kind == b.kind and FIXED_PAIRS[a.kind]) then
				local who = a.kind == b.kind and GAP_NAMES[a.kind] or GAP_NAMES[a.kind] .. " and " .. GAP_NAMES[b.kind]:lower()
				return gap < 0 and ("%s overlap"):format(who) or ("%s too close: %.1f dp apart, %d needed"):format(who, gap, MIN_GAP)
			end
		end
	end
end

-- Any (partial) flat config -> the full config with every key in its LIMITS range (missing = default; counts whole), whether it
-- passes the gap guard, and why not. linkSlots: the outer row takes the inner row's size.
function Wheel.Validate(cfg)
	cfg = cfg or {}
	local geo = { linkSlots = cfg.linkSlots ~= false }
	for key, limit in pairs(LIMITS) do
		local v = math.max(limit[1], math.min(limit[2], tonumber(cfg[key]) or DEFAULTS[key]))
		geo[key] = limit[3] == 1 and math.floor(v + 0.5) or v
	end
	if geo.linkSlots then geo.outerSlot = geo.innerSlot end
	local why = gapProblem(build(geo))

	return geo, not why, why
end

local function savedGeo()
	local cfg = {}
	for key, v in pairs(ns.char and type(ns.char.wheel) == "table" and ns.char.wheel or {}) do cfg[key] = v end
	cfg.scale = (ns.Place and ns.Place("wheel") or {}).scale

	return cfg
end

-- The character's flat config, for the hub's steppers.
function Wheel.GetGeo() return (Wheel.Validate(savedGeo())) end

-- The live GEO. A saved config that fails the gap guard (edited by hand) falls back to the defaults.
function Wheel.Geo()
	local cfg, ok = Wheel.Validate(savedGeo())

	return build(ok and cfg or DEFAULTS)
end

-- key:JUMP: 42 dp, centred under the lower end of both arcs (centre 189.5 / 43 dp from the bottom-right corner).
-- Returns dp from BOTTOMRIGHT: x is the right edge, y the bottom edge. TouchLayoutStore mirrors x, y.
local JUMP_DP, JUMP_X, JUMP_Y = 42, 168.5, 22

-- dp from the main centre (x right, y up) to the middle of both rows' first slots (the outer one at its nominal 7-slot end).
local function lowEnd(geo)
	local i, o = geo.inner, geo.outer
	local a, b = math.rad(i.start + i.sector / (2 * i.n)), math.rad(o.start + o.sector / 14)

	return (i.r * math.cos(a) + o.r * math.cos(b)) / 2, -(i.r * math.sin(a) + o.r * math.sin(b)) / 2
end

local LOW_X, LOW_Y = lowEnd(GEO)

-- Moves with the lower end of the arcs; the default wheel gives TouchLayoutStore's spot.
function Wheel.Jump(geo)
	local x, y = lowEnd(geo or Wheel.GEO)

	return { x = JUMP_X - (x - LOW_X), y = JUMP_Y + (y - LOW_Y), size = JUMP_DP }
end

-- dp from the right edge to the outermost left edge of any slot: the chat ends left of it.
function Wheel.Reach(geo)
	local spec = Wheel.Layout(geo, function(v) return v end)
	local reach = 0
	for _, s in ipairs(spec.slots) do reach = math.max(reach, spec.box - s.x + s.size / 2) end

	return reach
end

-- Visibility drivers for the inner and outer arcs: each one can hide while nothing is targeted.
local NO_TARGET_HIDE = "[@target,exists] show; hide"
Wheel.NO_TARGET_HIDE = NO_TARGET_HIDE

function Wheel.Drivers(hideInner, hideOuter, force)
	if force then return "show", "show" end

	return hideInner and NO_TARGET_HIDE or "show", hideOuter and NO_TARGET_HIDE or "show"
end

function Wheel.Context(attacking) return attacking and "attack" or "target" end

-- _onstate-page / _onstate-main (self = header; also run by Wheel.Show): which set page p shows, by Blizzard's main bar rules for
-- page 1 (a stance or form has its own set), a fixed one otherwise. Sets 1-10 are ours: the stored attributes
-- ("s<set>-<i>-<key>", Wheel.SetEntry) go onto the buttons. A vehicle, override, temporary shapeshift or possess bar is the
-- game's own: the buttons use its slots (type "action"), read only. "ap" then "own" are set last, for the insecure display.
local fixed = {}
for page, bar in pairs(PAGE_BARS) do fixed[#fixed + 1] = ("if page == %d then ap = %d end"):format(page, bar) end
-- The grid (GridButtons.lua) asks the same for its pages.
Wheel.SET_SNIPPET = [[
local ap, own = nil, true
if page == 1 then
	if HasVehicleActionBar() then ap, own = GetVehicleBarIndex(), false
	elseif HasOverrideActionBar() then ap, own = GetOverrideBarIndex(), false
	elseif HasTempShapeshiftActionBar() then ap, own = GetTempShapeshiftBarIndex(), false
	elseif HasBonusActionBar() and GetActionBarPage() == 1 then ap = GetBonusBarIndex()
	else ap = GetActionBarPage() end
end
]] .. table.concat(fixed, "\n")
Wheel.PAGE_SNIPPET = [[
local page = tonumber(self:GetAttribute("state-page")) or 1
]] .. Wheel.SET_SNIPPET .. ([[

if ap > %d then own = false end
for i = 1, %d do
	local b, key = self:GetFrameRef("b" .. i), "s" .. ap .. "-" .. i .. "-"
	if own then
		b:SetAttribute("action", nil)
		b:SetAttribute("type", self:GetAttribute(key .. "type"))
		b:SetAttribute("spell", self:GetAttribute(key .. "spell"))
		b:SetAttribute("item", self:GetAttribute(key .. "item"))
		b:SetAttribute("macro", self:GetAttribute(key .. "macro"))
	else
		b:SetAttribute("spell", nil)
		b:SetAttribute("item", nil)
		b:SetAttribute("macro", nil)
		b:SetAttribute("type", "action")
		b:SetAttribute("action", (ap - 1) * %d + i)
	end
end
self:SetAttribute("ap", ap)
self:SetAttribute("own", own and 1 or 0)
]]):format(OWN_SETS, SLOTS, BAR_SIZE)

-- _onclick on a page dot (self = dot, its ID = its page).
Wheel.DOT_SNIPPET = [[self:GetFrameRef("wheel"):SetAttribute("state-page", self:GetID())]]

-- Keep the press and drag in the same slot's secure environment. OnEnter can be stale on a repeat touch or fire on
-- a neighbouring slot before OnDragStart. The slot centre sets the radial direction even for an off-centre press.
-- along = cross(slot - centre, move): > 0 is a counter-clockwise move on screen (from the top of the arc toward its left end).
-- The page follows the finger: page dots run 1 (left) to 4 (top), so a counter-clockwise swipe pulls the next page in from
-- the top and a clockwise one the previous page from the left. With hold-to-move off, an outward drag on a filled slot lifts
-- it: nothing goes on the cursor, "lift" gets the button's number and the drag is ours (Spellbook.lua Book.LiftTick). Inward
-- does nothing. Unlocked bars, Edit Mode ("flick" 0) or the pickup modifier leave the drag alone. With lockButtons on ("lock" 1)
-- a radial drag does nothing and unlocked bars no longer pick up; the pickup modifier still does. The page count is the header's
-- "pages" attribute (set out of combat by the layout); one page turns nothing.
Wheel.PRESS_SNIPPET = [[
-- Android sends a right click for a stationary hold, then a left down at the same point when movement starts.
if button == "RightButton" then
	armed = true
	return
end
if button == "LeftButton" then
	held, armed = armed, nil
	pressX, pressY = self:GetFrameRef("wheel"):GetFrameRef("travel"):GetMousePosition()
end
]]
Wheel.DISARM_SNIPPET = [[armed = nil]]
Wheel.DRAG_SNIPPET = [[
if IsModifiedClick("PICKUPACTION") then return end
local wheel = self:GetFrameRef("wheel")
local lock = wheel:GetAttribute("lock") == 1
local requireHold = wheel:GetAttribute("holdMove") == 1
if wheel:GetAttribute("flick") ~= 1 and not lock and not requireHold then return end
local x, y = wheel:GetFrameRef("travel"):GetMousePosition()
local sx, sy, wasHeld = pressX, pressY, held
pressX, pressY, held = nil, nil, nil
if not (x and sx) or (x == sx and y == sy) then return false end
local ax, ay = self:GetAttribute("axisX"), self:GetAttribute("axisY")
local mx, my = x - sx, y - sy
local along, across = ax * my - ay * mx, ax * mx + ay * my
local n = tonumber(wheel:GetAttribute("pages")) or 1
-- With multiple pages, favour a turn unless the radial component dominates by 1.6x (within 32 degrees of radial).
if requireHold and wasHeld or abs(along) * (n > 1 and 1.6 or 1) <= abs(across) then
	local kind = self:GetAttribute("type")
	if lock or PlayerInCombat() or not kind or kind == "action" then return false end
	if requireHold and not wasHeld or not requireHold and across <= 0 then return false end
	wheel:SetAttribute("lift", self:GetAttribute("fgindex"))
	return false
end
if n < 2 then return false end
local page = tonumber(wheel:GetAttribute("state-page")) or 1
wheel:SetAttribute("state-page", along > 0 and page % n + 1 or (page + n - 2) % n + 1)
return false
]]

local ctx = { [[local main = self:GetFrameRef("main")]] }
for state, text in pairs(CTX_MACRO) do ctx[#ctx + 1] = ("if newstate == %q then main:SetAttribute(\"macrotext\", %q) end"):format(state, text) end
Wheel.CTX_SNIPPET = table.concat(ctx, "\n")

-- Frames, created at load (never in combat).
local header = CreateFrame("Frame", "ForeverywhereTouchWheel", ns.Secure, "SecureHandlerStateTemplate")
local inner = CreateFrame("Frame", nil, header, "SecureFrameTemplate")
local outer = CreateFrame("Frame", nil, header, "SecureFrameTemplate")
-- GetMousePosition returns nil outside the sampled frame. Leave room for a fast swipe past either end of the arc.
local travel = CreateFrame("Frame", nil, header, "SecureFrameTemplate")
travel:EnableMouse(false)
travel:SetPoint("CENTER", header, "CENTER")
header:SetFrameRef("travel", travel)
local buttons, dots = {}, {}
Wheel.header, Wheel.inner, Wheel.outer, Wheel.buttons, Wheel.dots = header, inner, outer, buttons, dots

-- Page turn: each slot region slides on its own AnimationGroup (a translation does not move what is anchored to the region), the
-- mask with them, so the whole slot comes in. The protected button never moves, so it plays in combat.
local function turnParts(...)
	local parts = {}
	for i = 1, select("#", ...) do
		local region = select(i, ...)
		if region then
			local group = region:CreateAnimationGroup()
			local jump, slide = group:CreateAnimation("Translation"), group:CreateAnimation("Translation")
			jump:SetOrder(1)
			jump:SetDuration(0)
			slide:SetOrder(2)
			slide:SetDuration(GEO.turn)
			slide:SetSmoothing("OUT")
			if region:GetObjectType() ~= "MaskTexture" then
				local fade = group:CreateAnimation("Alpha")
				fade:SetOrder(2)
				fade:SetDuration(GEO.turn)
				fade:SetFromAlpha(0)
				fade:SetToAlpha(1)
			end
			parts[#parts + 1] = { region = region, group = group, jump = jump, slide = slide }
		end
	end

	return parts
end

-- All that slides on a page turn of an action button (Slotless.Make).
function Wheel.TurnParts(button)
	local s, overlay = rawget(button, "fwtSlot"), button.TextOverlayContainer

	return turnParts(s.shadow, s.backdrop, s.icon, s.mask, s.border, s.selected, s.hover, s.dot, button.Count or (overlay and overlay.Count),
		button.Name, button.Border, button.CheckedTexture, button.SpellHighlightTexture, button.Flash, button.cooldown, button.chargeCooldown, button.lossOfControlCooldown)
end

for i = 1, SLOTS do
	-- Left button only (Slotless.Make): the overlay's hold is a right click (tooltip), which must not cast.
	local button = ns.Slotless.Make("ForeverywhereTouchWheel" .. i, i <= INNER_SLOTS and inner or outer, function(_, entry) Wheel.SetEntry(Wheel.Ap(), i, entry) end, true)
	button.fwtIndex = i
	button:SetAttribute("fgindex", i)
	button.fwtTurn = Wheel.TurnParts(button)
	header:SetFrameRef("b" .. i, button)
	SecureHandlerSetFrameRef(button, "wheel", header)
	button:SetAttribute("_onmousedown", Wheel.PRESS_SNIPPET)
	-- The secure OnLeave wrapper runs only after a wrapped OnEnter.
	SecureHandlerWrapScript(button, "OnEnter", button, Wheel.DISARM_SNIPPET)
	SecureHandlerWrapScript(button, "OnLeave", button, Wheel.DISARM_SNIPPET)
	SecureHandlerWrapScript(button, "OnHide", button, Wheel.DISARM_SNIPPET)
	SecureHandlerWrapScript(button, "OnDragStart", button, Wheel.DRAG_SNIPPET)
	buttons[i] = button
end

local main = CreateFrame("Button", "ForeverywhereTouchWheelMain", header, "SecureActionButtonTemplate")
-- On release too (Slotless.Release): a camera swipe that starts on the big button must not attack.
ns.Slotless.Release(main)
main:SetAttribute("type", "macro")
main:SetAttribute("macrotext", CTX_MACRO.none)
main.icon = Slot.Skin(main).icon
Wheel.main = main
header:SetFrameRef("main", main)

-- Linked places ------------------------------------------------------------------------------------------------------------
-- An element linked to the wheel saves { link = "wheel", x, y, scale, visible }: dp from the main button's centre to its own
-- link point (CENTER unless given), x right, y up. Each wheel layout re-lays them, so they move with the wheel and a new
-- screen size keeps them together.
local Link = { ids = {} }
ns.Link = Link

local function dpUnit() return ns.Dp(1) end

-- The main button's centre in UIParent units from the top-left, from the wheel's place.
function Link.Center()
	local place = ns.Place("wheel") or {}
	local spec = Wheel.Layout(Wheel.GEO, ns.Dp)
	local W, H = ns.Screen()
	local scale, point = place.scale or 1, place.point or "BOTTOMRIGHT"
	local size, x, y = spec.box * scale, ns.Dp(place.x or 0), ns.Dp(place.y or 0)
	local l = point:find("LEFT") and x or point:find("RIGHT") and W - x - size or W / 2 + x - size / 2
	local t = point:find("TOP") and y or point:find("BOTTOM") and H - y - size or H / 2 - y - size / 2

	return l + spec.main.x * scale, t + size - spec.main.y * scale
end

-- From a rect's link point to its top-left.
local function corner(point, w, h)
	local dx = point:find("LEFT") and 0 or point:find("RIGHT") and w or w / 2
	local dy = point:find("TOP") and 0 or point:find("BOTTOM") and h or h / 2

	return dx, dy
end

-- A linked offset is dp at cluster scale 1: the cluster's scale stretches it, so a linked button keeps its spot against the
-- arcs. Its own size keeps its own place.scale.
local function wheelScale() return (ns.Place("wheel") or {}).scale or 1 end

-- Top-left (UIParent units) of a w x h rect at a linked place.
function Link.Rect(place, w, h, point)
	local cx, cy = Link.Center()
	local dx, dy = corner(point or "CENTER", w, h)
	local k = wheelScale()

	return cx + ns.Dp(place.x or 0) * k - dx, cy - ns.Dp(place.y or 0) * k - dy
end

-- The linked dp offsets of a w x h rect whose top-left is l, t.
function Link.Offset(l, t, w, h, point)
	local cx, cy = Link.Center()
	local dx, dy = corner(point or "CENTER", w, h)
	local unit = dpUnit() * wheelScale()

	return (l + dx - cx) / unit, (cy - t - dy) / unit
end

function Link.Anchor(frame, place, point)
	point = point or "CENTER"
	local scale, k = place.scale or 1, wheelScale()
	local cx, cy = Link.Center()
	local W, H = ns.Screen()
	-- Anchored to the wheel's own screen point so folding a phone in combat keeps linked buttons on screen with the wheel.
	local wp = (ns.Place("wheel") or {}).point or "BOTTOMRIGHT"
	local x, y = cx + ns.Dp(place.x or 0) * k, cy - ns.Dp(place.y or 0) * k
	local ox = wp:find("RIGHT") and x - W or wp:find("LEFT") and x or x - W / 2
	local oy = wp:find("BOTTOM") and H - y or wp:find("TOP") and -y or H / 2 - y
	frame:SetScale(scale)
	frame:ClearAllPoints()
	frame:SetPoint(point, UIParent, wp, ox / scale, oy / scale)
end

function Link.Add(id)
	for _, have in ipairs(Link.ids) do if have == id then return end end
	Link.ids[#Link.ids + 1] = id
end

-- The main button's spot while the grid is active, else nil (ns.GridSpot is the grid's, Grid.lua).
local function gridSpot(id) return ns.GridSpot and ns.GridSpot(id) end

function Wheel.Shown()
	local spot = gridSpot("wheel")
	if spot then return spot.shown and main:IsShown() end

	return ns.On("wheel") and (ns.Place("wheel") or {}).visible ~= false
end

-- Target Enemy (up-right), Target Friend (down-left): the crossbar's crosshair on the round slot. Clear (down-right):
-- the Back slot's red exit disc. Each is an Edit Mode element linked to the wheel, under ns.Secure with its own visibility driver.
local targets = {}
local TARGET_ICON = [[Interface\TargetingFrame\UI-RaidTargetingIcon_]]
local CLEAR_ICON = [[Interface\Buttons\UI-GroupLoot-Pass-Up]]
local TARGET_MACRO = { enemy = "/targetenemy", friend = "/targetfriend", clear = "/stopcasting\n/stopspelltarget\n/cleartarget" }
local TARGET_NAMES = { enemy = "Target enemy", friend = "Target friend", clear = "Clear target" }
local TARGET_FALLBACK = { enemy = TARGET_ICON .. 8, friend = TARGET_ICON .. 1 }

-- dp from the main centre, x right, y up.
function Wheel.TargetOffset(kind)
	local t = GEO.target
	local spot = t[kind]
	if type(spot) == "table" then return spot[1], -spot[2] end

	return t.r * math.cos(math.rad(spot)), -t.r * math.sin(math.rad(spot))
end

local function applyTarget(button, place, id)
	local spot = gridSpot(id)
	if spot then
		ns.Grid.Put(button, spot, button.iconInset)
		button:SetAlpha(ns.Grid.Opacity())
		return ns.Grid.Drive(button, spot)
	end
	if ns.GridLeave then ns.GridLeave(button) end

	local d = ns.Dp(GEO.target.size)
	button:SetSize(d, d)
	Slot.Size(button, d, button.iconInset)
	Link.Anchor(button, place)
	RegisterStateDriver(button, "visibility", (Wheel.Shown() and place.visible ~= false) and "show" or "hide")
end

for _, kind in ipairs({ "enemy", "friend", "clear" }) do
	local button = CreateFrame("Button", "ForeverywhereTouchWheelTarget" .. kind, ns.Secure, "SecureActionButtonTemplate")
	ns.Slotless.Release(button)
	button:SetAttribute("type", "macro")
	button:SetAttribute("macrotext", TARGET_MACRO[kind])
	button.iconInset = TARGET_INSET
	button.icon = Slot.Skin(button).icon
	if kind == "clear" and Slot.Atlas(BACK_ATLAS) then
		button.icon:SetAtlas(BACK_ATLAS)
		button.iconInset = BACK_OUT
	elseif TARGET_ART[kind] and Slot.Atlas(TARGET_ART[kind]) then
		button.icon:SetAtlas(TARGET_ART[kind])
	else
		button.icon:SetTexture(TARGET_FALLBACK[kind] or CLEAR_ICON)
	end
	targets[kind] = button
	local x, y = Wheel.TargetOffset(kind)
	Link.Add("target:" .. kind)
	ns.Element({
		id = "target:" .. kind, name = TARGET_NAMES[kind], frame = button, minScale = 0.6, maxScale = 1.4, link = "wheel",
		default = { link = "wheel", x = x, y = y, scale = 1, visible = true }, apply = function(place) applyTarget(button, place, "target:" .. kind) end,
	})
end
Wheel.targets = targets

-- The masks are round, but the client's hit tests use rectangles. Work in unscaled wheel dp.
-- Keep the page buttons untouched. Trim only edges that cross, along the shallower axis.
function Wheel.HitAreas(geo, scale)
	local spec = Wheel.Layout(geo, function(v) return v end)
	local areas = {}
	local function add(frame, name, x, y, size, factor)
		areas[#areas + 1] = { frame = frame, name = name, x = x, y = y, size = size, factor = factor or 1,
			left = 0, right = 0, top = 0, bottom = 0 }
	end
	local m = spec.main
	add(main, "Main button", m.x, m.y, m.size)
	for _, s in ipairs(spec.slots) do add(buttons[s.i], "Slot " .. s.i, s.x, s.y, s.size) end
	for _, kind in ipairs({ "enemy", "friend", "clear" }) do
		local p = ns.Place("target:" .. kind)
		if p and p.link == "wheel" and p.visible ~= false then
			local factor = (p.scale or 1) / scale
			add(targets[kind], TARGET_NAMES[kind], m.x + p.x, m.y + p.y, geo.target.size * factor, factor)
		end
	end
	if geo.pages > 1 then
		for _, d in ipairs(spec.dots) do add(nil, "Page button", d.x, d.y, d.hit) end
	end
	local problem
	for i, a in ipairs(areas) do
		if not a.frame then break end
		for j = i + 1, #areas do
			local b = areas[j]
			local reach = (a.size + b.size) / 2
			local x, y = reach - math.abs(a.x - b.x), reach - math.abs(a.y - b.y)
			if x > 0 and y > 0 then
				local side, other
				if x < y then
					side, other = "left", "right"
					if a.x < b.x then side, other = other, side end
				else
					side, other = "bottom", "top"
					if a.y < b.y then side, other = other, side end
				end
				local trim = (math.min(x, y) + 0.25) / (a.size + (b.frame and b.size or 0))
				if trim > 0.25 then
					problem = problem or (a.name .. " and " .. b.name .. " overlap. Move them apart.")
				else
					a[side] = math.max(a[side], trim * a.size)
					if b.frame then b[other] = math.max(b[other], trim * b.size) end
				end
			end
		end
	end
	return areas, problem
end

local function syncHits()
	if gridSpot("wheel") then return end

	local areas = Wheel.HitAreas(Wheel.GEO, wheelScale())
	for _, a in ipairs(areas) do
		if a.frame then
			local unit = ns.Dp(1) / a.factor
			local l, r, t, b = a.left * unit, a.right * unit, a.top * unit, a.bottom * unit
			a.frame:SetHitRectInsets(l, r, t, b)
			if a.frame == main then Wheel.mainInsets = { left = l, right = r, top = t, bottom = b } end
		end
	end
	if ns.BeaconRefresh then ns.BeaconRefresh() end
end

local syncingLinks
ns.Listen("FWT_LAYOUT", function(id)
	if not syncingLinks and id and id:match("^target:") then ns.AfterCombat("wheel:hits", syncHits) end
end)

-- On the header, not the inner row: the dots stay while a row folds away with no target.
for p = 1, MAX_PAGES do
	local dot = CreateFrame("Button", "ForeverywhereTouchWheelDot" .. p, header, "SecureHandlerClickTemplate")
	dot:SetID(p)
	dot:RegisterForClicks("LeftButtonUp")
	dot:SetFrameRef("wheel", header)
	dot:SetAttribute("_onclick", Wheel.DOT_SNIPPET)
	local color = DOT_COLORS[p]
	local function disc(layer)
		local tex, mask = dot:CreateTexture(nil, layer), dot:CreateMaskTexture()
		tex:SetPoint("CENTER")
		mask:SetTexture(MASK_FILE, CLAMP, CLAMP)
		mask:SetAllPoints(tex)
		tex:AddMaskTexture(mask)
		return tex
	end
	dot.pip = disc("ARTWORK")
	dot.pip:SetColorTexture(color[1], color[2], color[3], 1)
	dot.ring = disc("BORDER")
	dot.ring:SetColorTexture(1, 1, 1, 1)
	dot.glow = dot:CreateTexture(nil, "BACKGROUND")
	dot.glow:SetPoint("CENTER")
	dot.glow:SetBlendMode("ADD")
	if Slot.Native() then dot.glow:SetAtlas(SLOT_ART.hover) else dot.glow:Hide() end
	dots[p] = dot
end

-- Its own BACKGROUND-strata child of the header: it scales and hides with the wheel and draws under every button, the linked
-- ones too. Mouse off so it never takes a touch meant for the world (the header and its row frames take none either); only the
-- texture shows and hides (allowed in combat), the frame is sized and moved only in layout(), out of combat.
local shade = CreateFrame("Frame", nil, header)
shade:SetFrameStrata("BACKGROUND")
shade:EnableMouse(false)
shade.tex = shade:CreateTexture(nil, "BACKGROUND")
shade.tex:SetAllPoints(shade)
shade.tex:SetAtlas(SHADOW_ATLAS)
shade.tex:SetVertexColor(0, 0, 0)
shade.tex:SetAlpha(SHADOW_ALPHA)
Wheel.shade = shade

local function paintShade() shade.tex:SetShown(not gridSpot("wheel") and not not ns.Get("wheelShadow") and Slot.Atlas(SHADOW_ATLAS)) end

header:SetAttribute("_onstate-page", Wheel.PAGE_SNIPPET)
header:SetAttribute("_onstate-main", Wheel.PAGE_SNIPPET)
header:SetAttribute("_onstate-ctx", Wheel.CTX_SNIPPET)
header:SetAttribute("state-page", 1)
header:SetAttribute("pages", GEO.pages)
RegisterStateDriver(header, "main", MAIN_DRIVER)
RegisterStateDriver(header, "ctx", CTX_DRIVER)

local function slotShown(i, geo) return i <= INNER_SLOTS and i <= geo.inner.n or i > INNER_SLOTS and i - INNER_SLOTS <= geo.outer.n end

-- Sizes come from the layout (dotSizes[p] = { off, on } in UIParent units); before the first layout only colours and alphas change.
local dotSizes = {}
local function paintDots(page)
	local edge = ns.Dp(DOT_EDGE)
	for p, dot in ipairs(dots) do
		local on, size = p == page, dotSizes[p]
		local d = size and size[on and 2 or 1]
		local tint = on and DOT_GOLD or DOT_DARK
		dot.pip:SetAlpha(on and 1 or DOT_OFF_ALPHA)
		dot.ring:SetVertexColor(tint[1], tint[2], tint[3])
		dot.ring:SetAlpha(on and 1 or DOT_OFF_ALPHA)
		dot.glow:SetShown(on and Slot.Native())
		if d then
			dot.pip:SetSize(d, d)
			dot.ring:SetSize(d + 2 * edge, d + 2 * edge)
			dot.glow:SetSize(d * DOT_GLOW, d * DOT_GLOW)
		end
	end
end

-- Out of combat: the character's geometry, only the shown slots; a page past the new count goes back to 1.
local function layout()
	local geo = Wheel.Geo()
	Wheel.GEO = geo
	local spec = Wheel.Layout(geo, ns.Dp)
	local box, m = spec.box, spec.main
	header:SetSize(box, box)
	travel:SetSize(box * 3, box * 3)
	header:SetAttribute("pages", geo.pages)
	if (tonumber(header:GetAttribute("state-page")) or 1) > geo.pages then header:SetAttribute("state-page", 1) end
	inner:SetAllPoints(header)
	outer:SetAllPoints(header)
	for _, button in ipairs(buttons) do button.fwtArc = nil end
	for _, slot in ipairs(spec.slots) do
		local button = buttons[slot.i]
		button:SetSize(slot.size, slot.size)
		button:ClearAllPoints()
		button:SetPoint("CENTER", header, "BOTTOMLEFT", slot.x, slot.y)
		button:SetAttribute("axisX", (slot.x - m.x) / box)
		button:SetAttribute("axisY", (slot.y - m.y) / box)
		button.fwtArc = slot
		Slot.Size(button, slot.size)
	end
	main:SetSize(m.size, m.size)
	main:ClearAllPoints()
	main:SetPoint("CENTER", header, "BOTTOMLEFT", m.x, m.y)
	Slot.Size(main, m.size)
	for p, spot in ipairs(spec.dots) do
		local dot = dots[p]
		dot:SetSize(spot.hit, spot.hit)
		dot:ClearAllPoints()
		dot:SetPoint("CENTER", header, "BOTTOMLEFT", spot.x, spot.y)
		dotSizes[p] = { spot.size, spot.on }
	end
	paintDots(Wheel.page)
	local shadow = 2 * ns.Dp(geo.outer.r + geo.outer.slot / 2) / SHADOW_EDGE
	shade:SetSize(shadow, shadow)
	shade:ClearAllPoints()
	shade:SetPoint("CENTER", header, "BOTTOMLEFT", m.x, m.y)
	paintShade()
end

-- Insecure display: an empty slot is the black masked disc at EMPTY_ALPHA (wheelEmptyFade) or invisible, but always drawn
-- while something is on the cursor, and full under a drag. SetAlpha and region Show/Hide are allowed on protected frames in
-- combat; the frame's own Show/Hide is not.
local function paint(button)
	if not slotShown(button.fwtIndex, Wheel.GEO) then return end

	local has = button.fgEntry ~= nil
	local book = ns.Book
	local dragging = GetCursorInfo() ~= nil or book and book.Lifting and book.Lifting()
	local assigning = book and book.IsOpen and book.IsOpen()
	Slot.Empty(button, not has)
	if has or (dragging and button:IsMouseOver()) or (assigning and book.Chosen and book.Chosen(button)) then return button:SetAlpha(1) end

	button:SetAlpha((ns.Get("wheelEmptyFade") or dragging or assigning) and EMPTY_ALPHA or 0)
end

local function paintAll()
	for i = 1, SLOTS do paint(buttons[i]) end
end

for _, button in ipairs(buttons) do
	button.fgAfter = paint
	button:HookScript("OnEnter", paint)
	button:HookScript("OnLeave", paint)
end


-- dir 1 (next page): each new icon starts turnDeg clockwise on screen (screen angles grow clockwise) and turns
-- counter-clockwise into place, with the finger; -1 mirrors it.
function Wheel.Turn(dir)
	for _, button in ipairs(buttons) do
		local slot, t = rawget(button, "fwtArc"), button.fwtTurn
		if slot then
			local a, b = math.rad(slot.deg), math.rad(slot.deg + dir * GEO.turnDeg)
			local x, y = slot.r * (math.cos(b) - math.cos(a)), -slot.r * (math.sin(b) - math.sin(a))
			for _, part in ipairs(t) do
				part.group:Stop()
				part.jump:SetOffset(x, y)
				part.slide:SetOffset(-x, -y)
				part.group:Play()
			end
		end
	end
end

-- Wheel actions ------------------------------------------------------------------------------------------------------------
-- ns.char.wheelSets = { v = changes, migrated = 1, [set] = { [i] = entry } }: one serialisable set per action bar page the
-- wheel can show, numbered as the old slots' pages so the migration is a copy and each stance or form keeps its own. Changes
-- out of combat only: the data, the header's set attributes, then the page snippet again.
local KEYS = { "type", "spell", "item", "macro" }

local function sets()
	local char = ns.char
	if not char then return {} end

	char.wheelSets = char.wheelSets or { v = 0 }
	return char.wheelSets
end

function Wheel.Entry(set, i)
	local list = set and sets()[set]
	return list and list[i]
end

-- The set on show, and whether it is ours (false on a vehicle, override or possess bar).
function Wheel.Ap() return tonumber(header:GetAttribute("ap")) end
function Wheel.Own() return header:GetAttribute("own") == 1 end

-- The set page p shows now (page 1: the main bar or stance page, read as the page snippet does, outside a vehicle).
function Wheel.PageSet(page)
	if page ~= 1 then return PAGE_BARS[page] end

	local main = GetActionBarPage and GetActionBarPage() or 1
	local ap = HasBonusActionBar and HasBonusActionBar() and main == 1 and GetBonusBarIndex and GetBonusBarIndex() or main
	return ap <= OWN_SETS and ap or 1
end

local function writeAttrs(set, i, entry)
	local attrs = ns.Slotless.Attributes(entry)
	for _, key in ipairs(KEYS) do header:SetAttribute(("s%d-%d-%s"):format(set, i, key), attrs[key]) end
end

-- The buttons show the set on show (a vehicle's own slots read only, filled ones only).
local function showSet()
	local ap, own = Wheel.Ap(), Wheel.Own()
	for i, button in ipairs(buttons) do
		local slot = ap and (ap - 1) * BAR_SIZE + i
		local entry = own and Wheel.Entry(ap, i) or not own and slot and HasAction(slot) and { kind = "action", id = slot } or nil
		ns.Slotless.Show(button, entry)
	end
end
Wheel.ShowSet = showSet

local function reapply()
	header:Execute(Wheel.PAGE_SNIPPET)
	showSet()
end

-- One undo per user action. Both halves of a swap are written before the secure page is refreshed.
local undo
local function validSlot(set, i) return set and set >= 1 and set <= OWN_SETS and i and i >= 1 and i <= SLOTS end
local function replace(set, i, entry)
	local all = sets()
	all[set] = all[set] or {}
	local old = all[set][i]
	all[set][i] = entry
	-- An edit before the migration ran (bars that never loaded): the old slots are not read over it later.
	all.v, all.migrated = (all.v or 0) + 1, 1
	ns.Dirty(true)
	writeAttrs(set, i, entry)
	return { set = set, i = i, entry = old }
end

-- A partner is either a second wheel slot or the previous state of a quick button changed by the same drop.
function Wheel.SetEntry(set, i, entry, partner)
	if InCombatLockdown() or not ns.char or not validSlot(set, i) then return false end
	if partner and not partner.quick and not validSlot(partner.set, partner.i) then return false end
	undo = replace(set, i, entry)
	if partner and partner.quick then
		undo.quick, undo.version = partner, ns.char.quick.v
	elseif partner then
		undo.other = replace(partner.set, partner.i, partner.entry)
	end
	reapply()
	ns.Fire("FWT_WHEEL", set, i)
	return true
end

function Wheel.CanUndo()
	return undo ~= nil and not InCombatLockdown() and (not undo.quick or ns.char.quick.v == undo.version)
end

function Wheel.Undo()
	if not Wheel.CanUndo() then return false end
	local change, q = undo, undo.quick
	if q then
		-- Refuse a stale quick-button index after a later add, edit or removal.
		if q.added then
			if not ns.RemoveQuick(q.quick) then return false end
		elseif q.removed then
			if not ns.Buttons.RestoreQuick(q.quick, q.entry, q.place) then return false end
		elseif not ns.Buttons.SetQuick(q.quick, q.entry) then return false end
	end
	undo = nil
	replace(change.set, change.i, change.entry)
	local other = change.other
	if other then replace(other.set, other.i, other.entry) end
	reapply()
	ns.Fire("FWT_WHEEL", change.set, change.i)
	return true
end

-- Reads every bar slot (sets 1-10, all 12 buttons) into its set; one that reads as nothing keeps the wheel's entry. The slots
-- themselves stay as they are: Blizzard's bars share them. checkMax: a Max record counts only while it names the slot's spell
-- (the records are from before the buttons went slot-free, and the slot may hold something else by now).
local function copyBars(checkMax)
	local all = sets()
	local max = ns.Actions and ns.Actions.MaxSlots() or {}
	for set = 1, OWN_SETS do
		for i = 1, SLOTS do
			local slot = (set - 1) * BAR_SIZE + i
			local maxName = max[slot]
			if checkMax and maxName and (ns.Slotless.FromSlot(slot) or {}).name ~= maxName then maxName = nil end
			local entry = ns.Slotless.FromSlot(slot, maxName)
			if entry then
				all[set] = all[set] or {}
				all[set][i] = entry
			end
		end
	end
	all.migrated, all.v = 1, (all.v or 0) + 1
	-- Undoing a single slot would put a spell from before the copy back.
	undo = nil
	ns.Dirty(true)
	for set = 1, OWN_SETS do
		for i = 1, SLOTS do writeAttrs(set, i, Wheel.Entry(set, i)) end
	end
	reapply()
	ns.Fire("FWT_WHEEL")
	return true
end

-- One time, out of combat, once the bars have loaded (Max records kept).
function Wheel.Migrate()
	local all = sets()
	if not ns.char or all.migrated or InCombatLockdown() or GetCursorInfo() or not ns.Slotless.BarsLoaded() then return false end

	return copyBars()
end

-- The same copy whenever the player asks for it. False and why when it can't run now, nothing changed.
function Wheel.SyncBars()
	if InCombatLockdown() then return false, "Sync after combat" end
	if not ns.char then return false, "not loaded" end
	if GetCursorInfo() then return false, "Put down what you're holding first" end
	if not ns.Slotless.BarsLoaded() then return false, "Your action bars are empty" end

	return copyBars(true)
end

-- Every stored set onto the header (load), then the page snippet.
local function loadSets()
	for set = 1, OWN_SETS do
		for i = 1, SLOTS do writeAttrs(set, i, Wheel.Entry(set, i)) end
	end
	reapply()
end

-- The set on show is on its buttons already (Slotless.lua); this is for the next page turn.
ns.Listen("FWT_MACROS", function()
	for set = 1, OWN_SETS do
		for i = 1, SLOTS do
			local entry = Wheel.Entry(set, i)
			if entry and entry.kind == "macro" then writeAttrs(set, i, entry) end
		end
	end
end)

local restored

header:HookScript("OnAttributeChanged", function(_, name, value)
	if name == "own" then return showSet() end
	if name == "lift" and value then
		ns.Fire("FWT_LIFT", value)
		-- Cleared so the next lift of the same button changes the attribute again.
		if not InCombatLockdown() then header:SetAttribute("lift", nil) end
		return
	end
	if name ~= "state-page" then return end

	local page = tonumber(value) or 1
	local last = Wheel.page
	Wheel.page = page
	paintDots(page)
	if not restored or last == page then return end

	ns.Fire("FWT_PAGE", page)
	if ns.HapticTap then ns.HapticTap() end
	local n = Wheel.GEO.pages
	local prev = last == page % n + 1
	Wheel.Turn((page == last % n + 1 or (page > last and not prev)) and 1 or -1)
end)

Wheel.page = 1
paintDots(1)

local editing, grid = false, false

local function syncDrivers()
	if gridSpot("wheel") then return end

	local place = ns.Place("wheel") or {}
	if ns.On("wheel") and place.visible ~= false then
		UnregisterStateDriver(header, "visibility")
		header:Show()
	else
		RegisterStateDriver(header, "visibility", "hide")
	end
	local geo = Wheel.GEO
	local innerDriver, outerDriver = Wheel.Drivers(ns.Get("wheelFold"), ns.Get("wheelRow3Hide"), editing or grid)
	RegisterStateDriver(inner, "visibility", innerDriver)
	RegisterStateDriver(outer, "visibility", geo.outer.n == 0 and "hide" or outerDriver)
	-- Per button and dot, so Edit Mode's and the cursor's force-show keep the counts.
	for i, button in ipairs(buttons) do RegisterStateDriver(button, "visibility", slotShown(i, geo) and "show" or "hide") end
	for p, dot in ipairs(dots) do RegisterStateDriver(dot, "visibility", (geo.pages > 1 and p <= geo.pages) and "show" or "hide") end
	header:SetAttribute("flick", (GetCVarBool("lockActionBars") and not editing) and 1 or 0)
	header:SetAttribute("lock", (ns.Get("lockButtons") and not editing) and 1 or 0)
	header:SetAttribute("holdMove", (ns.Get("wheelHoldMove") and not editing) and 1 or 0)
	syncingLinks = true
	for _, id in ipairs(Link.ids) do ns.Fire("FWT_LAYOUT", id) end
	syncingLinks = false
	syncHits()
end

local function queueDrivers() ns.AfterCombat("wheel:drivers", syncDrivers) end

-- On the grid only the main button is left of the wheel: same button, same macro and icon, at the grid's place.
local function applyGrid(spot)
	header:SetScale(1)
	UnregisterStateDriver(header, "visibility")
	header:Show()
	for _, row in ipairs({ inner, outer, unpack(dots) }) do RegisterStateDriver(row, "visibility", "hide") end
	paintShade()
	local x, y = ns.Grid.Put(main, spot)
	Wheel.mainInsets = { left = x, right = x, top = y, bottom = y }
	main:SetAlpha(ns.Grid.Opacity())
	ns.Grid.Drive(main, spot)
end

local function apply(place)
	local spot = gridSpot("wheel")
	if spot then return applyGrid(spot) end
	if main.fgOnGrid then
		ns.GridLeave(main, true)
		main:Show()
	end

	local point, scale = place.point or "BOTTOMRIGHT", place.scale or 1
	local x, y = ns.Dp(place.x or 0), ns.Dp(place.y or 0)
	if point:find("RIGHT") then x = -x end
	if point:find("TOP") then y = -y end
	layout()
	header:SetScale(scale)
	header:ClearAllPoints()
	header:SetPoint(point, UIParent, point, x / scale, y / scale)
	syncDrivers()
	paintAll()
end

ns.Element({
	id = "wheel", name = "Spellwheel", frame = header, icon = main,
	default = { point = "BOTTOMRIGHT", x = 0, y = 0, scale = 1, visible = true },
	minScale = LIMITS.scale[1], maxScale = LIMITS.scale[2], apply = apply, removable = false,
})

-- Hub API. SetGeo takes any subset of the flat config (scale is the wheel's place scale) and stores it only when the whole
-- passes Wheel.Validate: true, config; or false, why (the stepper stops at the last valid value). The wheel re-lays out of
-- combat (Core defers FWT_LAYOUT applies) and its linked buttons follow.
function Wheel.SetGeo(partial)
	if not ns.char then return false, "not loaded" end

	local cfg = Wheel.GetGeo()
	for key, v in pairs(partial or {}) do cfg[key] = v end
	local geo, ok, why = Wheel.Validate(cfg)
	if not ok then return false, why end
	local _, overlap = Wheel.HitAreas(build(geo), geo.scale)
	if overlap then return false, overlap end

	local saved = {}
	for key, v in pairs(geo) do
		if key ~= "scale" and v ~= DEFAULTS[key] then saved[key] = v end
	end
	ns.char.wheel = next(saved) and saved or nil
	ns.Dirty(true)
	local place = ns.Place("wheel")
	if place.scale == geo.scale then ns.Fire("FWT_LAYOUT", "wheel") return true, geo end

	place.scale = geo.scale
	ns.SetPlace("wheel", place)
	return true, geo
end

function Wheel.ResetGeo() return Wheel.SetGeo(DEFAULTS) end

local OPTION_KEYS = { wheel = true, wheelFold = true, wheelRow3Hide = true, lockButtons = true, wheelHoldMove = true }

ns.Listen("FWT_SETTING", function(key)
	if OPTION_KEYS[key] then queueDrivers() end
	if key == "wheelEmptyFade" then paintAll() end
	if key == "wheelShadow" then paintShade() end
end)
ns.Listen("FWT_ENABLED", queueDrivers)
ns.Listen("CVAR_UPDATE", queueDrivers)
ns.Listen("FWT_EDIT", function(on) editing = not not on; queueDrivers() end)

local function setGrid(on)
	grid = on
	paintAll()
	queueDrivers()
end

-- Open the arcs only while something is really on the cursor (a spell, macro or item being placed). ACTIONBAR_SHOWGRID
-- alone also fires for bars set to always show their buttons, which would keep the wheel open with no target.
-- The whole wheel, empty slots included, also shows while the Spellbook is open, so spells can be dragged onto it. Talents
-- share PlayerSpellsFrame on this client, so the open page is read: its SpellBookFrame child, or a classic SpellBookFrame.
-- Our own touch book (Spellbook.lua) counts too, also while it hides for a drag from the wheel.
function ns.Spellbook()
	local own = ns.Book
	if own and own.Active() then return own.Frame() end

	local spells = _G.PlayerSpellsFrame
	local book = spells and spells:IsShown() and spells.SpellBookFrame
	if book and book:IsShown() then return book end

	local classic = _G.SpellBookFrame
	if classic and classic:IsShown() then return classic end
end

local function syncGrid()
	local on = GetCursorInfo() ~= nil or ns.Spellbook() ~= nil
	if on ~= grid then setGrid(on) end
end
ns.Listen("ACTIONBAR_SHOWGRID", syncGrid)
ns.Listen("ACTIONBAR_HIDEGRID", syncGrid)
ns.Listen("CURSOR_CHANGED", syncGrid)
-- Windows.lua's poller fires this when a docked panel opens or closes; GoActions' poller when the Spellbook page shows or goes.
ns.Listen("FWT_DOCK_CHANGED", syncGrid)
ns.Listen("FWT_SPELLBOOK", syncGrid)
ns.Listen("FWT_PICK", paintAll)

ns.Listen("FWT_READY", function()
	-- Always page 1, the main bar. The page isn't saved: the app stops the game without a logout, so it would go stale.
	ns.AfterCombat("wheel:page", function()
		loadSets()
		header:SetAttribute("state-page", 1)
		paintDots(1)
		restored = true
	end)
	paintAll()
end)

local function migrate() ns.AfterCombat("wheel:migrate", Wheel.Migrate) end
ns.Listen("PLAYER_ENTERING_WORLD", migrate)
-- Until it has run: the bars load after the first world entry on some logins. On a vehicle bar its slots change too.
ns.Listen("ACTIONBAR_SLOT_CHANGED", function()
	if ns.char and not sets().migrated and not InCombatLockdown() then Wheel.Migrate() end
	if not Wheel.Own() then showSet() end
end)
