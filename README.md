# TitanGrade

Live tank stats for **WoW Forever** (interface 16001).

- **Attack table bar** of the opponent against you: miss, dodge, parry, block, crit,
  crushing blow, normal hit. Out of combat the opponent is a generic boss (your level + 3);
  in combat it is your target (a `??` target counts as a boss).
- **Details**: miss, dodge, parry and block as on the character sheet, total avoidance
  (miss + dodge + parry), coverage (avoidance + block) against
  its cap (102.4 % against a +3 boss), crushing blows and crits taken.
- **Hit**: melee hit against its cap (from your weapon skill) and spell hit against its cap.

## Display profiles

Pick one in the options (or `/tg profile [table|panel|hud]`):

- **Attack table** (default): the bar, the details under it and the hit gauges.
- **Compact panel**: the lines only, no bar, with the hit still missing under each cap.
- **Minimal HUD**: coverage in big, crushing blows, crits and hit, a thin attack table bar
  that stays live in combat, and badges for the active defensive effects (Holy Shield,
  Shield Block, Evasion, the on-use spell of your trinkets). No background.

## Language

11 languages. The panel follows the game client unless the **Language** option forces one;
the panel and the chat messages change at once, the options page after a `/reload`. Korean
and Chinese need a client that has their fonts.

Buffs, trinkets and cooldowns (Holy Shield…) count as soon as they are up: the game's own
dodge, parry and block values already include them.

## Secret values in combat

In combat, Forever hides dodge, parry, block and hit from addons: they cannot be added or
compared. Defense, weapon skill (`C_SkillInfo`) and the target's level stay readable.

Each segment of the bar is a status bar: `SetValue` accepts a secret value and the level
gap is applied through the (readable) `SetMinMaxValues` range. Each segment is anchored to
the end of the previous one, inside a frame that clips at 100 %, so crits and crushing
blows pushed off the table disappear from the bar by themselves.

The totals (avoidance, coverage) cannot be added up in combat, so they are estimated and
shown with a `~`: TitanGrade starts from your character sheet just before the fight, then
adds or removes the bonus of the known effects that appear or fade (Holy Shield and Shield
Block +30 % and +75 % block, Evasion +50 % dodge). Buffs are hidden too in combat, so it
follows your casts instead (the spell cast event stays readable) and counts each effect for
its duration (10, 5 and 15 s) or until its charges are used up: each block you take uses
one (Holy Shield has 4, Shield Block 1), and blocks still show in the hits you take. The
buffs that were up when the fight started count until their end time or their remaining
charges. The totals show `–` after using a trinket during the fight, since its bonus is
unknown. Hit is
shown live when your hit rating is zero, otherwise as `~` with its value from just before
the fight.

## Formulas (Classic 1.12)

- Mob attack skill = mob defense = 5 × level; each point of gap = 0.04 % miss, dodge,
  parry, block and crit taken.
- Miss (sheet) = 5 + (defense − 5 × your level) × 0.04.
- Crit taken = 5 + (5 × mob level − defense) × 0.04.
- Crushing blow = (5 × mob level − min(defense, 5 × your level)) × 2 − 15, only when the
  gap is at least 15 (boss +3).
- Melee miss: gap = 5 × mob level − weapon skill; 5 + 0.1 × gap up to 10, then
  5 + 0.2 × gap (+1 % with the Classic caps option).
- Spell miss: 4 % same level, 5, 6, then 17 % against +3 (−1 % with the Classic caps option).

## Commands

`/tg` (or `/titangrade`) opens the options; `/tg move`, `/tg reset`, `/tg show`, `/tg hide`,
`/tg profile [table|panel|hud]` (no name: next profile).
Hold **Ctrl** and drag the panel to move it at any time, even in combat.

The **minimap button** opens the statistics window (left-click) or the options (right-click);
drag it to move it around the minimap. The "Minimap button" option hides it.

**Measured statistics.** The game still tells addons the outcome of each hit you take in
combat (miss, dodge, parry, block, crit, crushing), so TitanGrade counts them by level gap
with your target. Hits count when your hostile target is the one attacking you; spells and
hits from other monsters are left out. The attack table profile shows the measured table as
a thin bar under the computed one, and the measured avoidance, coverage, crushing blows and
crits in grey on the right; the compact panel shows the measured avoidance next to its line;
the HUD adds a second thin bar and the measured coverage in grey. Values stay dark grey under
50 hits. The "Measured statistics" option hides all of it.

`/tg stats` (or the button in the options) opens the statistics window: one line per level
gap, with the measured avoidance and coverage next to the expected ones from your character
sheet, the
current target highlighted, and a Reset button. `/tg stats reset` clears them too (saved per
character). `/tg debug` logs what the addon can read of your buffs and hits, also into the
SavedVariables, for bug reports.

## Tests

`tests/run.sh`: Lua 5.1 syntax, formulas, languages and a simulation of the Forever API with
secret values.
