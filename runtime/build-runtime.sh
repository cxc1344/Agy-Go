#!/usr/bin/env bash
set -Eeuo pipefail

# Builds the arm64 Ubuntu rootfs without executing guest binaries on x86 CI.
# Input versions and hashes are pinned; sources are Ubuntu and Node.js official.
ARCH="${1:-arm64}"
[[ "$ARCH" == "arm64" ]] || { echo "v1.1 supports arm64 only" >&2; exit 2; }

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT_DIR/runtime/out/$ARCH"
WORK_DIR="$ROOT_DIR/runtime/.build-$ARCH"
CACHE_DIR="$ROOT_DIR/runtime/.cache"
ASSET_DIR="$ROOT_DIR/app/assets/runtime"
UBUNTU_VERSION="24.04.5"
NODE_VERSION="24.22.1"
UBUNTU_NAME="ubuntu-base-${UBUNTU_VERSION}-base-arm64.tar.gz"
NODE_NAME="node-v${NODE_VERSION}-linux-arm64.tar.xz"
UBUNTU_URL="${UBUNTU_MIRROR:-https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release}/$UBUNTU_NAME"
NODE_URL="${NODE_MIRROR:-https://nodejs.org/dist/v${NODE_VERSION}}/$NODE_NAME"
UBUNTU_SHA256="a91d5a93010193712d346d761372b7c9db6dfcf093893161c64ca107f05914f2"
NODE_SHA256="dbabf7a1cbf947e6059ffad2c27b80041db97dea1e553b62afdee7f13fca336e"

fetch_verified() {
  local url="$1" dest="$2" expected="$3" actual
  mkdir -p "$(dirname "$dest")"
  if [[ ! -f "$dest" ]]; then
    curl -fL --retry 3 "$url" -o "$dest.part"
    mv "$dest.part" "$dest"
  fi
  actual="$(sha256sum "$dest" | cut -d' ' -f1)"
  [[ "$actual" == "$expected" ]] || {
    echo "SHA-256 mismatch for $dest: $actual != $expected" >&2
    rm -f "$dest"
    exit 1
  }
}

rm -rf "$WORK_DIR" "$OUT_DIR"
mkdir -p "$WORK_DIR/rootfs" "$OUT_DIR" "$CACHE_DIR" "$ASSET_DIR"

echo "[AGY-RUNTIME] Verified Ubuntu Base $UBUNTU_VERSION"
fetch_verified "$UBUNTU_URL" "$CACHE_DIR/$UBUNTU_NAME" "$UBUNTU_SHA256"
tar -xzf "$CACHE_DIR/$UBUNTU_NAME" -C "$WORK_DIR/rootfs"

echo "[AGY-RUNTIME] Verified official Node.js $NODE_VERSION linux-arm64"
fetch_verified "$NODE_URL" "$CACHE_DIR/$NODE_NAME" "$NODE_SHA256"
tar -xJf "$CACHE_DIR/$NODE_NAME" -C "$WORK_DIR/rootfs/usr/local" --strip-components=1
readelf -h "$WORK_DIR/rootfs/usr/local/bin/node" | grep -q 'AArch64'

echo "[AGY-RUNTIME] Stage bridge, supervisor and official agy installer"
mkdir -p "$WORK_DIR/rootfs/opt/agy-go/bridge" "$WORK_DIR/rootfs/root/workspace" "$WORK_DIR/rootfs/root/.agy-go"
cp "$ROOT_DIR"/runtime/bridge/agy-go-bridge/*.mjs "$WORK_DIR/rootfs/opt/agy-go/bridge/"
cp "$ROOT_DIR/runtime/bridge/agy-go-bridge/package.json" "$WORK_DIR/rootfs/opt/agy-go/bridge/"
cp "$ROOT_DIR/runtime/install-agy-cli.sh" "$WORK_DIR/rootfs/opt/agy-go/install-agy-cli.sh"
cp "$ROOT_DIR/runtime/runtime-supervisor.sh" "$WORK_DIR/rootfs/opt/agy-go/runtime-supervisor.sh"
chmod 0755 "$WORK_DIR/rootfs/opt/agy-go/"*.sh

# Deterministic archive metadata; file ownership is virtualized by PRoot -0.
tar --sort=name --mtime='@1767225600' --owner=0 --group=0 --numeric-owner \
  -czf "$OUT_DIR/rootfs.tar.gz" -C "$WORK_DIR/rootfs" .
ARCHIVE_SHA256="$(sha256sum "$OUT_DIR/rootfs.tar.gz" | cut -d' ' -f1)"
printf '%s  rootfs.tar.gz\n' "$ARCHIVE_SHA256" > "$OUT_DIR/rootfs.sha256"
cp "$OUT_DIR/rootfs.tar.gz" "$OUT_DIR/rootfs.sha256" "$ASSET_DIR/"

python3 - "$ASSET_DIR/manifest.json" "$OUT_DIR/rootfs.tar.gz" "$WORK_DIR/rootfs" "$ARCHIVE_SHA256" "$UBUNTU_VERSION" "$NODE_VERSION" <<'PY'
import json, os, sys
manifest, archive, rootfs, sha, ubuntu, node = sys.argv[1:]
payload = {
    "schema": 1,
    "runtimeVersion": "1.1.0",
    "abi": "arm64-v8a",
    "archive": "runtime/rootfs.tar.gz",
    "sha256": sha,
    "bytes": os.path.getsize(archive),
    "uncompressedBytes": sum(os.path.getsize(os.path.join(base, name)) for base, _, files in os.walk(rootfs) for name in files if os.path.isfile(os.path.join(base, name))),
    "ubuntuVersion": ubuntu,
    "nodeVersion": node,
    "agySource": "https://antigravity.google/cli/install.sh",
}
with open(manifest, "w", encoding="utf-8") as handle:
    json.dump(payload, handle, indent=2, ensure_ascii=False)
    handle.write("\n")
PY

rm -rf "$WORK_DIR"
echo "[AGY-RUNTIME] Done: $ASSET_DIR/rootfs.tar.gz ($ARCHIVE_SHA256)"
