#!/usr/bin/env python3
"""
Generate a custom 32x32x32 3D color-grading LUT (saved as 1024x32 horizontal strip PNG)
derived from the Titan's Rest concept palette (docs/concepts/titan.png).

Usage:
    python3.14 tools/build_titan_lut.py [--out assets/luts/titan_lut.png]

Design goals:
- Warm espresso-umber shadow toe (eliminates cool blue/violet cast in shadows)
- Sun-drenched golden-olive midtone harmony (pulls cool greens gently toward olive-gold,
  warms earthy browns toward golden ochre)
- Luminous warm-ivory highlight rolloff while preserving airy pale neutral-sage skies
- Neutral-preserving curve near low-saturation greys so knight silver hair / steel armor
  stay natural instead of turning overly yellow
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
    shadow_tint: Tuple[float, float, float] = (1.06, 0.96, 0.72),
    mid_tint: Tuple[float, float, float] = (1.08, 1.02, 0.76),
    hi_tint: Tuple[float, float, float] = (1.02, 1.01, 0.93),
    green_to_olive: float = 0.24,
    contrast_s: float = 0.16,
    sat_boost: float = 1.12,
    toe_crush: float = 0.028,
    neutral_protect: float = 0.42,
) -> np.ndarray:
    """Apply smooth cinematic 3D color grade derived from Titan concept tonal zones."""
    c = np.clip(rgb.astype(np.float64), 0.0, 1.0)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]

    # Perceived luminance & chroma/saturation
    luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
    cmax = np.maximum(np.maximum(r, g), b)
    cmin = np.minimum(np.minimum(r, g), b)
    sat = np.where(cmax > 1e-6, (cmax - cmin) / np.maximum(cmax, 1e-6), 0.0)

    # 1. Gentle S-curve contrast & dark toe anchor matching concept p05=0.053, std=0.207
    # Slight lift in upper-mids + grounded toe in deepest shadows
    toe = np.maximum(luma - toe_crush, 0.0) / max(1.0 - toe_crush, 1e-6)
    s_curve = toe * toe * (3.0 - 2.0 * toe)
    luma_graded = luma * (1.0 - contrast_s) + s_curve * contrast_s
    # Mild midtone brightness lift so sunlit areas reach 0.55-0.72 cleanly
    mid_bell = 4.0 * luma * (1.0 - luma)
    luma_graded = np.clip(luma_graded + 0.028 * mid_bell, 0.0, 1.0)
    luma_scale = np.where(luma > 1e-4, luma_graded / np.maximum(luma, 1e-4), 1.0)
    luma_scale = np.clip(luma_scale, 0.65, 1.35)
    c = np.clip(c * luma_scale[..., None], 0.0, 1.0)

    # 2. Hue-targeted warm-olive foliage harmony:
    # Gently shift cool emerald greens (G > R and G > B) toward concept's golden-olive (#685A28 / #978133)
    # without touching neutral greys or warm skin/fire tones.
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    green_dom = np.clip(g - np.maximum(r, b) * 0.88, 0.0, 1.0)
    green_mask = smoothstep(0.02, 0.24, green_dom) * smoothstep(0.06, 0.35, sat)
    # Transfer portion of green energy into red and trim blue for rich olive gold
    r_ol = r + green_mask * green_to_olive * g * 0.62
    g_ol = g * (1.0 - green_mask * green_to_olive * 0.10)
    b_ol = b * (1.0 - green_mask * green_to_olive * 0.52)
    c = np.stack([r_ol, g_ol, b_ol], axis=-1)

    # 3. Three-zone split toning (Shadows / Midtones / Highlights)
    # Protect low-saturation neutral colors (silver hair, pale sky mist, stone highlights) partially
    luma2 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    w_sh = 1.0 - smoothstep(0.05, 0.38, luma2)
    w_hi = smoothstep(0.58, 0.92, luma2)
    w_mid = np.clip(1.0 - w_sh - w_hi, 0.0, 1.0)

    sh_vec = np.array(shadow_tint, dtype=np.float64)
    mid_vec = np.array(mid_tint, dtype=np.float64)
    hi_vec = np.array(hi_tint, dtype=np.float64)
    zone_mult = (
        w_sh[..., None] * sh_vec
        + w_mid[..., None] * mid_vec
        + w_hi[..., None] * hi_vec
    )

    # Partial neutral protection on high-luminance / low-saturation greys so knight hair & sky mist stay clean
    neutral_w = (1.0 - smoothstep(0.04, 0.28, sat)) * smoothstep(0.25, 0.80, luma2)
    eff_mult = zone_mult * (1.0 - neutral_protect * neutral_w[..., None]) + (neutral_protect * neutral_w[..., None])
    c = c * eff_mult

    # 4. Warm vibrance / saturation boost (stronger in midtones, restrained in near-white highlights)
    luma3 = 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]
    sat_w = 1.0 + (sat_boost - 1.0) * (1.0 - w_hi * 0.82) * (1.0 - neutral_w * 0.5)
    c = luma3[..., None] + (c - luma3[..., None]) * sat_w[..., None]

    # Soft filmic shoulder clamp
    return np.clip(c, 0.0, 1.0)


def build_lut(size: int = 32, **kwargs) -> Image.Image:
    """Build horizontal 3D LUT strip (width = size*size, height = size).
    Slice index z = Blue (0..size-1), x within slice = Red, y = Green.
    Matches Godot ImageTexture3D: texture(lut, vec3(r, g, b)).
    """
    vals = np.linspace(0.0, 1.0, size, dtype=np.float64)
    # Shape: (g=size, b=size, r=size, 3) -> reshape to (size, size*size, 3)
    # Wait: in horizontal strip, x = b * size + r, y = g
    b_grid, g_grid, r_grid = np.meshgrid(vals, vals, vals, indexing="ij")
    # Reorder to (y=g, slice=b, x=r, 3)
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
    parser.add_argument("--green-to-olive", type=float, default=0.24)
    parser.add_argument("--contrast", type=float, default=0.16)
    parser.add_argument("--sat", type=float, default=1.12)
    parser.add_argument("--toe", type=float, default=0.028)
    args = parser.parse_args()

    img = build_lut(
        size=args.size,
        green_to_olive=args.green_to_olive,
        contrast_s=args.contrast,
        sat_boost=args.sat,
        toe_crush=args.toe,
    )
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    img.save(args.out)
    print(f"[LUT] Saved {img.size[0]}x{img.size[1]} ({args.size}^3) 3D LUT -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
