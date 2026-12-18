#!/bin/sh
# Builds `lazbuild` (GTK2 widgetset) from the Lazarus sources, using the FPC that
# is already installed on the machine.
#
# Why: every Linux distro ships a different Lazarus version (or none at all).
# Building a pinned Lazarus guarantees that Ubuntu, openSUSE and RHEL-family
# builds all use exactly the Lazarus this project is tested against, and the
# only thing that varies is the distro's FPC 3.2.x.
#
# Usage:   sh packaging/ci/bootstrap-lazarus.sh
# Result:  $LAZARUS_DIR/lazbuild   (default LAZARUS_DIR=/opt/lazarus)
set -eu

LAZARUS_REF="${LAZARUS_REF:-lazarus_3_0}"
LAZARUS_DIR="${LAZARUS_DIR:-/opt/lazarus}"
LAZARUS_REPO="${LAZARUS_REPO:-https://github.com/fpc/Lazarus.git}"

if [ -x "$LAZARUS_DIR/lazbuild" ]; then
  echo "lazbuild already present in $LAZARUS_DIR"
  exit 0
fi

command -v fpc >/dev/null 2>&1 || { echo "ERROR: fpc (Free Pascal) is not installed" >&2; exit 1; }
command -v make >/dev/null 2>&1 || { echo "ERROR: make is not installed" >&2; exit 1; }
echo "Using $(fpc -iV) from $(command -v fpc)"

if [ ! -d "$LAZARUS_DIR/.git" ]; then
  rm -rf "$LAZARUS_DIR"
  git clone --quiet --depth 1 --branch "$LAZARUS_REF" "$LAZARUS_REPO" "$LAZARUS_DIR"
fi

cd "$LAZARUS_DIR"
make lazbuild LCL_PLATFORM=gtk2 > "${TMPDIR:-/tmp}/lazarus-make.log" 2>&1 || {
  echo "ERROR: building lazbuild failed. Last lines of the log:" >&2
  tail -40 "${TMPDIR:-/tmp}/lazarus-make.log" >&2
  exit 1
}
test -x "$LAZARUS_DIR/lazbuild"
echo "lazbuild ready: $LAZARUS_DIR/lazbuild"
