#!/usr/bin/env python3
"""python3 tools/make_picker_picture.py -> the watch picture for Apple's accessory picker and the status row.

Rasterises design/picker/watch.svg with headless Chromium at 180 x 120 points (the picker's box), 2x and 3x.
"""
import json
import pathlib
import subprocess
import tempfile

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "Resources/Assets.xcassets/PickerWatch.imageset"


def main() -> None:
    svg = (ROOT / "design/picker/watch.svg").read_text()
    images = []
    for scale in (2, 3):
        with tempfile.TemporaryDirectory() as tmp:
            page = pathlib.Path(tmp) / "page.html"
            page.write_text(f"<!doctype html><style>*{{margin:0}}svg{{display:block}}</style>{svg}")
            subprocess.run(["chromium", "--headless=new", "--no-sandbox", "--hide-scrollbars", f"--user-data-dir={tmp}/profile",
                            f"--force-device-scale-factor={scale}", "--window-size=600,400",
                            "--default-background-color=00000000", f"--screenshot={OUT}/watch@{scale}x.png", page.as_uri()],
                           check=True, capture_output=True, timeout=60)
            # Headless Chromium takes a strip off small windows, so the page is larger and cut to size here.
            Image.open(f"{OUT}/watch@{scale}x.png").crop((0, 0, 180 * scale, 120 * scale)).save(
                f"{OUT}/watch@{scale}x.png", optimize=True)
        images.append({"filename": f"watch@{scale}x.png", "idiom": "universal", "scale": f"{scale}x"})
    (OUT / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


if __name__ == "__main__":
    main()
