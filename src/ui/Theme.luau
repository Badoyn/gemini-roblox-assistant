--!strict
-- Theme: WindUI Dark color tokens (#101010 / #18181b / #2A2A2C / #0091FF / #33C759),
-- 4px grid spacing, rounded WindUI proportions, Tween animations, and UI element factories.

export type LayoutProfile = {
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

export type FrameProps = {
	name: string?,
	size: any?,
	position: any?,
	colorKey: string?,
	corner: number?,
	stroke: boolean?,
	strokeColorKey: string?,
	layoutOrder: number?,
}

export type LabelProps = {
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

export type ButtonProps = {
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

export type TextBoxProps = {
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

export type ScrollProps = {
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
