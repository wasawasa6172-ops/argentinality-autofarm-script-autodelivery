-- Argentinality Auto Delivery v5 (Work.ink 12h key gate)  (flat-UI rebuild, Printer Farm pattern)
-- Paste into an executor, or put in StarterPlayerScripts as a LocalScript.
--
-- Remote protocol (from the decompiled RepartosYA client):
--   Network:FireServer("requestOrders")
--   <- ("acceptOrderResult", { kind = "ordersSync", orders = {{id, restaurant, delivery, ...}, ...} })
--   Network:FireServer("acceptOrder", <id>)
--   <- ("acceptOrderResult", { kind = "accepted", order = {...} })
--   Network:FireServer("attemptPickup", <restaurant node name>)   (60 studs)
--   <- ("collectedOrder")
--   Network:FireServer("attemptDelivery", <delivery node name>)   (60 studs)
--   <- ("deliveredOrder", pay, xp)
--   Network:FireServer("cancelOrder")

print("[AD] loading v5")

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace         = game:GetService("Workspace")
local UIS               = game:GetService("UserInputService")

local LP = Players.LocalPlayer
if not LP then
	repeat task.wait(0.1) until Players.LocalPlayer
	LP = Players.LocalPlayer
end

local pg = LP:FindFirstChildOfClass("PlayerGui")
if not pg then pg = LP:WaitForChild("PlayerGui", 15) end
if not pg then print("[AD] FATAL no PlayerGui") return end

local Network = ReplicatedStorage:FindFirstChild("Events")
if Network then Network = Network:FindFirstChild("RepartosYA") end
if Network then Network = Network:FindFirstChild("Network") end
if not Network then
	Network = ReplicatedStorage:WaitForChild("Events", 20)
	Network = Network and Network:WaitForChild("RepartosYA", 20)
	Network = Network and Network:WaitForChild("Network", 20)
end
if not Network then print("[AD] FATAL no RepartosYA Network remote") return end
print("[AD] network remote OK")

---------------------------------------------------------------------
-- CONFIG / STATE
---------------------------------------------------------------------
local CFG = {
	StepWait       = 0.35,
	AcceptWait     = 0.8,
	PhaseTimeout   = 14,
	LoopWait       = 0.5,
	TPOffset       = Vector3.new(0, 4, 0),
	SettleTime     = 0.35,
	PickHighestPay = true,
	AutoRejoin     = false,
}

-- Work.ink LUA SCRIPT KEY SYSTEM (dashboard.work.ink/lua-script-key-system).
-- You upload this script there with "Upload & Obfuscate"; Work.ink wraps it in
-- a hosted loader that checks the user's license key before running the code.
-- Put the loader line it gives you into ScriptBlox (Script field) and the
-- Work.ink key link into ScriptBlox's Key link field.
local KEY_CFG = {
	Link         = "https://work.ink/3g9V/argentinality-autofarm-script",  -- your Work.ink key link
	SessionHours = 12,
	VerifyUrl    = "https://redirect-api.work.ink/tokenValid/",
	StaffKey     = "12467245",                 -- ScriptBlox tester bypass, never expires
}
local KEY_FILE = "auto_delivery_key.json"
local HOSTED_BY_WORKINK = false  -- raw script in ScriptBlox: key box + staff key active

local S = {
	enabled   = false,
	phase     = "idle",
	order     = nil,
	orders    = {},
	ordersAt  = 0,
	status    = "idle",
	delivered = 0,
	failed    = 0,
	money     = 0,
	xp        = 0,
}

local LOGS = {}
local function log(m)
	local line = "[" .. os.date("%H:%M:%S") .. "] " .. tostring(m)
	table.insert(LOGS, 1, line)
	if #LOGS > 40 then table.remove(LOGS, 40) end
	print("[AD] " .. tostring(m))
end

local function setStatus(t)
	S.status = t
end

---------------------------------------------------------------------
-- UI  (flat, parent-first, Printer Farm style)
---------------------------------------------------------------------
local old = pg:FindFirstChild("AutoDeliveryUI")
if old then old:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "AutoDeliveryUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 2147483647
gui.Parent = pg

local frame = Instance.new("Frame")
frame.Name = "Panel"
frame.Size = UDim2.fromOffset(340, 420)
frame.Position = UDim2.fromOffset(20, 20)
frame.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
frame.BorderSizePixel = 0
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)
local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(55, 55, 65)
stroke.Parent = frame

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 30)
topBar.BackgroundTransparency = 1
topBar.Active = true
topBar.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -70, 1, 0)
title.Position = UDim2.fromOffset(10, 0)
title.BackgroundTransparency = 1
title.Text = "Auto Delivery v4"
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.TextSize = 14
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = topBar

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(24, 20)
minBtn.Position = UDim2.new(1, -54, 0, 5)
minBtn.BackgroundColor3 = Color3.fromRGB(60, 62, 70)
minBtn.BorderSizePixel = 0
minBtn.Text = "_"
minBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
minBtn.TextSize = 14
minBtn.Font = Enum.Font.GothamBold
minBtn.Parent = topBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 5)

local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.fromOffset(24, 20)
hideBtn.Position = UDim2.new(1, -28, 0, 5)
hideBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
hideBtn.BorderSizePixel = 0
hideBtn.Text = "X"
hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
hideBtn.TextSize = 12
hideBtn.Font = Enum.Font.GothamBold
hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 5)

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -20, 0, 18)
status.Position = UDim2.fromOffset(10, 34)
status.BackgroundTransparency = 1
status.Text = "idle"
status.TextColor3 = Color3.fromRGB(170, 175, 185)
status.TextSize = 12
status.Font = Enum.Font.Gotham
status.TextXAlignment = Enum.TextXAlignment.Left
status.Parent = frame

local startBtn = Instance.new("TextButton")
startBtn.Size = UDim2.fromOffset(150, 30)
startBtn.Position = UDim2.fromOffset(10, 58)
startBtn.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
startBtn.BorderSizePixel = 0
startBtn.Text = "START"
startBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
startBtn.TextSize = 13
startBtn.Font = Enum.Font.GothamBold
startBtn.Parent = frame
Instance.new("UICorner", startBtn).CornerRadius = UDim.new(0, 6)

local stopBtn = Instance.new("TextButton")
stopBtn.Size = UDim2.fromOffset(150, 30)
stopBtn.Position = UDim2.fromOffset(180, 58)
stopBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
stopBtn.BorderSizePixel = 0
stopBtn.Text = "STOP"
stopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
stopBtn.TextSize = 13
stopBtn.Font = Enum.Font.GothamBold
stopBtn.Parent = frame
Instance.new("UICorner", stopBtn).CornerRadius = UDim.new(0, 6)

local orderLabel = Instance.new("TextLabel")
orderLabel.Size = UDim2.new(1, -20, 0, 18)
orderLabel.Position = UDim2.fromOffset(10, 94)
orderLabel.BackgroundTransparency = 1
orderLabel.Text = "order: none"
orderLabel.TextColor3 = Color3.fromRGB(120, 200, 255)
orderLabel.TextSize = 12
orderLabel.Font = Enum.Font.GothamBold
orderLabel.TextXAlignment = Enum.TextXAlignment.Left
orderLabel.Parent = frame

local stats = Instance.new("TextLabel")
stats.Size = UDim2.new(1, -20, 0, 18)
stats.Position = UDim2.fromOffset(10, 114)
stats.BackgroundTransparency = 1
stats.Text = "delivered 0  money $0  xp 0  failed 0"
stats.TextColor3 = Color3.fromRGB(170, 175, 185)
stats.TextSize = 11
stats.Font = Enum.Font.Gotham
stats.TextXAlignment = Enum.TextXAlignment.Left
stats.Parent = frame

-- checkboxes
local hiBox = Instance.new("TextButton")
hiBox.Size = UDim2.fromOffset(150, 24)
hiBox.Position = UDim2.fromOffset(10, 138)
hiBox.BackgroundColor3 = Color3.fromRGB(38, 42, 50)
hiBox.BorderSizePixel = 0
hiBox.Text = "[x] highest pay"
hiBox.TextColor3 = Color3.fromRGB(230, 235, 245)
hiBox.TextSize = 11
hiBox.Font = Enum.Font.Gotham
hiBox.Parent = frame
Instance.new("UICorner", hiBox).CornerRadius = UDim.new(0, 5)

local reBox = Instance.new("TextButton")
reBox.Size = UDim2.fromOffset(150, 24)
reBox.Position = UDim2.fromOffset(172, 138)
reBox.BackgroundColor3 = Color3.fromRGB(38, 42, 50)
reBox.BorderSizePixel = 0
reBox.Text = "[ ] auto rejoin"
reBox.TextColor3 = Color3.fromRGB(230, 235, 245)
reBox.TextSize = 11
reBox.Font = Enum.Font.Gotham
reBox.Parent = frame
Instance.new("UICorner", reBox).CornerRadius = UDim.new(0, 5)

local delayLabel = Instance.new("TextLabel")
delayLabel.Size = UDim2.new(1, -20, 0, 16)
delayLabel.Position = UDim2.fromOffset(10, 168)
delayLabel.BackgroundTransparency = 1
delayLabel.Text = "step delay 0.35s"
delayLabel.TextColor3 = Color3.fromRGB(170, 175, 185)
delayLabel.TextSize = 11
delayLabel.Font = Enum.Font.Gotham
delayLabel.TextXAlignment = Enum.TextXAlignment.Left
delayLabel.Parent = frame

local logBox = Instance.new("ScrollingFrame")
logBox.Size = UDim2.new(1, -20, 0, 220)
logBox.Position = UDim2.fromOffset(10, 190)
logBox.BackgroundColor3 = Color3.fromRGB(12, 14, 17)
logBox.BorderSizePixel = 0
logBox.CanvasSize = UDim2.new(0, 0, 0, 0)
logBox.AutomaticCanvasSize = Enum.AutomaticSize.Y
logBox.ScrollBarThickness = 4
logBox.Parent = frame
Instance.new("UICorner", logBox).CornerRadius = UDim.new(0, 6)

local logLabel = Instance.new("TextLabel")
logLabel.Size = UDim2.new(1, -10, 1, -8)
logLabel.Position = UDim2.fromOffset(5, 4)
logLabel.BackgroundTransparency = 1
logLabel.Text = ""
logLabel.TextColor3 = Color3.fromRGB(200, 205, 215)
logLabel.TextSize = 11
logLabel.Font = Enum.Font.Code
logLabel.TextXAlignment = Enum.TextXAlignment.Left
logLabel.TextYAlignment = Enum.TextYAlignment.Top
logLabel.TextWrapped = true
logLabel.Parent = logBox


---------------------------------------------------------------------
-- KEY UI  (flat, same style as the panel)
---------------------------------------------------------------------
local keyGui = Instance.new("ScreenGui")
keyGui.Name = "AutoDeliveryKeyUI"
keyGui.ResetOnSpawn = false
keyGui.IgnoreGuiInset = true
keyGui.DisplayOrder = 2147483647
keyGui.Parent = pg

local keyFrame = Instance.new("Frame")
keyFrame.Name = "KeyPanel"
keyFrame.Size = UDim2.fromOffset(340, 150)
keyFrame.Position = UDim2.fromOffset(20, 460)
keyFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
keyFrame.BorderSizePixel = 0
keyFrame.Parent = keyGui
Instance.new("UICorner", keyFrame).CornerRadius = UDim.new(0, 10)
local keyStroke = Instance.new("UIStroke")
keyStroke.Color = Color3.fromRGB(55, 55, 65)
keyStroke.Parent = keyFrame

local keyTitle = Instance.new("TextLabel")
keyTitle.Size = UDim2.new(1, -20, 0, 22)
keyTitle.Position = UDim2.fromOffset(10, 6)
keyTitle.BackgroundTransparency = 1
keyTitle.Text = "KEY (12h)"
keyTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
keyTitle.TextSize = 13
keyTitle.Font = Enum.Font.GothamBold
keyTitle.TextXAlignment = Enum.TextXAlignment.Left
keyTitle.Parent = keyFrame

local keyBox = Instance.new("TextBox")
keyBox.Size = UDim2.new(1, -20, 0, 26)
keyBox.Position = UDim2.fromOffset(10, 32)
keyBox.BackgroundColor3 = Color3.fromRGB(12, 14, 17)
keyBox.BorderSizePixel = 0
keyBox.Text = ""
keyBox.PlaceholderText = "paste your key"
keyBox.TextColor3 = Color3.fromRGB(230, 235, 245)
keyBox.TextSize = 12
keyBox.Font = Enum.Font.Gotham
keyBox.ClearTextOnFocus = false
keyBox.Parent = keyFrame
Instance.new("UICorner", keyBox).CornerRadius = UDim.new(0, 5)

local keyStatus = Instance.new("TextLabel")
keyStatus.Size = UDim2.new(1, -20, 0, 16)
keyStatus.Position = UDim2.fromOffset(10, 62)
keyStatus.BackgroundTransparency = 1
keyStatus.Text = "locked"
keyStatus.TextColor3 = Color3.fromRGB(170, 175, 185)
keyStatus.TextSize = 11
keyStatus.Font = Enum.Font.Gotham
keyStatus.TextXAlignment = Enum.TextXAlignment.Left
keyStatus.Parent = keyFrame

local getBtn = Instance.new("TextButton")
getBtn.Size = UDim2.fromOffset(150, 30)
getBtn.Position = UDim2.fromOffset(10, 84)
getBtn.BackgroundColor3 = Color3.fromRGB(45, 130, 200)
getBtn.BorderSizePixel = 0
getBtn.Text = "GET KEY"
getBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
getBtn.TextSize = 12
getBtn.Font = Enum.Font.GothamBold
getBtn.Parent = keyFrame
Instance.new("UICorner", getBtn).CornerRadius = UDim.new(0, 6)

local verifyBtn = Instance.new("TextButton")
verifyBtn.Size = UDim2.fromOffset(150, 30)
verifyBtn.Position = UDim2.fromOffset(180, 84)
verifyBtn.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
verifyBtn.BorderSizePixel = 0
verifyBtn.Text = "VERIFY"
verifyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
verifyBtn.TextSize = 12
verifyBtn.Font = Enum.Font.GothamBold
verifyBtn.Parent = keyFrame
Instance.new("UICorner", verifyBtn).CornerRadius = UDim.new(0, 6)

---------------------------------------------------------------------
-- KEY STATE / LOGIC
---------------------------------------------------------------------
local keyUnlocked = false
local keySessionUntil = 0
local keyBusy = false
if HOSTED_BY_WORKINK then
	keyUnlocked = true
	keySessionUntil = os.time() + KEY_CFG.SessionHours * 3600
end

local function saveKey(token, untilTime)
	local ok = pcall(function()
		writefile(KEY_FILE, string.format('{"token":"%s","until":%d}', token, untilTime))
	end)
	return ok
end

local function loadKey()
	local ok, raw = pcall(function() return readfile(KEY_FILE) end)
	if not ok or type(raw) ~= "string" then return nil end
	local token = raw:match('"token"%s*:%s*"([^"]+)"')
	local untilTime = tonumber(raw:match('"until"%s*:%s*(%d+)'))
	if token and untilTime then return token, untilTime end
	return nil
end

local function setKeyStatus(t)
	keyStatus.Text = t
	print("[AD] key: " .. t)
end

local function openLink()
	pcall(function()
		if setclipboard then setclipboard(KEY_CFG.Link) end
	end)
	local opened = pcall(function()
		if openurl then openurl(KEY_CFG.Link) end
	end)
	if not opened then
		setKeyStatus("open: " .. KEY_CFG.Link)
	else
		setKeyStatus("link opened, paste key below")
	end
end

local function checkKey(token)
	-- ScriptBlox reviewers never do the Work.ink steps: let the staff key straight through
	if token == KEY_CFG.StaffKey then
		return true, "staff"
	end
	local url = KEY_CFG.VerifyUrl .. token
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if not ok then return false, "network error" end
	body = tostring(body)
	-- redirect-api.work.ink/tokenValid/<token> -> {"valid":true,"info":{...}}
	-- older work.ink/_api/v2/token/isValid/ -> {"valid":true,"data":{...}}
	local valid = body:match('"valid"%s*:%s*true') ~= nil
	if not valid then
		local data
		pcall(function()
			data = game:GetService("HttpService"):JSONDecode(body)
		end)
		if type(data) == "table" then
			if data.valid ~= true then return false, "invalid key" end
			valid = true
		else
			return false, "bad response"
		end
	end
	-- Work.ink's token endpoint does not return a createdAt timestamp, so the
	-- 12h window is counted from the moment the key is verified on this device
	-- and kept in KEY_FILE. while HOSTED_BY_WORKINK is true, the hosted loader
	-- has already checked the key before this script even ran.
	if not HOSTED_BY_WORKINK and KEY_CFG.SessionHours > 0 then
		local untilTime = os.time() + KEY_CFG.SessionHours * 3600
		return true, "ok", untilTime
	end
	return true, "ok", os.time() + KEY_CFG.SessionHours * 3600
end

local function unlockKey(token, untilTime)
	keyUnlocked = true
	keySessionUntil = untilTime or (os.time() + KEY_CFG.SessionHours * 3600)
	saveKey(token, keySessionUntil)
	setKeyStatus(("unlocked - %s"):format(token == KEY_CFG.StaffKey and "staff key" or ("%dh"):format(KEY_CFG.SessionHours)))
end

local function refreshKeyStatus()
	if HOSTED_BY_WORKINK then
		local left = math.max(0, keySessionUntil - os.time())
		local h = math.floor(left / 3600)
		local m = math.floor((left % 3600) / 60)
		keyStatus.Text = ("licensed by Work.ink - %dh %dm left"):format(h, m)
		return
	end
	if not keyUnlocked then
		setKeyStatus("locked - get key")
		return
	end
	local left = keySessionUntil - os.time()
	if left <= 0 then
		keyUnlocked = false
		setKeyStatus("expired - get a new key")
		return
	end
	local h = math.floor(left / 3600)
	local m = math.floor((left % 3600) / 60)
	keyStatus.Text = ("unlocked - %dh %dm left"):format(h, m)
end

getBtn.MouseButton1Click:Connect(function()
	openLink()
end)

verifyBtn.MouseButton1Click:Connect(function()
	if keyBusy then return end
	local token = tostring(keyBox.Text):gsub("%s+", "")
	if token == "" then
		setKeyStatus("paste a key first")
		return
	end
	keyBusy = true
	setKeyStatus("checking...")
	task.spawn(function()
		local ok, why, untilTime = checkKey(token)
		if ok then
			unlockKey(token, untilTime)
		else
			setKeyStatus(why or "invalid key")
		end
		keyBusy = false
	end)
end)

-- load a saved 12h session on start (raw-script mode only)
if not HOSTED_BY_WORKINK then
	local savedToken, savedUntil = loadKey()
	if savedToken and savedUntil and savedUntil > os.time() then
		keyUnlocked = true
		keySessionUntil = savedUntil
		keyBox.Text = savedToken
		setKeyStatus("saved session restored")
	elseif savedToken then
		keyBox.Text = savedToken
		setKeyStatus("saved key expired - get a new one")
	end
end

if HOSTED_BY_WORKINK then
	keyGui.Enabled = false
	log("Work.ink hosted mode - key already checked by loader")
end

log("ui ready")

---------------------------------------------------------------------
-- DRAG
---------------------------------------------------------------------
local dragging, dragStart, posStart = false, nil, nil
topBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		posStart = frame.Position
	end
end)
UIS.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - dragStart
		frame.Position = UDim2.fromOffset(
			posStart.X.Offset + d.X,
			posStart.Y.Offset + d.Y)
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
end)

minBtn.MouseButton1Click:Connect(function()
	if frame.Size.Y.Offset > 40 then frame.Size = UDim2.fromOffset(340, 30)
	else frame.Size = UDim2.fromOffset(340, 420) end
end)
hideBtn.MouseButton1Click:Connect(function() gui.Enabled = false end)

---------------------------------------------------------------------
-- WORLD HELPERS
---------------------------------------------------------------------
local function getJobsNode(name)
	local map = Workspace:FindFirstChild("Map")
	local jobs = map and map:FindFirstChild("Jobs")
	local node = jobs and jobs:FindFirstChild("RepartosYA")
	return node and node:FindFirstChild(name)
end

local function getAnyBasePart(inst)
	if not inst then return nil end
	if inst:IsA("BasePart") then return inst end
	if inst:IsA("Model") and inst.PrimaryPart then return inst.PrimaryPart end
	local parts, sum = {}, Vector3.new()
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			sum = sum + d.Position
		end
	end
	if #parts == 0 then return nil end
	if #parts == 1 then return parts[1] end
	local center = sum / #parts
	local best, bestDist = nil, math.huge
	for _, p in ipairs(parts) do
		local dist = (p.Position - center).Magnitude
		if dist < bestDist then bestDist, best = dist, p end
	end
	return best
end

local function getTargetPart(containerName, key)
	local container = getJobsNode(containerName)
	if not container then return nil end
	local node = container:FindFirstChild(key)
	if node then
		local part = getAnyBasePart(node)
		if part then return part end
	end
	for _, d in ipairs(container:GetDescendants()) do
		if d.Name == key then
			local part = getAnyBasePart(d)
			if part then return part end
		end
	end
	return nil
end

local function getRoot()
	local char = LP.Character
	return char and char:FindFirstChild("HumanoidRootPart") or nil
end

local function teleportTo(part)
	if not part then return false end
	local root = getRoot()
	if not root then return false end
	root.CFrame = CFrame.new(part.Position + CFG.TPOffset)
	root.Velocity = Vector3.new(0, 0, 0)
	task.wait(CFG.SettleTime)
	return true
end

local function fire(action, arg)
	if arg ~= nil then Network:FireServer(action, arg)
	else Network:FireServer(action) end
	task.wait(CFG.StepWait)
end

---------------------------------------------------------------------
-- SERVER EVENTS
---------------------------------------------------------------------
Network.OnClientEvent:Connect(function(action, ...)
	local args = { ... }
	if action == "acceptOrderResult" then
		local payload = args[1]
		if type(payload) == "table" then
			if payload.kind == "ordersSync" and type(payload.orders) == "table" then
				S.orders = payload.orders
				S.ordersAt = os.clock()
			elseif payload.kind == "accepted" and type(payload.order) == "table" then
				S.order = payload.order
				S.phase = "toRestaurant"
			elseif payload.kind == "rejected" then
				S.phase = "idle"
				S.order = nil
				log("rejected: " .. tostring(payload.reason))
			end
		end
	elseif action == "collectedOrder" then
		if S.order then S.phase = "toDelivery" end
	elseif action == "deliveredOrder" then
		local pay, xp = args[1], args[2]
		S.delivered = S.delivered + 1
		S.money = S.money + (tonumber(pay) or 0)
		S.xp = S.xp + (tonumber(xp) or 0)
		log(("delivered #%d +$%d +%dxp"):format(S.delivered, tonumber(pay) or 0, tonumber(xp) or 0))
		S.phase = "idle"
		S.order = nil
		S.ordersAt = 0
	elseif action == "orderCancelled" then
		S.phase = "idle"
		S.order = nil
	end
end)

---------------------------------------------------------------------
-- LOOP
---------------------------------------------------------------------
local function requestOrders()
	S.orders = {}
	local before = os.clock()
	fire("requestOrders")
	while os.clock() - before < CFG.AcceptWait do
		if S.ordersAt > before then break end
		task.wait(0.05)
	end
	return S.orders
end

local function pickOrder(orders)
	if not orders or #orders == 0 then return nil end
	if not CFG.PickHighestPay then return orders[1] end
	local best, bestPay = nil, -math.huge
	for _, o in ipairs(orders) do
		local pay = tonumber(o.money) or 0
		if pay > bestPay then bestPay, best = pay, o end
	end
	return best
end

local function waitForPhase(expect, timeout)
	local before = os.clock()
	while os.clock() - before < timeout do
		if S.phase == expect then return true end
		task.wait(0.1)
	end
	return false
end

local function runDelivery()
	local orders = requestOrders()
	local order = pickOrder(orders)
	if not order then
		setStatus("no orders available")
		return false
	end

	setStatus(("accepting %s -> %s"):format(tostring(order.restaurant), tostring(order.delivery)))
	S.order = order
	S.phase = "toRestaurant"
	fire("acceptOrder", order.id)
	local before = os.clock()
	while os.clock() - before < CFG.AcceptWait do
		if S.phase ~= "idle" then break end
		task.wait(0.05)
	end

	if S.order and S.phase == "toRestaurant" then
		setStatus("going to restaurant: " .. tostring(S.order.restaurant))
		local part = getTargetPart("restaurantLocations", S.order.restaurant)
		if part then
			teleportTo(part)
			fire("attemptPickup", S.order.restaurant)
			waitForPhase("toDelivery", CFG.PhaseTimeout)
		else
			log("no restaurant part: " .. tostring(S.order.restaurant))
		end
	end

	if S.order and S.phase == "toDelivery" then
		setStatus("delivering to: " .. tostring(S.order.delivery))
		local part = getTargetPart("deliveryLocations", S.order.delivery)
		if part then
			teleportTo(part)
			fire("attemptDelivery", S.order.delivery)
			waitForPhase("idle", CFG.PhaseTimeout)
		else
			log("no delivery part: " .. tostring(S.order.delivery))
		end
	end

	if S.order then
		S.failed = S.failed + 1
		fire("cancelOrder")
		S.order = nil
		S.phase = "idle"
		log("cycle timed out, cancelled")
	end
	return true
end

local loopThread = nil
local function startLoop()
	if loopThread then return end
	S.enabled = true
	loopThread = task.spawn(function()
		while S.enabled do
			local ok, err = pcall(runDelivery)
			if not ok then
				log("loop error: " .. tostring(err))
				S.failed = S.failed + 1
				task.wait(1)
			end
			task.wait(CFG.LoopWait)
		end
		setStatus("stopped")
		loopThread = nil
	end)
end

local function stopLoop()
	S.enabled = false
	if loopThread then
		pcall(task.cancel, loopThread)
		loopThread = nil
	end
	S.phase = "idle"
	S.order = nil
	setStatus("stopped")
end

---------------------------------------------------------------------
-- BUTTONS / REFRESH
---------------------------------------------------------------------
startBtn.MouseButton1Click:Connect(function()
	if not keyUnlocked and not HOSTED_BY_WORKINK then
		setKeyStatus("locked - get key and verify first")
		return
	end
	if S.enabled then
		log("already running")
	else
		log("started")
		startLoop()
	end
end)

stopBtn.MouseButton1Click:Connect(function()
	if S.enabled then
		stopLoop()
		log("stopped")
	end
end)

hiBox.MouseButton1Click:Connect(function()
	CFG.PickHighestPay = not CFG.PickHighestPay
	hiBox.Text = (CFG.PickHighestPay and "[x]" or "[ ]") .. " highest pay"
end)

reBox.MouseButton1Click:Connect(function()
	CFG.AutoRejoin = not CFG.AutoRejoin
	reBox.Text = (CFG.AutoRejoin and "[x]" or "[ ]") .. " auto rejoin"
end)

task.spawn(function()
	while gui.Parent do
		task.wait(0.25)
		local ok, err = pcall(function()
			status.Text = (S.enabled and "RUNNING" or "idle") .. " | " .. S.status
			if S.order then
				orderLabel.Text = ("%s -> %s"):format(
					tostring(S.order.restaurant or "?"),
					tostring(S.order.delivery or "?"))
			else
				orderLabel.Text = "order: none"
			end
			stats.Text = ("delivered %d  money $%d  xp %d  failed %d"):format(
				S.delivered, S.money, S.xp, S.failed)
			delayLabel.Text = ("step delay %.2fs"):format(CFG.StepWait)
			startBtn.BackgroundColor3 = S.enabled
				and Color3.fromRGB(60, 140, 90) or Color3.fromRGB(46, 204, 113)
			if keyUnlocked and keySessionUntil - os.time() <= 0 then
				keyUnlocked = false
				setKeyStatus("expired - get a new key")
			end
			if keyUnlocked then refreshKeyStatus() end
			logLabel.Text = table.concat(LOGS, "\n")
		end)
		if not ok then print("[AD] refresh error: " .. tostring(err)) end
	end
end)

log("ready")
