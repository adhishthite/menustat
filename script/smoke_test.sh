#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -ne 1 ]]; then
  echo "usage: $0 <bundle-path>" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=script/bundle_common.sh
source "$SCRIPT_DIR/bundle_common.sh"

bundle="$1"
plist="$bundle/Contents/Info.plist"
app="$bundle/Contents/MacOS/$APP_EXECUTABLE_NAME"
cli="$bundle/Contents/MacOS/$CLI_NAME"

assert_equal() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$actual" != "$expected" ]]; then
    echo "$label: expected '$expected', got '$actual'." >&2
    exit 1
  fi
}

assert_equal CFBundleExecutable "$APP_EXECUTABLE_NAME" "$(/usr/bin/plutil -extract CFBundleExecutable raw "$plist")"
assert_equal LSMinimumSystemVersion "$MIN_SYSTEM_VERSION" "$(/usr/bin/plutil -extract LSMinimumSystemVersion raw "$plist")"
for binary in "$app" "$cli"; do
  if [[ ! -x "$binary" ]]; then
    echo "Missing executable: $binary" >&2
    exit 1
  fi
  assert_equal "$binary architecture" arm64 "$(/usr/bin/lipo -archs "$binary")"
done
/usr/bin/codesign --verify --deep --strict "$bundle"

"$cli" --help >/dev/null
snapshot_schema="$("$cli" snapshot --json --instant | /usr/bin/plutil -extract schema_version raw -)"
fans_schema="$("$cli" fans --json | /usr/bin/plutil -extract schema_version raw -)"
assert_equal "snapshot schema_version" 2 "$snapshot_schema"
assert_equal "fans schema_version" 2 "$fans_schema"

echo "Bundle smoke test passed: $bundle"
