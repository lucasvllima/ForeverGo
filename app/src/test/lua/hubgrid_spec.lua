-- Run from the repo root: lua app/src/test/lua/hubgrid_spec.lua
-- The settings window and the grid: the Wheel | Grid switch on the Layout page, and pages that show what the active layout has.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local files, pages, open = {}, {}, {}
for i, name in ipairs(world.FILES) do files[i] = name end
for _, name in ipairs({ "HubLayout", "HubWheel", "HubButtons", "HubWhatsNew" }) do files[#files + 1] = name end

-- Builds a page and returns its rows by label.
local function rows(id)
	local out, order = {}, {}
	local function add(label, row) out[label], order[#order + 1] = row, label end
	local ui = {
		Section = function(title) add("# " .. title, {}) end,
		Toggle = function(key, label) add(label, { key = key }) end,
		Stepper = function(_, label, opts) add(label, opts) end,
		Choice = function(key, _, ids, names, opts) add(key, { ids = ids, names = names, new = opts.new, get = opts.get, set = opts.set }) end,
		Button = function(label, fn) local b = CreateFrame("Button") add(label, { click = fn }) return { button = b } end,
		Info = function(label, _, opts) add(label ~= "" and label or opts.desc, {}) end,
	}
	local scroll = CreateFrame("ScrollFrame")
	pages[id].build({ content = CreateFrame("Frame", nil, scroll) }, ui)
	return out, order
end
local function boot(char)
	pages = {}
	return world.boot({ char = char, forms = 3, files = files, setup = function(ns)
		ns.Hub = { AddPage = function(id, spec) pages[id] = spec end, Open = function(id) open[#open + 1] = id return true end, Close = function() end, IsOpen = function() return false end, Refresh = function() end }
	end })
end

-- 1. Wheel is set for everyone; the switch is one tap, and the grid starts as a copy.
local ns = boot({ quickSeed = 1, quick = { n = 0, slotless = 1 }, wheelSets = { v = 1, migrated = 1, [1] = { { kind = "spell", id = 7, name = "Seven" } } } })
local layout = rows("layout")
assert(layout.gridMode.get() == "wheel" and layout.gridMode.names[1] == "Wheel" and layout.gridMode.names[2] == "Grid" and not ns.char.grid)
assert(layout.gridMode.new == "grid", "the grid is marked new")
assert(layout["Quick button size"] and layout["Reset whole layout"] and layout["Edit Mode"])
local wheel, buttons = rows("wheel"), rows("buttons")
assert(pages.wheel.title == "Spellwheel" and wheel["Arc start"] and buttons["How many"] and buttons.Menu)
buttons.Menu.click()
assert(rows("buttons").Size, "the gear's size on the wheel")
assert(layout.gridMode.set("grid") and ns.Grid.On() and ns.char.grid.sets[1][1].id == 7 and layout.gridMode.get() == "grid")

-- 2. On the grid nothing is offered that changes only the hidden wheel.
layout, wheel, buttons = rows("layout"), rows("wheel"), rows("buttons")
assert(layout.gridMode and layout["Edit Mode"] and not layout["Quick button size"] and not layout["Reset whole layout"] and not layout["+ Quick button"])
assert(pages.wheel.title == "Button grid" and wheel["Assign spells"] and wheel["Hold to move spells"].key == "wheelHoldMove" and not wheel["Arc start"] and not wheel["Sync from Action Bars"])
assert(buttons.Bags and buttons["Pet ring"] and not buttons["How many"] and not buttons["Quick buttons"])
assert(not buttons.Menu and not buttons.Size and not buttons.Visible, "the gear is fixed there")
buttons.Pet.click()
assert(rows("buttons").Size and rows("buttons").Visible, "what is not on the grid is set as ever")
for _, name in ipairs({ "Bags", "Target enemy" }) do
	rows("buttons")[name].click()
	buttons = rows("buttons")
	assert(buttons["Choose spell or macro"] and not buttons.Size and not buttons.Visible, name .. ": what it does, not its wheel size")
end
ns.Buttons.SetButtonAction("bags", { kind = "spell", spell = 5, name = "Five" })
assert(ns.char.buttons.bags.spell == 5 and ns.Buttons.ButtonAction("bags").spell == 5, "one action for both layouts")

-- 3. In combat the switch says why.
world.fight(true)
local ok, why = layout.gridMode.set("wheel")
assert(ok == false and why:find("combat") and ns.Grid.On())
world.fight(false)
assert(layout.gridMode.set("wheel"))
assert(pages.wheel.title == "Spellwheel" and rows("wheel")["Arc start"] and rows("buttons").Size and rows("layout")["Reset whole layout"], "the wheel's pages are back")

-- 4. A login on the grid shows the grid's pages at once.
local char = ns.char
char.mode = "grid"
ns = boot(char)
assert(pages.wheel.title == "Button grid" and not rows("layout")["Reset whole layout"])
assert(table.concat(ns.WhatsNew.NEWS[1].items, " "):find("Grid", 1, true), "What's new names it")

io.write("hubgrid_spec ok\n")
