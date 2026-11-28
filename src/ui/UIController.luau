--!strict
-- UIController: Unslopped graphite IDE interface for Gemini AI Roblox Assistant.
-- Follows a 4px spacing grid, neutral graphite surface hierarchy, cobalt selection accents,
-- aligned mono metadata, mouse/touch dragging, mobile pane switching, and clean teardown.

local UIController = {}
UIController.__index = UIController

local TABS = { "Explorer", "AI Chat", "Editor", "Settings" }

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

	self._conns = {} :: { any }
	self._unsubs = {} :: { () -> () }
	self._activeTab = "AI Chat"
	self._collapsed = false
	self._busy = false
	self._attachPlaceInChat = self._settings:Get("autoAttachContext") == true
	self._mobileExplorerPane = "Tree"
	self._findMatches = {} :: { any }
	self._findIndex = 0
	self._findCaseSensitive = false
	self._findVisible = false
	self._findQuery = ""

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

function UIController:_buildGui()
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

	local vx, vy, touchEnabled = self:_getViewportMetrics()
	local profile = self._theme:GetLayoutProfile(vx, vy, touchEnabled, self._settings:Get("uiScale"))
	self._profile = profile

	local mainWindow = self._theme:CreateFrame(screenGui, {
		name = "MainWindow",
		size = UDim2Lib.new(0, profile.windowWidth, 0, profile.windowHeight),
		position = UDim2Lib.new(0.5, -math.floor(profile.windowWidth / 2), 0.5, -math.floor(profile.windowHeight / 2)),
		colorKey = "bg",
		corner = 18,
		stroke = true,
	})
	mainWindow.ClipsDescendants = true
	self._window = mainWindow

	-- Header bar (draggable, 4px grid)
	local header = self._theme:CreateFrame(mainWindow, {
		name = "Header",
		size = UDim2Lib.new(1, 0, 0, profile.headerHeight),
		colorKey = "surface",
		corner = 0,
		stroke = false,
	})
	self._theme:CreateHairline(header)
	self:_enableDragging(header, mainWindow)

	local headerInner = self._theme:CreateFrame(header, {
		size = UDim2Lib.new(1, 0, 1, 0),
		colorKey = "surface",
	})
	headerInner.BackgroundTransparency = 1
	self._theme:AddPadding(headerInner, 12, 0)

	self._theme:CreateLabel(headerInner, {
		name = "Title",
		text = "Gemini Assistant",
		size = UDim2Lib.new(0, if profile.isMobile then 116 else 132, 1, 0),
		textSize = if profile.isMobile then 13 else 14,
		font = EnumLib.Font.GothamMedium,
		colorKey = "text",
	})

	-- Signature status dot + mono model readout
	local statusStart = if profile.isMobile then 120 else 136
	local statusWrap = self._theme:CreateFrame(headerInner, {
		name = "StatusReadout",
		size = UDim2Lib.new(1, -(statusStart + 60), 1, 0),
		position = UDim2Lib.new(0, statusStart, 0, 0),
		colorKey = "surface",
	})
	statusWrap.BackgroundTransparency = 1

	local statusDot = self._theme:CreateFrame(statusWrap, {
		name = "StatusDot",
		size = UDim2Lib.new(0, 8, 0, 8),
		position = UDim2Lib.new(0, 0, 0.5, -4),
		colorKey = self:_getReadinessColorKey(),
		corner = 4,
	})
	self._statusDot = statusDot

	local statusLabel = self._theme:CreateLabel(statusWrap, {
		name = "StatusModel",
		text = tostring(self._settings:Get("model")),
		size = UDim2Lib.new(1, -14, 1, 0),
		position = UDim2Lib.new(0, 12, 0, 0),
		textSize = 11,
		font = EnumLib.Font.Code,
		colorKey = "textMuted",
	})
	self._statusLabel = statusLabel

	local headerControls = self._theme:CreateFrame(headerInner, {
		size = UDim2Lib.new(0, 56, 1, 0),
		position = UDim2Lib.new(1, -56, 0, 0),
	})
	headerControls.BackgroundTransparency = 1
	local hcLayout = self._theme:AddListLayout(headerControls, 4, true)
	hcLayout.HorizontalAlignment = EnumLib.HorizontalAlignment.Right

	local collapseBtn = self._theme:CreateButton(headerControls, {
		text = "-",
		size = UDim2Lib.new(0, 24, 0, 24),
		colorKey = "elevated",
		corner = 8,
		layoutOrder = 1,
		onClick = function()
			self:ToggleCollapsed()
		end,
	})
	self._collapseBtn = collapseBtn

	self._theme:CreateButton(headerControls, {
		text = "x",
		size = UDim2Lib.new(0, 24, 0, 24),
		colorKey = "elevated",
		textColorKey = "textMuted",
		corner = 8,
		layoutOrder = 2,
		onClick = function()
			self:Destroy()
		end,
	})

	-- Tab Bar (quiet chrome with subtle bottom accent line under active tab)
	local tabBar = self._theme:CreateFrame(mainWindow, {
		name = "TabBar",
		size = UDim2Lib.new(1, 0, 0, profile.tabBarHeight),
		position = UDim2Lib.new(0, 0, 0, profile.headerHeight),
		colorKey = "surface",
	})
	self._theme:CreateHairline(tabBar)
	self._tabBar = tabBar

	local tabInner = self._theme:CreateFrame(tabBar, {
		size = UDim2Lib.new(1, 0, 1, 0),
	})
	tabInner.BackgroundTransparency = 1
	self._theme:AddPadding(tabInner, 12, 4)
	self._theme:AddListLayout(tabInner, 4, true)

	self._tabButtons = {} :: { [string]: any }
	self._tabIndicators = {} :: { [string]: any }

	for idx, tabName in ipairs(TABS) do
		local tabW = if profile.isMobile then 60 else 84
		local btn = self._theme:CreateButton(tabInner, {
			name = "Tab_" .. tabName,
			text = tabName,
			size = UDim2Lib.new(0, tabW, 1, 0),
			textSize = if profile.isMobile then 12 else profile.fontSize,
			colorKey = if tabName == self._activeTab then "elevated" else "surface",
			textColorKey = if tabName == self._activeTab then "text" else "textMuted",
			corner = 8,
			stroke = false,
			layoutOrder = idx,
			onClick = function()
				self:SwitchTab(tabName)
			end,
		})
		if tabName ~= self._activeTab then
			btn.BackgroundTransparency = 1
		end
		local indicator = self._theme:CreateFrame(btn, {
			name = "ActiveLine",
			size = UDim2Lib.new(1, -16, 0, 2),
			position = UDim2Lib.new(0, 8, 1, -2),
			colorKey = "accent",
			corner = 1,
		})
		indicator.Visible = (tabName == self._activeTab)
		self._tabButtons[tabName] = btn
		self._tabIndicators[tabName] = indicator
	end

	-- Content Body
	local topOffset = profile.headerHeight + profile.tabBarHeight
	local body = self._theme:CreateFrame(mainWindow, {
		name = "Body",
		size = UDim2Lib.new(1, 0, 1, -topOffset),
		position = UDim2Lib.new(0, 0, 0, topOffset),
		colorKey = "bg",
	})
	self._body = body
	self._pages = {} :: { [string]: any }

	self._pages["Explorer"] = self:_buildExplorerTab(body)
	self._pages["AI Chat"] = self:_buildChatTab(body)
	self._pages["Editor"] = self:_buildEditorTab(body)
	self._pages["Settings"] = self:_buildSettingsTab(body)

	-- Toast notification pill
	self._toastLabel = self._theme:CreateLabel(mainWindow, {
		name = "Toast",
		text = "",
		size = UDim2Lib.new(0.64, 0, 0, 32),
		position = UDim2Lib.new(0.18, 0, 1, -40),
		textSize = 12,
		colorKey = "text",
		alignX = EnumLib.TextXAlignment.Center,
	})
	self._toastLabel.BackgroundColor3 = self._theme:Color("elevated")
	self._toastLabel.BackgroundTransparency = 1
	self._toastLabel.Visible = false
	self._toastLabel.ZIndex = 40
	self._theme:AddCorner(self._toastLabel, 10)
	self._theme:AddStroke(self._toastLabel, "border", 1)

	-- Bind reactive subscriptions
	table.insert(self._unsubs, self._settings:OnChanged(function(cfg)
		self._statusLabel.Text = tostring(cfg.model)
		self._statusDot.BackgroundColor3 = self._theme:Color(self:_getReadinessColorKey())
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

	self:SwitchTab(self._activeTab)
	self:_renderExplorerTree()
	self:_renderChatMessages()
	self:_syncEditorVisuals(self._editor:GetText())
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
	if not self._pages[tabName] then
		return
	end
	self._activeTab = tabName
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
		if self._tabIndicators[name] then
			self._tabIndicators[name].Visible = isActive
		end
	end
end

function UIController:ToggleCollapsed()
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
	self:_showModalText(label or "Copy text", text)
end

function UIController:_showModalText(title: string, content: string)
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

-- ==================== TAB 1: EXPLORER ====================
function UIController:_buildExplorerTab(parent: any): any
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local p = self._profile.padding
	local bh = self._profile.buttonHeight
	local container = self._theme:CreateFrame(parent, { name = "ExplorerPage", colorKey = "bg" })
	self._theme:AddPadding(container, p, p)

	local toolbar = self._theme:CreateFrame(container, {
		name = "ExplorerToolbar",
		size = UDim2Lib.new(1, 0, 0, bh),
		colorKey = "bg",
	})
	self._theme:AddListLayout(toolbar, 8, true)

	local searchW = if self._profile.isMobile then -124 else -72
	local searchBox = self._theme:CreateTextBox(toolbar, {
		placeholder = "Search",
		size = UDim2Lib.new(1, searchW, 1, 0),
		layoutOrder = 1,
	})
	self:_trackConn(searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		self._explorer:SetSearchQuery(searchBox.Text)
	end))

	self._theme:CreateButton(toolbar, {
		text = "Refresh",
		size = UDim2Lib.new(0, 64, 1, 0),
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
	self._theme:AddPadding(inspPanel, 12, 12)

	self._inspHeader = self._theme:CreateLabel(inspPanel, {
		text = "Select an instance",
		size = UDim2Lib.new(1, 0, 0, 20),
		font = self._compat:GetEnum().Font.Code,
		textSize = 12,
		colorKey = "textMuted",
	})

	local inspActions = self._theme:CreateFrame(inspPanel, {
		size = UDim2Lib.new(1, 0, 0, bh),
		position = UDim2Lib.new(0, 0, 0, 28),
		colorKey = "surface",
	})
	self._theme:AddListLayout(inspActions, 8, true)

	self._theme:CreateButton(inspActions, {
		text = "Inspect",
		size = UDim2Lib.new(0, 72, 1, 0),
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
		size = UDim2Lib.new(0, 68, 1, 0),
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
		text = "Copy path",
		size = UDim2Lib.new(0, 76, 1, 0),
		layoutOrder = 3,
		onClick = function()
			local sel = self._explorer:GetSelected()
			if sel then
				self:CopyTextWithFallback(self._explorer:GetPath(sel), "instance path")
			end
		end,
	})

	local inspTop = 28 + bh + 8
	local inspScroll = self._theme:CreateScrollingFrame(inspPanel, {
		name = "InspectorScroll",
		size = UDim2Lib.new(1, 0, 1, -inspTop),
		position = UDim2Lib.new(0, 0, 0, inspTop),
	})
	self._theme:AddListLayout(inspScroll, 4, false)
	self._explorerInspScroll = inspScroll

	return container
end

function UIController:_clearChildren(parent: any)
	for _, c in ipairs(parent:GetChildren()) do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UICorner") and not c:IsA("UIStroke") then
			c:Destroy()
		end
	end
end

function UIController:_renderExplorerTree()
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
		else
			-- Selection left bar
			self._theme:CreateFrame(rowFrame, {
				size = UDim2Lib.new(0, 2, 1, -8),
				position = UDim2Lib.new(0, 0, 0, 4),
				colorKey = "accent",
				corner = 1,
			})
		end

		local indentPx = 4 + (row.depth * 16)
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
			size = UDim2Lib.new(0, 28, 1, 0),
			position = UDim2Lib.new(0, indentPx + 20, 0, 0),
			textSize = 11,
			font = EnumLib.Font.Code,
			colorKey = if row.isScript then "accent" else "textDim",
		})
		tagLbl.TextXAlignment = EnumLib.TextXAlignment.Center

		local nameStart = indentPx + 52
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
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local EnumLib = self._compat:GetEnum()
	self:_clearChildren(self._explorerInspScroll)
	if not inst then
		self._inspHeader.Text = "Select an instance"
		return
	end
	self._inspHeader.Text = self._explorer:GetPath(inst)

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
			corner = 4,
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
			size = UDim2Lib.new(1, 0, 0, 24),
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
				corner = 4,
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

-- ==================== TAB 2: AI CHAT ====================
function UIController:_buildChatTab(parent: any): any
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local EnumLib = self._compat:GetEnum()
	local p = self._profile.padding
	local bh = self._profile.buttonHeight
	local container = self._theme:CreateFrame(parent, { name = "ChatPage", colorKey = "bg" })
	self._theme:AddPadding(container, p, p)

	local topBar = self._theme:CreateFrame(container, {
		name = "ChatControls",
		size = UDim2Lib.new(1, 0, 0, bh),
		colorKey = "bg",
	})
	self._theme:AddListLayout(topBar, 4, true)

	self._theme:CreateButton(topBar, {
		text = if self._profile.isMobile then "Analyze" else "Analyze place",
		size = UDim2Lib.new(0, if self._profile.isMobile then 60 else 96, 1, 0),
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

	local ctxToggleBtn: any
	ctxToggleBtn = self._theme:CreateButton(topBar, {
		text = if self._attachPlaceInChat then "Ctx: on" else "Ctx: off",
		size = UDim2Lib.new(0, if self._profile.isMobile then 64 else 80, 1, 0),
		colorKey = "elevated",
		textColorKey = if self._attachPlaceInChat then "success" else "textMuted",
		layoutOrder = 2,
		onClick = function()
			self._attachPlaceInChat = not self._attachPlaceInChat
			ctxToggleBtn.Text = if self._attachPlaceInChat then "Ctx: on" else "Ctx: off"
			ctxToggleBtn.TextColor3 = self._theme:Color(if self._attachPlaceInChat then "success" else "textMuted")
		end,
	})

	self._theme:CreateButton(topBar, {
		text = if self._profile.isMobile then "Retry" else "Regenerate",
		size = UDim2Lib.new(0, if self._profile.isMobile then 48 else 80, 1, 0),
		layoutOrder = 3,
		onClick = function()
			self:_runAsyncAction("Regenerating response", function()
				self._codeGen:RegenerateLastChat(self._attachPlaceInChat)
			end)
		end,
	})

	self._theme:CreateButton(topBar, {
		text = "Clear",
		size = UDim2Lib.new(0, if self._profile.isMobile then 46 else 52, 1, 0),
		textColorKey = "textMuted",
		layoutOrder = 4,
		onClick = function()
			self._history:ClearHistory()
			self:ShowToast("History cleared")
		end,
	})

	local chipTop = bh + 4
	self._chatSelectedLabel = self._theme:CreateLabel(container, {
		text = "Target: none",
		size = UDim2Lib.new(1, 0, 0, 20),
		position = UDim2Lib.new(0, 0, 0, chipTop),
		textSize = 12,
		font = EnumLib.Font.Code,
		colorKey = "textDim",
	})

	local feedTop = chipTop + 24
	local inputH = 68
	local feed = self._theme:CreateScrollingFrame(container, {
		name = "ChatFeed",
		size = UDim2Lib.new(1, 0, 1, -(feedTop + inputH + 8)),
		position = UDim2Lib.new(0, 0, 0, feedTop),
		colorKey = "surface",
		transparency = 0,
	})
	self._theme:AddCorner(feed, 12)
	self._theme:AddStroke(feed)
	self._theme:AddPadding(feed, 12, 12)
	self._theme:AddListLayout(feed, 8, false)
	self._chatFeed = feed

	local inputWrap = self._theme:CreateFrame(container, {
		name = "ChatInputWrap",
		size = UDim2Lib.new(1, 0, 0, inputH),
		position = UDim2Lib.new(0, 0, 1, -inputH),
		colorKey = "bg",
	})

	local chatInput = self._theme:CreateTextBox(inputWrap, {
		placeholder = "Ask about this Place or Luau code",
		size = UDim2Lib.new(1, -104, 1, 0),
		multiLine = true,
	})
	self._chatInput = chatInput

	local sendActions = self._theme:CreateFrame(inputWrap, {
		size = UDim2Lib.new(0, 96, 1, 0),
		position = UDim2Lib.new(1, -96, 0, 0),
		colorKey = "bg",
	})
	self._theme:AddListLayout(sendActions, 4, false)

	local attachEditorCode = false
	local attachBtn: any
	attachBtn = self._theme:CreateButton(sendActions, {
		text = "+ Editor",
		size = UDim2Lib.new(1, 0, 0, 28),
		textSize = 12,
		colorKey = "elevated",
		textColorKey = "textMuted",
		layoutOrder = 1,
		onClick = function()
			attachEditorCode = not attachEditorCode
			attachBtn.Text = if attachEditorCode then "+ Editor (on)" else "+ Editor"
			attachBtn.TextColor3 = self._theme:Color(if attachEditorCode then "success" else "textMuted")
		end,
	})

	self._theme:CreateButton(sendActions, {
		text = "Send",
		size = UDim2Lib.new(1, 0, 0, 36),
		colorKey = "primaryFill",
		textColorKey = "primaryText",
		stroke = false,
		layoutOrder = 2,
		onClick = function()
			local msg = chatInput.Text
			if string.gsub(msg, "%s+", "") == "" then
				return
			end
			chatInput.Text = ""
			local snippet = if attachEditorCode then self._editor:GetText() else nil
			local selInst = self._explorer:GetSelected()
			self:_runAsyncAction("Waiting for Gemini", function()
				self._codeGen:AskChat(msg, {
					attachPlaceContext = self._attachPlaceInChat,
					focusedInstance = selInst,
					codeSnippet = snippet,
				})
			end)
		end,
	})

	return container
end

function UIController:_updateChatSelectedChip()
	local sel = self._explorer:GetSelected()
	self._chatSelectedLabel.Text = if sel
		then ("Target: " .. self._explorer:GetPath(sel))
		else "Target: none"
end

function UIController:_renderChatMessages()
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local EnumLib = self._compat:GetEnum()
	self:_clearChildren(self._chatFeed)

	local msgs = self._history:GetMessages()
	if #msgs == 0 then
		self._theme:CreateLabel(self._chatFeed, {
			text = "Ask a Luau question or click Analyze place to inspect the accessible instance tree.",
			size = UDim2Lib.new(1, 0, 0, 36),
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
			corner = 12,
			stroke = true,
			layoutOrder = idx,
		})
		card.AutomaticSize = EnumLib.AutomaticSize.Y
		self._theme:AddPadding(card, 12, 8)
		self._theme:AddListLayout(card, 8, false)

		local header = self._theme:CreateFrame(card, {
			size = UDim2Lib.new(1, 0, 0, 24),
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
			size = UDim2Lib.new(0, 48, 0, 24),
			position = UDim2Lib.new(1, -48, 0, 0),
			textSize = 11,
			corner = 4,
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
		self._theme:AddListLayout(bodyBox, 8, false)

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

-- ==================== TAB 3: SCRIPT EDITOR ====================
function UIController:_buildEditorTab(parent: any): any
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local EnumLib = self._compat:GetEnum()
	local p = self._profile.padding
	local bh = self._profile.buttonHeight
	local container = self._theme:CreateFrame(parent, { name = "EditorPage", colorKey = "bg" })
	self._theme:AddPadding(container, p, p)

	-- Row 1: File controls
	local fileBar = self._theme:CreateFrame(container, {
		name = "EditorFileBar",
		size = UDim2Lib.new(1, 0, 0, bh),
		colorKey = "bg",
	})
	self._theme:AddListLayout(fileBar, 4, true)

	local fileBtnW = if self._profile.isMobile then 36 else 44
	local fileBtnsReserve = (fileBtnW * 5) + (4 * 5)
	local nameBox = self._theme:CreateTextBox(fileBar, {
		text = self._editor:GetScriptName(),
		placeholder = "script.luau",
		size = UDim2Lib.new(1, -fileBtnsReserve, 1, 0),
		font = EnumLib.Font.Code,
		layoutOrder = 1,
	})
	self:_trackConn(nameBox.FocusLost:Connect(function()
		self._editor:SetScriptName(nameBox.Text)
	end))

	local function addBarBtn(barParent: any, txt: string, w: number, colorKey: string, textColorKey: string, stroke: boolean, order: number, cb: () -> ())
		self._theme:CreateButton(barParent, {
			text = txt,
			size = UDim2Lib.new(0, w, 1, 0),
			colorKey = colorKey,
			textColorKey = textColorKey,
			stroke = stroke,
			textSize = 12,
			corner = 8,
			layoutOrder = order,
			onClick = cb,
		})
	end

	addBarBtn(fileBar, "Save", fileBtnW, "elevated", "text", true, 2, function()
		self._editor:SetScriptName(nameBox.Text)
		local ok, pathOrErr = self._editor:Save(nameBox.Text)
		self:ShowToast(if ok then ("Saved " .. pathOrErr) else pathOrErr)
	end)
	addBarBtn(fileBar, "Load", fileBtnW, "elevated", "text", true, 3, function()
		local saved = self._editor:ListSaved()
		if #saved == 0 then
			self:ShowToast("No saved scripts")
			return
		end
		local target = nameBox.Text
		local foundMatch = false
		for _, entry in ipairs(saved) do
			if entry.name == target or entry.name == (target .. ".luau") then
				foundMatch = true
				break
			end
		end
		if foundMatch then
			local ok, err = self._editor:Load(target)
			self:ShowToast(if ok then ("Loaded " .. target) else tostring(err))
		else
			self:_showSavedScriptsModal(saved, nameBox)
		end
	end)
	addBarBtn(fileBar, "Undo", fileBtnW, "elevated", "text", true, 4, function()
		if self._editor:Undo() then
			self:ShowToast("Undone")
		else
			self:ShowToast("Nothing to undo")
		end
	end)
	addBarBtn(fileBar, "Copy", fileBtnW, "elevated", "text", true, 5, function()
		self:CopyTextWithFallback(self._editor:GetText(), "script")
	end)
	addBarBtn(fileBar, "Find", fileBtnW, "elevated", "text", true, 6, function()
		self._findVisible = not self._findVisible
		self._findBar.Visible = self._findVisible
		self:_updateEditorCanvasLayout()
	end)

	-- Row 2: AI & Execution controls
	local aiRowTop = bh + 4
	local aiBar = self._theme:CreateFrame(container, {
		name = "EditorAIBar",
		size = UDim2Lib.new(1, 0, 0, bh),
		position = UDim2Lib.new(0, 0, 0, aiRowTop),
		colorKey = "bg",
	})
	self._theme:AddListLayout(aiBar, 4, true)

	addBarBtn(aiBar, "Ask AI", if self._profile.isMobile then 52 else 60, "primaryFill", "primaryText", false, 1, function()
		local sel = self._editor:GetSelectedOrContextFragment()
		self:_runAsyncAction("Analyzing fragment", function()
			local res = self._codeGen:ExplainCode(sel.fragment, self._editor:GetText())
			self:_showAiEditorResult(if sel.isSelection then "Ask AI · Selection" else "Ask AI · Context", res)
		end)
	end)
	addBarBtn(aiBar, "Fix", if self._profile.isMobile then 36 else 42, "elevated", "text", true, 2, function()
		self:_runAsyncAction("Fixing script", function()
			local res = self._codeGen:FixScript(self._editor:GetText())
			self:_showAiEditorResult("Fix suggestion", res)
		end)
	end)
	addBarBtn(aiBar, if self._profile.isMobile then "Opt" else "Optimize", if self._profile.isMobile then 40 else 64, "elevated", "text", true, 3, function()
		self:_runAsyncAction("Optimizing script", function()
			local res = self._codeGen:OptimizeScript(self._editor:GetText())
			self:_showAiEditorResult("Optimization", res)
		end)
	end)
	addBarBtn(aiBar, "Check", if self._profile.isMobile then 46 else 52, "elevated", "textMuted", true, 4, function()
		local okSyn, synErr = self._editor:CheckSyntax()
		self._editorOutput.Text = if okSyn
			then "Syntax check passed"
			else ("Syntax error: " .. tostring(synErr))
		self:ShowToast(if okSyn then "Syntax ok" else "Syntax error")
	end)
	addBarBtn(aiBar, "Run", if self._profile.isMobile then 40 else 46, "elevated", "warning", true, 5, function()
		local execFn = function()
			local res = self._editor:ExecuteManual(true)
			local lines = table.clone(res.output)
			if res.error then
				table.insert(lines, "Error: " .. res.error)
			elseif #lines == 0 then
				table.insert(lines, "Executed with no output")
			end
			self._editorOutput.Text = table.concat(lines, "\n")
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
	end)

	-- Collapsible Find/Replace Bar (reclaims space when hidden)
	local findTop = aiRowTop + bh + 4
	local findBar = self._theme:CreateFrame(container, {
		name = "FindReplaceBar",
		size = UDim2Lib.new(1, 0, 0, bh),
		position = UDim2Lib.new(0, 0, 0, findTop),
		colorKey = "surface",
		corner = 6,
		stroke = true,
	})
	findBar.Visible = false
	self._findBar = findBar
	self._theme:AddListLayout(findBar, 4, true)
	self._theme:AddPadding(findBar, 4, 2)

	local findBox = self._theme:CreateTextBox(findBar, {
		placeholder = "Find",
		size = UDim2Lib.new(0.28, 0, 1, 0),
		layoutOrder = 1,
	})
	local replaceBox = self._theme:CreateTextBox(findBar, {
		placeholder = "Replace",
		size = UDim2Lib.new(0.28, 0, 1, 0),
		layoutOrder = 2,
	})
	local matchLabel = self._theme:CreateLabel(findBar, {
		text = "0/0",
		size = UDim2Lib.new(0, 40, 1, 0),
		textSize = 12,
		font = EnumLib.Font.Code,
		colorKey = "textMuted",
		alignX = EnumLib.TextXAlignment.Center,
		layoutOrder = 3,
	})

	local function refreshFind()
		self._findQuery = findBox.Text
		self._findMatches = self._editor:FindMatches(self._findQuery, self._findCaseSensitive)
		self._findIndex = if #self._findMatches > 0 then 1 else 0
		matchLabel.Text = string.format("%d/%d", self._findIndex, #self._findMatches)
	end
	self:_trackConn(findBox:GetPropertyChangedSignal("Text"):Connect(refreshFind))

	self._theme:CreateButton(findBar, {
		text = "Next",
		size = UDim2Lib.new(0, 44, 1, 0),
		layoutOrder = 4,
		onClick = function()
			if #self._findMatches == 0 then
				refreshFind()
				return
			end
			self._findIndex = (self._findIndex % #self._findMatches) + 1
			matchLabel.Text = string.format("%d/%d", self._findIndex, #self._findMatches)
		end,
	})
	self._theme:CreateButton(findBar, {
		text = "Repl",
		size = UDim2Lib.new(0, 44, 1, 0),
		layoutOrder = 5,
		onClick = function()
			if self._findIndex >= 1 and self._findMatches[self._findIndex] then
				self._editor:ReplaceMatch(self._findMatches[self._findIndex], replaceBox.Text)
				refreshFind()
			end
		end,
	})
	self._theme:CreateButton(findBar, {
		text = "All",
		size = UDim2Lib.new(0, 36, 1, 0),
		layoutOrder = 6,
		onClick = function()
			local count = self._editor:ReplaceAll(findBox.Text, replaceBox.Text, self._findCaseSensitive)
			self:ShowToast(string.format("Replaced %d", count))
			refreshFind()
		end,
	})

	-- Code Editor Canvas (dynamic vertical space, zero dead empty band)
	local editorBox = self._theme:CreateScrollingFrame(container, {
		name = "EditorCanvas",
		size = UDim2Lib.new(1, 0, 1, -(findTop + 72)),
		position = UDim2Lib.new(0, 0, 0, findTop),
		colorKey = "deepest",
		transparency = 0,
	})
	self._theme:AddCorner(editorBox, 12)
	self._theme:AddStroke(editorBox)
	self._editorBox = editorBox
	self._editorFindTop = findTop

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

	-- Bottom AI Generate prompt + Output console (64px)
	local bottomWrap = self._theme:CreateFrame(container, {
		size = UDim2Lib.new(1, 0, 0, 64),
		position = UDim2Lib.new(0, 0, 1, -64),
		colorKey = "surface",
		corner = 12,
		stroke = true,
	})
	self._theme:AddPadding(bottomWrap, 8, 4)

	local genPrompt = self._theme:CreateTextBox(bottomWrap, {
		placeholder = "Describe Luau script to generate",
		size = UDim2Lib.new(1, -92, 0, 28),
	})
	self._theme:CreateButton(bottomWrap, {
		text = "Generate",
		size = UDim2Lib.new(0, 84, 0, 28),
		position = UDim2Lib.new(1, -84, 0, 0),
		colorKey = "primaryFill",
		textColorKey = "primaryText",
		stroke = false,
		onClick = function()
			if string.gsub(genPrompt.Text, "%s+", "") == "" then
				return
			end
			local desc = genPrompt.Text
			self:_runAsyncAction("Generating script", function()
				local res = self._codeGen:GenerateScript(desc, self._attachPlaceInChat)
				self:_showAiEditorResult("Generated script", res)
			end)
		end,
	})

	self._editorOutput = self._theme:CreateLabel(bottomWrap, {
		text = "Output: ready",
		size = UDim2Lib.new(1, 0, 0, 24),
		position = UDim2Lib.new(0, 0, 0, 32),
		textSize = 12,
		font = EnumLib.Font.Code,
		colorKey = "textDim",
		wrapped = true,
	})

	self:_updateEditorCanvasLayout()
	return container
end

function UIController:_updateEditorCanvasLayout()
	if not self._editorBox then
		return
	end
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local bh = self._profile.buttonHeight
	local top = self._editorFindTop + (if self._findVisible then (bh + 4) else 0)
	local bottomReserve = 64 + 8
	self._editorBox.Position = UDim2Lib.new(0, 0, 0, top)
	self._editorBox.Size = UDim2Lib.new(1, 0, 1, -(top + bottomReserve))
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

function UIController:_showSavedScriptsModal(savedList: { any }, nameBox: any)
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local EnumLib = self._compat:GetEnum()
	local modal = self._theme:CreateFrame(self._window, {
		name = "SavedScriptsModal",
		size = UDim2Lib.new(0.76, 0, 0.68, 0),
		position = UDim2Lib.new(0.12, 0, 0.16, 0),
		colorKey = "surface",
		corner = 14,
		stroke = true,
	})
	modal.ZIndex = 55
	self._theme:AddPadding(modal, 12, 12)
	self._theme:CreateLabel(modal, {
		text = "Saved scripts",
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

	local listScroll = self._theme:CreateScrollingFrame(modal, {
		size = UDim2Lib.new(1, 0, 1, -36),
		position = UDim2Lib.new(0, 0, 0, 36),
	})
	self._theme:AddListLayout(listScroll, 4, false)

	for idx, entry in ipairs(savedList) do
		local row = self._theme:CreateFrame(listScroll, {
			size = UDim2Lib.new(1, 0, 0, 32),
			colorKey = "elevated",
			corner = 6,
			layoutOrder = idx,
		})
		self._theme:AddPadding(row, 8, 4)
		self._theme:CreateLabel(row, {
			text = entry.name,
			size = UDim2Lib.new(1, -68, 1, 0),
			textSize = 12,
			font = EnumLib.Font.Code,
		})
		self._theme:CreateButton(row, {
			text = "Open",
			size = UDim2Lib.new(0, 60, 0, 24),
			position = UDim2Lib.new(1, -60, 0, 0),
			colorKey = "primaryFill",
			textColorKey = "primaryText",
			stroke = false,
			textSize = 12,
			corner = 4,
			onClick = function()
				local ok, err = self._editor:Load(entry.name)
				if ok then
					nameBox.Text = entry.name
					self:ShowToast("Loaded " .. entry.name)
				else
					self:ShowToast(tostring(err))
				end
				modal:Destroy()
			end,
		})
	end
end

function UIController:_showAiEditorResult(title: string, res: any)
	if not res or not res.ok or not res.text then
		local errStr = tostring((res and res.error) or "AI request failed")
		self._editorOutput.Text = "Error: " .. errStr
		self:ShowToast(errStr)
		return
	end
	local blocks = self._codeGen.ExtractCodeBlocks(res.text)
	if #blocks > 0 then
		self._history:AddMessage("model", string.format("### %s\n\n%s", title, res.text), { model = res.model })
		self:SwitchTab("AI Chat")
		self:ShowToast("Response ready in AI Chat")
	else
		self:_showModalText(title, res.text)
	end
end

-- ==================== TAB 4: SETTINGS ====================
function UIController:_buildSettingsTab(parent: any): any
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local EnumLib = self._compat:GetEnum()
	local bh = self._profile.buttonHeight
	local rowH = self._profile.rowHeight

	local scroll = self._theme:CreateScrollingFrame(parent, {
		name = "SettingsPage",
		colorKey = "bg",
		transparency = 0,
	})
	self._theme:AddPadding(scroll, 12, 12)
	self._theme:AddListLayout(scroll, 8, false)

	local order = 1
	self._theme:CreateLabel(scroll, {
		text = "Gemini API",
		size = UDim2Lib.new(1, 0, 0, 24),
		font = EnumLib.Font.GothamMedium,
		textSize = 14,
		layoutOrder = order,
	})
	order += 1

	local keyRow = self._theme:CreateFrame(scroll, {
		size = UDim2Lib.new(1, 0, 0, bh),
		colorKey = "bg",
		layoutOrder = order,
	})
	order += 1
	local keyBox = self._theme:CreateTextBox(keyRow, {
		placeholder = "Paste Gemini API key",
		text = "",
		size = UDim2Lib.new(1, -148, 1, 0),
		font = EnumLib.Font.Code,
	})
	self._theme:CreateButton(keyRow, {
		text = "Save",
		size = UDim2Lib.new(0, 68, 1, 0),
		position = UDim2Lib.new(1, -140, 0, 0),
		colorKey = "primaryFill",
		textColorKey = "primaryText",
		stroke = false,
		onClick = function()
			if keyBox.Text ~= "" then
				self._settings:Set("apiKey", keyBox.Text)
				keyBox.Text = ""
				self._keyStatusLabel.Text = "Key: " .. self._settings:GetMaskedApiKey()
				self:ShowToast("API key saved")
			end
		end,
	})
	self._theme:CreateButton(keyRow, {
		text = "Clear",
		size = UDim2Lib.new(0, 68, 1, 0),
		position = UDim2Lib.new(1, -68, 0, 0),
		colorKey = "elevated",
		textColorKey = "danger",
		onClick = function()
			self._settings:Set("apiKey", "")
			self._keyStatusLabel.Text = "Key: " .. self._settings:GetMaskedApiKey()
			self:ShowToast("API key cleared")
		end,
	})

	self._keyStatusLabel = self._theme:CreateLabel(scroll, {
		text = "Key: " .. self._settings:GetMaskedApiKey(),
		size = UDim2Lib.new(1, 0, 0, 20),
		textSize = 12,
		font = EnumLib.Font.Code,
		colorKey = "textDim",
		layoutOrder = order,
	})
	order += 1

	-- Model section
	self._theme:CreateLabel(scroll, {
		text = "Model",
		size = UDim2Lib.new(1, 0, 0, 24),
		font = EnumLib.Font.GothamMedium,
		textSize = 14,
		layoutOrder = order,
	})
	order += 1

	local modelBar = self._theme:CreateFrame(scroll, {
		size = UDim2Lib.new(1, 0, 0, bh),
		colorKey = "bg",
		layoutOrder = order,
	})
	order += 1
	self._theme:AddListLayout(modelBar, 4, true)

	local customModelBox = self._theme:CreateTextBox(modelBar, {
		text = self._settings:Get("model"),
		placeholder = "gemini-3.8-flash",
		size = UDim2Lib.new(1, -172, 1, 0),
		font = EnumLib.Font.Code,
		layoutOrder = 1,
	})
	self._customModelBox = customModelBox

	self._theme:CreateButton(modelBar, {
		text = "Apply",
		size = UDim2Lib.new(0, 68, 1, 0),
		colorKey = "primaryFill",
		textColorKey = "primaryText",
		stroke = false,
		layoutOrder = 2,
		onClick = function()
			self._settings:Set("model", customModelBox.Text)
			self:ShowToast("Model: " .. self._settings:Get("model"))
		end,
	})
	self._theme:CreateButton(modelBar, {
		text = "Fetch list",
		size = UDim2Lib.new(0, 96, 1, 0),
		layoutOrder = 3,
		onClick = function()
			self:_runAsyncAction("Fetching models", function()
				local ok, list, err = self._gemini:ListModels()
				if ok then
					self:ShowToast(string.format("Loaded %d models", #list))
				else
					self:ShowToast(tostring(err))
				end
			end)
		end,
	})

	local modelListContainer = self._theme:CreateFrame(scroll, {
		name = "ModelList",
		size = UDim2Lib.new(1, 0, 0, 0),
		colorKey = "surface",
		corner = 12,
		stroke = true,
		layoutOrder = order,
	})
	order += 1
	modelListContainer.AutomaticSize = EnumLib.AutomaticSize.Y
	self._theme:AddPadding(modelListContainer, 4, 4)
	self._theme:AddListLayout(modelListContainer, 4, false)
	self._modelListContainer = modelListContainer
	self:_renderModelList()

	-- Generation & Context parameters
	self._theme:CreateLabel(scroll, {
		text = "Generation and context",
		size = UDim2Lib.new(1, 0, 0, 24),
		font = EnumLib.Font.GothamMedium,
		textSize = 14,
		layoutOrder = order,
	})
	order += 1

	local function addNumericSetting(label: string, key: string)
		local row = self._theme:CreateFrame(scroll, {
			size = UDim2Lib.new(1, 0, 0, rowH + 4),
			colorKey = "surface",
			corner = 6,
			stroke = true,
			layoutOrder = order,
		})
		order += 1
		self._theme:AddPadding(row, 8, 4)
		self._theme:CreateLabel(row, {
			text = label,
			size = UDim2Lib.new(0.64, 0, 1, 0),
			colorKey = "textMuted",
		})
		local box = self._theme:CreateTextBox(row, {
			text = tostring(self._settings:Get(key)),
			size = UDim2Lib.new(0.36, 0, 1, 0),
			position = UDim2Lib.new(0.64, 0, 0, 0),
			font = EnumLib.Font.Code,
		})
		self:_trackConn(box.FocusLost:Connect(function()
			local num = tonumber(box.Text)
			if num then
				self._settings:Set(key, num)
			end
			box.Text = tostring(self._settings:Get(key))
		end))
	end

	local function addToggleSetting(label: string, key: string)
		local row = self._theme:CreateFrame(scroll, {
			size = UDim2Lib.new(1, 0, 0, rowH + 4),
			colorKey = "surface",
			corner = 6,
			stroke = true,
			layoutOrder = order,
		})
		order += 1
		self._theme:AddPadding(row, 8, 4)
		self._theme:CreateLabel(row, {
			text = label,
			size = UDim2Lib.new(1, -80, 1, 0),
			colorKey = "textMuted",
		})
		local active = self._settings:Get(key) == true
		local tbtn: any
		tbtn = self._theme:CreateButton(row, {
			text = if active then "Enabled" else "Off",
			size = UDim2Lib.new(0, 72, 1, 0),
			position = UDim2Lib.new(1, -72, 0, 0),
			colorKey = "elevated",
			textColorKey = if active then "success" else "textDim",
			corner = 4,
			onClick = function()
				local nextVal = not (self._settings:Get(key) == true)
				self._settings:Set(key, nextVal)
				tbtn.Text = if nextVal then "Enabled" else "Off"
				tbtn.TextColor3 = self._theme:Color(if nextVal then "success" else "textDim")
			end,
		})
	end

	addNumericSetting("Temperature (0.0 - 2.0)", "temperature")
	addNumericSetting("Max output tokens (256 - 32768)", "maxOutputTokens")
	addNumericSetting("Context budget (chars)", "maxContextChars")
	addNumericSetting("Max tree depth", "maxTreeDepth")
	addToggleSetting("Include client script sources", "includeScriptSources")
	addToggleSetting("Auto-switch model on 503 overload", "autoFallbackOnOverload")
	addToggleSetting("Confirm before running code", "confirmBeforeRun")

	-- Diagnostics
	self._theme:CreateLabel(scroll, {
		text = "Executor diagnostics",
		size = UDim2Lib.new(1, 0, 0, 24),
		font = EnumLib.Font.GothamMedium,
		textSize = 14,
		layoutOrder = order,
	})
	order += 1

	local diagBox = self._theme:CreateFrame(scroll, {
		size = UDim2Lib.new(1, 0, 0, 0),
		colorKey = "deepest",
		corner = 12,
		stroke = true,
		layoutOrder = order,
	})
	diagBox.AutomaticSize = EnumLib.AutomaticSize.Y
	self._theme:AddPadding(diagBox, 12, 8)
	local diagLbl = self._theme:CreateLabel(diagBox, {
		text = self._compat:GetCapabilitiesSummary() .. "\n- guiMount: " .. tostring(self._mountMethod),
		size = UDim2Lib.new(1, 0, 0, 0),
		textSize = 12,
		font = EnumLib.Font.Code,
		colorKey = "textMuted",
		wrapped = true,
	})
	diagLbl.AutomaticSize = EnumLib.AutomaticSize.Y

	return scroll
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

	-- Merge any custom model at top if not already listed
	local displayModels = table.clone(models)
	if activeModel and activeModel ~= "" and not table.find(displayModels, activeModel) then
		table.insert(displayModels, 1, activeModel)
	end

	local maxShown = math.min(#displayModels, 16)
	for i = 1, maxShown do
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

		local desc = if self._settings.MODEL_DESCRIPTIONS then self._settings.MODEL_DESCRIPTIONS[modelName] else nil
		local btn = self._theme:CreateButton(row, {
			text = modelName,
			size = UDim2Lib.new(if desc and not self._profile.isMobile then 0.45 else 1, -16, 1, 0),
			position = UDim2Lib.new(0, 14, 0, 0),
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

		if desc and not self._profile.isMobile then
			self._theme:CreateLabel(row, {
				text = desc,
				size = UDim2Lib.new(0.55, 0, 1, 0),
				position = UDim2Lib.new(0.45, 0, 0, 0),
				textSize = 12,
				colorKey = "textDim",
				alignX = EnumLib.TextXAlignment.Right,
			})
		end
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

	if self._screenGui then
		pcall(function()
			self._screenGui:Destroy()
		end)
		self._screenGui = nil
	end
end

return UIController
