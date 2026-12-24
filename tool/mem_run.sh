#!/usr/bin/env bash
# Run a memory-heavy command in a transient user systemd scope with memory
# limits, so an OOM kills the command instead of the desktop session.
# Falls back to a plain command where systemd-run is unavailable.
#
# Usage: tool/mem_run.sh <command> [args...]
# Environment overrides: MEM_RUN_MEMORY_HIGH (6G), MEM_RUN_MEMORY_MAX (8G),
# MEM_RUN_MEMORY_SWAP_MAX (2G).
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "Usage: tool/mem_run.sh <command> [args...]" >&2
  exit 64
fi

MEMORY_HIGH="${MEM_RUN_MEMORY_HIGH:-6G}"
MEMORY_MAX="${MEM_RUN_MEMORY_MAX:-8G}"
MEMORY_SWAP_MAX="${MEM_RUN_MEMORY_SWAP_MAX:-2G}"

if command -v systemd-run >/dev/null 2>&1 &&
  systemd-run --user --quiet --scope \
    -p MemoryHigh="$MEMORY_HIGH" \
    -p MemoryMax="$MEMORY_MAX" \
    -p MemorySwapMax="$MEMORY_SWAP_MAX" \
    -- true >/dev/null 2>&1; then
  exec systemd-run --user --quiet --scope \
    -p MemoryHigh="$MEMORY_HIGH" \
    -p MemoryMax="$MEMORY_MAX" \
    -p MemorySwapMax="$MEMORY_SWAP_MAX" \
    -- nice -n 10 "$@"
fi

exec nice -n 10 "$@"
