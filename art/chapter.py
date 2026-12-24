"""Фон экрана главы: пограничье сверху-сбоку. Запуск:
    python art/chapter.py [--draft]
assets/chapter/map.webp 2400x1080: слева застава с воротами, в центре река с двумя
мостами (дорога разветвляется), справа вражеский осадный лагерь. В atlas.json
ключ chapter/map, "nodes" — пиксели картинки: gates, bridges, siege,
bridge_north, bridge_south. --draft пишет в /tmp/art_preview/.

Всё расставляется в пикселях картинки (P переводит их в клетки земли); земля,
растения и постройки — из maps.py.
"""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
import maps  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
from kit import PAL, Vector  # noqa: E402

D = math.radians
SIZE = (2400, 1080)
TILE = 72.0  # ширина ромба клетки на картинке
PPU = TILE / math.sqrt(2.0)

FORT = (440, 505)
CAMP = (1900, 535)
BRIDGES = {"bridge_north": (1205, 335), "bridge_south": (1190, 765)}


def P(sx, sy):
    """Пиксель картинки -> точка земли (клетки)."""
    a, b = (sx - SIZE[0] / 2) / (TILE / 2), (sy - SIZE[1] / 2) / (TILE / 4)
    return ((a + b) / 2, (b - a) / 2)


def WP(sx, sy, z=0.0):
    return kit.W(*P(sx, sy), z)


def spline(points, n=10):
    """Сглаженная ломаная (Catmull-Rom) из пикселей картинки, в клетках."""
    pts = [points[0]] + points + [points[-1]]
    out = []
    for p0, p1, p2, p3 in zip(pts, pts[1:], pts[2:], pts[3:]):
        for i in range(n):
            t = i / n
            out.append(P(*[0.5 * (2 * p1[k] + (p2[k] - p0[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t * t
                                  + (3 * p1[k] - p0[k] - 3 * p2[k] + p3[k]) * t ** 3) for k in (0, 1)]))
    out.append(P(*points[-1]))
    return out


FORT_HALF = 3.5
_fc = [round(v) for v in P(*FORT)]
GATE = (_fc[0] + FORT_HALF, _fc[1])  # середина восточной стены


def screen(fx, fy):
    return (SIZE[0] / 2 + (fx - fy) * TILE / 2, SIZE[1] / 2 + (fx + fy) * TILE / 4)


class Land:
    """То, что maps.paint ждёт от разбора карты."""
    w = h = 0
    shortcut = []
    walls = []
    water = set()
    gate = (0, 0)

    def outside_dist(self, fx, fy):
        return np.full(np.shape(fx), 0.85, np.float32)  # без клеток и сетки

    def yard_area(self):
        return (_fc[0] - FORT_HALF, _fc[0] + FORT_HALF, _fc[1] - FORT_HALF, _fc[1] + FORT_HALF)

    def river_lines(self):
        course = [(1330, -120), (1240, 90), (1195, 230), (1205, 335), (1245, 450), (1240, 570), (1200, 680),
                  (1190, 765), (1150, 880), (1180, 1010), (1110, 1200)]
        return [spline([(x + d, y) for x, y in course]) for d in (-20, 0, 20)]

    def road_lines(self):
        g = screen(*GATE)
        east = screen(GATE[0] + 1.6, GATE[1])
        fork, merge = (850, 550), (1540, 545)
        main = [screen(GATE[0] - 1.5, GATE[1]), g, east, fork]
        north = [fork, (970, 420), (1110, 338), (1205, 335), (1310, 338), (1430, 420), merge]
        south = [fork, (960, 670), (1090, 764), (1190, 765), (1300, 758), (1430, 670), merge]
        last = [merge, (1650, 565), (1760, 540), (1900, 535)]
        return [spline(line) for line in (main, north, south, last)]


THEME = maps.theme("chapter")
THEME.update(grass="#66803e", grass_dark="#4d6a38", grass_light="#86904a", grass_shade="#43612f", far="#4a6036",
             pine_bias=0.0)


def trample(fl, tx):
    """Вытоптанная земля под лагерем."""
    sx, sy = screen(fl.fx, fl.fy)
    d = np.hypot((sx - CAMP[0]) / 345, (sy - CAMP[1]) / 228) + 0.13 * fl.noise(1.3) + 0.08 * fl.noise(0.4)
    worn = maps.smooth(1.12, 0.82, d)
    ground = tx["ground"].astype(np.float32)
    color = maps.rgb("#7e6440") * (1.0 + 0.1 * fl.noise(0.25) + 0.06 * fl.noise(0.07))[..., None]
    ground += (color - ground) * (worn * 0.85)[..., None]
    tx["ground"] = np.clip(ground, 0, 255).astype(np.uint8)


def bridges():
    for sx, sy in BRIDGES.values():
        for part in ("all", "rail"):
            old = set(bpy.data.objects.keys())
            maps.bridge((int(sx), int(sy)), (1, 0), part=part, at=(0, 0))
            for name in set(bpy.data.objects.keys()) - old:
                ob = bpy.data.objects[name]
                if ob.parent is None and name.startswith("bridge"):
                    ob.location = WP(sx, sy, 0.02)
                    ob.rotation_euler = (0, 0, D(45))  # настил поперёк реки: вправо по экрану
                    ob.scale = (2.25, 1.55, 1.55)


def fort():
    cx, cy = _fc
    n = int(FORT_HALF * 2)
    lo_x, hi_x, lo_y, hi_y = cx - FORT_HALF, cx + FORT_HALF, cy - FORT_HALF, cy + FORT_HALF

    def part(build, x, y, s=1.0, z=1.0):
        e = kit.empty("fort", loc=kit.W(x, y, 0))
        e.scale = (s, s, z)
        build(e)

    for i in range(n):
        x, y = lo_x + 0.5 + i, lo_y + 0.5 + i
        part(lambda p: maps.wall(p, "x", seed=i), x, lo_y, z=1.25)
        part(lambda p: maps.wall(p, "x", seed=i + 20), x, hi_y, z=1.25)
        part(lambda p: maps.wall(p, "y", seed=i + 40), lo_x, y, z=1.25)
        if abs(y - cy) > 0.6:
            part(lambda p: maps.wall(p, "y", seed=i + 60), hi_x, y, z=1.25)
    for x in (lo_x, hi_x):
        for y in (lo_y, hi_y):
            part(maps.gate_post, x, y, 1.7, 1.35)
    part(maps.gate_post, hi_x, cy - 0.75, 1.3, 1.3)
    part(lambda p: maps.gate_span(p, 0), hi_x, cy, 1.25, 1.25)
    part(maps.gate_post, hi_x, cy + 0.75, 1.3, 1.3)
    # донжон в дальнем углу и палатки во дворе
    part(maps.gate_post, cx - 1.6, cy - 1.0, 3.0, 2.2)
    root = kit.empty("yard")
    for dx, dy, color in ((-1.9, 1.5, PAL["blue"]), (-0.3, 2.1, "#b0503c"), (0.6, -2.0, PAL["blue"]),
                          (1.9, -1.8, "#b0503c"), (0.3, 0.1, PAL["blue"])):
        maps.tent(root, kit.W(cx + dx, cy + dy, 0), color, D(10 + dx * 8), 1.25)
    maps.campfire(root, kit.W(cx + 1.5, cy + 1.4, 0), 1.6)
    for dx, dy in ((2.5, 1.9), (2.1, 2.5), (-2.6, 0.4)):
        maps.crate(root, kit.W(cx + dx, cy + dy, 0), 0.36, dx)


def siege_tower(p, loc, angle):
    g = kit.empty("siege", p, loc, (0, 0, angle))
    wood, dark = kit.mat("#8a5c34", "wood"), kit.mat("#4a3220", "wood")
    hide = kit.mat("#7c3428", "cloth")
    for x in (-0.42, 0.42):
        for y in (-0.42, 0.42):
            kit.capsule((x, y, 0.15), (x * 0.65, y * 0.65, 2.0), 0.065, 0.05, dark, g)
        for y in (-0.52, 0.52):
            kit.cyl(0.2, 0.1, (x, y, 0.2), dark, g, rot=(D(90), 0, 0), seg=14)
    for z, s in ((0.45, 0.96), (1.05, 0.84), (1.65, 0.72)):
        kit.box((s, s, 0.09), (0, 0, z), wood, g)
        kit.box((0.05, s * 0.85, 0.46), (s * 0.45, 0, z + 0.28), hide, g)
    kit.cone(0.55, 0.0, 0.42, (0, 0, 2.2), hide, g, rot=(0, 0, D(45)), seg=4)


def camp():
    """Осадный лагерь. Возвращает точки костров."""
    rng = random.Random(12)
    root = kit.empty("camp")
    cx, cy = CAMP
    # частокол эллипсом; слева проём под дорогу
    for i in range(150):
        a = i / 150 * math.tau
        if abs(a - math.pi) < 0.3:
            continue
        x, y = cx + 300 * math.cos(a), cy + 195 * math.sin(a)
        h = rng.uniform(0.52, 0.66)
        wood = kit.mat("#62432f", "wood")
        kit.cyl(0.11, h, WP(x, y, h / 2), wood, root, seg=8)
        kit.cone(0.11, 0.0, 0.2, WP(x, y, h + 0.1), wood, root, seg=8)
    for dx, dy, s in ((-150, -90, 1.5), (-20, -130, 1.3), (115, -100, 1.6), (205, -15, 1.35), (10, -25, 2.1),
                      (-145, 80, 1.4), (-15, 115, 1.55), (130, 95, 1.3), (-380, -175, 1.2), (340, 165, 1.3),
                      (330, -190, 1.15)):
        maps.enemy_tent(root, WP(cx + dx, cy + dy), D(150 + rng.uniform(-30, 30)), s,
                        rng.choice(("#8e3628", "#7a2e24", "#9c4a30")))
    fires = []
    for dx, dy in ((-70, 30), (95, 10), (185, 80), (-175, -15)):
        maps.campfire(root, WP(cx + dx, cy + dy), 2.0)
        fires.append((cx + dx, cy + dy))
    for dx, dy, s in ((-285, -62, 2.0), (-285, 72, 2.0), (10, -165, 1.5), (240, -75, 1.5), (65, 155, 1.5)):
        maps.enemy_flag(root, WP(cx + dx, cy + dy), 1.15, s)
    siege_tower(root, WP(cx - 330, cy + 165), D(20))
    siege_tower(root, WP(cx + 275, cy + 30), D(-15))
    for dx, dy in ((-105, -35), (55, 60), (150, -50)):
        maps.crate(root, WP(cx + dx, cy + dy), 0.34, dx)
        maps.barrel(root, WP(cx + dx + 22, cy + dy + 8), 1.6)
    return fires


def scatter(fl, tx, pl):
    rng = random.Random(31)

    def ellipse(x, y, c, rx, ry):
        return math.hypot((x - c[0]) / rx, (y - c[1]) / ry)

    y = -40.0
    while y < SIZE[1] + 130:
        x = -60.0
        while x < SIZE[0] + 60:
            sx, sy = x + rng.uniform(-13, 13), y + rng.uniform(-9, 9)
            x += 36
            px, py = P(sx, sy)
            dw, dr = fl.at(tx["dw"], px, py), fl.at(tx["dr"], px, py)
            if dw < 1.0 or dr < 0.95 or ellipse(sx, sy, FORT, 345, 215) < 1 or ellipse(sx, sy, CAMP, 415, 265) < 1 \
                    or any(ellipse(sx, sy, b, 120, 90) < 1 for b in BRIDGES.values()):
                continue
            clump = float(fl.at(tx["n_mid"], px * 0.45, py * 0.45)) * 0.6 + float(fl.at(tx["n_big"], px, py)) * 0.7
            # гуще по краям картинки, просветы в середине
            rim = max(abs(sx - SIZE[0] / 2) / (SIZE[0] / 2), abs(sy - SIZE[1] / 2) / (SIZE[1] / 2))
            forest = max(0.0, min(1.0, (rim - 0.6) / 0.3)) + clump * 0.9 - 0.12
            roll = rng.random()
            if rng.random() < forest:
                kind = "pine" if clump + rng.uniform(-0.3, 0.3) > THEME["pine_bias"] else "leafy"
                maps.place(rng.choice(pl[kind]), px, py, -0.02, rng.uniform(0.75, 1.1), rng.uniform(0, 6.3),
                           rng.uniform(0.9, 1.15))
            elif roll > 0.975:
                maps.place(rng.choice(pl["rock"]), px, py, 0, rng.uniform(0.6, 1.3), rng.uniform(0, 6.3))
            elif roll > 0.91:
                maps.place(rng.choice(pl["bush"]), px, py, 0, rng.uniform(0.6, 1.0), rng.uniform(0, 6.3))
            elif roll > 0.75:
                maps.place(rng.choice(pl["tuft"]), px, py, 0, rng.uniform(1.0, 1.6), rng.uniform(0, 6.3))
        y += 26
    # горы по верхнему краю
    for sx, sy, s in ((90, 120, 2.4), (170, 75, 1.7), (760, 45, 2.0), (850, 90, 1.4), (1560, 60, 2.3),
                      (1640, 110, 1.5), (2260, 130, 2.6), (2170, 80, 1.8), (980, 60, 1.3)):
        maps.place(pl["crag"][0], *P(sx, sy), -0.1, s, rng.uniform(0, 6.3))


def post(img):
    """Приглушить контраст, развести оттенки краёв и затемнить к рамке."""
    a = np.asarray(img.convert("RGB")).astype(np.float32)
    ys, xs = np.mgrid[0:SIZE[1], 0:SIZE[0]].astype(np.float32)
    lum = a @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    a = lum[..., None] + (a - lum[..., None]) * 0.86
    a += (np.array([78, 82, 70], np.float32) - a) * 0.14
    side = maps.smooth(1450, 2250, xs)[..., None]  # вражеская сторона теплее и краснее
    a *= 1.0 + side * np.array([0.1, -0.08, -0.12], np.float32)
    home = maps.smooth(950, 150, xs)[..., None]
    a *= 1.0 + home * np.array([-0.03, 0.0, 0.07], np.float32)
    r = np.hypot((xs - SIZE[0] / 2) / (SIZE[0] * 0.5), (ys - SIZE[1] / 2) / (SIZE[1] * 0.56))
    k = maps.smooth(0.55, 1.22, r)
    a *= (1.0 - 0.52 * k)[..., None]
    a += (np.array([16, 20, 30], np.float32) - a) * (k * 0.22)[..., None]
    return Image.fromarray(np.clip(a + 0.5, 0, 255).astype(np.uint8), "RGB")


def render(draft=False):
    start = time.time()
    k = 0.5 if draft else 1.0
    maps.PAD_LO = maps.PAD_X = maps.PAD_Y = 34
    maps.TEX = 40
    maps.lights(THEME, 8 if draft else 32)
    sc = bpy.context.scene
    sc.render.use_persistent_data = False
    land = Land()
    fl = maps.Field(land)
    tx = maps.paint(land, fl, THEME)
    trample(fl, tx)
    print("текстуры %.0f с" % (time.time() - start), flush=True)

    def height(fx, fy):
        return -0.24 * float(maps.smooth(0.62, 0.3, fl.at(tx["dw"], fx, fy)))

    maps.ground_mesh(fl, maps.image_material("ground", tx["ground"]), height, 8, "ground")
    maps.ground_mesh(fl, maps.image_material("water", tx["water"], rough=0.28, spec=0.35), lambda x, y: -0.095, 1,
                     "water")
    scatter(fl, tx, maps.make_plants(THEME))
    bridges()
    fort()
    fires = camp()
    anchor = (int(SIZE[0] / 2 * k), int(SIZE[1] / 2 * k))
    kit.frame(int(SIZE[0] * k), int(SIZE[1] * k), anchor, ppu=PPU * k)
    sc.render.film_transparent = False
    img = kit.grade(kit.render(), saturation=1.0, gain=1.06)
    if draft:
        img = img.resize(SIZE, Image.LANCZOS)
    img = maps.smoke(post(img), fires)
    gate = [round(v) for v in screen(*GATE)]
    nodes = {"gates": gate, "bridges": [1210, 550], "siege": list(CAMP)}
    nodes.update({name: list(at) for name, at in BRIDGES.items()})
    path = os.path.join(kit.ASSETS, "chapter", "map.webp")
    if draft:
        path = "/tmp/art_preview/chapter_draft.webp"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, quality=88, method=5)
    if not draft:
        kit.atlas_put("chapter/map", {"file": "chapter/map.webp", "size": list(SIZE), "nodes": nodes})
    print("фон главы: %.0f с -> %s %s" % (time.time() - start, path, nodes))


if __name__ == "__main__":
    render("--draft" in sys.argv)
