#!/usr/bin/env bash
set -Eeuo pipefail

export HOME=/root
export PATH="/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export AGY_WORKSPACE=/root/workspace
export AGY_GO_DATA_DIR=/root/.agy-go
export AGY_BRIDGE_HOST=127.0.0.1
export AGY_BRIDGE_PORT=4080
export NODE_NO_WARNINGS=1

mkdir -p "$AGY_WORKSPACE" "$AGY_GO_DATA_DIR"
cd "$AGY_WORKSPACE"

# exec keeps one observable PRoot process tree. The Node bridge owns official
# agy stream-json children and terminates them on SIGTERM/SIGINT.
exec node /opt/agy-go/bridge/server.mjs
