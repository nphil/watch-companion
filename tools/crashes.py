#!/usr/bin/env python3
"""The newest crash notes that testers shared through TestFlight, locked for the holder of the key.

  python3 tools/crashes.py CERTIFICATE OUT

Anyone can read this repository's runs and their files. A crash note names the tester's address and device, so it leaves
the run only encrypted (openssl cms), and the run says no more than how many there are. Runs in app_store.yml.
"""
import json
import pathlib
import subprocess
import sys

from apple import BUNDLE, call

certificate, out = sys.argv[1:]
app = call("apps", **{"filter[bundleId]": BUNDLE})["data"][0]["id"]
notes = []
for item in call(f"apps/{app}/betaFeedbackCrashSubmissions", limit="8", sort="-createdDate", include="build")["data"]:
    log = call(f"betaFeedbackCrashSubmissions/{item['id']}/crashLog").get("data") or {}
    build = (item.get("relationships", {}).get("build", {}).get("data") or {}).get("id")
    notes.append({"about": item["attributes"], "build": build, "log": log.get("attributes", {}).get("logText")})
subprocess.run(["openssl", "cms", "-encrypt", "-aes256", "-binary", "-outform", "DER", "-out", out, certificate],
               input=json.dumps(notes).encode(), check=True)
print(f"{len(notes)} crash notes, {pathlib.Path(out).stat().st_size} bytes")
