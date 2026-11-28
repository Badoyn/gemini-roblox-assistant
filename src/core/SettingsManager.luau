--!strict
-- SettingsManager: Manages user configuration, Gemini model presets, and safe API key storage.

export type SettingsData = {
	apiKey: string,
	model: string,
	temperature: number,
	maxOutputTokens: number,
	maxContextChars: number,
	maxTreeDepth: number,
	maxChildrenPerNode: number,
	includeScriptSources: boolean,
	autoAttachContext: boolean,
	autoFallbackOnOverload: boolean,
	confirmBeforeRun: boolean,
	thinkingMode: string,
	requestTimeoutSec: number,
	useHttpTimeoutGuard: boolean,
	systemPrompt: string,
	uiScale: number,
}

local SettingsManager = {}
SettingsManager.__index = SettingsManager

SettingsManager.DEFAULT_MODELS = {
	"gemini-3.8-flash",
	"gemini-4-hydrogen",
	"gemini-4-argon",
	"gemini-4-neon",
	"gemini-4-carbon",
}

SettingsManager.MODEL_DESCRIPTIONS = {
	["gemini-3.8-flash"] = "Default · Fast coding & Place analysis",
	["gemini-4-hydrogen"] = "Gemini 4 · Fast daily coding & agents",
	["gemini-4-argon"] = "Gemini 4 · Multi-step reasoning",
	["gemini-4-neon"] = "Gemini 4 · Software engineering",
	["gemini-4-carbon"] = "Gemini 4 · Flagship deep reasoning",
}

local DEPRECATED_MODEL_MIGRATIONS: { [string]: string } = {
	["gemini-2.5-flash"] = "gemini-3.8-flash",
	["gemini-2.0-flash"] = "gemini-3.8-flash",
	["gemini-2.5-flash-lite"] = "gemini-4-hydrogen",
	["gemini-2.5-pro"] = "gemini-4-carbon",
}

SettingsManager.DEFAULT_SYSTEM_PROMPT = [[You are an expert Roblox Luau developer integrated directly inside a Roblox client assistant.
Analyze the provided Place hierarchy, attributes, RemoteEvents/RemoteFunctions, and accessible client scripts carefully.
Rules:
1. Write idiomatic, modern Luau using Roblox client-safe APIs (`task`, `TweenService`, `UserInputService`, `Players`, `ReplicatedStorage`, etc.).
2. Never invent non-existent Roblox or executor APIs. Clearly distinguish standard Roblox APIs from executor-only features.
3. Respect client-server boundaries: never suggest bypassing server authority or trusting client-only checks for game economy/security.
4. Keep code modular, clean, and ready to review before execution.]]

local CONFIG_PATH = "GeminiAssistant/settings.json"

local function cloneDefaults(): SettingsData
	return {
		apiKey = "",
		model = "gemini-3.8-flash",
		temperature = 0.3,
		maxOutputTokens = 4096,
		maxContextChars = 18000,
		maxTreeDepth = 5,
		maxChildrenPerNode = 40,
		includeScriptSources = true,
		autoAttachContext = false,
		autoFallbackOnOverload = true,
		confirmBeforeRun = true,
		thinkingMode = "fast",
		requestTimeoutSec = 60,
		useHttpTimeoutGuard = false,
		systemPrompt = SettingsManager.DEFAULT_SYSTEM_PROMPT,
		uiScale = 1.0,
	}
end

local function clamp(n: number, minVal: number, maxVal: number): number
	if n < minVal then
		return minVal
	elseif n > maxVal then
		return maxVal
	end
	return n
end

function SettingsManager.new(compat: any)
	local self = setmetatable({}, SettingsManager)
	self._compat = compat
	self._data = cloneDefaults()
	self._availableModels = table.clone(SettingsManager.DEFAULT_MODELS)
	self._listeners = {} :: { (SettingsData) -> () }
	self.PersistenceEnabled = compat.Capabilities.filesystem.available == true
	self:Load()
	return self
end

function SettingsManager:_sanitizeAndApply(raw: { [string]: any })
	local defaults = cloneDefaults()
	if type(raw.apiKey) == "string" then
		self._data.apiKey = (string.gsub(raw.apiKey, "^%s*(.-)%s*$", "%1"))
	end
	if type(raw.model) == "string" and raw.model ~= "" then
		local cleanModel = (string.gsub(raw.model, "^%s*(.-)%s*$", "%1"))
		cleanModel = (string.gsub(cleanModel, "^models/", ""))
		self._data.model = DEPRECATED_MODEL_MIGRATIONS[cleanModel] or cleanModel
	else
		self._data.model = defaults.model
	end
	if type(raw.temperature) == "number" then
		self._data.temperature = clamp(raw.temperature, 0.0, 2.0)
	end
	if type(raw.maxOutputTokens) == "number" then
		self._data.maxOutputTokens = math.floor(clamp(raw.maxOutputTokens, 256, 32768))
	end
	if type(raw.maxContextChars) == "number" then
		self._data.maxContextChars = math.floor(clamp(raw.maxContextChars, 2000, 60000))
	end
	if type(raw.maxTreeDepth) == "number" then
		self._data.maxTreeDepth = math.floor(clamp(raw.maxTreeDepth, 2, 12))
	end
	if type(raw.maxChildrenPerNode) == "number" then
		self._data.maxChildrenPerNode = math.floor(clamp(raw.maxChildrenPerNode, 10, 200))
	end
	if type(raw.includeScriptSources) == "boolean" then
		self._data.includeScriptSources = raw.includeScriptSources
	end
	if type(raw.autoAttachContext) == "boolean" then
		self._data.autoAttachContext = raw.autoAttachContext
	end
	if type(raw.autoFallbackOnOverload) == "boolean" then
		self._data.autoFallbackOnOverload = raw.autoFallbackOnOverload
	end
	if type(raw.confirmBeforeRun) == "boolean" then
		self._data.confirmBeforeRun = raw.confirmBeforeRun
	end
	if type(raw.thinkingMode) == "string" and (raw.thinkingMode == "fast" or raw.thinkingMode == "balanced" or raw.thinkingMode == "deep") then
		self._data.thinkingMode = raw.thinkingMode
	end
	if type(raw.requestTimeoutSec) == "number" then
		self._data.requestTimeoutSec = math.floor(clamp(raw.requestTimeoutSec, 5, 180))
	end
	if type(raw.useHttpTimeoutGuard) == "boolean" then
		self._data.useHttpTimeoutGuard = raw.useHttpTimeoutGuard
	end
	if type(raw.systemPrompt) == "string" and raw.systemPrompt ~= "" then
		self._data.systemPrompt = raw.systemPrompt
	end
	if type(raw.uiScale) == "number" then
		self._data.uiScale = clamp(raw.uiScale, 0.65, 1.4)
	end
end

function SettingsManager:Load(): (boolean, string?)
	if not self.PersistenceEnabled then
		return false, "Filesystem unavailable; running with session memory"
	end
	local okRead, content = self._compat:ReadFile(CONFIG_PATH)
	if not okRead then
		return false, content
	end
	local okJson, parsed = self._compat:JsonDecode(content)
	if not okJson or type(parsed) ~= "table" then
		return false, "Corrupted settings JSON"
	end
	self:_sanitizeAndApply(parsed)
	return true, nil
end

function SettingsManager:Save(): (boolean, string?)
	if not self.PersistenceEnabled then
		return false, "Filesystem unavailable; settings saved in memory only"
	end
	local okJson, encoded = self._compat:JsonEncode(self._data)
	if not okJson then
		return false, encoded
	end
	return self._compat:WriteFile(CONFIG_PATH, encoded)
end

function SettingsManager:GetAll(): SettingsData
	return table.clone(self._data)
end

function SettingsManager:Get(key: string): any
	return (self._data :: any)[key]
end

function SettingsManager:Set(key: string, value: any): (boolean, string?)
	self:_sanitizeAndApply({ [key] = value })
	self:_notify()
	return self:Save()
end

function SettingsManager:Update(patch: { [string]: any }): (boolean, string?)
	self:_sanitizeAndApply(patch)
	self:_notify()
	return self:Save()
end

function SettingsManager:Reset(): (boolean, string?)
	local preservedKey = self._data.apiKey
	self._data = cloneDefaults()
	self._data.apiKey = preservedKey
	self:_notify()
	return self:Save()
end

function SettingsManager:HasApiKey(): boolean
	return type(self._data.apiKey) == "string" and #self._data.apiKey >= 10
end

function SettingsManager:GetMaskedApiKey(): string
	local k = self._data.apiKey
	if not k or k == "" then
		return "(not set)"
	end
	if #k <= 8 then
		return string.rep("*", #k)
	end
	return string.sub(k, 1, 4) .. string.rep("*", #k - 8) .. string.sub(k, -4)
end

function SettingsManager:SetAvailableModels(models: { string })
	if type(models) ~= "table" or #models == 0 then
		return
	end
	self._availableModels = table.clone(models)
	self:_notify()
end

function SettingsManager:GetAvailableModels(): { string }
	return table.clone(self._availableModels)
end

function SettingsManager:ExportSafeJson(): string
	local safeCopy = self:GetAll()
	safeCopy.apiKey = "[REDACTED]"
	local ok, encoded = self._compat:JsonEncode(safeCopy)
	return if ok then encoded else "{}"
end

function SettingsManager:OnChanged(callback: (SettingsData) -> ()): () -> ()
	table.insert(self._listeners, callback)
	return function()
		local idx = table.find(self._listeners, callback)
		if idx then
			table.remove(self._listeners, idx)
		end
	end
end

function SettingsManager:_notify()
	local snapshot = self:GetAll()
	for _, cb in ipairs(self._listeners) do
		pcall(cb, snapshot)
	end
end

return SettingsManager
