#!/usr/bin/env bash
set -Eeuo pipefail

# Runs only inside the Android PRoot guest. agy comes exclusively from the
# official Antigravity installer; no mirror, proxy, token helper or repack.
export HOME=/root
export PATH="/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

if command -v agy >/dev/null 2>&1; then
  agy --version
  exit 0
fi

# Bootstrap only missing host tools. `script` supplies the pseudo-terminal used
# by the official interactive OAuth flow; git supports normal coding-agent work.
missing=0
for tool in curl wget xz tar script git; do
  command -v "$tool" >/dev/null 2>&1 || missing=1
done
if (( missing )); then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends ca-certificates curl wget xz-utils unzip bsdutils git
fi

curl -fsSL https://antigravity.google/cli/install.sh | bash
hash -r
command -v agy >/dev/null 2>&1
agy --version
