local ns = ForeverGoUI
if not (ns and ns.app and type(ns.Grid) == "table" and ns.Grid.SetMode) then return end
-- The wheel's spells, quick buttons and switched-off buttons as a new grid: once per character, at the first switch to Grid, and
-- after that only when the player asks for it ("From wheel" under Layouts). The wheel itself is only read.
local Grid, Wheel, Buttons = ns.Grid, ns.Wheel, ns.Buttons
local UNIT, ELEMENTS = Grid.UNIT, Grid.ELEMENTS
local SETS = 10
-- Seconds after entering the world. The client fills the action bars a moment later; a character with empty bars never has any.
local BARS_WAIT = 30

local entered
ns.Listen("PLAYER_ENTERING_WORLD", function() entered = entered or GetTime() end)

-- The wheel's own copy of the action bars comes first. False and why when it has to wait.
local function ready()
	if (ns.char.wheelSets or {}).migrated and ns.char.quick.slotless then return true end
	if GetCursorInfo() then return false, "Put down what you're holding first" end
	if not ns.Slotless.BarsLoaded() and GetTime() - (entered or GetTime()) < BARS_WAIT then return false, "Your action bars are still loading. Try again in a moment." end

	Wheel.Migrate()
	Buttons.MigrateQuick()
	return true
end

-- Normal buttons' width for a size on the wheel.
local function span(scale) return UNIT + (scale > 1.755 and 2 or scale > 1.255 and 1 or 0) end

local function off(element) return (ns.Place(element) or {}).visible == false end

-- Switched-off buttons stay off. Shift, Ctrl and Alt are one control on the wheel, and so are the stances.
local function copyHidden(grid)
	for element, id in pairs(ELEMENTS) do if id ~= "main" and off(element) then grid.hidden[id] = true end end
	if off("key:LATCH") then for _, id in ipairs({ "shift", "ctrl", "alt" }) do grid.hidden[id] = true end end
	if off("stance") then for i = 1, 10 do grid.hidden["st" .. i] = true end end
end

-- What no copied button may cover, in pixels: the player frame, the minimap and the quest box.
local function keepOff(k)
	local keep = Grid.KeepOff(k)
	local l, t, r, b = ns.Rect("quests")
	if l and ns.On("questBox") then keep[#keep + 1] = { l / k, t / k, r / k, b / k } end

	return keep
end

-- A button the player made larger stays larger where the layout has room for it.
local function copySizes(grid, set, m, keep)
	for element, id in pairs(ELEMENTS) do
		local n = span((ns.Place(element) or {}).scale or 1)
		if n > UNIT and set[id] and set[id][5] == UNIT then
			local box = Grid.Resized(set, id, n, n, m, keep)
			if box then set[id] = Grid.Pin(box, m) grid.items[id] = set[id] end
		end
	end
end

-- The layout's buttons next to the quest box, on a screen where they reach it. The stick may lie over its lower edge.
local function copyClear(grid, set, m, keep)
	for _, id in ipairs({ "mic", "shift", "ctrl", "alt", "chat" }) do
		local a = set[id] and Grid.Abs(set[id], m)
		local box = a and not Grid.Clear(a, m, keep) and Grid.Nearest(set, a, m, id, keep)
		if box and box.w == a.w then set[id] = Grid.Pin(box, m) grid.items[id] = set[id] end
	end
end

-- Quick buttons go to the free place nearest their old one, those nearest to interact first. Returns how many had no room; they are
-- in Choose with the removed buttons.
local function copyQuick(grid, set, m, k, keep)
	local main, list, lost = Grid.Abs(set.main, m), {}, 0
	for i = 1, ns.char.quick.n or 0 do
		local entry, x, y, scale, shown = Buttons.QuickSpot(i)
		local n = span(scale)
		local want = { c = (x / k - m.x) / m.cell - n / 2, r = (y / k - m.y) / m.cell - n / 2, w = n, h = n }
		if entry then list[#list + 1] = { i = i, entry = entry, want = want, shown = shown, far = (want.c - main.c) ^ 2 + (want.r - main.r) ^ 2 } end
	end
	table.sort(list, function(p, q) return p.far < q.far or p.far == q.far and p.i < q.i end)
	for _, it in ipairs(list) do
		local id, want = "q" .. it.i, it.want
		local box = it.shown and Grid.Nearest(set, want, m, nil, keep)
		grid.quick[it.i] = it.entry
		if box and box.w >= UNIT then
			set[id] = Grid.Pin(box, m)
			grid.items[id] = set[id]
		else
			grid.items[id], grid.hidden[id] = { "R", "B", 0, 0, UNIT, UNIT }, true
			if it.shown then lost = lost + 1 end
		end
	end

	return lost
end

-- A new grid from the wheel as it is now, not stored yet, and the quick buttons without room. nil and why when it has to wait.
function Grid.FromWheel()
	local ok, why = ready()
	if not ok then return nil, why end

	local grid = Grid.New()
	grid.from = "wheel"
	for set = 1, SETS do
		local list = {}
		for i = 1, 12 do list[i] = Wheel.Entry(set, i) end
		grid.sets[set] = next(list) and list or nil
	end
	for id, action in pairs(ns.char.buttons or {}) do grid.buttons[id] = action end
	copyHidden(grid)
	local spec, k = Grid.Screen()
	local m, set = Grid.Metrics(spec), Grid.Reserved(grid)
	local keep = keepOff(k)
	copySizes(grid, set, m, keep)
	copyClear(grid, set, m, keep)

	return grid, copyQuick(grid, set, m, k, keep)
end

function Grid.TellLost(lost)
	if lost == 1 then return ns.Print("One quick button had no room on the grid. In Edit Mode, tap an empty place to add it.") end
	if lost > 1 then ns.Print(("%d quick buttons had no room on the grid. In Edit Mode, tap an empty place to add them."):format(lost)) end
end
