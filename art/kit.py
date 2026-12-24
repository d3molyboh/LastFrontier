"""Общая основа для спрайтов Last Frontier (Blender как модуль Python, bpy).

Контракт: docs/art.md. 1 клетка = 1 единица Blender, ортокамера: поворот 45°, наклон 30°.

КООРДИНАТЫ. Поле игры (fx, fy) -> мир Blender (fx, -fy, z): W(fx, fy, z).
Так +x поля идёт на экране вправо-вниз, +y влево-вниз (как game/iso.gd).
Фигуры моделируются ЛИЦОМ ВДОЛЬ +X, их левая рука/бок в +Y. Поворот корня
heading(k, n) даёт направление k из n: угол на поле k*360/n от +x в сторону +y
(на экране по часовой стрелке). В игре: k = round(atan2(dy, dx) / (TAU / n)) mod n.

МАСШТАБ. Спрайты x2: ромб клетки 184 px, значит PPU = 184/sqrt(2) пикселей на
единицу в плоскости экрана (высота 1 клетки = PPU*cos30 = 112.7 px).
В atlas.json поле "scale" переводит пиксели листа в пиксели игры при zoom 1.

ОБЫЧНЫЙ ПОРЯДОК
    kit.init(samples=32)                     # пустая сцена: камера, свет, мир
    root = kit.empty("root")
    kit.sphere(.1, (0, 0, .5), kit.mat("#2f6fb0"), parent=root)
    kit.frame(256, 256, (128, 190))          # размер кадра и пиксель точки (0,0,0)
    img = kit.render()                       # PIL RGBA, прозрачный фон
    img = kit.ground_shadow(img, (128, 190), rx=.22)
    sheet, meta = kit.pack_sheet(rows, (128, 190))  # rows[направление][кадр]
    kit.save_png(sheet, "units/x.png"); kit.atlas_put("units/x", meta)

МАТЕРИАЛЫ: mat(hex, kind) — kind: matte, cloth, skin, wood, leather, metal,
iron, gold, stone, flat. Кэшируются, при init() кэш сбрасывается.
Палитра в PAL.

ПРИМИТИВЫ (все принимают mat и parent, loc — в системе родителя):
box, cyl, cone, sphere, lathe (тело вращения по профилю), extrude (контур
с толщиной), capsule (между двумя точками), tube (ломаная с радиусами),
sheet (полотно по сетке точек; set_sheet меняет форму для анимации).

СКЕЛЕТ: empty() — сустав; limb() — конечность фиксированной длины вдоль +Z,
aim(obj, a, b) ставит её из точки a в сторону b; ik(a, b, l1, l2, pole) —
локоть/колено для двухзвенной цепи.
"""
import fcntl
import tempfile
import json
import math
import os
import tempfile

import bpy  # должен импортироваться раньше bmesh и mathutils
import bmesh
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image, ImageDraw, ImageFilter

ART_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(ART_DIR)
ASSETS = os.path.join(ROOT, "assets")

PPU = 184.0 / math.sqrt(2.0)      # пикселей на единицу в спрайтах x2
SPRITE_SCALE = 0.5                # пиксели листа -> пиксели игры при zoom 1
ELEV = math.radians(30.0)
THREADS = int(os.environ.get("LF_THREADS", "3"))

PAL = {
    "blue": "#2f6fb0", "blue_dark": "#1f4a80", "gold": "#e0b050", "steel": "#aab4c4",
    "red": "#a8402f", "red_dark": "#6e2a22", "iron": "#4d505c", "iron_dark": "#2e3038",
    "wood": "#8a5c34", "wood_dark": "#5a3b23", "wood_light": "#b9854c",
    "leather": "#6b4428", "skin": "#eeb98a", "bog": "#6f7d3c", "ochre": "#c08a2e",
    "grass": "#5b7a3f", "road": "#c9a56e", "water": "#2f8a8f", "stone": "#8a93a3",
    "stone_dark": "#5e6575", "white": "#e8e4d8", "black": "#1c1a1f",
}

_mats = {}
_frame_dir = None


def srgb(h):
    """'#rrggbb' -> линейный RGB."""
    h = h.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return tuple(out)


def W(fx, fy, z=0.0):
    """Клетки поля -> мир Blender."""
    return Vector((fx, -fy, z))


def heading(k, n=8):
    """Поворот корня вокруг Z для направления k из n."""
    return -2.0 * math.pi * k / n


def view_dir():
    """Единичный вектор от сцены к камере."""
    c = math.cos(ELEV) / math.sqrt(2.0)
    return Vector((c, -c, math.sin(ELEV)))


# ---------------------------------------------------------------- сцена

def init(samples=32, sun=3.4, fill=0.85, rim=2.2, world=0.55, exposure=0.0,
         look="AgX - Medium High Contrast", denoise=True):
    """Пустая сцена с камерой, светом и миром. Возвращает scene."""
    global _frame_dir
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _mats.clear()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    cy = sc.cycles
    cy.device = "CPU"
    cy.samples = samples
    cy.use_adaptive_sampling = True
    cy.adaptive_threshold = 0.02
    cy.use_denoising = denoise
    cy.max_bounces = 4
    cy.diffuse_bounces = 2
    cy.glossy_bounces = 3
    cy.transparent_max_bounces = 8
    cy.sample_clamp_indirect = 4.0
    cy.filter_width = 1.3
    sc.render.threads_mode = "FIXED"
    sc.render.threads = THREADS
    sc.render.use_persistent_data = True
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = look
    sc.view_settings.exposure = exposure

    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    cam.rotation_euler = (math.radians(90) - ELEV, 0.0, math.radians(45))
    cam.location = view_dir() * 60.0
    cam_data.clip_end = 200.0
    sc.camera = cam

    left = Vector((-1, -1, 0)).normalized()
    front = Vector((1, -1, 0)).normalized()
    up = Vector((0, 0, 1))
    _sun("sun", left * 0.8 + front * 0.35 + up * 0.95, sun, "#ffe2bb", 8.0)
    _sun("fill", -left * 0.9 + front * 0.6 + up * 0.35, fill, "#a9c4ff", 40.0)
    _sun("rim", -front * 0.9 - left * 0.55 + up * 0.7, rim, "#ffeccc", 12.0)

    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    geo = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    mr = nt.nodes.new("ShaderNodeMapRange")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    nt.links.new(geo.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    mr.inputs["From Min"].default_value = -1.0
    nt.links.new(mr.outputs["Result"], ramp.inputs["Fac"])
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.15, (*srgb("#3a3428"), 1)
    els[1].position, els[1].color = 0.95, (*srgb("#cfe0ff"), 1)
    mid = els.new(0.55)
    mid.color = (*srgb("#7e8fb4"), 1)
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = world * 1.6
    nt.links.new(bg.outputs[0], out.inputs["Surface"])

    _frame_dir = tempfile.mkdtemp(prefix="lf_frame_")
    return sc


def _sun(name, toward, energy, color, angle):
    light = bpy.data.lights.new(name, "SUN")
    light.energy = energy
    light.color = srgb(color)
    light.angle = math.radians(angle)
    ob = bpy.data.objects.new(name, light)
    bpy.context.scene.collection.objects.link(ob)
    ob.rotation_euler = toward.normalized().to_track_quat("Z", "Y").to_euler()
    return ob


def frame(w, h, anchor, ppu=PPU):
    """Размер кадра и пиксель (от левого верхнего угла), куда попадает (0,0,0)."""
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    big = max(w, h)
    cam = sc.camera
    cam.data.ortho_scale = big / ppu
    cam.data.shift_x = (w / 2.0 - anchor[0]) / big
    cam.data.shift_y = (anchor[1] - h / 2.0) / big
    bpy.context.view_layer.update()
    got = project((0, 0, 0))
    assert abs(got[0] - anchor[0]) < 0.51 and abs(got[1] - anchor[1]) < 0.51, \
        "опора %s != %s" % (got, anchor)


def project(point):
    """Мировая точка -> пиксель текущего кадра (от левого верхнего угла)."""
    from bpy_extras.object_utils import world_to_camera_view
    sc = bpy.context.scene
    v = world_to_camera_view(sc, sc.camera, Vector(point))
    return (v.x * sc.render.resolution_x, (1.0 - v.y) * sc.render.resolution_y)


def render():
    """Рендер текущего кадра -> PIL RGBA (прямая альфа)."""
    path = os.path.join(_frame_dir, "f.png")
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return Image.open(path).convert("RGBA")


# ---------------------------------------------------------------- материалы

_KINDS = {
    #          rough, metal, spec, noise, noise_scale
    "matte":   (0.62, 0.0, 0.35, 0.10, 9.0),
    "cloth":   (0.85, 0.0, 0.15, 0.16, 22.0),
    "skin":    (0.55, 0.0, 0.30, 0.05, 8.0),
    "wood":    (0.68, 0.0, 0.30, 0.28, 7.0),
    "leather": (0.55, 0.0, 0.35, 0.18, 14.0),
    "metal":   (0.40, 0.85, 0.5, 0.12, 6.0),
    "iron":    (0.45, 0.75, 0.5, 0.20, 9.0),
    "gold":    (0.30, 0.90, 0.5, 0.10, 8.0),
    "stone":   (0.80, 0.0, 0.25, 0.30, 5.0),
    "flat":    (0.90, 0.0, 0.05, 0.0, 1.0),
}


def mat(color, kind="matte", grad=True, name=None):
    """Материал палитры: лёгкий шум цвета и затемнение к низу (grad)."""
    key = (color, kind, grad, name)
    if key in _mats:
        return _mats[key]
    rough, metal, spec, noise, nscale = _KINDS[kind]
    m = bpy.data.materials.new("%s_%s" % (kind, color))
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Specular IOR Level"].default_value = spec
    base = srgb(color)
    col = nt.nodes.new("ShaderNodeRGB")
    col.outputs[0].default_value = (*base, 1)
    out = col.outputs[0]
    if noise > 0:
        tc = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        nz = nt.nodes.new("ShaderNodeTexNoise")
        nz.inputs["Scale"].default_value = nscale
        nz.inputs["Detail"].default_value = 2.0
        if kind == "wood":
            mp.inputs["Scale"].default_value = (0.35, 1.6, 1.6)
        nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
        nt.links.new(mp.outputs["Vector"], nz.inputs["Vector"])
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = 0.3
        mr.inputs["From Max"].default_value = 0.7
        mr.inputs["To Min"].default_value = 1.0 - noise
        mr.inputs["To Max"].default_value = 1.0 + noise
        nt.links.new(nz.outputs["Fac"], mr.inputs["Value"])
        out = _mul(nt, out, mr.outputs["Result"])
    if grad:
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = 0.0
        mr.inputs["From Max"].default_value = 0.85
        mr.inputs["To Min"].default_value = 0.62
        mr.inputs["To Max"].default_value = 1.08
        nt.links.new(geo.outputs["Position"], sep.inputs[0])
        nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
        out = _mul(nt, out, mr.outputs["Result"])
    nt.links.new(out, bsdf.inputs["Base Color"])
    _mats[key] = m
    return m


def _mul(nt, color_out, fac_out):
    vm = nt.nodes.new("ShaderNodeVectorMath")
    vm.operation = "SCALE"
    nt.links.new(color_out, vm.inputs[0])
    nt.links.new(fac_out, vm.inputs["Scale"])
    return vm.outputs[0]


# ---------------------------------------------------------------- объекты

def link(ob, parent=None, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    bpy.context.scene.collection.objects.link(ob)
    if parent is not None:
        ob.parent = parent
    ob.location = loc
    ob.rotation_euler = rot
    ob.scale = scale
    return ob


def empty(name="e", parent=None, loc=(0, 0, 0), rot=(0, 0, 0)):
    return link(bpy.data.objects.new(name, None), parent, loc, rot)


def mesh_object(verts, faces, material=None, parent=None, loc=(0, 0, 0), rot=(0, 0, 0),
                scale=(1, 1, 1), smooth=False, bevel=0.0, name="m"):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    if material is not None:
        me.materials.append(material)
    if smooth:
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(40))
    ob = link(bpy.data.objects.new(name, me), parent, loc, rot, scale)
    if bevel > 0:
        md = ob.modifiers.new("bev", "BEVEL")
        md.width = bevel
        md.segments = 2
        md.limit_method = "ANGLE"
        md.angle_limit = math.radians(35)
        md.harden_normals = False
    return ob


def _from_bm(bm, **kw):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.ensure_lookup_table()
    verts = [v.co.copy() for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    return mesh_object(verts, faces, **kw)


def box(size, loc=(0, 0, 0), material=None, parent=None, rot=(0, 0, 0), bevel=0.015,
        taper=1.0):
    """Брусок с фаской. taper — множитель верхней грани по X и Y."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        k = taper if v.co.z > 0 else 1.0
        v.co = Vector((v.co.x * size[0] * k, v.co.y * size[1] * k, v.co.z * size[2]))
    return _from_bm(bm, material=material, parent=parent, loc=loc, rot=rot,
                    bevel=min(bevel, min(size) * 0.4), smooth=True)


def cone(r1, r2, depth, loc=(0, 0, 0), material=None, parent=None, rot=(0, 0, 0),
         seg=20, bevel=0.008, scale=(1, 1, 1)):
    """Усечённый конус вдоль Z, центр в loc. r2=0 — острый."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r1, radius2=r2, depth=depth)
    return _from_bm(bm, material=material, parent=parent, loc=loc, rot=rot, scale=scale,
                    bevel=bevel, smooth=True)


def cyl(r, depth, loc=(0, 0, 0), material=None, parent=None, rot=(0, 0, 0), seg=20,
        bevel=0.01, scale=(1, 1, 1)):
    return cone(r, r, depth, loc, material, parent, rot, seg, bevel, scale)


def sphere(r, loc=(0, 0, 0), material=None, parent=None, scale=(1, 1, 1), rot=(0, 0, 0), sub=3):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    return _from_bm(bm, material=material, parent=parent, loc=loc, rot=rot, scale=scale,
                    smooth=True)


def lathe(profile, loc=(0, 0, 0), material=None, parent=None, rot=(0, 0, 0), seg=24,
          scale=(1, 1, 1), bevel=0.0, smooth=True):
    """Тело вращения: profile = [(радиус, z), ...] снизу вверх."""
    verts, faces = [], []
    for r, z in profile:
        for i in range(seg):
            a = 2 * math.pi * i / seg
            verts.append((r * math.cos(a), r * math.sin(a), z))
    for j in range(len(profile) - 1):
        for i in range(seg):
            a, b = j * seg + i, j * seg + (i + 1) % seg
            faces.append([a, b, b + seg, a + seg])
    if profile[0][0] > 1e-4:
        faces.append(list(range(seg))[::-1])
    if profile[-1][0] > 1e-4:
        faces.append(list(range((len(profile) - 1) * seg, len(profile) * seg)))
    return mesh_object(verts, faces, material, parent, loc, rot, scale, smooth, bevel)


def extrude(points, thickness, loc=(0, 0, 0), material=None, parent=None, rot=(0, 0, 0),
            bevel=0.008, plane="yz"):
    """Контур с толщиной. plane: 'yz' (толщина по X), 'xz' (по Y), 'xy' (по Z)."""
    def p(u, v, t):
        return {"yz": (t, u, v), "xz": (u, t, v), "xy": (u, v, t)}[plane]
    n = len(points)
    verts = [p(u, v, -thickness / 2) for u, v in points] + [p(u, v, thickness / 2) for u, v in points]
    faces = [list(range(n))[::-1], list(range(n, 2 * n))]
    faces += [[i, (i + 1) % n, (i + 1) % n + n, i + n] for i in range(n)]
    ob = mesh_object(verts, faces, material, parent, loc, rot, bevel=bevel, smooth=True)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    return ob


def limb(length, r0, r1, material=None, parent=None, loc=(0, 0, 0), seg=12, name="limb"):
    """Капсула-конус вдоль +Z от 0 до length (радиусы на концах r0, r1)."""
    prof = [(0.0, -r0), (r0 * 0.7, -r0 * 0.72), (r0, 0.0), (r1, length), (r1 * 0.7, length + r1 * 0.72),
            (0.0, length + r1)]
    ob = lathe(prof, loc, material, parent, seg=seg)
    ob.name = name
    return ob


def capsule(a, b, r0, r1=None, material=None, parent=None, seg=12):
    """Капсула между двумя точками (в системе родителя)."""
    a, b = Vector(a), Vector(b)
    ob = limb((b - a).length, r0, r0 if r1 is None else r1, material, parent, seg=seg)
    aim(ob, a, b)
    return ob


def aim(ob, a, b):
    """Поставить начало объекта в a и направить его +Z на b."""
    a, b = Vector(a), Vector(b)
    ob.location = a
    ob.rotation_mode = "QUATERNION"
    d = b - a
    ob.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized()) \
        if d.length > 1e-6 else Matrix.Identity(3).to_quaternion()


def orient(ob, loc, forward, up=(0, 0, 1)):
    """Повернуть объект так, чтобы его +X смотрел по forward, +Z — по up."""
    f = Vector(forward).normalized()
    u = Vector(up)
    u = (u - f * u.dot(f))
    if u.length < 1e-5:
        u = Vector((0, 1, 0)) - f * f.y
    u.normalize()
    left = u.cross(f)
    ob.location = loc
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = Matrix((f, left, u)).transposed().to_quaternion()


def ik(a, b, l1, l2, pole):
    """Сустав двухзвенной цепи a->b. Возвращает (сустав, конец); конец подтянут,
    если b дальше длины цепи. pole — куда выгибается сустав."""
    a, b, pole = Vector(a), Vector(b), Vector(pole)
    d = b - a
    dist = max(1e-4, min(d.length, (l1 + l2) * 0.999))
    n = d.normalized()
    b = a + n * dist
    x = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    h = math.sqrt(max(l1 * l1 - x * x, 0.0))
    side = pole - n * pole.dot(n)
    side.normalize()
    return a + n * x + side * h, b


def tube(points, radius, material=None, parent=None, seg=6, name="tube"):
    """Трубка по ломаной (тетива, верёвки, перья). radius — число или список."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = 1.0
    cu.bevel_resolution = 2
    cu.use_fill_caps = True
    sp = cu.splines.new("POLY")
    sp.points.add(len(points) - 1)
    rad = radius if isinstance(radius, (list, tuple)) else [radius] * len(points)
    for i, pt in enumerate(points):
        sp.points[i].co = (*pt, 1)
        sp.points[i].radius = rad[i]
    if material is not None:
        cu.materials.append(material)
    return link(bpy.data.objects.new(name, cu), parent)


def set_tube(ob, points):
    sp = ob.data.splines[0]
    for i, pt in enumerate(points):
        sp.points[i].co = (*pt, 1)


def sheet(grid, material=None, parent=None, thickness=0.012, name="sheet"):
    """Полотно (плащ, флаг, тент): grid[ряд][столбец] = точка."""
    rows, cols = len(grid), len(grid[0])
    verts = [p for row in grid for p in row]
    faces = []
    for r in range(rows - 1):
        for c in range(cols - 1):
            i = r * cols + c
            faces.append([i, i + 1, i + cols + 1, i + cols])
    ob = mesh_object(verts, faces, material, parent, smooth=True, name=name)
    if thickness > 0:
        md = ob.modifiers.new("solid", "SOLIDIFY")
        md.thickness = thickness
        md.offset = 0
    return ob


def set_sheet(ob, grid):
    co = [c for row in grid for p in row for c in p]
    ob.data.vertices.foreach_set("co", co)
    ob.data.update()


def descendants(ob):
    out = [ob]
    for child in ob.children:
        out += descendants(child)
    return out


# ---------------------------------------------------------------- картинки

def premul_resize(img, size):
    """Масштабирование в premultiplied-альфе: без тёмных и светлых ореолов."""
    return img.convert("RGBa").resize(size, Image.LANCZOS).convert("RGBA")


def bleed(img, steps=3):
    """Растянуть цвет краёв под нулевую альфу — линейный фильтр игры не даст каймы."""
    a = np.asarray(img).astype(np.float32)
    rgb, al = a[..., :3].copy(), a[..., 3]
    a_clean = np.where(al < 2.5, 0.0, al)
    have = a_clean > 0
    rgb[~have] = 0
    for _ in range(steps):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(al.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            h = np.roll(have, (dy, dx), (0, 1))
            acc += np.roll(rgb, (dy, dx), (0, 1)) * h[..., None]
            cnt += h
        new = (~have) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        have = have | new
    out = np.dstack([rgb, a_clean])
    return Image.fromarray(np.clip(out + 0.5, 0, 255).astype(np.uint8), "RGBA")


def grade(img, saturation=1.12, gain=1.0):
    """Чуть вернуть насыщенность, съеденную AgX. Альфа не меняется."""
    a = np.asarray(img).astype(np.float32)
    rgb = a[..., :3]
    lum = rgb @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    rgb = (lum[..., None] + (rgb - lum[..., None]) * saturation) * gain
    a[..., :3] = np.clip(rgb, 0, 255)
    return Image.fromarray((a + 0.5).astype(np.uint8), "RGBA")


def ground_shadow(img, anchor, rx=0.22, ry=None, alpha=0.5, offset=(0.05, 0.03), ppu=PPU):
    """Мягкая тень-пятно под фигурой. rx, ry — радиусы на земле в клетках
    (по экрану: горизонталь и вертикаль/2); offset — сдвиг от солнца (экранные клетки)."""
    ry = rx if ry is None else ry
    s = 3
    w, h = img.size
    layer = Image.new("L", (w * s, h * s), 0)
    d = ImageDraw.Draw(layer)
    cx = (anchor[0] + offset[0] * ppu) * s
    cy = (anchor[1] - offset[1] * ppu) * s
    ex, ey = rx * ppu * s, ry * ppu * 0.5 * s
    d.ellipse([cx - ex, cy - ey, cx + ex, cy + ey], fill=int(255 * alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(ey * 0.28)).resize((w, h), Image.LANCZOS)
    sh = Image.new("RGBA", (w, h), (14, 16, 22, 0))
    sh.putalpha(layer)
    sh.alpha_composite(img)
    return sh


def bbox(img, threshold=6):
    a = np.asarray(img)[..., 3] > threshold
    ys, xs = np.nonzero(a)
    if len(xs) == 0:
        return None
    return (xs.min(), ys.min(), xs.max() + 1, ys.max() + 1)


def pack_sheet(rows, anchor, pad=2, anims=None, **extra):
    """rows[r][c] — кадры одного размера с общей опорой. Обрезает все кадры по
    общей рамке и складывает сетку. Возвращает (лист, метаданные для atlas)."""
    boxes = [bbox(f) for row in rows for f in row]
    boxes = [b for b in boxes if b]
    x0 = min(b[0] for b in boxes) - pad
    y0 = min(b[1] for b in boxes) - pad
    x1 = max(b[2] for b in boxes) + pad
    y1 = max(b[3] for b in boxes) + pad
    fw, fh = rows[0][0].size
    assert x0 >= 0 and y0 >= 0 and x1 <= fw and y1 <= fh, \
        "фигура выходит за кадр %s: увеличьте frame()" % ((x0, y0, x1, y1),)
    cw, ch = int(x1 - x0), int(y1 - y0)
    sheet_img = Image.new("RGBA", (cw * len(rows[0]), ch * len(rows)))
    for r, row in enumerate(rows):
        for c, f in enumerate(row):
            sheet_img.paste(bleed(f.crop((int(x0), int(y0), int(x1), int(y1)))), (c * cw, r * ch))
    meta = {"frame": [cw, ch], "anchor": [int(anchor[0] - x0), int(anchor[1] - y0)],
            "scale": SPRITE_SCALE, "columns": len(rows[0]), "directions": len(rows)}
    if anims:
        meta["anims"] = anims
    meta.update(extra)
    return sheet_img, meta


def save_png(img, rel):
    path = os.path.join(ASSETS, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)
    return path


def atlas_put(key, meta):
    """Записать/обновить запись assets/atlas.json (file добавляется сам).
    Под блокировкой: несколько рендеров могут идти одновременно."""
    path = os.path.join(ASSETS, "atlas.json")
    meta = dict(meta)
    meta.setdefault("file", key + ".png")
    with open(os.path.join(tempfile.gettempdir(), "lf_atlas.lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data = {}
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        data[key] = meta
        with open(path, "w", encoding="utf-8") as f:
            json.dump(dict(sorted(data.items())), f, ensure_ascii=False, indent=1)
