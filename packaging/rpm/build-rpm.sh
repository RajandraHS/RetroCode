#!/bin/sh
# Creates the RPM from an already built bin/RetroCode.
#   sh packaging/rpm/build-rpm.sh [version] [dist-tag]
# Output: dist/retrocode-<version>-1<dist>.x86_64.rpm
#
# dist-tag is only needed where rpm does not define %{dist} itself (openSUSE),
# so that RPMs for different distributions get different file names.
set -eu
cd "$(dirname "$0")/../.."

VERSION="${1:-0.1.0}"
DISTTAG="${2:-}"
[ -x bin/RetroCode ] || { echo "ERROR: bin/RetroCode not found - build it first" >&2; exit 1; }
command -v rpmbuild >/dev/null 2>&1 || { echo "ERROR: rpmbuild not installed (package rpm-build / rpm)" >&2; exit 1; }

TOP="$(pwd)/dist/rpmbuild"
rm -rf "$TOP"
mkdir -p "$TOP/BUILD" "$TOP/RPMS" "$TOP/SOURCES" "$TOP/SPECS" "$TOP/SRPMS" dist

rpmbuild -bb \
  --define "_topdir $TOP" \
  --define "rc_srcdir $(pwd)" \
  --define "rc_version $VERSION" \
  ${DISTTAG:+--define "dist .$DISTTAG"} \
  packaging/rpm/retrocode.spec

find "$TOP/RPMS" -name '*.rpm' -exec cp {} dist/ \;
ls -la dist/*.rpm
