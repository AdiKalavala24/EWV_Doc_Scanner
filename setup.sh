#!/usr/bin/env bash
# Bootstraps the iOS Flutter project: scaffolds Xcode project via `flutter create`,
# installs the staged Swift Runner files, merges Info.plist keys, registers
# DocAnalyzer.swift in the Xcode target, bumps the deployment target, and runs
# pub get + pod install. Idempotent: safe to re-run.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAGE="$ROOT/tool/ios_runner"
IOS_DEPLOYMENT_TARGET="17.0"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

# -- 1. environment sanity ---------------------------------------------------
[[ "$(uname -s)" == "Darwin" ]] || die "setup.sh must run on macOS (Xcode + Flutter required)."
command -v flutter >/dev/null   || die "flutter not found on PATH."
command -v ruby    >/dev/null   || die "ruby not found on PATH."
[[ -d "$STAGE" ]]               || die "Missing staging dir: $STAGE"

# -- 2. clean prior SwiftPM stub --------------------------------------------
if [[ -f "$ROOT/ios/Package.swift" ]]; then
  log "Removing legacy SwiftPM stub in ios/"
  rm -rf "$ROOT/ios/Package.swift" \
         "$ROOT/ios/Sources" \
         "$ROOT/ios/Tests" \
         "$ROOT/ios/.build" \
         "$ROOT/ios/DocAnalyzer.swift"
  # Drop the SwiftPM .gitignore so flutter create can write its own.
  [[ -f "$ROOT/ios/.gitignore" ]] && rm -f "$ROOT/ios/.gitignore"
fi

# -- 3. scaffold via flutter create -----------------------------------------
if [[ ! -d "$ROOT/ios/Runner.xcodeproj" ]]; then
  log "Running flutter create to scaffold ios/Runner.xcodeproj"
  (cd "$ROOT" && flutter create --platforms=ios -i swift --project-name mobile_document_scanner .)
else
  log "ios/Runner.xcodeproj already exists — skipping flutter create"
fi

# -- 4. install staged Swift files into ios/Runner/ --------------------------
log "Copying staged Runner files"
cp "$STAGE/AppDelegate.swift" "$ROOT/ios/Runner/AppDelegate.swift"
cp "$STAGE/DocAnalyzer.swift" "$ROOT/ios/Runner/DocAnalyzer.swift"

# -- 5. merge Info.plist additions via PlistBuddy ---------------------------
PLIST="$ROOT/ios/Runner/Info.plist"
PB=/usr/libexec/PlistBuddy
log "Merging Info.plist keys"

set_string() {
  local key="$1" value="$2"
  if $PB -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
    $PB -c "Set :$key $value" "$PLIST"
  else
    $PB -c "Add :$key string $value" "$PLIST"
  fi
}
set_bool() {
  local key="$1" value="$2"
  if $PB -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
    $PB -c "Set :$key $value" "$PLIST"
  else
    $PB -c "Add :$key bool $value" "$PLIST"
  fi
}

set_string "NSPhotoLibraryUsageDescription"     "Pick a document image or PDF to scan."
set_string "NSCameraUsageDescription"           "Capture a document to scan with on-device OCR."
set_string "NSDocumentsFolderUsageDescription"  "Read documents to scan."
set_bool   "UIFileSharingEnabled"               "true"
set_bool   "LSSupportsOpeningDocumentsInPlace"  "true"

# -- 6. register DocAnalyzer.swift in the Xcode target ----------------------
log "Registering DocAnalyzer.swift with Runner target"
# Use the xcodeproj Ruby gem (bundled with CocoaPods). Install if missing.
if ! ruby -e "require 'xcodeproj'" 2>/dev/null; then
  log "Installing xcodeproj gem (may prompt for sudo)"
  gem install --user-install xcodeproj || sudo gem install xcodeproj
fi

ruby - <<'RUBY'
require 'xcodeproj'

project_path = File.join(Dir.pwd, 'ios', 'Runner.xcodeproj')
project = Xcodeproj::Project.open(project_path)
target  = project.targets.find { |t| t.name == 'Runner' } or abort "Runner target not found"
group   = project.main_group['Runner'] or abort "Runner group not found"

file_name = 'DocAnalyzer.swift'
unless group.files.any? { |f| f.path == file_name }
  ref = group.new_reference(file_name)
  target.add_file_references([ref])
  puts "  + added #{file_name} to Runner target"
else
  puts "  = #{file_name} already in Runner group"
end

project.save
RUBY

# -- 7. bump iOS deployment target ------------------------------------------
log "Setting IPHONEOS_DEPLOYMENT_TARGET=$IOS_DEPLOYMENT_TARGET"
ruby - "$IOS_DEPLOYMENT_TARGET" <<'RUBY'
require 'xcodeproj'
target_version = ARGV[0]
project = Xcodeproj::Project.open(File.join(Dir.pwd, 'ios', 'Runner.xcodeproj'))
project.build_configurations.each do |c|
  c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = target_version
end
project.targets.each do |t|
  t.build_configurations.each do |c|
    c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = target_version
    c.build_settings['SWIFT_VERSION'] ||= '5.0'
  end
end
project.save
RUBY

PODFILE="$ROOT/ios/Podfile"
if [[ -f "$PODFILE" ]]; then
  # Uncomment and pin the `platform :ios` line.
  if grep -qE "^\s*#\s*platform :ios" "$PODFILE"; then
    sed -i.bak -E "s|^\s*#\s*platform :ios.*|platform :ios, '$IOS_DEPLOYMENT_TARGET'|" "$PODFILE"
  elif grep -qE "^\s*platform :ios" "$PODFILE"; then
    sed -i.bak -E "s|^\s*platform :ios.*|platform :ios, '$IOS_DEPLOYMENT_TARGET'|" "$PODFILE"
  else
    printf "\nplatform :ios, '%s'\n" "$IOS_DEPLOYMENT_TARGET" >> "$PODFILE"
  fi
  rm -f "$PODFILE.bak"
fi

# -- 8. pub get + pod install -----------------------------------------------
log "flutter pub get"
(cd "$ROOT" && flutter pub get)

log "pod install"
(cd "$ROOT/ios" && pod install)

# -- 9. done ----------------------------------------------------------------
cat <<EOF

\033[1;32mSetup complete.\033[0m

Next:
  1. open ios/Runner.xcworkspace
  2. Select an iOS 26.3 simulator
  3. Run (Cmd-R)
  4. Tap "Pick PDF or image to scan" and select a PDF or image

To re-scaffold from scratch: rm -rf ios/Runner.xcodeproj ios/Runner ios/Pods && ./setup.sh
EOF
