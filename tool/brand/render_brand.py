"""Renders the PNG brand assets from the shapes in assets/brand/logo.svg.

    pip install pillow
    python tool/brand/render_brand.py
"""

import pathlib

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "brand"
PLUM, CREAM, CORAL = "#241329", "#FFF2EB", "#FF9479"
SS = 4  # supersampling

LEFT = [(232, 356), (500, 406), (500, 756), (232, 706)]
RIGHT = [(792, 356), (524, 406), (524, 756), (792, 706)]
SPARK = [(512, 160), (534, 236), (610, 258), (534, 280), (512, 356), (490, 280), (414, 258), (490, 236)]


def draw(size, background=True, scale=1.0, radius=228):
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = big / 1024
    if background:
        d.rounded_rectangle([0, 0, big - 1, big - 1], radius=int(radius * k), fill=PLUM)

    def pts(points):
        c = 512
        return [((c + (x - c) * scale) * k, (c + (y - c) * scale) * k) for x, y in points]

    d.polygon(pts(LEFT), fill=CREAM)
    d.polygon(pts(RIGHT), fill=CORAL)
    d.polygon(pts(SPARK), fill=CORAL)
    return img.resize((size, size), Image.LANCZOS)


draw(1024).save(OUT / "app_icon.png")
# Android adaptive icon: the mark inside the safe zone, background separate.
draw(1024, background=False, scale=0.62).save(OUT / "app_icon_foreground.png")
# iOS wants a square, opaque icon (it rounds the corners itself).
draw(1024, radius=0).convert("RGB").save(OUT / "app_icon_ios.png")
# Mark alone, for light surfaces in docs.
draw(512, background=False).save(OUT / "mark.png")
draw(256).save(OUT / "logo_256.png")
draw(64).save(OUT / "favicon.png")


def save_ico(path, sizes):
    """Each size is drawn on its own: Windows shows a frame as stored, and a
    single large frame scaled down by the shell looks soft."""
    frames = [draw(s) for s in sorted(sizes, reverse=True)]
    frames[0].save(path, sizes=[(s, s) for s in sizes], append_images=frames[1:])


save_ico(OUT / "favicon.ico", [16, 32, 48, 64])
# Windows app icon (taskbar, title bar, Explorer, Start at every DPI scale).
save_ico(ROOT / "windows" / "runner" / "resources" / "app_icon.ico",
         [16, 20, 24, 32, 40, 48, 64, 96, 128, 256])
print("brand assets written to", OUT.relative_to(ROOT))
