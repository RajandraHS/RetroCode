#!/bin/sh
# Thin wrapper: runs the bootstrapped lazbuild with an isolated config directory.
#   sh packaging/ci/lazbuild.sh [lazbuild arguments]
set -eu
LAZARUS_DIR="${LAZARUS_DIR:-/opt/lazarus}"
PCP="${LAZARUS_PCP:-${TMPDIR:-/tmp}/lazarus-ci-config}"
mkdir -p "$PCP"
exec "$LAZARUS_DIR/lazbuild" --lazarusdir="$LAZARUS_DIR" --pcp="$PCP" --widgetset=gtk2 "$@"
