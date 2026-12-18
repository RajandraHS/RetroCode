# RetroCode architecture

RetroCode is a **modular monolith**: one executable, one process, but built from
modules that only talk to each other through small, explicit abstractions.
The goal is that any module can be rewritten, replaced or tested on its own
without touching its neighbours.

```
                          RetroCode.lpr
                               |
                       RC.App.Bootstrap          <- composition root: the ONLY place
                               |                    that knows every concrete class
        +----------+-----------+-----------+-----------+----------+
        |          |           |           |           |          |
    settings   documents     editor    workspace    terminal    shell
        |          |           |           |           |          |
        +----------+-----------+-----------+-----------+----------+
                               |
          RC.Core.Interfaces  (the abstraction layer)
          RC.Core.* (event bus, service registry, command registry, logger, module host)
          RC.Text.* (codec, fuzzy)        RC.Infra.* (disk)        RC.UI.* (shared UI kit)
```

## 1. Layers and the dependency rule

| Layer | Units | May depend on |
|-------|-------|---------------|
| **Core** (pure, no GUI) | `src/core/*` | nothing but the RTL |
| **Infrastructure** | `src/infra/*` | Core |
| **UI kit** (shared widgets) | `src/ui/*` | Core, LCL |
| **Modules** | `src/modules/<name>/*` | Core, Infra, UI kit - **never another module's units** |
| **Composition root** | `src/RC.App.Bootstrap.pas` | everything |

The one rule that keeps the monolith modular:

> **A module may only use another module through an interface declared in
> `RC.Core.Interfaces`, a command id, or an event topic.**

`RC.Core.Interfaces` has no LCL dependency, which is why the whole core can be
unit-tested with a bare Free Pascal install and no display.

## 2. The abstractions (`RC.Core.Interfaces`)

| Abstraction | Purpose | Implemented by |
|-------------|---------|----------------|
| `ILogger` | rotating file log, never raises | `RC.Core.Logger` |
| `IEventBus` | synchronous pub/sub; a failing handler cannot break its peers | `RC.Core.EventBus` |
| `IServiceRegistry` | tiny service locator used while wiring | `RC.Core.Services` |
| `ICommandRegistry` | every user action = a command (menu, shortcut, palette are front ends) | `RC.Core.Commands` |
| `IFileSystem` | **all** disk access; atomic writes, stamps, config dir | `RC.Infra.FileSystem` |
| `ISettings` | typed settings + self-describing definitions | `RC.Settings.Store` |
| `IDocument` | one open text buffer + its metadata | `RC.Editor.Document` (SynEdit) |
| `IDocumentFactory` | creates documents, knows languages | editor module |
| `IDocumentManager` | open/save/reload/close, recovery, external-change detection | `RC.Documents.Manager` |
| `IDocumentActions` | dialog-based flows (save prompts, open dialogs) | `RC.Documents.Actions` |
| `IWorkspace` | the open folder, bounded directory walking | `RC.Workspace.Service` |
| `IWorkspaceUI` / `IEditorUI` | a module hands the shell a widget to place | workspace / editor modules |
| `ITerminalService` | show / hide / detach / dock / send a command | `RC.Terminal.Module` |
| `IModule` | lifecycle: `Initialize` -> `Start` -> `Stop` | each module |

`IDocument` is the most important seam. Everything above the editor (saving,
auto save, recovery, tabs, status bar) works on `IDocument` and has never heard
of SynEdit. The headless tests use a fake in-memory `IDocument`, so the
document manager's disk logic is tested without any GUI.

## 3. Modules

| Module | Depends on | Owns |
|--------|-----------|------|
| `settings` | - | JSON settings store, settings window (generated from definitions) |
| `documents` | settings | document list, atomic save, auto save, hot exit / recovery, external-change handling |
| `editor` | settings, documents | SynEdit documents, 18 languages, colour schemes, find/replace bar, all text commands |
| `workspace` | settings, documents | open folder, explorer panel, Find in Files |
| `terminal` | settings, editor, workspace | shell process, terminal widget, docking/detaching |
| `shell` | all of the above | main window, menus, toolbar, tabs, status bar, palette, Quick Open, session restore |

`RC.Core.ModuleHost` sorts modules by their declared dependencies
(`Dependencies` returns e.g. `'settings,documents'`), initialises them in that
order, starts them, and stops them in reverse. Missing dependencies and cycles
fail at start-up with a clear message (covered by tests).

Start-up order: `settings, documents, editor, workspace, terminal, shell`.

## 4. Cross-cutting mechanisms

**Commands.** Menus, toolbar buttons, keyboard shortcuts, the Command Palette
and the "Keyboard Shortcuts" list are all generated from `ICommandRegistry`.
Adding a feature = registering one command; it is automatically searchable.

**Settings.** A module declares `TSettingDef` records (key, category, title,
hint, kind, default, range). The settings window is *generated* from them and
changes apply live through `settings.changed`. Values are validated on read, so a
hand-edited `settings.json` cannot crash a module. Only non-default values are
written, unknown keys survive, and a corrupt file is moved aside - never
overwritten.

**Events.** Topics are constants in `RC.Core.Interfaces` (`doc.opened`,
`doc.modified`, `settings.changed`, `workspace.changed`, `app.focuslost`, ...).
Payloads are only valid during the call.

**Shortcuts.** The main form maps every command shortcut at start-up; unparseable
shortcuts are logged, disabled commands let the key pass through to the focused
control (so `Ctrl+C` still works inside a text box).

## 5. Reliability guarantees and how they are verified

| Guarantee | Mechanism | Verified by |
|-----------|-----------|-------------|
| A save can never leave a half-written file | write temp file in the same directory -> flush to disk -> rename over target; symlinks resolved; permissions preserved; temp removed on failure | `File system` tests |
| An unedited save is **byte-identical** | encoding, BOM, line endings and the final-newline flag are detected on load and restored on save | `byte-exact roundtrip` test (LF, CRLF, CR, UTF-8 BOM, UTF-16, Latin-1, empty) |
| No silent data loss through encoding | saving text that Latin-1 cannot represent is refused, nothing written | `lossy Latin-1` test |
| Another program's changes are never overwritten silently | disk stamp compared on save; conflict -> user decides | `save conflict` tests |
| Unsaved work survives crashes and power loss | snapshot of every dirty document every 5 s (one atomic file each); restored on next start | `Crash recovery` tests + manual `kill -9` test |
| Corrupt settings never block start-up | file moved aside, defaults used | `corrupt file` test |
| Auto save never fights the user | no trimming, no retry loops after a failure, conflicts skipped, untitled files never auto-saved | `SaveQuiet` + conflict tests |
| A broken plugin-style handler cannot take the app down | event bus isolates handler exceptions; global exception handler shows a dialog and logs | `Event bus` tests |
| No orphaned processes | terminal shell is started in its own process group and the group is killed on exit | manual test |
| Bounded resources | file size limit, scrollback limit, results limit, indexed-files limit | settings (`Files`, `Terminal`, `Workspace`) |

Run the headless suite with `sh tests/run.sh` (needs only `fpc`).

## 6. How to add a feature

1. **A command** - register it in your module's `Start`:
   `Ctx.Commands.Add('my.id', 'Do Something', 'Category', 'Ctrl+Alt+M', @DoIt);`
   Add `'my.id'` to a menu in `RC.Shell.MainForm.BuildMenus` if it deserves one.
2. **A setting** - `Ctx.Settings.Define(BoolDef('my.flag', 'Editor/Mine', 'Title', 'Hint', False));`
   It appears in the settings window automatically.
3. **A whole module** - implement `IModule`, add it in `RC.App.Bootstrap`.
   Expose what others need as a new interface in `RC.Core.Interfaces`.

## 7. Extension points reserved for the future

These VS Code features are **not** implemented yet; the abstractions are
designed so they can be added as modules without touching existing ones.

| Feature | Natural place |
|---------|---------------|
| Language server (completion, diagnostics) | new `lsp` module consuming `IDocument` + `doc.*` events |
| Git integration (gutter, status, diff) | new `git` module; `IWorkspace` + `IFileSystem` |
| Debugger | new `debug` module; commands + a panel via a UI contribution interface |
| Real PTY terminal (vim, htop) | replace `RC.Terminal.Session` + `RC.Terminal.Buffer` behind the panel |
| Minimap, split editor, tab drag & drop | editor / shell modules |
| Extensions | a stable subset of `RC.Core.Interfaces` is already the API surface |

## 8. Platform notes

* **Linux** - GTK2 widgetset. `RC.UI.GtkEarly` (first unit in the program) writes
  a small `gtkrc` and selects the built-in "Raleigh" theme *before* GTK starts,
  because the LCL reads its system colours exactly once. Set
  `RETROCODE_NATIVE_THEME=1` to use your desktop theme instead.
* **Windows** - the executable has **no visual-styles manifest**, so Windows
  itself draws the classic grey bevelled controls. HiDPI scaling is therefore
  done by Windows bitmap-stretching.
* Settings, logs and recovery data live in `~/.config/retrocode/`
  (Linux) or `%LOCALAPPDATA%\retrocode\` (Windows).

## 9. Build and packaging

| Target | How it is built |
|--------|-----------------|
| Windows | `setup-lazarus` (Lazarus 3.0) + `lazbuild` on a Windows runner |
| Linux tarball | Ubuntu 24.04: distro Free Pascal + Lazarus 3.0 built from source |
| openSUSE / RHEL RPMs | the same Linux recipe, run inside a container of the target distribution; `packaging/rpm/retrocode.spec` then wraps the binary |

Why Lazarus is built from source on Linux: distributions ship different
Lazarus versions (or none). Building the pinned tag
(`packaging/ci/bootstrap-lazarus.sh`) means every distribution compiles with
the *same* Lazarus; only Free Pascal comes from the distribution, and
`packaging/ci/check-fpc.sh` verifies up front that all FPC units are present.

The `tests/` suite is compiled with the distribution's own Free Pascal in every
RPM job, so a compiler-specific problem is caught on that distribution.

Windows-specific code is isolated behind `{$IFDEF WINDOWS}` in two units only
(`RC.Infra.FileSystem`, `RC.Terminal.Session`). It deliberately avoids the
`Windows` unit (which shadows RTL names such as `FindClose`) and declares the
single Win32 call it needs (`MoveFileExW`) itself.
