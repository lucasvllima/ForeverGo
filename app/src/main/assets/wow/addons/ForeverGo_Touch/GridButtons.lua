local ns = ForeverGoUI
if not (ns and ns.app and ns.Wheel) then return end
-- The grid's 36 spell buttons and its page button, all made at load. Built like the wheel (Wheel.lua): a header whose page and
-- main bar states run a restricted snippet that puts the stored attributes on the buttons, in combat too.
-- The spells are the grid's own (ns.char.grid.sets, 12 to a set). Buttons 1-12 of page 1 follow the stance or form, so theirs is one of
-- sets 1-10, as on the wheel; SETS names all the others. A Bar "set" (what the wheel's Ap is to the spellbook) is page * 100 + the first
-- of the page's sets, because main bar page 5 is also a set of page 2.
-- A sticky button has one stored set (its home, where it was when it became sticky) for every page and stance. What its other sets hold stays
-- there for when it pages again. A vehicle or possessed creature still takes buttons 1-12 of page 1: its abilities have no other place.
local Wheel, Grid = ns.Wheel, ns.Grid
local BUTTONS, DOZEN, OWN_SETS, KEYS = Grid.BUTTONS, 12, 10, { "type", "spell", "item", "macro" }
local SETS = { { nil, 6, 21 }, { 5, 3, 22 }, { 23, 24, 25 }, { 26, 27, 28 } }
local STORED = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 21, 22, 23, 24, 25, 26, 27, 28 }

local Bar = { buttons = {}, dots = {}, page = 1 }
Grid.Bar = Bar

-- The active block of spell buttons.
function ns.SpellBar() return Grid.On() and Bar or Wheel end

-- "open" 1 (editing, the spellbook, something on the cursor): empty buttons take the finger too. Otherwise it goes through them to
-- the camera. An empty button keeps its place and only loses its mouse, so the "Target only" driver stays the one that hides it.
Bar.PAGE_SNIPPET = [[
local view = tonumber(self:GetAttribute("state-page")) or 1
local open = self:GetAttribute("open") == 1 and self:GetAttribute("state-combat") ~= "1"
local first, mine
for dozen = 1, 3 do
	local page = view == 1 and dozen == 1 and 1 or 0
	]] .. Wheel.SET_SNIPPET .. ([[

	if page == 0 then ap = self:GetAttribute("set" .. view .. "-" .. dozen) elseif ap > %d then own = false end
	for i = 1, %d do
		local at = (dozen - 1) * %d + i
		local b, key, kind = self:GetFrameRef("b" .. at), "s" .. (self:GetAttribute("home" .. at) or ap) .. "-" .. i .. "-", "action"
		if own then
			kind = self:GetAttribute(key .. "type")
			b:SetAttribute("action", nil)
			b:SetAttribute("type", kind)
			b:SetAttribute("spell", self:GetAttribute(key .. "spell"))
			b:SetAttribute("item", self:GetAttribute(key .. "item"))
			b:SetAttribute("macro", self:GetAttribute(key .. "macro"))
		else
			b:SetAttribute("spell", nil)
			b:SetAttribute("item", nil)
			b:SetAttribute("macro", nil)
			b:SetAttribute("type", "action")
			b:SetAttribute("action", (ap - 1) * %d + i)
		end
		b:EnableMouse(open or kind ~= nil)
	end
	if dozen == 1 then first, mine = ap, own end
end
self:SetAttribute("ap", first)
self:SetAttribute("own", mine and 1 or 0)
]]):format(OWN_SETS, DOZEN, DOZEN, DOZEN)

Bar.NEXT_SNIPPET = [[
local grid = self:GetFrameRef("wheel")
local page, n = tonumber(grid:GetAttribute("state-page")) or 1, tonumber(grid:GetAttribute("pages")) or 1
grid:SetAttribute("state-page", page % n + 1)
]]

-- A swipe to the left brings the next page, to the right the one before. Hold, then drag, lifts the button (GridEdit.lua); with
-- hold-to-move off a drag up or down does too. The press is the wheel's own snippet: hold and touch-down point.
Bar.DRAG_SNIPPET = [[
if IsModifiedClick("PICKUPACTION") then return end
local grid = self:GetFrameRef("wheel")
local x, y = grid:GetFrameRef("travel"):GetMousePosition()
local sx, sy, wasHeld = pressX, pressY, held
pressX, pressY, held = nil, nil, nil
if not (x and sx) or (x == sx and y == sy) then return false end
local mx, my = (x - sx) * (grid:GetAttribute("aspect") or 1), y - sy
local upright = abs(my) > abs(mx)
if wasHeld or (upright and grid:GetAttribute("holdMove") ~= 1) then
	local kind = self:GetAttribute("type")
	if grid:GetAttribute("lock") == 1 or PlayerInCombat() or not kind or kind == "action" then return false end
	grid:SetAttribute("lift", self:GetAttribute("fgindex"))
	return false
end
local n = tonumber(grid:GetAttribute("pages")) or 1
if upright or n < 2 then return false end
local page = tonumber(grid:GetAttribute("state-page")) or 1
grid:SetAttribute("state-page", mx < 0 and page % n + 1 or (page + n - 2) % n + 1)
return false
]]

local header = CreateFrame("Frame", "ForeverywhereTouchGrid", ns.Secure, "SecureHandlerStateTemplate")
header:SetAllPoints(UIParent)
header:Hide()
local travel = CreateFrame("Frame", nil, header, "SecureFrameTemplate")
travel:EnableMouse(false)
travel:SetAllPoints(UIParent)
header:SetFrameRef("travel", travel)
Bar.header = header

for i = 1, BUTTONS do
	local button = ns.Slotless.Make("ForeverywhereTouchGrid" .. i, header, function(_, entry) Bar.SetEntry(Bar.Ap(), i, entry) end, true)
	button.fwtIndex = i
	button:SetAttribute("fgindex", i)
	button.fwtTurn = Wheel.TurnParts(button)
	header:SetFrameRef("b" .. i, button)
	SecureHandlerSetFrameRef(button, "wheel", header)
	button:SetAttribute("_onmousedown", Wheel.PRESS_SNIPPET)
	-- The secure OnLeave wrapper runs only after a wrapped OnEnter.
	SecureHandlerWrapScript(button, "OnEnter", button, Wheel.DISARM_SNIPPET)
	SecureHandlerWrapScript(button, "OnLeave", button, Wheel.DISARM_SNIPPET)
	SecureHandlerWrapScript(button, "OnHide", button, Wheel.DISARM_SNIPPET)
	SecureHandlerWrapScript(button, "OnDragStart", button, Bar.DRAG_SNIPPET)
	Bar.buttons[i] = button
end

-- Page button: a black slot with one dot per page.
local pager = CreateFrame("Button", "ForeverywhereTouchGridPage", header, "SecureHandlerClickTemplate")
pager:RegisterForClicks("LeftButtonUp")
pager:SetFrameRef("wheel", header)
pager:SetAttribute("_onclick", Bar.NEXT_SNIPPET)
ns.Slot.Skin(pager)
ns.Slot.Empty(pager, true)
Bar.pager = pager

-- Dot centres as shares of the drawn size, per number of pages.
local SPOTS = { [2] = { { -0.18, 0 }, { 0.18, 0 } }, [3] = { { -0.23, 0 }, { 0, 0 }, { 0.23, 0 } }, [4] = { { -0.17, 0.17 }, { 0.17, 0.17 }, { -0.17, -0.17 }, { 0.17, -0.17 } } }
local PIP, PIP_ON, PIP_OFF_ALPHA = 0.16, 0.22, 0.55
local pips = {}
for p = 1, 4 do
	local color, pip, mask = Wheel.DOT_COLORS[p], pager:CreateTexture(nil, "OVERLAY", nil, 2), pager:CreateMaskTexture()
	pip:SetColorTexture(color[1], color[2], color[3], 1)
	mask:SetTexture([[Interface\CharacterFrame\TempPortraitAlphaMask]], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(pip)
	pip:AddMaskTexture(mask)
	pips[p] = pip
end

function Bar.PaintPager()
	local d, spots = rawget(pager, "fwtSlot").d, SPOTS[Grid.Pages()] or {}
	for p, pip in ipairs(pips) do
		local spot, on = spots[p], p == Bar.page
		pip:SetShown(spot ~= nil)
		if spot then
			local size = d * (on and PIP_ON or PIP)
			pip:SetSize(size, size)
			pip:ClearAllPoints()
			pip:SetPoint("CENTER", pager, "CENTER", spot[1] * d, spot[2] * d)
			pip:SetAlpha(on and 1 or PIP_OFF_ALPHA)
		end
	end
end

-- An empty button is invisible while playing, faint while something can be put on it. SetAlpha is allowed in combat.
local open = false
local function paint(button)
	local book, has = ns.Book, button.fgEntry ~= nil
	ns.Slot.Empty(button, not has)
	local chosen = open and (button:IsMouseOver() and GetCursorInfo() ~= nil or book and book.Chosen and book.Chosen(button))
	button:SetAlpha((has or chosen) and 1 or open and Wheel.EMPTY_ALPHA or 0)
end

local function paintAll() for _, button in ipairs(Bar.buttons) do paint(button) end end

for _, button in ipairs(Bar.buttons) do
	button.fgAfter = paint
	button:HookScript("OnEnter", paint)
	button:HookScript("OnLeave", paint)
end

-- Spells -----------------------------------------------------------------------------------------------------------------------

local function sets() return Grid.Data() and Grid.Data().sets or {} end

-- The stored set and number behind a Bar set and a paging button. Page 1 has a set for each stance.
local function paged(set, i)
	if not (set and i) or i < 1 or i > BUTTONS then return nil end
	local page, dozen, s = math.floor(set / 100), math.ceil(i / DOZEN), set % 100
	if dozen > 1 then s = SETS[page][dozen] elseif page == 1 and (s < 1 or s > OWN_SETS) then return nil end

	return s, (i - 1) % DOZEN + 1
end

-- A sticky button's stored set; nil while it pages.
function Bar.Home(i) return ((Grid.Data() or {}).sticky or {})["s" .. i] end
-- The one it would keep now; nil while a vehicle has the button.
function Bar.Here(i) return (paged(Bar.Ap(), i)) end

local function real(set, i)
	local s, n = paged(set, i)
	return s and Bar.Home(i) or s, n
end

function Bar.Ap()
	local ap = tonumber(header:GetAttribute("ap"))
	return ap and Bar.page * 100 + ap
end

function Bar.Own() return header:GetAttribute("own") == 1 end
function Bar.PageSet(page) return page * 100 + (SETS[page][1] or Wheel.PageSet(1)) end
function Bar.Pages() return Grid.Pages() end

-- Removed spell buttons keep their spells but are not on the screen.
function Bar.SlotShown(i)
	local grid, id = Grid.Data(), "s" .. i
	return grid ~= nil and grid.items[id] ~= nil and not grid.hidden[id]
end

local function stored(s, n)
	local list = s and sets()[s]
	return list and list[n]
end
function Bar.Entry(set, i) return stored(real(set, i)) end
-- What the button has there when it pages, also while it is sticky.
function Bar.Kept(set, i) return stored(paged(set, i)) end

-- A button for a new place: one with no spell on any page or in any stance, else one that is empty on this page. nil: none left.
function Bar.Spare()
	local second
	for i = BUTTONS, 1, -1 do
		if not Bar.SlotShown(i) and (i > DOZEN or Bar.page > 1 or Bar.Own()) then
			local empty = true
			for page = 1, Grid.MOST_PAGES do empty = empty and not Bar.Kept(Bar.PageSet(page), i) end
			if i <= DOZEN then for s = 1, OWN_SETS do empty = empty and not Bar.Kept(100 + s, i) end end
			if empty then return i end
			if not Bar.Entry(Bar.Ap(), i) then second = i end
		end
	end

	return second
end

local function writeAttrs(s, n, entry)
	local attrs = ns.Slotless.Attributes(entry)
	for _, key in ipairs(KEYS) do header:SetAttribute(("s%d-%d-%s"):format(s, n, key), attrs[key]) end
end

local function showSet()
	local ap, own, set = tonumber(header:GetAttribute("ap")), Bar.Own(), Bar.Ap()
	for i, button in ipairs(Bar.buttons) do
		local entry
		if own or i > DOZEN then
			entry = Bar.Entry(set, i)
		elseif ap and HasAction((ap - 1) * DOZEN + i) then
			entry = { kind = "action", id = (ap - 1) * DOZEN + i }
		end
		ns.Slotless.Show(button, entry)
	end
end
Bar.ShowSet = showSet

local function reapply()
	header:Execute(Bar.PAGE_SNIPPET)
	showSet()
end

-- Every stored set onto the header, out of combat: at login, on a switch to Grid, on any change of the grid.
function Bar.Load()
	header:SetAttribute("pages", Grid.Pages())
	if (tonumber(header:GetAttribute("state-page")) or 1) > Grid.Pages() then header:SetAttribute("state-page", 1) end
	for _, s in ipairs(STORED) do
		local list = sets()[s] or {}
		for n = 1, DOZEN do writeAttrs(s, n, list[n]) end
	end
	for i = 1, BUTTONS do header:SetAttribute("home" .. i, Bar.Home(i)) end
	reapply()
end

-- The state before the last change made while playing. Changes in Edit Mode are its own undo steps.
local undo
function Bar.Keep(before) undo = { before = before, rev = Grid.Data().rev } end
function Bar.Forget() undo = nil end
function Bar.CanUndo() return undo ~= nil and not InCombatLockdown() and Grid.On() and Grid.Data().rev == undo.rev end

function Bar.Undo()
	if not Bar.CanUndo() then return false end

	ns.GridEdit.Restore(undo.before)
	ns.Fire("FWT_WHEEL")
	return true
end

function Bar.SetEntry(set, i, entry)
	local s, n = real(set, i)
	if InCombatLockdown() or not (Grid.Data() and s) then return false end

	local before, all = ns.GridEdit.State(), sets()
	all[s] = all[s] or {}
	all[s][n] = entry
	Grid.Changed()
	Bar.Keep(before)
	writeAttrs(s, n, entry)
	reapply()
	ns.Fire("FWT_WHEEL", set, i)
	return true
end

ns.Listen("FWT_MACROS", function()
	for s, list in pairs(Grid.Data() and sets() or {}) do
		for n, entry in pairs(list) do if entry.kind == "macro" then writeAttrs(s, n, entry) end end
	end
end)

-- Page turns --------------------------------------------------------------------------------------------------------------------

-- The new page slides in with the finger, sticky buttons stand still; only textures move, so in combat too.
local SLIDE = 12
local function turn(dir)
	for i, button in ipairs(Bar.buttons) do
		for _, part in ipairs(Bar.Home(i) and {} or button.fwtTurn) do
			part.group:Stop()
			part.jump:SetOffset(dir * ns.Dp(SLIDE), 0)
			part.slide:SetOffset(-dir * ns.Dp(SLIDE), 0)
			part.group:Play()
		end
	end
end

header:HookScript("OnAttributeChanged", function(_, name, value)
	if name == "own" then
		-- During a page turn the snippet gets here first, with Bar.page still the old one: the turn itself draws below.
		if tonumber(header:GetAttribute("state-page")) == Bar.page then showSet() end
		return
	end
	if name == "lift" and value then
		ns.GridEdit.Lift("s" .. value)
		if not InCombatLockdown() then header:SetAttribute("lift", nil) end
		return
	end
	if name ~= "state-page" then return end

	local page, last, n = tonumber(value) or 1, Bar.page, Grid.Pages()
	Bar.page = page
	Bar.PaintPager()
	if not Grid.On() or last == page then return end

	showSet()
	ns.Fire("FWT_PAGE", page)
	if ns.HapticTap then ns.HapticTap() end
	turn(page == last % n + 1 and 1 or -1)
end)

header:SetAttribute("_onstate-page", Bar.PAGE_SNIPPET)
header:SetAttribute("_onstate-main", Bar.PAGE_SNIPPET)
header:SetAttribute("_onstate-combat", Bar.PAGE_SNIPPET)
for view, list in ipairs(SETS) do for dozen = 1, 3 do header:SetAttribute(("set%d-%d"):format(view, dozen), list[dozen]) end end
header:SetAttribute("state-page", 1)
RegisterStateDriver(header, "main", Wheel.MAIN_DRIVER)
RegisterStateDriver(header, "combat", "[combat] 1; 0")

local editing = false
local function syncOpen()
	open = editing or GetCursorInfo() ~= nil or ns.Spellbook() ~= nil
	paintAll()
	ns.AfterCombat("grid:open", function()
		local w, h = ns.Screen()
		header:SetAttribute("aspect", w / h)
		header:SetAttribute("lock", ns.Get("lockButtons") and 1 or 0)
		header:SetAttribute("holdMove", ns.Get("wheelHoldMove") and 1 or 0)
		header:SetAttribute("open", open and 1 or 0)
		header:Execute(Bar.PAGE_SNIPPET)
	end)
end
Bar.SyncOpen = syncOpen

local function edge() if Grid.On() then syncOpen() end end
for _, event in ipairs({ "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID", "CURSOR_CHANGED", "FWT_DOCK_CHANGED", "FWT_SPELLBOOK", "FWT_SCREEN", "FWT_ENABLED" }) do ns.Listen(event, edge) end
ns.Listen("FWT_EDIT", function(on) editing = not not on; edge() end)
ns.Listen("FWT_SETTING", function(key) if key == "lockButtons" or key == "wheelHoldMove" then edge() end end)
ns.Listen("FWT_PICK", paintAll)
ns.Listen("ACTIONBAR_SLOT_CHANGED", function() if Grid.On() and not Bar.Own() then showSet() end end)

-- Applying a grid ----------------------------------------------------------------------------------------------------------------

local function applySpells()
	if not (Grid.On() and Grid.Bars()) then
		if header.fgOnGrid then RegisterStateDriver(header, "visibility", "hide") end
		return
	end

	header.fgOnGrid = true
	RegisterStateDriver(header, "visibility", "show")
	header:SetAlpha(Grid.Opacity())
	for i, button in ipairs(Bar.buttons) do
		local spot = ns.GridSpot("s" .. i)
		Grid.Put(button, spot)
		Grid.Drive(button, spot)
	end
	local spot = ns.GridSpot("page")
	Grid.Put(pager, spot)
	Grid.Drive(pager, spot)
	Bar.Load()
	Bar.PaintPager()
	syncOpen()
end

-- Windows.lua fades the HUD behind a window (share 0 to 1), or restores it, as if every button were solid. The spells stay for the
-- spellbook (book). Transparency only: allowed in combat.
function ns.GridFade(share, book)
	if not Grid.On() then return end

	local opacity = Grid.Opacity()
	header:SetAlpha(opacity * (book and 1 or share))
	for _, button in ipairs(ns.Buttons.quick) do button:SetAlpha(opacity * share) end
	for _, def in ipairs(ns.Elements()) do
		if def.frame.fgOnGrid then def.frame:SetAlpha(opacity * share) end
	end
end

-- The grid's buttons on their places, for either layout. Each one's own apply asks ns.GridSpot; on the wheel they do what they always did.
local applied
local function applyNow()
	applied = Grid.On() and Grid.Live() or nil
	applySpells()
	ns.Buttons.SwitchLayout()
	for _, def in ipairs(ns.Elements()) do
		if Grid.Has(def.id) or def.gridPlace then ns.Fire("FWT_LAYOUT", def.id) end
	end
	ns.Fire("FWT_GRID")
	if ns.BeaconRefresh then ns.BeaconRefresh() end
end

function Grid.Apply() ns.AfterCombat("grid:apply", applyNow) end
ns.Listen("FWT_SETTING", function(key) if key == "wheel" and Grid.On() then Grid.Apply() end end)

-- "grid" or "wheel". The first grid is a copy of the wheel. Out of combat only: false and why.
function Grid.SetMode(mode)
	if not ns.char then return false, "not loaded" end
	if InCombatLockdown() then return false, "Switch after combat." end
	if mode == "grid" and not Grid.Data() then
		local grid, info = Grid.Upgrade(ns.char.grid), 0
		if not grid then grid, info = Grid.FromWheel() end
		if not grid then return false, info end
		ns.char.grid = grid
		Grid.TellLost(info)
	end

	ns.char.mode = mode == "grid" and "grid" or nil
	ns.Dirty(true)
	Grid.Apply()
	return true
end

-- A character on the wheel needs nothing here.
ns.Listen("FWT_READY", function() if Grid.On() then Grid.Apply() end end)
-- Another screen: places can move.
local function check() if Grid.On() and Grid.Live() ~= applied then Grid.Apply() end end
for _, event in ipairs({ "FWT_SCREEN", "PLAYER_ENTERING_WORLD" }) do ns.Listen(event, check) end
-- "Target only" buttons show while editing.
ns.Listen("FWT_EDIT", function() if Grid.On() then Grid.Apply() end end)

-- The frame of an item, for its icon.
function Grid.Frame(id)
	if id == "main" then return Wheel.main end
	if id == "page" then return pager end
	if id == "bags" then return ns.Buttons.bags end
	if Wheel.targets[id] then return Wheel.targets[id] end

	local kind, i = id:match("^(%a+)(%d+)$")
	i = tonumber(i)
	return kind == "s" and Bar.buttons[i] or kind == "q" and ns.Buttons.quick[i] or nil
end
