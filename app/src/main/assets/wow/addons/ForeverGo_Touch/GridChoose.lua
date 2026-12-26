local ns = ForeverGoUI
if not (ns and ns.GridEdit and ns.Actions and ns.Book) then return end
-- The grid editor's Choose window: removed buttons first, then the spellbook's pages (Book.Pages). Opened by a tap on an empty cell or
-- by Change on a spell or quick button. The list takes the finger itself: a tap picks the cell under it, a drag scrolls.
local EM, Grid, Bar, GE, B = ns.EditMode, ns.Grid, ns.Grid.Bar, ns.GridEdit, ns.EditBar
local look, dp = GE.look, B.dp
-- dp
local X, Y, W, H, PAD, HEAD, TAB, COLS, CELL, ICON, SLOP = 20, 82, 270, 267, 6, 24, 24, 6, 42, 30, 8

local window, list, content
local cells, tabs, pages, items = {}, {}, {}, {}
local current, at, press

-- Buttons the player removed. An empty spell button is not among them: a spell put on a free place brings one back.
local function removed()
	local out = {}
	for id in pairs(Grid.Data().hidden) do
		if not id:match("^s%d") and Grid.Present(id, Grid.Data()) then out[#out + 1] = { gone = id, name = GE.NameOf(id) } end
	end
	table.sort(out, function(a, b) return a.gone < b.gone end)
	return out
end

local function newCell()
	local c = CreateFrame("Frame", nil, content)
	c:SetSize(dp(CELL), dp(CELL))
	c.icon = c:CreateTexture(nil, "ARTWORK")
	c.icon:SetSize(dp(ICON), dp(ICON))
	c.icon:SetPoint("TOP", 0, -dp(1))
	c.back = c:CreateTexture(nil, "BACKGROUND")
	c.back:SetColorTexture(look.EDGE[1], look.EDGE[2], look.EDGE[3], 1)
	c.back:SetPoint("TOPLEFT", c.icon, "TOPLEFT", -1, 1)
	c.back:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", 1, -1)
	c.rank = look.text(c, "", "NumberFontNormal")
	c.rank:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", -1, 1)
	c.label = look.text(c, "", "GameFontHighlightSmall")
	c.label:SetPoint("TOP", c.icon, "BOTTOM", 0, -1)
	c.label:SetWidth(dp(CELL - 2))
	c.label:SetMaxLines(1)
	return c
end

local function paint()
	items = {}
	for _, entry in ipairs(at.id and {} or removed()) do items[#items + 1] = entry end
	local page = pages[1]
	for _, p in ipairs(pages) do if p.id == current then page = p end end
	current = page and page.id
	for _, section in ipairs(page and page.sections or {}) do
		for _, entry in ipairs(section.entries) do items[#items + 1] = entry end
	end
	for i, entry in ipairs(items) do
		local c = cells[i] or newCell()
		cells[i] = c
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", (i - 1) % COLS * dp(CELL), -math.floor((i - 1) / COLS) * dp(CELL))
		c.icon:SetTexCoord(0, 1, 0, 1)
		if entry.gone then B.PaintIcon(c.icon, Grid.Frame(entry.gone)) else c.icon:SetTexture(entry.icon) c.icon:Show() end
		c.rank:SetText(entry.max and ns.Book.Strings().max or entry.rank or "")
		c.label:SetText(entry.name or "")
		c:Show()
	end
	for i = #items + 1, #cells do cells[i]:Hide() end
	content:SetHeight(math.max(1, math.ceil(#items / COLS) * dp(CELL)))
	list:SetVerticalScroll(0)
	for i, p in ipairs(pages) do
		local tab = tabs[i]
		if not tab then
			tab = look.button(window, "", function() current = tab.page paint() end, TAB)
			tab.icon = tab:CreateTexture(nil, "ARTWORK")
			tab.icon:SetPoint("TOPLEFT", dp(2), -dp(2))
			tab.icon:SetPoint("BOTTOMRIGHT", -dp(2), dp(2))
			tab:SetPoint("TOPLEFT", dp(PAD + (i - 1) * (TAB + 3)), -dp(PAD + HEAD))
			tabs[i] = tab
		end
		tab.page = p.id
		tab.icon:SetTexture(p.icon)
		tab:Set(p.id == current)
		tab:Show()
	end
	for i = #pages + 1, #tabs do tabs[i]:Hide() end
end

local function bringBack(id)
	local now, p = Grid.Live(), Grid.Data().items[id]
	local box = Grid.Nearest(now.set, { c = at.cell.c + 0.5 - p[5] / 2, r = at.cell.r + 0.5 - p[6] / 2, w = p[5], h = p[6] }, now.m, id)
	if not box then return end

	GE.Edit(function(grid) grid.hidden[id], grid.items[id] = nil, Grid.Pin(box, now.m, p[7]) end)
	return id
end

local function choose(item)
	local id = at.id
	if item.gone then
		id = bringBack(item.gone)
	else
		local entry = ns.Slotless.FromBook(item)
		if not entry then return ns.Print("This action could not be placed.") end

		local kind, i = (id or ""):match("^(%a)(%d+)$")
		if kind == "s" then GE.Edit(function() Bar.SetEntry(Bar.Ap(), tonumber(i), entry) end)
		elseif kind == "q" then GE.Edit(function() ns.Buttons.SetQuick(tonumber(i), entry) end)
		else id = GE.AddSpell(at.box, entry) end
	end
	GE.CloseChoose()
	GE.Select(id or nil)
end

local function scrollTo(y) list:SetVerticalScroll(math.max(0, math.min(y, content:GetHeight() - list:GetHeight()))) end

local function build()
	window = look.panel(GE.ui.layer, "ForeverywhereTouchGridChoose")
	window:SetFrameLevel(140)
	local title = look.text(window, "Choose", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -dp(PAD + 4))
	local close = look.button(window, "×", function() GE.CloseChoose() end, TAB)
	close:SetPoint("TOPRIGHT", -dp(PAD), -dp(PAD - 1))
	list = CreateFrame("ScrollFrame", nil, window)
	list:SetPoint("TOPLEFT", dp(PAD), -dp(PAD + HEAD + TAB + 5))
	list:EnableMouse(true)
	content = CreateFrame("Frame", nil, list)
	content:SetWidth(COLS * dp(CELL))
	list:SetScrollChild(content)
	list:SetScript("OnMouseDown", function()
		local x, y = EM.Cursor()
		press = { x = x, y = y, from = list:GetVerticalScroll() }
	end)
	list:SetScript("OnUpdate", function()
		if not press then return end

		local _, y = EM.Cursor()
		press.moved = press.moved or math.abs(y - press.y) > SLOP
		if press.moved then scrollTo(press.from + (press.y - y) / B.Scale()) end
	end)
	list:SetScript("OnMouseUp", function()
		local was = press
		press = nil
		if not was or was.moved then return end

		local _, sh = ns.Screen()
		local k = B.Scale()
		local x, y = was.x / k - list:GetLeft(), was.y / k - (sh / k - list:GetTop()) + list:GetVerticalScroll()
		local col = math.floor(x / dp(CELL))
		local item = col >= 0 and col < COLS and items[math.floor(y / dp(CELL)) * COLS + col + 1]
		if item then choose(item) end
	end)
end

local function fit()
	local _, sh = ns.Screen()
	local k = B.Scale()
	local h = math.min(dp(H), (sh - ns.Dp(Y + 8)) / k)
	window:SetScale(k)
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", (ns.Cutout() + ns.Dp(X)) / k, -ns.Dp(Y) / k)
	window:SetSize(dp(W), h)
	list:SetSize(COLS * dp(CELL), h - dp(2 * PAD + HEAD + TAB + 5))
end

local function open(where)
	if not window then build() end

	at = where
	pages = ns.Book.Pages(ns.Actions.Load())
	fit()
	window:Show()
	paint()
end

ns.Listen("FWT_SCREEN", function()
	if not (window and window:IsShown()) then return end
	if at and at.box and not Grid.Inside(at.box, Grid.Live().m) then return GE.CloseChoose() end

	fit()
	if at and at.box then GE.MarkCells(1, at.box) end
end)

-- A tap at x, y on a free place.
function GE.OpenCell(x, y)
	local box = GE.FreeAt(x, y)
	if not box then return end

	open({ cell = Grid.CellAt(x, y), box = box })
	GE.MarkCells(1, box)
end

function GE.OpenChange(id) open({ id = id }) end

-- True when it was open: that tap or key does nothing else.
function GE.CloseChoose()
	if not (window and window:IsShown()) then return false end

	window:Hide()
	press = nil
	GE.Paint()
	return true
end
GE.choose = { cells = cells, tabs = tabs, items = function() return items end, window = function() return window end, list = function() return list end }
