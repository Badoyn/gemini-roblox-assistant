--!strict
-- WindUIAdapter: Safely loads the official Footagesus/WindUI library in Roblox executors
-- using CompatibilityLayer (with optional local FS cache) and fails gracefully offline.

local WindUIAdapter = {}

WindUIAdapter.PRIMARY_URL = "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"
WindUIAdapter.FALLBACK_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"
local CACHE_PATH = "GeminiAssistant/cache/windui_main.lua"

local function isValidWindUI(lib: any): boolean
	return type(lib) == "table" and type(lib.CreateWindow) == "function"
end

function WindUIAdapter.Load(compat: any, injectedLib: any?): (any?, string)
	if isValidWindUI(injectedLib) then
		return injectedLib, "injected"
	end

	local globalLib = compat:GetGlobal("WindUI")
	if isValidWindUI(globalLib) then
		return globalLib, "global"
	end

	if not compat.Capabilities.loadstring.available then
		return nil, "loadstring unavailable"
	end

	local sourceCode: string? = nil
	local origin = "none"

	-- 1. Try local cache if FS is available
	if compat.Capabilities.filesystem.available then
		local okRead, cached = compat:ReadFile(CACHE_PATH)
		if okRead and type(cached) == "string" and #cached > 10000 then
			sourceCode = cached
			origin = "cache"
		end
	end

	-- 2. Try downloading official WindUI bundle via probed HTTP adapter
	if not sourceCode and compat.Capabilities.http.available then
		for _, url in ipairs({ WindUIAdapter.PRIMARY_URL, WindUIAdapter.FALLBACK_URL }) do
			local resp = compat:HttpRequest({
				Url = url,
				Method = "GET",
				TimeoutSeconds = 20,
			})
			if resp.Success and type(resp.Body) == "string" and #resp.Body > 10000 then
				sourceCode = resp.Body
				origin = url
				if compat.Capabilities.filesystem.available then
					compat:WriteFile(CACHE_PATH, resp.Body)
				end
				break
			end
		end
	end

	-- 3. Try game:HttpGet fallback if executor provides HttpGet without request()
	if not sourceCode then
		local g = compat:GetGame()
		if g and type(g.HttpGet) == "function" then
			for _, url in ipairs({ WindUIAdapter.PRIMARY_URL, WindUIAdapter.FALLBACK_URL }) do
				local okGet, body = pcall(function()
					return g:HttpGet(url)
				end)
				if okGet and type(body) == "string" and #body > 10000 then
					sourceCode = body
					origin = "HttpGet"
					break
				end
			end
		end
	end

	if not sourceCode then
		return nil, "WindUI unavailable offline; using built-in WindUI-styled shell"
	end

	local okCompile, fn, compErr = compat:CompileLuau(sourceCode, "WindUI_Official")
	if not okCompile or not fn then
		return nil, "WindUI compile error: " .. tostring(compErr)
	end

	local okExec, libOrErr = pcall(fn)
	if not okExec or not isValidWindUI(libOrErr) then
		return nil, "WindUI init error: " .. tostring(libOrErr)
	end

	return libOrErr, origin
end

return WindUIAdapter
