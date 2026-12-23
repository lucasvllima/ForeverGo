local ns = ForeverGoUI
if not (ns and ns.app and ns.EditMode and type(ns.Grid) == "table" and ns.Grid.Bar) then return end
-- Edit Mode's grid view. EditMode.lua keeps the session: open, undo, draft, Cancel, Save, combat. This file draws the lines, the bar,
-- the panels and the marks, and changes ns.char.grid through edit() only, one undo step each.
-- One frame over the whole screen takes every touch and finds the button by its cell, so nothing here moves or covers a protected
-- button: a dragged button is a picture under the finger, and the real one follows when the grid is applied.
local EM, Grid, Bar, Slot = ns.EditMode, ns.Grid, ns.Grid.Bar, ns.Slot
local GE = {}
ns.GridEdit = GE

local GAP_MAX, OPACITY_MIN, OPACITY_STEP, SLOP = 12, 20, 10, 8
-- dp
local ROW, PAD, SPACE, WIDE, TOP, RIM = 23.5, 4, 4, 9, 6, 1
local FLASH = 0.7
local GOLD, EDGE, FILL, OFF = { 1, 0.82, 0 }, { 0.49, 0.42, 0.35 }, { 0.02, 0.02, 0.02 }, { 0.47, 0.44, 0.42 }
local LINE, LINE_STRONG = { 1, 1, 1, 0.15 }, { 1, 1, 1, 0.23 }
local ROUND_FILE = [[Interface\CharacterFrame\TempPortraitAlphaMask]]
local NAMES = {
	main = "Interact", enemy = "Target enemy", friend = "Target friend", clear = "Clear target", menu = "Menu", bags = "Bags", jump = "Jump", stick = "Move",
	chat = "Chat", mic = "Voice", shift = "Shift", ctrl = "Ctrl", alt = "Alt", page = "Pages", pet = "Pet",
}
-- The app hides its own controls while the editor is open; these stand in for them.
local STANDINS = { stick = "", shift = "Sft", ctrl = "Ctl", alt = "Alt", mic = "Mic", pet = "Pet" }

local ui
local P = { drop = 0 }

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
function GE.Base() return (ns.char.mode or "wheel") .. ":" .. ((Grid.Data() or {}).rev or 0) end

-- places: the change moves buttons, so what is on the screen now (Grid.Live) becomes what is saved first.
local function edit(places, change)
	EM.PushGrid()
	local grid = Grid.Data()
	if places then for id, p in pairs(Grid.Live().set) do grid.items[id] = { unpack(p) } end end
	change(grid)
	Bar.Forget()
	Grid.Changed()
	Grid.Apply()
end
GE.Edit = edit

local function shapeOf(id) return Grid.Data().items[id] and Grid.Data().items[id][7] end
local function put(grid, id, box) grid.items[id] = Grid.Pin(box, Grid.Live().m, shapeOf(id)) end

function GE.SizeRange() local m = Grid.Live().m return Grid.RowRange(m.h, m.d) end

function GE.Size(by)
	local m = Grid.Live().m
	local least, most = GE.SizeRange()
	local rows = m.rows / m.split - by
	if rows < least or rows > most then return end

	edit(false, function(grid) grid.cell = Grid.CellFor(rows, m.h, m.d) end)
end

function GE.Gap(by)
	local gap = Grid.Data().gap + by
	if gap >= 0 and gap <= GAP_MAX then edit(false, function(grid) grid.gap = gap end) end
end

function GE.Opacity(by)
	local opacity = Grid.Data().opacity + by * OPACITY_STEP
	if opacity >= OPACITY_MIN and opacity <= 100 then edit(false, function(grid) grid.opacity = opacity end) end
end

function GE.Split(split)
	local grid = Grid.Data()
	if split == grid.split then return end

	edit(false, function()
		Grid.Resplit(grid.items, split / grid.split)
		grid.split = split
	end)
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

-- The layout's places for its own buttons. Quick buttons stay where they are, or go to the nearest free place. Shapes, "Target only"
-- and removed buttons stay as they are.
-- The quick buttons of old go into the new places of set, near where they are.
local function keepQuick(grid, set, old, m)
	local quick = {}
	for id in pairs(old) do if id:match("^q%d") then quick[#quick + 1] = id end end
	table.sort(quick)
	for _, id in ipairs(quick) do
		local a = Grid.Abs(old[id], m)
		if not Grid.Inside(a, m) or #Grid.Under(set, a, m) > 0 then a = Grid.Nearest(set, a, m, nil, Grid.KeepOff(Grid.Live().k)) end
		if a then set[id] = Grid.Pin(a, m, old[id][7]) else set[id], grid.hidden[id] = old[id], true end
	end
end

function GE.Layout(name)
	edit(true, function(grid)
		local set, old = Grid.Build(name), grid.items
		Grid.Resplit(set, grid.split)
		for id, p in pairs(set) do p[7] = old[id] and old[id][7] end
		keepQuick(grid, set, old, Grid.Live().m)
		grid.items, grid.layout = set, name
	end)
end

-- A fresh copy of the wheel in place of this grid.
function GE.FromWheel()
	local new, info = Grid.FromWheel()
	if not new then return ns.Print(info) end

	edit(false, function(grid)
		new.rev = grid.rev
		ns.char.grid = new
	end)
	Grid.TellLost(info)
end

local LOOK = { "layout", "cell", "split", "shape", "gap", "opacity" }
local function noQuick(list)
	local out = {}
	for id, v in pairs(list or {}) do if not id:match("^q%d") then out[id] = copy(v) end end
	return out
end

-- What another character can take over: places, sizes and look, no spells and no quick buttons.
function GE.Arrangement()
	local grid = Grid.Data()
	if not grid then return nil end

	local out = { items = noQuick(grid.items), hidden = noQuick(grid.hidden), targetOnly = noQuick(grid.targetOnly) }
	for _, key in ipairs(LOOK) do out[key] = grid[key] end
	return out
end

-- Characters that saved a grid: { key, name }.
function GE.Others()
	local out, me = {}, GetRealmName() .. "-" .. UnitName("player")
	for key, entry in pairs(ns.db and ns.db.layouts or {}) do
		if key ~= me and type(entry.grid) == "table" and entry.grid.items then out[#out + 1] = { key = key, name = entry.name or key } end
	end
	table.sort(out, function(a, b) return a.key < b.key end)

	return out
end

function GE.CopyFrom(key)
	local from = copy(ns.db.layouts[key].grid)
	edit(true, function(grid)
		local old, was = {}, grid.split
		for id, p in pairs(grid.items) do if id:match("^q%d") then old[id] = p end end
		for _, name in ipairs(LOOK) do grid[name] = from[name] end
		grid.items = from.items
		for _, name in ipairs({ "hidden", "targetOnly" }) do
			for id in pairs(grid[name]) do if not id:match("^q%d") then grid[name][id] = nil end end
			for id, on in pairs(from[name] or {}) do grid[name][id] = on end
		end
		Grid.Fill()
		Grid.Resplit(old, grid.split / was)
		local spec = Grid.Screen()
		spec.cell, spec.split = grid.cell, grid.split
		local set = Grid.Reserved(grid)
		keepQuick(grid, set, old, Grid.Metrics(spec))
		for id in pairs(old) do grid.items[id] = set[id] end
	end)
end

function GE.CanGrow(id, by)
	local p = Grid.Live().set[id]
	return p and Grid.Grown(id, p, by, Grid.Data().split) ~= nil
end

function GE.Grow(by)
	local id, now = P.sel, Grid.Live()
	local w, h = Grid.Grown(id, now.set[id], by, Grid.Data().split)
	if not w then return end

	local box, shown = Grid.Resized(now.set, id, w, h, now.m)
	if not box then return GE.Flash(shown and Grid.Under(now.set, shown, now.m, id) or { id }) end

	edit(true, function(grid) put(grid, id, box) end)
end

-- To a box of cells, changing places with swap. False when that place is taken.
function GE.Move(id, to, swap)
	local now = Grid.Live()
	local from = Grid.Abs(now.set[id], now.m)
	if from.c == to.c and from.r == to.r then return true end
	local taken = Grid.Under(now.set, to, now.m, id)
	if #taken > (swap and 1 or 0) then
		GE.Flash(taken)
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

function GE.CanRemove(id)
	local i = spellIndex(id)
	if i and not Bar.Entry(Bar.Ap(), i) then return not usedElsewhere(i) end

	return id ~= "menu"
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

-- Look ---------------------------------------------------------------------------------------------------------------------------

local function fill(parent, layer, color, alpha, inset)
	local t = parent:CreateTexture(nil, layer)
	t:SetColorTexture(color[1], color[2], color[3], alpha or 1)
	t:SetPoint("TOPLEFT", inset or 0, -(inset or 0))
	t:SetPoint("BOTTOMRIGHT", -(inset or 0), inset or 0)
	return t
end

local function disc(parent, layer, color, alpha, sub)
	local t, mask = parent:CreateTexture(nil, layer, nil, sub), parent:CreateMaskTexture()
	t:SetColorTexture(color[1], color[2], color[3], alpha or 1)
	mask:SetTexture(ROUND_FILE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(t)
	t:AddMaskTexture(mask)
	t.mask = mask
	return t
end

local function setSquare(t, square)
	if not t or not t.square == not square then return end

	t.square = square
	if square then t:RemoveMaskTexture(t.mask) else t:AddMaskTexture(t.mask) end
end

local function text(parent, value, font)
	local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightLarge")
	t:SetText(value)
	return t
end

-- Black with a bronze edge; gold while on. width nil: as wide as its text.
local function newButton(parent, label, onClick, width)
	local b = CreateFrame("Button", nil, parent)
	b.edge, b.fill = fill(b, "BACKGROUND", EDGE), fill(b, "BORDER", FILL, 1, ns.Dp(RIM))
	b.label = text(b, label, "GameFontNormalLarge")
	b.label:SetPoint("CENTER")
	b:SetSize(width and ns.Dp(width) or b.label:GetStringWidth() + 2 * ns.Dp(8), ns.Dp(ROW))
	b:SetScript("OnClick", onClick)
	function b:Set(on, enabled)
		local rim = on and GOLD or EDGE
		local ink = enabled == false and OFF or GOLD
		self.edge:SetColorTexture(rim[1], rim[2], rim[3], enabled == false and 0.5 or 1)
		self.fill:SetColorTexture(on and 0.17 or 0.02, on and 0.13 or 0.02, on and 0.03 or 0.02, 1)
		self.label:SetTextColor(ink[1], ink[2], ink[3])
		self:SetEnabled(enabled ~= false)
	end
	b:Set(false)

	return b
end

local function panel(parent, name)
	local f = CreateFrame("Frame", name, parent)
	fill(f, "BACKGROUND", EDGE)
	fill(f, "BORDER", FILL, 0.93, ns.Dp(RIM))
	f:EnableMouse(true)
	f:Hide()
	return f
end

-- Lays shown things out from the left on one row and returns the width used. A number is extra space (dp).
local function flow(parent, x, y, things)
	local more = 0
	for _, it in ipairs(things) do
		if type(it) == "number" then
			more = it
		elseif it:IsShown() then
			if x > ns.Dp(PAD) then x = x + ns.Dp(more) end
			more = SPACE
			it:ClearAllPoints()
			it:SetPoint("LEFT", parent, "TOPLEFT", x, -y)
			x = x + (it.GetStringWidth and it:GetStringWidth() or it:GetWidth())
		end
	end

	return x
end

GE.look = { fill = fill, text = text, button = newButton, panel = panel, GOLD = GOLD, EDGE = EDGE }

local function pair(parent, a, b)
	local seg = CreateFrame("Frame", nil, parent)
	seg.a, seg.b = a, b
	a:SetParent(seg) b:SetParent(seg)
	a:SetPoint("LEFT") b:SetPoint("LEFT", a, "RIGHT", -ns.Dp(RIM), 0)
	seg:SetSize(a:GetWidth() + b:GetWidth() - ns.Dp(RIM), ns.Dp(ROW))
	return seg
end

-- Wheel | Grid, in both views.
function GE.Switch(parent)
	local seg = pair(parent, newButton(parent, "Wheel", function() EM.SetView("wheel") end), newButton(parent, "Grid", function() EM.SetView("grid") end))
	function seg:Paint() self.a:Set(not Grid.On()) self.b:Set(Grid.On()) end
	seg:Paint()
	return seg
end

local function shapes(parent, onPick)
	local function one(shape)
		local b = newButton(parent, "", function() onPick(shape) end, ROW)
		local d, inner = ns.Dp(11), ns.Dp(8.5)
		local out = shape == "round" and disc(b, "ARTWORK", GOLD, 1, 0) or b:CreateTexture(nil, "ARTWORK", nil, 0)
		local hole = shape == "round" and disc(b, "ARTWORK", FILL, 1, 1) or b:CreateTexture(nil, "ARTWORK", nil, 1)
		if shape == "square" then
			out:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
			hole:SetColorTexture(FILL[1], FILL[2], FILL[3], 1)
		end
		for t, size in pairs({ [out] = d, [hole] = inner }) do t:SetSize(size, size) t:SetPoint("CENTER") end
		return b
	end
	local seg = pair(parent, one("round"), one("square"))
	-- square nil: mixed, neither is lit.
	function seg:Paint(square) self.a:Set(square == false) self.b:Set(square == true) end
	return seg
end

-- − value +
local function stepper(parent, name, onStep)
	local s = { less = newButton(parent, "−", function() onStep(-1) end, ROW), more = newButton(parent, "+", function() onStep(1) end, ROW) }
	s.name, s.value = name and text(parent, name), CreateFrame("Frame", nil, parent)
	s.value:SetSize(ns.Dp(32), ns.Dp(ROW))
	s.value.text = text(s.value, "")
	s.value.text:SetPoint("CENTER")
	function s.Paint(value, less, more)
		s.value.text:SetText(value)
		s.less:Set(false, less)
		s.more:Set(false, more)
	end
	return s
end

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
		m = newMark(ui.layer)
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

function GE.MarkCells(i, a, bad)
	local now = Grid.Live()
	local l, t, w, h = Grid.Pixels(a, now.m)
	mark(i, l * now.k, t * now.k, w * now.k, h * now.k, bad, bad and 0.42 or 0.2)
end

local function clearMarks(from) for i = from or 1, #ui.marks do ui.marks[i]:Hide() end end

local function markSelected()
	clearMarks()
	if not P.sel then return end

	local s = Grid.At(P.sel)
	mark(1, s.l, s.t, s.w, s.h, false, 0)
end

-- The buttons in the way light up red for a moment.
function GE.Flash(ids)
	local now, n = Grid.Live(), 0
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

-- The lines run to all four edges; every second cell, along the edges of normal buttons, a little stronger.
function GE.Lines()
	local now, out = Grid.Live(), {}
	local m, k, every = now.m, now.k, Grid.UNIT * now.m.split
	local W, H = ns.Screen()
	for c = -math.floor(m.x / m.cell), math.floor((m.w - m.x) / m.cell) do
		out[#out + 1] = { color = (m.cols - c) % every == 0 and LINE_STRONG or LINE, vertical = true, at = (m.x + c * m.cell) * k - W / 2 }
	end
	for r = -math.floor(m.y / m.cell), math.floor((m.h - m.y) / m.cell) do
		out[#out + 1] = { color = (m.rows - r) % every == 0 and LINE_STRONG or LINE, vertical = false, at = H / 2 - (m.y + r * m.cell) * k }
	end

	return out
end

-- Finger -------------------------------------------------------------------------------------------------------------------------

local function iconOf(id)
	local frame = Grid.Frame(id)
	local slot = frame and rawget(frame, "fwtSlot")
	return slot and slot.icon
end

GE.STANDINS = STANDINS
function GE.PaintIcon(to, id)
	local icon = iconOf(id)
	to:SetShown(icon ~= nil)
	if not icon then return end

	local atlas, file = icon:GetAtlas(), icon:GetTexture()
	if atlas then to:SetAtlas(atlas) else to:SetTexture(file) to:SetTexCoord(icon:GetTexCoord()) end
end

function GE.Select(id)
	P.sel, P.pop = id, nil
	GE.Paint()
end

local function onDown(_, mouse)
	if mouse ~= "LeftButton" or P.press then return end
	if GE.CloseChoose and GE.CloseChoose() then return end

	local x, y = EM.Cursor()
	local now, a = Grid.Live(), Grid.CellAt(x, y)
	local id = Grid.Under(now.set, a, now.m)[1]
	if id then
		local s = Grid.At(id)
		P.press = { id = id, x = x, y = y, dx = x - s.l, dy = y - s.t }
		return GE.Select(id)
	end
	if P.sel or P.pop then return GE.Select(nil) end
	if GE.OpenCell and Grid.Inside(a, now.m) then GE.OpenCell(a) end
end

-- The bars let the button under them be reached and seen.
local function fadeBars(on)
	for _, f in ipairs({ ui.bar, ui.tool, ui.pop }) do f:SetAlpha(on and 0.15 or 1) end
end

local function drag()
	local press = P.press
	if not press then return end

	local x, y = EM.Cursor()
	if not press.moved then
		if (x - press.x) ^ 2 + (y - press.y) ^ 2 < SLOP * SLOP then return end

		press.moved = true
		local s = Grid.At(press.id)
		ui.ghost:SetSize(s.d, s.d)
		Slot.Shape(ui.ghost, s.square)
		Slot.Size(ui.ghost, s.d)
		GE.PaintIcon(ui.ghost.icon, press.id)
		ui.ghost:Show()
		fadeBars(true)
	end

	local now, s = Grid.Live(), Grid.At(press.id)
	local m = now.m
	local from = Grid.Abs(now.set[press.id], m)
	local function snap(v, start, most) return math.max(0, math.min(most, math.floor((v / now.k - start) / m.cell + 0.5))) end
	local to = { c = snap(x - press.dx, m.x, m.cols - from.w), r = snap(y - press.dy, m.y, m.rows - from.h), w = from.w, h = from.h }
	local taken = Grid.Under(now.set, to, m, press.id)
	local swap = Grid.Partner(now.set, taken, to, m)
	press.to, press.swap, press.bad = swap and Grid.Abs(now.set[swap], m) or to, swap, #taken > 0 and not swap
	ui.ghost:ClearAllPoints()
	ui.ghost:SetPoint("CENTER", UIParent, "TOPLEFT", x - press.dx + s.w / 2, -(y - press.dy + s.h / 2))
	ui.ghost:SetAlpha(press.bad and 0.6 or 0.92)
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
	fadeBars(false)
	if keep and press.to and not press.bad then GE.Move(press.id, press.to, press.swap) end
	GE.Paint()
end

local STEPS = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, -1 }, DOWN = { 0, 1 } }
local function onKey(layer, key)
	local step, handled = STEPS[key], true
	if key == "ESCAPE" then
		if not (GE.CloseChoose and GE.CloseChoose()) then
			if P.sel or P.pop then GE.Select(nil) else EM.Exit() end
		end
	elseif key == "Z" and IsControlKeyDown() then
		EM.Undo()
	elseif step and P.sel and not P.press then
		local now = Grid.Live()
		local a = Grid.Abs(now.set[P.sel], now.m)
		a.c, a.r = a.c + step[1], a.r + step[2]
		if Grid.Inside(a, now.m) then GE.Move(P.sel, a) end
	else
		handled = false
	end
	layer:SetPropagateKeyboardInput(not handled)
end

-- Bars ---------------------------------------------------------------------------------------------------------------------------

local function placeBars()
	ui.bar:ClearAllPoints()
	ui.bar:SetPoint("TOP", UIParent, "TOP", 0, -ns.Dp(TOP) - P.drop)
end

-- The grip moves the bar down, to reach a button under it.
local function slideBar()
	local _, y = EM.Cursor()
	local _, H = ns.Screen()
	P.drop = math.max(0, math.min(H - ns.Dp(TOP + 3 * ROW + 6 * PAD), P.grab.drop + y - P.grab.y))
	placeBars()
end

local function newGrip(bar)
	local grip = CreateFrame("Frame", nil, bar)
	grip:SetSize(ns.Dp(14), ns.Dp(ROW))
	for c = 0, 2 do
		for r = 0, 3 do
			local dot = disc(grip, "ARTWORK", EDGE)
			dot:SetSize(ns.Dp(2.4), ns.Dp(2.4))
			dot:SetPoint("CENTER", ns.Dp((c - 1) * 4.5), ns.Dp((r - 1.5) * 4.5))
		end
	end
	bar:SetScript("OnMouseDown", function()
		local _, y = EM.Cursor()
		P.grab = { y = y, drop = P.drop }
		bar:SetScript("OnUpdate", slideBar)
	end)
	bar:SetScript("OnMouseUp", function() bar:SetScript("OnUpdate", nil) end)
	return grip
end

local function buildBar()
	local bar = panel(ui.layer, "ForeverywhereTouchGridBar")
	bar.switch = GE.Switch(bar)
	bar.style = newButton(bar, "Style", function() P.sel, P.pop = nil, P.pop ~= "style" and "style" or nil GE.Paint() end)
	bar.layouts = newButton(bar, "Layouts", function() P.sel, P.pop = nil, P.pop ~= "layouts" and "layouts" or nil GE.Paint() end)
	bar.undo = newButton(bar, "Undo", function() EM.Undo() end)
	bar.cancel = newButton(bar, CANCEL or "Cancel", function() EM.Cancel() end)
	bar.save = newButton(bar, SAVE or "Save", function() EM.Save() end)
	local y = ns.Dp(PAD + ROW / 2)
	local w = flow(bar, ns.Dp(PAD), y, { newGrip(bar), bar.switch, WIDE, bar.style, bar.layouts, bar.undo, WIDE, bar.cancel, bar.save })
	bar:SetSize(w + ns.Dp(PAD), ns.Dp(ROW + 2 * PAD))
	bar.save.fill:SetColorTexture(0.45, 0.05, 0.04, 1)
	return bar
end

local function thumb(parent, name)
	local W, H = ns.Screen()
	local w = ns.Dp(64)
	local f, m = CreateFrame("Frame", nil, parent), Grid.Metrics({ w = Grid.Live().m.w, h = Grid.Live().m.h, d = Grid.Live().m.d })
	f:SetSize(w, w * H / W)
	fill(f, "ARTWORK", { 0.09, 0.07, 0.05 })
	for id, p in pairs(Grid.Build(name)) do
		if id ~= "pet" then
			local l, t, bw, bh = Grid.Pixels(Grid.Abs(p, m), m)
			local k, spell = w / m.w, spellIndex(id)
			local dot = disc(f, "OVERLAY", spell and { 0.78, 0.57, 0.18 } or id == "main" and { 0.91, 0.86, 0.78 } or EDGE)
			dot:SetSize(math.min(bw, bh) * k * 0.88, math.min(bw, bh) * k * 0.88)
			dot:SetPoint("CENTER", f, "TOPLEFT", (l + bw / 2) * k, -(t + bh / 2) * k)
		end
	end
	return f
end

local function buildPop()
	local pop = panel(ui.layer)
	pop:SetPoint("TOP", ui.bar, "BOTTOM", 0, -ns.Dp(3))
	local style = CreateFrame("Frame", nil, pop)
	style:SetAllPoints()
	style.size, style.gap, style.opacity = stepper(style, "Size", GE.Size), stepper(style, "Gap", GE.Gap), stepper(style, "Opacity", GE.Opacity)
	style.split = pair(style, newButton(style, "Normal", function() GE.Split(1) end), newButton(style, "Fine", function() GE.Split(2) end))
	style.shape = shapes(style, GE.ShapeAll)
	style.warn = text(style, "Small for a finger", "GameFontNormal")
	style.warn:SetTextColor(1, 0.7, 0.25)
	local s, g, o = style.size, style.gap, style.opacity
	style.wide = flow(style, ns.Dp(PAD), ns.Dp(PAD + ROW / 2), { s.name, s.less, s.value, s.more, WIDE, g.name, g.less, g.value, g.more, WIDE, o.name, o.less, o.value, o.more })
	local layouts = CreateFrame("Frame", nil, pop)
	layouts:SetAllPoints()
	layouts.list = {}
	pop.style, pop.layouts = style, layouts
	return pop
end

local function buildLayouts()
	local list, x = ui.pop.layouts.list, ns.Dp(PAD)
	if #list > 0 then return end

	for _, name in ipairs(Grid.LAYOUT_NAMES) do
		local b = newButton(ui.pop.layouts, name, function() GE.Layout(name) end, 72)
		local art = thumb(b, name)
		b:SetHeight(art:GetHeight() + ns.Dp(18))
		art:SetPoint("TOP", 0, -ns.Dp(PAD))
		b.label:ClearAllPoints()
		b.label:SetPoint("BOTTOM", 0, ns.Dp(3))
		b:SetPoint("TOPLEFT", x, -ns.Dp(PAD))
		b.layout, list[#list + 1] = name, b
		x = x + b:GetWidth() + ns.Dp(SPACE)
	end
	-- ponytail: one row, so the first four characters; a list when someone needs more.
	local row, high = { newButton(ui.pop.layouts, "From wheel", GE.FromWheel) }, list[1]:GetHeight()
	for i, other in ipairs(GE.Others()) do if i <= 4 then row[i + 1] = newButton(ui.pop.layouts, other.name, function() GE.CopyFrom(other.key) end) end end
	ui.pop.layouts.from = row
	local wide = flow(ui.pop.layouts, ns.Dp(PAD), high + ns.Dp(2 * PAD + ROW / 2), row)
	ui.pop.layouts.wide, ui.pop.layouts.high = math.max(x - ns.Dp(SPACE), wide), high + ns.Dp(ROW + 3 * PAD)
end

local function buildTool()
	local tool = panel(ui.layer)
	tool:SetPoint("TOP", ui.bar, "BOTTOM", 0, -ns.Dp(3))
	tool.pic = CreateFrame("Frame", nil, tool)
	tool.pic:SetSize(ns.Dp(ROW), ns.Dp(ROW))
	tool.pic.icon = Slot.Skin(tool.pic).icon
	tool.pic:EnableMouse(false)
	Slot.Size(tool.pic, ns.Dp(ROW))
	tool.title = text(tool, "")
	tool.size = stepper(tool, nil, GE.Grow)
	tool.shape = shapes(tool, GE.Shape)
	tool.target = newButton(tool, "Target only", GE.Target)
	tool.change = newButton(tool, "Change", function() GE.OpenChange(P.sel) end)
	tool.remove = newButton(tool, "Remove", GE.Remove)
	tool.warn = text(tool, "Small for a finger", "GameFontNormal")
	tool.warn:SetTextColor(1, 0.7, 0.25)
	return tool
end

local function build()
	if ui then return end

	ui = { marks = {}, badges = {}, standins = {} }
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
	layer:SetScript("OnKeyDown", onKey)
	ui.ghost = CreateFrame("Frame", nil, layer)
	ui.ghost.icon = Slot.Skin(ui.ghost).icon
	Slot.Empty(ui.ghost, true)
	ui.ghost:EnableMouse(false)
	ui.ghost:Hide()
	ui.bar = buildBar()
	ui.pop, ui.tool = buildPop(), buildTool()
	for i, f in ipairs({ ui.ghost, ui.bar, ui.pop, ui.tool }) do f:SetFrameLevel(20 + 20 * i) end
	GE.ui = ui
end

local function nameOf(id)
	if NAMES[id] then return NAMES[id] end

	local kind, i = id:match("^(%a+)(%d+)$")
	i = tonumber(i)
	if kind == "st" then
		local form = ns.Buttons.stanceForms()[i]
		return form and C_Spell.GetSpellName(form.spell) or ""
	end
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
	local style, layouts = P.pop == "style", P.pop == "layouts"
	ui.pop:SetShown(P.pop ~= nil)
	ui.pop.style:SetShown(style)
	ui.pop.layouts:SetShown(layouts)
	if layouts then
		buildLayouts()
		for _, b in ipairs(ui.pop.layouts.list) do b:Set(b.layout == Grid.Data().layout) end
		ui.pop:SetSize(ui.pop.layouts.wide + ns.Dp(PAD), ui.pop.layouts.high)
	end
	if not style then return end

	local s, grid, m = ui.pop.style, Grid.Data(), Grid.Live().m
	local least, most, normal = GE.SizeRange()
	local rows = m.rows / m.split
	s.size.Paint(("%d%%"):format(math.floor(100 * normal / rows + 0.5)), rows < most, rows > least)
	s.gap.Paint(grid.gap, grid.gap > 0, grid.gap < GAP_MAX)
	s.opacity.Paint(grid.opacity .. "%", grid.opacity > OPACITY_MIN, grid.opacity < 100)
	s.split.a:Set(grid.split == 1)
	s.split.b:Set(grid.split == 2)
	s.shape:Paint(allSquare())
	s.warn:SetShown(small(Grid.UNIT * m.split))
	flow(s, ns.Dp(PAD), ns.Dp(2 * PAD + 1.5 * ROW), { s.split, WIDE, s.shape, WIDE, s.warn })
	ui.pop:SetSize(s.wide + ns.Dp(PAD), ns.Dp(2 * ROW + 3 * PAD))
end

local function paintTool()
	local id, t = P.sel, ui.tool
	t:SetShown(id ~= nil)
	if not id then return end

	local p, grid = Grid.Live().set[id], Grid.Data()
	GE.PaintIcon(t.pic.icon, id)
	Slot.Shape(t.pic, Grid.Square(id))
	t.pic:SetShown(t.pic.icon:IsShown())
	t.title:SetText(nameOf(id))
	t.size.Paint(("%d×%d"):format(p[5], p[6]), GE.CanGrow(id, -1), GE.CanGrow(id, 1))
	t.shape:Paint(Grid.Square(id))
	t.target:SetShown(Grid.CanTarget(id) and true or false)
	t.target:Set(grid.targetOnly[id])
	t.change:SetShown(GE.OpenChange ~= nil and (spellIndex(id) or id:match("^q%d")) ~= nil)
	t.remove:SetShown(id ~= "menu")
	t.remove:Set(false, GE.CanRemove(id))
	t.warn:SetShown(small(math.min(p[5], p[6])))
	local w = flow(t, ns.Dp(PAD), ns.Dp(PAD + ROW / 2), { t.pic, t.title, WIDE, t.size.less, t.size.value, t.size.more, WIDE, t.shape, t.target, WIDE, t.change, t.remove, WIDE, t.warn })
	t:SetSize(w + ns.Dp(PAD), ns.Dp(ROW + 2 * PAD))
end

-- A small target on "Target only" buttons: they always show while editing.
local function paintBadges()
	local n, grid = 0, Grid.Data()
	local icon = rawget(ns.Wheel.targets.enemy, "fwtSlot").icon
	for id in pairs(Grid.Live().set) do
		if grid.targetOnly[id] and Grid.CanTarget(id) then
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

local function newStandin(id)
	local f = CreateFrame("Frame", nil, ui.layer)
	local gold = { 0.79, 0.63, 0.42 }
	if id == "pet" then
		fill(f, "BACKGROUND", gold, 0.5)
		fill(f, "BORDER", FILL, 0.6, ns.Dp(RIM))
	else
		f.edge, f.fill = disc(f, "BACKGROUND", gold, 0.8), disc(f, "BORDER", { 0.06, 0.06, 0.08 }, 0.85)
		f.edge:SetAllPoints()
		f.fill:SetPoint("TOPLEFT", ns.Dp(RIM), -ns.Dp(RIM))
		f.fill:SetPoint("BOTTOMRIGHT", -ns.Dp(RIM), ns.Dp(RIM))
	end
	if id == "stick" then f.knob = disc(f, "ARTWORK", gold, 0.6) f.knob:SetPoint("CENTER") end
	text(f, STANDINS[id], "GameFontNormalLarge"):SetPoint("CENTER")
	return f
end

local function paintStandins()
	local set = Grid.Live().set
	for id in pairs(STANDINS) do
		local f = ui.standins[id]
		if set[id] and not f then
			f = newStandin(id)
			ui.standins[id] = f
		end
		if f then f:SetShown(set[id] ~= nil and not (id == "pet" and ForeverywhereTouchPet:IsShown())) end
		if set[id] then
			local s = Grid.At(id)
			f:SetSize(id == "pet" and s.w or s.d, id == "pet" and s.h or s.d)
			f:ClearAllPoints()
			f:SetPoint("CENTER", UIParent, "TOPLEFT", s.l + s.w / 2, -(s.t + s.h / 2))
			for _, t in ipairs({ f.edge, f.fill }) do setSquare(t, s.square) end
			f:SetAlpha(Grid.Opacity())
			if f.knob then f.knob:SetSize(s.d * 0.34, s.d * 0.34) end
		end
	end
end

function GE.Selected() return P.sel end

function GE.Paint()
	-- Undo can take the switch to the grid back; EditMode.lua closes this view right after.
	if not (P.open and Grid.On()) or P.press and P.press.moved then return end
	if P.sel and not Grid.Live().set[P.sel] then P.sel = nil end

	ui.bar.switch:Paint()
	ui.bar.style:Set(P.pop == "style")
	ui.bar.layouts:Set(P.pop == "layouts")
	ui.bar.undo:Set(false, EM.CanUndo())
	paintPop()
	paintTool()
	paintBadges()
	paintStandins()
	markSelected()
end

-- EditMode.lua opens and closes the view.
function GE.Show(on)
	GE.EndDrag()
	if on then build() end
	P.open = on
	if not on then
		P.sel, P.pop, P.drop = nil, nil, 0
		if GE.CloseChoose then GE.CloseChoose() end
	end
	if not ui then return end

	ui.layer:SetShown(on)
	ui.layer:EnableKeyboard(on)
	ui.bar:SetShown(on)
	if not on then return end

	placeBars()
	GE.Paint()
end

-- Applied: another size, screen or stance. The lines are the session's own (EditMode.lua).
ns.Listen("FWT_GRID", function()
	if not (P.open and Grid.On()) then return end

	EM.LayoutGrid()
	GE.Paint()
end)
