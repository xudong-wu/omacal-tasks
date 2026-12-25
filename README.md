# OmaCal Tasks

An [Omarchy](https://omarchy.org/) shell bar widget and keyboard-driven panel for managing **CalDAV, iCloud, and local tasks** via [OmaCal](https://omacal.app/).

While OmaCal's built-in `omacal.upcoming` widget surfaces tasks with due dates alongside meetings, **OmaCal Tasks** gives you a dedicated bar indicator and checklist panel for **all** your tasks—including undated todos—with quick add, filtering, priority/due editing, and live theme & language integration.

![OmaCal Tasks preview](preview.png)

## Features

- **All CalDAV / iCloud / local tasks** — reads directly from OmaCal's synced local database (`omacal tasks --all --json`), including undated tasks and recently completed items.
- **Bar indicator** — shows a checklist icon and optional open count, highlighting in your theme's urgent color when any task is overdue (or dimmed when you're all caught up).
- **Quick Add from anywhere** — right-click the bar icon, press `n` in the panel, or bind a hotkey to `omarchy-shell xudong.omacal-tasks add` to add a task with list, due date, and priority.
- **Inline editing & completion** — tick tasks off (`Space`/`Enter`), mark them *In progress*, *Cancel*, or adjust due dates (`Today`, `Tomorrow`, `Next week`, `No date`) and priority (`High`, `Medium`, `Low`, `None`) inline.
- **Multi-list filtering** — filter by task list with list color dots, and toggle recently completed/cancelled tasks (`d`).
- **Keyboard-first** — full `PanelKeyCatcher` support (`j`/`k`, `Space`/`Enter`, `e`, `n`, `d`, `r`, `o`, `Esc`, `Tab`).
- **Zero idle polling** — refreshes on panel open and when OmaCal updates `~/.local/state/omacal/upcoming.json`. Optional periodic polling can be enabled in `shell.json`.
- **Live Omarchy theme & i18n** — follows your active Omarchy theme, font scale, corner radius, reduced-motion setting, and language (`en`, `zh-CN`, `ja`).
- **Hardened UI** — every text element uses `Text.PlainText`, tooltips neutralize markup and bidi overrides, and all `omacal` calls use strict argv arrays (zero shell interpolation).

## Requirements

- [Omarchy](https://omarchy.org/) shell (Quickshell-based)
- [OmaCal](https://omacal.app/) with the `omacal` CLI on your `PATH` and at least one task list configured (CalDAV, iCloud, or an on-device list in OmaCal's Tasks pane)
  - Reads work offline even when OmaCal is closed; writes require the OmaCal app to be running (the panel shows a one-click **Open OmaCal** button if needed).

## Installation

Install directly from GitHub with Omarchy's plugin manager:

```bash
omarchy plugin add https://github.com/xudong-wu/omacal-tasks.git --enable
```

Or install from a local clone:

```bash
git clone https://github.com/xudong-wu/omacal-tasks.git ~/.config/omarchy/plugins/xudong.omacal-tasks
omarchy plugin validate ~/.config/omarchy/plugins/xudong.omacal-tasks
omarchy plugin enable xudong.omacal-tasks --section right
```

Update later with:

```bash
omarchy plugin update xudong.omacal-tasks
```

## Keyboard Shortcuts

When the panel is open (outside the quick-add text field):

| Key | Action |
| --- | --- |
| `j` / `k` or `↓` / `↑` | Move selection |
| `Space` / `Enter` | Toggle selected task done / reopen |
| `e` or `→` | Expand / collapse task details and quick edits |
| `←` / `Esc` | Collapse details, close quick add, or close panel |
| `n` or `/` | Open Quick Add |
| `d` | Toggle recently completed & cancelled tasks |
| `r` | Refresh from OmaCal |
| `o` | Launch OmaCal |
| `Tab` / `Shift+Tab` | Switch to neighboring bar panel |

Mouse shortcuts on the bar widget:

- **Left click**: toggle the panel
- **Right click**: open the panel straight into Quick Add

## Configuration (`shell.json`)

You can customize widget options in `~/.config/omarchy/shell.json` under the `xudong.omacal-tasks` bar entry (or via `omarchy bar set xudong.omacal-tasks <key> <value>`):

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `showCount` | `boolean` | `true` | Show the open task count beside the bar icon |
| `showDone` | `boolean` | `false` | Show recently completed/cancelled tasks by default |
| `defaultList` | `string` | `""` | Pre-select a task list by name (empty shows all lists) |
| `refreshMinutes` | `number` | `0` | Optional background refresh interval in minutes (`0` disables idle polling; clamped to `1–60` when enabled) |

Example:

```bash
omarchy bar set xudong.omacal-tasks showCount true
omarchy bar set xudong.omacal-tasks refreshMinutes 5
```

## IPC & Hyprland Keybindings

The plugin registers the `xudong.omacal-tasks` IPC target:

```bash
omarchy-shell xudong.omacal-tasks toggle   # Toggle panel
omarchy-shell xudong.omacal-tasks add      # Open panel directly in Quick Add
omarchy-shell xudong.omacal-tasks refresh  # Refresh task list
omarchy-shell xudong.omacal-tasks status   # JSON status summary
```

## Development & Testing

```bash
# Unit & adversarial input tests
node tests/model-test.js

# Manifest, safety sink, and translation parity checks
node tests/ui-contract.js

# Omarchy manifest validation
omarchy plugin validate .

# Offscreen visual & keyboard flow verification (requires Quickshell)
python3 tests/render.py --theme tokyo-night en zh-CN ja
python3 tests/render.py --theme flexoki-light en

# Live bar widget preview
omarchy agent look plugin .
```

## License

[MIT](LICENSE)
