-- Vérifie les langues : clés connues, clés complètes, mêmes %d/%s que l'anglais.
GetLocale = function() return "enUS" end
local ns = {}
assert(loadfile(arg[1]))("TitanGrade", ns)
local L, base = ns.LOCALES, ns.LOCALES.enUS
local function count(s) local n = 0 for _ in tostring(s):gmatch("%%[ds]") do n = n + 1 end return n end
local problems, langs = 0, 0
for name, loc in pairs(L) do
    langs = langs + 1
    for k, v in pairs(base) do
        local t = loc[k]
        if t == nil and k ~= "title" then print(name, "MANQUE", k); problems = problems + 1
        elseif t ~= nil and count(v) ~= count(t) then print(name, "FORMAT", k); problems = problems + 1 end
    end
    for k in pairs(loc) do
        if base[k] == nil then print(name, "CLE INCONNUE", k); problems = problems + 1 end
    end
end
for _, want in ipairs({ "enUS", "frFR", "deDE", "esES", "esMX", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
    if not L[want] then print("LANGUE ABSENTE", want); problems = problems + 1 end
end
print(("langues : %d, problemes : %d"):format(langs, problems))
os.exit(problems == 0 and 0 or 1)
