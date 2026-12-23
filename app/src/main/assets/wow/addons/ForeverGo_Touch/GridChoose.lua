local ns = ForeverGoUI
if not (ns and ns.GridEdit and ns.Actions and ns.Book) then return end
-- The grid editor's Choose window: removed buttons first, then the spellbook's pages (Book.Pages). Opened by a tap on an empty cell or
-- by Change on a spell or quick button. The list takes the finger itself: a tap picks the cell under it, a drag scrolls.
local EM, Grid, Bar, GE = ns.EditMode, ns.Grid, ns.Grid.Bar, ns.GridEdit
local look = GE.look
-- dp
local X, Y, W, H, PAD, HEAD, TAB, COLS, CELL, ICON, SLOP = 20, 82, 270, 267, 6, 24, 24, 6, 42, 30, 8
local FULL = "No room for another quick button"

local window, list, content
local cells, tabs, pages, items = {}, {}, {}, {}
local current, at, press

-- Buttons the player removed. An empty spell button is not among them: a spell put on an empty place brings it back.
local function removed()
	local out = {}
	for id in pairs(Grid.Data().hidden) do
		if not id:match("^s%d") and Grid.Present(id) then out[#out + 1] = { gone = id, name = GE.NameOf(id) } end
	end
	table.sort(out, function(a, b) return a.gone < b.gone end)
	return out
end

local function newCell()
	local c = CreateFrame("Frame", nil, content)
	c:SetSize(ns.Dp(CELL), ns.Dp(CELL))
	c.icon = c:CreateTexture(nil, "ARTWORK")
	c.icon:SetSize(ns.Dp(ICON), ns.Dp(ICON))
	c.icon:SetPoint("TOP", 0, -ns.Dp(1))
	c.back = c:CreateTexture(nil, "BACKGROUND")
	c.back:SetColorTexture(look.EDGE[1], look.EDGE[2], look.EDGE[3], 1)
	c.back:SetPoint("TOPLEFT", c.icon, "TOPLEFT", -1, 1)
	c.back:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", 1, -1)
	c.short = look.text(c, "", "GameFontNormalLarge")
	c.short:SetPoint("CENTER", c.icon)
	c.rank = look.text(c, "", "NumberFontNormal")
	c.rank:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", -1, 1)
	c.label = look.text(c, "", "GameFontHighlightSmall")
	c.label:SetPoint("TOP", c.icon, "BOTTOM", 0, -1)
	c.label:SetWidth(ns.Dp(CELL - 2))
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
		c:SetPoint("TOPLEFT", (i - 1) % COLS * ns.Dp(CELL), -math.floor((i - 1) / COLS) * ns.Dp(CELL))
		c.icon:SetTexCoord(0, 1, 0, 1)
		if entry.gone then GE.PaintIcon(c.icon, entry.gone) else c.icon:SetTexture(entry.icon) c.icon:Show() end
		c.short:SetText(entry.gone and GE.STANDINS[entry.gone] or "")
		c.rank:SetText(entry.max and ns.Book.Strings().max or entry.rank or "")
		c.label:SetText(entry.name or "")
		c:Show()
	end
	for i = #items + 1, #cells do cells[i]:Hide() end
	content:SetHeight(math.max(1, math.ceil(#items / COLS) * ns.Dp(CELL)))
	list:SetVerticalScroll(0)
	for i, p in ipairs(pages) do
		local tab = tabs[i]
		if not tab then
			tab = look.button(window, "", function() current = tab.page paint() end, TAB)
			tab.icon = tab:CreateTexture(nil, "ARTWORK")
			tab.icon:SetPoint("TOPLEFT", ns.Dp(2), -ns.Dp(2))
			tab.icon:SetPoint("BOTTOMRIGHT", -ns.Dp(2), ns.Dp(2))
			tab:SetPoint("TOPLEFT", ns.Dp(PAD + (i - 1) * (TAB + 3)), -ns.Dp(PAD + HEAD))
			tabs[i] = tab
		end
		tab.page = p.id
		tab.icon:SetTexture(p.icon)
		tab:Set(p.id == current)
		tab:Show()
	end
	for i = #pages + 1, #tabs do tabs[i]:Hide() end
end

-- A spell for a cell: a removed spell button comes back there, else a quick button is made. Both start as a normal button around it.
local function onCell(entry)
	local now = Grid.Live()
	local box = Grid.Spot(now.set, at.cell, now.m)
	local id
	for i = 1, Grid.PerPage() do
		if Grid.Data().hidden["s" .. i] and not Bar.Entry(Bar.Ap(), i) then
			id = "s" .. i
			break
		end
	end
	GE.Edit(true, function(grid)
		if not id then
			local i = ns.AddQuick(entry, nil, Grid.Pin(box, now.m))
			id = i and "q" .. i
			if not i then ns.Print(FULL) end
			return
		end
		grid.hidden[id], grid.items[id] = nil, Grid.Pin(box, now.m)
		Bar.SetEntry(Bar.Ap(), tonumber(id:sub(2)), entry)
	end)
	return id
end

local function bringBack(id)
	local now, p = Grid.Live(), Grid.Data().items[id]
	local box = Grid.Nearest(now.set, { c = at.cell.c + 0.5 - p[5] / 2, r = at.cell.r + 0.5 - p[6] / 2, w = p[5], h = p[6] }, now.m, id)
	if not box then return end

	GE.Edit(true, function(grid) grid.hidden[id], grid.items[id] = nil, Grid.Pin(box, now.m, p[7]) end)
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
		if kind == "s" then GE.Edit(false, function() Bar.SetEntry(Bar.Ap(), tonumber(i), entry) end)
		elseif kind == "q" then GE.Edit(false, function() ns.Buttons.SetQuick(tonumber(i), entry) end)
		else id = onCell(entry) end
	end
	GE.CloseChoose()
	GE.Select(id or nil)
end

local function scrollTo(y) list:SetVerticalScroll(math.max(0, math.min(y, content:GetHeight() - list:GetHeight()))) end

local function build()
	window = look.panel(GE.ui.layer, "ForeverywhereTouchGridChoose")
	window:SetFrameLevel(140)
	local title = look.text(window, "Choose", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -ns.Dp(PAD + 4))
	local close = look.button(window, "×", function() GE.CloseChoose() end, TAB)
	close:SetPoint("TOPRIGHT", -ns.Dp(PAD), -ns.Dp(PAD - 1))
	list = CreateFrame("ScrollFrame", nil, window)
	list:SetPoint("TOPLEFT", ns.Dp(PAD), -ns.Dp(PAD + HEAD + TAB + 5))
	list:EnableMouse(true)
	content = CreateFrame("Frame", nil, list)
	content:SetWidth(COLS * ns.Dp(CELL))
	list:SetScrollChild(content)
	list:SetScript("OnMouseDown", function()
		local x, y = EM.Cursor()
		press = { x = x, y = y, from = list:GetVerticalScroll() }
	end)
	list:SetScript("OnUpdate", function()
		if not press then return end

		local _, y = EM.Cursor()
		press.moved = press.moved or math.abs(y - press.y) > SLOP
		if press.moved then scrollTo(press.from + press.y - y) end
	end)
	list:SetScript("OnMouseUp", function()
		local was = press
		press = nil
		if not was or was.moved then return end

		local _, sh = ns.Screen()
		local x, y = was.x - list:GetLeft(), was.y - (sh - list:GetTop()) + list:GetVerticalScroll()
		local col = math.floor(x / ns.Dp(CELL))
		local item = col >= 0 and col < COLS and items[math.floor(y / ns.Dp(CELL)) * COLS + col + 1]
		if item then choose(item) end
	end)
end

local function open(where)
	if not window then build() end

	at = where
	pages = ns.Book.Pages(ns.Actions.Load())
	local _, sh = ns.Screen()
	local h = math.min(ns.Dp(H), sh - ns.Dp(Y + 8))
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", ns.Cutout() + ns.Dp(X), -ns.Dp(Y))
	window:SetSize(ns.Dp(W), h)
	list:SetSize(COLS * ns.Dp(CELL), h - ns.Dp(2 * PAD + HEAD + TAB + 5))
	window:Show()
	paint()
end

function GE.OpenCell(cell)
	open({ cell = cell })
	GE.MarkCells(1, Grid.Spot(Grid.Live().set, cell, Grid.Live().m))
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
