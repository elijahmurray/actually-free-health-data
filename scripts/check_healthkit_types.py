#!/usr/bin/env python3
"""Compares HealthTypeCatalog.swift with the HealthKit headers of the installed SDK.

Reports identifiers the app doesn't export, ones that don't exist, and differing minimum iOS versions.
Run it after installing a new Xcode:  python3 scripts/check_healthkit_types.py
"""
import re
import subprocess
import sys
from pathlib import Path

CATALOG = Path(__file__).resolve().parent.parent / "OpenHealthExport/Model/HealthTypeCatalog.swift"

# Left out on purpose. The README says why.
OMITTED = {
    ("Category", "EnvironmentalAudioExposureEvent"): "the same type as AudioExposureEvent, whose text it shares",
    ("Document", "CDA"): "clinical documents",
}

sdk = subprocess.run(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], capture_output=True, text=True, check=True).stdout.strip()
version = subprocess.run(["xcrun", "--sdk", "iphoneos", "--show-sdk-version"], capture_output=True, text=True, check=True).stdout.strip()
header = (Path(sdk) / "System/Library/Frameworks/HealthKit.framework/Headers/HKTypeIdentifiers.h").read_text()

in_sdk = {}
for kind, prefix_kind, name, rest in re.findall(
        r"HK(\w+?)TypeIdentifier const HK(\w+?)TypeIdentifier(\w+)\s+([^;]*);", header):
    ios = re.search(r"ios\(([\d.]+)", rest)
    in_sdk[(prefix_kind, name)] = float(ios.group(1)) if ios else None

catalog = re.sub(r"^\s*//.*\n", "", CATALOG.read_text(), flags=re.M)
in_app = {("Category", "SleepAnalysis"): None}
for helper, args in re.findall(r"^        (q|c|special)\((.*?)\),?$(?=\n        \w+\(|\n    \])", catalog, re.S | re.M):
    minimum = re.search(r"ios: ([\d.]+)", args)
    minimum = float(minimum.group(1)) if minimum else 8.0
    if helper != "special":
        in_app[({"q": "Quantity", "c": "Category"}[helper], re.match(r'"(\w+)"', args).group(1))] = minimum
    elif m := re.search(r'\.(correlation|characteristic|scoredAssessment)\("(\w+)"\)', args):
        in_app[(m.group(1)[0].upper() + m.group(1)[1:], m.group(2))] = None

problems = []
for key, ios in sorted(in_sdk.items()):
    if key in OMITTED:
        continue
    if key not in in_app:
        problems.append(f"missing in the app: {key[0]} {key[1]} (iOS {ios})")
    elif in_app[key] is not None and ios is not None and in_app[key] != max(ios, 8.0) and key != ("Category", "AudioExposureEvent"):
        problems.append(f"different iOS version: {key[0]} {key[1]} is {in_app[key]} in the app, {ios} in the SDK")
for key in sorted(set(in_app) - set(in_sdk)):
    problems.append(f"not in this SDK: {key[0]} {key[1]}")

print(f"iOS SDK {version}: {len(in_sdk)} identifiers, {len(OMITTED)} left out on purpose, {len(in_app)} in the app")
print("\n".join(problems) or "Everything matches.")
sys.exit(bool(problems))
