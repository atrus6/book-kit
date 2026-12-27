#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
SCENE="${1:-demo/xr_minimal_test.tscn}"
exec steam-run env XR_LOADER_DEBUG=all godot4 --path . "$SCENE"
