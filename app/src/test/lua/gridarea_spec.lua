-- Run from the repo root: lua app/src/test/lua/gridarea_spec.lua
-- Only the player moves things: every other frame has one place on the wheel and on the grid, whatever the buttons do; a grid button stays
-- where it was put, on anything. Only the chat (Jump) and the talents (the wheel's size) make room, and only on the wheel. And the HUD fade behind a window.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local files = { "TouchCore", "Grid", "Slotless", "Wheel", "Context", "Buttons", "GridButtons", "GridCopy", "Actions", "Spellbook", "EditBar", "EditMode", "GridEdit", "GridChoose", "Windows", "Hud" }

local function boot(spec)
	spec.files = files
	spec.frames = function()
		UIPanelWindows = { CharacterFrame = { area = "left" }, PlayerTalentFrame = { area = "left" } }
		for name, size in pairs({ CharacterFrame = { 338, 424 }, PlayerTalentFrame = { 1600, 700 }, PlayerCastingBarFrame = { 208, 11 }, LootFrame = { 170, 240 } }) do
			CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate"):SetSize(size[1], size[2])
			_G[name]:SetPoint("TOPLEFT", 16, -116)
			_G[name]:Hide()
		end
		CreateFrame("Frame", "MinimapCluster", UIParent)
		CreateFrame("Frame", "Minimap", MinimapCluster)
		CreateFrame("Frame", "ChatFrame1", UIParent):SetSize(400, 100)
	end
	return world.boot(spec)
end
local function near(a, b, what) assert(math.abs(a - b) < 0.1, ("%s: %.2f, want %.2f"):format(what, a, b)) end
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

-- 1. One rectangle for everything else ------------------------------------------------------------------------------------------------
local ns
local function opened(name)
	_G[name]:Show()
	world.tick(1)
	local rect = { world.rect(_G[name]) }
	_G[name]:Hide()
	world.tick(1)
	return rect
end
-- linked: with the controls that go along when the player moves the whole wheel (Jump, the mic, stances).
local function others(linked)
	local out = { dock = copy(ns.Dock()), hud = copy(ns.HudRects()), left = ns.LeftInset() }
	out.hud.chat = nil
	out.character = opened("CharacterFrame")
	for _, def in ipairs(ns.Elements()) do
		if not ns.Grid.Has(def.id) and not def.blizz and (linked or def.link ~= "wheel" and not def.id:match("^key:[JM]")) then out[def.id] = { ns.Rect(def.id) } end
	end
	return out
end
local function move(id, x, y, scale)
	local place = ns.Place(id)
	place.x, place.y, place.scale = place.x + x, place.y + y, scale or place.scale
	ns.SetPlace(id, place)
end
ns = boot({ char = {}, forms = 3 })
local all, own = others(true), others()
near(ns.Screen() - all.dock.right, ns.Dp(246) + 16, "the dock ends where it does with the default wheel")
assert(all.menu and all.stance and all["key:JUMP"] and all.hud.loot and all.hud.cast)
assert(ns.Grid.SetMode("grid"))
same(all, others(true), "the grid")
local Grid, Bar = ns.Grid, ns.Grid.Bar
local grid = Grid.Data()
local function put(id, c, r, w) grid.items[id] = Grid.Pin({ c = c, r = r, w = w or 3, h = w or 3 }, Grid.Live().m) Grid.Changed() Grid.Apply() end
put("s1", 20, 27) put("s2", 1, 1) put("main", 30, 12, 9)
local i = world.addQuick(spell(9))
grid.hidden.s4, grid.cell = true, Grid.CELL * 1.25
Grid.Changed() Grid.Apply()
same(all, others(true), "moved, larger, added and removed grid buttons")
ns.RemoveQuick(i)
Grid.SetMode("wheel")
same(all, others(true), "the wheel again")
ns.AddQuick(spell(5))
move("quick:1", 300, 40) move("bags", -200, 60, 1.4) move("target:enemy", -150, 0)
same(all, others(true), "moved wheel buttons")
move("wheel", 120, 60, 1.2)
ns.Wheel.SetGeo({ outerN = 0, pages = 1 })
same(own, others(), "a moved wheel of another shape")
move("key:JUMP", -300, 0)
same(own, others(), "a moved Jump")

-- The chat: on the wheel it ends 6 dp left of a Jump moved into its row, as in Beta 5; on the grid it has one place.
ns = boot({ char = {}, forms = 3 })
local function chatRight()
	world.tick(1)
	local rect = ns.HudRects().chat
	near(ChatFrame1.w, rect.w, "the chat has the new width at once")
	return rect.r
end
local usual = chatRight()
near(usual, ns.Screen() - ns.Dp(231.1 + 16), "the usual place")
move("key:JUMP", -150, 0)
local beside = chatRight()
near(beside, (ns.Rect("key:JUMP")) - ns.Dp(6), "beside Jump on the wheel")
assert(beside < usual - ns.Dp(50))
assert(ns.Grid.SetMode("grid"))
near(chatRight(), usual, "the usual place on the grid")
move("key:JUMP", -30, 0)
near(chatRight(), usual, "also with Jump moved there")
ns.Grid.SetMode("wheel")
near(chatRight(), beside - ns.Dp(30), "beside Jump again")
ns = boot({ char = copy(ns.char), forms = 3 })
move("key:JUMP", -180, 0)
near(chatRight(), beside - ns.Dp(30), "after a login")

-- The talents: on the wheel they end left of the wheel the player shaped, as in Beta 5; on the grid the default wheel counts.
ns = boot({ char = {}, forms = 3 })
local function talentsRight() return opened("PlayerTalentFrame")[3] end
local standard = talentsRight()
ns.Wheel.SetGeo({ rowGap = 30 })
near(talentsRight(), ns.Screen() - ns.Dp(ns.Wheel.Reach(ns.Wheel.GEO) + 8), "left of the wheel")
assert(talentsRight() < standard - ns.Dp(5))
assert(ns.Grid.SetMode("grid"))
near(talentsRight(), standard, "the grid")

-- 2. A button stays where the player put it: on every kind of control, through a login, another screen, a stance, wheel and back -----------
ns = boot({ char = { mode = "grid", grid = { v = 3 } }, forms = 3 })
Grid, Bar, grid = ns.Grid, ns.Grid.Bar, ns.char.grid
local GE, EM = ns.GridEdit, ns.EditMode
ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
local rects = ns.HudRects()
local function box(b) return { b.l, b.t, b.r, b.b } end
local W, H = ns.Screen()
local CONTROLS = { chat = box(rects.chat), minimap = box(rects.minimap), player = box(rects.player), quests = box(rects.tracker), target = box(rects.target), stick = { W * 0.05, H * 0.65, W * 0.18, H * 0.9 }, gear = { ns.Rect("menu") } }
for _, id in ipairs({ "key:JUMP", "key:LATCH", "key:CHAT", "key:MIC", "stance", "pet" }) do if ns.Rect(id) then CONTROLS[id] = { ns.Rect(id) } end end
assert(CONTROLS["key:JUMP"] and CONTROLS["key:LATCH"] and CONTROLS["key:CHAT"] and CONTROLS["key:MIC"] and CONTROLS.stance)

local function finger(x, y, script)
	world.mouse = { x, y }
	local f = script == "OnMouseDown" and world.at(x, y) or GE.ui.layer
	assert(f == GE.ui.layer, "the grid's layer takes it")
	f.scripts[script](f, "LeftButton")
end
local function middle(id) local s = Grid.At(id) return s.l + s.w / 2, s.t + s.h / 2 end
local function drag(id, x, y)
	finger(middle(id))
	finger(x - 20, y, "OnUpdate") finger(x, y, "OnUpdate")
	-- The square under the finger is where it lands, or red where it can not.
	local mark, press = GE.ui.marks[1], { world.rect(GE.ui.marks[1]) }
	local taken = mark.edges[1].color[2] == 0.2
	finger(x, y, "OnMouseUp")
	world.check()
	local s = Grid.At(id)
	assert(taken or math.abs(press[1] - s.l) < 0.1 and math.abs(press[2] - s.t) < 0.1, id .. " lands on the square")
	return taken
end
local down = finger
finger = function(x, y, script) return down(x, y, script or "OnMouseDown") end

EM.Enter()
local n, spots = 0, {}
for name, c in pairs(CONTROLS) do
	n = n + 1
	local id, x, y = "s" .. n, (c[1] + c[3]) / 2, (c[2] + c[4]) / 2
	drag(id, x, y)
	local s = Grid.At(id)
	assert(math.abs(s.l + s.w / 2 - x) <= 1.6 * s.w / 3 + 2 * s.w / 3 and math.abs(s.t + s.h / 2 - y) <= 1.6 * s.w / 3 + 2 * s.w / 3, name .. ": the button is there")
	spots[name] = id
end
EM.Save() EM.Exit()
assert(not EM.IsOpen())
local items = copy(grid.items)
local function stay(what)
	same(items, ns.char.grid.items, what)
	for name, id in pairs(spots) do for k = 1, 6 do assert(ns.Grid.Live().set[id][k] == items[id][k], what .. ": on " .. name) end end
end
stay("saved")
world.setBonus(1) ns.Fire("UPDATE_SHAPESHIFT_FORM") stay("a stance") world.setBonus(0)
world.forms = 6 ns.Fire("UPDATE_SHAPESHIFT_FORMS") ns.Fire("SPELLS_CHANGED") stay("a new stance")
Grid.SetMode("wheel") Grid.SetMode("grid") stay("wheel and back")
local later = copy(ns.char)
for _, screen in ipairs({ { w = 3120, h = 1440, density = 3.75 }, { w = 2184, h = 1968, density = 2.6, cutout = 0 }, { w = 3120, h = 1440, density = 3.75 } }) do
	ns = boot({ char = later, forms = 3, screen = screen })
	later = copy(ns.char)
	stay("a login on " .. screen.w)
end
-- The gear is on top of the one that lies there; any other button is on top of what it lies on.
local gl, gt, gr, gb = ns.Rect("menu")
assert(world.at((gl + gr) / 2, (gt + gb) / 2) == world.named.ForeverywhereTouchMenu, "the gear is reachable")
Grid = ns.Grid
local x, y = middle(spots.stance)
ns.Grid.Bar.SetEntry(ns.Grid.Bar.Ap(), tonumber(spots.stance:sub(2)), spell(7))
later = copy(ns.char)
local top = world.at(x, y)
assert(top == Grid.Frame(spots.stance), "over the stances: " .. tostring(top and top.name) .. (top and top:GetFrameLevel() or ""))

-- A grid saved by Dev 224 is taken as it is, one with its places on top of controls too.
assert(ns.char.grid.v == 3)
local before = copy(later.grid)
ns = boot({ char = copy(later), forms = 3 })
same(before, ns.char.grid, "a saved grid")

-- 3. Size: the cells only. A button that would be off the screen is held at the edge and is back with the size.
ns = boot({ char = { mode = "grid", grid = { v = 3 } } })
Grid, GE = ns.Grid, ns.GridEdit
ns.char.grid.items.s7 = { "L", "B", 5, Grid.Live().m.rows - 3, 3, 3 }
Grid.Changed() Grid.Apply()
items = copy(ns.char.grid.items)
local set = copy(Grid.Live().set)
for step = 1, 20 do
	GE.Size(step <= 5 and 1 or step <= 15 and -1 or 1)
	same(items, ns.char.grid.items, "size step " .. step)
	local now = Grid.Live()
	for id, p in pairs(now.set) do assert(Grid.Inside(Grid.Abs(p, now.m), now.m), id .. " on the screen") end
	if step == 5 then assert(now.set.s7[4] < items.s7[4], "held at the top edge") end
end
same(set, Grid.Live().set, "100 % again")

-- 4. Beside another one: at most two cells away, shown while dragging; else taken. Never smaller.
local m = Grid.Live().m
for id in pairs(copy(Grid.Live().set)) do if id ~= "s1" and id ~= "s2" then ns.char.grid.hidden[id] = true end end
ns.char.grid.items.s1, ns.char.grid.items.s2 = Grid.Pin({ c = 10, r = 10, w = 3, h = 3 }, m), Grid.Pin({ c = 30, r = 10, w = 3, h = 3 }, m)
Grid.Changed() Grid.Apply()
ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
ns.EditMode.Enter()
local cell = m.cell * Grid.Live().k
local function at(id) return Grid.Abs(Grid.Live().set[id], m) end
local function to(c, r) local ax, ay = middle("s1") local a = at("s1") local taken = drag("s1", ax + (c - a.c) * cell, ay + (r - a.r) * cell) return at("s1"), taken end
local a, taken = to(28, 10)
assert(not taken and a.c == 27 and a.r == 10 and a.w == 3 and at("s2").c == 30, "two cells over it: beside it")
a = to(30, 10)
assert(a.c == 30 and at("s2").c == 27, "on it: they change places")
ns.char.grid.items.s2 = Grid.Pin({ c = 20, r = 10, w = 9, h = 9 }, m)
Grid.Changed() Grid.Apply()
a, taken = to(23, 13)
assert(taken and a.c == 30 and a.r == 10, "in the middle of a large one: taken")
ns.EditMode.Exit()

-- 5. Edit Mode: every button on the screen has a square or a box. The dark circle in the owner's picture was the pet portrait of a character
-- without a pet, shown for editing and left out of the grid's view.
for _, class in ipairs({ "WARRIOR", "HUNTER" }) do
	for _, forms in ipairs({ 0, 3 }) do
		world.class = class
		ns = boot({ char = { mode = "grid", grid = { v = 3, pages = 2 } }, forms = forms })
		Grid, EM = ns.Grid, ns.EditMode
		ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
		for _, size in ipairs({ 1, 1.1, 1.25 }) do
			Grid.Data().cell = Grid.CELL * size
			Grid.Changed() Grid.Apply()
			EM.Enter()
			world.update()
			local squares, boxes = {}, {}
			for id in pairs(Grid.Live().set) do squares[#squares + 1] = { world.touch(Grid.Frame(id)) } end
			for _, f in ipairs(world.frames) do if rawget(f, "def") and f:IsVisible() then boxes[#boxes + 1] = { world.rect(f) } end end
			local seen = 0
			for _, f in ipairs(world.frames) do
				local top = f
				while rawget(top, "parent") and top.parent ~= UIParent do top = top.parent end
				local l, t, r, b
				if rawget(f, "fwtSlot") and f:IsVisible() and f.name ~= "ForeverywhereTouchMenu" and top ~= ns.EditBar.bar and top ~= ns.EditBar.row then l, t, r, b = world.rect(f) end
				if l and r - l > 2 then
					local x, y, ok = (l + r) / 2, (t + b) / 2, false
					for _, list in ipairs({ squares, boxes }) do for _, q in ipairs(list) do ok = ok or x >= q[1] and x <= q[3] and y >= q[2] and y <= q[4] end end
					assert(ok, ("%s at %s: %s has no square"):format(class, size, tostring(f.name)))
					seen = seen + 1
				end
			end
			assert(seen > 25, "buttons are there")
			assert((world.named.ForeverywhereTouchPet and world.named.ForeverywhereTouchPet:IsVisible() or false) == (class == "HUNTER"), class .. ": the pet")
			EM.Exit()
		end
	end
end
world.class = nil

-- The grid's buttons come first, a box gets the finger where none is. The boxes are the wheel's, filled, and gold when
-- selected, but lie under the grid's buttons and over the lines and the other controls.
GE = ns.GridEdit
EM.Enter()
local mover
for _, f in ipairs(world.frames) do local def = rawget(f, "def") if def and def.id == "key:CHAT" then mover = f end end
local l, t, r, b = world.rect(mover)
local function kit(want)
	assert(mover.sel:IsShown() and mover.sel.kit == want and mover:GetFrameStrata() == "MEDIUM" and ns.GridEdit.ui.field:GetFrameStrata() == "BACKGROUND", tostring(mover.sel.kit))
	for _, f in ipairs(world.frames) do
		local def = rawget(f, "def")
		if def and f:IsVisible() then
			assert(f.sel:GetFrameLevel() < Grid.Frame("s3"):GetFrameLevel() and Grid.Frame("s3"):GetFrameStrata() == "MEDIUM", def.id .. " lies over the buttons")
			assert(f:GetFrameLevel() > ns.Buttons.stance[1]:GetFrameLevel(), def.id .. " lies under the stances")
		end
	end
end
kit("editmode-actionbar-highlight")
drag("s3", (l + r) / 2, (t + b) / 2)
assert(ns.GridEdit.Selected() == "s3" and not EM.Selected())
finger((l + r) / 2, (t + b) / 2) finger(0, 0, "OnMouseUp")
assert(ns.GridEdit.Selected() == "s3", "the button on the box")
local s = Grid.At("s3")
local px, py
for dx = 1, 9 do for dy = 1, 9 do
	local x, y = l + (r - l) * dx / 10, t + (b - t) * dy / 10
	if x < s.l or x > s.l + s.w or y < s.t or y > s.t + s.h then px, py = x, y end
end end
if not px then
	drag("s3", 700, 200)
	px, py = (l + r) / 2, (t + b) / 2
end
finger(px, py) finger(px, py, "OnMouseUp")
assert(EM.Selected() and EM.Selected().id == "key:CHAT" and not ns.GridEdit.Selected(), "the box where no button is")
kit("editmode-actionbar-selected")
EM.SetView("wheel")
assert(mover.sel.kit == "editmode-actionbar-highlight" and mover:GetFrameStrata() == "HIGH" and mover:GetFrameLevel() > 20, "the same box on the wheel, over everything")
EM.Exit()

-- 6. Behind a window the buttons fade with their opacity kept.
ns = boot({ char = {}, forms = 3 })
ns.Grid.SetMode("grid")
grid, Bar = ns.Grid.Data(), ns.Grid.Bar
CharacterFrame:Show()
world.tick(1)
near(Bar.header.alpha, 0.25, "spells fade")
near(ns.Wheel.main.alpha, 1, "main keeps its own") near(ns.Wheel.header.alpha, 0.25, "its header fades")
grid.opacity = 50
ns.Grid.Changed() ns.Grid.Apply()
near(Bar.header.alpha, 0.125, "faded and half transparent") near(ns.Wheel.targets.enemy.alpha, 0.125, "target button")
world.fight(true)
CharacterFrame:Hide()
world.tick(1)
world.fight(false)
near(Bar.header.alpha, 0.5, "back to its opacity") near(ns.Wheel.targets.enemy.alpha, 0.5, "target button") near(ns.Buttons.quick[1].alpha, 0.5, "quick button")
near(world.named.ForeverywhereTouchBags.alpha, 0.5, "bags")
world.check()
io.write("gridarea_spec ok\n")
