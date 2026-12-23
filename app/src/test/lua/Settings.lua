-- What the ForeverGo app renders at launch (TouchSettingsLua), with its defaults: the specs load it in place of the
-- checked-in Settings.lua, which defines nothing.
-- Specs have no realm clock: the heartbeat is fresh against this one.
GetServerTime = GetServerTime or function() return 1000 end
ForeverGoAppSettings = {
	v = 4,
	stamp = 0,
	heartbeat = 1000,
	touch = true,
	keysStamp = 0,
	appValues = {
		touch = true, addonUi = true, uiMode = "auto",
		stick = true, stickAutoRun = true, mic = true, kbSwipe = true, keyButtons = true,
		twoFingerTurn = true, padHandoff = true, haptics = true, padKeyboard = true, padVoice = true,
	},
	shared = {
		wheel = { v = true, at = 0 },
		feelTargeting = { v = true, at = 0 },
		feelCamera = { v = true, at = 0 },
		autoLoot = { v = true, at = 0 },
		castOnDown = { v = false, at = 0 },
		bigNameplates = { v = false, at = 0 },
		hideTutorials = { v = true, at = 0 },
		combinedBags = { v = true, at = 0 },
	},
	defaults = {},
	screen = { w = 3120, h = 1440, density = 3.75, heightIn = 2.89, cutout = 0 },
	screens = {
		{ w = 2184, h = 1968, density = 2.625, heightIn = 5.356, cutout = 0, rects = { stick = { 0.006, 0.58, 0.386, 1 }, latch = { 0.004, 0.837, 0.04, 0.989 } } },
	},
	rects = {
		stick = { 0.000, 0.400, 0.380, 1.000 },
		mic = { 0.014, 0.167, 0.060, 0.266 },
	},
	keys = {
		{ rect = { 0.620, 0.850, 0.655, 0.925 }, key = "JUMP" },
		{ rect = { 0.620, 0.750, 0.655, 0.825 }, key = "USE" },
	},
}
