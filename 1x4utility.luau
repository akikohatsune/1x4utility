
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer

local genv = (getgenv and getgenv()) or _G
local myToken = (tonumber(genv.__spin1x4Token) or 0) + 1
genv.__spin1x4Token = myToken

if type(genv.__spin1x4Cleanup) == "function" then
	pcall(genv.__spin1x4Cleanup)
end

local CONFIG_FOLDER = "1x4utility_CrimUI/"
local EXPORT_FOLDER = CONFIG_FOLDER .. "exports/"
local CONFIG_EXT = "txt"
local AUTOLOAD_FILE = CONFIG_FOLDER .. "autoload.txt"
local DEFAULT_OFFSET_URL = "https://raw.githubusercontent.com/akikohatsune/1x4utility/refs/heads/main/defaultoffset.json"
local BG_IMAGE_URL = "https://raw.githubusercontent.com/akikohatsune/1x4utility/refs/heads/main/flan.png"
local BG_IMAGE_FILE = CONFIG_FOLDER .. "flan.png"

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
		Q = { duration = 1.50, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		E = { duration = 0.75, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		R = { duration = 1.00, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		T = { duration = 1.50, delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
		Manual = { delayMs = 0, speed = 55, snapHold = 0.35, snapRange = 100 },
	},
}

local Connections = {}
local AnimConnections = {}
local Unloaded = false
local CrimWindow = nil
local CrimGui = nil
local SkillDurationSliders = {}
local UIControls = {
	Toggles = {},
	Dropdowns = {},
	Sliders = {},
}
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

local function extractWindupSeconds(text)
	if type(text) ~= "string" then
		return nil
	end
	local val = text:match("[Ww]indup%s*:%s*(%d+%.?%d*)%s*s")
		or text:match("[Ww]indup%s+of%s+(%d+%.?%d*)%s*s")
		or text:match("(%d+%.?%d*)%s*s%s+[Ww]indup")
	return tonumber(val)
end

local function readGame1x4Windups()
	local result = {
		ok = false,
		Slash = nil,
		Q = nil,
		E = nil,
		R = nil,
		T = nil,
		err = nil,
	}

	local okRead, errMsg = pcall(function()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local killers = assets and assets:FindFirstChild("Killers")
		local k1x4 = killers and killers:FindFirstChild("1x1x1x1")
		local cfgMod = k1x4 and k1x4:FindFirstChild("Config")
		if not cfgMod or not cfgMod:IsA("ModuleScript") then
			error("1x1x1x1 Config not found")
		end

		local cfg = require(cfgMod)
		if type(cfg) ~= "table" then
			error("Invalid Config table")
		end

		if type(cfg.SlashWindup) == "number" then
			result.Slash = cfg.SlashWindup
		end

		if type(cfg.Information) == "table" then
			for _, entry in ipairs(cfg.Information) do
				if type(entry) == "table" and type(entry.Header) == "string" then
					local header = entry.Header:upper()
					local parsed = extractWindupSeconds(entry.Text)
					if header:find("SLASH") and not result.Slash then
						result.Slash = parsed
					elseif header:find("MASS INFECTION") then
						result.Q = parsed
					elseif header:find("ENTANGLEMENT") then
						result.E = parsed
					elseif header:find("UNSTABLE EYE") then
						result.R = parsed
					elseif header:find("REJUVENATE") then
						result.T = parsed
					end
				end
			end
		end

		result.ok = true
	end)

	if not okRead then
		result.err = tostring(errMsg)
	end
	return result
end

local function serializeConfigTable()
	local skillsCopy = {}
	for k, v in pairs(Config.Skills) do
		skillsCopy[k] = {
			duration = v.duration,
			delayMs = v.delayMs,
			speed = v.speed,
			snapHold = v.snapHold,
			snapRange = v.snapRange,
		}
	end
	return {
		enabled = Config.enabled,
		only1x4 = Config.only1x4,
		onlySpinXDuringSkill = Config.onlySpinXDuringSkill,
		autoStopManualSpin = Config.autoStopManualSpin,
		aimSnapOnEnd = Config.aimSnapOnEnd,
		steerDuringQE = Config.steerDuringQE,
		autoSpinQ = Config.autoSpinQ,
		autoSpinE = Config.autoSpinE,
		autoSpinR = Config.autoSpinR,
		autoSpinT = Config.autoSpinT,
		snapMode = Config.snapMode,
		spinMode = Config.spinMode,
		manualKey = typeof(Config.manualKey) == "EnumItem" and Config.manualKey.Name or "X",
		Skills = skillsCopy,
	}
end

local function applyImportedConfig(data)
	if type(data) ~= "table" then
		return false
	end
	local boolKeys = {
		"enabled",
		"only1x4",
		"onlySpinXDuringSkill",
		"autoStopManualSpin",
		"aimSnapOnEnd",
		"steerDuringQE",
		"autoSpinQ",
		"autoSpinE",
		"autoSpinR",
		"autoSpinT",
	}
	for _, k in ipairs(boolKeys) do
		if type(data[k]) == "boolean" then
			Config[k] = data[k]
		end
	end
	if type(data.snapMode) == "string" then
		Config.snapMode = data.snapMode
	end
	if type(data.spinMode) == "string" then
		Config.spinMode = data.spinMode
	end
	if type(data.manualKey) == "string" then
		local kc = Enum.KeyCode[data.manualKey]
		if kc then
			Config.manualKey = kc
		end
	end
	if type(data.Skills) == "table" then
		for code, skillData in pairs(data.Skills) do
			if Config.Skills[code] and type(skillData) == "table" then
				for field, val in pairs(skillData) do
					if type(val) == "number" then
						Config.Skills[code][field] = val
					end
				end
			end
		end
	end
	return true
end

local function applyBackgroundImage(gui)
	if not gui then
		return
	end
	local getAsset = getcustomasset or getsynasset
	if not getAsset then
		return
	end
	task.spawn(function()
		if isfolder and makefolder and not isfolder(CONFIG_FOLDER) then
			pcall(makefolder, CONFIG_FOLDER)
		end
		if (not isfile or not isfile(BG_IMAGE_FILE)) and writefile then
			local okImg, bytes = pcall(function()
				return game:HttpGet(BG_IMAGE_URL)
			end)
			if okImg and type(bytes) == "string" and #bytes > 0 then
				pcall(writefile, BG_IMAGE_FILE, bytes)
			end
		end
		if isfile and isfile(BG_IMAGE_FILE) then
			local okAsset, assetId = pcall(getAsset, BG_IMAGE_FILE)
			if okAsset and assetId and gui.Parent then
				local mainFrame = gui:FindFirstChild("Main")
				if mainFrame and (mainFrame:IsA("ImageButton") or mainFrame:IsA("ImageLabel")) then
					mainFrame.BackgroundColor3 = Color3.fromRGB(15, 15, 15)
					mainFrame.Image = assetId
					mainFrame.ScaleType = Enum.ScaleType.Crop
					mainFrame.ImageColor3 = Color3.fromRGB(150, 150, 165)
					mainFrame.ImageTransparency = 0.75

					for _, d in ipairs(mainFrame:GetDescendants()) do
						if d:IsA("Frame") and (d.Name == "Border" or d.Name == "Container") then
							if d.BackgroundTransparency < 0.35 then
								d.BackgroundTransparency = 0.35
							end
						end
					end
				end
			end
		end
	end)
end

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

	if CrimGui then
		pcall(function()
			CrimGui:Destroy()
		end)
	end
	CrimGui = nil
	CrimWindow = nil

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
	if isfolder and isfolder(CONFIG_FOLDER) and listfiles then
		local okFiles, files = pcall(listfiles, CONFIG_FOLDER)
		if okFiles and type(files) == "table" then
			local pattern = "%." .. CONFIG_EXT .. "$"
			for _, path in ipairs(files) do
				local fname = tostring(path):match("([^/\\]+)$")
				if fname and fname ~= "autoload.txt" and fname:match(pattern) then
					table.insert(list, (fname:gsub(pattern, "")))
				end
			end
		end
	end
	table.sort(list)
	if #list == 0 then
		table.insert(list, "None")
	end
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

local ok, library = pcall(function()
	return loadstring(game:HttpGet("https://raw.githubusercontent.com/ImInsane-1337/Roblox-UI/main/Criminality%20Lib/Criminality%20Lib%20Source.lua"))()
end)

if isSuperseded() then
	cleanup()
	return
end

if not ok or not library then
	warn("[1x4utility] Failed to load Criminality Lib")
	cleanup()
	return
end

local existingGuis = {}
for _, child in ipairs(CoreGui:GetChildren()) do
	existingGuis[child] = true
end

local prevInputConns = {}
if getconnections then
	pcall(function()
		for _, c in ipairs(getconnections(UserInputService.InputBegan)) do
			prevInputConns[c] = true
		end
	end)
end

local Window = library.new("1x4utility", CONFIG_FOLDER)
CrimWindow = Window

if getconnections then
	pcall(function()
		for _, c in ipairs(getconnections(UserInputService.InputBegan)) do
			if not prevInputConns[c] then
				c:Disable()
			end
		end
	end)
end

for _, child in ipairs(CoreGui:GetChildren()) do
	if not existingGuis[child] and child:IsA("ScreenGui") then
		CrimGui = child
		break
	end
end

if CrimGui then
	local fakeCursor = CrimGui:FindFirstChild("Cursor")
	if fakeCursor and fakeCursor:IsA("GuiObject") then
		fakeCursor.Visible = false
	end
end

local function createDisplayButton(sector, initialText, onClick)
	local btnInst = nil
	local existingBtns = {}
	if CrimGui then
		for _, d in ipairs(CrimGui:GetDescendants()) do
			if d:IsA("TextButton") then
				existingBtns[d] = true
			end
		end
	end
	sector.element("Button", initialText, nil, function()
		if onClick then
			onClick()
		end
	end)
	if CrimGui then
		for _, d in ipairs(CrimGui:GetDescendants()) do
			if d:IsA("TextButton") and not existingBtns[d] and d.Text == initialText then
				btnInst = d
				break
			end
		end
	end
	return {
		Set = function(_, newText)
			if btnInst and btnInst.Parent then
				btnInst.Text = tostring(newText)
			end
		end,
	}
end

local function createEditableSlider(sector, labelText, minVal, maxVal, defVal, callback)
	local existingSliders = {}
	if CrimGui then
		for _, d in ipairs(CrimGui:GetDescendants()) do
			if d:IsA("Frame") and d.Name == "Slider" then
				existingSliders[d] = true
			end
		end
	end

	local elem = sector.element("Slider", labelText, {
		default = { min = minVal, max = maxVal, default = defVal },
	}, callback)

	if CrimGui then
		local sliderFrame = nil
		for _, d in ipairs(CrimGui:GetDescendants()) do
			if d:IsA("Frame") and d.Name == "Slider" and not existingSliders[d] then
				local st = d:FindFirstChild("SliderText")
				if st and st.Text == labelText then
					sliderFrame = d
					break
				end
			end
		end

		if sliderFrame then
			local sv = sliderFrame:FindFirstChild("SliderValue")
			if sv and sv:IsA("TextLabel") then
				sv.Visible = false
				local box = Instance.new("TextBox")
				box.Name = "SliderValueInput"
				box.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
				box.BackgroundTransparency = 0.4
				box.BorderColor3 = Color3.fromRGB(45, 45, 45)
				box.BorderSizePixel = 1
				box.Position = UDim2.new(0, 205, 0, 2)
				box.Size = UDim2.new(0, 64, 0, 15)
				box.Font = Enum.Font.Ubuntu
				box.Text = tostring(sv.Text)
				box.TextColor3 = Color3.fromRGB(200, 200, 200)
				box.TextSize = 13
				box.TextXAlignment = Enum.TextXAlignment.Right
				box.ClearTextOnFocus = false
				box.ZIndex = sv.ZIndex + 1
				box.Parent = sliderFrame

				sv:GetPropertyChangedSignal("Text"):Connect(function()
					if not box:IsFocused() then
						box.Text = tostring(sv.Text)
					end
				end)

				box.Focused:Connect(function()
					box.BorderColor3 = Color3.fromRGB(78, 93, 234)
				end)

				box.FocusLost:Connect(function()
					box.BorderColor3 = Color3.fromRGB(45, 45, 45)
					local num = tonumber(box.Text)
					if num then
						local clamped = math.clamp(math.floor(num + 0.5), minVal, maxVal)
						elem:set_value({ Slider = clamped })
						box.Text = tostring(clamped)
					else
						box.Text = tostring(sv.Text)
					end
				end)
			end
		end
	end

	return elem
end

-- Left Sidebar Tabs (3 tabs to avoid crowding the top section bar)
local MainTab = Window.new_tab("rbxassetid://4483345998")
local SkillsTab = Window.new_tab("rbxassetid://112065267803856")
local MiscTab = Window.new_tab("rbxassetid://6031280882")

-- Tab 1: Spin & Manual X
local SpinSection = MainTab.new_section("Spin & Skill")
local SpinCtrl = SpinSection.new_sector("Spin Controls", "Left")

UIControls.Toggles.enabled = SpinCtrl.element("Toggle", "Enable Spin Trick", { default = { Toggle = Config.enabled } }, function(v)
	Config.enabled = v.Toggle
	if not Config.enabled then
		manualSpinning = false
		manualSpinStart = 0
		manualSpinUntil = math.huge
		autoSpinStart = 0
		autoSpinUntil = 0
		snapHoldUntil = 0
		table.clear(pendingReleases)
	end
end)

UIControls.Toggles.only1x4 = SpinCtrl.element("Toggle", "Only Run on 1x1x1x1", { default = { Toggle = Config.only1x4 } }, function(v)
	Config.only1x4 = v.Toggle
	if Config.only1x4 and not isPlaying1x4() then
		manualSpinning = false
		manualSpinStart = 0
		autoSpinStart = 0
		autoSpinUntil = 0
		snapHoldUntil = 0
		table.clear(pendingReleases)
	end
end)

UIControls.Toggles.steerDuringQE = SpinCtrl.element("Toggle", "Q/E Follow Shift Lock", { default = { Toggle = Config.steerDuringQE } }, function(v)
	Config.steerDuringQE = v.Toggle
end)

UIControls.Toggles.onlySpinXDuringSkill = SpinCtrl.element("Toggle", "Only Spin X During Skill", { default = { Toggle = Config.onlySpinXDuringSkill } }, function(v)
	Config.onlySpinXDuringSkill = v.Toggle
end)

UIControls.Toggles.autoStopManualSpin = SpinCtrl.element("Toggle", "Auto-Stop X on Skill End", { default = { Toggle = Config.autoStopManualSpin } }, function(v)
	Config.autoStopManualSpin = v.Toggle
end)

UIControls.Toggles.aimSnapOnEnd = SpinCtrl.element("Toggle", "Aim Snap After Spin", { default = { Toggle = Config.aimSnapOnEnd } }, function(v)
	Config.aimSnapOnEnd = v.Toggle
end)

local snapDrop = SpinCtrl.element("Dropdown", "Aim Snap Direction", {
	options = {
		"Shift Lock",
		"Auto (Shift Lock / Mouse)",
		"Mouse Direction",
		"Nearest Survivor",
		"Camera Direction",
	},
}, function(v)
	if v.Dropdown then
		Config.snapMode = v.Dropdown
	end
end)
pcall(function()
	snapDrop:set_value({ Dropdown = Config.snapMode }, true)
end)
UIControls.Dropdowns.snapMode = snapDrop

local modeDrop = SpinCtrl.element("Dropdown", "Spin Mode", {
	options = { "No Spin", "Smooth Spin", "Random Jitter" },
}, function(v)
	Config.spinMode = v.Dropdown
	if Config.spinMode == "No Spin" then
		manualSpinning = false
		autoSpinUntil = 0
	end
end)
pcall(function()
	modeDrop:set_value({ Dropdown = Config.spinMode }, true)
end)
UIControls.Dropdowns.spinMode = modeDrop

local keyDrop = SpinCtrl.element("Dropdown", "Hold Manual Spin Key", {
	options = { "X", "C", "V", "Z", "F", "G", "B" },
}, function(v)
	local kc = Enum.KeyCode[tostring(v.Dropdown)]
	if kc then
		Config.manualKey = kc
	end
end)
pcall(function()
	keyDrop:set_value({ Dropdown = Config.manualKey.Name }, true)
end)
UIControls.Dropdowns.manualKey = keyDrop

local AutoSkill = SpinSection.new_sector("Auto Spin Per Skill", "Right")

UIControls.Toggles.autoSpinQ = AutoSkill.element("Toggle", "Auto Spin Q (Mass Inf.)", { default = { Toggle = Config.autoSpinQ } }, function(v)
	Config.autoSpinQ = v.Toggle
end)

UIControls.Toggles.autoSpinE = AutoSkill.element("Toggle", "Auto Spin E (Entangle)", { default = { Toggle = Config.autoSpinE } }, function(v)
	Config.autoSpinE = v.Toggle
end)

UIControls.Toggles.autoSpinR = AutoSkill.element("Toggle", "Auto Spin R (Unstable Eye)", { default = { Toggle = Config.autoSpinR } }, function(v)
	Config.autoSpinR = v.Toggle
end)

UIControls.Toggles.autoSpinT = AutoSkill.element("Toggle", "Auto Spin T (Rejuvenate)", { default = { Toggle = Config.autoSpinT } }, function(v)
	Config.autoSpinT = v.Toggle
end)

AutoSkill.element("Button", "Menu Key: [RightShift]", nil, function() end)

AutoSkill.element("Button", "Unload Menu", nil, function()
	cleanup()
end)

local ManualSection = MainTab.new_section("Manual X")
local manLeft = ManualSection.new_sector("Manual Spin Timing", "Left")

UIControls.Sliders.Manual = {}
UIControls.Sliders.Manual.delayMs = createEditableSlider(manLeft, "X Start Delay (ms)", 0, 1000, Config.Skills.Manual.delayMs, function(v)
	Config.Skills.Manual.delayMs = v.Slider
end)

local manRight = ManualSection.new_sector("Manual X Speed & Snap", "Right")

UIControls.Sliders.Manual.speed = createEditableSlider(manRight, "X Spin Speed (deg)", 1, 120, Config.Skills.Manual.speed, function(v)
	Config.Skills.Manual.speed = v.Slider
end)

UIControls.Sliders.Manual.snapHold = createEditableSlider(manRight, "X Snap Hold (ms)", 50, 800, math.floor(Config.Skills.Manual.snapHold * 1000 + 0.5), function(v)
	Config.Skills.Manual.snapHold = v.Slider / 1000
end)

UIControls.Sliders.Manual.snapRange = createEditableSlider(manRight, "X Snap Range (studs)", 20, 200, Config.Skills.Manual.snapRange, function(v)
	Config.Skills.Manual.snapRange = v.Slider
end)

-- Tab 2: Skills (Q / E / R / T)
local function buildSkillSection(tabTitle, skillCode, fullName)
	local cfg = Config.Skills[skillCode]
	local sec = SkillsTab.new_section(tabTitle)
	UIControls.Sliders[skillCode] = {}

	local left = sec.new_sector(fullName .. " Timing", "Left")

	SkillDurationSliders[skillCode] = createEditableSlider(left, skillCode .. " Wind-up (ms)", 200, 2500, math.floor(cfg.duration * 1000 + 0.5), function(v)
		cfg.duration = v.Slider / 1000
	end)
	UIControls.Sliders[skillCode].duration = SkillDurationSliders[skillCode]

	UIControls.Sliders[skillCode].delayMs = createEditableSlider(left, skillCode .. " Start Delay (ms)", 0, 1500, cfg.delayMs, function(v)
		cfg.delayMs = v.Slider
	end)

	local right = sec.new_sector(fullName .. " Speed & Snap", "Right")

	UIControls.Sliders[skillCode].speed = createEditableSlider(right, skillCode .. " Spin Speed (deg)", 1, 120, cfg.speed, function(v)
		cfg.speed = v.Slider
	end)

	UIControls.Sliders[skillCode].snapHold = createEditableSlider(right, skillCode .. " Snap Hold (ms)", 50, 800, math.floor(cfg.snapHold * 1000 + 0.5), function(v)
		cfg.snapHold = v.Slider / 1000
	end)

	UIControls.Sliders[skillCode].snapRange = createEditableSlider(right, skillCode .. " Snap Range (studs)", 20, 200, cfg.snapRange, function(v)
		cfg.snapRange = v.Slider
	end)
end

buildSkillSection("Q (Mass Inf.)", "Q", "Mass Infection")
buildSkillSection("E (Entangle)", "E", "Entanglement")
buildSkillSection("R (Unstable Eye)", "R", "Unstable Eye")
buildSkillSection("T (Rejuvenate)", "T", "Rejuvenate")

-- Tab 3: Game Wind-ups & Configs
local WindupSection = MiscTab.new_section("Game Wind-ups")
local wuLeft = WindupSection.new_sector("Default Game Wind-ups", "Left")
local wuRight = WindupSection.new_sector("Script Sync", "Right")

local wuSlashLabel = createDisplayButton(wuLeft, "Slash (M1): ...")
local wuQLabel = createDisplayButton(wuLeft, "Q (Mass Infection): ...")
local wuELabel = createDisplayButton(wuLeft, "E (Entanglement): ...")
local wuRLabel = createDisplayButton(wuLeft, "R (Unstable Eye): ...")
local wuTLabel = createDisplayButton(wuLeft, "T (Rejuvenate): ...")

local wuScriptQLabel = createDisplayButton(wuRight, "Script Q: " .. string.format("%.2fs", Config.Skills.Q.duration))
local wuScriptELabel = createDisplayButton(wuRight, "Script E: " .. string.format("%.2fs", Config.Skills.E.duration))
local wuStatusLabel = createDisplayButton(wuRight, "Status: Ready")

local lastGameWindups = nil

local function formatWindup(val)
	if type(val) == "number" then
		return string.format("%.2fs", val)
	end
	return "N/A (Not in Config)"
end

local function refreshGameWindupLabels()
	local data = readGame1x4Windups()
	lastGameWindups = data
	pcall(function()
		wuSlashLabel:Set("Slash (M1): " .. formatWindup(data.Slash))
		wuQLabel:Set("Q (Mass Infection): " .. formatWindup(data.Q))
		wuELabel:Set("E (Entanglement): " .. formatWindup(data.E))
		wuRLabel:Set("R (Unstable Eye): " .. formatWindup(data.R))
		wuTLabel:Set("T (Rejuvenate): " .. formatWindup(data.T))
		wuScriptQLabel:Set("Script Q: " .. string.format("%.2fs", Config.Skills.Q.duration))
		wuScriptELabel:Set("Script E: " .. string.format("%.2fs", Config.Skills.E.duration))
		if data.ok then
			wuStatusLabel:Set("Status: Read from 1x1x1x1.Config")
		else
			wuStatusLabel:Set("Status: " .. tostring(data.err or "Failed"))
		end
	end)
end

wuLeft.element("Button", "Refresh Game Values", nil, function()
	refreshGameWindupLabels()
end)

wuRight.element("Button", "Apply Game Q/E Wind-ups", nil, function()
	refreshGameWindupLabels()
	if not lastGameWindups or not lastGameWindups.ok then
		return
	end
	if type(lastGameWindups.Q) == "number" then
		Config.Skills.Q.duration = lastGameWindups.Q
		pcall(function()
			if SkillDurationSliders.Q and type(SkillDurationSliders.Q.set_value) == "function" then
				SkillDurationSliders.Q:set_value({ Slider = math.floor(lastGameWindups.Q * 1000 + 0.5) })
			end
		end)
	end
	if type(lastGameWindups.E) == "number" then
		Config.Skills.E.duration = lastGameWindups.E
		pcall(function()
			if SkillDurationSliders.E and type(SkillDurationSliders.E.set_value) == "function" then
				SkillDurationSliders.E:set_value({ Slider = math.floor(lastGameWindups.E * 1000 + 0.5) })
			end
		end)
	end
	pcall(function()
		wuScriptQLabel:Set("Script Q: " .. string.format("%.2fs", Config.Skills.Q.duration))
		wuScriptELabel:Set("Script E: " .. string.format("%.2fs", Config.Skills.E.duration))
		wuStatusLabel:Set("Status: Applied Q/E from game")
	end)
end)

refreshGameWindupLabels()

local ConfigSection = MiscTab.new_section("Configs")
local cfgLeft = ConfigSection.new_sector("Config Manager", "Left")
local cfgRight = ConfigSection.new_sector("AutoConfig & Export", "Right")
local cfgRemote = ConfigSection.new_sector("Remote Offset", "Left")

local typedConfigName = ""
local selectedConfigName = ""

cfgLeft.element("TextBox", "Config Name", { default = "" }, function(v)
	typedConfigName = tostring(v.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
end)

local cfgDropdown = cfgLeft.element("Dropdown", "Saved Configs", {
	options = getSavedConfigs(),
}, function(val)
	local picked = tostring(val.Dropdown or "")
	if picked == "None" then
		selectedConfigName = ""
	else
		selectedConfigName = picked
	end
end)

local autoLoadLabel = createDisplayButton(cfgRight, "AutoLoad: None")
local statusLabel = createDisplayButton(cfgRight, "Status: Ready")

local function syncUIFromConfig()
	for k, toggleElem in pairs(UIControls.Toggles) do
		if toggleElem and type(toggleElem.set_value) == "function" then
			pcall(function()
				toggleElem:set_value({ Toggle = Config[k] }, true)
			end)
		end
	end
	pcall(function()
		if UIControls.Dropdowns.snapMode then
			UIControls.Dropdowns.snapMode:set_value({ Dropdown = Config.snapMode }, true)
		end
		if UIControls.Dropdowns.spinMode then
			UIControls.Dropdowns.spinMode:set_value({ Dropdown = Config.spinMode }, true)
		end
		if UIControls.Dropdowns.manualKey and typeof(Config.manualKey) == "EnumItem" then
			UIControls.Dropdowns.manualKey:set_value({ Dropdown = Config.manualKey.Name }, true)
		end
	end)
	for code, sliders in pairs(UIControls.Sliders) do
		local skillCfg = Config.Skills[code]
		if skillCfg then
			if sliders.duration and skillCfg.duration then
				pcall(function()
					sliders.duration:set_value({ Slider = math.floor(skillCfg.duration * 1000 + 0.5) }, true)
				end)
			end
			if sliders.delayMs and skillCfg.delayMs then
				pcall(function()
					sliders.delayMs:set_value({ Slider = math.floor(skillCfg.delayMs + 0.5) }, true)
				end)
			end
			if sliders.speed and skillCfg.speed then
				pcall(function()
					sliders.speed:set_value({ Slider = math.floor(skillCfg.speed + 0.5) }, true)
				end)
			end
			if sliders.snapHold and skillCfg.snapHold then
				pcall(function()
					sliders.snapHold:set_value({ Slider = math.floor(skillCfg.snapHold * 1000 + 0.5) }, true)
				end)
			end
			if sliders.snapRange and skillCfg.snapRange then
				pcall(function()
					sliders.snapRange:set_value({ Slider = math.floor(skillCfg.snapRange + 0.5) }, true)
				end)
			end
		end
	end
	pcall(function()
		wuScriptQLabel:Set("Script Q: " .. string.format("%.2fs", Config.Skills.Q.duration))
		wuScriptELabel:Set("Script E: " .. string.format("%.2fs", Config.Skills.E.duration))
	end)
end

local function resolveTargetConfig()
	if typedConfigName ~= "" then
		return (typedConfigName:gsub("%s+", "_"))
	end
	if selectedConfigName ~= "" then
		return selectedConfigName
	end
	return nil
end

local function updateAutoLoadDisplay(name)
	if name and #name > 0 then
		autoLoadLabel:Set("AutoLoad: " .. name)
	else
		autoLoadLabel:Set("AutoLoad: None")
	end
end

cfgLeft.element("Button", "Save Config", nil, function()
	local target = resolveTargetConfig()
	if not target or #target < 2 then
		statusLabel:Set("Status: Name >= 2 chars")
		return
	end
	Window.save_cfg(target)
	selectedConfigName = target
	statusLabel:Set("Status: Saved " .. target)
end)

cfgLeft.element("Button", "Load Config", nil, function()
	local target = resolveTargetConfig()
	if not target then
		statusLabel:Set("Status: Select a config")
		return
	end
	local cfgFile = CONFIG_FOLDER .. target .. "." .. CONFIG_EXT
	if isfile and not isfile(cfgFile) then
		statusLabel:Set("Status: Config not found")
		return
	end
	Window.load_cfg(target)
	statusLabel:Set("Status: Loaded " .. target)
end)

cfgLeft.element("Button", "Delete Config", nil, function()
	local target = resolveTargetConfig()
	if not target then
		statusLabel:Set("Status: Select a config")
		return
	end
	local cfgFile = CONFIG_FOLDER .. target .. "." .. CONFIG_EXT
	if isfile and isfile(cfgFile) and delfile then
		pcall(delfile, cfgFile)
	end
	if getRememberedAutoLoad() == target then
		setRememberedAutoLoad(nil)
		updateAutoLoadDisplay(nil)
	end
	if selectedConfigName == target then
		selectedConfigName = ""
	end
	statusLabel:Set("Status: Deleted " .. target)
end)

cfgRight.element("Button", "Export Config File (.json)", nil, function()
	local target = resolveTargetConfig() or "default"
	if isfolder and makefolder then
		if not isfolder(CONFIG_FOLDER) then
			pcall(makefolder, CONFIG_FOLDER)
		end
		if not isfolder(EXPORT_FOLDER) then
			pcall(makefolder, EXPORT_FOLDER)
		end
	end
	local okEnc, json = pcall(function()
		return HttpService:JSONEncode(serializeConfigTable())
	end)
	if not okEnc or type(json) ~= "string" then
		statusLabel:Set("Status: Export encode failed")
		return
	end
	local exportPath = EXPORT_FOLDER .. target .. ".json"
	if writefile then
		local okWrite = pcall(writefile, exportPath, json)
		if not okWrite then
			statusLabel:Set("Status: Write export failed")
			return
		end
	end
	if setclipboard then
		pcall(setclipboard, json)
	end
	statusLabel:Set("Exported: exports/" .. target .. ".json")
	print("[1x4utility] Exported config to:", exportPath)
end)

cfgRight.element("Button", "Import Config File (.json)", nil, function()
	local target = resolveTargetConfig() or "default"
	local exportPath = EXPORT_FOLDER .. target .. ".json"
	if not isfile or not isfile(exportPath) or not readfile then
		statusLabel:Set("Status: No exports/" .. target .. ".json")
		return
	end
	local okRead, content = pcall(readfile, exportPath)
	if not okRead or type(content) ~= "string" then
		statusLabel:Set("Status: Read export failed")
		return
	end
	local okDec, data = pcall(function()
		return HttpService:JSONDecode(content)
	end)
	if not okDec or not applyImportedConfig(data) then
		statusLabel:Set("Status: Invalid JSON config")
		return
	end
	syncUIFromConfig()
	statusLabel:Set("Imported: exports/" .. target .. ".json")
end)

cfgRight.element("Button", "Set AutoLoad (Remember 1)", nil, function()
	local target = resolveTargetConfig()
	if not target or #target < 2 then
		statusLabel:Set("Status: Select/save config first")
		return
	end
	local cfgFile = CONFIG_FOLDER .. target .. "." .. CONFIG_EXT
	if isfile and not isfile(cfgFile) then
		Window.save_cfg(target)
	end
	setRememberedAutoLoad(target)
	updateAutoLoadDisplay(target)
	statusLabel:Set("Status: AutoLoad -> " .. target)
end)

cfgRight.element("Button", "Clear AutoLoad", nil, function()
	setRememberedAutoLoad(nil)
	updateAutoLoadDisplay(nil)
	statusLabel:Set("Status: AutoLoad cleared")
end)

cfgRemote.element("Button", "Load Default Offset (GitHub)", nil, function()
	statusLabel:Set("Status: Fetching offset...")
	local okGet, body = pcall(function()
		return game:HttpGet(DEFAULT_OFFSET_URL)
	end)
	if not okGet or type(body) ~= "string" or #body == 0 then
		statusLabel:Set("Status: Fetch offset failed")
		return
	end
	local okDec, data = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	if not okDec or not applyImportedConfig(data) then
		statusLabel:Set("Status: Invalid offset JSON")
		return
	end
	syncUIFromConfig()
	statusLabel:Set("Loaded: defaultoffset.json")
	print("[1x4utility] Loaded remote defaultoffset.json")
end)

if CrimGui then
	applyBackgroundImage(CrimGui)
end

do
	local remembered = getRememberedAutoLoad()
	if remembered then
		local cfgFile = CONFIG_FOLDER .. remembered .. "." .. CONFIG_EXT
		if isfile and isfile(cfgFile) then
			pcall(function()
				Window.load_cfg(remembered)
			end)
			selectedConfigName = remembered
			pcall(function()
				cfgDropdown:set_value({ Dropdown = remembered }, true)
			end)
			updateAutoLoadDisplay(remembered)
			statusLabel:Set("Status: AutoLoaded " .. remembered)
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
		if CrimGui then
			CrimGui.Enabled = not CrimGui.Enabled
			if CrimWindow then
				CrimWindow.open = CrimGui.Enabled
			end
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

print("[1x4utility] Criminality Lib ready (Token #" .. myToken .. ", [RightShift] to toggle menu)")
