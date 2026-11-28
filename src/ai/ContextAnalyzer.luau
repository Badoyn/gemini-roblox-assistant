--!strict
-- ContextAnalyzer: Collects structured Roblox Place hierarchy, properties, attributes,
-- and permitted script sources within an intelligent character budget.

export type ContextStats = {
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

export type ScriptSnapshot = {
	path: string,
	className: string,
	source: string?,
	method: string,
	truncated: boolean,
}

export type PlaceContextResult = {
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
