# ai-coding-setup

One-line installer for a Herdr-based AI coding setup: the Herdr app (desktop + phone, on herdr-core `hc`), the Herdr TUI (`herdr`), or both. macOS and Linux only; Windows users run it in WSL (decided by the user, so don't add PowerShell back).

- Repo: https://github.com/ifahad50dev/ai-coding-setup (public: the `curl | bash` one-liner needs a public raw URL)
- Files: `setup.sh` (the whole installer) and `README.md` (user-facing docs). Keep the README's step and agent tables in sync with `setup.sh`.
- One-liner: `curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash`
- Non-interactive: `... | bash -s -- --herdr app|tui|both --agents claude,omp --remote user@host`

## What the script does (8 steps)

All three questions (which Herdr: app/tui/both, default both; which agents; which remote) are asked before step 1. `want_tui` / `want_app` gate each part. `APP_GUI` is set when the app is wanted and there's a desktop (macOS, or `DISPLAY`/`WAYLAND_DISPLAY`); headless Linux gets only herdr-core.

1. Installs curl and git (brew/apt/dnf/pacman/zypper/apk), and Node >= 22.20 via nvm if Node is missing or too old. Adds `~/.local/bin` to PATH in the shell rc file. **Fatal if it fails.**
2. TUI: herdr (`curl -fsSL https://herdr.dev/install.sh | sh`). App: `curl -fsSL https://releases.herdr.dev/app/install.sh | sh` (installs `~/Applications/Herdr.app` on macOS or `~/.local/share/herdr-app` on Linux, links `herdr-app` into `~/.local/bin`, and installs herdr-core if missing). Headless: `releases.herdr.dev/core/install.sh` only. **Fatal if it fails.**
3. Agents the user picks: installs the agent if it's missing, creates its config dir, then (TUI only) runs `herdr integration install <agent>`. The app needs no integration: agents report status via OSC 7501.
4. herdr skill (TUI only): `npx -y skills add herdrdev/herdr --skill herdr -g -y`
5. ttt: runs ttt's install.sh, (TUI only) `herdr plugin install eugenioenko/ttt/herdr-plugin --yes`, then clones Fishason/ttt-auto-save into `~/.config/ttt/plugins/` and adds it to `~/.config/ttt/plugins.ttt.json` (using node).
6. TUI (`tui_keys`): sets `[keys] prefix = "ctrl+a"` in the herdr config.toml unless a prefix is set, and appends a `[[keys.command]]` binding `prefix+e` -> ttt plugin pane unless `prefix+e` or `ttt.editor` is already there, then `herdr server reload-config`. App (`app_keys`, needs `APP_GUI`): in `~/.config/herdr-app` (or `HERDR_APP_HOME`), adds `global["cmd-e"]` (Linux `ctrl-shift-e`) = `tab.new` running `ttt` to keys.json, clones the shipped `menu` mod into `mods/my-menu` patched with a **Split up** item, clones `layouts/main.json` into `layouts/my-layout.json` with `terminal_menu: "my-menu"`, switches to it if the layout is unset or `main`, and appends notes to `AGENTS.local.md`. Each part is skipped if already there.
7. macOS only: `mac_ttt_keys` sets `keyboard.modifierKey = "control+super"` in ttt's settings.json and writes `~/.config/ttt/keybindings.json` (both modes). TUI only, `ghostty_setup`: installs Ghostty and JetBrains Mono Nerd Font (brew casks), writes `~/.config/ghostty/config` (backing up a different existing file), runs `ghostty +validate-config`.
8. Optional remote: TUI installs herdr on `user@host` over SSH. App runs `hc machine add user@host --install`, skipped if `hc machine ls` already has that target or name.

At the end, if the app is wanted: a phone hint, plus (macOS) a note if Remote Login (port 22) is off. Re-running is safe: every step skips what's already done.

## Adding an agent

Add one line to the `AGENTS` array: `name|binary|config dir|install command`. The name must be a valid `herdr integration install` target (`herdr integration install --help` lists them). The user wants agents to be opt-in: never install one they didn't pick.

## Hard-won lessons (bugs we actually hit)

- **`curl | bash` reads the script from stdin.** A child process that reads stdin (npx did) swallows the rest of the script, and bash then exits silently after that step. Fix: keep the whole script inside `main() { ... }; main "$@"`. Never remove that wrapper.
- **`set -e` is ignored in a subshell that sits on the left of `||`.** `( set -e; fn ) || handle` never fails. `step()` uses `( set -e; "$@" ); rc=$?` instead. Don't "simplify" it back.
- **Ubuntu's apt Node is too old.** The `skills` CLI needs Node >= 22.20 (`npm view skills engines`), so use nvm, not apt. `nvm.sh` breaks under `set -u`, so wrap it in `set +u ... set -u`.
- **The ttt installer puts the binary in `~/.local/bin` on Linux** (`/usr/local/bin` on macOS). New shells only find it if that's on PATH, which is why step 1 adds it to the rc file.
- **TOML key order:** if config.toml already has `[[keys.command]]` but no `[keys]`, the `[keys] prefix` line has to go *before* the first `[[keys.*]]` section, not at the end of the file.
- **GitHub serves `raw.githubusercontent.com/.../main/` from a cache for about 5 minutes.** To test a push straight away, use the commit-SHA URL.
- The herdr ttt plugin only runs on Linux and macOS, and needs herdr >= 0.8.2.
- **ttt keybindings.json overrides per command:** overriding a command drops all its default keys, so the defaults to keep are listed again. ttt has no `cmd`/`super` modifier; Cmd comes from `modifierKey = "control+super"`, so Cmd+X and Ctrl+X are the same shortcut. Mac keys that differ from Ctrl (Cmd+arrows, Cmd+G, Cmd+Backspace) are translated in the Ghostty config instead.
- **Ghostty's default `super+arrow_left` sends ctrl+a**, herdr's prefix. The Ghostty override is required.
- **`ghostty +validate-config` on a TTY writes control codes that wipe earlier output.** Pipe it through `cat`.
- **Unix socket paths max out at 104 chars on macOS.** Testing with a long fake `HOME` (e.g. the scratchpad) makes herdr fail with `sun_path` errors; use `mktemp -d` for a test HOME.
- The herdr remote syntax is `herdr --remote user@host`, without `ssh` in front.
- **`cmd | grep -q x` under `pipefail` can report "not found".** grep exits on the first match, `cmd` dies of SIGPIPE (141), and pipefail returns that. It made `herdr plugin list | grep -q ttt.editor` reinstall the plugin on every run. Use `grep x >/dev/null`.
- **Herdr app and TUI are separate stacks.** The app (`herdr-app`, config `~/.config/herdr-app`, docs in its `AGENTS.md`) runs terminals in herdr-core (`hc`, config `~/.config/herdr-core`), not in the `herdr` server. TUI plugins, `herdr integration`, the herdr skill and config.toml don't apply to it. The phone app only talks to herdr-core.
- **The app writes keys.json, `layouts/main.json` and `mods/menu/` only when it first opens.** `app_keys` opens it (`open -g -b dev.herdr.app`) and waits up to 30s; if that fails, the user opens it once and re-runs.
- **Any edit to the app's keys.json makes the whole file the user's:** app updates stop adding new default shortcuts. Only edit it when the ttt key is missing.
- **my-menu is a patch, not a copy:** `app_keys` applies 5 anchored replacements to the installed `menu` mod. If an anchor is missing (a new app version changed the menu), it skips Split up instead of writing a broken mod. Check a generated mod with `herdr-app check <mod folder>`.
- **The port-22 check only works on macOS.** On Linux, sshd may be socket-activated or on another port, and Tailscale SSH needs no sshd at all, so the script doesn't check there.

## How to test (do this before saying it works)

- `bash -n setup.sh` (no shellcheck installed locally). The Bash tool runs zsh, so test bash-specific behaviour with `bash -c '...'`.
- Full run in a fresh container, **piped the same way users run it** (running it from a file hides stdin bugs):
  ```sh
  docker run --rm -v "$PWD/setup.sh:/setup.sh:ro" ubuntu:24.04 bash -c '
  apt-get update -qq >/dev/null && apt-get install -y -qq sudo curl git >/dev/null 2>&1
  echo "ubuntu ALL=(ALL) NOPASSWD:ALL" >/etc/sudoers.d/u
  su - ubuntu -c "cat /setup.sh | bash -s -- --agents claude"'
  ```
  (The image already has an `ubuntu` user, so don't `useradd` it.)
  Docker isn't installed on the user's Mac. Without it, pipe the local file over SSH the same way: `cat setup.sh | ssh ubuntu@ovh-workspace 'bash -s -- --herdr both --agents claude'`.
- Test the app step without touching the real app: copy `~/.config/herdr-app` into a `mktemp -d` folder, delete `mods/my-menu`, `layouts/my-layout.json` and the `cmd-e` key, then run `app_keys` with `HERDR_APP_HOME` pointing there. Extract the function with awk up to the `if [ -n "$APP_GUI" ]` line, not `sed '/^}/'`: the embedded JS has `}` at column 0.
- Real remote: `ssh ubuntu@ovh-workspace` (Ubuntu 26.04, x86_64; the user is `ubuntu`, not the local username). The user wants fixes made in the script and then checked by running the one-liner there, never by installing things on the box by hand.

## Where things live on the user's machines

- herdr config: `~/.config/herdr/config.toml` (overridden by `HERDR_CONFIG_PATH` or `XDG_CONFIG_HOME`). After editing it, run `herdr server reload-config` to apply the changes.
- Installed herdr plugins: `~/.config/herdr/plugins/github-installations/`
- ttt plugins: `~/.config/ttt/plugins/<name>`, registered in `~/.config/ttt/plugins.ttt.json`
- Agent config dirs: `~/.claude`, `~/.omp`. They must exist before `herdr integration install` runs.
- Herdr app: `~/Applications/Herdr.app` (macOS), home `~/.config/herdr-app` (`keys.json`, `layouts/`, `mods/`, `shared.json` holds the chosen layout, `AGENTS.local.md` for the user's notes). `ctrl-alt-shift-escape` resets the layout and keys if an edit breaks them.
- herdr-core: `~/.local/bin/hc` and `herdr-core`, machines in `hc machine ls --json`.
