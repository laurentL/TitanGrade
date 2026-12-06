# Changelog

## Unreleased
- Measured statistics: every melee hit you take is counted by level gap with your target (miss, dodge, parry, block, crit, crushing). A thin bar under the attack table shows the measured table, with the measured values in grey on the right; the compact panel shows it next to Avoidance, the HUD as a second thin bar and a grey total. Option "Measured statistics" to hide it.
- Minimap button: left-click for the statistics window, right-click for the options, drag it around the minimap. Option "Minimap button" to hide it.
- Statistics window (`/tg stats` or the options button): one line per level gap, measured avoidance and coverage next to the expected ones, current target highlighted, Reset button.
- Total avoidance and coverage are now estimated in combat (shown with `~`): the character sheet from just before the fight, plus or minus Holy Shield, Shield Block and Evasion when you cast them or they fade (followed through your casts, as buffs are hidden in combat). Holy Shield ends at its 4th block, Shield Block at its first. Still `–` after using a trinket in combat.
- HUD badges stay in combat, from the same casts.
- `/tg debug`: what the addon can read of your buffs and hits, also saved in the SavedVariables for bug reports.
- Hit in combat with hit rating: shown as `~` with its value from just before the fight, instead of `–`.
- The hit gauges start after the longest label, so "Toucher mêlée" no longer overlaps its gauge.

## 0.1.0
- First version.
- Attack table bar of the boss (out of combat) or your target (in combat): miss, dodge, parry, block, crit, crushing blow, normal hit. Works in combat with secret values: crit and crushing blows leave the bar once your coverage reaches 100 %.
- Details under the bar: character sheet values, total avoidance (miss + dodge + parry), coverage against its cap (102.4 % against a +3 boss), crushing blows and crits taken.
- Melee and spell hit against their caps, from your weapon skill and the opponent's level.
- Options page in Options → AddOns: size, width, opacity, lines, Classic hit caps, position.
- Three display profiles: attack table, compact panel, minimal HUD with badges for the active defensive effects (options or `/tg profile`).
- Ctrl + drag moves the panel at any time, even in combat; `/tg move` shows it on a blue background to place it calmly.
- 11 languages, and a Language option to force one instead of the game client's.
