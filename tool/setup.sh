#!/usr/bin/env bash
# One-time setup on macOS or Linux, from the repository root:  tool/setup.sh
# Creates the Android and iOS projects if they are missing, applies the platform settings,
# then fixes, formats, analyzes and tests. Commit what it creates or changes.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ ! -f android/app/build.gradle.kts && ! -f android/app/build.gradle ]]; then
  echo "==> flutter create (Android and iOS projects)"
  flutter create --org com.deafference --project-name deafference_mobile --platforms android,ios .
fi
echo "==> Platform settings"; dart run tool/configure_platforms.dart
echo "==> Dependencies";      flutter pub get
echo "==> dart fix";          dart fix --apply
echo "==> Format";            dart format lib test tool
echo "==> Analyze";           flutter analyze
echo "==> Tests";             flutter test
echo "Setup done. Review git status, then commit."
