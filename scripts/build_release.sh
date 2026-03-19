#!/usr/bin/env bash
set -euo pipefail

# Always run from project root, even if script is invoked from another folder.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_ROOT}"

# Release signing comes from android/key.properties via Gradle config.
if [[ ! -f "android/key.properties" ]]; then
  echo "Error: android/key.properties no existe."
  echo "Configura tu keystore antes de generar release."
  exit 1
fi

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
