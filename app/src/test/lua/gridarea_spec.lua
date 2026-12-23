-- Run from the repo root: lua app/src/test/lua/gridarea_spec.lua
-- What keeps clear of the button grid: game windows, the dock, the chat, the menu strip; and the HUD fade behind a window.
dofile("app/src/test/lua/guard.lua")
local world = dofile("app/src/test/lua/grid_world.lua")
local files = { "TouchCore", "Grid", "Slotless", "Wheel", "Context", "Buttons", "GridButtons", "GridCopy", "EditMode", "Windows", "Hud" }

local function boot(spec)
	spec.files = files
	spec.frames = function()
		UIPanelWindows = { CharacterFrame = { area = "left" } }
		CreateFrame("Frame", "CharacterFrame", UIParent, "ButtonFrameTemplate"):SetSize(338, 424)
		CharacterFrame:SetPoint("TOPLEFT", 16, -116)
		CharacterFrame:Hide()
		CreateFrame("Frame", "MinimapCluster", UIParent)
		CreateFrame("Frame", "Minimap", MinimapCluster)
	end
	return world.boot(spec)
end
local function near(a, b, what) assert(math.abs(a - b) < 0.1, ("%s: %.2f, want %.2f"):format(what, a, b)) end

local ns = boot({ char = {}, forms = 3 })
local dock, chat, inset = ns.Dock(), ns.HudRects().chat, ns.LeftInset()
CharacterFrame:Show()
world.tick(1)
local wheelScale = CharacterFrame.scale
CharacterFrame:Hide()
world.tick(1)

ns.Grid.SetMode("grid")
local l, t, r, b = ns.Grid.BlockRect()
near(ns.Dock().right, l - ns.Dp(8), "the dock ends at the block")
assert(ns.Dock().right < dock.right, "narrower than with the wheel")
near(ns.LeftInset(), ns.Dp(3 + 30 + 6), "right of Shift, Ctrl and Alt at the left edge")
CharacterFrame:Show()
world.tick(1)
local _, _, right = world.rect(CharacterFrame)
assert(right <= l and CharacterFrame.scale <= wheelScale, "a window ends left of the block")

-- Behind the window the buttons fade with their opacity kept; Shift, Ctrl and Alt go to the left edge for the app.
local grid, Bar = ns.Grid.Data(), ns.Grid.Bar
near(Bar.header.alpha, 0.25, "spells fade")
near(ns.Wheel.main.alpha, 1, "main keeps its own") near(ns.Wheel.header.alpha, 0.25, "its header fades")
local W, H = ns.Screen()
local winLeft = world.rect(CharacterFrame)
for _, item in ipairs(ns.Grid.AppPlaces().items) do
	assert(not item.hidden, item.id)
	if item.id == "shift" or item.id == "ctrl" or item.id == "alt" then assert((item.x + item.w) * W <= winLeft, item.id .. " beside the window") end
end
grid.opacity = 50
ns.Grid.Changed() ns.Grid.Apply()
near(Bar.header.alpha, 0.125, "faded and half transparent") near(ns.Wheel.targets.enemy.alpha, 0.125, "target button")
world.fight(true)
CharacterFrame:Hide()
world.tick(1)
world.fight(false)
near(Bar.header.alpha, 0.5, "back to its opacity") near(ns.Wheel.targets.enemy.alpha, 0.5, "target button") near(ns.Buttons.quick[1].alpha, 0.5, "quick button")
for _, item in ipairs(ns.Grid.AppPlaces().items) do if item.id == "shift" then near(item.x * W, ns.GridSpot("shift") and ns.Grid.At("shift").l, "Shift back on the grid") end end

-- The chat fills the free strip at the bottom between both sides, and follows the buttons there.
local function strip()
	local box = ns.HudRects().chat
	for id, p in pairs(ns.Grid.Live().set) do
		local s = ns.Grid.At(id)
		assert(s.t >= box.b or s.t + s.h <= box.t or s.l >= box.r or s.l + s.w <= box.l, id .. " is on the chat")
	end
	return box.r - box.l
end
local wide = strip()
local function chatBetween(from, to, what)
	local k, box = ns.Grid.Live().k, ns.HudRects().chat
	near(box.l, from * k + ns.Dp(8), what .. ", left") near(box.r, to * k - ns.Dp(8), what .. ", right")
end
local function edges(id) local s, k = ns.Grid.At(id), ns.Grid.Live().k return s.l / k, (s.l + s.w) / k end
local _, chatEnd = edges("chat")
chatBetween(chatEnd, (edges("st3")), "default layout")
-- With Jump in between it takes the wider side, wherever the middle of the screen is.
local jump, m = grid.items.jump, ns.Grid.Live().m
local function jumpAt(c, w)
	grid.items.jump = ns.Grid.Pin({ c = c, r = m.rows - 2, w = w, h = 2 }, m)
	ns.Grid.Changed() ns.Grid.Apply()
	return edges("jump")
end
local first, last = math.floor((chatEnd - m.x) / m.cell + 0.5), math.floor((edges("st3") - m.x) / m.cell + 0.5)
local from, to = jumpAt(last - 3, 2)
chatBetween(chatEnd, from, "Jump on the right")
from, to = jumpAt(first + 1, 2)
chatBetween(to, (edges("st3")), "Jump on the left")
local middle = math.floor(m.cols / 2) - 1
from, to = jumpAt(middle, m.cols % 2 + 2)
near((from + to) / 2, m.x + m.cols * m.cell / 2, "exactly in the middle")
if from - chatEnd > edges("st3") - to then chatBetween(chatEnd, from, "the wider side") else chatBetween(to, (edges("st3")), "the wider side") end
strip()
-- Only narrow gaps: it gets narrower than on the wheel and stays off every button.
jumpAt(first + 2, last - first - 4)
assert(strip() < ns.Dp(80) and strip() >= ns.Dp(30) - 0.01, "narrow, on no button")
grid.items.jump = jump
ns.Grid.Changed() ns.Grid.Apply()
assert(strip() == wide, "back to the default")
grid.hidden.st1, grid.hidden.st2, grid.hidden.st3 = true, true, true
ns.Grid.Changed() ns.Grid.Apply()
assert(strip() > wide + 20, "wider without the stances")

-- The menu strip opens above the gear, or below it when the gear stands high.
local rail = world.named.ForeverywhereTouchMenuRail
local function menuStrip()
	for _, f in ipairs(world.frames) do if f.kind == "ScrollFrame" and rawget(f, "parent") == rail then return world.rect(f) end end
end
local cog = ns.GridSpot("menu")
local _, _, _, bottom = menuStrip()
assert(bottom <= cog.t, "above the gear")
grid.items.menu = { "R", "T", 10, 1, 2, 2 }
ns.Grid.Changed() ns.Grid.Apply()
cog = ns.GridSpot("menu")
local _, top, _, low = menuStrip()
assert(top >= cog.t + cog.h and low > top + 300, "below it")

-- Every button in the left half: the windows get the whole width, and nothing breaks.
for _, p in pairs(grid.items) do p[1] = "L" end
for id in pairs(grid.items) do grid.hidden[id] = id ~= "main" or nil end
ns.Grid.Changed() ns.Grid.Apply()
assert(ns.Grid.BlockRect() == nil and ns.Dock().right > 1600)
near(ns.LeftInset(), ns.Cutout() + ns.Dp(10), "no room kept for removed modifiers")

strip()
local k = ns.Grid.Live().k
chatBetween(select(2, edges("main")), W / k, "only interact there")
grid.items.main = { "R", "T", 0, 4, 4, 4 }
ns.Grid.Changed() ns.Grid.Apply()
local free = ns.HudRects().chat
near(free.l, ns.Cutout() + ns.Dp(10), "no button at the bottom, left") near(free.r, W - ns.Dp(8), "no button at the bottom, right")

-- Back on the wheel all of it is as before.
ns.Grid.SetMode("wheel")
near(ns.Dock().right, dock.right, "dock") near(ns.HudRects().chat.l, chat.l, "chat") near(ns.HudRects().chat.r, chat.r, "chat") near(ns.LeftInset(), inset, "left")
CharacterFrame:Show()
world.tick(1)
near(CharacterFrame.scale, wheelScale, "window")
world.check()
io.write("gridarea_spec ok\n")
