#!/usr/bin/env python3
"""
Generate a custom 32x32x32 3D color-grading LUT (saved as 1024x32 horizontal strip PNG)
derived from the Titan's Rest concept palette (docs/concepts/titan.png).

Round 5 calibration (bullseye exposure, p05≈0.055 shadow anchor, emerald-olive meadow & cool slate-teal coastal drama):
- Grounded warm espresso-umber shadow toe (toe_crush=0.042, mid_gamma=1.06, contrast_s=0.28)
- Gentle warm toning with subtle green_to_olive=0.06 so calibrated emerald-olive tints stay crisp
- Strong cool slate-teal sea & luminous pale blue-white sky protection (cool_protect=1.0, any pixel with b >= r - 0.04 stays 100% cool-neutral!)
- Preserves natural silver/steel colors on knight sprites
"""

from __future__ import annotations

import argparse
import os
from typing import Tuple
import numpy as np
from PIL import Image


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / max(edge1 - edge0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def grade_rgb(
    rgb: np.ndarray,
    shadow_tint: Tuple[float, float, float] = (1.02, 0.95, 0.84),
    mid_tint: Tuple[float, float, float] = (1.01, 1.00, 0.96),
    hi_tint: Tuple[float, float, float] = (1.01, 1.00, 0.98),
    green_to_olive: float = 0.06,
    contrast_s: float = 0.28,
    mid_gamma: float = 1.06,
    sat_boost: float = 1.04,
    toe_crush: float = 0.042,
    cool_protect: float = 1.0,
) -> np.ndarray:
    c = np.clip(rgb.astype(np.float64), 0.0, 1.0)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]

    luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
    cmax = np.maximum(np.maximum(r, g), b)
    cmin = np.minimum(np.minimum(r, g), b)
    sat = np.where(cmax > 1e-6, (cmax - cmin) / np.maximum(cmax, 1e-6), 0.0)

    # 1. Grounded shadow toe + luminous sunlit S-curve (protected in bright sky zone)
    toe = np.maximum(luma - toe_crush, 0.0) / max(1.0 - toe_crush, 1e-6)
    gam = np.power(np.clip(toe, 0.0, 1.0), mid_gamma)
    s_curve = gam * gam * (3.0 - 2.0 * gam)
    luma_graded = gam * (1.0 - contrast_s) + s_curve * contrast_s
    # Keep pale sky/horizon pixels luminous without compressing them downward
    sky_keep = smoothstep(0.62, 0.88, luma) * smoothstep(-0.04, 0.05, b - r)
    luma_graded = luma_graded * (1.0 - sky_keep * 0.65) + luma * (sky_keep * 0.65)
    luma_scale = np.where(luma > 1e-4, luma_graded / np.maximum(luma, 1e-4), 0.0)
    luma_scale = np.clip(luma_scale, 0.0, 1.35)
    c = np.clip(c * luma_scale[..., None], 0.0, 1.0)

    # 2. Subtle emerald -> olive nudge (protected from affecting teal/cyan sea pixels)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    teal_guard = 1.0 - smoothstep(-0.08, -0.04, b - r)
    green_dom = np.clip(g - np.maximum(r * 0.94, b * 1.04), 0.0, 1.0)
    green_mask = smoothstep(0.015, 0.22, green_dom) * smoothstep(0.08, 0.35, sat) * teal_guard
    r_ol = r + green_mask * green_to_olive * g * 0.56
    g_ol = g * (1.0 - green_mask * green_to_olive * 0.08)
    b_ol = b * (1.0 - green_mask * green_to_olive * 0.30)
    c = np.stack([r_ol, g_ol, b_ol], axis=-1)

    # 3. Warm split toning with full cool-sea (b >= r - 0.04) & luminous sky protection
    luma2 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    w_sh = 1.0 - smoothstep(0.04, 0.32, luma2)
    w_hi = smoothstep(0.58, 0.92, luma2)
    w_mid = np.clip(1.0 - w_sh - w_hi, 0.0, 1.0)

    zone_mult = (
        w_sh[..., None] * np.array(shadow_tint, dtype=np.float64)
        + w_mid[..., None] * np.array(mid_tint, dtype=np.float64)
        + w_hi[..., None] * np.array(hi_tint, dtype=np.float64)
    )

    cool_lean = smoothstep(-0.08, -0.04, c[..., 2] - c[..., 0])
    neutral_hi = (1.0 - smoothstep(0.04, 0.24, sat)) * smoothstep(0.24, 0.72, luma2)
    protect = np.clip(np.maximum(cool_lean, neutral_hi * 0.90) * cool_protect, 0.0, 1.0)
    eff_mult = zone_mult * (1.0 - protect[..., None]) + protect[..., None]
    c = c * eff_mult

    # 4. Painterly saturation discipline (keeps sunlit olive rich without neon clipping)
    luma3 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    cmax3 = np.maximum(np.maximum(c[..., 0], c[..., 1]), c[..., 2])
    cmin3 = np.minimum(np.minimum(c[..., 0], c[..., 1]), c[..., 2])
    sat3 = np.where(cmax3 > 1e-6, (cmax3 - cmin3) / np.maximum(cmax3, 1e-6), 0.0)
    over_sat = smoothstep(0.70, 0.96, sat3)
    sat_w = sat_boost * (1.0 - over_sat * 0.12)
    c = luma3[..., None] + (c - luma3[..., None]) * sat_w[..., None]

    return np.clip(c, 0.0, 1.0)


def build_lut(size: int = 32, **kwargs) -> Image.Image:
    vals = np.linspace(0.0, 1.0, size, dtype=np.float64)
    b_grid, g_grid, r_grid = np.meshgrid(vals, vals, vals, indexing="ij")
    rgb = np.stack([
        np.transpose(r_grid, (1, 0, 2)),
        np.transpose(g_grid, (1, 0, 2)),
        np.transpose(b_grid, (1, 0, 2)),
    ], axis=-1)
    graded = grade_rgb(rgb, **kwargs)
    strip = graded.reshape(size, size * size, 3)
    img_u8 = np.clip(np.round(strip * 255.0), 0, 255).astype(np.uint8)
    return Image.fromarray(img_u8, mode="RGB")


def main() -> int:
    parser = argparse.ArgumentParser(description="Build 32x32x32 3D color-grading LUT for Titan's Rest.")
    parser.add_argument("--out", default="assets/luts/titan_lut.png")
    parser.add_argument("--size", type=int, default=32)
    args = parser.parse_args()

    img = build_lut(size=args.size)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    img.save(args.out)
    print(f"[LUT] Saved {img.size[0]}x{img.size[1]} ({args.size}^3) 3D LUT -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
