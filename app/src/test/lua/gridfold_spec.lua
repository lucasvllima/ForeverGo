-- Run from the repo root: lua app/src/test/lua/gridfold_spec.lua
-- Live folding and unfolding on the Grid layout: every button, the Use beacon, EditBar, Style, Choose, badges, pins,
-- Wheel -> Grid after a fold, and folding during a fight.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")

local function near(a, b, what, eps) assert(math.abs(a - b) < (eps or 0.05), ("%s: %.3f, want %.3f"):format(what, a, b)) end
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local function copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end
local function same(a, b, path)
	if type(a) ~= "table" or type(b) ~= "table" then return assert(a == b, path .. ": " .. tostring(a) .. " / " .. tostring(b)) end
	for k in pairs(a) do same(a[k], b[k], path .. "." .. tostring(k)) end
	for k in pairs(b) do assert(a[k] ~= nil, path .. "." .. tostring(k)) end
end

-- Galaxy Z Fold: closed 2520x1080 (game 1466x628, cutout 38.857 dp), open 2184x1968 (game 1010x910, no cutout).
local function closedScreen() return { w = 2520, h = 1080, density = 2.625, heightIn = 2.562, cutout = 38.857, follows = true } end
local function openOther()
	return {
		w = 2184, h = 1968, density = 2.625, heightIn = 5.356, cutout = 0,
		rects = { stick = { 0.006, 0.58, 0.386, 1 }, latch = { 0.004, 0.837, 0.04, 0.989 } },
		stick = { size = 316.16, height = 314.88 },
	}
end
local function keys()
	return {
		{ rect = { 0.62, 0.85, 0.655, 0.925 }, key = "JUMP", point = "BOTTOMRIGHT", x = 168.5, y = 22, scale = 1, size = 42 },
		{ rect = { 0, 0.58, 0.38, 1 }, key = "STICK", point = "BOTTOMLEFT", x = 0, y = 0, scale = 1, size = 364.8, height = 172.8, minScale = 0.5, maxScale = 1.5 },
		{ key = "LATCH", point = "BOTTOMLEFT", x = 3, y = 8, scale = 1, size = 30, height = 114 },
		{ rect = { 0.23, 0.8, 0.27, 0.87 }, key = "CHAT", point = "BOTTOMLEFT", x = 192, y = 45, scale = 1, size = 30 },
		{ rect = { 0.23, 0.9, 0.26, 0.97 }, key = "MIC", point = "BOTTOMLEFT", x = 192, y = 10, scale = 1, size = 26 },
	}
end
local function gridChar()
	return {
		mode = "grid", buttonPlaces = 4, quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 },
		grid = { v = 3, pages = 2, sets = { [1] = { spell(101), spell(102), spell(103) }, [5] = { [2] = spell(502) } }, targetOnly = { s2 = true }, sticky = { s3 = 1 } },
	}
end

local ns, Grid, EM, GE, Bar
local function frameOf(id)
	if id == "main" then return ns.Wheel.main end
	if id == "enemy" or id == "friend" or id == "clear" then return ns.Wheel.targets[id] end
	if id == "page" then return Bar.pager end
	if id == "bags" then return ns.Buttons.bags end
	local kind, i = id:match("^(%a+)(%d+)$")
	if kind == "s" then return Bar.buttons[tonumber(i)] end
	if kind == "q" then return world.named["ForeverywhereTouchQuick" .. i] end
end

local function checkGrid(what)
	local now, grid = Grid.Live(), Grid.Data()
	local m, k = now.m, now.k
	for id, p in pairs(now.set) do
		local f = assert(frameOf(id), what .. id)
		local l, t, w, h = Grid.Pixels(Grid.Abs(p, m), m)
		local a, b, c, d = world.touch(f)
		near(a, l * k, what .. id .. " left")
		near(b, t * k, what .. id .. " top")
		near(c, (l + w) * k, what .. id .. " right")
		near(d, (t + h) * k, what .. id .. " bottom")
		if f:IsVisible() and f.mouse then
			local cx, cy = (l + w / 2) * k, (t + h / 2) * k
			assert(world.at(cx, cy) == f, what .. id .. " takes taps")
		end
	end
end

local function beaconUseRect()
	local b = ns.BeaconV2.Payload()
	assert(b[1] % 8 >= 4, "beacon carries Use rect")
	local function frac(i) return (b[i] * 256 + b[i + 1]) / 65535 end
	return frac(2), frac(4), frac(6), frac(8)
end

local function checkUseBeacon(what)
	local W, H = ns.Screen()
	local l, t, r, b = world.touch(ns.Wheel.main)
	local bl, bt, br, bb = beaconUseRect()
	near(bl, l / W, what .. " Use left", 0.002)
	near(bt, t / H, what .. " Use top", 0.002)
	near(br, r / W, what .. " Use right", 0.002)
	near(bb, b / H, what .. " Use bottom", 0.002)
end

local function bootFold(char)
	GetCurrentKeyBoardFocus = function() return nil end
	ns = world.boot({
		char = char, forms = 3, screen = closedScreen(), pixels = { 1466, 628 },
		screens = { openOther() }, keys = keys(), core = { "Beacon" },
		setup = function(n)
			n.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
			n.Confirm = function(_, yes) yes() end
		end,
	})
	Grid, EM, GE, Bar = ns.Grid, ns.EditMode, ns.GridEdit, ns.Grid.Bar
	ns.BindEscape, ns.WindowStrata = function() end, function() end
end

local function down(x, y)
	world.mouse, world.down = { x, y }, true
	local f = assert(world.at(x, y), "nothing at " .. x .. "," .. y)
	if f.scripts.OnMouseDown then f.scripts.OnMouseDown(f, "LeftButton") end
	return f
end
local function up(f)
	world.down = false
	if f.scripts.OnMouseUp then f.scripts.OnMouseUp(f, "LeftButton") end
	if f.kind == "Button" and f.enabled ~= false and f.scripts.OnClick then f.scripts.OnClick(f, "LeftButton") end
	world.check()
end
local function tap(x, y) up(down(x, y)) end
local function middle(f) local l, t, r, b = world.rect(f) return (l + r) / 2, (t + b) / 2 end
local function press(b)
	assert(b:IsVisible(), "visible")
	local x, y = middle(b)
	assert(world.at(x, y) == b, "reaches " .. tostring(b.name or b.kind))
	tap(x, y)
end

-- 1. Playing on Grid: unfold -> fold -> unfold. Buttons, quick button, Use beacon, gear and stick follow; saved places stay untouched.
bootFold(gridChar())
local q = world.addQuick(spell(44))
assert(q)
local savedItems = copy(Grid.Data().items)
checkGrid("closed launch ")
checkUseBeacon("closed launch ")

world.resize(1010, 910)
assert(ns.app.screen.w == 2184 and ns.Cutout() == 0, "open screen active")
checkGrid("unfolded ")
checkUseBeacon("unfolded ")
assert(ns.db.keys == nil, "no bogus key drift saved on unfold")
same(savedItems, Grid.Data().items, "saved grid items untouched on unfold")
local stick = world.named.ForeverywhereTouchKeySTICK
near(stick.w, ns.Dp(316.16), "stick width on open screen", 0.5)
near(stick.h, ns.Dp(314.88), "stick height on open screen", 0.5)

world.resize(1466, 628)
assert(ns.app.screen.w == 2520 and ns.Cutout() > 0, "closed screen back")
checkGrid("folded back ")
checkUseBeacon("folded back ")
assert(ns.db.keys == nil, "no bogus key drift saved on fold back")
same(savedItems, Grid.Data().items, "saved grid items untouched on fold back")

-- 2. Folding during a fight: zero blocked/tainted calls in combat; buttons stay on screen during the fight (anchored to their own
-- corner, never lost off the right edge) and snap to the open screen's exact dp lattice as soon as combat ends.
world.fight(true)
world.resize(1010, 910)
assert(ns.app.screen.w == 2184, "screen measures swapped in combat")
world.check()
do
	local openW, openH = ns.Screen()
	for _, id in ipairs({ "main", "s1", "s3", "enemy", "friend", "clear", "bags", "page" }) do
		local f = frameOf(id)
		local l, t, r, b = world.touch(f)
		assert(f:IsVisible() and l >= 0 and r <= openW and t >= 0 and b <= openH, id .. " stays on screen during combat unfold: " .. l .. ".." .. r)
	end
	local bl, bt, br, bb = beaconUseRect()
	assert(bl >= 0 and br <= 1 and bl < br and bt < bb, "Use beacon stays on screen in combat")
end
world.fight(false)
world.update()
world.check()
checkGrid("after combat unfold ")
checkUseBeacon("after combat unfold ")
assert(ns.db.keys == nil, "no bogus key drift after combat unfold")

-- Folding back to closed during a fight: right-pinned buttons stay on the right edge (not stranded mid-screen), then snap after combat.
world.fight(true)
world.resize(1466, 628)
assert(ns.app.screen.w == 2520, "closed screen measures swapped in combat")
world.check()
do
	local closedW, closedH = ns.Screen()
	for _, id in ipairs({ "main", "s1", "s3", "enemy", "friend", "clear", "bags", "page" }) do
		local f = frameOf(id)
		local l, t, r, b = world.touch(f)
		assert(f:IsVisible() and l >= closedW * 0.5 and r <= closedW and t >= 0 and b <= closedH, id .. " stays on the right edge during combat fold: " .. l .. ".." .. r)
	end
	local bl, bt, br, bb = beaconUseRect()
	assert(bl > 0.5 and br <= 1 and bl < br and bt < bb, "Use beacon stays on the right edge in combat fold")
end
world.fight(false)
world.update()
world.check()
checkGrid("after combat fold ")
checkUseBeacon("after combat fold ")
assert(ns.db.keys == nil, "no bogus key drift after combat fold")

-- 3. Edit Mode on Grid: built on closed screen, unfolded live to open screen (bar, row, pop, Choose, badges and pins all scale and fit).
local list = { class = {}, racial = {}, professions = {}, macros = {}, go = {}, items = {} }
for i = 1, 30 do list.class[i] = { key = "spell:" .. i, name = "Spell " .. i, icon = "i" .. i, section = "Arms", spell = i } end
ns.Actions.Load = function() return list end

EM.Enter()
local bar, row, pop = ns.EditBar.bar, ns.EditBar.row, GE.ui.pop
assert(bar:IsVisible() and GE.ui.layer:IsVisible())
press(bar.style)
assert(pop:IsVisible())

-- Unfold live while Edit Mode + Style popup are open.
world.resize(1010, 910)
local openW = ns.Screen()
for name, frame in pairs({ bar = bar, pop = pop }) do
	local l, t, r = world.rect(frame)
	assert(l >= 0 and r <= openW, name .. " fits on unfolded screen: " .. l .. ".." .. r .. " of " .. openW)
	near(t, name == "bar" and ns.Dp(6) or select(4, world.rect(bar)) + ns.Dp(3), name .. " top", 0.5)
end
near(select(4, world.rect(bar)) - select(2, world.rect(bar)), ns.Dp(23.5 + 8), "bar height in open dp", 0.5)
near(select(3, world.rect(GE.ui.badges[1])) - select(1, world.rect(GE.ui.badges[1])), ns.Dp(14), "target-only badge in open dp", 0.5)
near(select(3, world.rect(GE.ui.pins[1])) - select(1, world.rect(GE.ui.pins[1])), ns.Dp(14), "sticky pin in open dp", 0.5)

-- Select a button on the unfolded screen: row fits and scales.
press(bar.style)
local s3 = Grid.At("s3")
tap(s3.l + s3.w / 2, s3.t + s3.h / 2)
assert(GE.Selected() == "s3" and row:IsVisible())
do
	local l, t, r, b = world.rect(row)
	assert(l >= 0 and r <= openW, "row fits on unfolded screen")
	near(b - t, ns.Dp(23.5 + 8), "row height in open dp", 0.5)
end

-- Open Choose via Change on the unfolded screen, verify it fits, pick a spell through scaled hit-testing, and fold back while Choose is open.
press(GE.ui.tool.change)
local C = GE.choose
assert(C.window():IsVisible())
do
	local l, _, r = world.rect(C.window())
	assert(l >= 0 and r <= openW, "Choose fits on unfolded screen")
	near(r - l, ns.Dp(270), "Choose width in open dp", 0.5)
end
-- Tap spell #4 inside the scaled Choose list.
do
	local cx, cy = middle(C.cells[4])
	assert(world.at(cx, cy) == C.list(), "scaled Choose list takes finger")
	tap(cx, cy)
end
assert(not C.window():IsVisible() and Bar.Entry(Bar.Ap(), 3).id == 4, "picked the exact spell in scaled Choose")

-- Open Choose again and fold back live while it is open.
press(GE.ui.tool.change)
assert(C.window():IsVisible())
world.resize(1466, 628)
do
	local l, _, r = world.rect(C.window())
	near(r - l, ns.Dp(270), "Choose width back in closed dp", 0.5)
	near(l, ns.Cutout() + ns.Dp(20), "Choose clears cutout on closed screen", 0.5)
end
GE.CloseChoose()
EM.Cancel()
assert(ns.db.keys == nil, "no bogus key drift after editing across folds")

-- 4. Wheel -> Grid switch AFTER a fold: EditBar built on closed screen, phone unfolded, then switched to Grid for the first time.
bootFold({ buttonPlaces = 4, quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1, [1] = { spell(1) } } })
EM.Enter()
EM.Exit()
world.resize(1010, 910)
EM.Enter()
press(ns.EditBar.bar.switch.list[2])
assert(Grid.On() and GE.ui.layer:IsVisible())
press(ns.EditBar.bar.style)
do
	local l, _, r = world.rect(GE.ui.pop)
	assert(l >= 0 and r <= ns.Screen(), "pop built after fold scales and fits")
	local bl, _, br = world.rect(ns.EditBar.bar)
	assert(bl >= 0 and br <= ns.Screen(), "bar scales and fits")
end
press(ns.EditBar.bar.style)
do
	local s1 = Grid.At("s1")
	tap(s1.l + s1.w / 2, s1.t + s1.h / 2)
	local l, t, r, b = world.rect(ns.EditBar.row)
	assert(l >= 0 and r <= ns.Screen(), "row with Grid tool built after fold fits")
	near(b - t, ns.Dp(23.5 + 8), "row height matches open dp", 0.5)
end
EM.Discard()
assert(ns.db.keys == nil, "no bogus key drift after Wheel -> Grid fold")

io.write("gridfold_spec ok\n")
