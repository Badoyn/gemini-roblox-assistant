--!strict
-- MarkdownRenderer: Parses Gemini Markdown responses into structured blocks and renders them
-- into native Roblox RichText labels and interactive Code Block cards (Copy / To Editor).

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
	-- First protect inline code spans so asterisks inside code aren't treated as bold/italic
	local tokens: { [string]: string } = {}
	local placeholderIdx = 0

	local withCodePlaceholders = string.gsub(raw, "`([^`]+)`", function(codeText: string): string
		placeholderIdx += 1
		local key = string.format("\1CODE%d\2", placeholderIdx)
		tokens[key] = string.format('<font face="Code" color="#79C0FF">%s</font>', escapeXml(codeText))
		return key
	end)

	local escaped = escapeXml(withCodePlaceholders)
	-- Bold **...**
	escaped = string.gsub(escaped, "%*%*(.-)%*%*", "<b>%1</b>")
	-- Italic *...*
	escaped = string.gsub(escaped, "%*([^%*]+)%*", "<i>%1</i>")

	-- Restore inline code spans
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
			local hSize = if block.level == 1 then (baseSize + 4) elseif block.level == 2 then (baseSize + 2) else (baseSize + 1)
			local lbl = theme:CreateLabel(parent, {
				name = "Heading_" .. idx,
				text = "<b>" .. MarkdownRenderer.FormatInlineRichText(block.text) .. "</b>",
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = hSize,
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
				corner = 4,
				stroke = true,
				layoutOrder = idx,
			})
			qFrame.AutomaticSize = EnumLib.AutomaticSize.Y
			theme:AddPadding(qFrame, 8, 5)
			local lbl = theme:CreateLabel(qFrame, {
				text = "<i>" .. MarkdownRenderer.FormatInlineRichText(block.text) .. "</i>",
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
				colorKey = "codeBg",
				corner = 6,
				stroke = true,
				layoutOrder = idx,
			})
			card.AutomaticSize = EnumLib.AutomaticSize.Y
			theme:AddListLayout(card, 0, false)

			local header = theme:CreateFrame(card, {
				name = "CodeHeader",
				size = UDim2Lib.new(1, 0, 0, 26),
				colorKey = "elevated",
				corner = 0,
				stroke = false,
				layoutOrder = 1,
			})
			theme:AddPadding(header, 8, 2)
			theme:CreateLabel(header, {
				text = string.upper(block.language or "luau"),
				size = UDim2Lib.new(0.4, 0, 1, 0),
				textSize = 11,
				colorKey = "textMuted",
			})

			local actionBar = theme:CreateFrame(header, {
				size = UDim2Lib.new(0.6, 0, 1, 0),
				position = UDim2Lib.new(0.4, 0, 0, 0),
				colorKey = "elevated",
			})
			actionBar.BackgroundTransparency = 1
			local hl = theme:AddListLayout(actionBar, 6, true)
			hl.HorizontalAlignment = EnumLib.HorizontalAlignment.Right

			theme:CreateButton(actionBar, {
				text = "Copy",
				size = UDim2Lib.new(0, 52, 0, 20),
				textSize = 11,
				colorKey = "hover",
				layoutOrder = 1,
				onClick = function()
					if opts.onCopy then
						opts.onCopy(block.text)
					end
				end,
			})

			theme:CreateButton(actionBar, {
				text = "To Editor",
				size = UDim2Lib.new(0, 74, 0, 20),
				textSize = 11,
				colorKey = "accent",
				layoutOrder = 2,
				onClick = function()
					if opts.onInsertToEditor then
						opts.onInsertToEditor(block.text)
					end
				end,
			})

			local bodyWrap = theme:CreateFrame(card, {
				size = UDim2Lib.new(1, 0, 0, 0),
				colorKey = "codeBg",
				layoutOrder = 2,
			})
			bodyWrap.AutomaticSize = EnumLib.AutomaticSize.Y
			bodyWrap.BackgroundTransparency = 1
			theme:AddPadding(bodyWrap, 8, 6)

			local renderedCode = if self._highlighter and (block.language == "lua" or block.language == "luau" or block.language == "")
				then self._highlighter(block.text)
				else escapeXml(block.text)

			local codeLbl = theme:CreateLabel(bodyWrap, {
				text = renderedCode,
				size = UDim2Lib.new(1, 0, 0, 0),
				textSize = math.max(12, baseSize - 1),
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
