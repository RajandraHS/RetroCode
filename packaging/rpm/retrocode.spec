# RPM package for RetroCode (openSUSE, RHEL / Rocky / Alma, Fedora).
#
# This spec packages a binary that was ALREADY built on the same distro
# (see packaging/rpm/build-rpm.sh). It does not compile anything itself, so it
# needs no Free Pascal / Lazarus at install time or at packaging time.
#
#   rpmbuild -bb --define "rc_srcdir $PWD" --define "rc_version 0.1.0" packaging/rpm/retrocode.spec

%{!?rc_version: %global rc_version 0.1.0}
%{!?rc_srcdir:  %{error: define rc_srcdir (the repository root containing bin/RetroCode)}}

# FPC binaries carry no useful debug info for rpm's debuginfo machinery.
%global debug_package %{nil}
%global __strip /bin/true

Name:           retrocode
Version:        %{rc_version}
Release:        1%{?dist}
Summary:        Small offline code editor with a classic Windows 95 look
License:        MIT
URL:            https://github.com/
ExclusiveArch:  x86_64

%if 0%{?suse_version}
Requires:       libgtk-2_0-0
Recommends:     procps
%else
Requires:       gtk2
Recommends:     procps-ng
%endif

%description
RetroCode is a small, fully offline code editor in the spirit of VS Code,
written in Object Pascal with a deliberate classic look. It has tabs,
syntax highlighting for 18 languages, code folding, multiple cursors,
find/replace with regular expressions, Find in Files, a command palette,
a file explorer and a built-in terminal that can be detached into its
own window.

It is built for reliability: atomic saves, auto save, crash recovery of
unsaved work, and detection of files changed by other programs.

%prep
# nothing to unpack: the binary is prebuilt

%build
# nothing to build

%install
install -D -m 0755 %{rc_srcdir}/bin/RetroCode %{buildroot}%{_bindir}/retrocode
install -D -m 0644 %{rc_srcdir}/packaging/retrocode.desktop \
    %{buildroot}%{_datadir}/applications/retrocode.desktop
install -D -m 0644 %{rc_srcdir}/packaging/retrocode.svg \
    %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/retrocode.svg
install -D -m 0644 %{rc_srcdir}/README.md %{buildroot}%{_docdir}/%{name}/README.md
install -D -m 0644 %{rc_srcdir}/docs/ARCHITECTURE.md %{buildroot}%{_docdir}/%{name}/ARCHITECTURE.md
install -D -m 0644 %{rc_srcdir}/LICENSE %{buildroot}%{_licensedir}/%{name}/LICENSE

%files
%license %{_licensedir}/%{name}/LICENSE
%doc %{_docdir}/%{name}/README.md
%doc %{_docdir}/%{name}/ARCHITECTURE.md
%{_bindir}/retrocode
%{_datadir}/applications/retrocode.desktop
%{_datadir}/icons/hicolor/scalable/apps/retrocode.svg

%changelog
* Fri Dec 18 2026 RetroCode contributors - %{rc_version}-1%{?dist}
- Packaged prebuilt binary
