#!/usr/bin/env python3
"""Puts pictures side by side for a look: sheet.py out.png height file..."""
import sys
from PIL import Image
out, h, files = sys.argv[1], int(sys.argv[2]), sys.argv[3:]; ims = []
for f in files:
    i = Image.open(f).convert('RGB'); ims.append(i.resize((round(i.width * h / i.height), h), Image.LANCZOS))
s = Image.new('RGB', (sum(i.width + 10 for i in ims) - 10, h), (128, 128, 128)); x = 0
for i in ims: s.paste(i, (x, 0)); x += i.width + 10
s.save(out)
