#!/usr/bin/env python3
"""pictures.py <the .app> <folder>: starts the app in the iPhone simulator once per line of pictures.txt and saves what it
shows. Fails when the app is not running any more at the moment of the picture. Runs on a Mac only.
"""
import json
import pathlib
import plistlib
import re
import subprocess
import sys
import time

app, folder = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
folder.mkdir(parents=True, exist_ok=True)


def simctl(*words: str, check: bool = True) -> str:
    done = subprocess.run(["xcrun", "simctl", *words], capture_output=True, text=True)
    if check and done.returncode:
        raise SystemExit(f"simctl {' '.join(words)}: {done.stderr.strip()[:600]}")
    return done.stdout


bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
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
simctl("status_bar", phone, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100",
       "--cellularBars", "4", "--wifiBars", "3")
simctl("install", phone, str(app))

stopped = []
for line in (pathlib.Path(__file__).parent / "pictures.txt").read_text().splitlines():
    if not line.strip() or line.startswith("#"):
        continue
    title, *words = line.split()
    options = dict(word.split("=", 1) for word in words if "=" in word)
    arguments = [word for word in words if "=" not in word]
    simctl("ui", phone, "appearance", options.get("look", "dark"))
    simctl("ui", phone, "content_size", options.get("text", "large"))
    started = simctl("launch", "--terminate-running-process", phone, bundle, *arguments)
    process = started.rsplit(":", 1)[-1].strip()
    time.sleep(float(options.get("wait", 2.5)))
    picture = folder / f"{title}.png"
    simctl("io", phone, "screenshot", str(picture))
    # A simulator's process is a process of the Mac.
    if subprocess.run(["ps", "-p", process], capture_output=True).returncode:
        stopped.append(title)
    subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "85", "-Z", "1311", str(picture), "--out",
                    str(picture.with_suffix(".jpg"))], capture_output=True, check=True)
    picture.unlink()
    print("picture:", title, "THE APP HAD STOPPED" if title in stopped else "", flush=True)
if stopped:
    reports = sorted(pathlib.Path.home().glob("Library/Logs/DiagnosticReports/*.ips"), key=lambda p: p.stat().st_mtime)
    if reports:
        text = reports[-1].read_text(errors="replace")
        for key in ("exception", "termination", "asi"):
            found = re.search(rf'"{key}"\s*:\s*(\{{.*?\}})', text, re.S)
            if found:
                print(key, found.group(1)[:900])
    raise SystemExit(f"stopped: {', '.join(stopped)}")
