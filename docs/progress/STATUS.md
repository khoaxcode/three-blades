# Titan's Rest — All-Out Art Recreation Status

- **Branch:** `art-allout`
- **Target:** `docs/concepts/titan.png` recreated faithfully inside `scenes/main.tscn` (walkable 3D HD-2D, Godot 4.8 Forward+)
- **Status:** **STOPPED** (Round 9 complete + Phase 7 QA Gate **PASS**; stopped per user instruction — 3-round non-improvement plateau at `4.7 / 10.0`)
- **Rule:** Stop when ALL 5 scores >= 9.0, OR 3 consecutive rounds bring no improvement, OR quota ends. Never inflate scores.

## Phase Progress
- [x] Phase 0: 6×4 grid analysis (`A1`–`F4`) & gap list in `docs/art_target.md`
- [x] Phase 1: `tools/compare.py` upgraded (side-by-side + 50% overlay + 6×4 celldiff + metrics JSON); `tools/qa_verify.gd` implemented
- [x] Phase 2: Composition, multi-tier terrain (`tier_height=0.95m`), smooth S-curve path, `idle_back` knight & camera alignment
- [x] Phase 3: 22 solid 3D `.obj` models + 13 generated raw HD-2D assets post-processed to 27 crisp 32 px/m sprites/textures & assembled into `scenes/main.tscn`
- [x] Phase 4: Lighting, slate-teal sea, cool pale sky (`FogVolume` fix), 3D LUT (`titan_lut.png`), tilt-shift (`0.30/0.38`) & vignette
- [x] Phase 5: Pixel-stepped life (fire, smoke, grass, trees, water, particles)
- [x] Phase 6 (R02–R09): Autonomous critique-fix loop with strict independent `art-director`
- [x] Phase 7: Final QA Gate (**ALL 4 CHECKS PASS**) & Vietnamese report

## Best Round
- **Best Playable Build:** **Round 9 (`art_r09.png`)** — tied with **Round 6 (`art_r06.png`)** at **4.7 / 10.0** (strict independent `art-director`).
- **Why R09 is the best overall build:**
  - Ties the all-time `art-director` peak score (`4.7 / 10.0`) with improved `Color` (**5.0**) and `Detail` (**4.5**).
  - Fixed `GodRayMist` `FogVolume` density (`0.024 → 0.004`) and albedo (`(0.86, 0.93, 0.96)`), clearing the khaki smog wall over `A1–C1` (`A1` dropped from worst **#1** to **#8**, `Sky dL = +0.011`, `#7A857B`).
  - Optical tilt-shift nearly matches the concept: `0.30 / 0.38` vs concept `0.32 / 0.37`.
  - Strong global color/tone metrics: `Mean dE = 3.08`, `Fore dE = 1.8`, `Mid dE = 4.8`, `Shadows dE = 2.5`.
  - Includes Round 8 structural upgrades (`organic_cliff_contours` with removed upside-down hanging comb tufts, `4,800` velvety meadow grass tufts + `260` wildflowers, smooth-normal distant coastal bluffs, beveled Romanesque temple masonry).
  - Passes **ALL 4** Phase 7 Final QA Gate checks (`199.53` avg FPS @ `1920×1080`, `160/160` walkability waypoints, anti-shimmer PASS, `market.tscn` regression EXIT 0).
- **Metric Peaks Across Rounds:**
  - Lowest `Mean dE`: **R08 (`3.03`)** *(excluding baseline R00 `1.59` which had fewer landmarks)*
  - Lowest `Pix dE`: **R07 (`23.43`)** *(excluding unscored R01 `22.90`)*
  - Lowest `hist_L1` & `Palette dE`: **R06 (`0.228`, `5.60`)**
  - Highest `EdgeCorr`: **R03 (`+0.075`)**

## Full Round Scores & Metrics History (R00–R09, Strict Independent Art Director)

| Round | Commit | Phase / Focus | Comp | Shapes | Color | Light | Detail | Mean | Mean dE | Pix dE | Pal dE | hist_L1 | EdgeCorr | DoF (far/near) | Pass >= 9? |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| R00 | `6f58703` | Baseline (`round_06` state) | 3.0 | 2.5 | 4.0 | 4.0 | 3.0 | **3.3** | 1.59 | 24.96 | 6.00 | 0.367 | +0.036 | 0.25 / 0.33 | NO |
| R01 | `6f58703` | Phase 2 intermediate terrain/camera | — | — | — | — | — | *(unscored)* | 3.25 | 22.90 | 5.99 | 0.388 | +0.030 | 0.15 / 0.55 | — |
| R02 | `db7eb94` | Pre-R3 full assembly (overexposed) | 4.5 | 4.0 | 3.5 | 4.0 | 3.5 | **3.9** | 14.73 | 28.33 | 7.65 | 0.561 | +0.054 | 0.19 / 0.65 | NO |
| R03 | `db7eb94` | S-curve path, 3D temple vaults, thick monoliths (dark) | 5.0 | 4.5 | 3.5 | 3.5 | 3.5 | **4.0** | 16.93 | 27.75 | 6.24 | 0.613 | **+0.075** | 0.31 / 0.16 | NO |
| R04 | `146e776` | Exposure `0.90`, slate-teal sea, framed temple | 5.5 | 4.5 | 4.0 | 3.5 | 3.5 | **4.2** | 10.70 | 26.07 | 7.25 | 0.457 | +0.071 | 0.18 / 0.55 | NO |
| R05 | `a1775f3` | `tier_height=0.95m`, `Shadows dE=0.9`, `near/mid=0.35` | 5.5 | 4.5 | 4.5 | 4.0 | 4.0 | **4.5** | 6.34 | 25.09 | 6.50 | 0.405 | +0.065 | 0.20 / 0.35 | NO |
| R06 | `edb9192` | Slender sword, draped tent, `Hi dE=1.9` | 5.5 | 4.5 | 5.0 | 4.5 | 4.0 | **4.7** | 3.68 | 24.50 | **5.60** | **0.228** | +0.069 | 0.18 / 0.39 | NO |
| R07 | `8b4968c` | Horizon split, sand grit, `dL=-0.002` | 5.5 | 4.0 | 4.5 | 4.0 | 4.5 | **4.5** | 3.33 | **23.43** | 9.65 | 0.314 | +0.065 | 0.23 / 0.39 | NO |
| R08 | `4c23aac` | Organic cliffs, no comb tufts, 4,800 grass, beveled temple | 5.5 | 4.5 | 4.5 | 4.0 | 4.5 | **4.6** | **3.03** | 24.12 | 7.16 | 0.303 | +0.050 | 0.26 / 0.44 | NO |
| **R09** | final commit | `FogVolume` slate-teal fix, `A1` #1→#8, tilt-shift `0.30/0.38` | **5.5** | **4.5** | **5.0** | **4.0** | **4.5** | **4.7** | 3.08 | 24.29 | 8.08 | 0.337 | +0.058 | **0.30 / 0.38** | NO |

*Notes: Gemini sparkle watermark in concept cell `F4` was ignored during scoring. Concept DoF ratios: `0.32 / 0.37`.*

## Phase 7 Final QA Gate (Round 9 `scenes/main.tscn` — ALL PASS)

1. **`tools/check_map.gd` on `res://scenes/main.tscn` (`--headless`) — PASS (`EXIT_CODE=0`)**
   - Grid: `64×56` | Camp spawn: `cell=(27, 35)` `pos=(-3.51, 1.9, 5.85)`
   - Reachable cells: `1186` (grid) / `744` (3D physics)
   - Tier distribution: `{ 2: 313, 3: 280, 4: 50, 6: 101 }`
   - 0 narrow trenches `< 3` cells, 0 collision leaks, all reachable cells return safely to camp.
2. **`tools/qa_verify.gd` — Windowed `1920×1080` (`--fps-frames=120 --shimmer-check`) — PASS (`EXIT_CODE=0`)**
   - Hardware / Renderer: `Vulkan 1.4.351 - Forward+ - NVIDIA GeForce RTX 4070 Laptop GPU`
   - Walkability (`CharacterBody3D` + Physics3D): `160/160` waypoints passed, `4/4` legs passed (`leftmost_camp_path`, `titan_terrace`, `highest_tier_6`, `camp_spawn_return`), `max_tier_reached=6`, `fell_below_sea=false`.
   - Performance (VSync disabled, `warmup=20`, `sample=120` frames): **`avg_fps=199.53`** (target `>= 60`, +232% headroom) | `avg_ms=5.01` | `median_ms=4.94` | **`1%_low_fps=118.09`** (`worst_1%_ms=8.47`) | `min_ms=3.96` | `max_ms=8.98`.
   - Console audit: `0` script errors, `0` missing resources, `0` shader warnings.
3. **Anti-Shimmer Temporal Flicker Check (`python3.14` on `qa_shimmer_a.png` vs `qa_shimmer_b.png`) — PASS (No aliasing shimmer)**
   - Setup: `player_dx=+0.180m`, `cam_dx=+0.126m`, `15` frames apart at `1920×1080`.
   - High-frequency Laplacian energy stability: `|ΔLapE| <= 0.88%` across all static terrain/ruins/stairs/grass ROIs (`Ruins_Arches +0.66%`, `Temple_Stairs +0.56%`, `Titan_Face +0.32%`, `Mid_Sandy_Path -0.88%`, `Fg_Grass_Strip +0.30%`, `Camp_Tent_Crates -0.18%`, `Mid_Right_Tree -0.04%`), `<= 1.33%` on far sea (`Far_Sea_NW +0.66%`, `Far_Sea_NE -1.33%`).
   - Residual aligned pixel diffs (`5.5%–10%` `>15/255` on mid-island stone/sand) are explained by perspective parallax from camera movement, wind sway, water motion, and campfire flicker — not aliasing shimmer.
4. **Regression Check — `tools/check_map.gd` on `res://scenes/market.tscn` (`--headless`) — PASS (`EXIT_CODE=0`)**
   - Grid: `48×30` | Spawn: `cell=(33, 18)` `pos=(0.0, 0.0, 3.0)` | Reachable: `1290` (grid) / `1043` (3D physics) | Tiers: `{ 0: 914, 1: 111, -2: 18 }`.

## Remaining Problems (R09 Art Director)

**Worst 3 cells (`art_r09_celldiff.png`):**
- `B2` (`dE=34.6`, `dL=-0.20`, `edge_r=+0.04`): Left monoliths displaced downward/inward with dark faces; high stepped cliff mound toward sword flattened; shoreline rocks/foam absent.
- `D2` (`dE=31.9`, `dL=-0.21`, `edge_r=+0.01`): Center-right cliffs & temple base crushed by `-0.21` luma; right monolith shifted down/right & oversized; angled sunlit chin boulder missing.
- `C2` (`dE=31.3`, `dL=-0.15`, `edge_r=+0.00`): Titan head sunk/darker across brow & cheeks; raised grassy mound anchoring sword flattened out; shoulder rubble mismatched.

**Top 3 Structural / Visual Gaps vs `docs/concepts/titan.png`:**
1. **Displaced & underlit centerpiece terrace (`B2`, `C2`, `D2`, spilling into `D1`, `E1`, `E2`):** Titan head sits lower/darker without the sunlit angled boulder bracing its chin; 3 monoliths displaced with near-black faces; stepped cliff spur behind Titan under sword is flattened; temple ruins sit too low/left (full gable clears top border instead of cropping off top `D1/E1`, flat rear depth, wide stairs dropped low in `E2`).
2. **Boxy 90° tile cliffs, rectilinear `E2/E3` path & smooth low-poly distant coast (`A1`, `A2`, `A3`, `E2`, `E3`, `C4`, `D4`, `F1`):** Grid heightmap produces square voxel steps rather than irregular overhanging stratified earth ledges; distant headlands (`A1/A2`, `F1`) are smooth low-poly wedges (`Far dL=-0.096`) breaking 32 px/m cohesion; rigid planar A-frame tent & only 2 distinct crates instead of 3.
3. **Missing atmospheric light transport, compressed highlights & flat matte sea (`A1–F1`, `B3`, `C3`; `std=0.166` vs `0.207`, `Highlights dE=9.0`):** No diagonal upper-left golden sun shafts or sea haze over `A1/A2/B1`; no pixel-crisp sea glitter or white coastal surf foam; no bright cumulus clouds behind `C1–E1`; weak amber campfire bounce on tent/chest/grass; flat pale-yellow sunlit tent panel; tiny stray bright yellow fleck in `B2` water edge; sparse white wildflowers/pebbles on path; dark stipple holes inside dome trees (`E2/F2`).

## Next Steps (If Resuming Later)
1. **Break out of grid-heightmap limits with sculpted Blender meshes:** Build overhanging stratified cliff skirts, multi-tier pixel-textured distant coastal headlands (`A1/A2`, `F1`), sagging draped cloth tent + 3rd crate, deeper 3D rear-vaulted temple ruins, and an angled pale limestone chin boulder.
2. **Lift & relight the `B2–D2` centerpiece terrace:** Raise the stepped cliff mound under the sword by `+1.5–2.0 m`, lift/scale Titan head & monoliths into exact concept positions, scale & shift temple ruins up-right so the main gable crops cleanly off the top edge of `D1/E1`, and add warm key/bounce illumination across `B2–D2` cliff faces to close the `-0.15` to `-0.21` luma gap.
3. **Upgrade atmosphere, water & micro-detail shaders:** Add diagonal upper-left golden sun shafts + warm sea haze (`A1–B1`), animated white shoreline surf foam + pixel-crisp sun glitter, luminous cumulus cloud puffs behind `C1–E1`, stronger amber campfire bounce/SSIL onto tent & grass (`B3/C3`), white wildflower clusters & roadside pebbles, and remove the stray yellow fleck in `B2`.

*(Note: Built-in `image-generator` hit quota limit `429` after successfully producing all 13 raw assets used above; wait for quota reset before generating additional bespoke backdrops/prop sheets.)*
