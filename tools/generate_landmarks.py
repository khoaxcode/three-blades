"""Tạo các mô hình 3D low-poly (.obj) và texture pixel art (64x64) cho các mốc cảnh quan Step 6b."""

import math
import random
from pathlib import Path
from PIL import Image

MESH_DIR = Path("assets/meshes")
TEX_DIR = Path("assets/textures")


def normalize(v: tuple[float, float, float]) -> tuple[float, float, float]:
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]) or 1.0
    return (v[0] / l, v[1] / l, v[2] / l)


def write_obj(
    path: Path,
    verts: list[tuple[float, float, float]],
    uvs: list[tuple[float, float]],
    faces: list[tuple[tuple[int, int], tuple[int, int], tuple[int, int]]],
) -> None:
    """Xuất file .obj với pháp tuyến phẳng sắc nét theo từng tam giác."""
    lines = [f"# Low-poly landmark {path.stem}"]
    for vx, vy, vz in verts:
        lines.append(f"v {vx:.5f} {vy:.5f} {vz:.5f}")
    for u, v in uvs:
        lines.append(f"vt {u:.5f} {v:.5f}")

    for idx, ((a, ua), (b, ub), (c, uc)) in enumerate(faces, start=1):
        va, vb, vc = verts[a], verts[b], verts[c]
        ux, uy, uz = vb[0] - va[0], vb[1] - va[1], vb[2] - va[2]
        wx, wy, wz = vc[0] - va[0], vc[1] - va[1], vc[2] - va[2]
        nx, ny, nz = normalize((uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx))
        lines.append(f"vn {nx:.5f} {ny:.5f} {nz:.5f}")
        lines.append(f"f {a + 1}/{ua + 1}/{idx} {b + 1}/{ub + 1}/{idx} {c + 1}/{uc + 1}/{idx}")

    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Saved {path} ({len(verts)} verts, {len(faces)} tris)")


def add_quad(
    faces: list,
    i0: int, i1: int, i2: int, i3: int,
    u0: int, u1: int, u2: int, u3: int,
) -> None:
    faces.append(((i0, u0), (i1, u1), (i2, u2)))
    faces.append(((i0, u0), (i2, u2), (i3, u3)))


def add_box(
    verts: list, uvs: list, faces: list,
    cx: float, cy: float, cz: float,
    sx: float, sy: float, sz: float,
) -> None:
    """Thêm 1 khối hộp có UV chuẩn [0..1] cho từng mặt."""
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    b = len(verts)
    verts.extend([
        (cx - hx, cy - hy, cz + hz), (cx + hx, cy - hy, cz + hz),
        (cx + hx, cy + hy, cz + hz), (cx - hx, cy + hy, cz + hz),
        (cx - hx, cy - hy, cz - hz), (cx + hx, cy - hy, cz - hz),
        (cx + hx, cy + hy, cz - hz), (cx - hx, cy + hy, cz - hz),
    ])
    ub = len(uvs)
    uvs.extend([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
    # Trước, sau, phải, trái, trên, dưới (ngược chiều kim đồng hồ nhìn từ ngoài)
    add_quad(faces, b + 0, b + 1, b + 2, b + 3, ub + 0, ub + 1, ub + 2, ub + 3)
    add_quad(faces, b + 5, b + 4, b + 7, b + 6, ub + 0, ub + 1, ub + 2, ub + 3)
    add_quad(faces, b + 1, b + 5, b + 6, b + 2, ub + 0, ub + 1, ub + 2, ub + 3)
    add_quad(faces, b + 4, b + 0, b + 3, b + 7, ub + 0, ub + 1, ub + 2, ub + 3)
    add_quad(faces, b + 3, b + 2, b + 6, b + 7, ub + 0, ub + 1, ub + 2, ub + 3)
    add_quad(faces, b + 4, b + 5, b + 1, b + 0, ub + 0, ub + 1, ub + 2, ub + 3)


def build_giant_sword(path: Path) -> None:
    """Kiếm đá khổng lồ dài ~8 m: lưỡi kim cương thuôn nhọn, chắn tay dày, chuôi và đốc kiếm."""
    verts: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    faces: list = []

    # Lưỡi kiếm cắm từ y = -2.0 (mũi ngập trong bục) lên tới y = 4.0 (chắn tay)
    # Mặt cắt kim cương 4 cạnh (mép trái, sống trước, mép phải, sống sau)
    blade_rings = [
        (-2.0, 0.05, 0.04),  # Mũi kiếm
        (-1.1, 0.42, 0.16),
        (1.6, 0.56, 0.22),
        (4.0, 0.64, 0.26),   # Gốc lưỡi tại chắn tay
    ]
    ring_idx: list[list[int]] = []
    for y, wx, wz in blade_rings:
        base = len(verts)
        verts.extend([(-wx, y, 0.0), (0.0, y, wz), (wx, y, 0.0), (0.0, y, -wz)])
        ring_idx.append([base, base + 1, base + 2, base + 3])

    for r in range(len(ring_idx) - 1):
        a, b = ring_idx[r], ring_idx[r + 1]
        for i in range(4):
            ni = (i + 1) % 4
            add_quad(faces, a[i], a[ni], b[ni], b[i], 0, 1, 2, 3)

    # Chắn tay đá (crossguard) rộng ~2.5 m ở y = 4.25, hơi vát hai đầu
    add_box(verts, uvs, faces, 0.0, 4.25, 0.0, 2.35, 0.48, 0.56)
    add_box(verts, uvs, faces, -1.28, 4.32, 0.0, 0.34, 0.36, 0.46)
    add_box(verts, uvs, faces, 1.28, 4.32, 0.0, 0.34, 0.36, 0.46)

    # Cán kiếm (grip) từ y = 4.49 -> 5.65 và đốc kiếm (pommel) lên tới y = 6.05 (tổng dài 8.05 m)
    add_box(verts, uvs, faces, 0.0, 5.05, 0.0, 0.36, 1.2, 0.32)
    add_box(verts, uvs, faces, 0.0, 5.82, 0.0, 0.62, 0.46, 0.54)

    write_obj(path, verts, uvs, faces)


def build_tent(path: Path) -> None:
    """Lều chữ A low-poly (~2.0 x 2.4 x 1.65 m) với mái dốc và cọc gỗ."""
    verts: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = []
    faces: list = []

    hw, hl, h = 1.05, 1.25, 1.62
    # 6 đỉnh chính của khối lều chữ A (đáy ở y=0, nóc ở y=h)
    verts.extend([
        (-hw, 0.0, hl),   # 0: trước-trái
        (hw, 0.0, hl),    # 1: trước-phải
        (0.0, h, hl - 0.12),  # 2: đỉnh trước hơi vát vào
        (-hw, 0.0, -hl),  # 3: sau-trái
        (hw, 0.0, -hl),   # 4: sau-phải
        (0.0, h, -hl + 0.12), # 5: đỉnh sau hơi vát vào
        # Cửa lều mở nhẹ hình tam giác tối bên trong
        (-0.34, 0.0, hl + 0.01), # 6
        (0.34, 0.0, hl + 0.01),  # 7
        (0.0, 1.05, hl - 0.05),  # 8
    ])
    uvs.extend([
        (0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0),
        (0.5, 1.0), (0.35, 0.0), (0.65, 0.0), (0.5, 0.65),
    ])

    # Mái trái & mái phải
    add_quad(faces, 3, 0, 2, 5, 0, 1, 2, 3)
    add_quad(faces, 1, 4, 5, 2, 0, 1, 2, 3)
    # Mặt sau (đóng kín)
    faces.append(((4, 0), (3, 1), (5, 4)))
    # Mặt trước (hai vạt lều + nền cửa)
    faces.append(((0, 0), (6, 5), (2, 4)))
    faces.append(((6, 5), (8, 7), (2, 4)))
    faces.append(((7, 6), (1, 1), (2, 4)))
    faces.append(((8, 7), (7, 6), (2, 4)))
    # Mặt tối bên trong cửa lều (dùng góc tối của texture)
    faces.append(((6, 0), (7, 0), (8, 0)))
    # Đáy
    add_quad(faces, 3, 4, 1, 0, 0, 1, 2, 3)

    # Thanh gỗ nóc lều nhô nhẹ ra trước/sau
    add_box(verts, uvs, faces, 0.0, h + 0.03, 0.0, 0.08, 0.08, hl * 2.1)

    write_obj(path, verts, uvs, faces)


def build_crate(path: Path) -> None:
    """Thùng gỗ vuông 0.72 x 0.72 x 0.72 m."""
    verts: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = []
    faces: list = []
    add_box(verts, uvs, faces, 0.0, 0.36, 0.0, 0.72, 0.72, 0.72)
    write_obj(path, verts, uvs, faces)


def build_barrel(path: Path) -> None:
    """Thùng gỗ tròn 8 cạnh (phình nhẹ ở bụng), cao 0.84 m, bán kính 0.32 m."""
    verts: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = []
    faces: list = []
    sides = 8
    rings = [(0.0, 0.27), (0.26, 0.33), (0.58, 0.33), (0.84, 0.27)]

    for r_i, (y, rad) in enumerate(rings):
        v_coord = y / 0.84
        for s in range(sides):
            ang = (s / sides) * math.tau
            verts.append((math.cos(ang) * rad, y, math.sin(ang) * rad))
            uvs.append((s / sides, v_coord))
        uvs.append((1.0, v_coord))

    # Thân thùng (mặt bên)
    stride_v = sides
    stride_u = sides + 1
    for r_i in range(len(rings) - 1):
        for s in range(sides):
            ns = (s + 1) % sides
            i0 = r_i * stride_v + s
            i1 = r_i * stride_v + ns
            i2 = (r_i + 1) * stride_v + ns
            i3 = (r_i + 1) * stride_v + s
            u0 = r_i * stride_u + s
            u1 = r_i * stride_u + s + 1
            u2 = (r_i + 1) * stride_u + s + 1
            u3 = (r_i + 1) * stride_u + s
            add_quad(faces, i0, i3, i2, i1, u0, u3, u2, u1)

    # Nắp trên và đáy thùng
    top_center = len(verts)
    verts.append((0.0, 0.82, 0.0))
    bot_center = len(verts)
    verts.append((0.0, 0.0, 0.0))
    uc = len(uvs)
    uvs.append((0.5, 0.5))

    top_base = (len(rings) - 1) * stride_v
    for s in range(sides):
        ns = (s + 1) % sides
        faces.append(((top_center, uc), (top_base + ns, top_base + s), (top_base + s, top_base + s)))
        faces.append(((bot_center, uc), (s, s), (ns, s)))

    write_obj(path, verts, uvs, faces)


def build_pillar(path: Path, length: float, radius: float, seed: int) -> None:
    """Trụ đá đổ gãy 8 cạnh nằm ngang (trục X), hai đầu gãy vát lởm chởm."""
    rng = random.Random(seed)
    verts: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    faces: list = []

    sides = 8
    half_l = length * 0.5
    # 2 vòng đầu-cuối có độ nhấp nhô ngẫu nhiên tạo vết gãy đá cổ
    for end_idx, sign in enumerate((-1.0, 1.0)):
        for s in range(sides):
            ang = (s / sides) * math.tau
            flute = 0.93 if s % 2 == 1 else 1.0
            r = radius * flute * rng.uniform(0.95, 1.05)
            x = sign * (half_l + rng.uniform(-0.14, 0.14))
            verts.append((x, math.sin(ang) * r, math.cos(ang) * r))

    for s in range(sides):
        ns = (s + 1) % sides
        add_quad(faces, s, ns, sides + ns, sides + s, 0, 1, 2, 3)

    c0 = len(verts)
    verts.append((-half_l - 0.05, 0.0, 0.0))
    c1 = len(verts)
    verts.append((half_l + 0.05, 0.0, 0.0))
    for s in range(sides):
        ns = (s + 1) % sides
        faces.append(((c0, 0), (ns, 1), (s, 2)))
        faces.append(((c1, 0), (sides + s, 1), (sides + ns, 2)))

    write_obj(path, verts, uvs, faces)


def make_tent_texture(path: Path) -> None:
    """Texture vải lều pixel art 64x64 màu be-olive cũ với đường may và nếp gấp."""
    rng = random.Random(11)
    img = Image.new("RGB", (64, 64))
    px = img.load()
    for y in range(64):
        for x in range(64):
            # Vải nền be ấm hơi ngả rêu + nếp gấp dọc nhẹ
            fold = math.sin(x * 0.35) * 9.0 + math.sin((x + y * 0.25) * 0.18) * 6.0
            noise = rng.randint(-6, 6)
            r = int(max(30, min(220, 152 + fold + noise)))
            g = int(max(30, min(215, 138 + fold + noise)))
            b = int(max(25, min(190, 108 + fold + noise)))
            # Viền da nâu sẫm ở chân lều và đường may dọc
            if y >= 58 or y <= 3:
                r, g, b = 78 + noise, 56 + noise, 40 + noise
            elif x in (15, 16, 47, 48) and (y % 4 != 0):
                r, g, b = int(r * 0.78), int(g * 0.76), int(b * 0.74)
            # Góc tối (0..6, 0..6) cho phần cửa tối bên trong
            if x < 6 and y > 57:
                r, g, b = 26, 20, 24
            px[x, y] = (r, g, b)
    img.save(path)
    print(f"Saved {path}")


def make_crate_texture(path: Path) -> None:
    """Texture thùng gỗ pixel art 64x64 có khung viền, thanh chéo và đinh sắt."""
    rng = random.Random(22)
    img = Image.new("RGB", (64, 64))
    px = img.load()
    for y in range(64):
        for x in range(64):
            # Thanh ván ngang bên trong
            plank_seam = (y % 12 == 0)
            grain = math.sin(x * 0.45 + (y // 12) * 2.1) * 7.0 + rng.randint(-6, 6)
            r, g, b = 124 + grain, 86 + grain * 0.8, 52 + grain * 0.6
            if plank_seam:
                r, g, b = r * 0.55, g * 0.55, b * 0.55

            # Khung gỗ dày 7 px quanh 4 cạnh + thanh giằng chéo
            border = x < 7 or x >= 57 or y < 7 or y >= 57
            diag = abs(x - y) <= 4 and 7 <= x < 57 and 7 <= y < 57
            if border or diag:
                bg = rng.randint(-5, 5)
                r, g, b = 148 + bg, 104 + bg, 64 + bg
                if x in (0, 6, 57, 63) or y in (0, 6, 57, 63):
                    r, g, b = r * 0.65, g * 0.65, b * 0.65

            # Đinh sắt ở 4 góc
            for nx, ny in ((3, 3), (60, 3), (3, 60), (60, 60)):
                if abs(x - nx) <= 1 and abs(y - ny) <= 1:
                    r, g, b = 52, 54, 62

            px[x, y] = (int(max(0, min(255, r))), int(max(0, min(255, g))), int(max(0, min(255, b))))
    img.save(path)
    print(f"Saved {path}")


def make_barrel_texture(path: Path) -> None:
    """Texture thùng gỗ tròn pixel art 64x64 với nan gỗ dọc và 2 đai sắt tối."""
    rng = random.Random(33)
    img = Image.new("RGB", (64, 64))
    px = img.load()
    for y in range(64):
        for x in range(64):
            stave_seam = (x % 8 == 0)
            grain = math.sin(y * 0.35 + (x // 8) * 1.9) * 8.0 + rng.randint(-6, 6)
            r, g, b = 118 + grain, 78 + grain * 0.8, 46 + grain * 0.6
            if stave_seam:
                r, g, b = r * 0.55, g * 0.55, b * 0.55

            # 2 đai sắt ngang ở trên và dưới
            if (10 <= y <= 16) or (47 <= y <= 53):
                iron = rng.randint(-6, 6)
                r, g, b = 64 + iron, 66 + iron, 74 + iron
                if y in (10, 16, 47, 53):
                    r, g, b = 42, 44, 52
                elif (x % 16 == 4) and (y in (13, 50)):
                    r, g, b = 104, 108, 118

            px[x, y] = (int(max(0, min(255, r))), int(max(0, min(255, g))), int(max(0, min(255, b))))
    img.save(path)
    print(f"Saved {path}")


def main() -> None:
    MESH_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)

    build_giant_sword(MESH_DIR / "giant_sword.obj")
    build_tent(MESH_DIR / "tent.obj")
    build_crate(MESH_DIR / "crate.obj")
    build_barrel(MESH_DIR / "barrel.obj")
    build_pillar(MESH_DIR / "pillar_long.obj", 2.35, 0.38, 101)
    build_pillar(MESH_DIR / "pillar_short.obj", 1.3, 0.36, 202)

    make_tent_texture(TEX_DIR / "tent_canvas.png")
    make_crate_texture(TEX_DIR / "wood_crate.png")
    make_barrel_texture(TEX_DIR / "wood_barrel.png")


if __name__ == "__main__":
    main()
