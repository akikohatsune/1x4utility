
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

local CONFIG_FOLDER = "1x4utility_VoidUI"
local CONFIG_EXT = "cfg"
local AUTOLOAD_FILE = CONFIG_FOLDER .. "/autoload.txt"

local Config = {
	enabled = true,
	only1x4 = true,
	onlySpinXDuringSkill = false,
	autoStopManualSpin = true,
	aimSnapOnEnd = true,
	steerDuringQE = true,
	autoSpinQ = false,
	autoSpinE = false,
	autoSpinR = false,
	autoSpinT = false,
	snapMode = "Shift Lock",
	spinMode = "Smooth Spin",
	manualKey = Enum.KeyCode.X,
	Skills = {
		Q = { duration = 1.35, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		E = { duration = 0.60, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		R = { duration = 1.00, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		T = { duration = 1.50, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		Manual = { delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
	},
}

local Connections = {}
local AnimConnections = {}
local Unloaded = false
local VoidUI = nil
local manualSpinning = false
local manualSpinStart = 0
local manualSpinUntil = math.huge
local manualUsingSkill = false
local lastSkillAt = -100
local lastSkillCode = "Q"
local lastSkillDuration = Config.Skills.Q.duration
local pendingReleases = {}
local autoSpinStart = 0
local autoSpinUntil = 0
local snapHoldUntil = 0
local wasSpinning = false
local wasSteering = false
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
	manualSpinStart = 0
	manualSpinUntil = math.huge
	manualUsingSkill = false
	autoSpinStart = 0
	autoSpinUntil = 0
	snapHoldUntil = 0
	table.clear(pendingReleases)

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

local function isAutoSpinEnabled(skillCode)
	if skillCode == "Q" then
		return Config.autoSpinQ
	elseif skillCode == "E" then
		return Config.autoSpinE
	elseif skillCode == "R" then
		return Config.autoSpinR
	elseif skillCode == "T" then
		return Config.autoSpinT
	end
	return false
end

local function getActiveProfile(now)
	if (now - lastSkillAt) <= (lastSkillDuration + 0.8) then
		return Config.Skills[lastSkillCode] or Config.Skills.Manual
	end
	if manualSpinning and not manualUsingSkill then
		return Config.Skills.Manual
	end
	return Config.Skills[lastSkillCode] or Config.Skills.Manual
end

local function getActiveReleaseWindow(now)
	for i = #pendingReleases, 1, -1 do
		local w = pendingReleases[i]
		if now > w.stop then
			table.remove(pendingReleases, i)
		elseif now >= w.start then
			return w
		end
	end
	return nil
end

local function onActualSkillCast(skillCode)
	if not Config.enabled or not isPlaying1x4() then
		return
	end
	local skillCfg = Config.Skills[skillCode]
	if not skillCfg then
		return
	end

	local now = os.clock()
	local dur = skillCfg.duration
	local delaySec = (skillCfg.delayMs or 0) / 1000
	lastSkillAt = now
	lastSkillCode = skillCode
	lastSkillDuration = dur

	if skillCode == "Q" or skillCode == "E" then
		table.insert(pendingReleases, {
			start = now + dur,
			stop = now + dur + skillCfg.snapHold,
			range = skillCfg.snapRange,
		})
	end

	if manualSpinning then
		manualUsingSkill = true
		manualSpinStart = math.max(manualSpinStart, now + delaySec)
		if Config.autoStopManualSpin then
			manualSpinUntil = now + dur
		end
	end

	if isAutoSpinEnabled(skillCode) then
		autoSpinStart = now + delaySec
		autoSpinUntil = now + dur
	else
		autoSpinStart = 0
		autoSpinUntil = 0
	end
end

local function attachAnimatorWatcher(char)
	for _, conn in ipairs(AnimConnections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(AnimConnections)
	table.clear(pendingReleases)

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

local function snapToTarget(hrp, rangeOverride)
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
		local range = rangeOverride or Config.Skills.Manual.snapRange
		local targetRoot = getNearestSurvivor(hrp.Position, range)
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
	if Config.steerDuringQE and (lastSkillCode == "Q" or lastSkillCode == "E") then
		local skillCfg = Config.Skills[lastSkillCode]
		local hold = skillCfg and skillCfg.snapHold or 0.35
		if (now - lastSkillAt) <= (lastSkillDuration + hold) then
			return true
		end
	end
	return false
end

local function getSavedConfigs()
	local list = {}
	local placeFolder = string.format("%s//%s", CONFIG_FOLDER, tostring(game.PlaceId))
	if isfolder and isfolder(placeFolder) and listfiles then
		local okFiles, files = pcall(listfiles, placeFolder)
		if okFiles and type(files) == "table" then
			local pattern = "%." .. CONFIG_EXT .. "$"
			for _, path in ipairs(files) do
				local fname = tostring(path):match("([^/\\]+)$")
				if fname and fname:match(pattern) then
					table.insert(list, (fname:gsub(pattern, "")))
				end
			end
		end
	end
	table.sort(list)
	return list
end

local function getRememberedAutoLoad()
	if isfile and isfile(AUTOLOAD_FILE) and readfile then
		local okRead, content = pcall(readfile, AUTOLOAD_FILE)
		if okRead and type(content) == "string" then
			local trimmed = content:match("^%s*(.-)%s*$")
			if trimmed and #trimmed > 0 then
				return trimmed
			end
		end
	end
	return nil
end

local function setRememberedAutoLoad(name)
	if isfolder and makefolder and not isfolder(CONFIG_FOLDER) then
		pcall(makefolder, CONFIG_FOLDER)
	end
	if name and #name > 0 then
		if writefile then
			pcall(writefile, AUTOLOAD_FILE, name)
		end
	else
		if isfile and isfile(AUTOLOAD_FILE) and delfile then
			pcall(delfile, AUTOLOAD_FILE)
		end
	end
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
	sizex = 540,
	sizey = 440,
	theme = "Default",
	folder = CONFIG_FOLDER,
	extension = CONFIG_EXT,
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
			manualSpinStart = 0
			manualSpinUntil = math.huge
			autoSpinStart = 0
			autoSpinUntil = 0
			snapHoldUntil = 0
			table.clear(pendingReleases)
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
			manualSpinStart = 0
			autoSpinStart = 0
			autoSpinUntil = 0
			snapHoldUntil = 0
			table.clear(pendingReleases)
		end
	end,
})

SpinCtrl:Toggle({
	name = "Q/E Follow Shift Lock",
	default = Config.steerDuringQE,
	flag = "spinSteerQE",
	callback = function(v)
		Config.steerDuringQE = v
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

local function buildSkillTab(tabTitle, skillCode, fullName)
	local cfg = Config.Skills[skillCode]
	local tab = Window:Tab(tabTitle)

	local left = tab:Section({
		name = fullName .. " Timing",
		side = "left",
	})

	left:Slider({
		name = skillCode .. " Wind-up Duration",
		min = 0.2,
		max = 2.5,
		float = 0.05,
		default = cfg.duration,
		text = "[value]s",
		flag = "dur_" .. skillCode,
		callback = function(v)
			cfg.duration = v
		end,
	})

	left:Slider({
		name = skillCode .. " Start Delay",
		min = 0,
		max = 1500,
		float = 10,
		default = cfg.delayMs,
		text = "[value] ms",
		flag = "delay_" .. skillCode,
		callback = function(v)
			cfg.delayMs = v
		end,
	})

	local right = tab:Section({
		name = fullName .. " Speed & Snap",
		side = "right",
	})

	right:Slider({
		name = skillCode .. " Spin Speed",
		min = 1,
		max = 120,
		float = 1,
		default = cfg.speed,
		text = "[value] deg",
		flag = "speed_" .. skillCode,
		callback = function(v)
			cfg.speed = v
		end,
	})

	right:Slider({
		name = skillCode .. " Snap Hold Duration",
		min = 0.05,
		max = 0.8,
		float = 0.05,
		default = cfg.snapHold,
		text = "[value]s",
		flag = "hold_" .. skillCode,
		callback = function(v)
			cfg.snapHold = v
		end,
	})

	right:Slider({
		name = skillCode .. " Snap Range (Survivor)",
		min = 20,
		max = 200,
		float = 5,
		default = cfg.snapRange,
		text = "[value] studs",
		flag = "range_" .. skillCode,
		callback = function(v)
			cfg.snapRange = v
		end,
	})
end

buildSkillTab("Q", "Q", "Mass Infection")
buildSkillTab("E", "E", "Entanglement")
buildSkillTab("R", "R", "Unstable Eye")
buildSkillTab("T", "T", "Rejuvenate")

local ManualTab = Window:Tab("Manual X")

local manLeft = ManualTab:Section({
	name = "Manual Spin Timing",
	side = "left",
})

manLeft:Slider({
	name = "X Start Delay (No Skill)",
	min = 0,
	max = 1000,
	float = 10,
	default = Config.Skills.Manual.delayMs,
	text = "[value] ms",
	flag = "delay_Manual",
	callback = function(v)
		Config.Skills.Manual.delayMs = v
	end,
})

local manRight = ManualTab:Section({
	name = "Manual X Speed & Snap",
	side = "right",
})

manRight:Slider({
	name = "X Spin Speed",
	min = 1,
	max = 120,
	float = 1,
	default = Config.Skills.Manual.speed,
	text = "[value] deg",
	flag = "speed_Manual",
	callback = function(v)
		Config.Skills.Manual.speed = v
	end,
})

manRight:Slider({
	name = "X Snap Hold Duration",
	min = 0.05,
	max = 0.8,
	float = 0.05,
	default = Config.Skills.Manual.snapHold,
	text = "[value]s",
	flag = "hold_Manual",
	callback = function(v)
		Config.Skills.Manual.snapHold = v
	end,
})

manRight:Slider({
	name = "X Snap Range (Survivor)",
	min = 20,
	max = 200,
	float = 5,
	default = Config.Skills.Manual.snapRange,
	text = "[value] studs",
	flag = "range_Manual",
	callback = function(v)
		Config.Skills.Manual.snapRange = v
	end,
})

local ConfigTab = Window:Tab("Configs")

local cfgLeft = ConfigTab:Section({
	name = "Config Manager",
	side = "left",
})

local typedConfigName = ""
local selectedConfigName = ""

cfgLeft:Label("Config Name")
local nameBox = cfgLeft:Box({
	default = "",
	placeholder = "Enter config name...",
	flag = "cfg_name_box",
	callback = function(text)
		typedConfigName = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	end,
})

local cfgDropdown = cfgLeft:Dropdown({
	name = "Saved Configs",
	content = getSavedConfigs(),
	flag = "cfg_selected_list",
	callback = function(val)
		selectedConfigName = tostring(val or "")
	end,
})

pcall(function()
	VoidUI:ConfigIgnore("cfg_name_box")
	VoidUI:ConfigIgnore("cfg_selected_list")
end)

local function resolveTargetConfig()
	if typedConfigName ~= "" then
		return (typedConfigName:gsub("%s+", "_"))
	end
	if selectedConfigName ~= "" then
		return selectedConfigName
	end
	return nil
end

local function refreshConfigList()
	local list = getSavedConfigs()
	pcall(function()
		cfgDropdown:Refresh(list)
	end)
	return list
end

local cfgRight = ConfigTab:Section({
	name = "AutoConfig Load",
	side = "right",
})

local autoLoadLabel = cfgRight:Label("AutoLoad: None")
local statusLabel = cfgRight:Label("Status: Ready")

local function updateAutoLoadDisplay(name)
	if name and #name > 0 then
		pcall(function()
			autoLoadLabel:Set("AutoLoad: " .. name)
		end)
	else
		pcall(function()
			autoLoadLabel:Set("AutoLoad: None")
		end)
	end
end

cfgLeft:Button({
	name = "Save Config",
	callback = function()
		local target = resolveTargetConfig()
		if not target or #target < 2 then
			pcall(function() statusLabel:Set("Status: Name >= 2 chars") end)
			return
		end
		VoidUI:SaveConfig(target)
		selectedConfigName = target
		refreshConfigList()
		pcall(function()
			cfgDropdown:Set(target)
			statusLabel:Set("Status: Saved " .. target)
		end)
	end,
})

cfgLeft:Button({
	name = "Load Config",
	callback = function()
		local target = resolveTargetConfig()
		if not target then
			pcall(function() statusLabel:Set("Status: Select a config") end)
			return
		end
		VoidUI:LoadConfig(target)
		pcall(function() statusLabel:Set("Status: Loaded " .. target) end)
	end,
})

cfgLeft:Button({
	name = "Delete Config",
	callback = function()
		local target = resolveTargetConfig()
		if not target then
			pcall(function() statusLabel:Set("Status: Select a config") end)
			return
		end
		VoidUI:DeleteConfig(target)
		if getRememberedAutoLoad() == target then
			setRememberedAutoLoad(nil)
			updateAutoLoadDisplay(nil)
		end
		if selectedConfigName == target then
			selectedConfigName = ""
		end
		refreshConfigList()
		pcall(function() statusLabel:Set("Status: Deleted " .. target) end)
	end,
})

cfgLeft:Button({
	name = "Refresh List",
	callback = function()
		refreshConfigList()
		pcall(function() statusLabel:Set("Status: Refreshed") end)
	end,
})

cfgRight:Button({
	name = "Set AutoLoad (Remember 1)",
	callback = function()
		local target = resolveTargetConfig()
		if not target or #target < 2 then
			pcall(function() statusLabel:Set("Status: Select/save config first") end)
			return
		end
		local placeFile = string.format("%s//%s//%s.%s", CONFIG_FOLDER, tostring(game.PlaceId), target, CONFIG_EXT)
		if isfile and not isfile(placeFile) then
			VoidUI:SaveConfig(target)
			refreshConfigList()
		end
		setRememberedAutoLoad(target)
		updateAutoLoadDisplay(target)
		pcall(function() statusLabel:Set("Status: AutoLoad -> " .. target) end)
	end,
})

cfgRight:Button({
	name = "Clear AutoLoad",
	callback = function()
		setRememberedAutoLoad(nil)
		updateAutoLoadDisplay(nil)
		pcall(function() statusLabel:Set("Status: AutoLoad cleared") end)
	end,
})

do
	local remembered = getRememberedAutoLoad()
	if remembered then
		local placeFile = string.format("%s//%s//%s.%s", CONFIG_FOLDER, tostring(game.PlaceId), remembered, CONFIG_EXT)
		if isfile and isfile(placeFile) then
			pcall(function()
				VoidUI:LoadConfig(remembered)
			end)
			selectedConfigName = remembered
			pcall(function()
				cfgDropdown:Set(remembered)
			end)
			updateAutoLoadDisplay(remembered)
			pcall(function() statusLabel:Set("Status: AutoLoaded " .. remembered) end)
			print("[1x4utility] AutoLoaded config:", remembered)
		else
			setRememberedAutoLoad(nil)
			updateAutoLoadDisplay(nil)
		end
	else
		updateAutoLoadDisplay(nil)
	end
end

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
		if wasSpinning or wasSteering then
			wasSpinning = false
			wasSteering = false
			if hum then
				hum.AutoRotate = true
			end
		end
		snapHoldUntil = 0
		return
	end

	local now = os.clock()

	local relWin = Config.enabled and Config.aimSnapOnEnd and getActiveReleaseWindow(now)
	if relWin then
		wasSpinning = false
		wasSteering = true
		hum.AutoRotate = false
		snapToTarget(hrp, relWin.range)
		return
	end

	local profile = getActiveProfile(now)
	local spinAllowed = Config.enabled and Config.spinMode ~= "No Spin"
	local skillActive = (now - lastSkillAt) <= lastSkillDuration
	local manualAllowed = manualSpinning and (not Config.onlySpinXDuringSkill or skillActive)
	local manualActive = manualAllowed and (now >= manualSpinStart) and (not Config.autoStopManualSpin or now < manualSpinUntil)
	local autoActive = (now >= autoSpinStart) and (now < autoSpinUntil)
	local shouldSpin = spinAllowed and (manualActive or autoActive)

	if shouldSpin then
		wasSpinning = true
		wasSteering = false
		snapHoldUntil = 0
		hum.AutoRotate = false

		if Config.spinMode == "Random Jitter" then
			currentAngle = math.random() * 360
		else
			currentAngle = (currentAngle + profile.speed * (dt * 60)) % 360
		end

		local pos = hrp.Position
		hrp.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(currentAngle), 0)
	elseif wasSpinning then
		wasSpinning = false
		if Config.aimSnapOnEnd then
			snapHoldUntil = now + profile.snapHold
			wasSteering = true
			hum.AutoRotate = false
			snapToTarget(hrp, profile.snapRange)
		else
			hum.AutoRotate = true
		end
	elseif Config.enabled and isSteeringActive(now) then
		wasSteering = true
		hum.AutoRotate = false
		snapToTarget(hrp, profile.snapRange)
	elseif wasSteering then
		wasSteering = false
		hum.AutoRotate = true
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
	local hrp, hum = getRootAndHum()
	if not hrp or not hum or hum.Health <= 0 then
		return
	end
	local relWin = Config.aimSnapOnEnd and getActiveReleaseWindow(now)
	if relWin then
		snapToTarget(hrp, relWin.range)
	elseif not wasSpinning and isSteeringActive(now) then
		local profile = getActiveProfile(now)
		snapToTarget(hrp, profile.snapRange)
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
		manualUsingSkill = skillActive
		if skillActive then
			local skillCfg = Config.Skills[lastSkillCode]
			local delayMs = skillCfg and skillCfg.delayMs or 0
			manualSpinStart = lastSkillAt + (delayMs / 1000)
			if Config.autoStopManualSpin then
				manualSpinUntil = lastSkillAt + lastSkillDuration
			else
				manualSpinUntil = math.huge
			end
		else
			manualSpinStart = now + ((Config.Skills.Manual.delayMs or 0) / 1000)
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
		manualUsingSkill = false
		manualSpinStart = 0
		manualSpinUntil = math.huge
	end
end))

print("[1x4utility] Void UI ready (Token #" .. myToken .. ", [RightShift] to toggle menu)")
