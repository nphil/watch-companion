#!/usr/bin/env python3
"""python3 tools/check_layers.py -> exit 1 if something of one brand of watch leaks out of its own folders.

A brand is a name that is both `Packages/<name>` and `App/<name>`. Its modules (the folders of `Sources/`) are
imported only inside those two, and the other packages do not name it or its watches, so that the next brand
changes nothing in them.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# What else a brand is called in text.
ALSO = {"Garmin": ["Instinct"]}


def files(folder: pathlib.Path):
    return (p for p in folder.rglob("*") if p.is_file() and not any(part.startswith(".") for part in p.parts[len(folder.parts):]))


def main() -> int:
    packages = sorted(p for p in (ROOT / "Packages").iterdir() if p.is_dir())
    brands = [p for p in packages if (ROOT / "App" / p.name).is_dir()]
    if not brands:
        sys.exit("check_layers: no brand found")
    words = re.compile("|".join(w for b in brands for w in [b.name, *ALSO.get(b.name, [])]), re.I)
    bad = []
    for brand in brands:
        modules = "|".join(m.name for m in (brand / "Sources").iterdir() if m.is_dir())
        imports = re.compile(rf"^\s*(?:@\w+\s+)*(?:\w+\s+)?import\s+(?:\w+\s+)?(?:{modules})\b")
        for path in files(ROOT):
            if path.suffix != ".swift" or path.is_relative_to(brand) or path.is_relative_to(ROOT / "App" / brand.name):
                continue
            bad += [f"{path.relative_to(ROOT)}:{n}: imports {brand.name}'s code" for n, line
                    in enumerate(path.read_text().splitlines(), 1) if imports.match(line)]
    for package in packages:
        # HomeLink's copy of the integration's test files is not ours to word.
        for path in files(package) if package not in brands else ():
            if "contract" in path.parts:
                continue
            found = words.search(path.read_text(errors="ignore"))
            if found:
                bad.append(f"{path.relative_to(ROOT)}: names {found.group()}")
    print("\n".join(bad) or "check_layers: ok")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
