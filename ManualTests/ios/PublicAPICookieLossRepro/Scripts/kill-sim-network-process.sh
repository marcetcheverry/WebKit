#!/bin/zsh
set -euo pipefail

usage() {
    cat <<'EOF'
Usage:
  kill-sim-network-process.sh [booted|SIMULATOR_UDID] [--host-pkill]

Kills the WebKit NetworkProcess in the selected iOS simulator.
The first path uses simulator launchd:
  xcrun simctl spawn <udid> launchctl kill SIGKILL system/com.apple.WebKit.Networking

On current simulator runtimes the process may instead run as a host-side
CoreSimulator ExtensionKit process. The script kills only command lines that
contain both CoreSimulator and com.apple.WebKit.Networking before considering
the less-targeted --host-pkill fallback.
EOF
}

target="${1:-booted}"
hostPKill=0

if [[ "${target}" == "--help" || "${target}" == "-h" ]]; then
    usage
    exit 0
fi

if [[ "${2:-}" == "--host-pkill" || "${1:-}" == "--host-pkill" ]]; then
    hostPKill=1
    if [[ "${target}" == "--host-pkill" ]]; then
        target="booted"
    fi
fi

if [[ "${target}" == "booted" ]]; then
    target="$(xcrun simctl list devices booted -j | /usr/bin/python3 -c '
import json, sys
devices = []
for runtime_devices in json.load(sys.stdin).get("devices", {}).values():
    devices.extend([device for device in runtime_devices if device.get("state") == "Booted"])
if not devices:
    raise SystemExit("No booted simulator found.")
print(devices[0]["udid"])
')"
fi

echo "Target simulator: ${target}"

services=(
    "com.apple.WebKit.Networking"
    "com.apple.WebKit.Networking.Development"
)

killed=0
for service in "${services[@]}"; do
    if xcrun simctl spawn "${target}" launchctl print "system/${service}" >/dev/null 2>&1; then
        echo "Killing system/${service}"
        xcrun simctl spawn "${target}" launchctl kill SIGKILL "system/${service}" || true
        killed=1
    else
        echo "Service not currently registered: system/${service}"
    fi
done

if [[ "${killed}" == "1" ]]; then
    echo "Done. Bring the app to the foreground or tap Reload to force WKWebView to relaunch networking."
    exit 0
fi

coreSimulatorPIDs=("${(@f)$(
    /bin/ps -axo pid=,command= | /usr/bin/awk '
        /CoreSimulator/ && /com\.apple\.WebKit\.Networking/ && !/awk/ {
            print $1
        }
    '
)}")

if (( ${#coreSimulatorPIDs[@]} )); then
    echo "Killing CoreSimulator WebKit NetworkProcess pids: ${coreSimulatorPIDs[*]}"
    /bin/kill -9 "${coreSimulatorPIDs[@]}" 2>/dev/null || true
    echo "Done. Bring the app to the foreground or tap Reload to force WKWebView to relaunch networking."
    exit 0
fi

if [[ "${hostPKill}" == "1" ]]; then
    echo "Falling back to host pkill for com.apple.WebKit.Networking"
    /usr/bin/pkill -9 -x com.apple.WebKit.Networking 2>/dev/null || true
    /usr/bin/pkill -9 -x com.apple.WebKit.Networking.Development 2>/dev/null || true
    echo "Done."
    exit 0
fi

cat <<'EOF'
No WebKit NetworkProcess was found in the selected simulator.

Make sure the repro app is running and has loaded a WKWebView page once, then
rerun this script. If the simulator exposes only host-side process names, rerun
with --host-pkill.
EOF
exit 2
