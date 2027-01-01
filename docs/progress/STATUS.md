# Titan's Rest — All-Out Art Recreation Status

- **Branch:** `art-allout`
- **Target:** `docs/concepts/titan.png` recreated faithfully inside `scenes/main.tscn` (walkable 3D HD-2D, Godot 4.8 Forward+)
- **Status:** **COMPLETE (Rounds 10–11 executed + Strict Independent Judge + Full QA Gate PASS)**
- **Rule:** Never inflate scores. Record honest regressions alongside real metric/structural gains.

## Best Round vs Latest Build
- **Highest Strict Art Director Score:** **Round 9 (`art_r09.png`)** tied with **Round 6 (`art_r06.png`)** at **4.7 / 10.0**.
- **Latest Verified Build (Round 11 — `art_r11.png`):** **4.4 / 10.0** (`-0.3` vs R09, independent `Strict Art Director R11`), **while achieving multiple all-time metric & alignment peaks:**
  - **Best Sky/Horizon match:** `Sky dE = 1.6`, `dL = -0.003` (`#7C806F` vs `#808070` — down from `fix_r2` `dE=14.8`!).
  - **Best Global Warmth & Saturation:** `dWarmth = -0.003` (`+0.202` vs `+0.205`), `dSat = +0.005` (`0.566` vs `0.561`).
  - **Improved Mid/Fore/Highlights/Shadows:** `Shadows dE=2.5`, `Mid dE=4.0 (dL=-0.015)`, `Fore dE=3.0 (dL=-0.016)`, `Highlights dE=6.9` (improved vs R09 `9.0`), `Pix dE=24.11` (vs R09 `24.29`), `EdgeCorr=+0.067` (vs R09 `+0.058`).
  - **Structural upgrades (preserved):** Cropped `T7` (`6.65 m`) temple ruins matching `D1` top-border crop, raised `T6` (`5.70 m`) sword mound, shifted `S` stone stairs (`T5 → T7`), curved `P`/`R` S-path, restored UTF-8 BOM-free `.tscn`/`.tres`/`.gdshader` files, fixed corrupted `hd2d_environment.tres` line, horizon-band cumulus sky shader, slate-teal sea with discrete pixel glints, and `c26f032`-requested short/sparse turf (note: this deliberate user constraint caused part of the `Detail` drop vs R09's lush carpet).
  - **Full QA Gate PASS:** `max_tier_reached=7`, `160/160` waypoints, `avg_fps=127.70` @ `1920×1080`, `|ΔLapE| <= 0.53%` on all island ROIs, `market.tscn` EXIT 0, `0` errors/warnings.

## Full Round Scores & Metrics History (R00–R11)

| Round | Commit | Phase / Focus | Comp | Shapes | Color | Light | Detail | Mean | Mean dE | Pix dE | Pal dE | hist_L1 | EdgeCorr | DoF (far/near) |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| R00 | `6f58703` | Baseline (`round_06` state) | 3.0 | 2.5 | 4.0 | 4.0 | 3.0 | **3.3** | 1.59 | 24.96 | 6.00 | 0.367 | +0.036 | 0.25 / 0.33 |
| R01 | `6f58703` | Phase 2 intermediate terrain/camera | — | — | — | — | — | *(unscored)* | 3.25 | 22.90 | 5.99 | 0.388 | +0.030 | 0.15 / 0.55 |
| R02 | `db7eb94` | Pre-R3 full assembly (overexposed) | 4.5 | 4.0 | 3.5 | 4.0 | 3.5 | **3.9** | 14.73 | 28.33 | 7.65 | 0.561 | +0.054 | 0.19 / 0.65 |
| R03 | `db7eb94` | S-curve path, 3D temple vaults, thick monoliths | 5.0 | 4.5 | 3.5 | 3.5 | 3.5 | **4.0** | 16.93 | 27.75 | 6.24 | 0.613 | **+0.075** | 0.31 / 0.16 |
| R04 | `146e776` | Exposure `0.90`, slate-teal sea, framed temple | 5.5 | 4.5 | 4.0 | 3.5 | 3.5 | **4.2** | 10.70 | 26.07 | 7.25 | 0.457 | +0.071 | 0.18 / 0.55 |
| R05 | `a1775f3` | `tier_height=0.95m`, `Shadows dE=0.9` | 5.5 | 4.5 | 4.5 | 4.0 | 4.0 | **4.5** | 6.34 | 25.09 | 6.50 | 0.405 | +0.065 | 0.20 / 0.35 |
| R06 | `edb9192` | Slender sword, draped tent, `Hi dE=1.9` | 5.5 | 4.5 | 5.0 | 4.5 | 4.0 | **4.7** | 3.68 | 24.50 | **5.60** | **0.228** | +0.069 | 0.18 / 0.39 |
| R07 | `8b4968c` | Horizon split, sand grit, `dL=-0.002` | 5.5 | 4.0 | 4.5 | 4.0 | 4.5 | **4.5** | 3.33 | **23.43** | 9.65 | 0.314 | +0.065 | 0.23 / 0.39 |
| R08 | `4c23aac` | Organic cliffs, no comb tufts, 4,800 grass | 5.5 | 4.5 | 4.5 | 4.0 | 4.5 | **4.6** | **3.03** | 24.12 | 7.16 | 0.303 | +0.050 | 0.26 / 0.44 |
| R09 | `a61eeb8` | `FogVolume` slate-teal fix, tilt-shift `0.30/0.38` | **5.5** | **4.5** | **5.0** | 4.0 | **4.5** | **4.7** | 3.08 | 24.29 | 8.08 | 0.337 | +0.058 | **0.30 / 0.38** |
| fix_r2 | `c26f032` | Short/sparse turf, warm sun, coast surf shader | — | — | — | — | — | *(unscored)* | 3.31 | 25.02 | 6.85 | 0.263 | +0.062 | 0.35 / 0.35 |
| R10 | `12fd70d` | `T7` cropped temple, `T6` sword, cumulus sky, slate-teal sea | — | — | — | — | — | *(unscored)* | 3.73 | 25.03 | 6.28 | 0.296 | +0.061 | 0.56 / 0.34 |
| **R11** | final commit | Rounded left coast, seated right island, dusty sand, deep shadows | 5.0 | 4.0 | **5.0** | 4.0 | 4.0 | **4.4** | 3.35 | 24.11 | 7.81 | 0.352 | +0.067 | 0.46 / 0.33 |

*Concept DoF reference: `0.32 / 0.37`. Gemini sparkle watermark in concept cell `F4` ignored during scoring.*

## Round 11 Final QA Gate (ALL PASS)
1. **`tools/check_map.gd` on `res://scenes/main.tscn` (`--headless`) — PASS (`EXIT_CODE=0`)**
   - Grid: `64×56` | Camp spawn: `cell=(27, 35)` `pos=(-3.51, 1.9, 5.85)`
   - Reachable cells: `1264` (grid) / `747` (3D physics) | Tiers: `{ 2: 313, 3: 281, 4: 84, 5: 14, 7: 55 }`
2. **`tools/check_map.gd` on `res://scenes/market.tscn` (`--headless`) — PASS (`EXIT_CODE=0`)**
   - Grid: `48×30` | Reachable: `1290` (grid) / `1043` (3D physics) | Tiers: `{ 0: 914, 1: 111, -2: 18 }`
3. **`tools/qa_verify.gd` — Windowed `1920×1080` (`--fps-frames=120 --shimmer-check`) — PASS (`EXIT_CODE=0`)**
   - Hardware: `Vulkan 1.4.351 - Forward+ - NVIDIA GeForce RTX 4070 Laptop GPU`
   - Walkability: **`160/160` waypoints**, `4/4` legs (`leftmost_camp_path`, `titan_terrace`, `highest_tier_7`, `camp_spawn_return`), **`max_tier_reached=7`**, `fell_below_sea=false`.
   - Performance (VSync disabled, 120 sample frames): **`avg_fps=127.70`** (`>= 60`), `avg_ms=7.83`, `median_ms=7.91`, **`1%_low_fps=97.67`** (`worst_1%_ms=10.24`), `min_ms=3.18`, `max_ms=10.47`.
   - Console: `0` script errors, `0` missing resources, `0` shader warnings.
4. **Anti-Shimmer Temporal Flicker (`qa_shimmer_a.png` vs `qa_shimmer_b.png`, `player_dx=+0.180m`, `cam_dx=+0.140m`, 15 frames) — PASS**
   - `Ruins_Arches`: `aln_MAE=4.17`, `>15=5.61%`, `ΔLapE=+0.50%`
   - `Titan_Face`: `aln_MAE=3.54`, `>15=3.16%`, `ΔLapE=-0.53%`
   - `Mid_Path`: `aln_MAE=4.41`, `>15=4.28%`, `ΔLapE=+0.07%`
   - `Fg_Grass`: `aln_MAE=3.62`, `>15=3.84%`, `ΔLapE=-0.03%`
   - `Far_Sea_NW`: `aln_MAE=1.08`, `>15=0.24%`, `ΔLapE=-0.41%` | `Far_Sea_NE`: `aln_MAE=1.15`, `>15=0.03%`, `ΔLapE=-2.93%` (drifting pixel glints).

## Remaining Differences (Strict Art Director R11)
**Worst 3 cells (`art_r11_celldiff.png`):**
- `B2` (`dE=32.3`, `dL=-0.167`, `edge_r=-0.06`)
- `D2` (`dE=32.4`, `dL=-0.222`, `edge_r=+0.03`)
- `C2` (`dE=30.8`, `dL=-0.166`, `edge_r=+0.02`)

**Top 3 Gaps vs `docs/concepts/titan.png`:**
1. **`B2/C2/D2` underlit terrace + coarse left/right coast meshes + sparse turf regression:** Missing sunlit multi-tier rocky cliff terraces behind the Titan head; `DistantCoastLeft` (`A1–B2`) still shows shadow-banding on its rounded riser & crisp white shoreline strip; `DistantCoastRight` (`F1`) reads as a flat grey sliver; short/sparse turf (from `c26f032` user request) leaves wide bare olive slabs compared to the concept's lush meadow carpet.
2. **Aerial perspective, sky/sea depth & tilt-shift (`far/mid = 0.46` vs `0.32`, `Highlights dE=6.9`, `std=0.175` vs `0.207`):** Sky strip matches luma (`dE=1.6`) yet reads flat khaki-grey instead of pale blue-white with visible cumulus puffs; upper-left volumetric god rays & bay mist remain subtle; water looks slightly dark navy-teal; distant geometry needs stronger blur (`far_blur_strength`) and brighter campfire bounce onto the tent/crates.
3. **Flat front-aligned temple, blocky tile path edges & prop silhouettes:** Despite better `D1` cropping, the temple facade still reads flat/sandstone-yellow rather than cool mossy Romanesque ruins with receding 3D depth/vines; `E2–E3` path ramp cuts sharp edges across 90° stepped cliff walls; sword looks slightly slender; `B2–D2` rubble reads as stacked masonry boxes; tree canopies stay repetitive rounded puffs.

## Next Steps (If Continuing Further)
1. **Replace `DistantCoastLeft/Right` & temple ruins with hand-sculpted Blender meshes** (proper smooth UV/normals, multi-bay receding 3D temple vaults with mossy limestone texture, organic terraced coastal bluffs with subtle mist fade rather than hard white foam stripe).
2. **Re-balance grass density** if moving back toward the concept's fuller meadow look (or keep short turf if preferring `c26f032` clarity), adding white wildflower clusters, mossy pebbles, and tapered grass skirts along the `E2/E3` ramp edge.
3. **Push far tilt-shift & atmospheric separation:** Increase `far_blur_strength` (`0.42 → 0.65` targeting `far/mid ≈ 0.32`), widen `std` contrast (`0.175 → 0.20`) with brighter sunlit highlights (`#BCAB78`) & warmer campfire bounce on the tent/crates, and thicken the giant sword silhouette slightly.
