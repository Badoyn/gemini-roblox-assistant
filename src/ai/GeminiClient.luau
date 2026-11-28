--!strict
-- GeminiClient: HTTP REST client for Google Gemini v1beta API.
-- Uses x-goog-api-key header (never query string), handles retries, timeouts, and error reporting.

export type GeminiResult = {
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
