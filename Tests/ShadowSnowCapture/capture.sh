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
cleanup() { xcrun simctl uninstall "$SIM" "$ID" >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT
mkdir -p "$APP"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
TARGET="$(uname -m)-apple-ios17.0-simulator"
xcrun swiftc -swift-version 5 -target "$TARGET" -sdk "$SDK" -module-name TelegramCore -parse-as-library -emit-module -emit-module-path "$TMP/TelegramCore.swiftmodule" -emit-object submodules/TelegramCore/Sources/AyuGram/ShadowSnowIntensity.swift -o "$TMP/TelegramCore.o"
xcrun swiftc -swift-version 5 -target "$TARGET" -sdk "$SDK" -I "$TMP" Tests/ShadowSnowCapture/main.swift submodules/TelegramUI/Sources/ShadowSnowView.swift "$TMP/TelegramCore.o" -o "$APP/SnowCapture"
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleExecutable</key><string>SnowCapture</string><key>CFBundleName</key><string>SnowCapture</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1.0</string><key>MinimumOSVersion</key><string>17.0</string><key>UILaunchScreen</key><dict/><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
PLIST
codesign -s - --force "$APP"
xcrun simctl install "$SIM" "$APP"
for light in 0 1; do
    for mode in off on reattached detached changed energy energy-changed; do
        xcrun simctl terminate "$SIM" "$ID" >/dev/null 2>&1 || true
        DATA=$(xcrun simctl get_app_container "$SIM" "$ID" data)
        rm -f "$DATA/Documents/manifest.json"
        xcrun simctl launch "$SIM" "$ID" -mode "$mode" -light "$light"
        for i in $(seq 1 80); do [ -f "$DATA/Documents/manifest.json" ] && break; sleep .25; done
        cp "$DATA/Documents/manifest.json" "$OUT/$light-$mode.json"
        xcrun simctl io "$SIM" screenshot "$OUT/$light-$mode.png"
        if [ "$mode" = on ]; then
            sleep .4
            xcrun simctl io "$SIM" screenshot "$OUT/$light-motion.png"
            xcrun simctl io "$SIM" recordVideo --codec=h264 --force "$OUT/$light-snow.mp4" > "$OUT/$light-record.log" 2>&1 &
            record_pid=$!
            sleep 2
            kill -INT "$record_pid"
            wait "$record_pid" || true
        fi
    done
done
"${PYTHON:-python3}" Tests/ShadowSnowCapture/compare.py "$OUT"
