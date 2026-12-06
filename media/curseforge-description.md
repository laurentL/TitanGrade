# TitanGrade

**Live tank stats for WoW Forever: your attack table, coverage and hit caps, even in combat.**

TitanGrade shows how a boss (or your target) hits you: miss, dodge, parry, block, crit and crushing blow, side by side on one bar. You can see at a glance whether you are crush-capped and crit-immune, and how much hit you still need, with your buffs, trinkets and cooldowns (Holy Shield, Shield Block…) counted as soon as they are up.

## Features

- **Attack table bar:** miss, dodge, parry, block, crit, crushing blow and normal hit, against a generic boss (your level + 3) out of combat and against your target in combat.
- **Works in combat:** Forever hides dodge, parry, block and hit from addons during fights; the bar stays live anyway, and crits and crushing blows leave it once your coverage reaches 100 %.
- **Details:** miss (with your defense), dodge, parry and block as on the character sheet, total avoidance, coverage against its cap (102.4 % against a +3 boss), crushing blows and crits taken, coloured against the caps.
- **Hit caps:** melee hit against its cap (from your weapon skill) and spell hit against its cap. Forever guide caps by default (8 % melee, 17 % spells against a boss), Classic caps as an option.
- **Three display profiles:** attack table (bar, details and hit gauges), compact panel (the lines only, with the hit you are missing), minimal HUD (coverage in big, no background, with badges for your active defensive effects).
- **Options page** in Options → AddOns: profile, language, size, width, opacity, lines, hit caps, position.
- **Minimap button:** left-click for the statistics window, right-click for the options (can be hidden).
- **Easy to move:** hold Ctrl and drag the panel, at any time, even in combat.
- **11 languages:** English, French, German, Spanish (EU and Latin America), Italian, Brazilian Portuguese, Russian, Korean, Simplified and Traditional Chinese. Picked from your client, or forced in the options.
- **Measured statistics:** every hit you take is counted by target level; a thin bar and grey values show what really happens next to the computed table, and a window lists it all by level.
- **Lightweight:** no libraries, no dependencies, settings saved per character.

## Commands

| Command | What it does |
|---|---|
| `/tg` or `/titangrade` | Open the options |
| `/tg profile [table\|panel\|hud]` | Change the display profile (no name: next one) |
| `/tg move` | Show the panel on a blue background to place it, right-click or Confirm to lock |
| `/tg reset` | Back to the original position |
| `/tg stats` | Statistics window: avoidance measured from the hits you took, by target level, against the expected one, with a Reset button |
| `/tg show`, `/tg hide` | Show or hide the panel |

## In combat

Forever turns the stats into "secret values" during fights: addons can show them but cannot add them up. The bar and each line stay live. The totals (total avoidance, coverage, and the HUD's big number) are estimated and marked "~": your character sheet from just before the fight, plus or minus Holy Shield, Shield Block and Evasion as you cast them and they fade (Holy Shield ends at its 4th block). They show "–" if you use a trinket during the fight (its bonus is unknown).

## Formulas

Classic 1.12 rules: each point of skill gap between the mob and you is worth 0.04 % of miss, dodge, parry, block and crit; crushing blows are 15 % against a +3 boss; crit immunity at 5 × boss level + 125 defense (440 against a level 63 boss).

## Source and feedback

Released under the GPL v2. Source code on GitHub: https://github.com/laurentL/TitanGrade

Found a bug, or want your language improved? Leave a comment on this page.
