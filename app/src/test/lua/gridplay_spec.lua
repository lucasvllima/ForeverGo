-- Run from the repo root: lua app/src/test/lua/gridplay_spec.lua
-- The grid while playing: hold, then drag, moves a button; a spell from the book, the bags or the game's cursor goes to a free place; the
-- lines show for both and for nothing else; a fight stops either.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local ns, Grid, GE, Bar

local function boot(spec)
	spec = spec or {}
	local sets = spec.sets or { [1] = { spell(101), spell(102), spell(103) }, [6] = { [2] = spell(602) }, [5] = { [4] = spell(504) } }
	ns = world.boot({ forms = 3, screen = spec.screen, char = { mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 3, pages = spec.pages or 2, sets = sets } } })
	ns.BindEscape, ns.WindowStrata, ns.Actions.Load = function() end, function() end, function() return { class = {}, racial = {}, professions = {}, macros = {}, go = {}, items = {} } end
	Grid, GE, Bar = ns.Grid, ns.GridEdit, ns.Grid.Bar
	world.addQuick(spell(9))
end
local function centre(id) local s = Grid.At(id) return s.l + s.w / 2, s.t + s.h / 2 end
local function place(id) local p = Grid.Live().set[id] return p and Grid.Abs(p, Grid.Live().m) end
local function free(c, r, w) return assert(Grid.Nearest(Grid.Live().set, { c = c, r = r, w = w or 3, h = w or 3 }, Grid.Live().m, nil, Grid.Keep())) end
-- The middle of a box of cells.
local function at(a) local now = Grid.Live() return (now.m.x + (a.c + a.w / 2) * now.m.cell) * now.k, (now.m.y + (a.r + a.h / 2) * now.m.cell) * now.k end
local function lines() local ui = GE.ui return ui ~= nil and ui.field:IsVisible() end
local function clean(what)
	local ui, set, m = GE.ui, Grid.Live().set, Grid.Live().m
	assert(not lines() and not ui.ghost:IsShown(), what .. ": the grid is gone")
	for _, mark in ipairs(ui.marks) do assert(not mark:IsShown(), what .. ": no mark is left") end
	for id, p in pairs(set) do assert(#Grid.Under(set, Grid.Abs(p, m), m, id) == 0, what .. ": " .. id .. " overlaps") end
end
local function pull(id, x, y, stay)
	local f = Grid.Frame(id)
	world.hold(f, centre(id))
	world.dragTo(f, x, y, stay)
	-- The app moves the cursor away when the finger is up.
	if not stay then world.leave(f) end
	return f
end

-- 1. Every kind of button. It lands on the cells under the finger, at once and saved, and one Undo takes it back.
local KINDS = { "s1", "main", "page", "enemy", "friend", "clear", "q1", "menu", "bags" }
boot()
local gameMenu = 0
world.named.ForeverGoGameMenu:SetAttribute("_onclick", "")
local run = world.named.ForeverGoGameMenu
rawset(run, "RunAttribute", function() gameMenu = gameMenu + 1 end)
for _, id in ipairs(KINDS) do
	local from = place(id)
	local to, rev = free(18, 8, from.w), Grid.Data().rev
	local x, y = at(to)
	local f = pull(id, x, y, true)
	assert(lines() and GE.ui.ghost:IsShown() and GE.ui.marks[1]:IsShown() and f:GetAlpha() < 1, id .. ": the grid shows while it is dragged")
	assert(not GE.ui.field.mouse and not ns.EditMode.IsOpen() and Grid.Data().rev == rev, id .. ": no editor, nothing written yet")
	world.lift()
	local now = place(id)
	assert(now.c == to.c and now.r == to.r and now.w == from.w, id .. " is there")
	clean(id)
	local l, t = world.touch(f)
	local s = Grid.At(id)
	assert(math.abs(l - s.l) < 0.1 and math.abs(t - s.t) < 0.1 and f:GetAlpha() > 0, id .. ": its frame too")
	assert(Bar.CanUndo() and Bar.Undo())
	now = place(id)
	assert(now.c == from.c and now.r == from.r, id .. ": Undo")
end
assert(gameMenu == 0, "a dragged gear opens no menu")

-- A plain drag, or a hold alone, moves nothing.
for _, id in ipairs(KINDS) do
	local f, before = Grid.Frame(id), Grid.Data().rev
	local x, y = centre(id)
	world.mouse = { x, y }
	world.dragTo(f, x + 5, y - 200)
	world.hold(f, x, y)
	world.leave(f)
	world.mouse = { x, y }
	world.dragTo(f, x + 5, y - 200)
	assert(Grid.Data().rev == before and not lines(), id .. ": only hold, then drag")
end
assert(gameMenu == 1, "the gear's hold alone opens the game menu, when the finger is up")

-- On another button of the same size they change places; where there is no room it goes back.
local a, b = place("s1"), place("bags")
pull("s1", centre("bags"))
assert(place("s1").c == b.c and place("s1").r == b.r and place("bags").c == a.c and place("bags").r == a.r, "a swap")
clean("swap")
local rev = Grid.Data().rev
pull("s1", centre("main"))
assert(Grid.Data().rev == rev, "onto interact: it goes back")
local jump = { world.rect(world.named.ForeverywhereTouchKeyJUMP) }
pull("s1", (jump[1] + jump[3]) / 2, (jump[2] + jump[4]) / 2)
assert(Grid.Data().rev == rev, "onto Jump too")
clean("back")

-- The Remove pill: a spell goes off its button, a quick button goes, other buttons have no pill.
local function pill() local l, t, r, b = world.rect(ns.Book.frames().pill) return (l + r) / 2, (t + b) / 2 end
ns.Book.Frame()
pull("s2", 800, 300, true)
assert(ns.Book.frames().pill:IsShown())
world.mouse = { pill() }
world.tick(0.02)
world.lift()
assert(Bar.Entry(Bar.Ap(), 2) == nil and place("s2") and not ns.Book.frames().pill:IsShown(), "the spell is off, the place stays")
assert(Bar.Undo() and Bar.Entry(Bar.Ap(), 2).id == 102)
pull("q1", pill())
assert(not place("q1") and Bar.Undo() and place("q1") and ns.Buttons.quick[1].attrs.spell, "a quick button is gone, and back")
pull("bags", 800, 300, true)
assert(not ns.Book.frames().pill:IsShown())
world.lift()

-- Locked: nothing moves.
ns.Set("lockButtons", true)
rev = Grid.Data().rev
for _, id in ipairs(KINDS) do pull(id, at(free(18, 8, place(id).w))) assert(Grid.Data().rev == rev and not lines(), id .. " is locked") end
ns.Set("lockButtons", false)

-- 2. A fight in the middle of a drag: back it goes, without a write to a protected frame. In a fight no drag begins.
for _, id in ipairs(KINDS) do
	rev = Grid.Data().rev
	local x, y = at(free(18, 8, place(id).w))
	local f = pull(id, x, y, true)
	assert(lines(), id .. ": lifted")
	world.fight(true)
	clean(id .. " in the fight")
	assert(f:GetAlpha() > 0.9 or id == "s1" and f:GetAlpha() == 1, id .. " is solid again")
	world.lift()
	assert(Grid.Data().rev == rev, id .. " stays")
	pull(id, x, y)
	assert(Grid.Data().rev == rev and not lines(), id .. ": no drag in a fight")
	world.fight(false)
	assert(Grid.Data().rev == rev and not lines())
end

-- 3. Something on the game's cursor: the lines take the drop. On page 2, on a free place: a new button there, on that page only.
boot()
local function carry(kind, id)
	world.cursor = kind and (kind == "item" and { "item", id } or { kind, 1, "spell", id }) or nil
	ns.Fire("CURSOR_CHANGED")
end
local focus
GetMouseFoci = function() return { focus } end
local function drop(x, y)
	world.mouse = { x, y }
	local f = world.at(x, y)
	focus = f
	world.tick(0.02)
	assert(GE.IsField(f), "the lines take it")
	f.scripts.OnReceiveDrag(f)
	ns.Fire("CURSOR_CHANGED")
	world.check()
end
Bar.header:SetAttribute("state-page", 2)
local target = free(20, 6)
assert(not lines() and world.at(at(target)) == nil, "the camera's while nothing is held")
carry("spell", 77)
assert(lines() and GE.ui.field:GetFrameStrata() == "BACKGROUND", "under every window")
world.mouse = { at(target) }
focus = GE.ui.field
world.tick(0.02)
assert(GE.ui.marks[1]:IsShown() and GE.ui.marks[1].edges[1].color[2] > 0.5, "gold where it lands")
world.mouse = { centre("main") }
focus = Grid.Frame("main")
world.tick(0.02)
assert(GE.ui.marks[1].edges[1].color[2] == 0.2, "red where it can't")
drop(at(target))
local new = place("s36")
assert(new and new.c == target.c and new.r == target.r and new.w == 3 and Bar.Entry(Bar.Ap(), 36).id == 77 and world.cursor == nil, "a new button")
assert(Bar.buttons[36].attrs.spell and Bar.buttons[36]:GetAlpha() == 1 and Bar.buttons[36].mouse)
clean("dropped")
Bar.header:SetAttribute("state-page", 1)
assert(Bar.Entry(Bar.Ap(), 36) == nil and Bar.buttons[36]:GetAlpha() == 0 and not Bar.buttons[36].mouse, "empty and invisible on page 1")
-- That place is an empty button there: the next spell goes into it.
carry("spell", 78)
assert(Bar.buttons[36].mouse)
Bar.buttons[36].scripts.OnReceiveDrag(Bar.buttons[36])
ns.Fire("CURSOR_CHANGED")
assert(Bar.Entry(Bar.Ap(), 36).id == 78 and Bar.Entry(Bar.PageSet(2), 36).id == 77 and not place("s35"), "one place, a spell for each page")
-- Items: one with a use, not one that can only be sold or destroyed. An empty hand again: gone, nothing changed.
carry("item", 5) assert(lines())
carry() assert(not lines())
carry("item", 1500) assert(not lines(), "the client asks to destroy it")
carry()
rev = Grid.Data().rev
carry("spell", 79)
world.fight(true)
assert(not lines(), "not in a fight")
world.fight(false)
assert(lines(), "and again after it")
carry()
assert(not lines() and Grid.Data().rev == rev)

-- 4. The book: a drag out of it, and a tap on a spell and then on the grid.
local entry = { key = "spell:7", name = "Spell 7", icon = "i7", spell = 7, pick = function() world.cursor = { "spell", 1, "spell", 7 } ns.Fire("CURSOR_CHANGED") end }
local function out(x, y)
	world.mouse, world.down, focus = { 200, 300 }, true, nil
	assert(ns.Book.StartDrag(entry))
	assert(lines() and not ns.Book.IsOpen())
	world.mouse = { x, y }
	focus = world.at(x, y)
	world.tick(0.02) ns.Book.Tick(0.02)
	world.down = false
	for _ = 1, 3 do ns.Book.Tick(0.02) end
	ns.Fire("CURSOR_CHANGED")
	world.check()
end
ns.Book.Frame()
target = free(22, 12)
out(at(target))
new = place("s35")
assert(new and new.c == target.c and new.r == target.r and Bar.Entry(Bar.Ap(), 35).id == 7 and world.cursor == nil and ns.Book.IsOpen(), "from the book")
assert(Bar.Undo() and not place("s35"))
rev = Grid.Data().rev
out(pill())
assert(Grid.Data().rev == rev, "on the pill: nothing")
ns.Book.Close()
clean("after the pill")
ns.Book.Open()
assert(not lines(), "the open book alone shows none")
ns.Book.Pick(entry)
assert(lines() and ns.Book.Picked() == entry)
target = free(33, 6)
local field, x, y = GE.ui.field, at(target)
world.mouse = { x, y }
assert(world.at(x, y) == field)
field.scripts.OnMouseDown(field, "LeftButton") field.scripts.OnMouseUp(field, "LeftButton")
assert(Bar.Entry(Bar.Ap(), 35).id == 7 and not ns.Book.Picked() and not lines(), "tapped into place")
ns.Book.Pick(entry)
ns.Book.ChooseSlot(Bar.buttons[1])
assert(Bar.Entry(Bar.Ap(), 1).id == 7 and not ns.Book.Picked(), "on a button")
ns.Book.Pick(entry)
ns.Book.Close()
assert(not ns.Book.Picked() and not lines(), "the book closed: gone")
-- It covers less than half of the grid.
local _, _, right = world.rect(ns.Book.frames().book)
assert(right < ns.Screen() / 2, "beside the grid: " .. right)

-- 5. A full pool: every button with a spell on this page. A word about it and nothing else; a button that is only used on another page
-- helps out first.
local sets = {}
for _, s in ipairs({ 1, 6, 21, 5, 3, 22 }) do sets[s] = {} for i = 1, 12 do sets[s][i] = spell(s * 100 + i) end end
sets[21][6] = nil
boot({ sets = sets })
assert(Bar.Spare() == 30, "empty on page 1")
carry("spell", 88)
drop(at(free(20, 6)))
assert(place("s30") and Bar.Entry(Bar.Ap(), 30).id == 88 and Bar.Entry(Bar.PageSet(2), 30).id == 2206, "its spell on page 2 shows again too")
assert(Bar.Spare() == nil)
rev = Grid.Data().rev
carry("spell", 89)
drop(at(free(26, 6)))
local told
for _, line in ipairs(world.prints) do told = told or line:find("Every spell button is in use", 1, true) end
assert(told and Grid.Data().rev == rev and world.cursor == nil)
clean("full")

-- 6. The menu's column fits wherever the gear stands.
for _, spot in ipairs({ { 0, 0 }, { 60, 0 }, { 60, 14 }, { 60, 40 }, { 30, 14 }, { 0, 40 } }) do
	boot()
	local to = free(spot[1], spot[2])
	pull("menu", at(to))
	world.click(Grid.Frame("menu"))
	local rail = world.named.ForeverywhereTouchMenuRailScroll
	local l, t, r, b = world.rect(rail)
	local W, H = ns.Screen()
	local ml, mt, mr, mb = world.touch(Grid.Frame("menu"))
	assert(rail:IsVisible() and l >= 0 and t >= 0 and r <= W and b <= H and b - t > H * 0.4, ("the column with the gear at %d, %d: %.0f to %.0f"):format(to.c, to.r, t, b))
	assert(mr <= l or ml >= r or mb <= t or mt >= b, "beside the gear")
end

io.write("gridplay_spec ok\n")
