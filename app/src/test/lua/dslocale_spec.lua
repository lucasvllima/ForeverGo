dofile("app/src/test/lua/guard.lua")

-- Verifies the 3DS addon localization table in DsLayout.lua matches ForeverGo's 10-locale pattern:
-- every WoW client locale has every key, enGB -> enUS, esMX -> esES, unknown -> enUS,
-- and every U.L("...") call across Ds*.lua references an existing key.

_G.ForeverGoUI = { app = {}, Listen = function() end, State = {}, db = {} }
dofile("app/src/main/assets/wow/addons/ForeverGo_Controller/DsLayout.lua")

local U = _G.ForeverGoUI.DsUtil
assert(U and U.STRINGS and U.Strings and U.L, "DsUtil localization API missing")

local en = U.STRINGS.enUS
local locales = { "enUS", "deDE", "frFR", "esES", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }
for _, code in ipairs(locales) do
	local t = U.STRINGS[code]
	assert(t, "missing locale: " .. code)
	for k in pairs(en) do
		assert(type(t[k]) == "string" and #t[k] > 0, "missing/empty key '" .. k .. "' in " .. code)
	end
	for k in pairs(t) do
		assert(en[k], "extra key '" .. k .. "' in " .. code)
	end
end

assert(U.Strings("enGB") == en, "enGB should alias enUS")
assert(U.Strings("esMX") == U.STRINGS.esES, "esMX should alias esES")
assert(U.Strings("xxXX") == en, "unknown locale should fall back to enUS")

local files = { "DsLayout.lua", "DsMap.lua", "DsBags.lua", "DsQuests.lua", "DsChat.lua", "DsMenu.lua" }
local used = {}
for _, f in ipairs(files) do
	local path = "app/src/main/assets/wow/addons/ForeverGo_Controller/" .. f
	assert(loadfile(path))
	local fh = assert(io.open(path, "r"))
	local src = fh:read("*a")
	fh:close()
	for key in src:gmatch([[U%.L%("([^"]+)"%)]]) do
		assert(en[key], "unknown U.L key '" .. key .. "' in " .. f)
		used[key] = true
	end
end
for k in pairs(en) do
	assert(used[k], "unused key in STRINGS: " .. k)
end

print("dslocale_spec ok")
