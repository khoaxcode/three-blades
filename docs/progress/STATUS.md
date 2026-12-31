# Titan's Rest — All-Out Art Recreation Status

- **Branch:** `art-allout`
- **Target:** `docs/concepts/titan.png` recreated faithfully inside `scenes/main.tscn` (walkable 3D HD-2D, Godot 4.8 Forward+)
- **Rule:** Stop when ALL 5 scores >= 9.0, OR 3 consecutive rounds bring no improvement, OR quota ends. Never inflate scores.

## Phase Progress
- [x] Phase 0: 6×4 grid analysis (`A1`–`F4`) & gap list in `docs/art_target.md`
- [~] Phase 1: `tools/compare.py` upgraded (side-by-side + 50% overlay + 6×4 celldiff + metrics JSON); `tools/qa_verify.gd` in progress
- [ ] Phase 2: Composition, multi-tier terrain, smooth path, `idle_back` knight & camera alignment (Round 1 — in progress)
- [ ] Phase 3: 3D models + generated HD-2D sprites/textures & scene assembly (Rounds 2–3 — in progress)
- [ ] Phase 4: Lighting, slate-teal sea, bright sky, LUT, tilt-shift & rim light (Round 4)
- [ ] Phase 5: Pixel-stepped life (fire, smoke, grass, trees, water, particles) (Round 5)
- [ ] Phase 6: Autonomous critique-fix loop (Rounds 6+)
- [ ] Phase 7: Final QA gate & Vietnamese report

## Round Scores History (0.0 – 10.0, Strict Independent Art Director)

| Round | Commit | Phase / Focus | Comp | Shapes | Color | Light | Detail | Mean | Pix dE | Edge r | Pal dE | Pass? |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| R00 | pending | Baseline (`round_06` state) | 3.0 | 2.5 | 4.0 | 4.0 | 3.0 | 3.3 | 24.96 | +0.036 | 6.00 | NO |

## Current Top 3 Worst Differences (R00)
1. **Missing Hero Architecture, Coastal Cliffs, Monoliths, Separate Giant Sword & Asset Variety** (`D1, E1, A1–B2, F1, C1–C2, D2, B3–C3, F3`) — owner: `asset-artist`
2. **Blocky Voxel Terrain, Rigid Mid-Path Stairs, Missing Foreground/Left Shelves & Misplaced/Wrong-Facing Knight** (`D2, D3, E3, A3, B3–C3, C4–D4, B4, E4`) — owner: `level-builder`
3. **Muddy Khaki Sea, Darkened Grey Sky Arch Artifact, Missing God Rays/Cloud Shadows & Flat Contrast** (`A1–F1, A2, B2, F2, C2–D4`) — owner: `shader-engineer`

## Next Actions
1. Receive `qa_verify.gd`, `image-generator` Batches 1 & 2, 3D `.obj` models, and Phase 2 terrain/composition rebuild.
2. Commit & push Phase 0–1 + Round 1 on `art-allout`, capture & judge Round 1 (`art_r01.png`).
3. Post-process sprites/textures, build materials, assemble ALL new 3D & sprite assets into `scenes/main.tscn`, calibrate shaders/LUT/lighting.

### Round 2 Score Update (Strict Independent Art Director)
- **R02 Scores:** Comp `4.5`, Shapes `4.0`, Color `3.5`, Light `4.0`, Detail `3.5` (**Mean `3.9 / 10.0`**, +0.6 vs R00; `EdgeCorr`: `+0.036 → +0.054`; `Pix dE`: `28.33`; `dL`: `+0.124` overexposed/straw-washed).
- **R02 Top 3 Fixes Dispatched (Round 3):**
  1. `shader-engineer`: Drop exposure/sky/fog haze, convert bleached wheat grass to rich golden-olive (`#685A28`/`#978133`), restore slate-teal sea + pale blue cloudy sky, deepen espresso shadows (`#1B1709`), fix monolith striping (`mat_monolith_stone.tres`), lift Titan right-jaw readability, sharpen tilt-shift near blur (`near/mid -> ~0.37`), restore warm bottom vignette & god rays.
  2. `asset-artist`: Deepen 3D Romanesque temple arches with perpendicular side walls & barrel vaults, thicken monoliths (`1.4×`), sharpen beveled rubble blocks, refine lower/wider 3D distant coastal peninsulas.
  3. `level-builder`: Narrow the flat sand plaza in `levels/titan.txt` into a crisp winding S-curve path with raised lush `A3` grass terrace; boost meadow carpet (`3,200–3,600` tufts + `220` wildflowers); then pull back `DistantCoastLeft/Right` and angle `TempleArchMain` in `main.tscn`.

### Round 3 Score Update (Strict Independent Art Director)
- **R03 Scores:** Comp `5.0`, Shapes `4.5`, Color `3.5`, Light `3.5`, Detail `3.5` (**Mean `4.0 / 10.0`**, +0.1 vs R02, +0.7 vs R00; `EdgeCorr`: `+0.036 → +0.054 → +0.075`; `Sky dE = 1.5`; `far/mid = 0.31`; `Palette dE = 6.24`; crushed dark exposure `dL = -0.133`, `clipB = 6.1%`, `near/mid = 0.16`).
- **R03 Top 3 Fixes Dispatched (Round 4):**
  1. `shader-engineer`: Dial exposure right between R02 (+0.124) and R03 (-0.133) -> `tonemap_exposure = 0.90`, lift ambient/SSIL, reduce `ssao_intensity` (`4.5 → 2.6`), soften LUT `toe_crush` (`0.055 → 0.025`), brighten golden sand `#BDA15C` & sunlit olive grass, push unmistakable slate-teal sea + glitter/foam, pull near tilt-shift back (`0.16 → ~0.37`), lift Titan `ambient_fill = 0.28` & limestone albedos.
  2. `level-builder`: Sync R4 `TitanAtmosphere`/`VignetteRect`, scale/position `TempleArchMain` inside `D1` frame, slimmer `MonolithLeftFront`, tilt `GiantSword` to `11°`, boost `Rubble1..4` & lush `Bush1..6`, soften sun angle so `D2` path shadow opens up.
