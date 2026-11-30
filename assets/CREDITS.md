# RIFTDRAW asset sources

Every asset in this folder was made for this project (no third-party or stock files),
so it can be used, changed and replaced freely.

| Path | What | How it was made | Status |
|---|---|---|---|
| `cards/*.svg` (9 files) | Card illustrations for all 9 cards (Rift Burst, Brace, False Crossing, Backrow Breaker, Mark for Siege, Siege Strike, Phase Step, Anchor Sigil, Snare Decoy) | Hand-written original SVG vector art | Final for the demo; the 6 main cards are the most detailed, Phase Step / Anchor Sigil / Snare Decoy are simpler |
| `portraits/*.png` (4 files) | Hero portraits for the team panel and Deploy rows | Rendered from the in-game model scenes (`scenes/models/hero_*.tscn`) by `tools/render_portraits.gd` | Interim: low-poly renders, meant to be replaced by painted portraits |
| `sfx/*.wav` | Short UI / battle sounds | Synthesised by `tools/make_sfx.py` (pure Python, no samples) | Interim: functional placeholder sounds |
| `../scenes/models/*.tscn` | Unit models | Procedural low-poly meshes from `tools/build_models.gd` | Interim; the hero silhouettes were reworked in Phase 5 |

## Replacing art

- Card art: put a new image at the path in `data/cards.json` → `"art"` (any Godot-importable
  image; the frame centre-crops it to the art window, about 16:9).
- Portraits: replace `assets/portraits/<hero>.png` (square, transparent outside the circle) or
  point `data/heroes.json` → `"portrait"` somewhere else.
- Sounds: drop a `.wav` with the same name into `assets/sfx/`; a missing file is skipped silently.
