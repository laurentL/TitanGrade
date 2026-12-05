-- Formules de TitanGrade : table d'attaque d'un monstre contre le joueur, et
-- chance de toucher du joueur. Fonctions pures, sans API du jeu, testées par
-- tests/calc_test.lua.
--
-- Règles de Classic 1.12, que Forever reprend :
--   * compétence d'attaque d'un monstre = défense d'un monstre = 5 × niveau ;
--   * chaque point d'écart entre la défense du joueur et la compétence de
--     l'attaquant vaut 0,04 % de raté, d'esquive, de parade, de blocage et de
--     critique reçu ;
--   * table d'attaque à un seul jet, dans l'ordre : raté, esquive, parade,
--     blocage, critique, écrasement, coup normal. Si raté + esquive + parade
--     + blocage atteignent 100 %, plus de critique ni d'écrasement ;
--   * écrasement : seulement si l'écart dépasse 15 points (boss +3), et la
--     défense au-delà de 5 × niveau du joueur ne compte pas.
local _, ns = ...

local Calc = {}
ns.Calc = Calc

local PER_POINT = 0.04
local BOSS_LEVELS = 3

local function max0(v) if v < 0 then return 0 end return v end

-- Niveau retenu pour l'attaquant : celui de la cible, un boss (« ?? ») ou
-- une cible absente comptant comme niveau du joueur + 3.
function Calc.AttackerLevel(playerLevel, targetLevel)
    if not targetLevel or targetLevel <= 0 then return playerLevel + BOSS_LEVELS end
    return targetLevel
end

-- Écart des valeurs de la fiche du personnage (calculées contre un attaquant
-- de son niveau) par rapport à la cible : 0,6 point contre un boss +3.
function Calc.Offset(playerLevel, attackerLevel)
    return (attackerLevel - playerLevel) * 5 * PER_POINT
end

-- Raté tel que la fiche le compterait (contre un attaquant du même niveau).
function Calc.SheetMiss(playerLevel, defense)
    return max0(5 + (defense - playerLevel * 5) * PER_POINT)
end

-- Couverture à atteindre avec les valeurs de la fiche pour pousser critique et
-- écrasement hors de la table : 102,4 % contre un boss +3.
function Calc.CoverageCap(playerLevel, attackerLevel)
    return 100 + 4 * Calc.Offset(playerLevel, attackerLevel)
end

-- Critique reçu avant toute couverture.
function Calc.Crit(defense, attackerLevel)
    return max0(5 + (attackerLevel * 5 - defense) * PER_POINT)
end

-- Écrasement avant toute couverture.
function Calc.Crush(playerLevel, defense, attackerLevel)
    local capped = defense
    if capped > playerLevel * 5 then capped = playerLevel * 5 end
    local gap = attackerLevel * 5 - capped
    if gap < 15 then return 0 end
    return gap * 2 - 15
end

-- Défense qui rend insensible aux critiques sans aide de la couverture.
function Calc.CritImmuneDefense(attackerLevel)
    return attackerLevel * 5 + 125
end

-- Table complète à partir de valeurs lisibles (hors combat).
-- sheet = { dodge, parry, block } tels que GetDodgeChance… les renvoient.
function Calc.Table(playerLevel, defense, attackerLevel, dodge, parry, block)
    local offset = Calc.Offset(playerLevel, attackerLevel)
    local t = {}
    t.miss = max0(Calc.SheetMiss(playerLevel, defense) - offset)
    t.dodge = max0(dodge - offset)
    t.parry = max0(parry - offset)
    t.block = max0(block - offset)
    t.coverage = t.miss + t.dodge + t.parry + t.block
    local room = max0(100 - t.coverage)
    local crit = Calc.Crit(defense, attackerLevel)
    t.crit = crit < room and crit or room
    room = room - t.crit
    local crush = Calc.Crush(playerLevel, defense, attackerLevel)
    t.crush = crush < room and crush or room
    t.hit = room - t.crush
    t.avoidance = t.miss + t.dodge + t.parry
    t.sheetAvoidance = Calc.SheetMiss(playerLevel, defense) + dodge + parry
    t.sheetCoverage = t.sheetAvoidance + block
    t.cap = Calc.CoverageCap(playerLevel, attackerLevel)
    return t
end

-- Raté de base en mêlée (une arme, coups blancs ou spéciaux) contre une cible.
-- classic = true ajoute la pénalité de 1 % de Classic quand l'écart dépasse
-- 10 points ; le guide Forever de method.gg donne 8 % contre un boss avec une
-- compétence au maximum, soit la formule sans cette pénalité.
function Calc.MeleeMiss(weaponSkill, attackerLevel, classic)
    local gap = attackerLevel * 5 - weaponSkill
    local miss
    if gap < 0 then
        miss = 5 + gap * PER_POINT
    elseif gap <= 10 then
        miss = 5 + gap * 0.1
    else
        miss = 5 + gap * 0.2
        if classic then miss = miss + 1 end
    end
    return max0(miss)
end

-- Raté de base des sorts selon l'écart de niveau : 4 % au même niveau,
-- 17 % contre +3, puis +11 % par niveau. classic = true retire le 1 % que
-- Classic ne laisse jamais toucher (on ne descend pas sous 1 % de raté).
local SPELL_MISS = { [-2] = 2, [-1] = 3, [0] = 4, [1] = 5, [2] = 6, [3] = 17 }
function Calc.SpellMiss(playerLevel, attackerLevel, classic)
    local diff = attackerLevel - playerLevel
    local miss
    if diff < -2 then miss = 1
    elseif diff > 3 then miss = 17 + (diff - 3) * 11
    else miss = SPELL_MISS[diff] end
    if classic then miss = miss - 1 end
    return max0(miss)
end

-- Compétence d'arme à lire selon la sous-classe de l'arme en main droite.
Calc.WEAPON_SKILL_LINE = {
    [0] = 44,    -- hache
    [1] = 172,   -- hache à deux mains
    [4] = 54,    -- masse
    [5] = 160,   -- masse à deux mains
    [6] = 229,   -- arme d'hast
    [7] = 43,    -- épée
    [8] = 55,    -- épée à deux mains
    [10] = 136,  -- bâton
    [13] = 473,  -- arme de pugilat
    [15] = 173,  -- dague
}
Calc.UNARMED_SKILL_LINE = 162
Calc.DEFENSE_SKILL_LINE = 95

return Calc
