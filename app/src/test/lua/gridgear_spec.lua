-- Run from the repo root: lua app/src/test/lua/gridgear_spec.lua
-- The menu's gear. On the grid: always bottom right, on top and working, whatever is saved and whatever fails in the grid code. On the
-- wheel: where Beta 5 had it. And the first login with an older grid: bags are on the screen at once.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local function copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end
local ns
local function middle(f) local l, t, r, b = world.rect(f) return (l + r) / 2, (t + b) / 2 end
local function alpha(f) local a = 1 while f do a, f = a * (f.alpha or 1), rawget(f, "parent") end return a end
local function gear() return world.named.ForeverywhereTouchMenu end
local function checkGear(what)
	local f = assert(gear(), what .. ": there")
	local l, t, r, b = world.rect(f)
	local W, H = ns.Screen()
	assert(math.abs(W - r - ns.Dp(16)) < 0.1 and math.abs(H - b - ns.Dp(10)) < 0.1 and math.abs(r - l - ns.Dp(32)) < 0.1, what .. ": bottom right, its own size")
	assert(f:IsVisible() and alpha(f) == 1 and world.at(middle(f)) == f, what .. ": on top")
	local opened = 0
	rawset(world.named.ForeverGoGameMenu, "RunAttribute", function() opened = opened + 1 end)
	world.hold(f, middle(f))
	assert(opened == 1, what .. ": a hold opens the game menu at once")
	world.leave(f)
	world.click(f)
	assert(world.named.ForeverywhereTouchMenuRail:IsShown(), what .. ": a tap opens the column")
	world.click(f)
	assert(not world.named.ForeverywhereTouchMenuRail:IsShown(), what .. ": and closes it")
end

-- 1. The first login with the owner's kind of grid: version 2, "Small", a square interact, moved places, changed buttons. Gear and bags are
-- there without another change of the grid (Dev 223 remembered the half made grid without them).
local function base(grid) return { mode = "grid", quickSeed = 1, buttonPlaces = 4, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, layout = {}, grid = grid } end
local function version2()
	local items = { main = { "R", "B", 6, 7, 6, 6, "square" }, enemy = { "R", "B", 1, 12, 3, 3 }, friend = { "R", "B", 1, 9, 3, 3 }, clear = { "R", "B", 1, 6, 3, 3 }, page = { "R", "B", 20, 2, 3, 3 } }
	for i = 1, 12 do items["s" .. i] = { "R", "B", 12 + 3 * ((i - 1) % 4), 7 + 3 * math.floor((i - 1) / 4), 3, 3, i == 3 and "square" or nil } end
	return { v = 2, rev = 41, from = "wheel", layout = "Small", cell = 11.6, shape = "round", gap = 5, opacity = 80, items = items, hidden = { clear = true }, targetOnly = { s2 = true }, quick = {},
		sets = { [1] = { spell(101), spell(102) }, [6] = { spell(601) } } }
end
for _, forms in ipairs({ 0, 3 }) do
	ns = world.boot({ char = base(version2()), forms = forms })
	assert(world.named.ForeverywhereTouchBags:IsVisible(), "bags right after the login")
	checkGear("version 2")
	assert(ns.Grid.Live().set.bags and not ns.char.grid.items.menu)
end

-- 2. A grid from Dev 223, with the gear on it, somewhere else. Everything else is kept, and the gear's old place is free.
local three = copy(ns.char.grid)
three.items.menu, three.hidden.menu = { "R", "B", 30, 20, 4, 4, "square" }, true
local want = copy(three)
want.items.menu, want.hidden.menu = nil, nil
local function same(a, b, path)
	if type(a) ~= "table" or type(b) ~= "table" then return assert(a == b, path .. ": " .. tostring(a) .. " / " .. tostring(b)) end
	for k in pairs(a) do same(a[k], b[k], path .. "." .. tostring(k)) end
	for k in pairs(b) do assert(a[k] ~= nil, path .. "." .. tostring(k)) end
end
ns = world.boot({ char = base(copy(three)), forms = 3 })
same(want, ns.char.grid, "grid")
assert(world.named.ForeverywhereTouchBags:IsVisible())
checkGear("version 3")
-- One without bags gets them back; one where the player removed them does not.
three.items.bags = nil
ns = world.boot({ char = base(copy(three)), forms = 3 })
assert(world.named.ForeverywhereTouchBags:IsVisible(), "bags are back")
same(want, ns.char.grid, "where they were")
want.hidden.bags = true
ns = world.boot({ char = base(copy(want)), forms = 3 })
assert(not world.named.ForeverywhereTouchBags:IsVisible(), "removed stays removed")

-- 3. A grid button saved where the gear is stays there; the gear is on top.
want.hidden.bags, want.items.s5 = nil, { "R", "B", 1, 1, 3, 3 }
ns = world.boot({ char = base(copy(want)), forms = 3 })
local Grid = ns.Grid
local a, b = Grid.Abs(Grid.Live().set.s5, Grid.Live().m), want.items.s5
assert(a.c == Grid.Live().m.cols - b[3] - b[5] and a.r == Grid.Live().m.rows - b[4] - b[6], "under the gear")
same(want.items.s5, ns.char.grid.items.s5, "saved place")
checkGear("a button under it")

-- 4. On the grid a moved, large and hidden gear is only saved: the wheel's.
local OLD = { point = "TOPLEFT", x = 300, y = 90, scale = 1.4, visible = false }
local function hub() ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end } end
local function box() for _, f in ipairs(world.frames) do local def = rawget(f, "def") if def and def.id == "menu" and f:IsVisible() then return f end end end
do
	local char = base(copy(want))
	char.quick = { n = 1, v = 3, slotless = 1, list = { spell(11) } }
	char.layout = { menu = copy(OLD), ["quick:1"] = { point = "BOTTOMRIGHT", x = 14, y = 8, scale = 1.2, visible = true } }
	ns = world.boot({ char = char, forms = 3 })
	checkGear("grid")
	hub()
	ns.EditMode.Enter()
	assert(gear():IsVisible() and not box(), "no box on the grid")
	ns.EditMode.Exit()
	checkGear("grid after Edit Mode")
	same(OLD, ns.char.layout.menu, "the wheel's place")
end

-- The wheel: each saved place as Beta 5 drew it (left, top, right, bottom, measured with its code), nil for hidden.
local function link(x, y, scale, visible) return { link = "wheel", x = x, y = y, scale = scale, visible = visible } end
local function corner(x, y, scale) return { point = "BOTTOMRIGHT", x = x, y = y, scale = scale, visible = true } end
local BETA5 = {
	{ "default", nil, nil, { 1568, 684, 1632, 748 } },
	{ "moved, with a moved wheel", link(-200, 120, 1, true), corner(80, 30, 1), { 890, 226, 954, 290 } },
	{ "large, with a large wheel", link(59, -79, 1.4, true), corner(0, 0, 1.4), { 1529.6, 650.4, 1619.2, 740 } },
	{ "an old screen place", { point = "TOPLEFT", x = 300, y = 90, scale = 1.2, visible = true }, nil, { 600, 180, 676.8, 256.8 } },
	{ "hidden", link(59, -79, 1, false), nil, nil },
}
local function checkWheel(what, at)
	assert(gear():IsVisible() == (at ~= nil), what .. ": shown as saved")
	for i, v in ipairs({ world.rect(gear()) }) do assert(not at or math.abs(v - at[i]) < 0.1, what .. ": place and size") end
end
for _, case in ipairs(BETA5) do
	local what, place, wheel, at = unpack(case, 1, 4)
	local char = base(nil)
	char.mode, char.layout = nil, { menu = copy(place), wheel = copy(wheel) }
	ns = world.boot({ char = char, forms = 3 })
	checkWheel(what, at)
	local saved = copy(ns.char.layout)
	assert((saved.menu == nil) == (place == nil))
	for trip = 1, 2 do
		assert(ns.Grid.SetMode("grid"))
		world.update()
		checkGear(what .. ", on the grid")
		local gl, gt = world.rect(gear())
		for id in pairs(ns.Grid.Live().set) do
			local _, _, r, b = world.rect(ns.Grid.Frame(id))
			assert(r <= gl or b <= gt, what .. ": a new grid keeps clear of the gear: " .. id)
		end
		assert(ns.Grid.SetMode("wheel"))
		world.update()
		checkWheel(what .. ", back on the wheel " .. trip, at)
		same(saved, ns.char.layout, "saved")
	end
	-- And after a login on the grid.
	local later = copy(ns.char)
	later.mode = "grid"
	ns = world.boot({ char = later, forms = 3 })
	checkGear(what .. ", a login on the grid")
	ns.Grid.SetMode("wheel")
	world.update()
	checkWheel(what .. ", from a login on the grid", at)
	same(saved, ns.char.layout, "saved")
end

-- Edit Mode on the wheel moves, sizes and hides it; Cancel, also from the grid's view, takes that back. It goes along with the wheel.
do
	local char = base(nil)
	char.mode = nil
	ns = world.boot({ char = char, forms = 3 })
	hub()
	ns.Confirm = function(_, yes) yes() end
	local EM = ns.EditMode
	for _, view in ipairs({ "wheel", "grid" }) do
		EM.Enter()
		assert(box(), "a box on the wheel")
		EM.Select("menu")
		EM.MoveTo("menu", 400, 300)
		EM.SetScale("menu", 120)
		checkWheel("moved and sized", { 393.6, 293.6, 470.4, 370.4 })
		EM.SetVisible("menu", false)
		checkWheel("hidden")
		if view == "grid" then
			EM.SetView("grid")
			world.update()
			assert(gear():IsVisible() and not box())
		end
		EM.Cancel()
		if EM.IsOpen() then EM.Exit() end
		checkWheel("cancelled in the view of the " .. view, BETA5[1][4])
		assert(ns.char.layout.menu == nil and not ns.Grid.On())
	end
	ns.SetPlace("wheel", corner(40, 20, 1))
	for _, id in ipairs(ns.Link.ids) do ns.Fire("FWT_LAYOUT", id) end
	checkWheel("along with the wheel", { 1488, 644, 1552, 708 })
end

-- The column opens from every place, on the screen, clear of the gear, with room for some entries.
for _, screen in ipairs({ { w = 3120, h = 1440, density = 3.75, cutout = 100 }, { w = 2184, h = 1968, density = 2.6, cutout = 0 } }) do
	local char = base(nil)
	char.mode = nil
	ns = world.boot({ char = char, forms = 3, screen = screen })
	local W, H = ns.Screen()
	for _, scale in ipairs({ 0.6, 1.4 }) do
		for ix = 0, 6 do
			for iy = 0, 6 do
				local side = 32 * scale
				ns.SetPlace("menu", { point = "TOPLEFT", x = ix / 6 * (W / ns.Dp(1) - side), y = iy / 6 * (H / ns.Dp(1) - side), scale = scale, visible = true })
				world.click(gear())
				local l, t, r, b = world.rect(ns.Buttons.railScroll)
				local _, gt, _, gb = world.rect(gear())
				local where = ("%d %d at %.1f: %.0f to %.0f, gear %.0f to %.0f"):format(ix, iy, scale, t, b, gt, gb)
				assert(ns.railOpen and l >= 0 and t >= 0 and r <= W and b <= H and b - t >= ns.Dp(3 * 46), where)
				assert(b <= gt or t >= gb, "clear of the gear " .. where)
				world.click(gear())
				assert(not ns.Buttons.rail:IsShown(), "and closes " .. where)
			end
		end
	end
end

-- 5. Whatever fails in the grid code, the gear is there and works: one function that raises, or a file that stops at its first line.
local real, check = loadfile, world.check
local function broken(what, load)
	loadfile, world.check = load, function() end
	ns = world.boot({ char = base(version2()), forms = 3, broken = true })
	checkGear(what)
	loadfile, world.check = real, check
end
for _, name in ipairs({ "Live", "Bars", "Others", "Nearest", "At", "Put", "Drive", "Data", "On", "Opacity", "Fill", "Here", "Upgrade", "Apply" }) do
	broken("Grid." .. name, function(path)
		local chunk = real(path)
		if not path:find("ForeverGo_Touch/Grid", 1, true) then return chunk end

		return function(...)
			chunk(...)
			if ForeverGoUI.Grid[name] then ForeverGoUI.Grid[name] = function() error("broken " .. name) end end
		end
	end)
end
for _, file in ipairs({ "Grid", "GridButtons", "GridCopy", "GridEdit", "GridChoose" }) do
	broken(file .. ".lua", function(path) return path:find("/" .. file .. ".lua", 1, true) and function() error("broken") end or real(path) end)
end
broken("GridSpot", function(path)
	local chunk = real(path)
	return path:find("/Grid.lua", 1, true) and function(...) chunk(...) ForeverGoUI.GridSpot = function() error("broken") end end or chunk
end)

-- 6. The same error is in the chat once per login, and in the debug log each time.
ns = world.boot({ char = base(version2()) })
local logged = 0
ns.debugOn, ns.DebugError = true, function() logged = logged + 1 end
ns.Listen("FWT_SPEC", function() error("one", 0) end)
ns.Listen("FWT_SPEC", function() error("two", 0) end)
for _ = 1, 3 do ns.Fire("FWT_SPEC") end
local said = 0
for _, line in ipairs(world.prints) do if line:find("error skipped", 1, true) then said = said + 1 end end
assert(said == 2 and logged == 6, ("%d in the chat, %d in the log"):format(said, logged))

io.write("gridgear_spec ok\n")
