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
-- qui accepte aussi les valeurs secrètes ; seuls les totaux affichent « – ».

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
}

-- Profils d'affichage : table d'attaque, panneau compact, HUD minimal.
ns.PROFILES = { "table", "panel", "hud" }
local PROFILE_OK = { table = true, panel = true, hud = true }
ns.PROFILE_LABELS = { table = "profileTable", panel = "profilePanel", hud = "profileHud" }

local PAD, BAR_H, ROW_H, GAUGE_H, GAP = 8, 16, 14, 8, 6
local HUD_BAR_H, HUD_BIG, HUD_TEXT = 6, 26, 12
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
local TITLE = { 0.95, 0.89, 0.56 }
local CLOSE_MARGIN = 10    -- en points de %, sous le plafond : orange

-- Formats sans mots, communs à toutes les langues.
local FMT_PAIR = "%s / %s %%"
local FMT_HIDDEN = "– / %s %%"      -- somme secrète en combat
local FMT_SECRET = "%.1f / %s %%"   -- bonus en % secret, plafond lisible
local FMT_TOTAL = "%s %%"
local FMT_TOTAL_HIDDEN = "– %"     -- somme secrète en combat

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
local cache = { defense = nil, weapon = nil, meleeRating = 0, spellRating = 0 }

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
-- peuvent être secrets ; le score est appris hors combat (0 sur Forever).
local function Hit(cr, modifierFn, key)
    local rating = Read(GetCombatRatingBonus, cr) or 0
    local modifier = Read(modifierFn) or 0
    if Plain(rating) then cache[key] = rating else rating = nil end
    return rating, modifier
end

-- Effets actifs qui changent l'avoidance, pour les pastilles du HUD : quelques
-- sorts de classe connus et le sort « Utiliser » des deux bijoux portés. Les
-- valeurs affichées les comptent déjà ; les pastilles disent seulement
-- pourquoi elles bougent. Si les auras deviennent secrètes, pas de pastille.
local EFFECT_SPELLS = {
    [20925] = "block", [20927] = "block", [20928] = "block", -- Bouclier sacré
    [2565] = "block",                                        -- Maîtrise du blocage
    [5277] = "dodge",                                        -- Évasion
}

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local name = Read(C_Spell.GetSpellName, id)
        if Plain(name) then return name end
    end
    local name = Read(GetSpellInfo, id)
    if Plain(name) then return name end
end

local function ActiveEffects()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return {} end
    local wanted, byName = {}, {}
    for id, kind in pairs(EFFECT_SPELLS) do
        wanted[id] = kind
        local name = SpellName(id)
        if name then byName[name] = kind end
    end
    if C_Item and C_Item.GetItemSpell then
        for _, slot in ipairs({ 13, 14 }) do
            local item = Read(GetInventoryItemID, "player", slot)
            if Plain(item) then
                local name, id = Read(C_Item.GetItemSpell, item)
                if Plain(id) then wanted[id] = "trinket" end
                if Plain(name) then byName[name] = "trinket" end
            end
        end
    end
    local found, seen = {}, {}
    for i = 1, 40 do
        local aura = Read(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if type(aura) ~= "table" or (issecrettable and issecrettable(aura)) then break end
        local id, name = aura.spellId, aura.name
        if not (Plain(id) and Plain(name)) then break end
        local kind = wanted[id] or byName[name]
        if kind and not seen[name] then
            seen[name] = true
            found[#found + 1] = { name = name, kind = kind }
            if #found >= MAX_BADGES then break end
        end
    end
    return found
end
ns.ActiveEffects = ActiveEffects

function ns.Snapshot()
    local s = {}
    s.level = Read(UnitLevel, "player") or 1
    s.defense = Defense()
    s.weapon = WeaponSkill()
    s.attacker, s.isTarget = Opponent(s.level)
    s.dodge = Read(GetDodgeChance) or 0
    s.parry = Read(GetParryChance) or 0
    s.block = Read(GetBlockChance) or 0
    s.meleeRating, s.meleeMod = Hit(CR_MELEE, GetHitModifier, "meleeRating")
    s.spellRating, s.spellMod = Hit(CR_SPELL, GetSpellHitModifier, "spellRating")
    if db and db.profile == "hud" then s.effects = ActiveEffects() end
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
    badges = {},
}
Color(hud.caption, MUTED)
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
    y = y + HUD_BAR_H + GAP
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

    -- Tout ce qui n'appartient qu'à un profil est d'abord masqué.
    ShowAll({ hud.big, hud.caption, hud.crush, hud.crit, hud.melee, hud.spell }, isHud)
    if not isHud then for _, b in ipairs(hud.badges) do b:Hide() end end
    ShowAll(separators, false)
    title:SetShown(not isHud)
    for _, r in pairs(rows) do
        r.label:SetShown(false)
        r.value:SetShown(false)
        if r.swatch then r.swatch:SetShown(false) end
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
        y = y + BAR_H + GAP
    else
        y = y + 2
    end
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
            Place(r.value, "TOPRIGHT", PAD + width, y)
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
    g.rating:SetValue(rating or 0)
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
        -- Somme impossible en combat : on montre le bonus en % seul quand le
        -- score était nul hors combat (cas normal sur Forever).
        color = NEUTRAL
        if rating == nil and (g.key == "melee" and cache.meleeRating or cache.spellRating) == 0 then
            GaugeText(g, label, color, FMT_SECRET, modifier, Pct(cap))
        else
            GaugeText(g, label, color, FMT_HIDDEN, Pct(cap))
        end
        g.missing:SetText("")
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

    local cap = Calc.CoverageCap(level, attacker)
    local readable = Plain(s.dodge) and Plain(s.parry) and Plain(s.block)
    if readable then
        local t = Calc.Table(level, defense, attacker, s.dodge, s.parry, s.block)
        rows.avoidance.value:SetFormattedText(FMT_TOTAL, Pct(t.sheetAvoidance))
        Color(rows.avoidance.value, NEUTRAL)
        rows.coverage.value:SetFormattedText(FMT_PAIR, Pct(t.sheetCoverage), Pct(cap))
        Color(rows.coverage.value, CapColor(t.sheetCoverage, cap))
        crit, crush = t.crit, t.crush
        hud.big:SetFormattedText(FMT_TOTAL, Pct(t.sheetCoverage))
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

holder:SetScript("OnEvent", function(_, event, arg1)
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
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        inCombat = (Read(UnitAffectingCombat, "player")) == true
    end
    Update()
end)
holder:RegisterEvent("ADDON_LOADED")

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
    elseif cmd == "show" or cmd == "hide" then
        db.hidden = cmd == "hide" or nil
        holder:SetShown(not db.hidden)
    elseif cmd == "" and ns.OpenOptions and ns.OpenOptions() then
        return
    else
        print(L.chatHelp)
    end
end
