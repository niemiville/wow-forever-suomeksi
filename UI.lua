-- Translate visible text in menus, character panels, settings, the map, the spellbook, and professions.
-- Apply changes after the client sets text. Menus use Menu.ModifyMenu initializers and open panels
-- are scanned periodically because ScrollBox rows are reused.

local _, WPS = ...

local isSecret = issecretvalue or function() return false end

local exact = {}   -- English text to Finnish text
local formats = {} -- { pat, order, sv, literal } för texter med %s/%d
local globalFormats = {}
local globalSource, globalHasFormats, mapsReady
local formatToken = "%%[%d%$%.%-]*[sdfi%%]"

local function AddGlobalFormat(en, fi, compile)
	local first = en:find(formatToken)
	if not first or en:gsub(formatToken, ""):find("%%[%d%$%.%-]*%a") then return end
	local pat, order, literal = compile(en)
	if #order == 0 or literal < 5 then return end
	local prefix = first > 1 and en:sub(1, 1) or ""
	local group = globalFormats[prefix] or {}
	globalFormats[prefix] = group
	group[#group + 1] = { pat = pat, order = order, sv = fi, literal = literal }
end

local function BySpecificity(a, b)
	return a.literal > b.literal
end

local function BuildMaps()
	local compile = WPS.CompileFormat
	for en, sv in pairs(WPS.L.ui or {}) do
		if en:find("%%[%d%$%.%-]*[sdfi]") and compile then
			local pat, order, literal = compile(en)
			formats[#formats + 1] = { pat = pat, order = order, sv = sv, literal = literal }
		else
			exact[en] = sv
		end
	end
	table.sort(formats, BySpecificity)
	globalSource, globalHasFormats = WPS.L.ui_globals, compile ~= nil
	for en, fi in pairs(globalSource or {}) do
		if en:find("|4", 1, true) and compile then
			AddGlobalFormat(en:gsub("|4([^:;]*):[^;]*;", "%1"), (fi:gsub("|4([^:;]*):[^;]*;", "%1")), compile)
			AddGlobalFormat(en:gsub("|4[^:;]*:([^;]*);", "%1"), (fi:gsub("|4[^:;]*:([^;]*);", "%1")), compile)
		elseif en:find(formatToken) and compile then
			AddGlobalFormat(en, fi, compile)
		end
	end
	for _, group in pairs(globalFormats) do table.sort(group, BySpecificity) end
	mapsReady = true
end

-- Fill the Finnish format with captured values in positional or sequential order.
-- Keep captures as text to preserve coordinates such as 46.4.
local function Fill(fmt, args)
	local seq = 0
	return (fmt:gsub("%%(%d*)(%$?)[%-%.%d]*([sdfi%%])", function(num, dollar, conv)
		if conv == "%" then return "%" end
		seq = seq + 1
		return args[(dollar == "$" and tonumber(num)) or seq] or ""
	end))
end

-- Some spell, item, zone, and NPC names are available only as text. qtext holds quest strings.
local function QText(text)
	return WPS.On("quest") and WPS.L.qtext[text] or nil
end

local function GlobalName(text)
	local value = globalSource and globalSource[text]
	-- Formatted entries are handled by the same compiled patterns as before.
	if value and (not globalHasFormats or (not text:find("|4", 1, true) and not text:find(formatToken))) then
		return value
	end
end

local function Name(text)
	return exact[text] or WPS.Name(text) or QText(text) or GlobalName(text)
end

local Translate

-- Translate class lists if every entry can be resolved.
local function TranslateList(text, depth)
	if not text:find(", ", 1, true) then return nil end
	local out = {}
	for part in (text .. ", "):gmatch("(.-), ") do
		local sv = Translate(part, depth)
		if not sv then return nil end
		out[#out + 1] = sv
	end
	return table.concat(out, ", ")
end

-- Convert distances such as "30 yd" when the metres setting is enabled.
local function ToMeters(s)
	return (s:gsub("(%d[%d%.]*) yd", function(n)
		local m = WPS.Meters(n)
		return m and (m .. " m")
	end))
end

local function RenderMatch(format, depth, translateArguments, ...)
	if ... == nil then return end
	local args = {}
	for i, n in ipairs(format.order) do
		local value = select(i, ...)
		args[n] = (translateArguments and depth < 2
			and (Translate(value, depth + 1) or TranslateList(value, depth + 1))) or value
	end
	local out = Fill(format.sv, args)
	if WPS.On("meters") then out = ToMeters(out) end
	return out
end

local function MatchFormats(group, text, depth, translateArguments)
	if not group then return end
	for _, format in ipairs(group) do
		local result = RenderMatch(format, depth, translateArguments, text:match(format.pat))
		if result then return result end
	end
end

local function TranslatePlain(text, depth)
	local sv = Name(text)
	if sv then return sv end
	-- The client builds labels such as "Movement Speed:" using STAT_FORMAT.
	local base = text:match("^(.-):$")
	if base and base ~= "" then
		sv = Name(base)
		if sv then return sv .. ":" end
	end
	-- Keep level and group-size prefixes on quest titles.
	local prefix, title = "", text
	while true do
		local p, r = title:match("^(%[[^%]]*%]%s*)(.+)$")
		if not p then break end
		prefix, title = prefix .. p, r
	end
	if prefix ~= "" then
		sv = QText(title)
		if sv then return prefix .. sv end
	end
	if WPS.On("quest") then
		sv = WPS.QuestObjectiveText(text)
		if sv then return sv end
	end
	-- The world map can show a combined header, e.g. "Kalimdor - Thunder Bluff".
	if WPS.On("zone") then
		local left, separator, right = text:match("^(.+)( %- )(.+)$")
		local zones = WPS.L.zone
		if left and (zones[left] or zones[right]) then
			return (zones[left] or left) .. separator .. (zones[right] or right)
		end
	end
	-- Preserve counters in objectives and profession skill lines.
	local count, rest = text:match("^(%d+/%d+) (.+)$")
	if count then
		local line = QText("#/# " .. rest)
		if line then return (line:gsub("#/#", count, 1)) end
		sv = Name(rest)
		if sv then return count .. " " .. sv end
	end
	local label, count2 = text:match("^(.-) (%d+/%d+)$")
	if label then
		sv = Name(label)
		if sv then return sv .. " " .. count2 end
	end
	-- NPC role below the unit name, such as "<Innkeeper>".
	local npcTitle = text:match("^<(.+)>$")
	if npcTitle then
		local titles = WPS.On("npc") and WPS.L.npc_titles
		sv = (titles and titles[npcTitle]) or Name(npcTitle)
		if sv then return "<" .. sv .. ">" end
	end
	sv = MatchFormats(formats, text, depth, true)
	if sv then return sv end
	if text:sub(-2) == "\\r" then text = text:sub(1, -3) end
	return MatchFormats(globalFormats[text:sub(1, 1)], text, depth) or MatchFormats(globalFormats[""], text, depth)
end

-- Preserve a color code wrapped around the complete string.
function Translate(text, depth)
	depth = depth or 0
	if text == "" then return nil end
	local sv = TranslatePlain(text, depth)
	if sv then return sv end
	local pre, inner, post = text:match("^(|c%x%x%x%x%x%x%x%x)(.-)(|r)$")
	if not inner then pre, inner, post = text:match("^(|cn[%w_]+:)(.-)(|r)$") end
	if inner then
		sv = TranslatePlain(inner, depth)
		if sv then return pre .. sv .. post end
	end
end
-- Cache short strings and misses. Long, one-off text should not be retained.
local CACHE_SIZE = 512
local cache, cacheKeys, cacheSlot, cacheSettings = {}, {}, 1

local function CachedTranslate(text)
	if isSecret(text) or type(text) ~= "string" or text == "" then return nil end
	if not mapsReady or #text > 256 then return Translate(text, 0) end

	local db = WPS.db
	local settings = WPS.showOriginal and 1 or 0
	if db then
		settings = settings + (db.quest and 2 or 0) + (db.item and 4 or 0)
			+ (db.spell and 8 or 0) + (db.npc and 16 or 0) + (db.zone and 32 or 0)
			+ (db.meters and 64 or 0)
	end
	if settings ~= cacheSettings then
		cache, cacheKeys, cacheSlot, cacheSettings = {}, {}, 1, settings
	end

	local translated = cache[text]
	if translated == false then return nil end
	if translated ~= nil then return translated end
	translated = Translate(text, 0)
	if not translated or #translated <= 512 then
		local oldest = cacheKeys[cacheSlot]
		if oldest then cache[oldest] = nil end
		cache[text], cacheKeys[cacheSlot] = translated or false, text
		cacheSlot = cacheSlot % CACHE_SIZE + 1
	end
	return translated
end

WPS.UITranslate = CachedTranslate
-- Tooltip-specific terms take precedence, including equipment slots such as "Back".
WPS.UITranslateTooltip = function(text, context)
	local armor = (context == true or context == "item") and WPS.L.ui_item_armor
	if armor and armor[text] then return armor[text] end
	local titles = context == "npc" and WPS.On("npc") and WPS.L.npc_titles
	if titles and titles[text] then return titles[text] end
	local tip = WPS.L.ui_tooltip
	return (tip and tip[text]) or CachedTranslate(text)
end

-- Microbutton titles include the actual binding. Keep its text and color unchanged.
local function TranslateMicroTitle(text)
	local label, binding = text:match("^(.-)( %b())$")
	if not label then
		label, binding = text:match("^(.-)(%s*|c%x%x%x%x%x%x%x%x%s*%b()|r)$")
	end
	if not label then
		label, binding = text:match("^(.-)(%s*|cn[%w_]+:%s*%b()|r)$")
	end
	local translated = WPS.UITranslateTooltip(label or text)
	if translated then return translated .. (binding or "") end
end

local function IsTooltip(frame)
	return frame and frame.GetObjectType and frame:GetObjectType() == "GameTooltip"
end

-- Record a change so HookGameTooltip can recalculate the tooltip size.
local textChanged = false

local function Apply(fs)
	local text = fs:GetText()
	if isSecret(text) or type(text) ~= "string" or text == "" then return end
	local parent = fs.GetParent and fs:GetParent()
	local tooltip = IsTooltip(parent)
	local regionName = tooltip and fs.GetName and fs:GetName()
	-- Let the item callback translate armor types in the tooltip's right column.
	if regionName and regionName:match("TextRight%d+$") and WPS.L.ui_item_armor
		and WPS.L.ui_item_armor[text] then return end
	local sv
	local owner = fs == GameTooltipTextLeft1 and parent == GameTooltip and parent.GetOwner and parent:GetOwner()
	local button = owner and owner.GetName and owner:GetName()
	if button and button:match("MicroButton$") then
		sv = TranslateMicroTitle(text)
	elseif tooltip then
		sv = WPS.UITranslateTooltip(text)
	else
		sv = CachedTranslate(text)
	end
	if sv and sv ~= text then
		if WPS.TipLog and WPS.db and WPS.db.tipDebug then
			local n = fs.GetName and fs:GetName()
			if n and n:find("^GameTooltipText") then WPS.TipLog("walk-set", n, text, "->", sv) end
		end
		fs:SetText(sv)
		textChanged = true
		WPS.Remember("ui", { en = text, sv = sv })
	end
end

-- Hook FontString:SetText to translate immediately when the client refreshes text.
-- The periodic scan still finds newly created rows.
local hookedFS = setmetatable({}, { __mode = "k" })
local busy = false

-- Tooltips.lua handles item and spell lines. Skip those tooltips here to preserve other addons’ text.
local function Handled(frame)
	return frame and WPS.tooltipHandled and WPS.tooltipHandled[frame]
end

-- Pause tooltip translation while the original-text modifier is held to avoid flicker.
local function AltOriginal(frame)
	return (frame == GameTooltip or frame == ItemRefTooltip) and WPS.OriginalKeyDown()
end

local function AfterSetText(fs)
	if busy or not WPS.On("ui") then return end
	local parent = fs.GetParent and fs:GetParent()
	if parent and InCombatLockdown() and parent.IsProtected and parent:IsProtected() then return end
	if Handled(parent) or AltOriginal(parent) then return end
	busy = true
	pcall(Apply, fs)
	busy = false
end

local function HookFontString(fs)
	if hookedFS[fs] then return end
	hookedFS[fs] = true
	pcall(hooksecurefunc, fs, "SetText", AfterSetText)
	pcall(hooksecurefunc, fs, "SetFormattedText", AfterSetText)
end

-- Hook Button:SetText separately because internal writes to the button label bypass the FontString hook.
local hookedButtons = setmetatable({}, { __mode = "k" })

local function AfterButtonSetText(button)
	local fs = button.GetFontString and button:GetFontString()
	if fs then AfterSetText(fs) end
end

local function HookButton(frame)
	if hookedButtons[frame] or not frame.GetFontString then return end
	local kind = frame.GetObjectType and frame:GetObjectType()
	if kind ~= "Button" and kind ~= "CheckButton" then return end
	hookedButtons[frame] = true
	pcall(hooksecurefunc, frame, "SetText", AfterButtonSetText)
	pcall(hooksecurefunc, frame, "SetFormattedText", AfterButtonSetText)
end

local Walk

local function WalkRegions(...)
	for i = 1, select("#", ...) do
		local region = select(i, ...)
		if region:GetObjectType() == "FontString" and region:IsVisible() then
			HookFontString(region)
			busy = true
			pcall(Apply, region)
			busy = false
		end
	end
end

local function WalkChildren(depth, ...)
	for i = 1, select("#", ...) do
		Walk(select(i, ...), depth)
	end
end

Walk = function(frame, depth)
	if (frame.IsForbidden and frame:IsForbidden()) or not frame:IsVisible()
		or (InCombatLockdown() and frame.IsProtected and frame:IsProtected()) then return end
	HookButton(frame)
	WalkRegions(frame:GetRegions())
	if depth < 30 then WalkChildren(depth + 1, frame:GetChildren()) end
end

local function SafeWalk(frame)
	if WPS.On("ui") and not Handled(frame) then pcall(Walk, frame, 0) end
end

---------------------------------------------------------------------------
-- Windows
---------------------------------------------------------------------------

-- Scan these panels while they are open.
local PANELS = {
	"CharacterFrame", "SettingsPanel", "GameMenuFrame", "PlayerSpellsFrame", "ProfessionsFrame",
	"PaperDollFrame", "ReputationFrame", "SkillFrame", "TokenFrame", "HonorFrame", "CharacterStatsFrame",
	"WorldMapFrame", "QuestFrame", "QuestLogFrame", "SpellBookFrame", "PlayerTalentFrame",
	"DropDownList1", "DropDownList2", "MailFrame", "MerchantFrame", "LootFrame", "TaxiFrame", "FriendsFrame",
	"StaticPopup1", "StaticPopup2", "StaticPopup3", "ContainerFrame1", "ContainerFrameCombinedBags",
	"ClassTrainerFrame", "AuctionHouseFrame", "InspectFrame", "DressUpFrame", "PVEFrame", "LFGParentFrame",
	"CommunitiesFrame", "TradeFrame", "BankFrame", "GroupLootFrame1", "GroupLootFrame2", "GroupLootFrame3",
	"GroupLootFrame4", "LootHistoryFrame", "GossipFrame", "PetStableFrame", "TabardFrame", "AddonList",
	"MacroFrame", "ReadyCheckFrame", "BattlefieldFrame", "PVPFrame", "WorldStateScoreFrame",
}
-- Scan persistent UI elements periodically.
local STATIC = {
	"ObjectiveTrackerFrame.Header", "QuestObjectiveTracker.Header", "CompactPartyFrameTitle",
	"CompactRaidFrameManager", "ChatFrame1Tab", "ChatFrame2Tab", "ChatFrame3Tab",
	"MicroMenuContainer", "MainMenuBarPerformanceBarFrame", "MinimapCluster.Tracking",
}
local INTERVAL = 0.2

local function Lookup(path)
	local t = _G
	for part in path:gmatch("[^.]+") do
		if type(t) ~= "table" then return nil end
		t = t[part]
	end
	return type(t) == "table" and t or nil
end

local function NormalizePage(text)
	return text:gsub("%$[Bb]", "\n"):gsub("%s+", " "):match("^%s*(.-)%s*$")
end

local expandedPages

local function FindReadablePage(text)
	local book = WPS.L.book
	if not book then return nil end
	local source = NormalizePage(text)
	if book[source] then return book[source] end
	if not expandedPages then
		expandedPages = {}
		for template, translation in pairs(book) do
			if template:find("%$[NnCcRrGg]") then
				expandedPages[NormalizePage(WPS.Expand(template, true))] = translation
			end
		end
	end
	return expandedPages[source]
end

local function TranslateReadablePage()
	local frame = ItemTextFrame
	if not (WPS.On("item") and frame and frame:IsVisible() and ItemTextGetText) then return end
	local text = ItemTextGetText()
	if type(text) ~= "string" or isSecret(text) then return end
	local translated = FindReadablePage(text)
	local page = frame.PageText or ItemTextPageText
	if not (translated and page and page.SetText) then return end
	page:SetText("\n" .. WPS.Expand(translated) .. "\n")
	local scroll = frame.ScrollFrame or ItemTextScrollFrame
	if scroll and scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
	local title = frame.TitleText or ItemTextTitleText
	local original = ItemTextGetItem and ItemTextGetItem()
	local name = original and not isSecret(original) and WPS.Name(original)
	if title and title.SetText and name then title:SetText(name) end
end

local hooked, tickers = {}, {}

local function HookPanels()
	for _, name in ipairs(PANELS) do
		local f = _G[name]
		if f and not hooked[name] and f.HookScript then
			local ok = pcall(function()
				f:HookScript("OnShow", function(self)
					SafeWalk(self)
					if tickers[name] then tickers[name]:Cancel() end
					tickers[name] = C_Timer.NewTicker(INTERVAL, function() SafeWalk(self) end)
				end)
				f:HookScript("OnHide", function()
					if tickers[name] then tickers[name]:Cancel() end
					tickers[name] = nil
				end)
			end)
			hooked[name] = ok
			if ok and f:IsVisible() then SafeWalk(f) end
		end
	end
	local n = 0
	for _, ok in pairs(hooked) do if ok then n = n + 1 end end
	WPS.hooks["UI-fönster"] = n > 0 and (n .. " st") or false
end

local function WalkStatic()
	for _, path in ipairs(STATIC) do
		local f = Lookup(path)
		if f and f.GetRegions then SafeWalk(f) end
	end
end

-- Scan tooltips without a data type on show and while visible because their content can arrive later.
local function HookGameTooltip()
	local f = GameTooltip
	if not f or hooked.GameTooltip or not f.HookScript then return end
	local lastTitle
	local function ReadTitle()
		local title = GameTooltipTextLeft1 and GameTooltipTextLeft1:GetText()
		if not isSecret(title) then return title end
	end
	-- Show the tooltip again after changing text so the game recalculates its width.
	local function WalkTooltip(self)
		if AltOriginal(self) then return end
		textChanged = false
		local owner = self.GetOwner and self:GetOwner()
		local button = owner and owner.GetName and owner:GetName()
		if button and button:match("MicroButton$") and WPS.On("ui") then
			local fs = _G.GameTooltipTextLeft1
			local text = fs and fs:GetText()
			local localized = type(text) == "string" and not isSecret(text) and TranslateMicroTitle(text)
			if localized and localized ~= text then
				fs:SetText(localized)
				textChanged = true
			end
		end
		if not Handled(self) and WPS.On("ui") and WPS.TranslateVisibleSpell
			and not (self.IsForbidden and self:IsForbidden())
			and not (InCombatLockdown() and self.IsProtected and self:IsProtected()) then
			local ok, changed = pcall(WPS.TranslateVisibleSpell, self, ReadTitle())
			if ok and changed then textChanged = true end
		end
		SafeWalk(self)
		if textChanged and self:IsShown() then pcall(self.Show, self) end
		lastTitle = ReadTitle()
	end
	local ok = pcall(function()
		f:HookScript("OnShow", function(self)
			WalkTooltip(self)
			if tickers.GameTooltip then tickers.GameTooltip:Cancel() end
			tickers.GameTooltip = C_Timer.NewTicker(INTERVAL, function()
				if self:IsVisible() then
					WalkTooltip(self)
				elseif tickers.GameTooltip then
					tickers.GameTooltip:Cancel()
					tickers.GameTooltip = nil
				end
			end)
		end)
		f:HookScript("OnHide", function()
			lastTitle = nil
			if tickers.GameTooltip then tickers.GameTooltip:Cancel() end
			tickers.GameTooltip = nil
		end)
		-- Native #showtooltip refreshes can bypass both SetText and spell
		-- post-calls. Catch a rewritten title before the frame is drawn.
		-- The slower ticker still covers changes to body lines alone.
		f:HookScript("OnUpdate", function(self)
			if Handled(self) or not WPS.On("ui") or AltOriginal(self) then return end
			if self.IsForbidden and self:IsForbidden() then return end
			local title = ReadTitle()
			if title and title ~= lastTitle then WalkTooltip(self) end
		end)
	end)
	hooked.GameTooltip = ok
	WPS.hooks["Fliktooltips (GameTooltip)"] = ok
end

---------------------------------------------------------------------------
-- /wis dump captures visible English UI text with the first source frame in WISDB.uiDump.
-- Scroll through any list you need to capture, then reload or log out to write SavedVariables.
---------------------------------------------------------------------------
local function DumpFrame(frame, out, depth)
	if (frame.IsForbidden and frame:IsForbidden()) or not frame:IsVisible() then return end
	for _, r in ipairs({ frame:GetRegions() }) do
		if r:GetObjectType() == "FontString" and r:IsVisible() then
			local text = r:GetText()
			if type(text) == "string" and text ~= "" and not isSecret(text)
				and text:find("[A-Za-z]") and not text:find("|H")
				and CachedTranslate(text) == nil then
				out[text] = out[text] or (frame.GetName and frame:GetName() or "?")
			end
		end
	end
	if depth < 30 then
		for _, child in ipairs({ frame:GetChildren() }) do
			DumpFrame(child, out, depth + 1)
		end
	end
end

local dumpTicker, dumpSession = nil, 0

local function DumpPass()
	local db = WPS.db
	if not db then return 0, 0 end
	db.uiDump = db.uiDump or {}
	local before = 0
	for _ in pairs(db.uiDump) do before = before + 1 end
	for _, name in ipairs(PANELS) do
		local f = _G[name]
		if f and f.IsVisible and f:IsVisible() then pcall(DumpFrame, f, db.uiDump, 0) end
	end
	if GameTooltip and GameTooltip.IsVisible and GameTooltip:IsVisible() then
		pcall(DumpFrame, GameTooltip, db.uiDump, 0)
	end
	local total = 0
	for _ in pairs(db.uiDump) do total = total + 1 end
	return total - before, total
end

local function DumpStop()
	if dumpTicker then dumpTicker:Cancel() dumpTicker = nil end
	dumpSession = dumpSession + 1
	local total = 0
	if WPS.db and WPS.db.uiDump then
		for _ in pairs(WPS.db.uiDump) do total = total + 1 end
	end
	WPS.Print(("Tekstejä kerätty: %d. Tallenna komennolla /reload tai kirjautumalla ulos."):format(total))
end

function WPS.UIDump(arg)
	if not WPS.db then return end
	if arg == "stop" or arg == "0" then DumpStop() return end
	if not WPS.On("ui") then
		WPS.Print("Ota asetus Ikkunat ja painikkeet käyttöön ennen tekstien keräämistä.")
		return
	end
	local seconds = tonumber(arg) or 60
	if dumpTicker then dumpTicker:Cancel() dumpTicker = nil end
	dumpSession = dumpSession + 1
	local session = dumpSession
	local added, total = DumpPass()
	WPS.Print(("Kerättiin %d uutta tekstiä (yhteensä %d). Kerääminen jatkuu %d sekuntia. Lopeta komennolla /wis dump stop."):format(added, total, seconds))
	dumpTicker = C_Timer.NewTicker(0.5, function()
		if session ~= dumpSession then return end
		local a, t = DumpPass()
		if t >= 5000 then
			DumpStop()
			WPS.Print("Tekstien kerääminen pysähtyi 5 000 riviin.")
			return
		end
		if a > 0 then WPS.Print(("Kerätty %d uutta tekstiä (yhteensä %d)."):format(a, t)) end
	end, math.max(1, math.floor(seconds / 0.5)))
	C_Timer.After(seconds + 0.2, function()
		if session ~= dumpSession then return end
		DumpStop()
	end)
end

---------------------------------------------------------------------------
-- Menus
---------------------------------------------------------------------------

local MENU_TAGS = {
	"SELF", "TARGET", "PARTY", "PLAYER", "PET", "OTHERPET", "FOCUS", "RAID", "RAID_PLAYER", "ENEMY_PLAYER",
	"FRIEND", "FRIEND_OFFLINE", "BN_FRIEND", "BN_FRIEND_OFFLINE", "CHAT_ROSTER", "GUILD", "GUILD_OFFLINE",
	"COMMUNITIES_GUILD_MEMBER", "COMMUNITIES_WOW_MEMBER", "BOSS", "ARENAENEMY", "VEHICLE", "RECENT_ALLY",
}

local function TranslateButton(button)
	if not WPS.On("uimenu") then return end
	pcall(function()
		for _, r in ipairs({ button:GetRegions() }) do
			if r:GetObjectType() == "FontString" then Apply(r) end
		end
	end)
end

-- Use the same initializer for rows and nested menus.
local function Decorate(desc, depth)
	if desc.AddInitializer then desc:AddInitializer(TranslateButton) end
	if depth < 4 and desc.EnumerateElementDescriptions then
		for _, child in desc:EnumerateElementDescriptions() do Decorate(child, depth + 1) end
	end
end

local function HookMenus()
	if not (Menu and Menu.ModifyMenu) then
		WPS.hooks["Menu.ModifyMenu"] = false
		return
	end
	for _, tag in ipairs(MENU_TAGS) do
		pcall(Menu.ModifyMenu, "MENU_UNIT_" .. tag, function(_, root)
			if not WPS.On("uimenu") then return end
			pcall(function()
				for _, desc in root:EnumerateElementDescriptions() do Decorate(desc, 1) end
			end)
		end)
	end
	WPS.hooks["Menu.ModifyMenu"] = true
end

---------------------------------------------------------------------------

WPS.OnLogin(function()
	BuildMaps()
	HookMenus()
	HookPanels()
	HookGameTooltip()
	WalkStatic()
	C_Timer.NewTicker(3, WalkStatic)
	-- Load-on-demand panels become available after their ADDON_LOADED event.
	local f = CreateFrame("Frame")
	f:RegisterEvent("ADDON_LOADED")
	f:RegisterEvent("ITEM_TEXT_READY")
	f:SetScript("OnEvent", function(_, event)
		if event == "ITEM_TEXT_READY" then
			C_Timer.After(0, TranslateReadablePage)
		else
			HookPanels()
		end
	end)
end)
