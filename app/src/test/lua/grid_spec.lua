-- Run from the repo root: lua app/src/test/lua/grid_spec.lua
-- The button grid's rules (Grid.lua) without any frame: cells on eight screens, no overlap, nothing off screen, Fine and back.
dofile("app/src/test/lua/guard.lua")
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

ForeverGoUI = { app = {}, Grid = function() return { w = 1664 } end, Listen = function() end }
assert(loadfile(TOUCH .. "Grid.lua"))()
local G = ForeverGoUI.Grid
assert(G().w == 1664, "calling ns.Grid still gives the phone canvas")

local function clean(set, m, what)
	local ids = {}
	for id, p in pairs(set) do
		assert(G.Inside(G.Abs(p, m), m), what .. ": " .. id .. " is off the screen")
		ids[#ids + 1] = id
	end
	for i, a in ipairs(ids) do
		for j = i + 1, #ids do assert(not G.Hits(G.Abs(set[a], m), G.Abs(set[ids[j]], m)), what .. ": " .. a .. " on " .. ids[j]) end
	end
end

local function text(set)
	local out = {}
	for id, p in pairs(set) do out[#out + 1] = id .. "=" .. table.concat(p, ",") end
	table.sort(out)
	return table.concat(out, ";")
end

local SCREENS = {
	{ "this phone", 3120, 1440, 3.75 }, { "16:9 phone", 1920, 1080, 2.625 }, { "20:9 phone", 2400, 1080, 2.625 }, { "small 16:9", 1280, 720, 2 },
	{ "fold", 2184, 1968, 2.625 }, { "tablet 16:10", 2560, 1600, 2 }, { "tablet 4:3", 2048, 1536, 2 }, { "handheld", 1920, 1080, 2.75 },
}
for _, s in ipairs(SCREENS) do
	local m = G.Metrics({ w = s[2], h = s[3], d = s[4] })
	assert(m.x >= 0 and m.y >= 0 and m.x + m.cols * m.cell <= m.w and m.y + m.rows * m.cell <= m.h, s[1] .. ": whole cells on the screen")
	assert(G.UNIT * m.cell / m.d >= G.SMALL and G.UNIT * m.cell / m.d < 50, s[1] .. ": a normal button suits a finger")
	assert(m.cols >= G.ROWS_COLS, s[1] .. ": room for Rows")
	for _, name in ipairs(G.LAYOUT_NAMES) do
		local set = G.Build(name)
		local before = text(set)
		assert(#G.Settle(set, m) == 0 and text(set) == before, s[1] .. " " .. name .. " fits as it is")
		clean(set, m, s[1] .. " " .. name)
	end
end

local W, H, D = 3120, 1440, 3.75
local function phone(rows, split, left) return G.Metrics({ w = W, h = H, d = D, split = split, left = left, cell = G.CellFor(rows, H, D) }) end
local least, most, normal = G.RowRange(H, D)
assert(least == 12 and most == 20 and normal == 16, "nine sizes on this phone")
local m = phone(16, 1)
assert(m.cols == 34 and m.rows == 16 and m.cell == 87, "34 x 16 cells")
assert(phone(16, 1, 139).x >= 139, "clear of the camera cutout on the left")

-- Every size, Normal and Fine: no overlap, none lost, and Fine and back gives the same places.
for rows = least, most do
	for _, name in ipairs(G.LAYOUT_NAMES) do
		local set, one, two = G.Build(name), phone(rows, 1), phone(rows, 2)
		assert(one.rows == rows, "the stored cell size gives the rows back")
		assert(#G.Settle(set, one) == 0)
		clean(set, one, name .. " rows " .. rows)
		local before = text(set)
		G.Resplit(set, 2)
		assert(#G.Settle(set, two) == 0)
		clean(set, two, name .. " fine rows " .. rows)
		G.Resplit(set, 0.5)
		assert(text(set) == before, "Fine and back, " .. rows)
	end
end

-- Pin and Abs are inverse, on every cell.
for c = 0, m.cols - 2 do
	for r = 0, m.rows - 2 do
		local a = G.Abs(G.Pin({ c = c, r = r, w = 2, h = 2 }, m), m)
		assert(a.c == c and a.r == r)
	end
end

-- A new button covers the tapped cell and nothing else; one cell when only that is free.
local rowsSet = G.Build("Rows")
for c = 0, m.cols - 1 do
	for r = 0, m.rows - 1 do
		local cell = { c = c, r = r, w = 1, h = 1 }
		if #G.Under(rowsSet, cell, m) == 0 then
			local spot = G.Spot(rowsSet, cell, m)
			assert(G.Inside(spot, m) and #G.Under(rowsSet, spot, m) == 0 and G.Hits(spot, cell), "spot " .. c .. "," .. r)
		end
	end
end
local tight = { a = { "L", "B", 0, 0, 2, 2 }, b = { "L", "B", 0, 3, 2, 2 }, c = { "L", "B", 3, 0, 2, 5 }, d = { "L", "B", 0, 2, 2, 1 } }
local hole = G.Spot(tight, { c = 2, r = m.rows - 1, w = 1, h = 1 }, m)
assert(hole.w == 1 and hole.h == 1, "a single free cell takes a one-cell button")

-- Swap: same size and at least half covered.
local two = { a = { "L", "B", 0, 0, 2, 2 }, b = { "L", "B", 4, 0, 2, 2 }, big = { "L", "B", 8, 0, 3, 3 } }
local function over(c, w) local to = { c = c, r = m.rows - (w or 2), w = w or 2, h = w or 2 } return G.Partner(two, G.Under(two, to, m, "a"), to, m) end
assert(over(4) == "b" and over(5) == "b" and over(3) == "b", "half covered swaps")
assert(over(6) == nil and over(8) == nil, "free cells, or another size, do not")

-- Growing goes to the free side; with none free it names the box that is taken.
assert(select(2, G.Grown("main", { "R", "B", 0, 0, 10, 10 }, 1, 1)) == nil and G.Grown("s1", { "R", "B", 0, 0, 1, 1 }, -1, 1) == nil, "1 to 10 cells")
local w, h = G.Grown("pet", { "R", "B", 0, 0, 12, 4 }, 1, 1)
assert(w == 15 and h == 5, "the pet block keeps its shape")
assert(G.Grown("stick", { "L", "B", 0, 0, 6, 4 }, -1, 1) == nil, "the stick stays usable")
local box = G.Resized(two, "b", 3, 3, m)
assert(box and #G.Under(two, box, m, "b") == 0, "b grows")
local walled = { a = { "L", "B", 2, 2, 2, 2 }, b = { "L", "B", 0, 0, 2, 9 }, c = { "L", "B", 4, 0, 2, 9 } }
local none, shown = G.Resized(walled, "a", 3, 3, m)
assert(none == nil and shown, "no side free")

-- A moved button stays off the game's frames; a full grid gives nil.
local far = G.Nearest({}, { c = 0, r = 0, w = 2, h = 2 }, m, nil, { { 0, 0, 600, 300 } })
local x, y = G.Pixels(far, m)
assert(x >= 600 or y >= 300, "clear of the player frame")
assert(G.Nearest({ all = { "L", "T", 0, 0, m.cols, m.rows } }, { c = 0, r = 0, w = 2, h = 2 }, m) == nil)
local crowded = { main = { "L", "T", 0, 0, m.cols, m.rows }, s1 = { "R", "B", 0, 0, 2, 2 } }
local lost = G.Settle(crowded, m)
assert(#lost == 1 and lost[1] == "s1" and crowded.s1 == nil, "a button without room is named")

-- Random editing: 200 runs of moves, swaps, sizes, Fine and grid sizes. Never an overlap, never off the screen.
local seed = 7
local function random(n) seed = (seed * 1103515245 + 12345) % 2147483648 return math.floor(seed / 65536) % n end
for run = 1, 200 do
	local split, rows, set = 1, 16, G.Build(run % 2 == 0 and "Rows" or "Small")
	local now = phone(rows, split)
	for _ = 1, 25 do
		local ids = {}
		for id in pairs(set) do ids[#ids + 1] = id end
		table.sort(ids)
		local id, op = ids[random(#ids) + 1], random(6)
		local a = G.Abs(set[id], now)
		if op == 0 and a.w <= now.cols and a.h <= now.rows then
			local to = { c = random(now.cols - a.w + 1), r = random(now.rows - a.h + 1), w = a.w, h = a.h }
			local taken = G.Under(set, to, now, id)
			local other = G.Partner(set, taken, to, now)
			if #taken == 0 then set[id] = G.Pin(to, now) elseif other then set[id], set[other] = set[other], set[id] end
		elseif op == 1 or op == 5 then
			local nw, nh = G.Grown(id, set[id], op == 1 and 1 or -1, split)
			local place = nw and G.Resized(set, id, nw, nh, now)
			if place then set[id] = G.Pin(place, now) end
		elseif op == 2 then
			local n = random(2) + 1
			G.Resplit(set, n / split)
			split, now = n, phone(rows, n)
			G.Settle(set, now)
		elseif op == 3 then
			rows = least + random(most - least + 1)
			now = phone(rows, split)
			G.Settle(set, now)
		end
		clean(set, now, "random " .. run)
	end
end

io.write("grid_spec ok\n")
