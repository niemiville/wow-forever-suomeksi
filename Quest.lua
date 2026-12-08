-- Quests: questfönster (NPC-dialog), questlogg och questtracker.
-- Allt görs i efterhand med hooksecurefunc/HookScript: Blizzard sätter engelsk text först,
-- därefter byter vi ut den. Saknas översättning rörs ingenting.

local _, WPS = ...
local L = WPS.L.quest
local isSecret = issecretvalue or function() return false end

local function Get(id)
	if isSecret(id) or type(id) ~= "number" or id <= 0 then return nil end
	return L[id]
end

local function SetText(fs, text)
	if fs and text and fs.SetText and fs:IsShown() then
		fs:SetText(WPS.Expand(text))
	end
end

local translatedDialogue = setmetatable({}, { __mode = "k" })

local function SetDialogue(fs, id, field, fallback)
	local variants = WPS.L.quest_dialogue
	local source = variants and fs and fs.GetText and fs:GetText()
	if not isSecret(source) and type(source) == "string" then
		local prefix = id .. ":" .. field .. ":"
		local previous = translatedDialogue[fs]
		if previous and previous.prefix == prefix and previous.text == source then return end
		translatedDialogue[fs] = nil
		local compact = source:gsub("%$[Bb]", "\n"):gsub("%s+", " "):match("^%s*(.-)%s*$")
		local translation = variants[prefix .. compact]
		if translation and fs:IsShown() then
			SetText(fs, translation)
			translatedDialogue[fs] = { prefix = prefix, text = fs:GetText() }
			return
		end
	end
	SetText(fs, fallback)
end

-- Målantal: "$1oa" är klientens egen platshållare för antal för mål 1, 2 ...
-- Klienten räknar ut den för engelska texten men inte för vår svenska, så vi tar värdet från
-- loggens mål, annars från siffrorna i den engelska texten. Går det inte: nil (engelskan visas).
local function ObjectiveCounts(text, id, english)
	local wanted = {}
	for n in text:gmatch("%$(%d+)oa") do wanted[tonumber(n)] = true end
	local count = 0
	for _ in pairs(wanted) do count = count + 1 end

	local values = {}
	local objectives = id and C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
	if type(objectives) == "table" and #objectives > 0 then
		for n in pairs(wanted) do
			local o = objectives[n]
			if o and o.numRequired and o.numRequired > 0 then values[n] = o.numRequired end
		end
	end

	local missing = false
	for n in pairs(wanted) do
		if not values[n] then missing = true end
	end
	if missing then
		values = {}
		if isSecret(english) or type(english) ~= "string" then return nil end
		local numbers = {}
		for d in english:gmatch("%d+") do numbers[#numbers + 1] = d end
		if #numbers ~= count then return nil end
		-- A description can mention a single count for an objective other than the first.
		for n in pairs(wanted) do values[n] = numbers[count == 1 and 1 or n] end
		for n in pairs(wanted) do
			if not values[n] then return nil end
		end
	end
	return values
end

local function ExpandObjectives(text, id, english)
	if not text:find("%$%d+oa") then return text end
	local values = ObjectiveCounts(text, id, english)
	if not values then return nil end
	return (text:gsub("%$(%d+)oa", function(n) return tostring(values[tonumber(n)]) end))
end

-- Målrad: "#/# Murlocfena" + engelsk rad "3/10 Murloc Fin" -> "3/10 Murlocfena".
local function ObjectiveLine(q, index, english, id)
	if isSecret(english) or type(english) ~= "string" then return nil end
	local tl = q.l and q.l[index]
	if not tl then
		local translated = WPS.QuestObjectiveText(english)
		if translated then return translated end
		local prefix, visible = english:match("^(%s*%-?%s*)(.-)%.%.%.%s*$")
		if not prefix then prefix, visible = english:match("^(%s*%-?%s*)(.-)…%s*$") end
		if not visible or visible == "" or not C_QuestLog then return end
		if index == "Waypoint" and C_QuestLog.GetNextWaypointText then
			local full = C_QuestLog.GetNextWaypointText(id)
			if type(full) == "string" and not isSecret(full) and full:sub(1, #visible) == visible then
				translated = WPS.QuestObjectiveText(full)
				if translated then return prefix .. translated end
			end
		end
		if not C_QuestLog.GetQuestObjectives then return end
		for _, objective in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
			local full = objective.text
			if type(full) == "string" and not isSecret(full) and full:sub(1, #visible) == visible then
				translated = WPS.QuestObjectiveText(full)
				if translated then return prefix .. translated end
			end
		end
		return nil
	end
	local a, b = english:match("(%d+)%s*/%s*(%d+)")
	local hasProgress = tl:find("#/#", 1, true) ~= nil
	if (a ~= nil) ~= hasProgress then return nil end
	if a then tl = tl:gsub("#/#", a .. "/" .. b) end
	return tl
end

-- Match the live label, rather than assuming tracker line order or replacing the count.
function WPS.QuestObjectiveText(text)
	local translated = WPS.L.qtext[text]
	if translated then return translated end
	local prefix, progress, gap, name, suffix =
		text:match("^(%s*%-?%s*)(%d+%s*/%s*%d+)(%s+)(.-)(%s*)$")
	if prefix then
		local line = WPS.L.qtext["#/# " .. name]
		if line then return prefix .. line:gsub("#/#", progress, 1) .. suffix end
		local label = WPS.L.names_item and WPS.L.names_item[name]
		if label then return prefix .. progress .. gap .. label .. suffix end
		local creature = name:match("^(.+) slain$")
		local creatures = WPS.L.objectiveKills
		if creature and creatures and creatures[creature] then
			return prefix .. progress .. gap .. creatures[creature] .. suffix
		end
	end
	local label, progress = text:match("^(.-)(: %d+%s*/%s*%d+)$")
	local item = label and WPS.L.names_item and WPS.L.names_item[label]
	if item then return item .. progress end
	local marker, body, tail = text:match("^(%s*•%s*)(.-)(%s*)$")
	if not marker then marker, body, tail = text:match("^(%s*%-?%s*)(.-)(%s*)$") end
	local clean = body:gsub("\194\160", " "):gsub("%s+", " ")
	translated = WPS.L.qtext[clean] or WPS.L.qtext[clean .. "."]
	if translated then return marker .. translated .. tail end
end

local function QuestHeader(fs, quest)
	if not (fs and fs.GetText and quest.t) then return end
	local original = fs:GetText()
	if isSecret(original) or type(original) ~= "string" or original == "" then return end
	local color, title, reset = original:match("^(|c%x%x%x%x%x%x%x%x)(.-)(|r)$")
	local prefix = (title or original):match("^(%[[^%]]+%]%s*)") or ""
	local translated = (color or "") .. prefix .. quest.t .. (reset or "")
	if original ~= translated then fs:SetText(translated) end
end

---------------------------------------------------------------------------
-- Questfönster och detaljvyn i questloggen (delar QuestInfo)
---------------------------------------------------------------------------

local function CurrentQuestID()
	if QuestInfoFrame and QuestInfoFrame.questLog then
		return C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
	end
	return GetQuestID and GetQuestID()
end

local function ApplyQuestInfo()
	if not WPS.On("quest") then return end
	local id = CurrentQuestID()
	WPS.Remember("quest", { id = id, en = QuestInfoTitleHeader and QuestInfoTitleHeader:GetText(), translated = Get(id) ~= nil })
	local q = Get(id)
	if not q then return end
	SetText(QuestInfoTitleHeader, q.t)
	if q.d and QuestInfoDescriptionText then
		local text = ExpandObjectives(q.d, id, QuestInfoDescriptionText:GetText())
		SetText(QuestInfoDescriptionText, text)
	end
	if q.o and QuestInfoObjectivesText then
		local english = QuestInfoObjectivesText:GetText()
		local text = ExpandObjectives(q.o, id, english)
		if text then SetText(QuestInfoObjectivesText, text) end
	end
	SetDialogue(QuestInfoRewardText, id, "c", q.c)

	if QuestInfoFrame and QuestInfoFrame.questLog and C_QuestLog.GetQuestObjectives then
		local objectives = C_QuestLog.GetQuestObjectives(id)
		for i = 1, #(objectives or {}) do
			local fs = _G["QuestInfoObjective" .. i]
			local text = fs and fs:IsShown() and ObjectiveLine(q, i, fs:GetText(), id)
			if text then fs:SetText(text) end
		end
	end
end

local function ApplyDialog()
	if not WPS.On("quest") then return end
	local id = GetQuestID and GetQuestID()
	WPS.Remember("quest", { id = id, translated = Get(id) ~= nil })
	local q = Get(id)
	if not q then return end
	SetText(QuestProgressTitleText, q.t)
	SetDialogue(QuestProgressText, id, "p", q.p)
	SetText(QuestInfoTitleHeader, q.t)
	SetDialogue(QuestInfoRewardText, id, "c", q.c)
end

---------------------------------------------------------------------------
-- Questlogg: listan till vänster
---------------------------------------------------------------------------

local function TranslateLogButton(button)
	local id = button.questID
	if not id and button.GetElementData then
		local data = button:GetElementData()
		id = data and (data.questID or (data.info and data.info.questID))
	end
	local q = Get(id)
	local fs = button.Text or button.text
	if q then QuestHeader(fs, q) end
end

local function FindLogBox()
	local candidates = {
		QuestMapFrame and QuestMapFrame.QuestsFrame and QuestMapFrame.QuestsFrame.ScrollBox,
		QuestScrollFrame and QuestScrollFrame.ScrollBox,
		QuestLogFrame and QuestLogFrame.ScrollBox,
	}
	for _, box in pairs(candidates) do
		if type(box) == "table" and box.ForEachFrame then return box end
	end
	-- Okänd struktur i denna klient: sök bland questkartans underobjekt efter en ScrollBox.
	local seen = {}
	local function Search(obj, depth, path)
		if type(obj) ~= "table" or seen[obj] or depth > 4 then return end
		seen[obj] = true
		if obj.ForEachFrame and obj.RegisterCallback then return obj, path end
		for key, child in pairs(obj) do
			if type(key) == "string" and type(child) == "table" and child ~= obj then
				local box, where = Search(child, depth + 1, path .. "." .. key)
				if box then return box, where end
			end
		end
	end
	for _, root in ipairs({ "QuestMapFrame", "QuestScrollFrame" }) do
		local box, where = Search(_G[root], 0, root)
		if box then return box, where end
	end
end

local function ApplyQuestLogList()
	if not WPS.On("quest") then return end
	local box = FindLogBox()
	if box then box:ForEachFrame(TranslateLogButton) end
end

---------------------------------------------------------------------------
-- Questtracker
---------------------------------------------------------------------------

local function TranslateBlock(block)
	if not WPS.On("quest") or not block or (block.IsForbidden and block:IsForbidden())
		or (InCombatLockdown() and block.IsProtected and block:IsProtected()) then return end
	local id = block.id or block.questID
	local q = Get(id)
	if not q then return end
	local header = block.HeaderText or block.headerText
	QuestHeader(header, q)

	local lines = block.usedLines or block.lines
	if lines then
		for key, line in pairs(lines) do
			local fs = type(line) == "table" and (line.Text or line.text)
			if fs and fs.GetText and line.used ~= false
				and not (line.IsForbidden and line:IsForbidden()) then
				local text = ObjectiveLine(q, key, fs:GetText(), id)
				if text then fs:SetText(text) end
			end
		end
	end
end

local function ApplyTracker()
	if not WPS.On("quest") then return end
	local module = QuestObjectiveTracker
	if not (module and module.usedBlocks) then return end
	for _, blocks in pairs(module.usedBlocks) do
		if type(blocks) == "table" then
			if blocks.id or blocks.questID then
				pcall(TranslateBlock, blocks)
			else
				for _, block in pairs(blocks) do
					if type(block) == "table" then pcall(TranslateBlock, block) end
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Koppla in hookarna
---------------------------------------------------------------------------

local function Hook(name, target, method, fn)
	local ok = pcall(function()
		if method then
			hooksecurefunc(target, method, fn)
		else
			hooksecurefunc(name, fn)
		end
	end)
	WPS.hooks[name] = ok
end

local function HookShow(name, frame, fn)
	local ok = frame and pcall(frame.HookScript, frame, "OnShow", fn)
	WPS.hooks[name] = ok and true or false
end

WPS.OnLogin(function()
	Hook("QuestInfo_Display", nil, nil, ApplyQuestInfo)
	Hook("QuestLogQuests_Update", nil, nil, ApplyQuestLogList)

	-- Rullar man i listan återanvänds knapparna, så vi lyssnar också på ScrollBox.
	-- Rutan kan skapas först när questkartan öppnas, så vi provar igen då.
	local registered, mapOpened = false, false
	local function RegisterScroll()
		if registered then return end
		local box, where = FindLogBox()
		if not (box and box.RegisterCallback) then
			WPS.hookErr = mapOpened and "ingen ScrollBox hittades under QuestMapFrame/QuestScrollFrame" or nil
			WPS.hooks["QuestLog ScrollBox"] = mapOpened and false or "väntar"
			return
		end
		WPS.scrollBoxPath = where
		local ok, err = pcall(function()
			box:RegisterCallback("OnUpdate", ApplyQuestLogList, WPS)
			box:RegisterCallback("OnDataRangeChanged", ApplyQuestLogList, WPS)
		end)
		registered = ok
		WPS.hooks["QuestLog ScrollBox"] = ok
		WPS.hookErr = not ok and tostring(err) or nil
	end
	RegisterScroll()
	if QuestMapFrame and QuestMapFrame.HookScript then
		pcall(QuestMapFrame.HookScript, QuestMapFrame, "OnShow", function()
			mapOpened = true
			RegisterScroll()
			C_Timer.After(0, ApplyQuestLogList)
		end)
	end

	if QuestObjectiveTracker then
		Hook("QuestObjectiveTracker:DoQuestObjectives", QuestObjectiveTracker, "DoQuestObjectives",
			function(_, block) pcall(TranslateBlock, block) end)
		Hook("QuestObjectiveTracker:Update", QuestObjectiveTracker, "Update", ApplyTracker)
		Hook("QuestObjectiveTracker:UpdateSingle", QuestObjectiveTracker, "UpdateSingle", ApplyTracker)
		Hook("QuestObjectiveTracker:EndLayout", QuestObjectiveTracker, "EndLayout", ApplyTracker)
	else
		WPS.hooks["QuestObjectiveTracker"] = false
	end

	HookShow("QuestFrameProgressPanel", QuestFrameProgressPanel, function() C_Timer.After(0, ApplyDialog) end)
	HookShow("QuestFrameRewardPanel", QuestFrameRewardPanel, function() C_Timer.After(0, ApplyDialog) end)

	local events = CreateFrame("Frame")
	for _, e in ipairs({ "QUEST_PROGRESS", "QUEST_COMPLETE" }) do pcall(events.RegisterEvent, events, e) end
	events:SetScript("OnEvent", function() C_Timer.After(0, ApplyDialog) end)
	WPS.hooks["Quest-händelser"] = true
end)
