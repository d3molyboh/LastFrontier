"""Портреты героев и значки врагов. Запуск: python art/portraits.py [--draft] [имя ...]

assets/icons/portrait_<герой>.png  256x256, голова и плечи в три четверти, непрозрачный.
assets/icons/unit_<враг>.png       128x128, фигура целиком на прозрачном фоне.
Модели берутся из units.py. --draft пишет в /tmp/art_preview/, а не в assets.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
import units  # noqa: E402
from kit import Vector as V  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

D = math.radians
ELEV = D(9.0)        # камера почти на уровне глаз

# turn — поворот фигуры от взгляда в камеру (градусы, + вправо на экране не важен)
PORTRAITS = {
    "guardian": dict(turn=28, height=0.75, up=0.09, side=0.0),
    "archer": dict(turn=-26, height=0.71, up=0.06, side=0.0),
    "engineer": dict(turn=24, height=0.80, up=0.07, side=-0.02),
}
ICONS = {
    "infantry": dict(turn=32), "runner": dict(turn=-30), "knight": dict(turn=22),
    "sapper": dict(turn=62), "ram": dict(turn=52),
}


def camera(elev):
    """Переставить камеру kit на высоту elev; азимут тот же (свет не меняется)."""
    cam = bpy.context.scene.camera
    c = math.cos(elev) / math.sqrt(2.0)
    cam.location = V((c, -c, math.sin(elev))) * 60.0
    cam.rotation_euler = (D(90) - elev, 0.0, D(45))
    bpy.context.view_layer.update()


def setup(name, turn, draft, pose_tweak=None):
    spec = units.UNITS[name]
    kit.init(samples=12 if draft else 64)
    rig, pose, extra = spec["build"]()
    # лицом к камере: камера со стороны (+1, -1), это угол -45° от +X
    rig.root.rotation_euler = (0, 0, D(-45 + turn))
    p = pose("idle", 0)
    if pose_tweak:
        pose_tweak(p)
    rig.apply(p)
    if extra.__code__.co_argcount == 1:
        extra(p)
    else:
        extra(p, "idle", 0)
    return spec, rig, p


def face_details(rig, name):
    """Брови и улыбка: на крупном плане их не хватает."""
    r = {"guardian": 0.13, "archer": 0.124, "engineer": 0.14}[name]
    brow = kit.mat({"guardian": "#8a5a28", "archer": "#6b3f1d", "engineer": "#a84e1e"}[name], "cloth")
    for s in (1, -1):
        kit.tube([(r * 0.92, s * r * 0.18, r * 0.25), (r * 0.94, s * r * 0.36, r * 0.31),
                  (r * 0.86, s * r * 0.54, r * 0.25)], [0.006, 0.01, 0.005], brow, rig.head)
        kit.sphere(r * 0.035, (r * 1.03, s * r * 0.39, r * 0.12), units.glow("#ffffff", 0.8), rig.head)
    if name == "archer":
        lip = kit.mat("#9a4a38", "matte")
        kit.tube([(r * 0.9, -r * 0.24, -r * 0.4), (r * 0.945, 0, -r * 0.46), (r * 0.9, r * 0.24, -r * 0.4)],
                 [0.004, 0.007, 0.004], lip, rig.head)


def background(size):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / (size - 1)
    top, bot = np.array([44, 74, 122], np.float32), np.array([13, 22, 44], np.float32)
    rgb = top + (bot - top) * y[..., None]
    glow = np.clip(1.0 - np.hypot(x - 0.5, y - 0.4) / 0.62, 0, 1) ** 1.6
    rgb = rgb + glow[..., None] * np.array([26, 40, 58], np.float32)
    rgb += np.random.RandomState(1).uniform(-0.7, 0.7, rgb.shape[:2])[..., None]
    return Image.fromarray(np.clip(rgb + 0.5, 0, 255).astype(np.uint8), "RGB").convert("RGBA")


def portrait(name, draft=False):
    cfg = PORTRAITS[name]

    def tweak(p):
        p["head_pitch"], p["head_yaw"] = 2.0, -cfg["turn"] * 0.25
        if name == "guardian":
            p["shield"] = (0.6, 1.0, 0.0)
            p["weapon"] = V((-0.2, -0.45, 1.0))
        elif name == "engineer":
            p["weapon"], p["handR"] = V((-0.1, -0.12, 1.0)), V((0.2, -0.26, 0.44))

    spec, rig, p = setup(name, cfg["turn"], draft, tweak)
    face_details(rig, name)
    # мягкий свет со стороны камеры
    kit._sun("soft", V((0.5, -1.0, 0.45)), 0.9, "#ffeeda", 60.0)
    camera(ELEV)
    size = 512
    bpy.context.view_layer.update()
    head = rig.head.matrix_world.translation
    target = head + V((0, 0, -cfg["height"] * 0.17 + cfg["up"]))
    sc = bpy.context.scene
    sc.render.resolution_x = sc.render.resolution_y = size
    cam = sc.camera
    cam.data.ortho_scale = cfg["height"]
    cam.data.shift_x = cam.data.shift_y = 0.0
    fwd = cam.rotation_euler.to_matrix() @ V((0, 0, -1))
    right = cam.rotation_euler.to_matrix() @ V((1, 0, 0))
    cam.location = target - fwd * 60.0 + right * cfg["side"]
    bpy.context.view_layer.update()
    img = kit.grade(kit.render(), saturation=1.06, gain=spec.get("gain", 1.04))
    out = background(size)
    out.alpha_composite(img)
    out = out.resize((256, 256), Image.LANCZOS)
    save(out, "portrait_%s" % name, (128, 128), draft)
    return out


def icon(name, draft=False):
    cfg = ICONS[name]
    spec, rig, p = setup(name, cfg["turn"], draft)
    camera(D(20.0))
    sc = bpy.context.scene
    size = 640
    sc.render.resolution_x = sc.render.resolution_y = size
    cam = sc.camera
    cam.data.ortho_scale = 3.0 if name == "ram" else 2.2
    rot = cam.rotation_euler.to_matrix()
    cam.location = V((0, 0, 0.5)) - (rot @ V((0, 0, -1))) * 60.0
    cam.data.shift_x = cam.data.shift_y = 0.0
    bpy.context.view_layer.update()
    img = kit.grade(kit.render(), saturation=1.08, gain=spec.get("gain", 1.04) * 1.05)
    img = img.crop(kit.bbox(img))
    k = 122.0 / max(img.size)
    img = kit.premul_resize(img, (max(1, round(img.width * k)), max(1, round(img.height * k))))
    out = Image.new("RGBA", (128, 128))
    out.paste(img, ((128 - img.width) // 2, (128 - img.height) // 2))
    out = kit.bleed(out)
    save(out, "unit_%s" % name, (64, 64), draft)
    return out


def save(img, stem, anchor, draft):
    if draft:
        img.save("/tmp/art_preview/d_%s.png" % stem)
        return
    kit.save_png(img, "icons/%s.png" % stem)
    kit.atlas_put("icons/%s" % stem, {"frame": list(img.size), "anchor": list(anchor), "scale": 0.5,
                                      "columns": 1, "directions": 1})


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    draft = "--draft" in sys.argv
    for n in args or list(PORTRAITS) + list(ICONS):
        (portrait if n in PORTRAITS else icon)(n, draft)
