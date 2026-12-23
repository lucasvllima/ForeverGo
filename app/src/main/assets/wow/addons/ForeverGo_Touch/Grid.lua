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

-- Whether a box of cells stays off the rectangles in keep (see occupied).
function Grid.Clear(a, m, keep)
	local l, t, w, h = Grid.Pixels(a, m)
	for _, k in ipairs(keep or {}) do if l < k[3] and k[1] < l + w and t < k[4] and k[2] < t + h then return false end end

	return true
end

-- The box at the new size, growing from each corner in turn, off keep if given. Without a free one: nil and the box to show as taken.
function Grid.Resized(set, id, w, h, m, keep)
	local p = set[id]
	local a, left, top = Grid.Abs(p, m), p[1] == "L", p[2] == "T"
	local shown
	for _, try in ipairs({ { left, top }, { left, not top }, { not left, top }, { not left, not top } }) do
		local box = { c = try[1] and a.c or a.c + a.w - w, r = try[2] and a.r or a.r + a.h - h, w = w, h = h }
		if Grid.Inside(box, m) then
			if #Grid.Under(set, box, m, id) == 0 and Grid.Clear(box, m, keep) then return box end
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

-- The screen in pixels, and UIParent units per pixel. Without the app's screen size a pixel is a unit.
local function screen()
	local info = type(ns.app.screen) == "table" and ns.app.screen or {}
	local w, h = ns.Screen()
	local px = tonumber(info.h) or 0
	local k = px > 0 and h / px or 1

	return { w = w / k, h = h / k, d = ns.Dp(1) / k, left = ns.Cutout() / k }, k
end
Grid.Screen = screen

-- Settings of a new grid.
function Grid.New()
	local spec = screen()
	local layout = Grid.Metrics(spec).cols < Grid.ROWS_COLS and "Small" or "Rows"

	return { v = 1, rev = 0, from = "new", layout = layout, cell = CELL, split = 1, shape = "round", gap = 3, opacity = 100, items = Grid.Build(layout),
		hidden = {}, targetOnly = {}, sets = {}, quick = {}, buttons = {} }
end

-- The app's controls, and the key it sends each one as (Buttons.keyFrames).
local APP_ITEMS = { "stick", "jump", "chat", "shift", "ctrl", "alt", "mic" }
local APP_KEY = { stick = "STICK", jump = "JUMP", chat = "CHAT", shift = "LATCH", ctrl = "LATCH", alt = "LATCH", mic = "MIC" }
Grid.APP_ITEMS, Grid.APP_KEY = APP_ITEMS, APP_KEY

-- Saved data can miss any of it (another version, a hand edit).
local function fill()
	local grid = Grid.Data()
	if not grid then return end

	if not Grid.LAYOUTS[grid.layout] then grid.layout, grid.items = "Rows", nil end
	for name, value in pairs(Grid.New()) do
		if type(grid[name]) ~= type(value) then grid[name] = name == "items" and Grid.Build(grid.layout) or value end
	end
	for id in pairs(APP_KEY) do grid.items[id] = grid.items[id] or Grid.Build(grid.layout)[id] end
end
Grid.Fill = fill
ns.Listen("FWT_READY", fill)

-- Item ids are the short names of the layouts; the HUD's elements have their own.
local ELEMENTS = {
	wheel = "main", ["target:enemy"] = "enemy", ["target:friend"] = "friend", ["target:clear"] = "clear", menu = "menu", bags = "bags", pet = "pet",
	["key:JUMP"] = "jump", ["key:STICK"] = "stick", ["key:CHAT"] = "chat", ["key:MIC"] = "mic",
}
Grid.ELEMENTS = ELEMENTS
-- The app's controls know nothing of targets, and gear is the way into the menu.
function Grid.CanTarget(id) return not APP_KEY[id] and id ~= "menu" and id ~= "pet" end

function Grid.Square(id)
	local grid = Grid.Data()
	local p = grid.items[id]

	return (p and p[7] or grid.shape) == "square"
end

local function keys()
	local out = {}
	for _, key in ipairs(ns.Buttons.keyFrames) do out[key.key] = true end

	return out
end

local function forms()
	local n = #ns.Buttons.stanceForms()

	return n >= 2 and n or 0
end

local PET_CLASS = { HUNTER = true, WARLOCK = true }

-- Whether this character has the button at all. "loose": it can still show (a pet for a class without one), but reserves no place.
local function present(id, have, n)
	if APP_KEY[id] then return have[APP_KEY[id]] end
	if id == "page" then return Grid.Pages() > 1 end
	if id == "pet" then return PET_CLASS[select(2, UnitClass("player"))] or "loose" end
	local kind, i = id:match("^(%a+)(%d+)$")
	if kind == "s" then return tonumber(i) <= Grid.PerPage() end
	if kind == "st" then return tonumber(i) <= n end

	return true
end

-- The player frame and the minimap, in pixels.
local function keepOff(k)
	local ok, rects = pcall(function() return ns.HudRects and ns.HudRects() end)
	local out = {}
	for _, name in ipairs({ "player", "minimap" }) do
		local r = ok and rects and rects[name]
		if r and r.l then out[#out + 1] = { r.l / k, r.t / k, r.r / k, r.b / k } end
	end

	return out
end
Grid.KeepOff = keepOff

-- Copies of the places this character uses now, and those that can show but reserve nothing.
local function split(grid)
	local have, n, set, loose = keys(), forms(), {}, {}
	for id, p in pairs(grid.items) do
		local is = not grid.hidden[id] and present(id, have, n)
		if is == "loose" then loose[id] = p elseif is then set[id] = { unpack(p) } end
	end

	return set, loose
end
Grid.Reserved = split

-- What is on the screen now: { m, k, set = { id = place } }. Worked out from the saved places without changing them, so another
-- screen and back gives the first arrangement again.
local live, liveKey, busy
local function key(grid, n)
	local w, h = ns.Screen()

	return table.concat({ tostring(grid), grid.rev or 0, w, h, ns.Dp(1), ns.Cutout(), n, #ns.Buttons.keyFrames }, " ")
end

function Grid.Live()
	local grid = Grid.Data()
	if not grid then return nil end

	local n = forms()
	local now = key(grid, n)
	if live and liveKey == now then return live end

	local spec, k = screen()
	spec.cell, spec.split = grid.cell, grid.split
	local m = Grid.Metrics(spec)
	-- More stances than the layout has places for: beside the last one.
	for i = 1, n do
		grid.items["st" .. i] = grid.items["st" .. i] or { "R", "B", 7 * UNIT * grid.split, 0, UNIT * grid.split, UNIT * grid.split }
	end
	local set, loose = split(grid)
	-- The HUD's places ask for the grid's (GridSpot, GridBetween); the two that are needed here do not depend on them.
	busy = true
	local keep = keepOff(k)
	busy = false
	local lost = Grid.Settle(set, m, keep)
	live, liveKey = { m = m, k = k, set = set, loose = loose, lost = lost }, now

	return live
end

-- The nearest free box of a normal button's size around cell a, or beside interact. nil when that size has no room.
function Grid.Free(a)
	local now = Grid.Live()
	local n, main = UNIT * now.m.split, now.set.main and Grid.Abs(now.set.main, now.m)
	local x, y = a and a.c + 0.5 or main and main.c + main.w / 2 or now.m.cols, a and a.r + 0.5 or main and main.r + main.h / 2 or now.m.rows
	local box = Grid.Nearest(now.set, { c = x - n / 2, r = y - n / 2, w = n, h = n }, now.m, nil, Grid.KeepOff(now.k))

	return box and box.w == n and box or nil
end

-- The cell at a point, and a normal button's side (UIParent units).
function Grid.CellAt(x, y)
	local m, k = Grid.Live().m, Grid.Live().k
	return { c = math.floor((x / k - m.x) / m.cell), r = math.floor((y / k - m.y) / m.cell), w = 1, h = 1 }
end

function Grid.NormalSize() return UNIT * Grid.Live().m.split * Grid.Live().m.cell * Grid.Live().k end

-- Whether this character can have the button now.
function Grid.Present(id) return present(id, keys(), forms()) and true or false end

-- dp drawn less on every side for the gap; the touch area stays the whole place.
local function padOf(grid, w, h) return math.min(ns.Dp(grid.gap or 0) / 2, math.min(w, h) * 0.2) end

-- Where a button is: { l, t, w, h } its touch place and d its drawn size (UIParent units), shown, target (only with a target), square.
function Grid.At(id)
	local grid, now = Grid.Data(), Grid.Live()
	local p = now.set[id] or now.loose[id]
	if not p then return { shown = false, l = 0, t = 0, w = 1, h = 1, d = 1 } end

	local l, t, w, h = Grid.Pixels(Grid.Abs(p, now.m), now.m)
	local k = now.k
	l, t, w, h = l * k, t * k, w * k, h * k

	return { shown = true, l = l, t = t, w = w, h = h, d = math.min(w, h) - 2 * padOf(grid, w, h), target = Grid.CanTarget(id) and grid.targetOnly[id], square = Grid.Square(id) }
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
-- windows, chat and the menu strip keep clear of it. On the grid only what stands in the right half, below the top quarter.
function Grid.BlockRect()
	if not Grid.On() then return ns.Rect("wheel") end

	local now, L, T, R, B = Grid.Live(), nil, nil, nil, nil
	local m, k = now.m, now.k
	for _, p in pairs(now.set) do
		local a = Grid.Abs(p, m)
		if a.c + a.w / 2 >= m.cols / 2 and a.r + a.h / 2 >= m.rows / 4 then
			local l, t, w, h = Grid.Pixels(a, m)
			L, T, R, B = math.min(L or l, l), math.min(T or t, t), math.max(R or 0, l + w), math.max(B or 0, t + h)
		end
	end
	if L then return L * k, T * k, R * k, B * k end
end

-- The same for TouchCore, Windows and Hud: nothing on the wheel, and without a block the bottom right corner.
function ns.GridArea()
	if not Grid.On() then return nil end

	local l, t, r, b = Grid.BlockRect()
	if l then return l, t, r, b end
	local w, h = ns.Screen()
	return w, h, w, h
end

-- The widest free strip between the buttons at that height (UIParent units): its left and right edge. nil on the wheel.
function ns.GridBetween(top, bottom)
	if busy or not Grid.On() then return nil end

	local now, screenW = Grid.Live(), (ns.Screen())
	local taken, free, left, right = { { screenW, screenW } }, ns.Cutout(), 0, 0
	for _, p in pairs(now.set) do
		local l, t, w, h = Grid.Pixels(Grid.Abs(p, now.m), now.m)
		if t * now.k < bottom and (t + h) * now.k > top then taken[#taken + 1] = { l * now.k, (l + w) * now.k } end
	end
	table.sort(taken, function(a, b) return a[1] < b[1] end)
	for _, s in ipairs(taken) do
		if s[1] - free > right - left then left, right = free, s[1] end
		free = math.max(free, s[2])
	end

	return left, right
end

-- Shift, Ctrl and Alt while a window is open: in a column at the left edge, where the wheel has them (id -> left, top, side in
-- UIParent units). Windows start to its right.
local MODIFIERS = { "shift", "ctrl", "alt" }
local function latchColumn()
	local l, t, w, h = ns.Buttons.latchBox()
	local out = {}
	for i, id in ipairs(l and MODIFIERS or {}) do
		if Grid.Live().set[id] then out[id] = { l, t + (i - 1) * (h - w) / 2, w } end
	end

	return out
end

-- Left and right edge of that column; nil without one.
function ns.GridLatch()
	local _, at = next(latchColumn())
	if at then return at[1], at[1] + at[3] end
end

-- For the app: its controls' places, one table with and one without an open window. Made when a grid is applied, out of combat, and
-- never while the editor is open. A window can open in combat too: only the app's own drawing moves then. The app asks ten times a
-- second, so the same table comes back until something changes.
local published, stamp = nil, 0
local sheet, covered = false, false
ns.Listen("FWT_SHEET", function(open) sheet = not not open end)

local function windowOpen()
	local book, hub = ns.Book, ns.Hub

	return sheet or book and book.IsOpen and book.IsOpen() or hub and hub.IsOpen and hub.IsOpen() or false
end

local function editorOpen() return ns.EditMode and ns.EditMode.IsOpen() end

-- Every control the app has; one the player removed, or that has no room, is hidden.
local function appItems(column)
	local grid, now, have, items = Grid.Data(), Grid.Live(), keys(), {}
	local m, W, H = now.m, ns.Screen()
	for _, id in ipairs(APP_ITEMS) do
		local p, at = now.set[id], column[id]
		local l, t, w, h = Grid.Pixels(Grid.Abs(p or grid.items[id], m), m)
		local item = { id = id, x = l / m.w, y = t / m.h, w = w / m.w, h = h / m.h, square = Grid.Square(id) or nil, hidden = not p or nil }
		if at then item.x, item.y, item.w, item.h = at[1] / W, at[2] / H, at[3] / W, at[3] / H end
		if have[APP_KEY[id]] then items[#items + 1] = item end
	end

	return items
end

local function stamped(open)
	covered, stamp = open, stamp + 1
	published[open].stamp = stamp
end

function Grid.Publish()
	if editorOpen() then return end
	if not Grid.On() then
		published = nil
		return
	end

	local gap, opacity = Grid.Data().gap, Grid.Data().opacity
	published = { [false] = { gap = gap, opacity = opacity, items = appItems({}) }, [true] = { gap = gap, opacity = opacity, items = appItems(latchColumn()) } }
	stamped(windowOpen())
end

function Grid.AppPlaces()
	if not published then return nil end

	local open = windowOpen()
	if open ~= covered and not editorOpen() then stamped(open) end

	return published[covered]
end
