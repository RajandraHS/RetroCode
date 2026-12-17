#!/bin/sh
# Builds and runs the headless test suite with plain FPC.
set -e
cd "$(dirname "$0")/.."
mkdir -p build/tests-obj
SRC=""
for d in $(find src/core src/infra src/modules/settings src/modules/documents src/modules/workspace src/modules/terminal -type d) tests; do SRC="$SRC -Fu$d"; done
fpc -MObjFPC -Sh -Si -vewn -FEbuild -FUbuild/tests-obj $SRC tests/RetroCodeTests.lpr
./build/RetroCodeTests
