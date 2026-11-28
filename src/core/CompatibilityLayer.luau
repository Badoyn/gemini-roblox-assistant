--!strict
-- CompatibilityLayer: Probing and safe abstraction over Roblox Client & Executor APIs.
-- Never assumes compatibility across different executors; probes every capability explicitly.

export type CapabilityProbe = {
	available: boolean,
	provider: string?,
	note: string?,
}

export type HttpRequestOptions = {
	Url: string,
	Method: string?,
	Headers: { [string]: string }?,
	Body: string?,
	TimeoutSeconds: number?,
	UseTimeoutGuard: boolean?,
}

export type HttpResponse = {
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
