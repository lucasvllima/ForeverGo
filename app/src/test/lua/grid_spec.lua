-- Run from the repo root: lua app/src/test/lua/grid_spec.lua
-- The button grid's rules (Grid.lua) without any frame: whole pixels on every screen, no overlap, nothing off screen or on what stays put.
dofile("app/src/test/lua/guard.lua")
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

ForeverGoUI = { app = {}, Grid = function() return { w = 1664 } end, Listen = function() end }
assert(loadfile(TOUCH .. "Grid.lua"))()
local G = ForeverGoUI.Grid
assert(G().w == 1664, "calling ns.Grid still gives the phone canvas")

local function clean(set, m, what, keep)
	local ids = {}
	for id, p in pairs(set) do
		assert(G.Inside(G.Abs(p, m), m), what .. ": " .. id .. " is off the screen")
		assert(G.Clear(G.Abs(p, m), m, keep), what .. ": " .. id .. " is on something else")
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

-- The wheel's middle, Jump below it, and where the wheel has the gear and bags, on a screen in pixels.
local function default(w, h, d)
	local function box(x, y, size) return { w - (x + size) * d, h - (y + size) * d, w - x * d, h - y * d } end
	local m = G.Metrics({ w = w, h = h, d = d })
	local function want(id, x, y) return { id, { c = math.floor((w - (x + 16) * d - m.x) / m.cell - 1), r = math.floor((h - (y + 16) * d - m.y) / m.cell - 1), w = 3, h = 3 } } end
	return w - 91 * d, h - 105 * d, { box(168.5, 22, 42) }, { want("menu", 16, 10), want("bags", 66, 12) }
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
	assert(normal >= G.SMALL and normal < 37, name .. ": about the wheel's button size, " .. normal)
	local x, y, keep, corner = default(w, h, d)
	local set, lost = G.Build(m, x, y, keep, corner)
	assert(lost == 0 and clean(set, m, name, keep) == 24 + 7, name .. ": all there")
	local before = text(set)
	assert(#G.Settle(set, m, keep, true) == 0 and text(set) == before, name .. " fits as it is")
	for id, p in pairs(set) do
		local a = G.Abs(p, m)
		assert(a.w == (id == "main" and G.MAIN or G.UNIT) and a.w == a.h, name .. ": size of " .. id)
		assert(a.c >= m.cols / 2, name .. ": nothing on the left half")
	end
	-- Interact is where the wheel has it, less than a cell away; gear and bags are near theirs.
	local l, t, bw, bh = G.Pixels(G.Abs(set.main, m), m)
	assert(math.abs(l + bw / 2 - x) <= m.cell / 2 and math.abs(t + bh / 2 - y) <= m.cell / 2, name .. ": interact")
	for _, spec in ipairs(corner) do
		local a = G.Abs(set[spec[1]], m)
		assert(math.abs(a.c - spec[2].c) <= G.UNIT and math.abs(a.r - spec[2].r) <= G.UNIT, name .. ": " .. spec[1] .. " near its place on the wheel")
	end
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
local wall = { KEEP[1], { 1500, 1000, 2300, 1300 } }
local around, gone = G.Build(m, X, Y, wall)
assert(gone == 0 and clean(around, m, "around", wall) == 29)
local full, none = G.Build(m, X, Y, { { 0, 0, 3120, 1250 } })
assert(none > 0 and clean(full, m, "full", { { 0, 0, 3120, 1250 } }) == 29 - none, "without room they are counted")

-- Pin and Abs are inverse, on every cell.
for c = 0, m.cols - 2 do
	for r = 0, m.rows - 2 do
		local a = G.Abs(G.Pin({ c = c, r = r, w = 2, h = 2 }, m), m)
		assert(a.c == c and a.r == r)
	end
end

-- A new button covers the tapped cell and nothing else; without room there is none.
for c = 0, m.cols - 1 do
	for r = 0, m.rows - 1 do
		local cell = { c = c, r = r, w = 1, h = 1 }
		local spot = G.Spot(rows, cell, m, KEEP)
		if spot then assert(G.Fits(rows, spot, m, nil, KEEP) and G.Hits(spot, cell), "spot " .. c .. "," .. r) end
		if not G.Fits(rows, cell, m, nil, KEEP) then assert(not spot, "taken " .. c .. "," .. r) end
	end
end
assert(G.Spot({}, { c = 20, r = 10, w = 1, h = 1 }, m).w == G.UNIT)

-- Swap: same size and at least half covered.
local two = { a = { "L", "B", 0, 0, 3, 3 }, b = { "L", "B", 6, 0, 3, 3 }, big = { "L", "B", 12, 0, 6, 6 } }
local function over(c) local to = { c = c, r = m.rows - 3, w = 3, h = 3 } return G.Partner(two, G.Under(two, to, m, "a"), to, m) end
assert(over(6) == "b" and over(7) == "b" and over(5) == "b", "half covered swaps")
assert(over(8) == nil and over(12) == nil, "less, or another size, does not")

-- Growing goes to the free side, never over what stays put; with none free it names the box that is taken.
assert(not G.Grown({ "R", "B", 0, 0, 20, 20 }, 1) and not G.Grown({ "R", "B", 0, 0, 2, 2 }, -1) and G.Grown({ "R", "B", 0, 0, 3, 3 }, 1) == 4, "2 to 20 cells")
local box = G.Resized(two, "b", 4, 4, m)
assert(box and #G.Under(two, box, m, "b") == 0, "b grows")
local l, t, w, h = G.Pixels(G.Abs(two.b, m), m)
local walls = { { l - 5, 0, l, 1440 }, { l + w, 0, l + w + 5, 1440 } }
local no, shown = G.Resized(two, "b", 4, 4, m, walls)
assert(no == nil and shown, "no side free")

-- A moved button stays off the rest; a full grid gives nil. One that only lies on something that was moved there stays.
local far = G.Nearest({}, { c = 0, r = 0, w = 3, h = 3 }, m, nil, { { 0, 0, 600, 300 } })
assert(G.Clear(far, m, { { 0, 0, 600, 300 } }))
assert(G.Nearest({ all = { "L", "T", 0, 0, m.cols, m.rows } }, { c = 0, r = 0, w = 2, h = 2 }, m) == nil)
local crowded = { main = { "L", "T", 0, 0, m.cols, m.rows }, s1 = { "R", "B", 0, 0, 2, 2 } }
local out = G.Settle(crowded, m)
assert(#out == 1 and out[1] == "s1" and crowded.s1 == nil, "a button without room is named")
local under, was = G.Build(m, X, Y, KEEP, CORNER), nil
was = text(under)
G.Settle(under, m, { { 2000, 700, 2900, 1300 } })
assert(text(under) == was, "nothing moves by itself")

-- Another size: interact keeps its middle, within half a cell, and no button overlaps after it.
for size = 75, 125, 5 do
	local to, set = G.Metrics({ w = 3120, h = 1440, d = 3.75, cell = G.CELL * size / 100 }), G.Build(m, X, Y, KEEP, CORNER)
	local a, b, c, d = G.Pixels(G.Abs(set.main, m), m)
	G.Rescale(set, m, to)
	local e, f, g, i = G.Pixels(G.Abs(set.main, to), to)
	assert(math.abs(a + c / 2 - e - g / 2) <= to.cell / 2 and math.abs(b + d / 2 - f - i / 2) <= to.cell / 2, "interact at " .. size)
	assert(#G.Settle(set, to, KEEP, true) == 0)
	clean(set, to, "size " .. size, KEEP)
end

-- Random editing: 200 runs of moves, swaps and sizes. Never an overlap, never off the screen or on what stays put.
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
			if #taken == 0 and G.Clear(to, now, KEEP) then set[id] = G.Pin(to, now) elseif other then set[id], set[other] = set[other], set[id] end
		elseif op < 7 then
			local nw, nh = G.Grown(set[id], op == 6 and -1 or 1)
			local place = nw and G.Resized(set, id, nw, nh, now, KEEP)
			if place then set[id] = G.Pin(place, now) end
		else
			local to = G.Metrics({ w = 3120, h = 1440, d = 3.75, cell = G.CELL * (75 + 5 * random(11)) / 100 })
			G.Rescale(set, now, to)
			G.Settle(set, to, KEEP, true)
			now = to
		end
		clean(set, now, "random " .. run, KEEP)
	end
end

io.write("grid_spec ok\n")
