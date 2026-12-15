#!/bin/bash
# Archives a Release build and uploads it to App Store Connect (TestFlight).
#
#   ASC_KEY_ID=... ASC_ISSUER_ID=... scripts/release.sh [build-number]
#
# Uses an App Store Connect API key (~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8) so it runs
# without an Xcode login prompt. Set DESTINATION=export in the environment to only export an .ipa locally.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ASC_KEY_ID:?set ASC_KEY_ID}"; : "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
KEY="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
BUILD="${1:-$(date +%Y%m%d%H%M)}"
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

xcodegen generate
rm -rf build/ActuallyFreeHealthData.xcarchive build/export
xcodebuild -project OpenHealthExport.xcodeproj -scheme OpenHealthExport -configuration Release \
  -destination "generic/platform=iOS" -archivePath build/ActuallyFreeHealthData.xcarchive \
  CURRENT_PROJECT_VERSION="$BUILD" "${AUTH[@]}" archive

OPTS=release/ExportOptions.plist
if [ "${DESTINATION:-upload}" = "export" ]; then
  OPTS=build/ExportOptions-export.plist
  sed 's#<string>upload</string>#<string>export</string>#' release/ExportOptions.plist > "$OPTS"
fi
# Export/upload uses the Xcode account's cloud signing: an API key without Admin rights can't create the
# distribution certificate ("No signing certificate iOS Distribution found").
xcodebuild -exportArchive -archivePath build/ActuallyFreeHealthData.xcarchive -exportOptionsPlist "$OPTS" \
  -exportPath build/export -allowProvisioningUpdates
echo "Done: build $BUILD"
