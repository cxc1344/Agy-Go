#!/usr/bin/env bash
set -euo pipefail

# Packages a slim Ubuntu 24.04 arm64 rootfs with Node.js + agy-go-bridge
# (and hook for official Google Antigravity CLI `agy`) for Android PRoot.
# Usage: bash runtime/build-runtime.sh [arm64]

ARCH="${1:-arm64}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT_DIR/runtime/out/$ARCH"
WORK_DIR="$ROOT_DIR/runtime/.build-$ARCH"
UBUNTU_BASE_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.2-base-${ARCH}.tar.gz"

mkdir -p "$OUT_DIR" "$WORK_DIR/rootfs"

echo "[AGY-RUNTIME] 1/4 Downloading Ubuntu 24.04 base ($ARCH)..."
if [ ! -f "$WORK_DIR/ubuntu-base.tar.gz" ]; then
  curl -fL "$UBUNTU_BASE_URL" -o "$WORK_DIR/ubuntu-base.tar.gz"
fi

echo "[AGY-RUNTIME] 2/4 Extracting base rootfs..."
tar -xzf "$WORK_DIR/ubuntu-base.tar.gz" -C "$WORK_DIR/rootfs"

echo "[AGY-RUNTIME] 3/4 Staging agy-go-bridge inside /opt/agy-go/bridge..."
mkdir -p "$WORK_DIR/rootfs/opt/agy-go/bridge"
cp "$ROOT_DIR/runtime/bridge/agy-go-bridge/server.mjs" "$WORK_DIR/rootfs/opt/agy-go/bridge/"
cp "$ROOT_DIR/runtime/bridge/agy-go-bridge/package.json" "$WORK_DIR/rootfs/opt/agy-go/bridge/"

cat << 'EOF' > "$WORK_DIR/rootfs/opt/agy-go/install-agy-cli.sh"
#!/usr/bin/env bash
set -euo pipefail
# Run inside PRoot on first boot or cross-chroot to install official Antigravity CLI (agy)
curl -fsSL https://antigravity.google/cli/install.sh | bash
EOF
chmod +x "$WORK_DIR/rootfs/opt/agy-go/install-agy-cli.sh"

echo "[AGY-RUNTIME] 4/4 Packing rootfs.tar.gz + sha256..."
tar -czf "$OUT_DIR/rootfs.tar.gz" -C "$WORK_DIR/rootfs" .
sha256sum "$OUT_DIR/rootfs.tar.gz" > "$OUT_DIR/rootfs.sha256"
echo "[AGY-RUNTIME] Done: $OUT_DIR/rootfs.tar.gz"
