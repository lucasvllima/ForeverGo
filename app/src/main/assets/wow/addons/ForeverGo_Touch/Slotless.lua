local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- Slot-free action buttons: a SecureActionButtonTemplate button driven by attributes set from our own entry, never an action
-- slot, so nothing the desktop or controller bars hold can show up on ours, and ours never land on theirs.
-- entry (plain, serialisable): { kind = "spell" | "item" | "macro", id = spell ID | item ID | macro name, name = spell name,
-- max = true for a Max Rank spell }. A Max spell casts by name (the client picks the highest known rank), any other spell its
-- exact rank by ID; an item "item:ID"; a macro by name (Go actions are character macros by name), or by its live index while
-- others share its name (S.Macro). { kind = "action", id = slot }
-- only shows what the game itself puts on a vehicle, override or possess bar (the wheel's page 1 while one is up); nothing of
-- ours is ever written to a slot.
-- Visuals are ours: icon, cooldown, usable / no mana, out of range (polled every 0.2 s), item count, the current spell ring.
-- Wheel buttons (S.Make with action = true) wear ActionButtonTemplate, the visual-only template under Blizzard's action
-- buttons (as LibActionButton): its range dot, attack flash, proc glow (SPELL_ACTIVATION_OVERLAY_GLOW_*, the native alert
-- template made on our own button) and cast, channel, interrupt and reticle animations (UNIT_SPELLCAST_* for the player,
-- matched by spell name so any rank lights) run from here on its child frames.
-- Taint: attributes only from here and only out of combat. No Blizzard frame hooked, no Blizzard table written; Blizzard
-- methods only run on child frames of our own buttons.
-- Loads before Wheel.lua, which defines ns.Slot: it is read when a button is made, not at load.

local S = { buttons = {} }
ns.Slotless = S

local RANGE_POLL, MASK_INSET, ALERT_SCALE = 0.2, 3, 1.4
local KEYS = { "type", "spell", "item", "macro", "action" }
local NO_MANA, UNUSABLE, OUT = { 0.5, 0.5, 1 }, { 0.4, 0.4, 0.4 }, { 0.8, 0.1, 0.1 }
-- The retail-style alert (ActionButtonSpellAlertManager's) first, then the classic overlay glow (ActionButton_ShowOverlayGlow's).
local ALERT_TEMPLATES = { "ActionButtonSpellAlertTemplate", "ActionBarButtonSpellActivationAlert" }
-- The mouse handler must come last: ActionButtonTemplate inherits FlyoutButtonTemplate's OnMouseDown.
local ACTION_TEMPLATE = "ActionButtonTemplate, SecureActionButtonTemplate, SecureHandlerMouseUpDownTemplate"

-- The client's API under its modern name (C_Spell, C_Item, C_Container) or the classic global.
local function api(space, name, global) return (space and space[name]) or _G[global or name] end

local function spellName(id)
	local get = api(C_Spell, "GetSpellName") or GetSpellInfo
	return get and id and (get(id)) or nil
end

local function call(fn, ...)
	if not fn then return nil end

	return fn(...)
end

-- In combat the spell, item and action APIs answer secret values: never compared, tested or added (Wheel.lua Slot.Secret).
local function secret(...) return ns.Slot.Secret(...) end

-- A spell's or action slot's cooldown. With the duration API (as Blizzard's buttons and Controller Tweaks): its object, or false
-- when nothing runs (the API returns nothing); in combat start and duration are secret and SetCooldown refuses them.
local function timed(getInfo, getDuration, id)
	if getDuration then return nil, nil, call(getDuration, id) or false end

	local a, b = call(getInfo, id)
	if not secret(a) and type(a) == "table" then return a.startTime, a.duration end

	return a, b
end

local function spellCooldown(id) return timed(api(C_Spell, "GetSpellCooldown"), api(C_Spell, "GetSpellCooldownDuration"), id) end

-- Macros --------------------------------------------------------------------------------------------------------------------------
-- Names needn't be unique and indexes move whenever a macro is added, deleted or renamed. So an entry also keeps the macro's
-- body, its index, nth of twins (which one, and of how many, with the same name and body), same (how many had the name), of (how
-- many its account or character list held) and shared (the name was not enough). A unique name still runs by name, whatever the
-- body.
local GO, MAX_ACCOUNT = "FG:", _G.MAX_ACCOUNT_MACROS or 120
local MACRO_KEYS = { "body", "index", "nth", "twins", "same", "of", "shared" }
-- loaded: the lists (1 account, 2 character) that had macros this session; an empty one may just not have loaded yet.
local macros, live, loaded = nil, setmetatable({}, { __mode = "k" }), {}

local function listOf(index) return index > MAX_ACCOUNT and 2 or 1 end

-- name -> its macros in index order, read again after each UPDATE_MACROS.
local function named(name)
	if not macros then
		macros = {}
		for list, count in ipairs({ call(GetNumMacros) }) do
			for i = 1, count do
				local index = (list - 1) * MAX_ACCOUNT + i
				local key, _, body = GetMacroInfo(index)
				if key then
					loaded[list] = true
					local same, nth = macros[key] or {}, 1
					for _, m in ipairs(same) do if m.body == (body or "") then nth = nth + 1 end end
					same[#same + 1] = { index = index, body = body or "", nth = nth, of = count }
					macros[key] = same
				end
			end
		end
	end

	return macros[name] or {}
end

local function remember(entry, macro, list)
	local changed, twins = false, 0
	for _, m in ipairs(list) do if m.body == macro.body then twins = m.nth end end
	local now = { body = macro.body, index = macro.index, nth = macro.nth, twins = twins, of = macro.of, same = #list, shared = #list > 1 or nil }
	for _, key in ipairs(MACRO_KEYS) do
		changed = changed or entry[key] ~= now[key]
		entry[key] = now[key]
	end

	return changed
end

local function resolve(entry, name)
	if name:sub(1, #GO) == GO then return name end

	local list = named(name)
	local same, known = #list, not entry.index or loaded[listOf(entry.index)]
	if same < 2 and not entry.shared then
		if same == 1 and entry.body and known and remember(entry, list[1], list) then ns.Dirty(true) end
		return name
	end

	-- An entry from before bodies were kept: the first one, which is what the name runs.
	local found, twins = not entry.body and list[1] or nil, 0
	for _, m in ipairs(list) do
		if m.body == entry.body then
			twins = m.nth
			if not found or m.nth <= entry.nth then found = m end
		end
	end
	-- One with this body fewer, though none of this name came or went and nothing moved: the one in our place was edited.
	if same == entry.same and twins < entry.twins then
		for _, m in ipairs(list) do if m.index == entry.index and m.of == entry.of and m.body ~= entry.body then found = m end end
	end
	if found then
		if remember(entry, found, list) then ns.Dirty(true) end
		return same > 1 and found.index or name
	end
	-- Gone for good: a later macro that lands on the old index must not pass for an edit.
	if known and entry.index then
		entry.index = nil
		ns.Dirty(true)
	end
end

-- What the client takes for an entry's macro (GetMacroInfo, PickupMacro, the "macro" attribute): its name, its index while others
-- share the name, nil when it is gone. A fixed button's config (Buttons.lua) holds the name as macro.
function S.Macro(entry)
	local id = live[entry]
	if id == nil then
		id = resolve(entry, entry.id or entry.macro) or false
		live[entry] = id
	end

	return id or nil
end

-- A new entry for the macro at index.
function S.MacroEntry(name, index)
	local entry = { kind = "macro", id = name }
	if name:sub(1, #GO) == GO then return entry end

	local list = named(name)
	for _, m in ipairs(list) do if m.index == index then remember(entry, m, list) end end

	return entry
end

local function macroSpell(entry)
	local id = S.Macro(entry)
	local spell = id and GetMacroSpell and GetMacroSpell(id)
	if secret(spell) then return nil end

	return spell
end

-- The spell an entry casts (a macro's current spell), for cooldowns, glows and casts.
local function spellOf(entry)
	if not entry then return nil end

	local kind, id = entry.kind, entry.id
	if kind == "spell" then return id end
	if kind == "macro" then return macroSpell(entry) end
	if kind == "action" then
		local what, spell = call(GetActionInfo, id)
		if secret(what, spell) then return nil end
		if what == "spell" then return spell end
		if what == "macro" then return call(GetMacroSpell, spell) end
	end
end
S.SpellOf = spellOf

-- What a "spell" attribute holds to cast spell id: the ID, but a mount's name (name: the stored one, if the client has none yet).
-- The game ignores a mount cast by ID.
function S.Castable(id, name)
	local mount = id and call(C_MountJournal and C_MountJournal.GetMountFromSpell, id)
	return mount and (spellName(id) or name) or id
end

-- The entry for a mount of the journal: its spell.
local function mountEntry(mountID)
	local spell = C_MountJournal and C_MountJournal.GetMountInfoByID and select(2, C_MountJournal.GetMountInfoByID(mountID))
	return spell and { kind = "spell", id = spell, name = spellName(spell) } or nil
end

-- Attribute values for an entry (nil clears them all).
function S.Attributes(entry)
	if not entry then return {} end

	local kind, id = entry.kind, entry.id
	if kind == "spell" then return { type = "spell", spell = entry.max and entry.name or S.Castable(id, entry.name) } end
	if kind == "item" then return { type = "item", item = "item:" .. id } end
	if kind == "macro" then return { type = "macro", macro = S.Macro(entry) } end
	if kind == "action" then return { type = "action", action = id } end

	return {}
end

-- The placed marker's key (Actions.EntryKey / SlotKey): "max:<name>", "id:<spell>", "item:<id>", "macro:<name>", with
-- the index after a line break (no name holds one) while others share the name; nil for a macro that is gone.
function S.Key(entry)
	if not entry then return nil end

	local kind, id = entry.kind, entry.id
	if kind == "spell" then return entry.max and "max:" .. tostring(entry.name) or "id:" .. tostring(id) end

	if kind == "macro" then
		local now = S.Macro(entry)
		return now and "macro:" .. id .. (now ~= id and "\n" .. now or "") or nil
	end

	return kind .. ":" .. tostring(id)
end

function S.Icon(entry)
	if not entry then return nil end

	local kind, id = entry.kind, entry.id
	if kind == "spell" then return call(api(C_Spell, "GetSpellTexture"), id) end
	if kind == "item" then return call(api(C_Item, "GetItemIconByID", "GetItemIcon"), id) end
	if kind == "macro" and GetMacroInfo then
		local now = S.Macro(entry)
		return now and select(2, GetMacroInfo(now)) or nil
	end
	if kind == "action" then return call(api(C_ActionBar, "GetActionTexture"), id) end
end

-- A book entry (Actions.lua) as a slot-free entry. Go actions: their character macro, made or refreshed now (out of combat).
function S.FromBook(entry)
	if not entry then return nil end

	local spell = entry.spell
	if spell then return { kind = "spell", id = spell, name = entry.name or spellName(spell), max = entry.max and true or nil } end
	if entry.item then return { kind = "item", id = entry.item } end
	if entry.macro then return S.MacroEntry(entry.macro, entry.index) end
	local go = entry.entry and ns.GoActions and ns.GoActions.EnsureMacro(entry.entry, entry.icon)
	if go then return { kind = "macro", id = go } end
end

-- What the cursor holds, as an entry; a mount (Collections) as its spell. nil for anything a button can't hold (money, an
-- equipment set).
function S.FromCursor()
	local kind, a, _, c = GetCursorInfo()
	if kind == "spell" then
		local id = c or a
		return { kind = "spell", id = id, name = spellName(id) }
	end
	if kind == "item" then return { kind = "item", id = a } end
	if kind == "macro" and GetMacroInfo then
		local name = GetMacroInfo(a)
		return name and S.MacroEntry(name, a) or nil
	end
	if kind == "mount" then return mountEntry(a) end
end

-- One-time migration read (the wheel's and quick buttons' old slots): what an action slot holds, as an entry. maxName: the slot
-- was placed as Max Rank (Actions.MaxSlots). A mount becomes its spell; anything else no button can hold (a flyout, an
-- equipment set) is nil.
function S.FromSlot(slot, maxName)
	local kind, id = GetActionInfo(slot)
	if kind == "spell" then return { kind = "spell", id = id, name = spellName(id), max = maxName and true or nil } end
	if kind == "item" then return { kind = "item", id = id } end
	if kind == "macro" then
		local name = GetMacroInfo(id)
		return name and S.MacroEntry(name, id) or nil
	end
	if kind == "summonmount" then return mountEntry(id) end
end

-- The action bars have loaded: before that every slot reads empty, and a migration would keep nothing.
function S.BarsLoaded()
	for slot = 1, 120 do if HasAction(slot) then return true end end

	return false
end

-- Picks the entry up onto the cursor, for a drop on an action slot (a wheel slot).
function S.Pickup(entry)
	if not entry or InCombatLockdown() then return end

	local kind, id = entry.kind, entry.id
	if kind == "spell" then pcall(api(C_Spell, "PickupSpell"), id)
	elseif kind == "item" then pcall(api(C_Item, "PickupItem"), id)
	elseif kind == "macro" and S.Macro(entry) then pcall(PickupMacro, S.Macro(entry)) end
end

local function paintCooldown(button, start, duration, object)
	local cd = button.fgCooldown
	if not cd then return end
	if object and cd.SetCooldownFromDurationObject then return cd:SetCooldownFromDurationObject(object, true) end
	if object == false then return cd:Clear() end

	ns.Slot.SetCooldown(cd, start, duration)
end

local WHITE = { 1, 1, 1 }
local function tint(button, colour)
	local c = colour or WHITE
	button.icon:SetVertexColor(c[1], c[2], c[3])
end

-- Usable / no mana: a secret answer keeps the last plain one's tint.
local function paintUsable(button, usable, noMana)
	if not secret(usable, noMana) then button.fgTint = noMana and NO_MANA or not usable and UNUSABLE or nil end
	tint(button, button.fgTint)
end

-- A count over 1 shows; a secret one keeps the last text.
local function paintCount(button, count)
	if secret(count) then return end

	button.fgCount:SetText((count or 0) > 1 and count or "")
end

-- Current (the ring, or the template's checked art on an action button: a CheckButton click would toggle it otherwise).
-- A secret answer keeps the last.
local function current(button, on)
	if secret(on) then return end
	if button.SetChecked and button.fgAction then return button:SetChecked(not not on) end

	ns.Slot.Selected(button, on)
end

-- ActionButton_UpdateFlash: an attack or auto-repeat spell blinks while it runs. nil: an answer was secret, the flash stays.
local function flashOn(entry, spell)
	local attack, now, repeating
	if entry.kind == "action" then
		local id = entry.id
		attack, now, repeating = call(IsAttackAction, id), call(IsCurrentAction, id), call(IsAutoRepeatAction, id)
	else
		local name = spell and spellName(spell)
		if not name or secret(name) then return false end

		attack, now, repeating = call(IsAttackSpell, name), call(api(C_Spell, "IsCurrentSpell"), spell), call(IsAutoRepeatSpell, name)
	end
	if secret(attack, now, repeating) then return nil end

	return not not (repeating or attack and now)
end

local function paintAction(button, slot)
	local bar = C_ActionBar or {}
	paintCooldown(button, timed(api(bar, "GetActionCooldown"), bar.GetActionCooldownDuration, slot))
	paintUsable(button, call(api(bar, "IsUsableAction"), slot))
	current(button, call(api(bar, "IsCurrentAction"), slot))
	-- GetActionDisplayCount (as LibActionButton): the client's own text, secret or not, straight to the widget.
	if bar.GetActionDisplayCount then return button.fgCount:SetText(bar.GetActionDisplayCount(slot)) end

	paintCount(button, call(api(bar, "GetActionCount"), slot))
end

-- Everything but range, from the entry. button.fgAfter(button) runs last (the wheel's empty-slot fade).
function S.Update(button)
	local entry = button.fgEntry
	button.icon:SetTexture(S.Icon(entry))
	ns.Slot.Empty(button, not entry)
	if button.fgName then button.fgName:SetText(entry and entry.kind == "macro" and entry.id or "") end
	local kind, id = entry and entry.kind, entry and entry.id
	if kind ~= "action" and kind ~= "item" then button.fgCount:SetText("") end
	if not entry then
		paintCooldown(button)
		current(button, false)
		ns.Slot.Flash(button, false)
		button.fgTint = nil
		tint(button)
	else
		local spell = spellOf(entry)
		if kind == "action" then
			paintAction(button, id)
		elseif spell then
			paintCooldown(button, spellCooldown(spell))
			paintUsable(button, call(api(C_Spell, "IsSpellUsable", "IsUsableSpell"), spell))
			current(button, call(api(C_Spell, "IsCurrentSpell"), spell))
		elseif kind == "item" then
			local start, duration = call(api(C_Container, "GetItemCooldown"), id)
			paintCooldown(button, start, duration)
			local count = call(api(C_Item, "GetItemCount"), id)
			paintCount(button, count)
			if secret(count) then paintUsable(button, count, count) else paintUsable(button, (count or 0) > 0, false) end
			current(button, false)
		else
			paintCooldown(button)
			button.fgTint = nil
			tint(button)
			current(button, false)
		end
		local flash = flashOn(entry, spell)
		if flash ~= nil then ns.Slot.Flash(button, flash) end
	end
	if button.fgAfter then button.fgAfter(button) end
end

-- In range of the target or not; nil without a target or a range. Secret values read as nil.
local function inRange(entry)
	local target = UnitExists("target")
	if not entry or secret(target) or not target then return nil end

	local kind, id = entry.kind, entry.id
	local spell, out = spellOf(entry), nil
	if kind == "action" then
		out = call(api(C_ActionBar, "IsActionInRange"), id)
	elseif spell then
		out = call(api(C_Spell, "IsSpellInRange"), spell, "target")
	elseif kind == "item" then
		out = call(api(C_Item, "IsItemInRange"), id, "target")
	end
	if ns.Slot.Secret(out) then return nil end
	if out == 0 then return false end
	if out == 1 then return true end

	return out
end

-- Out of range: an action button's native dot shows red, a plain button's icon goes red. Only out of range: the gamepad
-- crossbar shows no grey in-range dot (its HotKey is a button glyph), so neither do we. The dot is the HotKey; Blizzard's
-- indicator only shows it while its text is RANGE_INDICATOR, which an action slot used to set.
function S.Range(button)
	local range = inRange(button.fgEntry)
	local dot = button.fgAction and button.HotKey
	if dot and ActionButton_UpdateRangeIndicator then
		if RANGE_INDICATOR and dot:GetText() ~= RANGE_INDICATOR then dot:SetText(RANGE_INDICATOR) end
		return ActionButton_UpdateRangeIndicator(button, range == false, false)
	end
	if range == false then
		button.fgOutOfRange = true
		tint(button, OUT)
	elseif button.fgOutOfRange then
		button.fgOutOfRange = nil
		tint(button, button.fgTint)
	end
end

-- Sets (or with nil clears) what the button does. Out of combat only: false in combat, nothing changed.
function S.Set(button, entry)
	if InCombatLockdown() then return false end

	local attrs = S.Attributes(entry)
	for _, key in ipairs(KEYS) do button:SetAttribute(key, attrs[key]) end
	S.Show(button, entry)

	return true
end

-- What the button shows and glows for (its attributes are its owner's: S.Set, or the wheel's page snippet).
function S.Show(button, entry)
	button.fgEntry = entry
	S.Glow(button, S.Overlayed(spellOf(entry)))
	S.Update(button)
	S.Range(button)
end

function S.Clear(button) return S.Set(button, nil) end

function S.Get(button) return button.fgEntry end

-- A native cursor drop (OnReceiveDrag, or a click while holding something): the button takes it, the cursor is let go. The
-- owner's onSet(button, entry) stores it. In combat, refused with the client's own message.
local function receive(button)
	local book = ns.Book and ns.Book.DragEntry and ns.Book.DragEntry()
	local entry = GetCursorInfo() and (book and S.FromBook(book) or S.FromCursor())
	if not entry then return false end
	if InCombatLockdown() then return UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT or "", 1, 0.1, 0.1) end

	ClearCursor()
	if button.fgOnSet then button.fgOnSet(button, entry) else S.Set(button, entry) end

	return true
end
S.Receive = receive

local function tooltip(button)
	local entry = button.fgEntry
	if not entry then return false end

	local kind, id = entry.kind, entry.id
	if kind == "spell" then GameTooltip:SetSpellByID(id)
	elseif kind == "item" then GameTooltip:SetItemByID(id)
	else GameTooltip:SetText(tostring(id)) end
end

local function hideTip(button) if GameTooltip:IsOwned(button) then GameTooltip:Hide() end end

-- A tooltip on the hold only. The app turns a still finger held 450 ms into a right click (GestureReducer.kt) and sends the
-- tap's left click at release, so a tap casts with no tooltip and a hold shows one with no cast (right clicks are never
-- registered). A left press, a leave (the app parks the cursor at release after a hold) or a drag hides it. fill(button)
-- fills GameTooltip; false: nothing to show. Placed over the chat (Hud.lua ns.TipPlace).
function S.HoldTip(button, fill)
	button:HookScript("OnMouseDown", function(self, mouse)
		if mouse ~= "RightButton" then return hideTip(self) end

		GameTooltip:SetOwner(self, "ANCHOR_NONE")
		if ns.TipPlace then ns.TipPlace(GameTooltip) end
		if fill(self) == false then return GameTooltip:Hide() end

		GameTooltip:Show()
	end)
	button:HookScript("OnLeave", hideTip)
	button:HookScript("OnDragStart", hideTip)
end

-- LibActionButton's cast frame wiring: a hidden cast clears the reticle, the end burst's finish hides the cast frame.
local function wireCast(button)
	local anim = button.SpellCastAnimFrame
	if not anim then return end

	anim:SetScript("OnHide", function() local reticle = button.TargetReticleAnimFrame if reticle then reticle:Hide() end end)
	local finish = anim.EndBurst and anim.EndBurst.FinishCastAnim
	if finish then finish:SetScript("OnFinished", function() anim:Hide() button.fgCast = nil end) end
end

-- Tap casts, swipe or drag never does. The app (GestureReducer.kt) sends no button down while the finger rests: a tap's down
-- and up come together at release, but a finger that travels past the 10 dp slop gets its down then, at the touch-down point,
-- and the drag follows. A button acting on that down cast under every swipe and lift. So it acts on the release only, whatever
-- ActionButtonUseKeyDown (our Cast on press) says: a swipe's release lands on another button (no down there) or after the
-- drag started (no click), and the long-press tooltip is a right click, which these never register.
function S.Release(button)
	button:RegisterForClicks("LeftButtonUp")
	button:SetAttribute("useOnKeyDown", false)
end

-- A slot-free button: our circle slot (ns.Slot), a cooldown, a count; left release only (a held finger is the tooltip).
-- onSet(button, entry): the owner keeps its data in step with a native drop. action: ActionButtonTemplate's art and effects.
function S.Make(name, parent, onSet, action)
	local Slot = ns.Slot
	local button
	if action then
		button = CreateFrame("CheckButton", name, parent, ACTION_TEMPLATE)
		Slot.SkinAction(button)
		local overlay = button.TextOverlayContainer
		button.fgCooldown, button.fgCount = button.cooldown, button.Count or (overlay and overlay.Count)
		button.fgName, button.fgAction = button.Name, true
		wireCast(button)
	else
		button = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
		local s = Slot.Skin(button)
		button.icon = s.icon
		button.fgCooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		Slot.Cooldown(button, button.fgCooldown, MASK_INSET, true)
		button.fgCount = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		button.fgCount:SetPoint("BOTTOMRIGHT", s.box, "BOTTOMRIGHT", -5, 5)
	end
	S.Release(button)
	button:RegisterForDrag("LeftButton")
	button.fgOnSet = onSet
	button:SetScript("OnReceiveDrag", receive)
	-- A drop or a tap on a wheel slot with the touch book open edits that slot. Suppress casting for this click only.
	button:SetScript("PreClick", function(self, mouse)
		if InCombatLockdown() then return end
		if GetCursorInfo() then
			if not receive(self) then return end
		elseif not (mouse == "LeftButton" and self.fwtIndex and ns.Book and ns.Book.ChooseSlot(self)) then
			return
		end

		self.fgDropped = true
		self:SetAttribute("type", nil)
	end)
	button:HookScript("PostClick", function(self)
		S.Update(self)
		if not self.fgDropped then return end

		self.fgDropped = nil
		if not InCombatLockdown() then self:SetAttribute("type", S.Attributes(self.fgEntry).type) end
	end)
	-- Our own enter and leave, replacing ActionButtonTemplate's (Blizzard's tooltip at touch-down): the press look only.
	button:SetScript("OnEnter", function(self) Slot.Press(self, true) end)
	button:SetScript("OnLeave", function(self) Slot.Press(self, false) end)
	S.HoldTip(button, tooltip)
	S.Update(button)
	S.buttons[#S.buttons + 1] = button

	return button
end

-- Proc glow ---------------------------------------------------------------------------------------------------------------------
-- Spells the client says glow now (SPELL_ACTIVATION_OVERLAY_GLOW_SHOW / _HIDE), by name: any rank of a proc spell glows.
local overlayed = {}

function S.Overlayed(spell)
	local name = spell and spellName(spell)
	if not name or secret(name) then return false end
	if overlayed[name] then return true end

	local on = call(api(C_SpellActivationOverlay, "IsSpellOverlayed", "IsSpellOverlayed"), spell)
	return not secret(on) and not not on
end

local function alertOf(button)
	local alert = button.fgAlert
	if alert ~= nil then return alert or nil end

	for _, template in ipairs(ALERT_TEMPLATES) do
		local ok, made = pcall(CreateFrame, "Frame", nil, button, template)
		if ok and made then
			alert = made
			break
		end
	end
	button.fgAlert = alert or false
	if not alert then return nil end

	alert:SetPoint("CENTER", button, "CENTER", 0, 0)
	alert:Hide()
	return alert
end

-- ActionButtonSpellAlertManager:ShowAlert / HideAlert (or ActionButton_ShowOverlayGlow) done on our own alert frame: 1.4x the
-- button, the start animation (its OnFinished starts the loop, as the template says), stopped and hidden on hide.
function S.Glow(button, on)
	if not button.fgAction then return end
	if not on and not button.fgGlow then return end

	local alert = alertOf(button)
	if not alert then return end
	if not on then
		button.fgGlow = nil
		for _, key in ipairs({ "ProcStartAnim", "ProcLoop", "animIn", "animOut" }) do
			local anim = alert[key]
			if anim and anim.Stop then anim:Stop() end
		end
		return alert:Hide()
	end
	if button.fgGlow then return end

	button.fgGlow = true
	local d = button:GetWidth() * ALERT_SCALE
	alert:SetSize(d, d)
	alert:Show()
	local start = alert.ProcStartAnim or alert.animIn
	if start then start:Play() end
end

-- Buttons whose spell has this name (any rank). A secret spell (an event in combat) lights nothing.
local function eachWithSpell(spell, fn, ...)
	if secret(spell) then return end

	local name = spell and spellName(spell)
	if not name or secret(name) then return end

	for _, button in ipairs(S.buttons) do
		local own = spellOf(button.fgEntry)
		if own and (own == spell or spellName(own) == name) then fn(button, ...) end
	end
end

ns.Listen("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", function(spell)
	if secret(spell) then return end

	local name = spell and spellName(spell)
	if name then overlayed[name] = true end
	eachWithSpell(spell, S.Glow, true)
end)
ns.Listen("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", function(spell)
	if secret(spell) then return end

	local name = spell and spellName(spell)
	if name then overlayed[name] = nil end
	eachWithSpell(spell, S.Glow, false)
end)

-- Cast art -----------------------------------------------------------------------------------------------------------------------
-- LibActionButton's SpellVFX on ActionButtonTemplate's own child frames: the cast fill (Setup with the cast type), its end burst
-- (FinishAnimAndPlayBurst) on success, the interrupt flash, the AOE reticle while the spell waits for a target.
local CAST = _G.ActionButtonCastType or { Cast = 1, Channel = 2 }

local function hideFrame(frame) if frame and frame:IsShown() then frame:Hide() end end

local function playCast(button, kind)
	local anim = button.SpellCastAnimFrame
	if not (anim and anim.Setup) then return end

	hideFrame(button.TargetReticleAnimFrame)
	hideFrame(button.InterruptDisplay)
	button.fgCast = kind
	pcall(anim.Setup, anim, kind)
end

local function stopCast(button, force, kind)
	hideFrame(button.TargetReticleAnimFrame)
	local anim = button.SpellCastAnimFrame
	if not (anim and button.fgCast == kind) then return end

	button.fgCast = nil
	local fill = anim.Fill and anim.Fill.CastingAnim
	if force then return anim:Hide() end
	if fill and fill:IsPlaying() and anim.FinishAnimAndPlayBurst then pcall(anim.FinishAnimAndPlayBurst, anim) end
end

local function interrupted(button)
	stopCast(button, true, button.fgCast)
	local display = button.InterruptDisplay
	if not display then return end

	hideFrame(display)
	display:Show()
end

local function reticle(button, on)
	local frame = button.TargetReticleAnimFrame
	if not frame then return end
	if not on then return hideFrame(frame) end

	hideFrame(button.InterruptDisplay)
	if frame.Setup then pcall(frame.Setup, frame) end
end

local CASTS = {
	UNIT_SPELLCAST_START = { playCast, CAST.Cast },
	UNIT_SPELLCAST_CHANNEL_START = { playCast, CAST.Channel },
	UNIT_SPELLCAST_STOP = { stopCast, true, CAST.Cast },
	UNIT_SPELLCAST_SUCCEEDED = { stopCast, false, CAST.Cast },
	UNIT_SPELLCAST_CHANNEL_STOP = { stopCast, false, CAST.Channel },
	UNIT_SPELLCAST_INTERRUPTED = { interrupted },
	UNIT_SPELLCAST_RETICLE_TARGET = { reticle, true },
	UNIT_SPELLCAST_RETICLE_CLEAR = { reticle, false },
}
for event, how in pairs(CASTS) do
	ns.Listen(event, function(unit, _, spell)
		if secret(unit) or unit ~= "player" then return end

		eachWithSpell(spell, function(button) if button.fgAction then how[1](button, how[2], how[3]) end end)
	end)
end

local dirty = false
local function updateAll()
	dirty = false
	for _, button in ipairs(S.buttons) do
		if button:IsVisible() then
			S.Update(button)
			S.Range(button)
		end
	end
end
S.UpdateAll = updateAll

local function updateRangeAll()
	for _, button in ipairs(S.buttons) do
		if button:IsVisible() then S.Range(button) end
	end
end

local function queueUpdateAll() dirty = true end

-- The macros changed (or have loaded): every entry is matched again. FWT_MACROS: the owners do the ones not on a button here.
local function syncMacros()
	macros = nil
	live = setmetatable({}, { __mode = "k" })
	for _, button in ipairs(S.buttons) do
		local entry = button.fgEntry
		if entry and entry.kind == "macro" then
			-- Only this one: Edit Mode and a dropping click clear "type" for a while.
			button:SetAttribute("macro", S.Macro(entry))
			S.Show(button, entry)
		end
	end
	ns.Fire("FWT_MACROS")
end
for _, event in ipairs({ "UPDATE_MACROS", "PLAYER_ENTERING_WORLD" }) do
	ns.Listen(event, function() ns.AfterCombat("slotless:macros", syncMacros) end)
end

local SYNC_EVENTS = { "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "UPDATE_MACROS", "PLAYER_TARGET_CHANGED" }
for _, event in ipairs(SYNC_EVENTS) do
	ns.Listen(event, updateAll)
end

local COALESCED_EVENTS = { "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "BAG_UPDATE",
	"CURRENT_SPELL_CAST_CHANGED", "ACTIONBAR_UPDATE_STATE",
	"START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL", "PLAYER_ENTER_COMBAT", "PLAYER_LEAVE_COMBAT", "PLAYER_SOFT_ENEMY_CHANGED",
	"ACTIONBAR_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_USABLE" }
for _, event in ipairs(COALESCED_EVENTS) do
	ns.Listen(event, queueUpdateAll)
end
ns.Listen("UNIT_POWER_FREQUENT", function(unit) if unit == "player" then queueUpdateAll() end end)

local since = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, dt)
	since = since + (dt or 0)
	if dirty then
		since = 0
		return updateAll()
	end
	if since < RANGE_POLL then return end

	since = 0
	updateRangeAll()
end)
