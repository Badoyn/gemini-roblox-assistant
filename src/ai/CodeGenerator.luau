--!strict
-- CodeGenerator: High-level AI coding assistant workflows (Place Analysis, Generation,
-- Error Fixing, Optimization, Explanation, and Markdown Code Block Extraction).

export type CodeBlock = {
	language: string,
	code: string,
}

export type AskOptions = {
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
