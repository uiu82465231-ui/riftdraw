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
& $G --headless --path D:\Projects\riftdraw -s res://tests/run_tests.gd       # 44 core unit tests
& $G --headless --path D:\Projects\riftdraw -s res://tests/ui_smoke.gd        # UI flows + full HUD match
& $G --headless --path D:\Projects\riftdraw -s res://tests/autoplay.gd -- --matches 6 --cap 2   # AI-vs-AI balance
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
- **5 crossings ↔ 5 Backrow slots:** Top/Mid/Bot bridges + North Ford (boss pit) + South Ford.
- **Traps are zone-based at resolution:** False Crossing roots an enemy hero still in the zone; Phase Step can escape it,
  Anchor Sigil stops that. Natural triggers need the trap set ≥ 2s (`trap_natural_trigger_delay`).
- **Counter-activation** vs Backrow Breaker is automatic when all 3 conditions hold.
- **Anti-tell** counts face-down Backrow cards only (activated traps are public).
- **Inner Base** is invulnerable until at least one of its Outer Towers falls.
- **Boss buff:** heroes +25% damage; creeps +25% vs structures; +15% CDR.
- **Simultaneous Deck Out:** higher total structure HP wins; exact tie = draw.

## Balance snapshot (AI vs AI, 6 matches, cap 2)

Average 10:04 (8:42–11:15), endings split between Base Destruction and Deck Out, Tactical Slow ≈ 5.5% of match time,
first-boss team won 5/6 (boss buff may be too strong — watch this metric in the Debug panel).
