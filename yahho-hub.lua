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

	-- Фильтр типов сундуков (используется только "chest")
	chestTypes = {
		chest = true,
		common = true,
		rare = true,
		epic = true,
		legendary = true,
		mythic = true,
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
	for rarity, enabled in pairs(config.chestTypes) do
		if rarity ~= "chest" and enabled and nameLower:find(rarity, 1, true) then
			return true
		end
	end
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
body.Position = UDim2


