#!/bin/sh
# Vérifie TitanGrade sans client de jeu : syntaxe Lua 5.1, formules, langues et
# simulation de l'API Forever (valeurs secrètes en combat).
set -e
cd "$(dirname "$0")/.."
LUAC=$(command -v luac5.1 || command -v luac)
LUA=$(command -v lua5.1 || command -v lua)
FILES="Locales.lua Calc.lua TitanGrade.lua Options.lua"
"$LUAC" -p $FILES tests/*.lua
echo "syntaxe OK"
"$LUA" tests/calc_test.lua Calc.lua
"$LUA" tests/check_locales.lua Locales.lua
for mode in settings nosettings; do
    "$LUA" tests/mock.lua "$mode" $FILES
done
