-- FluxusAdmin.lua  v1.6.3
-- Command bar only. Opened by the squircle F button copied from FluxusZ_2 (OpenUI), draggable.
-- Removed: executor window, command list tab, client-labelled commands (god, xray, btools).
-- cframefly flies along the camera (anchored flight part driven from it). fly, cframefly and bypassfly all
-- spawn a second draggable squircle button that switches the flight off and on.
-- v1.6.1: the command bar is built inside buildCommandBar() so the main chunk stays under Luau's 200-locals limit.
-- v1.6.2: buttons survive death/respawn, duplicate instances remove each other, tweenfly / tweennoclip / tweentp.
-- v1.6.3: tweennoclip is now a walking noclip (gravity + ground kept); danceclip panel.

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G
local SESSION = tostring(os.clock()) .. "-" .. tostring(math.random(1, 1000000000))
for _, store in ipairs({ env, _G, shared }) do
	pcall(function()
		local old = store.FluxusAdmin
		if old and old.destroy then
			store.FluxusAdmin = nil
			pcall(old.destroy)
		end
	end)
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
local GuiService = svc("GuiService")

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
		for _, c in ipairs(root_:GetDescendants()) do
			if c.Name == "FluxusAdmin" and c:IsA("ScreenGui") then
				c:Destroy()
			end
		end
	end)
end

local gui = Instance.new("ScreenGui")
gui.Name = "FluxusAdmin"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 2147483647 -- on top of any game gui, so a death screen cannot sit over the buttons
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

local notify, notifyChoice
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

	-- A toast with buttons: notifyChoice("clicktp", "question", { { label = "TOOL", value = "tool" }, ... }, onPick).
	-- Same glass pill, but wider and with a row of blue buttons. It closes on a pick or after `timeout` seconds.
	notifyChoice = function(tag, text, choices, onPick, timeout)
		tag = tostring(tag)
		text = tostring(text)
		local CH_W, BTN_H = 250, 26
		toastOrder = toastOrder + 1
		local key = "choice|" .. toastOrder
		local t = {
			alive = true,
			gen = 0,
			count = 1,
			hover = false,
			key = key,
			col = ACCENT,
			tagText = tag:upper(),
			msg = text,
		}
		local textW = CH_W - PAD_X * 2 - DOT - DOT_GAP
		local tw, th = measure(richText(t), label(t) .. "  " .. text, textW)
		local textH = math.max(18, th)
		local cardH = 10 + textH + 8 + BTN_H + 10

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
			Size = UDim2.new(0, CH_W, 0, cardH),
		}, holder)
		round(card, 10)
		local dot = new("Frame", {
			BackgroundColor3 = ACCENT,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, PAD_X, 0, 10 + 9),
			Size = UDim2.new(0, DOT, 0, DOT),
		}, card)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
		new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, PAD_X + DOT + DOT_GAP, 0, 10),
			Size = UDim2.new(0, textW, 0, textH),
			FontFace = ff(W.Medium),
			TextSize = TEXT_SIZE,
			TextColor3 = Color3.fromRGB(236, 239, 250),
			TextWrapped = true,
			RichText = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Text = richText(t),
		}, card)

		t.holder, t.card = holder, card
		t.holderSize = UDim2.new(1, 0, 0, cardH + PILL_GAP)
		liveByKey[key] = t
		live[#live + 1] = t

		local n = #choices
		local gap = 8
		local bw = (CH_W - PAD_X * 2 - gap * (n - 1)) / n
		for i, ch in ipairs(choices) do
			local b = new("TextButton", {
				AutoButtonColor = false,
				BackgroundColor3 = ACCENT,
				BackgroundTransparency = 0.78,
				BorderSizePixel = 0,
				Position = UDim2.new(0, PAD_X + (i - 1) * (bw + gap), 0, 10 + textH + 8),
				Size = UDim2.new(0, bw, 0, BTN_H),
				FontFace = ff(W.ExtraBold),
				TextSize = 11,
				TextColor3 = Color3.fromRGB(236, 239, 250),
				Text = ch.label,
			}, card)
			round(b, 8)
			b.MouseEnter:Connect(function()
				TweenService:Create(b, HOVER, { BackgroundTransparency = 0.55 }):Play()
			end)
			b.MouseLeave:Connect(function()
				TweenService:Create(b, HOVER, { BackgroundTransparency = 0.78 }):Play()
			end)
			b.MouseButton1Click:Connect(function()
				if not t.alive then
					return
				end
				dismiss(t)
				if onPick then
					task.spawn(onPick, ch.value)
				end
			end)
		end

		TweenService:Create(holder, RESIZE, { Size = t.holderSize }):Play()
		TweenService:Create(card, IN_FADE, { GroupTransparency = 0 }):Play()
		TweenService:Create(card, IN_SLIDE, { Position = UDim2.new(1, 0, 0, 0) }):Play()
		while #live > MAX_TOASTS do
			dismiss(live[1])
		end
		arm(t, timeout or 10)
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

local function flyDir()
	local cam = workspace.CurrentCamera
	local h = hum()
	local d = ZERO
	if h and h.MoveDirection.Magnitude > 0 then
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

local GLOW_RINGS = 10
local RING_ON = 0.925 -- transparency of each circle when lit; ten of them stack to about 55% at the centre
local ICON_SIZE = 0.76 -- custom icons (fly, freeze ...) as a fraction of the button
local RING_OFF = 0.98
local GLOW_TI = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local glowScales = {}
local glowLoop = false
local function ensureGlowLoop()
	if glowLoop then
		return
	end
	glowLoop = true
	track(RunService.Heartbeat:Connect(function()
		local k = 0.5 + 0.5 * math.sin(os.clock() * 4.4) -- one breath every ~1.4 s
		local sc = 0.8 + 0.34 * k
		for i = #glowScales, 1, -1 do
			local u = glowScales[i]
			if u.Parent then
				u.Scale = sc
			else
				table.remove(glowScales, i)
			end
		end
	end))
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
		Size = UDim2.new(1.35, 0, 1.35, 0),
		ZIndex = 39,
	}, b)
	local rings = {}
	for i = 1, GLOW_RINGS do
		local s = 1 - (i - 1) * 0.085
		rings[i] = new("Frame", {
			BackgroundColor3 = ACCENT,
			BackgroundTransparency = RING_ON,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			Size = UDim2.new(s, 0, s, 0),
			ZIndex = 39,
		}, holder)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, rings[i])
	end
	local breathe = new("UIScale", { Scale = 1 }, holder)
	glowScales[#glowScales + 1] = breathe
	ensureGlowLoop()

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

-- Custom icons are drawn untinted (white tint). A tint can only multiply, so artwork that is black stays black:
-- use a white-on-transparent asset for a white icon.
local function applyIcon(label, icon)
	if label:GetAttribute("FluxusIcon") == icon then
		return
	end
	label:SetAttribute("FluxusIcon", icon)
	label.Image = icon
end

local function clearIcon(label)
	if label:GetAttribute("FluxusIcon") ~= nil then
		label:SetAttribute("FluxusIcon", nil)
	end
end

-- shared ON/OFF look for the switch buttons: glowing blue when on, a faint grey halo when off
local function paintGlow(btn, rings, on)
	local col = on and ACCENT or DIM
	local alpha = on and RING_ON or RING_OFF
	if btn.Image ~= "" then
		TweenService:Create(btn, GLOW_TI, { ImageColor3 = col }):Play()
	end
	for _, f in ipairs(rings) do
		TweenService:Create(f, GLOW_TI, { BackgroundColor3 = col, BackgroundTransparency = alpha }):Play()
	end
	return col
end

-- press shrink, drag (mouse + touch), click if it did not move. The move listener only lives while dragging.
-- A press is started by the button's own InputBegan, and also by a hit test on UIS.InputBegan for presses a game gui
-- swallowed (a death screen over the button). begin() ignores the same input twice, so they never double fire.
local pressResets = {}

local function makeDraggable(btn, onClick)
	local finishCurrent -- ends the press that is in progress, or nil when idle
	local pressedAt = 0
	local current -- the input object of the press in progress

	local function begin(input)
		if current == input then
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
		current = input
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
			current = nil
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
	end

	pressResets[#pressResets + 1] = function()
		if finishCurrent then
			finishCurrent(false)
		end
	end

	track(btn.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			begin(input)
		end
	end))

	track(UIS.InputBegan:Connect(function(input, processed)
		if not processed then
			return
		end
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then
			return
		end
		if not btn.Visible or not gui.Enabled then
			return
		end
		local pos, size = btn.AbsolutePosition, btn.AbsoluteSize
		local function inside(q)
			return q.X >= pos.X and q.X <= pos.X + size.X and q.Y >= pos.Y and q.Y <= pos.Y + size.Y
		end
		local p = Vector2.new(input.Position.X, input.Position.Y)
		-- input positions can exclude the top bar while this gui covers it, so test both
		if inside(p) or inside(p + GuiService:GetGuiInset()) then
			task.defer(begin, input)
		end
	end))
end

-- ===================== flight (fly / cframefly + switch button) =====================

local FL = { mode = nil, on = false, speed = 1, label = "" }
local flyObjs, cflyPart
local switchBtn, switchStrokes, switchLogo, switchLabel
local controlModule

local function physStop()
	unbind("fly")
	unbind("cframefly")
	unbind("bypassfly")
	unbind("tweenfly")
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
			end)
		end
	end
	if cflyPart then
		pcall(function()
			cflyPart:Destroy()
		end)
		cflyPart = nil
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

local function physStart()
	local r, h = root(), hum()
	if not r or not h then
		return false
	end
	physStop()
	if FL.mode == "fly" then
		local bv = new("BodyVelocity", { MaxForce = Vector3.new(9e9, 9e9, 9e9), Velocity = ZERO }, r)
		local bg = new("BodyGyro", { MaxTorque = Vector3.new(9e9, 9e9, 9e9), P = 9e4, CFrame = r.CFrame }, r)
		flyObjs = { bv, bg }
		h.PlatformStand = true
		bind("fly", RunService.Heartbeat, function()
			if not bv.Parent or not root() then
				physStop()
				return
			end
			local d = flyDir()
			bv.Velocity = d.Magnitude > 0 and d.Unit * FL.speed or ZERO
			bg.CFrame = workspace.CurrentCamera.CFrame
		end)
	elseif FL.mode == "bypass" then
		-- camera flight with no instance at all: the flight "part" is only a CFrame kept in Lua, so nothing is
		-- parented to workspace and there are no BodyMovers or anchored parts for a scanner to find.
		local cf, lastRoot = lp.Character:GetPivot(), r
		bind("bypassfly", RunService.Heartbeat, function()
			local ch, hh, rr = lp.Character, hum(), root()
			if not (ch and hh and rr) then
				return
			end
			if rr ~= lastRoot then
				-- respawned: restart from the new body instead of snapping it back to the old position
				lastRoot = rr
				cf = ch:GetPivot()
			end
			local cam = workspace.CurrentCamera.CFrame
			cf = CFrame.lookAt(cf.Position, (cam * CFrame.new(0, 0, -250)).Position)
			hh:ChangeState(Enum.HumanoidStateType.Running)
			ch:PivotTo(cf)
			rr.AssemblyLinearVelocity = ZERO
			rr.AssemblyAngularVelocity = ZERO
			cf = cf * CFrame.new(getMoveVector(FL.speed))
		end)
	elseif FL.mode == "tween" then
		-- eased flight, no instances: velocity glides toward the wanted direction instead of snapping to it
		local cf, lastRoot, vel = lp.Character:GetPivot(), r, ZERO
		bind("tweenfly", RunService.Heartbeat, function(dt)
			local ch, hh, rr = lp.Character, hum(), root()
			if not (ch and hh and rr) or hh.Health <= 0 then
				return
			end
			if rr ~= lastRoot then
				lastRoot = rr
				cf = ch:GetPivot()
				vel = ZERO
			end
			local want = flyDir()
			want = want.Magnitude > 0 and want.Unit * FL.speed or ZERO
			vel = vel:Lerp(want, 1 - math.exp(-dt * 7))
			if vel.Magnitude < 0.01 then
				vel = ZERO
			end
			local nxt = cf.Position + vel * dt
			cf = CFrame.lookAt(nxt, nxt + workspace.CurrentCamera.CFrame.LookVector)
			hh:ChangeState(Enum.HumanoidStateType.Running)
			ch:PivotTo(cf)
			rr.AssemblyLinearVelocity = ZERO
			rr.AssemblyAngularVelocity = ZERO
		end)
	else
		-- camera flight: anchored invisible part, aimed along the camera, character pivoted onto it each frame
		local part = Instance.new("Part")
		part.Name = "FluxusFlight"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 1
		part.CFrame = lp.Character:GetPivot()
		part.Parent = workspace
		cflyPart = part
		bind("cframefly", RunService.Heartbeat, function()
			local ch, hh, rr = lp.Character, hum(), root()
			if not (ch and hh and rr) or not part.Parent then
				return
			end
			local oldPos = part.Position
			local cam = workspace.CurrentCamera.CFrame
			part.CFrame = CFrame.lookAt(oldPos, (cam * CFrame.new(0, 0, -250)).Position)
			hh:ChangeState(Enum.HumanoidStateType.Running)
			ch:PivotTo(part.CFrame)
			rr.AssemblyLinearVelocity = ZERO
			part.CFrame = part.CFrame * CFrame.new(getMoveVector(FL.speed))
		end)
	end
	return true
end

local function paintSwitch()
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
	local speed = num(a[1], 50)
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
	local speed = num(a[1], 1)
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
	local speed = num(a[1], 1)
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

add({ "tweenfly", "tfly" }, "[speed]", "fly with eased acceleration (E up, Q down), plus an on/off switch button", function(a)
	local speed = math.clamp(num(a[1], 60), 1, 1000)
	if not root() or not hum() then
		return notify("tweenfly", "no character", 2)
	end
	FL.mode, FL.speed, FL.on, FL.label = "tween", speed, true, "TWEENFLY"
	if not physStart() then
		flyKill()
		return notify("tweenfly", "no character", 2)
	end
	showSwitch()
	notify("tweenfly", "enabled at speed " .. speed .. ". Tap the switch button to pause or resume.", 1)
end)

add({ "unfly", "uncframefly", "uncfly", "unbypassfly", "unbfly", "untweenfly", "untfly" }, "", "stop flying and remove the switch button", function()
	if not FL.mode then
		return notify("fly", "not flying", 2)
	end
	flyKill()
	notify("fly", "disabled", 1)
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

-- tweennoclip: a walking noclip with no CanCollide writes. The root is anchored and moved by CFrame on an eased path,
-- so walls cannot push it back, while gravity, jumping and the floor under you are simulated here (raycast down).
-- Released when it stops, when you die or when the gui is torn down.
local tncAnchored = false

local function tncStop()
	unbind("tweennoclip")
	if tncAnchored then
		tncAnchored = false
		local r = root()
		if r then
			pcall(function()
				r.Anchored = false
			end)
		end
	end
end

add({ "tweennoclip", "tnc" }, "[speed]", "walk through walls on an eased path (gravity and floor kept)", function(a)
	local hh0, rr0 = hum(), root()
	if not hh0 or not rr0 then
		return notify("tweennoclip", "no character", 2)
	end
	local speed = math.clamp(num(a[1], hh0.WalkSpeed), 1, 500)
	tncStop()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { lp.Character }
	-- standing height = how far the root sits above the floor right now (3 for R6 when nothing is measurable)
	local below = workspace:Raycast(rr0.Position, Vector3.new(0, -12, 0), params)
	local offset = below and (rr0.Position.Y - below.Position.Y) or 3
	local vel, vy, cf, lastRoot = ZERO, 0, nil, nil
	bind("tweennoclip", RunService.Heartbeat, function(dt)
		local ch, hh, rr = lp.Character, hum(), root()
		if not (ch and hh and rr) then
			return
		end
		if hh.Health <= 0 then
			if tncAnchored then
				tncAnchored = false
				rr.Anchored = false
			end
			return
		end
		if rr ~= lastRoot then
			lastRoot = rr
			cf = rr.CFrame
			vel = ZERO
			vy = 0
			params.FilterDescendantsInstances = { ch }
		end
		local md = hh.MoveDirection
		local want = Vector3.new(md.X, 0, md.Z) * speed
		vel = vel:Lerp(want, 1 - math.exp(-dt * 9))
		if vel.Magnitude < 0.01 then
			vel = ZERO
		end
		if not rr.Anchored then
			rr.Anchored = true
			tncAnchored = true
		end
		local pos = cf.Position + vel * dt
		local y = pos.Y
		local hit = workspace:Raycast(Vector3.new(pos.X, y + 1, pos.Z), Vector3.new(0, -400, 0), params)
		local floorY = hit and (hit.Position.Y + offset) or nil
		local grounded = false
		if floorY and y <= floorY + 0.15 and vy <= 0 then
			y = y + (floorY - y) * math.min(1, dt * 20) -- eases up stairs and ledges
			vy = 0
			grounded = true
		else
			vy = vy - workspace.Gravity * dt
			y = y + vy * dt
			if floorY and y < floorY then
				y = floorY
				vy = 0
				grounded = true
			end
		end
		if not floorY and y < workspace.FallenPartsDestroyHeight + 20 then
			y = pos.Y -- nothing below and about to hit the void: hold the height instead of dying
			vy = 0
		end
		if grounded and hh.Jump then
			vy = hh.UseJumpPower and hh.JumpPower or math.sqrt(2 * workspace.Gravity * hh.JumpHeight)
		end
		local np = Vector3.new(pos.X, y, pos.Z)
		local flat = Vector3.new(vel.X, 0, vel.Z)
		cf = flat.Magnitude > 1 and CFrame.lookAt(np, np + flat) or (cf - cf.Position + np)
		rr.CFrame = cf
	end)
	notify("tweennoclip", "enabled at speed " .. speed .. ". Walk through walls; the floor is kept.", 1)
end)

add({ "untweennoclip", "untnc" }, "", "stop tweennoclip", function()
	if not named["tweennoclip"] then
		return notify("tweennoclip", "not enabled", 2)
	end
	tncStop()
	notify("tweennoclip", "disabled", 1)
end)

-- tweentp: glides to a player (tracking them) or to x y z at a steady speed and eases out over the last stretch.
-- Gravity is cancelled while it travels (velocity is zeroed each frame); use tweennoclip first to cross walls.
add({ "tweentp", "ttp" }, "<player> [speed]", "glide to a player, or to x y z, instead of teleporting", function(a)
	if not a[1] then
		return notify("tweentp", "usage: tweentp <player> [speed]  or  tweentp x y z [speed]", 3)
	end
	local goalFn, speedArg, label
	local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
	if x and y and z then
		local fixed = Vector3.new(x, y, z)
		goalFn = function()
			return fixed
		end
		speedArg = a[4]
		label = string.format("%.0f, %.0f, %.0f", x, y, z)
	else
		local t = getPlayers(a[1])[1]
		if not t or t == lp then
			return notify("tweentp", "player not found", 2)
		end
		goalFn = function()
			local tr = t.Character and t.Character:FindFirstChild("HumanoidRootPart")
			return tr and (tr.CFrame * CFrame.new(0, 3, 4)).Position or nil
		end
		speedArg = a[2]
		label = t.Name
	end
	local speed = math.clamp(num(speedArg, 120), 5, 2000)
	if not root() or not hum() then
		return notify("tweentp", "no character", 2)
	end
	bind("tweentp", RunService.Heartbeat, function(dt)
		local rr, hh = root(), hum()
		if not rr or not hh or hh.Health <= 0 then
			unbind("tweentp")
			return
		end
		local goal = goalFn()
		if not goal then
			unbind("tweentp")
			notify("tweentp", "target lost", 3)
			return
		end
		local pos = rr.Position
		local delta = goal - pos
		local dist = delta.Magnitude
		if dist < 2 then
			unbind("tweentp")
			rr.AssemblyLinearVelocity = ZERO
			notify("tweentp", "arrived at " .. label, 1)
			return
		end
		local eased = speed * math.clamp(dist / 25, 0.15, 1)
		local nxt = pos + delta.Unit * math.min(dist, eased * dt)
		rr.CFrame = CFrame.new(nxt) * (rr.CFrame - rr.CFrame.Position)
		rr.AssemblyLinearVelocity = ZERO
	end)
	notify("tweentp", "gliding to " .. label .. " at speed " .. speed, 1)
end)

add({ "untweentp", "stoptp" }, "", "cancel a tweentp in progress", function()
	if not named["tweentp"] then
		return notify("tweentp", "not enabled", 2)
	end
	unbind("tweentp")
	notify("tweentp", "cancelled", 1)
end)

-- ===================== danceclip =====================
-- Panel like invisible/esp: an emote dropdown, a distance box and a CLIP button. CLIP sends "/e <emote>" (chat, with
-- Humanoid:PlayEmote as the fallback), waits for the emote to start, then moves the root forward through the wall by
-- up to `dist` studs onto the furthest free spot. R6 only. The move is a short CFrame glide with the root anchored,
-- it is not the engine-level collision glitch itself.
local DC = { emote = "dance2", dist = 6.5, busy = false }
local dcOpenUI, dcCloseUI, dcToggleUI

do
	local TextChatService = svc("TextChatService")
	local ReplicatedStorage = svc("ReplicatedStorage")
	local EMOTES = { "dance2", "laugh", "dance", "dance3", "cheer", "wave", "point" }
	local PW, HEAD, ROWH, ITEM_H = 236, 34, 34, 26
	local BASE_H = HEAD + ROWH * 2 + 52
	local TI = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	local function playEmote(name)
		local sent = false
		pcall(function()
			if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
				local chans = TextChatService:FindFirstChild("TextChannels")
				local general = chans and chans:FindFirstChild("RBXGeneral")
				if general then
					general:SendAsync("/e " .. name)
					sent = true
				end
			else
				local evs = ReplicatedStorage:FindFirstChild("DefaultChatSystemChatEvents")
				local say = evs and evs:FindFirstChild("SayMessageRequest")
				if say then
					say:FireServer("/e " .. name, "All")
					sent = true
				end
			end
		end)
		if not sent then
			local h = hum()
			if h then
				sent = pcall(function()
					h:PlayEmote(name)
				end)
			end
		end
		return sent
	end

	local function clip()
		if DC.busy then
			return
		end
		local ch, hh, rr = lp.Character, hum(), root()
		if not (ch and hh and rr) or hh.Health <= 0 then
			return notify("danceclip", "no character", 2)
		end
		if hh.RigType ~= Enum.HumanoidRigType.R6 then
			return notify("danceclip", "needs an R6 character (the R6 emotes)", 3)
		end
		DC.busy = true
		local anchoredByUs = false
		local ok, err = pcall(function()
			local look = rr.CFrame.LookVector
			local dir = Vector3.new(look.X, 0, look.Z)
			if dir.Magnitude < 0.01 then
				return
			end
			dir = dir.Unit
			if not playEmote(DC.emote) then
				notify("danceclip", "could not send /e " .. DC.emote, 3)
			end
			task.wait(0.2)
			local r2 = root()
			if lp.Character ~= ch or hh.Health <= 0 or not r2 then
				return
			end
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { ch }
			local origin = r2.CFrame
			local landing
			local d = math.clamp(DC.dist, 1, 7)
			while d >= 1 do
				local pos = origin.Position + dir * d
				if #workspace:GetPartBoundsInBox(CFrame.new(pos), Vector3.new(2, 5, 2), params) == 0 then
					landing = pos
					break
				end
				d = d - 0.5
			end
			if not landing then
				return notify("danceclip", "no free space within " .. DC.dist .. " studs", 3)
			end
			r2.Anchored = true
			anchoredByUs = true
			local tw = TweenService:Create(
				r2,
				TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = CFrame.new(landing) * (origin - origin.Position) }
			)
			tw:Play()
			tw.Completed:Wait()
		end)
		if anchoredByUs then
			pcall(function()
				local r3 = root()
				if r3 then
					r3.Anchored = false
					r3.AssemblyLinearVelocity = ZERO
				end
			end)
		end
		DC.busy = false
		if not ok then
			warn("[FluxusAdmin] danceclip failed: " .. tostring(err))
			notify("danceclip", tostring(err):match("[^\n]*"), 2)
		end
	end

	local curH = BASE_H
	local win = new("CanvasGroup", {
		Name = "danceclip",
		BackgroundColor3 = BG,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
		Position = UDim2.new(0, 14, 0.55, 0),
		Size = UDim2.new(0, PW, 0, BASE_H),
		ZIndex = 30,
	}, gui)
	round(win, 12)
	local winScale = new("UIScale", { Scale = 0.95 }, win)

	local head = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -34, 0, HEAD),
	}, win)
	local dot = new("Frame", {
		BackgroundColor3 = ACCENT,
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
		Text = "DANCECLIP",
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

	-- emote row: label + dropdown chip
	local rowEmote = new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, HEAD),
		Size = UDim2.new(1, 0, 0, ROWH),
	}, win)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(0.4, 0, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Emote",
	}, rowEmote)
	local emoteChip = new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.new(0, 110, 0, 26),
		FontFace = ff(W.SemiBold),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		Text = DC.emote .. "   v",
	}, rowEmote)
	round(emoteChip, 8)

	-- dropdown list (opens inline and pushes the rows below it down)
	local listH = #EMOTES * ITEM_H
	local list = new("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, HEAD + ROWH - 3),
		Size = UDim2.new(0, 110, 0, listH),
		Visible = false,
		ZIndex = 35,
	}, win)
	round(list, 8)

	local rowDist = new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, HEAD + ROWH),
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
		Text = "Distance  <font color=\"rgb(133,139,175)\">studs</font>",
		RichText = true,
	}, rowDist)
	local distChip = new("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.new(0, 70, 0, 26),
	}, rowDist)
	round(distChip, 8)
	local distStroke = stroke(distChip, ACCENT, 1, 1)
	local distBox = new("TextBox", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		ClearTextOnFocus = false,
		MultiLine = false,
		FontFace = ff(W.SemiBold),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		PlaceholderColor3 = DIM,
		PlaceholderText = "1 to 7",
		Text = tostring(DC.dist),
	}, distChip)

	local clipBtn = new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = ACCENT,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 14, 0, HEAD + ROWH * 2 + 4),
		Size = UDim2.new(1, -28, 0, 34),
		FontFace = ff(W.ExtraBold),
		TextSize = 12,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		Text = "CLIP",
	}, win)
	round(clipBtn, 10)

	local listOpen = false
	local function layout()
		local extra = listOpen and (listH + 2) or 0
		list.Visible = listOpen
		curH = BASE_H + extra
		TweenService:Create(rowDist, TI, { Position = UDim2.new(0, 0, 0, HEAD + ROWH + extra) }):Play()
		TweenService:Create(clipBtn, TI, { Position = UDim2.new(0, 14, 0, HEAD + ROWH * 2 + 4 + extra) }):Play()
		TweenService:Create(win, TI, { Size = UDim2.new(0, PW, 0, curH) }):Play()
	end

	for i, name in ipairs(EMOTES) do
		local item = new("TextButton", {
			AutoButtonColor = false,
			BackgroundColor3 = ACCENT,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.new(0, 0, 0, (i - 1) * ITEM_H),
			Size = UDim2.new(1, 0, 0, ITEM_H),
			FontFace = ff(W.SemiBold),
			TextSize = 13,
			TextColor3 = Color3.fromRGB(236, 239, 250),
			Text = name,
			ZIndex = 36,
		}, list)
		round(item, 8)
		track(item.MouseEnter:Connect(function()
			TweenService:Create(item, TI, { BackgroundTransparency = 0.8 }):Play()
		end))
		track(item.MouseLeave:Connect(function()
			TweenService:Create(item, TI, { BackgroundTransparency = 1 }):Play()
		end))
		track(item.MouseButton1Click:Connect(function()
			DC.emote = name
			emoteChip.Text = name .. "   v"
			listOpen = false
			layout()
		end))
	end

	track(emoteChip.MouseButton1Click:Connect(function()
		listOpen = not listOpen
		layout()
	end))
	track(clipBtn.MouseEnter:Connect(function()
		TweenService:Create(clipBtn, TI, { BackgroundTransparency = 0.55 }):Play()
	end))
	track(clipBtn.MouseLeave:Connect(function()
		TweenService:Create(clipBtn, TI, { BackgroundTransparency = 0.78 }):Play()
	end))
	track(clipBtn.MouseButton1Click:Connect(function()
		task.spawn(clip)
	end))
	track(distBox.Focused:Connect(function()
		TweenService:Create(distStroke, TI, { Transparency = 0.25 }):Play()
	end))
	track(distBox.FocusLost:Connect(function()
		TweenService:Create(distStroke, TI, { Transparency = 1 }):Play()
		local v = tonumber(distBox.Text)
		if v and v == v then
			DC.dist = math.clamp(v, 1, 7)
		end
		distBox.Text = tostring(DC.dist)
	end))
	track(closeX.MouseButton1Click:Connect(function()
		dcCloseUI()
	end))
	track(closeX.MouseEnter:Connect(function()
		TweenService:Create(closeX, TI, { TextColor3 = TEXT }):Play()
	end))
	track(closeX.MouseLeave:Connect(function()
		TweenService:Create(closeX, TI, { TextColor3 = DIM }):Play()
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
			win.Position = UDim2.fromOffset(
				math.clamp(startPos.X + d.X, 0, math.max(0, sz.X - PW)),
				math.clamp(startPos.Y + d.Y, 0, math.max(0, sz.Y - curH))
			)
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

	dcOpenUI = function()
		if open then
			return
		end
		open = true
		gen = gen + 1
		win.Visible = true
		TweenService:Create(win, TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { GroupTransparency = 0 }):Play()
		TweenService:Create(winScale, TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end

	dcCloseUI = function()
		if not open then
			return
		end
		open = false
		gen = gen + 1
		local my = gen
		distBox:ReleaseFocus()
		listOpen = false
		layout()
		TweenService:Create(win, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1 }):Play()
		TweenService:Create(winScale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.95 }):Play()
		task.delay(0.2, function()
			if gen == my and not open then
				win.Visible = false
			end
		end)
	end

	dcToggleUI = function()
		if open then
			dcCloseUI()
		else
			dcOpenUI()
		end
	end

	add({ "danceclip", "dclip" }, "", "open the danceclip panel: pick an R6 emote, set the distance, press CLIP", function()
		dcToggleUI()
	end)
end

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

add({ "spaz", "seizure" }, "", "make your character spaz out", function()
	if named["spaz"] then
		return notify("spaz", "already enabled", 2)
	end
	bind("spaz", RunService.Heartbeat, function()
		local r = root()
		if r then
			r.CFrame = r.CFrame
				* CFrame.Angles(
					math.rad(math.random(-90, 90)),
					math.rad(math.random(-90, 90)),
					math.rad(math.random(-90, 90))
				)
		end
	end)
	notify("spaz", "enabled", 1)
end)

add({ "unspaz", "unseizure" }, "", "stop spaz", function()
	if not named["spaz"] then
		return notify("spaz", "not enabled", 2)
	end
	unbind("spaz")
	notify("spaz", "disabled", 1)
end)

-- clicktp: either a "Click TP" tool in your backpack, or every tap/click teleports you to where you pointed
local CTP = { mode = nil, tool = nil }

local function ctpGo(pos)
	local r = root()
	if r and pos then
		r.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0)) * (r.CFrame - r.CFrame.Position)
	end
end

local function ctpRay(origin, direction)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { lp.Character }
	local res = workspace:Raycast(origin, direction * 5000, params)
	return res and res.Position
end

local function ctpStop()
	unbind("clicktp")
	if CTP.tool then
		pcall(function()
			CTP.tool:Destroy()
		end)
	end
	CTP.tool, CTP.mode = nil, nil
end

local function ctpGiveTool()
	local bp = lp:FindFirstChildOfClass("Backpack")
	if not bp then
		return
	end
	if CTP.tool then
		pcall(function()
			CTP.tool:Destroy()
		end)
	end
	local tool = Instance.new("Tool")
	tool.Name = "Click TP"
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool.Activated:Connect(function()
		local m = UIS:GetMouseLocation() -- includes the top inset, which ViewportPointToRay expects
		local ray = workspace.CurrentCamera:ViewportPointToRay(m.X, m.Y)
		ctpGo(ctpRay(ray.Origin, ray.Direction))
	end)
	tool.Parent = bp
	CTP.tool = tool
end

local function ctpStart(mode)
	ctpStop()
	CTP.mode = mode
	if mode == "tool" then
		ctpGiveTool()
		notify("clicktp", "Click TP tool added to your backpack", 1)
	else
		bind("clicktp", UIS.InputBegan, function(input, processed)
			if processed then
				return
			end
			local t = input.UserInputType
			if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
				local ray = workspace.CurrentCamera:ScreenPointToRay(input.Position.X, input.Position.Y)
				ctpGo(ctpRay(ray.Origin, ray.Direction))
			end
		end)
		notify("clicktp", "tap or click anywhere to teleport", 1)
	end
end

track(lp.CharacterAdded:Connect(function()
	if CTP.mode == "tool" then
		task.spawn(function()
			lp:WaitForChild("Backpack", 10)
			task.wait(0.5)
			if CTP.mode == "tool" then
				ctpGiveTool()
			end
		end)
	end
end))

add({ "clicktp", "ctp" }, "[tool|click]", "teleport to where you tap or click", function(a)
	local m = a[1] and a[1]:lower()
	if m == "tool" or m == "click" then
		return ctpStart(m)
	end
	notifyChoice("clicktp", "How should click teleport work?", {
		{ label = "TOOL", value = "tool" },
		{ label = "CLICK", value = "click" },
	}, ctpStart, 10)
end)

add({ "unclicktp", "unctp" }, "", "turn click teleport off", function()
	if not CTP.mode then
		return notify("clicktp", "not enabled", 2)
	end
	ctpStop()
	notify("clicktp", "disabled", 1)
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

-- ===================== esp (panel with feature toggles) =====================
-- Box is a SelectionBox around the character's bounding box, Fill is a Highlight fill, and the text label can show the
-- name, distance and health independently. The panel below owns every switch; `esp` opens it and turns esp on.

local espFolder = new("Folder", { Name = "esp" }, gui)
local espObjs = {}
local espAcc = 0

local ESP = {
	on = false,
	box = true,
	fill = true,
	name = true,
	dist = true,
	health = true,
	hideTeam = false,
	range = 0, -- studs, 0 = no limit
}
local espRefresh = function() end -- repainted by the panel below
local espOpenUI, espCloseUI, espToggleUI

local function espRemove(p)
	local o = espObjs[p]
	if o then
		for _, k in ipairs({ "hl", "bb", "sb" }) do
			pcall(function()
				o[k]:Destroy()
			end)
		end
		espObjs[p] = nil
	end
end

local function espClear()
	for p in pairs(espObjs) do
		espRemove(p)
	end
end

local function espHide(o)
	o.hl.Enabled = false
	o.sb.Adornee = nil
	o.bb.Enabled = false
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
						OutlineTransparency = 1,
						DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
					}, espFolder)
					local sb = new("SelectionBox", {
						LineThickness = 0.035,
						SurfaceTransparency = 1,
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
					o = { hl = hl, sb = sb, bb = bb, lb = lb }
					espObjs[p] = o
				end
				local friendly = p.Team ~= nil and p.Team == lp.Team
				local d = mine and (mine.Position - r.Position).Magnitude or 0
				if (ESP.hideTeam and friendly) or (ESP.range > 0 and d > ESP.range) then
					espHide(o)
				else
					local col = friendly and Color3.fromRGB(110, 230, 130) or Color3.fromRGB(235, 87, 87)
					o.hl.Enabled = ESP.fill
					o.hl.Adornee = c
					o.hl.FillColor = col
					o.sb.Adornee = ESP.box and c or nil
					o.sb.Color3 = col
					local lines = {}
					if ESP.name then
						lines[#lines + 1] = p.DisplayName
					end
					local info = {}
					if ESP.dist then
						info[#info + 1] = string.format("[%dm]", math.floor(d))
					end
					if ESP.health then
						local hp = h.Health
						if hp ~= hp then
							hp = 0
						end
						info[#info + 1] = string.format("%d HP", math.floor(hp))
					end
					if #info > 0 then
						lines[#lines + 1] = table.concat(info, " ")
					end
					o.bb.Enabled = #lines > 0
					o.bb.Adornee = r
					o.lb.TextColor3 = col
					o.lb.Text = table.concat(lines, "\n")
				end
			else
				espRemove(p)
			end
		end
	end
end

local function espStop()
	unbind("esp")
	unbind("esp_leave")
	espClear()
	ESP.on = false
end

local function espStart()
	espStop()
	ESP.on = true
	bind("esp", RunService.Heartbeat, espStep)
	bind("esp_leave", Players.PlayerRemoving, espRemove)
end

do
	local PW, HEAD, ROWH = 236, 34, 30
	local TI = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local FEATURES = {
		{ "Box", "box" },
		{ "Fill", "fill" },
		{ "Name", "name" },
		{ "Distance", "dist" },
		{ "Health", "health" },
		{ "Hide team", "hideTeam" },
	}
	local PH = HEAD + ROWH + #FEATURES * ROWH + ROWH + 14

	local win = new("CanvasGroup", {
		Name = "espui",
		BackgroundColor3 = BG,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
		Position = UDim2.new(1, -(PW + 14), 0.35, 0),
		Size = UDim2.new(0, PW, 0, PH),
		ZIndex = 30,
	}, gui)
	round(win, 12)
	local winScale = new("UIScale", { Scale = 0.95 }, win)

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
		Text = "ESP",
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

	-- one switch row: label on the left, status text and a sliding switch on the right
	local painters = {}
	local function addRow(y, text, get, set, showStatus)
		local row = new("TextButton", {
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 0, 0, y),
			Size = UDim2.new(1, 0, 0, ROWH),
		}, win)
		new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 14, 0, 0),
			Size = UDim2.new(0.55, 0, 1, 0),
			FontFace = ff(W.Medium),
			TextSize = 13,
			TextColor3 = Color3.fromRGB(236, 239, 250),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = text,
		}, row)
		local status
		if showStatus then
			status = new("TextLabel", {
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -62, 0.5, 0),
				Size = UDim2.new(0, 40, 0, 14),
				FontFace = ff(W.ExtraBold),
				TextSize = 10,
				TextColor3 = DIM,
				TextXAlignment = Enum.TextXAlignment.Right,
				Text = "OFF",
			}, row)
		end
		local trk = new("Frame", {
			BackgroundColor3 = CHIP,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -14, 0.5, 0),
			Size = UDim2.new(0, 38, 0, 20),
		}, row)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, trk)
		local knob = new("Frame", {
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 3, 0.5, 0),
			Size = UDim2.new(0, 14, 0, 14),
		}, trk)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, knob)
		painters[#painters + 1] = function()
			local on = get()
			TweenService:Create(trk, TI, { BackgroundColor3 = on and ACCENT or CHIP, BackgroundTransparency = on and 0 or 0.2 }):Play()
			TweenService:Create(knob, TI, { Position = on and UDim2.new(0, 21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0) }):Play()
			if status then
				status.Text = on and "ON" or "OFF"
				status.TextColor3 = on and ACCENT or DIM
			end
		end
		track(row.MouseButton1Click:Connect(function()
			set(not get())
			espRefresh()
		end))
	end

	addRow(HEAD, "ESP", function()
		return ESP.on
	end, function(v)
		if v then
			espStart()
		else
			espStop()
		end
	end, true)
	for i, f in ipairs(FEATURES) do
		local key = f[2]
		addRow(HEAD + ROWH * i, f[1], function()
			return ESP[key]
		end, function(v)
			ESP[key] = v
		end)
	end

	-- range value (0 = no limit)
	local rangeRow = new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, HEAD + ROWH * (#FEATURES + 1)),
		Size = UDim2.new(1, 0, 0, ROWH + 8),
	}, win)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Range  <font color=\"rgb(133,139,175)\">studs</font>",
		RichText = true,
	}, rangeRow)
	local chip = new("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.new(0, 96, 0, 26),
	}, rangeRow)
	round(chip, 8)
	local chipStroke = stroke(chip, ACCENT, 1, 1)
	local rangeBox = new("TextBox", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		ClearTextOnFocus = false,
		MultiLine = false,
		FontFace = ff(W.SemiBold),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		PlaceholderColor3 = DIM,
		PlaceholderText = "0 = no limit",
		Text = "",
	}, chip)

	espRefresh = function()
		for _, f in ipairs(painters) do
			f()
		end
		TweenService:Create(dot, TI, { BackgroundColor3 = ESP.on and ACCENT or DIM }):Play()
		if not rangeBox:IsFocused() then
			rangeBox.Text = ESP.range > 0 and tostring(ESP.range) or ""
		end
	end

	track(rangeBox.Focused:Connect(function()
		TweenService:Create(chipStroke, TI, { Transparency = 0.25 }):Play()
	end))
	track(rangeBox.FocusLost:Connect(function()
		TweenService:Create(chipStroke, TI, { Transparency = 1 }):Play()
		local v = tonumber(rangeBox.Text)
		if v and v == v then
			ESP.range = math.floor(math.clamp(v, 0, 5000))
		elseif rangeBox.Text == "" then
			ESP.range = 0
		end
		espRefresh()
	end))
	track(closeX.MouseButton1Click:Connect(function()
		espCloseUI()
	end))
	track(closeX.MouseEnter:Connect(function()
		TweenService:Create(closeX, TI, { TextColor3 = TEXT }):Play()
	end))
	track(closeX.MouseLeave:Connect(function()
		TweenService:Create(closeX, TI, { TextColor3 = DIM }):Play()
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
			win.Position = UDim2.fromOffset(
				math.clamp(startPos.X + d.X, 0, math.max(0, sz.X - PW)),
				math.clamp(startPos.Y + d.Y, 0, math.max(0, sz.Y - PH))
			)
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

	espOpenUI = function()
		if open then
			return
		end
		open = true
		gen = gen + 1
		espRefresh()
		win.Visible = true
		TweenService:Create(win, TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { GroupTransparency = 0 }):Play()
		TweenService:Create(winScale, TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end

	espCloseUI = function()
		if not open then
			return
		end
		open = false
		gen = gen + 1
		local my = gen
		rangeBox:ReleaseFocus()
		TweenService:Create(win, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1 }):Play()
		TweenService:Create(winScale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.95 }):Play()
		task.delay(0.2, function()
			if gen == my and not open then
				win.Visible = false
			end
		end)
	end

	espToggleUI = function()
		if open then
			espCloseUI()
		else
			espOpenUI()
		end
	end
end

add({ "esp", "playeresp" }, "", "open the esp panel and turn esp on (box, fill, name, distance, health)", function()
	if not ESP.on then
		espStart()
	end
	espRefresh()
	espOpenUI()
end)

add({ "unesp" }, "", "turn esp off and close the panel", function()
	if not ESP.on then
		espCloseUI()
		return notify("esp", "not enabled", 2)
	end
	espStop()
	espRefresh()
	espCloseUI()
	notify("esp", "disabled", 1)
end)

-- ===================== F button =====================

-- Spawns in the middle of the top edge. The command bar opens right under it; if you drag the button sideways past
-- the bar's width, the bar goes back to the very top of the screen instead.
local openBtn = makeFButton("OpenUI", UDim2.new(0.5, 0, 0, 32))

-- ===================== command bar =====================
-- Same glass look as the notifications: translucent dark cards, no strokes, blue accents. The whole bar is one
-- CanvasGroup so it fades as a piece; the list only tweens when its height or the selected row actually changes.
-- Built inside a function: a function gets its own 200-locals budget, and the main chunk is already close to it.

local toggleBar
local closeBar

local function buildCommandBar()
	local MAXROWS, ROWH, BAR_H = 5, 42, 46
	local PANEL_MAX = 6 + MAXROWS * ROWH + 6 + 26
	local ROOT_H = 3 + BAR_H + 8 + PANEL_MAX + 3
	local DEFAULTS = { "fly", "noclip", "walkspeed", "goto", "esp", "fullbright" }
	local ERR_RGB = "rgb(242,105,120)"
	local DIM_RGB = "rgb(133,139,175)"
	local ACC_RGB = "rgb(105,143,242)"

	-- commands that can be switched on, shown with an ON tag in the list
	local ACTIVE = {
		fly = function()
			return FL.mode == "fly"
		end,
		cframefly = function()
			return FL.mode == "cfly"
		end,
		noclip = function()
			return named["noclip"] ~= nil
		end,
		infjump = function()
			return named["infjump"] ~= nil
		end,
		antiafk = function()
			return named["antiafk"] ~= nil
		end,
		esp = function()
			return named["esp"] ~= nil
		end,
		loopwalkspeed = function()
			return named["loopws"] ~= nil
		end,
		loopjumppower = function()
			return named["loopjp"] ~= nil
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
		spaz = function()
			return named["spaz"] ~= nil
		end,
		clicktp = function()
			return CTP.mode ~= nil
		end,
		bypassspeed = function()
			return named["bypassspeed"] ~= nil
		end,
		bypassfly = function()
			return FL.mode == "bypass" and FL.on
		end,
		tweenfly = function()
			return FL.mode == "tween" and FL.on
		end,
		tweennoclip = function()
			return named["tweennoclip"] ~= nil
		end,
		tweentp = function()
			return named["tweentp"] ~= nil
		end,
		tpwalk = function()
			return named["tpwalk"] ~= nil
		end,
		freeze = function()
			return FZ.shown and FZ.on
		end,
		invisible = function()
			return INV.on
		end,
	}

	local GLASS = 0.3 -- background transparency of the bar and the list
	local backdrop = new("TextButton", {
		Name = "cmdbackdrop",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		Visible = false,
		ZIndex = 15,
	}, gui)
	track(backdrop.MouseButton1Click:Connect(function()
		if closeBar then
			closeBar()
		end
	end))
	local barRoot = new("CanvasGroup", {
		Name = "cmdbar",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 80),
		Size = UDim2.new(0.92, 0, 0, ROOT_H),
		Visible = false,
		ZIndex = 20,
	}, gui)
	new("UISizeConstraint", { MaxSize = Vector2.new(460, math.huge) }, barRoot)
	local barScale = new("UIScale", { Scale = 1 }, barRoot)

	local bar = new("Frame", {
		Name = "bar",
		BackgroundColor3 = BG,
		BackgroundTransparency = GLASS,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 3, 0, 3),
		Size = UDim2.new(1, -6, 0, BAR_H),
	}, barRoot)
	round(bar, 14)

	-- FluxusZ logo, tinted blue, no frame
	local badge = new("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.new(0, 30, 0, 30),
	}, bar)
	new("ImageLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.48, 0, 0.54, 0),
		Size = UDim2.new(0.64243, 0, 0.64243, 0),
		Rotation = 45,
		Image = IMG_LOGO,
		ImageColor3 = ACCENT,
		ZIndex = 2,
	}, badge)

	local inputBox = new("TextBox", {
		Name = "input",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 50, 0, 0),
		Size = UDim2.new(1, -120, 1, 0),
		ClearTextOnFocus = false,
		MultiLine = false,
		ClipsDescendants = true,
		FontFace = ff(W.Medium),
		TextSize = 14,
		TextColor3 = Color3.fromRGB(236, 239, 250),
		PlaceholderColor3 = DIM,
		PlaceholderText = "type a command  (fly, ws 50, goto name)",
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, bar)

	local chip = new("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.new(0, 52, 0, 22),
	}, bar)
	new("UICorner", { CornerRadius = UDim.new(0.4, 0) }, chip)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		FontFace = ff(W.ExtraBold),
		TextSize = 10,
		TextColor3 = DIM,
		Text = "ENTER",
	}, chip)

	local panel = new("Frame", {
		Name = "suggestions",
		BackgroundColor3 = BG,
		BackgroundTransparency = GLASS,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Position = UDim2.new(0, 3, 0, 3 + BAR_H + 8),
		Size = UDim2.new(1, -6, 0, PANEL_MAX),
	}, barRoot)
	round(panel, 14)

	local SEL_ALPHA = 0.82 -- selected row: blue tint over the glass
	local rows = {}
	for i = 1, MAXROWS do
		local r = new("TextButton", {
			Name = "row" .. i,
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = ACCENT,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.new(0, 6, 0, 6 + (i - 1) * ROWH),
			Size = UDim2.new(1, -12, 0, ROWH - 2),
			Visible = false,
		}, panel)
		round(r, 10)
		local top = new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 12, 0, 5),
			Size = UDim2.new(0.64, -12, 0, 16),
			FontFace = ff(W.SemiBold),
			TextSize = 14,
			TextColor3 = TEXT,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			RichText = true,
			Text = "",
		}, r)
		local alias = new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0.64, 0, 0, 7),
			Size = UDim2.new(0.36, -10, 0, 14),
			FontFace = ff(W.Medium),
			TextSize = 11,
			TextColor3 = DIM,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextTruncate = Enum.TextTruncate.AtEnd,
			RichText = true,
			Text = "",
		}, r)
		local desc = new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 12, 0, 22),
			Size = UDim2.new(1, -22, 0, 14),
			FontFace = ff(W.Medium),
			TextSize = 12,
			TextColor3 = DIM,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = "",
		}, r)
		rows[i] = { btn = r, top = top, alias = alias, desc = desc, want = 1 }
	end

	local footer = new("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 26),
	}, panel)
	new("Frame", {
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 10, 0, 0),
		Size = UDim2.new(1, -20, 0, 1),
	}, footer)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 14, 0, 1),
		Size = UDim2.new(1, -96, 1, -1),
		FontFace = ff(W.SemiBold),
		TextSize = 10,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "TAB complete   UP/DOWN select   ENTER run   ESC close",
	}, footer)
	new("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 1),
		Size = UDim2.new(0, 70, 1, -1),
		FontFace = ff(W.ExtraBold),
		TextSize = 10,
		TextColor3 = ACCENT,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = #order .. " CMDS",
	}, footer)

	-- text helpers
	local function esc(s)
		return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
	end

	local function hl(label, q)
		if q == "" then
			return esc(label)
		end
		local p = label:lower():find(q, 1, true)
		if not p then
			return esc(label)
		end
		return esc(label:sub(1, p - 1))
			.. '<font color="' .. ACC_RGB .. '">' .. esc(label:sub(p, p + #q - 1)) .. "</font>"
			.. esc(label:sub(p + #q))
	end

	local function trim(s)
		return s:match("^%s*(.-)%s*$")
	end

	local function setTxt(lbl, s)
		if lbl.Text ~= s then
			lbl.Text = s
		end
	end

	-- state
	local items, sel = {}, 1
	local recent = {}
	local cmdOpen = false
	local gen = 0
	local fixing = false
	local stripUntil = 0
	local lastH = -1

	local function subseq(s, q)
		local j = 1
		local qb = q:byte(j)
		for i = 1, #s do
			if s:byte(i) == qb then
				j = j + 1
				if j > #q then
					return true
				end
				qb = q:byte(j)
			end
		end
		return false
	end

	local function matchCmd(d, q)
		local best, bestName
		for _, n in ipairs(d.names) do
			local nl = n:lower()
			local sc
			if nl == q then
				sc = 0
			elseif nl:sub(1, #q) == q then
				sc = 1
			else
				local p = nl:find(q, 1, true)
				if p then
					sc = 2 + p / 100
				elseif #q >= 2 and subseq(nl, q) then
					sc = 3 + #nl / 100
				end
			end
			if sc and (not best or sc < best) then
				best, bestName = sc, n
			end
		end
		if not best and d.desc:lower():find(q, 1, true) then
			best, bestName = 4, d.names[1]
		end
		return best, bestName
	end

	local function cmdItems(q, pre)
		local list = {}
		if q == "" then
			local seen = {}
			for _, d in ipairs(recent) do
				if not seen[d] then
					seen[d] = true
					list[#list + 1] = { d = d, name = d.names[1] }
				end
			end
			for _, n in ipairs(DEFAULTS) do
				local d = cmds[n]
				if d and not seen[d] then
					seen[d] = true
					list[#list + 1] = { d = d, name = d.names[1] }
				end
			end
		else
			for i, d in ipairs(order) do
				local sc, nm = matchCmd(d, q)
				if sc then
					list[#list + 1] = { d = d, name = nm, sc = sc, i = i }
				end
			end
			table.sort(list, function(a, b)
				if a.sc ~= b.sc then
					return a.sc < b.sc
				end
				return a.i < b.i
			end)
		end
		local out = {}
		for i = 1, math.min(#list, MAXROWS) do
			local e = list[i]
			local d = e.d
			local others = {}
			for _, n in ipairs(d.names) do
				if n ~= e.name then
					others[#others + 1] = n
				end
			end
			local act = ACTIVE[d.names[1]]
			out[i] = {
				kind = "cmd",
				label = e.name,
				hlq = q,
				usage = d.usage,
				alias = table.concat(others, ", "),
				desc = d.desc,
				insert = pre .. e.name .. " ",
				on = act ~= nil and act() or false,
				prefix = e.sc == 0 or e.sc == 1,
			}
		end
		if #out == 0 then
			out[1] = {
				kind = "hint",
				label = "no command matches '" .. q .. "'",
				color = ERR_RGB,
				desc = "try fewer letters, or search by what it does",
			}
		end
		return out
	end

	local function playerItems(head, cur)
		local q = cur:lower()
		local found = {}
		local mine = root()
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= lp then
				local n, dn = p.Name:lower(), p.DisplayName:lower()
				local sc
				if q == "" or n:sub(1, #q) == q or dn:sub(1, #q) == q then
					sc = 1
				elseif n:find(q, 1, true) or dn:find(q, 1, true) then
					sc = 2
				end
				if sc then
					found[#found + 1] = { p = p, sc = sc }
				end
			end
		end
		table.sort(found, function(a, b)
			if a.sc ~= b.sc then
				return a.sc < b.sc
			end
			return a.p.Name:lower() < b.p.Name:lower()
		end)
		local out = {}
		for i = 1, math.min(#found, MAXROWS) do
			local p = found[i].p
			local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			local where = "no character"
			if r and mine then
				where = math.floor((mine.Position - r.Position).Magnitude) .. " studs away"
			end
			out[i] = {
				kind = "player",
				label = p.Name,
				hlq = q,
				alias = (p.DisplayName ~= p.Name) and ("@" .. p.DisplayName) or "",
				desc = "player, " .. where,
				insert = head .. p.Name,
			}
		end
		return out
	end

	local function compute(text)
		local segStart = text:match("^.*;()") or 1
		local pre = text:sub(1, segStart - 1)
		local seg = text:sub(segStart)
		local lead, body = seg:match("^(%s*)(.*)$")
		local word, tail = body:match("^(%S*)(.*)$")
		if tail == "" then
			return cmdItems(word:lower(), pre .. lead)
		end
		local d = cmds[word:lower()]
		if not d then
			return {
				{
					kind = "hint",
					label = "unknown command '" .. word .. "'",
					color = ERR_RGB,
					desc = "delete back to the command name to search again",
				},
			}
		end
		if d.usage:find("<player>", 1, true) then
			local before, cur = body:match("^(.-)(%S*)$")
			local tokens = select(2, before:gsub("%S+", ""))
			if tokens == 1 then
				local list = playerItems(pre .. lead .. before, cur)
				if #list > 0 then
					return list
				end
				return {
					{
						kind = "hint",
						label = "no player matches '" .. cur .. "'",
						color = ERR_RGB,
						desc = d.names[1] .. " " .. d.usage,
					},
				}
			end
		end
		local act = ACTIVE[d.names[1]]
		local typed = word:lower()
		local shown = d.names[1]
		for _, n in ipairs(d.names) do
			if n:lower() == typed then
				shown = n
				break
			end
		end
		-- the command you typed is lit up in blue and the row is selected, so a valid command is obvious
		return {
			{
				kind = "hint",
				label = shown,
				usage = d.usage,
				alias = "ENTER to run",
				desc = d.desc,
				hlq = typed,
				tint = true,
				on = act ~= nil and act() or false,
			},
		}
	end

	local SEL_TI = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local PANEL_TI = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	local function paintSel()
		for i, r in ipairs(rows) do
			local it = items[i]
			local on = (i == sel) and it ~= nil and (it.insert ~= nil or it.tint == true)
			local want = on and SEL_ALPHA or 1
			if r.want ~= want then
				r.want = want
				TweenService:Create(r.btn, SEL_TI, { BackgroundTransparency = want }):Play()
			end
		end
	end

	local function render()
		for i = 1, MAXROWS do
			local r, it = rows[i], items[i]
			if it then
				r.btn.Visible = true
				local name
				if it.color then
					name = '<font color="' .. it.color .. '">' .. esc(it.label) .. "</font>"
				else
					name = hl(it.label, it.hlq or "")
				end
				if it.usage and it.usage ~= "" then
					name = name .. '  <font color="' .. DIM_RGB .. '">' .. esc(it.usage) .. "</font>"
				end
				setTxt(r.top, name)
				local al = esc(it.alias or "")
				if it.on then
					al = '<font color="' .. ACC_RGB .. '">ON</font>' .. (al ~= "" and ("   " .. al) or "")
				end
				setTxt(r.alias, al)
				setTxt(r.desc, it.desc or "")
			else
				r.btn.Visible = false
			end
		end
		paintSel()
		local h = 6 + #items * ROWH + 6 + 26
		if h ~= lastH then
			local first = lastH < 0
			lastH = h
			local sz = UDim2.new(1, -6, 0, h)
			if first then
				panel.Size = sz
			else
				TweenService:Create(panel, PANEL_TI, { Size = sz }):Play()
			end
		end
	end

	local function refresh()
		items = compute(inputBox.Text)
		if sel > #items or sel < 1 then
			sel = 1
		end
		render()
	end

	local function setText(txt)
		fixing = false
		inputBox.Text = txt
		inputBox.CursorPosition = #txt + 1
	end

	local function moveSel(delta)
		local n = #items
		if n == 0 then
			return
		end
		sel = ((sel - 1 + delta) % n) + 1
		paintSel()
	end

	local function acceptSel()
		local it = items[sel]
		if it and it.insert then
			setText(it.insert)
		end
	end

	local function pushRecent(line)
		for part in line:gmatch("[^;]+") do
			local w = part:match("^%s*(%S+)")
			local d = w and cmds[w:lower()]
			if d then
				for i, v in ipairs(recent) do
					if v == d then
						table.remove(recent, i)
						break
					end
				end
				table.insert(recent, 1, d)
				while #recent > 8 do
					table.remove(recent)
				end
			end
		end
	end

	local function firstUnknown(line)
		for part in line:gmatch("[^;]+") do
			local w = part:match("^%s*(%S+)")
			if w and not cmds[w:lower()] then
				return w
			end
		end
		return nil
	end

	-- Fixed at the top of the screen. It never follows the F button, wherever the button is dragged.
	local function barY()
		return math.clamp(10, 0, math.max(0, gui.AbsoluteSize.Y - ROOT_H - 8))
	end

	-- the button spawns in the same top-centre spot the bar opens in, so it steps aside while the bar is open
	local function btnUnderBar()
		local sw = gui.AbsoluteSize.X
		local barW = math.min(sw * 0.92, 460)
		local c = openBtn.AbsolutePosition + openBtn.AbsoluteSize / 2
		local hw, hh = CLOSED.X.Offset / 2, CLOSED.Y.Offset / 2
		local top = barY()
		return c.X + hw > sw / 2 - barW / 2 and c.X - hw < sw / 2 + barW / 2 and c.Y + hh > top and c.Y - hh < top + ROOT_H
	end

	local function refocus()
		task.defer(function()
			if cmdOpen then
				inputBox:CaptureFocus()
				inputBox.CursorPosition = #inputBox.Text + 1
			end
		end)
	end

	local function openBar(fromKey)
		if cmdOpen then
			return
		end
		cmdOpen = true
		gen = gen + 1
		backdrop.Visible = true
		if btnUnderBar() then
			openBtn.Visible = false
		end
		if fromKey then
			stripUntil = os.clock() + 0.3
		end
		local y = barY()
		barRoot.Position = UDim2.new(0.5, 0, 0, y - 10)
		barScale.Scale = 0.96
		barRoot.Visible = true
		local info = TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		TweenService:Create(barRoot, info, { Position = UDim2.new(0.5, 0, 0, y), GroupTransparency = 0 }):Play()
		TweenService:Create(barScale, info, { Scale = 1 }):Play()
		sel = 1
		fixing = true -- the Text = "" below must not trigger a second refresh
		inputBox.Text = ""
		fixing = false
		lastH = -1 -- snap the list to its height on open instead of animating from the last one
		refresh()
		refocus()
	end

	closeBar = function()
		if not cmdOpen then
			return
		end
		cmdOpen = false
		gen = gen + 1
		local my = gen
		backdrop.Visible = false
		openBtn.Visible = true
		inputBox:ReleaseFocus()
		local y = barRoot.Position.Y.Offset
		local info = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(barRoot, info, { Position = UDim2.new(0.5, 0, 0, y - 6), GroupTransparency = 1 }):Play()
		TweenService:Create(barScale, info, { Scale = 0.97 }):Play()
		task.delay(0.18, function()
			if gen == my and not cmdOpen then
				barRoot.Visible = false
			end
		end)
	end

	toggleBar = function(fromKey)
		if cmdOpen then
			closeBar()
		else
			openBar(fromKey)
		end
	end

	-- row interaction
	for i, r in ipairs(rows) do
		track(r.btn.MouseEnter:Connect(function()
			if items[i] and items[i].insert and sel ~= i then
				sel = i
				paintSel()
			end
		end))
		track(r.btn.MouseButton1Click:Connect(function()
			local it = items[i]
			if it and it.insert then
				setText(it.insert)
				refocus()
			end
		end))
	end

	track(inputBox:GetPropertyChangedSignal("Text"):Connect(function()
		if fixing then
			return
		end
		local t = inputBox.Text
		local clean = t:gsub("\t", "")
		if os.clock() < stripUntil then
			clean = clean:gsub("%]", "")
		end
		if clean ~= t then
			fixing = true
			inputBox.Text = clean
			fixing = false
		end
		sel = 1
		refresh()
	end))

	track(inputBox.FocusLost:Connect(function(enter)
		if not enter or not cmdOpen then
			return
		end
		local line = trim(inputBox.Text)
		if line == "" then
			closeBar()
			return
		end
		local bad = firstUnknown(line)
		if bad then
			local guess = cmdItems(bad:lower(), "")[1]
			-- a clean single-command prefix completes on Enter instead of failing
			if guess and guess.kind == "cmd" and guess.prefix and not line:find(";", 1, true) then
				local rest = line:match("^%S+(.*)$") or ""
				if rest == "" then
					rest = " "
				end
				setText(guess.label .. rest)
				refocus()
				return
			end
			local msg = "unknown command '" .. bad .. "'"
			if guess and guess.kind == "cmd" then
				msg = msg .. ", did you mean '" .. guess.label .. "'?"
			end
			notify("cmd", msg, 2)
			refocus()
			return
		end
		pushRecent(line)
		runLine(line)
		fixing = true
		inputBox.Text = ""
		fixing = false
		closeBar()
	end))

	track(UIS.InputBegan:Connect(function(input, gp)
		local kc = input.KeyCode
		if cmdOpen then
			if kc == Enum.KeyCode.Escape then
				closeBar()
				return
			end
			if inputBox:IsFocused() then
				if kc == Enum.KeyCode.Up then
					moveSel(-1)
				elseif kc == Enum.KeyCode.Down then
					moveSel(1)
				elseif kc == Enum.KeyCode.Tab then
					acceptSel()
				end
				return
			end
		end
		if gp or UIS:GetFocusedTextBox() then
			return
		end
		if kc == Enum.KeyCode.RightBracket then
			toggleBar(true)
		end
	end))
end
buildCommandBar()

-- F button: tap opens / closes the command bar, drag moves it
makeDraggable(openBtn, function()
	if toggleBar then
		toggleBar(false)
	end
end)

-- a death or respawn can leave a button press half finished (the release never arrives); close every press and make
-- sure the gui is still enabled and on top, so the buttons answer again right away
local function resetPresses()
	for _, f in ipairs(pressResets) do
		pcall(f)
	end
	pcall(function()
		gui.Enabled = true
		gui.DisplayOrder = 2147483647
	end)
end

local diedConn
local function watchDeath(c)
	if diedConn then
		diedConn:Disconnect()
		diedConn = nil
	end
	if not c then
		return
	end
	task.spawn(function()
		local h = c:WaitForChild("Humanoid", 10)
		if h and lp.Character == c and not tearingDown then
			diedConn = h.Died:Connect(resetPresses)
		end
	end)
end

track(lp.CharacterAdded:Connect(function(c)
	resetPresses()
	watchDeath(c)
end))
watchDeath(lp.Character)

-- chat prefix
track(lp.Chatted:Connect(function(msg)
	if msg:sub(1, 1) == "!" then
		runLine(msg:sub(2))
	end
end))

-- teardown
local function destroy()
	tearingDown = true
	-- every step is isolated: one failing cleanup must never leave the gui (and its F button) behind
	local function try(f, ...)
		local ok, err = pcall(f, ...)
		if not ok then
			warn("[FluxusAdmin] teardown: " .. tostring(err))
		end
	end
	try(flyKill)
	try(freezeKill)
	try(invStop)
	try(stopNoclip)
	try(stopSpin)
	try(espStop)
	try(ctpStop)
	try(tncStop)
	try(function()
		if diedConn then
			diedConn:Disconnect()
			diedConn = nil
		end
	end)
	try(function()
		if fbSaved then
			for k, v in pairs(fbSaved) do
				Lighting[k] = v
			end
			fbSaved = nil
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
	for _, store in ipairs({ env, _G, shared }) do
		pcall(function()
			local cur = store.FluxusAdmin
			if cur and cur.session == SESSION then
				store.FluxusAdmin = nil
			end
		end)
	end
end

local me = { destroy = destroy, version = "1.6.3", session = SESSION }
for _, store in ipairs({ env, _G, shared }) do
	pcall(function()
		store.FluxusAdmin = me
	end)
end

-- another run registered itself after this one (its takeover could not reach us): remove this copy so there is
-- only ever one F button. The same tick keeps the gui enabled and on top.
local function superseded()
	for _, store in ipairs({ env, _G, shared }) do
		local ok, cur = pcall(function()
			return store.FluxusAdmin
		end)
		if ok and cur and cur.session ~= SESSION then
			return true
		end
	end
	return false
end

do
	local acc = 0
	track(RunService.Heartbeat:Connect(function(dt)
		acc = acc + dt
		if acc < 0.5 or tearingDown then
			return
		end
		acc = 0
		if superseded() then
			destroy()
			return
		end
		if gui.Parent then
			if not gui.Enabled then
				gui.Enabled = true
			end
			if gui.DisplayOrder ~= 2147483647 then
				gui.DisplayOrder = 2147483647
			end
		end
	end))
end

print("[FluxusAdmin] loaded " .. #order .. " commands")
notify("Fluxus Admin", "loaded " .. #order .. " commands. Tap F or press ] to open the command bar.", 4)
