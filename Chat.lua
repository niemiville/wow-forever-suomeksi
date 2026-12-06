-- Systemmeddelanden i chatten: byte, anseende, erfarenhet, pengar, quests, färdigheter m.m.
-- Använder ChatFrame_AddMessageEventFilter, Blizzards avsedda väg för att skriva om
-- chattrader. Ingen Blizzard-funktion ersätts och ingen secure kod körs, alltså ingen taint.
--
-- Mönstren byggs vid inloggning från klientens egna globala strängar (LOOT_ITEM_SELF osv.),
-- så de matchar exakt det klienten skriver. Saknas en sträng i klienten hoppas den över.
-- Föremålslänkar ([Copper Ore]) i systemmeddelanden får svenskt namn via föremålets id. Ändrad
-- länktext skulle annars följa med när man shift-klickar länken in i chattrutan, och en länk vars
-- namn inte stämmer med föremålet går inte att skicka. Därför byts länken tillbaka till originalet
-- direkt efter att den infogats (AfterInsertLink). Andra länktyper och spelares egna rader lämnas orörda.

local _, WPS = ...

-- {n} = argument nummer n i den engelska formatsträngen.
local TEMPLATES = WPS.L.chat
local WORDS = WPS.L.chatWords
local MONEY = WPS.L.chatMoney
local TIME = WPS.L.chatTime

-- Uppdragstitlar i meddelanden ("Quest accepted: X"): leta upp questen i loggen.
local QUEST_ARGS = {
	ERR_QUEST_ACCEPTED_S = 1, ERR_QUEST_COMPLETE_S = 1, ERR_QUEST_FAILED_S = 1,
	ERR_QUEST_ABANDONED_S = 1, ERR_QUEST_PUSH_ONQUEST_TO_RECIPIENT_S = 2,
}
local questTitles = {} -- engelsk titel -> quest-ID, fylls på när loggen läses

local function RememberQuestLog()
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and info.questID and info.title and not info.isHeader then
			questTitles[info.title] = info.questID
		end
	end
end

local function QuestTitle(title)
	if not questTitles[title] then RememberQuestLog() end
	local q = WPS.L.quest[questTitles[title]]
	return q and q.t or WPS.L.qtext[title] or title
end

---------------------------------------------------------------------------
-- Föremålslänkar
---------------------------------------------------------------------------

local linkOriginal = {} -- "|Hitem:...|h[svenska]|h" -> "|Hitem:...|h[English]|h"
local linksSafe = false -- sätts när infognings-hooken sitter; utan den lämnas länkarna orörda

-- Svenskt namn för föremålet i en länk, eller nil. Länkens fält efter id:t är
-- enchant:gem1:gem2:gem3:gem4:suffix; med slumpad ändelse ("of the Bear") stämmer inte
-- grundnamnet, så då används bara ett exakt namnuppslag på hela den engelska texten.
local function ItemLinkName(id, params, en)
	if not WPS.On("item") then return end
	local fields = {}
	for f in (params:sub(2) .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = f end
	local suffix = fields[6]
	if suffix and suffix ~= "" and suffix ~= "0" then return WPS.Name(en) end
	local t = WPS.L.item[tonumber(id)]
	return (t and t.n) or WPS.Name(en)
end

local function TranslateLinks(s)
	if not linksSafe then return s end
	return (s:gsub("(|Hitem:(%d+)([^|]*)|h%[)([^%]]*)(%]|h)", function(head, id, params, en, tail)
		local sv = ItemLinkName(id, params, en)
		if not sv or sv == en then return nil end
		local out = head .. sv .. tail
		linkOriginal[out] = head .. en .. tail
		return out
	end))
end

-- Svensk länk -> originallänken (för text som är på väg att skickas).
local function RestoreLinks(text)
	return (text:gsub("|Hitem:[^|]*|h%[[^%]]*%]|h", function(link) return linkOriginal[link] end))
end

-- Shift-klick på en länk i chatten infogar den visade (svenska) länken i den aktiva chattrutan.
-- Byt tillbaka den direkt, annars kan meddelandet inte skickas.
local function AfterInsertLink(text)
	if type(text) ~= "string" or not text:find("|Hitem:", 1, true) or RestoreLinks(text) == text then return end
	local getActive = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
	local editBox = getActive and getActive()
	if not (editBox and editBox.GetText and editBox.SetText) then return end
	local current = editBox:GetText()
	local fixed = RestoreLinks(current)
	if fixed ~= current then editBox:SetText(fixed) end
end

local function Word(s)
	if s:find("|H", 1, true) then return TranslateLinks(s) end -- bara föremålslänkar översätts
	local direct = WPS.Name(s) or WORDS[s]
	if direct then return direct end
	s = s:gsub("(%d+) (%a+)", function(n, unit)
		local sv = MONEY[unit] or TIME[unit:lower()]
		if sv then return n .. " " .. sv end
	end)
	return s
end

---------------------------------------------------------------------------
-- Formatsträng -> Lua-mönster
---------------------------------------------------------------------------

local function Escape(s)
	return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- Returnerar mönster, argumentnummer per fångst, antal bokstavliga tecken (för sortering).
local function Compile(fmt)
	local pat, order, literal, pos, seq = { "^" }, {}, 0, 1, 0
	while true do
		local s, e, num, dollar, conv = fmt:find("%%(%d*)(%$?)[%-%.%d]*([sdfi%%])", pos)
		local text = fmt:sub(pos, (s or 0) - 1)
		if not s then text = fmt:sub(pos) end
		pat[#pat + 1] = Escape(text)
		literal = literal + #text
		if not s then break end
		if conv == "%" then
			pat[#pat + 1] = "%%"
			literal = literal + 1
		else
			seq = seq + 1
			order[#order + 1] = (dollar == "$" and tonumber(num)) or seq
			pat[#pat + 1] = conv == "s" and "(.-)" or "([%d%.,%-]+)"
		end
		pos = e + 1
	end
	pat[#pat + 1] = "$"
	return table.concat(pat), order, literal
end

-- UI.lua använder samma kompilator för gränssnittets formatsträngar ("Sida %d/%d").
WPS.CompileFormat = Compile

local rules = {}

local function BuildRules()
	for key, sv in pairs(TEMPLATES) do
		local fmt = _G[key]
		if type(fmt) == "string" and fmt ~= "" then
			-- Chat events contain the selected form of the client's |4one:many; token.
			local singular = fmt:gsub("|4([^:;]+):[^;]+;", "%1")
			local plural = fmt:gsub("|4[^:;]+:([^;]+);", "%1")
			local variants = singular == plural and { singular } or { singular, plural }
			for _, variant in ipairs(variants) do
				local pat, order, literal = Compile(variant)
				rules[#rules + 1] = { key = key, pat = pat, order = order, literal = literal, sv = sv }
			end
		end
	end
	-- Mest specifika mönstret först, så att t.ex. "%s: %d/%d" inte äter allt.
	table.sort(rules, function(a, b) return a.literal > b.literal end)
end

local function Translate(msg)
	for _, r in ipairs(rules) do
		local caps = { msg:match(r.pat) }
		if caps[1] ~= nil then
			local args = {}
			for i, n in ipairs(r.order) do
				local v = caps[i]
				if QUEST_ARGS[r.key] == n then v = QuestTitle(v) else v = Word(v) end
				args[n] = v
			end
			return (r.sv:gsub("{(%d)}", function(n) return args[tonumber(n)] or "" end))
		end
	end
end

---------------------------------------------------------------------------
-- Filter
---------------------------------------------------------------------------

local isSecret = issecretvalue or function() return false end

-- Samma meddelande filtreras en gång per chattfönster; spara senaste resultatet.
local lastIn, lastOut

local function SystemFilter(_, _, msg, ...)
	if not WPS.On("chat") or type(msg) ~= "string" or isSecret(msg) then return false, msg, ... end
	if msg ~= lastIn then
		local ok, out = pcall(Translate, msg)
		lastIn, lastOut = msg, ok and out or nil
		pcall(function() -- för /wps fel; får aldrig störa chatten
			local recent = WPS.last.chat and WPS.last.chat.lines or {}
			table.insert(recent, 1, { en = msg, sv = lastOut })
			recent[6] = nil
			WPS.Remember("chat", { lines = recent })
		end)
	end
	if lastOut then return false, lastOut, ... end
	return false, msg, ...
end

-- Vanliga varelse-emotes. Klienten sätter in namnet i %s när raden visas.
local EMOTES = {
	["%s attempts to run away in fear!"] = "%s yrittää paeta kauhuissaan!",
	["%s goes into a frenzy!"] = "%s joutuu raivon valtaan!",
	["%s becomes enraged!"] = "%s raivostuu!",
	["%s goes into a berserker rage!"] = "%s käy silmittömän raivon valtaan!",
	["%s calls for help!"] = "%s huutaa apua!",
	["%s flees in terror!"] = "%s pakenee paniikissa!",
}

-- NPC-repliker: byt talarens namn mot det svenska via NPC-ID:t i GUID:en (arg 12).
local function NpcFilter(_, _, msg, author, ...)
	if not WPS.On("npc") then return false, msg, author, ... end
	if type(msg) == "string" and not isSecret(msg) and EMOTES[msg] then msg = EMOTES[msg] end
	local guid = select(10, ...)
	local ok, name = pcall(function()
		if isSecret(guid) or type(guid) ~= "string" then return end
		local unitType, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
		if unitType == "Creature" or unitType == "Vehicle" then
			return WPS.L.npc[tonumber(id)]
		end
	end)
	if ok and name then return false, msg, name, ... end
	return false, msg, author, ...
end

local SYSTEM_EVENTS = {
	"CHAT_MSG_SYSTEM", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_COMBAT_FACTION_CHANGE",
	"CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_SKILL", "CHAT_MSG_TRADESKILLS", "CHAT_MSG_OPENING",
	"CHAT_MSG_COMBAT_MISC_INFO", "CHAT_MSG_COMBAT_HONOR_GAIN",
}
local NPC_EVENTS = {
	"CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_EMOTE",
	"CHAT_MSG_MONSTER_WHISPER", "CHAT_MSG_MONSTER_PARTY", "CHAT_MSG_RAID_BOSS_EMOTE",
	"CHAT_MSG_RAID_BOSS_WHISPER",
}

WPS.Chat = { Translate = function(msg) return Translate(msg) end }

WPS.OnLogin(function()
	local ok = type(ChatFrame_AddMessageEventFilter) == "function"
	WPS.hooks["ChatFrame_AddMessageEventFilter"] = ok
	if not ok then return end
	BuildRules()
	for _, e in ipairs(SYSTEM_EVENTS) do ChatFrame_AddMessageEventFilter(e, SystemFilter) end
	for _, e in ipairs(NPC_EVENTS) do ChatFrame_AddMessageEventFilter(e, NpcFilter) end

	-- Shift-klick-infogning: ChatFrameUtil.InsertLink i nya klienter, ChatEdit_InsertLink i äldre
	-- (där är den andra ett alias som pekar på originalet, så båda hookas).
	local insertHooked = false
	if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then
		insertHooked = pcall(hooksecurefunc, ChatFrameUtil, "InsertLink", AfterInsertLink) or insertHooked
	end
	if type(ChatEdit_InsertLink) == "function" then
		insertHooked = pcall(hooksecurefunc, "ChatEdit_InsertLink", AfterInsertLink) or insertHooked
	end
	linksSafe = insertHooked
	WPS.hooks["Chatt: länkar tillbaka vid infogning"] = insertHooked

	local f = CreateFrame("Frame")
	f:RegisterEvent("QUEST_LOG_UPDATE")
	f:SetScript("OnEvent", RememberQuestLog)
end)
