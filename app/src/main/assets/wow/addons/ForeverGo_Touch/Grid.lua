local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- The button grid: a second layout next to the spellwheel, chosen per character (ns.char.mode = "grid"; missing = the wheel). Only the
-- wheel's own parts, bags and the quick buttons are on it; every other control stays where the wheel has it.
-- A place is { side "L" | "R", edge "T" | "B", column, row, width, height, shape? } in cells from that corner, so it survives
-- another screen shape. Only the player moves or resizes a button: nothing here looks at what else is on the screen, except once, for the
-- places of a new grid. The rules below draw nothing.
--
-- ns.Grid was the phone canvas function (TouchCore.lua); calling it still returns that canvas.
local canvas = ns.Grid
local Grid = setmetatable({}, { __call = function() return canvas() end })
ns.Grid = Grid

-- dp. CELL: a cell at 100 %. EDGE, SIDE: kept free at the top and bottom, and at the sides (the round corners).
local CELL, EDGE, SIDE = 11.6, 6, 12
-- Cells: a normal button, interact, and the smallest and largest button.
local UNIT, MAIN, LEAST, MOST = 3, 6, 2, 20
-- Another version's grid is not read: version 2 is carried over, an older one is made again from the wheel (GridCopy.lua).
local VERSION = 3
-- Spell buttons, made at load; the first PLACES of them get a place in a new grid. A page is one set of spells for all of them.
local BUTTONS, PLACES, MOST_PAGES = 36, 24, 4
-- How far from the finger a button may land when something else of the grid is under it, in cells.
local REACH = 2
Grid.CELL, Grid.UNIT, Grid.MAIN, Grid.REACH, Grid.VERSION, Grid.BUTTONS, Grid.MOST_PAGES = CELL, UNIT, MAIN, REACH, VERSION, BUTTONS, MOST_PAGES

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

-- keep: more boxes of cells to stay off (a new grid's; nothing else has any).
function Grid.Fits(set, a, m, skip, keep)
	for _, k in ipairs(keep or {}) do if hits(a, k) then return false end end

	return Grid.Inside(a, m) and #Grid.Under(set, a, m, skip) == 0
end
local fits = Grid.Fits

-- The free box nearest to want, at most reach cells away each way (any distance without it), or nil. Always want's size.
function Grid.Nearest(set, want, m, skip, reach, keep)
	local taken = { unpack(keep or {}) }
	for id, p in pairs(set) do if id ~= skip then taken[#taken + 1] = Grid.Abs(p, m) end end
	local function free(a)
		for _, b in ipairs(taken) do if hits(a, b) then return false end end

		return true
	end
	local w, h, best, far = want.w, want.h, nil, math.huge
	reach = reach or math.max(m.cols, m.rows)
	for r = math.max(0, math.ceil(want.r - reach)), math.min(m.rows - h, math.floor(want.r + reach)) do
		for c = math.max(0, math.ceil(want.c - reach)), math.min(m.cols - w, math.floor(want.c + reach)) do
			local d, a = (c - want.c) ^ 2 + (r - want.r) ^ 2, { c = c, r = r, w = w, h = h }
			if d < far and free(a) then best, far = a, d end
		end
	end

	return best
end

-- A box of n by n cells with its middle at x, y pixels.
function Grid.Around(x, y, n, m) return { c = round((x - m.x) / m.cell - n / 2), r = round((y - m.y) / m.cell - n / 2), w = n, h = n } end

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
function Grid.Resized(set, id, w, h, m)
	local p = set[id]
	local a, left, top = Grid.Abs(p, m), p[1] == "L", p[2] == "T"
	local shown
	for _, try in ipairs({ { left, top }, { left, not top }, { not left, top }, { not left, not top } }) do
		local box = { c = try[1] and a.c or a.c + a.w - w, r = try[2] and a.r or a.r + a.h - h, w = w, h = h }
		if fits(set, box, m, id) then return box end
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

-- Places (id -> place) with interact's middle at x, y pixels, bags near the box bags, all off keep, and how many buttons had no room.
function Grid.Build(m, x, y, keep, bags)
	local set, lost = {}, 0
	local function add(id, want)
		local a = Grid.Nearest(set, want, m, nil, nil, keep)
		if a then set[id] = Grid.Pin(a, m) else lost = lost + 1 end
	end
	add("main", Grid.Around(x, y, MAIN, m))
	if not set.main then return set, lost end

	local main = Grid.Abs(set.main, m)
	local left, top = main.c + MAIN / 2 < m.cols / 2, main.r + MAIN / 2 < m.rows / 2
	local function at(column, row)
		return { c = left and main.c + UNIT * (column + 1) or main.c - UNIT * column, r = top and main.r + UNIT * row or main.r + UNIT * (1 - row), w = UNIT, h = UNIT }
	end
	if bags then add("bags", bags) end
	for _, spec in ipairs(BESIDE) do add(spec[1], at(-2, spec[2])) end
	local n = 0
	for _, spec in ipairs(SPELLS) do
		local a = at(spec[1], spec[2])
		if n < PLACES and fits(set, a, m, nil, keep) and (a.c + UNIT / 2 < m.cols / 2) == left then
			n = n + 1
			set["s" .. n] = Grid.Pin(a, m)
		end
	end
	for i = n + 1, PLACES do add("s" .. i, at(1, 0)) end

	return set, lost
end

-- State ------------------------------------------------------------------------------------------------------------------------
-- ns.char.grid = { v, rev, from, pages, cell, shape, gap, opacity, items = { id = place }, hidden = { id = true },
-- targetOnly = { id = true }, sticky = { id = set } or nil, sets (GridButtons.lua), quick = { [i] = entry } }. rev counts the changes.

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

-- Whether a spell button can change its spell by itself: with a page, or with a stance. Paladin auras count as forms but have no bar.
function Grid.Turns() return Grid.Pages() > 1 or select(2, UnitClass("player")) ~= "PALADIN" and #ns.Buttons.stanceForms() > 0 end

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

-- Whether a control that is not on the grid can show for this character. The editor leaves the others out.
function Grid.Used(element)
	if element == "pet" then return ns.On("petCluster") and PET_CLASS[select(2, UnitClass("player"))] end
	if element == "stance" then return #ns.Buttons.stanceForms() >= 2 end
	if element == "quests" then return ns.On("questBox") end

	return true
end

-- What a new grid stays off, as boxes of cells: what shows on the screen at that moment and is not on the grid.
function Grid.Others(m, k)
	local out = {}
	for _, def in ipairs(ns.Elements()) do
		local l, t, r, b
		if def.gridPlace then
			local side = def.frame:GetWidth()
			l, t = ns.Buttons.placeRect(def.gridPlace, side, side)
			r, b = l + side, t + side
		elseif not Grid.Has(def.id) and Grid.Used(def.id) and def.frame:IsShown() then
			l, t, r, b = ns.Rect(def.id)
		end
		if l then
			local c, w = math.floor((l / k - m.x) / m.cell), math.floor((t / k - m.y) / m.cell)
			out[#out + 1] = { c = c, r = w, w = math.ceil((r / k - m.x) / m.cell) - c, h = math.ceil((b / k - m.y) / m.cell) - w }
		end
	end

	return out
end

-- Where the wheel has bags.
local function bagsBox(m, k)
	local l, t = ns.Buttons.placeRect(ns.Place("bags"), 0, 0)
	return Grid.Around(l / k, t / k, UNIT, m)
end

-- Places for a new grid: interact and bags where the wheel has them, the rest around interact.
function Grid.Arrange(cell)
	local m, k = here(cell)
	local x, y = ns.Link.Center()

	return Grid.Build(m, x / k, y / k, Grid.Others(m, k), bagsBox(m, k))
end

-- A button without room counts as removed: Choose has it.
function Grid.HideLost(grid)
	local function check(id) if not grid.items[id] then grid.items[id], grid.hidden[id] = { "R", "B", 0, 0, UNIT, UNIT }, true end end
	for _, id in pairs(ELEMENTS) do check(id) end
	check("page")
	for i = 1, PLACES do check("s" .. i) end
end

-- A new grid without places.
local function blank() return { v = VERSION, rev = 0, from = "new", pages = 1, cell = CELL, shape = "round", gap = 3, opacity = 100, hidden = {}, targetOnly = {}, sets = {}, quick = {} } end

-- With them, and how many buttons had no room.
function Grid.New()
	local grid, lost = blank(), nil
	grid.items, lost = Grid.Arrange()
	Grid.HideLost(grid)

	return grid, lost
end

-- Saved data can miss any of it (a hand edit); version 2 had no bags, and Dev 223 had the gear on the grid.
function Grid.Fill(grid)
	for name, value in pairs(blank()) do if type(grid[name]) ~= type(value) then grid[name] = value end end
	if type(grid.items) ~= "table" then grid.items = Grid.Arrange(grid.cell) end
	grid.items.menu, grid.hidden.menu = nil, nil
	if grid.items.bags then return end

	local m, k = here(grid.cell)
	local want = bagsBox(m, k)
	grid.items.bags = Grid.Pin(Grid.Nearest(Grid.Reserved(grid), want, m) or want, m)
	if ns.Place("bags").visible == false then grid.hidden.bags = true end
end
ns.Listen("FWT_READY", function() if Grid.Data() then Grid.Fill(Grid.Data()) end end)

function Grid.Square(id)
	local grid = Grid.Data()
	local p = grid.items[id]

	return (p and p[7] or grid.shape) == "square"
end

-- The page button needs a second page. It keeps its place meanwhile.
function Grid.Present(id, grid) return id ~= "page" or grid.pages > 1 end

-- The Action bars switch. Off: of the grid only bags show, nothing of it is changed.
function Grid.Bars() return not not ns.Get("wheel") end

-- Copies of the places in use.
local function reserved(grid)
	local set = {}
	for id, p in pairs(grid.items) do if not grid.hidden[id] and Grid.Present(id, grid) then set[id] = { unpack(p) } end end

	return set
end
Grid.Reserved = reserved

-- What is on the screen now: { m, k, set = { id = place } }: the saved places. One that would be off this screen, or is at this size, is
-- held at the edge; what is saved does not change, so it is back with the size.
local live, liveKey
function Grid.Live()
	local grid = Grid.Data()
	if not grid then return nil end

	local w, h = ns.Screen()
	local _, high = GetPhysicalScreenSize()
	local now = table.concat({ tostring(grid), grid.rev or 0, w, h, high, ns.Dp(1), ns.Cutout(), tostring(Grid.Bars()) }, " ")
	if live and liveKey == now then return live end

	local m, k = here(grid.cell)
	local set = reserved(grid)
	if not Grid.Bars() then set = { bags = set.bags } end
	for _, p in pairs(set) do p[3], p[4] = math.max(0, math.min(p[3], m.cols - p[5])), math.max(0, math.min(p[4], m.rows - p[6])) end
	live, liveKey = { m = m, k = k, set = set }, now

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

	return { shown = true, l = l, t = t, w = w, h = h, d = math.min(w, h) - 2 * padOf(grid, w, h), target = grid.targetOnly[id], square = Grid.Square(id),
		point = (p[2] == "T" and "TOP" or "BOTTOM") .. (p[1] == "L" and "LEFT" or "RIGHT") }
end

-- An element's or item's spot on the grid; nil while the wheel is active, and then everything goes on as without the grid.
function ns.GridSpot(id)
	if not Grid.On() then return nil end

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

-- Over the stances, the pet ring and the HUD, under the gear (Buttons.lua).
local LEVEL = 30

-- Puts one button there: the frame is the drawn size, so all its art fits, and its touch area reaches over the whole place.
-- Anchored to the button's own corner (spot.point) so folding a phone in combat keeps right- and bottom-pinned buttons on screen until
-- AfterCombat runs Grid.Apply.
function Grid.Put(frame, spot, inset, dy)
	local d, cx, cy = spot.d, spot.l + spot.w / 2, spot.t + spot.h / 2
	local x, y = (spot.w - d) / 2, (spot.h - d) / 2
	local W, H = ns.Screen()
	local point = spot.point or "TOPLEFT"
	local ox = point:find("RIGHT") and cx - W or cx
	local oy = point:find("BOTTOM") and H - cy or -cy
	frame.fgOnGrid = frame.fgOnGrid or frame:GetFrameLevel()
	frame:SetFrameLevel(LEVEL)
	frame:SetScale(1)
	frame:SetSize(d, d)
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", UIParent, point, ox, oy)
	frame:SetHitRectInsets(-x, -x, -y, -y)
	ns.Slot.Shape(frame, spot.square)
	ns.Slot.Size(frame, d, inset, dy)

	return -x, -y
end

-- Back to the wheel: what the wheel's own layout does not set again. Nothing for a button that never was on the grid.
function ns.GridLeave(frame, driven)
	if not frame.fgOnGrid then return end

	frame:SetFrameLevel(frame.fgOnGrid)
	frame.fgOnGrid = nil
	ns.Slot.Shape(frame, false)
	frame:SetHitRectInsets(0, 0, 0, 0)
	frame:SetAlpha(1)
	if driven then UnregisterStateDriver(frame, "visibility") end
end
