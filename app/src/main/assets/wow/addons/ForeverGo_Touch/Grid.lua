local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- The button grid: a second layout next to the spellwheel, chosen per character (ns.char.mode = "grid"; missing = the wheel). Only the
-- wheel's own parts, bags and the quick buttons are on it; every other control stays where the wheel has it.
-- A place is { side "L" | "R", edge "T" | "B", column, row, width, height, shape? } in cells from that corner, so it survives
-- another screen shape. No two buttons overlap. The rules below draw nothing.
--
-- ns.Grid was the phone canvas function (TouchCore.lua); calling it still returns that canvas.
local canvas = ns.Grid
local Grid = setmetatable({}, { __call = function() return canvas() end })
ns.Grid = Grid

-- dp. CELL: a cell at 100 %. EDGE, SIDE: kept free at the top and bottom, and at the sides (the round corners). SMALL: the wheel's own
-- button size; under it a button is small for a finger.
local CELL, EDGE, SIDE, SMALL = 11.6, 6, 12, 32
-- Cells: a normal button, interact, and the smallest and largest button.
local UNIT, MAIN, LEAST, MOST = 3, 6, 2, 20
-- Another version's grid is not read: version 2 is carried over, an older one is made again from the wheel (GridCopy.lua).
local VERSION = 3
-- Spell buttons, made at load; the first PLACES of them get a place in a new grid. A page is one set of spells for all of them.
local BUTTONS, PLACES, MOST_PAGES = 36, 24, 4
Grid.CELL, Grid.SMALL, Grid.UNIT, Grid.MAIN, Grid.LEAST, Grid.VERSION, Grid.BUTTONS, Grid.MOST_PAGES = CELL, SMALL, UNIT, MAIN, LEAST, VERSION, BUTTONS, MOST_PAGES

local function round(v) return math.floor(v + 0.5) end

-- The lattice of whole cells, all in whole pixels from the top left. spec: the screen in pixels, d pixels per dp, left the camera
-- cutout, cell in dp.
function Grid.Metrics(spec)
	local w, h, d = spec.w, spec.h, spec.d
	local cell, left, side, edge = round((spec.cell or CELL) * d), math.ceil(math.max(SIDE * d, spec.left or 0)), math.ceil(SIDE * d), math.ceil(EDGE * d)
	local cols, rows = math.floor((w - left - side) / cell), math.floor((h - 2 * edge) / cell)

	return { w = w, h = h, d = d, cell = cell, cols = cols, rows = rows, x = left + math.floor((w - left - side - cols * cell) / 2), y = math.floor((h - rows * cell) / 2) }
end

-- A stored place as cells from the top left, and back: tied to the nearest side, to the top only in the top quarter.
function Grid.Abs(p, m)
	local w, h = p[5], p[6]

	return { c = p[1] == "L" and p[3] or m.cols - p[3] - w, r = p[2] == "T" and p[4] or m.rows - p[4] - h, w = w, h = h }
end

function Grid.Pin(a, m, shape)
	local c, r, w, h = a.c, a.r, a.w, a.h
	local left, top = c + w / 2 < m.cols / 2, r + h / 2 < m.rows / 4

	return { left and "L" or "R", top and "T" or "B", left and c or m.cols - c - w, top and r or m.rows - r - h, w, h, shape }
end

function Grid.Inside(a, m) return a.c >= 0 and a.r >= 0 and a.c + a.w <= m.cols and a.r + a.h <= m.rows end

local function hits(a, b) return a.c < b.c + b.w and b.c < a.c + a.w and a.r < b.r + b.h and b.r < a.r + a.h end
Grid.Hits = hits

-- Pixels of a box of cells: left, top, width, height.
function Grid.Pixels(a, m) return m.x + a.c * m.cell, m.y + a.r * m.cell, a.w * m.cell, a.h * m.cell end

-- The buttons of set (id -> place) a box covers, in a fixed order.
function Grid.Under(set, a, m, skip)
	local out = {}
	for id, p in pairs(set) do
		if id ~= skip and hits(a, Grid.Abs(p, m)) then out[#out + 1] = id end
	end
	table.sort(out)

	return out
end

-- Whether a box of cells stays off keep: rectangles in pixels { left, top, right, bottom } that no button may cover (Grid.Keep).
function Grid.Clear(a, m, keep)
	local l, t, w, h = Grid.Pixels(a, m)
	for _, k in ipairs(keep or {}) do if l < k[3] and k[1] < l + w and t < k[4] and k[2] < t + h then return false end end

	return true
end

local function fits(set, a, m, skip, keep) return Grid.Inside(a, m) and #Grid.Under(set, a, m, skip) == 0 and Grid.Clear(a, m, keep) end
Grid.Fits = fits

local function occupied(set, m, skip, keep)
	local taken = {}
	local function mark(c1, r1, c2, r2)
		for r = math.max(0, r1), math.min(m.rows, r2) - 1 do
			for c = math.max(0, c1), math.min(m.cols, c2) - 1 do taken[r * m.cols + c] = true end
		end
	end
	for id, p in pairs(set) do
		if id ~= skip then
			local a = Grid.Abs(p, m)
			mark(a.c, a.r, a.c + a.w, a.r + a.h)
		end
	end
	for _, k in ipairs(keep or {}) do
		mark(math.floor((k[1] - m.x) / m.cell), math.floor((k[2] - m.y) / m.cell), math.ceil((k[3] - m.x) / m.cell), math.ceil((k[4] - m.y) / m.cell))
	end

	return taken
end

-- The nearest free box to want. It gets smaller, down to least cells, only when nothing else fits; nil when there is no room.
function Grid.Nearest(set, want, m, skip, keep, least)
	local taken = occupied(set, m, skip, keep)
	local function free(c, r, w, h)
		for y = r, r + h - 1 do
			for x = c, c + w - 1 do if taken[y * m.cols + x] then return false end end
		end

		return true
	end
	local w, h, cx, cy = want.w, want.h, want.c + want.w / 2, want.r + want.h / 2
	while true do
		local best, far = nil, math.huge
		for r = 0, m.rows - h do
			for c = 0, m.cols - w do
				local d = (c + w / 2 - cx) ^ 2 + (r + h / 2 - cy) ^ 2
				if d < far and free(c, r, w, h) then best, far = { c = c, r = r, w = w, h = h }, d end
			end
		end
		if best or math.min(w, h) <= (least or LEAST) then return best end
		w, h = w - 1, h - 1
	end
end

-- Whatever is off the screen or on another button moves to the nearest free place off keep, those nearest to interact first.
-- A button that only lies on keep stays; firm lists what none may lie on. Changes set and returns the ids
-- without any room, which are taken out of it.
function Grid.Settle(set, m, keep, firm)
	local main = set.main and Grid.Abs(set.main, m) or { c = m.cols, r = m.rows, w = 0, h = 0 }
	local ids, far, lost = {}, {}, {}
	for id, p in pairs(set) do
		local a = Grid.Abs(p, m)
		ids[#ids + 1] = id
		far[id] = id == "main" and -1 or (a.c + a.w / 2 - main.c - main.w / 2) ^ 2 + (a.r + a.h / 2 - main.r - main.h / 2) ^ 2
	end
	table.sort(ids, function(a, b)
		if far[a] ~= far[b] then return far[a] < far[b] end

		return a < b
	end)
	local done = {}
	for _, id in ipairs(ids) do
		local a = Grid.Abs(set[id], m)
		if not fits(done, a, m, nil, firm) then
			a = Grid.Nearest(done, a, m, nil, keep)
			set[id] = a and Grid.Pin(a, m, set[id][7]) or nil
			if not a then lost[#lost + 1] = id end
		end
		done[id] = set[id]
	end

	return lost
end

-- Another cell size: interact keeps its middle, and what hangs on the same corner moves with it. The rest stays at its own corner.
function Grid.Rescale(set, from, to)
	local main = set.main
	if not main then return end

	local a = Grid.Abs(main, from)
	local x, y, w, h = Grid.Pixels(a, from)
	local p = Grid.Pin({ c = round((x + w / 2 - to.x) / to.cell - a.w / 2), r = round((y + h / 2 - to.y) / to.cell - a.h / 2), w = a.w, h = a.h }, to)
	local dc, dr = p[3] - main[3], p[4] - main[4]
	if p[1] ~= main[1] or p[2] ~= main[2] then return end

	for _, q in pairs(set) do
		if q[1] == p[1] then q[3] = q[3] + dc end
		if q[2] == p[2] then q[4] = q[4] + dr end
	end
end

-- A new button on the tapped cell: a normal one around it, in line with interact when it can, or the smallest. nil without room.
function Grid.Spot(set, a, m, keep)
	local main = set.main and Grid.Abs(set.main, m) or { c = 0, r = 0 }
	for _, n in ipairs({ UNIT, LEAST }) do
		local best, odd
		for c = a.c - n + 1, a.c do
			for r = a.r - n + 1, a.r do
				local box = { c = c, r = r, w = n, h = n }
				if fits(set, box, m, nil, keep) then
					local off = (c - main.c) % n + (r - main.r) % n
					if not best or off < odd then best, odd = box, off end
				end
			end
		end
		if best then return best end
	end
end

-- The button a dragged one changes places with: the same size, at least half covered.
function Grid.Partner(set, taken, to, m)
	for _, id in ipairs(taken) do
		local b = Grid.Abs(set[id], m)
		local over = (to.w - math.abs(b.c - to.c)) * (to.h - math.abs(b.r - to.r))
		if b.w == to.w and b.h == to.h and 2 * over >= to.w * to.h then return id end
	end
end

-- One step larger (1) or smaller (-1).
function Grid.Grown(p, by)
	local w, h = p[5] + by, p[6] + by
	if math.min(w, h) >= LEAST and math.max(w, h) <= MOST then return w, h end
end

-- The box at the new size, growing from each corner in turn. Without a free one: nil and the box to show as taken.
function Grid.Resized(set, id, w, h, m, keep)
	local p = set[id]
	local a, left, top = Grid.Abs(p, m), p[1] == "L", p[2] == "T"
	local shown
	for _, try in ipairs({ { left, top }, { left, not top }, { not left, top }, { not left, not top } }) do
		local box = { c = try[1] and a.c or a.c + a.w - w, r = try[2] and a.r or a.r + a.h - h, w = w, h = h }
		if fits(set, box, m, id, keep) then return box end
		shown = shown or Grid.Inside(box, m) and box or nil
	end

	return nil, shown
end

-- A new grid's places, in normal buttons from interact: column 1, 2, ... to its left, 0 and -1 over it, -2 on its right; row 0 and 1 beside it,
-- 2, 3, ... over it. On the left half of the screen the columns run the other way, near the top the rows do.
local SPELLS = { { 1, 0 }, { 1, 1 }, { 1, 2 }, { 0, 2 }, { -1, 2 }, { 2, 0 }, { 2, 1 }, { 2, 2 }, { 2, 3 }, { 1, 3 }, { 0, 3 }, { -1, 3 } }
for column = 3, 5 do for row = 0, 3 do SPELLS[#SPELLS + 1] = { column, row } end end
-- Then the places that stand in for taken ones.
for column = 6, 8 do for row = 0, 3 do SPELLS[#SPELLS + 1] = { column, row } end end
for row = 4, 5 do for column = -1, 5 do SPELLS[#SPELLS + 1] = { column, row } end end
local BESIDE = { { "clear", 0 }, { "friend", 1 }, { "enemy", 2 }, { "page", 3 } }

-- Places (id -> place) with interact's middle at x, y pixels, off keep, and how many buttons had no room. fixed: { id, box } that come
-- before the spells.
function Grid.Build(m, x, y, keep, fixed)
	local set, lost = {}, 0
	local function add(id, a, want)
		a = a and fits(set, a, m, nil, keep) and a or Grid.Nearest(set, want or a, m, nil, keep, UNIT)
		if a then set[id] = Grid.Pin(a, m) else lost = lost + 1 end
	end
	add("main", { c = round((x - m.x) / m.cell - MAIN / 2), r = round((y - m.y) / m.cell - MAIN / 2), w = MAIN, h = MAIN })
	if not set.main then return set, lost end

	local main = Grid.Abs(set.main, m)
	local left, top = main.c + MAIN / 2 < m.cols / 2, main.r + MAIN / 2 < m.rows / 2
	local function at(column, row)
		return { c = left and main.c + UNIT * (column + 1) or main.c - UNIT * column, r = top and main.r + UNIT * row or main.r + UNIT * (1 - row), w = UNIT, h = UNIT }
	end
	for _, spec in ipairs(fixed or {}) do add(spec[1], nil, spec[2]) end
	for _, spec in ipairs(BESIDE) do add(spec[1], at(-2, spec[2])) end
	local n = 0
	for _, spec in ipairs(SPELLS) do
		local a = at(spec[1], spec[2])
		if n < PLACES and fits(set, a, m, nil, keep) and (a.c + UNIT / 2 < m.cols / 2) == left then
			n = n + 1
			set["s" .. n] = Grid.Pin(a, m)
		end
	end
	for i = n + 1, PLACES do add("s" .. i, nil, at(1, 0)) end

	return set, lost
end

-- State ------------------------------------------------------------------------------------------------------------------------
-- ns.char.grid = { v, rev, from, pages, cell, shape, gap, opacity, items = { id = place }, hidden = { id = true },
-- targetOnly = { id = true }, sets (GridButtons.lua), quick = { [i] = entry } }. rev counts the changes.

function Grid.Data()
	local grid = ns.char and ns.char.grid

	return type(grid) == "table" and grid.v == VERSION and grid or nil
end
function Grid.On() return Grid.Data() ~= nil and ns.char.mode == "grid" end

function Grid.Changed()
	local grid = Grid.Data()
	grid.rev = (grid.rev or 0) + 1
	ns.Dirty(true)
end

function Grid.Pages() return (Grid.Data() or {}).pages or 1 end

-- The lattice at a cell size (dp), and UIParent units per pixel. A pixel is one of the picture the game draws, which on a phone has
-- fewer of them than the screen: only on those a line is sharp.
local function here(cell)
	local _, high = GetPhysicalScreenSize()
	local w, h = ns.Screen()
	local k = h / high

	return Grid.Metrics({ w = round(w / k), h = high, d = ns.Dp(1) / k, left = ns.Cutout() / k, cell = cell }), k
end
Grid.Here = here

-- What is on the grid. Item ids are short; the HUD's elements have their own names.
local ELEMENTS = { wheel = "main", bags = "bags", ["target:enemy"] = "enemy", ["target:friend"] = "friend", ["target:clear"] = "clear" }
Grid.ELEMENTS = ELEMENTS
function Grid.Has(element) return ELEMENTS[element] ~= nil or element:match("^quick:") ~= nil end

local PET_CLASS = { HUNTER = true, WARLOCK = true }

-- Whether a control that stays put can show for this character. In the editor the others would only cover buttons.
function Grid.Used(element)
	if element == "pet" then return ns.On("petCluster") and PET_CLASS[select(2, UnitClass("player"))] end
	if element == "stance" then return #ns.Buttons.stanceForms() >= 2 end
	if element == "quests" then return ns.On("questBox") end

	return true
end

-- The controls that are not on the grid, from their places (some draw nothing here: the app does). { element, left, top, right, bottom }.
local function fixed()
	local out = {}
	for _, def in ipairs(ns.Elements()) do
		local id, frame = def.id, def.frame
		local place = not def.blizz and not Grid.Has(id) and Grid.Used(id) and ns.Place(id)
		if place and place.visible ~= false then
			local l, t, r, b
			if place.link or place.point then
				local scale = place.scale or 1
				local w, h = frame:GetWidth() * scale, frame:GetHeight() * scale
				l, t = ns.Buttons.placeRect(place, w, h, def.linkPoint)
				r, b = l + w, t + h
				-- The app can move Shift, Ctrl and Alt off the camera cutout.
				if id == "key:LATCH" and l < ns.Cutout() then r = ns.Cutout() + w end
			else
				l, t, r, b = ns.Rect(id)
			end
			if l then out[#out + 1] = { id, l, t, r, b } end
		end
	end

	return out
end

-- What no grid button is put on, in pixels: those controls, the player frame and the minimap.
function Grid.Keep()
	local _, k = here()
	local out = {}
	for _, f in ipairs(fixed()) do out[#out + 1] = { f[2] / k, f[3] / k, f[4] / k, f[5] / k } end
	local ok, rects = pcall(function() return ns.HudRects and ns.HudRects() end)
	for _, name in ipairs({ "player", "minimap" }) do
		local r = ok and rects and rects[name]
		if r and r.l then out[#out + 1] = { r.l / k, r.t / k, r.r / k, r.b / k } end
	end

	return out
end

-- Cells across for a size on the wheel, and the box around the place an element has there.
function Grid.Span(scale) return math.max(UNIT, round(UNIT * scale)) end

function Grid.WheelBox(element, m, k)
	local place = ns.Place(element)
	local side, n = ns.Dp(SMALL) * (place.scale or 1), Grid.Span(place.scale or 1)
	local l, t = ns.Buttons.placeRect(place, side, side)

	return { c = round(((l + side / 2) / k - m.x) / m.cell - n / 2), r = round(((t + side / 2) / k - m.y) / m.cell - n / 2), w = n, h = n }
end

-- The places for this screen: interact and bags where the wheel has them, the rest around interact.
function Grid.Arrange(cell)
	local m, k = here(cell)
	local x, y = ns.Link.Center()

	return Grid.Build(m, x / k, y / k, Grid.Keep(), { { "bags", Grid.WheelBox("bags", m, k) } })
end

-- A button without room counts as removed: Choose has it.
function Grid.HideLost(grid)
	local function check(id) if not grid.items[id] then grid.items[id], grid.hidden[id] = { "R", "B", 0, 0, UNIT, UNIT }, true end end
	for _, id in pairs(ELEMENTS) do check(id) end
	check("page")
	for i = 1, PLACES do check("s" .. i) end
end

-- Settings of a new grid, and how many buttons had no room.
function Grid.New()
	local items, lost = Grid.Arrange()
	local grid = { v = VERSION, rev = 0, from = "new", pages = 1, cell = CELL, shape = "round", gap = 3, opacity = 100, items = items, hidden = {}, targetOnly = {}, sets = {}, quick = {} }
	Grid.HideLost(grid)

	return grid, lost
end

-- The gear, in pixels: no button lies on it, whatever is saved.
local function gear(k)
	local side = ns.Dp(SMALL)
	local l, t = ns.Buttons.placeRect(ns.Place("menu"), side, side)

	return { { l / k, t / k, (l + side) / k, (t + side) / k } }
end

-- Bags at the free place nearest to where the wheel has them; removed when they are off there.
local function addBags(grid)
	local m, k = here(grid.cell)
	local set, keep = Grid.Reserved(grid), Grid.Keep()
	Grid.Settle(set, m, keep, gear(k))
	local want = Grid.WheelBox("bags", m, k)
	local box = Grid.Nearest(set, want, m, nil, keep, UNIT)
	grid.items.bags = Grid.Pin(box or want, m)
	if not box or ns.Place("bags").visible == false then grid.hidden.bags = true end
end

-- What is on the screen now (Grid.Live).
local live, liveKey, busy

-- Saved data can miss any of it (a hand edit).
local function fill(grid)
	grid = grid or Grid.Data()
	if not grid then return end

	for name, value in pairs(Grid.New()) do
		if type(grid[name]) ~= type(value) then grid[name] = name == "items" and Grid.Arrange(grid.cell) or value end
	end
	-- Dev 223 had the gear on the grid.
	grid.items.menu, grid.hidden.menu = nil, nil
end

-- With bags, and worked out anew. Only once the controls that stay put have their sizes: Grid.Keep reads them.
function Grid.Fill(grid)
	grid = grid or Grid.Data()
	if not grid then return end

	fill(grid)
	if not grid.items.bags then addBags(grid) end
	live = nil
end
-- They get their sizes after FWT_READY. Before GridButtons.lua's listener, which applies what changed.
ns.Listen("PLAYER_ENTERING_WORLD", function() Grid.Fill() end)
ns.Listen("FWT_READY", function()
	fill()
	local draft = ns.char and ns.char.draft
	local grid = type(draft) == "table" and type(draft.grid) == "table" and draft.grid.grid
	if type(grid) == "table" and type(grid.items) == "table" then grid.items.menu = nil end
end)

function Grid.Square(id)
	local grid = Grid.Data()
	local p = grid.items[id]

	return (p and p[7] or grid.shape) == "square"
end

-- The page button needs a second page. It keeps its place meanwhile.
function Grid.Present(id, grid) return id ~= "page" or grid.pages > 1 end

-- Copies of the places in use.
local function reserved(grid)
	local set = {}
	for id, p in pairs(grid.items) do if not grid.hidden[id] and Grid.Present(id, grid) then set[id] = { unpack(p) } end end

	return set
end
Grid.Reserved = reserved

-- What is on the screen now: { m, k, set = { id = place } }. Worked out from the saved places without changing them, so another
-- screen and back gives the first arrangement again. A control that stays put and now lies on a button does not move it.
function Grid.Live()
	local grid = Grid.Data()
	if not grid then return nil end

	local w, h = ns.Screen()
	local _, high = GetPhysicalScreenSize()
	local now = table.concat({ tostring(grid), grid.rev or 0, w, h, high, ns.Dp(1), ns.Cutout() }, " ")
	if live and liveKey == now then return live end

	local m, k = here(grid.cell)
	local set = reserved(grid)
	-- The HUD's places ask for the grid's (GridSpot, GridBetween); the two that are needed here do not depend on them.
	busy = true
	local keep = Grid.Keep()
	busy = false
	local lost = Grid.Settle(set, m, keep, gear(k))
	live, liveKey = { m = m, k = k, set = set, lost = lost }, now

	return live
end

-- The cell at a point (UIParent units).
function Grid.CellAt(x, y)
	local m, k = Grid.Live().m, Grid.Live().k
	return { c = math.floor((x / k - m.x) / m.cell), r = math.floor((y / k - m.y) / m.cell), w = 1, h = 1 }
end

-- dp drawn less on every side for the gap; the touch area stays the whole place.
local function padOf(grid, w, h) return math.min(ns.Dp(grid.gap or 0) / 2, math.min(w, h) * 0.2) end

-- Where a button is: { l, t, w, h } its touch place and d its drawn size (UIParent units), shown, target (only with a target), square.
function Grid.At(id)
	local grid, now = Grid.Data(), Grid.Live()
	local p = now.set[id]
	if not p then return { shown = false, l = 0, t = 0, w = 1, h = 1, d = 1 } end

	local l, t, w, h = Grid.Pixels(Grid.Abs(p, now.m), now.m)
	local k = now.k
	l, t, w, h = l * k, t * k, w * k, h * k

	return { shown = true, l = l, t = t, w = w, h = h, d = math.min(w, h) - 2 * padOf(grid, w, h), target = grid.targetOnly[id], square = Grid.Square(id) }
end

-- An element's or item's spot on the grid; nil while the wheel is active, and then everything goes on as without the grid.
function ns.GridSpot(id)
	if busy or not Grid.On() then return nil end

	return Grid.At(ELEMENTS[id] or id:gsub("^quick:", "q"))
end

function Grid.Opacity() return Grid.On() and (Grid.Data().opacity or 100) / 100 or 1 end

local editing = false
ns.Listen("FWT_EDIT", function(on) editing = not not on end)

-- Shows, hides or ties a protected button to the target. Out of combat; the game then runs the rule, in combat too. A hidden button
-- takes no touches. While editing it shows without a target too.
function Grid.Drive(frame, spot)
	local rule = not spot.shown and "hide" or spot.target and not editing and ns.Wheel.NO_TARGET_HIDE or "show"
	RegisterStateDriver(frame, "visibility", rule)
end

-- Puts one button there: the frame is the drawn size, so all its art fits, and its touch area reaches over the whole place.
function Grid.Put(frame, spot, inset, dy)
	local d, cx, cy = spot.d, spot.l + spot.w / 2, spot.t + spot.h / 2
	local x, y = (spot.w - d) / 2, (spot.h - d) / 2
	frame.fgOnGrid = true
	frame:SetScale(1)
	frame:SetSize(d, d)
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", UIParent, "TOPLEFT", cx, -cy)
	frame:SetHitRectInsets(-x, -x, -y, -y)
	ns.Slot.Shape(frame, spot.square)
	ns.Slot.Size(frame, d, inset, dy)

	return -x, -y
end

-- Back to the wheel: what the wheel's own layout does not set again. Nothing for a button that never was on the grid.
function ns.GridLeave(frame, driven)
	if not frame.fgOnGrid then return end

	frame.fgOnGrid = nil
	ns.Slot.Shape(frame, false)
	frame:SetHitRectInsets(0, 0, 0, 0)
	frame:SetAlpha(1)
	if driven then UnregisterStateDriver(frame, "visibility") end
end

-- The rectangle of the active block of buttons at the bottom right (left, top, right, bottom in UIParent units from the top left):
-- windows, chat and the menu strip keep clear of it. On the grid what stands in the right half, below the top quarter, with the controls
-- there that are not the grid's.
function Grid.BlockRect()
	if not Grid.On() then return ns.Rect("wheel") end

	local now, W, H, L, T, R, B = Grid.Live(), ns.Screen()
	local k = now.k
	local function add(l, t, r, b)
		if l + r >= W and t + b >= H / 2 then L, T, R, B = math.min(L or l, l), math.min(T or t, t), math.max(R or 0, r), math.max(B or 0, b) end
	end
	for _, p in pairs(now.set) do
		local l, t, w, h = Grid.Pixels(Grid.Abs(p, now.m), now.m)
		add(l * k, t * k, (l + w) * k, (t + h) * k)
	end
	for _, f in ipairs(fixed()) do add(f[2], f[3], f[4], f[5]) end

	return L, T, R, B
end

-- The same for TouchCore, Windows and Hud: nothing on the wheel, and without a block the bottom right corner.
function ns.GridArea()
	if not Grid.On() then return nil end

	local l, t, r, b = Grid.BlockRect()
	if l then return l, t, r, b end
	local w, h = ns.Screen()
	return w, h, w, h
end

-- The widest free strip at that height, right of from (UIParent units): its left and right edge. nil on the wheel. The stick's zone is
-- free: the chat lies in it on the wheel too.
function ns.GridBetween(top, bottom, from)
	if busy or not Grid.On() then return nil end

	local now, screenW = Grid.Live(), (ns.Screen())
	local taken, free, left, right = { { screenW, screenW } }, from, from, from
	local function add(l, t, r, b) if t < bottom and b > top then taken[#taken + 1] = { l, r } end end
	for _, p in pairs(now.set) do
		local l, t, w, h = Grid.Pixels(Grid.Abs(p, now.m), now.m)
		add(l * now.k, t * now.k, (l + w) * now.k, (t + h) * now.k)
	end
	for _, f in ipairs(fixed()) do if f[1] ~= "key:STICK" then add(f[2], f[3], f[4], f[5]) end end
	table.sort(taken, function(a, b) return a[1] < b[1] end)
	for _, s in ipairs(taken) do
		if s[1] - free > right - left then left, right = free, s[1] end
		free = math.max(free, s[2])
	end

	return left, right
end
