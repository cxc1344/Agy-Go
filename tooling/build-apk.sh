#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
DIST_DIR="$ROOT_DIR/dist"
FLUTTER_VERSION_REQUIRED="3.50.1"

command -v flutter >/dev/null 2>&1 || { echo "[ERROR] Flutter SDK not found" >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo "[ERROR] Node.js is required for bridge tests" >&2; exit 1; }
command -v java >/dev/null 2>&1 || { echo "[ERROR] Java 17-25 is required" >&2; exit 1; }
[[ -n "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}" ]] || { echo "[ERROR] Set ANDROID_HOME or ANDROID_SDK_ROOT" >&2; exit 1; }

JAVA_MAJOR="$(java -version 2>&1 | python3 -c 'import re,sys; s=sys.stdin.read(); m=re.search(r"version \"(\d+)(?:\.(\d+))?",s); print(m.group(1) if m and m.group(1)!="1" else (m.group(2) if m else "0"))')"
(( JAVA_MAJOR >= 17 && JAVA_MAJOR <= 25 )) || { echo "[ERROR] Java $JAVA_MAJOR is unsupported; use Java 17-25" >&2; exit 1; }
FLUTTER_VERSION="$(flutter --version --machine | python3 -c 'import json,sys; print(json.load(sys.stdin)["frameworkVersion"])')"
[[ "$FLUTTER_VERSION" == "$FLUTTER_VERSION_REQUIRED" ]] || echo "[WARN] Verified with Flutter $FLUTTER_VERSION_REQUIRED; current is $FLUTTER_VERSION"

# The 87 MB rootfs image ships as a GitHub Release asset instead of a git blob.
# Fetch it when absent; the sha256 check below verifies it against the
# committed rootfs.sha256 before anything is built from it.
ROOTFS_ASSET_URL="https://github.com/cxc1344/Agy-Go/releases/download/v1.1.0-runtime/rootfs.tar.gz"
if [[ ! -f "$APP_DIR/assets/runtime/rootfs.tar.gz" ]]; then
  echo "[AGY-GO] rootfs.tar.gz missing; downloading release asset"
  curl -fL --retry 3 -o "$APP_DIR/assets/runtime/rootfs.tar.gz" "$ROOTFS_ASSET_URL"
fi

for file in rootfs.tar.gz rootfs.sha256 manifest.json native-manifest.json; do
  [[ -f "$APP_DIR/assets/runtime/$file" ]] || { echo "[ERROR] Missing runtime asset: $file; run runtime/build-runtime.sh and runtime/build-native.sh" >&2; exit 1; }
done
(cd "$APP_DIR/assets/runtime" && sha256sum -c rootfs.sha256)
python3 - "$APP_DIR" <<'PY'
import hashlib, json, pathlib, sys, tarfile
app = pathlib.Path(sys.argv[1])
root = app.parent
manifest = json.loads((app / 'assets/runtime/native-manifest.json').read_text())
for name, metadata in manifest['libraries'].items():
    path = app / 'android-native/jniLibs' / manifest['abi'] / name
    if not path.is_file():
        raise SystemExit(f'Missing native library: {path}')
    raw = path.read_bytes()
    actual = hashlib.sha256(raw).hexdigest()
    if actual != metadata['sha256'] or len(raw) != metadata['bytes']:
        raise SystemExit(f'Native hash mismatch: {name}')
print('[AGY-GO] Runtime and native hashes verified')

sources = {path: f'opt/agy-go/bridge/{path.name}' for path in (root / 'runtime/bridge/agy-go-bridge').glob('*.mjs')}
sources[root / 'runtime/bridge/agy-go-bridge/package.json'] = 'opt/agy-go/bridge/package.json'
sources[root / 'runtime/install-agy-cli.sh'] = 'opt/agy-go/install-agy-cli.sh'
sources[root / 'runtime/runtime-supervisor.sh'] = 'opt/agy-go/runtime-supervisor.sh'
with tarfile.open(app / 'assets/runtime/rootfs.tar.gz', 'r:gz') as archive:
    for source, guest_path in sources.items():
        try:
            member = archive.getmember(f'./{guest_path}')
        except KeyError:
            member = archive.getmember(guest_path)
        packaged = archive.extractfile(member).read()
        if packaged != source.read_bytes():
            raise SystemExit(f'Stale rootfs payload: {guest_path}; run bash runtime/build-runtime.sh')
print('[AGY-GO] Packaged bridge and supervisor match current sources')
PY

cd "$APP_DIR"
if [[ ! -d android ]]; then
  flutter create --platforms=android --org dev.agygo --project-name agy_go .
fi

# Keep the generated Gradle wrapper, but replace every Agy-Go-owned source on
# every build so the APK cannot silently fall back to the v1.0 fake UI/runtime.
mkdir -p android/app/src/main/kotlin/dev/agygo/runtime android/app/src/main/kotlin/dev/agygo/agy_go android/app/src/main/res/xml
cp -a android-native/kotlin/dev/agygo/runtime/. android/app/src/main/kotlin/dev/agygo/runtime/
cp android-native/MainActivity.kt android/app/src/main/kotlin/dev/agygo/agy_go/MainActivity.kt
cp android-native/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
cp android-native/res/xml/agy_network_security.xml android/app/src/main/res/xml/agy_network_security.xml
cp android-native/build.gradle.kts android/app/build.gradle.kts
rm -rf android/app/src/main/jniLibs
mkdir -p android/app/src/main
cp -a android-native/jniLibs android/app/src/main/jniLibs

node --test "$ROOT_DIR/runtime/bridge/agy-go-bridge/server.test.mjs"
flutter pub get
dart run flutter_launcher_icons
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64

mkdir -p "$DIST_DIR"
APK_SOURCE="$APP_DIR/build/app/outputs/flutter-apk/app-release.apk"
APK_TARGET="$DIST_DIR/Agy-Go-v1.1.1-arm64-release.apk"
cp "$APK_SOURCE" "$APK_TARGET"
(cd "$DIST_DIR" && sha256sum "$(basename "$APK_TARGET")" > "$(basename "$APK_TARGET").sha256")
echo "[AGY-GO] Build complete: $APK_TARGET"
