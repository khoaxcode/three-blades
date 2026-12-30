"""Tách sprite hiệp sĩ từ nền magenta, khử viền hồng, thu nhỏ ~54 px trên canvas 64x64 căn đáy chân."""

from pathlib import Path
from PIL import Image

SRC_PATH = Path("assets/sprites/raw/knight_idle.png")
OUT_DIR = Path("assets/sprites")
CANVAS_SIZE = 64
TARGET_HEIGHT = 54
NAMES = ("knight_idle_front.png", "knight_idle_back.png", "knight_idle_side.png")


def remove_magenta(img: Image.Image) -> Image.Image:
    """Xóa nền magenta và khử viền hồng quanh đường viền nhân vật."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()

    # Bước 1: xóa toàn bộ pixel nền và vùng chuyển sắc magenta
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            magenta_score = min(r, b) - g
            if magenta_score > 45 and r > 80 and b > 80:
                px[x, y] = (0, 0, 0, 0)

    # Bước 2: khử viền hồng (fringe) ở các pixel sát nền trong suốt
    to_clear: list[tuple[int, int]] = []
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            touches_bg = False
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and px[nx, ny][3] == 0:
                        touches_bg = True
                        break
                if touches_bg:
                    break
            if touches_bg:
                magenta_score = min(r, b) - g
                if magenta_score > 18:
                    to_clear.append((x, y))
                elif magenta_score > 5:
                    # Khử ám hồng nhẹ trên viền tối
                    cap = g + 5
                    px[x, y] = (min(r, cap), g, min(b, cap), a)

    for x, y in to_clear:
        px[x, y] = (0, 0, 0, 0)

    return rgba


def find_sprite_boxes(rgba: Image.Image) -> list[tuple[int, int, int, int]]:
    """Tìm bounding box của 3 dáng nhân vật (bỏ qua watermark nhỏ ở góc)."""
    w, h = rgba.size
    px = rgba.load()

    # Chiếu theo cột X, bỏ qua phần sát mép dưới-phải nếu quá thấp (watermark)
    col_has_fg = [False] * w
    for x in range(w):
        count = 0
        for y in range(h):
            if px[x, y][3] > 0:
                count += 1
        if count > 20:
            col_has_fg[x] = True

    spans: list[tuple[int, int]] = []
    in_span = False
    start = 0
    for x, active in enumerate(col_has_fg):
        if active and not in_span:
            start = x
            in_span = True
        elif not active and in_span:
            spans.append((start, x))
            in_span = False
    if in_span:
        spans.append((start, w))

    # Lọc lấy 3 vùng rộng nhất (front, back, side) theo thứ tự trái -> phải
    spans.sort(key=lambda s: s[1] - s[0], reverse=True)
    top3 = sorted(spans[:3], key=lambda s: s[0])

    boxes: list[tuple[int, int, int, int]] = []
    for x0, x1 in top3:
        crop = rgba.crop((x0, 0, x1, h))
        bbox = crop.getbbox()
        if bbox:
            bx0, by0, bx1, by1 = bbox
            boxes.append((x0 + bx0, by0, x0 + bx1, by1))
    return boxes


def downscale_crisp(sprite: Image.Image, new_w: int, new_h: int) -> Image.Image:
    """Thu nhỏ giữ đường viền sắc nét và không bị ám màu nền vào cạnh."""
    # Nhân trước với alpha (premultiplied) để nền trong suốt không làm tối hoặc ám viền
    w, h = sprite.size
    px = sprite.load()
    premul = Image.new("RGBA", (w, h))
    ppx = premul.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                ppx[x, y] = (0, 0, 0, 0)
            else:
                ppx[x, y] = (r, g, b, 255)

    resized = premul.resize((new_w, new_h), Image.Resampling.BOX)
    rpx = resized.load()
    out = Image.new("RGBA", (new_w, new_h), (0, 0, 0, 0))
    opx = out.load()
    for y in range(new_h):
        for x in range(new_w):
            r, g, b, a = rpx[x, y]
            if a >= 128:
                # Khôi phục màu thật sau premultiply (un-premultiply)
                scale = 255.0 / a
                ur = min(255, int(r * scale))
                ug = min(255, int(g * scale))
                ub = min(255, int(b * scale))
                # Đảm bảo tuyệt đối không còn viền hồng
                if min(ur, ub) - ug > 20:
                    cap = ug + 12
                    ur = min(ur, cap)
                    ub = min(ub, cap)
                opx[x, y] = (ur, ug, ub, 255)
    return out


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    clean = remove_magenta(Image.open(SRC_PATH))
    boxes = find_sprite_boxes(clean)
    if len(boxes) != 3:
        raise RuntimeError(f"Expected 3 sprites, found {len(boxes)}")

    # Dùng chung tỷ lệ thu nhỏ theo chiều cao lớn nhất để 3 góc nhìn đồng nhất
    max_h = max(b[3] - b[1] for b in boxes)
    scale = TARGET_HEIGHT / max_h

    for name, box in zip(NAMES, boxes):
        crop = clean.crop(box)
        new_w = max(1, round(crop.width * scale))
        new_h = max(1, round(crop.height * scale))
        if new_w > CANVAS_SIZE:
            fit = CANVAS_SIZE / new_w
            new_w = CANVAS_SIZE
            new_h = max(1, round(new_h * fit))

        small = downscale_crisp(crop, new_w, new_h)
        canvas = Image.new("RGBA", (CANVAS_SIZE, CANVAS_SIZE), (0, 0, 0, 0))
        # Căn giữa ngang, căn sát chân ở đáy canvas
        paste_x = (CANVAS_SIZE - new_w) // 2
        paste_y = CANVAS_SIZE - new_h
        canvas.paste(small, (paste_x, paste_y), small)

        dst = OUT_DIR / name
        canvas.save(dst)
        print(f"Saved {dst} (sprite={new_w}x{new_h}, canvas={CANVAS_SIZE}x{CANVAS_SIZE})")


if __name__ == "__main__":
    main()
