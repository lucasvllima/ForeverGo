-- Run from the repo root: lua app/src/test/lua/gridcopy_spec.lua
-- The wheel as a grid: what is copied and where it goes, once, and when it has to wait; a grid of version 2 carried over.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local function text(t)
	if type(t) ~= "table" then return tostring(t) end
	local keys, out = {}, {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. text(t[k]) end
	return "{" .. table.concat(out, ",") .. "}"
end
local function bar(from) local out = {} for i = 1, 12 do out[i] = spell(from + i) end return out end
local function printed(what)
	for _, line in ipairs(world.prints) do if line:find(what, 1, true) then return true end end
	return false
end

local function wheelChar()
	local char = { quickSeed = 1, buttonPlaces = 4, quick = { n = 8, v = 3, slotless = 1, list = {} }, wheelSets = { v = 1, migrated = 1, [1] = bar(100), [6] = bar(600), [5] = bar(500), [7] = bar(700) },
		buttons = { bags = { kind = "spell", spell = 77, name = "Spell 77", icon = "i77" } },
		layout = { ["target:clear"] = { link = "wheel", x = 40, y = -60, scale = 1, visible = false }, stance = { link = "wheel", x = 0, y = 90, scale = 1, visible = false },
			["quick:2"] = { point = "TOPLEFT", x = 300, y = 200, scale = 1.25, visible = true }, ["quick:3"] = { point = "TOPLEFT", x = 300, y = 200, scale = 1.4, visible = true },
			["quick:4"] = { point = "TOPLEFT", x = 420, y = 200, scale = 1.8, visible = true }, ["quick:5"] = { point = "TOPRIGHT", x = 5, y = 5, scale = 0.6, visible = true },
			["quick:6"] = { point = "TOPLEFT", x = 5, y = 5, scale = 1, visible = true }, ["quick:7"] = { point = "TOPLEFT", x = 200, y = 100, scale = 1, visible = false },
			["quick:8"] = { link = "wheel", x = -20, y = 150, scale = 1, visible = true } } }
	for i = 1, 8 do char.quick.list[i] = spell(10 + i) end
	return char
end

-- 1. The copy.
local ns = world.boot({ char = wheelChar(), forms = 3 })
local before = text(ns.char)
local Grid = ns.Grid
assert(ns.Grid.SetMode("grid"))
local grid, now = Grid.Data(), Grid.Live()
assert(grid.from == "wheel" and grid.shape == "round" and grid.gap == 3 and grid.opacity == 100 and next(grid.targetOnly) == nil, "plain look")
for _, set in ipairs({ 1, 5, 6, 7 }) do for i = 1, 12 do assert(grid.sets[set][i].id == set * 100 + i, "every set") end end
for i = 1, 12 do assert(Grid.Bar.Entry(101, i).id == 100 + i, "page 1 keeps its numbers") end
local second = ns.Wheel.PageSet(2)
for i = 1, 12 do assert(Grid.Bar.buttons[12 + i].attrs.spell == ns.char.wheelSets[second][i].id or Grid.Bar.buttons[12 + i].attrs.spell == "Spell " .. second * 100 + i, "page 2 is beside it") end
assert(grid.hidden.clear and grid.hidden.q7 and not grid.hidden.enemy and not grid.hidden.main, "off stays off")
assert(grid.quick[7].id == 17 and grid.items.q7, "and is in Choose")
assert(#now.lost == 0)
assert(grid.pages == 2 and Grid.Bar.Entry(Grid.Bar.PageSet(2), 4).id == 504, "as many pages as hold all spells")
-- Gear and bags beside their old places.
for _, id in ipairs({ "menu", "bags" }) do
	local a, want = Grid.Abs(now.set[id], now.m), Grid.WheelBox(id, now.m, now.k)
	assert(a.w == 3 and math.abs(a.c - want.c) <= 3 and math.abs(a.r - want.r) <= 3 and Grid.Clear(a, now.m, Grid.Keep()), id)
end

-- Quick buttons: size, near the old place, off everything that stays put, none on another.
local sizes = { q1 = 3, q2 = 4, q3 = 4, q4 = 5, q5 = 3, q6 = 3, q8 = 3 }
for id, n in pairs(sizes) do
	local a = Grid.Abs(now.set[id], now.m)
	assert(a.w == n and a.h == n and Grid.Inside(a, now.m), id .. " size")
	assert(#Grid.Under(now.set, a, now.m, id) == 0, id .. " is free")
	assert(grid.quick[tonumber(id:sub(2))].id == 10 + tonumber(id:sub(2)), id .. " action")
	assert(Grid.Clear(a, now.m, Grid.Keep()), id .. " is off what stays put")
end
local function middle(id) local s = Grid.At(id) return s.l + s.w / 2, s.t + s.h / 2 end
local function far(id, x, y) local a, b = middle(id) return math.sqrt((a - x) ^ 2 + (b - y) ^ 2) / (Grid.UNIT * now.m.cell * now.k) end
local side = 32 * 1.25
assert(far("q2", ns.Dp(300 + side / 2), ns.Dp(200 + side / 2)) < 1.6 and far("q3", ns.Dp(300 + side / 2), ns.Dp(200 + side / 2)) < 1.6, "two on one spot stand side by side there")

-- 2. The wheel is only read, and after that neither touches the other.
local mine = ns.char.grid
ns.char.grid, ns.char.mode = nil, nil
assert(text(ns.char) == before, "the wheel's data is as it was")
ns.char.grid, ns.char.mode = mine, "grid"
ns.Grid.SetMode("wheel")
assert(ns.Wheel.SetEntry(1, 1, spell(999)))
ns.Grid.SetMode("grid")
assert(Grid.Data() == mine and mine.sets[1][1].id == 101, "no second copy")
Grid.Bar.SetEntry(101, 2, spell(888))
assert(ns.char.wheelSets[1][2].id == 102, "the grid keeps its changes to itself")

-- 3. In combat nothing happens; right after login it waits for the action bars, with a word about it.
ns = world.boot({ char = wheelChar(), forms = 3 })
world.fight(true)
local ok, why = ns.Grid.SetMode("grid")
assert(not ok and why and not ns.char.grid and not ns.char.mode)
world.fight(false)
local old = wheelChar()
old.wheelSets, old.quick = nil, { n = 0, slotless = 1 }
world.actions = nil
ns = world.boot({ char = old, fresh = true })
ok, why = ns.Grid.SetMode("grid")
assert(not ok and why:find("still loading") and not ns.char.grid and not ns.char.mode)
world.cursor = { "spell", 5 }
ok, why = ns.Grid.SetMode("grid")
assert(not ok and why:find("holding") and not ns.char.grid)
world.cursor = nil
world.now = world.now + 31
assert(ns.Grid.SetMode("grid") and ns.char.grid.from == "wheel", "a character with empty bars waits no longer than that")

-- A character with no wheel of its own yet.
ns = world.boot({})
assert(ns.Grid.SetMode("grid") and next(ns.char.grid.quick) == nil and next(ns.char.grid.hidden) == nil)
assert(ns.char.grid.pages == 1 and not ns.Grid.Bar.pager:IsShown(), "one page is enough")

-- 4. No room: hidden and in Choose, not lost, and one line about it.
local full = { quickSeed = 1, quick = { n = 24, slotless = 1, list = {} }, wheelSets = { v = 1, migrated = 1 }, layout = {} }
for i = 1, 24 do full.quick.list[i], full.layout["quick:" .. i] = spell(i), { point = "BOTTOMRIGHT", x = 200, y = 100, scale = 1.4, visible = true } end
ns = world.boot({ char = full, forms = 3, screen = { w = 1280, h = 720, density = 2.6, cutout = 0 } })
assert(ns.Grid.SetMode("grid"))
local hidden, count = 0, 0
for i = 1, 24 do
	assert(ns.char.grid.quick[i].id == i and ns.char.grid.items["q" .. i])
	if ns.char.grid.hidden["q" .. i] then hidden = hidden + 1 end
end
for _, line in ipairs(world.prints) do if line:find("no room", 1, true) then count = count + 1 end end
assert(hidden > 0 and count == 1 and printed(tostring(hidden)), "told once: " .. hidden)
world.fire("PLAYER_ENTERING_WORLD")
assert(#ns.Grid.Live().lost == 0)

-- 5. A changed screen size of a button: larger only into free room, so nothing else moves.
local big = wheelChar()
big.layout["target:enemy"] = { link = "wheel", x = 0, y = 60, scale = 1.4, visible = true }
ns = world.boot({ char = big, forms = 3 })
assert(ns.Grid.SetMode("grid"))
local base = ns.Grid.Arrange()
for id, p in pairs(ns.Grid.Live().set) do
	if base[id] and id ~= "enemy" then for i = 1, 6 do assert(p[i] == base[id][i], id .. " stays") end end
end

-- The quest box and a moved, larger Jump in the middle of the rows: nothing is on them, and no spell is lost.
big = wheelChar()
ns = world.boot({ char = big, forms = 3, screen = { w = 3120, h = 1440, density = 3.75, cutout = 139 / 3.75 } })
ns.SetPlace("key:JUMP", { link = "wheel", x = -110, y = 20, scale = 1.2, visible = true })
assert(ns.Grid.SetMode("grid"))
local live = ns.Grid.Live()
for id, p in pairs(live.set) do
	assert(ns.Grid.Clear(ns.Grid.Abs(p, live.m), live.m, ns.Grid.Keep()), id .. " goes around")
	assert(p[1] == "R" or id:match("^q"), id .. " is on the right")
end
for i = 1, 24 do assert(live.set["s" .. i] and live.set["s" .. i][5] == 3, "spell " .. i) end

-- 6. Edit Mode: Cancel takes a first copy back.
local char = wheelChar()
ns = world.boot({ char = char, forms = 3 })
ns.Confirm = function(_, yes) yes() end
ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
ns.EditMode.Enter()
ns.EditMode.SetView("grid")
assert(ns.Grid.On() and ns.char.grid.from == "wheel")
ns.EditMode.Cancel()
assert(not ns.char.grid and not ns.char.mode, "Cancel leaves no grid")

-- 7. A grid of version 2, both of its layouts: every place and spell as it was, gear and bags on free places, no new copy of the wheel.
local function old(layout)
	local now, char = ns.Grid.Here(), wheelChar()
	local x, y = ns.Link.Center()
	local items = ns.Grid.Build(now, x / select(2, ns.Grid.Here()), y / select(2, ns.Grid.Here()), {})
	if layout == "Small" then for i = 13, 24 do items["s" .. i] = nil end end
	items.q1 = { "L", "T", 20, 5, 4, 4, "square" }
	char.mode = "grid"
	char.grid = { v = 2, rev = 9, from = "wheel", layout = layout, cell = ns.Grid.CELL, shape = "round", gap = 5, opacity = 70, items = items, hidden = { friend = true }, targetOnly = { s2 = true }, quick = { spell(900) },
		sets = { [1] = bar(100), [6] = bar(600), [5] = bar(500), [3] = bar(300), [7] = bar(700) } }
	return char
end
for layout, first in pairs({ Rows = { 100, 500 }, Small = { 100, 600, 500, 300 } }) do
	char = old(layout)
	local places = text(char.grid.items)
	ns = world.boot({ char = char, forms = 3 })
	grid = ns.char.grid
	local Bar, live = ns.Grid.Bar, ns.Grid.Live()
	assert(ns.Grid.On() and grid.v == 3 and grid.pages == #first and grid.gap == 5 and grid.opacity == 70 and grid.hidden.friend and grid.targetOnly.s2 and grid.quick[1].id == 900 and grid.layout == nil)
	for _, id in ipairs({ "menu", "bags" }) do
		local a = ns.Grid.Abs(live.set[id], live.m)
		assert(#ns.Grid.Under(live.set, a, live.m, id) == 0 and ns.Grid.Clear(a, live.m, ns.Grid.Keep()) and ns.Grid.Frame(id):IsVisible(), layout .. ": a free place for " .. id)
		grid.items[id] = nil
	end
	assert(text(grid.items) == places, layout .. ": the player's places")
	for p, from in ipairs(first) do
		Bar.header:SetAttribute("state-page", p)
		for i = 1, 12 do assert(Bar.buttons[i].fgEntry.id == from + i and Bar.buttons[i].attrs.spell, ("%s: page %d, %d"):format(layout, p, i)) end
	end
	Bar.header:SetAttribute("state-page", 1)
	if layout == "Rows" then assert(Bar.buttons[13].fgEntry.id == 601 and Bar.Entry(Bar.PageSet(2), 13).id == 301) else assert(not Bar.buttons[13].fgEntry and not live.set.s13) end
	world.setBonus(1)
	assert(Bar.buttons[1].fgEntry.id == 701, "the stance's spells")
	world.setBonus(0)
end
-- Bags that are off on the wheel stay off; the gear never.
char = old("Rows")
char.layout.bags, char.layout.menu = { link = "wheel", x = 20, y = -80, scale = 1, visible = false }, { link = "wheel", x = 60, y = -80, scale = 1, visible = false }
ns = world.boot({ char = char, forms = 3 })
assert(ns.char.grid.hidden.bags and not ns.char.grid.hidden.menu and ns.Grid.Live().set.menu)

io.write("gridcopy_spec ok\n")
