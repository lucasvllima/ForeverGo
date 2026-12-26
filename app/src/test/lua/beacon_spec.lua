-- Run: /opt/homebrew/bin/lua app/src/test/lua/beacon_spec.lua (from the repo root). Stubs only the WoW API Beacon.lua touches.
-- Checks the painted 31-cell strip against iteration2.md 4.6, decoding it the way BeaconCodec does.
dofile("app/src/test/lua/guard.lua")

local settings = { touch = true, beacon = true }
local live = {}
local handlers, frames = {}, {}
local beaconFrame, stripFrame

local function newTexture()
	local t = {}
	function t:SetTexture(path) self.path = path end
	function t:SetVertexColor(r, g, b) self.v, self.g, self.b, self.colours = r, g, b, (self.colours or 0) + 1 end
	function t:SetSize(w, h) self.w, self.h = w, h end
	function t:SetPoint(_, _, _, x) self.x, self.points = x, (self.points or 0) + 1 end

	return t
end

local function newFrame(name)
	local f = { name = name, shown = true, textures = {}, scripts = {} }
	function f:CreateTexture()
		local t = newTexture()
		table.insert(self.textures, t)

		return t
	end
	function f:SetFrameStrata() end
	function f:SetPoint(_, _, _, x) self.x = x end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:IsShown() return self.shown end
	function f:SetShown(on) self.shown = on end
	function f:SetScript(event, fn) self.scripts[event] = fn end
	function f:HookScript() end
	function f:GetEffectiveScale() return 1 end

	return f
end

_G.UIParent = newFrame("UIParent")
function UIParent:GetWidth() return 1920 end
function UIParent:GetHeight() return 1080 end
_G.WorldFrame = {}
function _G.CreateFrame(_, name)
	local f = newFrame(name)
	table.insert(frames, f)
	if name == "ForeverywhereTouchBeacon" then beaconFrame = f end
	if name == "ForeverGoBeaconV2" then stripFrame = f end

	return f
end
local screenHeight = 1080
function _G.GetPhysicalScreenSize() return 1920, screenHeight end
function _G.InCombatLockdown() return live.combat or false end
function _G.UnitHealth() return live.hp or 100 end
function _G.UnitHealthMax() return 100 end
function _G.UnitIsDeadOrGhost() return false end
function _G.SpellIsTargeting() return live.targeting or false end
function _G.GetCursorInfo() return live.cursor end
function _G.GetMouseFoci() return live.foci or {} end
function _G.GetCurrentKeyBoardFocus() return live.keyFocus end
_G.InputUtil = { IsGamepadUIEnabled = function() return live.gamepad or false end }
-- A post-hook on a table, as the client does it. Beacon hooks no Blizzard frame or hub itself; ForeverGo_Touch hooks ns.Hub with
-- ns.BeaconRefresh (TouchCore.lua), done here the same way.
function _G.hooksecurefunc(t, name, fn)
	local orig = t[name]
	t[name] = function(...)
		orig(...)
		fn(...)
	end
end
_G.NUM_CONTAINER_FRAMES = 0

local hubOpen = false
_G.ForeverGoHub = {
	GetEffectiveScale = function() return 1 end,
	GetLeft = function() return live.hubLeft or 0 end,
	GetRight = function() return (live.hubLeft or 0) + 416 end,
}

local ns = {
	app = {},
	Hub = { IsOpen = function() return hubOpen end, Open = function() hubOpen = true end, Close = function() hubOpen = false end },
	Book = { Right = function() return live.bookRight or 0 end },
	IsDirty = function() return live.dirty or false end,
	Get = function(k) return settings[k] end,
	Session = function() return live.session ~= false end,
	PanelRight = function() return live.panelRight end,
	BagsShown = function() return live.bags or {} end,
	Screen = function() return 1664, 768 end,
	Listen = function(event, fn)
		handlers[event] = handlers[event] or {}
		table.insert(handlers[event], fn)
	end,
}
local function fire(event, ...) for _, fn in ipairs(handlers[event] or {}) do fn(...) end end

assert(loadfile("app/src/main/assets/wow/addons/ForeverGo/Beacon.lua"))("ForeverGo", ns)
fire("PLAYER_LOGIN")
hooksecurefunc(ns.Hub, "Open", ns.BeaconRefresh)
hooksecurefunc(ns.Hub, "Close", ns.BeaconRefresh)
assert(beaconFrame == frames[1], "beacon frame is the first frame created")
local sampler = frames[3]
assert(stripFrame == frames[2] and sampler.name == nil, "v2 strip, then the sampler")

local px = 768 / 1080
assert(#beaconFrame.textures == 31, "31 cells")
assert(math.abs(beaconFrame.w - 124 * px) < 1e-9, "strip is 124 physical px wide")
assert(math.abs(beaconFrame.textures[31].x - 120 * px) < 1e-9, "last cell sits at 120 px")

-- Expected payload string for the bit positions that are on (payload bit n = character n + 1).
local function expect(on)
	local s = {}
	for n = 1, 25 do s[n] = "0" end
	for _, bit in ipairs(on) do s[bit + 1] = "1" end

	return table.concat(s)
end

-- Mirrors BeaconCodec.decode: sync 1011 in cells 0-3, end 1 in cell 30, even parity over cells 4-28 stored in cell 29.
local function decode()
	local values = {}
	for i = 1, 31 do values[i] = beaconFrame.textures[i].v end
	assert(table.concat(values, "", 1, 4) == "1011", "sync")
	assert(values[31] == 1, "end cell")

	local ones, payload = 0, {}
	for i = 5, 29 do
		ones = ones + values[i]
		table.insert(payload, values[i])
	end
	assert((ones % 2 == 1) == (values[30] == 1), "parity")

	return table.concat(payload)
end

local function check(name, on)
	fire("FWT_SETTING", name)
	local want = expect(on)
	assert(decode() == want, name .. ": cells " .. decode() .. " want " .. want)
	assert(ns.BeaconBits() == want, name .. ": BeaconBits")
end

local function reset(state)
	live = state
	settings.touch, settings.beacon = true, true
end

-- Session on, idle: only the session bit.
reset({})
check("session idle", { 0 })
assert(beaconFrame.shown and sampler.shown, "shown in session")

-- The game lists no gamepad (the AFK pad drop): bit 8 in session, so the app re-plugs the stick's pad.
C_GamePad = { GetAllDeviceIDs = function() return {} end }
check("no pad listed", { 0, 8 })
C_GamePad.GetAllDeviceIDs = function() return { 1 } end
check("pad listed", { 0 })
C_GamePad = nil

-- Pad session: session bit off, pad UI on, beacon still shown, hover sampling off.
reset({ session = false, gamepad = true })
check("pad session", { 5 })
assert(beaconFrame.shown, "shown in pad session")
assert(not sampler.shown, "no hover sampling in pad session")

-- Window docked at half the screen width: DOCKR 32 (high bit only) at cell 14.
reset({ panelRight = 832 })
check("window docked", { 0, 1, 10 })

-- Chat box focused and mouse over UI: TYPING and UIHOVER.
reset({ keyFocus = { HasFocus = function() return true end }, foci = { {} } })
check("typing and UI hover", { 0, 2, 3 })

-- A leftover chat box or an unfocused edit box is not typing.
local unfocused = { HasFocus = function() return false end }
_G.ACTIVE_CHAT_EDIT_BOX = unfocused
reset({ keyFocus = unfocused })
check("stale chat box and unfocused box", { 0 })
_G.ACTIVE_CHAT_EDIT_BOX = { HasFocus = function() return true end }
reset({})
check("focused chat box", { 0, 3 })
_G.ACTIVE_CHAT_EDIT_BOX = nil

-- Combat, low HP, targeting, cursor item, addon Edit Mode.
reset({ combat = true, hp = 30, targeting = true, cursor = "item" })
fire("FWT_EDIT", true)
check("combat, low HP and targeting never exported; cursor item, edit", { 0, 4, 9 })
fire("FWT_EDIT", false)

-- Beacon hidden when its setting or the touch master is off.
reset({})
settings.beacon = false
fire("FWT_SETTING", "beacon")
assert(not beaconFrame.shown, "hidden when beacon off")
settings.beacon = true
settings.touch = false
fire("FWT_SETTING", "touch")
assert(not beaconFrame.shown, "hidden when touch off")
settings.touch = true
fire("FWT_SETTING", "touch")
assert(beaconFrame.shown, "shown again")

-- UIHOVER is picked up by the 0.03 s sampler without any event.
reset({})
check("idle before hover", { 0 })
live.foci = { {} }
sampler.scripts.OnUpdate(nil, 0.03)
assert(decode() == expect({ 0, 2 }), "UIHOVER on the sampler tick")

-- Session off stops the sampler and clears UIHOVER.
reset({ session = false })
fire("FWT_ENABLED", false)
assert(not sampler.shown, "sampler hidden when session off")
assert(decode() == expect({}), "no UIHOVER in pad session")

-- Alert events: ALERT flips each time, KIND is the two-bit kind (high bit at cell 21).
reset({})
fire("FWT_EDIT", false)
local alerts = {
	{ "CHAT_MSG_WHISPER", 0 }, { "CHAT_MSG_BN_WHISPER", 0 },
	{ "PARTY_INVITE_REQUEST", 1 }, { "TRADE_SHOW", 1 },
	{ "READY_CHECK", 2 }, { "LFG_PROPOSAL_SHOW", 2 },
	{ "RESURRECT_REQUEST", 3 }, { "CONFIRM_SUMMON", 3 },
}
for n, alert in ipairs(alerts) do
	local event, kind = alert[1], alert[2]
	fire(event)
	local on = { 0 }
	if n % 2 == 1 then table.insert(on, 16) end
	if kind >= 2 then table.insert(on, 17) end
	if kind % 2 == 1 then table.insert(on, 18) end
	check(event, on)
end

-- Health, combat and spell-cast events carry nothing the beacon encodes, so they no longer repaint it.
for _, event in ipairs({ "UNIT_HEALTH", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "CURRENT_SPELL_CAST_CHANGED" }) do
	assert(handlers[event] == nil, event .. " is not listened to")
end

-- The last alert (CONFIRM_SUMMON, kind 3) stays in bits 17-18. A refresh never re-anchors, and recolours only the cells whose value changed.
local function counts(field)
	local total = 0
	for _, t in ipairs(beaconFrame.textures) do total = total + (t[field] or 0) end

	return total
end
reset({})
check("steady before counting", { 0, 17, 18 })
local points, colours = counts("points"), counts("colours")
check("same state again", { 0, 17, 18 })
assert(counts("points") == points and counts("colours") == colours, "an unchanged refresh touches no cell")
live.cursor = "item"
check("cursor item", { 0, 9, 17, 18 })
assert(counts("points") == points, "a state change does not re-anchor")
assert(counts("colours") == colours + 2, "only the cursor cell and the parity cell are recoloured")
reset({})
check("cursor gone", { 0, 17, 18 })

-- The display or UI scale changing (FWT_SCREEN) re-lays the strip at the new pixel size; the bits stay the same.
screenHeight = 1440
fire("FWT_SCREEN")
local px2 = 768 / 1440
assert(counts("points") == points + 31, "FWT_SCREEN re-anchors every cell once")
assert(math.abs(beaconFrame.w - 124 * px2) < 1e-9 and math.abs(beaconFrame.textures[31].x - 120 * px2) < 1e-9, "strip resized to the new pixel")
assert(decode() == expect({ 0, 17, 18 }), "bits unchanged by a screen change")

-- Hub open (bit 20): Open and Close repaint on their own. On the left its right edge (416 of 1664 -> DOCKR 16, bit 11)
-- joins the dock value; on the right it doesn't.
reset({})
ns.Hub.Open()
assert(decode() == expect({ 0, 11, 17, 18, 20 }), "hub open on the left: " .. decode())
ns.Hub.Close()
assert(decode() == expect({ 0, 17, 18 }), "hub closed: " .. decode())
reset({ hubLeft = 1248 })
ns.Hub.Open()
assert(decode() == expect({ 0, 17, 18, 20 }), "hub open on the right: " .. decode())
ns.Hub.Close()

-- Our spellbook docks like a window: its right edge with the side tabs (416 of 1664 -> DOCKR 16, bit 11) and the window bit 1
-- while it shows; the sampler drops both when it closes or hides for a wheel drag.
reset({ bookRight = 416 })
sampler.scripts.OnUpdate(nil, 0.03)
assert(decode() == expect({ 0, 1, 11, 17, 18 }), "book open: docked " .. decode())
live.bookRight = 0
sampler.scripts.OnUpdate(nil, 0.03)
assert(decode() == expect({ 0, 17, 18 }), "book hidden for a wheel drag or closed: no dock " .. decode())

-- Unsaved hub edits (bit 21) follow ns.IsDirty on the FWT_SETTING the edit fires.
reset({ dirty = true })
check("dirty", { 0, 17, 18, 21 })
reset({})
check("clean", { 0, 17, 18 })

-- Bit 19 (show the Use key) is Context.lua's resolved kind; without Context, a soft interact that exists.
reset({})
local kind = "interact"
ns.Context = { Kind = function() return kind end }
fire("FWT_CONTEXT", kind)
assert(decode() == expect({ 0, 17, 18, 19 }), "interact: bit 19")
for _, other in ipairs({ "attack", "petmove" }) do
	kind = other
	fire("FWT_CONTEXT", kind)
	assert(decode() == expect({ 0, 17, 18 }), other .. ": no bit 19")
end
UnitExists = function(unit) return unit == "softinteract" end
fire("FWT_CONTEXT", kind)
assert(decode() == expect({ 0, 17, 18 }), "Context present: UnitExists is not read")
ns.Context = nil
check("no Context, soft interact", { 0, 17, 18, 19 })
UnitExists = function() return false end
check("no Context, nothing", { 0, 17, 18 })
UnitExists = nil

-- Strip v2: the encoder matches the shared fixture an independent Python encoder wrote (BeaconV2Test reads the same file).
local function hex(str)
	local out = {}
	if str ~= "-" then for byte in str:gmatch("%x%x") do out[#out + 1] = tonumber(byte, 16) end end

	return out
end
local unpack = unpack or table.unpack
local fixtures = 0
for line in io.lines("app/src/test/lua/beacon_v2_fixture.txt") do
	if not line:find("^#") then
		local fields = {}
		for field in line:gmatch("%S+") do fields[#fields + 1] = field end
		local frameSeq, bytes, count = tonumber(fields[1]), hex(fields[2]), #fields - 2
		for index = 0, count - 1 do
			local slice = {}
			for n = 1, 12 do slice[n] = bytes[index * 12 + n] end
			local got = table.concat(ns.BeaconV2.Cells(frameSeq, index, count, slice))
			assert(got == fields[3 + index], "fixture seq " .. frameSeq .. " chunk " .. index .. ": " .. got)
		end
		fixtures = fixtures + 1
	end
end
assert(fixtures == 5, "all fixture rows read")

-- Mirrors BeaconV2.decode: 48 digits -> 18 bytes; magic, version and Fletcher-16 must hold, else nil.
local function v2decode(digits)
	local bits = {}
	for i = 1, #digits do
		local v = digits[i]
		bits[#bits + 1], bits[#bits + 2], bits[#bits + 3] = math.floor(v / 4), math.floor(v / 2) % 2, v % 2
	end
	local bytes = {}
	for n = 0, 17 do
		local x = 0
		for k = 1, 8 do x = x * 2 + bits[n * 8 + k] end
		bytes[n + 1] = x
	end
	local a, b = 0, 0
	for n = 1, 16 do a = (a + bytes[n]) % 255; b = (b + a) % 255 end
	if bytes[1] ~= 0x47 or bytes[2] ~= 2 or bytes[17] ~= b or bytes[18] ~= a then return nil end

	return { seq = bytes[3], index = math.floor(bytes[4] / 16), count = bytes[4] % 16, payload = { unpack(bytes, 5, 16) } }
end
local function strip()
	local digits = {}
	for i, t in ipairs(stripFrame.textures) do digits[i] = t.v * 4 + t.g * 2 + t.b end

	return digits
end
local function u16(p, at) return (p[at] * 256 + p[at + 1]) / 65535 end

assert(#stripFrame.textures == 48, "48 strip cells")
assert(math.abs(stripFrame.x - 124 * 768 / 1440) < 1e-9 and math.abs(stripFrame.w - 192 * 768 / 1440) < 1e-9, "strip: 192 px right after the 124 px of v1")

-- A corrupted cell is rejected by the checksum, for every cell of the frame.
reset({})
fire("FWT_SETTING", "v2")
local good = strip()
assert(v2decode(good), "painted strip decodes")
for i = 1, 48 do
	local bad = { unpack(good) }
	bad[i] = (bad[i] + 1) % 8
	assert(v2decode(bad) == nil, "flipped cell " .. i .. " is rejected")
end

-- Idle: no flags, one chunk. The same state again keeps seq; a change moves it on.
local idle = v2decode(strip())
assert(idle.payload[1] == 0 and idle.index == 0 and idle.count == 1, "idle payload")
fire("FWT_SETTING", "v2")
assert(v2decode(strip()).seq == idle.seq, "unchanged message keeps seq")

-- Focused edit box: flag 2 plus its rect as screen fractions, y from the top.
local box = {
	HasFocus = function() return true end,
	GetRect = function() return 96, 108, 480, 32.4 end,
	GetEffectiveScale = function() return 1 end,
}
reset({ keyFocus = box })
fire("FWT_SETTING", "v2")
local typed = v2decode(strip())
assert(typed.seq == (idle.seq + 1) % 256, "seq moves on with the message")
local p = typed.payload
assert(p[1] == 2, "rect flag")
local close = function(got, want) return math.abs(got - want) < 1 / 65535 end
assert(close(u16(p, 2), 0.05) and close(u16(p, 4), 0.87) and close(u16(p, 6), 0.3) and close(u16(p, 8), 0.9), "rect fractions")
assert(decode():sub(4, 4) == "1", "v1 TYPING bit still set")
reset({})
fire("FWT_SETTING", "v2")
assert(v2decode(strip()).payload[1] == 0, "rect gone when focus goes")

-- Quick Options: 0 until the first tap, one more per tap whatever else the strip says, 255 goes round to 1 and never to "none".
-- An app that doesn't know byte 10 reads the same flags and rect.
assert(idle.payload[10] == 0, "a UI load starts at no taps")
ns.BeaconMenu()
assert(v2decode(strip()).payload[10] == 1 and v2decode(strip()).payload[1] == 0, "one tap, no other flag")
live.combat = true
fire("FWT_SETTING", "v2")
assert(v2decode(strip()).payload[10] == 1, "a repaint counts nothing")
reset({ keyFocus = box })
ns.BeaconMenu()
local tapped = v2decode(strip())
assert(tapped.payload[10] == 2 and tapped.payload[1] == 2 and tapped.count == 1, "counted beside a focused field")
for _ = 3, 255 do ns.BeaconMenu() end
assert(v2decode(strip()).payload[10] == 255)
ns.BeaconMenu()
assert(v2decode(strip()).payload[10] == 1, "round to 1")
reset({})

-- One live hit rectangle, including trimmed corners, regardless of the old saved Android position.
ns.Wheel = { Shown = function() return true end, main = box, mainInsets = { left = 10, right = 12, top = 3, bottom = 4 } }
fire("FWT_SETTING", "wheel")
local use = v2decode(strip())
assert(use.count == 1 and use.payload[1] == 4)
assert(close(u16(use.payload, 2), 106 / 1920) and close(u16(use.payload, 6), 564 / 1920))
assert(close(u16(use.payload, 4), 1 - 137.4 / 1080) and close(u16(use.payload, 8), 1 - 112 / 1080))
reset({ keyFocus = box })
fire("FWT_SETTING", "wheel")
assert(v2decode(strip()).payload[1] == 2, "typing has priority")
reset({})
ns.Wheel.Shown = function() return false end
fire("FWT_SETTING", "wheel")
assert(v2decode(strip()).payload[1] == 0, "hidden wheel has no Use area")
ns.Wheel = nil

-- Movie: UIParent hides, the strip has no parent and keeps ticking. Escape's "skip?" dialog clears the flag so the next tap
-- reaches its buttons; the OnUpdate stops once the movie frame is gone.
_G.MovieFrame = newFrame("MovieFrame")
MovieFrame.CloseDialog = newFrame()
MovieFrame.CloseDialog.shown = false
fire("PLAY_MOVIE")
assert(stripFrame.scripts.OnUpdate, "watching while a movie is up")
stripFrame.scripts.OnUpdate(stripFrame, 0.03)
assert(v2decode(strip()).payload[1] == 1, "movie flag")
MovieFrame.CloseDialog.shown = true
stripFrame.scripts.OnUpdate(stripFrame, 0.03)
assert(v2decode(strip()).payload[1] == 0, "skip dialog up: no movie flag")
MovieFrame.shown = false
fire("STOP_MOVIE")
stripFrame.scripts.OnUpdate(stripFrame, 0.03)
assert(v2decode(strip()).payload[1] == 0 and stripFrame.scripts.OnUpdate == nil, "movie gone, OnUpdate off")

_G.CinematicFrame = newFrame("CinematicFrame")
CinematicFrame.closeDialog = newFrame()
CinematicFrame.closeDialog.shown = false
fire("CINEMATIC_START")
stripFrame.scripts.OnUpdate(stripFrame, 0.03)
assert(v2decode(strip()).payload[1] == 1, "cinematic flag")
CinematicFrame.shown = false
fire("CINEMATIC_STOP")
stripFrame.scripts.OnUpdate(stripFrame, 0.03)
assert(v2decode(strip()).payload[1] == 0 and stripFrame.scripts.OnUpdate == nil, "cinematic over")

-- Hidden with the beacon setting, like v1.
settings.beacon = false
fire("FWT_SETTING", "beacon")
assert(not stripFrame.shown, "strip hidden when beacon off")
settings.beacon = true
fire("FWT_SETTING", "beacon")
assert(stripFrame.shown, "strip shown again")

-- Bit 24: the core wants a reload (another mode's addon, or the voice button's Edit Mode saved).
ns.reloadWanted = true
fire("FWT_ENABLED")
assert(decode():sub(25, 25) == "1", "reload wanted sets bit 24")
ns.reloadWanted = nil
fire("FWT_ENABLED")
assert(decode():sub(25, 25) == "0", "no reload wanted clears bit 24")

print("beacon_spec: ok")
