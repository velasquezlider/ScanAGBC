#!/usr/bin/env bash
set -euo pipefail

# Android APK per ABI (smaller downloads)
flutter build apk --release \
  --split-per-abi \
  --obfuscate \
  --split-debug-info=build/debug-info \
  --tree-shake-icons

# Android App Bundle (Play Store)
flutter build appbundle --release \
  --obfuscate \
  --split-debug-info=build/debug-info \
  --tree-shake-icons
