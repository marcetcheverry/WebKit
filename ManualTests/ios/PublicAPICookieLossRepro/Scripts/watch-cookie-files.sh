#!/bin/zsh
set -euo pipefail

usage() {
    cat <<'EOF_USAGE'
Usage:
  watch-cookie-files.sh [booted|SIMULATOR_UDID] [options]

Options:
  --bundle-id BUNDLE_ID   App bundle id to inspect.
                          Default: com.webkit.PublicAPICookieLossRepro
  --interval SECONDS      Poll interval for file metadata changes.
                          Default: 1
  --once                  Print currently discovered cookie files and exit.
  --no-global             Do not include simulator-global Library/Cookies.
  -h, --help              Show this help.

The script locates the app data container in a booted simulator, scans likely
app/WebKit cookie locations plus the simulator-global cookie directory, and
prints whenever a cookie-like file is created, deleted, resized, or has its
mtime changed.
EOF_USAGE
}

bundleID="com.webkit.PublicAPICookieLossRepro"
target="booted"
interval="1"
once=0
includeGlobal=1

while (( $# )); do
    case "${1}" in
    --bundle-id)
        if (( $# < 2 )); then
            echo "Missing value for --bundle-id" >&2
            exit 2
        fi
        bundleID="${2}"
        shift 2
        ;;
    --interval)
        if (( $# < 2 )); then
            echo "Missing value for --interval" >&2
            exit 2
        fi
        interval="${2}"
        shift 2
        ;;
    --once)
        once=1
        shift
        ;;
    --no-global)
        includeGlobal=0
        shift
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        target="${1}"
        shift
        ;;
    esac
done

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

simulatorDataDirectory="${HOME}/Library/Developer/CoreSimulator/Devices/${target}/data"

appContainer="$(xcrun simctl get_app_container "${target}" "${bundleID}" data 2>/dev/null || true)"
if [[ -z "${appContainer}" || ! -d "${appContainer}" ]]; then
    cat >&2 <<EOF_ERROR
Could not find the data container for ${bundleID} in simulator ${target}.
Install/launch the app first, or pass the correct bundle id with --bundle-id.
EOF_ERROR
    exit 2
fi

candidateDirectories=(
    "${appContainer}/Library/Cookies"
    "${appContainer}/Library/WebKit"
    "${appContainer}/Library/Caches"
    "${appContainer}/tmp"
)

if (( includeGlobal )); then
    candidateDirectories+=("${simulatorDataDirectory}/Library/Cookies")
fi

discover_files() {
    local directory
    for directory in "${candidateDirectories[@]}"; do
        [[ -d "${directory}" ]] || continue
        /usr/bin/find "${directory}" -type f \( \
            -iname '*cookie*' \
            -o -iname '*.binarycookies' \
        \) -print 2>/dev/null
    done | /usr/bin/sort -u
}

snapshot() {
    discover_files | /usr/bin/python3 -c '
import os
import sys

for path in sorted(set(line.rstrip("\n") for line in sys.stdin if line.rstrip("\n"))):
    try:
        stat = os.stat(path)
    except FileNotFoundError:
        continue
    print(f"{stat.st_mtime_ns}|{stat.st_size}|{path}")
'
}

print_snapshot() {
    local snapshotFile="${1}"
    /usr/bin/python3 - "${snapshotFile}" <<'PY'
import datetime
import sys

snapshot_path = sys.argv[1]
rows = []
with open(snapshot_path, encoding="utf-8") as handle:
    for line in handle:
        line = line.rstrip("\n")
        if not line:
            continue
        mtime_ns, size, path = line.split("|", 2)
        rows.append((path, int(size), int(mtime_ns)))

if not rows:
    print("  (none found yet)")
    sys.exit(0)

for path, size, mtime_ns in rows:
    seconds, nanoseconds = divmod(mtime_ns, 1_000_000_000)
    when = datetime.datetime.fromtimestamp(seconds).strftime("%Y-%m-%d %H:%M:%S")
    print(f"  {path}")
    print(f"    size={size} mtime={when}.{nanoseconds:09d}")
PY
}

print_changes() {
    local previousSnapshot="${1}"
    local currentSnapshot="${2}"
    /usr/bin/python3 - "${previousSnapshot}" "${currentSnapshot}" <<'PY'
import datetime
import sys


def load(snapshot_path):
    result = {}
    with open(snapshot_path, encoding="utf-8") as handle:
        for line in handle:
            line = line.rstrip("\n")
            if not line:
                continue
            mtime_ns, size, path = line.split("|", 2)
            result[path] = (int(size), int(mtime_ns))
    return result


def describe(metadata):
    size, mtime_ns = metadata
    seconds, nanoseconds = divmod(mtime_ns, 1_000_000_000)
    when = datetime.datetime.fromtimestamp(seconds).strftime("%Y-%m-%d %H:%M:%S")
    return f"size={size} mtime={when}.{nanoseconds:09d}"

old = load(sys.argv[1])
new = load(sys.argv[2])

for path in sorted(new):
    if path not in old:
        print(f"  NEW      {path}")
        print(f"           {describe(new[path])}")
    elif old[path] != new[path]:
        print(f"  WRITTEN  {path}")
        print(f"           {describe(new[path])}")
        print(f"           was {describe(old[path])}")

for path in sorted(old):
    if path not in new:
        print(f"  REMOVED  {path}")
        print(f"           was {describe(old[path])}")
PY
}

previousSnapshot="$(/usr/bin/mktemp -t public-api-cookie-watch.previous.XXXXXX)"
currentSnapshot="$(/usr/bin/mktemp -t public-api-cookie-watch.current.XXXXXX)"
trap 'rm -f "${previousSnapshot}" "${currentSnapshot}"' EXIT

snapshot > "${previousSnapshot}"

cat <<EOF_STATUS
Simulator: ${target}
Bundle id: ${bundleID}
App data container: ${appContainer}

Watching directories:
EOF_STATUS
for directory in "${candidateDirectories[@]}"; do
    if [[ -d "${directory}" ]]; then
        echo "  ${directory}"
    else
        echo "  ${directory} (not present yet)"
    fi
done

echo ""
echo "Current cookie-like files:"
print_snapshot "${previousSnapshot}"

if (( once )); then
    exit 0
fi

echo ""
echo "Watching for cookie file creations/writes/deletes every ${interval}s. Press Ctrl-C to stop."

while true; do
    /bin/sleep "${interval}"
    snapshot > "${currentSnapshot}"
    if ! /usr/bin/cmp -s "${previousSnapshot}" "${currentSnapshot}"; then
        echo ""
        echo "[$(/bin/date '+%Y-%m-%d %H:%M:%S')] Cookie file change detected:"
        print_changes "${previousSnapshot}" "${currentSnapshot}"
        /bin/cp "${currentSnapshot}" "${previousSnapshot}"
    fi
done
