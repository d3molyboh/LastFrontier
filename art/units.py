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
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
from kit import PAL, Vector  # noqa: E402
from mathutils import Euler, Matrix  # noqa: E402  (после kit: он грузит bpy)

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


def walk_pose(rig, i, p, stride=0.14, lift=0.09, arm=0.07):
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
    p["handL"] = p["handL"] + V((arm * 0.45 * math.cos(a), 0, dz))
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
    red = kit.mat("#bd5844", "cloth")
    red_d = kit.mat(PAL["red_dark"], "cloth")
    iron = kit.mat("#737885", "iron")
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
            walk_pose(rig, i, p, stride=0.175, lift=0.125, arm=0.09)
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
            walk_pose(rig, i, p, stride=0.19, lift=0.135, arm=0.1)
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


UNITS = {
    "guardian": dict(build=build_guardian, anims=ANIMS + [("dead", 1)], shadow=0.25, height=1.18),
    "infantry": dict(build=build_infantry, anims=ANIMS, shadow=0.2, height=0.95, gain=1.12),
}


def render_unit(name, draft=False, only=None):
    """only = [(направление, anim, кадр)] — отрендерить часть кадров (для проверки)."""
    spec = UNITS[name]
    kit.init(samples=10 if draft else 40)
    rig, pose, extra = spec["build"]()
    kit.frame(FRAME[0], FRAME[1], ANCHOR)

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
            return kit.ground_shadow(img, ANCHOR, rx=0.46, ry=0.36, alpha=0.4)
        return kit.ground_shadow(img, ANCHOR, rx=spec["shadow"], alpha=0.55)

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
    sheet, meta = kit.pack_sheet(rows, ANCHOR, anims=anims, height=spec["height"],
                                 fps={"walk": 10, "attack": 12})
    kit.save_png(sheet, "units/%s.png" % name)
    kit.atlas_put("units/%s" % name, meta)
    print("%s: %d кадров, %.0f с, лист %s, кадр %s" %
          (name, 8 * col, time.time() - start, sheet.size, meta["frame"]))


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    for unit in args or list(UNITS):
        render_unit(unit, draft="--draft" in sys.argv)
