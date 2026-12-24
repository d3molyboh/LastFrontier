"""Спрайты башен. Запуск: python art/towers.py [--draft] [crossbow_1 crossbow_4 ...]

assets/towers/<семейство>_<ключ>_base.png   — основание, 1 кадр;
assets/towers/<семейство>_<ключ>_weapon.png — орудие: 16 строк-направлений,
столбцы aim (взведено) и attack (откат). Опора у обоих листов — центр клетки
на земле: игра рисует основание, затем орудие в той же точке. Части орудия,
закрытые основанием (зубцы, столбы), уже вырезаны (основание — holdout).

КАК ДОБАВИТЬ БАШНЮ. base(level) строит основание под объектом "base" и
возвращает высоту настила; weapon(level, z) строит орудие смотрящим вдоль +X
под объектом "weapon" и возвращает set_recoil(bool). Запись — в TOWERS.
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

FRAME = (340, 360)
ANCHOR = (170, 260)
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


TOWERS = {
    "crossbow_1": dict(family="crossbow", level=1, base=crossbow_base, weapon=crossbow_weapon, shadow=0.46),
    "crossbow_4": dict(family="crossbow", level=4, base=crossbow_base, weapon=crossbow_weapon, shadow=0.54),
}


def render_tower(name, draft=False, preview=None):
    """preview = [(направление, откат)] — вернуть основание и кадры без записи."""
    spec = TOWERS[name]
    start = time.time()
    kit.init(samples=10 if draft else 40)
    base = kit.empty("base")
    deck = spec["base"](base, spec["level"])
    weapon = kit.empty("weapon")
    set_recoil = spec["weapon"](weapon, spec["level"], deck)
    kit.frame(FRAME[0], FRAME[1], ANCHOR)
    base_obs, weapon_obs = kit.descendants(base), kit.descendants(weapon)

    def show(obs, visible):
        for o in obs:
            o.hide_render = not visible

    show(weapon_obs, False)
    base_img = kit.grade(kit.render(), saturation=1.06, gain=1.03)
    base_img = kit.ground_shadow(base_img, ANCHOR, rx=spec["shadow"], alpha=0.5, offset=(0.09, 0.02))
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
    height = (deck + 0.25) * kit.PPU * math.cos(kit.ELEV) * kit.SPRITE_SCALE
    for part, grid, extra in (("base", [[base_img]], {}),
                              ("weapon", rows, {"anims": {"aim": [0, 1], "attack": [1, 1]}})):
        sheet, meta = kit.pack_sheet(grid, ANCHOR, family=spec["family"], level=spec["level"],
                                     muzzle_lift=round(height, 1), **extra)
        key = "towers/%s_%s" % (name, part)
        kit.save_png(sheet, key + ".png")
        kit.atlas_put(key, meta)
        print(key, sheet.size, meta["frame"])
    print("%s: %.0f с" % (name, time.time() - start))


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    for tower in args or list(TOWERS):
        render_tower(tower, draft="--draft" in sys.argv)
