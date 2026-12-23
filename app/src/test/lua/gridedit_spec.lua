-- Run from the repo root: lua app/src/test/lua/gridedit_spec.lua
-- Edit Mode's grid view with a finger: the Wheel | Grid switch, dragging, taken places, swaps, sizes, the Style and Layouts panels, the
-- bar of one button, undo, Cancel, Save, the draft, combat in the middle of a drag, the keys.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local function same(a, b, path)
	if type(a) ~= "table" or type(b) ~= "table" then return assert(a == b, path .. ": " .. tostring(a) .. " / " .. tostring(b)) end
	for k in pairs(a) do if k ~= "rev" then same(a[k], b[k], path .. "." .. tostring(k)) end end
	for k in pairs(b) do if k ~= "rev" then assert(a[k] ~= nil, path .. "." .. tostring(k)) end end
end

local ns, Grid, EM, GE, ui, confirmed, hub
local function boot(char, screen)
	ns = world.boot({ char = char, forms = 3, screen = screen })
	Grid, EM, GE = ns.Grid, ns.EditMode, ns.GridEdit
	ns.Confirm = function(text, yes) confirmed = { text = text, yes = yes } end
	if Grid.On() then
		Grid.Data().items = Grid.Arrange("Rows")
		Grid.Changed() Grid.Apply()
	end
	hub = 0
	ns.Hub = { Open = function() hub = hub + 1 end, Close = function() end, IsOpen = function() return false end }
end
local function gridChar() return { mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 2, sets = { [1] = { spell(101), spell(102), spell(103) }, [5] = { [2] = spell(502) } } } } end
local function enter() EM.Enter() ui = GE.ui end

-- The finger: whatever is on top there gets it.
local function down(x, y)
	world.mouse = { x, y }
	local f = assert(world.at(x, y), "nothing there")
	if f.scripts.OnMouseDown then f.scripts.OnMouseDown(f, "LeftButton") end
	return f
end
local function move(x, y)
	world.mouse = { x, y }
	if ui.layer.scripts.OnUpdate and ui.layer:IsVisible() then ui.layer.scripts.OnUpdate(ui.layer, 0.02) end
	if ui.bar.scripts.OnUpdate then ui.bar.scripts.OnUpdate(ui.bar, 0.02) end
end
local function up(f)
	if f.scripts.OnMouseUp then f.scripts.OnMouseUp(f, "LeftButton") end
	if f.kind == "Button" and f.enabled ~= false and f.scripts.OnClick then f.scripts.OnClick(f, "LeftButton") end
	world.check()
end
local function tap(x, y) up(down(x, y)) end
local function middle(f) local l, t, r, b = world.rect(f) return (l + r) / 2, (t + b) / 2 end
local function press(button)
	assert(button:IsVisible(), "visible")
	local x, y = middle(button)
	assert(world.at(x, y) == button, "the finger reaches it")
	tap(x, y)
end
local function centre(id) local s = Grid.At(id) return s.l + s.w / 2, s.t + s.h / 2 end
local function place(id) local p = Grid.Live().set[id] return Grid.Abs(p, Grid.Live().m) end
-- Drags by whole cells.
local function drag(id, dc, dr, hold)
	local x, y = centre(id)
	local step = Grid.Live().m.cell * Grid.Live().k
	local f = down(x, y)
	assert(f == ui.layer, id .. " is under " .. tostring(f.name))
	for i = 1, 4 do move(x + dc * step * i / 4, y + dr * step * i / 4) end
	if not hold then up(f) end
	return f
end
local function noOverlap()
	local set, m = Grid.Live().set, Grid.Live().m
	for id, p in pairs(set) do
		local a = Grid.Abs(p, m)
		assert(Grid.Inside(a, m) and #Grid.Under(set, a, m, id) == 0, id .. " overlaps")
	end
end

-- 1. From the wheel: the switch beside the bar opens the grid view, one undo step, and Cancel takes it all back.
boot({ quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1, [1] = { spell(1) } } })
-- Not the editor's own frames, the unused quick buttons, and the editing state itself.
local function own(name) return name:find("TouchGrid", 1, true) or name:find("TouchEdit", 1, true) or name:find("TouchQuick", 1, true) or name == "ForeverywhereTouchSecure" end
local before = world.snapshot(own)
local function compare(what)
	world.update()
	for name, value in pairs(world.snapshot(own)) do assert(before[name] == value, what .. ": " .. name .. "\n" .. tostring(before[name]) .. "\n" .. value) end
end
enter()
assert(EM.IsOpen() and not (ui and ui.layer:IsShown()), "the wheel's own editor")
local bar = world.named.ForeverywhereTouchEditBar
assert(bar:IsShown() and math.abs(bar.w - ns.Dp(300)) < 0.1, "its bar as before")
local toGrid
for _, f in ipairs(world.frames) do local label = rawget(f, "label") if label and rawget(label, "text") == "Grid" and f:IsVisible() then toGrid = f end end
press(toGrid)
ui = GE.ui
assert(Grid.On() and ui.layer:IsShown() and not bar:IsShown() and EM.CanUndo() and EM.IsDirty(), "the grid view")
assert(world.at(400, 300) == ui.layer, "camera and buttons are covered")
press(ui.bar.undo)
assert(not Grid.On() and bar:IsShown() and not ui.layer:IsShown() and not EM.CanUndo(), "undo goes back to the wheel")
press(toGrid)
press(ui.bar.cancel)
assert(confirmed.text == "Discard changes?")
confirmed.yes()
assert(not EM.IsOpen() and not Grid.On() and ns.char.grid == nil and hub == 1, "Cancel: the wheel, without a grid")
compare("after Cancel")

-- In the grid's view a finger reaches every button of the grid, with a pet class too.
for _, class in ipairs({ "WARRIOR", "HUNTER" }) do
	world.class = class
	boot(gridChar())
	enter()
	for id in pairs(Grid.Live().set) do assert(world.at(centre(id)) == ui.layer, class .. ": " .. id) end
	EM.Cancel()
end
world.class = nil

-- 2. Dragging: snaps to cells, refuses a taken place, changes places with one of the same size.
boot(gridChar())
local saved = GE.State()
enter()
assert(ui.layer:IsShown() and not EM.IsDirty(), "opens in the grid view")

-- The lines: whole pixels, one thick, no two on one spot. A button is a square on the edges of its cells with none inside; all others
-- have the same strength.
do
	local now = Grid.Live()
	local m, k = now.m, now.k
	local pixels, colors = {}, {}
	local function whole(v) local n = math.floor(v / k + 0.5) assert(math.abs(v / k - n) < 1e-6, "a whole pixel") return n end
	for _, b in ipairs(GE.Lines()) do
		local l, t, w, h = whole(b.l), whole(b.t), whole(b.w), whole(b.h)
		assert(math.min(w, h) == 1 and math.max(w, h) > 1 and l >= 0 and t >= 0 and l + w <= m.w and t + h <= m.h, "one pixel thick, on the screen")
		local wide = w > h
		for i = 0, math.max(w, h) - 1 do
			local at = (wide and "h" or "v") .. (t + (wide and 0 or i)) * m.w + l + (wide and i or 0)
			assert(not pixels[at] or i == 0 or i == math.max(w, h) - 1, "no line twice")
			pixels[at] = b.color
		end
		colors[b.color] = true
	end
	local n, square = 0, nil
	for color in pairs(colors) do n = n + 1 if not square or color[4] > square[4] then square = color end end
	assert(n == 2, "one kind of line and one of square")
	for id, p in pairs(now.set) do
		local l, t, w, h = Grid.Pixels(Grid.Abs(p, m), m)
		for i = 1, w - 1 do assert(pixels["h" .. t * m.w + l + i] == square and pixels["h" .. (t + h) * m.w + l + i] == square, id .. " top and bottom") end
		for i = 1, h - 1 do assert(pixels["v" .. (t + i) * m.w + l] == square and pixels["v" .. (t + i) * m.w + l + w] == square, id .. " left and right") end
		for x = 1, w - 1 do for y = 1, h - 1 do local at = (t + y) * m.w + l + x assert(not pixels["h" .. at] and not pixels["v" .. at], id .. " has none inside") end end
	end
	assert(pixels["v" .. 0 * m.w + m.x] and pixels["v" .. (m.h - 1) * m.w + m.x] and pixels["h" .. m.y * m.w] and pixels["h" .. m.y * m.w + m.w - 1], "to all four edges")
end
local s15 = place("s15")
drag("s15", -7, -8)
assert(place("s15").c == s15.c - 7 and place("s15").r == s15.r - 8, "moved by whole cells")
assert(GE.Selected() == "s15" and ui.tool:IsShown() and EM.CanUndo())
noOverlap()
local s1 = place("s1")
drag("s1", 0, -2)
assert(place("s1").r == s1.r - 3, "more than half over the one above: they change places")
press(ui.bar.undo)
s1 = place("s1")
local main = place("main")
drag("s1", 3, 0)
assert(place("s1").c == s1.c, "onto interact: it goes back") noOverlap()
drag("s1", 2, 5)
assert(place("s1").c == s1.c and place("s1").r == s1.r, "onto bags or Jump: it goes back")
local s2 = place("s2")
local f = drag("s1", 0, s2.r - s1.r, true)
assert(ui.ghost:IsShown() and ui.bar.alpha == 0.15 and ui.marks[1]:IsShown() and ui.marks[2]:IsShown(), "a picture follows the finger, both places are marked, the bars fade")
assert(world.at(centre("s1")) == ui.layer)
-- A second finger changes nothing.
ui.layer.scripts.OnMouseDown(ui.layer, "LeftButton")
ui.layer.scripts.OnMouseDown(ui.layer, "RightButton")
up(f)
assert(place("s1").r == s2.r and place("s2").r == s1.r and not ui.ghost:IsShown() and ui.bar.alpha == 1, "they change places")
noOverlap()

-- The bar of one button.
tap(centre("s1"))
assert(ui.tool.title.text == "Spell 101" and ui.tool.size.value.text.text == "3×3" and not ui.tool.warn:IsShown() and ui.tool.pic:IsShown())
press(ui.tool.size.less)
assert(place("s1").w == 2 and ui.tool.warn:IsShown() and not ui.tool.size.less:IsEnabled(), "2x2: small for a finger")
press(ui.bar.undo)
assert(place("s1").w == 3)
tap(centre("s1"))
local rev, after = ns.char.grid.rev, nil
local now = C_Timer.After
C_Timer.After = function(_, fn) after = fn end
press(ui.tool.size.more)
C_Timer.After = now
assert(place("s1").w == 3 and ns.char.grid.rev == rev and ui.marks[2]:IsShown(), "no room: the buttons in the way flash")
after()
assert(not ui.marks[2]:IsShown() and ui.marks[1]:IsShown(), "for a moment")
drag("s15", 0, -1)
tap(centre("s15"))
press(ui.tool.size.more)
assert(place("s15").w == 4, "room: grows")
noOverlap()
press(ui.tool.target)
assert(ns.char.grid.targetOnly.s15 and Grid.Bar.buttons[15]:IsShown() and ui.badges[1]:IsShown(), "Target only: shows while editing, with a mark")
press(ui.tool.shape.b)
assert(Grid.Square("s15") and not Grid.Square("s1"), "square, this one only")

-- Remove: the spell, then the button; other buttons are hidden.
tap(centre("s1")) press(ui.tool.remove)
assert(ns.char.grid.sets[1][1] == nil and Grid.Live().set.s1 and GE.Selected() == nil)
tap(centre("s1")) press(ui.tool.remove)
assert(ns.char.grid.hidden.s1 and not Grid.Live().set.s1 and not Grid.Bar.buttons[1]:IsShown())
ns.char.grid.sets[1][2] = nil
tap(centre("s2"))
assert(not ui.tool.remove:IsEnabled(), "a spell on page 2 keeps the button")
tap(centre("friend")) press(ui.tool.remove)
assert(ns.char.grid.hidden.friend and not ns.Wheel.targets.friend:IsShown())

-- 3. Style. Size keeps every button, all the way down and up again; none lands on what stays put.
press(ui.bar.style)
local style = ui.pop.style
assert(ui.pop:IsShown() and not ui.tool:IsShown() and style.size.value.text.text == "100%" and style.gap.value.text.text == 3 and style.opacity.value.text.text == "100%")
local start, buttons = GE.State(), 0
for _ in pairs(Grid.Live().set) do buttons = buttons + 1 end
local function sound()
	local n, m, keep = 0, Grid.Live().m, Grid.Keep()
	noOverlap()
	for id, p in pairs(Grid.Live().set) do
		n = n + 1
		assert(Grid.Clear(Grid.Abs(p, m), m, keep), id .. " is over a control at " .. style.size.value.text.text)
	end
	assert(n == buttons, "none is lost")
end
local steps = 0
while style.size.more:IsEnabled() do press(style.size.more) sound() steps = steps + 1 end
assert(style.size.value.text.text == "125%", style.size.value.text.text)
while style.size.less:IsEnabled() do press(style.size.less) sound() steps = steps + 1 end
assert(style.size.value.text.text == "75%" and style.warn:IsShown() and steps == 15, steps)
while style.size.value.text.text ~= "100%" do press(style.size.more) end
same(start.grid.items, ns.char.grid.items, "Size and back")
assert(not style.split, "one kind of cell")
press(style.gap.less) press(style.opacity.less)
assert(ns.char.grid.gap == 2 and ns.char.grid.opacity == 90)
assert(style.shape.a.edge.color[1] == 0.49 and style.shape.b.edge.color[1] == 0.49, "mixed: neither is lit")
press(style.shape.b)
assert(Grid.Square("s3") and style.shape.b.edge.color[1] == 1, "all square")
press(ui.bar.undo)
assert(not Grid.Square("s3") and Grid.Square("s15"), "undo brings the mix back")

-- 4. Layouts, with a quick button that has to make room.
press(ui.bar.layouts)
assert(#ui.pop.layouts.list == 2 and not style:IsShown())
local q = ns.AddQuick(spell(9))
press(ui.pop.layouts.list[2])
assert(ns.char.grid.layout == "Small" and not Grid.Live().set.s13 and Grid.Live().set["q" .. q] and Grid.Pages() == 4 and ns.char.grid.targetOnly.s15)
noOverlap()
press(ui.pop.layouts.list[1])
assert(Grid.Live().set.s13)
noOverlap()

-- The bar moves down with its grip, and its panel with it.
tap(20, 300)
assert(not ui.pop:IsShown(), "a tap beside closes the panel first")
local x, y = middle(ui.bar)
local l, t = world.rect(ui.bar)
f = down(l + ns.Dp(8), y)
assert(f == ui.bar)
move(l, y + 200)
up(f)
assert(math.abs(select(2, world.rect(ui.bar)) - t - 200) < 1, "200 down")

-- The keys: arrows move one cell, Escape deselects, then leaves with a draft.
local function key(name) ui.layer.scripts.OnKeyDown(ui.layer, name) world.check() end
tap(centre("s24"))
local s24 = place("s24")
key("LEFT")
assert(place("s24").c == s24.c - 1)
key("RIGHT")
key("ESCAPE")
assert(GE.Selected() == nil and EM.IsOpen())
local work = GE.State()
key("ESCAPE")
assert(not EM.IsOpen() and ns.char.draft and ns.char.draft.grid, "a draft")
same(saved.grid, ns.char.grid, "the saved grid is back")
enter()
same(work.grid, ns.char.grid, "and goes on")
assert(EM.IsDirty())

-- 5. A fight in the middle of a drag: the button goes back, the draft has all before it, everything works.
f = drag("s22", 0, -9, true)
assert(ui.ghost:IsShown())
world.fight(true)
assert(not EM.IsOpen() and not ui.ghost:IsShown() and not ui.layer:IsShown())
same(saved.grid, ns.char.grid, "the saved grid in the fight")
assert(world.at(centre("s2")) == Grid.Bar.buttons[2] and Grid.Bar.buttons[2].attrs.type == "spell", "and it casts")
up(f)
EM.Enter()
assert(not EM.IsOpen(), "no editing in a fight")
world.fight(false)
enter()
same(work.grid, ns.char.grid, "the draft without that drag")

-- 6. Save closes it, without a reload, and there is no draft. Another grid since then drops an old draft.
confirmed = nil
press(ui.bar.save)
assert(not EM.IsOpen() and ns.char.draft == nil and confirmed == nil, "saved, no reload")
same(work.grid, ns.char.grid, "saved")
enter()
drag("s22", 0, -9)
key("ESCAPE") key("ESCAPE")
assert(ns.char.draft)
Grid.Changed()
enter()
same(work.grid, ns.char.grid, "a newer grid wins")
assert(not EM.IsDirty())
press(ui.bar.cancel)
assert(not EM.IsOpen(), "Cancel without changes just closes")

-- 7. Grid to wheel and Save: the wheel.
enter()
press(ui.bar.switch.a)
assert(not Grid.On() and world.named.ForeverywhereTouchEditBar:IsShown())
EM.Save()
EM.Exit()
assert(not Grid.On() and ns.char.grid and not Grid.Bar.header:IsShown())

-- 8. What is not on the grid moves the old way in the grid's view: free, one selection for both, the arrow keys, Undo, Save with the
-- question for a reload. The wheel's place of it is the same one.
boot(gridChar())
enter()
local jump = world.named.ForeverywhereTouchKeyJUMP
local set = {}
for id, p in pairs(Grid.Live().set) do set[id] = { unpack(p) } end
tap(centre("s3"))
local l0, t0, r0, b0 = world.rect(jump)
local jx, jy = (l0 + r0) / 2, (t0 + b0) / 2
local mover = down(jx, jy)
assert(mover ~= ui.layer and EM.Selected().id == "key:JUMP" and GE.Selected() == nil and not ui.tool:IsShown(), "Jump is selected, the spell no longer")
local function pull(x, y) world.mouse = { x, y } if mover.scripts.OnUpdate then mover.scripts.OnUpdate(mover, 0.02) end end
pull(jx - 33, jy - 7) pull(jx - 101, jy - 17)
up(mover)
local l1, t1 = world.rect(jump)
assert(math.abs(l1 - l0 + 101) < 0.2 and math.abs(t1 - t0 + 17) < 0.2, "not on cells: " .. l1 - l0)
same(set, Grid.Live().set, "no button moves")
assert(EM.CanUndo() and world.named.ForeverywhereTouchEditBox:IsShown(), "its panel")
local moved = l1
ui.layer.scripts.OnKeyDown(ui.layer, "LEFT")
assert(world.rect(jump) < moved, "an arrow key")
EM.Undo() EM.Undo()
assert(math.abs(world.rect(jump) - l0) < 0.2, "Undo")
mover = down(jx, jy) pull(jx - 30, jy) pull(jx - 60, jy) up(mover)
ui.layer.scripts.OnKeyDown(ui.layer, "ESCAPE")
assert(EM.IsOpen() and not EM.Selected() and not world.named.ForeverywhereTouchEditBox:IsShown(), "Escape deselects it")
mover = down(jx - 60, jy) up(mover)
tap(centre("s3"))
assert(GE.Selected() == "s3" and not EM.Selected(), "one selection")
local here = world.rect(jump)
confirmed = nil
press(ui.bar.save)
assert(not EM.IsOpen() and confirmed and confirmed.text:find("Jump", 1, true), "the app needs a reload for Jump")
Grid.SetMode("wheel")
assert(world.rect(jump) == here, "the same place on the wheel")
Grid.SetMode("grid")
assert(world.rect(jump) == here)

-- Small and wide screens: the bars fit, every button can be reached.
for _, screen in ipairs({ { w = 1280, h = 720, density = 2, cutout = 0 }, { w = 2184, h = 1968, density = 2.6, cutout = 0 }, { w = 2400, h = 1080, density = 2.625, cutout = 40 } }) do
	boot(gridChar(), screen)
	enter()
	local W = ns.Screen()
	press(ui.bar.style)
	for _, frame in ipairs({ ui.bar, ui.pop }) do local a, _, b = world.rect(frame) assert(a >= 0 and b <= W, "fits on " .. screen.w) end
	press(ui.bar.style)
	tap(centre("s3"))
	press(ui.tool.shape.b)
	local a, _, b = world.rect(ui.tool)
	assert(a >= 0 and b <= W, "the button's bar fits on " .. screen.w)
	press(ui.bar.save)
end
-- 9. A game window and the bags that are open stay open under the editor and take no touch. Playing: no lines, and a finger between
-- buttons reaches the world.
boot(gridChar())
for i, strata in ipairs({ "MEDIUM", "HIGH" }) do
	local window = CreateFrame("Button", "SpecWindow" .. i, UIParent)
	window:SetFrameStrata(strata)
	window:SetSize(300, 300)
	window:SetPoint("TOPLEFT", 500, -200)
	assert(world.at(600, 300) == window)
	enter()
	assert(window:IsShown() and world.at(600, 300) == ui.layer, strata .. " window is covered")
	EM.Cancel()
	assert(world.at(600, 300) == window)
	window:Hide()
end
assert(not ui.layer:IsVisible(), "no lines while playing")
do
	local now = Grid.Live()
	local free = Grid.Nearest(now.set, { c = 40, r = 5, w = 2, h = 2 }, now.m)
	local l, t, w, h = Grid.Pixels(free, now.m)
	assert(world.at((l + w / 2) * now.k, (t + h / 2) * now.k) == nil, "a free cell is the camera's")
end

io.write("gridedit_spec ok\n")
