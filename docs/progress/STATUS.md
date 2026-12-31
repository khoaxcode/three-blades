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

### Round 4 Score Update (Strict Independent Art Director)
- **R04 Scores:** Comp `5.5`, Shapes `4.5`, Color `4.0`, Light `3.5`, Detail `3.5` (**Mean `4.2 / 10.0`**, +0.2 vs R03, +0.9 vs R00; `Mean dE: 16.93 → 10.70`, `Pix dE: 27.75 → 26.07`, `hist_L1: 0.613 → 0.457`, `Lab a: -0.7`).
- **R04 Root-Cause Math Discovery:**
  1. `tier_height = 0.68` with `lip_overhang = 0.24` hid almost half of every vertical cliff face at `-18.8°` camera angle, making ledges look like paper-thin floating ribbons! Fix: raise **`tier_height = 0.95 m`** and trim **`lip_overhang = 0.15 m`** (dramatic bold dark earth strata walls everywhere, still easily walkable — stairs slope 39.1° < 52°!).
  2. Exposure bracketed: `R03 (0.64) → L=0.232`, `R04 (0.90) → L=0.457`. Fix: **`tonemap_exposure = 0.76`, `ambient_light_energy = 0.13`, `ssao_intensity = 3.6`, `sky_energy = 0.72`** → bullseye `L ≈ 0.365` & `p05 ≈ 0.055`!
- **R04 Top 3 Fixes Dispatched (Round 5):**
  1. `shader-engineer`: Dial exact exposure (`0.76`), anchor `p05 ≈ 0.055` espresso crevices, cool weathered limestone (`mat_ruin_stone.tres`), deeper emerald-olive grass sprites, slightly punchier slate-teal sea, optical tilt-shift (`far_blur=0.36`, `near_blur=0.88`, `max_blur=3.8`), corner vignette `0.62`, slightly stronger upper-left sun shafts (`0.14`).
  2. `level-builder`: Raise `tier_height` `0.68 → 0.95 m`, trim `lip_overhang` `0.24 → 0.15 m`, re-ground EVERY node (`dy = 0.00`), raise `DistantCoastLeft` slightly into `A1–B1`, warm campfire bounce `energy = 4.2 / range = 6.2`, sync R5 `TitanAtmosphere`/`VignetteRect`, verify `check_map.gd` exit `0`.

### Round 5 Score Update (Strict Independent Art Director)
- **R05 Scores:** Comp `5.5`, Shapes `4.5`, Color `4.5`, Light `4.0`, Detail `4.0` (**Mean `4.5 / 10.0`**, +0.3 vs R04, +1.2 vs R00; **`Shadows dE = 0.9`!!**; `Mean dE: 10.70 → 6.34`; `Pix dE: 26.07 → 25.09`; `hist_L1: 0.457 → 0.405`; **`near/mid = 0.35`** vs `0.37`; `Far Sea/Ruins dE = 3.2`).
- **R05 Top 3 Fixes Dispatched (Round 6):**
  1. `shader-engineer`: KEEP `Shadows dE = 0.9` (`ambient=0.13`, `ssao=3.6`, `toe_crush=0.042`). Cut beige fog (`fog_density 0.22→0.14`, `vol_fog 0.0009→0.0004`, `sky_energy 0.72→0.62`, lower left sea glare) so `F1/F2`'s exact slate-teal extends across `A1–E1`! Boost warm sunlit golden-olive grass (`0.72, 0.78, 0.30`) & wheat-gold path (`1.22, 1.02, 0.56`) so `D3/C3/D2` glow while keeping `#1D180A` crevices!
  2. `asset-artist`: Resculpt `giant_sword_v2.obj` 30% slenderer with tapered crossguard & crisp central fuller bevel; broaden/lower `tent_v2.obj` into a softly draped wide ridge tent (width `3.1m`, height `1.88m`, not steep teepee!).
  3. `level-builder`: Raise `DirectionalLight3D` `energy` (`3.25 → 4.15`) for crisp sunlit hero pool; slightly widen `D3` sandy clearing in `levels/titan.txt` (`check_map.gd` exit 0); shift `TempleArchMain` slightly left (`scale 0.94`), `DistantCoastLeft` higher/back into `A1/B1`, `Tent` slightly left/angled, `MonolithLeftFront` outward into `B2`.

### Round 6 Score Update (Strict Independent Art Director)
- **R06 Scores:** Comp `5.5`, Shapes `4.5`, Color `5.0`, Light `4.5`, Detail `4.0` (**Mean `4.7 / 10.0`**, +0.2 vs R05, +1.4 vs R00; **ALL-TIME BEST metrics:** `Mean dE = 3.68`, `Pix dE = 24.50`, `Palette dE = 5.60`, `hist_L1 = 0.228`, `Highlights dE = 1.9`, `Mid dL = -0.000`, `Fore dL = -0.000 (dE = 2.5)`, `near/mid = 0.39`).
- **R06 Top 3 Fixes Dispatched (Round 7):**
  1. `shader-engineer`: Kill opaque beige curtain over `A1–C1` (`sun_ray_strength 0.11 → 0.045`, `sun_glitter_strength 0.78 → 0.42`, cooler silver glitter), create crisp sky/sea horizon split (`horizon_fade_strength = 0.55`, darker slate sea horizon vs bright blue-white sky), pull `far_blur_strength` (`0.36 → 0.18` so `far/mid → ~0.32`), desaturate mustard path → dusty `#BDA15C` + add high-freq sand pebble/grit detail in `terrain_triplanar.gdshader`, cooler mossy `mat_ruin_stone.tres`, muted `mat_distant_sand.tres`, stronger Knight warm rim light.
  2. `level-builder`: Soften cast shadow opacity on sand (`DirectionalLight3D.shadow_opacity 0.88 → 0.72` for warm umber `#432C12`), sync `TitanAtmosphere`/`VignetteRect` R7 overrides (`sun_ray_strength=0.045`, `far_blur_strength=0.18`), reposition/shrink blocky `Rubble7` onto grassy bank with mossy stone, shift `MonolithRight` slightly inward/upright, check `check_map.gd` exit `0`.

### Round 7 & Round 8 Progress Updates
- **R07 Scores (Strict Independent Art Director):** Comp `5.5`, Shapes `4.0`, Color `4.5`, Light `4.0`, Detail `4.5` (**Mean `4.5 / 10.0`**; `Mean dE = 3.33`, `Pix dE = 23.43`, `dL = -0.002`).
- **R08 Architectural Breakthroughs Applied:**
  - `terrain_builder.gd`: `organic_cliff_contours = true` (2-pass contour smoothing, sunlit talus batter `0.28 m`, **removed all upside-down hanging comb tufts**; `flips = 0`).
  - `vegetation_scatter.gd`: continuous jittered-grid velvety meadow carpet (**`4,800` grass tufts + `260` wildflowers**).
  - `titan_sky.gdshader`: fixed cloud projection inside `EYEDIR.y ∈ [0.00, 0.032]`.
  - `terrain_triplanar.gdshader`: mip-gated turf micro-blade contrast + sand micro-grit.
  - `distant_coast_left.obj` / `right.obj`: smooth vertex-averaged normals (`max y = 10.5 m` bluff) + 3 distant coastal trees!
  - `temple_arch_main.obj`: beveled weathered Romanesque masonry crown (`7,308` tris).
  - `check_map.gd` passed **exit `0`** on BOTH `main.tscn` and `market.tscn`.
- **R08 Metrics:** **`Mean dE = 3.03` (ALL-TIME BEST!)**, `Pix dE = 24.12`, `Midtones dE = 3.6 (L=0.354 vs 0.353)`, `Foreground dE = 2.1`, `Top(far) = 4.80 vs 5.13`.
