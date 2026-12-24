"""Карта миссии и спрайты стен. Запуск:
    python art/maps.py [--draft] [--walls | --map] [миссия ...]
Без миссий — bridges_south. Всё читается из data/balance.json.

assets/maps/<миссия>.webp — земля, дорога, река, мосты, двор, окрестности и
тени стен. Рендер x1.5 к zoom 1. В atlas.json: anchor — пиксель центра клетки
(0, 0), scale = 1/1.5. Игра: левый верхний угол = to_screen(0,0) - anchor*scale*zoom.

assets/walls/: wall_x, wall_y (сегмент на клетку), gate_post (ставится в
gate+(0,±0.5)), gate_0..gate_3 (арка с решёткой в центре клетки ворот, по
нарастанию урона). Порядок как в игре: дальний столб, арка, ближний столб.
"""
import json
import math
import os
import random
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
from kit import PAL, Vector  # noqa: E402

V = Vector
D = math.radians
MAP_SCALE = 1.5
SIZE = (2760, 1350)
MAP_PPU = 92.0 * MAP_SCALE / math.sqrt(2.0)
WALL_H = 0.46
TEX = 72  # пикселей текстуры на клетку
PAD_LO, PAD_X, PAD_Y = 19, 17, 19  # запас земли вокруг поля, клетки


# ================================================================ разбор карты

class Layout:
    def __init__(self, m):
        self.w, self.h = m["width"], m["height"]
        self.roads = [[tuple(p) for p in r] for r in m["roads"]]
        self.water = {tuple(c) for c in m.get("water", [])}
        self.walls = [tuple(c) for c in m.get("walls", [])]
        self.gate = tuple(m["gate"])
        self.shortcut = [tuple(c) for c in m.get("shortcut", [])]
        self.yard = m.get("yard")  # x, y, ширина, высота
        self.road_cells = set()
        for r in self.roads:
            for a, b in zip(r, r[1:]):
                n = max(abs(b[0] - a[0]), abs(b[1] - a[1]))
                for i in range(n + 1):
                    self.road_cells.add((round(a[0] + (b[0] - a[0]) * i / max(n, 1)),
                                         round(a[1] + (b[1] - a[1]) * i / max(n, 1))))
        # мост: клетка дороги с водой по бокам -> ось переправы
        self.bridges = {}
        for c in sorted(self.road_cells):
            for side, along in (((0, 1), (1, 0)), ((1, 0), (0, 1))):
                a = (c[0] + side[0], c[1] + side[1])
                b = (c[0] - side[0], c[1] - side[1])
                wet = [p in self.water or not self.inside(p) for p in (a, b)]
                if all(wet) and (a in self.water or b in self.water) and c not in self.bridges:
                    self.bridges[c] = along

    def inside(self, c):
        return 0 <= c[0] < self.w and 0 <= c[1] < self.h

    def outside_dist(self, fx, fy):
        dx = np.maximum(np.maximum(-0.5 - fx, fx - (self.w - 0.5)), 0)
        dy = np.maximum(np.maximum(-0.5 - fy, fy - (self.h - 0.5)), 0)
        return np.hypot(dx, dy)

    def yard_area(self):
        """Двор, продлённый наружу за край поля: (x0, x1, y0, y1)."""
        if not self.yard:
            return None
        x, y, w, h = self.yard
        x0, x1, y0, y1 = x - 0.5, x + w - 0.5, y - 0.5, y + h - 0.5
        if x == 0:
            x0 -= 2.0
        elif x + w >= self.w:
            x1 += 2.0
        elif y == 0:
            y0 -= 2.0
        else:
            y1 += 2.0
        return (x0, x1, y0, y1)

    def river_lines(self):
        wet = self.water | set(self.bridges)
        lines = []
        for c in wet:
            lines.append([c, c])
            for d in ((1, 0), (0, 1)):
                n = (c[0] + d[0], c[1] + d[1])
                if n in wet:
                    lines.append([c, n])
        for c in wet:
            outs = []
            if c[1] == 0 and (c[0], 1) in wet:
                outs.append((0, -1))
            if c[1] == self.h - 1 and (c[0], self.h - 2) in wet:
                outs.append((0, 1))
            if c[0] == 0 and (1, c[1]) in wet:
                outs.append((-1, 0))
            if c[0] == self.w - 1 and (self.w - 2, c[1]) in wet:
                outs.append((1, 0))
            for d in outs:
                pts = [c]
                for i in range(1, 22):
                    off = math.sin(i * 0.42) * min(i / 4.0, 1.0) * 1.1
                    pts.append((c[0] + d[0] * i + abs(d[1]) * off, c[1] + d[1] * i + abs(d[0]) * off))
                lines.append(pts)
        return lines

    def road_lines(self):
        lines = []
        for r in self.roads:
            pts = list(r)
            a, b = r[0], r[1]
            d = np.sign([a[0] - b[0], a[1] - b[1]])
            ext = [a]
            for i in range(1, 20):
                off = math.sin(i * 0.5) * min(max(i - 1.5, 0) / 4.0, 1.0) * 0.8
                ext.append((a[0] + d[0] * i + abs(d[1]) * off, a[1] + d[1] * i + abs(d[0]) * off))
            end, prev = r[-1], r[-2]
            e = np.sign([end[0] - prev[0], end[1] - prev[1]])
            tail = [(end[0] + e[0] * 1.3, end[1] + e[1] * 1.3)] if end == self.gate else []
            lines.append(ext[::-1] + pts[1:] + tail)
        return lines


# ================================================================ текстуры

class Field:
    """Растр на плоскости земли: строка — fy, столбец — fx."""

    def __init__(self, lay):
        self.x0, self.y0 = -PAD_LO, -PAD_LO
        self.wc = lay.w + PAD_LO + PAD_X
        self.hc = lay.h + PAD_LO + PAD_Y
        self.W, self.H = self.wc * TEX, self.hc * TEX
        xs = (np.arange(self.W, dtype=np.float32) + 0.5) / TEX + self.x0
        ys = (np.arange(self.H, dtype=np.float32) + 0.5) / TEX + self.y0
        self.fx, self.fy = np.meshgrid(xs, ys)
        self.rng = np.random.default_rng(7)

    def noise(self, cell, stretch=(1.0, 1.0)):
        """Плавный шум -1..1 с размером пятна cell клеток."""
        w = max(2, int(self.wc / (cell * stretch[0])) + 2)
        h = max(2, int(self.hc / (cell * stretch[1])) + 2)
        small = self.rng.random((h, w)).astype(np.float32) * 2 - 1
        return np.asarray(Image.fromarray(small, "F").resize((self.W, self.H), Image.BICUBIC))

    def dist(self, lines, margin=2.5):
        out = np.full((self.H, self.W), margin, np.float32)
        for line in lines:
            for a, b in zip(line, line[1:]):
                lo_x = max(0, int((min(a[0], b[0]) - margin - self.x0) * TEX))
                hi_x = min(self.W, int((max(a[0], b[0]) + margin - self.x0) * TEX) + 1)
                lo_y = max(0, int((min(a[1], b[1]) - margin - self.y0) * TEX))
                hi_y = min(self.H, int((max(a[1], b[1]) + margin - self.y0) * TEX) + 1)
                if hi_x <= lo_x or hi_y <= lo_y:
                    continue
                px = self.fx[lo_y:hi_y, lo_x:hi_x] - a[0]
                py = self.fy[lo_y:hi_y, lo_x:hi_x] - a[1]
                bx, by = b[0] - a[0], b[1] - a[1]
                ln = bx * bx + by * by
                t = np.clip((px * bx + py * by) / ln, 0, 1) if ln > 0 else 0.0
                d = np.hypot(px - bx * t, py - by * t)
                sub = out[lo_y:hi_y, lo_x:hi_x]
                np.minimum(sub, d, out=sub)
        return out

    def at(self, arr, fx, fy):
        j = min(self.W - 1, max(0, int((fx - self.x0) * TEX)))
        i = min(self.H - 1, max(0, int((fy - self.y0) * TEX)))
        return arr[i, j]


def rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def mix(img, color, a):
    if isinstance(color, str):
        color = rgb(color)
    img += (color - img) * a[..., None]


def cobbles(fx, fy, size, rng):
    """Ячейки Вороного: (расстояние до шва, случайный тон камня)."""
    px, py = fx / size, fy / size
    ix, iy = np.floor(px).astype(np.int32), np.floor(py).astype(np.int32)
    n = 512
    jx, jy, tone = rng.random((n, n)), rng.random((n, n)), rng.random((n, n))
    f1 = np.full(fx.shape, 9.0, np.float32)
    f2 = f1.copy()
    best = np.zeros(fx.shape, np.float32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx, cy = ix + dx, iy + dy
            a, b = cy % n, cx % n
            d = np.hypot(px - (cx + 0.15 + 0.7 * jx[a, b]), py - (cy + 0.15 + 0.7 * jy[a, b]))
            closer = d < f1
            f2 = np.where(closer, f1, np.minimum(f2, d))
            best = np.where(closer, tone[a, b], best)
            f1 = np.where(closer, d, f1)
    return (f2 - f1).astype(np.float32), best.astype(np.float32)


def paint(lay, fl):
    """Возвращает словарь растров: ground, water (RGB 0..255) и поля расстояний."""
    fx, fy = fl.fx, fl.fy
    n_big, n_mid, n_small, n_fine = fl.noise(3.2), fl.noise(1.1), fl.noise(0.32), fl.noise(0.07)
    n_edge = fl.noise(0.45)
    out_d = lay.outside_dist(fx, fy)

    img = np.empty((fl.H, fl.W, 3), np.float32)
    img[:] = rgb("#668a3c")
    mix(img, "#4a7034", smooth(-0.05, 0.7, n_big))
    mix(img, "#8a9a48", smooth(0.15, 0.85, n_mid) * 0.65)
    mix(img, "#41662f", smooth(0.3, 0.8, -n_small) * 0.4)
    img *= (1.0 + 0.09 * n_fine + 0.04 * n_small)[..., None]
    # мазки травинок
    blades = fl.noise(0.035, stretch=(1.0, 4.0))
    img *= (1.0 + 0.08 * np.clip(blades * 1.6, -1, 1))[..., None]

    # клетки поля: чередование тона и тонкая сетка
    inside = (out_d <= 0.0).astype(np.float32)
    checker = ((np.floor(fx + 0.5) + np.floor(fy + 0.5)) % 2).astype(np.float32)
    img *= (1.0 + inside * (checker * 0.085 - 0.03))[..., None]
    gx = np.abs(((fx + 0.5) % 1.0) - 0.5)
    gx = 0.5 - gx
    gy = 0.5 - np.abs(((fy + 0.5) % 1.0) - 0.5)
    ex = 0.5 - np.abs(((fx + 0.0) % 1.0) - 0.5)
    ey = 0.5 - np.abs(((fy + 0.0) % 1.0) - 0.5)
    del gx, gy
    edge = np.minimum(ex, ey)  # расстояние до границы клетки
    near = smooth(0.75, 0.0, out_d)
    img *= (1.0 - 0.11 * smooth(0.045, 0.01, edge) * near)[..., None]
    # за полем темнее и глуше
    far = smooth(0.0, 1.6, out_d)
    lum = img.mean(axis=2)
    mix(img, "#3d5a34", far * 0.45)
    img += (lum[..., None] - img) * (far * 0.18)[..., None]
    del lum

    # ---------------- река
    river = lay.river_lines()
    dw = fl.dist(river) if river else np.full((fl.H, fl.W), 2.5, np.float32)
    dwn = dw + 0.06 * n_edge + 0.03 * n_small
    # ---------------- дорога
    dr = fl.dist(lay.road_lines())
    drn = dr + 0.055 * n_edge + 0.035 * n_small

    # берег: галька и мокрый песок
    mix(img, "#6d6a40", smooth(0.86, 0.66, dwn) * 0.8)
    mix(img, "#a8946a", smooth(0.70, 0.56, dwn))
    seam, tone = cobbles(fx, fy, 0.085, fl.rng)
    shore = smooth(0.68, 0.56, dwn)
    img *= (1.0 + shore * ((tone - 0.5) * 0.38 - 0.18 * smooth(0.18, 0.0, seam)))[..., None]
    mix(img, "#5c5440", smooth(0.54, 0.44, dwn))
    mix(img, "#2f4a44", smooth(0.45, 0.2, dwn))

    # обочина, полотно, колеи
    mix(img, "#8d7a45", smooth(0.62, 0.45, drn) * 0.8)
    road = np.empty_like(img)
    road[:] = rgb("#cfa96d")
    mix(road, "#b88f57", smooth(-0.2, 0.7, n_mid))
    mix(road, "#dfc088", smooth(0.1, 0.8, n_big) * 0.7)
    road *= (1.0 + 0.07 * n_fine + 0.05 * n_small)[..., None]
    rut = np.exp(-((dr + 0.025 * n_edge - 0.17) / 0.04) ** 2) * (0.7 + 0.3 * n_mid)
    mix(road, "#93693c", rut * 0.65)
    mix(road, "#dcbd84", np.exp(-((dr - 0.245) / 0.022) ** 2) * 0.5)
    mix(road, "#a47e4a", smooth(0.34, 0.45, drn))
    dots = (smooth(0.62, 0.9, fl.noise(0.05))) * smooth(0.42, 0.3, drn)
    mix(road, "#8e7550", dots * 0.7)
    mix(img, road, smooth(0.485, 0.43, drn))
    img *= (1.0 - 0.14 * np.exp(-((drn - 0.49) / 0.028) ** 2))[..., None]
    del road

    # ---------------- двор: брусчатка
    ya = lay.yard_area()
    yard_m = np.zeros((fl.H, fl.W), np.float32)
    if ya:
        dx = np.maximum(ya[0] - fx, fx - ya[1])
        dy = np.maximum(ya[2] - fy, fy - ya[3])
        yard_m = smooth(0.08, -0.08, np.maximum(dx, dy) + 0.12 * n_edge)
        seam, tone = cobbles(fx, fy, 0.19, fl.rng)
        st = np.empty_like(img)
        st[:] = rgb("#8d8a84")
        mix(st, "#a39a88", smooth(0.55, 0.9, tone))
        mix(st, "#74767e", smooth(0.45, 0.1, tone))
        st *= (1.0 + 0.07 * n_fine + (tone - 0.5) * 0.16 + 0.07 * n_mid)[..., None]
        mix(st, "#55503f", smooth(0.14, 0.02, seam))
        mix(st, "#9c855c", smooth(0.55, 0.3, drn) * 0.55)  # натоптано у ворот
        mix(img, st, yard_m)
        del st

    # ---------------- притенение у стен и ворот
    if lay.walls:
        segs = []
        cells = set(lay.walls) | {lay.gate}
        for c in lay.walls:
            segs.append([c, c])
            for d in ((1, 0), (0, 1), (-1, 0), (0, -1)):
                n = (c[0] + d[0], c[1] + d[1])
                if n in cells and n != lay.gate:
                    segs.append([c, n])
        segs += [[(lay.gate[0], lay.gate[1] + s),
                  (lay.gate[0], lay.gate[1] + s)] for s in (-0.5, 0.5)]
        dwl = fl.dist(segs, 1.0)
        img *= (1.0 - 0.38 * smooth(0.55, 0.22, dwl))[..., None]

    # ---------------- вода
    depth = smooth(0.46, 0.0, dw)
    wat = np.empty_like(img)
    wat[:] = rgb("#4fa9a3")
    mix(wat, "#2b8690", smooth(0.1, 0.55, depth))
    mix(wat, "#1d6275", smooth(0.55, 1.0, depth))
    wet = [p for line in river for p in line]
    along_y = True
    if wet:
        cells = lay.water
        along_y = len({c[0] for c in cells}) <= len({c[1] for c in cells})
    stretch = (1.0, 5.0) if along_y else (5.0, 1.0)
    flow = fl.noise(0.09, stretch=stretch)
    flow2 = fl.noise(0.2, stretch=stretch)
    wat *= (1.0 + 0.1 * flow2)[..., None]
    mix(wat, "#8fd4cc", smooth(0.42, 0.85, flow) * 0.55)
    mix(wat, "#e6fbf4", smooth(0.72, 0.95, fl.noise(0.06, stretch=stretch)) *
        smooth(-0.1, 0.5, flow2) * 0.85)
    foam = np.exp(-((dwn - 0.425) / 0.028) ** 2) * smooth(-0.5, 0.4, n_small)
    mix(wat, "#d8f2ea", foam * 0.8)

    return dict(ground=np.clip(img, 0, 255).astype(np.uint8), water=np.clip(wat, 0, 255).astype(np.uint8),
                dw=dw, dr=dr, yard=yard_m, n_big=n_big, n_mid=n_mid)


# ================================================================ земля 3D

def make_height(lay, fl, tx):
    hn = fl.noise(4.5)

    def height(fx, fy):
        dw, dr = fl.at(tx["dw"], fx, fy), fl.at(tx["dr"], fx, fy)
        z = -0.24 * float(smooth(0.62, 0.3, dw))
        out = float(lay.outside_dist(np.float32(fx), np.float32(fy)))
        back = -(fx + fy - (lay.w + lay.h) * 0.5)  # >0 — дальняя от камеры сторона
        start = 3.0 if back > 0 else 5.5
        amp = 0.34 if back > 0 else 0.09
        k = float(smooth(start, start + 5.0, out))
        if k > 0:
            k *= float(smooth(0.9, 2.4, dw)) * float(smooth(0.7, 2.0, dr))
            z += k * amp * max(0.0, out - start) ** 0.75 * (1.0 + 0.9 * float(fl.at(hn, fx, fy)))
        return z

    return height


def image_material(name, arr, rough=0.9, spec=0.08):
    path = os.path.join(tempfile.mkdtemp(prefix="lf_tex_"), name + ".png")
    Image.fromarray(arr, "RGB").save(path, compress_level=1)
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Specular IOR Level"].default_value = spec
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path)
    tex.extension = "EXTEND"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def ground_mesh(fl, material, height, step, name):
    nx, ny = fl.wc * step + 1, fl.hc * step + 1
    verts, uvs = [], []
    for i in range(ny):
        fy = fl.y0 + i / step
        for j in range(nx):
            fx = fl.x0 + j / step
            verts.append(kit.W(fx, fy, height(fx, fy)))
            uvs.append((j / (nx - 1), 1.0 - i / (ny - 1)))
    faces = []
    for i in range(ny - 1):
        for j in range(nx - 1):
            a = i * nx + j
            faces.append([a, a + nx, a + nx + 1, a + 1])
    ob = kit.mesh_object(verts, faces, material, smooth=False, name=name)
    ob.data.shade_smooth()
    layer = ob.data.uv_layers.new()
    flat = [c for f in faces for v in f for c in uvs[v]]
    layer.data.foreach_set("uv", flat)
    return ob


# ================================================================ растения и камни

def prototype(name, build):
    """Коллекция-образец; расставляется экземплярами через place()."""
    col = bpy.data.collections.new(name)
    tmp = kit.empty("tmp_" + name)
    build(tmp)
    for ob in kit.descendants(tmp)[1:]:
        bpy.context.scene.collection.objects.unlink(ob)
        col.objects.link(ob)
        if ob.parent == tmp:
            ob.parent = None
    bpy.data.objects.remove(tmp)
    return col


def place(col, fx, fy, z=0.0, scale=1.0, angle=0.0, squash=1.0):
    e = kit.empty("inst", loc=kit.W(fx, fy, z), rot=(0, 0, angle))
    e.instance_type = "COLLECTION"
    e.instance_collection = col
    e.scale = (scale, scale, scale * squash)
    return e


def jag(ob, amount, seed):
    rng = random.Random(seed)
    for v in ob.data.vertices:
        v.co *= 1.0 + rng.uniform(-amount, amount)
    return ob


def make_plants():
    trunk = kit.mat("#5c4027", "wood", grad=False)
    greens = [kit.mat(c, "cloth", grad=False) for c in ("#3f6b36", "#2f5a38", "#4f7a34", "#6a8a35", "#8a8f38")]
    rocks = [kit.mat(c, "stone", grad=False) for c in ("#8c8f94", "#9a958a", "#767d8a")]

    def pine(mat, seed):
        def build(p):
            kit.cyl(0.07, 0.35, (0, 0, 0.17), trunk, p, seg=7)
            for k, (r, z, h) in enumerate(((0.42, 0.48, 0.5), (0.33, 0.77, 0.46), (0.23, 1.04, 0.42))):
                jag(kit.cone(r, 0.015, h, (0, 0, z), mat, p, rot=(0, 0, k * 0.5), seg=11, bevel=0), 0.13, seed + k)
        return build

    def leafy(mat, seed):
        def build(p):
            rng = random.Random(seed)
            kit.cone(0.08, 0.05, 0.42, (0, 0, 0.2), trunk, p, seg=7)
            jag(kit.sphere(0.31, (0, 0, 0.66), mat, p, sub=3), 0.09, seed)
            for k in range(6):
                a = k * 1.05 + rng.random()
                jag(kit.sphere(rng.uniform(0.16, 0.22), (0.23 * math.cos(a), 0.23 * math.sin(a),
                               rng.uniform(0.55, 0.82)), mat, p, sub=3), 0.1, seed + k)
            jag(kit.sphere(0.21, (0.02, 0, 0.93), mat, p, sub=3), 0.1, seed + 9)
        return build

    def rock(mat, seed):
        def build(p):
            jag(kit.sphere(0.2, (0, 0, 0.06), mat, p, scale=(1.2, 0.95, 0.75), sub=2), 0.28, seed)
            jag(kit.sphere(0.11, (0.21, 0.07, 0.03), mat, p, scale=(1, 1, 0.8), sub=1), 0.25, seed + 1)
        return build

    def bush(mat, seed):
        def build(p):
            for k, (x, y, r) in enumerate(((0, 0, 0.14), (0.12, 0.05, 0.1), (-0.09, 0.08, 0.09), (0.02, -0.11, 0.09))):
                jag(kit.sphere(r, (x, y, r * 0.65), mat, p, sub=3), 0.14, seed + k)
        return build

    def tuft(mat, seed):
        def build(p):
            rng = random.Random(seed)
            for k in range(7):
                a, r = k * 0.9, rng.uniform(0.0, 0.05)
                base = (r * math.cos(a), r * math.sin(a), 0)
                tip = (base[0] * 2.2, base[1] * 2.2, rng.uniform(0.05, 0.1))
                kit.tube([base, tip], [0.012, 0.001], mat, p, seg=4)
        return build

    blade = kit.mat("#8aa548", "flat", grad=False)
    blade_d = kit.mat("#58803a", "flat", grad=False)
    return dict(
        pine=[prototype("pine%d" % i, pine(greens[i % 2], 10 + i)) for i in range(3)],
        leafy=[prototype("leafy%d" % i, leafy(greens[2 + i], 30 + i)) for i in range(3)],
        rock=[prototype("rock%d" % i, rock(rocks[i], 50 + i)) for i in range(3)],
        bush=[prototype("bush%d" % i, bush(greens[(i * 2) % 4], 70 + i)) for i in range(2)],
        tuft=[prototype("tuft%d" % i, tuft(blade if i else blade_d, 90 + i)) for i in range(2)],
        flower=[prototype("flower%d" % i, lambda p, c=c: [kit.sphere(0.022, (x, y, 0.035), kit.mat(c, "flat", grad=False), p, sub=1)
                                                          for x, y in ((0, 0), (0.09, 0.04), (0.03, -0.08))])
                for i, c in enumerate(("#f1e7c4", "#e8c14d"))],
        pebble=[prototype("pebble%d" % i, lambda p, i=i: jag(kit.sphere(0.04, (0, 0, 0.008), rocks[i], p,
                          scale=(1.2, 1, 0.6), sub=1), 0.3, i)) for i in range(3)],
    )


def scatter(lay, fl, tx, height, pl):
    rng = random.Random(11)
    ya = lay.yard_area()
    cx, cy = (lay.w - 1) / 2.0, (lay.h - 1) / 2.0

    def in_yard(x, y, m):
        return ya and ya[0] - m < x < ya[1] + m and ya[2] - m < y < ya[3] + m

    # лес, камни, кусты за полем
    step = 0.62
    y = fl.y0 + 0.3
    while y < fl.y0 + fl.hc - 0.3:
        x = fl.x0 + 0.3
        while x < fl.x0 + fl.wc - 0.3:
            px, py = x + rng.uniform(-0.28, 0.28), y + rng.uniform(-0.28, 0.28)
            x += step
            out = float(lay.outside_dist(np.float32(px), np.float32(py)))
            dw, dr = fl.at(tx["dw"], px, py), fl.at(tx["dr"], px, py)
            if out < 0.3 or dw < 0.68 or dr < 0.62 or in_yard(px, py, 0.35):
                continue
            front = (px - cx) + (py - cy) > 2.0 and (px > lay.w - 0.5 or py > lay.h - 0.5)
            keep = 2.3 if front else 1.1
            clump = float(fl.at(tx["n_mid"], px, py)) * 0.55 + float(fl.at(tx["n_big"], px, py)) * 0.7
            z = height(px, py) - 0.02
            roll = rng.random()
            forest = min(1.0, max(0.0, (out - keep) / 3.2))
            if out > keep and dr > 1.05 and dw > 0.95 and roll < forest * (0.66 + clump * 0.75):
                kind = "pine" if clump + rng.uniform(-0.3, 0.3) > -0.05 else "leafy"
                size = rng.uniform(0.72, 1.12) * (0.78 if front and out < 4.5 else 1.0)
                place(rng.choice(pl[kind]), px, py, z, size, rng.uniform(0, 6.3), rng.uniform(0.9, 1.15))
            elif roll > 0.955:
                place(rng.choice(pl["rock"]), px, py, z, rng.uniform(0.55, 1.35), rng.uniform(0, 6.3))
            elif roll > 0.875:
                place(rng.choice(pl["bush"]), px, py, z, rng.uniform(0.6, 1.15), rng.uniform(0, 6.3))
            elif roll > 0.8:
                place(rng.choice(pl["flower"]), px, py, z, 1.0, rng.uniform(0, 6.3))
            elif roll > 0.52:
                place(rng.choice(pl["tuft"]), px, py, z, rng.uniform(0.9, 1.6), rng.uniform(0, 6.3))
        y += step
    # редкие пучки у краёв клеток поля
    for gx in range(lay.w):
        for gy in range(lay.h):
            c = (gx, gy)
            if c in lay.road_cells or c in lay.water or c in lay.walls or in_yard(gx, gy, 0):
                continue
            for _ in range(rng.choice((0, 0, 1, 1, 2))):
                px = gx + rng.choice((-1, 1)) * rng.uniform(0.3, 0.46)
                py = gy + rng.uniform(-0.45, 0.45)
                if fl.at(tx["dr"], px, py) > 0.56 and fl.at(tx["dw"], px, py) > 0.66:
                    place(rng.choice(pl["tuft"]), px, py, 0, rng.uniform(0.7, 1.05), rng.uniform(0, 6.3))
    # камешки по обочинам и берегам
    for lines, lo, hi, chance, sc in ((lay.road_lines(), 0.47, 0.6, 0.6, 0.9),
                                      (lay.river_lines(), 0.52, 0.68, 0.7, 1.3)):
        for line in lines:
            for a, b in zip(line, line[1:]):
                ln = math.hypot(b[0] - a[0], b[1] - a[1])
                if ln == 0:
                    continue
                nx, ny = -(b[1] - a[1]) / ln, (b[0] - a[0]) / ln
                for i in range(int(ln * 7)):
                    if rng.random() > chance * 0.6:
                        continue
                    t = (i + rng.random()) / (ln * 7)
                    off = rng.choice((-1, 1)) * rng.uniform(lo, hi)
                    px, py = a[0] + (b[0] - a[0]) * t + nx * off, a[1] + (b[1] - a[1]) * t + ny * off
                    if fl.at(tx["dr"], px, py) > 0.45 and fl.at(tx["dw"], px, py) > 0.48 and not in_yard(px, py, 0):
                        place(rng.choice(pl["pebble"]), px, py, height(px, py),
                              sc * rng.choice((0.5, 0.7, 0.8, 1.0, 1.5)), rng.uniform(0, 6.3))


# ================================================================ мосты и двор

def bridge(cell, along):
    rng = random.Random(cell[0] * 31 + cell[1])
    woods = [kit.mat(c, "wood", grad=False) for c in ("#a0744a", "#8a5f3a", "#b28658")]
    dark = kit.mat(PAL["wood_dark"], "wood", grad=False)
    stone = kit.mat("#878a92", "stone", grad=False)
    g = kit.empty("bridge", loc=kit.W(cell[0], cell[1], 0),
                  rot=(0, 0, 0.0 if along == (1, 0) else D(-90)))
    for i in range(10):
        x = -0.63 + i * 0.14
        kit.box((0.128, 0.98 + rng.uniform(-0.03, 0.03), 0.05), (x, rng.uniform(-0.012, 0.012), 0.035),
                rng.choice(woods), g, rot=(0, 0, D(rng.uniform(-1.5, 1.5))), bevel=0.012)
    for s in (1, -1):
        kit.box((1.36, 0.08, 0.1), (0, s * 0.42, -0.025), dark, g)
        for x in (-0.6, -0.2, 0.2, 0.6):
            kit.box((0.075, 0.075, 0.25), (x, s * 0.47, 0.15), dark, g, bevel=0.018)
            kit.sphere(0.045, (x, s * 0.47, 0.29), woods[2], g, sub=2)
        kit.box((1.24, 0.05, 0.05), (0, s * 0.47, 0.235), woods[2], g, bevel=0.015)
        kit.box((1.22, 0.035, 0.035), (0, s * 0.47, 0.14), woods[0], g)
        for x in (-0.68, 0.68):
            kit.box((0.2, 0.17, 0.16), (x, s * 0.5, 0.0), stone, g, rot=(0, 0, D(rng.uniform(-9, 9))), bevel=0.05)
    for x in (-0.3, 0.3):
        kit.cyl(0.055, 0.34, (x, -0.38, -0.14), dark, g, seg=8)
        kit.cyl(0.055, 0.34, (x, 0.38, -0.14), dark, g, seg=8)


def crate(p, loc, size, angle):
    body = kit.mat("#a9783f", "wood")
    rim = kit.mat("#6e4a28", "wood")
    g = kit.empty("crate", p, loc, (0, 0, angle))
    s = size
    kit.box((s, s, s), (0, 0, s / 2), body, g, bevel=0.012)
    for x in (-1, 1):
        for y in (-1, 1):
            kit.box((s * 0.14, s * 0.14, s * 1.04), (x * s * 0.46, y * s * 0.46, s / 2), rim, g, bevel=0.006)
        kit.box((s * 0.14, s * 1.04, s * 0.1), (x * s * 0.46, 0, s * 0.98), rim, g, bevel=0.006)
        kit.box((s * 1.04, s * 0.14, s * 0.1), (0, x * s * 0.46, s * 0.98), rim, g, bevel=0.006)
    kit.box((s * 0.1, s * 1.2, s * 0.1), (s * 0.5, 0, s * 0.5), rim, g, rot=(D(45), 0, 0), bevel=0.004)


def barrel(p, loc, s=1.0):
    wood = kit.mat("#8f5d33", "wood")
    iron = kit.mat(PAL["iron"], "iron")
    g = kit.empty("barrel", p, loc)
    g.scale = (s, s, s)
    kit.lathe([(0.085, 0), (0.11, 0.07), (0.115, 0.13), (0.105, 0.2), (0.085, 0.25), (0, 0.25)],
              material=wood, parent=g, seg=14, smooth=False)
    for z, r in ((0.05, 0.105), (0.2, 0.108)):
        kit.lathe([(r, z - 0.012), (r + 0.006, z), (r, z + 0.012)], material=iron, parent=g, seg=14)


def tent(p, loc, color, angle, s=1.0):
    cloth = kit.mat(color, "cloth")
    trim = kit.mat(PAL["white"], "cloth")
    dark = kit.mat("#2a2420", "flat")
    pole = kit.mat(PAL["wood_dark"], "wood")
    g = kit.empty("tent", p, loc, (0, 0, angle))
    g.scale = (s, s, s)
    half, top, length = 0.44, 0.58, 0.82
    for i in range(6):  # полосатые скаты
        x0, x1 = -length / 2 + i * length / 6, -length / 2 + (i + 1) * length / 6
        m = cloth if i % 2 == 0 else trim
        for side in (1, -1):
            grid = [[(x0, 0, top), (x1, 0, top)], [(x0, side * half * 0.55, top * 0.42), (x1, side * half * 0.55, top * 0.42)],
                    [(x0, side * half, 0.02), (x1, side * half, 0.02)]]
            kit.sheet(grid, m, g, thickness=0.018)
    for e in (1, -1):
        x = e * length / 2 * 0.96
        kit.extrude([(-half * 0.96, 0.02), (0, top - 0.02), (half * 0.96, 0.02)], 0.015, (x, 0, 0), cloth, g)
    kit.extrude([(-0.13, 0.02), (0, top * 0.66), (0.13, 0.02)], 0.01, (length / 2 * 0.99, 0, 0), dark, g)
    for e in (1, -1):
        kit.cyl(0.018, top + 0.12, (e * length / 2, 0, (top + 0.12) / 2), pole, g, seg=8)
    kit.extrude([(0.0, top + 0.12), (0.2, top + 0.07), (0.0, top + 0.01)], 0.008, (length / 2, 0, 0),
                kit.mat(PAL["gold"], "cloth"), g, plane="xz")


def campfire(p, loc):
    g = kit.empty("fire", p, loc)
    stone = kit.mat("#7c7f87", "stone")
    for i in range(8):
        a = i * math.pi / 4
        kit.sphere(0.04, (0.11 * math.cos(a), 0.11 * math.sin(a), 0.02), stone, g, sub=1)
    for a in (0.3, 1.9, 3.5):
        kit.capsule((0.09 * math.cos(a), 0.09 * math.sin(a), 0.02), (-0.04 * math.cos(a), -0.04 * math.sin(a), 0.08),
                    0.018, 0.018, kit.mat(PAL["wood_dark"], "wood"), g)
    m = kit.mat("#ff9a2e", "flat", grad=False, name="flame")
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Emission Color"].default_value = (*kit.srgb("#ff8a1e"), 1)
    b.inputs["Emission Strength"].default_value = 3.0
    for x, y, r, h in ((0, 0, 0.055, 0.19), (0.04, 0.02, 0.032, 0.11), (-0.035, -0.02, 0.03, 0.12)):
        kit.cone(r, 0, h, (x, y, 0.03 + h / 2), m, g, seg=8)


def camp(lay):
    """Лагерь за стеной: палатки снаружи поля, припасы вдоль двора."""
    ya = lay.yard_area()
    if not ya or lay.yard[0] != 0:
        return
    rng = random.Random(3)
    gy = lay.gate[1]
    root = kit.empty("camp")

    def at(x, y):
        return kit.W(x, y, 0.0)

    ys = [y for y in (ya[2] + 1.1, ya[2] + 2.9, ya[3] - 3.0, ya[3] - 1.1) if abs(y - gy) > 1.0]
    for i, y in enumerate(ys):
        tent(root, at(-1.55 - 0.15 * (i % 2), y), PAL["blue"] if i % 2 == 0 else "#b0503c",
             D(rng.uniform(-14, 14)), 1.0)
    for y in (ya[2] + 0.45, ya[2] + 2.0, ya[3] - 2.0, ya[3] - 0.45):
        x = rng.uniform(-0.32, -0.18)
        if abs(y - gy) < 0.9:
            continue
        crate(root, at(x, y), 0.24, rng.uniform(0, 1.5))
        if rng.random() < 0.7:
            barrel(root, at(x - 0.1, y + 0.3))
        else:
            crate(root, at(x - 0.02, y + 0.27), 0.17, rng.uniform(0, 1.5))
    campfire(root, at(-0.95, gy - 1.55))
    campfire(root, at(-0.95, gy + 1.75))
    barrel(root, at(-1.1, gy + 0.85))
    barrel(root, at(-0.92, gy + 0.98), 0.85)
    for i in range(int((ya[3] - ya[2]) / 0.2)):  # частокол на краю двора
        y = ya[2] + 0.1 + i * 0.2
        if abs(y - gy) < 0.65:
            continue
        h = rng.uniform(0.34, 0.42)
        wood = kit.mat("#7a5434", "wood")
        kit.cyl(0.075, h, at(ya[0] - 0.05, y) + V((0, 0, h / 2)), wood, root, seg=8)
        kit.cone(0.075, 0.0, 0.12, at(ya[0] - 0.05, y) + V((0, 0, h + 0.06)), wood, root, seg=8)


# ================================================================ стены и ворота

def stone_mats():
    return [kit.mat(c, "stone") for c in ("#9aa0ae", "#8b92a2", "#a8a7a4", "#7f8798")]


def course(p, z, h, half_x, half_y, along, rng, shift=0.0, block=0.333):
    """Ряд кладки длиной 2*half вдоль оси along; торцы ровно по границе."""
    mats = stone_mats()
    half = half_x if along == "x" else half_y
    cuts = [-half]
    c = -half + (block * shift if shift else block)
    while c < half - 0.02:
        cuts.append(c)
        c += block
    cuts.append(half)
    for a, b in zip(cuts, cuts[1:]):
        mid, ln = (a + b) / 2, (b - a) - 0.012
        jit = rng.uniform(-0.008, 0.008)
        size = (ln, 2 * half_y + jit, h - 0.012) if along == "x" else (2 * half_x + jit, ln, h - 0.012)
        loc = (mid, 0, z) if along == "x" else (0, mid, z)
        kit.box(size, loc, rng.choice(mats), p, bevel=0.022)


def wall(parent, axis, seed=2):
    """Сегмент стены длиной в клетку вдоль axis ('x' или 'y' поля)."""
    rng = random.Random(seed)
    half_t = 0.21
    hx, hy = (0.5, half_t) if axis == "x" else (half_t, 0.5)
    core = kit.mat("#545a68", "stone")
    kit.box((2 * hx - (0.035 if axis == "x" else 0.05), 2 * hy - (0.05 if axis == "x" else 0.035), WALL_H - 0.03),
            (0, 0, (WALL_H - 0.03) / 2), core, parent, bevel=0)
    plinth = (hx + (0 if axis == "x" else 0.04), hy + (0.04 if axis == "x" else 0))
    course(parent, 0.055, 0.11, plinth[0], plinth[1], axis, rng, 0.5)
    for i in range(3):
        course(parent, 0.11 + 0.117 * i + 0.058, 0.117, hx, hy, axis, rng, 0.5 if i % 2 else 0.0)
    cap = (hx + (0 if axis == "x" else 0.035), hy + (0.035 if axis == "x" else 0))
    course(parent, WALL_H + 0.025, 0.05, cap[0], cap[1], axis, rng, 0.0, 0.5)
    mats = stone_mats()
    for t in (-0.25, 0.25):
        for s in (1, -1):
            loc = (t, s * 0.175) if axis == "x" else (s * 0.175, t)
            size = (0.24, 0.12, 0.15) if axis == "x" else (0.12, 0.24, 0.15)
            kit.box(size, (loc[0], loc[1], WALL_H + 0.12), rng.choice(mats), parent, bevel=0.025)


def banner(p, loc, rot):
    g = kit.empty("banner", p, loc, rot)
    gold = kit.mat(PAL["gold"], "gold")
    kit.cyl(0.015, 0.23, (0, 0, 0), gold, g, rot=(D(90), 0, 0))
    kit.extrude([(-0.09, 0.0), (0.09, 0.0), (0.09, -0.38), (0, -0.31), (-0.09, -0.38)], 0.016,
                (0, 0, 0), kit.mat(PAL["blue"], "cloth"), g)
    kit.extrude([(0, -0.07), (0.05, -0.15), (0, -0.23), (-0.05, -0.15)], 0.012, (0.012, 0, 0), gold, g)


def gate_post(parent):
    """Башенка ворот: высота 1.22, подошва 0.42 x 0.34."""
    rng = random.Random(5)
    mats = stone_mats()
    core = kit.mat("#545a68", "stone")
    kit.box((0.38, 0.3, 1.0), (0, 0, 0.5), core, parent, bevel=0)
    course(parent, 0.065, 0.13, 0.25, 0.2, "x", rng, 0.5, 0.25)
    for i in range(6):
        course(parent, 0.13 + i * 0.14 + 0.07, 0.14, 0.215, 0.17, "x", rng, 0.5 if i % 2 else 0.0, 0.215)
    kit.box((0.54, 0.44, 0.07), (0, 0, 1.005), mats[2], parent, bevel=0.022)
    for x in (-1, 1):
        for y in (-1, 1):
            kit.box((0.15, 0.12, 0.15), (x * 0.19, y * 0.155, 1.11), rng.choice(mats), parent, bevel=0.025)
    roof = kit.mat(PAL["blue"], "matte")
    kit.cone(0.2, 0.0, 0.3, (0, 0, 1.22), roof, parent, rot=(0, 0, D(45)), seg=4)
    kit.sphere(0.035, (0, 0, 1.39), kit.mat(PAL["gold"], "gold"), parent)
    banner(parent, (0.245, 0, 0.9), (0, 0, 0))
    dark = kit.mat(PAL["black"], "flat")
    kit.box((0.02, 0.05, 0.16), (0.02, 0.0, 0.9), dark, parent, rot=(0, 0, D(90)))
    kit.box((0.05, 0.02, 0.16), (0.02, -0.172, 0.62), dark, parent)


def gate_span(parent, state):
    """Арка и решётка в плоскости x=0, пролёт вдоль y. state 0..3."""
    rng = random.Random(8)
    mats = stone_mats()
    iron = kit.mat("#3c3f4a", "iron")
    rust = kit.mat("#6a4634", "iron")
    wood = kit.mat(PAL["wood"], "wood")
    dark = kit.mat("#121015", "flat", grad=False)
    half, spring, rise, top = 0.36, 0.58, 0.2, 0.94
    # клинья арки и кладка над ней
    n = 7
    for i in range(n):
        if state == 3 and i in (2, 3, 4):
            continue
        a0, a1 = math.pi * i / n + 0.012, math.pi * (i + 1) / n - 0.012
        pts = [(math.cos(a) * r, spring + math.sin(a) * r * k) for a, r, k in
               ((a0, half, rise / half), (a1, half, rise / half), (a1, half + 0.13, 0.78), (a0, half + 0.13, 0.78))]
        drop = -0.07 if state >= 2 and i == 4 else 0.0
        kit.extrude([(u, v + drop) for u, v in pts], 0.34, (0, 0, 0), mats[i % 2 * 2], parent, bevel=0.012)
    gone = {0: (), 1: (), 2: (4,), 3: (1, 2, 3, 4)}[state]
    for i in range(6):
        if i in gone:
            continue
        y = -0.415 + i * 0.166
        kit.box((0.31, 0.155, 0.13), (0, y, 0.955), rng.choice(mats), parent,
                rot=(D(rng.uniform(-12, 12) if state >= 2 and i in (0, 3, 5) else 0), 0, 0), bevel=0.022)
    kit.box((0.36, 1.0 if state < 2 else 0.34, 0.045), (0, 0 if state < 2 else -0.33, 1.04), mats[2], parent)
    for i, y in enumerate((-0.33, 0.0, 0.33)):
        if state < 2 or i == 0:
            kit.box((0.11, 0.17, 0.11), (0.1, y, 1.11), rng.choice(mats), parent, bevel=0.022)
    if state < 3:
        kit.box((0.04, 0.12, 0.14), (0.175, 0, 0.9), kit.mat(PAL["gold"], "gold"), parent, rot=(D(45), 0, 0))
    # тёмный проём за решёткой
    if state < 3:
        opening = [(-half, 0.0), (half, 0.0)] + [(math.cos(math.pi * i / 8) * half,
                   spring + math.sin(math.pi * i / 8) * rise) for i in range(9)]
        kit.extrude(opening, 0.01, (-0.1, 0, 0), dark, parent, bevel=0)
    # решётка
    broken = {0: {}, 1: {2: 0.0}, 2: {2: 0.34, 3: 0.24, 4: 0.3}, 3: {0: 0.3, 1: 0.16, 2: 0.1, 3: 0.13, 4: 0.22}}[state]
    for i in range(5):
        y = -0.26 + i * 0.13
        roof = spring + rise * math.sqrt(max(0.0, 1 - (y / half) ** 2))
        if i not in broken:
            kit.capsule((0.04, y, 0.08), (0.04, y, roof), 0.022, 0.022, iron, parent)
            kit.cone(0.03, 0.0, 0.08, (0.04, y, 0.045), iron, parent, rot=(D(180), 0, 0), seg=6)
        elif state == 1:  # погнутый прут
            kit.tube([(0.04, y, roof), (0.07, y + 0.02, 0.45), (0.13, y + 0.055, 0.3), (0.05, y, 0.06)],
                     0.022, rust, parent)
        else:
            z = broken[i]
            kit.capsule((0.04, y, 0.02), (0.04 + rng.uniform(-0.03, 0.08), y + rng.uniform(-0.06, 0.06), z),
                        0.024, 0.012, rust, parent)
            if state == 2:
                kit.capsule((0.04, y, roof), (0.07, y, roof - 0.14), 0.022, 0.012, iron, parent)
    for k, z in enumerate((0.24, 0.47)):
        if state >= 2 and k == 0:
            kit.capsule((0.05, -0.34, z), (0.09, -0.12, z - 0.1), 0.024, 0.016, rust, parent)
        elif state == 3:
            kit.capsule((0.05, -0.34, z), (0.11, -0.2, z - 0.16), 0.024, 0.016, rust, parent)
        else:
            kit.box((0.035, 2 * half, 0.042), (0.055, 0, z), iron, parent)
    # трещины и обломки
    cracks = [[(-0.33, 0.99), (-0.29, 0.92), (-0.33, 0.87), (-0.29, 0.8)],
              [(0.28, 0.98), (0.22, 0.91), (0.27, 0.86), (0.2, 0.79)],
              [(0.05, 1.0), (0.09, 0.92), (0.03, 0.87), (0.07, 0.81)]]
    for line in cracks[:state if state < 3 else 0]:
        kit.tube([(0.175, y, z) for y, z in line], [0.012, 0.016, 0.012, 0.004], dark, parent, seg=4)
    for _ in range((0, 2, 8, 20)[state]):
        r = rng.uniform(0.035, 0.085)
        jag(kit.sphere(r, (rng.uniform(0.05, 0.36), rng.uniform(-0.36, 0.36), r * 0.6), rng.choice(mats), parent,
                       scale=(1.1, 1, 0.75), sub=1), 0.25, rng.randrange(999))
    if state >= 2:
        for i in range(state):
            a = (rng.uniform(0.12, 0.3), rng.uniform(-0.3, 0.1), 0.03)
            kit.capsule(a, (a[0] + rng.uniform(-0.1, 0.1), a[1] + 0.3, 0.07), 0.022, 0.018, wood, parent)


# Локальные модели выше заданы в осях поля: x -> +X мира, y -> -Y мира.
# Для симметричных частей это не важно; сегмент 'y' и пролёт идут вдоль мира Y.

WALL_PARTS = {
    "wall_x": lambda p: wall(p, "x"),
    "wall_y": lambda p: wall(p, "y"),
    "gate_post": gate_post,
    "gate_0": lambda p: gate_span(p, 0),
    "gate_1": lambda p: gate_span(p, 1),
    "gate_2": lambda p: gate_span(p, 2),
    "gate_3": lambda p: gate_span(p, 3),
}


def render_walls(draft=False, only=None):
    frame, anchor = (260, 300), (130, 210)
    start = time.time()
    for name, build in WALL_PARTS.items():
        if only and name not in only:
            continue
        kit.init(samples=12 if draft else 48)
        g = kit.empty("g")
        build(g)
        kit.frame(*frame, anchor)
        img = kit.grade(kit.render(), saturation=1.05, gain=1.03)
        sheet, meta = kit.pack_sheet([[img]], anchor)
        kit.save_png(sheet, "walls/%s.png" % name)
        kit.atlas_put("walls/%s" % name, meta)
    print("стены: %.0f с" % (time.time() - start))


# ================================================================ карта

def shadow_walls(lay):
    """Тень стен и ворот: тонкие невидимые камере пластины по осям стен.
    Объёмные модели дали бы под собой чёрную землю."""
    cells = set(lay.walls)
    mat = kit.mat("#808080", "flat")
    casters = []

    def slab(fx, fy, size, z):
        casters.append(kit.box(size, kit.W(fx, fy, z), mat, bevel=0))

    for x, y in lay.walls:
        along_x = ((x - 1, y) in cells or (x + 1, y) in cells) and \
            not ((x, y - 1) in cells or (x, y + 1) in cells)
        h = WALL_H + 0.16
        slab(x, y, (1.0, 0.02, h) if along_x else (0.02, 1.0, h), h / 2)
    gx, gy = lay.gate
    for s in (-0.5, 0.5):
        slab(gx, gy + s, (0.3, 0.02, 1.2), 0.6)
        slab(gx, gy + s, (0.02, 0.26, 1.2), 0.6)
    slab(gx, gy, (0.02, 0.72, 0.34), 0.91)
    for ob in casters:
        ob.visible_camera = False


def vignette(img, lay, anchor):
    a = np.asarray(img.convert("RGB")).astype(np.float32)
    h, w = a.shape[:2]
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    # центр поля на картинке
    fcx, fcy = (lay.w - 1) / 2.0, (lay.h - 1) / 2.0
    cx = anchor[0] + (fcx - fcy) * 46 * MAP_SCALE
    cy = anchor[1] + (fcx + fcy) * 23 * MAP_SCALE
    r = np.hypot((xs - cx) / (w * 0.5), (ys - cy) / (h * 0.55))
    k = smooth(0.62, 1.3, r)
    a *= (1.0 - 0.5 * k)[..., None]
    a += (np.array([20, 30, 44], np.float32) - a) * (k * 0.16)[..., None]
    return Image.fromarray(np.clip(a + 0.5, 0, 255).astype(np.uint8), "RGB")


def render_map(mission, draft=False):
    with open(os.path.join(kit.ROOT, "data", "balance.json"), encoding="utf-8") as f:
        lay = Layout(json.load(f)["missions"][mission]["map"])
    start = time.time()
    k = 0.5 if draft else 1.0
    kit.init(samples=8 if draft else 32, sun=3.5, fill=0.7, rim=0.7, world=0.6)
    sc = bpy.context.scene
    sc.render.use_persistent_data = False
    fl = Field(lay)
    tx = paint(lay, fl)
    print("текстуры %.0f с" % (time.time() - start), flush=True)
    height = make_height(lay, fl, tx)
    ground_mesh(fl, image_material("ground", tx["ground"]), height, 8, "ground")
    ground_mesh(fl, image_material("water", tx["water"], rough=0.28, spec=0.35), lambda x, y: -0.095, 1, "water")
    scatter(lay, fl, tx, height, make_plants())
    for cell, along in lay.bridges.items():
        bridge(cell, along)
    camp(lay)
    for x, y in lay.shortcut:  # тропа из плоских камней
        rng = random.Random(x * 7 + y)
        for i in range(5):
            jag(kit.sphere(rng.uniform(0.09, 0.13), kit.W(x + rng.uniform(-0.25, 0.25), y - 0.4 + 0.2 * i, 0.0),
                           kit.mat("#b7ab8c", "stone", grad=False), scale=(1.1, 1, 0.18), sub=2), 0.15, i)
    shadow_walls(lay)
    ax = round(SIZE[0] / 2 - ((lay.w - 1) - (lay.h - 1)) / 2.0 * 46 * MAP_SCALE)
    ay = round(SIZE[1] / 2 + 14 * MAP_SCALE - ((lay.w - 1) + (lay.h - 1)) / 2.0 * 23 * MAP_SCALE)
    anchor = (int(ax * k), int(ay * k))
    kit.frame(int(SIZE[0] * k), int(SIZE[1] * k), anchor, ppu=MAP_PPU * k)
    sc.render.film_transparent = False
    print("сцена %.0f с" % (time.time() - start), flush=True)
    img = kit.grade(kit.render(), saturation=1.0, gain=1.04)
    if draft:
        img = img.resize(SIZE, Image.LANCZOS)
    img = vignette(img, lay, (ax, ay))
    path = os.path.join(kit.ASSETS, "maps", mission + ".webp")
    if draft:
        path = "/tmp/art_preview/%s_draft.webp" % mission
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, quality=88, method=5)
    if not draft:
        kit.atlas_put("maps/" + mission, {"file": "maps/%s.webp" % mission, "size": list(SIZE),
                                          "anchor": [ax, ay], "scale": round(1.0 / MAP_SCALE, 6)})
    print("карта %s: %.0f с -> %s" % (mission, time.time() - start, path))


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    draft = "--draft" in sys.argv
    if "--map" not in sys.argv:
        render_walls(draft)
    if "--walls" not in sys.argv:
        for name in args or ["bridges_south"]:
            render_map(name, draft)
