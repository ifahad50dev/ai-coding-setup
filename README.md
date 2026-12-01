# AI Coding Setup

One command sets up [herdr](https://herdr.dev) (a terminal workspace for AI coding agents), the agents you pick, the herdr agent skill, the [ttt](https://github.com/eugenioenko/ttt) editor with Auto Save, and a `ctrl+a` prefix key.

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
| 2 | herdr | `curl -fsSL https://herdr.dev/install.sh \| sh` |
| 3 | Agents (only the ones you pick) | Installs the agent if it's missing, then runs `herdr integration install <agent>` |
| 4 | Agent skill | `npx skills add herdrdev/herdr --skill herdr -g` |
| 5 | ttt + Auto Save | Installs `ttt`, then `herdr plugin install eugenioenko/ttt/herdr-plugin`, then clones [ttt-auto-save](https://github.com/Fishason/ttt-auto-save) into `~/.config/ttt/plugins` and enables it |
| 6 | Prefix | Sets `[keys] prefix = "ctrl+a"` in `~/.config/herdr/config.toml`, unless a prefix is already set |
| 7 | Remote (optional) | Installs herdr on `user@host` over SSH and prints the connect command |

## Agents

| Agent | Install command used when it's missing | Config dir |
|-------|----------------------------------------|------------|
| `claude` (Claude Code) | `curl -fsSL https://claude.ai/install.sh \| bash` | `~/.claude` |
| `omp` (oh-my-pi) | `curl -fsSL https://omp.sh/install \| sh` | `~/.omp` |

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

**Open ttt in a herdr pane:** add this to `~/.config/herdr/config.toml` to bind it to `ctrl+a` then `e`:
```toml
[[keys.command]]
key = "prefix+e"
type = "shell"
command = "herdr plugin pane open --plugin ttt.editor --entrypoint editor"
description = "open TTT editor"
```

**Auto Save modes:** press `Ctrl+P` in ttt, then pick **Auto Save: Save After Delay** (the default, 1s), **Save When Switching Files**, **Off**, or **Set Delay**.

## Notes

- The script adds `~/.local/bin` (where herdr, ttt and the agents install) to PATH in your `~/.bashrc`, `~/.zshrc` or `~/.profile`. Open a new terminal or `source` that file afterwards, or commands like `ttt` will say "not found".
- The herdr ttt plugin needs herdr 0.7.0 or newer.
- If `HERDR_CONFIG_PATH` or `XDG_CONFIG_HOME` is set, the script edits that config file instead.
- Optional ttt extras: `ripgrep` (`rg`) for search, and git for source control.
- If a step fails, the script keeps going with the others and lists the failed steps at the end. Fix the error and re-run; steps that already finished are skipped.
