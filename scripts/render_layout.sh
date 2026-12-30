#!/usr/bin/env bash
# Render images/*.png from results/final/gds with the container's KLayout.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${IMAGE:-ghcr.io/librelane/librelane:3.1.1}"
PDK_ROOT="${PDK_ROOT:-$HOME/.ciel}"
exec docker run --rm --user "$(id -u):$(id -g)" \
    -e HOME=/tmp -e PDK_ROOT="$PDK_ROOT" \
    -v "$ROOT:$ROOT" -v "$PDK_ROOT:$PDK_ROOT:ro" -w "$ROOT" \
    "$IMAGE" python3 scripts/render_layout.py
