#!/usr/bin/env python3
"""pictures.py <the .app> <folder> [names]: starts the app in the iPhone simulator once per line of pictures.txt and saves
what it shows. With names, only the pictures that are called so or start with one and a dash (`apps`: apps-dark,
apps-light, apps-large). Fails when the app is not running any more at the moment of the picture. Runs on a Mac only.

A picture is taken as soon as the app says that the page stands still: it writes the file `settled` into its temporary
folder (`Show.settled`). `wait=` in pictures.txt is how long to wait for that at most.
"""
import json
import pathlib
import plistlib
import re
import subprocess
import sys
import time
from typing import NamedTuple

LONGEST_WAIT = 10.0


class Picture(NamedTuple):
    name: str
    arguments: list[str]
    look: str
    text: str
    contrast: str
    wait: float


def read(lines: str) -> list[Picture]:
    pictures = []
    for line in lines.splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        name, *words = line.split()
        options = dict(word.split("=", 1) for word in words if "=" in word)
        pictures.append(Picture(name, [word for word in words if "=" not in word], options.get("look", "dark"),
                                options.get("text", "large"),
                                "enabled" if options.get("contrast") == "high" else "disabled",
                                float(options.get("wait", LONGEST_WAIT))))
    return pictures


def choose(pictures: list[Picture], names: list[str]) -> list[Picture]:
    """The pictures that fit one of the names, or all of them without any. A name that fits none ends the run."""
    def fits(picture: Picture, name: str) -> bool:
        return picture.name == name or picture.name.startswith(name + "-")

    unknown = [name for name in names if not any(fits(picture, name) for picture in pictures)]
    if unknown:
        raise SystemExit(f"no picture: {', '.join(unknown)}\nthere are: {' '.join(p.name for p in pictures)}")
    return [picture for picture in pictures if not names or any(fits(picture, name) for name in names)]


def grouped(pictures: list[Picture]) -> list[Picture]:
    """Those with the same settings one after the other, so that the simulator is switched rarely."""
    first: dict[tuple[str, str, str], int] = {}
    for picture in pictures:
        first.setdefault((picture.look, picture.text, picture.contrast), len(first))
    return sorted(pictures, key=lambda picture: first[picture.look, picture.text, picture.contrast])


def simctl(*words: str, check: bool = True) -> str:
    done = subprocess.run(["xcrun", "simctl", *words], capture_output=True, text=True)
    if check and done.returncode:
        raise SystemExit(f"simctl {' '.join(words)}: {done.stderr.strip()[:600]}")
    return done.stdout


def start_phone(app: pathlib.Path) -> str:
    phones = [(tuple(int(n) for n in re.findall(r"\d+", runtime)), device["name"], device["udid"])
              for runtime, devices in json.loads(simctl("list", "devices", "available", "-j"))["devices"].items()
              if "iOS" in runtime for device in devices if device["name"].startswith("iPhone")]
    print("available:", ", ".join(sorted({f"{name} ({runtime[0]}.{runtime[1]})" for runtime, name, _ in phones})))
    # 402x874 points, the size of the design. Folding iPhones have two screens, which one picture cannot show.
    wanted = [phone for name in ("iPhone 17 Pro", "iPhone 18 Pro", "iPhone 17", "iPhone 18", "iPhone 16 Pro")
              for phone in sorted(phones, reverse=True) if phone[1] == name]
    if not wanted:
        raise SystemExit("no suitable iPhone in this simulator")
    version, name, phone = wanted[0]
    print("iPhone:", name, "iOS", ".".join(map(str, version)), flush=True)
    simctl("boot", phone, check=False)
    simctl("bootstatus", phone, "-b")
    simctl("status_bar", phone, "override", "--time", "4:12", "--batteryState", "charged", "--batteryLevel", "100",
           "--cellularBars", "4", "--wifiBars", "3")
    simctl("install", phone, str(app))
    return phone


def take(app: pathlib.Path, folder: pathlib.Path, pictures: list[Picture]) -> None:
    began = time.monotonic()
    folder.mkdir(parents=True, exist_ok=True)
    bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
    phone = start_phone(app)
    signal = pathlib.Path(simctl("get_app_container", phone, bundle, "data").strip()) / "tmp" / "settled"
    print(f"simulator ready after {time.monotonic() - began:.0f} s", flush=True)

    stopped, look, text, contrast = [], None, None, None
    first = time.monotonic()
    for picture in pictures:
        start = time.monotonic()
        if picture.look != look:
            simctl("ui", phone, "appearance", look := picture.look)
        if picture.text != text:
            simctl("ui", phone, "content_size", text := picture.text)
        if picture.contrast != contrast:
            simctl("ui", phone, "increase_contrast", contrast := picture.contrast)
        # The app before is ended first, so that it cannot say "settled" for this one.
        simctl("terminate", phone, bundle, check=False)
        signal.unlink(missing_ok=True)
        started = simctl("launch", phone, bundle, *picture.arguments)
        process = started.rsplit(":", 1)[-1].strip()
        limit = time.monotonic() + picture.wait
        while not (settled := signal.exists()) and time.monotonic() < limit:
            time.sleep(0.05)
        shot = folder / f"{picture.name}.png"
        simctl("io", phone, "screenshot", str(shot))
        # A simulator's process is a process of the Mac.
        if subprocess.run(["ps", "-p", process], capture_output=True).returncode:
            stopped.append(picture.name)
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "85", "-Z", "1311", str(shot), "--out",
                        str(shot.with_suffix(".jpg"))], capture_output=True, check=True)
        shot.unlink()
        notes = [] if settled else ["no signal"]
        if picture.name in stopped:
            notes.append("THE APP HAD STOPPED")
        print(f"picture: {picture.name} {time.monotonic() - start:.1f} s", *notes, flush=True)
    print(f"{len(pictures)} pictures in {time.monotonic() - first:.0f} s, {time.monotonic() - began:.0f} s in all")

    if stopped:
        reports = sorted(pathlib.Path.home().glob("Library/Logs/DiagnosticReports/*.ips"),
                         key=lambda p: p.stat().st_mtime)
        if reports:
            report = reports[-1].read_text(errors="replace")
            for key in ("exception", "termination", "asi"):
                found = re.search(rf'"{key}"\s*:\s*(\{{.*?\}})', report, re.S)
                if found:
                    print(key, found.group(1)[:900])
        raise SystemExit(f"stopped: {', '.join(stopped)}")


def main(words: list[str]) -> None:
    if len(words) < 2:
        raise SystemExit("pictures.py <the .app> <folder> [names]")
    app, folder, *names = words
    listed = read((pathlib.Path(__file__).parent / "pictures.txt").read_text())
    # The names are looked up before the simulator starts. One argument may hold several.
    take(pathlib.Path(app), pathlib.Path(folder), grouped(choose(listed, " ".join(names).split())))


if __name__ == "__main__":
    main(sys.argv[1:])
