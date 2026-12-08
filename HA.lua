--[[
    Hydrogen Admin  v1.5.0
    Universal Roblox admin command bar, transparent gray "hydrogen" theme.

    Open the bar : click the hydrogen circle button, press ;  (opens + focuses), or RightControl (toggle)
    Autocomplete : Tab completes the selected suggestion, Up/Down moves the selection, Enter runs
    Re-executing the script cleanly replaces the previous instance.

    Plain Lua 5.1-compatible syntax on purpose (no += / continue / type annotations).
]]

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local genv = (getgenv and getgenv()) or _G
if genv.HydrogenAdmin and type(genv.HydrogenAdmin.Destroy) == "function" then
    pcall(genv.HydrogenAdmin.Destroy)
end

local VERSION = "1.5.0"
local LOGO = "rbxassetid://14086106160"

------------------------------------------------------------------------------
-- services
------------------------------------------------------------------------------
local cloneref = cloneref or function(o) return o end

local function getService(name)
    local ok, s = pcall(function() return cloneref(game:GetService(name)) end)
    if ok then return s end
    return nil
end

local Players = getService("Players")
local RunService = getService("RunService")
local TweenService = getService("TweenService")
local UserInputService = getService("UserInputService")
local TeleportService = getService("TeleportService")
local Lighting = getService("Lighting")
local HttpService = getService("HttpService")
local VirtualUser = getService("VirtualUser")
local Workspace = getService("Workspace")

local LocalPlayer = Players.LocalPlayer
local IS_TOUCH = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

------------------------------------------------------------------------------
-- theme (transparent gray)
------------------------------------------------------------------------------
local Theme = {
    BgTop = Color3.fromRGB(52, 53, 59),
    BgBottom = Color3.fromRGB(26, 27, 31),
    Bg = Color3.fromRGB(32, 33, 38),
    BgAlpha = 0.2,
    Field = Color3.fromRGB(70, 72, 80),
    Hover = Color3.fromRGB(205, 208, 220),
    Stroke = Color3.fromRGB(150, 153, 165),
    Text = Color3.fromRGB(238, 239, 243),
    Sub = Color3.fromRGB(146, 149, 160),
    Accent = Color3.fromRGB(214, 217, 228),
    Info = Color3.fromRGB(190, 194, 208),
    Ok = Color3.fromRGB(160, 205, 178),
    Warn = Color3.fromRGB(222, 198, 145),
    Err = Color3.fromRGB(218, 152, 152),
}

------------------------------------------------------------------------------
-- cleanup bookkeeping
------------------------------------------------------------------------------
local Conns = {}
local Cleanups = {}

local function track(c)
    Conns[#Conns + 1] = c
    return c
end

local function onCleanup(f)
    Cleanups[#Cleanups + 1] = f
end

------------------------------------------------------------------------------
-- small helpers
------------------------------------------------------------------------------
local EZ = Enum.EasingStyle
local ED = Enum.EasingDirection

local function tween(obj, t, props, style, dir)
    local tw = TweenService:Create(obj, TweenInfo.new(t, style or EZ.Quint, dir or ED.Out), props)
    tw:Play()
    return tw
end

local TEXT_CLASSES = { TextLabel = true, TextButton = true, TextBox = true }

local function new(class, props, children)
    local inst = Instance.new(class)
    if inst:IsA("GuiObject") then
        inst.BorderSizePixel = 0
        inst.BackgroundTransparency = 1
    end
    if TEXT_CLASSES[class] then
        inst.Font = Enum.Font.GothamMedium
        inst.TextColor3 = Theme.Text
        inst.TextSize = 13
        if class ~= "TextBox" then inst.Text = "" end
    end
    if class == "TextButton" or class == "ImageButton" then
        inst.AutoButtonColor = false
    end
    local parent
    for k, v in pairs(props or {}) do
        if k == "Parent" then parent = v else inst[k] = v end
    end
    for _, child in ipairs(children or {}) do
        child.Parent = inst
    end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(r)
    return new("UICorner", { CornerRadius = r })
end

local function stroke(color, transparency, thickness)
    return new("UIStroke", {
        Color = color,
        Transparency = transparency,
        Thickness = thickness or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    })
end

local function hex(c)
    return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

local function esc(s)
    s = tostring(s)
    s = s:gsub("&", "&amp;")
    s = s:gsub("<", "&lt;")
    s = s:gsub(">", "&gt;")
    return s
end

local function trim(s)
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    return s
end

------------------------------------------------------------------------------
-- root gui (max DisplayOrder so it sits above other scripts' guis)
------------------------------------------------------------------------------
local Gui = new("ScreenGui", {
    Name = "HydrogenAdmin",
    ResetOnSpawn = false,
    DisplayOrder = 2147483647,
    IgnoreGuiInset = true,
    OnTopOfCoreBlur = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})

local MountedIn = "?"

local function mountGui(gui)
    if syn and syn.protect_gui then pcall(syn.protect_gui, gui) end
    local getters = {}
    if gethui then getters[#getters + 1] = { "gethui", function() return gethui() end } end
    getters[#getters + 1] = { "CoreGui", function() return getService("CoreGui") end }
    getters[#getters + 1] = { "PlayerGui", function() return LocalPlayer:WaitForChild("PlayerGui") end }
    for _, g in ipairs(getters) do
        local ok, parent = pcall(g[2])
        if ok and parent then
            local set = pcall(function() gui.Parent = parent end)
            if set and gui.Parent == parent then
                MountedIn = g[1]
                return true
            end
        end
    end
    return false
end

if not mountGui(Gui) then
    error("Hydrogen Admin: could not parent the interface (gethui, CoreGui and PlayerGui all refused)")
end

------------------------------------------------------------------------------
-- notifications: small gray pills at the top of the screen
------------------------------------------------------------------------------
-- ui scale: a gui mounted in gethui/CoreGui is not DPI-scaled like PlayerGui, so on
-- phones everything renders tiny. Measure a PlayerGui probe and match its scale.
-- Manual override: getgenv().HydrogenUIScale = 2.4 before executing.
local UI_SCALE = 1
do
    if tonumber(genv.HydrogenUIScale) then
        UI_SCALE = tonumber(genv.HydrogenUIScale)
    elseif MountedIn ~= "PlayerGui" then
        pcall(function()
            local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
            local ref = Instance.new("ScreenGui")
            ref.Name = "HydrogenScaleProbe"
            ref.IgnoreGuiInset = true
            ref.Parent = pg
            task.wait(0.15)
            local a, b = Gui.AbsoluteSize, ref.AbsoluteSize
            ref:Destroy()
            if a.Y > 0 and b.Y > 0 then UI_SCALE = a.Y / b.Y end
        end)
    end
    UI_SCALE = math.clamp(UI_SCALE, 0.5, 4)
end

local NOTIF_SIDE = "right" -- "right" or "left"
local nRight = (NOTIF_SIDE == "right")
local SLIDE_X = nRight and 36 or -36
local Notif = { list = {}, count = 0 }

local notifRoot = new("Frame", {
    Name = "Notifications",
    AnchorPoint = Vector2.new(nRight and 1 or 0, 0),
    Position = UDim2.new(nRight and 1 or 0, (nRight and -14 or 14) * UI_SCALE, 0, 48 * UI_SCALE),
    Size = UDim2.new(0, 340, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    Parent = Gui,
}, {
    new("UIScale", { Scale = UI_SCALE }),
    new("UIListLayout", {
        HorizontalAlignment = nRight and Enum.HorizontalAlignment.Right or Enum.HorizontalAlignment.Left,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
    }),
})

local function dismissNotif(n, fast)
    if n.gone then return end
    n.gone = true
    local t = fast and 0.15 or 0.3
    tween(n.pill, t, { GroupTransparency = 1, Position = UDim2.new(0, SLIDE_X, 0, 0) }, EZ.Quint, ED.In)
    tween(n.holder, t, { Size = UDim2.new(0, 0, 0, 0) }, EZ.Quint, ED.In)
    task.delay(t + 0.05, function() n.holder:Destroy() end)
    for i, v in ipairs(Notif.list) do
        if v == n then
            table.remove(Notif.list, i)
            break
        end
    end
end

local function notify(text, kind, duration)
    text = tostring(text)
    if #text > 70 then text = text:sub(1, 67) .. "..." end
    local tint = Theme.Info
    if kind == "success" then tint = Theme.Ok
    elseif kind == "error" then tint = Theme.Err
    elseif kind == "warn" then tint = Theme.Warn end

    Notif.count = Notif.count + 1
    local holder = new("Frame", {
        Name = "N",
        LayoutOrder = Notif.count,
        Size = UDim2.new(0, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        Parent = notifRoot,
    })
    local pill = new("CanvasGroup", {
        Name = "Pill",
        Size = UDim2.new(0, 0, 0, 30),
        AutomaticSize = Enum.AutomaticSize.X,
        Position = UDim2.new(0, SLIDE_X, 0, 0),
        BackgroundColor3 = Theme.Bg,
        BackgroundTransparency = 0.15,
        GroupTransparency = 1,
        Parent = holder,
    }, {
        corner(UDim.new(0, 15)),
        stroke(Theme.Stroke, 0.6, 1),
        new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 14) }),
        new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
        }),
        new("Frame", {
            Name = "Dot",
            LayoutOrder = 1,
            Size = UDim2.fromOffset(6, 6),
            BackgroundColor3 = tint,
            BackgroundTransparency = 0,
        }, { corner(UDim.new(1, 0)) }),
        new("TextLabel", {
            Name = "Text",
            LayoutOrder = 2,
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.new(0, 0, 1, 0),
            Text = text,
            TextSize = 12,
            TextWrapped = false,
        }),
    })

    local n = { holder = holder, pill = pill, gone = false }
    Notif.list[#Notif.list + 1] = n

    tween(holder, 0.3, { Size = UDim2.new(0, 0, 0, 30) }, EZ.Quint, ED.Out)
    tween(pill, 0.38, { Position = UDim2.new(0, 0, 0, 0), GroupTransparency = 0 }, EZ.Quint, ED.Out)

    if #Notif.list > 4 then
        dismissNotif(Notif.list[1], true)
    end
    task.delay(duration or 2.6, function() dismissNotif(n, false) end)
end

------------------------------------------------------------------------------
-- dragging (click vs drag aware)
------------------------------------------------------------------------------
local function clampToScreen(target)
    local vp = Gui.AbsoluteSize
    local ap, as = target.AbsolutePosition, target.AbsoluteSize
    local dx, dy = 0, 0
    if ap.X < 4 then dx = 4 - ap.X
    elseif ap.X + as.X > vp.X - 4 then dx = (vp.X - 4) - (ap.X + as.X) end
    if ap.Y < 4 then dy = 4 - ap.Y
    elseif ap.Y + as.Y > vp.Y - 4 then dy = (vp.Y - 4) - (ap.Y + as.Y) end
    if dx ~= 0 or dy ~= 0 then
        local p = target.Position
        target.Position = UDim2.new(p.X.Scale, p.X.Offset + dx, p.Y.Scale, p.Y.Offset + dy)
    end
end

local function makeDraggable(handle, target, onClick, onDragged)
    local dragging, dragInput, startPos, startMouse, moved = false, nil, nil, nil, false
    track(handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            dragInput = input
            startMouse = input.Position
            startPos = target.Position
            local c
            c = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    c:Disconnect()
                    if dragging then
                        dragging = false
                        if not moved and onClick then onClick() end
                    end
                end
            end)
        end
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = input.Position - startMouse
            if not moved and d.Magnitude > 5 then
                moved = true
                if onDragged then onDragged() end
            end
            if moved then
                target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
                clampToScreen(target)
            end
        end
    end))
end

------------------------------------------------------------------------------
-- character helpers
------------------------------------------------------------------------------
local function getChar() return LocalPlayer.Character end

local function getHum()
    local c = LocalPlayer.Character
    return c and c:FindFirstChildOfClass("Humanoid")
end

local function rootOf(c)
    if not c then return nil end
    return c:FindFirstChild("HumanoidRootPart") or c.PrimaryPart or c:FindFirstChild("Torso") or c:FindFirstChild("UpperTorso")
end

local function getRoot() return rootOf(LocalPlayer.Character) end

local function findPlayer(q)
    if not q or q == "" then return nil end
    q = q:lower()
    if q == "me" then return LocalPlayer end
    if q == "random" then
        local others = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then others[#others + 1] = p end
        end
        if #others == 0 then return nil end
        return others[math.random(1, #others)]
    end
    local best, bestScore
    for _, p in ipairs(Players:GetPlayers()) do
        local n, d = p.Name:lower(), p.DisplayName:lower()
        local s = 0
        if n == q or d == q then s = 3
        elseif n:sub(1, #q) == q or d:sub(1, #q) == q then s = 2
        elseif n:find(q, 1, true) or d:find(q, 1, true) then s = 1 end
        if s > 0 and (not bestScore or s > bestScore) then
            best, bestScore = p, s
        end
    end
    return best
end

local function faceCamera(pos)
    local cam = Workspace.CurrentCamera
    local look = cam and cam.CFrame.LookVector or Vector3.new(0, 0, -1)
    local flat = Vector3.new(look.X, 0, look.Z)
    if flat.Magnitude < 1e-3 then return CFrame.new(pos) end
    return CFrame.lookAt(pos, pos + flat)
end

local DEFAULT_WS, DEFAULT_JP = 16, 50
do
    local h = getHum()
    if h then
        DEFAULT_WS = h.WalkSpeed
        DEFAULT_JP = h.JumpPower
    end
end

------------------------------------------------------------------------------
-- shared state
------------------------------------------------------------------------------
local Loops = { ws = nil, jp = nil }
local Noclip = { on = false, conn = nil, changed = setmetatable({}, { __mode = "k" }) }
local Fly = {
    enabled = false, running = false, mode = nil, speed = 60,
    vel = Vector3.new(0, 0, 0), objs = {}, button = nil, conn = nil,
    acc = 0, tween = nil, noclipWas = false,
    cfSpeed = 1, part = nil, -- cframefly uses OP Admin units: 1 = 1 stud per frame at 60 fps
}
local FlyUI = {}
local Panel = { open = false, token = 0, showAll = false, sel = {}, selIdx = 1, rows = {}, moved = false }

------------------------------------------------------------------------------
-- fly toggle button (circle, draggable, click = off/on)
------------------------------------------------------------------------------
local FLY_LABELS = { fly = "FLY", cframefly = "CFLY", bypassfly = "BYP", tweenfly = "TWN", tweennoclip = "TNC" }

function FlyUI.ensure()
    if Fly.button and Fly.button.Parent then return end
    local b = new("TextButton", {
        Name = "HydrogenFlyToggle",
        Size = UDim2.fromOffset(54, 54),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(1, -82 * UI_SCALE, 0.6, 0),
        BackgroundColor3 = Theme.Bg,
        BackgroundTransparency = 0.4,
        Parent = Gui,
    }, {
        corner(UDim.new(1, 0)),
        new("UIScale", { Name = "Scale", Scale = 0 }),
        new("UIStroke", { Name = "Ring", Color = Theme.Stroke, Transparency = 0.6, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
        new("TextLabel", {
            Name = "Mode", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -7),
            Size = UDim2.new(1, 0, 0, 16), Text = "FLY", Font = Enum.Font.GothamBold, TextSize = 13,
        }),
        new("TextLabel", {
            Name = "State", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 8),
            Size = UDim2.new(1, 0, 0, 12), Text = "OFF", TextSize = 10, TextColor3 = Theme.Sub,
        }),
    })
    Fly.button = b
    makeDraggable(b, b, function()
        if not Fly.mode then return end
        Fly.setEnabled(not Fly.enabled)
        if Fly.enabled then notify("Fly on", "success", 1.4) else notify("Fly off", "info", 1.4) end
    end)
    tween(b.Scale, 0.45, { Scale = UI_SCALE }, EZ.Back, ED.Out)
end

-- breathing ring while Fly is on, so the on/off state reads at a glance
-- without having to read the State label
local flyPulseToken = 0
local function flyPulse()
    local b = Fly.button
    if not (b and b.Parent and Fly.enabled) then return end
    flyPulseToken = flyPulseToken + 1
    local tk = flyPulseToken
    local function step(toDim)
        if tk ~= flyPulseToken or not (Fly.enabled and b.Parent) then return end
        local tw = tween(b.Ring, 1.0, { Transparency = toDim and 0.35 or 0.05 }, EZ.Sine, ED.InOut)
        tw.Completed:Connect(function(state)
            if state == Enum.PlaybackState.Completed then step(not toDim) end
        end)
    end
    step(true)
end

function FlyUI.update()
    local b = Fly.button
    if not (b and b.Parent) then return end
    local on = Fly.enabled
    b.Mode.Text = FLY_LABELS[Fly.mode] or "FLY"
    b.State.Text = on and "ON" or "OFF"
    tween(b, 0.25, { BackgroundTransparency = on and 0.12 or 0.45 })
    tween(b.Ring, 0.25, { Transparency = on and 0.05 or 0.65, Color = on and Theme.Accent or Theme.Stroke })
    tween(b.Mode, 0.25, { TextColor3 = on and Theme.Text or Theme.Sub })
    tween(b.State, 0.25, { TextColor3 = on and Theme.Accent or Theme.Sub })
    if on then
        flyPulse()
    else
        flyPulseToken = flyPulseToken + 1
    end
end

function FlyUI.remove()
    flyPulseToken = flyPulseToken + 1
    local b = Fly.button
    Fly.button = nil
    if b and b.Parent then
        tween(b.Scale, 0.22, { Scale = 0 }, EZ.Back, ED.In)
        task.delay(0.26, function() b:Destroy() end)
    end
end

------------------------------------------------------------------------------
-- noclip
------------------------------------------------------------------------------
function Noclip.enable()
    if Noclip.on then return end
    Noclip.on = true
    Noclip.conn = RunService.Stepped:Connect(function()
        local c = LocalPlayer.Character
        if not c then return end
        for _, p in ipairs(c:GetDescendants()) do
            if p:IsA("BasePart") and p.CanCollide then
                Noclip.changed[p] = true
                p.CanCollide = false
            end
        end
    end)
end

function Noclip.disable()
    if not Noclip.on then return end
    Noclip.on = false
    if Noclip.conn then
        Noclip.conn:Disconnect()
        Noclip.conn = nil
    end
    for p in pairs(Noclip.changed) do
        if p.Parent then p.CanCollide = true end
    end
    Noclip.changed = setmetatable({}, { __mode = "k" })
end
onCleanup(function() Noclip.disable() end)

------------------------------------------------------------------------------
-- fly: input + four modes (+ tween noclip)
------------------------------------------------------------------------------
local controlModule
local controlTried = false

local function getControls()
    if not controlTried then
        controlTried = true
        pcall(function()
            local ps = LocalPlayer:WaitForChild("PlayerScripts", 3)
            local pm = ps and ps:WaitForChild("PlayerModule", 3)
            if pm then controlModule = require(pm):GetControls() end
        end)
    end
    return controlModule
end
task.spawn(getControls)

-- returns a camera-space move vector: x = right, z = back (W gives z = -1)
local function getMoveVector()
    local cm = controlModule
    if cm then
        local ok, mv = pcall(cm.GetMoveVector, cm)
        if ok and typeof(mv) == "Vector3" then return mv end
    end
    local hum = getHum()
    local cam = Workspace.CurrentCamera
    if not (hum and cam) then return Vector3.new(0, 0, 0) end
    local look = cam.CFrame.LookVector
    local flat = Vector3.new(look.X, 0, look.Z)
    if flat.Magnitude < 1e-3 then flat = Vector3.new(0, 0, -1) end
    flat = flat.Unit
    local right = flat:Cross(Vector3.new(0, 1, 0))
    local md = hum.MoveDirection
    return Vector3.new(md:Dot(right), 0, -md:Dot(flat))
end

-- +1 for E / Space, -1 for Q / LeftControl
local function verticalInput()
    local up = 0
    if not UserInputService:GetFocusedTextBox() then
        if UserInputService:IsKeyDown(Enum.KeyCode.E) or UserInputService:IsKeyDown(Enum.KeyCode.Space) then up = up + 1 end
        if UserInputService:IsKeyDown(Enum.KeyCode.Q) or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then up = up - 1 end
    end
    return up
end

local function flyDirection()
    local cam = Workspace.CurrentCamera
    local mv = getMoveVector()
    local dir = cam.CFrame:VectorToWorldSpace(Vector3.new(mv.X, 0, mv.Z))
    dir = dir + Vector3.new(0, verticalInput(), 0)
    if dir.Magnitude > 1 then dir = dir.Unit end
    return dir
end

local FlyModes = {}

-- fly: BodyVelocity + BodyGyro, velocity smoothed
FlyModes.fly = {
    start = function(hum, root)
        local bv = Instance.new("BodyVelocity")
        bv.Name = "HydrogenFlyVel"
        bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
        bv.Velocity = Vector3.new(0, 0, 0)
        bv.Parent = root
        local bg = Instance.new("BodyGyro")
        bg.Name = "HydrogenFlyGyro"
        bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
        bg.P = 9e4
        bg.D = 800
        bg.CFrame = root.CFrame
        bg.Parent = root
        Fly.objs = { bv, bg }
        hum.PlatformStand = true
    end,
    step = function(dt, hum, root)
        local bv, bg = Fly.objs[1], Fly.objs[2]
        if not (bv and bg) then return end
        if bv.Parent ~= root then bv.Parent = root end
        if bg.Parent ~= root then bg.Parent = root end
        Fly.vel = Fly.vel:Lerp(flyDirection() * Fly.speed, math.clamp(dt * 10, 0, 1))
        bv.Velocity = Fly.vel
        bg.CFrame = Workspace.CurrentCamera.CFrame
    end,
    stop = function(hum, root)
        for _, o in ipairs(Fly.objs) do o:Destroy() end
        Fly.objs = {}
        if hum then hum.PlatformStand = false end
    end,
}

-- cframefly: ported from OP Admin's cframefly. An invisible anchored part is
-- aimed along the camera and moved by the move vector; the character is pivoted
-- onto it every Heartbeat while the Humanoid is held in Running.
-- Speed is in OP Admin units (1 = 1 stud per frame at 60 fps, scaled by dt here).
FlyModes.cframefly = {
    start = function(hum, root)
        local char = getChar()
        if Fly.part then Fly.part:Destroy() end
        local part = Instance.new("Part")
        part.Name = "HydrogenFlightPart"
        part.Anchored = true
        part.CanCollide = false
        part.Transparency = 1
        part.CFrame = char:GetPivot()
        part.Parent = Workspace
        Fly.part = part
    end,
    step = function(dt, hum, root)
        local part, char = Fly.part, getChar()
        if not (part and part.Parent and char) then return end
        local cam = Workspace.CurrentCamera
        part.CFrame = CFrame.lookAt(part.Position, (cam.CFrame * CFrame.new(0, 0, -250)).Position)
        hum:ChangeState(Enum.HumanoidStateType.Running)
        char:PivotTo(part.CFrame)
        root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
        local mv = getMoveVector()
        local stepLen = Fly.cfSpeed * 60 * dt
        part.CFrame = part.CFrame * CFrame.new(Vector3.new(mv.X, 0, mv.Z) * stepLen) + Vector3.new(0, verticalInput() * stepLen, 0)
    end,
    stop = function(hum, root)
        if Fly.part then
            Fly.part:Destroy()
            Fly.part = nil
        end
        if root then
            root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
            root.CFrame = faceCamera(root.Position)
        end
    end,
}

-- bypassfly: creates no instances, writes no CFrame, no PlatformStand; sets
-- AssemblyLinearVelocity directly while holding the Humanoid in Freefall
FlyModes.bypassfly = {
    start = function(hum, root)
        hum:ChangeState(Enum.HumanoidStateType.Freefall)
    end,
    step = function(dt, hum, root)
        local st = hum:GetState()
        if st ~= Enum.HumanoidStateType.Freefall and st ~= Enum.HumanoidStateType.Jumping then
            hum:ChangeState(Enum.HumanoidStateType.Freefall)
        end
        local dir = flyDirection()
        Fly.vel = Fly.vel:Lerp(dir * Fly.speed, math.clamp(dt * 10, 0, 1))
        local bob = 0
        if dir.Magnitude < 0.02 then bob = math.sin(os.clock() * 2.4) * 0.4 end
        root.AssemblyLinearVelocity = Fly.vel + Vector3.new(0, bob, 0)
    end,
    stop = function(hum, root)
        if root then root.AssemblyLinearVelocity = Vector3.new(0, 0, 0) end
        if hum then hum:ChangeState(Enum.HumanoidStateType.GettingUp) end
    end,
}

-- tweenfly: TweenService glides the root along the input direction
local function tweenStep(dt, hum, root)
    root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
    Fly.acc = Fly.acc + dt
    if Fly.acc < 0.1 then return end
    local elapsed = Fly.acc
    Fly.acc = 0
    if Fly.tween then
        Fly.tween:Cancel()
        Fly.tween = nil
    end
    local dir = flyDirection()
    if dir.Magnitude < 0.02 then return end
    local newPos = root.Position + dir * Fly.speed * elapsed
    Fly.tween = tween(root, elapsed, { CFrame = faceCamera(newPos) }, EZ.Linear, ED.Out)
end

FlyModes.tweenfly = {
    start = function(hum, root)
        hum.PlatformStand = true
    end,
    step = tweenStep,
    stop = function(hum, root)
        if hum then hum.PlatformStand = false end
    end,
}

-- tweennoclip: tweenfly with collisions disabled (glide through walls)
FlyModes.tweennoclip = {
    start = function(hum, root)
        Fly.noclipWas = Noclip.on
        Noclip.enable()
        hum.PlatformStand = true
    end,
    step = tweenStep,
    stop = function(hum, root)
        if not Fly.noclipWas then Noclip.disable() end
        if hum then hum.PlatformStand = false end
    end,
}

function Fly.halt()
    if Fly.conn then
        Fly.conn:Disconnect()
        Fly.conn = nil
    end
    if Fly.tween then
        Fly.tween:Cancel()
        Fly.tween = nil
    end
    if Fly.running then
        local m = FlyModes[Fly.mode]
        if m and m.stop then pcall(m.stop, getHum(), getRoot()) end
        Fly.running = false
    end
end

function Fly.run()
    local hum, root = getHum(), getRoot()
    local m = FlyModes[Fly.mode]
    if not (hum and root and m) then return false end
    Fly.halt()
    Fly.vel = Vector3.new(0, 0, 0)
    Fly.acc = 0
    local ok = pcall(m.start, hum, root)
    if not ok then
        pcall(m.stop, hum, root)
        return false
    end
    Fly.running = true
    Fly.conn = RunService.Heartbeat:Connect(function(dt)
        local h, r = getHum(), getRoot()
        if not (h and r) or h.Health <= 0 then return end
        pcall(m.step, dt, h, r)
    end)
    return true
end

function Fly.setEnabled(on)
    if on then
        if Fly.mode then Fly.enabled = Fly.run() end
    else
        Fly.halt()
        Fly.enabled = false
    end
    FlyUI.update()
end

function Fly.begin(mode, speed)
    if not (getHum() and getRoot()) then error("no character", 0) end
    Fly.halt()
    Fly.mode = mode
    if speed then
        if mode == "cframefly" then
            Fly.cfSpeed = math.clamp(speed, 0.05, 20)
        else
            Fly.speed = math.clamp(speed, 1, 1000)
        end
    end
    FlyUI.ensure()
    Fly.enabled = Fly.run()
    FlyUI.update()
    if Fly.enabled then
        notify(mode .. " on  |  speed " .. tostring(mode == "cframefly" and Fly.cfSpeed or Fly.speed), "success")
    else
        notify("could not start " .. mode, "error")
    end
end

function Fly.remove()
    Fly.halt()
    Fly.enabled = false
    Fly.mode = nil
    FlyUI.remove()
end
onCleanup(function() Fly.halt() end)

track(LocalPlayer.CharacterAdded:Connect(function()
    if Fly.enabled then
        Fly.running = false
        task.wait(0.8)
        if Fly.enabled then Fly.enabled = Fly.run() FlyUI.update() end
    end
end))

------------------------------------------------------------------------------
-- other feature state
------------------------------------------------------------------------------
-- loopwalkspeed / loopjumppower
track(RunService.Heartbeat:Connect(function()
    if not (Loops.ws or Loops.jp) then return end
    local hum = getHum()
    if not hum then return end
    if Loops.ws and hum.WalkSpeed ~= Loops.ws then hum.WalkSpeed = Loops.ws end
    if Loops.jp then
        if not hum.UseJumpPower then hum.UseJumpPower = true end
        if hum.JumpPower ~= Loops.jp then hum.JumpPower = Loops.jp end
    end
end))

-- speed mods (all paused while a fly mode is running or while seated)
-- bypass : horizontal AssemblyLinearVelocity = MoveDirection * speed, WalkSpeed untouched
-- cframe : CFrame boost on top of the real WalkSpeed; value is a multiplier (2 = double)
-- tp     : tpwalk, Model:TranslateBy(MoveDirection * studs); 1 = 1 stud per frame at 60 fps
local SpeedMod = { bypass = nil, cframe = nil, tp = nil }
track(RunService.Heartbeat:Connect(function(dt)
    if not (SpeedMod.bypass or SpeedMod.cframe or SpeedMod.tp) or Fly.running then return end
    local h, c, r = getHum(), getChar(), getRoot()
    if not (h and c and r) or h.Health <= 0 or h.Sit then return end
    local md = h.MoveDirection
    if md.Magnitude < 0.01 then return end
    local flat = Vector3.new(md.X, 0, md.Z)
    if SpeedMod.bypass then
        local v = r.AssemblyLinearVelocity
        r.AssemblyLinearVelocity = Vector3.new(md.X * SpeedMod.bypass, v.Y, md.Z * SpeedMod.bypass)
    end
    if SpeedMod.cframe then
        r.CFrame = r.CFrame + flat * (h.WalkSpeed * (SpeedMod.cframe - 1) * dt)
    end
    if SpeedMod.tp then
        c:TranslateBy(flat * (SpeedMod.tp * 60 * dt))
    end
end))

-- fling: single-target or fling-all, BodyVelocity + CFrame snap loop
local Fling = { targets = {}, all = false, spectate = false, conn = nil }

local function flingOne(target)
    local hum, root = getHum(), getRoot()
    if not (hum and root) then return end
    local tChar = target.Character
    local tHum = tChar and tChar:FindFirstChildOfClass("Humanoid")
    local tRoot = tHum and rootOf(tChar)
    if not (tChar and tHum and tRoot) then return end
    if tRoot.AssemblyLinearVelocity.Magnitude > 30 then return end

    local bv = Instance.new("BodyVelocity")
    bv.Name = "HydrogenFlingVel"
    bv.MaxForce = Vector3.new(9e9, 9e9, 9e9)
    bv.Velocity = Vector3.new(-9e4, 9e4, -9e4)
    bv.Parent = root

    local startTime = os.clock()
    while root.Parent and tRoot.Parent and hum.Health > 0 and os.clock() - startTime < 0.15 do
        root.CFrame = CFrame.new(tRoot.Position) * CFrame.new(0, 1.5, 0)
        root.AssemblyAngularVelocity = Vector3.new(9e5, 9e5, 9e5)
        if tRoot.AssemblyLinearVelocity.Magnitude > 600 then break end
        RunService.Heartbeat:Wait()
    end

    bv:Destroy()
    root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
    hum:ChangeState(Enum.HumanoidStateType.GettingUp)
end

function Fling.loop()
    if Fling.conn then return end
    Fling.conn = RunService.Heartbeat:Connect(function()
        if not Fling.all and next(Fling.targets) == nil then
            Fling.conn:Disconnect()
            Fling.conn = nil
            return
        end
        if Fling.all then
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= LocalPlayer and p.Character then
                    local h = p.Character:FindFirstChildOfClass("Humanoid")
                    local r = h and rootOf(p.Character)
                    if h and r and not h.Sit and r.AssemblyLinearVelocity.Magnitude < 30 then
                        task.spawn(flingOne, p)
                    end
                end
            end
        else
            for p in pairs(Fling.targets) do
                if p.Parent and p.Character then
                    local h = p.Character:FindFirstChildOfClass("Humanoid")
                    local r = h and rootOf(p.Character)
                    if h and r and not h.Sit and r.AssemblyLinearVelocity.Magnitude < 30 then
                        task.spawn(flingOne, p)
                    end
                end
            end
        end
    end)
end

track(RunService.RenderStepped:Connect(function()
    if not Fling.spectate then return end
    local sub
    if Fling.all then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer and p.Character then
                local h = p.Character:FindFirstChildOfClass("Humanoid")
                if h then sub = h break end
            end
        end
    else
        for p in pairs(Fling.targets) do
            if p.Character then
                local h = p.Character:FindFirstChildOfClass("Humanoid")
                if h then sub = h break end
            end
        end
    end
    local cam = Workspace.CurrentCamera
    if sub then
        cam.CameraSubject = sub
    else
        local own = getHum()
        if own then cam.CameraSubject = own end
    end
end))

onCleanup(function()
    Fling.all = false
    Fling.spectate = false
    Fling.targets = {}
    if Fling.conn then
        Fling.conn:Disconnect()
        Fling.conn = nil
    end
    local own = getHum()
    if own then Workspace.CurrentCamera.CameraSubject = own end
end)

-- uafling: network-ownership fling. Nearby BaseParts are retained, given a
-- global velocity, and chained with AlignPosition + Torque to an anchor part
-- that tracks you (or a target), so physics flings whoever touches them.
-- sethiddenproperty is optional: without it the trick still works locally,
-- it just doesn't force the server to simulate you at long range.
local UAF = {
    active = false, part = nil, attach = nil, descConn = nil, renderConn = nil,
    target = nil, selfTarget = false, showParts = false, highlights = {},
    clickFling = false, viewTarget = false,
}

if not genv.HydrogenNetwork then
    genv.HydrogenNetwork = { parts = {}, vel = Vector3.new(0, 0, 0) }
    pcall(function()
        if sethiddenproperty then
            sethiddenproperty(LocalPlayer, "SimulationRadius", math.huge)
            sethiddenproperty(LocalPlayer, "MaxSimulationRadius", math.huge)
        end
    end)
    track(RunService.Heartbeat:Connect(function()
        local net = genv.HydrogenNetwork
        for _, part in ipairs(net.parts) do
            if part and part.Parent then
                part.AssemblyLinearVelocity = net.vel
            end
        end
    end))
end
local Net = genv.HydrogenNetwork

local function uafEligible(v)
    if not v:IsA("BasePart") or v.Anchored then return false end
    local char = getChar()
    if char and v:IsDescendantOf(char) then return false end
    if v:FindFirstAncestorOfClass("Tool") then return false end
    local model = v:FindFirstAncestorOfClass("Model")
    if model and (model:FindFirstChildOfClass("Humanoid") or model:FindFirstChild("Head")) then return false end
    return true
end

local function uafGrab(v)
    if not uafEligible(v) then return end
    for _, x in ipairs(v:GetChildren()) do
        if x:IsA("BodyMover") or x:IsA("RocketPropulsion") or x.Name == "HydrogenUAF" then
            x:Destroy()
        end
    end
    v.CanCollide = false
    Net.parts[#Net.parts + 1] = v
    pcall(function() v.CustomPhysicalProperties = PhysicalProperties.new(0, 0, 0, 0, 0) end)
    local a2 = Instance.new("Attachment")
    a2.Name = "HydrogenUAF"
    a2.Parent = v
    local ap = Instance.new("AlignPosition")
    ap.Name = "HydrogenUAFAlign"
    ap.MaxForce = math.huge
    ap.MaxVelocity = math.huge
    ap.Responsiveness = 500
    ap.Attachment0 = a2
    ap.Attachment1 = UAF.attach
    ap.Parent = v
    local tq = Instance.new("Torque")
    tq.Name = "HydrogenUAFTorque"
    tq.Torque = Vector3.new(200000, 200000, 200000)
    tq.Attachment0 = a2
    tq.Parent = v
    if UAF.showParts and not UAF.highlights[v] then
        local hl = Instance.new("Highlight")
        hl.FillColor = Theme.Ok
        hl.OutlineColor = Theme.Text
        hl.FillTransparency = 0.5
        hl.Parent = v
        UAF.highlights[v] = hl
    end
end

local function uafStop()
    UAF.active = false
    if UAF.descConn then UAF.descConn:Disconnect() UAF.descConn = nil end
    if UAF.renderConn then UAF.renderConn:Disconnect() UAF.renderConn = nil end
    for _, hl in pairs(UAF.highlights) do if hl then hl:Destroy() end end
    UAF.highlights = {}
    Net.vel = Vector3.new(0, 0, 0)
    for _, p in ipairs(Net.parts) do
        if p and p.Parent then p.AssemblyLinearVelocity = Vector3.new(0, 0, 0) end
    end
    if UAF.part then
        UAF.part:Destroy()
        UAF.part = nil
        UAF.attach = nil
    end
end

local function uafStart()
    if UAF.active then return end
    UAF.active = true
    Net.vel = Vector3.new(25, 25, 25)
    if not UAF.part then
        local part = Instance.new("Part")
        part.Name = "HydrogenUAFAnchor"
        part.Anchored = true
        part.CanCollide = false
        part.Transparency = 1
        part.Size = Vector3.new(1, 1, 1)
        part.Parent = Workspace
        UAF.part = part
        local att = Instance.new("Attachment")
        att.Parent = part
        UAF.attach = att
    end
    for _, v in ipairs(Workspace:GetDescendants()) do uafGrab(v) end
    UAF.descConn = Workspace.DescendantAdded:Connect(function(v)
        if UAF.active then uafGrab(v) end
    end)
    UAF.renderConn = RunService.RenderStepped:Connect(function()
        if not (UAF.active and UAF.part) then return end
        local root
        if UAF.selfTarget then
            root = getRoot()
        elseif UAF.target and UAF.target.Character then
            root = rootOf(UAF.target.Character)
        end
        if root then UAF.part.CFrame = root.CFrame end
    end)
end
onCleanup(uafStop)

-- uafling: temporarily retarget at a player for half a second, then revert
-- (used by click-fling); never leaves the feature in a different on/off state
-- than it found it in
function UAF.pulse(player)
    local wasActive = UAF.active
    local prevSelf, prevTarget = UAF.selfTarget, UAF.target
    UAF.selfTarget = false
    UAF.target = player
    if not UAF.active then uafStart() end
    task.delay(0.5, function()
        if UAF.target == player then
            if wasActive then
                UAF.selfTarget = prevSelf
                UAF.target = prevTarget
            else
                uafStop()
            end
        end
    end)
end

track(RunService.Heartbeat:Connect(function()
    if not UAF.viewTarget then return end
    local cam = Workspace.CurrentCamera
    if not UAF.selfTarget and UAF.target and UAF.target.Character then
        local h = UAF.target.Character:FindFirstChildOfClass("Humanoid")
        if h then cam.CameraSubject = h end
    else
        local h = getHum()
        if h then cam.CameraSubject = h end
    end
end))

track(UserInputService.InputBegan:Connect(function(input, gp)
    if gp or not UAF.clickFling then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
    local cam = Workspace.CurrentCamera
    local loc = UserInputService:GetMouseLocation()
    local ray = cam:ViewportPointToRay(loc.X, loc.Y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local char = getChar()
    params.FilterDescendantsInstances = char and { char } or {}
    local result = Workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
    if result and result.Instance then
        local model = result.Instance:FindFirstAncestorOfClass("Model")
        local plr = model and Players:GetPlayerFromCharacter(model)
        if plr and plr ~= LocalPlayer then
            UAF.pulse(plr)
        end
    end
end))

onCleanup(function()
    UAF.viewTarget = false
    UAF.clickFling = false
    local h = getHum()
    if h then Workspace.CurrentCamera.CameraSubject = h end
end)

-- possaver: save/load named positions to disk, keyed by this game's PlaceId.
-- Needs isfile/readfile/writefile; without them the commands say so and do nothing.
local function possAvailable() return isfile ~= nil and writefile ~= nil and readfile ~= nil end
local function possFile() return "hydrogen_positions_" .. tostring(game.PlaceId) .. ".json" end

local function possLoad()
    if not (possAvailable() and HttpService) then return {} end
    local ok, data = pcall(function()
        if isfile(possFile()) then return HttpService:JSONDecode(readfile(possFile())) end
        return {}
    end)
    if ok and type(data) == "table" then return data end
    return {}
end

local function possSave(data)
    if not (possAvailable() and HttpService) then return end
    pcall(function() writefile(possFile(), HttpService:JSONEncode(data)) end)
end

------------------------------------------------------------------------------
-- hydrogen-themed panels for fling / uafling / possaver (transparent gray,
-- rounded corners, gradient, same drag/scale/fade as the command bar)
------------------------------------------------------------------------------
local function makePanel(name, title, w, h)
    -- mobile/PC compatibility: clamp the logical size to the viewport before
    -- UI_SCALE is applied, so a 260-wide panel never overflows a phone screen
    do
        local vp = Gui.AbsoluteSize
        w = math.clamp(w, 200, math.max(200, vp.X / UI_SCALE - 24))
        h = math.clamp(h, 160, math.max(160, vp.Y / UI_SCALE - 24))
    end
    local panel = new("CanvasGroup", {
        Name = name, Visible = false,
        Position = UDim2.new(0.5, -w / 2, 0.5, -h / 2),
        Size = UDim2.fromOffset(w, h),
        GroupTransparency = 1,
        Parent = Gui,
    }, {
        new("UIScale", { Name = "Scale", Scale = 0.95 * UI_SCALE }),
    })
    -- re-clamp on screen resize/rotation so an open panel never ends up
    -- partly off-screen (clampToScreen reads AbsoluteSize, which already
    -- reflects UIScale, so this works whether mounted via gethui or PlayerGui)
    track(Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        clampToScreen(panel)
    end))
    local body = new("Frame", {
        Name = "Body", Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = Theme.BgAlpha,
        Parent = panel,
    }, {
        corner(UDim.new(0, 12)),
        stroke(Theme.Stroke, 0.6, 1),
        new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Theme.BgTop, Theme.BgBottom) }),
    })
    local head = new("Frame", {
        Name = "Head", Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, Active = true, Parent = body,
    })
    new("TextLabel", {
        Name = "Title", Position = UDim2.new(0, 14, 0, 0), Size = UDim2.new(1, -70, 1, 0),
        Text = title, Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
        Parent = head,
    })
    local closeBtn = new("TextButton", {
        Name = "Close", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(22, 22), Text = "x", TextSize = 13, BackgroundColor3 = Theme.Field,
        BackgroundTransparency = 0.3, Parent = head,
    }, { corner(UDim.new(1, 0)) })
    local minBtn = new("TextButton", {
        Name = "Min", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -38, 0.5, 0),
        Size = UDim2.fromOffset(22, 22), Text = "-", TextSize = 14, BackgroundColor3 = Theme.Field,
        BackgroundTransparency = 0.3, Parent = head,
    }, { corner(UDim.new(1, 0)) })
    local content = new("Frame", {
        Name = "Content", Position = UDim2.new(0, 0, 0, 34), Size = UDim2.new(1, 0, 1, -34),
        BackgroundTransparency = 1, Parent = body,
    })

    local api = { panel = panel, content = content, fullSize = UDim2.fromOffset(w, h), minimized = false }
    makeDraggable(head, panel, nil, nil)

    function api.show()
        panel.Visible = true
        panel.Scale.Scale = 0.95 * UI_SCALE
        panel.GroupTransparency = 1
        tween(panel.Scale, 0.3, { Scale = UI_SCALE }, EZ.Quint, ED.Out)
        tween(panel, 0.26, { GroupTransparency = 0 }, EZ.Quint, ED.Out)
        task.defer(function() clampToScreen(panel) end)
    end
    function api.hide()
        tween(panel.Scale, 0.2, { Scale = 0.95 * UI_SCALE }, EZ.Quad, ED.In)
        tween(panel, 0.2, { GroupTransparency = 1 }, EZ.Quad, ED.In)
        task.delay(0.22, function() panel.Visible = false end)
    end
    closeBtn.MouseButton1Click:Connect(api.hide)
    minBtn.MouseButton1Click:Connect(function()
        api.minimized = not api.minimized
        content.Visible = not api.minimized
        local target = api.minimized and UDim2.fromOffset(w, 34) or api.fullSize
        tween(panel, 0.22, { Size = target }, EZ.Quint, ED.Out)
        minBtn.Text = api.minimized and "+" or "-"
    end)
    return api
end

-- a real on/off switch, styled and animated like the Fly circle button:
-- rounded track, sliding knob, accent color on, dim gray off, smooth tween.
-- ROW_H is its outer height so callers can lay out consecutive rows.
local SWITCH_ROW_H = 38

local function makeSwitch(parent, y, label, initial, onToggle)
    local row = new("Frame", {
        Name = "Switch", Position = UDim2.new(0, 10, 0, y), Size = UDim2.new(1, -20, 0, 32),
        BackgroundColor3 = Theme.Field, BackgroundTransparency = 0.45, Parent = parent,
    }, { corner(UDim.new(0, 8)) })
    new("TextLabel", {
        Name = "Label", Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -62, 1, 0),
        Text = label, TextSize = 11, Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
    })
    local track_ = new("TextButton", {
        Name = "Track", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.fromOffset(42, 22), Text = "", BackgroundColor3 = Theme.Bg,
        BackgroundTransparency = 0.2, Parent = row,
    }, { corner(UDim.new(1, 0)), stroke(Theme.Stroke, 0.5, 1) })
    local knob = new("Frame", {
        Name = "Knob", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0),
        Size = UDim2.fromOffset(18, 18), BackgroundColor3 = Theme.Sub, Parent = track_,
    }, { corner(UDim.new(1, 0)) })

    local on = initial or false
    local function paint(animate)
        local knobPos = on and UDim2.new(1, -20, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
        local trackColor = on and Theme.Accent or Theme.Bg
        local knobColor = on and Theme.Text or Theme.Sub
        local trackTrans = on and 0.05 or 0.2
        if animate then
            tween(knob, 0.18, { Position = knobPos, BackgroundColor3 = knobColor }, EZ.Quint, ED.Out)
            tween(track_, 0.18, { BackgroundColor3 = trackColor, BackgroundTransparency = trackTrans })
        else
            knob.Position = knobPos
            knob.BackgroundColor3 = knobColor
            track_.BackgroundColor3 = trackColor
            track_.BackgroundTransparency = trackTrans
        end
    end
    paint(false)

    track_.MouseButton1Click:Connect(function()
        on = not on
        paint(true)
        onToggle(on)
    end)

    local api = {}
    function api.get() return on end
    function api.set(v, silent)
        if v == on then return end
        on = v
        paint(true)
        if not silent then onToggle(on) end
    end
    return api
end

-- FLING panel: fling-all / spectate toggles, clickable player list
local FlingUI = {}
do
    local api = makePanel("HydrogenFlingPanel", "FLING", 260, 380)
    local allSwitch = makeSwitch(api.content, 6, "Fling All", Fling.all, function(on)
        Fling.all = on
        if on then Fling.loop() end
    end)
    local specSwitch = makeSwitch(api.content, 6 + SWITCH_ROW_H, "Spectate Target", Fling.spectate, function(on)
        Fling.spectate = on
    end)
    local list = new("ScrollingFrame", {
        Name = "List", Position = UDim2.new(0, 10, 0, 12 + SWITCH_ROW_H * 2), Size = UDim2.new(1, -20, 1, -20 - SWITCH_ROW_H * 2),
        BackgroundTransparency = 1, CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Accent, ScrollBarImageTransparency = 0.5, Parent = api.content,
    }, { new("UIListLayout", { SortOrder = Enum.SortOrder.Name, Padding = UDim.new(0, 6) }) })

    local rows = {}

    local function rowFor(p)
        if rows[p] then return rows[p] end
        local row = new("TextButton", {
            Name = p.Name, Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = Theme.Field,
            BackgroundTransparency = Fling.targets[p] and 0.15 or 0.35, Text = "", Parent = list,
        }, {
            corner(UDim.new(0, 8)),
            new("ImageLabel", { Name = "Thumb", Position = UDim2.new(0, 6, 0.5, -15), Size = UDim2.fromOffset(30, 30), BackgroundTransparency = 1 }, { corner(UDim.new(1, 0)) }),
            new("TextLabel", { Name = "Nm", Position = UDim2.new(0, 44, 0, 4), Size = UDim2.new(1, -54, 0, 16), Text = p.DisplayName, Font = Enum.Font.GothamBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }),
            new("TextLabel", { Name = "Un", Position = UDim2.new(0, 44, 0, 20), Size = UDim2.new(1, -54, 0, 14), Text = "@" .. p.Name, TextSize = 9, TextColor3 = Theme.Sub, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }),
        })
        task.spawn(function()
            local ok, img = pcall(function() return Players:GetUserThumbnailAsync(p.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48) end)
            if ok and row.Parent then row.Thumb.Image = img end
        end)
        row.MouseButton1Click:Connect(function()
            if Fling.targets[p] then
                Fling.targets[p] = nil
                tween(row, 0.15, { BackgroundColor3 = Theme.Field, BackgroundTransparency = 0.35 })
            else
                Fling.targets[p] = true
                Fling.loop()
                tween(row, 0.15, { BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.15 })
            end
        end)
        rows[p] = row
        return row
    end

    local function refresh()
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then rowFor(p) end
        end
        for p, row in pairs(rows) do
            if not p.Parent then
                row:Destroy()
                rows[p] = nil
            end
        end
    end
    refresh()
    track(Players.PlayerAdded:Connect(refresh))
    track(Players.PlayerRemoving:Connect(function(p)
        if rows[p] then
            rows[p]:Destroy()
            rows[p] = nil
        end
        Fling.targets[p] = nil
    end))

    function FlingUI.toggle()
        if api.panel.Visible then
            api.hide()
        else
            allSwitch.set(Fling.all, true)
            specSwitch.set(Fling.spectate, true)
            refresh()
            api.show()
        end
    end
end

-- UAFLING panel: target-self / click-fling / show-parts / view-target toggles,
-- plus a clickable player list for direct targeting
local UAFlingUI = {}
do
    local api = makePanel("HydrogenUAFPanel", "UAFLING", 260, 420)

    local selfSwitch = makeSwitch(api.content, 6, "Target Self", UAF.selfTarget, function(on)
        if on then
            UAF.selfTarget = true
            UAF.target = nil
            uafStart()
        elseif UAF.selfTarget then
            uafStop()
        end
    end)
    makeSwitch(api.content, 6 + SWITCH_ROW_H, "Click Fling", UAF.clickFling or false, function(on) UAF.clickFling = on end)
    makeSwitch(api.content, 6 + SWITCH_ROW_H * 2, "Show Parts", UAF.showParts, function(on)
        UAF.showParts = on
        if on then
            for _, v in ipairs(Net.parts) do
                if v and v.Parent and not UAF.highlights[v] then
                    local hl = Instance.new("Highlight")
                    hl.FillColor = Theme.Ok
                    hl.OutlineColor = Theme.Text
                    hl.FillTransparency = 0.5
                    hl.Parent = v
                    UAF.highlights[v] = hl
                end
            end
        else
            for _, hl in pairs(UAF.highlights) do if hl then hl:Destroy() end end
            UAF.highlights = {}
        end
    end)
    makeSwitch(api.content, 6 + SWITCH_ROW_H * 3, "View Target", UAF.viewTarget or false, function(on) UAF.viewTarget = on end)

    local list = new("ScrollingFrame", {
        Name = "List", Position = UDim2.new(0, 10, 0, 16 + SWITCH_ROW_H * 4), Size = UDim2.new(1, -20, 1, -24 - SWITCH_ROW_H * 4),
        BackgroundTransparency = 1, CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Accent, ScrollBarImageTransparency = 0.5, Parent = api.content,
    }, { new("UIListLayout", { SortOrder = Enum.SortOrder.Name, Padding = UDim.new(0, 6) }) })

    local rows = {}

    local function rowFor(p)
        if rows[p] then return rows[p] end
        local row = new("TextButton", {
            Name = p.Name, Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = Theme.Field,
            BackgroundTransparency = 0.35, Text = "", Parent = list,
        }, {
            corner(UDim.new(0, 8)),
            new("ImageLabel", { Name = "Thumb", Position = UDim2.new(0, 6, 0.5, -15), Size = UDim2.fromOffset(30, 30), BackgroundTransparency = 1 }, { corner(UDim.new(1, 0)) }),
            new("TextLabel", { Name = "Nm", Position = UDim2.new(0, 44, 0, 4), Size = UDim2.new(1, -54, 0, 16), Text = p.DisplayName, Font = Enum.Font.GothamBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }),
            new("TextLabel", { Name = "Un", Position = UDim2.new(0, 44, 0, 20), Size = UDim2.new(1, -54, 0, 14), Text = "@" .. p.Name, TextSize = 9, TextColor3 = Theme.Sub, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }),
        })
        task.spawn(function()
            local ok, img = pcall(function() return Players:GetUserThumbnailAsync(p.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48) end)
            if ok and row.Parent then row.Thumb.Image = img end
        end)
        row.MouseButton1Click:Connect(function()
            UAF.selfTarget = false
            UAF.target = p
            uafStart()
            selfSwitch.set(false, true)
            notify("UAFling target: " .. p.DisplayName, "success", 1.6)
        end)
        rows[p] = row
        return row
    end

    local function refresh()
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then rowFor(p) end
        end
        for p, row in pairs(rows) do
            if not p.Parent then
                row:Destroy()
                rows[p] = nil
            end
        end
    end
    refresh()
    track(Players.PlayerAdded:Connect(refresh))
    track(Players.PlayerRemoving:Connect(function(p)
        if rows[p] then
            rows[p]:Destroy()
            rows[p] = nil
        end
    end))

    function UAFlingUI.toggle()
        if api.panel.Visible then
            api.hide()
        else
            refresh()
            api.show()
        end
    end
end

-- POSITIONS panel (possaver): list of saved positions with TP/DEL, plus a
-- name box and SAVE button
local PossaverUI = {}
do
    local api = makePanel("HydrogenPossaverPanel", "POSITIONS", 260, 340)
    local list = new("ScrollingFrame", {
        Name = "List", Position = UDim2.new(0, 10, 0, 6), Size = UDim2.new(1, -20, 1, -58),
        BackgroundTransparency = 1, CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Accent, ScrollBarImageTransparency = 0.5, Parent = api.content,
    }, { new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }) })

    local nameBox = new("TextBox", {
        Name = "NameBox", Position = UDim2.new(0, 10, 1, -46), Size = UDim2.new(1, -78, 0, 30),
        BackgroundColor3 = Theme.Field, BackgroundTransparency = 0.3, PlaceholderText = "Position name...",
        PlaceholderColor3 = Theme.Sub, Text = "", Font = Enum.Font.Gotham, TextSize = 11,
        ClearTextOnFocus = false, Parent = api.content,
    }, { corner(UDim.new(0, 8)) })
    local saveBtn = new("TextButton", {
        Name = "Save", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 1, -46), Size = UDim2.fromOffset(60, 30),
        BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.2, Text = "SAVE", TextSize = 11,
        Font = Enum.Font.GothamBold, Parent = api.content,
    }, { corner(UDim.new(0, 8)) })

    local function refresh()
        for _, c in ipairs(list:GetChildren()) do
            if c:IsA("Frame") or c:IsA("TextLabel") then c:Destroy() end
        end
        if not possAvailable() then
            new("TextLabel", {
                Name = "Warn", Size = UDim2.new(1, 0, 0, 40), Text = "No file functions on this executor",
                TextColor3 = Theme.Warn, TextSize = 10, TextWrapped = true, Parent = list,
            })
            return
        end
        local data = possLoad()
        for _, v in ipairs(data) do
            local row = new("Frame", {
                Name = v.name, Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = Theme.Field,
                BackgroundTransparency = 0.35, Parent = list,
            }, {
                corner(UDim.new(0, 8)),
                new("TextLabel", { Name = "Label", Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -100, 1, 0), Text = v.name, Font = Enum.Font.GothamBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }),
            })
            local tpBtn = new("TextButton", {
                Name = "TP", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -46, 0.5, 0), Size = UDim2.fromOffset(38, 22),
                BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.3, Text = "TP", TextSize = 10, Parent = row,
            }, { corner(UDim.new(0, 6)) })
            local delBtn = new("TextButton", {
                Name = "Del", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.fromOffset(38, 22),
                BackgroundColor3 = Theme.Err, BackgroundTransparency = 0.5, Text = "DEL", TextSize = 10, Parent = row,
            }, { corner(UDim.new(0, 6)) })
            tpBtn.MouseButton1Click:Connect(function()
                local r = getRoot()
                if r then r.CFrame = CFrame.new(v.x, v.y, v.z) end
                notify("Loaded '" .. v.name .. "'", "success", 1.6)
            end)
            delBtn.MouseButton1Click:Connect(function()
                local d = possLoad()
                for i = #d, 1, -1 do
                    if d[i].name == v.name then table.remove(d, i) end
                end
                possSave(d)
                refresh()
            end)
        end
    end

    saveBtn.MouseButton1Click:Connect(function()
        if not possAvailable() then
            notify("executor has no file functions", "error")
            return
        end
        local name = trim(nameBox.Text)
        if name == "" then
            notify("Type a name first", "warn")
            return
        end
        local r = getRoot()
        if not r then
            notify("no character", "error")
            return
        end
        local data = possLoad()
        for i = #data, 1, -1 do
            if data[i].name == name then table.remove(data, i) end
        end
        table.insert(data, { name = name, x = r.Position.X, y = r.Position.Y, z = r.Position.Z })
        possSave(data)
        nameBox.Text = ""
        notify("Saved '" .. name .. "'", "success")
        refresh()
    end)

    function PossaverUI.toggle()
        if api.panel.Visible then
            api.hide()
        else
            refresh()
            api.show()
        end
    end
end

-- bhop
local Bhop = { conn = nil, mult = 1.2 }
function Bhop.enable(mult)
    Bhop.mult = mult or Bhop.mult
    if Bhop.conn then return end
    Bhop.conn = RunService.Heartbeat:Connect(function(dt)
        if Fly.running then return end
        local h, r = getHum(), getRoot()
        if not (h and r) or h.Health <= 0 then return end
        local moving = h.MoveDirection.Magnitude > 0 and not UserInputService:GetFocusedTextBox()
        if not moving then return end
        if h.FloorMaterial ~= Enum.Material.Air then
            h:ChangeState(Enum.HumanoidStateType.Jumping)
        else
            local target = h.MoveDirection * (h.WalkSpeed * Bhop.mult)
            local v = r.AssemblyLinearVelocity
            local k = math.clamp(dt * 6, 0, 1)
            r.AssemblyLinearVelocity = Vector3.new(v.X + (target.X - v.X) * k, v.Y, v.Z + (target.Z - v.Z) * k)
        end
    end)
end
function Bhop.disable()
    if Bhop.conn then
        Bhop.conn:Disconnect()
        Bhop.conn = nil
    end
end
onCleanup(Bhop.disable)

-- infinite jump
local InfJump = { conn = nil }
function InfJump.enable()
    if InfJump.conn then return end
    InfJump.conn = UserInputService.JumpRequest:Connect(function()
        local h = getHum()
        if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
    end)
end
function InfJump.disable()
    if InfJump.conn then
        InfJump.conn:Disconnect()
        InfJump.conn = nil
    end
end
onCleanup(InfJump.disable)

-- spin
local function stopSpin()
    local r = getRoot()
    if r then
        local s = r:FindFirstChild("HydrogenSpin")
        if s then s:Destroy() end
    end
end
onCleanup(stopSpin)

-- view / spectate
local View = { target = nil, conn = nil }
function View.stop()
    if View.conn then
        View.conn:Disconnect()
        View.conn = nil
    end
    View.target = nil
    local cam, hum = Workspace.CurrentCamera, getHum()
    if cam and hum then cam.CameraSubject = hum end
end
onCleanup(View.stop)

-- fullbright
local Bright = { conn = nil, saved = nil }
function Bright.enable()
    if Bright.conn then return end
    Bright.saved = {
        Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
        GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient,
    }
    Bright.conn = RunService.Heartbeat:Connect(function()
        if Lighting.Brightness ~= 2 then Lighting.Brightness = 2 end
        if Lighting.ClockTime ~= 14 then Lighting.ClockTime = 14 end
        if Lighting.FogEnd ~= 1e5 then Lighting.FogEnd = 1e5 end
        if Lighting.GlobalShadows then Lighting.GlobalShadows = false end
        Lighting.Ambient = Color3.fromRGB(178, 178, 178)
        Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
    end)
end
function Bright.disable()
    if Bright.conn then
        Bright.conn:Disconnect()
        Bright.conn = nil
    end
    if Bright.saved then
        for k, v in pairs(Bright.saved) do pcall(function() Lighting[k] = v end) end
        Bright.saved = nil
    end
end
onCleanup(Bright.disable)

-- anti afk
local Afk = { conn = nil }
onCleanup(function()
    if Afk.conn then Afk.conn:Disconnect() Afk.conn = nil end
end)

-- tween teleport
local Tp = { tween = nil }

------------------------------------------------------------------------------
-- command registry
------------------------------------------------------------------------------
local CommandList, Lookup = {}, {}

local function addCommand(def)
    def.keys = { def.name }
    for _, a in ipairs(def.aliases or {}) do def.keys[#def.keys + 1] = a end
    for _, k in ipairs(def.keys) do Lookup[k:lower()] = def end
    CommandList[#CommandList + 1] = def
end

local function usageOf(def)
    return def.name .. (def.args and (" " .. def.args) or "")
end

local function execute(text)
    text = trim(text or "")
    text = text:gsub("^;", "")
    text = trim(text)
    if text == "" then return false end
    local parts = {}
    for w in text:gmatch("%S+") do parts[#parts + 1] = w end
    local name = table.remove(parts, 1)
    local def = Lookup[name:lower()]
    if not def then
        notify("Unknown command: " .. name, "error")
        return false
    end
    local ok, err = pcall(def.run, parts, text)
    if not ok then
        local msg = tostring(err)
        msg = msg:match("^[^:]+:%d+: (.*)$") or msg
        notify(def.name .. ": " .. msg, "error", 3.2)
        return false
    end
    return true
end

local function needNumber(args, idx, usage)
    local n = tonumber(args[idx])
    if not n then error("usage: " .. usage, 0) end
    return n
end

local function needHum()
    local h = getHum()
    if not h then error("no character", 0) end
    return h
end

local function needRoot()
    local r = getRoot()
    if not r then error("no character", 0) end
    return r
end

-- accepts "<player>" or "<x> <y> <z>"; returns CFrame and the index after the target
local function resolveDestination(args)
    local x, y, z = tonumber(args[1]), tonumber(args[2]), tonumber(args[3])
    if x and y and z then
        return CFrame.new(x, y, z), 4
    end
    if not args[1] then error("needs a player name or x y z", 0) end
    local plr = findPlayer(args[1])
    if not plr then error("player not found", 0) end
    local r = rootOf(plr.Character)
    if not r then error(plr.Name .. " has no character", 0) end
    return r.CFrame * CFrame.new(0, 0, 3), 2
end

------------------------------------------------------------------------------
-- commands: flight
------------------------------------------------------------------------------
addCommand({
    name = "fly", args = "[speed]", rec = true,
    desc = "Fly with body movers. Adds a circle button to switch flight on/off",
    run = function(a) Fly.begin("fly", tonumber(a[1])) end,
})
addCommand({
    name = "unfly", aliases = { "uncfly", "uncframefly", "unbypassfly", "unbfly", "untweenfly", "untweennoclip" },
    desc = "Stop flying and remove the fly button",
    run = function()
        Fly.remove()
        notify("Fly removed", "info")
    end,
})
addCommand({
    name = "cframefly", aliases = { "cfly" }, args = "[speed]", rec = true,
    desc = "OP Admin style CFrame flight (speed 1 = 1 stud/frame)",
    run = function(a) Fly.begin("cframefly", tonumber(a[1])) end,
})
addCommand({
    name = "bypassfly", aliases = { "bfly" }, args = "[speed]",
    desc = "Fly using raw velocity only: no instances, no CFrame writes",
    run = function(a) Fly.begin("bypassfly", tonumber(a[1])) end,
})
addCommand({
    name = "tweenfly", aliases = { "tfly" }, args = "[speed]",
    desc = "Fly by gliding your root with TweenService",
    run = function(a) Fly.begin("tweenfly", tonumber(a[1])) end,
})
addCommand({
    name = "tweennoclip", aliases = { "tnoclip", "tweennc" }, args = "[speed]",
    desc = "Tween flight with collisions off (glide through walls)",
    run = function(a) Fly.begin("tweennoclip", tonumber(a[1])) end,
})
addCommand({
    name = "flyspeed", aliases = { "fs" }, args = "<speed>",
    desc = "Change the speed of the current fly mode",
    run = function(a)
        local n = needNumber(a, 1, "flyspeed <speed>")
        if Fly.mode == "cframefly" then
            Fly.cfSpeed = math.clamp(n, 0.05, 20)
            notify("cframefly speed " .. tostring(Fly.cfSpeed), "success")
        else
            Fly.speed = math.clamp(n, 1, 1000)
            notify("Fly speed " .. tostring(Fly.speed), "success")
        end
    end,
})

------------------------------------------------------------------------------
-- commands: speed (bypassspeed / cframespeed)
------------------------------------------------------------------------------
addCommand({
    name = "bypassspeed", aliases = { "bspeed", "bws" }, args = "[speed]", rec = true,
    desc = "Move via raw velocity, WalkSpeed untouched (default 50)",
    run = function(a)
        needHum()
        SpeedMod.bypass = math.clamp(tonumber(a[1]) or 50, 1, 1000)
        notify("Bypass speed " .. tostring(SpeedMod.bypass), "success")
    end,
})
addCommand({
    name = "unbypassspeed", aliases = { "unbspeed", "unbws" },
    desc = "Stop bypass speed",
    run = function()
        SpeedMod.bypass = nil
        notify("Bypass speed off", "info")
    end,
})
addCommand({
    name = "cframespeed", aliases = { "cspeed", "cfspeed" }, args = "[multiplier]", rec = true,
    desc = "CFrame boost on top of WalkSpeed (2 = double, default 2)",
    run = function(a)
        needHum()
        SpeedMod.cframe = math.clamp(tonumber(a[1]) or 2, 1, 20)
        notify("CFrame speed x" .. tostring(SpeedMod.cframe), "success")
    end,
})
addCommand({
    name = "uncframespeed", aliases = { "uncspeed", "uncfspeed" },
    desc = "Stop CFrame speed",
    run = function()
        SpeedMod.cframe = nil
        notify("CFrame speed off", "info")
    end,
})
addCommand({
    name = "tpwalk", aliases = { "tpw" }, args = "[studs per frame]", rec = true,
    desc = "Teleport-walk: fixed studs per frame while moving (default 1)",
    run = function(a)
        needHum()
        SpeedMod.tp = math.clamp(tonumber(a[1]) or 1, 0.05, 20)
        notify("TPWalk " .. tostring(SpeedMod.tp), "success")
    end,
})
addCommand({
    name = "untpwalk", aliases = { "untpw" },
    desc = "Stop tpwalk",
    run = function()
        SpeedMod.tp = nil
        notify("TPWalk off", "info")
    end,
})

addCommand({
    name = "flingmenu", aliases = { "flingui" }, rec = true,
    desc = "Open the Fling panel",
    run = function() FlingUI.toggle() end,
})
addCommand({
    name = "uaflingmenu", aliases = { "uafui" }, rec = true,
    desc = "Open the UAFling panel",
    run = function() UAFlingUI.toggle() end,
})
addCommand({
    name = "posmenu", aliases = { "posui", "possaver" }, rec = true,
    desc = "Open the saved positions panel",
    run = function() PossaverUI.toggle() end,
})

------------------------------------------------------------------------------
-- commands: character stats
------------------------------------------------------------------------------
addCommand({
    name = "walkspeed", aliases = { "ws", "speed" }, args = "<speed>", rec = true,
    desc = "Set WalkSpeed",
    run = function(a)
        local n = needNumber(a, 1, "walkspeed <speed>")
        needHum().WalkSpeed = n
        if Loops.ws then Loops.ws = n end
        notify("WalkSpeed " .. tostring(n), "success")
    end,
})
addCommand({
    name = "loopwalkspeed", aliases = { "lws", "loopws" }, args = "<speed>",
    desc = "Keep WalkSpeed locked, even after respawn",
    run = function(a)
        Loops.ws = needNumber(a, 1, "loopwalkspeed <speed>")
        notify("Loop WalkSpeed " .. tostring(Loops.ws), "success")
    end,
})
addCommand({
    name = "unloopwalkspeed", aliases = { "unlws", "unloopws" },
    desc = "Stop locking WalkSpeed",
    run = function()
        Loops.ws = nil
        notify("Loop WalkSpeed off", "info")
    end,
})
addCommand({
    name = "jumppower", aliases = { "jp", "jpower" }, args = "<power>", rec = true,
    desc = "Set JumpPower",
    run = function(a)
        local n = needNumber(a, 1, "jumppower <power>")
        local h = needHum()
        h.UseJumpPower = true
        h.JumpPower = n
        if Loops.jp then Loops.jp = n end
        notify("JumpPower " .. tostring(n), "success")
    end,
})
addCommand({
    name = "loopjumppower", aliases = { "ljp", "loopjp" }, args = "<power>",
    desc = "Keep JumpPower locked, even after respawn",
    run = function(a)
        Loops.jp = needNumber(a, 1, "loopjumppower <power>")
        notify("Loop JumpPower " .. tostring(Loops.jp), "success")
    end,
})
addCommand({
    name = "unloopjumppower", aliases = { "unljp", "unloopjp" },
    desc = "Stop locking JumpPower",
    run = function()
        Loops.jp = nil
        notify("Loop JumpPower off", "info")
    end,
})
addCommand({
    name = "resetstats", aliases = { "resetspeed" },
    desc = "Stop speed/jump loops and restore WalkSpeed and JumpPower",
    run = function()
        Loops.ws, Loops.jp = nil, nil
        SpeedMod.bypass, SpeedMod.cframe, SpeedMod.tp = nil, nil, nil
        local h = needHum()
        h.WalkSpeed = DEFAULT_WS
        h.UseJumpPower = true
        h.JumpPower = DEFAULT_JP
        notify("Stats reset", "success")
    end,
})
addCommand({
    name = "hipheight", aliases = { "hh" }, args = "<height>",
    desc = "Set HipHeight",
    run = function(a)
        local n = needNumber(a, 1, "hipheight <height>")
        needHum().HipHeight = n
        notify("HipHeight " .. tostring(n), "success")
    end,
})
addCommand({
    name = "gravity", aliases = { "grav" }, args = "[value]",
    desc = "Set workspace gravity (default 196.2)",
    run = function(a)
        local n = tonumber(a[1]) or 196.2
        Workspace.Gravity = n
        notify("Gravity " .. tostring(n), "success")
    end,
})
addCommand({
    name = "fov", args = "[degrees]",
    desc = "Set camera field of view (default 70)",
    run = function(a)
        local n = math.clamp(tonumber(a[1]) or 70, 1, 120)
        Workspace.CurrentCamera.FieldOfView = n
        notify("FOV " .. tostring(n), "success")
    end,
})

------------------------------------------------------------------------------
-- commands: movement
------------------------------------------------------------------------------
addCommand({
    name = "noclip", aliases = { "nc" }, rec = true,
    desc = "Walk through walls",
    run = function()
        Noclip.enable()
        notify("Noclip on", "success")
    end,
})
addCommand({
    name = "clip", aliases = { "unnoclip", "unclip" },
    desc = "Turn collisions back on",
    run = function()
        Noclip.disable()
        notify("Noclip off", "info")
    end,
})
addCommand({
    name = "bhop", aliases = { "bunnyhop" }, args = "[multiplier]", rec = true,
    desc = "Auto-jump while moving with extra air speed (default 1.2)",
    run = function(a)
        Bhop.enable(math.clamp(tonumber(a[1]) or Bhop.mult, 1, 4))
        notify("Bhop on  |  x" .. tostring(Bhop.mult), "success")
    end,
})
addCommand({
    name = "unbhop", aliases = { "unbunnyhop" },
    desc = "Stop bunny hopping",
    run = function()
        Bhop.disable()
        notify("Bhop off", "info")
    end,
})
addCommand({
    name = "infjump", aliases = { "infinitejump", "ijump" },
    desc = "Jump again in mid-air",
    run = function()
        InfJump.enable()
        notify("Infinite jump on", "success")
    end,
})
addCommand({
    name = "uninfjump", aliases = { "unijump" },
    desc = "Turn infinite jump off",
    run = function()
        InfJump.disable()
        notify("Infinite jump off", "info")
    end,
})
addCommand({
    name = "spin", args = "[speed]",
    desc = "Spin your character (default 20)",
    run = function(a)
        local r = needRoot()
        stopSpin()
        local s = new("BodyAngularVelocity", {
            Name = "HydrogenSpin",
            MaxTorque = Vector3.new(0, 1e9, 0),
            AngularVelocity = Vector3.new(0, tonumber(a[1]) or 20, 0),
        })
        s.Parent = r
        notify("Spinning", "success")
    end,
})
addCommand({
    name = "unspin",
    desc = "Stop spinning",
    run = function()
        stopSpin()
        notify("Spin off", "info")
    end,
})
addCommand({
    name = "sit",
    desc = "Sit down",
    run = function() needHum().Sit = true end,
})
addCommand({
    name = "jump",
    desc = "Jump once",
    run = function()
        local h = needHum()
        h.Jump = true
        h:ChangeState(Enum.HumanoidStateType.Jumping)
    end,
})

------------------------------------------------------------------------------
-- commands: teleport
------------------------------------------------------------------------------
addCommand({
    name = "goto", aliases = { "to", "tp" }, args = "<player | x y z>", arg = "player", rec = true,
    desc = "Teleport to a player or to coordinates",
    run = function(a)
        local dest = resolveDestination(a)
        needRoot().CFrame = dest
        notify("Teleported", "success", 1.6)
    end,
})
addCommand({
    name = "tweentp", aliases = { "ttp" }, args = "<player | x y z> [seconds]", arg = "player", rec = true,
    desc = "Glide to a player or coordinates with a tween",
    run = function(a)
        local dest, nextIdx = resolveDestination(a)
        local root = needRoot()
        local dist = (dest.Position - root.Position).Magnitude
        local secs = math.clamp(tonumber(a[nextIdx]) or (dist / 150), 0.3, 30)
        if Tp.tween then
            Tp.tween:Cancel()
        else
            Tp.was = root.Anchored
        end
        root.Anchored = true
        local tw = tween(root, secs, { CFrame = dest }, EZ.Sine, ED.InOut)
        Tp.tween = tw
        notify(string.format("Tweening  |  %.1fs", secs), "info", 1.6)
        task.spawn(function()
            tw.Completed:Wait()
            if Tp.tween == tw then
                Tp.tween = nil
                root.Anchored = Tp.was or false
                notify("Arrived", "success", 1.4)
            end
        end)
    end,
})
onCleanup(function()
    if Tp.tween then
        Tp.tween:Cancel()
        Tp.tween = nil
        local r = getRoot()
        if r then r.Anchored = Tp.was or false end
    end
end)

addCommand({
    name = "view", aliases = { "spectate" }, args = "<player>", arg = "player",
    desc = "Spectate a player",
    run = function(a)
        local plr = findPlayer(a[1])
        if not plr then error("player not found", 0) end
        local hum = plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
        if not hum then error(plr.Name .. " has no character", 0) end
        View.stop()
        View.target = plr
        Workspace.CurrentCamera.CameraSubject = hum
        View.conn = plr.CharacterAdded:Connect(function(ch)
            local h = ch:WaitForChild("Humanoid", 5)
            if h and View.target == plr then Workspace.CurrentCamera.CameraSubject = h end
        end)
        notify("Viewing " .. plr.DisplayName, "success")
    end,
})
addCommand({
    name = "unview", aliases = { "unspectate" },
    desc = "Return the camera to yourself",
    run = function()
        View.stop()
        notify("View reset", "info")
    end,
})
addCommand({
    name = "copypos", aliases = { "cpos" },
    desc = "Copy your position to the clipboard",
    run = function()
        local p = needRoot().Position
        local s = string.format("%.2f, %.2f, %.2f", p.X, p.Y, p.Z)
        if setclipboard then
            setclipboard(s)
            notify("Copied " .. s, "success")
        else
            notify(s, "info", 4)
        end
    end,
})

------------------------------------------------------------------------------
-- commands: tools, character, server
------------------------------------------------------------------------------
addCommand({
    name = "equiptools", aliases = { "equip", "gettools" }, rec = true,
    desc = "Equip every tool in your backpack at once",
    run = function()
        local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
        local c = getChar()
        if not (bp and c) then error("no backpack or character", 0) end
        local n = 0
        for _, t in ipairs(bp:GetChildren()) do
            if t:IsA("Tool") then
                t.Parent = c
                n = n + 1
            end
        end
        notify("Equipped " .. tostring(n) .. " tool(s)", n > 0 and "success" or "warn")
    end,
})
addCommand({
    name = "unequiptools", aliases = { "unequip" },
    desc = "Move equipped tools back to the backpack",
    run = function()
        local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
        local c = getChar()
        if not (bp and c) then error("no backpack or character", 0) end
        local n = 0
        for _, t in ipairs(c:GetChildren()) do
            if t:IsA("Tool") then
                t.Parent = bp
                n = n + 1
            end
        end
        notify("Unequipped " .. tostring(n) .. " tool(s)", "info")
    end,
})
addCommand({
    name = "respawn", aliases = { "re" },
    desc = "Reset your character",
    run = function() needHum().Health = 0 end,
})
addCommand({
    name = "refresh", aliases = { "ref" },
    desc = "Respawn and return to the same spot",
    run = function()
        local root = needRoot()
        local cf = root.CFrame
        local hum = needHum()
        task.spawn(function()
            hum.Health = 0
            local char = LocalPlayer.CharacterAdded:Wait()
            local r = char:WaitForChild("HumanoidRootPart", 10)
            if r then
                task.wait(0.35)
                r.CFrame = cf
                notify("Refreshed", "success", 1.6)
            end
        end)
    end,
})
addCommand({
    name = "rejoin", aliases = { "rj" }, rec = true,
    desc = "Rejoin this server",
    run = function()
        notify("Rejoining...", "info", 4)
        if #Players:GetPlayers() <= 1 then
            TeleportService:Teleport(game.PlaceId, LocalPlayer)
        else
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
        end
    end,
})
addCommand({
    name = "serverhop", aliases = { "shop", "hop" },
    desc = "Join a different public server of this game",
    run = function()
        notify("Looking for a server...", "info", 3)
        task.spawn(function()
            local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100", game.PlaceId)
            local ok, body = pcall(function() return game:HttpGet(url) end)
            if not ok then
                notify("Server list request failed", "error", 3.2)
                return
            end
            local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
            if not (ok2 and data and data.data) then
                notify("Could not read the server list", "error", 3.2)
                return
            end
            local pool = {}
            for _, s in ipairs(data.data) do
                if s.id ~= game.JobId and s.playing and s.maxPlayers and s.playing < s.maxPlayers then
                    pool[#pool + 1] = s.id
                end
            end
            if #pool == 0 then
                notify("No other open servers found", "warn", 3.2)
                return
            end
            notify("Hopping...", "success", 4)
            TeleportService:TeleportToPlaceInstance(game.PlaceId, pool[math.random(1, #pool)], LocalPlayer)
        end)
    end,
})

------------------------------------------------------------------------------
-- commands: freeze
------------------------------------------------------------------------------
local Misc = { frozen = false }
onCleanup(function()
    if Misc.frozen then
        local r = getRoot()
        if r then r.Anchored = false end
        Misc.frozen = false
    end
end)

addCommand({
    name = "freeze", aliases = { "anchor" },
    desc = "Anchor your character in place",
    run = function()
        needRoot().Anchored = true
        Misc.frozen = true
        notify("Frozen", "success")
    end,
})
addCommand({
    name = "unfreeze", aliases = { "unanchor", "thaw" },
    desc = "Release your character",
    run = function()
        needRoot().Anchored = false
        Misc.frozen = false
        notify("Unfrozen", "info")
    end,
})

------------------------------------------------------------------------------
-- commands: utility
------------------------------------------------------------------------------
addCommand({
    name = "fullbright", aliases = { "fb" },
    desc = "Remove darkness and fog",
    run = function()
        Bright.enable()
        notify("Fullbright on", "success")
    end,
})
addCommand({
    name = "unfullbright", aliases = { "unfb" },
    desc = "Restore the original lighting",
    run = function()
        Bright.disable()
        notify("Fullbright off", "info")
    end,
})
addCommand({
    name = "antiafk", aliases = { "noafk" },
    desc = "Stop the idle kick",
    run = function()
        if not VirtualUser then error("VirtualUser is unavailable", 0) end
        if Afk.conn then
            notify("Anti-AFK already on", "info")
            return
        end
        Afk.conn = LocalPlayer.Idled:Connect(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new(0, 0))
        end)
        notify("Anti-AFK on", "success")
    end,
})
addCommand({
    name = "fixcam", aliases = { "fixcamera" },
    desc = "Reset the camera to your character",
    run = function()
        local cam = Workspace.CurrentCamera
        View.stop()
        cam.CameraType = Enum.CameraType.Custom
        cam.CameraSubject = needHum()
        notify("Camera fixed", "success")
    end,
})
addCommand({
    name = "cmds", aliases = { "commands", "help" },
    desc = "Show every command",
    run = function() Panel.showEverything() end,
})
addCommand({
    name = "close", aliases = { "hide" },
    desc = "Close this window",
    run = function() Panel.hide() end,
})
addCommand({
    name = "exit", aliases = { "destroy" },
    desc = "Unload Hydrogen Admin",
    run = function() genv.HydrogenAdmin.Destroy() end,
})

table.sort(CommandList, function(a, b) return a.name < b.name end)

local RECOMMENDED = { "fly", "noclip", "walkspeed", "flingmenu", "uaflingmenu", "posmenu", "goto", "tweentp", "bhop", "rejoin" }

------------------------------------------------------------------------------
-- command bar (top of screen) with live suggestion dropdown
------------------------------------------------------------------------------
local BAR_H, ROW_H, HEAD_H, MAX_ROWS = 42, 34, 22, 7
local WHITE = Color3.new(1, 1, 1)

local bar = new("CanvasGroup", {
    Name = "CommandBar",
    Visible = false,
    AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0.5, 0, 0, 12 * UI_SCALE),
    Size = UDim2.fromOffset(440, BAR_H + 8 + MAX_ROWS * ROW_H + HEAD_H + 24),
    GroupTransparency = 1,
    Parent = Gui,
}, {
    new("UIScale", { Name = "Scale", Scale = 0.95 * UI_SCALE }),
})
local pScale = bar.Scale

local field = new("Frame", {
    Name = "Field", Size = UDim2.new(1, 0, 0, BAR_H),
    BackgroundColor3 = WHITE, BackgroundTransparency = Theme.BgAlpha, Parent = bar,
}, {
    corner(UDim.new(0, 12)),
    new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Theme.BgTop, Theme.BgBottom) }),
})
local fieldStroke = stroke(Theme.Stroke, 0.6, 1)
fieldStroke.Parent = field

new("ImageLabel", {
    Name = "Logo", Position = UDim2.new(0, 12, 0.5, -11), Size = UDim2.fromOffset(22, 22), Image = LOGO,
    ScaleType = Enum.ScaleType.Crop, Parent = field,
}, { corner(UDim.new(1, 0)) })

local box = new("TextBox", {
    Name = "Box", Position = UDim2.new(0, 44, 0, 0), Size = UDim2.new(1, -108, 1, 0), Text = "",
    PlaceholderText = "Type a command...", PlaceholderColor3 = Theme.Sub, ClearTextOnFocus = false,
    Font = Enum.Font.Gotham, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, Parent = field,
})

local runBtn = new("TextButton", {
    Name = "Run", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(46, 26),
    Text = "Run", TextSize = 12, BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.8, Parent = field,
}, { corner(UDim.new(1, 0)) })
runBtn.MouseEnter:Connect(function() tween(runBtn, 0.15, { BackgroundTransparency = 0.55 }) end)
runBtn.MouseLeave:Connect(function() tween(runBtn, 0.2, { BackgroundTransparency = 0.8 }) end)

local drop = new("Frame", {
    Name = "Drop", Visible = false, Position = UDim2.new(0, 0, 0, BAR_H + 8), Size = UDim2.new(1, 0, 0, 0),
    BackgroundColor3 = WHITE, BackgroundTransparency = Theme.BgAlpha, ClipsDescendants = true, Parent = bar,
}, {
    corner(UDim.new(0, 12)),
    stroke(Theme.Stroke, 0.6, 1),
    new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Theme.BgTop, Theme.BgBottom) }),
})

local list = new("ScrollingFrame", {
    Name = "List", Position = UDim2.new(0, 4, 0, 4), Size = UDim2.new(1, -8, 1, -8),
    CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
    ScrollBarImageColor3 = Theme.Accent, ScrollBarImageTransparency = 0.5, ScrollingDirection = Enum.ScrollingDirection.Y,
    ElasticBehavior = Enum.ElasticBehavior.Never, Parent = drop,
}, {
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }),
    new("UIPadding", { PaddingRight = UDim.new(0, 4) }),
})

local function layoutBar()
    local vp = Gui.AbsoluteSize
    local w = math.clamp(vp.X / UI_SCALE - 24, 260, 440)
    bar.Size = UDim2.fromOffset(w, BAR_H + 8 + MAX_ROWS * ROW_H + HEAD_H + 24)
end
layoutBar()
track(Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutBar))

------------------------------------------------------------------------------
-- suggestions
------------------------------------------------------------------------------
local BASE_TEXT = Color3.fromRGB(190, 193, 205)

local function score(q, s)
    if s == q then return 100 end
    if s:sub(1, #q) == q then return 85 - math.min(#s - #q, 30) * 0.5 end
    if s:find(q, 1, true) then return 55 end
    local i = 1
    for c in q:gmatch(".") do
        local f = s:find(c, i, true)
        if not f then return 0 end
        i = f + 1
    end
    return 20
end

-- bolds the letters of `name` that matched the query
local function highlight(name, q)
    if q == "" then return esc(name) end
    local lname = name:lower()
    local mark = {}
    local s, e = lname:find(q, 1, true)
    if s then
        for i = s, e do mark[i] = true end
    else
        local pos = 1
        for ch in q:gmatch(".") do
            local f = lname:find(ch, pos, true)
            if not f then return esc(name) end
            mark[f] = true
            pos = f + 1
        end
    end
    local buf, open = {}, false
    for i = 1, #name do
        if mark[i] and not open then
            buf[#buf + 1] = '<font color="#FFFFFF"><b>'
            open = true
        elseif not mark[i] and open then
            buf[#buf + 1] = "</b></font>"
            open = false
        end
        buf[#buf + 1] = esc(name:sub(i, i))
    end
    if open then buf[#buf + 1] = "</b></font>" end
    return table.concat(buf)
end

local function cmdItem(c, q, key)
    local dim = hex(Theme.Sub)
    local title
    if key and key ~= c.name then
        title = esc(c.name) .. '  <font color="' .. dim .. '">(' .. highlight(key, q) .. ")</font>"
    else
        title = highlight(c.name, q or "")
    end
    if c.args then title = title .. '  <font color="' .. dim .. '">' .. esc(c.args) .. "</font>" end
    local it = { kind = "cmd", cmd = c, title = title, desc = c.desc, complete = c.name .. (c.args and " " or "") }
    it.onClick = function()
        if c.args then Panel.fill(it.complete) else Panel.run(c.name) end
    end
    return it
end

local function buildItems(text)
    local items = {}
    local t = text:gsub("^%s+", "")
    t = t:gsub("^;", "")
    local first, rest = t:match("^(%S+)%s+(.*)$")

    if first then
        local def = Lookup[first:lower()]
        if def then
            if def.arg == "player" and not rest:find("%s") then
                local q = rest:lower()
                local plist = Players:GetPlayers()
                table.sort(plist, function(a, b) return a.Name:lower() < b.Name:lower() end)
                local count = 0
                for _, p in ipairs(plist) do
                    if q == "" or p.Name:lower():find(q, 1, true) or p.DisplayName:lower():find(q, 1, true) then
                        count = count + 1
                        if count <= 20 then
                            local full = def.name .. " " .. p.Name
                            items[#items + 1] = {
                                kind = "player", title = "<b>" .. esc(p.DisplayName) .. "</b>", desc = "@" .. p.Name,
                                complete = full, onClick = function() Panel.run(full) end,
                            }
                        end
                    end
                end
                if count == 0 then items = { { kind = "header", text = "NO PLAYER MATCHES" } } end
                return items
            end
            local it = cmdItem(def, "", nil)
            it.onClick = function() Panel.submit() end
            items[1] = it
            return items
        end
    end

    local q = (first or t):lower()
    if q == "" then
        if Panel.showAll then
            items[#items + 1] = { kind = "header", text = "ALL COMMANDS" }
            for _, c in ipairs(CommandList) do items[#items + 1] = cmdItem(c, "", nil) end
        else
            items[#items + 1] = { kind = "header", text = "RECOMMENDED" }
            for _, name in ipairs(RECOMMENDED) do
                local c = Lookup[name]
                if c then items[#items + 1] = cmdItem(c, "", nil) end
            end
        end
        return items
    end

    local scored = {}
    for _, c in ipairs(CommandList) do
        local best, bestKey = 0, nil
        for _, k in ipairs(c.keys) do
            local s = score(q, k:lower())
            if s > best then
                best, bestKey = s, k
            end
        end
        if best > 0 then scored[#scored + 1] = { c = c, s = best, key = bestKey } end
    end
    table.sort(scored, function(a, b)
        if a.s ~= b.s then return a.s > b.s end
        return a.c.name < b.c.name
    end)
    if #scored == 0 then
        items[1] = { kind = "header", text = "NO MATCHING COMMAND" }
        return items
    end
    for i = 1, math.min(#scored, 40) do
        items[#items + 1] = cmdItem(scored[i].c, q, scored[i].key)
    end
    return items
end

local function setSel(i, scroll)
    local n = #Panel.sel
    if n == 0 then
        Panel.selIdx = 1
        return
    end
    Panel.selIdx = math.clamp(i, 1, n)
    for k, r in ipairs(Panel.sel) do
        tween(r.frame, 0.12, { BackgroundTransparency = (k == Panel.selIdx) and 0.86 or 1 })
    end
    if scroll then
        local f = Panel.sel[Panel.selIdx].frame
        local top = f.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y
        local bottom = top + f.AbsoluteSize.Y
        local view = list.AbsoluteWindowSize.Y
        if top < list.CanvasPosition.Y then
            list.CanvasPosition = Vector2.new(0, top)
        elseif bottom > list.CanvasPosition.Y + view then
            list.CanvasPosition = Vector2.new(0, bottom - view)
        end
    end
end

local function refresh(animate)
    for _, r in ipairs(Panel.rows) do r:Destroy() end
    Panel.rows = {}
    Panel.sel = {}
    list.CanvasPosition = Vector2.new(0, 0)

    local items = buildItems(box.Text)
    local contentH, shown = 0, 0
    for order, it in ipairs(items) do
        if it.kind == "header" then
            contentH = contentH + HEAD_H
            local lbl = new("TextLabel", {
                Name = "Header", LayoutOrder = order, Size = UDim2.new(1, 0, 0, HEAD_H), Text = "   " .. it.text,
                Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = Theme.Sub, TextXAlignment = Enum.TextXAlignment.Left,
                Parent = list,
            })
            Panel.rows[#Panel.rows + 1] = lbl
        else
            contentH = contentH + ROW_H
            local title = new("TextLabel", {
                Name = "Title", Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(0.6, -10, 1, 0), Text = it.title,
                RichText = true, TextSize = 14, TextColor3 = BASE_TEXT, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })
            local desc = new("TextLabel", {
                Name = "Desc", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0),
                Size = UDim2.new(0.4, -10, 1, 0), Text = it.desc or "", TextSize = 11, TextColor3 = Theme.Sub,
                TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, Font = Enum.Font.Gotham,
            })
            local btn = new("TextButton", {
                Name = "Row", LayoutOrder = order, Size = UDim2.new(1, 0, 0, ROW_H), BackgroundColor3 = Theme.Hover,
                BackgroundTransparency = 1, Parent = list,
            }, { corner(UDim.new(0, 8)), title, desc })
            local idx = #Panel.sel + 1
            Panel.sel[idx] = { item = it, frame = btn }
            Panel.rows[#Panel.rows + 1] = btn
            btn.MouseEnter:Connect(function()
                if Panel.selIdx ~= idx then setSel(idx, false) end
            end)
            btn.MouseButton1Click:Connect(function() it.onClick() end)

            if animate and shown < 10 then
                title.TextTransparency = 1
                desc.TextTransparency = 1
                task.delay(shown * 0.02, function()
                    if btn.Parent then
                        tween(title, 0.28, { TextTransparency = 0 })
                        tween(desc, 0.28, { TextTransparency = 0 })
                    end
                end)
            end
            shown = shown + 1
        end
    end
    setSel(1, false)

    local maxH = MAX_ROWS * ROW_H + HEAD_H
    if contentH <= 0 then
        drop.Visible = false
        drop.Size = UDim2.new(1, 0, 0, 0)
    else
        local h = math.min(contentH, maxH) + 8
        if not drop.Visible then
            drop.Size = UDim2.new(1, 0, 0, math.min(h, 40))
            drop.Visible = true
        end
        tween(drop, 0.22, { Size = UDim2.new(1, 0, 0, h) }, EZ.Quint, ED.Out)
    end
end
Panel.refresh = refresh

------------------------------------------------------------------------------
-- bar behaviour
------------------------------------------------------------------------------
function Panel.fill(text)
    box.Text = text
    box:CaptureFocus()
    box.CursorPosition = #text + 1
end

function Panel.run(text)
    execute(text)
    box.Text = ""
end

function Panel.submit()
    local text = box.Text
    if trim(text) == "" then return end
    local t = text:gsub("^%s+", "")
    t = t:gsub("^;", "")
    local first = t:match("^(%S+)")
    if first and Lookup[first:lower()] then
        execute(text)
        box.Text = ""
        return
    end
    local s = Panel.sel[Panel.selIdx]
    if s and s.item.complete then
        box.Text = s.item.complete
        box.CursorPosition = #box.Text + 1
    else
        notify("Unknown command", "error")
    end
end

function Panel.show()
    if Panel.open then return end
    Panel.open = true
    Panel.token = Panel.token + 1
    bar.Visible = true
    pScale.Scale = 0.95 * UI_SCALE
    bar.GroupTransparency = 1
    bar.Position = UDim2.new(0.5, 0, 0, -8 * UI_SCALE)
    tween(pScale, 0.36, { Scale = UI_SCALE }, EZ.Quint, ED.Out)
    tween(bar, 0.32, { GroupTransparency = 0, Position = UDim2.new(0.5, 0, 0, 12 * UI_SCALE) }, EZ.Quint, ED.Out)
    refresh(true)
    task.delay(0.08, function()
        if Panel.open then box:CaptureFocus() end
    end)
end

function Panel.hide()
    if not Panel.open then return end
    Panel.open = false
    Panel.token = Panel.token + 1
    local tk = Panel.token
    box:ReleaseFocus()
    tween(pScale, 0.22, { Scale = 0.96 * UI_SCALE }, EZ.Quad, ED.In)
    tween(bar, 0.22, { GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0, -8 * UI_SCALE) }, EZ.Quad, ED.In)
    task.delay(0.26, function()
        if Panel.token == tk and not Panel.open then
            bar.Visible = false
            Panel.showAll = false
            box.Text = ""
        end
    end)
end

function Panel.toggle()
    if Panel.open then Panel.hide() else Panel.show() end
end

function Panel.showEverything()
    Panel.showAll = true
    Panel.show()
    box.Text = ""
    refresh(true)
end

track(box:GetPropertyChangedSignal("Text"):Connect(function()
    if box.Text:find("\t") then
        box.Text = box.Text:gsub("\t", "")
        return
    end
    if box.Text ~= "" then Panel.showAll = false end
    refresh(false)
end))

track(box.Focused:Connect(function()
    tween(fieldStroke, 0.2, { Transparency = 0.3 })
end))
track(box.FocusLost:Connect(function(enter)
    tween(fieldStroke, 0.25, { Transparency = 0.6 })
    if enter then
        Panel.submit()
        if not IS_TOUCH and Panel.open then
            task.defer(function() box:CaptureFocus() end)
        end
    end
end))

track(UserInputService.InputBegan:Connect(function(input, gp)
    if box:IsFocused() then
        if input.KeyCode == Enum.KeyCode.Down then
            setSel(Panel.selIdx + 1, true)
        elseif input.KeyCode == Enum.KeyCode.Up then
            setSel(Panel.selIdx - 1, true)
        elseif input.KeyCode == Enum.KeyCode.Tab then
            local s = Panel.sel[Panel.selIdx]
            if s and s.item.complete then
                box.Text = s.item.complete
                box.CursorPosition = #box.Text + 1
            end
        elseif input.KeyCode == Enum.KeyCode.Escape then
            Panel.hide()
        end
        return
    end
    if gp then return end
    if input.KeyCode == Enum.KeyCode.Semicolon then
        Panel.show()
        box:CaptureFocus()
        task.defer(function()
            RunService.RenderStepped:Wait()
            box.Text = ""
        end)
    elseif input.KeyCode == Enum.KeyCode.RightControl then
        Panel.toggle()
    end
end))

track(runBtn.MouseButton1Click:Connect(function() Panel.submit() end))

------------------------------------------------------------------------------
-- hydrogen circle button (46px, was 58)
------------------------------------------------------------------------------
local mainBtn = new("ImageButton", {
    Name = "HydrogenButton",
    AnchorPoint = Vector2.new(0, 0.5),
    Position = UDim2.new(0, 18 * UI_SCALE, 0.5, 0),
    Size = UDim2.fromOffset(46, 46),
    BackgroundColor3 = Theme.Bg,
    BackgroundTransparency = 0.2,
    Parent = Gui,
}, {
    corner(UDim.new(1, 0)),
    new("UIScale", { Name = "Scale", Scale = 0 }),
    new("UIStroke", { Name = "Ring", Color = Theme.Stroke, Transparency = 0.5, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
    new("ImageLabel", {
        Name = "Logo", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(1, 1), Image = LOGO, ScaleType = Enum.ScaleType.Crop,
    }, { corner(UDim.new(1, 0)) }),
})
local mainScale, mainRing, mainLogo = mainBtn.Scale, mainBtn.Ring, mainBtn.Logo
local spinToken = 0

local function mainClick()
    tween(mainScale, 0.09, { Scale = 0.86 * UI_SCALE }, EZ.Quad, ED.Out)
    task.delay(0.09, function() tween(mainScale, 0.4, { Scale = UI_SCALE }, EZ.Back, ED.Out) end)
    spinToken = spinToken + 1
    local tk = spinToken
    mainLogo.Rotation = 0
    tween(mainLogo, 0.6, { Rotation = 360 }, EZ.Quint, ED.Out)
    task.delay(0.62, function()
        if spinToken == tk then mainLogo.Rotation = 0 end
    end)
    Panel.toggle()
    tween(mainRing, 0.3, { Transparency = Panel.open and 0.15 or 0.5 })
end

makeDraggable(mainBtn, mainBtn, mainClick)
mainBtn.MouseEnter:Connect(function()
    if not IS_TOUCH then
        tween(mainScale, 0.2, { Scale = 1.07 * UI_SCALE })
        tween(mainRing, 0.2, { Transparency = 0.25 })
    end
end)
mainBtn.MouseLeave:Connect(function()
    tween(mainScale, 0.25, { Scale = UI_SCALE })
    tween(mainRing, 0.25, { Transparency = Panel.open and 0.15 or 0.5 })
end)

------------------------------------------------------------------------------
-- teardown + start
------------------------------------------------------------------------------
local function destroy()
    for _, f in ipairs(Cleanups) do pcall(f) end
    for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
    Conns, Cleanups = {}, {}
    pcall(function() Gui:Destroy() end)
    if genv.HydrogenAdmin and genv.HydrogenAdmin.Destroy == destroy then
        genv.HydrogenAdmin = nil
    end
end

genv.HydrogenAdmin = { Destroy = destroy, Version = VERSION }

tween(mainScale, 0.55, { Scale = UI_SCALE }, EZ.Back, ED.Out)
notify("Hydrogen Admin loaded  |  tap the hydrogen button", "success", 3.2)
if MountedIn == "PlayerGui" then
    notify("Mounted in PlayerGui: Roblox core UI can still draw over this", "warn", 5)
end
