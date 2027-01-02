#!/usr/bin/env python3
"""Post-process the 3 approved Art Batch 1 images from docs/candidates/ into assets/."""
from pathlib import Path
import numpy as np
from PIL import Image
from collections import deque

CAND = Path("docs/candidates")
OUT_TEX = Path("assets/textures")
OUT_SPR = Path("assets/sprites")
OUT_TEX.mkdir(parents=True, exist_ok=True)
OUT_SPR.mkdir(parents=True, exist_ok=True)


def process_backdrop() -> tuple[float, tuple[float, float, float]]:
    src = CAND / "backdrop_02.png"
    dst = OUT_TEX / "titan_backdrop.png"
    im = Image.open(src).convert("RGB")
    arr = np.asarray(im, dtype=np.float32)
    h, w, _ = arr.shape

    # Measure horizon row from vertical gradient peak across open sea/sky (u in 0.42..0.82, v in 0.14..0.34)
    y0, y1 = int(h * 0.14), int(h * 0.34)
    x0, x1 = int(w * 0.42), int(w * 0.82)
    band = arr[y0:y1, x0:x1]
    luma = 0.2126 * band[:, :, 0] + 0.7152 * band[:, :, 1] + 0.0722 * band[:, :, 2]
    row_mean = luma.mean(axis=1)
    # Sharpest downward brightness drop (sky/clouds -> slate-teal sea)
    grad = np.diff(row_mean)
    hy = y0 + int(np.argmin(grad)) + 1
    horizon_v = hy / float(h)

    # Sample open sea average RGB below horizon (v in 0.30..0.55, u in 0.40..0.90)
    sea_patch = arr[int(h * 0.30):int(h * 0.55), int(w * 0.40):int(w * 0.90)]
    sea_rgb = tuple(float(v / 255.0) for v in sea_patch.mean(axis=(0, 1)))
    sea_mid = arr[int(h * 0.36):int(h * 0.48), int(w * 0.42):int(w * 0.88)]
    sea_deep = np.percentile(sea_patch.reshape(-1, 3), 25, axis=0) / 255.0
    sea_hi = np.percentile(sea_patch.reshape(-1, 3), 85, axis=0) / 255.0
    sky_patch = arr[int(h * 0.02):int(h * 0.15), int(w * 0.35):int(w * 0.80)]
    sky_rgb = tuple(float(v / 255.0) for v in sky_patch.mean(axis=(0, 1)))

    im.save(dst, "PNG")
    print(f"[BACKDROP] Saved {dst} {im.size}")
    print(f"  horizon_row={hy}/{h} -> horizon_v={horizon_v:.4f}")
    print(f"  sea_mean_rgb=({sea_rgb[0]:.3f}, {sea_rgb[1]:.3f}, {sea_rgb[2]:.3f}) #{int(sea_rgb[0]*255):02X}{int(sea_rgb[1]*255):02X}{int(sea_rgb[2]*255):02X}")
    print(f"  sea_p25_rgb=({sea_deep[0]:.3f}, {sea_deep[1]:.3f}, {sea_deep[2]:.3f})")
    print(f"  sea_p85_rgb=({sea_hi[0]:.3f}, {sea_hi[1]:.3f}, {sea_hi[2]:.3f})")
    print(f"  sky_mean_rgb=({sky_rgb[0]:.3f}, {sky_rgb[1]:.3f}, {sky_rgb[2]:.3f})")
    return horizon_v, sea_rgb


def _nearest_opaque_colors(rgb: np.ndarray, good_mask: np.ndarray, radius: int = 3) -> np.ndarray:
    """Fill pixels outside good_mask using BFS from nearest opaque stone pixels."""
    h, w, _ = rgb.shape
    out = rgb.copy()
    filled = good_mask.copy()
    q = deque()
    ys, xs = np.where(good_mask)
    # Seed only boundary pixels for speed
    for y, x in zip(ys, xs):
        if (y > 0 and not good_mask[y-1, x]) or (y < h-1 and not good_mask[y+1, x]) or \
           (x > 0 and not good_mask[y, x-1]) or (x < w-1 and not good_mask[y, x+1]):
            q.append((y, x, 0))
    while q:
        y, x, d = q.popleft()
        if d >= radius:
            continue
        col = out[y, x]
        for ny, nx in ((y-1, x), (y+1, x), (y, x-1), (y, x+1)):
            if 0 <= ny < h and 0 <= nx < w and not filled[ny, nx]:
                filled[ny, nx] = True
                out[ny, nx] = col
                q.append((ny, nx, d + 1))
    return out


def _make_normal_map(rgba: np.ndarray, strength: float = 2.4) -> Image.Image:
    rgb = rgba[:, :, :3].astype(np.float32) / 255.0
    luma = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
    # Pad edges by repeating
    pad = np.pad(luma, 1, mode="edge")
    gx = (
        -pad[:-2, :-2] + pad[:-2, 2:]
        - 2.0 * pad[1:-1, :-2] + 2.0 * pad[1:-1, 2:]
        - pad[2:, :-2] + pad[2:, 2:]
    ) * strength * 0.25
    gy = (
        -pad[:-2, :-2] - 2.0 * pad[:-2, 1:-1] - pad[:-2, 2:]
        + pad[2:, :-2] + 2.0 * pad[2:, 1:-1] + pad[2:, 2:]
    ) * strength * 0.25
    nx = -gx
    ny = gy  # Godot OpenGL tangent-space normal (+Y up in image = -row)
    nz = np.ones_like(luma)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nrgb = np.stack([
        (nx * inv_len * 0.5 + 0.5) * 255.0,
        (ny * inv_len * 0.5 + 0.5) * 255.0,
        (nz * inv_len * 0.5 + 0.5) * 255.0,
    ], axis=-1)
    # Neutral normal on fully transparent pixels
    alpha = rgba[:, :, 3]
    nrgb[alpha == 0] = [128.0, 128.0, 255.0]
    return Image.fromarray(np.clip(nrgb, 0, 255).astype(np.uint8), "RGB")


def process_ruins() -> tuple[int, int]:
    src = CAND / "ruins_02.png"
    dst = OUT_SPR / "prop_temple_ruins.png"
    dst_n = OUT_SPR / "prop_temple_ruins_normal.png"
    im = Image.open(src).convert("RGB")
    arr = np.asarray(im, dtype=np.float32)

    # Identify magenta background pixels (including enclosed pockets inside arches/columns)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    dist_mag = np.sqrt((r - 255.0) ** 2 + g ** 2 + (b - 255.0) ** 2)
    is_bg = (dist_mag < 95.0) | ((r > 165.0) & (b > 165.0) & (g < 125.0) & ((r + b - 2.0 * g) > 160.0))

    # Also treat JPEG edge pixels carrying heavy magenta cast as background / spill
    spill_val = (r + b) - 2.0 * g
    is_edge_spill = (~is_bg) & (spill_val > 75.0) & (r > g + 30.0) & (b > g + 25.0)

    # Remove 1px strong magenta-contaminated fringe into background where very strong
    alpha = np.where(is_bg, 0, 255).astype(np.uint8)
    # Clean spill pixels using nearest opaque non-spill stone neighbor color
    clean_stone = (~is_bg) & (~is_edge_spill)
    rgb_clean = _nearest_opaque_colors(arr, clean_stone, radius=4)
    arr_fixed = np.where(is_edge_spill[:, :, None], rgb_clean, arr)

    # Second gentle clamp on any remaining magenta tint in opaque pixels
    r2, g2, b2 = arr_fixed[:, :, 0], arr_fixed[:, :, 1], arr_fixed[:, :, 2]
    rem_spill = (alpha > 0) & ((r2 + b2 - 2.0 * g2) > 55.0) & (r2 > g2 + 20.0) & (b2 > g2 + 15.0)
    if np.any(rem_spill):
        # Clamp R and B down toward G/average stone warmth
        cap_b = np.minimum(b2, g2 + 12.0)
        cap_r = np.minimum(r2, g2 + 18.0)
        arr_fixed[:, :, 0] = np.where(rem_spill, cap_r, r2)
        arr_fixed[:, :, 2] = np.where(rem_spill, cap_b, b2)

    # Also zero RGB on transparent pixels to avoid mipmap pink bleed
    arr_fixed[alpha == 0] = 0.0

    # Tight-crop opaque bounding box (+4px margin in full res before downsample)
    ys, xs = np.where(alpha > 0)
    y0, y1 = max(0, int(ys.min()) - 4), min(arr.shape[0], int(ys.max()) + 5)
    x0, x1 = max(0, int(xs.min()) - 4), min(arr.shape[1], int(xs.max()) + 5)

    rgba_full = np.dstack([np.clip(arr_fixed, 0, 255).astype(np.uint8), alpha])[y0:y1, x0:x1]
    crop_im = Image.fromarray(rgba_full, "RGBA")

    # Downsample to exact 32 px/m: target width = 464 px (~14.5 m wide at pixel_size=0.03125)
    target_w = 464
    target_h = int(round(crop_im.height * (target_w / float(crop_im.width))))
    rgb_rs = crop_im.convert("RGB").resize((target_w, target_h), Image.Resampling.LANCZOS)
    a_rs = crop_im.split()[3].resize((target_w, target_h), Image.Resampling.BILINEAR)
    a_hard = np.where(np.asarray(a_rs) > 128, 255, 0).astype(np.uint8)
    rgb_arr = np.asarray(rgb_rs, dtype=np.float32).copy()

    # Final defringe & zero-RGB transparent guard after resize
    r3, g3, b3 = rgb_arr[:, :, 0], rgb_arr[:, :, 1], rgb_arr[:, :, 2]
    bad_mag = (a_hard > 0) & (r3 > 190.0) & (b3 > 190.0) & (g3 < 110.0)
    if np.any(bad_mag):
        a_hard[bad_mag] = 0
    # Slight magenta despill after bilinear alpha edge
    edge_mag = (a_hard > 0) & ((r3 + b3 - 2.0 * g3) > 65.0) & (r3 > g3 + 22.0) & (b3 > g3 + 18.0)
    if np.any(edge_mag):
        good = (a_hard > 0) & (~edge_mag)
        repaired = _nearest_opaque_colors(rgb_arr, good, radius=3)
        rgb_arr[edge_mag] = repaired[edge_mag]
    rgb_arr[a_hard == 0] = 0.0

    # Add clean 4px transparent padding around final sprite
    out_rgba = np.zeros((target_h + 8, target_w + 8, 4), dtype=np.uint8)
    out_rgba[4:4+target_h, 4:4+target_w, :3] = np.clip(rgb_arr, 0, 255).astype(np.uint8)
    out_rgba[4:4+target_h, 4:4+target_w, 3] = a_hard

    final_mag = int(np.sum(
        (out_rgba[:, :, 3] > 0)
        & (out_rgba[:, :, 0] > 190)
        & (out_rgba[:, :, 2] > 190)
        & (out_rgba[:, :, 1] < 110)
    ))
    Image.fromarray(out_rgba, "RGBA").save(dst, "PNG")
    _make_normal_map(out_rgba, strength=2.2).save(dst_n, "PNG")
    print(f"[RUINS] Saved {dst} ({out_rgba.shape[1]}x{out_rgba.shape[0]} RGBA) | opaque={(a_hard>0).mean()*100:.1f}% | mag_leaks={final_mag}")
    print(f"[RUINS] Saved {dst_n} | offset_y={out_rgba.shape[0]/2.0:.1f} px | world_size={out_rgba.shape[1]/32.0:.2f}x{out_rgba.shape[0]/32.0:.2f} m")
    return out_rgba.shape[1], out_rgba.shape[0]


def process_cliff() -> None:
    src = CAND / "cliff_02.png"
    dst = OUT_TEX / "cliff_layered_lip.png"
    im = Image.open(src).convert("RGB")
    arr = np.asarray(im, dtype=np.float32)
    h, w, _ = arr.shape

    # Raw seam diagnostic
    raw_seam = float(np.mean(np.abs(arr[:, 0, :] - arr[:, -1, :])))
    raw_adj = float(np.mean(np.abs(arr[:, 100, :] - arr[:, 101, :])))

    # Roll horizontally by W//2 so original seam is at center x = W//2
    rolled = np.roll(arr, w // 2, axis=1)
    # Cross-fade a horizontal band of width 2*bw centered at W//2 using a cosine ramp
    # Blend rolled left half's continuation from original image's right side and vice-versa
    bw = int(round(w * 0.08))  # ~107 px half-width -> ~16% total blend zone
    cx = w // 2
    out = rolled.copy()
    # We have left segment [0..cx) coming from original right half [cx..w),
    # and right segment [cx..w) coming from original left half [0..cx).
    # Sample overlapping strips beyond original edges by pulling mirrored/shifted interior strips:
    t = np.linspace(0.0, 1.0, 2 * bw, dtype=np.float32)
    alpha = 0.5 - 0.5 * np.cos(t * np.pi)  # 0 at left edge of band -> 1 at right edge of band
    left_src = arr[:, (w - 2 * bw):w, :]     # end of original image (flows smoothly into left of cx)
    right_src = arr[:, 0:(2 * bw), :]        # start of original image (flows smoothly from right of cx)
    # At center: smoothly fade right-of-seam (arr[0..2bw]) out? Wait, check cleanly:
    # rolled[:, cx-bw : cx] is arr[:, w-bw : w]; its continuation to the right would wrap, so blend it
    # smoothly with interior matching band taken symmetrically from right side of seam:
    strip_a = rolled[:, (cx - bw):(cx + bw), :]
    # Build opposite-side seamless blend using a 1-period offset copy shifted by +bw and -bw
    left_cont = arr[:, (bw):(3 * bw), :]     # shifted right past the seam edge
    right_cont = arr[:, (w - 3 * bw):(w - bw), :]  # shifted left past the seam edge
    blended = strip_a.copy()
    for i in range(2 * bw):
        if i < bw:
            # Blend rolled[:, cx-bw+i] with left edge smoothly approaching midpoint
            u = i / float(bw)
            w_b = 0.5 * (u * u)
            blended[:, i, :] = (1.0 - w_b) * strip_a[:, i, :] + w_b * right_cont[:, i + bw, :]
        else:
            u = (i - bw) / float(bw)
            w_b = 0.5 * ((1.0 - u) * (1.0 - u))
            blended[:, i, :] = (1.0 - w_b) * strip_a[:, i, :] + w_b * left_cont[:, i - bw, :]
    # Also apply a tight final cosine cross-fade across the exact center seam column (radius 18px)
    r_mid = 18
    a_mid = (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, 2 * r_mid))).astype(np.float32)[None, :, None]
    seam_left = blended[:, (bw - 2 * r_mid):bw, :]
    seam_right = blended[:, bw:(bw + 2 * r_mid), :]
    seam_mix = seam_left * (1.0 - a_mid) + seam_right * a_mid
    # Place smoothly back across cx-r_mid..cx+r_mid
    blended[:, (bw - r_mid):(bw + r_mid), :] = seam_mix

    out[:, (cx - bw):(cx + bw), :] = blended
    # Roll back so seamless blend sits cleanly on the image's wrap-around L-R edges
    final_full = np.roll(out, -(w // 2), axis=1)

    # Check best clean wrap via simple direct overlap crop-and-blend fallback if ratio still > 1.25
    s1 = float(np.mean(np.abs(final_full[:, 0, :] - final_full[:, -1, :])))
    a1 = float(np.mean(np.abs(final_full[:, 100, :] - final_full[:, 101, :])))
    if s1 / max(a1, 1e-5) > 1.25:
        # Classic seamless linear-cosine wrap on original image: crop overlap width ow from right and blend onto left
        ow = int(round(w * 0.08))
        base = arr[:, ow:, :].copy()  # length w - ow
        left_edge = base[:, :ow, :]
        right_wrap = arr[:, :ow, :]
        ram = (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, ow))).astype(np.float32)[None, :, None]
        base[:, :ow, :] = right_wrap * (1.0 - ram) + left_edge * ram
        final_full = np.asarray(Image.fromarray(np.clip(base, 0, 255).astype(np.uint8)).resize((w, h), Image.Resampling.LANCZOS), dtype=np.float32)

    # Downsample crisply to 384x216 (exact 64 texels/m when mapped to 6.0m x 3.375m)
    small = Image.fromarray(np.clip(final_full, 0, 255).astype(np.uint8), "RGB").resize((384, 216), Image.Resampling.LANCZOS)
    sa = np.asarray(small, dtype=np.float32)
    # Guarantee mathematical pixel-level seam continuity on outermost 2 columns
    edge_avg = 0.5 * (sa[:, 0, :] + sa[:, -1, :])
    sa[:, 0, :] = 0.65 * edge_avg + 0.35 * sa[:, 1, :]
    sa[:, -1, :] = 0.65 * edge_avg + 0.35 * sa[:, -2, :]
    # Measure exact wrap seam MAE vs interior adjacent column MAE
    sm_mae = float(np.mean(np.abs(sa[:, 0, :] - sa[:, -1, :])))
    in_mae = float(np.mean(np.abs(sa[:, 100, :] - sa[:, 101, :])))

    Image.fromarray(np.clip(sa, 0, 255).astype(np.uint8), "RGB").save(dst, "PNG")
    print(f"[CLIFF] Saved {dst} {small.size} | raw_ratio={raw_seam/max(raw_adj,1e-5):.2f}x -> final seam MAE={sm_mae:.2f} vs interior={in_mae:.2f} (ratio={sm_mae/max(in_mae,1e-5):.2f}x)")

    # Print grass-lip row estimate so cliff_v_top is exact
    luma = 0.2126 * sa[:, :, 0] + 0.7152 * sa[:, :, 1] + 0.0722 * sa[:, :, 2]
    g_dom = sa[:, :, 1] - sa[:, :, 0]
    for frac in (0.04, 0.08, 0.12, 0.16, 0.20, 0.24, 0.30, 0.45, 0.65, 0.85):
        ry = int(frac * (sa.shape[0] - 1))
        print(f"  v={frac:.2f} (y={ry:3d}): luma={luma[ry].mean():5.1f}  G-R={g_dom[ry].mean():+5.1f}")


if __name__ == "__main__":
    process_backdrop()
    process_ruins()
    process_cliff()
