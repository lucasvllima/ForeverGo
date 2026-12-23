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
assert(ns.Dock().right <= dock.right, "not wider than with the wheel")
near(ns.LeftInset(), inset, "right of Shift, Ctrl and Alt as ever")
CharacterFrame:Show()
world.tick(1)
local _, _, right = world.rect(CharacterFrame)
assert(right <= l and CharacterFrame.scale <= wheelScale, "a window ends left of the block")

-- Behind the window the buttons fade with their opacity kept.
local grid, Bar = ns.Grid.Data(), ns.Grid.Bar
near(Bar.header.alpha, 0.25, "spells fade")
near(ns.Wheel.main.alpha, 1, "main keeps its own") near(ns.Wheel.header.alpha, 0.25, "its header fades")
local W = ns.Screen()
grid.opacity = 50
ns.Grid.Changed() ns.Grid.Apply()
near(Bar.header.alpha, 0.125, "faded and half transparent") near(ns.Wheel.targets.enemy.alpha, 0.125, "target button")
world.fight(true)
CharacterFrame:Hide()
world.tick(1)
world.fight(false)
near(Bar.header.alpha, 0.5, "back to its opacity") near(ns.Wheel.targets.enemy.alpha, 0.5, "target button") near(ns.Buttons.quick[1].alpha, 0.5, "quick button")
near(world.named.ForeverywhereTouchBags.alpha, 1, "bags have no grid opacity")

-- The chat fills the free strip at the bottom between the Chat key and Jump, and follows the buttons there.
local function strip()
	local box, k = ns.HudRects().chat, ns.Grid.Live().k
	for id in pairs(ns.Grid.Live().set) do
		local s = ns.Grid.At(id)
		assert(s.t >= box.b or s.t + s.h <= box.t or s.l >= box.r or s.l + s.w <= box.l, id .. " is on the chat")
	end
	for _, name in ipairs({ "KeyJUMP", "KeyCHAT", "Bags" }) do
		local l, t, r, b = world.rect(world.named["ForeverywhereTouch" .. name])
		assert(t >= box.b or b <= box.t or l >= box.r or r <= box.l, name .. " is on the chat")
	end
	return box.r - box.l
end
local wide = strip()
local function chatBetween(from, to, what)
	local box = ns.HudRects().chat
	near(box.l, from + ns.Dp(8), what .. ", left") near(box.r, to - ns.Dp(8), what .. ", right")
end
local _, _, chatEnd = world.rect(world.named.ForeverywhereTouchKeyCHAT)
local jumpAt = world.rect(world.named.ForeverywhereTouchKeyJUMP)
chatEnd = math.max(chatEnd, chat.l - ns.Dp(8))
chatBetween(chatEnd, jumpAt, "default layout")
near(ns.HudRects().chat.l, chat.l, "it starts where it does on the wheel")
-- With a button in between it takes the wider side.
local m, k = ns.Grid.Live().m, ns.Grid.Live().k
local i = assert(ns.AddQuick({ kind = "spell", id = 9, name = "Nine" }))
local function quickAt(c, w)
	grid.items["q" .. i] = ns.Grid.Pin({ c = c, r = m.rows - 3, w = w, h = 3 }, m)
	ns.Grid.Changed() ns.Grid.Apply()
	return (m.x + c * m.cell) * k, (m.x + (c + w) * m.cell) * k
end
local first, last = math.ceil((chatEnd / k - m.x) / m.cell), math.floor((jumpAt / k - m.x) / m.cell)
local from, to = quickAt(last - 5, 3)
chatBetween(chatEnd, from, "a button on the right")
from, to = quickAt(first + 1, 3)
chatBetween(to, jumpAt, "a button on the left")
strip()
-- Only narrow gaps: it gets narrower than on the wheel and stays off every button.
quickAt(first + 4, last - first - 8)
assert(strip() < ns.Dp(80) and strip() >= ns.Dp(30) - 0.01, "narrow, on no button: " .. strip() / ns.Dp(1))
ns.RemoveQuick(i)
assert(strip() == wide, "back to the default")
-- And it follows a moved Jump, as on the wheel.
local place = ns.Place("key:JUMP")
place.x = place.x - 60
ns.SetPlace("key:JUMP", place)
near(wide - strip(), ns.Dp(60), "Jump moved 60 dp")

-- Every button in the left half: the windows still keep clear of Jump, bags and the menu on the right.
for id, p in pairs(grid.items) do
	p[1] = "L"
	grid.hidden[id] = id ~= "main" or nil
end
ns.Grid.Changed() ns.Grid.Apply()
local jl = world.rect(world.named.ForeverywhereTouchStance)
near(ns.Grid.BlockRect(), jl, "the leftmost of them") near(ns.Dock().right, jl - ns.Dp(8), "the dock")
place.x = place.x + 60
ns.SetPlace("key:JUMP", place)

-- Back on the wheel all of it is as before.
ns.Grid.SetMode("wheel")
near(ns.Dock().right, dock.right, "dock") near(ns.HudRects().chat.l, chat.l, "chat") near(ns.HudRects().chat.r, chat.r, "chat") near(ns.LeftInset(), inset, "left")
CharacterFrame:Show()
world.tick(1)
near(CharacterFrame.scale, wheelScale, "window")
world.check()
io.write("gridarea_spec ok\n")
