-- Run from the repo root: lua app/src/test/lua/gridapply_spec.lua
-- A grid on the screen: every button on its place and only there, gap, opacity, "Target only" and hidden buttons, in combat too; the
-- switch from the wheel and back, which leaves the wheel exactly as it was; what the app is told.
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
	bags = "ForeverywhereTouchBags", page = "ForeverywhereTouchGridPage" }
local ns
local function frameOf(id)
	if id == "main" then return ns.Wheel.main end
	if id == "enemy" or id == "friend" or id == "clear" then return ns.Wheel.targets[id] end
	if id == "menu" then
		for _, def in ipairs(ns.Elements()) do if def.id == "menu" then return def.frame end end
	end
	local kind, i = id:match("^(%a+)(%d+)$")
	if kind == "s" then return ns.Grid.Bar.buttons[tonumber(i)] end
	if kind == "q" then return world.named["ForeverywhereTouchQuick" .. i] end
	if kind == "st" then return world.named["ForeverywhereTouchStance" .. i] end
	return world.named[FRAME[id]]
end

local function isApp(id) return ns.Grid.APP_KEY[id] ~= nil end

-- Every button: its touch area is its place, nothing else lies over it, and it is drawn smaller by the gap.
local function checkPlaces(what)
	local now, grid = ns.Grid.Live(), ns.Grid.Data()
	local m, k, n = now.m, now.k, 0
	for id, p in pairs(now.set) do
		if not isApp(id) and id ~= "pet" then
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
			n = n + 1
		end
	end
	return n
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
		assert(not ns.Grid.On() and ns.char.mode == nil and ns.char.grid == nil and ns.Grid.AppPlaces() == nil, "the wheel")
		assert(not ns.Grid.Bar.header:IsShown())
		local before, saved = world.snapshot(gridOnly), copy(ns.char)
		local l, t, r, b = ns.Grid.BlockRect()
		local wl, wt, wr, wb = ns.Rect("wheel")
		assert(l == wl and t == wt and r == wr and b == wb, "the wheel's rectangle")

		-- 2. To Grid and back, twice.
		for trip = 1, 2 do
			assert(ns.Grid.SetMode("grid") and ns.Grid.On())
			world.update()
			assert(checkPlaces(class .. " ") >= 24 + 7)
			assert(not world.named.ForeverywhereTouchWheelInner or not world.named.ForeverywhereTouchWheelInner:IsShown())
			for i, button in ipairs(ns.Wheel.buttons) do assert(not button:IsVisible(), "wheel slot " .. i .. " is gone") end
			assert(ns.Grid.SetMode("wheel") and not ns.Grid.On())
			world.update()
			world.check()
			compare(before, world.snapshot(gridOnly), class .. " trip " .. trip)
			local now = copy(ns.char)
			now.grid = nil
			same(saved, now, "saved")
			assert(ns.Grid.AppPlaces() == nil and not ns.Grid.Bar.header:IsShown())
		end

		-- 3. The next login on the wheel is the same as if there had never been a grid.
		local later = copy(ns.char)
		ns = world.boot({ char = later, forms = 3 })
		compare(before, world.snapshot(gridOnly), class .. " after a login")

		-- 4. A login on the grid shows the grid; the wheel is as before after that too.
		later = copy(ns.char)
		later.mode = "grid"
		later.grid = later.grid or { v = 1 }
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
grid.gap, grid.opacity = 12, 40
grid.items.s20 = nil
grid.items.s24[5], grid.items.s24[6] = 1, 1
grid.hidden.s5, grid.hidden.bags = true, true
Grid.Changed() Grid.Apply() world.update()
checkPlaces("gap ")
assert(not frameOf("s5"):IsVisible() and not frameOf("bags"):IsVisible() and not frameOf("s20"):IsVisible(), "removed buttons are hidden")
local function shownAlpha(f) local a = 1 while f do a = a * (f.alpha or 1) f = rawget(f, "parent") end return a end
Grid.Bar.SetEntry(Grid.Bar.Ap(), 1, spell(9))
for _, id in ipairs({ "s1", "main", "enemy", "menu", "page", "st1" }) do near(shownAlpha(frameOf(id)), 0.4, id .. " opacity") end
near(shownAlpha(frameOf("s3")), 0, "an empty button stays invisible")

-- "Target only": the game's own rule, so it also works in combat. A hidden one leaves its place to the camera. Gear, pet and the app's never.
grid.hidden = {}
local TARGET_ONLY = { "s1", "main", "enemy", "clear", "page", "bags", "st2" }
for _, id in ipairs(TARGET_ONLY) do grid.targetOnly[id] = true end
grid.targetOnly.menu, grid.targetOnly.jump = true, true
Grid.Changed() Grid.Apply() world.update()
local function centre(id) local l, t, r, b = world.touch(frameOf(id)) return (l + r) / 2, (t + b) / 2 end
local function seen(want, what)
	for _, id in ipairs(TARGET_ONLY) do
		assert(frameOf(id):IsVisible() == want, what .. id)
		assert((world.at(centre(id)) == frameOf(id)) == want, what .. id .. " taps")
	end
	assert(frameOf("menu"):IsVisible() and frameOf("s3"):IsVisible())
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

-- Stances: only with two forms or more, more than three beside the others. New ones appear out of combat.
local function stances() local n = 0 for i = 1, 10 do local f = frameOf("st" .. i) if f and f:IsVisible() then n = n + 1 end end return n end
grid.targetOnly = {}
for _, n in ipairs({ 0, 1, 2, 3, 6 }) do
	world.forms = n
	ns.Fire("UPDATE_SHAPESHIFT_FORMS")
	world.update()
	assert(stances() == (n > 1 and n or 0), n .. " stances")
	checkPlaces(n .. " forms ")
end

-- Quick buttons keep their number and place; the wheel's are not touched.
local wheelQuick = copy(ns.char.quick)
local a, b = ns.AddQuick(spell(31)), ns.AddQuick(spell(32))
assert(a and b and a ~= b and frameOf("q" .. a).attrs.spell and frameOf("q" .. b):IsVisible())
checkPlaces("quick ")
local place = copy(grid.items["q" .. b])
assert(ns.RemoveQuick(a) and not frameOf("q" .. a):IsVisible() and grid.items["q" .. b][3] == place[3], "nothing else moves")
assert(not ns.RemoveQuick(a) and ns.Buttons.QuickEntry(b).id == 32)
same(wheelQuick, ns.char.quick, "wheel quick")

-- The pet block: portrait and ten buttons, inside its place.
world.class, world.pet, world.forms = "HUNTER", true, 0
ns = world.boot({ char = { mode = "grid", grid = { v = 1 } } })
Grid = ns.Grid
local spot = ns.GridSpot("pet")
assert(spot.shown and world.named.ForeverywhereTouchPet:IsVisible())
for i = 1, 10 do
	local l, t, r, bottom = world.touch(world.named["ForeverywhereTouchPet" .. i])
	assert(l >= spot.l - 0.1 and t >= spot.t - 0.1 and r <= spot.l + spot.w + 0.1 and bottom <= spot.t + spot.h + 0.1, "pet button " .. i)
end
world.pet = false
world.update()
assert(not world.named.ForeverywhereTouchPet:IsVisible(), "no pet, no block")
world.class = nil

-- What the app gets. Fractions of the screen; the stamp rises with every change; places never change while editing.
ns = world.boot({ char = { mode = "grid", grid = { v = 1 } } })
Grid = ns.Grid
local function app() local out, list = {}, Grid.AppPlaces() for _, item in ipairs(list.items) do out[item.id] = item end return out, list.stamp, list end
local items, stamp, list = app()
for _, id in ipairs(Grid.APP_ITEMS) do assert(items[id] and items[id].x >= 0 and items[id].x + items[id].w <= 1 and items[id].y + items[id].h <= 1 and not items[id].hidden and not items[id].square, id) end
assert(list.gap == 3 and list.opacity == 100 and math.type(stamp) == "integer")
assert(Grid.AppPlaces() == list, "the same table while nothing changes")
grid = Grid.Data()
grid.hidden.chat, grid.items.jump[7] = true, "square"
Grid.Changed() Grid.Apply()
items = app()
assert(items.chat.hidden and items.jump.square and select(2, app()) > stamp)
stamp = select(2, app())
local before = items
world.fight(true)
ns.Fire("FWT_SHEET", true)
items = app()
local w, h = ns.Screen()
for i, id in ipairs({ "shift", "ctrl", "alt" }) do
	near(items[id].x * w, ns.Dp(3), id .. " at the left edge") near(items[id].w * w, ns.Dp(30), id) near(items[id].h * h, ns.Dp(30), id)
	near(h - items[id].y * h, ns.Dp(8 + 114 - (i - 1) * 42), id .. " in a column")
	assert(not items[id].hidden, id .. " stays usable")
end
assert(select(2, app()) == stamp + 1 and items.stick.x == before.stick.x, "in combat too, and only those three")
ns.Fire("FWT_SHEET", false)
items = app()
assert(items.shift.x == before.shift.x and items.chat.hidden and select(2, app()) == stamp + 2, "and back")
world.fight(false)
stamp = select(2, app())
grid.gap = 5
Grid.Changed() Grid.Apply()
assert(select(2, app()) > stamp and Grid.AppPlaces().gap == 5, "gap alone raises the stamp")
stamp = select(2, app())
local isOpen = ns.EditMode.IsOpen
ns.EditMode.IsOpen = function() return true end
grid.items.stick[3] = 1
Grid.Changed() Grid.Apply()
assert(select(2, app()) == stamp, "held back while the editor is open")
ns.EditMode.IsOpen = isOpen
Grid.Apply()
assert(select(2, app()) > stamp)

-- The block other things keep clear of: the right side's buttons, without the stick.
local l, t, r, bottom = Grid.BlockRect()
local W = ns.Screen()
assert(l > W * 0.4 and l < W * 0.6 and r > W * 0.9 and bottom > 700 and t < 400, "block")

-- No microphone key, no microphone.
ns = world.boot({ char = { mode = "grid", grid = { v = 1 } }, keys = { { rect = { 0.62, 0.85, 0.655, 0.925 }, key = "JUMP", point = "BOTTOMRIGHT", x = 168, y = 22, scale = 1, size = 42 } } })
Grid = ns.Grid
items = app()
assert(items.jump and not items.mic and not items.stick)

-- Every control the app has is listed, also one that is missing from the saved places. The first answer is there at login.
local first
ns = world.boot({ char = { mode = "grid", grid = { v = 1, items = { main = { "R", "B", 2, 2, 4, 4 } } } }, setup = function(core)
	core.Listen("PLAYER_ENTERING_WORLD", function() first = first or core.Grid.AppPlaces() end)
end })
assert(first and #first.items == 7, "listed and applied before the world is there")

-- Another screen: the same saved places, and back again.
local saved = copy(ns.char.grid.items)
for _, screen in ipairs({ { w = 1280, h = 720, density = 2, cutout = 0 }, { w = 2184, h = 1968, density = 2.6, cutout = 0 }, { w = 3120, h = 1440, density = 3.75, cutout = 30 } }) do
	ns = world.boot({ char = { mode = "grid", grid = { v = 1, items = copy(saved), layout = "Rows" } }, screen = screen, forms = 3 })
	checkPlaces(screen.w .. " ")
	for id, p in pairs(saved) do for i = 1, 6 do assert(ns.char.grid.items[id][i] == p[i], "saved places stay") end end
end
world.check()
io.write("gridapply_spec ok\n")
