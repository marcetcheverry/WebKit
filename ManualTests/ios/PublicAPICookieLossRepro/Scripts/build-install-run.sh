#!/bin/zsh
set -euo pipefail

scriptDirectory="$(cd "$(dirname "$0")" && pwd)"
demoDirectory="$(cd "${scriptDirectory}/.." && pwd)"
project="${demoDirectory}/PublicAPICookieLossRepro.xcodeproj"
scheme="PublicAPICookieLossRepro"
configuration="${CONFIGURATION:-Debug}"
target="${1:-booted}"

if [[ "${target}" == "booted" ]]; then
    target="$(xcrun simctl list devices booted -j | /usr/bin/python3 -c '
import json, sys
devices = []
for runtime_devices in json.load(sys.stdin).get("devices", {}).values():
    devices.extend([device for device in runtime_devices if device.get("state") == "Booted"])
if not devices:
    raise SystemExit("No booted simulator found. Boot one with Xcode or xcrun simctl boot <udid>.")
print(devices[0]["udid"])
')"
fi

derivedData="${demoDirectory}/Build/DerivedData"

xcodebuild \
    -project "${project}" \
    -scheme "${scheme}" \
    -configuration "${configuration}" \
    -destination "platform=iOS Simulator,id=${target}" \
    -derivedDataPath "${derivedData}" \
    CODE_SIGNING_ALLOWED=NO \
    build

appPath="${derivedData}/Build/Products/${configuration}-iphonesimulator/PublicAPICookieLossRepro.app"

xcrun simctl install "${target}" "${appPath}"
xcrun simctl launch "${target}" com.webkit.PublicAPICookieLossRepro

echo "Launched PublicAPICookieLossRepro on ${target}"
