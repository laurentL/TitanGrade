-- Simule l'API de WoW Forever pour TitanGrade, valeurs secrètes comprises.
-- usage : lua5.1 tests/mock.lua settings|nosettings Locales.lua Calc.lua TitanGrade.lua Options.lua
local mode = arg[1]
local files = { arg[2], arg[3], arg[4], arg[5] }
local failures = 0
local realPrint = print
local function check(cond, msg)
    if not cond then failures = failures + 1; realPrint("ECHEC : " .. msg) end
end
local function near(a, b) return math.abs(a - b) < 1e-6 end

-- Valeur secrète : toute comparaison, tout calcul ou concaténation lève une erreur.
local SECRET = {}
local function forbid() error("operation sur une valeur secrete", 2) end
local secretMT = { __lt = forbid, __le = forbid, __eq = forbid, __add = forbid, __sub = forbid,
    __mul = forbid, __div = forbid, __unm = forbid, __concat = forbid, __tostring = forbid,
    __index = forbid }
local function secret(v) return setmetatable({ [SECRET] = v }, secretMT) end
local function reveal(v) if type(v) == "table" and rawget(v, SECRET) ~= nil then return rawget(v, SECRET) end return v end
issecretvalue = function(v) return type(v) == "table" and rawget(v, SECRET) ~= nil end
issecrettable = function() return false end

-- État du personnage simulé : Oover Kill, niveau 52.
local P = {
    level = 52, defRank = 259, defMod = 36, swordRank = 259,
    dodge = 6.0, parry = 5.5, block = 8.0, hit = 3.0, spellHit = 2.0, rating = 0,
    combat = false, target = nil, -- target = { level = n, enemy = true }
}
local function stat(v) if P.combat then return secret(v) end return v end

GetLocale = function() return "frFR" end
GetTime = function() return P.time or 0 end
C_Timer = { After = function() end }
UnitLevel = function(u)
    if u == "player" then return P.level end
    if u == "target" and P.target then return P.target.level end
end
UnitExists = function(u) return u == "target" and P.target ~= nil end
UnitCanAttack = function(_, u) return u == "target" and P.target ~= nil and P.target.enemy end
UnitAffectingCombat = function() return P.combat end
UnitIsUnit = function(a, b) return a == "targettarget" and b == "player" and P.targetOf ~= "other" end
IsControlKeyDown = function() return P.ctrl == true end
GetDodgeChance = function() return stat(P.dodge) end
GetParryChance = function() return stat(P.parry) end
GetBlockChance = function() return stat(P.block) end
GetHitModifier = function() return stat(P.hit) end
GetSpellHitModifier = function() return stat(P.spellHit) end
GetCombatRatingBonus = function() return stat(P.rating) end
UnitDefenseSkill = function() return stat(P.defRank), stat(P.defMod) end
CR_HIT_MELEE, CR_HIT_SPELL = 6, 8
GetInventoryItemID = function(_, slot)
    if slot == 16 then return 1234 end
    if slot == 13 then return 5555 end
end
C_Item = {
    GetItemInfoInstant = function(id)
        assert(id == 1234)
        return id, "Weapon", "One-Handed Swords", "INVTYPE_WEAPONMAINHAND", 135321, 2, 7
    end,
    GetItemSpell = function(id) if id == 5555 then return "Peau de pierre", 9999 end end,
}
-- Auras du joueur : P.auras = { { spellId, name, expirationTime, applications }, ... } ;
-- secrètes en combat si P.aurasSecret (cas de Forever).
local SPELL_NAMES = { [20925] = "Bouclier sacré", [20927] = "Bouclier sacré", [20928] = "Bouclier sacré",
    [2565] = "Maîtrise du blocage", [5277] = "Évasion" }
C_Spell = { GetSpellName = function(id) return SPELL_NAMES[id] end }
C_UnitAuras = { GetAuraDataByIndex = function(unit, i, filter)
    assert(unit == "player" and filter == "HELPFUL")
    local a = (P.auras or {})[i]
    if not a then return nil end
    if P.combat and P.aurasSecret then return { spellId = secret(a[1]), name = secret(a[2]) } end
    return { spellId = a[1], name = a[2], expirationTime = a[3] or 0, applications = a[4] or 0 }
end }
GetCurrentCombatTextEventInfo = function() return "Redoute" end
COMBATLOG = { GetNumMessages = function() return 2 end,
    GetMessageInfo = function(_, i) return i == 2 and "Vous gagnez Redoute." or "?" end }
C_CVar = { GetCVar = function(name) return name == "floatingCombatTextAuras_v2" and "0" or "1" end }
C_Secrets = { ShouldAurasBeSecret = function() return P.combat and P.aurasSecret == true end }
-- Défense et compétence d'arme restent lisibles en combat (vérifié en jeu).
C_SkillInfo = { GetSkillLineInfoByID = function(id)
    if id == 95 then return { rank = P.defRank, modifier = P.defMod, maxRank = 260, tempPoints = 0 } end
    if id == 43 then return { rank = P.swordRank, modifier = 0, maxRank = 260, tempPoints = 0 } end
    return { rank = 0, modifier = 0, maxRank = 0 }
end }
SlashCmdList = {}
local printed = {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    printed[#printed + 1] = table.concat(parts, " ")
end

local function region(kind)
    local o = { kind = kind, points = {} }
    function o:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function o:ClearAllPoints() self.points = {} end
    function o:SetAllPoints(t) self.all = t end
    function o:SetTexture(path) self.path = path end
    function o:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function o:SetVertexColor(r, g, b) self.color = { r, g, b } end
    function o:SetTextColor(r, g, b) self.color = { r, g, b } end
    function o:Show() self.hidden = false end
    function o:Hide() self.hidden = true end
    function o:SetShown(on) self.hidden = not on end
    function o:IsShown() return not self.hidden end
    function o:SetScale(v) self.scale = v end
    function o:GetScale() return self.scale or 1 end
    function o:SetAlpha(v) self.alpha = v end
    function o:SetFrameStrata(v) self.strata = v end
    function o:SetSize(w, h) self.w, self.h = w, h end
    function o:SetWidth(w) self.w = w end
    function o:SetHeight(h) self.h = h end
    function o:GetCenter() return 500, 400 end
    -- Largeur de texte approximative : 6 px par octet.
    function o:GetStringWidth() return self.text and #self.text * 6 or 0 end
    function o:SetText(t)
        assert(not issecretvalue(t), "SetText avec une valeur secrete")
        self.text = t
    end
    function o:SetFormattedText(fmt, ...)
        assert(type(fmt) == "string")
        local args = { ... }
        for i = 1, select("#", ...) do args[i] = reveal(args[i]) end
        self.text = string.format(fmt, unpack(args, 1, select("#", ...)))
    end
    return setmetatable(o, { __index = function(_, k)
        if type(k) == "string" and k:match("^%u") then return function() end end
    end })
end

local frames, textures, fonts = {}, {}, {}
local function frame(kind, name, parent, template)
    local f = region(kind)
    f.parent, f.scripts, f.events, f.template = parent, {}, {}, template
    function f:SetScript(ev, fn)
        self.scripts[ev] = fn
        if fn and (ev:match("^OnMouse") or ev:match("^OnDrag") or ev == "OnEnter" or ev == "OnLeave" or ev == "OnClick") then
            self.mouse = true
        end
    end
    function f:RegisterForDrag(...) if ... then self.mouse = true end end
    function f:EnableMouse(on) self.mouse = on and true or false end
    function f:IsMouseEnabled() return self.mouse == true end
    function f:RegisterEvent(ev) self.events[ev] = true end
    function f:RegisterUnitEvent(ev, unit) self.events[ev] = unit end
    function f:UnregisterEvent(ev) self.events[ev] = nil end
    function f:CreateTexture() local t = region("Texture"); textures[#textures + 1] = t; return t end
    function f:CreateFontString(_, _, template)
        local t = region("FontString"); t.template = template; fonts[#fonts + 1] = t; return t
    end
    function f:SetClipsChildren(on) self.clips = on end
    if kind == "StatusBar" then
        f.min, f.max, f.value = 0, 1, 0
        f.fill = region("Texture")
        function f:GetStatusBarTexture() return self.fill end
        function f:SetStatusBarColor(r, g, b) self.barColor = { r, g, b } end
        function f:SetMinMaxValues(lo, hi)
            assert(not issecretvalue(lo) and not issecretvalue(hi), "bornes secretes")
            self.min, self.max = lo, hi
        end
        function f:SetValue(v) self.value = v end   -- accepte une valeur secrète
        function f:Fill()
            local v = reveal(self.value)
            if v <= self.min then return 0 end
            if v >= self.max then return 1 end
            return (v - self.min) / (self.max - self.min)
        end
    end
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end
CreateFrame = frame
UIParent = frame("Frame")
function UIParent:GetCenter() return 400, 300 end
Minimap = frame("Frame", "Minimap", UIParent)
function Minimap:GetWidth() return 140 end
function Minimap:GetEffectiveScale() return 1 end
function Minimap:GetCenter() return 500, 400 end
GetCursorPosition = function() return (P.cursor or {})[1], (P.cursor or {})[2] end
local tooltipLines = {}
GameTooltip = { SetOwner = function() tooltipLines = {} end, AddLine = function(_, t) tooltipLines[#tooltipLines + 1] = t end,
    Show = function() end, Hide = function() end }
geterrorhandler = function() return function(e) check(false, "erreur : " .. tostring(e)) end end

-- API Settings de Blizzard, réduite à ce que la page utilise.
local registered, buttons, widgets, evcb, callbacks = {}, {}, {}, {}, {}
local opened, category, dropdowns = nil, nil, {}
if mode == "settings" then
    Settings = {
        VarType = { Number = "number", Boolean = "boolean", String = "string" },
        CreateControlTextContainer = function()
            local data = {}
            return { Add = function(_, value, label) data[#data + 1] = { value = value, label = label } end,
                GetData = function() return data end }
        end,
        CreateDropdown = function(_, st, getOptions)
            dropdowns[st.key] = getOptions(); widgets[#widgets + 1] = st
        end,
        RegisterVerticalLayoutCategory = function(n)
            category = { name = n, GetID = function() return 42 end }
            return category, { AddInitializer = function(_, i) assert(i) end }
        end,
        RegisterAddOnSetting = function(cat, var, key, tbl, varType, n, default)
            assert(cat == category and type(tbl) == "table" and type(n) == "string")
            assert(type(default) == varType, var .. " : type du defaut")
            local st = { key = key }
            function st:SetValue(v)
                tbl[key] = v
                for _, cb in ipairs(callbacks[var] or {}) do cb(nil, self, v) end
            end
            function st:GetValue() return tbl[key] end
            registered[key] = st
            return st
        end,
        SetOnValueChangedCallback = function(var, fn)
            callbacks[var] = callbacks[var] or {}
            table.insert(callbacks[var], fn)
        end,
        CreateSliderOptions = function(lo, hi, step)
            return { lo = lo, hi = hi, SetLabelFormatter = function(self, _, fn) self.fmt = fn end }
        end,
        CreateSlider = function(_, st, o) assert(o.fmt(5)); widgets[#widgets + 1] = st end,
        CreateCheckbox = function(_, st) widgets[#widgets + 1] = st end,
        RegisterAddOnCategory = function(c) assert(c == category) end,
        OpenToCategory = function(id) opened = id end,
    }
    MinimalSliderWithSteppersMixin = { Label = { Right = 1 } }
    CreateSettingsListSectionHeaderInitializer = function(t) return { header = t } end
    CreateSettingsButtonInitializer = function(n, _, click, _, tags)
        assert(type(click) == "function" and tags == false); buttons[n] = click; return { button = n }
    end
    SettingsPanel = { shown = true, IsShown = function(self) return self.shown end }
    HideUIPanel = function(f) f.shown = false end
    EventRegistry = { RegisterCallback = function(_, ev, fn) evcb[ev] = fn end }
end

local ns = {}
for _, f in ipairs(files) do assert(loadfile(f))("TitanGrade", ns) end
local holder = TitanGradeFrame
check(holder ~= nil, "cadre TitanGradeFrame cree")
local L = ns.L

local function fire(ev, ...)
    local ok, err = pcall(holder.scripts.OnEvent, holder, ev, ...)
    check(ok, ev .. " sans erreur : " .. tostring(err))
end
local function tick()
    local before = #printed
    holder.scripts.OnUpdate(holder, 1)
    for i = before + 1, #printed do check(not printed[i]:find("TitanGrade|r", 1, true) or not printed[i]:find("err"), "erreur affichee : " .. printed[i]) end
end

fire("ADDON_LOADED", "AutreAddon")
check(TitanGradeDB == nil, "ignore ADDON_LOADED d'un autre addon")
fire("ADDON_LOADED", "TitanGrade")
local db = TitanGradeDB
check(type(db) == "table" and db.width == 260 and db.classicCaps == false, "SavedVariables initialisees")
check(holder.events.PLAYER_REGEN_DISABLED and holder.events.PLAYER_TARGET_CHANGED, "evenements")
local function mouseCatchers()
    local n = 0
    local function visible(f)
        while f and f ~= UIParent do
            if not f:IsShown() then return false end
            f = f.parent
        end
        return true
    end
    for _, f in ipairs(frames) do
        if f ~= UIParent and f ~= _G.TitanGradeMinimapButton and f.mouse and visible(f) then n = n + 1 end
    end
    return n
end
check(mouseCatchers() == 0, "souris libre au chargement, " .. mouseCatchers())
check(holder:IsShown(), "panneau affiche en permanence")

local seg, rows, gauges, W = ns.segments, ns.rows, ns.gauges, 260
-- Les segments s'enchaînent : chacun s'ancre au bout du remplissage du précédent.
check(seg[1].points[1][2] == ns.bar, "premier segment au bord gauche de la barre")
for i = 2, #seg do check(seg[i].points[1][2] == seg[i - 1].fill, "segment " .. i .. " ancre au precedent") end
check(ns.bar.clips, "la barre coupe ce qui depasse 100 %")

-- Largeur visible de chaque segment, en % de la table, découpée à 100 %.
local function visible()
    local x, out = 0, {}
    for _, s in ipairs(seg) do
        local wpx = s:Fill() * s.w
        local from, to = math.min(x, W), math.min(x + wpx, W)
        out[s.key] = (to - from) / W * 100
        x = x + wpx
    end
    return out
end

-- 1. Hors combat, contre le boss générique (55).
tick()
check(ns.title.text == "vs boss niveau 55 (+3)", "titre boss : " .. tostring(ns.title.text))
local v = visible()
check(near(v.miss, 6.4 - 0.6), "barre : rate 5,8 %, " .. v.miss)
check(near(v.dodge, 5.4) and near(v.parry, 4.9) and near(v.block, 7.4), "barre : esquive, parade, blocage moins 0,6")
check(near(v.crit, 4.2) and near(v.crush, 15), "barre : critique 4,2 et ecrasement 15")
check(rows.miss.label.text == "Raté (défense 295)" and rows.miss.value.text == "6.4 %", "ligne rate : " .. tostring(rows.miss.value.text))
check(rows.dodge.value.text == "6.0 %" and rows.block.value.text == "8.0 %", "lignes de la fiche")
check(rows.coverage.value.text == "25.9 / 102.4 %", "couverture : " .. tostring(rows.coverage.value.text))
check(rows.avoidance.value.text == "17.9 %", "evitement : " .. tostring(rows.avoidance.value.text))
check(rows.crush.value.text == "15.0 %" and rows.crit.value.text == "4.2 %", "ecrasement et critique")
check(gauges.melee.value.text == "3.0 / 8.2 %", "toucher melee : " .. tostring(gauges.melee.value.text))
check(gauges.spell.value.text == "2.0 / 17.0 %", "toucher sorts : " .. tostring(gauges.spell.value.text))
check(near(gauges.melee.rating:Fill(), 0) and near(gauges.melee.modifier:Fill(), 3 / 10.25), "jauge melee")
-- La jauge commence après le libellé le plus long (« Toucher mêlée »).
local labelW = #L.hitMelee * 6 + 8
local gx = gauges.melee.frame.points[1][4]
check(labelW > 70 and gx == 8 + labelW and gauges.spell.frame.points[1][4] == gx,
    "jauges apres le libelle le plus long : " .. tostring(gx))
check(gauges.melee.frame.w == 260 - labelW - 90, "largeur de jauge reduite d'autant : " .. tostring(gauges.melee.frame.w))

-- 2. Bouclier sacré hors combat : +30 % de blocage, compté tel quel.
P.block = 38; tick()
check(rows.coverage.value.text == "55.9 / 102.4 %", "couverture avec Bouclier sacre : " .. tostring(rows.coverage.value.text))
check(rows.avoidance.value.text == "17.9 %", "evitement sans le blocage : " .. tostring(rows.avoidance.value.text))

-- 3. Combat contre une cible de niveau 53 : valeurs secrètes.
P.combat = true; P.target = { level = 53, enemy = true }
fire("PLAYER_REGEN_DISABLED"); tick()
check(ns.title.text == "vs cible niveau 53 (+1)", "titre cible : " .. tostring(ns.title.text))
v = visible()
check(near(v.dodge, 5.8) and near(v.block, 37.8), "barre en combat : ecart de 0,2 par la plage")
check(near(v.miss, 6.4 - 0.2), "barre en combat : rate lisible")
check(near(v.crit, 5 + (265 - 295) * 0.04 > 0 and 3.8 or 0), "critique contre 53 : 3,8 %, " .. v.crit)
check(near(v.crush, 0), "pas d'ecrasement contre +1")
check(rows.dodge.value.text == "6.0 %", "esquive secrete affichee : " .. tostring(rows.dodge.value.text))
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "couverture estimee en combat : " .. tostring(rows.coverage.value.text))
check(rows.avoidance.value.text == "~ 17.9 %", "evitement estime en combat : " .. tostring(rows.avoidance.value.text))
check(gauges.melee.value.text == "3.0 / 5.6 %", "toucher melee secret : " .. tostring(gauges.melee.value.text))
check(near(gauges.melee.modifier:Fill(), 3 / 10), "jauge melee en combat")

-- 3b. Bouclier sacré lancé en combat : +30 % de blocage ajoutés à l'estimation.
P.auras = { { 20927, "Bouclier sacré" } }; P.block = 68; tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier sacre en combat : " .. tostring(rows.coverage.value.text))
check(rows.avoidance.value.text == "~ 17.9 %", "Bouclier sacre : evitement inchange")
-- Bijou utilisé en combat : bonus inconnu, plus d'estimation.
P.auras = { { 20927, "Bouclier sacré" }, { 9999, "Peau de pierre" } }; tick()
check(rows.coverage.value.text == "– / 100.8 %", "bijou en combat : total masque : " .. tostring(rows.coverage.value.text))
-- Auras secrètes (Forever) : on suit les sorts lancés et leur durée.
P.auras = nil; P.block = 38; P.aurasSecret = true; P.time = 100; tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "auras secretes, aucun sort : fiche d'avant")
check(holder.events.UNIT_SPELLCAST_SUCCEEDED == "player", "ecoute des sorts du joueur")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 20928); tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier sacre lance, auras secretes : " .. tostring(rows.coverage.value.text))
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 1126); tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "sort sans rapport ignore")
P.time = 109.5; tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier sacre encore actif a 9,5 s")
P.time = 110.5; tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "Bouclier sacre fini apres 10 s : " .. tostring(rows.coverage.value.text))
-- Charges : chaque blocage en consomme une, le Bouclier finit à la 4e.
fire("UNIT_COMBAT", "player", "BLOCK", "BLOCK", secret(50)); P.time = 111   -- avant le sort : ignoré
check(holder.events.UNIT_COMBAT == "player", "ecoute des coups recus")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-HS", 20928); tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier sacre relance")
P.time = 112; fire("UNIT_COMBAT", "player", "BLOCK", "BLOCK", secret(50))
P.time = 113; fire("UNIT_COMBAT", "player", "WOUND", "", secret(300))
P.time = 114; fire("UNIT_COMBAT", "player", "WOUND", "BLOCK", secret(200))   -- blocage partiel
P.time = 115; fire("UNIT_COMBAT", "player", "PARRY", "", secret(0))
P.time = 116; fire("UNIT_COMBAT", "player", "BLOCK", secret("BLOCK"), secret(50)); tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "3 blocages : encore une charge : " .. tostring(rows.coverage.value.text))
P.time = 117; fire("UNIT_COMBAT", "player", "BLOCK", "BLOCK", secret(50)); tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "4e blocage : Bouclier sacre fini avant 10 s : " .. tostring(rows.coverage.value.text))
-- Maîtrise du blocage : une seule charge.
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-SB", 2565); tick()
check(rows.coverage.value.text == "~ 130.9 / 100.8 %", "Maitrise du blocage : +75 % : " .. tostring(rows.coverage.value.text))
P.time = 118; fire("UNIT_COMBAT", "player", "BLOCK", "BLOCK", secret(50)); tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "Maitrise du blocage finie au 1er blocage")
P.time = 119
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 5277); tick()
check(rows.coverage.value.text == "~ 105.9 / 100.8 %", "Evasion : +50 % d'esquive : " .. tostring(rows.coverage.value.text))
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", 9999); tick()
check(rows.coverage.value.text == "– / 100.8 %", "bijou lance en combat : total masque")
check(rows.avoidance.value.text == "– %", "bijou lance en combat : evitement masque")
P.aurasSecret = nil

-- 4. Cible « ?? » : boss.
P.target = { level = -1, enemy = true }; fire("PLAYER_TARGET_CHANGED")
check(ns.title.text == "vs cible niveau 55 (+3)", "cible ?? = boss 55 : " .. tostring(ns.title.text))

-- 5. Couverture au-delà de 100 % : critique et écrasement sortent de la barre.
P.block = 90; tick()
v = visible()
check(near(v.crit, 0) and near(v.crush, 0), "critique et ecrasement pousses hors de la table")

-- 6. Cible amicale ou absente : boss.
P.block = 38
P.target = { level = 50, enemy = false }; tick()
check(ns.title.text == "vs boss niveau 55 (+3)", "cible amicale : boss")
P.target = nil; tick()
check(ns.title.text == "vs boss niveau 55 (+3)", "sans cible : boss")

-- 7. Fin du combat : les totaux reviennent, même avec une cible.
P.combat = false; P.target = { level = 53, enemy = true }
fire("PLAYER_REGEN_ENABLED"); tick()
check(ns.title.text == "vs boss niveau 55 (+3)", "hors combat : boss meme avec une cible")
check(rows.coverage.value.text == "55.9 / 102.4 %", "couverture revenue")

-- 8. Bouclier sacré lancé avant le combat, fini pendant : on retire ses 30 %
-- (auras lisibles en combat, puis secrètes comme sur Forever).
P.auras = { { 20927, "Bouclier sacré" } }; P.block = 68; tick()
check(rows.coverage.value.text == "85.9 / 102.4 %", "Bouclier sacre hors combat")
P.combat = true; fire("PLAYER_REGEN_DISABLED"); tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier sacre toujours la : " .. tostring(rows.coverage.value.text))
P.auras = nil; P.block = 38; tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "Bouclier sacre fini en combat : " .. tostring(rows.coverage.value.text))
P.combat = false; fire("PLAYER_REGEN_ENABLED"); tick()
check(rows.coverage.value.text == "55.9 / 102.4 %", "apres le combat : valeur exacte")
P.time = 200; P.auras = { { 20928, "Bouclier sacré", 207, 2 } }; P.block = 68; tick()
P.combat = true; P.aurasSecret = true; fire("PLAYER_REGEN_DISABLED"); P.time = 205; tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier sacre d'avant le combat, auras secretes : " .. tostring(rows.coverage.value.text))
fire("UNIT_COMBAT", "player", "BLOCK", "BLOCK", secret(50)); tick()
check(rows.coverage.value.text == "~ 85.9 / 100.8 %", "Bouclier d'avant le combat : 1 charge sur 2 consommee")
P.time = 205.5; fire("UNIT_COMBAT", "player", "BLOCK", "BLOCK", secret(50)); tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "Bouclier d'avant le combat : 2 charges restantes consommees : " .. tostring(rows.coverage.value.text))
P.time = 206
P.time = 207.5; P.auras = nil; P.block = 38; tick()
check(rows.coverage.value.text == "~ 55.9 / 100.8 %", "fin notee hors combat depassee : " .. tostring(rows.coverage.value.text))
P.combat = false; P.aurasSecret = nil; P.time = 210; fire("PLAYER_REGEN_ENABLED"); tick()

-- 9. Score de toucher non nul (2,2 % sur Forever) : total estimé en combat.
P.rating = 2.2; tick()
check(gauges.melee.value.text == "5.2 / 8.2 %", "toucher avec score : " .. tostring(gauges.melee.value.text))
P.combat = true; fire("PLAYER_REGEN_DISABLED"); tick()
check(gauges.melee.value.text == "~ 5.2 / 5.6 %", "toucher melee estime : " .. tostring(gauges.melee.value.text))
check(gauges.spell.value.text == "~ 4.2 / 5.0 %", "toucher sorts estime : " .. tostring(gauges.spell.value.text))
check(near(gauges.melee.rating:Fill(), 2.2 / 10), "jauge : score d'avant le combat")
check(gauges.melee.missing.text == "~ manque 0.4 %", "manque estime : " .. tostring(gauges.melee.missing.text))
P.combat = false; P.rating = 0; fire("PLAYER_REGEN_ENABLED"); tick()

-- /tg debug : sondes sans erreur, hors combat puis auras secrètes en combat.
local n0 = #printed
SlashCmdList.TITANGRADE("debug")
check(#printed - n0 == 11 and printed[n0 + 3]:find("table (instance", 1, true) == nil
    and printed[#printed]:find("activé", 1, true), "/tg debug : " .. tostring(printed[n0 + 1]))
check(printed[n0 + 6]:find("nombre de buffs : 0", 1, true), "/tg debug : comptage " .. tostring(printed[n0 + 6]))
check(type(db.debugLog) == "table" and #db.debugLog == 11 and db.debugLog[1]:find("combat : false", 1, true),
    "/tg debug : journal sauve : " .. tostring(db.debugLog and db.debugLog[1]))
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-D", 20928)
check(db.debugLog[#db.debugLog]:find("sort lancé : 20928", 1, true), "/tg debug : sort note")
local dbg
for _, f in ipairs(frames) do if f.events.UNIT_COMBAT == "player" then dbg = f end end
check(dbg ~= nil, "/tg debug : ecoute des coups recus")
if dbg then
    dbg.scripts.OnEvent(dbg, "UNIT_COMBAT", "player", "WOUND", secret("BLOCK"), 120)
    check(db.debugLog[#db.debugLog]:find("action WOUND, drapeau secret, montant 120", 1, true),
        "/tg debug : coup recu note : " .. tostring(db.debugLog[#db.debugLog]))
    dbg.scripts.OnEvent(dbg, "COMBAT_TEXT_UPDATE", "SPELL_AURA_START")
    check(db.debugLog[#db.debugLog]:find("texte de combat : SPELL_AURA_START | Redoute, nil", 1, true),
        "/tg debug : texte de combat : " .. tostring(db.debugLog[#db.debugLog]))
    local before = #db.debugLog
    dbg.scripts.OnEvent(dbg, "COMBAT_TEXT_UPDATE", "DAMAGE")
    check(#db.debugLog == before, "/tg debug : texte de combat sans rapport ignore")
    dbg.scripts.OnEvent(dbg, "CHAT_MSG_SPELL_SELF_BUFF", "Vous gagnez Redoute.")
    check(db.debugLog[#db.debugLog]:find("Vous gagnez Redoute.", 1, true), "/tg debug : message du chat")
    dbg.scripts.OnEvent(dbg, "UNIT_AURA", "player", { addedAuras = secret({}) })
    check(db.debugLog[#db.debugLog - 1]:find("onglet journal : Vous gagnez Redoute.", 1, true),
        "/tg debug : onglet journal : " .. tostring(db.debugLog[#db.debugLog - 1]))
    dbg.scripts.OnEvent(dbg, "UNIT_AURA", "player", { updatedAuraInstanceIDs = { 7 } })
    check(db.debugLog[#db.debugLog]:find("buff modifié : 7", 1, true), "/tg debug : buff modifie")
end
SlashCmdList.TITANGRADE("debug off")
check(printed[#printed]:find("coupé", 1, true) and not ns.holder.events.UNIT_AURA, "/tg debug off : suivi coupe")
SlashCmdList.TITANGRADE("debug clear")
check(db.debugLog == nil, "/tg debug clear")

-- Statistiques des coups reçus, par écart de niveau avec la cible.
SlashCmdList.TITANGRADE("stats reset")
check(printed[#printed] == L.statsReset, "/tg stats reset")
check(ns.mbar:IsShown() and ns.mbar.caption.text == L.statsNone, "barre mesuree vide : " .. tostring(ns.mbar.caption.text))
SlashCmdList.TITANGRADE("stats")
local sf = ns.statsFrame
check(sf and sf:IsShown() and sf.empty:IsShown() and sf.empty.text == L.statsEmpty, "/tg stats : fenetre vide")
P.combat = true; P.target = { level = 53, enemy = true }; fire("PLAYER_REGEN_DISABLED")
for _, hit in ipairs({
    { "MISS", "" }, { "DODGE", "" }, { "PARRY", "" }, { "BLOCK", "BLOCK" }, { "WOUND", "BLOCK" },
    { "WOUND", "CRITICAL" }, { "WOUND", "" }, { "WOUND", "" }, { "WOUND", "" }, { "WOUND", "" },
}) do fire("UNIT_COMBAT", "player", hit[1], hit[2], secret(100), 1) end
fire("UNIT_COMBAT", "player", "WOUND", "", secret(100), 4)    -- sort de feu : ignoré
fire("UNIT_COMBAT", "player", "HEAL", "", secret(100), 2)     -- soin : ignoré
P.targetOf = "other"; fire("UNIT_COMBAT", "player", "DODGE", "", secret(0), 1); P.targetOf = nil  -- frappe un autre
check(db.stats[1] and db.stats[1].n == 10, "stats : 10 coups contre +1 : " .. tostring(db.stats[1] and db.stats[1].n))
check(db.stats[1].block == 2 and db.stats[1].crit == 1, "stats : blocages complet et partiel, critique")
-- En direct, profil table : barre fine et colonne grise.
tick()
check(ns.mbar.caption.text == "mesuré · 10 coups", "barre mesuree : legende : " .. tostring(ns.mbar.caption.text))
check(ns.mbar.parts.miss:IsShown() and ns.mbar.parts.miss.w == 26 and not ns.mbar.parts.crush:IsShown(),
    "barre mesuree : 10 % de rate sur 260 px : " .. tostring(ns.mbar.parts.miss.w))
check(rows.avoidance.measured:IsShown() and rows.avoidance.measured.text == "30.0"
    and rows.coverage.measured.text == "50.0" and rows.crit.measured.text == "10.0", "colonne grise du mesure")
check(rows.avoidance.value.points[1][4] == 8 + 260 - 34, "valeurs decalees pour la colonne grise")
check(rows.avoidance.measured.color[1] < 0.5, "moins de 50 coups : gris fonce")
-- Panneau : note sur l'évitement ; HUD : barre dupliquée et total gris.
SlashCmdList.TITANGRADE("profile panel"); tick()
check(not ns.mbar:IsShown() and not rows.avoidance.measured:IsShown(), "panneau : ni barre ni colonne")
check(rows.avoidance.note:IsShown() and rows.avoidance.note.text == "mesuré 30.0 (10)", "panneau : note : " .. tostring(rows.avoidance.note.text))
SlashCmdList.TITANGRADE("profile hud"); tick()
check(ns.mbar:IsShown() and ns.mbar.h == 3 and not ns.mbar.caption:IsShown(), "HUD : barre mesuree fine sans legende")
check(ns.hud.measured:IsShown() and ns.hud.measured.text == "50.0 %", "HUD : couverture mesuree : " .. tostring(ns.hud.measured.text))
-- Option : tout masquer.
ns.SetOption("showMeasured", false); tick()
check(not ns.mbar:IsShown() and not ns.hud.measured:IsShown(), "option : statistiques mesurees masquees")
ns.SetOption("showMeasured", true)
SlashCmdList.TITANGRADE("profile table")
P.target = { level = -1, enemy = true }; fire("UNIT_COMBAT", "player", "WOUND", "CRUSHING", secret(500), 1)
check(db.stats[3] and db.stats[3].n == 1 and db.stats[3].crush == 1, "stats : boss ?? compte en +3")
-- Fenêtre : une ligne par écart, la cible actuelle (boss +3) surlignée.
check(sf.lines[1].cells.gap.text == "+1" and sf.lines[1].cells.n.text == "10", "fenetre : ligne +1 : " .. tostring(sf.lines[1].cells.gap.text))
check(sf.lines[1].cells.avoid.text == "30.0 %" and sf.lines[1].cells.expected.text == "17.3 %",
    "fenetre : evitement mesure et attendu : " .. tostring(sf.lines[1].cells.expected.text))
check(sf.lines[1].cells.cover.text == "50.0 %" and sf.lines[1].cells.coverExpected.text:find("^%d+%.%d %%$")
    and sf.headers.cover.text == L.coverage, "fenetre : couverture mesuree et attendue : "
    .. tostring(sf.lines[1].cells.cover.text) .. " / " .. tostring(sf.lines[1].cells.coverExpected.text))
check(sf.lines[2].cells.gap.text == "+3  " .. L.statsCurrent and sf.lines[2].highlight:IsShown()
    and not sf.lines[1].highlight:IsShown(), "fenetre : cible actuelle surlignee")
check(not sf.lines[3].cells.gap:IsShown() and not sf.empty:IsShown(), "fenetre : lignes en trop masquees")
P.combat = false; fire("PLAYER_REGEN_ENABLED"); tick()
sf.reset.scripts.OnClick(sf.reset)
check(db.stats == nil and printed[#printed] == L.statsReset and sf.empty:IsShown(), "fenetre : remise a zero")
SlashCmdList.TITANGRADE("stats")
check(not sf:IsShown(), "/tg stats referme la fenetre")
P.target = nil

-- Bouton de la minimap.
local mb = ns.minimapButton
check(mb and mb:IsShown() and mb.parent == Minimap, "bouton de la minimap affiche")
local pt = mb.points[1]
check(pt[1] == "CENTER" and math.abs(pt[4] + 56.57) < 0.1 and math.abs(pt[5] + 56.57) < 0.1,
    "bouton a 225 degres, rayon 80 : " .. tostring(pt[4]) .. ", " .. tostring(pt[5]))
mb.scripts.OnClick(mb, "LeftButton")
check(ns.statsFrame:IsShown(), "clic gauche : fenetre des stats")
mb.scripts.OnClick(mb, "LeftButton")
check(not ns.statsFrame:IsShown(), "clic gauche encore : fenetre fermee")
local n1 = #printed
mb.scripts.OnClick(mb, "RightButton")
check(opened or printed[#printed] == L.chatHelp, "clic droit : options")
mb.scripts.OnEnter(mb)
check(tooltipLines[1] == "TitanGrade" and tooltipLines[2] == L.minimapLeft and #tooltipLines == 4, "bulle d'aide du bouton")
P.cursor = { 500, 480 }   -- au-dessus du centre : 90 degrés
mb.scripts.OnDragStart(mb)
mb.scripts.OnUpdate(mb, 0.1)
check(db.minimapAngle == 90 and math.abs(mb.points[1][5] - 80) < 0.1, "glisser : angle 90 : " .. tostring(db.minimapAngle))
mb.scripts.OnDragStop(mb)
check(mb.scripts.OnUpdate == nil, "fin du glisser")
ns.SetOption("showMinimap", false)
check(not mb:IsShown(), "option : bouton masque")
ns.SetOption("showMinimap", true)
check(mb:IsShown(), "option : bouton revenu")

-- Commandes.
SlashCmdList.TITANGRADE("hide")
check(not holder:IsShown() and db.hidden, "/tg hide")
SlashCmdList.TITANGRADE("show")
check(holder:IsShown() and not db.hidden, "/tg show")
SlashCmdList.TITANGRADE("move")
check(holder:IsMouseEnabled() and ns.moveHint:IsShown(), "deplacement")
holder.scripts.OnDragStart(holder)
holder.scripts.OnDragStop(holder)
check(db.pos and db.pos[1] == 100 and db.pos[2] == 100, "position sauvee")
ns.moveButton.scripts.OnClick(ns.moveButton)
check(not ns.IsMoving() and mouseCatchers() == 0, "verrouille, souris libre")
SlashCmdList.TITANGRADE("reset")
check(db.pos == nil, "reset de la position")

-- Ctrl + glisser, hors mode déplacement et en combat.
check(holder.events.MODIFIER_STATE_CHANGED, "ecoute de Ctrl")
holder.scripts.OnDragStart(holder)
check(not holder.dragging, "sans Ctrl, pas de glisser")
fire("PLAYER_REGEN_DISABLED")
P.ctrl = true; fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
check(holder:IsMouseEnabled(), "Ctrl enfonce : souris active")
holder.scripts.OnDragStart(holder)
check(holder.dragging, "Ctrl + glisser demarre")
P.ctrl = false; fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
check(holder:IsMouseEnabled(), "Ctrl relache pendant le glisser : on continue")
holder.scripts.OnDragStop(holder)
check(db.pos and db.pos[1] == 100 and not holder.dragging, "Ctrl + glisser sauve la position")
check(mouseCatchers() == 0, "apres le glisser, souris libre")
P.ctrl = true; fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
P.ctrl = false; fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
check(mouseCatchers() == 0, "Ctrl enfonce puis relache sans glisser : souris libre")
fire("PLAYER_REGEN_ENABLED")
SlashCmdList.TITANGRADE("reset")

-- Profils d'affichage.
local hud, sep = ns.hud, ns.separators
check(db.profile == "table" and ns.bar:IsShown() and not hud.big:IsShown(), "profil table par defaut")
check(not sep[1]:IsShown() and gauges.melee.frame:IsShown(), "table : jauges, pas de traits")
local tableH = holder.h

SlashCmdList.TITANGRADE("profile panel"); tick()
check(db.profile == "panel" and printed[#printed]:find("Panneau compact", 1, true), "/tg profile panel")
check(not ns.bar:IsShown() and ns.title:IsShown(), "panneau : pas de barre, titre garde")
check(sep[1]:IsShown() and sep[2]:IsShown(), "panneau : deux traits")
check(rows.coverage.value:IsShown() and rows.coverage.value.text == "55.9 / 102.4 %", "panneau : couverture")
check(not gauges.melee.frame:IsShown() and gauges.melee.value:IsShown(), "panneau : toucher sans jauge")
check(gauges.melee.missing:IsShown() and gauges.melee.missing.text == "manque 5.2 %",
    "panneau : manque 5,2 % : " .. tostring(gauges.melee.missing.text))
check(gauges.spell.missing.text == "manque 15.0 %", "panneau : sorts, manque 15 %")
check(holder.bg.color[4] > 0.5, "panneau : fond sombre")
check(not hud.big:IsShown(), "panneau : pas de HUD")

SlashCmdList.TITANGRADE("profile"); tick()
check(db.profile == "hud", "/tg profile sans nom : profil suivant")
check(not ns.title:IsShown() and ns.bar:IsShown() and ns.bar.h == 6, "HUD : pas de titre, barre fine")
check(holder.bg.color[4] == 0, "HUD : sans fond")
check(not rows.dodge.value:IsShown() and not gauges.melee.frame:IsShown() and not sep[1]:IsShown(),
    "HUD : ni lignes, ni jauges, ni traits")
check(hud.big:IsShown() and hud.big.text == "55.9 %", "HUD : couverture en grand : " .. tostring(hud.big.text))
check(hud.caption.text == "COUVERTURE vs +3", "HUD : legende : " .. tostring(hud.caption.text))
check(hud.crush.text == "Écrasement 15.0 %" and hud.crit.text == "Crit 4.2 %",
    "HUD : ecrasement et critique : " .. tostring(hud.crush.text) .. " / " .. tostring(hud.crit.text))
check(hud.melee.text and hud.melee.text:find("3.0 / 8.2 %", 1, true), "HUD : toucher melee : " .. tostring(hud.melee.text))
check(hud.spell.text and hud.spell.text:find("2.0 / 17.0 %", 1, true), "HUD : toucher sorts")
check(not hud.badges[1]:IsShown(), "HUD : aucune pastille sans effet actif")

-- Pastilles : Bouclier sacré (rang 2) et le bijou porté, pas un buff quelconque.
P.auras = { { 1126, "Marque du fauve" }, { 20927, "Bouclier sacré" }, { 9999, "Peau de pierre" } }
tick()
check(hud.badges[1]:IsShown() and hud.badges[1].text.text == "Bouclier sacré", "pastille Bouclier sacre")
check(hud.badges[2]:IsShown() and hud.badges[2].text.text == "Peau de pierre", "pastille du bijou")
check(not hud.badges[3]:IsShown(), "pas de pastille pour un buff sans rapport")

-- HUD en combat : total estimé, barre et toucher vivants ; auras secrètes = pastilles
-- des effets d'avant le combat et des sorts lancés.
P.combat = true; P.aurasSecret = true; P.target = { level = 53, enemy = true }
fire("PLAYER_REGEN_DISABLED"); tick()
check(hud.big.text == "~ 55.9 %", "HUD en combat : total estime : " .. tostring(hud.big.text))
check(hud.caption.text == "COUVERTURE vs +1", "HUD en combat : contre la cible")
check(hud.melee.text:find("3.0 / 5.6 %", 1, true), "HUD en combat : toucher secret affiche")
check(hud.badges[1]:IsShown() and hud.badges[1].text.text == "Bouclier sacré"
    and hud.badges[2].text.text == "Peau de pierre", "HUD en combat : pastilles des effets d'avant le combat")
P.auras = nil; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-5", 5277); tick()
check(hud.badges[3]:IsShown() and hud.badges[3].text.text == "Évasion", "HUD en combat : pastille d'un sort lance : " .. tostring(hud.badges[3].text.text))
check(hud.big.text == "~ 105.9 %", "HUD en combat : Evasion comptee : " .. tostring(hud.big.text))
v = visible()
check(near(v.block, 37.8), "HUD en combat : barre juste")
P.combat = false; P.aurasSecret = nil; P.auras = nil
fire("PLAYER_REGEN_ENABLED"); tick()

-- Déplacement en HUD : fond bleu, puis de nouveau transparent.
SlashCmdList.TITANGRADE("move")
check(holder.bg.color[4] > 0.3, "HUD : fond bleu pendant le deplacement")
SlashCmdList.TITANGRADE("move")
check(holder.bg.color[4] == 0, "HUD : transparent apres le deplacement")

SlashCmdList.TITANGRADE("profile bidon"); tick()
check(db.profile == "table" and ns.bar.h == 16 and holder.h == tableH, "retour au profil table, meme taille")
db.profile = "nimporte"; ns.Refresh()
check(db.profile == "table", "profil inconnu remis a table")

-- Langue forcée : le panneau change tout de suite, « auto » revient au client.
check(db.language == "auto" and ns.language == "auto", "langue automatique par defaut")
ns.SetOption("language", "enUS"); tick()
check(ns.title.text == "vs boss level 55 (+3)", "anglais force : " .. tostring(ns.title.text))
check(rows.dodge.label.text == "Dodge", "anglais force : lignes")
check(printed[#printed]:find("/reload", 1, true) and printed[#printed]:find("language changed", 1, true),
    "message de changement de langue, en anglais")
SlashCmdList.TITANGRADE("move")
check(ns.moveButton.text == "Confirm", "bouton de deplacement traduit : " .. tostring(ns.moveButton.text))
SlashCmdList.TITANGRADE("move")
local before = #printed
ns.Refresh()
check(#printed == before, "pas de message si la langue ne change pas")
ns.SetOption("language", "xxXX"); tick()
check(db.language == "auto" and ns.title.text == "vs boss niveau 55 (+3)", "langue inconnue : retour au client")
ns.SetOption("language", "auto"); tick()
check(ns.title.text == "vs boss niveau 55 (+3)", "auto : francais du client")

if mode == "settings" then
    check(category and category.name == "TitanGrade", "categorie Options > AddOns")
    check(#widgets == 11, "11 reglages Blizzard, trouve " .. #widgets)
    check(dropdowns.language and #dropdowns.language == 12 and dropdowns.language[1].value == "auto"
        and dropdowns.language[3].label == "Français", "menu des langues")
    local dropdown = dropdowns.profile
    check(dropdown and #dropdown == 3 and dropdown[1].value == "table" and dropdown[3].label == "HUD minimal",
        "menu des profils")
    registered.profile:SetValue("panel")
    check(not ns.bar:IsShown(), "menu : profil panneau applique")
    registered.profile:SetValue("table")
    SlashCmdList.TITANGRADE("")
    check(opened == 42, "/tg ouvre la page d'options")
    registered.classicCaps:SetValue(true); tick()
    check(gauges.melee.value.text == "3.0 / 9.2 %" and gauges.spell.value.text == "2.0 / 16.0 %",
        "plafonds Classic : " .. tostring(gauges.melee.value.text) .. " " .. tostring(gauges.spell.value.text))
    registered.showDetails:SetValue(false)
    check(not rows.dodge.value:IsShown(), "details masques")
    registered.showSpell:SetValue(false)
    check(not gauges.spell.frame:IsShown() and gauges.melee.frame:IsShown(), "toucher des sorts masque")
    registered.width:SetValue(400); tick()
    check(ns.bar.w == 400 and seg[1].w == 400, "largeur 400")
    W = 400
    v = visible()
    check(near(v.dodge, 5.4), "barre juste a 400 px")
    registered.scale:SetValue(150)
    check(holder.scale == 1.5, "taille 150 %")
    buttons[L.move]()
    check(ns.IsMoving() and not SettingsPanel.shown, "deplacement : options fermees")
    holder.scripts.OnMouseUp(holder, "RightButton")
    check(not ns.IsMoving() and opened == 42, "clic droit : verrouille et rouvre les options")
    db.pos = { 1, 2 }
    evcb["Settings.CategoryDefaulted"](nil, category)
    check(db.pos == nil, "par defaut : position")
else
    SlashCmdList.TITANGRADE("")
    check(printed[#printed]:find("/tg", 1, true), "sans page d'options : aide affichee")
end

-- Aucune erreur Lua ne doit avoir été signalée dans le chat, à aucun moment.
for _, line in ipairs(printed) do
    check(not line:find(L.chatError:gsub("%%s", ""), 1, true), "erreur affichee : " .. line)
end

io.write(failures == 0 and ("mock Forever (" .. mode .. ") OK\n") or ("echecs : " .. failures .. "\n"))
os.exit(failures == 0 and 0 or 1)
