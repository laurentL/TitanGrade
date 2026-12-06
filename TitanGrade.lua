-- TitanGrade : avoidance et toucher d'un tank, en direct, pour WoW Forever.
--
-- En haut, la table d'attaque du monstre contre toi : raté, esquive, parade,
-- blocage, critique, écrasement, coup normal. En dessous, les valeurs de la
-- fiche, la couverture face à son plafond et ton toucher face au sien.
--
-- Hors combat, l'adversaire est un boss générique (ton niveau + 3) ; en
-- combat, c'est ta cible (« ?? » compte comme un boss).
--
-- En combat, Forever rend esquive, parade, blocage et toucher « secrets » :
-- on ne peut ni les additionner ni les comparer. Défense, compétence d'arme
-- (C_SkillInfo) et niveau de la cible restent lisibles. Chaque segment de la
-- barre est une StatusBar : SetValue accepte une valeur secrète, et c'est la
-- plage SetMinMaxValues (non secrète) qui applique l'écart de niveau. Chaque
-- segment s'ancre au bout du remplissage du précédent, dans un cadre qui coupe
-- tout ce qui dépasse 100 % : le critique et l'écrasement poussés hors de la
-- table disparaissent d'eux-mêmes. Les textes passent par SetFormattedText,
-- qui accepte aussi les valeurs secrètes. Les totaux, eux, sont estimés en
-- combat (« ~ ») à partir de la fiche d'avant le combat et des effets connus
-- (Bouclier sacré…) : les auras étant secrètes en combat, on suit les sorts
-- lancés (UNIT_SPELLCAST_SUCCEEDED reste lisible), leur durée et leurs charges
-- (les blocages de UNIT_COMBAT restent lisibles). S'ils ne peuvent pas l'être
-- (bijou utilisé), ils affichent « – ».

local ADDON, ns = ...
local L = ns.L
local Calc = ns.Calc
local WHITE = "Interface\\Buttons\\WHITE8X8"

ns.DEFAULTS = {
    scale = 100,        -- en %
    alpha = 100,        -- en %
    width = 260,        -- largeur de la barre, en pixels
    showDetails = true, -- lignes raté, esquive… sous la barre
    showMelee = true,
    showSpell = true,
    classicCaps = false, -- plafonds de toucher de Classic (sinon ceux du guide Forever)
    profile = "table",   -- table (barre + lignes), panel (lignes seules), hud
    language = "auto",   -- auto (langue du client) ou enUS, frFR…
    showMeasured = true, -- barre et valeurs mesurées sur les coups reçus
    showMinimap = true,  -- bouton autour de la minimap
    minimapAngle = 225,  -- sa position, en degrés (0 = à droite, 90 = en haut)
}

-- Profils d'affichage : table d'attaque, panneau compact, HUD minimal.
ns.PROFILES = { "table", "panel", "hud" }
local PROFILE_OK = { table = true, panel = true, hud = true }
ns.PROFILE_LABELS = { table = "profileTable", panel = "profilePanel", hud = "profileHud" }

local PAD, BAR_H, ROW_H, GAUGE_H, GAP = 8, 16, 14, 8, 6
local HUD_BAR_H, HUD_BIG, HUD_TEXT = 6, 26, 12
local MBAR_H, HUD_MBAR_H, MEASURED_W = 5, 3, 34   -- barre mesurée, colonne grise
local FEW_HITS = 50       -- en dessous, les stats mesurées sont grisées plus fort
local MAX_BADGES = 4
local SEPARATOR = { 0.30, 0.30, 0.33 }
local THROTTLE = 0.2
local HIT_SCALE_MIN = 10   -- échelle minimale des jauges de toucher, en %
local CR_MELEE = CR_HIT_MELEE or 6
local CR_SPELL = CR_HIT_SPELL or 8
local DEFAULT_POS = { 0, -180 }

local COLORS = {
    miss = { 0.67, 0.67, 0.67 },
    dodge = { 0.35, 0.78, 0.35 },
    parry = { 0.31, 0.59, 0.94 },
    block = { 0.90, 0.75, 0.24 },
    crit = { 0.90, 0.27, 0.20 },
    crush = { 0.55, 0.12, 0.12 },
    hit = { 0.24, 0.24, 0.26 },
}
local GOOD = { 0.31, 0.86, 0.39 }
local CLOSE = { 1.00, 0.67, 0.16 }
local BAD = { 0.92, 0.27, 0.24 }
local NEUTRAL = { 0.92, 0.92, 0.92 }
local MUTED = { 0.60, 0.60, 0.60 }
local DIM = { 0.42, 0.42, 0.42 }
local TITLE = { 0.95, 0.89, 0.56 }
local CLOSE_MARGIN = 10    -- en points de %, sous le plafond : orange

-- Formats sans mots, communs à toutes les langues.
local FMT_PAIR = "%s / %s %%"
local FMT_HIDDEN = "– / %s %%"      -- somme secrète en combat
local FMT_SECRET = "%.1f / %s %%"   -- bonus en % secret, plafond lisible
local FMT_TOTAL = "%s %%"
local FMT_TOTAL_HIDDEN = "– %"     -- somme secrète en combat, sans estimation
local FMT_ESTIMATE = "~ "           -- devant un total estimé en combat

local SEGMENTS = { "miss", "dodge", "parry", "block", "crit", "crush" }
local SECRET_SEGMENTS = { dodge = true, parry = true, block = true }

local issecret = issecretvalue or function() return false end
local floor = math.floor

local db
local inCombat = false

local function Plain(v) return v ~= nil and not issecret(v) end

local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

-- ---------------------------------------------------------------- lecture

-- Dernières valeurs lisibles, pour le cas où une lecture deviendrait secrète.
local cache = { defense = nil, weapon = nil, meleeRating = 0, spellRating = 0, meleeTotal = nil, spellTotal = nil }

local function SkillLine(id)
    if not (C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID) then return nil end
    local info = Read(C_SkillInfo.GetSkillLineInfoByID, id)
    if type(info) ~= "table" or (issecrettable and issecrettable(info)) then return nil end
    local rank, modifier = info.rank, info.modifier or 0
    if not (Plain(rank) and Plain(modifier)) or info.maxRank == 0 then return nil end
    return rank + modifier
end

local function Defense()
    local value = SkillLine(Calc.DEFENSE_SKILL_LINE)
    if not value then
        local base, modifier = Read(UnitDefenseSkill, "player")
        if Plain(base) and Plain(modifier) then value = base + modifier end
    end
    if value then cache.defense = value end
    return cache.defense
end

local function WeaponSkill()
    local line = Calc.UNARMED_SKILL_LINE
    local item = Read(GetInventoryItemID, "player", 16)
    if Plain(item) and C_Item and C_Item.GetItemInfoInstant then
        local ok, sub = pcall(function() return (select(7, C_Item.GetItemInfoInstant(item))) end)
        if ok and Plain(sub) then line = Calc.WEAPON_SKILL_LINE[sub] or line end
    end
    local value = SkillLine(line)
    if value then cache.weapon = value end
    return cache.weapon
end

-- Niveau de l'adversaire : la cible en combat, sinon un boss générique.
local function Opponent(level)
    if inCombat and Read(UnitExists, "target") and Read(UnitCanAttack, "player", "target") then
        local tl = Read(UnitLevel, "target")
        if Plain(tl) then return Calc.AttackerLevel(level, tl), true end
    end
    return Calc.AttackerLevel(level, nil), false
end

-- Toucher : bonus des scores + bonus en % de l'équipement. En combat, les deux
-- sont secrets ; le score et le total sont appris hors combat (cache.meleeRating,
-- cache.meleeTotal…) pour estimer le total en combat.
local function Hit(cr, modifierFn, key)
    local rating = Read(GetCombatRatingBonus, cr) or 0
    local modifier = Read(modifierFn) or 0
    if Plain(rating) then cache[key .. "Rating"] = rating else rating = nil end
    if rating and Plain(modifier) then cache[key .. "Total"] = rating + modifier end
    return rating, modifier
end

-- Effets actifs qui changent l'avoidance : quelques sorts de classe connus,
-- avec leur bonus, leur durée et leurs charges (règles Classic 1.12 : chaque
-- blocage consomme une charge), et le sort « Utiliser » des deux bijoux
-- portés, dont le bonus et la durée sont inconnus. Hors combat,
-- les valeurs du jeu les comptent déjà ; en combat, ils servent à estimer les
-- totaux (voir Estimate) et donnent les pastilles du HUD.
local EFFECT_SPELLS = {
    [20925] = { kind = "block", bonus = 30, duration = 10, charges = 4 },  -- Bouclier sacré, rangs 1 à 3
    [20927] = { kind = "block", bonus = 30, duration = 10, charges = 4 },
    [20928] = { kind = "block", bonus = 30, duration = 10, charges = 4 },
    [2565] = { kind = "block", bonus = 75, duration = 5, charges = 1 },    -- Maîtrise du blocage
    [5277] = { kind = "dodge", bonus = 50, duration = 15 },   -- Évasion
}
local TRINKET = { kind = "trinket" }
local FOREVER = math.huge

local function Now() return Read(GetTime) or 0 end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local name = Read(C_Spell.GetSpellName, id)
        if Plain(name) then return name end
    end
    local name = Read(GetSpellInfo, id)
    if Plain(name) then return name end
end

-- Sorts suivis, par numéro et par nom (un rang absent de la liste garde le nom).
local function KnownSpells()
    local wanted, byName = {}, {}
    for id, effect in pairs(EFFECT_SPELLS) do
        wanted[id] = effect
        local name = SpellName(id)
        if name then byName[name] = effect end
    end
    if C_Item and C_Item.GetItemSpell then
        for _, slot in ipairs({ 13, 14 }) do
            local item = Read(GetInventoryItemID, "player", slot)
            if Plain(item) then
                local name, id = Read(C_Item.GetItemSpell, item)
                if Plain(id) then wanted[id] = TRINKET end
                if Plain(name) then byName[name] = TRINKET end
            end
        end
    end
    return wanted, byName
end

-- Renvoie la liste des effets actifs et true si toutes les auras ont pu être
-- lues (false si l'une d'elles est secrète, toujours le cas en combat sur
-- Forever : la liste peut alors être incomplète).
local function ActiveEffects()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return {}, false end
    -- Le jeu peut aussi renvoyer « aucune aura » : on se fie à C_Secrets.
    local hidden = C_Secrets and Read(C_Secrets.ShouldAurasBeSecret)
    if Plain(hidden) and hidden == true then return {}, false end
    local wanted, byName = KnownSpells()
    local found, seen = {}, {}
    for i = 1, 40 do
        local aura = Read(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if aura == nil then break end
        if type(aura) ~= "table" or (issecrettable and issecrettable(aura)) then return found, false end
        local id, name = aura.spellId, aura.name
        if not (Plain(id) and Plain(name)) then return found, false end
        local effect = wanted[id] or byName[name]
        if effect and not seen[name] then
            seen[name] = true
            local ends = aura.expirationTime
            if not (Plain(ends) and type(ends) == "number" and ends > 0) then ends = FOREVER end
            local charges = effect.charges
            local left = aura.applications
            if charges and Plain(left) and type(left) == "number" and left > 0 then charges = left end
            found[#found + 1] = { name = name, kind = effect.kind, bonus = effect.bonus, ends = ends, charges = charges }
        end
    end
    return found, true
end
ns.ActiveEffects = ActiveEffects

-- Dernière fiche lisible (hors combat), avec les effets actifs à ce moment-là
-- et leur fin.
local before

-- Sorts suivis lancés par le joueur : en combat, les auras sont secrètes mais
-- UNIT_SPELLCAST_SUCCEEDED donne encore le numéro du sort (vérifié en jeu).
local casts = {}

-- Heures des derniers blocages : UNIT_COMBAT donne encore l'action (BLOCK) en
-- combat, seul le montant est secret (vérifié en jeu). Chaque blocage consomme
-- une charge des effets de blocage (Bouclier sacré…).
local blocks = {}

local function OnHit(action, flag)
    local blocked = (Plain(action) and action == "BLOCK") or (Plain(flag) and flag == "BLOCK")
    if not blocked then return end
    local now = Now()
    blocks[#blocks + 1] = now
    while blocks[1] and blocks[1] < now - 60 do table.remove(blocks, 1) end
end
ns.OnHit = OnHit

-- Un effet à charges est épuisé quand il y a eu autant de blocages que de
-- charges depuis son début.
local function Spent(e, from)
    if not (e.charges and e.kind == "block") then return false end
    local n = 0
    for _, at in ipairs(blocks) do
        if at > from then n = n + 1 end
    end
    return n >= e.charges
end

local function OnCast(id)
    if not Plain(id) then return end
    local wanted, byName = KnownSpells()
    local name = SpellName(id)
    local effect = wanted[id] or (name and byName[name])
    if not effect then return end
    local now = Now()
    ns.lastCastId = id   -- pour /tg debug
    if ns.debugOn and ns.debugOn() then ns.DebugLog("sort lancé : " .. id) end
    casts[name or tostring(id)] = {
        kind = effect.kind, bonus = effect.bonus, at = now, charges = effect.charges,
        ends = effect.duration and now + effect.duration or FOREVER,
    }
end
ns.OnCast = OnCast

-- En combat, esquive, parade et blocage sont secrets : on repart de la fiche
-- d'avant le combat, on retire le bonus des effets connus qui ont pris fin et on
-- ajoute celui des effets apparus. Si les auras restent lisibles, elles disent
-- quels effets sont actifs ; sinon (Forever), on le déduit de la fin des effets
-- notée hors combat et des sorts lancés depuis, actifs toute leur durée ou
-- jusqu'à leur dernière charge consommée par un blocage.
-- Renvoie l'estimation, nil si un effet au bonus inconnu (un bijou) a changé,
-- puis les effets jugés actifs, par nom.
local function Estimate(effects, known)
    if not (before and before.effects) then return nil end
    local now = {}
    if known then
        for _, e in ipairs(effects) do now[e.name] = e end
    else
        local t = Now()
        for name, e in pairs(before.effects) do
            if e.ends > t and not Spent(e, before.time) then now[name] = e end
        end
        for name, c in pairs(casts) do
            if c.at >= before.time and c.ends > t and not Spent(c, c.at) then now[name] = c end
        end
    end
    local est = { dodge = before.dodge, parry = before.parry, block = before.block }
    for name, e in pairs(now) do
        if not before.effects[name] then
            if not e.bonus then return nil, now end
            est[e.kind] = est[e.kind] + e.bonus
        end
    end
    for name, e in pairs(before.effects) do
        if not now[name] then
            if not e.bonus then return nil, now end
            est[e.kind] = math.max(0, est[e.kind] - e.bonus)
        end
    end
    return est, now
end

function ns.Snapshot()
    local s = {}
    s.level = Read(UnitLevel, "player") or 1
    s.defense = Defense()
    s.weapon = WeaponSkill()
    s.attacker, s.isTarget = Opponent(s.level)
    s.dodge = Read(GetDodgeChance) or 0
    s.parry = Read(GetParryChance) or 0
    s.block = Read(GetBlockChance) or 0
    s.meleeRating, s.meleeMod = Hit(CR_MELEE, GetHitModifier, "melee")
    s.spellRating, s.spellMod = Hit(CR_SPELL, GetSpellHitModifier, "spell")
    local effects, known = ActiveEffects()
    s.effects = effects
    s.readable = Plain(s.dodge) and Plain(s.parry) and Plain(s.block)
    if s.readable then
        local set
        if known then
            set = {}
            for _, e in ipairs(effects) do set[e.name] = e end
        end
        before = { dodge = s.dodge, parry = s.parry, block = s.block, effects = set, time = Now() }
    else
        local active
        s.estimate, active = Estimate(effects, known)
        -- Auras secrètes : les pastilles viennent des effets jugés actifs.
        if not known and active then
            local list = {}
            for name, e in pairs(active) do list[#list + 1] = { name = name, kind = e.kind } end
            table.sort(list, function(x, y) return x.name < y.name end)
            s.effects = list
        end
        if ns.debugOn and ns.debugOn() then
            local names = {}
            for _, e in ipairs(s.effects or {}) do names[#names + 1] = e.name end
            local est = s.estimate
            local text = est and ("esquive %.1f, parade %.1f, blocage %.1f"):format(est.dodge, est.parry, est.block)
                or "impossible"
            text = ("estimation : %s (effets : %s)"):format(text, #names > 0 and table.concat(names, ", ") or "aucun")
            if text ~= ns.lastEstimate then
                ns.lastEstimate = text
                ns.DebugLog(text)
            end
        end
    end
    return s
end

-- ---------------------------------------------------------------- cadre

local holder = CreateFrame("Frame", "TitanGradeFrame", UIParent)
holder:SetFrameStrata("MEDIUM")
holder:SetClampedToScreen(true)
holder:SetMovable(true)
ns.holder = holder

local bg = holder:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0.05, 0.05, 0.06, 0.82)
holder.bg = bg

local function Font(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    return fs
end

local function Color(target, c, alpha)
    if target.SetTextColor then target:SetTextColor(c[1], c[2], c[3], alpha or 1)
    else target:SetVertexColor(c[1], c[2], c[3], alpha or 1) end
end

local title = Font(holder, "GameFontNormal")
Color(title, TITLE)
ns.title = title

-- Barre : un fond (coup normal) et un cadre qui coupe à 100 %.
local bar = CreateFrame("Frame", nil, holder)
bar:SetHeight(BAR_H)
bar:SetClipsChildren(true)
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints()
barBg:SetTexture(WHITE)
Color(barBg, COLORS.hit)
ns.bar = bar

local segments = {}
local previous
for i, key in ipairs(SEGMENTS) do
    local sb = CreateFrame("StatusBar", nil, bar)
    sb:SetStatusBarTexture(WHITE)
    local c = COLORS[key]
    sb:SetStatusBarColor(c[1], c[2], c[3], 1)
    sb:SetMinMaxValues(0, 100)
    sb:SetValue(0)
    sb:SetHeight(BAR_H)
    if previous then
        sb:SetPoint("LEFT", previous:GetStatusBarTexture(), "RIGHT")
    else
        sb:SetPoint("LEFT", bar, "LEFT")
    end
    sb.key = key
    segments[i], segments[key] = sb, sb
    previous = sb
end
ns.segments = segments

-- Barre mesurée : la table d'attaque telle que les coups reçus la montrent
-- (statistiques par écart de niveau), fine, sous la barre calculée. Valeurs
-- lisibles : de simples textures dont on calcule la largeur.
local mbar = CreateFrame("Frame", nil, holder)
mbar:SetHeight(MBAR_H)
mbar:SetClipsChildren(true)
local mbarBg = mbar:CreateTexture(nil, "BACKGROUND")
mbarBg:SetAllPoints()
mbarBg:SetTexture(WHITE)
Color(mbarBg, COLORS.hit)
mbar.parts = {}
for i, key in ipairs(SEGMENTS) do
    local t = mbar:CreateTexture(nil, "ARTWORK")
    t:SetTexture(WHITE)
    Color(t, COLORS[key])
    t:Hide()
    mbar.parts[i], mbar.parts[key] = t, t
end
ns.mbar = mbar

-- Petit texte gris (valeurs mesurées).
local function SmallFont(size)
    local fs = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local path = (fs.GetFont and fs:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    fs:SetFont(path, size or 9, "")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    fs:SetJustifyH("RIGHT")
    Color(fs, MUTED)
    return fs
end
mbar.caption = SmallFont(8)

-- Lignes de texte : un libellé à gauche, une valeur à droite.
local rows = {}
local function Row(key)
    local r = { key = key }
    r.label = Font(holder)
    r.value = Font(holder)
    r.value:SetJustifyH("RIGHT")
    rows[key] = r
    return r
end
for _, key in ipairs({ "miss", "dodge", "parry", "block", "avoidance", "coverage", "crush", "crit" }) do Row(key) end
-- Colonne grise du mesuré (profil table) et note sur l'évitement (panneau).
for _, key in ipairs({ "avoidance", "coverage", "crush", "crit" }) do rows[key].measured = SmallFont(9) end
rows.avoidance.note = SmallFont(8)
for _, key in ipairs({ "miss", "dodge", "parry", "block" }) do
    local swatch = holder:CreateTexture(nil, "ARTWORK")
    swatch:SetTexture(WHITE)
    swatch:SetSize(6, 8)
    Color(swatch, COLORS[key])
    rows[key].swatch = swatch
end
ns.rows = rows

-- Jauges de toucher : deux StatusBars à la suite (score, puis bonus en %),
-- un trait au plafond, et le texte « valeur / plafond » à droite.
local function Gauge(key)
    local g = { key = key }
    g.label = Font(holder)
    g.value = Font(holder)
    g.value:SetJustifyH("RIGHT")
    g.frame = CreateFrame("Frame", nil, holder)
    g.frame:SetHeight(GAUGE_H)
    g.frame:SetClipsChildren(true)
    local back = g.frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetTexture(WHITE)
    back:SetVertexColor(0.16, 0.16, 0.18, 1)
    g.rating = CreateFrame("StatusBar", nil, g.frame)
    g.modifier = CreateFrame("StatusBar", nil, g.frame)
    for _, sb in ipairs({ g.rating, g.modifier }) do
        sb:SetStatusBarTexture(WHITE)
        sb:SetStatusBarColor(CLOSE[1], CLOSE[2], CLOSE[3], 1)
        sb:SetHeight(GAUGE_H)
        sb:SetMinMaxValues(0, HIT_SCALE_MIN)
        sb:SetValue(0)
    end
    g.rating:SetPoint("LEFT", g.frame, "LEFT")
    g.modifier:SetPoint("LEFT", g.rating:GetStatusBarTexture(), "RIGHT")
    g.mark = g.frame:CreateTexture(nil, "OVERLAY")
    g.mark:SetTexture(WHITE)
    g.mark:SetVertexColor(1, 1, 1, 1)
    g.mark:SetSize(2, GAUGE_H + 4)
    return g
end
local gauges = { melee = Gauge("melee"), spell = Gauge("spell") }
ns.gauges = gauges

-- Profil d'affichage choisi, « table » par défaut.
local function Profile()
    local p = db and db.profile
    return PROFILE_OK[p] and p or "table"
end
ns.Profile = Profile

-- Fond : bleu pendant le déplacement, aucun pour le HUD, sombre sinon.
local function ApplyBackground()
    if holder.moving then
        bg:SetColorTexture(0.2, 0.6, 1, 0.45)
    elseif Profile() == "hud" then
        bg:SetColorTexture(0, 0, 0, 0)
    else
        bg:SetColorTexture(0.05, 0.05, 0.06, 0.82)
    end
end

-- Panneau compact : deux traits entre les blocs, et « manque x % » sous le toucher.
local separators = {}
for i = 1, 2 do
    local t = holder:CreateTexture(nil, "ARTWORK")
    t:SetTexture(WHITE)
    Color(t, SEPARATOR)
    t:SetHeight(1)
    separators[i] = t
end
ns.separators = separators
for _, g in pairs(gauges) do
    g.missing = Font(holder)
    g.missing:SetJustifyH("RIGHT")
    Color(g.missing, MUTED)
end

-- HUD minimal : la couverture en grand, sans fond, puis écrasement, critique,
-- toucher et pastilles des effets actifs. Une barre fine reprend la table
-- d'attaque, qui reste juste en combat quand le total est masqué.
local function HudFont(size)
    local fs = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local path = (fs.GetFont and fs:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    fs:SetFont(path, size, "OUTLINE")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    return fs
end
local hud = {
    big = HudFont(HUD_BIG),
    caption = HudFont(9),
    crush = HudFont(HUD_TEXT),
    crit = HudFont(HUD_TEXT),
    measured = HudFont(11),
    badges = {},
}
Color(hud.caption, MUTED)
Color(hud.measured, MUTED)
for _, g in pairs(gauges) do g.hud = HudFont(HUD_TEXT) end
hud.melee, hud.spell = gauges.melee.hud, gauges.spell.hud
for i = 1, MAX_BADGES do
    local b = CreateFrame("Frame", nil, holder)
    b:SetHeight(16)
    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.08, 0.08, 0.08, 0.85)
    b.edges = {}
    -- Bordure d'un pixel : haut, bas, gauche, droite.
    for j, corners in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                               { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local e = b:CreateTexture(nil, "BORDER")
        e:SetTexture(WHITE)
        e:SetPoint(corners[1])
        e:SetPoint(corners[2])
        if j <= 2 then e:SetHeight(1) else e:SetWidth(1) end
        b.edges[j] = e
    end
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER")
    b:Hide()
    hud.badges[i] = b
end
ns.hud = hud

local function Place(region, point, x, y)
    region:ClearAllPoints()
    region:SetPoint(point, holder, "TOPLEFT", x, -y)
end

local function ShowAll(list, on)
    for _, r in ipairs(list) do r:SetShown(on) end
end

local function LayoutHud(width)
    local cx = PAD + width / 2
    local y = PAD
    Place(hud.big, "TOP", cx, y)
    y = y + HUD_BIG + 4
    Place(hud.caption, "TOP", cx, y)
    y = y + 13
    bar:SetHeight(HUD_BAR_H)
    for _, sb in ipairs(segments) do sb:SetHeight(HUD_BAR_H) end
    Place(bar, "TOPLEFT", PAD, y)
    y = y + HUD_BAR_H
    if db.showMeasured ~= false then
        mbar:SetShown(true)
        mbar:SetHeight(HUD_MBAR_H)
        Place(mbar, "TOPLEFT", PAD, y + 2)
        y = y + 2 + HUD_MBAR_H
        hud.measured:SetShown(true)
        hud.measured:ClearAllPoints()
        hud.measured:SetPoint("BOTTOMLEFT", hud.big, "BOTTOMRIGHT", 8, 3)
    end
    y = y + GAP
    Place(hud.crush, "TOPLEFT", PAD, y)
    Place(hud.crit, "TOPRIGHT", PAD + width, y)
    y = y + HUD_TEXT + 6
    for _, key in ipairs({ "melee", "spell" }) do
        local fs = gauges[key].hud
        local on = (key == "melee" and db.showMelee ~= false) or (key == "spell" and db.showSpell ~= false)
        fs:SetShown(on)
        if on then
            Place(fs, "TOP", cx, y)
            y = y + HUD_TEXT + 6
        end
    end
    hud.badgeY = y + 2
    hud.center = cx
    y = y + 2 + 16
    holder:SetSize(width + 2 * PAD, y + PAD)
end

-- Place les éléments selon le profil, la largeur et les options.
local function Layout()
    local profile = Profile()
    local width = floor(tonumber(db.width) or ns.DEFAULTS.width)
    if width < 160 then width = 160 elseif width > 600 then width = 600 end
    local isHud, isPanel = profile == "hud", profile == "panel"
    bar:SetWidth(width)
    for _, sb in ipairs(segments) do sb:SetWidth(width) end
    bar:SetShown(not isPanel)
    mbar:SetWidth(width)
    mbar.w = width
    local measured = db.showMeasured ~= false

    -- Tout ce qui n'appartient qu'à un profil est d'abord masqué.
    ShowAll({ hud.big, hud.caption, hud.crush, hud.crit, hud.melee, hud.spell }, isHud)
    ShowAll({ mbar, mbar.caption, hud.measured, rows.avoidance.note }, false)
    if not isHud then for _, b in ipairs(hud.badges) do b:Hide() end end
    ShowAll(separators, false)
    title:SetShown(not isHud)
    for _, r in pairs(rows) do
        r.label:SetShown(false)
        r.value:SetShown(false)
        if r.swatch then r.swatch:SetShown(false) end
        if r.measured then r.measured:SetShown(false) end
    end
    for _, g in pairs(gauges) do
        ShowAll({ g.label, g.value, g.frame, g.missing }, false)
    end
    if isHud then
        LayoutHud(width)
        return
    end

    Place(title, "TOPLEFT", PAD, PAD)
    local y = PAD + 14 + 4
    if not isPanel then
        bar:SetHeight(BAR_H)
        for _, sb in ipairs(segments) do sb:SetHeight(BAR_H) end
        Place(bar, "TOPLEFT", PAD, y)
        y = y + BAR_H
        if measured then
            mbar:SetShown(true)
            mbar:SetHeight(MBAR_H)
            Place(mbar, "TOPLEFT", PAD, y + 3)
            y = y + 3 + MBAR_H
            mbar.caption:SetShown(true)
            Place(mbar.caption, "TOPRIGHT", PAD + width, y + 1)
            y = y + 9
        end
        y = y + GAP
    else
        y = y + 2
    end
    -- Profil table : colonne grise du mesuré à droite des valeurs.
    local column = measured and not isPanel and MEASURED_W or 0
    local details = db.showDetails ~= false
    local order = { "miss", "dodge", "parry", "block", "avoidance", "coverage", "crush", "crit" }
    for _, key in ipairs(order) do
        local r = rows[key]
        if details then
            r.label:SetShown(true)
            r.value:SetShown(true)
            if key == "avoidance" then
                if isPanel then
                    separators[1]:SetShown(true)
                    separators[1]:SetWidth(width)
                    Place(separators[1], "TOPLEFT", PAD, y + 2)
                    y = y + 6
                else
                    y = y + 3
                end
            end
            local indent = r.swatch and 10 or 0
            Place(r.label, "TOPLEFT", PAD + indent, y)
            Place(r.value, "TOPRIGHT", PAD + width - column, y)
            if r.measured and column > 0 then
                r.measured:SetShown(true)
                Place(r.measured, "TOPRIGHT", PAD + width, y + 1)
            end
            if r.note and measured and isPanel then
                r.note:SetShown(true)
                r.note:ClearAllPoints()
                r.note:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
            end
            if r.swatch then
                r.swatch:SetShown(true)
                Place(r.swatch, "TOPLEFT", PAD, y + 2)
            end
            y = y + ROW_H
        end
    end
    local anyHit = db.showMelee ~= false or db.showSpell ~= false
    if details and anyHit then
        if isPanel then
            separators[2]:SetShown(true)
            separators[2]:SetWidth(width)
            Place(separators[2], "TOPLEFT", PAD, y + 2)
            y = y + 7
        else
            y = y + GAP
        end
    end
    -- La jauge commence après le plus long des deux libellés (« Toucher
    -- mêlée » déborde de 70 px en français), au moins à 70 px.
    gauges.melee.label:SetText(L.hitMelee)
    gauges.spell.label:SetText(L.hitSpell)
    local labelW, valueW = 70, 90
    for _, g in pairs(gauges) do
        local w = g.label:GetStringWidth()
        if type(w) == "number" and w + 8 > labelW then labelW = math.ceil(w + 8) end
    end
    for _, key in ipairs({ "melee", "spell" }) do
        local g = gauges[key]
        local on = (key == "melee" and db.showMelee ~= false) or (key == "spell" and db.showSpell ~= false)
        if on then
            g.label:SetShown(true)
            g.value:SetShown(true)
            Place(g.label, "TOPLEFT", PAD, y)
            Place(g.value, "TOPRIGHT", PAD + width, y)
            if isPanel then
                -- Panneau : pas de jauge, « manque x % » sous la valeur.
                y = y + ROW_H
                g.missing:SetShown(true)
                Place(g.missing, "TOPRIGHT", PAD + width, y)
                y = y + ROW_H
            else
                g.frame:SetShown(true)
                g.frame:ClearAllPoints()
                g.frame:SetPoint("TOPLEFT", holder, "TOPLEFT", PAD + labelW, -y - 3)
                local gw = width - labelW - valueW
                if gw < 30 then gw = 30 end
                g.frame:SetWidth(gw)
                g.rating:SetWidth(gw)
                g.modifier:SetWidth(gw)
                g.width = gw
                y = y + ROW_H + 2
            end
        end
    end
    holder:SetSize(width + 2 * PAD, y + PAD - 2)
end

-- ---------------------------------------------------------------- affichage

local function Pct(v) return ("%.1f"):format(v) end

local function CapColor(value, cap)
    if value >= cap then return GOOD end
    if value >= cap - CLOSE_MARGIN then return CLOSE end
    return BAD
end

local function ShowValue(fs, value, fmt)
    fs:SetFormattedText(fmt or "%.1f %%", value)   -- accepte une valeur secrète
end

-- Écrit la valeur du toucher à droite de la jauge et sur la ligne du HUD
-- (« Toucher mêlée 3.0 / 8.2 % ») ; les arguments peuvent être secrets.
local function GaugeText(g, label, color, fmt, ...)
    g.value:SetFormattedText(fmt, ...)
    g.hud:SetFormattedText("%s  " .. fmt, label, ...)
    Color(g.value, color)
    Color(g.hud, color)
end

local function PaintGauge(g, rating, modifier, cap, label)
    g.label:SetText(label)
    local top = cap * 1.25
    if top < HIT_SCALE_MIN then top = HIT_SCALE_MIN end
    g.rating:SetMinMaxValues(0, top)
    g.modifier:SetMinMaxValues(0, top)
    local knownRating = cache[g.key .. "Rating"]
    g.rating:SetValue(rating or knownRating or 0)
    g.modifier:SetValue(modifier)
    g.mark:ClearAllPoints()
    g.mark:SetPoint("CENTER", g.frame, "LEFT", (g.width or 0) * cap / top, 0)
    local readable = rating ~= nil and Plain(rating) and Plain(modifier)
    local color
    if readable then
        local total = rating + modifier
        color = total >= cap and GOOD or CLOSE
        GaugeText(g, label, color, FMT_PAIR, Pct(total), Pct(cap))
        if total < cap then
            g.missing:SetFormattedText(L.hitMissing, Pct(cap - total))
        else
            g.missing:SetText("")
        end
    else
        -- Somme impossible en combat : avec un score nul hors combat, le bonus
        -- en % seul est le total exact ; sinon on reprend le total d'avant le
        -- combat (« ~ »), le toucher ne bougeant guère pendant un combat.
        local known = cache[g.key .. "Total"]
        g.missing:SetText("")
        if rating == nil and knownRating == 0 then
            color = NEUTRAL
            GaugeText(g, label, color, FMT_SECRET, modifier, Pct(cap))
        elseif known then
            color = known >= cap and GOOD or CLOSE
            GaugeText(g, label, color, FMT_ESTIMATE .. FMT_PAIR, Pct(known), Pct(cap))
            if known < cap then g.missing:SetFormattedText(FMT_ESTIMATE .. L.hitMissing, Pct(cap - known)) end
        else
            color = NEUTRAL
            GaugeText(g, label, color, FMT_HIDDEN, Pct(cap))
        end
    end
    g.rating:SetStatusBarColor(color[1], color[2], color[3], 1)
    g.modifier:SetStatusBarColor(color[1], color[2], color[3], 1)
end

local BADGE_COLORS = { block = COLORS.block, dodge = COLORS.dodge, parry = COLORS.parry, trinket = GOOD }

-- Pastilles du HUD, centrées sous le toucher.
local function PaintBadges(effects)
    local list = effects or {}
    local widths, total = {}, 0
    for i, b in ipairs(hud.badges) do
        local e = list[i]
        if e then
            local c = BADGE_COLORS[e.kind] or NEUTRAL
            b.text:SetText(e.name)
            Color(b.text, c)
            for _, edge in ipairs(b.edges) do Color(edge, c) end
            local w = b.text:GetStringWidth()
            widths[i] = floor((type(w) == "number" and w or 60) + 12)
            b:SetWidth(widths[i])
            total = total + widths[i] + (i > 1 and 6 or 0)
        end
        b:SetShown(e ~= nil)
    end
    local x = (hud.center or 0) - total / 2
    for i, b in ipairs(hud.badges) do
        if widths[i] then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", holder, "TOPLEFT", x, -(hud.badgeY or 0))
            x = x + widths[i] + 6
        end
    end
end

-- Statistiques mesurées de l'écart de niveau courant (voir RecordHit) : la
-- barre fine, la colonne grise, la note du panneau et le total gris du HUD.
local function PaintMeasured(diff)
    local b = type(db.stats) == "table" and db.stats[diff]
    local n = type(b) == "table" and tonumber(b.n) or 0
    local texts = { avoidance = "", coverage = "", crush = "", crit = "" }
    if n > 0 then
        local function rate(k) return (tonumber(b[k]) or 0) * 100 / n end
        local x, width = 0, mbar.w or 0
        for _, key in ipairs(SEGMENTS) do
            local t = mbar.parts[key]
            local w = width * rate(key) / 100
            if x + w > width then w = width - x end
            if w >= 0.5 then
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", mbar, "TOPLEFT", x, 0)
                t:SetPoint("BOTTOMLEFT", mbar, "BOTTOMLEFT", x, 0)
                t:SetWidth(w)
                t:Show()
                x = x + w
            else
                t:Hide()
            end
        end
        local avoid = rate("miss") + rate("dodge") + rate("parry")
        local cover = avoid + rate("block")
        texts.avoidance, texts.coverage = Pct(avoid), Pct(cover)
        texts.crush, texts.crit = Pct(rate("crush")), Pct(rate("crit"))
        mbar.caption:SetFormattedText(L.statsMeasured, n)
        rows.avoidance.note:SetFormattedText(L.statsMeasuredShort, Pct(avoid), n)
        hud.measured:SetFormattedText(FMT_TOTAL, Pct(cover))
    else
        for _, t in ipairs(mbar.parts) do t:Hide() end
        mbar.caption:SetText(L.statsNone)
        rows.avoidance.note:SetText("")
        hud.measured:SetText("")
    end
    local c = n < FEW_HITS and DIM or MUTED
    for key, text in pairs(texts) do
        rows[key].measured:SetText(text)
        Color(rows[key].measured, c)
    end
    Color(mbar.caption, c)
    Color(rows.avoidance.note, c)
    Color(hud.measured, c)
end

local function Paint(s)
    local level, attacker = s.level, s.attacker
    if s.isTarget then
        local diff = attacker - level
        title:SetFormattedText(L.vsTarget, attacker, (diff >= 0 and "+" or "") .. diff)
    else
        title:SetFormattedText(L.vsBoss, attacker)
    end

    local offset = Calc.Offset(level, attacker)
    local defense = s.defense or level * 5
    local sheetMiss = Calc.SheetMiss(level, defense)
    local crit = Calc.Crit(defense, attacker)
    local crush = Calc.Crush(level, defense, attacker)

    -- Barre : raté, critique et écrasement sont lisibles ; esquive, parade et
    -- blocage peuvent être secrets, l'écart de niveau passe par la plage.
    segments.miss:SetMinMaxValues(0, 100)
    segments.miss:SetValue(Calc.SheetMiss(level, defense) - offset)
    for key in pairs(SECRET_SEGMENTS) do
        segments[key]:SetMinMaxValues(offset, offset + 100)
        segments[key]:SetValue(s[key])
    end
    segments.crit:SetMinMaxValues(0, 100)
    segments.crit:SetValue(crit)
    segments.crush:SetMinMaxValues(0, 100)
    segments.crush:SetValue(crush)

    -- Lignes : valeurs de la fiche (contre ton niveau), comme la fiche du jeu.
    rows.miss.label:SetFormattedText(L.miss, defense)
    ShowValue(rows.miss.value, sheetMiss)
    rows.dodge.label:SetText(L.dodge)
    rows.parry.label:SetText(L.parry)
    rows.block.label:SetText(L.block)
    for key in pairs(SECRET_SEGMENTS) do ShowValue(rows[key].value, s[key]) end
    rows.avoidance.label:SetText(L.avoidance)
    rows.coverage.label:SetText(L.coverage)
    rows.crush.label:SetText(L.crush)
    rows.crit.label:SetText(L.crit)

    -- Hors combat, les totaux sont exacts ; en combat, estimés (« ~ ») à partir
    -- de la fiche d'avant le combat et des effets apparus ou disparus.
    local cap = Calc.CoverageCap(level, attacker)
    local base = s.readable and s or s.estimate
    if base then
        local mark = s.readable and "" or FMT_ESTIMATE
        local t = Calc.Table(level, defense, attacker, base.dodge, base.parry, base.block)
        rows.avoidance.value:SetFormattedText(mark .. FMT_TOTAL, Pct(t.sheetAvoidance))
        Color(rows.avoidance.value, NEUTRAL)
        rows.coverage.value:SetFormattedText(mark .. FMT_PAIR, Pct(t.sheetCoverage), Pct(cap))
        Color(rows.coverage.value, CapColor(t.sheetCoverage, cap))
        crit, crush = t.crit, t.crush
        hud.big:SetFormattedText(mark .. FMT_TOTAL, Pct(t.sheetCoverage))
        Color(hud.big, CapColor(t.sheetCoverage, cap))
    else
        hud.big:SetText(FMT_TOTAL_HIDDEN)
        Color(hud.big, MUTED)
        rows.avoidance.value:SetText(FMT_TOTAL_HIDDEN)
        Color(rows.avoidance.value, MUTED)
        rows.coverage.value:SetFormattedText(FMT_HIDDEN, Pct(cap))
        Color(rows.coverage.value, MUTED)
    end
    ShowValue(rows.crush.value, crush)
    Color(rows.crush.value, crush > 0 and BAD or GOOD)
    ShowValue(rows.crit.value, crit)
    Color(rows.crit.value, crit > 0 and BAD or GOOD)

    local diff = attacker - level
    hud.caption:SetFormattedText(L.hudCaption, (diff >= 0 and "+" or "") .. diff)
    hud.crush:SetFormattedText("%s %s %%", L.crush, Pct(crush))
    Color(hud.crush, crush > 0 and BAD or GOOD)
    hud.crit:SetFormattedText("%s %s %%", L.critShort, Pct(crit))
    Color(hud.crit, crit > 0 and BAD or GOOD)
    if Profile() == "hud" then PaintBadges(s.effects) end
    if db.showMeasured ~= false then PaintMeasured(attacker - level) end

    local classic = db.classicCaps == true
    if db.showMelee ~= false then
        local meleeCap = Calc.MeleeMiss(s.weapon or level * 5, attacker, classic)
        PaintGauge(gauges.melee, s.meleeRating, s.meleeMod, meleeCap, L.hitMelee)
    end
    if db.showSpell ~= false then
        local spellCap = Calc.SpellMiss(level, attacker, classic)
        PaintGauge(gauges.spell, s.spellRating, s.spellMod, spellCap, L.hitSpell)
    end
end

local function Update()
    if not db then return end
    local ok, err = pcall(function() Paint(ns.Snapshot()) end)
    if not ok and not ns.reported then
        ns.reported = true
        if issecret(err) then err = "?" end
        print(L.chatError:format(tostring(err)))
    end
end
ns.Update = Update

local elapsed = 0
holder:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < THROTTLE then return end
    elapsed = 0
    Update()
end)

-- ---------------------------------------------------------------- réglages

local function Clamp(v, lo, hi, default)
    v = tonumber(v)
    if not v then return default end
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

function ns.ApplyPosition()
    local s = holder:GetScale()
    local p = db.pos or DEFAULT_POS
    holder:ClearAllPoints()
    holder:SetPoint("CENTER", UIParent, "CENTER", p[1] / s, p[2] / s)
end

function ns.ResetPosition()
    db.pos = nil
    ns.ApplyPosition()
end

function ns.Refresh()
    if not db then return end
    if (ns.LOCALES[db.language] and db.language or "auto") ~= ns.language then
        db.language = ns.SetLanguage(db.language)
        -- La page d'options de Blizzard est construite une fois : elle ne
        -- change de langue qu'au prochain chargement de l'interface.
        print(L.chatLanguage)
    end
    holder:SetScale(Clamp(db.scale, 50, 250, 100) / 100)
    holder:SetAlpha(Clamp(db.alpha, 10, 100, 100) / 100)
    holder:SetShown(not db.hidden)
    if not PROFILE_OK[db.profile] then db.profile = "table" end
    ApplyBackground()
    Layout()
    ns.ApplyPosition()
    if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
    Update()
end

-- Change une option ; la page d'options remplace cette fonction pour passer
-- par les réglages Blizzard (cases et curseurs à jour).
function ns.SetOption(key, value)
    db[key] = value
    ns.Refresh()
end

-- Ctrl + glisser déplace le panneau à tout moment, même en combat : la souris
-- du cadre ne s'active que pendant que Ctrl est enfoncé, pour ne jamais gêner
-- la caméra ni les clics le reste du temps.
local function CtrlDown() return IsControlKeyDown and IsControlKeyDown() and true or false end

-- Déplacement : fond bleu, consigne, bouton « Valider », clic droit.
local moveHint, moveButton
local function MoveHelpers()
    if moveHint then return end
    moveHint = CreateFrame("Frame", nil, UIParent)
    moveHint:SetFrameStrata("FULLSCREEN_DIALOG")
    moveHint:SetSize(320, 20)
    moveHint:SetPoint("BOTTOM", holder, "TOP", 0, 6)
    moveHint.label = moveHint:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    moveHint.label:SetPoint("CENTER")
    moveButton = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
    moveButton:SetFrameStrata("FULLSCREEN_DIALOG")
    moveButton:SetSize(110, 24)
    moveButton:SetPoint("TOP", holder, "BOTTOM", 0, -4)
    moveButton:SetScript("OnClick", function()
        ns.SetMoving(false)
        print(L.chatLocked)
    end)
    ns.moveHint, ns.moveButton = moveHint, moveButton
end

function ns.SetMoving(on)
    holder:EnableMouse(on or CtrlDown())
    holder:SetFrameStrata(on and "FULLSCREEN_DIALOG" or "MEDIUM")
    if on then MoveHelpers() end
    if moveHint then
        moveHint.label:SetText(L.moveHint)   -- à jour si la langue a changé
        moveButton:SetText(L.validate)
        moveHint:SetShown(on)
        moveButton:SetShown(on)
    end
    holder.moving = on
    ApplyBackground()
    if not on and ns.reopenOptions then
        ns.reopenOptions = nil
        if ns.OpenOptions then ns.OpenOptions() end
    end
end

function ns.IsMoving() return holder.moving == true end

local function SyncMouse()
    if holder.moving or holder.dragging then return end
    holder:EnableMouse(CtrlDown())
end
ns.SyncMouse = SyncMouse

holder:RegisterForDrag("LeftButton")
holder:SetScript("OnDragStart", function(self)
    if not (self.moving or CtrlDown()) then return end
    self.dragging = true
    self:StartMoving()
end)
holder:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" and holder.moving then
        ns.SetMoving(false)
        print(L.chatLocked)
    end
end)
holder:SetScript("OnDragStop", function(self)
    if not self.dragging then return end
    self.dragging = nil
    self:StopMovingOrSizing()
    local s = self:GetScale()
    local cx, cy = self:GetCenter()
    local ux, uy = UIParent:GetCenter()
    db.pos = { floor(cx * s - ux + 0.5), floor(cy * s - uy + 0.5) }
    ns.ApplyPosition()
    SyncMouse()
end)
-- RegisterForDrag et les scripts de souris activent la souris du cadre : on la
-- coupe hors déplacement pour ne pas bloquer la caméra ni les clics.
holder:EnableMouse(false)

-- ---------------------------------------------------------------- minimap

-- Bouton rond autour de la minimap, sans bibliothèque : clic gauche pour la
-- fenêtre des stats, clic droit pour les options, glisser pour le déplacer
-- autour de la minimap (angle gardé dans TitanGradeDB.minimapAngle).
local MINIMAP_ICON = "Interface\\AddOns\\TitanGrade\\Icon"
local minimapButton

local function PlaceMinimapButton()
    local b = minimapButton
    local angle = math.rad(tonumber(db.minimapAngle) or ns.DEFAULTS.minimapAngle)
    local radius = ((Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 10
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

-- Angle du curseur autour du centre de la minimap, en degrés.
local function CursorAngle()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (mx and px and scale and scale > 0) then return nil end
    local dx, dy = px / scale - mx, py / scale - my
    local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
    return math.deg(atan2(dy, dx)) % 360
end

local function BuildMinimapButton()
    if minimapButton or not Minimap then return end
    local b = CreateFrame("Button", "TitanGradeMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    if b.SetFrameLevel then b:SetFrameLevel(8) end
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    back:SetSize(20, 20)
    back:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MINIMAP_ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
    if icon.SetMask then pcall(icon.SetMask, icon, "Interface\\CharacterFrame\\TempPortraitAlphaMask") end
    b.icon = icon
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", b, "TOPLEFT")
    if b.SetHighlightTexture then b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight") end
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if not (ns.OpenOptions and ns.OpenOptions()) then print(L.chatHelp) end
        else
            ns.ToggleStats()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local angle = CursorAngle()
            if angle then
                db.minimapAngle = floor(angle + 0.5)
                PlaceMinimapButton()
            end
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("TitanGrade")
        GameTooltip:AddLine(L.minimapLeft, 1, 1, 1)
        GameTooltip:AddLine(L.minimapRight, 1, 1, 1)
        GameTooltip:AddLine(L.minimapDrag, 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    minimapButton = b
    ns.minimapButton = b
end

function ns.UpdateMinimapButton()
    if not db then return end
    if db.showMinimap == false then
        if minimapButton then minimapButton:Hide() end
        return
    end
    BuildMinimapButton()
    if not minimapButton then return end
    minimapButton:Show()
    PlaceMinimapButton()
end

-- ---------------------------------------------------------------- statistiques

-- Coups de mêlée reçus, comptés par écart de niveau avec la cible (le monstre
-- qui te frappe, s'il te cible) : UNIT_COMBAT donne l'issue en clair même en
-- combat (raté, esquive, parade, blocage, critique, écrasement). On en tire
-- l'évitement mesuré, comparé à celui que la fiche donne contre ce niveau.
-- Stocké par personnage dans TitanGradeDB.stats[écart].
local STAT_ACTIONS = { WOUND = true, MISS = true, DODGE = true, PARRY = true, BLOCK = true }
local SCHOOL_PHYSICAL = 1

local function RecordHit(action, flag, school)
    if not (db and Plain(action) and STAT_ACTIONS[action]) then return end
    if Plain(school) and type(school) == "number" and school ~= SCHOOL_PHYSICAL then return end
    if not (Read(UnitExists, "target") and Read(UnitCanAttack, "player", "target")) then return end
    local onMe = Read(UnitIsUnit, "targettarget", "player")
    if Plain(onMe) and onMe == false then return end   -- la cible frappe quelqu'un d'autre
    local level, tl = Read(UnitLevel, "player"), Read(UnitLevel, "target")
    if not (Plain(level) and Plain(tl) and type(level) == "number" and type(tl) == "number") then return end
    local diff = Calc.AttackerLevel(level, tl) - level
    if type(db.stats) ~= "table" then db.stats = {} end
    local b = db.stats[diff]
    if type(b) ~= "table" then
        b = { n = 0, miss = 0, dodge = 0, parry = 0, block = 0, crit = 0, crush = 0 }
        db.stats[diff] = b
    end
    b.n = b.n + 1
    if action == "MISS" then b.miss = b.miss + 1
    elseif action == "DODGE" then b.dodge = b.dodge + 1
    elseif action == "PARRY" then b.parry = b.parry + 1 end
    local f = Plain(flag) and flag or nil
    if action == "BLOCK" or f == "BLOCK" then b.block = b.block + 1 end
    if f == "CRITICAL" then b.crit = b.crit + 1 elseif f == "CRUSHING" then b.crush = b.crush + 1 end
    if ns.RefreshStats then ns.RefreshStats() end
end
ns.RecordHit = RecordHit

-- Fenêtre des stats (/tg stats, bouton des options) : une ligne par écart de
-- niveau, la cible actuelle surlignée, grisé sous FEW_HITS coups, et un bouton
-- de remise à zéro avec confirmation. L'attendu vient de la dernière fiche
-- lisible (hors combat).
local STATS_COLS = {
    { key = "gap", w = 86, left = true }, { key = "n", w = 46 }, { key = "miss", w = 52 },
    { key = "dodge", w = 62 }, { key = "parry", w = 62 }, { key = "avoid", w = 72 },
    { key = "expected", w = 66 }, { key = "block", w = 62 }, { key = "cover", w = 78 },
    { key = "coverExpected", w = 66 }, { key = "crit", w = 46 }, { key = "crush", w = 54 },
}
local STATS_ROWS, STATS_ROW_H = 20, 16
local statsFrame

local function StatsHeaders()
    return {
        gap = L.statsGap, n = L.statsHits, miss = L.statsMiss, dodge = L.dodge, parry = L.parry,
        avoid = L.avoidance, expected = L.statsExpected, block = L.block, cover = L.coverage,
        coverExpected = L.statsExpected, crit = L.statsCrit, crush = L.statsCrush,
    }
end

local function ResetStats()
    if db then db.stats = nil end
    print(L.statsReset)
    if ns.RefreshStats then ns.RefreshStats() end
end

local function BuildStats()
    local f = CreateFrame("Frame", "TitanGradeStatsFrame", UIParent)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    local back = f:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.05, 0.05, 0.06, 0.94)
    for j, corners in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                               { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local e = f:CreateTexture(nil, "BORDER")
        e:SetTexture(WHITE)
        e:SetVertexColor(0.35, 0.31, 0.24, 1)
        e:SetPoint(corners[1])
        e:SetPoint(corners[2])
        if j <= 2 then e:SetHeight(1) else e:SetWidth(1) end
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    Color(f.title, TITLE)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    f.close = close

    local x, top = 12, 34
    f.headers, f.colX = {}, {}
    for i, col in ipairs(STATS_COLS) do
        f.colX[i] = x
        local h = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Color(h, MUTED)
        if col.left then
            h:SetPoint("TOPLEFT", f, "TOPLEFT", x, -top)
        else
            h:SetPoint("TOPRIGHT", f, "TOPLEFT", x + col.w, -top)
        end
        f.headers[col.key] = h
        x = x + col.w
    end
    f.width = x + 12
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetTexture(WHITE)
    Color(line, SEPARATOR)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -(top + 14))
    line:SetPoint("TOPRIGHT", f, "TOPLEFT", f.width - 12, -(top + 14))
    f.lines = {}
    for r = 1, STATS_ROWS do
        local y = top + 18 + (r - 1) * STATS_ROW_H
        local l = { cells = {} }
        l.highlight = f:CreateTexture(nil, "ARTWORK")
        l.highlight:SetColorTexture(0.25, 0.22, 0.12, 0.6)
        l.highlight:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -(y - 2))
        l.highlight:SetPoint("TOPRIGHT", f, "TOPLEFT", f.width - 8, -(y - 2))
        l.highlight:SetHeight(STATS_ROW_H)
        for i, col in ipairs(STATS_COLS) do
            local c = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if col.left then
                c:SetPoint("TOPLEFT", f, "TOPLEFT", f.colX[i], -y)
            else
                c:SetPoint("TOPRIGHT", f, "TOPLEFT", f.colX[i] + col.w, -y)
            end
            l.cells[col.key] = c
        end
        f.lines[r] = l
    end
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -(top + 20))
    Color(f.empty, MUTED)
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.note:SetJustifyH("LEFT")
    f.note:SetWidth(f.width - 170)
    Color(f.note, MUTED)
    f.reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.reset:SetSize(140, 22)
    f.reset:SetScript("OnClick", function()
        if StaticPopup_Show and StaticPopupDialogs then
            StaticPopupDialogs.TITANGRADE_RESET_STATS = {
                text = L.statsConfirm, button1 = YES or "OK", button2 = NO or CANCEL or "Cancel",
                OnAccept = ResetStats, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
            }
            StaticPopup_Show("TITANGRADE_RESET_STATS")
        else
            ResetStats()
        end
    end)
    f.top = top
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "TitanGradeStatsFrame") end   -- Échap la ferme
    f:SetScript("OnShow", function() ns.RefreshStats() end)
    statsFrame = f
    ns.statsFrame = f
end

function ns.RefreshStats()
    local f = statsFrame
    if not (f and f:IsShown() and db) then return end
    f.title:SetText(L.statsTitle)
    local headers = StatsHeaders()
    for key, h in pairs(f.headers) do h:SetText(headers[key]) end
    f.reset:SetText(L.statsResetButton)
    f.note:SetText(L.statsNote)
    local keys = {}
    for diff, b in pairs(type(db.stats) == "table" and db.stats or {}) do
        if type(diff) == "number" and type(b) == "table" and (tonumber(b.n) or 0) > 0 then keys[#keys + 1] = diff end
    end
    table.sort(keys)
    while #keys > STATS_ROWS do table.remove(keys, 1) end   -- garde les écarts les plus hauts
    local level = Read(UnitLevel, "player") or 1
    local current = Opponent(level) - level
    for r, l in ipairs(f.lines) do
        local diff = keys[r]
        local b = diff and db.stats[diff]
        l.highlight:SetShown(diff ~= nil and diff == current)
        for _, c in pairs(l.cells) do c:SetShown(diff ~= nil) end
        if b then
            local function rate(k) return (tonumber(b[k]) or 0) * 100 / b.n end
            local few = b.n < FEW_HITS
            local plain = few and DIM or NEUTRAL
            local avoid = rate("miss") + rate("dodge") + rate("parry")
            local cover = avoid + rate("block")
            local expected, coverExpected
            if before then
                local t = Calc.Table(level, cache.defense or level * 5, level + diff,
                    before.dodge, before.parry, before.block)
                expected, coverExpected = t.avoidance, t.coverage
            end
            local label = diff > 0 and "+" .. diff or tostring(diff)
            if diff == current then label = label .. "  " .. L.statsCurrent end
            local cells = l.cells
            cells.gap:SetText(label)
            cells.n:SetText(tostring(b.n))
            cells.miss:SetText(Pct(rate("miss")))
            cells.dodge:SetText(Pct(rate("dodge")))
            cells.parry:SetText(Pct(rate("parry")))
            cells.avoid:SetText(Pct(avoid) .. " %")
            cells.expected:SetText(expected and Pct(expected) .. " %" or "?")
            cells.block:SetText(Pct(rate("block")))
            cells.cover:SetText(Pct(cover) .. " %")
            cells.coverExpected:SetText(coverExpected and Pct(coverExpected) .. " %" or "?")
            cells.crit:SetText(Pct(rate("crit")))
            cells.crush:SetText(Pct(rate("crush")))
            for key, c in pairs(cells) do Color(c, plain) end
            Color(cells.gap, diff == current and TITLE or plain)
            Color(cells.expected, MUTED)
            Color(cells.coverExpected, MUTED)
            if not few and expected then Color(cells.avoid, avoid >= expected and GOOD or CLOSE) end
            if not few and coverExpected then Color(cells.cover, cover >= coverExpected and GOOD or CLOSE) end
        end
    end
    f.empty:SetShown(#keys == 0)
    f.empty:SetText(L.statsEmpty)
    local y = f.top + 18 + math.max(#keys, 1) * STATS_ROW_H + 10
    f.note:ClearAllPoints()
    f.note:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -y)
    f.reset:ClearAllPoints()
    f.reset:SetPoint("TOPRIGHT", f, "TOPLEFT", f.width - 12, -y)
    f:SetSize(f.width, y + 40)
end

-- Ouvre ou ferme la fenêtre (show = true : toujours l'ouvrir).
function ns.ToggleStats(show)
    if not statsFrame then BuildStats() end
    if show or not statsFrame:IsShown() then
        statsFrame:Show()
        ns.RefreshStats()
    else
        statsFrame:Hide()
    end
end

holder:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, _, arg5)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        TitanGradeDB = TitanGradeDB or {}
        db = TitanGradeDB
        ns.db = db
        for k, v in pairs(ns.DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        if type(db.pos) == "table" and type(db.pos[1]) ~= "number" then db.pos = nil end
        -- Langue forcée appliquée avant de construire la page d'options.
        db.language = ns.SetLanguage(db.language)
        holder:UnregisterEvent("ADDON_LOADED")
        holder:RegisterEvent("PLAYER_REGEN_DISABLED")
        holder:RegisterEvent("PLAYER_REGEN_ENABLED")
        holder:RegisterEvent("PLAYER_TARGET_CHANGED")
        holder:RegisterEvent("PLAYER_ENTERING_WORLD")
        holder:RegisterEvent("MODIFIER_STATE_CHANGED")
        if holder.RegisterUnitEvent then
            holder:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
            holder:RegisterUnitEvent("UNIT_COMBAT", "player")
        else
            holder:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
            holder:RegisterEvent("UNIT_COMBAT")
        end
        inCombat = (Read(UnitAffectingCombat, "player")) == true
        ns.Refresh()
        if ns.BuildOptions then
            xpcall(ns.BuildOptions, geterrorhandler and geterrorhandler() or print)
        end
        return
    end
    if event == "MODIFIER_STATE_CHANGED" then
        SyncMouse()
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg1 == "player" then OnCast(arg3) end   -- unité, GUID du sort, numéro
        return
    end
    if event == "UNIT_COMBAT" then
        if arg1 == "player" then   -- unité, action, drapeau, montant, école
            OnHit(arg2, arg3)
            RecordHit(arg2, arg3, arg5)
        end
        return
    end
    if event == "PLAYER_TARGET_CHANGED" and ns.RefreshStats then ns.RefreshStats() end
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        if ns.debugOn() then ns.DebugLog("début du combat") end
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
        if ns.debugOn() then ns.DebugLog("fin du combat") end
    elseif event == "PLAYER_ENTERING_WORLD" then
        inCombat = (Read(UnitAffectingCombat, "player")) == true
    end
    Update()
end)
holder:RegisterEvent("ADDON_LOADED")

-- ---------------------------------------------------------------- diagnostic

-- /tg debug : ce que l'addon peut lire des auras (les /run du chat sont plus
-- bridés que le code d'un addon). Affiche un état et active le suivi des buffs
-- ajoutés et retirés (UNIT_AURA), les sorts suivis et l'entrée et la sortie de
-- combat ; /tg debug off le coupe, /tg debug clear vide le journal. Tout est
-- aussi noté dans TitanGradeDB.debugLog, écrit sur le disque à chaque /reload.
-- Textes non traduits : outil de mise au point.
local DEBUG_LOG_MAX = 2000
local debugOn = false

local function DebugLog(text)
    print("|cff88ccffTitanGrade debug|r " .. text)
    if not db then return end
    local log = db.debugLog
    if type(log) ~= "table" then log = {} db.debugLog = log end
    local clock = (date or os.date)("%H:%M:%S")
    log[#log + 1] = ("%s %.1f %s"):format(clock, Now(), text)
    while #log > DEBUG_LOG_MAX do table.remove(log, 1) end
end
ns.DebugLog = DebugLog
ns.debugOn = function() return debugOn end

local function Describe(ok, ...)
    if not ok then return "erreur : " .. tostring((...)) end
    local n = select("#", ...)
    if n == 0 then return "aucune valeur" end
    local v = ...
    if issecret(v) then return "valeur secrète" end
    if type(v) ~= "table" then return tostring(v) end
    if issecrettable and issecrettable(v) then return "table secrète" end
    local id = v.auraInstanceID
    return ("table (instance %s, sort %s)"):format(
        id == nil and "nil" or issecret(id) and "secret" or tostring(id),
        v.spellId == nil and "nil" or issecret(v.spellId) and "secret" or tostring(v.spellId))
end

local function Probe(label, fn, ...)
    DebugLog(label .. " : " .. Describe(pcall(fn, ...)))
end


local debugFrame
ns.DEBUG_CHAT_EVENTS = {
    "CHAT_MSG_SPELL_SELF_BUFF", "CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS", "CHAT_MSG_SPELL_AURA_GONE_SELF",
    "CHAT_MSG_COMBAT_SELF_MISSES", "CHAT_MSG_COMBAT_CREATURE_VS_SELF_MISSES", "CHAT_MSG_COMBAT_MISC_INFO",
}
local function Debug(arg)
    local U = C_UnitAuras or {}
    if arg == "clear" then
        db.debugLog = nil
        print("|cff88ccffTitanGrade debug|r journal vidé")
        return
    end
    if arg == "off" then
        if debugFrame then
            debugFrame:UnregisterEvent("UNIT_AURA")
            debugFrame:UnregisterEvent("UNIT_COMBAT")
            debugFrame:UnregisterEvent("COMBAT_TEXT_UPDATE")
            for _, event in ipairs(ns.DEBUG_CHAT_EVENTS) do pcall(debugFrame.UnregisterEvent, debugFrame, event) end
        end
        debugOn = false
        DebugLog("suivi coupé")
        return
    end
    local id = ns.lastCastId or 20928
    local name = SpellName(id) or "?"
    Probe("combat", function() return inCombat end)
    Probe("ShouldAurasBeSecret", function() return C_Secrets.ShouldAurasBeSecret() end)
    Probe("GetPlayerAuraBySpellID(" .. id .. ")", U.GetPlayerAuraBySpellID, id)
    Probe("GetAuraDataBySpellName(" .. name .. ")", U.GetAuraDataBySpellName, "player", name, "HELPFUL")
    Probe("GetAuraDataByIndex(1)", U.GetAuraDataByIndex, "player", 1, "HELPFUL")
    Probe("nombre de buffs", function()
        local n = 0
        for i = 1, 40 do
            if not U.GetAuraDataByIndex("player", i, "HELPFUL") then break end
            n = n + 1
        end
        return n
    end)
    Probe("GetAuraSlots", function() return select("#", U.GetAuraSlots("player", "HELPFUL")) - 1 end)
    if not debugFrame then
        debugFrame = CreateFrame("Frame")
        debugFrame:SetScript("OnEvent", function(_, event, ...)
            local handler = debugFrame[event]
            if handler then handler(...) end
        end)
        local function V(x)
            if x == nil then return "nil" elseif issecret(x) then return "secret" end
            return tostring(x)
        end
        local function Hidden(t) return issecret(t) or (issecrettable and issecrettable(t)) end
        -- Buffs ajoutés, modifiés (une charge consommée ?) et retirés.
        debugFrame.UNIT_AURA = function(unit, info)
            if unit ~= "player" or type(info) ~= "table" then return end
            local ok, added, updated, removed = pcall(function()
                return info.addedAuras, info.updatedAuraInstanceIDs, info.removedAuraInstanceIDs
            end)
            if not ok then return end
            -- Dernière ligne de l'onglet « Journal de combat » du chat, écrit par
            -- l'interface du jeu (« Vous gagnez Redoute. ») : lisible ?
            if added ~= nil then
                local cf = COMBATLOG or ChatFrame2
                if cf and cf.GetNumMessages then
                    DebugLog("onglet journal : " .. Describe(pcall(function()
                        return (cf:GetMessageInfo(cf:GetNumMessages()))
                    end)))
                end
            end
            if added ~= nil and Hidden(added) then DebugLog("buff ajouté : liste secrète")
            elseif added ~= nil then Probe("buff ajouté", function() return added[1] end) end
            if updated ~= nil then DebugLog("buff modifié : " .. (Hidden(updated) and "liste secrète" or V(updated[1]))) end
            if removed ~= nil and Hidden(removed) then DebugLog("buff retiré : liste secrète")
            elseif removed ~= nil then
                Probe("buff retiré", function()
                    local r = removed[1]
                    if r == nil or issecret(r) then return r end
                    return r, U.GetAuraDataByAuraInstanceID and U.GetAuraDataByAuraInstanceID("player", r)
                end)
            end
        end
        -- Texte de combat flottant : SPELL_AURA_START / END donnent le nom du
        -- buff gagné ou perdu (« +Redoute »), si le jeu les envoie encore.
        debugFrame.COMBAT_TEXT_UPDATE = function(kind)
            if type(kind) == "string" and not issecret(kind)
                and not (kind:find("AURA", 1, true) or kind:find("BLOCK", 1, true)) then return end
            local info = { pcall(GetCurrentCombatTextEventInfo) }
            DebugLog(("texte de combat : %s | %s, %s"):format(V(kind),
                info[1] and V(info[2]) or "erreur", info[1] and V(info[3]) or tostring(info[2])))
        end
        -- Anciens messages de combat du chat (« Vous gagnez Redoute. »).
        local function Chat(event)
            debugFrame[event] = function(text) DebugLog(event .. " : " .. V(text)) end
        end
        for _, event in ipairs(ns.DEBUG_CHAT_EVENTS) do Chat(event) end
        -- Coups reçus : action (WOUND, BLOCK, DODGE…), drapeau (BLOCK pour un
        -- blocage partiel, CRUSHING…), montant.
        debugFrame.UNIT_COMBAT = function(unit, action, flag, amount)
            if unit ~= "player" then return end
            DebugLog(("coup reçu : action %s, drapeau %s, montant %s"):format(V(action), V(flag), V(amount)))
        end
    end
    debugFrame:RegisterUnitEvent("UNIT_AURA", "player")
    debugFrame:RegisterUnitEvent("UNIT_COMBAT", "player")
    local refused = {}
    for _, event in ipairs({ "COMBAT_TEXT_UPDATE", unpack(ns.DEBUG_CHAT_EVENTS) }) do
        if not pcall(debugFrame.RegisterEvent, debugFrame, event) then refused[#refused + 1] = event end
    end
    DebugLog("événements refusés : " .. (#refused > 0 and table.concat(refused, ", ") or "aucun"))
    local GetCVar = C_CVar and C_CVar.GetCVar or GetCVar
    Probe("texte de combat activé", GetCVar, "enableFloatingCombatText")
    Probe("texte de combat : auras", GetCVar, "floatingCombatTextAuras_v2")
    debugOn = true
    DebugLog("suivi activé (/tg debug off pour couper)")
end

SLASH_TITANGRADE1 = "/titangrade"
SLASH_TITANGRADE2 = "/tg"
SlashCmdList.TITANGRADE = function(msg)
    if not db then return end
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "move" then
        ns.SetMoving(not ns.IsMoving())
        print(ns.IsMoving() and L.chatMoving or L.chatLocked)
    elseif cmd == "reset" then
        ns.ResetPosition()
        print(L.chatReset)
    elseif cmd == "profile" or cmd == "profil" then
        local wanted = (msg or ""):lower():match("^%s*%S+%s+(%S+)")
        if not PROFILE_OK[wanted] then
            -- Sans nom valide : profil suivant.
            local list, current = ns.PROFILES, Profile()
            for i, p in ipairs(list) do
                if p == current then wanted = list[i % #list + 1] break end
            end
        end
        ns.SetOption("profile", wanted)
        print(L.chatProfile:format(L[ns.PROFILE_LABELS[wanted]]))
    elseif cmd == "stats" then
        if (msg or ""):lower():match("^%s*%S+%s+reset") then
            ResetStats()
        else
            ns.ToggleStats()
        end
    elseif cmd == "debug" then
        Debug((msg or ""):lower():match("^%s*%S+%s+(%S+)"))
    elseif cmd == "show" or cmd == "hide" then
        db.hidden = cmd == "hide" or nil
        holder:SetShown(not db.hidden)
    elseif cmd == "" and ns.OpenOptions and ns.OpenOptions() then
        return
    else
        print(L.chatHelp)
    end
end
