#!/usr/bin/env bash
# SIM must identify a disposable, booted simulator, OUT stores screenshots.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${SIM:?Specify a dedicated booted iOS simulator}"
: "${OUT:?Specify an output folder outside the repo}"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
TMP=$(mktemp -d)
ID=org.telegram.ShadowSnowCapture
APP="$TMP/SnowCapture.app"
guarded() { "${PYTHON:-python3}" Tests/ShadowSnowCapture/supervise.py --timeout "$1" -- "${@:2}"; }
cleanup() {
    guarded 15 xcrun simctl uninstall "$SIM" "$ID" >/dev/null 2>&1 || echo "Warning: standalone simulator app cleanup failed" >&2
    rm -rf "$TMP"
}
trap cleanup EXIT
mkdir -p "$APP"
SDK=$(guarded 30 xcrun --sdk iphonesimulator --show-sdk-path)
TARGET="$(uname -m)-apple-ios17.0-simulator"
guarded 180 xcrun swiftc -swift-version 5 -target "$TARGET" -sdk "$SDK" -module-name TelegramCore -parse-as-library -emit-module -emit-module-path "$TMP/TelegramCore.swiftmodule" -emit-object submodules/TelegramCore/Sources/AyuGram/ShadowSnowIntensity.swift -o "$TMP/TelegramCore.o"
guarded 180 xcrun swiftc -swift-version 5 -target "$TARGET" -sdk "$SDK" -I "$TMP" Tests/ShadowSnowCapture/main.swift submodules/TelegramUI/Sources/ShadowSnowView.swift "$TMP/TelegramCore.o" -o "$APP/SnowCapture"
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleExecutable</key><string>SnowCapture</string><key>CFBundleName</key><string>SnowCapture</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1.0</string><key>MinimumOSVersion</key><string>17.0</string><key>UILaunchScreen</key><dict/><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
PLIST
guarded 30 codesign -s - --force "$APP"
guarded 60 xcrun simctl install "$SIM" "$APP"
record_failed=0
for light in 0 1; do
    for mode in off on reattached detached changed energy energy-changed; do
        # An already-terminated app is normal; a timeout is not.
        guarded 20 xcrun simctl terminate "$SIM" "$ID" >/dev/null 2>&1 || {
            status=$?
            if [[ "$status" = 124 ]]; then
                echo "Timed out terminating the standalone app: theme=$light mode=$mode" >&2
                exit "$status"
            fi
        }
        DATA=$(guarded 30 xcrun simctl get_app_container "$SIM" "$ID" data)
        rm -f "$DATA/Documents/manifest.json"
        echo "Capture theme=$light mode=$mode"
        guarded 60 xcrun simctl launch "$SIM" "$ID" -mode "$mode" -light "$light"
        for i in $(seq 1 80); do [ -f "$DATA/Documents/manifest.json" ] && break; sleep .25; done
        cp "$DATA/Documents/manifest.json" "$OUT/$light-$mode.json"
        guarded 60 xcrun simctl io "$SIM" screenshot "$OUT/$light-$mode.png"
        if [ "$mode" = on ]; then
            sleep .4
            guarded 60 xcrun simctl io "$SIM" screenshot "$OUT/$light-motion.png"
            # Record only in foreground supervision; an unresponsive recorder
            # cannot block either theme's required pixel comparisons.
            if ! "${PYTHON:-python3}" Tests/ShadowSnowCapture/supervise.py --record --record-output "$OUT/$light-snow.mp4" \
                --timeout 2 --grace 12 -- xcrun simctl io "$SIM" recordVideo --codec=h264 --force "$OUT/$light-snow.mp4" \
                > "$OUT/$light-record.log" 2>&1; then
                echo "Recording failed for theme=$light; see $light-record.log" >&2
                cat "$OUT/$light-record.log" >&2
                record_failed=1
            fi
        fi
    done
done
"${PYTHON:-python3}" Tests/ShadowSnowCapture/compare.py "$OUT"
# Keep a recording failure explicit, but only after running all pixel assertions.
if [[ "$record_failed" = 1 ]]; then
    exit 1
fi
