"""Tách 4 prop từ props sheet, chỉnh màu, thêm viền trong suốt cho dịch texel, và tách thân/tán cây thành nhiều lớp chiều sâu."""

from collections import deque
from pathlib import Path
from PIL import Image

RAW_DIR = Path("assets/sprites/raw")
OUT_DIR = Path("assets/sprites")

# Tên và chiều cao gốc (32 px = 1 mét): cỏ 16, hoa 16, bụi 32, cây 128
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
    """Tách 4 prop bằng connected components và loại bỏ watermark ở góc dưới-phải."""
    w, h = rgba.size
    px = rgba.load()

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

    comps.sort(key=lambda item: len(item[1]), reverse=True)
    mains = sorted(comps[:4], key=lambda item: item[0][0])

    groups: list[list[tuple[int, int]]] = [list(m[1]) for m in mains]
    main_boxes = [m[0] for m in mains]
    for (bx0, by0, bx1, by1), pts in comps[4:]:
        if len(pts) < 4:
            continue
        cx = (bx0 + bx1) * 0.5
        cy = (by0 + by1) * 0.5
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


def tune_prop_colors(img: Image.Image, filename: str) -> Image.Image:
    """Chỉnh màu cỏ cho khớp nền xanh olive (ngọn sáng nhẹ) và dịu màu hoa xuống."""
    if filename not in ("prop_grass.png", "prop_flowers.png"):
        return img

    out = img.copy()
    px = out.load()
    w, h = out.size
    for y in range(h):
        tip = 1.0 - (y / max(1, h - 1))
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if filename == "prop_grass.png":
                # Khớp nền cỏ xanh olive, đầu ngọn tối dịu hơn để không chói
                gain = 0.88 + 0.16 * tip
                nr = int(min(255, r * 0.60 * gain))
                ng = int(min(255, g * 1.00 * gain))
                nb = int(min(255, b * 0.66 * gain))
                px[x, y] = (nr, ng, nb, a)
            elif filename == "prop_flowers.png":
                luma = 0.299 * r + 0.587 * g + 0.114 * b
                if luma > 135:
                    nr = int(min(255, (luma + (r - luma) * 0.72) * 0.80))
                    ng = int(min(255, (luma + (g - luma) * 0.72) * 0.80))
                    nb = int(min(255, (luma + (b - luma) * 0.72) * 0.76))
                else:
                    nr = int(min(255, r * 0.72))
                    ng = int(min(255, g * 1.06))
                    nb = int(min(255, b * 0.75))
                px[x, y] = (nr, ng, nb, a)
    return out


def pad_for_shift(img: Image.Image, pad_x: int, pad_top: int) -> Image.Image:
    """Thêm viền trong suốt hai bên và phía trên (giữ đáy sát chân) để dịch texel không bị cắt cạnh."""
    canvas = Image.new("RGBA", (img.width + pad_x * 2, img.height + pad_top), (0, 0, 0, 0))
    canvas.paste(img, (pad_x, pad_top), img)
    return canvas


def split_tree_layers(tree_img: Image.Image) -> dict[str, Image.Image]:
    """Tách cây thành thân tĩnh + 3 lớp tán lá theo chiều sâu (back, mid, front)."""
    w, h = tree_img.size
    px = tree_img.load()

    # 1. Xác định pixel thuộc thân và cành gỗ bằng flood-fill ngược từ gốc cây lên chạc cành
    is_trunk = [[False] * w for _ in range(h)]
    q: deque[tuple[int, int]] = deque()

    def is_bark_color(r: int, g: int, b: int) -> bool:
        # Vỏ cây nâu ấm (đỏ trội hơn xanh lá) hoặc viền tối sát thân
        return (r >= g + 3 and r >= b + 6) or (r < 68 and g < 60 and b < 55 and r >= g - 2)

    for y in range(int(h * 0.74), h):
        for x in range(w):
            if px[x, y][3] > 0:
                is_trunk[y][x] = True
                q.append((x, y))

    # Lan ngược lên vùng cành chính (y >= 36%, ở giữa tán)
    while q:
        cx, cy = q.popleft()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                nx, ny = cx + dx, cy + dy
                if 0 <= nx < w and int(h * 0.36) <= ny < h and not is_trunk[ny][nx]:
                    r, g, b, a = px[nx, ny]
                    if a > 0 and is_bark_color(r, g, b) and int(w * 0.25) <= nx <= int(w * 0.75):
                        is_trunk[ny][nx] = True
                        q.append((nx, ny))

    trunk = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canopy_mid = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canopy_back = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canopy_front = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    tpx, mpx, bpx, fpx = trunk.load(), canopy_mid.load(), canopy_back.load(), canopy_front.load()

    # Lưu mặt nạ tán lá và mặt nạ cụm lá sáng phía trước
    is_leaf = [[False] * w for _ in range(h)]
    is_bright = [[False] * w for _ in range(h)]

    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if is_trunk[y][x]:
                tpx[x, y] = (r, g, b, a)
            else:
                is_leaf[y][x] = True
                mpx[x, y] = (r, g, b, a)
                # Cụm lá sáng đón nắng ở lớp trước (front)
                if g >= 102 and (r + g) >= 188:
                    is_bright[y][x] = True

    # Lớp tán sau (back): lấy toàn bộ tán lá làm tối dịu, và lấp nhẹ 2px quanh khe cành trên
    for y in range(h):
        for x in range(w):
            if is_leaf[y][x]:
                r, g, b, a = px[x, y]
                bpx[x, y] = (int(r * 0.76), int(g * 0.80), int(b * 0.90), a)
            elif is_trunk[y][x] and y < int(h * 0.62):
                near_leaf = any(
                    0 <= x + dx < w and 0 <= y + dy < h and is_leaf[y + dy][x + dx]
                    for dy in range(-2, 3) for dx in range(-2, 3)
                )
                if near_leaf:
                    bpx[x, y] = (26, 38, 22, 255)

    # Lớp tán trước (front): mở rộng cụm lá sáng thêm 2px trong vùng tán để thành từng búi lá rõ khối
    front_mask = [[False] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if not is_leaf[y][x]:
                continue
            near_bright = False
            for dy in range(-2, 3):
                for dx in range(-2, 3):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and is_bright[ny][nx]:
                        near_bright = True
                        break
                if near_bright:
                    break
            if near_bright:
                front_mask[y][x] = True

    for y in range(h):
        for x in range(w):
            if front_mask[y][x]:
                fpx[x, y] = px[x, y]

    # Thêm đệm trong suốt đồng nhất (3 px ngang, 4 px trên, đáy sát đất) cho tất cả các lớp cây
    return {
        "prop_tree_trunk.png": pad_for_shift(trunk, 3, 4),
        "prop_tree_canopy_back.png": pad_for_shift(canopy_back, 3, 4),
        "prop_tree_canopy_mid.png": pad_for_shift(canopy_mid, 3, 4),
        "prop_tree_canopy_front.png": pad_for_shift(canopy_front, 3, 4),
    }


def find_raw_props() -> Path:
    for p in sorted(RAW_DIR.glob("props.*")):
        if p.suffix.lower() in (".png", ".webp", ".jpg", ".jpeg"):
            return p
    raise FileNotFoundError("Missing raw props sprite sheet in assets/sprites/raw/")


def process_titan_head() -> None:
    """Tách đầu tượng đá khỏi nền magenta, bỏ watermark góc dưới-phải, thu nhỏ cao 160 px (5 m)."""
    matches = [p for p in sorted(RAW_DIR.glob("titan_head.*")) if p.suffix.lower() in (".png", ".webp", ".jpg", ".jpeg")]
    if not matches:
        return
    clean = remove_magenta(Image.open(matches[0]))
    w, h = clean.size
    px = clean.load()

    # Giữ lại đúng khối lớn nhất (đầu tượng), loại bỏ sạch watermark ngôi sao góc dưới-phải
    visited = bytearray(w * h)
    best: list[tuple[int, int]] = []
    for y in range(h):
        for x in range(w):
            if px[x, y][3] > 0 and not visited[y * w + x]:
                comp: list[tuple[int, int]] = []
                q = deque([(x, y)])
                visited[y * w + x] = 1
                while q:
                    cx, cy = q.popleft()
                    comp.append((cx, cy))
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            nx, ny = cx + dx, cy + dy
                            if 0 <= nx < w and 0 <= ny < h and not visited[ny * w + nx] and px[nx, ny][3] > 0:
                                visited[ny * w + nx] = 1
                                q.append((nx, ny))
                if len(comp) > len(best):
                    best = comp

    xs = [p[0] for p in best]
    ys = [p[1] for p in best]
    x0, y0, x1, y1 = min(xs), min(ys), max(xs) + 1, max(ys) + 1
    crop = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
    cpx = crop.load()
    for x, y in best:
        cpx[x - x0, y - y0] = px[x, y]

    small = downscale_crisp(crop, 160)
    dst = OUT_DIR / "prop_titan_head.png"
    small.save(dst)
    print(f"Saved {dst} ({small.width}x{small.height})")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    clean = remove_magenta(Image.open(find_raw_props()))
    crops = slice_four_props(clean)
    for (filename, target_h), crop in zip(PROPS, crops):
        small = tune_prop_colors(downscale_crisp(crop, target_h), filename)
        if filename in ("prop_grass.png", "prop_flowers.png"):
            out_img = pad_for_shift(small, 3, 2)
        elif filename == "prop_bush.png":
            out_img = pad_for_shift(small, 2, 2)
        else:
            out_img = pad_for_shift(small, 3, 4)
            for layer_name, layer_img in split_tree_layers(small).items():
                ldst = OUT_DIR / layer_name
                layer_img.save(ldst)
                print(f"Saved {ldst} ({layer_img.width}x{layer_img.height})")

        dst = OUT_DIR / filename
        out_img.save(dst)
        print(f"Saved {dst} ({out_img.width}x{out_img.height})")

    process_titan_head()


if __name__ == "__main__":
    main()
