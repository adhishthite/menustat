#!/usr/bin/env bash
# Shared layout for local and Developer ID bundles.

readonly APP_NAME="MenuStat"
readonly APP_EXECUTABLE_NAME="MenuStatApp"
readonly CLI_NAME="menustat"
readonly BUNDLE_ID="com.adhishthite.MenuStat"
readonly MIN_SYSTEM_VERSION="26.0"

require_supported_platform() {
  if [[ "$(uname -sm)" != "Darwin arm64" ]] || [[ "$(sw_vers -productVersion | cut -d. -f1)" -lt "${MIN_SYSTEM_VERSION%%.*}" ]]; then
    echo "MenuStat requires macOS ${MIN_SYSTEM_VERSION%%.*} or later on Apple Silicon." >&2
    return 1
  fi
}

build_bundle_products() {
  # `make verify` passes the flags `make strict` used. Different flags force a full recompile.
  local -a flags=()
  read -ra flags <<<"${SWIFT_BUILD_FLAGS:-}"
  swift build -c release ${flags[@]+"${flags[@]}"} --product "$APP_EXECUTABLE_NAME" >&2
  swift build -c release ${flags[@]+"${flags[@]}"} --product "$CLI_NAME" >&2
}

write_info_plist() {
  local plist="$1" marketing_version="$2" build_number="$3"

  cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleExecutable</key>
  <string>$APP_EXECUTABLE_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0</string>
  <key>CFBundleVersion</key>
  <string>0</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSArchitecturePriority</key>
  <array>
    <string>arm64</string>
  </array>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright $(date +%Y) Adhish Thite. All rights reserved.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST
  /usr/bin/plutil -replace CFBundleShortVersionString -string "$marketing_version" "$plist"
  /usr/bin/plutil -replace CFBundleVersion -string "$build_number" "$plist"
}

assemble_bundle() {
  local bundle="$1" bin_dir="$2" icon="$3" marketing_version="$4" build_number="$5"
  local contents="$bundle/Contents"

  mkdir -p "$contents/MacOS" "$contents/Resources"
  /usr/bin/install -m 755 "$bin_dir/$APP_EXECUTABLE_NAME" "$contents/MacOS/$APP_EXECUTABLE_NAME"
  /usr/bin/install -m 755 "$bin_dir/$CLI_NAME" "$contents/MacOS/$CLI_NAME"
  /usr/bin/install -m 644 "$icon" "$contents/Resources/AppIcon.icns"
  write_info_plist "$contents/Info.plist" "$marketing_version" "$build_number"
}
