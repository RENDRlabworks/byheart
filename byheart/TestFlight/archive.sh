#!/bin/bash
# Build from a disposable copy so the default iCloud configuration stays untouched.
set -euo pipefail
: "${RUNNER_TEMP:?}" "${APPLE_TEAM_ID:?Missing APPLE_TEAM_ID}" "${GITHUB_RUN_NUMBER:?}" "${GITHUB_RUN_ATTEMPT:?}"
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Expected a 10-character Apple team ID."; exit 1; }
work=$(mktemp -d "$RUNNER_TEMP/byheart-src.XXXXXXXX")
archive="$RUNNER_TEMP/Byheart.xcarchive"
build="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
ditto "$PWD" "$work/byheart"
cd "$work/byheart"
conditions='$(inherited)'
case "${USE_ICLOUD:-false}" in
  false)
    # Keep the App Group. The extension already requests exactly this entitlement.
    cp Support/Share.entitlements Support/App.entitlements
    for key in ByheartCloudContainer BGTaskSchedulerPermittedIdentifiers UIBackgroundModes; do
      plutil -remove "$key" Support/App-Info.plist
    done
    conditions+=" BYHEART_LOCAL_PREVIEW"
    ;;
  true) ;;
  *) echo "Unexpected iCloud option."; exit 1 ;;
esac
xcodebuild -version
# Preserve entitlements with an ad hoc archive. Xcode cloud signs during export.
xcodebuild archive -quiet -project Byheart.xcodeproj -scheme Byheart \
  -configuration Release -destination 'generic/platform=iOS' -archivePath "$archive" \
  CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CURRENT_PROJECT_VERSION="$build" \
  "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$conditions"
app="$archive/Products/Applications/Byheart.app"
share="$app/PlugIns/ByheartShare.appex"
codesign -d --entitlements - --xml "$app" > "$work/app.plist"
codesign -d --entitlements - --xml "$share" > "$work/share.plist"
python3 - "$app" "$share" "$work" "$build" <<'PY'
import os, plistlib, sys
from pathlib import Path

app, share, work = map(Path, sys.argv[1:4])
build = sys.argv[4]
icloud = os.environ.get("USE_ICLOUD") == "true"
bundle_id = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
group = "group." + bundle_id
for bundle, suffix, filename in [(app,"","app.plist"),(share,".share","share.plist")]:
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    ent = plistlib.loads((work / filename).read_bytes())
    if info.get("CFBundleIdentifier") != bundle_id + suffix or info.get("CFBundleVersion") != build:
        sys.exit(f"Check the identifier and build number of {bundle.name}.")
    if info.get("ByheartAppGroup") != group or group not in ent.get("com.apple.security.application-groups", []):
        sys.exit(f"{bundle.name} needs the shared App Group.")
    containers = ent.get("com.apple.developer.icloud-container-identifiers", [])
    if icloud and bundle == app:
        if "iCloud." + bundle_id not in containers or "aps-environment" not in ent:
            sys.exit("The app needs CloudKit and push entitlements.")
    elif containers or "aps-environment" in ent or "ByheartCloudContainer" in info:
        sys.exit(f"Unexpected cloud capabilities in {bundle.name}.")
    print(f"Verified {bundle.name}, build {build}, including App Group access.")
PY
