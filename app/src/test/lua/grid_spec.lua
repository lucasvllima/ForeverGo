-- Run from the repo root: lua app/src/test/lua/grid_spec.lua
-- The button grid's rules (Grid.lua) without any frame: whole pixels on every screen, no overlap, nothing off screen; only a new grid keeps off other things.
dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

ForeverGoUI = { app = {}, Grid = function() return { w = 1664 } end, Listen = function() end }
assert(loadfile(TOUCH .. "Grid.lua"))()
local G = ForeverGoUI.Grid
assert(G().w == 1664, "calling ns.Grid still gives the phone canvas")

local function clean(set, m, what, keep)
	local ids = {}
	for id, p in pairs(set) do
		assert(G.Inside(G.Abs(p, m), m), what .. ": " .. id .. " is off the screen")
		assert(G.Fits({}, G.Abs(p, m), m, nil, keep), what .. ": " .. id .. " is on something else")
		ids[#ids + 1] = id
	end
	for i, a in ipairs(ids) do
		for j = i + 1, #ids do assert(not G.Hits(G.Abs(set[a], m), G.Abs(set[ids[j]], m)), what .. ": " .. a .. " on " .. ids[j]) end
	end
	return #ids
end
local function text(set)
	local out = {}
	for id, p in pairs(set) do out[#out + 1] = id .. "=" .. table.concat(p, ",") end
	table.sort(out)
	return table.concat(out, ";")
end

-- The wheel's middle, Jump and the gear below it, and where the wheel has bags, on a screen in pixels.
local function default(w, h, d)
	local m = G.Metrics({ w = w, h = h, d = d })
	local function box(x, y, size)
		local c, r = math.floor((w - (x + size) * d - m.x) / m.cell), math.floor((h - (y + size) * d - m.y) / m.cell)
		return { c = c, r = r, w = math.ceil((w - x * d - m.x) / m.cell) - c, h = math.ceil((h - y * d - m.y) / m.cell) - r }
	end
	local function want(x, y) return { c = math.floor((w - (x + 16) * d - m.x) / m.cell - 1), r = math.floor((h - (y + 16) * d - m.y) / m.cell - 1), w = 3, h = 3 } end
	return w - 91 * d, h - 105 * d, { box(168.5, 22, 42), box(16, 10, 32) }, want(66, 12)
end
local SCREENS = {
	{ "this phone", 3120, 1440, 3.75 }, { "at 85 %", 2652, 1224, 3.1875 }, { "at 90 %", 2808, 1296, 3.375 }, { "16:9 phone", 1920, 1080, 2.625 }, { "20:9 phone", 2400, 1080, 2.625 },
	{ "small 16:9", 1280, 720, 2 }, { "fold", 2184, 1968, 2.625 }, { "tablet 16:10", 2560, 1600, 2 }, { "tablet 4:3", 2048, 1536, 2 }, { "handheld", 1920, 1080, 2.75 },
}
for _, s in ipairs(SCREENS) do
	local name, w, h, d = s[1], s[2], s[3], s[4]
	for size = 75, 125, 5 do
		local m = G.Metrics({ w = w, h = h, d = d, cell = G.CELL * size / 100 })
		for _, key in ipairs({ "x", "y", "cell", "cols", "rows" }) do assert(m[key] % 1 == 0, name .. ": whole " .. key) end
		assert(m.x >= 0 and m.y >= 0 and m.x + m.cols * m.cell <= m.w and m.y + m.rows * m.cell <= m.h, name .. ": whole cells on the screen")
	end
	local m = G.Metrics({ w = w, h = h, d = d })
	local normal = G.UNIT * m.cell / d
	assert(normal > 32 and normal < 37, name .. ": about the wheel's button size, " .. normal)
	local x, y, keep, corner = default(w, h, d)
	local set, lost = G.Build(m, x, y, keep, corner)
	assert(lost == 0 and clean(set, m, name, keep) == 24 + 6, name .. ": all there")
	for id, p in pairs(set) do
		local a = G.Abs(p, m)
		assert(a.w == (id == "main" and G.MAIN or G.UNIT) and a.w == a.h, name .. ": size of " .. id)
		assert(a.c >= m.cols / 2, name .. ": nothing on the left half")
	end
	-- Interact is where the wheel has it, less than a cell away; bags are near theirs.
	local l, t, bw, bh = G.Pixels(G.Abs(set.main, m), m)
	assert(math.abs(l + bw / 2 - x) <= m.cell / 2 and math.abs(t + bh / 2 - y) <= m.cell / 2, name .. ": interact")
	local bags = G.Abs(set.bags, m)
	assert(math.abs(bags.c - corner.c) <= G.UNIT and math.abs(bags.r - corner.r) <= G.UNIT, name .. ": bags near their place on the wheel")
end

local m = G.Metrics({ w = 3120, h = 1440, d = 3.75 })
assert(m.cell == 44 and m.cols == 68 and m.rows == 31, "this phone")
assert(G.Metrics({ w = 3120, h = 1440, d = 3.75, left = 139 }).x >= 139, "clear of the camera cutout on the left")
local X, Y, KEEP, CORNER = default(3120, 1440, 3.75)

-- Straight rows: spells in line with interact; a wheel on the left half or near the top turns the layout round.
local rows = G.Build(m, X, Y, KEEP, CORNER)
local main = G.Abs(rows.main, m)
for i = 1, 24 do
	local a = G.Abs(rows["s" .. i], m)
	assert((a.c - main.c) % G.UNIT == 0 and (a.r - main.r) % G.UNIT == 0 and a.c < main.c + main.w and a.r < main.r + main.h, "spell " .. i .. " in a row")
end
for _, id in ipairs({ "enemy", "friend", "clear" }) do assert(G.Abs(rows[id], m).c == main.c + main.w, id .. " beside interact") end
local turned = G.Build(m, 3120 - X, 1440 - Y, {})
clean(turned, m, "turned")
main = G.Abs(turned.main, m)
for i = 1, 24 do local a = G.Abs(turned["s" .. i], m) assert(a.c >= main.c and a.r >= main.r and a.c + a.w <= m.cols / 2 + G.UNIT, "to the right of it and below") end

-- Taken places: others stand in, in line, and none is lost.
local wall = { KEEP[1], KEEP[2], { c = 32, r = 21, w = 18, h = 7 } }
local around, gone = G.Build(m, X, Y, wall)
assert(gone == 0 and clean(around, m, "around", wall) == 29)
wall = { { c = 0, r = 0, w = 68, h = 25 }, { c = 0, r = 25, w = 50, h = 6 } }
local full, none = G.Build(m, X, Y, wall)
assert(none > 0 and clean(full, m, "full", wall) == 29 - none, "without room they are counted")

-- Pin and Abs are inverse, on every cell.
for c = 0, m.cols - 2 do
	for r = 0, m.rows - 2 do
		local a = G.Abs(G.Pin({ c = c, r = r, w = 2, h = 2 }, m), m)
		assert(a.c == c and a.r == r)
	end
end

-- The nearest free place: the size asked for, never further than it may be, never on another button.
for c = 0, m.cols - 1 do
	for r = 0, m.rows - 1 do
		local want = { c = c - 1, r = r - 1, w = G.UNIT, h = G.UNIT }
		local a = G.Nearest(rows, want, m, nil, G.REACH)
		if a then assert(G.Fits(rows, a, m) and a.w == G.UNIT and math.abs(a.c - want.c) <= 2 and math.abs(a.r - want.r) <= 2, "nearest " .. c .. "," .. r) end
		if G.Fits(rows, want, m) then assert(a.c == want.c and a.r == want.r, "free as it is") end
	end
end
assert(G.REACH == 2)

-- Swap: same size and at least half covered.
local two = { a = { "L", "B", 0, 0, 3, 3 }, b = { "L", "B", 6, 0, 3, 3 }, big = { "L", "B", 12, 0, 6, 6 } }
local function over(c) local to = { c = c, r = m.rows - 3, w = 3, h = 3 } return G.Partner(two, G.Under(two, to, m, "a"), to, m) end
assert(over(6) == "b" and over(7) == "b" and over(5) == "b", "half covered swaps")
assert(over(8) == nil and over(12) == nil, "less, or another size, does not")

-- Growing goes to the free side; with none free it names the box that is taken.
assert(not G.Grown({ "R", "B", 0, 0, 20, 20 }, 1) and not G.Grown({ "R", "B", 0, 0, 2, 2 }, -1) and G.Grown({ "R", "B", 0, 0, 3, 3 }, 1) == 4, "2 to 20 cells")
local box = G.Resized(two, "b", 4, 4, m)
assert(box and #G.Under(two, box, m, "b") == 0, "b grows")
two.c, two.d = { "L", "B", 3, 0, 3, 3 }, { "L", "B", 9, 0, 3, 3 }
local no, shown = G.Resized(two, "b", 4, 4, m)
assert(no == nil and shown, "no side free")

-- A full grid gives nil.
assert(G.Nearest({ all = { "L", "T", 0, 0, m.cols, m.rows } }, { c = 0, r = 0, w = 2, h = 2 }, m) == nil)

-- Random editing: 200 runs of moves, swaps and sizes. Never an overlap, never off the screen.
local seed = 7
local function random(n) seed = (seed * 1103515245 + 12345) % 2147483648 return math.floor(seed / 65536) % n end
for run = 1, 200 do
	local set, now = G.Build(m, X, Y, KEEP, run % 2 == 0 and CORNER or nil), m
	for _ = 1, 25 do
		local ids = {}
		for id in pairs(set) do ids[#ids + 1] = id end
		table.sort(ids)
		local id, op = ids[random(#ids) + 1], random(8)
		local a = G.Abs(set[id], now)
		if op < 4 then
			local to = { c = random(now.cols - a.w + 1), r = random(now.rows - a.h + 1), w = a.w, h = a.h }
			local taken = G.Under(set, to, now, id)
			local other = G.Partner(set, taken, to, now)
			if #taken == 0 then set[id] = G.Pin(to, now) elseif other then set[id], set[other] = set[other], set[id] end
		else
			local nw, nh = G.Grown(set[id], op == 6 and -1 or 1)
			local place = nw and G.Resized(set, id, nw, nh, now)
			if place then set[id] = G.Pin(place, now) end
		end
		clean(set, now, "random " .. run)
	end
end

io.write("grid_spec ok\n")
