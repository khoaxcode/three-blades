"""Xử lý texture pixel art: crop bỏ góc watermark, làm seamless, chỉnh màu, thu nhỏ 64x64 và giới hạn bảng màu."""

from pathlib import Path
from PIL import Image

RAW_DIR = Path("assets/textures/raw")
OUT_DIR = Path("assets/textures")
TARGET_SIZE = 64
PALETTE_COLORS = 20


def smoothstep(t: float) -> float:
    return t * t * (3.0 - 2.0 * t)


def make_seamless(img: Image.Image, tile_size: int, overlap: int) -> Image.Image:
    """Làm liền mạch hai cạnh đối diện bằng cách hòa trộn vùng chồng lấp."""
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


def adjust_colors(img: Image.Image, name: str) -> Image.Image:
    """Cân chỉnh màu để cỏ xanh olive rõ và đường đất tối, ít bão hòa hơn."""
    if name not in ("grass", "path"):
        return img

    out = img.copy()
    px = out.load()
    w, h = out.size
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if name == "grass":
                # Giảm đỏ, nâng xanh lá để lên đúng tông xanh olive dưới nắng ấm
                r = int(min(255, r * 0.78))
                g = int(min(255, g * 1.18))
                b = int(min(255, b * 0.84))
            elif name == "path":
                # Giảm bão hòa và làm tối đường đất để không bị chói cam
                luma = 0.299 * r + 0.587 * g + 0.114 * b
                r = int(min(255, (luma + (r - luma) * 0.58) * 0.60))
                g = int(min(255, (luma + (g - luma) * 0.58) * 0.60))
                b = int(min(255, (luma + (b - luma) * 0.58) * 0.62))
            px[x, y] = (r, g, b)
    return out


def process_one(name: str, src_path: Path, dst_path: Path) -> None:
    img = Image.open(src_path).convert("RGB")
    side = min(img.size)
    # Lấy vùng 0..62.5% phía trên-trái để tránh watermark góc dưới-phải
    tile_size = int(side * 0.5)
    overlap = int(side * 0.125)

    seamless = make_seamless(img, tile_size, overlap)
    small = seamless.resize((TARGET_SIZE, TARGET_SIZE), Image.Resampling.BOX)
    tuned = adjust_colors(small, name)
    quantized = tuned.quantize(
        colors=PALETTE_COLORS,
        method=Image.Quantize.MEDIANCUT,
        dither=Image.Dither.NONE,
    ).convert("RGB")

    quantized.save(dst_path)
    print(f"Saved {dst_path} ({quantized.size[0]}x{quantized.size[1]}, {PALETTE_COLORS} colors)")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for name in ("grass", "cliff", "rock", "path"):
        matches = list(RAW_DIR.glob(f"{name}.*"))
        if not matches:
            print(f"Missing raw texture: {name}")
            continue
        process_one(name, matches[0], OUT_DIR / f"{name}.png")


if __name__ == "__main__":
    main()
