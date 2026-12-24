"""Спрайты башен. Запуск: python art/towers.py [--draft] [crossbow_1 crossbow_4 ...]

assets/towers/<семейство>_<ключ>_base.png   — основание, 1 кадр;
assets/towers/<семейство>_<ключ>_weapon.png — орудие: 16 строк-направлений,
столбцы aim (взведено) и attack (откат). Опора у обоих листов — центр клетки
на земле: игра рисует основание, затем орудие в той же точке. Части орудия,
закрытые основанием (зубцы, столбы), уже вырезаны (основание — holdout).

КАК ДОБАВИТЬ БАШНЮ. base(level) строит основание под объектом "base" и
возвращает высоту настила; weapon(level, z) строит орудие смотрящим вдоль +X
под объектом "weapon" и возвращает set_recoil(bool) или (set_recoil, высота
выстрела в клетках). Запись — в TOWERS.

Значки assets/icons/tower_*.png (160x160): python art/towers.py --icons
"""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
from kit import PAL, Vector  # noqa: E402
import units  # noqa: E402
from PIL import Image  # noqa: E402

FRAME = (440, 440)
ANCHOR = (220, 310)
DIRS = 16
V = Vector
D = math.radians


def brick_ring(parent, r, z, h, count, mats, offset=0.0, depth=0.09, rng=None):
    """Ряд каменных блоков по окружности."""
    rng = rng or random.Random(1)
    w = 2 * math.pi * r / count
    for i in range(count):
        a = 2 * math.pi * (i + offset) / count
        rr = r - depth / 2 + rng.uniform(-0.006, 0.01)
        kit.box((depth, w * 0.94, h * 0.93), (math.cos(a) * rr, math.sin(a) * rr, z),
                rng.choice(mats), parent, rot=(0, 0, a), bevel=0.018)


def crossbow_base(parent, level):
    rng = random.Random(level)
    wood = kit.mat(PAL["wood"], "wood")
    wood_d = kit.mat(PAL["wood_dark"], "wood")
    wood_l = kit.mat(PAL["wood_light"], "wood")
    iron = kit.mat(PAL["iron"], "iron")
    stones = [kit.mat(c, "stone") for c in ("#8d93a1", "#a19f9a", "#7d8494")]
    blue = kit.mat(PAL["blue"], "cloth")
    if level < 4:
        # деревянная вышка на каменных пятках
        deck = 0.5
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.16, 0.16, 0.09), (sx * 0.27, sy * 0.27, 0.045), rng.choice(stones), parent,
                        bevel=0.035)
                kit.capsule((sx * 0.28, sy * 0.28, 0.08), (sx * 0.23, sy * 0.23, deck), 0.043, 0.036,
                            wood, parent)
        for a in range(4):
            g = kit.empty("side", parent, rot=(0, 0, D(90 * a)))
            kit.capsule((0.27, -0.26, 0.13), (0.245, 0.24, 0.41), 0.022, 0.022, wood_d, g)
            kit.capsule((0.27, 0.26, 0.13), (0.245, -0.24, 0.41), 0.022, 0.022, wood_d, g)
            kit.box((0.06, 0.6, 0.07), (0.255, 0, deck - 0.035), wood_d, g)
        for i in range(6):
            y = -0.25 + i * 0.1
            kit.box((0.63 + rng.uniform(-0.02, 0.02), 0.094, 0.045), (0, y, deck + 0.012),
                    wood_l if i % 2 else wood, parent, bevel=0.01)
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.065, 0.065, 0.17), (sx * 0.285, sy * 0.285, deck + 0.11), wood_d, parent)
                kit.cone(0.052, 0.0, 0.05, (sx * 0.285, sy * 0.285, deck + 0.22), iron, parent, seg=4)
        # перила с двух дальних сторон и синий щиток
        kit.box((0.035, 0.57, 0.04), (-0.285, 0, deck + 0.14), wood, parent)
        kit.box((0.57, 0.035, 0.04), (0, 0.285, deck + 0.14), wood, parent)
        kit.extrude([(-0.09, 0.0), (0.09, 0.0), (0.09, -0.17), (0, -0.22), (-0.09, -0.17)], 0.02,
                    (0.075, -0.305, deck), blue, parent, plane="xz")
        kit.sphere(0.028, (0.075, -0.32, deck - 0.09), kit.mat(PAL["gold"], "gold"), parent)
        return deck + 0.03
    # каменная башня
    gold = kit.mat(PAL["gold"], "gold")
    core = kit.mat("#4c515e", "stone")
    deck = 0.74
    kit.cyl(0.355, deck - 0.02, (0, 0, (deck - 0.02) / 2), core, parent, seg=28)
    brick_ring(parent, 0.45, 0.06, 0.12, 11, stones, rng=rng)
    for row in range(5):
        brick_ring(parent, 0.395 - row * 0.004, 0.18 + row * 0.108, 0.108, 10, stones,
                   offset=0.5 * (row % 2), rng=rng)
    kit.lathe([(0.39, 0.69), (0.455, 0.73), (0.455, 0.78), (0.33, 0.785)], material=stones[1],
              parent=parent, seg=32)
    units.ring(parent, 0.452, 0.738, 0.012, gold)
    kit.cyl(0.33, 0.03, (0, 0, deck + 0.04), wood, parent, seg=28)
    for i in range(10):
        a = 2 * math.pi * (i + 0.5) / 10
        g = kit.empty("merlon", parent, (math.cos(a) * 0.402, math.sin(a) * 0.402, 0), (0, 0, a))
        kit.box((0.095, 0.135, 0.13), (0, 0, deck + 0.105), rng.choice(stones), g, bevel=0.022)
        kit.box((0.11, 0.15, 0.03), (0, 0, deck + 0.18), stones[1], g, bevel=0.012)
    # бойницы, дверь и знамя на видимых сторонах
    dark = kit.mat(PAL["black"], "flat")
    for ang in (-12, -92):
        g = kit.empty("win", parent, rot=(0, 0, D(ang)))
        kit.box((0.02, 0.055, 0.17), (0.393, 0, 0.45), dark, g)
        kit.box((0.04, 0.1, 0.035), (0.395, 0, 0.555), stones[1], g)
    g = kit.empty("banner", parent, rot=(0, 0, D(-52)))
    kit.cyl(0.016, 0.26, (0.445, 0, 0.695), gold, g, rot=(D(90), 0, 0))
    kit.extrude([(-0.11, 0.69), (0.11, 0.69), (0.11, 0.31), (0, 0.38), (-0.11, 0.31)], 0.018,
                (0.437, 0, 0), blue, g)
    kit.extrude([(-0.018, 0.64), (0.018, 0.64), (0.018, 0.57), (0.06, 0.57), (0.06, 0.535),
                 (0.018, 0.535), (0.018, 0.43), (-0.018, 0.43), (-0.018, 0.535), (-0.06, 0.535),
                 (-0.06, 0.57), (-0.018, 0.57)], 0.012, (0.45, 0, 0), gold, g)
    return deck + 0.055


def crossbow_weapon(parent, level, z):
    big = level >= 4
    wood = kit.mat(PAL["wood"], "wood")
    wood_d = kit.mat(PAL["wood_dark"], "wood")
    iron = kit.mat(PAL["iron"], "iron")
    steel = kit.mat("#c3ccd8", "metal")
    gold = kit.mat(PAL["gold"], "gold")
    blue = kit.mat(PAL["blue"], "cloth")
    string = kit.mat("#e8ddc0", "flat", grad=False)
    limb_mat = steel if big else wood_d
    s = 1.25 if big else 1.14
    top = z + 0.25
    kit.cyl(0.085 * s, 0.05, (0.02, 0, z + 0.025), wood_d, parent)
    kit.cone(0.055 * s, 0.035 * s, 0.22, (0.02, 0, z + 0.13), iron if big else wood, parent)
    carriage = kit.empty("carriage", parent)
    stock = kit.empty("stock", carriage, (0.02, 0, top))
    kit.box((0.52 * s, 0.085 * s, 0.075 * s), (0.04, 0, 0), wood, stock, bevel=0.018)
    kit.box((0.14, 0.1 * s, 0.09 * s), (-0.19, 0, -0.012), wood_d, stock, bevel=0.022)
    kit.box((0.055, 0.115 * s, 0.1 * s), (0.27 * s, 0, 0), gold if big else iron, stock, bevel=0.015)
    for y in (-1, 1):
        kit.sphere(0.028, (0.0, y * 0.055 * s, 0), gold if big else iron, stock)
    nose = 0.29 * s
    half = 0.31 * s

    def arm_points(side, pulled):
        pts = []
        for i in range(7):
            t = i / 6.0
            back = (0.14 if pulled else 0.085) * t ** 1.8 * s
            pts.append((nose - back + 0.02 * math.sin(t * math.pi), side * half * t * (0.94 if pulled else 1.0),
                        0.012 + 0.025 * t ** 3))
        return pts

    radii = [0.034 * s, 0.032 * s, 0.029 * s, 0.026 * s, 0.022 * s, 0.018 * s, 0.015 * s]
    arms = [(side, kit.tube(arm_points(side, True), radii, limb_mat, stock)) for side in (1, -1)]
    tips = [kit.sphere(0.022 * s, (0, 0, 0), gold if big else iron, stock) for _ in arms]
    cord = kit.tube([(0, 0, 0), (0, 0, 0), (0, 0, 0)], 0.0085, string, stock)
    bolt = kit.empty("bolt", stock, (0, 0, 0.058 * s))
    kit.cyl(0.015, 0.4 * s, (0.09 * s, 0, 0), kit.mat("#d8b47a", "wood"), bolt, rot=(0, D(90), 0))
    kit.lathe([(0.018, 0), (0.042, 0.03), (0, 0.13)], (0.28 * s, 0, 0), steel, bolt, rot=(0, D(90), 0),
              seg=8, smooth=False)
    for r in (0, 90):
        g = kit.empty("fl", bolt, (-0.1 * s, 0, 0), (D(r), 0, 0))
        kit.box((0.09, 0.075, 0.008), (0, 0, 0), kit.mat("#d04636", "cloth"), g, bevel=0.002)
    # стрелок за ложем
    man = units.Humanoid(hip=0.2, shoulder=0.17, width=0.1, hip_width=0.055, thigh=0.11, shin=0.11,
                         upper=0.11, fore=0.12, leg_r=0.045, arm_r=0.042,
                         leg_mat=kit.mat("#3d4258", "cloth"), arm_mat=blue,
                         hand_mat=kit.mat(PAL["leather"], "leather"))
    man.root.parent = parent
    man.root.location = (-0.31, 0.0, z)
    kit.lathe([(0.105, -0.06), (0.092, 0.03), (0.108, 0.13), (0.085, 0.19), (0, 0.205)],
              material=blue, parent=man.chest, scale=(0.85, 1, 1))
    units.ring(man.chest, 0.093, 0.025, 0.015, gold if big else kit.mat(PAL["leather"], "leather"))
    man.head.location = (0, 0, 0.27)
    units.face(man.head, kit.mat(PAL["skin"], "skin"), 0.088)
    hat = kit.empty("hat", man.head, (-0.012, 0, 0.018), (0, D(-14), 0))
    if big:
        kit.lathe([(0.102, 0.0), (0.098, 0.05), (0.06, 0.1), (0, 0.115)], material=steel, parent=hat)
        units.ring(hat, 0.1, 0.015, 0.012, gold)
        for k, (x, hz, r) in enumerate([(-0.02, 0.13, 0.038), (-0.07, 0.125, 0.04), (-0.11, 0.095, 0.03)]):
            kit.sphere(r, (x, 0, hz), blue, hat, scale=(1.2, 0.7, 1))
    else:
        kit.lathe([(0.11, 0.0), (0.098, 0.04), (0.06, 0.085), (0, 0.1)],
                  material=kit.mat(PAL["blue_dark"], "cloth"), parent=hat)
        units.ring(hat, 0.106, 0.008, 0.012, kit.mat(PAL["leather"], "leather"))
        kit.capsule((-0.03, -0.06, 0.07), (-0.13, -0.09, 0.14), 0.014, 0.006, kit.mat(PAL["white"], "cloth"), hat)

    def set_recoil(recoil):
        pulled = not recoil
        carriage.location.x = -0.065 if recoil else 0.0
        for (side, ob), tip in zip(arms, tips):
            pts = arm_points(side, pulled)
            kit.set_tube(ob, pts)
            tip.location = pts[-1]
        a, b = arm_points(1, pulled)[-1], arm_points(-1, pulled)[-1]
        mid = (-0.04, 0, 0.045) if pulled else (a[0] + 0.015, 0, 0.04)
        kit.set_tube(cord, [a, mid, b])
        bolt.hide_render = recoil
        for child in kit.descendants(bolt):
            child.hide_render = recoil
        p = units.base_pose(man, hips=V((-0.02 if recoil else 0.0, 0, 0.19)),
                            lean=-6.0 if recoil else 13.0, footL=V((0.08, 0.085, 0)),
                            footR=V((-0.07, -0.09, 0)), head_pitch=-4.0)
        dx = -0.065 if recoil else 0.0
        p["handL"] = V((0.35 + dx, 0.07, 0.235))
        p["handR"] = V((0.14 + dx, -0.075, 0.225))
        man.apply(p)

    return set_recoil


# ---------------------------------------------------------------- общие детали набора

STONE_HEX = ("#8d93a1", "#a19f9a", "#7d8494")


def M():
    """Материалы набора (кэш kit сбрасывается при init, поэтому функция)."""
    class P:
        wood = kit.mat(PAL["wood"], "wood")
        wood_d = kit.mat(PAL["wood_dark"], "wood")
        wood_l = kit.mat(PAL["wood_light"], "wood")
        iron = kit.mat(PAL["iron"], "iron")
        iron_d = kit.mat(PAL["iron_dark"], "iron")
        steel = kit.mat("#c3ccd8", "metal")
        gold = kit.mat(PAL["gold"], "gold")
        blue = kit.mat(PAL["blue"], "cloth")
        rope = kit.mat("#c9a873", "cloth")
        string = kit.mat("#e8ddc0", "flat", grad=False)
        leather = kit.mat(PAL["leather"], "leather")
        shaft = kit.mat("#d8b47a", "wood")
        red = kit.mat("#d04636", "cloth")
        black = kit.mat(PAL["black"], "matte")
        tar = kit.mat("#15110f", "metal")
        stones = [kit.mat(c, "stone") for c in STONE_HEX]
        core = kit.mat("#4c515e", "stone")
        soil = kit.mat("#8c7350", "stone")
    return P


def glow(color, strength=1.3):
    """Светящийся материал: угли, пламя, горячая смола."""
    name = "glow_%s_%s" % (color, strength)
    m = kit.bpy.data.materials.get(name)
    if m is None:
        m = kit.bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*kit.srgb(color), 1)
        bsdf.inputs["Emission Color"].default_value = (*kit.srgb(color), 1)
        bsdf.inputs["Emission Strength"].default_value = strength
    return m


def flame(parent, loc, k=1.0):
    g = kit.empty("flame", parent, loc)
    for dx, dy, r, h in ((0, 0, 0.055, 0.17), (0.04, 0.025, 0.035, 0.11), (-0.035, -0.02, 0.035, 0.12)):
        kit.cone(r * k, 0.0, h * k, (dx * k, dy * k, h * k / 2), glow("#ff5200", 0.9), g, seg=8)
        kit.sphere(r * k, (dx * k, dy * k, 0.008), glow("#ff5200", 0.9), g)
    kit.cone(0.03 * k, 0.0, 0.1 * k, (0.03 * k, -0.035 * k, 0.055 * k), glow("#ffb000", 1.0), g, seg=8)
    return g


def flag(parent, x, y, z0, h=0.42, pole=None):
    """Синий вымпел своей стороны на древке."""
    m = M()
    kit.cyl(0.013, h, (x, y, z0 + h / 2), pole or m.wood_d, parent)
    kit.sphere(0.022, (x, y, z0 + h + 0.008), m.gold, parent)
    g = kit.empty("pennant", parent, (x, y, z0 + h - 0.02), (0, 0, D(45)))
    kit.extrude([(0.008, 0.0), (0.19, -0.04), (0.14, -0.065), (0.19, -0.105), (0.008, -0.13)], 0.012,
                material=m.blue, parent=g, plane="xz")


def brick_square(parent, half, z, h, count, mats, offset=0, depth=0.09, rng=None):
    """Ряд блоков по квадрату со стороной 2*half."""
    rng = rng or random.Random(1)
    w = 2 * half / count
    for a in range(4):
        g = kit.empty("wall", parent, rot=(0, 0, D(90 * a)))
        cuts = [-half] + [-half + w * (i + (0.5 if offset else 1)) for i in range(count)] + [half]
        cuts = sorted(set(round(c, 4) for c in cuts if -half <= c <= half))
        for lo, hi in zip(cuts, cuts[1:]):
            kit.box((depth, (hi - lo) * 0.93, h * 0.93), (half - depth / 2 + rng.uniform(-0.005, 0.008),
                    (lo + hi) / 2, z), rng.choice(mats), g, bevel=0.018)


def stone_block(parent, half, height, rows, rng, gold=False, cap=0.035):
    """Квадратная каменная площадка. Возвращает высоту верха."""
    m = M()
    kit.box((half * 1.82, half * 1.82, height), (0, 0, height / 2), m.core, parent)
    rh = height / rows
    for r in range(rows):
        brick_square(parent, half - r * 0.006, rh * (r + 0.5), rh, 4, m.stones, offset=r % 2, rng=rng)
    kit.box((half * 2.04, half * 2.04, cap), (0, 0, height + cap / 2), m.stones[1], parent, bevel=0.012)
    if gold:
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.1, 0.1, height + cap + 0.03), (sx * half, sy * half, (height + cap + 0.03) / 2),
                        m.stones[1], parent, bevel=0.025)
                kit.box((0.115, 0.115, 0.03), (sx * half, sy * half, height + cap + 0.03), m.gold, parent)
    return height + cap


def gunner(parent, z, helmet=False, plume=False, pos=(-0.31, 0.0), yaw=0.0):
    """Боец своей стороны. Позу задаёт вызывающий: man.apply(crew_pose(...))."""
    m = M()
    man = units.Humanoid(hip=0.2, shoulder=0.17, width=0.1, hip_width=0.055, thigh=0.11, shin=0.11,
                         upper=0.11, fore=0.12, leg_r=0.045, arm_r=0.042,
                         leg_mat=kit.mat("#3d4258", "cloth"), arm_mat=m.blue, hand_mat=m.leather)
    man.root.parent = parent
    man.root.location = (pos[0], pos[1], z)
    man.root.rotation_euler = (0, 0, D(yaw))
    kit.lathe([(0.105, -0.06), (0.092, 0.03), (0.108, 0.13), (0.085, 0.19), (0, 0.205)],
              material=m.blue, parent=man.chest, scale=(0.85, 1, 1))
    units.ring(man.chest, 0.093, 0.025, 0.015, m.gold if plume else m.leather)
    man.head.location = (0, 0, 0.27)
    units.face(man.head, kit.mat(PAL["skin"], "skin"), 0.088)
    hat = kit.empty("hat", man.head, (-0.012, 0, 0.018), (0, D(-14), 0))
    if helmet:
        kit.lathe([(0.102, 0.0), (0.098, 0.05), (0.06, 0.1), (0, 0.115)], material=m.steel, parent=hat)
        units.ring(hat, 0.1, 0.015, 0.012, m.gold if plume else m.iron)
        if plume:
            for x, hz, r in [(-0.02, 0.13, 0.038), (-0.07, 0.125, 0.04), (-0.11, 0.095, 0.03)]:
                kit.sphere(r, (x, 0, hz), m.blue, hat, scale=(1.2, 0.7, 1))
    else:
        kit.lathe([(0.11, 0.0), (0.098, 0.04), (0.06, 0.085), (0, 0.1)],
                  material=kit.mat(PAL["blue_dark"], "cloth"), parent=hat)
        units.ring(hat, 0.106, 0.008, 0.012, m.leather)
    return man


def crew_pose(man, handL, handR, lean=10.0, dx=0.0):
    p = units.base_pose(man, hips=V((dx, 0, 0.19)), lean=lean, footL=V((0.08, 0.085, 0)),
                        footR=V((-0.07, -0.09, 0)), head_pitch=-4.0)
    p["handL"], p["handR"] = V(handL), V(handR)
    man.apply(p)


def set_hidden(ob, hidden):
    for child in kit.descendants(ob):
        child.hide_render = hidden


def bolt_mesh(parent, length, r, head_mat=None, loc=(0, 0, 0)):
    """Болт вдоль +X, центр древка в loc."""
    m = M()
    g = kit.empty("bolt", parent, loc)
    kit.cyl(r, length, (0, 0, 0), m.shaft, g, rot=(0, D(90), 0))
    kit.lathe([(r * 1.2, 0), (r * 2.9, r * 2), (0, r * 8.5)], (length / 2 - 0.01, 0, 0),
              head_mat or m.steel, g, rot=(0, D(90), 0), seg=8, smooth=False)
    for ang in (0, 90):
        f = kit.empty("fl", g, (-length / 2 + 0.05, 0, 0), (D(ang), 0, 0))
        kit.box((0.09, r * 5.4, 0.008), (0, 0, 0), m.red, f, bevel=0.002)
    return g


class Bow:
    """Плечи и тетива арбалета/баллисты: рога от (nose, ±root) назад и в стороны."""

    def __init__(self, parent, nose, half, r, material, tip_mat, root=0.0, z=0.012, sweep=1.0):
        m = M()
        self.nose, self.half, self.root, self.z, self.sweep = nose, half, root, z, sweep
        radii = [r * (1 - 0.55 * i / 6.0) for i in range(7)]
        self.arms = [(side, kit.tube(self.points(side, True), radii, material, parent)) for side in (1, -1)]
        self.tips = [kit.sphere(r * 0.65, (0, 0, 0), tip_mat, parent) for _ in self.arms]
        self.cord = kit.tube([(0, 0, 0), (0, 0, 0), (0, 0, 0)], 0.0085 if r < 0.04 else 0.012,
                             m.string, parent)

    def points(self, side, pulled):
        pts = []
        for i in range(7):
            t = i / 6.0
            back = (0.15 if pulled else 0.075) * t ** 1.6 * self.sweep
            y = self.root + (self.half - self.root) * t * (0.93 if pulled else 1.0)
            pts.append((self.nose - back + 0.02 * math.sin(t * math.pi), side * y,
                        self.z + 0.022 * t ** 3))
        return pts

    def set(self, pulled, nock):
        for (side, ob), tip in zip(self.arms, self.tips):
            pts = self.points(side, pulled)
            kit.set_tube(ob, pts)
            tip.location = pts[-1]
        a, b = self.points(1, pulled)[-1], self.points(-1, pulled)[-1]
        mid = (nock, 0, self.z + 0.033) if pulled else (a[0] + 0.012, 0, self.z + 0.028)
        kit.set_tube(self.cord, [a, mid, b])


def wheel(parent, loc, r, spokes=8, rim=None, hub=None, thick=0.045):
    """Колесо в плоскости XZ."""
    m = M()
    g = kit.empty("wheel", parent, loc)
    ring = [(math.cos(a) * r, 0, math.sin(a) * r) for a in (2 * math.pi * i / 20 for i in range(21))]
    kit.tube(ring, thick / 2, rim or m.wood_d, g, seg=8)
    for i in range(spokes):
        a = 2 * math.pi * i / spokes
        kit.capsule((0, 0, 0), (math.cos(a) * r, 0, math.sin(a) * r), 0.012, 0.01, m.wood_l, g)
    kit.cyl(r * 0.24, thick * 1.7, (0, 0, 0), hub or m.iron, g, rot=(D(90), 0, 0))
    return g


# ---------------------------------------------------------------- арбалеты 2, 3, burst, split

def crossbow2_base(parent, level):
    deck = crossbow_base(parent, 1)
    m = M()
    post = 0.5
    for sx in (1, -1):
        for sy in (1, -1):
            for z in (0.14, post - 0.07):
                k = 0.28 - 0.05 * (z - 0.08) / (post - 0.08)
                kit.cyl(0.056, 0.05, (sx * k, sy * k, z), m.steel, parent)
            kit.box((0.095, 0.095, 0.045), (sx * 0.285, sy * 0.285, deck + 0.175), m.steel, parent)
    for a in range(4):
        g = kit.empty("tie", parent, rot=(0, 0, D(90 * a)))
        kit.box((0.03, 0.6, 0.035), (0.29, 0, deck - 0.035), m.steel, g)
        kit.capsule((0.285, -0.26, 0.16), (0.27, 0.25, 0.4), 0.016, 0.016, m.steel, g)
        for y in (-0.24, -0.08, 0.08, 0.24):
            kit.sphere(0.018, (0.31, y, deck - 0.035), m.iron_d, g)
    g = kit.empty("shield2", parent, rot=(0, 0, D(90)))
    kit.extrude([(-0.09, 0.0), (0.09, 0.0), (0.09, -0.17), (0, -0.22), (-0.09, -0.17)], 0.02,
                (0.0, -0.315, deck), m.blue, g, plane="xz")
    kit.sphere(0.028, (0.0, -0.33, deck - 0.09), m.gold, g)
    flag(parent, 0.285, 0.285, deck + 0.18, 0.34)
    return deck


def crossbow3_base(parent, level):
    rng = random.Random(3)
    m = M()
    top = stone_block(parent, 0.39, 0.27, 2, rng)
    deck = 0.66
    for sx in (1, -1):
        for sy in (1, -1):
            kit.box((0.11, 0.11, deck - top), (sx * 0.28, sy * 0.28, (deck + top) / 2), m.wood_d, parent)
            for z in (top + 0.04, deck - 0.07):
                kit.box((0.135, 0.135, 0.05), (sx * 0.28, sy * 0.28, z), m.iron, parent)
    for a in range(4):
        g = kit.empty("side", parent, rot=(0, 0, D(90 * a)))
        kit.capsule((0.28, -0.25, top), (0.28, 0.25, deck - 0.06), 0.028, 0.028, m.wood, g)
        kit.capsule((0.28, 0.25, top), (0.28, -0.25, deck - 0.06), 0.028, 0.028, m.wood, g)
        kit.cyl(0.04, 0.03, (0.305, 0, (deck + top - 0.06) / 2), m.steel, g, rot=(0, D(90), 0))
        kit.box((0.09, 0.72, 0.085), (0.31, 0, deck - 0.03), m.wood, g)
        kit.box((0.025, 0.74, 0.028), (0.362, 0, deck - 0.03), m.steel, g)
    for i in range(7):
        kit.box((0.66, 0.094, 0.045), (0, -0.3 + i * 0.1, deck + 0.012), m.wood_l if i % 2 else m.wood,
                parent, bevel=0.01)
    # щитовой бруствер
    for a in range(4):
        g = kit.empty("para", parent, rot=(0, 0, D(90 * a)))
        h = 0.14 if a in (1, 2) else 0.07
        for y in (-0.24, -0.08, 0.08, 0.24):
            kit.box((0.045, 0.14, h), (0.34, y, deck + h / 2 + 0.02), m.wood, g)
            kit.sphere(0.02, (0.368, y, deck + h / 2 + 0.02), m.steel, g)
        kit.box((0.06, 0.68, 0.028), (0.34, 0, deck + h + 0.03), m.iron, g)
    for ang, x in ((0, 0.0), (-90, 0.0)):
        g = kit.empty("banner", parent, rot=(0, 0, D(ang)))
        kit.extrude([(-0.085, deck - 0.02), (0.085, deck - 0.02), (0.085, 0.4), (0, 0.45), (-0.085, 0.4)],
                    0.016, (0.385, 0, 0), m.blue, g)
        kit.sphere(0.03, (0.4, 0, deck - 0.12), m.gold, g)
    flag(parent, -0.34, -0.34, deck + 0.05, 0.42)
    return deck + 0.035


def stock_body(parent, s, length, m, nose_mat):
    kit.box((length, 0.085 * s, 0.075 * s), (0.04, 0, 0), m.wood, parent, bevel=0.018)
    kit.box((0.14, 0.1 * s, 0.09 * s), (-0.19, 0, -0.012), m.wood_d, parent, bevel=0.022)
    kit.box((0.055, 0.115 * s, 0.1 * s), (0.27 * s, 0, 0), nose_mat, parent, bevel=0.015)


def pedestal(parent, z, mat, r=0.06, h=0.22, x=0.02):
    m = M()
    kit.cyl(r * 1.5, 0.05, (x, 0, z + 0.025), m.wood_d, parent)
    kit.cone(r, r * 0.65, h, (x, 0, z + 0.02 + h / 2), mat, parent)


def crossbow2_weapon(parent, level, z):
    m = M()
    s = 1.26
    pedestal(parent, z, m.iron, 0.065)
    carriage = kit.empty("carriage", parent)
    stock = kit.empty("stock", carriage, (0.02, 0, z + 0.26))
    stock_body(stock, s, 0.54 * s, m, m.steel)
    bow = Bow(stock, 0.29 * s, 0.45, 0.046, m.wood_d, m.steel)
    for y in (-1, 1):
        kit.box((0.06, 0.05, 0.06), (0.29 * s - 0.02, y * 0.14, 0.014), m.steel, stock, rot=(0, 0, D(-y * 6)))
    bolt = bolt_mesh(stock, 0.44 * s, 0.018, loc=(0.1, 0, 0.066))
    man = gunner(parent, z, helmet=True)

    def set_recoil(recoil):
        carriage.location.x = -0.065 if recoil else 0.0
        bow.set(not recoil, -0.05)
        set_hidden(bolt, recoil)
        dx = -0.065 if recoil else 0.0
        crew_pose(man, (0.35 + dx, 0.07, 0.245), (0.14 + dx, -0.075, 0.235),
                  lean=-6.0 if recoil else 13.0, dx=-0.02 if recoil else 0.0)

    return set_recoil


def crossbow3_weapon(parent, level, z):
    m = M()
    s = 1.24
    pedestal(parent, z, m.wood_d, 0.085)
    carriage = kit.empty("carriage", parent)
    stock = kit.empty("stock", carriage, (0.02, 0, z + 0.27))
    stock_body(stock, s, 0.58 * s, m, m.steel)
    # стальная рама вокруг плеч
    nose = 0.3 * s
    for y in (-1, 1):
        kit.box((0.055, 0.05, 0.19), (nose, y * 0.13, 0.015), m.steel, stock)
        kit.capsule((nose, y * 0.13, -0.05), (0.02, y * 0.05, -0.02), 0.018, 0.018, m.iron, stock)
    kit.box((0.06, 0.31, 0.035), (nose, 0, 0.105), m.iron, stock)
    bow = Bow(stock, nose + 0.005, 0.43, 0.04, m.steel, m.gold, root=0.13)
    # ворот: два больших колеса с рукоятями
    drum = kit.empty("windlass", stock, (-0.2, 0, -0.01))
    kit.cyl(0.04, 0.27, (0, 0, 0), m.iron, drum, rot=(D(90), 0, 0))
    wheels = []
    for y in (-1, 1):
        wheels.append(wheel(drum, (0, y * 0.135, 0), 0.105, spokes=6, rim=m.iron, hub=m.gold, thick=0.035))
    kit.tube([(-0.2, 0, 0.03), (-0.06, 0, 0.045)], 0.009, m.rope, stock)
    bolt = bolt_mesh(stock, 0.46 * s, 0.021, loc=(0.11, 0, 0.068))
    man = gunner(parent, z, helmet=True, pos=(-0.34, 0.0))

    def set_recoil(recoil):
        carriage.location.x = -0.05 if recoil else 0.0
        bow.set(not recoil, -0.06)
        set_hidden(bolt, recoil)
        for w in wheels:
            w.rotation_euler = (0, D(35) if recoil else 0, 0)
        dx = -0.05 if recoil else 0.0
        crew_pose(man, (0.14 + dx, 0.12, 0.26), (0.14 + dx, -0.12, 0.26),
                  lean=0.0 if recoil else 14.0, dx=-0.02 if recoil else 0.0)

    return set_recoil


def burst_base(parent, level):
    """Квадратная каменная башня с угловыми зубцами."""
    rng = random.Random(5)
    m = M()
    deck = stone_block(parent, 0.37, 0.66, 5, rng)
    kit.box((0.8, 0.8, 0.035), (0, 0, deck - 0.075), m.gold, parent)
    kit.box((0.83, 0.83, 0.065), (0, 0, deck - 0.02), m.stones[1], parent, bevel=0.015)
    kit.box((0.66, 0.66, 0.02), (0, 0, deck + 0.018), m.wood, parent)
    for sx in (1, -1):
        for sy in (1, -1):
            kit.box((0.17, 0.17, 0.17), (sx * 0.34, sy * 0.34, deck + 0.095), rng.choice(m.stones), parent,
                    bevel=0.025)
            kit.cone(0.13, 0.0, 0.1, (sx * 0.34, sy * 0.34, deck + 0.23), m.blue, parent, seg=4,
                     rot=(0, 0, D(45)))
            kit.sphere(0.022, (sx * 0.34, sy * 0.34, deck + 0.29), m.gold, parent)
    dark = kit.mat(PAL["black"], "flat")
    for ang in (0, -90):
        g = kit.empty("front", parent, rot=(0, 0, D(ang)))
        for y in (-0.19, 0.19):
            kit.box((0.02, 0.045, 0.16), (0.372, y, 0.36), dark, g)
        kit.extrude([(-0.09, 0.6), (0.09, 0.6), (0.09, 0.24), (0, 0.31), (-0.09, 0.24)], 0.016,
                    (0.388, 0, 0), m.blue, g)
        for y in (-0.045, 0.0, 0.045):
            kit.box((0.012, 0.016, 0.17), (0.401, y, 0.45), m.gold, g)
    return deck + 0.025


def burst_weapon(parent, level, z):
    """Многозарядный: широкий лук и барабан болтов."""
    m = M()
    pedestal(parent, z, m.iron, 0.08)
    carriage = kit.empty("carriage", parent)
    stock = kit.empty("stock", carriage, (0.02, 0, z + 0.25))
    stock_body(stock, 1.35, 0.68, m, m.gold)
    bow = Bow(stock, 0.37, 0.45, 0.042, m.steel, m.gold, z=-0.02)
    drum = kit.empty("drum", stock, (0.07, 0, 0.155))
    spin = kit.empty("spin", drum)
    kit.cyl(0.12, 0.23, (0, 0, 0), m.wood_l, spin, rot=(0, D(90), 0), seg=12)
    for x in (-0.11, 0.11):
        kit.cyl(0.133, 0.035, (x, 0, 0), m.gold, spin, rot=(0, D(90), 0))
    kit.sphere(0.045, (-0.13, 0, 0), m.iron, spin)
    tips = []
    for i in range(6):
        a = D(60 * i + 90)
        tips.append(bolt_mesh(spin, 0.34, 0.017, loc=(0.1, math.cos(a) * 0.082, math.sin(a) * 0.082)))
    for y in (-1, 1):
        kit.box((0.05, 0.035, 0.18), (0.07, y * 0.13, 0.085), m.iron, stock)
    man = gunner(parent, z, helmet=True, plume=True, pos=(-0.33, 0.0))

    def set_recoil(recoil):
        carriage.location.x = -0.05 if recoil else 0.0
        bow.set(not recoil, -0.02)
        spin.rotation_euler = (D(30) if recoil else 0.0, 0, 0)
        set_hidden(tips[0], recoil)
        dx = -0.05 if recoil else 0.0
        crew_pose(man, (0.2 + dx, 0.13, 0.27), (0.13 + dx, -0.12, 0.24),
                  lean=-5.0 if recoil else 12.0, dx=-0.02 if recoil else 0.0)

    return set_recoil


def split_base(parent, level):
    """Круглая башня с широкой деревянной галереей на подкосах."""
    rng = random.Random(6)
    m = M()
    deck = 0.72
    kit.cyl(0.29, 0.6, (0, 0, 0.3), m.core, parent, seg=28)
    brick_ring(parent, 0.4, 0.06, 0.12, 11, m.stones, rng=rng)
    for row in range(4):
        brick_ring(parent, 0.33, 0.18 + row * 0.11, 0.11, 9, m.stones, offset=0.5 * (row % 2), rng=rng)
    units.ring(parent, 0.33, 0.56, 0.018, m.gold)
    for i in range(10):
        a = 2 * math.pi * i / 10
        c, s = math.cos(a), math.sin(a)
        kit.capsule((c * 0.31, s * 0.31, 0.48), (c * 0.46, s * 0.46, deck - 0.05), 0.026, 0.026, m.wood_d, parent)
    kit.lathe([(0.33, deck - 0.08), (0.49, deck - 0.05), (0.49, deck + 0.02), (0, deck + 0.022)],
              material=m.wood, parent=parent, seg=10)
    for i in range(10):
        a = 2 * math.pi * (i + 0.5) / 10
        g = kit.empty("pal", parent, rot=(0, 0, a))
        kit.box((0.05, 0.2, 0.13), (0.455, 0, deck + 0.075), m.wood_l if i % 2 else m.wood, g, bevel=0.012)
        kit.box((0.065, 0.215, 0.028), (0.455, 0, deck + 0.15), m.gold, g, bevel=0.008)
    dark = kit.mat(PAL["black"], "flat")
    for ang in (-12, -92):
        g = kit.empty("win", parent, rot=(0, 0, D(ang)))
        kit.box((0.02, 0.055, 0.15), (0.332, 0, 0.34), dark, g)
    for ang in (-52, 20):
        g = kit.empty("banner", parent, rot=(0, 0, D(ang)))
        kit.extrude([(-0.09, deck - 0.03), (0.09, deck - 0.03), (0.09, 0.36), (0, 0.42), (-0.09, 0.36)],
                    0.016, (0.485, 0, 0), m.blue, g)
        kit.sphere(0.032, (0.498, 0, 0.56), m.gold, g)
    return deck + 0.025


def split_weapon(parent, level, z):
    """Два расходящихся арбалета на общем коромысле."""
    m = M()
    pedestal(parent, z, m.iron, 0.075, x=0.0)
    carriage = kit.empty("carriage", parent)
    kit.box((0.09, 0.45, 0.06), (0.03, 0, z + 0.23), m.gold, carriage)
    bows, bolts = [], []
    for side in (1, -1):
        stock = kit.empty("stock", carriage, (0.1, side * 0.215, z + 0.285), (0, 0, D(side * 34)))
        stock_body(stock, 1.0, 0.52, m, m.gold)
        bows.append(Bow(stock, 0.27, 0.235, 0.034, m.steel, m.gold))
        bolts.append(bolt_mesh(stock, 0.42, 0.017, loc=(0.1, 0, 0.058)))
    man = gunner(parent, z, helmet=True, plume=True, pos=(-0.27, 0.0))

    def set_recoil(recoil):
        carriage.location.x = -0.055 if recoil else 0.0
        for bow, bolt in zip(bows, bolts):
            bow.set(not recoil, -0.05)
            set_hidden(bolt, recoil)
        dx = -0.055 if recoil else 0.0
        crew_pose(man, (0.2 + dx, 0.15, 0.27), (0.2 + dx, -0.15, 0.27),
                  lean=-5.0 if recoil else 12.0, dx=-0.02 if recoil else 0.0)

    return set_recoil


# ---------------------------------------------------------------- баллисты

def ground_pad(parent, half, m, rng):
    """Дощатый настил на лежнях у самой земли."""
    for x in (-half + 0.08, half - 0.08):
        kit.box((0.09, half * 2, 0.05), (x, 0, 0.025), m.wood_d, parent)
    n = int(round(half * 2 / 0.115))
    w = half * 2 / n
    for i in range(n):
        kit.box((half * 2 + rng.uniform(-0.03, 0.02), w * 0.9, 0.035), (0, -half + w * (i + 0.5), 0.065),
                m.wood if i % 2 else m.wood_l, parent, bevel=0.01)
    return 0.083


def ballista_base(parent, key):
    rng = random.Random(11)
    m = M()
    if key == "1":
        kit.cyl(0.42, 0.025, (0, 0, 0.012), m.soil, parent, seg=14)
        for i in range(9):
            a = 2 * math.pi * i / 9
            kit.sphere(0.035 + rng.uniform(0, 0.02), (math.cos(a) * 0.42, math.sin(a) * 0.42, 0.02),
                       rng.choice(m.stones), parent, scale=(1, 1, 0.65))
        flag(parent, 0.34, 0.34, 0.0, 0.46)
        return 0.025
    if key == "2":
        z = ground_pad(parent, 0.4, m, rng)
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.11, 0.11, 0.12), (sx * 0.38, sy * 0.38, 0.06), m.wood_d, parent)
                kit.box((0.13, 0.13, 0.035), (sx * 0.38, sy * 0.38, 0.13), m.steel, parent)
        flag(parent, 0.38, 0.38, 0.12, 0.42)
        return z
    if key == "3":
        z = stone_block(parent, 0.42, 0.13, 1, rng)
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.12, 0.12, 0.06), (sx * 0.39, sy * 0.39, z + 0.03), m.steel, parent)
        flag(parent, 0.39, 0.39, z, 0.46)
        return z
    if key == "4":
        z = stone_block(parent, 0.43, 0.24, 2, rng, gold=True)
        flag(parent, 0.43, 0.43, z, 0.46, m.gold)
        flag(parent, -0.43, -0.43, z, 0.34, m.gold)
        return z
    if key == "siege":
        z = stone_block(parent, 0.44, 0.34, 3, rng, gold=True)
        for a in range(4):
            g = kit.empty("butt", parent, rot=(0, 0, D(90 * a)))
            kit.box((0.09, 0.22, 0.3), (0.46, 0, 0.14), m.stones[0], g, taper=0.6, bevel=0.025)
        for ang in (0, -90):
            g = kit.empty("banner", parent, rot=(0, 0, D(ang)))
            kit.extrude([(-0.08, z - 0.02), (0.08, z - 0.02), (0.08, 0.1), (0, 0.15), (-0.08, 0.1)],
                        0.016, (0.51, 0, 0), m.blue, g)
            kit.sphere(0.028, (0.525, 0, z - 0.11), m.gold, g)
        flag(parent, 0.44, 0.44, z, 0.55, m.gold)
        return z
    # rapid: круглая поворотная площадка
    kit.cyl(0.4, 0.17, (0, 0, 0.085), m.core, parent, seg=28)
    brick_ring(parent, 0.43, 0.08, 0.16, 13, m.stones, rng=rng)
    kit.cyl(0.43, 0.035, (0, 0, 0.18), m.wood_d, parent, seg=28)
    units.ring(parent, 0.425, 0.19, 0.022, m.gold)
    for i in range(12):
        a = 2 * math.pi * i / 12
        kit.sphere(0.022, (math.cos(a) * 0.36, math.sin(a) * 0.36, 0.205), m.iron, parent)
    # запасные болты в стойке
    for i in range(3):
        kit.capsule((-0.3 + i * 0.05, 0.3 + i * 0.01, 0.19), (-0.32 + i * 0.05, 0.32, 0.52), 0.013, 0.013,
                    m.shaft, parent)
        kit.cone(0.032, 0.0, 0.09, (-0.32 + i * 0.05, 0.32, 0.56), m.steel, parent, seg=4)
    flag(parent, 0.3, 0.3, 0.19, 0.42)
    return 0.2


def torsion(parent, x, y, z, r, h, m, frame_mat, cap_mat):
    """Торсионный барабан: жгут канатов между железными шайбами."""
    kit.cyl(r, h, (x, y, z), m.rope, parent, seg=14)
    for i in range(-2, 3):
        units.ring(kit.empty("turn", parent, (x, y, z + i * h * 0.17)), r, 0.0, 0.009, m.leather)
    for s in (1, -1):
        kit.cyl(r * 1.3, 0.04, (x, y, z + s * (h / 2 + 0.01)), cap_mat, parent, seg=14)
        kit.cyl(r * 0.45, 0.05, (x, y, z + s * (h / 2 + 0.045)), m.iron_d, parent, seg=8)
    kit.box((0.055, 0.05, h + 0.02), (x - 0.01, y + math.copysign(r + 0.02, y), z), frame_mat, parent)


BALLISTA = {
    #        длина, высота ложа, разнос торсионов, r, h торсиона, полуразмах, толщина болта
    "1":     dict(L=0.86, h=0.27, ty=0.145, tr=0.062, th=0.2, half=0.42, br=0.026),
    "2":     dict(L=0.94, h=0.29, ty=0.165, tr=0.072, th=0.23, half=0.47, br=0.029),
    "3":     dict(L=0.98, h=0.31, ty=0.17, tr=0.075, th=0.25, half=0.49, br=0.03),
    "4":     dict(L=1.02, h=0.31, ty=0.18, tr=0.084, th=0.27, half=0.52, br=0.033),
    "siege": dict(L=1.14, h=0.36, ty=0.21, tr=0.1, th=0.34, half=0.62, br=0.038),
    "rapid": dict(L=0.76, h=0.27, ty=0.14, tr=0.058, th=0.2, half=0.37, br=0.022),
}


def ballista_weapon(parent, key, z):
    m = M()
    c = BALLISTA[key]
    L, h, ty = c["L"], z + c["h"], c["ty"]
    heavy = key in ("3", "4", "siege")
    rich = key in ("4", "siege")
    frame_mat = m.steel if key == "3" else (m.wood_d if key != "rapid" else m.wood)
    cap = m.gold if rich else (m.steel if key in ("2", "3", "rapid") else m.iron)
    front = L * 0.36
    # станок
    kit.cyl(0.13 if heavy else 0.1, 0.05, (-0.02, 0, z + 0.025), m.wood_d, parent)
    for y in (-1, 1):
        kit.capsule((0.16, y * 0.14, z + 0.04), (0.0, y * 0.05, h - 0.06), 0.035, 0.03, frame_mat, parent)
        kit.capsule((-0.24, y * 0.13, z + 0.04), (-0.04, y * 0.05, h - 0.06), 0.03, 0.028, frame_mat, parent)
        kit.box((0.5, 0.05, 0.055), (-0.05, y * 0.14, z + 0.05), frame_mat, parent)
    if key == "1":
        for y in (-1, 1):
            wheel(parent, (0.03, y * 0.25, z + 0.14), 0.14)
        kit.cyl(0.022, 0.52, (0.03, 0, z + 0.14), m.iron, parent, rot=(D(90), 0, 0))
    carriage = kit.empty("carriage", parent)
    stock = kit.empty("stock", carriage, (0.0, 0, h))
    back = front - L
    mid = (front + back) / 2
    kit.box((L, 0.11 if heavy else 0.095, 0.085), (mid, 0, -0.015), m.wood, stock, bevel=0.02)
    for y in (-1, 1):
        kit.box((L * 0.86, 0.028, 0.035), (mid - 0.02, y * 0.047, 0.035), m.steel if heavy else m.wood_d, stock)
    # голова с торсионами
    for y in (-1, 1):
        torsion(stock, front, y * ty, 0.01, c["tr"], c["th"], m, frame_mat, cap)
    wide = 2 * ty + 2 * c["tr"] + 0.08
    for s in (1, -1):
        kit.box((0.085, wide, 0.042), (front, 0, 0.01 + s * (c["th"] / 2 - 0.005)), frame_mat, stock)
    if key == "siege" or key == "4":
        for y in (-1, 1):
            kit.box((0.035, c["tr"] * 2.3, c["th"] * 0.82), (front + c["tr"] + 0.02, y * ty, 0.01),
                    m.steel, stock, taper=0.85)
            kit.sphere(0.032, (front + c["tr"] + 0.04, y * ty, 0.01), m.gold, stock)
    bow = Bow(stock, front + 0.015, c["half"], 0.055 if key == "siege" else 0.043,
              m.steel if heavy else m.wood_d, cap, root=ty, z=0.01, sweep=1.35)
    # лебёдка
    winch = kit.empty("winch", stock, (back + 0.08, 0, -0.01))
    big = key in ("3", "rapid")
    kit.cyl(0.05, 0.22, (0, 0, 0), m.wood_d, winch, rot=(D(90), 0, 0))
    spokes = []
    for y in (-1, 1):
        g = kit.empty("sp", winch, (0, y * 0.125, 0))
        if big:
            wheel(g, (0, 0, 0), 0.12, spokes=6, rim=m.iron, hub=m.gold, thick=0.032)
        else:
            for a in range(4):
                kit.capsule((0, 0, 0), (0.1 * math.cos(D(90 * a + 45)), 0, 0.1 * math.sin(D(90 * a + 45))),
                            0.016, 0.014, m.wood_l, g)
            kit.cyl(0.035, 0.04, (0, 0, 0), cap, g, rot=(D(90), 0, 0))
        spokes.append(g)
    cw = None
    if key == "siege":
        # противовес на цепях под хвостом
        cw = kit.empty("counter", stock, (back + 0.22, 0, -0.03))
        for y in (-1, 1):
            kit.tube([(0, y * 0.11, 0.02), (0, y * 0.11, -0.13)], 0.012, m.iron_d, cw)
        kit.box((0.24, 0.3, 0.17), (0, 0, -0.2), m.stones[0], cw, taper=1.12, bevel=0.03)
        for x in (-0.07, 0.07):
            kit.box((0.035, 0.34, 0.19), (x, 0, -0.2), m.iron, cw)
        kit.cyl(0.02, 0.26, (0, 0, 0.0), m.iron, cw, rot=(D(90), 0, 0))
    if key == "rapid":
        # магазин болтов
        kit.box((0.32, 0.19, 0.2), (-0.03, 0, 0.175), m.wood_l, stock, bevel=0.02)
        for x in (-0.17, 0.11):
            kit.box((0.04, 0.215, 0.22), (x, 0, 0.175), m.steel, stock)
        for i, y in enumerate((-0.062, 0.0, 0.062)):
            top = 0.44 - 0.035 * abs(i - 1)
            kit.capsule((-0.04, y, 0.26), (-0.06, y, top), 0.015, 0.015, m.shaft, stock)
            kit.cone(0.036, 0.0, 0.1, (-0.063, y, top + 0.04), m.steel, stock, seg=4)
    if key == "siege":
        blen = L * 1.05
        bolt = kit.empty("bolt", stock, (front + 0.14 - blen / 2, 0, 0.07))
        kit.cyl(c["br"], blen, (0, 0, 0), m.shaft, bolt, rot=(0, D(90), 0))
        kit.lathe([(c["br"] * 1.4, 0), (c["br"] * 2.7, 0.07), (0, 0.27)], (blen / 2 - 0.02, 0, 0),
                  m.steel, bolt, rot=(0, D(90), 0), seg=4, smooth=False)
        kit.cyl(c["br"] * 1.6, 0.05, (blen / 2 - 0.03, 0, 0), m.gold, bolt, rot=(0, D(90), 0))
        for ang in (0, 90):
            f = kit.empty("fl", bolt, (-blen / 2 + 0.09, 0, 0), (D(ang), 0, 0))
            kit.box((0.16, c["br"] * 5.2, 0.01), (0, 0, 0), m.blue, f, bevel=0.002)
    else:
        bolt = bolt_mesh(stock, L * 0.72, c["br"], loc=(front + 0.04 - L * 0.36, 0, 0.065))
    man = gunner(parent, z, helmet=key not in ("1",), plume=rich,
                 pos=(-0.27, -0.28 if key != "1" else -0.34), yaw=25)

    def set_recoil(recoil):
        carriage.location.x = -0.06 if recoil else 0.0
        nock = back + 0.2 if key != "siege" else back + 0.3
        bow.set(not recoil, nock)
        set_hidden(bolt, recoil)
        for g in spokes:
            g.rotation_euler = (0, D(40) if recoil else 0, 0)
        if cw:
            cw.location.z = -0.07 if recoil else -0.03
        crew_pose(man, (0.17, 0.09, 0.3), (0.13, -0.07, 0.27), lean=-6.0 if recoil else 14.0)

    return set_recoil, h + 0.06


# ---------------------------------------------------------------- катапульты

def brazier(parent, loc, m, k=1.0):
    g = kit.empty("brazier", parent, loc)
    for a in range(3):
        ang = D(120 * a)
        kit.capsule((math.cos(ang) * 0.09 * k, math.sin(ang) * 0.09 * k, 0), (0, 0, 0.14 * k), 0.014, 0.014,
                    m.iron_d, g)
    kit.lathe([(0.03 * k, 0.12 * k), (0.1 * k, 0.17 * k), (0.11 * k, 0.215 * k), (0.085 * k, 0.215 * k),
               (0, 0.18 * k)], material=m.iron, parent=g)
    flame(g, (0, 0, 0.21 * k), k)


def barrel(parent, loc, m, band, k=1.0):
    g = kit.empty("barrel", parent, loc)
    kit.lathe([(0.062 * k, 0), (0.082 * k, 0.09 * k), (0.062 * k, 0.18 * k), (0, 0.18 * k)],
              material=m.wood, parent=g)
    for z in (0.04, 0.14):
        units.ring(g, 0.073 * k, z * k, 0.012 * k, band)


def catapult_base(parent, key):
    rng = random.Random(21)
    m = M()
    if key in ("1", "2"):
        kit.cyl(0.45, 0.025, (0, 0, 0.012), m.soil, parent, seg=14)
        for i in range(10 if key == "2" else 6):
            a = 2 * math.pi * (i + 0.3) / (10 if key == "2" else 6)
            kit.sphere(0.042 + rng.uniform(0, 0.02), (math.cos(a) * 0.44, math.sin(a) * 0.44, 0.025),
                       rng.choice(m.stones), parent, scale=(1, 1, 0.7))
        for i in range(3):
            kit.sphere(0.058, (-0.36 + (i % 2) * 0.09, -0.3 - i * 0.03 + (i == 2) * 0.05,
                               0.07 + (i == 2) * 0.07), m.stones[2], parent, sub=1)
        if key == "2":
            for ang in (90, 180):
                g = kit.empty("fence", parent, rot=(0, 0, D(ang)))
                for i in range(7):
                    y = -0.36 + i * 0.12
                    h = 0.25 + 0.045 * (i % 2)
                    kit.cyl(0.043, h, (0.45, y, h / 2), m.wood if i % 2 else m.wood_d, g, seg=8)
                    kit.cone(0.043, 0.0, 0.07, (0.45, y, h + 0.035), m.wood_l, g, seg=8)
                kit.box((0.02, 0.84, 0.035), (0.4, 0, 0.18), m.steel, g)
        flag(parent, 0.35, 0.35, 0.0, 0.5)
        return 0.025
    if key == "3":
        z = ground_pad(parent, 0.43, m, rng)
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.13, 0.13, 0.1), (sx * 0.4, sy * 0.4, 0.05), rng.choice(m.stones), parent, bevel=0.03)
        flag(parent, 0.4, 0.4, 0.08, 0.5)
        return z
    z = stone_block(parent, 0.43, 0.22, 2, rng, gold=key == "4")
    if key == "4":
        brazier(parent, (-0.33, -0.33, z), m, 1.15)
        flag(parent, 0.43, 0.43, z, 0.5, m.gold)
    elif key == "tar":
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.11, 0.11, 0.3), (sx * 0.43, sy * 0.43, 0.15), m.black, parent, bevel=0.025)
                units.ring(kit.empty("band", parent, (sx * 0.43, sy * 0.43, 0)), 0.075, 0.27, 0.016,
                           glow("#e2661a", 0.55))
        # потёки смолы по кладке
        for ang in (0, -90):
            g = kit.empty("drip", parent, rot=(0, 0, D(ang)))
            for y, ln in ((-0.24, 0.13), (-0.17, 0.2), (0.16, 0.1), (0.22, 0.17)):
                kit.capsule((0.445, y, z - 0.01), (0.445, y, z - ln), 0.028, 0.02, m.tar, g)
        barrel(parent, (-0.32, -0.33, z), m, glow("#e2661a", 0.55))
        flag(parent, 0.43, 0.43, 0.28, 0.45)
    else:
        for sx in (1, -1):
            for sy in (1, -1):
                kit.box((0.115, 0.115, 0.07), (sx * 0.42, sy * 0.42, z + 0.035), m.red, parent)
        for ang in (0, -90):
            g = kit.empty("mark", parent, rot=(0, 0, D(ang)))
            for y in (-0.22, 0.0, 0.22):
                kit.extrude([(y - 0.075, 0.07), (y - 0.02, 0.07), (y + 0.075, 0.19), (y + 0.02, 0.19)], 0.016,
                            (0.438, 0, 0), m.red, g)
        barrel(parent, (-0.32, -0.33, z), m, m.red, 1.15)
        barrel(parent, (-0.14, -0.36, z), m, m.red)
        flag(parent, 0.42, 0.42, z + 0.05, 0.45)
    return z


def cup(parent, x, r, mat, rim):
    """Чаша на конце рычага, открыта в сторону -Z рычага."""
    g = kit.empty("cup", parent, (x, 0, 0), (D(180), 0, 0))
    kit.lathe([(0, -0.02), (r * 0.7, 0.0), (r, r * 0.6), (r * 0.82, r * 0.62), (r * 0.55, r * 0.22),
               (0, r * 0.14)], material=mat, parent=g)
    units.ring(g, r * 0.93, r * 0.58, 0.016, rim)
    return g


def missile(parent, key, loc, r, m):
    """Снаряд: камень, огненное ядро, смола или пороховая бомба."""
    g = kit.empty("shot", parent, loc)
    rng = random.Random(7)
    if key == "tar":
        kit.sphere(r, (0, 0, 0), m.tar, g)
        for i in range(7):
            v = V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized()
            kit.sphere(r * 0.27, v * r * 0.86, glow("#ff7a1c", 0.9), g)
    elif key == "blast":
        kit.sphere(r, (0, 0, 0), m.black, g)
        for d in ((1, 0, 0), (0, 1, 0), (0, 0, 1), (.7, .7, 0), (.7, 0, .7), (0, .7, .7), (-.7, .7, 0),
                  (.7, -.7, 0)):
            for s in (1, -1):
                v = V(d).normalized() * s
                sp = kit.cone(r * 0.24, 0.0, r * 0.75, (0, 0, 0), m.steel, g, seg=6)
                kit.aim(sp, v * r * 0.9, v * r * 2)
                sp.location = v * r * 1.22
        units.ring(g, r * 0.99, 0.0, 0.016, m.red)
    else:
        kit.sphere(r, (0, 0, 0), m.iron_d, g, sub=2)
        for i in range(9):
            v = V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized()
            kit.sphere(r * 0.34, v * r * 0.78, glow("#ff4a00", 0.8), g, sub=2)
    return g


def catapult_weapon(parent, key, z):
    """Торсионная катапульта: вертикальный рычаг с чашей."""
    m = M()
    k = {"1": 0.92, "2": 1.0, "4": 1.08, "tar": 1.03, "blast": 1.08}[key]
    frame_mat = m.black if key == "tar" else (m.wood if key == "1" else m.wood_d)
    band = {"1": m.leather, "2": m.steel, "4": m.gold, "tar": glow("#e2661a", 0.55), "blast": m.red}[key]
    pivot = V((0.02, 0, z + 0.2 * k))
    L = 0.6 * k
    for y in (-1, 1):
        yy = y * 0.19 * k
        kit.box((0.74 * k, 0.085, 0.1), (0.0, yy, z + 0.09), frame_mat, parent, bevel=0.022)
        # стойки упора и подкосы
        kit.capsule((0.13 * k, yy, z + 0.12), (0.2 * k, yy, z + 0.57 * k), 0.048, 0.04, frame_mat, parent)
        kit.capsule((0.36 * k, yy, z + 0.12), (0.2 * k, yy, z + 0.46 * k), 0.032, 0.03, frame_mat, parent)
        for x in (-0.3, 0.3):
            kit.box((0.06, 0.1, 0.115), (x * k, yy, z + 0.09), band, parent)
        kit.sphere(0.042, (0.2 * k, yy, z + 0.6 * k), band, parent)
        kit.cyl(0.075 * k, 0.05, (pivot.x, y * 0.23 * k, pivot.z), m.steel if key != "1" else m.iron, parent,
                rot=(D(90), 0, 0), seg=10)
    for x in (-0.34, 0.34):
        kit.box((0.08, 0.38 * k, 0.07), (x * k, 0, z + 0.09), frame_mat, parent)
    # упор с подушкой и торсион
    kit.cyl(0.042, 0.42 * k, (0.2 * k, 0, z + 0.53 * k), frame_mat, parent, rot=(D(90), 0, 0))
    kit.cyl(0.062, 0.14 * k, (0.2 * k, 0, z + 0.53 * k), m.red if key == "blast" else m.leather, parent,
            rot=(D(90), 0, 0))
    kit.cyl(0.062 * k, 0.4 * k, pivot, m.rope, parent, rot=(D(90), 0, 0), seg=12)
    arm = kit.empty("arm", parent, pivot)
    kit.box((L, 0.07, 0.065), (L / 2, 0, 0), m.wood_l if key != "tar" else m.wood_d, arm, bevel=0.02)
    for x in (0.34, 0.66):
        kit.box((0.035, 0.085, 0.08), (L * x, 0, 0), band if key != "1" else m.iron, arm)
    r = 0.12 * k if key != "1" else 0.115
    cup(arm, L + r * 0.5, r, m.tar if key == "tar" else (m.iron if key != "1" else m.wood_d),
        band if key != "1" else m.iron)
    sr = r * (0.95 if key == "blast" else 0.82)
    shot = missile(arm, key, (L + r * 0.5, 0, -r * 0.82), sr, m)
    fire = None
    if key in ("1", "4"):
        fire = kit.empty("fire", parent)
        flame(fire, (0, 0, 0), 0.95 if key == "1" else 1.15)
    # вещи у станка
    if key == "tar":
        tarpot = kit.empty("tarpot", parent, (-0.08, -0.34, z))
        tarpot.scale = (0.78, 0.78, 0.9)
        pot = V((0, 0, 0))
        for a in range(3):
            ang = D(120 * a + 30)
            kit.sphere(0.045, pot + V((math.cos(ang) * 0.1, math.sin(ang) * 0.1, 0.02)), glow("#ff6a14", 1.2),
                       tarpot)
        flame(tarpot, pot + V((0.1, -0.05, 0)), 0.8)
        kit.lathe([(0.06, 0.04), (0.145, 0.09), (0.165, 0.17), (0.14, 0.26), (0.165, 0.29), (0.125, 0.29),
                   (0.12, 0.25), (0, 0.25)], pot, m.iron_d, tarpot)
        kit.cyl(0.122, 0.012, pot + V((0, 0, 0.268)), m.tar, tarpot)
        for dx, dy, br in ((0.04, 0.02, 0.038), (-0.05, -0.03, 0.028), (-0.02, 0.06, 0.022)):
            kit.sphere(br, pot + V((dx, dy, 0.275)), glow("#ff7a1c", 0.9), tarpot)
        kit.tube([pot + V((0.03, 0, 0.28)), pot + V((0.19, 0.06, 0.47))], 0.014, m.wood_l, tarpot)
    if key == "2":
        for y in (-1, 1):
            kit.box((0.2, 0.07, 0.11), (-0.24, y * 0.27, z + 0.08), m.stones[0], parent, bevel=0.02)
            kit.box((0.04, 0.085, 0.125), (-0.24, y * 0.27, z + 0.08), m.iron, parent)
    man = gunner(parent, z, helmet=key != "1", plume=key in ("4", "blast"),
                 pos=(-0.22 * k, 0.36) if key == "tar" else (-0.17 * k, -0.35), yaw=-20 if key == "tar" else 20)

    def set_recoil(recoil):
        th = D(68) if recoil else D(142)
        arm.rotation_euler = (0, -th, 0)
        set_hidden(shot, recoil)
        if fire:
            d = V((math.cos(th), 0, math.sin(th)))
            n = V((math.sin(th), 0, -math.cos(th)))
            fire.location = pivot + d * (L + r * 0.5) + n * (r * 1.15)
            set_hidden(fire, recoil)
        crew_pose(man, (0.15, 0.09, 0.27), (0.13, -0.08, 0.24), lean=-8.0 if recoil else 16.0)

    return set_recoil, pivot.z + L


def trebuchet_weapon(parent, key, z):
    m = M()
    pivot = V((0.04, 0, z + 0.62))
    L, Ls = 0.66, 0.27
    for y in (-1, 1):
        yy = y * 0.22
        kit.box((0.76, 0.08, 0.09), (0.0, yy, z + 0.045), m.wood_d, parent, bevel=0.02)
        for x in (-0.27, 0.33):
            kit.capsule((x, yy, z + 0.07), (pivot.x, yy * 0.75, pivot.z), 0.048, 0.04, m.wood, parent)
        kit.capsule((-0.13, yy * 0.9, z + 0.31), (0.19, yy * 0.9, z + 0.31), 0.025, 0.025, m.wood_d, parent)
        kit.cyl(0.062, 0.045, (pivot.x, y * 0.19, pivot.z), m.steel, parent, rot=(D(90), 0, 0))
        for x in (-0.3, 0.3):
            kit.box((0.07, 0.1, 0.11), (x, yy, z + 0.05), m.steel, parent)
    for x in (-0.33, 0.35):
        kit.box((0.075, 0.46, 0.065), (x, 0, z + 0.04), m.wood_d, parent)
    kit.cyl(0.028, 0.42, pivot, m.iron, parent, rot=(D(90), 0, 0))
    arm = kit.empty("arm", parent, pivot)
    kit.box((L + Ls, 0.07, 0.072), ((L - Ls) / 2, 0, 0), m.wood_l, arm, bevel=0.02)
    for x in (-Ls + 0.03, 0.1, 0.4):
        kit.box((0.038, 0.09, 0.09), (x, 0, 0), m.steel, arm)
    cup(arm, L + 0.06, 0.11, m.leather, m.iron)
    shot = missile(arm, "2" if key != "3" else "stone", (L + 0.06, 0, -0.09), 0.09, m)
    weight = kit.empty("weight", parent)
    for y in (-1, 1):
        kit.capsule((0, y * 0.085, 0), (0, y * 0.085, -0.13), 0.022, 0.022, m.wood_d, weight)
    kit.box((0.25, 0.28, 0.2), (0, 0, -0.21), m.wood_d, weight, taper=1.12, bevel=0.025)
    for x in (-0.08, 0.08):
        kit.box((0.035, 0.32, 0.22), (x, 0, -0.21), m.iron, weight)
    for i, (x, y) in enumerate(((-0.05, -0.06), (0.06, 0.03), (-0.02, 0.08))):
        kit.sphere(0.07, (x, y, -0.09), m.stones[i], weight, sub=1)
    man = gunner(parent, z, helmet=True, pos=(-0.25, -0.38), yaw=30)

    def set_recoil(recoil):
        th = D(72) if recoil else D(194)
        arm.rotation_euler = (0, -th, 0)
        set_hidden(shot, recoil)
        weight.location = pivot - V((math.cos(th), 0, math.sin(th))) * Ls
        crew_pose(man, (0.15, 0.09, 0.28), (0.13, -0.08, 0.25), lean=-8.0 if recoil else 16.0)

    return set_recoil, pivot.z + L * 0.9


TOWERS = {
    "crossbow_1": dict(family="crossbow", level=1, base=crossbow_base, weapon=crossbow_weapon, shadow=0.46),
    "crossbow_2": dict(family="crossbow", level=2, base=crossbow2_base, weapon=crossbow2_weapon, shadow=0.48),
    "crossbow_3": dict(family="crossbow", level=3, base=crossbow3_base, weapon=crossbow3_weapon, shadow=0.53),
    "crossbow_4": dict(family="crossbow", level=4, base=crossbow_base, weapon=crossbow_weapon, shadow=0.54),
    "crossbow_burst": dict(family="crossbow", level=5, base=burst_base, weapon=burst_weapon, shadow=0.55),
    "crossbow_split": dict(family="crossbow", level=5, base=split_base, weapon=split_weapon, shadow=0.55),
}
_SHADOWS = {"1": 0.5, "2": 0.52, "3": 0.56, "4": 0.58, "siege": 0.62, "rapid": 0.52, "tar": 0.58, "blast": 0.58}
for _family, _keys, _base, _weapon in (
        ("ballista", ("1", "2", "3", "4", "siege", "rapid"), ballista_base, ballista_weapon),
        ("catapult", ("1", "2", "3", "4", "tar", "blast"), catapult_base, catapult_weapon)):
    for _key in _keys:
        TOWERS["%s_%s" % (_family, _key)] = dict(
            family=_family, level=int(_key) if _key.isdigit() else 5, key=_key, base=_base,
            weapon=trebuchet_weapon if (_family, _key) == ("catapult", "3") else _weapon,
            shadow=_SHADOWS[_key])

ICONS = {"tower_crossbow": "crossbow_1", "tower_ballista": "ballista_1", "tower_catapult": "catapult_1"}
ICONS.update({"tower_" + n: n for n, t in TOWERS.items() if t["level"] == 5})
ICON_DIR = {"crossbow": 1, "ballista": 1, "catapult": 15}


def build(name, draft, scale, frame=FRAME, anchor=ANCHOR):
    """Сцена с башней: (spec, base, weapon, deck, set_recoil, высота выстрела)."""
    spec = TOWERS[name]
    kit.init(samples=8 if draft else 40)
    base = kit.empty("base")
    arg = spec.get("key", spec["level"])
    deck = spec["base"](base, arg)
    weapon = kit.empty("weapon")
    made = spec["weapon"](weapon, arg, deck)
    set_recoil, muzzle = made if isinstance(made, tuple) else (made, deck + 0.25)
    kit.frame(int(frame[0] * scale), int(frame[1] * scale), (int(anchor[0] * scale), int(anchor[1] * scale)),
              ppu=kit.PPU * scale)
    return spec, base, weapon, deck, set_recoil, muzzle


def render_tower(name, draft=False, preview=None, scale=1.0):
    """preview = [(направление, откат)] — вернуть основание и кадры без записи."""
    start = time.time()
    spec, base, weapon, deck, set_recoil, muzzle = build(name, draft, scale)
    anchor = (int(ANCHOR[0] * scale), int(ANCHOR[1] * scale))
    base_obs, weapon_obs = kit.descendants(base), kit.descendants(weapon)

    def show(obs, visible):
        for o in obs:
            o.hide_render = not visible

    show(weapon_obs, False)
    base_img = kit.grade(kit.render(), saturation=1.06, gain=1.03)
    base_img = kit.ground_shadow(base_img, anchor, rx=spec["shadow"], alpha=0.5, offset=(0.09, 0.02),
                                 ppu=kit.PPU * scale)
    show(weapon_obs, True)
    for o in base_obs:
        o.is_holdout = True

    def shot(k, recoil):
        weapon.rotation_euler = (0, 0, kit.heading(k, DIRS))
        set_recoil(recoil)
        return kit.grade(kit.render(), saturation=1.06, gain=1.03)

    if preview:
        return base_img, [shot(*p) for p in preview]
    rows = [[shot(k, False), shot(k, True)] for k in range(DIRS)]
    height = muzzle * kit.PPU * math.cos(kit.ELEV) * kit.SPRITE_SCALE
    for part, grid, extra in (("base", [[base_img]], {}),
                              ("weapon", rows, {"anims": {"aim": [0, 1], "attack": [1, 1]}})):
        sheet, meta = kit.pack_sheet(grid, anchor, family=spec["family"], level=spec["level"],
                                     muzzle_lift=round(height, 1), **extra)
        key = "towers/%s_%s" % (name, part)
        kit.save_png(sheet, key + ".png")
        kit.atlas_put(key, meta)
        print(key, sheet.size, meta["frame"])
    print("%s: %.0f с" % (name, time.time() - start))


def render_icon(icon, draft=False):
    """Значок 160x160: башня целиком, три четверти, без тени."""
    name = ICONS[icon]
    spec, base, weapon, deck, set_recoil, muzzle = build(name, draft, 1.6)
    weapon.rotation_euler = (0, 0, kit.heading(ICON_DIR[spec["family"]], DIRS))
    set_recoil(False)
    img = kit.grade(kit.render(), saturation=1.1, gain=1.06)
    img = img.crop(kit.bbox(img))
    k = 154.0 / max(img.size)
    img = kit.premul_resize(img, (round(img.width * k), round(img.height * k)))
    out = Image.new("RGBA", (160, 160))
    out.paste(img, ((160 - img.width) // 2, (160 - img.height) // 2))
    kit.save_png(kit.bleed(out), "icons/%s.png" % icon)
    print("icons/%s.png" % icon)


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--icons" in sys.argv:
        for icon in args or list(ICONS):
            render_icon(icon, draft="--draft" in sys.argv)
    else:
        for tower in args or list(TOWERS):
            render_tower(tower, draft="--draft" in sys.argv)
