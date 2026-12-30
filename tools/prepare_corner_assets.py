"""Trích xuất chọn lọc & xử lý tài nguyên cho Benchmark Corner (scenes/corner_test.tscn).
Không chỉnh sửa bất kỳ file gốc nào trong assets/kits/.
"""

import io
import json
import math
import pathlib
import zipfile
from collections import deque
from PIL import Image, ImageEnhance

VILLAGE_ZIP = pathlib.Path("assets/kits/village/Medieval Village MegaKit[Standard].zip")
NATURE_DIR = pathlib.Path("assets/kits/nature")

OUT_MESH_DIR = pathlib.Path("assets/meshes/village")
OUT_TEX_DIR = pathlib.Path("assets/textures/village")
OUT_SPRITE_DIR = pathlib.Path("assets/sprites/nature")

# Hệ số tỷ lệ nhà trong scene (0.75 giúp cửa 1.75 m vừa vặn với hiệp sĩ 1.5 m và mái nhà nằm gọn khung hình)
HOUSE_SCALE = 0.75

# Danh sách module Quaternius sử dụng cho căn nhà nhỏ + một vài prop làng
VILLAGE_MODULES = [
    "Wall_UnevenBrick_Straight",
    "Wall_UnevenBrick_Door_Round",
    "Wall_UnevenBrick_Window_Wide_Flat",
    "Wall_Plaster_Straight",
    "Wall_Plaster_Window_Wide_Flat2",
    "Corner_Exterior_Brick",
    "Corner_Exterior_Wood",
    "DoorFrame_Round_WoodDark",
    "Door_2_Round",
    "Window_Wide_Flat1",
    "WindowShutters_Wide_Flat_Open",
    "Roof_RoundTiles_4x6",
    "Roof_Front_Brick4",
    "Roof_Dormer_RoundTile",
    "Prop_Chimney",
    "Prop_Vine1",
    "Prop_Wagon",
    "Prop_Crate",
    "Prop_WoodenFence_Single",
    "Prop_WoodenFence_Extension1",
]

# Kích thước texture mục tiêu đạt ~32 px/m trên nhà (đo từ tỷ lệ m/UV thực tế * HOUSE_SCALE * 32)
# và tinh chỉnh tông ấm ăn nhập bảng màu địa hình (cỏ olive, đất nâu ấm, đá rêu)
VILLAGE_TEXTURES = {
    # source png in glTF/ : (out_name, target_px, colors, contrast, (r_mul, g_mul, b_mul), sat)
    "T_UnevenBrick_BaseColor.png": ("village_stone_base.png", 64, 18, 1.28, (1.02, 0.99, 0.91), 0.88),
    "T_Brick_BaseColor.png": ("village_brick.png", 80, 18, 1.25, (1.03, 0.99, 0.90), 0.88),
    "T_RockTrim_BaseColor.png": ("village_rock_trim.png", 64, 16, 1.24, (1.02, 0.99, 0.91), 0.85),
    "T_Plaster_BaseColor.png": ("village_plaster.png", 64, 14, 1.18, (1.04, 1.00, 0.89), 0.92),
    "T_WoodTrim_BaseColor.png": ("village_wood_trim.png", 64, 18, 1.26, (0.94, 0.86, 0.74), 0.95),
    "T_RoundTiles_BaseColor.png": ("village_roof_tiles.png", 96, 18, 1.24, (0.94, 0.84, 0.72), 0.84),
    "T_MetalOrnaments_BaseColor.png": ("village_metal.png", 32, 12, 1.25, (0.85, 0.83, 0.80), 0.65),
    "T_VineLeaf_png.png": ("village_vine.png", 24, 10, 1.15, (0.58, 0.76, 0.42), 0.95),
}

# Tài nguyên thiên nhiên từ AstroCom Nature Pack (32 px = 1 m)
# (zip_name, inner_path, out_name, target_h_or_None_for_native, pad_x, pad_top, warm_tint)
NATURE_ASSETS = [
    # 2 cây giữ nguyên kích thước 128 px gốc
    ("pixel-art-nature-env-pack-trees-complete.zip", "Tree_Pixel_Pack/128x128/oak_summer_1.png", "tree_oak.png", None, 3, 4, (0.95, 0.98, 0.90)),
    ("pixel-art-nature-env-pack-trees-complete.zip", "Tree_Pixel_Pack/128x128/pine_summer_1.png", "tree_pine.png", None, 3, 4, (0.94, 0.98, 0.91)),
    # 3 bụi cây (thu gọn khớp 32 px/m: ~1.1 - 1.3 m)
    ("pixel-art-nature-env-pack-bushes-complete.zip", "Pixel_Bushes_Pack/128x128/round_bush_summer_1.png", "bush_round.png", 36, 2, 2, (0.94, 0.99, 0.88)),
    ("pixel-art-nature-env-pack-bushes-complete.zip", "Pixel_Bushes_Pack/128x128/flower_bush_summer_1.png", "bush_flower.png", 40, 2, 2, (0.96, 0.99, 0.90)),
    ("pixel-art-nature-env-pack-bushes-complete.zip", "Pixel_Bushes_Pack/128x128/berry_bush_summer_1.png", "bush_berry.png", 34, 2, 2, (0.95, 0.98, 0.89)),
    # 3 tảng đá (khớp 32 px/m: ~0.8 - 1.25 m)
    ("pixel-art-nature-env-pack-rocks-complete.zip", "Pixel_Rocks_Pack/128x128/mossy_rock_summer_1.png", "rock_mossy.png", 38, 1, 1, (1.00, 0.99, 0.94)),
    ("pixel-art-nature-env-pack-rocks-complete.zip", "Pixel_Rocks_Pack/128x128/boulder_summer_1.png", "rock_boulder.png", 32, 1, 1, (1.00, 0.98, 0.93)),
    ("pixel-art-nature-env-pack-rocks-complete.zip", "Pixel_Rocks_Pack/128x128/stone_summer_1.png", "rock_stone.png", 24, 1, 1, (1.00, 0.98, 0.93)),
    # 1 khúc gỗ rêu (khớp 32 px/m: ~1.7 m dài x 0.68 m cao)
    ("pixel-art-nature-env-pack-logs-complete.zip", "Pixel_Logs_Pack/128x128/mossy_log_summer_1.png", "log_mossy.png", 22, 1, 1, (0.98, 0.97, 0.90)),
    # Các cụm hoa nhỏ (khớp 32 px/m: ~0.55 - 0.65 m)
    ("pixel-art-nature-env-pack-flowers-complete.zip", "Pixel_Flowers_Pack/128x128/white_daisies_summer_1.png", "flower_daisies.png", 18, 3, 2, (0.94, 0.95, 0.90)),
    ("pixel-art-nature-env-pack-flowers-complete.zip", "Pixel_Flowers_Pack/128x128/yellow_flowers_summer_1.png", "flower_yellow.png", 20, 3, 2, (0.94, 0.95, 0.88)),
    ("pixel-art-nature-env-pack-flowers-complete.zip", "Pixel_Flowers_Pack/128x128/red_flowers_summer_1.png", "flower_red.png", 20, 3, 2, (0.94, 0.95, 0.90)),
]


def pixelate_village_texture(
    img: Image.Image,
    target_px: int,
    colors: int,
    contrast: float,
    rgb_mul: tuple[float, float, float],
    sat: float,
    keep_alpha: bool = False,
) -> Image.Image:
    """Pixel hóa texture 3D về mật độ ~32 px/m với bảng màu ấm giới hạn, không dither."""
    if keep_alpha:
        rgba = img.convert("RGBA")
        alpha = rgba.split()[3].resize((target_px, target_px), Image.Resampling.BOX)
        rgb = rgba.convert("RGB")
    else:
        rgb = img.convert("RGB")
        alpha = None

    small = rgb.resize((target_px, target_px), Image.Resampling.BOX)
    small = ImageEnhance.Contrast(small).enhance(contrast)
    small = ImageEnhance.Color(small).enhance(sat)

    px = small.load()
    w, h = small.size
    rm, gm, bm = rgb_mul
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            px[x, y] = (
                int(max(0, min(255, r * rm))),
                int(max(0, min(255, g * gm))),
                int(max(0, min(255, b * bm))),
            )

    quant = small.quantize(
        colors=colors,
        method=Image.Quantize.MEDIANCUT,
        dither=Image.Dither.NONE,
    ).convert("RGB")

    if keep_alpha and alpha is not None:
        out = quant.convert("RGBA")
        apx = alpha.load()
        opx = out.load()
        for y in range(h):
            for x in range(w):
                r, g, b, _ = opx[x, y]
                opx[x, y] = (r, g, b, 255 if apx[x, y] >= 120 else 0)
        return out
    return quant


def strip_ground_shadow_and_trim(img: Image.Image) -> tuple[Image.Image, int]:
    """Loại bỏ mọi pixel bóng đổ mờ/bóng elip tách rời dưới đáy (nếu có) và cắt gọn sát chân sprite."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()
    removed = 0

    # 1. Xóa mọi pixel bán trong suốt (bóng đổ đổ nền kiểu alpha < 210)
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if 0 < a < 210:
                px[x, y] = (0, 0, 0, 0)
                removed += 1
            elif a >= 210:
                px[x, y] = (r, g, b, 255)

    # 2. Kiểm tra cụm tách rời tối màu nằm sát đáy (tránh bóng elip đục nằm dưới chân)
    visited = bytearray(w * h)
    comps: list[tuple[int, int, int, int, list[tuple[int, int]]]] = []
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
                comps.append((x0, y0, x1, y1, pts))

    if len(comps) > 1:
        max_pts = max(len(c[4]) for c in comps)
        for x0, y0, x1, y1, pts in comps:
            if len(pts) < max_pts * 0.25 and y0 > h * 0.80:
                avg_luma = sum(0.299 * px[x, y][0] + 0.587 * px[x, y][1] + 0.114 * px[x, y][2] for x, y in pts) / len(pts)
                if avg_luma < 45 and (x1 - x0) > (y1 - y0) * 2.2:
                    for x, y in pts:
                        px[x, y] = (0, 0, 0, 0)
                        removed += 1

    bbox = rgba.getbbox()
    if bbox:
        rgba = rgba.crop(bbox)
    return rgba, removed


def downscale_crisp_alpha(img: Image.Image, target_h: int) -> Image.Image:
    """Thu nhỏ pixel art sắc nét với alpha nhị phân (không mờ viền), giữ màu gốc sống động."""
    scale = target_h / img.height
    new_w = max(1, round(img.width * scale))
    new_h = target_h
    w, h = img.size
    px = img.load()
    out = Image.new("RGBA", (new_w, new_h), (0, 0, 0, 0))
    opx = out.load()
    min_cov = 0.36 if target_h <= 22 else 0.44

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
                opx[x, y] = (rs // cnt, gs // cnt, bs // cnt, 255)
    return out


def tint_sprite(img: Image.Image, mul: tuple[float, float, float]) -> Image.Image:
    out = img.copy()
    px = out.load()
    w, h = out.size
    rm, gm, bm = mul
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            px[x, y] = (
                int(max(0, min(255, r * rm))),
                int(max(0, min(255, g * gm))),
                int(max(0, min(255, b * bm))),
                a,
            )
    return out


def pad_for_sway(img: Image.Image, pad_x: int, pad_top: int) -> Image.Image:
    canvas = Image.new("RGBA", (img.width + pad_x * 2, img.height + pad_top), (0, 0, 0, 0))
    canvas.paste(img, (pad_x, pad_top), img)
    return canvas


def generate_corner_path_dist(dst: pathlib.Path) -> None:
    """Sinh ảnh distance field 128x128 (phủ vùng -8..+8 m) cho con đường đất ngắn dẫn tới cửa nhà."""
    size = 128
    min_c = -8.0
    span = 16.0
    max_dist = 4.0

    # Đường đất ngắn hơi uốn lượn từ tiền cảnh (0.6, 5.2) qua sân giữa tới trước bậc cửa nhà (0.0, -1.0)
    segs = [
        ((0.9, 5.4), (0.35, 3.6)),
        ((0.35, 3.6), (-0.15, 1.9)),
        ((-0.15, 1.9), (0.05, 0.3)),
        ((0.05, 0.3), (0.0, -1.05)),
    ]

    def sd_seg(px: float, pz: float, a: tuple[float, float], b: tuple[float, float]) -> float:
        pax, paz = px - a[0], pz - a[1]
        bax, baz = b[0] - a[0], b[1] - a[1]
        h = max(0.0, min(1.0, (pax * bax + paz * baz) / max(1e-6, bax * bax + baz * baz)))
        return math.hypot(pax - bax * h, paz - baz * h)

    img = Image.new("L", (size, size))
    ipx = img.load()
    for y in range(size):
        wz = min_c + (y + 0.5) / size * span
        for x in range(size):
            wx = min_c + (x + 0.5) / size * span
            d = min(sd_seg(wx, wz, a, b) for a, b in segs)
            # Mở rộng nhẹ khoảng sân nhỏ ngay trước cửa nhà (0.0, -0.95)
            d = min(d, max(0.0, math.hypot(wx - 0.0, wz + 0.95) - 0.35))
            v = int(max(0, min(255, round(min(1.0, d / max_dist) * 255.0))))
            ipx[x, y] = v

    img.save(dst)
    print(f"Saved {dst} ({size}x{size})")


def process_village() -> None:
    OUT_MESH_DIR.mkdir(parents=True, exist_ok=True)
    OUT_TEX_DIR.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(VILLAGE_ZIP) as zf:
        # 1. Pixel hóa toàn bộ texture dùng cho ngôi nhà và props
        uri_map: dict[str, str] = {}
        for src_name, (out_name, tpx, cols, contrast, mul, sat) in VILLAGE_TEXTURES.items():
            raw_bytes = zf.read(f"Medieval Village MegaKit[Standard]/glTF/{src_name}")
            im = Image.open(io.BytesIO(raw_bytes))
            keep_a = (src_name == "T_VineLeaf_png.png")
            pix = pixelate_village_texture(im, tpx, cols, contrast, mul, sat, keep_alpha=keep_a)
            dst = OUT_TEX_DIR / out_name
            pix.save(dst)
            uri_map[src_name] = f"../../textures/village/{out_name}"
            print(f"Saved {dst} ({pix.size[0]}x{pix.size[1]}, {cols} colors)")

        # 2. Trích xuất chỉ các module glTF + bin cần dùng (bỏ tham chiếu normal/roughness 2K gốc)
        for mod in VILLAGE_MODULES:
            g_inner = f"Medieval Village MegaKit[Standard]/glTF/{mod}.gltf"
            b_inner = f"Medieval Village MegaKit[Standard]/glTF/{mod}.bin"
            gltf = json.loads(zf.read(g_inner))

            # Chuyển đường dẫn ảnh baseColor về texture đã pixel hóa & bỏ normal/roughness 2K để gọn repo
            old_images = gltf.get("images", [])
            new_images = []
            img_remap: dict[int, int] = {}
            for i, im_obj in enumerate(old_images):
                uri = im_obj.get("uri", "")
                if uri in uri_map:
                    img_remap[i] = len(new_images)
                    new_images.append({"uri": uri_map[uri]})

            old_texs = gltf.get("textures", [])
            new_texs = []
            tex_remap: dict[int, int] = {}
            for i, t_obj in enumerate(old_texs):
                src_i = t_obj.get("source")
                if src_i in img_remap:
                    tex_remap[i] = len(new_texs)
                    new_texs.append({"source": img_remap[src_i], "sampler": 0})

            if new_images:
                gltf["images"] = new_images
                gltf["textures"] = new_texs
                gltf["samplers"] = [{"magFilter": 9728, "minFilter": 9728, "wrapS": 10497, "wrapT": 10497}]
            else:
                gltf.pop("images", None)
                gltf.pop("textures", None)
                gltf.pop("samplers", None)

            for mat in gltf.get("materials", []):
                mat.pop("normalTexture", None)
                mat.pop("occlusionTexture", None)
                pbr = mat.get("pbrMetallicRoughness", {})
                pbr.pop("metallicRoughnessTexture", None)
                if "baseColorTexture" in pbr:
                    oi = pbr["baseColorTexture"].get("index")
                    if oi in tex_remap:
                        pbr["baseColorTexture"]["index"] = tex_remap[oi]
                    else:
                        pbr.pop("baseColorTexture", None)

            (OUT_MESH_DIR / f"{mod}.gltf").write_text(json.dumps(gltf, separators=(",", ":")), encoding="utf-8")
            (OUT_MESH_DIR / f"{mod}.bin").write_bytes(zf.read(b_inner))
            print(f"Extracted {mod}.gltf + .bin")

    generate_corner_path_dist(OUT_TEX_DIR / "corner_path_dist.png")


def process_nature() -> None:
    OUT_SPRITE_DIR.mkdir(parents=True, exist_ok=True)
    for zname, inner, out_name, target_h, pad_x, pad_top, mul in NATURE_ASSETS:
        with zipfile.ZipFile(NATURE_DIR / zname) as zf:
            im = Image.open(io.BytesIO(zf.read(inner)))
        clean, removed = strip_ground_shadow_and_trim(im)
        if target_h is not None:
            clean = downscale_crisp_alpha(clean, target_h)
        clean = tint_sprite(clean, mul)
        final_im = pad_for_sway(clean, pad_x, pad_top)
        dst = OUT_SPRITE_DIR / out_name
        final_im.save(dst)
        print(f"Saved {dst} ({final_im.width}x{final_im.height} -> {final_im.width/32:.2f}m x {final_im.height/32:.2f}m, shadow_px_removed={removed})")


if __name__ == "__main__":
    process_village()
    process_nature()
