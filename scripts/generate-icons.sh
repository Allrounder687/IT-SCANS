#!/usr/bin/env bash
# Regenerate platform launcher icons and native splash assets from assets/icon/.
set -euo pipefail

flutter pub get

# flutter_launcher_icons 0.14.4 rewrites unrelated ASSETCATALOG settings.
# The project already selects AppIcon, so keep the original Xcode config.
(
  project=ios/Runner.xcodeproj/project.pbxproj
  backup=$(mktemp)
  cp "$project" "$backup"
  trap 'cp "$backup" "$project"; rm -f "$backup"' EXIT
  dart run flutter_launcher_icons
)

dart run flutter_native_splash:create
echo "Launcher icons and splash screens regenerated."
