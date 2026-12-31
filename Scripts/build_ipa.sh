#!/usr/bin/env bash
# Build arm64 IPAs for sideloading without an Apple developer certificate:
#   dist/CardAtlas.ipa               App Group (group.com.cardatlas.app) = worse_query + hotd0g fallback (ad-hoc signed; for SideStore / AltStore)
#   dist/CardAtlas-hotd0g-only.ipa   no App Group, hotd0g fallback only (ad-hoc signed)
#   dist/CardAtlas-trollstore.tipa   no-sandbox direct file access (TrollStore)
#   dist/CardAtlas-unsigned.ipa      raw unsigned IPA (no _CodeSignature)
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

DIST="$ROOT/dist"
DERIVED="$ROOT/build/DerivedData-Release"
LOG="$ROOT/build/build-release.log"
APP="$DERIVED/Build/Products/Release-iphoneos/CardAtlas.app"

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/CardAtlas-ipa-stage.XXXXXX")
cleanup() { rm -rf -- "$STAGE"; }
trap cleanup EXIT

if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate --spec project.yml >/dev/null
fi

mkdir -p "$ROOT/build" "$DIST"

EXTRA_BUILD_ARGS=()
if [[ -n "${CARDATLAS_MARKETING_VERSION:-}" ]]; then
    EXTRA_BUILD_ARGS+=("MARKETING_VERSION=${CARDATLAS_MARKETING_VERSION}")
fi
if [[ -n "${CARDATLAS_BUILD_NUMBER:-}" ]]; then
    EXTRA_BUILD_ARGS+=("CURRENT_PROJECT_VERSION=${CARDATLAS_BUILD_NUMBER}")
fi

echo "› Building Release (arm64)..."
if ! xcodebuild \
    -project CardAtlas.xcodeproj \
    -scheme CardAtlas \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO \
    ${EXTRA_BUILD_ARGS[@]+"${EXTRA_BUILD_ARGS[@]}"} \
    build > "$LOG" 2>&1; then
    tail -80 "$LOG"
    echo "Build failed. Full log: $LOG" >&2
    exit 1
fi
grep -E 'BUILD SUCCEEDED|\*\* BUILD SUCCEEDED' "$LOG" | tail -1

[[ -x "$APP/CardAtlas" ]] || { echo "Missing app executable" >&2; exit 1; }

for variant in standard hotdog trollstore unsigned; do
    mkdir -p "$STAGE/$variant/Payload"
    cp -R "$APP" "$STAGE/$variant/Payload/"
done

STD_APP="$STAGE/standard/Payload/CardAtlas.app"
HD_APP="$STAGE/hotdog/Payload/CardAtlas.app"
TS_APP="$STAGE/trollstore/Payload/CardAtlas.app"
UNSIGNED_APP="$STAGE/unsigned/Payload/CardAtlas.app"

xattr -cr "$STD_APP" "$HD_APP" "$TS_APP" "$UNSIGNED_APP"

# Raw unsigned variant: strip any signature metadata completely.
rm -rf "$UNSIGNED_APP/_CodeSignature" "$UNSIGNED_APP/embedded.mobileprovision"

codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/CardAtlas/CardAtlas.entitlements" \
    "$STD_APP" >/dev/null

codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/CardAtlas/CardAtlas-NoGroup.entitlements" \
    "$HD_APP" >/dev/null

codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/CardAtlas/CardAtlas-TrollStore.entitlements" \
    "$TS_APP" >/dev/null

entitlements_of() {
    codesign -d --entitlements :- "$1" 2>/dev/null || true
}

verify_signed() {
    local app=$1
    local verification
    verification=$(codesign --verify --deep --strict --verbose=2 "$app" 2>&1) || {
        printf '%s\n' "$verification" >&2
        return 1
    }
    [[ "$verification" == *"valid on disk"* ]] || {
        printf '%s\n' "$verification" >&2
        return 1
    }
}

verify_signed "$STD_APP"
verify_signed "$HD_APP"
verify_signed "$TS_APP"
[[ ! -e "$UNSIGNED_APP/_CodeSignature" ]] || { echo "Unsigned app still contains _CodeSignature" >&2; exit 1; }

STD_ENTS=$(entitlements_of "$STD_APP")
HD_ENTS=$(entitlements_of "$HD_APP")
TS_ENTS=$(entitlements_of "$TS_APP")
grep -q 'com.apple.security.application-groups' <<<"$STD_ENTS"
grep -q 'group.com.cardatlas.app' <<<"$STD_ENTS"
! grep -q 'com.apple.private.security.no-sandbox' <<<"$STD_ENTS"
! grep -q 'com.apple.security.application-groups' <<<"$HD_ENTS"
grep -q 'com.apple.private.security.no-sandbox' <<<"$TS_ENTS"
grep -q 'platform-application' <<<"$TS_ENTS"
grep -q 'CRDATL000.com.cardatlas.app' <<<"$TS_ENTS"

rm -f "$DIST/CardAtlas.ipa" \
      "$DIST/CardAtlas-hotd0g-only.ipa" \
      "$DIST/CardAtlas-trollstore.tipa" \
      "$DIST/CardAtlas-unsigned.ipa" \
      "$DIST/SHA256SUMS.txt"

(cd "$STAGE/standard" && zip -qry -X "$DIST/CardAtlas.ipa" Payload)
(cd "$STAGE/hotdog" && zip -qry -X "$DIST/CardAtlas-hotd0g-only.ipa" Payload)
(cd "$STAGE/trollstore" && zip -qry -X "$DIST/CardAtlas-trollstore.tipa" Payload)
(cd "$STAGE/unsigned" && zip -qry -X "$DIST/CardAtlas-unsigned.ipa" Payload)

for ipa in "$DIST/CardAtlas.ipa" \
           "$DIST/CardAtlas-hotd0g-only.ipa" \
           "$DIST/CardAtlas-trollstore.tipa" \
           "$DIST/CardAtlas-unsigned.ipa"; do
    unzip -tqq "$ipa"
done

(cd "$DIST" && shasum -a 256 \
    CardAtlas.ipa \
    CardAtlas-hotd0g-only.ipa \
    CardAtlas-trollstore.tipa \
    CardAtlas-unsigned.ipa > SHA256SUMS.txt)

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")
sdk_name=$(/usr/libexec/PlistBuddy -c 'Print :DTSDKName' "$APP/Info.plist" 2>/dev/null || echo "unknown")
xcode_build=$(/usr/libexec/PlistBuddy -c 'Print :DTXcodeBuild' "$APP/Info.plist" 2>/dev/null || echo "unknown")
{
    echo "CardAtlas iOS $version ($build)"
    echo "Bundle ID: com.cardatlas.app"
    echo "App Group: group.com.cardatlas.app"
    echo "Built: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "Minimum iOS: $(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP/Info.plist")"
    echo "Architecture: arm64"
    echo "SDK: $sdk_name (Xcode $xcode_build)"
    echo
    echo "CardAtlas.ipa: App Group (worse_query first, hotd0g fallback; SideStore / AltStore)"
    echo "CardAtlas-hotd0g-only.ipa: no App Group (hotd0g only)"
    echo "CardAtlas-trollstore.tipa: no-sandbox direct access (TrollStore)"
    echo "CardAtlas-unsigned.ipa: raw unsigned IPA (no _CodeSignature)"
    echo
    cat "$DIST/SHA256SUMS.txt"
} > "$DIST/BUILD-INFO.txt"

echo
echo "Done:"
ls -lh "$DIST/CardAtlas.ipa" \
       "$DIST/CardAtlas-hotd0g-only.ipa" \
       "$DIST/CardAtlas-trollstore.tipa" \
       "$DIST/CardAtlas-unsigned.ipa" \
       "$DIST/SHA256SUMS.txt"
echo
cat "$DIST/BUILD-INFO.txt"
