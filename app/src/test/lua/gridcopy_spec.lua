-- Run from the repo root: lua app/src/test/lua/gridcopy_spec.lua
-- The wheel as a grid: what is copied and where it goes, once, when it has to wait, and only again when asked; another character's grid.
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
assert(grid.from == "wheel" and grid.shape == "round" and grid.gap == 3 and grid.opacity == 100 and next(grid.targetOnly) == nil and grid.split == 1, "plain look")
for _, set in ipairs({ 1, 5, 6, 7 }) do for i = 1, 12 do assert(grid.sets[set][i].id == set * 100 + i, "every set") end end
for i = 1, 12 do assert(Grid.Bar.Entry(1, i).id == 100 + i, "page 1 keeps its numbers") end
local second = ns.Wheel.PageSet(2)
for i = 1, 12 do assert(Grid.Bar.buttons[12 + i].attrs.spell == ns.char.wheelSets[second][i].id or Grid.Bar.buttons[12 + i].attrs.spell == "Spell " .. second * 100 + i, "page 2 is beside it") end
assert(grid.buttons.bags.spell == 77, "a changed action")
assert(grid.hidden.clear and grid.hidden.st1 and grid.hidden.st3 and grid.hidden.q7 and not grid.hidden.enemy and not grid.hidden.main, "off stays off")
assert(grid.quick[7].id == 17 and grid.items.q7, "and is in Choose")
assert(#now.lost == 0)

-- Quick buttons: size, near the old place, off the player frame and the minimap, none on another.
local sizes = { q1 = 2, q2 = 2, q3 = 3, q4 = 4, q5 = 2, q6 = 2, q8 = 2 }
for id, n in pairs(sizes) do
	local a = Grid.Abs(now.set[id], now.m)
	assert(a.w == n and a.h == n and Grid.Inside(a, now.m), id .. " size")
	assert(#Grid.Under(now.set, a, now.m, id) == 0, id .. " is free")
	assert(grid.quick[tonumber(id:sub(2))].id == 10 + tonumber(id:sub(2)), id .. " action")
	local l, t, w, h = Grid.Pixels(a, now.m)
	for _, r in ipairs(Grid.KeepOff(now.k)) do assert(l >= r[3] - 0.01 or l + w <= r[1] + 0.01 or t >= r[4] - 0.01 or t + h <= r[2] + 0.01, id .. " is off the game's frames") end
end
local function middle(id) local s = Grid.At(id) return s.l + s.w / 2, s.t + s.h / 2 end
local function far(id, x, y) local a, b = middle(id) return math.sqrt((a - x) ^ 2 + (b - y) ^ 2) / Grid.NormalSize() end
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
Grid.Bar.SetEntry(1, 2, spell(888))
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

-- 4. No room: hidden and in Choose, not lost, and one line about it.
local full = { quickSeed = 1, quick = { n = 24, slotless = 1, list = {} }, wheelSets = { v = 1, migrated = 1 }, layout = {} }
for i = 1, 24 do full.quick.list[i], full.layout["quick:" .. i] = spell(i), { point = "BOTTOMRIGHT", x = 200, y = 100, scale = 1.4, visible = true } end
ns = world.boot({ char = full, forms = 3, screen = { w = 1280, h = 720, density = 2.2, cutout = 0 } })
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
local base = ns.Grid.Build("Rows")
for id, p in pairs(ns.Grid.Live().set) do
	if base[id] and id ~= "enemy" then for i = 1, 6 do assert(p[i] == base[id][i], id .. " stays") end end
end

-- The quest box: a larger microphone keeps its normal size next to it, and moves to the nearest free place only where the box reaches it.
for _, case in ipairs({ { right = 690, stays = true }, { right = 703 } }) do
	big = wheelChar()
	big.layout["key:MIC"] = { link = "wheel", x = 0, y = 60, scale = 1.8, visible = true }
	ns = world.boot({ char = big, forms = 3, screen = { w = 3120, h = 1440, density = 3.75, cutout = 139 / 3.75 } })
	local rect, k = ns.Rect, select(2, ns.Grid.Screen())
	ns.Rect = function(name) if name == "quests" then return 78 * k, 312 * k, case.right * k, 1036 * k end return rect(name) end
	assert(ns.Grid.SetMode("grid"))
	local live = ns.Grid.Live()
	local a, quests = ns.Grid.Abs(live.set.mic, live.m), { { 78, 312, case.right, 1036 } }
	assert(a.w == 2 and a.h == 2 and ns.Grid.Clear(a, live.m, quests), "the microphone is off the quest box")
	assert(#ns.Grid.Under(live.set, a, live.m, "mic") == 0, "and on no button")
	assert(((a.c == 6) and (a.r == 8)) == (case.stays or false), "moved only when it has to")
	for _, id in ipairs({ "shift", "ctrl", "alt", "chat" }) do for i = 1, 6 do assert(live.set[id][i] == base[id][i], id .. " stays") end end
end

-- 6. Edit Mode: Cancel takes a first copy back; "From wheel" makes a fresh one, and Undo the old one.
local char = wheelChar()
ns = world.boot({ char = char, forms = 3 })
ns.Confirm = function(_, yes) yes() end
ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
ns.EditMode.Enter()
ns.EditMode.SetView("grid")
assert(ns.Grid.On() and ns.char.grid.from == "wheel")
ns.EditMode.Cancel()
assert(not ns.char.grid and not ns.char.mode, "Cancel leaves no grid")
ns.EditMode.Enter()
ns.EditMode.SetView("grid")
ns.EditMode.Save()
assert(ns.Wheel.SetEntry(1, 3, spell(333)) and ns.char.grid.sets[1][3].id == 103)
ns.EditMode.Enter()
local GE = ns.GridEdit
GE.ShapeAll("square")
local changed = text(ns.char.grid.items)
local rev = ns.char.grid.rev
GE.FromWheel()
assert(ns.char.grid.sets[1][3].id == 333 and ns.char.grid.shape == "round" and ns.char.grid.rev > rev, "a fresh copy")
ns.EditMode.Undo()
assert(ns.char.grid.sets[1][3].id == 103 and ns.char.grid.shape == "square" and text(ns.char.grid.items) == changed, "undone")

-- 7. Another character takes over places and look; its spells and quick buttons stay its own.
GE.Layout("Small")
GE.Gap(1)
GE.Select("friend") GE.Remove()
ns.EditMode.Save()
local db = ns.db
local entry = db.layouts["Realm-Me"]
assert(entry.grid and not entry.grid.sets and not entry.grid.items.q1 and entry.grid.hidden.friend, "no spells in the account list")
world.player = "Twin"
ns = world.boot({ char = { quickSeed = 1, quick = { n = 2, slotless = 1, list = { spell(1), spell(2) } }, wheelSets = { v = 1, migrated = 1, [1] = bar(300) } }, db = db, forms = 0 })
ns.Confirm = function(_, yes) yes() end
ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
ns.EditMode.Enter()
ns.EditMode.SetView("grid")
GE = ns.GridEdit
assert(#GE.Others() == 1 and GE.Others()[1].name == "Me")
local saved, start = text(entry.grid), text(ns.char.grid.items)
GE.ui.bar.layouts.scripts.OnClick(GE.ui.bar.layouts)
local row = GE.ui.pop.layouts.from
assert(#row == 2 and row[2].label.text == "Me")
world.click(row[2])
grid = ns.char.grid
assert(grid.layout == "Small" and grid.shape == "square" and grid.gap == entry.grid.gap and grid.hidden.friend and not grid.hidden.q1)
assert(grid.sets[1][1].id == 301 and grid.quick[1].id == 1 and grid.quick[2].id == 2, "its own spells")
now = ns.Grid.Live()
for id in pairs({ q1 = 1, q2 = 1, main = 1 }) do assert(#ns.Grid.Under(now.set, ns.Grid.Abs(now.set[id], now.m), now.m, id) == 0, id) end
GE.Move("main", { c = 10, r = 5, w = 4, h = 4 })
assert(text(entry.grid) == saved, "the other's grid is not touched")
ns.EditMode.Undo() ns.EditMode.Undo()
assert(text(ns.char.grid.items) == start, "Undo")
world.click(row[1])
assert(ns.char.grid.layout == "Rows" and ns.char.grid.sets[1][1].id == 301)
world.player = nil

io.write("gridcopy_spec ok\n")
