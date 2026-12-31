#!/usr/bin/env python3
"""
Generate a custom 32x32x32 3D color-grading LUT (saved as 1024x32 horizontal strip PNG)
derived from the Titan's Rest concept palette (docs/concepts/titan.png).

Round 3 calibration:
- Grounded espresso-umber black toe (#1E1809) + punchy midtone clarity
- Warm golden-olive foliage & sunlit golden ochre highlights (Lab b ~ +24..+28)
- Preserves cool coastal slate-blue/sage ocean & crisp silver-cream sky
- Preserves natural neutral silver/charcoal tones on the knight sprite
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
    shadow_tint: Tuple[float, float, float] = (1.03, 0.96, 0.78),
    mid_tint: Tuple[float, float, float] = (1.05, 1.00, 0.85),
    hi_tint: Tuple[float, float, float] = (1.03, 1.00, 0.90),
    green_to_olive: float = 0.25,
    contrast_s: float = 0.23,
    mid_gamma: float = 0.97,
    sat_boost: float = 1.11,
    toe_crush: float = 0.032,
    cool_protect: float = 0.80,
) -> np.ndarray:
    c = np.clip(rgb.astype(np.float64), 0.0, 1.0)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]

    luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
    cmax = np.maximum(np.maximum(r, g), b)
    cmin = np.minimum(np.minimum(r, g), b)
    sat = np.where(cmax > 1e-6, (cmax - cmin) / np.maximum(cmax, 1e-6), 0.0)

    # 1. Grounded shadow toe + lifted upper-mid punch
    toe = np.maximum(luma - toe_crush, 0.0) / max(1.0 - toe_crush, 1e-6)
    gam = np.power(np.clip(toe, 0.0, 1.0), mid_gamma)
    s_curve = gam * gam * (3.0 - 2.0 * gam)
    luma_graded = gam * (1.0 - contrast_s) + s_curve * contrast_s
    luma_scale = np.where(luma > 1e-4, luma_graded / np.maximum(luma, 1e-4), 0.0)
    luma_scale = np.clip(luma_scale, 0.0, 1.38)
    c = np.clip(c * luma_scale[..., None], 0.0, 1.0)

    # 2. Targeted emerald-green -> warm golden-olive shift (leaves slate-blue sea & grey sky clean)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    green_dom = np.clip(g - np.maximum(r * 0.90, b * 1.06), 0.0, 1.0)
    green_mask = smoothstep(0.015, 0.22, green_dom) * smoothstep(0.08, 0.34, sat)
    r_ol = r + green_mask * green_to_olive * g * 0.58
    g_ol = g * (1.0 - green_mask * green_to_olive * 0.07)
    b_ol = b * (1.0 - green_mask * green_to_olive * 0.50)
    c = np.stack([r_ol, g_ol, b_ol], axis=-1)

    # 3. Three-zone split toning with cool-sea / neutral-sky / silver-hair protection
    luma2 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    w_sh = 1.0 - smoothstep(0.04, 0.32, luma2)
    w_hi = smoothstep(0.58, 0.92, luma2)
    w_mid = np.clip(1.0 - w_sh - w_hi, 0.0, 1.0)

    zone_mult = (
        w_sh[..., None] * np.array(shadow_tint, dtype=np.float64)
        + w_mid[..., None] * np.array(mid_tint, dtype=np.float64)
        + w_hi[..., None] * np.array(hi_tint, dtype=np.float64)
    )

    cool_lean = smoothstep(-0.015, 0.07, c[..., 2] - c[..., 0])
    neutral_hi = (1.0 - smoothstep(0.04, 0.22, sat)) * smoothstep(0.28, 0.72, luma2)
    protect = np.clip(np.maximum(cool_lean * 0.90, neutral_hi * 0.78) * cool_protect, 0.0, 0.94)
    eff_mult = zone_mult * (1.0 - protect[..., None]) + protect[..., None]
    c = c * eff_mult

    # 4. Controlled warm vibrance boost in sunlit midtones
    luma3 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    sat_w = 1.0 + (sat_boost - 1.0) * (1.0 - w_hi * 0.80) * (1.0 - protect * 0.80)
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
