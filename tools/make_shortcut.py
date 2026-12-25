#!/usr/bin/env python3
"""Writes the ready-made shortcut that hands the iPhone's notifications to the app.

Its automation "When I receive a notification from ..." names no apps: the person picks them in Shortcuts. The one action
is the app's own `PassNotification`; its parameters are filled from the notification.

    python3 tools/make_shortcut.py OUT.shortcut          unsigned, to look at
    python3 tools/make_shortcut.py OUT.shortcut --sign   ready for the app (Resources/Shortcuts)

iOS only takes signed shortcuts, and only a Mac with an iCloud account can sign. `--sign` hands the file to
sign.shortcuty.app, which does that; it holds nothing but the app's identifiers. The file's name is the shortcut's name.
"""

import pathlib
import plistlib
import re
import sys
import urllib.request
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
SIGNER = "https://sign.shortcuty.app/api/v1/sign"
TRIGGER = "WFNotificationTrigger"
# The placeholder in a text that stands for a value.
MARK = "\ufffc"
# Parameter of `PassNotification` -> the notification's property, step by step.
TEXTS = {
    "app": ["App", "Bundle Identifier"],
    "appName": ["App", "Name"],
    "title": ["Title"],
    "subtitle": ["Subtitle"],
    "text": ["Body"],
    "sender": ["Sender", "Name"],
}


def brand(name: str) -> str:
    found = re.search(rf"^{name} *= *(\S.*?) *$", (ROOT / "Config/Brand.xcconfig").read_text(), re.M)
    if not found:
        sys.exit(f"Config/Brand.xcconfig has no {name}")
    return found[1]


def fixed(name: str) -> str:
    """The same number each time, so that only a real change changes the file."""
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"notification shortcut {name}")).upper()


def value(steps: list[str]) -> dict:
    return {
        "Type": "TriggerOutput",
        "TriggerIdentifier": TRIGGER,
        "Aggrandizements": [{"Type": "WFPropertyVariableAggrandizement", "PropertyName": step} for step in steps],
    }


def text(steps: list[str]) -> dict:
    return {"WFSerializationType": "WFTextTokenString",
            "Value": {"string": MARK, "attachmentsByRange": {"{0, 1}": value(steps)}}}


def shortcut() -> dict:
    app, team, name = brand("APP_BUNDLE_ID"), brand("DEVELOPMENT_TEAM_ID"), brand("BRAND_NAME")
    parameters = {
        "UUID": fixed("action"),
        "AppIntentDescriptor": {"TeamIdentifier": team, "BundleIdentifier": app, "Name": name,
                                "AppIntentIdentifier": "PassNotification"},
        "isUrgent": {"WFSerializationType": "WFTextTokenAttachment", "Value": value(["Is Time Sensitive"])},
    }
    parameters |= {key: text(steps) for key, steps in TEXTS.items()}
    return {
        "WFWorkflowActions": [{"WFWorkflowActionIdentifier": f"{app}.PassNotification",
                               "WFWorkflowActionParameters": parameters}],
        "WFWorkflowTriggers": [{"WFTriggerIdentifier": TRIGGER, "WFTriggerUUID": fixed("trigger"),
                                "WFTriggerSerializedParameters": {}}],
        "WFWorkflowClientVersion": "5037.109",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowIcon": {"WFWorkflowIconStartColor": 4251333119, "WFWorkflowIconGlyphNumber": 61440},
        "WFWorkflowTypes": [],
        "WFQuickActionSurfaces": [],
        "WFWorkflowInputContentItemClasses": [],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowImportQuestions": [],
        "WFWorkflowHasShortcutInputVariables": True,
        "WFWorkflowHasOutputFallback": False,
    }


def signed(name: str, plist: bytes) -> bytes:
    headers = {"Content-Type": "application/octet-stream", "X-Filename": f"{name}.shortcut", "User-Agent": "curl/8"}
    request = urllib.request.Request(SIGNER, plist, headers)
    with urllib.request.urlopen(request, timeout=120) as answer:
        file = answer.read()
    if not file.startswith(b"AEA1"):
        sys.exit("The signer's answer is not a signed shortcut")
    return file


def main() -> None:
    arguments = [a for a in sys.argv[1:] if a != "--sign"]
    if len(arguments) != 1:
        sys.exit(__doc__)
    out = pathlib.Path(arguments[0])
    file = plistlib.dumps(shortcut(), sort_keys=True)
    if "--sign" in sys.argv:
        file = signed(out.stem, file)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(file)
    print(f"{out.name}: {len(file)} bytes")


main()
