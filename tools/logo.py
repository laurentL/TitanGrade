"""Dessine media/logo.png (400 x 400) : un bouclier en titane barré de la table d'attaque."""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

S = 4                      # suréchantillonnage
W = H = 400 * S
img = Image.new("RGBA", (W, H), (0, 0, 0, 0))

# Fond : carré arrondi sombre.
bg = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ImageDraw.Draw(bg).rounded_rectangle([0, 0, W - 1, H - 1], radius=60 * S, fill=(18, 20, 26, 255))
img.alpha_composite(bg)

def shield(scale, cx, top):
    """Contour d'un écu : haut droit, flancs qui se resserrent en pointe."""
    w, h = 250 * S * scale, 290 * S * scale
    pts = []
    for i in range(0, 101):
        t = i / 100
        # flanc droit : de (w/2, top) vers la pointe (0, top+h)
        x = w / 2 * (1 - t ** 2.2)
        y = top + 30 * S * scale + (h - 30 * S * scale) * t
        pts.append((cx + x, y))
    pts.append((cx, top + h))
    for x, y in reversed(pts[:-1]):
        pts.append((2 * cx - x, y))
    return [(cx - w / 2, top), (cx + w / 2, top)] + pts[:-1][::1] + [(cx - w / 2, top + 30 * S * scale)]

cx, top = W / 2, 52 * S
# Ombre portée.
shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ImageDraw.Draw(shadow).polygon(shield(1.0, cx, top + 10 * S), fill=(0, 0, 0, 170))
img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(14 * S)))

# Bouclier : dégradé vertical titane (gris bleuté clair -> sombre).
mask = Image.new("L", (W, H), 0)
ImageDraw.Draw(mask).polygon(shield(1.0, cx, top), fill=255)
grad = Image.new("RGBA", (W, H))
gd = ImageDraw.Draw(grad)
for y in range(H):
    t = min(max((y - top) / (290 * S), 0), 1)
    c = (int(205 - 120 * t), int(214 - 120 * t), int(228 - 110 * t), 255)
    gd.line([(0, y), (W, y)], fill=c)
img.paste(grad, (0, 0), mask)

# Bordure intérieure plus sombre.
inner = Image.new("L", (W, H), 0)
ImageDraw.Draw(inner).polygon(shield(0.88, cx, top + 18 * S), fill=255)
ring = Image.new("RGBA", (W, H), (60, 66, 80, 255))
edge = Image.composite(Image.new("L", (W, H), 255), Image.new("L", (W, H), 0), mask)
edge.paste(0, (0, 0), inner)
img.paste(ring, (0, 0), edge)
# Face intérieure : dégradé un peu plus clair en haut.
face = Image.new("RGBA", (W, H))
fd = ImageDraw.Draw(face)
for y in range(H):
    t = min(max((y - top) / (290 * S), 0), 1)
    fd.line([(0, y), (W, y)], fill=(int(176 - 100 * t), int(186 - 100 * t), int(204 - 95 * t), 255))
img.paste(face, (0, 0), inner)

# Table d'attaque en travers : raté, esquive, parade, blocage, puis coup normal.
bar_y, bar_h = top + 118 * S, 46 * S
x0, x1 = cx - 150 * S, cx + 150 * S
parts = [((170, 170, 170), 0.10), ((90, 200, 90), 0.22), ((80, 150, 240), 0.20),
         ((230, 190, 60), 0.48)]
barimg = Image.new("RGBA", (W, H), (0, 0, 0, 0))
bd = ImageDraw.Draw(barimg)
x = x0
for color, frac in parts:
    nx = x + (x1 - x0) * frac
    bd.rectangle([x, bar_y, nx, bar_y + bar_h], fill=color + (255,))
    x = nx
bd.rectangle([x0, bar_y, x1, bar_y + bar_h], outline=(10, 10, 14, 255), width=4 * S)
img.alpha_composite(barimg)

# Titre.
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 46 * S)
d = ImageDraw.Draw(img)
d.text((cx, 372 * S), "TitanGrade", font=font, anchor="ms", fill=(242, 228, 143, 255),
       stroke_width=3 * S, stroke_fill=(0, 0, 0, 255))

img.resize((400, 400), Image.LANCZOS).save(sys.argv[1] if len(sys.argv) > 1 else "media/logo.png")
