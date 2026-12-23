# ai-coding-setup

One-line installer for a herdr-based AI coding setup. macOS and Linux only; Windows users run it in WSL (decided by the user, so don't add PowerShell back).

- Repo: https://github.com/ifahad50dev/ai-coding-setup (public: the `curl | bash` one-liner needs a public raw URL)
- **Herdr TUI only** (the `herdr` binary, repo herdrdev/herdr), decided by the user. Don't add the Herdr app or `herdr-core` (`hc`), or workarounds for them. Example: `PIXEL_SKIP_GRAPHICS_CHECK=1` is only needed under herdr-core; the TUI answers the kitty graphics probe itself.
- Files: `setup.sh` (the whole installer) and `README.md` (user-facing docs). Keep the README's step and agent tables in sync with `setup.sh`.
- One-liner: `curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash`
- Non-interactive: `... | bash -s -- --agents claude,omp --remote user@host`

## What the script does (9 steps)

1. Installs curl and git (brew/apt/dnf/pacman/zypper/apk), and Node >= 22.20 via nvm if Node is missing or too old. Adds `~/.local/bin` to PATH in the shell rc file. **Fatal if it fails.**
2. herdr (`curl -fsSL https://herdr.dev/install.sh | sh`). **Fatal if it fails.**
3. Agents the user picks: installs the agent if it's missing, creates its config dir, then runs `herdr integration install <agent>`.
4. herdr skill: `npx -y skills add herdrdev/herdr --skill herdr -g -y`
5. ttt: runs ttt's install.sh, then `herdr plugin install eugenioenko/ttt/herdr-plugin --yes`, then clones Fishason/ttt-auto-save into `~/.config/ttt/plugins/` and adds it to `~/.config/ttt/plugins.ttt.json` (using node).
6. terminal-browser: runs its install.sh with `TERMINAL_BROWSER_SKIP_SETUP=1`, on Linux installs missing Chromium libraries (apt only) and runs its `apparmor.sh`, then links its agent skill into `~/.claude/skills` and `~/.agents/skills` (omp reads the latter).
7. Sets `[keys] prefix = "ctrl+a"` in the herdr config.toml, unless a prefix is already set, and appends a `[[keys.command]]` binding `prefix+e` -> open the ttt plugin pane, unless `prefix+e` or `ttt.editor` is already in the file. Sets `kitty_graphics = true` (under `[terminal]`, or in place if the key already exists, even if it was `false`). Then `herdr server reload-config`.
8. Ghostty. Linux with a desktop (`DISPLAY`/`WAYLAND_DISPLAY` set, not WSL): distro package, else snap; no config is written. macOS: installs Ghostty and JetBrains Mono Nerd Font (brew casks), sets `keyboard.modifierKey = "control+super"` in ttt's settings.json (merged with node), writes the full `~/.config/ttt/keybindings.json` and `~/.config/ghostty/config` (backing up a different existing file), then runs `ghostty +validate-config`. Gives Cursor/VS Code-style Cmd/Option shortcuts in ttt via Ghostty -> herdr -> ttt.
9. Optional remote: installs herdr on `user@host` over SSH and prints `herdr --remote user@host`.

Both questions (which agents, which remote) are asked before step 1. Re-running is safe: every step skips what's already done.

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
- **`cmd | grep -q x` under `pipefail` can report "not found".** grep exits on the first match, `cmd` dies of SIGPIPE (141), and pipefail returns that. It made `herdr plugin list | grep -q ttt.editor` reinstall the plugin on every run. Use `grep x >/dev/null`.
- **`terminal-browser setup` asks a question on `/dev/tty`**, even under `curl | bash`. Any other command links the skill silently, but only once per version, so step 6 deletes the `setup-version` marker and runs `config path`. It has to run after the agents step: it only links for agents whose config dir exists.
- The herdr remote syntax is `herdr --remote user@host`, without `ssh` in front.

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
- Real remote: `ssh ubuntu@ovh-workspace` (Ubuntu 26.04, x86_64; the user is `ubuntu`, not the local username). The user wants fixes made in the script and then checked by running the one-liner there, never by installing things on the box by hand.

## Where things live on the user's machines

- herdr config: `~/.config/herdr/config.toml` (overridden by `HERDR_CONFIG_PATH` or `XDG_CONFIG_HOME`). After editing it, run `herdr server reload-config` to apply the changes.
- Installed herdr plugins: `~/.config/herdr/plugins/github-installations/`
- ttt plugins: `~/.config/ttt/plugins/<name>`, registered in `~/.config/ttt/plugins.ttt.json`
- Agent config dirs: `~/.claude`, `~/.omp/agent/extensions` (herdr fails if only `~/.omp` exists). They must exist before `herdr integration install` runs.
