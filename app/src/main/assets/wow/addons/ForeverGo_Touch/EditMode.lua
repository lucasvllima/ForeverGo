local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- In-game HUD Edit Mode over ns.Elements(): grid, drag to move, scale, hide, Reset Position, Undo / Cancel / Save / Exit,
-- one layout per character, a draft when combat starts. Knows nothing about modules: every element is a ns.Element def.
-- Patterns: Blizzard_EditMode (EditModeGridMixin lines from the centre, EditModeSystemSelectionLayout nine-slice kits
-- "editmode-actionbar-highlight" / "-selected", EditModeSystemSettingsDialog = DialogBorderTranslucentTemplate + UIPanelCloseButton +
-- EditModeExpanded/MoveAny: unprotected selection frames over the real frame, the real
-- frame is only ever moved through ns.SetPlace (AfterCombat). The bar and the row of the selected element: EditBar.lua. Movers sit at HIGH strata so Blizzard windows (DIALOG) stay usable.
-- The hub's Layout page starts a session and closes the hub; the top bar's Save and Cancel start a fresh session in place, Exit
-- (or Escape) ends it and reopens the Layout page, or runs the back function Enter was given (the spellbook reopens itself).
-- Unsaved work at Exit or combat becomes the draft the next Enter resumes.

local EM = {}
ns.EditMode = EM

local MAX_UNDO, SLOP, FALLBACK, MIN_SIDE, COALESCE, MOVER_LEVEL = 50, 8, 64, 24, 0.8, 20
-- The highest box on the grid: its fill is one level up and stays under the grid's buttons (Grid.lua, 30).
local GRID_LEVEL = 28
local GRID_TOUCH, GRID_DESKTOP = 20, 32
local SCALE_STEP = 5
local KIT_IDLE, KIT_SELECTED = "editmode-actionbar-highlight", "editmode-actionbar-selected"
local COMBAT_MSG = "You can't edit the HUD in combat."
local DRAFT_MSG = "Unsaved layout kept: tap Edit Mode to finish it."
local SELECTION_LAYOUT = {
	TopRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
	TopLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
	BottomLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
	BottomRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
	TopEdge = { atlas = "_%s-NineSlice-EdgeTop" },
	BottomEdge = { atlas = "_%s-NineSlice-EdgeBottom" },
	LeftEdge = { atlas = "!%s-NineSlice-EdgeLeft" },
	RightEdge = { atlas = "!%s-NineSlice-EdgeRight" },
	Center = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}
-- Colours from the spec (part 3.1): minor / every 4th / centre.
local LINE_MINOR, LINE_MAJOR, LINE_CENTER = { 1, 1, 1, 0.07 }, { 1, 1, 1, 0.14 }, { 0.29, 0.64, 1, 0.45 }

local S = { undo = {}, movers = {}, lines = {} }
local B = ns.EditBar
local ui

-- The button grid's own view of this editor (GridEdit.lua) while the grid is active; nil with the wheel.
local function gridView() return ns.GridEdit and ns.Grid.On() and ns.GridEdit or nil end

local function copy(t)
	if type(t) ~= "table" then return t end

	local out = {}
	for k, v in pairs(t) do out[k] = v end

	return out
end

local function snapshotLayout()
	local out = {}
	for id, place in pairs(ns.char.layout) do out[id] = copy(place) end

	return out
end

local function samePlace(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end

	return a.link == b.link and a.point == b.point and a.x == b.x and a.y == b.y and a.scale == b.scale and a.visible == b.visible
		and a.vertical == b.vertical and a.square == b.square
end

-- The draft holds only what the session changed (false = reset to default) and each id's place before it. Places changed
-- outside Edit Mode since (the hub's Buttons page, quick buttons added or removed) no longer match that base, and win.
local function draftOf()
	local layout, base, any = {}, {}, false
	local snapshot = S.snapshot or {}
	local ids = {}
	for id in pairs(snapshot) do ids[id] = true end
	for id in pairs(ns.char.layout) do ids[id] = true end
	for id in pairs(ids) do
		local now = ns.char.layout[id]
		if not samePlace(snapshot[id], now) then
			layout[id], base[id], any = copy(now) or false, copy(snapshot[id]) or false, true
		end
	end

	local grid = S.gridDirty and ns.GridEdit.State() or nil
	return (any or grid) and { layout = layout, base = base, t = time(), grid = grid } or nil
end

local function dropDraft()
	if ns.char.draft ~= nil then ns.Dirty(true) end
	ns.char.draft = nil
end

local function round(v) return math.floor(v * 10 + 0.5) / 10 end

local function setRaw(id, place)
	if place then return ns.SetPlace(id, place) end

	if ns.char.layout[id] ~= nil then ns.Dirty(true) end
	ns.char.layout[id] = nil
	ns.Fire("FWT_LAYOUT", id)
end

local function make(kind, parent, template)
	local ok, frame = pcall(CreateFrame, kind, nil, parent, template)
	if ok then return frame end

	return CreateFrame(kind, nil, parent)
end

-- Pure geometry (UIParent units, from the top-left). Point = nearest of the 9 screen points by thirds; x, y follow ns.Element's
-- rule: toward the screen centre from the anchor corner (plain right / up on a centred axis).
function EM.Anchor(l, t, r, b, W, H)
	local cx, cy = (l + r) / 2, (t + b) / 2
	local col = cx < W / 3 and "LEFT" or cx > W * 2 / 3 and "RIGHT" or ""
	local row = cy < H / 3 and "TOP" or cy > H * 2 / 3 and "BOTTOM" or ""
	local x = col == "LEFT" and l or col == "RIGHT" and W - r or cx - W / 2
	local y = row == "TOP" and t or row == "BOTTOM" and H - b or H / 2 - cy
	local point = row .. col

	return point == "" and "CENTER" or point, x, y
end

function EM.RectOf(point, x, y, w, h, W, H)
	local l = point:find("LEFT") and x or point:find("RIGHT") and W - x - w or W / 2 + x - w / 2
	local t = point:find("TOP") and y or point:find("BOTTOM") and H - y - h or H / 2 - y - h / 2

	return l, t
end

function EM.Clamp(l, t, w, h, W, H) return math.max(0, math.min(l, W - w)), math.max(0, math.min(t, H - h)) end

local function elementRect(def)
	local l, t, r, b = ns.Rect(def.id)
	if l and t and r and b and r > l and b > t then return l, t, math.max(r - l, MIN_SIDE), math.max(b - t, MIN_SIDE) end

	-- Hidden frames have no rect, and a 0,0 rect is truthy. The size set by apply still keeps neighbours apart;
	-- FALLBACK is only until that size exists. A shared 64 would overlap the 53 dp panel row and block drags.
	local frame = def.frame
	local w = frame and frame.GetWidth and frame:GetWidth() or 0
	local h = frame and frame.GetHeight and frame:GetHeight() or 0
	if not w or w < MIN_SIDE then w = FALLBACK end
	if not h or h < MIN_SIDE then h = FALLBACK end
	local W, H = ns.Screen()
	local place = ns.Place(def.id)
	if place.link and ns.Link then
		local l, t = ns.Link.Rect(place, w, h, def.linkPoint)
		return l, t, w, h
	end
	local x, y = EM.RectOf(place.point or "CENTER", ns.Dp(place.x or 0), ns.Dp(place.y or 0), w, h, W, H)

	return x, y, w, h
end

local function isHidden(def) return ns.Place(def.id).visible == false end

local function shownInEdit(def)
	if not def.frame or ns.Fixed(def) then return false end
	if not def.removable then return true end

	return def.frame:IsShown() or isHidden(def)
end

local function layoutMover(m, l, t, w, h)
	m:ClearAllPoints()
	m:SetPoint("TOPLEFT", UIParent, "TOPLEFT", l, -t)
	m:SetSize(w, h)
	m.area = w * h
end

local function styleMover(m)
	local selected = S.selected == m.def.id
	m.sel:SetKit(selected and KIT_SELECTED or KIT_IDLE)
	-- The grid's buttons lie over the boxes, and get the touch first (EM.PressAt).
	local grid, level = gridView() ~= nil, m.level or MOVER_LEVEL
	m:EnableMouse(not grid)
	m:SetAlpha(isHidden(m.def) and 0.45 or 1)
	m.label:SetText((m.def.name or m.def.id) .. (isHidden(m.def) and " (hidden)" or ""))
	m:SetFrameStrata(grid and "MEDIUM" or "HIGH")
	m:SetFrameLevel(grid and math.min(GRID_LEVEL, level - MOVER_LEVEL + 6) or level)
end

-- Smaller boxes stack higher, whatever is selected, so a tap always reaches the smallest element under the finger.
function EM.Levels(movers)
	local list = {}
	for _, m in pairs(movers) do list[#list + 1] = m end
	table.sort(list, function(a, b)
		if (a.area or 0) ~= (b.area or 0) then return (a.area or 0) > (b.area or 0) end

		return a.def.id < b.def.id
	end)
	for i, m in ipairs(list) do m.level = MOVER_LEVEL + i end
end

local function restack()
	EM.Levels(S.movers)
	for _, m in pairs(S.movers) do styleMover(m) end
end

local function syncMover(def, clamp)
	local m = S.movers[def.id]
	if not m then return end

	local l, t, w, h = elementRect(def)
	local W, H = ns.Screen()
	if clamp then
		local cl, ct = EM.Clamp(l, t, w, h, W, H)
		if cl ~= l or ct ~= t then return EM.MoveTo(def.id, cl, ct) end
	end

	layoutMover(m, l, t, w, h)
	m.label:SetWidth(math.max(w, 40))
	restack()
end

local function defOf(id)
	for _, def in ipairs(ns.Elements()) do
		if def.id == id then return def end
	end
end

local function optionOn(def)
	local option = def.option
	if option.key then return ns.Get(option.key) end

	return ns.Place(def.id)[option.place]
end

-- The row under the bar for the selected element.
local function paintRow()
	local def = EM.Selected()
	if not def then return not gridView() and B.HideRow() end

	local place, setting, option, own = ns.Place(def.id), def.setting, def.option, ui.own
	local low, high = EM.ScaleRange(def)
	if setting then low, high = 0, 100 end
	local value = EM.Percent(def)
	local parts = { own.visible }
	own.visible:Set(place.visible ~= false)
	if def.shape then
		table.insert(parts, 1, own.shape)
		own.shape:Light(place.square and 2 or 1)
	end
	if option then
		own.option.label:SetText(option.label)
		own.option:SetWidth(own.option.label:GetStringWidth() + 2 * B.dp(8))
		own.option:Set(optionOn(def))
		parts[#parts + 1] = own.option
	end
	for _, it in ipairs({ B.look.WIDE, own.reset, def.removable and B.row.remove or nil }) do parts[#parts + 1] = it end
	B.row.remove:Set(false)
	if def.fixed then
		own.note:SetText(def.fixed)
		parts[#parts + 1] = own.note
	end
	B.ShowRow({ frame = def.icon or def.frame, square = place.square, name = def.name or def.id, label = setting and setting.label, size = { value .. "%", value > low, value < high }, parts = parts,
		Size = function(by) EM.SetScale(def.id, EM.Percent(def) + by * SCALE_STEP) end, Remove = function() EM.Remove(def.id) end })
end

-- The bar's enabled states and the row. The grid's Cancel and Save also close it.
local function notify()
	if not (ui and S.open) then return end

	local bar, open = B.bar, EM.IsDirty() or gridView() ~= nil
	bar.cancel:Set(false, open)
	bar.save:Set(false, open)
	bar.undo:Set(false, EM.CanUndo())
	paintRow()
	if gridView() then gridView().Paint() end
end

-- Undo -----------------------------------------------------------------------------------------------------------------------

local function push(id, kind, before)
	local now = GetTime()
	local last = S.undo[#S.undo]
	S.dirty = true
	if kind == "scale" and last and last.id == id and last.kind == kind and now - last.t < COALESCE then
		last.t = now
		return
	end

	S.undo[#S.undo + 1] = { id = id, kind = kind, t = now, before = before or copy(ns.char.layout[id]) or false }
	if #S.undo > MAX_UNDO then
		table.remove(S.undo, 1)
		S.trimmed = true
	end
	notify()
end

-- One step for the whole grid: its state before the change. Which layout is active belongs to it.
function EM.PushGrid(before)
	S.gridDirty = true
	push("grid", "grid", before or ns.GridEdit.State())
end

local syncView
function EM.Undo()
	if not S.open then return end

	local step = table.remove(S.undo)
	if not step then return end

	S.dirty = #S.undo > 0 or S.trimmed or S.structural or false
	if step.id == "grid" then
		ns.GridEdit.Restore(step.before)
		return syncView()
	end

	setRaw(step.id, step.before or nil)
	local def = defOf(step.id)
	if def then syncMover(def, true) end
	notify()
end

function EM.CanUndo() return S.open and #S.undo > 0 or false end

function EM.IsDirty() return S.open and S.dirty and true or false end

-- Moving ---------------------------------------------------------------------------------------------------------------------

-- Moves an element so its rect's top-left is (l, t); clamped on screen, stored against the nearest of the 9 anchors, in dp.
function EM.MoveTo(id, l, t)
	local def = defOf(id)
	if not def then return end

	local _, _, w, h = elementRect(def)
	local W, H = ns.Screen()
	l, t = EM.Clamp(l, t, w, h, W, H)
	local place = ns.Place(id)
	if def.link and ns.Link then
		local x, y = ns.Link.Offset(l, t, w, h, def.linkPoint)
		place.link, place.point, place.x, place.y = def.link, nil, round(x), round(y)
	else
		local point, x, y = EM.Anchor(l, t, l + w, t + h, W, H)
		place.point, place.x, place.y = point, round(ns.Unit(x)), round(ns.Unit(y))
	end
	ns.SetPlace(id, place)
	local m = S.movers[id]
	if m then layoutMover(m, l, t, w, h) end
end

local function cursor()
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	local _, H = ns.Screen()

	return x / scale, H - y / scale
end

EM.Cursor = cursor

local function onUpdate(m)
	local press = S.press
	if not press then return end

	if m.def.fixed then return end

	local cx, cy = cursor()
	local dx, dy = cx - press.cx, cy - press.cy
	if not press.moved then
		if dx * dx + dy * dy < SLOP * SLOP then return end

		press.moved = true
		push(m.def.id, "move")
		B.Fade(true)
	end

	EM.MoveTo(m.def.id, press.l + dx, press.t + dy)
end

local function onDown(m, button)
	if button ~= "LeftButton" then return end

	local cx, cy = cursor()
	local l, t = elementRect(m.def)
	S.press = { cx = cx, cy = cy, l = l, t = t, moved = false, m = m }
	EM.Select(m.def.id)
	m:SetScript("OnUpdate", onUpdate)
end

local function onUp(m)
	m:SetScript("OnUpdate", nil)
	if not S.press then return end

	S.press = nil
	B.Fade(false)
	-- Linked boxes skipped their sync while the wheel was dragged.
	EM.RefreshAll()
	notify()
end

-- The grid's layer takes every touch and hands on those with no grid button under them: the smallest box there. True when there is one.
function EM.PressAt(x, y)
	local top
	for _, m in pairs(S.movers) do
		local _, _, _, left, down = m:GetPoint(1)
		local over = m:IsShown() and x >= left and x <= left + m:GetWidth() and y >= -down and y <= m:GetHeight() - down
		if over and (not top or m.level > top.level) then top = m end
	end
	if top then onDown(top, "LeftButton") end

	return top ~= nil
end

function EM.Release() if S.press then onUp(S.press.m) end end

local function newMover(def)
	local m = CreateFrame("Frame", nil, UIParent)
	m.def = def
	m.sel = make("Frame", m, "NineSliceCodeTemplate")
	m.sel:SetAllPoints()
	m.sel.SetKit = function(self, kit)
		if self.kit == kit then return end

		self.kit = kit
		if NineSliceUtil and NineSliceUtil.ApplyLayout then NineSliceUtil.ApplyLayout(self, SELECTION_LAYOUT, kit) end
	end
	m.hov = make("Frame", m, "NineSliceCodeTemplate")
	m.hov:SetAllPoints()
	m.hov:SetAlpha(0.4)
	m.hov:Hide()
	if NineSliceUtil and NineSliceUtil.ApplyLayout then NineSliceUtil.ApplyLayout(m.hov, SELECTION_LAYOUT, KIT_IDLE) end
	if m.hov.SetBlendMode then m.hov:SetBlendMode("ADD") end
	m.label = m:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	m.label:SetPoint("CENTER")
	m.label:SetMaxLines(2)
	m:SetScript("OnEnter", function(self) self.hov:Show() end)
	m:SetScript("OnLeave", function(self) self.hov:Hide() end)
	m:SetScript("OnMouseDown", onDown)
	m:SetScript("OnMouseUp", onUp)

	return m
end

-- No box: the grid's own buttons are moved in its view, and it leaves out what this character never has. With the Action bars switch off
-- the wheel's buttons are not there either.
local function noBox(id)
	local has = ns.Grid.Has(id)
	return gridView() ~= nil and (has or not ns.Grid.Used(id)) or has and id ~= "bags" and not ns.Grid.Bars()
end

function EM.RefreshAll()
	if not S.open then return end

	for _, def in ipairs(ns.Elements()) do
		local m = S.movers[def.id]
		if shownInEdit(def) and not noBox(def.id) then
			if not m then
				m = newMover(def)
				S.movers[def.id] = m
			end
			m.def = def
			m:Show()
			syncMover(def)
		elseif m then
			m:Hide()
		end
	end
	for id, m in pairs(S.movers) do
		if not defOf(id) then
			m:SetScript("OnUpdate", nil)
			m:Hide()
			S.movers[id] = nil
		end
	end
	restack()
	if S.selected and not defOf(S.selected) then EM.Deselect() end
end

-- Selection and the row -------------------------------------------------------------------------------------------------

function EM.Select(id)
	S.selected = id
	if gridView() then gridView().Clear() end
	restack()
	notify()
end

function EM.Deselect()
	S.selected = nil
	restack()
	notify()
end

function EM.Selected() return S.open and S.selected and defOf(S.selected) or nil end

local function snapPct(v) return math.floor(v / 5 + 0.5) * 5 end

-- Whole percents: 0.6 * 100 is 60.000000000000007 in floating point.
function EM.ScaleRange(def) return math.floor((def.minScale or 0.5) * 100 + 0.5), math.floor((def.maxScale or 2) * 100 + 0.5) end

-- What the row's size shows: the scale, or the element's own setting.
function EM.Percent(def)
	local setting = def.setting
	if setting then return snapPct((tonumber(ns.Get(setting.key)) or 0) * 100) end

	return snapPct((ns.Place(def.id).scale or 1) * 100)
end

-- Per-element edits, from the row or the hub page. pct is clamped to the element's range on the 5% grid.
function EM.SetScale(id, pct)
	local def = defOf(id)
	if not (S.open and def) then return end
	-- def.setting = { key, label }: the size is that setting in percent (0 = off), stored like the option checkbox.
	if def.setting then return ns.Set(def.setting.key, math.max(0, math.min(100, snapPct(pct))) / 100) end

	local minS, maxS = EM.ScaleRange(def)
	push(id, "scale")
	local place = ns.Place(id)
	place.scale = math.max(minS, math.min(maxS, snapPct(pct))) / 100
	ns.SetPlace(id, place)
	syncMover(def, true)
	notify()
end

function EM.SetVisible(id, on)
	local def = defOf(id)
	if not (S.open and def) then return end

	push(id, "visible")
	local place = ns.Place(id)
	place.visible = on and true or false
	ns.SetPlace(id, place)
	syncMover(def)
	notify()
end

function EM.Reset(id)
	local def = defOf(id)
	if not (S.open and def) then return end

	push(id, "reset")
	setRaw(id, nil)
	-- def.resets: settings that belong to the element alone, back to their defaults with its place.
	for _, key in ipairs(def.resets or {}) do ns.Set(key, ns.DEFAULTS[key]) end
	syncMover(def, true)
	notify()
end

function EM.Remove(id)
	local index = S.open and id and id:match("^quick:(%d+)$")
	if not index or not ns.RemoveQuick then return end

	local i, n = tonumber(index), 0
	while defOf("quick:" .. (n + 1)) do n = n + 1 end
	if not ns.RemoveQuick(i) then return end

	-- The button count and the actions change at once and stay; the saved places renumber with them, so Cancel, Undo and
	-- Exit's revert put each remaining button back where it was, not where the removed one was.
	local snapshot = S.snapshot
	for j = i, n - 1 do snapshot["quick:" .. j] = snapshot["quick:" .. (j + 1)] end
	snapshot["quick:" .. n] = nil
	for k = #S.undo, 1, -1 do
		local j = tonumber(S.undo[k].id:match("^quick:(%d+)$"))
		if j == i then table.remove(S.undo, k) elseif j and j > i then S.undo[k].id = "quick:" .. (j - 1) end
	end
	S.structural, S.dirty = true, true
	EM.Deselect()
	EM.RefreshAll()
	notify()
end

-- A flag in the element's place, a layout edit.
local function setFlag(def, flag, on)
	push(def.id, "option")
	local place = ns.Place(def.id)
	place[flag] = on and true or nil
	ns.SetPlace(def.id, place)
	syncMover(def, true)
	notify()
end

-- def.shape: the element can be square; round by default.
function EM.SetSquare(id, on)
	local def = defOf(id)
	if S.open and def and def.shape and not ns.Place(id).square == on then setFlag(def, "square", on) end
end

-- An element's own setting (def.option = { key, label }), e.g. the stick's lock: the same ns.Set the hub uses, applied at once,
-- outside Undo / Cancel like any setting. def.option = { place, label } is a flag in the element's place instead, a layout edit.
function EM.SetOption(id, on)
	local def = defOf(id)
	if not (S.open and def and def.option) then return end

	local flag = def.option.place
	if not flag then return ns.Set(def.option.key, on and true or false) end

	setFlag(def, flag, on)
end

-- The wheel's part of the bar and of the row (EditBar.lua).
local function barParts(bar)
	local look = B.look
	ui.exit = look.button(bar, "Exit", function() EM.Exit() end)
	return { ui.exit, look.WIDE, look.text(bar, "Tap a button", "GameFontNormal") }
end

local function buildOwn()
	local look, row = B.look, B.row
	ui.own = {
		shape = look.shapes(row, function(shape) EM.SetSquare(S.selected, shape == "square") end),
		visible = look.button(row, "Visible", function() local id = S.selected EM.SetVisible(id, ns.Place(id).visible == false) end),
		option = look.button(row, "", function() EM.SetOption(S.selected, not optionOn(EM.Selected())) end),
		reset = look.button(row, "Reset position", function() EM.Reset(S.selected) end),
		note = look.text(row, "", "GameFontDisableSmall"),
	}
	for _, it in pairs(ui.own) do it:Hide() end
end

-- Lines and root ------------------------------------------------------------------------------------------------------------

local function gridSpacing() return ns.Session() and GRID_TOUCH or GRID_DESKTOP end

local function pixel()
	local scale = UIParent:GetEffectiveScale()

	return scale > 0 and 1 / scale or 1
end

local function acquire(index)
	local line = S.lines[index]
	if not line then
		line = ui.grid:CreateLine(nil, "ARTWORK")
		S.lines[index] = line
	end

	return line
end

local function placeLine(line, color, vertical, offset, thick)
	line:SetColorTexture(color[1], color[2], color[3], color[4])
	line:SetThickness(thick * pixel())
	line:ClearAllPoints()
	line:SetStartPoint(vertical and "TOP" or "LEFT", ui.grid, vertical and offset or 0, vertical and 0 or offset)
	line:SetEndPoint(vertical and "BOTTOM" or "RIGHT", ui.grid, vertical and offset or 0, vertical and 0 or offset)
	line:Show()
end

function EM.LayoutGrid()
	if not ui then return end

	local W, H = ns.Screen()
	local step, used = gridSpacing(), 0
	local function add(color, vertical, offset, thick)
		used = used + 1
		placeLine(acquire(used), color, vertical, offset, thick)
	end

	-- The button grid has its own lines (GridEdit.lua).
	if gridView() then
		W, H = 0, 0
	else
		add(LINE_CENTER, true, 0, 1.5)
		add(LINE_CENTER, false, 0, 1.5)
	end
	for i = 1, math.floor(W / step / 2) do
		local color = i % 4 == 0 and LINE_MAJOR or LINE_MINOR
		add(color, true, i * step, 1)
		add(color, true, -i * step, 1)
	end
	for i = 1, math.floor(H / step / 2) do
		local color = i % 4 == 0 and LINE_MAJOR or LINE_MINOR
		add(color, false, i * step, 1)
		add(color, false, -i * step, 1)
	end
	for i = used + 1, #S.lines do S.lines[i]:Hide() end
end

function EM.Nudge(step)
	local id = S.selected
	local l, t = elementRect(defOf(id))
	push(id, "nudge")
	EM.MoveTo(id, l + step[1], t + step[2])
end

local function onKey(bar, key)
	local grid, handled = gridView(), true
	local step = (key == "LEFT" and { -1, 0 }) or (key == "RIGHT" and { 1, 0 }) or (key == "UP" and { 0, -1 }) or (key == "DOWN" and { 0, 1 })
	if grid and not S.selected and grid.Key(key) then
		handled = true
	elseif key == "ESCAPE" then
		if S.selected then EM.Deselect() else EM.Exit() end
	elseif key == "Z" and IsControlKeyDown() then
		EM.Undo()
	elseif step and S.selected then
		EM.Nudge(step)
	else
		handled = false
	end
	bar:SetPropagateKeyboardInput(not handled)
end

local function build()
	if ui then return end

	ui = {}
	local root = CreateFrame("Frame", "ForeverywhereTouchEditRoot", UIParent)
	root:SetAllPoints()
	root:SetFrameStrata("BACKGROUND")
	root:EnableMouse(true)
	root:SetScript("OnMouseDown", function() EM.Deselect() end)
	root:Hide()
	local dim = root:CreateTexture(nil, "BACKGROUND")
	dim:SetAllPoints()
	dim:SetColorTexture(0, 0, 0, 0.25)
	ui.root = root
	ui.grid = CreateFrame("Frame", nil, root)
	ui.grid:SetAllPoints()
	ui.grid:SetFrameLevel(root:GetFrameLevel() + 1)

	B.Build({ wheel = barParts, grid = ns.GridEdit and ns.GridEdit.Parts })
	B.bar:SetScript("OnKeyDown", onKey)
	buildOwn()
end

-- Session --------------------------------------------------------------------------------------------------------------------

function EM.IsOpen() return S.open and true or false end

local function close()
	S.open, S.press, S.selected = false, nil, nil
	if ui then
		ui.root:Hide()
		B.Show()
	end
	if ns.GridEdit then ns.GridEdit.Show(false) end
	for _, m in pairs(S.movers) do
		m:SetScript("OnUpdate", nil)
		m:Hide()
	end
	ns.SetEditing(false)
	ns.Fire("FWT_EDIT", false)
end

local function revert()
	local snapshot = S.snapshot or {}
	for id in pairs(ns.char.layout) do
		if not snapshot[id] then
			ns.Dirty(true)
			ns.char.layout[id] = nil
			ns.Fire("FWT_LAYOUT", id)
		end
	end
	for id, place in pairs(snapshot) do ns.SetPlace(id, place) end
	if S.gridDirty then ns.GridEdit.Restore(S.gridBefore) end
end

local function begin()
	S.open, S.undo, S.dirty, S.trimmed, S.structural, S.press = true, {}, false, false, false, nil
	S.snapshot = snapshotLayout()
	S.gridDirty, S.gridBefore = false, ns.GridEdit and ns.GridEdit.State()
end

local function stop()
	revert()
	S.snapshot = nil
	close()
end

-- The draft's grid counts while the grid it was made from is still the saved one.
local function seal(draft) if draft and draft.grid then draft.gridBase = ns.GridEdit.Base() end end

-- Shows the view of the active layout.
function syncView()
	local grid = gridView()
	B.Show(grid and "grid" or "wheel")
	EM.Deselect()
	if ns.GridEdit then ns.GridEdit.Show(grid ~= nil) end
	B.Fit()
	EM.LayoutGrid()
	EM.RefreshAll()
	notify()
end

-- Wheel | Grid. The switch is a change like any other: Undo and Cancel take it back.
function EM.SetView(mode)
	if not S.open or (mode == "grid") == ns.Grid.On() then return end

	local before = ns.GridEdit.State()
	local ok, why = ns.Grid.SetMode(mode)
	if not ok then return ns.Print(why) end

	EM.PushGrid(before)
	syncView()
end

local function leave(back) if back then back() elseif ns.Hub then ns.Hub.Open("layout") end end

-- Edit Mode replaces the settings hub on screen. back runs on Exit in place of reopening the hub's Layout page.
function EM.Enter(back)
	if S.open or not ns.char then return end
	if InCombatLockdown() then return ns.Print(COMBAT_MSG) end

	S.back = back
	build()
	B.Fit()
	begin()
	S.selected = nil
	-- A draft without base is a whole-layout copy from before .49: it would put back places changed since, so it goes.
	local draft = ns.char.draft
	if type(draft) == "table" and type(draft.layout) == "table" and type(draft.base) == "table" then
		for id, place in pairs(draft.layout) do
			if samePlace(ns.char.layout[id] or false, draft.base[id]) then
				setRaw(id, place or nil)
				S.dirty, S.structural = true, true
			end
		end
		if draft.grid and ns.GridEdit and draft.gridBase == ns.GridEdit.Base() then
			ns.GridEdit.Restore(draft.grid)
			S.dirty, S.structural, S.gridDirty = true, true, true
		end
	end
	dropDraft()
	if ns.Hub then ns.Hub.Close() end
	ui.root:Show()
	ns.SetEditing(true)
	ns.Fire("FWT_EDIT", true)
	syncView()
end

-- Unsaved work becomes the draft the next Enter resumes; the hub comes back on the Layout page, or Enter's back runs. True
-- when a draft was kept.
function EM.Exit()
	if not S.open then return false end

	local kept, back = S.dirty and draftOf() or nil, S.back
	if kept or ns.char.draft then ns.Dirty(true) end
	ns.char.draft = kept
	stop()
	seal(kept)
	if kept then ns.Print(DRAFT_MSG) end
	leave(back)

	return kept and true or false
end

local function writeIndex()
	if not ns.db then return end

	local realm, name = GetRealmName(), UnitName("player")
	if type(ns.db.layouts) ~= "table" then ns.db.layouts = {} end
	local _, class = UnitClass("player")
	ns.db.layouts[realm .. "-" .. name] = { name = name, realm = realm, class = class, level = UnitLevel("player"), layout = snapshotLayout() }
end

-- Elements with onSave (the Android keys) hand a changed place to their module, a linked one also when its anchor moved.
-- Returns their names. The shape is the addon's alone.
local function handOff()
	local names, snapshot = {}, S.snapshot or {}
	local function spot(place)
		local out = copy(place)
		out.square = nil
		return out
	end
	local layout = ns.char.layout
	for _, def in ipairs(ns.Elements()) do
		local moved = not samePlace(spot(snapshot[def.id] or def.default), spot(ns.Place(def.id))) or def.link and not samePlace(snapshot[def.link], layout[def.link])
		if def.onSave and moved then
			def.onSave(ns.Place(def.id))
			names[#names + 1] = def.name or def.id
		end
	end

	return names
end

function EM.ReloadText(names)
	if #names == 1 then return ("Reload UI to apply the new %s position?"):format(names[1]) end

	return ("Reload UI to apply the new %s positions?"):format(table.concat(names, " and "))
end

function EM.Save()
	if not S.open then return end
	local grid = gridView()
	if not grid and ns.Wheel and ns.Wheel.HitAreas and ns.Wheel.Shown() then
		local _, overlap = ns.Wheel.HitAreas(ns.Wheel.GEO, ns.Place("wheel").scale or 1)
		if overlap then return ns.Print(overlap) end
	end

	local moved = handOff()
	dropDraft()
	writeIndex()
	-- The grid's view closes.
	if grid then
		S.snapshot = nil
		close()
		leave(S.back)
	else
		begin()
		notify()
	end
	-- The app reads the keys from SavedVariables, which the client writes only on a reload or logout.
	if #moved > 0 then ns.Confirm(EM.ReloadText(moved), ReloadUI, RELOADUI or "Reload UI", CANCEL) end
end

function EM.Discard()
	if not S.open then return end

	local grid = gridView()
	if grid then
		stop()
		return leave(S.back)
	end

	revert()
	begin()
	syncView()
end

function EM.Cancel()
	if not S.open then return end
	if S.dirty then return ns.Confirm("Discard changes?", EM.Discard) end

	EM.Discard()
end

function EM.Toggle()
	if S.open then return EM.Exit() end

	EM.Enter()
end

-- Combat during a session: the work so far becomes the draft, the saved layout comes back (applied after combat).
ns.Listen("PLAYER_REGEN_DISABLED", function()
	if not S.open then return end

	if ns.GridEdit then ns.GridEdit.EndDrag() end
	-- An untouched session leaves no draft.
	if S.dirty then ns.char.draft = draftOf() end
	if ns.char.draft then ns.Dirty(true) end
	S.resume = true
	stop()
	seal(ns.char.draft)
end)

ns.Listen("PLAYER_REGEN_ENABLED", function()
	if not S.resume then return end

	S.resume = false
	ns.Print("Resume editing: /ftui edit")
end)

ns.Listen("FWT_LAYOUT", function(id)
	if not S.open or S.press or noBox(id) then return end

	-- Quick buttons come and go outside Edit Mode too (a spell dropped on the screen, the Buttons page).
	local def = defOf(id)
	if def and S.movers[id] then return syncMover(def) end

	EM.RefreshAll()
end)

ns.Listen("FWT_SCREEN", function()
	if not S.open then return end

	B.Fit()
	EM.LayoutGrid()
	EM.RefreshAll()
end)

-- The hub and /ftui change the same settings.
ns.Listen("FWT_SETTING", function(key)
	if key == "wheel" then EM.RefreshAll() end
	local def = EM.Selected()
	if def and (def.option and def.option.key == key or def.setting and def.setting.key == key) then notify() end
end)
ns.Listen("FWT_ENABLED", function(on) if not on and S.open then stop() end end)

-- One layout per character: the account index written on Save, for "Copy from character" and "Reset" in the options. ------------

function EM.Characters()
	local out = {}
	local layouts = ns.db and ns.db.layouts
	if type(layouts) ~= "table" then return out end

	local me = GetRealmName() .. "-" .. UnitName("player")
	for key, entry in pairs(layouts) do
		if key ~= me and type(entry.layout) == "table" and next(entry.layout) then out[#out + 1] = { key = key, name = entry.name, realm = entry.realm, class = entry.class, level = entry.level } end
	end
	table.sort(out, function(a, b) return a.key < b.key end)

	return out
end

-- The Android keys are account-wide (Buttons.lua): a character copy leaves them alone; Reset brings them home.
local function accountWide(id)
	local def = defOf(id)
	return def and def.onSave and true or false
end

local function replaceLayout(layout)
	local old = ns.char.layout
	for id in pairs(old) do
		if not layout[id] and not accountWide(id) then
			old[id] = nil
			ns.Fire("FWT_LAYOUT", id)
		end
	end
	for id, place in pairs(layout) do
		local def = defOf(id)
		local out = copy(place)
		if def and out.scale then out.scale = math.max(def.minScale or 0.5, math.min(def.maxScale or 2, out.scale)) end
		if not accountWide(id) then ns.SetPlace(id, out) end
	end
	dropDraft()
	writeIndex()
end

-- Reset also brings the account-wide keys home: their default place goes to the module (and so to the app) once.
function EM.ResetAll()
	if S.open or not ns.char then return end
	if InCombatLockdown() then return ns.Print(COMBAT_MSG) end

	replaceLayout({})
	for _, def in ipairs(ns.Elements()) do
		if def.onSave then
			setRaw(def.id, nil)
			def.onSave(ns.Place(def.id))
		end
	end
end

function EM.CopyFrom(key)
	if S.open or not ns.char then return end
	if InCombatLockdown() then return ns.Print(COMBAT_MSG) end

	local entry = ns.db and ns.db.layouts and ns.db.layouts[key]
	if entry and type(entry.layout) == "table" then replaceLayout(entry.layout) end
end

SLASH_FWTEDIT1 = "/ftedit"
SlashCmdList.FWTEDIT = function()
	if ns.Hub then return ns.Hub.Open("layout") end

	EM.Toggle()
end
