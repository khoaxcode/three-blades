"""Post-process raw HD-2D sprites and textures into unified 32 px/m game-ready assets.

Outputs ONLY new files in assets/sprites/ and assets/textures/ (does not overwrite
legacy market.tscn assets). Generates:
  - Dense round olive tree & airy sunlit olive tree (combined + 4 depth layers each)
  - Lush olive bush
  - 4 meadow grass & wildflower tufts sliced from grass_meadow_sheet.png
  - 9 seamless/clean 128x128 RGB textures
  - OpenGL tangent-space normal map for prop_titan_head.png
  - 2 crisp pixel-art particle sprites (smoke & flame)
"""

from __future__ import annotations

from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

SPRITES_RAW = Path("assets/sprites/raw")
SPRITES_OUT = Path("assets/sprites")
TEXTURES_RAW = Path("assets/textures/raw")
TEXTURES_OUT = Path("assets/textures")


# ---------------------------------------------------------------------------
# Helpers: Magenta keying, connected components, downscaling, padding
# ---------------------------------------------------------------------------

def remove_magenta(img: Image.Image) -> Image.Image:
    """Remove #FF00FF background with 2-pass pink-fringe cleanup & safe despill."""
    rgba = np.array(img.convert("RGBA"), dtype=np.int16)
    r = rgba[:, :, 0]
    g = rgba[:, :, 1]
    b = rgba[:, :, 2]

    # Pass 1: strong magenta background key (safe: foliage/bark/flowers have zero magenta)
    mag_excess = np.minimum(r, b) - g
    bg_mask = (mag_excess > 30) & (r > 55) & (b > 55)
    # Also catch dark magenta-purple fringe pixels heavily tinted toward #FF00FF
    bg_mask |= (mag_excess > 24) & (np.minimum(r, b) > 36)
    rgba[bg_mask, 3] = 0

    # Passes 2 & 3: border pixel cleanup (8-neighbor touching transparent)
    for clear_thresh in (12, 10):
        alpha = rgba[:, :, 3]
        trans = alpha == 0
        # 8-neighbor dilation of transparent mask
        padded = np.pad(trans, 1, mode="constant", constant_values=True)
        touches_bg = (
            padded[:-2, :-2] | padded[:-2, 1:-1] | padded[:-2, 2:]
            | padded[1:-1, :-2] | padded[1:-1, 2:]
            | padded[2:, :-2] | padded[2:, 1:-1] | padded[2:, 2:]
        )
        border = (~trans) & touches_bg
        r = rgba[:, :, 0]
        g = rgba[:, :, 1]
        b = rgba[:, :, 2]
        mag_excess = np.minimum(r, b) - g

        to_clear = border & (mag_excess > clear_thresh)
        rgba[to_clear, 3] = 0

        to_despill = border & (~to_clear) & (mag_excess > 2)
        cap = g[to_despill] + 2
        rgba[to_despill, 0] = np.minimum(r[to_despill], cap)
        rgba[to_despill, 2] = np.minimum(b[to_despill], cap)

    # Final global gentle despill on any surviving interior pink/magenta AA pixels
    alive = rgba[:, :, 3] > 0
    r = rgba[:, :, 0]
    g = rgba[:, :, 1]
    b = rgba[:, :, 2]
    mag_excess = np.minimum(r, b) - g
    spill = alive & (mag_excess > 3)
    cap = g[spill] + 3
    rgba[spill, 0] = np.minimum(r[spill], cap)
    rgba[spill, 2] = np.minimum(b[spill], cap)

    # Zero RGB on fully transparent pixels
    rgba[rgba[:, :, 3] == 0] = 0
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8), mode="RGBA")


def find_components(alpha: np.ndarray) -> list[tuple[tuple[int, int, int, int], list[tuple[int, int]]]]:
    """Return 8-connected foreground components as (bbox, pixel_list), sorted largest first."""
    h, w = alpha.shape
    fg = alpha > 0
    visited = np.zeros((h, w), dtype=np.uint8)
    comps: list[tuple[tuple[int, int, int, int], list[tuple[int, int]]]] = []

    ys, xs = np.where(fg)
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if visited[sy, sx]:
            continue
        q: deque[tuple[int, int]] = deque([(sx, sy)])
        visited[sy, sx] = 1
        pts: list[tuple[int, int]] = []
        x0 = x1 = sx
        y0 = y1 = sy
        while q:
            cx, cy = q.popleft()
            pts.append((cx, cy))
            if cx < x0: x0 = cx
            if cx > x1: x1 = cx
            if cy < y0: y0 = cy
            if cy > y1: y1 = cy
            ym = max(0, cy - 1)
            yM = min(h, cy + 2)
            xm = max(0, cx - 1)
            xM = min(w, cx + 2)
            for ny in range(ym, yM):
                row_v = visited[ny]
                row_f = fg[ny]
                for nx in range(xm, xM):
                    if row_f[nx] and not row_v[nx]:
                        row_v[nx] = 1
                        q.append((nx, ny))
        comps.append(((x0, y0, x1 + 1, y1 + 1), pts))

    comps.sort(key=lambda item: len(item[1]), reverse=True)
    return comps


def keep_main_sprite(rgba: Image.Image, keep_near_pad: int = 32, min_island: int = 10) -> Image.Image:
    """Keep largest sprite body + nearby disconnected leaf tips; drop stray noise/watermarks."""
    arr = np.array(rgba)
    h, w, _ = arr.shape
    comps = find_components(arr[:, :, 3])
    if not comps:
        raise ValueError("No foreground pixels found after magenta removal")

    (mx0, my0, mx1, my1), main_pts = comps[0]
    kept_pts = list(main_pts)
    for (bx0, by0, bx1, by1), pts in comps[1:]:
        if len(pts) < min_island:
            continue
        cx = (bx0 + bx1) * 0.5
        cy = (by0 + by1) * 0.5
        # Drop any watermark corner dots
        if cx > w * 0.88 and cy > h * 0.84 and len(pts) < len(main_pts) * 0.05:
            continue
        if mx0 - keep_near_pad <= cx <= mx1 + keep_near_pad and my0 - keep_near_pad <= cy <= my1 + keep_near_pad:
            kept_pts.extend(pts)

    xs = [p[0] for p in kept_pts]
    ys = [p[1] for p in kept_pts]
    x0, y0, x1, y1 = min(xs), min(ys), max(xs) + 1, max(ys) + 1
    out = np.zeros((y1 - y0, x1 - x0, 4), dtype=np.uint8)
    for x, y in kept_pts:
        out[y - y0, x - x0] = arr[y, x]
    return Image.fromarray(out, mode="RGBA")


def slice_n_horizontal_props(rgba: Image.Image, count: int = 4, attach_pad: int = 32, min_island: int = 6) -> list[Image.Image]:
    """Slice `count` horizontal props by X-sorted connected components."""
    arr = np.array(rgba)
    h, w, _ = arr.shape
    comps = find_components(arr[:, :, 3])
    if len(comps) < count:
        raise ValueError(f"Expected at least {count} components, found {len(comps)}")

    mains = sorted(comps[:count], key=lambda item: (item[0][0] + item[0][2]) * 0.5)
    main_boxes = [m[0] for m in mains]
    groups: list[list[tuple[int, int]]] = [list(m[1]) for m in mains]

    for (bx0, by0, bx1, by1), pts in comps[count:]:
        if len(pts) < min_island:
            continue
        cx = (bx0 + bx1) * 0.5
        cy = (by0 + by1) * 0.5
        if cx > w * 0.90 and cy > h * 0.80:
            continue
        best_idx = -1
        best_dist = 1e9
        for i, (mx0, my0, mx1, my1) in enumerate(main_boxes):
            if mx0 - attach_pad <= cx <= mx1 + attach_pad and my0 - attach_pad <= cy <= my1 + attach_pad:
                mcx = (mx0 + mx1) * 0.5
                d = abs(cx - mcx)
                if d < best_dist:
                    best_dist = d
                    best_idx = i
        if best_idx >= 0:
            groups[best_idx].extend(pts)

    crops: list[Image.Image] = []
    for pts in groups:
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        x0, y0, x1, y1 = min(xs), min(ys), max(xs) + 1, max(ys) + 1
        out = np.zeros((y1 - y0, x1 - x0, 4), dtype=np.uint8)
        for x, y in pts:
            out[y - y0, x - x0] = arr[y, x]
        crops.append(Image.fromarray(out, mode="RGBA"))
    return crops


def downscale_crisp(
    sprite: Image.Image,
    target_h: int,
    min_cov: float,
    preserve_blossoms: bool = False,
) -> Image.Image:
    """Box-coverage downscale producing crisp binary alpha (0 or 255) with zero halos."""
    arr = np.array(sprite.convert("RGBA"))
    h, w, _ = arr.shape
    new_h = target_h
    new_w = max(1, round(w * (target_h / h)))
    out = np.zeros((new_h, new_w, 4), dtype=np.uint8)

    for y in range(new_h):
        sy0 = int(y * h / new_h)
        sy1 = max(sy0 + 1, int((y + 1) * h / new_h))
        for x in range(new_w):
            sx0 = int(x * w / new_w)
            sx1 = max(sx0 + 1, int((x + 1) * w / new_w))
            cell = arr[sy0:sy1, sx0:sx1]
            mask = cell[:, :, 3] > 0
            cnt = int(mask.sum())
            if cnt == 0:
                continue
            total = cell.shape[0] * cell.shape[1]
            if cnt / total >= min_cov:
                fg_rgb = cell[mask, :3].astype(np.int16)
                if preserve_blossoms:
                    lum = 0.299 * fg_rgb[:, 0] + 0.587 * fg_rgb[:, 1] + 0.114 * fg_rgb[:, 2]
                    petals = (lum > 175) & (np.abs(fg_rgb[:, 0] - fg_rgb[:, 1]) < 32) & (np.abs(fg_rgb[:, 2] - fg_rgb[:, 1]) < 36)
                    if petals.sum() >= max(2, int(cnt * 0.22)):
                        mean_rgb = fg_rgb[petals].mean(axis=0).astype(np.int16)
                    else:
                        mean_rgb = fg_rgb.mean(axis=0).astype(np.int16)
                else:
                    mean_rgb = fg_rgb.mean(axis=0).astype(np.int16)
                ur, ug, ub = int(mean_rgb[0]), int(mean_rgb[1]), int(mean_rgb[2])
                # Safety despill
                if min(ur, ub) - ug > 3:
                    cap = ug + 3
                    ur = min(ur, cap)
                    ub = min(ub, cap)
                out[y, x] = (ur, ug, ub, 255)

    # Ensure bottom row is flush opaque for clean ground contact
    ys = np.where(out[:, :, 3].any(axis=1))[0]
    if len(ys) > 0 and ys[-1] < new_h - 1:
        shift = (new_h - 1) - int(ys[-1])
        rolled = np.zeros_like(out)
        rolled[shift:] = out[: new_h - shift]
        out = rolled

    return Image.fromarray(out, mode="RGBA")


def pad_sprite(img: Image.Image, pad_x: int, pad_top: int, pad_bottom: int = 0) -> Image.Image:
    """Add transparent padding on sides and top while keeping bottom grounded."""
    canvas = Image.new("RGBA", (img.width + pad_x * 2, img.height + pad_top + pad_bottom), (0, 0, 0, 0))
    canvas.paste(img, (pad_x, pad_top), img)
    return canvas


# ---------------------------------------------------------------------------
# Tree 4-layer depth splitting
# ---------------------------------------------------------------------------

def split_tree_layers(
    tree_img: Image.Image,
    prefix: str,
    seed_y_frac: float,
    bark_y_min_frac: float,
    bark_x_min_frac: float,
    bark_x_max_frac: float,
    front_quantile: float,
) -> dict[str, Image.Image]:
    """Split a crisp tree sprite into trunk, canopy_back, canopy_mid, and canopy_front."""
    arr = np.array(tree_img.convert("RGBA"))
    h, w, _ = arr.shape
    rgb = arr[:, :, :3].astype(np.int16)
    alpha = arr[:, :, 3] > 0

    r = rgb[:, :, 0]
    g = rgb[:, :, 1]
    b = rgb[:, :, 2]
    luma = 0.299 * r + 0.587 * g + 0.114 * b

    # Strictly warm brown wood bark so flood-fill never escapes into dark green canopy shadows
    is_bark = (r >= g + 5) & (r >= b + 10) & (r > 26)
    # Also allow very dark bark core strictly INSIDE the base trunk box (y >= seed_y)
    seed_y = int(h * seed_y_frac)
    base_dark = (luma < 52) & (r >= g - 1)

    is_trunk = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for y in range(seed_y, h):
        for x in range(w):
            if alpha[y, x] and (is_bark[y, x] or base_dark[y, x]):
                is_trunk[y, x] = True
                q.append((x, y))

    y_min = int(h * bark_y_min_frac)
    x_min = int(w * bark_x_min_frac)
    x_max = int(w * bark_x_max_frac)
    while q:
        cx, cy = q.popleft()
        for dy in (-1, 0, 1):
            ny = cy + dy
            if ny < y_min or ny >= h:
                continue
            for dx in (-1, 0, 1):
                nx = cx + dx
                if nx < x_min or nx >= x_max:
                    continue
                if not is_trunk[ny, nx] and alpha[ny, nx] and is_bark[ny, nx]:
                    is_trunk[ny, nx] = True
                    q.append((nx, ny))

    # Single 1px outline pass: include dark bark-edge pixels touching >= 2 trunk pixels
    # (prevents hollow black halos around branches without bleeding into green leaf shadows)
    t_pad = np.pad(is_trunk.astype(np.uint8), 1, mode="constant", constant_values=0)
    t_neigh = (
        t_pad[:-2, :-2] + t_pad[:-2, 1:-1] + t_pad[:-2, 2:]
        + t_pad[1:-1, :-2] + t_pad[1:-1, 2:]
        + t_pad[2:, :-2] + t_pad[2:, 1:-1] + t_pad[2:, 2:]
    )
    outline_add = alpha & (~is_trunk) & (luma < 44) & (r >= g - 2) & (t_neigh >= 2)
    is_trunk |= outline_add
    # Second micro-pass only for exact base root outlines below seed_y
    base_outline = alpha & (~is_trunk) & (np.arange(h)[:, None] >= seed_y) & (t_neigh >= 1)
    is_trunk |= base_outline

    is_leaf = alpha & (~is_trunk)

    trunk_arr = np.zeros_like(arr)
    trunk_arr[is_trunk] = arr[is_trunk]

    mid_arr = np.zeros_like(arr)
    mid_arr[is_leaf] = arr[is_leaf]

    # Back canopy: darkened & subtly cooled for layered parallax depth + junction fill
    back_arr = np.zeros_like(arr)
    back_rgb = np.zeros((h, w, 3), dtype=np.uint8)
    back_rgb[:, :, 0] = np.clip(rgb[:, :, 0] * 0.74, 0, 255).astype(np.uint8)
    back_rgb[:, :, 1] = np.clip(rgb[:, :, 1] * 0.79, 0, 255).astype(np.uint8)
    back_rgb[:, :, 2] = np.clip(rgb[:, :, 2] * 0.88, 0, 255).astype(np.uint8)
    back_arr[is_leaf, :3] = back_rgb[is_leaf]
    back_arr[is_leaf, 3] = 255

    # Fill 2px dark-olive shadow behind upper trunk-leaf junctions to avoid parallax gaps
    leaf_dil = np.pad(is_leaf, 2, mode="constant", constant_values=False)
    near_leaf = np.zeros((h, w), dtype=bool)
    for dy in range(5):
        for dx in range(5):
            near_leaf |= leaf_dil[dy:dy + h, dx:dx + w]
    yy = np.arange(h)[:, None]
    junction_fill = is_trunk & (yy < int(h * 0.62)) & near_leaf
    back_arr[junction_fill] = (24, 34, 20, 255)

    # Front canopy: sunlit upper-left olive clusters using adaptive luminance quantile
    xx = np.arange(w)[None, :]
    sun_score = luma + 16.0 * (1.0 - xx / max(1, w - 1)) + 20.0 * (1.0 - yy / max(1, h - 1))
    # Require olive/greenish sunlit hue so dark outlines never seed the front layer
    leaf_vals = sun_score[is_leaf]
    thresh = float(np.quantile(leaf_vals, front_quantile)) if leaf_vals.size > 0 else 999.0
    is_bright = is_leaf & (sun_score >= thresh) & (g >= 78)

    # Dilate bright seeds by 2px within the leaf mask for cohesive sunlit tufts
    b_pad = np.pad(is_bright, 2, mode="constant", constant_values=False)
    front_mask = np.zeros((h, w), dtype=bool)
    for dy in range(5):
        for dx in range(5):
            if (dy - 2) ** 2 + (dx - 2) ** 2 <= 5:
                front_mask |= b_pad[dy:dy + h, dx:dx + w]
    front_mask &= is_leaf

    front_arr = np.zeros_like(arr)
    front_arr[front_mask] = arr[front_mask]

    return {
        f"{prefix}_trunk.png": pad_sprite(Image.fromarray(trunk_arr, "RGBA"), 4, 6, 0),
        f"{prefix}_canopy_back.png": pad_sprite(Image.fromarray(back_arr, "RGBA"), 4, 6, 0),
        f"{prefix}_canopy_mid.png": pad_sprite(Image.fromarray(mid_arr, "RGBA"), 4, 6, 0),
        f"{prefix}_canopy_front.png": pad_sprite(Image.fromarray(front_arr, "RGBA"), 4, 6, 0),
    }


# ---------------------------------------------------------------------------
# Seamless textures
# ---------------------------------------------------------------------------

def make_seamless_overlap(arr: np.ndarray, tile_size: int, overlap: int) -> np.ndarray:
    """Create a seamless (tile_size, tile_size) RGB array by cosine cross-fading an overlap strip.

    Uses real adjacent source pixels from [tile_size .. tile_size + overlap) so there is zero
    mirroring and zero seam ghosting in the middle of the tile.
    """
    src = arr[: tile_size + overlap, : tile_size + overlap].astype(np.float32)

    # Horizontal wrap
    t_h = 0.5 - 0.5 * np.cos(np.pi * np.arange(overlap, dtype=np.float32) / overlap)
    t_h = t_h[None, :, None]
    horiz = src[:, :tile_size].copy()
    horiz[:, :overlap] = src[:, tile_size:tile_size + overlap] * (1.0 - t_h) + src[:, :overlap] * t_h

    # Vertical wrap
    t_v = 0.5 - 0.5 * np.cos(np.pi * np.arange(overlap, dtype=np.float32) / overlap)
    t_v = t_v[:, None, None]
    out = horiz[:tile_size, :].copy()
    out[:overlap, :] = horiz[tile_size:tile_size + overlap, :] * (1.0 - t_v) + horiz[:overlap, :] * t_v

    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def find_best_periodic_origin(arr: np.ndarray, tile_size: int, overlap: int) -> tuple[int, int]:
    """Find a top-left origin in a larger texture maximizing natural periodic continuity."""
    h, w, _ = arr.shape
    max_x = w - (tile_size + overlap)
    max_y = h - (tile_size + overlap)
    if max_x <= 0 or max_y <= 0:
        return 0, 0
    best = (0, 0)
    best_err = 1e9
    step = max(16, min(max_x, max_y) // 8)
    for oy in range(0, max_y + 1, step):
        for ox in range(0, max_x + 1, step):
            eh = np.abs(
                arr[oy:oy + tile_size, ox, :].astype(np.float32)
                - arr[oy:oy + tile_size, ox + tile_size, :].astype(np.float32)
            ).mean()
            ev = np.abs(
                arr[oy, ox:ox + tile_size, :].astype(np.float32)
                - arr[oy + tile_size, ox:ox + tile_size, :].astype(np.float32)
            ).mean()
            err = eh + ev
            if err < best_err:
                best_err = err
                best = (ox, oy)
    return best


def edge_diffs(arr: np.ndarray) -> tuple[float, float]:
    """Return (horizontal_wrap_mae, vertical_wrap_mae) across RGB channels."""
    f = arr.astype(np.float32)
    h_diff = float(np.abs(f[:, 0, :] - f[:, -1, :]).mean())
    v_diff = float(np.abs(f[0, :, :] - f[-1, :, :]).mean())
    return h_diff, v_diff


def make_seamless_edge_match(arr: np.ndarray, band_h: int = 32, band_v: int = 32) -> np.ndarray:
    """Smoothly equalize opposite borders while preserving the exact full-period alignment.

    Ideal for structured textures (cliff strata, stone courses) whose period already matches
    the full image size, avoiding crop-offset cuts across bricks or ledges.
    """
    out = arr.astype(np.float32).copy()
    h, w, _ = out.shape

    if band_h > 0:
        avg_h = 0.5 * (out[:, 0:1, :] + out[:, w - 1:w, :])
        diff_left = avg_h - out[:, 0:1, :]
        diff_right = avg_h - out[:, w - 1:w, :]
        falloff = (0.5 + 0.5 * np.cos(np.pi * np.arange(band_h, dtype=np.float32) / band_h))[None, :, None]
        out[:, :band_h, :] += diff_left * falloff
        out[:, w - band_h:, :] += diff_right * falloff[:, ::-1, :]

    if band_v > 0:
        avg_v = 0.5 * (out[0:1, :, :] + out[h - 1:h, :, :])
        diff_top = avg_v - out[0:1, :, :]
        diff_bot = avg_v - out[h - 1:h, :, :]
        falloff_v = (0.5 + 0.5 * np.cos(np.pi * np.arange(band_v, dtype=np.float32) / band_v))[:, None, None]
        out[:band_v, :, :] += diff_top * falloff_v
        out[h - band_v:, :, :] += diff_bot * falloff_v[::-1, :, :]

    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def process_textures() -> list[dict]:
    """Process all 9 raw textures into crisp 128x128 RGB PNGs."""
    TEXTURES_OUT.mkdir(parents=True, exist_ok=True)
    reports: list[dict] = []

    configs = [
        # (filename, mode, param)
        # mode="subtile": crop best periodic tile_size + overlap cosine wrap
        # mode="edge_match": full-period opposite-edge equalization (keeps strata/stone courses aligned)
        # mode="full_wrap": overlap cosine wrap on full 1024x1024 (keeps scale)
        # mode="direct": direct BOX downscale preserving crisp structural edges/seams
        ("grass_coastal_olive.png", "subtile", (512, 64)),
        ("path_golden_sand.png", "subtile", (512, 64)),
        ("cliff_stratified_earth.png", "edge_match", (28, 28)),
        ("ruin_stone.png", "edge_match", (24, 0)),
        ("stone_stairs.png", "direct", None),
        ("sword_stone.png", "full_wrap", 40),
        ("tent_canvas_v2.png", "direct", None),
        ("wicker_basket.png", "direct", None),
        ("wood_chest.png", "direct", None),
    ]

    for fname, mode, param in configs:
        src_img = Image.open(TEXTURES_RAW / fname).convert("RGB")
        src_arr = np.array(src_img)

        if mode == "subtile":
            tile_size, overlap = param
            ox, oy = find_best_periodic_origin(src_arr, tile_size, overlap)
            crop = src_arr[oy:oy + tile_size + overlap, ox:ox + tile_size + overlap]
            seamless_arr = make_seamless_overlap(crop, tile_size, overlap)
            tile_img = Image.fromarray(seamless_arr, mode="RGB")
            note = f"subtile {tile_size}+{overlap} @({ox},{oy})"
        elif mode == "edge_match":
            band_h, band_v = param
            matched_arr = make_seamless_edge_match(src_arr, band_h=band_h, band_v=band_v)
            tile_img = Image.fromarray(matched_arr, mode="RGB")
            note = f"edge_match band=({band_h},{band_v})"
        elif mode == "full_wrap":
            overlap = param
            tile_size = min(src_arr.shape[0], src_arr.shape[1]) - overlap
            seamless_arr = make_seamless_overlap(src_arr, tile_size, overlap)
            tile_img = Image.fromarray(seamless_arr, mode="RGB")
            note = f"full_wrap {tile_size}+{overlap}"
        else:
            tile_img = src_img
            note = "direct BOX"

        out_img = tile_img.resize((128, 128), Image.Resampling.BOX)
        out_arr = np.array(out_img)
        eh, ev = edge_diffs(out_arr)

        # Ensure zero magenta pixels exist in any texture
        r = out_arr[:, :, 0].astype(np.int16)
        g = out_arr[:, :, 1].astype(np.int16)
        b = out_arr[:, :, 2].astype(np.int16)
        mag_px = int(np.sum((np.minimum(r, b) - g > 30) & (r > 70) & (b > 70)))

        dst = TEXTURES_OUT / fname
        out_img.save(dst)
        reports.append({
            "path": dst,
            "size": out_img.size,
            "mag": mag_px,
            "extra": f"edge_h={eh:.2f} edge_v={ev:.2f} ({note})",
        })

    return reports


# ---------------------------------------------------------------------------
# Titan Head OpenGL tangent-space normal map
# ---------------------------------------------------------------------------

def blur3_masked(field: np.ndarray, mask: np.ndarray, passes: int = 1) -> np.ndarray:
    """Separable 3x3 normalized box blur strictly inside foreground mask."""
    cur = field.astype(np.float32).copy()
    wmask = mask.astype(np.float32)
    kernel = np.array([1.0, 2.0, 1.0], dtype=np.float32)
    for _ in range(passes):
        # Horizontal
        num = np.zeros_like(cur)
        den = np.zeros_like(cur)
        p_cur = np.pad(cur * wmask, ((0, 0), (1, 1)), mode="constant")
        p_msk = np.pad(wmask, ((0, 0), (1, 1)), mode="constant")
        for i, kw in enumerate(kernel):
            num += kw * p_cur[:, i:i + cur.shape[1]]
            den += kw * p_msk[:, i:i + cur.shape[1]]
        cur = np.where(den > 1e-6, num / np.maximum(den, 1e-6), cur)

        # Vertical
        num = np.zeros_like(cur)
        den = np.zeros_like(cur)
        p_cur = np.pad(cur * wmask, ((1, 1), (0, 0)), mode="constant")
        p_msk = np.pad(wmask, ((1, 1), (0, 0)), mode="constant")
        for i, kw in enumerate(kernel):
            num += kw * p_cur[i:i + cur.shape[0], :]
            den += kw * p_msk[i:i + cur.shape[0], :]
        cur = np.where(den > 1e-6, num / np.maximum(den, 1e-6), cur)

    return cur


def compute_edge_distance(mask: np.ndarray) -> np.ndarray:
    """Exact chamfer BFS distance from background edge inside foreground mask."""
    h, w = mask.shape
    dist = np.full((h, w), -1.0, dtype=np.float32)
    q: deque[tuple[int, int]] = deque()
    ys, xs = np.where(~mask)
    for y, x in zip(ys.tolist(), xs.tolist()):
        dist[y, x] = 0.0
        q.append((x, y))
    # Also seed image border if opaque touches edge (except bottom grounded edge left gently flat)
    for x in range(w):
        if mask[0, x] and dist[0, x] < 0:
            dist[0, x] = 1.0
            q.append((x, 0))
    for y in range(h):
        if mask[y, 0] and dist[y, 0] < 0:
            dist[y, 0] = 1.0
            q.append((0, y))
        if mask[y, w - 1] and dist[y, w - 1] < 0:
            dist[y, w - 1] = 1.0
            q.append((w - 1, y))

    while q:
        cx, cy = q.popleft()
        cd = dist[cy, cx]
        for dy, dx, step in ((-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0)):
            nx, ny = cx + dx, cy + dy
            if 0 <= nx < w and 0 <= ny < h and dist[ny, nx] < 0:
                dist[ny, nx] = cd + step
                q.append((nx, ny))
    return np.maximum(dist, 0.0)


def generate_titan_head_normal() -> dict:
    """Generate OpenGL tangent-space (+X right, +Y up, +Z out) normal map for prop_titan_head.png."""
    src_path = SPRITES_OUT / "prop_titan_head.png"
    src = Image.open(src_path).convert("RGBA")
    arr = np.array(src)
    h, w, _ = arr.shape
    mask = arr[:, :, 3] > 0

    rgb = arr[:, :, :3].astype(np.float32) / 255.0
    luma = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]

    # Broad spherical dome centered over the main face/cranium mass
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # Center tilted slightly toward the face/brow dome (right half of sprite holds the head)
    cx = w * 0.64
    cy = h * 0.52
    rx = w * 0.56
    ry = h * 0.72
    r2 = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2
    dome = np.sqrt(np.clip(1.0 - np.minimum(r2, 1.0), 0.0, 1.0))

    # Smooth edge bevel from silhouette distance transform (softly capped for rounded stone volume)
    dist = compute_edge_distance(mask)
    bevel = np.tanh(dist / 22.0)
    bevel = blur3_masked(bevel, mask, passes=6)

    # Multi-scale carved stone luminance relief
    luma_med = blur3_masked(luma, mask, passes=4)
    luma_fine = blur3_masked(luma, mask, passes=1)

    height = (
        0.72 * dome
        + 0.34 * bevel
        + 0.32 * luma_med
        + 0.10 * luma_fine
    )
    height = np.where(mask, height, 0.0)

    # Compute masked Sobel gradients by clamping neighbors to center height when outside mask
    hp = np.pad(height, 1, mode="edge")
    mp = np.pad(mask, 1, mode="constant", constant_values=False)
    hc = height

    def sample(dy: int, dx: int) -> np.ndarray:
        neigh_h = hp[1 + dy:1 + dy + h, 1 + dx:1 + dx + w]
        neigh_m = mp[1 + dy:1 + dy + h, 1 + dx:1 + dx + w]
        return np.where(neigh_m, neigh_h, hc)

    tl, tc, tr = sample(-1, -1), sample(-1, 0), sample(-1, 1)
    ml, mr = sample(0, -1), sample(0, 1)
    bl, bc, br = sample(1, -1), sample(1, 0), sample(1, 1)

    dh_dx = ((tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)) / 8.0
    dh_dy = ((bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)) / 8.0

    # OpenGL tangent space: +X right, +Y up (negate image-space d/dy), +Z out
    strength = 4.2
    nx = -dh_dx * strength
    ny = dh_dy * strength
    nz = np.ones_like(height)

    inv_len = 1.0 / np.maximum(np.sqrt(nx * nx + ny * ny + nz * nz), 1e-6)
    nx *= inv_len
    ny *= inv_len
    nz *= inv_len

    normal_rgb = np.zeros((h, w, 3), dtype=np.uint8)
    normal_rgb[:, :, 0] = 128
    normal_rgb[:, :, 1] = 128
    normal_rgb[:, :, 2] = 255
    normal_rgb[mask, 0] = np.clip(np.round((nx[mask] * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8)
    normal_rgb[mask, 1] = np.clip(np.round((ny[mask] * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8)
    normal_rgb[mask, 2] = np.clip(np.round((nz[mask] * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8)

    dst = SPRITES_OUT / "prop_titan_head_normal.png"
    Image.fromarray(normal_rgb, mode="RGB").save(dst)
    return {
        "path": dst,
        "size": (w, h),
        "mag": 0,
        "extra": f"mean_N=({nx[mask].mean():.2f},{ny[mask].mean():.2f},{nz[mask].mean():.2f})",
    }


# ---------------------------------------------------------------------------
# Crisp pixel-art particle sprites
# ---------------------------------------------------------------------------

def generate_particles() -> list[dict]:
    """Generate crisp pixel-art smoke (16x16 RGBA) and flame (12x16 RGBA) sprites."""
    reports: list[dict] = []

    # 1. particle_smoke_pixel.png (16x16 RGBA) with 4x4 Bayer ordered dithering
    bayer4 = np.array([
        [0, 8, 2, 10],
        [12, 4, 14, 6],
        [3, 11, 1, 9],
        [15, 7, 13, 5],
    ], dtype=np.float32) / 16.0

    smoke = np.zeros((16, 16, 4), dtype=np.uint8)
    # Soft organic cloud silhouette made of 3 overlapping puffs
    lobes = [
        (7.5, 8.2, 6.2),
        (5.5, 7.2, 4.4),
        (9.8, 7.6, 4.1),
        (7.8, 5.8, 4.0),
    ]
    for y in range(16):
        for x in range(16):
            density = 0.0
            for lx, ly, lr in lobes:
                d = np.hypot(x - lx, y - ly) / lr
                if d < 1.0:
                    density = max(density, 1.0 - d * d)
            if density <= 0.0:
                continue
            threshold = bayer4[y % 4, x % 4]
            # Upper-left subtle ivory highlight (#F0EDE6), mid #E6E3DC, lower-right #CBC7BE
            shade = (x - 7.5) * 0.04 + (y - 7.5) * 0.05
            if shade < -0.15 and density > 0.45:
                rgb = (240, 237, 230)
            elif shade > 0.18:
                rgb = (203, 199, 190)
            else:
                rgb = (230, 227, 220)

            if density > 0.68:
                a = 195
            elif density > 0.42:
                a = 140 if density > threshold * 0.55 + 0.15 else 92
            elif density > 0.18:
                a = 95 if density > threshold * 0.48 + 0.06 else 0
            else:
                a = 64 if density > threshold * 0.25 else 0

            if a > 0:
                smoke[y, x] = (*rgb, a)

    smoke_dst = SPRITES_OUT / "particle_smoke_pixel.png"
    Image.fromarray(smoke, mode="RGBA").save(smoke_dst)
    reports.append({"path": smoke_dst, "size": (16, 16), "mag": 0, "extra": "Bayer-dithered puff"})

    # 2. particle_flame_pixel.png (12x16 RGBA) crisp pixel-art teardrop flame
    palette = {
        ".": (0, 0, 0, 0),
        "r": (168, 42, 16, 225),   # deep ember edge / tip
        "o": (222, 82, 22, 245),   # rich orange-red
        "a": (250, 152, 36, 255),  # bright amber
        "y": (255, 214, 92, 255),  # warm gold
        "w": (255, 248, 206, 255), # white-gold core
    }
    art = [
        "......r.....",
        ".....rr.....",
        ".....ro.....",
        "....ror.....",
        "....roa.r...",
        "...roao.o...",
        "...oaaooo...",
        "..oayyaoao..",
        "..oayyyyao..",
        ".roaywwyao..",
        ".oayywwyyao.",
        ".oayywwyyao.",
        ".oayywwyaoo.",
        "..oayyyyao..",
        "...ooaaoo...",
        "....rrrr....",
    ]
    flame = np.zeros((16, 12, 4), dtype=np.uint8)
    for y, row in enumerate(art):
        for x, ch in enumerate(row):
            flame[y, x] = palette[ch]

    flame_dst = SPRITES_OUT / "particle_flame_pixel.png"
    Image.fromarray(flame, mode="RGBA").save(flame_dst)
    reports.append({"path": flame_dst, "size": (12, 16), "mag": 0, "extra": "crisp pixel teardrop"})

    return reports


# ---------------------------------------------------------------------------
# Verification helpers & main
# ---------------------------------------------------------------------------

def count_magenta_leaks(img: Image.Image) -> int:
    """Count any opaque or RGB pixel with strong magenta cast."""
    arr = np.array(img.convert("RGBA"), dtype=np.int16)
    mask = arr[:, :, 3] > 0
    r = arr[:, :, 0]
    g = arr[:, :, 1]
    b = arr[:, :, 2]
    return int(np.sum(mask & (np.minimum(r, b) - g > 15) & (r > 55) & (b > 55)))


def main() -> None:
    SPRITES_OUT.mkdir(parents=True, exist_ok=True)
    TEXTURES_OUT.mkdir(parents=True, exist_ok=True)

    reports: list[dict] = []

    # 1. Trees (combined + 4 depth layers each, 148 px before 4/6/0 padding)
    tree_specs = [
        ("tree_round_dense.png", "prop_tree_round", 0.42, 0.85, 0.36, 0.22, 0.78, 0.66),
        ("tree_airy_sunlit.png", "prop_tree_airy", 0.34, 0.80, 0.16, 0.08, 0.92, 0.60),
    ]
    for raw_name, prefix, min_cov, seed_y, by_min, bx_min, bx_max, front_q in tree_specs:
        raw = Image.open(SPRITES_RAW / raw_name)
        clean = keep_main_sprite(remove_magenta(raw), keep_near_pad=36, min_island=10)
        small = downscale_crisp(clean, target_h=148, min_cov=min_cov)

        combined = pad_sprite(small, pad_x=4, pad_top=6, pad_bottom=0)
        comb_dst = SPRITES_OUT / f"{prefix}.png"
        combined.save(comb_dst)
        reports.append({"path": comb_dst, "size": combined.size, "mag": count_magenta_leaks(combined), "extra": "combined"})

        layers = split_tree_layers(
            small,
            prefix=prefix,
            seed_y_frac=seed_y,
            bark_y_min_frac=by_min,
            bark_x_min_frac=bx_min,
            bark_x_max_frac=bx_max,
            front_quantile=front_q,
        )
        for lname, limg in layers.items():
            ldst = SPRITES_OUT / lname
            limg.save(ldst)
            opaque = int((np.array(limg)[:, :, 3] > 0).sum())
            reports.append({"path": ldst, "size": limg.size, "mag": count_magenta_leaks(limg), "extra": f"opaque={opaque}"})

    # 2. Bush (40 px tall, 3/3/0 padding)
    bush_raw = Image.open(SPRITES_RAW / "bush_lush.png")
    bush_clean = keep_main_sprite(remove_magenta(bush_raw), keep_near_pad=24, min_island=8)
    bush_small = downscale_crisp(bush_clean, target_h=40, min_cov=0.44)
    bush_out = pad_sprite(bush_small, pad_x=3, pad_top=3, pad_bottom=0)
    bush_dst = SPRITES_OUT / "prop_bush_lush.png"
    bush_out.save(bush_dst)
    reports.append({"path": bush_dst, "size": bush_out.size, "mag": count_magenta_leaks(bush_out), "extra": "lush bush"})

    # 3. Tall meadow grass & wildflowers (4 tufts sliced left-to-right)
    grass_raw = Image.open(SPRITES_RAW / "grass_meadow_sheet.png")
    grass_clean = remove_magenta(grass_raw)
    tufts = slice_n_horizontal_props(grass_clean, count=4, attach_pad=36, min_island=6)
    grass_specs = [
        ("prop_grass_meadow_0.png", 24, 0.22, False),
        ("prop_grass_meadow_1.png", 24, 0.22, False),
        ("prop_grass_flower_0.png", 26, 0.20, True),
        ("prop_grass_flower_1.png", 26, 0.20, True),
    ]
    for (out_name, target_h, min_cov, blossoms), tuft in zip(grass_specs, tufts):
        small = downscale_crisp(tuft, target_h=target_h, min_cov=min_cov, preserve_blossoms=blossoms)
        out = pad_sprite(small, pad_x=3, pad_top=3, pad_bottom=0)
        dst = SPRITES_OUT / out_name
        out.save(dst)
        reports.append({"path": dst, "size": out.size, "mag": count_magenta_leaks(out), "extra": f"target_h={target_h}"})

    # 4. Seamless textures (128x128 RGB)
    reports.extend(process_textures())

    # 5. Titan head OpenGL tangent-space normal map
    reports.append(generate_titan_head_normal())

    # 6. Pixel-art particles
    reports.extend(generate_particles())

    # Verification summary
    print("=== POST-PROCESS VERIFICATION REPORT ===")
    total_mag = 0
    for item in reports:
        total_mag += item["mag"]
        p = str(item["path"]).replace("\\", "/")
        w, h = item["size"]
        print(f"  {p:46s} {w:3d}x{h:<3d}  mag={item['mag']:<2d}  {item['extra']}")
    print(f"TOTAL FILES: {len(reports)} | TOTAL MAGENTA LEAKS: {total_mag}")
    if total_mag != 0:
        raise RuntimeError(f"Detected {total_mag} magenta leak pixels!")


if __name__ == "__main__":
    main()
