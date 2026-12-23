local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- The button grid: a second layout next to the spellwheel, chosen per character (ns.char.mode = "grid"; missing = the wheel).
-- A place is { side "L" | "R", edge "T" | "B", column, row, width, height, shape? } in cells from that corner, so it survives
-- another screen shape. No two buttons overlap. The rules below draw nothing.
--
-- ns.Grid was the phone canvas function (TouchCore.lua); calling it still returns that canvas.
local canvas = ns.Grid
local Grid = setmetatable({}, { __call = function() return canvas() end })
ns.Grid = Grid

-- dp. CELL: a cell at 100 %, so that a normal button (UNIT cells each way) is about 46. SMALL: under this a button is small for a finger.
local CELL, SMALL, UNIT, MAX_SPAN, MIN_ROWS = 23.2, 44, 2, 10, 6
-- Screen pixels kept free: top and bottom, and the sides (the round corners).
local EDGE, SIDE = 22, 45
-- Rows of a smaller or larger grid, as a share of the default.
local FEWEST, MOST = 0.75, 1.25
Grid.CELL, Grid.SMALL, Grid.UNIT, Grid.MAX_SPAN = CELL, SMALL, UNIT, MAX_SPAN

local function round(v) return math.floor(v + 0.5) end

-- Rows of whole cells on a screen h pixels high with d pixels per dp.
function Grid.Rows(h, d, cell)
	local room = h - 2 * EDGE
	local rows = math.max(MIN_ROWS, round(room / (cell * d)))
	while cell == CELL and rows > MIN_ROWS and UNIT * math.floor(room / rows) / d < SMALL do rows = rows - 1 end

	return rows
end

-- The fewest and the most rows the Size steps reach, and the rows at 100 %.
function Grid.RowRange(h, d)
	local rows = Grid.Rows(h, d, CELL)

	return math.max(MIN_ROWS, round(rows * FEWEST)), round(rows * MOST), rows
end

-- The cell size (dp) that gives that many rows.
function Grid.CellFor(rows, h, d)
	if rows == Grid.Rows(h, d, CELL) then return CELL end

	return (h - 2 * EDGE) / (rows * d)
end

-- The lattice of whole cells, in screen pixels from the top left. left: the camera cutout.
function Grid.Metrics(spec)
	local w, h, d, left = spec.w, spec.h, spec.d, math.max(SIDE, spec.left or 0)
	local split, rows = spec.split or 1, Grid.Rows(h, d, spec.cell or CELL)
	local big = math.floor((h - 2 * EDGE) / rows)
	local room = w - left - SIDE
	local wide = math.floor(room / big)

	return { w = w, h = h, d = d, split = split, cell = big / split, cols = wide * split, rows = rows * split,
		x = left + (room - wide * big) / 2, y = (h - rows * big) / 2 }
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

-- keep: rectangles of the game's own frames { left, top, right, bottom } in pixels, which a button that has to move stays off.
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

-- The nearest free box to want. It gets smaller only when nothing else fits; nil when not even one cell is free.
function Grid.Nearest(set, want, m, skip, keep)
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
		if best or w <= 1 or h <= 1 then return best end
		w, h = w - 1, h - 1
	end
end

-- After a change of the grid or the screen: whatever is off the screen or on another button moves to the nearest free place,
-- those nearest to interact first. Changes set and returns the ids without any room, which are taken out of it.
function Grid.Settle(set, m, keep)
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
		if not Grid.Inside(a, m) or #Grid.Under(done, a, m) > 0 then
			a = Grid.Nearest(done, a, m, nil, keep)
			set[id] = a and Grid.Pin(a, m, set[id][7]) or nil
			if not a then lost[#lost + 1] = id end
		end
		done[id] = set[id]
	end

	return lost
end

-- Fine cuts every cell in two: k = 2 multiplies all places and sizes, so nothing moves; k = 1/2 goes back (then Settle).
function Grid.Resplit(set, k)
	for _, p in pairs(set) do
		for i = 3, 6 do p[i] = math.max(i > 4 and 1 or 0, round(p[i] * k)) end
	end
end

-- A new button on the tapped cell: a normal one around it, in line with the others when it can; one cell when only that is free.
function Grid.Spot(set, a, m)
	local n = UNIT * m.split
	local best, odd
	for c = a.c - n + 1, a.c do
		for r = a.r - n + 1, a.r do
			local box = { c = c, r = r, w = n, h = n }
			if Grid.Inside(box, m) and #Grid.Under(set, box, m) == 0 then
				local p = Grid.Pin(box, m)
				local off = p[3] % n + p[4] % n
				if not best or off < odd then best, odd = box, off end
			end
		end
	end

	return best or { c = a.c, r = a.r, w = 1, h = 1 }
end

-- The button a dragged one changes places with: the same size, at least half covered.
function Grid.Partner(set, taken, to, m)
	for _, id in ipairs(taken) do
		local b = Grid.Abs(set[id], m)
		local over = (to.w - math.abs(b.c - to.c)) * (to.h - math.abs(b.r - to.r))
		if b.w == to.w and b.h == to.h and 2 * over >= to.w * to.h then return id end
	end
end

-- One step larger (1) or smaller (-1). The stick keeps two more columns than rows, the pet block is three times as wide as high.
function Grid.Grown(id, p, by, split)
	local w, h = p[5] + by, p[6] + by
	if id == "pet" then w = 3 * h end
	local least, most = 1, MAX_SPAN * split
	if id == "stick" then least = 4 * split elseif id == "pet" then least, most = 2, 2 * MAX_SPAN * split end
	if h < least or w > most then return nil end

	return w, h
end

-- The box at the new size, growing from each corner in turn. Without a free one: nil and the box to show as taken.
function Grid.Resized(set, id, w, h, m)
	local p = set[id]
	local a, left, top = Grid.Abs(p, m), p[1] == "L", p[2] == "T"
	local shown
	for _, try in ipairs({ { left, top }, { left, not top }, { not left, top }, { not left, not top } }) do
		local box = { c = try[1] and a.c or a.c + a.w - w, r = try[2] and a.r or a.r + a.h - h, w = w, h = h }
		if Grid.Inside(box, m) then
			if #Grid.Under(set, box, m, id) == 0 then return box end
			shown = shown or box
		end
	end

	return nil, shown
end

-- Layouts, in normal buttons: { id, column, row, size or width, height } from the bottom right corner, then the bottom left one.
local RIGHT = { { "main", 1, 1, 2 }, { "enemy", 0, 3 }, { "friend", 0, 2 }, { "clear", 0, 1 }, { "menu", 0, 0 }, { "bags", 1, 0 }, { "jump", 2, 0 }, { "pet", 3, 5, 6, 2 } }
local LEFT = { { "stick", 0, 0, 4, 3 }, { "alt", 4, 1 }, { "ctrl", 4, 2 }, { "shift", 4, 3 }, { "chat", 4, 0 }, { "mic", 3, 3 } }
-- Column and row of spell buttons 1, 2, ...: the first six right against interact.
local SPELLS = {
	{ 3, 1 }, { 3, 2 }, { 3, 3 }, { 2, 3 }, { 1, 3 }, { 3, 0 }, { 4, 2 }, { 4, 1 }, { 4, 3 }, { 4, 0 }, { 2, 4 }, { 1, 4 },
	{ 3, 4 }, { 4, 4 }, { 5, 3 }, { 5, 2 }, { 5, 1 }, { 5, 0 }, { 5, 4 }, { 6, 4 }, { 6, 3 }, { 6, 2 }, { 6, 1 }, { 6, 0 },
}
Grid.LAYOUTS = {
	Rows = { spells = 24, rest = { { "page", 7, 3 }, { "st1", 7, 2 }, { "st2", 7, 1 }, { "st3", 7, 0 } } },
	Small = { spells = 12, rest = { { "page", 3, 4 }, { "st1", 5, 2 }, { "st2", 5, 1 }, { "st3", 5, 0 } } },
}
Grid.LAYOUT_NAMES = { "Rows", "Small" }
-- Rows needs this many columns.
Grid.ROWS_COLS = 26

-- A layout's places at Normal (split 1), id -> place.
function Grid.Build(name)
	local layout, set = Grid.LAYOUTS[name], {}
	local function add(side, spec)
		local w = spec[4] or 1
		set[spec[1]] = { side, "B", UNIT * spec[2], UNIT * spec[3], UNIT * w, UNIT * (spec[5] or w) }
	end
	for _, spec in ipairs(RIGHT) do add("R", spec) end
	for _, spec in ipairs(LEFT) do add("L", spec) end
	for _, spec in ipairs(layout.rest) do add("R", spec) end
	for i = 1, layout.spells do add("R", { "s" .. i, SPELLS[i][1], SPELLS[i][2] }) end

	return set
end

-- State ------------------------------------------------------------------------------------------------------------------------
-- ns.char.grid = { v, rev, from, layout, cell, split, shape, gap, opacity, items = { id = place }, hidden = { id = true },
-- targetOnly = { id = true }, sets (as wheelSets), quick = { [i] = entry }, buttons }. rev counts the changes.

function Grid.Data() return ns.char and type(ns.char.grid) == "table" and ns.char.grid or nil end
function Grid.On() return Grid.Data() ~= nil and ns.char.mode == "grid" end

function Grid.Changed()
	local grid = Grid.Data()
	grid.rev = (grid.rev or 0) + 1
	ns.Dirty(true)
end

-- Spell buttons per page, and the pages: 48 spells in all.
function Grid.PerPage() return Grid.LAYOUTS[(Grid.Data() or {}).layout or "Rows"].spells end
function Grid.Pages() return 48 / Grid.PerPage() end
