#!/usr/bin/env bash
# Builds Snatch Cam.app (release) into ./dist, signed with your Apple Development or Developer ID identity when
# there is one, else ad hoc (see the end). macOS asks for camera, mic and screen/system-audio permission the first
# time the app itself records (permissions belong to the app bundle).
#   SNATCH_VERSION=0.3.1     version (default: the VERSION file); the build number is the commit count
#   SIGN_IDENTITY="…" or "-" signing identity, or ad hoc
#   SNATCH_UNIVERSAL=1       Apple silicon and Intel in one app (default: this Mac's architecture)
#   SNATCH_OUT=DIR           where the app goes (default: dist)
#   SNATCH_FEED_URL=…        where the app looks for updates. Set by scripts/release.sh only: without it the app never checks
set -euo pipefail
cd "$(dirname "$0")/.."
version="${SNATCH_VERSION:-$(tr -d '[:space:]' < VERSION)}"
build="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

# Crash reporting: your Sentry DSN from a git-ignored .sentry-dsn file (first line that isn't blank or a # comment),
# or from $SNATCH_SENTRY_DSN. Without one, the app reports only to Sentry Local on this Mac.
# A plain $SENTRY_DSN is not used: direnv or sentry-cli may have exported one for another project, and this app's
# crashes would land there. Worked out before anything is built or removed, so a bad DSN leaves the old app alone.
dsn="" dsn_from=""
if [ -n "${SNATCH_SENTRY_DSN:-}" ]; then
  dsn="$SNATCH_SENTRY_DSN"; dsn_from='$SNATCH_SENTRY_DSN'
elif [ -f .sentry-dsn ]; then
  dsn="$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' .sentry-dsn | head -n 1 || true)"; dsn_from=".sentry-dsn"
fi
dsn="$(printf '%s' "$dsn" | tr -d '[:space:]')"
if [ -n "$dsn" ] && ! [[ "$dsn" =~ ^https?://[A-Za-z0-9]+(:[A-Za-z0-9]+)?@[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._-]+)*/[0-9]+$ ]]; then
  echo "error: the DSN in $dsn_from does not look like a Sentry DSN (https://KEY@HOST/PROJECT_ID)" >&2
  exit 1
fi
if [ -z "$dsn" ] && [ -n "${SENTRY_DSN:-}" ]; then
  echo "note: ignoring \$SENTRY_DSN (it may belong to another project); use \$SNATCH_SENTRY_DSN or .sentry-dsn" >&2
fi

flags=(-c release)
if [ -n "${SNATCH_UNIVERSAL:-}" ]; then flags+=(--arch arm64 --arch x86_64); fi
swift build "${flags[@]}" --product SnatchCam
swift build "${flags[@]}" --product snatch
bin="$(swift build "${flags[@]}" --show-bin-path)"

# Put together in a temporary folder and moved into place at the end: a step that fails leaves the previous
# dist/Snatch Cam.app as it was, not half an app.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/Snatch Cam.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/SnatchCam" "$app/Contents/MacOS/SnatchCam"
cp "$bin/snatch" "$app/Contents/MacOS/snatch"       # CLI + MCP server inside the bundle
# Sparkle (updates). Its XPC services are only for sandboxed apps, which this is not.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$sparkle"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
# App icon: assets/AppIcon.png (1024², transparent, 824² body per the macOS grid) → AppIcon.icns
iconset="$work/AppIcon.iconset"; mkdir -p "$iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s assets/AppIcon.png --out "$iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) assets/AppIcon.png --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
plist="$app/Contents/Info.plist"
cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Snatch Cam</string>
  <key>CFBundleDisplayName</key><string>Snatch Cam</string>
  <key>CFBundleIdentifier</key><string>com.snatchcam.app</string>
  <key>CFBundleExecutable</key><string>SnatchCam</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>Records your cameras.</string>
  <key>NSMicrophoneUsageDescription</key><string>Records your microphones.</string>
  <key>NSAudioCaptureUsageDescription</key><string>Records system audio.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Transcribes your takes on this Mac.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Imports clips from camera cards and external drives.</string>
</dict></plist>
PLIST
# Values that come from outside go in with plutil, which escapes them (a & or < typed into the heredoc would not be).
plutil -insert CFBundleShortVersionString -string "$version" "$plist"
plutil -insert CFBundleVersion -string "$build" "$plist"
if [ -n "$dsn" ]; then plutil -insert SentryDSN -string "$dsn" "$plist"; fi
if [ -n "${SNATCH_FEED_URL:-}" ]; then
  plutil -insert SUFeedURL -string "$SNATCH_FEED_URL" "$plist"
  plutil -insert SUPublicEDKey -string "$(tr -d '[:space:]' < scripts/sparkle-public-key)" "$plist"
  plutil -insert SUEnableAutomaticChecks -bool true "$plist"
  # Neither the list of versions nor a download is looked into unless it carries our signature.
  plutil -insert SURequireSignedFeed -bool true "$plist"
  plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$plist"
fi
plutil -lint "$plist" >/dev/null

# Sign with a real identity when there is one: macOS remembers privacy permissions by the signing identity, so
# they survive rebuilds. Ad-hoc signatures are tied to the exact build, and every rebuild asks again.
# Override with SIGN_IDENTITY="..." (or "-" for ad hoc).
# Developer ID first: the released app has it, and with any other signature macOS refuses this build the permissions that
# app was given, and shows no second entry to turn on.
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ && !id {id = $2} /Apple Development/ && !dev {dev = $2} END {print id ? id : dev}' || true)}"
identity="${identity:--}"
sign=(--force --sign "$identity")
entitle=()
# A Developer ID build is one to hand out: notarization wants the hardened runtime, a secure timestamp and, with
# the hardened runtime, entitlements for the camera and microphone. (Notarizing itself is not done here.)
# SIGN_IDENTITY may also be the identity's SHA-1 hash: look up its name to tell.
identity_name="$identity"
if [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]]; then
  identity_name="$(security find-identity -v -p codesigning 2>/dev/null | awk -v h="$identity" 'toupper($2) == toupper(h) { split($0, q, "\""); print q[2]; exit }' || true)"
fi
case "$identity_name" in
  "Developer ID Application"*) sign+=(--options runtime --timestamp); entitle=(--entitlements scripts/SnatchCam.entitlements) ;;
esac
# Inside out: a signature covers the signatures of what it contains.
codesign "${sign[@]}" "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app"
codesign "${sign[@]}" "$sparkle"
codesign "${sign[@]}" ${entitle[@]+"${entitle[@]}"} "$app/Contents/MacOS/snatch"
codesign "${sign[@]}" ${entitle[@]+"${entitle[@]}"} "$app"
codesign --verify --deep --strict "$app"

out="${SNATCH_OUT:-dist}"
mkdir -p "$out"
rm -rf "$out/Snatch Cam.app"
mv "$app" "$out/Snatch Cam.app"
echo "built $out/Snatch Cam.app $version ($build), $(lipo -archs "$out/Snatch Cam.app/Contents/MacOS/SnatchCam")"
echo "  signed: $([ "$identity" = - ] && echo "ad hoc — permissions reset on every rebuild" || echo "${identity_name:-$identity}")"
echo "  error reports: $([ -n "$dsn" ] && echo "Sentry project ${dsn##*@} (DSN from $dsn_from)" || echo "Sentry Local on this Mac only (no DSN)")"
