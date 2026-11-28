--!nocheck
-- Comprehensive test suite for Gemini AI Roblox Assistant running on real CLI Luau.

local RobloxMock = require("./mocks/RobloxMock")
local CompatibilityLayer = require("../src/core/CompatibilityLayer")
local SettingsManager = require("../src/core/SettingsManager")
local HistoryManager = require("../src/core/HistoryManager")
local GeminiClient = require("../src/ai/GeminiClient")
local ContextAnalyzer = require("../src/ai/ContextAnalyzer")
local CodeGenerator = require("../src/ai/CodeGenerator")
local Explorer = require("../src/features/Explorer")
local ScriptEditor = require("../src/features/ScriptEditor")
local Theme = require("../src/ui/Theme")
local MarkdownRenderer = require("../src/ui/MarkdownRenderer")
local WindUIAdapter = require("../src/ui/WindUIAdapter")
local UIController = require("../src/ui/UIController")
local Entry = require("../src")

local passed = 0
local failed = 0

local function assertTrue(cond, msg)
	if not cond then
		error("Assertion failed: " .. tostring(msg), 2)
	end
end

local function assertEq(actual, expected, msg)
	if actual ~= expected then
		error(string.format("Assertion failed (%s): expected %s, got %s", tostring(msg), tostring(expected), tostring(actual)), 2)
	end
end

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("[PASS] " .. name)
	else
		failed += 1
		print("[FAIL] " .. name .. " -> " .. tostring(err))
	end
end

-- 1. CompatibilityLayer across 3 Executor profiles
test("CompatibilityLayer probes full_unc executor accurately", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	assertEq(compat.ExecutorInfo.name, "MockUNC", "executor name")
	assertTrue(compat.Capabilities.http.available, "http available")
	assertEq(compat.Capabilities.http.provider, "request", "http provider")
	assertTrue(compat.Capabilities.filesystem.available, "fs available")
	assertTrue(compat.Capabilities.decompile.available, "decompile available")
	assertTrue(compat.Capabilities.clipboard.available, "clipboard available")
	assertTrue(compat.Capabilities.loadstring.available, "loadstring available")

	local sg = compat:NewInstance("ScreenGui")
	local _, method = compat:ProtectAndMountGui(sg)
	assertEq(method, "gethui()", "mounts into gethui")
end)

test("CompatibilityLayer probes legacy executor and avoids assuming UNC", function()
	local mock = RobloxMock.BuildEnvironment("legacy")
	local compat = CompatibilityLayer.new(mock.env)
	assertEq(compat.ExecutorInfo.name, "LegacySynMock", "legacy executor name")
	assertEq(compat.Capabilities.http.provider, "syn.request", "syn.request detected")
	assertEq(compat.Capabilities.clipboard.provider, "toclipboard", "toclipboard detected")
	assertTrue(not compat.Capabilities.decompile.available, "decompile absent")

	local sg = compat:NewInstance("ScreenGui")
	local _, method = compat:ProtectAndMountGui(sg)
	assertEq(method, "protectgui+CoreGui", "legacy gui protection fallback")
end)

test("CompatibilityLayer handles restricted executor gracefully", function()
	local mock = RobloxMock.BuildEnvironment("restricted")
	local compat = CompatibilityLayer.new(mock.env)
	assertTrue(not compat.Capabilities.http.available, "no http")
	assertTrue(not compat.Capabilities.filesystem.available, "no fs")
	assertTrue(not compat.Capabilities.clipboard.available, "no clipboard")
	assertTrue(not compat.Capabilities.decompile.available, "no decompile")
	assertTrue(not compat.Capabilities.loadstring.available, "no loadstring")

	local sg = compat:NewInstance("ScreenGui")
	local _, method = compat:ProtectAndMountGui(sg)
	assertEq(method, "PlayerGui", "PlayerGui fallback")

	local okClip = compat:SetClipboard("abc")
	assertTrue(not okClip, "clipboard returns false instead of crashing")
end)

test("CompatibilityLayer pure Luau JSON codec roundtrip", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	local payload = { model = "gemini-2.5-flash", list = { "a", 2, true }, nested = { x = 1.5 } }
	local okEnc, encoded = compat:JsonEncode(payload)
	assertTrue(okEnc, "json encode ok")
	local okDec, decoded = compat:JsonDecode(encoded)
	assertTrue(okDec, "json decode ok")
	assertEq(decoded.model, "gemini-2.5-flash", "model preserved")
	assertEq(decoded.list[1], "a", "array preserved")
	assertEq(decoded.list[3], true, "bool preserved")
	assertEq(decoded.nested.x, 1.5, "nested float preserved")
end)

-- 2. SettingsManager & HistoryManager
test("SettingsManager persistence, clamping, and API key masking", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)

	assertEq(settings:GetMaskedApiKey(), "(not set)", "masked empty key")
	settings:Set("apiKey", "AIzaSyTestSecretKey123456")
	assertEq(settings:Get("model"), "gemini-3.8-flash", "default updated to gemini-3.8-flash")
	assertTrue(table.find(settings:GetAvailableModels(), "gemini-4-hydrogen") ~= nil, "includes gemini-4-hydrogen")
	assertTrue(table.find(settings:GetAvailableModels(), "gemini-4-carbon") ~= nil, "includes gemini-4-carbon")
	assertTrue(settings:HasApiKey(), "has api key")
	assertTrue(not string.find(settings:GetMaskedApiKey(), "TestSecret", 1, true), "key masked")
	assertTrue(not string.find(settings:ExportSafeJson(), "AIzaSyTestSecretKey", 1, true), "safe export redacts key")

	-- Simulate deprecated saved model migrating cleanly on load
	settings:Set("model", "gemini-2.5-flash")
	assertEq(settings:Get("model"), "gemini-3.8-flash", "deprecated gemini-2.5-flash auto-migrated")

	settings:Update({ temperature = 9.0, maxContextChars = 500 })
	assertEq(settings:Get("temperature"), 2.0, "temperature clamped to 2.0")
	assertEq(settings:Get("maxContextChars"), 2000, "context budget clamped to 2000")

	-- Reload from virtual filesystem
	local settings2 = SettingsManager.new(compat)
	assertEq(settings2:Get("apiKey"), "AIzaSyTestSecretKey123456", "reloaded key from FS")
	assertEq(settings2:Get("temperature"), 2.0, "reloaded clamped temp")
end)

test("HistoryManager chat persistence, regenerate pop, and script sanitization", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	local hist = HistoryManager.new(compat)

	hist:AddMessage("user", "Hello Gemini", { contextAttached = true })
	hist:AddMessage("model", "First answer", { model = "gemini-2.5-flash" })
	local contents = hist:ToGeminiContents()
	assertEq(#contents, 2, "two turns converted")

	local popped = hist:PopTrailingModelMessage()
	assertTrue(popped ~= nil and popped.content == "First answer", "popped trailing model turn")
	assertEq(#hist:GetMessages(), 1, "only user turn remains")

	local okSave, savedPath = hist:SaveScript("../../evil/path", "print('safe')")
	assertTrue(okSave, "script saved")
	assertTrue(not string.find(savedPath, "..", 1, true), "path traversal prevented")
	local okLoad, loadedSrc = hist:LoadScript("../../evil/path")
	assertTrue(okLoad and loadedSrc == "print('safe')", "loaded saved script")
end)

-- 3. GeminiClient tests (headers, retries, error redaction, list models)
test("GeminiClient uses x-goog-api-key header, retries 429, and redacts key on errors", function()
	local calls = 0
	local capturedHeaders = nil
	local capturedUrl = nil
	local mock = RobloxMock.BuildEnvironment("full_unc", {
		httpHandler = function(req)
			calls += 1
			capturedHeaders = req.Headers
			capturedUrl = req.Url
			if req.Method == "GET" then
				return {
					Success = true,
					StatusCode = 200,
					Body = '{"models":[{"name":"models/gemini-2.5-flash","supportedGenerationMethods":["generateContent"]},{"name":"models/gemini-2.5-pro","supportedGenerationMethods":["generateContent"]}]}',
				}
			end
			if calls == 1 then
				return { Success = false, StatusCode = 429, StatusMessage = "Too Many Requests", Body = '{"error":{"code":429,"status":"RESOURCE_EXHAUSTED","message":"Rate limit hit for AIzaSySecretKeyLeakCheck999"}}' }
			end
			return {
				Success = true,
				StatusCode = 200,
				Body = '{"candidates":[{"content":{"parts":[{"text":"Generated Luau answer"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":10,"candidatesTokenCount":5,"totalTokenCount":15}}',
			}
		end,
	})
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	settings:Set("apiKey", "AIzaSySecretKeyLeakCheck999")
	local client = GeminiClient.new(compat, settings)

	local res = client:GenerateContent({ { role = "user", parts = { { text = "Hi" } } } })
	assertTrue(res.ok, "succeeded after 429 retry")
	assertEq(calls, 2, "retried once")
	assertEq(res.text, "Generated Luau answer", "parsed candidate text")
	assertEq(res.usage.totalTokens, 15, "parsed token usage")
	assertEq(capturedHeaders["x-goog-api-key"], "AIzaSySecretKeyLeakCheck999", "key passed via header")
	assertTrue(not string.find(capturedUrl, "AIza", 1, true), "key NOT in URL query")

	local okModels, modelList = client:ListModels()
	assertTrue(okModels and #modelList == 2, "listed 2 models")
end)

test("GeminiClient returns honest error when HTTP is unavailable or key missing", function()
	local mock = RobloxMock.BuildEnvironment("restricted")
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	local client = GeminiClient.new(compat, settings)
	local res = client:GenerateContent({ { role = "user", parts = { { text = "Hi" } } } })
	assertTrue(not res.ok, "fails cleanly")
	assertTrue(string.find(res.error, "HTTP requests unavailable", 1, true) ~= nil, "clear http error")
end)

test("GeminiClient auto-recovers once on 404 suggesting replacement model", function()
	local seenUrls = {}
	local mock = RobloxMock.BuildEnvironment("full_unc", {
		httpHandler = function(req)
			table.insert(seenUrls, req.Url)
			if #seenUrls == 1 then
				return {
					Success = false,
					StatusCode = 404,
					StatusMessage = "Not Found",
					Body = '{"error":{"code":404,"status":"NOT_FOUND","message":"This model models/gemini-old-alias is no longer available. Please update your code to use models/gemini-3.8-flash for the latest features."}}',
				}
			end
			return {
				Success = true,
				StatusCode = 200,
				Body = '{"candidates":[{"content":{"parts":[{"text":"Recovered with 3.8"}]},"finishReason":"STOP"}]}',
			}
		end,
	})
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	settings:Set("apiKey", "AIzaSyValidMockKey12345")
	settings:Set("model", "gemini-old-alias")
	local client = GeminiClient.new(compat, settings)

	local res = client:GenerateContent({ { role = "user", parts = { { text = "Hello" } } } })
	assertTrue(res.ok and res.text == "Recovered with 3.8", "auto-recovered from 404 hint")
	assertEq(settings:Get("model"), "gemini-3.8-flash", "persisted suggested replacement model")
	assertEq(#seenUrls, 2, "retried with replacement model")
end)

test("GeminiClient switches to fallback model on persistent 503 overload", function()
	local seenUrls = {}
	local mock = RobloxMock.BuildEnvironment("full_unc", {
		httpHandler = function(req)
			table.insert(seenUrls, req.Url)
			if string.find(req.Url, "gemini-3.8-flash", 1, true) then
				return {
					Success = false,
					StatusCode = 503,
					StatusMessage = "Service Unavailable",
					Body = '{"error":{"code":503,"status":"UNAVAILABLE","message":"Model overloaded"}}',
				}
			end
			return {
				Success = true,
				StatusCode = 200,
				Body = '{"candidates":[{"content":{"parts":[{"text":"Handled by fallback hydrogen"}]},"finishReason":"STOP"}]}',
			}
		end,
	})
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	settings:Set("apiKey", "AIzaSyValidMockKey12345")
	settings:Set("model", "gemini-3.8-flash")
	local client = GeminiClient.new(compat, settings)

	local res = client:GenerateContent({ { role = "user", parts = { { text = "Hello" } } } })
	assertTrue(res.ok and res.text == "Handled by fallback hydrogen", "recovered via fallback model on 503")
	assertEq(res.model, "gemini-4-hydrogen", "reported fallback model used")
	assertEq(res.fallbackFrom, "gemini-3.8-flash", "reported original 503 model")
	assertEq(#seenUrls, 4, "3 attempts on primary + 1 fallback attempt")
end)

-- 4. ContextAnalyzer tests
test("ContextAnalyzer collapses repetitive parts, reads client scripts via decompile, respects server boundary & char budget", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	settings:Set("maxContextChars", 4500)
	local analyzer = ContextAnalyzer.new(compat, settings)

	local result = analyzer:AnalyzePlace()
	assertTrue(#result.summaryText <= 4500, "strictly within character budget")
	assertTrue(result.stats.collapsedGroups >= 1, "collapsed 35 FloorTile Parts")
	assertTrue(string.find(result.summaryText, "Part x35", 1, true) ~= nil, "summary shows collapsed count")
	assertTrue(result.stats.scriptsIncluded >= 2, "included ModuleScript and LocalScript via decompile")
	assertTrue(string.find(result.summaryText, "Server Script source is not replicated", 1, true) ~= nil, "honestly notes server Script boundary")
end)

-- 5. CodeGenerator tests
test("CodeGenerator extracts markdown blocks, checks syntax without execution, and runs AskChat/FixScript", function()
	local mock = RobloxMock.BuildEnvironment("full_unc", {
		httpHandler = function()
			return {
				Success = true,
				StatusCode = 200,
				Body = '{"candidates":[{"content":{"parts":[{"text":"Here is the fix:\\n```luau\\nlocal x = 42\\nprint(x)\\n```"}]},"finishReason":"STOP"}]}',
			}
		end,
	})
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	settings:Set("apiKey", "AIzaSyValidMockKey12345")
	local history = HistoryManager.new(compat)
	local client = GeminiClient.new(compat, settings)
	local analyzer = ContextAnalyzer.new(compat, settings)
	local gen = CodeGenerator.new(compat, settings, history, client, analyzer)

	local chatRes = gen:AskChat("How does CombatAction work?", {
		attachPlaceContext = true,
		focusedInstance = mock.samples.combatRemote,
	})
	assertTrue(chatRes.ok, "AskChat ok")
	local blocks = CodeGenerator.ExtractCodeBlocks(chatRes.text)
	assertEq(#blocks, 1, "extracted 1 code block")
	assertEq(blocks[1].language, "luau", "language tag")

	local okSynGood = gen:ValidateSyntax("local a = 1 + 2\nreturn a")
	local okSynBad, synErr = gen:ValidateSyntax("local a = ")
	assertTrue(okSynGood, "valid Luau passes")
	assertTrue(not okSynBad and synErr ~= nil, "invalid Luau flagged without running")
end)

-- 6. Explorer tests
test("Explorer builds tree, searches by Name/ClassName, inspects properties/attributes, and reacts to ChildAdded", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	local explorer = Explorer.new(compat)

	local initialRows = explorer:GetVisibleRows()
	assertEq(#initialRows, 8, "8 core services shown initially")

	explorer:SetExpanded(mock.services.ReplicatedStorage, true)
	local expandedRows = explorer:GetVisibleRows()
	assertTrue(#expandedRows > 8, "expanded children shown")

	explorer:SetSearchQuery("RemoteEvent")
	local searchRows = explorer:GetVisibleRows()
	assertEq(#searchRows, 1, "found RemoteEvent by ClassName")
	assertEq(searchRows[1].name, "CombatAction", "matched CombatAction")

	local attrs = explorer:GetAttributes(mock.samples.combatRemote)
	assertEq(#attrs, 1, "attribute detected")
	assertEq(attrs[1].key, "CooldownSec", "attribute key")

	local okSet = explorer:SetProperty(mock.samples.combatRemote, "Name", "CombatActionRenamed")
	assertTrue(okSet, "renamed instance safely")
	assertEq(mock.samples.combatRemote.Name, "CombatActionRenamed", "name updated")

	local treeChangedCount = 0
	explorer:OnTreeChanged(function()
		treeChangedCount += 1
	end)
	local newPart = compat:NewInstance("Part", mock.services.Workspace)
	newPart.Name = "DynamicTestPart"
	assertTrue(treeChangedCount >= 1, "real-time ChildAdded triggered refresh")

	explorer:Destroy()
end)

-- 7. ScriptEditor tests
test("ScriptEditor highlights Luau safely, counts lines, finds/replaces, caches selection for Ask AI, and never auto-runs", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local compat = CompatibilityLayer.new(mock.env)
	local history = HistoryManager.new(compat)
	local editor = ScriptEditor.new(compat, history)

	editor:SetText('local x = 10 -- <tag & "quote">\nprint(x)\n', false)
	local highlighted = ScriptEditor.HighlightLuau(editor:GetText())
	assertTrue(string.find(highlighted, "&lt;tag &amp;", 1, true) ~= nil, "XML characters escaped in RichText")
	assertTrue(string.find(highlighted, '<font color="#FF7B72">local</font>', 1, true) ~= nil, "keyword highlighted")

	local nums, lineCount = ScriptEditor.GenerateLineNumbers(editor:GetText())
	assertEq(lineCount, 3, "line count")
	assertEq(nums, "1\n2\n3", "line numbers")

	-- Simulate selection while focused, then focus loss before clicking Ask AI
	editor:UpdateSelection(13, 1, true) -- selects "local x = 10" (1..12)
	editor:UpdateSelection(1, -1, false) -- focus lost resets SelectionStart to -1 and CursorPosition to 1
	local sel = editor:GetSelectedOrContextFragment()
	assertTrue(sel.isSelection, "preserved cached selection")
	assertEq(sel.fragment, "local x = 10", "exact selected substring")

	local matches = editor:FindMatches("x", true)
	assertEq(#matches, 2, "found 2 occurrences of x")
	local replacedCount = editor:ReplaceAll("x", "score", true)
	assertEq(replacedCount, 2, "replaced 2 occurrences")
	assertTrue(editor:Undo(), "undo restores previous text")

	-- Security: ExecuteManual blocks execution if userConfirmed ~= true
	local blocked = editor:ExecuteManual(false)
	assertTrue(not blocked.ok, "blocked unconfirmed execution")
	local ran = editor:ExecuteManual(true)
	assertTrue(ran.ok and ran.output[1] == "10", "confirmed execution captures print output")
end)

-- 8. MarkdownRenderer, UIController & init.luau bootstrap tests (Desktop + Mobile)
test("MarkdownRenderer parses headings, bullets, inline code, and code blocks", function()
	local blocks = MarkdownRenderer.ParseBlocks("# Title\n\nSome **bold** and `code` text.\n- Item 1\n```luau\nprint(1)\n```")
	assertEq(blocks[1].kind, "heading", "heading parsed")
	assertEq(blocks[2].kind, "paragraph", "paragraph parsed")
	assertEq(blocks[3].kind, "bullet", "bullet parsed")
	assertEq(blocks[4].kind, "codeblock", "codeblock parsed")
	assertEq(blocks[4].language, "luau", "codeblock language")
end)

test("UIController + init.luau bootstrap mounts cleanly on Desktop and Mobile and destroys cleanly", function()
	local mockMobile = RobloxMock.BuildEnvironment("full_unc", { mobile = true })
	local handle = Entry.bootstrap({
		preloaded = {
			CompatibilityLayer = function() return CompatibilityLayer end,
			SettingsManager = function() return SettingsManager end,
			HistoryManager = function() return HistoryManager end,
			GeminiClient = function() return GeminiClient end,
			ContextAnalyzer = function() return ContextAnalyzer end,
			CodeGenerator = function() return CodeGenerator end,
			Explorer = function() return Explorer end,
			ScriptEditor = function() return ScriptEditor end,
			Theme = function() return Theme end,
			MarkdownRenderer = function() return MarkdownRenderer end,
			WindUIAdapter = function() return WindUIAdapter end,
			UIController = function() return UIController end,
		},
		customEnv = mockMobile.env,
	})

	assertTrue(handle.UI._profile.isMobile, "detected mobile viewport profile")
	assertTrue(handle.UI._screenGui.Parent == mockMobile.huiContainer, "mounted in gethui")
	handle.UI:SwitchTab("Explorer")
	handle.UI:SwitchTab("Editor")
	handle.UI:SwitchTab("Settings")
	handle.UI:ToggleCollapsed()
	assertTrue(handle.UI._collapsed, "window collapsed")
	handle.Destroy()
	assertEq(#mockMobile.huiContainer:GetChildren(), 0, "ScreenGui destroyed cleanly on teardown")
end)

test("UIController integrates official WindUI API (Window, Tabs, Elements, Dialog, Notify, Destroy)", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local createdTabs = {}
	local selectedIdx = nil
	local notifications = {}
	local dialogs = {}
	local destroyed = false
	local tagTitle = nil

	local function makeContainer(containerFrame)
		local obj = {}
		function obj:Section(cfg) return {} end
		function obj:Space() return {} end
		function obj:Divider() return {} end
		function obj:Button(cfg) return { SetTitle = function() end } end
		function obj:Toggle(cfg) return { Set = function() end } end
		function obj:Slider(cfg) return {} end
		function obj:Input(cfg) return { Set = function() end } end
		function obj:Dropdown(cfg)
			return { Refresh = function() end, Select = function() end }
		end
		function obj:Paragraph(cfg)
			local p = { Title = cfg.Title, Desc = cfg.Desc }
			function p:SetTitle(t) self.Title = t end
			function p:SetDesc(d) self.Desc = d end
			return p
		end
		function obj:Group()
			return makeContainer(containerFrame)
		end
		return obj
	end

	local mockWindUI = {}
	function mockWindUI:Notify(cfg)
		table.insert(notifications, cfg)
	end
	function mockWindUI:CreateWindow(cfg)
		assertEq(cfg.Theme, "Dark", "uses WindUI Dark theme")
		local win = {}
		function win:Tag(tcfg)
			tagTitle = tcfg.Title
			return { SetTitle = function(_, t) tagTitle = t end }
		end
		function win:Tab(tcfg)
			local tabFrame = mock.createInstance("ScrollingFrame", "TabContainer_" .. tcfg.Title)
			local tab = makeContainer(tabFrame)
			tab.Index = #createdTabs + 1
			tab.Title = tcfg.Title
			tab.UIElements = { ContainerFrame = tabFrame }
			table.insert(createdTabs, tab)
			return tab
		end
		function win:SelectTab(idx)
			selectedIdx = idx
		end
		function win:Dialog(dcfg)
			table.insert(dialogs, dcfg)
		end
		function win:Toggle() end
		function win:Destroy()
			destroyed = true
		end
		return win
	end

	mock.env.WindUI = mockWindUI
	local handle = Entry.bootstrap({
		preloaded = {
			CompatibilityLayer = function() return CompatibilityLayer end,
			SettingsManager = function() return SettingsManager end,
			HistoryManager = function() return HistoryManager end,
			GeminiClient = function() return GeminiClient end,
			ContextAnalyzer = function() return ContextAnalyzer end,
			CodeGenerator = function() return CodeGenerator end,
			Explorer = function() return Explorer end,
			ScriptEditor = function() return ScriptEditor end,
			Theme = function() return Theme end,
			MarkdownRenderer = function() return MarkdownRenderer end,
			WindUIAdapter = function() return WindUIAdapter end,
			UIController = function() return UIController end,
		},
		customEnv = mock.env,
	})

	assertTrue(handle.UI._usingWindUI, "activated official WindUI mode")
	assertEq(#createdTabs, 4, "created 4 WindUI tabs")
	assertEq(selectedIdx, 1, "selected initial AI Chat tab by integer index")
	assertTrue(#notifications >= 1, "triggered WindUI:Notify")
	handle.UI:SwitchTab("Settings")
	assertEq(selectedIdx, 4, "SwitchTab calls Window:SelectTab with tab Index")
	handle.Settings:Set("model", "gemini-4-hydrogen")
	assertEq(tagTitle, "gemini-4-hydrogen", "updated WindUI header Tag reactively")
	handle.Destroy()
	assertTrue(destroyed, "called Window:Destroy cleanly")
end)

-- 9. HTTP Direct Execution, Timeout Guard, and Adaptive ThinkingConfig
test("CompatibilityLayer runs HTTP directly by default without nested task.spawn and honors explicit UseTimeoutGuard", function()
	local mock = RobloxMock.BuildEnvironment("full_unc")
	local spawnCalls = 0
	mock.env.task = {
		spawn = function(fn, ...)
			spawnCalls += 1
			-- Intentionally drop child callback to verify direct call ignores task.spawn and guard catches hangs
		end,
		wait = mock.env.task.wait,
	}
	local compat = CompatibilityLayer.new(mock.env)

	-- Default mode must invoke httpFn directly on calling coroutine without task.spawn
	local directResp = compat:HttpRequest({
		Url = "https://example.com/ping",
		Method = "GET",
	})
	assertTrue(directResp.Success, "direct HTTP succeeds even when nested task.spawn would drop coroutine")
	assertEq(spawnCalls, 0, "did not wrap HTTP request in task.spawn by default")

	-- Explicit UseTimeoutGuard = true catches indefinite executor hangs cleanly
	local guardedResp = compat:HttpRequest({
		Url = "https://example.com/hang",
		Method = "GET",
		TimeoutSeconds = 0.2,
		UseTimeoutGuard = true,
	})
	assertTrue(not guardedResp.Success, "guarded request fails on hang")
	assertEq(guardedResp.StatusCode, 408, "returns 408 Request Timeout")
	assertEq(spawnCalls, 1, "spawned guard coroutine once when UseTimeoutGuard = true")
end)

test("SettingsManager defaults to 60s timeout, direct HTTP, fast thinking, and GeminiClient adapts thinkingConfig by model family", function()
	local seenBodies = {}
	local attempts = 0
	local mock = RobloxMock.BuildEnvironment("full_unc", {
		httpHandler = function(req)
			attempts += 1
			local _, body = CompatibilityLayer.new(RobloxMock.BuildEnvironment("full_unc").env):JsonDecode(req.Body)
			table.insert(seenBodies, { url = req.Url, body = body })
			-- Simulate unexpected model endpoint rejecting thinkingConfig with 400 on call 3
			if attempts == 3 then
				return {
					Success = false,
					StatusCode = 400,
					StatusMessage = "Bad Request",
					Body = '{"error":{"code":400,"message":"Unknown name thinkingConfig"}}',
				}
			end
			return {
				Success = true,
				StatusCode = 200,
				Body = '{"candidates":[{"content":{"parts":[{"text":"OK"}]},"finishReason":"STOP"}]}',
			}
		end,
	})
	local compat = CompatibilityLayer.new(mock.env)
	local settings = SettingsManager.new(compat)
	assertEq(settings:Get("requestTimeoutSec"), 60, "default timeout raised to 60s")
	assertEq(settings:Get("useHttpTimeoutGuard"), false, "polling guard disabled by default")
	assertEq(settings:Get("thinkingMode"), "fast", "fast thinking default")

	settings:Set("apiKey", "AIzaSyValidMockKey12345")
	local client = GeminiClient.new(compat, settings)

	-- Gemini 3.8 uses thinkingBudget (1024 in fast mode)
	settings:Set("model", "gemini-3.8-flash")
	local res3 = client:GenerateContent({ { role = "user", parts = { { text = "Hi" } } } })
	assertTrue(res3.ok, "gemini-3.8-flash request ok")
	assertEq(seenBodies[1].body.generationConfig.thinkingConfig.thinkingBudget, 1024, "gemini-3.8 uses fast thinkingBudget")
	assertTrue(seenBodies[1].body.generationConfig.thinkingConfig.thinkingLevel == nil, "gemini-3.8 does not pass thinkingLevel")

	-- Gemini 4 uses thinkingLevel ("low" in fast mode) and NEVER thinkingBudget
	settings:Set("model", "gemini-4-hydrogen")
	local res4 = client:GenerateContent({ { role = "user", parts = { { text = "Hi" } } } })
	assertTrue(res4.ok, "gemini-4-hydrogen request ok")
	assertEq(seenBodies[2].body.generationConfig.thinkingConfig.thinkingLevel, "low", "gemini-4 uses low thinkingLevel")
	assertTrue(seenBodies[2].body.generationConfig.thinkingConfig.thinkingBudget == nil, "gemini-4 does not pass thinkingBudget")

	-- On HTTP 400 rejecting thinkingConfig, strips thinkingConfig and succeeds on retry (call 4)
	local resFallback = client:GenerateContent({ { role = "user", parts = { { text = "Hi" } } } })
	assertTrue(resFallback.ok, "recovered cleanly after 400 thinkingConfig rejection")
	assertEq(#seenBodies, 4, "retried without thinkingConfig")
	assertTrue(seenBodies[4].body.generationConfig.thinkingConfig == nil, "stripped thinkingConfig on retry")
end)

print(string.format("\nTest Summary: %d passed, %d failed", passed, failed))
if failed > 0 then
	error("Some tests failed")
end
