# Dropbox Mount — a DankMaterialShell plugin

Mount and unmount an [rclone](https://rclone.org/) Dropbox remote from your
[DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell) bar, with automount at login
once the network is actually reachable.

The bar shows mount state at a glance. The popout gives you account usage, one-click mount/unmount,
a shortcut into the mounted folder, a link to Dropbox on the web, and the rclone log without
opening a terminal.

```
┌──────────────────────────────────────────────┐
│  Dropbox                            ⟳    ✕   │
├──────────────────────────────────────────────┤
│  ╭────────────────────────────────────────╮  │
│  │  ⛅   Mounted                           │  │
│  │      ~/Dropbox                          │  │
│  │  ▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░░░░░░░  │  │
│  │  869 GB used                2.0 TB free │  │
│  ╰────────────────────────────────────────╯  │
│  ╭──────────╮ ╭──────────╮ ╭──────────────╮  │
│  │    ⏏     │ │    📁    │ │      🌐      │  │
│  │  Unmount │ │  Folder  │ │ Dropbox web  │  │
│  ╰──────────╯ ╰──────────╯ ╰──────────────╯  │
│  ⌄  Activity log                             │
└──────────────────────────────────────────────┘
```

---

## Contents

- [Why](#why)
- [Requirements](#requirements)
- [Install](#install)
- [Usage](#usage)
- [Configuration](#configuration)
- [Architecture](#architecture)
- [The mount script standalone](#the-mount-script-standalone)
- [Design notes](#design-notes)
- [Troubleshooting](#troubleshooting)
- [Adapting it to another remote](#adapting-it-to-another-remote)
- [Resources](#resources)

---

## Why

Initial need was a solution for Dropbox on [Asahi Linux](https://asahilinux.org/), an aarch64 Linux for Apple Silicon Macs. Dropbox does not offer aarch64 binaries but rclone does. Rclone was a reliable alternative but I wanted a more first class experience Asahi + Niri + DMS.

`rclone mount` works fine from a shell script, but a bare script gives you no indication of whether
the mount is up, no way to recover it without a terminal, and no sane story for login — mounting
before the network is ready just fails silently.

This plugin puts that state in the bar and makes the common actions one click.

**Design stance: the mount is left alone when the network drops.** rclone's VFS cache keeps the
mount usable offline and it reconnects on its own. Auto-unmounting would break any application
holding a file open under the mount point, which is worse than a briefly stale mount.

## Requirements

| | |
|---|---|
| **DankMaterialShell** | ≥ 1.5.0 (developed against 1.5.3 "The Wolverine") |
| **rclone** | any recent version, with a configured remote named `Dropbox:` |
| **fuse3** | provides `fusermount3` |
| **curl** | used for the connectivity probe |
| **util-linux** | provides `mountpoint` and `flock` |

Check your remote exists:

```bash
rclone listremotes | grep Dropbox:
```

If it doesn't, run `rclone config` and create one (`n` → name it `Dropbox` → storage type `dropbox`).

## Install

```bash
git clone https://github.com/schneik80/dms-dropbox-mount.git
cd dms-dropbox-mount
./install.sh
```

`install.sh` verifies dependencies and the `Dropbox:` remote before copying anything, then prints
the two remaining steps. Use `./install.sh --link` to symlink instead of copy, so edits in the repo
go live on the next plugin reload — handy while hacking on it.

Then, in DMS:

1. **Settings → Plugins → Scan for Plugins**, and enable **Dropbox Mount**.
   (Or `dms ipc call plugins enable rcloneDropbox`.)
2. **Settings → Appearance → DankBar Layout** — add **Dropbox Mount** to a bar section.

Uninstall with `./install.sh --uninstall`.

### Manual install

The plugin is just a directory. Copy `plugin/` to
`~/.config/DankMaterialShell/plugins/DropboxMount/` and make `dropbox-mount.sh` executable.

## Usage

**The bar pill** reflects mount state and doubles as the popout trigger:

| Icon | Meaning |
|---|---|
| `cloud_done`, accent colour | Mounted |
| `cloud` | Not mounted, network available |
| `cloud_off` | No network |
| `cloud_sync` | Mounting or unmounting (badge spins) |

**The popout** has three sections:

- **Status card** — mount state, mount path, and account usage pulled from `rclone about`. The usage
  bar turns red past 90% full. Usage refreshes when the popout opens.
- **Action tiles** — a single Mount/Unmount tile that swaps with state, **Open folder** (enabled only
  while mounted), and **Dropbox web**.
- **Activity log** — collapsed by default. Expands to the last 300 lines of the rclone log,
  interleaved with the plugin's own actions.

The refresh icon in the header re-pulls status, usage, and (if open) the log.

## Configuration

**Settings → Plugins → Dropbox Mount**:

| Option | Default | Behaviour |
|---|---|---|
| **Automount on startup** | On | Mount when DMS starts, once the network is reachable. If there is no connection at login, it waits up to 60 s and mounts as soon as one appears. |

Settings persist to `~/.config/DankMaterialShell/plugin_settings.json` under the `rcloneDropbox` key.

Everything else lives at the top of `plugin/dropbox-mount.sh` and is environment-overridable:

| Variable | Default |
|---|---|
| `RCLONE_REMOTE` | `Dropbox:` |
| `DROPBOX_MOUNT_POINT` | `$HOME/Dropbox` |
| `DROPBOX_LOG_FILE` | `${XDG_STATE_HOME:-$HOME/.local/state}/dms-rclone-dropbox.log` |
| `DROPBOX_PROBE_URL` | `https://www.dropbox.com` |

## Architecture

The plugin is deliberately split: **all privileged and stateful work lives in a shell script**, and
the QML is a thin reactive view over it. That keeps the script independently testable and means the
mount behaves identically whether it is driven by the widget or from a terminal.

### System context (C4 level 1)

```mermaid
C4Context
    title System Context — Dropbox Mount plugin

    Person(user, "User", "Wants Dropbox files in the local filesystem")

    System(plugin, "Dropbox Mount plugin", "Bar widget + mount script")

    System_Ext(dms, "DankMaterialShell", "Quickshell-based desktop shell")
    System_Ext(rclone, "rclone", "Mounts cloud storage over FUSE")
    System_Ext(dropbox, "Dropbox API", "Remote file storage")
    System_Ext(fs, "Local filesystem", "~/Dropbox mount point")

    Rel(user, plugin, "Clicks the bar pill / toggles settings")
    Rel(plugin, dms, "Hosted by; reads network state and settings")
    Rel(plugin, rclone, "Runs mount / unmount / about")
    Rel(rclone, dropbox, "Syncs over HTTPS")
    Rel(rclone, fs, "Presents a FUSE mount")
    Rel(user, fs, "Reads and writes files")
```

### Containers (C4 level 2)

```mermaid
C4Container
    title Containers — Dropbox Mount plugin

    Person(user, "User")

    Container_Boundary(dmsb, "DankMaterialShell process") {
        Container(widget, "DropboxWidget.qml", "QML / PluginComponent", "Bar pill and popout; polls state, dispatches actions")
        Container(settings, "DropboxSettings.qml", "QML / PluginSettings", "Automount toggle")
        Container(check, "StartupCheck.qml", "QML / QtObject", "Blocks activation if rclone or the remote is missing")
        Container(svc, "DMS services", "Proc, NetworkService, SettingsData, ToastService", "Process execution, link state, persistence, notifications")
    }

    Container_Boundary(disk, "Filesystem") {
        Container(script, "dropbox-mount.sh", "Bash", "status / mount / unmount / open / about / logs")
        ContainerDb(log, "dms-rclone-dropbox.log", "Log file", "rclone output plus plugin actions")
        ContainerDb(prefs, "plugin_settings.json", "JSON", "enabled + automount")
    }

    System_Ext(rclone, "rclone")

    Rel(user, widget, "Clicks")
    Rel(user, settings, "Toggles automount")
    Rel(widget, svc, "Proc.runCommand / reads networkStatus")
    Rel(svc, script, "sh -c")
    Rel(settings, prefs, "Writes via SettingsData")
    Rel(widget, prefs, "Reads via pluginData")
    Rel(script, rclone, "Executes")
    Rel(script, log, "Appends")
    Rel(widget, log, "Tails for the log panel")
    Rel(check, rclone, "Probes on enable")
```

### Mount sequence

The connectivity gate is the interesting part — the shell's `networkStatus` is only a **link-layer**
signal, so the script independently confirms the internet is actually reachable before mounting.

```mermaid
sequenceDiagram
    autonumber
    participant U as User / startup
    participant W as DropboxWidget.qml
    participant N as NetworkService
    participant S as dropbox-mount.sh
    participant R as rclone

    U->>W: Click Mount (or automount at login)
    W->>N: Is the link up?
    N-->>W: wifi
    W->>S: mount, wait up to 60s
    activate S
    S->>S: flock, serialise concurrent attempts
    S->>S: Already mounted? If so, exit 0
    S->>S: curl probe for real reachability
    alt Unreachable
        S->>S: Retry until the wall-clock budget expires
        S-->>W: exit 1, no internet connection
        W-->>U: Error toast
    else Reachable
        S->>R: rclone mount, vfs-cache-mode full, daemon
        R-->>S: Fork
        S->>S: Poll mountpoint up to 10s
        S-->>W: exit 0, mounted
        W-->>U: Success toast, pill turns accent
    end
    deactivate S
```

### Automount decision

Automount must not run before DMS has injected the plugin's settings, or a default-on toggle fires
even when the user turned it off. See [Design notes](#design-notes).

```mermaid
stateDiagram-v2
    [*] --> Constructed
    Constructed --> AwaitingInjection: Component.onCompleted
    AwaitingInjection --> SettingsReady: pluginId + pluginService injected
    SettingsReady --> StatusKnown: first status poll returns

    StatusKnown --> Skip: automount off
    StatusKnown --> Skip: already mounted
    StatusKnown --> WaitingForNetwork: online == false
    StatusKnown --> Mounting: online == true

    WaitingForNetwork --> Mounting: NetworkService reports a link
    Mounting --> Mounted: script exit 0
    Mounting --> Failed: script exit != 0

    Skip --> [*]
    Mounted --> [*]
    Failed --> [*]
```

### File layout

```
plugin/
├── plugin.json          Manifest: id, surfaces, permissions, dependency list
├── dropbox-mount.sh     All mount logic. Independently runnable.
├── DropboxWidget.qml    PluginComponent — bar pill, popout, polling, automount
├── DropboxSettings.qml  PluginSettings — the automount toggle
└── StartupCheck.qml     QtObject — dependency gate run when the plugin is enabled
```

## The mount script standalone

`plugin/dropbox-mount.sh` has no dependency on DMS and is useful on its own:

```bash
dropbox-mount.sh status            # exit 0 mounted, 1 not
dropbox-mount.sh mount             # idempotent; fails fast if offline
dropbox-mount.sh mount --wait 60   # wait up to 60 s for connectivity first
dropbox-mount.sh unmount
dropbox-mount.sh open              # open the mount point in the file manager
dropbox-mount.sh about             # account quota as JSON
dropbox-mount.sh logs 300          # tail the log
```

Because it is idempotent and exit-code correct, it also drops straight into a systemd user unit or a
cron job if you would rather not depend on the shell being up.

## Design notes

Three things in here are non-obvious enough to be worth writing down.

**1. The `--daemon` process inherits the lock file descriptor.**
The script serialises with `flock` on fd 9 so a double-click cannot spawn two rclone daemons. But
`rclone mount --daemon` is long-lived and inherits open descriptors — including the lock — so it
held the lock forever and every later invocation blocked until the flock timeout. The fix is to
close the descriptor for that one command:

```bash
rclone mount "$REMOTE" "$MOUNT_POINT" ... --daemon 9>&-
```

**2. `pluginData` is empty for the first moments of a widget's life.**
DMS constructs the widget object and *then* injects `pluginId` and `pluginService`. Any startup
decision read from `pluginData` before that sees `{}` and falls through to its default. For a
default-on boolean like automount, that means it fires even when the user disabled it. Gate on
injection having happened, and re-evaluate when the data lands:

```qml
readonly property bool settingsReady: !!pluginService && pluginId !== ""

function maybeAutoMount() {
    if (!settingsReady || !statusKnown) return
    // ... real decision here
}

onPluginDataChanged: maybeAutoMount()
```

Relatedly: `pluginData.automount || true` is **always** `true`. Use
`pluginData.automount !== undefined ? pluginData.automount : true`.

**3. A DMS plugin cannot be split across QML files.**
DMS loads plugin QML with a `?t=<timestamp>` cache-buster appended to the URL, which breaks QML's
implicit same-directory type resolution — a sibling `ActionTile.qml` fails with `ActionTile is not a
type`, and `import "."` does not help. Only an absolute-path import works, which costs portability.
The action tiles here are therefore inlined as a `Repeater` over a **static** model of 3, with the
per-tile state derived from `index`, so state changes rebind rather than rebuild the delegates.

## Troubleshooting

**The plugin will not enable.** `StartupCheck.qml` blocks activation when `rclone`, `fusermount3`,
or a remote named exactly `Dropbox:` is missing; the toast names the cause. Verify with
`rclone listremotes`.

**Unmount says the mount is busy.** Something has a file open under `~/Dropbox`. Find it with
`lsof +D ~/Dropbox` (or `fuser -vm ~/Dropbox`) and close it. The script deliberately refuses to force
a lazy unmount, which can lose unflushed writes.

**Automount did not fire.** It needs reachability, not just a link — the script probes
`DROPBOX_PROBE_URL` and waits up to 60 s. Check the log:
`dropbox-mount.sh logs 50`.

**Nothing appears in the bar.** Enabling a plugin and placing it on the bar are separate steps.
Settings → Appearance → DankBar Layout.

**Editing `plugin_settings.json` by hand does nothing.** DMS holds it in memory and does not reliably
pick up external writes. Worse, the plugin's `enabled` flag lives in that same file — overwrite the
file without it and the plugin silently disables. Use the Settings UI.

**Inspecting plugin errors:**

```bash
dms ipc call plugins status rcloneDropbox
dms ipc call plugins reload rcloneDropbox
journalctl --user -f | grep -i rcloneDropbox
```

Note that `console.log` from a plugin does **not** reach the journal — to debug, shell out and write
to a file.

## Adapting it to another remote

The plugin is not Dropbox-specific beyond its defaults and labels. For a second remote — say
Fastmail over WebDAV — copy the plugin directory and change:

1. `plugin.json` → a new unique `id` (must match `^[a-zA-Z][a-zA-Z0-9]*$` — no hyphens or
   underscores), plus `name` and `description`.
2. `dropbox-mount.sh` → `RCLONE_REMOTE`, `DROPBOX_MOUNT_POINT`, `DROPBOX_LOG_FILE`, `DROPBOX_PROBE_URL`.
3. `DropboxWidget.qml` → the `script` path, the `Proc.runCommand` ID prefixes (they namespace the
   debounce, so they must not collide), and the web URL.
4. `DropboxSettings.qml` and `StartupCheck.qml` → the `pluginId` / remote name.

Both plugins can then run side by side in the same bar.

## Resources

**DankMaterialShell**
- [Repository](https://github.com/AvengeMedia/DankMaterialShell)
- [Plugin development docs](https://danklinux.com/docs/dankmaterialshell/plugin-development)
- [Plugin directory](https://danklinux.com/plugins)
- [Plugin registry](https://github.com/AvengeMedia/dms-plugin-registry)
- [First-party plugins](https://github.com/AvengeMedia/dms-plugins) — good reference implementations

If DMS is installed, a readable copy of the entire shell source, the 1774-line plugin API README,
and twelve example plugins ship locally at `/usr/share/quickshell/dms-greeter/PLUGINS/`. That is the
best reference there is.

**Quickshell**
- [Documentation](https://quickshell.outfoxxed.me/)
- [`Quickshell.Io` — Process, StdioCollector](https://quickshell.outfoxxed.me/docs/types/Quickshell.Io/)

**rclone**
- [Dropbox backend](https://rclone.org/dropbox/)
- [`rclone mount`](https://rclone.org/commands/rclone_mount/)
- [VFS cache modes](https://rclone.org/commands/rclone_mount/#vfs-file-caching) — why this uses `--vfs-cache-mode full`

## License

MIT — see [LICENSE](LICENSE).
