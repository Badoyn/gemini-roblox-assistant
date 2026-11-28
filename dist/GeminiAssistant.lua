--!nocheck
-- Gemini AI Roblox Assistant (Bundled Distribution)
-- Generated from modular sources in src/ via tools/build_bundle.py

local __GEMINI_MODULES = {}

__GEMINI_MODULES["CompatibilityLayer"] = function()
	-- CompatibilityLayer: Probing and safe abstraction over Roblox Client & Executor APIs.
	-- Never assumes compatibility across different executors; probes every capability explicitly.

	type CapabilityProbe = {
		available: boolean,
		provider: string?,
		note: string?,
	}

	type HttpRequestOptions = {
		Url: string,
		Method: string?,
		Headers: { [string]: string }?,
		Body: string?,
		TimeoutSeconds: number?,
		UseTimeoutGuard: boolean?,
	}

	type HttpResponse = {
		Success: boolean,
		StatusCode: number,
		StatusMessage: string,
		Headers: { [string]: string },
		Body: string,
		Error: string?,
	}

	local CompatibilityLayer = {}
	CompatibilityLayer.__index = CompatibilityLayer

	local function getDefaultEnv(): { [string]: any }
		local ok, env = pcall(getfenv, getDefaultEnv)
		if ok and type(env) == "table" then
			return env
		end
		if type(_G) == "table" then
			return _G :: { [string]: any }
		end
		return {}
	end

	local function resolvePath(root: { [string]: any }, dottedPath: string): any
		local current: any = root
		for segment in string.gmatch(dottedPath, "[^%.]+") do
			if type(current) ~= "table" then
				return nil
			end
			local ok, val = pcall(function()
				return current[segment]
			end)
			if not ok or val == nil then
				return nil
			end
			current = val
		end
		return current
	end

	-- Pure Luau JSON encoder/decoder fallback for environments lacking HttpService
	local JsonCodec = {}

	local ESCAPE_MAP: { [string]: string } = {
		['"'] = '\\"',
		["\\"] = "\\\\",
		["\b"] = "\\b",
		["\f"] = "\\f",
		["\n"] = "\\n",
		["\r"] = "\\r",
		["\t"] = "\\t",
	}

	local function escapeJsonString(s: string): string
		return (string.gsub(s, '[%z\1-\31\\"]', function(c: string): string
			local mapped = ESCAPE_MAP[c]
			if mapped then
				return mapped
			end
			return string.format("\\u%04x", string.byte(c))
		end))
	end

	local function isArrayTable(t: { [any]: any }): (boolean, number)
		local maxIndex = 0
		local count = 0
		for k in pairs(t) do
			if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
				return false, 0
			end
			if k > maxIndex then
				maxIndex = k
			end
			count += 1
		end
		if maxIndex > count * 2 and maxIndex > 16 then
			return false, 0
		end
		return true, maxIndex
	end

	function JsonCodec.encode(value: any, seen: { [any]: boolean }?): string
		local t = typeof(value)
		if value == nil then
			return "null"
		elseif t == "boolean" then
			return if value then "true" else "false"
		elseif t == "number" then
			if value ~= value or value == math.huge or value == -math.huge then
				return "null"
			end
			return tostring(value)
		elseif t == "string" then
			return '"' .. escapeJsonString(value) .. '"'
		elseif t == "table" then
			local visited: { [any]: boolean } = seen or ({} :: { [any]: boolean })
			if visited[value] then
				error("Circular table reference in JSON encode")
			end
			visited[value] = true

			local isArr, maxIdx = isArrayTable(value)
			local parts = {}
			if isArr and maxIdx > 0 then
				for i = 1, maxIdx do
					table.insert(parts, JsonCodec.encode(value[i], visited))
				end
				visited[value] = nil
				return "[" .. table.concat(parts, ",") .. "]"
			else
				-- Empty table encodes as [] if no keys, or {} when object; {} is safer for Gemini configs
				local hasKeys = false
				for k, v in pairs(value) do
					hasKeys = true
					table.insert(parts, '"' .. escapeJsonString(tostring(k)) .. '":' .. JsonCodec.encode(v, visited))
				end
				visited[value] = nil
				if not hasKeys then
					return "{}"
				end
				return "{" .. table.concat(parts, ",") .. "}"
			end
		else
			return '"' .. escapeJsonString(tostring(value)) .. '"'
		end
	end

	function JsonCodec.decode(str: string): any
		local pos = 1
		local len = #str

		local function skipWs()
			while pos <= len do
				local b = string.byte(str, pos)
				if b == 32 or b == 9 or b == 10 or b == 13 then
					pos += 1
				else
					break
				end
			end
		end

		local parseValue: () -> any

		local function utf8FromCodepoint(cp: number): string
			if cp < 0x80 then
				return string.char(cp)
			elseif cp < 0x800 then
				return string.char(0xC0 + math.floor(cp / 64), 0x80 + (cp % 64))
			elseif cp < 0x10000 then
				return string.char(
					0xE0 + math.floor(cp / 4096),
					0x80 + (math.floor(cp / 64) % 64),
					0x80 + (cp % 64)
				)
			else
				return string.char(
					0xF0 + math.floor(cp / 262144),
					0x80 + (math.floor(cp / 4096) % 64),
					0x80 + (math.floor(cp / 64) % 64),
					0x80 + (cp % 64)
				)
			end
		end

		local function parseString(): string
			pos += 1 -- skip opening quote
			local out = {}
			while pos <= len do
				local ch = string.sub(str, pos, pos)
				if ch == '"' then
					pos += 1
					return table.concat(out)
				elseif ch == "\\" then
					pos += 1
					local esc = string.sub(str, pos, pos)
					pos += 1
					if esc == '"' or esc == "\\" or esc == "/" then
						table.insert(out, esc)
					elseif esc == "b" then
						table.insert(out, "\b")
					elseif esc == "f" then
						table.insert(out, "\f")
					elseif esc == "n" then
						table.insert(out, "\n")
					elseif esc == "r" then
						table.insert(out, "\r")
					elseif esc == "t" then
						table.insert(out, "\t")
					elseif esc == "u" then
						local hex = string.sub(str, pos, pos + 3)
						local cp = tonumber(hex, 16)
						if not cp then
							error("Invalid \\u escape at position " .. tostring(pos))
						end
						pos += 4
						if cp >= 0xD800 and cp <= 0xDBFF and string.sub(str, pos, pos + 1) == "\\u" then
							local lowHex = string.sub(str, pos + 2, pos + 5)
							local low = tonumber(lowHex, 16)
							if low and low >= 0xDC00 and low <= 0xDFFF then
								pos += 6
								cp = 0x10000 + ((cp - 0xD800) * 1024) + (low - 0xDC00)
							end
						end
						table.insert(out, utf8FromCodepoint(cp))
					else
						error("Invalid JSON escape \\" .. esc)
					end
				else
					table.insert(out, ch)
					pos += 1
				end
			end
			error("Unterminated JSON string")
		end

		local function parseNumber(): number
			local startPos = pos
			local match = string.match(str, "^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
			if not match or match == "" then
				error("Invalid JSON number at position " .. tostring(startPos))
			end
			pos += #match
			local num = tonumber(match)
			if not num then
				error("Failed to parse JSON number: " .. match)
			end
			return num
		end

		local function parseArray(): { any }
			pos += 1 -- [
			local arr = {}
			skipWs()
			if string.sub(str, pos, pos) == "]" then
				pos += 1
				return arr
			end
			local idx = 1
			while true do
				skipWs()
				arr[idx] = parseValue()
				idx += 1
				skipWs()
				local nextChar = string.sub(str, pos, pos)
				if nextChar == "," then
					pos += 1
				elseif nextChar == "]" then
					pos += 1
					return arr
				else
					error("Expected ',' or ']' in JSON array at position " .. tostring(pos))
				end
			end
		end

		local function parseObject(): { [string]: any }
			pos += 1 -- {
			local obj: { [string]: any } = {}
			skipWs()
			if string.sub(str, pos, pos) == "}" then
				pos += 1
				return obj
			end
			while true do
				skipWs()
				if string.sub(str, pos, pos) ~= '"' then
					error("Expected string key in JSON object at position " .. tostring(pos))
				end
				local key = parseString()
				skipWs()
				if string.sub(str, pos, pos) ~= ":" then
					error("Expected ':' in JSON object at position " .. tostring(pos))
				end
				pos += 1
				skipWs()
				obj[key] = parseValue()
				skipWs()
				local nextChar = string.sub(str, pos, pos)
				if nextChar == "," then
					pos += 1
				elseif nextChar == "}" then
					pos += 1
					return obj
				else
					error("Expected ',' or '}' in JSON object at position " .. tostring(pos))
				end
			end
		end

		parseValue = function(): any
			skipWs()
			local ch = string.sub(str, pos, pos)
			if ch == '"' then
				return parseString()
			elseif ch == "{" then
				return parseObject()
			elseif ch == "[" then
				return parseArray()
			elseif ch == "t" and string.sub(str, pos, pos + 3) == "true" then
				pos += 4
				return true
			elseif ch == "f" and string.sub(str, pos, pos + 4) == "false" then
				pos += 5
				return false
			elseif ch == "n" and string.sub(str, pos, pos + 3) == "null" then
				pos += 4
				return nil
			elseif ch == "-" or (ch >= "0" and ch <= "9") then
				return parseNumber()
			else
				error("Unexpected JSON token '" .. ch .. "' at position " .. tostring(pos))
			end
		end

		local result = parseValue()
		skipWs()
		if pos <= len then
			error("Trailing characters in JSON at position " .. tostring(pos))
		end
		return result
	end

	function CompatibilityLayer.new(customEnv: { [string]: any }?)
		local self: any = setmetatable({}, CompatibilityLayer)
		self._useHostGlobals = (customEnv == nil)
		self._env = customEnv or getDefaultEnv()
		self._genv = nil :: { [string]: any }?
		if self._useHostGlobals then
			local okGenv, genvFn = pcall(function()
				return self._env.getgenv or (_G :: any).getgenv
			end)
			if okGenv and type(genvFn) == "function" then
				local okRes, genvTbl = pcall(genvFn)
				if okRes and type(genvTbl) == "table" then
					self._genv = genvTbl
				end
			end
		end
		self._resolved = {} :: { [string]: any }
		self._serviceCache = {} :: { [string]: any }
		self.Capabilities = {} :: { [string]: CapabilityProbe }
		self.ExecutorInfo = { name = "Unknown Executor", version = "unknown", detected = false }

		self:_probeAll()
		return self
	end

	function CompatibilityLayer:_getGlobal(path: string): any
		local v = resolvePath(self._env, path)
		if v ~= nil then
			return v
		end
		if self._useHostGlobals then
			if self._genv then
				local gv = resolvePath(self._genv, path)
				if gv ~= nil then
					return gv
				end
			end
			if self._env ~= (_G :: any) and type(_G) == "table" then
				return resolvePath(_G :: any, path)
			end
		end
		return nil
	end

	function CompatibilityLayer:_probeFunction(candidates: { string }): (any, string?)
		for _, name in ipairs(candidates) do
			local fn = self:_getGlobal(name)
			if type(fn) == "function" then
				return fn, name
			end
		end
		return nil, nil
	end

	function CompatibilityLayer:_probeAll()
		-- 1. Executor identity
		local idFn, idName = self:_probeFunction({ "identifyexecutor", "getexecutorname" })
		if idFn then
			local ok, name, ver = pcall(idFn)
			if ok and type(name) == "string" and name ~= "" then
				self.ExecutorInfo = {
					name = name,
					version = if ver ~= nil then tostring(ver) else "unknown",
					detected = true,
					provider = idName,
				}
			end
		end

		-- 2. cloneref
		local cloneFn, cloneName = self:_probeFunction({ "cloneref" })
		self._resolved.cloneref = cloneFn
		self.Capabilities.cloneref = {
			available = cloneFn ~= nil,
			provider = cloneName,
		}

		-- 3. HTTP Request (never uses HttpService directly because client HttpService blocks external calls)
		local httpFn, httpName = self:_probeFunction({
			"request",
			"http_request",
			"http.request",
			"syn.request",
			"fluxus.request",
		})
		self._resolved.httpRequest = httpFn
		self.Capabilities.http = {
			available = httpFn ~= nil,
			provider = httpName,
			note = if httpFn
				then nil
				else "Checked request, http_request, http.request, syn.request, fluxus.request",
		}

		-- 4. Filesystem
		local fsRead, fsReadName = self:_probeFunction({ "readfile" })
		local fsWrite, fsWriteName = self:_probeFunction({ "writefile" })
		local fsIsFile = self:_probeFunction({ "isfile" })
		local fsIsFolder = self:_probeFunction({ "isfolder" })
		local fsMakeFolder = self:_probeFunction({ "makefolder" })
		local fsListFiles = self:_probeFunction({ "listfiles" })
		local fsDelFile = self:_probeFunction({ "delfile" })

		self._resolved.readfile = fsRead
		self._resolved.writefile = fsWrite
		self._resolved.isfile = fsIsFile
		self._resolved.isfolder = fsIsFolder
		self._resolved.makefolder = fsMakeFolder
		self._resolved.listfiles = fsListFiles
		self._resolved.delfile = fsDelFile

		local fsAvailable = (fsRead ~= nil) and (fsWrite ~= nil)
		self.Capabilities.filesystem = {
			available = fsAvailable,
			provider = if fsAvailable and fsReadName and fsWriteName then (fsReadName .. "+" .. fsWriteName) else nil,
			note = if fsAvailable then nil else "readfile/writefile missing; using in-memory fallback",
		}

		-- 5. GUI Protection & Hosting
		local gethuiFn, gethuiName = self:_probeFunction({ "gethui" })
		local protectFn, protectName = self:_probeFunction({ "syn.protect_gui", "protectgui", "protect_gui" })
		self._resolved.gethui = gethuiFn
		self._resolved.protectgui = protectFn

		local coreGuiAccessible = false
		local coreGui = self:GetService("CoreGui")
		if coreGui then
			local okTest = pcall(function()
				return coreGui.Name
			end)
			coreGuiAccessible = okTest
		end

		self.Capabilities.guiProtect = {
			available = (gethuiFn ~= nil) or (protectFn ~= nil) or coreGuiAccessible,
			provider = gethuiName or protectName or (if coreGuiAccessible then "CoreGui" else "PlayerGui"),
			note = if not gethuiFn and not protectFn and not coreGuiAccessible
				then "Using PlayerGui fallback"
				else nil,
		}

		-- 6. Clipboard
		local clipFn, clipName = self:_probeFunction({ "setclipboard", "toclipboard", "Clipboard.set" })
		self._resolved.setclipboard = clipFn
		self.Capabilities.clipboard = {
			available = clipFn ~= nil,
			provider = clipName,
			note = if clipFn then nil else "Manual copy modal fallback enabled",
		}

		-- 7. Script inspection (decompile / bytecode)
		local decompileFn, decompileName = self:_probeFunction({ "decompile" })
		local bytecodeFn, bytecodeName = self:_probeFunction({ "getscriptbytecode" })
		self._resolved.decompile = decompileFn
		self._resolved.getscriptbytecode = bytecodeFn
		self.Capabilities.decompile = {
			available = decompileFn ~= nil,
			provider = decompileName or bytecodeName,
			note = if decompileFn
				then nil
				else (if bytecodeFn
					then "Only getscriptbytecode available; source decompilation unsupported"
					else "No decompile() in executor; only readable .Source or metadata will be shown"),
		}

		-- 8. Reflection / hidden properties / nil instances
		local getPropsFn, getPropsName = self:_probeFunction({ "getproperties" })
		local getHiddenFn, getHiddenName = self:_probeFunction({ "gethiddenproperty" })
		local getNilFn, getNilName = self:_probeFunction({ "getnilinstances" })
		self._resolved.getproperties = getPropsFn
		self._resolved.gethiddenproperty = getHiddenFn
		self._resolved.getnilinstances = getNilFn

		self.Capabilities.reflection = {
			available = (getPropsFn ~= nil) or (getHiddenFn ~= nil),
			provider = getPropsName or getHiddenName,
			note = if getPropsFn then nil else "Using safe curated ClassName property registry",
		}
		self.Capabilities.nilInstances = {
			available = getNilFn ~= nil,
			provider = getNilName,
		}

		-- 9. loadstring
		local loadFn, loadName = self:_probeFunction({ "loadstring" })
		self._resolved.loadstring = loadFn
		self.Capabilities.loadstring = {
			available = loadFn ~= nil,
			provider = loadName,
			note = if loadFn then nil else "Syntax check and manual Run disabled",
		}

		-- 10. Luau runtime helpers
		self.Capabilities.luau = {
			available = (type(self:_getGlobal("string")) == "table") and (type(self:_getGlobal("table")) == "table"),
			provider = self:_getGlobal("_VERSION") or "Luau",
		}
	end

	function CompatibilityLayer:GetGame(): any
		return self:_getGlobal("game")
	end

	function CompatibilityLayer:GetGlobal(name: string): any
		return self:_getGlobal(name)
	end

	function CompatibilityLayer:GetService(serviceName: string): any
		if self._serviceCache[serviceName] ~= nil then
			return self._serviceCache[serviceName]
		end
		local g = self:GetGame()
		if not g then
			return nil
		end
		local ok, svc = pcall(function()
			return g:GetService(serviceName)
		end)
		if not ok or svc == nil then
			return nil
		end
		if self._resolved.cloneref then
			local okClone, cloned = pcall(self._resolved.cloneref, svc)
			if okClone and cloned ~= nil then
				svc = cloned
			end
		end
		self._serviceCache[serviceName] = svc
		return svc
	end

	function CompatibilityLayer:NewInstance(className: string, parent: any?): any
		local instLib = self:_getGlobal("Instance")
		if type(instLib) ~= "table" and type(instLib) ~= "userdata" then
			error("Instance.new unavailable in current environment")
		end
		local inst = instLib.new(className)
		if parent ~= nil then
			inst.Parent = parent
		end
		return inst
	end

	function CompatibilityLayer:GetEnum(): any
		return self:_getGlobal("Enum")
	end

	function CompatibilityLayer:Clock(): number
		local osLib = self:_getGlobal("os")
		if type(osLib) == "table" and type(osLib.clock) == "function" then
			return osLib.clock()
		end
		local tickFn = self:_getGlobal("tick")
		if type(tickFn) == "function" then
			return (tickFn :: () -> number)()
		end
		return 0
	end

	function CompatibilityLayer:Spawn(fn: (...any) -> (), ...: any)
		local taskLib = self:_getGlobal("task")
		if type(taskLib) == "table" and type(taskLib.spawn) == "function" then
			return taskLib.spawn(fn, ...)
		end
		local args = table.pack(...)
		local co = coroutine.create(function()
			fn(table.unpack(args, 1, args.n))
		end)
		local ok, err = coroutine.resume(co)
		if not ok then
			-- Surface async failure safely via warn/print without crashing caller
			local warnFn: (string) -> () = self:_getGlobal("warn") or print
			warnFn("[GeminiAssistant Async Error]: " .. tostring(err))
		end
		return co
	end

	function CompatibilityLayer:Wait(seconds: number?)
		local dur = seconds or 0
		local taskLib = self:_getGlobal("task")
		if type(taskLib) == "table" and type(taskLib.wait) == "function" then
			return taskLib.wait(dur)
		end
		-- Fallback for non-Roblox CLI tests: avoid spinning CPU
		return dur
	end

	function CompatibilityLayer:JsonEncode(value: any): (boolean, string)
		local httpSvc = self:GetService("HttpService")
		if httpSvc and type(httpSvc.JSONEncode) == "function" then
			local ok, encoded = pcall(function()
				return httpSvc:JSONEncode(value)
			end)
			if ok and type(encoded) == "string" then
				return true, encoded
			end
		end
		local okFallback, encodedFallback = pcall(JsonCodec.encode, value)
		if okFallback then
			return true, encodedFallback
		end
		return false, tostring(encodedFallback)
	end

	function CompatibilityLayer:JsonDecode(jsonStr: string): (boolean, any)
		if type(jsonStr) ~= "string" or jsonStr == "" then
			return false, "Empty JSON string"
		end
		local httpSvc = self:GetService("HttpService")
		if httpSvc and type(httpSvc.JSONDecode) == "function" then
			local ok, decoded = pcall(function()
				return httpSvc:JSONDecode(jsonStr)
			end)
			if ok then
				return true, decoded
			end
		end
		local okFallback, decodedFallback = pcall(JsonCodec.decode, jsonStr)
		if okFallback then
			return true, decodedFallback
		end
		return false, tostring(decodedFallback)
	end

	function CompatibilityLayer:HttpRequest(options: HttpRequestOptions): HttpResponse
		local httpFn = self._resolved.httpRequest
		if not httpFn then
			return {
				Success = false,
				StatusCode = 0,
				StatusMessage = "HTTP Unavailable",
				Headers = {},
				Body = "",
				Error = "Executor does not expose request / http_request / syn.request / http.request",
			}
		end

		local payload = {
			Url = options.Url,
			Method = options.Method or "GET",
			Headers = options.Headers or {},
			Body = options.Body,
		}

		local timeoutSec = options.TimeoutSeconds or 60
		local done = false
		local okCall = false
		local rawResp: any = nil

		-- Run executor HTTP directly on caller coroutine by default so executors whose request()
		-- C hook binds/yields the calling thread do not stall inside a nested task.spawn wrapper.
		local taskLib = self:_getGlobal("task")
		if options.UseTimeoutGuard == true and type(taskLib) == "table" and type(taskLib.spawn) == "function" and type(taskLib.wait) == "function" then
			taskLib.spawn(function()
				okCall, rawResp = pcall(httpFn, payload)
				done = true
			end)
			local startTime: number = self:Clock()
			while not done do
				if (self:Clock() - startTime) >= timeoutSec then
					return {
						Success = false,
						StatusCode = 408,
						StatusMessage = "Request Timeout",
						Headers = {},
						Body = "",
						Error = string.format("HTTP request timed out after %.1fs", timeoutSec),
					}
				end
				taskLib.wait(0.05)
			end
		else
			okCall, rawResp = pcall(httpFn, payload)
		end

		if not okCall then
			return {
				Success = false,
				StatusCode = 0,
				StatusMessage = "Executor HTTP Error",
				Headers = {},
				Body = "",
				Error = tostring(rawResp),
			}
		end

		if type(rawResp) ~= "table" then
			return {
				Success = false,
				StatusCode = 0,
				StatusMessage = "Invalid Response",
				Headers = {},
				Body = "",
				Error = "Executor HTTP function returned non-table value: " .. typeof(rawResp),
			}
		end

		local statusCode = tonumber(rawResp.StatusCode) or 0
		local success = rawResp.Success
		if success == nil then
			success = (statusCode >= 200 and statusCode < 300)
		end

		return {
			Success = success == true,
			StatusCode = statusCode,
			StatusMessage = tostring(rawResp.StatusMessage or ""),
			Headers = if type(rawResp.Headers) == "table" then rawResp.Headers else {},
			Body = tostring(rawResp.Body or ""),
			Error = if success then nil else ("HTTP " .. tostring(statusCode)),
		}
	end

	function CompatibilityLayer:EnsureFolder(folderPath: string): boolean
		if not self.Capabilities.filesystem.available then
			return false
		end
		local isFolderFn = self._resolved.isfolder
		local makeFolderFn = self._resolved.makefolder
		if not makeFolderFn then
			return false
		end
		local parts = {}
		for part in string.gmatch(folderPath, "[^/\\]+") do
			table.insert(parts, part)
		end
		local current: string = ""
		for _, part: string in ipairs(parts) do
			current = if current == "" then part else (current .. "/" .. part)
			local exists = false
			if isFolderFn then
				local okCheck, res = pcall(isFolderFn, current)
				exists = okCheck and res == true
			end
			if not exists then
				pcall(makeFolderFn, current)
			end
		end
		return true
	end

	function CompatibilityLayer:ReadFile(path: string): (boolean, string)
		local readFn = self._resolved.readfile
		if not readFn then
			return false, "Filesystem readfile unavailable"
		end
		local isFileFn = self._resolved.isfile
		if isFileFn then
			local okExists, exists = pcall(isFileFn, path)
			if not okExists or not exists then
				return false, "File does not exist"
			end
		end
		local ok, content = pcall(readFn, path)
		if not ok or type(content) ~= "string" then
			return false, tostring(content)
		end
		return true, content
	end

	function CompatibilityLayer:WriteFile(path: string, content: string): (boolean, string?)
		local writeFn = self._resolved.writefile
		if not writeFn then
			return false, "Filesystem writefile unavailable"
		end
		local dir = string.match(path, "^(.+)/[^/]+$")
		if dir then
			self:EnsureFolder(dir)
		end
		local ok, err = pcall(writeFn, path, content)
		if not ok then
			return false, tostring(err)
		end
		return true, nil
	end

	function CompatibilityLayer:ListFiles(folderPath: string): { string }
		local listFn = self._resolved.listfiles
		if not listFn then
			return {}
		end
		local isFolderFn = self._resolved.isfolder
		if isFolderFn then
			local okExists, exists = pcall(isFolderFn, folderPath)
			if not okExists or not exists then
				return {}
			end
		end
		local ok, res = pcall(listFn, folderPath)
		if ok and type(res) == "table" then
			return res
		end
		return {}
	end

	function CompatibilityLayer:DeleteFile(path: string): (boolean, string?)
		local delFn = self._resolved.delfile
		if not delFn then
			return false, "delfile unavailable"
		end
		local ok, err = pcall(delFn, path)
		if not ok then
			return false, tostring(err)
		end
		return true, nil
	end

	function CompatibilityLayer:SetClipboard(text: string): (boolean, string?)
		local clipFn = self._resolved.setclipboard
		if not clipFn then
			return false, "Clipboard API unavailable in current executor"
		end
		local ok, err = pcall(clipFn, text)
		if not ok then
			return false, tostring(err)
		end
		return true, nil
	end

	function CompatibilityLayer:ProtectAndMountGui(screenGui: any): (any?, string)
		if self._resolved.gethui then
			local ok, hui = pcall(self._resolved.gethui)
			if ok and hui ~= nil then
				local okParent = pcall(function()
					screenGui.Parent = hui
				end)
				if okParent then
					return hui, "gethui()"
				end
			end
		end

		if self._resolved.protectgui then
			pcall(self._resolved.protectgui, screenGui)
		end

		local coreGui = self:GetService("CoreGui")
		if coreGui then
			local okCore = pcall(function()
				screenGui.Parent = coreGui
			end)
			if okCore then
				return coreGui, if self._resolved.protectgui then "protectgui+CoreGui" else "CoreGui"
			end
		end

		local players = self:GetService("Players")
		local localPlayer: any = if players then players.LocalPlayer else nil
		if localPlayer then
			local okPg, pg = pcall(function()
				return localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 3)
			end)
			if okPg and pg ~= nil then
				local okMount = pcall(function()
					screenGui.Parent = pg
				end)
				if okMount then
					return pg, "PlayerGui"
				end
			end
		end

		return nil, "Failed to mount ScreenGui"
	end

	function CompatibilityLayer:ReadScriptSource(scriptInst: any): (string?, string)
		if not scriptInst then
			return nil, "Nil instance"
		end
		local okIsLua, isLua = pcall(function()
			return scriptInst:IsA("LuaSourceContainer")
		end)
		if not okIsLua or not isLua then
			return nil, "Not a LuaSourceContainer"
		end

		local okClass, className = pcall(function()
			return scriptInst.ClassName
		end)
		className = if okClass then tostring(className) else "Script"

		-- Respect Roblox server boundaries: standard server Scripts do not replicate bytecode to client
		if className == "Script" then
			local okRunCtx, runCtx = pcall(function()
				return tostring((scriptInst :: any).RunContext)
			end)
			if not okRunCtx or not string.find(runCtx, "Client", 1, true) then
				-- Allow reading only if environment genuinely exposes .Source (e.g. Studio/test environment)
				local okDirect, directSource = pcall(function()
					return (scriptInst :: any).Source
				end)
				if okDirect and type(directSource) == "string" and directSource ~= "" then
					return directSource, "direct_source"
				end
				return nil, "Server Script source is not replicated to Roblox clients"
			end
		end

		-- Try direct .Source first (available in Studio / mocks)
		local okSource, sourceVal = pcall(function()
			return (scriptInst :: any).Source
		end)
		if okSource and type(sourceVal) == "string" and sourceVal ~= "" then
			return sourceVal, "direct_source"
		end

		-- Try executor decompile() if available
		if self._resolved.decompile then
			local okDec: boolean, decSource: any = pcall(self._resolved.decompile, scriptInst)
			if okDec and type(decSource) == "string" and decSource ~= "" then
				return decSource, "decompile"
			end
			return nil, "Decompiler failed or returned empty output"
		end

		return nil, "Source unavailable (executor lacks decompile())"
	end

	function CompatibilityLayer:CompileLuau(source: string, chunkName: string?): (boolean, ((...any) -> ...any)?, string?)
		local loadFn = self._resolved.loadstring
		if not loadFn then
			return false, nil, "loadstring unavailable in current executor"
		end
		local okCall, fnOrNil, errMsg = pcall(loadFn, source, chunkName or "GeminiAssistantChunk")
		if not okCall then
			return false, nil, tostring(fnOrNil)
		end
		if type(fnOrNil) ~= "function" then
			return false, nil, tostring(errMsg or "Syntax error")
		end
		return true, fnOrNil, nil
	end

	function CompatibilityLayer:GetCapabilitiesSummary(): string
		local lines = {
			string.format("Executor: %s (%s)", self.ExecutorInfo.name, self.ExecutorInfo.version),
		}
		local keys = { "http", "filesystem", "guiProtect", "clipboard", "decompile", "reflection", "loadstring", "cloneref" }
		for _, k in ipairs(keys) do
			local cap: CapabilityProbe? = self.Capabilities[k]
			if cap then
				local status = if cap.available then ("OK [" .. tostring(cap.provider or "yes") .. "]") else ("NO" .. (if cap.note then (" (" .. cap.note .. ")") else ""))
				table.insert(lines, string.format("- %s: %s", k, status))
			end
		end
		return table.concat(lines, "\n")
	end

	return CompatibilityLayer
end

__GEMINI_MODULES["SettingsManager"] = function()
	-- SettingsManager: Manages user configuration, Gemini model presets, and safe API key storage.

	type SettingsData = {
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
end

__GEMINI_MODULES["HistoryManager"] = function()
	-- HistoryManager: Manages Gemini chat conversation history and user-saved Luau scripts.

	type ChatMessage = {
		id: string,
		role: "user" | "model" | "system",
		content: string,
		timestamp: number,
		model: string?,
		contextAttached: boolean?,
		errorMessage: string?,
	}

	type SavedScriptEntry = {
		name: string,
		path: string,
	}

	local HistoryManager = {}
	HistoryManager.__index = HistoryManager

	local CHAT_PATH = "GeminiAssistant/chat_history.json"
	local SCRIPTS_DIR = "GeminiAssistant/scripts"
	local MAX_STORED_MESSAGES = 100

	local function sanitizeScriptName(rawName: string): string
		local trimmed = string.gsub(rawName, "^%s*(.-)%s*$", "%1")
		-- Prevent directory traversal and unsafe filename characters
		local safe = string.gsub(trimmed, "[^%w_%-%. ]", "_")
		safe = string.gsub(safe, "%.%.", "_")
		if safe == "" then
			safe = "untitled"
		end
		if not string.match(safe, "%.luau?$") then
			safe = safe .. ".luau"
		end
		return safe
	end

	function HistoryManager.new(compat: any)
		local self: any = setmetatable({}, HistoryManager)
		self._compat = compat
		self._messages = {} :: { ChatMessage }
		self._memoryScripts = {} :: { [string]: string }
		self._nextId = 1
		self._listeners = {} :: { () -> () }
		self.PersistenceEnabled = compat.Capabilities.filesystem.available == true
		self:LoadChat()
		return self
	end

	function HistoryManager:_genId(): string
		local nowMs = math.floor((self._compat:Clock() :: number) * 1000)
		local id = string.format("msg_%d_%d", self._nextId, nowMs)
		self._nextId += 1
		return id
	end

	function HistoryManager:LoadChat(): boolean
		if not self.PersistenceEnabled then
			return false
		end
		local okRead, content = self._compat:ReadFile(CHAT_PATH)
		if not okRead then
			return false
		end
		local okJson, decoded = self._compat:JsonDecode(content)
		if not okJson or type(decoded) ~= "table" then
			return false
		end
		local valid = {} :: { ChatMessage }
		for _, item in ipairs(decoded) do
			if type(item) == "table" and (item.role == "user" or item.role == "model" or item.role == "system") and type(item.content) == "string" then
				table.insert(valid, {
					id = tostring(item.id or self:_genId()),
					role = item.role,
					content = item.content,
					timestamp = tonumber(item.timestamp) or 0,
					model = if type(item.model) == "string" then item.model else nil,
					contextAttached = item.contextAttached == true,
					errorMessage = if type(item.errorMessage) == "string" then item.errorMessage else nil,
				})
			end
		end
		self._messages = valid
		return true
	end

	function HistoryManager:SaveChat(): (boolean, string?)
		if not self.PersistenceEnabled then
			return false, "In-memory only"
		end
		local okJson, encoded = self._compat:JsonEncode(self._messages)
		if not okJson then
			return false, encoded
		end
		return self._compat:WriteFile(CHAT_PATH, encoded)
	end

	function HistoryManager:AddMessage(role: "user" | "model" | "system", content: string, meta: { [string]: any }?): ChatMessage
		local entry: ChatMessage = {
			id = self:_genId(),
			role = role,
			content = content,
			timestamp = self._compat:Clock(),
			model = if meta and type(meta.model) == "string" then meta.model else nil,
			contextAttached = if meta then meta.contextAttached == true else false,
			errorMessage = if meta and type(meta.errorMessage) == "string" then meta.errorMessage else nil,
		}
		table.insert(self._messages, entry)
		while #self._messages > MAX_STORED_MESSAGES do
			table.remove(self._messages, 1)
		end
		self:SaveChat()
		self:_notify()
		return entry
	end

	function HistoryManager:GetMessages(): { ChatMessage }
		return table.clone(self._messages)
	end

	function HistoryManager:GetLastUserMessage(): ChatMessage?
		for i = #self._messages, 1, -1 do
			if self._messages[i].role == "user" then
				return self._messages[i]
			end
		end
		return nil
	end

	function HistoryManager:PopTrailingModelMessage(): ChatMessage?
		local count = #self._messages
		if count > 0 and self._messages[count].role == "model" then
			local removed = table.remove(self._messages, count)
			self:SaveChat()
			self:_notify()
			return removed
		end
		return nil
	end

	function HistoryManager:ClearHistory()
		self._messages = {}
		self:SaveChat()
		self:_notify()
	end

	function HistoryManager:ToGeminiContents(maxTurns: number?): { { role: string, parts: { { text: string } } } }
		local limit = maxTurns or 20
		local filtered: { { role: string, parts: { { text: string } } } } = {}
		for _, msg in ipairs(self._messages) do
			if (msg.role == "user" or msg.role == "model") and msg.content ~= "" and not msg.errorMessage then
				table.insert(filtered, {
					role = msg.role :: string,
					parts = { { text = msg.content } },
				})
			end
		end
		if #filtered > limit then
			local sliced: { { role: string, parts: { { text: string } } } } = {}
			for i = #filtered - limit + 1, #filtered do
				table.insert(sliced, filtered[i])
			end
			return sliced
		end
		return filtered
	end

	function HistoryManager:SaveScript(rawName: string, source: string): (boolean, string)
		local safeName = sanitizeScriptName(rawName)
		self._memoryScripts[safeName] = source
		if self.PersistenceEnabled then
			local fullPath = SCRIPTS_DIR .. "/" .. safeName
			local ok, err = self._compat:WriteFile(fullPath, source)
			if not ok then
				return false, tostring(err)
			end
			return true, fullPath
		end
		return true, "memory://" .. safeName
	end

	function HistoryManager:LoadScript(rawName: string): (boolean, string)
		local safeName = sanitizeScriptName(rawName)
		if self.PersistenceEnabled then
			local ok, content = self._compat:ReadFile(SCRIPTS_DIR .. "/" .. safeName)
			if ok then
				self._memoryScripts[safeName] = content
				return true, content
			end
		end
		local mem = self._memoryScripts[safeName]
		if mem ~= nil then
			return true, mem
		end
		return false, "Script not found: " .. safeName
	end

	function HistoryManager:ListScripts(): { SavedScriptEntry }
		local seen = {} :: { [string]: boolean }
		local results = {} :: { SavedScriptEntry }

		if self.PersistenceEnabled then
			local files = self._compat:ListFiles(SCRIPTS_DIR)
			for _, fullPath in ipairs(files) do
				local basename = string.match(fullPath, "[^/\\]+$") or fullPath
				if string.match(basename, "%.luau?$") then
					seen[basename] = true
					table.insert(results, { name = basename, path = fullPath })
				end
			end
		end

		for name in pairs(self._memoryScripts) do
			if not seen[name] then
				table.insert(results, { name = name, path = "memory://" .. name })
			end
		end

		table.sort(results, function(a, b)
			return a.name < b.name
		end)
		return results
	end

	function HistoryManager:DeleteScript(rawName: string): boolean
		local safeName = sanitizeScriptName(rawName)
		self._memoryScripts[safeName] = nil
		if self.PersistenceEnabled then
			local ok = self._compat:DeleteFile(SCRIPTS_DIR .. "/" .. safeName)
			return ok
		end
		return true
	end

	function HistoryManager:OnChanged(callback: () -> ()): () -> ()
		table.insert(self._listeners, callback)
		return function()
			local idx = table.find(self._listeners, callback)
			if idx then
				table.remove(self._listeners, idx)
			end
		end
	end

	function HistoryManager:_notify()
		for _, cb in ipairs(self._listeners) do
			pcall(cb)
		end
	end

	return HistoryManager
end

__GEMINI_MODULES["GeminiClient"] = function()
	-- GeminiClient: HTTP REST client for Google Gemini v1beta API.
	-- Uses x-goog-api-key header (never query string), handles retries, timeouts, and error reporting.

	type GeminiResult = {
		ok: boolean,
		text: string?,
		error: string?,
		statusCode: number?,
		finishReason: string?,
		usage: {
			promptTokens: number,
			outputTokens: number,
			totalTokens: number,
		}?,
		model: string?,
		fallbackFrom: string?,
	}

	local GeminiClient = {}
	GeminiClient.__index = GeminiClient

	local BASE_URL = "https://generativelanguage.googleapis.com/v1beta"

	local OVERLOAD_FALLBACK_CHAIN = {
		"gemini-4-hydrogen",
		"gemini-3.8-flash",
		"gemini-4-argon",
	}

	local RETRYABLE_STATUS: { [number]: boolean } = {
		[408] = true,
		[429] = true,
		[500] = true,
		[502] = true,
		[503] = true,
		[504] = true,
	}

	local function buildThinkingConfig(targetModel: string, thinkingMode: string): { [string]: any }?
		if string.match(targetModel, "^gemini%-4") ~= nil then
			if thinkingMode == "fast" then
				return { thinkingLevel = "low" }
			elseif thinkingMode == "balanced" then
				return { thinkingLevel = "medium" }
			elseif thinkingMode == "deep" then
				return { thinkingLevel = "high" }
			end
		elseif string.match(targetModel, "^gemini%-3") ~= nil then
			if thinkingMode == "fast" then
				return { thinkingBudget = 1024 }
			elseif thinkingMode == "balanced" then
				return { thinkingBudget = 4096 }
			end
		end
		return nil
	end

	local function sanitizeSecret(text: string, apiKey: string): string
		local out = text
		if apiKey ~= "" then
			local escaped = string.gsub(apiKey, "([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
			out = string.gsub(out, escaped, "[REDACTED_KEY]")
		end
		out = string.gsub(out, "AIza[0-9A-Za-z_%-]+", "[REDACTED_KEY]")
		return out
	end

	local function urlEncodeSegment(segment: string): string
		return (string.gsub(segment, "[^%w%-_%.~]", function(ch: string): string
			return string.format("%%%02X", string.byte(ch))
		end))
	end

	function GeminiClient.new(compat: any, settings: any)
		local self = setmetatable({}, GeminiClient)
		self._compat = compat
		self._settings = settings
		return self
	end

	function GeminiClient:_extractErrorMessage(resp: any, apiKey: string): string
		local bodyStr = tostring(resp.Body or "")
		if bodyStr ~= "" then
			local okJson, parsed = self._compat:JsonDecode(bodyStr)
			if okJson and type(parsed) == "table" and type(parsed.error) == "table" then
				local errObj = parsed.error
				local code = errObj.code or resp.StatusCode
				local status = tostring(errObj.status or "")
				local msg = tostring(errObj.message or "Unknown API error")
				return sanitizeSecret(string.format("Gemini API Error (%s %s): %s", tostring(code), status, msg), apiKey)
			end
			-- Strip HTML error pages cleanly if proxy/gateway returned HTML 503
			if not string.find(bodyStr, "<html", 1, true) and not string.find(bodyStr, "<!DOCTYPE", 1, true) then
				local trimmed = string.gsub(string.sub(bodyStr, 1, 220), "%s+", " ")
				if trimmed ~= "" then
					return sanitizeSecret(string.format("HTTP %s: %s", tostring(resp.StatusCode), trimmed), apiKey)
				end
			end
		end
		local fallback = resp.Error or resp.StatusMessage or ("HTTP " .. tostring(resp.StatusCode))
		return sanitizeSecret(tostring(fallback), apiKey)
	end

	function GeminiClient:_parseGenerateResponse(body: string, model: string, apiKey: string): GeminiResult
		local okJson, decoded = self._compat:JsonDecode(body)
		if not okJson or type(decoded) ~= "table" then
			return {
				ok = false,
				error = "Failed to decode Gemini JSON response: " .. tostring(decoded),
				model = model,
			}
		end

		if type(decoded.error) == "table" then
			return {
				ok = false,
				error = sanitizeSecret(tostring(decoded.error.message or "Gemini returned error"), apiKey),
				statusCode = tonumber(decoded.error.code),
				model = model,
			}
		end

		local promptFeedback = decoded.promptFeedback
		if type(promptFeedback) == "table" and promptFeedback.blockReason then
			return {
				ok = false,
				error = "Request blocked by Gemini safety filter: " .. tostring(promptFeedback.blockReason),
				finishReason = tostring(promptFeedback.blockReason),
				model = model,
			}
		end

		local candidates = decoded.candidates
		if type(candidates) ~= "table" or #candidates == 0 then
			return {
				ok = false,
				error = "Gemini returned no candidates (empty response)",
				model = model,
			}
		end

		local first = candidates[1]
		local finishReason = if type(first.finishReason) == "string" then first.finishReason else nil
		local textParts = {} :: { string }

		if type(first.content) == "table" and type(first.content.parts) == "table" then
			for _, part in ipairs(first.content.parts) do
				if type(part) == "table" and type(part.text) == "string" and not part.thought then
					table.insert(textParts, part.text)
				end
			end
		end

		local finalText = table.concat(textParts, "\n")
		if finalText == "" then
			local reasonNote = if finishReason then (" (finishReason: " .. finishReason .. ")") else ""
			return {
				ok = false,
				error = "Gemini returned empty text output" .. reasonNote .. ". Try increasing maxOutputTokens.",
				finishReason = finishReason,
				model = model,
			}
		end

		local usage = nil
		if type(decoded.usageMetadata) == "table" then
			usage = {
				promptTokens = tonumber(decoded.usageMetadata.promptTokenCount) or 0,
				outputTokens = tonumber(decoded.usageMetadata.candidatesTokenCount) or 0,
				totalTokens = tonumber(decoded.usageMetadata.totalTokenCount) or 0,
			}
		end

		return {
			ok = true,
			text = finalText,
			finishReason = finishReason,
			usage = usage,
			model = model,
		}
	end

	function GeminiClient:GenerateContent(contents: { any }, options: { model: string?, systemPrompt: string?, temperature: number?, maxOutputTokens: number? }?): GeminiResult
		if not self._compat.Capabilities.http.available then
			return {
				ok = false,
				error = "HTTP requests unavailable in this executor (" .. tostring(self._compat.Capabilities.http.note or "no request API") .. ")",
			}
		end

		local cfg = self._settings:GetAll()
		local apiKey = cfg.apiKey
		if type(apiKey) ~= "string" or #apiKey < 10 then
			return {
				ok = false,
				error = "Gemini API Key is not configured. Open Settings tab to set your key.",
			}
		end

		local opts: { model: string?, systemPrompt: string?, temperature: number?, maxOutputTokens: number? } = (options or {}) :: any
		local model = opts.model or cfg.model or "gemini-3.8-flash"
		local cleanModel = string.gsub(model, "^models/", "")
		local thinkingMode = cfg.thinkingMode or "fast"

		local function buildBody(targetModel: string, includeThinking: boolean?): (boolean, string, string)
			local url = string.format("%s/models/%s:generateContent", BASE_URL, urlEncodeSegment(targetModel))
			local sysPrompt = if opts.systemPrompt ~= nil then opts.systemPrompt else cfg.systemPrompt
			local genConfig: { [string]: any } = {
				temperature = if opts.temperature ~= nil then opts.temperature else cfg.temperature,
				maxOutputTokens = if opts.maxOutputTokens ~= nil then opts.maxOutputTokens else cfg.maxOutputTokens,
			}
			if includeThinking ~= false then
				local tc = buildThinkingConfig(targetModel, thinkingMode)
				if tc then
					genConfig.thinkingConfig = tc
				end
			end
			local payload: { [string]: any } = {
				contents = contents,
				generationConfig = genConfig,
			}
			if type(sysPrompt) == "string" and sysPrompt ~= "" then
				payload.systemInstruction = {
					parts = { { text = sysPrompt } },
				}
			end
			local okEnc, bodyJson = self._compat:JsonEncode(payload)
			return okEnc, bodyJson, url
		end

		local thinkingIncluded = true
		local okEnc, bodyJson, url = buildBody(cleanModel, thinkingIncluded)
		if not okEnc then
			return {
				ok = false,
				error = "Failed to serialize Gemini request payload: " .. tostring(bodyJson),
				model = cleanModel,
			}
		end

		local originalModel = cleanModel
		local maxPrimaryAttempts = 3
		local lastResult: GeminiResult = { ok = false, error = "Unknown error", model = cleanModel }
		local used404Fallback = false
		local triedModels: { [string]: boolean } = { [cleanModel] = true }

		local function sendOnce(targetModel: string, targetUrl: string, targetBody: string): (boolean, GeminiResult, number)
			local resp = self._compat:HttpRequest({
				Url = targetUrl,
				Method = "POST",
				Headers = {
					["Content-Type"] = "application/json",
					["x-goog-api-key"] = apiKey,
				},
				Body = targetBody,
				TimeoutSeconds = cfg.requestTimeoutSec or 60,
				UseTimeoutGuard = cfg.useHttpTimeoutGuard == true,
			})
			if resp.Success then
				local parsed = self:_parseGenerateResponse(resp.Body, targetModel, apiKey)
				parsed.statusCode = resp.StatusCode
				if targetModel ~= originalModel then
					parsed.fallbackFrom = originalModel
				end
				return true, parsed, resp.StatusCode or 200
			end
			local errMsg: string = self:_extractErrorMessage(resp, apiKey)
			local sc: number = resp.StatusCode or 0
			return false, {
				ok = false,
				error = errMsg,
				statusCode = sc,
				model = targetModel,
			}, sc
		end

		for attempt = 1, maxPrimaryAttempts do
			local okCall, res, statusCode = sendOnce(cleanModel, url, bodyJson)
			if okCall then
				return res
			end
			lastResult = res
			local errMsg = tostring(res.error or "")

			-- Strip thinkingConfig and retry once if model endpoint rejects thinking parameters with 400
			if statusCode == 400 and thinkingIncluded and attempt < maxPrimaryAttempts and string.find(string.lower(errMsg), "thinking", 1, true) then
				thinkingIncluded = false
				local okNoThink, strippedBody, strippedUrl = buildBody(cleanModel, false)
				if okNoThink then
					bodyJson = strippedBody
					url = strippedUrl
					continue
				end
			end

			-- Auto-recover once if Google returns 404 suggesting a newer model (e.g. gemini-2.5-flash -> gemini-3.8-flash)
			if statusCode == 404 and not used404Fallback and attempt < maxPrimaryAttempts then
				local matchedModel: any = string.match(errMsg, "use%s+models/([%w%._%-]+)")
				local suggested: string? = if type(matchedModel) == "string" then matchedModel else nil
				if not suggested and cleanModel ~= "gemini-3.8-flash" then
					suggested = "gemini-3.8-flash"
				end
				if suggested and suggested ~= cleanModel then
					used404Fallback = true
					cleanModel = suggested :: string
					triedModels[cleanModel] = true
					if opts.model == nil then
						self._settings:Set("model", cleanModel)
					end
					local okNewEnc, newBody, newUrl = buildBody(cleanModel, thinkingIncluded)
					if okNewEnc then
						bodyJson = newBody
						url = newUrl
						continue
					end
				end
			end

			if RETRYABLE_STATUS[statusCode] and attempt < maxPrimaryAttempts then
				local backoff = if statusCode == 503 then (attempt * 1.4) else (attempt * 1.0)
				self._compat:Wait(backoff)
			else
				break
			end
		end

		-- If server returned 503 (high demand / overloaded) after retries, try healthy fallback models
		if lastResult.statusCode == 503 and cfg.autoFallbackOnOverload ~= false and opts.model == nil then
			local fallbackCount = 0
			for _, candidate in ipairs(OVERLOAD_FALLBACK_CHAIN) do
				if not triedModels[candidate] and fallbackCount < 2 then
					triedModels[candidate] = true
					fallbackCount += 1
					local okFbEnc, fbBody, fbUrl = buildBody(candidate, thinkingIncluded)
					if okFbEnc then
						local okFb, fbRes = sendOnce(candidate, fbUrl, fbBody)
						if okFb then
							return fbRes
						end
						lastResult = fbRes
					end
				end
			end
			if lastResult.statusCode == 503 then
				lastResult.error = string.format(
					"Gemini API Error (503 UNAVAILABLE): %s and fallback models are temporarily overloaded. Retry shortly or switch model in Settings.",
					originalModel
				)
			end
		end

		return lastResult
	end

	function GeminiClient:ListModels(): (boolean, { string }, string?)
		if not self._compat.Capabilities.http.available then
			return false, {}, "HTTP unavailable"
		end
		local cfg = self._settings:GetAll()
		if not self._settings:HasApiKey() then
			return false, {}, "API Key is not set"
		end

		local resp = self._compat:HttpRequest({
			Url = BASE_URL .. "/models",
			Method = "GET",
			Headers = {
				["x-goog-api-key"] = cfg.apiKey,
			},
			TimeoutSeconds = cfg.requestTimeoutSec or 30,
			UseTimeoutGuard = cfg.useHttpTimeoutGuard == true,
		})

		if not resp.Success then
			return false, {}, self:_extractErrorMessage(resp, cfg.apiKey)
		end

		local okJson, decoded = self._compat:JsonDecode(resp.Body)
		if not okJson or type(decoded) ~= "table" or type(decoded.models) ~= "table" then
			return false, {}, "Invalid models response JSON"
		end

		local models = {} :: { string }
		for _, entry in ipairs(decoded.models) do
			if type(entry) == "table" and type(entry.name) == "string" then
				local supportsGen = false
				if type(entry.supportedGenerationMethods) == "table" then
					for _, m in ipairs(entry.supportedGenerationMethods) do
						if m == "generateContent" then
							supportsGen = true
							break
						end
					end
				else
					supportsGen = true
				end
				if supportsGen then
					local shortName = string.gsub(entry.name, "^models/", "")
					table.insert(models, shortName)
				end
			end
		end

		if #models > 0 then
			table.sort(models)
			self._settings:SetAvailableModels(models)
		end
		return true, models, nil
	end

	return GeminiClient
end

__GEMINI_MODULES["ContextAnalyzer"] = function()
	-- ContextAnalyzer: Collects structured Roblox Place hierarchy, properties, attributes,
	-- and permitted script sources within an intelligent character budget.

	type ContextStats = {
		servicesScanned: number,
		includedNodes: number,
		collapsedGroups: number,
		omittedNodes: number,
		scriptsFound: number,
		scriptsIncluded: number,
		scriptsUnavailable: number,
		totalChars: number,
		budgetChars: number,
	}

	type ScriptSnapshot = {
		path: string,
		className: string,
		source: string?,
		method: string,
		truncated: boolean,
	}

	type PlaceContextResult = {
		summaryText: string,
		stats: ContextStats,
		scripts: { ScriptSnapshot },
	}

	local ContextAnalyzer = {}
	ContextAnalyzer.__index = ContextAnalyzer

	ContextAnalyzer.CORE_SERVICES = {
		"Workspace",
		"Players",
		"ReplicatedStorage",
		"ReplicatedFirst",
		"StarterGui",
		"StarterPlayer",
		"Lighting",
		"SoundService",
	}

	local HIGH_PRIORITY_CLASSES: { [string]: number } = {
		LocalScript = 100,
		ModuleScript = 100,
		RemoteEvent = 95,
		RemoteFunction = 95,
		UnreliableRemoteEvent = 95,
		BindableEvent = 85,
		BindableFunction = 85,
		ScreenGui = 75,
		StarterPlayerScripts = 75,
		StarterCharacterScripts = 75,
		Configuration = 65,
		Folder = 60,
		Model = 55,
		Tool = 55,
		Humanoid = 50,
		StringValue = 45,
		IntValue = 45,
		NumberValue = 45,
		BoolValue = 45,
		ObjectValue = 45,
		Vector3Value = 45,
		CFrameValue = 45,
		Color3Value = 45,
	}

	local LOW_PRIORITY_LEAF_CLASSES: { [string]: boolean } = {
		Part = true,
		MeshPart = true,
		WedgePart = true,
		CornerWedgePart = true,
		TrussPart = true,
		UnionOperation = true,
		Decal = true,
		Texture = true,
		Weld = true,
		WeldConstraint = true,
		Motor6D = true,
		Attachment = true,
		SpecialMesh = true,
		ParticleEmitter = true,
		PointLight = true,
		SpotLight = true,
		SurfaceLight = true,
	}

	local IGNORED_INSTANCE_NAMES: { [string]: boolean } = {
		GeminiAssistantRoot = true,
		Terrain = true,
	}

	local function safeGet(inst: any, prop: string): any
		local ok, val = pcall(function()
			return inst[prop]
		end)
		if ok then
			return val
		end
		return nil
	end

	local function redactSecrets(text: string): string
		local out = text
		out = string.gsub(out, "AIza[0-9A-Za-z_%-][0-9A-Za-z_%-][0-9A-Za-z_%-][0-9A-Za-z_%-][0-9A-Za-z_%-]+", "[REDACTED_API_KEY]")
		out = string.gsub(out, "([Bb]earer%s+)[A-Za-z0-9%._%-]+", "%1[REDACTED_TOKEN]")
		out = string.gsub(out, "([Aa]pi[_%-]?[Kk]ey%s*[:=]%s*[\"'])[^\"']+([\"'])", "%1[REDACTED]%2")
		return out
	end

	local function formatValueCompact(val: any): string
		local t = typeof(val)
		if t == "string" then
			local redacted = redactSecrets(val)
			if #redacted > 60 then
				return string.sub(redacted, 1, 57) .. "..."
			end
			return string.format("%q", redacted)
		elseif t == "number" then
			return string.format("%.3g", val)
		elseif t == "boolean" then
			return tostring(val)
		else
			return tostring(val)
		end
	end

	local function getAttributesInline(inst: any): string
		local ok, attrs = pcall(function()
			return inst:GetAttributes()
		end)
		if not ok or type(attrs) ~= "table" then
			return ""
		end
		local keys = {}
		for k in pairs(attrs) do
			table.insert(keys, tostring(k))
		end
		if #keys == 0 then
			return ""
		end
		table.sort(keys)
		local pairsList = {}
		for i = 1, math.min(#keys, 5) do
			local k = keys[i]
			table.insert(pairsList, k .. "=" .. formatValueCompact(attrs[k]))
		end
		if #keys > 5 then
			table.insert(pairsList, string.format("+%d more", #keys - 5))
		end
		return " attrs{" .. table.concat(pairsList, ", ") .. "}"
	end

	local function getCompactPropsInline(inst: any, className: string): string
		local parts = {}
		if string.sub(className, -5) == "Value" then
			local v = safeGet(inst, "Value")
			if v ~= nil then
				table.insert(parts, "Value=" .. formatValueCompact(v))
			end
		elseif className == "LocalScript" or className == "Script" then
			local enabled = safeGet(inst, "Enabled")
			if enabled == false then
				table.insert(parts, "Enabled=false")
			end
		elseif className == "ScreenGui" then
			local enabled = safeGet(inst, "Enabled")
			if enabled ~= nil then
				table.insert(parts, "Enabled=" .. tostring(enabled))
			end
		elseif className == "Sound" then
			local sid = safeGet(inst, "SoundId")
			if type(sid) == "string" and sid ~= "" then
				table.insert(parts, "SoundId=" .. formatValueCompact(sid))
			end
		elseif className == "RemoteEvent" or className == "RemoteFunction" then
			-- Name and path already carry full RPC signal meaning
		elseif className == "Lighting" then
			local tod = safeGet(inst, "TimeOfDay")
			local br = safeGet(inst, "Brightness")
			if tod ~= nil then
				table.insert(parts, "TimeOfDay=" .. tostring(tod))
			end
			if br ~= nil then
				table.insert(parts, "Brightness=" .. formatValueCompact(br))
			end
		end
		if #parts == 0 then
			return ""
		end
		return " [" .. table.concat(parts, ", ") .. "]"
	end

	local function truncateScriptSource(source: string, maxChars: number): (string, boolean)
		local clean = redactSecrets(source)
		if #clean <= maxChars then
			return clean, false
		end
		local headSize = math.floor(maxChars * 0.65)
		local tailSize = math.max(0, maxChars - headSize - 60)
		local head = string.sub(clean, 1, headSize)
		local tail = if tailSize > 0 then string.sub(clean, -tailSize) else ""
		local omitted = #clean - headSize - tailSize
		return head .. string.format("\n-- [... truncated %d chars ...]\n", omitted) .. tail, true
	end

	function ContextAnalyzer.new(compat: any, settings: any)
		local self = setmetatable({}, ContextAnalyzer)
		self._compat = compat
		self._settings = settings
		return self
	end

	function ContextAnalyzer:GetServiceRoots(): { any }
		local roots = {}
		for _, svcName in ipairs(ContextAnalyzer.CORE_SERVICES) do
			local svc = self._compat:GetService(svcName)
			if svc then
				table.insert(roots, svc)
			end
		end
		return roots
	end

	function ContextAnalyzer:GetInstancePath(inst: any): string
		if not inst then
			return "nil"
		end
		local okFull, fullName = pcall(function()
			return inst:GetFullName()
		end)
		if okFull and type(fullName) == "string" and fullName ~= "" then
			return fullName
		end
		local segments = {}
		local curr = inst
		local guard = 0
		while curr and guard < 32 do
			guard += 1
			local name = safeGet(curr, "Name") or "?"
			table.insert(segments, 1, tostring(name))
			curr = safeGet(curr, "Parent")
		end
		return table.concat(segments, ".")
	end

	function ContextAnalyzer:AnalyzePlace(overrides: { maxContextChars: number?, maxTreeDepth: number?, maxChildrenPerNode: number?, includeScriptSources: boolean? }?): PlaceContextResult
		local cfg = self._settings:GetAll()
		local opts: { maxContextChars: number?, maxTreeDepth: number?, maxChildrenPerNode: number?, includeScriptSources: boolean? } = (overrides or {}) :: any
		local maxChars = opts.maxContextChars or cfg.maxContextChars or 18000
		local maxDepth = opts.maxTreeDepth or cfg.maxTreeDepth or 5
		local maxChildren = opts.maxChildrenPerNode or cfg.maxChildrenPerNode or 40
		local includeSources = if opts.includeScriptSources ~= nil then opts.includeScriptSources else cfg.includeScriptSources

		local stats: ContextStats = {
			servicesScanned = 0,
			includedNodes = 0,
			collapsedGroups = 0,
			omittedNodes = 0,
			scriptsFound = 0,
			scriptsIncluded = 0,
			scriptsUnavailable = 0,
			totalChars = 0,
			budgetChars = maxChars,
		}

		local headerLines = {} :: { string }
		local g = self._compat:GetGame()
		local placeId = if g then safeGet(g, "PlaceId") else nil
		local gameId = if g then safeGet(g, "GameId") else nil
		local placeName = if g then safeGet(g, "Name") else "Place"
		local players = self._compat:GetService("Players")
		local localPlayer = if players then safeGet(players, "LocalPlayer") else nil
		local lpName = if localPlayer then safeGet(localPlayer, "Name") else "none"

		table.insert(headerLines, "=== ROBLOX PLACE CONTEXT ===")
		table.insert(headerLines, string.format("Place: %s | PlaceId: %s | GameId: %s | LocalPlayer: %s",
			tostring(placeName or "Place"),
			tostring(placeId or 0),
			tostring(gameId or 0),
			tostring(lpName)))
		table.insert(headerLines, string.format("Executor: %s (%s) | Decompiler: %s | Client-only boundary respected",
			self._compat.ExecutorInfo.name,
			self._compat.ExecutorInfo.version,
			if self._compat.Capabilities.decompile.available then "available" else "unavailable"))
		table.insert(headerLines, "")

		local headerText = table.concat(headerLines, "\n")
		local treeBudget = math.floor((maxChars - #headerText) * 0.55)
		if treeBudget < 800 then
			treeBudget = math.max(400, maxChars - #headerText)
		end

		local treeLines = { "=== ACCESSIBLE SERVICE HIERARCHY ===" }
		local treeChars = #treeLines[1] + 1
		local discoveredScripts = {} :: { { inst: any, path: string, className: string, priority: number } }

		local function canAppendTreeLine(line: string): boolean
			return (treeChars + #line + 1) <= treeBudget
		end

		local function appendTreeLine(line: string): boolean
			if not canAppendTreeLine(line) then
				return false
			end
			table.insert(treeLines, line)
			treeChars += #line + 1
			return true
		end

		local function scoreChild(child: any): number
			local className = tostring(safeGet(child, "ClassName") or "Instance")
			local base = HIGH_PRIORITY_CLASSES[className] or 25
			if LOW_PRIORITY_LEAF_CLASSES[className] then
				base = 5
			end
			if localPlayer and child == localPlayer then
				base += 50
			end
			return base
		end

		local function traverse(inst: any, depth: number, pathPrefix: string)
			local okChildren, children = pcall(function()
				return inst:GetChildren()
			end)
			if not okChildren or type(children) ~= "table" or #children == 0 then
				return
			end

			if depth > maxDepth then
				stats.omittedNodes += #children
				appendTreeLine(string.rep("  ", depth) .. string.format("... (%d children beyond depth %d)", #children, maxDepth))
				return
			end

			-- Partition collapsible low-priority leaf nodes vs meaningful nodes
			local meaningful = {} :: { { inst: any, className: string, name: string, score: number } }
			local leafGroups = {} :: { [string]: { string } }

			for _, child in ipairs(children) do
				local name = tostring(safeGet(child, "Name") or "?")
				if IGNORED_INSTANCE_NAMES[name] then
					continue
				end
				local className = tostring(safeGet(child, "ClassName") or "Instance")
				local okGrand, grand = pcall(function()
					return child:GetChildren()
				end)
				local hasChildren = okGrand and type(grand) == "table" and #grand > 0
				local attrStr = getAttributesInline(child)

				if LOW_PRIORITY_LEAF_CLASSES[className] and not hasChildren and attrStr == "" then
					local grp = leafGroups[className]
					if not grp then
						grp = {}
						leafGroups[className] = grp
					end
					table.insert(grp, name)
				else
					table.insert(meaningful, {
						inst = child,
						className = className,
						name = name,
						score = scoreChild(child),
					})
				end
			end

			table.sort(meaningful, function(a, b)
				if a.score ~= b.score then
					return a.score > b.score
				end
				return a.name < b.name
			end)

			local indent = string.rep("  ", depth)
			local processed = 0
			for _, item in ipairs(meaningful) do
				processed += 1
				if processed > maxChildren then
					local rem = #meaningful - maxChildren
					stats.omittedNodes += rem
					appendTreeLine(indent .. string.format("... (+%d more items)", rem))
					break
				end

				local childPath = pathPrefix .. "." .. item.name
				local isLua = false
				pcall(function()
					isLua = item.inst:IsA("LuaSourceContainer")
				end)
				if isLua then
					stats.scriptsFound += 1
					table.insert(discoveredScripts, {
						inst = item.inst,
						path = childPath,
						className = item.className,
						priority = if item.className == "LocalScript" or item.className == "ModuleScript" then 2 else 1,
					})
				end

				local line = string.format("%s- %s (%s)%s%s",
					indent,
					item.name,
					item.className,
					getCompactPropsInline(item.inst, item.className),
					getAttributesInline(item.inst))

				if appendTreeLine(line) then
					stats.includedNodes += 1
					traverse(item.inst, depth + 1, childPath)
				else
					stats.omittedNodes += 1
				end
			end

			-- Emit collapsed low-priority leaf summaries
			local groupClasses = {}
			for cls in pairs(leafGroups) do
				table.insert(groupClasses, cls)
			end
			table.sort(groupClasses)
			for _, cls in ipairs(groupClasses) do
				local names = leafGroups[cls]
				local sample = {}
				for i = 1, math.min(#names, 3) do
					table.insert(sample, names[i])
				end
				local sampleStr = table.concat(sample, ", ")
				if #names > 3 then
					sampleStr ..= ", ..."
				end
				local line = string.format("%s- [%s x%d: %s]", indent, cls, #names, sampleStr)
				if appendTreeLine(line) then
					stats.collapsedGroups += 1
				else
					stats.omittedNodes += #names
				end
			end
		end

		for _, svcName in ipairs(ContextAnalyzer.CORE_SERVICES) do
			local svc = self._compat:GetService(svcName)
			if svc then
				stats.servicesScanned += 1
				local okCount, childCount = pcall(function()
					return #svc:GetChildren()
				end)
				local countNum = if okCount then childCount else 0
				local line = string.format("* %s (%d direct children)%s", svcName, countNum, getCompactPropsInline(svc, svcName))
				if appendTreeLine(line) then
					stats.includedNodes += 1
					traverse(svc, 1, svcName)
				end
			end
		end

		-- Collect scripts in remaining character budget
		local scriptSectionLines = {} :: { string }
		local scriptSnapshots = {} :: { ScriptSnapshot }

		if includeSources and #discoveredScripts > 0 then
			table.sort(discoveredScripts, function(a, b)
				if a.priority ~= b.priority then
					return a.priority > b.priority
				end
				return a.path < b.path
			end)

			local usedSoFar = #headerText + treeChars + 120
			local scriptBudgetRemaining = maxChars - usedSoFar
			if scriptBudgetRemaining > 250 then
				table.insert(scriptSectionLines, "")
				table.insert(scriptSectionLines, "=== ACCESSIBLE SCRIPT SOURCES ===")
				local perScriptMax = math.max(350, math.min(2500, math.floor(scriptBudgetRemaining / math.min(#discoveredScripts, 6))))

				for _, entry in ipairs(discoveredScripts) do
					local src, method = self._compat:ReadScriptSource(entry.inst)
					if src then
						local clipped, wasTruncated = truncateScriptSource(src, perScriptMax)
						local block = string.format("--- %s (%s) [%s] ---\n```luau\n%s\n```", entry.path, entry.className, method, clipped)
						if (#block + 2) <= scriptBudgetRemaining then
							table.insert(scriptSectionLines, block)
							scriptBudgetRemaining -= (#block + 2)
							stats.scriptsIncluded += 1
							table.insert(scriptSnapshots, {
								path = entry.path,
								className = entry.className,
								source = clipped,
								method = method,
								truncated = wasTruncated,
							})
						else
							table.insert(scriptSnapshots, {
								path = entry.path,
								className = entry.className,
								source = nil,
								method = "budget_omitted",
								truncated = true,
							})
						end
					else
						stats.scriptsUnavailable += 1
						local noteLine = string.format("- %s (%s): [%s]", entry.path, entry.className, method)
						if (#noteLine + 2) <= scriptBudgetRemaining then
							table.insert(scriptSectionLines, noteLine)
							scriptBudgetRemaining -= (#noteLine + 2)
						end
						table.insert(scriptSnapshots, {
							path = entry.path,
							className = entry.className,
							source = nil,
							method = method,
							truncated = false,
						})
					end
				end
			end
		end

		local sections = {
			headerText .. table.concat(treeLines, "\n"),
		}
		if #scriptSectionLines > 0 then
			table.insert(sections, table.concat(scriptSectionLines, "\n"))
		end

		local summaryText = table.concat(sections, "\n")
		if #summaryText > maxChars then
			summaryText = string.sub(summaryText, 1, maxChars - 35) .. "\n[... context budget reached ...]"
		end
		stats.totalChars = #summaryText

		return {
			summaryText = summaryText,
			stats = stats,
			scripts = scriptSnapshots,
		}
	end

	function ContextAnalyzer:BuildFocusedContext(inst: any, maxChars: number?): string
		if not inst then
			return "No instance selected."
		end
		local budget = maxChars or 6000
		local lines = {}
		local path = self:GetInstancePath(inst)
		local className = tostring(safeGet(inst, "ClassName") or "Instance")
		table.insert(lines, "=== SELECTED INSTANCE ===")
		table.insert(lines, string.format("Path: %s | Class: %s%s", path, className, getAttributesInline(inst)))

		local okChildren, children = pcall(function()
			return inst:GetChildren()
		end)
		if okChildren and type(children) == "table" and #children > 0 then
			table.insert(lines, string.format("Children (%d):", #children))
			for i = 1, math.min(#children, 25) do
				local c = children[i]
				table.insert(lines, string.format("  - %s (%s)", tostring(safeGet(c, "Name") or "?"), tostring(safeGet(c, "ClassName") or "Instance")))
			end
			if #children > 25 then
				table.insert(lines, string.format("  ... +%d more children", #children - 25))
			end
		end

		local isLua = false
		pcall(function()
			isLua = inst:IsA("LuaSourceContainer")
		end)
		if isLua then
			local src, method = self._compat:ReadScriptSource(inst)
			if src then
				local clipped = truncateScriptSource(src, math.max(500, budget - 600))
				table.insert(lines, string.format("Source (%s):\n```luau\n%s\n```", method, clipped))
			else
				table.insert(lines, "Source: [" .. method .. "]")
			end
		end

		local out = table.concat(lines, "\n")
		if #out > budget then
			out = string.sub(out, 1, budget - 24) .. "\n[... truncated ...]"
		end
		return out
	end

	return ContextAnalyzer
end

__GEMINI_MODULES["CodeGenerator"] = function()
	-- CodeGenerator: High-level AI coding assistant workflows (Place Analysis, Generation,
	-- Error Fixing, Optimization, Explanation, and Markdown Code Block Extraction).

	type CodeBlock = {
		language: string,
		code: string,
	}

	type AskOptions = {
		attachPlaceContext: boolean?,
		focusedInstance: any?,
		codeSnippet: string?,
		recordHistory: boolean?,
	}

	local CodeGenerator = {}
	CodeGenerator.__index = CodeGenerator

	function CodeGenerator.new(compat: any, settings: any, history: any, geminiClient: any, contextAnalyzer: any)
		local self = setmetatable({}, CodeGenerator)
		self._compat = compat
		self._settings = settings
		self._history = history
		self._gemini = geminiClient
		self._analyzer = contextAnalyzer
		return self
	end

	function CodeGenerator.ExtractCodeBlocks(markdown: string): { CodeBlock }
		if type(markdown) ~= "string" or markdown == "" then
			return {}
		end
		local blocks = {} :: { CodeBlock }
		local normalized = string.gsub(markdown, "\r\n", "\n")
		local lines = string.split(normalized, "\n")

		local inFence = false
		local lang = "luau"
		local currentLines = {} :: { string }

		for _, line in ipairs(lines) do
			local fenceLang = string.match(line, "^%s*```([%w_%-]*)%s*$")
			if fenceLang ~= nil then
				if not inFence then
					inFence = true
					lang = if fenceLang ~= "" then fenceLang else "luau"
					currentLines = {}
				else
					table.insert(blocks, {
						language = lang,
						code = table.concat(currentLines, "\n"),
					})
					inFence = false
				end
			elseif inFence then
				table.insert(currentLines, line)
			end
		end

		-- Handle unclosed fence gracefully
		if inFence and #currentLines > 0 then
			table.insert(blocks, {
				language = lang,
				code = table.concat(currentLines, "\n"),
			})
		end

		return blocks
	end

	function CodeGenerator:ValidateSyntax(source: string): (boolean, string?)
		local ok, _, errMsg = self._compat:CompileLuau(source, "SyntaxCheck")
		return ok, errMsg
	end

	function CodeGenerator:AskChat(userPrompt: string, options: AskOptions?)
		local opts: AskOptions = (options or {}) :: any
		local record = if opts.recordHistory ~= nil then opts.recordHistory else true
		local attachPlace = if opts.attachPlaceContext ~= nil then opts.attachPlaceContext else self._settings:Get("autoAttachContext")

		local contextBlocks = {} :: { string }
		local contextAttached = false

		if attachPlace then
			local placeCtx: any = self._analyzer:AnalyzePlace()
			table.insert(contextBlocks, placeCtx.summaryText)
			contextAttached = true
		end

		if opts.focusedInstance then
			table.insert(contextBlocks, self._analyzer:BuildFocusedContext(opts.focusedInstance))
			contextAttached = true
		end

		if type(opts.codeSnippet) == "string" and opts.codeSnippet ~= "" then
			table.insert(contextBlocks, "=== CODE SNIPPET ===\n```luau\n" .. opts.codeSnippet .. "\n```")
			contextAttached = true
		end

		local fullPrompt = userPrompt
		if #contextBlocks > 0 then
			fullPrompt = table.concat(contextBlocks, "\n\n") .. "\n\n=== USER REQUEST ===\n" .. userPrompt
		end

		if record then
			-- Store concise user message in visible history (avoid bloating history UI with huge raw context dumps)
			self._history:AddMessage("user", userPrompt, { contextAttached = contextAttached })
		end

		local contents = {}
		if record then
			-- Include prior conversation turns, replacing the final turn with context-enriched prompt
			local historyTurns = self._history:ToGeminiContents(16)
			for i = 1, #historyTurns - 1 do
				table.insert(contents, historyTurns[i])
			end
		end
		table.insert(contents, {
			role = "user",
			parts = { { text = fullPrompt } },
		})

		local res = self._gemini:GenerateContent(contents)
		if record then
			if res.ok and res.text then
				self._history:AddMessage("model", res.text, { model = res.model } :: { [string]: any })
			else
				self._history:AddMessage("model", "Error: " .. tostring(res.error), {
					model = res.model,
					errorMessage = tostring(res.error),
				} :: { [string]: any })
			end
		end
		return res
	end

	function CodeGenerator:RegenerateLastChat(attachPlaceContext: boolean?)
		local lastUser = self._history:GetLastUserMessage()
		if not lastUser then
			return { ok = false, error = "No user message to regenerate." }
		end
		self._history:PopTrailingModelMessage()
		-- Re-run using existing history without duplicating the user turn
		local prompt = lastUser.content
		local usePlace = if attachPlaceContext ~= nil then attachPlaceContext else (lastUser.contextAttached == true)
		local fullPrompt = prompt
		if usePlace then
			local placeCtx: any = self._analyzer:AnalyzePlace()
			fullPrompt = tostring(placeCtx.summaryText) .. "\n\n=== USER REQUEST ===\n" .. prompt
		end

		local historyTurns = self._history:ToGeminiContents(16)
		local contents = {}
		for i = 1, #historyTurns - 1 do
			table.insert(contents, historyTurns[i])
		end
		table.insert(contents, {
			role = "user",
			parts = { { text = fullPrompt } },
		})

		local res = self._gemini:GenerateContent(contents)
		if res.ok and res.text then
			self._history:AddMessage("model", res.text, { model = res.model } :: { [string]: any })
		else
			self._history:AddMessage("model", "Error: " .. tostring(res.error), {
				model = res.model,
				errorMessage = tostring(res.error),
			} :: { [string]: any })
		end
		return res
	end

	function CodeGenerator:AnalyzePlace(customQuestion: string?)
		local placeCtx: any = self._analyzer:AnalyzePlace()
		local taskPrompt = customQuestion or "Analyze this Roblox Place structure: summarize key services, client scripts, RemoteEvents/RemoteFunctions, architecture patterns, and potential improvements or bugs."
		local fullPrompt = tostring(placeCtx.summaryText) .. "\n\n=== ANALYSIS TASK ===\n" .. taskPrompt

		self._history:AddMessage("user", "[Analyze Place] " .. taskPrompt, { contextAttached = true } :: { [string]: any })
		local res = self._gemini:GenerateContent({
			{
				role = "user",
				parts = { { text = fullPrompt } },
			},
		})

		if res.ok and res.text then
			self._history:AddMessage("model", res.text, { model = res.model } :: { [string]: any })
		else
			self._history:AddMessage("model", "Error: " .. tostring(res.error), {
				model = res.model,
				errorMessage = tostring(res.error),
			} :: { [string]: any })
		end
		return res, placeCtx.stats
	end

	function CodeGenerator:GenerateScript(description: string, includePlaceContext: boolean?)
		local promptParts = {}
		if includePlaceContext then
			local placeCtx: any = self._analyzer:AnalyzePlace()
			table.insert(promptParts, tostring(placeCtx.summaryText))
		end
		table.insert(promptParts, "Generate a complete, clean Roblox Luau script matching this specification. Return the full Luau code inside a ```luau code block and brief usage notes:\n" .. description)
		local fullPrompt = table.concat(promptParts, "\n\n")
		return self._gemini:GenerateContent({
			{ role = "user", parts = { { text = fullPrompt } } },
		})
	end

	function CodeGenerator:FixScript(source: string, runtimeError: string?)
		local syntaxOk, syntaxErr = self:ValidateSyntax(source)
		local diag = {}
		if not syntaxOk and syntaxErr then
			table.insert(diag, "Static syntax check error: " .. syntaxErr)
		end
		if type(runtimeError) == "string" and runtimeError ~= "" then
			table.insert(diag, "Reported error: " .. runtimeError)
		end
		local diagText = if #diag > 0 then ("\n" .. table.concat(diag, "\n") .. "\n") else "\n"
		local prompt = "Find and fix all bugs, syntax errors, deprecated Roblox calls, or memory leaks in this Luau script."
			.. diagText
			.. "Return the corrected full script in a ```luau code block and briefly explain the fixes:\n```luau\n"
			.. source
			.. "\n```"

		return self._gemini:GenerateContent({
			{ role = "user", parts = { { text = prompt } } },
		})
	end

	function CodeGenerator:OptimizeScript(source: string)
		local prompt = "Optimize this Roblox Luau script for performance, memory efficiency (avoiding connection leaks and unnecessary table allocations), and idiomatic Luau style. Return the improved code in a ```luau block and summarize optimizations:\n```luau\n"
			.. source
			.. "\n```"
		return self._gemini:GenerateContent({
			{ role = "user", parts = { { text = prompt } } },
		})
	end

	function CodeGenerator:ExplainCode(fragment: string, surroundingSource: string?)
		local prompt = "Explain clearly how this Luau code works (functions, variables, Roblox API calls, and side effects):\n```luau\n" .. fragment .. "\n```"
		if type(surroundingSource) == "string" and surroundingSource ~= "" and surroundingSource ~= fragment then
			local clipped = if #surroundingSource > 4000 then string.sub(surroundingSource, 1, 4000) .. "\n-- [truncated]" else surroundingSource
			prompt ..= "\n\nSurrounding script context:\n```luau\n" .. clipped .. "\n```"
		end
		return self._gemini:GenerateContent({
			{ role = "user", parts = { { text = prompt } } },
		})
	end

	function CodeGenerator:InspectInstance(instance: any, customQuestion: string?)
		local focused: string = self._analyzer:BuildFocusedContext(instance)
		local q = customQuestion or "Inspect this Roblox Instance: explain its role in the Place, its properties/attributes, and how to interact with it safely in Luau."
		local prompt = focused .. "\n\n=== QUESTION ===\n" .. q
		return self._gemini:GenerateContent({
			{ role = "user", parts = { { text = prompt } } },
		})
	end

	return CodeGenerator
end

__GEMINI_MODULES["Explorer"] = function()
	-- Explorer: Dex-inspired Roblox Instance tree explorer with real-time signals,
	-- search by Name/ClassName, safe Property/Attribute inspection, and permitted source reading.

	type TreeRow = {
		instance: any,
		depth: number,
		name: string,
		className: string,
		childCount: number,
		hasChildren: boolean,
		isExpanded: boolean,
		isScript: boolean,
		path: string,
	}

	type PropertyEntry = {
		name: string,
		value: any,
		valueText: string,
		valueType: string,
		editable: boolean,
	}

	type AttributeEntry = {
		key: string,
		value: any,
		valueText: string,
		valueType: string,
	}

	local Explorer = {}
	Explorer.__index = Explorer

	Explorer.CORE_SERVICES = {
		"Workspace",
		"Players",
		"ReplicatedStorage",
		"ReplicatedFirst",
		"StarterGui",
		"StarterPlayer",
		"Lighting",
		"SoundService",
	}

	local IGNORED_NAMES: { [string]: boolean } = {
		GeminiAssistantRoot = true,
	}

	local CLASS_PROPERTY_MAP: { { isa: string, props: { { name: string, editable: boolean } } } } = {
		{
			isa = "Instance",
			props = {
				{ name = "Name", editable = true },
				{ name = "ClassName", editable = false },
				{ name = "Parent", editable = false },
				{ name = "Archivable", editable = true },
			},
		},
		{
			isa = "BasePart",
			props = {
				{ name = "Position", editable = true },
				{ name = "Size", editable = true },
				{ name = "Orientation", editable = false },
				{ name = "Anchored", editable = true },
				{ name = "CanCollide", editable = true },
				{ name = "CanTouch", editable = true },
				{ name = "CanQuery", editable = true },
				{ name = "Transparency", editable = true },
				{ name = "Material", editable = false },
				{ name = "Color", editable = true },
			},
		},
		{
			isa = "Model",
			props = {
				{ name = "PrimaryPart", editable = false },
			},
		},
		{
			isa = "Humanoid",
			props = {
				{ name = "Health", editable = true },
				{ name = "MaxHealth", editable = true },
				{ name = "WalkSpeed", editable = true },
				{ name = "JumpPower", editable = true },
				{ name = "JumpHeight", editable = true },
				{ name = "HipHeight", editable = true },
			},
		},
		{
			isa = "Player",
			props = {
				{ name = "UserId", editable = false },
				{ name = "DisplayName", editable = false },
				{ name = "AccountAge", editable = false },
				{ name = "Neutral", editable = false },
			},
		},
		{
			isa = "LuaSourceContainer",
			props = {
				{ name = "Enabled", editable = true },
				{ name = "RunContext", editable = false },
			},
		},
		{
			isa = "LayerCollector",
			props = {
				{ name = "Enabled", editable = true },
				{ name = "ResetOnSpawn", editable = true },
				{ name = "ZIndexBehavior", editable = false },
			},
		},
		{
			isa = "GuiObject",
			props = {
				{ name = "Visible", editable = true },
				{ name = "Position", editable = false },
				{ name = "Size", editable = false },
				{ name = "BackgroundColor3", editable = true },
				{ name = "BackgroundTransparency", editable = true },
				{ name = "ZIndex", editable = true },
				{ name = "Text", editable = true },
				{ name = "TextSize", editable = true },
			},
		},
		{
			isa = "ValueBase",
			props = {
				{ name = "Value", editable = true },
			},
		},
		{
			isa = "Sound",
			props = {
				{ name = "SoundId", editable = true },
				{ name = "Volume", editable = true },
				{ name = "PlaybackSpeed", editable = true },
				{ name = "Looped", editable = true },
				{ name = "IsPlaying", editable = false },
			},
		},
		{
			isa = "Lighting",
			props = {
				{ name = "TimeOfDay", editable = true },
				{ name = "ClockTime", editable = true },
				{ name = "Brightness", editable = true },
				{ name = "FogStart", editable = true },
				{ name = "FogEnd", editable = true },
			},
		},
	}

	local function safeGet(inst: any, key: string): (boolean, any)
		return pcall(function()
			return inst[key]
		end)
	end

	local function formatPropertyValue(val: any): string
		if val == nil then
			return "nil"
		end
		local t = typeof(val)
		if t == "string" then
			if #val > 80 then
				return string.sub(val, 1, 77) .. "..."
			end
			return val
		elseif t == "number" then
			return string.format("%.4g", val)
		elseif t == "boolean" then
			return tostring(val)
		else
			return tostring(val)
		end
	end

	function Explorer.new(compat: any)
		local self: any = setmetatable({}, Explorer)
		self._compat = compat
		self._expanded = {} :: { [any]: boolean }
		self._selected = nil :: any
		self._searchQuery = ""
		self._watched = {} :: { [any]: { any } }
		self._treeListeners = {} :: { () -> () }
		self._selectionListeners = {} :: { (any?) -> () }
		self._dirtyScheduled = false
		self._destroyed = false

		self:_bindRootServices()
		return self
	end

	function Explorer:_notifyTreeChanged()
		if self._destroyed then
			return
		end
		for _, cb in ipairs(self._treeListeners) do
			pcall(cb)
		end
	end

	function Explorer:_scheduleRefresh()
		if self._destroyed or self._dirtyScheduled then
			return
		end
		self._dirtyScheduled = true
		self._compat:Spawn(function()
			self._compat:Wait(0.08)
			self._dirtyScheduled = false
			self:_notifyTreeChanged()
		end)
	end

	function Explorer:_watchInstance(inst: any)
		if self._destroyed or not inst or self._watched[inst] then
			return
		end
		local conns = {} :: { any }
		local function connectSignal(signalGetter: () -> any, handler: (...any) -> ())
			local okSig, sig = pcall(signalGetter)
			if okSig and sig and type(sig.Connect) == "function" then
				local okConn, conn = pcall(function()
					return sig:Connect(handler)
				end)
				if okConn and conn then
					table.insert(conns, conn)
				end
			end
		end

		connectSignal(function()
			return inst.ChildAdded
		end, function(child: any)
			if child and safeGet(child, "Name") then
				self:_scheduleRefresh()
			end
		end)

		connectSignal(function()
			return inst.ChildRemoved
		end, function(child: any)
			self:_unwatchInstance(child)
			if self._selected == child then
				self:Select(nil)
			end
			self:_scheduleRefresh()
		end)

		connectSignal(function()
			return inst:GetPropertyChangedSignal("Name")
		end, function()
			self:_scheduleRefresh()
		end)

		connectSignal(function()
			return inst.AttributeChanged
		end, function()
			if self._selected == inst then
				for _, cb in ipairs(self._selectionListeners) do
					pcall(cb, inst)
				end
			end
		end)

		self._watched[inst] = conns
	end

	function Explorer:_unwatchInstance(inst: any)
		local conns = self._watched[inst]
		if conns then
			for _, conn in ipairs(conns) do
				pcall(function()
					conn:Disconnect()
				end)
			end
			self._watched[inst] = nil
		end
		self._expanded[inst] = nil
	end

	function Explorer:_bindRootServices()
		for _, svcName in ipairs(Explorer.CORE_SERVICES) do
			local svc = self._compat:GetService(svcName)
			if svc then
				self:_watchInstance(svc)
			end
		end
	end

	function Explorer:GetPath(inst: any): string
		if not inst then
			return ""
		end
		local okFull, full = pcall(function()
			return inst:GetFullName()
		end)
		if okFull and type(full) == "string" then
			return full
		end
		return tostring(select(2, safeGet(inst, "Name")) or "?")
	end

	function Explorer:SetSearchQuery(query: string)
		local clean = string.gsub(query or "", "^%s*(.-)%s*$", "%1")
		if self._searchQuery ~= clean then
			self._searchQuery = clean
			self:_notifyTreeChanged()
		end
	end

	function Explorer:GetSearchQuery(): string
		return self._searchQuery
	end

	function Explorer:IsExpanded(inst: any): boolean
		return self._expanded[inst] == true
	end

	function Explorer:ToggleExpand(inst: any): boolean
		if not inst then
			return false
		end
		local newState = not (self._expanded[inst] == true)
		self._expanded[inst] = if newState then true else nil
		if newState then
			self:_watchInstance(inst)
		end
		self:_notifyTreeChanged()
		return newState
	end

	function Explorer:SetExpanded(inst: any, expanded: boolean)
		if not inst then
			return
		end
		self._expanded[inst] = if expanded then true else nil
		if expanded then
			self:_watchInstance(inst)
		end
		self:_notifyTreeChanged()
	end

	function Explorer:Select(inst: any?)
		self._selected = inst
		if inst then
			self:_watchInstance(inst)
		end
		for _, cb in ipairs(self._selectionListeners) do
			pcall(cb, inst)
		end
	end

	function Explorer:GetSelected(): any?
		return self._selected
	end

	function Explorer:Refresh()
		self:_bindRootServices()
		self:_notifyTreeChanged()
		if self._selected then
			for _, cb in ipairs(self._selectionListeners) do
				pcall(cb, self._selected)
			end
		end
	end

	function Explorer:GetVisibleRows(maxRows: number?): { TreeRow }
		local limit = maxRows or 400
		local rows = {} :: { TreeRow }
		local queryLower = string.lower(self._searchQuery)

		local function makeRow(inst: any, depth: number, path: string): TreeRow
			local _, nameVal = safeGet(inst, "Name")
			local _, clsVal = safeGet(inst, "ClassName")
			local okChildren, children = pcall(function()
				return inst:GetChildren()
			end)
			local childCount = if okChildren and type(children) == "table" then #children else 0
			local isScript = false
			pcall(function()
				isScript = inst:IsA("LuaSourceContainer")
			end)
			return {
				instance = inst,
				depth = depth,
				name = tostring(nameVal or "?"),
				className = tostring(clsVal or "Instance"),
				childCount = childCount,
				hasChildren = childCount > 0,
				isExpanded = self._expanded[inst] == true,
				isScript = isScript,
				path = path,
			}
		end

		if queryLower ~= "" then
			-- Search mode across the 8 services by Name or ClassName
			local function searchNode(inst: any, depth: number, pathPrefix: string)
				if #rows >= limit then
					return
				end
				local _, nameVal = safeGet(inst, "Name")
				local nameStr = tostring(nameVal or "?")
				if IGNORED_NAMES[nameStr] then
					return
				end
				local _, clsVal = safeGet(inst, "ClassName")
				local clsStr = tostring(clsVal or "Instance")
				local fullPath = if pathPrefix == "" then nameStr else (pathPrefix .. "." .. nameStr)

				if string.find(string.lower(nameStr), queryLower, 1, true)
					or string.find(string.lower(clsStr), queryLower, 1, true)
				then
					table.insert(rows, makeRow(inst, 0, fullPath))
				end

				if nameStr == "Terrain" and clsStr == "Terrain" then
					return
				end

				local okChildren, children = pcall(function()
					return inst:GetChildren()
				end)
				if okChildren and type(children) == "table" then
					for _, child in ipairs(children) do
						if #rows >= limit then
							break
						end
						searchNode(child, depth + 1, fullPath)
					end
				end
			end

			for _, svcName in ipairs(Explorer.CORE_SERVICES) do
				local svc = self._compat:GetService(svcName)
				if svc then
					searchNode(svc, 0, "")
				end
			end
			return rows
		end

		-- Hierarchical expanded tree mode
		local function visit(inst: any, depth: number, pathPrefix: string)
			if #rows >= limit then
				return
			end
			local _, nameVal = safeGet(inst, "Name")
			local nameStr = tostring(nameVal or "?")
			if IGNORED_NAMES[nameStr] then
				return
			end
			local fullPath = if pathPrefix == "" then nameStr else (pathPrefix .. "." .. nameStr)
			local row = makeRow(inst, depth, fullPath)
			table.insert(rows, row)

			if row.isExpanded and row.hasChildren then
				self:_watchInstance(inst)
				local okChildren, children = pcall(function()
					return inst:GetChildren()
				end)
				if okChildren and type(children) == "table" then
					local sorted = table.clone(children)
					table.sort(sorted, function(a, b)
						local _, na = safeGet(a, "Name")
						local _, nb = safeGet(b, "Name")
						return tostring(na or "") < tostring(nb or "")
					end)
					for _, child in ipairs(sorted) do
						if #rows >= limit then
							break
						end
						visit(child, depth + 1, fullPath)
					end
				end
			end
		end

		for _, svcName in ipairs(Explorer.CORE_SERVICES) do
			local svc = self._compat:GetService(svcName)
			if svc then
				visit(svc, 0, "")
			end
		end

		return rows
	end

	function Explorer:GetProperties(inst: any): { PropertyEntry }
		if not inst then
			return {}
		end
		local seen = {} :: { [string]: boolean }
		local entries = {} :: { PropertyEntry }

		local function addProp(name: string, val: any, editable: boolean)
			if seen[name] then
				return
			end
			seen[name] = true
			table.insert(entries, {
				name = name,
				value = val,
				valueText = formatPropertyValue(val),
				valueType = typeof(val),
				editable = editable,
			})
		end

		-- Curated safe property list via IsA
		for _, block in ipairs(CLASS_PROPERTY_MAP) do
			local matches = false
			pcall(function()
				matches = inst:IsA(block.isa)
			end)
			if matches then
				for _, propDef in ipairs(block.props) do
					local okVal, val = safeGet(inst, propDef.name)
					if okVal then
						addProp(propDef.name, val, propDef.editable)
					end
				end
			end
		end

		-- Optional executor getproperties enrichment if present
		local getPropsFn = self._compat._resolved and self._compat._resolved.getproperties
		if type(getPropsFn) == "function" then
			local okExec, propMap = pcall(getPropsFn, inst)
			if okExec and type(propMap) == "table" then
				local extraNames = {}
				for k in pairs(propMap) do
					if type(k) == "string" and not seen[k] then
						table.insert(extraNames, k)
					end
				end
				table.sort(extraNames)
				for i = 1, math.min(#extraNames, 25) do
					local k = extraNames[i]
					addProp(k, propMap[k], false)
				end
			end
		end

		return entries
	end

	function Explorer:SetProperty(inst: any, propName: string, rawInput: string): (boolean, string?)
		if not inst then
			return false, "No instance selected"
		end
		local okCur, curVal = safeGet(inst, propName)
		if not okCur then
			return false, "Property not readable: " .. propName
		end

		local targetType = typeof(curVal)
		local parsed: any = rawInput

		if targetType == "boolean" then
			local lower = string.lower((string.gsub(rawInput, "%s+", "")))
			if lower == "true" or lower == "1" then
				parsed = true
			elseif lower == "false" or lower == "0" then
				parsed = false
			else
				return false, "Expected boolean (true/false)"
			end
		elseif targetType == "number" then
			local n = tonumber(rawInput)
			if not n then
				return false, "Expected number"
			end
			parsed = n
		elseif targetType == "Vector3" then
			local x, y, z = string.match(rawInput, "^%s*([%-%.%deE]+)%s*,%s*([%-%.%deE]+)%s*,%s*([%-%.%deE]+)%s*$")
			local vec3 = self._compat:GetGlobal("Vector3")
			if not x or not vec3 then
				return false, "Expected 'x, y, z'"
			end
			parsed = vec3.new(tonumber(x), tonumber(y), tonumber(z))
		elseif targetType == "Color3" then
			local r, g, b = string.match(rawInput, "^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*$")
			local col3 = self._compat:GetGlobal("Color3")
			if not r or not col3 then
				return false, "Expected 'R, G, B' (0-255)"
			end
			parsed = col3.fromRGB(tonumber(r), tonumber(g), tonumber(b))
		end

		local okSet, errSet = pcall(function()
			inst[propName] = parsed
		end)
		if not okSet then
			return false, tostring(errSet)
		end
		return true, nil
	end

	function Explorer:GetAttributes(inst: any): { AttributeEntry }
		if not inst then
			return {}
		end
		local ok, attrs = pcall(function()
			return inst:GetAttributes()
		end)
		if not ok or type(attrs) ~= "table" then
			return {}
		end
		local list = {} :: { AttributeEntry }
		for k, v in pairs(attrs) do
			table.insert(list, {
				key = tostring(k),
				value = v,
				valueText = formatPropertyValue(v),
				valueType = typeof(v),
			})
		end
		table.sort(list, function(a, b)
			return a.key < b.key
		end)
		return list
	end

	function Explorer:ReadScriptSource(inst: any): (string?, string)
		return self._compat:ReadScriptSource(inst)
	end

	function Explorer:OnTreeChanged(cb: () -> ()): () -> ()
		table.insert(self._treeListeners, cb)
		return function()
			local idx = table.find(self._treeListeners, cb)
			if idx then
				table.remove(self._treeListeners, idx)
			end
		end
	end

	function Explorer:OnSelectionChanged(cb: (any?) -> ()): () -> ()
		table.insert(self._selectionListeners, cb)
		return function()
			local idx = table.find(self._selectionListeners, cb)
			if idx then
				table.remove(self._selectionListeners, idx)
			end
		end
	end

	function Explorer:Destroy()
		self._destroyed = true
		for _, conns in pairs(self._watched) do
			for _, conn in ipairs(conns) do
				pcall(function()
					conn:Disconnect()
				end)
			end
		end
		table.clear(self._watched)
		table.clear(self._expanded)
		table.clear(self._treeListeners)
		table.clear(self._selectionListeners)
	end

	return Explorer
end

__GEMINI_MODULES["ScriptEditor"] = function()
	-- ScriptEditor: Full Luau code editor core (syntax highlighting to Roblox RichText,
	-- line numbers, find/replace, selection caching for Ask AI, undo stack, save/load, and explicit Run).

	type FindMatch = {
		startPos: number,
		endPos: number,
		line: number,
	}

	type SelectionFragment = {
		fragment: string,
		isSelection: boolean,
		startPos: number,
		endPos: number,
	}

	type RunResult = {
		ok: boolean,
		output: { string },
		error: string?,
	}

	local ScriptEditor = {}
	ScriptEditor.__index = ScriptEditor

	local COLORS = {
		keyword = "#FF7B72",
		builtin = "#79C0FF",
		string = "#A5D6FF",
		comment = "#8B949E",
		number = "#D2A8FF",
		operator = "#FFA657",
		plain = "#E6EDF3",
	}

	local LUAU_KEYWORDS: { [string]: boolean } = {
		["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
		["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
		["function"] = true, ["if"] = true, ["in"] = true, ["local"] = true,
		["nil"] = true, ["not"] = true, ["or"] = true, ["repeat"] = true,
		["return"] = true, ["then"] = true, ["true"] = true, ["until"] = true,
		["while"] = true, ["continue"] = true, ["export"] = true, ["type"] = true,
	}

	local LUAU_BUILTINS: { [string]: boolean } = {
		["game"] = true, ["workspace"] = true, ["script"] = true, ["math"] = true,
		["string"] = true, ["table"] = true, ["task"] = true, ["coroutine"] = true,
		["bit32"] = true, ["buffer"] = true, ["utf8"] = true, ["os"] = true,
		["debug"] = true, ["Instance"] = true, ["Vector3"] = true, ["Vector2"] = true,
		["CFrame"] = true, ["UDim2"] = true, ["UDim"] = true, ["Color3"] = true,
		["BrickColor"] = true, ["Enum"] = true, ["TweenInfo"] = true, ["NumberRange"] = true,
		["Rect"] = true, ["Font"] = true, ["print"] = true, ["warn"] = true,
		["error"] = true, ["pcall"] = true, ["xpcall"] = true, ["typeof"] = true,
		["type"] = true, ["pairs"] = true, ["ipairs"] = true, ["next"] = true,
		["select"] = true, ["unpack"] = true, ["setmetatable"] = true, ["getmetatable"] = true,
		["tostring"] = true, ["tonumber"] = true, ["require"] = true, ["tick"] = true,
		["self"] = true,
	}

	local function escapeRichText(s: string): string
		local out = string.gsub(s, "&", "&amp;")
		out = string.gsub(out, "<", "&lt;")
		out = string.gsub(out, ">", "&gt;")
		return out
	end

	local function matchLongBracketStart(src: string, pos: number): (number?, number?)
		if string.sub(src, pos, pos) ~= "[" then
			return nil, nil
		end
		local eqCount = 0
		local i = pos + 1
		while string.sub(src, i, i) == "=" do
			eqCount += 1
			i += 1
		end
		if string.sub(src, i, i) == "[" then
			return i + 1, eqCount
		end
		return nil, nil
	end

	local function findLongBracketEnd(src: string, startAfterOpen: number, eqCount: number): number
		local closer = "]" .. string.rep("=", eqCount) .. "]"
		local _, foundEnd = string.find(src, closer, startAfterOpen, true)
		if foundEnd then
			return foundEnd
		end
		return #src
	end

	function ScriptEditor.HighlightLuau(source: string): string
		if type(source) ~= "string" or source == "" then
			return ""
		end

		local len = #source
		local pos = 1
		local chunks = {} :: { string }
		local lastColor: string? = nil
		local pendingPlain = {} :: { string }

		local function flushPlain()
			if #pendingPlain > 0 then
				table.insert(chunks, escapeRichText(table.concat(pendingPlain)))
				table.clear(pendingPlain)
				lastColor = nil
			end
		end

		local function emitToken(text: string, color: string?)
			if not color or color == COLORS.plain then
				table.insert(pendingPlain, text)
				return
			end
			flushPlain()
			local escaped = escapeRichText(text)
			if lastColor == color and #chunks > 0 then
				-- Merge consecutive identical color spans cleanly
				local prev = chunks[#chunks]
				if string.sub(prev, -7) == "</font>" then
					chunks[#chunks] = string.sub(prev, 1, #prev - 7) .. escaped .. "</font>"
					return
				end
			end
			table.insert(chunks, string.format('<font color="%s">%s</font>', color, escaped))
			lastColor = color
		end

		while pos <= len do
			local ch = string.sub(source, pos, pos)

			-- 1. Comments (-- or --[[...]])
			if ch == "-" and string.sub(source, pos + 1, pos + 1) == "-" then
				local afterOpen, eqCount = matchLongBracketStart(source, pos + 2)
				if afterOpen and eqCount ~= nil then
					local endPos = findLongBracketEnd(source, afterOpen, eqCount)
					emitToken(string.sub(source, pos, endPos), COLORS.comment)
					pos = endPos + 1
				else
					local nl = string.find(source, "\n", pos + 2, true)
					local endPos = if nl then (nl - 1) else len
					emitToken(string.sub(source, pos, endPos), COLORS.comment)
					pos = endPos + 1
				end

			-- 2. Long strings [[...]] / [=[...]=]
			elseif ch == "[" then
				local afterOpen, eqCount = matchLongBracketStart(source, pos)
				if afterOpen and eqCount ~= nil then
					local endPos = findLongBracketEnd(source, afterOpen, eqCount)
					emitToken(string.sub(source, pos, endPos), COLORS.string)
					pos = endPos + 1
				else
					emitToken(ch, COLORS.operator)
					pos += 1
				end

			-- 3. Quoted / backtick strings
			elseif ch == '"' or ch == "'" or ch == "`" then
				local quote = ch
				local i = pos + 1
				while i <= len do
					local c = string.sub(source, i, i)
					if c == "\\" then
						i += 2
					elseif c == quote then
						i += 1
						break
					elseif c == "\n" and quote ~= "`" then
						break
					else
						i += 1
					end
				end
				emitToken(string.sub(source, pos, math.min(len, i - 1)), COLORS.string)
				pos = i

			-- 4. Numbers (hex, binary, decimal, float)
			elseif (ch >= "0" and ch <= "9") or (ch == "." and string.match(string.sub(source, pos + 1, pos + 1), "%d") ~= nil) then
				local numMatch = string.match(source, "^0[xX][%da-fA-F_]+", pos)
					or string.match(source, "^0[bB][01_]+", pos)
					or string.match(source, "^%d[%d_]*%.?[%d_]*[eE]?[+-]?[%d_]*", pos)
				if numMatch and #numMatch > 0 then
					emitToken(numMatch, COLORS.number)
					pos += #numMatch
				else
					emitToken(ch, COLORS.operator)
					pos += 1
				end

			-- 5. Identifiers / Keywords / Builtins
			elseif string.match(ch, "[%a_]") then
				local ident = string.match(source, "^[%a_][%w_]*", pos) :: string
				if LUAU_KEYWORDS[ident] then
					emitToken(ident, COLORS.keyword)
				elseif LUAU_BUILTINS[ident] then
					emitToken(ident, COLORS.builtin)
				else
					emitToken(ident, nil)
				end
				pos += #ident

			-- 6. Whitespace (preserved verbatim)
			elseif ch == " " or ch == "\t" or ch == "\n" or ch == "\r" then
				local ws = string.match(source, "^[ \t\n\r]+", pos) :: string
				emitToken(ws, nil)
				pos += #ws

			-- 7. Operators / Punctuation
			else
				local twoChar = string.sub(source, pos, pos + 1)
				if twoChar == "==" or twoChar == "~=" or twoChar == "<=" or twoChar == ">="
					or twoChar == ".." or twoChar == "+=" or twoChar == "-=" or twoChar == "*="
					or twoChar == "/=" or twoChar == "::" or twoChar == "->"
				then
					emitToken(twoChar, COLORS.operator)
					pos += 2
				else
					emitToken(ch, COLORS.operator)
					pos += 1
				end
			end
		end

		flushPlain()
		return table.concat(chunks)
	end

	function ScriptEditor.GenerateLineNumbers(source: string): (string, number)
		if type(source) ~= "string" or source == "" then
			return "1", 1
		end
		local lineCount = 1
		for _ in string.gmatch(source, "\n") do
			lineCount += 1
		end
		local nums = table.create(lineCount)
		for i = 1, lineCount do
			nums[i] = tostring(i)
		end
		return table.concat(nums, "\n"), lineCount
	end

	function ScriptEditor.new(compat: any, history: any)
		local self: any = setmetatable({}, ScriptEditor)
		self._compat = compat
		self._history = history
		self._text = "-- Gemini AI Luau Editor\nlocal Players = game:GetService(\"Players\")\nprint(\"Ready:\", Players.LocalPlayer)\n"
		self._scriptName = "untitled.luau"
		self._undoStack = {} :: { string }
		self._cursorPos = 1
		self._selectionStart = -1
		self._cachedSelStart = -1
		self._cachedSelEnd = -1
		self._cachedCursorPos = 1
		self._listeners = {} :: { (string) -> () }
		return self
	end

	function ScriptEditor:GetText(): string
		return self._text
	end

	function ScriptEditor:GetScriptName(): string
		return self._scriptName
	end

	function ScriptEditor:SetScriptName(name: string)
		if type(name) == "string" and name ~= "" then
			self._scriptName = name
		end
	end

	function ScriptEditor:SetText(newText: string, pushUndo: boolean?)
		local shouldPush = if pushUndo ~= nil then pushUndo else true
		if newText == self._text then
			return
		end
		if shouldPush then
			table.insert(self._undoStack, self._text)
			if #self._undoStack > 30 then
				table.remove(self._undoStack, 1)
			end
		end
		self._text = newText
		self:ClearCachedSelection()
		for _, cb in ipairs(self._listeners) do
			pcall(cb, self._text)
		end
	end

	function ScriptEditor:Undo(): boolean
		if #self._undoStack == 0 then
			return false
		end
		local prev = table.remove(self._undoStack) :: string
		self:SetText(prev, false)
		return true
	end

	function ScriptEditor:UpdateSelection(cursorPos: number, selectionStart: number, isFocused: boolean?)
		self._cursorPos = cursorPos
		self._selectionStart = selectionStart
		if selectionStart ~= -1 and cursorPos ~= -1 and selectionStart ~= cursorPos then
			self._cachedSelStart = selectionStart
			self._cachedSelEnd = cursorPos
			self._cachedCursorPos = cursorPos
		elseif isFocused == true and cursorPos >= 1 then
			-- User clicked/moved cursor inside focused TextBox without selection
			self._cachedSelStart = -1
			self._cachedSelEnd = -1
			self._cachedCursorPos = cursorPos
		end
	end

	function ScriptEditor:ClearCachedSelection()
		self._cachedSelStart = -1
		self._cachedSelEnd = -1
	end

	function ScriptEditor:GetSelectedOrContextFragment(): SelectionFragment
		local text = self._text
		local selStart = self._selectionStart
		local cursor = self._cursorPos

		-- Fallback to cached selection (TextBox resets SelectionStart when button steals focus)
		if selStart == -1 or cursor == -1 or selStart == cursor then
			selStart = self._cachedSelStart
			cursor = self._cachedSelEnd
		end

		if selStart ~= -1 and cursor ~= -1 and selStart ~= cursor then
			local a = math.max(1, math.min(selStart, cursor))
			local b = math.min(#text, math.max(selStart, cursor) - 1)
			if b >= a then
				return {
					fragment = string.sub(text, a, b),
					isSelection = true,
					startPos = a,
					endPos = b,
				}
			end
		end

		-- Fallback: current line around cursor if text is large, or whole script if compact
		if #text <= 1500 then
			return {
				fragment = text,
				isSelection = false,
				startPos = 1,
				endPos = #text,
			}
		end

		local c = math.max(1, math.min(#text, self._cachedCursorPos))
		local lineStart = 1
		for i = c - 1, 1, -1 do
			if string.sub(text, i, i) == "\n" then
				lineStart = i + 1
				break
			end
		end
		local nextNl = string.find(text, "\n", c, true)
		local lineEnd = if nextNl then (nextNl - 1) else #text
		return {
			fragment = string.sub(text, lineStart, lineEnd),
			isSelection = false,
			startPos = lineStart,
			endPos = lineEnd,
		}
	end

	function ScriptEditor:FindMatches(query: string, caseSensitive: boolean?): { FindMatch }
		if type(query) ~= "string" or query == "" then
			return {}
		end
		local sensitive = caseSensitive == true
		local haystack = if sensitive then self._text else string.lower(self._text)
		local needle = if sensitive then query else string.lower(query)

		local matches = {} :: { FindMatch }
		local pos = 1
		local currentLine = 1
		local lastCountedPos = 1

		while true do
			local s, e = string.find(haystack, needle, pos, true)
			if not s or not e then
				break
			end
			for _ in string.gmatch(string.sub(self._text, lastCountedPos, s - 1), "\n") do
				currentLine += 1
			end
			lastCountedPos = s
			table.insert(matches, {
				startPos = s,
				endPos = e,
				line = currentLine,
			})
			pos = e + 1
		end
		return matches
	end

	function ScriptEditor:ReplaceMatch(match: FindMatch, replacement: string): boolean
		if not match or match.startPos < 1 or match.endPos > #self._text then
			return false
		end
		local updated = string.sub(self._text, 1, match.startPos - 1)
			.. replacement
			.. string.sub(self._text, match.endPos + 1)
		self:SetText(updated, true)
		return true
	end

	function ScriptEditor:ReplaceAll(query: string, replacement: string, caseSensitive: boolean?): number
		local matches = self:FindMatches(query, caseSensitive)
		if #matches == 0 then
			return 0
		end
		local parts = {}
		local cursor = 1
		for _, m: FindMatch in ipairs(matches) do
			if m.startPos > cursor then
				table.insert(parts, string.sub(self._text, cursor, m.startPos - 1))
			end
			table.insert(parts, replacement)
			cursor = m.endPos + 1
		end
		if cursor <= #self._text then
			table.insert(parts, string.sub(self._text, cursor))
		end
		self:SetText(table.concat(parts), true)
		return #matches
	end

	function ScriptEditor:CopyCode(): (boolean, string?)
		return self._compat:SetClipboard(self._text)
	end

	function ScriptEditor:Save(name: string?): (boolean, string)
		local targetName = if name and name ~= "" then name else self._scriptName
		self._scriptName = targetName
		return self._history:SaveScript(targetName, self._text)
	end

	function ScriptEditor:Load(name: string): (boolean, string?)
		local ok, contentOrErr = self._history:LoadScript(name)
		if not ok then
			return false, contentOrErr
		end
		self._scriptName = name
		self:SetText(contentOrErr, true)
		return true, nil
	end

	function ScriptEditor:ListSaved()
		return self._history:ListScripts()
	end

	function ScriptEditor:CheckSyntax(): (boolean, string?)
		local ok, _, err = self._compat:CompileLuau(self._text, self._scriptName)
		return ok, err
	end

	-- Executes the editor script ONLY on explicit user confirmation/action.
	function ScriptEditor:ExecuteManual(userConfirmed: boolean): RunResult
		if not userConfirmed then
			return {
				ok = false,
				output = {},
				error = "Execution blocked: explicit user confirmation is required.",
			}
		end

		local okCompile, fn, compileErr = self._compat:CompileLuau(self._text, self._scriptName)
		if not okCompile or not fn then
			return {
				ok = false,
				output = {},
				error = "Syntax error: " .. tostring(compileErr),
			}
		end

		local outputLog = {} :: { string }
		local envProxy = setmetatable({
			print = function(...: any)
				local args = table.pack(...)
				local strs = {}
				for i = 1, args.n do
					table.insert(strs, tostring(args[i]))
				end
				table.insert(outputLog, table.concat(strs, "\t"))
			end,
			warn = function(...: any)
				local args = table.pack(...)
				local strs = {}
				for i = 1, args.n do
					table.insert(strs, tostring(args[i]))
				end
				table.insert(outputLog, "[WARN] " .. table.concat(strs, "\t"))
			end,
		}, {
			__index = self._compat._env,
			__newindex = self._compat._env,
		})

		local setfenvFn = self._compat:GetGlobal("setfenv")
		if type(setfenvFn) == "function" then
			pcall(setfenvFn, fn, envProxy)
		end

		local okRun, runErr = xpcall(fn, function(err)
			return tostring(err)
		end)

		if not okRun then
			return {
				ok = false,
				output = outputLog,
				error = tostring(runErr),
			}
		end

		return {
			ok = true,
			output = outputLog,
			error = nil,
		}
	end

	function ScriptEditor:OnTextChanged(cb: (string) -> ()): () -> ()
		table.insert(self._listeners, cb)
		return function()
			local idx = table.find(self._listeners, cb)
			if idx then
				table.remove(self._listeners, idx)
			end
		end
	end

	return ScriptEditor
end

__GEMINI_MODULES["Theme"] = function()
	-- Theme: WindUI Dark color tokens (#101010 / #18181b / #2A2A2C / #0091FF / #33C759),
	-- 4px grid spacing, rounded WindUI proportions, Tween animations, and UI element factories.

	type LayoutProfile = {
		isMobile: boolean,
		windowWidth: number,
		windowHeight: number,
		sidebarWidth: number,
		headerHeight: number,
		rowHeight: number,
		buttonHeight: number,
		fontSize: number,
		smallFontSize: number,
		codeFontSize: number,
		padding: number,
		gap: number,
	}

	type FrameProps = {
		name: string?,
		size: any?,
		position: any?,
		colorKey: string?,
		corner: number?,
		stroke: boolean?,
		strokeColorKey: string?,
		layoutOrder: number?,
	}

	type LabelProps = {
		name: string?,
		text: string?,
		size: any?,
		position: any?,
		textSize: number?,
		colorKey: string?,
		font: any?,
		wrapped: boolean?,
		richText: boolean?,
		alignX: any?,
		alignY: any?,
		layoutOrder: number?,
	}

	type ButtonProps = {
		name: string?,
		text: string,
		size: any?,
		position: any?,
		colorKey: string?,
		textColorKey: string?,
		textSize: number?,
		corner: number?,
		stroke: boolean?,
		font: any?,
		layoutOrder: number?,
		onClick: (() -> ())?,
	}

	type TextBoxProps = {
		name: string?,
		text: string?,
		placeholder: string?,
		size: any?,
		position: any?,
		colorKey: string?,
		textSize: number?,
		font: any?,
		multiLine: boolean?,
		clearOnFocus: boolean?,
		wrapped: boolean?,
		layoutOrder: number?,
	}

	type ScrollProps = {
		name: string?,
		size: any?,
		position: any?,
		colorKey: string?,
		transparency: number?,
	}

	local Theme = {}
	Theme.__index = Theme

	-- Exact WindUI Dark Theme palette (Footagesus/WindUI src/themes/Init.lua)
	Theme.Palette = {
		deepest = { 16, 16, 16 },        -- #101010 (WindUI Background)
		bg = { 16, 16, 16 },             -- #101010
		surface = { 24, 24, 27 },        -- #18181b (WindUI Accent / Sidebar)
		elevated = { 42, 42, 44 },       -- #2A2A2C (WindUI ElementBackground)
		hover = { 56, 56, 62 },          -- #38383e
		border = { 70, 70, 78 },         -- subtle white/neutral outline
		text = { 255, 255, 255 },        -- #FFFFFF
		textMuted = { 161, 161, 170 },   -- #a1a1aa (WindUI Icon/Secondary)
		textDim = { 144, 143, 149 },     -- #908F95 (WindUI SliderIcon/Meta)
		primaryFill = { 0, 145, 255 },   -- #0091FF (WindUI Primary)
		primaryText = { 255, 255, 255 }, -- #FFFFFF
		accent = { 0, 145, 255 },        -- #0091FF
		success = { 51, 199, 89 },       -- #33C759 (WindUI Toggle)
		warning = { 236, 162, 1 },       -- #ECA201
		danger = { 239, 79, 29 },        -- #EF4F1D
		codeBg = { 16, 16, 16 },         -- #101010
		userBubble = { 42, 42, 44 },     -- #2A2A2C
		aiBubble = { 24, 24, 27 },       -- #18181b
	}

	function Theme.new(compat: any)
		local self = setmetatable({}, Theme)
		self._compat = compat
		self._Color3 = compat:GetGlobal("Color3")
		self._UDim2 = compat:GetGlobal("UDim2")
		self._UDim = compat:GetGlobal("UDim")
		self._Vector2 = compat:GetGlobal("Vector2")
		self._Enum = compat:GetEnum()
		self._TweenInfo = compat:GetGlobal("TweenInfo")
		self._TweenService = compat:GetService("TweenService")
		return self
	end

	function Theme:Color(key: string): any
		local rgb = Theme.Palette[key] or Theme.Palette.bg
		return self._Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	end

	local function snap4(n: number): number
		return math.floor((n + 2) / 4) * 4
	end

	function Theme:GetLayoutProfile(viewportX: number, viewportY: number, touchEnabled: boolean, uiScale: number?): LayoutProfile
		local scale = uiScale or 1.0
		local isMobile = (viewportX < 760) or (touchEnabled and viewportX < 920)
		local rawW = if isMobile then math.clamp(viewportX * 0.88, 300, 480) else math.min(640 * scale, viewportX * 0.68)
		local rawH = if isMobile then math.clamp(viewportY * 0.72, 320, 440) else math.min(440 * scale, viewportY * 0.70)

		return {
			isMobile = isMobile,
			windowWidth = snap4(rawW),
			windowHeight = snap4(rawH),
			sidebarWidth = if isMobile then 104 else 148,
			headerHeight = 40,
			rowHeight = if isMobile then 32 else 28,
			buttonHeight = if isMobile then 32 else 28,
			fontSize = 13,
			smallFontSize = 12,
			codeFontSize = 12,
			padding = 8,
			gap = 8,
		}
	end

	function Theme:Tween(instance: any, duration: number, props: { [string]: any })
		if not self._TweenService or not self._TweenInfo or not self._Enum then
			for k, v in pairs(props) do
				pcall(function()
					instance[k] = v
				end)
			end
			return nil
		end
		local ok: boolean, tween: any = pcall(function()
			local info = self._TweenInfo.new(duration, self._Enum.EasingStyle.Quint, self._Enum.EasingDirection.Out)
			local tw = self._TweenService:Create(instance, info, props)
			tw:Play()
			return tw
		end)
		if ok then
			return tween
		end
		return nil
	end

	function Theme:AddCorner(parent: any, radius: number?)
		local c = self._compat:NewInstance("UICorner", parent)
		c.CornerRadius = self._UDim.new(0, radius or 12)
		return c
	end

	function Theme:AddStroke(parent: any, colorKey: string?, thickness: number?, transparency: number?)
		local s = self._compat:NewInstance("UIStroke", parent)
		s.Color = self:Color(colorKey or "border")
		s.Thickness = thickness or 1
		pcall(function()
			s.Transparency = transparency or 0.45
			s.ApplyStrokeMode = self._Enum.ApplyStrokeMode.Border
		end)
		return s
	end

	function Theme:AddPadding(parent: any, px: number, py: number?)
		local p = self._compat:NewInstance("UIPadding", parent)
		local y = py or px
		p.PaddingLeft = self._UDim.new(0, px)
		p.PaddingRight = self._UDim.new(0, px)
		p.PaddingTop = self._UDim.new(0, y)
		p.PaddingBottom = self._UDim.new(0, y)
		return p
	end

	function Theme:AddListLayout(parent: any, spacing: number?, horizontal: boolean?)
		local l = self._compat:NewInstance("UIListLayout", parent)
		l.Padding = self._UDim.new(0, spacing or 6)
		l.SortOrder = self._Enum.SortOrder.LayoutOrder
		if horizontal then
			l.FillDirection = self._Enum.FillDirection.Horizontal
			l.VerticalAlignment = self._Enum.VerticalAlignment.Center
		else
			l.FillDirection = self._Enum.FillDirection.Vertical
		end
		return l
	end

	function Theme:CreateHairline(parent: any, position: any?, colorKey: string?): any
		local line = self._compat:NewInstance("Frame", parent)
		line.Name = "Hairline"
		line.Size = self._UDim2.new(1, 0, 0, 1)
		line.Position = position or self._UDim2.new(0, 0, 1, -1)
		line.BackgroundColor3 = self:Color(colorKey or "border")
		line.BackgroundTransparency = 0.55
		line.BorderSizePixel = 0
		return line
	end

	function Theme:CreateFrame(parent: any, props: FrameProps?): any
		local opts: FrameProps = (props or {}) :: any
		local f = self._compat:NewInstance("Frame", parent)
		f.Name = opts.name or "Frame"
		f.Size = opts.size or self._UDim2.new(1, 0, 1, 0)
		f.Position = opts.position or self._UDim2.new(0, 0, 0, 0)
		f.BackgroundColor3 = self:Color(opts.colorKey or "surface")
		f.BorderSizePixel = 0
		if opts.layoutOrder then
			f.LayoutOrder = opts.layoutOrder
		end
		if opts.corner and opts.corner > 0 then
			self:AddCorner(f, opts.corner)
		end
		if opts.stroke then
			self:AddStroke(f, opts.strokeColorKey)
		end
		return f
	end

	function Theme:CreateLabel(parent: any, props: LabelProps): any
		local lbl = self._compat:NewInstance("TextLabel", parent)
		lbl.Name = props.name or "Label"
		lbl.Size = props.size or self._UDim2.new(1, 0, 0, 20)
		lbl.Position = props.position or self._UDim2.new(0, 0, 0, 0)
		lbl.BackgroundTransparency = 1
		lbl.BorderSizePixel = 0
		lbl.Text = props.text or ""
		lbl.TextSize = props.textSize or 13
		lbl.TextColor3 = self:Color(props.colorKey or "text")
		lbl.Font = props.font or self._Enum.Font.Gotham
		lbl.TextWrapped = props.wrapped == true
		lbl.RichText = props.richText == true
		lbl.TextXAlignment = props.alignX or self._Enum.TextXAlignment.Left
		lbl.TextYAlignment = props.alignY or self._Enum.TextYAlignment.Center
		if props.layoutOrder then
			lbl.LayoutOrder = props.layoutOrder
		end
		return lbl
	end

	function Theme:CreateButton(parent: any, props: ButtonProps): any
		local btn = self._compat:NewInstance("TextButton", parent)
		btn.Name = props.name or "Button"
		btn.Size = props.size or self._UDim2.new(0, 88, 0, 28)
		btn.Position = props.position or self._UDim2.new(0, 0, 0, 0)
		btn.BackgroundColor3 = self:Color(props.colorKey or "elevated")
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = true
		btn.Text = props.text
		btn.TextSize = props.textSize or 12
		btn.TextColor3 = self:Color(props.textColorKey or "text")
		btn.Font = props.font or self._Enum.Font.GothamMedium
		if props.layoutOrder then
			btn.LayoutOrder = props.layoutOrder
		end
		self:AddCorner(btn, props.corner or 10)
		if props.stroke ~= false then
			self:AddStroke(btn)
		end
		if props.onClick then
			btn.MouseButton1Click:Connect(props.onClick)
		end
		return btn
	end

	function Theme:CreateTextBox(parent: any, props: TextBoxProps): any
		local box = self._compat:NewInstance("TextBox", parent)
		box.Name = props.name or "Input"
		box.Size = props.size or self._UDim2.new(1, 0, 0, 32)
		box.Position = props.position or self._UDim2.new(0, 0, 0, 0)
		box.BackgroundColor3 = self:Color(props.colorKey or "deepest")
		box.BorderSizePixel = 0
		box.Text = props.text or ""
		box.PlaceholderText = props.placeholder or ""
		box.PlaceholderColor3 = self:Color("textDim")
		box.TextColor3 = self:Color("text")
		box.TextSize = props.textSize or 13
		box.Font = props.font or self._Enum.Font.Gotham
		box.MultiLine = props.multiLine == true
		box.ClearTextOnFocus = props.clearOnFocus == true
		box.TextWrapped = if props.wrapped ~= nil then props.wrapped else (props.multiLine == true)
		box.TextXAlignment = self._Enum.TextXAlignment.Left
		box.TextYAlignment = if props.multiLine then self._Enum.TextYAlignment.Top else self._Enum.TextYAlignment.Center
		if props.layoutOrder then
			box.LayoutOrder = props.layoutOrder
		end
		self:AddCorner(box, 10)
		self:AddStroke(box)
		self:AddPadding(box, 8, 4)
		return box
	end

	function Theme:CreateScrollingFrame(parent: any, props: ScrollProps?): any
		local opts: ScrollProps = (props or {}) :: any
		local sf = self._compat:NewInstance("ScrollingFrame", parent)
		sf.Name = opts.name or "Scroll"
		sf.Size = opts.size or self._UDim2.new(1, 0, 1, 0)
		sf.Position = opts.position or self._UDim2.new(0, 0, 0, 0)
		sf.BackgroundColor3 = self:Color(opts.colorKey or "surface")
		sf.BackgroundTransparency = if opts.transparency ~= nil then opts.transparency else 1
		sf.BorderSizePixel = 0
		sf.ScrollBarThickness = 4
		sf.ScrollBarImageColor3 = self:Color("border")
		sf.AutomaticCanvasSize = self._Enum.AutomaticSize.Y
		sf.CanvasSize = self._UDim2.new(0, 0, 0, 0)
		return sf
	end

	return Theme
end

__GEMINI_MODULES["MarkdownRenderer"] = function()
	-- MarkdownRenderer: Parses Gemini Markdown responses into structured blocks and renders them
	-- with unslopped 4px spacing, nested radii, quiet mono headers, and interactive code actions.

	type MarkdownBlock = {
		kind: "heading" | "paragraph" | "bullet" | "quote" | "codeblock",
		text: string,
		level: number?,
		language: string?,
	}

	local MarkdownRenderer = {}
	MarkdownRenderer.__index = MarkdownRenderer

	local function escapeXml(s: string): string
		local out = string.gsub(s, "&", "&amp;")
		out = string.gsub(out, "<", "&lt;")
		out = string.gsub(out, ">", "&gt;")
		return out
	end

	function MarkdownRenderer.FormatInlineRichText(raw: string): string
		local tokens: { [string]: string } = {}
		local placeholderIdx = 0

		local withCodePlaceholders = string.gsub(raw, "`([^`]+)`", function(codeText: string): string
			placeholderIdx += 1
			local key = string.format("\1CODE%d\2", placeholderIdx)
			tokens[key] = string.format('<font face="Code" color="#93C5FD">%s</font>', escapeXml(codeText))
			return key
		end)

		local escaped = escapeXml(withCodePlaceholders)
		escaped = string.gsub(escaped, "%*%*(.-)%*%*", "<b>%1</b>")
		-- Avoid italic emphasis per typography pass; keep emphasis clean
		escaped = string.gsub(escaped, "%*([^%*]+)%*", "%1")

		local restored = string.gsub(escaped, "\1CODE%d+\2", function(key: string): string
			return tokens[key] or key
		end)
		return restored
	end

	function MarkdownRenderer.ParseBlocks(markdown: string): { MarkdownBlock }
		if type(markdown) ~= "string" or markdown == "" then
			return {}
		end
		local normalized = string.gsub(markdown, "\r\n", "\n")
		local lines = string.split(normalized, "\n")
		local blocks = {} :: { MarkdownBlock }

		local inCode = false
		local codeLang = "luau"
		local codeLines = {} :: { string }
		local paraLines = {} :: { string }

		local function flushPara()
			if #paraLines > 0 then
				table.insert(blocks, {
					kind = "paragraph",
					text = table.concat(paraLines, "\n"),
				})
				table.clear(paraLines)
			end
		end

		for _, line in ipairs(lines) do
			local fenceLang = string.match(line, "^%s*```([%w_%-]*)%s*$")
			if fenceLang ~= nil then
				flushPara()
				if not inCode then
					inCode = true
					codeLang = if fenceLang ~= "" then fenceLang else "luau"
					codeLines = {}
				else
					table.insert(blocks, {
						kind = "codeblock",
						text = table.concat(codeLines, "\n"),
						language = codeLang,
					})
					inCode = false
				end
			elseif inCode then
				table.insert(codeLines, line)
			else
				local trimmed = string.gsub(line, "^%s*(.-)%s*$", "%1")
				if trimmed == "" then
					flushPara()
				else
					local hashes, headingText = string.match(trimmed, "^(#+)%s+(.+)$")
					local bulletText = string.match(trimmed, "^[%-%*]%s+(.+)$") or string.match(trimmed, "^%d+%.%s+(.+)$")
					local quoteText = string.match(trimmed, "^>%s*(.+)$")

					if hashes and headingText then
						flushPara()
						table.insert(blocks, {
							kind = "heading",
							text = headingText,
							level = math.min(#hashes, 3),
						})
					elseif bulletText then
						flushPara()
						table.insert(blocks, {
							kind = "bullet",
							text = bulletText,
						})
					elseif quoteText then
						flushPara()
						table.insert(blocks, {
							kind = "quote",
							text = quoteText,
						})
					else
						table.insert(paraLines, line)
					end
				end
			end
		end

		flushPara()
		if inCode and #codeLines > 0 then
			table.insert(blocks, {
				kind = "codeblock",
				text = table.concat(codeLines, "\n"),
				language = codeLang,
			})
		end

		return blocks
	end

	function MarkdownRenderer.new(theme: any, compat: any, highlighter: ((string) -> string)?)
		local self = setmetatable({}, MarkdownRenderer)
		self._theme = theme
		self._compat = compat
		self._highlighter = highlighter
		return self
	end

	function MarkdownRenderer:RenderInto(parent: any, markdown: string, callbacks: {
		onCopy: ((string) -> ())?,
		onInsertToEditor: ((string) -> ())?,
		textSize: number?,
	}?)
		local opts: { onCopy: ((string) -> ())?, onInsertToEditor: ((string) -> ())?, textSize: number? } = (callbacks or {}) :: any
		local baseSize: number = opts.textSize or 13
		local blocks = MarkdownRenderer.ParseBlocks(markdown)
		local EnumLib = self._compat:GetEnum()
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local theme: any = self._theme

		for idx, block in ipairs(blocks) do
			if block.kind == "heading" then
				local hSize = if block.level == 1 then (baseSize + 3) elseif block.level == 2 then (baseSize + 2) else (baseSize + 1)
				local lbl = theme:CreateLabel(parent, {
					name = "Heading_" .. idx,
					text = MarkdownRenderer.FormatInlineRichText(block.text),
					size = UDim2Lib.new(1, 0, 0, 0),
					textSize = hSize,
					font = EnumLib.Font.GothamMedium,
					colorKey = "text",
					wrapped = true,
					richText = true,
					layoutOrder = idx,
				})
				lbl.AutomaticSize = EnumLib.AutomaticSize.Y
			elseif block.kind == "bullet" then
				local lbl = theme:CreateLabel(parent, {
					name = "Bullet_" .. idx,
					text = "•  " .. MarkdownRenderer.FormatInlineRichText(block.text),
					size = UDim2Lib.new(1, 0, 0, 0),
					textSize = baseSize,
					colorKey = "text",
					wrapped = true,
					richText = true,
					layoutOrder = idx,
				})
				lbl.AutomaticSize = EnumLib.AutomaticSize.Y
			elseif block.kind == "quote" then
				local qFrame = theme:CreateFrame(parent, {
					name = "Quote_" .. idx,
					size = UDim2Lib.new(1, 0, 0, 0),
					colorKey = "elevated",
					corner = 8,
					stroke = true,
					layoutOrder = idx,
				})
				qFrame.AutomaticSize = EnumLib.AutomaticSize.Y
				theme:AddPadding(qFrame, 8, 8)
				local lbl = theme:CreateLabel(qFrame, {
					text = MarkdownRenderer.FormatInlineRichText(block.text),
					size = UDim2Lib.new(1, 0, 0, 0),
					textSize = baseSize,
					colorKey = "textMuted",
					wrapped = true,
					richText = true,
				})
				lbl.AutomaticSize = EnumLib.AutomaticSize.Y
			elseif block.kind == "codeblock" then
				local card = theme:CreateFrame(parent, {
					name = "CodeBlock_" .. idx,
					size = UDim2Lib.new(1, 0, 0, 0),
					colorKey = "deepest",
					corner = 12,
					stroke = true,
					layoutOrder = idx,
				})
				card.AutomaticSize = EnumLib.AutomaticSize.Y
				card.ClipsDescendants = true
				theme:AddListLayout(card, 0, false)

				local header = theme:CreateFrame(card, {
					name = "CodeHeader",
					size = UDim2Lib.new(1, 0, 0, 32),
					colorKey = "elevated",
					corner = 0,
					stroke = false,
					layoutOrder = 1,
				})
				theme:AddPadding(header, 8, 4)
				theme:CreateLabel(header, {
					text = string.lower(block.language or "luau"),
					size = UDim2Lib.new(0.4, 0, 1, 0),
					textSize = 12,
					font = EnumLib.Font.Code,
					colorKey = "textDim",
				})

				local actionBar = theme:CreateFrame(header, {
					size = UDim2Lib.new(0.6, 0, 1, 0),
					position = UDim2Lib.new(0.4, 0, 0, 0),
					colorKey = "elevated",
				})
				actionBar.BackgroundTransparency = 1
				local hl = theme:AddListLayout(actionBar, 4, true)
				hl.HorizontalAlignment = EnumLib.HorizontalAlignment.Right

				theme:CreateButton(actionBar, {
					text = "Copy",
					size = UDim2Lib.new(0, 52, 0, 24),
					textSize = 12,
					colorKey = "hover",
					corner = 6,
					layoutOrder = 1,
					onClick = function()
						if opts.onCopy then
							opts.onCopy(block.text)
						end
					end,
				})

				theme:CreateButton(actionBar, {
					text = "Insert",
					size = UDim2Lib.new(0, 56, 0, 24),
					textSize = 12,
					colorKey = "primaryFill",
					textColorKey = "primaryText",
					corner = 6,
					stroke = false,
					layoutOrder = 2,
					onClick = function()
						if opts.onInsertToEditor then
							opts.onInsertToEditor(block.text)
						end
					end,
				})

				local bodyWrap = theme:CreateFrame(card, {
					size = UDim2Lib.new(1, 0, 0, 0),
					colorKey = "deepest",
					layoutOrder = 2,
				})
				bodyWrap.AutomaticSize = EnumLib.AutomaticSize.Y
				bodyWrap.BackgroundTransparency = 1
				theme:AddPadding(bodyWrap, 12, 8)

				local renderedCode = if self._highlighter and (block.language == "lua" or block.language == "luau" or block.language == "")
					then self._highlighter(block.text)
					else escapeXml(block.text)

				local codeLbl = theme:CreateLabel(bodyWrap, {
					text = renderedCode,
					size = UDim2Lib.new(1, 0, 0, 0),
					textSize = 12,
					font = EnumLib.Font.Code,
					wrapped = true,
					richText = true,
				})
				codeLbl.AutomaticSize = EnumLib.AutomaticSize.Y
			else
				local lbl = theme:CreateLabel(parent, {
					name = "Para_" .. idx,
					text = MarkdownRenderer.FormatInlineRichText(block.text),
					size = UDim2Lib.new(1, 0, 0, 0),
					textSize = baseSize,
					colorKey = "text",
					wrapped = true,
					richText = true,
					layoutOrder = idx,
				})
				lbl.AutomaticSize = EnumLib.AutomaticSize.Y
			end
		end
	end

	return MarkdownRenderer
end

__GEMINI_MODULES["WindUIAdapter"] = function()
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
					TimeoutSeconds = 25,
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
end

__GEMINI_MODULES["UIController"] = function()
	-- UIController: Integrates official Footagesus/WindUI when available, with an offline
	-- WindUI-styled sidebar fallback shell so every feature works in all executor profiles.

	local UIController = {}
	UIController.__index = UIController

	local TABS = { "AI Chat", "Explorer", "Editor", "Settings" }

	local CLASS_SHORT_TAGS: { [string]: string } = {
		LocalScript = "LS",
		ModuleScript = "MS",
		Script = "SC",
		RemoteEvent = "RE",
		RemoteFunction = "RF",
		BindableEvent = "BE",
		BindableFunction = "BF",
		Folder = "FD",
		Model = "MD",
		ScreenGui = "UI",
		Workspace = "WS",
		Players = "PL",
		ReplicatedStorage = "RS",
		ReplicatedFirst = "RF1",
		StarterGui = "SG",
		StarterPlayer = "SP",
		Lighting = "LT",
		SoundService = "SS",
	}

	function UIController.new(deps: {
		compat: any,
		settings: any,
		history: any,
		gemini: any,
		analyzer: any,
		codeGen: any,
		explorer: any,
		editor: any,
		theme: any,
		markdown: any,
		windUIAdapter: any?,
		windui: any?,
	})
		local self: any = setmetatable({}, UIController)
		self._compat = deps.compat
		self._settings = deps.settings
		self._history = deps.history
		self._gemini = deps.gemini
		self._analyzer = deps.analyzer
		self._codeGen = deps.codeGen
		self._explorer = deps.explorer
		self._editor = deps.editor
		self._theme = deps.theme
		self._markdown = deps.markdown
		self._windUIAdapter = deps.windUIAdapter
		self._injectedWindUI = deps.windui

		self._conns = {} :: { any }
		self._unsubs = {} :: { () -> () }
		self._activeTab = "AI Chat"
		self._collapsed = false
		self._busy = false
		self._attachPlaceInChat = self._settings:Get("autoAttachContext") == true
		self._attachEditorInChat = false
		self._mobileExplorerPane = "Tree"
		self._findMatches = {} :: { any }
		self._findIndex = 0
		self._findCaseSensitive = false
		self._findVisible = false
		self._findQuery = ""
		self._usingWindUI = false
		self._windUI = nil
		self._windWindow = nil
		self._windTabs = {} :: { [string]: any }
		self._windTabIndices = {} :: { [string]: number }

		self:_buildGui()
		return self
	end

	function UIController:_trackConn(conn: any)
		if conn then
			table.insert(self._conns, conn)
		end
	end

	function UIController:_getViewportMetrics(): (number, number, boolean)
		local UIS = self._compat:GetService("UserInputService")
		local touchEnabled = false
		if UIS then
			pcall(function()
				touchEnabled = UIS.TouchEnabled == true
			end)
		end
		local vx, vy = 1280, 720
		local ws = self._compat:GetService("Workspace")
		if ws then
			local okCam, cam = pcall(function()
				return ws.CurrentCamera
			end)
			if okCam and cam and cam.ViewportSize then
				vx = cam.ViewportSize.X
				vy = cam.ViewportSize.Y
			end
		end
		return vx, vy, touchEnabled
	end

	function UIController:_getReadinessColorKey(): string
		if not self._compat.Capabilities.http.available then
			return "danger"
		end
		if self._settings:HasApiKey() then
			return "success"
		end
		return "warning"
	end

	function UIController:_clearChildren(parent: any)
		if not parent then
			return
		end
		for _, c in ipairs(parent:GetChildren()) do
			if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UICorner") and not c:IsA("UIStroke") then
				c:Destroy()
			end
		end
	end

	function UIController:_buildGui()
		local vx, vy, touchEnabled = self:_getViewportMetrics()
		self._profile = self._theme:GetLayoutProfile(vx, vy, touchEnabled, self._settings:Get("uiScale"))

		local windLib = nil
		local windOrigin = "fallback"
		if self._windUIAdapter then
			windLib, windOrigin = self._windUIAdapter.Load(self._compat, self._injectedWindUI)
		elseif self._injectedWindUI then
			windLib = self._injectedWindUI
			windOrigin = "injected"
		end

		if windLib then
			local okBuild, errBuild = pcall(function()
				self:_buildWithWindUI(windLib, windOrigin)
			end)
			if okBuild then
				self._usingWindUI = true
				self._windUI = windLib
				self._mountMethod = "WindUI (" .. windOrigin .. ")"
				self:_bindReactiveSubscriptions()
				self:_renderExplorerTree()
				self:_renderChatMessages()
				self:_syncEditorVisuals(self._editor:GetText())
				return
			end
			-- Clean partial WindUI window if creation failed partway
			if self._windWindow and type(self._windWindow.Destroy) == "function" then
				pcall(function()
					self._windWindow:Destroy()
				end)
			end
			self._windWindow = nil
			self._mountMethod = "WindUI fallback (" .. tostring(errBuild) .. ")"
		end

		self:_buildFallbackShell()
		self:_bindReactiveSubscriptions()
		self:SwitchTab(self._activeTab)
		self:_renderExplorerTree()
		self:_renderChatMessages()
		self:_syncEditorVisuals(self._editor:GetText())
	end

	function UIController:_bindReactiveSubscriptions()
		table.insert(self._unsubs, self._settings:OnChanged(function(cfg)
			if self._statusLabel then
				self._statusLabel.Text = tostring(cfg.model)
			end
			if self._statusDot then
				self._statusDot.BackgroundColor3 = self._theme:Color(self:_getReadinessColorKey())
			end
			if self._windModelTag and type(self._windModelTag.SetTitle) == "function" then
				pcall(function()
					self._windModelTag:SetTitle(tostring(cfg.model))
				end)
			end
			if self._windKeyStatus and type(self._windKeyStatus.SetDesc) == "function" then
				pcall(function()
					self._windKeyStatus:SetDesc("Current key: " .. self._settings:GetMaskedApiKey())
				end)
			end
			if self._windModelDropdown and type(self._windModelDropdown.Refresh) == "function" then
				pcall(function()
					self._windModelDropdown:Refresh(self._settings:GetAvailableModels())
				end)
			end
			if self._customModelBox then
				self._customModelBox.Text = tostring(cfg.model)
			end
			if self._keyStatusLabel then
				self._keyStatusLabel.Text = "Key: " .. self._settings:GetMaskedApiKey()
			end
			self:_renderModelList()
		end))
		table.insert(self._unsubs, self._explorer:OnTreeChanged(function()
			self:_renderExplorerTree()
		end))
		table.insert(self._unsubs, self._explorer:OnSelectionChanged(function(inst)
			self:_renderExplorerInspector(inst)
			self:_updateChatSelectedChip()
		end))
		table.insert(self._unsubs, self._history:OnChanged(function()
			self:_renderChatMessages()
		end))
		table.insert(self._unsubs, self._editor:OnTextChanged(function(text)
			self:_syncEditorVisuals(text)
		end))
	end

	-- ==================== MODE 1: OFFICIAL WINDUI ====================
	function UIController:_buildWithWindUI(WindUI: any, windOrigin: string)
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local UDimLib = self._compat:GetGlobal("UDim")
		local Vector2Lib = self._compat:GetGlobal("Vector2")
		local Color3Lib = self._compat:GetGlobal("Color3")
		local EnumLib = self._compat:GetEnum()
		local profile = self._profile

		local winW = if profile.isMobile then math.min(profile.windowWidth, 460) else 620
		local winH = if profile.isMobile then math.min(profile.windowHeight, 380) else 440

		local Window = WindUI:CreateWindow({
			Title = "Gemini Assistant",
			Icon = "sparkles",
			Author = "Luau Studio",
			Folder = "GeminiAssistant",
			Size = UDim2Lib.fromOffset(winW, winH),
			MinSize = Vector2Lib.new(340, 280),
			MaxSize = Vector2Lib.new(860, 580),
			Transparent = true,
			Theme = "Dark",
			Radius = 16,
			NewElements = true,
			SideBarWidth = if profile.isMobile then 132 else 164,
			HideSearchBar = true,
			ScrollBarEnabled = true,
			Topbar = {
				Height = 44,
				ButtonsType = "Mac",
			},
			OpenButton = {
				Title = "Gemini AI",
				Icon = "sparkles",
				CornerRadius = UDimLib.new(1, 0),
				StrokeThickness = 2,
				Enabled = true,
				Draggable = true,
				OnlyMobile = false,
			},
		})
		self._windWindow = Window

		if type(Window.Tag) == "function" then
			local okTag, tagObj = pcall(function()
				return Window:Tag({
					Title = tostring(self._settings:Get("model")),
					Icon = "cpu",
					Color = Color3Lib.fromHex("#18181b"),
					Border = true,
				})
			end)
			if okTag then
				self._windModelTag = tagObj
			end
		end

		-- Create 4 WindUI tabs matching WindUI's native sidebar & icons
		local chatTab = Window:Tab({ Title = "AI Chat", Icon = "message-square", IconShape = "Square", Border = true })
		local expTab = Window:Tab({ Title = "Explorer", Icon = "folder-tree", IconShape = "Square", Border = true })
		local edTab = Window:Tab({ Title = "Editor", Icon = "code-2", IconShape = "Square", Border = true })
		local setTab = Window:Tab({ Title = "Settings", Icon = "settings", IconShape = "Square", Border = true })

		self._windTabs = {
			["AI Chat"] = chatTab,
			["Explorer"] = expTab,
			["Editor"] = edTab,
			["Settings"] = setTab,
		}
		self._windTabIndices = {
			["AI Chat"] = chatTab.Index or 1,
			["Explorer"] = expTab.Index or 2,
			["Editor"] = edTab.Index or 3,
			["Settings"] = setTab.Index or 4,
		}

		self:_populateWindChatTab(chatTab, UDim2Lib, EnumLib)
		self:_populateWindExplorerTab(expTab, UDim2Lib, EnumLib)
		self:_populateWindEditorTab(edTab, UDim2Lib, EnumLib)
		self:_populateWindSettingsTab(setTab)

		pcall(function()
			Window:SelectTab(self._windTabIndices["AI Chat"])
		end)
		pcall(function()
			WindUI:Notify({
				Title = "Gemini Assistant",
				Content = string.format("Loaded %s (%s)", tostring(self._settings:Get("model")), windOrigin),
				Icon = "sparkles",
				Duration = 3,
			})
		end)
	end

	function UIController:_getWindTabContainer(tab: any): any?
		if tab and tab.UIElements and tab.UIElements.ContainerFrame then
			return tab.UIElements.ContainerFrame
		end
		return nil
	end

	function UIController:_populateWindChatTab(tab: any, UDim2Lib: any, EnumLib: any)
		local actionGroup = tab:Group()
		actionGroup:Button({
			Title = "Analyze Place",
			Icon = "scan-search",
			Callback = function()
				self:_runAsyncAction("Analyzing Place...", function()
					local _, stats = self._codeGen:AnalyzePlace()
					if stats then
						self:ShowToast(string.format("Analyzed %d nodes, %d scripts", stats.includedNodes, stats.scriptsIncluded))
					end
				end)
			end,
		})
		actionGroup:Button({
			Title = "Regenerate",
			Icon = "rotate-ccw",
			Callback = function()
				self:_runAsyncAction("Regenerating response...", function()
					self._codeGen:RegenerateLastChat(self._attachPlaceInChat)
				end)
			end,
		})
		actionGroup:Button({
			Title = "Clear",
			Icon = "trash-2",
			Callback = function()
				self._history:ClearHistory()
				self:ShowToast("Chat history cleared")
			end,
		})

		tab:Toggle({
			Title = "Attach Place Context",
			Desc = "Include Place hierarchy and client scripts in prompts",
			Value = self._attachPlaceInChat,
			Callback = function(v: boolean)
				self._attachPlaceInChat = v
			end,
		})

		tab:Toggle({
			Title = "Attach Editor Code",
			Desc = "Include current Editor script in next message",
			Value = self._attachEditorInChat,
			Callback = function(v: boolean)
				self._attachEditorInChat = v
			end,
		})

		self._windChatTarget = tab:Paragraph({
			Title = "Target Instance",
			Desc = "None selected in Explorer",
		})

		local pendingPrompt = ""
		local promptInput = tab:Input({
			Title = "Prompt",
			Type = "Textarea",
			Placeholder = "Ask Gemini about this Place or Luau...",
			Value = "",
			Callback = function(val: string)
				pendingPrompt = val
			end,
		})

		tab:Button({
			Title = "Send to Gemini",
			Icon = "send",
			Justify = "Center",
			Callback = function()
				local msg = pendingPrompt
				if string.gsub(msg, "%s+", "") == "" then
					self:ShowToast("Enter a message first")
					return
				end
				pendingPrompt = ""
				if promptInput and type(promptInput.Set) == "function" then
					pcall(function()
						promptInput:Set("")
					end)
				end
				local snippet = if self._attachEditorInChat then self._editor:GetText() else nil
				local selInst = self._explorer:GetSelected()
				self:_runAsyncAction("Waiting for Gemini...", function()
					self._codeGen:AskChat(msg, {
						attachPlaceContext = self._attachPlaceInChat,
						focusedInstance = selInst,
						codeSnippet = snippet,
					})
				end)
			end,
		})

		local container = self:_getWindTabContainer(tab)
		if container then
			local feed = self._theme:CreateFrame(container, {
				name = "WindChatFeed",
				size = UDim2Lib.new(1, 0, 0, 0),
				colorKey = "surface",
				corner = 14,
				stroke = true,
				layoutOrder = 999,
			})
			feed.AutomaticSize = EnumLib.AutomaticSize.Y
			self._theme:AddPadding(feed, 10, 10)
			self._theme:AddListLayout(feed, 8, false)
			self._chatFeed = feed
		end
	end

	function UIController:_populateWindExplorerTab(tab: any, UDim2Lib: any, EnumLib: any)
		tab:Input({
			Title = "Search Instances",
			Placeholder = "Name or ClassName...",
			Value = self._explorer:GetSearchQuery(),
			Callback = function(query: string)
				self._explorer:SetSearchQuery(query)
			end,
		})

		local expGroup = tab:Group()
		expGroup:Button({
			Title = "Refresh",
			Icon = "refresh-cw",
			Callback = function()
				self._explorer:Refresh()
				self:ShowToast("Explorer refreshed")
			end,
		})
		expGroup:Button({
			Title = "Inspect AI",
			Icon = "sparkles",
			Callback = function()
				local sel = self._explorer:GetSelected()
				if not sel then
					self:ShowToast("Select an instance first")
					return
				end
				self:SwitchTab("AI Chat")
				self:_runAsyncAction("Inspecting " .. sel.Name, function()
					local res = self._codeGen:InspectInstance(sel)
					self._history:AddMessage("user", "Inspect " .. self._explorer:GetPath(sel), { contextAttached = true })
					if res.ok and res.text then
						self._history:AddMessage("model", res.text, { model = res.model })
					else
						self._history:AddMessage("model", "Error: " .. tostring(res.error), { errorMessage = tostring(res.error) })
					end
				end)
			end,
		})
		expGroup:Button({
			Title = "View Source",
			Icon = "file-code",
			Callback = function()
				local sel = self._explorer:GetSelected()
				if not sel then
					self:ShowToast("Select an instance first")
					return
				end
				local src, method = self._explorer:ReadScriptSource(sel)
				if src then
					self._editor:SetScriptName(sel.Name .. ".luau")
					self._editor:SetText(src, true)
					self:SwitchTab("Editor")
					self:ShowToast("Loaded source (" .. method .. ")")
				else
					self:ShowToast(method)
				end
			end,
		})
		expGroup:Button({
			Title = "Copy Path",
			Icon = "copy",
			Callback = function()
				local sel = self._explorer:GetSelected()
				if sel then
					self:CopyTextWithFallback(self._explorer:GetPath(sel), "instance path")
				end
			end,
		})

		self._windExplorerSelected = tab:Paragraph({
			Title = "No Instance Selected",
			Desc = "Expand services below to inspect properties and attributes",
		})

		local container = self:_getWindTabContainer(tab)
		if container then
			local treeScroll = self._theme:CreateScrollingFrame(container, {
				name = "WindTreeScroll",
				size = UDim2Lib.new(1, 0, 0, 210),
				colorKey = "surface",
				transparency = 0,
			})
			treeScroll.LayoutOrder = 998
			self._theme:AddCorner(treeScroll, 14)
			self._theme:AddStroke(treeScroll)
			self._theme:AddPadding(treeScroll, 6, 6)
			self._theme:AddListLayout(treeScroll, 4, false)
			self._explorerTreeScroll = treeScroll

			local inspScroll = self._theme:CreateScrollingFrame(container, {
				name = "WindInspectorScroll",
				size = UDim2Lib.new(1, 0, 0, 190),
				colorKey = "surface",
				transparency = 0,
			})
			inspScroll.LayoutOrder = 999
			self._theme:AddCorner(inspScroll, 14)
			self._theme:AddStroke(inspScroll)
			self._theme:AddPadding(inspScroll, 8, 8)
			self._theme:AddListLayout(inspScroll, 4, false)
			self._explorerInspScroll = inspScroll
		end
	end

	function UIController:_populateWindEditorTab(tab: any, UDim2Lib: any, EnumLib: any)
		local nameInput = tab:Input({
			Title = "Script Name",
			Placeholder = "untitled.luau",
			Value = self._editor:GetScriptName(),
			Callback = function(v: string)
				self._editor:SetScriptName(v)
			end,
		})

		local fileGroup = tab:Group()
		fileGroup:Button({
			Title = "Save",
			Icon = "save",
			Callback = function()
				local ok, pathOrErr = self._editor:Save()
				self:ShowToast(if ok then ("Saved: " .. pathOrErr) else pathOrErr)
			end,
		})
		fileGroup:Button({
			Title = "Load",
			Icon = "folder-open",
			Callback = function()
				local saved = self._editor:ListSaved()
				if #saved == 0 then
					self:ShowToast("No saved scripts")
					return
				end
				local first = saved[1]
				local ok, err = self._editor:Load(first.name)
				if ok and nameInput and type(nameInput.Set) == "function" then
					pcall(function()
						nameInput:Set(first.name)
					end)
				end
				self:ShowToast(if ok then ("Loaded: " .. first.name) else tostring(err))
			end,
		})
		fileGroup:Button({
			Title = "Undo",
			Icon = "undo-2",
			Callback = function()
				self:ShowToast(if self._editor:Undo() then "Undone" else "Nothing to undo")
			end,
		})
		fileGroup:Button({
			Title = "Copy",
			Icon = "copy",
			Callback = function()
				self:CopyTextWithFallback(self._editor:GetText(), "script")
			end,
		})

		local container = self:_getWindTabContainer(tab)
		if container then
			local editorBox = self._theme:CreateScrollingFrame(container, {
				name = "WindEditorCanvas",
				size = UDim2Lib.new(1, 0, 0, 220),
				colorKey = "deepest",
				transparency = 0,
			})
			editorBox.LayoutOrder = 950
			self._theme:AddCorner(editorBox, 14)
			self._theme:AddStroke(editorBox)
			self._editorBox = editorBox

			local lineNumLbl = self._theme:CreateLabel(editorBox, {
				name = "LineNumbers",
				text = "1",
				size = UDim2Lib.new(0, 36, 1, 0),
				textSize = self._profile.codeFontSize,
				font = EnumLib.Font.Code,
				colorKey = "textDim",
				alignX = EnumLib.TextXAlignment.Right,
				alignY = EnumLib.TextYAlignment.Top,
			})
			self._theme:AddPadding(lineNumLbl, 4, 8)
			lineNumLbl.AutomaticSize = EnumLib.AutomaticSize.Y
			self._editorLineNumbers = lineNumLbl

			local highlightLbl = self._theme:CreateLabel(editorBox, {
				name = "HighlightOverlay",
				text = "",
				size = UDim2Lib.new(1, -44, 1, 0),
				position = UDim2Lib.new(0, 40, 0, 0),
				textSize = self._profile.codeFontSize,
				font = EnumLib.Font.Code,
				wrapped = false,
				richText = true,
				alignY = EnumLib.TextYAlignment.Top,
			})
			self._theme:AddPadding(highlightLbl, 8, 8)
			highlightLbl.AutomaticSize = EnumLib.AutomaticSize.Y
			self._editorHighlight = highlightLbl

			local codeInput = self._theme:CreateTextBox(editorBox, {
				name = "CodeInput",
				text = self._editor:GetText(),
				size = UDim2Lib.new(1, -44, 1, 0),
				position = UDim2Lib.new(0, 40, 0, 0),
				textSize = self._profile.codeFontSize,
				font = EnumLib.Font.Code,
				multiLine = true,
				wrapped = false,
			})
			for _, child in ipairs(codeInput:GetChildren()) do
				if child:IsA("UIPadding") or child:IsA("UIStroke") or child:IsA("UICorner") then
					child:Destroy()
				end
			end
			self._theme:AddPadding(codeInput, 8, 8)
			codeInput.BackgroundTransparency = 1
			codeInput.TextTransparency = 0.96
			codeInput.AutomaticSize = EnumLib.AutomaticSize.Y
			self._editorInput = codeInput

			self:_trackConn(codeInput:GetPropertyChangedSignal("Text"):Connect(function()
				self._editor:SetText(codeInput.Text, true)
			end))
			self:_trackConn(codeInput:GetPropertyChangedSignal("CursorPosition"):Connect(function()
				local focused = false
				pcall(function()
					focused = codeInput:IsFocused()
				end)
				self._editor:UpdateSelection(codeInput.CursorPosition, codeInput.SelectionStart, focused)
			end))
			self:_trackConn(codeInput:GetPropertyChangedSignal("SelectionStart"):Connect(function()
				local focused = false
				pcall(function()
					focused = codeInput:IsFocused()
				end)
				self._editor:UpdateSelection(codeInput.CursorPosition, codeInput.SelectionStart, focused)
			end))
		end

		local aiGroup = tab:Group()
		aiGroup:Button({
			Title = "Ask AI (Selection)",
			Icon = "sparkles",
			Callback = function()
				local sel = self._editor:GetSelectedOrContextFragment()
				self:_runAsyncAction("Analyzing fragment...", function()
					local res = self._codeGen:ExplainCode(sel.fragment, self._editor:GetText())
					self:_showAiEditorResult(if sel.isSelection then "Ask AI · Selection" else "Ask AI · Context", res)
				end)
			end,
		})
		aiGroup:Button({
			Title = "Fix",
			Icon = "wrench",
			Callback = function()
				self:_runAsyncAction("Fixing script...", function()
					local res = self._codeGen:FixScript(self._editor:GetText())
					self:_showAiEditorResult("Fix suggestion", res)
				end)
			end,
		})
		aiGroup:Button({
			Title = "Optimize",
			Icon = "zap",
			Callback = function()
				self:_runAsyncAction("Optimizing script...", function()
					local res = self._codeGen:OptimizeScript(self._editor:GetText())
					self:_showAiEditorResult("Optimization", res)
				end)
			end,
		})
		aiGroup:Button({
			Title = "Run",
			Icon = "play",
			Callback = function()
				self:_handleManualRun()
			end,
		})

		local findText = ""
		local replaceText = ""
		tab:Input({
			Title = "Find",
			Placeholder = "Text to find...",
			Callback = function(v: string)
				findText = v
			end,
		})
		tab:Input({
			Title = "Replace",
			Placeholder = "Replacement text...",
			Callback = function(v: string)
				replaceText = v
			end,
		})
		local findGroup = tab:Group()
		findGroup:Button({
			Title = "Replace One",
			Callback = function()
				local matches = self._editor:FindMatches(findText, false)
				if #matches > 0 then
					self._editor:ReplaceMatch(matches[1], replaceText)
					self:ShowToast(string.format("Replaced 1 of %d matches", #matches))
				else
					self:ShowToast("No matches found")
				end
			end,
		})
		findGroup:Button({
			Title = "Replace All",
			Callback = function()
				local count = self._editor:ReplaceAll(findText, replaceText, false)
				self:ShowToast(string.format("Replaced %d occurrences", count))
			end,
		})

		local genDesc = ""
		tab:Input({
			Title = "Generate Script",
			Placeholder = "Describe the Luau script to create...",
			Callback = function(v: string)
				genDesc = v
			end,
		})
		tab:Button({
			Title = "Generate with Gemini",
			Icon = "wand-2",
			Justify = "Center",
			Callback = function()
				if string.gsub(genDesc, "%s+", "") == "" then
					self:ShowToast("Enter a script description")
					return
				end
				local desc = genDesc
				self:_runAsyncAction("Generating script...", function()
					local res = self._codeGen:GenerateScript(desc, self._attachPlaceInChat)
					self:_showAiEditorResult("Generated script", res)
				end)
			end,
		})

		self._windEditorOutput = tab:Paragraph({
			Title = "Console Output",
			Desc = "Ready (scripts never execute automatically)",
		})
	end

	function UIController:_populateWindSettingsTab(tab: any)
		tab:Section({ Title = "Gemini API" })

		local pendingKey = ""
		local keyInput = tab:Input({
			Title = "API Key",
			Placeholder = "Paste Gemini API key...",
			Value = "",
			Callback = function(val: string)
				pendingKey = val
			end,
		})

		self._windKeyStatus = tab:Paragraph({
			Title = "Stored Key",
			Desc = "Current key: " .. self._settings:GetMaskedApiKey(),
		})

		local keyGroup = tab:Group()
		keyGroup:Button({
			Title = "Save Key",
			Icon = "key",
			Callback = function()
				if pendingKey ~= "" then
					self._settings:Set("apiKey", pendingKey)
					pendingKey = ""
					if keyInput and type(keyInput.Set) == "function" then
						pcall(function()
							keyInput:Set("")
						end)
					end
					self:ShowToast("API key saved")
				end
			end,
		})
		keyGroup:Button({
			Title = "Clear Key",
			Icon = "trash-2",
			Callback = function()
				self._settings:Set("apiKey", "")
				self:ShowToast("API key cleared")
			end,
		})

		tab:Section({ Title = "Models" })

		self._windModelDropdown = tab:Dropdown({
			Title = "Gemini Model",
			Values = self._settings:GetAvailableModels(),
			Value = self._settings:Get("model"),
			Callback = function(selected: any)
				local val = if type(selected) == "table" then selected.Title else tostring(selected)
				if val and val ~= "" then
					self._settings:Set("model", val)
					self:ShowToast("Model: " .. val)
				end
			end,
		})

		tab:Input({
			Title = "Custom Model ID",
			Placeholder = "gemini-3.8-flash",
			Value = self._settings:Get("model"),
			Callback = function(val: string)
				if string.gsub(val, "%s+", "") ~= "" then
					self._settings:Set("model", val)
					self:ShowToast("Model: " .. self._settings:Get("model"))
				end
			end,
		})

		tab:Button({
			Title = "Fetch Available Models",
			Icon = "refresh-cw",
			Callback = function()
				self:_runAsyncAction("Fetching models...", function()
					local ok, list, err = self._gemini:ListModels()
					if ok then
						self:ShowToast(string.format("Loaded %d models", #list))
					else
						self:ShowToast(tostring(err))
					end
				end)
			end,
		})

		tab:Section({ Title = "Generation & Context" })

		tab:Slider({
			Title = "Temperature",
			Step = 0.1,
			Value = { Min = 0.0, Max = 2.0, Default = self._settings:Get("temperature") },
			Callback = function(val: number)
				self._settings:Set("temperature", val)
			end,
		})
		tab:Slider({
			Title = "Context Budget (chars)",
			Step = 500,
			Value = { Min = 2000, Max = 40000, Default = self._settings:Get("maxContextChars") },
			Callback = function(val: number)
				self._settings:Set("maxContextChars", val)
			end,
		})
		tab:Slider({
			Title = "Max Tree Depth",
			Step = 1,
			Value = { Min = 2, Max = 10, Default = self._settings:Get("maxTreeDepth") },
			Callback = function(val: number)
				self._settings:Set("maxTreeDepth", val)
			end,
		})
		tab:Dropdown({
			Title = "Thinking Mode",
			Values = { "fast", "balanced", "deep" },
			Value = self._settings:Get("thinkingMode") or "fast",
			Callback = function(selected: any)
				local val = if type(selected) == "table" then selected.Title else tostring(selected)
				if val == "fast" or val == "balanced" or val == "deep" then
					self._settings:Set("thinkingMode", val)
					self:ShowToast("Thinking: " .. val)
				end
			end,
		})
		tab:Slider({
			Title = "HTTP Timeout (sec)",
			Step = 5,
			Value = { Min = 15, Max = 180, Default = self._settings:Get("requestTimeoutSec") },
			Callback = function(val: number)
				self._settings:Set("requestTimeoutSec", val)
			end,
		})
		tab:Input({
			Title = "Max Output Tokens",
			Value = tostring(self._settings:Get("maxOutputTokens")),
			Callback = function(val: string)
				local n = tonumber(val)
				if n then
					self._settings:Set("maxOutputTokens", n)
				end
			end,
		})

		tab:Toggle({
			Title = "Include Client Script Sources",
			Value = self._settings:Get("includeScriptSources") == true,
			Callback = function(v: boolean)
				self._settings:Set("includeScriptSources", v)
			end,
		})
		tab:Toggle({
			Title = "Auto-switch on 503 Overload",
			Value = self._settings:Get("autoFallbackOnOverload") ~= false,
			Callback = function(v: boolean)
				self._settings:Set("autoFallbackOnOverload", v)
			end,
		})
		tab:Toggle({
			Title = "Polling HTTP Timeout Guard",
			Desc = "Enable only if executor request() hangs indefinitely",
			Value = self._settings:Get("useHttpTimeoutGuard") == true,
			Callback = function(v: boolean)
				self._settings:Set("useHttpTimeoutGuard", v)
			end,
		})
		tab:Toggle({
			Title = "Confirm Before Running Code",
			Value = self._settings:Get("confirmBeforeRun") == true,
			Callback = function(v: boolean)
				self._settings:Set("confirmBeforeRun", v)
			end,
		})

		tab:Section({ Title = "Environment Diagnostics" })
		tab:Paragraph({
			Title = "Executor Capabilities",
			Desc = self._compat:GetCapabilitiesSummary(),
		})
	end

	-- ==================== MODE 2: WINDUI-STYLED FALLBACK SHELL ====================
	function UIController:_buildFallbackShell()
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()

		local screenGui = self._compat:NewInstance("ScreenGui", nil)
		screenGui.Name = "GeminiAssistantRoot"
		screenGui.ResetOnSpawn = false
		pcall(function()
			screenGui.ZIndexBehavior = EnumLib.ZIndexBehavior.Sibling
			screenGui.DisplayOrder = 100
		end)
		self._screenGui = screenGui

		local _, mountMethod = self._compat:ProtectAndMountGui(screenGui)
		self._mountMethod = mountMethod

		local profile = self._profile
		local mainWindow = self._theme:CreateFrame(screenGui, {
			name = "MainWindow",
			size = UDim2Lib.new(0, profile.windowWidth, 0, profile.windowHeight),
			position = UDim2Lib.new(0.5, -math.floor(profile.windowWidth / 2), 0.5, -math.floor(profile.windowHeight / 2)),
			colorKey = "bg",
			corner = 16,
			stroke = true,
		})
		mainWindow.ClipsDescendants = true
		self._window = mainWindow

		-- WindUI-style Topbar (40px, Mac dots/controls + Title + Model Pill)
		local header = self._theme:CreateFrame(mainWindow, {
			name = "Header",
			size = UDim2Lib.new(1, 0, 0, profile.headerHeight),
			colorKey = "surface",
		})
		self._theme:CreateHairline(header)
		self:_enableDragging(header, mainWindow)

		local headerInner = self._theme:CreateFrame(header, { size = UDim2Lib.new(1, 0, 1, 0) })
		headerInner.BackgroundTransparency = 1
		self._theme:AddPadding(headerInner, 12, 0)

		self._theme:CreateLabel(headerInner, {
			name = "Title",
			text = "Gemini Assistant",
			size = UDim2Lib.new(0, 124, 1, 0),
			textSize = 14,
			font = EnumLib.Font.GothamMedium,
		})

		local statusWrap = self._theme:CreateFrame(headerInner, {
			size = UDim2Lib.new(1, -192, 1, 0),
			position = UDim2Lib.new(0, 128, 0, 0),
		})
		statusWrap.BackgroundTransparency = 1

		self._statusDot = self._theme:CreateFrame(statusWrap, {
			size = UDim2Lib.new(0, 8, 0, 8),
			position = UDim2Lib.new(0, 0, 0.5, -4),
			colorKey = self:_getReadinessColorKey(),
			corner = 4,
		})

		self._statusLabel = self._theme:CreateLabel(statusWrap, {
			text = tostring(self._settings:Get("model")),
			size = UDim2Lib.new(1, -14, 1, 0),
			position = UDim2Lib.new(0, 14, 0, 0),
			textSize = 11,
			font = EnumLib.Font.Code,
			colorKey = "textMuted",
		})

		local headerControls = self._theme:CreateFrame(headerInner, {
			size = UDim2Lib.new(0, 56, 1, 0),
			position = UDim2Lib.new(1, -56, 0, 0),
		})
		headerControls.BackgroundTransparency = 1
		local hcLayout = self._theme:AddListLayout(headerControls, 4, true)
		hcLayout.HorizontalAlignment = EnumLib.HorizontalAlignment.Right

		self._collapseBtn = self._theme:CreateButton(headerControls, {
			text = "-",
			size = UDim2Lib.new(0, 24, 0, 24),
			colorKey = "elevated",
			corner = 12,
			layoutOrder = 1,
			onClick = function()
				self:ToggleCollapsed()
			end,
		})
		self._theme:CreateButton(headerControls, {
			text = "x",
			size = UDim2Lib.new(0, 24, 0, 24),
			colorKey = "elevated",
			textColorKey = "danger",
			corner = 12,
			layoutOrder = 2,
			onClick = function()
				self:Destroy()
			end,
		})

		-- WindUI Left Sidebar + Right Content Split
		local bodyTop = profile.headerHeight
		local sidebarW = profile.sidebarWidth
		local sidebar = self._theme:CreateFrame(mainWindow, {
			name = "SideBar",
			size = UDim2Lib.new(0, sidebarW, 1, -bodyTop),
			position = UDim2Lib.new(0, 0, 0, bodyTop),
			colorKey = "surface",
		})
		self._theme:AddPadding(sidebar, 8, 8)
		self._theme:AddListLayout(sidebar, 4, false)
		self._tabBar = sidebar

		self._tabButtons = {} :: { [string]: any }
		self._tabIndicators = {} :: { [string]: any }
		for idx, tabName in ipairs(TABS) do
			local btn = self._theme:CreateButton(sidebar, {
				name = "Tab_" .. tabName,
				text = tabName,
				size = UDim2Lib.new(1, 0, 0, profile.buttonHeight),
				textSize = 12,
				colorKey = if tabName == self._activeTab then "elevated" else "surface",
				textColorKey = if tabName == self._activeTab then "text" else "textMuted",
				corner = 10,
				stroke = false,
				layoutOrder = idx,
				onClick = function()
					self:SwitchTab(tabName)
				end,
			})
			if tabName ~= self._activeTab then
				btn.BackgroundTransparency = 1
			end
			btn.TextXAlignment = EnumLib.TextXAlignment.Left
			self._theme:AddPadding(btn, 10, 0)
			self._tabButtons[tabName] = btn
		end

		local body = self._theme:CreateFrame(mainWindow, {
			name = "Body",
			size = UDim2Lib.new(1, -sidebarW, 1, -bodyTop),
			position = UDim2Lib.new(0, sidebarW, 0, bodyTop),
			colorKey = "bg",
		})
		self._body = body
		self._pages = {} :: { [string]: any }

		self._pages["AI Chat"] = self:_buildFallbackChatTab(body)
		self._pages["Explorer"] = self:_buildFallbackExplorerTab(body)
		self._pages["Editor"] = self:_buildFallbackEditorTab(body)
		self._pages["Settings"] = self:_buildFallbackSettingsTab(body)

		self._toastLabel = self._theme:CreateLabel(mainWindow, {
			name = "Toast",
			text = "",
			size = UDim2Lib.new(0.6, 0, 0, 32),
			position = UDim2Lib.new(0.2, 0, 1, -40),
			textSize = 12,
			colorKey = "text",
			alignX = EnumLib.TextXAlignment.Center,
		})
		self._toastLabel.BackgroundColor3 = self._theme:Color("elevated")
		self._toastLabel.BackgroundTransparency = 1
		self._toastLabel.Visible = false
		self._toastLabel.ZIndex = 40
		self._theme:AddCorner(self._toastLabel, 12)
		self._theme:AddStroke(self._toastLabel, "border", 1)
	end

	function UIController:_enableDragging(dragHandle: any, targetFrame: any)
		local UIS = self._compat:GetService("UserInputService")
		local EnumLib = self._compat:GetEnum()
		if not UIS then
			return
		end
		local dragging = false
		local dragStart: any = nil
		local startPos: any = nil

		self:_trackConn(dragHandle.InputBegan:Connect(function(input: any)
			if input.UserInputType == EnumLib.UserInputType.MouseButton1
				or input.UserInputType == EnumLib.UserInputType.Touch
			then
				dragging = true
				dragStart = input.Position
				startPos = targetFrame.Position
			end
		end))

		self:_trackConn(UIS.InputChanged:Connect(function(input: any)
			if not dragging or not dragStart or not startPos then
				return
			end
			if input.UserInputType == EnumLib.UserInputType.MouseMovement
				or input.UserInputType == EnumLib.UserInputType.Touch
			then
				local delta = input.Position - dragStart
				local UDim2Lib = self._compat:GetGlobal("UDim2")
				local vx, vy = self:_getViewportMetrics()
				local newX = math.clamp(startPos.X.Offset + delta.X, -math.floor(vx * 0.45), math.floor(vx * 0.45))
				local newY = math.clamp(startPos.Y.Offset + delta.Y, -math.floor(vy * 0.45), math.floor(vy * 0.45))
				targetFrame.Position = UDim2Lib.new(startPos.X.Scale, newX, startPos.Y.Scale, newY)
			end
		end))

		self:_trackConn(UIS.InputEnded:Connect(function(input: any)
			if input.UserInputType == EnumLib.UserInputType.MouseButton1
				or input.UserInputType == EnumLib.UserInputType.Touch
			then
				dragging = false
			end
		end))
	end

	function UIController:SwitchTab(tabName: string)
		self._activeTab = tabName
		if self._usingWindUI and self._windWindow then
			local idx = self._windTabIndices[tabName]
			if idx then
				pcall(function()
					self._windWindow:SelectTab(idx)
				end)
			end
			return
		end
		if not self._pages or not self._pages[tabName] then
			return
		end
		for name, page in pairs(self._pages) do
			page.Visible = (name == tabName)
		end
		for name, btn in pairs(self._tabButtons) do
			local isActive = (name == tabName)
			btn.BackgroundTransparency = if isActive then 0 else 1
			self._theme:Tween(btn, 0.14, {
				BackgroundColor3 = self._theme:Color(if isActive then "elevated" else "surface"),
				TextColor3 = self._theme:Color(if isActive then "text" else "textMuted"),
			})
		end
	end

	function UIController:ToggleCollapsed()
		if self._usingWindUI and self._windWindow then
			self._collapsed = not self._collapsed
			pcall(function()
				self._windWindow:Toggle()
			end)
			return
		end
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		self._collapsed = not self._collapsed
		self._collapseBtn.Text = if self._collapsed then "+" else "-"
		self._tabBar.Visible = not self._collapsed
		self._body.Visible = not self._collapsed
		local targetH = if self._collapsed then self._profile.headerHeight else self._profile.windowHeight
		self._theme:Tween(self._window, 0.16, {
			Size = UDim2Lib.new(0, self._profile.windowWidth, 0, targetH),
		})
	end

	function UIController:ShowToast(message: string)
		if self._usingWindUI and self._windUI and type(self._windUI.Notify) == "function" then
			pcall(function()
				self._windUI:Notify({
					Title = "Gemini Assistant",
					Content = message,
					Icon = "info",
					Duration = 3,
				})
			end)
			return
		end
		if not self._toastLabel then
			return
		end
		self._toastLabel.Text = message
		self._toastLabel.Visible = true
		self._toastLabel.BackgroundTransparency = 0.04
		self._compat:Spawn(function()
			self._compat:Wait(2.6)
			if self._toastLabel and self._toastLabel.Text == message then
				self._toastLabel.Visible = false
			end
		end)
	end

	function UIController:CopyTextWithFallback(text: string, label: string?)
		local ok = self._compat:SetClipboard(text)
		if ok then
			self:ShowToast("Copied " .. (label or "to clipboard"))
			return
		end
		if self._usingWindUI and self._windWindow and type(self._windWindow.Dialog) == "function" then
			self._windWindow:Dialog({
				Title = label or "Copy text",
				Content = string.sub(text, 1, 1500),
				Buttons = { { Title = "Close", Variant = "Secondary", Callback = function() end } },
			})
			return
		end
		self:_showModalText(label or "Copy text", text)
	end

	function UIController:_handleManualRun()
		local execFn = function()
			local res = self._editor:ExecuteManual(true)
			local lines = table.clone(res.output)
			if res.error then
				table.insert(lines, "Error: " .. res.error)
			elseif #lines == 0 then
				table.insert(lines, "Executed cleanly with no output")
			end
			local outStr = table.concat(lines, "\n")
			if self._editorOutput then
				self._editorOutput.Text = outStr
			end
			if self._windEditorOutput and type(self._windEditorOutput.SetDesc) == "function" then
				pcall(function()
					self._windEditorOutput:SetDesc(outStr)
				end)
			end
			self:ShowToast(if res.ok then "Executed" else "Execution error")
		end

		if self._settings:Get("confirmBeforeRun") then
			local okSyn, synErr = self._editor:CheckSyntax()
			local warnMsg = if okSyn
				then "Syntax check passed. Run current script in client context?"
				else ("Syntax warning: " .. tostring(synErr) .. "\nRun anyway?")
			self:_confirmDialog("Confirm execution", warnMsg, execFn)
		else
			execFn()
		end
	end

	function UIController:_showModalText(title: string, content: string)
		if not self._window then
			return
		end
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		local modal = self._theme:CreateFrame(self._window, {
			name = "TextModal",
			size = UDim2Lib.new(0.86, 0, 0.72, 0),
			position = UDim2Lib.new(0.07, 0, 0.14, 0),
			colorKey = "surface",
			corner = 14,
			stroke = true,
		})
		modal.ZIndex = 50
		self._theme:AddPadding(modal, 12, 12)
		self._theme:CreateLabel(modal, {
			text = title,
			size = UDim2Lib.new(0.75, 0, 0, 28),
			font = EnumLib.Font.GothamMedium,
			textSize = 14,
		})
		self._theme:CreateButton(modal, {
			text = "Close",
			size = UDim2Lib.new(0, 64, 0, 28),
			position = UDim2Lib.new(1, -64, 0, 0),
			colorKey = "elevated",
			onClick = function()
				modal:Destroy()
			end,
		})
		local box = self._theme:CreateTextBox(modal, {
			text = content,
			size = UDim2Lib.new(1, 0, 1, -36),
			position = UDim2Lib.new(0, 0, 0, 36),
			font = EnumLib.Font.Code,
			multiLine = true,
			wrapped = false,
		})
		pcall(function()
			box.TextEditable = false
		end)
	end

	function UIController:_confirmDialog(title: string, bodyText: string, onConfirm: () -> ())
		if self._usingWindUI and self._windWindow and type(self._windWindow.Dialog) == "function" then
			self._windWindow:Dialog({
				Title = title,
				Content = bodyText,
				Icon = "triangle-alert",
				Buttons = {
					{ Title = "Run Script", Variant = "Primary", Callback = onConfirm },
					{ Title = "Cancel", Variant = "Secondary", Callback = function() end },
				},
			})
			return
		end
		if not self._window then
			return
		end
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		local modal = self._theme:CreateFrame(self._window, {
			name = "ConfirmModal",
			size = UDim2Lib.new(0.76, 0, 0, 168),
			position = UDim2Lib.new(0.12, 0, 0.34, 0),
			colorKey = "surface",
			corner = 14,
			stroke = true,
		})
		modal.ZIndex = 60
		self._theme:AddPadding(modal, 16, 16)
		self._theme:CreateLabel(modal, {
			text = title,
			size = UDim2Lib.new(1, 0, 0, 24),
			font = EnumLib.Font.GothamMedium,
			textSize = 14,
		})
		self._theme:CreateLabel(modal, {
			text = bodyText,
			size = UDim2Lib.new(1, 0, 0, 72),
			position = UDim2Lib.new(0, 0, 0, 28),
			colorKey = "textMuted",
			wrapped = true,
		})
		self._theme:CreateButton(modal, {
			text = "Cancel",
			size = UDim2Lib.new(0, 88, 0, 32),
			position = UDim2Lib.new(1, -188, 1, -32),
			colorKey = "elevated",
			onClick = function()
				modal:Destroy()
			end,
		})
		self._theme:CreateButton(modal, {
			text = "Run script",
			size = UDim2Lib.new(0, 92, 0, 32),
			position = UDim2Lib.new(1, -92, 1, -32),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			onClick = function()
				modal:Destroy()
				onConfirm()
			end,
		})
	end

	-- ==================== FALLBACK TABS (WindUI-styled) ====================
	function UIController:_buildFallbackExplorerTab(parent: any): any
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local p = self._profile.padding
		local bh = self._profile.buttonHeight
		local container = self._theme:CreateFrame(parent, { name = "ExplorerPage", colorKey = "bg" })
		self._theme:AddPadding(container, p, p)

		local toolbar = self._theme:CreateFrame(container, { size = UDim2Lib.new(1, 0, 0, bh), colorKey = "bg" })
		self._theme:AddListLayout(toolbar, 6, true)

		local searchBox = self._theme:CreateTextBox(toolbar, {
			placeholder = "Search",
			size = UDim2Lib.new(1, if self._profile.isMobile then -118 else -70, 1, 0),
			layoutOrder = 1,
		})
		self:_trackConn(searchBox:GetPropertyChangedSignal("Text"):Connect(function()
			self._explorer:SetSearchQuery(searchBox.Text)
		end))

		self._theme:CreateButton(toolbar, {
			text = "Refresh",
			size = UDim2Lib.new(0, 62, 1, 0),
			layoutOrder = 2,
			onClick = function()
				self._explorer:Refresh()
				self:ShowToast("Explorer refreshed")
			end,
		})

		if self._profile.isMobile then
			local toggleBtn: any
			toggleBtn = self._theme:CreateButton(toolbar, {
				text = "Props",
				size = UDim2Lib.new(0, 48, 1, 0),
				colorKey = "primaryFill",
				textColorKey = "primaryText",
				stroke = false,
				layoutOrder = 3,
				onClick = function()
					self._mobileExplorerPane = if self._mobileExplorerPane == "Tree" then "Inspector" else "Tree"
					toggleBtn.Text = if self._mobileExplorerPane == "Tree" then "Props" else "Tree"
					self._explorerTreeScroll.Visible = (self._mobileExplorerPane == "Tree")
					self._explorerInspPanel.Visible = (self._mobileExplorerPane == "Inspector")
				end,
			})
		end

		local bodyTop = bh + 8
		local bodySplit = self._theme:CreateFrame(container, {
			size = UDim2Lib.new(1, 0, 1, -bodyTop),
			position = UDim2Lib.new(0, 0, 0, bodyTop),
			colorKey = "bg",
		})

		local treeScroll = self._theme:CreateScrollingFrame(bodySplit, {
			name = "TreeScroll",
			size = if self._profile.isMobile then UDim2Lib.new(1, 0, 1, 0) else UDim2Lib.new(0.48, -4, 1, 0),
			colorKey = "surface",
			transparency = 0,
		})
		self._theme:AddCorner(treeScroll, 12)
		self._theme:AddStroke(treeScroll)
		self._theme:AddPadding(treeScroll, 4, 4)
		self._theme:AddListLayout(treeScroll, 4, false)
		self._explorerTreeScroll = treeScroll

		local inspPanel = self._theme:CreateFrame(bodySplit, {
			name = "InspectorPanel",
			size = if self._profile.isMobile then UDim2Lib.new(1, 0, 1, 0) else UDim2Lib.new(0.52, -4, 1, 0),
			position = if self._profile.isMobile then UDim2Lib.new(0, 0, 0, 0) else UDim2Lib.new(0.48, 4, 0, 0),
			colorKey = "surface",
			corner = 12,
			stroke = true,
		})
		if self._profile.isMobile then
			inspPanel.Visible = false
		end
		self._explorerInspPanel = inspPanel
		self._theme:AddPadding(inspPanel, 8, 8)

		self._inspHeader = self._theme:CreateLabel(inspPanel, {
			text = "Select an instance",
			size = UDim2Lib.new(1, 0, 0, 20),
			font = self._compat:GetEnum().Font.Code,
			textSize = 12,
			colorKey = "textMuted",
		})

		local inspActions = self._theme:CreateFrame(inspPanel, {
			size = UDim2Lib.new(1, 0, 0, bh),
			position = UDim2Lib.new(0, 0, 0, 24),
			colorKey = "surface",
		})
		self._theme:AddListLayout(inspActions, 4, true)
		self._theme:CreateButton(inspActions, {
			text = "Inspect",
			size = UDim2Lib.new(0, 60, 1, 0),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			layoutOrder = 1,
			onClick = function()
				local sel = self._explorer:GetSelected()
				if not sel then
					self:ShowToast("Select an instance first")
					return
				end
				self:SwitchTab("AI Chat")
				self:_runAsyncAction("Inspecting " .. sel.Name, function()
					local res = self._codeGen:InspectInstance(sel)
					self._history:AddMessage("user", "Inspect " .. self._explorer:GetPath(sel), { contextAttached = true })
					if res.ok and res.text then
						self._history:AddMessage("model", res.text, { model = res.model })
					else
						self._history:AddMessage("model", "Error: " .. tostring(res.error), { errorMessage = tostring(res.error) })
					end
				end)
			end,
		})
		self._theme:CreateButton(inspActions, {
			text = "Source",
			size = UDim2Lib.new(0, 56, 1, 0),
			layoutOrder = 2,
			onClick = function()
				local sel = self._explorer:GetSelected()
				if not sel then
					return
				end
				local src, method = self._explorer:ReadScriptSource(sel)
				if src then
					self._editor:SetScriptName(sel.Name .. ".luau")
					self._editor:SetText(src, true)
					self:SwitchTab("Editor")
					self:ShowToast("Loaded source (" .. method .. ")")
				else
					self:ShowToast(method)
				end
			end,
		})
		self._theme:CreateButton(inspActions, {
			text = "Path",
			size = UDim2Lib.new(0, 48, 1, 0),
			layoutOrder = 3,
			onClick = function()
				local sel = self._explorer:GetSelected()
				if sel then
					self:CopyTextWithFallback(self._explorer:GetPath(sel), "instance path")
				end
			end,
		})

		local inspTop = 24 + bh + 6
		local inspScroll = self._theme:CreateScrollingFrame(inspPanel, {
			name = "InspectorScroll",
			size = UDim2Lib.new(1, 0, 1, -inspTop),
			position = UDim2Lib.new(0, 0, 0, inspTop),
		})
		self._theme:AddListLayout(inspScroll, 4, false)
		self._explorerInspScroll = inspScroll

		return container
	end

	function UIController:_buildFallbackChatTab(parent: any): any
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		local p = self._profile.padding
		local bh = self._profile.buttonHeight
		local container = self._theme:CreateFrame(parent, { name = "ChatPage", colorKey = "bg" })
		self._theme:AddPadding(container, p, p)

		local topBar = self._theme:CreateFrame(container, { size = UDim2Lib.new(1, 0, 0, bh), colorKey = "bg" })
		self._theme:AddListLayout(topBar, 4, true)

		self._theme:CreateButton(topBar, {
			text = "Analyze",
			size = UDim2Lib.new(0, 68, 1, 0),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			layoutOrder = 1,
			onClick = function()
				self:_runAsyncAction("Analyzing Place...", function()
					local _, stats = self._codeGen:AnalyzePlace()
					if stats then
						self:ShowToast(string.format("Analyzed %d nodes, %d scripts", stats.includedNodes, stats.scriptsIncluded))
					end
				end)
			end,
		})

		local ctxBtn: any
		ctxBtn = self._theme:CreateButton(topBar, {
			text = if self._attachPlaceInChat then "Ctx: on" else "Ctx: off",
			size = UDim2Lib.new(0, 62, 1, 0),
			textColorKey = if self._attachPlaceInChat then "success" else "textMuted",
			layoutOrder = 2,
			onClick = function()
				self._attachPlaceInChat = not self._attachPlaceInChat
				ctxBtn.Text = if self._attachPlaceInChat then "Ctx: on" else "Ctx: off"
				ctxBtn.TextColor3 = self._theme:Color(if self._attachPlaceInChat then "success" else "textMuted")
			end,
		})

		self._theme:CreateButton(topBar, {
			text = "Retry",
			size = UDim2Lib.new(0, 48, 1, 0),
			layoutOrder = 3,
			onClick = function()
				self:_runAsyncAction("Regenerating", function()
					self._codeGen:RegenerateLastChat(self._attachPlaceInChat)
				end)
			end,
		})

		self._theme:CreateButton(topBar, {
			text = "Clear",
			size = UDim2Lib.new(0, 46, 1, 0),
			textColorKey = "textMuted",
			layoutOrder = 4,
			onClick = function()
				self._history:ClearHistory()
				self:ShowToast("Cleared")
			end,
		})

		local chipTop = bh + 4
		self._chatSelectedLabel = self._theme:CreateLabel(container, {
			text = "Target: none",
			size = UDim2Lib.new(1, 0, 0, 18),
			position = UDim2Lib.new(0, 0, 0, chipTop),
			textSize = 11,
			font = EnumLib.Font.Code,
			colorKey = "textDim",
		})

		local feedTop = chipTop + 20
		local inputH = 64
		local feed = self._theme:CreateScrollingFrame(container, {
			name = "ChatFeed",
			size = UDim2Lib.new(1, 0, 1, -(feedTop + inputH + 8)),
			position = UDim2Lib.new(0, 0, 0, feedTop),
			colorKey = "surface",
			transparency = 0,
		})
		self._theme:AddCorner(feed, 12)
		self._theme:AddStroke(feed)
		self._theme:AddPadding(feed, 8, 8)
		self._theme:AddListLayout(feed, 8, false)
		self._chatFeed = feed

		local inputWrap = self._theme:CreateFrame(container, {
			size = UDim2Lib.new(1, 0, 0, inputH),
			position = UDim2Lib.new(0, 0, 1, -inputH),
			colorKey = "bg",
		})
		local chatInput = self._theme:CreateTextBox(inputWrap, {
			placeholder = "Ask about this Place or Luau",
			size = UDim2Lib.new(1, -84, 1, 0),
			multiLine = true,
		})
		self._chatInput = chatInput

		self._theme:CreateButton(inputWrap, {
			text = "Send",
			size = UDim2Lib.new(0, 76, 1, 0),
			position = UDim2Lib.new(1, -76, 0, 0),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			onClick = function()
				local msg = chatInput.Text
				if string.gsub(msg, "%s+", "") == "" then
					return
				end
				chatInput.Text = ""
				local selInst = self._explorer:GetSelected()
				self:_runAsyncAction("Waiting for Gemini", function()
					self._codeGen:AskChat(msg, {
						attachPlaceContext = self._attachPlaceInChat,
						focusedInstance = selInst,
					})
				end)
			end,
		})

		return container
	end

	function UIController:_buildFallbackEditorTab(parent: any): any
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		local p = self._profile.padding
		local bh = self._profile.buttonHeight
		local container = self._theme:CreateFrame(parent, { name = "EditorPage", colorKey = "bg" })
		self._theme:AddPadding(container, p, p)

		local bar = self._theme:CreateFrame(container, { size = UDim2Lib.new(1, 0, 0, bh), colorKey = "bg" })
		self._theme:AddListLayout(bar, 4, true)
		local nameBox = self._theme:CreateTextBox(bar, {
			text = self._editor:GetScriptName(),
			size = UDim2Lib.new(1, -176, 1, 0),
			font = EnumLib.Font.Code,
			layoutOrder = 1,
		})
		self._theme:CreateButton(bar, {
			text = "Save",
			size = UDim2Lib.new(0, 40, 1, 0),
			layoutOrder = 2,
			onClick = function()
				self._editor:Save(nameBox.Text)
			end,
		})
		self._theme:CreateButton(bar, {
			text = "Ask",
			size = UDim2Lib.new(0, 44, 1, 0),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			layoutOrder = 3,
			onClick = function()
				local sel = self._editor:GetSelectedOrContextFragment()
				self:_runAsyncAction("Analyzing", function()
					local res = self._codeGen:ExplainCode(sel.fragment, self._editor:GetText())
					self:_showAiEditorResult("Ask AI", res)
				end)
			end,
		})
		self._theme:CreateButton(bar, {
			text = "Fix",
			size = UDim2Lib.new(0, 36, 1, 0),
			layoutOrder = 4,
			onClick = function()
				self:_runAsyncAction("Fixing", function()
					local res = self._codeGen:FixScript(self._editor:GetText())
					self:_showAiEditorResult("Fix", res)
				end)
			end,
		})
		self._theme:CreateButton(bar, {
			text = "Run",
			size = UDim2Lib.new(0, 40, 1, 0),
			textColorKey = "warning",
			layoutOrder = 5,
			onClick = function()
				self:_handleManualRun()
			end,
		})

		local canvasTop = bh + 6
		local editorBox = self._theme:CreateScrollingFrame(container, {
			size = UDim2Lib.new(1, 0, 1, -(canvasTop + 34)),
			position = UDim2Lib.new(0, 0, 0, canvasTop),
			colorKey = "surface",
			transparency = 0,
		})
		self._theme:AddCorner(editorBox, 12)
		self._theme:AddStroke(editorBox)
		self._editorBox = editorBox

		local lineNumLbl = self._theme:CreateLabel(editorBox, {
			text = "1",
			size = UDim2Lib.new(0, 32, 1, 0),
			textSize = self._profile.codeFontSize,
			font = EnumLib.Font.Code,
			colorKey = "textDim",
			alignX = EnumLib.TextXAlignment.Right,
			alignY = EnumLib.TextYAlignment.Top,
		})
		self._theme:AddPadding(lineNumLbl, 4, 8)
		lineNumLbl.AutomaticSize = EnumLib.AutomaticSize.Y
		self._editorLineNumbers = lineNumLbl

		local highlightLbl = self._theme:CreateLabel(editorBox, {
			text = "",
			size = UDim2Lib.new(1, -40, 1, 0),
			position = UDim2Lib.new(0, 36, 0, 0),
			textSize = self._profile.codeFontSize,
			font = EnumLib.Font.Code,
			richText = true,
			alignY = EnumLib.TextYAlignment.Top,
		})
		self._theme:AddPadding(highlightLbl, 6, 8)
		highlightLbl.AutomaticSize = EnumLib.AutomaticSize.Y
		self._editorHighlight = highlightLbl

		local codeInput = self._theme:CreateTextBox(editorBox, {
			text = self._editor:GetText(),
			size = UDim2Lib.new(1, -40, 1, 0),
			position = UDim2Lib.new(0, 36, 0, 0),
			textSize = self._profile.codeFontSize,
			font = EnumLib.Font.Code,
			multiLine = true,
			wrapped = false,
		})
		for _, child in ipairs(codeInput:GetChildren()) do
			if child:IsA("UIPadding") or child:IsA("UIStroke") or child:IsA("UICorner") then
				child:Destroy()
			end
		end
		self._theme:AddPadding(codeInput, 6, 8)
		codeInput.BackgroundTransparency = 1
		codeInput.TextTransparency = 0.96
		codeInput.AutomaticSize = EnumLib.AutomaticSize.Y
		self._editorInput = codeInput

		self:_trackConn(codeInput:GetPropertyChangedSignal("Text"):Connect(function()
			self._editor:SetText(codeInput.Text, true)
		end))
		self:_trackConn(codeInput:GetPropertyChangedSignal("CursorPosition"):Connect(function()
			local focused = false
			pcall(function()
				focused = codeInput:IsFocused()
			end)
			self._editor:UpdateSelection(codeInput.CursorPosition, codeInput.SelectionStart, focused)
		end))
		self:_trackConn(codeInput:GetPropertyChangedSignal("SelectionStart"):Connect(function()
			local focused = false
			pcall(function()
				focused = codeInput:IsFocused()
			end)
			self._editor:UpdateSelection(codeInput.CursorPosition, codeInput.SelectionStart, focused)
		end))

		self._editorOutput = self._theme:CreateLabel(container, {
			text = "Output: ready",
			size = UDim2Lib.new(1, 0, 0, 26),
			position = UDim2Lib.new(0, 0, 1, -26),
			textSize = 11,
			font = EnumLib.Font.Code,
			colorKey = "textDim",
		})
		return container
	end

	function UIController:_buildFallbackSettingsTab(parent: any): any
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		local bh = self._profile.buttonHeight
		local scroll = self._theme:CreateScrollingFrame(parent, { colorKey = "bg", transparency = 0 })
		self._theme:AddPadding(scroll, 8, 8)
		self._theme:AddListLayout(scroll, 6, false)

		local keyRow = self._theme:CreateFrame(scroll, { size = UDim2Lib.new(1, 0, 0, bh), colorKey = "bg", layoutOrder = 1 })
		local keyBox = self._theme:CreateTextBox(keyRow, { placeholder = "API key", size = UDim2Lib.new(1, -64, 1, 0) })
		self._theme:CreateButton(keyRow, {
			text = "Save",
			size = UDim2Lib.new(0, 56, 1, 0),
			position = UDim2Lib.new(1, -56, 0, 0),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			onClick = function()
				if keyBox.Text ~= "" then
					self._settings:Set("apiKey", keyBox.Text)
					keyBox.Text = ""
				end
			end,
		})
		self._keyStatusLabel = self._theme:CreateLabel(scroll, {
			text = "Key: " .. self._settings:GetMaskedApiKey(),
			size = UDim2Lib.new(1, 0, 0, 18),
			font = EnumLib.Font.Code,
			textSize = 11,
			colorKey = "textDim",
			layoutOrder = 2,
		})
		local listFrame = self._theme:CreateFrame(scroll, {
			size = UDim2Lib.new(1, 0, 0, 0),
			colorKey = "surface",
			corner = 12,
			stroke = true,
			layoutOrder = 3,
		})
		listFrame.AutomaticSize = EnumLib.AutomaticSize.Y
		self._theme:AddPadding(listFrame, 4, 4)
		self._theme:AddListLayout(listFrame, 4, false)
		self._modelListContainer = listFrame
		self:_renderModelList()
		return scroll
	end

	-- ==================== SHARED REACTIVE RENDERERS ====================
	function UIController:_renderExplorerTree()
		if not self._explorerTreeScroll then
			return
		end
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		self:_clearChildren(self._explorerTreeScroll)

		local rows = self._explorer:GetVisibleRows(350)
		local selected = self._explorer:GetSelected()
		local rowH = self._profile.rowHeight

		for idx, row in ipairs(rows) do
			local isSel = (row.instance == selected)
			local rowFrame = self._theme:CreateFrame(self._explorerTreeScroll, {
				name = "TreeRow_" .. idx,
				size = UDim2Lib.new(1, 0, 0, rowH),
				colorKey = if isSel then "elevated" else "surface",
				corner = 8,
				layoutOrder = idx,
			})
			if not isSel then
				rowFrame.BackgroundTransparency = 1
			end

			local indentPx = 4 + (row.depth * 14)
			if row.hasChildren then
				self._theme:CreateButton(rowFrame, {
					text = if row.isExpanded then "v" else ">",
					size = UDim2Lib.new(0, 20, 0, rowH - 4),
					position = UDim2Lib.new(0, indentPx, 0, 2),
					textSize = 11,
					font = EnumLib.Font.Code,
					colorKey = "surface",
					textColorKey = "textMuted",
					stroke = false,
					onClick = function()
						self._explorer:ToggleExpand(row.instance)
					end,
				})
			end

			local shortTag = CLASS_SHORT_TAGS[row.className] or ""
			local tagLbl = self._theme:CreateLabel(rowFrame, {
				text = shortTag,
				size = UDim2Lib.new(0, 24, 1, 0),
				position = UDim2Lib.new(0, indentPx + 20, 0, 0),
				textSize = 11,
				font = EnumLib.Font.Code,
				colorKey = if row.isScript then "accent" else "textDim",
			})
			tagLbl.TextXAlignment = EnumLib.TextXAlignment.Center

			local nameStart = indentPx + 46
			local selectBtn = self._theme:CreateButton(rowFrame, {
				text = string.format("%s  (%s)", row.name, row.className),
				size = UDim2Lib.new(1, -nameStart, 1, 0),
				position = UDim2Lib.new(0, nameStart, 0, 0),
				colorKey = "surface",
				textColorKey = if isSel then "text" else "textMuted",
				textSize = 12,
				stroke = false,
				onClick = function()
					self._explorer:Select(row.instance)
				end,
			})
			selectBtn.BackgroundTransparency = 1
			selectBtn.TextXAlignment = EnumLib.TextXAlignment.Left
		end
	end

	function UIController:_renderExplorerInspector(inst: any?)
		if self._windExplorerSelected then
			if inst then
				pcall(function()
					self._windExplorerSelected:SetTitle(tostring(inst.Name) .. " (" .. tostring(inst.ClassName) .. ")")
					self._windExplorerSelected:SetDesc(self._explorer:GetPath(inst))
				end)
			else
				pcall(function()
					self._windExplorerSelected:SetTitle("No Instance Selected")
					self._windExplorerSelected:SetDesc("Expand services below to inspect properties and attributes")
				end)
			end
		end
		if self._inspHeader then
			self._inspHeader.Text = if inst then self._explorer:GetPath(inst) else "Select an instance"
		end
		if not self._explorerInspScroll then
			return
		end

		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		self:_clearChildren(self._explorerInspScroll)
		if not inst then
			return
		end

		local order = 1
		local rowH = self._profile.rowHeight

		self._theme:CreateLabel(self._explorerInspScroll, {
			text = "Properties",
			size = UDim2Lib.new(1, 0, 0, 20),
			textSize = 12,
			font = EnumLib.Font.GothamMedium,
			colorKey = "textMuted",
			layoutOrder = order,
		})
		order += 1

		for i, prop in ipairs(self._explorer:GetProperties(inst)) do
			local row = self._theme:CreateFrame(self._explorerInspScroll, {
				size = UDim2Lib.new(1, 0, 0, rowH),
				colorKey = if (i % 2 == 0) then "surface" else "elevated",
				corner = 6,
				layoutOrder = order,
			})
			order += 1
			self._theme:AddPadding(row, 8, 2)
			self._theme:CreateLabel(row, {
				text = prop.name,
				size = UDim2Lib.new(0.42, 0, 1, 0),
				textSize = 12,
				colorKey = "textMuted",
			})
			if prop.editable then
				local box = self._theme:CreateTextBox(row, {
					text = prop.valueText,
					size = UDim2Lib.new(0.58, 0, 1, -2),
					position = UDim2Lib.new(0.42, 0, 0, 1),
					textSize = 12,
					font = EnumLib.Font.Code,
				})
				self:_trackConn(box.FocusLost:Connect(function(enterPressed: boolean)
					if enterPressed then
						local ok, err = self._explorer:SetProperty(inst, prop.name, box.Text)
						self:ShowToast(if ok then ("Updated " .. prop.name) else tostring(err))
					end
				end))
			else
				self._theme:CreateLabel(row, {
					text = prop.valueText,
					size = UDim2Lib.new(0.58, 0, 1, 0),
					position = UDim2Lib.new(0.42, 0, 0, 0),
					textSize = 12,
					font = EnumLib.Font.Code,
				})
			end
		end

		local attrs = self._explorer:GetAttributes(inst)
		if #attrs > 0 then
			self._theme:CreateLabel(self._explorerInspScroll, {
				text = "Attributes",
				size = UDim2Lib.new(1, 0, 0, 20),
				textSize = 12,
				font = EnumLib.Font.GothamMedium,
				colorKey = "textMuted",
				layoutOrder = order,
			})
			order += 1
			for _, attr in ipairs(attrs) do
				local row = self._theme:CreateFrame(self._explorerInspScroll, {
					size = UDim2Lib.new(1, 0, 0, rowH),
					colorKey = "elevated",
					corner = 6,
					layoutOrder = order,
				})
				order += 1
				self._theme:AddPadding(row, 8, 2)
				self._theme:CreateLabel(row, {
					text = attr.key,
					size = UDim2Lib.new(0.42, 0, 1, 0),
					textSize = 12,
					font = EnumLib.Font.Code,
					colorKey = "accent",
				})
				self._theme:CreateLabel(row, {
					text = attr.valueText,
					size = UDim2Lib.new(0.58, 0, 1, 0),
					position = UDim2Lib.new(0.42, 0, 0, 0),
					textSize = 12,
					font = EnumLib.Font.Code,
				})
			end
		end
	end

	function UIController:_updateChatSelectedChip()
		local sel = self._explorer:GetSelected()
		local pathText = if sel then self._explorer:GetPath(sel) else "None selected in Explorer"
		if self._windChatTarget and type(self._windChatTarget.SetDesc) == "function" then
			pcall(function()
				self._windChatTarget:SetDesc(pathText)
			end)
		end
		if self._chatSelectedLabel then
			self._chatSelectedLabel.Text = "Target: " .. pathText
		end
	end

	function UIController:_renderChatMessages()
		if not self._chatFeed then
			return
		end
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		self:_clearChildren(self._chatFeed)

		local msgs = self._history:GetMessages()
		if #msgs == 0 then
			self._theme:CreateLabel(self._chatFeed, {
				text = "Ask a Luau question or click Analyze Place to inspect the game tree.",
				size = UDim2Lib.new(1, 0, 0, 28),
				colorKey = "textMuted",
				wrapped = true,
			})
			return
		end

		for idx, msg in ipairs(msgs) do
			local isUser = (msg.role == "user")
			local card = self._theme:CreateFrame(self._chatFeed, {
				name = "Msg_" .. idx,
				size = UDim2Lib.new(1, 0, 0, 0),
				colorKey = if isUser then "userBubble" else "deepest",
				corner = 10,
				stroke = true,
				layoutOrder = idx,
			})
			card.AutomaticSize = EnumLib.AutomaticSize.Y
			self._theme:AddPadding(card, 10, 8)
			self._theme:AddListLayout(card, 6, false)

			local header = self._theme:CreateFrame(card, {
				size = UDim2Lib.new(1, 0, 0, 22),
				layoutOrder = 1,
			})
			header.BackgroundTransparency = 1
			local who = if isUser then "You" else tostring(msg.model or "Gemini")
			self._theme:CreateLabel(header, {
				text = who .. (if msg.contextAttached then " · context" else ""),
				size = UDim2Lib.new(1, -56, 1, 0),
				textSize = 12,
				font = if isUser then EnumLib.Font.GothamMedium else EnumLib.Font.Code,
				colorKey = if msg.errorMessage then "danger" elseif isUser then "text" else "textMuted",
			})
			self._theme:CreateButton(header, {
				text = "Copy",
				size = UDim2Lib.new(0, 48, 0, 22),
				position = UDim2Lib.new(1, -48, 0, 0),
				textSize = 11,
				corner = 6,
				onClick = function()
					self:CopyTextWithFallback(msg.content, "message")
				end,
			})

			local bodyBox = self._theme:CreateFrame(card, {
				size = UDim2Lib.new(1, 0, 0, 0),
				layoutOrder = 2,
			})
			bodyBox.AutomaticSize = EnumLib.AutomaticSize.Y
			bodyBox.BackgroundTransparency = 1
			self._theme:AddListLayout(bodyBox, 6, false)

			self._markdown:RenderInto(bodyBox, msg.content, {
				textSize = self._profile.fontSize,
				onCopy = function(code)
					self:CopyTextWithFallback(code, "code block")
				end,
				onInsertToEditor = function(code)
					self._editor:SetText(code, true)
					self:SwitchTab("Editor")
					self:ShowToast("Inserted into Editor")
				end,
			})
		end
	end

	function UIController:_syncEditorVisuals(text: string)
		if self._editorInput and self._editorInput.Text ~= text then
			self._editorInput.Text = text
		end
		local nums = self._editor.GenerateLineNumbers(text)
		if self._editorLineNumbers then
			self._editorLineNumbers.Text = nums
		end
		if self._editorHighlight then
			self._editorHighlight.Text = self._editor.HighlightLuau(text)
		end
	end

	function UIController:_showAiEditorResult(title: string, res: any)
		if not res or not res.ok or not res.text then
			local errStr = tostring((res and res.error) or "AI request failed")
			if self._editorOutput then
				self._editorOutput.Text = "Error: " .. errStr
			end
			if self._windEditorOutput and type(self._windEditorOutput.SetDesc) == "function" then
				pcall(function()
					self._windEditorOutput:SetDesc("Error: " .. errStr)
				end)
			end
			self:ShowToast(errStr)
			return
		end
		local blocks = self._codeGen.ExtractCodeBlocks(res.text)
		if #blocks > 0 then
			self._history:AddMessage("model", string.format("### %s\n\n%s", title, res.text), { model = res.model })
			self:SwitchTab("AI Chat")
			self:ShowToast("Response ready in AI Chat")
		elseif self._usingWindUI and self._windWindow and type(self._windWindow.Dialog) == "function" then
			self._windWindow:Dialog({
				Title = title,
				Content = string.sub(res.text, 1, 1500),
				Buttons = { { Title = "Close", Variant = "Secondary", Callback = function() end } },
			})
		else
			self:_showModalText(title, res.text)
		end
	end

	function UIController:_renderModelList()
		if not self._modelListContainer then
			return
		end
		local UDim2Lib = self._compat:GetGlobal("UDim2")
		local EnumLib = self._compat:GetEnum()
		self:_clearChildren(self._modelListContainer)

		local activeModel = self._settings:Get("model")
		local models = self._settings:GetAvailableModels()
		local rowH = self._profile.rowHeight

		local displayModels = table.clone(models)
		if activeModel and activeModel ~= "" and not table.find(displayModels, activeModel) then
			table.insert(displayModels, 1, activeModel)
		end

		for i = 1, math.min(#displayModels, 16) do
			local modelName = displayModels[i]
			local isSel = (modelName == activeModel)
			local row = self._theme:CreateFrame(self._modelListContainer, {
				name = "ModelRow_" .. i,
				size = UDim2Lib.new(1, 0, 0, rowH),
				colorKey = if isSel then "elevated" else "surface",
				corner = 8,
				layoutOrder = i,
			})
			if not isSel then
				row.BackgroundTransparency = 1
			end
			self._theme:AddPadding(row, 8, 0)
			self._theme:CreateFrame(row, {
				size = UDim2Lib.new(0, 6, 0, 6),
				position = UDim2Lib.new(0, 0, 0.5, -3),
				colorKey = if isSel then "accent" else "textDim",
				corner = 3,
			})
			local btn = self._theme:CreateButton(row, {
				text = modelName,
				size = UDim2Lib.new(1, -14, 1, 0),
				position = UDim2Lib.new(0, 12, 0, 0),
				colorKey = "surface",
				textColorKey = if isSel then "text" else "textMuted",
				textSize = 12,
				font = EnumLib.Font.Code,
				stroke = false,
				onClick = function()
					self._settings:Set("model", modelName)
					self:ShowToast("Model: " .. modelName)
				end,
			})
			btn.BackgroundTransparency = 1
			btn.TextXAlignment = EnumLib.TextXAlignment.Left
		end
	end

	function UIController:_runAsyncAction(statusText: string, fn: () -> ())
		if self._busy then
			self:ShowToast("Request already running")
			return
		end
		self._busy = true
		self:ShowToast(statusText)
		self._compat:Spawn(function()
			local ok: boolean, err: any = pcall(fn)
			self._busy = false
			if not ok then
				self:ShowToast("Error: " .. tostring(err))
			end
		end)
	end

	function UIController:Destroy()
		for _, unsub in ipairs(self._unsubs) do
			pcall(unsub)
		end
		table.clear(self._unsubs)

		for _, conn in ipairs(self._conns) do
			pcall(function()
				conn:Disconnect()
			end)
		end
		table.clear(self._conns)

		pcall(function()
			self._explorer:Destroy()
		end)

		if self._windWindow and type(self._windWindow.Destroy) == "function" then
			pcall(function()
				self._windWindow:Destroy()
			end)
			self._windWindow = nil
		end

		if self._screenGui then
			pcall(function()
				self._screenGui:Destroy()
			end)
			self._screenGui = nil
		end
	end

	return UIController
end

-- Entry point bootstrap
local __ENTRY = function()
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

	local __GEMINI_PRELOADED = __GEMINI_MODULES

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
end
return __ENTRY()
