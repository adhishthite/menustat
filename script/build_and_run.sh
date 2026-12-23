#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "usage: $0 [run|debug|logs|bundle|quit]" >&2
  exit 2
}

[[ "$#" -le 1 ]] || usage
MODE="${1-run}"
case "$MODE" in
  run|debug|logs|bundle|quit) ;;
  *) usage ;;
esac

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=script/bundle_common.sh
source "$ROOT_DIR/script/bundle_common.sh"

quit_running_app() {
  local name matches pid executable plist identifier status
  local deadline pending
  local -a stopping=()

  for name in "$APP_EXECUTABLE_NAME" "$APP_NAME"; do
    if matches="$(/usr/bin/pgrep -u "$(id -u)" -x "$name")"; then
      while IFS= read -r pid; do
        executable="$(/bin/ps -ww -p "$pid" -o comm=)" || continue
        [[ "$executable" == /*.app/Contents/MacOS/"$name" ]] || continue

        plist="${executable%/MacOS/*}/Info.plist"
        identifier="$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist" 2>/dev/null)" || continue
        [[ "$identifier" == "$BUNDLE_ID" ]] || continue
        [[ "$(/bin/ps -ww -p "$pid" -o comm=)" == "$executable" ]] || continue

        if ! kill -TERM "$pid" && [[ "$(/bin/ps -ww -p "$pid" -o comm=)" == "$executable" ]]; then
          echo "Could not quit $executable (PID $pid)." >&2
          return 1
        fi
        stopping+=("$pid")
      done <<< "$matches"
    else
      status=$?
      if [[ "$status" -ne 1 ]]; then
        echo "Could not look up running $name processes." >&2
        return "$status"
      fi
    fi
  done

  deadline=$((SECONDS + 5))
  while true; do
    pending=()
    for pid in "${stopping[@]+"${stopping[@]}"}"; do
      if /bin/ps -p "$pid" -o pid= >/dev/null; then
        pending+=("$pid")
      fi
    done
    [[ "${#pending[@]}" -gt 0 ]] || return 0
    if (( SECONDS >= deadline )); then
      echo "MenuStat did not quit within 5 seconds (PID(s): ${pending[*]})." >&2
      return 1
    fi
    stopping=("${pending[@]}")
    sleep 0.1
  done
}

if [[ "$MODE" == quit ]]; then
  quit_running_app
  exit
fi

require_supported_platform
cd "$ROOT_DIR"

APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"
STAGING_DIR="$ROOT_DIR/.build/bundle"
STAGING_BUNDLE="$STAGING_DIR/$APP_NAME.app"

if [[ -z "${MARKETING_VERSION:-}" ]]; then
  MARKETING_VERSION="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)"
fi
MARKETING_VERSION="${MARKETING_VERSION:-0.5.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

build_bundle_products
BIN_DIR="$(swift build -c release --show-bin-path)"
mkdir -p "$STAGING_DIR"
FRESH_DIR="$(mktemp -d "$STAGING_DIR/.stage.XXXXXX")"
trap 'rm -rf -- "$FRESH_DIR"' EXIT
FRESH_BUNDLE="$FRESH_DIR/$APP_NAME.app"
assemble_bundle "$FRESH_BUNDLE" "$BIN_DIR" "$ROOT_DIR/Resources/AppIcon.icns" "$MARKETING_VERSION" "$BUILD_NUMBER"
/usr/bin/codesign --force --deep --sign - "$FRESH_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$FRESH_BUNDLE"
rm -rf -- "$STAGING_BUNDLE"
mv -- "$FRESH_BUNDLE" "$STAGING_DIR/"

if [[ "$MODE" == bundle ]]; then
  printf '%s\n' "$STAGING_BUNDLE"
  exit
fi

quit_running_app
rm -rf -- "$APP_BUNDLE"
mv -- "$STAGING_BUNDLE" "$ROOT_DIR/"

case "$MODE" in
  run)
    /usr/bin/open -n "$APP_BUNDLE"
    ;;
  debug)
    lldb -- "$APP_BUNDLE/Contents/MacOS/$APP_EXECUTABLE_NAME"
    ;;
  logs)
    /usr/bin/open -n "$APP_BUNDLE"
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_EXECUTABLE_NAME\""
    ;;
esac
