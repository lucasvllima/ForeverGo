-- Run from the repo root: lua app/src/test/lua/gridgear_spec.lua
-- The menu's gear: always bottom right, on top and working, on the wheel and on the grid, whatever is saved and whatever fails in the grid
-- code. And the first login with an older grid: bags are on the screen at once.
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

-- 4. The wheel, with a moved, large and hidden gear saved, and other buttons on its place.
for _, mode in ipairs({ "wheel", "grid" }) do
	local char = base(mode == "grid" and copy(want) or nil)
	if mode == "wheel" then char.mode = nil end
	char.quick = { n = 1, v = 3, slotless = 1, list = { spell(11) } }
	char.layout = { menu = { point = "TOPLEFT", x = 300, y = 90, scale = 1.4, visible = false }, ["quick:1"] = { point = "BOTTOMRIGHT", x = 14, y = 8, scale = 1.2, visible = true }, bags = { link = "wheel", x = 59, y = -79, scale = 1, visible = true } }
	ns = world.boot({ char = char, forms = 3 })
	checkGear(mode)
	ns.SetPlace("menu", { point = "TOPLEFT", x = 5, y = 5, scale = 1, visible = false })
	ns.Fire("FWT_LAYOUT")
	checkGear(mode .. " after SetPlace")
	ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
	ns.EditMode.Enter()
	assert(gear():IsVisible())
	ns.EditMode.Exit()
	checkGear(mode .. " after Edit Mode")
end

local wheel = base(nil)
wheel.mode = nil
ns = world.boot({ char = wheel, forms = 3 })
ns.EditMode.Enter()
local boxes = {}
for _, f in ipairs(world.frames) do local def = rawget(f, "def") if def and f:IsVisible() then boxes[def.id] = true end end
assert(boxes.wheel and boxes.bags and not boxes.menu, "the wheel's editor has no box for the gear")
ns.EditMode.Exit()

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
