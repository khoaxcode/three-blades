# Asset Requests — Titan's Rest (`scenes/main.tscn`)

Pass 1 locked in camera framing, lighting, color grading (3D LUT), atmospheric haze/god rays, sea glitter, tilt-shift depth of field, and anti-shimmering **without modifying terrain layout or existing objects**.

To close the remaining visual gap against `docs/concepts/titan.png` in **Pass 2 (Assets & Set Dressing)**, the following assets are still missing or require higher-detail replacements. All prompts are calibrated to the project's **HD-2D pixel-art diorama style** (`32 px/m`, Octopath Traveler-inspired crisp pixel art, warm sunlit golden-olive & weathered ancient stone palette, neutral top-left lighting so Godot's 3D lighting and shadows shade them cleanly).

---

## Style Anchor (Keep Consistent Across Every Generation)
- **Art style:** Crisp high-detail 16-bit/32-bit HD-2D pixel art (Octopath Traveler / Triangle Strategy aesthetic), clean pixel clusters, zero blur, zero anti-aliased fuzzy edges on silhouettes.
- **Background (for sprites/props):** Solid flat `#FF00FF` magenta or pure transparent background, zero drop shadows baked beneath the object (Godot casts real 3D shadows).
- **Palette harmony:** Weathered mossy stone (`#7D7861`, `#C1B17F`, `#37331F`), warm golden-olive foliage (`#685A28`, `#433815`, `#978133`, `#1B1709`), warm sandy earth (`#BDA15C`, `#978043`), warm canvas/wood (`#D4C095`, `#7A512A`).

---

## 1. Upper-Hill Temple Ruins (Major Missing Centerpiece)

### 1.1 Main Ruined Temple Arches
- **File name:** `assets/sprites/prop_ruins_arch_main.png`
- **Pixel size:** `384 x 320` px (`12.0 m × 10.0 m` at 32 px/m)
- **Where it goes:** Upper tier-3 plateau (top-center behind the stone stairs, matching the concept's monumental ruined sanctuary)
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of ancient weathered stone temple ruins with two tall Romanesque stone arches, cracked masonry blocks, broken upper pediment, and patches of olive-green moss growing on ledges, Octopath Traveler style crisp pixel art, straight front-facing orthographic 2.5D view, sunlit weathered limestone palette (#C1B17F highlights, #7D7861 midtone stone, #37331F crevices, #5A6228 moss), subtle warm light from upper-left, no ground shadow, isolated on a pure transparent background, sharp pixel edges, no anti-aliasing

### 1.2 Broken Fluted Temple Columns Cluster
- **File name:** `assets/sprites/prop_ruins_columns_broken.png`
- **Pixel size:** `320 x 256` px (`10.0 m × 8.0 m` at 32 px/m)
- **Where it goes:** Right half of the upper tier-3 plateau beside `prop_ruins_arch_main.png`
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a cluster of five ancient ruined fluted stone temple columns at varying broken heights, crumbling carved capitals, scattered mossy stone drums at the base, Octopath Traveler style detailed pixel art, front-facing 2.5D view, weathered warm grey-tan limestone (#B8AD8E, #7D7861, #37331F) with subtle olive moss (#565E24), subtle lighting from upper-left, no cast ground shadow, isolated on pure transparent background, crisp pixel edges

### 1.3 Ancient Stone Temple Staircase Texture
- **File name:** `assets/textures/stone_stairs.png`
- **Pixel size:** `128 x 128` px (seamless tileable)
- **Where it goes:** Upper ramp leading to the temple ruins plateau (replacing dirt/cliff steps with carved ancient stone stairs)
- **Image-generation prompt:**
  > Seamless tileable HD-2D pixel art texture of weathered ancient carved stone stair steps, chipped horizontal limestone slabs with fine cracks and tiny tufts of olive-green moss in crevices, Octopath Traveler style crisp 32-bit pixel art, top-down/front-tilted orthographic texture, warm muted stone palette (#9E9578, #7D7861, #4A442E, #5C6126 moss), even diffuse lighting with no directional cast shadow, perfectly tileable

---

## 2. Titan Courtyard Monoliths, Rubble & Giant Sword Upgrade

### 2.1 Tall Standing Weathered Stone Monolith (Left of Titan)
- **File name:** `assets/sprites/prop_obelisk_tall.png`
- **Pixel size:** `96 x 224` px (`3.0 m × 7.0 m`)
- **Where it goes:** Flanking the left side of the fallen Titan Head (replaces flat low-poly fallen pillar look with vertical standing monoliths seen in concept)
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a tall thick ancient rectangular carved stone monolith pillar leaning slightly left, deeply weathered cracked limestone with moss near the base and subtle ancient grooves, Octopath Traveler style crisp pixel art, front-facing 2.5D view, warm weathered grey-beige stone (#CFC4A2 highlights, #857D62 midtone, #3B3624 shadow), gentle warm light from upper-left, no ground shadow, isolated on pure transparent background, sharp pixel edges

### 2.2 Medium Cracked Stone Pillar (Right & Rear of Titan)
- **File name:** `assets/sprites/prop_obelisk_medium.png`
- **Pixel size:** `80 x 192` px (`2.5 m × 6.0 m`)
- **Where it goes:** Standing behind-left and right of the Titan Head (2–3 instances with horizontal flip/scale variance)
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a medium-height ancient broken square stone pillar tilted slightly right, chipped beveled edges, vertical fissure cracks, olive moss clinging to crevices, Octopath Traveler style high-detail pixel art, front-facing 2.5D view, weathered warm limestone (#C5B997, #7F785E, #383322), gentle light from upper-left, no ground shadow, pure transparent background, crisp pixel edges

### 2.3 Ancient Carved Stone Rubble & Broken Blocks
- **File name:** `assets/sprites/prop_stone_rubble_cluster.png`
- **Pixel size:** `192 x 96` px (`6.0 m × 3.0 m` sprite sheet of 3–4 separate rubble stones)
- **Where it goes:** Scattered around the base of the Titan Head, monoliths, and roadside grass
- **Image-generation prompt:**
  > HD-2D pixel art game sprite sheet of four separate weathered ancient carved stone rubble blocks and angular ruin chunks with olive moss on top edges, arranged horizontally with generous spacing, Octopath Traveler style crisp pixel art, front-facing 2.5D view, warm grey-ochre stone palette (#C2B694, #7D7861, #3A3524), gentle lighting from upper-left, no cast shadows, isolated on pure transparent background, sharp pixel edges

### 2.4 Monumental Ancient Giant Sword (High-Detail Pixel Sprite / Relief Upgrade)
- **File name:** `assets/sprites/prop_giant_sword.png`
- **Pixel size:** `160 x 384` px (`5.0 m × 12.0 m`)
- **Where it goes:** Replacing or augmenting `giant_sword.obj` on the cliff behind-left of the Titan Head so its silhouette towers dramatically above the Titan and against the coastal sky
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a colossal ancient stone-and-weathered-iron greatsword planted vertically into the earth at a slight 12-degree tilt to the left, ornate carved crossguard, heavy pommel, weathered fuller groove down the broad blade, chips cracks and faint olive moss patches, Octopath Traveler style high-detail pixel art, front-facing 2.5D view, weathered grey-beige stone metal palette (#C4BBA0, #7E7967, #3E3A2D), light from upper-left, no ground shadow, isolated on pure transparent background, crisp pixel edges

---

## 3. Traveler's Camp Upgrades

### 3.1 Draped Medieval Canvas Traveler Tent
- **File name:** `assets/sprites/prop_camp_tent.png`
- **Pixel size:** `256 x 192` px (`8.0 m × 6.0 m` canvas, tent ~`3.2 m` wide)
- **Where it goes:** Replacing the rigid low-poly `tent.obj` at camp left of the campfire
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a weathered medieval canvas A-frame traveler tent with natural draped cloth folds, tied guy ropes, wooden support poles sticking slightly out the peak, and a dark shadowed open tent flap facing slightly right, Octopath Traveler style detailed pixel art, 3/4 front 2.5D view, warm cream-tan burlap canvas (#DECAA0 sunlit left, #A68E64 mid, #4A3820 deep fold shadows), warm light from upper-left, no ground shadow, pure transparent background, crisp pixel edges

### 3.2 Camp Wicker Basket & Supply Sack
- **File name:** `assets/sprites/prop_camp_basket.png`
- **Pixel size:** `64 x 64` px (`2.0 m × 2.0 m` canvas, prop ~`0.8 m`)
- **Where it goes:** Next to the camp barrel and crates in front of the tent
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a woven medieval wicker supply basket with handles next to a small tied burlap travel sack, Octopath Traveler style crisp pixel art, front-facing 2.5D view, warm golden-brown reed and tan cloth (#C99D5B, #8B6030, #3A2410), warm light from upper-left, no ground shadow, pure transparent background, crisp pixel edges

### 3.3 Small Wooden Camp Supply Chest
- **File name:** `assets/sprites/prop_camp_chest.png`
- **Pixel size:** `64 x 64` px (`2.0 m × 2.0 m` canvas, prop ~`0.8 m`)
- **Where it goes:** Just behind/right of the campfire (visible between campfire and tent edge in concept)
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a sturdy small medieval wooden travel crate-chest bound with dark iron bands, Octopath Traveler style crisp pixel art, slight 3/4 front 2.5D view, warm aged oak palette (#B07D42, #7A4F24, #2D1B0C), warm light from upper-left, no ground shadow, pure transparent background, crisp pixel edges

### 3.4 Detailed Campfire Stone Ring & Glowing Logs
- **File name:** `assets/sprites/prop_campfire_ring.png`
- **Pixel size:** `96 x 64` px (`3.0 m × 2.0 m` canvas, ring ~`1.2 m`)
- **Where it goes:** Campfire base replacing blocky `BoxMesh` fire stones & cylinder logs (Godot particles remain on top)
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a medieval campfire ring made of rounded mossy grey fieldstones surrounding crossed charred firewood logs with glowing orange-gold embers at the center, Octopath Traveler style crisp pixel art, 2.5D slightly elevated top-front view, warm stone and ember palette (#9B927D, #524B3E, #3A2312, #FF9C30 embers), no outer ground shadow, pure transparent background, sharp pixel edges

---

## 4. Stylized Coastal Trees & Dense Meadow Vegetation

### 4.1 Lush Rounded Coastal Oak Tree (Dark Olive)
- **File name:** `assets/sprites/prop_tree_coastal_round.png`
- **Pixel size:** `192 x 224` px (`6.0 m × 7.0 m`)
- **Where it goes:** Left slope (`Tree1`), right mid-hill (`Tree3`, `Tree4`) — matches the concept's dense sculptural dome-like pixel foliage trees
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a lush stylized fantasy oak tree with a thick dark bark trunk and a dense sculpted dome canopy made of rich rounded pixel leaf clusters, deep dark olive-green shadows (#121606, #272E0E) and warm sunlit olive-chartreuse upper-left leaf highlights (#7E8838, #9CA64A), Octopath Traveler style high-detail pixel art, front-facing 2.5D view, no ground shadow, isolated on pure transparent background, crisp pixel edges

### 4.2 Airy Sunlit Coastal Tree (Gnarled Wide Crown)
- **File name:** `assets/sprites/prop_tree_coastal_airy.png`
- **Pixel size:** `224 x 224` px (`7.0 m × 7.0 m`)
- **Where it goes:** Far-left background (`Tree2`) and lower-right foreground (`Tree5`) — matches the concept's looser, glowing-edged sunlit trees
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a gnarled coastal deciduous tree with visible dark brown branches and airy organic clusters of olive leaves catching bright warm golden-yellow sunlight on the left branches (#B8BD58, #7A8232, #25290C, #3A2410 bark), Octopath Traveler style detailed pixel art, front-facing 2.5D view, no ground shadow, isolated on pure transparent background, sharp pixel edges

### 4.3 Dense Multi-Layered Coastal Bush
- **File name:** `assets/sprites/prop_bush_lush.png`
- **Pixel size:** `96 x 80` px (`3.0 m × 2.5 m` canvas, bush ~`1.4 m`)
- **Where it goes:** Replacing `prop_bush.png` near camp, lower-right cliff, and upper ruins edges
- **Image-generation prompt:**
  > HD-2D pixel art game sprite of a lush rounded wild hedgerow bush with layered pixel leaf clusters, sunlit warm yellow-olive crown (#8D963C, #586122) transitioning to deep dark foliage shadow at the base (#141806), Octopath Traveler style crisp pixel art, front-facing 2.5D view, no ground shadow, isolated on pure transparent background, sharp pixel edges

### 4.4 Tall Golden-Olive Meadow Grass & Tiny White Wildflower Sheet
- **File name:** `assets/sprites/prop_grass_meadow_sheet.png`
- **Pixel size:** `128 x 64` px (4 variants × `32 x 64` px)
- **Where it goes:** Dense terrace-top grass scatter (`GrassMultiMesh` / `CliffTufts`) for the concept's rich vertical wild-grass carpet
- **Image-generation prompt:**
  > HD-2D pixel art game sprite sheet of four distinct wild coastal meadow grass blade tufts arranged side by side, two plain golden-olive tall grass tufts and two with tiny delicate white wildflower dots, warm sunlit olive palette (#978133, #685A28, #433815, #E8E6D8 flowers), Octopath Traveler style crisp pixel art, front-facing 2.5D view, isolated on pure transparent background, sharp pixel edges

---

## 5. Native Concept-Matched Terrain Textures (Replacing Heavy Shader Tinting)

### 5.1 Warm Sandy-Gold Dirt Path Texture
- **File name:** `assets/textures/path_golden_sand.png`
- **Pixel size:** `128 x 128` px (seamless tileable)
- **Where it goes:** `scenes/terrain_material.tres` (`path_tex`), replacing dark muddy `path.png` (`#615341`)
- **Image-generation prompt:**
  > Seamless tileable HD-2D pixel art top-down ground texture of a sun-baked golden sandy dirt road with fine compacted grit, subtle scattered tiny tan pebbles, and gentle tonal patches, warm ochre-sand palette (#BDA15C, #9E8342, #D4B46A, #7D642B), Octopath Traveler style 32-bit pixel art, flat even diffuse lighting with no directional shadows, perfectly seamless tile

### 5.2 Sun-Drenched Coastal Olive Grass Texture
- **File name:** `assets/textures/grass_coastal_olive.png`
- **Pixel size:** `128 x 128` px (seamless tileable)
- **Where it goes:** `scenes/terrain_material.tres` (`grass_tex`), replacing cool emerald `grass.png` (`#4B7429`)
- **Image-generation prompt:**
  > Seamless tileable HD-2D pixel art top-down ground texture of lush coastal meadow grass in warm golden-olive and earthy moss-green tones (#685A28, #8A762F, #4A4018, #352E10), painterly pixel tufts with tiny warm soil flecks, Octopath Traveler style 32-bit pixel art, flat even diffuse lighting with no cast shadows, perfectly seamless tile

### 5.3 Stratified Earth & Craggy Cliff Wall Texture
- **File name:** `assets/textures/cliff_stratified_earth.png`
- **Pixel size:** `128 x 128` px (seamless tileable)
- **Where it goes:** `scenes/terrain_material.tres` (`cliff_tex`), matching the concept's warm ochre-umber stratified cliffs with dark crevices
- **Image-generation prompt:**
  > Seamless tileable HD-2D pixel art texture of rugged layered coastal dirt-and-rock cliff wall, horizontal warm ochre earth strata (#8A6C2E, #60491E) with deep dark espresso crevices (#1B1408) and embedded weathered grey rock nodules and fine hanging root strands, Octopath Traveler style 32-bit pixel art, front-facing orthographic wall texture, even lighting, perfectly seamless tile

---

## 6. Distant Coastal Backdrop & Foreground Framing Props

### 6.1 Misty Distant Terraced Coastal Headland (Far Left Bay)
- **File name:** `assets/sprites/bg_coastal_cliff_left.png`
- **Pixel size:** `512 x 256` px (distant background card)
- **Where it goes:** Placed in the far-left sea bay (`x ≈ -45, z ≈ -45`) to recreate the concept's misty terraced sea cliffs and tiny cove curving away on the left horizon
- **Image-generation prompt:**
  > HD-2D painterly pixel art distant background sprite of tiered coastal rocky cliffs and a small sandy cove receding into soft atmospheric sea mist, muted desaturated warm olive-brown cliffs (#6E6548, #534D36) and misty sage-green hilltops (#5D634A) with faint sea foam at the base, soft coastal haze aesthetic matching Octopath Traveler distant vistas, left-anchored silhouette fading smoothly on right edge, pure transparent background

### 6.2 Misty Distant Horizon Peninsula (Far Right)
- **File name:** `assets/sprites/bg_distant_island_right.png`
- **Pixel size:** `384 x 160` px (distant background card)
- **Where it goes:** Far-right horizon (`x ≈ +55, z ≈ -65`) matching the concept's soft hazy coastal headland at top-right
- **Image-generation prompt:**
  > HD-2D painterly pixel art distant background sprite of a low hazy coastal headland peninsula rising gently from the sea horizon, muted misty olive-slate tones (#5B614C, #787E6B) veiled in pale coastal atmosphere, soft horizontal base, Octopath Traveler background layer style, pure transparent background

### 6.3 Foreground Mossy Framing Boulders
- **File name:** `assets/sprites/prop_foreground_boulders.png`
- **Pixel size:** `192 x 128` px (`6.0 m × 4.0 m` sheet of 2 chunky boulders)
- **Where it goes:** Placed along the very bottom foreground cliff lip (`z ≈ 15–17`) so they catch soft tilt-shift bokeh framing like the concept's lower-left foreground rocks
- **Image-generation prompt:**
  > HD-2D pixel art game sprite sheet of two chunky weathered grey cliff boulders with patches of dark olive moss on top, arranged side by side, Octopath Traveler style detailed pixel art, front-facing 2.5D view, weathered stone palette (#8A8570, #555243, #232118), light from upper-left, no ground shadow, pure transparent background, crisp pixel edges

---

## Summary Priority Order for Pass 2
1. **Highest visual impact (Landmark silhouettes):** `prop_ruins_arch_main.png`, `prop_ruins_columns_broken.png`, `prop_giant_sword.png`, `prop_obelisk_tall.png`, `prop_obelisk_medium.png`, `bg_coastal_cliff_left.png`
2. **High mid-ground impact (Camp & Trees):** `prop_camp_tent.png`, `prop_tree_coastal_round.png`, `prop_tree_coastal_airy.png`, `prop_grass_meadow_sheet.png`, `prop_stone_rubble_cluster.png`
3. **Native surface polish:** `path_golden_sand.png`, `grass_coastal_olive.png`, `cliff_stratified_earth.png`, `stone_stairs.png`
4. **Final set-dressing accents:** `prop_camp_basket.png`, `prop_camp_chest.png`, `prop_campfire_ring.png`, `prop_bush_lush.png`, `bg_distant_island_right.png`, `prop_foreground_boulders.png`
