# Art Target Specification — Titan's Rest (`scenes/main.tscn`)

**Reference Concept:** `docs/concepts/titan.png` (`1344 × 756`, 16:9 HD-2D diorama aesthetic)  
**Target Renderer:** Godot 4.8 Forward+ (`1920 × 1080`)  
**Pass 1 Scope:** Lighting, color, atmosphere, sky/sea backdrop, post-processing, and camera framing (terrain heightmap and object layout remain unchanged in this pass).

---

## 1. Camera Angle, Framing & Horizon Height

| Parameter | Concept Measurement (`docs/concepts/titan.png`) | Current Baseline (`main.tscn`) | Pass 1 Target |
|---|---|---|---|
| **Horizon height** | **3.5% – 4.5% from top** (`y ≈ 26–32 px / 756 px`) | Not visible (clipped far above frame) | **4.5% – 7.0% from top** (sky strip + distant sea horizon clearly visible) |
| **Vertical FOV** | Moderate telephoto diorama feel (~36°–40°) | `30.0°` | **36° – 40°** (`@export`) |
| **Camera pitch** | Shallow elevated diorama (~`-17°` to `-20°`) | `-35.0°` (too steep top-down) | **`-17.5°` to `-19.5°`** (`@export`), keeping horizon in top ~5–7% |
| **Knight screen height** | **~9.5% – 10.5% of frame height** (`y = 60%..70%`, ~1/10 screen) | ~15.5% of frame height (too close) | **~9.5% – 10.5% (~1/10)** (`~105–112 px` at 1080p) |
| **Knight screen position** | Center horizontally (`x ≈ 49–51%`), lower-third (`y ≈ 61–70%`) | Right-of-center (`x ≈ 75%`), lower-mid | Center to slight right-of-center (`x ≈ 50–55%`), lower-third (`y ≈ 60–71%`) |
| **Composition planes** | 1) Out-of-focus foreground cliff lip (78–100%)<br>2) Sharp camp, knight & golden S-curve path (48–76%)<br>3) Titan head, pillars & giant sword on mid terraces (15–52%)<br>4) Upper hill ruins + open misty sea + luminous sky (0–28%) | Only camp, knight, lower cliff, and bottom half of Titan head visible | Full 4-plane depth stack: foreground cliff lip → camp & knight → Titan head + giant sword → upper plateau + glittering sea + pale sky horizon |
| **Legacy camera toggle** | — | Single mode | Press **`C`** to toggle smoothly/instantly between new diorama camera and original `-35°` close camera |

### Geometric Constraint Verification
For a perspective camera with vertical FOV $\theta$ and pitch $-\phi$ ($\phi > 0$ looking down), the horizon (elevation $0^\circ$) projects to top-down normalized screen height:
$$h_{\text{horizon}} = \frac{1}{2}\left(1 - \frac{\tan \phi}{\tan(\theta / 2)}\right)$$
With $\theta = 38^\circ$ ($\tan 19^\circ = 0.3443$) and $\phi = 17.2^\circ$ ($\tan 17.2^\circ = 0.3096$), $h_{\text{horizon}} \approx 0.050$ (5.0% from top).  
With visible knight sprite height $H_k = 54\text{ px} \times 0.03125 = 1.6875\text{ m}$, placing the camera at distance $D \approx 24.5\text{ m}$ yields screen fraction $H_k / (2 D \tan 19^\circ) \approx 0.100$ (exact 1/10 screen height).

---

## 2. Sun Direction, Light Quality & Shadow Color

### Sun Direction (Key Light)
- **Direction in concept:** Low-angle golden sun from **upper-left / slightly behind** (azimuth ~WNW, shining from `(-X, +Y, -Z)` toward `(+X, -Y, +Z)`).
  - Visual evidence: Knight casts a crisp-edged soft shadow extending to the **right and slightly forward (`+X, +Z`)** (~4.4% frame width). Left faces of pillars, giant sword, tent, crates, trees, and Titan brow catch warm golden highlights; right faces fall into rich warm-umber shadow.
  - Sky brightness peak and sea specular glitter path sit at **upper center-left (`x ≈ 35%–52%`)**, with soft diagonal volumetric sunbeams drifting from upper-left toward lower-right.
- **Target Godot `DirectionalLight3D` orientation:**
  - Elevation (pitch): **`-24°` to `-28°`** (low dramatic late-morning / golden-afternoon angle, producing long grounded shadows without grazing artifacts).
  - Yaw: **`-112°` to `-125°`** (so light vector points toward `+X, -Y, +Z`, casting shadows right and slightly forward — fixing the baseline light which was shining from the wrong/opposite side).
- **Sun color:** Warm golden-ivory **`#FFE0A3`** (`Color(1.0, 0.88, 0.64)`), high energy (**`2.4 – 3.0`** before filmic compression) so sunlit dirt path and olive grass reach luminance `0.55–0.72` while preserving highlight rolloff.
- **Shadow quality:** Soft, detailed PCF shadows (`directional_shadow_mode = PSSM 4 Splits`, tight `directional_shadow_max_distance = 55–65 m`, `shadow_blur = 1.8–2.4`, low bias to prevent peter-panning on sprites/crates while avoiding acne).

### Ambient, Bounce & Shadow Color
- **Concept shadow color:** Warm dark espresso-olive **`#1E1809`** (global bottom 20% luma mean: `L = 0.096`, `Lab a = +0.5, b = +9.7`). Cast shadow on sunlit dirt path reads as rich warm umber **`#432C12`** (`L = 0.183`).
- **Baseline problem:** Baseline used cold indigo ambient (`Color(0.24, 0.28, 0.74)`), turning shadows icy purple-navy (`#252124` / `#0E0F18`, `Lab b = -1.0`).
- **Target ambient & GI:**
  - Warm-neutral sky-contributed ambient (`ambient_light_source = SKY` or warm-neutral `#B8AE94`, moderate energy `0.38–0.55`) so shadows never turn blue/violet and retain deep dark contrast (`p05 ≈ 0.05`).
  - **SSAO** enabled with medium-tight radius (`0.9–1.4 m`) and strong crevice darkening to replicate the concept's crisp grounding under cliffs, crates, pillars, and grass lips.
  - **SSIL** enabled (radius `4–6 m`, intensity `0.8–1.2`) to bounce warm golden ochre light from the path and sunlit grass into shadow faces.
  - **SDFGI** tested for natural sky/ground warm fill and crevice bounce (keep if it improves warmth & shadow depth without washing out darks or causing specular artifacts).
- **Campfire secondary light:** Localized warm amber-orange glow (`#FF9B3D`), tight radius (`~4.0 m`) casting flickering firelight onto the tent flap, crates, and left edge of the knight without tinting the whole hillside red.
- **Drifting cloud shadows:** Subtle large-scale slowly moving shadow modulation (projector / light cookie or world-space terrain & prop shadow attenuation) creating gentle sunlight-and-shade patches across the hills like the concept's shadowed left slope vs sunlit central path.
- **Warm rim light on knight:** Subtle directional rim highlight (`#FFE6B5`) on the knight's sunlit left/top edge while keeping silver hair (`#D8CFC2`) and charcoal armor (`#3E3834`) natural and un-tinted by heavy yellow color casts.

---

## 3. Atmospheric Haze, Volumetric Fog & God Rays

The concept exhibits **3 distinct atmospheric depth layers**:
1. **Near/Midground (`0 – 28 m`, camp, knight, Titan head):** Crystal-clear warm air, rich saturation (`sat ≈ 0.65–0.79`), deep dark shadows (`#1B1709`), zero milky wash.
2. **Upper Plateau & Mid-Sea (`28 – 55 m`, giant sword, ruins, far trees):** Soft golden-sage aerial haze lifting darks toward `#4D5444`–`#6D7060` and reducing local contrast gently.
3. **Horizon, Far Sea & Distant Coasts (`55 m+`):** Pale misty silver-cream haze (`#A5AA9F` → `#C8CEC6` → `#DEE1E1`) seamlessly blending sea into sky, with **soft diagonal golden-ivory god rays** (`#D6CCA8` / `#F2EAD2`) streaming from the upper-left sun through the misty air above the sea and left cliffs.

### Implementation Target
- **Volumetric Fog** (`volumetric_fog_enabled = true`): low density (`0.008–0.018`), high forward scattering anisotropy (`0.65–0.78`) aligned with the low sun for natural soft god rays, warm pale-gold albedo (`#EDE3C8`), plus `FogVolume` sunbeam accent / upper-left haze if needed to accentuate the gentle diagonal shafts without obscuring foreground clarity.
- **Depth Fog** (`fog_mode = DEPTH`): starts far behind the Titan head (`fog_depth_begin ≈ 34–42 m`, `fog_depth_end ≈ 140–220 m`) with warm pale sage-ivory tint (`#C2C6BA`) and `fog_aerial_perspective ≈ 0.65–0.80` so the far sea smoothly dissolves into the luminous horizon sky.

---

## 4. Tone Mapping, Color Grading (3D LUT), Bloom & Vignette

- **Tonemap:** **Filmic** (`tonemap_mode = 2`, `tonemap_exposure ≈ 1.05–1.20`, `tonemap_white ≈ 6.0–8.0`) for creamy highlight rolloff in sky/sea glitter/campfire while preserving rich midtone gold saturation and deep shadow toe.
- **Custom 3D Color Grading LUT:** A `32×32×32` (or Godot 3D `ImageTexture3D` / 2D strip) LUT generated mathematically from the concept's tonal curve and color harmony:
  - **Shadows (`L < 0.25`):** Warm dark espresso-umber shift (reduces cold blue/magenta cast, anchors black toe near `L = 0.04–0.06`).
  - **Midtones (`0.25 < L < 0.72`):** Warm golden-olive shift (pulls cool emerald greens gently toward sunlit olive-gold and warms neutral browns toward golden ochre, while keeping neutral grays/silvers natural).
  - **Highlights (`L > 0.72`):** Soft warm-ivory cream (`#EDE8D8`) with gentle cool-mist preservation in high-luminance low-saturation sky/sea.
- **Bloom (Restrained):** `glow_enabled = true`, soft/screen blend, high threshold (`hdr_threshold = 1.05–1.25`), subtle `glow_bloom = 0.06–0.12`, low `glow_intensity = 0.25–0.40`. Only the **campfire core**, **sea sun-glitter**, and **bright upper-left sky horizon haze** softly bloom — never turning sunlit grass or the knight's hair into neon.
- **Vignette:** Soft, warm dark-sepia edge darkening (`#141008`, `intensity ≈ 0.38–0.48`, wide `radius ≈ 0.80–0.88`, `softness ≈ 0.45–0.55`) framing the diorama corners cleanly like the concept's dark lower corners.

---

## 5. Depth of Field (Screen-Space Tilt-Shift)

Measured Laplacian edge sharpness (`tools/compare.py`, std × 100 at 960×540):
- **Concept:** Top/Far (`0–14%`) = **`5.13`**, Mid/Sharp (`44–72%`) = **`16.19`**, Bottom/Near (`84–100%`) = **`5.91`**
  - Ratios: `far/mid = 0.32`, `near/mid = 0.37` (strong miniature diorama tilt-shift softness on BOTH foreground bottom ~18% and far background top ~24%, with razor-sharp center band across knight, campfire, path, and Titan head!).
- **Baseline:** Top = `7.88`, Mid = `10.26`, Bot = `5.22` (`far/mid = 0.77`, far background barely blurred; mid was also slightly softened by Godot's near-DOF overlapping the midground).
- **Target:** Dedicated **screen-space tilt-shift post-process shader** (combined cleanly with vignette on a full-screen `CanvasLayer` using `hint_screen_texture` + optional depth assist):
  - Sharp focus band centered around **`y = 0.56–0.62`** (knight, campfire, tent, Titan head, mid path) with half-width `~0.20–0.24` completely untouched (**zero blur in sharp band** so pixel art stays razor crisp!).
  - Smooth progressive multi-tap disc/bokeh blur ramping up toward the **bottom edge (`y = 0.80 → 1.00`)** (soft foreground cliff/grass) and **top edge (`y = 0.28 → 0.00`)** (soft upper plateau, distant sea, misty horizon).
  - Disable competing `CameraAttributesPractical` blur that was softening the midground, letting the precision tilt-shift shader own the focal band cleanly.

---

## 6. Concept Color Palette (Measured Hex Values)

### Dominant Clusters (K-Means, Whole Frame)
| Rank | Swatch Hex | Area Share | Role in Scene |
|---:|---|---:|---|
| 1 | **`#433815`** | 22.3% | Shaded olive grass & shadowed mid-slope foliage |
| 2 | **`#685A28`** | 19.1% | Mid-lit olive grass & grassy terrace tops |
| 3 | **`#1B1709`** | 17.6% | Deep cliff crevices, cast shadows, dark tree canopies & corners |
| 4 | **`#978133`** | 11.5% | Sun-drenched golden-olive grass & sunlit cliff upper rims |
| 5 | **`#7D7861`** | 11.3% | Sunlit ancient stone (Titan head, pillars, ruins) & mid-sea slate |
| 6 | **`#BDA15C`** | 10.5% | Sunlit sandy-gold dirt path & sunlit tent canvas |
| 7 | **`#B4AD95`** | 4.9% | Horizon haze, sunlit sea shimmer, misty distant headland |
| 8 | **`#DAD9D0`** | 2.8% | Luminous upper-left sky haze, sun-glitter highlights & god-ray core |

### Material & Zone Reference Swatches
| Zone / Surface | Shadow / Dark | Midtone | Sunlit Highlight |
|---|---|---|---|
| **Sky & Horizon Haze** | `#8C9692` (cloud shadow) | `#BCC5C9` (pale mist sky) | `#DEE1E1` – `#F4F3F6` (sun haze peak) |
| **Ocean / Sea** | `#4D5444` (right/far slate-sage) | `#6D7060` (mid coastal slate) | `#A5AA9F` – `#D1D0C7` (glitter & horizon mist) |
| **God-Ray Veil** | — | `#70674C` (warm left mist) | `#D6CCA8` (diagonal sun shaft) |
| **Grass (Sunlit → Shaded)** | `#21220D` / `#413612` | `#685A28` | `#978133` – `#B8A042` |
| **Dirt Path** | `#432C12` (cast shadow) | `#978043` | `#B89A4E` – `#E2BB6D` |
| **Cliff Rock / Earth** | `#130A03` (underhang crevice) | `#60491E` | `#948124` – `#B39F3C` |
| **Ancient Stone (Titan / Pillars / Ruins)** | `#37331F` | `#7D7861` / `#887E5C` | `#C1B17F` – `#DDCFAD` |
| **Tree Canopies** | `#0F1205` – `#21220D` | `#4E5124` | `#8C934C` (warm sunlit crown edge) |
| **Campfire** | `#6D3915` (warm bounce) | `#C39055` | `#FEDB9C` (flame core) |
| **Knight Sprite (Natural Colors)** | `#291A0F` (armor shadow) | `#5A493C` (charcoal cloak/steel) | `#D6CEC4` – `#E2C7B4` (silver hair + warm rim) |

---

## 7. Global Luminance & Quantitative Targets

| Metric | Concept Target | Baseline (`round_00`) | Target Tolerance |
|---|---:|---:|---|
| **Global Luma Mean** | `0.365` | `0.268` (`-0.097`) | `0.33 – 0.40` |
| **Global Luma Std (Contrast)** | `0.207` | `0.114` (`-0.093`) | `0.17 – 0.23` |
| **Black Level (`p05`)** | `0.053` | `0.072` | `0.03 – 0.07` |
| **Highlight Level (`p95`)** | `0.719` | `0.482` | `0.64 – 0.78` |
| **Warmth (`R - B`)** | `+0.205` | `+0.072` | `+0.15 – +0.23` |
| **Saturation Mean** | `0.561` | `0.407` | `0.48 – 0.60` |
| **Sky/Horizon Band Luma (0–16%)** | `0.498` | `0.308` | `0.44 – 0.58` |
| **Shadows Tone (`Lab b`)** | `+9.7` (warm umber) | `-1.0` (cold purple) | `+4.0` to `+12.0` |
| **Tilt-Shift `far/mid` & `near/mid`** | `0.32` / `0.37` | `0.77` / `0.51` | `< 0.48` / `< 0.52` |
