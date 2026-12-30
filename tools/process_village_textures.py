"""Xử lý texture nhà làng (roof, wood, plaster, stonewall, cobble) theo đúng chuẩn terrain:
- Cắt vùng sạch bỏ watermark góc dưới-phải, làm liền mạch (seamless).
- Thu nhỏ 64x64 px (1 tile = 2 m -> đúng 32 px/m).
- Cân màu ấm dịu và lượng tử hóa theo bảng màu giới hạn dùng chung với địa hình (grass, cliff, path, rock).
"""

import sys
from pathlib import Path
from PIL import Image, ImageEnhance

TERRAIN_DIR = Path("assets/textures")
VILLAGE_DIR = Path("assets/textures/village")
TARGET_SIZE = 64
PALETTE_COLORS = 18


def smoothstep(t: float) -> float:
    return t * t * (3.0 - 2.0 * t)


def make_seamless(img: Image.Image, tile_size: int, overlap: int) -> Image.Image:
    """Làm liền mạch hai cạnh đối diện bằng cách hòa trộn vùng chồng lấp (y hệt process_textures.py)."""
    src = img.crop((0, 0, tile_size + overlap, tile_size + overlap)).load()

    horiz = Image.new("RGB", (tile_size, tile_size + overlap))
    hp = horiz.load()
    for y in range(tile_size + overlap):
        for x in range(tile_size):
            if x < overlap:
                t = smoothstep(x / overlap)
                r1, g1, b1 = src[tile_size + x, y]
                r2, g2, b2 = src[x, y]
                hp[x, y] = (
                    int(r1 + (r2 - r1) * t),
                    int(g1 + (g2 - g1) * t),
                    int(b1 + (b2 - b1) * t),
                )
            else:
                hp[x, y] = src[x, y]

    out = Image.new("RGB", (tile_size, tile_size))
    op = out.load()
    for y in range(tile_size):
        for x in range(tile_size):
            if y < overlap:
                t = smoothstep(y / overlap)
                r1, g1, b1 = hp[x, tile_size + y]
                r2, g2, b2 = hp[x, y]
                op[x, y] = (
                    int(r1 + (r2 - r1) * t),
                    int(g1 + (g2 - g1) * t),
                    int(b1 + (b2 - b1) * t),
                )
            else:
                op[x, y] = hp[x, y]
    return out


def load_terrain_palette() -> list[tuple[int, int, int]]:
    """Thu thập toàn bộ màu gốc từ 4 texture địa hình để làm mốc hòa màu chung."""
    colors: set[tuple[int, int, int]] = set()
    for name in ("grass", "cliff", "path", "rock"):
        p = TERRAIN_DIR / f"{name}.png"
        if p.exists():
            im = Image.open(p).convert("RGB")
            colors.update(im.get_flattened_data() if hasattr(im, "get_flattened_data") else im.getdata())
    return sorted(colors)


def nearest_color(rgb: tuple[int, int, int], pal: list[tuple[int, int, int]]) -> tuple[int, int, int]:
    r, g, b = rgb
    best = pal[0]
    best_d = 10**9
    for pr, pg, pb in pal:
        # Khoảng cách màu có trọng số cảm nhận mắt người (Redmean)
        dr = r - pr
        dg = g - pg
        db = b - pb
        d = 2 * dr * dr + 4 * dg * dg + 3 * db * db
        if d < best_d:
            best_d = d
            best = (pr, pg, pb)
    return best


def harmonize_to_terrain(img: Image.Image, name: str, terrain_pal: list[tuple[int, int, int]]) -> Image.Image:
    """Kéo sắc độ và độ sáng hòa nhập bảng màu địa hình (tránh chói hoặc lệch tông)."""
    if name == "plaster":
        img = ImageEnhance.Contrast(img).enhance(1.18)
        img = ImageEnhance.Color(img).enhance(0.90)
    elif name == "roof":
        img = ImageEnhance.Contrast(img).enhance(1.15)
        img = ImageEnhance.Color(img).enhance(0.86)
    elif name == "wood":
        img = ImageEnhance.Contrast(img).enhance(1.24)
        img = ImageEnhance.Color(img).enhance(1.06)
    elif name == "stonewall":
        img = ImageEnhance.Contrast(img).enhance(1.18)
        img = ImageEnhance.Color(img).enhance(0.95)
    elif name == "cobble":
        # Giảm tương phản để mặt quảng trường đá cuội dịu mắt, không bị rối hạt khi lát diện rộng
        img = ImageEnhance.Contrast(img).enhance(0.72)
        img = ImageEnhance.Color(img).enhance(0.86)

    out = img.copy()
    px = out.load()
    w, h = out.size

    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if name == "plaster":
                # Hạ độ chói vữa từ ~225 xuống tông kem ấm đất (~148) để không cháy sáng dưới nắng
                r = int(min(255, r * 0.69 + 4))
                g = int(min(255, g * 0.66 + 2))
                b = int(min(255, b * 0.59))
                blend = 0.22
            elif name == "roof":
                # Ngói đất nung trầm ấm, giữ rêu xanh olive ăn nhập mặt cỏ
                if g > r * 0.85 and g > b * 1.15:
                    # Vùng rêu trên ngói kéo hẳn về tông xanh olive của cỏ
                    r = int(min(255, r * 0.85))
                    g = int(min(255, g * 1.02))
                    b = int(min(255, b * 0.80))
                    blend = 0.65
                else:
                    r = int(min(255, r * 0.86))
                    g = int(min(255, g * 0.81))
                    b = int(min(255, b * 0.78))
                    blend = 0.24
            elif name == "wood":
                # Gỗ sồi ấm sáng hơn ~30% để các đường ghép ván và vân gỗ đọc rõ
                r = int(min(255, r * 1.46 + 14))
                g = int(min(255, g * 1.38 + 10))
                b = int(min(255, b * 1.24 + 5))
                blend = 0.24
            elif name == "cobble":
                # Đá cuội quảng trường dịu tương phản: nâng khe mạch tối nhẹ và nén dải sáng về tông đá ấm hài hòa
                if g > r * 0.98 and g > b * 1.18:
                    r = int(min(255, r * 0.90 + 14))
                    g = int(min(255, g * 1.02 + 14))
                    b = int(min(255, b * 0.84 + 10))
                    blend = 0.46
                else:
                    r = int(min(255, r * 0.86 + 26))
                    g = int(min(255, g * 0.84 + 24))
                    b = int(min(255, b * 0.80 + 20))
                    blend = 0.36
            else:
                # Tường đá nền sáng rõ hơn, vẫn giữ rêu xanh olive ăn nhập mặt cỏ
                if g > r * 0.98 and g > b * 1.18:
                    r = int(min(255, r * 0.96 + 4))
                    g = int(min(255, g * 1.10 + 4))
                    b = int(min(255, b * 0.88 + 2))
                    blend = 0.50
                else:
                    r = int(min(255, r * 1.16 + 10))
                    g = int(min(255, g * 1.14 + 9))
                    b = int(min(255, b * 1.09 + 7))
                    blend = 0.34

            tr, tg, tb = nearest_color((r, g, b), terrain_pal)
            nr = int(round(r + (tr - r) * blend))
            ng = int(round(g + (tg - g) * blend))
            nb = int(round(b + (tb - b) * blend))
            px[x, y] = (
                max(0, min(255, nr)),
                max(0, min(255, ng)),
                max(0, min(255, nb)),
            )
    return out


def process_one(name: str, terrain_pal: list[tuple[int, int, int]]) -> None:
    src_path = VILLAGE_DIR / f"{name}.webp"
    dst_path = VILLAGE_DIR / f"{name}.png"
    img = Image.open(src_path).convert("RGB")
    side = min(img.size)

    # Cắt vùng sạch bỏ watermark góc dưới-phải; stonewall/cobble lấy 720 px cho cỡ đá vừa tỉ lệ 32 px/m
    tile_size = 720 if name in ("stonewall", "cobble") else int(side * 0.5)
    overlap = int(side * 0.125)
    seamless = make_seamless(img, tile_size, overlap)
    small = seamless.resize((TARGET_SIZE, TARGET_SIZE), Image.Resampling.BOX)
    tuned = harmonize_to_terrain(small, name, terrain_pal)

    quantized = tuned.quantize(
        colors=PALETTE_COLORS,
        method=Image.Quantize.MEDIANCUT,
        dither=Image.Dither.NONE,
    ).convert("RGB")

    quantized.save(dst_path)
    px = list(quantized.get_flattened_data() if hasattr(quantized, "get_flattened_data") else quantized.getdata())
    avg = tuple(round(sum(c[i] for c in px) / len(px)) for i in range(3))
    print(f"Saved {dst_path} ({quantized.size[0]}x{quantized.size[1]}, {len(set(px))} colors, avg={avg})")


def main() -> None:
    terrain_pal = load_terrain_palette()
    print(f"Loaded {len(terrain_pal)} shared terrain palette colors")
    targets = sys.argv[1:] if len(sys.argv) > 1 else ["roof", "wood", "plaster", "stonewall", "cobble"]
    for name in targets:
        process_one(name, terrain_pal)


if __name__ == "__main__":
    main()
