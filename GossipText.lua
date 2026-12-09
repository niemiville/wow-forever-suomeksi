-- Translate NPC greetings, options, and QUEST_GREETING text through FontString hooks.
-- Dialogue keys use the normalized text length and djb2 hash, with the player name replaced by $N.

local _, WPS = ...
local isSecret = issecretvalue or function() return false end

local function Key(s)
	local h = 5381
	for i = 1, #s do
		h = (h * 33 + s:byte(i)) % 4294967296
	end
	return ("%d_%08x"):format(#s, h)
end

local function EscapePattern(s)
	return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- Normalize CRLF to LF and replace the player name with $N before hashing.
local function Normalize(text)
	local norm = text:gsub("\r\n", "\n")
	local name = UnitName("player")
	if name then norm = norm:gsub(EscapePattern(name), "$N") end
	return norm
end

local function Compact(text)
	return text:gsub("%s+", " "):match("^%s*(.-)%s*$")
end

-- Look up the Finnish translation for the displayed source.
local function Lookup(text)
	if type(text) ~= "string" or isSecret(text) or text == "" then return end
	local source = Normalize(text)
	local sv = WPS.L.gossip[Key(source)]
	if not sv then
		local compact = Compact(source)
		if compact ~= source then sv = WPS.L.gossip[Key(compact)] end
		if not sv and WPS.L.gossip_templates then
			for template, translation in pairs(WPS.L.gossip_templates) do
				if Compact(WPS.Expand(template, true)):lower() == compact:lower() then
					sv = translation
					break
				end
			end
		end
	end
	return sv and WPS.Expand(sv)
end

-- Track the last translation on each FontString to handle overlapping hooks and retain the source for reports.
local done = setmetatable({}, { __mode = "k" })

local function Translate(fs)
	if not (fs and fs.GetText and fs.SetText) then return end
	local text = fs:GetText()
	local d = done[fs]
	if d and d.sv == text then return end
	local sv = Lookup(text)
	if sv then
		done[fs] = { en = text, sv = sv }
		fs:SetText(sv)
	else
		done[fs] = nil
	end
end

local seen -- rader i det fönster som visas just nu, för /wps fel

-- Save untranslated dialogue in WISDB.gossipMissing for review, with the player name replaced by $N.
local MISSING_MAX = 500

local function RememberMissing(key, norm)
	local db = WPS.db
	if not db then return end
	local t = db.gossipMissing or {}
	db.gossipMissing = t
	if t[key] then return end
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	if n < MISSING_MAX then t[key] = norm end
end

-- Disable collection when translating a quest title instead of dialogue.
local function Note(fs, collect)
	if not (seen and fs and fs.GetText) then return end
	local en, sv = fs:GetText(), nil
	local d = done[fs]
	if d and d.sv == en then en, sv = d.en, d.sv end
	if type(en) == "string" and en ~= "" then
		local norm = Normalize(en)
		local key = Key(norm)
		seen[#seen + 1] = { key = key, en = en, sv = sv }
		if not sv and collect ~= false then RememberMissing(key, norm) end
	end
end

-- Quest buttons in the dialogue list use quest titles.
local function IsQuestRow(row)
	local ok, data = pcall(function() return row.GetElementData and row:GetElementData() end)
	local t = ok and type(data) == "table" and data.buttonType
	return t ~= nil and (t == GOSSIP_BUTTON_TYPE_AVAILABLE_QUEST or t == GOSSIP_BUTTON_TYPE_ACTIVE_QUEST)
end

---------------------------------------------------------------------------
-- Dialogue in the ScrollBox layout
--
-- The ScrollBox measures each row with hidden widgets before placement. Translate in Setup, which runs
-- for both measurement and display, and hook the shared greeting measure. This accounts for Finnish
-- line wrapping and keeps dialogue rows from overlapping.
---------------------------------------------------------------------------

local function GossipBox()
	local panel = GossipFrame and (GossipFrame.GreetingPanel or GossipFrame)
	return panel and panel.ScrollBox
end

-- Resize the choice button after changing the value set by Blizzard’s Setup.
local function AfterOptionSetup(button)
	if not WPS.On("gossip") then return end
	local fs = button.GetFontString and button:GetFontString()
	if not fs then return end
	local before = fs:GetText()
	Translate(fs)
	if fs:GetText() ~= before and button.Resize then button:Resize() end
end

-- The greeting frame derives its height from the text during Setup.
local function AfterGreetingSetup(frame)
	if not WPS.On("gossip") then return end
	local fs = frame.GreetingText
	if not fs then return end
	local before = fs:GetText()
	Translate(fs)
	if fs:GetText() ~= before then frame:SetHeight(fs:GetHeight()) end
end

-- Install the hooks on the mixins at load time, before they are copied to dialogue buttons.
if GossipOptionButtonMixin and GossipOptionButtonMixin.Setup then
	hooksecurefunc(GossipOptionButtonMixin, "Setup", AfterOptionSetup)
end
if GossipGreetingTextMixin and GossipGreetingTextMixin.Setup then
	hooksecurefunc(GossipGreetingTextMixin, "Setup", AfterGreetingSetup)
end

-- The greeting height calculation uses GreetingText:SetText on a shared frame.
-- Hook that frame once after finding it through the row data.
local measureHooked = setmetatable({}, { __mode = "k" })

local function HookMeasureText(fs)
	if not (fs and fs.SetText) or measureHooked[fs] then return false end
	measureHooked[fs] = true
	hooksecurefunc(fs, "SetText", function(self)
		if WPS.On("gossip") then Translate(self) end
	end)
	return true
end

local function TranslateRow(row)
	-- Fallback for clients without the Setup hooks.
	Translate(row.GreetingText)
	Note(row.GreetingText)
	-- A choice button can hold its text directly or in a FontString.
	local fs = row.GetFontString and row:GetFontString()
	if fs then
		local before = fs:GetText()
		Translate(fs)
		if fs:GetText() ~= before and row.Resize then pcall(row.Resize, row) end
		Note(fs, not IsQuestRow(row))
	end
	if row.Text and row.Text ~= fs then
		Translate(row.Text)
		Note(row.Text)
	end
end

local function ApplyGossip()
	if not WPS.On("gossip") then return end
	local box = GossipBox()
	-- Recalculate heights once after hooking the measuring text for the first time.
	if box and box.ForEachElementData and box.Rebuild then
		local hooked = false
		pcall(box.ForEachElementData, box, function(data)
			local frame = type(data) == "table" and data.greetingTextFrame
			if frame and HookMeasureText(frame.GreetingText) then hooked = true end
		end)
		if hooked then
			pcall(box.Rebuild, box, ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or true)
		end
	end
	seen = {}
	if box and box.ForEachFrame then
		box:ForEachFrame(function(row) pcall(TranslateRow, row) end)
	end
	-- Legacy layout
	Translate(GossipGreetingText)
	Note(GossipGreetingText)
	WPS.Remember("gossip", { npc = UnitName("npc"), lines = seen })
	seen = nil
end

local function ApplyGreeting()
	if not WPS.On("gossip") then return end
	seen = {}
	local fs = GreetingText or (QuestFrameGreetingPanel and QuestFrameGreetingPanel.GreetingText)
	Translate(fs)
	Note(fs)
	WPS.Remember("gossip", { npc = UnitName("npc"), lines = seen })
	seen = nil
end

WPS.OnLogin(function()
	local f = CreateFrame("Frame")
	f:RegisterEvent("GOSSIP_SHOW")
	f:RegisterEvent("QUEST_GREETING")
	f:SetScript("OnEvent", function(_, event)
		-- Wait a frame for the client to populate the window.
		C_Timer.After(0, event == "GOSSIP_SHOW" and ApplyGossip or ApplyGreeting)
	end)
	WPS.hooks["Gossip events"] = true
	WPS.hooks["Gossip Setup"] = GossipOptionButtonMixin and GossipOptionButtonMixin.Setup and true or false

	local box = GossipBox()
	if box and box.RegisterCallback then
		local ok = pcall(box.RegisterCallback, box, "OnDataRangeChanged", ApplyGossip, WPS)
		WPS.hooks["Gossip ScrollBox"] = ok
	end
end)
