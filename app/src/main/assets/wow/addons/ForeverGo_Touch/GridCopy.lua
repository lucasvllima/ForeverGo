local ns = ForeverGoUI
if not (ns and ns.app and type(ns.Grid) == "table" and ns.Grid.SetMode) then return end
-- The wheel's spells, quick buttons and switched-off buttons as a new grid: once per character, at the first switch to Grid, and
-- never again. The wheel itself is only read. A grid of the version before is carried over.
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

-- Switched-off buttons stay off, but never the gear. One the player made larger stays larger where there is room for it.
local function copyTargets(grid, set, m, keep)
	for element, id in pairs(ELEMENTS) do
		local place = ns.Place(element) or {}
		local n = Grid.Span(place.scale or 1)
		if id ~= "main" and id ~= "menu" and place.visible == false then
			grid.hidden[id], set[id] = true, nil
		elseif id ~= "main" and set[id] and n > UNIT then
			local box = Grid.Resized(set, id, n, n, m, keep)
			if box then set[id] = Grid.Pin(box, m) grid.items[id] = set[id] end
		end
	end
end

-- Quick buttons go to the free place nearest their old one, those nearest to interact first. Returns how many had no room; they are
-- in Choose with the removed buttons.
local function copyQuick(grid, set, m, k, keep)
	local main, list, lost = set.main and Grid.Abs(set.main, m) or { c = m.cols, r = m.rows }, {}, 0
	for i = 1, ns.char.quick.n or 0 do
		local entry, x, y, scale, shown = Buttons.QuickSpot(i)
		local n = Grid.Span(scale)
		local want = { c = (x / k - m.x) / m.cell - n / 2, r = (y / k - m.y) / m.cell - n / 2, w = n, h = n }
		if entry then list[#list + 1] = { i = i, entry = entry, want = want, shown = shown, far = (want.c - main.c) ^ 2 + (want.r - main.r) ^ 2 } end
	end
	table.sort(list, function(p, q) return p.far < q.far or p.far == q.far and p.i < q.i end)
	for _, it in ipairs(list) do
		local id, want = "q" .. it.i, it.want
		local box = it.shown and Grid.Nearest(set, want, m, nil, keep, UNIT)
		grid.quick[it.i] = it.entry
		if box then
			set[id] = Grid.Pin(box, m)
			grid.items[id] = set[id]
		else
			grid.items[id], grid.hidden[id] = { "R", "B", 0, 0, UNIT, UNIT }, true
			if it.shown then lost = lost + 1 end
		end
	end

	return lost
end

-- A new grid from the wheel as it is now, not stored yet, and how many buttons had no room. nil and why when it has to wait.
function Grid.FromWheel()
	local ok, why = ready()
	if not ok then return nil, why end

	local grid, lost = Grid.New()
	grid.from = "wheel"
	for set = 1, SETS do
		local list = {}
		for i = 1, 12 do list[i] = Wheel.Entry(set, i) end
		grid.sets[set] = next(list) and list or nil
	end
	-- Wheel pages 1 and 2 are page 1, 3 and 4 page 2.
	grid.pages = (grid.sets[5] or grid.sets[3]) and 2 or 1
	local m, k = Grid.Here()
	local set, keep = Grid.Reserved(grid), Grid.Keep()
	copyTargets(grid, set, m, keep)

	return grid, lost + copyQuick(grid, set, m, k, keep)
end

function Grid.TellLost(lost)
	if lost == 1 then return ns.Print("One button had no room on the grid. In Edit Mode, tap an empty place to add it.") end
	if lost > 1 then ns.Print(("%d buttons had no room on the grid. In Edit Mode, tap an empty place to add them."):format(lost)) end
end

-- Version 2: two pages of 24 ("Rows") or four of 12 ("Small"), without gear and bags. Places and spells stay as they are; gear and bags
-- take the free places nearest to where the wheel has them. nil for any other grid.
function Grid.Upgrade(grid)
	if type(grid) ~= "table" or grid.v ~= 2 or type(grid.items) ~= "table" then return nil end

	local small, s = grid.layout == "Small", type(grid.sets) == "table" and grid.sets or {}
	if small then s[5], s[23], s[26], s[6], s[3] = s[6], s[5], s[3], nil, nil end
	grid.v, grid.layout, grid.sets, grid.pages = Grid.VERSION, nil, s, small and 4 or 2
	Grid.Fill(grid)
	local m, k = Grid.Here(grid.cell)
	local set, keep = Grid.Reserved(grid), Grid.Keep()
	Grid.Settle(set, m, keep)
	for _, id in ipairs({ "menu", "bags" }) do
		local want = Grid.WheelBox(id, m, k)
		local box = Grid.Nearest(set, want, m, nil, keep, id == "menu" and Grid.LEAST or UNIT)
		grid.items[id] = Grid.Pin(box or want, m)
		if id == "bags" and (not box or ns.Place(id).visible == false) then grid.hidden[id] = true else set[id] = grid.items[id] end
	end

	return grid
end

-- A grid of an older version is carried over or made again, unless the wheel has to wait: then the wheel it is. By now every control has its size.
ns.Listen("PLAYER_ENTERING_WORLD", function()
	if ns.char.mode == "grid" and not Grid.On() then ns.AfterCombat("grid:remake", function() Grid.SetMode("grid") end) end
end)
