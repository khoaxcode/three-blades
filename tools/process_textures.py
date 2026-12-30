"""Xử lý texture pixel art: crop bỏ góc watermark, làm seamless, thu nhỏ 64x64 và giới hạn bảng màu."""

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

    # Hòa trộn theo chiều ngang (cạnh phải đè mượt lên cạnh trái)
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

    # Hòa trộn theo chiều dọc (cạnh dưới đè mượt lên cạnh trên)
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


def process_one(src_path: Path, dst_path: Path) -> None:
    img = Image.open(src_path).convert("RGB")
    side = min(img.size)
    # Lấy vùng 0..62.5% phía trên-trái để tránh watermark góc dưới-phải
    tile_size = int(side * 0.5)
    overlap = int(side * 0.125)

    seamless = make_seamless(img, tile_size, overlap)
    small = seamless.resize((TARGET_SIZE, TARGET_SIZE), Image.Resampling.BOX)
    quantized = small.quantize(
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
        process_one(matches[0], OUT_DIR / f"{name}.png")


if __name__ == "__main__":
    main()
