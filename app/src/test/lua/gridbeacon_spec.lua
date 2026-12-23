-- Run from the repo root: lua app/src/test/lua/gridbeacon_spec.lua
-- The real Grid.lua and the real Beacon.lua together: what the app reads off the strip is where the grid's controls are, live.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local BEACON = "app/src/main/assets/wow/addons/ForeverGo/Beacon.lua"
local IDS = { [0] = "stick", "jump", "chat", "shift", "ctrl", "alt", "mic" }
local W, H = 1664, 768

function GetPhysicalScreenSize() return 3120, 1440 end
function GetCurrentKeyBoardFocus() end

local ns, cells, seen, first
local early = {}
-- One frame off the strip, checked as BeaconReader does; complete messages go to seen.
local parts
local function read()
	local bits, bytes = {}, {}
	for i = 1, 48 do
		local v = cells[i].vertex
		for _, on in ipairs(v) do bits[#bits + 1] = on end
	end
	for i = 0, 17 do
		local b = 0
		for k = 1, 8 do b = b * 2 + bits[i * 8 + k] end
		bytes[i + 1] = b
	end
	local a, b = 0, 0
	for i = 1, 16 do a = (a + bytes[i]) % 255 b = (b + a) % 255 end
	assert(bytes[1] == 0x47 and bytes[2] == 2 and bytes[17] == b and bytes[18] == a, "a whole frame")
	local seq, index, count = bytes[3], math.floor(bytes[4] / 16), bytes[4] % 16
	early.grid = early.grid or bytes[5] >= 8 and index == 0
	early.wheel = early.wheel or bytes[5] < 8 and index == 0
	if not parts or parts.seq ~= seq or parts.count ~= count then parts = { seq = seq, count = count } end
	parts[index] = { unpack(bytes, 5, 16) }
	local all = {}
	for i = 0, count - 1 do
		if not parts[i] then return end
		for _, x in ipairs(parts[i]) do all[#all + 1] = x end
	end
	seen = all
	first = first or all
	return all
end
local function frames(n)
	for _ = 1, n do
		world.tick(0.016)
		read()
	end
end

-- The app's view of a message: { grid, use, gap, opacity, items }.
local function decode(m)
	local function u16(at) return (m[at] * 256 + m[at + 1]) / 65535 end
	local flags = m[1]
	local out = { grid = math.floor(flags / 8) % 2 == 1, use = math.floor(flags / 4) % 2 == 1 and { u16(2), u16(4), u16(6), u16(8) } or nil }
	if #m <= 12 then return out end
	out.gap, out.opacity, out.items = m[11], m[12], {}
	for i = 0, m[10] - 1 do
		local at = 13 + i * 9
		local code = m[at]
		assert(not out.items[IDS[code % 8]], "once each")
		out.items[IDS[code % 8]] = { u16(at + 1), u16(at + 3), u16(at + 5), u16(at + 7), square = math.floor(code / 8) % 2 == 1, hidden = code >= 16 }
	end
	return out
end
local function near(a, b, what) assert(math.abs(a - b) < 0.0002, ("%s: %.5f, want %.5f"):format(what, a, b)) end
-- What the app has now: the last message with places.
local kept
local function app(n)
	for _ = 1, n or 40 do
		frames(1)
		local now = seen and decode(seen)
		if now and now.items then kept = now end
	end
	local now = decode(seen)
	if not now.grid then kept = nil end
	return now, kept
end
local function atGrid(item, id)
	local s = ns.Grid.At(id)
	near(item[1], s.l / W, id .. " x") near(item[2], s.t / H, id .. " y") near(item[3], s.w / W, id .. " w") near(item[4], s.h / H, id .. " h")
end

local function boot(char)
	seen, first, parts, kept, cells, early = nil, nil, nil, nil, {}, {}
	ns = world.boot({ char = char, forms = 3, setup = function(it)
		local make = CreateFrame
		CreateFrame = function(kind, name, ...)
			local f = make(kind, name, ...)
			if name == "ForeverGoBeaconV2" then
				rawset(f, "CreateTexture", function(self)
					local t = getmetatable(self).__index(self, "CreateTexture")(self)
					cells[#cells + 1] = t
					return t
				end)
				-- Every refresh ends here: whatever is on the strip then, the app can read, also during the login.
				rawset(f, "SetShown", function(self, on)
					getmetatable(self).__index(self, "SetShown")(self, on)
					early[#early + 1] = read()
				end)
			end
			return f
		end
		assert(loadfile(BEACON))("ForeverGo", it)
		CreateFrame = make
		-- What the settings and the docking code answer in this small client.
		it.PanelRight = it.PanelRight or function() end
		it.BagsShown = it.BagsShown or function() return {} end
		it.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
	end })
	ns.PanelRight, ns.BagsShown = ns.PanelRight or function() end, ns.BagsShown or function() return {} end
	return ns
end
local function wheelChar() return { quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 } } end

-- 1. The wheel: no grid on the strip, one short message.
boot(wheelChar())
local now, places = app()
assert(early.wheel and not early.grid and not now.grid and not places and #seen == 12, "nothing new on the wheel")

-- 2. To the grid: every control at its place, and Use over the whole interact place.
assert(ns.Grid.SetMode("grid"))
now, places = app()
assert(now.grid and places.gap == 3 and places.opacity == 100, "gap and opacity")
for _, id in pairs(IDS) do
	assert(places.items[id] and not places.items[id].hidden and not places.items[id].square, id)
	atGrid(places.items[id], id)
end
if now.use then
	local s = ns.Grid.At("main")
	near(now.use[1], s.l / W, "use left") near(now.use[2], s.t / H, "use top") near(now.use[3], (s.l + s.w) / W, "use right") near(now.use[4], (s.t + s.h) / H, "use bottom")
else error("the Use key has no area") end
app(60)
assert(#seen == 12 and decode(seen).grid, "then the strip is one short message again")

-- 3. A window in a fight: only Shift, Ctrl and Alt move, to the left edge, and back.
local home = {}
for id, item in pairs(places.items) do home[id] = item end
world.fight(true)
world.fire("FWT_SHEET", true)
now, places = app()
for id, item in pairs(places.items) do
	if id == "shift" or id == "ctrl" or id == "alt" then
		assert(not item.hidden and item[1] < home[id][1] and item[1] + item[3] < home.stick[1] + home.stick[3], id .. " is at the left edge")
	else
		for i = 1, 4 do assert(item[i] == home[id][i], id .. " stays") end
	end
end
world.fire("FWT_SHEET", false)
now, places = app()
for id, item in pairs(places.items) do for i = 1, 4 do assert(item[i] == home[id][i], id .. " is back") end end
world.fight(false)

-- 4. Look and removed controls. While editing nothing changes for the app; Save sends it all.
ns.Confirm = function(_, yes) yes() end
ns.EditMode.Enter()
local GE = ns.GridEdit
GE.ShapeAll("square") GE.Gap(2)
GE.Select("mic") GE.Remove()
now, places = app()
assert(not places.items.stick.square and places.gap == 3 and not places.items.mic.hidden, "not before Save")
ns.EditMode.Save()
now, places = app()
assert(places.items.stick.square and places.gap == ns.Grid.Data().gap and places.gap ~= 3 and places.items.mic.hidden, "after Save")
local count = 0
for _ in pairs(places.items) do count = count + 1 end
assert(count == 7, "a removed control is still listed")

-- 5. A login on the grid: the very first message already has the places.
local char = ns.char
boot(char)
assert(early.grid and not early.wheel, "the strip never said wheel, from the first paint of the login")
app()
local start = decode(first)
assert(start.grid and start.items and start.items.stick.square, "no message from the wheel first")
atGrid(start.items.stick, "stick")

-- 6. Back to the wheel.
assert(ns.Grid.SetMode("wheel"))
now, places = app()
assert(not now.grid and not places and #seen == 12, "the wheel again")

io.write("gridbeacon_spec ok\n")
