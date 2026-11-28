--!strict
-- Explorer: Dex-inspired Roblox Instance tree explorer with real-time signals,
-- search by Name/ClassName, safe Property/Attribute inspection, and permitted source reading.

export type TreeRow = {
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

export type PropertyEntry = {
	name: string,
	value: any,
	valueText: string,
	valueType: string,
	editable: boolean,
}

export type AttributeEntry = {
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
