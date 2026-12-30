"""Tách 4 prop (cỏ, hoa, bụi cây, cây lớn) từ props sheet nền magenta, bỏ watermark và thu nhỏ theo chuẩn 32 px/m."""

from collections import deque
from pathlib import Path
from PIL import Image

RAW_DIR = Path("assets/sprites/raw")
OUT_DIR = Path("assets/sprites")

# Tên và chiều cao chuẩn (32 px = 1 mét): cỏ 16, hoa 16, bụi 32, cây 128
PROPS = [
    ("prop_grass.png", 16),
    ("prop_flowers.png", 16),
    ("prop_bush.png", 32),
    ("prop_tree.png", 128),
]


def remove_magenta(img: Image.Image) -> Image.Image:
    """Xóa nền magenta và khử viền hồng quanh đường viền."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()

    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if min(r, b) - g > 40 and r > 75 and b > 75:
                px[x, y] = (0, 0, 0, 0)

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
                if magenta_score > 16:
                    to_clear.append((x, y))
                elif magenta_score > 4:
                    cap = g + 4
                    px[x, y] = (min(r, cap), g, min(b, cap), a)

    for x, y in to_clear:
        px[x, y] = (0, 0, 0, 0)
    return rgba


def slice_four_props(rgba: Image.Image) -> list[Image.Image]:
    """Tách 4 prop theo khoảng trống dọc và loại bỏ watermark/đốm thừa ở góc dưới-phải."""
    w, h = rgba.size
    px = rgba.load()

    # Tìm các connected components để gom cụm theo X nhưng loại bỏ watermark rời
    visited = bytearray(w * h)
    comps: list[tuple[tuple[int, int, int, int], list[tuple[int, int]]]] = []
    for y in range(h):
        for x in range(w):
            if px[x, y][3] > 0 and not visited[y * w + x]:
                pts: list[tuple[int, int]] = []
                q = deque([(x, y)])
                visited[y * w + x] = 1
                x0 = x1 = x
                y0 = y1 = y
                while q:
                    cx, cy = q.popleft()
                    pts.append((cx, cy))
                    if cx < x0: x0 = cx
                    if cx > x1: x1 = cx
                    if cy < y0: y0 = cy
                    if cy > y1: y1 = cy
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            nx, ny = cx + dx, cy + dy
                            if 0 <= nx < w and 0 <= ny < h and not visited[ny * w + nx] and px[nx, ny][3] > 0:
                                visited[ny * w + nx] = 1
                                q.append((nx, ny))
                comps.append(((x0, y0, x1 + 1, y1 + 1), pts))

    # 4 khối chính lớn nhất ứng với 4 prop (trái -> phải)
    comps.sort(key=lambda item: len(item[1]), reverse=True)
    mains = sorted(comps[:4], key=lambda item: item[0][0])

    # Giữ lại cả các lá/ngọn cỏ nhỏ nằm rất sát khối chính, nhưng bỏ mọi đốm xa (như watermark)
    groups: list[list[tuple[int, int]]] = [list(m[1]) for m in mains]
    main_boxes = [m[0] for m in mains]
    for (bx0, by0, bx1, by1), pts in comps[4:]:
        if len(pts) < 4:
            continue
        cx = (bx0 + bx1) * 0.5
        cy = (by0 + by1) * 0.5
        # Bỏ qua vùng góc dưới-phải nơi đặt watermark ngôi sao
        if cx > w * 0.86 and cy > h * 0.78:
            continue
        for i, (mx0, my0, mx1, my1) in enumerate(main_boxes):
            pad = 24
            if mx0 - pad <= cx <= mx1 + pad and my0 - pad <= cy <= my1 + pad:
                groups[i].extend(pts)
                break

    crops: list[Image.Image] = []
    for pts in groups:
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        x0, y0, x1, y1 = min(xs), min(ys), max(xs) + 1, max(ys) + 1
        crop = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
        cpx = crop.load()
        for x, y in pts:
            cpx[x - x0, y - y0] = px[x, y]
        crops.append(crop)
    return crops


def downscale_crisp(sprite: Image.Image, target_h: int) -> Image.Image:
    """Thu nhỏ về đúng chiều cao mong muốn, tính màu trung bình trực tiếp từ pixel đục."""
    scale = target_h / sprite.height
    new_w = max(1, round(sprite.width * scale))
    new_h = target_h

    w, h = sprite.size
    px = sprite.load()
    out = Image.new("RGBA", (new_w, new_h), (0, 0, 0, 0))
    opx = out.load()
    min_cov = 0.34 if target_h <= 20 else 0.45

    for y in range(new_h):
        sy0 = int(y * h / new_h)
        sy1 = max(sy0 + 1, int((y + 1) * h / new_h))
        for x in range(new_w):
            sx0 = int(x * w / new_w)
            sx1 = max(sx0 + 1, int((x + 1) * w / new_w))
            rs = gs = bs = cnt = 0
            total = (sx1 - sx0) * (sy1 - sy0)
            for sy in range(sy0, sy1):
                for sx in range(sx0, sx1):
                    r, g, b, a = px[sx, sy]
                    if a > 0:
                        rs += r
                        gs += g
                        bs += b
                        cnt += 1
            if cnt / total >= min_cov:
                ur, ug, ub = rs // cnt, gs // cnt, bs // cnt
                if min(ur, ub) - ug > 10:
                    cap = ug + 6
                    ur = min(ur, cap)
                    ub = min(ub, cap)
                opx[x, y] = (ur, ug, ub, 255)
    return out


def find_raw_props() -> Path:
    for p in sorted(RAW_DIR.glob("props.*")):
        if p.suffix.lower() in (".png", ".webp", ".jpg", ".jpeg"):
            return p
    raise FileNotFoundError("Missing raw props sprite sheet in assets/sprites/raw/")


def tune_prop_colors(img: Image.Image, filename: str) -> Image.Image:
    """Chỉnh màu cỏ cho khớp nền xanh olive (ngọn sáng nhẹ) và dịu màu hoa xuống."""
    if filename not in ("prop_grass.png", "prop_flowers.png"):
        return img

    out = img.copy()
    px = out.load()
    w, h = out.size
    for y in range(h):
        # 0 ở gốc (đáy), 1 ở ngọn (đỉnh)
        tip = 1.0 - (y / max(1, h - 1))
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if filename == "prop_grass.png":
                # Khớp nền cỏ xanh olive (~75, 117, 41) và sáng hơn một chút ở đầu ngọn
                gain = 0.94 + 0.38 * tip
                nr = int(min(255, r * 0.62 * gain))
                ng = int(min(255, g * 1.02 * gain))
                nb = int(min(255, b * 0.68 * gain))
                px[x, y] = (nr, ng, nb, a)
            elif filename == "prop_flowers.png":
                # Dịu màu cánh hoa trắng/vàng và hòa sắc lá vào nền xanh olive
                luma = 0.299 * r + 0.587 * g + 0.114 * b
                if luma > 135:
                    # Cánh hoa: giảm độ chói và giảm bão hòa nhẹ
                    nr = int(min(255, (luma + (r - luma) * 0.72) * 0.80))
                    ng = int(min(255, (luma + (g - luma) * 0.72) * 0.80))
                    nb = int(min(255, (luma + (b - luma) * 0.72) * 0.76))
                else:
                    # Phần lá gốc hoa: đồng bộ xanh olive
                    nr = int(min(255, r * 0.72))
                    ng = int(min(255, g * 1.06))
                    nb = int(min(255, b * 0.75))
                px[x, y] = (nr, ng, nb, a)
    return out


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    clean = remove_magenta(Image.open(find_raw_props()))
    crops = slice_four_props(clean)
    for (filename, target_h), crop in zip(PROPS, crops):
        small = tune_prop_colors(downscale_crisp(crop, target_h), filename)
        dst = OUT_DIR / filename
        small.save(dst)
        print(f"Saved {dst} ({small.width}x{small.height})")


if __name__ == "__main__":
    main()
