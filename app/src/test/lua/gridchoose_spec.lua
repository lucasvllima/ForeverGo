-- Run from the repo root: lua app/src/test/lua/gridchoose_spec.lua
-- Putting things on the grid: the editor's Choose window (empty cells, Change, removed buttons), and the spellbook's lifts, drops and
-- undo between spell buttons, quick buttons and the open world.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end

local list = { class = {}, racial = {}, professions = {}, macros = {}, go = {}, items = { { key = "item:55", name = "Potion", icon = "p", item = 55 } } }
for i = 1, 60 do list.class[i] = { key = "spell:" .. i, name = "Spell " .. i, icon = "i" .. i, section = "Arms", spell = i } end
local ns = world.boot({ forms = 3, char = { mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 2, sets = { [1] = { spell(101), spell(102) }, [6] = { [3] = spell(603) } } } } })
ns.Actions.Load = function() return list end
ns.BindEscape, ns.WindowStrata = function() end, function() end
local Grid, EM, GE, Bar = ns.Grid, ns.EditMode, ns.GridEdit, ns.Grid.Bar
local saved = ns.char.grid

local function down(x, y)
	world.mouse, world.down = { x, y }, true
	local f = assert(world.at(x, y))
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
local function centre(id) local s = Grid.At(id) return s.l + s.w / 2, s.t + s.h / 2 end
local function cell(c, r) local now = Grid.Live() return (now.m.x + (c + 0.5) * now.m.cell) * now.k, (now.m.y + (r + 0.5) * now.m.cell) * now.k end
local function noOverlap()
	local set, m = Grid.Live().set, Grid.Live().m
	for id, p in pairs(set) do assert(#Grid.Under(set, Grid.Abs(p, m), m, id) == 0, id .. " overlaps") end
end

EM.Enter()
local C = GE.choose
-- An empty cell: Choose opens, the place is marked, and the spell becomes a normal button around that cell.
local x, y = cell(15, 5)
tap(x, y)
assert(C.window():IsVisible() and GE.ui.marks[1]:IsShown() and #C.items() == 60, "the spells")
local function pick(i)
	local cx, cy = middle(C.cells[i])
	assert(world.at(cx, cy) == C.list(), "the list takes the finger")
	tap(cx, cy)
end
pick(7)
assert(not C.window():IsShown() and GE.Selected() == "q1" and saved ~= nil)
local q = Grid.Live().set.q1
local a = Grid.Abs(q, Grid.Live().m)
assert(a.w == 3 and a.c <= 15 and a.c + 3 > 15 and a.r <= 5 and a.r + 3 > 5 and ns.char.grid.quick[1].id == 7, "3x3 around the cell")
assert(ns.Buttons.quick[1].attrs.spell and ns.Buttons.quick[1]:IsShown())
noOverlap()
EM.Undo()
assert(not Grid.Live().set.q1 and not ns.Buttons.quick[1]:IsShown() and ns.char.grid.quick[1] == nil, "one undo step")

-- A drag scrolls the list and picks nothing. A tap beside it closes it and does nothing else. So does Escape.
tap(x, y)
local lx, ly = middle(C.cells[1])
local f = down(lx, ly)
world.mouse = { lx, ly - 100 }
C.list().scripts.OnUpdate(C.list())
assert(math.abs(C.list().vscroll - 100) < 0.1, "scrolled")
up(f)
assert(C.window():IsShown(), "nothing picked")
local bx, by = centre("s1")
tap(bx, by)
assert(not C.window():IsShown() and GE.Selected() == nil, "only closed")
tap(x, y)
GE.ui.layer.scripts.OnKeyDown(GE.ui.layer, "ESCAPE")
assert(not C.window():IsShown() and EM.IsOpen())

-- The pages of the spellbook, and Change.
tap(centre("s2"))
tap(middle(GE.ui.tool.change))
assert(C.window():IsShown() and #C.items() == 60)
tap(middle(C.tabs[2]))
assert(#C.items() == 1, "the items page")
pick(1)
assert(ns.char.grid.sets[1][2].kind == "item" and Bar.buttons[2].attrs.type == "item" and GE.Selected() == "s2")
assert(GE.ui.tool.title.text == "Item 55")

-- Removed buttons are listed first; the one picked comes back at its size. A removed empty spell button comes back with the spell.
GE.Select("main") GE.Remove()
GE.Select("friend") GE.Remove()
GE.Select("s9") GE.Remove()
assert(not Grid.Live().set.main and not Grid.Live().set.s9)
x, y = cell(16, 6)
tap(x, y)
assert(#C.items() == 3, "the items page is still open, after two removed buttons")
assert(C.cells[1].label.text == "Target friend" and C.cells[2].label.text == "Interact")
pick(2)
assert(Grid.Live().set.main and Grid.Live().set.main[5] == 6 and GE.Selected() == "main" and ns.Wheel.main:IsShown())
noOverlap()
x, y = cell(6, 3)
tap(x, y)
assert(not C.window():IsShown() and GE.Selected() == nil, "the first tap beside a selected button deselects")
tap(x, y)
tap(middle(C.tabs[1]))
pick(5)
assert(GE.Selected() == "s9" and Bar.Entry(Bar.Ap(), 9).id == 4 and Bar.buttons[9].attrs.type == "spell", "one removed button and then spell 4")
noOverlap()
EM.Save()

-- The spellbook with the grid: a lift goes to another button (they swap), to the Remove pill, or to the open world as a quick button.
-- BarUndo takes each back.
local grid = ns.char.grid
grid.sets[1][2] = spell(102)
Bar.Load()
local function lift(i, tx, ty)
	world.mouse, world.down = { centre("s" .. i) }, true
	ns.Fire("FWT_LIFT", i)
	world.mouse = { tx, ty }
	ns.Book.LiftTick()
	world.down = false
	ns.Book.LiftTick()
	world.check()
end
lift(1, centre("s14"))
assert(Bar.Entry(Bar.Ap(), 14).id == 101 and Bar.Entry(Bar.Ap(), 1) == nil, "to a spell button of the other half")
assert(Bar.Undo() and Bar.Entry(Bar.Ap(), 1).id == 101 and Bar.Entry(Bar.Ap(), 14) == nil)
lift(1, cell(32, 4))
local i
for n = 1, 24 do if grid.quick[n] and grid.quick[n].id == 101 then i = n end end
assert(i and Grid.Live().set["q" .. i] and Bar.Entry(Bar.Ap(), 1) == nil, "to the world: a quick button there")
local at = Grid.Abs(Grid.Live().set["q" .. i], Grid.Live().m)
assert(math.abs(at.c + 1.5 - 32.5) <= 1.5 and math.abs(at.r + 1.5 - 4.5) <= 1.5, "near the finger")
noOverlap()
assert(Bar.Undo() and not Grid.Live().set["q" .. i] and Bar.Entry(Bar.Ap(), 1).id == 101)
local j = ns.AddQuick(spell(33))
lift(2, centre("q" .. j))
assert(grid.quick[j].id == 102 and Bar.Entry(Bar.Ap(), 2).id == 33, "with a quick button they swap")
assert(Bar.Undo() and grid.quick[j].id == 33 and Bar.Entry(Bar.Ap(), 2).id == 102)

-- A drag out of the book: held over the page button the pages turn, and the release on a button puts it there.
local entry = { key = "spell:7", name = "Spell 7", icon = "i7", spell = 7, pick = function() world.cursor = { "spell", 1, "spell", 7 } end }
world.mouse, world.down = { middle(Bar.pager) }, true
assert(ns.Book.StartDrag(entry))
for _ = 1, 2 do ns.Book.Tick(0.3) end
assert(Bar.page == 2, "the page turns")
world.mouse = { centre("s20") }
ns.Book.Tick(0.02)
world.down = false
for _ = 1, 3 do ns.Book.Tick(0.02) end
assert(Bar.Entry(Bar.Ap(), 20).id == 7 and world.cursor == nil, "placed on page 2")
ns.Book.Close()
Bar.header:SetAttribute("state-page", 1)

-- What is on the grid has its tick in the book, both pages and quick buttons.
local map = ns.Actions.WheelMap()
assert(map["id:101"] == "1·1" and map["id:603"] == "1·15" and ns.Actions.Placed(map)["id:33"], "ticks")
assert(next(ns.char.wheelSets[1] or {}) == nil and ns.char.quick.n == 0, "the wheel is untouched")

-- No edit in a fight.
world.fight(true)
lift(1, centre("s14"))
assert(Bar.Entry(Bar.Ap(), 1).id == 101)
world.fight(false)
io.write("gridchoose_spec ok\n")
