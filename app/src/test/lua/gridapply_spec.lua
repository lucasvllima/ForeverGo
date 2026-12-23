-- Run from the repo root: lua app/src/test/lua/gridapply_spec.lua
-- A grid on the screen: every button on its place and only there, gap, opacity, "Target only" and hidden buttons, in combat too; the
-- switch from the wheel and back, which leaves the wheel exactly as it was and never moves anything that is not on the grid.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")

local function near(a, b, what) assert(math.abs(a - b) < 0.02, ("%s: %.3f, want %.3f"):format(what, a, b)) end
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local function copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end
local function same(a, b, path)
	assert(type(a) == type(b), path)
	if type(a) ~= "table" then return assert(a == b, path .. ": " .. tostring(a) .. " / " .. tostring(b)) end
	for k in pairs(a) do same(a[k], b[k], path .. "." .. tostring(k)) end
	for k in pairs(b) do assert(a[k] ~= nil, path .. "." .. tostring(k)) end
end
-- A wheel its player has changed: moved, scaled, quick buttons, a changed bags button, one button off.
local function wheelChar()
	return {
		quickSeed = 1, quick = { n = 2, v = 3, slotless = 1, list = { spell(11), spell(12) } },
		wheelSets = { v = 1, migrated = 1, [1] = { spell(101), spell(102), nil, spell(104) }, [6] = { spell(601) } },
		buttons = { bags = { kind = "spell", spell = 77, name = "Spell 77", icon = "i77" } },
		layout = { wheel = { point = "BOTTOMRIGHT", x = 12, y = 9, scale = 1.1, visible = true }, ["quick:2"] = { point = "BOTTOMRIGHT", x = 300, y = 120, scale = 1.2, visible = true },
			["target:clear"] = { link = "wheel", x = 40, y = -60, scale = 1, visible = false }, pet = { point = "TOPRIGHT", x = 60, y = 140, scale = 0.9, visible = true } },
	}
end

local FRAME = { main = "ForeverywhereTouchMain", enemy = "ForeverywhereTouchTargetEnemy", friend = "ForeverywhereTouchTargetFriend", clear = "ForeverywhereTouchTargetClear",
	page = "ForeverywhereTouchGridPage", menu = "ForeverywhereTouchMenu", bags = "ForeverywhereTouchBags" }
local ns
local function frameOf(id)
	if id == "main" then return ns.Wheel.main end
	if id == "enemy" or id == "friend" or id == "clear" then return ns.Wheel.targets[id] end
	local kind, i = id:match("^(%a+)(%d+)$")
	if kind == "s" then return ns.Grid.Bar.buttons[tonumber(i)] end
	if kind == "q" then return world.named["ForeverywhereTouchQuick" .. i] end
	return world.named[FRAME[id]]
end

-- Every button: its touch area is its place, nothing else lies over it, and it is drawn smaller by the gap.
local function checkPlaces(what)
	local now, grid = ns.Grid.Live(), ns.Grid.Data()
	local m, k, n = now.m, now.k, 0
	for id, p in pairs(now.set) do
		do
			local f = assert(frameOf(id), id)
			local l, t, w, h = ns.Grid.Pixels(ns.Grid.Abs(p, m), m)
			local a, b, c, d = world.touch(f)
			near(a, l * k, what .. id .. " left") near(b, t * k, what .. id .. " top") near(c, (l + w) * k, what .. id .. " right") near(d, (t + h) * k, what .. id .. " bottom")
			assert(f:IsVisible(), what .. id .. " shown")
			if f.mouse then
				for _, s in ipairs({ { 0.5, 0.5 }, { 0.02, 0.02 }, { 0.98, 0.98 } }) do
					assert(world.at((l + w * s[1]) * k, (t + h * s[2]) * k) == f, what .. id .. " takes its taps")
				end
			end
			local pad = math.min(ns.Dp(grid.gap) / 2, math.min(w, h) * k * 0.2)
			near(f.w, math.min(w, h) * k - 2 * pad, what .. id .. " drawn")
			assert(ns.Grid.Clear(ns.Grid.Abs(p, m), m, ns.Grid.Keep()), what .. id .. " is over something that stays put")
			n = n + 1
		end
	end
	return n
end

-- What is on the grid: interact, targets, page, spells, quick buttons, bags and gear. Everything else has the same place, size and look on both.
local ON_GRID = { "TouchGrid", "TouchWheel", "TouchMain", "TouchTarget", "TouchQuick", "TouchBags", "TouchMenu" }
local function moves(name)
	for _, part in ipairs(ON_GRID) do if name:find(part, 1, true) then return true end end
	return false
end
local function gridOnly(name) return name:find("TouchGrid", 1, true) ~= nil end
-- A quick button that never was on the wheel stays hidden; that it now has a size changes nothing.
local function unused(text, now) return text:find("size nil nil", 1, true) and text:find("shown false", 1, true) and now and now:find("shown false", 1, true) end
local function compare(before, after, what)
	for name, text in pairs(before) do assert(unused(text, after[name]) or after[name] == text, ("%s: %s\n--- before\n%s\n--- after\n%s"):format(what, name, text, tostring(after[name]))) end
	for name in pairs(after) do assert(before[name], what .. ": new " .. name) end
end

-- 1. The wheel is the default, for new and existing characters. A saved grid that is not chosen changes nothing.
for _, class in ipairs({ "WARRIOR", "HUNTER" }) do
	world.class, world.pet = class, class == "HUNTER"
	for _, char in ipairs({ false, wheelChar() }) do
		ns = world.boot({ char = char and copy(char) or nil, forms = 3 })
		assert(not ns.Grid.On() and ns.char.mode == nil and ns.char.grid == nil, "the wheel")
		assert(not ns.Grid.Bar.header:IsShown())
		local before, saved, others = world.snapshot(gridOnly), copy(ns.char), world.snapshot(moves)
		for _, name in ipairs({ "KeyJUMP", "KeySTICK", "KeyMIC", "KeyCHAT", "KeyLATCH", "Stance", "Stance1", "Pet", "Pet1" }) do assert(others["ForeverywhereTouch" .. name], name) end
		local l, t, r, b = ns.Grid.BlockRect()
		local wl, wt, wr, wb = ns.Rect("wheel")
		assert(l == wl and t == wt and r == wr and b == wb, "the wheel's rectangle")

		-- 2. To Grid and back, twice.
		for trip = 1, 2 do
			assert(ns.Grid.SetMode("grid") and ns.Grid.On())
			world.update()
			assert(checkPlaces(class .. " ") >= 24 + 4)
			compare(others, world.snapshot(moves), class .. " not on the grid")
			for id in pairs(ns.Grid.Live().set) do assert(id == "main" or id == "enemy" or id == "friend" or id == "clear" or id == "page" or id == "menu" or id == "bags" or id:match("^[sq]%d+$"), id .. " on the grid") end
			assert(not world.named.ForeverywhereTouchWheelInner or not world.named.ForeverywhereTouchWheelInner:IsShown())
			for i, button in ipairs(ns.Wheel.buttons) do assert(not button:IsVisible(), "wheel slot " .. i .. " is gone") end
			assert(ns.Grid.SetMode("wheel") and not ns.Grid.On())
			world.update()
			world.check()
			compare(before, world.snapshot(gridOnly), class .. " trip " .. trip)
			local now = copy(ns.char)
			now.grid = nil
			same(saved, now, "saved")
			assert(not ns.Grid.Bar.header:IsShown())
		end

		-- 3. The next login on the wheel is the same as if there had never been a grid.
		local later = copy(ns.char)
		ns = world.boot({ char = later, forms = 3 })
		compare(before, world.snapshot(gridOnly), class .. " after a login")

		-- 4. A login on the grid shows the grid; the wheel is as before after that too.
		later = copy(ns.char)
		later.mode = "grid"
		later.grid = later.grid or { v = 3 }
		ns = world.boot({ char = later, forms = 3 })
		checkPlaces("login ")
		ns.Grid.SetMode("wheel")
		world.update()
		compare(before, world.snapshot(gridOnly), class .. " from a grid login")
	end
end
world.class, world.pet = nil, false

-- Gap, opacity, sizes and one button off.
ns = world.boot({ char = wheelChar(), forms = 3 })
ns.Grid.SetMode("grid")
local Grid = ns.Grid
local grid = Grid.Data()
grid.gap, grid.opacity, grid.pages = 12, 40, 2
grid.items.s20 = nil
grid.items.s24[5], grid.items.s24[6] = 2, 2
grid.hidden.s5, grid.hidden.friend = true, true
Grid.Changed() Grid.Apply() world.update()
checkPlaces("gap ")
assert(not frameOf("s5"):IsVisible() and not frameOf("friend"):IsVisible() and not frameOf("s20"):IsVisible(), "removed buttons are hidden")
local function shownAlpha(f) local a = 1 while f do a = a * (f.alpha or 1) f = rawget(f, "parent") end return a end
Grid.Bar.SetEntry(Grid.Bar.Ap(), 1, spell(9))
for _, id in ipairs({ "s1", "main", "enemy", "page", "q1", "menu", "bags" }) do near(shownAlpha(frameOf(id)), 0.4, id .. " opacity") end
for _, name in ipairs({ "KeyJUMP", "Stance1" }) do near(shownAlpha(world.named["ForeverywhereTouch" .. name]), 1, name .. " keeps its own") end
near(shownAlpha(frameOf("s3")), 0, "an empty button stays invisible")

-- "Target only": the game's own rule, so it also works in combat. A hidden one leaves its place to the camera.
grid.hidden = {}
local TARGET_ONLY = { "s1", "main", "enemy", "clear", "page", "q1", "bags" }
for _, id in ipairs(TARGET_ONLY) do grid.targetOnly[id] = true end
Grid.Changed() Grid.Apply() world.update()
local function centre(id) local l, t, r, b = world.touch(frameOf(id)) return (l + r) / 2, (t + b) / 2 end
local function seen(want, what)
	for _, id in ipairs(TARGET_ONLY) do
		assert(frameOf(id):IsVisible() == want, what .. id)
		assert((world.at(centre(id)) == frameOf(id)) == want, what .. id .. " taps")
	end
	assert(frameOf("s3"):IsVisible() and world.named.ForeverywhereTouchMenu:IsVisible())
end
seen(false, "no target: ")
assert(not ns.Wheel.Shown(), "no Use key either")
world.setTarget(true) seen(true, "target: ")
world.fight(true)
world.setTarget(false) seen(false, "lost in combat: ")
world.setTarget(true) seen(true, "gained in combat: ")
world.click(Grid.Bar.pager)
world.setTarget(false) seen(false, "page 2: ")
assert(select(2, Grid.SetMode("wheel")) and Grid.On(), "no switch in combat")
world.fight(false)

-- While editing they show without a target.
ns.Fire("FWT_EDIT", true)
for _, id in ipairs(TARGET_ONLY) do assert(frameOf(id):IsShown(), id .. " while editing") end
ns.Fire("FWT_EDIT", false)
seen(false, "after editing: ")

grid.targetOnly = {}
Grid.Changed() Grid.Apply()
-- Quick buttons keep their number and place; the wheel's are not touched.
local wheelQuick = copy(ns.char.quick)
local a, b = world.addQuick(spell(31)), world.addQuick(spell(32))
assert(a and b and a ~= b and frameOf("q" .. a).attrs.spell and frameOf("q" .. b):IsVisible())
checkPlaces("quick ")
local place = copy(grid.items["q" .. b])
assert(ns.RemoveQuick(a) and not frameOf("q" .. a):IsVisible() and grid.items["q" .. b][3] == place[3], "nothing else moves")
assert(not ns.RemoveQuick(a) and ns.Buttons.QuickEntry(b).id == 32)
same(wheelQuick, ns.char.quick, "wheel quick")

-- A control that is moved onto grid buttons, or grows, moves none of them. A new grid and moves go around it.
ns = world.boot({ char = { mode = "grid", grid = { v = 3 } }, forms = 3 })
Grid = ns.Grid
local before = copy(Grid.Live().set)
local s2 = Grid.At("s2")
local x, y = ns.Link.Offset(s2.l, s2.t, s2.w, s2.h)
local jump = ns.Place("key:JUMP")
jump.x, jump.y = x, y
ns.SetPlace("key:JUMP", jump)
world.forms = 6
ns.Fire("UPDATE_SHAPESHIFT_FORMS")
Grid.Apply()
same(before, Grid.Live().set, "nothing moves by itself")
local jl, _, jr = world.rect(world.named.ForeverywhereTouchKeyJUMP)
near((jl + jr) / 2, s2.l + s2.w / 2, "Jump is there")
for id, p in pairs((Grid.Arrange())) do assert(Grid.Clear(Grid.Abs(p, Grid.Live().m), Grid.Live().m, Grid.Keep()), id .. " goes around the moved Jump") end

-- The block other things keep clear of: the right side's buttons, without the stick.
ns = world.boot({ char = { mode = "grid", grid = { v = 3 } } })
Grid = ns.Grid
local l, t, r, bottom = Grid.BlockRect()
local W = ns.Screen()
assert(l > W * 0.5 and l < W * 0.7 and r > W * 0.9 and bottom > 700 and t < 400, ("block %.0f %.0f %.0f %.0f"):format(l, t, r, bottom))

-- An older grid is not read: it is made again from the wheel, at the next login on the grid or the next switch to it.
for _, mode in ipairs({ "grid", false }) do
	local char = wheelChar()
	char.mode, char.grid = mode or nil, { v = 1, rev = 7, split = 1, cell = 23.2, layout = "Rows", items = { main = { "R", "B", 2, 2, 4, 4 }, stick = { "L", "B", 0, 0, 8, 6 } }, sets = { [1] = { spell(5) } } }
	ns = world.boot({ char = char, forms = 3 })
	assert(ns.Grid.On() == (mode == "grid"))
	assert(ns.Grid.SetMode("grid"))
	local made = ns.char.grid
	assert(made.v == ns.Grid.VERSION and made.from == "wheel" and made.sets[1][1].id == 101 and not made.items.stick and made.items.main[5] == ns.Grid.MAIN and made.quick[1].id == 11)
	checkPlaces("made again ")
end

-- Another screen: the same saved places, and back again.
local saved = copy(ns.char.grid.items)
local function whole(v) return math.abs(v - math.floor(v + 0.5)) < 1e-6 end
for _, screen in ipairs({ { w = 1280, h = 720, density = 2, cutout = 0 }, { w = 2184, h = 1968, density = 2.6, cutout = 0 }, { w = 3120, h = 1440, density = 3.75, cutout = 30 } }) do
	ns = world.boot({ char = { mode = "grid", grid = { v = 3, items = copy(saved) } }, screen = screen })
	for id, p in pairs(saved) do for i = 1, 6 do assert(ns.char.grid.items[id][i] == p[i], "saved places stay") end end
	for id in pairs(ns.Grid.Live().set) do assert(ns.Grid.At(id).shown and frameOf(id):IsShown(), id) end
end
-- The game draws fewer pixels than the screen has: the cells are whole ones of the game's.
ns = world.boot({ char = { mode = "grid", grid = { v = 3 } }, pixels = { 2652, 1224 } })
assert(ns.Grid.Live().m.h == 1224 and whole(ns.Grid.At("s1").l / ns.Grid.Live().k) and whole(ns.Grid.Live().m.cell))
world.check()
io.write("gridapply_spec ok\n")
