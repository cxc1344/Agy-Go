#!/usr/bin/env bash
set -Eeuo pipefail

# Packages Termux's Android PRoot binaries as Android jniLibs. Versions and
# SHA-256 pins match the publicly documented DSH-Go runtime inputs.
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$ROOT_DIR/runtime/.native-build"
CACHE_DIR="$ROOT_DIR/runtime/.cache"
OUT_DIR="$ROOT_DIR/app/android-native/jniLibs/arm64-v8a"
LICENSE_DIR="$ROOT_DIR/app/assets/runtime/licenses"
REPO="https://packages.termux.dev/apt/termux-main"
PROOT_VERSION="5.1.107.102"
TALLOC_VERSION="2.5.0"
SHMEM_VERSION="0.7"

command -v patchelf >/dev/null || { echo "patchelf is required" >&2; exit 1; }
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR" "$CACHE_DIR" "$OUT_DIR" "$LICENSE_DIR"

fetch_verified() {
  local url="$1" name="$2" expected="$3" actual
  local dest="$CACHE_DIR/$name"
  if [[ ! -f "$dest" ]]; then
    curl -fL --retry 3 "$url" -o "$dest.part"
    mv "$dest.part" "$dest"
  fi
  actual="$(sha256sum "$dest" | cut -d' ' -f1)"
  [[ "$actual" == "$expected" ]] || { echo "SHA-256 mismatch: $name" >&2; rm -f "$dest"; exit 1; }
}

extract_deb() {
  local deb="$1" dest="$2"
  mkdir -p "$dest/package" "$dest/root"
  (cd "$dest/package" && ar x "$deb")
  tar -xf "$dest/package"/data.tar.* -C "$dest/root"
}

PROOT_DEB="proot_${PROOT_VERSION}_aarch64.deb"
TALLOC_DEB="libtalloc_${TALLOC_VERSION}_aarch64.deb"
SHMEM_DEB="libandroid-shmem_${SHMEM_VERSION}_aarch64.deb"
fetch_verified "$REPO/pool/main/p/proot/$PROOT_DEB" "$PROOT_DEB" "10a394b585c2fc2b2c8502544f4e5f1be581dc8bfff79e8ba62f16207423e030"
fetch_verified "$REPO/pool/main/libt/libtalloc/$TALLOC_DEB" "$TALLOC_DEB" "556591f43bb773ad8777e1a29522640866a55f95dab71914418b94a8c58ad5a7"
fetch_verified "$REPO/pool/main/liba/libandroid-shmem/$SHMEM_DEB" "$SHMEM_DEB" "0da3a24d558b93c92bcf8d611e0826a99ff96e396b148e6cdf33b47c47c57ff6"
extract_deb "$CACHE_DIR/$PROOT_DEB" "$WORK_DIR/proot"
extract_deb "$CACHE_DIR/$TALLOC_DEB" "$WORK_DIR/talloc"
extract_deb "$CACHE_DIR/$SHMEM_DEB" "$WORK_DIR/shmem"

PROOT_PREFIX="$WORK_DIR/proot/root/data/data/com.termux/files/usr"
TALLOC_PREFIX="$WORK_DIR/talloc/root/data/data/com.termux/files/usr"
SHMEM_PREFIX="$WORK_DIR/shmem/root/data/data/com.termux/files/usr"
cp "$PROOT_PREFIX/bin/proot" "$OUT_DIR/libproot.so"
cp "$PROOT_PREFIX/libexec/proot/loader" "$OUT_DIR/libproot-loader.so"
cp "$TALLOC_PREFIX/lib/libtalloc.so.$TALLOC_VERSION" "$OUT_DIR/libtalloc.so"
cp "$SHMEM_PREFIX/lib/libandroid-shmem.so" "$OUT_DIR/libandroid-shmem.so"

# APK libraries must end in .so, so align DT_NEEDED/SONAME with the packaged name.
patchelf --replace-needed libtalloc.so.2 libtalloc.so "$OUT_DIR/libproot.so"
patchelf --set-soname libtalloc.so "$OUT_DIR/libtalloc.so"
patchelf --remove-rpath "$OUT_DIR/libproot.so"
patchelf --remove-rpath "$OUT_DIR/libtalloc.so"
patchelf --remove-rpath "$OUT_DIR/libandroid-shmem.so"
chmod 0755 "$OUT_DIR"/*.so
readelf -h "$OUT_DIR/libproot.so" | grep -q 'AArch64'

python3 - "$TALLOC_PREFIX/include/talloc.h" "$LICENSE_DIR/libtalloc-notice.txt" <<'PY'
import sys
text = open(sys.argv[1], encoding='utf-8').read()
end = text.find('*/')
with open(sys.argv[2], 'w', encoding='utf-8') as output:
    output.write(text[:end + 2] if end >= 0 else text[:4000])
    output.write('\n')
PY
cp "$SHMEM_PREFIX/share/doc/libandroid-shmem/copyright" "$LICENSE_DIR/libandroid-shmem-copyright.txt"
PROOT_SOURCE="proot-v${PROOT_VERSION}.zip"
fetch_verified "https://github.com/termux/proot/archive/v${PROOT_VERSION}.zip" "$PROOT_SOURCE" "30d12a6e2cc4147123756ff58edea262d3083bbc238c12d0ab9b39e3d1c40852"
python3 - "$CACHE_DIR/$PROOT_SOURCE" "$LICENSE_DIR/proot-COPYING.txt" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as archive:
    name = next(name for name in archive.namelist() if name.endswith('/COPYING') and name.count('/') == 1)
    with open(sys.argv[2], 'wb') as output:
        output.write(archive.read(name))
PY

python3 - "$OUT_DIR" "$ROOT_DIR/app/assets/runtime/native-manifest.json" "$PROOT_VERSION" <<'PY'
import hashlib, json, os, sys
jni, output, version = sys.argv[1:]
libraries = {}
for name in sorted(os.listdir(jni)):
    if name.endswith('.so'):
        raw = open(os.path.join(jni, name), 'rb').read()
        libraries[name] = {'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest()}
with open(output, 'w') as handle:
    json.dump({'abi': 'arm64-v8a', 'prootVersion': version, 'libraries': libraries}, handle, indent=2)
    handle.write('\n')
PY

rm -rf "$WORK_DIR"
echo "[AGY-NATIVE] Done: $OUT_DIR"
