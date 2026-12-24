# AI Coding Setup

One command sets up the [Herdr](https://herdr.dev) desktop app for AI coding agents, the agents you pick, the [ttt](https://github.com/eugenioenko/ttt) editor with Auto Save, and [terminal-browser](https://terminal-browser.com), plus the skills that teach agents to use them. It also adds a few things to Herdr: a key to open ttt, a browser button, and a **Split up** menu item. On macOS you get Cursor/VS Code-style Cmd and Option shortcuts in ttt.

Supports **macOS (Apple silicon) and Linux**. On Windows, run it inside [WSL](https://learn.microsoft.com/windows/wsl/install) (`wsl --install`, then open the Ubuntu terminal).

**Linux servers and WSL** have no desktop for the app to open on, so they get only herdr-core (`hc`), the program that runs Herdr's terminals. You use them from the Herdr app on another machine.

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
| 1 | Base deps | Installs `curl` and `git` if missing (brew, apt, dnf, pacman, zypper or apk), plus Node 22 via [nvm](https://github.com/nvm-sh/nvm) if Node is missing or older than 22.20 |
| 2 | Herdr | **Desktop:** `curl -fsSL https://releases.herdr.dev/app/install.sh \| sh`, which also installs herdr-core. The app updates itself after that. **Servers and WSL:** only herdr-core, from `releases.herdr.dev/core/install.sh` |
| 3 | Agents (only the ones you pick) | Installs the agent if it's missing. Herdr needs no integration for them |
| 4 | Agent skill | Adds the `herdr-core` skill, which points agents to `hc --skill` and `herdr-app --skill` |
| 5 | ttt + Auto Save | Installs `ttt`, then clones [ttt-auto-save](https://github.com/Fishason/ttt-auto-save) into `~/.config/ttt/plugins` and enables it |
| 6 | terminal-browser | Installs [terminal-browser](https://github.com/zenbu-labs/terminal-browser) and its agent skill. With the app, it also adds the `terminal-browser-herdr` skill, a workaround for [a bug](https://github.com/zenbu-labs/terminal-browser/issues/291) that breaks its split and list commands inside Herdr, and `jq`, which that skill uses. On Linux it also adds the AppArmor profile Chromium needs and, with apt, any missing system libraries |
| 6 | Ghostty | Installs [Ghostty](https://ghostty.org), used to [browse through a remote machine](#day-to-day). macOS: Homebrew. Linux: apt, pacman or zypper, or else snap. Skipped without a desktop. No config is written |
| 7 | Herdr app | Adds a key that opens ttt, a browser button and a **Split up** menu item (see below). Skipped without a desktop |
| 8 | macOS shortcuts (macOS only) | Sets `keyboard.modifierKey = "control+super"` in `~/.config/ttt/settings.json` and writes `~/.config/ttt/keybindings.json`. An existing file that differs is backed up as `*.bak.<timestamp>` |
| 9 | Remote (optional) | `hc machine add user@host --install` copies herdr-core to the machine and adds it to the app |

## Agents

| Agent | Install command used when it's missing | Config dir |
|-------|----------------------------------------|------------|
| `claude` (Claude Code) | `curl -fsSL https://claude.ai/install.sh \| bash` | `~/.claude` |
| `omp` (oh-my-pi) | `curl -fsSL https://omp.sh/install \| sh` | `~/.omp` |

**Adding an agent later:** add one line to `AGENTS` at the top of `setup.sh`.

## What it adds to the Herdr app

- **ttt key:** `Cmd+E` (Linux: `Ctrl+Alt+E`) opens ttt in a new tab.
- **Browser button:** a globe at the top right, after Files and Changes, opens terminal-browser in a split on the right.
- **Split up:** in the terminal's right-click menu, after Split down.

The button and the menu item are copies of Herdr's own `sheet-tabs` and `menu` mods (`my-sheet-tabs` and `my-menu`), used by a copy of its `main` layout (`my-layout`). The script switches to `my-layout` when it creates it, unless you've picked a layout other than `main`. To switch yourself, press `Cmd+Shift+L` (Linux: `Ctrl+Shift+L`) until it shows. If a Herdr update changes those mods so the script can't patch them, it says so and skips that item.

If the app has never been opened, the script opens it once so it writes its default files.

## Day-to-day

| Task | Command |
|------|---------|
| Open the window | Open Herdr from your apps, or run `herdr-app` |
| List terminals and agents | `hc ls` |
| Other machines | `hc machine ls` |
| Run an agent on another machine | `hc run --on <machine> --bg claude` |
| Reset the layout and keys if you break them | `Ctrl+Alt+Shift+Escape` |

**Browser in a pane:** click the globe, or ask your agent to open a page. Update it with `terminal-browser upgrade`.

**Browsing through a remote machine:** to see a remote machine's `localhost` or anything else on its network, use a separate [Ghostty](https://ghostty.org) window beside the Herdr app. In Ghostty, on your own machine, run:

```sh
terminal-browser open --ssh user@host localhost:3000
```

The page loads through the remote machine and shows in Ghostty. Keep using the Herdr app for everything else, including the terminals and agents on that machine. You need:

- **terminal-browser on your own machine:** this script installs it.
- **SSH access to the remote machine:** check that `ssh user@host` works first.
- **Ghostty:** this script installs it on macOS and Linux desktops.

**Auto Save modes:** press `Ctrl+P` in ttt, then pick **Auto Save: Save After Delay** (the default, 1s), **Save When Switching Files**, **Off**, or **Set Delay**.

**macOS shortcuts in ttt:** Cmd and Ctrl are the same key in ttt. The Herdr app keeps its own Cmd shortcuts (`Cmd+P`, `Cmd+D`, `Cmd+W`, `Cmd+B`, `Cmd+F` and others), so those reach the app, not ttt; use Ctrl instead. To give one to ttt, set its action to `"terminal"` in the `terminal` section of `~/.config/herdr-app/keys.json`.

## Notes

- The script adds `~/.local/bin` (where Herdr, terminal-browser and the agents install) to PATH in your `~/.bashrc`, `~/.zshrc` or `~/.profile`. Open a new terminal or `source` that file afterwards, or commands will say "not found".
- `--remote` only installs herdr-core on the other machine. Run this script there too if you want the agents, ttt and terminal-browser on it.
- Once `keys.json` is edited (the script does this to add the ttt key), app updates stop adding new default shortcuts to it. That's Herdr's rule.
- If `HERDR_APP_HOME` or `XDG_CONFIG_HOME` is set, the script uses that Herdr folder instead of `~/.config/herdr-app`.
- This setup used to install the herdr TUI and set up Ghostty shortcuts for it. It no longer installs the TUI or writes a Ghostty config, and it doesn't remove either from machines that have them.
- terminal-browser won't run as root on Linux. It sends usage and crash data by default; turn that off with `terminal-browser config set telemetry.usage off` and `terminal-browser config set telemetry.crashReports off`.
- Optional ttt extras: `ripgrep` (`rg`) for search, and git for source control.
- If a step fails, the script keeps going with the others and lists the failed steps at the end. Fix the error and re-run; steps that already finished are skipped.
