# AI Coding Setup

One command sets up [Herdr](https://herdr.dev) for AI coding agents: the **Herdr app** (desktop window plus phone app), the **Herdr TUI** (runs inside a terminal), or both. It also installs the agents you pick, the [ttt](https://github.com/eugenioenko/ttt) editor with Auto Save, a key to open ttt, and (on macOS) Cursor/VS Code-style Cmd and Option shortcuts in ttt.

Supports **macOS and Linux**. On Windows, run it inside [WSL](https://learn.microsoft.com/windows/wsl/install) (`wsl --install`, then open the Ubuntu terminal).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash
```

The script asks three questions up front:

1. Which Herdr you want: the app, the TUI, or both (blank = both)
2. Which agents you want (pick by number, e.g. `1,2`; blank = none)
3. A remote machine to set up (blank = skip)

You can run it again safely: it skips anything already installed or configured.

**Without prompts** (CI, or to reinstall):
```sh
curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash -s -- --herdr both --agents claude,omp --remote user@host
```
`--herdr` takes `app`, `tui` or `both`.

### App or TUI?

| | Herdr app | Herdr TUI |
|---|---|---|
| What it is | A desktop window. Terminals and agents run in herdr-core (`hc`), so they keep running when the window closes | A terminal multiplexer you run inside a terminal (Ghostty on macOS) |
| Phone app | Yes ([iOS](https://apps.apple.com/app/id6828898364), [Android](https://play.google.com/store/apps/details?id=dev.herdr.app)). It connects to herdr-core on each machine over SSH | No |
| ttt | `Cmd+E` (`Ctrl+Shift+E` on Linux) opens ttt in a new tab | `Ctrl+A` then `E` opens ttt in a pane (herdr plugin) |
| Customize | Files in `~/.config/herdr-app` | `~/.config/herdr/config.toml` |

The two don't share terminals or agents. The app can't run TUI plugins, which is why it opens ttt in a tab instead of a plugin pane.

On a Linux machine without a desktop (a server), choosing the app installs only herdr-core. Your phone and the Herdr app on your other machines connect to it.

## What it does

| # | Step | Details |
|---|------|---------|
| 1 | Base deps | Installs `curl` and `git` if missing (brew, apt, dnf, pacman, zypper or apk), plus Node 22 via [nvm](https://github.com/nvm-sh/nvm) if Node is missing or older than 22.20 (the `skills` CLI needs it) |
| 2 | Herdr | **App:** `curl -fsSL https://releases.herdr.dev/app/install.sh \| sh`, which also installs herdr-core (`hc`). On macOS the app goes in `~/Applications`, and it updates itself after that. Headless Linux gets only herdr-core (`releases.herdr.dev/core/install.sh`). **TUI:** `curl -fsSL https://herdr.dev/install.sh \| sh` |
| 3 | Agents (only the ones you pick) | Installs the agent if it's missing. **TUI:** runs `herdr integration install <agent>`. **App:** nothing to install, because agents report their own status (OSC 7501) |
| 4 | Agent skill (TUI) | `npx skills add herdrdev/herdr --skill herdr -g` |
| 5 | ttt + Auto Save | Installs `ttt`, clones [ttt-auto-save](https://github.com/Fishason/ttt-auto-save) into `~/.config/ttt/plugins` and enables it. **TUI:** also runs `herdr plugin install eugenioenko/ttt/herdr-plugin` |
| 6 | Keys | **TUI:** sets `[keys] prefix = "ctrl+a"` in `~/.config/herdr/config.toml` unless a prefix is already set, and binds `prefix+e` to open ttt in a pane. **App:** binds `cmd-e` (Linux: `ctrl-shift-e`) in `~/.config/herdr-app/keys.json` to open ttt in a new tab, and adds **Split up** to the terminal's right-click menu (a `my-menu` mod and a `my-layout` layout, cloned from the shipped ones). If the app has never been opened, the script opens it once so it writes its default files. Anything already there is left alone |
| 7 | macOS shortcuts (macOS only) | Sets `keyboard.modifierKey = "control+super"` in `~/.config/ttt/settings.json` and writes `~/.config/ttt/keybindings.json`. **TUI:** also installs [Ghostty](https://ghostty.org) and JetBrains Mono Nerd Font with Homebrew, and writes `~/.config/ghostty/config`. Existing files that differ are backed up as `*.bak.<timestamp>` |
| 8 | Remote (optional) | **TUI:** installs herdr on `user@host` over SSH. **App:** `hc machine add user@host --install` copies herdr-core there, and the machine shows up in the app |

## Agents

| Agent | Install command used when it's missing | Config dir |
|-------|----------------------------------------|------------|
| `claude` (Claude Code) | `curl -fsSL https://claude.ai/install.sh \| bash` | `~/.claude` |
| `omp` (oh-my-pi) | `curl -fsSL https://omp.sh/install \| sh` | `~/.omp` |

**Adding an agent later:** add one line to `AGENTS` at the top of `setup.sh`. The name must be a valid herdr target. Run `herdr integration install --help` to see them all (codex, opencode, cursor, pi, copilot, ...).

## Day-to-day

**Herdr app**

| Task | Command |
|------|---------|
| Open the window | Open Herdr from your apps, or run `herdr-app` |
| Open ttt | `Cmd+E` (Linux: `Ctrl+Shift+E`) |
| Split a terminal upwards | Right-click the terminal, then **Split up** |
| List terminals and agents | `hc ls` |
| Run an agent on a remote machine | `hc run --on <machine> --bg claude` |
| Other machines | `hc machine ls`, or Settings > Machines in the app |
| Reset the layout and keys if you break them | `Ctrl+Alt+Shift+Escape` |

**Phone:** install Herdr from the App Store or Google Play and add your machines over SSH (Tailscale works without setting up keys). To reach your Mac, turn on **System Settings > General > Sharing > Remote Login**; the script tells you if it's off.

**Herdr TUI**

| Task | Command |
|------|---------|
| Start or attach | `herdr` |
| Connect to a remote machine | `herdr --remote user@host` (herdr must be installed there first) |
| Integration status | `herdr integration status` |
| Update herdr | `herdr update` |
| Validate config | `herdr config check` |
| Reload config | `herdr server reload-config` |
| Herdr plugins | `herdr plugin list` / `herdr plugin update` |

**Open ttt in a herdr pane:** press `ctrl+a` then `e` (the script adds this binding unless `prefix+e` is already bound).

**Auto Save modes:** press `Ctrl+P` in ttt, then pick **Auto Save: Save After Delay** (the default, 1s), **Save When Switching Files**, **Off**, or **Set Delay**.

## macOS shortcuts

For the TUI, run herdr inside **Ghostty**, not Terminal.app (Terminal.app never passes Cmd keys to programs). In ttt you then get the usual Cursor/VS Code keys: ⌘C/V/X/Z/S/P, ⌘⇧P, ⌘←/→ for line start/end, ⌥←/→ for word jumps, ⌘D/⌘⇧L for multi-cursor, ⌘/ to comment, and so on.

- In ttt, Cmd and Ctrl are the same key (ttt has no Cmd modifier, so Cmd is mapped to Ctrl).
- Ghostty sends ⌘N, W, K, D, B, J, L, U, 0, comma and ⇧[ / ⇧] to the program in the pane. Use Ghostty's menus (or herdr) for windows and tabs. ⌘Q, ⌘T and ⌘V still belong to Ghostty.
- In plain shell panes ⌘C does nothing; copy with the mouse instead.
- Option works as Alt, so ⌥F moves a word instead of opening ttt's File menu.

In the **Herdr app**, the app keeps its own Cmd shortcuts (⌘P, ⌘⇧P, ⌘D, ⌘W, ⌘B, ⌘F and others in `~/.config/herdr-app/keys.json`), so those keys reach the app, not ttt. To give one to ttt, set its action to `"terminal"` in the `terminal` section of `keys.json`.

## Notes

- The script adds `~/.local/bin` (where herdr, herdr-app, hc, ttt and the agents install) to PATH in your `~/.bashrc`, `~/.zshrc` or `~/.profile`. Open a new terminal or `source` that file afterwards, or commands like `ttt` will say "not found".
- The herdr ttt plugin needs herdr 0.8.2 or newer.
- If `HERDR_CONFIG_PATH` or `XDG_CONFIG_HOME` is set, the script edits that config file instead. For the app, `HERDR_APP_HOME` picks another folder.
- Once you edit the app's `keys.json` (the script does this to add the ttt key), app updates stop adding new default shortcuts to it. That's Herdr's rule.
- The app's macOS release needs Apple silicon.
- Optional ttt extras: `ripgrep` (`rg`) for search, and git for source control.
- If a step fails, the script keeps going with the others and lists the failed steps at the end. Fix the error and re-run; steps that already finished are skipped.
