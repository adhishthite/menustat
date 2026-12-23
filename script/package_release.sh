#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=script/bundle_common.sh
source "$ROOT_DIR/script/bundle_common.sh"

TEAM_ID="${TEAM_ID:-}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-}"
MARKETING_VERSION="${MARKETING_VERSION:-0.5.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

require_supported_platform
cd "$ROOT_DIR"
DIST_DIR="$ROOT_DIR/dist"
WORK_DIR="$DIST_DIR/work"
APP_BUNDLE="$WORK_DIR/$APP_NAME.app"
APP_CLI_BINARY="$APP_BUNDLE/Contents/MacOS/$CLI_NAME"
CLI_WORK_DIR="$WORK_DIR/cli"
CLI_BINARY="$CLI_WORK_DIR/$CLI_NAME"
CLI_README="$CLI_WORK_DIR/README.txt"
ZIP_PATH="$DIST_DIR/$APP_NAME-$MARKETING_VERSION.zip"
DMG_PATH="$DIST_DIR/$APP_NAME-$MARKETING_VERSION.dmg"
CLI_TARBALL_PATH="$DIST_DIR/$CLI_NAME-$MARKETING_VERSION-macos-arm64.tar.gz"
CLI_ZIP_PATH="$DIST_DIR/MenuStatCLI.zip"
NOTARY_ZIP_PATH="$WORK_DIR/$APP_NAME-notary.zip"

require_signing_identity() {
  if [[ -z "$SIGNING_IDENTITY" && -n "$TEAM_ID" ]]; then
    SIGNING_IDENTITY="$(
      /usr/bin/security find-identity -v -p codesigning |
        /usr/bin/sed -nE "s/.*\"(Developer ID Application: .+ \\($TEAM_ID\\))\".*/\\1/p" |
        /usr/bin/head -n 1
    )"
  fi

  if [[ -z "$SIGNING_IDENTITY" ]]; then
    echo "Missing signing configuration." >&2
    echo "Set SIGNING_IDENTITY, or set TEAM_ID so the script can find a Developer ID Application identity." >&2
    exit 1
  fi

  if ! /usr/bin/security find-identity -v -p codesigning | /usr/bin/grep -F -- "$SIGNING_IDENTITY" >/dev/null; then
    echo "Missing signing identity: $SIGNING_IDENTITY" >&2
    echo "Open Xcode > Settings > Accounts > Manage Certificates and add Developer ID Application." >&2
    exit 1
  fi
}

package_zip() {
  local output_path="$1"
  rm -f "$output_path"
  COPYFILE_DISABLE=1 /usr/bin/ditto -c -k --keepParent --norsrc "$APP_BUNDLE" "$output_path"
}

package_cli_zip() {
  local output_path="$1"
  rm -f "$output_path"
  COPYFILE_DISABLE=1 /usr/bin/ditto -c -k --norsrc "$CLI_WORK_DIR" "$output_path"
}

detach_image_devices() {
  local image_path="$1"
  local devices

  devices="$(
    /usr/bin/hdiutil info |
      /usr/bin/awk -v image="$image_path" '
        $1 == "image-path" {
          current = substr($0, index($0, ":") + 2)
          in_image = (current == image)
          next
        }
        /^=+/ { in_image = 0 }
        in_image && $1 ~ /^\/dev\/disk/ { print $1 }
      '
  )"

  while IFS= read -r device; do
    [[ -n "$device" ]] && /usr/bin/hdiutil detach "$device" >/dev/null 2>&1 || true
  done <<<"$devices"
}

write_cli_readme() {
  cat >"$CLI_README" <<README
MenuStat CLI $MARKETING_VERSION

Requires macOS 26 or later on Apple Silicon.

Install:
  mkdir -p ~/.local/bin
  install -m 755 menustat ~/.local/bin/menustat
  Add ~/.local/bin to PATH if needed.

Examples:
  menustat
  menustat snapshot
  menustat snapshot --json --instant
  menustat top --by impact --limit 5 --json
  menustat fans --json

The CLI is observe-only. It reads the same Apple Silicon telemetry as MenuStat.app
but does not launch, quit, or configure the menu-bar app.
README
}

submit_for_notarization() {
  local artifact_path="$1"
  local artifact_name
  artifact_name="$(basename "$artifact_path")"

  if [[ -z "$TEAM_ID" ]]; then
    echo "Missing TEAM_ID for notarization." >&2
    exit 1
  fi

  echo "Submitting $artifact_name to Apple notary service with keychain profile: $NOTARY_PROFILE"
  /usr/bin/xcrun notarytool submit "$artifact_path" \
    --keychain-profile "$NOTARY_PROFILE" \
    --team-id "$TEAM_ID" \
    --wait
}

package_dmg() {
  local output_path="$1"
  local dmg_root="$WORK_DIR/dmg-root"

  rm -rf "$dmg_root"
  rm -f "$output_path"
  mkdir -p "$dmg_root"
  /usr/bin/ditto "$APP_BUNDLE" "$dmg_root/$APP_NAME.app"
  /bin/ln -s /Applications "$dmg_root/Applications"

  /usr/bin/hdiutil create \
    -volname "$APP_NAME $MARKETING_VERSION" \
    -srcfolder "$dmg_root" \
    -ov \
    -format UDZO \
    "$output_path"

  for attempt in 1 2 3; do
    if /usr/bin/hdiutil verify "$output_path"; then
      return
    fi
    detach_image_devices "$output_path"
    sleep "$attempt"
  done

  detach_image_devices "$output_path"
  /usr/bin/hdiutil verify "$output_path"
}

sign_dmg() {
  local dmg_path="$1"

  echo "Signing DMG with $SIGNING_IDENTITY"
  /usr/bin/codesign \
    --force \
    --timestamp \
    --sign "$SIGNING_IDENTITY" \
    "$dmg_path"
}

require_signing_identity

echo "Building $APP_NAME $MARKETING_VERSION ($BUILD_NUMBER) for arm64"
build_bundle_products
BIN_DIR="$(swift build -c release --show-bin-path)"
rm -rf "$WORK_DIR"
mkdir -p "$CLI_WORK_DIR"
rm -f "$ZIP_PATH" "$DMG_PATH" "$CLI_TARBALL_PATH" "$CLI_ZIP_PATH"

assemble_bundle "$APP_BUNDLE" "$BIN_DIR" "$ROOT_DIR/Resources/AppIcon.icns" "$MARKETING_VERSION" "$BUILD_NUMBER"
/usr/bin/install -m 755 "$APP_CLI_BINARY" "$CLI_BINARY"
write_cli_readme

echo "Signing CLI with $SIGNING_IDENTITY"
/usr/bin/codesign \
  --force \
  --options runtime \
  --timestamp \
  --sign "$SIGNING_IDENTITY" \
  "$CLI_BINARY"

/usr/bin/codesign \
  --force \
  --options runtime \
  --timestamp \
  --sign "$SIGNING_IDENTITY" \
  "$APP_CLI_BINARY"

echo "Signing with $SIGNING_IDENTITY"
/usr/bin/codesign \
  --force \
  --options runtime \
  --timestamp \
  --sign "$SIGNING_IDENTITY" \
  "$APP_BUNDLE"

echo "Verifying signature"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
/usr/bin/codesign --verify --strict --verbose=2 "$CLI_BINARY"

if [[ -n "$NOTARY_PROFILE" ]]; then
  package_zip "$NOTARY_ZIP_PATH"
  submit_for_notarization "$NOTARY_ZIP_PATH"

  echo "Stapling notarization ticket to app"
  /usr/bin/xcrun stapler staple "$APP_BUNDLE"
  /usr/sbin/spctl --assess --type execute --verbose "$APP_BUNDLE"
  rm -f "$NOTARY_ZIP_PATH"

  package_cli_zip "$CLI_ZIP_PATH"
  submit_for_notarization "$CLI_ZIP_PATH"
  /usr/bin/codesign --verify --strict --verbose=2 "$CLI_BINARY"
else
  echo "Skipping notarization because NOTARY_PROFILE is not set."
  echo "After storing credentials, rerun with: NOTARY_PROFILE=<profile> make package-release"
  package_cli_zip "$CLI_ZIP_PATH"
fi

COPYFILE_DISABLE=1 /usr/bin/tar -czf "$CLI_TARBALL_PATH" -C "$CLI_WORK_DIR" "$CLI_NAME" README.txt
package_zip "$ZIP_PATH"
package_dmg "$DMG_PATH"
sign_dmg "$DMG_PATH"

if [[ -n "$NOTARY_PROFILE" ]]; then
  submit_for_notarization "$DMG_PATH"
  echo "Stapling notarization ticket to DMG"
  /usr/bin/xcrun stapler staple "$DMG_PATH"
  /usr/sbin/spctl --assess --type open --context context:primary-signature --verbose "$DMG_PATH"
fi

echo "Release app: $APP_BUNDLE"
echo "Release CLI: $CLI_BINARY"
echo "Release zip: $ZIP_PATH"
echo "Release CLI tarball: $CLI_TARBALL_PATH"
echo "Release CLI zip: $CLI_ZIP_PATH"
echo "Release dmg: $DMG_PATH"
