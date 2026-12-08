-- NPC-dialog: gossipfönstrets hälsning och alternativ, samt questgivarnas hälsning (QUEST_GREETING).
-- Texterna slås upp på samma nyckel som collectorn sparar: "<längd>_<djb2 i hex>" av texten
-- med spelarens namn ersatt av $N. Bara efterhand-ändring av FontStrings, inga ersatta funktioner.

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

-- Texten som den visas -> texten som nyckeln räknas på (\r\n -> \n, spelarens namn -> $N).
local function Normalize(text)
	local norm = text:gsub("\r\n", "\n")
	local name = UnitName("player")
	if name then norm = norm:gsub(EscapePattern(name), "$N") end
	return norm
end

local function Compact(text)
	return text:gsub("%s+", " "):match("^%s*(.-)%s*$")
end

-- Engelsk text som den visas -> svensk text, eller nil.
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

-- FontString -> { en, sv } för den översättning vi själva satte senast. Gör Translate idempotent
-- (samma rad kan passera både Setup-hooken och genomgången) och låter /wps fel visa engelskan.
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

-- Dialograder som saknar översättning samlas i WPSDB.gossipMissing (nyckel -> engelsk text med $N),
-- så att de kan översättas i nästa omgång. Följer med SavedVariables-filen, som /wps fel.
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

-- collect = false för rader som inte är dialog (uppdragstitlar i gossiplistan).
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

-- Uppdragsknappar i gossiplistan (tillgängliga/pågående uppdrag) är inte dialog.
local function IsQuestRow(row)
	local ok, data = pcall(function() return row.GetElementData and row:GetElementData() end)
	local t = ok and type(data) == "table" and data.buttonType
	return t ~= nil and (t == GOSSIP_BUTTON_TYPE_AVAILABLE_QUEST or t == GOSSIP_BUTTON_TYPE_ACTIVE_QUEST)
end

---------------------------------------------------------------------------
-- Gossipfönstret (retail-likt: rader i en ScrollBox)
--
-- ScrollBoxen räknar ut varje rads höjd i förväg (ElementExtentCalculator i GossipFrameShared.lua)
-- med en dold mätknapp och mätram, och placerar raderna efter de höjderna. Översätter vi först när
-- raden visas blir en svensk text som bryts på två rader högre än sin plats och överlappar nästa
-- alternativ (issue #9). Därför översätts texten redan i Setup, som både mätningen och raderna går
-- igenom, och hälsningens mättext hookas så att även den mäts på svenska.
---------------------------------------------------------------------------

local function GossipBox()
	local panel = GossipFrame and (GossipFrame.GreetingPanel or GossipFrame)
	return panel and panel.ScrollBox
end

-- Alternativknapp: efter Blizzards Setup (SetText + Resize). Ny text kräver ny höjd.
local function AfterOptionSetup(button)
	if not WPS.On("gossip") then return end
	local fs = button.GetFontString and button:GetFontString()
	if not fs then return end
	local before = fs:GetText()
	Translate(fs)
	if fs:GetText() ~= before and button.Resize then button:Resize() end
end

-- Hälsningsram: Setup sätter ramens höjd efter textens höjd.
local function AfterGreetingSetup(frame)
	if not WPS.On("gossip") then return end
	local fs = frame.GreetingText
	if not fs then return end
	local before = fs:GetText()
	Translate(fs)
	if fs:GetText() ~= before then frame:SetHeight(fs:GetHeight()) end
end

-- Mixinerna kopieras in i knapparna när de skapas, och det sker först när ett gossipfönster öppnas.
-- Hooken måste därför sitta på mixinen redan när filen laddas, inte vid inloggning.
if GossipOptionButtonMixin and GossipOptionButtonMixin.Setup then
	hooksecurefunc(GossipOptionButtonMixin, "Setup", AfterOptionSetup)
end
if GossipGreetingTextMixin and GossipGreetingTextMixin.Setup then
	hooksecurefunc(GossipGreetingTextMixin, "Setup", AfterGreetingSetup)
end

-- Hälsningens höjd mäts med GreetingText:SetText på en delad ram (inte via Setup). Den ramen
-- skapas vid första gossipfönstret och nås via raddatan; hooka dess SetText en gång.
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
	-- Reserv om Setup-hookarna inte finns i den här klienten.
	Translate(row.GreetingText)
	Note(row.GreetingText)
	-- Alternativknappar: texten ligger på knappen själv eller i en FontString.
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
	-- Första gången mättexten hookas har höjderna redan räknats på engelska: räkna om en gång.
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
	-- Äldre layout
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
		-- Vänta en bildruta så att Blizzard hunnit fylla fönstret.
		C_Timer.After(0, event == "GOSSIP_SHOW" and ApplyGossip or ApplyGreeting)
	end)
	WPS.hooks["Gossip-händelser"] = true
	WPS.hooks["Gossip Setup"] = GossipOptionButtonMixin and GossipOptionButtonMixin.Setup and true or false

	local box = GossipBox()
	if box and box.RegisterCallback then
		local ok = pcall(box.RegisterCallback, box, "OnDataRangeChanged", ApplyGossip, WPS)
		WPS.hooks["Gossip ScrollBox"] = ok
	end
end)
