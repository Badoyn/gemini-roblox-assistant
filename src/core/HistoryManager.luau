--!strict
-- HistoryManager: Manages Gemini chat conversation history and user-saved Luau scripts.

export type ChatMessage = {
	id: string,
	role: "user" | "model" | "system",
	content: string,
	timestamp: number,
	model: string?,
	contextAttached: boolean?,
	errorMessage: string?,
}

export type SavedScriptEntry = {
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
