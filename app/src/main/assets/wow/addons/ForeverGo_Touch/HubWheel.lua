local ns = ForeverGoUI
if not (ns and ns.app) then return end

-- The hub's Spellwheel page (design §2.4). Geometry rows go through Wheel.SetGeo: a refusal (the 4 dp gap guard) keeps the
-- value and shows why under the stepper. The hub is closed in combat; a change made from elsewhere then lays out after it.
local Wheel = ns.Wheel
local LIMITS = Wheel.LIMITS
local HINT = "Changes apply now; in combat they apply after combat."
local SYNC_TEXT = "Copy the spells on your action bars to the Spellwheel? They replace the spells in the same places on the wheel. Empty bar slots change nothing."

local register

-- mul shows a value scaled (the cluster scale as a percent); steps and limits come from Wheel.LIMITS.
local function stepper(ui, key, label, opts, mul)
	mul = mul or 1
	local limit = LIMITS[key]
	opts.min, opts.max, opts.step = limit[1] * mul, limit[2] * mul, limit[3] * mul
	opts.get = function() return Wheel.GetGeo()[key] * mul end
	opts.set = function(v) return Wheel.SetGeo({ [key] = v / mul }) end

	return ui.Stepper(key, label, opts)
end

local function dp(ui, key, label, desc) return stepper(ui, key, label, { unit = " dp", desc = desc }) end

-- Linking or reset changes which rows exist and clears stale refusals, so the page is built again.
local function setLink(on)
	local ok, why = Wheel.SetGeo({ linkSlots = on })
	if not ok then return ns.Print(why) end

	register()
end

-- Combat can start while the dialog is open, so the sync may still refuse.
local function sync()
	local ok, why = Wheel.SyncBars()
	ns.Print(ok and "Spellwheel synced from your action bars" or why)
end

local function onGrid() return ns.GridEdit ~= nil and ns.Grid.On() end

local function switch(ui) ui.Toggle("wheel", "Action bars", { desc = "The spellwheel or the grid. Also in the quick menu." }) end

-- What the grid shares with the wheel; the rest of this page shapes the wheel only.
local function buildGrid(ui)
	ui.Section("Button grid")
	switch(ui)
	ui.Button("Assign spells", function() ns.Book.Open() end)
	ui.Info("Tap a grid button, then a spell", nil, { desc = "Tap the same button again to cancel." })
	ui.Button("Edit Mode", function() ns.EditMode.Enter() end)
	ui.Toggle("wheelHoldMove", "Hold to move spells", { desc = "Hold for the tooltip, then drag. Turn off for drags up or down." })
	ui.Toggle("lockButtons", "Lock spell and quick buttons", { desc = "Blocks moving actions even after a hold. Shift overrides the lock." })
end

local function build(_, ui)
	if onGrid() then return buildGrid(ui) end

	ui.Section("Spellwheel")
	switch(ui)
	ui.Button("Assign spells", function() ns.Book.Open() end, { parent = "wheel" })
	ui.Info("Tap a wheel slot, then a spell", nil, { desc = "Tap the same slot again to cancel." })
	ui.Button("Undo last wheel change", function() Wheel.Undo() ns.Hub.Refresh() end,
		{ disabled = function() if not Wheel.CanUndo() then return "" end end })
	stepper(ui, "scale", "Cluster scale", { unit = "%", fmt = "%.0f" }, 100)
	ui.Button("Sync from Action Bars", function() ns.Confirm(SYNC_TEXT, sync, "Sync", CANCEL) end)

	ui.Section("Buttons")
	stepper(ui, "mainSize", "Main button size", { unit = " dp" })
	ui.Toggle("linkSlots", "Same size for both rows", { get = function() return Wheel.GetGeo().linkSlots end, set = setLink })
	if Wheel.GetGeo().linkSlots then
		dp(ui, "innerSlot", "Spell button size")
	else
		dp(ui, "innerSlot", "Inner row size")
		dp(ui, "outerSlot", "Outer row size")
	end
	stepper(ui, "innerN", "Inner row buttons", {})
	stepper(ui, "outerN", "Outer row buttons", { desc = "0 turns the row off" })
	ui.Toggle("wheelHoldMove", "Hold to move wheel spells", { desc = "Hold for the tooltip, then drag. Turn off for outward drags." })
	ui.Toggle("lockButtons", "Lock wheel and quick buttons", { desc = "Blocks moving actions even after a hold. Shift overrides the lock." })

	ui.Section("Shape")
	dp(ui, "innerGap", "Main to inner row", "Gap, edge to edge")
	dp(ui, "rowGap", "Between rows", "Gap, edge to edge")
	stepper(ui, "arcStart", "Arc start", { unit = "°" })
	stepper(ui, "arcSpan", "Arc span", { unit = "°" })
	stepper(ui, "pages", "Pages", { desc = "Swipe the wheel to turn them" })

	ui.Section("Display")
	ui.Toggle("wheelFold", "Hide inner row with no target")
	ui.Toggle("wheelRow3Hide", "Hide outer row with no target")
	ui.Toggle("wheelEmptyFade", "Show empty slots faintly")
	ui.Toggle("wheelShadow", "Background shadow", { desc = "Helps the buttons read on bright ground" })

	ui.Button("Reset wheel", function()
		Wheel.ResetGeo()
		register()
	end)
end

local SPEC = { title = "Spellwheel", icon = "Interface\\AddOns\\ForeverGo\\Art\\tab_wheel", order = 20, hint = HINT, build = build }
register = function()
	SPEC.title = onGrid() and "Button grid" or "Spellwheel"
	ns.Hub.AddPage("wheel", SPEC)
end
register()

local was = false
ns.Listen("FWT_GRID", function()
	if onGrid() == was then return end

	was = onGrid()
	register()
end)
