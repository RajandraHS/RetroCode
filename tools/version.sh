#!/bin/sh
# Prints the application version (single source of truth: RC.Core.Types.APP_VERSION).
sed -n "s/^ *APP_VERSION *= *'\(.*\)';.*/\1/p" "$(dirname "$0")/../src/core/RC.Core.Types.pas" | head -1
