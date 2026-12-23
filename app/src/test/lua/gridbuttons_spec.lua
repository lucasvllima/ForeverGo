-- Run from the repo root: lua app/src/test/lua/gridbuttons_spec.lua
-- The grid's 24 spell buttons: pages of two wheel pages, stances, page turns and swipes in combat, empty buttons, edits and undo.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")

local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local sets = {}
for s = 1, 10 do sets[s] = {} for i = 1, 12 do sets[s][i] = spell(s * 100 + i) end end
sets[1][5], sets[6][2] = nil, nil
local ns = world.boot({ char = { mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 2, layout = "Rows", sets = sets } } })
local Bar, Grid = ns.Grid.Bar, ns.Grid
Bar.Load()
local header, buttons = Bar.header, Bar.buttons
assert(Grid.On() and ns.SpellBar() == Bar and #buttons == 24, "24 buttons, made at load")

local function casts(i) return buttons[i].attrs.type == "spell" and buttons[i].attrs.spell or nil end
local function page(p) header:SetAttribute("state-page", p) end

-- Page 1 = wheel pages 1 and 2 (sets 1 and 6), page 2 = 3 and 4 (sets 5 and 3).
assert(casts(1) == 101 and casts(12) == 112 and casts(13) == 601 and casts(24) == 612, "page 1")
assert(buttons[1].fgEntry.id == 101 and buttons[24].fgEntry.id == 612, "and shows it")
page(2)
assert(casts(1) == 501 and casts(12) == 512 and casts(13) == 301 and casts(24) == 312, "page 2")
page(1)

-- Every turn shows what the buttons cast, 13 to 24 too, whichever way the page turns. Set 6 has a hole where set 3 has a spell.
local function shown(label)
	for i, button in ipairs(buttons) do
		assert((button.fgEntry and button.fgEntry.id) == casts(i), label .. ": button " .. i .. " shows another spell than it casts")
		assert(button.alpha == (casts(i) and 1 or 0) and button.mouse == (casts(i) ~= nil), label .. ": button " .. i .. " alpha and mouse")
	end
end
shown("back on page 1")
for _, fight in ipairs({ false, true }) do
	world.fight(fight)
	for _, p in ipairs({ 2, 1 }) do
		world.click(Bar.pager)
		assert(Bar.page == p)
		shown("page button to " .. p)
	end
	for _, p in ipairs({ 2, 1 }) do
		world.swipe(buttons[8], 1300, 500, p == 2 and 1240 or 1360, 505)
		assert(Bar.page == p)
		shown("swipe to " .. p)
	end
	world.click(Bar.pager)
	world.setBonus(1)
	shown("a stance on page 2")
	world.click(Bar.pager)
	shown("page 1 in the stance")
	world.setBonus(0)
	shown("out of the stance")
end
world.fight(false)
page(2)
Bar.Load()
shown("loaded on page 2")
page(1)

-- An empty button is invisible and lets the finger through; it comes back for the spellbook or something on the cursor.
assert(casts(5) == nil and buttons[5].alpha == 0 and buttons[5].mouse == false and buttons[4].mouse and buttons[4].alpha == 1, "empty while playing")
world.cursor = { "spell", 1, "spell", 900 }
ns.Fire("CURSOR_CHANGED")
assert(buttons[5].mouse and buttons[5].alpha == ns.Wheel.EMPTY_ALPHA, "open for a drop")
buttons[5].scripts.OnReceiveDrag(buttons[5])
ns.Fire("CURSOR_CHANGED")
assert(casts(5) == 900 and sets[1][5].id == 900 and buttons[5].alpha == 1, "the drop is stored")
assert(Bar.CanUndo() and Bar.Undo() and sets[1][5] == nil and casts(5) == nil and buttons[5].mouse == false, "undo")

-- Combat: pages, stances and swipes run in the secure scripts. Nothing is blocked.
world.fight(true)
world.click(Bar.pager)
assert(Bar.page == 2 and casts(13) == 301, "the page button turns in combat")
world.click(Bar.pager)
assert(Bar.page == 1 and casts(1) == 101)
world.setBonus(1)
assert(casts(1) == 701 and casts(13) == 601, "a stance changes buttons 1 to 12 only")
world.swipe(buttons[8], 1300, 500, 1240, 505)
assert(Bar.page == 2 and casts(1) == 501, "swipe left: next page")
world.swipe(buttons[8], 1300, 500, 1360, 505)
assert(Bar.page == 1 and casts(1) == 701, "swipe right: back, still in the stance")
world.swipe(buttons[8], 1300, 500, 1304, 440)
assert(Bar.page == 1, "up or down turns nothing")
local lifted
ns.Listen("FWT_LIFT", function(i) lifted = i end)
world.swipe(buttons[8], 1300, 500, 1240, 505, true)
assert(lifted == nil and Bar.page == 1, "no lift in combat")
assert(not Bar.SetEntry(Bar.Ap(), 1, spell(1)), "no edit in combat")
world.setBonus(0)
world.vehicle = true
world.update()
assert(buttons[1].attrs.type == "action" and buttons[1].attrs.action == 133 and casts(13) == 601 and not Bar.Own(), "a vehicle's buttons on 1 to 12")
world.vehicle = false
world.update()
world.fight(false)
assert(casts(1) == 101 and Bar.Own())

-- With the book open when a fight starts, the empty buttons let the finger through at once.
world.cursor = { "spell", 1, "spell", 900 }
ns.Fire("CURSOR_CHANGED")
assert(buttons[5].mouse)
world.fight(true)
assert(buttons[5].mouse == false, "closed by the combat driver")
world.cursor = nil
world.fight(false)

-- Hold, then drag, lifts. Swaps and Undo go across the two halves.
world.swipe(buttons[14], 1300, 500, 1240, 505, true)
assert(lifted == nil and casts(14) == nil, "nothing to lift on an empty button")
world.swipe(buttons[8], 1300, 500, 1240, 505, true)
assert(lifted == 8 and header.attrs.lift == nil, "lifted")
local set = Bar.Ap()
Bar.SetEntry(set, 14, Bar.Entry(set, 8), { set = set, i = 8, entry = Bar.Entry(set, 14) })
assert(casts(14) == 108 and casts(8) == nil and sets[6][2].id == 108, "moved to the other half")
assert(Bar.Undo() and casts(14) == nil and casts(8) == 108)
assert(not Bar.SetEntry(set, 25, spell(1)) and not Bar.SetEntry(nil, 1, spell(1)), "only real places")

-- The small layout: four pages of 12.
ns.char.grid.layout = "Small"
Bar.Load()
for p, s in ipairs({ 1, 6, 5, 3 }) do
	page(p)
	assert(casts(1) == s * 100 + 1, "small page " .. p)
	assert(Bar.Entry(Bar.PageSet(p), 3).id == s * 100 + 3, "PageSet " .. p)
end
ns.char.grid.layout = "Rows"
Bar.Load()
assert(Bar.page == 1, "a page past the last goes back to 1")

-- The wheel's own spells never changed.
assert(next(ns.char.wheelSets[1] or {}) == nil and ns.char.wheelSets.v == 1, "wheel untouched")
ns.char.mode = nil
assert(ns.SpellBar() == ns.Wheel, "the wheel is the default")
world.check()
io.write("gridbuttons_spec ok\n")
