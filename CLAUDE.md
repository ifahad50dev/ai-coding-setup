# ai-coding-setup

One-line installer for an AI coding setup built on the Herdr desktop app. macOS and Linux only; Windows users run it in WSL (decided by the user, so don't add PowerShell back).

- Repo: https://github.com/ifahad50dev/ai-coding-setup (public: the `curl | bash` one-liner needs a public raw URL)
- **Herdr desktop app only** (`herdr-app`, on herdr-core `hc`), decided by the user on 2026-12-24 after trying cmux and going back. Don't add the older herdr TUI (`herdr`), its plugins, `herdr integration`, its skill or its `ctrl+a` prefix, and don't add cmux. Ghostty is installed only for `terminal-browser open --ssh` in a window beside the app (the user's workaround for remote browsing); don't bring back its shortcut config.
- Files: `setup.sh` (the whole installer) and `README.md` (user-facing docs). Keep the README's step and agent tables in sync with `setup.sh`.
- **User's own guide:** `~/OBSIDIAN-VAULT/Technical/AI/IDE Setup/Overview.md` (Obsidian, only on the user's Mac, not in this repo). Read it for how the user actually uses this setup. When a change affects setup steps, tools, shortcuts or remote access, update it in the same task. Keep it short and easy to scan: numbered steps and small tables, no internals. Keep anything the user added.
- One-liner: `curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash`
- Non-interactive: `... | bash -s -- --agents claude,omp --remote user@host`

## What the script does (9 steps)

`APP_GUI` is set when there's a desktop: macOS, or `DISPLAY`/`WAYLAND_DISPLAY` set and not WSL. Without it, only herdr-core is installed, and the app parts of steps 6 and 7 are skipped.

1. Installs curl and git (brew/apt/dnf/pacman/zypper/apk), and Node >= 22.20 via nvm if Node is missing or too old. Adds `~/.local/bin` to PATH in the shell rc file. **Fatal if it fails.**
2. Herdr: `releases.herdr.dev/app/install.sh` (`~/Applications/Herdr.app` or `~/.local/share/herdr-app`, plus herdr-core if missing), or only `releases.herdr.dev/core/install.sh`. **Fatal if it fails.**
3. Agents the user picks: installs the agent if it's missing and creates its config dir.
4. `herdr-core` skill, written to `~/.claude/skills` and `~/.agents/skills` (omp reads the latter) by `write_skill`, which never overwrites.
5. ttt: runs ttt's install.sh, then clones Fishason/ttt-auto-save into `~/.config/ttt/plugins/` and adds it to `~/.config/ttt/plugins.ttt.json` (using node).
6. terminal-browser: runs its install.sh with `TERMINAL_BROWSER_SKIP_SETUP=1`, on Linux installs missing Chromium libraries (apt only) and runs its `apparmor.sh`, then links its agent skill. With `APP_GUI`: installs jq if missing and writes the `terminal-browser-herdr` skill, then (its own `step`, also numbered 6) installs Ghostty: brew cask on macOS, distro package or else snap on Linux, no config.
7. `app_keys` (needs `APP_GUI`), in `~/.config/herdr-app` (or `HERDR_APP_HOME`): adds `global["cmd-e"]` (Linux `ctrl-alt-e`; `ctrl-shift-e` is Herdr's own "split down" there) = `tab.new` running `ttt` to keys.json; clones the shipped `menu` mod to `my-menu` with **Split up**, and `sheet-tabs` to `my-sheet-tabs` with a globe button that opens terminal-browser; clones `layouts/main.json` to `my-layout.json` using both; appends notes to `AGENTS.local.md`. Each part is skipped if it's already there. Switches to `my-layout` only when it was just created and the layout is unset or `main`.
8. macOS only: sets `keyboard.modifierKey = "control+super"` in ttt's settings.json and writes `~/.config/ttt/keybindings.json` (backing up a different existing file).
9. Optional remote: `hc machine add user@host --install`, skipped if `hc machine ls` already has that target or name.

Both questions (which agents, which remote) are asked before step 1. Re-running is safe: every step skips what's already done.

## Adding an agent

Add one line to the `AGENTS` array: `name|binary|config dir|install command`. The user wants agents to be opt-in: never install one they didn't pick.

## Hard-won lessons (bugs we actually hit)

- **`curl | bash` reads the script from stdin.** A child process that reads stdin (npx did) swallows the rest of the script, and bash then exits silently after that step. Fix: keep the whole script inside `main() { ... }; main "$@"`. Never remove that wrapper.
- **`set -e` is ignored in a subshell that sits on the left of `||`.** `( set -e; fn ) || handle` never fails. `step()` uses `( set -e; "$@" ); rc=$?` instead. Don't "simplify" it back.
- **Ubuntu's apt Node is too old**, so use nvm, not apt. `nvm.sh` breaks under `set -u`, so wrap it in `set +u ... set -u`.
- **The ttt installer puts the binary in `~/.local/bin` on Linux** (`/usr/local/bin` on macOS). New shells only find it if that's on PATH, which is why step 1 adds it to the rc file.
- **GitHub serves `raw.githubusercontent.com/.../main/` from a cache for about 5 minutes.** To test a push straight away, use the commit-SHA URL.
- **ttt keybindings.json overrides per command:** overriding a command drops all its default keys, so the defaults to keep are listed again. ttt has no `cmd`/`super` modifier; Cmd comes from `modifierKey = "control+super"`, so Cmd+X and Ctrl+X are the same shortcut. The Herdr app takes its own Cmd shortcuts first, so some never reach ttt.
- **Unix socket paths max out at 104 chars on macOS.** Testing with a long fake `HOME` (e.g. the scratchpad) makes sockets fail with `sun_path` errors; use `mktemp -d` for a test HOME.
- **`cmd | grep -q x` under `pipefail` can report "not found".** grep exits on the first match, `cmd` dies of SIGPIPE (141), and pipefail returns that. Use `grep x >/dev/null`.
- **`terminal-browser setup` asks a question on `/dev/tty`**, even under `curl | bash`. Any other command links the skill silently, but only once per version, so step 6 deletes the `setup-version` marker and runs `config path`. It has to run after the agents step: it only links for agents whose config dir exists.
- **The app writes keys.json, layouts and mods only when it first opens.** `app_keys` opens it (`open -g -b dev.herdr.app`, or `herdr-app` on Linux) and waits up to 30s; if that fails, the user opens it once and re-runs.
- **Herdr restores its own mods and layouts on every start**, so never edit those; patch a copy. The patches are anchored: if an anchor is missing (a new app version), that item is skipped with a message and `my-layout` keeps the shipped mod.
- **Any edit to the app's keys.json makes the whole file the user's:** app updates stop adding new default shortcuts. Only edit it when the ttt key is missing.
- **terminal-browser mistakes the Herdr app for Ghostty** (zenbu-labs/terminal-browser#291), so its `--split`, `ls` and `action` fail there. The `terminal-browser-herdr` skill works around it; drop it from the script once the bug is fixed.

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
- App step alone: copy `~/.config/herdr-app` into a `mktemp -d` folder, delete `mods/my-*`, `layouts/my-*.json` and `AGENTS.local.md`, and run `app_keys` with `HERDR_APP_HOME` pointing there, then `herdr-app check <mod folder>`. Use `bash -c`: in zsh an unmatched glob aborts the whole `rm`, leaving the old copies in place.
- Real remote: `ssh ubuntu@ovh-workspace` (Ubuntu 26.04, x86_64; the user is `ubuntu`, not the local username). The user wants fixes made in the script and then checked by running the one-liner there, never by installing things on the box by hand.

## Where things live on the user's machines

- Herdr app: `~/Applications/Herdr.app` (macOS), home `~/.config/herdr-app` (`keys.json`, `layouts/`, `mods/`, `shared.json` holds the chosen layout, `AGENTS.md` is its manual). `ctrl-alt-shift-escape` resets the layout and keys if an edit breaks them.
- This Mac uses a layout named `my-herdr` that the user made, with the browser button. Leave it, and the older `my-layout` here, alone.
- herdr-core: `~/.local/bin/hc` and `herdr-core`, machines in `hc machine ls --json`.
- ttt plugins: `~/.config/ttt/plugins/<name>`, registered in `~/.config/ttt/plugins.ttt.json`
