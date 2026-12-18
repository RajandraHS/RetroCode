#!/bin/sh
# Installs everything needed to build RetroCode on a given distro family.
#   sh packaging/ci/install-deps.sh ubuntu|suse|rhel
# Run as root (containers) or via sudo (GitHub's Ubuntu runners).
set -eu
FAMILY="${1:?usage: install-deps.sh ubuntu|suse|rhel}"
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

case "$FAMILY" in
  ubuntu)
    $SUDO apt-get update
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      fpc fp-units-gtk2 fp-units-fcl fp-units-rtl fp-units-misc \
      libgtk2.0-dev git make gcc binutils ca-certificates rpm
    ;;
  suse)
    $SUDO zypper --non-interactive refresh
    $SUDO zypper --non-interactive install --no-recommends \
      fpc gtk2-devel git make gcc binutils ca-certificates tar gzip xz which rpm-build
    ;;
  rhel)
    # RHEL, Rocky, AlmaLinux: Free Pascal comes from EPEL, gtk2-devel from CRB/PowerTools.
    $SUDO dnf -y install epel-release dnf-plugins-core
    $SUDO dnf config-manager --set-enabled crb 2>/dev/null \
      || $SUDO dnf config-manager --set-enabled powertools 2>/dev/null \
      || $SUDO dnf config-manager --set-enabled codeready-builder-for-rhel-9-x86_64-rpms 2>/dev/null \
      || true
    $SUDO dnf -y install fpc gtk2-devel git make gcc binutils tar gzip xz which rpm-build
    ;;
  *)
    echo "unknown family: $FAMILY" >&2
    exit 1
    ;;
esac
