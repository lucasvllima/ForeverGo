-- A small game client for the grid specs: the real Core, wheel, buttons and grid files on frames that keep their places, with
-- state drivers and restricted snippets that run, and the client's combat lock on protected frames. Not a spec itself: the spec loads
-- guard.lua first.
--   local world = dofile("app/src/test/lua/grid_world.lua")
--   local ns = world.boot({ char = saved, forms = 3 })
unpack = unpack or table.unpack
local CORE, TOUCH = "app/src/main/assets/wow/addons/ForeverGo/", "app/src/main/assets/wow/addons/ForeverGo_Touch/"
local W, H = 1664, 768

local world = { combat = false, target = false, pet = false, vehicle = false, bonus = 0, cursor = nil, modifier = false, mouse = { 0, 0 }, down = false, prints = {}, blocked = {}, now = 100 }

-- Protected frames in combat refuse these from normal code, as the client does ("blocked" message).
local LOCKED = { Show = true, Hide = true, SetShown = true, SetPoint = true, ClearAllPoints = true, SetAllPoints = true, SetSize = true, SetWidth = true, SetHeight = true,
	SetScale = true, SetAttribute = true, EnableMouse = true, SetHitRectInsets = true, SetParent = true, SetFrameStrata = true, SetFrameLevel = true, RegisterForClicks = true, SetFrameRef = true,
	SetPassThroughButtons = true, WrapScript = true, Execute = true }
-- What the client's own methods refuse: a nil or another type where they want numbers or a text, and any argument that is there but nil
-- in a list of buttons. "n": a number, "s": a text, "*": anything, but it has to be there. The rest is free.
local ARGS = { SetSize = "nn", SetWidth = "n", SetHeight = "n", SetScale = "n", SetAlpha = "n", SetFrameLevel = "n", SetFrameStrata = "s", SetHitRectInsets = "nnnn", SetID = "n",
	SetAttribute = "s*", GetAttribute = "s", SetAtlas = "s", SetColorTexture = "nnn", SetTextColor = "nnn", SetVertexColor = "nnn", SetTexCoord = "nnnn", SetVerticalScroll = "n", SetFrameRef = "s*",
	SetThickness = "n", SetOffset = "nn", SetPoint = "s", SetScript = "s", HookScript = "s*", SetParent = "*", SetMaxLines = "n", SetShown = "*", EnableMouse = "*", SetEnabled = "*",
	SetPropagateKeyboardInput = "*", EnableKeyboard = "*", SetDuration = "n", SetFromAlpha = "n", SetToAlpha = "n", AddMaskTexture = "*" }
local LISTS = { RegisterForDrag = true, RegisterForClicks = true }
local BUTTONS = { LeftButton = true, RightButton = true, MiddleButton = true }
local function strict(k, ...)
	local kinds, n = ARGS[k] or "", select("#", ...)
	assert(n >= #kinds, "Usage: " .. k)
	for i = 1, #kinds do
		local want, v = kinds:sub(i, i), (select(i, ...))
		assert(want == "*" or want == "n" and type(v) == "number" and v == v or want == "s" and type(v) == "string", ("bad argument #%d to '%s'"):format(i, k))
	end
	for i = 1, LISTS[k] and n or 0 do
		local v = select(i, ...)
		assert(type(v) == "string" and (BUTTONS[v] or k == "RegisterForClicks" and (v:match("^%a+Up$") or v:match("^%a+Down$"))), ("bad argument #%d to '?' (Usage: self:%s(buttons))"):format(i, k))
	end
	-- A place: (point, x, y) or (point, frame, point, x, y); offsets that are given are numbers.
	if k == "SetPoint" and n > 1 then
		local second = (select(2, ...))
		local from = type(second) == "number" and 2 or 4
		assert(second ~= nil or n == 5, "SetPoint: relative to nil")
		for i = from, n do assert(type((select(i, ...))) == "number", ("bad argument #%d to 'SetPoint'"):format(i)) end
	end
end

local restricted = false
local frames, named, drivers, envs = {}, {}, {}, {}
world.frames, world.named, world.drivers = frames, named, drivers

local M = {}
-- An unknown method does nothing; any other unknown field is nil, as on a real frame.
local VERBS = {}
for verb in ("Set Get Is Has Create Clear Register Unregister Enable Disable Add Remove Play Stop Raise Lower Lock Unlock Update Init Reset Insert"):gmatch("%S+") do VERBS[verb] = true end
local meta = { __index = function(t, k)
	if k == "GetStringWidth" and rawget(t, "kind") ~= "FontString" then return nil end
	local method = M[k]
	if not method then
		if type(k) ~= "string" or not VERBS[k:match("^%u%l+") or ""] then return nil end
		method = function() end
	end
	if ARGS[k] or LISTS[k] then
		local plain = method
		method = function(self, ...) strict(k, ...) return plain(self, ...) end
	end
	if not LOCKED[k] then return method end

	return function(self, ...)
		if world.combat and not restricted and rawget(self, "protected") then
			local what = k .. " on " .. tostring(self.name or self.kind)
			world.blocked[#world.blocked + 1] = what
			error("blocked in combat: " .. what, 2)
		end
		return method(self, ...)
	end
end }

local function protect(frame)
	while frame and not rawget(frame, "protected") do
		frame.protected = true
		frame = rawget(frame, "parent")
	end
end

local function region(kind, parent) return setmetatable({ kind = kind, parent = parent, scripts = {}, shown = true, alpha = 1, scale = 1, points = {} }, meta) end

local function newFrame(kind, name, parent, template)
	local f = region(kind, parent)
	f.name, f.template, f.attrs, f.refs, f.scripts, f.wraps, f.isFrame = name, template or "", {}, {}, {}, {}, true
	f.mouse = kind == "Button" or kind == "CheckButton"
	frames[#frames + 1] = f
	if name then named[name], _G[name] = f, f end
	if f.template:find("Secure") then protect(f) end
	if f.template:find("ActionButtonTemplate") or f.template:find("PetActionButtonTemplate") then
		for _, key in ipairs({ "icon", "cooldown", "NormalTexture", "Name", "Count", "HotKey", "Border", "CheckedTexture", "Flash" }) do rawset(f, key, region(key, f)) end
	end
	if f.template:find("ButtonFrameTemplate") or f.template:find("PortraitFrame") then
		f.TitleContainer, f.CloseButton = { TitleText = region("title", f) }, newFrame("Button", nil, f)
	end
	return f
end

-- Taint, for Blizzard's action buttons only: what runs in a snippet or a state driver (restricted) is secure, the rest is our code. A
-- button whose OnShow or OnHide, or a bar whose own Lua Show or Hide, ran from our code keeps fields that make its cooldown fail in a fight.
local blizzard = {}
world.tainted = {}
local function taint(f, what) if not restricted then world.tainted[#world.tainted + 1] = f.name .. " " .. what end end
local function seen(change)
	local was = {}
	for i, b in ipairs(blizzard) do was[i] = b:IsVisible() end
	change()
	for i, b in ipairs(blizzard) do if b:IsVisible() ~= was[i] then taint(b, was[i] and "OnHide" or "OnShow") end end
end
function world.blizzardBar(name)
	local bar = newFrame("Frame", name, UIParent)
	blizzard[#blizzard + 1] = newFrame("CheckButton", name .. "Button1", bar, "SecureActionButtonTemplate")
	-- EditModeActionBarMixin puts its own functions over these; the client's stay as ShowBase and HideBase.
	for _, key in ipairs({ "Show", "Hide" }) do
		bar[key .. "Base"] = M[key]
		bar[key] = function(self) taint(self, key) M[key](self) end
	end
	return bar
end

function M:Show()
	if self.shown then return end
	seen(function() self.shown = true end)
	if self.scripts and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function M:Hide()
	if not self.shown then return end
	seen(function() self.shown = false end)
	if self.scripts and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:IsShown() return self.shown end
function M:IsVisible()
	local f = self
	while f do if not f.shown then return false end f = rawget(f, "parent") end
	return true
end
function M:GetParent() return rawget(self, "parent") end
function M:GetName() return rawget(self, "name") end
function M:SetParent(p)
	assert(not restricted or p == nil or (rawget(p, "template") or ""):find("Secure"), "Invalid frame handle for SetParent")
	seen(function() self.parent = p end)
end
function M:SetAlpha(a) self.alpha = a end
function M:GetAlpha() return self.alpha end
function M:SetScale(s) self.scale = s end
function M:GetScale() return self.scale end
function M:GetEffectiveScale()
	local s, f = 1, self
	while f do s = s * (rawget(f, "scale") or 1) f = rawget(f, "parent") end
	return s
end
function M:SetSize(w, h) self.w, self.h = w, h end
function M:SetWidth(w) self.w = w end
function M:SetHeight(h) self.h = h end
function M:GetWidth() local _, _, w = self:GetRect() return w or rawget(self, "w") or 0 end
function M:GetHeight() local _, _, _, h = self:GetRect() return h or rawget(self, "h") or 0 end
function M:ClearAllPoints() self.points = {} end
function M:SetAllPoints(to) self.points, self.all = {}, to or rawget(self, "parent") end
function M:SetPoint(point, rel, relPoint, x, y)
	if type(rel) == "number" or rel == nil then rel, relPoint, x, y = rawget(self, "parent"), point, rel, relPoint end
	if type(relPoint) == "number" then relPoint, x, y = point, relPoint, x end
	self.all = nil
	for i = #self.points, 1, -1 do if self.points[i][1] == point then table.remove(self.points, i) end end
	self.points[#self.points + 1] = { point, rel, relPoint or point, x or 0, y or 0 }
end
function M:GetPoint(i) local p = self.points[i or 1] if p then return unpack(p) end end

-- Edges on the screen in UIParent units, y up, from one point and a size, or from another frame.
local function screenRect(f)
	if f == UIParent then return 0, 0, W, H end
	if rawget(f, "all") then return screenRect(f.all) end
	local p, w, h = f.points[1], rawget(f, "w"), rawget(f, "h")
	if not (p and w and h and p[2]) then return nil end
	local l, b, rw, rh = screenRect(p[2])
	if not l then return nil end
	local s = f:GetEffectiveScale()
	w, h = w * s, h * s
	local function share(point) return point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5, point:find("BOTTOM") and 0 or point:find("TOP") and 1 or 0.5 end
	local rx, ry = share(p[3])
	local px, py = share(p[1])
	return l + rw * rx + p[4] * s - w * px, b + rh * ry + p[5] * s - h * py, w, h
end
-- left, top, right, bottom from the top left.
function world.rect(f)
	local l, b, w, h = screenRect(f)
	if l then return l, H - b - h, l + w, H - b end
end
-- Where a tap on it counts: the frame less its hit insets.
function world.touch(f)
	local l, t, r, b = world.rect(f)
	local hit, s = rawget(f, "hit") or { 0, 0, 0, 0 }, f:GetEffectiveScale()
	return l + hit[1] * s, t + hit[3] * s, r - hit[2] * s, b - hit[4] * s
end
function M:GetRect()
	local l, b, w, h = screenRect(self)
	if not l then return nil end
	local s = self:GetEffectiveScale()
	return l / s, b / s, w / s, h / s
end
function M:GetLeft() return (self:GetRect()) end
function M:GetRight() local l, _, w = self:GetRect() return l and l + w end
function M:GetTop() local _, b, _, h = self:GetRect() return b and b + h end
function M:GetBottom() local _, b = self:GetRect() return b end
function M:GetCenter() local l, b, w, h = self:GetRect() if l then return l + w / 2, b + h / 2 end end
function M:SetHitRectInsets(...) self.hit = { ... } end
function M:EnableMouse(v) self.mouse = not not v end
function M:IsMouseEnabled() return self.mouse end
function M:IsMouseOver()
	local l, t, r, b = world.rect(self)
	return l ~= nil and world.mouse[1] >= l and world.mouse[1] <= r and world.mouse[2] >= t and world.mouse[2] <= b
end
function M:GetMousePosition() return world.mouse[1] / W, 1 - world.mouse[2] / H end
-- Both come from the parent unless set.
function M:GetFrameStrata()
	local parent = rawget(self, "parent")
	return rawget(self, "strata") or parent and parent:GetFrameStrata() or "MEDIUM"
end
function M:SetFrameStrata(s) self.strata = s end
function M:GetFrameLevel()
	local parent = rawget(self, "parent")
	return rawget(self, "level") or parent and parent:GetFrameLevel() + 1 or 0
end
function M:SetFrameLevel(l) self.level = l end
function M:SetID(id) self.id = id end
function M:GetID() return rawget(self, "id") or 0 end
function M:IsProtected() return not not rawget(self, "protected") end
function M:GetObjectType() return self.kind end
function M:HasScript(s) return s ~= "PostClick" or self.kind == "Button" or self.kind == "CheckButton" end
function M:SetScript(s, fn) self.scripts[s] = fn end
function M:GetScript(s) return self.scripts[s] end
function M:HookScript(s, fn)
	local old = self.scripts[s]
	self.scripts[s] = old and function(...) old(...) fn(...) end or fn
end
function M:RegisterForClicks(...) self.clicks = { ... } end
function M:RegisterForDrag(...)
	self.drags = {}
	for _, button in ipairs({ ... }) do self.drags[button] = true end
end
function M:CreateTexture() return region("Texture", self) end
function M:CreateMaskTexture() return region("MaskTexture", self) end
function M:CreateFontString() return region("FontString", self) end
function M:CreateLine() return region("Line", self) end
function M:CreateAnimationGroup() return region("AnimationGroup", self) end
function M:CreateAnimation() return region("Animation", self) end
function M:SetText(t) self.text = t end
function M:GetText() return rawget(self, "text") end
function M:GetStringWidth() return #tostring(rawget(self, "text") or "") * 7 end
function M:GetStringHeight() return 12 end
function M:SetAtlas(a) self.atlas, self.texture = a, nil end
function M:GetAtlas() return rawget(self, "atlas") end
function M:SetTexture(t) self.texture, self.atlas = t, nil end
function M:GetTexture() return rawget(self, "texture") end
function M:GetTexCoord() return 0, 0, 0, 1, 1, 0, 1, 1 end
function M:SetVertexColor(...) self.vertex = { ... } end
function M:SetColorTexture(...) self.color = { ... } end
function M:SetEnabled(v) self.enabled = not not v end
function M:IsEnabled() return rawget(self, "enabled") ~= false end
function M:SetChecked(v) self.checked = v end
function M:GetChecked() return rawget(self, "checked") end
for _, kind in ipairs({ "Normal", "Highlight", "Pushed", "Checked" }) do
	M["Get" .. kind .. "Texture"] = function(self)
		local key = "tex" .. kind
		if not rawget(self, key) then rawset(self, key, region("Texture", self)) end
		return rawget(self, key)
	end
end
function M:Play() self.played = (rawget(self, "played") or 0) + 1 end
function M:IsPlaying() return false end
function M:SetScrollChild(child) self.child, child.points = child, { { "TOPLEFT", self, "TOPLEFT", 0, 0 } } end
function M:SetVerticalScroll(v)
	self.vscroll = v
	if rawget(self, "child") then self.child.points[1][5] = v end
end
function M:GetVerticalScroll() return rawget(self, "vscroll") or 0 end
function M:GetFont() return "font", 10, "" end

-- Restricted code: only these are known to a snippet.
local API
local function env(owner)
	if not envs[owner] then envs[owner] = setmetatable({ owner = owner }, { __index = API }) end
	return envs[owner]
end
local function snippet(owner, body, signature, ...)
	local fn = assert(load("local " .. signature .. " = ...\n" .. body, "snippet", "t", env(owner)))
	local was = restricted
	restricted = true
	local out = table.pack(pcall(fn, ...))
	restricted = was
	assert(out[1], out[2])
	return unpack(out, 2, out.n)
end
local function normal(fn, ...)
	local was = restricted
	restricted = false
	fn(...)
	restricted = was
end

function M:GetAttribute(name) return self.attrs[name] end
function M:SetAttribute(name, value)
	self.attrs[name] = value
	local state = name:match("^state%-(.+)")
	local body = state and self.attrs["_onstate-" .. state]
	if body then snippet(self, body, "self, stateid, newstate", self, state, value) end
	if self.scripts.OnAttributeChanged then normal(self.scripts.OnAttributeChanged, self, name, value) end
end
function M:SetFrameRef(label, frame) self.refs[label] = frame end
function M:GetFrameRef(label) return self.refs[label] end
function M:GetChildList(list) for _, f in ipairs(frames) do if rawget(f, "parent") == self then list[#list + 1] = f end end return list end
function M:Execute(body) snippet(self, body, "self", self) end
function M:RunAttribute(name) snippet(self, self.attrs[name], "self, button", self, "LeftButton") end
function M:WrapScript(frame, script, pre) frame.wraps[script] = { owner = self, body = pre } end

local function condition(text)
	if text == "" then return true end
	for one in text:gmatch("[^,]+") do
		local value = one:match("^@") and true or nil
		if one == "exists" then value = world.target elseif one == "noexists" then value = not world.target
		elseif one == "harm" then value = world.target elseif one == "combat" then value = world.combat
		elseif one == "pet" then value = world.pet elseif one == "vehicleui" then value = world.vehicle
		elseif one:match("^bonusbar:") then value = world.bonus == tonumber(one:match("%d+"))
		elseif value == nil then value = false end
		if not value then return false end
	end
	return true
end
local function evaluate(rule)
	for part in (rule .. ";"):gmatch("%s*([^;]*);") do
		local conds, value = part:match("^(.-)%s*([^%[%]]*)$")
		if conds == "" then return value end
		for group in conds:gmatch("%[([^%]]*)%]") do if condition(group) then return value end end
	end
end

local function drive(f, state, rule)
	local value = evaluate(rule)
	if state == "visibility" then
		if value == "show" ~= f.shown then
			local fn = f.scripts[value == "show" and "OnShow" or "OnHide"]
			local was = restricted
			restricted = true
			seen(function() f.shown = value == "show" end)
			restricted = was
			if fn then normal(fn, f) end
		end
	elseif f.attrs["state-" .. state] ~= value then
		local was = restricted
		restricted = true
		f:SetAttribute("state-" .. state, value)
		restricted = was
	end
end
function world.update() for f, list in pairs(drivers) do for state, rule in pairs(list) do drive(f, state, rule) end end end

function RegisterStateDriver(f, state, rule)
	assert(not world.combat, "state driver in combat")
	assert(type(f) == "table" and type(state) == "string" and type(rule) == "string", "bad argument to RegisterStateDriver")
	drivers[f] = drivers[f] or {}
	drivers[f][state] = rule
	drive(f, state, rule)
end
function UnregisterStateDriver(f, state)
	assert(not world.combat, "state driver in combat")
	if drivers[f] then drivers[f][state] = nil end
end
function SecureHandlerSetFrameRef(f, label, ref) f:SetFrameRef(label, ref) end
function SecureHandlerWrapScript(f, script, owner, pre) owner:WrapScript(f, script, pre) end

-- Events and the finger -------------------------------------------------------------------------------------------------------

local ns
function world.fire(...) ns.Fire(...) end

-- A fight: the event comes first, then the lock, then the drivers, as in the game.
function world.fight(on)
	if on then
		ns.Fire("PLAYER_REGEN_DISABLED")
		world.combat = true
		world.update()
	else
		world.combat = false
		world.update()
		ns.Fire("PLAYER_REGEN_ENABLED")
	end
	world.check()
end
function world.setTarget(on) world.target = on world.update() ns.Fire("PLAYER_TARGET_CHANGED") world.check() end
function world.setBonus(n) world.bonus = n world.update() world.check() end

-- Time passes: every shown frame's OnUpdate, once.
function world.tick(seconds)
	world.now = world.now + seconds
	for i = 1, #frames do
		local f = frames[i]
		if f.scripts.OnUpdate and f:IsVisible() then f.scripts.OnUpdate(f, seconds) end
	end
	world.check()
end

-- What a finger at x, y (UIParent units from the top left) reaches: the topmost shown frame with its mouse on, nil for the world.
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
function world.at(x, y)
	local best, top
	for i, f in ipairs(frames) do
		if f.mouse and f ~= UIParent and f:IsVisible() and world.rect(f) then
			local l, t, r, b = world.touch(f)
			if x >= l and x < r and y >= t and y < b then
				local order = (STRATA[f:GetFrameStrata()] or 3) * 1e6 + f:GetFrameLevel() * 1e4 + i
				if not top or order > top then best, top = f, order end
			end
		end
	end
	return best
end

function world.click(f, mouse)
	local s = f.scripts
	if s.PreClick then s.PreClick(f, mouse or "LeftButton") end
	if f.attrs._onclick then snippet(f, f.attrs._onclick, "self, button, down", f, mouse or "LeftButton", false) end
	if s.OnClick then s.OnClick(f, mouse or "LeftButton") end
	if s.PostClick then s.PostClick(f, mouse or "LeftButton") end
	world.check()
end

-- A swipe over a secure button: down at one point, the drag starts at the next. held: the finger rested first.
function world.swipe(f, x1, y1, x2, y2, held)
	world.mouse = { x1, y1 }
	if held then snippet(f, f.attrs._onmousedown, "self, button", f, "RightButton") end
	snippet(f, f.attrs._onmousedown, "self, button", f, "LeftButton")
	world.mouse = { x2, y2 }
	local wrap = f.wraps.OnDragStart
	snippet(wrap.owner, wrap.body, "self, button", f, "LeftButton")
	world.check()
end

-- A custom button on the grid, as the copy from the wheel makes them. Its number.
function world.addQuick(entry)
	local Grid, i = ns.Grid, 1
	local grid, now = Grid.Data(), Grid.Live()
	while grid.quick[i] do i = i + 1 end
	grid.quick[i], grid.items["q" .. i] = entry, Grid.Pin(Grid.Nearest(now.set, { c = 40, r = 10, w = 3, h = 3 }, now.m), now.m)
	Grid.Changed() Grid.Apply()
	return i
end

-- Hold, then drag, on any button: the app's right click on the still finger, then a press there and the way. stay: the finger is still down.
-- The addon polls the button, so every shown frame's OnUpdate runs.
local function handle(f, script, button)
	local wrap, body = f.wraps[script], script == "OnMouseDown" and f.attrs._onmousedown
	local go = true
	if body then snippet(f, body, "self, button", f, button) end
	if wrap then go = snippet(wrap.owner, wrap.body, "self, button", f, button) ~= false end
	if f.scripts[script] and go then f.scripts[script](f, button) end
end
function world.hold(f, x, y)
	world.mouse = { x, y }
	handle(f, "OnEnter")
	handle(f, "OnMouseDown", "RightButton")
	if f.scripts.OnMouseUp then f.scripts.OnMouseUp(f, "RightButton") end
	if table.concat(rawget(f, "clicks") or {}, " "):find("Right") or (rawget(f, "clicks") or {})[1] == "AnyUp" then
		if f.attrs._onclick then snippet(f, f.attrs._onclick, "self, button, down", f, "RightButton", false) end
		for _, script in ipairs({ "PreClick", "OnClick", "PostClick" }) do if f.scripts[script] then f.scripts[script](f, "RightButton") end end
	end
end
function world.leave(f)
	world.mouse = { 0, 0 }
	handle(f, "OnLeave")
	world.check()
end
function world.dragTo(f, x, y, stay)
	local from = world.mouse
	world.down = true
	handle(f, "OnMouseDown", "LeftButton")
	world.mouse = { from[1] + 12, from[2] + 3 }
	if rawget(f, "drags") and f.drags.LeftButton then handle(f, "OnDragStart", "LeftButton") end
	for i = 1, 3 do
		world.mouse = { from[1] + (x - from[1]) * i / 3, from[2] + (y - from[2]) * i / 3 }
		world.tick(0.02)
	end
	if not stay then world.lift() end
end
function world.lift()
	world.down = false
	world.tick(0.02)
end

function world.check()
	assert(#world.blocked == 0, "blocked: " .. table.concat(world.blocked, "; "))
	assert(#world.tainted == 0, "SetCooldown refuses secret values, tainted by our code: " .. table.concat(world.tainted, "; "))
	for _, line in ipairs(world.prints) do assert(not line:find("error skipped", 1, true), line) end
end

-- Client functions ------------------------------------------------------------------------------------------------------------

local function noop() end
function CreateFrame(kind, name, parent, template)
	assert(not (world.combat and template and template:find("Secure")), "a protected frame made in combat")
	return newFrame(kind, name, parent, template)
end
function InCombatLockdown() return world.combat end
function GetPhysicalScreenSize() return world.pixels[1], world.pixels[2] end
function print(...) world.prints[#world.prints + 1] = table.concat({ ... }, " ") end
function hooksecurefunc(t, key, fn)
	if type(t) == "string" then t, key, fn = _G, t, key end
	local old = t[key]
	t[key] = function(...) if old then old(...) end fn(...) end
end
function GetCursorInfo() if world.cursor then return unpack(world.cursor) end end
function ClearCursor() world.cursor = nil end
function GetCursorPosition() return world.mouse[1], H - world.mouse[2] end
function IsMouseButtonDown() return world.down end
function GetMouseFoci() return {} end
function GetTime() return world.now end
function time() return 1000 end
function GetCVarBool() return true end
function GetCVar() return "1" end
function UnitExists(unit) return unit == "target" and world.target or unit == "pet" and world.pet or false end
function UnitClass() return "Warrior", world.class or "WARRIOR" end
function UnitName() return world.player or "Me" end
function UnitLevel() return 60 end
function GetRealmName() return "Realm" end
function HasPetUI() return world.pet end
function GetActionBarPage() return 1 end
function HasBonusActionBar() return world.bonus > 0 end
function GetBonusBarIndex() return 6 + world.bonus end
function GetNumShapeshiftForms() return world.forms or 0 end
function GetShapeshiftFormInfo(i) return "form" .. i, false, true, 2456 + i end
function GetShapeshiftFormCooldown() return 0, 0, 1 end
function GetPetActionInfo(i) return "pet" .. i end
function GetPetActionCooldown() return 0, 0, 1 end
function HasAction(slot) return (world.actions or {})[slot] ~= nil end
function GetActionInfo(slot) local a = (world.actions or {})[slot] if a then return a[1], a[2] end end
function PickupAction(slot) world.cursor, world.actions[slot] = world.actions[slot], nil end
function GetMacroInfo() end
function GetNumMacros() return 0, 0 end
function GetItemInfo(id) return "Item " .. id end
function IsControlKeyDown() return false end
function GetInventoryItemTexture() return "weapon" end
function SetPortraitTexture() end
function ReloadUI() end
for _, name in ipairs({ "MouselookStart", "MouselookStop", "JumpOrAscendStart", "AscendStop", "SetOverrideBindingClick", "ClearOverrideBindings", "CloseAllWindows" }) do _G[name] = noop end
CANCEL, SAVE, UNDO = "Cancel", "Save", "Undo"
SlashCmdList = {}
C_Timer = { After = function(_, fn) fn() end, NewTimer = function() return { Cancel = noop } end }
C_Texture = { GetAtlasInfo = function() return { file = 1, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 } end }
C_Spell = { GetSpellTexture = function(id) return "spell" .. tostring(id) end, GetSpellName = function(id) return "Spell " .. tostring(id) end, IsSpellUsable = function() return true, false end,
	IsCurrentSpell = function() return false end, IsSpellInRange = noop, IsAutoRepeatSpell = function() return false end }
C_Item = { GetItemIconByID = function(id) return "item" .. id end, GetItemCount = function() return 1 end, GetItemSpell = function(id) return id < 1000 and "use" or nil end, IsEquippableItem = function(id) return id >= 2000 end }

API = {
	tonumber = tonumber, abs = math.abs, newtable = function() return {} end, tremove = table.remove, pairs = pairs, ipairs = ipairs,
	HasVehicleActionBar = function() return world.vehicle end, GetVehicleBarIndex = function() return 12 end,
	HasOverrideActionBar = function() return false end, GetOverrideBarIndex = function() return 14 end,
	HasTempShapeshiftActionBar = function() return false end, GetTempShapeshiftBarIndex = function() return 13 end,
	HasBonusActionBar = function() return world.bonus > 0 end, GetBonusBarIndex = function() return 6 + world.bonus end,
	GetActionBarPage = function() return 1 end, IsModifiedClick = function() return world.modifier end, PlayerInCombat = function() return world.combat end,
}

-- What the app sends: places of the wheel's controls on this phone.
local KEYS = {
	{ rect = { 0.62, 0.85, 0.655, 0.925 }, key = "JUMP", point = "BOTTOMRIGHT", x = 168.5, y = 22, scale = 1, size = 42 },
	{ rect = { 0, 0.58, 0.38, 1 }, key = "STICK", point = "BOTTOMLEFT", x = 0, y = 0, scale = 1, size = 316, height = 161, minScale = 0.5, maxScale = 1.5 },
	{ key = "LATCH", point = "BOTTOMLEFT", x = 3, y = 8, scale = 1, size = 30, height = 114 },
	{ rect = { 0.23, 0.8, 0.27, 0.87 }, key = "CHAT", point = "BOTTOMLEFT", x = 192, y = 45, scale = 1, size = 30 },
	{ rect = { 0.23, 0.9, 0.26, 0.97 }, key = "MIC", point = "BOTTOMLEFT", x = 192, y = 10, scale = 1, size = 26 },
}
world.FILES = { "TouchCore", "Grid", "Slotless", "Wheel", "Context", "Buttons", "GridButtons", "GridCopy", "GoActions", "Actions", "Spellbook", "EditBar", "EditMode", "GridEdit", "GridChoose", "Hud" }

-- spec: char and db (saved variables), forms, screen = { w, h, density, cutout }, files, setup = function(ns) before login, broken (a file
-- that fails stops only itself, as in the game).
function world.boot(spec)
	spec = spec or {}
	for i = #frames, 1, -1 do frames[i] = nil end
	for k in pairs(named) do named[k] = nil end
	for k in pairs(drivers) do drivers[k] = nil end
	envs, world.prints, world.blocked, world.tainted, world.combat, blizzard = {}, {}, {}, {}, false, {}
	world.forms = spec.forms or 0
	local screen = spec.screen or { w = 3120, h = 1440, density = 3.75, cutout = 0 }
	-- pixels: the game's picture, when it draws fewer than the screen has.
	world.pixels = spec.pixels or { screen.w, screen.h }
	H = 768
	W = H * screen.w / screen.h
	UIParent = newFrame("Frame", "UIParent")
	GameTooltip, UIErrorsFrame, WorldFrame = newFrame("GameTooltip", "GameTooltip"), newFrame("Frame", "UIErrorsFrame"), newFrame("Frame", "WorldFrame")
	ForeverGoUI, ForeverGoDB, ForeverGoCharDB = nil, spec.db, spec.char
	GetServerTime = function() return 1000 end
	ForeverGoAppSettings = { v = 4, stamp = 1, heartbeat = 1000, keysStamp = 3, session = { v = "touch", at = 1000 }, appValues = { touch = true, addonUi = true },
		screen = screen, screens = spec.screens, keys = spec.keys or KEYS, rects = spec.rects or { stick = { 0, 0.58, 0.38, 1 }, jump = { 0.86, 0.84, 0.9, 0.95 } } }
	SlashCmdList, ns = {}, {}
	if spec.frames then spec.frames() end
	world.ns = ns
	C_AddOns = { LoadAddOn = function(name)
		assert(name == "ForeverGo_Touch")
		for _, file in ipairs(spec.files or world.FILES) do
			local chunk = loadfile(TOUCH .. file .. ".lua")
			if chunk then
				local ok, err = xpcall(chunk, debug.traceback, "ForeverGo_Touch", {})
				if not ok and not spec.broken then io.stderr:write(err, "\n") os.exit(1) end
			else error(file) end
		end
		return true
	end }
	assert(loadfile(CORE .. "Core.lua"))("ForeverGo", ns)
	for _, file in ipairs(spec.core or {}) do assert(loadfile(CORE .. file .. ".lua"))("ForeverGo", ns) end
	if spec.setup then spec.setup(ns) end
	ns.Fire("ADDON_LOADED", "ForeverGo")
	ns.Fire("PLAYER_LOGIN")
	ns.Fire("PLAYER_ENTERING_WORLD")
	-- Past the wait for the action bars, unless the spec is about it.
	if not spec.fresh then world.now = world.now + 60 end
	world.update()
	world.check()
	return ns
end

-- Resizes the game's window, as when a foldable phone opens or closes.
function world.resize(pw, ph)
	world.pixels = { pw, ph }
	W = H * pw / ph
	world.ns.Fire("DISPLAY_SIZE_CHANGED")
	world.update()
	world.check()
end

-- Every frame's place, size, shown state, attributes, drivers, touch area and transparency, as text per name.
function world.snapshot(skip)
	local out = {}
	for _, f in ipairs(frames) do
		local name = type(f.name) == "string" and f.name
		if name and not (skip and skip(name)) then
			local line = {}
			for _, p in ipairs(f.points) do line[#line + 1] = ("%s %s %s %.3f %.3f"):format(p[1], tostring(p[2] and p[2].name), p[3], p[4], p[5]) end
			line[#line + 1] = ("size %s %s scale %s alpha %s shown %s mouse %s"):format(tostring(f.w), tostring(f.h), f.scale, f.alpha, tostring(f.shown), tostring(f.mouse))
			for _, v in ipairs(rawget(f, "hit") or { 0, 0, 0, 0 }) do line[#line + 1] = ("hit %.3f"):format(v) end
			local attrs = {}
			for k, v in pairs(f.attrs) do if type(v) ~= "table" then attrs[#attrs + 1] = k .. "=" .. tostring(v) end end
			for k, v in pairs(drivers[f] or {}) do attrs[#attrs + 1] = "driver " .. k .. "=" .. v end
			table.sort(attrs)
			line[#line + 1] = table.concat(attrs, "|")
			local slot = rawget(f, "fwtSlot")
			if slot then line[#line + 1] = ("slot %s %s %s"):format(slot.d, tostring(slot.border.atlas), tostring(slot.square)) end
			out[name] = table.concat(line, "\n")
		end
	end
	return out
end

return world
