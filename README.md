# Riftdraw — Phase 1 Playable Prototype (Godot 4.7, GDScript, 2D)

Single-player tactical 3-lane auto-battler vs a Fair Utility AI: hidden map traps, 5-slot Backrow,
LIFO Chain, 45s Round Draw + "Play 2 → Draw 1", Deck Out clock, Lv.1–10 auto-leveling, auto-buy items.

## Run

```powershell
# open in the editor
& "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe" --path D:\Projects\riftdraw -e
# play directly (Deploy screen)
& "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe" --path D:\Projects\riftdraw
# skip the Deploy screen (default lineup) / watch AI vs AI
& "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe" --path D:\Projects\riftdraw -- --quickstart
& "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe" --path D:\Projects\riftdraw -- --quickstart --autopilot
```

## Test

```powershell
$G = "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $G --headless --path D:\Projects\riftdraw --import                          # first time only (class cache)
& $G --headless --path D:\Projects\riftdraw -s res://tests/run_tests.gd       # 45 core unit tests
& $G --headless --path D:\Projects\riftdraw -s res://tests/ui_smoke.gd        # UI flows + full HUD match
& $G --headless --path D:\Projects\riftdraw -s res://tests/autoplay.gd -- --matches 6 --caps 2,3 --reveal   # AI-vs-AI cap comparison
```

The test runner fails a test on any failed check **or** any script error raised while it runs.

## Controls

| Action | Input |
|---|---|
| Play a card | click card (or keys 1–7), then click its target (map, hero panel, enemy panel) |
| Cancel targeting | Esc / right-click |
| Pass a chain response | Space / PASS button |
| Dead Hero Card Relief | right-click a dead hero's card (once per Round, +1 Draw Progress) |
| Hero orders | Top / Mid / Bot / Jgl / Boss / Hold buttons on each hero panel |
| Change build path | dropdown on each hero panel (manual override) |
| Speed / pause | II / 1x / 2x / 4x, P |
| Debug & Telemetry | F3 |

## Architecture

```
core/            headless deterministic simulation (no Nodes)
  rd_sim.gd        fixed real-tick loop, Tactical Slow time scaling, command log, win checks
  rd_cards.gd      deck/hand/draw economy, Backrow traps, LIFO chain, Destroy != Negate
  rd_combat.gd     lanes, creeps, towers/base, heroes, skills, leveling, jungle, boss, items, respawn
  rd_view.gd       fog-fair PUBLIC observation (the only input the AI gets)
  rd_telemetry.gd  per-match counters + user://riftdraw_telemetry.json history
  ai/rd_ai.gd      Utility AI (Rusher / Trapper / Counter)
data/            heroes.json, cards.json, items.json, waves.json, map.json, balance.json
ui/              map renderer, HUD widgets, deploy + battle screens (placeholder art)
scenes/main.*    app shell
tests/           unit tests, UI smoke test, AI-vs-AI autoplay harness
```

Every input (UI, AI, replay) goes through `RDSim.submit()` and is logged with its tick; a replay
test re-feeds the log into a fresh sim and gets an identical state hash (groundwork for lockstep PvP).

## Rule interpretations made for Phase 1 (change in data / code if you disagree)

- **Hero ownership:** Rift Burst → Vesper, Mark for Siege → Archer, Siege Strike → Knight are Hero Commands
  (need that hero alive, 8s per-hero cooldown, eligible for Dead Hero Relief). Responses, traps and Breaker are generic.
- **Chain priority** strictly alternates; a pass resolves the chain. Cap 2 → opener gets the last word, cap 3 → defender does.
- **Response / Removal** cards may open or respond; Hero Commands only open; traps are Set only outside a chain.
- **Map (classic diagonal):** Blue base bottom-left, Red base top-right; Top = left + top edge, Mid = diagonal,
  Bot = bottom + right edge; river top-left -> bottom-right. Point-symmetric about the centre, so each team's
  Top lane mirrors the other's Bot lane (unit-tested). Lane bridges sit at lane midpoints (equal travel).
- **5 crossings ↔ 5 Backrow slots:** Top/Mid/Bot bridges + North Ford (boss pit, equidistant from both bases) + South Ford.
- **Traps are zone-based at resolution:** False Crossing roots an enemy hero still in the zone; Phase Step can escape it,
  Anchor Sigil stops that. Natural triggers need the trap set ≥ 2s (`trap_natural_trigger_delay`).
- **Counter-activation** vs Backrow Breaker is automatic when all 3 conditions hold.
- **Anti-tell** counts face-down Backrow cards only (activated traps are public).
- **Inner Base** is invulnerable until at least one of its Outer Towers falls.
- **Boss buff (40s):** heroes +15% damage; creeps +15% vs structures; +15% CDR (`data/waves.json` → `boss.buff`).
- **Simultaneous Deck Out:** higher total structure HP wins; exact tie = draw.

## Post-Match Reveal

When a match ends the result screen shows the win reason, match stats, the Fair AI's knowledge log
(for each key trap / Breaker / bridge / chain decision: the public facts and odds it used, and what it chose),
then both hands and Backrows face-up plus the ground-truth history of every hidden card.
A unit test asserts that log entries about face-down pins never name the hidden card.

## Balance snapshot (diagonal map, Boss Buff 40s / +15%, tuned Breaker AI)

Paired seeds 3000-3005 per cap:

| Chain cap | Avg time | Base / Deck Out | First-boss win (<=70%) | Slow % | Traps destroyed (15-40%) |
|---|---|---|---|---|---|
| 1+2 | 09:31 | 5 / 1 | 3/6 = 50% | 6.4% | 6/25 = 24% |
| 1+3 | 09:42 | 4 / 2 | 3/6 = 50% | 6.3% | 5/23 = 22% |

Fresh seeds 4100-4105 (cap 1+2): avg 11:01, 2 / 4, first-boss 50%, slow 5.0%, traps destroyed 30%.

The deck clock hard-caps a match at ~15:45 (20 Round Draws empty a 20-card deck).
