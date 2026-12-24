"""Значки предметов, способностей и ресурсов. Запуск:
    python art/icons.py [--draft] [имя ...]
assets/icons/<имя>.png — 160x160, прозрачный фон; в atlas.json ключ icons/<имя>,
anchor — центр кадра. Большинство значков моделируется в осях экрана (x вправо,
y вверх, z к зрителю), свет общий с фигурами. --draft пишет в /tmp/art_preview/icons/.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
import maps  # noqa: E402
import bpy  # noqa: E402
from PIL import Image, ImageFilter  # noqa: E402
from kit import PAL  # noqa: E402

D = math.radians
OUT = 160
FIT = 146  # наибольшая сторона рисунка внутри кадра


# ---------------------------------------------------------------- помощники

def M(color, kind="matte"):
    return kit.mat(color, kind, grad=False)


def E(color, strength=1.6):
    """Светящийся материал."""
    m = kit.mat(color, "flat", grad=False, name="glow%s%s" % (color, strength))
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Emission Color"].default_value = (*kit.srgb(color), 1)
    b.inputs["Emission Strength"].default_value = strength
    return m


def shape(p, points, thick, z, material, bevel=0.03, loc=(0, 0), rot=0.0):
    """Плоский контур лицом к зрителю."""
    return kit.extrude(points, thick, (loc[0], loc[1], z), material, p, rot=(0, 0, rot), bevel=bevel, plane="xy")


def rod(p, a, b, r, material, r1=None):
    return kit.capsule(a, b, r, r if r1 is None else r1, material, p)


def path(p, points, radius, material, seg=10):
    ob = kit.tube(points, radius, material, p, seg=seg)
    ob.data.bevel_resolution = 4
    return ob


def arc(cx, cy, rx, ry, a0, a1, n=24, z=0.0):
    return [(cx + rx * math.cos(a0 + (a1 - a0) * i / n), cy + ry * math.sin(a0 + (a1 - a0) * i / n), z)
            for i in range(n + 1)]


def group(p, loc=(0, 0, 0), rot=(0, 0, 0), s=1.0):
    g = kit.empty("g", p, loc, rot)
    g.scale = (s, s, s)
    return g


def scaled(points, k, dy=0.0):
    return [(x * k, y * k + dy) for x, y in points]


KITE = [(-0.62, 0.66), (-0.3, 0.74), (0, 0.8), (0.3, 0.74), (0.62, 0.66), (0.6, 0.1), (0.46, -0.34),
        (0.24, -0.66), (0, -0.86), (-0.24, -0.66), (-0.46, -0.34), (-0.6, 0.1)]


def arrow(p, a, b, head=0.2, feather="#c13a28", r=0.028):
    ax, ay, az = a
    bx, by, bz = b
    ln = math.hypot(bx - ax, by - ay)
    ux, uy = (bx - ax) / ln, (by - ay) / ln
    g = group(p, (ax, ay, az), (0, 0, math.atan2(uy, ux) - math.pi / 2))
    rod(g, (0, 0, 0), (0, ln - head * 0.5, bz - az), r, M(PAL["wood_light"], "wood"))
    shape(g, [(-head * 0.55, ln - head), (0, ln + head * 0.25), (head * 0.55, ln - head),
              (0, ln - head * 0.72)], 0.06, bz - az, M("#dfe6f0", "metal"), 0.015)
    for s in (1, -1):
        shape(g, [(0, 0.3), (s * 0.13, 0.15), (s * 0.13, -0.06), (0, 0.07)], 0.035, 0, M(feather, "cloth"), 0.008)


# ---------------------------------------------------------------- предметы

def spare_crossbow(p):
    g = group(p, rot=(0, 0, D(-42)))
    wood, dark = M("#a46c38", "wood"), M(PAL["wood_dark"], "wood")
    steel = M("#b9c4d6", "metal")
    shape(g, [(-0.1, 0.72), (0.1, 0.72), (0.1, -0.2), (0.2, -0.5), (0.23, -0.95), (-0.08, -0.95), (-0.1, -0.3)],
          0.24, 0, wood, 0.06)
    bow = [(x, 0.62 - 0.42 * (x / 0.85) ** 2, 0.12) for x in [-0.85 + 0.1 * i for i in range(18)]]
    path(g, bow, [0.045 + 0.055 * (1 - abs(q[0]) / 0.85) for q in bow], M("#5d6780", "iron"))
    for x in (-0.85, 0.85):
        kit.sphere(0.075, (x, 0.2, 0.12), M(PAL["gold"], "gold"), g)
    path(g, [(-0.84, 0.21, 0.14), (0, -0.08, 0.2), (0.84, 0.21, 0.14)], 0.017, M("#efe8d6"))
    arrow(g, (0, -0.14, 0.22), (0, 0.98, 0.22), 0.26)
    kit.box((0.28, 0.2, 0.3), (0, 0.62, 0.02), M(PAL["iron"], "iron"), g, bevel=0.04)
    path(g, [(0, 0.66, 0.05), (0, 0.9, 0.05), (0, 0.95, 0.05)], 0.035, steel)
    path(g, [(0.09, -0.25, 0.08), (0.3, -0.34, 0.08), (0.2, -0.5, 0.08)], 0.035, M(PAL["iron"], "iron"))


def smoke_cloak(p):
    cloth, fold, lining = M("#4a5a78", "cloth"), M("#647696", "cloth"), M("#2c3448", "cloth")
    shape(p, [(-0.3, 0.45), (0.3, 0.45), (0.5, 0.0), (0.78, -0.72), (0.42, -0.62), (0.2, -0.85), (-0.05, -0.66),
              (-0.32, -0.84), (-0.52, -0.62), (-0.76, -0.72), (-0.5, 0.0)], 0.22, 0, cloth, 0.08)
    for x0, x1 in ((-0.18, -0.42), (0.08, 0.1), (0.26, 0.54)):
        path(p, [(x0, 0.3, 0.1), ((x0 + x1) / 2, -0.15, 0.17), (x1, -0.66, 0.1)], [0.03, 0.08, 0.05], fold)
    hood = [(-0.4, 0.38), (-0.43, 0.68), (-0.22, 0.92), (0.0, 1.0), (0.22, 0.92), (0.43, 0.68), (0.4, 0.38),
            (0.0, 0.26)]
    shape(p, hood, 0.34, 0.04, fold, 0.14)
    shape(p, [(-0.24, 0.46), (-0.25, 0.66), (-0.12, 0.8), (0.0, 0.84), (0.12, 0.8), (0.25, 0.66), (0.24, 0.46),
              (0.0, 0.36)], 0.04, 0.22, M("#14151d", "flat"), 0.02)
    kit.sphere(0.1, (0, 0.27, 0.24), M(PAL["gold"], "gold"), p, scale=(1, 1, 0.6))
    for x, y, r in ((-0.68, -0.66, 0.24), (-0.42, -0.8, 0.19), (-0.83, -0.38, 0.16), (0.66, -0.7, 0.22),
                    (0.4, -0.82, 0.16), (0.85, -0.45, 0.13)):
        kit.sphere(r, (x, y, 0.22), M("#cfd3de", "matte"), p)


def heavy_shield(p):
    outline = [(-0.68, 0.82), (-0.34, 0.74), (0, 0.9), (0.34, 0.74), (0.68, 0.82), (0.7, 0.0), (0.56, -0.5),
               (0, -0.95), (-0.56, -0.5), (-0.7, 0.0)]
    iron, gold = M("#8f9ab0", "metal"), M(PAL["gold"], "gold")
    shape(p, outline, 0.26, 0, iron, 0.07)
    shape(p, scaled(outline, 0.79), 0.12, 0.13, M(PAL["blue"], "matte"), 0.04)
    kit.box((0.19, 1.34, 0.1), (0, -0.03, 0.2), gold, p, bevel=0.03)
    kit.box((1.06, 0.19, 0.1), (0, 0.18, 0.2), gold, p, bevel=0.03)
    kit.sphere(0.23, (0, 0.18, 0.22), M("#c8d0e0", "metal"), p, scale=(1, 1, 0.7))
    for x, y in scaled(outline, 0.89):
        kit.sphere(0.055, (x, y, 0.14), M("#e3e8f2", "metal"), p)


def scout_boots(p):
    leather, dark = M("#a8703e", "leather"), M("#6b4428", "leather")
    profile = [(-0.3, 0.62), (0.16, 0.62), (0.13, -0.05), (0.22, -0.26), (0.55, -0.34), (0.66, -0.48),
               (0.64, -0.6), (-0.32, -0.6), (-0.36, -0.3), (-0.28, 0.0)]
    for dx, dy, z, m in ((-0.34, 0.18, -0.3, dark), (0.12, -0.12, 0.2, leather)):
        g = group(p, (dx, dy, z), (0, D(-14), D(3)))
        shape(g, profile, 0.34, 0, m, 0.12)
        shape(g, [(-0.34, -0.56), (0.67, -0.56), (0.66, -0.7), (-0.32, -0.7)], 0.4, 0, M("#3a2a1e", "leather"), 0.04)
        shape(g, [(-0.37, 0.72), (0.23, 0.72), (0.2, 0.5), (-0.34, 0.5)], 0.42, 0, M("#e0cfa8", "cloth"), 0.08)
        for y in (0.22, -0.08):
            kit.box((0.5, 0.09, 0.4), (-0.07, y, 0), M(PAL["blue"], "cloth"), g, bevel=0.03)
            kit.box((0.11, 0.13, 0.05), (0.05, y, 0.21), M(PAL["gold"], "gold"), g, bevel=0.02)
    for k, (dx, ln) in enumerate(((0.0, 0.5), (0.06, 0.4), (0.12, 0.3))):  # крылышко
        y = 0.28 - 0.14 * k
        shape(p, [(-0.22 + dx, y), (-0.22 + dx - ln, y + 0.34), (-0.34 + dx - ln * 0.5, y - 0.02),
                  (-0.2 + dx, y - 0.12)], 0.08, 0.45 - 0.04 * k, M("#f4f0e4", "matte"), 0.025)


def banner(p):
    g = group(p, rot=(0, 0, D(-8)))
    gold = M(PAL["gold"], "gold")
    rod(g, (-0.55, -0.98, 0), (-0.55, 0.82, 0), 0.06, M(PAL["wood"], "wood"))
    shape(g, [(-0.67, 0.84), (-0.55, 1.12), (-0.43, 0.84), (-0.55, 0.76)], 0.1, 0, gold, 0.025)
    rod(g, (-0.6, 0.68, 0.05), (0.72, 0.68, 0.05), 0.045, gold)
    kit.sphere(0.08, (0.74, 0.68, 0.05), gold, g)
    cols, rows = 13, 9
    grid = []
    for r in range(rows):
        t = r / (rows - 1)
        row = []
        for c in range(cols):
            u = c / (cols - 1)
            x = -0.48 + 1.14 * u
            tail = 0.26 * (1 - abs(2 * u - 1))
            y = 0.66 - t * (1.22 - tail)
            row.append((x, y, 0.06 + 0.11 * math.sin(u * 7.0) * (0.35 + 0.65 * t)))
        grid.append(row)
    kit.sheet(grid, M(PAL["blue"], "cloth"), g, thickness=0.04)
    shape(g, [(0.08, 0.5), (0.38, 0.2), (0.08, -0.12), (-0.22, 0.2)], 0.06, 0.2, gold, 0.02)
    shape(g, [(0.08, 0.34), (0.22, 0.2), (0.08, 0.04), (-0.06, 0.2)], 0.05, 0.25, M("#f4f0e4"), 0.015)


def siege_horn(p):
    def curve(t):
        a = D(200) + D(150) * t
        return (0.16 + 0.82 * math.cos(a), 0.56 + 0.95 * math.sin(a), 0.0)

    pts = [curve(i / 20) for i in range(21)]
    rad = [0.04 + 0.3 * (i / 20) ** 1.5 for i in range(21)]
    path(p, pts, rad, M("#e8d6ae", "matte"), 14)
    gold = M(PAL["gold"], "gold")
    for t, w in ((0.04, 0.06), (0.42, 0.055), (0.72, 0.065), (0.98, 0.08)):
        i = round(t * 20)
        a, b = curve(t - 0.02), curve(t + 0.02)
        r = rad[i] + 0.025
        kit.capsule(a, b, r, r + 0.012, gold, p, seg=20) if t > 0.9 else kit.cyl(
            r, w * 2, curve(t), gold, p, seg=20,
            rot=(D(-90), 0, math.atan2(b[1] - a[1], b[0] - a[0]) - math.pi / 2))
    end, prev = curve(1.0), curve(0.94)
    ang = math.atan2(end[1] - prev[1], end[0] - prev[0])
    g = group(p, end, (0, 0, ang))
    kit.sphere(0.36, (0.05, 0, 0), gold, g, scale=(0.42, 1.08, 1.0))
    kit.sphere(0.29, (0.12, 0, 0.1), M("#3a2016", "flat"), g, scale=(0.36, 1.0, 0.9))
    path(p, [curve(0.42), (-0.05, 0.62, 0.05), (0.34, 0.5, 0.05), curve(0.74)], 0.045, M("#b0402c", "cloth"))


# ---------------------------------------------------------------- способности

def ability_taunt(p):
    steel, blue, gold = M("#c3ccdc", "metal"), M(PAL["blue"], "cloth"), M(PAL["gold"], "gold")
    kit.sphere(0.46, (0, -0.06, 0), M(PAL["skin"], "skin"), p, scale=(1, 1.06, 0.9))
    shape(p, [(-0.5, 0.06), (-0.47, 0.34), (-0.3, 0.55), (0, 0.63), (0.3, 0.55), (0.47, 0.34), (0.5, 0.06),
              (0.26, 0.16), (0, 0.1), (-0.26, 0.16)], 0.5, 0.2, steel, 0.16)
    path(p, [(-0.5, 0.08, 0.46), (-0.25, 0.17, 0.5), (0, 0.12, 0.52), (0.25, 0.17, 0.5), (0.5, 0.08, 0.46)],
         0.05, gold)
    path(p, [(0, 0.6, 0.1), (-0.06, 0.84, 0.1), (-0.3, 0.9, 0.05), (-0.48, 0.74, 0)], [0.09, 0.15, 0.13, 0.03], blue)
    for x in (-0.18, 0.18):
        kit.sphere(0.062, (x, -0.02, 0.43), M("#1c1a1f", "flat"), p, scale=(1, 0.8, 0.6))
        rod(p, (x - 0.11, 0.1 + (0.05 if x < 0 else -0.02), 0.47), (x + 0.11, 0.1 + (-0.02 if x < 0 else 0.05), 0.47),
            0.028, M("#6b4428"))
    kit.sphere(0.17, (0, -0.31, 0.37), M("#4a1612", "flat"), p, scale=(1.05, 1.0, 0.5))  # рот
    kit.box((0.22, 0.055, 0.05), (0, -0.2, 0.45), M("#f4f0e4"), p, bevel=0.015)
    shape(p, [(-0.5, -0.55), (-0.3, -0.5), (0, -0.62), (0.3, -0.5), (0.5, -0.55), (0.4, -0.82), (-0.4, -0.82)],
          0.36, -0.05, M(PAL["blue"], "matte"), 0.1)
    for s in (1, -1):
        mid = 0.0 if s > 0 else math.pi
        for r, w in ((0.72, 0.062), (0.99, 0.072)):
            pts = arc(0, -0.2, r, r, mid - D(31), mid + D(31), 14, 0.1)
            path(p, pts, [w * (0.35 + 0.65 * math.sin(math.pi * i / 14)) for i in range(15)], E("#ffc23c", 0.9))


def ability_shield(p):
    shape(p, scaled(KITE, 0.9), 0.2, 0, M("#f0c455", "gold"), 0.06)
    shape(p, scaled(KITE, 0.69), 0.14, 0.11, E("#4bb4f0", 0.55), 0.05)
    shape(p, [(0, 0.46), (0.11, 0.14), (0.4, 0.06), (0.11, -0.04), (0, -0.46), (-0.11, -0.04), (-0.4, 0.06),
              (-0.11, 0.14)], 0.08, 0.22, E("#eafaff", 1.0), 0.02)
    ring = arc(0, -0.04, 0.99, 0.99, 0, math.tau, 56, -0.1)
    path(p, ring[3:22], [0.015 + 0.05 * math.sin(math.pi * i / 18) for i in range(19)], E("#8fe0ff", 1.3))
    path(p, ring[31:50], [0.015 + 0.05 * math.sin(math.pi * i / 18) for i in range(19)], E("#8fe0ff", 1.3))


def ability_smoke(p):
    rng = random.Random(4)
    light, mid = M("#e2e5ee"), M("#aab0c2")
    for x, y, r, z in ((-0.45, 0.05, 0.36, 0), (0.05, 0.3, 0.46, -0.1), (0.52, 0.08, 0.34, 0),
                       (0.02, -0.12, 0.4, 0.12), (-0.28, 0.5, 0.26, -0.05), (0.42, 0.52, 0.24, -0.1),
                       (0.3, 0.85, 0.15, 0), (-0.72, -0.18, 0.22, 0.05), (0.78, -0.18, 0.2, 0.05)):
        maps.jag(kit.sphere(r, (x, y, z), light if rng.random() < 0.6 else mid, p), 0.04, int(100 * r))
    kit.sphere(0.34, (0, -0.55, 0.45), M("#343748", "iron"), p)
    kit.cyl(0.12, 0.14, (0.16, -0.26, 0.52), M("#8f9ab0", "metal"), p, rot=(D(-90), 0, D(-28)))
    path(p, [(0.2, -0.2, 0.55), (0.34, -0.05, 0.6), (0.52, -0.1, 0.62)], 0.035, M(PAL["wood_light"], "wood"))
    for k in range(6):
        a = k * math.tau / 6 + 0.4
        path(p, [(0.53, -0.1, 0.66), (0.53 + 0.19 * math.cos(a), -0.1 + 0.19 * math.sin(a), 0.66)], [0.045, 0.006],
             E("#ffb62e", 2.0))


def ability_volley(p):
    base = (0.0, -0.95)
    for k, deg in enumerate((-48, -24, 0, 24, 48)):
        a = D(90 - deg)
        start = (base[0] + 0.2 * math.cos(a), base[1] + 0.2 * math.sin(a), 0.05 * (2 - abs(k - 2)))
        ln = 1.7 if k == 2 else 1.6
        arrow(p, start, (base[0] + ln * math.cos(a), base[1] + ln * math.sin(a), start[2]), 0.34, r=0.045)
    path(p, [(-0.3, -0.62, 0.2), (0, -0.54, 0.25), (0.3, -0.62, 0.2)], 0.07, M(PAL["gold"], "gold"))


def ability_repair(p):
    wood, steel = M("#a46c38", "wood"), M("#b4c0d4", "metal")
    g = group(p, (0.06, -0.04, 0), (0, 0, D(42)))
    rod(g, (0, -1.0, 0), (0, 0.35, 0), 0.11, wood, 0.095)
    for y in (-0.9, -0.74, -0.58):
        kit.cyl(0.128, 0.09, (0, y, 0), M(PAL["leather"], "leather"), g, rot=(D(90), 0, 0))
    kit.box((0.92, 0.46, 0.44), (-0.02, 0.45, 0), steel, g, bevel=0.09)
    kit.box((0.14, 0.54, 0.52), (-0.48, 0.45, 0), M("#dbe2ee", "metal"), g, bevel=0.05)
    kit.box((0.17, 0.5, 0.48), (0.02, 0.45, 0), M(PAL["gold"], "gold"), g, bevel=0.03)
    cx, cy = -0.7, 0.04
    for k, (deg, ln) in enumerate(((80, 0.42), (130, 0.55), (180, 0.45), (228, 0.55), (282, 0.38), (38, 0.28))):
        a = D(deg)
        path(p, [(cx + 0.12 * math.cos(a), cy + 0.12 * math.sin(a), 0.4),
                 (cx + ln * 0.62 * math.cos(a), cy + ln * 0.62 * math.sin(a), 0.4),
                 (cx + ln * math.cos(a), cy + ln * math.sin(a), 0.4)], [0.02, 0.065, 0.006],
             E("#ffbe30" if k % 2 else "#ffe27a", 1.6))
    kit.sphere(0.11, (cx, cy, 0.4), E("#fff2b0", 2.0), p)


# ---------------------------------------------------------------- ресурсы и связь

def res_gold(p):
    gold, rim = M("#f2bc3e", "gold"), M("#c98f24", "gold")
    tilt = (D(-64), 0, 0)

    def coin(x, y, z, r=0.42):
        kit.cyl(r, 0.13, (x, y, z), gold, p, rot=tilt, seg=28, bevel=0.025)

    for i in range(5):
        coin(-0.38 + 0.03 * (i % 2), -0.5 + 0.17 * i, 0.0)
    for i in range(3):
        coin(0.42 - 0.03 * (i % 2), -0.62 + 0.17 * i, 0.3)
    g = group(p, (0.34, 0.3, 0.1), (D(-12), D(-20), D(-8)))
    kit.cyl(0.5, 0.15, (0, 0, 0), gold, g, seg=32, bevel=0.035)
    path(g, arc(0, 0, 0.39, 0.39, 0, math.tau, 40, 0.08), 0.035, rim)
    star = []
    for i in range(10):
        a, r = D(90 + 36 * i), 0.27 if i % 2 == 0 else 0.11
        star.append((r * math.cos(a), r * math.sin(a)))
    shape(g, star, 0.08, 0.09, M("#ffe08a", "gold"), 0.02)


def res_gate(p):
    """Ворота игры в игровой камере (оси поля, а не экрана)."""
    far = kit.empty("far", loc=kit.W(0, -0.5, 0))
    near = kit.empty("near", loc=kit.W(0, 0.5, 0))
    maps.gate_post(far)
    maps.gate_span(kit.empty("span"), 0)
    maps.gate_post(near)


res_gate.world = True


def res_xp(p):
    def star(r0, r1, dy=0.0):
        out = []
        for i in range(10):
            a, r = D(90 + 36 * i), r0 if i % 2 == 0 else r1
            out.append((r * math.cos(a), r * math.sin(a) + dy))
        return out

    shape(p, star(1.0, 0.47), 0.24, 0, M("#e8eefc", "metal"), 0.07)
    shape(p, star(0.78, 0.37), 0.16, 0.12, E("#7a5cf0", 0.45), 0.06)
    shape(p, star(0.38, 0.19), 0.12, 0.23, E("#b9a6ff", 0.8), 0.04)


def res_wave(p):
    """Вражеское знамя: сколько волн идёт."""
    pole, iron = M(PAL["wood"], "wood"), M(PAL["iron"], "iron")
    g = group(p, rot=(0, 0, D(-6)))
    rod(g, (-0.68, -0.98, 0), (-0.68, 0.84, 0), 0.075, pole)
    shape(g, [(-0.82, 0.86), (-0.68, 1.14), (-0.54, 0.86), (-0.68, 0.78)], 0.1, 0, M("#cfd6e2", "metal"), 0.025)
    cols, rows = 15, 7
    grid = []
    for r in range(rows):
        t = r / (rows - 1)
        row = []
        for c in range(cols):
            u = c / (cols - 1)
            notch = 0.38 * (1 - abs(2 * t - 1)) if c == cols - 1 else 0.38 * (1 - abs(2 * t - 1)) * max(0, u - 0.7) / 0.3
            row.append((-0.64 + 1.55 * u - notch, 0.76 - 1.08 * t - 0.16 * u + 0.07 * math.sin(u * 6.5),
                        0.13 * math.sin(u * 7.5) * u))
        grid.append(row)
    kit.sheet(grid, M("#c63c29", "cloth"), g, thickness=0.05)
    bone = M("#f2ead2")
    kit.sphere(0.22, (-0.08, 0.19, 0.2), bone, g, scale=(1, 0.95, 0.5))
    kit.box((0.2, 0.17, 0.12), (-0.08, -0.01, 0.2), bone, g, bevel=0.04)
    for x in (-0.16, 0.0):
        kit.sphere(0.062, (x, 0.18, 0.31), M("#3a1410", "flat"), g, scale=(1, 1, 0.5))
    rod(g, (-0.68, -0.6, 0.02), (-0.68, -0.4, 0.02), 0.11, iron)


def link(p):
    steel = M("#e6eef8", "metal")
    glow = E("#1fa9d6", 0.3)

    def ring(cx, cy, mat, lift):
        a = D(45)
        pts = []
        for i in range(65):
            t = math.tau * (i % 64) / 64
            # вытянутое по диагонали звено; lift поднимает один бок — звенья продеты друг в друга
            x, y = 0.3 * math.cos(t), 0.3 * math.sin(t) + (0.24 if 0 < i % 64 <= 32 else -0.24)
            if i % 32 == 0:
                pts.append((x, -0.24 if y > 0 else 0.24))
            pts.append((x, y))
        out = [(cx + x * math.cos(-a) - y * math.sin(-a), cy + x * math.sin(-a) + y * math.cos(-a),
                lift * x / 0.3) for x, y in pts]
        path(p, out + out[1:2], 0.115, mat, 16)

    ring(-0.27, -0.27, steel, 0.17)
    ring(0.27, 0.27, glow, -0.17)
    for x, y, s in ((-0.62, 0.55, 0.2), (0.66, -0.5, 0.16), (0.3, -0.78, 0.09)):
        shape(p, [(x, y + s), (x + s * 0.22, y + s * 0.22), (x + s, y), (x + s * 0.22, y - s * 0.22), (x, y - s),
                  (x - s * 0.22, y - s * 0.22), (x - s, y), (x - s * 0.22, y + s * 0.22)], 0.05, 0.2,
              E("#c8f7ff", 1.8), 0.008)


ICONS = {
    "item_spare_crossbow": spare_crossbow, "item_smoke_cloak": smoke_cloak,
    "item_heavy_shield": heavy_shield, "item_scout_boots": scout_boots,
    "item_banner": banner, "item_siege_horn": siege_horn,
    "ability_taunt": ability_taunt, "ability_shield": ability_shield, "ability_smoke": ability_smoke,
    "ability_volley": ability_volley, "ability_repair": ability_repair,
    "res_gold": res_gold, "res_gate": res_gate, "res_xp": res_xp, "res_wave": res_wave,
    "link": link,
}

# цвет свечения за значком
GLOW = {"ability_shield": (80, 190, 255), "ability_repair": (255, 170, 40), "link": (70, 215, 255),
        "res_xp": (140, 100, 255)}


def finish(img, glow=None):
    """Обрезать по рисунку, вписать в 160x160, подложить тень и свечение."""
    img = img.crop(kit.bbox(img, 10))
    k = FIT / max(img.size)
    img = kit.premul_resize(img, (max(1, round(img.width * k)), max(1, round(img.height * k))))
    canvas = Image.new("RGBA", (OUT, OUT))
    pos = ((OUT - img.width) // 2, (OUT - img.height) // 2)
    mask = Image.new("L", (OUT, OUT), 0)
    mask.paste(img.getchannel("A"), pos)

    def halo(color, radius, strength, dy=0, grow=3):
        a = mask.filter(ImageFilter.MaxFilter(grow)).filter(ImageFilter.GaussianBlur(radius))
        a = a.point(lambda v: min(255, int(v * strength)))
        layer = Image.new("RGBA", (OUT, OUT), color + (0,))
        layer.paste(color + (255,), (0, dy), a)
        canvas.alpha_composite(layer)

    if glow:
        halo(glow, 6, 0.95, grow=7)
    halo((12, 14, 22), 2.6, 0.62, dy=3)
    over = Image.new("RGBA", (OUT, OUT))
    over.paste(img, pos)
    canvas.alpha_composite(over)
    return kit.bleed(canvas)


def render_icon(name, draft=False):
    build = ICONS[name]
    kit.init(samples=12 if draft else 64)
    root = kit.empty("icon")
    if getattr(build, "world", False):
        build(root)
        kit.frame(480, 480, (240, 380), ppu=230)
    else:
        root.rotation_euler = bpy.context.scene.camera.rotation_euler
        build(root)
        kit.frame(480, 480, (240, 240), ppu=170)
    img = kit.grade(kit.render(), saturation=1.15, gain=1.06)
    box = kit.bbox(img, 10)
    assert box and box[0] > 0 and box[1] > 0 and box[2] < 480 and box[3] < 480, "%s выходит за кадр %s" % (name, box)
    icon = finish(img, GLOW.get(name))
    if draft:
        os.makedirs("/tmp/art_preview/icons", exist_ok=True)
        icon.save("/tmp/art_preview/icons/%s.png" % name)
        return
    kit.save_png(icon, "icons/%s.png" % name)
    kit.atlas_put("icons/" + name, {"frame": [OUT, OUT], "anchor": [OUT // 2, OUT // 2], "scale": 0.5,
                                    "columns": 1, "directions": 1})


if __name__ == "__main__":
    wanted = [a for a in sys.argv[1:] if not a.startswith("--")]
    for n in wanted or list(ICONS):
        render_icon(n, "--draft" in sys.argv)
        print("значок", n, flush=True)
