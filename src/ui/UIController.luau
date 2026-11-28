--!strict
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
