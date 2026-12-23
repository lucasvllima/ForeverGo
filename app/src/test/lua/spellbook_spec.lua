-- Run from the repo root: lua app/src/test/lua/spellbook_spec.lua
-- Touch spellbook (Spellbook.lua on Actions.lua): strings per client locale, sections and rank entries, the tab jump offsets and
-- scroll spy, the book on the far left, the tooltip right of the tabs, the drag state machine from the book (onto a slot, Max
-- vs Rank N records, cancel, a vertical move scrolls), the wheel lift (book hidden, the remove pill at the top centre and its
-- size, records moved, swapped and dropped), the page-dot hover, the in-combat lockout, the picker and Edit UI.
dofile("app/src/test/lua/guard.lua")
local function eq(a, b, msg) if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end
local function near(a, b, msg) if math.abs(a - b) > 1e-6 then error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

local listeners = {}
local combat, cursor, cleared, down = false, nil, 0, false
local lockButtons = false
local cursorX, cursorY = 400, 300
local SCREEN_W, SCREEN_H, DP = 1664, 768, 2

local noop = function() end
local frames = {}
-- Raise and Lower order the frames of one strata; the last raised is in front.
local raised = 0
local function frame(kind, template)
	local f = { kind = kind, template = template, shown = false, scripts = {}, points = {}, alpha = 1, scale = 1, w = 0, h = 0, attrs = {} }
	setmetatable(f, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return noop end end })
	function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
	function f:ClearAllPoints() self.points = {} end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:SetWidth(w) self.w = w end
	function f:SetHeight(h) self.h = h end
	function f:GetWidth() return self.w end
	function f:GetHeight() return self.h end
	function f:SetScale(s) self.scale = s end
	function f:GetEffectiveScale() return self.scale end
	function f:SetText(t) self.text = t end
	function f:GetText() return self.text end
	function f:SetTexture(t) self.texture = t end
	function f:SetAtlas(a) self.atlas = a end
	function f:SetAlpha(a) self.alpha = a end
	function f:SetEnabled(v) self.enabled = v end
	function f:SetChecked(v) self.checked = not not v end
	function f:GetChecked() return self.checked end
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:Hide() if self.shown and self.scripts.OnHide then self.shown = false self.scripts.OnHide(self) end self.shown = false end
	function f:Show() local was = self.shown self.shown = true if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
	function f:SetShown(v) if v then self:Show() else self:Hide() end end
	function f:IsShown() return self.shown end
	function f:IsVisible() return self.shown end
	function f:IsMouseOver() return self.over end
	function f:SetFrameStrata(v) self.strata = v end
	function f:GetFrameStrata() return self.strata end
	function f:SetToplevel(v) self.toplevel = v end
	function f:Raise() raised = raised + 1 self.order = raised end
	function f:Lower() self.order = -raised end
	function f:GetParent() return self.parent end
	function f:GetFrameLevel() return 1 end
	function f:SetVerticalScroll(v) self.vscroll = v end
	function f:GetVerticalScroll() return self.vscroll or 0 end
	function f:SetAttribute(k, v) self.attrs[k] = v end
	function f:SetVertexColor(...) self.vertex = { ... } end
	function f:SetBlendMode(m) self.blend = m end
	function f:SetBackdrop(b) self.backdrop = b end
	function f:SetBackdropColor(...) self.fill = { ... } end
	function f:SetBackdropBorderColor(...) self.edgeColor = { ... } end
	function f:SetTextColor(...) self.textColor = { ... } end
	function f:SetHitRectInsets(...) self.hit = { ... } end
	function f:SetWordWrap(v) self.wrap = v end
	-- Like the client: no blend argument, a new checked texture draws BLEND (opaque).
	function f:SetCheckedTexture(t) self.checkedTex = frame("Texture") self.checkedTex.texture, self.checkedTex.blend = t, "BLEND" end
	function f:GetCheckedTexture() return self.checkedTex end
	function f:RegisterForDrag(b) self.dragButton = b end
	function f:CreateTexture(_, layer, _, sub)
		local t = frame("Texture") t.shown, t.layer, t.sub = true, layer, sub
		self.textures = self.textures or {} self.textures[#self.textures + 1] = t
		return t
	end
	function f:SetColorTexture(...) self.color = { ... } end
	function f:CreateFontString() local t = frame("FontString") t.shown = true return t end
	function f:CreateMaskTexture() return frame("MaskTexture") end
	function f:CreateAnimationGroup()
		local g = frame("AnimationGroup")
		function g:CreateAnimation() return frame("Animation") end
		function g:Play() self.played = (self.played or 0) + 1 end
		function g:Stop() self.stopped = true end
		return g
	end
	if template == "SearchBoxTemplate" then
		for _, key in ipairs({ "Left", "Middle", "Right" }) do
			local t = frame("Texture") t.texture, t.w = [[Interface\Common\Common-Input-Border]], key == "Middle" and 10 or 8
			function t:GetAtlas() return nil end
			function t:GetTexture() return self.texture end
			function t:GetTexCoord() return 0, 1, 0, 1 end
			f[key] = t
		end
	end
	if template == "SettingsFrameTemplate" then
		f.NineSlice = frame("Frame") f.NineSlice.Text = frame("FontString") f.ClosePanelButton = frame("Button")
	end
	return f
end

CreateFrame = function(kind, name, parent, template)
	local f = frame(kind, template)
	f.name, f.parent = name, parent
	if name then frames[name] = f end
	return f
end
UIParent = frame("Frame")
UIParent.shown = true
UIParent.GetEffectiveScale = function() return 1 end
UIParent.GetWidth = function() return SCREEN_W end
UIParent.GetHeight = function() return SCREEN_H end
InCombatLockdown = function() return combat end
GetCursorInfo = function() return cursor and cursor[1], cursor and cursor[2] end
GetCursorPosition = function() return cursorX, cursorY end
ClearCursor = function() cleared = cleared + 1 cursor = nil end
IsMouseButtonDown = function() return down end
GetLocale = function() return "enUS" end
SPELLBOOK, TRADE_SKILLS, MACROS, ITEMS = "Spellbook", "Professions", "Macros", "Items"

local now = 0
GetTime = function() return now end
local tip = { lines = {} }
GameTooltip = setmetatable(tip, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return noop end end })
function tip:SetOwner(owner, anchor) self.owner, self.anchor, self.lines, self.points = owner, anchor, {}, {} end
function tip:IsOwned(owner) return self.owner == owner end
function tip:ClearAllPoints() self.points = {} end
function tip:SetPoint(...) self.points[#self.points + 1] = { ... } end
function tip:SetSpellByID(id) self.spell = id end
function tip:SetText(t) self.text = t end
function tip:AddLine(t) self.lines[#self.lines + 1] = t end
function tip:Show() self.shown = true end
function tip:Hide() self.shown = false end

-- Spellbook: General (Attack, a racial), Arms (Heroic Strike ranks 1 and 2, Rend rank 1), Fury (Whirlwind).
local SPELLS = { [1680] = { "Whirlwind" }, [6603] = { "Attack" }, [26297] = { "Berserking", "Racial" }, [78] = { "Heroic Strike", "Rank 1" }, [284] = { "Heroic Strike", "Rank 2" }, [772] = { "Rend", "Rank 1" } }
local book = {
	{ spellID = 6603, name = "Attack", iconID = 1 }, { spellID = 26297, name = "Berserking", iconID = 2 },
	{ spellID = 78, name = "Heroic Strike", iconID = 4 }, { spellID = 284, name = "Heroic Strike", iconID = 4 }, { spellID = 772, name = "Rend", iconID = 5 },
	{ spellID = 1680, name = "Whirlwind", iconID = 6 },
}
local lines = { { name = "General", itemIndexOffset = 0, numSpellBookItems = 2, iconID = 100 }, { name = "Arms", itemIndexOffset = 2, numSpellBookItems = 3, iconID = 200 },
	{ name = "Fury", itemIndexOffset = 5, numSpellBookItems = 1, iconID = 300 } }
C_SpellBook = {
	GetNumSpellBookSkillLines = function() return #lines end,
	GetSpellBookSkillLineInfo = function(i) return lines[i] end,
	GetSpellBookItemInfo = function(i) return book[i] end,
}
C_Spell = {
	GetSpellName = function(id) return SPELLS[id] and SPELLS[id][1] end,
	GetSpellSubtext = function(id) return SPELLS[id] and SPELLS[id][2] end,
	PickupSpell = function(id) cursor = { "spell", id } end,
	-- Read after a pickup, the cursor knows nothing: a drag that asked it would get no icon.
	GetSpellTexture = function(id) if cursor then return nil end for _, item in ipairs(book) do if item.spellID == id then return item.iconID end end end,
}
local macros = { [1] = "Mine" }
GetNumMacros = function() return 1, 0 end
GetMacroInfo = function(i) return macros[i], 7 end
PickupMacro = function(i) cursor = { "macro", i } end

local actions = {}
GetActionInfo = function(slot) local a = actions[slot] if a then return a[1], a[2] end end
GetActionBarPage = function() return 1 end
PlaceAction = function(slot) local old = actions[slot] actions[slot] = cursor cursor = old end
PickupAction = function(slot) cursor = actions[slot] actions[slot] = nil end
HasAction = function(slot) return actions[slot] ~= nil end
PickupItem = function(id) cursor = { "item", id } end
GetActionTexture = function(slot) local a = actions[slot] if a then return "tex:" .. a[2] end end

local wheelButtons, dots, selected = {}, {}, {}
for i = 1, 12 do
	local b = frame("CheckButton") b.shown, b.w, b.fwtIndex = true, 64, i b.GetCenter = function() return 1500 + i, 100 + i end wheelButtons[i] = b
end
for p = 1, 4 do dots[p] = frame("Button") dots[p].shown = true end
local wheelHeader = frame("Frame")
-- Quick buttons (Buttons.lua): the secure header with its wrapped buttons, 3 at most here, on action slots 121-123.
local quickN, removedQuick, movedQuick, uiErrors, quickList = 0, {}, {}, {}, {}
local quickHeader = frame("Frame")
quickHeader.wraps, quickHeader.hooks = {}, {}
-- The scripts SecureHandlers.lua can wrap (LOCAL_Wrap_Handlers); the client errors on any other.
local WRAPPABLE = {}
for _, s in ipairs({ "OnClick", "OnDoubleClick", "PreClick", "PostClick", "OnEnter", "OnLeave", "OnShow", "OnHide", "OnDragStart", "OnReceiveDrag", "OnMouseWheel", "OnAttributeChanged" }) do WRAPPABLE[s] = true end
function quickHeader:WrapScript(button, script, body)
	if not WRAPPABLE[script] then error("Unsupported script type '" .. script .. "'", 2) end
	self.wraps[#self.wraps + 1] = { button = button, script = script, body = body }
end
function quickHeader:HookScript(k, fn) self.hooks[k] = fn end
function quickHeader:SetAttribute(k, v) self.attrs[k] = v if self.hooks.OnAttributeChanged then self.hooks.OnAttributeChanged(self, k, v) end end
ForeverywhereTouchQuick = quickHeader
for i = 1, 3 do
	local q = frame("CheckButton")
	q.hooks = {}
	function q:HookScript(k, fn) self.hooks[k] = fn end
	function q:GetAttribute(k) return self.attrs[k] end
	_G["ForeverywhereTouchQuick" .. i] = q
end
WorldFrame = frame("Frame")
local mouseFocus = UIParent
GetMouseFoci = function() return { mouseFocus } end
UIErrorsFrame = { AddMessage = function(_, msg) uiErrors[#uiErrors + 1] = msg end }
local hubOpen, hubPages, entered, editBack = false, {}, 0, nil
local escapes = {}
local ns = {
	app = {}, char = {},
	Place = function() return { point = "CENTER", x = 0, y = 0 } end,
	Dp = function(v) return v * DP end, Unit = function(v) return v / DP end, Print = noop,
	Get = function(key) if key == "lockButtons" then return lockButtons end return key == "wheel" end,
	CrestPortrait = function(owner) local crest = owner:CreateTexture() crest.isCrest = true return crest end,
	CrestTop = function(top, scale) return top + 4 * DP + 16 * scale end,
	Screen = function() return SCREEN_W, SCREEN_H end,
	Grid = function() return { w = SCREEN_W, h = SCREEN_H, L = 20, T = 20, R = 32, B = 20 } end,
	Listen = function(e, fn) listeners[e] = listeners[e] or {} table.insert(listeners[e], fn) end,
	AfterCombat = function(_, fn) if not combat then fn() end end,
	Wheel = { buttons = wheelButtons, dots = dots, header = wheelHeader, PAGE_BARS = { [2] = 6, [3] = 5, [4] = 3 }, GEO = { pages = 4, inner = { n = 5 }, outer = { n = 7 } }, page = 1 },
	GoActions = {
		List = function() return { { name = "Target enemy", icon = "go", entry = { "enemy" }, group = "Targeting" } } end,
		MacroName = function(short) return "FG:" .. short end,
		Pickup = function(entry) cursor = { "macro", "FG:" .. entry[1] } end,
	},
	Slot = {
		Atlas = function() return true end, Selected = function(o, on) selected[o] = on end, Empty = noop,
		Skin = function(owner, icon) owner.skin = icon end, Size = function(owner, d) owner.slotD = d end,
	},
	Hub = { IsOpen = function() return hubOpen end, Close = function() hubOpen = false end, Open = function(id) hubOpen = true hubPages[#hubPages + 1] = id or "" return true end },
	EditMode = {
		Enter = function(back) entered, editBack = entered + 1, back end, IsOpen = function() return false end,
		MoveTo = function(id, l, t) movedQuick[#movedQuick + 1] = { id = id, l = l, t = t } end,
	},
	Buttons = {
		MAX_QUICK = 3, QuickGrid = function() return { slot = 32, gap = 6 } end, QuickEntry = function(i) return quickList[i] end,
		SetQuick = function(i, entry) quickList[i] = entry return true end,
	},
	AddQuick = function(entry) if quickN >= 3 then return false end quickN = quickN + 1 quickList[quickN] = entry return quickN end,
	RemoveQuick = function(i) removedQuick[#removedQuick + 1] = i table.remove(quickList, i) quickN = quickN - 1 return true end,
	Rect = function() end,
	BindEscape = function(owner, target) escapes[owner] = target end,
}
local function fire(e, ...) for _, fn in ipairs(listeners[e] or {}) do fn(...) end end
ns.Fire = fire

-- The wheel's stored sets (Wheel.lua): set 1 on show and ours; SetEntry refused in combat; wheel buttons take native drops
-- (Slotless.Receive) into the shown set.
local wheelSets, wheelOwn = {}, true
local W = ns.Wheel
function W.Ap() return 1 end
function W.Own() return wheelOwn end
function W.PageSet(page) return page == 1 and 1 or W.PAGE_BARS[page] end
function W.Entry(set, i) return wheelSets[set] and wheelSets[set][i] end
function W.SetEntry(set, i, entry, partner)
	if combat then return false end
	wheelSets[set] = wheelSets[set] or {}
	wheelSets[set][i] = entry
	if partner and partner.set then wheelSets[partner.set][partner.i] = partner.entry end
	fire("FWT_WHEEL", set, i)
	return true
end
function W.CanUndo() return false end
-- ns.Layer is TouchCore.lua's own; the rest of that file is stubbed above. No other window is open until the layering checks.
do
	local core = setmetatable({ app = {} }, { __index = function() return noop end })
	ForeverGoUI = core
	assert(loadfile("app/src/main/assets/wow/addons/ForeverGo_Touch/TouchCore.lua"))("ForeverGo", core)
	ns.Layer = core.Layer
	core.WindowStrata = function() return ns.WindowStrata() end
	ns.WindowStrata = noop
end
ForeverGoUI = ns
assert(loadfile("app/src/main/assets/wow/addons/ForeverGo_Touch/Slotless.lua"))("ForeverGo", ns)
for i, b in ipairs(wheelButtons) do
	b.fgOnSet = function(_, entry) W.SetEntry(1, i, entry) end
	b.scripts.OnReceiveDrag = ns.Slotless.Receive
end
ForeverGoUI = ns
assert(loadfile("app/src/main/assets/wow/addons/ForeverGo_Touch/Actions.lua"))("ForeverGo", ns)
ForeverGoUI = ns
assert(loadfile("app/src/main/assets/wow/addons/ForeverGo_Touch/Spellbook.lua"))("ForeverGo", ns)
local Actions, Book = ns.Actions, ns.Book
local L = Book.L

-- Strings: every client locale has every key; enGB reads enUS, esMX esES, anything else enUS.
local keys = {}
for k in pairs(Book.STRINGS.enUS) do keys[#keys + 1] = k end
local n = 0
for code, t in pairs(Book.STRINGS) do
	n = n + 1
	for _, k in ipairs(keys) do assert(type(t[k]) == "string" and t[k] ~= "", code .. " misses " .. k) end
	assert(t.rankTip:find("%d", 1, true) and t.choose:find("%s", 1, true) and t.onWheel:find("%s", 1, true) and t.onGrid:find("%s", 1, true), code .. " keeps its placeholders")
end
eq(n, 10, "enUS, deDE, frFR, esES, itIT, ptBR, ruRU, koKR, zhCN, zhTW")
eq(Book.Strings("enGB"), Book.STRINGS.enUS) eq(Book.Strings("esMX"), Book.STRINGS.esES) eq(Book.Strings("xxXX"), Book.STRINGS.enUS)

-- Pages, in tab order: Spellbook (every spec under its header), General (Attack, racials), Professions, Items, Mounts & toys,
-- Macros, Go actions. Empty pages (Professions, Items here) are left out. Ranks expanded.
local all = Actions.Load()
local pages = Book.Pages(all)
local ids = {} for _, pg in ipairs(pages) do ids[#ids + 1] = pg.id end
eq(table.concat(ids, ","), "spellbook,general,macros,go", "empty pages are left out")
local spellbook, general = pages[1], pages[2]
eq(spellbook.name, "Spellbook") eq(spellbook.icon, [[Interface\Icons\INV_Misc_Book_09]]) eq(spellbook.count, 5)
eq(#spellbook.sections, 2) eq(spellbook.sections[1].name, "Arms") eq(spellbook.sections[2].name, "Fury", "a header per spec, in spellbook order")
eq(general.name, "General") eq(general.icon, 1, "General: Attack's icon (6603, iconID 1) through C_SpellBook")
eq(#general.sections, 1) eq(general.sections[1].name, nil, "no header outside the Spellbook page")
eq(general.sections[1].entries[1].name, "Attack") eq(general.sections[1].entries[2].name, "Berserking", "racials on General")
SPELLS[26297] = { "Berserker", "Rassenfähigkeit" }
book[2].name = "Berserker"
local deGeneral = Book.Pages(Actions.Load())[2]
eq(deGeneral.sections[1].entries[1].name, "Attack") eq(deGeneral.sections[1].entries[2].name, "Berserker", "a German client still files the racial on General")
SPELLS[26297] = { "Berserking", "Racial" }
book[2].name = "Berserking"
eq(pages[3].name, "Macros") eq(pages[4].name, "Go actions") eq(pages[3].sections[1].name, nil)
local arms = spellbook.sections[1].entries
eq(#arms, 4, "Heroic Strike MAX, Rank 2, Rank 1; Rend MAX")
eq(arms[1].max, true) eq(arms[1].spell, 284) eq(arms[2].rank, 2) eq(arms[3].rank, 1) eq(arms[3].spell, 78) eq(arms[4].name, "Rend") eq(arms[4].max, true)
local found = Book.Pages(all, "heroic")
eq(#found, 1) eq(found[1].id, "spellbook") eq(#found[1].sections, 1, "a spec with no match drops its header") eq(found[1].count, 3, "search keeps every rank of a match")
eq(#Book.Pages(all, "zzz"), 0)
C_MountJournal = { GetMountIDs = function() return { 1 } end, GetMountInfoByID = function() return "Horse", 5000, 10, false, true, 0, false, false, 0, false, true end }
local withMounts = Book.Pages(Actions.Load())
ids = {} for _, pg in ipairs(withMounts) do ids[#ids + 1] = pg.id end
eq(table.concat(ids, ","), "spellbook,general,mounts,macros,go", "Mounts & toys after Items, only with the journal") C_MountJournal = nil

-- Offsets: a 34-unit header for a named section, then rows of 5 cells, 84 tall; a plain page has no header.
local offsets, total = Book.Offsets(spellbook.sections, 5)
eq(offsets[1], 0) eq(offsets[2], 34 + 84) eq(total, 2 * (34 + 84))
local six = { { name = "A", entries = { 1, 2, 3, 4, 5, 6 } }, { name = "B", entries = { 1 } } }
local o6 = Book.Offsets(six, 5) eq(o6[2], 34 + 2 * 84, "six entries take two rows")
local _, plainTotal = Book.Offsets({ { entries = { 1, 2, 3, 4, 5, 6 } } }, 5) eq(plainTotal, 2 * 84, "no header")
eq(Book.TabPitch(9, 500), 45, "native pitch while it fits") eq(Book.TabPitch(11, 500), (500 - 36) / 11, "tighter when 11 do not fit") eq(Book.TabPitch(20, 500), 40, "never under 40")

-- Open: our frame, the far left, the hub's 0.8 scale, the hub closed, both wheel rows (ns.Spellbook counts Active).
hubOpen = true
Book.Open()
local f = Book.frames()
local bookFrame = f.book
eq(bookFrame.name, "ForeverGoBook") eq(bookFrame.shown, true) eq(hubOpen, false, "the hub makes way")
near(bookFrame.scale, 0.8 * DP) eq(bookFrame.w, 390)
local p = bookFrame.points[1]
-- Moved down so the crest (its corner ring rises 16 units) sits 4 dp under the top safe inset; the bottom stays at its inset.
local topY = 20 + 4 * DP + 16 * 0.8 * DP
eq(p[1], "TOPLEFT") eq(p[2], UIParent) eq(p[3], "TOPLEFT") near(p[4], 20 / (0.8 * DP)) near(p[5], -topY / (0.8 * DP))
assert(-p[5] * 0.8 * DP - 16 * 0.8 * DP >= 20 + 4 * DP - 1e-9, "the whole crest on screen, 4 dp clear")
near(bookFrame.h, (768 - topY - 20) / (0.8 * DP), "crest-clear top to the bottom safe inset")
eq(Book.Active(), true) eq(Book.Frame(), bookFrame)
-- The app's Back is Escape: while the book shows it closes the book, not the game menu behind it.
eq(escapes[bookFrame], "ForeverGoBookEscape", "Escape is bound while the book shows")
frames.ForeverGoBookEscape.scripts.OnClick()
eq(bookFrame.shown, false, "Escape closes the book") eq(escapes[bookFrame], nil, "Escape goes back to the game")
Book.Open()
-- The dock edge for the beacon: the book's right edge plus its side tabs, in UIParent units; 0 when it is not shown.
bookFrame.GetRight = function() return 410 end
near(Book.Right(), (410 + 40) * 0.8 * DP)
-- Fully opaque under everything: a black underlay at full alpha. MEDIUM and toplevel as the game's windows, raised over the unit frames.
local opaque
for _, t in ipairs(bookFrame.textures) do if t.layer == "BACKGROUND" and t.sub == -8 and t.color and t.color[4] == 1 then opaque = t end end
assert(opaque, "an opaque underlay") eq(bookFrame.strata, "MEDIUM") eq(bookFrame.toplevel, true)
eq(bookFrame.title.text, "Spellbook")
eq(#f.tabs, 4) eq(Book.Page(), "spellbook", "Spellbook is the default page") eq(f.tabs[1].checked, true) eq(f.tabs[2].checked, false)
eq(f.tabs[1].icon.texture, [[Interface\Icons\INV_Misc_Book_09]]) eq(f.tabs[2].icon.texture, 1, "the General tab has Attack's icon")
-- The lit tab's glow (CheckButtonHilight, a black field) adds over the icon; drawn BLEND it hid the General icon.
eq(f.tabs[1].checkedTex.texture, [[Interface\Buttons\CheckButtonHilight]]) eq(f.tabs[1].checkedTex.blend, "ADD", "the lit tab keeps its icon") eq(f.tabs[1].count.text, 5) eq(f.tabs[2].count.text, 2)
eq(f.tabs[2].points[1][2], bookFrame) eq(f.tabs[2].points[1][3], "TOPRIGHT", "tabs stick out of the book's right edge")
eq(f.tabs[2].points[1][5], -(36 + 45))
-- The header names the open tab, every tab.
for i = 1, 4 do
	local tab = f.tabs[i]
	tab.scripts.OnClick(tab) eq(bookFrame.title.text, tab.name, "the title is the open tab's name")
end
f.tabs[1].scripts.OnClick(f.tabs[1]) eq(bookFrame.title.text, "Spellbook")
local function cellOf(name, rank)
	for _, c in ipairs(f.cells) do
		local e = c.entry
		if c.shown and e and e.name == name and (rank == "max" and e.max or rank ~= "max" and e.rank == rank and not e.max) then return c end
	end
end
local hsMax, hs1 = cellOf("Heroic Strike", "max"), cellOf("Heroic Strike", 1)
eq(hsMax.pill.text.text, "MAX") eq(hs1.pill.text.text, "1") eq(cellOf("Whirlwind", nil).pill.shown, false, "unranked: no pill")
eq(cellOf("Attack", nil), nil, "only the open page's cells show")
eq(f.headers[1].shown, true) eq(f.headers[1].text.text, "Arms") eq(f.headers[2].text.text, "Fury")
eq(hsMax.dragButton, "LeftButton", "cells drag through the engine")
eq(hsMax.icon.w, 50, "40 dp icons at 0.8")
-- The name under every icon: one line, white, centred, inside the cell width; ranks show the bare name.
for _, c in ipairs(f.cells) do
	if c.shown then
		assert(type(c.label.text) == "string" and c.label.text ~= "", "a name under every icon")
		assert(c.label.w <= c.w, "the label fits the cell") eq(c.label.wrap, false, "one line")
	end
end
eq(hsMax.label.text, "Heroic Strike") eq(hs1.label.text, "Heroic Strike", "a rank: the bare name") eq(hsMax.h, 84) eq(hsMax.w, 70)
local lp = hsMax.label.points[1] eq(lp[1], "TOP") eq(lp[2], hsMax.icon) eq(lp[3], "BOTTOM")
eq(hsMax.icon.points[1][3], 7) eq(hsMax.border.points[1][3], 7, "icon and edge move up together")
local function shownLabels() local out = {} for _, c in ipairs(f.cells) do if c.shown then out[#out + 1] = c.label.text end end return table.concat(out, ",") end
f.tabs[3].scripts.OnClick(f.tabs[3]) eq(shownLabels(), "Mine", "a macro: its name")
f.tabs[4].scripts.OnClick(f.tabs[4]) eq(shownLabels(), "Target enemy", "a Go action: its label")
f.tabs[1].scripts.OnClick(f.tabs[1])
-- A plain edge, no ornate frame: both centred on the cell, the icon's rect strictly inside the border's on every side.
local function rect(tex) local p = tex.points[1] eq(p[1], "CENTER") eq(#tex.points, 1) return -tex.w / 2, -tex.h / 2, tex.w / 2, tex.h / 2 end
local il, ib, ir, it = rect(hsMax.icon)
local bl, bb, br, bt = rect(hsMax.border)
assert(il > bl and ib > bb and ir < br and it < bt, "the icon sits inside its border")
eq(hsMax.border.layer, "BORDER") eq(hsMax.icon.layer, "ARTWORK") eq(hsMax.border.color[4], 1)
for _, tex in ipairs(hsMax.textures) do assert(not (tex.atlas or ""):find("spellbook%-item"), "no ornate frame") end
-- The design's pill: a dark rounded badge (Blizzard tooltip art) with an edge, MAX green on a green edge, ranks white on gold.
local pp = hsMax.pill.points[1]
eq(pp[1], "BOTTOMRIGHT") eq(pp[2], hsMax.icon) eq(pp[3], "BOTTOMRIGHT")
local pl, pb = pp[4] - hsMax.pill.w, pp[5]
assert(pp[4] <= 0 and pp[5] >= 0 and pl >= -hsMax.icon.w and pb + hsMax.pill.h <= hsMax.icon.h, "the pill stays inside the icon rect")
eq(hsMax.pill.template, "BackdropTemplate") eq(hsMax.pill.backdrop.bgFile, [[Interface\Tooltips\UI-Tooltip-Background]], "a background, never bare text")
eq(hsMax.pill.backdrop.edgeFile, [[Interface\Tooltips\UI-Tooltip-Border]]) eq(hsMax.pill.fill[4], 1) eq(hsMax.pill.h, 15, "12 dp tall")
near(hsMax.pill.text.textColor[2], 1) near(hsMax.pill.edgeColor[1], 0.25, "MAX: green edge")
near(hs1.pill.text.textColor[1], 1) near(hs1.pill.edgeColor[1], 0.54, "a rank: gold edge") eq(hs1.pill.w, 19, "the design's 15 dp minimum")
-- Nothing placed yet: no marker on any icon.
for _, c in ipairs(f.cells) do if c.shown then eq(c.check.shown, false, "not placed: no marker") end end
local GREY, GOLD = { 0.35, 0.33, 0.3 }, { 1, 0.82, 0 }
local function edgeIs(cell, rgb) return cell.border.color[1] == rgb[1] and cell.border.color[2] == rgb[2] and cell.border.color[3] == rgb[3] end
for _, c in ipairs(f.cells) do if c.shown then assert(edgeIs(c, GREY), "not placed: the grey edge") end end
local ck = hsMax.check.points[1]
eq(ck[1], "TOPLEFT") eq(ck[2], hsMax.icon) assert(ck[4] >= 0 and ck[5] <= 0, "top-left")
assert(-ck[5] + hsMax.check.h <= hsMax.icon.h - hsMax.pill.h, "clear of the pill below it")
eq(hsMax.check.w, 26, "bigger: 26 dp on the 50 dp icon")
eq(hsMax.check.texture, [[Interface\Buttons\UI-CheckBox-Check]]) eq(hsMax.check.vertex[1], 1) eq(hsMax.check.vertex[2], 0.82, "gold #FFD100")
eq(hsMax.checkShadow.vertex[1], 0, "a dark shadow behind it") eq(hsMax.checkShadow.w, 30) eq(hsMax.checkShadow.texture, hsMax.check.texture)
-- Search and Edit UI: one height, centred on the same row (tops line up), 8 dp apart, Edit UI in the search box's own border.
local search, edit = f.tool.search, f.tool.edit
eq(search.h, edit.h, "equal heights") eq(edit.h, 32)
eq(search.points[1][1], "LEFT") eq(search.points[1][3], 0) eq(edit.points[1][1], "RIGHT") eq(edit.points[1][3], 0, "both centred on the row: tops align")
eq(search.points[2][2], f.tool.undo) eq(f.tool.undo.points[1][2], edit) eq(search.points[2][4], -10, "8 dp gap") eq(edit.hit[3], -4, "a 40-unit touch target")
eq(edit.textures[1].texture, [[Interface\Common\Common-Input-Border]], "the search box's border") eq(#edit.textures, 3) eq(edit.text, "Edit UI")

-- A tab switches pages: only that page's cells, no headers on a plain page, its tab lit.
f.scroll.h = 100
f.scroll.scripts.OnMouseWheel(nil, -1)
eq(f.scroll.vscroll, 84, "the Spellbook page scrolls on its own, a row a tick")
f.tabs[2].scripts.OnClick(f.tabs[2])
eq(Book.Page(), "general") eq(f.tabs[2].checked, true) eq(f.tabs[1].checked, false)
eq(cellOf("Attack", nil).shown, true) eq(cellOf("Heroic Strike", "max"), nil) eq(f.headers[1].shown, false, "General has no header")
eq(cellOf("Attack", nil).points[1][5], 0, "a plain grid starts at the top") eq(f.scroll.vscroll, 0, "a new page starts at its top")
-- Each tab keeps its scroll while the book is open.
f.tabs[1].scripts.OnClick(f.tabs[1]) eq(f.scroll.vscroll, 84, "back where Spellbook was left")
f.tabs[2].scripts.OnClick(f.tabs[2]) eq(f.scroll.vscroll, 0)
f.tabs[1].scripts.OnClick(f.tabs[1])
-- A search hides empty pages' tabs and starts every page at its top.
f.tool.search.text = "attack" f.tool.search.scripts.OnTextChanged(f.tool.search)
eq(f.tabs[1].shown, true) eq(f.tabs[2].shown, false) eq(Book.Page(), "general", "the open page emptied: the first left")
eq(f.tabs[1].icon.texture, 1) eq(f.tabs[1].checked, true)
f.tool.search.text = "" f.tool.search.scripts.OnTextChanged(f.tool.search)
eq(#f.tabs, 4) eq(f.tabs[4].shown, true)
f.tabs[1].scripts.OnClick(f.tabs[1]) f.scroll.scripts.OnMouseWheel(nil, -1) eq(f.scroll.vscroll, 84)
-- Reopening starts on Spellbook at the top.
Book.Close() Book.Open() eq(Book.Page(), "spellbook") eq(f.scroll.vscroll, 0, "scroll memory lasts while the book is open")

-- Tap: the GameTooltip right of the side tabs (never over the book), with the rank note.
bookFrame.GetRight = function() return 410 end
bookFrame.GetTop = function() return 470 end
hsMax.scripts.OnClick(hsMax)
eq(tip.owner, hsMax) eq(tip.anchor, "ANCHOR_NONE") eq(tip.spell, 284) eq(tip.shown, true)
local k = 0.8 * DP
near(tip.points[1][4], (410 + 40) * k + 8 * DP, "right of the tabs") near(tip.points[1][5], -(768 - 470 * k))
eq(tip.lines[1], "Max Rank: always your highest rank")
hs1.scripts.OnClick(hs1) eq(tip.spell, 78) eq(tip.lines[1], "Rank 1: stays at this rank")

-- Drag from the book onto a slot (Max): picked up, ghost and lit wheel; the engine's drop (the button's OnReceiveDrag) stores
-- the book entry in the wheel's set, Max by name; the ghost snaps onto the hot slot. No action slot.
-- As the app sends it: the cursor jumps to the landing point (button up), the down comes once the finger is past the slop.
local function press(cell, dx, dy)
	down, cursorX, cursorY = false, 400, 300
	f.scroll.over = true
	Book.Tick(0.01)
	down, cursorX, cursorY = true, 400 + dx, 300 + dy
	Book.Tick(0.01)
	cell.scripts.OnDragStart(cell)
end
-- The press that starts the drag opened Heroic Strike's tooltip first (a tap, or the 0.45 s hold).
hsMax.scripts.OnClick(hsMax) eq(tip.shown, true)
local activeOnRows
ns.Listen("FWT_SPELLBOOK", function() activeOnRows = Book.Active() end)
press(hsMax, 30, 0)
eq(cursor[2], 284, "Max picks the top rank") eq(f.ghost.shown, true) eq(selected[wheelButtons[1]], true) eq(Book.Dragging(), true)
-- The book hides the moment a drag starts: no dock, the stick back, the space it covered takes the drop; the wheel keeps both rows.
eq(bookFrame.shown, false, "the book hides for its own drag") eq(Book.Right(), 0, "no dock while dragging") eq(Book.Active(), true)
-- The ghost: the spell's own icon read before the pickup, round like a wheel button (Slot.Skin), 44 dp, at 90%.
eq(f.ghost.icon.texture, 4, "Heroic Strike's icon") eq(f.ghost.skin, f.ghost.icon, "the wheel's circle mask and ring") near(f.ghost.slotD, 44 * DP)
near(f.ghost.alpha, 0.9)
eq(tip.shown, false, "the tooltip goes with the pickup")
wheelButtons[2].over = true
Book.Tick(0.01)
eq(f.hot.shown, true, "the slot under the finger is lit") near(f.hot.w, 64 * 1.14)
down = false
wheelButtons[2].scripts.OnReceiveDrag(wheelButtons[2])
Book.Tick(0.01)
local e2 = W.Entry(1, 2)
eq(e2.kind, "spell") eq(e2.id, 284) eq(e2.max, true, "stored as Max Rank") eq(e2.name, "Heroic Strike") eq(Book.Dragging(), false)
eq(actions[2], nil, "no action slot") eq(cursor, nil)
eq(f.ghost.fade.played, 1, "snaps and fades on the slot") eq(f.hot.shown, false) eq(selected[wheelButtons[1]], false)
eq(bookFrame.shown, true, "the book is back after the drop")
-- No stale tooltip after the drop: hidden, and the release's own click does not show it again.
eq(tip.shown, false, "the tooltip stays gone after the drop")
hsMax.scripts.OnClick(hsMax) eq(tip.shown, false, "the click right after the drop is swallowed")
now = now + 1
-- The wheel is told once the book is back, so it shows both rows again (Wheel.lua syncGrid reads Book.Active).
eq(activeOnRows, true, "FWT_SPELLBOOK after the book shows: both rows")
eq(cellOf("Heroic Strike", "max").badge, nil, "no page·slot badge on the icon")
eq(cellOf("Heroic Strike", "max").spot, "1·2", "the Max entry knows its slot") eq(cellOf("Heroic Strike", 2).spot, nil, "not Rank 2")
eq(cellOf("Heroic Strike", "max").check.shown, true, "placed by name: Max marked") eq(cellOf("Heroic Strike", 2).check.shown, false, "Rank 2 is not")
assert(edgeIs(cellOf("Heroic Strike", "max"), GOLD) and edgeIs(cellOf("Heroic Strike", 2), GREY), "the edge follows: gold placed, grey not")
eq(cellOf("Heroic Strike", "max").checkShadow.shown, true) eq(cellOf("Heroic Strike", 2).checkShadow.shown, false)
eq(cellOf("Heroic Strike", 1).check.shown, false)
local hm = cellOf("Heroic Strike", "max") hm.scripts.OnClick(hm) eq(tip.lines[#tip.lines], "On the wheel: 1·2", "the placement is in the tooltip")
wheelButtons[2].over = false

-- Rank 1 onto the same slot, with no OnReceiveDrag or click from the engine: two ticks up, still held over the button, it
-- takes the entry. A fixed id, no Max.
press(hs1, 30, 0) eq(cursor[2], 78)
wheelButtons[2].over = true Book.Tick(0.01) down = false
Book.Tick(0.01) Book.Tick(0.01)
eq(W.Entry(1, 2).id, 78) eq(W.Entry(1, 2).max, nil, "Rank 1 is not Max") eq(cursor, nil, "the cursor let go") eq(actions[2], nil)
eq(cellOf("Heroic Strike", 1).spot, "1·2")
eq(cellOf("Heroic Strike", 1).check.shown, true, "that exact id: Rank 1 marked") eq(cellOf("Heroic Strike", "max").check.shown, false, "Max is not")
wheelButtons[2].over = false
-- A quick button counts too; it refreshes when the button changes.
ns.char.quick = { n = 1 }
quickList[1] = { kind = "spell", id = 1680, name = "Whirlwind" } fire("FWT_QUICK", 1)
eq(cellOf("Whirlwind", nil).check.shown, true, "on a quick button: read from its entry, not a slot")
quickList[1] = nil ns.char.quick.n = 0 fire("FWT_LAYOUT", "quick:1")
eq(cellOf("Whirlwind", nil).check.shown, false, "removed: unmarked")
assert(edgeIs(cellOf("Whirlwind", nil), GREY), "removed: grey again") ns.char.quick = nil

-- Cancel: released off the wheel, two ticks later the cursor is cleared and nothing changed.
local before = cleared
press(cellOf("Rend", "max"), 30, 0)
down = false Book.Tick(0.01) eq(Book.Dragging(), true, "one tick: the engine's drop may still run") Book.Tick(0.01)
eq(Book.Dragging(), false) eq(cursor, nil) eq(cleared, before + 1) eq(f.ghost.shown, false, "no snap without a slot")

-- A vertical move from an icon scrolls and picks nothing up, even though the down only came past the app's slop (the
-- origin is where the finger landed); the tap after it is swallowed.
f.scroll.vscroll = 0 f.scroll.h = 100 mouseFocus = bookFrame
down, cursorX, cursorY = false, 400, 300 f.scroll.over = true Book.Tick(0.01)
down, cursorX, cursorY = true, 402, 300 + 12 * DP Book.Tick(0.01)
eq(f.scroll.vscroll, 12 / 0.8, "past the slop: the page already follows from the landing point")
hs1.scripts.OnDragStart(hs1)
cursorY = 300 + 40 * DP Book.Tick(0.01)
eq(f.scroll.vscroll, 40 / 0.8, "the grid follows the finger 1:1") eq(Book.Dragging(), false)
eq(cursor, nil, "vertical from an icon: no pickup") tip.shown = false hs1.scripts.OnClick(hs1) eq(tip.shown, false, "swallowed")
-- Released mid-move: it coasts on, slower each tick, and stops at the end (clamped).
cursorY = 300 + 60 * DP Book.Tick(0.02)
local released = f.scroll.vscroll
down = false Book.Tick(0.02)
local v1 = f.scroll.vscroll - released
Book.Tick(0.02)
local v2 = f.scroll.vscroll - released - v1
assert(v1 > 0 and v2 > 0 and v2 < v1, "a fling coasts on and decelerates")
for _ = 1, 400 do Book.Tick(0.02) end
local maxScroll = f.scroll.vscroll
assert(maxScroll > released and maxScroll <= (Book.Total and Book.Total() or math.huge), "it stops")
Book.Tick(0.02) eq(f.scroll.vscroll, maxScroll, "clamped at the end: still")
-- A new touch stops the coast; a fling up stops at the top.
f.scroll.vscroll = 30
down, cursorX, cursorY = false, 400, 300 Book.Tick(0.01)
down, cursorY = true, 300 - 12 * DP Book.Tick(0.01) cursorY = 300 - 40 * DP Book.Tick(0.02)
down = false Book.Tick(0.02) for _ = 1, 400 do Book.Tick(0.02) end
eq(f.scroll.vscroll, 0, "clamped at the top")
-- The device's order on an icon: the button down at the touch-down point, the cursor already moved, the engine's
-- OnDragStart, all before any OnUpdate (the hover seen last is stale, elsewhere). The cell's own press scrolls 1:1 even
-- if IsMouseButtonDown reads up meanwhile; its up ends it with a coast and swallows the click.
f.scroll.vscroll = 0
down, cursorX, cursorY = false, 900, 100 Book.Tick(0.01)
cursorX, cursorY = 410, 300 down = true hs1.scripts.OnMouseDown(hs1, "LeftButton")
cursorX, cursorY = 412, 300 + 14 * DP hs1.scripts.OnDragStart(hs1)
eq(Book.Dragging(), false, "vertical from an icon: no drag") eq(cursor, nil, "no pickup")
down = false Book.Tick(0.016) eq(f.scroll.vscroll, 14 / 0.8, "the page follows from the touch-down point")
cursorY = 300 + 60 * DP Book.Tick(0.016) eq(f.scroll.vscroll, 60 / 0.8, "1:1 until the cell's up")
hs1.scripts.OnMouseUp(hs1, "LeftButton") hs1.scripts.OnDragStop(hs1)
tip.shown = false hs1.scripts.OnClick(hs1) eq(tip.shown, false, "the click after a scroll is swallowed")
local stopped = f.scroll.vscroll Book.Tick(0.016) assert(f.scroll.vscroll > stopped, "it coasts on")
for _ = 1, 400 do Book.Tick(0.02) end
-- The same order sideways: a drag.
f.scroll.vscroll = 0 now = now + 1
cursorX, cursorY = 410, 300 down = true hs1.scripts.OnMouseDown(hs1, "LeftButton")
cursorX, cursorY = 410 + 14 * DP, 302 hs1.scripts.OnDragStart(hs1)
eq(Book.Dragging(), true, "horizontal from an icon: the drag") eq(f.scroll.vscroll, 0)
down = false Book.Tick(0.01) Book.Tick(0.01)
now = now + 1

-- Horizontal from an icon: a drag, not a scroll.
f.scroll.vscroll = 0
press(hs1, 12 * DP, 2) eq(Book.Dragging(), true, "horizontal from an icon drags") eq(f.scroll.vscroll, 0, "and scrolls nothing")
down = false Book.Tick(0.01) Book.Tick(0.01)
-- Long press (the app's right click), then a vertical move: a drag all the same, with the tooltip first.
now = now + 1
down, cursorX, cursorY = false, 400, 300 Book.Tick(0.01)
local held = f.scroll.vscroll
tip.shown = false hs1.scripts.OnMouseDown(hs1, "RightButton") eq(tip.shown, true, "long press: the tooltip") eq(cursor, nil, "and no pickup yet")
down, cursorY = true, 300 + 20 * DP Book.Tick(0.01)
hs1.scripts.OnDragStart(hs1)
eq(Book.Dragging(), true, "long press then a vertical move drags") eq(f.scroll.vscroll, held, "no scroll")
down = false Book.Tick(0.01) Book.Tick(0.01)
now = now + 1
mouseFocus = UIParent

-- A page dot held 0.5 s mid-drag turns the wheel.
press(hs1, 30, 0)
dots[3].over = true
Book.Tick(0.3) eq(wheelHeader.attrs["state-page"], nil) Book.Tick(0.3)
eq(wheelHeader.attrs["state-page"], 3) dots[3].over = false
down = false Book.Tick(0.01) Book.Tick(0.01)

-- Drag from the wheel ------------------------------------------------------------------------------------------------------
-- An outward drag fires FWT_LIFT with the button's number; nothing is on the cursor, the drag is ours. The book hides at once;
-- the Remove pill shows at the top centre, 140 x 40 dp, under the safe inset.
wheelSets[1] = { [2] = { kind = "spell", id = 284, name = "Heroic Strike", max = true } }
local slotCalls = 0
local realPick, realPlace = PickupAction, PlaceAction
PickupAction = function(...) slotCalls = slotCalls + 1 return realPick(...) end
PlaceAction = function(...) slotCalls = slotCalls + 1 return realPlace(...) end
down = true
fire("FWT_LIFT", 2) eq(cursor, nil, "nothing on the cursor")
eq(bookFrame.shown, false, "the book hides for a wheel drag") eq(Book.Active(), true, "still counts as open") eq(Book.Lifting(), true)
eq(selected[wheelButtons[1]], true, "the wheel lights up")
eq(Book.Right(), 0, "no dock while hidden: the stick comes back for the drag")
eq(f.pill.shown, true) eq(f.pill.name, "ForeverGoRemovePill") eq(f.pill.strata, "FULLSCREEN_DIALOG")
local l, t, w, h = Book.PillRect(1)
near(w, 140 * DP) near(h, 40 * DP) near(l + w / 2, SCREEN_W / 2, "centred") near(t, 20, "at the top safe inset")
-- One simple pill: a dark badge (Blizzard tooltip art) with a red edge, the red X and "Remove"; no frame, capsule or glow.
eq(f.pill.text.text, "Remove") eq(f.pill.template, "BackdropTemplate")
eq(f.pill.icon.atlas, "common-icon-redx", "the plain red X, not the boxed exit button") near(f.pill.icon.w, 24 * DP) eq(f.pill.backdrop.edgeFile, [[Interface\Tooltips\UI-Tooltip-Border]])
near(f.pill.w, 140 * DP) near(f.pill.h, 40 * DP) eq(f.pill.scale, 1) near(f.pill.fill[1], 0.07) near(f.pill.edgeColor[1], 0.7)
local function noGlow() for _, tex in ipairs(f.pill.textures) do assert(not (tex.atlas or ""):find("glow"), "no glow texture") end eq(f.pill.glow, nil) end
noGlow()
local function pillCentre() local q = f.pill.points[1] eq(q[1], "CENTER") near(q[4] * f.pill.scale, SCREEN_W / 2) near(q[5] * f.pill.scale, -(t + h / 2)) end
-- Armed: solid dark red, a brighter edge, 1 -> 1.08 over 0.1 s about its centre; back the same way.
cursorX, cursorY = SCREEN_W / 2, SCREEN_H - (t + h / 2)
eq(Book.OverPill(), true)
f.pill.scripts.OnUpdate(f.pill, 0.05)
near(f.pill.fill[1], 0.42) near(f.pill.fill[4], 1) near(f.pill.edgeColor[1], 1) near(f.pill.scale, 1.04, "half way") pillCentre() noGlow()
f.pill.scripts.OnUpdate(f.pill, 0.05) near(f.pill.scale, 1.08, "armed: 1.08 in 0.1 s") pillCentre()
f.pill.scripts.OnUpdate(f.pill, 0.05) near(f.pill.scale, 1.08, "and stays")
-- The lifted action's ghost follows the finger above the pill (TOOLTIP over FULLSCREEN_DIALOG): the entry's icon.
eq(f.ghost.shown, true, "a ghost while dragging from the wheel") eq(f.ghost.icon.texture, 4, "Heroic Strike's icon, from the entry")
-- Over the pill the ghost sits just under it (armed size, 4 dp gap), never on it: the X and "Remove" stay readable.
eq(f.ghost.strata, "TOOLTIP") near(f.ghost.points[1][4], SCREEN_W / 2)
do
	local _, pt, _, ph = Book.PillRect(1.08)
	near(f.ghost.points[1][5], -(pt + ph + 4 * DP + 22 * DP), "under the pill")
	assert(-f.ghost.points[1][5] - 22 * DP >= pt + ph, "the ghost's top edge is below the pill")
end
cursorX, cursorY = 1, SCREEN_H - 400 f.pill.scripts.OnUpdate()
near(f.ghost.points[1][4], 20 + 22 * DP, "inside the left inset") near(f.ghost.points[1][5], -(400 - 40 * DP), "40 dp above the finger")
cursorX, cursorY = SCREEN_W / 2 + 70 * DP + 11 * DP, SCREEN_H - (t + h / 2)
eq(Book.OverPill(), true, "12 dp slop") cursorX = SCREEN_W / 2 + 70 * DP + 13 * DP eq(Book.OverPill(), false)
f.pill.scripts.OnUpdate(f.pill, 0.05) near(f.pill.scale, 1.04, "on the way back") near(f.pill.fill[1], 0.07, "disarmed") near(f.pill.edgeColor[1], 0.7)
f.pill.scripts.OnUpdate(f.pill, 0.05) near(f.pill.scale, 1, "back to 1") noGlow()

-- Button -> empty button (move): released over button 7, the entry moves there, Max and all; the book comes back.
local function releaseOn(button) if button then button.over = true end Book.LiftTick() down = false Book.LiftTick() if button then button.over = false end end
releaseOn(wheelButtons[7])
eq(W.Entry(1, 7).id, 284) eq(W.Entry(1, 7).max, true, "Max moves with it") eq(W.Entry(1, 2), nil, "the origin is empty")
eq(bookFrame.shown, true) eq(f.pill.shown, false) eq(f.ghost.shown, false, "the ghost goes on release") eq(Book.Lifting(), false)
eq(selected[wheelButtons[1]], false)
near(Book.Right(), (410 + 40) * 0.8 * DP, "docked again on release")

-- Button -> filled button (swap): 7 (Max Heroic Strike) onto 3 (Rend, fixed); each entry changes place.
wheelSets[1][3] = { kind = "spell", id = 772, name = "Rend" }
down = true fire("FWT_LIFT", 7) releaseOn(wheelButtons[3])
eq(W.Entry(1, 3).id, 284) eq(W.Entry(1, 3).max, true) eq(W.Entry(1, 7).id, 772, "Rend in the origin") eq(W.Entry(1, 7).max, nil)

-- Button -> pill (removed).
down = true fire("FWT_LIFT", 3) cursorX, cursorY = SCREEN_W / 2, SCREEN_H - (t + h / 2) releaseOn(nil)
eq(W.Entry(1, 3), nil, "removed") eq(bookFrame.shown, true)

-- Anywhere else: it stays.
down = true fire("FWT_LIFT", 7) cursorX, cursorY = 700, 500 releaseOn(nil)
eq(W.Entry(1, 7).id, 772, "released elsewhere: stays")

-- Book closed: the same pill and ghost (no cursor icon is drawn on touch), the book stays closed.
Book.Close()
eq(Book.Active(), false) eq(Book.Right(), 0, "closed: no dock")
down = true fire("FWT_LIFT", 7)
eq(f.pill.shown, true) eq(bookFrame.shown, false) eq(Book.Active(), true, "the wheel opens both rows for the lift")
releaseOn(wheelButtons[9])
eq(W.Entry(1, 9).id, 772) eq(bookFrame.shown, false, "stays closed")
-- Empty, combat, a vehicle bar: no lift; a release in combat changes nothing.
down = true fire("FWT_LIFT", 1) eq(Book.Lifting(), false, "empty button: nothing to lift")
combat = true fire("FWT_LIFT", 9) eq(Book.Lifting(), false, "combat: no lift") combat = false
wheelOwn = false fire("FWT_LIFT", 9) eq(Book.Lifting(), false, "vehicle bar: not ours") wheelOwn = true
fire("FWT_LIFT", 9) combat = true releaseOn(nil) combat = false eq(W.Entry(1, 9).id, 772, "combat: refused")
eq(slotCalls, 0, "no PickupAction / PlaceAction on a numeric slot")
PickupAction, PlaceAction = realPick, realPlace
down = false

-- Combat: browse only -------------------------------------------------------------------------------------------------------
Book.Open()
press(hs1, 30, 0) eq(Book.Dragging(), true)
combat = true fire("PLAYER_REGEN_DISABLED")
eq(Book.Dragging(), false, "combat ends a book drag") eq(cursor, nil)
eq(f.banner.shown, true) eq(f.banner.text.text, "In combat: browse only. Drag returns after combat.") eq(f.tool.edit.enabled, false)
down = false Book.Tick(0.01)
f.banner:Hide()
press(hs1, 30, 0)
eq(cursor, nil, "no pickup in combat") eq(f.banner.shown, true, "the banner says why") down = false Book.Tick(0.01)
now = now + 1 hs1.scripts.OnClick(hs1) eq(tip.owner, hs1, "tooltips still work") eq(tip.shown, true)
-- With the HUD the book's tooltip sits over the chat like all of ours (Hud.lua ns.TipPlace), owned by the cell.
ns.TipPlace = function(t) t:ClearAllPoints() t:SetPoint("BOTTOMLEFT", "chat") end
now = now + 1 hs1.scripts.OnClick(hs1)
eq(tip.owner, hs1) eq(tip.points[1][2], "chat", "the book's tooltip over the chat") eq(tip.shown, true)
ns.TipPlace = nil
f.tabs[2].scripts.OnClick(f.tabs[2]) eq(f.tabs[2].checked, true, "tabs still switch pages") f.tabs[1].scripts.OnClick(f.tabs[1])
f.tool.edit.scripts.OnClick() eq(entered, 0, "no Edit UI in combat") eq(bookFrame.shown, true)
combat = false fire("PLAYER_REGEN_ENABLED")
eq(f.banner.shown, false) eq(f.tool.edit.enabled, true)

-- Edit UI: closes the book, enters our Edit Mode; its Exit reopens the book, not the hub.
do
	local button = wheelButtons[6]
	now = now + 1
	assert(Book.ChooseSlot(button) and Book.Chosen(button) and selected[button])
	eq(bookFrame.title.text, "Choose for slot 6")
	assert(Book.ChooseSlot(button) and not Actions.Picking(), "tap the same slot to cancel")
	Book.ChooseSlot(button)
	fire("FWT_PAGE", 2)
	assert(not Actions.Picking() and not selected[button], "page change cancels the choice")
	Book.ChooseSlot(button)
	hsMax.scripts.OnClick(hsMax)
	assert(W.Entry(1, 6).max and W.Entry(1, 6).id == 284 and not selected[button])
	assert(Book.IsOpen() and not Actions.Picking(), "stay open for another assignment")
	Book.ChooseSlot(button)
	hs1.scripts.OnClick(hs1)
	assert(not W.Entry(1, 6).max and W.Entry(1, 6).id == hs1.entry.spell, "fixed rank replaces Max")
	Book.ChooseSlot(button)
	combat = true fire("PLAYER_REGEN_DISABLED")
	assert(not Actions.Picking() and not Book.ChooseSlot(button), "combat cancels the selection")
	combat = false fire("PLAYER_REGEN_ENABLED")
	Book.ChooseSlot(button)
	Book.Close(true)
	assert(not Actions.Picking() and not hubOpen, "closing a wheel pick does not open the Buttons hub")
	Book.Open()
end
local pages = #hubPages
f.tool.edit.scripts.OnClick()
eq(bookFrame.shown, false) eq(entered, 1)
editBack() eq(bookFrame.shown, true, "Exit comes back to the book") eq(#hubPages, pages, "never the hub")
Book.Close()

-- Picker (the Buttons page): the title names it, a tap picks and closes, drag is off; the close button cancels back to Buttons.
local picked
Actions.Pick("Bags", function(item) picked = item end)
Book.Open()
eq(bookFrame.title.text, "Choose for Bags")
press(hs1, 30, 0) eq(cursor, nil, "no drag while picking") down = false Book.Tick(0.01)
hs1 = cellOf("Heroic Strike", 1)
hs1.scripts.OnClick(hs1)
eq(picked.spell, 78) eq(bookFrame.shown, false) eq(Actions.Picking(), nil)
Actions.Pick("Bags", function() picked = "no" end)
Book.Open()
bookFrame.ClosePanelButton.scripts.OnClick()
eq(bookFrame.shown, false) eq(Actions.Picking(), nil) eq(hubPages[#hubPages], "buttons") eq(picked.spell, 78, "cancel picks nothing")

-- Book -> open world: a new quick button with that action, centred on the release point ------------------------------------
Book.Open()
mouseFocus = WorldFrame
f.scroll.scripts.OnMouseWheel(nil, -1) eq(f.scroll.vscroll, 84)
local rendMax = cellOf("Rend", "max")
press(rendMax, 30, 0)
-- Where the book was is world now: a drop there makes a quick button too.
bookFrame.over = true
cursorX, cursorY = 900, 400 Book.Tick(0.01)
eq(f.spot.shown, true, "a faint quick-button outline where it will land") near(f.spot.w, 32 * DP)
near(f.spot.points[1][4], 900) near(f.spot.points[1][5], -(768 - 400))
down = false Book.Tick(0.01) Book.Tick(0.01)
eq(quickN, 1) eq(quickList[1].kind, "spell") eq(quickList[1].id, 772, "the entry on the new button") eq(quickList[1].max, true, "a Max entry stays Max")
eq(quickList[1].name, "Rend") eq(actions[121], nil, "no action slot")
eq(movedQuick[1].id, "quick:1") near(movedQuick[1].l, 900 - 16 * DP) near(movedQuick[1].t, (768 - 400) - 16 * DP, "centred on the finger")
eq(cursor, nil) eq(f.spot.shown, false)
eq(bookFrame.shown, true, "back after the drop") eq(Book.Page(), "spellbook") eq(f.scroll.vscroll, 84, "on the same scroll")
-- Inside the old book rect (the book hidden for the drag): a quick button there.
press(rendMax, 30, 0) cursorX, cursorY = 100, 400 Book.Tick(0.01) eq(f.spot.shown, true, "the book's space is world now")
down = false Book.Tick(0.01) Book.Tick(0.01)
eq(quickN, 2) near(movedQuick[2].l, 100 - 16 * DP, "dropped where the book was") quickN = 1 quickList[2] = nil
bookFrame.over = false
-- The release on the world emptied the cursor (the client dropped it): the entry is read from the book, the button holds Rend.
press(rendMax, 30, 0) cursorX, cursorY = 900, 400 Book.Tick(0.01)
down = false cursor = nil Book.Tick(0.01)
eq(quickN, 2) eq(quickList[2].id, 772, "never an empty button") quickN = 1 quickList[2] = nil movedQuick = {}
-- Over other UI (not world): no button, the drag cancels as before.
mouseFocus = UIParent
press(rendMax, 30, 0) cursorX, cursorY = 900, 400 Book.Tick(0.01) eq(f.spot.shown, false, "no outline over UI")
down = false Book.Tick(0.01) Book.Tick(0.01)
eq(quickN, 1, "no button over UI") eq(cursor, nil)
-- Cancel from another page: the same page and scroll come back.
f.tabs[2].scripts.OnClick(f.tabs[2])
press(cellOf("Attack", nil), 30, 0) eq(bookFrame.shown, false) eq(f.ghost.icon.texture, 1, "Attack's icon")
down = false Book.Tick(0.01) Book.Tick(0.01)
eq(bookFrame.shown, true) eq(Book.Page(), "general", "the same tab after a cancel")
-- Every source's ghost: its own icon, read before the pickup; never the question mark (path or file id 134400) or nil.
local function noQuestion(tex, what) assert(tex ~= nil and tex ~= [[Interface\Icons\INV_Misc_QuestionMark]] and tex ~= 134400, what) end
noQuestion(f.ghost.icon.texture, "a General spell")
f.tabs[3].scripts.OnClick(f.tabs[3])
press(cellOf("Mine", nil), 30, 0) eq(f.ghost.icon.texture, 7, "a macro: its icon") noQuestion(f.ghost.icon.texture, "a macro")
down = false Book.Tick(0.01) Book.Tick(0.01)
f.tabs[4].scripts.OnClick(f.tabs[4])
press(cellOf("Target enemy", nil), 30, 0) eq(f.ghost.icon.texture, "go", "a Go action: its icon") down = false Book.Tick(0.01) Book.Tick(0.01)
f.tabs[1].scripts.OnClick(f.tabs[1])
press(cellOf("Heroic Strike", 1), 30, 0) eq(f.ghost.icon.texture, 4, "a rank: its spell's icon") down = false Book.Tick(0.01) Book.Tick(0.01)
C_Item = { GetItemIconByID = function(id) return id == 1 and 135 or 134400 end }
eq(Book.IconOf({ item = 1, icon = 9 }), 135, "an item: its icon")
eq(Book.IconOf({ item = 2, icon = 9 }), 9, "the item API's question mark: the listed icon")
eq(Book.IconOf({ item = 2, icon = 134400 }), [[Interface\Icons\INV_Misc_Book_09]], "never the question mark")
eq(Book.IconOf({ spell = 999, icon = [[Interface\Icons\INV_Misc_QuestionMark]] }), [[Interface\Icons\INV_Misc_Book_09]])
C_Item = nil
-- Full: a native error, nothing placed.
quickN, mouseFocus = 3, WorldFrame
press(rendMax, 30, 0) cursorX, cursorY = 900, 400 Book.Tick(0.01) down = false Book.Tick(0.01) Book.Tick(0.01)
eq(quickN, 3) eq(uiErrors[#uiErrors], "No room for another quick button") eq(cursor, nil, "cleared")
quickN, mouseFocus, movedQuick = 1, UIParent, {}
quickList = { { kind = "spell", id = 772, name = "Rend", max = true } }
ns.char.quick = { n = 1 }

-- Quick button drag ---------------------------------------------------------------------------------------------------------
-- Slot-free: OnDragStart only marks "lift" with the button's number; nothing goes on the cursor. Not in Edit Mode or combat.
eq(#quickHeader.wraps, 12) eq(quickHeader.wraps[1].script, "OnDragStart") assert(quickHeader.wraps[1].body:find("PlayerInCombat", 1, true))
assert(quickHeader.wraps[1].body:find('GetAttribute("editing") == 1', 1, true), "no drag in Edit Mode")
assert(Book.QUICK_DRAG:find('GetAttribute("lock") == 1 and not IsModifiedClick("PICKUPACTION")', 1, true), "QUICK_DRAG honours lock")
assert(not quickHeader.wraps[1].body:find("action", 1, true), "no action slot in the drag") eq(_G.ForeverywhereTouchQuick2.attrs.fgquick, 2)
eq(quickHeader.attrs.lock, 0, "lock off by default")
lockButtons = true
fire("FWT_SETTING", "lockButtons")
eq(quickHeader.attrs.lock, 1, "FWT_SETTING lockButtons writes lock")
lockButtons = false
fire("FWT_SETTING", "lockButtons")
eq(quickHeader.attrs.lock, 0, "lockButtons off clears lock")
fire("FWT_EDIT", true) eq(quickHeader.attrs.editing, 1) fire("FWT_EDIT", false) eq(quickHeader.attrs.editing, 0)
-- Moves only after a hold: the app's 450 ms right click (a right down on the button's hook arms the header), then the left
-- down when the finger moves on and the drag. The owner is the header; "lift" stays here so no lift starts.
do
	local scripts = {}
	for _, w in ipairs(quickHeader.wraps) do if w.button == _G.ForeverywhereTouchQuick1 then scripts[w.script] = w.body end end
	local owner = {}
	function owner:GetAttribute(k) if k == "lift" then return self.lift end return quickHeader.attrs[k] end
	function owner:SetAttribute(k, v) if k == "lift" then self.lift = v else quickHeader.attrs[k] = v end end
	local env = setmetatable({ owner = owner, PlayerInCombat = function() return combat end, IsModifiedClick = function() return false end }, { __index = _G })
	local function run(script, b) return assert(load("local self = ...\n" .. scripts[script], script, "t", env))({ GetAttribute = function() return b end }) end
	local function press(b, mouse) local q = _G["ForeverywhereTouchQuick" .. b] q.hooks.OnMouseDown(q, mouse) end
	local function drag(b) owner.lift = nil press(b, "LeftButton") run("OnDragStart", b) return owner.lift end
	eq(drag(1), nil, "a drag without a hold does not move")
	press(1, "RightButton")
	eq(quickHeader.attrs.armed, 1, "the hold arms its own button")
	eq(drag(1), 1, "held, then dragged: it moves")
	eq(drag(1), nil, "a hold counts once")
	press(1, "RightButton") run("OnLeave", 1)
	eq(drag(1), nil, "a hold let go (the leave) does not arm the next drag")
	press(1, "RightButton") run("OnHide", 1)
	eq(drag(1), nil, "a hidden button's hold does not arm the next drag")
	press(2, "RightButton")
	eq(drag(1), nil, "another button's hold does not move this one")
	quickHeader.attrs.lock = 1 press(1, "RightButton") eq(drag(1), nil, "lockButtons: a hold does not move it either") quickHeader.attrs.lock = 0
	quickHeader.attrs.editing = 1 press(1, "RightButton") eq(drag(1), nil, "no move in Edit Mode") quickHeader.attrs.editing = 0
	combat = true press(1, "RightButton") eq(quickHeader.attrs.armed, nil, "no arm in combat") combat = false
	press(1, "RightButton") combat = true eq(drag(1), nil, "no move in combat") combat = false
	eq(quickHeader.attrs.armed, nil, "a refused drag still spends the hold")
end
slotCalls = 0
PickupAction = function(...) slotCalls = slotCalls + 1 return realPick(...) end
PlaceAction = function(...) slotCalls = slotCalls + 1 return realPlace(...) end
local function lift(i)
	down = true
	quickHeader:SetAttribute("lift", i)
	Book.LiftTick()
end
local function release(x, y) cursorX, cursorY = x, y Book.LiftTick() down = false Book.LiftTick() end
-- On the pill: the Remove pill and the ghost show (the book hides), and the button goes.
eq(bookFrame.shown, true)
lift(1)
eq(f.pill.shown, true, "the same Remove pill") eq(f.ghost.shown, true) eq(f.ghost.icon.texture, 5, "the entry's icon") eq(cursor, nil, "nothing on the cursor")
eq(bookFrame.shown, false, "the book makes way")
near(_G.ForeverywhereTouchQuick1.alpha, 0.4, "the dragged button dims in place")
local pl, pt, pw, ph = Book.PillRect(1)
release(pl + pw / 2, SCREEN_H - (pt + ph / 2))
near(_G.ForeverywhereTouchQuick1.alpha, 1, "full again on release")
eq(removedQuick[1], 1, "dropped on the pill: removed") eq(f.pill.shown, false) eq(bookFrame.shown, true, "the book comes back")
-- Elsewhere: the button moves there, saved through EditMode.MoveTo, its entry unchanged.
quickN, quickList = 1, { { kind = "spell", id = 772, name = "Rend", max = true } }
lift(1)
release(700, 500)
eq(quickList[1].id, 772) eq(#removedQuick, 1, "not removed")
eq(movedQuick[1].id, "quick:1") near(movedQuick[1].l, 700 - 16 * DP) near(movedQuick[1].t, (768 - 500) - 16 * DP, "moved there and saved")
-- On an empty wheel button: the entry goes into the wheel's set (Max stays Max), the quick button goes.
wheelSets[1] = {}
lift(1)
cursorX, cursorY = 1500, 100 wheelButtons[5].over = true Book.LiftTick()
eq(f.hot.shown, true, "the wheel slot under the finger is lit")
down = false Book.LiftTick() wheelButtons[5].over = false
eq(W.Entry(1, 5).id, 772, "on the wheel") eq(W.Entry(1, 5).max, true, "Max stays Max") eq(removedQuick[2], 1, "converted: the quick button goes")
eq(cursor, nil) eq(f.hot.shown, false)
-- On a filled wheel button: the quick button takes what it held.
quickN, quickList, wheelSets[1][6] = 1, { { kind = "spell", id = 772, name = "Rend" } }, { kind = "spell", id = 78 }
lift(1) wheelButtons[6].over = true Book.LiftTick() down = false Book.LiftTick() wheelButtons[6].over = false
eq(W.Entry(1, 6).id, 772) eq(quickList[1].id, 78, "swapped into the quick button") eq(#removedQuick, 2, "kept") eq(cursor, nil)
eq(slotCalls, 0, "no action slot picked up or placed")
PickupAction, PlaceAction = realPick, realPlace
-- An empty quick button drags too, as the empty disc: on the pill it goes, elsewhere it moves.
quickN, quickList, removedQuick, movedQuick = 2, { quickList[1] }, {}, {}
lift(2)
eq(f.pill.shown, true) eq(f.ghost.icon.texture, nil, "the empty disc, no icon")
release(pl + pw / 2, SCREEN_H - (pt + ph / 2))
eq(removedQuick[1], 2, "an empty button on the pill: removed")
quickN = 2 lift(2) release(600, 300) eq(movedQuick[1].id, "quick:2", "an empty button elsewhere: moved")
-- In combat a release changes nothing.
combat = true lift(1) release(pl + pw / 2, SCREEN_H - (pt + ph / 2)) eq(#removedQuick, 1, "combat: refused") combat = false
ns.char.quick = nil

-- Wheel -> a quick button: they swap (the slot takes the quick button's entry), the quick button lit as the landing spot.
local q1 = _G.ForeverywhereTouchQuick1
quickN, quickList, movedQuick, wheelSets[1][4] = 1, { { kind = "spell", id = 772, name = "Rend" } }, {}, { kind = "spell", id = 78, max = true }
q1.shown, q1.over, q1.w, cursorX, cursorY = true, true, 40, 300, 300
q1.GetCenter = function() return 300, 400 end
down = true fire("FWT_LIFT", 4) Book.LiftTick()
eq(f.hot.shown, true, "the quick button under the finger is lit")
down = false Book.LiftTick() q1.over = false
eq(quickList[1].id, 78) eq(quickList[1].max, true, "Max stays Max") eq(W.Entry(1, 4).id, 772, "the slot takes the quick entry")
eq(quickN, 1, "no new button") eq(#movedQuick, 0, "nothing moved")
-- Wheel -> open world: a new quick button there takes it and the slot empties.
mouseFocus = WorldFrame
down, cursorX, cursorY = true, 700, 500 fire("FWT_LIFT", 4) Book.LiftTick()
eq(f.spot.shown, true, "the new button's outline") eq(f.hot.shown, false)
down = false Book.LiftTick()
eq(quickN, 2) eq(quickList[2].id, 772, "a new quick button") eq(W.Entry(1, 4), nil, "the wheel slot is emptied")
eq(movedQuick[1].id, "quick:2", "placed where it was dropped") eq(f.spot.shown, false)
-- Full: a native error, the slot keeps it.
quickN, wheelSets[1][4] = 3, { kind = "spell", id = 78 }
down = true fire("FWT_LIFT", 4) Book.LiftTick() down = false Book.LiftTick()
eq(W.Entry(1, 4).id, 78, "full: stays on the wheel") eq(uiErrors[#uiErrors], "No room for another quick button")
-- Combat: refused.
quickN = 1 down = true fire("FWT_LIFT", 4) Book.LiftTick() combat = true down = false Book.LiftTick() combat = false
eq(W.Entry(1, 4).id, 78) eq(quickN, 1, "combat: nothing made")
mouseFocus, q1.shown = UIParent, false

-- Book drag onto the Remove pill: the pill shows for book drags too; a release on it cancels (nothing made, nothing changed)
-- and the book comes back.
Book.Open()
local wheelBefore, quickBefore = W.Entry(1, 2), quickN
press(hs1, 30, 0) eq(f.pill.shown, true, "the Remove pill shows for a book drag") eq(bookFrame.shown, false)
mouseFocus = WorldFrame
cursorX, cursorY = pl + pw / 2, SCREEN_H - (pt + ph / 2) Book.Tick(0.01)
eq(f.spot.shown, false, "on the pill: no new-button outline")
down = false Book.Tick(0.01) Book.Tick(0.01)
eq(Book.Dragging(), false) eq(cursor, nil, "the cursor let go") eq(quickN, quickBefore, "no quick button") eq(W.Entry(1, 2), wheelBefore)
eq(f.pill.shown, false) eq(bookFrame.shown, true, "the book comes back")
mouseFocus = UIParent

-- A wheel entry whose icon reads as nothing: the ghost still never shows the question mark.
Book.Open()
wheelSets[1][3] = { kind = "spell", id = 999 }
down = true fire("FWT_LIFT", 3)
eq(f.ghost.shown, true) eq(f.ghost.icon.texture, [[Interface\Icons\INV_Misc_Book_09]], "a wheel entry: never the question mark")
down = false Book.LiftTick() Book.LiftTick()

-- Macros with one name (issue #5): two called " " are two cells; a tap and a drag each place their own, and only placed ones are
-- marked.
do
	local names, bodies = { " ", " ", "Mine" }, { "/cast A", "/cast B", "/cast M" }
	GetNumMacros = function() return #names, 0 end
	GetMacroInfo = function(i) if names[i] then return names[i], 70 + i, bodies[i] end end
	wheelSets[1] = {}
	fire("UPDATE_MACROS")
	Book.Close() Book.Open()
	f.tabs[3].scripts.OnClick(f.tabs[3])
	local function cell(index) for _, c in ipairs(f.cells) do if c.shown and c.entry and c.entry.index == index then return c end end end
	local function marks() return tostring(cell(1).check.shown) .. "," .. tostring(cell(2).check.shown) .. "," .. tostring(cell(3).check.shown) end
	eq(shownLabels(), " , ,Mine") eq(marks(), "false,false,false")
	eq(cell(2).icon.texture, 72, "its own icon")
	now = now + 1
	eq(Book.ChooseSlot(wheelButtons[1]), true) cell(2).scripts.OnClick(cell(2))
	eq(W.Entry(1, 1).index, 2) eq(W.Entry(1, 1).body, "/cast B") eq(marks(), "false,true,false", "only that one")
	press(cell(1), 30, 0) eq(f.ghost.icon.texture, 71)
	wheelButtons[2].over = true Book.Tick(0.01) down = false
	wheelButtons[2].scripts.OnReceiveDrag(wheelButtons[2]) Book.Tick(0.01) wheelButtons[2].over = false
	eq(W.Entry(1, 2).index, 1, "a drag") eq(W.Entry(1, 1).index, 2) eq(marks(), "true,true,false")
	now = now + 1
end

-- Layering, with the client's rules: a higher strata covers a lower one, in one strata the window raised last is in front. A game
-- window opened over the book covers it, and a swipe there does not scroll the book.
do
	local RANK = { MEDIUM = 1, HIGH = 2, DIALOG = 3 }
	local character, options = frame("Frame"), frame("Frame")
	character.strata, options.strata = "MEDIUM", "HIGH"
	ns.WindowStrata = function() return options.shown and "HIGH" or character.shown and "MEDIUM" or nil end
	local function inFront(a, b)
		if a.strata ~= b.strata then return RANK[a.strata] > RANK[b.strata] end
		return a.order > b.order
	end
	local function open(window) window:Show() window:Raise() Book.Tick(0.01) end
	local function tap(target) mouseFocus = target fire("GLOBAL_MOUSE_DOWN", "LeftButton") end
	Book.Close() open(character) Book.Open()
	assert(inFront(bookFrame, character), "the book opens in front")
	open(character) assert(inFront(character, bookFrame), "a window opened after the book is in front of it")
	tap(character) assert(inFront(character, bookFrame), "a tap on it leaves it there")
	f.scroll.vscroll, f.scroll.over, cursorX, cursorY = 0, true, 300, 300
	Book.Tick(0.01) down = true cursorY = 400 Book.Tick(0.01) eq(f.scroll.vscroll, 0, "a swipe on the window in front")
	down = false Book.Tick(0.01)
	tap(f.cells[1]) assert(inFront(bookFrame, character), "a tap on the book brings it back")
	open(options) assert(inFront(options, bookFrame))
	tap(bookFrame) assert(inFront(bookFrame, options), "Options and Collections are a strata up: the book follows")
	options:Hide() open(character)
	assert(inFront(character, bookFrame), "with Options gone a new window is in front again")
	character:Hide() ns.WindowStrata, mouseFocus = noop, UIParent
end

-- Toggle.
Book.Close() Book.Toggle() eq(bookFrame.shown, true) Book.Toggle() eq(bookFrame.shown, false)
print("spellbook_spec: ok")
