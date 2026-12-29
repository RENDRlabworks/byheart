#!/bin/bash
# Run only in the protected upload step. Never pass the private key as an argument.
set -euo pipefail
set +x
umask 077
: "${RUNNER_TEMP:?}" "${APPLE_TEAM_ID:?Missing APPLE_TEAM_ID}"
: "${ASC_KEY_ID:?Missing ASC_KEY_ID}" "${ASC_ISSUER_ID:?Missing ASC_ISSUER_ID}"
: "${ASC_PRIVATE_KEY:?Missing ASC_PRIVATE_KEY}"
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Check APPLE_TEAM_ID."; exit 1; }
[[ "$ASC_KEY_ID" =~ ^[A-Za-z0-9]{10}$ ]] || { echo "Check ASC_KEY_ID."; exit 1; }
[[ "$ASC_ISSUER_ID" =~ ^[A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12}$ ]] || { echo "Check ASC_ISSUER_ID."; exit 1; }
work=$(mktemp -d "$RUNNER_TEMP/byheart-upload.XXXXXXXX")
key="$work/AuthKey_$ASC_KEY_ID.p8"
trap 'rm -rf "$work"' EXIT
printf '%s\n' "$ASC_PRIVATE_KEY" | tr -d '\r' > "$key"
unset ASC_PRIVATE_KEY
if ! grep -q '^-----BEGIN PRIVATE KEY-----$' "$key" || ! grep -q '^-----END PRIVATE KEY-----$' "$key"; then
  echo "ASC_PRIVATE_KEY must contain the full plain-text .p8 file, including its first and last lines."
  exit 1
fi
cp TestFlight/export.plist "$work/ExportOptions.plist"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$work/ExportOptions.plist"
if [[ "${USE_ICLOUD:-false}" == true ]]; then
  plutil -insert iCloudContainerEnvironment -string Production "$work/ExportOptions.plist"
fi
plutil -lint "$work/ExportOptions.plist"
xcodebuild -exportArchive \
  -archivePath "$RUNNER_TEMP/Byheart.xcarchive" \
  -exportOptionsPlist "$work/ExportOptions.plist" \
  -exportPath "$work/export" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$key" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
echo 'Upload finished. Check the build processing status in App Store Connect.' >> "$GITHUB_STEP_SUMMARY"
