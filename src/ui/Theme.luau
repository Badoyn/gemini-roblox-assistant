--!strict
-- Theme: Dark IDE palette, responsive Desktop/Mobile layout profiles, Tween animations,
-- and reusable Roblox UI component factories.

export type LayoutProfile = {
	isMobile: boolean,
	windowWidth: number,
	windowHeight: number,
	buttonHeight: number,
	fontSize: number,
	codeFontSize: number,
	headerHeight: number,
	tabBarHeight: number,
	padding: number,
}

local Theme = {}
Theme.__index = Theme

Theme.Palette = {
	bg = { 13, 17, 23 },
	surface = { 22, 27, 34 },
	elevated = { 28, 33, 40 },
	hover = { 33, 38, 45 },
	border = { 48, 54, 61 },
	text = { 230, 237, 243 },
	textMuted = { 139, 148, 158 },
	textDim = { 110, 118, 129 },
	accent = { 47, 129, 247 },
	accentHover = { 56, 139, 253 },
	success = { 63, 185, 80 },
	warning = { 210, 153, 34 },
	danger = { 248, 81, 73 },
	codeBg = { 10, 14, 20 },
	userBubble = { 26, 41, 66 },
	aiBubble = { 22, 27, 34 },
}

function Theme.new(compat: any)
	local self = setmetatable({}, Theme)
	self._compat = compat
	self._Color3 = compat:GetGlobal("Color3")
	self._UDim2 = compat:GetGlobal("UDim2")
	self._UDim = compat:GetGlobal("UDim")
	self._Vector2 = compat:GetGlobal("Vector2")
	self._Enum = compat:GetGlobal("Enum")
	self._TweenInfo = compat:GetGlobal("TweenInfo")
	self._TweenService = compat:GetService("TweenService")
	return self
end

function Theme:Color(key: string): any
	local rgb = Theme.Palette[key] or Theme.Palette.bg
	return self._Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

function Theme:GetLayoutProfile(viewportX: number, viewportY: number, touchEnabled: boolean, uiScale: number?): LayoutProfile
	local scale = uiScale or 1.0
	local isMobile = (viewportX < 760) or (touchEnabled and viewportX < 920)
	local winW = if isMobile then math.floor(math.max(300, viewportX * 0.94)) else math.floor(math.min(960 * scale, viewportX * 0.88))
	local winH = if isMobile then math.floor(math.max(360, viewportY * 0.84)) else math.floor(math.min(640 * scale, viewportY * 0.86))

	return {
		isMobile = isMobile,
		windowWidth = winW,
		windowHeight = winH,
		buttonHeight = if isMobile then 36 else 28,
		fontSize = if isMobile then 14 else 13,
		codeFontSize = if isMobile then 13 else 13,
		headerHeight = if isMobile then 42 else 38,
		tabBarHeight = if isMobile then 38 else 34,
		padding = if isMobile then 8 else 10,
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
		local info = self._TweenInfo.new(duration, self._Enum.EasingStyle.Quad, self._Enum.EasingDirection.Out)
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
	c.CornerRadius = self._UDim.new(0, radius or 6)
	return c
end

function Theme:AddStroke(parent: any, colorKey: string?, thickness: number?)
	local s = self._compat:NewInstance("UIStroke", parent)
	s.Color = self:Color(colorKey or "border")
	s.Thickness = thickness or 1
	pcall(function()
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

export type FrameProps = {
	name: string?,
	size: any?,
	position: any?,
	colorKey: string?,
	corner: number?,
	stroke: boolean?,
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
		self:AddStroke(f)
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
	btn.Size = props.size or self._UDim2.new(0, 90, 0, 28)
	btn.Position = props.position or self._UDim2.new(0, 0, 0, 0)
	btn.BackgroundColor3 = self:Color(props.colorKey or "elevated")
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = true
	btn.Text = props.text
	btn.TextSize = props.textSize or 12
	btn.TextColor3 = self:Color(props.textColorKey or "text")
	btn.Font = self._Enum.Font.GothamMedium
	if props.layoutOrder then
		btn.LayoutOrder = props.layoutOrder
	end
	self:AddCorner(btn, props.corner or 5)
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
	box.Size = props.size or self._UDim2.new(1, 0, 0, 30)
	box.Position = props.position or self._UDim2.new(0, 0, 0, 0)
	box.BackgroundColor3 = self:Color(props.colorKey or "codeBg")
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
	self:AddCorner(box, 5)
	self:AddStroke(box)
	self:AddPadding(box, 8, 5)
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
	sf.ScrollBarThickness = 5
	sf.ScrollBarImageColor3 = self:Color("border")
	sf.AutomaticCanvasSize = self._Enum.AutomaticSize.Y
	sf.CanvasSize = self._UDim2.new(0, 0, 0, 0)
	return sf
end

return Theme
