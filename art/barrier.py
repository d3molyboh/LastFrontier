"""Спрайты «Заставы»: деревянные ворота поперёк дороги. Запуск:
    python art/barrier.py [--draft] [--icons] [barrier_1_x ...]

assets/towers/barrier_<уровень>_<ось>.png — один лист: столбцы closed, open.
Ось x|y — направление дороги в клетках поля, створки стоят поперёк неё. Враги
идут по оси в обе стороны, поэтому шипы торчат с обеих сторон; открытые створки
отведены в сторону +оси. Опора — центр клетки на земле. --icons — только значок
assets/icons/tower_barrier.png.
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
import towers  # noqa: E402
from PIL import Image  # noqa: E402

D = math.radians
HALF = 0.4          # от центра дороги до оси столба: вся ширина около 0.9 клетки
LEAF = 0.325        # ширина створки
LEAF_MID = 0.27     # середина створки по высоте (muzzle_lift)
AXES = {"x": 0, "y": 2}  # направление из 8 для поворота модели
NAMES = ["barrier_%d_%s" % (level, axis) for level in (1, 2, 3) for axis in AXES]


def spike(parent, x, y, z, side, length, r, mat):
    """Шип вдоль дороги, side = +1 | -1."""
    kit.cone(r, 0.0, length, (x + side * length / 2, y, z), mat, parent, rot=(0, D(90 * side), 0),
             seg=8, bevel=0)


def leaf(parent, level, m):
    """Створка от петли (0,0,0) в сторону +Y."""
    stakes = 4
    w = LEAF / stakes
    for i in range(stakes):
        y = w * (i + 0.5)
        top = 0.45 + (0.035 if i % 2 else 0.0)
        kit.cyl(w * 0.45, top - 0.05, (0, y, 0.05 + (top - 0.05) / 2), m.wood_l if i % 2 else m.wood,
                parent, seg=8)
        kit.cone(w * 0.45, 0.0, 0.1, (0, y, top + 0.05), m.shaft, parent, seg=8, bevel=0)
    for side in (1, -1):
        for z in (0.14, 0.37):
            band = m.wood_d if level == 1 else m.iron
            kit.box((0.028, LEAF, 0.055), (side * 0.043, LEAF / 2, z), band, parent, bevel=0.008)
            if level == 3:
                kit.box((0.012, LEAF, 0.016), (side * 0.06, LEAF / 2, z + 0.022), m.gold, parent,
                        bevel=0.004)
        if level == 1:
            kit.capsule((side * 0.045, 0.03, 0.16), (side * 0.045, LEAF - 0.03, 0.35), 0.018, 0.018,
                        m.wood_d, parent)
        elif level == 2:
            for y in (0.09, 0.235):
                spike(parent, side * 0.05, y, 0.255, side, 0.15, 0.036, m.steel)
        else:
            for y, z in ((0.06, 0.14), (0.165, 0.14), (0.27, 0.14), (0.11, 0.37), (0.22, 0.37)):
                spike(parent, side * 0.055, y, z, side, 0.15, 0.034, m.steel)
            kit.sphere(0.042, (side * 0.05, LEAF * 0.5, 0.255), m.gold, parent, scale=(0.5, 1, 1))


def post(parent, level, y, m):
    base = 0.0
    if level == 3:
        kit.box((0.22, 0.2, 0.09), (0, y, 0.045), m.stones[0], parent, bevel=0.028)
        kit.box((0.18, 0.165, 0.09), (0, y, 0.13), m.stones[1], parent, bevel=0.028)
        base = 0.16
    top = 0.68
    kit.box((0.125, 0.125, top - base), (0, y, (top + base) / 2), m.wood, parent, bevel=0.022)
    if level == 1:
        kit.cone(0.092, 0.0, 0.11, (0, y, top + 0.05), m.wood_l, parent, seg=4, rot=(0, 0, D(45)))
        kit.cyl(0.082, 0.04, (0, y, 0.52), m.rope, parent, seg=10)
        return
    band = m.gold if level == 3 else m.iron
    for z in (0.53, top):
        kit.box((0.147, 0.147, 0.045), (0, y, z), band, parent, bevel=0.01)
    kit.cone(0.088, 0.0, 0.13, (0, y, top + 0.085), m.gold if level == 3 else m.steel, parent, seg=4,
             rot=(0, 0, D(45)))
    if level == 3:
        out = math.copysign(1.0, y)
        for side in (1, -1):
            spike(parent, side * 0.06, y + out * 0.01, 0.34, side, 0.13, 0.033, m.steel)


def build(name, draft, scale):
    """Сцена с заставой: (уровень, set_open)."""
    _, level, axis = name.split("_")
    level = int(level)
    kit.init(samples=8 if draft else 40)
    m = towers.M()
    root = kit.empty("barrier", rot=(0, 0, kit.heading(AXES[axis], 8)))
    hinges = []
    for side in (1, -1):
        post(root, level, side * HALF, m)
        # створка растёт от петли к середине дороги
        hinge = kit.empty("hinge", root, (0, side * (HALF - 0.065), 0))
        body = kit.empty("leaf", hinge, rot=(0, 0, D(180) if side > 0 else 0.0))
        leaf(body, level, m)
        hinges.append((side, hinge))
    if level == 3:
        # вымпел на дальнем от камеры столбе
        x, y = (0.0, HALF) if axis == "x" else (-HALF, 0.0)
        towers.flag(None, x, y, 0.74, 0.26, m.gold)
    kit.frame(int(towers.FRAME[0] * scale), int(towers.FRAME[1] * scale),
              (int(towers.ANCHOR[0] * scale), int(towers.ANCHOR[1] * scale)), ppu=kit.PPU * scale)

    def set_open(opened):
        for side, hinge in hinges:
            hinge.rotation_euler = (0, 0, D(side * 94) if opened else 0.0)

    return level, set_open


def shadow(img, axis):
    """Тень как у башен, но вытянутая вдоль линии ворот (на экране под 26.6°)."""
    blank = Image.new("RGBA", img.size)
    soft = kit.ground_shadow(blank, towers.ANCHOR, rx=0.5, ry=0.3, alpha=0.5, offset=(0.05, 0.0))
    tilt = math.degrees(math.atan(0.5))
    soft = soft.rotate(tilt if axis == "x" else -tilt, resample=Image.BICUBIC, center=towers.ANCHOR)
    soft.alpha_composite(img)
    return soft


def render_barrier(name, draft=False):
    start = time.time()
    level, set_open = build(name, draft, 1.0)
    row = []
    for opened in (False, True):
        set_open(opened)
        row.append(shadow(kit.grade(kit.render(), saturation=1.06, gain=1.03), name[-1]))
    height = LEAF_MID * kit.PPU * math.cos(kit.ELEV) * kit.SPRITE_SCALE
    sheet, meta = kit.pack_sheet([row], towers.ANCHOR, anims={"closed": [0, 1], "open": [1, 1]},
                                 family="barrier", level=level, muzzle_lift=round(height, 1))
    key = "towers/%s" % name
    kit.save_png(sheet, key + ".png")
    kit.atlas_put(key, meta)
    print(key, sheet.size, meta["frame"], "%.0f с" % (time.time() - start))


def render_icon(draft=False):
    """Значок как у башен: уровень I целиком, 160x160, без тени."""
    build("barrier_1_x", draft, 1.6)
    img = kit.grade(kit.render(), saturation=1.1, gain=1.06)
    img = img.crop(kit.bbox(img))
    k = 154.0 / max(img.size)
    img = kit.premul_resize(img, (round(img.width * k), round(img.height * k)))
    out = Image.new("RGBA", (160, 160))
    out.paste(img, ((160 - img.width) // 2, (160 - img.height) // 2))
    kit.save_png(kit.bleed(out), "icons/tower_barrier.png")
    print("icons/tower_barrier.png")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    draft = "--draft" in sys.argv
    if "--icons" not in sys.argv:
        for barrier in args or NAMES:
            render_barrier(barrier, draft)
    if "--icons" in sys.argv or not args:
        render_icon(draft)
