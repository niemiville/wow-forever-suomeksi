-- Wow på Svenska – kärna: inställningar, hjälpfunktioner och gemensamma uppslag.
-- Principer: bara hooksecurefunc/HookScript, aldrig ersätta Blizzards funktioner.
-- Saknas en översättning lämnas den engelska texten orörd.

local ADDON, WPS = ...

WPS.L = { quest = {}, item = {}, spell = {}, gossip = {}, npc = {}, zone = {}, ui = {}, ui_tooltip = {}, names = {}, qtext = {} }
WPS.hooks = {}          -- namn -> true/false, visas av /wps diag
WPS.showOriginal = false -- växlas med tangenten, gäller bara denna session
WPS.last = {}           -- det som senast visades per ställe, för /wps fel

-- Sparar vad som senast visades på ett ställe (tooltip, castbar, gossip, chat, quest).
-- data innehåller id:n och både engelsk (en) och svensk (sv) text, så att en rapport
-- från /wps fel går att spåra tillbaka till rätt översättning.
function WPS.Remember(slot, data)
	data.at = time()
	WPS.last[slot] = data
end

local DEFAULTS = { quest = true, gossip = true, item = true, spell = true, npc = true, zone = true, chat = true, ui = true, uimenu = true, meters = false, origKey = "ALT" }

-- Tangenten som visar engelskan i tooltips medan den hålls (inställningspanelen, /wps tangent).
-- NONE stänger av funktionen.
WPS.ORIG_KEYS = {
	{ key = "ALT", label = "Alt", down = function() return IsAltKeyDown and IsAltKeyDown() end },
	{ key = "CTRL", label = "Ctrl", down = function() return IsControlKeyDown and IsControlKeyDown() end },
	{ key = "SHIFT", label = "Shift", down = function() return IsShiftKeyDown and IsShiftKeyDown() end },
	{ key = "NONE", label = "Pois" },
}

local function OrigKey()
	local want = WPS.db and WPS.db.origKey or "ALT"
	for _, k in ipairs(WPS.ORIG_KEYS) do
		if k.key == want then return k end
	end
	return WPS.ORIG_KEYS[1]
end

-- Hålls den valda tangenten nere just nu?
function WPS.OriginalKeyDown()
	local k = OrigKey()
	return k.down and k.down() and true or false
end

-- Gäller MODIFIER_STATE_CHANGED (LALT, RCTRL, LSHIFT ...) den valda tangenten?
function WPS.IsOriginalModifier(key)
	local k = OrigKey()
	return k.down ~= nil and type(key) == "string" and key:sub(2) == k.key
end

-- Namnet på den valda tangenten, för hjälptexter ("Alt"), eller nil om funktionen är av.
function WPS.OriginalKeyLabel()
	local k = OrigKey()
	return k.down and k.label or nil
end

-- Rutorna i inställningspanelen (Options.lua) och /wps <namn> on|off. group styr rubriken i panelen.
WPS.CATEGORIES = {
	{ key = "quest", group = "Sisältö", label = "Tehtävät", desc = "Tehtävädialogi, tehtäväpäiväkirja ja seuranta" },
	{ key = "gossip", group = "Sisältö", label = "Hahmojen vuoropuhelu", desc = "Pelihahmojen repliikit ja vastausvaihtoehdot" },
	{ key = "item", group = "Sisältö", label = "Esineet", desc = "Esineiden nimet ja kuvaukset" },
	{ key = "spell", group = "Sisältö", label = "Loitsut ja kyvyt", desc = "Loitsukirja, loitsupalkki, vaikutukset ja työkaluvihjeet" },
	{ key = "npc", group = "Sisältö", label = "Pelihahmojen nimet", desc = "Nimet kehyksissä ja työkaluvihjeissä" },
	{ key = "zone", group = "Sisältö", label = "Paikannimet", desc = "Kartan ja minikartan paikannimet sekä alueelle saapumisen ilmoitukset" },
	{ key = "chat", group = "Käyttöliittymä", label = "Järjestelmäviestit", desc = "Saaliista, maineesta, kokemuksesta ja tehtävistä kertovat viestit" },
	{ key = "ui", group = "Käyttöliittymä", label = "Ikkunat ja painikkeet", desc = "Esimerkiksi hahmoikkuna, asetukset, pelivalikko ja kartta" },
	{ key = "uimenu", group = "Käyttöliittymä", label = "Pikavalikot", desc = "Muotokuvien, ryhmän ja kaverilistan valikot" },
	-- Inte en översättningskategori utan ett val; "Allt på/av" i panelen rör den inte (noall).
	{ key = "meters", group = "Käyttöliittymä", label = "Etäisyys metreinä", desc = "Muunna jaardit metreiksi (30 jaardia on noin 27 m)", noall = true },
}

function WPS.Print(...)
	print("|cff33ff99WIS|r:", ...)
end

-- djb2. Samma hash ger nycklarna i Data/Gossip.lua (se Key i GossipText.lua).
function WPS.Hash(s)
	local h = 5381
	for i = 1, #s do
		h = (h * 33 + s:byte(i)) % 4294967296
	end
	return h
end

function WPS.On(category)
	return WPS.db and WPS.db[category] and not WPS.showOriginal
end

-- Namn utan id (spellboken, yrkesfönstret, kartan, chatten): engelska -> svenska, men bara ur de
-- kategorier som är påslagna. Ordlistans orter, varelser och föremål följer sina kategorier; resten av
-- ordlistan (fraktioner, raser, klasser) har ingen egen ruta och översätts alltid.
local NAME_TABLES = {
	{ "names_glossary_zone", "zone" }, { "names_glossary_npc", "npc" }, { "names_glossary_item", "item" },
	{ "names_general" }, { "names_npc", "npc" }, { "names_zone", "zone" },
	{ "names_item", "item" }, { "names_spell", "spell" },
}

function WPS.Name(text)
	if type(text) ~= "string" then return nil end
	for _, t in ipairs(NAME_TABLES) do
		local tbl = WPS.L[t[1]]
		local sv = tbl and tbl[text]
		if sv then
			if t[2] and WPS.On(t[2]) or not t[2] and not WPS.showOriginal then return sv end
			return nil -- namnet hör till en avstängd kategori: lämna engelskan
		end
	end
end

-- Avstånd. Spelet räknar i yards: talen i tooltips och besvärjelsetexter är alltid yards.
-- Rutan "Avstånd i meter" räknar om talet (1 yard = 0,9144 m); annars står talet kvar och enheten
-- är yard. Under 10 meter med en decimal och decimalkomma ("4,6"), annars avrundat till heltal.
function WPS.Meters(yards)
	local v = tonumber(yards)
	if not v then return nil end
	local m = v * 0.9144
	if m >= 10 then return ("%d"):format(math.floor(m + 0.5)) end
	return (("%.1f"):format(m):gsub("%.", ","):gsub(",0$", ""))
end

-- Besvärjelsetexterna i Data/Spell.lua skriver "inom $a1 meter", men talet som spelet fyller i är
-- yards. Därför byts enheten mot yard, eller talet räknas om när rutan är ikryssad.
function WPS.SpellDistances(s)
	if type(s) ~= "string" then return s end
	if not WPS.On("meters") then return s end
	return (s:gsub("(%d[%d%.,]*) jaardia", function(n)
		local m = WPS.Meters(n:gsub(",", "."))
		return m and (m .. " metriä")
	end))
end

local function OnEvent(_, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		WISDB = WISDB or {}
		WISDB.tipDebug = nil
		for k, v in pairs(DEFAULTS) do
			if WISDB[k] == nil then WISDB[k] = v end
		end
		WPS.db = WISDB
	elseif event == "PLAYER_LOGIN" then
		for _, fn in ipairs(WPS.initFuncs or {}) do
			local ok, err = pcall(fn)
			if not ok then WPS.Print("Virhe käynnistyksessä:", err) end
		end
		-- Versionen skrivs i chatten vid inloggning och /reload (PLAYER_LOGIN kommer vid båda).
		local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
		local version = get and get(ADDON, "Version") or "?"
		WPS.Print(("Versio %s ladattu. Avaa asetukset komennolla /wis."):format(version))
	end
end

-- Moduler registrerar sin start här, så att Blizzards fönster garanterat finns.
function WPS.OnLogin(fn)
	WPS.initFuncs = WPS.initFuncs or {}
	table.insert(WPS.initFuncs, fn)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", OnEvent)

---------------------------------------------------------------------------
-- Platshållare i texterna ($N, $C, $R, $B, $Gman:kvinna;)
---------------------------------------------------------------------------

local CLASS_SV = {
	WARRIOR = "Soturi", MAGE = "Maagi", PRIEST = "Pappi", DRUID = "Druidi", HUNTER = "Metsästäjä",
	ROGUE = "Rosvo", PALADIN = "Paladiini", SHAMAN = "Šamaani", WARLOCK = "Noita",
}
local RACE_SV = {
	Human = "Ihminen", Dwarf = "Kääpiö", NightElf = "Yöhaltia", Gnome = "Menninkäinen", Orc = "Örkki",
	Scourge = "Epäkuollut", Tauren = "Tauren", Troll = "Peikko",
}
-- Tooltips.lua byter ras och klass på spelarraden ("Level 38 Human Warrior (Player)").
WPS.CLASS_SV, WPS.RACE_SV = CLASS_SV, RACE_SV

function WPS.Expand(s, original)
	if type(s) ~= "string" or not s:find("$", 1, true) then return s end
	local name = UnitName("player") or ""
	local _, classFile, classLocal
	classLocal, classFile = UnitClass("player")
	local _, raceFile, raceLocal
	raceLocal, raceFile = UnitRace("player")
	local class = (not original and CLASS_SV[classFile]) or classLocal or ""
	local race = (not original and RACE_SV[raceFile]) or raceLocal or ""
	local female = UnitSex("player") == 3

	s = s:gsub("%$[Nn]", function() return name end)
	s = s:gsub("%$C", function() return class end)
	s = s:gsub("%$c", function() return class == "Šamaani" and "šamaani" or class:lower() end)
	s = s:gsub("%$R", function() return race end)
	s = s:gsub("%$r", function() return race:lower() end)
	s = s:gsub("%$[Bb]", "\n")
	s = s:gsub("%$[Gg]([^:;]*):([^;]*);", function(m, f)
		local branch = female and f or m
		return original and branch:match("^%s*(.-)%s*$") or branch
	end)
	return s
end

---------------------------------------------------------------------------
-- Växla original/svenska (tangent)
---------------------------------------------------------------------------

function WPS.Toggle()
	WPS.showOriginal = not WPS.showOriginal
	if WPS.RefreshPlateTitles then WPS.RefreshPlateTitles() end
	WPS.Print(WPS.showOriginal and "Englanti käytössä. Avaa näkymät uudelleen päivittääksesi tekstit."
		or "Suomi käytössä.")
end

function WIS_ToggleOriginal()
	WPS.Toggle()
end

BINDING_HEADER_WIS = "WoW ikuisesti suomeksi"
BINDING_NAME_WIS_TOGGLE = "Vaihda suomen ja englannin välillä"
