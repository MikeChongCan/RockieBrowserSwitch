#!/usr/bin/env bash
# Local release: build, sign (Developer ID), notarize (asc), Sparkle-sign, publish to GitHub Releases.
# Usage: scripts/release.sh [patch|minor|major|X.Y.Z]   (default: patch)
# Env overrides: ASC_PROFILE, SIGN_IDENTITY, TEAM_ID, GH_USER, GH_REPO, SPARKLE_BIN, SPARKLE_ACCOUNT, SKIP_PUSH=1
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="RockieBrowserSwitch"
SCHEME="BrowserClutch"
PROJECT="BrowserClutch.xcodeproj"
PBXPROJ="$PROJECT/project.pbxproj"
ASC_PROFILE="${ASC_PROFILE:-default}"
TEAM_ID="${TEAM_ID:-DH5UQL44AR}"
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application: RockieStar Inc. ($TEAM_ID)}"
GH_USER="${GH_USER:-MikeChongCan}"
GH_REPO="${GH_REPO:-MikeChongCan/RockieBrowserSwitch}"
SPARKLE_BIN="${SPARKLE_BIN:-$HOME/.local/share/sparkle/bin}"
SPARKLE_ACCOUNT="${SPARKLE_ACCOUNT:-RockieBrowserSwitch}"
MIN_MACOS="14.0"

die() { echo "error: $*" >&2; exit 1; }
step() { echo; echo "==> $*"; }

# --- preflight ---
command -v asc >/dev/null || die "asc not installed"
command -v gh >/dev/null || die "gh not installed"
[ -x "$SPARKLE_BIN/sign_update" ] || die "Sparkle tools missing in $SPARKLE_BIN (download Sparkle 2.x and extract bin/ there)"
security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY" || die "signing identity not found: $SIGN_IDENTITY"
[ -z "$(git status --porcelain)" ] || die "working tree not clean"
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || die "release from main only"
GH_TOKEN="$(gh auth token -u "$GH_USER")" || die "gh not logged in as $GH_USER"
export GH_TOKEN

# --- version ---
CURRENT=$(grep -m1 'MARKETING_VERSION' "$PBXPROJ" | sed 's/.*= //; s/;//')
BUMP="${1:-patch}"
IFS='.' read -r MA MI PA <<<"$CURRENT"
case "$BUMP" in
  patch) VERSION="$MA.$MI.$((PA + 1))" ;;
  minor) VERSION="$MA.$((MI + 1)).0" ;;
  major) VERSION="$((MA + 1)).0.0" ;;
  [0-9]*.[0-9]*.[0-9]*) VERSION="$BUMP" ;;
  *) die "bad argument: $BUMP" ;;
esac
IFS='.' read -r MA MI PA <<<"$VERSION"
BUILD=$((MA * 10000 + MI * 100 + PA))
TAG="v$VERSION"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG exists"
echo "Release $APP_NAME $CURRENT -> $VERSION (build $BUILD)"

sed -i '' "s/MARKETING_VERSION = .*/MARKETING_VERSION = $VERSION;/; s/CURRENT_PROJECT_VERSION = .*/CURRENT_PROJECT_VERSION = $BUILD;/" "$PBXPROJ"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" BrowserClutch/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" BrowserClutch/Info.plist

restore() { git checkout -- "$PBXPROJ" BrowserClutch/Info.plist 2>/dev/null || true; }
trap 'echo "release failed; version files restored"; restore' ERR

OUT="build/release-$VERSION"
rm -rf "$OUT"; mkdir -p "$OUT"
ARCHIVE="$OUT/$APP_NAME.xcarchive"
APP="$OUT/$APP_NAME.app"
ZIP="$OUT/$APP_NAME-$VERSION.zip"
DMG="$OUT/$APP_NAME-$VERSION.dmg"

notarize() {
  local f="$1" out status
  out=$(asc --profile "$ASC_PROFILE" notarization submit --file "$f" --wait --timeout 1h)
  echo "$out"
  status=$(echo "$out" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); print((d.get("status") or d.get("data",{}).get("attributes",{}).get("status") or "").lower())' 2>/dev/null || true)
  [ "$status" = "accepted" ] || die "notarization not accepted for $f (status: ${status:-unknown})"
}

step "Archive"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -archivePath "$ARCHIVE" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM="$TEAM_ID" \
  OTHER_CODE_SIGN_FLAGS="--timestamp --options=runtime" \
  archive -quiet

step "Export (developer-id)"
cat >"$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>destination</key><string>export</string>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>$SIGN_IDENTITY</string>
  <key>teamID</key><string>$TEAM_ID</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT" -exportOptionsPlist "$OUT/ExportOptions.plist" -quiet
codesign --verify --deep --strict "$APP"

step "Notarize app (asc profile: $ASC_PROFILE)"
ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
notarize "$OUT/notarize.zip"
rm "$OUT/notarize.zip"
xcrun stapler staple "$APP"

step "Sparkle zip + EdDSA signature"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
SIG_ATTRS=$("$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" "$ZIP")
echo "$SIG_ATTRS"

step "DMG"
mkdir -p "$OUT/dmg"
cp -R "$APP" "$OUT/dmg/"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$OUT/dmg" -ov -format UDZO "$DMG" -quiet
rm -rf "$OUT/dmg"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

step "appcast.xml"
DOWNLOAD_URL="https://github.com/$GH_REPO/releases/download/$TAG/$APP_NAME-$VERSION.zip"
PUB_DATE=$(LC_ALL=C date -u +"%a, %d %b %Y %H:%M:%S +0000")
cat >"$OUT/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>$APP_NAME Updates</title>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$PUB_DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_MACOS</sparkle:minimumSystemVersion>
      <enclosure url="$DOWNLOAD_URL" type="application/octet-stream" $SIG_ATTRS />
    </item>
  </channel>
</rss>
EOF
cat "$OUT/appcast.xml"

trap - ERR
if [ "${SKIP_PUSH:-0}" = "1" ]; then
  echo "SKIP_PUSH=1: artifacts in $OUT; version files left modified, not committed."
  exit 0
fi

step "Commit, tag, push"
git add "$PBXPROJ" BrowserClutch/Info.plist
git commit -m "Release $TAG" -m "cosigned by OpenAI Codex at M5 Max"
git tag -a "$TAG" -m "Release $TAG"
git -c credential.helper= -c "credential.helper=!f(){ echo username=$GH_USER; echo password=\$GH_TOKEN; }; f" push origin main "$TAG"

step "GitHub release"
PREV_TAG=$(git describe --tags --abbrev=0 "$TAG^" 2>/dev/null || true)
gh release create "$TAG" -R "$GH_REPO" --title "$APP_NAME $TAG" --generate-notes \
  ${PREV_TAG:+--notes-start-tag "$PREV_TAG"} \
  "$DMG" "$ZIP" "$OUT/appcast.xml"

echo
echo "Done: https://github.com/$GH_REPO/releases/tag/$TAG"
