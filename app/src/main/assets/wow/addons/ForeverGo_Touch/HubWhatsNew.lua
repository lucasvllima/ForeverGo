local ns = ForeverGoUI
if not (ns and ns.app) then return end

-- The hub's What's new page: one section per version, newest first, one bullet per line. The newest version counts as
-- seen once the page is opened (ns.db.whatsNewSeen); until then spec.badge() is true for the tab's "new" marker. A version
-- with no items is never new.
local NEWS = {
	{ version = "0.6.0", date = "2026-12-26", items = {
		"Grid layout: put every button where your thumbs reach. Choose Grid on the Layout page or in Edit Mode. Your wheel stays as it is.",
		"The grid has up to 4 pages of spells. Make a button Sticky to keep its spell on every page.",
		"Play with the game's own action bars: turn off Action bars on the Spellwheel page or in the quick menu.",
		"Open the app's quick menu with one tap: Quick Options is in the gear's column.",
		"Open the keyboard and the quick menu your way: a tap with 2, 3 or 4 fingers, or a button. Choose it in the app under Settings, Controls, Gestures.",
		"Edit Mode has one bar for the wheel and the grid, with Undo, Cancel and Save always in the same place.",
		"Round or square buttons: pick the shape in Edit Mode.",
		"Change your bags from the combined bag window: tap the small bag at its top left to show the bag slots.",
	} },
	{ version = "0.5.5", date = "2026-12-23", items = {
		"Zoom in and Zoom out: two new camera buttons under Go actions in the spellbook.",
	} },
	{ version = "0.5.4", date = "2026-12-22", items = {
		"Playing on the phone no longer changes your game options on the PC.",
	} },
	{ version = "0.5.3", date = "2026-12-21", items = {
		"Hold the menu button to open the game menu. The Game menu action works now.",
		"Enchants, Disenchant, stones and poisons open your bags and character screen.",
		"Enchanting from the wheel opens your bags beside it.",
		"Quick buttons move only after a hold.",
		"Back closes the ForeverGo spellbook.",
		"A game window opened over the settings or the spellbook is in front.",
		"The pet frame stays under your player frame.",
	} },
	{ version = "0.5.2", date = "2026-12-20", items = {
		"Windows: the tabs at the bottom of the mailbox, merchant, friends and auction house now fit on the screen.",
		"Picking an icon for an equipment set or a bank tab: Okay and Cancel stay on the screen.",
		"Windows open to the right of the Shift, Ctrl and Alt keys.",
		"Window scale works now, from 70% to 100%. 100% is the largest size that fits.",
		"With Debugging on in the app, the addon adds what happens in the game to the debug report.",
	} },
	{ version = "0.5.1", date = "2026-12-19", items = {
		"Pet ring: hold your pet's portrait to hide the buttons around it. Hold it again to bring them back. Each character remembers its own choice.",
		"A tap on your pet's portrait, or a camera drag that starts there, now goes to the world behind it.",
		"Bank: we fixed what made WoW block its own bank window and leave it empty.",
		"Mail: on a nearly square screen, the mailbox gets smaller while a letter is open, so both fit.",
	} },
	{ version = "0.5.0", date = "2026-12-17", items = {
		"Spellwheel: hold a spell to move it. Swipes turn the page without picking one up.",
		"With the ForeverGo spellbook open, tap a wheel slot, then a spell to put it there. Undo takes back the last change.",
		"Spellwheel page: Sync from Action Bars copies the spells on your action bars to the wheel.",
		"Mounts work on the Spellwheel and on quick buttons.",
		"Random favorite mount: a new button under Go actions in the spellbook.",
		"Macros that share a name can each have their own button.",
		"Reload works while this window is open.",
		"Hold Jump to swim up.",
		"Edit Mode: turn on Vertical layout to stand the stance bar upright.",
		"Bags, World Map and Professions no longer bring up Blizzard's custom script warning.",
	} },
	{ version = "0.4.0", date = "2026-12-09", items = {
		"The addon is now called ForeverGo, like the app. Your settings, layout and quick buttons came along.",
		"New ForeverGo settings window: open it from the side rail, the app's quick menu, or /forevergo.",
		"Spellwheel page: cluster scale, main and spell button size, buttons per row, gaps and 1 to 4 pages, saved per character.",
		"Layout page: move, scale and hide HUD elements right in the settings window.",
		"Buttons and Actions pages: set what each button does and drag spells, items and macros onto the wheel.",
		"Party page: party frame width, height and border.",
		"Spell buttons turn red when your target is out of range.",
		"Buffs and debuffs sit top right like the controller layout, and a new aura shows its tooltip for a few seconds.",
		"Controller mode: the camera follows the left stick.",
		"Settings you change here are kept: the app no longer resets them, and it saves before closing the game.",
	} },
}

local GAP, INDENT = 4, 8
local EMPTY = "No notes for this version yet."

local WhatsNew = { NEWS = NEWS }
ns.WhatsNew = WhatsNew

function WhatsNew.IsNew()
	local top = NEWS[1]
	if not (top and ns.db and #top.items > 0) then return false end

	return ns.db.whatsNewSeen ~= top.version
end

-- A wrapped text block at the page's cursor; the hub's Info row is one line high.
local function note(page, text)
	local fs = page.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	fs:SetJustifyH("LEFT")
	fs:SetWidth(page.content:GetWidth() - 2 * INDENT)
	fs:SetText(text)
	fs:SetPoint("TOPLEFT", INDENT, -page.y)
	page.y = page.y + fs:GetStringHeight() + 2 * GAP
	page.content:SetHeight(page.y)
end

local function build(page, ui)
	for _, entry in ipairs(NEWS) do
		local date = entry.date ~= "" and entry.date
		ui.Section(date and entry.version .. " · " .. date or entry.version)
		for _, item in ipairs(entry.items) do note(page, "• " .. item) end
		if #entry.items == 0 then note(page, EMPTY) end
	end
	if NEWS[1] then ns.db.whatsNewSeen = NEWS[1].version end
end

ns.Hub.AddPage("whatsnew", { title = "What's new", icon = "Interface\\AddOns\\ForeverGo\\Art\\tab_whatsnew", order = 80, hint = "Changes in recent ForeverGo versions.", badge = WhatsNew.IsNew, build = build })
