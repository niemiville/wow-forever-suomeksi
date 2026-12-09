-- Export the loaded WPS.L catalogs as deterministic TSV to stdout.
--   lua5.1 tools/dump-runtime.lua [addon-directory] > dump.tsv
--
-- Use Core.lua's WPS.L initializer and load data files in TOC order.
-- Columns: table, key type, key, field, value type, value.
-- Key types are n (number) and s (string). The field is = for a scalar entry,
-- or a field name such as a quest's t or l[1] for a structured entry.
-- Value types are s, n, b, and t (an empty table). Escape backslashes, tabs,
-- line breaks, and control characters. Keep UTF-8 bytes intact.
-- Sort by table, key type (numbers first), key, and field.

os.setlocale("C") -- Sort strings bytewise regardless of host locale.

local function fail(msg)
	io.stderr:write("dump-runtime: ", msg, "\n")
	os.exit(1)
end

local function readfile(path)
	local fh, err = io.open(path, "rb")
	if not fh then fail("cannot read " .. path .. ": " .. tostring(err)) end
	local s = fh:read("*a")
	fh:close()
	return s
end

local root = arg and arg[1]
if not root then
	local script = (arg and arg[0]) or "tools/dump-runtime.lua"
	local dir = script:match("^(.*)[/\\][^/\\]*$") or "."
	root = dir .. "/.."
end
root = root:gsub("[/\\]+$", "")

-- Read the WPS.L initializer from Core.lua.
local core = readfile(root .. "/Core.lua")
local init = core:match("\nWPS%.L%s*=%s*(%b{})")
if not init then fail("cannot find the WPS.L initializer in Core.lua") end
local initFn, initErr = loadstring("return " .. init)
if not initFn then fail("cannot parse the WPS.L initializer: " .. tostring(initErr)) end
local WPS = { L = initFn() }

-- Data files in TOC order.
local files = {}
local addon = "wow-ikuisesti-suomeksi"
local toc = readfile(root .. "/" .. addon .. ".toc")
for line in toc:gmatch("[^\n]+") do
	line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if line ~= "" and line:sub(1, 1) ~= "#" and line:match("^Data\\.+%.lua$") then
		files[#files + 1] = line:gsub("\\", "/")
	end
end
if #files == 0 then fail("no data files in the TOC") end

for _, rel in ipairs(files) do
	local chunk, err = loadfile(root .. "/" .. rel)
	if not chunk then fail("syntax error in " .. rel .. ": " .. tostring(err)) end
	local ok, runErr = pcall(chunk, addon, WPS)
	if not ok then fail("error while loading " .. rel .. ": " .. tostring(runErr)) end
end

for k in pairs(WPS) do
	if k ~= "L" then fail("a catalog assigned WPS." .. tostring(k) .. ", which is outside the dump") end
end

local function esc(s)
	return (s:gsub("[%c\127\\]", function(c)
		if c == "\\" then return "\\\\" end
		if c == "\t" then return "\\t" end
		if c == "\n" then return "\\n" end
		if c == "\r" then return "\\r" end
		return string.format("\\x%02X", c:byte())
	end))
end

local function fmtnum(n)
	if n == math.floor(n) and math.abs(n) < 1e15 then return string.format("%d", n) end
	return string.format("%.17g", n)
end

local function value(v, where)
	local t = type(v)
	if t == "string" then return "s", esc(v) end
	if t == "number" then return "n", fmtnum(v) end
	if t == "boolean" then return "b", tostring(v) end
	fail("unexpected value type " .. t .. " at " .. where)
end

local function keyinfo(k, where)
	local t = type(k)
	if t == "number" then return "n", fmtnum(k) end
	if t == "string" then return "s", esc(k) end
	fail("unexpected key type " .. t .. " at " .. where)
end

-- Sort numbers before strings.
local function less(a, b)
	local ta, tb = type(a), type(b)
	if ta ~= tb then return ta == "number" end
	return a < b
end

local function sortedkeys(t)
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, less)
	return keys
end

local out, n = {}, 0
local function emit(...)
	n = n + 1
	out[n] = table.concat({ ... }, "\t")
end

for _, tname in ipairs(sortedkeys(WPS.L)) do
	local tbl = WPS.L[tname]
	if type(tname) ~= "string" then fail("WPS.L has a non-string key") end
	if type(tbl) ~= "table" then fail("WPS.L." .. tname .. " is not a table") end
	for _, key in ipairs(sortedkeys(tbl)) do
		local where = "WPS.L." .. tname .. "[" .. tostring(key) .. "]"
		local kt, ks = keyinfo(key, where)
		local entry = tbl[key]
		if type(entry) == "table" then
			if next(entry) == nil then emit(tname, kt, ks, "{}", "t", "") end -- Include empty entries.
			for _, field in ipairs(sortedkeys(entry)) do
				if type(field) ~= "string" then fail("non-string field name at " .. where) end
				local fv = entry[field]
				if type(fv) == "table" then
					-- Flatten a nested field such as the quest tracker lines into l[1], l[2], etc.
					if next(fv) == nil then emit(tname, kt, ks, esc(field), "t", "") end
					for _, sub in ipairs(sortedkeys(fv)) do
						local swhere = where .. "." .. field .. "[" .. tostring(sub) .. "]"
						local skt, sks = keyinfo(sub, swhere)
						local vt, vs = value(fv[sub], swhere)
						emit(tname, kt, ks, esc(field) .. (skt == "n" and "[" .. sks .. "]" or "[\"" .. sks .. "\"]"), vt, vs)
					end
				else
					local vt, vs = value(fv, where .. "." .. field)
					emit(tname, kt, ks, esc(field), vt, vs)
				end
			end
		else
			local vt, vs = value(entry, where)
			emit(tname, kt, ks, "=", vt, vs)
		end
	end
end

if n > 0 then io.stdout:write(table.concat(out, "\n"), "\n") end
