local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

if playerGui:FindFirstChild("yahho.hub") then
	playerGui["yahho.hub"]:Destroy()
end

-- Базовые настройки и фильтры
local config = {
	autoDrive = false,
	driveSpeed = 35,
	autoMine = false,
	mineRadius = 120,
	autoChests = false,
	autoLoot = false,
	lootRadius = 80,
	autoUpgrade = false,
	minimized = false,

	-- Фильтр типов сундуков
	chestTypes = {
		chest = true,   -- обычный сундук
		gold = true,    -- ловит и "gold", и "golden"
		diamond = true,
		void = true,
		phoenix = true,
	},

	-- Фильтр руд
	oreTypes = {
		coal = true,
		iron = true,
		copper = true,
		gold = true,
		diamond = true,
		crystal = true,
		gem = true,
	},

	-- Фильтр категорий лута
	lootCategories = {
		scrap = true,
		chest = true,
		ore = true,
		equipment = true,
	},

	-- Приоритеты прокачки по гайдам (чем выше число, тем важнее)
	upgradePriority = {
		DrillPower = 10,
		DrillSpeed = 9,
		Capacity = 8,
		FuelCooling = 6,
		LuckGems = 5,
		Magnet = 4,
	},
}

local keywords = {
	upgrades = {
		DrillPower = { "power", "damage", "attack" },
		DrillSpeed = { "speed", "drill", "dig" },
		Capacity = { "capacity", "backpack", "bag" },
		FuelCooling = { "fuel", "cool", "armor" },
		LuckGems = { "luck", "gem", "multi" },
		Magnet = { "magnet", "radius", "collect" },
	},
	loot = {
		scrap = { "scrap", "junk", "trash", "shard" },
		chest = { "chest" },
		ore = { "ore", "crystal", "gem", "coal", "iron", "copper", "gold", "diamond" },
		equipment = { "heal", "potion", "med", "sword", "pick", "pickaxe", "armor", "weapon", "gear", "tool" },
	},
}

local theme = {
	bg = Color3.fromRGB(16, 17, 21),
	panel = Color3.fromRGB(23, 25, 31),
	card = Color3.fromRGB(30, 33, 41),
	accent = Color3.fromRGB(245, 130, 32),
	accentSoft = Color3.fromRGB(70, 42, 18),
	text = Color3.fromRGB(242, 244, 248),
	muted = Color3.fromRGB(154, 161, 178),
}

local function getCharacter()
	return localPlayer.Character
end

local function getHumanoid()
	local char = getCharacter()
	return char and char:FindFirstChildOfClass("Humanoid") or nil
end

local function getRoot()
	local char = getCharacter()
	return char and char:FindFirstChild("HumanoidRootPart") or nil
end

local function getPart(obj)
	if not obj then
		return nil
	end
	if obj:IsA("BasePart") then
		return obj
	end
	if obj:IsA("Model") then
		return obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function matchesAny(str, list)
	for _, word in ipairs(list) do
		if str:find(word, 1, true) then
			return true
		end
	end
	return false
end

-- Поиск RemoteEvent / RemoteFunction
local remotes = {
	drill = nil,
	upgrade = nil,
}

for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
	if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") then
		local n = obj.Name:lower()
		if not remotes.drill and (n:find("drill", 1, true) or n:find("mine", 1, true) or n:find("dig", 1, true)) then
			remotes.drill = obj
		elseif not remotes.upgrade and (n:find("upgrade", 1, true) or n:find("buy", 1, true) or n:find("stat", 1, true)) then
			remotes.upgrade = obj
		end
	end
end

local function safeFire(remote, ...)
	if not remote then
		return
	end
	local args = { ... }
	pcall(function()
		if remote:IsA("RemoteEvent") then
			remote:FireServer(table.unpack(args))
		elseif remote:IsA("RemoteFunction") then
			remote:InvokeServer(table.unpack(args))
		end
	end)
end

-- Кэш объектов
local cache = {
	ores = {},
	chests = {},
	loot = {},
	drills = {},
	upgradeButtons = {},
	lastScan = 0,
}

local function matchesChestFilter(nameLower)
	if not nameLower:find("chest", 1, true) then
		return false
	end

	-- Сначала проверяем специальные виды сундуков
	if nameLower:find("golden", 1, true) or nameLower:find("gold", 1, true) then
		return config.chestTypes.gold
	end
	if nameLower:find("diamond", 1, true) then
		return config.chestTypes.diamond
	end
	if nameLower:find("void", 1, true) then
		return config.chestTypes.void
	end
	if nameLower:find("phoenix", 1, true) then
		return config.chestTypes.phoenix
	end

	-- Если это не специальный сундук, считаем его обычным ("chest")
	return config.chestTypes.chest
end

local function matchesOreFilter(nameLower)
	local hasSpecific = false
	for oreName, enabled in pairs(config.oreTypes) do
		if nameLower:find(oreName, 1, true) then
			hasSpecific = true
			if enabled then
				return true
			end
		end
	end
	if hasSpecific then
		return false
	end
	return nameLower:find("ore", 1, true) ~= nil
end

local function matchesLootFilter(nameLower)
	for category, enabled in pairs(config.lootCategories) do
		if enabled and matchesAny(nameLower, keywords.loot[category]) then
			return true
		end
	end
	return false
end

local function scanWorld(force)
	local now = os.clock()
	if not force and (now - cache.lastScan) < 2.5 then
		return
	end
	cache.lastScan = now

	local char = getCharacter()
	local newOres, newChests, newLoot, newDrills = {}, {}, {}, {}

	for _, obj in ipairs(workspace:GetDescendants()) do
		if not (char and obj:IsDescendantOf(char)) then
			local n = obj.Name:lower()
			local part = getPart(obj)
			if part then
				if n:find("chest", 1, true) then
					newChests[#newChests + 1] = { part = part, name = n }
					newLoot[#newLoot + 1] = { part = part, name = n }
				elseif n:find("drill", 1, true) or n:find("rig", 1, true) or n:find("vehicle", 1, true) then
					if not part.Anchored then
						newDrills[#newDrills + 1] = part
					end
				else
					if matchesAny(n, keywords.loot.ore) then
						newOres[#newOres + 1] = { part = part, name = n }
					end
					if matchesAny(n, keywords.loot.scrap)
						or matchesAny(n, keywords.loot.ore)
						or matchesAny(n, keywords.loot.equipment)
						or n:find("drop", 1, true)
						or n:find("loot", 1, true)
					then
						newLoot[#newLoot + 1] = { part = part, name = n }
					end
				end
			end
		end
	end

	cache.ores = newOres
	cache.chests = newChests
	cache.loot = newLoot
	cache.drills = newDrills

	local newButtons = {}
	for _, g in ipairs(playerGui:GetDescendants()) do
		if g.Name ~= "yahho.hub" and (g:IsA("TextButton") or g:IsA("ImageButton")) then
			local labelText = g.Name:lower()
			for _, child in ipairs(g:GetDescendants()) do
				if child:IsA("TextLabel") and typeof(child.Text) == "string" then
					labelText = labelText .. " " .. child.Text:lower()
				end
			end
			newButtons[#newButtons + 1] = { button = g, text = labelText }
		end
	end
	cache.upgradeButtons = newButtons
end

local function getNearestPart(list, maxDist, filterFn)
	local root = getRoot()
	if not root then
		return nil, nil
	end
	local bestPart, bestDist = nil, maxDist or math.huge
	for _, item in ipairs(list) do
		local part = typeof(item) == "table" and item.part or item
		local name = typeof(item) == "table" and item.name or ""
		if part and part.Parent and part.Transparency < 0.95 then
			if not filterFn or filterFn(name) then
				local dist = (part.Position - root.Position).Magnitude
				if dist < bestDist then
					bestDist = dist
					bestPart = part
				end
			end
		end
	end
	return bestPart, bestDist
end

local function pullLoot(origin, radius, filterFn)
	local root = getRoot()
	if not root then
		return
	end
	for _, item in ipairs(cache.loot) do
		local part = item.part
		if part and part.Parent and (not filterFn or filterFn(item.name)) then
			local dOrigin = (part.Position - origin).Magnitude
			local dRoot = (part.Position - root.Position).Magnitude
			if dOrigin <= radius or dRoot <= radius then
				pcall(function()
					part.CanCollide = false
					part.CFrame = root.CFrame
				end)
			end
		end
	end
end

local function runAutoMine()
	local char = getCharacter()
	local root = getRoot()
	if not (char and root) then
		return
	end

	local target = getNearestPart(cache.ores, config.mineRadius, matchesOreFilter)
	if not target then
		return
	end

	if (root.Position - target.Position).Magnitude > 6 then
		pcall(function()
			root.CFrame = CFrame.new(target.Position + Vector3.new(0, 2.5, 2.5), target.Position)
		end)
	end

	local tool = char:FindFirstChildOfClass("Tool")
	if tool then
		pcall(function()
			tool:Activate()
		end)
	end

	safeFire(remotes.drill, target.Parent, target, target.Position)
	task.wait(0.12)
	pullLoot(target.Position, 40, function(n)
		return matchesAny(n, keywords.loot.ore) and matchesOreFilter(n)
	end)
end

local function runAutoUpgrades()
	local sorted = {}
	for key, weight in pairs(config.upgradePriority) do
		if weight > 0 then
			sorted[#sorted + 1] = { key = key, weight = weight }
		end
	end
	table.sort(sorted, function(a, b)
		return a.weight > b.weight
	end)

	local getConn = typeof(getconnections) == "function" and getconnections or nil

	for _, entry in ipairs(sorted) do
		local words = keywords.upgrades[entry.key] or {}
		for _, w in ipairs(words) do
			if getConn then
				for _, b in ipairs(cache.upgradeButtons) do
					local btn = b.button
					if btn and btn.Parent and btn.Visible and btn.Active and b.text:find(w, 1, true) then
						local ok, conns = pcall(getConn, btn.MouseButton1Click)
						if ok and typeof(conns) == "table" then
							for _, cn in ipairs(conns) do
								pcall(function()
									cn:Fire()
								end)
							end
						end
					end
				end
			end
			safeFire(remotes.upgrade, w)
		end
	end
end

-- Построение UI
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "yahho.hub"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local fullSize = UDim2.fromOffset(500, 330)
local headerHeight = 38

local window = Instance.new("Frame")
window.Size = fullSize
window.Position = UDim2.fromScale(0.5, 0.5)
window.AnchorPoint = Vector2.new(0.5, 0.5)
window.BackgroundColor3 = theme.bg
window.ClipsDescendants = true
window.Parent = screenGui

local winCorner = Instance.new("UICorner")
winCorner.CornerRadius = UDim.new(0, 9)
winCorner.Parent = window

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, headerHeight)
topBar.BackgroundColor3 = theme.panel
topBar.Parent = window

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(0, 9)
topCorner.Parent = topBar

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -90, 1, 0)
titleLabel.Position = UDim2.new(0, 12, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "YAHHO.HUB | Drill to Earth's Core"
titleLabel.TextColor3 = theme.text
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = topBar

local function makeTopButton(symbol, offsetX)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(26, 24)
	btn.Position = UDim2.new(1, offsetX, 0.5, -12)
	btn.BackgroundColor3 = theme.card
	btn.Text = symbol
	btn.TextColor3 = theme.text
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 13
	btn.Parent = topBar

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = btn
	return btn
end

local btnClose = makeTopButton("×", -32)
local btnMin = makeTopButton("—", -62)

local body = Instance.new("Frame")
body.Size = UDim2.new(1, 0, 1, -headerHeight)
body.Position = UDim2.new(0, 0, 0, headerHeight)
body.BackgroundTransparency = 1
body.Parent = window

local sidebar = Instance.new("Frame")
sidebar.Size = UDim2.new(0, 118, 1, 0)
sidebar.BackgroundColor3 = theme.panel
sidebar.Parent = body

local sideLayout = Instance.new("UIListLayout")
sideLayout.Padding = UDim.new(0, 5)
sideLayout.Parent = sidebar

local sidePad = Instance.new("UIPadding")
sidePad.PaddingTop = UDim.new(0, 8)
sidePad.PaddingLeft = UDim.new(0, 6)
sidePad.PaddingRight = UDim.new(0, 6)
sidePad.Parent = sidebar

local contentArea = Instance.new("Frame")
contentArea.Size = UDim2.new(1, -118, 1, 0)
contentArea.Position = UDim2.new(0, 118, 0, 0)
contentArea.BackgroundTransparency = 1
contentArea.Parent = body

local pages, tabButtons = {}, {}

local function openTab(name)
	for n, page in pairs(pages) do
		page.Visible = (n == name)
	end
	for n, btn in pairs(tabButtons) do
		local active = (n == name)
		btn.BackgroundColor3 = active and theme.accentSoft or theme.card
		btn.TextColor3 = active and theme.accent or theme.muted
	end
end

local function createTab(name)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 30)
	btn.BackgroundColor3 = theme.card
	btn.Text = name
	btn.TextColor3 = theme.muted
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 12
	btn.Parent = sidebar

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = btn

	btn.MouseButton1Click:Connect(function()
		openTab(name)
	end)
	tabButtons[name] = btn

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, 0, 1, 0)
	scroll.BackgroundTransparency = 1
	scroll.ScrollBarThickness = 3
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new()
	scroll.Visible = false
	scroll.Parent = contentArea

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 5)
	layout.Parent = scroll

	pages[name] = scroll
	return scroll
end

local function addToggle(parent, labelText, initial, callback)
	local state = initial == true
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, 0, 0, 32)
	frame.BackgroundColor3 = theme.card
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -54, 1, 0)
	label.Position = UDim2.new(0, 8, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = theme.text
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = frame

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(40, 22)
	btn.Position = UDim2.new(1, -46, 0.5, -11)
	btn.BackgroundColor3 = state and theme.accent or theme.panel
	btn.Text = state and "ON" or "OFF"
	btn.TextColor3 = state and theme.text or theme.muted
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Parent = frame

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 5)
	btnCorner.Parent = btn

	btn.MouseButton1Click:Connect(function()
		state = not state
		btn.Text = state and "ON" or "OFF"
		btn.BackgroundColor3 = state and theme.accent or theme.panel
		btn.TextColor3 = state and theme.text or theme.muted
		callback(state)
	end)
end

local function addNumber(parent, labelText, minVal, maxVal, step, initial, callback)
	local value = initial
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, 0, 0, 32)
	frame.BackgroundColor3 = theme.card
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -84, 1, 0)
	label.Position = UDim2.new(0, 8, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText .. ": " .. tostring(value)
	label.TextColor3 = theme.text
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = frame

	local function change(delta)
		value = math.clamp(value + delta, minVal, maxVal)
		label.Text = labelText .. ": " .. tostring(value)
		callback(value)
	end

	local btnMinus = Instance.new("TextButton")
	btnMinus.Size = UDim2.fromOffset(26, 22)
	btnMinus.Position = UDim2.new(1, -62, 0.5, -11)
	btnMinus.BackgroundColor3 = theme.panel
	btnMinus.Text = "-"
	btnMinus.TextColor3 = theme.text
	btnMinus.Font = Enum.Font.GothamBold
	btnMinus.TextSize = 14
	btnMinus.Parent = frame

	local mCorner = Instance.new("UICorner")
	mCorner.CornerRadius = UDim.new(0, 5)
	mCorner.Parent = btnMinus

	btnMinus.MouseButton1Click:Connect(function()
		change(-step)
	end)

	local btnPlus = Instance.new("TextButton")
	btnPlus.Size = UDim2.fromOffset(26, 22)
	btnPlus.Position = UDim2.new(1, -32, 0.5, -11)
	btnPlus.BackgroundColor3 = theme.accentSoft
	btnPlus.Text = "+"
	btnPlus.TextColor3 = theme.accent
	btnPlus.Font = Enum.Font.GothamBold
	btnPlus.TextSize = 14
	btnPlus.Parent = frame

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 5)
	pCorner.Parent = btnPlus

	btnPlus.MouseButton1Click:Connect(function()
		change(step)
	end)
end

local function addAction(parent, labelText, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 30)
	btn.BackgroundColor3 = theme.accentSoft
	btn.Text = labelText
	btn.TextColor3 = theme.accent
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 12
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = btn

	btn.MouseButton1Click:Connect(callback)
end

-- Создание вкладок
local tabDrive = createTab("Drive / Drill")
local tabChests = createTab("Chests")
local tabMine = createTab("Mine")
local tabLoot = createTab("Loot")
local tabUpgrades = createTab("Upgrades")
openTab("Drive / Drill")

-- Вкладка Drive / Drill
addToggle(tabDrive, "Auto Drive / Auto Drill", config.autoDrive, function(v)
	config.autoDrive = v
end)
addNumber(tabDrive, "Drive Speed", 10, 150, 5, config.driveSpeed, function(v)
	config.driveSpeed = v
end)

-- Вкладка Chests
addToggle(tabChests, "Auto TP Chest", config.autoChests, function(v)
	config.autoChests = v
end)
addAction(tabChests, "TP Nearest Chest", function()
	scanWorld(true)
	local root = getRoot()
	local chest = getNearestPart(cache.chests, math.huge, matchesChestFilter)
	if root and chest then
		pcall(function()
			root.CFrame = chest.CFrame * CFrame.new(0, 3.5, 0)
		end)
	end
end)
for chestType, enabled in pairs(config.chestTypes) do
	addToggle(tabChests, "Chest: " .. chestType, enabled, function(v)
		config.chestTypes[chestType] = v
	end)
end

-- Вкладка Mine
addToggle(tabMine, "Auto Mine + Collect Ore", config.autoMine, function(v)
	config.autoMine = v
end)
addNumber(tabMine, "Mine Radius", 120, 5000, 50, config.mineRadius, function(v)
	config.mineRadius = v
end)
for oreName, enabled in pairs(config.oreTypes) do
	addToggle(tabMine, "Ore: " .. oreName, enabled, function(v)
		config.oreTypes[oreName] = v
	end)
end

-- Вкладка Loot
addToggle(tabLoot, "Auto Loot All Selected", config.autoLoot, function(v)
	config.autoLoot = v
end)
addNumber(tabLoot, "Loot Radius", 20, 5000, 50, config.lootRadius, function(v)
	config.lootRadius = v
end)
addToggle(tabLoot, "Category: scrap", config.lootCategories.scrap, function(v)
	config.lootCategories.scrap = v
end)
addToggle(tabLoot, "Category: chest", config.lootCategories.chest, function(v)
	config.lootCategories.chest = v
end)
addToggle(tabLoot, "Category: ore", config.lootCategories.ore, function(v)
	config.lootCategories.ore = v
end)
addToggle(tabLoot, "Category: equipment", config.lootCategories.equipment, function(v)
	config.lootCategories.equipment = v
end)

-- Вкладка Upgrades
addToggle(tabUpgrades, "Auto Upgrades (Guide Order)", config.autoUpgrade, function(v)
	config.autoUpgrade = v
end)
for statName, weight in pairs(config.upgradePriority) do
	addNumber(tabUpgrades, statName, 0, 10, 1, weight, function(v)
		config.upgradePriority[statName] = v
	end)
end

-- Сворачивание и закрытие
btnMin.MouseButton1Click:Connect(function()
	config.minimized = not config.minimized
	body.Visible = not config.minimized
	btnMin.Text = config.minimized and "+" or "—"
	window.Size = config.minimized and UDim2.fromOffset(fullSize.X.Offset, headerHeight) or fullSize
end)

btnClose.MouseButton1Click:Connect(function()
	screenGui:Destroy()
end)

-- Перетаскивание окна (мышь + тач)
local dragging = false
local dragStart, startPos

topBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = window.Position
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		window.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

-- Основной цикл
task.spawn(function()
	scanWorld(true)
	while screenGui.Parent do
		scanWorld(false)

		if config.autoMine then
			runAutoMine()
		end

		if config.autoChests then
			local root = getRoot()
			local chest, dist = getNearestPart(cache.chests, math.huge, matchesChestFilter)
			if root and chest and dist and dist > 6 then
				pcall(function()
					root.CFrame = chest.CFrame * CFrame.new(0, 3.5, 0)
				end)
			end
		end

		if config.autoLoot then
			local root = getRoot()
			if root then
				pullLoot(root.Position, config.lootRadius, matchesLootFilter)
			end
		end

		if config.autoUpgrade then
			runAutoUpgrades()
		end

		task.wait(0.45)
	end
end)

-- Цикл авто-движения / бура
RunService.Stepped:Connect(function()
	if not screenGui.Parent or not config.autoDrive then
		return
	end
	local drill = getNearestPart(cache.drills, 80)
	if drill and not drill.Anchored then
		pcall(function()
			drill.AssemblyLinearVelocity = Vector3.new(0, -config.driveSpeed, 0)
		end)
	end
end)
