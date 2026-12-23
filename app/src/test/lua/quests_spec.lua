dofile("app/src/test/lua/guard.lua")
unpack = unpack or table.unpack
-- Run from the repo root: lua app/src/test/lua/quests_spec.lua
local ADDON = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local combat, now, session = false, 100, true
local cursor, mouseDown = 0, false
InCombatLockdown = function() return combat end
GetTime = function() return now end
GetCursorPosition = function() return 0, cursor end
IsMouseButtonDown = function() return mouseDown end

-- Frames: data fields are lowercase, methods capitalised; an unknown method is a no-op.
local Frame = {}
local function noop() end
local function new(kind, name, parent)
	local f = { kind = kind, name = name, parent = parent, points = {}, w = 0, h = 0, scale = 1, shown = true, attrs = {}, scripts = {}, scroll = 0 }
	return setmetatable(f, { __index = function(_, k)
		if Frame[k] then return Frame[k] end
		if type(k) == "string" and k:match("^%u") then return noop end
	end })
end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:GetWidth() return self.w end
function Frame:GetHeight() return self.h end
function Frame:SetPoint(...) self.points[#self.points + 1] = { ... } end
function Frame:ClearAllPoints() self.points = {} end
function Frame:GetPoint(i) return unpack(self.points[i or 1]) end
function Frame:GetNumPoints() return #self.points end
function Frame:SetScale(s) self.scale = s end
function Frame:GetScale() return self.scale end
function Frame:GetEffectiveScale() return 1 end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:SetFrameLevel(n) self.level = n end
function Frame:EnableMouse(on) self.mouse = on end
function Frame:SetAlpha(a) self.alpha = a end
function Frame:SetParent(p) self.parent = p end
function Frame:GetParent() return self.parent end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:IsShown() return self.shown end
function Frame:SetShown(on) self.shown = not not on end
function Frame:SetScript(which, fn) self.scripts[which] = fn end
function Frame:SetAttribute(k, v) self.attrs[k] = v end
function Frame:GetAttribute(k) return self.attrs[k] end
function Frame:SetScrollChild(c) self.child = c end
function Frame:GetScrollChild() return self.child end
function Frame:SetVerticalScroll(y) self.scroll = y end
function Frame:GetVerticalScroll() return self.scroll end
function Frame:IsMouseOver() return self.over end
function Frame:SetText(v) self.text = v end
function Frame:GetText() return self.text end
function Frame:GetStringHeight() return 12 end
function Frame:SetTextColor(...) self.color = { ... } end
function Frame:SetAtlas(a) self.atlas, self.texture = a, nil end
function Frame:GetAtlas() return self.atlas end
function Frame:SetTexCoord(...) self.coords = { ... } end
function Frame:SetVertexColor(...) self.vertex = { ... } end
function Frame:SetAllPoints(to) self.allPoints = to end
function Frame:SetColorTexture(...) self.color = { ... } end
function Frame:SetTexture(t) self.texture, self.atlas = t, nil end
function Frame:CreateTexture() return new("Texture", nil, self) end
function Frame:CreateMaskTexture() return new("MaskTexture", nil, self) end
function Frame:CreateFontString(_, _, font) local fs = new("FontString", nil, self) fs.font = font return fs end

CreateFrame = function(kind, name, parent, template)
	local f = new(kind, name, parent)
	f.template = template
	if name then _G[name] = f end
	return f
end
UIParent = new("Frame", "UIParent")
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function flush() local list = timers timers = {} for _, fn in ipairs(list) do fn() end end
local drivers = {}
RegisterStateDriver = function(f, _, v) drivers[f] = v end
UnregisterStateDriver = function(f) drivers[f] = nil end
CooldownFrame_Set = function(cd, start, duration) cd.cd = { start, duration } end
GetQuestLogSpecialItemCooldown = function() return 5, 30, 1 end

local handlers, waiting = {}, {}
local screenW, screenH = 1734, 768
local ns = {
	app = {},
	app = {}, db = { hud = {} }, char = {},
	flags = { hud = true, hudTracker = true, questBox = true, hudUnitFrames = true, touch = true },
	Screen = function() return screenW, screenH end,
	Rect = function() return nil end,
	WHEEL_REACH_DP = 231.1,
	Print = function() end,
}
function ns.Session() return session end
function ns.On(key) return session and not not ns.flags[key] end
function ns.Dp(v) return v * screenH / 384 end
function ns.Cutout() return ns.Dp(37) end
function ns.Grid()
	return { w = screenW, h = screenH, L = ns.Cutout() + ns.Dp(10), T = ns.Dp(10), R = ns.Dp(16), B = ns.Dp(10), gap = ns.Dp(8), cluster = ns.Dp(16) }
end
function ns.Element(def) ns.def = def return def end
function ns.Listen(event, fn) handlers[event] = handlers[event] or {} table.insert(handlers[event], fn) end
function ns.AfterCombat(key, fn) if combat then waiting[key] = fn else fn() end end
local function fire(event, ...) for _, fn in ipairs(handlers[event] or {}) do fn(...) end end
-- Core.lua's helpers, as shipped.
function ns.Raw(frame, method, ...) return (frame[method .. "Base"] or frame[method])(frame, ...) end
function ns.MoveBlizz(frame, point, x, y, scale)
	if not (frame and frame.SetPoint) or (ns.CanTouch and not ns.CanTouch(frame)) then return false end
	if scale then ns.Raw(frame, "SetScale", scale) end
	local s = frame.GetScale and frame:GetScale() or 1
	ns.Raw(frame, "ClearAllPoints")
	ns.Raw(frame, "SetPoint", point, UIParent, point, x / s, y / s)
	return true
end
local function endCombat()
	combat = false
	local jobs = waiting
	waiting = {}
	for _, fn in pairs(jobs) do fn() end
end
local function near(a, b, msg) assert(math.abs(a - b) < 1e-3, msg .. ": " .. tostring(a) .. " vs " .. tostring(b)) end

-- Modern quest API: 11 in progress, 12 complete, 13 with five objectives and a usable item. Log index 1 is a header.
local quests = {
	[11] = { index = 2, title = "Boars", level = 5, objectives = { { text = "3/8 Boar slain", finished = false }, { text = "Tusk", finished = true } } },
	[12] = { index = 3, title = "Done", level = 7, complete = true, objectives = {} },
	[13] = { index = 4, title = "Many", level = 0, item = "|cffffffff|Hitem:5555::|h[Rod]|h|r", objectives = {} },
}
for i = 1, 5 do quests[13].objectives[i] = { text = "Part " .. i, finished = false } end
local watches, removed, distances = { 11, 12, 13 }, {}, nil
local function byIndex(index) for id, q in pairs(quests) do if q.index == index then return id, q end end end
local modernApi = {
	GetNumQuestWatches = function() return #watches end,
	GetQuestIDForQuestWatchIndex = function(i) return watches[i] end,
	GetLogIndexForQuestID = function(id) return quests[id] and quests[id].index end,
	GetInfo = function(index)
		if index == 1 then return { title = "Elwynn", isHeader = true } end
		local id, q = byIndex(index)
		return q and { title = q.title, level = q.level, questID = id }
	end,
	GetQuestObjectives = function(id) return quests[id].objectives end,
	IsComplete = function(id) return quests[id].complete end,
	GetNumQuestLogEntries = function() return 4 end,
	RemoveQuestWatch = function(id) removed[#removed + 1] = "id" .. id end,
}
C_QuestLog = modernApi
GetQuestLogSpecialItemInfo = function(index) local _, q = byIndex(index) if q and q.item then return q.item, 134400, 1, false end end

-- Blizzard font objects for the fallback chain: no tracker fonts, no atlases on this load.
GameFontNormalMed2, ObjectiveFont, GameFontHighlightSmall, GameFontNormal = {}, {}, {}, {}

local home = new("Frame", "home")
ObjectiveTrackerFrame = new("Frame", nil, home)
ObjectiveTrackerFrame.w, ObjectiveTrackerFrame.h = 260, 800
ObjectiveTrackerFrame:SetPoint("TOPLEFT", home, "TOPLEFT", 3, -4)

ForeverGoUI = ns

ForeverGoUI = ns
assert(loadfile(TOUCH .. "Hud.lua"))("ForeverGo", ns)
ForeverGoUI = ns
assert(loadfile(TOUCH .. "Quests.lua"))("ForeverGo", ns)
local Q = ns.Quests
local box, header, scroll, child = Q.frame, Q.header, Q.scroll, Q.child
assert(box and box.name == "ForeverywhereTouchQuests" and scroll.kind == "ScrollFrame" and scroll.child == child, "box: our scroll frame and child")

-- Blizzard fonts and art, with fallbacks.
assert(Q.fonts.header == "GameFontNormalMed2" and Q.fonts.line == "ObjectiveFont", "fallback fonts: GameFontNormalMed2 header, ObjectiveFont lines")
assert(header.text.font == "GameFontNormalMed2", "header text uses the header font object")
assert(Q.art.header == nil and header.art.texture == [[Interface\Common\UI-TooltipDivider-Transparent]], "no header atlas: Blizzard underline")

-- Box placed at ns.HudRects().tracker, Blizzard tracker parked.
local function checkRect(w, h)
	screenW, screenH = w, h
	fire("FWT_SCREEN")
	local rect, s = ns.HudRects().tracker, ns.Dp(160) / 260
	near(box.scale, s, w .. ": box scale")
	local point, rel, relPoint, x, y = unpack(box.points[1])
	assert(point == "TOPLEFT" and rel == UIParent and relPoint == "TOPLEFT", w .. ": anchored TOPLEFT on UIParent")
	near(x * s, rect.l, w .. ": box left = tracker rect")
	near(y * s, -rect.t, w .. ": box top = tracker rect")
	near(box.w * s, ns.Dp(150), w .. ": box 150 dp wide")
	near(box.h * s, rect.h, w .. ": box height = tracker rect")
	assert(box.shown, w .. ": box shown")
end
fire("FWT_READY")
checkRect(1734, 768)
checkRect(1472, 652)
local parked = ObjectiveTrackerFrame.parent
assert(parked ~= home and parked.shown == false, "Blizzard tracker parked on a hidden parent")
assert(ns.TrackerBox() == box, "tabs target the quest box")
assert(not _G.ForeverywhereTouchTrackerClip or _G.ForeverywhereTouchTrackerClip.shown == false, "tracker clip unused")
flush()

-- Header and rows.
assert(header.text.text == "Quests · 3", "header count: " .. tostring(header.text.text))
local rows, items = Q.rows, Q.items
local function dp(v) return v * 260 / 160 end
local r1, r2, r3 = rows[1], rows[2], rows[3]
assert(r1.title.text == "[5] Boars" and r1.title.font == "ObjectiveFont", "title: [level] Title in the line font")
assert(r1.lines[1].text == "- 3/8 Boar slain" and r1.lines[2].text == "- Tusk" and not r1.lines[3].shown, "objectives with a dash")
near(r1.lines[1].color[1], 0.8, "objective in tracker grey-white")
near(r1.lines[2].color[1], 0.6, "finished objective dimmed")
near(r1.title.color[1], 0.75, "title in the tracker header colour")
assert(r1.icon.shown == false and r2.icon.shown == true and r2.icon.texture == [[Interface\GossipFrame\ActiveQuestIcon]], "turn-in icon on complete quests only")
assert(r2.lines[1].text == "Ready for turn-in" and not r2.lines[2].shown, "complete: one ready line")
assert(r2.lines[1].color[2] == 1 and r2.lines[1].color[1] < 0.5, "ready line green")
assert(r3.title.text == "Many" and r3.lines[3].text == "- Part 3" and r3.lines[4].text == "..." and r3.lines[4].shown, "3-line cap then ...")
assert(r1.h >= dp(28) - 1e-6, "row at least 28 dp")
local p1, p2 = r1.points[1], r2.points[1]
near(-p2[5], -p1[5] + r1.h + dp(6), "6 dp between quests")
local lines = Q.Lines({ title = "X", level = 3, objectives = { { text = "a" }, { text = "b" }, { text = "c" }, { text = "d", done = true } } })
assert(#lines.rows == 4 and lines.rows[4].more and lines.title == "[3] X", "Lines caps at 3 + more")

-- No fade band or shadow strip at the bottom, and the list ends on a whole quest.
assert(Q.fade == nil, "no bottom fade")
local gap, header20 = dp(6), dp(20) + dp(2)
local boxH = box.h
box.h = header20 + r1.h + gap + r2.h * 0.5
Q.ScrollTo(0)
near(scroll.h, r1.h, "view ends on the bottom of row 1, not through row 2")
box.h = header20 + r1.h + gap + r2.h + 0.5
Q.ScrollTo(0)
near(scroll.h, r1.h + gap + r2.h, "view ends on the bottom of row 2")
box.h = header20 + r1.h + gap + r2.h + gap + r3.h + 1
Q.ScrollTo(0)
near(scroll.h, r1.h + gap + r2.h + gap + r3.h, "all three fit")
near(child.h, r1.h + gap + r2.h + gap + r3.h, "no trailing gap in the content")
box.h = boxH
local anchors = {}
for _, p in ipairs(scroll.points) do anchors[p[1]] = p[2] end
assert(anchors.TOPLEFT == header and anchors.TOPRIGHT == header and not anchors.BOTTOMRIGHT, "scroll hangs from the header, height set by us")

-- Combat repaints texts only: no size, anchor or shown call on a row's regions.
local moves = 0
for _, row in ipairs({ r1, r2, r3 }) do
	local fsList = { row.title, row.icon, unpack(row.lines) }
	for _, region in ipairs(fsList) do
		for _, name in ipairs({ "SetPoint", "SetWidth", "SetSize", "SetShown", "Show", "Hide", "ClearAllPoints" }) do
			local orig = region[name]
			region[name] = function(...) moves = moves + 1 return orig(...) end
		end
	end
end
quests[11].objectives[1].text = "5/8 Boar slain"
combat = true
Q.Build()
assert(r1.lines[1].text == "- 5/8 Boar slain" and moves == 0, "combat repaint moved " .. moves)
combat = false
endCombat()

-- Item button: round secure button on row 3.
local item = items[1]
assert(#items == 1 and item.template == "SecureActionButtonTemplate", "one secure item button")
assert(item.attrs.type == "item" and item.attrs.item == "item:5555" and r3.item == item, "item attributes")
-- On release only: a finger scrolling the list from an item does not use it.
assert(item.attrs.useOnKeyDown == false and (item.clicks == nil or (#item.clicks == 1 and item.clicks[1] == "LeftButtonUp")), "item on release")
assert(item.level > r3:GetFrameLevel(), "item above the rows")
assert(item.points[1][2] == r3 and item.points[1][1] == "TOPRIGHT", "item at the row's right edge")
assert(item.ring.atlas == "talents-node-circle-yellow" and item.cooldown.template == "CooldownFrameTemplate" and item.cooldown.cd[2] == 30, "round look and cooldown")

-- Tap opens the quest log out of combat only; long-press or right-click untracks.
local opened = {}
QuestMapFrame_OpenToQuestDetails = function(id) opened[#opened + 1] = id end
local function tap(row, hold, button)
	row.scripts.OnMouseDown(row, button or "LeftButton")
	now = now + (hold or 0.1)
	row.scripts.OnMouseUp(row, button or "LeftButton")
end
tap(r1)
assert(opened[1] == 11 and #removed == 0, "tap opens the quest")
assert(r1.title.color[1] == 0.75, "title colour back after the press")
combat = true
tap(r1)
tap(r1, 0.6)
assert(#opened == 1 and #removed == 0, "nothing in combat")
combat = false
tap(r1, 0.6)
assert(removed[1] == "id11" and #opened == 1, "long-press untracks")
tap(r2, 0.1, "RightButton")
assert(removed[2] == "id12", "right-click untracks")
QuestMapFrame_OpenToQuestDetails = nil
local classicOpen
QuestLog_OpenToQuest = function(index) classicOpen = index end
tap(r1)
assert(classicOpen == 2, "QuestLog_OpenToQuest fallback with the log index")
QuestLog_OpenToQuest = nil
local toggled = false
ToggleQuestLog = function() toggled = true end
tap(r1)
assert(toggled, "ToggleQuestLog fallback")

-- A drag past 6 units scrolls and is not a tap.
scroll.over = true
box.h = 40 + dp(22)
child.h = 200
mouseDown, cursor = true, 100
r1.scripts.OnMouseDown(r1, "LeftButton")
box.scripts.OnUpdate(box)
cursor = 104
box.scripts.OnUpdate(box)
assert(scroll.scroll == 0, "short move is still a tap")
cursor = 130
box.scripts.OnUpdate(box)
assert(scroll.scroll > 0, "drag scrolls")
mouseDown = false
toggled = false
r1.scripts.OnMouseUp(r1, "LeftButton")
box.scripts.OnUpdate(box)
assert(not toggled, "a drag does not open the quest")
Q.ScrollTo(-50)
assert(scroll.scroll == 0, "clamped at 0")
Q.ScrollTo(1e6)
assert(scroll.scroll == 160, "clamped at max")
do
	local bar = Q.bar
	local room = box.h - dp(20) - dp(2)
	assert(bar.strip.shown and bar.strip.h == room, "overflow shows the scrollbar")
	near(bar.thumb.h, math.max(dp(14), room * room / 200), "thumb is the visible fraction")
	near(-bar.thumb.points[1][5], room - bar.thumb.h, "thumb sits at the bottom at max scroll")
	Q.ScrollTo(0)
	near(bar.thumb.points[1][5], 0, "thumb at the top at scroll 0")
	bar.strip.over, mouseDown, cursor = true, true, 500
	box.scripts.OnUpdate(box)
	cursor = 500 - (room - bar.thumb.h) / 2 * (box.scale or 1)
	box.scripts.OnUpdate(box)
	near(scroll.scroll, 80, "dragging the thumb half way scrolls half")
	bar.strip.over, mouseDown = false, false
	box.scripts.OnUpdate(box)
	Q.ScrollTo(160)
	child.h = 10
	Q.ScrollTo(0)
	assert(not bar.strip.shown, "no overflow hides the scrollbar")
	child.h = 200
	Q.ScrollTo(160)
end
scroll.scripts.OnMouseWheel(scroll, 1)
near(scroll.scroll, 160 - dp(24), "wheel scrolls")
combat = true
Q.ScrollTo(0)
assert(scroll.scroll ~= 0, "no scroll in combat once an item button exists")
combat = false

-- Combat: texts repaint, a new item quest waits for combat to end.
quests[14] = { index = 5, title = "Bombs", level = 9, item = "|Hitem:777|h[Bomb]|h", objectives = { { text = "0/3", finished = false } } }
watches[#watches + 1] = 14
quests[11].objectives[1].text = "4/8 Boar slain"
combat = true
fire("QUEST_WATCH_LIST_CHANGED")
flush()
assert(r1.lines[1].text == "- 4/8 Boar slain", "text updates in combat")
assert(#items == 1 and not rows[4], "no secure work in combat")
endCombat()
assert(#items == 2 and items[2].attrs.item == "item:777" and rows[4].quest.id == 14, "item button assigned after combat")
assert(header.text.text == "Quests · 4", "header count follows")

-- Collapse persists per character.
header.scripts.OnClick(header)
assert(ns.char.questsCollapsed == true and scroll.shown == false and header.toggle.texture == [[Interface\Buttons\UI-PlusButton-Up]], "collapsed")
header.scripts.OnClick(header)
assert(ns.char.questsCollapsed == false and scroll.shown == true and header.toggle.texture == [[Interface\Buttons\UI-MinusButton-Up]], "expanded")

-- Touch surface: one mouse-enabled pad from the box's top to the scroll view's bottom (the last whole quest), gaps included,
-- under the rows; folded, it ends on the header. The background lives on it: questBg is its opacity (0 hides the art, the
-- touch surface stays), questBgFade off drops the faded edges and the fill takes the whole pad.
local Q = ns.Quests
local pad, bg = Q.pad, Q.bg
local function anchor(i) local p = pad.points[i] return p[1], p[2], p[3] end
assert(pad.mouse == true and pad.parent == Q.frame and pad:GetFrameLevel() <= scroll:GetFrameLevel(), "pad takes the mouse, under the rows")
local _, topTo = anchor(1)
local bottomPoint, bottomTo = anchor(2)
assert(topTo == Q.frame and bottomPoint == "BOTTOMRIGHT" and bottomTo == scroll, "pad spans box top to the scroll view's bottom")
do
	local before = { anchor(2) }
	local y = select(5, unpack(pad.points[2]))
	Q.ScrollTo(37)
	local after = select(5, unpack(pad.points[2]))
	assert(after == y, "the background does not move while the list scrolls")
	Q.ScrollTo(0)
end
assert(pad.alpha == 0.35 and bg.fill.shown and not bg.slices.tl.shown, "no bloom atlas on this client: a plain fill")
C_Texture = { GetAtlasInfo = function(name) return name == "shop-toast-token-glow" and { file = 123, leftTexCoord = 0.5, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 0.5 } or nil end }
Q.PaintBg()
local tl, r = bg.slices.tl, bg.slices.r
assert(tl.shown and r.shown and bg.fill.shown and bg.fill.alpha == 0.89, "default: the wheel's bloom as a 9-slice round a flat middle at its peak")
assert(tl.texture == 123 and tl.coords[1] == 0.5 and tl.coords[2] == 0.75 and tl.coords[4] == 0.25, "a corner is the bloom's quarter disc, in the atlas' own texcoords")
assert(r.coords[3] == 0.25 and r.coords[4] == 0.25, "an edge is one centre row stretched")
header.scripts.OnClick(header)
_, bottomTo = anchor(2)
assert(bottomTo == header, "folded: the pad ends on the header")
header.scripts.OnClick(header)
local settings = {}
ns.Get = function(k) return settings[k] end
settings.questBg = 0
fire("FWT_SETTING", "questBg")
assert(pad.alpha == 0 and not bg.fill.shown and not bg.slices.tl.shown and pad.mouse == true, "0 hides the background, the touch surface stays")
settings.questBg, settings.questBgFade = 0.6, false
fire("FWT_SETTING", "questBgFade")
assert(pad.alpha == 0.6 and bg.fill.shown and bg.fill.alpha == 1 and not bg.slices.b.shown and bg.fill.allPoints == pad, "no fade: plain fill over the whole pad")
C_Texture = nil
ns.Get = nil
fire("FWT_SETTING", "questBg")
local d = ns.def
assert(d.id == "quests" and d.frame == Q.frame and d.fixed and d.setting.key == "questBg" and d.option.key == "questBgFade", "Edit Mode element: opacity slider, Faded edges, fixed")

-- Group tab: the state driver goes on the box.
IsInGroup = function() return true end
ns.char.hudTab = "group"
ns.HudTabs.paint()
assert(drivers[box] == "[group] hide; show", "group driver on the quest box")
ns.char.hudTab = "quests"
ns.HudTabs.paint()
assert(drivers[box] == nil and box.shown, "quests tab: box shown")
IsInGroup = nil

-- Option off: Blizzard's tracker goes back into the clip, the box hides.
ns.flags.questBox = false
fire("FWT_SETTING", "questBox")
local clip = _G.ForeverywhereTouchTrackerClip
assert(clip and ObjectiveTrackerFrame.parent == clip.child and clip.shown, "option off: Blizzard tracker in the clip")
assert(box.shown == false and ns.TrackerBox() == clip, "option off: box hidden, tabs target the clip")
ns.flags.questBox = true
fire("FWT_SETTING", "questBox")
assert(ObjectiveTrackerFrame.parent == parked and box.shown and clip.shown == false, "option on again: parked, box shown")

-- HUD off, Edit Mode, session off: Blizzard's tracker comes home, the box hides.
ns.flags.hud = false
fire("FWT_SETTING", "hud")
assert(ObjectiveTrackerFrame.parent == home and box.shown == false, "HUD off restores the tracker")
ns.flags.hud = true
fire("FWT_SETTING", "hud")
assert(ObjectiveTrackerFrame.parent == parked and box.shown, "HUD on parks it again")
EditModeManagerFrame = { editModeActive = true }
box.scripts.OnUpdate(box)
assert(ObjectiveTrackerFrame.parent == home and ObjectiveTrackerFrame.points[1][2] == home and box.shown == false, "Edit Mode open: tracker home, box hidden")
EditModeManagerFrame = nil
fire("FWT_SCREEN")
assert(box.shown, "Edit Mode closed: box back")
session = false
fire("FWT_ENABLED", false)
assert(ObjectiveTrackerFrame.parent == home and box.shown == false, "session off hides the box")
session = true
fire("FWT_ENABLED", true)

-- Modern fallback: nothing watched -> the log, nearest first, headers skipped.
watches = {}
modernApi.GetDistanceSqToQuest = function(id) return ({ [11] = 50, [12] = 10, [13] = 30, [14] = 99 })[id] end
modernApi.GetNumQuestLogEntries = function() return 5 end
local list = Q.List()
assert(#list == 4 and list[1].id == 12 and list[2].id == 13 and list[3].id == 11, "log fallback sorted by distance")
modernApi.GetDistanceSqToQuest = nil

-- Classic API shape.
C_QuestLog = nil
local log = { { "Elwynn", 0, nil, true }, { "Wolves", 4, nil, false, nil, nil, nil, 21 }, { "Back", 6, nil, false, nil, 1, nil, 22 } }
for i = 4, 14 do log[i] = { "Q" .. i, 8, nil, false, nil, nil, nil, 100 + i } end
local watchIndex = { 2, 3 }
GetNumQuestWatches = function() return #watchIndex end
GetQuestIndexForWatch = function(i) return watchIndex[i] end
GetQuestLogTitle = function(i) return unpack(log[i] or {}) end
GetNumQuestLogEntries = function() return #log end
GetNumQuestLeaderBoards = function(i) return i == 2 and 2 or 0 end
GetQuestLogLeaderBoard = function(n, i) if i == 2 then return ({ "Wolf: 2/5", "Fang: 1/1" })[n], "monster", n == 2 end end
GetQuestLogSpecialItemInfo = function() return nil end
RemoveQuestWatch = function(index) removed[#removed + 1] = "index" .. index end
list = Q.List()
assert(#list == 2 and list[1].title == "Wolves" and list[1].id == 21 and list[1].index == 2 and list[1].level == 4, "classic watched quest")
assert(#list[1].objectives == 2 and list[1].objectives[2].done and not list[1].objectives[1].done, "classic leaderboards")
assert(list[2].complete and not list[1].complete, "classic complete flag")
Q.Untrack(list[1])
assert(removed[#removed] == "index2", "classic untrack by log index")
watchIndex = {}
list = Q.List()
assert(#list == 10 and list[1].title == "Wolves", "classic log fallback: headers skipped, capped at 10")
local erroring = GetQuestLogTitle
GetQuestLogTitle = function() error("boom") end
assert(#Q.List() == 0, "an erroring API gives an empty list")
GetQuestLogTitle = erroring

-- Native fonts and atlases when the client has them; no item button -> scrolling works in combat.
ObjectiveTrackerHeaderFont, ObjectiveTrackerLineFont = {}, {}
local atlases = { ["UI-QuestTracker-Primary-Objective-Header"] = true, ["UI-QuestTrackerButton-Secondary-Collapse"] = true, ["UI-QuestTrackerButton-Secondary-Expand"] = true, QuestTurnin = true }
C_Texture = { GetAtlasInfo = function(name) return atlases[name] and {} or nil end }
local ns2 = { app = {}, Listen = function() end, Element = function(d) return d end, Session = function() return true end, On = function() return true end, Dp = ns.Dp, AfterCombat = ns.AfterCombat, char = {} }
ForeverGoUI = ns2
assert(loadfile(TOUCH .. "Quests.lua"))("ForeverGo", ns2)
local Q2 = ns2.Quests
assert(Q2.fonts.header == "ObjectiveTrackerHeaderFont" and Q2.fonts.line == "ObjectiveTrackerLineFont", "tracker font objects")
assert(Q2.header.art.atlas == "UI-QuestTracker-Primary-Objective-Header" and Q2.header.text.font == "ObjectiveTrackerHeaderFont", "tracker header atlas")
watchIndex = { 2, 3 }
Q2.Place({ l = 10, t = 20, h = 200 })
assert(Q2.header.toggle.atlas == "UI-QuestTrackerButton-Secondary-Collapse", "small module collapse atlas")
near(Q2.header.toggle.w, dp(10), "toggle is 10 dp"); near(Q2.header.toggle.h, dp(10), "toggle is 10 dp tall")
assert(Q2.rows[2].icon.atlas == "QuestTurnin" and Q2.rows[1].title.font == "ObjectiveTrackerLineFont", "turn-in atlas, line font")
assert(#Q2.items == 0, "no item button")
Q2.frame.h, Q2.child.h = 40 + dp(22), 200
combat = true
Q2.ScrollTo(50)
assert(Q2.scroll.scroll == 50, "no item buttons: scrolling works in combat")
combat = false

print("quests_spec ok")
