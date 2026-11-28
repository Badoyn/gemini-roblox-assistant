--!strict
-- init.luau: Entry point and modular loader for Gemini AI Roblox Assistant.
-- Supports: (1) Pre-bundled modules table, (2) Executor local workspace files via readfile,
-- and (3) Optional remote baseUrl via request/HttpGet.

local MODULE_PATHS: { [string]: string } = {
	CompatibilityLayer = "src/core/CompatibilityLayer.luau",
	SettingsManager = "src/core/SettingsManager.luau",
	HistoryManager = "src/core/HistoryManager.luau",
	GeminiClient = "src/ai/GeminiClient.luau",
	ContextAnalyzer = "src/ai/ContextAnalyzer.luau",
	CodeGenerator = "src/ai/CodeGenerator.luau",
	Explorer = "src/features/Explorer.luau",
	ScriptEditor = "src/features/ScriptEditor.luau",
	Theme = "src/ui/Theme.luau",
	MarkdownRenderer = "src/ui/MarkdownRenderer.luau",
	WindUIAdapter = "src/ui/WindUIAdapter.luau",
	UIController = "src/ui/UIController.luau",
}

local __GEMINI_PRELOADED: { [string]: () -> any }? = nil

local function getEnv(): { [string]: any }
	local ok, e = pcall(getfenv, getEnv)
	if ok and type(e) == "table" then
		return e
	end
	if type(_G) == "table" then
		return _G :: any
	end
	return {}
end

export type LoaderOptions = {
	preloaded: { [string]: () -> any }?,
	baseFolder: string?,
	remoteBaseUrl: string?,
	customEnv: { [string]: any }?,
}

local function createModuleLoader(options: LoaderOptions?)
	local opts: LoaderOptions = (options or {}) :: any
	local env = getEnv()
	local cache = {} :: { [string]: any }
	local preloaded = opts.preloaded or __GEMINI_PRELOADED or (env.__GEMINI_MODULES :: { [string]: () -> any }?)
	local baseFolder = opts.baseFolder or "GeminiAssistant"

	local function loadModule(name: string): any
		if cache[name] ~= nil then
			return cache[name]
		end

		local preloadedFn: any = if preloaded then preloaded[name] else nil
		if type(preloadedFn) == "function" then
			local mod = (preloadedFn :: () -> any)()
			cache[name] = mod
			return mod
		end

		local relPath = MODULE_PATHS[name]
		if not relPath then
			error("Unknown module: " .. tostring(name))
		end

		local loadFn: any = env.loadstring or (_G :: any).loadstring
		if type(loadFn) ~= "function" then
			error("loadstring is required to dynamically load module: " .. name)
		end

		-- Try local executor filesystem first
		local readFn: any = env.readfile or (_G :: any).readfile
		local isFileFn: any = env.isfile or (_G :: any).isfile
		if type(readFn) == "function" then
			local candidates = {
				baseFolder .. "/" .. relPath,
				relPath,
			}
			for _, candidate in ipairs(candidates) do
				local exists = true
				if type(isFileFn) == "function" then
					local okEx, resEx = pcall(isFileFn, candidate)
					exists = okEx and resEx == true
				end
				if exists then
					local okRead, source = pcall(readFn, candidate)
					if okRead and type(source) == "string" then
						local chunk, err = loadFn(source, "@" .. candidate)
						if type(chunk) ~= "function" then
							error("Failed compiling " .. candidate .. ": " .. tostring(err))
						end
						local mod = (chunk :: () -> any)()
						cache[name] = mod
						return mod
					end
				end
			end
		end

		-- Optional remote fetch fallback if explicitly configured by user
		if type(opts.remoteBaseUrl) == "string" and opts.remoteBaseUrl ~= "" then
			local reqFn: any = env.request or env.http_request or (type(env.syn) == "table" and env.syn.request)
			local url = opts.remoteBaseUrl .. "/" .. relPath
			if type(reqFn) == "function" then
				local okHttp, resp = pcall(reqFn, { Url = url, Method = "GET" })
				if okHttp and type(resp) == "table" and type(resp.Body) == "string" and resp.Body ~= "" then
					local chunk, err = loadFn(resp.Body, "@" .. url)
					if type(chunk) ~= "function" then
						error("Failed compiling remote " .. url .. ": " .. tostring(err))
					end
					local mod = (chunk :: () -> any)()
					cache[name] = mod
					return mod
				end
			end
		end

		error("Could not load module '" .. name .. "' from bundle, local filesystem, or remoteBaseUrl")
	end

	return loadModule
end

local _activeInstance: any = nil

local function bootstrap(options: LoaderOptions?)
	local gTable: any = if type(_G) == "table" then _G else nil
	local existing = _activeInstance
	if not existing and gTable then
		local okGet, val = pcall(function()
			return gTable.__GeminiAssistantInstance
		end)
		if okGet then
			existing = val
		end
	end
	-- Cleanly tear down previous assistant instance if relaunched
	if type(existing) == "table" and type(existing.Destroy) == "function" then
		pcall(function()
			(existing.Destroy :: () -> ())()
		end)
	end

	local loadMod = createModuleLoader(options)

	local CompatibilityLayer = loadMod("CompatibilityLayer")
	local SettingsManager = loadMod("SettingsManager")
	local HistoryManager = loadMod("HistoryManager")
	local GeminiClient = loadMod("GeminiClient")
	local ContextAnalyzer = loadMod("ContextAnalyzer")
	local CodeGenerator = loadMod("CodeGenerator")
	local Explorer = loadMod("Explorer")
	local ScriptEditor = loadMod("ScriptEditor")
	local Theme = loadMod("Theme")
	local MarkdownRenderer = loadMod("MarkdownRenderer")
	local WindUIAdapter = loadMod("WindUIAdapter")
	local UIController = loadMod("UIController")

	local compat = CompatibilityLayer.new(if options then options.customEnv else nil)
	local settings = SettingsManager.new(compat)
	local history = HistoryManager.new(compat)
	local gemini = GeminiClient.new(compat, settings)
	local analyzer = ContextAnalyzer.new(compat, settings)
	local codeGen = CodeGenerator.new(compat, settings, history, gemini, analyzer)
	local explorer = Explorer.new(compat)
	local editor = ScriptEditor.new(compat, history)
	local theme = Theme.new(compat)
	local markdown = MarkdownRenderer.new(theme, compat, ScriptEditor.HighlightLuau)

	local ui = UIController.new({
		compat = compat,
		settings = settings,
		history = history,
		gemini = gemini,
		analyzer = analyzer,
		codeGen = codeGen,
		explorer = explorer,
		editor = editor,
		theme = theme,
		markdown = markdown,
		windUIAdapter = WindUIAdapter,
	})

	local handle: any = nil
	handle = {
		Compat = compat,
		Settings = settings,
		History = history,
		Gemini = gemini,
		Analyzer = analyzer,
		CodeGenerator = codeGen,
		Explorer = explorer,
		Editor = editor,
		UI = ui,
		Destroy = function()
			ui:Destroy()
			if _activeInstance == handle then
				_activeInstance = nil
			end
			pcall(function()
				if gTable and not table.isfrozen(gTable) and gTable.__GeminiAssistantInstance == handle then
					gTable.__GeminiAssistantInstance = nil
				end
			end)
		end,
	}

	_activeInstance = handle
	pcall(function()
		if gTable and not table.isfrozen(gTable) then
			gTable.__GeminiAssistantInstance = handle
		end
	end)
	return handle
end

-- Auto-start when executed directly in a Roblox Executor (unless loaded purely as library)
local autoInstance: any = nil
local rootEnv = getEnv()
if rootEnv.game ~= nil and not rootEnv.__GEMINI_NO_AUTOSTART then
	autoInstance = bootstrap()
end

return {
	bootstrap = bootstrap,
	createModuleLoader = createModuleLoader,
	instance = autoInstance,
}
