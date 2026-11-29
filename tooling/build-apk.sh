#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"

if ! command -v flutter >/dev/null 2>&1; then
  echo "[ERROR] 未检测到 flutter 命令，请先安装 Flutter SDK (>= 3.27) 与 Android SDK。" >&2
  exit 1
fi

cd "$APP_DIR"
if [ ! -d "android" ]; then
  echo "[AGY-GO] 正在生成 Android 宿主工程..."
  flutter create --platforms=android --org dev.agygo --project-name agy_go .
fi

echo "[AGY-GO] 同步 Kotlin PRoot 运行时原生代码..."
mkdir -p android/app/src/main/kotlin/dev/agygo/runtime
cp -r android-native/kotlin/dev/agygo/runtime/* android/app/src/main/kotlin/dev/agygo/runtime/

flutter pub get
dart run flutter_launcher_icons || true
flutter analyze
flutter build apk --release
echo "[AGY-GO] 构建完成: $APP_DIR/build/app/outputs/flutter-apk/app-release.apk"
