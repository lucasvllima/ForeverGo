local ns = ForeverGoUI
if not (ns and ns.app and ns.EditMode and type(ns.Grid) == "table" and ns.Grid.Bar) then return end
-- Edit Mode's grid view, and moving buttons and placing spells on the grid while playing. EditMode.lua keeps the session: open, undo,
-- draft, Cancel, Save, combat. This file draws the lines and the marks and changes ns.char.grid through edit() only, one undo step each.
-- While editing one frame over the whole screen takes every touch and finds the button by its cell. Nothing here moves or covers a
-- protected button: a dragged button is a picture under the finger, and the real one follows when the grid is applied, out of combat.
local EM, Grid, Bar, Slot, B = ns.EditMode, ns.Grid, ns.Grid.Bar, ns.Slot, ns.EditBar
local look = B.look
local fill, disc, text, newButton, panel, flow, stepper = look.fill, look.disc, look.text, look.button, look.panel, look.flow, look.stepper
local GOLD, FILL, ROW, PAD, WIDE, RIM = look.GOLD, look.FILL, look.ROW, look.PAD, look.WIDE, look.RIM
local GE = { look = look }
ns.GridEdit = GE

local GAP_MAX, OPACITY_MIN, OPACITY_STEP, SLOP, LIFT_DIM = 12, 20, 10, 8, 0.4
-- Percent of the normal cell.
local SIZE_MIN, SIZE_MAX, SIZE_STEP = 75, 125, 5
local FLASH = 0.7
local LINE, SQUARE = { 1, 1, 1, 0.13 }, { 1, 1, 1, 0.4 }
local NAMES = { main = "Interact", menu = "Menu", bags = "Bags", enemy = "Target enemy", friend = "Target friend", clear = "Clear target", page = "Pages" }
local FULL = "Every spell button is in use. Remove one in Edit Mode first."

local ui
local P = { hold = false, pop = false }

-- Data ---------------------------------------------------------------------------------------------------------------------------

-- A spell or macro entry is replaced as a whole and never changed, so copies share it.
local function copy(t)
	if type(t) ~= "table" or t.kind then return t end

	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end

function GE.State() return { mode = ns.char.mode, grid = copy(ns.char.grid) } end

-- rev only ever rises: a restored grid is a change too.
function GE.Restore(state)
	local rev = (Grid.Data() or {}).rev or 0
	ns.char.mode, ns.char.grid = state.mode, copy(state.grid)
	if ns.char.grid then ns.char.grid.rev = rev + 1 end
	ns.Dirty(true)
	Bar.Forget()
	Grid.Apply()
end

-- What a kept draft was made from: another one means the grid changed since.
function GE.Base() return ("%s:%s:%s"):format(Grid.VERSION, ns.char.mode or "wheel", (Grid.Data() or {}).rev or 0) end

-- places: the change moves buttons, so what is on the screen now (Grid.Live) becomes what is saved first. While playing the step goes
-- to the spellbook's Undo.
local function edit(places, change)
	local before, grid = GE.State(), Grid.Data()
	if EM.IsOpen() then EM.PushGrid(before) end
	if places then for id, p in pairs(Grid.Live().set) do grid.items[id] = { unpack(p) } end end
	change(grid)
	Bar.Forget()
	Grid.Changed()
	if not EM.IsOpen() then Bar.Keep(before) end
	Grid.Apply()
end
GE.Edit = edit

local function shapeOf(id) return Grid.Data().items[id] and Grid.Data().items[id][7] end
local function put(grid, id, box) grid.items[id] = Grid.Pin(box, Grid.Live().m, shapeOf(id)) end

local function percent() return math.floor(100 * Grid.Data().cell / Grid.CELL + 0.5) end

-- Every step starts from the places before the first one, so a size that was there before has the same places again.
function GE.Size(by)
	local size = percent() + by * SIZE_STEP
	if size < SIZE_MIN or size > SIZE_MAX then return end

	local from = P.from
	edit(true, function(grid)
		if not from or from.grid ~= grid or from.rev ~= grid.rev then from = { grid = grid, size = percent(), m = Grid.Live().m, items = copy(grid.items) } end
		grid.cell, grid.items = Grid.CELL * size / 100, copy(from.items)
		if size == from.size then return end

		local m, set = Grid.Here(grid.cell), Grid.Reserved(grid)
		Grid.Rescale(set, from.m, m)
		Grid.Settle(set, m, Grid.Keep(), true)
		for id, p in pairs(set) do grid.items[id] = p end
	end)
	from.rev, P.from = Grid.Data().rev, from
end

function GE.Gap(by)
	local gap = Grid.Data().gap + by
	if gap >= 0 and gap <= GAP_MAX then edit(false, function(grid) grid.gap = gap end) end
end

function GE.Opacity(by)
	local opacity = Grid.Data().opacity + by * OPACITY_STEP
	if opacity >= OPACITY_MIN and opacity <= 100 then edit(false, function(grid) grid.opacity = opacity end) end
end

-- Every button at once; single ones can be switched back after it.
function GE.ShapeAll(shape)
	edit(false, function(grid)
		grid.shape = shape
		for _, p in pairs(grid.items) do p[7] = nil end
	end)
end

function GE.Shape(shape)
	local id = P.sel
	if id and Grid.Square(id) ~= (shape == "square") then edit(true, function(grid) grid.items[id][7] = shape ~= grid.shape and shape or nil end) end
end

-- Fewer pages keep every spell. More bring back what shows again: the page button, and removed buttons with a spell on those pages.
function GE.Pages(n)
	local was = Grid.Pages()
	if n == was then return end

	edit(true, function(grid)
		grid.pages = n
		local m, keep = Grid.Live().m, Grid.Keep()
		local function bring(id)
			local set, p = Grid.Reserved(grid), grid.items[id]
			local a = p and Grid.Abs(p, m)
			if a and not Grid.Fits(set, a, m, id, keep) then a = Grid.Nearest(set, a, m, id, keep, Grid.UNIT) end
			if a then grid.items[id], grid.hidden[id] = Grid.Pin(a, m, p[7]), nil end
		end
		if was == 1 and not grid.hidden.page then bring("page") end
		for i = 1, Grid.BUTTONS do
			for page = was + 1, n do if grid.hidden["s" .. i] and Bar.Entry(Bar.PageSet(page), i) then bring("s" .. i) end end
		end
	end)
end

function GE.CanGrow(id, by)
	local p = Grid.Live().set[id]
	return p and Grid.Grown(p, by) ~= nil
end

function GE.Grow(by)
	local id, now = P.sel, Grid.Live()
	local w, h = Grid.Grown(now.set[id], by)
	if not w then return end

	local box, shown = Grid.Resized(now.set, id, w, h, now.m, Grid.Keep())
	if not box then return GE.Flash(shown and Grid.Under(now.set, shown, now.m, id) or { id }, shown) end

	edit(true, function(grid) put(grid, id, box) end)
end

-- To a box of cells, changing places with swap. False when that place is taken.
function GE.Move(id, to, swap)
	local now = Grid.Live()
	local from = Grid.Abs(now.set[id], now.m)
	if from.c == to.c and from.r == to.r then return true end
	local taken = Grid.Under(now.set, to, now.m, id)
	if #taken > (swap and 1 or 0) or not (swap or Grid.Clear(to, now.m, Grid.Keep())) then
		GE.Flash(taken, to)
		return false
	end

	edit(true, function(grid)
		put(grid, id, to)
		if swap then put(grid, swap, from) end
	end)
	return true
end

function GE.Target()
	local id = P.sel
	edit(false, function(grid) grid.targetOnly[id] = not grid.targetOnly[id] or nil end)
end

local function spellIndex(id) return tonumber(id:match("^s(%d+)$")) end

-- A spell button with a spell on another page can not go: that spell would be gone from the screen.
local function usedElsewhere(i)
	for page = 1, Grid.Pages() do if page ~= Bar.page and Bar.Entry(Bar.PageSet(page), i) then return true end end
	return false
end

-- The gear is the way into the menu.
function GE.CanRemove(id)
	local i = spellIndex(id)
	if id == "menu" then return false end

	return not i or Bar.Entry(Bar.Ap(), i) ~= nil or not usedElsewhere(i)
end

-- A spell goes first, then its empty button. Quick buttons go for good, the others are kept for Choose.
function GE.Remove()
	local id = P.sel
	if not (id and GE.CanRemove(id)) then return end

	local i, q = spellIndex(id), id:match("^q(%d+)$")
	local set = Bar.Ap()
	P.sel = nil
	if i and Bar.Entry(set, i) then return edit(false, function() Bar.SetEntry(set, i, nil) end) end
	if q then return edit(false, function() ns.RemoveQuick(tonumber(q)) end) end

	edit(false, function(grid) grid.hidden[id] = true end)
end

-- A spell in a free place (a box of cells), on the page that shows: one of the spare buttons goes there. nil when all are in use.
function GE.AddSpell(box, entry)
	local i, m = Bar.Spare(), Grid.Live().m
	if not i then return ns.Print(FULL) end

	local id = "s" .. i
	edit(true, function(grid)
		grid.items[id], grid.hidden[id], grid.targetOnly[id] = Grid.Pin(box, m), nil, nil
		Bar.SetEntry(Bar.Ap(), i, entry)
	end)
	return id
end

-- Marks and lines ---------------------------------------------------------------------------------------------------------------

-- Marks: boxes of cells. Gold: selected, or where the button lands. Red: taken.
local function newMark(parent)
	local m = CreateFrame("Frame", nil, parent)
	m.fill = fill(m, "BACKGROUND", GOLD, 0)
	m.edges = {}
	local d = ns.Dp(1.5)
	for i, at in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
		local e = m:CreateTexture(nil, "ARTWORK")
		e:SetPoint(at[1]) e:SetPoint(at[2])
		if i < 3 then e:SetHeight(d) else e:SetWidth(d) end
		m.edges[i] = e
	end
	return m
end

local function mark(i, l, t, w, h, bad, alpha)
	local m = ui.marks[i]
	if not m then
		m = newMark(ui.over)
		ui.marks[i] = m
	end
	local r, g, b = bad and 1 or GOLD[1], bad and 0.2 or GOLD[2], bad and 0.15 or GOLD[3]
	m.fill:SetColorTexture(r, g, b, alpha)
	for _, e in ipairs(m.edges) do e:SetColorTexture(r, g, b, 1) end
	m:SetSize(w, h)
	m:ClearAllPoints()
	m:SetPoint("TOPLEFT", UIParent, "TOPLEFT", l, -t)
	m:Show()
end

-- On the same lines as the button's square (GE.Lines).
function GE.MarkCells(i, a, bad)
	local now = Grid.Live()
	local l, t, w, h = Grid.Pixels(a, now.m)
	mark(i, l * now.k, t * now.k, (w + 1) * now.k, (h + 1) * now.k, bad, bad and 0.42 or 0.2)
end

local function clearMarks(from) for i = from or 1, #ui.marks do ui.marks[i]:Hide() end end

local function markSelected()
	clearMarks()
	if not P.sel then return end

	local s, k = Grid.At(P.sel), Grid.Live().k
	mark(1, s.l, s.t, s.w + k, s.h + k, false, 0)
end

-- The buttons in the way light up red for a moment, or the place itself (box) when something else is there.
function GE.Flash(ids, box)
	local now, n = Grid.Live(), 0
	if #ids == 0 and box then GE.MarkCells(2, box, true) end
	for _, id in ipairs(ids) do
		if now.set[id] then
			n = n + 1
			GE.MarkCells(n + 1, Grid.Abs(now.set[id], now.m), true)
		end
	end
	P.flash = (P.flash or 0) + 1
	local mine = P.flash
	C_Timer.After(FLASH, function() if P.open and P.flash == mine and not P.press then markSelected() end end)
end

-- Thin, even lines over the whole screen; a button shows as one square on the edges of its cells, without lines inside. Each is a box
-- { l, t, w, h, color } in whole pixels, one pixel thick.
function GE.Lines()
	local now, out = Grid.Live(), {}
	local m, k = now.m, now.k
	local function clamp(v, most) return math.max(0, math.min(most, v)) end
	-- What a line shows beside cell n: it is cut where a button starts or ends.
	local function lines(across, along, x, y, wide, high, emit)
		local first, last = -math.ceil(y / m.cell), math.ceil((high - y) / m.cell)
		for i = -math.floor(x / m.cell), math.floor((wide - x - 1) / m.cell) do
			local kinds = {}
			for _, p in pairs(now.set) do
				local a = Grid.Abs(p, m)
				local from, to = a[across], a[across] + (across == "c" and a.w or a.h)
				if i >= from and i <= to then
					for n = a[along], a[along] + (along == "c" and a.w or a.h) - 1 do
						kinds[n] = (i == from or i == to) and SQUARE or kinds[n] or false
					end
				end
			end
			local start = first
			for n = first, last - 1 do
				local kind, after = kinds[n], kinds[n + 1]
				if kind == nil then kind = LINE end
				if n + 1 < last and after == nil then after = LINE end
				if after ~= kind then
					local a, b = clamp(y + start * m.cell, high), clamp(y + (n + 1) * m.cell + 1, high)
					if kind and b > a then emit(x + i * m.cell, a, b - a, kind) end
					start = n + 1
				end
			end
		end
	end
	lines("c", "r", m.x, m.y, m.w, m.h, function(at, from, long, color) out[#out + 1] = { l = at * k, t = from * k, w = k, h = long * k, color = color } end)
	lines("r", "c", m.y, m.x, m.h, m.w, function(at, from, long, color) out[#out + 1] = { l = from * k, t = at * k, w = long * k, h = k, color = color } end)

	return out
end

-- Finger -------------------------------------------------------------------------------------------------------------------------

function GE.Select(id)
	P.sel, P.pop = id, false
	if EM.Selected() then EM.Deselect() end
	GE.Paint()
end

-- EditMode.lua selects a control that is not on the grid.
function GE.Clear()
	P.sel, P.pop = nil, false
	GE.CloseChoose()
end

local function onDown(_, mouse)
	if mouse ~= "LeftButton" or P.press then return end
	if GE.CloseChoose() then return end

	local x, y = EM.Cursor()
	local now, a = Grid.Live(), Grid.CellAt(x, y)
	local id = Grid.Under(now.set, a, now.m)[1]
	if id then
		local s = Grid.At(id)
		P.press = { id = id, x = x, y = y, dx = x - s.l, dy = y - s.t, keep = Grid.Keep() }
		return GE.Select(id)
	end
	if P.sel or P.pop or EM.Selected() then return GE.Select(nil) end
	if Grid.Inside(a, now.m) then GE.OpenCell(a) end
end

local function hasSpell(id)
	local i = spellIndex(id)
	return id:match("^q%d") ~= nil or i ~= nil and Bar.Entry(Bar.Ap(), i) ~= nil
end

local function lifted(press)
	press.moved = true
	local s, frame = Grid.At(press.id), Grid.Frame(press.id)
	ui.ghost:SetSize(s.d, s.d)
	Slot.Shape(ui.ghost, s.square)
	Slot.Size(ui.ghost, s.d, frame.iconInset, frame.iconDy)
	B.PaintIcon(ui.ghost.icon, frame)
	ui.ghost:Show()
	B.Fade(true)
end

local function drag()
	local press = P.press
	if not press then return end

	local x, y = EM.Cursor()
	if not press.moved then
		if (x - press.x) ^ 2 + (y - press.y) ^ 2 < SLOP * SLOP then return end

		lifted(press)
	end

	local now, s = Grid.Live(), Grid.At(press.id)
	local m = now.m
	local from = Grid.Abs(now.set[press.id], m)
	local function snap(v, start, most) return math.max(0, math.min(most, math.floor((v / now.k - start) / m.cell + 0.5))) end
	local to = { c = snap(x - press.dx, m.x, m.cols - from.w), r = snap(y - press.dy, m.y, m.rows - from.h), w = from.w, h = from.h }
	local taken = Grid.Under(now.set, to, m, press.id)
	local swap = Grid.Partner(now.set, taken, to, m)
	press.to, press.swap = swap and Grid.Abs(now.set[swap], m) or to, swap
	press.bad = not swap and (#taken > 0 or not Grid.Clear(to, m, press.keep))
	press.armed = press.pill and ns.Book.OverPill()
	ui.ghost:ClearAllPoints()
	ui.ghost:SetPoint("CENTER", UIParent, "TOPLEFT", x - press.dx + s.w / 2, -(y - press.dy + s.h / 2))
	ui.ghost:SetAlpha(press.bad and 0.6 or 0.92)
	if press.armed then return clearMarks() end
	clearMarks(3)
	GE.MarkCells(1, press.to, press.bad)
	if swap then GE.MarkCells(2, from) elseif ui.marks[2] then ui.marks[2]:Hide() end
end

-- keep: put the button there. Otherwise it stays where it was (combat, closing).
function GE.EndDrag(keep)
	local press = P.press
	P.press = nil
	if not (press and press.moved) then return end

	ui.ghost:Hide()
	B.Fade(false)
	clearMarks()
	if press.source then
		press.source:SetAlpha(press.alpha)
		ns.Book.ShowPill(false)
	end
	if keep and press.armed then
		P.sel = press.id
		GE.Remove()
	elseif keep and press.to and not press.bad then
		GE.Move(press.id, press.to, press.swap)
	end
	GE.SyncField()
	GE.Paint()
end

-- Where the finger went down: the drag starts some way from it.
local downX, downY
local function touched() downX, downY = EM.Cursor() end
for _, list in ipairs({ Bar.buttons, ns.Buttons.quick }) do for _, button in ipairs(list) do button:HookScript("OnMouseDown", touched) end end

-- Playing: a button held, then dragged. The same drag without the editor. The Remove pill takes a spell off its button, or removes a
-- quick button. The finger is polled: the button it started on keeps the mouse.
function GE.Lift(id)
	if P.press or P.open or InCombatLockdown() or ns.Get("lockButtons") or not (Grid.On() and Grid.Live().set[id]) then return end

	GE.Build()
	local x, y = downX, downY
	local s, source = Grid.At(id), Grid.Frame(id)
	P.press = { id = id, x = x, y = y, dx = x - s.l, dy = y - s.t, keep = Grid.Keep(), source = source, alpha = source:GetAlpha(), pill = hasSpell(id) }
	source:SetAlpha(LIFT_DIM)
	lifted(P.press)
	if P.press.pill then ns.Book.ShowPill(true) end
	GE.SyncField()
end

-- Hold, then drag, for the buttons that are not spells (those: GridButtons.lua, Spellbook.lua). The hold is the app's right click; a
-- swipe over the button has none. drag: what the button is registered for on the wheel.
local function movable(id, frame, drag)
	local armed, held
	frame:HookScript("OnMouseDown", touched)
	frame:HookScript("OnMouseDown", function(_, mouse) if mouse == "RightButton" then armed = true elseif mouse == "LeftButton" then armed, held = nil, armed end end)
	frame:HookScript("OnLeave", function() armed = nil end)
	frame:HookScript("OnDragStart", function()
		if held then GE.Lift(id) end
		held = nil
	end)
	ns.Listen("FWT_GRID", function()
		local on = Grid.On()
		frame:SetAttribute("onGrid", on or nil)
		if on then frame:RegisterForDrag("LeftButton", drag) else frame:RegisterForDrag(drag) end
	end)
end
for _, id in pairs(Grid.ELEMENTS) do movable(id, Grid.Frame(id), id == "menu" and "RightButton" or nil) end
movable("page", Bar.pager)

-- Placing --------------------------------------------------------------------------------------------------------------------------

-- Where a spell at x, y goes: { id } a button there, or { box } a free place around the finger, a normal button or what fits. bad: nowhere.
local function where(x, y)
	local now, a, n = Grid.Live(), Grid.CellAt(x, y), Grid.UNIT
	local m, k = now.m, now.k
	local id = Grid.Under(now.set, a, m)[1]
	if id then return { id = id, box = Grid.Abs(now.set[id], m), bad = not id:match("^[sq]%d") } end
	if not Grid.Inside(a, m) then return { bad = true } end

	local keep = Grid.Keep()
	local want = { c = math.floor((x / k - m.x) / m.cell - n / 2 + 0.5), r = math.floor((y / k - m.y) / m.cell - n / 2 + 0.5), w = n, h = n }
	local box = Grid.Fits(now.set, want, m, nil, keep) and want or Grid.Spot(now.set, a, m, keep)
	return { box = box or want, bad = not box }
end

-- entry: a button's (Slotless.lua). True when it was placed.
function GE.Drop(entry, x, y)
	local at = where(x, y)
	if at.bad then return false end
	if not at.id then return GE.AddSpell(at.box, entry) ~= nil end

	local i, q = spellIndex(at.id), tonumber(at.id:match("^q(%d+)$"))
	if i then return Bar.SetEntry(Bar.Ap(), i, entry) end
	edit(false, function() ns.Buttons.SetQuick(q, entry) end)
	return true
end

local function hover()
	local focus = GetMouseFoci and (GetMouseFoci() or {})[1] or GetMouseFocus and GetMouseFocus()
	local x, y = EM.Cursor()
	local at = GetCursorInfo() and not ns.Book.OverPill() and (not focus or focus == WorldFrame or focus == ui.field or focus.fgOnGrid) and where(x, y)
	if at and at.box then GE.MarkCells(1, at.box, at.bad) else clearMarks() end
end

local function fieldTick()
	local press = P.press
	if not press then return P.hold and hover() end
	if not press.source then return end
	if IsMouseButtonDown("LeftButton") then drag() else GE.EndDrag(true) end
end

function GE.IsField(frame) return ui ~= nil and frame == ui.field end

local function drawLines()
	local boxes = GE.Lines()
	for i, box in ipairs(boxes) do
		local line = ui.lines[i] or ui.field:CreateTexture(nil, "ARTWORK")
		ui.lines[i] = line
		line:SetColorTexture(unpack(box.color))
		line:SetSize(box.w, box.h)
		line:SetPoint("TOPLEFT", box.l, -box.t)
		line:Show()
	end
	for i = #boxes + 1, #ui.lines do ui.lines[i]:Hide() end
end

-- The lines: while editing, while a button is lifted, while a spell waits for its place. Only the last takes the finger off the world.
function GE.SyncField()
	local on = Grid.On() and (P.open or P.press ~= nil or P.hold)
	if on then GE.Build() elseif not ui then return end

	ui.field:EnableMouse(P.hold)
	if on then drawLines() elseif not P.open then clearMarks() end
	ui.field:SetShown(on)
end

-- What the game's cursor or the book holds for a button. An item no button could use keeps the client's own drop on the world.
local CARRY = { spell = true, macro = true, mount = true }
local function carried()
	local kind, id = GetCursorInfo()
	if kind == "item" then return C_Item.GetItemSpell(id) ~= nil or C_Item.IsEquippableItem(id) end
	return CARRY[kind] or ns.Book.Picked() ~= nil
end

local function syncHold(event)
	P.hold = Grid.On() and event ~= "PLAYER_REGEN_DISABLED" and not InCombatLockdown() and not EM.IsOpen() and carried() or false
	GE.SyncField()
end
for _, event in ipairs({ "CURSOR_CHANGED", "FWT_SPELLBOOK", "FWT_EDIT", "FWT_GRID", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do ns.Listen(event, function() syncHold(event) end) end
ns.Listen("PLAYER_REGEN_DISABLED", function() if P.press and P.press.source then GE.EndDrag() end end)

-- A drop or a tap on the lines. The book's own drag ends in Spellbook.lua.
local function onField(_, mouse)
	if mouse and mouse ~= "LeftButton" or ns.Book.Dragging() then return end

	local x, y = EM.Cursor()
	local held, picked, from = GetCursorInfo() ~= nil, ns.Book.Picked(), P.down
	P.down = nil
	if not held and (not from or (x - from.x) ^ 2 + (y - from.y) ^ 2 > SLOP * SLOP) then return end

	local entry
	if held then entry = ns.Slotless.FromCursor() elseif picked then entry = ns.Slotless.FromBook(picked) end
	local done = entry and GE.Drop(entry, x, y)
	if held then ClearCursor() elseif done then ns.Book.Pick() end
end

local STEPS = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, -1 }, DOWN = { 0, 1 } }
-- True when the key did something here.
function GE.Key(key)
	local step = STEPS[key]
	if key == "ESCAPE" then
		if GE.CloseChoose() then return true end
		if not (P.sel or P.pop) then return false end

		GE.Select(nil)
		return true
	end
	if not (step and P.sel) or P.press then return false end

	local now = Grid.Live()
	local a = Grid.Abs(now.set[P.sel], now.m)
	a.c, a.r = a.c + step[1], a.r + step[2]
	if Grid.Inside(a, now.m) then GE.Move(P.sel, a) end
	return true
end

-- Bars ---------------------------------------------------------------------------------------------------------------------------

-- The grid's part of the bar (EditBar.lua).
function GE.Parts(bar)
	bar.style = newButton(bar, "Style", function() P.sel, P.pop = nil, not P.pop GE.Paint() end)
	local list = {}
	for n = 1, Grid.MOST_PAGES do list[n] = newButton(bar, tostring(n), function() GE.Pages(n) end, ROW) end
	bar.pages = look.segments(bar, list)
	return { bar.style, WIDE, text(bar, "Pages"), bar.pages }
end

local function buildPop()
	local s = panel(ui.layer)
	s:SetFrameLevel(110)
	s:SetPoint("TOP", B.bar, "BOTTOM", 0, -ns.Dp(3))
	s.size, s.gap, s.opacity = stepper(s, "Size", GE.Size), stepper(s, "Gap", GE.Gap), stepper(s, "Opacity", GE.Opacity)
	s.shape = look.shapes(s, GE.ShapeAll)
	s.warn = text(s, "Small for a finger", "GameFontNormal")
	s.warn:SetTextColor(1, 0.7, 0.25)
	local a, g, o = s.size, s.gap, s.opacity
	s.wide = flow(s, ns.Dp(PAD), ns.Dp(PAD + ROW / 2), { a.name, a.less, a.value, a.more, WIDE, g.name, g.less, g.value, g.more, WIDE, o.name, o.less, o.value, o.more })
	B.pop = s
	return s
end

-- The grid's own parts of the row.
local function buildTool()
	local row = B.row
	local warn = text(row, "Small for a finger", "GameFontNormal")
	warn:SetTextColor(1, 0.7, 0.25)
	local tool = { shape = look.shapes(row, GE.Shape), target = newButton(row, "Target only", GE.Target), change = newButton(row, "Change", function() GE.OpenChange(P.sel) end), warn = warn }
	for _, it in pairs(tool) do it:Hide() end
	return tool
end

function GE.Build()
	if ui then return end

	ui = { marks = {}, badges = {}, lines = {} }
	-- The lines, over the world and under everything else.
	local field = CreateFrame("Frame", "ForeverywhereTouchGridLines", UIParent)
	ui.field = field
	field:SetAllPoints(UIParent)
	field:SetFrameStrata("BACKGROUND")
	field:SetFrameLevel(5)
	field:EnableMouse(false)
	field:Hide()
	field:SetScript("OnReceiveDrag", onField)
	field:SetScript("OnMouseDown", function() P.down = {} P.down.x, P.down.y = EM.Cursor() end)
	field:SetScript("OnMouseUp", onField)
	field:SetScript("OnUpdate", fieldTick)
	-- The marks and the picture under the finger, over the buttons.
	ui.over = CreateFrame("Frame", nil, UIParent)
	ui.over:SetAllPoints(UIParent)
	ui.over:SetFrameStrata("HIGH")
	ui.over:SetFrameLevel(30)
	ui.over:EnableMouse(false)
	ui.ghost = CreateFrame("Frame", nil, ui.over)
	ui.ghost:SetFrameLevel(40)
	ui.ghost.icon = Slot.Skin(ui.ghost).icon
	Slot.Empty(ui.ghost, true)
	ui.ghost:EnableMouse(false)
	ui.ghost:Hide()
	GE.ui = ui
end

-- What only Edit Mode needs.
local function buildLayer()
	GE.Build()
	if ui.layer then return end

	local layer = CreateFrame("Frame", "ForeverywhereTouchGridEdit", UIParent)
	ui.layer = layer
	layer:SetAllPoints(UIParent)
	-- Over game windows and bags too: closing them from here would taint the bags, so they stay open underneath.
	layer:SetFrameStrata("HIGH")
	layer:SetFrameLevel(20)
	layer:EnableMouse(true)
	layer:Hide()
	layer:SetScript("OnMouseDown", onDown)
	layer:SetScript("OnMouseUp", function(_, mouse) if mouse == "LeftButton" then GE.EndDrag(true) end end)
	layer:SetScript("OnUpdate", drag)
	ui.pop, ui.tool = buildPop(), buildTool()
end

local function nameOf(id)
	if NAMES[id] then return NAMES[id] end

	local kind, i = id:match("^(%a+)(%d+)$")
	i = tonumber(i)
	local entry
	if kind == "s" then entry = Bar.Entry(Bar.Ap(), i) else entry = Grid.Data().quick[i] end
	if not entry then return EMPTY or "Empty" end

	return entry.name or entry.kind == "item" and GetItemInfo(entry.id) or tostring(entry.id)
end
GE.NameOf = nameOf

local function small(cells)
	local m = Grid.Live().m
	return cells * m.cell / m.d < Grid.SMALL
end

-- true, false, or nil when the buttons differ.
local function allSquare()
	local first
	for id in pairs(Grid.Live().set) do
		local square = Grid.Square(id)
		if first == nil then first = square elseif first ~= square then return nil end
	end
	return first
end

local function paintPop()
	local s, grid = ui.pop, Grid.Data()
	s:SetShown(P.pop)
	if not P.pop then return end

	local size, square = percent(), allSquare()
	s.size.Paint(size .. "%", size > SIZE_MIN, size < SIZE_MAX)
	s.gap.Paint(grid.gap, grid.gap > 0, grid.gap < GAP_MAX)
	s.opacity.Paint(grid.opacity .. "%", grid.opacity > OPACITY_MIN, grid.opacity < 100)
	s.shape:Light(square == false and 1 or square and 2 or nil)
	s.warn:SetShown(small(Grid.UNIT))
	flow(s, ns.Dp(PAD), ns.Dp(2 * PAD + 1.5 * ROW), { s.shape, WIDE, s.warn })
	s:SetSize(s.wide + ns.Dp(PAD), ns.Dp(2 * ROW + 3 * PAD))
end

local function paintTool()
	local id, t = P.sel, ui.tool
	if not id then return not EM.Selected() and B.HideRow() end

	local p, square, parts = Grid.Live().set[id], Grid.Square(id), { t.shape }
	if id ~= "menu" then parts[2] = t.target end
	if hasSpell(id) or spellIndex(id) then parts[#parts + 1] = WIDE parts[#parts + 1] = t.change end
	if id ~= "menu" then parts[#parts + 1] = B.row.remove end
	if small(math.min(p[5], p[6])) then parts[#parts + 1] = WIDE parts[#parts + 1] = t.warn end
	t.shape:Light(square and 2 or 1)
	t.target:Set(Grid.Data().targetOnly[id])
	B.row.remove:Set(false, GE.CanRemove(id))
	B.ShowRow({ frame = Grid.Frame(id), square = square, name = nameOf(id), size = { ("%d×%d"):format(p[5], p[6]), GE.CanGrow(id, -1), GE.CanGrow(id, 1) }, Size = GE.Grow, Remove = GE.Remove, parts = parts })
end

-- A small target on "Target only" buttons: they always show while editing.
local function paintBadges()
	local n, grid = 0, Grid.Data()
	local icon = rawget(ns.Wheel.targets.enemy, "fwtSlot").icon
	for id in pairs(Grid.Live().set) do
		if grid.targetOnly[id] then
			n = n + 1
			local b, s = ui.badges[n], Grid.At(id)
			if not b then
				b = CreateFrame("Frame", nil, ui.layer)
				b.edge, b.fill = disc(b, "BACKGROUND", GOLD), disc(b, "BORDER", FILL)
				b.icon = b:CreateTexture(nil, "ARTWORK")
				b:SetSize(ns.Dp(14), ns.Dp(14))
				b.edge:SetAllPoints()
				for t, d in pairs({ [b.fill] = RIM, [b.icon] = -1 }) do t:SetPoint("TOPLEFT", ns.Dp(d), -ns.Dp(d)) t:SetPoint("BOTTOMRIGHT", -ns.Dp(d), ns.Dp(d)) end
				ui.badges[n] = b
			end
			if icon:GetAtlas() then b.icon:SetAtlas(icon:GetAtlas()) else b.icon:SetTexture(icon:GetTexture()) end
			b:ClearAllPoints()
			b:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", s.l + s.w, -s.t)
			b:Show()
		end
	end
	for i = n + 1, #ui.badges do ui.badges[i]:Hide() end
end

function GE.Selected() return P.sel end

function GE.Paint()
	-- Undo can take the switch to the grid back; EditMode.lua closes this view right after.
	if not (P.open and Grid.On()) or P.press and P.press.moved then return end
	if P.sel and not Grid.Live().set[P.sel] then P.sel = nil end

	B.bar.style:Set(P.pop)
	B.bar.pages:Light(Grid.Pages())
	paintPop()
	paintTool()
	paintBadges()
	markSelected()
end

-- EditMode.lua opens and closes the view.
function GE.Show(on)
	GE.EndDrag()
	if on then buildLayer() end
	P.open = on
	if not on then
		P.sel, P.pop = nil, false
		if ui and ui.layer then GE.CloseChoose() end
	end
	if not (ui and ui.layer) then return end

	ui.layer:SetShown(on)
	clearMarks()
	GE.SyncField()
	GE.Paint()
end

-- Applied: another size, screen or stance.
ns.Listen("FWT_GRID", function() GE.Paint() end)
