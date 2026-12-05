-- Vérifie les formules de Calc.lua sur des cas connus.
-- usage : lua5.1 tests/calc_test.lua Calc.lua
local ns = {}
assert(loadfile(arg[1]))("TitanGrade", ns)
local C = ns.Calc
local failures = 0
local function near(got, want, msg)
    if math.abs(got - want) > 1e-9 then
        failures = failures + 1
        print(("ECHEC : %s : attendu %.4f, obtenu %.4f"):format(msg, want, got))
    end
end

-- Niveau de l'adversaire.
near(C.AttackerLevel(52, nil), 55, "pas de cible : boss +3")
near(C.AttackerLevel(52, -1), 55, "cible ?? : boss +3")
near(C.AttackerLevel(52, 50), 50, "cible niveau 50")

-- Niveau 60 contre boss 63, défense 300 : chiffres connus de Classic.
near(C.Offset(60, 63), 0.6, "écart de 0,6 point contre +3")
near(C.CoverageCap(60, 63), 102.4, "plafond 102,4 %")
near(C.SheetMiss(60, 300), 5, "raté de la fiche à 300")
near(C.Crit(300, 63), 5.6, "critique 5,6 % à 300")
near(C.Crush(60, 300, 63), 15, "écrasement 15 %")
near(C.Crush(60, 400, 63), 15, "la défense au-delà de 300 ne réduit pas l'écrasement")
near(C.Crush(60, 300, 62), 0, "pas d'écrasement contre +2")
near(C.CritImmuneDefense(63), 440, "insensible aux critiques à 440")
near(C.Crit(440, 63), 0, "critique nul à 440")

-- Oover Kill hors combat : niveau 52, défense 259 + 36, contre boss 55.
near(C.SheetMiss(52, 295), 6.4, "raté 6,4 %")
near(C.Crit(295, 55), 4.2, "critique 4,2 %")
near(C.Crush(52, 295, 55), 15, "écrasement 15 %")

-- Table complète : poussée hors de la table.
local t = C.Table(60, 300, 63, 5, 5, 40)
near(t.coverage, 4.4 + 4.4 + 4.4 + 39.4, "couverture contre la cible")
near(t.sheetCoverage, 55, "couverture de la fiche")
near(t.sheetAvoidance, 15, "évitement de la fiche (raté + esquive + parade)")
near(t.avoidance, 13.2, "évitement contre la cible")
near(t.crit, 5.6, "critique entier")
near(t.crush, 15, "écrasement entier")
near(t.hit, 100 - t.coverage - 20.6, "coups normaux")
t = C.Table(60, 300, 63, 15, 15, 70)
near(t.sheetCoverage, 105, "couverture de la fiche 105 %")
near(t.crit + t.crush + t.hit, 0, "plus de critique, d'écrasement ni de coup normal")
t = C.Table(60, 300, 63, 15, 15, 60)
near(t.coverage, 92.6, "couverture 92,6 %")
near(t.crit, 5.6, "critique gardé")
near(t.crush, 100 - 92.6 - 5.6, "écrasement réduit à la place restante")
near(t.hit, 0, "plus de coup normal")

-- Toucher en mêlée.
near(C.MeleeMiss(300, 63, false), 8, "boss, compétence 300, guide Forever : 8 %")
near(C.MeleeMiss(300, 63, true), 9, "boss, compétence 300, Classic : 9 %")
near(C.MeleeMiss(305, 63, true), 6, "boss, compétence 305 : 6 %")
near(C.MeleeMiss(300, 60, true), 5, "même niveau : 5 %")
near(C.MeleeMiss(259, 55, false), 8.2, "Oover : épée 259 contre boss 55 : 8,2 %")
near(C.MeleeMiss(259, 53, false), 5.6, "Oover : contre niveau 53 : 5,6 %")
near(C.MeleeMiss(300, 58, false), 4.6, "cible plus faible : 4,6 %")

-- Toucher des sorts.
near(C.SpellMiss(60, 63, false), 17, "sorts contre boss : 17 %")
near(C.SpellMiss(60, 63, true), 16, "sorts contre boss, Classic : 16 %")
near(C.SpellMiss(60, 60, false), 4, "sorts même niveau : 4 %")
near(C.SpellMiss(60, 64, false), 28, "sorts +4 : 28 %")
near(C.SpellMiss(60, 50, false), 1, "sorts cible très faible : 1 %")

print(failures == 0 and "formules OK" or ("echecs : " .. failures))
os.exit(failures == 0 and 0 or 1)
