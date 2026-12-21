"""Stage the release source for private rights and reproducibility review."""
from pathlib import Path
import hashlib
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
paths = [
    "README.md", "LICENSE", "THIRD_PARTY_LICENSES.md", "docs/TAILSCALE.md",
    "ios/README.md", "ios/Battery.entitlements", "ios/Push.entitlements",
    "ios/Signing.xcconfig", "ios/Duo.xcodeproj/project.pbxproj", "ios/Launch.plist",
    "ios/IslandInfo.plist", "macos/laptop-mode", "macos/README.md",
    "laptop-host/README.md", "laptop-host/WebRTC-LICENSE.txt", "laptop-host/pair-mode.sh",
    "laptop-host/build-host.sh", "laptop-host/framework.sh", "release/build-mac-companion.sh",
    "release/ExportOptions.plist", "release/StoreArchive.xcconfig", "release/archive-store.sh", "release/store-config.json",
]
for name in ("ios/Duo", "ios/Island", "ios/Watch", "ios/Tests", "ios/Tools",
             "laptop-host/Core", "laptop-host/Host", "laptop-host/Bench"):
    for path in (root / name).rglob("*"):
        if path.is_file() and path.suffix in {
            ".swift", ".m", ".h", ".py", ".md", ".txt", ".xcprivacy", ".plist", ".sh", ".png"
        } or (path.name == "Contents.json" and ".xcassets" in path.as_posix()):
            paths.append(str(path.relative_to(root)))
out = root / "dist" / "Laptop-Mode-source-review.zip"
out.parent.mkdir(exist_ok=True)
with ZipFile(out, "w", ZIP_DEFLATED) as archive:
    for name in sorted(set(paths)):
        path = root / name
        if path.resolve() != path or not path.is_file():
            raise ValueError(name)
        archive.write(path, "Laptop-Mode/" + name)
with ZipFile(out) as archive:
    assert archive.testzip() is None
    print(len(archive.namelist()), "files for private review", hashlib.sha256(out.read_bytes()).hexdigest())
