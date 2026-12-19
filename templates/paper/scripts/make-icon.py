#!/usr/bin/env python3
"""Make branding/server-icon.png (64x64, what Minecraft shows in the server list).

    python3 scripts/make-icon.py

StreamWizard brand: #0a0a0a background, logo white as is, 25% clear space around the mark.
The logo is drawn big and scaled down once, so the thin lines stay sharp at 64 px.
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGO = os.path.join(ROOT, "branding/streamwizard-logo.png")
OUT = os.path.join(ROOT, "branding/server-icon.png")
BG, INK = (10, 10, 10), (250, 250, 250)
SIZE, SCALE = 64, 16          # draw at 1024 px, then shrink to 64
MARK = 0.66                   # mark height; leaves ~25% of its size as space on each side
BOOST = 2.2                   # lift the faint edge pixels of the thin lines after shrinking

big = SIZE * SCALE
ink = Image.open(LOGO).convert("RGBA").getchannel("A")
ink = ink.crop(ink.getbbox())
h = round(big * MARK)
w = round(ink.width * h / ink.height)
mask = Image.new("L", (big, big), 0)
mask.paste(ink.resize((w, h), Image.LANCZOS), ((big - w) // 2, (big - h) // 2))
mask = mask.resize((SIZE, SIZE), Image.BOX).point(lambda a: min(255, round(a * BOOST)))

icon = Image.new("RGB", (SIZE, SIZE), BG)
icon.paste(Image.new("RGB", (SIZE, SIZE), INK), (0, 0), mask)
icon.save(OUT, optimize=True)
icon.resize((SIZE * 8, SIZE * 8), Image.NEAREST).save(os.path.join(ROOT, "branding/server-icon-preview.png"))
print("wrote", OUT)
