"""Tạo 3 texture vải sọc mái sạp chợ 64x64 px (32 px/m, bảng màu ấm hài hòa làng):
- cloth_red.png (đỏ gạch - kem ấm)
- cloth_green.png (xanh rêu rừng - kem ấm)
- cloth_yellow.png (vàng mù tạt ấm - kem ấm)
Có vân dệt vải thô pixel art và đường viền tua rũ chân mái.
"""

from pathlib import Path
from PIL import Image

OUT_DIR = Path("assets/textures/village")
SIZE = 64

PALETTES = {
    "cloth_red": {
        "a": [(154, 48, 38), (174, 58, 44), (132, 38, 32)],
        "b": [(212, 198, 170), (224, 211, 184), (190, 174, 146)],
        "trim": (112, 32, 28),
    },
    "cloth_green": {
        "a": [(56, 108, 62), (70, 126, 74), (44, 88, 50)],
        "b": [(212, 198, 170), (224, 211, 184), (190, 174, 146)],
        "trim": (38, 74, 42),
    },
    "cloth_yellow": {
        "a": [(196, 146, 48), (214, 166, 62), (168, 120, 38)],
        "b": [(218, 206, 180), (230, 218, 192), (194, 180, 152)],
        "trim": (142, 96, 30),
    },
}


def hash2(x: int, y: int) -> int:
    n = (x * 374761393 + y * 668265263) & 0x7FFFFFFF
    n = ((n >> 13) ^ n) & 0x7FFFFFFF
    return (n * 1274126177) & 0x7FFFFFFF


def build_cloth(name: str, pal: dict) -> None:
    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()
    stripe_w = 8  # 8 sọc trên 64 px (mỗi sọc 0.25 m @ 32 px/m)

    for y in range(SIZE):
        for x in range(SIZE):
            stripe_idx = x // stripe_w
            in_stripe_x = x % stripe_w
            shades = pal["a"] if (stripe_idx % 2 == 0) else pal["b"]

            # Nếp gấp vải nhẹ theo chiều dọc sọc + vân dệt ngang pixel art
            h = hash2(x, y) % 100
            if in_stripe_x == 0 or in_stripe_x == stripe_w - 1:
                col = shades[2]
            elif in_stripe_x in (3, 4) and h < 65:
                col = shades[1]
            elif (y % 4 == 0 and h < 40) or (x + y) % 7 == 0 and h < 22:
                col = shades[2]
            else:
                col = shades[0]

            # Viền chỉ đậm nhẹ gần mép dưới mái (y = 58..63)
            if y in (58, 59):
                col = pal["trim"]
            elif y >= 60 and (in_stripe_x == 0 or in_stripe_x == stripe_w - 1):
                col = pal["trim"]

            px[x, y] = col

    dst = OUT_DIR / f"{name}.png"
    img.save(dst)
    print(f"Saved {dst} ({SIZE}x{SIZE})")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, pal in PALETTES.items():
        build_cloth(name, pal)


if __name__ == "__main__":
    main()
