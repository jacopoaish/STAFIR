#!/usr/bin/env python3
"""Icona del Mac (1024×1024, griglia Apple: riquadro 824 px con angoli arrotondati) dall'immagine scelta dall'utente."""
import os
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
src = Image.open(os.path.join(HERE, "..", "icon", "utente", "icona-originale.png")).convert("RGB")
W = src.size[0]; s = W / 1254
crop = src.crop((int(41 * s), int(28 * s), int(1213 * s), int(1213 * s))).resize((824, 824), Image.LANCZOS)
mask = Image.new("L", (824 * 4, 824 * 4), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, 824 * 4 - 1, 824 * 4 - 1), radius=185 * 4, fill=255)
mask = mask.resize((824, 824), Image.LANCZOS)
out = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
shadow = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
sm = Image.new("L", (1024, 1024), 0); sm.paste(mask, (100, 112))
shadow.putalpha(sm.filter(ImageFilter.GaussianBlur(14)).point(lambda v: v * 90 // 255))
out = Image.alpha_composite(out, shadow)
body = crop.convert("RGBA"); body.putalpha(mask)
out.alpha_composite(body, (100, 100))
out.save(os.path.join(HERE, "..", "..", "mac", "Resources", "AppIcon-1024.png"))
