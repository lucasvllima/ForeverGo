local ns = ForeverGoUI
if not (ns and ns.app) then return end
-- Edit Mode's bar and the row of the selected button, one of each for both views (the wheel: EditMode.lua, the grid: GridEdit.lua), and
-- the look they are made of. Each view adds its own parts; Undo, Cancel and Save stand on the same spot in both.
local Slot = ns.Slot
local B = { drop = 0 }
ns.EditBar = B

-- dp
local ROW, PAD, SPACE, WIDE, TOP, RIM = 23.5, 4, 4, 9, 6, 1
local GOLD, EDGE, FILL, OFF, RED = { 1, 0.82, 0 }, { 0.49, 0.42, 0.35 }, { 0.02, 0.02, 0.02 }, { 0.47, 0.44, 0.42 }, { 0.45, 0.05, 0.04 }
local ROUND_FILE = [[Interface\CharacterFrame\TempPortraitAlphaMask]]
-- Over the movers and the grid's layer (HIGH, from 20 up).
local LEVEL = 100

local bar, row, unit

-- Built once, in dp: on another screen (the phone was folded) bar, row and pop keep their size by scale, and every size inside
-- them stays in the unit they were built with.
local function dp(v) return v * (unit or ns.Dp(1)) end
local function grown() return unit and ns.Dp(1) / unit or 1 end
B.dp, B.Scale = dp, grown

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
	return t
end

local function text(parent, value, font)
	local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightLarge")
	t:SetText(value)
	return t
end

-- Four lines around a frame, thick in dp.
local function outline(parent, thick)
	local out, d = {}, ns.Dp(thick)
	for i, at in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
		local e = parent:CreateTexture(nil, "ARTWORK")
		e:SetPoint(at[1]) e:SetPoint(at[2])
		if i < 3 then e:SetHeight(d) else e:SetWidth(d) end
		out[i] = e
	end
	out.Color = function(...) for _, e in ipairs(out) do e:SetColorTexture(...) end end
	return out
end

-- Black with a bronze edge; gold while on. width nil: as wide as its text.
local function newButton(parent, label, onClick, width)
	local b = CreateFrame("Button", nil, parent)
	b.edge, b.fill, b.color = fill(b, "BACKGROUND", EDGE), fill(b, "BORDER", FILL, 1, dp(RIM)), FILL
	b.label = text(b, label, "GameFontNormalLarge")
	b.label:SetPoint("CENTER")
	b:SetSize(width and dp(width) or b.label:GetStringWidth() + 2 * dp(8), dp(ROW))
	b:SetScript("OnClick", onClick)
	b.Set = function(self, on, enabled)
		local rim, ink = on and GOLD or EDGE, enabled == false and OFF or GOLD
		local back = on and { 0.17, 0.13, 0.03 } or enabled == false and FILL or self.color
		self.edge:SetColorTexture(rim[1], rim[2], rim[3], enabled == false and 0.5 or 1)
		self.fill:SetColorTexture(back[1], back[2], back[3], 1)
		self.label:SetTextColor(ink[1], ink[2], ink[3])
		self:SetEnabled(enabled ~= false)
	end
	b:Set(false)

	return b
end

local function panel(parent, name)
	local f = CreateFrame("Frame", name, parent)
	fill(f, "BACKGROUND", EDGE)
	fill(f, "BORDER", FILL, 0.93, dp(RIM))
	f:EnableMouse(true)
	f:Hide()
	return f
end

-- Lays shown things out from the left on one line and returns the width used. A number is extra space (dp).
local function flow(parent, x, y, things)
	local more = 0
	for _, it in ipairs(things) do
		if type(it) == "number" then
			more = it
		elseif it:IsShown() then
			if x > dp(PAD) then x = x + dp(more) end
			more = SPACE
			it:ClearAllPoints()
			it:SetPoint("LEFT", parent, "TOPLEFT", x, -y)
			x = x + (it.GetStringWidth and it:GetStringWidth() or it:GetWidth())
		end
	end

	return x
end

-- Buttons side by side with one edge between them.
local function segments(parent, list)
	local seg, w = CreateFrame("Frame", nil, parent), 0
	seg.list = list
	for _, b in ipairs(list) do
		b:SetParent(seg)
		b:SetPoint("LEFT", seg, "LEFT", w, 0)
		w = w + b:GetWidth() - dp(RIM)
	end
	seg:SetSize(w + dp(RIM), dp(ROW))
	-- on: the number of the lit one, nil for none.
	seg.Light = function(_, on) for i, b in ipairs(list) do b:Set(i == on) end end
	return seg
end

local function shapes(parent, onPick)
	local function one(shape)
		local b = newButton(parent, "", function() onPick(shape) end, ROW)
		local round = shape == "round"
		local out = round and disc(b, "ARTWORK", GOLD, 1, 0) or b:CreateTexture(nil, "ARTWORK", nil, 0)
		local hole = round and disc(b, "ARTWORK", FILL, 1, 1) or b:CreateTexture(nil, "ARTWORK", nil, 1)
		if not round then
			out:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
			hole:SetColorTexture(FILL[1], FILL[2], FILL[3], 1)
		end
		for t, size in pairs({ [out] = dp(11), [hole] = dp(8.5) }) do t:SetSize(size, size) t:SetPoint("CENTER") end
		return b
	end
	return segments(parent, { one("round"), one("square") })
end

-- − value +
local function stepper(parent, name, onStep)
	local s = { less = newButton(parent, "−", function() onStep(-1) end, ROW), more = newButton(parent, "+", function() onStep(1) end, ROW) }
	s.name, s.value = name and text(parent, name), CreateFrame("Frame", nil, parent)
	s.value:SetSize(dp(32), dp(ROW))
	s.value.text = text(s.value, "")
	s.value.text:SetPoint("CENTER")
	s.Paint = function(value, less, more)
		s.value.text:SetText(value)
		s.less:Set(false, less)
		s.more:Set(false, more)
	end
	return s
end

B.look = { fill = fill, disc = disc, outline = outline, text = text, button = newButton, panel = panel, flow = flow, segments = segments, shapes = shapes, stepper = stepper,
	GOLD = GOLD, EDGE = EDGE, FILL = FILL, ROW = ROW, PAD = PAD, WIDE = WIDE, RIM = RIM }

-- frame: a button with a slot (Slot.Skin); its icon as it is now. Hidden when there is none.
function B.PaintIcon(to, frame)
	local slot = frame and rawget(frame, "fwtSlot")
	local icon = slot and slot.icon
	local atlas, file = icon and icon:GetAtlas(), icon and icon:GetTexture()
	to:SetShown((atlas or file) ~= nil)
	if atlas then to:SetAtlas(atlas) elseif file then to:SetTexture(file) to:SetTexCoord(icon:GetTexCoord()) end
end

-- Bar ----------------------------------------------------------------------------------------------------------------------------

local function placeBar()
	local _, H = ns.Screen()
	B.drop = math.max(0, math.min(H - ns.Dp(TOP + 3 * ROW + 6 * PAD), B.drop))
	bar:ClearAllPoints()
	bar:SetPoint("TOP", UIParent, "TOP", 0, (-ns.Dp(TOP) - B.drop) / grown())
end

function B.Fit()
	if not bar then return end

	local k = grown()
	for _, f in ipairs({ bar, row, B.pop }) do f:SetScale(k) end
	placeBar()
end

local function newGrip()
	local grip, grab = CreateFrame("Frame", nil, bar), nil
	grip:SetSize(dp(14), dp(ROW))
	for c = 0, 2 do
		for r = 0, 3 do
			local dot = disc(grip, "ARTWORK", EDGE)
			dot:SetSize(dp(2.4), dp(2.4))
			dot:SetPoint("CENTER", dp((c - 1) * 4.5), dp((r - 1.5) * 4.5))
		end
	end
	-- Down, to reach a button under the bar.
	local function slide()
		local _, y = ns.EditMode.Cursor()
		local _, H = ns.Screen()
		B.drop = math.max(0, math.min(H - ns.Dp(TOP + 3 * ROW + 6 * PAD), grab.drop + y - grab.y))
		placeBar()
	end
	bar:SetScript("OnMouseDown", function()
		local _, y = ns.EditMode.Cursor()
		grab = { y = y, drop = B.drop }
		bar:SetScript("OnUpdate", slide)
	end)
	bar:SetScript("OnMouseUp", function() bar:SetScript("OnUpdate", nil) end)
	return grip
end

local function buildRow()
	row = panel(UIParent, "ForeverywhereTouchEditRow")
	row:SetFrameStrata("HIGH")
	row:SetFrameLevel(LEVEL + 20)
	row:SetPoint("TOP", bar, "BOTTOM", 0, -dp(3))
	row.pic = CreateFrame("Frame", nil, row)
	row.pic:SetSize(dp(ROW), dp(ROW))
	row.pic.icon = Slot.Skin(row.pic).icon
	row.pic:EnableMouse(false)
	Slot.Size(row.pic, dp(ROW))
	row.title, row.label = text(row, ""), text(row, "", "GameFontNormal")
	row.size = stepper(row, nil, function(by) row.spec.Size(by) end)
	row.remove = newButton(row, _G.REMOVE or "Remove", function() row.spec.Remove() end)
	B.row = row
end

-- parts: { wheel = { ... }, grid = { ... } }, functions that make a view's own parts on the bar and return them in order.
function B.Build(parts)
	unit = ns.Dp(1)
	bar = panel(UIParent, "ForeverywhereTouchEditBar")
	B.bar = bar
	bar:SetFrameStrata("HIGH")
	bar:SetFrameLevel(LEVEL)
	local EM, y = ns.EditMode, dp(PAD + ROW / 2)
	bar.undo = newButton(bar, "Undo", function() EM.Undo() end)
	bar.cancel = newButton(bar, CANCEL or "Cancel", function() EM.Cancel() end)
	bar.save = newButton(bar, SAVE or "Save", function() EM.Save() end)
	bar.save.color = RED
	local grid = newButton(bar, "Grid", function() EM.SetView("grid") end)
	grid.mark = text(grid, "New", "GameFontGreenSmall")
	grid.label:ClearAllPoints()
	grid.label:SetPoint("LEFT", dp(8), 0)
	grid.mark:SetPoint("LEFT", grid.label, "RIGHT", dp(4), 0)
	grid:SetWidth(grid:GetWidth() + dp(4) + grid.mark:GetStringWidth())
	bar.switch = segments(bar, { newButton(bar, "Wheel", function() EM.SetView("wheel") end), grid })
	local left, wide = flow(bar, dp(PAD), y, { newGrip(), bar.switch }), 0
	bar.parts = {}
	for view, make in pairs(parts) do
		bar.parts[view] = make(bar)
		wide = math.max(wide, flow(bar, left, y, { WIDE, unpack(bar.parts[view]) }))
	end
	bar:SetSize(flow(bar, wide, y, { WIDE, bar.undo, WIDE, bar.cancel, bar.save }) + dp(PAD), dp(ROW + 2 * PAD))
	buildRow()
end

-- view: "wheel" or "grid"; nil closes it.
function B.Show(view)
	B.HideRow()
	B.Fade(false)
	bar:SetShown(view ~= nil)
	bar:EnableKeyboard(view ~= nil)
	if not view then B.drop = 0 return end

	for name, list in pairs(bar.parts) do
		for _, it in ipairs(list) do if type(it) ~= "number" then it:SetShown(name == view) end end
	end
	bar.switch:Light(view == "wheel" and 1 or 2)
	B.Fit()
end

-- A button under the bars can be reached and seen while one is dragged.
function B.Fade(on) for _, f in ipairs({ bar, row, B.pop }) do f:SetAlpha(on and 0.15 or 1) end end

function B.HideRow() if row then row:Hide() end end

-- The row of one button. spec: { frame (for its icon), square, name, label (in front of the size), size = { value, less, more }, Size, Remove,
-- parts = what comes after the size, made on B.row }.
function B.ShowRow(spec)
	local size, name = row.size, spec.name
	row.spec = spec
	for _, it in ipairs(row.items or {}) do if type(it) ~= "number" then it:Hide() end end
	row.items = { row.pic, row.title, WIDE, row.label, size.less, size.value, size.more, WIDE, unpack(spec.parts) }
	for _, it in ipairs(row.items) do if type(it) ~= "number" then it:Show() end end
	B.PaintIcon(row.pic.icon, spec.frame)
	Slot.Shape(row.pic, spec.square)
	row.pic:SetShown(row.pic.icon:IsShown())
	row.title:SetText(name)
	row.label:SetText(spec.label or "")
	row.label:SetShown(spec.label ~= nil)
	size.Paint(unpack(spec.size))
	row:SetSize(flow(row, dp(PAD), dp(PAD + ROW / 2), row.items) + dp(PAD), dp(ROW + 2 * PAD))
	row:Show()
end

ns.Listen("FWT_SCREEN", B.Fit)
