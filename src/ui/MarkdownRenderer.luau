--!strict
-- MarkdownRenderer: Parses Gemini Markdown responses into structured blocks and renders them
-- with unslopped 4px spacing, nested radii, quiet mono headers, and interactive code actions.

export type MarkdownBlock = {
	kind: "heading" | "paragraph" | "bullet" | "quote" | "codeblock",
	text: string,
	level: number?,
	language: string?,
}

local MarkdownRenderer = {}
MarkdownRenderer.__index = MarkdownRenderer

local function escapeXml(s: string): string
	local out = string.gsub(s, "&", "&amp;")
	out = string.gsub(out, "<", "&lt;")
	out = string.gsub(out, ">", "&gt;")
	return out
end

function MarkdownRenderer.FormatInlineRichText(raw: string): string
	local tokens: { [string]: string } = {}
	local placeholderIdx = 0

	local withCodePlaceholders = string.gsub(raw, "`([^`]+)`", function(codeText: string): string
		placeholderIdx += 1
		local key = string.format("\1CODE%d\2", placeholderIdx)
		tokens[key] = string.format('<font face="Code" color="#93C5FD">%s</font>', escapeXml(codeText))
		return key
	end)

	local escaped = escapeXml(withCodePlaceholders)
	escaped = string.gsub(escaped, "%*%*(.-)%*%*", "<b>%1</b>")
	-- Avoid italic emphasis per typography pass; keep emphasis clean
	escaped = string.gsub(escaped, "%*([^%*]+)%*", "%1")

	local restored = string.gsub(escaped, "\1CODE%d+\2", function(key: string): string
		return tokens[key] or key
	end)
	return restored
end

function MarkdownRenderer.ParseBlocks(markdown: string): { MarkdownBlock }
	if type(markdown) ~= "string" or markdown == "" then
		return {}
	end
	local normalized = string.gsub(markdown, "\r\n", "\n")
	local lines = string.split(normalized, "\n")
	local blocks = {} :: { MarkdownBlock }

	local inCode = false
	local codeLang = "luau"
	local codeLines = {} :: { string }
	local paraLines = {} :: { string }

	local function flushPara()
		if #paraLines > 0 then
			table.insert(blocks, {
				kind = "paragraph",
				text = table.concat(paraLines, "\n"),
			})
			table.clear(paraLines)
		end
	end

	for _, line in ipairs(lines) do
		local fenceLang = string.match(line, "^%s*```([%w_%-]*)%s*$")
		if fenceLang ~= nil then
			flushPara()
			if not inCode then
				inCode = true
				codeLang = if fenceLang ~= "" then fenceLang else "luau"
				codeLines = {}
			else
				table.insert(blocks, {
					kind = "codeblock",
					text = table.concat(codeLines, "\n"),
					language = codeLang,
				})
				inCode = false
			end
		elseif inCode then
			table.insert(codeLines, line)
		else
			local trimmed = string.gsub(line, "^%s*(.-)%s*$", "%1")
			if trimmed == "" then
				flushPara()
			else
				local hashes, headingText = string.match(trimmed, "^(#+)%s+(.+)$")
				local bulletText = string.match(trimmed, "^[%-%*]%s+(.+)$") or string.match(trimmed, "^%d+%.%s+(.+)$")
				local quoteText = string.match(trimmed, "^>%s*(.+)$")

				if hashes and headingText then
					flushPara()
					table.insert(blocks, {
						kind = "heading",
						text = headingText,
						level = math.min(#hashes, 3),
					})
				elseif bulletText then
					flushPara()
					table.insert(blocks, {
						kind = "bullet",
						text = bulletText,
					})
				elseif quoteText then
					flushPara()
					table.insert(blocks, {
						kind = "quote",
						text = quoteText,
					})
				else
					table.insert(paraLines, line)
				end
			end
		end
	end

	flushPara()
	if inCode and #codeLines > 0 then
		table.insert(blocks, {
			kind = "codeblock",
			text = table.concat(codeLines, "\n"),
			language = codeLang,
		})
	end

	return blocks
end

function MarkdownRenderer.new(theme: any, compat: any, highlighter: ((string) -> string)?)
	local self = setmetatable({}, MarkdownRenderer)
	self._theme = theme
	self._compat = compat
	self._highlighter = highlighter
	return self
end

function MarkdownRenderer:RenderInto(parent: any, markdown: string, callbacks: {
	onCopy: ((string) -> ())?,
	onInsertToEditor: ((string) -> ())?,
	textSize: number?,
}?)
	local opts: { onCopy: ((string) -> ())?, onInsertToEditor: ((string) -> ())?, textSize: number? } = (callbacks or {}) :: any
	local baseSize: number = opts.textSize or 13
	local blocks = MarkdownRenderer.ParseBlocks(markdown)
	local EnumLib = self._compat:GetEnum()
	local UDim2Lib = self._compat:GetGlobal("UDim2")
	local theme: any = self._theme

	for idx, block in ipairs(blocks) do
		if block.kind == "heading" then
			local hSize = if block.level == 1 then (baseSize + 3) elseif block.level == 2 then (baseSize + 2) else (baseSize + 1)
			local lbl = theme:CreateLabel(parent, {
				name = "Heading_" .. idx,
				text = MarkdownRenderer.FormatInlineRichText(block.text),
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = hSize,
				font = EnumLib.Font.GothamMedium,
				colorKey = "text",
				wrapped = true,
				richText = true,
				layoutOrder = idx,
			})
			lbl.AutomaticSize = EnumLib.AutomaticSize.Y
		elseif block.kind == "bullet" then
			local lbl = theme:CreateLabel(parent, {
				name = "Bullet_" .. idx,
				text = "•  " .. MarkdownRenderer.FormatInlineRichText(block.text),
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = baseSize,
				colorKey = "text",
				wrapped = true,
				richText = true,
				layoutOrder = idx,
			})
			lbl.AutomaticSize = EnumLib.AutomaticSize.Y
		elseif block.kind == "quote" then
			local qFrame = theme:CreateFrame(parent, {
				name = "Quote_" .. idx,
				size = UDim2Lib.new(1, 0, 0, 0),
				colorKey = "elevated",
				corner = 8,
				stroke = true,
				layoutOrder = idx,
			})
			qFrame.AutomaticSize = EnumLib.AutomaticSize.Y
			theme:AddPadding(qFrame, 8, 8)
			local lbl = theme:CreateLabel(qFrame, {
				text = MarkdownRenderer.FormatInlineRichText(block.text),
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = baseSize,
				colorKey = "textMuted",
				wrapped = true,
				richText = true,
			})
			lbl.AutomaticSize = EnumLib.AutomaticSize.Y
		elseif block.kind == "codeblock" then
			local card = theme:CreateFrame(parent, {
				name = "CodeBlock_" .. idx,
				size = UDim2Lib.new(1, 0, 0, 0),
				colorKey = "deepest",
				corner = 12,
				stroke = true,
				layoutOrder = idx,
			})
			card.AutomaticSize = EnumLib.AutomaticSize.Y
			card.ClipsDescendants = true
			theme:AddListLayout(card, 0, false)

			local header = theme:CreateFrame(card, {
				name = "CodeHeader",
				size = UDim2Lib.new(1, 0, 0, 32),
				colorKey = "elevated",
				corner = 0,
				stroke = false,
				layoutOrder = 1,
			})
			theme:AddPadding(header, 8, 4)
			theme:CreateLabel(header, {
				text = string.lower(block.language or "luau"),
				size = UDim2Lib.new(0.4, 0, 1, 0),
				textSize = 12,
				font = EnumLib.Font.Code,
				colorKey = "textDim",
			})

			local actionBar = theme:CreateFrame(header, {
				size = UDim2Lib.new(0.6, 0, 1, 0),
				position = UDim2Lib.new(0.4, 0, 0, 0),
				colorKey = "elevated",
			})
			actionBar.BackgroundTransparency = 1
			local hl = theme:AddListLayout(actionBar, 4, true)
			hl.HorizontalAlignment = EnumLib.HorizontalAlignment.Right

			theme:CreateButton(actionBar, {
				text = "Copy",
				size = UDim2Lib.new(0, 52, 0, 24),
				textSize = 12,
				colorKey = "hover",
				corner = 6,
				layoutOrder = 1,
				onClick = function()
					if opts.onCopy then
						opts.onCopy(block.text)
					end
				end,
			})

			theme:CreateButton(actionBar, {
				text = "Insert",
				size = UDim2Lib.new(0, 56, 0, 24),
				textSize = 12,
				colorKey = "primaryFill",
				textColorKey = "primaryText",
				corner = 6,
				stroke = false,
				layoutOrder = 2,
				onClick = function()
					if opts.onInsertToEditor then
						opts.onInsertToEditor(block.text)
					end
				end,
			})

			local bodyWrap = theme:CreateFrame(card, {
				size = UDim2Lib.new(1, 0, 0, 0),
				colorKey = "deepest",
				layoutOrder = 2,
			})
			bodyWrap.AutomaticSize = EnumLib.AutomaticSize.Y
			bodyWrap.BackgroundTransparency = 1
			theme:AddPadding(bodyWrap, 12, 8)

			local renderedCode = if self._highlighter and (block.language == "lua" or block.language == "luau" or block.language == "")
				then self._highlighter(block.text)
				else escapeXml(block.text)

			local codeLbl = theme:CreateLabel(bodyWrap, {
				text = renderedCode,
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = 12,
				font = EnumLib.Font.Code,
				wrapped = true,
				richText = true,
			})
			codeLbl.AutomaticSize = EnumLib.AutomaticSize.Y
		else
			local lbl = theme:CreateLabel(parent, {
				name = "Para_" .. idx,
				text = MarkdownRenderer.FormatInlineRichText(block.text),
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = baseSize,
				colorKey = "text",
				wrapped = true,
				richText = true,
				layoutOrder = idx,
			})
			lbl.AutomaticSize = EnumLib.AutomaticSize.Y
		end
	end
end

return MarkdownRenderer
