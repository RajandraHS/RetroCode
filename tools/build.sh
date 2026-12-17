#!/bin/sh
# Local build helper (Linux). Requires Lazarus (lazbuild) with the GTK2 widgetset.
#   tools/build.sh            -> Debug build into bin/
#   tools/build.sh release    -> optimised build
set -e
cd "$(dirname "$0")/.."
MODE=Debug
[ "$1" = "release" ] && MODE=Release
lazbuild --build-mode="$MODE" RetroCode.lpi
echo "Built: $(ls bin/RetroCode*)"
