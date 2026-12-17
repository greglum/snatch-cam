#!/usr/bin/env bash
# Cuts a release: the version in VERSION, with its notes from CHANGELOG.md.
#
#   scripts/release.sh --dry-run    builds and packs everything into dist/release; signs with whatever identity there
#                                   is, notarizes nothing, publishes nothing
#   scripts/release.sh              the real thing, from an up-to-date main (the tests run here):
#                                   tests → universal build → Developer ID signature → notarization → DMG → signed
#                                   appcast → git tag → GitHub release → website
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate (Xcode › Settings › Accounts › Manage Certificates › +)
#   - xcrun notarytool store-credentials snatch-cam
#   - the update signing key in the Keychain (generate_keys --account snatch-cam; -f FILE to import it on another Mac).
#     Lose it and installed copies can never be updated again: keep an export somewhere safe.
#   - sentry auth login (for the crash symbols), and the project's DSN in .sentry-dsn
set -euo pipefail
cd "$(dirname "$0")/.."
repo="wesbos/snatch-cam"
# Always the newest release's appcast. Built into every app we ship, so it can never change.
feed="${SNATCH_FEED_URL:-https://github.com/$repo/releases/latest/download/appcast.xml}"
profile="snatch-cam"
dry=""; if [ "${1:-}" = "--dry-run" ]; then dry=1; elif [ $# -gt 0 ]; then echo "usage: $0 [--dry-run]" >&2; exit 2; fi
die() { echo "error: $*" >&2; exit 1; }
step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

version="${SNATCH_VERSION:-$(tr -d '[:space:]' < VERSION)}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must be like 0.3.0, not \"$version\""
tag="v$version"
out="${SNATCH_RELEASE_DIR:-dist/release}"
downloads="${SNATCH_DOWNLOAD_PREFIX:-https://github.com/$repo/releases/download/$tag/}"
rm -rf "$out"; mkdir -p "$out/feed"
python3 scripts/changelog.py notes "$version" > "$out/feed/Snatch-Cam.md"

# What is built must be the commit that gets the tag, whatever happens in this folder during the minutes this takes.
unchanged() { [ "$(git rev-parse HEAD)" = "$commit" ] && [ -z "$(git status --porcelain)" ] || die "the code changed while the release was being made; nothing was published"; }

if [ -z "$dry" ]; then
  # For trying out updates. Built into a real release they would cut everyone off from the next one.
  for v in SNATCH_FEED_URL SNATCH_VERSION SNATCH_DOWNLOAD_PREFIX SNATCH_RELEASE_DIR SNATCH_SENTRY_DSN; do [ -z "${!v:-}" ] || die "$v is set; it is only for --dry-run"; done
  [ -s .sentry-dsn ] || die "no .sentry-dsn: this release would send no crash reports"
  step "Checking that $tag can be released"
  [ -z "$(git status --porcelain)" ] || die "there are uncommitted changes"
  [ "$(git branch --show-current)" = main ] || die "releases are cut from main"
  git fetch -q origin main --tags
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main is not the same as origin/main"
  ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || die "$tag already exists; raise VERSION and add its notes to CHANGELOG.md"
  # The only identity other people's Macs accept (and an Apple Development one would publish its owner's email).
  SIGN_IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
  [ -n "$SIGN_IDENTITY" ] || die "no Developer ID Application certificate in the Keychain (see the top of this script)"
  export SIGN_IDENTITY
  xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || die "no notarization credentials: run xcrun notarytool store-credentials $profile"
  commit="$(git rev-parse HEAD)"
  step "Tests"
  scripts/ci-test.sh > "$out/tests.log" 2>&1 || { tail -40 "$out/tests.log"; die "the tests failed"; }
  unchanged
fi

step "Building $version"
SNATCH_VERSION="$version" SNATCH_UNIVERSAL=1 SNATCH_FEED_URL="$feed" SNATCH_OUT="$out" scripts/build-app.sh > "$out/build.log" 2>&1 || { tail -40 "$out/build.log"; die "the build failed"; }
tail -3 "$out/build.log"
[ -n "$dry" ] || unchanged
app="$out/Snatch Cam.app"; dmg="$out/feed/Snatch-Cam.dmg"

notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait | tee "$out/notary.log"
  grep -q "status: Accepted" "$out/notary.log" || die "Apple did not accept $1: xcrun notarytool log ID --keychain-profile $profile"
}
if [ -z "$dry" ]; then
  step "Notarizing the app"
  # The app carries its own ticket too, so it opens offline after being dragged out of the DMG.
  ditto -c -k --keepParent "$app" "$out/app.zip"; notarize "$out/app.zip"; rm "$out/app.zip"
  xcrun stapler staple "$app"
fi

step "Packing the DMG"
stage="$(mktemp -d)"; trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Snatch Cam.app"; ln -s /Applications "$stage/Applications"
# How its window looks: scripts/dmg-window.py makes these two, and the volume's name is in them.
mkdir "$stage/.background"; cp assets/dmg/background.tiff "$stage/.background/"; cp assets/dmg/DS_Store "$stage/.DS_Store"
hdiutil create -quiet -volname "Install Snatch Cam" -srcfolder "$stage" -fs HFS+ -format ULFO -ov "$dmg"
if [ -z "$dry" ]; then
  codesign --sign "$SIGN_IDENTITY" --timestamp "$dmg"
  notarize "$dmg"; xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
  spctl --assess --type execute --verbose "$app"
fi

step "Appcast"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account snatch-cam --download-url-prefix "$downloads" --embed-release-notes \
  --maximum-deltas 0 --link "https://snatch.camera/" "$out/feed"
grep -q 'sparkle:edSignature' "$out/feed/appcast.xml" || die "the appcast has no signature"
(cd "$out/feed" && shasum -a 256 Snatch-Cam.dmg | tee SHA256SUMS)

if [ -n "$dry" ]; then printf '\ndry run: %s is in %s, nothing was published\n' "$tag" "$out"; exit 0; fi

step "Crash symbols"
# Without them a crash report from this build is only addresses. One file per chip: Sentry refuses a universal one.
dsym="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/SnatchCam.dSYM/Contents/Resources/DWARF/SnatchCam"
for arch in arm64 x86_64; do mkdir -p "$stage/symbols/$arch"; lipo -thin "$arch" "$dsym" -output "$stage/symbols/$arch/SnatchCam"; done
ids() { dwarfdump --uuid "$1" | awk '{print $2}' | sort; }
[ "$(ids "$dsym")" = "$(ids "$app/Contents/MacOS/SnatchCam")" ] || die "the crash symbols are not from this build"
sentry debug-files upload "$stage/symbols" --wait || die "the crash symbols did not upload (sentry auth login?)"

step "Publishing $tag"
git tag -a "$tag" -m "Snatch Cam $version" "$commit"
git push -q origin "$tag"
# A draft until every file is up: "latest" must never point at a release without its appcast.
gh release create "$tag" -R "$repo" --draft --title "Snatch Cam $version" --notes-file "$out/feed/Snatch-Cam.md" \
  "$dmg" "$out/feed/appcast.xml" "$out/feed/SHA256SUMS"
gh release edit "$tag" -R "$repo" --draft=false --latest

step "Checking what people will download"
check="$stage/check"; mkdir "$check"
curl -fsSL -o "$check/Snatch-Cam.dmg" "https://github.com/$repo/releases/latest/download/Snatch-Cam.dmg"
curl -fsSL -o "$check/appcast.xml" "https://github.com/$repo/releases/latest/download/appcast.xml"
cmp "$check/Snatch-Cam.dmg" "$dmg"; cmp "$check/appcast.xml" "$out/feed/appcast.xml"
step "Website"
# Told the version: GitHub can take a moment to call it the latest.
scripts/deploy-site.sh --release "$version" || echo "the release is out, but the website still shows the old version: run scripts/deploy-site.sh" >&2
echo "released: https://github.com/$repo/releases/tag/$tag"
