"""Build all solid 3D HD-2D .obj assets for Aurelith into assets/meshes/.

Generates 22 watertight, outward-normal-verified .obj meshes with world-scaled
UVs (~0.30-0.45 repeat/meter for 128px textures at ~32 px/m), clean bottom
origins, and deterministic silhouettes matching docs/concepts/titan.png.

Run with:
    python3.14 tools/build_3d_assets.py
"""

from __future__ import annotations

import math
import random
from pathlib import Path
from typing import Callable, Iterable

OUT_DIR = Path("assets/meshes")

Vec3 = tuple[float, float, float]
Vec2 = tuple[float, float]


# ---------------------------------------------------------------------------
# Vector math helpers
# ---------------------------------------------------------------------------

def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_scale(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_len(a: Vec3) -> float:
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_norm(a: Vec3) -> Vec3:
    length = v_len(a)
    if length < 1e-12:
        return (0.0, 1.0, 0.0)
    return (a[0] / length, a[1] / length, a[2] / length)


def v_rotate_x(p: Vec3, angle: float) -> Vec3:
    c, s = math.cos(angle), math.sin(angle)
    return (p[0], p[1] * c - p[2] * s, p[1] * s + p[2] * c)


def v_rotate_y(p: Vec3, angle: float) -> Vec3:
    c, s = math.cos(angle), math.sin(angle)
    return (p[0] * c + p[2] * s, p[1], -p[0] * s + p[2] * c)


def v_rotate_z(p: Vec3, angle: float) -> Vec3:
    c, s = math.cos(angle), math.sin(angle)
    return (p[0] * c - p[1] * s, p[0] * s + p[1] * c, p[2])


def tri_normal(a: Vec3, b: Vec3, c: Vec3) -> Vec3:
    return v_norm(v_cross(v_sub(b, a), v_sub(c, a)))


def tri_area2(a: Vec3, b: Vec3, c: Vec3) -> float:
    return v_len(v_cross(v_sub(b, a), v_sub(c, a)))


def box_uv(p: Vec3, n: Vec3, scale: float) -> Vec2:
    ax, ay, az = abs(n[0]), abs(n[1]), abs(n[2])
    if ax >= ay and ax >= az:
        return (p[2] * scale, p[1] * scale)
    if ay >= ax and ay >= az:
        return (p[0] * scale, p[2] * scale)
    return (p[0] * scale, p[1] * scale)


# ---------------------------------------------------------------------------
# MeshBuilder
# ---------------------------------------------------------------------------

class MeshBuilder:
    """Collects geometry with per-material grouping and outward-winding helpers."""

    def __init__(self, default_material: str = "default", uv_scale: float = 0.35) -> None:
        self.default_material = default_material
        self.uv_scale = uv_scale
        self.verts: list[Vec3] = []
        self.uvs: list[Vec2] = []
        self.norms: list[Vec3] = []
        # Each entry: (material_name, ((vi, vti, vni), (vi, vti, vni), (vi, vti, vni)))
        self.tris: list[tuple[str, tuple[tuple[int, int, int], tuple[int, int, int], tuple[int, int, int]]]] = []
        self._mat_order: list[str] = []

    def _register_mat(self, mat: str) -> str:
        if mat not in self._mat_order:
            self._mat_order.append(mat)
        return mat

    def add_vert(self, p: Vec3) -> int:
        self.verts.append((float(p[0]), float(p[1]), float(p[2])))
        return len(self.verts) - 1

    def add_uv(self, uv: Vec2) -> int:
        self.uvs.append((float(uv[0]), float(uv[1])))
        return len(self.uvs) - 1

    def add_norm(self, n: Vec3) -> int:
        nn = v_norm(n)
        self.norms.append(nn)
        return len(self.norms) - 1

    def add_tri(
        self,
        a: int,
        b: int,
        c: int,
        mat: str | None = None,
        uvs: tuple[Vec2, Vec2, Vec2] | None = None,
        norms: tuple[Vec3, Vec3, Vec3] | None = None,
        uv_scale: float | None = None,
        outward_from: Vec3 | None = None,
    ) -> None:
        pa, pb, pc = self.verts[a], self.verts[b], self.verts[c]
        if tri_area2(pa, pb, pc) < 1e-10:
            return
        if outward_from is not None:
            fn = v_cross(v_sub(pb, pa), v_sub(pc, pa))
            center = ((pa[0] + pb[0] + pc[0]) / 3.0, (pa[1] + pb[1] + pc[1]) / 3.0, (pa[2] + pb[2] + pc[2]) / 3.0)
            if v_dot(fn, v_sub(center, outward_from)) < 0.0:
                b, c = c, b
                pb, pc = pc, pb
                if uvs is not None:
                    uvs = (uvs[0], uvs[2], uvs[1])
                if norms is not None:
                    norms = (norms[0], norms[2], norms[1])

        m = self._register_mat(mat or self.default_material)
        fn = tri_normal(pa, pb, pc)
        sc = self.uv_scale if uv_scale is None else uv_scale
        if uvs is None:
            uva = box_uv(pa, fn, sc)
            uvb = box_uv(pb, fn, sc)
            uvc = box_uv(pc, fn, sc)
        else:
            uva, uvb, uvc = uvs
        ua = self.add_uv(uva)
        ub = self.add_uv(uvb)
        uc = self.add_uv(uvc)
        if norms is None:
            ni = self.add_norm(fn)
            na = nb = nc = ni
        else:
            na = self.add_norm(norms[0])
            nb = self.add_norm(norms[1])
            nc = self.add_norm(norms[2])
        self.tris.append((m, ((a, ua, na), (b, ub, nb), (c, uc, nc))))

    def add_quad(
        self,
        a: int,
        b: int,
        c: int,
        d: int,
        mat: str | None = None,
        uvs: tuple[Vec2, Vec2, Vec2, Vec2] | None = None,
        norms: tuple[Vec3, Vec3, Vec3, Vec3] | None = None,
        uv_scale: float | None = None,
        outward_from: Vec3 | None = None,
    ) -> None:
        u1 = (uvs[0], uvs[1], uvs[2]) if uvs is not None else None
        u2 = (uvs[0], uvs[2], uvs[3]) if uvs is not None else None
        n1 = (norms[0], norms[1], norms[2]) if norms is not None else None
        n2 = (norms[0], norms[2], norms[3]) if norms is not None else None
        self.add_tri(a, b, c, mat=mat, uvs=u1, norms=n1, uv_scale=uv_scale, outward_from=outward_from)
        self.add_tri(a, c, d, mat=mat, uvs=u2, norms=n2, uv_scale=uv_scale, outward_from=outward_from)

    def add_box(
        self,
        cx: float,
        cy: float,
        cz: float,
        sx: float,
        sy: float,
        sz: float,
        mat: str | None = None,
        uv_scale: float | None = None,
        rot: Vec3 = (0.0, 0.0, 0.0),
    ) -> None:
        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        local = [
            (-hx, -hy, hz), (hx, -hy, hz), (hx, hy, hz), (-hx, hy, hz),
            (-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz),
        ]
        rx, ry, rz = rot
        idx = []
        for p in local:
            q = v_rotate_x(p, rx)
            q = v_rotate_y(q, ry)
            q = v_rotate_z(q, rz)
            idx.append(self.add_vert((q[0] + cx, q[1] + cy, q[2] + cz)))
        # Outward CCW faces
        faces = (
            (0, 1, 2, 3),  # +Z
            (5, 4, 7, 6),  # -Z
            (1, 5, 6, 2),  # +X
            (4, 0, 3, 7),  # -X
            (3, 2, 6, 7),  # +Y
            (4, 5, 1, 0),  # -Y
        )
        for f0, f1, f2, f3 in faces:
            self.add_quad(idx[f0], idx[f1], idx[f2], idx[f3], mat=mat, uv_scale=uv_scale)

    def add_box_bounds(
        self,
        x0: float, x1: float,
        y0: float, y1: float,
        z0: float, z1: float,
        mat: str | None = None,
        uv_scale: float | None = None,
    ) -> None:
        self.add_box(
            (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5,
            abs(x1 - x0), abs(y1 - y0), abs(z1 - z0),
            mat=mat, uv_scale=uv_scale,
        )

    def add_extruded_poly_z(
        self,
        poly: list[tuple[float, float]],
        z0: float,
        z1: float,
        mat: str | None = None,
        uv_scale: float | None = None,
    ) -> None:
        """Extrude a convex/star 2D XY CCW polygon from z0 to z1 (z1 > z0)."""
        if z1 < z0:
            z0, z1 = z1, z0
        # Ensure CCW in XY plane using signed area
        area = 0.0
        for i in range(len(poly)):
            x0, y0 = poly[i]
            x1, y1 = poly[(i + 1) % len(poly)]
            area += x0 * y1 - x1 * y0
        if area < 0.0:
            poly = list(reversed(poly))

        cx = sum(p[0] for p in poly) / len(poly)
        cy = sum(p[1] for p in poly) / len(poly)
        front = [self.add_vert((x, y, z1)) for x, y in poly]
        back = [self.add_vert((x, y, z0)) for x, y in poly]
        fc = self.add_vert((cx, cy, z1))
        bc = self.add_vert((cx, cy, z0))

        n = len(poly)
        for i in range(n):
            ni = (i + 1) % n
            # Side wall outward CCW
            self.add_quad(back[i], back[ni], front[ni], front[i], mat=mat, uv_scale=uv_scale)
            # Front cap (+Z)
            self.add_tri(fc, front[i], front[ni], mat=mat, uv_scale=uv_scale)
            # Back cap (-Z)
            self.add_tri(bc, back[ni], back[i], mat=mat, uv_scale=uv_scale)

    def add_extruded_poly_x(
        self,
        poly_yz: list[tuple[float, float]],
        x0: float,
        x1: float,
        mat: str | None = None,
        uv_scale: float | None = None,
    ) -> None:
        """Extrude a convex/star 2D YZ polygon of (y, z) pairs from x0 to x1 (x1 > x0)."""
        if x1 < x0:
            x0, x1 = x1, x0
        area = 0.0
        for i in range(len(poly_yz)):
            y0, z0 = poly_yz[i]
            y1, z1 = poly_yz[(i + 1) % len(poly_yz)]
            area += y0 * z1 - y1 * z0
        if area < 0.0:
            poly_yz = list(reversed(poly_yz))

        cy = sum(p[0] for p in poly_yz) / len(poly_yz)
        cz = sum(p[1] for p in poly_yz) / len(poly_yz)
        pos_x = [self.add_vert((x1, y, z)) for y, z in poly_yz]
        neg_x = [self.add_vert((x0, y, z)) for y, z in poly_yz]
        pc = self.add_vert((x1, cy, cz))
        nc = self.add_vert((x0, cy, cz))

        n = len(poly_yz)
        for i in range(n):
            ni = (i + 1) % n
            self.add_quad(neg_x[i], neg_x[ni], pos_x[ni], pos_x[i], mat=mat, uv_scale=uv_scale)
            self.add_tri(pc, pos_x[i], pos_x[ni], mat=mat, uv_scale=uv_scale)
            self.add_tri(nc, neg_x[ni], neg_x[i], mat=mat, uv_scale=uv_scale)

    def add_loft(
        self,
        rings: list[list[Vec3]],
        mat: str | None = None,
        uv_scale: float | None = None,
        cap_bottom: bool = True,
        cap_top: bool = True,
        smooth_sides: bool = False,
        cyl_uv: bool = False,
    ) -> None:
        """Connect closed rings of equal vertex count with verified outward normals.

        Rings should progress bottom -> top (increasing Y or along axis).
        """
        n_rings = len(rings)
        if n_rings < 2:
            return
        seg = len(rings[0])
        ring_idx = [[self.add_vert(p) for p in r] for r in rings]

        # Test winding direction against overall centroid
        all_pts = [p for r in rings for p in r]
        cx = sum(p[0] for p in all_pts) / len(all_pts)
        cy = sum(p[1] for p in all_pts) / len(all_pts)
        cz = sum(p[2] for p in all_pts) / len(all_pts)
        centroid = (cx, cy, cz)

        # Check sample side normal
        flip = False
        r0, r1 = rings[0], rings[1]
        score = 0.0
        for i in range(seg):
            ni = (i + 1) % seg
            fn = v_cross(v_sub(r0[ni], r0[i]), v_sub(r1[ni], r0[i]))
            mid = v_scale(v_add(v_add(r0[i], r0[ni]), v_add(r1[i], r1[ni])), 0.25)
            score += v_dot(fn, v_sub(mid, centroid))
        if score < 0.0:
            flip = True

        sc = self.uv_scale if uv_scale is None else uv_scale
        # Compute cumulative U/V for cylindrical UV mapping
        v_coords = [0.0]
        for r in range(1, n_rings):
            c_prev = tuple(sum(p[k] for p in rings[r - 1]) / seg for k in range(3))
            c_curr = tuple(sum(p[k] for p in rings[r]) / seg for k in range(3))
            v_coords.append(v_coords[-1] + v_len(v_sub(c_curr, c_prev)))

        avg_perim = 0.0
        for r in rings:
            avg_perim += sum(v_len(v_sub(r[(i + 1) % seg], r[i])) for i in range(seg))
        avg_perim /= n_rings

        # Precompute vertex normals if smooth
        v_norms: list[list[Vec3]] | None = None
        if smooth_sides:
            accum = [[(0.0, 0.0, 0.0) for _ in range(seg)] for _ in range(n_rings)]
            for r in range(n_rings - 1):
                for i in range(seg):
                    ni = (i + 1) % seg
                    p0, p1, p2, p3 = rings[r][i], rings[r][ni], rings[r + 1][ni], rings[r + 1][i]
                    if flip:
                        n = v_cross(v_sub(p3, p0), v_sub(p1, p0))
                    else:
                        n = v_cross(v_sub(p1, p0), v_sub(p2, p0))
                    n = v_norm(n)
                    for rr, ii in ((r, i), (r, ni), (r + 1, ni), (r + 1, i)):
                        accum[rr][ii] = v_add(accum[rr][ii], n)
            v_norms = [[v_norm(n) for n in row] for row in accum]

        for r in range(n_rings - 1):
            for i in range(seg):
                ni = (i + 1) % seg
                a, b, c, d = ring_idx[r][i], ring_idx[r][ni], ring_idx[r + 1][ni], ring_idx[r + 1][i]
                uv_quad = None
                if cyl_uv:
                    u0 = (i / seg) * avg_perim * sc
                    u1 = ((i + 1) / seg) * avg_perim * sc
                    vv0 = v_coords[r] * sc
                    vv1 = v_coords[r + 1] * sc
                    uv_quad = ((u0, vv0), (u1, vv0), (u1, vv1), (u0, vv1))
                n_quad = None
                if v_norms is not None:
                    n_quad = (v_norms[r][i], v_norms[r][ni], v_norms[r + 1][ni], v_norms[r + 1][i])
                if flip:
                    uv_f = (uv_quad[0], uv_quad[3], uv_quad[2], uv_quad[1]) if uv_quad else None
                    n_f = (n_quad[0], n_quad[3], n_quad[2], n_quad[1]) if n_quad else None
                    self.add_quad(a, d, c, b, mat=mat, uvs=uv_f, norms=n_f, uv_scale=sc)
                else:
                    self.add_quad(a, b, c, d, mat=mat, uvs=uv_quad, norms=n_quad, uv_scale=sc)

        if cap_bottom:
            bc_pos = (
                sum(p[0] for p in rings[0]) / seg,
                sum(p[1] for p in rings[0]) / seg,
                sum(p[2] for p in rings[0]) / seg,
            )
            bc = self.add_vert(bc_pos)
            for i in range(seg):
                ni = (i + 1) % seg
                if flip:
                    self.add_tri(bc, ring_idx[0][i], ring_idx[0][ni], mat=mat, uv_scale=sc)
                else:
                    self.add_tri(bc, ring_idx[0][ni], ring_idx[0][i], mat=mat, uv_scale=sc)

        if cap_top:
            tc_pos = (
                sum(p[0] for p in rings[-1]) / seg,
                sum(p[1] for p in rings[-1]) / seg,
                sum(p[2] for p in rings[-1]) / seg,
            )
            tc = self.add_vert(tc_pos)
            for i in range(seg):
                ni = (i + 1) % seg
                if flip:
                    self.add_tri(tc, ring_idx[-1][ni], ring_idx[-1][i], mat=mat, uv_scale=sc)
                else:
                    self.add_tri(tc, ring_idx[-1][i], ring_idx[-1][ni], mat=mat, uv_scale=sc)

    def add_cylinder_between(
        self,
        p0: Vec3,
        p1: Vec3,
        r0: float,
        r1: float,
        sides: int = 8,
        mat: str | None = None,
        uv_scale: float | None = None,
        cap_ends: bool = True,
        smooth_sides: bool = False,
    ) -> None:
        axis = v_sub(p1, p0)
        length = v_len(axis)
        if length < 1e-6:
            return
        d = v_scale(axis, 1.0 / length)
        ref = (0.0, 1.0, 0.0) if abs(d[1]) < 0.9 else (1.0, 0.0, 0.0)
        u = v_norm(v_cross(d, ref))
        v = v_norm(v_cross(d, u))
        ring0, ring1 = [], []
        for i in range(sides):
            ang = 2.0 * math.pi * i / sides
            ca, sa = math.cos(ang), math.sin(ang)
            radial = v_add(v_scale(u, ca), v_scale(v, sa))
            ring0.append(v_add(p0, v_scale(radial, r0)))
            ring1.append(v_add(p1, v_scale(radial, r1)))
        self.add_loft(
            [ring0, ring1],
            mat=mat,
            uv_scale=uv_scale,
            cap_bottom=cap_ends,
            cap_top=cap_ends,
            smooth_sides=smooth_sides,
            cyl_uv=True,
        )

    def add_tube_along_path(
        self,
        points: list[Vec3],
        radius: float,
        sides: int = 6,
        mat: str | None = None,
        uv_scale: float | None = None,
        cap_ends: bool = True,
    ) -> None:
        if len(points) < 2:
            return
        rings: list[list[Vec3]] = []
        prev_u: Vec3 | None = None
        for idx, pt in enumerate(points):
            if idx == 0:
                tangent = v_norm(v_sub(points[1], points[0]))
            elif idx == len(points) - 1:
                tangent = v_norm(v_sub(points[-1], points[-2]))
            else:
                tangent = v_norm(v_add(v_sub(points[idx], points[idx - 1]), v_sub(points[idx + 1], points[idx])))
            if prev_u is None:
                ref = (0.0, 0.0, 1.0) if abs(tangent[2]) < 0.9 else (1.0, 0.0, 0.0)
                u = v_norm(v_cross(tangent, ref))
            else:
                # Parallel transport
                proj = v_sub(prev_u, v_scale(tangent, v_dot(prev_u, tangent)))
                u = v_norm(proj) if v_len(proj) > 1e-5 else v_norm(v_cross(tangent, (1.0, 0.0, 0.0)))
            prev_u = u
            v = v_norm(v_cross(tangent, u))
            ring = []
            for s in range(sides):
                ang = 2.0 * math.pi * s / sides
                radial = v_add(v_scale(u, math.cos(ang)), v_scale(v, math.sin(ang)))
                ring.append(v_add(pt, v_scale(radial, radius)))
            rings.append(ring)
        self.add_loft(rings, mat=mat, uv_scale=uv_scale, cap_bottom=cap_ends, cap_top=cap_ends, cyl_uv=True)

    def add_displaced_icosphere(
        self,
        rx: float,
        ry: float,
        rz: float,
        subdiv: int,
        disp_fn: Callable[[Vec3], float],
        flat_bottom_y: float | None = 0.0,
        mat: str | None = None,
        uv_scale: float | None = None,
        center: Vec3 = (0.0, 0.0, 0.0),
    ) -> None:
        phi = (1.0 + math.sqrt(5.0)) * 0.5
        base_verts = [
            v_norm((-1, phi, 0)), v_norm((1, phi, 0)), v_norm((-1, -phi, 0)), v_norm((1, -phi, 0)),
            v_norm((0, -1, phi)), v_norm((0, 1, phi)), v_norm((0, -1, -phi)), v_norm((0, 1, -phi)),
            v_norm((phi, 0, -1)), v_norm((phi, 0, 1)), v_norm((-phi, 0, -1)), v_norm((-phi, 0, 1)),
        ]
        faces = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
        ]
        cache: dict[tuple[int, int], int] = {}

        def midpoint(i0: int, i1: int) -> int:
            key = (min(i0, i1), max(i0, i1))
            if key in cache:
                return cache[key]
            m = v_norm(v_add(base_verts[i0], base_verts[i1]))
            base_verts.append(m)
            idx = len(base_verts) - 1
            cache[key] = idx
            return idx

        for _ in range(subdiv):
            new_faces = []
            for a, b, c in faces:
                ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
                new_faces.extend([(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)])
            faces = new_faces

        # Apply organic displacement
        pts: list[Vec3] = []
        for d in base_verts:
            s = disp_fn(d)
            p = (d[0] * rx * s + center[0], d[1] * ry * s + center[1], d[2] * rz * s + center[2])
            if flat_bottom_y is not None and p[1] < flat_bottom_y:
                p = (p[0], flat_bottom_y, p[2])
            pts.append(p)

        # Shift up if flat_bottom_y is set and min_y > flat_bottom_y? No, clamp already grounds bottom at flat_bottom_y.
        if flat_bottom_y is not None:
            min_y = min(p[1] for p in pts)
            if min_y > flat_bottom_y:
                dy = flat_bottom_y - min_y
                pts = [(p[0], p[1] + dy, p[2]) for p in pts]

        local_idx = [self.add_vert(p) for p in pts]
        local_center = (
            sum(p[0] for p in pts) / len(pts),
            sum(p[1] for p in pts) / len(pts),
            sum(p[2] for p in pts) / len(pts),
        )
        for a, b, c in faces:
            self.add_tri(local_idx[a], local_idx[b], local_idx[c], mat=mat, uv_scale=uv_scale, outward_from=local_center)

    def shift_to_y_min(self, target_y: float = 0.0) -> None:
        if not self.verts:
            return
        min_y = min(p[1] for p in self.verts)
        dy = target_y - min_y
        if abs(dy) > 1e-6:
            self.verts = [(p[0], p[1] + dy, p[2]) for p in self.verts]

    def write_obj(self, path: Path, comment: str = "") -> None:
        # Group triangles cleanly in deterministic material order
        mat_buckets: dict[str, list] = {m: [] for m in self._mat_order}
        for m, tri in self.tris:
            mat_buckets[m].append(tri)

        lines = [f"# Aurelith HD-2D Asset: {path.name}"]
        if comment:
            lines.append(f"# {comment}")
        lines.append(f"# Surfaces: " + ", ".join(f"{i}:{m}" for i, m in enumerate(self._mat_order)))

        for vx, vy, vz in self.verts:
            lines.append(f"v {vx:.5f} {vy:.5f} {vz:.5f}")
        for u, v in self.uvs:
            lines.append(f"vt {u:.5f} {v:.5f}")
        for nx, ny, nz in self.norms:
            lines.append(f"vn {nx:.5f} {ny:.5f} {nz:.5f}")

        for m in self._mat_order:
            bucket = mat_buckets[m]
            if not bucket:
                continue
            lines.append(f"usemtl {m}")
            for (a, ua, na), (b, ub, nb), (c, uc, nc) in bucket:
                lines.append(f"f {a + 1}/{ua + 1}/{na + 1} {b + 1}/{ub + 1}/{nb + 1} {c + 1}/{uc + 1}/{nc + 1}")

        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
# Shared architectural helpers
# ---------------------------------------------------------------------------

def add_fluted_ring(
    cx: float,
    cy: float,
    cz: float,
    outer_r: float,
    flutes: int = 12,
    flute_depth: float = 0.032,
    top_y_fn: Callable[[float, float], float] | None = None,
) -> list[Vec3]:
    """Generate a 12-flute column cross-section (36 vertices: ridge-trough-ridge)."""
    pts: list[Vec3] = []
    steps = flutes * 3
    for i in range(steps):
        ang = 2.0 * math.pi * i / steps
        phase = i % 3
        r = outer_r if phase != 1 else (outer_r - flute_depth)
        x = cx + math.cos(ang) * r
        z = cz + math.sin(ang) * r
        y = cy if top_y_fn is None else top_y_fn(x, z)
        pts.append((x, y, z))
    return pts


def add_arch_voussoirs(
    mb: MeshBuilder,
    cx: float,
    cy: float,
    z0: float,
    z1: float,
    r_in: float,
    r_out: float,
    n_blocks: int = 11,
    mat: str = "stone",
    rng: random.Random | None = None,
    keystone_extra: float = 0.055,
    uv_scale: float = 0.34,
) -> None:
    """Build real 3D semicircular arch ring from individual stone voussoir wedges."""
    mid_idx = n_blocks // 2
    for i in range(n_blocks):
        a0 = math.pi * i / n_blocks
        a1 = math.pi * (i + 1) / n_blocks
        # Slight alternating proud relief for crisp Romanesque stone shadow lines
        relief_z = 0.0
        relief_r = 0.0
        if i == mid_idx:
            relief_z = keystone_extra
            relief_r = 0.08
        elif i % 2 == 0:
            relief_z = 0.025
            relief_r = 0.02
        if rng is not None:
            relief_r += rng.uniform(-0.012, 0.016)
        ro = r_out + relief_r
        # Counter-clockwise polygon in XY plane (from angle a0 to a1)
        poly = [
            (cx + math.cos(a0) * r_in, cy + math.sin(a0) * r_in),
            (cx + math.cos(a0) * ro, cy + math.sin(a0) * ro),
            (cx + math.cos(a1) * ro, cy + math.sin(a1) * ro),
            (cx + math.cos(a1) * r_in, cy + math.sin(a1) * r_in),
        ]
        mb.add_extruded_poly_z(poly, z0 - relief_z, z1 + relief_z, mat=mat, uv_scale=uv_scale)


def add_spandrel_over_arch(
    mb: MeshBuilder,
    x_left: float,
    x_right: float,
    arch_cx: float,
    arch_cy: float,
    r_arch: float,
    y_top: float,
    z0: float,
    z1: float,
    segments: int = 12,
    mat: str = "stone",
    uv_scale: float = 0.34,
) -> None:
    """Fill masonry cleanly ABOVE a semicircular arch extrados without occluding opening."""
    # Split into left and right spandrel strips over [x_left, x_right]
    xs = [x_left + (x_right - x_left) * i / segments for i in range(segments + 1)]
    for i in range(segments):
        xa, xb = xs[i], xs[i + 1]
        dx_a = xa - arch_cx
        dx_b = xb - arch_cx
        ya = arch_cy + math.sqrt(max(0.0, r_arch * r_arch - dx_a * dx_a)) if abs(dx_a) < r_arch else arch_cy
        yb = arch_cy + math.sqrt(max(0.0, r_arch * r_arch - dx_b * dx_b)) if abs(dx_b) < r_arch else arch_cy
        ya = min(ya, y_top - 0.04)
        yb = min(yb, y_top - 0.04)
        poly = [(xa, ya), (xb, yb), (xb, y_top), (xa, y_top)]
        mb.add_extruded_poly_z(poly, z0, z1, mat=mat, uv_scale=uv_scale)


def add_arch_voussoirs_x(
    mb: MeshBuilder,
    cz: float,
    cy: float,
    x0: float,
    x1: float,
    r_in: float,
    r_out: float,
    n_blocks: int = 9,
    mat: str = "stone",
    rng: random.Random | None = None,
    keystone_extra: float = 0.045,
    uv_scale: float = 0.34,
) -> None:
    """Build real 3D semicircular arch ring in the YZ plane extruded along X."""
    mid_idx = n_blocks // 2
    for i in range(n_blocks):
        a0 = math.pi * i / n_blocks
        a1 = math.pi * (i + 1) / n_blocks
        relief_x = 0.0
        relief_r = 0.0
        if i == mid_idx:
            relief_x = keystone_extra
            relief_r = 0.065
        elif i % 2 == 0:
            relief_x = 0.022
            relief_r = 0.018
        if rng is not None:
            relief_r += rng.uniform(-0.010, 0.014)
        ro = r_out + relief_r
        poly_yz = [
            (cy + math.sin(a0) * r_in, cz + math.cos(a0) * r_in),
            (cy + math.sin(a0) * ro, cz + math.cos(a0) * ro),
            (cy + math.sin(a1) * ro, cz + math.cos(a1) * ro),
            (cy + math.sin(a1) * r_in, cz + math.cos(a1) * r_in),
        ]
        mb.add_extruded_poly_x(poly_yz, x0 - relief_x, x1 + relief_x, mat=mat, uv_scale=uv_scale)


def add_spandrel_over_arch_x(
    mb: MeshBuilder,
    z_left: float,
    z_right: float,
    arch_cz: float,
    arch_cy: float,
    r_arch: float,
    y_top: float,
    x0: float,
    x1: float,
    segments: int = 10,
    mat: str = "stone",
    uv_scale: float = 0.34,
) -> None:
    """Fill masonry cleanly ABOVE a semicircular YZ arch extrados extruded along X."""
    zs = [z_left + (z_right - z_left) * i / segments for i in range(segments + 1)]
    for i in range(segments):
        za, zb = zs[i], zs[i + 1]
        dz_a = za - arch_cz
        dz_b = zb - arch_cz
        ya = arch_cy + math.sqrt(max(0.0, r_arch * r_arch - dz_a * dz_a)) if abs(dz_a) < r_arch else arch_cy
        yb = arch_cy + math.sqrt(max(0.0, r_arch * r_arch - dz_b * dz_b)) if abs(dz_b) < r_arch else arch_cy
        ya = min(ya, y_top - 0.04)
        yb = min(yb, y_top - 0.04)
        poly_yz = [(ya, za), (yb, zb), (y_top, zb), (y_top, za)]
        mb.add_extruded_poly_x(poly_yz, x0, x1, mat=mat, uv_scale=uv_scale)


def add_beveled_stone_block(
    mb: MeshBuilder,
    cx: float,
    cy: float,
    cz: float,
    sx: float,
    sy: float,
    sz: float,
    bevel: float = 0.055,
    mat: str = "stone",
    uv_scale: float = 0.38,
    rot: Vec3 = (0.0, 0.0, 0.0),
    jitter: float = 0.0,
    rng: random.Random | None = None,
) -> None:
    """Create a chunky octagonal-beveled rectangular stone block."""
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    bx = min(bevel, hx * 0.35)
    bz = min(bevel, hz * 0.35)
    by = min(bevel, hy * 0.35)

    def ring_pts(y: float, inset_x: float, inset_z: float) -> list[Vec3]:
        rx, rz = hx - inset_x, hz - inset_z
        ix, iz = max(0.01, rx - bx), max(0.01, rz - bz)
        pts = [
            (-ix, y, rz), (ix, y, rz), (rx, y, iz), (rx, y, -iz),
            (ix, y, -rz), (-ix, y, -rz), (-rx, y, -iz), (-rx, y, iz),
        ]
        out = []
        for p in pts:
            j = (rng.uniform(-jitter, jitter), rng.uniform(-jitter * 0.6, jitter * 0.6), rng.uniform(-jitter, jitter)) if (rng and jitter > 0.0) else (0.0, 0.0, 0.0)
            q = (p[0] + j[0], p[1] + j[1], p[2] + j[2])
            q = v_rotate_x(q, rot[0])
            q = v_rotate_y(q, rot[1])
            q = v_rotate_z(q, rot[2])
            out.append((q[0] + cx, q[1] + cy, q[2] + cz))
        return out

    rings = [
        ring_pts(-hy, by * 0.65, by * 0.65),
        ring_pts(-hy + by, 0.0, 0.0),
        ring_pts(hy - by, 0.0, 0.0),
        ring_pts(hy, by * 0.72, by * 0.72),
    ]
    mb.add_loft(rings, mat=mat, uv_scale=uv_scale, cap_bottom=True, cap_top=True)


# ---------------------------------------------------------------------------
# 1. Temple Ruins Kit (matching D1-E1)
# ---------------------------------------------------------------------------

def add_weathered_cap_block(
    mb: MeshBuilder,
    x0: float, x1: float,
    y0: float, y1: float,
    z0: float, z1: float,
    slope_x: float = 0.0,
    slope_z: float = 0.0,
    top_inset_x0: float = 0.0,
    top_inset_x1: float = 0.0,
    top_inset_z0: float = 0.0,
    top_inset_z1: float = 0.0,
    bevel: float = 0.055,
    top_bevel: float = 0.065,
    mat: str = "stone",
    uv_scale: float = 0.33,
    rng: random.Random | None = None,
    chip: float = 0.022,
) -> None:
    """Build a watertight beveled masonry block with sloped, chipped ruined top."""
    if x1 < x0:
        x0, x1 = x1, x0
    if z1 < z0:
        z0, z1 = z1, z0
    if y1 <= y0 + 0.05:
        return

    cx = (x0 + x1) * 0.5
    cz = (z0 + z1) * 0.5
    w = x1 - x0
    d = z1 - z0
    h = y1 - y0
    bx = min(bevel, w * 0.24)
    bz = min(bevel, d * 0.24)
    by_bot = min(0.04, h * 0.14)
    by_top = min(top_bevel, h * 0.34)

    # Top bounds after asymmetric batter/step chamfering
    tx0 = min(cx - 0.04, x0 + max(0.0, top_inset_x0))
    tx1 = max(cx + 0.04, x1 - max(0.0, top_inset_x1))
    tz0 = min(cz - 0.04, z0 + max(0.0, top_inset_z0))
    tz1 = max(cz + 0.04, z1 - max(0.0, top_inset_z1))
    tbx = min(bx * 1.15, (tx1 - tx0) * 0.26)
    tbz = min(bz * 1.15, (tz1 - tz0) * 0.26)

    def oct_xz(ax0: float, ax1: float, az0: float, az1: float, cb_x: float, cb_z: float) -> list[tuple[float, float]]:
        return [
            (ax0 + cb_x, az1),
            (ax1 - cb_x, az1),
            (ax1, az1 - cb_z),
            (ax1, az0 + cb_z),
            (ax1 - cb_x, az0),
            (ax0 + cb_x, az0),
            (ax0, az0 + cb_z),
            (ax0, az1 - cb_z),
        ]

    # Mid-top shoulder ring just under final chamfer
    sx0 = x0 + (tx0 - x0) * 0.72
    sx1 = x1 + (tx1 - x1) * 0.72
    sz0 = z0 + (tz0 - z0) * 0.72
    sz1 = z1 + (tz1 - z1) * 0.72
    sbx = min(bx, (sx1 - sx0) * 0.25)
    sbz = min(bz, (sz1 - sz0) * 0.25)

    p_bot = oct_xz(x0 + bx * 0.35, x1 - bx * 0.35, z0 + bz * 0.35, z1 - bz * 0.35, bx * 0.75, bz * 0.75)
    p_low = oct_xz(x0, x1, z0, z1, bx, bz)
    p_shd = oct_xz(sx0, sx1, sz0, sz1, sbx, sbz)
    p_top = oct_xz(tx0 + tbx * 0.38, tx1 - tbx * 0.38, tz0 + tbz * 0.38, tz1 - tbz * 0.38, tbx * 0.85, tbz * 0.85)

    tw_half = max(0.05, (tx1 - tx0) * 0.5)
    td_half = max(0.05, (tz1 - tz0) * 0.5)

    def top_y(px: float, pz: float, jitter_scale: float) -> float:
        nx_u = max(-1.2, min(1.2, (px - cx) / max(0.05, w * 0.5)))
        nz_u = max(-1.2, min(1.2, (pz - cz) / max(0.05, d * 0.5)))
        j = rng.uniform(-chip, chip) * jitter_scale if (rng and chip > 0.0) else 0.0
        # Slight rounding drop near extreme outer corners for weathered stone silhouette
        edge_round = 0.015 * ((abs(px - cx) / max(0.08, tw_half)) ** 2.0 + (abs(pz - cz) / max(0.08, td_half)) ** 2.0)
        return y1 + slope_x * nx_u + slope_z * nz_u + j - edge_round

    rings: list[list[Vec3]] = []
    r0, r1, r2, r3 = [], [], [], []
    for i in range(8):
        px0, pz0 = p_bot[i]
        px1, pz1 = p_low[i]
        px2, pz2 = p_shd[i]
        px3, pz3 = p_top[i]
        jx = rng.uniform(-chip * 0.6, chip * 0.6) if (rng and chip > 0.0) else 0.0
        jz = rng.uniform(-chip * 0.6, chip * 0.6) if (rng and chip > 0.0) else 0.0
        yt = max(y0 + by_bot + by_top + 0.04, top_y(px3, pz3, 1.0))
        ys = max(y0 + by_bot + 0.025, yt - by_top)
        yl = min(ys - 0.02, y0 + by_bot)
        r0.append((px0, y0, pz0))
        r1.append((px1 + jx * 0.25, yl, pz1 + jz * 0.25))
        r2.append((px2 + jx * 0.65, ys, pz2 + jz * 0.65))
        r3.append((px3 + jx * 0.85, yt, pz3 + jz * 0.85))
    rings.extend([r0, r1, r2, r3])
    mb.add_loft(rings, mat=mat, uv_scale=uv_scale, cap_bottom=True, cap_top=True)


def build_temple_arch_main(path: Path) -> None:
    """~8.5 m W x 8.5 m H x 6.9 m D deep 3D ruined Romanesque sanctuary arcade."""
    mb = MeshBuilder("stone", uv_scale=0.33)
    rng = random.Random(101)

    wall_z0, wall_z1 = -1.20, 1.20  # Full 2.40 m thick monumental stone wall!
    pier_y_spring = 3.04

    # Three massive carved stone piers: left (-4.06..-2.50), center (-0.64..+0.64), right (+2.50..+3.96)
    piers = [
        (-4.06, -2.50),
        (-0.64, 0.64),
        (2.50, 3.96),
    ]
    for x0, x1 in piers:
        cx = (x0 + x1) * 0.5
        pw = x1 - x0
        # Bold protruding two-tier plinth base
        mb.add_box_bounds(x0 - 0.20, x1 + 0.20, 0.0, 0.36, wall_z0 - 0.28, wall_z1 + 0.28)
        mb.add_box_bounds(x0 - 0.11, x1 + 0.11, 0.36, 0.64, wall_z0 - 0.16, wall_z1 + 0.16)
        # Main thick ashlar shaft
        mb.add_box_bounds(x0, x1, 0.64, 2.74, wall_z0, wall_z1)
        # Deeply raised front/back Romanesque engaged pilasters
        mb.add_box_bounds(cx - pw * 0.30, cx + pw * 0.30, 0.64, 2.72, wall_z1, wall_z1 + 0.15)
        mb.add_box_bounds(cx - pw * 0.30, cx + pw * 0.30, 0.64, 2.72, wall_z0 - 0.15, wall_z0)
        # Stepped corner quoins for crisp grazing light/shadow edges
        for q_i in range(4):
            qy0 = 0.72 + q_i * 0.49
            qy1 = qy0 + 0.34
            q_pad = 0.07 if q_i % 2 == 0 else 0.025
            mb.add_box_bounds(x0 - q_pad, x0 + 0.26, qy0, qy1, wall_z0 - 0.06, wall_z1 + 0.06)
            mb.add_box_bounds(x1 - 0.26, x1 + q_pad, qy0, qy1, wall_z0 - 0.06, wall_z1 + 0.06)
        # Bold projecting impost ledges receiving the barrel vault & voussoirs
        mb.add_box_bounds(x0 - 0.12, x1 + 0.12, 2.74, 2.88, wall_z0 - 0.16, wall_z1 + 0.16)
        mb.add_box_bounds(x0 - 0.20, x1 + 0.20, 2.88, pier_y_spring, wall_z0 - 0.24, wall_z1 + 0.24)

    # TWO DEEP 3D semicircular barrel-vaulted arches (open underneath!)
    # Left arch span: -2.50 to -0.64 -> cx=-1.57, r_in=0.93
    # Right arch span: +0.64 to +2.50 -> cx=+1.57, r_in=0.93
    r_in = 0.93
    r_out = 1.40
    for arch_cx in (-1.57, 1.57):
        # Outer projecting front voussoir arch rim (+Z face)
        add_arch_voussoirs(
            mb, arch_cx, pier_y_spring, wall_z1 - 0.28, wall_z1 + 0.14,
            r_in=r_in - 0.02, r_out=r_out + 0.04, n_blocks=11, rng=rng, keystone_extra=0.08,
        )
        # Outer projecting rear voussoir arch rim (-Z face)
        add_arch_voussoirs(
            mb, arch_cx, pier_y_spring, wall_z0 - 0.14, wall_z0 + 0.28,
            r_in=r_in - 0.02, r_out=r_out + 0.04, n_blocks=11, rng=rng, keystone_extra=0.08,
        )
        # Deeply recessed main stone barrel vault spanning interior thickness
        add_arch_voussoirs(
            mb, arch_cx, pier_y_spring, wall_z0 + 0.26, wall_z1 - 0.26,
            r_in=r_in + 0.04, r_out=r_out - 0.02, n_blocks=11, rng=None, keystone_extra=0.0,
        )
        # Inner transverse Romanesque vault rib for unmistakable recessed shadow band
        add_arch_voussoirs(
            mb, arch_cx, pier_y_spring, -0.22, 0.22,
            r_in=r_in - 0.05, r_out=r_in + 0.14, n_blocks=11, rng=None, keystone_extra=0.02,
        )

    # Spandrel masonry & thick upper wall mass up to lower stringcourse (y=4.56)
    mb.add_box_bounds(-4.06, -2.50, pier_y_spring, 4.66, wall_z0, wall_z1)
    mb.add_box_bounds(-0.64, 0.64, pier_y_spring, 4.54, wall_z0, wall_z1)
    mb.add_box_bounds(2.50, 3.60, pier_y_spring, 4.62, wall_z0, wall_z1)
    # Beveled weathered far-right lower shoulder instead of square corner block
    add_weathered_cap_block(
        mb, 3.56, 4.00, pier_y_spring, 4.18, wall_z0 + 0.02, wall_z1 - 0.02,
        slope_x=-0.22, top_inset_x1=0.22, top_inset_z0=0.14, top_inset_z1=0.14,
        bevel=0.06, top_bevel=0.10, rng=rng, chip=0.025,
    )

    add_spandrel_over_arch(mb, -2.50, -0.64, -1.57, pier_y_spring, r_out - 0.06, 4.62, wall_z0, wall_z1, segments=12)
    add_spandrel_over_arch(mb, 0.64, 2.50, 1.57, pier_y_spring, r_out - 0.06, 4.58, wall_z0, wall_z1, segments=12)

    # --- Eroded Broken Horizontal Stringcourse Cornices (angled chipped ends, no boxy cuts!) ---
    add_weathered_cap_block(
        mb, -4.20, -0.44, 4.60, 4.79, wall_z0 - 0.16, wall_z1 + 0.16,
        slope_x=-0.04, top_inset_x1=0.38, top_inset_z0=0.06, top_inset_z1=0.06,
        bevel=0.045, top_bevel=0.055, rng=rng, chip=0.018,
    )
    add_weathered_cap_block(
        mb, -4.24, -0.92, 4.77, 4.97, wall_z0 - 0.24, wall_z1 + 0.24,
        slope_x=-0.06, top_inset_x1=0.52, top_inset_z0=0.08, top_inset_z1=0.08,
        bevel=0.05, top_bevel=0.065, rng=rng, chip=0.020,
    )
    # Chipped detached cornice tooth dangling beside central breach
    add_weathered_cap_block(
        mb, -0.82, -0.34, 4.74, 4.94, wall_z0 - 0.08, wall_z1 + 0.04,
        slope_x=-0.08, top_inset_x0=0.06, top_inset_x1=0.18, top_inset_z0=0.12, top_inset_z1=0.16,
        bevel=0.05, top_bevel=0.06, rng=rng, chip=0.022,
    )
    # Right cornice remnant framing the right arch tooth (eroded on both ends!)
    add_weathered_cap_block(
        mb, 1.18, 3.54, 4.56, 4.77, wall_z0 - 0.16, wall_z1 + 0.16,
        slope_x=0.04, top_inset_x0=0.40, top_inset_x1=0.32, top_inset_z0=0.06, top_inset_z1=0.06,
        bevel=0.045, top_bevel=0.06, rng=rng, chip=0.020,
    )
    add_weathered_cap_block(
        mb, 1.72, 3.24, 4.75, 4.96, wall_z0 - 0.22, wall_z1 + 0.22,
        slope_x=0.05, top_inset_x0=0.28, top_inset_x1=0.26, top_inset_z0=0.08, top_inset_z1=0.08,
        bevel=0.05, top_bevel=0.065, rng=rng, chip=0.022,
    )

    # --- Organic Weathered Ruined Romanesque Upper Crown (angled chipped capstones, NO voxel stairs!) ---
    gz0, gz1 = wall_z0 + 0.08, wall_z1 - 0.08
    g_spring = 6.08
    g_rin, g_rout = 0.42, 0.64

    # 1. Left Romanesque gallery turret body (battered corners + upper gallery opening cx=-2.50)
    add_weathered_cap_block(
        mb, -4.08, -2.92, 4.94, 7.22, gz0 - 0.05, gz1 + 0.05,
        slope_x=0.04, top_inset_x0=0.08, top_inset_x1=0.02, top_inset_z0=0.06, top_inset_z1=0.06,
        bevel=0.07, top_bevel=0.08, rng=rng, chip=0.018,
    )
    # Tapered engaged turret pilasters / battered corner buttresses
    add_weathered_cap_block(
        mb, -4.18, -3.50, 4.94, 7.36, wall_z1 - 0.12, wall_z1 + 0.20,
        slope_x=0.14, top_inset_x0=0.12, top_inset_x1=0.04, top_inset_z1=0.12,
        bevel=0.065, top_bevel=0.10, rng=rng, chip=0.022,
    )
    add_weathered_cap_block(
        mb, -4.18, -3.50, 4.94, 7.56, wall_z0 - 0.20, wall_z0 + 0.12,
        slope_x=0.16, top_inset_x0=0.12, top_inset_x1=0.04, top_inset_z0=0.12,
        bevel=0.065, top_bevel=0.11, rng=rng, chip=0.022,
    )
    # Weathered projecting turret cornice fragments flanking the upper gallery level
    add_weathered_cap_block(
        mb, -4.16, -2.92, 7.12, 7.36, gz0 - 0.16, gz1 + 0.16,
        slope_x=0.08, top_inset_x0=0.10, top_inset_x1=0.06, top_inset_z0=0.08, top_inset_z1=0.08,
        bevel=0.055, top_bevel=0.075, rng=rng, chip=0.022,
    )

    # Inner gallery pier & deep recessed upper arched window (cx=-2.50, span -2.92..-2.08)
    add_weathered_cap_block(
        mb, -2.08, -1.32, 4.94, 6.66, gz0 + 0.04, gz1 - 0.04,
        slope_x=-0.12, top_inset_x1=0.14, top_inset_z0=0.06, top_inset_z1=0.06,
        bevel=0.06, top_bevel=0.08, rng=rng, chip=0.018,
    )
    mb.add_box_bounds(-2.96, -2.88, 5.96, g_spring, gz0 - 0.04, gz1 + 0.04)
    mb.add_box_bounds(-2.12, -1.38, 5.96, g_spring, gz0 + 0.02, gz1 - 0.02)
    # Projecting upper arch voussoirs (front & back) + recessed vault
    add_arch_voussoirs(mb, -2.50, g_spring, gz1 - 0.22, gz1 + 0.08, r_in=g_rin, r_out=g_rout, n_blocks=9, rng=rng, keystone_extra=0.055)
    add_arch_voussoirs(mb, -2.50, g_spring, gz0 - 0.08, gz0 + 0.22, r_in=g_rin, r_out=g_rout, n_blocks=9, rng=rng, keystone_extra=0.055)
    add_arch_voussoirs(mb, -2.50, g_spring, gz0 + 0.20, gz1 - 0.20, r_in=g_rin + 0.03, r_out=g_rout - 0.02, n_blocks=9, keystone_extra=0.0)
    add_spandrel_over_arch(mb, -2.92, -2.08, -2.50, g_spring, g_rout - 0.05, 6.98, gz0 + 0.02, gz1 - 0.02, segments=8)

    # Sculpted weathered Romanesque gable crest + fractured vertical pier stubs (replaces blocky stairs!)
    # Far-left battered shoulder rising smoothly toward crest apex
    add_weathered_cap_block(
        mb, -4.08, -3.44, 7.26, 7.98, gz0 + 0.02, gz1 - 0.04,
        slope_x=0.22, slope_z=-0.04, top_inset_x0=0.16, top_inset_x1=0.03,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.065, top_bevel=0.09, rng=rng, chip=0.022,
    )
    # Central-left apex pier stub (tall weathered broken Romanesque peak ~8.50 m!)
    add_weathered_cap_block(
        mb, -3.68, -2.96, 7.26, 8.32, gz0 + 0.06, gz1 - 0.14,
        slope_x=-0.10, slope_z=-0.05, top_inset_x0=0.08, top_inset_x1=0.10,
        top_inset_z0=0.12, top_inset_z1=0.14, bevel=0.065, top_bevel=0.10, rng=rng, chip=0.024,
    )
    # Tallest chipped capstone crowning the left gable crest (angled beveled ridge slab)
    add_beveled_stone_block(
        mb, -3.38, 8.30, -0.06, 0.56, 0.30, 0.86, bevel=0.055, rot=(0.04, 0.06, -0.16), jitter=0.016, rng=rng,
    )
    # Secondary small broken vertical pier stub immediately right of apex
    add_weathered_cap_block(
        mb, -3.06, -2.62, 6.94, 7.78, gz0 + 0.10, gz1 - 0.18,
        slope_x=-0.18, slope_z=0.04, top_inset_x0=0.06, top_inset_x1=0.08,
        top_inset_z0=0.12, top_inset_z1=0.12, bevel=0.06, top_bevel=0.085, rng=rng, chip=0.020,
    )
    # Angled weathered gable coping slabs sweeping smoothly down over the upper gallery arch!
    add_beveled_stone_block(
        mb, -2.84, 7.60, -0.04, 0.64, 0.24, 0.96, bevel=0.05, rot=(0.03, -0.04, -0.38), jitter=0.015, rng=rng,
    )
    add_weathered_cap_block(
        mb, -2.86, -2.14, 6.94, 7.46, gz0 + 0.08, gz1 - 0.16,
        slope_x=-0.24, top_inset_x0=0.04, top_inset_x1=0.09,
        top_inset_z0=0.10, top_inset_z1=0.12, bevel=0.06, top_bevel=0.085, rng=rng, chip=0.020,
    )
    add_beveled_stone_block(
        mb, -2.30, 7.18, -0.08, 0.62, 0.22, 0.88, bevel=0.05, rot=(-0.03, 0.05, -0.42), jitter=0.015, rng=rng,
    )
    # Eroded sloped shoulder descending right of gallery arch toward central breach
    add_weathered_cap_block(
        mb, -2.20, -1.54, 6.54, 7.02, gz0 + 0.16, gz1 - 0.14,
        slope_x=-0.22, top_inset_x0=0.05, top_inset_x1=0.11,
        top_inset_z0=0.10, top_inset_z1=0.12, bevel=0.06, top_bevel=0.085, rng=rng, chip=0.020,
    )
    add_weathered_cap_block(
        mb, -1.78, -1.16, 5.70, 6.38, gz0 + 0.20, gz1 - 0.22,
        slope_x=-0.24, slope_z=0.04, top_inset_x0=0.06, top_inset_x1=0.12,
        top_inset_z0=0.12, top_inset_z1=0.12, bevel=0.06, top_bevel=0.09, rng=rng, chip=0.022,
    )
    add_beveled_stone_block(
        mb, -1.48, 6.18, -0.06, 0.56, 0.20, 0.82, bevel=0.048, rot=(0.02, -0.05, -0.42), jitter=0.014, rng=rng,
    )

    # 2. Lower irregular broken GAP over middle pier (x=-1.18..+1.28 dips organically to y~4.54..5.28!)
    add_weathered_cap_block(
        mb, -1.24, -0.50, 4.76, 5.34, wall_z0 + 0.16, wall_z1 - 0.30,
        slope_x=-0.16, top_inset_x0=0.05, top_inset_x1=0.10,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.055, top_bevel=0.07, rng=rng, chip=0.018,
    )
    add_weathered_cap_block(
        mb, -0.58, 0.20, 4.52, 4.92, wall_z0 + 0.24, wall_z1 - 0.26,
        slope_x=-0.06, top_inset_x0=0.06, top_inset_x1=0.08,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.05, top_bevel=0.065, rng=rng, chip=0.018,
    )
    add_weathered_cap_block(
        mb, 0.10, 0.74, 4.52, 5.04, wall_z0 + 0.18, wall_z1 - 0.38,
        slope_x=0.08, top_inset_x0=0.08, top_inset_x1=0.06,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.05, top_bevel=0.065, rng=rng, chip=0.018,
    )
    add_weathered_cap_block(
        mb, 0.66, 1.38, 4.56, 4.92, wall_z0 + 0.26, wall_z1 - 0.20,
        slope_x=0.12, top_inset_x0=0.08, top_inset_x1=0.05,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.05, top_bevel=0.065, rng=rng, chip=0.016,
    )
    add_beveled_stone_block(
        mb, -0.22, 4.86, -0.10, 0.48, 0.20, 0.56, bevel=0.045, rot=(0.04, 0.18, -0.09), jitter=0.012, rng=rng,
    )

    # 3. Organic crumbled Romanesque masonry crown rising back up over right arch/pier!
    add_weathered_cap_block(
        mb, 1.32, 2.02, 4.74, 5.40, wall_z0 + 0.14, wall_z1 - 0.18,
        slope_x=0.18, top_inset_x0=0.10, top_inset_x1=0.04,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.06, top_bevel=0.08, rng=rng, chip=0.020,
    )
    add_weathered_cap_block(
        mb, 1.92, 2.58, 4.92, 5.74, wall_z0 + 0.10, wall_z1 - 0.12,
        slope_x=0.14, top_inset_x0=0.05, top_inset_x1=0.05,
        top_inset_z0=0.10, top_inset_z1=0.10, bevel=0.06, top_bevel=0.08, rng=rng, chip=0.020,
    )
    # Right broken pier stub crown (battered fractured tooth reaching ~6.22 m!)
    add_weathered_cap_block(
        mb, 2.40, 3.16, 4.92, 6.18, wall_z0 + 0.12, wall_z1 - 0.14,
        slope_x=-0.12, slope_z=0.04, top_inset_x0=0.08, top_inset_x1=0.10,
        top_inset_z0=0.12, top_inset_z1=0.12, bevel=0.065, top_bevel=0.095, rng=rng, chip=0.022,
    )
    add_beveled_stone_block(
        mb, 2.74, 6.08, -0.04, 0.58, 0.24, 0.80, bevel=0.052, rot=(-0.03, -0.08, 0.16), jitter=0.015, rng=rng,
    )
    # Sloped weathered outer-right shoulder descending cleanly toward corner buttress
    add_weathered_cap_block(
        mb, 3.00, 3.58, 4.58, 5.42, wall_z0 + 0.20, wall_z1 - 0.24,
        slope_x=-0.22, top_inset_x0=0.05, top_inset_x1=0.12,
        top_inset_z0=0.12, top_inset_z1=0.12, bevel=0.06, top_bevel=0.085, rng=rng, chip=0.020,
    )
    add_weathered_cap_block(
        mb, 3.46, 3.94, 4.02, 4.56, wall_z0 + 0.26, wall_z1 - 0.30,
        slope_x=-0.18, top_inset_x0=0.04, top_inset_x1=0.12,
        top_inset_z0=0.12, top_inset_z1=0.12, bevel=0.055, top_bevel=0.08, rng=rng, chip=0.018,
    )
    # Slightly tilted beveled capstone seated firmly onto right masonry slope
    add_beveled_stone_block(mb, 2.18, 5.62, -0.14, 0.56, 0.26, 0.68, bevel=0.048, rot=(0.03, 0.12, -0.10), jitter=0.012, rng=rng)

    # --- Perpendicular Flanking Return Walls (-Z, ~3.8 m deep!) ---
    ret_z0 = wall_z0 - 3.80  # -5.00 m (exact 3.80 m deep behind main wall!)

    # A. LEFT RETURN WALL (x=-4.06..-2.96, z=-5.00..-1.20) WITH ARCHED SIDE WINDOW!
    rx0, rx1 = -4.06, -2.96
    # Stepped plinth base along left return wall
    mb.add_box_bounds(rx0 - 0.18, rx1 + 0.16, 0.0, 0.36, ret_z0 - 0.20, wall_z0)
    mb.add_box_bounds(rx0 - 0.10, rx1 + 0.08, 0.36, 0.64, ret_z0 - 0.12, wall_z0)
    # Solid lower wall below window sill (y=0.64..1.72) + molded window sill ledge
    mb.add_box_bounds(rx0, rx1, 0.64, 1.72, ret_z0, wall_z0)
    mb.add_box_bounds(rx0 - 0.12, rx1 + 0.12, 1.68, 1.84, -3.96, -2.24)
    # Window opening centered at z=-3.10, r_in=0.62 (z=-3.72..-2.48), spring y=3.20 (crown y=3.82)
    win_cz, win_cy, win_rin, win_rout = -3.10, 3.20, 0.62, 0.94
    # Flanking side piers of return wall
    mb.add_box_bounds(rx0, rx1, 1.72, 3.20, -2.48, wall_z0)       # front side pier (joins main wall)
    mb.add_box_bounds(rx0, rx1, 1.72, 3.20, ret_z0, -3.72)        # rear corner pier
    # Outer buttress at rear-left corner of sanctuary wing
    mb.add_box_bounds(rx0 - 0.20, rx1 + 0.08, 0.36, 4.10, ret_z0 - 0.22, ret_z0 + 0.42)
    # Window pier impost ledges
    mb.add_box_bounds(rx0 - 0.09, rx1 + 0.09, 3.04, win_cy, -2.54, -2.42)
    mb.add_box_bounds(rx0 - 0.09, rx1 + 0.09, 3.04, win_cy, -3.78, -3.66)
    # Deeply recessed arched side window voussoirs (outer -X, inner +X, recessed barrel core)
    add_arch_voussoirs_x(mb, win_cz, win_cy, rx0 - 0.10, rx0 + 0.24, win_rin, win_rout, n_blocks=9, rng=rng, keystone_extra=0.05)
    add_arch_voussoirs_x(mb, win_cz, win_cy, rx1 - 0.24, rx1 + 0.10, win_rin, win_rout, n_blocks=9, rng=rng, keystone_extra=0.05)
    add_arch_voussoirs_x(mb, win_cz, win_cy, rx0 + 0.22, rx1 - 0.22, win_rin + 0.03, win_rout - 0.02, n_blocks=9, keystone_extra=0.0)
    # Solid upper masonry flanking & above window arch
    mb.add_box_bounds(rx0, rx1, win_cy, 4.92, -2.48, wall_z0)
    mb.add_box_bounds(rx0, rx1, win_cy, 4.62, ret_z0, -3.72)
    add_spandrel_over_arch_x(mb, -3.72, -2.48, win_cz, win_cy, win_rout - 0.04, 4.76, rx0, rx1, segments=10)
    # Return wall eroded cornice + weathered organic ruined skyline
    add_weathered_cap_block(
        mb, rx0 - 0.14, rx1 + 0.12, 4.72, 4.93, -3.88, wall_z0,
        slope_z=0.06, top_inset_z0=0.22, top_inset_x0=0.05, top_inset_x1=0.05,
        bevel=0.05, top_bevel=0.065, rng=rng, chip=0.018,
    )
    add_weathered_cap_block(
        mb, rx0, rx1, 4.90, 6.66, -2.30, wall_z0,
        slope_z=0.22, top_inset_z0=0.14, top_inset_x0=0.08, top_inset_x1=0.08,
        bevel=0.065, top_bevel=0.10, rng=rng, chip=0.024,
    )
    add_weathered_cap_block(
        mb, rx0 + 0.06, rx1 - 0.10, 6.64, 7.30, -1.96, wall_z0,
        slope_z=0.28, top_inset_z0=0.24, top_inset_x0=0.12, top_inset_x1=0.12,
        bevel=0.065, top_bevel=0.11, rng=rng, chip=0.026,
    )
    add_weathered_cap_block(
        mb, rx0 + 0.04, rx1 - 0.08, 4.90, 5.76, -3.14, -2.26,
        slope_z=0.24, top_inset_z0=0.16, top_inset_x0=0.10, top_inset_x1=0.10,
        bevel=0.06, top_bevel=0.10, rng=rng, chip=0.024,
    )
    add_weathered_cap_block(
        mb, rx0 + 0.10, rx1 - 0.18, 4.74, 5.20, -3.84, -3.08,
        slope_z=-0.08, top_inset_z0=0.12, top_inset_z1=0.12, top_inset_x0=0.10, top_inset_x1=0.10,
        bevel=0.055, top_bevel=0.085, rng=rng, chip=0.022,
    )
    add_weathered_cap_block(
        mb, rx0 - 0.02, rx1 - 0.04, 4.60, 5.56, ret_z0 + 0.06, -3.80,
        slope_z=-0.18, top_inset_z0=0.18, top_inset_x0=0.10, top_inset_x1=0.10,
        bevel=0.065, top_bevel=0.11, rng=rng, chip=0.024,
    )

    # B. CENTER PIER RETURN WALL (x=-0.58..+0.58, z=-4.92..-1.20) WITH SIDE ARCHED PASSAGE!
    cx0, cx1 = -0.58, 0.58
    c_ret_z0 = wall_z0 - 3.72  # -4.92 m (~3.72 m deep behind center pier)
    mb.add_box_bounds(cx0 - 0.14, cx1 + 0.14, 0.0, 0.36, c_ret_z0 - 0.14, wall_z0)
    mb.add_box_bounds(cx0 - 0.08, cx1 + 0.08, 0.36, 0.64, c_ret_z0 - 0.08, wall_z0)
    # Open lower arched passage through center return wall (z=-2.80, r_in=0.58, spring y=2.06)
    p_cz, p_cy, p_rin, p_rout = -2.80, 2.06, 0.58, 0.88
    mb.add_box_bounds(cx0, cx1, 0.64, 2.06, -2.22, wall_z0)       # pier joining main center pier
    mb.add_box_bounds(cx0, cx1, 0.64, 2.06, -3.96, -3.38)         # rear passage pier
    mb.add_box_bounds(cx0 - 0.08, cx1 + 0.08, 1.92, p_cy, -2.28, -2.16)
    mb.add_box_bounds(cx0 - 0.08, cx1 + 0.08, 1.92, p_cy, -3.44, -3.32)
    add_arch_voussoirs_x(mb, p_cz, p_cy, cx0 - 0.08, cx0 + 0.22, p_rin, p_rout, n_blocks=9, rng=rng, keystone_extra=0.04)
    add_arch_voussoirs_x(mb, p_cz, p_cy, cx1 - 0.22, cx1 + 0.08, p_rin, p_rout, n_blocks=9, rng=rng, keystone_extra=0.04)
    add_arch_voussoirs_x(mb, p_cz, p_cy, cx0 + 0.20, cx1 - 0.20, p_rin + 0.03, p_rout - 0.02, n_blocks=9, keystone_extra=0.0)
    mb.add_box_bounds(cx0, cx1, p_cy, 4.38, -2.22, wall_z0)
    mb.add_box_bounds(cx0, cx1, p_cy, 3.32, -3.96, -3.38)
    add_spandrel_over_arch_x(mb, -3.38, -2.22, p_cz, p_cy, p_rout - 0.04, 3.92, cx0, cx1, segments=10)
    # Crumbled weathered buttress tail extending back to c_ret_z0
    add_weathered_cap_block(
        mb, cx0 + 0.04, cx1 - 0.04, 0.64, 2.40, -4.48, -3.94,
        slope_z=0.22, top_inset_z0=0.14, top_inset_x0=0.06, top_inset_x1=0.06,
        bevel=0.06, top_bevel=0.10, rng=rng, chip=0.022,
    )
    add_weathered_cap_block(
        mb, cx0 + 0.08, cx1 - 0.08, 0.64, 1.50, c_ret_z0, -4.44,
        slope_z=0.24, top_inset_z0=0.18, top_inset_x0=0.08, top_inset_x1=0.08,
        bevel=0.055, top_bevel=0.10, rng=rng, chip=0.020,
    )
    add_weathered_cap_block(
        mb, cx0 - 0.06, cx1 + 0.06, 4.36, 4.88, -1.98, wall_z0,
        slope_z=0.18, top_inset_z0=0.14, top_inset_x0=0.08, top_inset_x1=0.08,
        bevel=0.06, top_bevel=0.10, rng=rng, chip=0.022,
    )
    add_weathered_cap_block(
        mb, cx0 + 0.06, cx1 - 0.06, 3.90, 4.28, -2.96, -2.26,
        slope_z=0.14, top_inset_z0=0.14, top_inset_x0=0.08, top_inset_x1=0.08,
        bevel=0.055, top_bevel=0.09, rng=rng, chip=0.022,
    )

    # Grounded small protruding rubble accents at pier corners
    add_beveled_stone_block(mb, -4.24, 0.16, 1.04, 0.48, 0.34, 0.44, bevel=0.045, rot=(0.04, 0.25, -0.05))
    add_beveled_stone_block(mb, 4.08, 0.14, 0.62, 0.50, 0.30, 0.38, bevel=0.045, rot=(-0.05, -0.3, 0.04))
    add_beveled_stone_block(mb, -3.72, 0.18, -5.22, 0.54, 0.36, 0.44, bevel=0.045, rot=(0.02, -0.22, 0.03))

    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Deep 3D ruined Romanesque sanctuary arcade (~8.5 x 8.5 x 6.9 m, weathered crown)")


def _build_column_base(mb: MeshBuilder, mat: str = "stone") -> None:
    """Shared square plinth + round torus collar for temple columns."""
    mb.add_box_bounds(-0.48, 0.48, 0.0, 0.28, -0.48, 0.48, mat=mat)
    mb.add_box_bounds(-0.42, 0.42, 0.28, 0.46, -0.42, 0.42, mat=mat)
    # Molded torus & fillet collar
    collar_rings = []
    for y, r in ((0.46, 0.41), (0.52, 0.44), (0.58, 0.41), (0.64, 0.38)):
        collar_rings.append([(math.cos(2.0 * math.pi * i / 18) * r, y, math.sin(2.0 * math.pi * i / 18) * r) for i in range(18)])
    mb.add_loft(collar_rings, mat=mat, cap_bottom=True, cap_top=True, cyl_uv=True)


def build_temple_column_tall(path: Path) -> None:
    """~5.0 m tall 12-flute column with plinth, collar, flaring capital & abacus."""
    mb = MeshBuilder("stone", uv_scale=0.38)
    _build_column_base(mb)

    # 12-flute shaft with subtle entasis (y=0.64..4.18)
    shaft_rings = [
        add_fluted_ring(0.0, 0.64, 0.0, 0.38, flutes=12, flute_depth=0.036),
        add_fluted_ring(0.0, 2.00, 0.0, 0.368, flutes=12, flute_depth=0.035),
        add_fluted_ring(0.0, 3.20, 0.0, 0.350, flutes=12, flute_depth=0.033),
        add_fluted_ring(0.0, 4.18, 0.0, 0.332, flutes=12, flute_depth=0.030),
    ]
    mb.add_loft(shaft_rings, cap_bottom=False, cap_top=True, cyl_uv=True)

    # Astragal necking torus
    neck = [
        [(math.cos(2.0 * math.pi * i / 18) * r, y, math.sin(2.0 * math.pi * i / 18) * r) for i in range(18)]
        for y, r in ((4.18, 0.33), (4.24, 0.375), (4.30, 0.34))
    ]
    mb.add_loft(neck, cap_bottom=True, cap_top=True, cyl_uv=True)

    # Carved flaring bell capital (12 fluted leaf ribs)
    cap_rings = [
        add_fluted_ring(0.0, 4.30, 0.0, 0.34, flutes=12, flute_depth=0.024),
        add_fluted_ring(0.0, 4.54, 0.0, 0.42, flutes=12, flute_depth=0.034),
        add_fluted_ring(0.0, 4.76, 0.0, 0.47, flutes=12, flute_depth=0.038),
    ]
    mb.add_loft(cap_rings, cap_bottom=False, cap_top=True, cyl_uv=True)

    # Square abacus cap
    mb.add_box_bounds(-0.46, 0.46, 4.76, 5.00, -0.46, 0.46)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Tall 12-flute temple column (~5.0 m tall)")


def build_temple_column_med(path: Path) -> None:
    """~3.4 m tall broken 12-flute column with jagged angled fracture top."""
    mb = MeshBuilder("stone", uv_scale=0.38)
    _build_column_base(mb)

    def broken_top(x: float, z: float) -> float:
        slope = 3.16 + 0.42 * x + 0.14 * z
        chip = 0.08 * math.sin(x * 7.5 + z * 5.0)
        return min(3.40, max(2.88, slope + chip))

    shaft_rings = [
        add_fluted_ring(0.0, 0.64, 0.0, 0.38, flutes=12, flute_depth=0.036),
        add_fluted_ring(0.0, 1.95, 0.0, 0.365, flutes=12, flute_depth=0.034),
        add_fluted_ring(0.0, 0.0, 0.0, 0.348, flutes=12, flute_depth=0.032, top_y_fn=broken_top),
    ]
    mb.add_loft(shaft_rings, cap_bottom=False, cap_top=True, cyl_uv=True)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Medium broken 12-flute column (~3.4 m tall)")


def build_temple_column_short(path: Path) -> None:
    """~2.0 m tall broken 12-flute column stub with uneven chipped top."""
    mb = MeshBuilder("stone", uv_scale=0.38)
    _build_column_base(mb)

    def broken_top(x: float, z: float) -> float:
        slope = 1.80 - 0.36 * x + 0.22 * z
        chip = 0.07 * math.cos(x * 9.0 - z * 6.0)
        return min(2.00, max(1.56, slope + chip))

    shaft_rings = [
        add_fluted_ring(0.0, 0.64, 0.0, 0.38, flutes=12, flute_depth=0.036),
        add_fluted_ring(0.0, 1.25, 0.0, 0.372, flutes=12, flute_depth=0.035),
        add_fluted_ring(0.0, 0.0, 0.0, 0.364, flutes=12, flute_depth=0.034, top_y_fn=broken_top),
    ]
    mb.add_loft(shaft_rings, cap_bottom=False, cap_top=True, cyl_uv=True)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Short broken 12-flute column stub (~2.0 m tall)")


def build_temple_column_drum(path: Path) -> None:
    """~0.95 m long, r~0.36 m fallen fluted stone drum lying horizontally (y >= 0)."""
    mb = MeshBuilder("stone", uv_scale=0.40)

    def make_end_ring(x_base: float, rough_sign: float) -> list[Vec3]:
        ring_y = add_fluted_ring(0.0, 0.0, 0.0, 0.36, flutes=12, flute_depth=0.034)
        out = []
        for vx, _, vz in ring_y:
            # Rotate vertical column ring onto X axis (horizontal drum)
            chip = rough_sign * 0.032 * math.sin(vx * 8.0 + vz * 6.0)
            p = (x_base + chip, vz + 0.36, vx)
            out.append(p)
        return out

    rings = [
        make_end_ring(-0.475, -1.0),
        make_end_ring(0.0, 0.0),
        make_end_ring(0.475, 1.0),
    ]
    mb.add_loft(rings, cap_bottom=True, cap_top=True, cyl_uv=True)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Fallen fluted stone column drum (~0.95 m long, r~0.36 m)")


def build_temple_wall_stub(path: Path) -> None:
    """~2.6 m W x 2.1 m H x 0.85 m D ruined broken ashlar wall fragment."""
    mb = MeshBuilder("stone", uv_scale=0.36)
    rng = random.Random(202)

    # Low stepped plinth base
    add_beveled_stone_block(mb, -0.10, 0.16, 0.0, 2.52, 0.32, 0.85, bevel=0.04)

    # Staggered ashlar courses stepping down jaggedly from left (+2.1 m) to right (+0.78 m)
    courses = [
        # (x0, x1, y0, y1, z_off, sz)
        (-1.28, -0.44, 0.32, 0.80, 0.0, 0.72),
        (-0.44, 0.38, 0.32, 0.80, 0.02, 0.70),
        (0.38, 1.18, 0.32, 0.78, -0.02, 0.68),
        (-1.24, -0.68, 0.80, 1.28, -0.01, 0.70),
        (-0.68, 0.16, 0.80, 1.28, 0.02, 0.68),
        (0.16, 0.86, 0.80, 1.22, -0.01, 0.62),
        (-1.20, -0.42, 1.28, 1.72, 0.01, 0.66),
        (-0.42, 0.28, 1.28, 1.66, -0.02, 0.60),
        (-1.14, -0.58, 1.72, 2.10, 0.0, 0.60),  # highest jagged corner
        (-0.58, -0.12, 1.72, 1.94, 0.03, 0.52),
    ]
    for x0, x1, y0, y1, z_off, sz in courses:
        cx = (x0 + x1) * 0.5
        cy = (y0 + y1) * 0.5
        sx = (x1 - x0) - 0.015
        sy = (y1 - y0)
        add_beveled_stone_block(
            mb, cx, cy, z_off, sx, sy, sz, bevel=0.042, jitter=0.014, rng=rng,
        )

    # Small fallen stone chips resting on ground beside right edge
    add_beveled_stone_block(mb, 1.12, 0.14, 0.22, 0.34, 0.28, 0.28, bevel=0.04, rot=(0.05, 0.4, -0.08))
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Ruined low ashlar wall stub (~2.6 x 2.1 x 0.85 m)")


# ---------------------------------------------------------------------------
# 2. Standing Stone Monoliths & Angular Rubble (matching B2, C2, D2, D3)
# ---------------------------------------------------------------------------

def _build_monolith(
    path: Path,
    base_y: float,
    height: float,
    base_w: float,
    base_d: float,
    top_w: float,
    top_d: float,
    seed: int,
    tilt_top_x: float,
    tilt_top_z: float,
) -> None:
    """Thick chamfered standing stone obelisk with carved groove & chipped top facets."""
    mb = MeshBuilder("stone", uv_scale=0.35)
    rng = random.Random(seed)
    n_levels = 8
    rings: list[list[Vec3]] = []
    max_y = base_y + height

    for lvl in range(n_levels):
        t = lvl / (n_levels - 1)
        # Keep a slightly proud lower plinth band, then taper cleanly into a weathered chipped top cap
        if lvl == n_levels - 1:
            y_base = max_y - 0.18
            scale_cap = 0.84
        elif lvl == n_levels - 2:
            y_base = max_y - 0.42
            scale_cap = 0.96
        else:
            y_base = base_y + (t / (5.0 / 7.0)) * (height - 0.42)
            scale_cap = 1.0
        w = (base_w + (top_w - base_w) * min(1.0, t)) * scale_cap
        d = (base_d + (top_d - base_d) * min(1.0, t)) * scale_cap
        hw, hd = w * 0.5, d * 0.5
        # Bolder chamfered obelisk bevel corners (~0.17-0.22 m!)
        bx, bz = min(0.20, hw * 0.28), min(0.18, hd * 0.30)
        gw = w * 0.11
        gd = 0.055 if (0.12 < t < 0.86) else 0.0

        # Weathered quarry chip notches along vertical edges
        notch_r = 0.095 if (lvl == 3 and seed % 2 == 0) else (0.075 if lvl == 5 else 0.0)
        notch_l = 0.085 if (lvl == 2 and seed % 2 == 1) else (0.070 if lvl == 4 else 0.0)

        # 14-point chamfered obelisk cross-section with front & back carved grooves
        pts_2d = [
            (-hw + bx + notch_l, hd),
            (-gw, hd),
            (0.0, hd - gd),
            (gw, hd),
            (hw - bx - notch_r, hd),
            (hw - notch_r, hd - bz),
            (hw, -hd + bz),
            (hw - bx, -hd),
            (gw, -hd),
            (0.0, -hd + gd),
            (-gw, -hd),
            (-hw + bx, -hd),
            (-hw, -hd + bz),
            (-hw + notch_l, hd - bz),
        ]
        ring: list[Vec3] = []
        for px, pz in pts_2d:
            dy = 0.0
            if lvl == n_levels - 1:
                chip = rng.uniform(-0.11, 0.09)
                dy = tilt_top_x * (px / max(0.01, hw)) + tilt_top_z * (pz / max(0.01, hd)) + chip
            elif lvl == n_levels - 2:
                dy = tilt_top_x * 0.35 * (px / max(0.01, hw)) + rng.uniform(-0.04, 0.04)
            elif lvl > 0:
                dy = rng.uniform(-0.035, 0.035)
            jx = rng.uniform(-0.028, 0.028) if lvl > 0 else 0.0
            jz = rng.uniform(-0.024, 0.024) if lvl > 0 else 0.0
            yv = max(base_y, min(max_y, y_base + dy)) if lvl > 0 else base_y
            ring.append((px + jx, yv, pz + jz))
        rings.append(ring)

    # Pin highest top ring vertex precisely to max_y and bottom cleanly at base_y
    top_max = max(p[1] for p in rings[-1])
    if top_max < max_y - 1e-4:
        hi = max(range(len(rings[-1])), key=lambda i: rings[-1][i][1])
        p = rings[-1][hi]
        rings[-1][hi] = (p[0], max_y, p[2])

    mb.add_loft(rings, cap_bottom=True, cap_top=True, cyl_uv=False)
    mb.write_obj(path, f"Thick standing stone obelisk ({base_w:.2f}x{height:.2f}x{base_d:.2f} m, y={base_y:.1f}..{max_y:.1f})")


def build_monolith_tall(path: Path) -> None:
    _build_monolith(
        path, base_y=-0.4, height=5.10, base_w=1.48, base_d=1.15,
        top_w=1.28, top_d=1.00, seed=301, tilt_top_x=0.22, tilt_top_z=-0.10,
    )


def build_monolith_med(path: Path) -> None:
    _build_monolith(
        path, base_y=-0.4, height=4.10, base_w=1.30, base_d=1.08,
        top_w=1.12, top_d=0.92, seed=302, tilt_top_x=-0.18, tilt_top_z=0.12,
    )


def build_rubble_block_a(path: Path) -> None:
    """~1.45 x 0.88 x 1.05 m chunky beveled carved block with sharp diagonal fracture."""
    mb = MeshBuilder("stone", uv_scale=0.38)
    rng = random.Random(401)
    hw, hd = 0.725, 0.525
    h = 0.88
    b = 0.105
    rings = [
        [(-hw + b, 0.0, hd), (hw - b, 0.0, hd), (hw, 0.0, hd - b), (hw, 0.0, -hd + b),
         (hw - b, 0.0, -hd), (-hw + b, 0.0, -hd), (-hw, 0.0, -hd + b), (-hw, 0.0, hd - b)],
        [(-hw + 0.02, 0.44, hd), (hw - 0.04, 0.46, hd), (hw, 0.43, hd - 0.10), (hw, 0.46, -hd + 0.10),
         (hw - 0.06, 0.44, -hd), (-hw + 0.06, 0.46, -hd), (-hw, 0.43, -hd + 0.10), (-hw, 0.46, hd - 0.10)],
        # Bold sharpened diagonal fracture on (+X, +Z) side for dramatic sunlit/shadow plane contrast
        [(-hw + 0.11, h, hd - 0.09), (hw - 0.46, h - 0.28, hd - 0.13), (hw - 0.18, h - 0.40, hd - 0.30), (hw - 0.09, h - 0.10, -hd + 0.11),
         (hw - 0.12, h - 0.02, -hd + 0.09), (-hw + 0.11, h, -hd + 0.09), (-hw + 0.07, h - 0.02, -hd + 0.11), (-hw + 0.07, h - 0.02, hd - 0.11)],
    ]
    j_rings = []
    for li, r in enumerate(rings):
        j_rings.append([
            (p[0] + (rng.uniform(-0.018, 0.018) if li > 0 else 0.0), p[1], p[2] + (rng.uniform(-0.018, 0.018) if li > 0 else 0.0))
            for p in r
        ])
    mb.add_loft(j_rings, cap_bottom=True, cap_top=True)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Angular chipped rubble stone block A (~1.45 x 0.88 x 1.05 m)")


def build_rubble_block_b(path: Path) -> None:
    """~1.12 x 0.66 x 0.84 m chunky fractured carved stone slab."""
    mb = MeshBuilder("stone", uv_scale=0.40)
    add_beveled_stone_block(mb, -0.05, 0.33, 0.0, 1.02, 0.66, 0.84, bevel=0.085, jitter=0.020, rng=random.Random(402))
    # Crisp angular stepped broken ledge projecting on +X side
    add_beveled_stone_block(mb, 0.36, 0.21, -0.10, 0.40, 0.42, 0.56, bevel=0.068, rot=(0.04, 0.14, -0.09))
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Fractured stone slab chunk B (~1.12 x 0.66 x 0.84 m)")


def build_rubble_milestone(path: Path) -> None:
    """~0.62 x 0.52 x 0.52 m weathered faceted roadside stone block."""
    mb = MeshBuilder("stone", uv_scale=0.48)
    rings = [
        [(-0.31, 0.0, 0.20), (-0.18, 0.0, 0.26), (0.18, 0.0, 0.26), (0.31, 0.0, 0.20),
         (0.31, 0.0, -0.20), (0.18, 0.0, -0.26), (-0.18, 0.0, -0.26), (-0.31, 0.0, -0.20)],
        [(-0.29, 0.32, 0.18), (-0.16, 0.34, 0.24), (0.16, 0.33, 0.24), (0.28, 0.31, 0.17),
         (0.28, 0.32, -0.18), (0.16, 0.33, -0.23), (-0.16, 0.34, -0.23), (-0.29, 0.32, -0.17)],
        [(-0.20, 0.50, 0.12), (-0.11, 0.52, 0.17), (0.11, 0.51, 0.16), (0.20, 0.47, 0.11),
         (0.20, 0.48, -0.12), (0.11, 0.52, -0.16), (-0.11, 0.52, -0.16), (-0.20, 0.49, -0.11)],
    ]
    mb.add_loft(rings, cap_bottom=True, cap_top=True)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Weathered faceted roadside milestone (~0.62 x 0.52 x 0.52 m)")


# ---------------------------------------------------------------------------
# 3. Colossal Giant Sword (giant_sword_v2.obj, matching C1-C2)
# ---------------------------------------------------------------------------

def build_giant_sword_v2(path: Path) -> None:
    """~9.2 m slender colossal iron greatsword (y=-1.6 buried blade to y=7.6 pommel)."""
    mb = MeshBuilder("sword", uv_scale=0.35)

    # Blade cross-section (16-vert faceted double-fuller profile):
    # sharp outer edges -> steep bevel shoulders -> crisp fuller lip crests ->
    # deep recessed twin fuller grooves -> raised gleaming central spine ridge!
    # ~30% slenderer than v1: ~0.76 m wide at guard tapering to ~0.44 m near ground.
    blade_stations = [
        # (y, half_width, half_thick, shoulder_frac, fuller_lip_frac, fuller_trough_frac, fuller_depth, ridge_proud, notch_l, notch_r)
        (-1.60, 0.140, 0.065, 0.48, 0.34, 0.14, 0.012, 0.006, 0.0, 0.0),
        (-0.80, 0.190, 0.082, 0.50, 0.36, 0.15, 0.036, 0.022, 0.0, 0.0),
        (0.00, 0.220, 0.095, 0.51, 0.37, 0.15, 0.048, 0.030, 0.0, 0.0),      # 0.44 m wide near ground
        (0.84, 0.248, 0.103, 0.51, 0.37, 0.15, 0.054, 0.034, 0.0, 0.0),
        (0.95, 0.251, 0.104, 0.51, 0.37, 0.15, 0.055, 0.034, 0.052, 0.0),    # crisp left chipped notch
        (1.07, 0.255, 0.105, 0.51, 0.37, 0.15, 0.056, 0.035, 0.0, 0.0),
        (1.98, 0.283, 0.112, 0.52, 0.37, 0.15, 0.062, 0.038, 0.0, 0.0),
        (2.08, 0.286, 0.113, 0.52, 0.37, 0.15, 0.062, 0.038, 0.0, 0.042),    # subtle right edge nick
        (2.19, 0.289, 0.114, 0.52, 0.37, 0.15, 0.063, 0.039, 0.0, 0.0),
        (2.80, 0.307, 0.119, 0.52, 0.37, 0.15, 0.066, 0.041, 0.0, 0.0),
        (2.92, 0.310, 0.120, 0.52, 0.37, 0.15, 0.067, 0.042, 0.0, 0.066),    # deeper right battle notch
        (3.05, 0.314, 0.121, 0.52, 0.37, 0.15, 0.067, 0.042, 0.0, 0.0),
        (4.02, 0.342, 0.127, 0.52, 0.37, 0.15, 0.072, 0.045, 0.0, 0.0),
        (4.12, 0.345, 0.128, 0.52, 0.37, 0.15, 0.072, 0.045, 0.050, 0.0),    # crisp left upper notch
        (4.24, 0.348, 0.129, 0.52, 0.37, 0.15, 0.072, 0.045, 0.0, 0.0),
        (4.72, 0.361, 0.132, 0.52, 0.37, 0.15, 0.071, 0.044, 0.0, 0.0),
        (4.80, 0.363, 0.132, 0.52, 0.37, 0.15, 0.070, 0.043, 0.0, 0.032),    # small upper right nick
        (4.89, 0.366, 0.133, 0.52, 0.37, 0.15, 0.068, 0.042, 0.0, 0.0),
        (5.46, 0.380, 0.135, 0.52, 0.36, 0.14, 0.054, 0.032, 0.0, 0.0),      # 0.76 m wide at guard
    ]
    blade_rings: list[list[Vec3]] = []
    for y, hw, ht, shf, lipf, trf, fd, rp, nl, nr in blade_stations:
        sh = hw * shf
        lip = max(0.025, hw * lipf)
        tr = max(0.012, hw * trf)
        ft = max(0.026, ht - fd)           # deep fuller groove bottom
        cr = min(ht * 0.90, ft + rp)       # sharp raised central spine ridge!
        ring = [
            (-hw + nl, y, 0.0),            # left sharp cutting edge
            (-sh, y, ht),                  # front left bevel shoulder
            (-lip, y, ht * 0.96),          # front left crisp fuller lip
            (-tr, y, ft),                  # front left deep fuller trough
            (0.0, y, cr),                  # front raised central spine ridge
            (tr, y, ft),                   # front right deep fuller trough
            (lip, y, ht * 0.96),           # front right crisp fuller lip
            (sh, y, ht),                   # front right bevel shoulder
            (hw - nr, y, 0.0),             # right sharp cutting edge
            (sh, y, -ht),                  # back right bevel shoulder
            (lip, y, -ht * 0.96),          # back right crisp fuller lip
            (tr, y, -ft),                  # back right deep fuller trough
            (0.0, y, -cr),                 # back raised central spine ridge
            (-tr, y, -ft),                 # back left deep fuller trough
            (-lip, y, -ht * 0.96),         # back left crisp fuller lip
            (-sh, y, -ht),                 # back left bevel shoulder
        ]
        blade_rings.append(ring)
    mb.add_loft(blade_rings, cap_bottom=True, cap_top=True, cyl_uv=False, smooth_sides=False)

    # Slenderer, straighter ornate crossguard (~2.15 m total span, centered y=5.58)
    # Refined ecusson collar with pointed forged langet proud over central guard bar
    mb.add_extruded_poly_z(
        [(-0.34, 5.26), (0.0, 5.04), (0.34, 5.26), (0.42, 5.74), (-0.42, 5.74)],
        -0.215, 0.215, uv_scale=0.40,
    )
    # Stepped beveled crossguard housing (recessed cleanly behind proud langet face)
    mb.add_box(0.0, 5.56, 0.0, 0.88, 0.24, 0.34, uv_scale=0.42)
    mb.add_box(0.0, 5.56, 0.0, 0.38, 0.30, 0.46, uv_scale=0.45)

    # Left & right slender straight tapered octagonal quillon arms with beveled finials
    for side in (-1.0, 1.0):
        arm_stations = [
            (0.38 * side, 5.56, 0.125, 0.145),   # root collar seat
            (0.68 * side, 5.57, 0.095, 0.108),   # slender tapered shaft
            (0.88 * side, 5.58, 0.088, 0.100),   # narrow neck before finial
            (0.94 * side, 5.59, 0.118, 0.130),   # raised decorative ring collar
            (1.00 * side, 5.59, 0.106, 0.118),   # bevelled finial body
            (1.075 * side, 5.60, 0.052, 0.060),  # crisp tapered quillon tip (2.15 m span!)
        ]
        rings = []
        for x, y, hy, hz in arm_stations:
            ch = min(hy, hz) * 0.38
            ring = [
                (x, y - hy, hz - ch), (x, y - hy, -hz + ch),
                (x, y - hy + ch, -hz), (x, y + hy - ch, -hz),
                (x, y + hy, -hz + ch), (x, y + hy, hz - ch),
                (x, y + hy - ch, hz), (x, y - hy + ch, hz),
            ]
            rings.append(ring)
        mb.add_loft(rings, cap_bottom=True, cap_top=True)

    # Trimmer ribbed two-handed oval grip with central riser band (y=5.70..7.04)
    grip_rings = []
    grip_steps = [
        (5.70, 0.155, 0.122),
        (5.84, 0.138, 0.110),
        (5.94, 0.154, 0.124),  # lower leather rib 1
        (6.05, 0.128, 0.102),
        (6.16, 0.150, 0.120),  # rib 2
        (6.27, 0.125, 0.098),
        (6.38, 0.162, 0.128),  # subtle central hand-divider riser ring
        (6.49, 0.124, 0.097),
        (6.60, 0.146, 0.116),  # rib 3
        (6.71, 0.122, 0.095),
        (6.82, 0.144, 0.114),  # rib 4
        (6.93, 0.120, 0.094),
        (7.04, 0.134, 0.106),  # collar seat beneath pommel
    ]
    for y, rx, rz in grip_steps:
        ring = [(math.cos(2.0 * math.pi * i / 12) * rx, y, math.sin(2.0 * math.pi * i / 12) * rz) for i in range(12)]
        grip_rings.append(ring)
    mb.add_loft(grip_rings, cap_bottom=True, cap_top=True, cyl_uv=True)

    # Refined faceted wheel pommel (y=7.04..7.60)
    mb.add_box(0.0, 7.08, 0.0, 0.30, 0.09, 0.24, uv_scale=0.48)
    pom_cy = 7.34
    pom_sides = 12
    pom_stations = [
        # (z, radius) -- chamfered outer wheel rim tapering cleanly to central raised boss
        (-0.185, 0.068),
        (-0.150, 0.135),
        (-0.115, 0.195),
        (-0.068, 0.225),
        (0.068, 0.225),
        (0.115, 0.195),
        (0.150, 0.135),
        (0.185, 0.068),
    ]
    pom_rings: list[list[Vec3]] = []
    for z, r in pom_stations:
        ring = [(math.cos(2.0 * math.pi * i / pom_sides) * r, pom_cy + math.sin(2.0 * math.pi * i / pom_sides) * r, z) for i in range(pom_sides)]
        pom_rings.append(ring)
    mb.add_loft(pom_rings, cap_bottom=True, cap_top=True, cyl_uv=False, smooth_sides=False)

    # Small faceted peen block at apex reaching y=7.60
    peen_poly = [(-0.075, 7.53), (0.075, 7.53), (0.045, 7.60), (-0.045, 7.60)]
    mb.add_extruded_poly_z(peen_poly, -0.055, 0.055, uv_scale=0.55)

    mb.write_obj(path, "Slender colossal greatsword (~9.2 m tall, 0.76 m blade, 2.15 m crossguard)")


# ---------------------------------------------------------------------------
# 4. Draped Traveler's Tent with Crossed Poles (tent_v2.obj, matching B3)
# ---------------------------------------------------------------------------

def build_tent_v2(path: Path) -> None:
    """~3.10 m W x 2.90 m D x 1.88 m ridge H broad softly draped canvas ridge tent.

    Surfaces:
      0: canvas  (softly sagging A-frame panels, rear wall, broad folded front flaps)
      1: wood    (short subtle crossed peak poles, ridge pole, stakes, guy ropes)
    """
    mb = MeshBuilder("canvas", uv_scale=0.42)

    hw = 1.55        # half width (3.10 m canvas base across X)
    hl = 1.45        # half length (2.90 m canvas depth along Z, front opening at +Z)
    peak_y = 1.88    # broad, low, relaxed medieval ridge height!
    thickness = 0.032

    def canvas_pt(side: int, u: float, v: float) -> Vec3:
        """side in {-1, +1}; u in [0..1] back->front; v in [0..1] ridge->ground."""
        z = -hl + u * (2.0 * hl)
        # Pronounced gentle catenary ridge sag between front and rear crossed poles
        ridge_sag = -0.14 * math.sin(math.pi * u)
        ry = peak_y + ridge_sag
        # Pronounced catenary inward & downward drape strongest in mid-panel
        mid_env = math.sin(math.pi * u) * math.sin(math.pi * v)
        sag_in = -0.20 * mid_env
        sag_y = -0.11 * mid_env
        # Subtle longitudinal canvas pleats & stitched seam welts running ridge->hem
        pleat = 0.032 * math.sin(u * math.pi * 6.0) * (v ** 1.15)
        seam_welt = 0.015 * (abs(math.sin(u * math.pi * 4.0)) ** 6.0) * math.sin(math.pi * v)
        # Softly flared skirted ground hem
        hem_flare = 0.055 * (v ** 2.6)
        x = side * (v * hw + sag_in + pleat + seam_welt + hem_flare)
        # Gently rounded crest right along the ridge (soft drape instead of razor edge)
        ridge_round = -0.022 * ((1.0 - min(1.0, v * 5.0)) ** 2.0)
        y = max(0.0, (1.0 - v) * ry + sag_y + ridge_round + seam_welt * 0.45)
        return (x, y, z)

    nu, nv = 12, 8  # smooth relaxed catenary curvature & longitudinal seams

    for side in (-1, 1):
        outer = [[mb.add_vert(canvas_pt(side, i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
        inner = []
        for i in range(nu + 1):
            row = []
            for j in range(nv + 1):
                p = canvas_pt(side, i / nu, j / nv)
                ix = p[0] - side * thickness * 0.78
                iy = max(0.0, p[1] - thickness * 0.62)
                row.append(mb.add_vert((ix, iy, p[2])))
            inner.append(row)

        def grid_norms(grid: list[list[int]], outward_sign: float) -> list[list[Vec3]]:
            ns: list[list[Vec3]] = []
            for i in range(nu + 1):
                row = []
                for j in range(nv + 1):
                    i0, i1 = max(0, i - 1), min(nu, i + 1)
                    j0, j1 = max(0, j - 1), min(nv, j + 1)
                    pu = v_sub(mb.verts[grid[i1][j]], mb.verts[grid[i0][j]])
                    pv = v_sub(mb.verts[grid[i][j1]], mb.verts[grid[i][j0]])
                    n = v_norm(v_cross(pv, pu))
                    expect = (side * 0.76 * outward_sign, 0.65 * outward_sign, 0.0)
                    if v_dot(n, expect) < 0.0:
                        n = v_scale(n, -1.0)
                    row.append(n)
                ns.append(row)
            return ns

        on = grid_norms(outer, 1.0)
        inn = grid_norms(inner, -1.0)

        for i in range(nu):
            for j in range(nv):
                u0, u1 = i / nu, (i + 1) / nu
                v0, v1 = j / nv, (j + 1) / nv
                uvq = ((u0 * 1.45, v0 * 1.25), (u1 * 1.45, v0 * 1.25), (u1 * 1.45, v1 * 1.25), (u0 * 1.45, v1 * 1.25))
                if side == 1:
                    mb.add_quad(
                        outer[i][j], outer[i + 1][j], outer[i + 1][j + 1], outer[i][j + 1],
                        mat="canvas",
                        uvs=uvq,
                        norms=(on[i][j], on[i + 1][j], on[i + 1][j + 1], on[i][j + 1]),
                    )
                    mb.add_quad(
                        inner[i][j], inner[i][j + 1], inner[i + 1][j + 1], inner[i + 1][j],
                        mat="canvas",
                        uvs=(uvq[0], uvq[3], uvq[2], uvq[1]),
                        norms=(inn[i][j], inn[i][j + 1], inn[i + 1][j + 1], inn[i + 1][j]),
                    )
                else:
                    mb.add_quad(
                        outer[i][j], outer[i][j + 1], outer[i + 1][j + 1], outer[i + 1][j],
                        mat="canvas",
                        uvs=(uvq[0], uvq[3], uvq[2], uvq[1]),
                        norms=(on[i][j], on[i][j + 1], on[i + 1][j + 1], on[i + 1][j]),
                    )
                    mb.add_quad(
                        inner[i][j], inner[i + 1][j], inner[i + 1][j + 1], inner[i][j + 1],
                        mat="canvas",
                        uvs=uvq,
                        norms=(inn[i][j], inn[i + 1][j], inn[i + 1][j + 1], inn[i][j + 1]),
                    )

        tent_center = (0.0, 0.65, 0.0)
        for i in range(nu):
            mb.add_quad(outer[i][nv], inner[i][nv], inner[i + 1][nv], outer[i + 1][nv], mat="canvas", outward_from=(0.0, 1.0, 0.0))
        for j in range(nv):
            mb.add_quad(outer[nu][j], outer[nu][j + 1], inner[nu][j + 1], inner[nu][j], mat="canvas", outward_from=tent_center)
            mb.add_quad(outer[0][j], inner[0][j], inner[0][j + 1], outer[0][j + 1], mat="canvas", outward_from=tent_center)

    # Closed rear triangular wall (z=-hl) matching wider low ridge profile
    mb.add_extruded_poly_z(
        [(-hw * 1.00, 0.0), (hw * 1.00, 0.0), (0.0, peak_y - 0.02)],
        -hl - 0.02, -hl + 0.035, mat="canvas",
    )

    # Recessed interior floor lining (clean open sightline to closed rear wall, no awkward fin!)
    mb.add_box_bounds(-hw * 0.90, hw * 0.90, 0.0, 0.022, -hl + 0.03, hl - 0.06, mat="canvas")

    # Broad warm softly folded front entrance flaps (+Z), seated cleanly just behind the crossed poles
    # and smoothly shaded so they drape warmly around a wide welcoming entrance!
    fn_u, fn_v = 5, 6  # u: outer A-frame hinge -> curved doorway edge; v: peak -> ground
    for side in (-1, 1):
        flap_out: list[list[int]] = []
        flap_in: list[list[int]] = []
        for iv in range(fn_v + 1):
            t_v = iv / fn_v  # 0 at peak -> 1 at ground
            # Outer hinge line follows the broad A-frame front gable right along outer panel edge
            sway = math.sin(math.pi * (t_v ** 0.80))
            hx = side * (0.07 + t_v * (hw - 0.055))
            hy = (1.0 - t_v) * (peak_y - 0.03)
            hz = hl - 0.02
            # Generous graceful curtain curve tied outward toward the sides (strictly inside |hx|!)
            ix_edge = side * min(abs(hx) - 0.04, 0.02 + 0.96 * (t_v ** 0.78) + 0.16 * sway)
            iy_edge = max(0.0, (1.0 - t_v) * (peak_y - 0.04) - 0.05 * sway)
            # Keep flaps snugly at/behind front poles (hl - 0.005..0.04) so zero floating ribbon!
            iz_edge = hl - 0.005 + 0.035 * sway + 0.025 * t_v

            row_o, row_i = [], []
            for iu in range(fn_u + 1):
                t_u = iu / fn_u  # 0 at outer hinge -> 1 at folded inner doorway edge
                # Soft gathered cloth pleat/billow along the folded flap
                pleat_z = 0.022 * math.sin(math.pi * t_u) * (0.35 + 0.65 * math.sin(math.pi * t_v))
                fold_x = side * 0.010 * math.sin(math.pi * t_u * 2.0) * (t_v ** 1.1)
                px = hx + (ix_edge - hx) * t_u + fold_x
                py = max(0.0, hy + (iy_edge - hy) * t_u)
                pz = hz + (iz_edge - hz) * t_u + pleat_z
                row_o.append(mb.add_vert((px, py, pz)))
                row_i.append(mb.add_vert((px - side * 0.010, max(0.0, py - 0.008), pz - 0.028)))
            flap_out.append(row_o)
            flap_in.append(row_i)

        def flap_norms(grid: list[list[int]], out_z: float) -> list[list[Vec3]]:
            ns: list[list[Vec3]] = []
            for iv in range(fn_v + 1):
                row = []
                for iu in range(fn_u + 1):
                    iv0, iv1 = max(0, iv - 1), min(fn_v, iv + 1)
                    iu0, iu1 = max(0, iu - 1), min(fn_u, iu + 1)
                    pu = v_sub(mb.verts[grid[iv][iu1]], mb.verts[grid[iv][iu0]])
                    pv = v_sub(mb.verts[grid[iv1][iu]], mb.verts[grid[iv0][iu]])
                    n = v_norm(v_cross(pu, pv))
                    expect = (side * 0.18 * out_z, 0.25 * out_z, 0.95 * out_z)
                    if v_dot(n, expect) < 0.0:
                        n = v_scale(n, -1.0)
                    row.append(n)
                ns.append(row)
            return ns

        fon = flap_norms(flap_out, 1.0)
        fin = flap_norms(flap_in, -1.0)

        for iv in range(fn_v):
            for iu in range(fn_u):
                u0, u1 = iu / fn_u, (iu + 1) / fn_u
                v0, v1 = iv / fn_v, (iv + 1) / fn_v
                uvq = ((u0 * 0.75, v0 * 0.95), (u1 * 0.75, v0 * 0.95), (u1 * 0.75, v1 * 0.95), (u0 * 0.75, v1 * 0.95))
                if side == 1:
                    mb.add_quad(
                        flap_out[iv][iu], flap_out[iv][iu + 1], flap_out[iv + 1][iu + 1], flap_out[iv + 1][iu],
                        mat="canvas", uvs=uvq,
                        norms=(fon[iv][iu], fon[iv][iu + 1], fon[iv + 1][iu + 1], fon[iv + 1][iu]),
                    )
                    mb.add_quad(
                        flap_in[iv][iu], flap_in[iv + 1][iu], flap_in[iv + 1][iu + 1], flap_in[iv][iu + 1],
                        mat="canvas", uvs=uvq,
                        norms=(fin[iv][iu], fin[iv + 1][iu], fin[iv + 1][iu + 1], fin[iv][iu + 1]),
                    )
                else:
                    mb.add_quad(
                        flap_out[iv][iu], flap_out[iv + 1][iu], flap_out[iv + 1][iu + 1], flap_out[iv][iu + 1],
                        mat="canvas", uvs=uvq,
                        norms=(fon[iv][iu], fon[iv + 1][iu], fon[iv + 1][iu + 1], fon[iv][iu + 1]),
                    )
                    mb.add_quad(
                        flap_in[iv][iu], flap_in[iv][iu + 1], flap_in[iv + 1][iu + 1], flap_in[iv + 1][iu],
                        mat="canvas", uvs=uvq,
                        norms=(fin[iv][iu], fin[iv][iu + 1], fin[iv + 1][iu + 1], fin[iv + 1][iu]),
                    )
        # Solid edge thickness along curved inner doorway rim and bottom hem
        for iv in range(fn_v):
            mb.add_quad(
                flap_out[iv][fn_u], flap_out[iv + 1][fn_u], flap_in[iv + 1][fn_u], flap_in[iv][fn_u],
                mat="canvas", outward_from=(side * 1.4, 0.7, hl),
            )
        for iu in range(fn_u):
            mb.add_quad(
                flap_out[fn_v][iu], flap_out[fn_v][iu + 1], flap_in[fn_v][iu + 1], flap_in[fn_v][iu],
                mat="canvas", outward_from=(0.0, 1.0, hl),
            )

    # --- WOOD: Shorter, subtler crossed peak poles (~0.28 m protrusion above ridge) ---
    cross_y = peak_y - 0.04   # 1.84 m ridge crossing
    pole_top_y = peak_y + 0.24  # 2.12 m center tip (~2.14 m top radius, ~0.28 m above 1.86 m ridge!)
    pole_foot_x = hw + 0.04   # 1.59 m snug right outside broad canvas hem
    pole_top_x = pole_foot_x * ((pole_top_y - cross_y) / cross_y)

    for z_pole in (-hl - 0.045, hl + 0.045):
        # Left-bottom to right-top pole
        mb.add_cylinder_between(
            (-pole_foot_x, 0.036, z_pole - 0.024), (pole_top_x, pole_top_y, z_pole + 0.024),
            0.038, 0.026, sides=8, mat="wood",
        )
        # Right-bottom to left-top pole
        mb.add_cylinder_between(
            (pole_foot_x, 0.036, z_pole + 0.024), (-pole_top_x, pole_top_y, z_pole - 0.024),
            0.038, 0.026, sides=8, mat="wood",
        )

    # Horizontal ridge pole extending cleanly past both X-crosses
    mb.add_cylinder_between(
        (0.0, cross_y, -hl - 0.14), (0.0, cross_y, hl + 0.14),
        0.034, 0.034, sides=8, mat="wood",
    )

    # 4 compact wooden ground stakes & taut guy lines anchored directly to exact canvas surface
    for side in (-1, 1):
        for u_rope in (0.16, 0.84):
            anchor = canvas_pt(side, u_rope, 0.68)
            z_stake = anchor[2] + (-0.14 if u_rope < 0.5 else 0.14)
            s_bot = (side * 1.78, 0.018, z_stake)
            s_top = (side * 1.70, 0.25, z_stake * 0.985)
            r_end = (side * 1.73, 0.16, z_stake * 0.99)
            mb.add_cylinder_between(s_bot, s_top, 0.022, 0.015, sides=6, mat="wood")
            mb.add_cylinder_between(anchor, r_end, 0.014, 0.014, sides=5, mat="wood")

    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Broad softly draped ridge tent (~3.10 x 2.90 x 1.86 m ridge, 2.14 m poles)")


# ---------------------------------------------------------------------------
# 5. Camp Props (matching B3-C3)
# ---------------------------------------------------------------------------

def build_crate_v2(path: Path) -> None:
    """~0.72 m beveled framed wooden crate with inset panels & diagonal braces."""
    mb = MeshBuilder("wood", uv_scale=1.15)
    s = 0.72
    hs = s * 0.5
    core = 0.64
    b = 0.075  # batten thickness/width

    # Recessed inner plank box
    mb.add_box(0.0, hs, 0.0, core, core, core)

    # 12 raised frame battens around outer cube
    # 4 vertical corner posts
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            mb.add_box(sx * (hs - b * 0.5), hs, sz * (hs - b * 0.5), b, s, b)
    # 4 horizontal X-rails (top/bottom front/back)
    for sy in (b * 0.5, s - b * 0.5):
        for sz in (-1.0, 1.0):
            mb.add_box(0.0, sy, sz * (hs - b * 0.5), s - 2 * b, b, b)
    # 4 horizontal Z-rails (top/bottom left/right)
    for sy in (b * 0.5, s - b * 0.5):
        for sx in (-1.0, 1.0):
            mb.add_box(sx * (hs - b * 0.5), sy, 0.0, b, b, s - 2 * b)

    # Diagonal cross-brace slat on each of the 4 vertical faces (matches titan.png!)
    diag_len = math.sqrt((s - 2 * b) ** 2 + (s - 2 * b) ** 2) + 0.04
    mb.add_box(0.0, hs, hs - 0.032, diag_len, 0.068, 0.036, rot=(0.0, 0.0, math.pi * 0.25))
    mb.add_box(0.0, hs, -hs + 0.032, diag_len, 0.068, 0.036, rot=(0.0, 0.0, -math.pi * 0.25))
    mb.add_box(hs - 0.032, hs, 0.0, 0.036, 0.068, diag_len, rot=(math.pi * 0.25, 0.0, 0.0))
    mb.add_box(-hs + 0.032, hs, 0.0, 0.036, 0.068, diag_len, rot=(-math.pi * 0.25, 0.0, 0.0))

    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Beveled framed wooden crate (~0.72 m cube)")


def build_barrel_v2(path: Path) -> None:
    """~0.84 m tall, max radius 0.34 m bulging 12-sided barrel with recessed rims."""
    mb = MeshBuilder("wood", uv_scale=0.68)
    sides = 12
    profile = [
        # (y, r) -- includes raised chime rims & recessed top/bottom heads!
        (0.055, 0.240),  # bottom recessed head
        (0.055, 0.255),
        (0.000, 0.268),  # bottom chime rim
        (0.000, 0.282),
        (0.110, 0.312),
        (0.145, 0.324),  # lower hoop bulge
        (0.195, 0.318),
        (0.300, 0.338),
        (0.420, 0.344),  # widest belly
        (0.540, 0.338),
        (0.645, 0.318),
        (0.695, 0.324),  # upper hoop bulge
        (0.730, 0.312),
        (0.840, 0.284),  # top chime rim
        (0.840, 0.264),
        (0.785, 0.248),  # top recessed head
    ]
    rings = [
        [(math.cos(2.0 * math.pi * i / sides) * r, y, math.sin(2.0 * math.pi * i / sides) * r) for i in range(sides)]
        for y, r in profile
    ]
    mb.add_loft(rings, cap_bottom=True, cap_top=True, cyl_uv=True, smooth_sides=False)
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "12-sided bulging wooden barrel (~0.84 m tall, r_max=0.34 m)")


def build_basket(path: Path) -> None:
    """~0.56 m tall, r_base=0.24, r_top=0.34 wicker basket with rolled rim & twin handles."""
    mb = MeshBuilder("wood", uv_scale=1.10)
    sides = 12

    # Continuous solid inner + outer hollow vessel profile
    profile = [
        (0.00, 0.240),   # outer flat base
        (0.10, 0.285),
        (0.24, 0.335),
        (0.38, 0.352),   # subtle rounded belly
        (0.48, 0.342),
        (0.50, 0.370),   # thick rolled rim outer
        (0.54, 0.372),
        (0.56, 0.345),   # rim crown
        (0.54, 0.312),   # rim inner
        (0.49, 0.305),
        (0.28, 0.288),   # inner wall sloping down
        (0.07, 0.215),   # inner flat floor
    ]
    rings = [
        [(math.cos(2.0 * math.pi * i / sides) * r, y, math.sin(2.0 * math.pi * i / sides) * r) for i in range(sides)]
        for y, r in profile
    ]
    mb.add_loft(rings, cap_bottom=True, cap_top=True, cyl_uv=True)

    # Twin arched side handles on opposite (+X / -X) sides
    for side in (-1.0, 1.0):
        arch_pts = []
        for k in range(7):
            t = k / 6.0
            ang = math.pi * t
            z = -0.10 + t * 0.20
            x = side * (0.345 + 0.045 * math.sin(ang))
            y = 0.525 + 0.135 * math.sin(ang)
            arch_pts.append((x, y, z))
        mb.add_tube_along_path(arch_pts, radius=0.024, sides=6, cap_ends=True)

    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "12-sided rounded wicker basket with rolled rim & twin handles (~0.56 m tall)")


def build_chest(path: Path) -> None:
    """~0.78 m W x 0.52 m D x 0.56 m H medieval travel chest with vaulted lid & iron straps.

    Surfaces:
      0: wood
      1: iron
    """
    mb = MeshBuilder("wood", uv_scale=0.95)
    hw, hd = 0.39, 0.26
    box_h = 0.34

    # Lower sturdy wooden chest box
    mb.add_box_bounds(-hw, hw, 0.0, box_h, -hd, hd, mat="wood")
    # Small corner wooden skids so lid slightly overhangs
    mb.add_box_bounds(-hw + 0.02, hw - 0.02, 0.0, 0.04, -hd + 0.02, hd - 0.02, mat="wood")

    # Vaulted curved wooden lid (extruded arch cross-section along X)
    lid_seg = 7
    lid_rings: list[list[Vec3]] = []
    for x in (-hw - 0.01, hw + 0.01):
        ring = []
        for i in range(lid_seg + 1):
            ang = math.pi * i / lid_seg
            z = math.cos(ang) * (hd + 0.012)
            y = box_h + math.sin(ang) * 0.22
            ring.append((x, y, z))
        lid_rings.append(ring)
    mb.add_loft(lid_rings, mat="wood", cap_bottom=True, cap_top=True)

    # Raised iron strap bands wrapping vertically around box + vaulted lid
    for sx in (-0.26, 0.26):
        # Front, back, bottom & top lid wrap
        mb.add_box(sx, box_h * 0.5, hd + 0.012, 0.064, box_h + 0.01, 0.022, mat="iron")
        mb.add_box(sx, box_h * 0.5, -hd - 0.012, 0.064, box_h + 0.01, 0.022, mat="iron")
        strap_rings = []
        for xx in (sx - 0.032, sx + 0.032):
            ring = []
            for i in range(lid_seg + 1):
                ang = math.pi * i / lid_seg
                z = math.cos(ang) * (hd + 0.026)
                y = box_h + math.sin(ang) * 0.234
                ring.append((xx, y, z))
            strap_rings.append(ring)
        mb.add_loft(strap_rings, mat="iron", cap_bottom=True, cap_top=True)

    # Horizontal iron rim trim band along lid seam
    mb.add_box_bounds(-hw - 0.02, hw + 0.02, box_h - 0.028, box_h + 0.022, -hd - 0.02, hd + 0.02, mat="iron")
    # Front iron lock plate & clasp (+Z)
    mb.add_box(0.0, box_h - 0.04, hd + 0.026, 0.13, 0.13, 0.028, mat="iron")
    mb.add_box(0.0, box_h + 0.02, hd + 0.036, 0.06, 0.08, 0.022, mat="iron")
    # End carrying iron handles
    for ex in (-1.0, 1.0):
        mb.add_box(ex * (hw + 0.02), 0.20, 0.0, 0.026, 0.05, 0.16, mat="iron")

    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Medieval vaulted travel chest (~0.78 x 0.52 x 0.56 m)")


def build_campfire_stones(path: Path) -> None:
    """~1.25 m diameter ring of 9 stones + 4 crossed logs + central ash mound.

    Surfaces:
      0: stone
      1: wood
      2: ash
    """
    mb = MeshBuilder("stone", uv_scale=0.65)
    rng = random.Random(501)

    # Ring of 9 varied faceted rounded fieldstones (y=0..0.24 m)
    n_stones = 9
    for i in range(n_stones):
        ang = 2.0 * math.pi * i / n_stones + rng.uniform(-0.12, 0.12)
        dist = 0.51 + rng.uniform(-0.04, 0.03)
        cx, cz = math.cos(ang) * dist, math.sin(ang) * dist
        rx = rng.uniform(0.14, 0.20)
        ry = rng.uniform(0.11, 0.16)
        rz = rng.uniform(0.13, 0.19)
        phase = rng.uniform(0.0, 6.28)
        mb.add_displaced_icosphere(
            rx, ry, rz, subdiv=1,
            disp_fn=lambda d, p=phase: 0.88 + 0.14 * math.sin(d[0] * 4.2 + p) * math.cos(d[2] * 3.8 - p),
            flat_bottom_y=0.0, mat="stone", center=(cx, ry * 0.65, cz),
        )

    # 4 crossed charred firewood logs meeting inside the stone ring
    log_defs = [
        ((-0.34, 0.06, -0.22), (0.28, 0.20, 0.18), 0.062, 0.048),
        ((0.32, 0.06, -0.26), (-0.24, 0.22, 0.20), 0.058, 0.045),
        ((-0.28, 0.06, 0.28), (0.22, 0.25, -0.20), 0.056, 0.042),
        ((0.26, 0.06, 0.30), (-0.18, 0.26, -0.16), 0.054, 0.040),
    ]
    for p0, p1, r0, r1 in log_defs:
        mb.add_cylinder_between(p0, p1, r0, r1, sides=7, mat="wood")

    # Low irregular central ash/ember mound (y=0..0.11 m)
    mb.add_displaced_icosphere(
        0.38, 0.11, 0.36, subdiv=2,
        disp_fn=lambda d: 0.88 + 0.12 * math.sin(d[0] * 6.0 + d[2] * 5.0),
        flat_bottom_y=0.0, mat="ash", center=(0.0, 0.0, 0.0),
    )

    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Campfire stone ring (9 stones, 4 crossed logs, ash mound, ~1.25 m dia)")


# ---------------------------------------------------------------------------
# 6. Foreground Framing Boulders & 3D Distant Coastline
# ---------------------------------------------------------------------------

def build_foreground_boulder_a(path: Path) -> None:
    """~1.8 x 1.15 x 1.4 m organic displaced faceted boulder with flat bottom."""
    mb = MeshBuilder("rock", uv_scale=0.38)

    def disp(d: Vec3) -> float:
        x, y, z = d
        return (
            0.92
            + 0.12 * math.sin(x * 3.1 + z * 2.4)
            + 0.09 * math.cos(y * 4.0 - x * 2.2)
            + 0.06 * math.sin(z * 5.3 + y * 2.8)
        )

    mb.add_displaced_icosphere(0.92, 0.68, 0.72, subdiv=2, disp_fn=disp, flat_bottom_y=0.0, center=(0.0, 0.44, 0.0))
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Foreground faceted boulder A (~1.8 x 1.15 x 1.4 m)")


def build_foreground_boulder_b(path: Path) -> None:
    """~1.3 x 0.88 x 1.1 m complementary organic boulder with flat bottom."""
    mb = MeshBuilder("rock", uv_scale=0.40)

    def disp(d: Vec3) -> float:
        x, y, z = d
        return (
            0.90
            + 0.14 * math.cos(x * 3.6 - z * 2.9)
            + 0.08 * math.sin(y * 4.5 + z * 3.1)
            + 0.07 * math.cos(x * 5.2 + y * 2.3)
        )

    mb.add_displaced_icosphere(0.68, 0.54, 0.58, subdiv=2, disp_fn=disp, flat_bottom_y=0.0, center=(0.0, 0.34, 0.0))
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Foreground faceted boulder B (~1.3 x 0.88 x 1.1 m)")


def _build_closed_terrain_shell(
    mb: MeshBuilder,
    xs: list[float],
    zs: list[float],
    height_fn: Callable[[float, float], float],
    mat_fn: Callable[[Vec3], str],
    uv_scale: float = 0.08,
    base_y: float = 0.0,
    smooth_ny_threshold: float = 0.55,
    mat_order: tuple[str, ...] = (),
) -> None:
    """Build watertight terrain solid: smooth vertex-averaged normals on tops/beaches,
    crisp faceted normals on steep vertical cliff risers (n.y < smooth_ny_threshold)."""
    for m in mat_order:
        mb._register_mat(m)

    nx, nz = len(xs), len(zs)
    top_idx = [[0] * nz for _ in range(nx)]
    for ix, x in enumerate(xs):
        for iz, z in enumerate(zs):
            y = max(base_y, height_fn(x, z))
            top_idx[ix][iz] = mb.add_vert((x, y, z))

    # First pass: collect top-surface triangles and accumulate area-weighted smooth normals
    # strictly from non-steep triangles (grassy tops, rolling slopes, sandy beaches).
    top_tris: list[tuple[int, int, int, Vec3, str]] = []
    smooth_accum: dict[int, Vec3] = {}

    for ix in range(nx - 1):
        for iz in range(nz - 1):
            a = top_idx[ix][iz]
            b = top_idx[ix][iz + 1]
            c = top_idx[ix + 1][iz + 1]
            d = top_idx[ix + 1][iz]
            # Contour-aligned diagonal split prevents sawtooth zippering across curved cliff risers
            dy_ac = abs(mb.verts[a][1] - mb.verts[c][1])
            dy_bd = abs(mb.verts[b][1] - mb.verts[d][1])
            tri_pair = ((a, b, c), (a, c, d)) if dy_ac <= dy_bd else ((a, b, d), (b, c, d))
            for t0, t1, t2 in tri_pair:
                pa, pb, pc = mb.verts[t0], mb.verts[t1], mb.verts[t2]
                raw_n = v_cross(v_sub(pb, pa), v_sub(pc, pa))
                area2 = v_len(raw_n)
                if area2 < 1e-10:
                    continue
                if raw_n[1] < 0.0:
                    t1, t2 = t2, t1
                    pb, pc = pc, pb
                    raw_n = v_scale(raw_n, -1.0)
                fn = v_scale(raw_n, 1.0 / area2)
                m = mat_fn(fn)
                avg_y = (pa[1] + pb[1] + pc[1]) / 3.0
                if m == "grass" and avg_y < 0.92 and fn[1] >= smooth_ny_threshold:
                    m = mat_fn((fn[0], -999.0 + avg_y, fn[2]))
                top_tris.append((t0, t1, t2, fn, m))
                if fn[1] >= smooth_ny_threshold:
                    for vid in (t0, t1, t2):
                        prev = smooth_accum.get(vid, (0.0, 0.0, 0.0))
                        smooth_accum[vid] = v_add(prev, raw_n)

    smooth_normals: dict[int, Vec3] = {}
    for vid, acc in smooth_accum.items():
        if v_len(acc) > 1e-9:
            smooth_normals[vid] = v_norm(acc)

    # Second pass: emit top-surface triangles with smooth normals on tops/beaches
    # and crisp faceted normals on steep vertical cliff risers (n.y < 0.55).
    for t0, t1, t2, fn, m in top_tris:
        pa, pb, pc = mb.verts[t0], mb.verts[t1], mb.verts[t2]
        if fn[1] >= smooth_ny_threshold:
            tri_ns: list[Vec3] = []
            for vid in (t0, t1, t2):
                vn = smooth_normals.get(vid, fn)
                if v_dot(fn, vn) <= 0.05:
                    vn = v_norm(v_add(vn, fn))
                tri_ns.append(vn)
            # Continuous planar top-down UVs prevent seam flips on gentle grassy slopes
            top_uvs: tuple[Vec2, Vec2, Vec2] = (
                (pa[0] * uv_scale, pa[2] * uv_scale),
                (pb[0] * uv_scale, pb[2] * uv_scale),
                (pc[0] * uv_scale, pc[2] * uv_scale),
            )
            mb.add_tri(t0, t1, t2, mat=m, uvs=top_uvs, norms=(tri_ns[0], tri_ns[1], tri_ns[2]), uv_scale=uv_scale)
        else:
            mb.add_tri(t0, t1, t2, mat=m, norms=(fn, fn, fn), uv_scale=uv_scale)

    # Outer skirt walls sealed down to y=base_y + flat bottom cap
    def add_skirt_edge(edge_indices: list[int], outward_dir: Vec3) -> None:
        bot_indices = [mb.add_vert((mb.verts[i][0], base_y, mb.verts[i][2])) for i in edge_indices]
        for k in range(len(edge_indices) - 1):
            t0, t1 = edge_indices[k], edge_indices[k + 1]
            b0, b1 = bot_indices[k], bot_indices[k + 1]
            if abs(mb.verts[t0][1] - base_y) < 1e-4 and abs(mb.verts[t1][1] - base_y) < 1e-4:
                continue
            mid = (
                (mb.verts[t0][0] + mb.verts[t1][0]) * 0.5,
                (mb.verts[t0][1] + mb.verts[t1][1]) * 0.5 * 0.5,
                (mb.verts[t0][2] + mb.verts[t1][2]) * 0.5,
            )
            fake_origin = v_sub(mid, outward_dir)
            mb.add_quad(t0, t1, b1, b0, mat="cliff", uv_scale=uv_scale, outward_from=fake_origin)

    add_skirt_edge([top_idx[ix][0] for ix in range(nx)], (0.0, 0.0, -1.0))
    add_skirt_edge([top_idx[ix][nz - 1] for ix in range(nx)], (0.0, 0.0, 1.0))
    add_skirt_edge([top_idx[0][iz] for iz in range(nz)], (-1.0, 0.0, 0.0))
    add_skirt_edge([top_idx[nx - 1][iz] for iz in range(nz)], (1.0, 0.0, 0.0))

    # Flat bottom cap
    bc = mb.add_vert((sum(xs) / nx, base_y, sum(zs) / nz))
    corners = [
        mb.add_vert((xs[0], base_y, zs[0])),
        mb.add_vert((xs[-1], base_y, zs[0])),
        mb.add_vert((xs[-1], base_y, zs[-1])),
        mb.add_vert((xs[0], base_y, zs[-1])),
    ]
    for i in range(4):
        c0, c1 = corners[i], corners[(i + 1) % 4]
        mb.add_tri(bc, c0, c1, mat="cliff", uv_scale=uv_scale, outward_from=(sum(xs) / nx, base_y + 1.0, sum(zs) / nz))


def build_distant_coast_left(path: Path) -> None:
    """~54 m W x 26 m D x 13.5 m H smooth-top tall terraced headland bluff & curving sandy cove.

    Surfaces:
      0: grass
      1: cliff
      2: sand
    """
    mb = MeshBuilder("grass", uv_scale=0.10)
    nx, nz = 72, 40
    xs = [-27.0 + 54.0 * i / (nx - 1) for i in range(nx)]
    zs = [-13.0 + 26.0 * j / (nz - 1) for j in range(nz)]

    def smooth01(t: float) -> float:
        t = max(0.0, min(1.0, t))
        return t * t * (3.0 - 2.0 * t)

    def step_terrace(raw: float, roll: float) -> float:
        """Three crisp stepped rocky terraces descending from ~13.5 m far-left bluff to sandy cove."""
        if raw < 0.06:
            return 0.0
        if raw < 0.21:
            # Smooth gentle curving sandy cove shoreline (0..0.60 m)
            return smooth01((raw - 0.06) / 0.15) * 0.60 + roll * 0.03
        if raw < 0.245:
            # Steep rocky coastal riser 1 (0.60 -> 3.65 m, crisp faceted n.y < 0.55)
            t = (raw - 0.21) / 0.035
            return 0.60 + t * 3.05 + roll * 0.12
        if raw < 0.45:
            # Smooth rolling lower grassy terrace (3.65 -> 4.45 m)
            return 3.65 + smooth01((raw - 0.245) / 0.205) * 0.80 + roll * 0.20
        if raw < 0.488:
            # Steep rocky riser 2 (4.45 -> 7.65 m, crisp faceted n.y < 0.55)
            t = (raw - 0.45) / 0.038
            return 4.45 + t * 3.20 + roll * 0.14
        if raw < 0.69:
            # Smooth rolling mid coastal terrace (7.65 -> 8.65 m)
            return 7.65 + smooth01((raw - 0.488) / 0.202) * 1.00 + roll * 0.22
        if raw < 0.728:
            # Steep upper headland cliff riser 3 (8.65 -> 11.75 m, crisp faceted n.y < 0.55)
            t = (raw - 0.69) / 0.038
            return 8.65 + t * 3.10 + roll * 0.16
        if raw < 0.90:
            # Tall sweeping A1 grassy headland bluff (11.75 -> 12.85 m)
            return 11.75 + smooth01((raw - 0.728) / 0.172) * 1.10 + roll * 0.24
        # High far-left A1 crown rising cleanly to ~13.50 m
        return min(13.50, 12.85 + smooth01((raw - 0.90) / 0.14) * 0.65 + roll * 0.16)

    def height_fn(x: float, z: float) -> float:
        u = (x + 27.0) / 54.0  # 0 far-left A1 edge -> 1 right tip behind sword
        v = (z + 13.0) / 26.0  # 0 back horizon -> 1 front sea/cove facing camera
        # Sweeping peninsula mass peaking high on far-left A1 edge and tapering toward B1-B2
        raw = 1.16 - 0.96 * (u ** 1.02) - 0.60 * (v ** 1.18)
        # Extra bluff lift in far-left A1 corner (u < 0.35, v < 0.45)
        bluff = math.exp(-((u - 0.12) ** 2 / 0.055 + (v - 0.22) ** 2 / 0.058)) * 0.22
        # Dual organic headland spurs curving forward along the bay cliff edge
        prom_a = math.exp(-((u - 0.30) ** 2 / 0.036 + (v - 0.56) ** 2 / 0.048)) * 0.28
        prom_b = math.exp(-((u - 0.58) ** 2 / 0.028 + (v - 0.44) ** 2 / 0.040)) * 0.22
        # Broad curving semicircular sandy cove carved into B1-B2 foreground shoreline
        cove = math.exp(-((u - 0.74) ** 2 / 0.038 + (v - 0.70) ** 2 / 0.052)) * 0.60
        # Gentle organic headland contour wobble (avoids straight wedge lines without sharp spikes)
        strata_wobble = (
            0.045 * math.sin(u * 10.5 + v * 5.0)
            + 0.032 * math.cos(v * 11.0 - u * 6.0)
            + 0.015 * math.sin(u * 19.0 - v * 13.0)
        )
        roll = (
            0.55 * math.sin(x * 0.22 + z * 0.18)
            + 0.30 * math.cos(x * 0.38 - z * 0.30)
            + 0.15 * math.sin(x * 0.62 + z * 0.52)
        )
        h = step_terrace(raw + bluff + prom_a + prom_b - cove + strata_wobble, roll)
        return max(0.0, min(13.50, h))

    def mat_fn(fn: Vec3) -> str:
        if fn[1] < -100.0:
            return "sand"
        return "grass" if fn[1] >= 0.68 else "cliff"

    _build_closed_terrain_shell(
        mb, xs, zs, height_fn, mat_fn, uv_scale=0.10, base_y=0.0,
        smooth_ny_threshold=0.55, mat_order=("grass", "cliff", "sand"),
    )
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Smooth-top tall terraced coastal headland & curving sandy cove (~54 x 26 x 13.5 m)")


def build_distant_coast_right(path: Path) -> None:
    """~62 m W x 15 m D x 5.6 m H smooth rolling hazy coastal headland.

    Surfaces:
      0: grass
      1: cliff
    """
    mb = MeshBuilder("grass", uv_scale=0.09)
    nx, nz = 48, 20
    xs = [-31.0 + 62.0 * i / (nx - 1) for i in range(nx)]
    zs = [-7.5 + 15.0 * j / (nz - 1) for j in range(nz)]

    def smooth01(t: float) -> float:
        t = max(0.0, min(1.0, t))
        return t * t * (3.0 - 2.0 * t)

    def height_fn(x: float, z: float) -> float:
        u = (x + 31.0) / 62.0  # 0 left tip tapering cleanly into sea -> 1 right bluff
        v = (z + 7.5) / 15.0   # 0 back -> 1 front waterline
        # Natural rolling headland profile climbing softly from left tip to ~5.6 m right bluff
        env = smooth01((u - 0.05) / 0.85) * (1.0 - 0.78 * (v ** 1.25))
        # Twin gentle coastal hills / saddle silhouette instead of a flat strip
        hill_mid = math.exp(-((u - 0.56) ** 2 / 0.055 + (v - 0.30) ** 2 / 0.20)) * 0.24
        hill_far = math.exp(-((u - 0.86) ** 2 / 0.070 + (v - 0.24) ** 2 / 0.26)) * 0.36
        roll = (
            0.09 * math.sin(u * math.pi * 2.8 - 0.5)
            + 0.04 * math.cos(u * 12.0 + v * 4.5)
            + 0.02 * math.sin(x * 0.28 - z * 0.45)
        ) * (1.0 - v * 0.50)
        raw = env + hill_mid + hill_far + roll
        if raw < 0.14:
            return 0.0
        # Smooth shoreline rocky cliff rise to a rolling coastal bluff shoulder + rounded grassy crown
        if raw < 0.20:
            h = (raw - 0.14) / 0.06 * 2.25  # crisp rocky shoreline cliff base (n.y < 0.55)
        elif raw < 0.58:
            h = 2.25 + smooth01((raw - 0.20) / 0.38) * 1.95
        elif raw < 0.64:
            h = 4.20 + (raw - 0.58) / 0.06 * 0.85
        else:
            h = 5.05 + smooth01((raw - 0.64) / 0.38) * 0.55
        return max(0.0, min(5.60, h))

    def mat_fn(fn: Vec3) -> str:
        if fn[1] < -100.0:
            return "grass"
        return "grass" if fn[1] >= 0.68 else "cliff"

    _build_closed_terrain_shell(
        mb, xs, zs, height_fn, mat_fn, uv_scale=0.09, base_y=0.0,
        smooth_ny_threshold=0.55, mat_order=("grass", "cliff"),
    )
    mb.shift_to_y_min(0.0)
    mb.write_obj(path, "Smooth rolling distant coastal headland (~62 x 15 x 5.6 m)")


# ---------------------------------------------------------------------------
# Verification & summary reporting
# ---------------------------------------------------------------------------

def verify_obj(path: Path) -> tuple[int, int, Vec3, Vec3, list[str], int]:
    """Re-parse generated .obj to guarantee strict validity and gather stats."""
    verts: list[Vec3] = []
    uvs: list[Vec2] = []
    norms: list[Vec3] = []
    mats: list[str] = []
    tri_count = 0
    bad_normals = 0

    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("v "):
            parts = line.split()
            v = (float(parts[1]), float(parts[2]), float(parts[3]))
            if any(not math.isfinite(c) for c in v):
                raise ValueError(f"{path}: non-finite vertex {v}")
            verts.append(v)
        elif line.startswith("vt "):
            parts = line.split()
            uv = (float(parts[1]), float(parts[2]))
            if any(not math.isfinite(c) for c in uv):
                raise ValueError(f"{path}: non-finite uv {uv}")
            uvs.append(uv)
        elif line.startswith("vn "):
            parts = line.split()
            n = (float(parts[1]), float(parts[2]), float(parts[3]))
            if any(not math.isfinite(c) for c in n):
                raise ValueError(f"{path}: non-finite normal {n}")
            norms.append(n)
        elif line.startswith("usemtl "):
            m = line.split(maxsplit=1)[1].strip()
            if m not in mats:
                mats.append(m)
        elif line.startswith("f "):
            tokens = line.split()[1:]
            if len(tokens) != 3:
                raise ValueError(f"{path}: expected triangle face, got {len(tokens)} verts")
            idx_v = []
            for tok in tokens:
                vi, ti, ni = (int(x) - 1 for x in tok.split("/"))
                if not (0 <= vi < len(verts)) or not (0 <= ti < len(uvs)) or not (0 <= ni < len(norms)):
                    raise IndexError(f"{path}: out-of-range face index {tok}")
                idx_v.append((vi, ni))
            pa, pb, pc = verts[idx_v[0][0]], verts[idx_v[1][0]], verts[idx_v[2][0]]
            geo_n = v_cross(v_sub(pb, pa), v_sub(pc, pa))
            if v_len(geo_n) < 1e-10:
                raise ValueError(f"{path}: degenerate triangle at face #{tri_count + 1}")
            vn0 = norms[idx_v[0][1]]
            if v_dot(geo_n, vn0) <= 0.0:
                bad_normals += 1
            tri_count += 1

    if not verts or tri_count == 0:
        raise ValueError(f"{path}: empty mesh!")
    min_p = (min(p[0] for p in verts), min(p[1] for p in verts), min(p[2] for p in verts))
    max_p = (max(p[0] for p in verts), max(p[1] for p in verts), max(p[2] for p in verts))
    return len(verts), tri_count, min_p, max_p, mats, bad_normals


def main() -> None:
    builders: list[tuple[str, Callable[[Path], None]]] = [
        # Temple ruins kit
        ("temple_arch_main.obj", build_temple_arch_main),
        ("temple_column_tall.obj", build_temple_column_tall),
        ("temple_column_med.obj", build_temple_column_med),
        ("temple_column_short.obj", build_temple_column_short),
        ("temple_column_drum.obj", build_temple_column_drum),
        ("temple_wall_stub.obj", build_temple_wall_stub),
        # Standing stone monoliths & rubble
        ("monolith_tall.obj", build_monolith_tall),
        ("monolith_med.obj", build_monolith_med),
        ("rubble_block_a.obj", build_rubble_block_a),
        ("rubble_block_b.obj", build_rubble_block_b),
        ("rubble_milestone.obj", build_rubble_milestone),
        # Colossal sword
        ("giant_sword_v2.obj", build_giant_sword_v2),
        # Tent
        ("tent_v2.obj", build_tent_v2),
        # Camp props
        ("crate_v2.obj", build_crate_v2),
        ("barrel_v2.obj", build_barrel_v2),
        ("basket.obj", build_basket),
        ("chest.obj", build_chest),
        ("campfire_stones.obj", build_campfire_stones),
        # Foreground boulders & distant coastlines
        ("foreground_boulder_a.obj", build_foreground_boulder_a),
        ("foreground_boulder_b.obj", build_foreground_boulder_b),
        ("distant_coast_left.obj", build_distant_coast_left),
        ("distant_coast_right.obj", build_distant_coast_right),
    ]

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    header = f"{'File':<28} {'Verts':>6} {'Tris':>6} {'Size (WxHxD m)':>18} {'Y range':>13} {'Materials'}"
    print(header)
    print("-" * len(header))

    total_bad = 0
    for fname, fn in builders:
        fpath = OUT_DIR / fname
        fn(fpath)
        nv, nt, mn, mx, mats, bad_n = verify_obj(fpath)
        total_bad += bad_n
        sz = f"{mx[0] - mn[0]:.2f}x{mx[1] - mn[1]:.2f}x{mx[2] - mn[2]:.2f}"
        yr = f"[{mn[1]:.2f},{mx[1]:.2f}]"
        mat_str = ", ".join(f"{i}:{m}" for i, m in enumerate(mats))
        warn = f" [BAD_NORM:{bad_n}]" if bad_n else ""
        print(f"{fname:<28} {nv:>6} {nt:>6} {sz:>18} {yr:>13} {mat_str}{warn}")

    print("-" * len(header))
    print(f"Generated and verified {len(builders)} OBJ files. Total mismatched normals: {total_bad}")


if __name__ == "__main__":
    main()
