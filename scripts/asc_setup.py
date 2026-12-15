#!/usr/bin/env python3
"""Fills in the App Store Connect listing for Actually Free Health Data, idempotently.

  ASC_KEY_ID=... ASC_ISSUER_ID=... uv run --with pyjwt --with cryptography scripts/asc_setup.py <step> [...]

Steps: info, age, version, screenshots, review, price, availability, iaps, build <number>, submit, status, all
Note: the first consumable IAPs can't be attached to a version through the API; tick them on the version page in
App Store Connect and click Submit for Review there. Later IAPs can use `submit`.
The app record itself must exist already (the API can't create apps).
"""
import hashlib, json, os, sys, time, urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from asc import call

ROOT = Path(__file__).resolve().parent.parent
BUNDLE = "com.elijahmurray.openhealthexport"
REPO = "https://github.com/elijahmurray/actually-free-health-data"
SHOTS = ROOT / "release/screenshots/iphone-6.9"

NAME = "Actually Free Health Data"
SUBTITLE = "Export your health data free"
PROMO = ("Your health data is yours. Export it to your own webhook, a folder, or anywhere the share sheet goes. "
         "Free forever. No subscription. No account. Tip if it helped.")
KEYWORDS = "export,health data,webhook,csv,json,heart rate,workouts,sleep,steps,hrv,backup,open source,free,sync"
DESCRIPTION = (ROOT / "release/app-store.md").read_text().split("## Description\n\n", 1)[1].split("\n## ", 1)[0].strip()
REVIEW_NOTES = (ROOT / "release/app-store.md").read_text().split("## Review notes\n\n", 1)[1].split("\n## ", 1)[0].strip()

TIPS = [
    ("com.elijahmurray.openhealthexport.tip.small", "Small tip", "0.99", "A small thank-you. Unlocks nothing."),
    ("com.elijahmurray.openhealthexport.tip.medium", "Medium tip", "2.99", "A medium thank-you. Unlocks nothing."),
    ("com.elijahmurray.openhealthexport.tip.large", "Large tip", "4.99", "A large thank-you. Unlocks nothing."),
]


def ok(status, body, what):
    if status >= 400:
        print(f"!! {what}: {status} {json.dumps(body)[:900]}")
        return False
    print(f"ok {what}")
    return True


def get(path):
    s, d = call("GET", path)
    if s >= 400:
        raise SystemExit(f"GET {path}: {s} {json.dumps(d)[:600]}")
    return d


def get_all(path):
    out, url = [], path
    while url:
        d = get(url)
        out += d.get("data", [])
        url = d.get("links", {}).get("next")
    return out


def app():
    d = get(f"/v1/apps?filter[bundleId]={BUNDLE}")["data"]
    if not d:
        raise SystemExit("No app record yet. Create it in App Store Connect first.")
    return d[0]


def app_info(app_id):
    infos = get(f"/v1/apps/{app_id}/appInfos")["data"]
    # The editable one is the one not READY_FOR_SALE.
    infos.sort(key=lambda i: i["attributes"].get("appStoreState") == "READY_FOR_SALE")
    return infos[0]


def version(app_id):
    vs = get(f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS")["data"]
    editable = [v for v in vs if v["attributes"]["appStoreState"] in
                ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY")]
    if editable:
        return editable[0]
    s, d = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": "1.0.0"},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
    ok(s, d, "create version")
    return d["data"]


def step_info(a):
    info = app_info(a["id"])
    s, d = call("PATCH", f"/v1/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
        "primaryCategory": {"data": {"type": "appCategories", "id": "HEALTH_AND_FITNESS"}},
        "secondaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}}}}})
    ok(s, d, "categories")
    locs = get(f"/v1/appInfos/{info['id']}/appInfoLocalizations")["data"]
    attrs = {"name": NAME, "subtitle": SUBTITLE, "privacyPolicyUrl": f"{REPO}/blob/main/PRIVACY.md"}
    for loc in locs:
        s, d = call("PATCH", f"/v1/appInfoLocalizations/{loc['id']}",
                    {"data": {"type": "appInfoLocalizations", "id": loc["id"], "attributes": attrs}})
        ok(s, d, f"app info localization {loc['attributes']['locale']}")


AGE_BOOLEANS = {"advertising", "datingAndRelationships", "gambling", "healthOrWellnessTopics", "lootBox",
                "messagingAndChat", "parentalControls", "ageAssurance", "sharedLocation", "socialMedia",
                "socialMediaAgeRestricted", "unrestrictedWebAccess", "userGeneratedContent"}


def step_age(a):
    """Answers every content question with "none" / no, in one request (Apple requires them together)."""
    info = app_info(a["id"])
    decl = get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")["data"]
    skip = {"kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride",
            "developerAgeRatingInfoUrl", "gracRatingClassificationNumber"}
    attrs = {k: (False if k in AGE_BOOLEANS else "NONE") for k in decl["attributes"] if k not in skip}
    s, d = call("PATCH", f"/v1/ageRatingDeclarations/{decl['id']}",
                {"data": {"type": "ageRatingDeclarations", "id": decl["id"], "attributes": attrs}})
    ok(s, d, "age rating: all none")


def step_version(a):
    v = version(a["id"])
    s, d = call("PATCH", f"/v1/appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"],
        "attributes": {"copyright": "2026 Elijah Murray", "releaseType": "AFTER_APPROVAL"}}})
    ok(s, d, "version attributes")
    locs = get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]
    attrs = {"description": DESCRIPTION, "keywords": KEYWORDS, "promotionalText": PROMO,
             "supportUrl": f"{REPO}/issues", "marketingUrl": REPO}
    for loc in locs:
        s, d = call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
                    {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})
        ok(s, d, f"version localization {loc['attributes']['locale']}")


def upload_file(create_path, create_type, rel_name, rel_type, rel_id, path, extra_attrs=None):
    """Reserve, upload and commit one asset (screenshot or IAP review screenshot)."""
    data = Path(path).read_bytes()
    body = {"data": {"type": create_type, "attributes": {"fileName": Path(path).name, "fileSize": len(data), **(extra_attrs or {})},
                     "relationships": {rel_name: {"data": {"type": rel_type, "id": rel_id}}}}}
    s, d = call("POST", create_path, body)
    if not ok(s, d, f"reserve {Path(path).name}"):
        return None
    asset = d["data"]
    for op in asset["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
        for h in op.get("requestHeaders", []):
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req).read()
    s, d = call("PATCH", f"{create_path}/{asset['id']}", {"data": {"type": create_type, "id": asset["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    ok(s, d, f"commit {Path(path).name}")
    return asset["id"]


def step_screenshots(a):
    v = version(a["id"])
    for loc in get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]:
        sets = get(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]
        target = next((x for x in sets if x["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
        if target is None:
            s, d = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})
            ok(s, d, "screenshot set")
            target = d["data"]
        existing = get(f"/v1/appScreenshotSets/{target['id']}/appScreenshots")["data"]
        for e in existing:
            call("DELETE", f"/v1/appScreenshots/{e['id']}")
        order = ["3-destinations", "4-sync-log", "1-onboarding", "2-onboarding-types", "7-export", "6-tip-jar"]
        for name in order:
            upload_file("/v1/appScreenshots", "appScreenshots", "appScreenshotSet", "appScreenshotSets", target["id"],
                        SHOTS / f"{name}.png")


def step_review(a):
    v = version(a["id"])
    # Reuse the contact details from the account's other apps.
    contact = None
    for other in get_all("/v1/apps?limit=200"):
        if other["id"] == a["id"]:
            continue
        for ov in get(f"/v1/apps/{other['id']}/appStoreVersions?limit=5")["data"]:
            s, d = call("GET", f"/v1/appStoreVersions/{ov['id']}/appStoreReviewDetail")
            if s < 400 and d.get("data") and d["data"]["attributes"].get("contactPhone"):
                at = d["data"]["attributes"]
                contact = {k: at[k] for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")}
                break
        if contact:
            break
    if not contact:
        print("!! no contact details found on other apps; fill App Review contact in App Store Connect")
        contact = {}
    attrs = {**contact, "demoAccountRequired": False, "notes": REVIEW_NOTES}
    s, d = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail")
    if s < 400 and d.get("data"):
        rid = d["data"]["id"]
        s, d = call("PATCH", f"/v1/appStoreReviewDetails/{rid}", {"data": {"type": "appStoreReviewDetails", "id": rid, "attributes": attrs}})
    else:
        s, d = call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    ok(s, d, f"review details (contact from other apps: {bool(contact)})")


def step_price(a):
    points = get_all(f"/v1/apps/{a['id']}/appPricePoints?filter[territory]=USA&limit=200")
    free = next(p for p in points if float(p["attributes"]["customerPrice"]) == 0)
    s, d = call("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": a["id"]}},
            "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
            "manualPrices": {"data": [{"type": "appPrices", "id": "${price0}"}]}}},
        "included": [{"type": "appPrices", "id": "${price0}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}]})
    ok(s, d, "price: free")


def territories():
    return [t["id"] for t in get_all("/v1/territories?limit=200")]


def step_availability(a):
    terrs = territories()
    included = [{"type": "territoryAvailabilities", "id": f"${{t{i}}}", "attributes": {"available": True},
                 "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for i, t in enumerate(terrs)]
    s, d = call("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True}, "relationships": {
            "app": {"data": {"type": "apps", "id": a["id"]}},
            "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": x["id"]} for x in included]}}},
        "included": included})
    ok(s, d, f"availability: {len(terrs)} territories")


def step_iaps(a):
    existing = {i["attributes"]["productId"]: i for i in get_all(f"/v1/apps/{a['id']}/inAppPurchasesV2?limit=200")}
    terrs = None
    for pid, name, price, desc in TIPS:
        iap = existing.get(pid)
        if not iap:
            s, d = call("POST", "/v2/inAppPurchases", {"data": {"type": "inAppPurchases", "attributes": {
                "name": name, "productId": pid, "inAppPurchaseType": "CONSUMABLE", "familySharable": False,
                "reviewNote": "An optional tip. It unlocks nothing; every feature is free. Shown on the About tab."},
                "relationships": {"app": {"data": {"type": "apps", "id": a["id"]}}}}})
            if not ok(s, d, f"create IAP {pid}"):
                continue
            iap = d["data"]
        iid = iap["id"]
        locs = get(f"/v2/inAppPurchases/{iid}/inAppPurchaseLocalizations")["data"]
        if not locs:
            s, d = call("POST", "/v1/inAppPurchaseLocalizations", {"data": {"type": "inAppPurchaseLocalizations",
                "attributes": {"locale": "en-US", "name": name, "description": desc},
                "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iid}}}}})
            ok(s, d, f"  localization {pid}")
        pts = get_all(f"/v2/inAppPurchases/{iid}/pricePoints?filter[territory]=USA&limit=200")
        pt = next((p for p in pts if p["attributes"]["customerPrice"] in (price, price + "0")), None)
        if pt:
            s, d = call("POST", "/v1/inAppPurchasePriceSchedules", {
                "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
                    "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iid}},
                    "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                    "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${p0}"}]}}},
                "included": [{"type": "inAppPurchasePrices", "id": "${p0}", "attributes": {"startDate": None},
                              "relationships": {"inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": pt["id"]}}}}]})
            ok(s, d, f"  price {price}")
        else:
            print(f"!! no USA price point {price}")
        terrs = terrs or territories()
        s, d = call("POST", "/v1/inAppPurchaseAvailabilities", {"data": {"type": "inAppPurchaseAvailabilities",
            "attributes": {"availableInNewTerritories": True}, "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iid}},
                "availableTerritories": {"data": [{"type": "territories", "id": t} for t in terrs]}}}})
        ok(s, d, "  availability")
        s, d = call("GET", f"/v2/inAppPurchases/{iid}/appStoreReviewScreenshot")
        if not (s < 400 and d.get("data")):
            upload_file("/v1/inAppPurchaseAppStoreReviewScreenshots", "inAppPurchaseAppStoreReviewScreenshots",
                        "inAppPurchaseV2", "inAppPurchases", iid, SHOTS / "6-tip-jar.png")


def step_build(a, number):
    v = version(a["id"])
    for _ in range(60):
        builds = get(f"/v1/builds?filter[app]={a['id']}&filter[version]={number}")["data"]
        if builds and builds[0]["attributes"]["processingState"] == "VALID":
            b = builds[0]
            if b["attributes"].get("usesNonExemptEncryption") is None:
                call("PATCH", f"/v1/builds/{b['id']}", {"data": {"type": "builds", "id": b["id"], "attributes": {"usesNonExemptEncryption": False}}})
            s, d = call("PATCH", f"/v1/appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": b["id"]}})
            ok(s, d, f"attach build {number}")
            return
        state = builds[0]["attributes"]["processingState"] if builds else "not found yet"
        print(f".. build {number}: {state}")
        time.sleep(30)
    raise SystemExit("build never became VALID")


def step_submit(a):
    v = version(a["id"])
    # First-time IAPs go to review with this version.
    for i in get_all(f"/v1/apps/{a['id']}/inAppPurchasesV2?limit=200"):
        if i["attributes"].get("state") == "READY_TO_SUBMIT":
            s, d = call("POST", "/v1/inAppPurchaseSubmissions", {"data": {"type": "inAppPurchaseSubmissions",
                "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": i["id"]}}}}})
            ok(s, d, f"submit IAP {i['attributes']['productId']}")
    s, d = call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": a["id"]}}}}})
    if not ok(s, d, "review submission"):
        subs = get(f"/v1/reviewSubmissions?filter[app]={a['id']}&filter[state]=READY_FOR_REVIEW")["data"]
        if not subs:
            return
        sub = subs[0]
    else:
        sub = d["data"]
    s, d = call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    ok(s, d, "add version to submission")
    s, d = call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"],
        "attributes": {"submitted": True}}})
    ok(s, d, "SUBMITTED for review")


def step_status(a):
    print("app", a["id"], a["attributes"]["name"])
    for v in get(f"/v1/apps/{a['id']}/appStoreVersions?filter[platform]=IOS")["data"]:
        at = v["attributes"]
        print("version", at["versionString"], at["appStoreState"], at.get("releaseType"))
    for sub in get(f"/v1/reviewSubmissions?filter[app]={a['id']}")["data"]:
        print("submission", sub["attributes"]["state"], sub["attributes"].get("submittedDate"))
    for i in get_all(f"/v1/apps/{a['id']}/inAppPurchasesV2?limit=200"):
        print("iap", i["attributes"]["productId"], i["attributes"].get("state"))


if __name__ == "__main__":
    step, rest = sys.argv[1], sys.argv[2:]
    a = app()
    steps = {"info": step_info, "age": step_age, "version": step_version, "screenshots": step_screenshots,
             "review": step_review, "price": step_price, "availability": step_availability, "iaps": step_iaps,
             "submit": step_submit, "status": step_status}
    if step == "all":
        for name in ["info", "age", "version", "screenshots", "review", "price", "availability", "iaps"]:
            print(f"== {name}")
            steps[name](a)
    elif step == "build":
        step_build(a, rest[0])
    else:
        steps[step](a)
