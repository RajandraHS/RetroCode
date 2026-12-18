# RetroCode

A small, **offline** code editor in the spirit of VS Code - written in Object
Pascal (Free Pascal / Lazarus) with a deliberately **Windows 95 look**, for
**Linux and Windows**. Built for reliability first: it should never lose your
work, never corrupt a file, and never get in your way.

![RetroCode](docs/screenshot.png)

## Features

**Editing** - tabs, 18 languages with syntax highlighting, code folding, bracket
matching, multi-cursor (`Ctrl+Shift+Click`, `Ctrl+Alt+Up/Down`; `Ctrl+Shift+Esc` clears), word wrap,
whitespace display, highlight of other occurrences of the word at the caret,
3 colour schemes (including *Turbo Blue*), zoom with `Ctrl+Wheel`.

**Productivity** - Command Palette (`Ctrl+Shift+P`), Go to File (`Ctrl+P`),
Find / Replace with regex (`Ctrl+F` / `Ctrl+H`), Find in Files
(`Ctrl+Shift+F`), Go to Line (`Ctrl+G`), line operations (duplicate, move,
delete, join, sort, comment, indent), file explorer, recent files, session
restore, drag & drop to open.

**Built-in terminal** - resizable by dragging its top edge, can be **detached
into its own window** and docked back (`Ctrl+\``). Persistent shell session,
command history, `Ctrl+C` to interrupt (Linux; needs `pkill`, part of procps).

**Auto save and safety**
* **Auto save** after a delay or on focus change (setting).
* **Hot exit and crash recovery** - unsaved work is snapshotted every few
  seconds and restored on the next start, even after a crash or power loss.
* **Atomic saves** - a file is never left half-written.
* **Conflict detection** - if another program changed the file, RetroCode asks
  instead of overwriting; unmodified files reload silently.
* Encoding, BOM, line endings and final newline are preserved **byte for byte**.

**Settings** - a complete settings window (Ctrl+,) with search, live preview and
per-setting reset: font, tab size, auto indent, word wrap, margins, cursor style,
colour scheme, auto save, trimming, line endings, terminal shell, and more.
Everything is stored in a readable `settings.json`.

**100 % offline.** No network access, no telemetry, no account.

## Download and install

Prebuilt packages for every tagged release are on the **Releases** page.

| Platform | File | Install |
|----------|------|---------|
| Windows 10/11 (x86_64) | `retrocode-windows-x86_64.zip` | unzip, run `RetroCode.exe` |
| Debian, Ubuntu and others (x86_64, GTK2) | `retrocode-linux-x86_64.tar.gz` | unpack, run `./retrocode` (needs `libgtk2.0-0`) |
| openSUSE Leap 15.6 | `retrocode-*.leap156.x86_64.rpm` | `sudo zypper install ./retrocode-*.rpm` |
| openSUSE Tumbleweed | `retrocode-*.tumbleweed.x86_64.rpm` | `sudo zypper install ./retrocode-*.rpm` |
| RHEL 9 / Rocky 9 / AlmaLinux 9 | `retrocode-*.el9.x86_64.rpm` | `sudo dnf install ./retrocode-*.rpm` |

Each RPM is built *inside* its own distribution (see CI below), so it links
against that distribution's libraries and pulls in `gtk2` automatically.

> **RHEL 10 / Rocky 10 / Alma 10** removed GTK2 from the distribution, so
> RetroCode (a GTK2 application) does not run there yet. Fedora, RHEL 8 and
> older openSUSE releases are not part of the automated builds.

## Build from source

Requirements: Free Pascal 3.2.x and [Lazarus](https://www.lazarus-ide.org/)
3.0 (the version this project is developed against), GTK2 development files on
Linux.

```sh
# Linux, with Lazarus installed
lazbuild --build-mode=Release RetroCode.lpi
./bin/RetroCode [files...]
```

```sh
# Linux, ANY distro, without installing Lazarus: only Free Pascal + GTK2 headers
sh packaging/ci/install-deps.sh ubuntu      # or: suse | rhel   (needs root)
sh packaging/ci/bootstrap-lazarus.sh        # builds lazbuild 3.0 from source (~1 min)
sh packaging/ci/lazbuild.sh -B --bm=Release RetroCode.lpi
sh packaging/rpm/build-rpm.sh               # optional: make an RPM (dist/*.rpm)
```

```bat
:: Windows (lazbuild on PATH)
lazbuild --build-mode=Release RetroCode.lpi
bin\RetroCode.exe
```

Run the tests (only needs `fpc`, no display):

```sh
sh tests/run.sh
```

### Continuous integration (GitHub Actions)

`.github/workflows/ci.yml` runs on every push and pull request:

1. **Tests** on Linux and Windows (headless).
2. **Builds**: Linux tarball, Windows zip, and native RPMs for openSUSE Leap,
   openSUSE Tumbleweed and RHEL 9 (Rocky Linux 9 container). Downloadable from
   the run's *Artifacts*.
3. On a tag such as `v0.1.0`, a **GitHub Release** with all files attached:

```sh
git tag v0.1.0 && git push origin v0.1.0     # the tag must equal APP_VERSION
```

The RPM jobs are marked `continue-on-error` until they have proven themselves
on your repository; they never block the Linux/Windows release.

## Keyboard shortcuts (defaults)

| | |
|---|---|
| New / Open / Save / Save As / Save All | `Ctrl+N` / `Ctrl+O` / `Ctrl+S` / `Ctrl+Shift+S` / `Ctrl+Alt+S` |
| Command Palette / Go to File | `Ctrl+Shift+P` / `Ctrl+P` |
| Find / Replace / Next / Previous | `Ctrl+F` / `Ctrl+H` / `F3` / `Shift+F3` |
| Find in Files / Go to Line | `Ctrl+Shift+F` / `Ctrl+G` |
| Toggle terminal / Explorer / Word wrap | `` Ctrl+` `` / `Ctrl+B` / `Alt+Z` |
| Duplicate / Move / Delete line | `Ctrl+Shift+D` / `Alt+Up/Down` / `Ctrl+Shift+K` |
| Toggle comment / Indent / Outdent | `Ctrl+/` / `Ctrl+]` / `Ctrl+[` |
| Select next occurrence / Add cursor above, below | `Ctrl+D` / `Ctrl+Alt+Up`, `Ctrl+Alt+Down` |
| Settings | `Ctrl+,` |

Help > *Keyboard Shortcuts* lists all of them.

## Not (yet) in RetroCode

Honesty matters more than a long feature list. Compared with VS Code, these are
**missing**: language servers / IntelliSense, debugger, Git integration,
extensions, minimap, split editors, tab drag & drop, and a full terminal
emulator (the terminal is line based: full-screen programs such as `vim` or
`htop` do not work). Windows `Ctrl+C` interrupt is not available either (use
*Restart*). See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for where each of
these would plug in.

## Project layout

```
RetroCode.lpr / .lpi          program and Lazarus project
src/core/                     abstractions, event bus, commands, module host, text logic (no GUI)
src/infra/                    real file system (atomic writes)
src/ui/                       shared UI kit: picker, colour schemes, classic look, layout helper
src/modules/                  settings, documents, editor, workspace, terminal, shell
packaging/                    CI scripts, RPM spec, desktop file, icon
tests/                        headless test suite (run.sh)
docs/ARCHITECTURE.md          design, rules, guarantees
```

## License

MIT - see [LICENSE](LICENSE).
