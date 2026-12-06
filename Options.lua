-- Inställningar: /wis och en panel under Alternativ > AddOns.

local _, WPS = ...

local function Status()
	WPS.Print("Asetukset (muuta komennolla |cffffff00/wis <asetus> on|off|r):")
	for _, c in ipairs(WPS.CATEGORIES) do
		WPS.Print(("  %s: %s – %s"):format(c.key, WPS.db[c.key] and "|cff00ff00päällä|r" or "|cffff4444pois|r", c.label))
	end
	WPS.Print("Komennot: /wis (asetukset), /wis orig (vaihda kieltä), /wis näppäin alt|ctrl|shift|off, /wis diag, /wis status, /wis palaute <kuvaus>, /wis dump, /wis tipdebug on|off")
	local key = WPS.OriginalKeyLabel()
	WPS.Print(key and ("Pidä %s painettuna työkaluvihjeen päällä nähdäksesi englanninkielisen tekstin."):format(key)
		or "Englanninkielisten työkaluvihjeiden näppäin on poissa käytöstä.")
	WPS.Print("Valitse koko käyttöliittymän kielenvaihtonäppäin kohdassa Asetukset > Näppäinsidonnat > Lisäosat.")
end

local function Count(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end

local function Diag()
	local version, build, _, toc = GetBuildInfo()
	WPS.Print("Koontiversio", version, build, "Interface", toc)
	WPS.Print(("Käännösdata: %d tehtävää, %d esinettä, %d loitsua"):format(Count(WPS.L.quest), Count(WPS.L.item), Count(WPS.L.spell)))
	WPS.Print(("Kerättyjä kääntämättömiä vuoropuhelurivejä: %d (tallentuvat komennolla /reload)"):format(
		Count(WPS.db.gossipMissing or {})))
	local names = {}
	for name in pairs(WPS.hooks) do names[#names + 1] = name end
	table.sort(names)
	for _, name in ipairs(names) do
		local state = WPS.hooks[name]
		local label = state == "väntar" and "|cffffff00ODOTTAA|r" or state and "|cff00ff00OK|r     " or "|cffff4444PUUTTUU|r"
		WPS.Print(("  %s %s"):format(label, name))
	end
	if WPS.hooks["QuestLog ScrollBox"] == "väntar" then
		WPS.Print("  (Tehtävälista kytkeytyy käyttöön, kun avaat kartan)")
	end
	if WPS.scrollBoxPath then WPS.Print("  ScrollBox:", WPS.scrollBoxPath) end
	if WPS.hookErr then WPS.Print("  syy:", WPS.hookErr) end
end

---------------------------------------------------------------------------
-- /wis fel: spelaren rapporterar en översättning som blev fel i spelet.
-- Sparar det som senast visades (WPS.last) med kommentaren i WISDB.reports.
-- Spelaren skickar SavedVariables/wow-ikuisesti-suomeksi.lua som GitHub Issue (se CONTRIBUTING.md); underhållaren rättar översättningen.
---------------------------------------------------------------------------

local function CopyTable(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = CopyTable(v) end
	return out
end

local SLOT_LABEL = { tooltip = "työkaluvihje", castbar = "loitsupalkki", gossip = "vuoropuhelu", chat = "keskustelu", quest = "tehtävä" }

local function Describe(slot, d)
	if slot == "tooltip" then
		return ("%s %s: %s"):format(d.kind or "?", tostring(d.id or d.guid or ""), d.lines and d.lines[1] or "")
	elseif slot == "castbar" then
		return ("loitsu %s: %s"):format(tostring(d.id), d.sv or d.en or "")
	elseif slot == "gossip" then
		return ("%s, %d riviä"):format(d.npc or "NPC", d.lines and #d.lines or 0)
	elseif slot == "chat" then
		local first = d.lines and d.lines[1]
		return first and (first.sv or first.en) or ""
	elseif slot == "quest" then
		return ("tehtävä %s"):format(tostring(d.id))
	end
	return ""
end

local function Report(comment)
	WPS.db.reports = WPS.db.reports or {}
	local now, last = time(), {}
	-- Bara det som visats de senaste fem minuterna; äldre är troligen inte det som avses.
	for slot, d in pairs(WPS.last) do
		if d.at and now - d.at <= 300 then last[slot] = CopyTable(d) end
	end
	local r = {
		at = now, date = date("%Y-%m-%d %H:%M"), comment = comment,
		zone = GetZoneText(), subzone = GetSubZoneText(), last = last,
	}
	table.insert(WPS.db.reports, r)
	WPS.Print(("Palaute #%d tallennettu: \"%s\""):format(#WPS.db.reports, comment))
	local newest, newestAt = nil, 0
	for slot, d in pairs(last) do
		WPS.Print(("  %s: %s"):format(SLOT_LABEL[slot] or slot, Describe(slot, d)))
		if d.at > newestAt then newest, newestAt = slot, d.at end
	end
	if not next(last) then
		WPS.Print("  Kerro palautteessa, missä virhe näkyy. Viimeiseltä viideltä minuutilta ei ole havaintoja.")
	elseif newest then
		WPS.Print(("  Viimeksi nähty: %s. Tallennetaan komennolla /reload tai uloskirjautuessa."):format(SLOT_LABEL[newest] or newest))
	end
end

local function Feedback(rest)
	local cmd = rest:lower()
	WPS.db.reports = WPS.db.reports or {}
	if rest == "" then
		WPS.Print("Anna palautetta komennolla |cffffff00/wis palaute <kuvaus>|r.")
		WPS.Print("Komento tallentaa viimeksi näkyneet tekstit. Muut komennot: /wis palaute lista ja /wis palaute kumoa")
	elseif cmd == "lista" then
		if #WPS.db.reports == 0 then WPS.Print("Ei palautteita.") end
		for i, r in ipairs(WPS.db.reports) do
			WPS.Print(("#%d %s %s: %s"):format(i, r.date or "", r.zone or "", r.comment or ""))
		end
	elseif cmd == "kumoa" then
		local r = table.remove(WPS.db.reports)
		WPS.Print(r and ("Poistettiin palaute \"%s\"."):format(r.comment or "") or "Ei poistettavia palautteita.")
	else
		Report(rest)
	end
end

local panel
local boxes = {}
local keyBoxes = {} -- tangenten för engelska i tooltips; fungerar som radioknappar

local function RefreshPanel()
	for key, cb in pairs(boxes) do cb:SetChecked(WPS.db[key] and true or false) end
	for key, cb in pairs(keyBoxes) do cb:SetChecked(WPS.db.origKey == key) end
end

local function SetAll(on)
	for _, c in ipairs(WPS.CATEGORIES) do
		if not c.noall then WPS.db[c.key] = on end
	end
	if WPS.RefreshPlateTitles then WPS.RefreshPlateTitles() end
	RefreshPanel()
end

local function Button(parent, text, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function BuildPanel()
	panel = CreateFrame("Frame")
	panel.name = "WoW ikuisesti suomeksi"

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("WoW ikuisesti suomeksi")

	local intro = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	intro:SetJustifyH("LEFT")
	intro:SetText("Valitse, mitkä tekstit näytetään suomeksi.")

	local y, group = -64, nil
	for _, c in ipairs(WPS.CATEGORIES) do
		if c.group ~= group then
			group = c.group
			if y < -64 then y = y - 8 end
			local head = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			head:SetPoint("TOPLEFT", 16, y)
			head:SetText(group)
			y = y - 20
		end
		local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		cb:SetPoint("TOPLEFT", 20, y)
		cb:SetScript("OnClick", function(self)
			WPS.db[c.key] = self:GetChecked() and true or false
			if c.key == "npc" and WPS.RefreshPlateTitles then WPS.RefreshPlateTitles() end
		end)
		boxes[c.key] = cb
		local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		label:SetPoint("TOPLEFT", cb, "TOPRIGHT", 4, -3)
		label:SetText(c.label)
		local desc = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
		desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
		desc:SetText(c.desc or "")
		y = y - 38
	end

	-- Tangenten som visar engelskan i tooltips medan den hålls, på en rad (panelen är nästan full).
	-- "Allt på/av" rör den inte.
	local keyHead = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	keyHead:SetPoint("TOPLEFT", 16, y - 7)
	keyHead:SetText("Työkaluvihjeet englanniksi:")
	local prev = keyHead
	for _, k in ipairs(WPS.ORIG_KEYS) do
		local rb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		rb:SetPoint("LEFT", prev, "RIGHT", prev == keyHead and 8 or 4, 0)
		rb:SetScript("OnClick", function()
			WPS.db.origKey = k.key
			RefreshPanel()
		end)
		keyBoxes[k.key] = rb
		local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		label:SetPoint("LEFT", rb, "RIGHT", 0, 1)
		label:SetText(k.label)
		prev = label
	end
	y = y - 30

	local on = Button(panel, "Kaikki päälle", 100, function() SetAll(true) end)
	on:SetPoint("TOPLEFT", 20, y - 8)
	local off = Button(panel, "Kaikki pois", 100, function() SetAll(false) end)
	off:SetPoint("LEFT", on, "RIGHT", 8, 0)
	local reload = Button(panel, "Lataa käyttöliittymä uudelleen", 180, function() ReloadUI() end)
	reload:SetPoint("LEFT", off, "RIGHT", 8, 0)

	local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", on, "BOTTOMLEFT", 0, -12)
	hint:SetJustifyH("LEFT")
	hint:SetText("Muutokset näkyvät, kun avaat ikkunan tai työkaluvihjeen uudelleen.\n" ..
		"Näppäinsidonnat löytyvät Lisäosat-kohdasta. Komennot: /wis status ja /wis palaute.")

	panel:SetScript("OnShow", RefreshPanel)
	RefreshPanel()

	if Settings and Settings.RegisterCanvasLayoutCategory then
		WPS.category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
		Settings.RegisterAddOnCategory(WPS.category)
	end
end

WPS.OnLogin(function()
	pcall(BuildPanel)
end)

-- /wis dump: samla engelska gränssnittstexter som syns just nu (se UI.lua,
-- WPS.UIDump). Material för en uppdateringsrunda; hamnar i WISDB.uiDump.
local function Dump(arg)
	if not WPS.UIDump then
		WPS.Print("Tekstien kerääminen ei ole käytettävissä tässä versiossa.")
		return
	end
	WPS.UIDump(arg)
end

SLASH_WIS1 = "/wis"
SlashCmdList.WIS = function(msg)
	if not WPS.db then return end
	-- /wis fel behåller kommentarens versaler, därför före lower().
	local first, rest = (msg or ""):match("^%s*(%S+)%s*(.-)%s*$")
	if first and first:lower() == "palaute" then return Feedback(rest) end
	local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
	if cmd == "" then
		if WPS.category and Settings and Settings.OpenToCategory then
			Settings.OpenToCategory(WPS.category:GetID())
		else
			Status()
		end
	elseif cmd == "status" or cmd == "help" then
		Status()
	elseif cmd == "orig" or cmd == "original" then
		WPS.Toggle()
	elseif cmd == "diag" then
		Diag()
	elseif cmd == "näppäin" or cmd == "key" then
		-- Tangenten som visar engelskan i tooltips: /wis tangent alt|ctrl|shift|av
		local choice = ({ alt = "ALT", ctrl = "CTRL", shift = "SHIFT", off = "NONE", none = "NONE" })[arg]
		if choice then
			WPS.db.origKey = choice
			RefreshPanel()
		end
		local key = WPS.OriginalKeyLabel()
		WPS.Print(key and ("Pidä %s painettuna näyttääksesi työkaluvihjeen englanniksi."):format(key)
			or "Työkaluvihjeen kielenvaihtonäppäin on poissa käytöstä.", "Vaihda näppäintä komennolla /wis näppäin alt|ctrl|shift|off.")
	elseif cmd == "dump" then
		Dump(arg)
	elseif cmd == "tipdebug" then
		-- Tooltiploggen (Tooltips.lua) till WISDB.tipLog. on rensar den gamla loggen.
		if arg == "on" then
			WPS.db.tipDebug, WPS.db.tipLog = true, {}
			WPS.Print("tipdebug: |cff00ff00päällä|r (loki tyhjennetty). Pidä osoitinta virheen kohdalla hetki. Kirjoita sitten /reload tallentaaksesi lokin.")
		elseif arg == "off" then
			WPS.db.tipDebug = nil
			WPS.Print("tipdebug: |cffff4444pois|r. Tallenna loki komennolla /reload. Se tyhjennetään, kun lokitus käynnistetään uudelleen.")
		else
			WPS.Print(("tipdebug: %s, %d riviä lokissa. /wis tipdebug on|off"):format(
				WPS.db.tipDebug and "|cff00ff00päällä|r" or "|cffff4444pois|r", WPS.db.tipLog and #WPS.db.tipLog or 0))
		end
	elseif WPS.db[cmd] ~= nil then
		if arg == "on" or arg == "off" then
			WPS.db[cmd] = arg == "on"
		else
			WPS.db[cmd] = not WPS.db[cmd]
		end
		WPS.Print(cmd, WPS.db[cmd] and "|cff00ff00päällä|r" or "|cffff4444pois|r")
		if cmd == "npc" and WPS.RefreshPlateTitles then WPS.RefreshPlateTitles() end
		RefreshPanel()
	else
		Status()
	end
end
