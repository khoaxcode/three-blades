"""Tách 6 vật phẩm chợ từ assets/sprites/raw/market_goods.png:
- Loại nền hồng cánh sen (#FF00FF) bằng flood-fill từ viền (không ăn vào nho tím hay củ cải tím) và khử viền hồng.
- Bỏ watermark ngôi sao góc dưới-phải.
- Thu gọn đúng chuẩn 32 px/m (~28-32 px cho mỗi giỏ/khay/bao/bình ~0.9-1.0 m) với biên alpha sắc nét.
"""

from collections import deque
from pathlib import Path
from PIL import Image

SRC = Path("assets/sprites/raw/market_goods.png")
DST_DIR = Path("assets/sprites/market")

# (tên file, hàng, cột, chiều rộng đích theo pixel ở chuẩn 32 px/m)
ITEMS = [
    ("goods_veggies", 0, 0, 30),
    ("goods_fruit", 0, 1, 28),
    ("goods_bread", 0, 2, 28),
    ("goods_fish", 1, 0, 32),
    ("goods_sacks", 1, 1, 32),
    ("goods_pots", 1, 2, 30),
]


def is_magenta_bg(r: int, g: int, b: int) -> bool:
    return r > 175 and b > 175 and g < 120 and (r - g) > 70 and (b - g) > 70


def is_magenta_fringe(r: int, g: int, b: int) -> bool:
    return r > 145 and b > 145 and g < 130 and (r - g) > 42 and (b - g) > 42


def cutout_cell(cell: Image.Image, strip_br_watermark: bool) -> Image.Image:
    w, h = cell.size
    px = cell.load()

    # Xóa sạch góc watermark ngôi sao ở góc dưới-phải ô cuối
    if strip_br_watermark:
        for y in range(int(h * 0.78), h):
            for x in range(int(w * 0.76), w):
                px[x, y] = (255, 0, 255, 255)

    # 1. Flood-fill từ toàn bộ viền ô để tìm nền magenta bên ngoài
    bg = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            r, g, b, _ = px[x, y]
            if is_magenta_bg(r, g, b) and not bg[y * w + x]:
                bg[y * w + x] = 1
                q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            r, g, b, _ = px[x, y]
            if is_magenta_bg(r, g, b) and not bg[y * w + x]:
                bg[y * w + x] = 1
                q.append((x, y))

    while q:
        cx, cy = q.popleft()
        for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
            if 0 <= nx < w and 0 <= ny < h:
                idx = ny * w + nx
                if not bg[idx]:
                    r, g, b, _ = px[nx, ny]
                    if is_magenta_bg(r, g, b):
                        bg[idx] = 1
                        q.append((nx, ny))

    # 2. Mở rộng 2 vòng vào các pixel viền hồng nhạt tiếp giáp nền (cũng bắt luôn lỗ kín hồng như quai bình)
    for y in range(h):
        for x in range(w):
            r, g, b, _ = px[x, y]
            if r > 225 and b > 225 and g < 55:
                bg[y * w + x] = 1

    for _ in range(3):
        to_mark = []
        for y in range(h):
            for x in range(w):
                idx = y * w + x
                if bg[idx]:
                    continue
                r, g, b, _ = px[x, y]
                if is_magenta_fringe(r, g, b):
                    for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                        if 0 <= nx < w and 0 <= ny < h and bg[ny * w + nx]:
                            to_mark.append(idx)
                            break
        for idx in to_mark:
            bg[idx] = 1

    # 3. Gán alpha = 0 cho nền và khử ám hồng trên các pixel rìa còn lại
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    op = out.load()
    for y in range(h):
        for x in range(w):
            if bg[y * w + x]:
                continue
            r, g, b, _ = px[x, y]
            touches_bg = False
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < w and 0 <= ny < h and bg[ny * w + nx]:
                    touches_bg = True
                    break
            if touches_bg and r > g + 35 and b > g + 35:
                # Khử viền hồng nhẹ trên biên ngoài
                avg = (r + g + b) // 3
                r = min(r, avg + 18)
                b = min(b, avg + 18)
            op[x, y] = (r, g, b, 255)

    bbox = out.getbbox()
    return out.crop(bbox) if bbox else out


def downsample_crisp(img: Image.Image, target_w: int) -> Image.Image:
    w, h = img.size
    target_h = max(8, int(round(h * (target_w / float(w)))))
    # Lấy mẫu vùng trung bình (BOX) để gom màu mượt theo khối pixel rồi cắt alpha sắc nét
    small = img.resize((target_w, target_h), Image.Resampling.BOX)
    px = small.load()
    for y in range(target_h):
        for x in range(target_w):
            r, g, b, a = px[x, y]
            if a < 128:
                px[x, y] = (0, 0, 0, 0)
            else:
                px[x, y] = (r, g, b, 255)
    bbox = small.getbbox()
    return small.crop(bbox) if bbox else small


def main() -> None:
    DST_DIR.mkdir(parents=True, exist_ok=True)
    sheet = Image.open(SRC).convert("RGBA")
    sw, sh = sheet.size
    cw, ch = sw // 3, sh // 2

    preview_items = []
    for name, row, col, target_w in ITEMS:
        cell = sheet.crop((col * cw, row * ch, (col + 1) * cw, (row + 1) * ch))
        cut = cutout_cell(cell, strip_br_watermark=(row == 1 and col == 2))
        crisp = downsample_crisp(cut, target_w)
        dst = DST_DIR / f"{name}.png"
        crisp.save(dst)
        preview_items.append(crisp)
        print(f"Saved {dst}: {crisp.size[0]}x{crisp.size[1]} px ({crisp.size[0]/32.0:.2f}x{crisp.size[1]/32.0:.2f} m @ 32 px/m)")

    # Ảnh xem trước 3x2 phóng to 6x trên nền tối để kiểm tra viền cắt
    pw, ph = 42, 40
    prev = Image.new("RGBA", (pw * 3, ph * 2), (46, 52, 44, 255))
    for i, item in enumerate(preview_items):
        r, c = divmod(i, 3)
        ox = c * pw + (pw - item.width) // 2
        oy = r * ph + (ph - item.height) // 2
        prev.alpha_composite(item, (ox, oy))
    prev.resize((prev.width * 6, prev.height * 6), Image.Resampling.NEAREST).save(
        "C:/Users/DANG ANH KHOA/.gemini/antigravity/brain/b1933456-1ae5-4b52-8535-c412290b1bf6/scratch/market_goods_preview.png"
    )


if __name__ == "__main__":
    main()
