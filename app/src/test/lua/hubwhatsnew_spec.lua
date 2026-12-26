-- Run from the repo root: /opt/homebrew/bin/lua app/src/test/lua/hubwhatsnew_spec.lua
-- What's new page: sections per version, wrapped bullets, the tab badge until the newest version's page is opened.
dofile("app/src/test/lua/guard.lua")
local DIR = "app/src/main/assets/wow/addons/ForeverGo/"
local TOUCH = "app/src/main/assets/wow/addons/ForeverGo_Touch/"

local noop = function() end
local made, texts = {}, {}
local frame
local methods = {
	Show = function(self) self.shown = true end,
	Hide = function(self) self.shown = false end,
	IsShown = function(self) return self.shown end,
	SetShown = function(self, v) self.shown = not not v end,
	SetScript = function(self, k, fn) self.scripts[k] = fn end,
	SetSize = function(self, w, h) self.w, self.h = w, h end,
	SetHeight = function(self, h) self.h = h end,
	SetWidth = function(self, w) self.w = w end,
	GetHeight = function(self) return self.h or 0 end,
	GetWidth = function(self) return self.w or 0 end,
	GetStringHeight = function() return 14 end,
	SetText = function(self, t) self.text = t end,
	SetPoint = function(self, ...) self.point = { ... } end,
	GetTexCoord = function() return 0, 0, 0, 1, 1, 0, 1, 1 end,
	GetFrameLevel = function() return 1 end,
	GetVerticalScroll = function() return 0 end,
	CreateFontString = function()
		local fs = frame()
		texts[#texts + 1] = fs
		return fs
	end,
}
local function create() return frame() end
frame = function(template)
	local f = setmetatable({ shown = true, scripts = {}, template = template }, {
		__index = function(_, k)
			if methods[k] then return methods[k] end
			if type(k) ~= "string" or not k:find("^%u") then return nil end
			if k:find("^Create") then return create end
			return noop
		end,
	})
	if template == "SettingsFrameTemplate" then
		f.Bg, f.NineSlice, f.ClosePanelButton = frame(), frame(), frame()
		f.NineSlice.Text = frame()
	end
	if template == "InsetFrameTemplate" then f.Bg = frame() end
	return f
end

function CreateFrame(kind, name, parent, template)
	local f = frame(template)
	f.kind, f.name, f.parent = kind, name, parent
	made[#made + 1] = f
	return f
end
function InCombatLockdown() return false end
function time() return os.time() end
function print() end
function GetCursorPosition() return 0, 0 end
C_Timer = { After = function(_, fn) fn() end }
SlashCmdList = {}
UIParent = frame()
UIParent.h, UIParent.w = 768, 1664
function ClearOverrideBindings() end
function SetOverrideBindingClick() end
function GetCVar() end

local ns = { WindowStrata = function() end }
-- Core files from ForeverGo/, touch files from ForeverGo_Touch/.
local function load(name) assert(loadfile((name == "Settings.lua" and "app/src/test/lua/" or io.open(TOUCH .. name) and TOUCH or DIR) .. name))("ForeverGo", ns) end
for _, name in ipairs({ "Settings.lua", "Core.lua", "TouchCore.lua", "Control.lua", "Options.lua", "Hub.lua", "HubWhatsNew.lua" }) do load(name) end
ForeverGoDB, ForeverGoCharDB = nil, nil
ns.Fire("ADDON_LOADED", "ForeverGo")
local News = ns.WhatsNew

local function shown(text) for _, fs in ipairs(texts) do if fs.text == text then return fs end end end

-- The shipped notes: the newest version has items, so it starts out new.
local newest = News.NEWS[1].version
assert(newest == "0.6.0" and #News.NEWS[1].items > 0, "0.6.0 notes")
-- Someone who read the last notes sees the marker again.
ns.db.whatsNewSeen = "0.5.5"
assert(News.IsNew() == true, "0.6.0 is new after 0.5.5")
ns.db.whatsNewSeen = nil
for _, name in ipairs({ "ForeverGo", "ForeverGo_Touch", "ForeverGo_Controller" }) do
	local toc = assert(io.open(DIR .. "../" .. name .. "/" .. name .. ".toc")):read("*a")
	assert(toc:match("## Version: ([%d.]+)") == newest, name .. " has the version of the newest notes")
end

-- A version with notes is new until its page opens.
table.insert(News.NEWS, 1, { version = "0.7.0", date = "2026-12-09", items = { "First", "Second" } })
table.insert(News.NEWS, 2, { version = "0.5.9", date = "", items = {} })
assert(News.IsNew() == true and ns.db.whatsNewSeen == nil, "new before opening")
assert(ns.Hub.Open("whatsnew"), "opens")
assert(ns.db.whatsNewSeen == "0.7.0" and News.IsNew() == false, "opening marks the newest seen")

-- Sections per version (date only when set), bullets stacked down the page, the empty note for a version without items.
assert(shown("0.7.0 · 2026-12-09") and shown("0.5.9") and shown("0.5.0 · 2026-12-17") and shown("0.4.0 · 2026-12-09"), "version sections")
local first, second, empty = shown("• First"), shown("• Second"), shown("No notes for this version yet.")
assert(first and second and empty, "bullets and empty note")
assert(second.point[3] < first.point[3] and empty.point[3] < second.point[3], "stacked down the page")
assert(first.w > 0, "bullets wrap to the row width")

-- A stale seen version makes it new again.
ns.db.whatsNewSeen = "0.4.0"
assert(News.IsNew() == true, "stale seen -> new")
io.write("hubwhatsnew_spec ok\n")
