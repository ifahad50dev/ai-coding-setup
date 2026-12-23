# AI Coding Setup

One command sets up the [herdr TUI](https://github.com/herdrdev/herdr) (a terminal workspace for AI coding agents; not the Herdr desktop app), the agents you pick, the herdr agent skill, the [ttt](https://github.com/eugenioenko/ttt) editor with Auto Save, [terminal-browser](https://terminal-browser.com) with its agent skill, the [Ghostty](https://ghostty.org) terminal, a `ctrl+a` prefix key, and (on macOS) Cursor/VS Code-style Cmd and Option shortcuts in ttt.

Supports **macOS and Linux**. On Windows, run it inside [WSL](https://learn.microsoft.com/windows/wsl/install) (`wsl --install`, then open the Ubuntu terminal).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash
```

The script asks which agents you want (pick by number, e.g. `1,2`) and whether to set up a remote machine. Leave an answer blank to skip it. You can run it again safely: it skips anything already installed or configured.

**Without prompts** (CI, or to reinstall):
```sh
curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash -s -- --agents claude,omp --remote user@host
```

## What it does

| # | Step | Details |
|---|------|---------|
| 1 | Base deps | Installs `curl` and `git` if missing (brew, apt, dnf, pacman, zypper or apk), plus Node 22 via [nvm](https://github.com/nvm-sh/nvm) if Node is missing or older than 22.20 (the `skills` CLI needs it) |
| 2 | herdr TUI | `curl -fsSL https://herdr.dev/install.sh \| sh` |
| 3 | Agents (only the ones you pick) | Installs the agent if it's missing, then runs `herdr integration install <agent>` |
| 4 | Agent skill | `npx skills add herdrdev/herdr --skill herdr -g` |
| 5 | ttt + Auto Save | Installs `ttt`, then `herdr plugin install eugenioenko/ttt/herdr-plugin`, then clones [ttt-auto-save](https://github.com/Fishason/ttt-auto-save) into `~/.config/ttt/plugins` and enables it |
| 6 | terminal-browser | Installs [terminal-browser](https://github.com/zenbu-labs/terminal-browser) and its agent skill (for Claude Code, and in `~/.agents/skills` for omp and others). On Linux it also adds the AppArmor profile Chromium needs and, with apt, any missing system libraries |
| 7 | herdr config | Sets `[keys] prefix = "ctrl+a"` in `~/.config/herdr/config.toml` unless a prefix is already set, and binds `prefix+e` to open ttt in a pane unless `prefix+e` is already bound. Turns on images in panes (`[terminal] kitty_graphics = true`), which terminal-browser needs |
| 8 | Ghostty + macOS shortcuts | Installs [Ghostty](https://ghostty.org), a terminal that can show images, so graphical tools like terminal-browser work inside herdr. **Linux desktops:** from the distro (apt, pacman or zypper) or else snap; skipped on servers and WSL. **macOS:** installs it and JetBrains Mono Nerd Font with Homebrew, sets `keyboard.modifierKey = "control+super"` in `~/.config/ttt/settings.json`, and writes `~/.config/ttt/keybindings.json` and `~/.config/ghostty/config`. Existing files that differ are backed up as `*.bak.<timestamp>` |
| 9 | Remote (optional) | Installs herdr on `user@host` over SSH and prints the connect command |

## Agents

| Agent | Install command used when it's missing | Config dir |
|-------|----------------------------------------|------------|
| `claude` (Claude Code) | `curl -fsSL https://claude.ai/install.sh \| bash` | `~/.claude` |
| `omp` (oh-my-pi) | `curl -fsSL https://omp.sh/install \| sh` | `~/.omp/agent/extensions` |

**Adding an agent later:** add one line to `AGENTS` at the top of `setup.sh`. The name must be a valid herdr target. Run `herdr integration install --help` to see them all (codex, opencode, cursor, pi, copilot, ...).

## Day-to-day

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

**Browser in a pane:** ask your agent to open a page, or run `terminal-browser open <url> --split right`. To see `localhost` on a remote machine, run `terminal-browser open --ssh user@host <url>` on your own machine. Update it with `terminal-browser upgrade`.

**Auto Save modes:** press `Ctrl+P` in ttt, then pick **Auto Save: Save After Delay** (the default, 1s), **Save When Switching Files**, **Off**, or **Set Delay**.

## macOS shortcuts

Run herdr inside **Ghostty**, not Terminal.app (Terminal.app never passes Cmd keys to programs). In ttt you then get the usual Cursor/VS Code keys: ⌘C/V/X/Z/S/P, ⌘⇧P, ⌘←/→ for line start/end, ⌥←/→ for word jumps, ⌘D/⌘⇧L for multi-cursor, ⌘/ to comment, and so on.

- In ttt, Cmd and Ctrl are the same key (ttt has no Cmd modifier, so Cmd is mapped to Ctrl).
- Ghostty sends ⌘N, W, K, D, B, J, L, U, 0, comma and ⇧[ / ⇧] to the program in the pane. Use Ghostty's menus (or herdr) for windows and tabs. ⌘Q, ⌘T and ⌘V still belong to Ghostty.
- In plain shell panes ⌘C does nothing; copy with the mouse instead.
- Option works as Alt, so ⌥F moves a word instead of opening ttt's File menu.

## Notes

- The script adds `~/.local/bin` (where herdr, ttt and the agents install) to PATH in your `~/.bashrc`, `~/.zshrc` or `~/.profile`. Open a new terminal or `source` that file afterwards, or commands like `ttt` will say "not found".
- The herdr ttt plugin needs herdr 0.7.0 or newer.
- If `HERDR_CONFIG_PATH` or `XDG_CONFIG_HOME` is set, the script edits that config file instead.
- terminal-browser needs a terminal that supports kitty graphics (Ghostty, kitty, iTerm2, WezTerm; not Terminal.app), and on Linux it won't run as root. It sends usage and crash data by default; turn that off with `terminal-browser config set telemetry.usage off` and `terminal-browser config set telemetry.crashReports off`.
- To use terminal-browser inside `herdr --remote`, run this script on the remote machine too; step 9 only installs herdr there.
- Optional ttt extras: `ripgrep` (`rg`) for search, and git for source control.
- If a step fails, the script keeps going with the others and lists the failed steps at the end. Fix the error and re-run; steps that already finished are skipped.
