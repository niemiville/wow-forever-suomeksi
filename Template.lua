-- Recover values such as $s1 and $d by matching the English spell template
-- against the resolved client text. Return nil when the template cannot be resolved.

local _, WPS = ...

local function Tokenize(s)
	local out, lit, i, n = {}, {}, 1, #s
	local function flush()
		if #lit > 0 then
			out[#out + 1] = { kind = "lit", text = table.concat(lit) }
			lit = {}
		end
	end
	while i <= n do
		local c = s:sub(i, i)
		if c ~= "$" then
			local nextToken = s:find("$", i, true) or n + 1
			lit[#lit + 1] = s:sub(i, nextToken - 1)
			i = nextToken
		else
			local nx = s:sub(i + 1, i + 1)
			local tok, kind, j
			if nx == "{" then
				local depth, k = 0, i + 1
				while k <= n do
					local ch = s:sub(k, k)
					if ch == "{" then
						depth = depth + 1
					elseif ch == "}" then
						depth = depth - 1
						if depth == 0 then break end
					end
					k = k + 1
				end
				if k > n then return nil end
				local precision = s:match("^%.%d+", k + 1)
				if precision then k = k + #precision end
				tok, kind, j = s:sub(i, k), "val", k + 1
			elseif nx == "/" then
				-- Division: $/5;s1 or $/87;20187s3.
				local m = s:match("^%$/%d+;%$?%d*%a+%d*", i)
				if not m then return nil end
				tok, kind, j = m, "val", i + #m
			elseif nx == "<" then
				local k = s:find(">", i, true)
				if not k then return nil end
				tok, kind, j = s:sub(i, k), "val", k + 1
			elseif nx == "l" or nx == "L" then
				local k = s:find(";", i, true)
				if not k then return nil end
				tok, kind, j = s:sub(i, k), "plural", k + 1
			elseif nx == "g" or nx == "G" then
				local k = s:find(";", i, true)
				if not k then return nil end
				tok, kind, j = s:sub(i, k), "gender", k + 1
			elseif nx == "?" then
				return nil
			else
				local m = s:match("^%$@?%d*%a+%d*", i)
				if not m then
					lit[#lit + 1] = c
					i = i + 1
				else
					tok, kind, j = m, "val", i + #m
				end
			end
			if tok then
				flush()
				out[#out + 1] = { kind = kind, text = tok }
				i = j
			end
		end
	end
	flush()
	return out
end

local function Escape(s)
	return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- Convert English units and the decimal separator before inserting values into the Finnish template.
local UNITS = {
	sec = "s", secs = "s", second = "s", seconds = "s",
	min = "min", mins = "min", minute = "min", minutes = "min",
	hr = "h", hrs = "h", hour = "h", hours = "h",
	day = "vrk", days = "vrk", yd = "jaardia", yds = "jaardia", yard = "jaardia", yards = "jaardia",
}

local function LocalizeValue(v)
	v = v:gsub("(%d) to (%d)", "%1–%2")
	v = v:gsub("(%d)%.(%d)", "%1,%2")
	v = v:gsub("(%d) (%a+)", function(d, w)
		local sv = UNITS[w:lower()]
		return sv and (d .. " " .. sv) or nil
	end)
	return v
end
WPS.LocalizeValue = LocalizeValue

local function ResolvePlain(engTpl, svTpl, resolved)
	if not svTpl then return nil end
	if not svTpl:find("$", 1, true) then return svTpl end
	if not engTpl or not resolved then return nil end

	local eng, sv = Tokenize(engTpl), Tokenize(svTpl)
	if not eng or not sv then return nil end

	local parts, tokens = { "^" }, {}
	for _, t in ipairs(eng) do
		if t.kind == "lit" then
			parts[#parts + 1] = Escape(t.text)
		elseif t.kind == "plural" then
			parts[#parts + 1] = "(%a+)"
			tokens[#tokens + 1] = false
		else
			parts[#parts + 1] = "(.-)"
			tokens[#tokens + 1] = t.text
		end
	end
	parts[#parts + 1] = "$"

	local caps = { resolved:match(table.concat(parts)) }
	if #caps ~= #tokens then return nil end
	local values, gender = {}, nil
	for idx, tok in ipairs(tokens) do
		local first, second
		if tok then first, second = tok:match("^%$[gG]([^:]*):([^;]*);$") end
		if first then
			local rendered = caps[idx]:lower()
			if rendered == first:lower() then
				gender = 1
			elseif rendered == second:lower() then
				gender = 2
			else
				return nil
			end
		elseif tok and values[tok] == nil then
			local id = tok:match("^%$@spelltooltip(%d+)$")
			local spell = id and WPS.L and WPS.L.spell[tonumber(id)]
			-- A linked spell can contribute its description as a single captured value.
			values[tok] = spell and spell.e == caps[idx] and spell.d or LocalizeValue(caps[idx])
		end
	end

	local out = {}
	for _, t in ipairs(sv) do
		if t.kind == "lit" then
			out[#out + 1] = t.text
		elseif t.kind == "plural" then
			local one, many = t.text:match("^%$[lL]([^:]*):([^;]*);$")
			if not one then return nil end
			local num = table.concat(out):match("([%d%.,]+)%s*$")
			out[#out + 1] = (num == "1") and one or many
		elseif t.kind == "gender" then
			local first, second = t.text:match("^%$[gG]([^:]*):([^;]*);$")
			if not first or not gender then return nil end
			out[#out + 1] = gender == 1 and first or second
		else
			local v = values[t.text]
			if v == nil then return nil end
			out[#out + 1] = v
		end
	end
	return table.concat(out)
end

---------------------------------------------------------------------------
-- A conditional such as $?a123[true text][false text] may chain conditions.
-- Match each combination of English branches to recover the choices the game made.
---------------------------------------------------------------------------

-- Split into literal fragments and branch lists. Return nil on an unsupported template.
local function SplitConditions(s)
	local out, pos = {}, 1
	while true do
		local q = s:find("$?", pos, true)
		if not q then
			out[#out + 1] = s:sub(pos)
			return out
		end
		out[#out + 1] = s:sub(pos, q - 1)
		local branches, i = {}, q + 2
		while true do
			local open = s:find("[", i, true)
			if not open then return nil end
			local close = s:find("]", open, true)
			if not close or s:sub(open + 1, close - 1):find("[", 1, true) then return nil end
			branches[#branches + 1] = s:sub(open + 1, close - 1)
			i = close + 1
			local nx = s:sub(i, i)
			if nx == "?" then
				i = i + 1 -- nästa villkor i kedjan
			elseif nx ~= "[" then
				break -- sista grenen saknar else-del
			end
		end
		out[#out + 1] = branches
		pos = i
	end
end

local function Pick(parts, choice)
	local out, c = {}, 0
	for _, p in ipairs(parts) do
		if type(p) == "string" then
			out[#out + 1] = p
		else
			c = c + 1
			out[#out + 1] = p[choice[c]] or ""
		end
	end
	return (table.concat(out):gsub("%s+$", ""))
end

local COLOR = "|[cC](%x%x%x%x%x%x%x%x)"
local RESET = "|[rR]"

local function NormalizeColors(text)
	if not text then return nil end
	return (text:gsub(COLOR, function(color) return "|c" .. color:lower() end):gsub(RESET, "|r"))
end

local function ResolveSpellReference(eng, translated)
	local seen = {}
	while eng and eng == translated do
		local id = eng:match("^%$@spelldesc(%d+)$") or eng:match("^%$@spelltooltip(%d+)$")
		local aura = eng:match("^%$@spellaura(%d+)$")
		local key = id or aura
		if not key then break end
		local record = WPS.L.spell[tonumber(key)]
		if seen[eng] or not record then return nil, nil end
		seen[eng] = true
		if aura then
			eng, translated = record.ea, record.a
		else
			eng, translated = record.e, record.d
		end
	end
	return eng, translated
end

-- engTpl and svTpl are the English and Finnish templates. resolved is the live English text.
local function Resolve(engTpl, svTpl, resolved)
	if engTpl and svTpl and engTpl:match("^%$@spell") then
		engTpl, svTpl = ResolveSpellReference(engTpl, svTpl)
	end
	engTpl, svTpl, resolved = NormalizeColors(engTpl), NormalizeColors(svTpl), NormalizeColors(resolved)
	if engTpl and svTpl and resolved and not resolved:find(COLOR) then
		engTpl = engTpl:gsub(COLOR, ""):gsub(RESET, "")
		svTpl = svTpl:gsub(COLOR, ""):gsub(RESET, "")
	end
	if not (engTpl and svTpl and engTpl:find("$?", 1, true)) then
		return ResolvePlain(engTpl, svTpl, resolved)
	end
	local eng, sv = SplitConditions(engTpl), SplitConditions(svTpl)
	if not eng or not sv or #eng ~= #sv then return nil end
	local sizes = {}
	for idx, p in ipairs(eng) do
		if type(p) == "table" then
			if type(sv[idx]) ~= "table" or #sv[idx] ~= #p then return nil end
			sizes[#sizes + 1] = #p + 1 -- +1: ingen gren (tomt)
		end
	end
	if #sizes > 3 then return nil end
	resolved = resolved and resolved:gsub("%s+$", "")
	local choice = {}
	local function Try(k)
		if k > #sizes then
			return ResolvePlain(Pick(eng, choice), Pick(sv, choice), resolved)
		end
		for b = 1, sizes[k] do
			choice[k] = b
			local r = Try(k + 1)
			if r then return r end
		end
	end
	return Try(1)
end

-- Tooltip refreshes commonly resolve identical inputs. Keep one short result,
-- including misses, while letting changes in the live values trigger a new match.
local lastEnglish, lastFinnish, lastResolved, lastResult
function WPS.Resolve(engTpl, svTpl, resolved)
	if engTpl == lastEnglish and svTpl == lastFinnish and resolved == lastResolved then
		return lastResult
	end
	local result = Resolve(engTpl, svTpl, resolved)
	if (not engTpl or #engTpl <= 1024) and (not svTpl or #svTpl <= 1024)
		and (not resolved or #resolved <= 1024) and (not result or #result <= 1024) then
		lastEnglish, lastFinnish, lastResolved, lastResult = engTpl, svTpl, resolved, result
	end
	return result
end
