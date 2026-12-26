-- Run from the repo root: lua app/src/test/lua/gridsticky_spec.lua
-- Sticky grid buttons: one spell on every page and in every stance, in a fight too, while the spells of the other pages stay stored. The
-- option in the row, the pins, pages gone and back, removal, undo and Cancel, and a grid without the field.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local function spell(id) return { kind = "spell", id = id, name = "Spell " .. id } end
local function text(t)
	if type(t) ~= "table" then return tostring(t) end
	local keys, out = {}, {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. text(t[k]) end
	return "{" .. table.concat(out, ",") .. "}"
end

local ns, Grid, Bar, GE, EM, buttons
-- Every button has a spell on every page and in every stance (set * 100 + number), but for number 5, which is empty everywhere.
local function start(char, forms)
	ns = world.boot({ forms = forms or 3, char = char })
	Grid, Bar, GE, EM = ns.Grid, ns.Grid.Bar, ns.GridEdit, ns.EditMode
	buttons = Bar.buttons
	ns.Confirm = function(_, yes) yes() end
end
local function boot(pages, forms)
	local sets = {}
	for s = 1, 28 do
		sets[s] = {}
		for i = 1, 12 do if i ~= 5 then sets[s][i] = spell(s * 100 + i) end end
	end
	start({ mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 3, pages = pages, sets = sets } }, forms)
end
local function page(p) Bar.header:SetAttribute("state-page", p) end
-- What it casts, which is also what it shows.
local function casts(i)
	local b = buttons[i]
	local id = b.attrs.type == "spell" and b.attrs.spell or nil
	assert((b.fgEntry and b.fgEntry.id) == id and b.mouse == (id ~= nil or EM.IsOpen()), "button " .. i .. " shows another spell than it casts")
	return id
end
local function sticky(id) GE.Select(id) world.click(GE.ui.tool.sticky) world.check() end
local FIRST = { 1, 5, 23, 26 }
-- Every page and stance, by button and swipe: the sticky ones keep theirs, the rest page.
local function turns(keep, what)
	page(1)
	for _, fight in ipairs({ false, true }) do
		world.fight(fight)
		for turn = 1, 2 * Grid.Pages() do
			if Grid.Pages() > 1 then if turn % 2 == 0 then world.click(Bar.pager) else world.swipe(buttons[1], 1300, 500, 1240, 505) end end
			for _, bonus in ipairs({ 1, 2, 0 }) do
				world.setBonus(bonus)
				local first = Bar.page == 1 and bonus > 0 and 6 + bonus or FIRST[Bar.page]
				for i = 1, 12 do
					local want = first * 100 + i
					if i == 5 then want = nil end
					if keep[i] ~= nil then want = keep[i] or nil end
					assert(casts(i) == want, ("%s, page %d, stance %d, fight %s: %d casts %s, not %s"):format(what, Bar.page, bonus, tostring(fight), i, tostring(casts(i)), tostring(want)))
				end
			end
		end
		assert(Bar.page == 1)
	end
	world.fight(false)
	world.check()
end

-- 1. On from page 2, then off: every other spell is where it was.
boot(4)
local before = text(ns.char.grid.sets)
assert(ns.char.grid.sticky == nil, "a grid of the build before gets no field")
turns({}, "all page")
EM.Enter()
page(2)
sticky("s1") sticky("s5")
page(1)
sticky("s2") sticky("s14")
EM.Save()
assert(not EM.IsOpen() and text(ns.char.grid.sticky) == "{s1=5,s14=6,s2=1,s5=5}", text(ns.char.grid.sticky))
turns({ [1] = 501, [2] = 102, [5] = false }, "sticky")
assert(text(ns.char.grid.sets) == before, "no spell moved")
page(3)
assert(casts(14) == 602 and casts(15) == 2403, "the second dozen too")
-- On a page turn it stands still.
local played = buttons[1].fwtTurn[1].group.played
local other = buttons[3].fwtTurn[1].group.played
page(4)
assert(buttons[1].fwtTurn[1].group.played == played and buttons[3].fwtTurn[1].group.played == (other or 0) + 1)

-- A changed spell is the sticky one's everywhere, from any page and stance, and stays on the page it came from.
Bar.SetEntry(Bar.Ap(), 1, spell(9001))
Bar.SetEntry(Bar.Ap(), 5, spell(9005))
assert(casts(1) == 9001 and casts(5) == 9005)
turns({ [1] = 9001, [2] = 102, [5] = 9005 }, "changed")
world.setBonus(1)
buttons[2].fgOnSet(buttons[2], spell(9002))
world.setBonus(0)
turns({ [1] = 9001, [2] = 9002, [5] = 9005 }, "dropped on it in a stance")
assert(Bar.Undo() and casts(2) == 102, "undo while playing")
Bar.SetEntry(Bar.Ap(), 1, nil)
turns({ [1] = false, [2] = 102, [5] = 9005 }, "cleared")
Bar.SetEntry(Bar.Ap(), 1, spell(501))
-- After a login.
start(ns.char)
turns({ [1] = 501, [2] = 102, [5] = 9005 }, "after a login")
EM.Enter()
for _, id in ipairs({ "s1", "s2", "s5", "s14" }) do sticky(id) end
EM.Save()
assert(next(ns.char.grid.sticky) == nil and ns.char.grid.sets[5][5].id == 9005)
ns.char.grid.sets[5][5] = nil
assert(text(ns.char.grid.sets) == before, "all as it was")
Bar.Load()
turns({}, "off again")

-- 2. A vehicle takes 1 to 12 of page 1 and gives them back.
EM.Enter() sticky("s1") EM.Save()
world.fight(true)
world.vehicle = true world.update()
assert(buttons[1].attrs.type == "action" and buttons[1].attrs.action == 133, "the vehicle's ability")
world.click(Bar.pager)
assert(casts(1) == 101, "on the other pages it stays")
for _ = 2, 4 do world.click(Bar.pager) end
world.vehicle = false world.update()
assert(casts(1) == 101)
world.fight(false)

-- 3. Swaps move the buttons, each with its spells and its option.
local function at(id) return Grid.Abs(Grid.Live().set[id], Grid.Live().m) end
for _, pair in ipairs({ { "s1", "s3" }, { "s3", "s1" } }) do
	local a, b = at(pair[1]), at(pair[2])
	GE.Select(pair[1])
	assert(GE.Move(pair[1], b, pair[2]) and at(pair[1]).c == b.c and at(pair[2]).r == a.r)
	turns({ [1] = 101 }, "swapped")
end
assert(text(ns.char.grid.sets) == before)

-- 4. Undo, Cancel, a draft.
EM.Enter()
sticky("s3")
assert(Bar.Home(3) == 1) EM.Undo() assert(Bar.Home(3) == nil and Bar.Home(1) == 1)
sticky("s1") EM.Undo() assert(Bar.Home(1) == 1)
sticky("s3") EM.Discard()
assert(Bar.Home(3) == nil and Bar.Home(1) == 1)
turns({ [1] = 101 }, "cancelled")
if not EM.IsOpen() then EM.Enter() end
sticky("s4")
world.fight(true)
assert(not EM.IsOpen() and Bar.Home(4) == nil)
world.fight(false)
turns({ [1] = 101 }, "the draft is not the grid")
EM.Enter()
assert(Bar.Home(4) == 1, "and goes on")
EM.Discard()

-- 5. Four pages down to one and back, with a sticky button from page 4.
if not EM.IsOpen() then EM.Enter() end
page(4) sticky("s7") page(1)
GE.Pages(1)
assert(casts(7) == 2607 and casts(1) == 101 and casts(8) == 108)
EM.Save()
turns({ [1] = 101, [7] = 2607 }, "one page")
EM.Enter() GE.Pages(4) EM.Save()
turns({ [1] = 101, [7] = 2607 }, "four again")
assert(text(ns.char.grid.sets) == before)

-- 6. The row and the pins.
local function pins()
	local out = {}
	for _, b in ipairs(GE.ui.pins) do if b:IsVisible() then out[#out + 1] = b end end
	return out
end
local function inRow() return GE.ui.tool.sticky:IsShown() end
local q = world.addQuick(spell(12))
world.check()
assert(#pins() == 0, "none while playing")
EM.Enter()
assert(#pins() == 3, "two sticky buttons and a quick one: " .. #pins())
for id in pairs(Grid.Live().set) do
	GE.Select(id)
	assert(inRow() == (id:match("^s%d") ~= nil), id .. ": spell buttons only")
end
GE.Select("s1")
assert(GE.ui.tool.sticky.edge.color[1] == 1, "lit") GE.Select("s2") assert(GE.ui.tool.sticky.edge.color[1] ~= 1)
-- Beside the Target only mark, in the other corner.
GE.Select("s1") GE.Target()
local spot, pin = Grid.At("s1"), nil
for _, b in ipairs(pins()) do local l, t = world.rect(b) if math.abs(l - spot.l) < 0.01 and math.abs(t - spot.t) < 0.01 then pin = b end end
local l, _, r = world.rect(GE.ui.badges[1])
assert(pin and pin.w == GE.ui.badges[1].w and pin.icon.texture:find("pin", 1, true) and l > select(3, world.rect(pin)) - 0.01 and math.abs(r - spot.l - spot.w) < 0.01)
EM.Save()
assert(#pins() == 0)
world.cursor = { "spell", 1, "spell", 77 }
ns.Fire("CURSOR_CHANGED")
assert(#pins() == 3 and GE.ui.pinned:GetFrameStrata() == "MEDIUM" and GE.ui.pinned:GetFrameLevel() > buttons[1]:GetFrameLevel(), "while a spell is dragged, under open windows")
for _, b in ipairs(pins()) do assert(not b.mouse, "no touch") end
world.cursor = nil
ns.Fire("CURSOR_CHANGED")
assert(#pins() == 0)
-- One page: only with stances. The choice stays.
for _, case in ipairs({ { 3, "WARRIOR", true }, { 0, "MAGE", false }, { 3, "PALADIN", false } }) do
	world.class = case[2]
	EM.Enter() GE.Pages(1) EM.Save()
	start(ns.char, case[1])
	EM.Enter() GE.Select("s1")
	assert(inRow() == case[3] and (#pins() > 0) == case[3] and Bar.Home(1) == 1, case[2])
	GE.Pages(2) GE.Select("s1")
	assert(inRow() and #pins() == 3, case[2] .. ": back with a second page")
	EM.Discard()
	if EM.IsOpen() then EM.Exit() end
end
world.class = nil

-- 7. Removing: the spell first; the button stays while its other pages have spells, and forgets the option when it goes.
boot(2)
EM.Enter()
sticky("s1") GE.Remove()
assert(casts(1) == nil and Bar.Home(1) == 1 and ns.char.grid.sets[1][1] == nil)
GE.Select("s1")
assert(not GE.CanRemove("s1") and not ns.EditBar.row.remove:IsEnabled(), "a spell on page 2")
page(2)
assert(not GE.CanRemove("s1"), "also from there")
page(1)
assert(Bar.Spare() ~= 1)
ns.char.grid.sets[5][1] = nil
GE.Remove()
assert(ns.char.grid.hidden.s1 and Bar.Home(1) == nil)
EM.Undo()
assert(Bar.Home(1) == 1 and Grid.Live().set.s1)

-- 8. The row fits, with a long name, on small and square screens.
for _, screen in ipairs({ { w = 1280, h = 720, density = 2, cutout = 0 }, { w = 2184, h = 1968, density = 2.6, cutout = 0 } }) do
	ns = world.boot({ forms = 3, screen = screen, char = { mode = "grid", quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1 }, grid = { v = 3, pages = 2, sets = { [1] = { { kind = "spell", id = 1, name = "Greater Blessing of Sanctuary" } } } } } })
	ns.EditMode.Enter()
	ns.GridEdit.Select("s1")
	local row = ns.EditBar.row
	local a, _, b = world.rect(row)
	assert(a >= 0 and b <= ns.Screen(), ("%d: %.0f of %.0f"):format(screen.w, row.w, (ns.Screen())))
	if os.getenv("WIDE") then io.write(screen.w, " ", row.w, " of ", (ns.Screen()), "\n") end
end

io.write("gridsticky_spec ok\n")
