#!/usr/bin/env python3
"""signing.py <folder for the profiles> <export options file> -> what a store build is signed with.

The app and its widgets are signed each with an ID and a store profile of its own. This registers a missing ID, switches
the abilities it uses on, makes a fresh profile for the certificate in DIST_CERT_P12 (base64, password in
DIST_CERT_PASSWORD) and writes the profiles with the options for the export. In a workflow the later steps get their
names as STORE_PROFILE and WIDGETS_PROFILE. Xcode's automatic signing is no use here: on a machine that is new every time it makes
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

# What is signed: the variable with its profile's name, its ID, its name at Apple and what it may do. Apps of one team may
# share an item of the Keychain without any ability: every profile allows the team's groups.
PARTS = [
    ("STORE_PROFILE", BUNDLE, "Watch Companion", {"HEALTHKIT": b"com.apple.developer.healthkit"}),
    ("WIDGETS_PROFILE", f"{BUNDLE}.widgets", "Watch Companion Widgets", {}),
]
TEAM = re.search(r"^DEVELOPMENT_TEAM_ID\s*=\s*(\S+)", (ROOT / "Config/Brand.xcconfig").read_text(), re.M).group(1)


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


def my_certificate() -> str:
    """Apple's record of the certificate the build signs with."""
    certificates = call("certificates", limit="200")["data"]
    kinds = [item["attributes"]["certificateType"] for item in certificates]
    print("certificates:", ", ".join(f"{kinds.count(kind)} {kind}" for kind in sorted(set(kinds))))
    wanted = serial()
    mine = [item["id"] for item in certificates if int(item["attributes"]["serialNumber"], 16) == wanted]
    if not mine:
        raise SystemExit("certificate: Apple does not know it (revoked?)")
    return mine[0]


def allow(app: str, abilities: dict[str, bytes]) -> None:
    has = {item["attributes"]["capabilityType"] for item in call(f"bundleIds/{app}/bundleIdCapabilities")["data"]}
    for ability in abilities.keys() - has:
        call("bundleIdCapabilities", {"data": {
            "type": "bundleIdCapabilities", "attributes": {"capabilityType": ability, "settings": []},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": app}}}}})
        print("ability:", ability, "switched on")


def make_profile(name: str, app: str, certificate: str) -> dict:
    for old in call("profiles", **{"filter[name]": name})["data"]:
        if old["attributes"]["name"] == name:
            call(f"profiles/{old['id']}", method="DELETE")
    return call("profiles", {"data": {
        "type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": app}},
                          "certificates": {"data": [{"type": "certificates", "id": certificate}]}}}})["data"]["attributes"]


folder, options = map(pathlib.Path, sys.argv[1:])
folder.mkdir(parents=True, exist_ok=True)
certificate = my_certificate()
names = {}
for variable, bundle, title, abilities in PARTS:
    app = app_id(bundle, title)
    allow(app, abilities)
    name = f"{bundle} store"
    profile = make_profile(name, app, certificate)
    content = base64.b64decode(profile["profileContent"])
    # The part of the profile that says what it allows is a plain list inside its signature.
    start, end = content.index(b"<?xml"), content.index(b"</plist>") + len(b"</plist>")
    allowed = plistlib.loads(content[start:end])["Entitlements"]
    missing = [ability for ability, entitlement in abilities.items() if entitlement.decode() not in allowed]
    if f"{TEAM}.*" not in allowed.get("keychain-access-groups", []):
        missing.append("the shared Keychain group")
    if missing:
        raise SystemExit(f"profile: without {', '.join(missing)}")
    (folder / f"{profile['uuid']}.mobileprovision").write_bytes(content)
    print("profile:", title, profile["profileState"], "until", profile["expirationDate"][:10])
    names[variable, bundle] = name

options.parent.mkdir(parents=True, exist_ok=True)
options.write_bytes(plistlib.dumps({
    "method": "app-store-connect", "destination": "export", "signingStyle": "manual", "teamID": TEAM,
    "signingCertificate": "Apple Distribution", "provisioningProfiles": {bundle: name for (_, bundle), name in names.items()}}))
if "GITHUB_ENV" in os.environ:
    with open(os.environ["GITHUB_ENV"], "a") as later:
        for (variable, _), name in names.items():
            print(f"{variable}={name}", file=later)
