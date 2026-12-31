#!/usr/bin/env python3
"""
Generate a custom 32x32x32 3D color-grading LUT (saved as 1024x32 horizontal strip PNG)
derived from the Titan's Rest concept palette (docs/concepts/titan.png).

Round 4 calibration:
- Grounded warm espresso-umber black toe (#1E1809, p05 ~ 0.05) + rich diorama contrast (std ~ 0.20)
- Natural earthy golden-olive foliage & creamy sandy-gold dirt path (no oversaturated mustard)
- Protects cool coastal slate-blue sea & luminous silver-white sky horizon
- Preserves natural silver hair & dark iron armor on the knight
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
    shadow_tint: Tuple[float, float, float] = (1.02, 0.96, 0.82),
    mid_tint: Tuple[float, float, float] = (1.02, 1.00, 0.92),
    hi_tint: Tuple[float, float, float] = (1.01, 1.00, 0.96),
    green_to_olive: float = 0.16,
    contrast_s: float = 0.28,
    mid_gamma: float = 1.12,
    sat_boost: float = 0.98,
    toe_crush: float = 0.038,
    cool_protect: float = 0.84,
) -> np.ndarray:
    c = np.clip(rgb.astype(np.float64), 0.0, 1.0)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]

    luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
    cmax = np.maximum(np.maximum(r, g), b)
    cmin = np.minimum(np.minimum(r, g), b)
    sat = np.where(cmax > 1e-6, (cmax - cmin) / np.maximum(cmax, 1e-6), 0.0)

    # 1. Grounded shadow toe + cinematic S-curve matching concept's deep shadows & glowing highlights
    toe = np.maximum(luma - toe_crush, 0.0) / max(1.0 - toe_crush, 1e-6)
    gam = np.power(np.clip(toe, 0.0, 1.0), mid_gamma)
    s_curve = gam * gam * (3.0 - 2.0 * gam)
    luma_graded = gam * (1.0 - contrast_s) + s_curve * contrast_s
    luma_scale = np.where(luma > 1e-4, luma_graded / np.maximum(luma, 1e-4), 0.0)
    luma_scale = np.clip(luma_scale, 0.0, 1.32)
    c = np.clip(c * luma_scale[..., None], 0.0, 1.0)

    # 2. Gentle emerald-green -> natural earthy olive shift (never crushes blue to zero)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    green_dom = np.clip(g - np.maximum(r * 0.94, b * 1.05), 0.0, 1.0)
    green_mask = smoothstep(0.02, 0.24, green_dom) * smoothstep(0.10, 0.38, sat)
    r_ol = r + green_mask * green_to_olive * g * 0.44
    g_ol = g * (1.0 - green_mask * green_to_olive * 0.06)
    b_ol = b * (1.0 - green_mask * green_to_olive * 0.28)
    c = np.stack([r_ol, g_ol, b_ol], axis=-1)

    # 3. Restrained split toning with strong cool-sea & neutral-sky/silver protection
    luma2 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    w_sh = 1.0 - smoothstep(0.04, 0.34, luma2)
    w_hi = smoothstep(0.58, 0.92, luma2)
    w_mid = np.clip(1.0 - w_sh - w_hi, 0.0, 1.0)

    zone_mult = (
        w_sh[..., None] * np.array(shadow_tint, dtype=np.float64)
        + w_mid[..., None] * np.array(mid_tint, dtype=np.float64)
        + w_hi[..., None] * np.array(hi_tint, dtype=np.float64)
    )

    cool_lean = smoothstep(-0.02, 0.06, c[..., 2] - c[..., 0])
    neutral_hi = (1.0 - smoothstep(0.04, 0.24, sat)) * smoothstep(0.24, 0.68, luma2)
    protect = np.clip(np.maximum(cool_lean * 0.92, neutral_hi * 0.80) * cool_protect, 0.0, 0.95)
    eff_mult = zone_mult * (1.0 - protect[..., None]) + protect[..., None]
    c = c * eff_mult

    # 4. Gentle saturation discipline (tames oversaturated yellow-greens while keeping highlights warm)
    luma3 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    cmax3 = np.maximum(np.maximum(c[..., 0], c[..., 1]), c[..., 2])
    cmin3 = np.minimum(np.minimum(c[..., 0], c[..., 1]), c[..., 2])
    sat3 = np.where(cmax3 > 1e-6, (cmax3 - cmin3) / np.maximum(cmax3, 1e-6), 0.0)
    # Softly compress extreme saturation (>0.75) so grass/path stay painterly instead of neon
    over_sat = smoothstep(0.68, 0.96, sat3)
    sat_w = sat_boost * (1.0 - over_sat * 0.14)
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
