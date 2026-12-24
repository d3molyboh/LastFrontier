"""Текстуры интерфейса (9-patch) в assets/ui/. Запуск: LF_THREADS=1 python art/ui.py

Дерево, тёмная сталь, латунь и пергамент в тон полю боя. Всё рисуется кодом,
с запасом ×4 и уменьшением, чтобы края были гладкими.
"""

import os
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "ui")
SS = 4
SIZE = 96
RADIUS = 11

BRASS_LIGHT = (240, 208, 128)
BRASS = (190, 146, 70)
BRASS_DARK = (112, 80, 36)
OUTLINE = (30, 22, 18)


def hexa(value, alpha=255):
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4)) + (alpha,)


def gradient(size, top, bottom):
    column = Image.new("RGBA", (1, size))
    for y in range(size):
        t = y / max(1, size - 1)
        column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return column.resize((size, size))


def rounded(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [inset, inset, size - 1 - inset, size - 1 - inset], radius=max(1, radius), fill=255)
    return mask


def layer(image, fill, mask):
    part = fill if isinstance(fill, Image.Image) else Image.new("RGBA", image.size, fill)
    part = part.copy()
    part.putalpha(ImageChops.multiply(part.getchannel("A"), mask))
    image.alpha_composite(part)


def grain(image, mask, seed, strength):
    """Горизонтальные волокна: переносят растяжение 9-patch по ширине без швов."""
    rng = random.Random(seed)
    lines = Image.new("RGBA", image.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(lines)
    y = 0
    while y < image.size[1]:
        height = rng.randint(1, 3) * SS
        color = (255, 214, 160) if rng.random() < 0.4 else (20, 8, 0)
        draw.rectangle([0, y, image.size[0], y + height], fill=color + (rng.randint(0, strength),))
        y += height
    lines = lines.filter(ImageFilter.GaussianBlur(SS * 0.6))
    lines.putalpha(ImageChops.multiply(lines.getchannel("A"), mask))
    image.alpha_composite(lines)


def rivets(image, inset, radius=2.6):
    draw = ImageDraw.Draw(image)
    size = image.size[0]
    r = radius * SS
    for x in (inset * SS, size - inset * SS):
        for y in (inset * SS, size - inset * SS):
            draw.ellipse([x - r, y - r, x + r, y + r], fill=OUTLINE + (255,))
            draw.ellipse([x - r * 0.75, y - r * 0.75, x + r * 0.75, y + r * 0.75], fill=BRASS + (255,))
            draw.ellipse([x - r * 0.45, y - r * 0.5, x + r * 0.05, y], fill=BRASS_LIGHT + (255,))


def frame(face_top, face_bottom, rim=(BRASS_LIGHT, BRASS_DARK), rim_width=3.0, seed=1,
          wood=34, bevel=True, pressed=False, alpha=255, studs=True):
    size = SIZE * SS
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    outer = rounded(size, 0, RADIUS * SS)
    layer(image, OUTLINE + (alpha,), outer)
    rim_mask = rounded(size, int(1.5 * SS), (RADIUS - 1) * SS)
    layer(image, gradient(size, rim[0] + (alpha,), rim[1] + (alpha,)), rim_mask)
    edge = 1.5 + rim_width
    layer(image, OUTLINE + (alpha,), rounded(size, int(edge * SS), int((RADIUS - edge + 1) * SS)))
    face = rounded(size, int((edge + 1.2) * SS), int((RADIUS - edge) * SS))
    layer(image, gradient(size, face_top, face_bottom), face)
    if wood:
        grain(image, face, seed, wood)
    if bevel:
        inner = int((edge + 1.2) * SS)
        shift = int(3 * SS)
        upper = ImageChops.subtract(face, ImageChops.offset(face, 0, shift))
        lower = ImageChops.subtract(face, ImageChops.offset(face, 0, -shift))
        if pressed:
            upper = ImageChops.subtract(face, ImageChops.offset(face, 0, shift * 2))
            layer(image, (0, 0, 0, 130), upper.filter(ImageFilter.GaussianBlur(SS)))
            layer(image, (255, 230, 180, 40), lower)
        else:
            layer(image, (255, 236, 196, 75), upper.filter(ImageFilter.GaussianBlur(SS * 0.7)))
            layer(image, (0, 0, 0, 110), lower.filter(ImageFilter.GaussianBlur(SS * 0.7)))
        del inner
    if studs:
        rivets(image, 8.5)
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def parchment(selected=False):
    size = SIZE * SS
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    layer(image, OUTLINE + (255,), rounded(size, 0, RADIUS * SS))
    border = 6 if selected else 3
    rim = (232, 178, 68) if selected else (128, 94, 56)
    layer(image, rim + (255,), rounded(size, SS, (RADIUS - 1) * SS))
    face = rounded(size, (border + 1) * SS, (RADIUS - border) * SS)
    layer(image, hexa("e8d7ae"), face)
    # Пятна старой бумаги.
    noise = Image.effect_noise((SIZE // 2, SIZE // 2), 48).resize((size, size), Image.BICUBIC)
    spots = Image.new("RGBA", (size, size), (110, 74, 30, 0))
    spots.putalpha(ImageChops.multiply(noise.point(lambda v: max(0, v - 128) // 4), face))
    image.alpha_composite(spots)
    shade = ImageChops.subtract(face, rounded(size, (border + 5) * SS, (RADIUS - border) * SS))
    layer(image, (120, 80, 30, 80), shade.filter(ImageFilter.GaussianBlur(SS * 2)))
    image.putalpha(ImageChops.multiply(image.getchannel("A"), rounded(size, 0, RADIUS * SS)))
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    random.seed(7)
    os.makedirs(OUT, exist_ok=True)
    steel_rim = ((150, 156, 166), (66, 70, 80))
    sheets = {
        # Панель: тёмная сталь, чуть прозрачная.
        "panel": frame(hexa("2b2d35", 236), hexa("1c1d24", 236), rim=(BRASS, BRASS_DARK),
                       rim_width=1.6, wood=0, bevel=False, alpha=240),
        "panel_danger": frame(hexa("3a2224", 240), hexa("26161a", 240), rim=((232, 98, 76), (140, 40, 34)),
                              rim_width=3.5, wood=0, bevel=False, studs=False),
        "slot": frame(hexa("17181d", 225), hexa("24252d", 225), rim=steel_rim, rim_width=1.2,
                      wood=0, bevel=False, studs=False),
        "button": frame(hexa("94602f"), hexa("643c1c"), seed=3),
        "button_hover": frame(hexa("a46c36"), hexa("70441f"), seed=3),
        "button_pressed": frame(hexa("4e2f17"), hexa("68401f"), rim=(BRASS_DARK, BRASS),
                                seed=3, pressed=True),
        "button_disabled": frame(hexa("494a52"), hexa("36373e"), rim=steel_rim, rim_width=2.0,
                                 wood=12, studs=False),
        "button_primary": frame(hexa("b5482f"), hexa("7c2a1c"), rim_width=4.0, seed=5, wood=18),
        "button_primary_pressed": frame(hexa("65221a"), hexa("8a3020"), rim=(BRASS_DARK, BRASS),
                                        rim_width=4.0, seed=5, wood=18, pressed=True),
        "banner_victory": frame(hexa("31639c"), hexa("1e3d66"), rim_width=4.0, wood=0),
        "banner_defeat": frame(hexa("4a4c56"), hexa("303139"), rim=steel_rim, wood=0),
        "banner_good": frame(hexa("3c5a2c"), hexa("27401f"), rim_width=2.0, wood=0, studs=False),
        "parchment": parchment(),
        "parchment_selected": parchment(True),
    }
    for name, image in sheets.items():
        image.save(os.path.join(OUT, name + ".png"), optimize=True)
        print(name)


if __name__ == "__main__":
    main()
