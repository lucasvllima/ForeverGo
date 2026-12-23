-- Run from the repo root: lua app/src/test/lua/actionbars_spec.lua
-- The Action bars switch (setting "wheel"): off hides the wheel or the grid with everything that acts and gives the game its own bars back;
-- on brings back exactly what was there. Live, after a login, and for a switch in a fight.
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

local ns
local BARS = { "MainActionBar", "MultiBarBottomLeft", "MultiBar7", "StanceBar", "PetActionBar" }
local function boot(mode, saved)
	ns = world.boot({ forms = 3, db = saved and saved.db, char = saved and saved.char or { mode = mode == "grid" and "grid" or nil, buttonPlaces = 4, quickSeed = 1, quick = { n = 1, v = 3, slotless = 1, list = { spell(11) } },
		wheelSets = { v = 1, migrated = 1, [1] = { spell(101), spell(102) }, [6] = { spell(601) }, [5] = { spell(501) } },
		grid = mode == "grid" and { v = 3, pages = 2, sets = { [1] = { spell(101), spell(102) }, [5] = { spell(501) } } } or nil },
		frames = function() for _, name in ipairs(BARS) do world.blizzardBar(name) end end })
	ns.Hub = { Open = function() end, Close = function() end, IsOpen = function() return false end }
	if mode == "grid" and not saved then world.addQuick(spell(12)) end
	world.update()
end
-- The part that acts: wheel, grid, interact, targets, custom buttons.
local function acts(f)
	local name = type(f.name) == "string" and f.name or ""
	for _, part in ipairs({ "TouchWheel", "TouchMain", "TouchTarget", "TouchQuick", "TouchGridPage", "TouchGridSpell" }) do if name:find(part, 1, true) then return true end end
	for _, list in ipairs({ ns.Wheel.buttons, ns.Grid.Bar.buttons, { ns.Grid.Bar.pager, ns.Wheel.main, ns.Wheel.targets.enemy, ns.Wheel.targets.friend, ns.Wheel.targets.clear } }) do for _, b in ipairs(list) do if b == f then return true end end end
	return false
end
local function shown()
	local n = 0
	for _, f in ipairs(world.frames) do if f.mouse and acts(f) and f:IsVisible() then n = n + 1 end end
	return n
end
local KEEP = { "ForeverywhereTouchBags", "ForeverywhereTouchMenu", "ForeverywhereTouchStance1", "ForeverywhereTouchKeyJUMP", "ForeverywhereTouchKeyCHAT" }
local function gameBars(back, what)
	for _, name in ipairs(BARS) do
		local ours = name == "StanceBar" or name == "PetActionBar"
		assert(_G[name]:IsVisible() == (back and not ours), what .. ": " .. name)
	end
end
local function checkOff(what)
	assert(shown() == 0, what .. ": " .. shown() .. " still take touches")
	assert(not ns.Wheel.Shown(), what .. ": the app gets no interact button")
	for _, name in ipairs(KEEP) do assert(world.named[name]:IsVisible(), what .. ": " .. name .. " stays") end
	gameBars(true, what)
end

for _, mode in ipairs({ "wheel", "grid" }) do
	boot(mode)
	assert(shown() > 6 and ns.Wheel.Shown(), mode)
	gameBars(false, mode .. " on")
	local header = mode == "grid" and ns.Grid.Bar.header or ns.Wheel.header
	header:SetAttribute("state-page", 2)
	local before, char = world.snapshot(), text(ns.char)
	local function back(what)
		world.update()
		world.check()
		local now = world.snapshot()
		for name, value in pairs(before) do assert(now[name] == value, ("%s, %s: %s\n%s\n--- now\n%s"):format(mode, what, name, value, tostring(now[name]))) end
		assert(text(ns.char) == char and header.attrs["state-page"] == 2, what .. ": places, spells and page")
		gameBars(false, what)
	end

	-- Off, on, off, in a fight and after it: nothing of ours ran the game's own buttons (world.check), or their cooldowns fail there.
	for _, on in ipairs({ false, true, false, true }) do
		ns.Set("wheel", on)
		world.fight(true)
		gameBars(not on, mode .. " in the fight")
		world.fight(false)
	end

	-- Off and on, twice.
	for trip = 1, 2 do
		ns.Set("wheel", false)
		checkOff(mode .. " off " .. trip)
		assert((ns.char.mode == "grid") == (mode == "grid") and text(ns.char) == char, "the choice and the data stay")
		ns.Set("wheel", true)
		back("on " .. trip)
	end

	-- In a fight it waits for its end, both ways.
	local there = shown()
	world.fight(true)
	ns.Set("wheel", false)
	assert(shown() == there, mode .. ": nothing changes in the fight")
	world.fight(false)
	checkOff(mode .. " after the fight")
	world.fight(true)
	ns.Set("wheel", true)
	assert(shown() == 0)
	world.fight(false)
	back("after the second fight")

	-- Off: a spell on the cursor or a target shows nothing; the layout can be switched, and shows when it is on.
	ns.Set("wheel", false)
	world.cursor = { "spell", 1, "spell", 5 }
	ns.Fire("CURSOR_CHANGED") ns.Fire("ACTIONBAR_SHOWGRID")
	world.setTarget(true)
	checkOff(mode .. " with a spell on the cursor")
	assert(not (ns.GridEdit.ui and ns.GridEdit.ui.field:IsVisible()), "no lines")
	assert(not ns.GridEdit.Drop or mode == "wheel" or not ns.GridEdit.Drop(spell(5), 300, 300), "no drop")
	world.cursor = nil
	ns.Fire("CURSOR_CHANGED")
	world.setTarget(false)
	if mode == "grid" then ns.GridEdit.Lift("bags") assert(not (ns.GridEdit.ui and ns.GridEdit.ui.ghost:IsShown()), "no hold and drag") end

	-- Edit Mode: boxes for the other controls, none for what is off.
	ns.EditMode.Enter()
	checkOff(mode .. " in Edit Mode")
	local boxes = {}
	for _, f in ipairs(world.frames) do local def = rawget(f, "def") if def and f:IsVisible() then boxes[def.id] = true end end
	assert(boxes["key:JUMP"] and boxes.stance and ns.EditBar.bar:IsShown() and not boxes.wheel and not boxes["quick:1"] and not boxes["target:enemy"], mode .. ": boxes")
	if mode == "grid" then
		local n = 0
		for id in pairs(ns.Grid.Live().set) do assert(id == "bags", id .. " has a square") n = n + 1 end
		assert(n == 1)
		local layer = ns.GridEdit.ui.layer
		world.mouse = { 600, 60 }
		layer.scripts.OnMouseDown(layer, "LeftButton") layer.scripts.OnMouseUp(layer, "LeftButton")
		assert(not (ns.GridEdit.choose.window() and ns.GridEdit.choose.window():IsShown()), "no list of spells to place")
	else
		assert(boxes.bags)
	end
	ns.EditMode.Exit()

	-- A login with it off, then on.
	local saved = { db = ForeverGoDB, char = ForeverGoCharDB }
	boot(mode, saved)
	assert(ns.Get("wheel") == false)
	checkOff(mode .. " after a login")
	assert(MainActionBar:GetParent() == UIParent and MultiBar7:GetParent() == UIParent, "never touched while off")
	ns.Set("wheel", true)
	world.update();
	(mode == "grid" and ns.Grid.Bar.header or ns.Wheel.header):SetAttribute("state-page", 2)
	assert(shown() == there and text(ns.char) == char, mode .. ": all there after a login with it off")

	-- Another bar addon took the game's bar meanwhile: it is not taken back from it.
	world.check()
	local other = CreateFrame("Frame", "OtherAddon", UIParent)
	MainActionBar:SetParent(other)
	world.tainted = {}
	for _, on in ipairs({ false, true }) do
		ns.Set("wheel", on)
		assert(MainActionBar:GetParent() == other and MainActionBar:IsVisible(), "the other addon keeps it")
	end
	world.check()
end

io.write("actionbars_spec ok\n")
