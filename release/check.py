#!/usr/bin/env python3
"""Offline checks only. No account access or distribution."""
import argparse
import json
import plistlib
import re
import subprocess
from html import escape
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
RELEASE = ROOT / "release"
SITE = ROOT / "site"
IOS = ROOT / "ios/Duo"
DIST = ROOT / "dist"
ARCHIVE = DIST / "Laptop Mode.xcarchive"
GATES = ("rights-and-source", "customer-host-and-actions", "public-contact-and-links",
         "privacy-export-and-review", "live-screenshots", "device-tests", "distribution-validation")


def require(ok, message):
    if not ok:
        raise SystemExit(f"FAIL  {message}")


def plist(path):
    require(path.is_file(), f"Missing {path}")
    return plistlib.loads(path.read_bytes())


def signed(path):
    result = subprocess.run(["codesign", "--verify", "--deep", "--strict", str(path)])
    require(result.returncode == 0, f"Verify {path.name} and signing trust in your login session")


def image(path, width, height):
    require(path.is_file(), f"Missing {path}")
    info = subprocess.check_output(["sips", "-g", "pixelWidth", "-g", "pixelHeight",
                                    "-g", "hasAlpha", str(path)], text=True)
    require(f"pixelWidth: {width}\n" in info and f"pixelHeight: {height}\n" in info
            and "hasAlpha: no" in info, f"Check dimensions or alpha in {path}")


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.refs = []
        self.ids = set()

    def handle_starttag(self, tag, attrs):
        for key, value in attrs:
            if key == "id":
                self.ids.add(value)
            if key in ("src", "href"):
                self.refs.append(value)


def website():
    pages = {}
    for file in SITE.glob("*.html"):
        page = Links()
        page.feed(file.read_text())
        pages[file] = page
    for file, page in pages.items():
        for link in page.refs:
            url = urlsplit(link)
            if url.scheme in ("https", "mailto"):
                continue
            target = (file.parent / url.path).resolve() if url.path else file
            require(target.is_file() and SITE in target.parents, f"{file.name} → {link}")
            if url.fragment:
                require(target in pages and url.fragment in pages[target].ids, f"Missing #{url.fragment}")
    policy = (SITE / "privacy.html").read_text()
    for line in (IOS / "Privacy.txt").read_text().splitlines()[1:]:
        require(escape(line) in policy, "Run python3 release/privacy-site.py")
    for asset in re.findall(r'url\([\'"]?([^\'")]+)', (SITE / "style.css").read_text()):
        require((SITE / asset).is_file(), f"Missing CSS asset {asset}")
    print(f"PASS  {len(pages)} site pages, local links and privacy text")


def archive(metadata, path, team=None):
    props = plist(path / "Info.plist")["ApplicationProperties"]
    app = path / "Products" / props["ApplicationPath"]
    info = plist(app / "Info.plist")
    for field, key in [("bundleID", "CFBundleIdentifier"), ("version", "CFBundleShortVersionString"),
                       ("build", "CFBundleVersion"), ("name", "CFBundleDisplayName")]:
        require(metadata[field] == info.get(key), f"Archive mismatch for {field}")
    for usage in ("Microphone", "SpeechRecognition", "LocalNetwork", "Camera", "FaceID"):
        require(info.get(f"NS{usage}UsageDescription"), f"Missing purpose for {usage}")
    if team:
        require(props.get("Team") == team, "Unexpected Apple team")
        for folder, suffix in (("Watch/LaptopWatch.app", ".watchkitapp"), ("PlugIns/LaptopIsland.appex", ".LaptopIsland")):
            nested = plist(app / folder / "Info.plist")
            require(nested["CFBundleIdentifier"] == metadata["bundleID"] + suffix, "Companion ID mismatch")
            require(nested["CFBundleVersion"] == metadata["build"], "Companion build mismatch")
            if suffix == ".watchkitapp":
                require(nested["WKCompanionAppBundleIdentifier"] == metadata["bundleID"], "Watch parent mismatch")
                require((app / folder / "Assets.car").exists(), "Watch assets missing")
            else:
                require(nested["BatteryGroup"] == info["BatteryGroup"] and
                        info["BatteryGroup"].endswith("." + metadata["bundleID"] + ".Battery"),
                        "Widget battery access group mismatch")
    signed(app)
    for file in ("AGPL.txt", "Host-Notices.txt", "WebRTC-LICENSE.txt", "JBoard-Notices.txt", "English-LICENSE.txt",
                 "PrivacyInfo.xcprivacy", "Help.txt", "Privacy.txt"):
        require((app / file).read_bytes() == (IOS / file).read_bytes(), f"Rebuild for {file}")
    manifest = plist(app / "PrivacyInfo.xcprivacy")
    require(manifest["NSPrivacyTracking"] is False and manifest["NSPrivacyAccessedAPITypes"],
            "Review privacy manifest")
    host = ROOT / "laptop-host/.build/Laptop Lab Host.app"
    signed(host)
    require(plist(host / "Contents/Info.plist").get("CFBundleIdentifier") == "dev.ubio.laptop.labhost", "Wrong Mac build")
    for name, copy in [("LICENSE", "AGPL.txt"), ("THIRD_PARTY_LICENSES.md", "Host-Notices.txt")]:
        require((ROOT / name).read_bytes() == (app / copy).read_bytes() ==
                (host / "Contents/Resources" / name).read_bytes(), f"Check notices for {name}")
    require((ROOT / "laptop-host/WebRTC-LICENSE.txt").read_bytes() ==
            (host / "Contents/Resources/WebRTC-LICENSE.txt").read_bytes() ==
            (app / "WebRTC-LICENSE.txt").read_bytes(), "Check WebRTC notices")
    for name in ("Controller.js", "Displays.js", "Playback.js", "Viewport.js"):
        require(not (app / name).exists(), f"Retired viewer bundled in app: {name}")
    identity = props.get("SigningIdentity", "").split(":")[0]
    print(f"PASS  Mac and iOS signatures, permissions, privacy and notices. Archive signing — {identity}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--store-archive", type=Path)
    parser.add_argument("--submission", action="store_true")
    parser.add_argument("--evidence", type=Path)
    args = parser.parse_args()
    listing = RELEASE / "en-GB.json"
    data = json.loads(listing.read_text())
    for field, limit in {"name": 30, "subtitle": 30, "keywords": 100,
                         "promotionalText": 170, "description": 4000}.items():
        value = data[field].strip()
        require(0 < len(value.encode() if field == "keywords" else value) <= limit,
                f"Check listing field {field}")
    for field in ("marketingURL", "supportURL", "privacyURL"):
        url = urlsplit(data[field])
        require(url.scheme == "https" and url.hostname and
                (SITE / (url.path.lstrip("/") or "index.html")).is_file(), f"Invalid {field}")
    pricing = json.loads((RELEASE / "pricing.json").read_text())
    require(pricing["purchase"] == "paid-download" and pricing["baseTerritory"] == "GBR"
            and pricing["price"] == "2.99" and pricing["currency"] == "GBP"
            and pricing["usPrice"] == {"territory":"USA","currency":"USD","price":"2.99"}
            and pricing["macCompanion"]["purchase"] == "free"
            and pricing["availability"] == "all eligible territories"
            and not pricing["subscriptions"] and not pricing["inAppPurchases"], "Check paid download plan")
    email = data["supportEmail"]
    require(email and all(email in f.read_text() for f in (
        IOS / "Privacy.txt", IOS / "Help.txt", SITE / "support.html", SITE / "privacy.html"
    )), "Support contact mismatch")
    print("PASS  Support contact and local pricing plan (not an Apple account check)")
    image(IOS / "Assets.xcassets/AppIcon.appiconset/Icon.png", 1024, 1024)
    for name in ("practice", "about", "connect", "duo-practice"):
        size = (2853, 2007) if name.startswith("duo") else (1320, 2868)
        image(RELEASE / "screenshots" / (name + ".jpg"), *size)
    print("PASS  Listing lengths, app icon and four draft screenshots")
    website()
    store = json.loads((RELEASE / "store-config.json").read_text())
    require(data["bundleID"] == store["bundleID"], "Listing must use the distribution identifier")
    if args.store_archive:
        require(store["teamID"] == plist(RELEASE / "ExportOptions.plist")["teamID"], "Export team mismatch")
        archive(dict(data, bundleID=store["bundleID"]), args.store_archive, store["teamID"])
    else:
        archive(dict(data, bundleID="local.tailremote.Duo"), ARCHIVE)
    files = [listing, IOS / "Privacy.txt", IOS / "Help.txt", *SITE.glob("*.html")]
    pending = [str(f.relative_to(ROOT)) for f in files if "laptopmode.example" in f.read_text()]
    if pending:
        print("OPEN  Placeholder contact details in " + ", ".join(pending))
    if args.submission:
        require(args.store_archive, "Supply --store-archive for submission review")
        evidence = json.loads(args.evidence.read_text()) if args.evidence else {}
        missing = [g for g in GATES if not isinstance(evidence.get(g), str) or not evidence[g].strip()]
        for gate in missing:
            print(f"OPEN  {gate}")
        require(not pending and not missing, "Submission review incomplete. See release/README.md")
        print("Evidence references present. Verify the references manually before submission.")


if __name__ == "__main__":
    main()
