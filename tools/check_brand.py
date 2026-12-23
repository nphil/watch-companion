#!/usr/bin/env python3
"""python3 tools/check_brand.py -> exit 1 if the app's name appears anywhere but in the places a rename changes.

The name is BRAND_NAME in Config/Brand.xcconfig. It counts as a word of its own and inside identifiers
(`NotchView`, `notch_store`), not inside other words (`topnotch`). Contents and paths of all files are checked.
"""
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ALLOW = ("Config/Brand.xcconfig", "design/", "README.md", "tools/check_brand.py")


def main() -> int:
    name = re.search(r"^BRAND_NAME\s*=\s*(\S+)", (ROOT / "Config/Brand.xcconfig").read_text(), re.M)
    if not name:
        sys.exit("BRAND_NAME not found in Config/Brand.xcconfig")
    word = name.group(1)
    found = re.compile(rf"(?<![A-Za-z]){word}(?![a-z])|(?<![A-Za-z]){word.lower()}(?![a-z])|{word}(?=[A-Z_])")
    listed = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT,
                            capture_output=True, check=True).stdout.decode().split("\0")
    bad = []
    for rel in filter(None, listed):
        path = ROOT / rel
        if rel.startswith(ALLOW) or not path.is_file():
            continue
        if found.search(rel):
            bad.append(f"{rel}: in the path")
        try:
            text = path.read_text()
        except UnicodeDecodeError:
            continue
        bad += [f"{rel}:{n}: {line.strip()[:100]}" for n, line in enumerate(text.splitlines(), 1) if found.search(line)]
    print("\n".join(bad) or "check_brand: ok")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
