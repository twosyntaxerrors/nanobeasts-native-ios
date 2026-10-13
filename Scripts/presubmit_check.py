#!/usr/bin/env python3
"""Pre-submission checks for App Review's black-and-white rejection reasons.

Run before every submission: python3 Scripts/presubmit_check.py
Exits non-zero when anything fails. Needs the `asc` CLI to be authenticated.
"""
import json
import plistlib
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_ID = "6794927950"
VERSION = "1.0"
SOURCES = [ROOT / "Nanobeasts", ROOT / "NanobeastsWatch", ROOT / "NanobeastsWidgets", ROOT / "NanobeastsShared"]
REVIEW_NOTES = ROOT / "AppStoreMetadata" / "review-notes.md"
# Sold in the app. Anything else attached to the submission can't be found by the reviewer.
SOLD_PRODUCTS = {
    "nanobeasts_native_premium_monthly",
    "nanobeasts_native_premium_lifetime",
    "nanobeasts_native_premium_lifetime_winback",
}
# Kept only so earlier buyers can restore; must never be attached to a submission.
RETIRED_PRODUCTS = {"nanobeasts_native_premium_yearly"}

failures, warnings = [], []


def check(ok, message, warn_only=False):
    print(("  ok    " if ok else "  WARN  " if warn_only else "  FAIL  ") + message)
    if not ok:
        (warnings if warn_only else failures).append(message)


def asc(*args):
    # asc validate exits non-zero when it finds errors but still prints its report.
    result = subprocess.run(["asc", *args], capture_output=True, text=True)
    return json.loads(result.stdout) if result.stdout.strip().startswith("{") else None


def swift_files():
    for folder in SOURCES:
        yield from folder.rglob("*.swift")


print("Permission strings")
for plist_path in [ROOT / "Nanobeasts/Info.plist", ROOT / "NanobeastsWatch/Info.plist", ROOT / "NanobeastsWidgets/Info.plist"]:
    info = plistlib.loads(plist_path.read_bytes())
    for key, value in info.items():
        if key.endswith("UsageDescription"):
            check(isinstance(value, str) and len(value) >= 40,
                  f"{plist_path.parent.name} {key} explains why")

def fetch(url):
    # Cloudflare turns away Python's default user agent.
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (presubmit check)"})
    return urllib.request.urlopen(request, timeout=15)


iphone_info = plistlib.loads((ROOT / "Nanobeasts/Info.plist").read_bytes())
# Apple's upload check rejects watch-only modes such as workout-processing (ITMS-90112).
for mode in iphone_info.get("UIBackgroundModes", []):
    check(mode not in {"workout-processing"}, f"iPhone background mode '{mode}' is allowed on iOS")

print("Public links")
for url in ["https://nanobeasts.app/privacy", "https://nanobeasts.app/terms", "https://nanobeasts.app/support"]:
    try:
        status = fetch(url).status
    except Exception as error:  # noqa: BLE001
        status = str(error)
    check(status == 200, f"{url} -> {status}")
privacy = fetch("https://nanobeasts.app/privacy").read().decode("utf-8", "ignore")
check("leaderboard" in privacy.lower(), "privacy policy covers the friends leaderboard")

print("Source hygiene")
placeholder = re.compile(r'"[^"\n]*\b(lorem ipsum|placeholder text|TODO|FIXME|xxx)\b[^"\n]*"', re.IGNORECASE)
dev_rows = re.compile(r'"(Test Onboarding & Paywall|Preview New Home|Paywall Comparison)"')
for path in swift_files():
    text = path.read_text(errors="ignore")
    for match in placeholder.finditer(text):
        check(False, f"placeholder string in {path.relative_to(ROOT)}: {match.group(0)[:60]}")
    for match in dev_rows.finditer(text):
        check(False, f"developer preview row in {path.relative_to(ROOT)}: {match.group(1)}")
check(any('"Delete account"' in p.read_text(errors="ignore") for p in swift_files()),
      "in-app account deletion exists (Sign in with Apple accounts)")

print("Review notes match the build")
notes = REVIEW_NOTES.read_text()
store_swift = (ROOT / "Nanobeasts/Models/AppStore.swift").read_text()
cap = re.search(r"freeDailyProgressionSteps = ([\d_]+)", store_swift)
cap_text = f"{int(cap.group(1).replace('_', '')):,}" if cap else "?"
check(cap_text in notes, f"review notes state the {cap_text}-step free daily cap")
zones = re.search(r"freeMasteries = (\d+)", (ROOT / "Nanobeasts/Features/Settings/WorkoutZones.swift").read_text())
words = {1: "one", 2: "two", 3: "three", 4: "four", 5: "five"}
zone_word = words.get(int(zones.group(1)), zones.group(1)) if zones else "?"
check(f"{zone_word} map zones" in notes, f"review notes state the {zone_word} free zone masteries")
for product in SOLD_PRODUCTS:
    check(product in notes, f"review notes name {product}")
for product in RETIRED_PRODUCTS:
    check(product not in notes, f"review notes don't mention retired {product}")
check(len(notes) <= 4000, f"review notes fit Apple's 4,000-character limit ({len(notes)})")

print("App Store Connect")
project = (ROOT / "project.yml").read_text()
local_build = int(re.search(r'CURRENT_PROJECT_VERSION: "(\d+)"', project).group(1))
builds = asc("builds", "list", "--app", APP_ID, "--limit", "1")
latest = int(builds["data"][0]["attributes"]["version"]) if builds and builds["data"] else 0
check(latest >= local_build, f"build {local_build} is uploaded (latest on ASC: {latest})")
report = asc("validate", "--app", APP_ID, "--version", VERSION)
if report is None:
    check(False, "asc validate ran (is asc authenticated?)")
else:
    # A version already added to the draft submission reads READY_FOR_REVIEW,
    # which asc flags as "not editable"; that is the expected state here.
    errors = [step for step in report.get("remediation", {}).get("steps", [])
              if step.get("severity") == "error" and step.get("checkId") != "version.state.editable"]
    check(not errors, "asc validate reports no errors"
          + "".join(f"\n          {step.get('checkId')}: {step.get('message')}" for step in errors))
print("  check by hand: App Privacy published, only the three sold products attached (not Yearly), "
      "screenshots show current screens, walkthrough video attached")

print()
if failures:
    print(f"{len(failures)} check(s) failed.")
    sys.exit(1)
print("All automated checks passed." + (f" {len(warnings)} warning(s)." if warnings else ""))
