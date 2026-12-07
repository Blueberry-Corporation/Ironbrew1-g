-- FluxusZ Command  v2.1.3
-- FluxusZ_2 window with the Executor tab turned into a Command tab: command line + tap-to-run command list.
-- Small (UIScale), fully transparent background, drag by the header or the sidebar logo (mouse and touch), UI size - / + lives in the Settings tab.
-- The F button toggles the window (drag it to move it) and ] does too. Fly / cframefly / bypassfly spawn their own
-- draggable switch button, invisible opens its own panel. Engine = FluxuszAdmin_2 plus bhop.

local Engine = (function()
if not game:IsLoaded() then
	game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G
if env.FluxusAdmin and env.FluxusAdmin.destroy then
	pcall(env.FluxusAdmin.destroy)
end

local function svc(name)
	local s = game:GetService(name)
	if cloneref then
		local ok, c = pcall(cloneref, s)
		if ok and c then
			return c
		end
	end
	return s
end

local Players = svc("Players")
local RunService = svc("RunService")
local UIS = svc("UserInputService")
local TweenService = svc("TweenService")
local Lighting = svc("Lighting")
local TeleportService = svc("TeleportService")
local Http = svc("HttpService")
local VirtualUser = svc("VirtualUser")
local CoreGui = svc("CoreGui")
local TextService = svc("TextService")

local lp = Players.LocalPlayer
local ZERO = Vector3.new(0, 0, 0)

-- FluxusZ palette (taken from FluxusZ_2)
local ACCENT = Color3.fromRGB(105, 143, 242)
local BG = Color3.fromRGB(22, 24, 27)
local PANEL = Color3.fromRGB(23, 25, 31)
local CARD = Color3.fromRGB(34, 33, 39)
local CHIP = Color3.fromRGB(56, 59, 74)
local TEXT = Color3.fromRGB(255, 255, 255)
local DIM = Color3.fromRGB(133, 139, 175)
local ERR = Color3.fromRGB(242, 105, 120)
local WARN = Color3.fromRGB(245, 190, 90)
local INFO = Color3.fromRGB(150, 180, 255)

local IMG_BUTTON = "rbxassetid://105334603868078"
local IMG_LOGO = "rbxassetid://76793970636872"

-- Flight switch icons. Upload white lucide PNGs as Decals and paste the asset id (number or full rbxassetid:// string).
-- Empty string = the switch falls back to the F logo.
local FLY_ICON = "113371910716675" -- fly
local CFLY_ICON = "" -- cframefly (suggested: lucide "navigation")
local FREEZE_ICON = "" -- freeze switch. Empty = the button shows no icon for now (suggested: lucide "snowflake")

local function iconId(v)
	v = tostring(v or ""):gsub("%s", "")
	if v == "" then
		return nil
	end
	if v:match("^%d+$") then
		return "rbxassetid://" .. v
	end
	return v
end

local W = Enum.FontWeight
local FONT_ID = "rbxassetid://12187365977"

local function ff(weight)
	local ok, f = pcall(Font.new, FONT_ID, weight, Enum.FontStyle.Normal)
	if ok and f then
		return f
	end
	return Font.new("rbxasset://fonts/families/GothamSSm.json", weight, Enum.FontStyle.Normal)
end

-- connection bookkeeping
local conns = {}
local named = {}

local function track(c)
	conns[#conns + 1] = c
	return c
end

local function bind(name, signal, fn)
	if named[name] then
		named[name]:Disconnect()
	end
	named[name] = signal:Connect(fn)
end

local function unbind(name)
	if named[name] then
		named[name]:Disconnect()
		named[name] = nil
	end
end

-- gui helpers
local function new(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props) do
		o[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function round(o, r)
	new("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end

local function stroke(o, color, t, a)
	return new("UIStroke", {
		Color = color,
		Thickness = t,
		Transparency = a,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, o)
end

-- sweep leftovers from an earlier run whose teardown did not finish, so a re-execute never stacks a second F button
local sweepRoots = { CoreGui, lp:FindFirstChildOfClass("PlayerGui") }
if gethui then
	local ok, h = pcall(gethui)
	if ok and h then
		sweepRoots[#sweepRoots + 1] = h
	end
end
for _, root_ in pairs(sweepRoots) do
	pcall(function()
		for _, c in ipairs(root_:GetChildren()) do
			if (c.Name == "FluxusAdmin" or c.Name == "FluxusAdminWindow") and c:IsA("ScreenGui") then
				c:Destroy()
			end
		end
	end)
end

local gui = Instance.new("ScreenGui")
gui.Name = "FluxusAdmin"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function()
	gui.ScreenInsets = Enum.ScreenInsets.None
end)

if syn and syn.protect_gui then
	pcall(syn.protect_gui, gui)
end
local parented = pcall(function()
	gui.Parent = (gethui and gethui()) or CoreGui
end)
if not parented or not gui.Parent then
	gui.Parent = lp:WaitForChild("PlayerGui")
end

-- watchdog: if the game or an anti-cheat pulls the gui out of the DataModel, say so in the console (F9) and try to
-- put it back. A destroyed instance cannot be reparented, so that case only logs.
local guiParent = gui.Parent
local tearingDown = false
track(gui.AncestryChanged:Connect(function(_, parent)
	if tearingDown or parent ~= nil then
		return
	end
	warn("[FluxusAdmin] gui was removed from the game (destroyed or unparented by the game / anti-cheat)")
	pcall(function()
		gui.Parent = guiParent
	end)
end))

-- ===================== notifications =====================
-- Compact glass pills: a tinted dot, a tag and the message on a translucent dark card. Each pill is a CanvasGroup
-- so it fades as one piece (single GroupTransparency tween). Width is measured from the text and the height is
-- fixed (no AutomaticSize), so a toast costs one layout pass. Leaving pills collapse their slot so the stack glides.

local notify
do
	local toastHost = new("Frame", {
		Name = "toasts",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 56),
		Size = UDim2.new(0.8, 0, 1, -70),
		ZIndex = 60,
	}, gui)
	new("UISizeConstraint", { MaxSize = Vector2.new(280, math.huge) }, toastHost)
	new("UIListLayout", {
		Padding = UDim.new(0, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, toastHost)

	local KINDS = {
		[1] = { col = ACCENT, dur = 2.4 },
		[2] = { col = ERR, dur = 3.8 },
		[3] = { col = WARN, dur = 3.2 },
		[4] = { col = INFO, dur = 2.8 },
	}
	local MAX_TOASTS = 4
	local MAX_W = 280
	local PILL_GAP = 6 -- spacing lives inside each holder so collapsing a holder closes the gap too
	local PAD_X, DOT, DOT_GAP, MIN_H = 11, 6, 8, 28
	local TEXT_SIZE = 12
	local BG_ALPHA, BG_ALPHA_HOVER = 0.38, 0.22

	local IN_FADE = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local IN_SLIDE = TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local OUT_FADE = TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local RESIZE = TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local HOVER = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local live, liveByKey = {}, {}
	local toastOrder = 0

	local function esc(s)
		return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
	end

	local function label(t)
		return t.tagText .. (t.count > 1 and (" x" .. t.count) or "")
	end

	local function richText(t)
		return string.format('<font color="#%s"><b>%s</b></font>  %s', t.col:ToHex(), esc(label(t)), esc(t.msg))
	end

	-- returns text width, text height in pixels; falls back to GetTextSize / a character estimate
	local function measure(rich, plain, maxW)
		local ok, b = pcall(function()
			local p = Instance.new("GetTextBoundsParams")
			p.Text = rich
			p.Font = ff(W.Medium)
			p.Size = TEXT_SIZE
			p.Width = maxW
			p.RichText = true
			return TextService:GetTextBoundsAsync(p)
		end)
		if ok and typeof(b) == "Vector2" then
			return math.ceil(b.X), math.ceil(b.Y)
		end
		local ok2, sz = pcall(function()
			return TextService:GetTextSize(plain, TEXT_SIZE, Enum.Font.GothamMedium, Vector2.new(maxW, 10000))
		end)
		if ok2 and typeof(sz) == "Vector2" then
			return math.ceil(sz.X), math.ceil(sz.Y)
		end
		local lines = math.max(1, math.ceil(#plain * 6.5 / maxW))
		return math.min(maxW, math.ceil(#plain * 6.5)), lines * (TEXT_SIZE + 3)
	end

	local function fit(t, animate)
		local maxText = t.maxW - PAD_X * 2 - DOT - DOT_GAP
		local plain = label(t) .. "  " .. t.msg
		local tw, th = measure(richText(t), plain, maxText)
		local lw = math.min(tw + 3, maxText)
		local ph = math.max(MIN_H, th + 12)
		local cardSize = UDim2.new(0, PAD_X * 2 + DOT + DOT_GAP + lw, 0, ph)
		t.holderSize = UDim2.new(1, 0, 0, ph + PILL_GAP)
		t.text.Text = richText(t)
		t.text.Size = UDim2.new(0, lw, 1, 0)
		if animate then
			TweenService:Create(t.card, RESIZE, { Size = cardSize }):Play()
			TweenService:Create(t.holder, RESIZE, { Size = t.holderSize }):Play()
		else
			t.card.Size = cardSize
		end
	end

	local function dismiss(t)
		if not t.alive then
			return
		end
		t.alive = false
		t.gen = t.gen + 1
		liveByKey[t.key] = nil
		for i, v in ipairs(live) do
			if v == t then
				table.remove(live, i)
				break
			end
		end
		TweenService:Create(t.card, OUT_FADE, {
			GroupTransparency = 1,
			Position = UDim2.new(1, 20, 0, 0),
		}):Play()
		-- the slot closes while the pill is mostly faded, so the pills below glide up instead of jumping
		task.delay(0.14, function()
			if t.holder.Parent then
				TweenService:Create(t.holder, RESIZE, { Size = UDim2.new(1, 0, 0, 0) }):Play()
			end
		end)
		task.delay(0.5, function()
			pcall(function()
				t.holder:Destroy()
			end)
		end)
	end

	local function arm(t, secs)
		t.gen = t.gen + 1
		local g = t.gen
		t.deadline = os.clock() + secs
		task.delay(secs, function()
			if t.alive and t.gen == g and not t.hover then
				dismiss(t)
			end
		end)
	end

	notify = function(tag, text, kind)
		tag = tostring(tag)
		text = tostring(text)
		local k = KINDS[kind or 1] or KINDS[1]
		local key = tag .. "|" .. text
		local dur = k.dur + math.min(#text / 60, 2)

		local ex = liveByKey[key]
		if ex and ex.alive then
			ex.count = ex.count + 1
			fit(ex, true)
			if ex.hover then
				ex.remain = dur
			else
				arm(ex, dur)
			end
			return
		end

		local hostW = gui.AbsoluteSize.X > 0 and gui.AbsoluteSize.X * 0.8 or MAX_W
		toastOrder = toastOrder + 1
		local holder = new("Frame", {
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Size = UDim2.new(1, 0, 0, 0),
			LayoutOrder = toastOrder,
		}, toastHost)

		local card = new("CanvasGroup", {
			BackgroundColor3 = BG,
			BackgroundTransparency = BG_ALPHA,
			BorderSizePixel = 0,
			GroupTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 28, 0, 0),
			Size = UDim2.new(0, 60, 0, MIN_H),
		}, holder)
		round(card, 10)

		local dot = new("Frame", {
			BackgroundColor3 = k.col,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, PAD_X, 0.5, 0),
			Size = UDim2.new(0, DOT, 0, DOT),
		}, card)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)

		local textLabel = new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, PAD_X + DOT + DOT_GAP, 0, 0),
			Size = UDim2.new(0, 10, 1, 0),
			FontFace = ff(W.Medium),
			TextSize = TEXT_SIZE,
			TextColor3 = Color3.fromRGB(236, 239, 250),
			TextWrapped = true,
			RichText = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
			Text = "",
		}, card)

		local hit = new("TextButton", {
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 1, 0),
			ZIndex = 5,
		}, card)

		local t = {
			alive = true,
			gen = 0,
			count = 1,
			hover = false,
			key = key,
			col = k.col,
			tagText = tag:upper(),
			msg = text,
			maxW = math.min(hostW, MAX_W),
			holder = holder,
			card = card,
			text = textLabel,
			deadline = 0,
			remain = dur,
		}
		liveByKey[key] = t
		live[#live + 1] = t

		hit.MouseButton1Click:Connect(function()
			dismiss(t)
		end)
		-- hover pauses the timer so a toast can be read; it resumes with the time that was left
		hit.MouseEnter:Connect(function()
			if not t.alive or t.hover then
				return
			end
			t.hover = true
			t.gen = t.gen + 1
			t.remain = math.max(t.deadline - os.clock(), 1.2)
			TweenService:Create(card, HOVER, { BackgroundTransparency = BG_ALPHA_HOVER }):Play()
		end)
		hit.MouseLeave:Connect(function()
			if not t.alive or not t.hover then
				return
			end
			t.hover = false
			TweenService:Create(card, HOVER, { BackgroundTransparency = BG_ALPHA }):Play()
			arm(t, t.remain)
		end)

		fit(t, false)
		TweenService:Create(holder, RESIZE, { Size = t.holderSize }):Play()
		TweenService:Create(card, IN_FADE, { GroupTransparency = 0 }):Play()
		TweenService:Create(card, IN_SLIDE, { Position = UDim2.new(1, 0, 0, 0) }):Play()

		while #live > MAX_TOASTS do
			dismiss(live[1])
		end
		arm(t, dur)
	end
end

-- character helpers
local function hum()
	local c = lp.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function root()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function num(v, default)
	return tonumber(v) or default
end

local function getPlayers(q)
	q = q and q:lower() or "me"
	local all = Players:GetPlayers()
	if q == "me" or q == "self" or q == "" then
		return { lp }
	elseif q == "all" or q == "everyone" then
		return all
	elseif q == "others" then
		local t = {}
		for _, p in ipairs(all) do
			if p ~= lp then
				t[#t + 1] = p
			end
		end
		return t
	elseif q == "random" then
		return { all[math.random(#all)] }
	end
	for _, p in ipairs(all) do
		if p.Name:lower():sub(1, #q) == q or p.DisplayName:lower():sub(1, #q) == q then
			return { p }
		end
	end
	for _, p in ipairs(all) do
		if p.Name:lower():find(q, 1, true) or p.DisplayName:lower():find(q, 1, true) then
			return { p }
		end
	end
	return {}
end

local function flyDir(h, cam)
	local d = ZERO
	if h and cam and h.MoveDirection.Magnitude > 0 then
		local l = cam.CFrame:VectorToObjectSpace(h.MoveDirection)
		d = cam.CFrame.RightVector * l.X + cam.CFrame.LookVector * (-l.Z)
	end
	if not UIS:GetFocusedTextBox() then
		if UIS:IsKeyDown(Enum.KeyCode.E) then
			d = d + Vector3.new(0, 1, 0)
		end
		if UIS:IsKeyDown(Enum.KeyCode.Q) then
			d = d - Vector3.new(0, 1, 0)
		end
	end
	return d
end

-- command registry
local cmds, order = {}, {}

local function add(names, usage, desc, fn)
	local d = { names = names, usage = usage, desc = desc, fn = fn }
	order[#order + 1] = d
	for _, n in ipairs(names) do
		cmds[n:lower()] = d
	end
end

local function run(name, args)
	local d = cmds[name:lower()]
	if not d then
		notify("cmd", "unknown command '" .. name .. "'", 2)
		return false
	end
	task.spawn(function()
		local ok, err = xpcall(function()
			d.fn(args)
		end, function(m)
			return debug.traceback(tostring(m), 2)
		end)
		if not ok then
			notify(d.names[1], tostring(err):match("[^\n]*"), 2)
			warn("[FluxusAdmin] " .. d.names[1] .. " failed: " .. tostring(err))
		end
	end)
	return true
end

local function runLine(line)
	for part in line:gmatch("[^;]+") do
		local words = {}
		for w in part:gmatch("%S+") do
			words[#words + 1] = w
		end
		if #words > 0 then
			local n = table.remove(words, 1)
			run(n, words)
		end
	end
end

local S = {}

-- ===================== squircle buttons (FluxusZ_2 OpenUI) =====================

local CLOSED = UDim2.new(0, 46, 0, 45) -- size the FluxusZ OpenUI script sets at runtime
local PRESSED = UDim2.new(0, 37, 0, 37) -- its MouseButton1Down size
local EXPO = TweenInfo.new(0.5, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)

-- Orb style buttons: no frame and no fill. A small glyph floats on a soft blue glow that breathes slowly. The glow is a
-- stack of translucent circles (no image asset needed) that composite into a radial falloff.
local BUTTON_GLYPH = true -- draw the FluxusZ glyph in the middle
local BUTTON_FACE = false -- true: also draw the blue squircle face (IMG_BUTTON) behind the glyph
local GLYPH_ON = Color3.fromRGB(255, 255, 255) -- glyphs and icons are always pure white; the glow carries the colour

-- Arceus X glow shape, fitted to a screenshot of its button (backdrop 14,14,14): brightness falls almost linearly from
-- the glyph to zero about 80 px out, and the glyph is about 45 px wide, so the glow is roughly 3.5 glyph widths across.
-- The hue is blue by request. The shape is baked once into a white radial-gradient image (alpha only) that every button
-- tints with ImageColor3, so a button costs one image instead of a stack of overlapping translucent frames.
local GLOW_ON = Color3.fromRGB(66, 120, 240)
local GLOW_OFF = Color3.fromRGB(125, 135, 165) -- paused switch: the same halo, faint and desaturated
local GLOW_SCALE = 2.5 -- glow diameter as a multiple of the button size
local GLOW_PEAK = 0.42 -- coverage at the centre when lit
local GLOW_PEAK_OFF = 0.12 -- coverage at the centre when paused
local GLOW_BREATHE = false -- slow pulse (one image, cheap); a still screenshot cannot show whether Arceus X pulses
local GLOW_RINGS = 8 -- fallback only, when EditableImage is unavailable: few rings, because every ring is overdraw
local RING_ON = (1 - GLOW_PEAK) ^ (1 / GLOW_RINGS) -- fallback ring transparency
local ICON_SIZE = 0.76 -- custom icons (fly, freeze ...) as a fraction of the button
local RING_OFF = (1 - GLOW_PEAK_OFF) ^ (1 / GLOW_RINGS)
local GLOW_TI = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local GLOWTEX = { img = nil, tried = false }

-- one shared 64x64 white image whose alpha is the glow falloff; nil when the executor has no EditableImage
local function glowImage()
	if GLOWTEX.tried then
		return GLOWTEX.img
	end
	GLOWTEX.tried = true
	local ok, res = pcall(function()
		local n = 64
		local e
		pcall(function()
			e = game:GetService("AssetService"):CreateEditableImage({ Size = Vector2.new(n, n) })
		end)
		if not e then
			e = Instance.new("EditableImage")
			e.Size = Vector2.new(n, n)
		end
		local buf = buffer.create(n * n * 4)
		local c = (n - 1) / 2
		for y = 0, n - 1 do
			for x = 0, n - 1 do
				local rho = math.sqrt((x - c) ^ 2 + (y - c) ^ 2) / (n / 2)
				local alpha = math.clamp(1 - rho / 0.975, 0, 1) * GLOW_PEAK
				local o = (y * n + x) * 4
				buffer.writeu8(buf, o, 255)
				buffer.writeu8(buf, o + 1, 255)
				buffer.writeu8(buf, o + 2, 255)
				buffer.writeu8(buf, o + 3, math.floor(alpha * 255 + 0.5))
			end
		end
		e:WritePixelsBuffer(Vector2.zero, Vector2.new(n, n), buf)
		return e
	end)
	if ok and res then
		GLOWTEX.img = res
	else
		warn("[FluxusAdmin] glow image unavailable, using ring fallback: " .. tostring(res))
	end
	return GLOWTEX.img
end

local function makeFButton(name, pos)
	local b = new("ImageButton", {
		Name = name,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Image = BUTTON_FACE and IMG_BUTTON or "",
		ImageColor3 = ACCENT,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = CLOSED,
		Position = pos,
		ZIndex = 40,
	}, gui)

	local holder = new("Frame", {
		Name = "Glow",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(GLOW_SCALE, 0, GLOW_SCALE, 0),
		ZIndex = 39,
	}, b)
	local rings = {}
	local tex = glowImage()
	if tex then
		local ok = pcall(function()
			local g = new("ImageLabel", {
				Name = "GlowImg",
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 1, 0),
				ImageColor3 = GLOW_ON,
				ZIndex = 39,
			}, holder)
			rings.img = g
			g.ImageContent = Content.fromObject(tex)
		end)
		if not ok and rings.img then
			rings.img:Destroy()
			rings.img = nil
		end
	end
	if rings.img then
		if GLOW_BREATHE then
			local breathe = new("UIScale", { Scale = 1 }, holder)
			TweenService:Create(
				breathe,
				TweenInfo.new(2.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Scale = 1.08 }
			):Play()
		end
	else
		for i = 1, GLOW_RINGS do
			local s = 0.975 * (1 - (i - 1) / GLOW_RINGS)
			rings[i] = new("Frame", {
				BackgroundColor3 = GLOW_ON,
				BackgroundTransparency = RING_ON,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = UDim2.new(s, 0, s, 0),
				ZIndex = 39,
			}, holder)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, rings[i])
		end
	end

	local logo = new("ImageLabel", {
		ZIndex = 41,
		BorderSizePixel = 0,
		Visible = BUTTON_GLYPH,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Image = IMG_LOGO,
		ImageColor3 = GLYPH_ON,
		Size = UDim2.new(0.7, 0, 0.7, 0),
		BackgroundTransparency = 1,
		Rotation = 45,
		Position = UDim2.new(0.48, 0, 0.54, 0),
	}, b)
	return b, rings, logo
end

-- Custom icons are tinted white, but a tint can only multiply, so artwork that is black stays black. When the executor
-- exposes EditableImage the icon is rewritten to white (alpha kept) once per asset; otherwise it shows as uploaded.
local ICON_FORCE_WHITE = true
local ICON_LIMITS = { maxPixels = 512 * 512, perFrame = 4096 } -- recolor cap; pixels recolored per frame
local whiteCache = {} -- digits of the asset id -> EditableImage, false when unavailable, "pending" while loading

local function whitenIcon(label, icon)
	if not ICON_FORCE_WHITE then
		return
	end
	local id = tostring(icon):match("%d+")
	if not id then
		return
	end
	task.spawn(function()
		if whiteCache[id] == nil then
			whiteCache[id] = "pending"
			local ok, res = pcall(function()
				local img = game:GetService("AssetService"):CreateEditableImageAsync(Content.fromAssetId(tonumber(id)))
				local size = img.Size
				if size.X * size.Y > ICON_LIMITS.maxPixels then
					pcall(function()
						img:Destroy()
					end)
					error("icon is " .. size.X .. "x" .. size.Y .. ", over the recolor limit, shown as uploaded")
				end
				local buf = img:ReadPixelsBuffer(Vector2.zero, size)
				local last = buffer.len(buf) - 4
				local step = ICON_LIMITS.perFrame * 4
				for from = 0, last, step do
					for i = from, math.min(from + step - 4, last), 4 do
						buffer.writeu8(buf, i, 255)
						buffer.writeu8(buf, i + 1, 255)
						buffer.writeu8(buf, i + 2, 255)
					end
					task.wait() -- one slice per frame, so the recolor can never stall the client
				end
				img:WritePixelsBuffer(Vector2.zero, size, buf)
				return img
			end)
			whiteCache[id] = ok and res or false
			if not ok then
				warn("[FluxusAdmin] could not recolor icon " .. id .. " to white: " .. tostring(res))
			end
		end
		local waited = 0
		while whiteCache[id] == "pending" and waited < 8 do
			task.wait(0.1)
			waited = waited + 0.1
		end
		local img = whiteCache[id]
		if img and img ~= "pending" and label.Parent and label:GetAttribute("FluxusIcon") == icon then
			pcall(function()
				label.ImageContent = Content.fromObject(img)
			end)
		end
	end)
end

-- sets a label to a custom icon once; repeated paints keep the already recolored image instead of resetting it
local function applyIcon(label, icon)
	if label:GetAttribute("FluxusIcon") == icon then
		return
	end
	label:SetAttribute("FluxusIcon", icon)
	label.Image = icon
	whitenIcon(label, icon)
end

local function clearIcon(label)
	if label:GetAttribute("FluxusIcon") ~= nil then
		label:SetAttribute("FluxusIcon", nil)
	end
end

-- shared ON/OFF look for the switch buttons: glowing blue when on, a faint grey halo when off
local function paintGlow(btn, rings, on)
	local col = on and GLOW_ON or GLOW_OFF
	local alpha = on and RING_ON or RING_OFF
	if btn.Image ~= "" then
		TweenService:Create(btn, GLOW_TI, { ImageColor3 = col }):Play()
	end
	if rings.img then
		local fade = on and 0 or (1 - GLOW_PEAK_OFF / GLOW_PEAK)
		TweenService:Create(rings.img, GLOW_TI, { ImageColor3 = col, ImageTransparency = fade }):Play()
	end
	for _, f in ipairs(rings) do
		TweenService:Create(f, GLOW_TI, { BackgroundColor3 = col, BackgroundTransparency = alpha }):Play()
	end
	return col
end

-- press shrink, drag (mouse + touch), click if it did not move. The move listener only lives while dragging.
local function makeDraggable(btn, onClick)
	local finishCurrent -- ends the press that is in progress, or nil when idle
	local pressedAt = 0

	track(btn.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then
			return
		end
		if finishCurrent then
			-- a press whose release was never delivered (focus change, respawn, hidden gui) must not lock the
			-- button: after a short grace period a new press force-closes the old one
			if os.clock() - pressedAt < 1.5 then
				return
			end
			finishCurrent(false)
		end
		pressedAt = os.clock()
		local moved = false
		local startInput = input.Position
		local startCenter = btn.AbsolutePosition + btn.AbsoluteSize * btn.AnchorPoint
		TweenService:Create(btn, EXPO, { Size = PRESSED }):Play()

		local moveConn, endConn, changedConn
		local done = false
		local function finish(allowClick)
			if done then
				return
			end
			done = true
			finishCurrent = nil
			if moveConn then
				moveConn:Disconnect()
			end
			if endConn then
				endConn:Disconnect()
			end
			if changedConn then
				changedConn:Disconnect()
			end
			TweenService:Create(btn, EXPO, { Size = CLOSED }):Play()
			if allowClick and not moved and onClick then
				task.spawn(function()
					local ok, err = pcall(onClick)
					if not ok then
						warn("[FluxusAdmin] button error: " .. tostring(err))
					end
				end)
			end
		end
		finishCurrent = finish

		moveConn = UIS.InputChanged:Connect(function(i)
			local ut = i.UserInputType
			if ut ~= Enum.UserInputType.MouseMovement and not (ut == Enum.UserInputType.Touch and i == input) then
				return
			end
			local d = i.Position - startInput
			if not moved and Vector2.new(d.X, d.Y).Magnitude > 5 then
				moved = true
			end
			if moved then
				local sz = gui.AbsoluteSize
				local cx = math.clamp(startCenter.X + d.X, 23, math.max(23, sz.X - 23))
				local cy = math.clamp(startCenter.Y + d.Y, 23, math.max(23, sz.Y - 23))
				btn.Position = UDim2.fromOffset(cx, cy)
			end
		end)

		-- the release can arrive through either signal; whichever comes first ends the press
		changedConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				finish(true)
			end
		end)
		endConn = UIS.InputEnded:Connect(function(i)
			if i == input then
				finish(true)
			end
		end)
	end))
end

-- ===================== flight (fly / cframefly + switch button) =====================

local FL = { mode = nil, on = false, speed = 1, label = "", cost = 0, frames = 0 } -- cost / frames: flydiag timing
-- fly: the logic of the SWAG fly gui. BodyVelocity + BodyGyro, driven on RenderStepped.
-- accelMove / accelStop: how fast the velocity follows the keys while moving / stopping (per second).
-- pitch / roll: degrees the body leans into forward / sideways speed. aimLerp: how fast the gyro follows that pose.
local FLY_TUNE = {
	accelMove = 14,
	accelStop = 10,
	pitch = 22,
	roll = 16,
	aimLerp = 15,
	force = 9e9,
	gyroP = 15000,
	gyroD = 600,
}

-- fly input: W/S/A/D (or arrows) move on the flat camera plane, Space or E go up, Shift / Ctrl / Q go down.
-- Touch-only devices have no such keys, so there the camera-relative direction is used (look up and push to climb).
-- Returns the move direction (unnormalized) plus the flat look and right vectors the gyro leans along.
local function flyInput(h, cam, r)
	local look, right = cam.CFrame.LookVector, cam.CFrame.RightVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	flatLook = flatLook.Magnitude > 0.001 and flatLook.Unit or r.CFrame.LookVector
	local flatRight = Vector3.new(right.X, 0, right.Z)
	flatRight = flatRight.Magnitude > 0.001 and flatRight.Unit or r.CFrame.RightVector
	if UIS.TouchEnabled and not UIS.KeyboardEnabled then
		return flyDir(h, cam), flatLook, flatRight
	end
	local fwd, side, vert = 0, 0, 0
	if not UIS:GetFocusedTextBox() then
		if UIS:IsKeyDown(Enum.KeyCode.W) or UIS:IsKeyDown(Enum.KeyCode.Up) then
			fwd = fwd + 1
		end
		if UIS:IsKeyDown(Enum.KeyCode.S) or UIS:IsKeyDown(Enum.KeyCode.Down) then
			fwd = fwd - 1
		end
		if UIS:IsKeyDown(Enum.KeyCode.D) or UIS:IsKeyDown(Enum.KeyCode.Right) then
			side = side + 1
		end
		if UIS:IsKeyDown(Enum.KeyCode.A) or UIS:IsKeyDown(Enum.KeyCode.Left) then
			side = side - 1
		end
		if UIS:IsKeyDown(Enum.KeyCode.Space) or UIS:IsKeyDown(Enum.KeyCode.E) then
			vert = vert + 1
		end
		if
			UIS:IsKeyDown(Enum.KeyCode.LeftShift)
			or UIS:IsKeyDown(Enum.KeyCode.LeftControl)
			or UIS:IsKeyDown(Enum.KeyCode.Q)
		then
			vert = vert - 1
		end
	end
	return flatLook * fwd + flatRight * side + Vector3.new(0, vert, 0), flatLook, flatRight
end
local flyObjs
local switchBtn, switchStrokes, switchLogo, switchLabel
local controlModule

local function physStop()
	unbind("fly")
	unbind("cframefly")
	unbind("bypassfly")
	if flyObjs then
		for _, o in ipairs(flyObjs) do
			pcall(function()
				o:Destroy()
			end)
		end
		flyObjs = nil
		local h = hum()
		if h then
			pcall(function()
				h.PlatformStand = false
				h:ChangeState(Enum.HumanoidStateType.Running)
			end)
		end
	end
end

-- move vector: WASD on PC, ControlModule on touch devices
local function prepControl()
	if controlModule ~= nil then
		return
	end
	controlModule = false
	if UIS.TouchEnabled and not UIS.KeyboardEnabled then
		local ok, m = pcall(function()
			local ps = lp:WaitForChild("PlayerScripts", 5)
			local pm = ps:WaitForChild("PlayerModule", 5)
			return require(pm:WaitForChild("ControlModule", 5))
		end)
		if ok and m then
			controlModule = m
		end
	end
end

local function getMoveVector(speed)
	if controlModule then
		return controlModule:GetMoveVector() * speed
	end
	if UIS:GetFocusedTextBox() then
		return ZERO
	end
	local d = ZERO
	if UIS:IsKeyDown(Enum.KeyCode.W) then
		d = d + Vector3.new(0, 0, -1)
	end
	if UIS:IsKeyDown(Enum.KeyCode.A) then
		d = d + Vector3.new(-1, 0, 0)
	end
	if UIS:IsKeyDown(Enum.KeyCode.S) then
		d = d + Vector3.new(0, 0, 1)
	end
	if UIS:IsKeyDown(Enum.KeyCode.D) then
		d = d + Vector3.new(1, 0, 0)
	end
	return d * speed
end

-- flight guards: FLY_GUARD.limit is studs from the origin, maxFly is studs per second, maxStep is studs per frame
local FLY_GUARD = { limit = 1e5, maxFly = 1000, maxStep = 50 }
local paintSwitch -- assigned below, next to the switch button

local function sane(v)
	return v.Magnitude < FLY_GUARD.limit -- false for NaN and inf as well
end

local function saneCf(c)
	return sane(c.Position) and c.LookVector.Magnitude < 2 and c.UpVector.Magnitude < 2
end

local function flySpeed(raw, default, max)
	local n = tonumber(raw)
	if not n or n ~= n or n == math.huge or n == -math.huge then
		n = default
	end
	return math.clamp(n, -max, max)
end

local function faultFly(why)
	FL.on = false
	physStop()
	paintSwitch()
	warn("[FluxusAdmin] flight stopped: " .. tostring(why))
	notify(FL.label:lower(), "stopped: " .. tostring(why):match("[^\n]*"), 2)
end

-- every per-frame flight step runs inside pcall; an error switches the flight off instead of repeating every frame
local function guarded(step)
	return function(...)
		local t0 = os.clock()
		local ok, err = pcall(step, ...)
		FL.cost, FL.frames = FL.cost + (os.clock() - t0), FL.frames + 1
		if not ok then
			faultFly(err)
		end
	end
end

local function physStart()
	local r, h = root(), hum()
	if not r or not h then
		return false
	end
	physStop()
	FL.cost, FL.frames = 0, 0
	if FL.mode == "fly" then
		local f = FLY_TUNE.force
		local bv = new("BodyVelocity", { MaxForce = Vector3.new(f, f, f), Velocity = ZERO }, r)
		local bg = new("BodyGyro", {
			MaxTorque = Vector3.new(9e9, 9e9, 9e9),
			P = FLY_TUNE.gyroP,
			D = FLY_TUNE.gyroD,
			CFrame = r.CFrame,
		}, r)
		flyObjs = { bv, bg }
		h.PlatformStand = true
		h:ChangeState(Enum.HumanoidStateType.Physics)
		local cur = ZERO -- the velocity actually applied; it eases toward what the keys ask for
		bind("fly", RunService.RenderStepped, guarded(function(dt)
			if not (bv.Parent and r.Parent and h.Parent) then
				physStop()
				return
			end
			local cam = workspace.CurrentCamera
			if not cam then
				return
			end
			local dir, flatLook, flatRight = flyInput(h, cam, r)
			local top = math.max(math.abs(FL.speed), 1)
			local target = dir.Magnitude > 0.01 and dir.Unit * FL.speed or ZERO
			local accel = target ~= ZERO and FLY_TUNE.accelMove or FLY_TUNE.accelStop
			cur = cur:Lerp(target, math.clamp(dt * accel, 0, 1))
			if target == ZERO and cur.Magnitude < 0.05 then
				cur = ZERO
			end
			if not sane(cur) then
				error("velocity became invalid")
			end
			bv.Velocity = cur
			local pos = r.Position
			local fwdRatio = math.clamp(cur:Dot(flatLook) / top, -1, 1)
			local sideRatio = math.clamp(cur:Dot(flatRight) / top, -1, 1)
			local pose = CFrame.lookAt(pos, pos + flatLook)
				* CFrame.Angles(-math.rad(FLY_TUNE.pitch) * fwdRatio, 0, -math.rad(FLY_TUNE.roll) * sideRatio)
			bg.CFrame = bg.CFrame:Lerp(pose, math.clamp(dt * FLY_TUNE.aimLerp, 0, 1))
		end))
	else
		-- cframefly / bypassfly. The pose lives in Lua and the root moves by ONE CFrame write per frame: no anchored
		-- part, no BodyMovers, no PivotTo over every part of the character, no per-frame state change. Speed is time
		-- based (FL.speed = studs per frame at 60 fps), so a slow frame no longer slows the flight down.
		local pos, lastRoot = r.Position, r
		bind(FL.mode == "bypass" and "bypassfly" or "cframefly", RunService.Heartbeat, guarded(function(dt)
			local hh, rr, cam = hum(), root(), workspace.CurrentCamera
			if not (hh and rr and cam) then
				return
			end
			if rr ~= lastRoot then
				lastRoot = rr -- respawned: continue from the new body instead of snapping back to the old position
				pos = rr.Position
			end
			local camCf = cam.CFrame
			local move = getMoveVector(FL.speed)
			local mag, cap = move.Magnitude, math.abs(FL.speed)
			if mag > cap and mag > 0 then
				move = move * (cap / mag) -- diagonals are no faster than straight lines
			end
			if mag > 0 then
				local nextPos = pos + camCf:VectorToWorldSpace(move) * (math.min(dt or 0.016, 0.1) * 60)
				if not sane(nextPos) then
					error("flight position left the world or became NaN")
				end
				pos = nextPos
			end
			local look = camCf.LookVector
			local cf = math.abs(look.Y) < 0.999 and CFrame.lookAt(pos, pos + look) or CFrame.new(pos) * camCf.Rotation
			if not saneCf(cf) then
				error("flight orientation became invalid")
			end
			rr.CFrame = cf
			rr.AssemblyLinearVelocity = ZERO
			rr.AssemblyAngularVelocity = ZERO
			if hh:GetState() ~= Enum.HumanoidStateType.Running then
				hh:ChangeState(Enum.HumanoidStateType.Running)
			end
		end))
	end
	return true
end

function paintSwitch()
	if not switchBtn then
		return
	end
	local on = FL.on
	local col = paintGlow(switchBtn, switchStrokes, on)
	local icon = iconId(FL.mode == "fly" and FLY_ICON or CFLY_ICON)
	if icon then
		-- a custom icon keeps its own colors and always shows; the logo fallback only shows when BUTTON_GLYPH is on
		switchLogo.Visible = true
		applyIcon(switchLogo, icon)
		switchLogo.ImageColor3 = Color3.fromRGB(255, 255, 255)
		switchLogo.Rotation = 0
		switchLogo.Size = UDim2.new(ICON_SIZE, 0, ICON_SIZE, 0)
		switchLogo.Position = UDim2.new(0.5, 0, 0.5, 0)
	else
		switchLogo.Visible = BUTTON_GLYPH
		clearIcon(switchLogo)
		switchLogo.Image = IMG_LOGO
		TweenService:Create(switchLogo, GLOW_TI, { ImageColor3 = GLYPH_ON }):Play()
		switchLogo.Rotation = 45
		switchLogo.Size = UDim2.new(0.64243, 0, 0.64243, 0)
		switchLogo.Position = UDim2.new(0.48, 0, 0.54, 0)
	end
	TweenService:Create(switchLogo, GLOW_TI, { ImageTransparency = on and 0 or 0.6 }):Play()
	switchLabel.Text = FL.label .. (on and "  ON" or "  OFF")
	switchLabel.TextColor3 = on and ACCENT or DIM
end

local function hideSwitch()
	if switchBtn then
		pcall(function()
			switchBtn:Destroy()
		end)
		switchBtn, switchStrokes, switchLogo, switchLabel = nil, nil, nil, nil
	end
end

local function onSwitchClick()
	if not FL.mode then
		return
	end
	if FL.on then
		FL.on = false
		physStop()
	else
		if physStart() then
			FL.on = true
		else
			notify(FL.label:lower(), "no character", 2)
		end
	end
	paintSwitch()
end

local function showSwitch()
	if not switchBtn then
		switchBtn, switchStrokes, switchLogo = makeFButton("FlySwitch", UDim2.new(1, -44, 0.45, 0))
		switchLabel = new("TextLabel", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, 10),
			Size = UDim2.new(0, 90, 0, 12),
			FontFace = ff(W.ExtraBold),
			TextSize = 10,
			TextColor3 = ACCENT,
			TextStrokeTransparency = 0.55,
			ZIndex = 41,
			Text = "",
		}, switchBtn)
		makeDraggable(switchBtn, onSwitchClick)
	end
	paintSwitch()
end

local function flyKill()
	physStop()
	FL.mode = nil
	FL.on = false
	hideSwitch()
end

track(lp.CharacterAdded:Connect(function(c)
	if FL.mode == "fly" and FL.on then
		task.spawn(function()
			c:WaitForChild("HumanoidRootPart", 10)
			c:WaitForChild("Humanoid", 10)
			task.wait(0.1)
			if FL.mode == "fly" and FL.on and lp.Character == c then
				physStart()
			end
		end)
	end
end))

-- ===================== movement =====================

add({ "fly" }, "[speed]", "fly with E up and Q down, plus an on/off switch button", function(a)
	local speed = flySpeed(a[1], 50, FLY_GUARD.maxFly)
	if not root() or not hum() then
		return notify("fly", "no character", 2)
	end
	FL.mode, FL.speed, FL.on, FL.label = "fly", speed, true, "FLY"
	if not physStart() then
		flyKill()
		return notify("fly", "no character", 2)
	end
	showSwitch()
	notify("fly", "enabled at speed " .. speed .. ". Tap the switch button to pause or resume.", 1)
end)

add({ "cframefly", "cfly" }, "[speed]", "fly in the direction you look, plus an on/off switch button", function(a)
	local speed = flySpeed(a[1], 1, FLY_GUARD.maxStep)
	if not root() or not hum() then
		return notify("cframefly", "no character", 2)
	end
	prepControl()
	FL.mode, FL.speed, FL.on, FL.label = "cfly", speed, true, "CFLY"
	if not physStart() then
		flyKill()
		return notify("cframefly", "no character", 2)
	end
	showSwitch()
	notify("cframefly", "enabled at speed " .. speed .. ". Tap the switch button to pause or resume.", 1)
end)

add({ "bypassfly", "bfly" }, "[speed]", "fly in the direction you look without spawning extra objects, plus an on/off switch button", function(a)
	local speed = flySpeed(a[1], 1, FLY_GUARD.maxStep)
	if not root() or not hum() then
		return notify("bypassfly", "no character", 2)
	end
	prepControl()
	FL.mode, FL.speed, FL.on, FL.label = "bypass", speed, true, "BYPASS"
	if not physStart() then
		flyKill()
		return notify("bypassfly", "no character", 2)
	end
	showSwitch()
	notify("bypassfly", "enabled at speed " .. speed .. ". Tap the switch button to pause or resume.", 1)
end)

add({ "unfly", "uncframefly", "uncfly", "unbypassfly", "unbfly" }, "", "stop flying and remove the switch button", function()
	if not FL.mode then
		return notify("fly", "not flying", 2)
	end
	flyKill()
	notify("fly", "disabled", 1)
end)

add({ "flydiag" }, "", "measure fps, physics fps, ping and the cost of the fly step", function()
	local Stats = svc("Stats")
	local t0, n = os.clock(), 30
	for _ = 1, n do
		RunService.RenderStepped:Wait()
	end
	local fps = n / math.max(os.clock() - t0, 1e-3)
	local physics, ping = "?", "?"
	pcall(function()
		physics = string.format("%.0f", workspace:GetRealPhysicsFPS())
	end)
	pcall(function()
		ping = Stats.Network.ServerStatsItem["Data Ping"]:GetValueString()
	end)
	local step = FL.frames > 0 and string.format("%.3f ms", FL.cost / FL.frames * 1000) or "not flying"
	notify("flydiag", string.format("fps %.0f | physics %s | ping %s | fly step %s", fps, physics, ping, step), 4)
end)

add({ "loopwalkspeed", "loopws" }, "[speed]", "keep your walkspeed locked to a value", function(a)
	local speed = num(a[1], 32)
	local h = hum()
	if S.lwsOld == nil and h then
		S.lwsOld = h.WalkSpeed
	end
	unbind("loopws_pc")
	-- Stepped runs right before physics, so the value is ours when it is read. Games that rewrite WalkSpeed
	-- every frame from their own script are also caught the moment they write it (property signal below).
	local watched
	bind("loopws", RunService.Stepped, function()
		local hh = hum()
		if not hh then
			return
		end
		if hh.WalkSpeed ~= speed then
			hh.WalkSpeed = speed
		end
		if hh ~= watched then
			watched = hh
			unbind("loopws_pc")
			named["loopws_pc"] = hh:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
				if hh.WalkSpeed ~= speed then
					hh.WalkSpeed = speed
				end
			end)
		end
	end)
	notify("loopws", "looping walkspeed " .. speed, 1)
end)

add({ "unloopwalkspeed", "unloopws" }, "", "stop looping walkspeed", function()
	if not named["loopws"] then
		return notify("loopws", "not enabled", 2)
	end
	unbind("loopws")
	unbind("loopws_pc")
	local h = hum()
	if h then
		h.WalkSpeed = S.lwsOld or 16
	end
	S.lwsOld = nil
	notify("loopws", "disabled", 1)
end)

-- Backups for games that fight WalkSpeed. The number is the speed you want in studs per second: the script only
-- adds what the current WalkSpeed is missing, so a game that holds you at 16 gives you roughly `speed` in total
-- and a game that lets WalkSpeed through does not stack on top.
local function movingHumanoid()
	local hh, rr = hum(), root()
	if not hh or not rr or hh.Health <= 0 or hh.SeatPart then
		return nil
	end
	if hh.MoveDirection.Magnitude < 0.01 then
		return nil
	end
	return hh, rr
end

add({ "cframespeed", "cfs" }, "[speed]", "run faster by shifting your position a little each frame", function(a)
	local target = math.clamp(num(a[1], 50), 0, 1000)
	bind("cframespeed", RunService.Heartbeat, function(dt)
		local hh, rr = movingHumanoid()
		if not hh then
			return
		end
		local extra = target - hh.WalkSpeed
		if extra > 0 then
			rr.CFrame = rr.CFrame + hh.MoveDirection * extra * dt
		end
	end)
	notify("cframespeed", "target speed " .. target, 1)
end)

add({ "uncframespeed", "uncfs" }, "", "stop cframespeed", function()
	if not named["cframespeed"] then
		return notify("cframespeed", "not enabled", 2)
	end
	unbind("cframespeed")
	notify("cframespeed", "disabled", 1)
end)

-- bypassspeed: no WalkSpeed writes, no instances, no teleports. It only nudges the horizontal part of the root's
-- velocity right before physics, so the character still moves through normal collisions and the server sees a
-- smooth path. Vertical velocity (jumps, falls) is never touched.
add({ "bypassspeed", "bspeed", "bs" }, "[speed]", "run faster without changing your WalkSpeed", function(a)
	local target = math.clamp(num(a[1], 50), 0, 500)
	bind("bypassspeed", RunService.Stepped, function()
		local hh, rr = movingHumanoid()
		if not hh then
			return
		end
		local md = hh.MoveDirection
		local flat = Vector3.new(md.X, 0, md.Z)
		if flat.Magnitude < 0.01 then
			return
		end
		local v = rr.AssemblyLinearVelocity
		local cur = Vector3.new(v.X, 0, v.Z).Magnitude
		if cur >= target then
			return
		end
		local nxt = cur + (target - cur) * 0.5 -- ramps in over a few frames instead of snapping
		local dir = flat.Unit
		rr.AssemblyLinearVelocity = Vector3.new(dir.X * nxt, v.Y, dir.Z * nxt)
	end)
	notify("bypassspeed", "target speed " .. target, 1)
end)

add({ "unbypassspeed", "unbs", "unbspeed" }, "", "stop bypassspeed", function()
	if not named["bypassspeed"] then
		return notify("bypassspeed", "not enabled", 2)
	end
	unbind("bypassspeed")
	notify("bypassspeed", "disabled", 1)
end)

add({ "tpwalk", "tpw" }, "[speed]", "run faster by moving your whole character a little each frame", function(a)
	local target = math.clamp(num(a[1], 50), 0, 1000)
	bind("tpwalk", RunService.RenderStepped, function(dt)
		local hh = movingHumanoid()
		local ch = lp.Character
		if not hh or not ch then
			return
		end
		local extra = target - hh.WalkSpeed
		if extra > 0 then
			ch:TranslateBy(hh.MoveDirection * extra * dt)
		end
	end)
	notify("tpwalk", "target speed " .. target, 1)
end)

add({ "untpwalk", "untpw" }, "", "stop tpwalk", function()
	if not named["tpwalk"] then
		return notify("tpwalk", "not enabled", 2)
	end
	unbind("tpwalk")
	notify("tpwalk", "disabled", 1)
end)

add({ "loopjumppower", "loopjp" }, "[power]", "keep your jump power locked to a value", function(a)
	local power = num(a[1], 100)
	local h = hum()
	if S.ljpOld == nil and h then
		S.ljpOld = h.JumpPower
	end
	bind("loopjp", RunService.Heartbeat, function()
		local hh = hum()
		if hh then
			hh.UseJumpPower = true
			hh.JumpPower = power
		end
	end)
	notify("loopjp", "looping jump power " .. power, 1)
end)

add({ "unloopjumppower", "unloopjp" }, "", "stop looping jump power", function()
	if not named["loopjp"] then
		return notify("loopjp", "not enabled", 2)
	end
	unbind("loopjp")
	local h = hum()
	if h then
		h.JumpPower = S.ljpOld or 50
	end
	S.ljpOld = nil
	notify("loopjp", "disabled", 1)
end)

add({ "walkspeed", "ws", "speed" }, "[speed]", "set walkspeed once (no arg resets to 16)", function(a)
	local h = hum()
	if not h then
		return notify("ws", "no humanoid", 2)
	end
	local v = num(a[1], 16)
	h.WalkSpeed = v
	notify("ws", "walkspeed " .. v, 1)
end)

add({ "jumppower", "jp" }, "[power]", "set jump power once (no arg resets to 50)", function(a)
	local h = hum()
	if not h then
		return notify("jp", "no humanoid", 2)
	end
	local v = num(a[1], 50)
	h.UseJumpPower = true
	h.JumpPower = v
	notify("jp", "jump power " .. v, 1)
end)

-- noclip keeps a cached part list instead of calling GetDescendants every frame
local noclipOrig = {}
local ncChar, ncParts, ncConn = nil, {}, nil

local function ncTrack(p)
	if p:IsA("BasePart") then
		ncParts[#ncParts + 1] = p
		if noclipOrig[p] == nil then
			noclipOrig[p] = p.CanCollide
		end
	end
end

local function ncAttach(c)
	if ncConn then
		ncConn:Disconnect()
		ncConn = nil
	end
	ncChar = c
	ncParts = {}
	if not c then
		return
	end
	for _, p in ipairs(c:GetDescendants()) do
		ncTrack(p)
	end
	ncConn = c.DescendantAdded:Connect(ncTrack)
end

local function stopNoclip()
	unbind("noclip")
	if ncConn then
		ncConn:Disconnect()
		ncConn = nil
	end
	ncChar = nil
	ncParts = {}
	for part, v in pairs(noclipOrig) do
		if part.Parent then
			pcall(function()
				part.CanCollide = v
			end)
		end
	end
	noclipOrig = {}
end

add({ "noclip", "nc" }, "", "walk through walls", function()
	if named["noclip"] then
		return notify("noclip", "already enabled", 2)
	end
	bind("noclip", RunService.Stepped, function()
		local c = lp.Character
		if c ~= ncChar then
			ncAttach(c)
		end
		for i = 1, #ncParts do
			local p = ncParts[i]
			if p.CanCollide then
				p.CanCollide = false
			end
		end
	end)
	notify("noclip", "enabled", 1)
end)

add({ "unnoclip", "clip" }, "", "disable noclip", function()
	if not named["noclip"] then
		return notify("noclip", "not enabled", 2)
	end
	stopNoclip()
	notify("noclip", "disabled", 1)
end)

add({ "infjump", "infinitejump" }, "", "jump in mid-air", function()
	if named["infjump"] then
		return notify("infjump", "already enabled", 2)
	end
	bind("infjump", UIS.JumpRequest, function()
		local h = hum()
		if h then
			h:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end)
	notify("infjump", "enabled", 1)
end)

add({ "uninfjump" }, "", "disable infinite jump", function()
	if not named["infjump"] then
		return notify("infjump", "not enabled", 2)
	end
	unbind("infjump")
	notify("infjump", "disabled", 1)
end)

add({ "goto", "to" }, "<player>", "teleport next to a player", function(a)
	local t = getPlayers(a[1])[1]
	if not t or t == lp then
		return notify("goto", "player not found", 2)
	end
	local tr = t.Character and t.Character:FindFirstChild("HumanoidRootPart")
	if not tr or not lp.Character then
		return notify("goto", "missing character or root part", 2)
	end
	lp.Character:PivotTo(tr.CFrame * CFrame.new(0, 3, 4))
	notify("goto", "teleported to " .. t.Name, 1)
end)

add({ "tpcoords", "tpc" }, "<x> <y> <z>", "teleport to coordinates", function(a)
	local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
	if not (x and y and z) then
		return notify("tpcoords", "usage: tpcoords x y z", 3)
	end
	if not lp.Character then
		return notify("tpcoords", "no character", 2)
	end
	lp.Character:PivotTo(CFrame.new(x, y, z))
	notify("tpcoords", string.format("teleported to %.1f, %.1f, %.1f", x, y, z), 1)
end)

add({ "clicktp", "ctp" }, "", "hold LeftAlt and click to teleport", function()
	if named["clicktp"] then
		return notify("clicktp", "already enabled", 2)
	end
	bind("clicktp", UIS.InputBegan, function(i, gp)
		if gp then
			return
		end
		if i.UserInputType == Enum.UserInputType.MouseButton1 and UIS:IsKeyDown(Enum.KeyCode.LeftAlt) then
			local m = lp:GetMouse()
			if m.Hit and lp.Character then
				lp.Character:PivotTo(CFrame.new(m.Hit.Position + Vector3.new(0, 4, 0)))
			end
		end
	end)
	notify("clicktp", "enabled (LeftAlt + click)", 1)
end)

add({ "unclicktp", "unctp" }, "", "disable click teleport", function()
	if not named["clicktp"] then
		return notify("clicktp", "not enabled", 2)
	end
	unbind("clicktp")
	notify("clicktp", "disabled", 1)
end)

-- ===================== world / camera =====================

add({ "gravity", "grav" }, "[value]", "set workspace gravity (no arg resets to 196.2)", function(a)
	local v = num(a[1], 196.2)
	workspace.Gravity = v
	notify("gravity", "gravity " .. v, 1)
end)

add({ "fov" }, "[value]", "set camera field of view (no arg resets to 70)", function(a)
	local v = num(a[1], 70)
	workspace.CurrentCamera.FieldOfView = v
	notify("fov", "fov " .. v, 1)
end)

local fbSaved
add({ "fullbright", "fb" }, "", "remove darkness", function()
	if fbSaved then
		return notify("fullbright", "already enabled", 2)
	end
	fbSaved = {
		Ambient = Lighting.Ambient,
		OutdoorAmbient = Lighting.OutdoorAmbient,
		Brightness = Lighting.Brightness,
		ClockTime = Lighting.ClockTime,
		FogEnd = Lighting.FogEnd,
		GlobalShadows = Lighting.GlobalShadows,
	}
	Lighting.Ambient = Color3.new(1, 1, 1)
	Lighting.OutdoorAmbient = Color3.new(1, 1, 1)
	Lighting.Brightness = 2
	Lighting.ClockTime = 14
	Lighting.FogEnd = 100000
	Lighting.GlobalShadows = false
	notify("fullbright", "enabled", 1)
end)

add({ "unfullbright", "unfb" }, "", "restore lighting", function()
	if not fbSaved then
		return notify("fullbright", "not enabled", 2)
	end
	for k, v in pairs(fbSaved) do
		Lighting[k] = v
	end
	fbSaved = nil
	notify("fullbright", "disabled", 1)
end)

add({ "view", "spectate" }, "<player>", "spectate a player", function(a)
	local t = getPlayers(a[1])[1]
	if not t or t == lp then
		return notify("view", "player not found", 2)
	end
	local th = t.Character and t.Character:FindFirstChildOfClass("Humanoid")
	if not th then
		return notify("view", "target has no humanoid", 2)
	end
	workspace.CurrentCamera.CameraSubject = th
	S.viewing = t
	notify("view", "spectating " .. t.Name, 1)
end)

add({ "unview", "unspectate" }, "", "stop spectating", function()
	local h = hum()
	if h then
		workspace.CurrentCamera.CameraSubject = h
	end
	S.viewing = nil
	notify("view", "camera restored", 1)
end)

-- ===================== character =====================

-- freeze: anchors the character and spawns a draggable squircle switch (same build as the fly switch)
local FZ = { shown = false, on = false }
local frzBtn, frzStrokes, frzLogo, frzLabel

local function setAnchored(v)
	local r = root()
	if r then
		pcall(function()
			r.Anchored = v
		end)
	end
	return r ~= nil
end

local function paintFreeze()
	if not frzBtn then
		return
	end
	local on = FZ.on
	local col = paintGlow(frzBtn, frzStrokes, on)
	local icon = iconId(FREEZE_ICON)
	if icon then
		frzLogo.Visible = true
		applyIcon(frzLogo, icon)
		frzLogo.ImageColor3 = Color3.fromRGB(255, 255, 255)
		frzLogo.Rotation = 0
		frzLogo.Size = UDim2.new(ICON_SIZE, 0, ICON_SIZE, 0)
		frzLogo.Position = UDim2.new(0.5, 0, 0.5, 0)
		TweenService:Create(frzLogo, GLOW_TI, { ImageTransparency = on and 0 or 0.6 }):Play()
	else
		frzLogo.Visible = false
	end
	frzLabel.Text = "FREEZE" .. (on and "  ON" or "  OFF")
	frzLabel.TextColor3 = col
end

local function hideFreeze()
	if frzBtn then
		pcall(function()
			frzBtn:Destroy()
		end)
		frzBtn, frzStrokes, frzLogo, frzLabel = nil, nil, nil, nil
	end
end

local function onFreezeClick()
	if not FZ.shown then
		return
	end
	if FZ.on then
		FZ.on = false
		setAnchored(false)
	elseif setAnchored(true) then
		FZ.on = true
	else
		notify("freeze", "no character", 2)
	end
	paintFreeze()
end

local function showFreeze()
	if not frzBtn then
		frzBtn, frzStrokes, frzLogo = makeFButton("FreezeSwitch", UDim2.new(1, -44, 0.62, 0))
		frzLabel = new("TextLabel", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, 10),
			Size = UDim2.new(0, 90, 0, 12),
			FontFace = ff(W.ExtraBold),
			TextSize = 10,
			TextColor3 = ACCENT,
			TextStrokeTransparency = 0.55,
			ZIndex = 41,
			Text = "",
		}, frzBtn)
		makeDraggable(frzBtn, onFreezeClick)
	end
	paintFreeze()
end

local function freezeKill()
	if FZ.shown then
		setAnchored(false)
	end
	FZ.shown, FZ.on = false, false
	hideFreeze()
end

track(lp.CharacterAdded:Connect(function(c)
	if FZ.shown and FZ.on then
		task.spawn(function()
			c:WaitForChild("HumanoidRootPart", 10)
			task.wait(0.1)
			if FZ.shown and FZ.on and lp.Character == c then
				setAnchored(true)
			end
		end)
	end
end))

add({ "freeze" }, "", "freeze in place, plus an on/off switch button", function()
	if not root() then
		return notify("freeze", "no character", 2)
	end
	setAnchored(true)
	FZ.shown, FZ.on = true, true
	showFreeze()
	notify("freeze", "frozen. Tap the switch button to pause or resume.", 1)
end)

add({ "unfreeze", "thaw" }, "", "unfreeze and remove the switch button", function()
	setAnchored(false)
	freezeKill()
	notify("freeze", "unfrozen", 1)
end)

-- ===================== invisible (depth trick + control panel) =====================
-- Every Heartbeat the root part is moved `depth` studs straight down so the server replicates that position,
-- then put back on the next RenderStepped so you still see and control yourself normally.

local INV = { on = false, depth = 12, busy = false, parts = {} }
local invRefresh = function() end -- repainted by the panel below
local invOpenUI, invCloseUI, invToggleUI

local function invGhost(on)
	if on then
		INV.parts = {}
		local c = lp.Character
		if c then
			for _, p in ipairs(c:GetDescendants()) do
				if p:IsA("BasePart") and p.Transparency == 0 then
					INV.parts[p] = p.Transparency
					p.Transparency = 0.5
				end
			end
		end
	else
		for p, orig in pairs(INV.parts) do
			if p.Parent then
				pcall(function()
					p.Transparency = orig
				end)
			end
		end
		INV.parts = {}
	end
end

local function invStop()
	unbind("invisible")
	unbind("invisible_died")
	if INV.on then
		INV.on = false
		invGhost(false)
	end
end

local function invStart()
	local h0 = hum()
	if not root() or not h0 then
		return false
	end
	invStop()
	INV.on = true
	INV.warned = false
	invGhost(true)
	-- a character that dies while invisible ends the effect instead of leaving the switch stuck on
	bind("invisible_died", h0.Died, function()
		invStop()
		invRefresh()
		notify("invisible", "stopped, your character died. Try a lower depth.", 3)
	end)
	bind("invisible", RunService.Heartbeat, function()
		if INV.busy then
			return
		end
		local rr, hh = root(), hum()
		if not rr or not hh then
			return
		end
		INV.busy = true
		pcall(function()
			local cf, camOff = rr.CFrame, hh.CameraOffset
			-- never go below the place's FallenPartsDestroyHeight: the server deletes parts under it, which kills you
			local depth = INV.depth
			local fp = workspace.FallenPartsDestroyHeight
			if fp > -1e8 then
				local room = math.max(1, cf.Position.Y - fp - 10)
				if depth > room then
					depth = room
					if not INV.warned then
						INV.warned = true
						task.spawn(notify, "invisible", string.format("depth limited to %d (FallenPartsDestroyHeight %d)", math.floor(room), math.floor(fp)), 3)
					end
				end
			end
			local down = cf * CFrame.new(0, -depth, 0)
			rr.CFrame = down
			hh.CameraOffset = down:ToObjectSpace(CFrame.new(cf.Position)).Position
			RunService.RenderStepped:Wait()
			if rr.Parent then
				rr.CFrame = cf
			end
			if hh.Parent then
				hh.CameraOffset = camOff
			end
		end)
		INV.busy = false
	end)
	return true
end

local function invSetDepth(v)
	if v ~= v then
		return
	end
	INV.depth = math.floor(math.clamp(v, 1, 100000))
end

track(lp.CharacterAdded:Connect(function()
	if INV.on then
		INV.on = false
		unbind("invisible")
		unbind("invisible_died")
		INV.parts = {}
	end
	invRefresh()
end))

do
	local PW, PH, HEAD, ROWH = 236, 116, 34, 34
	local TI = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	local win = new("CanvasGroup", {
		Name = "invisible",
		BackgroundColor3 = BG,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
		Position = UDim2.new(0, 14, 0.35, 0),
		Size = UDim2.new(0, PW, 0, PH),
		ZIndex = 30,
	}, gui)
	round(win, 12)
	local winScale = new("UIScale", { Scale = 0.95 }, win)

	-- header (drag handle)
	local head = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -34, 0, HEAD),
	}, win)
	local dot = new("Frame", {
		BackgroundColor3 = DIM,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0.5, 0),
		Size = UDim2.new(0, 6, 0, 6),
	}, head)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 28, 0, 0),
		Size = UDim2.new(1, -28, 1, 0),
		FontFace = ff(W.ExtraBold),
		TextSize = 12,
		TextColor3 = ACCENT,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "INVISIBLE",
	}, head)

	local closeX = new("TextButton", {
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 34, 0, HEAD),
		FontFace = ff(W.ExtraBold),
		TextSize = 13,
		TextColor3 = DIM,
		Text = "x",
	}, win)

	-- row: on/off switch
	local rowSwitch = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, HEAD),
		Size = UDim2.new(1, 0, 0, ROWH),
	}, win)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Invisible",
	}, rowSwitch)
	local status = new("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -62, 0.5, 0),
		Size = UDim2.new(0, 40, 0, 14),
		FontFace = ff(W.ExtraBold),
		TextSize = 10,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "OFF",
	}, rowSwitch)
	local track_ = new("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.new(0, 38, 0, 20),
	}, rowSwitch)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, track_)
	local knob = new("Frame", {
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.new(0, 14, 0, 14),
	}, track_)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, knob)

	-- row: depth value
	local rowDepth = new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, HEAD + ROWH),
		Size = UDim2.new(1, 0, 0, ROWH + 4),
	}, win)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Depth  <font color=\"rgb(133,139,175)\">studs</font>",
		RichText = true,
	}, rowDepth)
	local chip = new("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.new(0, 96, 0, 26),
	}, rowDepth)
	round(chip, 8)
	local chipStroke = stroke(chip, ACCENT, 1, 1)
	local depthBox = new("TextBox", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		ClearTextOnFocus = false,
		MultiLine = false,
		FontFace = ff(W.SemiBold),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		PlaceholderColor3 = DIM,
		PlaceholderText = "12",
		Text = tostring(INV.depth),
	}, chip)

	invRefresh = function()
		local on = INV.on
		TweenService:Create(track_, TI, { BackgroundColor3 = on and ACCENT or CHIP, BackgroundTransparency = on and 0 or 0.2 }):Play()
		TweenService:Create(knob, TI, { Position = on and UDim2.new(0, 21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0) }):Play()
		TweenService:Create(dot, TI, { BackgroundColor3 = on and ACCENT or DIM }):Play()
		status.Text = on and "ON" or "OFF"
		status.TextColor3 = on and ACCENT or DIM
		if not depthBox:IsFocused() then
			depthBox.Text = tostring(INV.depth)
		end
	end

	local function toggle()
		if INV.on then
			invStop()
		elseif not invStart() then
			notify("invisible", "no character", 2)
		end
		invRefresh()
	end

	track(rowSwitch.MouseButton1Click:Connect(toggle))
	track(closeX.MouseButton1Click:Connect(function()
		invCloseUI()
	end))
	track(closeX.MouseEnter:Connect(function()
		TweenService:Create(closeX, TI, { TextColor3 = TEXT }):Play()
	end))
	track(closeX.MouseLeave:Connect(function()
		TweenService:Create(closeX, TI, { TextColor3 = DIM }):Play()
	end))
	track(depthBox.Focused:Connect(function()
		TweenService:Create(chipStroke, TI, { Transparency = 0.25 }):Play()
	end))
	track(depthBox.FocusLost:Connect(function()
		TweenService:Create(chipStroke, TI, { Transparency = 1 }):Play()
		local v = tonumber(depthBox.Text)
		if v then
			invSetDepth(v)
		end
		depthBox.Text = tostring(INV.depth)
	end))

	-- drag by the header (mouse + touch); the move listener only lives while dragging
	local dragging = false
	track(head.InputBegan:Connect(function(input)
		local ut = input.UserInputType
		if (ut ~= Enum.UserInputType.MouseButton1 and ut ~= Enum.UserInputType.Touch) or dragging then
			return
		end
		dragging = true
		local startIn, startPos = input.Position, win.AbsolutePosition
		local moveConn, endConn
		moveConn = UIS.InputChanged:Connect(function(i)
			local mt = i.UserInputType
			if mt ~= Enum.UserInputType.MouseMovement and not (mt == Enum.UserInputType.Touch and i == input) then
				return
			end
			local d = i.Position - startIn
			local sz = gui.AbsoluteSize
			local x = math.clamp(startPos.X + d.X, 0, math.max(0, sz.X - PW))
			local y = math.clamp(startPos.Y + d.Y, 0, math.max(0, sz.Y - PH))
			win.Position = UDim2.fromOffset(x, y)
		end)
		endConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				endConn:Disconnect()
				moveConn:Disconnect()
				dragging = false
			end
		end)
	end))

	local open, gen = false, 0

	invOpenUI = function()
		if open then
			return
		end
		open = true
		gen = gen + 1
		invRefresh()
		win.Visible = true
		TweenService:Create(win, TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { GroupTransparency = 0 }):Play()
		TweenService:Create(winScale, TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end

	invCloseUI = function()
		if not open then
			return
		end
		open = false
		gen = gen + 1
		local my = gen
		depthBox:ReleaseFocus()
		TweenService:Create(win, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1 }):Play()
		TweenService:Create(winScale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.95 }):Play()
		task.delay(0.2, function()
			if gen == my and not open then
				win.Visible = false
			end
		end)
	end

	invToggleUI = function()
		if open then
			invCloseUI()
		else
			invOpenUI()
		end
	end
end

add({ "invisible", "invis", "ghost" }, "[depth]", "open the invisible panel (on/off switch and depth)", function(a)
	if a[1] then
		local v = tonumber(a[1])
		if not v then
			return notify("invisible", "depth must be a number", 2)
		end
		invSetDepth(v)
		invRefresh()
		invOpenUI()
		return notify("invisible", "depth " .. INV.depth, 1)
	end
	invToggleUI()
end)

add({ "uninvisible", "visible" }, "", "turn invisible off and close the panel", function()
	invStop()
	invRefresh()
	invCloseUI()
	notify("invisible", "off", 1)
end)

add({ "sit" }, "", "sit down", function()
	local h = hum()
	if not h then
		return notify("sit", "no humanoid", 2)
	end
	h.Sit = true
end)

add({ "respawn", "reset", "die" }, "", "reset your character", function()
	local h = hum()
	if not h then
		return notify("respawn", "no humanoid", 2)
	end
	notify("respawn", "respawning", 1)
	h.Health = 0
end)

add({ "refresh", "ref" }, "", "respawn at your current position", function()
	local r, h = root(), hum()
	if not r or not h then
		return notify("refresh", "no character", 2)
	end
	local cf = r.CFrame
	notify("refresh", "refreshing", 1)
	h.Health = 0
	local newc = lp.CharacterAdded:Wait()
	local nr = newc:WaitForChild("HumanoidRootPart", 10)
	task.wait(0.15)
	if nr then
		newc:PivotTo(cf)
	end
end)

add({ "rejoin", "rj" }, "", "rejoin this server", function()
	notify("rejoin", "rejoining", 1)
	TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp)
end)

add({ "serverhop", "hop" }, "", "join a different public server", function()
	notify("serverhop", "searching for a server", 3)
	local found = {}
	local cursor = ""
	for _ = 1, 3 do
		local url = "https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&limit=100&cursor=" .. cursor
		local ok, res = pcall(function()
			return Http:JSONDecode(game:HttpGet(url))
		end)
		if not ok or type(res) ~= "table" or not res.data then
			break
		end
		for _, s in ipairs(res.data) do
			if s.id ~= game.JobId and s.playing < s.maxPlayers then
				found[#found + 1] = s.id
			end
		end
		cursor = res.nextPageCursor or ""
		if cursor == "" or #found >= 10 then
			break
		end
	end
	if #found == 0 then
		return notify("serverhop", "no server found (or HttpGet unsupported)", 2)
	end
	notify("serverhop", "teleporting", 1)
	TeleportService:TeleportToPlaceInstance(game.PlaceId, found[math.random(#found)], lp)
end)

add({ "antiafk", "noafk" }, "", "prevent the idle kick", function()
	if named["antiafk"] then
		return notify("antiafk", "already enabled", 2)
	end
	bind("antiafk", lp.Idled, function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new(0, 0))
	end)
	notify("antiafk", "enabled", 1)
end)

add({ "unantiafk", "unnoafk" }, "", "disable anti-afk", function()
	if not named["antiafk"] then
		return notify("antiafk", "not enabled", 2)
	end
	unbind("antiafk")
	notify("antiafk", "disabled", 1)
end)

local spinObj
local function stopSpin()
	if spinObj then
		pcall(function()
			spinObj:Destroy()
		end)
		spinObj = nil
	end
end

add({ "spin" }, "[speed]", "spin your character", function(a)
	local r = root()
	if not r then
		return notify("spin", "no character", 2)
	end
	stopSpin()
	spinObj = new("BodyAngularVelocity", {
		MaxTorque = Vector3.new(0, 9e9, 0),
		AngularVelocity = Vector3.new(0, num(a[1], 20), 0),
	}, r)
	notify("spin", "spinning", 1)
end)

add({ "unspin" }, "", "stop spinning", function()
	if not spinObj then
		return notify("spin", "not spinning", 2)
	end
	stopSpin()
	notify("spin", "stopped", 1)
end)

-- ===================== tools =====================

add({ "equiptools", "etools" }, "", "equip every tool in your backpack", function()
	local bp = lp:FindFirstChildOfClass("Backpack")
	local c = lp.Character
	if not bp or not c then
		return notify("equiptools", "missing backpack or character", 2)
	end
	local n = 0
	for _, t in ipairs(bp:GetChildren()) do
		if t:IsA("Tool") then
			t.Parent = c
			n = n + 1
		end
	end
	notify("equiptools", "equipped " .. n .. " tool(s)", 1)
end)

add({ "unequiptools", "utools" }, "", "unequip all tools", function()
	local h = hum()
	if not h then
		return notify("unequiptools", "no humanoid", 2)
	end
	h:UnequipTools()
	notify("unequiptools", "done", 1)
end)

add({ "notools", "removetools" }, "", "delete all your tools", function()
	local n = 0
	local function sweep(container)
		if not container then
			return
		end
		for _, t in ipairs(container:GetChildren()) do
			if t:IsA("Tool") then
				t:Destroy()
				n = n + 1
			end
		end
	end
	sweep(lp.Character)
	sweep(lp:FindFirstChildOfClass("Backpack"))
	notify("notools", "removed " .. n .. " tool(s)", 1)
end)

add({ "saveposition", "savepos" }, "", "save your position", function()
	if not lp.Character then
		return notify("savepos", "no character", 2)
	end
	S.savedPos = lp.Character:GetPivot()
	local p = S.savedPos.Position
	notify("savepos", string.format("saved %.0f, %.0f, %.0f", p.X, p.Y, p.Z), 1)
end)

add({ "loadposition", "loadpos" }, "", "teleport to the saved position", function()
	if not S.savedPos then
		return notify("loadpos", "nothing saved, use saveposition", 2)
	end
	if not lp.Character then
		return notify("loadpos", "no character", 2)
	end
	lp.Character:PivotTo(S.savedPos)
	notify("loadpos", "loaded", 1)
end)

-- ===================== esp =====================

local espFolder = new("Folder", { Name = "esp" }, gui)
local espObjs = {}
local espAcc = 0

local function espRemove(p)
	local o = espObjs[p]
	if o then
		pcall(function()
			o.hl:Destroy()
		end)
		pcall(function()
			o.bb:Destroy()
		end)
		espObjs[p] = nil
	end
end

local function espClear()
	for p in pairs(espObjs) do
		espRemove(p)
	end
end

local function espStep(dt)
	espAcc = espAcc + dt
	if espAcc < 0.1 then
		return
	end
	espAcc = 0
	local mine = root()
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= lp then
			local c = p.Character
			local r = c and c:FindFirstChild("HumanoidRootPart")
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if c and r and h then
				local o = espObjs[p]
				if not o then
					local hl = new("Highlight", {
						FillTransparency = 0.7,
						OutlineTransparency = 0,
						DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
					}, espFolder)
					local bb = new("BillboardGui", {
						AlwaysOnTop = true,
						Size = UDim2.new(0, 170, 0, 34),
						StudsOffset = Vector3.new(0, 3.4, 0),
					}, espFolder)
					local lb = new("TextLabel", {
						BackgroundTransparency = 1,
						Size = UDim2.new(1, 0, 1, 0),
						Font = Enum.Font.Code,
						TextSize = 13,
						TextColor3 = TEXT,
						TextStrokeTransparency = 0.4,
					}, bb)
					o = { hl = hl, bb = bb, lb = lb }
					espObjs[p] = o
				end
				local friendly = p.Team ~= nil and p.Team == lp.Team
				local col = friendly and Color3.fromRGB(110, 230, 130) or Color3.fromRGB(235, 87, 87)
				o.hl.Adornee = c
				o.hl.FillColor = col
				o.hl.OutlineColor = col
				o.bb.Adornee = r
				o.lb.TextColor3 = col
				local d = mine and math.floor((mine.Position - r.Position).Magnitude) or 0
				local hp = h.Health
				if hp ~= hp then
					hp = 0
				end
				o.lb.Text = string.format("%s\n[%dm] %d HP", p.DisplayName, d, math.floor(hp))
			else
				espRemove(p)
			end
		end
	end
end

add({ "esp", "playeresp" }, "", "box-less highlight esp with name, distance and health", function()
	if named["esp"] then
		return notify("esp", "already enabled", 2)
	end
	bind("esp", RunService.Heartbeat, espStep)
	bind("esp_leave", Players.PlayerRemoving, espRemove)
	notify("esp", "enabled (red = enemy, green = team)", 1)
end)

add({ "unesp" }, "", "disable esp", function()
	if not named["esp"] then
		return notify("esp", "not enabled", 2)
	end
	unbind("esp")
	unbind("esp_leave")
	espClear()
	notify("esp", "disabled", 1)
end)

-- ===================== bhop =====================
-- Source style bunnyhop. Keyboard: hold Space. Touch: it hops on its own while you move (no held-key signal for the
-- jump button). In the air, steering towards MoveDirection adds speed the way Source's air accelerate does, and a
-- landing hop keeps the flat velocity you carried in instead of letting ground friction eat it.
-- AIR_CAP, AIR_ACCEL and HOP_GAIN are uncalibrated starting values (studs/s, 1/s, multiplier per hop).
local BH = { AIR_CAP = 18, AIR_ACCEL = 14, HOP_GAIN = 1.02, max = 40, flat = ZERO, air = false }

local function bhopWantsJump(h)
	if UIS:GetFocusedTextBox() then
		return false
	end
	if UIS:IsKeyDown(Enum.KeyCode.Space) then
		return true
	end
	return UIS.TouchEnabled and not UIS.KeyboardEnabled and h.MoveDirection.Magnitude > 0.1
end

local function bhopStep(dt)
	local h, r = hum(), root()
	if not h or not r or h.Health <= 0 or h.SeatPart or (FL.mode and FL.on) then
		BH.air = false
		return
	end
	local v = r.AssemblyLinearVelocity
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.X ~= flat.X or flat.Z ~= flat.Z then
		return
	end
	if h.FloorMaterial == Enum.Material.Air then
		local md = h.MoveDirection
		local wish = Vector3.new(md.X, 0, md.Z)
		if wish.Magnitude > 0.01 then
			wish = wish.Unit
			local cur = flat:Dot(wish)
			local gain = math.clamp(BH.AIR_CAP - cur, 0, BH.AIR_ACCEL * BH.AIR_CAP * dt)
			if gain > 0 then
				flat = flat + wish * gain
			end
		end
		if flat.Magnitude > BH.max then
			flat = flat.Unit * BH.max
		end
		r.AssemblyLinearVelocity = Vector3.new(flat.X, v.Y, flat.Z)
		BH.flat = flat
		BH.air = true
	else
		if bhopWantsJump(h) then
			if BH.air and BH.flat.Magnitude > flat.Magnitude then
				local keep = BH.flat * BH.HOP_GAIN
				if keep.Magnitude > BH.max then
					keep = keep.Unit * BH.max
				end
				r.AssemblyLinearVelocity = Vector3.new(keep.X, v.Y, keep.Z)
			end
			h:ChangeState(Enum.HumanoidStateType.Jumping)
		end
		BH.air = false
		BH.flat = flat
	end
end

add({ "bhop", "bunnyhop" }, "[maxspeed]", "bunnyhop: hold Space (touch: hops while you move), steer in the air to gain speed", function(a)
	if not hum() then
		return notify("bhop", "no humanoid", 2)
	end
	BH.max = math.clamp(num(a[1], 40), 16, 250)
	BH.air, BH.flat = false, ZERO
	bind("bhop", RunService.Heartbeat, bhopStep)
	notify("bhop", "enabled, max speed " .. BH.max, 1)
end)

add({ "unbhop", "unbunnyhop" }, "", "stop bhop", function()
	if not named["bhop"] then
		return notify("bhop", "not enabled", 2)
	end
	unbind("bhop")
	notify("bhop", "disabled", 1)
end)

-- ===================== surface for the FluxusZ window =====================

-- commands that can be switched on; the Command tab shows an ON pill for them and the same row switches them off
local ACTIVE = {
	fly = function()
		return FL.mode == "fly"
	end,
	cframefly = function()
		return FL.mode == "cfly"
	end,
	bypassfly = function()
		return FL.mode == "bypass" and FL.on
	end,
	loopwalkspeed = function()
		return named["loopws"] ~= nil
	end,
	loopjumppower = function()
		return named["loopjp"] ~= nil
	end,
	bhop = function()
		return named["bhop"] ~= nil
	end,
	invisible = function()
		return INV.on
	end,
	noclip = function()
		return named["noclip"] ~= nil
	end,
	infjump = function()
		return named["infjump"] ~= nil
	end,
	clicktp = function()
		return named["clicktp"] ~= nil
	end,
	antiafk = function()
		return named["antiafk"] ~= nil
	end,
	esp = function()
		return named["esp"] ~= nil
	end,
	fullbright = function()
		return fbSaved ~= nil
	end,
	spin = function()
		return spinObj ~= nil
	end,
	cframespeed = function()
		return named["cframespeed"] ~= nil
	end,
	bypassspeed = function()
		return named["bypassspeed"] ~= nil
	end,
	tpwalk = function()
		return named["tpwalk"] ~= nil
	end,
	freeze = function()
		return FZ.shown and FZ.on
	end,
}

-- chat prefix: type !fly in chat
track(lp.Chatted:Connect(function(msg)
	if msg:sub(1, 1) == "!" then
		runLine(msg:sub(2))
	end
end))

local destroyHooks = {}

local function destroy()
	tearingDown = true
	-- every step is isolated: one failing cleanup must never leave a gui behind
	local function try(f, ...)
		local ok, err = pcall(f, ...)
		if not ok then
			warn("[FluxusAdmin] teardown: " .. tostring(err))
		end
	end
	for _, f in ipairs(destroyHooks) do
		try(f)
	end
	try(flyKill)
	try(freezeKill)
	try(invStop)
	try(stopNoclip)
	try(stopSpin)
	try(espClear)
	try(function()
		if fbSaved then
			for k, v in pairs(fbSaved) do
				Lighting[k] = v
			end
			fbSaved = nil
		end
	end)
	try(function()
		for _, img in pairs(whiteCache) do
			if typeof(img) == "Instance" then
				img:Destroy()
			end
		end
		if GLOWTEX.img then
			GLOWTEX.img:Destroy()
			GLOWTEX.img = nil
		end
	end)
	local names = {}
	for name in pairs(named) do
		names[#names + 1] = name
	end
	for _, name in ipairs(names) do
		try(unbind, name)
	end
	for _, c in ipairs(conns) do
		try(function()
			c:Disconnect()
		end)
	end
	conns = {}
	try(function()
		gui:Destroy()
	end)
	env.FluxusAdmin = nil
end

env.FluxusAdmin = { destroy = destroy, version = "2.0.0" }

return {
	run = runLine,
	cmds = cmds,
	order = order,
	add = add,
	notify = notify,
	ff = ff,
	track = track,
	isActive = function(name)
		local f = ACTIVE[name]
		if not f then
			return false
		end
		local ok, v = pcall(f)
		return ok and v and true or false
	end,
	isToggle = function(name)
		return ACTIVE[name] ~= nil
	end,
	onDestroy = function(f)
		destroyHooks[#destroyHooks + 1] = f
	end,
	destroy = destroy,
}
end)()

-- ===================== FluxusZ window =====================
-- sweep a window left by an earlier run that did not finish tearing down
do
	local roots = { game:GetService("CoreGui"), game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui") }
	if gethui then
		local ok, h = pcall(gethui)
		if ok and h then
			roots[#roots + 1] = h
		end
	end
	for _, r in pairs(roots) do
		pcall(function()
			for _, c in ipairs(r:GetChildren()) do
				if c.Name == "! | FluxusZ - Minimal" and c:IsA("ScreenGui") then
					c:Destroy()
				end
			end
		end)
	end
end

-- the original buttons call the Fluxus Z host API (dtc); other executors get a small stand-in
local dtc = (getgenv and getgenv().dtc) or {
	runcode = function(src)
		local f, err = (loadstring or function() return nil, "loadstring unavailable" end)(tostring(src))
		if not f then
			return Engine.notify("run", tostring(err):match("[^\n]*"), 2)
		end
		task.spawn(f)
	end,
	toast = function(msg)
		Engine.notify("Fluxus", tostring(msg), 1)
	end,
	open_url = function(url)
		if setclipboard then
			pcall(setclipboard, tostring(url))
		end
		Engine.notify("Fluxus", "link copied to clipboard", 1)
	end,
}

-- // GUI TO LUA \\ --

-- // INSTANCES: 489 | SCRIPTS: 26 | MODULES: 2 \\ --

local UI = {}

-- // StarterGui.! | FluxusZ - Minimal \\ --
UI["1"] = Instance.new("ScreenGui")
UI["1"]["IgnoreGuiInset"] = true
UI["1"]["ScreenInsets"] = Enum.ScreenInsets.None
UI["1"]["Name"] = [[! | FluxusZ - Minimal]]
UI["1"]["ZIndexBehavior"] = Enum.ZIndexBehavior.Sibling

-- // StarterGui.! | FluxusZ - Minimal.LocalScript \\ --
UI["2"] = Instance.new("LocalScript", UI["1"])


-- // StarterGui.! | FluxusZ - Minimal.Core \\ --
UI["3"] = Instance.new("Folder", UI["1"])
UI["3"]["Name"] = [[Core]]

-- // StarterGui.! | FluxusZ - Minimal.Core.Function \\ --
UI["4"] = Instance.new("ModuleScript", UI["3"])
UI["4"]["Name"] = [[Function]]

-- // StarterGui.! | FluxusZ - Minimal.Core.FileSystem \\ --
UI["5"] = Instance.new("ModuleScript", UI["3"])
UI["5"]["Name"] = [[FileSystem]]

-- // StarterGui.! | FluxusZ - Minimal.pulse_glow \\ --
UI["6"] = Instance.new("ImageLabel", UI["1"])
UI["6"]["ZIndex"] = 0
UI["6"]["BorderSizePixel"] = 0
UI["6"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["6"]["ImageTransparency"] = 0.7
UI["6"]["ImageColor3"] = Color3.fromRGB(105, 143, 242)
UI["6"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["6"]["Image"] = [[rbxassetid://102299464796278]]
UI["6"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["6"]["BackgroundTransparency"] = 1
UI["6"]["Name"] = [[pulse_glow]]
UI["6"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.pulse_glow.pulse_glow \\ --
UI["7"] = Instance.new("ImageLabel", UI["6"])
UI["7"]["ZIndex"] = 0
UI["7"]["BorderSizePixel"] = 0
UI["7"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["7"]["ImageTransparency"] = 0.7
UI["7"]["ImageColor3"] = Color3.fromRGB(105, 143, 242)
UI["7"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["7"]["Image"] = [[rbxassetid://102299464796278]]
UI["7"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["7"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["7"]["BackgroundTransparency"] = 1
UI["7"]["Name"] = [[pulse_glow]]
UI["7"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.pulse_glow.pulse_glow \\ --
UI["8"] = Instance.new("ImageLabel", UI["6"])
UI["8"]["ZIndex"] = 0
UI["8"]["BorderSizePixel"] = 0
UI["8"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["8"]["ImageTransparency"] = 0.7
UI["8"]["ImageColor3"] = Color3.fromRGB(105, 143, 242)
UI["8"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["8"]["Image"] = [[rbxassetid://102299464796278]]
UI["8"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["8"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["8"]["BackgroundTransparency"] = 1
UI["8"]["Name"] = [[pulse_glow]]
UI["8"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.btnposition \\ --
UI["9"] = Instance.new("Frame", UI["1"])
UI["9"]["BorderSizePixel"] = 0
UI["9"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["9"]["Size"] = UDim2.new(0.99907, 0, 0.00282, 0)
UI["9"]["Position"] = UDim2.new(-2, 0, 0, 0)
UI["9"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["9"]["Name"] = [[btnposition]]
UI["9"]["BackgroundTransparency"] = 1

-- // StarterGui.! | FluxusZ - Minimal.OpenUI \\ --
UI["a"] = Instance.new("ImageButton", UI["1"])
UI["a"]["BorderSizePixel"] = 0
UI["a"]["AutoButtonColor"] = false
UI["a"]["BackgroundColor3"] = Color3.fromRGB(22, 24, 27)
UI["a"]["ImageColor3"] = Color3.fromRGB(105, 143, 242)
UI["a"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["a"]["Image"] = [[rbxassetid://105334603868078]]
UI["a"]["Size"] = UDim2.new(0, 50, 0, 50)
UI["a"]["Name"] = [[OpenUI]]
UI["a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["a"]["Position"] = UDim2.new(0.5, 0, 0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.UICorner \\ --
UI["b"] = Instance.new("UICorner", UI["a"])
UI["b"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.UIStroke \\ --
UI["c"] = Instance.new("UIStroke", UI["a"])
UI["c"]["Thickness"] = 2
UI["c"]["Color"] = Color3.fromRGB(105, 143, 242)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.UIStrokeOuter \\ --
UI["d"] = Instance.new("UIStroke", UI["a"])
UI["d"]["Name"] = [[UIStrokeOuter]]
UI["d"]["Thickness"] = 3
UI["d"]["Color"] = Color3.fromRGB(105, 143, 242)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main \\ --
UI["e"] = Instance.new("CanvasGroup", UI["a"])
UI["e"]["BorderSizePixel"] = 0
UI["e"]["BackgroundColor3"] = Color3.fromRGB(22, 24, 27)
UI["e"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["e"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["e"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["e"]["Name"] = [[! | FluxusZ - Main]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.UIAspectRatioConstraint \\ --
UI["f"] = Instance.new("UIAspectRatioConstraint", UI["e"])
UI["f"]["AspectRatio"] = 1.61619

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu \\ --
UI["10"] = Instance.new("Frame", UI["e"])
UI["10"]["Visible"] = false
UI["10"]["ZIndex"] = 3
UI["10"]["BorderSizePixel"] = 0
UI["10"]["BackgroundColor3"] = Color3.fromRGB(23, 25, 31)
UI["10"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["10"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["10"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["10"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["10"]["Name"] = [[Menu]]
UI["10"]["BackgroundTransparency"] = 0.45

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu \\ --
UI["11"] = Instance.new("Frame", UI["10"])
UI["11"]["ZIndex"] = 2
UI["11"]["BorderSizePixel"] = 0
UI["11"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["11"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["11"]["Size"] = UDim2.new(0.58017, 0, 0.38175, 0)
UI["11"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["11"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["11"]["Name"] = [[ScriptMenu]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.UICorner \\ --
UI["12"] = Instance.new("UICorner", UI["11"])
UI["12"]["CornerRadius"] = UDim.new(0.1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CodePlacement \\ --
UI["13"] = Instance.new("Frame", UI["11"])
UI["13"]["BorderSizePixel"] = 0
UI["13"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["13"]["Size"] = UDim2.new(0.90918, 0, 0.20002, 0)
UI["13"]["Position"] = UDim2.new(0.0446, 0, 0.38495, 0)
UI["13"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["13"]["Name"] = [[CodePlacement]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CodePlacement.UICorner \\ --
UI["14"] = Instance.new("UICorner", UI["13"])
UI["14"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CodePlacement.ScrollingFrame \\ --
UI["15"] = Instance.new("ScrollingFrame", UI["13"])
UI["15"]["Active"] = true
UI["15"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["15"]["BorderSizePixel"] = 0
UI["15"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["15"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["15"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["15"]["Size"] = UDim2.new(0.9524, 0, 0.468, 0)
UI["15"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["15"]["Position"] = UDim2.new(0.5007, 0, 0.5, 0)
UI["15"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["15"]["ScrollBarThickness"] = 0
UI["15"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CodePlacement.ScrollingFrame.TextBox \\ --
UI["16"] = Instance.new("TextBox", UI["15"])
UI["16"]["TextColor3"] = Color3.fromRGB(133, 139, 175)
UI["16"]["PlaceholderColor3"] = Color3.fromRGB(133, 139, 175)
UI["16"]["BorderSizePixel"] = 0
UI["16"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["16"]["TextWrapped"] = true
UI["16"]["TextSize"] = 14
UI["16"]["TextScaled"] = true
UI["16"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["16"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["16"]["PlaceholderText"] = [[localscript("example.com/example.lua")]]
UI["16"]["Size"] = UDim2.new(1.42278, 0, 0.468, 0)
UI["16"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["16"]["Text"] = [[]]
UI["16"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CodePlacement.CanvasGroup \\ --
UI["17"] = Instance.new("CanvasGroup", UI["13"])
UI["17"]["ZIndex"] = 2
UI["17"]["BorderSizePixel"] = 0
UI["17"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["17"]["Size"] = UDim2.new(0.23964, 0, 0.468, 0)
UI["17"]["Position"] = UDim2.new(0.73726, 0, 0.266, 0)
UI["17"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CodePlacement.CanvasGroup.UIGradient \\ --
UI["18"] = Instance.new("UIGradient", UI["17"])
UI["18"]["Rotation"] = -180
UI["18"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.547, 0.38125),NumberSequenceKeypoint.new(1.000, 1)}
UI["18"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(34, 33, 39)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(34, 33, 39))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.ImageLabel \\ --
UI["19"] = Instance.new("ImageLabel", UI["11"])
UI["19"]["BorderSizePixel"] = 0
UI["19"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["19"]["ScaleType"] = Enum.ScaleType.Fit
UI["19"]["Image"] = [[rbxassetid://76793970636872]]
UI["19"]["Size"] = UDim2.new(0.07315, 0, 0.16819, 0)
UI["19"]["Visible"] = false
UI["19"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["19"]["BackgroundTransparency"] = 1
UI["19"]["Rotation"] = 45
UI["19"]["Position"] = UDim2.new(0.8801, 0, 0.07261, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.FavoriteButton \\ --
UI["1a"] = Instance.new("TextButton", UI["11"])
UI["1a"]["BorderSizePixel"] = 0
UI["1a"]["TextSize"] = 14
UI["1a"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a"]["BackgroundColor3"] = Color3.fromRGB(56, 59, 74)
UI["1a"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1a"]["ZIndex"] = 2
UI["1a"]["Size"] = UDim2.new(0.24566, 0, 0.19757, 0)
UI["1a"]["Name"] = [[FavoriteButton]]
UI["1a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a"]["Text"] = [[]]
UI["1a"]["Position"] = UDim2.new(0.46789, 0, 0.67645, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.FavoriteButton.ImageLabel \\ --
UI["1b"] = Instance.new("ImageLabel", UI["1a"])
UI["1b"]["BorderSizePixel"] = 0
UI["1b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b"]["ScaleType"] = Enum.ScaleType.Fit
UI["1b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1b"]["Image"] = [[rbxassetid://82062242798816]]
UI["1b"]["Size"] = UDim2.new(0.16491, 0, 0.5, 0)
UI["1b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b"]["BackgroundTransparency"] = 1
UI["1b"]["Position"] = UDim2.new(0.16056, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.FavoriteButton.UICorner \\ --
UI["1c"] = Instance.new("UICorner", UI["1a"])
UI["1c"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.FavoriteButton.TextLabel \\ --
UI["1d"] = Instance.new("TextLabel", UI["1a"])
UI["1d"]["TextWrapped"] = true
UI["1d"]["BorderSizePixel"] = 0
UI["1d"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1d"]["TextScaled"] = true
UI["1d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1d"]["TextSize"] = 14
UI["1d"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["1d"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1d"]["BackgroundTransparency"] = 1
UI["1d"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1d"]["Size"] = UDim2.new(0.6105, 0, 0.50065, 0)
UI["1d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d"]["Text"] = [[Favorite]]
UI["1d"]["Position"] = UDim2.new(0.62345, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CopyButton \\ --
UI["1e"] = Instance.new("TextButton", UI["11"])
UI["1e"]["BorderSizePixel"] = 0
UI["1e"]["TextSize"] = 14
UI["1e"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["1e"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1e"]["ZIndex"] = 2
UI["1e"]["Size"] = UDim2.new(0.08158, 0, 0.19757, 0)
UI["1e"]["Name"] = [[CopyButton]]
UI["1e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e"]["Text"] = [[]]
UI["1e"]["Position"] = UDim2.new(0.35331, 0, 0.68, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CopyButton.ImageLabel \\ --
UI["1f"] = Instance.new("ImageLabel", UI["1e"])
UI["1f"]["BorderSizePixel"] = 0
UI["1f"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1f"]["ScaleType"] = Enum.ScaleType.Fit
UI["1f"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1f"]["Image"] = [[rbxassetid://94896558256649]]
UI["1f"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1f"]["BackgroundTransparency"] = 1
UI["1f"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.CopyButton.UICorner \\ --
UI["20"] = Instance.new("UICorner", UI["1e"])
UI["20"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.TextLabel \\ --
UI["21"] = Instance.new("TextLabel", UI["11"])
UI["21"]["TextWrapped"] = true
UI["21"]["BorderSizePixel"] = 0
UI["21"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["21"]["TextScaled"] = true
UI["21"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["21"]["TextSize"] = 14
UI["21"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["21"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["21"]["BackgroundTransparency"] = 1
UI["21"]["RichText"] = true
UI["21"]["Size"] = UDim2.new(0.70864, 0, 0.07352, 0)
UI["21"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["21"]["Text"] = [[Please press the <font color="rgb(105, 143, 243)">Run Script</font> button, to execute your Script,]]
UI["21"]["Position"] = UDim2.new(0.04378, 0, 0.24997, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.ExitButton \\ --
UI["22"] = Instance.new("TextButton", UI["11"])
UI["22"]["BorderSizePixel"] = 0
UI["22"]["TextSize"] = 14
UI["22"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["22"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["22"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["22"]["ZIndex"] = 2
UI["22"]["Size"] = UDim2.new(0.08158, 0, 0.19757, 0)
UI["22"]["Name"] = [[ExitButton]]
UI["22"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["22"]["Text"] = [[]]
UI["22"]["Position"] = UDim2.new(0.87159, 0, 0.67951, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.ExitButton.UICorner \\ --
UI["23"] = Instance.new("UICorner", UI["22"])
UI["23"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.ExitButton.ImageLabel \\ --
UI["24"] = Instance.new("ImageLabel", UI["22"])
UI["24"]["BorderSizePixel"] = 0
UI["24"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["24"]["ScaleType"] = Enum.ScaleType.Fit
UI["24"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["24"]["Image"] = [[rbxassetid://103740833279681]]
UI["24"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["24"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["24"]["BackgroundTransparency"] = 1
UI["24"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.RunButton \\ --
UI["25"] = Instance.new("TextButton", UI["11"])
UI["25"]["BorderSizePixel"] = 0
UI["25"]["TextSize"] = 14
UI["25"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["25"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["25"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["25"]["ZIndex"] = 2
UI["25"]["Size"] = UDim2.new(0.278, 0, 0.198, 0)
UI["25"]["Name"] = [[RunButton]]
UI["25"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["25"]["Text"] = [[]]
UI["25"]["Position"] = UDim2.new(0.0446, 0, 0.68009, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.RunButton.ImageLabel \\ --
UI["26"] = Instance.new("ImageLabel", UI["25"])
UI["26"]["BorderSizePixel"] = 0
UI["26"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["26"]["ScaleType"] = Enum.ScaleType.Fit
UI["26"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["26"]["Image"] = [[rbxassetid://110351064802458]]
UI["26"]["Size"] = UDim2.new(0.1613, 0, 0.5, 0)
UI["26"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["26"]["BackgroundTransparency"] = 1
UI["26"]["Position"] = UDim2.new(0.13699, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.RunButton.UICorner \\ --
UI["27"] = Instance.new("UICorner", UI["25"])
UI["27"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.RunButton.TextLabel \\ --
UI["28"] = Instance.new("TextLabel", UI["25"])
UI["28"]["TextWrapped"] = true
UI["28"]["BorderSizePixel"] = 0
UI["28"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["28"]["TextScaled"] = true
UI["28"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["28"]["TextSize"] = 14
UI["28"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["28"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["28"]["BackgroundTransparency"] = 1
UI["28"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["28"]["Size"] = UDim2.new(0.6447, 0, 0.51, 0)
UI["28"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["28"]["Text"] = [[Run Script]]
UI["28"]["Position"] = UDim2.new(0.60349, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.LabelPlacement \\ --
UI["29"] = Instance.new("ScrollingFrame", UI["11"])
UI["29"]["Active"] = true
UI["29"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["29"]["BorderSizePixel"] = 0
UI["29"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["29"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["29"]["Name"] = [[LabelPlacement]]
UI["29"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["29"]["Size"] = UDim2.new(0.81639, 0, 0.08466, 0)
UI["29"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["29"]["Position"] = UDim2.new(0.45198, 0, 0.14453, 0)
UI["29"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["29"]["ScrollBarThickness"] = 0
UI["29"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.LabelPlacement.TextLabel \\ --
UI["2a"] = Instance.new("TextLabel", UI["29"])
UI["2a"]["TextWrapped"] = true
UI["2a"]["BorderSizePixel"] = 0
UI["2a"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["2a"]["TextScaled"] = true
UI["2a"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["2a"]["TextSize"] = 14
UI["2a"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["2a"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["2a"]["BackgroundTransparency"] = 1
UI["2a"]["Size"] = UDim2.new(0.20194, 0, 0.08356, 0)
UI["2a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["2a"]["Text"] = [[Example Lua]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.ScriptMenu.ImageButton \\ --
UI["2b"] = Instance.new("ImageButton", UI["11"])
UI["2b"]["BorderSizePixel"] = 0
UI["2b"]["ScaleType"] = Enum.ScaleType.Fit
UI["2b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["2b"]["Image"] = [[rbxassetid://78391259860999]]
UI["2b"]["Size"] = UDim2.new(0.04857, 0, 0.11858, 0)
UI["2b"]["BackgroundTransparency"] = 1
UI["2b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["2b"]["Position"] = UDim2.new(0.906, 0, 0.10818, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup \\ --
UI["2c"] = Instance.new("Frame", UI["10"])
UI["2c"]["Visible"] = false
UI["2c"]["ZIndex"] = 2
UI["2c"]["BorderSizePixel"] = 0
UI["2c"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["2c"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["2c"]["Size"] = UDim2.new(0.27238, 0, 0.28241, 0)
UI["2c"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["2c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["2c"]["Name"] = [[MiniPopup]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.UICorner \\ --
UI["2d"] = Instance.new("UICorner", UI["2c"])
UI["2d"]["CornerRadius"] = UDim.new(0.15, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.FavoriteButton \\ --
UI["2e"] = Instance.new("TextButton", UI["2c"])
UI["2e"]["BorderSizePixel"] = 0
UI["2e"]["AutoButtonColor"] = false
UI["2e"]["TextSize"] = 14
UI["2e"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["2e"]["BackgroundColor3"] = Color3.fromRGB(56, 59, 74)
UI["2e"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["2e"]["ZIndex"] = 2
UI["2e"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["2e"]["Size"] = UDim2.new(0.78669, 0, 0.29326, 0)
UI["2e"]["Name"] = [[FavoriteButton]]
UI["2e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["2e"]["Text"] = [[]]
UI["2e"]["Position"] = UDim2.new(0.5, 0, 0.685, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.FavoriteButton.LocalScript \\ --
UI["2f"] = Instance.new("LocalScript", UI["2e"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.FavoriteButton.ImageLabel \\ --
UI["30"] = Instance.new("ImageLabel", UI["2e"])
UI["30"]["BorderSizePixel"] = 0
UI["30"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["30"]["ScaleType"] = Enum.ScaleType.Fit
UI["30"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["30"]["Image"] = [[rbxassetid://114505038667653]]
UI["30"]["Size"] = UDim2.new(0.12711, 0, 0.5, 0)
UI["30"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["30"]["BackgroundTransparency"] = 1
UI["30"]["Position"] = UDim2.new(0.125, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.FavoriteButton.UICorner \\ --
UI["31"] = Instance.new("UICorner", UI["2e"])
UI["31"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.FavoriteButton.TextLabel \\ --
UI["32"] = Instance.new("TextLabel", UI["2e"])
UI["32"]["TextWrapped"] = true
UI["32"]["BorderSizePixel"] = 0
UI["32"]["TextScaled"] = true
UI["32"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["32"]["TextSize"] = 14
UI["32"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["32"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["32"]["BackgroundTransparency"] = 1
UI["32"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["32"]["Size"] = UDim2.new(0.68763, 0, 0.50065, 0)
UI["32"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["32"]["Text"] = [[Confirmation]]
UI["32"]["Position"] = UDim2.new(0.57956, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.TextLabel \\ --
UI["33"] = Instance.new("TextLabel", UI["2c"])
UI["33"]["TextWrapped"] = true
UI["33"]["BorderSizePixel"] = 0
UI["33"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["33"]["TextScaled"] = true
UI["33"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["33"]["TextSize"] = 14
UI["33"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["33"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["33"]["BackgroundTransparency"] = 1
UI["33"]["Size"] = UDim2.new(0.54068, 0, 0.13054, 0)
UI["33"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["33"]["Text"] = [[Run This Script?]]
UI["33"]["Position"] = UDim2.new(0.10662, 0, 0.13522, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.ImageButton \\ --
UI["34"] = Instance.new("ImageButton", UI["2c"])
UI["34"]["BorderSizePixel"] = 0
UI["34"]["ScaleType"] = Enum.ScaleType.Fit
UI["34"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["34"]["Image"] = [[rbxassetid://78391259860999]]
UI["34"]["Size"] = UDim2.new(0.08651, 0, 0.13076, 0)
UI["34"]["BackgroundTransparency"] = 1
UI["34"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["34"]["Position"] = UDim2.new(0.828, 0, 0.135, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.TextLabel \\ --
UI["35"] = Instance.new("TextLabel", UI["2c"])
UI["35"]["TextWrapped"] = true
UI["35"]["BorderSizePixel"] = 0
UI["35"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["35"]["TextScaled"] = true
UI["35"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["35"]["TextSize"] = 14
UI["35"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["35"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["35"]["BackgroundTransparency"] = 1
UI["35"]["RichText"] = true
UI["35"]["Size"] = UDim2.new(0.722, 0, 0.11364, 0)
UI["35"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["35"]["Text"] = [[Sure you want to <font color="rgb(105, 143, 243)">Run this</font>?]]
UI["35"]["Position"] = UDim2.new(0.106, 0, 0.33, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.Filler4 \\ --
UI["36"] = Instance.new("Frame", UI["10"])
UI["36"]["BorderSizePixel"] = 0
UI["36"]["BackgroundColor3"] = Color3.fromRGB(23, 25, 31)
UI["36"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["36"]["Size"] = UDim2.new(1, 0, 0.237, 0)
UI["36"]["Position"] = UDim2.new(0.5, 0, 1.117, 0)
UI["36"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["36"]["Name"] = [[Filler4]]
UI["36"]["BackgroundTransparency"] = 0.45

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.Filler3 \\ --
UI["37"] = Instance.new("Frame", UI["10"])
UI["37"]["BorderSizePixel"] = 0
UI["37"]["BackgroundColor3"] = Color3.fromRGB(23, 25, 31)
UI["37"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["37"]["Size"] = UDim2.new(1, 0, 0.237, 0)
UI["37"]["Position"] = UDim2.new(0.5, 0, -0.117, 0)
UI["37"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["37"]["Name"] = [[Filler3]]
UI["37"]["BackgroundTransparency"] = 0.45

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.Filler2 \\ --
UI["38"] = Instance.new("Frame", UI["10"])
UI["38"]["ZIndex"] = 2
UI["38"]["BorderSizePixel"] = 0
UI["38"]["BackgroundColor3"] = Color3.fromRGB(23, 25, 31)
UI["38"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["38"]["Size"] = UDim2.new(0.19, 0, 1, 0)
UI["38"]["Position"] = UDim2.new(-0.09384, 0, 0.5, 0)
UI["38"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["38"]["Name"] = [[Filler2]]
UI["38"]["BackgroundTransparency"] = 0.45

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.Filler1 \\ --
UI["39"] = Instance.new("Frame", UI["10"])
UI["39"]["BorderSizePixel"] = 0
UI["39"]["BackgroundColor3"] = Color3.fromRGB(23, 25, 31)
UI["39"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["39"]["Size"] = UDim2.new(0.19015, 0, 1, 0)
UI["39"]["Position"] = UDim2.new(1.0947, 0, 0.5, 0)
UI["39"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["39"]["Name"] = [[Filler1]]
UI["39"]["BackgroundTransparency"] = 0.45

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar \\ --
UI["3a"] = Instance.new("Frame", UI["e"])
UI["3a"]["BorderSizePixel"] = 0
UI["3a"]["BackgroundColor3"] = Color3.fromRGB(22, 24, 27)
UI["3a"]["Size"] = UDim2.new(0.10703, 0, 0.97516, 0)
UI["3a"]["Position"] = UDim2.new(0, 0, 0.01207, 0)
UI["3a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["3a"]["Name"] = [[SideBar]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.LocalScript \\ --
UI["3b"] = Instance.new("LocalScript", UI["3a"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.PageScript \\ --
UI["3c"] = Instance.new("LocalScript", UI["3a"])
UI["3c"]["Name"] = [[PageScript]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.UIAspectRatioConstraint \\ --
UI["3d"] = Instance.new("UIAspectRatioConstraint", UI["3a"])
UI["3d"]["AspectRatio"] = 0.17738

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Frame \\ --
UI["3e"] = Instance.new("Frame", UI["3a"])
UI["3e"]["BorderSizePixel"] = 0
UI["3e"]["BackgroundColor3"] = Color3.fromRGB(106, 144, 244)
UI["3e"]["Size"] = UDim2.new(0.57547, 0, 0.10194, 0)
UI["3e"]["Position"] = UDim2.new(0.20755, 0, 0.03828, 0)
UI["3e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["3e"]["BackgroundTransparency"] = 1

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Frame.UICorner \\ --
UI["3f"] = Instance.new("UICorner", UI["3e"])
UI["3f"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Frame.ImageLabel \\ --
UI["40"] = Instance.new("ImageLabel", UI["3e"])
UI["40"]["BorderSizePixel"] = 0
UI["40"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["40"]["ScaleType"] = Enum.ScaleType.Fit
UI["40"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["40"]["Image"] = [[rbxassetid://76793970636872]]
UI["40"]["Size"] = UDim2.new(0.7079, 0, 0.7081, 0)
UI["40"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["40"]["BackgroundTransparency"] = 1
UI["40"]["Rotation"] = 45
UI["40"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Frame.TextLabel \\ --
UI["41"] = Instance.new("TextLabel", UI["3e"])
UI["41"]["TextWrapped"] = true
UI["41"]["BorderSizePixel"] = 0
UI["41"]["TextYAlignment"] = Enum.TextYAlignment.Top
UI["41"]["TextScaled"] = true
UI["41"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["41"]["TextSize"] = 14
UI["41"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["41"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["41"]["BackgroundTransparency"] = 1
UI["41"]["RichText"] = true
UI["41"]["Size"] = UDim2.new(2.28252, 0, 0.44262, 0)
UI["41"]["Visible"] = false
UI["41"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["41"]["Text"] = [[FLUXUS]]
UI["41"]["Position"] = UDim2.new(1.24507, 0, 0.27869, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Indicator \\ --
UI["42"] = Instance.new("Frame", UI["3a"])
UI["42"]["BorderSizePixel"] = 0
UI["42"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["42"]["Size"] = UDim2.new(0.1104, 0, 0.03509, 0)
UI["42"]["Position"] = UDim2.new(-0.065, 0, 0.285, 0)
UI["42"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["42"]["Name"] = [[Indicator]]
UI["42"]["BackgroundTransparency"] = 1

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Indicator.Fill \\ --
UI["43"] = Instance.new("Frame", UI["42"])
UI["43"]["BorderSizePixel"] = 0
UI["43"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["43"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["43"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["43"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["43"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["43"]["Name"] = [[Fill]]
UI["43"]["BackgroundTransparency"] = 0.2

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.Indicator.Fill.UICorner \\ --
UI["44"] = Instance.new("UICorner", UI["43"])
UI["44"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.HomeButton \\ --
UI["45"] = Instance.new("TextButton", UI["3a"])
UI["45"]["BorderSizePixel"] = 0
UI["45"]["TextSize"] = 14
UI["45"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["45"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["45"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["45"]["ZIndex"] = 2
UI["45"]["Size"] = UDim2.new(0.57547, 0, 0.10194, 0)
UI["45"]["BackgroundTransparency"] = 0.999
UI["45"]["Name"] = [[HomeButton]]
UI["45"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["45"]["Text"] = [[]]
UI["45"]["Position"] = UDim2.new(0.20755, 0, 0.25234, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.HomeButton.Frame \\ --
UI["46"] = Instance.new("TextButton", UI["45"])
UI["46"]["BorderSizePixel"] = 0
UI["46"]["AutoButtonColor"] = false
UI["46"]["TextSize"] = 14
UI["46"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["46"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["46"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["46"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["46"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["46"]["Name"] = [[Frame]]
UI["46"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["46"]["Text"] = [[]]
UI["46"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.HomeButton.Frame.Tween \\ --
UI["47"] = Instance.new("LocalScript", UI["46"])
UI["47"]["Name"] = [[Tween]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.HomeButton.Frame.ImageLabel \\ --
UI["48"] = Instance.new("ImageLabel", UI["46"])
UI["48"]["BorderSizePixel"] = 0
UI["48"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["48"]["ScaleType"] = Enum.ScaleType.Fit
UI["48"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["48"]["Image"] = [[rbxassetid://91669405653032]]
UI["48"]["Size"] = UDim2.new(0.48, 0, 0.48, 0)
UI["48"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["48"]["BackgroundTransparency"] = 1
UI["48"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.HomeButton.Frame.UICorner \\ --
UI["49"] = Instance.new("UICorner", UI["46"])
UI["49"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.CloseButton \\ --
UI["4a"] = Instance.new("TextButton", UI["3a"])
UI["4a"]["BorderSizePixel"] = 0
UI["4a"]["TextSize"] = 14
UI["4a"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["4a"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["4a"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["4a"]["ZIndex"] = 2
UI["4a"]["Size"] = UDim2.new(0.57547, 0, 0.10194, 0)
UI["4a"]["BackgroundTransparency"] = 0.999
UI["4a"]["Name"] = [[CloseButton]]
UI["4a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["4a"]["Text"] = [[]]
UI["4a"]["Position"] = UDim2.new(0.20755, 0, 0.86314, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.CloseButton.Frame \\ --
UI["4b"] = Instance.new("TextButton", UI["4a"])
UI["4b"]["BorderSizePixel"] = 0
UI["4b"]["AutoButtonColor"] = false
UI["4b"]["TextSize"] = 14
UI["4b"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["4b"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["4b"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["4b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["4b"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["4b"]["Name"] = [[Frame]]
UI["4b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["4b"]["Text"] = [[]]
UI["4b"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.CloseButton.Frame.Tween \\ --
UI["4c"] = Instance.new("LocalScript", UI["4b"])
UI["4c"]["Name"] = [[Tween]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.CloseButton.Frame.UICorner \\ --
UI["4d"] = Instance.new("UICorner", UI["4b"])
UI["4d"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.CloseButton.Frame.ImageLabel \\ --
UI["4e"] = Instance.new("ImageLabel", UI["4b"])
UI["4e"]["BorderSizePixel"] = 0
UI["4e"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["4e"]["ScaleType"] = Enum.ScaleType.Fit
UI["4e"]["Image"] = [[rbxassetid://103740833279681]]
UI["4e"]["Size"] = UDim2.new(0.44262, 0, 0.44262, 0)
UI["4e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["4e"]["BackgroundTransparency"] = 1
UI["4e"]["Position"] = UDim2.new(0.27869, 0, 0.27869, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.EditorButton \\ --
UI["4f"] = Instance.new("TextButton", UI["3a"])
UI["4f"]["BorderSizePixel"] = 0
UI["4f"]["TextSize"] = 14
UI["4f"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["4f"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["4f"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["4f"]["ZIndex"] = 2
UI["4f"]["Size"] = UDim2.new(0.57547, 0, 0.10194, 0)
UI["4f"]["BackgroundTransparency"] = 0.999
UI["4f"]["Name"] = [[EditorButton]]
UI["4f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["4f"]["Text"] = [[]]
UI["4f"]["Position"] = UDim2.new(0.20755, 0, 0.39625, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.EditorButton.Frame \\ --
UI["50"] = Instance.new("TextButton", UI["4f"])
UI["50"]["BorderSizePixel"] = 0
UI["50"]["AutoButtonColor"] = false
UI["50"]["TextSize"] = 14
UI["50"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["50"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["50"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["50"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["50"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["50"]["Name"] = [[Frame]]
UI["50"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["50"]["Text"] = [[]]
UI["50"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.EditorButton.Frame.Tween \\ --
UI["51"] = Instance.new("LocalScript", UI["50"])
UI["51"]["Name"] = [[Tween]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.EditorButton.Frame.UICorner \\ --
UI["52"] = Instance.new("UICorner", UI["50"])
UI["52"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.EditorButton.Frame.ImageLabel \\ --
UI["53"] = Instance.new("ImageLabel", UI["50"])
UI["53"]["ZIndex"] = 0
UI["53"]["BorderSizePixel"] = 0
UI["53"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["53"]["ScaleType"] = Enum.ScaleType.Fit
UI["53"]["ImageColor3"] = Color3.fromRGB(133, 139, 175)
UI["53"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["53"]["Image"] = [[rbxassetid://88897453061768]]
UI["53"]["Size"] = UDim2.new(0.48, 0, 0.48, 0)
UI["53"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["53"]["BackgroundTransparency"] = 1
UI["53"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.SettingsButton \\ --
UI["54"] = Instance.new("TextButton", UI["3a"])
UI["54"]["BorderSizePixel"] = 0
UI["54"]["AutoButtonColor"] = false
UI["54"]["TextSize"] = 14
UI["54"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["54"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["54"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["54"]["ZIndex"] = 2
UI["54"]["Size"] = UDim2.new(0.57547, 0, 0.10194, 0)
UI["54"]["BackgroundTransparency"] = 0.999
UI["54"]["Name"] = [[SettingsButton]]
UI["54"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["54"]["Text"] = [[]]
UI["54"]["Position"] = UDim2.new(0.19811, 0, 0.54017, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.SettingsButton.Frame \\ --
UI["55"] = Instance.new("TextButton", UI["54"])
UI["55"]["BorderSizePixel"] = 0
UI["55"]["AutoButtonColor"] = false
UI["55"]["TextSize"] = 14
UI["55"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["55"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["55"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["55"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["55"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["55"]["Name"] = [[Frame]]
UI["55"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["55"]["Text"] = [[]]
UI["55"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.SettingsButton.Frame.Tween \\ --
UI["56"] = Instance.new("LocalScript", UI["55"])
UI["56"]["Name"] = [[Tween]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.SettingsButton.Frame.UICorner \\ --
UI["57"] = Instance.new("UICorner", UI["55"])
UI["57"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.SettingsButton.Frame.ImageLabel \\ --
UI["58"] = Instance.new("ImageLabel", UI["55"])
UI["58"]["BorderSizePixel"] = 0
UI["58"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["58"]["ScaleType"] = Enum.ScaleType.Fit
UI["58"]["ImageColor3"] = Color3.fromRGB(133, 139, 175)
UI["58"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["58"]["Image"] = [[rbxassetid://99360822375725]]
UI["58"]["Size"] = UDim2.new(0.48, 0, 0.48, 0)
UI["58"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["58"]["BackgroundTransparency"] = 1
UI["58"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window \\ --
UI["59"] = Instance.new("Frame", UI["e"])
UI["59"]["ZIndex"] = 2
UI["59"]["BorderSizePixel"] = 0
UI["59"]["BackgroundColor3"] = Color3.fromRGB(32, 34, 43)
UI["59"]["Size"] = UDim2.new(0.89257, 0, 0.82086, 0)
UI["59"]["Position"] = UDim2.new(0.10703, 0, 0.17848, 0)
UI["59"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["59"]["Name"] = [[Window]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.UICorner \\ --
UI["5a"] = Instance.new("UICorner", UI["59"])
UI["5a"]["CornerRadius"] = UDim.new(0.08, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Filler \\ --
UI["5b"] = Instance.new("Frame", UI["59"])
UI["5b"]["BorderSizePixel"] = 0
UI["5b"]["BackgroundColor3"] = Color3.fromRGB(32, 34, 43)
UI["5b"]["Size"] = UDim2.new(0.10097, 0, 0.16711, 0)
UI["5b"]["Position"] = UDim2.new(0, 0, 0.83205, 0)
UI["5b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["5b"]["Name"] = [[Filler]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Filler \\ --
UI["5c"] = Instance.new("Frame", UI["59"])
UI["5c"]["BorderSizePixel"] = 0
UI["5c"]["BackgroundColor3"] = Color3.fromRGB(32, 34, 43)
UI["5c"]["Size"] = UDim2.new(0.10097, 0, 0.16711, 0)
UI["5c"]["Position"] = UDim2.new(0.8989, 0, 0, 0)
UI["5c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["5c"]["Name"] = [[Filler]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Filler \\ --
UI["5d"] = Instance.new("Frame", UI["59"])
UI["5d"]["BorderSizePixel"] = 0
UI["5d"]["BackgroundColor3"] = Color3.fromRGB(32, 34, 43)
UI["5d"]["Size"] = UDim2.new(0.10097, 0, 0.16711, 0)
UI["5d"]["Position"] = UDim2.new(0.8989, 0, 0.83267, 0)
UI["5d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["5d"]["Name"] = [[Filler]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home \\ --
UI["5e"] = Instance.new("Frame", UI["59"])
UI["5e"]["BorderSizePixel"] = 0
UI["5e"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["5e"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["5e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["5e"]["Name"] = [[Home]]
UI["5e"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets \\ --
UI["5f"] = Instance.new("Frame", UI["5e"])
UI["5f"]["BorderSizePixel"] = 0
UI["5f"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["5f"]["Size"] = UDim2.new(0.36579, 0, 0.54839, 0)
UI["5f"]["Position"] = UDim2.new(0.03534, 0, 0.38951, 0)
UI["5f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["5f"]["Name"] = [[QuickWidgets]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.UICorner \\ --
UI["60"] = Instance.new("UICorner", UI["5f"])
UI["60"]["CornerRadius"] = UDim.new(0.1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.TextLabel \\ --
UI["61"] = Instance.new("TextLabel", UI["5f"])
UI["61"]["TextWrapped"] = true
UI["61"]["BorderSizePixel"] = 0
UI["61"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["61"]["TextScaled"] = true
UI["61"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["61"]["TextSize"] = 14
UI["61"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["61"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["61"]["BackgroundTransparency"] = 1
UI["61"]["RichText"] = true
UI["61"]["Size"] = UDim2.new(0.862, 0, 0.11955, 0)
UI["61"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["61"]["Text"] = [[Quick actions let you quickly <font color="rgb(105, 143, 243)">run</font> your <font color="rgb(105, 143, 243)">clipboard</font> or a <font color="rgb(105, 143, 243)">recent script</font>,]]
UI["61"]["Position"] = UDim2.new(0.069, 0, 0.21413, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.TextLabel \\ --
UI["62"] = Instance.new("TextLabel", UI["5f"])
UI["62"]["TextWrapped"] = true
UI["62"]["BorderSizePixel"] = 0
UI["62"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["62"]["TextScaled"] = true
UI["62"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["62"]["TextSize"] = 14
UI["62"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["62"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["62"]["BackgroundTransparency"] = 1
UI["62"]["Size"] = UDim2.new(0.4204, 0, 0.07337, 0)
UI["62"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["62"]["Text"] = [[Quick Actions,]]
UI["62"]["Position"] = UDim2.new(0.06943, 0, 0.08027, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.ImageLabel \\ --
UI["63"] = Instance.new("ImageLabel", UI["5f"])
UI["63"]["BorderSizePixel"] = 0
UI["63"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["63"]["ScaleType"] = Enum.ScaleType.Fit
UI["63"]["Image"] = [[rbxassetid://72042062308859]]
UI["63"]["Size"] = UDim2.new(0.05923, 0, 0.06946, 0)
UI["63"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["63"]["BackgroundTransparency"] = 1
UI["63"]["Position"] = UDim2.new(0.86903, 0, 0.09143, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.CanvasGroup \\ --
UI["64"] = Instance.new("CanvasGroup", UI["5f"])
UI["64"]["ZIndex"] = 2
UI["64"]["BorderSizePixel"] = 0
UI["64"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["64"]["Size"] = UDim2.new(1, 0, 0.47763, 0)
UI["64"]["Position"] = UDim2.new(-0, 0, 0.46402, 0)
UI["64"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.CanvasGroup.UIGradient \\ --
UI["65"] = Instance.new("UIGradient", UI["64"])
UI["65"]["Rotation"] = -90
UI["65"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.547, 0.38125),NumberSequenceKeypoint.new(0.999, 1),NumberSequenceKeypoint.new(1.000, 0)}
UI["65"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(21, 23, 27)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(21, 23, 27))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.CanvasGroup.UICorner \\ --
UI["66"] = Instance.new("UICorner", UI["64"])
UI["66"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.CodeContainer \\ --
UI["67"] = Instance.new("ScrollingFrame", UI["5f"])
UI["67"]["Active"] = true
UI["67"]["ZIndex"] = 0
UI["67"]["BorderSizePixel"] = 0
UI["67"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["67"]["Name"] = [[CodeContainer]]
UI["67"]["Size"] = UDim2.new(0.86157, 0, 0.50027, 0)
UI["67"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["67"]["Position"] = UDim2.new(0.069, 0, 0.416, 0)
UI["67"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["67"]["ScrollBarThickness"] = 0
UI["67"]["BackgroundTransparency"] = 1

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.CodeContainer.TextLabel \\ --
UI["68"] = Instance.new("TextLabel", UI["67"])
UI["68"]["TextWrapped"] = true
UI["68"]["ZIndex"] = 0
UI["68"]["BorderSizePixel"] = 0
UI["68"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["68"]["TextYAlignment"] = Enum.TextYAlignment.Top
UI["68"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["68"]["TextSize"] = 17
UI["68"]["FontFace"] = Font.new([[rbxasset://fonts/families/RobotoMono.json]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["68"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["68"]["BackgroundTransparency"] = 1
UI["68"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["68"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["68"]["Text"] = [[local x=0 local y=10 local z=5 local w=2 local a=1 local b=3 local function u() x=x+1 if x>=y then x=0 end end local function v() z=z-1 if z<=0 then z=5 end end local function r() w=w*2 if w>16 then w=2 end end local function s() a=a+b if a>10 then a=1 end end local function t() for i=1,y do u() v() r() s() end end t()
]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.RunButton \\ --
UI["69"] = Instance.new("TextButton", UI["5f"])
UI["69"]["BorderSizePixel"] = 0
UI["69"]["TextSize"] = 14
UI["69"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["69"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["69"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["69"]["ZIndex"] = 2
UI["69"]["Size"] = UDim2.new(0.1447, 0, 0.16916, 0)
UI["69"]["Name"] = [[RunButton]]
UI["69"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["69"]["Text"] = [[]]
UI["69"]["Position"] = UDim2.new(0.78205, 0, 0.74711, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.RunButton.LocalScript \\ --
UI["6a"] = Instance.new("LocalScript", UI["69"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.RunButton.ImageLabel \\ --
UI["6b"] = Instance.new("ImageLabel", UI["69"])
UI["6b"]["BorderSizePixel"] = 0
UI["6b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["6b"]["ScaleType"] = Enum.ScaleType.Fit
UI["6b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["6b"]["Image"] = [[rbxassetid://110351064802458]]
UI["6b"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["6b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["6b"]["BackgroundTransparency"] = 1
UI["6b"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.RunButton.UICorner \\ --
UI["6c"] = Instance.new("UICorner", UI["69"])
UI["6c"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.PasteButton \\ --
UI["6d"] = Instance.new("TextButton", UI["5f"])
UI["6d"]["BorderSizePixel"] = 0
UI["6d"]["TextSize"] = 14
UI["6d"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["6d"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["6d"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["6d"]["ZIndex"] = 2
UI["6d"]["Size"] = UDim2.new(0.1447, 0, 0.16916, 0)
UI["6d"]["Name"] = [[PasteButton]]
UI["6d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["6d"]["Text"] = [[]]
UI["6d"]["Position"] = UDim2.new(0.59031, 0, 0.74711, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.PasteButton.LocalScript \\ --
UI["6e"] = Instance.new("LocalScript", UI["6d"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.PasteButton.UICorner \\ --
UI["6f"] = Instance.new("UICorner", UI["6d"])
UI["6f"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.PasteButton.ImageLabel \\ --
UI["70"] = Instance.new("ImageLabel", UI["6d"])
UI["70"]["BorderSizePixel"] = 0
UI["70"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["70"]["ScaleType"] = Enum.ScaleType.Fit
UI["70"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["70"]["Image"] = [[rbxassetid://129221218163002]]
UI["70"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["70"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["70"]["BackgroundTransparency"] = 1
UI["70"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget \\ --
UI["71"] = Instance.new("Frame", UI["5e"])
UI["71"]["BorderSizePixel"] = 0
UI["71"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["71"]["Size"] = UDim2.new(0.36579, 0, 0.27306, 0)
UI["71"]["Position"] = UDim2.new(0.03534, 0, 0.06359, 0)
UI["71"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["71"]["Name"] = [[KeyWidget]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.UICorner \\ --
UI["72"] = Instance.new("UICorner", UI["71"])
UI["72"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.TextLabel \\ --
UI["73"] = Instance.new("TextLabel", UI["71"])
UI["73"]["TextWrapped"] = true
UI["73"]["BorderSizePixel"] = 0
UI["73"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["73"]["TextScaled"] = true
UI["73"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["73"]["TextSize"] = 14
UI["73"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["73"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["73"]["BackgroundTransparency"] = 1
UI["73"]["Size"] = UDim2.new(0.24722, 0, 0.14923, 0)
UI["73"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["73"]["Text"] = [[Your Key,]]
UI["73"]["Position"] = UDim2.new(0.06943, 0, 0.16739, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.ImageLabel \\ --
UI["74"] = Instance.new("ImageLabel", UI["71"])
UI["74"]["BorderSizePixel"] = 0
UI["74"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["74"]["ScaleType"] = Enum.ScaleType.Fit
UI["74"]["Image"] = [[rbxassetid://90309777103099]]
UI["74"]["Size"] = UDim2.new(0.05923, 0, 0.14128, 0)
UI["74"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["74"]["BackgroundTransparency"] = 1
UI["74"]["Position"] = UDim2.new(0.86903, 0, 0.17534, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.ImageLabel \\ --
UI["75"] = Instance.new("ImageLabel", UI["71"])
UI["75"]["BorderSizePixel"] = 0
UI["75"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["75"]["ScaleType"] = Enum.ScaleType.Crop
UI["75"]["Image"] = [[rbxassetid://105334603868078]]
UI["75"]["Size"] = UDim2.new(0.86128, 0, 0.16711, 0)
UI["75"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["75"]["Position"] = UDim2.new(0.06943, 0, 0.63316, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.ImageLabel.UICorner \\ --
UI["76"] = Instance.new("UICorner", UI["75"])
UI["76"]["CornerRadius"] = UDim.new(0.4, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.ImageLabel.UIGradient \\ --
UI["77"] = Instance.new("UIGradient", UI["75"])
UI["77"]["Rotation"] = -50
UI["77"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0.35),NumberSequenceKeypoint.new(1.000, 0.35)}
UI["77"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(106, 144, 244)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(106, 144, 244))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.TextLabel \\ --
UI["78"] = Instance.new("TextLabel", UI["71"])
UI["78"]["TextWrapped"] = true
UI["78"]["BorderSizePixel"] = 0
UI["78"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["78"]["TextScaled"] = true
UI["78"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["78"]["TextSize"] = 14
UI["78"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["78"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["78"]["BackgroundTransparency"] = 1
UI["78"]["RichText"] = true
UI["78"]["Size"] = UDim2.new(0.74922, 0, 0.19246, 0)
UI["78"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["78"]["Text"] = [[Your key currently has <font color="rgb(105, 143, 243)">24 hours</font> left,]]
UI["78"]["Position"] = UDim2.new(0.069, 0, 0.365, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.KeyWidget.TextLabel \\ --
UI["79"] = Instance.new("TextLabel", UI["71"])
UI["79"]["TextWrapped"] = true
UI["79"]["BorderSizePixel"] = 0
UI["79"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["79"]["TextScaled"] = true
UI["79"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["79"]["TextSize"] = 14
UI["79"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["79"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["79"]["BackgroundTransparency"] = 1
UI["79"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["79"]["Size"] = UDim2.new(0.12278, 0, 0.14923, 0)
UI["79"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["79"]["Text"] = [[100%]]
UI["79"]["Position"] = UDim2.new(0.5, 0, 0.71105, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget \\ --
UI["7a"] = Instance.new("Frame", UI["5e"])
UI["7a"]["BorderSizePixel"] = 0
UI["7a"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["7a"]["Size"] = UDim2.new(0.53095, 0, 0.31586, 0)
UI["7a"]["Position"] = UDim2.new(0.435, 0, 0.62, 0)
UI["7a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["7a"]["Name"] = [[InviteWidget]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.UICorner \\ --
UI["7b"] = Instance.new("UICorner", UI["7a"])
UI["7b"]["CornerRadius"] = UDim.new(0.15, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.TextLabel \\ --
UI["7c"] = Instance.new("TextLabel", UI["7a"])
UI["7c"]["TextWrapped"] = true
UI["7c"]["BorderSizePixel"] = 0
UI["7c"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["7c"]["TextScaled"] = true
UI["7c"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["7c"]["TextSize"] = 14
UI["7c"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["7c"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["7c"]["BackgroundTransparency"] = 1
UI["7c"]["Size"] = UDim2.new(0.2784, 0, 0.1339, 0)
UI["7c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["7c"]["Text"] = [[You're Invited,]]
UI["7c"]["Position"] = UDim2.new(0.04561, 0, 0.13375, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.ImageLabel \\ --
UI["7d"] = Instance.new("ImageLabel", UI["7a"])
UI["7d"]["BorderSizePixel"] = 0
UI["7d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["7d"]["ScaleType"] = Enum.ScaleType.Fit
UI["7d"]["Image"] = [[rbxassetid://74865617157095]]
UI["7d"]["Size"] = UDim2.new(0.04067, 0, 0.12676, 0)
UI["7d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["7d"]["BackgroundTransparency"] = 1
UI["7d"]["Position"] = UDim2.new(0.91, 0, 0.142, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.JoinButton \\ --
UI["7e"] = Instance.new("TextButton", UI["7a"])
UI["7e"]["BorderSizePixel"] = 0
UI["7e"]["TextSize"] = 14
UI["7e"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["7e"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["7e"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["7e"]["ZIndex"] = 2
UI["7e"]["Size"] = UDim2.new(0.0997, 0, 0.29046, 0)
UI["7e"]["Name"] = [[JoinButton]]
UI["7e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["7e"]["Text"] = [[]]
UI["7e"]["Position"] = UDim2.new(0.84927, 0, 0.57061, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.JoinButton.LocalScript \\ --
UI["7f"] = Instance.new("LocalScript", UI["7e"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.JoinButton.ImageLabel \\ --
UI["80"] = Instance.new("ImageLabel", UI["7e"])
UI["80"]["BorderSizePixel"] = 0
UI["80"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["80"]["ScaleType"] = Enum.ScaleType.Fit
UI["80"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["80"]["Image"] = [[rbxassetid://130248739020723]]
UI["80"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["80"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["80"]["BackgroundTransparency"] = 1
UI["80"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.JoinButton.UICorner \\ --
UI["81"] = Instance.new("UICorner", UI["7e"])
UI["81"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.NextButton \\ --
UI["82"] = Instance.new("TextButton", UI["7a"])
UI["82"]["BorderSizePixel"] = 0
UI["82"]["TextSize"] = 14
UI["82"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["82"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["82"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["82"]["ZIndex"] = 2
UI["82"]["Size"] = UDim2.new(0.0997, 0, 0.29046, 0)
UI["82"]["Name"] = [[NextButton]]
UI["82"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["82"]["Text"] = [[]]
UI["82"]["Position"] = UDim2.new(0.71716, 0, 0.57061, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.NextButton.LocalScript \\ --
UI["83"] = Instance.new("LocalScript", UI["82"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.NextButton.ImageLabel \\ --
UI["84"] = Instance.new("ImageLabel", UI["82"])
UI["84"]["BorderSizePixel"] = 0
UI["84"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["84"]["ScaleType"] = Enum.ScaleType.Fit
UI["84"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["84"]["Image"] = [[rbxassetid://133507906299380]]
UI["84"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["84"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["84"]["BackgroundTransparency"] = 1
UI["84"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.NextButton.UICorner \\ --
UI["85"] = Instance.new("UICorner", UI["82"])
UI["85"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.AdButton \\ --
UI["86"] = Instance.new("TextButton", UI["7a"])
UI["86"]["BorderSizePixel"] = 0
UI["86"]["TextSize"] = 14
UI["86"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["86"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["86"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["86"]["ZIndex"] = 2
UI["86"]["Size"] = UDim2.new(0.0997, 0, 0.29046, 0)
UI["86"]["Name"] = [[AdButton]]
UI["86"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["86"]["Text"] = [[]]
UI["86"]["Position"] = UDim2.new(0.046, 0, 0.571, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.AdButton.ImageLabel \\ --
UI["87"] = Instance.new("ImageLabel", UI["86"])
UI["87"]["BorderSizePixel"] = 0
UI["87"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["87"]["ScaleType"] = Enum.ScaleType.Fit
UI["87"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["87"]["Image"] = [[rbxassetid://96074466346855]]
UI["87"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["87"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["87"]["BackgroundTransparency"] = 1
UI["87"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.AdButton.UICorner \\ --
UI["88"] = Instance.new("UICorner", UI["86"])
UI["88"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.TextLabel \\ --
UI["89"] = Instance.new("TextLabel", UI["7a"])
UI["89"]["TextWrapped"] = true
UI["89"]["BorderSizePixel"] = 0
UI["89"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["89"]["TextScaled"] = true
UI["89"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["89"]["TextSize"] = 14
UI["89"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["89"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["89"]["BackgroundTransparency"] = 1
UI["89"]["RichText"] = true
UI["89"]["Size"] = UDim2.new(0.81, 0, 0.166, 0)
UI["89"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["89"]["Text"] = [[You've been <font color="rgb(105, 143, 243)">invited</font> to join <font color="rgb(105, 143, 243)">this community</font> by FluxusZ,]]
UI["89"]["Position"] = UDim2.new(0.043, 0, 0.325, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.TextHolderName \\ --
UI["8a"] = Instance.new("ScrollingFrame", UI["7a"])
UI["8a"]["Active"] = true
UI["8a"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["8a"]["ZIndex"] = 3
UI["8a"]["BorderSizePixel"] = 0
UI["8a"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["8a"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["8a"]["Name"] = [[TextHolderName]]
UI["8a"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["8a"]["Size"] = UDim2.new(0.43043, 0, 0.11818, 0)
UI["8a"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["8a"]["Position"] = UDim2.new(0.40288, 0, 0.6696, 0)
UI["8a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["8a"]["ScrollBarThickness"] = 0
UI["8a"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.TextHolderName.TextLabel \\ --
UI["8b"] = Instance.new("TextLabel", UI["8a"])
UI["8b"]["TextWrapped"] = true
UI["8b"]["BorderSizePixel"] = 0
UI["8b"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["8b"]["TextTransparency"] = 0.08
UI["8b"]["TextScaled"] = true
UI["8b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["8b"]["TextSize"] = 14
UI["8b"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.ExtraBold, Enum.FontStyle.Normal)
UI["8b"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["8b"]["BackgroundTransparency"] = 1
UI["8b"]["Size"] = UDim2.new(0.08, 0, 0.115, 0)
UI["8b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["8b"]["Text"] = [[FLUXUSZ'S COMMUNITY]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.TextHolderTag \\ --
UI["8c"] = Instance.new("ScrollingFrame", UI["7a"])
UI["8c"]["Active"] = true
UI["8c"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["8c"]["ZIndex"] = 3
UI["8c"]["BorderSizePixel"] = 0
UI["8c"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["8c"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["8c"]["Name"] = [[TextHolderTag]]
UI["8c"]["Size"] = UDim2.new(0.252, 0, 0.078, 0)
UI["8c"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["8c"]["Position"] = UDim2.new(0.188, 0, 0.729, 0)
UI["8c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["8c"]["ScrollBarThickness"] = 0
UI["8c"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.TextHolderTag.TextLabel \\ --
UI["8d"] = Instance.new("TextLabel", UI["8c"])
UI["8d"]["TextWrapped"] = true
UI["8d"]["BorderSizePixel"] = 0
UI["8d"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["8d"]["TextTransparency"] = 0.08
UI["8d"]["TextScaled"] = true
UI["8d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["8d"]["TextSize"] = 14
UI["8d"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.ExtraBold, Enum.FontStyle.Normal)
UI["8d"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["8d"]["BackgroundTransparency"] = 1
UI["8d"]["Size"] = UDim2.new(0.08, 0, 0.082, 0)
UI["8d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["8d"]["Text"] = [[Roblox, Freemium]]
UI["8d"]["Position"] = UDim2.new(-0.00022, 0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget \\ --
UI["8e"] = Instance.new("Frame", UI["5e"])
UI["8e"]["BorderSizePixel"] = 0
UI["8e"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["8e"]["Size"] = UDim2.new(0.53133, 0, 0.51076, 0)
UI["8e"]["Position"] = UDim2.new(0.43466, 0, 0.06174, 0)
UI["8e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["8e"]["Name"] = [[TipsWidget]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget.UICorner \\ --
UI["8f"] = Instance.new("UICorner", UI["8e"])
UI["8f"]["CornerRadius"] = UDim.new(0.1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget.TextLabel \\ --
UI["90"] = Instance.new("TextLabel", UI["8e"])
UI["90"]["TextWrapped"] = true
UI["90"]["BorderSizePixel"] = 0
UI["90"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["90"]["TextScaled"] = true
UI["90"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["90"]["TextSize"] = 14
UI["90"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["90"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["90"]["BackgroundTransparency"] = 1
UI["90"]["RichText"] = true
UI["90"]["Size"] = UDim2.new(0.77096, 0, 0.10052, 0)
UI["90"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["90"]["Text"] = [[You can press the <font color="rgb(105, 143, 243)">X icon</font>, to close the User Interface,]]
UI["90"]["Position"] = UDim2.new(0.04597, 0, 0.19633, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget.TextLabel \\ --
UI["91"] = Instance.new("TextLabel", UI["8e"])
UI["91"]["TextWrapped"] = true
UI["91"]["BorderSizePixel"] = 0
UI["91"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["91"]["TextScaled"] = true
UI["91"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["91"]["TextSize"] = 14
UI["91"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["91"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["91"]["BackgroundTransparency"] = 1
UI["91"]["Size"] = UDim2.new(0.20648, 0, 0.07794, 0)
UI["91"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["91"]["Text"] = [[Quick Tips,]]
UI["91"]["Position"] = UDim2.new(0.04626, 0, 0.08515, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget.ImageLabel \\ --
UI["92"] = Instance.new("ImageLabel", UI["8e"])
UI["92"]["BorderSizePixel"] = 0
UI["92"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["92"]["ScaleType"] = Enum.ScaleType.Fit
UI["92"]["Image"] = [[rbxassetid://102052067088007]]
UI["92"]["Size"] = UDim2.new(0.04059, 0, 0.07379, 0)
UI["92"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["92"]["BackgroundTransparency"] = 1
UI["92"]["Position"] = UDim2.new(0.91, 0, 0.089, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget.ImageLabel \\ --
UI["93"] = Instance.new("ImageLabel", UI["8e"])
UI["93"]["BorderSizePixel"] = 0
UI["93"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["93"]["ScaleType"] = Enum.ScaleType.Crop
UI["93"]["Image"] = [[rbxassetid://85844859038779]]
UI["93"]["Size"] = UDim2.new(0.90485, 0, 0.57086, 0)
UI["93"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["93"]["BackgroundTransparency"] = 1
UI["93"]["Position"] = UDim2.new(0.04579, 0, 0.3388, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.TipsWidget.ImageLabel.UICorner \\ --
UI["94"] = Instance.new("UICorner", UI["93"])
UI["94"]["CornerRadius"] = UDim.new(0.1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Editor \\ --
UI["95"] = Instance.new("Frame", UI["59"])
UI["95"]["Visible"] = false
UI["95"]["BorderSizePixel"] = 0
UI["95"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["95"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["95"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["95"]["Name"] = [[Editor]]
UI["95"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.ImageLabel \\ --
UI["10f"] = Instance.new("ImageLabel", UI["59"])
UI["10f"]["BorderSizePixel"] = 0
UI["10f"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["10f"]["ScaleType"] = Enum.ScaleType.Crop
UI["10f"]["Image"] = [[rbxassetid://90351074153681]]
UI["10f"]["Size"] = UDim2.new(0.82638, 0, 0.5007, 0)
UI["10f"]["Visible"] = false
UI["10f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["10f"]["BackgroundTransparency"] = 1
UI["10f"]["Position"] = UDim2.new(0.18716, 0, -0.21661, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.ImageLabel.UICorner \\ --
UI["110"] = Instance.new("UICorner", UI["10f"])
UI["110"]["CornerRadius"] = UDim.new(0.1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings \\ --
UI["111"] = Instance.new("Frame", UI["59"])
UI["111"]["Visible"] = false
UI["111"]["BorderSizePixel"] = 0
UI["111"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["111"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["111"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["111"]["Name"] = [[Settings]]
UI["111"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow \\ --
UI["112"] = Instance.new("Frame", UI["111"])
UI["112"]["Visible"] = false
UI["112"]["Active"] = true
UI["112"]["ZIndex"] = 5
UI["112"]["BorderSizePixel"] = 0
UI["112"]["BackgroundColor3"] = Color3.fromRGB(22, 24, 27)
UI["112"]["Size"] = UDim2.new(1.19013, 0, 1.1322, 0)
UI["112"]["Position"] = UDim2.new(0, 0, -0.00072, 0)
UI["112"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["112"]["Name"] = [[InWindow]]
UI["112"]["BackgroundTransparency"] = 0.5

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.UICorner \\ --
UI["113"] = Instance.new("UICorner", UI["112"])
UI["113"]["CornerRadius"] = UDim.new(0.06, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget \\ --
UI["114"] = Instance.new("Frame", UI["112"])
UI["114"]["ZIndex"] = 5
UI["114"]["BorderSizePixel"] = 0
UI["114"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["114"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["114"]["Size"] = UDim2.new(0.78194, 0, 0.61652, 0)
UI["114"]["Position"] = UDim2.new(0.42, 0, 0.575, 0)
UI["114"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["114"]["Name"] = [[SearchWidget]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.UICorner \\ --
UI["115"] = Instance.new("UICorner", UI["114"])
UI["115"]["CornerRadius"] = UDim.new(0.09, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.RunButton \\ --
UI["116"] = Instance.new("TextButton", UI["114"])
UI["116"]["BorderSizePixel"] = 0
UI["116"]["TextSize"] = 14
UI["116"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["116"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["116"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["116"]["ZIndex"] = 3
UI["116"]["Size"] = UDim2.new(0.05697, 0, 0.13158, 0)
UI["116"]["Name"] = [[RunButton]]
UI["116"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["116"]["Text"] = [[]]
UI["116"]["Position"] = UDim2.new(0.90722, 0, 0.79175, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.RunButton.ImageLabel \\ --
UI["117"] = Instance.new("ImageLabel", UI["116"])
UI["117"]["BorderSizePixel"] = 0
UI["117"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["117"]["ScaleType"] = Enum.ScaleType.Fit
UI["117"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["117"]["Image"] = [[rbxassetid://86332328738313]]
UI["117"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["117"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["117"]["BackgroundTransparency"] = 1
UI["117"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.RunButton.UICorner \\ --
UI["118"] = Instance.new("UICorner", UI["116"])
UI["118"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.CloseButton \\ --
UI["119"] = Instance.new("TextButton", UI["114"])
UI["119"]["BorderSizePixel"] = 0
UI["119"]["TextSize"] = 14
UI["119"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["119"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["119"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["119"]["ZIndex"] = 3
UI["119"]["Size"] = UDim2.new(0.05697, 0, 0.13158, 0)
UI["119"]["Name"] = [[CloseButton]]
UI["119"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["119"]["Text"] = [[]]
UI["119"]["Position"] = UDim2.new(0.83222, 0, 0.79175, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.CloseButton.UICorner \\ --
UI["11a"] = Instance.new("UICorner", UI["119"])
UI["11a"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.CloseButton.ImageLabel \\ --
UI["11b"] = Instance.new("ImageLabel", UI["119"])
UI["11b"]["BorderSizePixel"] = 0
UI["11b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["11b"]["ScaleType"] = Enum.ScaleType.Fit
UI["11b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["11b"]["Image"] = [[rbxassetid://89281427981411]]
UI["11b"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["11b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["11b"]["BackgroundTransparency"] = 1
UI["11b"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FavoriteButton \\ --
UI["11c"] = Instance.new("TextButton", UI["114"])
UI["11c"]["BorderSizePixel"] = 0
UI["11c"]["TextSize"] = 14
UI["11c"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["11c"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["11c"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["11c"]["ZIndex"] = 3
UI["11c"]["Size"] = UDim2.new(0.05697, 0, 0.13158, 0)
UI["11c"]["Name"] = [[FavoriteButton]]
UI["11c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["11c"]["Text"] = [[]]
UI["11c"]["Position"] = UDim2.new(0.03566, 0, 0.79175, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FavoriteButton.ImageLabel \\ --
UI["11d"] = Instance.new("ImageLabel", UI["11c"])
UI["11d"]["BorderSizePixel"] = 0
UI["11d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["11d"]["ScaleType"] = Enum.ScaleType.Fit
UI["11d"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["11d"]["Image"] = [[rbxassetid://82062242798816]]
UI["11d"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["11d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["11d"]["BackgroundTransparency"] = 1
UI["11d"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FavoriteButton.UICorner \\ --
UI["11e"] = Instance.new("UICorner", UI["11c"])
UI["11e"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.Frame \\ --
UI["11f"] = Instance.new("Frame", UI["114"])
UI["11f"]["BorderSizePixel"] = 0
UI["11f"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["11f"]["Size"] = UDim2.new(1, 0, 0.34933, 0)
UI["11f"]["Position"] = UDim2.new(0, 0, 0.83554, 0)
UI["11f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.Frame \\ --
UI["120"] = Instance.new("Frame", UI["114"])
UI["120"]["ZIndex"] = 3
UI["120"]["BorderSizePixel"] = 0
UI["120"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["120"]["Size"] = UDim2.new(0.85319, 0, 0.13158, 0)
UI["120"]["Position"] = UDim2.new(0.036, 0, 0.08259, 0)
UI["120"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.Frame.UICorner \\ --
UI["121"] = Instance.new("UICorner", UI["120"])
UI["121"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.Frame.ImageLabel \\ --
UI["122"] = Instance.new("ImageLabel", UI["120"])
UI["122"]["BorderSizePixel"] = 0
UI["122"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["122"]["ScaleType"] = Enum.ScaleType.Fit
UI["122"]["ImageColor3"] = Color3.fromRGB(133, 139, 175)
UI["122"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["122"]["Image"] = [[rbxassetid://70982225992034]]
UI["122"]["Size"] = UDim2.new(0.03232, 0, 0.48624, 0)
UI["122"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["122"]["BackgroundTransparency"] = 1
UI["122"]["Position"] = UDim2.new(0.03245, 0, 0.48523, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.Frame.ScrollingFrame \\ --
UI["123"] = Instance.new("ScrollingFrame", UI["120"])
UI["123"]["Active"] = true
UI["123"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["123"]["BorderSizePixel"] = 0
UI["123"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["123"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["123"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["123"]["Size"] = UDim2.new(0.91781, 0, 0.468, 0)
UI["123"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["123"]["Position"] = UDim2.new(0.5244, 0, 0.498, 0)
UI["123"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["123"]["ScrollBarThickness"] = 0
UI["123"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.Frame.ScrollingFrame.TextBox \\ --
UI["124"] = Instance.new("TextBox", UI["123"])
UI["124"]["TextColor3"] = Color3.fromRGB(133, 139, 175)
UI["124"]["PlaceholderColor3"] = Color3.fromRGB(133, 139, 175)
UI["124"]["BorderSizePixel"] = 0
UI["124"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["124"]["TextWrapped"] = true
UI["124"]["TextSize"] = 14
UI["124"]["TextScaled"] = true
UI["124"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["124"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["124"]["PlaceholderText"] = [[Search for Extensions..]]
UI["124"]["Size"] = UDim2.new(1.42278, 0, 0.468, 0)
UI["124"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["124"]["Text"] = [[]]
UI["124"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton \\ --
UI["125"] = Instance.new("TextButton", UI["114"])
UI["125"]["BorderSizePixel"] = 0
UI["125"]["TextSize"] = 14
UI["125"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["125"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["125"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["125"]["ZIndex"] = 3
UI["125"]["Size"] = UDim2.new(0.05697, 0, 0.13158, 0)
UI["125"]["Name"] = [[FilterButton]]
UI["125"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["125"]["Text"] = [[]]
UI["125"]["Position"] = UDim2.new(0.90722, 0, 0.08259, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.ImageLabel \\ --
UI["126"] = Instance.new("ImageLabel", UI["125"])
UI["126"]["BorderSizePixel"] = 0
UI["126"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["126"]["ScaleType"] = Enum.ScaleType.Fit
UI["126"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["126"]["Image"] = [[rbxassetid://126639883525354]]
UI["126"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["126"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["126"]["BackgroundTransparency"] = 1
UI["126"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.UICorner \\ --
UI["127"] = Instance.new("UICorner", UI["125"])
UI["127"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter \\ --
UI["128"] = Instance.new("Frame", UI["125"])
UI["128"]["Visible"] = false
UI["128"]["ZIndex"] = 3
UI["128"]["BorderSizePixel"] = 0
UI["128"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["128"]["Size"] = UDim2.new(3.0143, 0, 1.44972, 0)
UI["128"]["Position"] = UDim2.new(-2.0143, 0, 1.47188, 0)
UI["128"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["128"]["Name"] = [[Filter]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.CanvasGroup \\ --
UI["129"] = Instance.new("CanvasGroup", UI["128"])
UI["129"]["ZIndex"] = 2
UI["129"]["BorderSizePixel"] = 0
UI["129"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["129"]["Size"] = UDim2.new(1, 0, 0.59697, 0)
UI["129"]["Position"] = UDim2.new(0, 0, 0.41, 0)
UI["129"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.CanvasGroup.UIGradient \\ --
UI["12a"] = Instance.new("UIGradient", UI["129"])
UI["12a"]["Rotation"] = -90
UI["12a"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.346, 0.3),NumberSequenceKeypoint.new(0.999, 1),NumberSequenceKeypoint.new(1.000, 0)}
UI["12a"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(58, 61, 77)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(58, 61, 77))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.CanvasGroup.UICorner \\ --
UI["12b"] = Instance.new("UICorner", UI["129"])
UI["12b"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame \\ --
UI["12c"] = Instance.new("ScrollingFrame", UI["128"])
UI["12c"]["Active"] = true
UI["12c"]["BorderSizePixel"] = 0
UI["12c"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["12c"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["12c"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["12c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["12c"]["ScrollBarThickness"] = 0
UI["12c"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UIListLayout \\ --
UI["12d"] = Instance.new("UIListLayout", UI["12c"])
UI["12d"]["Padding"] = UDim.new(-0.04, 0)
UI["12d"]["SortOrder"] = Enum.SortOrder.LayoutOrder

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle \\ --
UI["12e"] = Instance.new("TextButton", UI["12c"])
UI["12e"]["BorderSizePixel"] = 0
UI["12e"]["TextSize"] = 14
UI["12e"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["12e"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["12e"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["12e"]["Size"] = UDim2.new(1, 0, 0.5, 0)
UI["12e"]["BackgroundTransparency"] = 0.999
UI["12e"]["Name"] = [[UniversalToggle]]
UI["12e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["12e"]["Text"] = [[]]
UI["12e"]["Position"] = UDim2.new(-0.13048, 0, 0.16819, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.TextLabel \\ --
UI["12f"] = Instance.new("TextLabel", UI["12e"])
UI["12f"]["TextWrapped"] = true
UI["12f"]["BorderSizePixel"] = 0
UI["12f"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["12f"]["TextScaled"] = true
UI["12f"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["12f"]["TextSize"] = 14
UI["12f"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["12f"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["12f"]["BackgroundTransparency"] = 1
UI["12f"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["12f"]["Size"] = UDim2.new(0.47505, 0, 0.34459, 0)
UI["12f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["12f"]["Text"] = [[Universal]]
UI["12f"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.EnableLabel \\ --
UI["130"] = Instance.new("ImageLabel", UI["12e"])
UI["130"]["BorderSizePixel"] = 0
UI["130"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["130"]["ScaleType"] = Enum.ScaleType.Fit
UI["130"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["130"]["Image"] = [[rbxassetid://114505038667653]]
UI["130"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["130"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["130"]["BackgroundTransparency"] = 1
UI["130"]["Name"] = [[EnableLabel]]
UI["130"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.Color \\ --
UI["131"] = Instance.new("Frame", UI["12e"])
UI["131"]["ZIndex"] = 0
UI["131"]["BorderSizePixel"] = 0
UI["131"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["131"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["131"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["131"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["131"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["131"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.Color.UICorner \\ --
UI["132"] = Instance.new("UICorner", UI["131"])
UI["132"]["CornerRadius"] = UDim.new(0.22, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.DisableLabel \\ --
UI["133"] = Instance.new("ImageLabel", UI["12e"])
UI["133"]["BorderSizePixel"] = 0
UI["133"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["133"]["ScaleType"] = Enum.ScaleType.Fit
UI["133"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["133"]["Image"] = [[rbxassetid://139300301612224]]
UI["133"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["133"]["Visible"] = false
UI["133"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["133"]["BackgroundTransparency"] = 1
UI["133"]["Name"] = [[DisableLabel]]
UI["133"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle \\ --
UI["134"] = Instance.new("TextButton", UI["12c"])
UI["134"]["BorderSizePixel"] = 0
UI["134"]["TextSize"] = 14
UI["134"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["134"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["134"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["134"]["Size"] = UDim2.new(1, 0, 0.5, 0)
UI["134"]["BackgroundTransparency"] = 0.999
UI["134"]["Name"] = [[UniversalToggle]]
UI["134"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["134"]["Text"] = [[]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.TextLabel \\ --
UI["135"] = Instance.new("TextLabel", UI["134"])
UI["135"]["TextWrapped"] = true
UI["135"]["BorderSizePixel"] = 0
UI["135"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["135"]["TextScaled"] = true
UI["135"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["135"]["TextSize"] = 14
UI["135"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["135"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["135"]["BackgroundTransparency"] = 1
UI["135"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["135"]["Size"] = UDim2.new(0.47505, 0, 0.34459, 0)
UI["135"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["135"]["Text"] = [[Unverified]]
UI["135"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.DisableLabel \\ --
UI["136"] = Instance.new("ImageLabel", UI["134"])
UI["136"]["BorderSizePixel"] = 0
UI["136"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["136"]["ScaleType"] = Enum.ScaleType.Fit
UI["136"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["136"]["Image"] = [[rbxassetid://139300301612224]]
UI["136"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["136"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["136"]["BackgroundTransparency"] = 1
UI["136"]["Name"] = [[DisableLabel]]
UI["136"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.Color \\ --
UI["137"] = Instance.new("Frame", UI["134"])
UI["137"]["ZIndex"] = 0
UI["137"]["BorderSizePixel"] = 0
UI["137"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["137"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["137"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["137"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["137"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["137"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.Color.UICorner \\ --
UI["138"] = Instance.new("UICorner", UI["137"])
UI["138"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.ScrollingFrame.UniversalToggle.EnableLabel \\ --
UI["139"] = Instance.new("ImageLabel", UI["134"])
UI["139"]["BorderSizePixel"] = 0
UI["139"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["139"]["ScaleType"] = Enum.ScaleType.Fit
UI["139"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["139"]["Image"] = [[rbxassetid://114505038667653]]
UI["139"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["139"]["Visible"] = false
UI["139"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["139"]["BackgroundTransparency"] = 1
UI["139"]["Name"] = [[EnableLabel]]
UI["139"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.FilterButton.Filter.UICorner \\ --
UI["13a"] = Instance.new("UICorner", UI["128"])
UI["13a"]["CornerRadius"] = UDim.new(0.22, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.CanvasGroup \\ --
UI["13b"] = Instance.new("CanvasGroup", UI["114"])
UI["13b"]["ZIndex"] = 2
UI["13b"]["BorderSizePixel"] = 0
UI["13b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["13b"]["Size"] = UDim2.new(0.92819, 0, 0.28834, 0)
UI["13b"]["Position"] = UDim2.new(0.036, 0, 0.63499, 0)
UI["13b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.CanvasGroup.UIGradient \\ --
UI["13c"] = Instance.new("UIGradient", UI["13b"])
UI["13c"]["Rotation"] = -90
UI["13c"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.563, 0.35),NumberSequenceKeypoint.new(1.000, 1)}
UI["13c"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(21, 23, 27)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(21, 23, 27))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame \\ --
UI["13d"] = Instance.new("ScrollingFrame", UI["114"])
UI["13d"]["Active"] = true
UI["13d"]["BorderSizePixel"] = 0
UI["13d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["13d"]["Size"] = UDim2.new(0.92819, 0, 0.64422, 0)
UI["13d"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["13d"]["Position"] = UDim2.new(0.036, 0, 0.27911, 0)
UI["13d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["13d"]["ScrollBarThickness"] = 0
UI["13d"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.UIListLayout \\ --
UI["13e"] = Instance.new("UIListLayout", UI["13d"])
UI["13e"]["Wraps"] = true
UI["13e"]["Padding"] = UDim.new(0.034, 0)
UI["13e"]["SortOrder"] = Enum.SortOrder.LayoutOrder
UI["13e"]["FillDirection"] = Enum.FillDirection.Horizontal

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template \\ --
UI["13f"] = Instance.new("TextButton", UI["13d"])
UI["13f"]["BorderSizePixel"] = 0
UI["13f"]["TextSize"] = 14
UI["13f"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["13f"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["13f"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["13f"]["Size"] = UDim2.new(0.31, 0, 0.22, 0)
UI["13f"]["BackgroundTransparency"] = 0.999
UI["13f"]["Name"] = [[Template]]
UI["13f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["13f"]["Text"] = [[]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content \\ --
UI["140"] = Instance.new("ImageLabel", UI["13f"])
UI["140"]["BorderSizePixel"] = 0
UI["140"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["140"]["ScaleType"] = Enum.ScaleType.Crop
UI["140"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["140"]["Image"] = [[rbxassetid://88673009618862]]
UI["140"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["140"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["140"]["Name"] = [[Content]]
UI["140"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallCount \\ --
UI["141"] = Instance.new("TextButton", UI["140"])
UI["141"]["BorderSizePixel"] = 0
UI["141"]["AutoButtonColor"] = false
UI["141"]["TextSize"] = 14
UI["141"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["141"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["141"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["141"]["ZIndex"] = 3
UI["141"]["Size"] = UDim2.new(0.33724, 0, 0.21666, 0)
UI["141"]["Name"] = [[InstallCount]]
UI["141"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["141"]["Text"] = [[]]
UI["141"]["Position"] = UDim2.new(0.60331, 0, 0.09199, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallCount.ImageLabel \\ --
UI["142"] = Instance.new("ImageLabel", UI["141"])
UI["142"]["BorderSizePixel"] = 0
UI["142"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["142"]["ScaleType"] = Enum.ScaleType.Fit
UI["142"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["142"]["Image"] = [[rbxassetid://90628935525596]]
UI["142"]["Size"] = UDim2.new(0.21194, 0, 0.5, 0)
UI["142"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["142"]["BackgroundTransparency"] = 1
UI["142"]["Position"] = UDim2.new(0.21194, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallCount.UICorner \\ --
UI["143"] = Instance.new("UICorner", UI["141"])
UI["143"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallCount.TextHolder \\ --
UI["144"] = Instance.new("ScrollingFrame", UI["141"])
UI["144"]["Active"] = true
UI["144"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["144"]["BorderSizePixel"] = 0
UI["144"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["144"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["144"]["Name"] = [[TextHolder]]
UI["144"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["144"]["Size"] = UDim2.new(0.41081, 0, 0.5, 0)
UI["144"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["144"]["Position"] = UDim2.new(0.625, 0, 0.5, 0)
UI["144"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["144"]["ScrollBarThickness"] = 0
UI["144"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallCount.TextHolder.TextLabel \\ --
UI["145"] = Instance.new("TextLabel", UI["144"])
UI["145"]["TextWrapped"] = true
UI["145"]["BorderSizePixel"] = 0
UI["145"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["145"]["TextScaled"] = true
UI["145"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["145"]["TextSize"] = 14
UI["145"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["145"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["145"]["BackgroundTransparency"] = 1
UI["145"]["Size"] = UDim2.new(0.252, 0, 0.5, 0)
UI["145"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["145"]["Text"] = [[67K]]
UI["145"]["Position"] = UDim2.new(0, 0, -0.01, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallButton \\ --
UI["146"] = Instance.new("TextButton", UI["140"])
UI["146"]["BorderSizePixel"] = 0
UI["146"]["TextSize"] = 14
UI["146"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["146"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["146"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["146"]["ZIndex"] = 3
UI["146"]["Size"] = UDim2.new(0.14295, 0, 0.21666, 0)
UI["146"]["Name"] = [[InstallButton]]
UI["146"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["146"]["Text"] = [[]]
UI["146"]["Position"] = UDim2.new(0.80192, 0, 0.70182, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallButton.ImageLabel \\ --
UI["147"] = Instance.new("ImageLabel", UI["146"])
UI["147"]["BorderSizePixel"] = 0
UI["147"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["147"]["ScaleType"] = Enum.ScaleType.Fit
UI["147"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["147"]["Image"] = [[rbxassetid://93740886316076]]
UI["147"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["147"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["147"]["BackgroundTransparency"] = 1
UI["147"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.InstallButton.UICorner \\ --
UI["148"] = Instance.new("UICorner", UI["146"])
UI["148"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.UninstallButton \\ --
UI["149"] = Instance.new("TextButton", UI["140"])
UI["149"]["BorderSizePixel"] = 0
UI["149"]["TextSize"] = 14
UI["149"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["149"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["149"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["149"]["ZIndex"] = 3
UI["149"]["Size"] = UDim2.new(0.14295, 0, 0.21666, 0)
UI["149"]["Name"] = [[UninstallButton]]
UI["149"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["149"]["Text"] = [[]]
UI["149"]["Position"] = UDim2.new(0.60331, 0, 0.70182, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.UninstallButton.UICorner \\ --
UI["14a"] = Instance.new("UICorner", UI["149"])
UI["14a"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.UninstallButton.FavoritedLabel \\ --
UI["14b"] = Instance.new("ImageLabel", UI["149"])
UI["14b"]["ZIndex"] = 2
UI["14b"]["BorderSizePixel"] = 0
UI["14b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["14b"]["ScaleType"] = Enum.ScaleType.Fit
UI["14b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["14b"]["Image"] = [[rbxassetid://140381837548337]]
UI["14b"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["14b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["14b"]["BackgroundTransparency"] = 1
UI["14b"]["Name"] = [[FavoritedLabel]]
UI["14b"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.TextHolder \\ --
UI["14c"] = Instance.new("ScrollingFrame", UI["140"])
UI["14c"]["Active"] = true
UI["14c"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["14c"]["ZIndex"] = 3
UI["14c"]["BorderSizePixel"] = 0
UI["14c"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["14c"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["14c"]["Name"] = [[TextHolder]]
UI["14c"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["14c"]["Size"] = UDim2.new(0.4845, 0, 0.21666, 0)
UI["14c"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["14c"]["Position"] = UDim2.new(0.3213, 0, 0.22021, 0)
UI["14c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["14c"]["ScrollBarThickness"] = 0
UI["14c"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.TextHolder.TextLabel \\ --
UI["14d"] = Instance.new("TextLabel", UI["14c"])
UI["14d"]["TextWrapped"] = true
UI["14d"]["BorderSizePixel"] = 0
UI["14d"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["14d"]["TextTransparency"] = 0.08
UI["14d"]["TextScaled"] = true
UI["14d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["14d"]["TextSize"] = 14
UI["14d"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["14d"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["14d"]["BackgroundTransparency"] = 1
UI["14d"]["Size"] = UDim2.new(0.3, 0, 0.18, 0)
UI["14d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["14d"]["Text"] = [[[🧑‍💻] Syntax]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.CanvasGroup \\ --
UI["14e"] = Instance.new("CanvasGroup", UI["140"])
UI["14e"]["ZIndex"] = 2
UI["14e"]["BorderSizePixel"] = 0
UI["14e"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["14e"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["14e"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["14e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["14e"]["BackgroundTransparency"] = 0.5

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.CanvasGroup.UIGradient \\ --
UI["14f"] = Instance.new("UIGradient", UI["14e"])
UI["14f"]["Rotation"] = 90
UI["14f"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.563, 0.35),NumberSequenceKeypoint.new(1.000, 1)}
UI["14f"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(21, 23, 27)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(21, 23, 27))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.ScrollingFrame.Template.Content.UICorner \\ --
UI["150"] = Instance.new("UICorner", UI["140"])
UI["150"]["CornerRadius"] = UDim.new(0.09, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.InWindow.SearchWidget.DragBar \\ --
UI["151"] = Instance.new("ImageButton", UI["114"])
UI["151"]["BorderSizePixel"] = 0
UI["151"]["ScaleType"] = Enum.ScaleType.Fit
UI["151"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["151"]["ImageColor3"] = Color3.fromRGB(58, 61, 77)
UI["151"]["Image"] = [[rbxassetid://115117166091877]]
UI["151"]["Size"] = UDim2.new(0.06798, 0, 0.15004, 0)
UI["151"]["BackgroundTransparency"] = 1
UI["151"]["Name"] = [[DragBar]]
UI["151"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["151"]["Position"] = UDim2.new(0.46146, 0, -0.03706, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar \\ --
UI["152"] = Instance.new("Frame", UI["111"])
UI["152"]["BorderSizePixel"] = 0
UI["152"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["152"]["Size"] = UDim2.new(0.93061, 0, 0.20714, 0)
UI["152"]["Position"] = UDim2.new(0.035, 0, 0.064, 0)
UI["152"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["152"]["Name"] = [[SearchBar]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.UICorner \\ --
UI["153"] = Instance.new("UICorner", UI["152"])
UI["153"]["CornerRadius"] = UDim.new(0.24, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.Frame \\ --
UI["154"] = Instance.new("Frame", UI["152"])
UI["154"]["ZIndex"] = 3
UI["154"]["BorderSizePixel"] = 0
UI["154"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["154"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["154"]["Size"] = UDim2.new(0.85319, 0, 0.44466, 0)
UI["154"]["Position"] = UDim2.new(0.4614, 0, 0.5, 0)
UI["154"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.Frame.UICorner \\ --
UI["155"] = Instance.new("UICorner", UI["154"])
UI["155"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.Frame.ImageLabel \\ --
UI["156"] = Instance.new("ImageLabel", UI["154"])
UI["156"]["BorderSizePixel"] = 0
UI["156"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["156"]["ScaleType"] = Enum.ScaleType.Fit
UI["156"]["ImageColor3"] = Color3.fromRGB(133, 139, 175)
UI["156"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["156"]["Image"] = [[rbxassetid://70982225992034]]
UI["156"]["Size"] = UDim2.new(0.03232, 0, 0.48624, 0)
UI["156"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["156"]["BackgroundTransparency"] = 1
UI["156"]["Position"] = UDim2.new(0.03245, 0, 0.48523, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.Frame.ScrollingFrame \\ --
UI["157"] = Instance.new("ScrollingFrame", UI["154"])
UI["157"]["Active"] = true
UI["157"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["157"]["BorderSizePixel"] = 0
UI["157"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["157"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["157"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["157"]["Size"] = UDim2.new(0.91781, 0, 0.468, 0)
UI["157"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["157"]["Position"] = UDim2.new(0.5244, 0, 0.498, 0)
UI["157"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["157"]["ScrollBarThickness"] = 0
UI["157"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.Frame.ScrollingFrame.TextBox \\ --
UI["158"] = Instance.new("TextBox", UI["157"])
UI["158"]["TextColor3"] = Color3.fromRGB(133, 139, 175)
UI["158"]["PlaceholderColor3"] = Color3.fromRGB(133, 139, 175)
UI["158"]["BorderSizePixel"] = 0
UI["158"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["158"]["TextWrapped"] = true
UI["158"]["TextSize"] = 14
UI["158"]["TextScaled"] = true
UI["158"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["158"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["158"]["PlaceholderText"] = [[Search for Settings..]]
UI["158"]["Size"] = UDim2.new(1.42278, 0, 0.468, 0)
UI["158"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["158"]["Text"] = [[]]
UI["158"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.ExtensionButton \\ --
UI["159"] = Instance.new("TextButton", UI["152"])
UI["159"]["BorderSizePixel"] = 0
UI["159"]["TextSize"] = 14
UI["159"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["159"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["159"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["159"]["ZIndex"] = 2
UI["159"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["159"]["Size"] = UDim2.new(0.057, 0, 0.44466, 0)
UI["159"]["Name"] = [[ExtensionButton]]
UI["159"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["159"]["Text"] = [[]]
UI["159"]["Position"] = UDim2.new(0.936, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.ExtensionButton.LocalScript \\ --
UI["15a"] = Instance.new("LocalScript", UI["159"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.ExtensionButton.ImageLabel \\ --
UI["15b"] = Instance.new("ImageLabel", UI["159"])
UI["15b"]["BorderSizePixel"] = 0
UI["15b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["15b"]["ScaleType"] = Enum.ScaleType.Fit
UI["15b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["15b"]["Image"] = [[rbxassetid://138611041897734]]
UI["15b"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["15b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["15b"]["BackgroundTransparency"] = 1
UI["15b"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.ExtensionButton.UICorner \\ --
UI["15c"] = Instance.new("UICorner", UI["159"])
UI["15c"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame \\ --
UI["15d"] = Instance.new("ScrollingFrame", UI["111"])
UI["15d"]["Active"] = true
UI["15d"]["BorderSizePixel"] = 0
UI["15d"]["CanvasSize"] = UDim2.new(0, 0, 6, 0)
UI["15d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["15d"]["Size"] = UDim2.new(0.93075, 0, 0.609, 0)
UI["15d"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["15d"]["Position"] = UDim2.new(0.035, 0, 0.3298, 0)
UI["15d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["15d"]["ScrollBarThickness"] = 0
UI["15d"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS \\ --
UI["15e"] = Instance.new("Frame", UI["15d"])
UI["15e"]["BorderSizePixel"] = 0
UI["15e"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["15e"]["Size"] = UDim2.new(1, 0, 0.035, 0)
UI["15e"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["15e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["15e"]["Name"] = [[UnlockFPS]]
UI["15e"]["LayoutOrder"] = 2

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.UICorner \\ --
UI["15f"] = Instance.new("UICorner", UI["15e"])
UI["15f"]["CornerRadius"] = UDim.new(0.25, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.TextLabel \\ --
UI["160"] = Instance.new("TextLabel", UI["15e"])
UI["160"]["TextWrapped"] = true
UI["160"]["BorderSizePixel"] = 0
UI["160"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["160"]["TextScaled"] = true
UI["160"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["160"]["TextSize"] = 14
UI["160"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["160"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["160"]["BackgroundTransparency"] = 1
UI["160"]["Size"] = UDim2.new(0.19309, 0, 0.19409, 0)
UI["160"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["160"]["Text"] = [[Unlock FPS,]]
UI["160"]["Position"] = UDim2.new(0.03, 0, 0.237, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.TextLabel \\ --
UI["161"] = Instance.new("TextLabel", UI["15e"])
UI["161"]["TextWrapped"] = true
UI["161"]["BorderSizePixel"] = 0
UI["161"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["161"]["TextScaled"] = true
UI["161"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["161"]["TextSize"] = 14
UI["161"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["161"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["161"]["BackgroundTransparency"] = 1
UI["161"]["RichText"] = true
UI["161"]["Size"] = UDim2.new(0.21697, 0, 0.16304, 0)
UI["161"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["161"]["Text"] = [[Unlocks Roblox's <font color="rgb(105, 143, 243)">FPS Cap</font>,]]
UI["161"]["Position"] = UDim2.new(0.03, 0, 0.533, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton \\ --
UI["162"] = Instance.new("TextButton", UI["15e"])
UI["162"]["BorderSizePixel"] = 0
UI["162"]["TextSize"] = 14
UI["162"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["162"]["BackgroundColor3"] = Color3.fromRGB(86, 115, 194)
UI["162"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["162"]["ZIndex"] = 2
UI["162"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["162"]["Size"] = UDim2.new(0.09064, 0, 0.44466, 0)
UI["162"]["Name"] = [[ToggleButton]]
UI["162"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["162"]["Text"] = [[]]
UI["162"]["Position"] = UDim2.new(0.91918, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.LocalScript \\ --
UI["163"] = Instance.new("LocalScript", UI["162"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.UICorner \\ --
UI["164"] = Instance.new("UICorner", UI["162"])
UI["164"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Enabled \\ --
UI["165"] = Instance.new("ImageLabel", UI["162"])
UI["165"]["ZIndex"] = 2
UI["165"]["BorderSizePixel"] = 0
UI["165"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["165"]["ScaleType"] = Enum.ScaleType.Crop
UI["165"]["Image"] = [[rbxassetid://105334603868078]]
UI["165"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["165"]["Visible"] = false
UI["165"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["165"]["Name"] = [[Enabled]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Enabled.UIGradient \\ --
UI["166"] = Instance.new("UIGradient", UI["165"])
UI["166"]["Rotation"] = -50
UI["166"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0.35),NumberSequenceKeypoint.new(1.000, 0.35)}
UI["166"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(106, 144, 244)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(106, 144, 244))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Enabled.UICorner \\ --
UI["167"] = Instance.new("UICorner", UI["165"])
UI["167"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Disabled \\ --
UI["168"] = Instance.new("ImageLabel", UI["162"])
UI["168"]["BorderSizePixel"] = 0
UI["168"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["168"]["ScaleType"] = Enum.ScaleType.Crop
UI["168"]["Image"] = [[rbxassetid://105334603868078]]
UI["168"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["168"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["168"]["Name"] = [[Disabled]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Disabled.UIGradient \\ --
UI["169"] = Instance.new("UIGradient", UI["168"])
UI["169"]["Rotation"] = -50
UI["169"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0.35),NumberSequenceKeypoint.new(1.000, 0.35)}
UI["169"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(51, 54, 68)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(51, 54, 68))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Disabled.UICorner \\ --
UI["16a"] = Instance.new("UICorner", UI["168"])
UI["16a"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Frame \\ --
UI["16b"] = Instance.new("Frame", UI["162"])
UI["16b"]["ZIndex"] = 3
UI["16b"]["BorderSizePixel"] = 0
UI["16b"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["16b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["16b"]["Size"] = UDim2.new(0.38475, 0, 0.61267, 0)
UI["16b"]["Position"] = UDim2.new(0.3, 0, 0.5, 0)
UI["16b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.Frame.UICorner \\ --
UI["16c"] = Instance.new("UICorner", UI["16b"])
UI["16c"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger \\ --
UI["16d"] = Instance.new("Frame", UI["15d"])
UI["16d"]["Visible"] = false
UI["16d"]["BorderSizePixel"] = 0
UI["16d"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["16d"]["Size"] = UDim2.new(1, 0, 0.035, 0)
UI["16d"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["16d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["16d"]["Name"] = [[HiddenUITrigger]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.UICorner \\ --
UI["16e"] = Instance.new("UICorner", UI["16d"])
UI["16e"]["CornerRadius"] = UDim.new(0.25, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.TextLabel \\ --
UI["16f"] = Instance.new("TextLabel", UI["16d"])
UI["16f"]["TextWrapped"] = true
UI["16f"]["BorderSizePixel"] = 0
UI["16f"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["16f"]["TextScaled"] = true
UI["16f"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["16f"]["TextSize"] = 14
UI["16f"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["16f"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["16f"]["BackgroundTransparency"] = 1
UI["16f"]["Size"] = UDim2.new(0.21697, 0, 0.19409, 0)
UI["16f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["16f"]["Text"] = [[Hidden UI Trigger,]]
UI["16f"]["Position"] = UDim2.new(0.03, 0, 0.237, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.TextLabel \\ --
UI["170"] = Instance.new("TextLabel", UI["16d"])
UI["170"]["TextWrapped"] = true
UI["170"]["BorderSizePixel"] = 0
UI["170"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["170"]["TextScaled"] = true
UI["170"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["170"]["TextSize"] = 14
UI["170"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["170"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["170"]["BackgroundTransparency"] = 1
UI["170"]["RichText"] = true
UI["170"]["Size"] = UDim2.new(0.23541, 0, 0.16304, 0)
UI["170"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["170"]["Text"] = [[Hidden Invisible UI <font color="rgb(105, 143, 243)">Trigger</font>,]]
UI["170"]["Position"] = UDim2.new(0.03, 0, 0.533, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton \\ --
UI["171"] = Instance.new("TextButton", UI["16d"])
UI["171"]["BorderSizePixel"] = 0
UI["171"]["TextSize"] = 14
UI["171"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["171"]["BackgroundColor3"] = Color3.fromRGB(86, 115, 194)
UI["171"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["171"]["ZIndex"] = 2
UI["171"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["171"]["Size"] = UDim2.new(0.09064, 0, 0.44466, 0)
UI["171"]["Name"] = [[ToggleButton]]
UI["171"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["171"]["Text"] = [[]]
UI["171"]["Position"] = UDim2.new(0.91918, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.LocalScript \\ --
UI["172"] = Instance.new("LocalScript", UI["171"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.UICorner \\ --
UI["173"] = Instance.new("UICorner", UI["171"])
UI["173"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Frame \\ --
UI["174"] = Instance.new("Frame", UI["171"])
UI["174"]["ZIndex"] = 3
UI["174"]["BorderSizePixel"] = 0
UI["174"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["174"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["174"]["Size"] = UDim2.new(0.38475, 0, 0.61267, 0)
UI["174"]["Position"] = UDim2.new(0.69, 0, 0.5, 0)
UI["174"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Frame.UICorner \\ --
UI["175"] = Instance.new("UICorner", UI["174"])
UI["175"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Enabled \\ --
UI["176"] = Instance.new("ImageLabel", UI["171"])
UI["176"]["ZIndex"] = 2
UI["176"]["BorderSizePixel"] = 0
UI["176"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["176"]["ScaleType"] = Enum.ScaleType.Crop
UI["176"]["Image"] = [[rbxassetid://105334603868078]]
UI["176"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["176"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["176"]["Name"] = [[Enabled]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Enabled.UIGradient \\ --
UI["177"] = Instance.new("UIGradient", UI["176"])
UI["177"]["Rotation"] = -50
UI["177"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0.35),NumberSequenceKeypoint.new(1.000, 0.35)}
UI["177"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(106, 144, 244)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(106, 144, 244))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Enabled.UICorner \\ --
UI["178"] = Instance.new("UICorner", UI["176"])
UI["178"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Disabled \\ --
UI["179"] = Instance.new("ImageLabel", UI["171"])
UI["179"]["BorderSizePixel"] = 0
UI["179"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["179"]["ScaleType"] = Enum.ScaleType.Crop
UI["179"]["Image"] = [[rbxassetid://105334603868078]]
UI["179"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["179"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["179"]["Name"] = [[Disabled]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Disabled.UIGradient \\ --
UI["17a"] = Instance.new("UIGradient", UI["179"])
UI["17a"]["Rotation"] = -50
UI["17a"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0.35),NumberSequenceKeypoint.new(1.000, 0.35)}
UI["17a"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(244, 244, 244)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(244, 244, 244))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.Disabled.UICorner \\ --
UI["17b"] = Instance.new("UICorner", UI["179"])
UI["17b"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UIListLayout \\ --
UI["17c"] = Instance.new("UIListLayout", UI["15d"])
UI["17c"]["Padding"] = UDim.new(0.008, 0)
UI["17c"]["SortOrder"] = Enum.SortOrder.LayoutOrder

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI \\ --
UI["17d"] = Instance.new("Frame", UI["15d"])
UI["17d"]["Visible"] = false
UI["17d"]["ZIndex"] = 2
UI["17d"]["BorderSizePixel"] = 0
UI["17d"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["17d"]["Size"] = UDim2.new(1, 0, 0.035, 0)
UI["17d"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["17d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["17d"]["Name"] = [[ChooseUI]]
UI["17d"]["LayoutOrder"] = 3

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.UICorner \\ --
UI["17e"] = Instance.new("UICorner", UI["17d"])
UI["17e"]["CornerRadius"] = UDim.new(0.25, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.TextLabel \\ --
UI["17f"] = Instance.new("TextLabel", UI["17d"])
UI["17f"]["TextWrapped"] = true
UI["17f"]["BorderSizePixel"] = 0
UI["17f"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["17f"]["TextScaled"] = true
UI["17f"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["17f"]["TextSize"] = 14
UI["17f"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["17f"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["17f"]["BackgroundTransparency"] = 1
UI["17f"]["Size"] = UDim2.new(0.19309, 0, 0.19409, 0)
UI["17f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["17f"]["Text"] = [[Choose UI,]]
UI["17f"]["Position"] = UDim2.new(0.03, 0, 0.237, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.TextLabel \\ --
UI["180"] = Instance.new("TextLabel", UI["17d"])
UI["180"]["TextWrapped"] = true
UI["180"]["BorderSizePixel"] = 0
UI["180"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["180"]["TextScaled"] = true
UI["180"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["180"]["TextSize"] = 14
UI["180"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["180"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["180"]["BackgroundTransparency"] = 1
UI["180"]["RichText"] = true
UI["180"]["Size"] = UDim2.new(0.21697, 0, 0.16304, 0)
UI["180"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["180"]["Text"] = [[Select Between <font color="rgb(105, 143, 243)">V3 & V4</font>,]]
UI["180"]["Position"] = UDim2.new(0.03, 0, 0.533, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton \\ --
UI["181"] = Instance.new("TextButton", UI["17d"])
UI["181"]["BorderSizePixel"] = 0
UI["181"]["TextSize"] = 14
UI["181"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["181"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["181"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["181"]["ZIndex"] = 2
UI["181"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["181"]["Size"] = UDim2.new(0.13915, 0, 0.44466, 0)
UI["181"]["Name"] = [[DropDownButton]]
UI["181"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["181"]["Text"] = [[]]
UI["181"]["Position"] = UDim2.new(0.89493, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.ImageLabel \\ --
UI["182"] = Instance.new("ImageLabel", UI["181"])
UI["182"]["BorderSizePixel"] = 0
UI["182"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["182"]["ScaleType"] = Enum.ScaleType.Fit
UI["182"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["182"]["Image"] = [[rbxassetid://103867995087995]]
UI["182"]["Size"] = UDim2.new(0.19921, 0, 0.5, 0)
UI["182"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["182"]["BackgroundTransparency"] = 1
UI["182"]["Rotation"] = -180
UI["182"]["Position"] = UDim2.new(0.2, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.UICorner \\ --
UI["183"] = Instance.new("UICorner", UI["181"])
UI["183"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.TextHolder \\ --
UI["184"] = Instance.new("ScrollingFrame", UI["181"])
UI["184"]["Active"] = true
UI["184"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["184"]["ZIndex"] = 3
UI["184"]["BorderSizePixel"] = 0
UI["184"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["184"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["184"]["Name"] = [[TextHolder]]
UI["184"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["184"]["Size"] = UDim2.new(0.46923, 0, 0.38317, 0)
UI["184"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["184"]["Position"] = UDim2.new(0.7, 0, 0.5, 0)
UI["184"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["184"]["ScrollBarThickness"] = 0
UI["184"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.TextHolder.TextLabel \\ --
UI["185"] = Instance.new("TextLabel", UI["184"])
UI["185"]["TextWrapped"] = true
UI["185"]["BorderSizePixel"] = 0
UI["185"]["TextXAlignment"] = Enum.TextXAlignment.Right
UI["185"]["TextTransparency"] = 0.08
UI["185"]["TextScaled"] = true
UI["185"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["185"]["TextSize"] = 14
UI["185"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["185"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["185"]["BackgroundTransparency"] = 1
UI["185"]["Size"] = UDim2.new(0.1, 0, 0.4, 0)
UI["185"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["185"]["Text"] = [[V4]]
UI["185"]["Position"] = UDim2.new(-0.06, 0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown \\ --
UI["186"] = Instance.new("Frame", UI["181"])
UI["186"]["Visible"] = false
UI["186"]["ZIndex"] = 5
UI["186"]["BorderSizePixel"] = 0
UI["186"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["186"]["Size"] = UDim2.new(1.226, 0, 1.42, 0)
UI["186"]["Position"] = UDim2.new(-0.23301, 0, 1.03584, 0)
UI["186"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["186"]["Name"] = [[DropDown]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.CanvasGroup \\ --
UI["187"] = Instance.new("CanvasGroup", UI["186"])
UI["187"]["ZIndex"] = 2
UI["187"]["BorderSizePixel"] = 0
UI["187"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["187"]["Size"] = UDim2.new(1, 0, 0.59697, 0)
UI["187"]["Position"] = UDim2.new(0, 0, 0.41, 0)
UI["187"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.CanvasGroup.UIGradient \\ --
UI["188"] = Instance.new("UIGradient", UI["187"])
UI["188"]["Rotation"] = -90
UI["188"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.447, 0.51875),NumberSequenceKeypoint.new(1.000, 1)}
UI["188"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(58, 61, 77)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(58, 61, 77))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.CanvasGroup.UICorner \\ --
UI["189"] = Instance.new("UICorner", UI["187"])
UI["189"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame \\ --
UI["18a"] = Instance.new("ScrollingFrame", UI["186"])
UI["18a"]["Active"] = true
UI["18a"]["BorderSizePixel"] = 0
UI["18a"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["18a"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["18a"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["18a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["18a"]["ScrollBarThickness"] = 0
UI["18a"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.UIListLayout \\ --
UI["18b"] = Instance.new("UIListLayout", UI["18a"])
UI["18b"]["Padding"] = UDim.new(0, -21)
UI["18b"]["SortOrder"] = Enum.SortOrder.LayoutOrder

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V3 \\ --
UI["18c"] = Instance.new("TextButton", UI["18a"])
UI["18c"]["BorderSizePixel"] = 0
UI["18c"]["TextSize"] = 14
UI["18c"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["18c"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["18c"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["18c"]["Size"] = UDim2.new(1, 0, 0.5, 0)
UI["18c"]["BackgroundTransparency"] = 0.999
UI["18c"]["Name"] = [[V3]]
UI["18c"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["18c"]["Text"] = [[]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V3.TextLabel \\ --
UI["18d"] = Instance.new("TextLabel", UI["18c"])
UI["18d"]["TextWrapped"] = true
UI["18d"]["BorderSizePixel"] = 0
UI["18d"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["18d"]["TextScaled"] = true
UI["18d"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["18d"]["TextSize"] = 14
UI["18d"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["18d"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["18d"]["BackgroundTransparency"] = 1
UI["18d"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["18d"]["Size"] = UDim2.new(0.47505, 0, 0.34459, 0)
UI["18d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["18d"]["Text"] = [[Version 3]]
UI["18d"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V3.DisableLabel \\ --
UI["18e"] = Instance.new("ImageLabel", UI["18c"])
UI["18e"]["BorderSizePixel"] = 0
UI["18e"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["18e"]["ScaleType"] = Enum.ScaleType.Fit
UI["18e"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["18e"]["Image"] = [[rbxassetid://139300301612224]]
UI["18e"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["18e"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["18e"]["BackgroundTransparency"] = 1
UI["18e"]["Name"] = [[DisableLabel]]
UI["18e"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V3.Color \\ --
UI["18f"] = Instance.new("Frame", UI["18c"])
UI["18f"]["ZIndex"] = 0
UI["18f"]["BorderSizePixel"] = 0
UI["18f"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["18f"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["18f"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["18f"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["18f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["18f"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V3.Color.UICorner \\ --
UI["190"] = Instance.new("UICorner", UI["18f"])
UI["190"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V4 \\ --
UI["191"] = Instance.new("TextButton", UI["18a"])
UI["191"]["BorderSizePixel"] = 0
UI["191"]["TextSize"] = 14
UI["191"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["191"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["191"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["191"]["Size"] = UDim2.new(1, 0, 0.5, 0)
UI["191"]["BackgroundTransparency"] = 0.999
UI["191"]["Name"] = [[V4]]
UI["191"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["191"]["Text"] = [[]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V4.TextLabel \\ --
UI["192"] = Instance.new("TextLabel", UI["191"])
UI["192"]["TextWrapped"] = true
UI["192"]["BorderSizePixel"] = 0
UI["192"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["192"]["TextScaled"] = true
UI["192"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["192"]["TextSize"] = 14
UI["192"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["192"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["192"]["BackgroundTransparency"] = 1
UI["192"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["192"]["Size"] = UDim2.new(0.47505, 0, 0.34459, 0)
UI["192"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["192"]["Text"] = [[Version 4]]
UI["192"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V4.DisableLabel \\ --
UI["193"] = Instance.new("ImageLabel", UI["191"])
UI["193"]["BorderSizePixel"] = 0
UI["193"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["193"]["ScaleType"] = Enum.ScaleType.Fit
UI["193"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["193"]["Image"] = [[rbxassetid://139300301612224]]
UI["193"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["193"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["193"]["BackgroundTransparency"] = 1
UI["193"]["Name"] = [[DisableLabel]]
UI["193"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V4.Color \\ --
UI["194"] = Instance.new("Frame", UI["191"])
UI["194"]["ZIndex"] = 0
UI["194"]["BorderSizePixel"] = 0
UI["194"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["194"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["194"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["194"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["194"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["194"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.ScrollingFrame.V4.Color.UICorner \\ --
UI["195"] = Instance.new("UICorner", UI["194"])
UI["195"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.ChooseUI.DropDownButton.DropDown.UICorner \\ --
UI["196"] = Instance.new("UICorner", UI["186"])
UI["196"]["CornerRadius"] = UDim.new(0.22, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed \\ --
UI["197"] = Instance.new("Frame", UI["15d"])
UI["197"]["Visible"] = false
UI["197"]["ZIndex"] = 2
UI["197"]["BorderSizePixel"] = 0
UI["197"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["197"]["Size"] = UDim2.new(1, 0, 0.035, 0)
UI["197"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["197"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["197"]["Name"] = [[WalkSpeed]]
UI["197"]["LayoutOrder"] = 4

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.UICorner \\ --
UI["198"] = Instance.new("UICorner", UI["197"])
UI["198"]["CornerRadius"] = UDim.new(0.25, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.TextLabel \\ --
UI["199"] = Instance.new("TextLabel", UI["197"])
UI["199"]["TextWrapped"] = true
UI["199"]["BorderSizePixel"] = 0
UI["199"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["199"]["TextScaled"] = true
UI["199"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["199"]["TextSize"] = 14
UI["199"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["199"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["199"]["BackgroundTransparency"] = 1
UI["199"]["Size"] = UDim2.new(0.19309, 0, 0.19409, 0)
UI["199"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["199"]["Text"] = [[Walkspeed,]]
UI["199"]["Position"] = UDim2.new(0.03, 0, 0.237, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.TextLabel \\ --
UI["19a"] = Instance.new("TextLabel", UI["197"])
UI["19a"]["TextWrapped"] = true
UI["19a"]["BorderSizePixel"] = 0
UI["19a"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["19a"]["TextScaled"] = true
UI["19a"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["19a"]["TextSize"] = 14
UI["19a"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["19a"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["19a"]["BackgroundTransparency"] = 1
UI["19a"]["RichText"] = true
UI["19a"]["Size"] = UDim2.new(0.23541, 0, 0.16304, 0)
UI["19a"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["19a"]["Text"] = [[Modify Client's Walk <font color="rgb(105, 143, 243)">Speed</font>,]]
UI["19a"]["Position"] = UDim2.new(0.03, 0, 0.533, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.Bar \\ --
UI["19b"] = Instance.new("Frame", UI["197"])
UI["19b"]["BorderSizePixel"] = 0
UI["19b"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["19b"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["19b"]["Size"] = UDim2.new(0.47934, 0, 0.06472, 0)
UI["19b"]["Position"] = UDim2.new(0.71034, 0, 0.5, 0)
UI["19b"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["19b"]["Name"] = [[Bar]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.Bar.UICorner \\ --
UI["19c"] = Instance.new("UICorner", UI["19b"])
UI["19c"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.Bar.FillLine \\ --
UI["19d"] = Instance.new("Frame", UI["19b"])
UI["19d"]["BorderSizePixel"] = 0
UI["19d"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["19d"]["Size"] = UDim2.new(0.63908, 0, 1, 0)
UI["19d"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["19d"]["Name"] = [[FillLine]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.Bar.FillLine.UICorner \\ --
UI["19e"] = Instance.new("UICorner", UI["19d"])
UI["19e"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.Bar.FillLine.Drag \\ --
UI["19f"] = Instance.new("TextButton", UI["19d"])
UI["19f"]["BorderSizePixel"] = 0
UI["19f"]["AutoButtonColor"] = false
UI["19f"]["TextSize"] = 14
UI["19f"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["19f"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["19f"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["19f"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["19f"]["Size"] = UDim2.new(0.01246, 0, 0.01856, 0)
UI["19f"]["Name"] = [[Drag]]
UI["19f"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["19f"]["Text"] = [[]]
UI["19f"]["Position"] = UDim2.new(0.99975, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.WalkSpeed.Bar.FillLine.Drag.UICorner \\ --
UI["1a0"] = Instance.new("UICorner", UI["19f"])
UI["1a0"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower \\ --
UI["1a1"] = Instance.new("Frame", UI["15d"])
UI["1a1"]["Visible"] = false
UI["1a1"]["ZIndex"] = 2
UI["1a1"]["BorderSizePixel"] = 0
UI["1a1"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["1a1"]["Size"] = UDim2.new(1, 0, 0.035, 0)
UI["1a1"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["1a1"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a1"]["Name"] = [[JumpPower]]
UI["1a1"]["LayoutOrder"] = 5

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.UICorner \\ --
UI["1a2"] = Instance.new("UICorner", UI["1a1"])
UI["1a2"]["CornerRadius"] = UDim.new(0.25, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.TextLabel \\ --
UI["1a3"] = Instance.new("TextLabel", UI["1a1"])
UI["1a3"]["TextWrapped"] = true
UI["1a3"]["BorderSizePixel"] = 0
UI["1a3"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1a3"]["TextScaled"] = true
UI["1a3"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1a3"]["TextSize"] = 14
UI["1a3"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["1a3"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1a3"]["BackgroundTransparency"] = 1
UI["1a3"]["Size"] = UDim2.new(0.19309, 0, 0.19409, 0)
UI["1a3"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a3"]["Text"] = [[Jump Power,]]
UI["1a3"]["Position"] = UDim2.new(0.03, 0, 0.237, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.TextLabel \\ --
UI["1a4"] = Instance.new("TextLabel", UI["1a1"])
UI["1a4"]["TextWrapped"] = true
UI["1a4"]["BorderSizePixel"] = 0
UI["1a4"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1a4"]["TextScaled"] = true
UI["1a4"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1a4"]["TextSize"] = 14
UI["1a4"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["1a4"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1a4"]["BackgroundTransparency"] = 1
UI["1a4"]["RichText"] = true
UI["1a4"]["Size"] = UDim2.new(0.23541, 0, 0.16304, 0)
UI["1a4"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a4"]["Text"] = [[Modify Client's <font color="rgb(105, 143, 243)">Jump Power</font>,]]
UI["1a4"]["Position"] = UDim2.new(0.03, 0, 0.533, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.Bar \\ --
UI["1a5"] = Instance.new("Frame", UI["1a1"])
UI["1a5"]["BorderSizePixel"] = 0
UI["1a5"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1a5"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1a5"]["Size"] = UDim2.new(0.47934, 0, 0.06472, 0)
UI["1a5"]["Position"] = UDim2.new(0.71034, 0, 0.5, 0)
UI["1a5"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a5"]["Name"] = [[Bar]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.Bar.UICorner \\ --
UI["1a6"] = Instance.new("UICorner", UI["1a5"])
UI["1a6"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.Bar.FillLine \\ --
UI["1a7"] = Instance.new("Frame", UI["1a5"])
UI["1a7"]["BorderSizePixel"] = 0
UI["1a7"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["1a7"]["Size"] = UDim2.new(0.53481, 0, 1, 0)
UI["1a7"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a7"]["Name"] = [[FillLine]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.Bar.FillLine.UICorner \\ --
UI["1a8"] = Instance.new("UICorner", UI["1a7"])
UI["1a8"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.Bar.FillLine.Drag \\ --
UI["1a9"] = Instance.new("TextButton", UI["1a7"])
UI["1a9"]["BorderSizePixel"] = 0
UI["1a9"]["AutoButtonColor"] = false
UI["1a9"]["TextSize"] = 14
UI["1a9"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a9"]["BackgroundColor3"] = Color3.fromRGB(105, 143, 242)
UI["1a9"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1a9"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1a9"]["Size"] = UDim2.new(0.01246, 0, 0.01856, 0)
UI["1a9"]["Name"] = [[Drag]]
UI["1a9"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1a9"]["Text"] = [[]]
UI["1a9"]["Position"] = UDim2.new(0.99975, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.JumpPower.Bar.FillLine.Drag.UICorner \\ --
UI["1aa"] = Instance.new("UICorner", UI["1a9"])
UI["1aa"]["CornerRadius"] = UDim.new(1, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget \\ --
UI["1ab"] = Instance.new("Frame", UI["15d"])
UI["1ab"]["Visible"] = false
UI["1ab"]["ZIndex"] = 2
UI["1ab"]["BorderSizePixel"] = 0
UI["1ab"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["1ab"]["Size"] = UDim2.new(1, 0, 0.035, 0)
UI["1ab"]["Position"] = UDim2.new(0, 0, 0, 0)
UI["1ab"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1ab"]["Name"] = [[SettingWidget]]
UI["1ab"]["LayoutOrder"] = 1

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.UICorner \\ --
UI["1ac"] = Instance.new("UICorner", UI["1ab"])
UI["1ac"]["CornerRadius"] = UDim.new(0.25, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.TextLabel \\ --
UI["1ad"] = Instance.new("TextLabel", UI["1ab"])
UI["1ad"]["TextWrapped"] = true
UI["1ad"]["BorderSizePixel"] = 0
UI["1ad"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1ad"]["TextScaled"] = true
UI["1ad"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1ad"]["TextSize"] = 14
UI["1ad"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["1ad"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1ad"]["BackgroundTransparency"] = 1
UI["1ad"]["Size"] = UDim2.new(0.19309, 0, 0.19409, 0)
UI["1ad"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1ad"]["Text"] = [[Colorize UI,]]
UI["1ad"]["Position"] = UDim2.new(0.03, 0, 0.237, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.TextLabel \\ --
UI["1ae"] = Instance.new("TextLabel", UI["1ab"])
UI["1ae"]["TextWrapped"] = true
UI["1ae"]["BorderSizePixel"] = 0
UI["1ae"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1ae"]["TextScaled"] = true
UI["1ae"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1ae"]["TextSize"] = 14
UI["1ae"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["1ae"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1ae"]["BackgroundTransparency"] = 1
UI["1ae"]["RichText"] = true
UI["1ae"]["Size"] = UDim2.new(0.21697, 0, 0.16304, 0)
UI["1ae"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1ae"]["Text"] = [[Select Between <font color="rgb(105, 143, 243)">Colors</font>,]]
UI["1ae"]["Position"] = UDim2.new(0.03, 0, 0.533, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton \\ --
UI["1af"] = Instance.new("TextButton", UI["1ab"])
UI["1af"]["BorderSizePixel"] = 0
UI["1af"]["TextSize"] = 14
UI["1af"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1af"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1af"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1af"]["ZIndex"] = 2
UI["1af"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1af"]["Size"] = UDim2.new(0.13915, 0, 0.44466, 0)
UI["1af"]["Name"] = [[DropDownButton]]
UI["1af"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1af"]["Text"] = [[]]
UI["1af"]["Position"] = UDim2.new(0.89493, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.LocalScript \\ --
UI["1b0"] = Instance.new("LocalScript", UI["1af"])


-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.ImageLabel \\ --
UI["1b1"] = Instance.new("ImageLabel", UI["1af"])
UI["1b1"]["BorderSizePixel"] = 0
UI["1b1"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b1"]["ScaleType"] = Enum.ScaleType.Fit
UI["1b1"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1b1"]["Image"] = [[rbxassetid://103867995087995]]
UI["1b1"]["Size"] = UDim2.new(0.19921, 0, 0.5, 0)
UI["1b1"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b1"]["BackgroundTransparency"] = 1
UI["1b1"]["Rotation"] = -180
UI["1b1"]["Position"] = UDim2.new(0.2, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.UICorner \\ --
UI["1b2"] = Instance.new("UICorner", UI["1af"])
UI["1b2"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.TextHolder \\ --
UI["1b3"] = Instance.new("ScrollingFrame", UI["1af"])
UI["1b3"]["Active"] = true
UI["1b3"]["ScrollingDirection"] = Enum.ScrollingDirection.X
UI["1b3"]["ZIndex"] = 3
UI["1b3"]["BorderSizePixel"] = 0
UI["1b3"]["CanvasSize"] = UDim2.new(10, 0, 1, 0)
UI["1b3"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b3"]["Name"] = [[TextHolder]]
UI["1b3"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1b3"]["Size"] = UDim2.new(0.46923, 0, 0.38317, 0)
UI["1b3"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b3"]["Position"] = UDim2.new(0.68, 0, 0.5, 0)
UI["1b3"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b3"]["ScrollBarThickness"] = 0
UI["1b3"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.TextHolder.TextLabel \\ --
UI["1b4"] = Instance.new("TextLabel", UI["1b3"])
UI["1b4"]["TextWrapped"] = true
UI["1b4"]["BorderSizePixel"] = 0
UI["1b4"]["TextXAlignment"] = Enum.TextXAlignment.Right
UI["1b4"]["TextTransparency"] = 0.08
UI["1b4"]["TextScaled"] = true
UI["1b4"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b4"]["TextSize"] = 14
UI["1b4"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["1b4"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b4"]["BackgroundTransparency"] = 1
UI["1b4"]["Size"] = UDim2.new(0.1, 0, 0.4, 0)
UI["1b4"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b4"]["Text"] = [[BLUE]]
UI["1b4"]["Position"] = UDim2.new(-0.06, 0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown \\ --
UI["1b5"] = Instance.new("Frame", UI["1af"])
UI["1b5"]["Visible"] = false
UI["1b5"]["ZIndex"] = 5
UI["1b5"]["BorderSizePixel"] = 0
UI["1b5"]["BackgroundColor3"] = Color3.fromRGB(58, 61, 77)
UI["1b5"]["Size"] = UDim2.new(1.226, 0, 1.42, 0)
UI["1b5"]["Position"] = UDim2.new(-0.23301, 0, 1.03584, 0)
UI["1b5"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b5"]["Name"] = [[DropDown]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.CanvasGroup \\ --
UI["1b6"] = Instance.new("CanvasGroup", UI["1b5"])
UI["1b6"]["ZIndex"] = 2
UI["1b6"]["BorderSizePixel"] = 0
UI["1b6"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b6"]["Size"] = UDim2.new(1, 0, 0.59697, 0)
UI["1b6"]["Position"] = UDim2.new(0, 0, 0.41, 0)
UI["1b6"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.CanvasGroup.UIGradient \\ --
UI["1b7"] = Instance.new("UIGradient", UI["1b6"])
UI["1b7"]["Rotation"] = -90
UI["1b7"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.447, 0.51875),NumberSequenceKeypoint.new(1.000, 1)}
UI["1b7"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(58, 61, 77)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(58, 61, 77))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.CanvasGroup.UICorner \\ --
UI["1b8"] = Instance.new("UICorner", UI["1b6"])
UI["1b8"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame \\ --
UI["1b9"] = Instance.new("ScrollingFrame", UI["1b5"])
UI["1b9"]["Active"] = true
UI["1b9"]["BorderSizePixel"] = 0
UI["1b9"]["CanvasSize"] = UDim2.new(0, 0, 6, 0)
UI["1b9"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1b9"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["1b9"]["ScrollBarImageColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b9"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1b9"]["ScrollBarThickness"] = 0
UI["1b9"]["BackgroundTransparency"] = 0.999

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.UIListLayout \\ --
UI["1ba"] = Instance.new("UIListLayout", UI["1b9"])
UI["1ba"]["Padding"] = UDim.new(-0.04, 0)
UI["1ba"]["SortOrder"] = Enum.SortOrder.LayoutOrder

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Blue \\ --
UI["1bb"] = Instance.new("TextButton", UI["1b9"])
UI["1bb"]["BorderSizePixel"] = 0
UI["1bb"]["TextSize"] = 14
UI["1bb"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1bb"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1bb"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1bb"]["Size"] = UDim2.new(1, 0, 0.167, 0)
UI["1bb"]["BackgroundTransparency"] = 0.999
UI["1bb"]["Name"] = [[Blue]]
UI["1bb"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1bb"]["Text"] = [[]]
UI["1bb"]["Position"] = UDim2.new(0, 0, 0.71772, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Blue.TextLabel \\ --
UI["1bc"] = Instance.new("TextLabel", UI["1bb"])
UI["1bc"]["TextWrapped"] = true
UI["1bc"]["BorderSizePixel"] = 0
UI["1bc"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1bc"]["TextScaled"] = true
UI["1bc"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1bc"]["TextSize"] = 14
UI["1bc"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["1bc"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1bc"]["BackgroundTransparency"] = 1
UI["1bc"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1bc"]["Size"] = UDim2.new(0.47505, 0, 0.26185, 0)
UI["1bc"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1bc"]["Text"] = [[BLUE]]
UI["1bc"]["Position"] = UDim2.new(0.598, 0, 0.489, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Blue.DisableLabel \\ --
UI["1bd"] = Instance.new("ImageLabel", UI["1bb"])
UI["1bd"]["BorderSizePixel"] = 0
UI["1bd"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1bd"]["ScaleType"] = Enum.ScaleType.Fit
UI["1bd"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1bd"]["Image"] = [[rbxassetid://139300301612224]]
UI["1bd"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["1bd"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1bd"]["BackgroundTransparency"] = 1
UI["1bd"]["Name"] = [[DisableLabel]]
UI["1bd"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Blue.Color \\ --
UI["1be"] = Instance.new("Frame", UI["1bb"])
UI["1be"]["ZIndex"] = 0
UI["1be"]["BorderSizePixel"] = 0
UI["1be"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["1be"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1be"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["1be"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1be"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1be"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Blue.Color.UICorner \\ --
UI["1bf"] = Instance.new("UICorner", UI["1be"])
UI["1bf"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Red \\ --
UI["1c0"] = Instance.new("TextButton", UI["1b9"])
UI["1c0"]["BorderSizePixel"] = 0
UI["1c0"]["TextSize"] = 14
UI["1c0"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c0"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c0"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1c0"]["Size"] = UDim2.new(1, 0, 0.167, 0)
UI["1c0"]["BackgroundTransparency"] = 0.999
UI["1c0"]["Name"] = [[Red]]
UI["1c0"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c0"]["Text"] = [[]]
UI["1c0"]["Position"] = UDim2.new(0, 0, 0.93397, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Red.TextLabel \\ --
UI["1c1"] = Instance.new("TextLabel", UI["1c0"])
UI["1c1"]["TextWrapped"] = true
UI["1c1"]["BorderSizePixel"] = 0
UI["1c1"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1c1"]["TextScaled"] = true
UI["1c1"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c1"]["TextSize"] = 14
UI["1c1"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["1c1"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c1"]["BackgroundTransparency"] = 1
UI["1c1"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1c1"]["Size"] = UDim2.new(0.475, 0, 0.262, 0)
UI["1c1"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c1"]["Text"] = [[RED]]
UI["1c1"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Red.DisableLabel \\ --
UI["1c2"] = Instance.new("ImageLabel", UI["1c0"])
UI["1c2"]["BorderSizePixel"] = 0
UI["1c2"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c2"]["ScaleType"] = Enum.ScaleType.Fit
UI["1c2"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1c2"]["Image"] = [[rbxassetid://139300301612224]]
UI["1c2"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["1c2"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c2"]["BackgroundTransparency"] = 1
UI["1c2"]["Name"] = [[DisableLabel]]
UI["1c2"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Red.Color \\ --
UI["1c3"] = Instance.new("Frame", UI["1c0"])
UI["1c3"]["ZIndex"] = 0
UI["1c3"]["BorderSizePixel"] = 0
UI["1c3"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["1c3"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1c3"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["1c3"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1c3"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c3"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Red.Color.UICorner \\ --
UI["1c4"] = Instance.new("UICorner", UI["1c3"])
UI["1c4"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Pink \\ --
UI["1c5"] = Instance.new("TextButton", UI["1b9"])
UI["1c5"]["BorderSizePixel"] = 0
UI["1c5"]["TextSize"] = 14
UI["1c5"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c5"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c5"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1c5"]["Size"] = UDim2.new(1, 0, 0.167, 0)
UI["1c5"]["BackgroundTransparency"] = 0.999
UI["1c5"]["Name"] = [[Pink]]
UI["1c5"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c5"]["Text"] = [[]]
UI["1c5"]["Position"] = UDim2.new(0, 0, 1.15023, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Pink.TextLabel \\ --
UI["1c6"] = Instance.new("TextLabel", UI["1c5"])
UI["1c6"]["TextWrapped"] = true
UI["1c6"]["BorderSizePixel"] = 0
UI["1c6"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1c6"]["TextScaled"] = true
UI["1c6"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c6"]["TextSize"] = 14
UI["1c6"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["1c6"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c6"]["BackgroundTransparency"] = 1
UI["1c6"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1c6"]["Size"] = UDim2.new(0.475, 0, 0.262, 0)
UI["1c6"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c6"]["Text"] = [[PINK]]
UI["1c6"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Pink.DisableLabel \\ --
UI["1c7"] = Instance.new("ImageLabel", UI["1c5"])
UI["1c7"]["BorderSizePixel"] = 0
UI["1c7"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1c7"]["ScaleType"] = Enum.ScaleType.Fit
UI["1c7"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1c7"]["Image"] = [[rbxassetid://139300301612224]]
UI["1c7"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["1c7"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c7"]["BackgroundTransparency"] = 1
UI["1c7"]["Name"] = [[DisableLabel]]
UI["1c7"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Pink.Color \\ --
UI["1c8"] = Instance.new("Frame", UI["1c5"])
UI["1c8"]["ZIndex"] = 0
UI["1c8"]["BorderSizePixel"] = 0
UI["1c8"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["1c8"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1c8"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["1c8"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1c8"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1c8"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Pink.Color.UICorner \\ --
UI["1c9"] = Instance.new("UICorner", UI["1c8"])
UI["1c9"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Green \\ --
UI["1ca"] = Instance.new("TextButton", UI["1b9"])
UI["1ca"]["BorderSizePixel"] = 0
UI["1ca"]["TextSize"] = 14
UI["1ca"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1ca"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1ca"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1ca"]["Size"] = UDim2.new(1, 0, 0.167, 0)
UI["1ca"]["BackgroundTransparency"] = 0.999
UI["1ca"]["Name"] = [[Green]]
UI["1ca"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1ca"]["Text"] = [[]]
UI["1ca"]["Position"] = UDim2.new(0, 0, 1.15023, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Green.TextLabel \\ --
UI["1cb"] = Instance.new("TextLabel", UI["1ca"])
UI["1cb"]["TextWrapped"] = true
UI["1cb"]["BorderSizePixel"] = 0
UI["1cb"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1cb"]["TextScaled"] = true
UI["1cb"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1cb"]["TextSize"] = 14
UI["1cb"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Medium, Enum.FontStyle.Normal)
UI["1cb"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1cb"]["BackgroundTransparency"] = 1
UI["1cb"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1cb"]["Size"] = UDim2.new(0.475, 0, 0.262, 0)
UI["1cb"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1cb"]["Text"] = [[GREEN]]
UI["1cb"]["Position"] = UDim2.new(0.59848, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Green.DisableLabel \\ --
UI["1cc"] = Instance.new("ImageLabel", UI["1ca"])
UI["1cc"]["BorderSizePixel"] = 0
UI["1cc"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1cc"]["ScaleType"] = Enum.ScaleType.Fit
UI["1cc"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1cc"]["Image"] = [[rbxassetid://139300301612224]]
UI["1cc"]["Size"] = UDim2.new(0.13454, 0, 0.39351, 0)
UI["1cc"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1cc"]["BackgroundTransparency"] = 1
UI["1cc"]["Name"] = [[DisableLabel]]
UI["1cc"]["Position"] = UDim2.new(0.23037, 0, 0.48856, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Green.Color \\ --
UI["1cd"] = Instance.new("Frame", UI["1ca"])
UI["1cd"]["ZIndex"] = 0
UI["1cd"]["BorderSizePixel"] = 0
UI["1cd"]["BackgroundColor3"] = Color3.fromRGB(34, 33, 39)
UI["1cd"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1cd"]["Size"] = UDim2.new(0.8, 0, 0.58, 0)
UI["1cd"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1cd"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1cd"]["Name"] = [[Color]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.ScrollingFrame.Green.Color.UICorner \\ --
UI["1ce"] = Instance.new("UICorner", UI["1cd"])
UI["1ce"]["CornerRadius"] = UDim.new(0.2, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.DropDown.UICorner \\ --
UI["1cf"] = Instance.new("UICorner", UI["1b5"])
UI["1cf"]["CornerRadius"] = UDim.new(0.22, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.select1 \\ --
UI["1d0"] = Instance.new("CanvasGroup", UI["1af"])
UI["1d0"]["Visible"] = false
UI["1d0"]["ZIndex"] = 3
UI["1d0"]["BorderSizePixel"] = 0
UI["1d0"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1d0"]["Size"] = UDim2.new(1, 0, 0, 0)
UI["1d0"]["Position"] = UDim2.new(0, 0, 1.1, 0)
UI["1d0"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d0"]["Name"] = [[select1]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.select1.UICorner \\ --
UI["1d1"] = Instance.new("UICorner", UI["1d0"])
UI["1d1"]["CornerRadius"] = UDim.new(0.12, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.select1.UIListLayout \\ --
UI["1d2"] = Instance.new("UIListLayout", UI["1d0"])
UI["1d2"]["HorizontalAlignment"] = Enum.HorizontalAlignment.Center
UI["1d2"]["Padding"] = UDim.new(0.18, 0)
UI["1d2"]["VerticalAlignment"] = Enum.VerticalAlignment.Center
UI["1d2"]["SortOrder"] = Enum.SortOrder.LayoutOrder

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.select1.blue \\ --
UI["1d3"] = Instance.new("TextButton", UI["1d0"])
UI["1d3"]["TextWrapped"] = true
UI["1d3"]["BorderSizePixel"] = 0
UI["1d3"]["TextSize"] = 14
UI["1d3"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1d3"]["TextScaled"] = true
UI["1d3"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["1d3"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1d3"]["Size"] = UDim2.new(0.9, 0, 0.15, 0)
UI["1d3"]["BackgroundTransparency"] = 1
UI["1d3"]["Name"] = [[blue]]
UI["1d3"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d3"]["Text"] = [[Blue]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.select1.green \\ --
UI["1d4"] = Instance.new("TextButton", UI["1d0"])
UI["1d4"]["TextWrapped"] = true
UI["1d4"]["BorderSizePixel"] = 0
UI["1d4"]["TextSize"] = 14
UI["1d4"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1d4"]["TextScaled"] = true
UI["1d4"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["1d4"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1d4"]["Size"] = UDim2.new(0.9, 0, 0.15, 0)
UI["1d4"]["BackgroundTransparency"] = 1
UI["1d4"]["Name"] = [[green]]
UI["1d4"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d4"]["Text"] = [[Green]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.select1.pink \\ --
UI["1d5"] = Instance.new("TextButton", UI["1d0"])
UI["1d5"]["TextWrapped"] = true
UI["1d5"]["BorderSizePixel"] = 0
UI["1d5"]["TextSize"] = 14
UI["1d5"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1d5"]["TextScaled"] = true
UI["1d5"]["BackgroundColor3"] = Color3.fromRGB(21, 23, 27)
UI["1d5"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1d5"]["Size"] = UDim2.new(0.9, 0, 0.15, 0)
UI["1d5"]["BackgroundTransparency"] = 1
UI["1d5"]["Name"] = [[pink]]
UI["1d5"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d5"]["Text"] = [[Pink]]

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.CanvasGroup \\ --
UI["1d6"] = Instance.new("CanvasGroup", UI["111"])
UI["1d6"]["ZIndex"] = 2
UI["1d6"]["BorderSizePixel"] = 0
UI["1d6"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1d6"]["Size"] = UDim2.new(0.93061, 0, 0.47263, 0)
UI["1d6"]["Position"] = UDim2.new(0.035, 0, 0.52635, 0)
UI["1d6"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.CanvasGroup.UIGradient \\ --
UI["1d7"] = Instance.new("UIGradient", UI["1d6"])
UI["1d7"]["Rotation"] = -90
UI["1d7"]["Transparency"] = NumberSequence.new{NumberSequenceKeypoint.new(0.000, 0),NumberSequenceKeypoint.new(0.547, 0.38125),NumberSequenceKeypoint.new(1.000, 1)}
UI["1d7"]["Color"] = ColorSequence.new{ColorSequenceKeypoint.new(0.000, Color3.fromRGB(32, 34, 43)),ColorSequenceKeypoint.new(1.000, Color3.fromRGB(32, 34, 43))}

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton \\ --
UI["1d8"] = Instance.new("TextButton", UI["111"])
UI["1d8"]["BorderSizePixel"] = 0
UI["1d8"]["TextSize"] = 14
UI["1d8"]["TextColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d8"]["BackgroundColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d8"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1d8"]["ZIndex"] = 5
UI["1d8"]["Size"] = UDim2.new(1, 0, 1, 0)
UI["1d8"]["BackgroundTransparency"] = 0.6
UI["1d8"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d8"]["Text"] = [[]]
UI["1d8"]["Visible"] = false

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup \\ --
UI["1d9"] = Instance.new("CanvasGroup", UI["1d8"])
UI["1d9"]["BorderSizePixel"] = 0
UI["1d9"]["BackgroundColor3"] = Color3.fromRGB(22, 24, 27)
UI["1d9"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1d9"]["Size"] = UDim2.new(0.5, 0, 0.7, 0)
UI["1d9"]["Position"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1d9"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1d9"]["BackgroundTransparency"] = 0.05

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.UICorner \\ --
UI["1da"] = Instance.new("UICorner", UI["1d9"])
UI["1da"]["CornerRadius"] = UDim.new(0.05, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.TextLabel \\ --
UI["1db"] = Instance.new("TextLabel", UI["1d9"])
UI["1db"]["TextWrapped"] = true
UI["1db"]["BorderSizePixel"] = 0
UI["1db"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1db"]["TextScaled"] = true
UI["1db"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1db"]["TextSize"] = 14
UI["1db"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.Bold, Enum.FontStyle.Normal)
UI["1db"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1db"]["BackgroundTransparency"] = 1
UI["1db"]["Size"] = UDim2.new(0.6, 0, 0.05, 0)
UI["1db"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1db"]["Text"] = [[Colorize UI]]
UI["1db"]["Position"] = UDim2.new(0.06352, 0, 0.06498, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Blue \\ --
UI["1dc"] = Instance.new("TextButton", UI["1d9"])
UI["1dc"]["TextWrapped"] = true
UI["1dc"]["BorderSizePixel"] = 0
UI["1dc"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1dc"]["TextSize"] = 14
UI["1dc"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1dc"]["TextScaled"] = true
UI["1dc"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1dc"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1dc"]["Size"] = UDim2.new(0.88316, 0, 0.1, 0)
UI["1dc"]["Name"] = [[Blue]]
UI["1dc"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1dc"]["Text"] = [[]]
UI["1dc"]["Position"] = UDim2.new(0.06406, 0, 0.23977, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Blue.UICorner \\ --
UI["1dd"] = Instance.new("UICorner", UI["1dc"])
UI["1dd"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Blue.TextLabel \\ --
UI["1de"] = Instance.new("TextLabel", UI["1dc"])
UI["1de"]["TextWrapped"] = true
UI["1de"]["BorderSizePixel"] = 0
UI["1de"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1de"]["TextScaled"] = true
UI["1de"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1de"]["TextSize"] = 14
UI["1de"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["1de"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1de"]["BackgroundTransparency"] = 1
UI["1de"]["AnchorPoint"] = Vector2.new(0, 0.5)
UI["1de"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1de"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1de"]["Text"] = [[Blue]]
UI["1de"]["Position"] = UDim2.new(0.05, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Green \\ --
UI["1df"] = Instance.new("TextButton", UI["1d9"])
UI["1df"]["TextWrapped"] = true
UI["1df"]["BorderSizePixel"] = 0
UI["1df"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1df"]["TextSize"] = 14
UI["1df"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1df"]["TextScaled"] = true
UI["1df"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1df"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1df"]["Size"] = UDim2.new(0.88316, 0, 0.1, 0)
UI["1df"]["Name"] = [[Green]]
UI["1df"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1df"]["Text"] = [[]]
UI["1df"]["Position"] = UDim2.new(0.064, 0, 0.393, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Green.UICorner \\ --
UI["1e0"] = Instance.new("UICorner", UI["1df"])
UI["1e0"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Green.TextLabel \\ --
UI["1e1"] = Instance.new("TextLabel", UI["1df"])
UI["1e1"]["TextWrapped"] = true
UI["1e1"]["BorderSizePixel"] = 0
UI["1e1"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1e1"]["TextScaled"] = true
UI["1e1"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e1"]["TextSize"] = 14
UI["1e1"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["1e1"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e1"]["BackgroundTransparency"] = 1
UI["1e1"]["AnchorPoint"] = Vector2.new(0, 0.5)
UI["1e1"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1e1"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e1"]["Text"] = [[Green]]
UI["1e1"]["Position"] = UDim2.new(0.05, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Red \\ --
UI["1e2"] = Instance.new("TextButton", UI["1d9"])
UI["1e2"]["TextWrapped"] = true
UI["1e2"]["BorderSizePixel"] = 0
UI["1e2"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1e2"]["TextSize"] = 14
UI["1e2"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e2"]["TextScaled"] = true
UI["1e2"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1e2"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1e2"]["Size"] = UDim2.new(0.88316, 0, 0.1, 0)
UI["1e2"]["Name"] = [[Red]]
UI["1e2"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e2"]["Text"] = [[]]
UI["1e2"]["Position"] = UDim2.new(0.06406, 0, 0.55766, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Red.UICorner \\ --
UI["1e3"] = Instance.new("UICorner", UI["1e2"])
UI["1e3"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Red.TextLabel \\ --
UI["1e4"] = Instance.new("TextLabel", UI["1e2"])
UI["1e4"]["TextWrapped"] = true
UI["1e4"]["BorderSizePixel"] = 0
UI["1e4"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1e4"]["TextScaled"] = true
UI["1e4"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e4"]["TextSize"] = 14
UI["1e4"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["1e4"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e4"]["BackgroundTransparency"] = 1
UI["1e4"]["AnchorPoint"] = Vector2.new(0, 0.5)
UI["1e4"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1e4"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e4"]["Text"] = [[Red]]
UI["1e4"]["Position"] = UDim2.new(0.05, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Pink \\ --
UI["1e5"] = Instance.new("TextButton", UI["1d9"])
UI["1e5"]["TextWrapped"] = true
UI["1e5"]["BorderSizePixel"] = 0
UI["1e5"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1e5"]["TextSize"] = 14
UI["1e5"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e5"]["TextScaled"] = true
UI["1e5"]["BackgroundColor3"] = Color3.fromRGB(51, 54, 68)
UI["1e5"]["FontFace"] = Font.new([[rbxasset://fonts/families/SourceSansPro.json]], Enum.FontWeight.Regular, Enum.FontStyle.Normal)
UI["1e5"]["Size"] = UDim2.new(0.88316, 0, 0.1, 0)
UI["1e5"]["Name"] = [[Pink]]
UI["1e5"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e5"]["Text"] = [[]]
UI["1e5"]["Position"] = UDim2.new(0.064, 0, 0.709, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Pink.UICorner \\ --
UI["1e6"] = Instance.new("UICorner", UI["1e5"])
UI["1e6"]["CornerRadius"] = UDim.new(0.3, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.Pink.TextLabel \\ --
UI["1e7"] = Instance.new("TextLabel", UI["1e5"])
UI["1e7"]["TextWrapped"] = true
UI["1e7"]["BorderSizePixel"] = 0
UI["1e7"]["TextXAlignment"] = Enum.TextXAlignment.Left
UI["1e7"]["TextScaled"] = true
UI["1e7"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e7"]["TextSize"] = 14
UI["1e7"]["FontFace"] = Font.new([[rbxassetid://12187365977]], Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
UI["1e7"]["TextColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e7"]["BackgroundTransparency"] = 1
UI["1e7"]["AnchorPoint"] = Vector2.new(0, 0.5)
UI["1e7"]["Size"] = UDim2.new(0.5, 0, 0.5, 0)
UI["1e7"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e7"]["Text"] = [[Pink]]
UI["1e7"]["Position"] = UDim2.new(0.05, 0, 0.5, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.TextButton.CanvasGroup.ImageButton \\ --
UI["1e8"] = Instance.new("ImageButton", UI["1d9"])
UI["1e8"]["BorderSizePixel"] = 0
UI["1e8"]["ScaleType"] = Enum.ScaleType.Fit
UI["1e8"]["ImageTransparency"] = 0.2
UI["1e8"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e8"]["AnchorPoint"] = Vector2.new(1, 0)
UI["1e8"]["Image"] = [[rbxassetid://78391259860999]]
UI["1e8"]["Size"] = UDim2.new(0.05, 0, 0.1, 0)
UI["1e8"]["BackgroundTransparency"] = 1
UI["1e8"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e8"]["Position"] = UDim2.new(0.94781, 0, 0.03772, 0)

-- // StarterGui.! | FluxusZ - Minimal.OpenUI.ImageLabel \\ --
UI["1e9"] = Instance.new("ImageLabel", UI["a"])
UI["1e9"]["ZIndex"] = 2
UI["1e9"]["BorderSizePixel"] = 0
UI["1e9"]["BackgroundColor3"] = Color3.fromRGB(255, 255, 255)
UI["1e9"]["AnchorPoint"] = Vector2.new(0.5, 0.5)
UI["1e9"]["Image"] = [[rbxassetid://76793970636872]]
UI["1e9"]["Size"] = UDim2.new(0.64243, 0, 0.64243, 0)
UI["1e9"]["BorderColor3"] = Color3.fromRGB(0, 0, 0)
UI["1e9"]["BackgroundTransparency"] = 1
UI["1e9"]["Rotation"] = 45
UI["1e9"]["Position"] = UDim2.new(0.48, 0, 0.54, 0)

-- ===================== Command tab, small transparent draggable window =====================
-- Everything below runs once, after the original GUI tree is built and before the original scripts start.
do
	local UIS = game:GetService("UserInputService")
	local TweenService = game:GetService("TweenService")
	local RunService = game:GetService("RunService")

	local CFG = {
		BASE_W = 582, -- the window is laid out at this size and shrunk with a UIScale (keeps every original proportion)
		BASE_H = 360,
		SCALE_PC = 0.74, -- default window scale on a mouse and keyboard device
		SCALE_TOUCH = 0.62, -- default on a touch device (was 0.86, which covered most of a phone screen)
		SCALE_MIN = 0.45,
		SCALE_MAX = 1.4,
		SCALE_STEP = 0.08, -- the - and + buttons in the header
		CARD_GLASS = 0.5, -- Home / Settings cards: they keep a faint fill so their controls stay readable
		PRIORITY = { "fly", "walkspeed", "jumppower", "equiptools", "bhop", "loopwalkspeed", "loopjumppower", "cframefly", "bypassfly", "invisible" },
		NEEDS_VALUE = { walkspeed = true, jumppower = true, loopwalkspeed = true, loopjumppower = true }, -- tap fills the line instead of running
		PANEL_CMD = { invisible = true }, -- tap always runs it: it opens / toggles its own panel
	}

	local ACCENT = Color3.fromRGB(105, 143, 242)
	local CARD = Color3.fromRGB(34, 33, 39)
	local CHIP = Color3.fromRGB(56, 59, 74)
	local DIM = Color3.fromRGB(133, 139, 175)
	local WHITE = Color3.fromRGB(255, 255, 255)
	local W = Enum.FontWeight
	local ff = Engine.ff

	local function mk(class, props, parent)
		local o = Instance.new(class)
		for k, v in pairs(props) do
			o[k] = v
		end
		o.Parent = parent
		return o
	end

	local Root = UI["1"]
	local OpenBtn = UI["a"]
	local Main = UI["e"]
	local SideBar = UI["3a"]
	local Window = UI["59"]
	local Page = UI["95"] -- the old Editor page, now the Command page
	local Home = UI["5e"]
	local Settings = UI["111"]

	-- ---- root gui ----
	Root.ResetOnSpawn = false
	Root.Name = "FluxusAdminWindow" -- the sweep at the top of the script looks for this name
	Root.DisplayOrder = 998 -- under the notification toasts (999)

	-- ---- structure: the glow / anchor helpers belonged to the old full-screen open animation ----
	UI["6"]:Destroy()
	UI["9"]:Destroy()
	local aspect = Main:FindFirstChildOfClass("UIAspectRatioConstraint")
	if aspect then
		aspect:Destroy()
	end

	-- the window used to be a child of the F button and grew out of it; it is now its own small floating window
	Main.Parent = Root
	Main.AnchorPoint = Vector2.new(0.5, 0.5)
	Main.Size = UDim2.fromOffset(CFG.BASE_W, CFG.BASE_H)
	Main.Position = UDim2.new(0.5, 0, 0.5, 24)
	Main.ZIndex = 2
	Main.Visible = false
	Main.GroupTransparency = 1
	local Scaler = mk("UIScale", { Name = "WindowScale", Scale = CFG.SCALE_PC }, Main)

	OpenBtn.ZIndex = 10
	OpenBtn.Size = UDim2.fromOffset(46, 45)
	OpenBtn.Position = UDim2.new(0.5, 0, 0, 32)
	OpenBtn.Draggable = false -- replaced by the touch-aware drag below

	-- ---- fully transparent background ----
	Main.BackgroundTransparency = 1
	for _, o in ipairs({ Window, SideBar, UI["5b"], UI["5c"], UI["5d"] }) do
		o.BackgroundTransparency = 1
	end
	for _, id in ipairs({ "46", "4b", "50", "55" }) do -- sidebar tab buttons: faint glass chips
		UI[id].BackgroundTransparency = 0.4
	end
	for _, pageRoot in ipairs({ Home, Settings }) do
		for _, d in ipairs(pageRoot:GetDescendants()) do
			if d:IsA("GuiObject") and not d:IsA("TextBox") and d.BackgroundTransparency < 0.05 then
				d.BackgroundTransparency = CFG.CARD_GLASS
			end
		end
	end

	-- ---- the Editor tab becomes the Command tab ----
	local tabBtn, tabIcon = UI["50"], UI["53"]
	tabIcon.Image = ""
	local tabGlyph = mk("TextLabel", {
		Name = "CmdGlyph",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 1, 0),
		FontFace = ff(W.Bold),
		TextSize = 17,
		Text = ">_",
		TextColor3 = tabIcon.ImageColor3,
		ZIndex = 3,
	}, tabBtn)
	tabIcon:GetPropertyChangedSignal("ImageColor3"):Connect(function()
		tabGlyph.TextColor3 = tabIcon.ImageColor3
	end)

	-- the sidebar script starts on Home; the Command tab is the landing page, so the indicator starts on it
	UI["42"].Position = UDim2.new(-0.065, 0, 0.43, 0)

	-- ---- header: drag handle, title ----
	local Header = mk("TextButton", {
		Name = "Header",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Position = UDim2.new(0.10703, 0, 0, 0),
		Size = UDim2.new(0.89297, 0, 0.17848, 0),
		ZIndex = 6,
	}, Main)
	local grip = mk("Frame", {
		BackgroundColor3 = DIM,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 7),
		Size = UDim2.fromOffset(40, 4),
		ZIndex = 7,
	}, Header)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, grip)
	local Title = mk("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 8, 0, 22),
		Size = UDim2.new(1, -90, 0, 24),
		FontFace = ff(W.ExtraBold),
		TextSize = 18,
		TextColor3 = ACCENT,
		TextStrokeTransparency = 0.7,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "COMMAND",
		ZIndex = 7,
	}, Header)

	-- (the UI size - / + used to sit here; they live in the Settings tab now, so the header stays clear)

	-- ---- scale + position helpers ----
	local userScale
	local refreshSizeUI -- assigned with the Settings size row below
	local function targetScale()
		local vp = Root.AbsoluteSize
		if vp.X < 50 or vp.Y < 50 then
			vp = Vector2.new(800, 400)
		end
		local cap = userScale or (UIS.TouchEnabled and CFG.SCALE_TOUCH or CFG.SCALE_PC)
		local fit = math.min((vp.X - 12) / CFG.BASE_W, (vp.Y - 12) / CFG.BASE_H)
		return math.clamp(math.min(cap, fit), CFG.SCALE_MIN, CFG.SCALE_MAX)
	end

	local function clampToScreen(obj)
		local vp = Root.AbsoluteSize
		if vp.X < 50 or vp.Y < 50 then
			return
		end
		local half = obj.AbsoluteSize / 2
		local c = obj.AbsolutePosition + half
		local cx = math.clamp(c.X, half.X, math.max(half.X, vp.X - half.X))
		local cy = math.clamp(c.Y, half.Y, math.max(half.Y, vp.Y - half.Y))
		obj.Position = UDim2.fromOffset(cx, cy)
	end

	local function applyScale()
		Scaler.Scale = targetScale()
		task.defer(clampToScreen, Main)
		if refreshSizeUI then
			refreshSizeUI()
		end
	end

	local function stepScale(dir)
		userScale = math.clamp(Scaler.Scale + dir * CFG.SCALE_STEP, CFG.SCALE_MIN, CFG.SCALE_MAX)
		applyScale()
	end
	-- ---- Settings tab: UI size row right under Unlock FPS, the same - / + as the header ----
	local sizeRow = mk("Frame", {
		Name = "UISize",
		BackgroundColor3 = Color3.fromRGB(21, 23, 27),
		BackgroundTransparency = CFG.CARD_GLASS,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 38), -- real height is synced to the Unlock FPS row below
		LayoutOrder = 3, -- Unlock FPS is 2; every row after it is hidden
	}, UI["15d"])
	mk("UICorner", { CornerRadius = UDim.new(0.25, 0) }, sizeRow)
	mk("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		TextWrapped = true,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = UI["160"].FontFace,
		TextColor3 = WHITE,
		Size = UDim2.new(0.19309, 0, 0.19409, 0),
		Position = UDim2.new(0.03, 0, 0.237, 0),
		Text = "UI Size",
	}, sizeRow)
	mk("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		TextWrapped = true,
		TextScaled = true,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = UI["161"].FontFace,
		TextColor3 = WHITE,
		Size = UDim2.new(0.21697, 0, 0.16304, 0),
		Position = UDim2.new(0.03, 0, 0.533, 0),
		Text = 'Scales the <font color="rgb(105, 143, 243)">Window</font>',
	}, sizeRow)

	local sizeCtl = mk("Frame", {
		Name = "SizeControls",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0.97, 0, 0.5, 0),
		Size = UDim2.new(0.34, 0, 0.62, 0),
	}, sizeRow)
	mk("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0.04, 0),
	}, sizeCtl)

	local function sizeStepButton(text, order, dir)
		local b = mk("TextButton", {
			LayoutOrder = order,
			Text = text,
			AutoButtonColor = false,
			BackgroundColor3 = CHIP,
			BackgroundTransparency = 0.25,
			BorderSizePixel = 0,
			Size = UDim2.new(0.28, 0, 1, 0),
			FontFace = ff(W.Bold),
			TextScaled = true,
			TextColor3 = WHITE,
			ZIndex = 2,
		}, sizeCtl)
		mk("UICorner", { CornerRadius = UDim.new(0.3, 0) }, b)
		mk("UITextSizeConstraint", { MaxTextSize = 20 }, b)
		b.MouseButton1Click:Connect(function()
			stepScale(dir)
		end)
		return b
	end
	local sizeDown = sizeStepButton("-", 1, -1)
	local sizeReadout = mk("TextLabel", {
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		Size = UDim2.new(0.36, 0, 1, 0),
		FontFace = ff(W.Bold),
		TextScaled = true,
		TextColor3 = ACCENT,
		Text = "",
		ZIndex = 2,
	}, sizeCtl)
	mk("UITextSizeConstraint", { MaxTextSize = 16 }, sizeReadout)
	local sizeUp = sizeStepButton("+", 3, 1)

	refreshSizeUI = function()
		local s = Scaler.Scale
		sizeReadout.Text = math.floor(s * 100 + 0.5) .. "%"
		sizeDown.TextTransparency = s <= CFG.SCALE_MIN + 0.001 and 0.6 or 0
		sizeUp.TextTransparency = s >= CFG.SCALE_MAX - 0.001 and 0.6 or 0
	end
	refreshSizeUI()

	-- same height as the Unlock FPS row, whatever the window scale (absolute size includes the UIScale, offsets do not)
	local fpsRow = UI["15e"]
	local function syncSizeRow()
		local abs = fpsRow.AbsoluteSize.Y
		if abs > 4 then
			sizeRow.Size = UDim2.new(1, 0, 0, math.floor(abs / math.max(Scaler.Scale, 0.01) + 0.5))
		end
	end
	fpsRow:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncSizeRow)
	Scaler:GetPropertyChangedSignal("Scale"):Connect(syncSizeRow)
	syncSizeRow()
	Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		applyScale()
		clampToScreen(OpenBtn)
	end)

	-- ---- drag (mouse and touch). target is centre-anchored. The tap itself is left to the button's own Activated
	-- signal; this only moves the target and reports (state.moved) whether the last press turned into a drag. ----
	local function makeDrag(handle, target, onPress, onRelease, onTap)
		local state = { moved = false }
		local finishCurrent -- ends the press in progress, or nil when idle
		handle.InputBegan:Connect(function(input)
			local t = input.UserInputType
			if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then
				return
			end
			-- a press whose release was never delivered (finger lifted over another gui, focus change, camera drag)
			-- must never lock the handle: a newer press always closes the older one first
			if finishCurrent then
				finishCurrent()
			end
			state.moved = false
			if onPress then
				onPress()
			end
			local start = input.Position
			local center = target.AbsolutePosition + target.AbsoluteSize / 2
			local moveConn, endConn, stateConn
			local done = false
			local function finish(clean)
				if done then
					return
				end
				done = true
				finishCurrent = nil
				moveConn:Disconnect()
				endConn:Disconnect()
				stateConn:Disconnect()
				if onRelease then
					onRelease()
				end
				-- a clean release that did not turn into a drag is a tap. It is detected here and not through
				-- Activated, which a busy game gui or a finger that slips off the icon can swallow.
				if clean and not state.moved and onTap then
					task.spawn(function()
						local ok, err = pcall(onTap)
						if not ok then
							warn("[FluxusAdmin] tap error: " .. tostring(err))
						end
					end)
				end
			end
			finishCurrent = finish
			task.delay(10, function() -- a release that never arrives must not hold the icon forever
				if finishCurrent == finish then
					finish()
				end
			end)
			moveConn = UIS.InputChanged:Connect(function(i)
				if i.UserInputType ~= Enum.UserInputType.MouseMovement and not (t == Enum.UserInputType.Touch and i == input) then
					return
				end
				if t == Enum.UserInputType.MouseButton1 and not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
					return finish(true) -- mouse released somewhere we never heard about
				end
				local d = i.Position - start
				if not state.moved and d.Magnitude > 6 then
					state.moved = true
				end
				if state.moved then
					local vp = Root.AbsoluteSize
					local half = target.AbsoluteSize / 2
					target.Position = UDim2.fromOffset(
						math.clamp(center.X + d.X, half.X, math.max(half.X, vp.X - half.X)),
						math.clamp(center.Y + d.Y, half.Y, math.max(half.Y, vp.Y - half.Y))
					)
				end
			end)
			-- the release can arrive through either signal; whichever comes first ends the press
			stateConn = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					finish(true)
				end
			end)
			endConn = UIS.InputEnded:Connect(function(i)
				if i == input then
					finish(true)
				end
			end)
		end)
		UIS.WindowFocusReleased:Connect(function()
			if finishCurrent then
				finishCurrent()
			end
		end)
		return state
	end

	-- ---- open / close ----
	local opened = false
	local lastToggle = 0
	local FADE = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local PRESS = TweenInfo.new(0.35, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)

	local function setOpen(v)
		opened = v
		lastToggle = os.clock()
		if v then
			applyScale()
			Main.Visible = true
			TweenService:Create(Main, FADE, { GroupTransparency = 0 }):Play()
		else
			TweenService:Create(Main, FADE, { GroupTransparency = 1 }):Play()
			task.delay(0.22, function()
				if not opened then
					Main.Visible = false
				end
			end)
		end
	end

	local openPressed, openEvent = false, 0
	makeDrag(OpenBtn, OpenBtn, function()
		openPressed, openEvent = true, os.clock()
		TweenService:Create(OpenBtn, PRESS, { Size = UDim2.fromOffset(37, 37) }):Play()
	end, function()
		openPressed, openEvent = false, os.clock()
		TweenService:Create(OpenBtn, PRESS, { Size = UDim2.fromOffset(46, 45) }):Play()
	end, function()
		setOpen(not opened)
	end)
	makeDrag(Header, Main)
	makeDrag(UI["3e"], Main) -- the logo at the top of the sidebar drags too

	-- close button: same hover / press feel as the other sidebar buttons, then close
	do
		local btn = UI["4b"]
		local base = btn.Size
		local function scaled(s)
			return TweenService:Create(btn, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
				Size = UDim2.new(base.X.Scale * s, base.X.Offset * s, base.Y.Scale * s, base.Y.Offset * s),
			})
		end
		btn.MouseEnter:Connect(function()
			scaled(1.1):Play()
		end)
		btn.MouseLeave:Connect(function()
			scaled(1):Play()
		end)
		btn.MouseButton1Click:Connect(function()
			scaled(0.9):Play()
			task.delay(0.2, function()
				scaled(1):Play()
			end)
			setOpen(false)
		end)
	end

	-- ---- Command page (lives in the old Editor frame) ----
	Page.BackgroundTransparency = 1
	Page.Visible = false

	local Bar = mk("Frame", {
		Name = "CmdBar",
		BackgroundColor3 = CARD,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 4, 0, 2),
		Size = UDim2.new(1, -8, 0, 44),
	}, Page)
	mk("UICorner", { CornerRadius = UDim.new(0, 12) }, Bar)
	mk("UIStroke", { Color = ACCENT, Thickness = 1, Transparency = 0.55, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, Bar)

	local Input = mk("TextBox", {
		Name = "Input",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(1, -86, 1, 0),
		ClearTextOnFocus = false,
		MultiLine = false,
		ClipsDescendants = true,
		FontFace = ff(W.Medium),
		TextSize = 18,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		PlaceholderColor3 = DIM,
		PlaceholderText = "command  (fly 60 ; ws 50)",
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		ZIndex = 3,
	}, Bar)

	local RunBtn = mk("TextButton", {
		Name = "Run",
		Text = "RUN",
		AutoButtonColor = false,
		BackgroundColor3 = ACCENT,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.fromOffset(62, 34),
		FontFace = ff(W.ExtraBold),
		TextSize = 14,
		TextColor3 = WHITE,
		ZIndex = 3,
	}, Bar)
	mk("UICorner", { CornerRadius = UDim.new(0, 10) }, RunBtn)

	local List = mk("ScrollingFrame", {
		Name = "CmdList",
		Active = true,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 4, 0, 52),
		Size = UDim2.new(1, -8, 1, -54),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = ACCENT,
		ScrollBarImageTransparency = 0.3,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
	}, Page)
	mk("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, List)
	mk("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, List)

	local function esc(s)
		return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
	end

	local function sectionLabel(text, order)
		return mk("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 20),
			FontFace = ff(W.ExtraBold),
			TextSize = 13,
			TextColor3 = DIM,
			TextStrokeTransparency = 0.7,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = text,
			LayoutOrder = order,
		}, List)
	end

	-- rows: important commands first (in the order requested), then every other command alphabetically
	local rows = {}
	local isPriority = {}
	for i, n in ipairs(CFG.PRIORITY) do
		isPriority[n] = i
	end

	local secImportant = sectionLabel("IMPORTANT", 0)
	local secMore = sectionLabel("ALL COMMANDS", 500)

	local function needsValue(d)
		local name = d.names[1]
		return CFG.NEEDS_VALUE[name] == true or (d.usage ~= "" and d.usage:find("<", 1, true) ~= nil)
	end

	local function makeRow(d, base)
		local name = d.names[1]
		local fill = needsValue(d)
		local row = mk("TextButton", {
			Name = "row_" .. name,
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = CARD,
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 54),
			LayoutOrder = base,
		}, List)
		mk("UICorner", { CornerRadius = UDim.new(0, 12) }, row)

		local nameLabel = mk("TextLabel", {
			BackgroundTransparency = 1,
			RichText = true,
			Position = UDim2.new(0, 14, 0, 7),
			Size = UDim2.new(1, -96, 0, 22),
			FontFace = ff(W.Bold),
			TextSize = 18,
			TextColor3 = WHITE,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = string.format('%s  <font color="rgb(133,139,175)">%s</font>', esc(name), esc(d.usage)),
			ZIndex = 3,
		}, row)

		local also = ""
		if #d.names > 1 then
			also = "  (" .. table.concat(d.names, ", ", 2) .. ")"
		end
		mk("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 14, 0, 30),
			Size = UDim2.new(1, -96, 0, 18),
			FontFace = ff(W.Medium),
			TextSize = 14,
			TextColor3 = DIM,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = d.desc .. also,
			ZIndex = 3,
		}, row)

		local pill = mk("TextLabel", {
			BackgroundColor3 = CHIP,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(56, 28),
			FontFace = ff(W.ExtraBold),
			TextSize = 14,
			TextColor3 = DIM,
			Text = fill and "SET" or "RUN",
			ZIndex = 3,
		}, row)
		mk("UICorner", { CornerRadius = UDim.new(0, 9) }, pill)

		local r = { d = d, name = name, row = row, pill = pill, fill = fill, base = base }
		rows[#rows + 1] = r
		return r
	end

	local rest = {}
	for _, d in ipairs(Engine.order) do
		local n = d.names[1]
		if isPriority[n] then
			makeRow(d, isPriority[n])
		else
			-- the off twin of a switchable command (unfly, unbhop ...) is reached by tapping its ON row, so it gets no row
			local base = n:sub(1, 2) == "un" and Engine.cmds[n:sub(3)]
			if not (base and Engine.isToggle(base.names[1])) then
				rest[#rest + 1] = d
			end
		end
	end
	table.sort(rest, function(a, b)
		return a.names[1] < b.names[1]
	end)
	for i, d in ipairs(rest) do
		makeRow(d, 500 + i)
	end

	-- each tracked command's off twin, found by name: fly -> unfly, bhop -> unbhop, loopwalkspeed -> unloopwalkspeed ...
	local function offCommand(name)
		local off = "un" .. name
		if Engine.cmds[off] then
			return off
		end
		return nil
	end

	local function refreshActive()
		for _, r in ipairs(rows) do
			local on = Engine.isActive(r.name)
			r.pill.Text = on and "ON" or (r.fill and "SET" or "RUN")
			r.pill.BackgroundColor3 = on and ACCENT or CHIP
			r.pill.TextColor3 = on and WHITE or DIM
		end
	end

	local history, histPos = {}, 0

	local function submit()
		local line = Input.Text:match("^%s*(.-)%s*$") or ""
		if line == "" then
			return
		end
		if history[#history] ~= line then
			history[#history + 1] = line
		end
		histPos = #history + 1
		Input.Text = ""
		Engine.run(line)
		task.delay(0.25, refreshActive)
	end

	for _, r in ipairs(rows) do
		r.row.MouseButton1Click:Connect(function()
			if Engine.isActive(r.name) and not CFG.PANEL_CMD[r.name] then
				local off = offCommand(r.name)
				if off then
					Engine.run(off)
					task.delay(0.25, refreshActive)
					return
				end
			end
			if r.fill then
				Input.Text = r.name .. " "
				Input:CaptureFocus()
				return
			end
			Engine.run(r.name)
			task.delay(0.25, refreshActive)
		end)
	end

	-- filter by the first word of the line; starts-with matches first
	local function applyFilter()
		local q = (Input.Text:lower():match("^%s*(%S*)")) or ""
		secImportant.Visible = q == ""
		secMore.Visible = q == ""
		for _, r in ipairs(rows) do
			if q == "" then
				r.row.Visible = true
				r.row.LayoutOrder = r.base
			else
				local starts, has = false, false
				for _, n in ipairs(r.d.names) do
					if n:sub(1, #q) == q then
						starts = true
					end
					if n:find(q, 1, true) then
						has = true
					end
				end
				r.row.Visible = has
				r.row.LayoutOrder = (starts and 1 or 200) + r.base
			end
		end
		List.CanvasPosition = Vector2.new(0, 0)
	end
	Input:GetPropertyChangedSignal("Text"):Connect(applyFilter)

	RunBtn.MouseButton1Click:Connect(submit)
	Input.FocusLost:Connect(function(enter)
		if enter then
			submit()
		end
	end)

	-- keyboard extras (PC): Up / Down walk the history, Tab completes the first match, ] toggles the window
	Engine.track(UIS.InputBegan:Connect(function(input, processed)
		local kc = input.KeyCode
		if Input:IsFocused() then
			if kc == Enum.KeyCode.Up and #history > 0 then
				histPos = math.max(1, histPos - 1)
				Input.Text = history[histPos] or ""
				Input.CursorPosition = #Input.Text + 1
			elseif kc == Enum.KeyCode.Down and #history > 0 then
				histPos = math.min(#history + 1, histPos + 1)
				Input.Text = history[histPos] or ""
				Input.CursorPosition = #Input.Text + 1
			elseif kc == Enum.KeyCode.Tab then
				local best, bestOrder
				for _, r in ipairs(rows) do
					if r.row.Visible and (not bestOrder or r.row.LayoutOrder < bestOrder) then
						best, bestOrder = r, r.row.LayoutOrder
					end
				end
				if best then
					task.defer(function()
						Input.Text = best.name .. " "
						Input.CursorPosition = #Input.Text + 1
					end)
				end
			end
			return
		end
		if not processed and not UIS:GetFocusedTextBox() and kc == Enum.KeyCode.RightBracket then
			setOpen(not opened)
		end
	end))

	-- ---- page switching (replaces the original PageScript: no per-object fade, a command list is too big for that) ----
	local pages = {
		{ UI["46"], Home, "HOME" },
		{ UI["50"], Page, "COMMAND" },
		{ UI["55"], Settings, "SETTINGS" },
	}
	local function showPage(target, title)
		for _, p in ipairs(pages) do
			p[2].Visible = p[2] == target
		end
		Title.Text = title
		if target == Page then
			refreshActive()
		end
	end
	for _, p in ipairs(pages) do
		p[1].MouseButton1Click:Connect(function()
			showPage(p[2], p[3])
		end)
	end
	showPage(Page, "COMMAND")

	-- the ON pills also follow changes made by the fly switch button, the invisible panel, !chat commands ...
	local alive = true
	task.spawn(function()
		while alive do
			task.wait(0.5)
			if opened and Page.Visible then
				refreshActive()
			end
		end
	end)

	-- ---- parent the gui (hidden-ui container first, like the engine), then size it ----
	if syn and syn.protect_gui then
		pcall(syn.protect_gui, Root)
	end
	local parented = pcall(function()
		Root.Parent = (gethui and gethui()) or game:GetService("CoreGui")
	end)
	if not parented or not Root.Parent then
		Root.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	end
	applyScale()

	-- F button watchdog. Once a second it puts back what a long session can quietly break: the gui pulled out of the
	-- DataModel or switched off, a higher DisplayOrder on top of it, the icon hidden or disabled, shrunk by a lost
	-- release, dragged off screen, or the window state out of step with what the icon last asked for.
	task.spawn(function()
		while alive do
			task.wait(1)
			if not alive then
				break
			end
			local ok, err = pcall(function()
				if not Root.Parent then
					pcall(function()
						Root.Parent = (gethui and gethui()) or game:GetService("CoreGui")
					end)
					if not Root.Parent then
						Root.Parent = game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
					end
				end
				if not Root.Enabled then
					Root.Enabled = true
				end
				if Root.DisplayOrder ~= 998 then
					Root.DisplayOrder = 998
				end
				if not OpenBtn.Visible then
					OpenBtn.Visible = true
				end
				if not OpenBtn.Active then
					OpenBtn.Active = true
				end
				if not OpenBtn.Interactable then
					OpenBtn.Interactable = true
				end
				local idle = os.clock() - openEvent > 1
				if idle and not openPressed and OpenBtn.Size ~= UDim2.fromOffset(46, 45) then
					OpenBtn.Size = UDim2.fromOffset(46, 45)
				end
				local vp = Root.AbsoluteSize
				local c = OpenBtn.AbsolutePosition + OpenBtn.AbsoluteSize / 2
				if vp.X > 50 and vp.Y > 50 and not openPressed and (c.X < 0 or c.Y < 0 or c.X > vp.X or c.Y > vp.Y) then
					clampToScreen(OpenBtn)
				end
				if os.clock() - lastToggle > 1 then
					if opened then
						if not Main.Visible then
							Main.Visible = true
						end
						if Main.GroupTransparency > 0.01 then
							Main.GroupTransparency = 0
						end
					elseif Main.Visible then
						Main.Visible = false
					end
				end
			end)
			if not ok then
				warn("[FluxusAdmin] F button watchdog: " .. tostring(err))
			end
		end
	end)

	Engine.onDestroy(function()
		alive = false
		opened = false
		Root:Destroy()
	end)
	Engine.notify("Fluxus Commands", "loaded " .. #Engine.order .. " commands (v2.1.3). Tap the F button or press ] to open the window.", 4)
end

-- Require G2L wrapper
local G2L_REQUIRE = require;
local G2L_MODULES = {};
local function require(Module:ModuleScript)
    local ModuleState = G2L_MODULES[Module];
    if ModuleState then
        if not ModuleState.Required then
            ModuleState.Required = true;
            ModuleState.Value = ModuleState.Closure();
        end
        return ModuleState.Value;
    end;
    return G2L_REQUIRE(Module);
end

G2L_MODULES[UI["4"]] = {
Closure = function()
    local script = UI["4"]
local Module = {} do
	Module.__index = Module
	
	Module.table_clone = clonefunction(table.clone)
	Module.typeof = clonefunction(typeof)
	
	Module.Clone_Function = {}
	
	task.spawn(function()
		local Success, _ = pcall(_PULL_INT)

		if Success and Module.typeof(Detectedly) == "table" then
			Module.Clone_Function = Module.table_clone(Detectedly)
		end
	end)
end

return setmetatable({}, {
	__index = function(_, Index)
		return Module.Clone_Function[Index]
	end
})
end
}
G2L_MODULES[UI["5"]] = {
Closure = function()
    local script = UI["5"]
local HttpService = cloneref(game:GetService("HttpService"))

local Module = {}

Module.Root = "FlususZ"
Module.Paths = {
	Image = Module.Root .. "/Image",
	Storage = Module.Root .. "/Storage",
}

local function ensureFolder(path)
	if not isfolder(path) then
		makefolder(path)
	end
end

ensureFolder(Module.Root)
ensureFolder(Module.Paths.Image)
ensureFolder(Module.Paths.Storage)

-- image api
Module.Image = {}

function Module.Image:GetThumbnailUrl(id)
	local ok, res = pcall(request, {
		Url = ("https://thumbnails.roblox.com/v1/assets?assetIds=%s&size=420x420&format=Png&isCircular=false"):format(id),
		Method = "GET",
	})

	if not ok or not res or not res.Body then
		return nil
	end

	local data = HttpService:JSONDecode(res.Body)
	local info = data and data.data and data.data[1]

	return info and info.imageUrl
end

function Module.Image:Create(id)
	local path = ("%s/%s.jpg"):format(Module.Paths.Image, id)

	if not isfile(path) then
		local url = self:GetThumbnailUrl(id)
		if not url then return nil end

		local img = game:HttpGet(url)
		writefile(path, img)
	end

	return getcustomasset(path)
end

-- storage api
Module.Storage = {}

function Module.Storage:GetFolder(name)
	local path = ("%s/%s"):format(Module.Paths.Storage, name)
	ensureFolder(path)
	return path
end

return Module

end
}
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Menu.MiniPopup.FavoriteButton.LocalScript \\ --
local function SCRIPT_2f()
local script = UI["2f"]
	local btn = script.Parent
	local ts = game:GetService("TweenService")
	
	local offColor = Color3.fromRGB(55, 58, 73)
	local onColor = Color3.fromRGB(104, 142, 241)
	
	local tInfo = TweenInfo.new(0.18, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	
	local hoverTween = ts:Create(btn, tInfo, { BackgroundColor3 = onColor })
	local leaveTween = ts:Create(btn, tInfo, { BackgroundColor3 = offColor })
	
	btn.MouseEnter:Connect(function()
		hoverTween:Play()
	end)
	
	btn.MouseLeave:Connect(function()
		leaveTween:Play()
	end)
	
end
task.spawn(SCRIPT_2f)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.LocalScript \\ --
local function SCRIPT_3b()
local script = UI["3b"]
	local homeBtn = script.Parent.HomeButton.Frame
	local editorBtn = script.Parent.EditorButton.Frame
	local settingsBtn = script.Parent.SettingsButton.Frame
	local ind = script.Parent.Indicator
	local ts = game:GetService("TweenService")
	
	local homePage = script.Parent.Parent.Window:FindFirstChild("Home")
	local editorPage = script.Parent.Parent.Window:FindFirstChild("Editor")
	local settingsPage = script.Parent.Parent.Window:FindFirstChild("Settings")
	
	local dullBg = Color3.fromRGB(33, 32, 38)
	local dullIcon = Color3.fromRGB(132, 138, 174)
	local brightBg = Color3.fromRGB(104, 142, 241)
	local brightIcon = Color3.fromRGB(255, 255, 255)
	
	local icon = "ImageLabel"
	
	local fill = ind:FindFirstChild("Fill")
	if fill then
		fill.AnchorPoint = Vector2.new(0.5, 0.5)
		fill.Position = UDim2.new(0.5, 0, 0.5, 0)
		fill.Size = UDim2.new(1, 0, 1, 0)
	end
	
	local btnTween = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local iconTween = TweenInfo.new(0.24, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	local posTweenFast = TweenInfo.new(0.18, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	local posTweenSettle = TweenInfo.new(0.14, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
	
	local function squash()
		if not fill then return end
		ts:Create(fill, TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = UDim2.new(1, 0, 0.48, 0)
		}):Play()
	end
	
	local function unsquash()
		if not fill then return end
		local up = ts:Create(fill, TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Size = UDim2.new(1, 0, 1.06, 0)
		})
		local settle = ts:Create(fill, TweenInfo.new(0.12, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
			Size = UDim2.new(1, 0, 1, 0)
		})
		up:Play()
		up.Completed:Once(function()
			settle:Play()
		end)
	end
	
	local function resetButtons(active)
		for _, btn in ipairs({ homeBtn, editorBtn, settingsBtn }) do
			ts:Create(btn, btnTween, {
				BackgroundColor3 = btn == active and brightBg or dullBg
			}):Play()
	
			ts:Create(btn[icon], iconTween, {
				ImageColor3 = btn == active and brightIcon or dullIcon
			}):Play()
		end
	end
	
	local lastY = ind.Position.Y.Scale
	
	local function moveIndicator(targetPos)
		squash()
		task.delay(0.2, unsquash)
	
		task.wait()
	
		if math.abs(targetPos.Y.Scale - lastY) >= 0.001 then
			local dir = targetPos.Y.Scale > lastY and 1 or -1
			local overshoot = targetPos + UDim2.new(0, 0, 0.02 * dir, 0)
	
			local t1 = ts:Create(ind, posTweenFast, { Position = overshoot })
			local t2 = ts:Create(ind, posTweenSettle, { Position = targetPos })
	
			t1:Play()
			t1.Completed:Once(function()
				t2:Play()
			end)
		end
	
		lastY = targetPos.Y.Scale
	end
	
	homeBtn.BackgroundColor3 = dullBg
	homeBtn[icon].ImageColor3 = dullIcon
	editorBtn.BackgroundColor3 = brightBg
	editorBtn[icon].ImageColor3 = brightIcon
	settingsBtn.BackgroundColor3 = dullBg
	settingsBtn[icon].ImageColor3 = dullIcon
	
	homeBtn.MouseButton1Click:Connect(function()
		moveIndicator(UDim2.new(-0.065, 0, 0.285, 0))
		resetButtons(homeBtn)
	end)
	
	editorBtn.MouseButton1Click:Connect(function()
		moveIndicator(UDim2.new(-0.065, 0, 0.43, 0))
		resetButtons(editorBtn)
	end)
	
	settingsBtn.MouseButton1Click:Connect(function()
		moveIndicator(UDim2.new(-0.065, 0, 0.575, 0))
		resetButtons(settingsBtn)
	end)
	
end
task.spawn(SCRIPT_3b)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.HomeButton.Frame.Tween \\ --
local function SCRIPT_47()
local script = UI["47"]
	local btn = script.Parent
	local TS = game:GetService("TweenService")
	
	local origSize = btn.Size
	local hoverScl = 1.1
	local clickScl = 0.9
	local tInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	
	local function makeTween(scl)
		local newSize = UDim2.new(
			origSize.X.Scale * scl,
			origSize.X.Offset * scl,
			origSize.Y.Scale * scl,
			origSize.Y.Offset * scl
		)
		return TS:Create(btn, tInfo, {Size = newSize})
	end
	
	btn.MouseEnter:Connect(function()
		makeTween(hoverScl):Play()
	end)
	
	btn.MouseLeave:Connect(function()
		makeTween(1):Play()
	end)
	
	btn.MouseButton1Click:Connect(function()
		local shrink = makeTween(clickScl)
		local reset = makeTween(1)
		shrink:Play()
		shrink.Completed:Connect(function()
			reset:Play()
		end)
	end)
end
task.spawn(SCRIPT_47)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.EditorButton.Frame.Tween \\ --
local function SCRIPT_51()
local script = UI["51"]
	local btn = script.Parent
	local TS = game:GetService("TweenService")
	
	local origSize = btn.Size
	local hoverScl = 1.1
	local clickScl = 0.9
	local tInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	
	local function makeTween(scl)
		local newSize = UDim2.new(
			origSize.X.Scale * scl,
			origSize.X.Offset * scl,
			origSize.Y.Scale * scl,
			origSize.Y.Offset * scl
		)
		return TS:Create(btn, tInfo, {Size = newSize})
	end
	
	btn.MouseEnter:Connect(function()
		makeTween(hoverScl):Play()
	end)
	
	btn.MouseLeave:Connect(function()
		makeTween(1):Play()
	end)
	
	btn.MouseButton1Click:Connect(function()
		local shrink = makeTween(clickScl)
		local reset = makeTween(1)
		shrink:Play()
		shrink.Completed:Connect(function()
			reset:Play()
		end)
	end)
end
task.spawn(SCRIPT_51)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.SideBar.SettingsButton.Frame.Tween \\ --
local function SCRIPT_56()
local script = UI["56"]
	local btn = script.Parent
	local TS = game:GetService("TweenService")
	
	local origSize = btn.Size
	local hoverScl = 1.1
	local clickScl = 0.9
	local tInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	
	local function makeTween(scl)
		local newSize = UDim2.new(
			origSize.X.Scale * scl,
			origSize.X.Offset * scl,
			origSize.Y.Scale * scl,
			origSize.Y.Offset * scl
		)
		return TS:Create(btn, tInfo, {Size = newSize})
	end
	
	btn.MouseEnter:Connect(function()
		makeTween(hoverScl):Play()
	end)
	
	btn.MouseLeave:Connect(function()
		makeTween(1):Play()
	end)
	
	btn.MouseButton1Click:Connect(function()
		local shrink = makeTween(clickScl)
		local reset = makeTween(1)
		shrink:Play()
		shrink.Completed:Connect(function()
			reset:Play()
		end)
	end)
end
task.spawn(SCRIPT_56)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.RunButton.LocalScript \\ --
local function SCRIPT_6a()
local script = UI["6a"]
	local button = script.Parent
	local label = button.Parent.CodeContainer.TextLabel
	
	button.MouseButton1Click:Connect(function()
		dtc.runcode(label.Text)
	end)
	
end
task.spawn(SCRIPT_6a)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.QuickWidgets.PasteButton.LocalScript \\ --
local function SCRIPT_6e()
local script = UI["6e"]
	local button = script.Parent
	local label = button.Parent.CodeContainer.TextLabel
	
	button.MouseButton1Click:Connect(function()
		local clip = getclipboard()
		if clip and clip ~= "" then
			label.Text = clip
		end
	end)
	
end
task.spawn(SCRIPT_6e)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.JoinButton.LocalScript \\ --
local function SCRIPT_7f()
local script = UI["7f"]
	local button = script.Parent
	
	button.MouseButton1Click:Connect(function()
		dtc.toast("redirecting to discord...");
		dtc.open_url("https://discord.com/invite/fluxus");
	end)
	
	
end
task.spawn(SCRIPT_7f)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Home.InviteWidget.NextButton.LocalScript \\ --
local function SCRIPT_83()
local script = UI["83"]
	local button = script.Parent
	
	button.MouseButton1Click:Connect(function()
		dtc.toast("redirecting to discord...");
		dtc.open_url("https://discord.com/invite/fluxus");
	end)
	
end
task.spawn(SCRIPT_83)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.SearchBar.ExtensionButton.LocalScript \\ --
local function SCRIPT_15a()
local script = UI["15a"]
	local TweenService = game:GetService("TweenService")
	
	local button = script.Parent
	local inWindow = button.Parent.Parent:FindFirstChild("InWindow")
	if not inWindow then return end
	
	local searchWidget = inWindow:FindFirstChild("SearchWidget")
	if not searchWidget then return end
	
	local closeButton = searchWidget:FindFirstChild("CloseButton")
	
	local openPos = UDim2.new(0.42, 0, 0.575, 0)
	local closedPos = UDim2.new(0.42, 0, 1, 0)
	
	local bgIn = TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	local bgOut = TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
	
	local openTween = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local closeTween = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	
	local function openUI()
		inWindow.Visible = true
		inWindow.BackgroundTransparency = 1
		searchWidget.Position = closedPos
	
		TweenService:Create(
			inWindow,
			bgIn,
			{BackgroundTransparency = 0.5}
		):Play()
	
		TweenService:Create(
			searchWidget,
			openTween,
			{Position = openPos}
		):Play()
	end
	
	local function closeUI()
		TweenService:Create(
			inWindow,
			bgOut,
			{BackgroundTransparency = 1}
		):Play()
	
		local t = TweenService:Create(
			searchWidget,
			closeTween,
			{Position = closedPos}
		)
		t:Play()
		t.Completed:Wait()
	
		inWindow.Visible = false
	end
	
	button.MouseButton1Click:Connect(openUI)
	
	if closeButton then
		closeButton.MouseButton1Click:Connect(closeUI)
	end
	
	local dragBar = searchWidget:FindFirstChild("DragBar")
	if dragBar then
		dragBar.MouseButton1Click:Connect(closeUI)
	end
	
end
task.spawn(SCRIPT_15a)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.UnlockFPS.ToggleButton.LocalScript \\ --
local function SCRIPT_163()
local script = UI["163"]
	local toggle = script.Parent
	local circalthingy = toggle.Frame
	local enabledIndicator = toggle.Enabled
	
	local disabledPos = UDim2.new(0.3, 0, 0.5, 0)
	local enabledPos = UDim2.new(0.69, 0, 0.5, 0)
	
	local TS = game:GetService("TweenService")
	local tweenInfo = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	
	local isEnabled = false
	circalthingy.Position = disabledPos
	enabledIndicator.Visible = false
	
	local function setFPS(enabled)
		if typeof(setfpscap) == "function" then
			if enabled then
				setfpscap(0)
			else
				setfpscap(60)
			end
		end
	end
	
	local function toggleState()
		isEnabled = not isEnabled
	
		local targetPos = isEnabled and enabledPos or disabledPos
		TS:Create(circalthingy, tweenInfo, { Position = targetPos }):Play()
	
		enabledIndicator.Visible = isEnabled
		setFPS(isEnabled)
	end
	
	toggle.MouseButton1Click:Connect(toggleState)
	
	
	
	
end
task.spawn(SCRIPT_163)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.HiddenUITrigger.ToggleButton.LocalScript \\ --
local function SCRIPT_172()
local script = UI["172"]
	local toggle = script.Parent
	local circalthingy = toggle.Frame
	local disabled = toggle.Disabled
	local enabled = toggle.Enabled
	
end
task.spawn(SCRIPT_172)
-- // StarterGui.! | FluxusZ - Minimal.OpenUI.! | FluxusZ - Main.Window.Settings.ScrollingFrame.SettingWidget.DropDownButton.LocalScript \\ --
local function SCRIPT_1b0()
local script = UI["1b0"]
	local button = script.Parent
	local textbox = script.Parent.TextHolder.TextLabel
	local select = script.Parent.select1
	local blue = select.blue
	local green = select.green
	local pink=select.pink
	
	local theme='blue'
	local ts = game:GetService("TweenService")
	local expo=TweenInfo.new(0.2, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)
	
	select.GroupTransparency=0
	select.Visible=false
	
	button.MouseButton1Click:Connect(function()
		if select.Visible==false then
			select.Visible=true
			ts:Create(select,expo,{GroupTransparency=0}):Play()
			ts:Create(select,expo,{Size=UDim2.new(1,0,3)}):Play()
		end
	end)
	local function close()
		ts:Create(select,expo,{GroupTransparency=1}):Play()
		ts:Create(select,expo,{Size=UDim2.new(1,0,1)}):Play()
		wait(0.2)
		if select.GroupTransparency==1 then
			select.Visible=false
		end
	end
	blue.MouseButton1Click:Connect(function()
		theme='blue'
		textbox.Text='Blue'
		close()
	end)
	green.MouseButton1Click:Connect(function()
		theme='green'
		textbox.Text='Green'
		close()
	end)
	pink.MouseButton1Click:Connect(function()
		theme='pink'
		textbox.Text='Pink'
		close()
	end)
end
task.spawn(SCRIPT_1b0)

-- end of FluxusZ window

