--!strict
-- ScriptEditor: Full Luau code editor core (syntax highlighting to Roblox RichText,
-- line numbers, find/replace, selection caching for Ask AI, undo stack, save/load, and explicit Run).

export type FindMatch = {
	startPos: number,
	endPos: number,
	line: number,
}

export type SelectionFragment = {
	fragment: string,
	isSelection: boolean,
	startPos: number,
	endPos: number,
}

export type RunResult = {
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
