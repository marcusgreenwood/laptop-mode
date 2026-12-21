#!/bin/bash
# Stage only a notarised, customer-signed companion and its matching source.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."
app=${1:?Supply the exported notarised Mac app}
[[ "${app##*/}" == "Laptop Mode Host.app" ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == dev.ubio.LaptopMode.Host ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == 1.0 ]]
codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "44NUWUDGMC"' "$app"
xcrun stapler validate "$app"
spctl --assess --type execute -vv "$app"
mkdir -p site/downloads
ditto -c -k --keepParent "$app" site/downloads/Laptop-Mode-Host-1.0.zip
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
paths = ['LICENSE','THIRD_PARTY_LICENSES.md','laptop-host/WebRTC-LICENSE.txt','laptop-host/build-host.sh',
         'laptop-host/framework.sh','release/build-mac-companion.sh','release/mac-install.md',
         'ios/Duo/Assets.xcassets/AppIcon.appiconset/Icon.png']
for base in ('laptop-host/Host','laptop-host/Core'):
    paths.extend(str(p) for p in sorted(Path(base).iterdir()) if p.suffix in {'.swift','.m','.h'})
with ZipFile('site/downloads/Laptop-Mode-Host-1.0-source.zip','w',ZIP_DEFLATED) as archive:
    for name in paths:
        path=Path(name)
        if path.resolve()!=Path.cwd()/path or not path.is_file(): raise ValueError(name)
        archive.write(path,'Laptop-Mode-Host/'+name)
    archive.writestr('Laptop-Mode-Host/README.md',"""# Laptop Mode Host 1.0
Mac companion for Apple silicon, modified 21 December 2026. Provided under GNU AGPL v3 without warranty.
See LICENSE and the accompanying notices for included components.

Build in Terminal from this folder with Xcode and its command line tools installed.
For a local test run `MACOSX_DEPLOYMENT_TARGET=14.0 HOST_APP_NAME="Laptop Mode Host" bash laptop-host/build-host.sh -D CUSTOMER_HOST -target arm64-apple-macosx14.0`.
The script fetches the pinned WebRTC framework from the URL in laptop-host/framework.sh, checks its digest and signs ad hoc. WebRTC sources are at https://webrtc.googlesource.com/src/ and the framework build is at https://github.com/stasel/WebRTC/releases/tag/158.0.0.
For distribution, set DEVELOPER_ID_APPLICATION to your own signing identity and run bash release/build-mac-companion.sh. This also adds the icon and creates a Mac archive. Signing credentials and Apple notarisation tickets are external to this source.
Read release/mac-install.md for setup.
""")
for path in Path('site/downloads').glob('*.zip'):
    with ZipFile(path) as archive:
        assert archive.testzip() is None
        assert not any(n.endswith(('pair.key','.p8','.mobileprovision','control-pair.json','.xcconfig','.pem')) for n in archive.namelist())
PY
git archive --format=zip --prefix=Laptop-Mode/ -o site/downloads/Laptop-Mode-1.0-source.zip HEAD
(cd site/downloads && shasum -a 256 *.zip > SHA256SUMS.txt)
