"""Xử lý sprite hiệp sĩ (idle + walk): xóa nền magenta, lọc khối chính, căn chân và tâm thân trên canvas 64x64."""

from collections import deque
from pathlib import Path
from PIL import Image

RAW_DIR = Path("assets/sprites/raw")
OUT_DIR = Path("assets/sprites")
CANVAS_SIZE = 64
TARGET_HEIGHT = 54


def remove_magenta(img: Image.Image) -> Image.Image:
    """Xóa nền magenta và khử viền hồng quanh nhân vật."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()

    # Bước 1: xóa toàn bộ pixel nền và vùng chuyển sắc magenta
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if min(r, b) - g > 45 and r > 80 and b > 80:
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
                    cap = g + 5
                    px[x, y] = (min(r, cap), g, min(b, cap), a)

    for x, y in to_clear:
        px[x, y] = (0, 0, 0, 0)

    return rgba


def extract_characters(rgba: Image.Image, expected_count: int) -> list[tuple[Image.Image, float]]:
    """Tách đúng số khung hình nhân vật bằng connected components (loại bỏ đốm rời)."""
    w, h = rgba.size
    px = rgba.load()
    visited = bytearray(w * h)
    components: list[list[tuple[int, int]]] = []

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
                components.append(comp)

    if len(components) < expected_count:
        raise RuntimeError(f"Expected {expected_count} sprites, found {len(components)}")

    # Giữ lại đúng N khối lớn nhất (nhân vật), bỏ mọi đốm rời / watermark
    components.sort(key=len, reverse=True)
    top = sorted(components[:expected_count], key=lambda c: min(p[0] for p in c))

    results: list[tuple[Image.Image, float]] = []
    for comp in top:
        xs = [p[0] for p in comp]
        ys = [p[1] for p in comp]
        bx0, by0, bx1, by1 = min(xs), min(ys), max(xs) + 1, max(ys) + 1
        bw, bh = bx1 - bx0, by1 - by0

        # Chỉ chép pixel thuộc đúng nhân vật này (tránh dính kiếm/vỏ kiếm của khung kế bên)
        crop = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
        cpx = crop.load()
        for x, y in comp:
            cpx[x - bx0, y - by0] = px[x, y]

        # Tính tâm ngang theo vùng đầu + thân trên (8%..48% chiều cao) để không giật khi bước chân
        anchor_xs = [x - bx0 for x, y in comp if by0 + bh * 0.08 <= y <= by0 + bh * 0.48]
        torso_cx = sum(anchor_xs) / len(anchor_xs) if anchor_xs else bw * 0.5
        results.append((crop, torso_cx))

    return results


def downscale_crisp(sprite: Image.Image, new_w: int, new_h: int) -> Image.Image:
    """Thu nhỏ giữ đường viền sắc nét và không bị ám màu nền vào cạnh."""
    w, h = sprite.size
    px = sprite.load()
    premul = Image.new("RGBA", (w, h))
    ppx = premul.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            ppx[x, y] = (0, 0, 0, 0) if a == 0 else (r, g, b, 255)

    resized = premul.resize((new_w, new_h), Image.Resampling.BOX)
    rpx = resized.load()
    out = Image.new("RGBA", (new_w, new_h), (0, 0, 0, 0))
    opx = out.load()
    for y in range(new_h):
        for x in range(new_w):
            r, g, b, a = rpx[x, y]
            if a >= 128:
                inv = 255.0 / a
                ur = min(255, int(r * inv))
                ug = min(255, int(g * inv))
                ub = min(255, int(b * inv))
                if min(ur, ub) - ug > 10:
                    cap = ug + 6
                    ur = min(ur, cap)
                    ub = min(ub, cap)
                opx[x, y] = (ur, ug, ub, 255)
    return out


def find_raw(stem: str) -> Path:
    """Tìm file nguồn theo tên (hỗ trợ .png, .webp, bỏ qua .import)."""
    for p in sorted(RAW_DIR.glob(f"{stem}.*")):
        if p.suffix.lower() in (".png", ".webp", ".jpg", ".jpeg"):
            return p
    raise FileNotFoundError(f"Missing raw sprite sheet: {stem}")


def process_sheet(src_path: Path, out_names: list[str], target_height: int = TARGET_HEIGHT) -> None:
    clean = remove_magenta(Image.open(src_path))
    frames = extract_characters(clean, len(out_names))

    # Dùng chung 1 hệ số thu nhỏ cho cả sheet để chiều cao đồng đều giữa 3 hướng
    max_h = max(img.height for img, _ in frames)
    scale = target_height / max_h

    for name, (crop, torso_cx) in zip(out_names, frames):
        new_w = max(1, round(crop.width * scale))
        new_h = max(1, round(crop.height * scale))
        small = downscale_crisp(crop, new_w, new_h)

        # Căn tâm thân vào giữa canvas (x=32) và căn sát bàn chân ở đáy (y=64)
        paste_x = round(CANVAS_SIZE * 0.5 - torso_cx * scale)
        paste_x = max(0, min(CANVAS_SIZE - new_w, paste_x))
        paste_y = CANVAS_SIZE - new_h

        canvas = Image.new("RGBA", (CANVAS_SIZE, CANVAS_SIZE), (0, 0, 0, 0))
        canvas.paste(small, (paste_x, paste_y), small)

        dst = OUT_DIR / name
        canvas.save(dst)
        print(f"Saved {dst} (sprite={new_w}x{new_h}, paste=({paste_x},{paste_y}))")


NPC_SHEETS: list[tuple[str, int]] = [
    ("npc_fruit", TARGET_HEIGHT),
    ("npc_smith", TARGET_HEIGHT),
    ("npc_elder", TARGET_HEIGHT),
    ("npc_child", 42),
]


def process_npcs() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for stem, target_h in NPC_SHEETS:
        process_sheet(
            find_raw(stem),
            [f"{stem}_front.png", f"{stem}_back.png", f"{stem}_side.png"],
            target_height=target_h,
        )


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    process_sheet(
        find_raw("knight_idle"),
        ["knight_idle_front.png", "knight_idle_back.png", "knight_idle_side.png"],
    )
    for direction in ("front", "back", "side"):
        process_sheet(
            find_raw(f"knight_walk_{direction}"),
            [f"knight_walk_{direction}_{i}.png" for i in range(1, 5)],
        )
    process_npcs()


if __name__ == "__main__":
    main()
