#!/usr/bin/env python3
"""
Side-by-side, 50% overlay, and 6x4 per-cell perceptual difference comparison
between an in-game screenshot and the Titan concept art (docs/concepts/titan.png).

Usage:
    python3.14 tools/compare.py <capture.png> [concept.png] [--out <comparison.png>]
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont

GRID_COLS = 6
GRID_ROWS = 4
COL_LABELS = ["A", "B", "C", "D", "E", "F"]


def srgb_to_linear(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def rgb_to_lab(rgb01: np.ndarray) -> np.ndarray:
    """Convert sRGB in [0, 1] (..., 3) to CIE L*a*b* (D65)."""
    lin = srgb_to_linear(np.clip(rgb01, 0.0, 1.0))
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    x = r * 0.4124564 + g * 0.3575761 + b * 0.1804375
    y = r * 0.2126729 + g * 0.7151522 + b * 0.0721750
    z = r * 0.0193339 + g * 0.1191920 + b * 0.9503041

    x /= 0.95047
    y /= 1.00000
    z /= 1.08883

    eps = 0.008856
    kappa = 903.3

    def f(t: np.ndarray) -> np.ndarray:
        return np.where(t > eps, np.cbrt(t), (kappa * t + 16.0) / 116.0)

    fx, fy, fz = f(x), f(y), f(z)
    L = 116.0 * fy - 16.0
    a = 500.0 * (fx - fy)
    b_ch = 200.0 * (fy - fz)
    return np.stack([L, a, b_ch], axis=-1)


def rgb_to_hex(rgb01: np.ndarray) -> str:
    r, g, b = [int(round(float(np.clip(v, 0.0, 1.0)) * 255.0)) for v in rgb01]
    return f"#{r:02X}{g:02X}{b:02X}"


def luminance_rec709(rgb01: np.ndarray) -> np.ndarray:
    return 0.2126 * rgb01[..., 0] + 0.7152 * rgb01[..., 1] + 0.0722 * rgb01[..., 2]


def rgb_to_saturation(rgb01: np.ndarray) -> np.ndarray:
    cmax = np.max(rgb01, axis=-1)
    cmin = np.min(rgb01, axis=-1)
    return np.where(cmax > 1e-6, (cmax - cmin) / np.maximum(cmax, 1e-6), 0.0)


def sobel_mag(luma: np.ndarray) -> np.ndarray:
    """Simple Sobel edge magnitude for structural similarity per cell."""
    gx = (
        -1.0 * luma[:-2, :-2] + 1.0 * luma[:-2, 2:]
        - 2.0 * luma[1:-1, :-2] + 2.0 * luma[1:-1, 2:]
        - 1.0 * luma[2:, :-2] + 1.0 * luma[2:, 2:]
    )
    gy = (
        -1.0 * luma[:-2, :-2] - 2.0 * luma[:-2, 1:-1] - 1.0 * luma[:-2, 2:]
        + 1.0 * luma[2:, :-2] + 2.0 * luma[2:, 1:-1] + 1.0 * luma[2:, 2:]
    )
    mag = np.sqrt(gx * gx + gy * gy)
    return np.pad(mag, 1, mode="edge")


def kmeans_palette(rgb01: np.ndarray, k: int = 8, seed: int = 42, iters: int = 18) -> List[Tuple[np.ndarray, float]]:
    """Deterministic lightweight k-means in RGB space on downsampled image."""
    flat = rgb01.reshape(-1, 3)
    rng = np.random.default_rng(seed)
    n = flat.shape[0]
    pts = flat[rng.choice(n, size=24000, replace=False)] if n > 24000 else flat

    centers = np.empty((k, 3), dtype=np.float64)
    centers[0] = pts[rng.integers(0, pts.shape[0])]
    for i in range(1, k):
        dists = np.min(np.sum((pts[:, None, :] - centers[None, :i, :]) ** 2, axis=-1), axis=1)
        probs = dists / max(float(np.sum(dists)), 1e-12)
        centers[i] = pts[rng.choice(pts.shape[0], p=probs)]

    labels = np.zeros(pts.shape[0], dtype=np.int32)
    for _ in range(iters):
        d2 = np.sum((pts[:, None, :] - centers[None, :, :]) ** 2, axis=-1)
        labels = np.argmin(d2, axis=1)
        for j in range(k):
            mask = labels == j
            if np.any(mask):
                centers[j] = pts[mask].mean(axis=0)

    counts = np.bincount(labels, minlength=k).astype(np.float64)
    weights = counts / max(float(np.sum(counts)), 1.0)
    order = np.argsort(-weights)
    return [(centers[i], float(weights[i])) for i in order]


def laplacian_sharpness(luma: np.ndarray) -> float:
    if luma.shape[0] < 3 or luma.shape[1] < 3:
        return 0.0
    lap = (
        -4.0 * luma[1:-1, 1:-1]
        + luma[:-2, 1:-1]
        + luma[2:, 1:-1]
        + luma[1:-1, :-2]
        + luma[1:-1, 2:]
    )
    return float(np.std(lap) * 100.0)


def analyze_image(arr01: np.ndarray) -> dict:
    luma = luminance_rec709(arr01)
    sat = rgb_to_saturation(arr01)
    lab = rgb_to_lab(arr01)
    h, w, _ = arr01.shape

    p05, p20, p50, p80, p95 = np.percentile(luma, [5, 20, 50, 80, 95])
    shadow_mask = luma <= p20
    mid_mask = (luma > p20) & (luma < p80)
    hi_mask = luma >= p80

    def tonal_stats(mask: np.ndarray) -> dict:
        if not np.any(mask):
            return {"rgb": np.zeros(3), "hex": "#000000", "lab": np.zeros(3), "luma": 0.0}
        m_rgb = arr01[mask].mean(axis=0)
        m_lab = lab[mask].mean(axis=0)
        return {"rgb": m_rgb, "hex": rgb_to_hex(m_rgb), "lab": m_lab, "luma": float(luma[mask].mean())}

    bands_spec = [
        ("Sky/Horizon (0-16%)", 0.00, 0.16),
        ("Far Sea/Ruins (16-42%)", 0.16, 0.42),
        ("Midground/Titan/Knight (42-76%)", 0.42, 0.76),
        ("Foreground/Cliff (76-100%)", 0.76, 1.00),
    ]
    bands = []
    for name, y0, y1 in bands_spec:
        r0, r1 = int(round(h * y0)), int(round(h * y1))
        sub = arr01[r0:r1]
        sub_l = luma[r0:r1]
        sub_lab = lab[r0:r1]
        sub_sat = sat[r0:r1]
        m_rgb = sub.mean(axis=(0, 1))
        bands.append({
            "name": name,
            "rgb": m_rgb,
            "hex": rgb_to_hex(m_rgb),
            "luma": float(sub_l.mean()),
            "luma_std": float(sub_l.std()),
            "sat": float(sub_sat.mean()),
            "lab": sub_lab.mean(axis=(0, 1)),
            "warmth": float(m_rgb[0] - m_rgb[2]),
            "sharpness": laplacian_sharpness(sub_l),
        })

    dof_top = laplacian_sharpness(luma[0:int(h * 0.14)])
    dof_mid = laplacian_sharpness(luma[int(h * 0.44):int(h * 0.72)])
    dof_bot = laplacian_sharpness(luma[int(h * 0.84):h])

    return {
        "mean_rgb": arr01.mean(axis=(0, 1)),
        "mean_hex": rgb_to_hex(arr01.mean(axis=(0, 1))),
        "mean_lab": lab.mean(axis=(0, 1)),
        "luma_mean": float(luma.mean()),
        "luma_std": float(luma.std()),
        "luma_p05": float(p05),
        "luma_p50": float(p50),
        "luma_p95": float(p95),
        "black_clip": float(np.mean(luma < 0.03) * 100.0),
        "white_clip": float(np.mean(luma > 0.97) * 100.0),
        "sat_mean": float(sat.mean()),
        "warmth": float(arr01[..., 0].mean() - arr01[..., 2].mean()),
        "shadows": tonal_stats(shadow_mask),
        "midtones": tonal_stats(mid_mask),
        "highlights": tonal_stats(hi_mask),
        "bands": bands,
        "palette": kmeans_palette(arr01, k=8),
        "dof": {"top": dof_top, "mid": dof_mid, "bot": dof_bot},
        "luma_hist": np.histogram(luma, bins=32, range=(0.0, 1.0))[0].astype(np.float64),
    }


def analyze_cells(c_arr: np.ndarray, g_arr: np.ndarray) -> Tuple[List[dict], np.ndarray]:
    """Compute per-cell (6x4) Lab Delta-E, luma diff, and edge correlation."""
    h, w, _ = c_arr.shape
    c_lab = rgb_to_lab(c_arr)
    g_lab = rgb_to_lab(g_arr)
    de_map = np.linalg.norm(g_lab - c_lab, axis=-1)

    c_luma = luminance_rec709(c_arr)
    g_luma = luminance_rec709(g_arr)
    c_edge = sobel_mag(c_luma)
    g_edge = sobel_mag(g_luma)

    cells: List[dict] = []
    for row in range(GRID_ROWS):
        y0 = int(round(row * h / GRID_ROWS))
        y1 = int(round((row + 1) * h / GRID_ROWS))
        for col in range(GRID_COLS):
            x0 = int(round(col * w / GRID_COLS))
            x1 = int(round((col + 1) * w / GRID_COLS))
            cid = f"{COL_LABELS[col]}{row + 1}"

            de_mean = float(de_map[y0:y1, x0:x1].mean())
            dl_mean = float(g_luma[y0:y1, x0:x1].mean() - c_luma[y0:y1, x0:x1].mean())
            ce = c_edge[y0:y1, x0:x1].ravel()
            ge = g_edge[y0:y1, x0:x1].ravel()
            if ce.std() > 1e-6 and ge.std() > 1e-6:
                edge_corr = float(np.corrcoef(ce, ge)[0, 1])
            else:
                edge_corr = 0.0
            # Combined error prioritizes color mismatch and missing/misaligned structures
            combined = de_mean + max(0.0, 1.0 - edge_corr) * 18.0
            cells.append({
                "id": cid,
                "row": row,
                "col": col,
                "dE": de_mean,
                "dL": dl_mean,
                "edge_corr": edge_corr,
                "combined": combined,
                "c_hex": rgb_to_hex(c_arr[y0:y1, x0:x1].mean(axis=(0, 1))),
                "g_hex": rgb_to_hex(g_arr[y0:y1, x0:x1].mean(axis=(0, 1))),
            })
    return cells, de_map


def palette_distance(pal_a: List[Tuple[np.ndarray, float]], pal_b: List[Tuple[np.ndarray, float]]) -> float:
    labs_a = np.array([rgb_to_lab(c) for c, _ in pal_a])
    labs_b = np.array([rgb_to_lab(c) for c, _ in pal_b])
    wa = np.array([w for _, w in pal_a])
    wb = np.array([w for _, w in pal_b])
    dist_mat = np.sqrt(np.sum((labs_a[:, None, :] - labs_b[None, :, :]) ** 2, axis=-1))
    a_to_b = float(np.sum(wa * np.min(dist_mat, axis=1)))
    b_to_a = float(np.sum(wb * np.min(dist_mat, axis=0)))
    return 0.5 * (a_to_b + b_to_a)


def load_font(size: int) -> ImageFont.ImageFont:
    candidates = [
        "C:/Windows/Fonts/consola.ttf",
        "C:/Windows/Fonts/segoeui.ttf",
        "C:/Windows/Fonts/arial.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                pass
    return ImageFont.load_default()


def draw_grid_overlay(draw: ImageDraw.ImageDraw, x0: int, y0: int, w: int, h: int, color=(255, 255, 255, 110), label: bool = False, font=None) -> None:
    for col in range(1, GRID_COLS):
        x = x0 + int(round(col * w / GRID_COLS))
        draw.line([(x, y0), (x, y0 + h)], fill=color, width=1)
    for row in range(1, GRID_ROWS):
        y = y0 + int(round(row * h / GRID_ROWS))
        draw.line([(x0, y), (x0 + w, y)], fill=color, width=1)
    if label and font is not None:
        for row in range(GRID_ROWS):
            for col in range(GRID_COLS):
                cx = x0 + int(round(col * w / GRID_COLS)) + 6
                cy = y0 + int(round(row * h / GRID_ROWS)) + 4
                cid = f"{COL_LABELS[col]}{row + 1}"
                draw.rectangle([cx - 2, cy - 1, cx + 26, cy + 17], fill=(0, 0, 0, 150))
                draw.text((cx, cy), cid, fill=(255, 240, 180), font=font)


def heat_colormap(norm01: np.ndarray) -> np.ndarray:
    """Perceptually clear dark-blue -> emerald -> amber -> bright-red heatmap."""
    t = np.clip(norm01, 0.0, 1.0)
    r = np.clip(1.6 * t - 0.15, 0.0, 1.0)
    g = np.clip(np.where(t < 0.55, t * 1.65, 1.85 - t * 1.85), 0.0, 1.0)
    b = np.clip(np.where(t < 0.45, 0.75 - t * 1.2, 0.05), 0.0, 1.0)
    return np.stack([r, g, b], axis=-1)


def build_side_by_side(
    concept_img: Image.Image,
    capture_img: Image.Image,
    c_stats: dict,
    g_stats: dict,
    summary_lines: List[str],
    out_path: str,
) -> None:
    panel_w, panel_h = 960, 540
    header_h = 38
    footer_h = 190
    total_w = panel_w * 2
    total_h = header_h + panel_h + footer_h

    canvas = Image.new("RGB", (total_w, total_h), (18, 20, 24))
    draw = ImageDraw.Draw(canvas)
    font_title = load_font(18)
    font_small = load_font(14)

    c_resized = concept_img.resize((panel_w, panel_h), Image.Resampling.LANCZOS)
    g_resized = capture_img.resize((panel_w, panel_h), Image.Resampling.LANCZOS)

    canvas.paste(c_resized, (0, header_h))
    canvas.paste(g_resized, (panel_w, header_h))

    # Subtle 6x4 grid ticks on outer borders
    tick_col = (240, 230, 190)
    for col in range(1, GRID_COLS):
        tx = int(round(col * panel_w / GRID_COLS))
        for off in (0, panel_w):
            draw.line([(off + tx, header_h), (off + tx, header_h + 10)], fill=tick_col, width=1)
            draw.line([(off + tx, header_h + panel_h - 10), (off + tx, header_h + panel_h)], fill=tick_col, width=1)
    for row in range(1, GRID_ROWS):
        ty = header_h + int(round(row * panel_h / GRID_ROWS))
        for off in (0, panel_w):
            draw.line([(off, ty), (off + 10, ty)], fill=tick_col, width=1)
            draw.line([(off + panel_w - 10, ty), (off + panel_w, ty)], fill=tick_col, width=1)

    draw.line([(panel_w, 0), (panel_w, header_h + panel_h)], fill=(70, 74, 82), width=2)
    draw.line([(0, header_h + panel_h), (total_w, header_h + panel_h)], fill=(70, 74, 82), width=2)

    draw.text((14, 9), "CONCEPT TARGET (docs/concepts/titan.png)", fill=(242, 224, 184), font=font_title)
    draw.text((panel_w + 14, 9), "IN-GAME CAPTURE (scenes/main.tscn)", fill=(198, 232, 255), font=font_title)

    y_pal = header_h + panel_h + 14
    draw.text((14, y_pal), "Concept Palette (top 8):", fill=(210, 210, 210), font=font_small)
    draw.text((panel_w + 14, y_pal), "Capture Palette (top 8):", fill=(210, 210, 210), font=font_small)

    for side_idx, stats in enumerate([c_stats, g_stats]):
        x0 = 14 + side_idx * panel_w
        y0 = y_pal + 22
        strip_w = panel_w - 28
        cur_x = x0
        for rgb, weight in stats["palette"]:
            seg_w = max(24, int(round(strip_w * weight)))
            x1 = min(x0 + strip_w, cur_x + seg_w)
            col = tuple(int(round(v * 255)) for v in rgb)
            draw.rectangle([cur_x, y0, x1, y0 + 28], fill=col, outline=(30, 30, 34))
            cur_x = x1
        swatch_x = x0
        for rgb, weight in stats["palette"][:6]:
            col = tuple(int(round(v * 255)) for v in rgb)
            draw.rectangle([swatch_x, y0 + 36, swatch_x + 14, y0 + 50], fill=col, outline=(180, 180, 180))
            draw.text((swatch_x + 18, y0 + 35), f"{rgb_to_hex(rgb)} {weight * 100:.0f}%", fill=(200, 200, 205), font=font_small)
            swatch_x += 155

    y_txt = y_pal + 84
    for i, line in enumerate(summary_lines[:5]):
        draw.text((14, y_txt + i * 19), line, fill=(228, 232, 238), font=font_small)

    hx0, hy0, hw, hh = total_w - 340, y_pal + 82, 320, 88
    draw.rectangle([hx0, hy0, hx0 + hw, hy0 + hh], fill=(26, 28, 34), outline=(72, 76, 86))
    ch = c_stats["luma_hist"] / max(float(c_stats["luma_hist"].max()), 1.0)
    gh = g_stats["luma_hist"] / max(float(g_stats["luma_hist"].max()), 1.0)
    bins = len(ch)
    bw = hw / bins
    for b in range(bins):
        bx = int(hx0 + b * bw)
        bx1 = int(hx0 + (b + 1) * bw) - 1
        cy = int(hy0 + hh - ch[b] * (hh - 14))
        gy = int(hy0 + hh - gh[b] * (hh - 14))
        draw.rectangle([bx, cy, bx1, hy0 + hh], fill=(215, 175, 95))
        draw.line([(bx, gy), (bx1, gy)], fill=(100, 205, 255), width=2)
    draw.text((hx0 + 6, hy0 + 3), "Luma Hist: Gold=Concept  Cyan=Game", fill=(210, 214, 222), font=font_small)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    canvas.save(out_path)


def build_overlay(concept_img: Image.Image, capture_img: Image.Image, out_path: str) -> None:
    size = (1280, 720)
    c_res = concept_img.resize(size, Image.Resampling.LANCZOS).convert("RGBA")
    g_res = capture_img.resize(size, Image.Resampling.LANCZOS).convert("RGBA")
    blended = Image.blend(c_res, g_res, 0.5)

    overlay_layer = Image.new("RGBA", size, (0, 0, 0, 0))
    odraw = ImageDraw.Draw(overlay_layer)
    font = load_font(15)
    draw_grid_overlay(odraw, 0, 0, size[0], size[1], color=(255, 240, 170, 125), label=True, font=font)

    # Top title banner
    odraw.rectangle([0, 0, size[0], 26], fill=(12, 14, 18, 175))
    odraw.text((10, 4), "50% OVERLAY: CONCEPT + CAPTURE  |  6x4 Grid (A1..F4) — Check horizon, path, Titan, sword, temple & camp alignment", fill=(242, 232, 198, 255), font=font)

    final = Image.alpha_composite(blended, overlay_layer).convert("RGB")
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    final.save(out_path)


def build_celldiff(
    c_arr: np.ndarray,
    g_arr: np.ndarray,
    de_map: np.ndarray,
    cells: List[dict],
    out_path: str,
) -> None:
    size = (1280, 720)
    h, w = size[1], size[0]

    # Upscale Delta-E heatmap (clipped at dE=55 for high visual contrast)
    de_norm = np.clip(de_map / 55.0, 0.0, 1.0)
    heat_rgb = (heat_colormap(de_norm) * 255.0).astype(np.uint8)
    heat_img = Image.fromarray(heat_rgb, mode="RGB").resize(size, Image.Resampling.BILINEAR)
    g_base = Image.fromarray((np.clip(g_arr, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGB").resize(size, Image.Resampling.BILINEAR)
    comp = Image.blend(g_base, heat_img, 0.62).convert("RGBA")

    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    font_id = load_font(16)
    font_sm = load_font(13)

    worst_ids = {c["id"] for c in sorted(cells, key=lambda item: -item["combined"])[:3]}

    for c in cells:
        x0 = int(round(c["col"] * w / GRID_COLS))
        x1 = int(round((c["col"] + 1) * w / GRID_COLS))
        y0 = int(round(c["row"] * h / GRID_ROWS))
        y1 = int(round((c["row"] + 1) * h / GRID_ROWS))
        is_worst = c["id"] in worst_ids
        border_col = (255, 56, 56, 255) if is_worst else (255, 255, 255, 130)
        draw.rectangle([x0, y0, x1 - 1, y1 - 1], outline=border_col, width=4 if is_worst else 1)

        # Compact stats badge
        badge_bg = (160, 18, 18, 210) if is_worst else (10, 12, 16, 185)
        draw.rectangle([x0 + 5, y0 + 5, x0 + 132, y0 + 62], fill=badge_bg)
        tag = f"{c['id']} [WORST]" if is_worst else c["id"]
        draw.text((x0 + 10, y0 + 8), tag, fill=(255, 235, 150) if is_worst else (240, 244, 250), font=font_id)
        draw.text((x0 + 10, y0 + 27), f"dE:{c['dE']:4.1f} dL:{c['dL']:+.2f}", fill=(235, 238, 245), font=font_sm)
        draw.text((x0 + 10, y0 + 43), f"edge_r:{c['edge_corr']:+.2f}", fill=(195, 228, 255), font=font_sm)

    draw.rectangle([0, h - 24, w, h], fill=(12, 14, 18, 200))
    draw.text((10, h - 20), "6x4 PER-CELL DIFF (Blue=Close, Yellow=Diff, Red=Large dE)  |  Red border = Top 3 Worst Cells by combined (dE + edge mismatch)  |  Note: Ignore Gemini mark in F4", fill=(235, 235, 240), font=font_sm)

    final = Image.alpha_composite(comp, layer).convert("RGB")
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    final.save(out_path)


def main() -> int:
    parser = argparse.ArgumentParser(description="Compare in-game capture against Titan concept art.")
    parser.add_argument("capture", help="Path to in-game capture PNG")
    parser.add_argument("concept", nargs="?", default="docs/concepts/titan.png", help="Path to concept PNG")
    parser.add_argument("--out", default="", help="Output path for side-by-side comparison PNG")
    args = parser.parse_args()

    if not os.path.exists(args.capture):
        print(f"[COMPARE] Capture file not found: {args.capture}", file=sys.stderr)
        return 1
    if not os.path.exists(args.concept):
        print(f"[COMPARE] Concept file not found: {args.concept}", file=sys.stderr)
        return 1

    concept_img = Image.open(args.concept).convert("RGB")
    capture_img = Image.open(args.capture).convert("RGB")

    work_size = (960, 540)
    c_arr = np.asarray(concept_img.resize(work_size, Image.Resampling.LANCZOS), dtype=np.float64) / 255.0
    g_arr = np.asarray(capture_img.resize(work_size, Image.Resampling.LANCZOS), dtype=np.float64) / 255.0

    c_stats = analyze_image(c_arr)
    g_stats = analyze_image(g_arr)
    cells, de_map = analyze_cells(c_arr, g_arr)

    mean_de = float(np.linalg.norm(g_stats["mean_lab"] - c_stats["mean_lab"]))
    pal_de = palette_distance(c_stats["palette"], g_stats["palette"])
    luma_diff = g_stats["luma_mean"] - c_stats["luma_mean"]
    contrast_diff = g_stats["luma_std"] - c_stats["luma_std"]
    sat_diff = g_stats["sat_mean"] - c_stats["sat_mean"]
    warmth_diff = g_stats["warmth"] - c_stats["warmth"]
    pix_de_mean = float(de_map.mean())
    edge_corr_mean = float(np.mean([c["edge_corr"] for c in cells]))

    ch_n = c_stats["luma_hist"] / max(float(c_stats["luma_hist"].sum()), 1.0)
    gh_n = g_stats["luma_hist"] / max(float(g_stats["luma_hist"].sum()), 1.0)
    hist_l1 = float(np.sum(np.abs(ch_n - gh_n)))

    sh_de = float(np.linalg.norm(g_stats["shadows"]["lab"] - c_stats["shadows"]["lab"]))
    mid_de = float(np.linalg.norm(g_stats["midtones"]["lab"] - c_stats["midtones"]["lab"]))
    hi_de = float(np.linalg.norm(g_stats["highlights"]["lab"] - c_stats["highlights"]["lab"]))

    print("=" * 78)
    print(f"COMPARE REPORT | Capture: {args.capture} vs Concept: {args.concept}")
    print("=" * 78)
    print(f"Global Luminance  | Concept: mean={c_stats['luma_mean']:.3f} std={c_stats['luma_std']:.3f} "
          f"(p05={c_stats['luma_p05']:.3f}, p50={c_stats['luma_p50']:.3f}, p95={c_stats['luma_p95']:.3f})")
    print(f"                  | Capture: mean={g_stats['luma_mean']:.3f} std={g_stats['luma_std']:.3f} "
          f"(p05={g_stats['luma_p05']:.3f}, p50={g_stats['luma_p50']:.3f}, p95={g_stats['luma_p95']:.3f})")
    print(f"                  | Delta:   mean={luma_diff:+.3f}  std={contrast_diff:+.3f}  hist_L1={hist_l1:.3f}  "
          f"clipB={g_stats['black_clip']:.1f}% (c:{c_stats['black_clip']:.1f}%)  clipW={g_stats['white_clip']:.1f}% (c:{c_stats['white_clip']:.1f}%)")
    print("-" * 78)
    print(f"Global Color/Lab  | Concept: {c_stats['mean_hex']} Lab=({c_stats['mean_lab'][0]:.1f}, {c_stats['mean_lab'][1]:+.1f}, {c_stats['mean_lab'][2]:+.1f}) "
          f"sat={c_stats['sat_mean']:.3f} R-B={c_stats['warmth']:+.3f}")
    print(f"                  | Capture: {g_stats['mean_hex']} Lab=({g_stats['mean_lab'][0]:.1f}, {g_stats['mean_lab'][1]:+.1f}, {g_stats['mean_lab'][2]:+.1f}) "
          f"sat={g_stats['sat_mean']:.3f} R-B={g_stats['warmth']:+.3f}")
    print(f"                  | Mean dE={mean_de:.2f}  Pix dE={pix_de_mean:.2f}  Palette dE={pal_de:.2f}  EdgeCorr={edge_corr_mean:+.3f}  dSat={sat_diff:+.3f}  dWarmth={warmth_diff:+.3f}")
    print("-" * 78)
    print("Tonal Zones (Shadows 0-20% / Midtones 20-80% / Highlights 80-100%):")
    for key, label, de_val in [
        ("shadows", "Shadows   ", sh_de),
        ("midtones", "Midtones  ", mid_de),
        ("highlights", "Highlights", hi_de),
    ]:
        cs, gs = c_stats[key], g_stats[key]
        print(f"  {label} | Concept: {cs['hex']} L={cs['luma']:.3f} a={cs['lab'][1]:+.1f} b={cs['lab'][2]:+.1f} "
              f"| Capture: {gs['hex']} L={gs['luma']:.3f} a={gs['lab'][1]:+.1f} b={gs['lab'][2]:+.1f} | dE={de_val:.1f}")
    print("-" * 78)
    print("Regional Bands (Top -> Bottom):")
    for cb, gb in zip(c_stats["bands"], g_stats["bands"]):
        bde = float(np.linalg.norm(gb["lab"] - cb["lab"]))
        print(f"  {cb['name']:32s} | C:{cb['hex']} L={cb['luma']:.3f} sat={cb['sat']:.2f} "
              f"| G:{gb['hex']} L={gb['luma']:.3f} sat={gb['sat']:.2f} | dL={gb['luma']-cb['luma']:+.3f} dE={bde:.1f}")
    print("-" * 78)
    print("Depth-of-Field / Tilt-Shift Sharpness (Laplacian std x100; lower = softer):")
    cd, gd = c_stats["dof"], g_stats["dof"]
    print(f"  Concept | Top(far)={cd['top']:.2f}  Mid(sharp)={cd['mid']:.2f}  Bot(near)={cd['bot']:.2f}  "
          f"ratio(far/mid)={cd['top']/max(cd['mid'],1e-4):.2f}  ratio(near/mid)={cd['bot']/max(cd['mid'],1e-4):.2f}")
    print(f"  Capture | Top(far)={gd['top']:.2f}  Mid(sharp)={gd['mid']:.2f}  Bot(near)={gd['bot']:.2f}  "
          f"ratio(far/mid)={gd['top']/max(gd['mid'],1e-4):.2f}  ratio(near/mid)={gd['bot']/max(gd['mid'],1e-4):.2f}")
    print("-" * 78)
    print("6x4 Per-Cell Ranking (Worst -> Best):")
    ranked = sorted(cells, key=lambda item: -item["combined"])
    for c in ranked[:8]:
        print(f"  {c['id']} | comb={c['combined']:5.1f}  dE={c['dE']:4.1f}  dL={c['dL']:+.3f}  edge_r={c['edge_corr']:+.2f}  C:{c['c_hex']} -> G:{c['g_hex']}")
    print("=" * 78)

    out_path = args.out
    if not out_path:
        base, _ = os.path.splitext(args.capture)
        out_path = f"{base}_compare.png"
    else:
        base = out_path[:-12] if out_path.endswith("_compare.png") else os.path.splitext(out_path)[0]

    overlay_path = f"{base}_overlay.png"
    celldiff_path = f"{base}_celldiff.png"
    metrics_path = f"{base}_metrics.json"

    summary_lines = [
        f"Global Luma: Concept {c_stats['luma_mean']:.3f} (std {c_stats['luma_std']:.3f}) vs Game {g_stats['luma_mean']:.3f} (std {g_stats['luma_std']:.3f})  [dL {luma_diff:+.3f}, HistL1 {hist_l1:.3f}]",
        f"Color: Mean dE={mean_de:.1f}  Pix dE={pix_de_mean:.1f}  Palette dE={pal_de:.1f}  EdgeCorr={edge_corr_mean:+.3f}  Warmth(R-B): C={c_stats['warmth']:+.3f} G={g_stats['warmth']:+.3f}",
        f"Tones dE: Shadows={sh_de:.1f} (C:{c_stats['shadows']['hex']} G:{g_stats['shadows']['hex']}) | Mid={mid_de:.1f} | Highlights={hi_de:.1f} (C:{c_stats['highlights']['hex']} G:{g_stats['highlights']['hex']})",
        f"Worst 3 cells: " + ", ".join(f"{c['id']}(dE {c['dE']:.1f}/e {c['edge_corr']:+.2f})" for c in ranked[:3]) + f" | Bands dL: Sky={g_stats['bands'][0]['luma']-c_stats['bands'][0]['luma']:+.3f}",
        f"Tilt-Shift Sharpness (far/mid/near): Concept {cd['top']:.1f}/{cd['mid']:.1f}/{cd['bot']:.1f}  vs  Game {gd['top']:.1f}/{gd['mid']:.1f}/{gd['bot']:.1f}",
    ]

    build_side_by_side(concept_img, capture_img, c_stats, g_stats, summary_lines, out_path)
    build_overlay(concept_img, capture_img, overlay_path)
    build_celldiff(c_arr, g_arr, de_map, cells, celldiff_path)

    metrics = {
        "capture": args.capture,
        "global_luma_concept": c_stats["luma_mean"],
        "global_luma_capture": g_stats["luma_mean"],
        "luma_std_capture": g_stats["luma_std"],
        "hist_l1": hist_l1,
        "mean_de": mean_de,
        "pixel_de_mean": pix_de_mean,
        "palette_de": pal_de,
        "edge_corr_mean": edge_corr_mean,
        "sat_capture": g_stats["sat_mean"],
        "warmth_capture": g_stats["warmth"],
        "shadows_de": sh_de,
        "midtones_de": mid_de,
        "highlights_de": hi_de,
        "dof_far_mid_ratio": gd["top"] / max(gd["mid"], 1e-4),
        "dof_near_mid_ratio": gd["bot"] / max(gd["mid"], 1e-4),
        "worst_3_cells": [c["id"] for c in ranked[:3]],
        "cells": cells,
    }
    os.makedirs(os.path.dirname(os.path.abspath(metrics_path)), exist_ok=True)
    with open(metrics_path, "w", encoding="utf-8") as fh:
        json.dump(metrics, fh, indent=2)

    print(f"[COMPARE] Side-by-side -> {out_path}")
    print(f"[COMPARE] 50% Overlay  -> {overlay_path}")
    print(f"[COMPARE] 6x4 Celldiff -> {celldiff_path}")
    print(f"[COMPARE] Metrics JSON -> {metrics_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
