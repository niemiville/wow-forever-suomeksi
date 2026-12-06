-- Castbars, namn på enhetsramar/namnplattor och zonnamn.
-- Bara HookScript/hooksecurefunc. Vi skriver om text i FontStrings efter att Blizzard satt den;
-- FontStrings är inte skyddade, så det påverkar inte secure-kod.
-- Allt körs i pcall: klienten kan lämna ut "hemliga" värden (t.ex. i instanser).

local _, WPS = ...

local isSecret = issecretvalue or function() return false end

-- Castbaren visar en pågående handling: castbar-formen (c, t.ex. "Flår") går före namnet (n, "Flåning").
local function CastName(id)
	local t = id and WPS.L.spell[id]
	return t and (t.c or t.n)
end

local function NpcID(unit)
	local guid = UnitGUID(unit)
	if not guid or isSecret(guid) then return end
	local unitType, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	if unitType == "Creature" or unitType == "Vehicle" then
		return tonumber(id)
	end
end

---------------------------------------------------------------------------
-- Castbars
---------------------------------------------------------------------------

local function BarText(bar)
	return bar.Text or bar.text or (bar.GetName and bar:GetName() and _G[bar:GetName() .. "Text"])
end

-- Läser vad enheten kastar just nu och byter bara texten om den är det engelska
-- spellnamnet, så att "Interrupted"/"Failed" och andra addons text lämnas i fred.
local function UpdateBar(bar)
	if not WPS.On("spell") then return end
	local unit = bar.unit
	local fs = BarText(bar)
	if not (unit and fs and bar:IsShown()) then return end
	local name, text, _, _, _, _, _, _, spellID = UnitCastingInfo(unit)
	if not name then
		local _
		name, text, _, _, _, _, _, spellID = UnitChannelInfo(unit)
	end
	if not name or isSecret(name) or isSecret(spellID) then return end
	local sv = CastName(spellID) or (WPS.L.names_spell and WPS.L.names_spell[name])
	local shown = fs:GetText()
	if sv and (shown == name or shown == text) then fs:SetText(sv) end
	if unit == "player" or unit == "pet" then
		WPS.Remember("castbar", { id = spellID, en = text or name, sv = fs:GetText() })
	end
end

local hookedBars, hookedCastText = {}, {}
local function HookBar(bar, label)
	if not bar or hookedBars[bar] or not bar.HookScript then return false end
	hookedBars[bar] = true
	bar:HookScript("OnEvent", function(self) pcall(UpdateBar, self) end)
	bar:HookScript("OnShow", function(self) pcall(UpdateBar, self) end)
	local fs = label and BarText(bar)
	if fs and not hookedCastText[fs] then
		hookedCastText[fs] = true
		pcall(hooksecurefunc, fs, "SetText", function(self, original)
			if not WPS.On("ui") or isSecret(original) then return end
			if original == "Interrupted" or original == "Failed" then
				local translated = WPS.L.ui[original]
				if translated and translated ~= original then self:SetText(translated) end
			end
		end)
	end
	if label then WPS.hooks["Castbar: " .. label] = true end
	return true
end

local function HookNamePlateBar(unit)
	local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
	local uf = plate and plate.UnitFrame
	if uf then HookBar(uf.castBar or uf.CastBar) end
end

-- The original world text is drawn by the game. Lua can add text to an active UI nameplate.
local plateTitles = {}

local function HidePlateTitle(unit)
	local label = plateTitles[unit]
	if label then label:Hide() end
end

local function UpdatePlateTitle(unit)
	if type(unit) ~= "string" or isSecret(unit) or not unit:match("^nameplate%d+$") then return end
	HidePlateTitle(unit)
	if not (WPS.On("npc") and C_NamePlate and C_NamePlate.GetNamePlateForUnit
		and UnitIsFriend("player", unit))
		or UnitIsPlayer(unit) then return end
	if UnitShouldDisplayName and not UnitShouldDisplayName(unit) then return end
	local plate = C_NamePlate.GetNamePlateForUnit(unit)
	if not plate or plate:IsForbidden() or (InCombatLockdown() and plate:IsProtected()) then return end

	local titles = WPS.L.npc_titles
	local known = WPS.L.npc_title_source
	local translated = titles and known and titles[known[tostring(NpcID(unit))]]
	if not translated and C_TooltipInfo and C_TooltipInfo.GetUnit then
		local ok, tooltip = pcall(C_TooltipInfo.GetUnit, unit)
		local lines = ok and tooltip and tooltip.lines or {}
		for index = 2, #lines do
			local original = lines[index].leftText
			if type(original) == "string" and not isSecret(original) then
				local clean = original:match("^<(.*)>$") or original
				translated = titles and titles[clean]
				if translated then break end
			end
		end
	end
	if not translated then return end

	local label = plateTitles[unit]
	if not label then
		label = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		label:SetTextColor(0, 1, 0)
		label:SetShadowOffset(1, -1)
		plateTitles[unit] = label
	end
	label:ClearAllPoints()
	label:SetPoint("TOP", plate, "BOTTOM", 0, -2)
	label:SetText("<" .. translated .. ">")
	label:Show()
end

---------------------------------------------------------------------------
-- Namn på målram, fokus och namnplattor
---------------------------------------------------------------------------

local function UpdateUnitName(frame)
	if not WPS.On("npc") then return end
	local unit = frame.unit or frame.displayedUnit
	local fs = frame.name or frame.Name
	if not (unit and fs and fs.SetText) or isSecret(unit) then return end
	local sv = WPS.L.npc[NpcID(unit)]
	if sv then fs:SetText(sv) end
end

local function UpdateTargetNames()
	for _, f in ipairs({ TargetFrame, FocusFrame, TargetFrameToT, FocusFrameToT }) do
		if f then
			-- Retail-lik ram: namnet ligger djupare än f.name.
			local content = f.TargetFrameContent and f.TargetFrameContent.TargetFrameContentMain
			local fs = f.name or (content and content.Name)
			if fs and f.unit then pcall(UpdateUnitName, { unit = f.unit, name = fs }) end
		end
	end
end

---------------------------------------------------------------------------
-- Zonnamn (stor text vid områdesbyte, minikartan)
---------------------------------------------------------------------------

local busy, hookedZones = {}, {}
local function HookZoneString(fs, label)
	if not (fs and fs.SetText) or hookedZones[fs] then return false end
	hookedZones[fs] = true
	hooksecurefunc(fs, "SetText", function(self, text)
		if busy[self] or not WPS.On("zone") or type(text) ~= "string" or isSecret(text) then return end
		local sv = WPS.L.zone and WPS.L.zone[text] or WPS.Name(text)
		if sv and sv ~= text then
			busy[self] = true
			self:SetText(sv)
			busy[self] = nil
		end
	end)
	WPS.hooks["Zonnamn: " .. label] = true
	-- Texten kan redan vara satt innan vi hann koppla in oss.
	local current = fs:GetText()
	if current then fs:SetText(current) end
	return true
end

---------------------------------------------------------------------------

WPS.OnLogin(function()
	HookBar(PlayerCastingBarFrame, "pelaaja")
	HookBar(CastingBarFrame, "perinteinen")
	HookBar(TargetFrameSpellBar, "kohde")
	HookBar(FocusFrameSpellBar)
	HookBar(PetCastingBarFrame)

	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_TARGET_CHANGED")
	events:RegisterEvent("UNIT_NAME_UPDATE")
	-- Run after the current event has reached the stock cast bar.
	local playerCast = CreateFrame("Frame")
	for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_EMPOWER_START" }) do
		pcall(playerCast.RegisterUnitEvent, playerCast, event, "player")
	end
	playerCast:SetScript("OnEvent", function()
		C_Timer.After(0, function()
			if PlayerCastingBarFrame then pcall(UpdateBar, PlayerCastingBarFrame) end
			if CastingBarFrame and CastingBarFrame ~= PlayerCastingBarFrame then pcall(UpdateBar, CastingBarFrame) end
		end)
	end)
	pcall(events.RegisterEvent, events, "PLAYER_FOCUS_CHANGED")
	pcall(events.RegisterEvent, events, "NAME_PLATE_UNIT_ADDED")
	pcall(events.RegisterEvent, events, "NAME_PLATE_UNIT_REMOVED")
	local function RefreshPlateTitles()
		for _, label in pairs(plateTitles) do label:Hide() end
		if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
		for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
			if not plate:IsForbidden() then
				local frame = plate.UnitFrame
				pcall(UpdatePlateTitle, plate.namePlateUnitToken or (frame and (frame.unit or frame.displayedUnit)))
			end
		end
	end
	events:SetScript("OnEvent", function(_, event, unit)
		if event == "NAME_PLATE_UNIT_ADDED" then
			pcall(HookNamePlateBar, unit)
			pcall(UpdatePlateTitle, unit)
		elseif event == "NAME_PLATE_UNIT_REMOVED" then
			pcall(HidePlateTitle, unit)
		else
			if event == "UNIT_NAME_UPDATE" then pcall(UpdatePlateTitle, unit) end
			C_Timer.After(0, UpdateTargetNames)
		end
	end)
	RefreshPlateTitles()
	WPS.RefreshPlateTitles = RefreshPlateTitles

	if type(CompactUnitFrame_UpdateName) == "function" then
		hooksecurefunc("CompactUnitFrame_UpdateName", function(frame)
			if frame.unit and type(frame.unit) == "string" and frame.unit:find("^nameplate") then
				pcall(UpdateUnitName, frame)
			end
		end)
		WPS.hooks["Namnplattor (CompactUnitFrame_UpdateName)"] = true
	end
	if type(UnitFrame_Update) == "function" then
		hooksecurefunc("UnitFrame_Update", function(frame) pcall(UpdateUnitName, frame) end)
	end

	HookZoneString(ZoneTextString, "alue")
	HookZoneString(SubZoneTextString, "osa-alue")
	HookZoneString(MinimapZoneText, "minikartta")
	HookZoneString(MinimapCluster and MinimapCluster.ZoneTextButton and MinimapCluster.ZoneTextButton.Text, "minikartan painike")
end)
