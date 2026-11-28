--!nocheck
-- RobloxMock: Faithful mock of Roblox Client Engine + multiple Executor capability profiles
-- for automated testing in CLI Luau.

local RobloxMock = {}

local CLASS_INHERITANCE: { [string]: { string } } = {
	Instance = { "Instance" },
	Folder = { "Folder", "Instance" },
	Configuration = { "Configuration", "Instance" },
	Workspace = { "Workspace", "Model", "PVInstance", "Instance" },
	Model = { "Model", "PVInstance", "Instance" },
	Part = { "Part", "BasePart", "PVInstance", "Instance" },
	MeshPart = { "MeshPart", "BasePart", "PVInstance", "Instance" },
	LocalScript = { "LocalScript", "LuaSourceContainer", "Instance" },
	ModuleScript = { "ModuleScript", "LuaSourceContainer", "Instance" },
	Script = { "Script", "LuaSourceContainer", "Instance" },
	RemoteEvent = { "RemoteEvent", "Instance" },
	RemoteFunction = { "RemoteFunction", "Instance" },
	StringValue = { "StringValue", "ValueBase", "Instance" },
	IntValue = { "IntValue", "ValueBase", "Instance" },
	BoolValue = { "BoolValue", "ValueBase", "Instance" },
	Players = { "Players", "Instance" },
	Player = { "Player", "Instance" },
	PlayerGui = { "PlayerGui", "BasePlayerGui", "Instance" },
	CoreGui = { "CoreGui", "BasePlayerGui", "Instance" },
	ReplicatedStorage = { "ReplicatedStorage", "Instance" },
	ReplicatedFirst = { "ReplicatedFirst", "Instance" },
	StarterGui = { "StarterGui", "Instance" },
	StarterPlayer = { "StarterPlayer", "Instance" },
	Lighting = { "Lighting", "Instance" },
	SoundService = { "SoundService", "Instance" },
	Sound = { "Sound", "Instance" },
	ScreenGui = { "ScreenGui", "LayerCollector", "GuiBase2d", "Instance" },
	Frame = { "Frame", "GuiObject", "GuiBase2d", "Instance" },
	ScrollingFrame = { "ScrollingFrame", "GuiObject", "GuiBase2d", "Instance" },
	TextLabel = { "TextLabel", "GuiObject", "GuiBase2d", "Instance" },
	TextButton = { "TextButton", "GuiButton", "GuiObject", "GuiBase2d", "Instance" },
	TextBox = { "TextBox", "GuiObject", "GuiBase2d", "Instance" },
	UIListLayout = { "UIListLayout", "UILayout", "Instance" },
	UICorner = { "UICorner", "Instance" },
	UIStroke = { "UIStroke", "Instance" },
	UIPadding = { "UIPadding", "Instance" },
	HttpService = { "HttpService", "Instance" },
	TweenService = { "TweenService", "Instance" },
	UserInputService = { "UserInputService", "Instance" },
	Humanoid = { "Humanoid", "Instance" },
}

local function makeSignal()
	local listeners = {}
	local sig = {}
	function sig:Connect(fn)
		local entry = { fn = fn, active = true }
		table.insert(listeners, entry)
		return {
			Disconnect = function()
				entry.active = false
			end,
		}
	end
	function sig:Fire(...)
		for _, entry in ipairs(table.clone(listeners)) do
			if entry.active then
				entry.fn(...)
			end
		end
	end
	return sig
end

local function createVector2(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, {
		__add = function(a, b) return createVector2(a.X + b.X, a.Y + b.Y) end,
		__sub = function(a, b) return createVector2(a.X - b.X, a.Y - b.Y) end,
		__tostring = function(v) return string.format("%g, %g", v.X, v.Y) end,
	})
end

local function createVector3(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, {
		__tostring = function(v) return string.format("%g, %g, %g", v.X, v.Y, v.Z) end,
	})
end

local function createUDim(s, o)
	return { Scale = s or 0, Offset = o or 0 }
end

local function createUDim2(xs, xo, ys, yo)
	return {
		X = createUDim(xs, xo),
		Y = createUDim(ys, yo),
	}
end

local function createColor3(r, g, b)
	return { R = r, G = g, B = b }
end

local EnumMock = setmetatable({}, {
	__index = function(_, category)
		return setmetatable({}, {
			__index = function(_, item)
				return category .. "." .. item
			end,
		})
	end,
})

local function createInstance(className, initialName, opts)
	opts = opts or {}
	local state = {
		ClassName = className,
		Name = initialName or className,
		Parent = nil,
		Archivable = true,
		Children = {},
		Attributes = {},
		PropSignals = {},
		ChildAdded = makeSignal(),
		ChildRemoved = makeSignal(),
		AttributeChanged = makeSignal(),
		MouseButton1Click = makeSignal(),
		InputBegan = makeSignal(),
		FocusLost = makeSignal(),
		-- Common properties
		Text = "",
		Visible = true,
		Enabled = true,
		Position = createUDim2(0, 0, 0, 0),
		Size = createUDim2(0, 100, 0, 100),
		CursorPosition = 1,
		SelectionStart = -1,
		Anchored = true,
		CanCollide = true,
		Transparency = 0,
		Value = if className == "IntValue" then 0 elseif className == "BoolValue" then false else "",
		TimeOfDay = "14:00:00",
		Brightness = 2,
		SoundId = "",
		Volume = 0.5,
		Health = 100,
		MaxHealth = 100,
		WalkSpeed = 16,
		JumpPower = 50,
		UserId = 123456,
		DisplayName = initialName or "Player",
		RunContext = if className == "Script" then "Enum.RunContext.Legacy" else "Enum.RunContext.Client",
		_bytecodeSource = opts.bytecodeSource,
		_directSource = opts.directSource,
		_lockedProps = opts.lockedProps or {},
	}

	local proxy = {}
	local mt = {}

	function proxy:GetChildren()
		return table.clone(state.Children)
	end

	function proxy:GetDescendants()
		local out = {}
		local function walk(node)
			for _, c in ipairs(node:GetChildren()) do
				table.insert(out, c)
				walk(c)
			end
		end
		walk(proxy)
		return out
	end

	function proxy:FindFirstChild(name)
		for _, c in ipairs(state.Children) do
			if c.Name == name then
				return c
			end
		end
		return nil
	end

	function proxy:FindFirstChildOfClass(cls)
		for _, c in ipairs(state.Children) do
			if c.ClassName == cls then
				return c
			end
		end
		return nil
	end

	function proxy:WaitForChild(name)
		return proxy:FindFirstChild(name)
	end

	function proxy:IsFocused()
		return state._focused == true
	end

	function proxy:IsA(targetClass)
		local chain = CLASS_INHERITANCE[state.ClassName]
		if chain then
			for _, cls in ipairs(chain) do
				if cls == targetClass then
					return true
				end
			end
		end
		return state.ClassName == targetClass
	end

	function proxy:GetAttributes()
		return table.clone(state.Attributes)
	end

	function proxy:GetAttribute(k)
		return state.Attributes[k]
	end

	function proxy:SetAttribute(k, v)
		state.Attributes[k] = v
		state.AttributeChanged:Fire(k)
	end

	function proxy:GetPropertyChangedSignal(prop)
		if not state.PropSignals[prop] then
			state.PropSignals[prop] = makeSignal()
		end
		return state.PropSignals[prop]
	end

	function proxy:GetFullName()
		local parts = {}
		local curr = proxy
		local guard = 0
		while curr and guard < 32 do
			guard += 1
			table.insert(parts, 1, curr.Name)
			curr = curr.Parent
		end
		return table.concat(parts, ".")
	end

	function proxy:Destroy()
		for _, c in ipairs(table.clone(state.Children)) do
			c:Destroy()
		end
		proxy.Parent = nil
	end

	-- Helper for test harness to simulate protected CoreGui or hidden bytecode
	function proxy:_getHiddenBytecodeSource()
		return state._bytecodeSource
	end

	function proxy:_removeChild(child)
		local idx = table.find(state.Children, child)
		if idx then
			table.remove(state.Children, idx)
			state.ChildRemoved:Fire(child)
		end
	end

	function proxy:_addChild(child)
		if state._lockedProps.Children then
			error("The current thread cannot write 'Parent' to " .. state.ClassName)
		end
		table.insert(state.Children, child)
		state.ChildAdded:Fire(child)
	end

	mt.__index = function(_, key)
		if key == "Source" then
			if state._lockedProps.Source then
				error("The current thread cannot read 'Source' (lacking capability PluginOrOpenCloud)")
			end
			return state._directSource
		end
		local rawMethod = rawget(proxy, key)
		if rawMethod ~= nil then
			return rawMethod
		end
		if state._lockedProps[key] then
			error("Security context cannot access " .. tostring(key))
		end
		return state[key]
	end

	mt.__newindex = function(_, key, val)
		if key == "Parent" then
			local oldParent = state.Parent
			if oldParent == val then
				return
			end
			if val and type(val._addChild) == "function" then
				val:_addChild(proxy)
			end
			if oldParent and type(oldParent._removeChild) == "function" then
				oldParent:_removeChild(proxy)
			end
			state.Parent = val
			return
		end
		if key == "Source" then
			state._directSource = val
			return
		end
		state[key] = val
		if state.PropSignals[key] then
			state.PropSignals[key]:Fire()
		end
	end

	return setmetatable(proxy, mt)
end

function RobloxMock.BuildEnvironment(profile: "full_unc" | "legacy" | "restricted", options: { mobile: boolean?, httpHandler: ((any) -> any)? }?)
	options = options or {}
	local vfs = {} :: { [string]: string }
	local vfolders = {} :: { [string]: boolean }
	local clipboardValue = nil :: string?

	local workspace = createInstance("Workspace", "Workspace")
	local camWidth = if options.mobile then 390 else 1280
	local camHeight = if options.mobile then 844 else 720
	workspace.CurrentCamera = { ViewportSize = createVector2(camWidth, camHeight) }

	local players = createInstance("Players", "Players")
	local localPlayer = createInstance("Player", "TestDevPlayer")
	localPlayer.Parent = players
	players.LocalPlayer = localPlayer
	local playerGui = createInstance("PlayerGui", "PlayerGui")
	playerGui.Parent = localPlayer

	local repStorage = createInstance("ReplicatedStorage", "ReplicatedStorage")
	local repFirst = createInstance("ReplicatedFirst", "ReplicatedFirst")
	local starterGui = createInstance("StarterGui", "StarterGui")
	local starterPlayer = createInstance("StarterPlayer", "StarterPlayer")
	local lighting = createInstance("Lighting", "Lighting")
	local soundService = createInstance("SoundService", "SoundService")
	local coreGui = createInstance("CoreGui", "CoreGui", {
		lockedProps = if profile == "restricted" then { Name = true, Children = true } else {},
	})
	local huiContainer = createInstance("Folder", "HiddenUI")

	local tweenService = {
		Create = function(_, inst, _, props)
			return {
				Play = function()
					for k, v in pairs(props) do
						pcall(function()
							inst[k] = v
						end)
					end
				end,
			}
		end,
	}

	local uis = {
		TouchEnabled = options.mobile == true,
		InputBegan = makeSignal(),
		InputChanged = makeSignal(),
		InputEnded = makeSignal(),
	}

	local services = {
		Workspace = workspace,
		Players = players,
		ReplicatedStorage = repStorage,
		ReplicatedFirst = repFirst,
		StarterGui = starterGui,
		StarterPlayer = starterPlayer,
		Lighting = lighting,
		SoundService = soundService,
		CoreGui = coreGui,
		TweenService = tweenService,
		UserInputService = uis,
	}

	-- Populate realistic Roblox Place hierarchy
	local remotesFolder = createInstance("Folder", "Remotes")
	remotesFolder.Parent = repStorage
	local combatRemote = createInstance("RemoteEvent", "CombatAction")
	combatRemote.Parent = remotesFolder
	combatRemote:SetAttribute("CooldownSec", 0.5)

	local config = createInstance("Configuration", "GameConfig")
	config.Parent = repStorage
	local verVal = createInstance("StringValue", "Version")
	verVal.Value = "1.4.2"
	verVal.Parent = config

	local sharedMod = createInstance("ModuleScript", "MathUtils", {
		lockedProps = if profile ~= "restricted" then { Source = true } else { Source = true },
		bytecodeSource = "local M = {}\nfunction M.clamp01(x) return math.clamp(x, 0, 1) end\nreturn M",
	})
	sharedMod.Parent = repStorage

	local clientScript = createInstance("LocalScript", "HUDController", {
		lockedProps = { Source = true },
		bytecodeSource = "local Players = game:GetService('Players')\nprint('HUD init for', Players.LocalPlayer.Name)",
	})
	clientScript.Parent = starterPlayer

	-- Server Script (bytecode NOT replicated to client)
	local serverScript = createInstance("Script", "ServerEconomy", {
		lockedProps = { Source = true },
		bytecodeSource = nil,
	})
	serverScript.Parent = workspace

	-- Many decorative parts to verify intelligent grouping/collapsing in ContextAnalyzer
	local mapFolder = createInstance("Folder", "ArenaMap")
	mapFolder.Parent = workspace
	for i = 1, 35 do
		local part = createInstance("Part", "FloorTile_" .. i)
		part.Parent = mapFolder
	end

	local gameMock = {
		Name = "MockArenaPlace",
		PlaceId = 987654321,
		GameId = 11223344,
		GetService = function(_, svcName)
			return services[svcName]
		end,
	}

	local clockTime = 100.0
	local env = {
		_VERSION = "Luau",
		game = gameMock,
		workspace = workspace,
		Instance = {
			new = function(cls, parent)
				local inst = createInstance(cls, cls)
				if parent then
					inst.Parent = parent
				end
				return inst
			end,
		},
		UDim2 = {
			new = createUDim2,
			fromOffset = function(x, y)
				return createUDim2(0, x, 0, y)
			end,
		},
		UDim = { new = createUDim },
		Vector2 = { new = createVector2 },
		Vector3 = { new = createVector3 },
		Color3 = {
			fromRGB = function(r, g, b)
				return createColor3(r / 255, g / 255, b / 255)
			end,
			fromHex = function(hex)
				local clean = string.gsub(hex, "^#", "")
				local r = tonumber(string.sub(clean, 1, 2), 16) or 0
				local g = tonumber(string.sub(clean, 3, 4), 16) or 0
				local b = tonumber(string.sub(clean, 5, 6), 16) or 0
				return createColor3(r / 255, g / 255, b / 255)
			end,
			new = createColor3,
		},
		TweenInfo = {
			new = function(t)
				return { Time = t }
			end,
		},
		Enum = EnumMock,
		os = {
			clock = function()
				clockTime += 0.01
				return clockTime
			end,
		},
		task = {
			spawn = function(fn, ...)
				fn(...)
			end,
			wait = function(sec)
				clockTime += (sec or 0.01)
				return sec or 0.01
			end,
		},
		math = math,
		string = string,
		table = table,
		coroutine = coroutine,
		bit32 = bit32,
		utf8 = utf8,
		pcall = pcall,
		xpcall = xpcall,
		pairs = pairs,
		ipairs = ipairs,
		next = next,
		select = select,
		error = error,
		assert = assert,
		setmetatable = setmetatable,
		getmetatable = getmetatable,
		rawget = rawget,
		rawset = rawset,
		tostring = tostring,
		tonumber = tonumber,
		type = type,
		typeof = typeof,
		print = print,
		warn = print,
		setfenv = setfenv,
		getfenv = getfenv,
	}
	env._G = env

	local defaultHttp = options.httpHandler or function(req)
		return {
			Success = true,
			StatusCode = 200,
			StatusMessage = "OK",
			Headers = {},
			Body = '{"candidates":[{"content":{"parts":[{"text":"Mock Gemini response"}]},"finishReason":"STOP"}]}',
		}
	end

	if profile == "full_unc" then
		env.identifyexecutor = function() return "MockUNC", "2.1.0" end
		env.request = defaultHttp
		env.gethui = function() return huiContainer end
		env.setclipboard = function(txt) clipboardValue = txt end
		env.decompile = function(inst) return inst:_getHiddenBytecodeSource() or "" end
		env.getproperties = function(inst) return { Name = inst.Name, ClassName = inst.ClassName } end
		env.cloneref = function(obj) return obj end
		env.loadstring = loadstring
		env.readfile = function(path)
			if vfs[path] == nil then error("File not found: " .. path) end
			return vfs[path]
		end
		env.writefile = function(path, data) vfs[path] = data end
		env.isfile = function(path) return vfs[path] ~= nil end
		env.isfolder = function(path) return vfolders[path] == true end
		env.makefolder = function(path) vfolders[path] = true end
		env.listfiles = function(dir)
			local res = {}
			local prefix = dir .. "/"
			for path in pairs(vfs) do
				if string.sub(path, 1, #prefix) == prefix then
					table.insert(res, path)
				end
			end
			return res
		end
		env.delfile = function(path) vfs[path] = nil end
	elseif profile == "legacy" then
		env.getexecutorname = function() return "LegacySynMock" end
		env.syn = {
			request = defaultHttp,
			protect_gui = function() end,
		}
		env.toclipboard = function(txt) clipboardValue = txt end
		env.loadstring = loadstring
		env.readfile = function(path)
			if vfs[path] == nil then error("File not found") end
			return vfs[path]
		end
		env.writefile = function(path, data) vfs[path] = data end
		env.isfile = function(path) return vfs[path] ~= nil end
		env.isfolder = function(path) return vfolders[path] == true end
		env.makefolder = function(path) vfolders[path] = true end
		env.listfiles = function() return {} end
		env.delfile = function(path) vfs[path] = nil end
	elseif profile == "restricted" then
		-- No HTTP, no FS, no decompile, no clipboard, no CoreGui, no loadstring
	end

	return {
		env = env,
		services = services,
		vfs = vfs,
		getClipboard = function() return clipboardValue end,
		huiContainer = huiContainer,
		playerGui = playerGui,
		createInstance = createInstance,
		samples = {
			combatRemote = combatRemote,
			sharedMod = sharedMod,
			clientScript = clientScript,
			serverScript = serverScript,
			mapFolder = mapFolder,
		},
	}
end

return RobloxMock
