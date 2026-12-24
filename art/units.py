"""Спрайты фигур. Запуск: python art/units.py [--draft] [guardian infantry ...]

Лист assets/units/<вид>.png: 8 строк-направлений (см. kit.heading), столбцы
idle 1, walk 6, attack 4, у героя ещё dead 1.

КАК ДОБАВИТЬ ВИД. Напишите функцию build_<вид>(rig) — она надевает на скелет
Humanoid торс, голову и снаряжение и возвращает функцию pose(anim, i) ->
словарь позы (см. BASE), затем добавьте запись в UNITS. Всё в локальных
координатах фигуры: +X вперёд, +Y влево, Z вверх, ноги в (0,0,0).
"""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
from kit import PAL, Vector  # noqa: E402
from mathutils import Euler, Matrix  # noqa: E402  (после kit: он грузит bpy)
import bmesh  # noqa: E402
from PIL import Image, ImageDraw, ImageFilter  # noqa: E402

ANIMS = [("idle", 1), ("walk", 6), ("attack", 4)]
FRAME = (360, 340)
ANCHOR = (180, 220)
V = Vector
D = math.radians


class Humanoid:
    """Скелет двуногого. Размеры задаются под вид, поза — словарём."""

    def __init__(self, hip=0.36, shoulder=0.28, width=0.165, hip_width=0.085, thigh=0.19,
                 shin=0.19, upper=0.155, fore=0.155, leg_mat=None, arm_mat=None,
                 boot_mat=None, hand_mat=None, leg_r=0.07, arm_r=0.062):
        self.hip, self.sh, self.width, self.hw = hip, shoulder, width, hip_width
        self.thigh, self.shin, self.upper, self.fore = thigh, shin, upper, fore
        self.root = kit.empty("root")
        self.body = kit.empty("body", self.root)
        self.hips = kit.empty("hips", self.body)
        self.chest = kit.empty("chest", self.body)
        self.head = kit.empty("head", self.chest, (0, 0, shoulder + 0.13))
        boot = boot_mat or kit.mat(PAL["leather"], "leather")
        hand = hand_mat or kit.mat(PAL["skin"], "skin")
        self.legs, self.arms = [], []
        for side in (1, -1):
            a = kit.limb(thigh, leg_r, leg_r * 0.82, leg_mat, self.body)
            b = kit.limb(shin, leg_r * 0.84, leg_r * 0.7, leg_mat, self.body)
            foot = kit.empty("foot", self.body)
            kit.box((0.16, 0.105, 0.075), (0.028, 0, 0.038), boot, foot, bevel=0.03)
            kit.cyl(leg_r * 0.98, 0.075, (-0.008, 0, 0.095), boot, foot, bevel=0.015)
            self.legs.append((side, a, b, foot))
            u = kit.limb(upper, arm_r, arm_r * 0.85, arm_mat, self.body)
            f = kit.limb(fore, arm_r * 0.9, arm_r * 0.75, arm_mat, self.body)
            h = kit.sphere(arm_r * 0.95, (0, 0, 0), hand, self.body)
            self.arms.append((side, u, f, h))
        self.hand = [V((0, 0, 0)), V((0, 0, 0))]  # [левая, правая] после apply

    def chest_matrix(self, p):
        return Matrix.Translation(p["hips"]) @ \
            Euler((D(p["roll"]), D(p["lean"]), D(p["twist"])), "XYZ").to_matrix().to_4x4()

    def apply(self, p):
        self.body.location = p["body_loc"]
        self.body.rotation_euler = [D(a) for a in p["body_rot"]]
        self.hips.location = p["hips"]
        self.hips.rotation_euler = (0, D(p["lean"] * 0.4), D(p["twist"] * 0.35))
        self.chest.location = p["hips"]
        self.chest.rotation_euler = (D(p["roll"]), D(p["lean"]), D(p["twist"]))
        self.head.rotation_euler = (0, D(p["head_pitch"] - p["lean"] * 0.6),
                                    D(p["head_yaw"] - p["twist"] * 0.6))
        m = self.chest_matrix(p)
        hips_rot = Matrix.Rotation(D(p["twist"] * 0.35), 3, "Z")
        for side, a, b, foot in self.legs:
            key = "footL" if side > 0 else "footR"
            top = V(p["hips"]) + hips_rot @ V((0, side * self.hw, 0.0))
            ankle = V(p[key]) + V((0, 0, 0.085))
            knee, ankle = kit.ik(top, ankle, self.thigh, self.shin, (1, side * 0.15, 0))
            kit.aim(a, top, knee)
            kit.aim(b, knee, ankle)
            foot.location = ankle - V((0, 0, 0.085))
            foot.rotation_euler = (0, D(p[key + "_pitch"]), D(side * 8))
        for i, (side, u, f, h) in enumerate(self.arms):
            key = "handL" if side > 0 else "handR"
            sh = m @ V((0, side * self.width, self.sh))
            elbow, hand = kit.ik(sh, p[key], self.upper, self.fore, (-0.45, side * 1.0, -0.35))
            kit.aim(u, sh, elbow)
            kit.aim(f, elbow, hand)
            h.location = hand
            self.hand[i] = hand
        return m


def base_pose(rig, **over):
    z = rig.hip
    p = dict(hips=V((0, 0, z)), lean=4.0, twist=0.0, roll=0.0, head_pitch=0.0, head_yaw=0.0,
             footL=V((0.04, rig.hw + 0.035, 0)), footR=V((-0.04, -rig.hw - 0.035, 0)),
             footL_pitch=0.0, footR_pitch=0.0,
             handL=V((0.14, rig.width + 0.06, z + 0.1)), handR=V((0.1, -rig.width - 0.07, z + 0.06)),
             weapon=V((0.3, -0.05, 1.0)), shield=V((1, 0.45, 0)), shield_up=V((0, 0, 1)),
             body_loc=V((0, 0, 0)), body_rot=(0, 0, 0), sway=0.0, swing=0.0)
    p.update(over)
    return p


def walk_pose(rig, i, p, stride=0.14, lift=0.09, arm=0.07, arm_l=0.45):
    """Шаг: наклон вперёд, противоход рук и корпуса, качание таза."""
    a = 2 * math.pi * (i + 0.5) / 6
    for key, off, pkey in (("footR", 0.0, "footR_pitch"), ("footL", math.pi, "footL_pitch")):
        t = a + off
        up = max(0.0, -math.sin(t))
        p[key] = V((stride * math.cos(t), p[key].y * 0.85, lift * up))
        p[pkey] = 28.0 * up * math.cos(t) * -1 + 8.0 * up
    bob = abs(math.sin(a))
    p["hips"] = V((0.01, 0.016 * math.sin(a), rig.hip - 0.04 + 0.065 * bob))
    p["lean"] += 9.0
    p["twist"] = -18.0 * math.cos(a)
    p["roll"] = 3.0 * math.sin(a)
    dz = 0.04 * bob - 0.02
    p["handR"] = p["handR"] + V((arm * math.cos(a) * -1, 0, dz))
    p["handL"] = p["handL"] + V((arm * arm_l * math.cos(a), 0, dz))
    p["sway"] = 0.7 + 0.3 * math.sin(a * 2)
    p["swing"] = math.cos(a)
    return p


# ---------------------------------------------------------------- общие детали

def face(head, skin, r=0.128, beard=None):
    kit.sphere(r, (0, 0, 0), skin, head, scale=(0.98, 0.98, 1.02))
    dark = kit.mat("#2a1c16", "flat", grad=False)
    for s in (1, -1):
        kit.sphere(r * 0.13, (r * 0.93, s * r * 0.36, r * 0.06), dark, head, scale=(0.6, 1, 1.2))
    kit.sphere(r * 0.2, (r * 0.98, 0, -r * 0.17), skin, head)
    if beard:
        kit.sphere(r * 0.66, (r * 0.42, 0, -r * 0.55), beard, head, scale=(0.95, 1.2, 0.75))


def ring(parent, r, z, thick, material, sx=1.0, sy=1.0, x=0.0):
    kit.lathe([(r, z - thick), (r + thick * 0.8, z - thick * 0.5), (r + thick * 0.8, z + thick * 0.5),
               (r, z + thick)], (x, 0, 0), material, parent, scale=(sx, sy, 1), seg=28)


def round_shield(parent, radius, face_mat, rim_mat, boss_mat, paint_mat):
    """Щит в локальной системе: смотрит по +X."""
    g = kit.empty("shield", parent)
    d = kit.empty("disc", g, rot=(0, D(90), 0))
    r = radius
    kit.lathe([(r * 0.95, -0.02), (r, 0.0), (r * 0.8, 0.028), (r * 0.4, 0.047), (0, 0.052)],
              (0, 0, 0), face_mat, d, seg=32)
    for k in (1, -1):
        kit.extrude([(-r * 0.86, k * 0.0), (0, k * r * 0.34), (r * 0.86, 0), (0, k * r * 0.08)],
                    0.01, (0, 0, 0.05), paint_mat, d, plane="xy")
    ring(d, r * 0.95, 0.004, 0.02, rim_mat)
    kit.sphere(r * 0.24, (0, 0, 0.055), boss_mat, d, scale=(1, 1, 0.7))
    for i in range(8):
        a = 2 * math.pi * (i + 0.5) / 8
        kit.sphere(0.012, (math.cos(a) * r * 0.82, math.sin(a) * r * 0.82, 0.03), boss_mat, d, sub=2)
    return g


# ---------------------------------------------------------------- пехотинец

def build_infantry():
    red = kit.mat("#d9714a", "cloth")
    red_d = kit.mat("#94422f", "cloth")
    iron = kit.mat("#8f9099", "iron")
    iron_d = kit.mat(PAL["iron"], "iron")
    wood = kit.mat(PAL["wood"], "wood")
    leather = kit.mat(PAL["leather"], "leather")
    skin = kit.mat(PAL["skin"], "skin")
    steel = kit.mat("#c3ccd8", "metal")
    rig = Humanoid(hip=0.30, shoulder=0.225, width=0.135, hip_width=0.072, thigh=0.16, shin=0.16,
                   upper=0.135, fore=0.14, leg_r=0.062, arm_r=0.055,
                   leg_mat=kit.mat("#564236", "cloth"), arm_mat=red, hand_mat=leather)
    c = rig.chest
    # стёганка: торс, подол, стежки, ремень
    kit.lathe([(0.118, -0.02), (0.128, 0.08), (0.147, 0.19), (0.125, 0.25), (0.06, 0.28), (0, 0.285)],
              material=red, parent=c, scale=(0.82, 1.0, 1))
    kit.lathe([(0.163, -0.085), (0.156, -0.055), (0.12, 0.03)], material=red, parent=rig.hips,
              scale=(0.86, 1.0, 1))
    ring(rig.hips, 0.156, -0.068, 0.012, red_d, sx=0.88)
    for i in range(12):
        a = 2 * math.pi * (i + 0.5) / 12
        ca, sa = math.cos(a), math.sin(a)
        kit.tube([(ca * r * 0.83, sa * r * 1.01, z) for r, z in
                  ((0.122, 0.02), (0.13, 0.09), (0.147, 0.18), (0.128, 0.245))], 0.006, red_d, c)
    ring(c, 0.122, 0.035, 0.022, leather, sx=0.84)
    kit.box((0.02, 0.05, 0.045), (0.112, 0, 0.035), kit.mat(PAL["gold"], "gold"), c)
    for s in (1, -1):
        kit.sphere(0.066, (0, s * 0.135, 0.228), red_d, c, scale=(1, 1.05, 0.85))
    # голова и шапель
    h = rig.head
    face(h, skin, 0.118, beard=kit.mat("#5a3a22", "cloth"))
    hat = kit.empty("hat", h, (-0.014, 0, 0.026), (0, D(-13), 0))
    kit.lathe([(0.19, 0.028), (0.182, 0.047), (0.13, 0.064), (0.12, 0.118), (0.086, 0.166),
               (0.04, 0.188), (0, 0.192)], material=iron, parent=hat, seg=32)
    ring(hat, 0.124, 0.076, 0.012, leather)
    kit.sphere(0.02, (0, 0, 0.194), iron_d, hat)
    # копьё
    spear = kit.empty("spear", rig.body)
    kit.cyl(0.02, 0.98, (0.14, 0, 0), wood, spear, rot=(0, D(90), 0), bevel=0.004, seg=10)
    kit.cone(0.03, 0.03, 0.06, (0.62, 0, 0), iron_d, spear, rot=(0, D(90), 0))
    kit.lathe([(0.022, 0), (0.062, 0.05), (0.04, 0.12), (0, 0.21)], (0.63, 0, 0), steel, spear,
              rot=(0, D(90), 0), seg=8, scale=(0.42, 1, 1), smooth=False)
    kit.extrude([(0.585, 0), (0.45, 0), (0.43, -0.13), (0.5, -0.09), (0.57, -0.11)], 0.008,
                material=red, parent=spear, plane="xz")
    # щит
    sh = round_shield(rig.body, 0.17, kit.mat("#9a6a3c", "wood"), iron_d, steel,
                      kit.mat("#b4432f", "matte"))

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.05, -0.235, 0.36)), handL=V((0.17, 0.17, 0.36)),
                      weapon=V((-0.1, -0.25, 1.0)), shield=V((1.0, 0.25, 0.08)), head_pitch=-8)
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.225, lift=0.15, arm=0.13, arm_l=0.6)
            p["weapon"] = V((0.1 + 0.26 * p["swing"], -0.24, 1.0))
        elif anim == "attack":
            K = [
                dict(x=-0.035, z=-0.02, lean=-4, twist=-30, hand=(-0.08, -0.2, 0.43), tip=(1, 0.05, 0.12),
                     fl=0.1, fr=-0.1, sh=(0.2, 0.19, 0.40)),
                dict(x=-0.06, z=-0.035, lean=-8, twist=-44, hand=(-0.17, -0.2, 0.47), tip=(1, 0.08, 0.06),
                     fl=0.11, fr=-0.12, sh=(0.2, 0.19, 0.42)),
                dict(x=0.1, z=-0.06, lean=24, twist=26, hand=(0.37, -0.1, 0.39), tip=(1, 0.06, -0.08),
                     fl=0.27, fr=-0.13, sh=(0.06, 0.25, 0.34)),
                dict(x=0.06, z=-0.04, lean=15, twist=10, hand=(0.22, -0.18, 0.37), tip=(1, 0.02, 0.06),
                     fl=0.21, fr=-0.12, sh=(0.12, 0.23, 0.36)),
            ][i]
            p.update(hips=V((K["x"], 0, rig.hip + K["z"])), lean=K["lean"], twist=K["twist"],
                     handR=V(K["hand"]), weapon=V(K["tip"]), handL=V(K["sh"]),
                     footL=V((K["fl"], 0.11, 0)), footR=V((K["fr"], -0.12, 0)))
        return p

    def extra(p):
        kit.orient(spear, rig.hand[1], p["weapon"], up=(0, -1, 0.02))
        n = V(p["shield"]).normalized()
        kit.orient(sh, rig.hand[0] + n * 0.055 + V((0, 0, 0.01)), n)

    return rig, pose, extra


# ---------------------------------------------------------------- страж

def build_guardian():
    blue = kit.mat(PAL["blue"], "cloth")
    blue_m = kit.mat(PAL["blue"], "matte")
    blue_d = kit.mat(PAL["blue_dark"], "cloth")
    steel = kit.mat(PAL["steel"], "metal")
    steel_d = kit.mat("#6f7886", "metal")
    gold = kit.mat(PAL["gold"], "gold")
    leather = kit.mat(PAL["leather"], "leather")
    skin = kit.mat(PAL["skin"], "skin")
    white = kit.mat(PAL["white"], "cloth")
    dark = kit.mat(PAL["black"], "flat")
    rig = Humanoid(hip=0.37, shoulder=0.265, width=0.175, hip_width=0.088, thigh=0.195,
                   shin=0.195, upper=0.165, fore=0.165, leg_r=0.076, arm_r=0.066,
                   leg_mat=steel_d, arm_mat=steel, hand_mat=leather,
                   boot_mat=kit.mat("#59606e", "iron"))
    c = rig.chest
    kit.lathe([(0.126, -0.01), (0.14, 0.09), (0.183, 0.205), (0.165, 0.28), (0.08, 0.325), (0, 0.33)],
              material=steel, parent=c, scale=(0.82, 1.0, 1))
    # сюрко: спереди и подол
    kit.extrude([(-0.082, 0.285), (0.082, 0.285), (0.096, 0.0), (-0.096, 0.0)], 0.03,
                (0.134, 0, 0), blue, c, rot=(0, D(-3), 0))
    kit.extrude([(-0.092, 0.03), (0.092, 0.03), (0.112, -0.19), (0, -0.215), (-0.112, -0.19)], 0.024,
                (0.135, 0, 0), blue, rig.hips, rot=(0, D(-12), 0))
    kit.extrude([(-0.017, 0.245), (0.017, 0.245), (0.017, 0.19), (0.058, 0.19), (0.058, 0.155),
                 (0.017, 0.155), (0.017, 0.07), (-0.017, 0.07), (-0.017, 0.155), (-0.058, 0.155),
                 (-0.058, 0.19), (-0.017, 0.19)], 0.012, (0.153, 0, 0), gold, c)
    kit.lathe([(0.172, -0.1), (0.16, -0.06), (0.125, 0.03)], material=steel_d, parent=rig.hips,
              scale=(0.84, 1.0, 1))
    ring(c, 0.135, 0.02, 0.024, gold, sx=0.86)
    ring(c, 0.098, 0.315, 0.026, gold, sx=0.9)
    for s in (1, -1):
        kit.sphere(0.103, (0, s * 0.19, 0.272), steel, c, scale=(1.05, 1.05, 0.86))
        ring_g = kit.empty("p", c, (0, s * 0.196, 0.262), (D(-s * 22), 0, 0))
        ring(ring_g, 0.098, -0.012, 0.014, gold, sx=1.02)
    # голова и шлем
    h = rig.head
    face(h, skin, 0.13, beard=kit.mat("#c08a48", "cloth"))
    kit.lathe([(0.15, -0.015), (0.152, 0.045), (0.14, 0.11), (0.1, 0.16), (0.045, 0.186), (0, 0.19)],
              (-0.03, 0, 0.032), steel, h, seg=32)
    ring(h, 0.15, 0.08, 0.015, gold, x=-0.022)
    kit.box((0.035, 0.034, 0.1), (0.14, 0, 0.045), gold, h, bevel=0.012)
    for s in (1, -1):
        kit.box((0.11, 0.035, 0.14), (0.02, s * 0.136, -0.02), steel, h, rot=(D(s * 9), 0, 0),
                bevel=0.016)
    kit.box((0.13, 0.03, 0.035), (-0.02, 0, 0.198), gold, h, bevel=0.01)
    plume = kit.empty("plume", h, (-0.02, 0, 0.2))
    for k, (x, z, r) in enumerate([(0.03, 0.035, 0.05), (-0.03, 0.075, 0.066), (-0.1, 0.085, 0.072),
                                   (-0.17, 0.06, 0.063), (-0.222, 0.012, 0.05), (-0.25, -0.045, 0.036)]):
        kit.sphere(r, (x, 0, z), blue_m if k % 3 else white, plume, scale=(1.2, 0.68, 1.0))
    # меч
    sword = kit.empty("sword", rig.root)
    kit.extrude([(0.075, -0.058), (0.49, -0.052), (0.61, 0.0), (0.49, 0.052), (0.075, 0.058)], 0.022,
                material=kit.mat("#dfe6f0", "metal"), parent=sword, plane="xz", bevel=0.006)
    kit.box((0.34, 0.022, 0.014), (0.27, 0, 0), steel_d, sword)
    kit.box((0.04, 0.06, 0.23), (0.062, 0, 0), gold, sword, bevel=0.014)
    kit.cyl(0.021, 0.11, (0.0, 0, 0), leather, sword, rot=(0, D(90), 0))
    kit.sphere(0.033, (-0.066, 0, 0), gold, sword)
    # щит-тарч с крестом (смотрит по +X)
    shield = kit.empty("shield", rig.root)

    def heater(k):
        pts = [(-0.19, 0.2), (0, 0.222), (0.19, 0.2), (0.186, 0.05), (0.15, -0.09), (0.085, -0.19),
               (0, -0.255), (-0.085, -0.19), (-0.15, -0.09), (-0.186, 0.05)]
        return [(u * k * 1.1, v * k * 1.1 + (1 - k) * 0.005) for u, v in pts]

    kit.extrude(heater(1.0), 0.036, (0, 0, 0), gold, shield, bevel=0.012)
    kit.extrude(heater(0.84), 0.03, (0.013, 0, 0), blue_m, shield, bevel=0.006)
    kit.box((0.022, 0.058, 0.37), (0.03, 0, -0.012), gold, shield, bevel=0.008)
    kit.box((0.022, 0.3, 0.058), (0.031, 0, 0.055), gold, shield, bevel=0.008)
    kit.sphere(0.04, (0.04, 0, 0.055), steel, shield, scale=(0.6, 1, 1))
    # плащ
    cape_mat = kit.mat("#27598f", "cloth")
    cape = kit.sheet([[(0, 0, 0)] * 7 for _ in range(7)], cape_mat, rig.body, thickness=0.016)

    def cape_grid(p, m):
        sway, swing = p["sway"], p["swing"]
        rows = []
        for r in range(7):
            t = r / 6.0
            row = []
            for col in range(7):
                u = col / 6.0 * 2 - 1
                top = m @ V((-0.105 + 0.02 * u * u, u * 0.15, 0.285))
                fold = 0.022 * math.cos(u * math.pi * 2.5) * t
                back = -0.075 - 0.075 * t - (0.2 * sway) * t ** 1.4 + 0.07 * u * u * t + fold
                low = V((p["hips"].x + back, u * (0.15 + 0.11 * t) + 0.03 * swing * t,
                         top.z - t * (0.46 - 0.1 * sway)))
                q = top.lerp(low, min(1.0, t * 1.6))
                q.z = max(q.z, 0.02)
                row.append(tuple(q))
            rows.append(row)
        return rows

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.11, -0.25, 0.44)), handL=V((0.17, 0.21, 0.45)),
                      weapon=V((0.45, -0.22, 1.0)), shield=V((1.0, 0.22, 0.04)))
        p["sway"] = 0.15
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.25, lift=0.16, arm=0.15, arm_l=0.6)
            p["weapon"] = V((0.55 + 0.35 * p["swing"], -0.3, 1.0))
        elif anim == "attack":
            K = [
                dict(x=-0.03, z=-0.015, lean=-4, twist=-30, hand=(-0.06, -0.29, 0.69), tip=(-0.5, -0.15, 1.0),
                     fl=0.11, fr=-0.1, sh=(0.22, 0.17, 0.48), sway=0.1),
                dict(x=-0.055, z=-0.01, lean=-10, twist=-44, hand=(-0.1, -0.24, 0.82), tip=(-1.0, 0.05, 0.6),
                     fl=0.12, fr=-0.11, sh=(0.23, 0.16, 0.52), sway=0.0),
                dict(x=0.11, z=-0.075, lean=25, twist=30, hand=(0.4, -0.11, 0.41), tip=(1.0, 0.18, -0.28),
                     fl=0.3, fr=-0.14, sh=(0.04, 0.31, 0.42), sway=1.0),
                dict(x=0.08, z=-0.065, lean=20, twist=40, hand=(0.3, 0.03, 0.26), tip=(0.55, 0.75, -0.35),
                     fl=0.25, fr=-0.13, sh=(0.02, 0.31, 0.4), sway=0.6),
            ][i]
            p.update(hips=V((K["x"], 0, rig.hip + K["z"])), lean=K["lean"], twist=K["twist"],
                     handR=V(K["hand"]), weapon=V(K["tip"]), handL=V(K["sh"]), sway=K["sway"],
                     footL=V((K["fl"], 0.13, 0)), footR=V((K["fr"], -0.14, 0)))
        elif anim == "dead":
            p.update(body_rot=(0, -88, 0), body_loc=V((0.36, 0, 0.13)), lean=-3, twist=8, head_yaw=35,
                     handL=V((0.02, 0.4, 0.42)), handR=V((0.0, -0.4, 0.36)),
                     footL=V((0.06, 0.15, 0.02)), footR=V((-0.02, -0.17, 0)))
        return p

    # след меча в кадре удара
    trail_mat = kit.mat("#fff2c8", "flat", grad=False, name="trail")
    bsdf = trail_mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Emission Color"].default_value = (*kit.srgb("#fff0c0"), 1)
    bsdf.inputs["Emission Strength"].default_value = 2.0
    bsdf.inputs["Alpha"].default_value = 0.34

    def arc(k):
        rows = []
        for r in (0.46, 0.62):
            row = []
            for j in range(10):
                t = j / 9.0
                a = D(128 - 140 * t)
                rr = r if r > 0.55 else 0.62 - 0.17 * (1 - t) ** 0.5 * min(1.0, t * 4)
                row.append((0.1 + rr * math.cos(a), -0.2 + 0.08 * t, 0.44 + rr * math.sin(a)))
            rows.append(row)
        return rows

    trail = kit.sheet(arc(0), trail_mat, rig.body, thickness=0)

    def extra(p, anim, i):
        m = rig.chest_matrix(p)
        kit.set_sheet(cape, cape_grid(p, m))
        trail.hide_render = not (anim == "attack" and i == 2)
        if anim == "dead":
            kit.set_sheet(cape, [[(-0.1 - 0.02 * math.cos((c / 6) * 12), (c / 6 * 2 - 1) * (0.16 + 0.12 * r / 6),
                                   0.66 - 0.55 * r / 6) for c in range(7)] for r in range(7)])
            kit.orient(sword, V((-0.05, -0.43, 0.03)), (0.95, -0.3, 0.0))
            kit.orient(shield, V((0.12, 0.36, 0.09)), (0.25, 0.2, 1.0), up=(1, 0.3, 0))
        else:
            kit.orient(sword, rig.hand[1], p["weapon"], up=(0, 1, 0))
            n = V(p["shield"]).normalized()
            kit.orient(shield, rig.hand[0] + n * 0.065 + V((0, 0, -0.005)), n, up=p["shield_up"])

    return rig, pose, extra


# ---------------------------------------------------------------- детали новых видов

def glow(color, strength=3.0):
    m = kit.mat(color, "flat", grad=False, name="glow" + color)
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Emission Color"].default_value = (*kit.srgb(color), 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    return m


def hood(head, material, rim, r=0.156, tip=(-0.25, 0.0, 0.1)):
    """Капюшон: сфера с вырезом под лицо, кант и хвостик назад."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=4, radius=r)
    cut = [v for v in bm.verts if v.co.x > r * 0.45 and v.co.z < r * 0.6 or v.co.z < -r * 0.72]
    bmesh.ops.delete(bm, geom=cut, context="VERTS")
    ob = kit._from_bm(bm, material=material, parent=head, loc=(-0.012, 0, 0.012), smooth=True)
    md = ob.modifiers.new("solid", "SOLIDIFY")
    md.thickness = 0.018
    md.offset = 1
    pts = []
    for i in range(15):
        a = D(-125 + 250 * i / 14)
        y, z = math.sin(a) * r * 0.9, math.cos(a) * r * 0.82
        x = math.sqrt(max(r * r - y * y - z * z, 0.001)) * 0.93
        pts.append((x - 0.012, y * 1.03, z + 0.012))
    kit.tube(pts, 0.016, rim, head)
    mid = V(tip) * 0.55 + V((0, 0, 0.055))
    kit.tube([(-r * 0.6, 0, r * 0.62), tuple(mid), tip], [0.07, 0.045, 0.006], material, head, seg=8)


def make_cape(rig, material, half_top=0.13, half_bot=0.21, length=0.36, ragged=0.0, cols=9):
    """Короткий плащ; возвращает функцию update(p, anim)."""
    cape = kit.sheet([[(0, 0, 0)] * cols for _ in range(6)], material, rig.body, thickness=0.016)

    def update(p, anim):
        m = rig.chest_matrix(p)
        rows = []
        for r in range(6):
            t = r / 5.0
            row = []
            for col in range(cols):
                u = col / (cols - 1) * 2 - 1
                tear = ragged * (col % 2) if r == 5 else 0.0
                if anim == "dead":
                    row.append((-0.1 - 0.02 * math.cos(col * 2.0),
                                u * (half_top + (half_bot - half_top) * t),
                                rig.hip + rig.sh - length * t + tear))
                    continue
                top = m @ V((-0.095 + 0.02 * u * u, u * half_top, rig.sh + 0.012))
                back = -0.07 - 0.07 * t - 0.17 * p["sway"] * t ** 1.4 + 0.07 * u * u * t \
                    + 0.022 * math.cos(u * math.pi * 2.5) * t
                low = V((p["hips"].x + back, u * (half_top + (half_bot - half_top) * t) + 0.03 * p["swing"] * t,
                         top.z - t * (length - 0.09 * p["sway"]) + tear))
                q = top.lerp(low, min(1.0, t * 1.7))
                q.z = max(q.z, 0.02)
                row.append(tuple(q))
            rows.append(row)
        kit.set_sheet(cape, rows)

    return update


def dead_pose(p, spread=0.4):
    p.update(body_rot=(0, -88, 0), body_loc=V((0.36, 0, 0.13)), lean=-3, twist=8, head_yaw=35,
             handL=V((0.02, spread, 0.42)), handR=V((0.0, -spread, 0.36)),
             footL=V((0.06, 0.15, 0.02)), footR=V((-0.02, -0.17, 0)))


def keyed(rig, p, K, foot_y=0.12):
    """Кадр атаки из словаря: x, z, lean, twist, hr, hl, tip, fl, fr."""
    p.update(hips=V((K["x"], 0, rig.hip + K["z"])), lean=K["lean"], twist=K["twist"],
             handR=V(K["hr"]), handL=V(K["hl"]), weapon=V(K.get("tip", (1, 0, 0))),
             footL=V((K["fl"], foot_y, 0)), footR=V((K["fr"], -foot_y - 0.01, 0)),
             sway=K.get("sway", 0.5))


# ---------------------------------------------------------------- стрелок

def build_archer():
    blue = kit.mat("#2f74bc", "cloth")
    blue_l = kit.mat("#4a92d4", "cloth")
    blue_d = kit.mat(PAL["blue_dark"], "cloth")
    leather = kit.mat(PAL["leather"], "leather")
    leather_l = kit.mat("#9a6b42", "leather")
    wood = kit.mat("#a8713c", "wood")
    gold = kit.mat(PAL["gold"], "gold")
    steel = kit.mat(PAL["steel"], "metal")
    white = kit.mat("#f1ecdd", "cloth")
    skin = kit.mat(PAL["skin"], "skin")
    rig = Humanoid(hip=0.39, shoulder=0.26, width=0.145, hip_width=0.075, thigh=0.21, shin=0.21,
                   upper=0.165, fore=0.165, leg_r=0.063, arm_r=0.054,
                   leg_mat=kit.mat("#4d4038", "cloth"), arm_mat=blue_l, hand_mat=leather)
    c = rig.chest
    kit.lathe([(0.11, -0.02), (0.112, 0.08), (0.145, 0.19), (0.125, 0.255), (0.06, 0.29), (0, 0.295)],
              material=blue, parent=c, scale=(0.8, 1.0, 1))
    kit.lathe([(0.16, -0.12), (0.145, -0.06), (0.11, 0.03)], material=blue, parent=rig.hips,
              scale=(0.84, 1.0, 1))
    ring(rig.hips, 0.157, -0.108, 0.011, gold, sx=0.85)
    ring(c, 0.11, 0.035, 0.022, leather, sx=0.84)
    kit.box((0.02, 0.045, 0.04), (0.103, 0, 0.035), gold, c)
    kit.tube([(0.02, 0.125, 0.27), (0.125, 0.04, 0.17), (0.095, -0.1, 0.05)], 0.017, leather_l, c)
    for s in (1, -1):
        kit.sphere(0.066, (0, s * 0.142, 0.235), blue_d, c, scale=(1, 1.05, 0.85))
    for side, u, f, h in rig.arms:
        kit.cyl(0.06, 0.09, (0, 0, 0.11), leather_l, f, bevel=0.012)
    # колчан за спиной
    q = kit.empty("quiver", c, (-0.165, -0.03, 0.17), (D(-28), D(-8), 0))
    kit.lathe([(0.052, -0.17), (0.07, 0.15), (0.074, 0.18)], material=leather_l, parent=q, seg=16)
    ring(q, 0.072, 0.15, 0.012, gold)
    for k, (x, y) in enumerate(((0.02, 0.025), (-0.025, -0.01), (0.015, -0.035), (-0.01, 0.038))):
        top = 0.29 + 0.025 * (k % 2)
        kit.tube([(x, y, 0.15), (x * 1.5, y * 1.5, top)], 0.008, wood, q)
        for rz in (0, D(90)):
            kit.extrude([(-0.028, -0.055), (0, -0.07), (0.028, -0.055), (0.022, 0.015), (0, 0.035),
                         (-0.022, 0.015)], 0.006, (x * 1.5, y * 1.5, top), white if k % 2 else blue_l, q,
                        rot=(0, 0, rz), plane="xz", bevel=0.0)
    # голова
    h = rig.head
    face(h, skin, 0.124)
    kit.sphere(0.08, (0.06, 0, 0.075), kit.mat("#8a5a2c", "cloth"), h, scale=(0.9, 1.25, 0.55))
    hood(h, blue, gold, r=0.153, tip=(-0.25, 0, 0.09))
    ring(c, 0.085, 0.275, 0.028, blue_d, sx=0.95)
    cape = make_cape(rig, kit.mat("#245f9e", "cloth"), half_top=0.135, half_bot=0.2, length=0.34)
    # лук: +X вдоль стрелы, +Z вдоль древка
    bow = kit.empty("bow", rig.root)
    zs = [-1, -0.82, -0.55, -0.28, -0.08, 0, 0.08, 0.28, 0.55, 0.82, 1]
    half = 0.43
    pts = [(-0.14 * abs(z) ** 2 + (0.035 if abs(z) == 1 else 0), 0, z * half) for z in zs]
    kit.tube(pts, [0.011, 0.018, 0.026, 0.031, 0.03, 0.033, 0.03, 0.031, 0.026, 0.018, 0.011],
             wood, bow, seg=10)
    kit.cyl(0.036, 0.1, (0, 0, 0), leather, bow)
    for s in (1, -1):
        kit.sphere(0.022, (-0.105, 0, s * half), gold, bow)
    tips = [(-0.105, 0, half), (-0.105, 0, -half)]
    string = kit.tube([tips[0], (-0.105, 0, 0), tips[1]], 0.0065, white, bow)
    arrow = kit.empty("arrow", rig.root)
    kit.tube([(0, 0, 0), (0.5, 0, 0)], 0.012, kit.mat("#d8b070", "wood"), arrow)
    kit.cone(0.032, 0.0, 0.085, (0.53, 0, 0), steel, arrow, rot=(0, D(90), 0), seg=8)
    for plane in ("xz", "xy"):
        kit.extrude([(0.0, -0.04), (0.11, 0.0), (0.0, 0.04), (0.025, 0)], 0.005, (0.01, 0, 0),
                    white, arrow, plane=plane, bevel=0.0)

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.07, -0.22, 0.46)), handL=V((0.17, 0.22, 0.47)))
        p.update(sway=0.15, bow=(1.0, 0.35, -0.1), bow_up=(0.12, 0.16, 1.0), pull=None, arrow=False)
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.27, lift=0.17, arm=0.17, arm_l=0.5)
            p["bow_up"] = (0.3 + 0.18 * p["swing"], 0.18, 1.0)
        elif anim == "attack":
            K = [
                dict(x=0.0, z=-0.02, lean=2, twist=-30, hl=(0.34, 0.07, 0.6), hr=(0.17, -0.03, 0.6),
                     fl=0.17, fr=-0.14, sway=0.2),
                dict(x=-0.02, z=-0.03, lean=-4, twist=-46, hl=(0.36, 0.07, 0.65), hr=(-0.04, -0.13, 0.67),
                     fl=0.2, fr=-0.17, sway=0.3),
                dict(x=0.0, z=-0.03, lean=-1, twist=-46, hl=(0.37, 0.07, 0.64), hr=(-0.17, -0.22, 0.66),
                     fl=0.2, fr=-0.17, sway=0.8),
                dict(x=0.02, z=-0.02, lean=4, twist=-26, hl=(0.29, 0.14, 0.51), hr=(-0.03, -0.27, 0.55),
                     fl=0.16, fr=-0.14, sway=0.4),
            ][i]
            keyed(rig, p, K)
            p["bow"] = (1.0, 0.0, 0.0)
            p["bow_up"] = (0.0, 0.14, 1.0) if i < 3 else (0.35, 0.2, 1.0)
            p["arrow"] = i < 2
            p["pull"] = p["handR"] if i < 2 else None
        elif anim == "dead":
            dead_pose(p)
        return p

    def extra(p, anim, i):
        cape(p, anim)
        arrow.hide_render = not p["arrow"]
        for ob in arrow.children:
            ob.hide_render = not p["arrow"]
        if anim == "dead":
            kit.orient(bow, V((0.0, -0.46, 0.035)), (0, 0, 1), up=(1, -0.15, 0))
            kit.set_tube(string, [tips[0], (-0.105, 0, 0), tips[1]])
            return
        kit.orient(bow, rig.hand[0], p["bow"], up=p["bow_up"])
        nock = V((-0.105, 0, 0))
        if p["pull"] is not None:
            f = V(p["bow"]).normalized()
            d = max(0.105, (rig.hand[0] - rig.hand[1]).dot(f))
            nock = V((-d, 0, 0))
            aim_dir = (rig.hand[0] - rig.hand[1]).normalized()
            kit.orient(bow, rig.hand[0], aim_dir, up=p["bow_up"])
            nock = V((-(rig.hand[0] - rig.hand[1]).length, 0, 0))
            kit.orient(arrow, rig.hand[1], aim_dir)
        kit.set_tube(string, [tips[0], tuple(nock), tips[1]])

    return rig, pose, extra


# ---------------------------------------------------------------- инженер

def build_engineer():
    blue = kit.mat("#3d86cc", "cloth")
    blue_d = kit.mat(PAL["blue_dark"], "cloth")
    apron = kit.mat("#a4713f", "leather")
    leather = kit.mat(PAL["leather"], "leather")
    wood = kit.mat(PAL["wood_light"], "wood")
    iron = kit.mat("#7d8492", "iron")
    gold = kit.mat(PAL["gold"], "gold")
    skin = kit.mat(PAL["skin"], "skin")
    beard = kit.mat("#c4622c", "cloth")
    lens = kit.mat("#8fe0ee", "metal")
    rig = Humanoid(hip=0.34, shoulder=0.27, width=0.215, hip_width=0.11, thigh=0.18, shin=0.18,
                   upper=0.165, fore=0.16, leg_r=0.09, arm_r=0.08,
                   leg_mat=kit.mat("#3f4658", "cloth"), arm_mat=blue, hand_mat=apron)
    c = rig.chest
    kit.lathe([(0.175, -0.04), (0.2, 0.07), (0.212, 0.18), (0.17, 0.27), (0.08, 0.32), (0, 0.325)],
              material=blue, parent=c, scale=(0.84, 1.0, 1))
    kit.lathe([(0.198, -0.07), (0.19, -0.02), (0.17, 0.05)], material=blue_d, parent=rig.hips,
              scale=(0.86, 1.0, 1))
    # фартук
    kit.extrude([(-0.09, 0.22), (0.09, 0.22), (0.13, 0.0), (-0.13, 0.0)], 0.03, (0.175, 0, 0),
                apron, c, rot=(0, D(-3), 0))
    kit.extrude([(-0.14, 0.04), (0.14, 0.04), (0.16, -0.2), (-0.16, -0.2)], 0.028, (0.182, 0, 0),
                apron, rig.hips, rot=(0, D(-9), 0))
    for s in (1, -1):
        kit.tube([(0.19, s * 0.08, 0.21), (0.12, s * 0.11, 0.3), (-0.02, s * 0.09, 0.32),
                  (-0.15, s * 0.05, 0.2)], 0.016, leather, c)
        kit.sphere(0.02, (0.2, s * 0.075, 0.2), gold, c)
        kit.sphere(0.105, (0, s * 0.205, 0.245), blue, c, scale=(1, 1, 0.85))
    ring(c, 0.195, 0.015, 0.027, leather, sx=0.87)
    for y in (-0.09, 0.09):
        kit.box((0.03, 0.06, 0.09), (0.19, y, -0.035), leather, rig.hips, rot=(0, D(-8), 0))
        kit.cyl(0.012, 0.09, (0.205, y, 0.02), iron, rig.hips)
    # сумка с инструментом
    bag = kit.empty("bag", c, (-0.2, 0.03, 0.09))
    kit.box((0.13, 0.25, 0.19), (0, 0, 0), leather, bag, bevel=0.055)
    kit.box((0.145, 0.26, 0.075), (-0.004, 0, 0.07), apron, bag, bevel=0.03)
    kit.tube([(0, 0.06, 0.08), (-0.02, 0.12, 0.26)], 0.018, wood, bag)
    kit.box((0.05, 0.09, 0.045), (-0.022, 0.125, 0.27), iron, bag)
    kit.tube([(0, -0.06, 0.08), (-0.03, -0.1, 0.23)], 0.015, iron, bag)
    for s in (1, -1):
        kit.tube([(-0.03, -0.1, 0.23), (-0.035, -0.1 + s * 0.035, 0.28)], 0.014, iron, bag)
    # голова: лысина, борода лопатой, очки
    h = rig.head
    face(h, skin, 0.14)
    kit.sphere(0.096, (0.075, 0, -0.095), beard, h, scale=(0.9, 1.3, 1.0))
    kit.sphere(0.055, (0.085, 0, -0.17), beard, h, scale=(0.8, 1.15, 1.0))
    for s in (1, -1):
        kit.sphere(0.035, (0.132, s * 0.038, -0.052), beard, h, scale=(0.8, 1.4, 0.7))
        kit.sphere(0.06, (-0.05, s * 0.115, -0.01), beard, h, scale=(1.1, 0.6, 1.2))
    kit.lathe([(0.147, 0.035), (0.14, 0.085), (0.105, 0.135), (0.05, 0.16), (0, 0.165)], (-0.012, 0, 0),
              leather, h, seg=28)
    ring(h, 0.146, 0.065, 0.014, apron, x=-0.008)
    for s in (1, -1):
        g = kit.empty("gog", h, (0.135, s * 0.052, 0.08), (0, D(68), 0))
        kit.cyl(0.043, 0.035, (0, 0, 0), gold, g, bevel=0.008)
        kit.cyl(0.031, 0.01, (0, 0, 0.02), lens, g, bevel=0.003)
    # молот: +X вдоль рукояти, рука в начале
    ham = kit.empty("hammer", rig.root)
    kit.cyl(0.028, 0.56, (0.18, 0, 0), wood, ham, rot=(0, D(90), 0), bevel=0.006)
    kit.box((0.17, 0.3, 0.17), (0.5, 0, 0), iron, ham, bevel=0.03)
    for s in (1, -1):
        kit.box((0.19, 0.035, 0.19), (0.5, s * 0.105, 0), gold, ham, bevel=0.012)
    kit.sphere(0.035, (-0.11, 0, 0), gold, ham)

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.16, -0.27, 0.43)), handL=V((0.1, 0.3, 0.38)),
                      weapon=V((-0.5, -0.12, 0.85)))
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.23, lift=0.15, arm=0.06, arm_l=2.6)
            p["weapon"] = V((-0.55 - 0.08 * p["swing"], -0.14, 0.82))
        elif anim == "attack":
            K = [
                dict(x=-0.03, z=-0.01, lean=-6, twist=-20, hr=(0.02, -0.22, 0.72), hl=(0.14, 0.02, 0.68),
                     tip=(-0.6, -0.1, 0.9), fl=0.13, fr=-0.11),
                dict(x=-0.05, z=0.0, lean=-15, twist=-28, hr=(-0.05, -0.17, 0.86), hl=(0.05, 0.0, 0.83),
                     tip=(-1.0, -0.05, 0.35), fl=0.14, fr=-0.12),
                dict(x=0.09, z=-0.08, lean=32, twist=12, hr=(0.4, -0.13, 0.3), hl=(0.38, 0.05, 0.3),
                     tip=(0.85, 0.0, -0.48), fl=0.29, fr=-0.15),
                dict(x=0.06, z=-0.06, lean=22, twist=8, hr=(0.33, -0.17, 0.37), hl=(0.3, 0.06, 0.37),
                     tip=(0.95, -0.05, -0.1), fl=0.25, fr=-0.14),
            ][i]
            keyed(rig, p, K, foot_y=0.15)
        elif anim == "dead":
            dead_pose(p, 0.44)
        return p

    def extra(p, anim, i):
        if anim == "dead":
            kit.orient(ham, V((-0.2, -0.45, 0.09)), (1, -0.05, 0))
        else:
            kit.orient(ham, rig.hand[1], p["weapon"], up=(0, 1, 0))

    return rig, pose, extra


# ---------------------------------------------------------------- бегун

def build_runner():
    bog = kit.mat("#6c7a34", "cloth")
    bog_d = kit.mat("#4a5428", "cloth")
    rust = kit.mat("#b4553a", "cloth")
    leather = kit.mat(PAL["leather"], "leather")
    skin = kit.mat("#d99b72", "skin")
    steel = kit.mat("#d5dde8", "metal")
    iron = kit.mat(PAL["iron"], "iron")
    rig = Humanoid(hip=0.34, shoulder=0.215, width=0.12, hip_width=0.066, thigh=0.19, shin=0.19,
                   upper=0.145, fore=0.15, leg_r=0.052, arm_r=0.046,
                   leg_mat=kit.mat("#5a4434", "cloth"), arm_mat=bog_d, hand_mat=skin)
    c = rig.chest
    kit.lathe([(0.085, -0.02), (0.092, 0.07), (0.12, 0.16), (0.105, 0.215), (0.05, 0.245), (0, 0.25)],
              material=bog_d, parent=c, scale=(0.8, 1.0, 1))
    kit.lathe([(0.128, -0.085), (0.11, -0.04), (0.088, 0.02)], material=leather, parent=rig.hips,
              scale=(0.85, 1.0, 1))
    ring(c, 0.09, 0.03, 0.02, rust, sx=0.84)
    kit.tube([(0, 0.1, 0.22), (0.098, 0, 0.12), (0.06, -0.09, 0.03)], 0.015, leather, c)
    h = rig.head
    face(h, skin, 0.112)
    kit.sphere(0.084, (0.048, 0, -0.052), rust, h, scale=(1.05, 1.2, 0.75))  # повязка на лице
    hood(h, bog, bog_d, r=0.143, tip=(-0.33, 0, 0.06))
    ring(c, 0.078, 0.228, 0.028, bog, sx=1.0)
    cape = make_cape(rig, bog, half_top=0.11, half_bot=0.17, length=0.29, ragged=0.045)
    knives = []
    for _ in range(2):
        g = kit.empty("dagger", rig.root)
        kit.extrude([(0.04, -0.035), (0.21, -0.038), (0.33, 0.012), (0.2, 0.038), (0.04, 0.032)], 0.018,
                    material=steel, parent=g, plane="xz", bevel=0.004)
        kit.box((0.028, 0.035, 0.11), (0.04, 0, 0), iron, g)
        kit.cyl(0.018, 0.08, (-0.005, 0, 0), leather, g, rot=(0, D(90), 0))
        knives.append(g)

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.17, -0.21, 0.38)), handL=V((0.19, 0.2, 0.4)))
        p.update(lean=20, sway=0.4, wl=(0.8, 0.2, 0.35), wr=(0.7, -0.2, -0.2), head_pitch=-10)
        p["hips"] = V((0.0, 0, rig.hip - 0.04))
        p["footL"], p["footR"] = V((0.1, 0.11, 0)), V((-0.11, -0.11, 0))
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.29, lift=0.2, arm=0.22, arm_l=1.0)
            p["lean"] = 34
            p["hips"].x = 0.05
            p["sway"] = 1.25
            s = p["swing"]
            p["handR"] = V((0.05 - 0.2 * s, -0.23, 0.38 + 0.07 * abs(s)))
            p["handL"] = V((0.05 + 0.2 * s, 0.23, 0.38 + 0.07 * abs(s)))
            p["wr"] = (-s, -0.25, -0.15)
            p["wl"] = (s, 0.25, -0.15)
        elif anim == "attack":
            K = [
                dict(x=-0.04, z=-0.06, lean=12, twist=-26, hr=(-0.08, -0.24, 0.45), hl=(0.24, 0.14, 0.44),
                     fl=0.14, fr=-0.14, wr=(1, 0, 0.1), wl=(0.6, 0.1, 0.7)),
                dict(x=0.06, z=-0.09, lean=34, twist=30, hr=(0.4, -0.08, 0.38), hl=(-0.02, 0.26, 0.42),
                     fl=0.28, fr=-0.16, wr=(1, 0.15, -0.1), wl=(0.3, 0.4, 0.6)),
                dict(x=0.1, z=-0.1, lean=36, twist=-32, hr=(0.02, -0.28, 0.4), hl=(0.43, 0.04, 0.36),
                     fl=0.3, fr=-0.16, wr=(0.2, -0.6, 0.5), wl=(1, -0.15, -0.1)),
                dict(x=0.03, z=-0.07, lean=24, twist=0, hr=(0.22, -0.2, 0.34), hl=(0.24, 0.19, 0.36),
                     fl=0.19, fr=-0.14, wr=(0.8, -0.2, -0.3), wl=(0.8, 0.2, -0.3)),
            ][i]
            keyed(rig, p, K, foot_y=0.11)
            p["wr"], p["wl"] = K["wr"], K["wl"]
        return p

    def extra(p, anim, i):
        cape(p, anim)
        kit.orient(knives[0], rig.hand[0], p["wl"], up=(0, 0.3, 1))
        kit.orient(knives[1], rig.hand[1], p["wr"], up=(0, -0.3, 1))

    return rig, pose, extra


# ---------------------------------------------------------------- рыцарь

def build_knight():
    iron = kit.mat("#6c6c7a", "iron")
    iron_l = kit.mat("#92929c", "iron")
    iron_d = kit.mat("#48464f", "iron")
    red = kit.mat("#a8392c", "cloth")
    red_m = kit.mat("#a8392c", "matte")
    bone = kit.mat("#e3d3b0", "matte")
    brass = kit.mat("#b07a3c", "gold")
    leather = kit.mat(PAL["leather"], "leather")
    dark = kit.mat("#141216", "flat", grad=False)
    rig = Humanoid(hip=0.39, shoulder=0.29, width=0.225, hip_width=0.11, thigh=0.21, shin=0.21,
                   upper=0.18, fore=0.175, leg_r=0.095, arm_r=0.082,
                   leg_mat=iron_d, arm_mat=iron, hand_mat=iron_d, boot_mat=iron)
    c = rig.chest
    kit.lathe([(0.155, -0.02), (0.175, 0.09), (0.235, 0.22), (0.21, 0.31), (0.1, 0.36), (0, 0.365)],
              material=iron, parent=c, scale=(0.82, 1.0, 1))
    kit.lathe([(0.23, -0.14), (0.2, -0.07), (0.155, 0.03)], material=iron_d, parent=rig.hips,
              scale=(0.84, 1.0, 1))
    kit.extrude([(-0.085, 0.04), (0.085, 0.04), (0.11, -0.22), (0.035, -0.18), (0, -0.25),
                 (-0.05, -0.18), (-0.11, -0.22)], 0.024, (0.19, 0, 0), red, rig.hips, rot=(0, D(-10), 0))
    ring(c, 0.168, 0.015, 0.028, leather, sx=0.85)
    kit.box((0.025, 0.07, 0.06), (0.152, 0, 0.015), brass, c)
    for s in (1, -1):
        kit.sphere(0.13, (0, s * 0.245, 0.3), iron_l, c, scale=(1.1, 1.1, 0.85))
        g = kit.empty("p", c, (0, s * 0.25, 0.28), (D(-s * 25), 0, 0))
        ring(g, 0.128, -0.015, 0.016, red_m)
        kit.cone(0.035, 0.0, 0.11, (0, s * 0.285, 0.4), bone, c, rot=(D(-s * 35), 0, 0), seg=10)
    ring(c, 0.115, 0.355, 0.035, red, sx=0.95)
    h = rig.head
    kit.lathe([(0.13, -0.1), (0.155, -0.04), (0.158, 0.05), (0.138, 0.11), (0.085, 0.155), (0, 0.17)],
              material=iron, parent=h, seg=32)
    kit.box((0.035, 0.2, 0.038), (0.147, 0, 0.022), dark, h, bevel=0.008)
    kit.box((0.04, 0.028, 0.13), (0.153, 0, -0.05), dark, h, bevel=0.006)
    ring(h, 0.155, 0.063, 0.012, brass)
    kit.box((0.2, 0.035, 0.05), (-0.01, 0, 0.165), red_m, h, bevel=0.015)
    for s in (1, -1):
        kit.tube([(0.0, s * 0.13, 0.07), (0.0, s * 0.245, 0.09), (0.015, s * 0.3, 0.16),
                  (0.05, s * 0.29, 0.26)], [0.052, 0.042, 0.027, 0.004], bone, h, seg=10)
    cape = make_cape(rig, kit.mat("#7c2b24", "cloth"), half_top=0.18, half_bot=0.27, length=0.48,
                     ragged=0.07)
    # булава
    mace = kit.empty("mace", rig.root)
    kit.cyl(0.028, 0.42, (0.13, 0, 0), leather, mace, rot=(0, D(90), 0), bevel=0.006)
    kit.sphere(0.04, (-0.085, 0, 0), brass, mace)
    kit.sphere(0.095, (0.4, 0, 0), iron_l, mace)
    for k in range(6):
        a = 2 * math.pi * k / 6
        kit.cone(0.035, 0.0, 0.085, (0.4, math.cos(a) * 0.115, math.sin(a) * 0.115), bone, mace,
                 rot=(a - D(90), 0, 0), seg=8)
    kit.cone(0.035, 0.0, 0.085, (0.53, 0, 0), bone, mace, rot=(0, D(90), 0), seg=8)
    # башенный щит (смотрит по +X)
    shield = kit.empty("shield", rig.root)
    ys = [-0.19, -0.127, -0.063, 0, 0.063, 0.127, 0.19]
    zs = [-0.31, -0.15, 0.0, 0.15, 0.29]
    bend = lambda y: -1.2 * y * y
    kit.sheet([[(bend(y), y, z) for y in ys] for z in zs], red_m, shield, thickness=0.04)
    for z in (zs[0], zs[-1]):
        kit.tube([(bend(y), y, z) for y in ys], 0.028, iron_l, shield, seg=8)
    for y in (ys[0], ys[-1]):
        kit.tube([(bend(y), y, z) for z in zs], 0.028, iron_l, shield, seg=8)
    kit.tube([(0.028, 0, z) for z in zs], 0.022, iron_d, shield)
    kit.sphere(0.07, (0.035, 0, 0.03), brass, shield, scale=(0.6, 1, 1))
    for y in (-0.13, 0.13):
        for z in (-0.23, 0.21):
            kit.sphere(0.022, (bend(y) + 0.025, y, z), brass, shield)

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.1, -0.34, 0.45)), handL=V((0.2, 0.26, 0.45)),
                      weapon=V((0.35, -0.28, 1.0)), shield=V((1.0, 0.3, 0.0)))
        p["sway"] = 0.1
        p["footL"], p["footR"] = V((0.06, 0.15, 0)), V((-0.06, -0.15, 0))
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.24, lift=0.13, arm=0.13, arm_l=0.4)
            p["roll"] *= 2.0
            p["weapon"] = V((0.4 + 0.4 * p["swing"], -0.32, 1.0))
            p["sway"] = 0.5
        elif anim == "attack":
            K = [
                dict(x=-0.03, z=-0.02, lean=-4, twist=-26, hr=(-0.04, -0.36, 0.72), hl=(0.26, 0.21, 0.48),
                     tip=(-0.4, -0.2, 1.0), fl=0.13, fr=-0.12, sway=0.1),
                dict(x=-0.05, z=-0.01, lean=-11, twist=-40, hr=(-0.1, -0.3, 0.88), hl=(0.28, 0.2, 0.52),
                     tip=(-1.0, 0.0, 0.55), fl=0.14, fr=-0.13, sway=0.0),
                dict(x=0.1, z=-0.08, lean=26, twist=28, hr=(0.44, -0.15, 0.4), hl=(0.06, 0.38, 0.42),
                     tip=(1.0, 0.12, -0.35), fl=0.3, fr=-0.16, sway=0.9),
                dict(x=0.07, z=-0.06, lean=18, twist=30, hr=(0.34, -0.08, 0.33), hl=(0.1, 0.36, 0.43),
                     tip=(0.7, 0.45, -0.45), fl=0.25, fr=-0.15, sway=0.5),
            ][i]
            keyed(rig, p, K, foot_y=0.15)
        return p

    def extra(p, anim, i):
        cape(p, anim)
        kit.orient(mace, rig.hand[1], p["weapon"], up=(0, 1, 0))
        n = V(p["shield"]).normalized()
        kit.orient(shield, rig.hand[0] + n * 0.085 + V((0, 0, -0.04)), n)

    return rig, pose, extra


# ---------------------------------------------------------------- сапёр

def build_sapper():
    ochre = kit.mat("#d79a2b", "cloth")
    ochre_d = kit.mat("#94691f", "cloth")
    leather = kit.mat(PAL["leather"], "leather")
    wood = kit.mat("#9a5f30", "wood")
    wood_l = kit.mat(PAL["wood_light"], "wood")
    iron = kit.mat("#5b5f6c", "iron")
    steel = kit.mat("#aeb6c4", "metal")
    rust = kit.mat("#a8402f", "cloth")
    skin = kit.mat(PAL["skin"], "skin")
    rope = kit.mat("#e8dcc0", "cloth")
    rig = Humanoid(hip=0.32, shoulder=0.24, width=0.155, hip_width=0.082, thigh=0.17, shin=0.17,
                   upper=0.14, fore=0.145, leg_r=0.068, arm_r=0.06,
                   leg_mat=kit.mat("#5a4838", "cloth"), arm_mat=ochre, hand_mat=leather)
    c = rig.chest
    kit.lathe([(0.128, -0.02), (0.14, 0.08), (0.158, 0.18), (0.13, 0.245), (0.065, 0.285), (0, 0.29)],
              material=ochre, parent=c, scale=(0.82, 1.0, 1))
    kit.lathe([(0.172, -0.1), (0.16, -0.05), (0.128, 0.03)], material=ochre_d, parent=rig.hips,
              scale=(0.85, 1.0, 1))
    ring(c, 0.135, 0.03, 0.022, leather, sx=0.85)
    for s in (1, -1):
        kit.sphere(0.07, (0, s * 0.148, 0.22), ochre_d, c, scale=(1, 1.05, 0.85))
        kit.tube([(0.09, s * 0.08, 0.02), (0.125, s * 0.085, 0.18), (0.02, s * 0.095, 0.28),
                  (-0.14, s * 0.08, 0.22)], 0.018, leather, c)
    # бочонок с порохом
    keg = kit.empty("keg", c, (-0.24, 0, 0.19), (0, D(-12), 0))
    kit.lathe([(0.115, -0.19), (0.152, -0.1), (0.165, 0.0), (0.152, 0.1), (0.115, 0.19)],
              material=wood, parent=keg, seg=24)
    for z, r in ((-0.165, 0.126), (-0.075, 0.157), (0.075, 0.157), (0.165, 0.126)):
        ring(keg, r - 0.006, z, 0.016, iron)
    kit.cyl(0.1, 0.012, (0, 0, 0.194), wood_l, keg)
    kit.tube([(0, 0, 0.19), (-0.02, 0.015, 0.26), (-0.075, -0.01, 0.29), (-0.1, 0.02, 0.33)], 0.014,
             rope, keg)
    spark = kit.empty("spark", keg, (-0.1, 0.02, 0.345))
    kit.sphere(0.035, (0, 0, 0), glow("#ffb31a", 1.4), spark)
    for k in range(6):
        a = 2 * math.pi * k / 6
        d = V((math.cos(a), math.sin(a) * 0.6, math.sin(a * 2 + 1) * 0.5 + 0.5)).normalized()
        kit.tube([tuple(d * 0.03), tuple(d * (0.1 if k % 2 else 0.075))], [0.014, 0.003],
                 glow("#ff5a08", 1.2), spark)
    h = rig.head
    face(h, skin, 0.122, beard=kit.mat("#3c2a20", "cloth"))
    kit.lathe([(0.133, 0.025), (0.128, 0.08), (0.092, 0.128), (0.04, 0.148), (0, 0.15)], (-0.01, 0, 0),
              leather, h, seg=28)
    ring(h, 0.13, 0.052, 0.017, rust, x=-0.008)
    kit.tube([(-0.12, 0, 0.05), (-0.2, 0.02, 0.01), (-0.25, 0.03, -0.05)], [0.035, 0.03, 0.01], rust, h)
    ring(c, 0.09, 0.27, 0.028, rust, sx=0.95)
    # кирка: +X вдоль рукояти
    pick = kit.empty("pick", rig.root)
    kit.cyl(0.023, 0.54, (0.17, 0, 0), wood_l, pick, rot=(0, D(90), 0), bevel=0.005)
    kit.tube([(0.31, 0, -0.22), (0.4, 0, -0.13), (0.445, 0, 0), (0.4, 0, 0.13), (0.31, 0, 0.22)],
             [0.004, 0.028, 0.046, 0.028, 0.004], steel, pick, seg=10)
    kit.box((0.07, 0.065, 0.085), (0.43, 0, 0), iron, pick)

    def pose(anim, i):
        p = base_pose(rig, handR=V((0.17, -0.22, 0.38)), handL=V((0.14, 0.2, 0.36)),
                      weapon=V((0.25, -0.35, 0.9)))
        p["lean"] = 14
        if anim == "walk":
            walk_pose(rig, i, p, stride=0.21, lift=0.14, arm=0.11, arm_l=1.5)
            p["lean"] = 21
            p["weapon"] = V((0.35 + 0.3 * p["swing"], -0.38, 0.85))
        elif anim == "attack":
            K = [
                dict(x=-0.03, z=-0.02, lean=2, twist=-22, hr=(0.0, -0.23, 0.62), hl=(0.14, 0.0, 0.56),
                     tip=(-0.45, -0.15, 0.9), fl=0.12, fr=-0.11),
                dict(x=-0.05, z=-0.01, lean=-8, twist=-30, hr=(-0.08, -0.18, 0.74), hl=(0.05, -0.02, 0.69),
                     tip=(-1.0, -0.05, 0.45), fl=0.13, fr=-0.12),
                dict(x=0.09, z=-0.07, lean=36, twist=14, hr=(0.36, -0.12, 0.3), hl=(0.33, 0.06, 0.3),
                     tip=(0.85, 0.0, -0.5), fl=0.27, fr=-0.14),
                dict(x=0.05, z=-0.05, lean=26, twist=8, hr=(0.28, -0.17, 0.35), hl=(0.26, 0.05, 0.36),
                     tip=(0.95, -0.05, 0.05), fl=0.22, fr=-0.13),
            ][i]
            keyed(rig, p, K)
        return p

    def extra(p, anim, i):
        kit.orient(pick, rig.hand[1], p["weapon"], up=(1, 0, 0) if abs(V(p["weapon"]).z) > 0.6 else (0, 0, 1))
        s = 1.0 + 0.25 * ((i % 2) * 2 - 1)
        spark.scale = (s, s, s)
        spark.rotation_euler = (0, 0, i * 0.7)

    return rig, pose, extra


# ---------------------------------------------------------------- таран

def build_ram(broken=False):
    wood = kit.mat("#8a5a30", "wood")
    wood_d = kit.mat(PAL["wood_dark"], "wood")
    wood_l = kit.mat(PAL["wood_light"], "wood")
    iron = kit.mat("#5f6270", "iron")
    iron_d = kit.mat(PAL["iron_dark"], "iron")
    hide = kit.mat("#b98c62", "cloth")
    hide_d = kit.mat("#5e4034", "cloth")
    red = kit.mat("#b4432f", "matte")
    brass = kit.mat("#c28a40", "gold")
    rope = kit.mat("#d8c498", "cloth")
    skin = kit.mat(PAL["skin"], "skin")
    bone = kit.mat("#e3d3b0", "matte")
    root = kit.empty("ramroot")
    rnd = random.Random(7)
    # колёса
    wheels = []
    for x in (-0.36, 0.4):
        for s in (1, -1):
            w = kit.empty("wheel", root, (x, s * 0.34, 0.18))
            d = kit.empty("wd", w, rot=(D(90), 0, 0))
            kit.lathe([(0.135, -0.04), (0.18, -0.04), (0.18, 0.04), (0.135, 0.04), (0.135, -0.04)],
                      material=wood_d, parent=d, seg=24, smooth=False)
            ring(d, 0.172, 0.0, 0.014, iron)
            for k in range(6):
                a = 2 * math.pi * k / 6
                kit.capsule((0, 0, 0), (math.cos(a) * 0.145, math.sin(a) * 0.145, 0), 0.022, material=wood_l,
                            parent=d)
            kit.cyl(0.05, 0.11, (0, 0, 0), iron, d)
            wheels.append(w)
    # рама
    for s in (1, -1):
        kit.box((1.12, 0.08, 0.09), (0.0, s * 0.25, 0.22), wood, root)
    for x in (-0.53, -0.1, 0.53):
        kit.box((0.08, 0.6, 0.075), (x, 0, 0.22), wood_d, root)
    for x in (-0.47, 0.47):
        for s in (1, -1):
            top = 0.66 if not broken or (x > 0) == (s > 0) else 0.52
            kit.capsule((x, s * 0.25, 0.22), (x * 0.95, s * 0.24, top), 0.04, material=wood, parent=root)
    if not broken:
        for s in (1, -1):
            kit.box((1.08, 0.06, 0.06), (0, s * 0.25, 0.66), wood_d, root)
    kit.box((1.12, 0.055, 0.055), (0, 0, 0.9 if not broken else 0.82), wood_d, root)
    for x in (-0.47, 0.47):
        for s in (1, -1):
            kit.capsule((x, s * 0.25, 0.64 if not broken or (x > 0) == (s > 0) else 0.52),
                        (x, 0, 0.9 if not broken else 0.82), 0.028, material=wood, parent=root)
    if not broken:
        # крыша: доски и шкуры внахлёст
        for s in (1, -1):
            ang = math.atan2(0.29, 0.37)
            for k in range(8):
                x = -0.51 + k * 0.1457
                m = [wood, wood_d, wood, wood][(k + (s > 0) * 2) % 4]
                kit.box((0.142, 0.47, 0.035), (x, s * 0.175, 0.785 + rnd.uniform(-0.006, 0.006)), m, root,
                        rot=(-s * ang, 0, 0), bevel=0.012)
            # шкуры внахлёст поверх досок, с рваным краем
            for x0, wdt, low, mt in ((-0.55, 0.42, 0.36, hide), (0.1, 0.4, 0.31, hide_d)):
                x0 = x0 if s > 0 else -x0 - wdt
                grid = []
                for r in range(5):
                    t = r / 4.0
                    row = []
                    for col in range(7):
                        d = 0.004 + (low - 0.004) * t + (0.04 if r == 4 and col % 2 else 0.0)
                        y = d * math.cos(ang)
                        row.append((x0 + wdt * col / 6, s * y,
                                    0.968 - d * math.sin(ang) + 0.008 * math.sin(col * 2.3 + r)))
                    grid.append(row)
                kit.sheet(grid, mt, root, thickness=0.02)
            for x in (-0.3, 0.12, 0.45):
                for t in (0.25, 0.72):
                    kit.sphere(0.018, (x, s * (0.02 + 0.33 * t), 0.945 - 0.27 * t), iron_d, root)
        kit.cyl(0.033, 1.18, (0, 0, 0.945), iron, root, rot=(0, D(90), 0))
        for s in (1, -1):
            for x in (-0.3, 0.06, 0.42):
                g = kit.empty("sh", root, (x, s * 0.385, 0.57), (0, 0, D(90 * s)))
                round_shield(g, 0.14, red, iron_d, brass, brass)
        for x in (-0.57, 0.57):
            kit.extrude([(-0.29, 0.67), (0.29, 0.67), (0, 0.9)], 0.025, (x * 0.98, 0, 0), hide_d, root)
    else:
        kit.box((0.14, 0.42, 0.03), (-0.34, 0.17, 0.72), hide, root, rot=(D(-42), 0, D(6)))
        kit.box((0.12, 0.3, 0.03), (0.28, -0.22, 0.66), wood, root, rot=(D(52), 0, D(-12)))
        kit.extrude([(0.0, 0.0), (0.24, 0.02), (0.2, -0.2), (0.13, -0.12), (0.06, -0.24)], 0.014,
                    (-0.05, 0.27, 0.6), hide_d, root, plane="xz")
        for loc, rz, m in (((-0.2, 0.55, 0.03), 35, wood), ((0.35, -0.55, 0.03), -50, wood_l),
                           ((0.66, 0.4, 0.025), 80, hide_d), ((-0.62, -0.46, 0.03), 12, wood_d)):
            kit.box((0.26, 0.07, 0.035), loc, m, root, rot=(0, 0, D(rz)))
        g = kit.empty("sh", root, (0.1, -0.56, 0.035), (0, D(-90), 0))
        round_shield(g, 0.13, red, iron_d, brass, brass)
    # бревно на верёвках
    log = kit.empty("log", root)
    kit.cyl(0.115, 1.3, (0.08, 0, 0.45), wood_l, log, rot=(0, D(90), 0), bevel=0.02)
    kit.cyl(0.085, 0.02, (-0.58, 0, 0.45), hide, log, rot=(0, D(90), 0))
    for x in (-0.35, 0.3, 0.62):
        g = kit.empty("band", log, (x, 0, 0.45), (0, D(90), 0))
        ring(g, 0.112, 0, 0.022, iron)
    kit.cyl(0.14, 0.17, (0.79, 0, 0.45), iron, log, rot=(0, D(90), 0), bevel=0.02)
    kit.cone(0.14, 0.055, 0.13, (0.935, 0, 0.45), iron_d, log, rot=(0, D(90), 0), bevel=0.014)
    for s in (1, -1):
        kit.tube([(0.79, s * 0.11, 0.52), (0.85, s * 0.215, 0.53), (0.93, s * 0.21, 0.45),
                  (0.91, s * 0.16, 0.39)], [0.05, 0.04, 0.028, 0.007], bone, log, seg=10)
    ropes = []
    for x in (-0.3, 0.34):
        ropes.append((x, kit.tube([(x, 0, 0.88), (x, 0, 0.55)], 0.018, rope, root)))
    # огоньки
    flames = []
    if broken:
        for loc, sc in (((-0.47, 0.25, 0.54), 1.2), ((0.47, -0.25, 0.53), 0.9), ((0.05, 0.0, 0.83), 1.0),
                        ((-0.3, -0.27, 0.27), 0.8)):
            f = kit.empty("flame", root, loc)
            kit.lathe([(0.02, 0), (0.062, 0.04), (0.035, 0.11), (0, 0.19)], (0, 0, 0),
                      glow("#f04806", 0.9), f, seg=8)
            kit.lathe([(0.012, 0.01), (0.034, 0.045), (0, 0.11)], (0.03, -0.035, 0), glow("#ffa408", 1.1),
                      f, seg=8)
            flames.append((f, sc))
    # толкают двое
    pushers = []
    for s in (1, -1):
        cloth = kit.mat("#c4603f" if s > 0 else "#a8502f", "cloth")
        rig = Humanoid(hip=0.3, shoulder=0.22, width=0.125, hip_width=0.07, thigh=0.16, shin=0.16,
                       upper=0.135, fore=0.14, leg_r=0.062, arm_r=0.054,
                       leg_mat=kit.mat("#564236", "cloth"), arm_mat=cloth, hand_mat=skin)
        kit.lathe([(0.11, -0.04), (0.118, 0.08), (0.135, 0.18), (0.11, 0.245), (0, 0.28)],
                  material=cloth, parent=rig.chest, scale=(0.82, 1.0, 1))
        ring(rig.chest, 0.114, 0.03, 0.02, hide_d, sx=0.85)
        face(rig.head, skin, 0.108, beard=kit.mat("#5a3a22", "cloth"))
        kit.lathe([(0.14, 0.02), (0.11, 0.06), (0.095, 0.11), (0.04, 0.14), (0, 0.145)], (-0.01, 0, 0),
                  iron, rig.head)
        rig.root.parent = root
        rig.root.location = (-0.8, s * 0.17, 0)
        pushers.append((s, rig))
    kit.box((0.07, 0.62, 0.065), (-0.57, 0, 0.42), wood_d, root)
    for s in (1, -1):
        kit.capsule((-0.53, s * 0.25, 0.22), (-0.57, s * 0.27, 0.42), 0.035, material=wood, parent=root)

    def pose(anim, i):
        phase = 2 * math.pi * i / 4 if anim == "walk" else 0.0
        out = []
        for s, rig in pushers:
            p = base_pose(rig, handL=V((0.24, 0.09, 0.42)), handR=V((0.24, -0.09, 0.42)))
            p.update(lean=30, head_pitch=-14)
            p["hips"] = V((-0.02, 0, rig.hip - 0.05))
            p["footL"], p["footR"] = V((0.1, 0.1, 0)), V((-0.16, -0.1, 0))
            if anim == "walk":
                walk_pose(rig, i * 1.5 + (3 if s < 0 else 0), p, stride=0.19, lift=0.11, arm=0.0)
                p["lean"], p["twist"], p["roll"] = 34, p["twist"] * 0.25, 0
                p["hips"].x = -0.02
                p["handL"], p["handR"] = V((0.24, 0.09, 0.42)), V((0.24, -0.09, 0.42))
            out.append(p)
        return dict(pushers=out, phase=phase, i=i, walk=anim == "walk")

    class Rig:
        pass

    rr = Rig()
    rr.root = root

    def apply(p):
        for (s, rig), q in zip(pushers, p["pushers"]):
            rig.apply(q)

    rr.apply = apply

    def extra(p, anim, i):
        swing = 0.1 * math.sin(p["phase"]) if p["walk"] else 0.0
        log.location = (swing, 0, abs(swing) * 0.15)
        for x, rp in ropes:
            kit.set_tube(rp, [(x, 0, 0.9 if not broken else 0.82), (x + swing, 0, 0.55)])
        for w in wheels:
            w.rotation_euler = (0, D(15.0 * p["i"]) if p["walk"] else 0.0, 0)
        for k, (f, sc) in enumerate(flames):
            j = (p["i"] + k) % 4
            f.scale = (sc, sc, sc * (0.8 + 0.18 * j))
            f.rotation_euler = (0, D(-8 + 5 * j), 0)

    return rr, pose, extra


def build_ram2():
    return build_ram(broken=True)


def footprint_shadow(img, anchor, ang, half_len, half_w, alpha=0.5, shift=0.0):
    """Тень-прямоугольник на земле, повёрнутый вместе с фигурой."""
    w, h = img.size
    ca, sa = math.cos(ang), math.sin(ang)
    pts = []
    for u, v in ((1, 0.7), (0.85, 1), (-0.85, 1), (-1, 0.7), (-1, -0.7), (-0.85, -1), (0.85, -1), (1, -0.7)):
        x, y = u * half_len + shift, v * half_w
        px, py = kit.project((x * ca - y * sa + 0.04, x * sa + y * ca + 0.0, 0))
        pts.append((px, py))
    layer = Image.new("L", (w, h), 0)
    ImageDraw.Draw(layer).polygon(pts, fill=int(255 * alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(7))
    out = Image.new("RGBA", (w, h), (14, 16, 22, 0))
    out.putalpha(layer)
    out.alpha_composite(img)
    return out


RAM = [("idle", 1), ("walk", 4)]
UNITS = {
    "guardian": dict(build=build_guardian, anims=ANIMS + [("dead", 1)], shadow=0.25, height=1.18),
    "archer": dict(build=build_archer, anims=ANIMS + [("dead", 1)], shadow=0.22, height=1.1, gain=1.1),
    "engineer": dict(build=build_engineer, anims=ANIMS + [("dead", 1)], shadow=0.27, height=1.02,
                     gain=1.08),
    "infantry": dict(build=build_infantry, anims=ANIMS, shadow=0.2, height=0.95, gain=1.18),
    "runner": dict(build=build_runner, anims=ANIMS, shadow=0.19, height=0.85, gain=1.12),
    "knight": dict(build=build_knight, anims=ANIMS, shadow=0.3, height=1.15, gain=1.08),
    "sapper": dict(build=build_sapper, anims=ANIMS, shadow=0.24, height=0.95, gain=1.1),
    "ram": dict(build=build_ram, anims=RAM, footprint=(0.86, 0.4), height=1.0, gain=1.1,
                frame=(520, 440), anchor=(260, 260)),
    "ram2": dict(build=build_ram2, anims=RAM, footprint=(0.86, 0.4), height=0.95, gain=1.1,
                 frame=(520, 440), anchor=(260, 260)),
}


def render_unit(name, draft=False, only=None):
    """only = [(направление, anim, кадр)] — отрендерить часть кадров (для проверки)."""
    spec = UNITS[name]
    kit.init(samples=10 if draft else 40)
    rig, pose, extra = spec["build"]()
    fw, fh = spec.get("frame", FRAME)
    anchor = spec.get("anchor", ANCHOR)
    kit.frame(fw, fh, anchor)

    def shot(k, anim, i):
        # лежащий "на камеру/от камеры" не читается: в этих направлениях тело повёрнуто
        turn = k + 1 if anim == "dead" and k in (1, 5) else k
        rig.root.rotation_euler = (0, 0, kit.heading(turn, 8))
        p = pose(anim, i)
        rig.apply(p)
        if extra.__code__.co_argcount == 1:
            extra(p)
        else:
            extra(p, anim, i)
        img = kit.grade(kit.render(), saturation=1.04, gain=spec.get("gain", 1.04))
        if anim == "dead":
            return kit.ground_shadow(img, anchor, rx=0.46, ry=0.36, alpha=0.4)
        if "footprint" in spec:
            return footprint_shadow(img, anchor, kit.heading(k, 8), *spec["footprint"])
        return kit.ground_shadow(img, anchor, rx=spec["shadow"], alpha=0.55)

    if only:
        return [shot(*o) for o in only]
    start = time.time()
    rows = []
    for k in range(8):
        rows.append([shot(k, anim, i) for anim, n in spec["anims"] for i in range(n)])
    anims, col = {}, 0
    for anim, n in spec["anims"]:
        anims[anim] = [col, n]
        col += n
    sheet, meta = kit.pack_sheet(rows, anchor, anims=anims, height=spec["height"],
                                 fps={"walk": 10, "attack": 12})
    assert max(sheet.size) <= 4096, "лист %s больше 4096" % (sheet.size,)
    kit.save_png(sheet, "units/%s.png" % name)
    kit.atlas_put("units/%s" % name, meta)
    print("%s: %d кадров, %.0f с, лист %s, кадр %s" %
          (name, 8 * col, time.time() - start, sheet.size, meta["frame"]))


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    for unit in args or list(UNITS):
        render_unit(unit, draft="--draft" in sys.argv)
