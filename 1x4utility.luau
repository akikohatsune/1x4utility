local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

local genv = (getgenv and getgenv()) or _G
local myToken = (tonumber(genv.__spin1x4Token) or 0) + 1
genv.__spin1x4Token = myToken

if type(genv.__spin1x4Cleanup) == "function" then
	pcall(genv.__spin1x4Cleanup)
end

local Config = {
	enabled = true,
	only1x4 = true,
	onlySpinXDuringSkill = false,
	autoStopManualSpin = true,
	aimSnapOnEnd = true,
	steerDuringSkill = true,
	autoSpinQ = false,
	autoSpinE = false,
	autoSpinR = false,
	autoSpinT = false,
	snapMode = "Shift Lock",
	spinMode = "Smooth Spin",
	spinSpeed = 55,
	spinDurationQ = 1.35,
	spinDurationE = 0.60,
	spinDurationR = 1.00,
	spinDurationT = 1.50,
	snapHoldTime = 0.35,
	snapRange = 100,
	manualKey = Enum.KeyCode.X,
}

local Connections = {}
local AnimConnections = {}
local Unloaded = false
local VoidUI = nil
local manualSpinning = false
local manualSpinUntil = math.huge
local lastSkillAt = -100
local lastSkillDuration = Config.spinDurationQ
local autoSpinUntil = 0
local snapHoldUntil = 0
local wasSpinning = false
local currentAngle = 0

local SkillAnimMap = {
	["99050723653468"] = "Q",
	["133272604443790"] = "E",
	["103951585216630"] = "R",
	["116996902830888"] = "T",
}

local function registerAnimEntry(animVal, skillCode)
	if type(animVal) == "string" then
		local id = animVal:match("%d+")
		if id then
			SkillAnimMap[id] = skillCode
		end
	elseif type(animVal) == "table" then
		for _, v in pairs(animVal) do
			registerAnimEntry(v, skillCode)
		end
	end
end

local function loadAll1x4SkillAnimations()
	pcall(function()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		if not assets then
			return
		end
		local base = assets:FindFirstChild("Killers") and assets.Killers:FindFirstChild("1x1x1x1")
		local skins = assets:FindFirstChild("Skins") and assets.Skins:FindFirstChild("Killers") and assets.Skins.Killers:FindFirstChild("1x1x1x1")

		local function scanFolder(folder)
			if not folder then
				return
			end
			for _, desc in ipairs(folder:GetDescendants()) do
				if desc:IsA("ModuleScript") and desc.Name == "Config" then
					local okCfg, cfg = pcall(require, desc)
					if okCfg and type(cfg) == "table" and type(cfg.Animations) == "table" then
						registerAnimEntry(cfg.Animations.MassInfection, "Q")
						registerAnimEntry(cfg.Animations.Entanglement, "E")
						registerAnimEntry(cfg.Animations.UnstableEye, "R")
						registerAnimEntry(cfg.Animations.RejuvenateTheRotten, "T")
					end
				end
			end
		end

		scanFolder(base)
		scanFolder(skins)
	end)
end
loadAll1x4SkillAnimations()

local function cleanup()
	if Unloaded then
		return
	end
	Unloaded = true
	manualSpinning = false
	manualSpinUntil = math.huge
	autoSpinUntil = 0
	snapHoldUntil = 0

	local char = LocalPlayer and LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.AutoRotate = true
	end

	for _, conn in ipairs(AnimConnections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(AnimConnections)

	for _, conn in ipairs(Connections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(Connections)

	if VoidUI and type(VoidUI.Unload) == "function" then
		pcall(function()
			VoidUI:Unload()
		end)
	end
	VoidUI = nil

	if genv.__spin1x4Cleanup == cleanup then
		genv.__spin1x4Cleanup = nil
	end
end
genv.__spin1x4Cleanup = cleanup

local function isSuperseded()
	return Unloaded or genv.__spin1x4Token ~= myToken
end

local function isPlaying1x4()
	if not Config.only1x4 then
		return true
	end
	local char = LocalPlayer and LocalPlayer.Character
	if not char or not char.Parent then
		return false
	end
	if char.Parent.Name ~= "Killers" then
		return false
	end
	if char.Name:find("1x1x1x1") then
		return true
	end
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	local eq = pd and pd:FindFirstChild("Equipped")
	local killerVal = eq and eq:FindFirstChild("Killer")
	return killerVal ~= nil and tostring(killerVal.Value) == "1x1x1x1"
end

local function getSkillInfoByCode(skillCode)
	if skillCode == "Q" then
		return Config.spinDurationQ, Config.autoSpinQ
	elseif skillCode == "E" then
		return Config.spinDurationE, Config.autoSpinE
	elseif skillCode == "R" then
		return Config.spinDurationR, Config.autoSpinR
	elseif skillCode == "T" then
		return Config.spinDurationT, Config.autoSpinT
	end
	return nil, false
end

local function onActualSkillCast(skillCode)
	if not Config.enabled or not isPlaying1x4() then
		return
	end
	local dur, autoSkill = getSkillInfoByCode(skillCode)
	if not dur then
		return
	end

	local now = os.clock()
	lastSkillAt = now
	lastSkillDuration = dur

	if manualSpinning and Config.autoStopManualSpin then
		manualSpinUntil = now + dur
	end
	if autoSkill then
		autoSpinUntil = now + dur
	end
end

local function attachAnimatorWatcher(char)
	for _, conn in ipairs(AnimConnections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(AnimConnections)

	if not char or isSuperseded() then
		return
	end

	task.spawn(function()
		local hum = char:WaitForChild("Humanoid", 5)
		local animator = hum and hum:WaitForChild("Animator", 5)
		if not animator or isSuperseded() then
			return
		end

		table.insert(AnimConnections, animator.AnimationPlayed:Connect(function(track)
			if isSuperseded() then
				return
			end
			local anim = track and track.Animation
			local animId = anim and anim.AnimationId
			local numId = animId and animId:match("%d+")
			local skillCode = numId and SkillAnimMap[numId]
			if skillCode then
				onActualSkillCast(skillCode)
			end
		end))
	end)
end

local function getRootAndHum()
	local char = LocalPlayer and LocalPlayer.Character
	if not char then
		return nil, nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	return hrp, hum
end

local function isShiftLockActive()
	if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
		return true
	end
	local ok, rotType = pcall(function()
		return UserSettings():GetService("UserGameSettings").RotationType
	end)
	return ok and rotType == Enum.RotationType.CameraRelative
end

local function getNearestSurvivor(fromPos, maxDist)
	local playersFolder = Workspace:FindFirstChild("Players")
	local survivorsFolder = playersFolder and playersFolder:FindFirstChild("Survivors")
	if not survivorsFolder then
		return nil
	end

	local bestRoot = nil
	local bestDist = maxDist or math.huge
	local myChar = LocalPlayer and LocalPlayer.Character

	for _, surv in ipairs(survivorsFolder:GetChildren()) do
		if surv:IsA("Model") and surv ~= myChar then
			local hum = surv:FindFirstChildOfClass("Humanoid")
			local root = surv:FindFirstChild("HumanoidRootPart") or surv.PrimaryPart
			if root and (not hum or hum.Health > 0) then
				local d = (root.Position - fromPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestRoot = root
				end
			end
		end
	end

	return bestRoot
end

local function snapToCamera(hrp)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local _, yaw, _ = cam.CFrame:ToEulerAnglesYXZ()
	hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, yaw, 0)
end

local function snapToMouse(hrp)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local mousePos = UserInputService:GetMouseLocation()
	local unitRay = cam:ViewportPointToRay(mousePos.X, mousePos.Y)
	local lookPos = nil

	if math.abs(unitRay.Direction.Y) > 0.001 then
		local t = (hrp.Position.Y - unitRay.Origin.Y) / unitRay.Direction.Y
		if t > 0 then
			lookPos = unitRay.Origin + unitRay.Direction * t
		end
	end

	if not lookPos then
		local flatDir = Vector3.new(unitRay.Direction.X, 0, unitRay.Direction.Z)
		if flatDir.Magnitude > 0.01 then
			lookPos = hrp.Position + flatDir.Unit * 20
		end
	end

	if lookPos then
		lookPos = Vector3.new(lookPos.X, hrp.Position.Y, lookPos.Z)
		if (lookPos - hrp.Position).Magnitude > 0.1 then
			hrp.CFrame = CFrame.lookAt(hrp.Position, lookPos)
			return
		end
	end
	snapToCamera(hrp)
end

local function snapToTarget(hrp)
	if Config.snapMode == "Shift Lock" or Config.snapMode == "Camera Direction" then
		snapToCamera(hrp)
	elseif Config.snapMode == "Auto (Shift Lock / Mouse)" then
		if isShiftLockActive() then
			snapToCamera(hrp)
		else
			snapToMouse(hrp)
		end
	elseif Config.snapMode == "Mouse Direction" then
		snapToMouse(hrp)
	elseif Config.snapMode == "Nearest Survivor" then
		local targetRoot = getNearestSurvivor(hrp.Position, Config.snapRange)
		if targetRoot then
			local lookPos = Vector3.new(targetRoot.Position.X, hrp.Position.Y, targetRoot.Position.Z)
			if (lookPos - hrp.Position).Magnitude > 0.1 then
				hrp.CFrame = CFrame.lookAt(hrp.Position, lookPos)
				return
			end
		end
		snapToMouse(hrp)
	else
		snapToCamera(hrp)
	end
end

local function isSteeringActive(now)
	if Config.aimSnapOnEnd and now < snapHoldUntil then
		return true
	end
	if Config.steerDuringSkill and (now - lastSkillAt) <= (lastSkillDuration + Config.snapHoldTime) then
		return true
	end
	return false
end

local ok, lib = pcall(function()
	return loadstring(game:HttpGet("https://raw.githubusercontent.com/raphaelmaboi/ui-libraries/refs/heads/main/VoidUi/source.lua"))()
end)

if isSuperseded() then
	cleanup()
	return
end

if not ok or not lib then
	warn("[1x4utility] Failed to load Void UI")
	cleanup()
	return
end
VoidUI = lib

local Window = VoidUI:Load({
	name = "1x4utility",
	sizex = 520,
	sizey = 440,
	theme = "Default",
	folder = "1x4utility_VoidUI",
	extension = "cfg",
})

pcall(function()
	VoidUI.open = true
	if VoidUI.holder then
		VoidUI.holder.Visible = true
	end
end)

local SpinTab = Window:Tab("Spin & Skill")

local SpinCtrl = SpinTab:Section({
	name = "Spin Controls",
	side = "left",
})

SpinCtrl:Toggle({
	name = "Enable Spin Trick",
	default = Config.enabled,
	flag = "spinEnabled",
	callback = function(v)
		Config.enabled = v
		if not v then
			manualSpinning = false
			manualSpinUntil = math.huge
			autoSpinUntil = 0
			snapHoldUntil = 0
		end
	end,
})

SpinCtrl:Toggle({
	name = "Only Run on 1x1x1x1",
	default = Config.only1x4,
	flag = "spinOnly1x4",
	callback = function(v)
		Config.only1x4 = v
		if v and not isPlaying1x4() then
			manualSpinning = false
			autoSpinUntil = 0
			snapHoldUntil = 0
		end
	end,
})

SpinCtrl:Toggle({
	name = "Only Spin X During Skill",
	default = Config.onlySpinXDuringSkill,
	flag = "spinOnlyXDuringSkill",
	callback = function(v)
		Config.onlySpinXDuringSkill = v
	end,
})

SpinCtrl:Toggle({
	name = "Auto-Stop X on Skill End",
	default = Config.autoStopManualSpin,
	flag = "spinAutoStopX",
	callback = function(v)
		Config.autoStopManualSpin = v
	end,
})

SpinCtrl:Toggle({
	name = "Steer Aim During Q/E/R/T",
	default = Config.steerDuringSkill,
	flag = "spinSteerSkill",
	callback = function(v)
		Config.steerDuringSkill = v
	end,
})

SpinCtrl:Toggle({
	name = "Aim Snap After Spin",
	default = Config.aimSnapOnEnd,
	flag = "spinAimSnap",
	callback = function(v)
		Config.aimSnapOnEnd = v
	end,
})

SpinCtrl:Dropdown({
	name = "Aim Snap Direction",
	content = {
		"Shift Lock",
		"Auto (Shift Lock / Mouse)",
		"Mouse Direction",
		"Nearest Survivor",
		"Camera Direction",
	},
	default = Config.snapMode,
	flag = "spinSnapMode",
	callback = function(v)
		Config.snapMode = v
	end,
})

SpinCtrl:Dropdown({
	name = "Spin Mode",
	content = { "No Spin", "Smooth Spin", "Random Jitter" },
	default = Config.spinMode,
	flag = "spinMode",
	callback = function(v)
		Config.spinMode = v
		if v == "No Spin" then
			manualSpinning = false
			autoSpinUntil = 0
		end
	end,
})

SpinCtrl:Keybind({
	name = "Hold Manual Spin Key",
	default = Config.manualKey,
	flag = "spinManualKey",
	callback = function(key)
		if typeof(key) == "EnumItem" then
			Config.manualKey = key
		end
	end,
})

local AutoSkill = SpinTab:Section({
	name = "Auto Spin Per Skill",
	side = "right",
})

AutoSkill:Toggle({
	name = "Auto Spin Q (Mass Inf.)",
	default = Config.autoSpinQ,
	flag = "spinAutoQ",
	callback = function(v)
		Config.autoSpinQ = v
	end,
})

AutoSkill:Toggle({
	name = "Auto Spin E (Entangle)",
	default = Config.autoSpinE,
	flag = "spinAutoE",
	callback = function(v)
		Config.autoSpinE = v
	end,
})

AutoSkill:Toggle({
	name = "Auto Spin R (Unstable Eye)",
	default = Config.autoSpinR,
	flag = "spinAutoR",
	callback = function(v)
		Config.autoSpinR = v
	end,
})

AutoSkill:Toggle({
	name = "Auto Spin T (Rejuvenate)",
	default = Config.autoSpinT,
	flag = "spinAutoT",
	callback = function(v)
		Config.autoSpinT = v
	end,
})

AutoSkill:Label("Toggle Menu: [RightShift]")

AutoSkill:Button({
	name = "Unload Menu",
	callback = function()
		cleanup()
	end,
})

local TuningTab = Window:Tab("Settings")

local SkillTimes = TuningTab:Section({
	name = "Skill Wind-up Durations",
	side = "left",
})

SkillTimes:Slider({
	name = "Q Duration (Mass Inf.)",
	min = 0.2,
	max = 2.5,
	float = 0.05,
	default = Config.spinDurationQ,
	text = "[value]s",
	flag = "spinDurationQ",
	callback = function(v)
		Config.spinDurationQ = v
	end,
})

SkillTimes:Slider({
	name = "E Duration (Entangle)",
	min = 0.2,
	max = 2.5,
	float = 0.05,
	default = Config.spinDurationE,
	text = "[value]s",
	flag = "spinDurationE",
	callback = function(v)
		Config.spinDurationE = v
	end,
})

SkillTimes:Slider({
	name = "R Duration (Unstable Eye)",
	min = 0.2,
	max = 2.5,
	float = 0.05,
	default = Config.spinDurationR,
	text = "[value]s",
	flag = "spinDurationR",
	callback = function(v)
		Config.spinDurationR = v
	end,
})

SkillTimes:Slider({
	name = "T Duration (Rejuvenate)",
	min = 0.2,
	max = 2.5,
	float = 0.05,
	default = Config.spinDurationT,
	text = "[value]s",
	flag = "spinDurationT",
	callback = function(v)
		Config.spinDurationT = v
	end,
})

local SpinTuning = TuningTab:Section({
	name = "Speed & Aim Snap",
	side = "right",
})

SpinTuning:Slider({
	name = "Spin Speed",
	min = 1,
	max = 120,
	float = 1,
	default = Config.spinSpeed,
	text = "[value] deg",
	flag = "spinSpeed",
	callback = function(v)
		Config.spinSpeed = v
	end,
})

SpinTuning:Slider({
	name = "Snap Hold Duration",
	min = 0.05,
	max = 0.8,
	float = 0.05,
	default = Config.snapHoldTime,
	text = "[value]s",
	flag = "spinSnapHold",
	callback = function(v)
		Config.snapHoldTime = v
	end,
})

SpinTuning:Slider({
	name = "Snap Range (Survivor)",
	min = 20,
	max = 200,
	float = 5,
	default = Config.snapRange,
	text = "[value] studs",
	flag = "spinSnapRange",
	callback = function(v)
		Config.snapRange = v
	end,
})

if LocalPlayer.Character then
	attachAnimatorWatcher(LocalPlayer.Character)
end
table.insert(Connections, LocalPlayer.CharacterAdded:Connect(function(char)
	attachAnimatorWatcher(char)
end))

table.insert(Connections, RunService.RenderStepped:Connect(function(dt)
	if isSuperseded() then
		cleanup()
		return
	end

	local hrp, hum = getRootAndHum()
	if not hrp or not hum or hum.Health <= 0 or not isPlaying1x4() then
		if wasSpinning then
			wasSpinning = false
			if hum then
				hum.AutoRotate = true
			end
		end
		snapHoldUntil = 0
		return
	end

	local now = os.clock()
	local spinAllowed = Config.enabled and Config.spinMode ~= "No Spin"
	local skillActive = (now - lastSkillAt) <= lastSkillDuration
	local manualAllowed = manualSpinning and (not Config.onlySpinXDuringSkill or skillActive)
	local manualActive = manualAllowed and (not Config.autoStopManualSpin or now < manualSpinUntil)
	local shouldSpin = spinAllowed and (manualActive or (now < autoSpinUntil))

	if shouldSpin then
		wasSpinning = true
		snapHoldUntil = 0
		hum.AutoRotate = false

		if Config.spinMode == "Random Jitter" then
			currentAngle = math.random() * 360
		else
			currentAngle = (currentAngle + Config.spinSpeed * (dt * 60)) % 360
		end

		local pos = hrp.Position
		hrp.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(currentAngle), 0)
	elseif wasSpinning then
		wasSpinning = false
		hum.AutoRotate = true
		if Config.aimSnapOnEnd then
			snapHoldUntil = now + Config.snapHoldTime
			snapToTarget(hrp)
		end
	elseif Config.enabled and isSteeringActive(now) then
		snapToTarget(hrp)
	end
end))

table.insert(Connections, RunService.Heartbeat:Connect(function()
	if isSuperseded() then
		cleanup()
		return
	end
	if not Config.enabled or not isPlaying1x4() then
		return
	end
	local now = os.clock()
	if not wasSpinning and isSteeringActive(now) then
		local hrp, hum = getRootAndHum()
		if hrp and hum and hum.Health > 0 then
			snapToTarget(hrp)
		end
	end
end))

table.insert(Connections, UserInputService.InputBegan:Connect(function(input, gp)
	if isSuperseded() then
		cleanup()
		return
	end

	if input.KeyCode == Enum.KeyCode.RightShift then
		if VoidUI and type(VoidUI.Close) == "function" then
			pcall(function()
				VoidUI:Close()
			end)
		end
		return
	end

	if gp or not Config.enabled or not isPlaying1x4() then
		return
	end

	local now = os.clock()
	if input.KeyCode == Config.manualKey then
		local skillActive = (now - lastSkillAt) <= lastSkillDuration
		if Config.onlySpinXDuringSkill and not skillActive then
			return
		end
		manualSpinning = true
		if Config.autoStopManualSpin and skillActive then
			manualSpinUntil = lastSkillAt + lastSkillDuration
		else
			manualSpinUntil = math.huge
		end
	end
end))

table.insert(Connections, UserInputService.InputEnded:Connect(function(input)
	if isSuperseded() then
		cleanup()
		return
	end
	if input.KeyCode == Config.manualKey then
		manualSpinning = false
		manualSpinUntil = math.huge
	end
end))

print("[1x4utility] Void UI ready (Token #" .. myToken .. ", [RightShift] to toggle menu)")
