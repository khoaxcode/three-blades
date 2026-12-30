"""Tạo 3 khối đá tảng low-poly bất đối xứng (.obj) khớp kích thước va chạm cũ."""

import math
from pathlib import Path

OUT_DIR = Path("assets/meshes")


def normalize(v: tuple[float, float, float]) -> tuple[float, float, float]:
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    return (v[0] / l, v[1] / l, v[2] / l)


def icosphere_1() -> tuple[list[tuple[float, float, float]], list[tuple[int, int, int]]]:
    """Tạo khối 20 mặt chia nhỏ 1 lần (42 đỉnh, 80 tam giác)."""
    t = (1.0 + math.sqrt(5.0)) / 2.0
    verts = [
        normalize((-1, t, 0)), normalize((1, t, 0)), normalize((-1, -t, 0)), normalize((1, -t, 0)),
        normalize((0, -1, t)), normalize((0, 1, t)), normalize((0, -1, -t)), normalize((0, 1, -t)),
        normalize((t, 0, -1)), normalize((t, 0, 1)), normalize((-t, 0, -1)), normalize((-t, 0, 1)),
    ]
    faces = [
        (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
        (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
        (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
        (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
    ]

    mid_cache: dict[tuple[int, int], int] = {}

    def midpoint(i: int, j: int) -> int:
        key = (min(i, j), max(i, j))
        if key not in mid_cache:
            a, b = verts[i], verts[j]
            verts.append(normalize(((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5, (a[2] + b[2]) * 0.5)))
            mid_cache[key] = len(verts) - 1
        return mid_cache[key]

    new_faces: list[tuple[int, int, int]] = []
    for a, b, c in faces:
        ab = midpoint(a, b)
        bc = midpoint(b, c)
        ca = midpoint(c, a)
        new_faces.extend([(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)])
    return verts, new_faces


def build_boulder(size: tuple[float, float, float], seed: float, out_path: Path) -> None:
    verts, faces = icosphere_1()
    deformed: list[tuple[float, float, float]] = []

    for x, y, z in verts:
        # Biến dạng tự nhiên để tạo dáng tảng đá góc cạnh
        n = (
            math.sin(x * 3.1 + seed) * math.cos(y * 2.7 + seed * 1.7) * 0.16
            + math.cos(z * 3.7 - seed * 2.1) * 0.11
            + math.sin((x + y - z) * 4.3 + seed * 0.9) * 0.08
        )
        r = 1.0 + n
        px, py, pz = x * r, y * r, z * r
        # Làm phẳng nhẹ phần đáy để tảng đá bám chắc mặt đất
        if py < -0.55:
            py = -0.55 + (py + 0.55) * 0.25
        deformed.append((px, py, pz))

    # Chuẩn hóa kích thước vừa khít đúng khung va chạm (size)
    xs = [v[0] for v in deformed]
    ys = [v[1] for v in deformed]
    zs = [v[2] for v in deformed]
    cx, cy, cz = (min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5, (min(zs) + max(zs)) * 0.5
    sx = size[0] / (max(xs) - min(xs))
    sy = size[1] / (max(ys) - min(ys))
    sz = size[2] / (max(zs) - min(zs))
    scaled = [((v[0] - cx) * sx, (v[1] - cy) * sy, (v[2] - cz) * sz) for v in deformed]

    lines = [f"# Low-poly boulder {out_path.stem}"]
    for vx, vy, vz in scaled:
        lines.append(f"v {vx:.5f} {vy:.5f} {vz:.5f}")

    # Tính pháp tuyến phẳng theo từng mặt tam giác để tạo khối đá sắc nét
    for idx, (a, b, c) in enumerate(faces, start=1):
        va, vb, vc = scaled[a], scaled[b], scaled[c]
        ux, uy, uz = vb[0] - va[0], vb[1] - va[1], vb[2] - va[2]
        wx, wy, wz = vc[0] - va[0], vc[1] - va[1], vc[2] - va[2]
        nx, ny, nz = normalize((uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx))
        lines.append(f"vn {nx:.5f} {ny:.5f} {nz:.5f}")
        lines.append(f"f {a + 1}//{idx} {b + 1}//{idx} {c + 1}//{idx}")

    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Saved {out_path} (size={size})")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_boulder((1.4, 1.2, 1.4), 1.3, OUT_DIR / "rock1.obj")
    build_boulder((1.8, 1.5, 1.2), 4.7, OUT_DIR / "rock2.obj")
    build_boulder((1.2, 1.0, 1.6), 8.2, OUT_DIR / "rock3.obj")


if __name__ == "__main__":
    main()
