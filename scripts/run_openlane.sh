#!/usr/bin/env bash
# Run the RTL-to-GDSII flow in the LibreLane (OpenLane 2 successor) container.
#
#   scripts/run_openlane.sh [extra librelane arguments]   (-c KEY=VALUE takes strings unquoted)
#     e.g. scripts/run_openlane.sh -c CLOCK_PERIOD=8
#
# Environment:
#   RUN_TAG    run directory name under runs/   (default: signoff)
#   PDK_ROOT   Ciel PDK root; the pinned Sky130 build is downloaded into it on
#              first use                         (default: ~/.ciel)
#   IMAGE      container image
#
# The image is multi-arch, so Apple Silicon runs natively without emulation.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${IMAGE:-ghcr.io/librelane/librelane:3.1.1}"
PDK_ROOT="${PDK_ROOT:-$HOME/.ciel}"
RUN_TAG="${RUN_TAG:-signoff}"

if ! docker info >/dev/null 2>&1; then
    echo "error: the Docker daemon is not running. Start Docker and retry." >&2
    exit 1
fi

mkdir -p "$PDK_ROOT" "$ROOT/runs"
# Host paths are mounted unchanged so paths recorded in reports stay valid.
exec docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e HOME=/tmp -e PDK_ROOT="$PDK_ROOT" \
    -v "$ROOT:$ROOT" -v "$PDK_ROOT:$PDK_ROOT" -w "$ROOT" \
    "$IMAGE" \
    librelane --pdk-root "$PDK_ROOT" --pdk sky130A --scl sky130_fd_sc_hd \
        --design-dir "$ROOT" \
        --run-tag "$RUN_TAG" --overwrite --hide-progress-bar \
        "$@" "$ROOT/config/config.json"
