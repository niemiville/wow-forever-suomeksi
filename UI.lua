-- Gränssnittet: högerklicksmenyer på porträtt, rollfigurspanelen, inställningarna, spelmenyn,
-- kartan, spellboken och yrkesfönstret.
--
-- WPS.L.ui (Data/Ui.lua) är engelsk text -> svensk text. Texterna byts EFTER att Blizzard har satt
-- dem: SetText på en FontString är inte skyddat, så inget taint följer med till Blizzards kod.
-- De globala strängarna (SET_FOCUS ...) skrivs aldrig över; det skulle smitta skyddad kod som läser dem.
--
-- Menyer: Menu.ModifyMenu, Blizzards väg för addons att ändra menyer. Varje rad får en initializer
--   som byter texten på knappen när menyn ritas.
-- Fönster: medan ett fönster är öppet gås dess synliga texter igenom några gånger i sekunden. Listor
--   i ScrollBox återanvänder sina rader när man rullar eller byter kategori, så en enstaka genomgång
--   vid OnShow räcker inte.

local _, WPS = ...

local isSecret = issecretvalue or function() return false end

local exact = {}   -- engelska -> svenska
local formats = {} -- { pat, order, sv, literal } för texter med %s/%d
local globalExact = {}
local globalFormats = {}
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
	for en, fi in pairs(WPS.L.ui_globals or {}) do
		if en:find("|4", 1, true) and compile then
			AddGlobalFormat(en:gsub("|4([^:;]*):[^;]*;", "%1"), (fi:gsub("|4([^:;]*):[^;]*;", "%1")), compile)
			AddGlobalFormat(en:gsub("|4[^:;]*:([^;]*);", "%1"), (fi:gsub("|4[^:;]*:([^;]*);", "%1")), compile)
		elseif en:find(formatToken) and compile then
			AddGlobalFormat(en, fi, compile)
		else
			globalExact[en] = fi
		end
	end
	for _, group in pairs(globalFormats) do table.sort(group, BySpecificity) end
end

-- Fyller i den svenska formatsträngen med fångsterna. %1$s pekar ut argument; annars i tur och ordning.
-- Fångsterna sätts in som text, så "46.4" (koordinat i ett %d-fält) blir inte avrundat eller fel.
local function Fill(fmt, args)
	local seq = 0
	return (fmt:gsub("%%(%d*)(%$?)[%-%.%d]*([sdfi%%])", function(num, dollar, conv)
		if conv == "%" then return "%" end
		seq = seq + 1
		return args[(dollar == "$" and tonumber(num)) or seq] or ""
	end))
end

-- Namn utan id: spells i spellboken, items i yrkes- och bytesfönstret, zoner på kartan, NPC:er.
-- Uppdragstexter (titel, mål, målrad "#/# X") ligger i qtext.
local function QText(text)
	return WPS.On("quest") and WPS.L.qtext[text] or nil
end

local function Name(text)
	return exact[text] or WPS.Name(text) or QText(text) or globalExact[text]
end

local Translate

-- "Rogue, Druid" (argument i "Classes: %s"): översätts del för del, men bara om alla delar har en
-- översättning. Annars lämnas listan orörd hellre än att blanda språk.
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

-- Rutan "Avstånd i meter": "30 yd" blir "27 m" (WPS.Meters i Core.lua).
local function ToMeters(s)
	return (s:gsub("(%d[%d%.]*) yd", function(n)
		local m = WPS.Meters(n)
		return m and (m .. " m")
	end))
end

local function MatchFormats(group, text, depth, translateArguments)
	for _, f in ipairs(group or {}) do
		local caps = { text:match(f.pat) }
		if caps[1] ~= nil then
			local args = {}
			for i, n in ipairs(f.order) do
				local a = caps[i]
				args[n] = (translateArguments and depth < 2
					and (Translate(a, depth + 1) or TranslateList(a, depth + 1))) or a
			end
			local out = Fill(f.sv, args)
			if WPS.On("meters") then out = ToMeters(out) end
			return out
		end
	end
end

local function TranslatePlain(text, depth)
	local sv = Name(text)
	if sv then return sv end
	-- "Movement Speed:" byggs av STAT_FORMAT ("%s:") och etiketten.
	local base = text:match("^(.-):$")
	if base and base ~= "" then
		sv = Name(base)
		if sv then return sv .. ":" end
	end
	-- Uppdragstitel med nivå och gruppstorlek framför: "[3] [29] Razormaw Needling", "[25+] WANTED: X".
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
	-- Målrad och yrkesrad med räknare: "0/10 Razormaw Incisor", "Leatherworking 102/150".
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
	-- NPC-titel under namnet: "<Innkeeper>".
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

-- Färgkod runt hela texten ("|cffffd100Stats:|r") behålls.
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
WPS.UITranslate = function(text) return Translate(text, 0) end
-- I tooltips går WPS.L.ui_tooltip före: "Back" är utrustningsplatsen (Rygg), inte knappen (Tillbaka).
WPS.UITranslateTooltip = function(text, context)
	local armor = (context == true or context == "item") and WPS.L.ui_item_armor
	if armor and armor[text] then return armor[text] end
	local titles = context == "npc" and WPS.On("npc") and WPS.L.npc_titles
	if titles and titles[text] then return titles[text] end
	local tip = WPS.L.ui_tooltip
	return (tip and tip[text]) or Translate(text, 0)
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

-- Sätts när Apply bytt en text; HookGameTooltip läser den för att få tooltipen att mäta om sig.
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
		sv = Translate(text)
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

-- Blizzard skriver om många texter vid varje uppdatering (rollfigurspanelen vid varje stats-, aura- och
-- regenhändelse). Genomgången hinner då visa engelskan en stund: det blinkar. Därför får varje
-- FontString som genomgången hittar en efterhand-hook på SetText, så att svenskan sätts direkt efter
-- Blizzards text, innan något ritas. Ticker-genomgången behövs fortfarande för nya rader i listor.
local hookedFS = setmetatable({}, { __mode = "k" })
local busy = false

-- Item- och spelltooltips översätts i Tooltips.lua (TranslateDataLines). Där ska genomgången inte röra
-- något: den skulle bara kunna översätta andra addons rader, och de ska vara kvar på engelska.
local function Handled(frame)
	return frame and WPS.tooltipHandled and WPS.tooltipHandled[frame]
end

-- Den valda tangenten (Alt som standard) visar originaltexten i tooltips (Tooltips.lua: Active).
-- Genomgången får inte översätta tillbaka medan den hålls, annars växlar tooltipen mellan engelska
-- och svenska (item_flicker-loggen).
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

-- Knappar: Blizzard sätter knapptext med Button:SetText ("Create" i yrkesfönstret vid varje
-- uppdatering). Det skriver knappens FontString inifrån klienten, så hooken på FontString:SetText ovan
-- märker inget och bara genomgången hinner översätta: det blinkar. Därför hookas knappens egen SetText.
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

local function Walk(frame, depth)
	if (frame.IsForbidden and frame:IsForbidden()) or not frame:IsVisible()
		or (InCombatLockdown() and frame.IsProtected and frame:IsProtected()) then return end
	HookButton(frame)
	for _, r in ipairs({ frame:GetRegions() }) do
		if r:GetObjectType() == "FontString" and r:IsVisible() then
			HookFontString(r)
			busy = true
			pcall(Apply, r)
			busy = false
		end
	end
	if depth < 30 then
		for _, child in ipairs({ frame:GetChildren() }) do
			Walk(child, depth + 1)
		end
	end
end

local function SafeWalk(frame)
	if WPS.On("ui") and not Handled(frame) then pcall(Walk, frame, 0) end
end

---------------------------------------------------------------------------
-- Fönster
---------------------------------------------------------------------------

-- Gås igenom medan de är öppna.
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
-- Alltid synliga småbitar: gås igenom då och då.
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

-- Tooltips utan datatyp (t.ex. fliktooltipsen på karaktärssidan): GameTooltip
-- läggs inte ut via TooltipDataProcessor och finns inte i PANELS, så den gås
-- igenom vid OnShow och sedan medan den syns (innehållet fylls ofta på efter
-- att tooltipen visats). Post-hooks bara, alltså ingen taint.
local function HookGameTooltip()
	local f = GameTooltip
	if not f or hooked.GameTooltip or not f.HookScript then return end
	-- Tooltipens bredd räknas ut för den engelska texten innan vi byter den. Den svenska texten är ofta
	-- längre ("Besvärjelsebok (P)") och klipps då med "...". Show() på en synlig tooltip mäter om den.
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
		SafeWalk(self)
		if textChanged and self:IsShown() then pcall(self.Show, self) end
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
			if tickers.GameTooltip then tickers.GameTooltip:Cancel() end
			tickers.GameTooltip = nil
		end)
	end)
	hooked.GameTooltip = ok
	WPS.hooks["Fliktooltips (GameTooltip)"] = ok
end

---------------------------------------------------------------------------
-- /wps dump: samlar osträngade texter från de fönster som är öppna
-- (statistik-, anseende- och färdighetslistorna måste skrollas/-klickas
-- igenom). Material för en uppdateringsrunda — som /wps fel, men allt på
-- en gång. Sparas i WPSDB.uiDump (SavedVariables) med fönstret som först
-- visade texten som värde; /reload eller utloggning sparar filen.
---------------------------------------------------------------------------
local function DumpFrame(frame, out, depth)
	if (frame.IsForbidden and frame:IsForbidden()) or not frame:IsVisible() then return end
	for _, r in ipairs({ frame:GetRegions() }) do
		if r:GetObjectType() == "FontString" and r:IsVisible() then
			local text = r:GetText()
			if type(text) == "string" and text ~= "" and not isSecret(text)
				and text:find("[A-Za-z]") and not text:find("|H")
				and Translate(text, 0) == nil then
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
-- Menyer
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

-- Rader och undermenyer (Målmarkering -> Stjärna ...) får samma initializer.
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
	-- Blizzard_*-fönster som laddas vid behov (spellboken, yrkena) finns först efter sitt ADDON_LOADED.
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
