#!/usr/bin/env python3
"""signing.py <folder for the profile> <export options file> -> what a store build is signed with.

Switches the abilities the app uses on in its ID, makes a fresh store profile for the certificate in DIST_CERT_P12
(base64, password in DIST_CERT_PASSWORD) and writes it with the options for the export. In a workflow the later steps
get its name as STORE_PROFILE. Xcode's automatic signing is no use here: on a machine that is new every time it makes
another development certificate each time, and Apple allows only a few. Its output is public.
"""
import base64
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import tempfile

from apple import BUNDLE, ROOT, app_id, call

ABILITIES = {"HEALTHKIT": b"com.apple.developer.healthkit"}
NAME = f"{BUNDLE} store"


def serial() -> int:
    """The serial number of the certificate the build signs with."""
    with tempfile.NamedTemporaryFile() as file:  # readable by this user only
        file.write(base64.b64decode(os.environ["DIST_CERT_P12"]))
        file.flush()
        command = ["openssl", "pkcs12", "-in", file.name, "-passin", "env:DIST_CERT_PASSWORD", "-nokeys", "-clcerts"]
        # OpenSSL 3 wants to be asked for the file's old cipher; the Mac's LibreSSL does not know the word.
        for extra in (["-legacy"], []):
            opened = subprocess.run(command + extra, capture_output=True)
            if opened.returncode == 0 and b"BEGIN CERTIFICATE" in opened.stdout:
                text = subprocess.run(["openssl", "x509", "-noout", "-serial"], input=opened.stdout,
                                      capture_output=True, check=True).stdout.decode()
                return int(text.strip().split("=")[1], 16)
    raise SystemExit("certificate: could not be opened")


folder, options = map(pathlib.Path, sys.argv[1:])
app = app_id()

has = {item["attributes"]["capabilityType"] for item in call(f"bundleIds/{app}/bundleIdCapabilities")["data"]}
for ability in ABILITIES.keys() - has:
    call("bundleIdCapabilities", {"data": {
        "type": "bundleIdCapabilities", "attributes": {"capabilityType": ability, "settings": []},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": app}}}}})
    print("ability:", ability, "switched on")

certificates = call("certificates", limit="200")["data"]
kinds = [item["attributes"]["certificateType"] for item in certificates]
print("certificates:", ", ".join(f"{kinds.count(kind)} {kind}" for kind in sorted(set(kinds))))
wanted = serial()
mine = [item["id"] for item in certificates if int(item["attributes"]["serialNumber"], 16) == wanted]
if not mine:
    raise SystemExit("certificate: Apple does not know it (revoked?)")

for old in call("profiles", **{"filter[name]": NAME})["data"]:
    if old["attributes"]["name"] == NAME:
        call(f"profiles/{old['id']}", method="DELETE")
profile = call("profiles", {"data": {
    "type": "profiles", "attributes": {"name": NAME, "profileType": "IOS_APP_STORE"},
    "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": app}},
                      "certificates": {"data": [{"type": "certificates", "id": mine[0]}]}}}})["data"]["attributes"]
content = base64.b64decode(profile["profileContent"])
missing = [ability for ability, entitlement in ABILITIES.items() if entitlement not in content]
if missing:
    raise SystemExit(f"profile: without {', '.join(missing)}")
folder.mkdir(parents=True, exist_ok=True)
(folder / f"{profile['uuid']}.mobileprovision").write_bytes(content)
print("profile:", profile["profileState"], "until", profile["expirationDate"][:10])

team = re.search(r"^DEVELOPMENT_TEAM_ID\s*=\s*(\S+)", (ROOT / "Config/Brand.xcconfig").read_text(), re.M).group(1)
options.parent.mkdir(parents=True, exist_ok=True)
options.write_bytes(plistlib.dumps({
    "method": "app-store-connect", "destination": "export", "signingStyle": "manual", "teamID": team,
    "signingCertificate": "Apple Distribution", "provisioningProfiles": {BUNDLE: NAME}}))
if "GITHUB_ENV" in os.environ:
    with open(os.environ["GITHUB_ENV"], "a") as later:
        print(f"STORE_PROFILE={NAME}", file=later)
