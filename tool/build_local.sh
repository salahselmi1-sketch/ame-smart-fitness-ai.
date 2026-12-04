#!/usr/bin/env bash
# Local build (requires Flutter SDK ≥ 3.32 and Android SDK / JDK 17).
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -m pytest reference/tests -q
flutter create --org com.ame --project-name ame_smart_fitness_ai --platforms=android,ios .
rm -f test/widget_test.dart
python3 tool/patch_android.py .
flutter pub get || flutter pub upgrade --major-versions
flutter analyze --no-fatal-infos --no-fatal-warnings || true
flutter test
flutter build apk --release
flutter build appbundle --release
ls -l build/app/outputs/flutter-apk/app-release.apk build/app/outputs/bundle/release/app-release.aab
