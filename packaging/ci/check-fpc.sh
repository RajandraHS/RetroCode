#!/bin/sh
# Verifies that the installed Free Pascal has every unit RetroCode needs, and
# fails early with a readable message instead of a cryptic compile error later.
set -eu
command -v fpc >/dev/null 2>&1 || { echo "ERROR: fpc is not installed" >&2; exit 1; }
echo "Free Pascal $(fpc -iV) ($(fpc -iTP)-$(fpc -iTO))"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
cat > "$T/probe.pas" <<'PAS'
program probe;
{$mode objfpc}{$H+}
uses Classes, SysUtils, Process, RegExpr, fpjson, jsonparser, base64,
     gtk2, glib2, gdk2, pango, cairo;
begin
end.
PAS
if ! fpc -Cn -FU"$T" "$T/probe.pas" >"$T/out.txt" 2>&1; then
  echo "ERROR: the installed Free Pascal is missing required units:" >&2
  grep -E "Fatal|Error" "$T/out.txt" >&2 || cat "$T/out.txt" >&2
  echo "Install the FPC units for: fcl-process, fcl-base, fcl-json and GTK2 bindings." >&2
  exit 1
fi
echo "All required FPC units are present."
