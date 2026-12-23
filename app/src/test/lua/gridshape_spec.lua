-- Run from the repo root: lua app/src/test/lua/gridshape_spec.lua
-- Round and square: the art of every button for all and for one, the press, cooldown and cast effects, and a wheel that stays round.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local CIRCLE, SQUARE = "gamepad-actionbar-circleslot-", "gamepad-actionbar-squareslot-"

local function boot(class)
	world.class, world.pet = class, class == "HUNTER"
	return world.boot({ forms = 3, char = { quickSeed = 1, quick = { n = 1, slotless = 1, list = { spell(9) } }, wheelSets = { v = 1, migrated = 1, [1] = { spell(1), spell(2) } } } })
end
local function check(ns, f, square, what)
	local s = assert(rawget(f, "fwtSlot"), what)
	local kind = square and SQUARE or CIRCLE
	assert(s.border.atlas == kind .. "border-normal", what .. " frame " .. tostring(s.border.atlas))
	assert(s.mask.atlas == (square and "SquareMask" or "CircleMask") and s.shadow.atlas == kind .. "dropshadow", what .. " mask")
	assert(s.selected.atlas == kind .. "border-selected" and s.hover.atlas == kind .. "border-hover", what .. " selected and hover")
	if s.action then assert(f.CheckedTexture.atlas == kind .. "border-selected", what .. " checked") end
	-- A press changes the frame only, so it also works in a fight.
	world.combat = true
	ns.Slot.Press(f, true)
	assert(s.border.atlas == kind .. "border-pressed", what .. " pressed")
	ns.Slot.Press(f, false)
	world.combat = false
	assert(s.border.atlas == kind .. "border-normal", what .. " released")
	world.check()
end

for _, class in ipairs({ "WARRIOR", "HUNTER" }) do
	local ns = boot(class)
	local Grid = ns.Grid
	local function skip(name) return name:find("TouchGrid", 1, true) ~= nil end
	local before = world.snapshot(skip)
	Grid.SetMode("grid")
	local grid = Grid.Data()
	local function frames()
		local out = {}
		for id in pairs(Grid.Live().set) do
			local f = Grid.Frame(id)
			if id == "pet" then
				out[ForeverywhereTouchPet], out[ForeverywhereTouchPet1] = id, id
			elseif f and rawget(f, "fwtSlot") then
				out[f] = id
			end
		end
		return out
	end
	local function all(want)
		local n = 0
		for f, id in pairs(frames()) do
			check(ns, f, want(id), id)
			n = n + 1
		end
		assert(n >= 24 + 8, "buttons: " .. n)
	end
	-- 1. Round at first, then all square, then one of them round.
	all(function() return false end)
	grid.shape = "square"
	Grid.Changed() Grid.Apply()
	all(function() return true end)
	for _, item in ipairs(Grid.AppPlaces().items) do assert(item.square, item.id .. " in the app") end
	grid.items.s1[7], grid.items.main[7] = "round", "round"
	Grid.Changed() Grid.Apply()
	all(function(id) return id ~= "s1" and id ~= "main" end)

	-- 2. The wheel is round, exactly as before.
	Grid.SetMode("wheel")
	world.update()
	local after = world.snapshot(skip)
	for name, text in pairs(before) do
		local slot, now = text:match("slot %S+ (%S+ %S+)"), after[name]:match("slot %S+ (%S+ %S+)")
		assert(slot == now, name .. ": " .. tostring(slot) .. " / " .. tostring(now))
	end
	for _, b in ipairs(ns.Wheel.buttons) do check(ns, b, false, "wheel") end
	check(ns, ns.Wheel.main, false, "wheel main")
end

-- 3. An action button's effects, both ways: cooldowns, interrupt, reticle, autocast, cast.
local ns = boot("WARRIOR")
local Slot = ns.Slot
local function part(parent, ...)
	local f = CreateFrame("Frame", nil, parent)
	for _, key in ipairs({ ... }) do f[key] = f:CreateTexture() end
	return f
end
local b = CreateFrame("CheckButton", "SpecButton", UIParent, "ActionButtonTemplate")
b:SetSize(40, 40)
b.InterruptDisplay = part(b)
b.InterruptDisplay.Base, b.InterruptDisplay.Highlight = part(b, "Base"), part(b, "Mask", "HighlightTexture")
b.InterruptDisplay.Highlight.AnimIn = { Translation = { SetOffset = function() end } }
b.TargetReticleAnimFrame, b.AutoCastOverlay = part(b, "Base", "Mask", "Highlight"), part(b, "Corners", "Mask", "Shine")
b.lossOfControlCooldown = CreateFrame("Cooldown", nil, b)
local cast = part(b)
cast.Fill, cast.EndBurst = part(b, "InnerGlowTexture", "CastFill", "FillMask"), part(b, "GlowRing", "EndMask")
cast.Fill.CastingAnim = { CastFillTranslation = { SetOffset = function() end } }
cast.SetupAnimAtlases = function() end
b.SpellCastAnimFrame = cast
local swipes = {}
for _, key in ipairs({ "cooldown", "lossOfControlCooldown" }) do rawset(b[key], "SetSwipeTexture", function(_, file, red) swipes[key] = { file, red } end) end
Slot.SkinAction(b)
Slot.Size(b, 40)
local function effects(kind, mask, inset, out, corners, fill)
	assert(b.InterruptDisplay.Base.Base.atlas == kind .. "interrupt" and b.InterruptDisplay.Highlight.Mask.atlas == kind .. mask)
	assert(b.InterruptDisplay.Base.points[1][4] == inset and b.InterruptDisplay.Highlight.Mask.points[1][4] == -out, "interrupt anchors")
	assert(b.TargetReticleAnimFrame.Base.atlas == kind .. "aoetarget" and b.TargetReticleAnimFrame.Mask.atlas == kind .. "aoetarget-mask", "reticle")
	assert(b.AutoCastOverlay.Corners.atlas == kind .. "petautocastcorners" and b.AutoCastOverlay.Corners.points[1][4] == corners, "autocast")
	cast.SetupAnimAtlases(cast, false)
	assert(cast.Fill.InnerGlowTexture.atlas == kind .. "casting" and cast.EndBurst.EndMask.atlas == kind .. "castend-mask" and cast.Fill.FillMask.atlas == fill, "cast")
	cast.SetupAnimAtlases(cast, true)
	assert(cast.Fill.InnerGlowTexture.atlas == kind .. "channel", "channel")
end
effects(CIRCLE, "interrupt-mask", 3, 3, 3, "CircleMask")
local round = swipes.cooldown[1]
for _ = 1, 2 do
	Slot.Shape(b, true)
	effects(SQUARE, "interrupt_mask", 1, 4, 4, "UI-HUD-ActionBar-IconFrame-Mask")
	assert(cast.Fill.InnerGlowTexture.w == 34 and cast.EndBurst.EndMask.w == 57, "the game's expanded square sizes")
	assert(swipes.cooldown[1] ~= round and swipes.cooldown[2] == 0 and swipes.lossOfControlCooldown[2] == 0.17, "square swipe, its own colour")
	Slot.Shape(b, false)
	effects(CIRCLE, "interrupt-mask", 3, 3, 3, "CircleMask")
	assert(swipes.cooldown[1] == round and rawget(b, "fwtSlot").square == nil, "round again")
end
local g, f, m, d = Slot.CastOffsets(32, true)
assert(g == -4 and f == -4 and m == 10 and d == 11, "the game's collapsed square sizes")

-- 4. A client without the square art: a plain square without a frame, and the round look back.
local find = C_Texture.GetAtlasInfo
C_Texture.GetAtlasInfo = function(name) return not name:find("squareslot") and find(name) or nil end
ns = boot("WARRIOR")
ns.Grid.SetMode("grid")
ns.Grid.Data().shape = "square"
ns.Grid.Changed() ns.Grid.Apply()
local s = rawget(ns.Grid.Bar.buttons[1], "fwtSlot")
ns.Slot.Press(ns.Grid.Bar.buttons[1], true) ns.Slot.Press(ns.Grid.Bar.buttons[1], false)
assert(not s.border.shown and s.mask.atlas == nil and s.mask.texture:find("WHITE8X8"))
ns.Grid.SetMode("wheel")
ns.Slot.Shape(ns.Grid.Bar.buttons[1], false)
assert(s.border.shown and s.mask.atlas == "CircleMask" and s.border.atlas == CIRCLE .. "border-normal")
C_Texture.GetAtlasInfo = find

io.write("gridshape_spec ok\n")
