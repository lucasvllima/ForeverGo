-- Run from the repo root: lua app/src/test/lua/wheel_spec.lua
dofile("app/src/test/lua/guard.lua")
local ADDON = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local combat, cursor, modified, fighting = false, nil, false, false
local slotsWithAction = {}
local bars = { vehicle = false, override = false, temp = false, bonus = false, page = 1, bonusIndex = 7 }
local drivers, driverCalls = {}, 0
local envs = {}

-- Restricted environment: only what the snippets may call.
local API = {
	tonumber = tonumber, abs = math.abs,
	HasVehicleActionBar = function() return bars.vehicle end, GetVehicleBarIndex = function() return 12 end,
	HasOverrideActionBar = function() return bars.override end, GetOverrideBarIndex = function() return 14 end,
	HasTempShapeshiftActionBar = function() return bars.temp end, GetTempShapeshiftBarIndex = function() return 13 end,
	HasBonusActionBar = function() return bars.bonus end, GetBonusBarIndex = function() return bars.bonusIndex end,
	GetActionBarPage = function() return bars.page end,
	IsModifiedClick = function(name) return name == "PICKUPACTION" and modified end,
	PlayerInCombat = function() return fighting end, HasAction = function(slot) return slotsWithAction[slot] end,
}

local function run(header, body, signature, ...)
	local env = envs[header]
	if not env then
		env = setmetatable({ owner = header }, { __index = API })
		envs[header] = env
	end
	local chunk = assert(load("local " .. signature .. " = ...\n" .. body, "snippet", "t", env))
	return chunk(...)
end

local function noop() end
local Frame = {}
-- Unknown methods (capitalised) are no-ops; unknown fields read nil, as on a real frame.
local function region(kind) return setmetatable({ kind = kind, alpha = 1 }, { __index = function(_, k) return Frame[k] or (type(k) == "string" and k:match("^%u") and noop or nil) end }) end

function Frame:SetAlpha(a) self.alpha = a end
function Frame:EnableMouse(v) self.mouse = v end
function Frame:GetAlpha() return self.alpha end
function Frame:SetToAlpha(a) self.toAlpha = a end
function Frame:CreateTexture() return region("Texture") end
function Frame:CreateMaskTexture() return region("MaskTexture") end
function Frame:CreateAnimationGroup() local group = region("AnimationGroup") group.owner = self return group end
function Frame:SetAtlas(atlas) self.atlas = atlas end
function Frame:SetColorTexture(...) self.color = { ... } end
function Frame:GetFont() return "Fonts\\ARIALN.TTF", 10, "OUTLINE" end
function Frame:SetFont(font, size, flags) self.font = { font, size, flags } end
function Frame:IsMouseOver() return rawget(self, "over") end
function Frame:GetObjectType() return self.kind end
function Frame:SetFrameStrata(strata) self.strata = strata end
function Frame:SetTexture(texture) self.texture = texture end
function Frame:Play() self.played = (rawget(self, "played") or 0) + 1; self.playing = true end
function Frame:SetDegrees(d) self.degrees = d end
function Frame:SetID(id) self.id = id end
function Frame:GetID() return self.id or 0 end
function Frame:GetAttribute(name) return self.attrs[name] end
function Frame:SetFrameRef(label, frame) self.refs[label] = frame end
function Frame:GetFrameRef(label) return self.refs[label] end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:IsShown() return self.shown end
function Frame:IsVisible() return self.shown ~= false end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetHitRectInsets(l, r, t, b)
	assert(not combat, "no touch area changes in combat")
	self.hit = { l, r, t, b }
end
function Frame:SetPoint(...)
	self.point = { ... }
	local pts = rawget(self, "pts") or {}
	pts[#pts + 1] = { ... }
	self.pts = pts
end
function Frame:ClearAllPoints() self.pts = {} end
function Frame:SetShown(v) self.shown = not not v end
function Frame:AddMaskTexture(m) self.masks = rawget(self, "masks") or {} table.insert(self.masks, m) end
function Frame:SetSwipeColor(...) self.swipe = { ... } end
function Frame:SetSwipeTexture(t) self.swipeTexture = t end
function Frame:SetVertexColor(...) self.vertex = { ... } end
function Frame:GetWidth() return self.w or 0 end
function Frame:SetScale(s) self.scale = s end
function Frame:WrapScript(frame, script, body) frame.wraps[script] = body end
SecureHandlerSetFrameRef = Frame.SetFrameRef
function SecureHandlerWrapScript(frame, script, owner, body)
	assert(frame == owner, "press and drag share the same secure slot environment")
	owner:WrapScript(frame, script, body)
end
function Frame:HookScript(script, fn)
	local old = self.hooks[script]
	self.hooks[script] = old and function(...) old(...) fn(...) end or fn
end
function Frame:GetMousePosition() return rawget(self, "mouseX"), rawget(self, "mouseY") end
function Frame:IsProtected() return self.protected end
function Frame:RegisterForClicks(...) self.clicks = { ... } end
function Frame:SetOffset(x, y) self.offset = { x, y } end
function Frame:SetScript(script, fn) self.scripts = rawget(self, "scripts") or {}; self.scripts[script] = fn end
function Frame:SetDrawBling(on) self.bling = on end
function Frame:SetJustifyH(j) self.justify = j end
function Frame:SetAllPoints(to) self.pts = { { "ALL", to } } end
function Frame:Stop() self.playing = false end
function Frame:SetLooping(l) self.looping = l end
function Frame:SetDuration(d) self.duration = d end
function Frame:SetFromAlpha(a) self.fromAlpha = a end
function Frame:Execute(body) run(self, body, "self", self) end
function Frame:SetChecked(on) self.checked = on end
function Frame:IsPlaying() return rawget(self, "playing") end
function Frame:CreateAnimation(kind) local a = region("Animation") a.animKind = kind local list = rawget(self, "anims") or {} list[#list + 1] = a self.anims = list return a end

function Frame:SetAttribute(name, value)
	if combat and self.protected then error("protected attribute in combat: " .. name) end

	self.attrs[name] = value
	local state = name:match("^state%-(.+)")
	local body = state and self.attrs["_onstate-" .. state]
	if body then run(self, body, "self, stateid, newstate", self, state, value) end
	if self.onAttribute then self:onAttribute(name, value) end
	if self.hooks.OnAttributeChanged then self.hooks.OnAttributeChanged(self, name, value) end
end

-- Snippet code runs as restricted: its SetAttribute calls are allowed in combat.
local function restricted(fn, ...)
	local was = combat
	combat = false
	local out = { fn(...) }
	combat = was
	return table.unpack(out)
end

local function actionButton(self)
	for _, key in ipairs({ "icon", "IconMask", "cooldown", "chargeCooldown", "lossOfControlCooldown", "Count", "HotKey", "Name", "NormalTexture",
		"PushedTexture", "HighlightTexture", "CheckedTexture", "SpellHighlightTexture", "NewActionTexture", "Flash", "Border", "SlotArt", "SlotBackground" }) do
		self[key] = region("Region")
	end
	local anim = region("Frame")
	anim.Fill, anim.EndBurst = region("Frame"), region("Frame")
	for _, key in ipairs({ "FillMask", "InnerGlowTexture", "CastFill" }) do anim.Fill[key] = region("Texture") end
	anim.Fill.CastingAnim = region("AnimationGroup")
	anim.Fill.CastingAnim.CastFillTranslation = region("Animation")
	for _, key in ipairs({ "EndMask", "GlowRing" }) do anim.EndBurst[key] = region("Texture") end
	anim.SetupAnimAtlases = function() end
	anim.Setup = function(a, kind) a.setup = kind; a.shown = true; a.Fill.CastingAnim.playing = true end
	anim.FinishAnimAndPlayBurst = function(a) a.burst = true; a.Fill.CastingAnim.playing = false end
	anim.EndBurst.FinishCastAnim = region("AnimationGroup")
	self.SpellCastAnimFrame = anim
	self.CooldownFlash = region("Frame")
	local interrupt = region("Frame")
	interrupt.Base, interrupt.Highlight = region("Frame"), region("Frame")
	interrupt.Base.Base = region("Texture")
	interrupt.Highlight.HighlightTexture, interrupt.Highlight.Mask = region("Texture"), region("MaskTexture")
	interrupt.Highlight.AnimIn = region("AnimationGroup")
	interrupt.Highlight.AnimIn.Translation = region("Animation")
	self.InterruptDisplay = interrupt
	local reticle = region("Frame")
	reticle.Base, reticle.Highlight, reticle.Mask = region("Texture"), region("Texture"), region("MaskTexture")
	reticle.Setup = function(r) r.shown = true end
	self.TargetReticleAnimFrame = reticle
	local autocast = region("Frame")
	autocast.Corners, autocast.Mask, autocast.Shine = region("Texture"), region("MaskTexture"), region("Texture")
	self.AutoCastOverlay = autocast
	self.UpdateUsable = function(b) b.usableReads = (rawget(b, "usableReads") or 0) + 1 end
	self.Update = function() end
	function self:onAttribute(name, value)
		if name ~= "action" then return end

		self.action = value
		self:Update()
	end
end

local created = {}
function CreateFrame(kind, name, parent, template)
	local frame = region(kind)
	frame.name, frame.parent, frame.template = name, parent, template or ""
	frame.attrs, frame.refs, frame.wraps, frame.hooks, frame.shown = {}, {}, {}, {}, true
	frame.protected = frame.template:find("Secure") ~= nil
	if frame.template:find("ActionButtonTemplate") then actionButton(frame) end
	if frame.template == "ActionButtonSpellAlertTemplate" then frame.ProcStartAnim, frame.ProcLoop = region("AnimationGroup"), region("AnimationGroup") end
	if name then created[name] = frame end
	return frame
end

function hooksecurefunc(t, key, fn)
	local old = t[key]
	t[key] = function(...) old(...) fn(...) end
end

function RegisterStateDriver(frame, state, condition)
	if combat then error("state driver in combat") end
	drivers[frame] = drivers[frame] or {}
	drivers[frame][state] = condition
	driverCalls = driverCalls + 1
end

function UnregisterStateDriver(frame, state)
	if combat then error("state driver in combat") end
	if drivers[frame] then drivers[frame][state] = nil end
end

InCombatLockdown = function() return combat end
local rangeOf, rangeOn = {}, {}
C_ActionBar = {
	HasAction = function(slot) return slotsWithAction[slot] end, IsActionInRange = function(slot) return rangeOf[slot] end,
	EnableActionRangeCheck = function(slot, on) rangeOn[slot] = on end,
}
-- Spells: id -> name (ranks share one), usable, in range of the target.
local spellNames, spellRange = { [772] = "Rend", [6546] = "Rend", [7384] = "Overpower", [6603] = "Attack" }, {}
C_Spell = {
	GetSpellTexture = function() return "attack-icon" end, GetSpellName = function(id) return spellNames[id] or "Spell " .. tostring(id) end,
	IsSpellUsable = function() return true, false end, IsCurrentSpell = function() return false end,
	IsSpellInRange = function(id) return spellRange[id] end,
}
HasAction = function(slot) return slotsWithAction[slot] end
-- The old slots, for the migration: slot -> { kind, id }.
local oldSlots = {}
GetActionInfo = function(slot) local a = oldSlots[slot] if a then return a[1], a[2] end end
GetMacroInfo = function(id) return id == 3 and "Charge macro" or nil end
C_Item = { GetItemIconByID = function() return "item-icon" end, GetItemCount = function() return 1 end }
C_Container = { GetItemCooldown = function() return 0, 0 end }
GameTooltip = region("Frame")
GetCursorInfo = function() return cursor end
GetCVarBool = function() return true end
UnitExists = function() return false end
GetInventoryItemTexture = function() return "weapon-icon" end
-- Secret values: a sentinel table the client would refuse to compare.
local SECRET = setmetatable({}, { __eq = function() error("secret compared") end })
issecretvalue = function(v) return v == nil and false or rawequal(v, SECRET) end
-- Blizzard's ActionButton_UpdateRangeIndicator on a HotKey whose text is RANGE_INDICATOR (no key bound).
local GREY, RED = "grey", "red"
ActionButton_UpdateRangeIndicator = function(button, checksRange, inRange)
	local hotkey = button.HotKey
	hotkey.shown = not not checksRange
	if checksRange then hotkey.color = inRange and GREY or RED end
end
UIParent = region("Frame")
-- Every gamepad slot atlas exists on this client (C_Texture.GetAtlasInfo answers a table).
local missingAtlas = {}
C_Texture = { GetAtlasInfo = function(name) if not missingAtlas[name] then return { width = 64, height = 64 } end end }

local handlers, waiting, fired, element = {}, {}, {}, nil
local elements = {}
local flags = { wheel = true, wheelFold = true, wheelRow3Hide = false, wheelEmptyFade = true }
local dirtyCount = 0
local ns = {
	Dirty = function(on) if on then dirtyCount = dirtyCount + 1 end end,
	app = {},
	Secure = CreateFrame("Frame", "ForeverywhereTouchSecure", nil, "SecureHandlerStateTemplate"),
	char = { page = 3, layout = {} },
	Dp = function(v) return v * 2 end,
	Screen = function() return 1664, 768 end,
}
function ns.Get(key) return flags[key] end
function ns.On(key) return not not flags[key] end
function ns.Listen(event, fn) handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn) end
function ns.Fire(event, ...) fired[#fired + 1] = { event, ... }; for _, fn in ipairs(handlers[event] or {}) do fn(...) end end
function ns.AfterCombat(key, fn) if combat then waiting[key] = fn else fn() end end
function ns.Element(def)
	elements[def.id] = def
	if def.id == "wheel" then element = def end
	return def
end
function ns.Place(id)
	local def = elements[id or "wheel"]
	if not def then return nil end
	local out = {}
	for k, v in pairs(ns.char.layout[def.id] or def.default) do out[k] = v end
	return out
end
-- Core applies a fired layout out of combat.
ns.Listen("FWT_LAYOUT", function(id) local def = elements[id] if def and def.id ~= "wheel" then ns.AfterCombat("layout:" .. id, function() def.apply(ns.Place(id)) end) end end)
local function regen() combat = false; local jobs = waiting; waiting = {}; for _, fn in pairs(jobs) do fn() end end

ForeverGoUI = ns

ForeverGoUI = ns
assert(loadfile(TOUCH .. "Slotless.lua"))("ForeverGo", ns)
ForeverGoUI = ns
assert(loadfile(TOUCH .. "Wheel.lua"))("ForeverGo", ns)
local W = ns.Wheel
local header, buttons, dots, main = W.header, W.buttons, W.dots, W.main

-- Geometry: 12 slots in the left-to-top quarter, finger pitch on both arcs, arcs apart, all inside the 200 dp box.
local dp1 = function(v) return v end
local spec = W.Layout(W.GEO, dp1)
-- Enemy and Friend sit the same edge-to-edge distance from their nearest wheel slot, and Enemy clears main and Clear by >= 4 dp.
local function nearestGap(kind)
	local t, best = spec[kind], math.huge
	for _, slot in ipairs(spec.slots) do
		best = math.min(best, math.sqrt((t.x - slot.x) ^ 2 + (t.y - slot.y) ^ 2) - (t.size + slot.size) / 2)
	end
	return best
end
local function gapTo(kind, other) local a, b = spec[kind], spec[other] return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) - (a.size + b.size) / 2 end
assert(math.abs(nearestGap("enemy") - nearestGap("friend")) < 0.5, "enemy and friend gaps match")
assert(gapTo("enemy", "clear") >= 4 and gapTo("enemy", "main") >= 4, "enemy clears the main and Clear buttons")
local G = W.GEO
local cx, cy = spec.main.x, spec.main.y
assert(#spec.slots == 12 and #spec.dots == 4)
assert(spec.box <= 280, "wheel box within 280 dp")
local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
for i, s in ipairs(spec.slots) do
	local half = s.size / 2
	-- Lasthavens span: each arc runs from a little below left (~155°) to just right of up (~304°), y down.
	local deg = math.deg(math.atan(-(s.y - cy), s.x - cx)) % 360
	assert(deg >= 150 and deg <= 305, "slot " .. i .. " on the left-to-top arc (" .. deg .. ")")
	assert(s.x - half >= 0 and s.x + half <= spec.box and s.y - half >= 0 and s.y + half <= spec.box, "slot " .. i .. " inside the box")
	assert(s.arc == (i <= 5 and "inner" or "outer"))
end
for i = 1, 11 do
	if i ~= 5 then assert(dist(spec.slots[i], spec.slots[i + 1]) >= G.slot, "pitch >= slot between " .. i .. " and " .. (i + 1)) end
end
assert(G.outer.r - G.inner.r >= G.slot, "arcs at least a slot apart")
assert(spec.slots[1].x < spec.slots[5].x and spec.slots[1].y < spec.slots[5].y, "inner runs left to top")
for p = 1, 3 do assert(dist(spec.dots[p], spec.dots[p + 1]) >= G.dotHit, "dot hit rects do not overlap") end
for _, d in ipairs(spec.dots) do
	local r = dist(d, spec.main)
	assert(r - d.hit / 2 >= G.main / 2 and r + d.hit / 2 <= G.inner.r - G.slot / 2, "dot between main and inner arc")
	assert(d.x < cx and d.y > cy, "dots up-left of main")
end
-- Corner layout: every disc stays on screen (box right/bottom edges are the screen's) and no two discs overlap.
do
	local discs = { spec.main, spec.enemy, spec.friend, spec.clear }
	for _, s in ipairs(spec.slots) do discs[#discs + 1] = s end
	for i, a in ipairs(discs) do
		assert(a.y - a.size / 2 >= 0 and a.x + a.size / 2 <= spec.box, "disc " .. i .. " on screen")
		for j = i + 1, #discs do
			local b = discs[j]
			assert(math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) >= (a.size + b.size) / 2, "discs " .. i .. " and " .. j .. " overlap")
		end
	end
end
-- Enemy up-right, Friend down-left, Clear down-right of the main button: 32 dp, 6 dp clear of every other disc and the screen edges.
local function near(a, b) return math.abs(a - b) < 1e-9 end
assert(near(spec.enemy.x - spec.main.x, 55) and near(spec.enemy.y - spec.main.y, 38), "enemy up-right of main")
assert(near(spec.friend.x - spec.main.x, -47) and near(spec.friend.y - spec.main.y, -52), "friend down-left of main")
assert(near(spec.clear.x - spec.main.x, 59 * math.cos(math.rad(45))) and near(spec.main.y - spec.clear.y, 59 * math.sin(math.rad(45))), "clear stays on r59 at 45")
do
	local jump = W.Jump()
	local jumpDisc = { x = spec.box - jump.x - jump.size / 2, y = jump.y + jump.size / 2, size = jump.size }
	local others = { spec.main, spec.clear, spec.enemy, spec.friend, jumpDisc }
	for _, s in ipairs(spec.slots) do others[#others + 1] = s end
	for _, kind in ipairs({ "enemy", "friend" }) do
		local t = spec[kind]
		assert(t.size == 32 and t.y - 16 >= 6 and spec.box - t.x - 16 >= 6, kind .. " 6 dp from the screen edges")
		for i, o in ipairs(others) do
			if o ~= t then assert(dist(t, o) - (t.size + o.size) / 2 >= 4, kind .. " 4 dp from disc " .. i) end
		end
	end
end
assert(dist(spec.clear, spec.enemy) >= 32 and dist(spec.clear, spec.friend) >= 32, "clear does not touch the target buttons")
-- Release only (Slotless.Release): ActionButtonUseKeyDown is overridden, so the up acts and a swipe off the button does not.
for kind, button in pairs(W.targets) do
	assert(#button.clicks == 1 and button.clicks[1] == "LeftButtonUp" and button.attrs.useOnKeyDown == false, kind .. " on release")
end
local clearMacro = W.targets.clear and W.targets.clear.attrs and W.targets.clear.attrs.macrotext
assert(clearMacro == nil or clearMacro:find("/cleartarget"), "clear stops and clears")
-- Both arcs span 173 -> 281 degrees.
assert(math.abs(spec.slots[1].y - spec.slots[6].y) < 1e-9, "first inner and first outer on one horizontal line")
assert(math.abs(spec.slots[5].x - spec.slots[12].x) < 1e-9, "last inner and last outer on one vertical line")
assert(spec.slots[5].deg - spec.slots[1].deg > 108, "inner row spread wider than the outer arc's span")
assert(math.abs(spec.slots[6].deg - 173) < 1e-9 and math.abs(spec.slots[12].deg - 281) < 1e-9, "outer 173 -> 281")
local spec2 = W.Layout(W.GEO, ns.Dp)
assert(math.abs(spec2.box - 2 * spec.box) < 1e-9 and math.abs(spec2.slots[7].x - 2 * spec.slots[7].x) < 1e-9, "dp scales everything")
assert(G.main == 64 and G.slot == 32, "main button is 64 dp, slots 32 dp")
-- Bigger slots keep the radii: every ring neighbour, the main button and the page dots stay >= 4 dp apart.
do
	local discs = { spec.main }
	for _, s in ipairs(spec.slots) do discs[#discs + 1] = s end
	for i, a in ipairs(discs) do
		for j = i + 1, #discs do
			local b = discs[j]
			assert(dist(a, b) - (a.size + b.size) / 2 >= 4 - 1e-9, "slots " .. i .. " and " .. j .. " 4 dp apart")
		end
		for p, d in ipairs(spec.dots) do
			assert(dist(a, d) - (a.size + G.dot) / 2 >= 4 - 1e-9, "disc " .. i .. " 4 dp from dot " .. p)
		end
	end
	assert(G.inner.r == 73 and G.outer.r == 125, "radii unchanged")
end
assert(G.insetX == 91 and G.insetY == 105, "main centre is Lasthavens' 91 / 105 dp")
local function insets(scale)
	local laid = W.Layout(W.GEO, function(v) return v * scale end)
	local discs = { laid.main, laid.enemy, laid.friend, laid.clear }
	for _, s in ipairs(laid.slots) do discs[#discs + 1] = s end
	for _, d in ipairs(laid.dots) do discs[#discs + 1] = { x = d.x, y = d.y, size = d.hit } end
	for _, a in ipairs(discs) do
		local right = (laid.box - (a.x + a.size / 2)) / scale
		local bottom = (a.y - a.size / 2) / scale
		assert(right + 1e-4 >= 10, "disc crosses the right inset (" .. right .. ")")
		assert(bottom + 1e-4 >= 10, "disc crosses the bottom inset (" .. bottom .. ")")
	end
end
insets(652 / 384)
insets(768 / 384)
local jump = W.Jump(W.GEO)
local kt = assert(io.open("app/src/main/java/app/gamenative/wow/touch/TouchLayoutStore.kt")):read("*a")
local jx, jy = kt:match('Placed%("key:JUMP", Anchor%.BOTTOMRIGHT, ([%d%.]+)f, ([%d%.]+)f%)')
assert(jx and math.abs(jump.x - tonumber(jx)) < 1e-6 and math.abs(jump.y - tonumber(jy)) < 1e-6 and jump.size == 42, "Jump matches TouchLayoutStore")
assert(jump.x >= 6 and jump.y >= 6, "Jump 6 dp inside the screen")
local ux, uy, us = kt:match('Placed%("key:USE", Anchor%.BOTTOMRIGHT, ([%d%.]+)f, ([%d%.]+)f, scale = ([%d%.]+)f')
local half = 19 * tonumber(us)
assert(math.abs(2 * half - G.main) < 0.5, "Use is as big as the main button")
assert(math.abs(tonumber(ux) + half - G.insetX) < 0.2 and math.abs(tonumber(uy) + half - G.insetY) < 0.2, "Use stays centred on the main button")
local core = assert(io.open(TOUCH .. "TouchCore.lua")):read("*a")
assert(math.abs(W.Reach(G) - tonumber(core:match("WHEEL_REACH_DP = ([%d%.]+)"))) < 0.05, "TouchCore.lua WHEEL_REACH_DP matches")
assert(W.Reach(G) >= spec.box - spec.slots[1].x + G.slot / 2 - 1e-9 and W.Reach(G) > jump.x + jump.size, "Reach covers the leftmost slot")
assert(tonumber(core:match("WHEEL_DP = ([%d%.]+)")) == spec.box, "TouchCore.lua WHEEL_DP is the default wheel")
local jr, jcx, jcy = jump.size / 2, jump.x + jump.size / 2, jump.y + jump.size / 2
local worst = 1e9
local obs = { spec.main, spec.enemy, spec.friend, spec.clear }
for _, s in ipairs(spec.slots) do obs[#obs + 1] = s end
for _, d in ipairs(spec.dots) do obs[#obs + 1] = { x = d.x, y = d.y, size = d.hit } end
for _, s in ipairs(spec.slots) do
	local right, left = spec.box - s.x - s.size / 2, spec.box - s.x + s.size / 2
	assert(right >= 10 and s.y - s.size / 2 >= 10 and s.y + s.size / 2 <= 384 - 10, "slot margin >= 10 dp")
end
for _, o in ipairs(obs) do
	local dx, dy = jcx - (spec.box - o.x), jcy - o.y
	worst = math.min(worst, math.sqrt(dx * dx + dy * dy) - jr - o.size / 2)
end
assert(worst + 1e-3 >= 12, "Jump keeps 12 dp clear of the wheel (" .. worst .. ")")

-- Element + first layout (Core runs apply out of combat).
assert(element.id == "wheel" and element.frame == header and element.default.point == "BOTTOMRIGHT" and element.default.x == 0)
element.apply(element.default)
assert(header.w == spec2.box and buttons[1].w == 2 * G.slot and main.w == 2 * G.main, "sizes in dp")
assert(header.attrs.flick == 1)
assert(header.refs.travel.w == 3 * header.w and header.refs.travel.h == 3 * header.h and header.refs.travel.mouse == false)
do
	for _, scale in ipairs({ 0.6, 0.8, 1, 1.4 }) do
		local rects, problem = W.HitAreas(G, scale)
		assert(not problem, problem)
		for i, a in ipairs(rects) do
			if a.frame then
				for j = i + 1, #rects do
					local b = rects[j]
					local reach = (a.size + b.size) / 2
					local dx = math.abs(a.x - b.x) + (a.x < b.x and a.right + b.left or a.left + b.right)
					local dy = math.abs(a.y - b.y) + (a.y < b.y and a.top + b.bottom or a.bottom + b.top)
					assert(math.max(dx, dy) >= reach, a.name .. " still overlaps " .. b.name)
				end
			else
				assert(a.left + a.right + a.top + a.bottom == 0, "page buttons stay untouched")
			end
		end
	end
	assert(main.hit[1] > 0 and W.mainInsets.left == main.hit[1], "Use follows the trimmed main button")
	ns.char.layout["target:clear"] = { link = "wheel", x = 0, y = 0, scale = 1 }
	assert(not W.SetGeo({ scale = 1.1 }), "refuse a saved target covering the main button")
	ns.char.layout["target:clear"] = nil
end

-- Slot-free sets: page 1 shows the main bar's set (1-6) or the stance / form set (bonus page 7-10), 2/3/4 the sets numbered as
-- bars 6/5/3. The page snippet copies the set's stored attributes onto the buttons, in combat too. A vehicle, override or
-- temporary shapeshift bar is the game's: its own slots, type "action", read only.
local slotCalls = 0
for _, name in ipairs({ "PlaceAction", "PickupAction" }) do
	_G[name] = function() slotCalls = slotCalls + 1 end
	C_ActionBar[name] = _G[name]
end
local function spellAt(set, i) return { kind = "spell", id = set * 100 + i, name = "S" .. set .. "-" .. i } end
for _, set in ipairs({ 1, 2, 3, 5, 6, 7, 8 }) do
	for i = 1, 12 do assert(W.SetEntry(set, i, spellAt(set, i)), "stored " .. set .. "-" .. i) end
end
assert(ns.char.wheelSets.v == 84 and ns.char.wheelSets.migrated == 1, "every change counted; an edit stops a later migration")
assert(dirtyCount >= 84, "every wheel change marks the saved data dirty")
local function expectPage(ap, msg)
	assert(header.attrs.ap == ap, msg .. ": set " .. tostring(header.attrs.ap))
	local own = ap <= 10
	assert(header.attrs.own == (own and 1 or 0), msg .. ": own")
	for i = 1, 12 do
		local a, b = buttons[i].attrs, buttons[i]
		if own then
			assert(a.type == "spell" and a.spell == ap * 100 + i and a.action == nil, msg .. ": button " .. i .. " = " .. tostring(a.spell))
			assert(b.fgEntry.id == ap * 100 + i, msg .. ": shows its entry")
		else
			assert(a.type == "action" and a.action == (ap - 1) * 12 + i and a.spell == nil, msg .. ": vehicle slot " .. i)
		end
	end
end
header:SetAttribute("state-page", 1)
expectPage(1, "load: page 1, set 1")
for page, ap in pairs({ [2] = 6, [3] = 5, [4] = 3 }) do header:SetAttribute("state-page", page); expectPage(ap, "page " .. page) end
header:SetAttribute("state-page", 1)
-- Stance paging: each bonus page has its own set, switched by the main state driver, in combat.
combat = true
bars.bonus = true
restricted(header.SetAttribute, header, "state-main", "10")
expectPage(7, "stance 1: its own set")
bars.bonusIndex = 8
restricted(header.SetAttribute, header, "state-main", "11")
expectPage(8, "stance 2: another set")
bars.page = 2
restricted(header.SetAttribute, header, "state-main", "5")
expectPage(2, "shift-paged main bar wins over the stance bar")
bars.page, bars.override = 1, true
slotsWithAction[14 * 12 - 11] = true
restricted(header.SetAttribute, header, "state-main", "3")
expectPage(14, "override bar: the game's own slots")
assert(buttons[1].fgEntry.kind == "action" and buttons[1].fgEntry.id == 157 and buttons[2].fgEntry == nil, "shows the filled override slots, read only")
bars.vehicle = true
restricted(header.SetAttribute, header, "state-main", "1")
expectPage(12, "vehicle first")
restricted(header.SetAttribute, header, "state-page", 2)
expectPage(6, "fixed pages ignore the main bar state")
bars.vehicle, bars.override, bars.bonus, bars.bonusIndex = false, false, false, 7
slotsWithAction[157] = nil
restricted(header.SetAttribute, header, "state-page", 1)
combat = false
assert(W.MAIN_DRIVER:find("%[bonusbar:1%] ") and not W.MAIN_DRIVER:find("%[bonusbar%]"), "numbered bonusbar conditions only")
assert(W.PageSet(1) == 1 and W.PageSet(2) == 6 and W.PageSet(4) == 3, "the set each page shows")
-- Changes: out of combat only; in combat refused, nothing changed. A clear empties the attributes. No action slot is touched.
combat = true
local dirtyBefore = dirtyCount
assert(W.SetEntry(1, 2, spellAt(9, 9)) == false and W.Entry(1, 2).id == 102 and buttons[2].attrs.spell == 102, "refused in combat")
assert(dirtyCount == dirtyBefore, "a refused change marks nothing")
combat = false
assert(W.SetEntry(1, 2, nil) and W.Entry(1, 2) == nil and buttons[2].attrs.type == nil and buttons[2].fgEntry == nil, "cleared")
assert(W.SetEntry(1, 2, { kind = "spell", id = 772, name = "Rend", max = true }) and buttons[2].attrs.spell == "Rend", "Max casts by name")
assert(W.SetEntry(1, 3, { kind = "macro", id = "Charge macro" }) and buttons[3].attrs.type == "macro" and buttons[3].attrs.macro == "Charge macro")
assert(W.SetEntry(1, 4, { kind = "item", id = 6948 }) and buttons[4].attrs.item == "item:6948")
assert(W.SetEntry(11, 1, spellAt(1, 1)) == false and W.SetEntry(1, 13, spellAt(1, 1)) == false, "only sets 1-10, buttons 1-12")
-- A native drop on a wheel button stores what the cursor holds in the set on show.
cursor = "spell"
GetCursorInfo = function() return cursor, 7384, nil, 7384 end
ClearCursor = function() cursor = nil end
buttons[5].scripts.OnReceiveDrag(buttons[5])
GetCursorInfo = function() return cursor end
assert(W.Entry(1, 5).id == 7384 and buttons[5].attrs.spell == 7384 and cursor == nil, "drop: stored in the shown set")
assert(slotCalls == 0, "no PlaceAction / PickupAction on a wheel change")

-- FWT_READY opens page 1 quietly (no turn animation), whatever an older version saved; later turns fire FWT_PAGE and animate.
for i = #fired, 1, -1 do fired[i] = nil end
ns.Fire("FWT_READY")
assert(header.attrs["state-page"] == 1 and W.page == 1 and #fired == 1, "saved page 3 ignored: page 1, quietly")
for _, button in ipairs(buttons) do
	for _, part in ipairs(button.fwtTurn) do assert(rawget(part.group, "played") == nil, "no turn on login") end
end
header:SetAttribute("state-page", 3)
for _, button in ipairs(buttons) do for _, part in ipairs(button.fwtTurn) do part.group.played = nil end end
-- Page dots: small (6 dp, dimmed, a dark 1 dp edge), the current page 8 dp, full, in a 1 dp gold ring with the hover glow; one
-- quality colour per page; on the header, so a folded row keeps them; the 18 dp hit box stays.
assert(G.dot == 6 and G.dotOn == 8 and G.dotHit >= 18 and G.dotR == 45, "6 / 8 dp dots, 18 dp hit")
for p, dot in ipairs(dots) do
	local on = p == 3
	local d = on and 8 or 6
	assert(dot.parent == header and dot.pip.w == 2 * d and dot.pip.masks and dot.pip.masks[1].kind == "MaskTexture", "dot " .. p .. " round, on the header, " .. d .. " dp")
	assert(dot.w == 2 * 18 and dot.h == 2 * 18, "dot " .. p .. " keeps its 18 dp hit box")
	assert(dot.ring.w == 2 * (d + 2) and dot.ring.masks and dot.ring.vertex[1] == (on and 1 or 0) and dot.ring.vertex[2] == (on and 0.82 or 0), "1 dp ring: gold on the current page, dark on the others")
	assert(dot.glow.shown == on and dot.glow.atlas == "gamepad-actionbar-circleslot-border-hover", "glow on the current page only")
	assert(dot.pip.alpha == (on and 1 or 0.55), "others dimmed")
end
local c = {}
for p, dot in ipairs(dots) do c[p] = table.concat(dot.pip.color, ",") end
assert(c[1] == "0.9,0.8,0.5,1" and c[2] == "0,0.44,0.87,1" and c[3] == "0.12,1,0,1" and c[4] == "0.64,0.21,0.93,1", "gold, blue, green, purple")

-- Dots: secure click snippet, works in combat.
local pageTicks = 0
ns.HapticTap = function() pageTicks = pageTicks + 1 end
combat = true
restricted(run, dots[1], dots[1].attrs._onclick, "self, button, down", dots[1], "LeftButton", false)
restricted(run, dots[1], dots[1].attrs._onclick, "self, button, down", dots[1], "LeftButton", false)
assert(pageTicks == 1 and G.turn == 0.1, "100 ms animation and a single tick when the page changes")
ns.HapticTap = nil
assert(header.attrs["state-page"] == 1, "dot 1 -> page 1")
assert(fired[#fired][1] == "FWT_PAGE" and fired[#fired][2] == 1)
assert(W.page == 1, "page 1")
-- Page turn (in combat): the whole slot (frame, shadow, disc, icon, its mask, count, range dot, cooldowns), never the protected
-- button. 3 -> 1 is two back, so it plays as "previous": each slot starts turnDeg counter-clockwise (screen angle - 14) and
-- slides clockwise into place, fading in.
do
	local b = buttons[6]
	local s, moved = b.fwtSlot, {}
	for _, part in ipairs(b.fwtTurn) do
		assert(part.group.owner == part.region and part.group.played == 1, "every part played")
		assert(part.jump.offset[1] == b.fwtTurn[1].jump.offset[1] and part.slide.offset[2] == b.fwtTurn[1].slide.offset[2], "all together")
		moved[part.region] = true
	end
	for _, region in ipairs({ s.border, s.shadow, s.backdrop, s.icon, s.mask, b.Count, b.HotKey, b.cooldown, b.chargeCooldown, b.lossOfControlCooldown }) do assert(moved[region], "region turns with the slot") end
	assert(not moved[b] and not moved[s.box], "the button and its anchor box stay put")
	local t = b.fwtTurn[1]
	local slot = b.fwtArc
	local a, c = math.rad(slot.deg), math.rad(slot.deg - G.turnDeg)
	assert(math.abs(t.jump.offset[1] - slot.r * (math.cos(c) - math.cos(a))) < 1e-9 and math.abs(t.jump.offset[2] + slot.r * (math.sin(c) - math.sin(a))) < 1e-9, "starts counter-clockwise")
	assert(t.slide.offset[1] == -t.jump.offset[1] and t.slide.offset[2] == -t.jump.offset[2], "ends in place")
	-- Slot 6 sits left (~173 deg): coming from the counter-clockwise side means from below.
	assert(t.jump.offset[2] < 0, "previous page comes in from below on the left slot")
end

-- Flick: start stored on each press. The page follows the finger: along the arc toward its top (clockwise) = previous,
-- toward its left end (counter-clockwise) = next; wraps both ways. Outward radial lifts the action, inward does nothing.
local function at(slot) return slot.x / spec.box, slot.y / spec.box end
local function sample(point)
	local travel = header.refs.travel
	travel.mouseX, travel.mouseY = (point[1] + 1) / 3, (point[2] + 1) / 3
	if travel.mouseX < 0 or travel.mouseX > 1 or travel.mouseY < 0 or travel.mouseY > 1 then travel.mouseX, travel.mouseY = nil, nil end
end
local function flick(from, to, mod, b)
	b = b or buttons[1]
	modified = mod
	sample(from)
	restricted(run, b, b.attrs._onmousedown, "self, button", b, "LeftButton")
	sample(to)
	local out, slot = restricted(run, b, b.wraps.OnDragStart, "self, button, kind, value", b, "LeftButton")
	modified = false
	return out, slot
end
local left = { at(spec.slots[1]) }
local up = { left[1] + 0.01, left[2] + 0.06 }
local down = { left[1] - 0.01, left[2] - 0.06 }
local inward = { left[1] + 0.06, left[2] }
local outward = { left[1] - 0.06, left[2] }
assert(flick(left, down) == false and header.attrs["state-page"] == 2, "counter-clockwise (down the left end) -> next page, no pickup")
assert(buttons[6].fwtTurn[1].jump.offset[2] > 0, "next page comes in from above on the left slot, with the finger")
flick(left, up)
assert(header.attrs["state-page"] == 1, "clockwise (toward the top) -> previous page")
flick(left, up)
assert(header.attrs["state-page"] == 4, "clockwise from 1 wraps to 4")
flick(left, down)
assert(header.attrs["state-page"] == 1, "counter-clockwise from 4 wraps to 1")
restricted(header.SetAttribute, header, "state-page", 4)
assert(flick(left, inward) == false and header.attrs["state-page"] == 4, "inward radial drag: no page, no pickup")
fighting = true
assert(flick(left, outward) == false and header.attrs["state-page"] == 4, "outward in combat: no lift")
fighting = false
assert(flick(left, up, true) == nil and header.attrs["state-page"] == 4, "pickup modifier leaves Blizzard's drag")
header.attrs.flick = 0
assert(flick(left, up) == nil and header.attrs["state-page"] == 4, "unlocked / Edit Mode leaves Blizzard's drag")
header.attrs.flick = 1
assert(flick(left, { -2, 0 }) == false and header.attrs["state-page"] == 4, "outside the measurement frame: nothing")
assert(flick(left, left) == false and header.attrs["state-page"] == 4, "no movement: no page")
combat = false

-- An imperfect thumb swipe has a bit more radial travel than tangential. Formerly it lifted a spell or did nothing.
do
	local before = #fired
	for i, slot in ipairs(spec.slots) do
		local x, y = at(slot)
		local ax, ay = (slot.x - cx) / slot.r, (slot.y - cy) / slot.r
		for _, sign in ipairs({ 1, -1 }) do
			local start = { x + sign * 0.03, y - sign * 0.025 }
			local finish = { start[1] + sign * (1.25 * ax - ay) * 0.05, start[2] + sign * (1.25 * ay + ax) * 0.05 }
			assert(flick(start, finish, false, buttons[i]) == false)
			assert(header.attrs["state-page"] == (sign == 1 and 1 or 4), "diagonal swipe on button " .. i)
		end
	end
	for i = before + 1, #fired do assert(fired[i][1] ~= "FWT_LIFT", "diagonal swipes never move a spell") end
	local top = { at(spec.slots[12]) }
	assert(flick(top, { top[1] - 0.2, top[2] + 0.1 }, false, buttons[12]) == false and header.attrs["state-page"] == 1, "fast flick beyond header")
	assert(restricted(run, buttons[12], W.DRAG_SNIPPET, "self, button", buttons[12], "LeftButton") == false and header.attrs["state-page"] == 1, "press consumed once")
	restricted(header.SetAttribute, header, "state-page", 4)
end

-- Tap casts, swipe, drag and long press never do. What the app sends (GestureReducer.kt, its own tests): a tap is a left down
-- and up at release; a finger past the 10 dp slop gets its left down then, on the button it landed on, and WoW starts the drag
-- (OnDragStart: the page swipe or the lift), with the up wherever the finger lifts; a 450 ms hold is a right click. WoW clicks
-- only the frame that got the down, never after its drag started; SecureActionButton_OnClick acts on the edge useOnKeyDown
-- picks, else the ActionButtonUseKeyDown CVar (on by default).
do
	local function acts(b, mouse, down)
		local edge, reg = mouse .. (down and "Down" or "Up"), false
		for _, c in ipairs(b.clicks or {}) do reg = reg or c == edge end
		local onDown = b.attrs.useOnKeyDown
		if onDown == nil then onDown = true end
		return reg and down == onDown and b.attrs.type ~= nil
	end
	local function casts(b, g)
		local n = acts(b, g.mouse or "LeftButton", true) and 1 or 0
		if g.drag then flick(g.drag[1], g.drag[2]) end
		if not g.drag and g.upOn == b and acts(b, g.mouse or "LeftButton", false) then n = n + 1 end
		return n
	end
	local b = buttons[1]
	local kind = b.attrs.type
	b.attrs.type = kind or "spell"
	local old = setmetatable({ clicks = { "LeftButtonUp", "LeftButtonDown" }, attrs = { type = "spell" } }, { __index = b })
	header.attrs["state-page"] = 1
	assert(casts(old, { drag = { left, down } }) == 1, "the .50 registration casts under a swipe (the bug this guards)")
	header.attrs["state-page"] = 1
	assert(casts(b, { upOn = b }) == 1, "a tap casts once")
	assert(casts(b, { drag = { left, down }, upOn = buttons[2] }) == 0 and header.attrs["state-page"] == 2, "a swipe across buttons: page, no cast")
	assert(casts(b, { drag = { left, outward }, upOn = b }) == 0, "a drag (lift) casts nothing")
	assert(casts(b, { mouse = "RightButton", upOn = b }) == 0, "the long-press tooltip casts nothing")
	for _, other in ipairs({ W.main, W.targets.enemy, W.targets.friend, W.targets.clear }) do
		assert(casts(other, { upOn = other }) == 1 and casts(other, {}) == 0, "tap acts; a slide off (no up on it) does not")
	end
	b.attrs.type = kind
	for i = #fired, 1, -1 do fired[i] = nil end
	header.attrs.lift = nil
	header.attrs["state-page"] = 4
end
-- Outward out of combat on a filled button: nothing on the cursor, FWT_LIFT with the button's number (Spellbook's drag).
for i = #fired, 1, -1 do fired[i] = nil end
assert(flick(left, outward) == false and cursor == nil and header.attrs.lift == nil, "outward drag lifts, nothing picked up")
local liftFired
for _, f in ipairs(fired) do if f[1] == "FWT_LIFT" then liftFired = f[2] end end
assert(liftFired == 1, "FWT_LIFT with button 1")
do
	flags.wheelHoldMove = true
	ns.Fire("FWT_SETTING", "wheelHoldMove")
	local b = buttons[1]
	local function arm() restricted(run, b, b.attrs._onmousedown, "self, button", b, "RightButton") end
	local function lifts(to)
		local count = #fired
		flick(left, to)
		for j = count + 1, #fired do if fired[j][1] == "FWT_LIFT" then return true end end
		return false
	end
	assert(not lifts(outward), "no pickup on an outward swipe")
	arm()
	restricted(run, b, b.wraps.OnLeave, "self", b)
	assert(not lifts(outward), "releasing a tooltip disarms the next drag")
	arm()
	assert(lifts(up) and header.attrs["state-page"] == 4, "held drag in any direction moves instead of paging")
	assert(not lifts(outward), "a hold only applies once")
	assert(not lifts(down) and header.attrs["state-page"] == 1, "swipe still pages")
	flick(left, up)
	fighting = true
	arm()
	assert(not lifts(outward), "no held pickup in combat")
	fighting = false
	flags.lockButtons = true
	ns.Fire("FWT_SETTING", "lockButtons")
	arm()
	assert(not lifts(outward), "lock beats hold")
	flags.lockButtons, flags.wheelHoldMove = false, false
	ns.Fire("FWT_SETTING", "wheelHoldMove")
end
-- Empty, or the game's vehicle slot: nothing to lift.
local was = buttons[1].attrs.type
buttons[1].attrs.type = nil
for i = #fired, 1, -1 do fired[i] = nil end
assert(flick(left, outward) == false and #fired == 0, "empty button: nothing to lift")
buttons[1].attrs.type = "action"
assert(flick(left, outward) == false and #fired == 0, "vehicle slot: nothing to lift")
buttons[1].attrs.type = was
combat = false

-- Fold and row-3 drivers per option.
local function drv(hideInner, hideOuter, force) return table.concat({ W.Drivers(hideInner, hideOuter, force) }, " | ") end
assert(drv(true, false) == "[@target,exists] show; hide | show", "hide row 1 only")
assert(drv(false, false) == "show | show")
assert(drv(true, true) == "[@target,exists] show; hide | [@target,exists] show; hide")
assert(drv(false, true) == "show | [@target,exists] show; hide", "hide row 2 only")
assert(drv(true, true, true) == "show | show", "Edit Mode / cursor grid shows both arcs")
assert(drivers[W.inner].visibility == "[@target,exists] show; hide" and drivers[W.outer].visibility == "show")
assert(drivers[header].visibility == nil and header.shown, "wheel on: no hide driver")

-- Option changes in combat are queued, never applied in lockdown.
combat = true
local before = driverCalls
flags.wheelRow3Hide = true
ns.Fire("FWT_SETTING", "wheelRow3Hide")
flags.wheel = false
ns.Fire("FWT_SETTING", "wheel")
assert(driverCalls == before, "nothing registered in combat")
regen()
assert(drivers[W.outer].visibility == "[@target,exists] show; hide" and drivers[header].visibility == "hide", "applied after combat")
flags.wheel = true
ns.Fire("FWT_SETTING", "wheel")
assert(drivers[header].visibility == nil)
ns.Fire("FWT_EDIT", true)
assert(drivers[W.inner].visibility == "show" and drivers[W.outer].visibility == "show" and header.attrs.flick == 0, "Edit Mode: arcs shown, drags pick up")
ns.Fire("FWT_EDIT", false)
assert(header.attrs.flick == 1)
assert(W.DRAG_SNIPPET:find('GetAttribute("lock")', 1, true), "drag snippet reads lock")
flags.lockButtons = true
ns.Fire("FWT_SETTING", "lockButtons")
assert(header.attrs.lock == 1, "lockButtons on, not editing: lock 1")
ns.Fire("FWT_EDIT", true)
assert(header.attrs.lock == 0, "Edit Mode: lock 0")
ns.Fire("FWT_EDIT", false)
assert(header.attrs.lock == 1, "out of Edit Mode: lock 1")
restricted(header.SetAttribute, header, "state-page", 4)
local lifts = #fired
assert(flick(left, outward) == false and header.attrs["state-page"] == 4 and header.attrs.lift == nil, "lock: radial drag does nothing")
for i = lifts + 1, #fired do assert(fired[i][1] ~= "FWT_LIFT", "lock: no lift") end
assert(flick(left, down) == false and header.attrs["state-page"] == 1, "lock: arc swipe still turns")
restricted(header.SetAttribute, header, "state-page", 4)
assert(flick(left, outward, true) == nil and header.attrs["state-page"] == 4, "lock: pickup modifier still drags")
header.attrs.flick = 0
assert(flick(left, outward) == false and header.attrs["state-page"] == 4, "lock, bars unlocked: radial drag blocked")
assert(flick(left, down) == false and header.attrs["state-page"] == 1, "lock, bars unlocked: arc swipe still turns")
flags.lockButtons = false
ns.Fire("FWT_SETTING", "lockButtons")
assert(header.attrs.lock == 0 and header.attrs.flick == 1, "lockButtons off: lock 0")
restricted(header.SetAttribute, header, "state-page", 4)

-- Main context button: ctx state -> macrotext.
assert(drivers[header].ctx == W.CTX_DRIVER and main.attrs.type == "macro")
for state, text in pairs({ none = "/targetenemy [@softenemy,noexists]\n/startattack [@softenemy,harm,nodead]", harm = "/startattack", help = "/targetenemy [@softenemy,noexists]\n/startattack [@softenemy,harm,nodead]" }) do
	combat = true
	restricted(header.SetAttribute, header, "state-ctx", state)
	combat = false
	assert(main.attrs.macrotext == text, state .. " -> " .. text)
end
assert(W.Context(false) == "target" and W.Context(true) == "attack")
-- The main icon and its attack flash belong to Context.lua now: Wheel paints neither.
ns.Fire("PLAYER_ENTER_COMBAT")
assert(rawget(main.icon, "texture") == nil and not main.fwtSlot.selected.shown and main.fwtSlot.flash == nil, "Wheel leaves the main icon to Context")
-- Slot.Flash: the attack flash, centred at 1.5x on the circle mask, blinking 0.4 s on / 0.4 s off; no selected ring.
ns.Slot.Flash(main, true)
do
	local s = main.fwtSlot
	local f, anims = s.flash, s.blink.anims
	assert(f.atlas == "UI-HUD-ActionBar-IconFrame-Flash" and f.shown and f.masks[1] == s.mask and s.blink.playing, "flash on, masked round")
	assert(s.blink.looping == "REPEAT" and #anims == 2 and anims[1].duration == 0.4 and anims[2].duration == 0.4, "0.4 s on / off")
	assert(anims[1].fromAlpha == 1 and anims[1].toAlpha == 1 and anims[2].fromAlpha == 0 and anims[2].toAlpha == 0, "blink alphas")
	assert(not s.selected.shown, "no selected ring")
	ns.Slot.Flash(main, false)
	assert(not f.shown and not s.blink.playing, "flash off")
end

-- Empty slots: the black masked disc at half alpha, hidden without wheelEmptyFade, always drawn while something is on the
-- cursor, and full under a drag.
restricted(header.SetAttribute, header, "state-page", 1)
W.SetEntry(1, 1, nil)
W.SetEntry(1, 2, spellAt(1, 2))
assert(buttons[1].alpha == 0.5 and buttons[1].fwtSlot.backdrop.shown == true and buttons[2].fwtSlot.backdrop.shown == false and buttons[2].alpha == 1, "empty at 0.5, filled at 1")
flags.wheelEmptyFade = false
ns.Fire("FWT_SETTING", "wheelEmptyFade")
assert(buttons[1].alpha == 0 and buttons[2].alpha == 1, "empty hidden by alpha")
cursor = "spell"
ns.Fire("ACTIONBAR_SHOWGRID")
assert(buttons[1].alpha == 0.5 and drivers[W.inner].visibility == "show", "drop target while dragging a spell")
buttons[1].over = true
buttons[1].hooks.OnEnter(buttons[1])
assert(buttons[1].alpha == 1, "full under the drag")
buttons[1].over = nil
buttons[1].hooks.OnLeave(buttons[1])
assert(buttons[1].alpha == 0.5, "back to half when the drag leaves")
cursor = nil
ns.Fire("ACTIONBAR_HIDEGRID")
assert(buttons[1].alpha == 0 and drivers[W.inner].visibility == "[@target,exists] show; hide")

-- Skin: round mask, circular cooldown, Blizzard square art faded, names.
assert(buttons[1].NormalTexture.alpha == 0 and buttons[1].SlotArt.alpha == 0 and buttons[1].NewActionTexture.alpha == 0, "square art and new-action mark off")
assert(buttons[1].HotKey.alpha == 1 and buttons[1].Name.alpha == 1, "range dot and macro name shown, as native")
assert(created.ForeverywhereTouchWheel1 and created.ForeverywhereTouchWheel12 and created.ForeverywhereTouchWheelMain and created.ForeverywhereTouchWheelDot4)
assert(buttons[1].parent == W.inner and buttons[6].parent == W.outer and header.parent == ns.Secure)
assert(buttons[1].template:find("SecureHandlerMouseUpDownTemplate$") and buttons[1].attrs._onmousedown and buttons[1].wraps.OnDragStart)
-- A flick or a lift starts with a touch-down: wheel buttons act on release only, so neither casts.
assert(#buttons[1].clicks == 1 and buttons[1].clicks[1] == "LeftButtonUp" and buttons[1].attrs.useOnKeyDown == false, "release only")

-- Slot look (ns.Slot): the gamepad circle slot on every round button, offsets scaled from the native 30-unit slot.
local Slot = ns.Slot
assert(Slot.Native(), "all gamepad slot atlases found")
local function pointOff(region) local p = region.pts[1] return p[4], p[5] end
local function checkSlot(button, d)
	local s = button.fwtSlot
	assert(s and s.box.w == d and s.box.h == d, "box is the slot")
	local u = d / 30
	local mx = pointOff(s.mask)
	assert(math.abs(mx - 3) < 1e-9 and s.mask.atlas == "CircleMask", "CircleMask inset 3 units at every size")
	assert(math.abs(pointOff(s.shadow) + 4 * u) < 1e-9 and s.shadow.atlas == "gamepad-actionbar-circleslot-dropshadow", "drop shadow out 4")
	assert(math.abs(pointOff(s.selected) + 4 * u) < 1e-9 and s.selected.atlas == "gamepad-actionbar-circleslot-border-selected", "selected out 4")
	assert(s.border.atlas == "gamepad-actionbar-circleslot-border-normal" and pointOff(s.border) == 0, "frame at all points")
	assert(s.hover.atlas == "gamepad-actionbar-circleslot-border-hover", "hover art")
	assert(s.icon.masks[1] == s.mask and s.backdrop.masks[1] == s.mask, "icon and disc masked")
	-- Press (half of Blizzard's offsets): pressed frame, 1 down, 2 smaller; release restores.
	button.hooks.OnMouseDown()
	assert(s.border.atlas == "gamepad-actionbar-circleslot-border-pressed" and math.abs(s.box.w - (d - 2 * u)) < 1e-9, "press shrinks 2")
	assert(math.abs(s.box.pts[#s.box.pts][5] + 1 * u) < 1e-9, "press moves 1 down")
	button.hooks.OnMouseUp()
	assert(s.border.atlas == "gamepad-actionbar-circleslot-border-normal" and s.box.w == d and s.box.pts[#s.box.pts][5] == 0, "release")
	-- Touch-down: the app moves the cursor here at once but holds the button down until release: pressed on enter, not later.
	button.hooks.OnEnter(button)
	assert(s.border.atlas == "gamepad-actionbar-circleslot-border-pressed", "pressed as the finger lands")
	button.hooks.OnLeave(button)
	assert(s.border.atlas == "gamepad-actionbar-circleslot-border-normal", "a finger sliding off lets go")
	return s
end
for _, height in ipairs({ 652, 768 }) do
	ns.Dp = function(v) return v * height / 384 end
	element.apply(element.default)
	local d = ns.Dp(G.slot)
	local s = checkSlot(buttons[3], d)
	assert(buttons[3].cooldown.swipe[4] == 0.64 and buttons[3].cooldown.swipeTexture == "Interface\\CharacterFrame\\TempPortraitAlphaMask", "swipe 0,0,0,0.64 on the portrait mask")
	assert(math.abs(pointOff(buttons[3].cooldown) - 3) < 1e-9, "cooldown inset 3 from the icon")
	assert(buttons[3].CheckedTexture.atlas == "gamepad-actionbar-circleslot-border-selected" and buttons[3].Border.atlas == "gamepad-actionbar-circleslot-iconframe-border")
	assert(buttons[3].Flash.masks[1] == s.mask, "flash masked round")
	-- Native crossbar extras: cooldown flash off, charge bling on, round interrupt / reticle / autocast art, the range dot.
	local b = buttons[3]
	assert(b.CooldownFlash.alpha == 0 and b.chargeCooldown.bling == true and b.cooldown.bling == false and b.lossOfControlCooldown.bling == false, "bling only on charges")
	local id = b.InterruptDisplay
	assert(id.Base.Base.atlas == "gamepad-actionbar-circleslot-interrupt" and id.Highlight.Mask.atlas == "gamepad-actionbar-circleslot-interrupt-mask")
	assert(id.Highlight.HighlightTexture.atlas == "gamepad-actionbar-interrupt-overlayglow" and pointOff(id.Base) == 3 and pointOff(id.Highlight.Mask) == -3, "interrupt in 3, mask out 3")
	assert(id.Highlight.HighlightTexture.point[3] == d and id.Highlight.AnimIn.Translation.offset[2] == -2.5 * d, "interrupt sweep from a slot above")
	local r = b.TargetReticleAnimFrame
	assert(r.Base.atlas == "gamepad-actionbar-circleslot-aoetarget" and r.Mask.atlas == "gamepad-actionbar-circleslot-aoetarget-mask" and r.Highlight.atlas == "gamepad-actionbar-targeting-overlayglow")
	assert(pointOff(r.Highlight) == -7 and pointOff(r.Mask) == -5, "reticle glow out 7, mask out 5")
	local a = b.AutoCastOverlay
	assert(a.Corners.atlas == "gamepad-actionbar-circleslot-petautocastcorners" and pointOff(a.Corners) == 3 and a.Mask.atlas == "gamepad-actionbar-circleslot-petautocast-mask" and pointOff(a.Mask) == -2)
	assert(a.Shine.atlas == "gamepad-actionbar-petautocast-ants", "autocast ants")
	local p = b.HotKey.point
	assert(b.HotKey.font[2] == 15 and b.HotKey.font[3] == "OUTLINE", "range dot font 1.5x")
	assert(b.HotKey.w == 48 and b.HotKey.h == 15 and p[1] == "CENTER" and p[2] == s.box and math.abs(p[4] - 10 * d / 30) < 1e-9 and math.abs(p[5] - 10 * d / 30) < 1e-9, "range dot 48 x 15, still +10,+10 of 30")
	checkSlot(main, ns.Dp(G.main))
	-- Targets: the same round slot as the cluster, the crosshair atlas inside it, inset off the ring. Clear: the Back exit disc.
	local td = ns.Dp(G.target.size)
	for kind, art in pairs({ enemy = "hostile", friend = "friendly" }) do
		local b = W.targets[kind]
		local s = checkSlot(b, td)
		assert(b.icon.atlas == "gamepad-targeting-" .. art and type(rawget(b, "plate")) ~= "table", kind .. " crosshair on the round slot, no shoulder plate")
		assert(math.abs(pointOff(s.icon) - td * 0.1) < 1e-9, kind .. " crosshair inside the ring")
	end
	local c = checkSlot(W.targets.clear, td)
	assert(W.targets.clear.icon.atlas == "128-redbutton-exit" and math.abs(pointOff(c.icon) + td * 6 / 30) < 1e-9, "clear: exit disc out 6 of 30")
end
-- Cast fill: the circle art after Blizzard's SetupAnimAtlases, sized from the button: native's two offset sets at 30 and 38.
local anim = buttons[3].SpellCastAnimFrame
local function offsets(w) return ("%g,%g,%g,%g"):format(ns.Slot.CastOffsets(w)) end
assert(offsets(30) == "-6,-6,-6,2" and offsets(38) == "-8,-8,-6,3", "castingAnimData collapsed / expanded")
buttons[3].w = 38
anim:SetupAnimAtlases(true)
assert(anim.Fill.FillMask.atlas == "CircleMask" and anim.Fill.CastFill.atlas == "gamepad-hud-actionbar-channel-fill", "channel art")
assert(anim.Fill.InnerGlowTexture.atlas == "gamepad-actionbar-circleslot-channel" and anim.EndBurst.EndMask.atlas == "gamepad-actionbar-circleslot-castend-mask")
assert(anim.Fill.InnerGlowTexture.w == 30 and anim.Fill.CastFill.w == 30 and anim.Fill.FillMask.w == 32 and anim.EndBurst.EndMask.w == 41, "expanded offsets")
-- With the gamepad mixin loaded, its SetCircleCastingTextures sets the atlases (a plain call on our button).
GamepadActionBarButtonMixin = { SetCircleCastingTextures = function(button) button.mixinCast = true end }
anim:SetupAnimAtlases(true)
assert(buttons[3].mixinCast and anim.Fill.InnerGlowTexture.w == 30, "mixin atlases, our sizes")
GamepadActionBarButtonMixin = nil
anim:SetupAnimAtlases(false)
assert(anim.Fill.CastFill.atlas == "gamepad-hud-actionbar-cast-fill" and anim.EndBurst.GlowRing.atlas == "gamepad-hud-actionbar-casting-complete-glow")
-- Spellbook vs Talents: only the Spellbook page opens the whole wheel (PlayerSpellsFrame holds both on this client).
local book = region("Frame")
book.shown = false
PlayerSpellsFrame = region("Frame")
PlayerSpellsFrame.shown, PlayerSpellsFrame.SpellBookFrame = true, book
flags.wheelRow3Hide = true
ns.Fire("FWT_SETTING", "wheelRow3Hide")
ns.Fire("FWT_SPELLBOOK", true)
assert(ns.Spellbook() == nil and drivers[W.outer].visibility == "[@target,exists] show; hide", "Talents: wheel stays folded")
book.shown = true
ns.Fire("FWT_SPELLBOOK", true)
assert(ns.Spellbook() == book and drivers[W.outer].visibility == "show", "Spellbook: whole wheel")
PlayerSpellsFrame = nil
ns.Fire("FWT_SPELLBOOK", false)
assert(drivers[W.outer].visibility == "[@target,exists] show; hide")
-- Our touch book counts as a spellbook (also while it hides for a wheel drag): both rows show; they fold again on close.
local ours = { active = true }
ns.Book = { Active = function() return ours.active end, Frame = function() return ours end }
ns.Fire("FWT_SPELLBOOK", true)
assert(ns.Spellbook() == ours and drivers[W.outer].visibility == "show" and drivers[W.inner].visibility == "show", "our book: both rows")
ours.active = false
ns.Fire("FWT_SPELLBOOK", false)
assert(ns.Spellbook() == nil and drivers[W.outer].visibility == "[@target,exists] show; hide", "closed: the rows' own rule again")
ns.Book = nil

-- Icon fill: Blizzard's CircleMask sits 3 units inside the frame at any size, so the masked icon / frame ratio is the native one.
for _, d in ipairs({ 30, 38, 64, 80 }) do
	local f = CreateFrame("Frame")
	local s = Slot.Skin(f)
	Slot.Size(f, d)
	local ratio = (d - 2 * pointOff(s.mask)) / d
	assert(math.abs(ratio - (d - 6) / d) < 1e-9 and pointOff(s.icon) == 0 and pointOff(s.border) == 0, "icon fills to the frame at " .. d)
end
do
	local f = CreateFrame("Frame")
	local s = Slot.Skin(f)
	Slot.Size(f, 40, 0.2, -0.005)
	local tl, br = s.icon.pts[1], s.icon.pts[2]
	assert(math.abs(tl[4] - 8) < 1e-9 and math.abs(tl[5] + 8 + 0.2) < 1e-9 and math.abs(br[5] - 8 + 0.2) < 1e-9, "iconDy moves the glyph, keeps its size")
	Slot.Size(f, 40)
	assert(math.abs(s.icon.pts[1][5] + 8 + 0.2) < 1e-9, "the nudge stays on a re-size")
end
assert(math.abs((30 - 6) / 30 - 24 / 30) < 1e-12 and math.abs((38 - 6) / 38 - 32 / 38) < 1e-12, "collapsed 24/30, expanded 32/38")

-- Linked elements: the targets follow the wheel's main button; a saved offset moves with it, a reset returns the default.
do
	ns.Dp = function(v) return v * 2 end
	ns.char.layout.wheel = nil
	element.apply(ns.Place("wheel"))
	local cx, cy = ns.Link.Center()
	assert(math.abs(cx - (1664 - 2 * 91)) < 1e-9 and math.abs(cy - (768 - 2 * 105)) < 1e-9, "main centre at 91 / 105 dp")
	local enemy = W.targets.enemy
	local function at(b)
		local p, W, H = b.pts[#b.pts], ns.Screen()
		local s = b.scale or 1
		local ox = p[3]:find("RIGHT") and W or p[3]:find("LEFT") and 0 or W / 2
		local oy = p[3]:find("BOTTOM") and -H or p[3]:find("TOP") and 0 or -H / 2
		return ox + p[4] * s, oy + p[5] * s
	end
	local ex, ey = at(enemy)
	assert(enemy.pts[#enemy.pts][3] == "BOTTOMRIGHT", "linked element follows wheel's corner anchor")
	assert(math.abs(ex - (cx + 2 * 55)) < 1e-9 and math.abs(ey + (cy - 2 * 38)) < 1e-9, "enemy at its default cluster offset")
	ns.char.layout.wheel = { point = "BOTTOMRIGHT", x = 100, y = 30, scale = 1, visible = true }
	element.apply(ns.Place("wheel"))
	local mx, my = at(enemy)
	assert(math.abs(mx - (ex - 200)) < 1e-9 and math.abs(my - (ey + 60)) < 1e-9, "wheel moved: enemy follows")
	ns.char.layout["target:enemy"] = { link = "wheel", x = 70, y = 10, scale = 1, visible = true }
	ns.Fire("FWT_LAYOUT", "target:enemy")
	local cx2, cy2 = ns.Link.Center()
	local sx, sy = at(enemy)
	assert(math.abs(sx - (cx2 + 140)) < 1e-9 and math.abs(sy + (cy2 - 20)) < 1e-9, "saved offset from the moved wheel")
	local l, t = ns.Link.Rect(ns.Place("target:enemy"), 10, 10)
	local ox, oy = ns.Link.Offset(l, t, 10, 10)
	assert(math.abs(ox - 70) < 1e-9 and math.abs(oy - 10) < 1e-9, "Rect and Offset round-trip")
	ns.char.layout["target:enemy"] = nil
	ns.char.layout.wheel = nil
	element.apply(ns.Place("wheel"))
	local rx, ry = at(enemy)
	assert(math.abs(rx - ex) < 1e-9 and math.abs(ry - ey) < 1e-9, "reset: back to the default cluster spot")
	flags.wheel = false
	element.apply(ns.Place("wheel"))
	assert(drivers[enemy].visibility == "hide", "wheel off: targets hidden")
	flags.wheel = true
	element.apply(ns.Place("wheel"))
	assert(drivers[enemy].visibility == "show" and enemy.parent == ns.Secure)
end

-- Cluster scale: a linked offset scales with the wheel, so Jump, Menu, Bags and Mic keep their spot against the arcs; Offset
-- undoes Rect at every scale; a linked button's own size keeps its own place.scale.
do
	ns.Dp = function(v) return v * 2 end
	local W0, H0 = ns.Screen()
	local linked = { jump = { x = -77, y = -83 }, menu = { x = 59, y = -79 }, bags = { x = 9, y = -77 }, mic = { x = -64, y = -82 } }
	local function slotAt(k)
		local s = W.Layout(W.GEO, ns.Dp).slots[1]
		local box = W.Layout(W.GEO, ns.Dp).box * k
		return W0 - box + s.x * k, H0 - s.y * k
	end
	local base = {}
	for _, k in ipairs({ 1, 0.7, 1.2 }) do
		ns.char.layout.wheel = { point = "BOTTOMRIGHT", x = 0, y = 0, scale = k, visible = true }
		element.apply(ns.Place("wheel"))
		local sx, sy = slotAt(k)
		for id, place in pairs(linked) do
			local l, t = ns.Link.Rect(place, 10, 10)
			local vx, vy = l + 5 - sx, t + 5 - sy
			base[id] = base[id] or { vx, vy }
			assert(math.abs(vx - base[id][1] * k) < 1e-9 and math.abs(vy - base[id][2] * k) < 1e-9, id .. " keeps its spot against the arcs at scale " .. k)
			local ox, oy = ns.Link.Offset(l, t, 10, 10)
			assert(math.abs(ox - place.x) < 1e-9 and math.abs(oy - place.y) < 1e-9, id .. " Offset(Rect(p)) == p at scale " .. k)
		end
		local enemy, cx, cy = W.targets.enemy, ns.Link.Center()
		local p = enemy.pts[#enemy.pts]
		assert(enemy.scale == 1 and p[3] == "BOTTOMRIGHT" and math.abs((W0 + p[4]) - (cx + 2 * 55 * k)) < 1e-9 and math.abs((-H0 + p[5]) + (cy - 2 * 38 * k)) < 1e-9, "target offset scales with the wheel at " .. k)
		ns.char.layout["target:enemy"] = { link = "wheel", x = 55, y = 38, scale = 1.2, visible = true }
		ns.Fire("FWT_LAYOUT", "target:enemy")
		p = enemy.pts[#enemy.pts]
		assert(enemy.scale == 1.2 and p[3] == "BOTTOMRIGHT" and math.abs((W0 + p[4] * 1.2) - (cx + 2 * 55 * k)) < 1e-9, "own scale sizes the button only at " .. k)
		ns.char.layout["target:enemy"] = nil
	end
	ns.char.layout.wheel = nil
	element.apply(ns.Place("wheel"))
end

-- Live geometry (per character, ns.char.wheel): defaults unchanged, counts hide slots that keep their spells, pages 1-4, gap guard.
do
	ns.SetPlace = function(id, place) ns.char.layout[id] = place; ns.Fire("FWT_LAYOUT", id) end
	local function relayout() element.apply(ns.Place("wheel")) end
	local function lay(cfg) ns.char.wheel = cfg; return W.Layout(W.Geo(), dp1), W.Geo() end
	local d, ok = W.Validate({})
	assert(ok and d.innerN == 5 and d.outerN == 7 and d.pages == 4 and d.linkSlots and d.scale == 1, "defaults pass the guard")
	local g0 = W.Geo()
	assert(g0.inner.r == 73 and g0.outer.r == 125 and g0.main == 64 and g0.dotR == 45, "no saved geometry: today's wheel")
	for i, s in ipairs(W.Layout(g0, dp1).slots) do assert(math.abs(s.x - spec.slots[i].x) < 1e-9 and math.abs(s.y - spec.slots[i].y) < 1e-9 and s.i == i, "default slot " .. i) end

	-- Counts: inner 3-5, outer 0-7; slot k of the outer row is button 5 + k.
	local l35 = lay({ innerN = 3, outerN = 0 })
	assert(#l35.slots == 3 and l35.slots[3].i == 3 and l35.slots[3].arc == "inner", "3 inner, no outer")
	local l57 = lay({ innerN = 5, outerN = 7 })
	assert(#l57.slots == 12 and l57.slots[6].i == 6 and l57.slots[12].i == 12)
	local l42 = lay({ innerN = 4, outerN = 2 })
	assert(#l42.slots == 6 and l42.slots[5].i == 6 and l42.slots[6].i == 7, "outer slots are buttons 6 and 7")
	assert(W.Reach(select(2, lay({ outerN = 0 }))) < W.Reach(g0), "no outer row: the chat may come closer")
	local v = W.Validate({ innerN = 9, outerN = -2, mainSize = 200, pages = 3.6, innerGap = 1 })
	assert(v.innerN == 5 and v.outerN == 0 and v.mainSize == 80 and v.pages == 4 and v.innerGap == 4, "clamped to LIMITS")

	-- Inner arc derived from the outer row's (nominal 7-slot) ends, for any arc and radii.
	for _, cfg in ipairs({ { arcStart = 170, arcSpan = 110, innerGap = 30 }, { arcStart = 156, arcSpan = 140, rowGap = 26, innerN = 4 }, {} }) do
		local l, geo = lay(cfg)
		local cx, cy = l.main.x, l.main.y
		local first = geo.outer.start + geo.outer.sector / 14
		local last = geo.outer.start + geo.outer.sector * 13 / 14
		local inner1, innerN = l.slots[1], l.slots[geo.inner.n]
		assert(math.abs((cy - inner1.y) - geo.outer.r * math.sin(math.rad(first))) < 1e-9, "inner first on the outer first slot's line")
		assert(math.abs((innerN.x - cx) - geo.outer.r * math.cos(math.rad(last))) < 1e-9, "inner last on the outer last slot's line")
	end

	-- Gap guard: neighbours in a row, main vs targets.
	local _, okRow, whyRow = W.Validate({ linkSlots = false, outerSlot = 44 })
	assert(not okRow and whyRow:find("^Outer row"), "tight outer row refused: " .. tostring(whyRow))
	local _, okMain, whyMain = W.Validate({ mainSize = 80 })
	assert(not okMain and whyMain:find("^Main button and target buttons"), "main into Clear refused: " .. tostring(whyMain))
	assert(select(2, W.Validate({ mainSize = 76 })), "a bigger main that fits passes")
	local unlinked = W.Validate({ linkSlots = false, outerSlot = 29.4 })
	assert(unlinked.outerSlot == 29 and W.Validate({ outerSlot = 29 }).outerSlot == 32, "whole dp; linked rows share the inner size")
	-- Sizes step 1 dp, defaults whole.
	for key, limit in pairs(W.LIMITS) do
		if key ~= "scale" and key ~= "arcStart" and key ~= "arcSpan" then assert(limit[3] == 1, key .. " steps 1") end
	end
	for key, v in pairs(W.DEFAULTS) do
		if type(v) == "number" then assert(v == math.floor(v), key .. " default whole") end
	end

	-- SetGeo in combat: stored now, applied after combat; hidden buttons keep their action slots.
	ns.char.wheel = nil
	relayout()
	combat = true
	for i = #fired, 1, -1 do fired[i] = nil end
	local calls = driverCalls
	assert(W.SetGeo({ innerN = 3, outerN = 4 }) and ns.char.wheel.innerN == 3 and ns.char.wheel.outerN == 4 and ns.char.wheel.mainSize == nil, "only changed keys saved")
	assert(fired[1][1] == "FWT_LAYOUT" and fired[1][2] == "wheel" and driverCalls == calls, "nothing secure in combat")
	assert(W.GetGeo().innerN == 3)
	regen()
	relayout()
	assert(drivers[buttons[3]].visibility == "show" and drivers[buttons[4]].visibility == "hide" and drivers[buttons[5]].visibility == "hide", "inner past 3 hidden")
	assert(drivers[buttons[9]].visibility == "show" and drivers[buttons[10]].visibility == "hide", "outer past 4 hidden")
	assert(rawget(buttons[4], "fwtArc") == nil and rawget(buttons[9], "fwtArc") and buttons[9].fwtArc.arc == "outer", "hidden buttons skip the turn")
	header:SetAttribute("state-page", 2)
	assert(buttons[4].attrs.spell == 604 and buttons[12].attrs.spell == 612, "hidden buttons keep their spells")
	ns.Fire("FWT_EDIT", true)
	assert(drivers[buttons[4]].visibility == "hide" and drivers[W.inner].visibility == "show", "Edit Mode keeps the count")
	ns.Fire("FWT_EDIT", false)
	assert(W.SetGeo({ outerN = 0 }))
	relayout()
	assert(drivers[W.outer].visibility == "hide", "outer row off")
	local bad, why = W.SetGeo({ mainSize = 80 })
	assert(not bad and why and ns.char.wheel.mainSize == nil, "refused change not stored")
	assert(W.SetGeo({ innerN = 5, outerN = 7 }) and ns.char.wheel == nil, "back to defaults: nothing saved")
	relayout()
	assert(drivers[buttons[4]].visibility == "show" and drivers[buttons[12]].visibility == "show" and drivers[W.outer].visibility ~= "hide", "slots come back")

	-- Pages: the header attribute drives the snippet; pages past N hide and an out-of-range page goes to 1.
	assert(W.DRAG_SNIPPET:find('GetAttribute("pages")', 1, true), "drag reads the configured page count")
	header:SetAttribute("state-page", 3)
	assert(W.SetGeo({ pages = 2 }))
	relayout()
	assert(header.attrs.pages == 2 and header.attrs["state-page"] == 1, "page 3 of 2 -> page 1")
	assert(drivers[dots[2]].visibility == "show" and drivers[dots[3]].visibility == "hide" and drivers[dots[4]].visibility == "hide", "2 badges")
	local l2 = W.Layout(W.GEO, dp1)
	assert(#l2.dots == 2 and math.abs(math.deg(math.atan(l2.dots[1].y - l2.main.y, l2.dots[1].x - l2.main.x)) % 360 - (360 - 200)) < 1e-6, "2 badges spread over the badge arc")
	local function swipe(to) return flick(left, to) end
	swipe(down)
	assert(header.attrs["state-page"] == 2, "next of 2")
	swipe(down)
	assert(header.attrs["state-page"] == 1, "wraps over 2 pages")
	swipe(up)
	assert(header.attrs["state-page"] == 2, "previous wraps to 2")
	assert(W.SetGeo({ pages = 1 }))
	relayout()
	assert(swipe(down) == false and header.attrs["state-page"] == 1 and drivers[dots[1]].visibility == "hide", "one page: no swipe, no badges")

	-- Scale is the wheel's place; Jump follows the lower arc ends.
	assert(W.SetGeo({ scale = 0.8 }) and ns.char.layout.wheel.scale == 0.8 and W.GetGeo().scale == 0.8 and ns.char.wheel.pages == 1)
	local jump0 = W.Jump(g0)
	local jumpWide = W.Jump(select(2, lay({ innerGap = 34, rowGap = 26 })))
	assert(jumpWide.x > jump0.x and jumpWide.size == 42, "wider wheel: Jump moves left")
	ns.char.wheel = { pages = 1 }
	assert(W.ResetGeo() and ns.char.wheel == nil and ns.char.layout.wheel.scale == 1, "reset: defaults and scale 1")
	relayout()
	assert(W.GEO.pages == 4 and header.attrs.pages == 4 and W.LIMITS.innerN[1] == 3 and W.LIMITS.outerN[2] == 7)
	-- A hand-edited set that fails the guard draws the default wheel.
	ns.char.wheel = { mainSize = 80 }
	assert(W.Geo().main == 64, "invalid saved set falls back to the defaults")
	ns.char.wheel = nil
end

-- Range: the native dot (the HotKey through ActionButton_UpdateRangeIndicator), red out of range only (no grey dot in range),
-- hidden without a target or a range; read from the entry's spell every 0.2 s and on a target change. No red disc, no slot read.
do
	header:SetAttribute("state-page", 1)
	W.SetEntry(1, 1, { kind = "spell", id = 772, name = "Rend" })
	local b, dot = buttons[1], buttons[1].HotKey
	assert(rawget(b, "fwtRange") == nil, "no red disc")
	UnitExists = function() return true end
	spellRange[772] = false
	combat = true
	ns.Fire("PLAYER_TARGET_CHANGED")
	assert(dot.shown and dot.color == RED, "out of range: red dot, in combat too")
	spellRange[772] = 1
	ns.Fire("PLAYER_TARGET_CHANGED")
	assert(not dot.shown, "in range: no dot, as the gamepad crossbar")
	spellRange[772] = SECRET
	ns.Fire("PLAYER_TARGET_CHANGED")
	assert(not dot.shown, "a secret answer reads as no range")
	spellRange[772] = nil
	ns.Fire("PLAYER_TARGET_CHANGED")
	assert(not dot.shown, "no range: hidden")
	UnitExists = function() return false end
	combat = false
end

-- Proc glow: SPELL_ACTIVATION_OVERLAY_GLOW_SHOW lights every button with that spell (any rank, by name) with the native alert
-- template made on our own button, 1.4x its size, start animation played; _HIDE stops and hides it. A button set later to a
-- glowing spell lights at once.
do
	header:SetAttribute("state-page", 1)
	W.SetEntry(1, 6, { kind = "spell", id = 7384, name = "Overpower" })
	W.SetEntry(1, 7, { kind = "spell", id = 6546, name = "Rend" })
	ns.Fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 7384)
	local alert = buttons[6].fgAlert
	assert(alert and alert.template == "ActionButtonSpellAlertTemplate" and alert.parent == buttons[6], "the native alert, on our button")
	assert(alert.shown and alert.ProcStartAnim.playing and alert.w == buttons[6]:GetWidth() * 1.4, "shown, 1.4x, start animation")
	assert(rawget(buttons[7], "fgAlert") == nil and rawget(buttons[1], "fgGlow") == nil, "other spells stay dark")
	ns.Fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 772)
	assert(buttons[7].fgGlow and buttons[1].fgGlow, "another rank of Rend lights both Rend buttons")
	W.SetEntry(1, 8, { kind = "spell", id = 7384, name = "Overpower" })
	assert(buttons[8].fgGlow, "set to a glowing spell: lit at once")
	ns.Fire("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", 7384)
	assert(not alert.shown and not alert.ProcStartAnim.playing and not buttons[6].fgGlow and not buttons[8].fgGlow, "hidden")
	ns.Fire("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", 772)
end

-- Cast art: UNIT_SPELLCAST_* for the player play ActionButtonTemplate's own cast, channel, interrupt and reticle frames on every
-- button with the spell; other units change nothing.
do
	local b = buttons[6]
	local anim, interrupt, reticle = b.SpellCastAnimFrame, b.InterruptDisplay, b.TargetReticleAnimFrame
	ns.Fire("UNIT_SPELLCAST_START", "target", "guid", 7384)
	assert(rawget(anim, "setup") == nil, "another unit's cast: nothing")
	ns.Fire("UNIT_SPELLCAST_START", "player", "guid", 7384)
	assert(anim.setup == 1 and b.fgCast == 1 and buttons[8].SpellCastAnimFrame.setup == 1 and rawget(buttons[1].SpellCastAnimFrame, "setup") == nil, "cast fill on the spell's buttons")
	ns.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 7384)
	assert(anim.burst and b.fgCast == nil, "success: the end burst")
	ns.Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "guid", 7384)
	assert(anim.setup == 2 and b.fgCast == 2, "channel")
	ns.Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "guid", 7384)
	assert(anim.shown == false and interrupt.shown and b.fgCast == nil, "interrupted: cast hidden, the interrupt flash")
	ns.Fire("UNIT_SPELLCAST_RETICLE_TARGET", "player", "guid", 7384)
	assert(reticle.shown and not interrupt.shown, "reticle while it waits for a target")
	ns.Fire("UNIT_SPELLCAST_RETICLE_CLEAR", "player", "guid", 7384)
	assert(not reticle.shown, "reticle cleared")
end

-- Migration: once, out of combat, after the bars loaded: every old wheel slot (sets 1-10, all 12 buttons) is read into its set,
-- Max records kept, mounts as their spell; the slots are left as they are. Never over an edit, never twice.
do
	ns.char.wheelSets = nil
	ns.Actions = { MaxSlots = function() return { [2] = "Rend" } end }
	C_MountJournal = { GetMountInfoByID = function(id) return "Horse", 458 end }
	assert(W.Migrate() == false and ns.char.wheelSets.migrated == nil, "bars not loaded yet: waits")
	oldSlots = { [1] = { "spell", 78 }, [2] = { "spell", 772 }, [3] = { "macro", 3 }, [62] = { "item", 6948 }, [86] = { "spell", 71 }, [120] = { "summonmount", 9 }, [121] = { "spell", 5 }, [40] = { "flyout", 1 } }
	slotsWithAction[1] = true
	combat = true
	assert(W.Migrate() == false, "not in combat")
	combat = false
	slotCalls = 0
	local dirtyBefore = dirtyCount
	assert(W.Migrate() == true and ns.char.wheelSets.migrated == 1, "migrated")
	assert(dirtyCount > dirtyBefore, "the migration marks the data dirty")
	local e = function(set, i) return W.Entry(set, i) end
	assert(e(1, 1).id == 78 and not e(1, 1).max and e(1, 2).id == 772 and e(1, 2).max and e(1, 2).name == "Rend", "page 1, Max kept")
	assert(e(1, 3).kind == "macro" and e(1, 3).id == "Charge macro", "macro by name")
	assert(e(6, 2).kind == "item" and e(6, 2).id == 6948, "bar 6 (wheel page 2)")
	assert(e(8, 2).id == 71, "stance set 8 (defensive stance) keeps its own")
	assert(e(10, 12).id == 458, "a mount becomes its spell")
	assert(e(4, 4) == nil and W.Entry(11, 1) == nil, "a flyout and the possess page are not ours")
	assert(slotCalls == 0, "the old slots stay: Blizzard's bars share them")
	header:SetAttribute("state-page", 1)
	assert(buttons[2].attrs.spell == "Rend" and buttons[1].attrs.spell == 78, "the buttons show the migrated set")
	oldSlots[1] = { "spell", 99 }
	assert(W.Migrate() == false and e(1, 1).id == 78, "runs once")

	-- SyncBars: the same copy on demand, any number of times. Each refusal says why and changes nothing.
	local char, v, dirtyAt = ns.char, ns.char.wheelSets.v, dirtyCount
	local function refused(why)
		local ok, got = W.SyncBars()
		assert(ok == false and got == why, "refused: " .. tostring(got))
		assert(char.wheelSets.v == v and dirtyCount == dirtyAt and char.wheelSets[1][1].id == 78 and buttons[1].attrs.spell == 78, why .. ": nothing changed")
	end
	combat = true
	refused("Sync after combat")
	combat, ns.char = false, nil
	refused("not loaded")
	ns.char, cursor = char, "spell"
	refused("Put down what you're holding first")
	cursor, slotsWithAction[1] = nil, nil
	refused("Your action bars are empty")
	slotsWithAction[1] = true

	-- Slot 1 changed, 2 keeps its Max spell, 3 emptied, 4 a flyout over a wheel spell, 5 a stale Max record, 86 a stance's slot.
	local maxSlots = { [2] = "Rend", [5] = "Rend" }
	ns.Actions = { MaxSlots = function() return maxSlots end }
	assert(W.SetEntry(1, 4, spellAt(1, 4)))
	oldSlots[3], oldSlots[4], oldSlots[5], oldSlots[86] = nil, { "flyout", 1 }, { "spell", 7384 }, { "spell", 2458 }
	dirtyAt = dirtyCount
	assert(W.SetEntry(1, 1, W.Entry(1, 1)) and W.CanUndo(), "an edit to undo")
	assert(W.SyncBars() == true and char.wheelSets.migrated == 1, "synced after the migration")
	assert(not W.CanUndo(), "a sync leaves no older edit to undo")
	assert(dirtyCount > dirtyAt, "a sync marks the data dirty")
	assert(e(1, 1).id == 99 and buttons[1].attrs.spell == 99 and buttons[1].fgEntry.id == 99, "a changed slot, on the button too")
	assert(e(1, 2).max and buttons[2].attrs.spell == "Rend", "a matching Max record is kept")
	assert(e(1, 3).id == "Charge macro" and e(1, 4).id == 104, "an empty slot and a flyout keep the wheel's entry")
	assert(e(1, 5).id == 7384 and not e(1, 5).max and buttons[5].attrs.spell == 7384, "a stale Max record: the exact rank")
	assert(maxSlots[2] == "Rend" and maxSlots[5] == "Rend", "the records stay")
	assert(e(8, 2).id == 2458 and header.attrs["s8-2-spell"] == 2458, "a stance's set follows")
	oldSlots[1] = { "spell", 100 }
	assert(W.SyncBars() == true and e(1, 1).id == 100, "syncs again")
	assert(slotCalls == 0, "a sync touches no action slot")
	oldSlots, slotsWithAction[1] = {}, nil
	ns.Actions = nil

	-- A mount saved on the wheel as its spell goes by name from the next login on: the game ignores one cast by ID.
	C_MountJournal = { GetMountFromSpell = function(id) return id == 18990 and 7 or nil end }
	spellNames[18990] = "Brown Kodo"
	char.wheelSets[1][1] = { kind = "spell", id = 18990 }
	ns.Fire("FWT_READY")
	assert(header.attrs["s1-1-spell"] == "Brown Kodo" and buttons[1].attrs.spell == "Brown Kodo", "a saved mount by name, on the button too")
	assert(e(1, 1).id == 18990 and buttons[5].attrs.spell == 7384, "stored by ID, a rank still cast by its ID")
	C_MountJournal = nil
end

-- A client without the gamepad atlases keeps the old ring look.
missingAtlas["gamepad-actionbar-circleslot-border-normal"] = true
missingAtlas["gamepad-targeting-hostile"] = true
local ns2 = { app = {}, Secure = ns.Secure, char = { page = 1, layout = {} }, Dp = ns.Dp, Get = ns.Get, On = ns.On, Listen = function() end, Fire = function() end, AfterCombat = function(_, fn) fn() end, Element = function(def) return def end, Place = function() return {} end }
ForeverGoUI = ns2
assert(loadfile(TOUCH .. "Slotless.lua"))("ForeverGo", ns2)
ForeverGoUI = ns2
assert(loadfile(TOUCH .. "Wheel.lua"))("ForeverGo", ns2)
assert(not ns2.Slot.Native() and ns2.Wheel.buttons[1].fwtSlot.border.atlas == "talents-node-circle-yellow", "fallback look")
local fb = ns2.Wheel.buttons[1]
assert(rawget(fb.InterruptDisplay.Base.Base, "atlas") == nil and rawget(fb.TargetReticleAnimFrame.Base, "atlas") == nil and rawget(fb.AutoCastOverlay.Corners, "atlas") == nil, "no atlases: template art kept")
missingAtlas["UI-HUD-ActionBar-IconFrame-Flash"] = true
ns2.Slot.Flash(ns2.Wheel.main, true)
assert(ns2.Wheel.main.fwtSlot.selected.shown and rawget(ns2.Wheel.main.fwtSlot, "flash") == nil, "no flash atlas: the selected frame")
assert(rawget(ns2.Wheel.targets.enemy, "fwtSlot") and ns2.Wheel.targets.enemy.icon.texture:find("RaidTargetingIcon_8", 1, true), "no crosshair atlas: the old raid mark")

-- Background shadow: off by default; one Blizzard soft round bloom tinted black on a mouse-off BACKGROUND-strata child of the
-- header, centred on the main button, the cluster inside its dark half, so it scales and hides with the wheel; the setting shows
-- it at once, in combat too, without touching the frame or the mouse.
do
	local shade = W.shade
	ns.Dp = function(v) return v * 2 end
	element.apply(ns.Place("wheel"))
	assert(shade.parent == header and shade.strata == "BACKGROUND" and shade.tex.atlas == "shop-toast-token-glow", "shadow under the cluster")
	assert(shade.mouse == false and rawget(header, "mouse") ~= true and rawget(W.inner, "mouse") ~= true and rawget(W.outer, "mouse") ~= true, "click-through: nothing under it takes the mouse")
	local v = shade.tex.vertex
	assert(v[1] == 0 and v[2] == 0 and v[3] == 0 and shade.tex.alpha == 0.65, "tinted black")
	assert(shade.tex.shown == false, "off by default")
	local p = shade.pts[#shade.pts]
	local m = W.Layout(W.GEO, ns.Dp).main
	assert(p[1] == "CENTER" and p[2] == header and p[4] == m.x and p[5] == m.y and math.abs(shade.w - 2 * 2 * (W.GEO.outer.r + W.GEO.outer.slot / 2) / 0.45) < 1e-9, "centred on main, the cluster edge at 45% of its radius")
	assert(shade.w / 2 > 2 * 2 * (W.GEO.outer.r + W.GEO.outer.slot / 2), "bigger than the whole cluster")
	local w0, pts0 = shade.w, #shade.pts
	combat = true
	flags.wheelShadow = true
	ns.Fire("FWT_SETTING", "wheelShadow")
	assert(shade.tex.shown == true, "on")
	flags.wheelShadow = nil
	ns.Fire("FWT_SETTING", "wheelShadow")
	assert(shade.tex.shown == false, "off again")
	assert(shade.w == w0 and #shade.pts == pts0 and shade.mouse == false, "combat toggles only the texture, still click-through")
	regen()
end

-- Slot.SetCooldown: SetCooldown refuses secrets from addon code, so a secret answer leaves the widget as it was; plain ones keep
-- CooldownFrame_Set's rule.
do
	local cd = {}
	function cd:SetCooldown(st, d) self.cd = { st, d } end
	function cd:Clear() self.cd = nil end
	cd.cd = { "kept" }
	ns.Slot.SetCooldown(cd, SECRET, SECRET, SECRET)
	assert(cd.cd[1] == "kept", "secret: SetCooldown never called, the widget kept")
	ns.Slot.SetCooldown(cd, 10, 6, 1) assert(cd.cd[2] == 6, "plain running cooldown")
	ns.Slot.SetCooldown(cd, 10, 6, 0) assert(cd.cd == nil, "disabled: cleared")
	ns.Slot.SetCooldown(cd, 10, 6) assert(cd.cd[2] == 6) ns.Slot.SetCooldown(cd, 0, 0) assert(cd.cd == nil, "no duration: cleared")
	ns.Slot.SetCooldown(nil, 1, 2)
end

-- A spellbook slot tap suppresses the secure action for one click. Closing the book restores casting.
do
	local b, picked = buttons[1], nil
	ns.Book = { ChooseSlot = function(slot) picked = slot return true end }
	b.scripts.PreClick(b, "LeftButton")
	assert(picked == b and b.attrs.type == nil, "no cast during assignment")
	b.hooks.PostClick(b)
	assert(b.attrs.type == "spell", "restore the spell after the tap")
	ns.Book = nil
	b.scripts.PreClick(b, "LeftButton")
	assert(b.attrs.type == "spell", "tap still casts outside the book")
end

-- Undo one completed change, including both ends of moves and swaps, never a later unrelated quick button.
do
	local a, b = W.Entry(1, 1), W.Entry(1, 2)
	assert(W.SetEntry(1, 1, b, { set = 1, i = 2, entry = a }))
	assert(W.Entry(1, 1) == b and W.Entry(1, 2) == a)
	combat = true
	assert(not W.CanUndo() and not W.Undo(), "no protected changes in combat")
	combat = false
	assert(W.Undo() and not W.CanUndo() and not W.Undo(), "single step")
	assert(W.Entry(1, 1) == a and W.Entry(1, 2) == b and buttons[2].attrs.spell == "Rend")
	assert(W.SetEntry(1, 1, nil) and W.Undo() and W.Entry(1, 1) == a)
	assert(W.SetEntry(1, 1, b) and W.Undo() and W.Entry(1, 1) == a)
	local quick, saved = a
	ns.char.quick = { v = 3 }
	ns.Buttons = { SetQuick = function(i, entry) assert(i == 2) quick = entry return true end }
	assert(W.SetEntry(1, 1, b, { quick = 2, entry = b }) and W.Undo())
	assert(quick == b and W.Entry(1, 1) == a, "swap with a quick button")
	ns.RemoveQuick = function(i) assert(i == 3) quick = nil return true end
	assert(W.SetEntry(1, 1, nil, { quick = 3, added = true }) and W.Undo())
	assert(quick == nil and W.Entry(1, 1) == a, "undo a drop on the world")
	ns.Buttons.RestoreQuick = function(i, entry, place) assert(i == 1) quick, saved = entry, place return true end
	assert(W.SetEntry(1, 1, b, { quick = 1, removed = true, entry = b, place = { x = 34 } }) and W.Undo())
	assert(quick == b and saved.x == 34 and W.Entry(1, 1) == a)
	assert(W.SetEntry(1, 1, b, { quick = 2, entry = b }))
	ns.char.quick.v = 4
	assert(not W.CanUndo() and not W.Undo() and W.Entry(1, 1) == b, "refuse stale quick reference")
end

-- Macros with one name (issue #5): each slot runs its own, in stored sets too, through swaps, Undo and moved indexes.
do
	local list = { { " ", "/cast A" }, { " ", "/cast B" }, { "Mine", "/cast M" } }
	local info, count = GetMacroInfo, GetNumMacros
	GetNumMacros = function() return #list, 0 end
	GetMacroInfo = function(i) local m = list[i] if m then return m[1], 7, m[2] end end
	ns.Fire("UPDATE_MACROS")
	local S = ns.Slotless
	local a, b, mine = S.MacroEntry(" ", 1), S.MacroEntry(" ", 2), S.MacroEntry("Mine", 3)
	local function run(i) return buttons[i].attrs.type == "macro" and buttons[i].attrs.macro end
	assert(W.SetEntry(1, 1, a) and W.SetEntry(1, 2, b) and W.SetEntry(1, 3, mine) and W.SetEntry(3, 1, b))
	assert(run(1) == 1 and run(2) == 2 and run(3) == "Mine", "each its own")
	assert(W.SetEntry(1, 1, b, { set = 1, i = 2, entry = a }) and run(1) == 2 and run(2) == 1, "swapped")
	assert(W.Undo() and run(1) == 1 and run(2) == 2, "swap undone")
	local function stored(index)
		for _, v in pairs(header.attrs) do if v == index then return true end end
	end
	assert(not stored(3))
	combat = true
	table.insert(list, 1, { " ", "/cast New" })
	ns.Fire("UPDATE_MACROS")
	assert(run(1) == 1 and not stored(3), "nothing is set in combat")
	combat = false
	regen()
	assert(run(1) == 2 and run(2) == 3 and run(3) == "Mine", "each follows its macro")
	assert(stored(3), "the stored set follows too")
	table.remove(list, 2)
	ns.Fire("UPDATE_MACROS")
	assert(not run(1) and run(2) == 2, "a deleted one runs nothing, the other stays")
	GetMacroInfo, GetNumMacros = info, count
end

print("wheel_spec: ok")
