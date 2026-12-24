#!/usr/bin/env bash
# AI coding setup for macOS / Linux: Herdr desktop app (herdr-core only on servers) + chosen agents
# + agent skills + ttt (with auto save) + terminal-browser + shortcuts.
# Windows: run inside WSL.
# Usage: curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash
#   Non-interactive: ... | bash -s -- --agents claude,omp --remote user@host
# No `set -e` here: each step runs in `step`, so one failing step doesn't skip the rest.
set -uo pipefail
# Everything is inside main() so bash reads the whole file before running it. Under `curl | bash`
# the script arrives on stdin, and a child that reads stdin (npx, installers) would eat the rest.
main() {

# Agent registry: name|binary|config dir (terminal-browser only links its skill if it exists)|install command
# Add future agents here. Herdr needs no integration: agents report their own status.
AGENTS=(
  "claude|claude|$HOME/.claude|curl -fsSL https://claude.ai/install.sh | bash"
  "omp|omp|$HOME/.omp|curl -fsSL https://omp.sh/install | sh"
)
NODE_MIN="22.20" # node does the JSON edits below; older lines are end-of-life

SELECTED="" REMOTE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --agents) SELECTED="$2"; shift 2 ;;
    --remote) REMOTE="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH"
say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m!! %s\033[0m\n' "$*" >&2; }
die()  { warn "$*"; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }
# stdin is the script itself under `curl | bash`, so prompts read from the terminal.
ask()  { local a=""; if [ -r /dev/tty ]; then read -r -p "$1" a </dev/tty || true; fi; printf '%s' "$a"; }
FAILED=()
step() { # step <label> <function> [args...]: runs with errexit in a subshell, records failure
  say "$1"; local label="$1" rc; shift
  ( set -e; "$@" ); rc=$? # not `|| ...`: that would silently disable set -e inside
  [ "$rc" -eq 0 ] || { warn "FAILED: $label (exit $rc)"; FAILED+=("$label"); }
}

pkg_install() { # pkg_install <brew-name> <apt/dnf/pacman-name...>
  local brew_pkg="$1"; shift
  if   has brew;    then brew install "$brew_pkg"
  elif has apt-get; then sudo apt-get update -y && sudo apt-get install -y "$@"
  elif has dnf;     then sudo dnf install -y "$@"
  elif has pacman;  then sudo pacman -S --noconfirm "$@"
  elif has zypper;  then sudo zypper install -y "$@"
  elif has apk;     then sudo apk add "$@"
  else die "No known package manager. Install $brew_pkg manually and re-run."
  fi
}

node_ok() {
  has node && node -e 'const [a,b]=process.versions.node.split(".").map(Number),[x,y]=process.argv[1].split(".").map(Number);
    process.exit(a>x||(a===x&&b>=y)?0:1)' "$NODE_MIN"
}

IS_MAC=""; if [ "$(uname -s)" = Darwin ]; then IS_MAC=1; fi
# The app needs a desktop. Servers and WSL get only herdr-core, which the app on another machine connects to.
APP_GUI=""
if [ -n "$IS_MAC" ] || { [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ -z "${WSL_DISTRO_NAME:-}" ]; }; then APP_GUI=1; fi

# ---- Questions up front, so the rest can run unattended.
if [ -z "$SELECTED" ]; then
  echo; echo "Which agents do you want? (comma-separated numbers, e.g. 1,2; blank = none)"
  i=1; for a in "${AGENTS[@]}"; do echo "  $i) ${a%%|*}"; i=$((i+1)); done
  for n in $(ask "> " | tr ',' ' '); do
    if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le ${#AGENTS[@]} ]; then
      SELECTED="$SELECTED,$(cut -d'|' -f1 <<<"${AGENTS[$((n-1))]}")"
    else warn "ignoring invalid choice: $n"; fi
  done
fi
[ -n "$REMOTE" ] || REMOTE="$(ask "SSH target to set up (user@host, blank = skip): ")"

# ---- Required: everything below depends on these, so failures here stop the script.
say "1/9 Base dependencies (curl, git, Node >= $NODE_MIN)"
has curl || pkg_install curl curl || die "could not install curl"
has git  || pkg_install git git   || die "could not install git"
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if ! node_ok; then
  # Distro packages ship old Node (Ubuntu 22.04: v12), so use nvm instead.
  [ -s "$NVM_DIR/nvm.sh" ] || curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
  set +u; . "$NVM_DIR/nvm.sh" && nvm install 22 && nvm alias default 22; set -u
fi
node_ok || die "Node >= $NODE_MIN not available (have: $(node --version 2>/dev/null || echo none))"
echo "node $(node --version)"

# Herdr, ttt and agents install to ~/.local/bin; make sure new shells can find them.
case "${SHELL##*/}" in zsh) RC="$HOME/.zshrc" ;; bash) RC="$HOME/.bashrc" ;; *) RC="$HOME/.profile" ;; esac
LINE='export PATH="$HOME/.local/bin:$PATH"'
grep -qsF "$LINE" "$RC" || { printf '\n# added by ai-coding-setup\n%s\n' "$LINE" >>"$RC"; echo "Added ~/.local/bin to PATH in $RC"; }

say "2/9 Herdr"
if [ -n "$APP_GUI" ]; then # the app installer also installs herdr-core (hc) if it's missing
  if has herdr-app; then echo "Herdr app already installed: $(herdr-app --version 2>/dev/null || echo ok) (it updates itself)"
  else curl -fsSL https://releases.herdr.dev/app/install.sh | sh; fi
  has herdr-app || die "herdr-app not on PATH after install; open a new shell and re-run."
else echo "No desktop here: installing only herdr-core, for the Herdr app on your other machines."; fi
has hc || curl -fsSL https://releases.herdr.dev/core/install.sh | sh
has hc || die "herdr-core (hc) not on PATH after install; open a new shell and re-run."

# ---- Optional steps: each one can fail without stopping the others.
install_agent() {
  local name bin cfg cmd; IFS='|' read -r name bin cfg cmd <<<"$1"
  if has "$bin"; then echo "$name already installed"; else echo "Installing $name..."; bash -c "$cmd"; fi
  mkdir -p "$cfg"
}
[ -n "${SELECTED//,/}" ] || { say "3/9 Agents"; echo "No agents selected."; }
for a in "${AGENTS[@]}"; do
  [[ ",$SELECTED," == *",${a%%|*},"* ]] && step "3/9 Agent: ${a%%|*}" install_agent "$a"
done

write_skill() { # write_skill <name> < content: for Claude Code, and ~/.agents/skills for omp and others
  local text d; text="$(cat)"
  for d in "$HOME/.claude/skills/$1" "$HOME/.agents/skills/$1"; do
    if [ -f "$d/SKILL.md" ]; then echo "$d already exists"; continue; fi
    mkdir -p "$d"; printf '%s\n' "$text" >"$d/SKILL.md"; echo "Added $d"
  done
}
skill() { # only points at the manuals built into hc and herdr-app, so it doesn't go stale
  write_skill herdr-core <<'EOF'
---
name: herdr-core
description: "Use herdr-core (its CLI is hc) whenever you want sub-agents, to talk to or coordinate other agents, run background tasks or servers, run long-running commands, read or control terminals, or work on another machine; also to show or arrange things in the Herdr window or build Herdr mods and layouts. Prefer it over your own sub-agent tool, shell '&', nohup or tmux."
---

This skill is for herdr-core, whose command is `hc`. It is not `herdr`,
the older terminal multiplexer: that has its own `herdr` command and skill.
Use `hc` here, never `herdr`.

If `$HC_TERMINAL_ID` is set, you're running inside herdr-core: use hc.
If not, ask the user once this session whether to use hc for this work.

Before using hc, run `hc --skill` and follow it.
For the Herdr window (spaces, tabs, layouts, mods, what's shown),
run `herdr-app --skill`.
EOF
}
step "4/9 herdr-core agent skill" skill

ttt_setup() {
  has ttt || curl -sSfL https://raw.githubusercontent.com/eugenioenko/ttt/main/install.sh | sh
  has ttt || { warn "ttt not found after install"; return 1; }
  local dir="$HOME/.config/ttt" as="$HOME/.config/ttt/plugins/ttt-auto-save"
  [ -d "$as/.git" ] || git clone --depth 1 https://github.com/Fishason/ttt-auto-save "$as"
  # Register the plugin in ttt's plugin list (same entry ttt writes when installed from its UI).
  node - "$dir/plugins.ttt.json" "$as/plugin.ttt.json" <<'JS'
const fs = require('fs'), [list, manifest] = process.argv.slice(2);
const m = JSON.parse(fs.readFileSync(manifest, 'utf8'));
const all = fs.existsSync(list) ? JSON.parse(fs.readFileSync(list, 'utf8')) : [];
if (!all.some(p => p.name === m.name)) {
  all.push({ name: m.name, displayName: m.displayName, repo: 'https://github.com/Fishason/ttt-auto-save',
             version: m.version, enabled: true, permissions: m.permissions, grantsVersion: 2 });
  fs.writeFileSync(list, JSON.stringify(all, null, 2));
}
JS
}
step "5/9 ttt editor + Auto Save plugin" ttt_setup

browser() {
  # Skip the installer's own setup: it asks a question on /dev/tty, and this part runs unattended.
  has terminal-browser || curl -fsSL https://terminal-browser.sh/install | TERMINAL_BROWSER_SKIP_SETUP=1 bash
  has terminal-browser || { warn "terminal-browser not found after install"; return 1; }
  local app="${XDG_DATA_HOME:-$HOME/.local/share}/terminal-browser/app"
  if [ "$(uname -s)" = Linux ] && [ -d "$app" ]; then
    if ldd "$app/electron/pixel" | grep 'not found'; then # Chromium's system libraries
      has apt-get || { warn "Install the libraries listed above with your package manager, then re-run."; return 1; }
      sudo apt-get update -y
      local alsa=libasound2; if apt-cache show libasound2t64 >/dev/null 2>&1; then alsa=libasound2t64; fi
      sudo apt-get install -y libnss3 libgtk-3-0 libgbm1 "$alsa"
    fi
    bash "$app/scripts/apparmor.sh" # Ubuntu blocks Chromium's sandbox without this profile
  fi
  # Any command except `setup` links the skill without asking, but only once per version. Clearing the
  # marker makes it link again for agents added since. Claude gets its own link; omp reads ~/.agents/skills.
  rm -f "${XDG_STATE_HOME:-$HOME/.local/state}/terminal-browser/setup-version"
  terminal-browser config path >/dev/null
  [ -f "$HOME/.agents/skills/terminal-browser/SKILL.md" ] || { warn "skill not installed; run: terminal-browser setup"; return 1; }
  if [ -n "$APP_GUI" ]; then
    has jq || pkg_install jq jq # the skill's commands use it
    herdr_browser_skill
  fi
  terminal-browser --version
}
# terminal-browser mistakes the Herdr app for Ghostty, so its own split and ls commands fail there.
# Drop this skill once https://github.com/zenbu-labs/terminal-browser/issues/291 is fixed.
herdr_browser_skill() {
  write_skill terminal-browser-herdr <<'EOF'
---
name: terminal-browser-herdr
description: How to use terminal-browser inside the Herdr desktop app. Use together with the terminal-browser skill whenever $HC_TERMINAL_ID is set and you want to show a web page, HTML file or image beside the conversation, or drive an open terminal-browser tab. There, `--split` and plain `ls`/`action` fail with "could not find this pane in Ghostty".
---

Applies only when `$HC_TERMINAL_ID` is set (Herdr desktop app). terminal-browser
mistakes Herdr for Ghostty, so replace these parts of the terminal-browser skill.
Everything else in it still applies.

## Open beside the conversation (instead of `--split`)

Never use `--split`, or `new-tab` with no browser open. Let Herdr make the split,
using an absolute path or a full URL:

```sh
url="https://example.com"   # or /absolute/path/page.html
pane=$(herdr-app ls | jq -r --arg t "$HC_TERMINAL_ID" '.. | objects | select(.terminal? == $t) | .pane')
herdr-app do pane.split "$(jq -n --arg p "$pane" --arg b "$HOME/.local/bin/terminal-browser" --arg u "$url" \
  '{direction: "right", pane: $p, argv: [$b, "open", $u]}')"
```

`direction` is `right` or `down`. Keep the `pane` and `terminal` IDs it prints.

To show an image, open an HTML page that contains it.

## List and drive (instead of plain `ls` / `action`)

Drop `TERM_PROGRAM` and name the browser explicitly:

```sh
env -u TERM_PROGRAM terminal-browser ls --all          # prints keys such as 95647-1
env -u TERM_PROGRAM terminal-browser action --browser <key> -- snapshot
env -u TERM_PROGRAM terminal-browser new-tab --browser <key> <url>
env -u TERM_PROGRAM terminal-browser action --browser <key> done
```

`ls --all` lists browsers from every tab, so match the page you opened. Do not
drive one you did not open unless the user asks.

## Check and clean up

- `herdr-app shot <file.png>` captures the window. Look at it before saying a page
  is visible; it includes everything else on screen, so keep it local.
- Close only a pane you opened: `herdr-app do pane.close --pane <pane>`.

Upstream bug: https://github.com/zenbu-labs/terminal-browser/issues/291. Once
`terminal-browser ls` works in Herdr without `env -u`, delete this skill.
EOF
}
step "6/9 terminal-browser + agent skill" browser

install_ghostty() { # for `terminal-browser open --ssh`, which doesn't work well inside the Herdr app
  if has ghostty || [ -d /Applications/Ghostty.app ]; then echo "Ghostty already installed"; return; fi
  if [ -n "$IS_MAC" ]; then
    has brew || { warn "Homebrew is required to install Ghostty: https://brew.sh"; return 1; }
    brew install --cask ghostty; return
  fi
  # Not pkg_install: it prefers brew, whose Ghostty is macOS-only.
  if   has apt-get; then sudo apt-get update -y; sudo apt-get install -y ghostty && return # Ubuntu 26.04+
  elif has pacman;  then sudo pacman -S --noconfirm ghostty && return
  elif has zypper;  then sudo zypper install -y ghostty && return
  fi
  if has snap; then sudo snap install ghostty --classic && return; fi
  warn "No Ghostty package for this distro. Install it by hand: https://ghostty.org/docs/install/binary"; return 1
}
if [ -n "$APP_GUI" ]; then step "6/9 Ghostty" install_ghostty; else say "6/9 Ghostty: skipped (no desktop)"; fi

# Herdr app: a key that opens ttt in a new tab, a "Split up" item in the terminal right-click menu and
# a browser button in the top bar (clones of the shipped `menu` and `sheet-tabs` mods, used by a clone
# of the `main` layout). The app redraws itself from these files while it runs.
app_keys() {
  local home="${HERDR_APP_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app}"
  local key="ctrl-alt-e"; # not ctrl-shift-e: on Linux that is Herdr's "split down"
  [ -n "$IS_MAC" ] && key="cmd-e"
  app_files_ok() { [ -f "$home/keys.json" ] && [ -f "$home/mods/menu/main.js" ] && [ -f "$home/layouts/main.json" ]; }
  if ! app_files_ok; then # the app writes its default keys, layouts and mods when it first opens
    echo "Opening Herdr once so it writes its default files..."
    if [ -n "$IS_MAC" ]; then open -g -b dev.herdr.app; else nohup herdr-app >/dev/null 2>&1 </dev/null & fi
    local i; for i in $(seq 30); do app_files_ok && break; sleep 1; done
    app_files_ok || { warn "Herdr hasn't written $home/keys.json yet: open Herdr once, then re-run"; return 1; }
  fi
  local had_layout=""; if [ -f "$home/layouts/my-layout.json" ]; then had_layout=1; fi
  local split_up; split_up="$(mktemp)"
  # Herdr only splits right or down: split down, then swap the new pane above. One shell command
  # does both: the menu closes (cancelling its tasks) right after choosing, but a started exec survives.
  cat >"$split_up" <<'EOF'
// Herdr only splits right or down: split down, then swap the new pane above.
// One shell command does both: the menu closes (and its tasks are cancelled)
// right after choosing, but an exec already started keeps running.
const SPLIT_UP = `n=$(herdr-app do pane.split --direction down --pane "$1" | sed -n 's/.*"pane": *"\\([^"]*\\)".*/\\1/p')
[ -n "$n" ] && herdr-app do pane.swap --pane "$n" --target "$1"`;
function splitUp(pane) {
  exec("sh", ["-c", SPLIT_UP, "split-up", pane]).catch(() => {});
}

EOF
  node - "$home" "$key" "$(herdr-app --version 2>/dev/null | awk '{print $NF}')" "$split_up" <<'JS'
const fs = require('fs'), path = require('path');
const [home, key, version, splitUpFile] = process.argv.slice(2);
const p = (...a) => path.join(home, ...a), read = f => fs.readFileSync(f, 'utf8');
const writeJson = (f, o) => fs.writeFileSync(f, JSON.stringify(o, null, 2) + '\n');

// 1. Key that opens ttt in a new tab. Editing keys.json makes it yours: later app updates
//    stop adding new default shortcuts to it (Herdr's rule), so only touch it when needed.
const keys = JSON.parse(read(p('keys.json')));
const secs = Object.values(keys).filter(sec => sec && typeof sec === 'object');
const taken = secs.find(sec => key in sec);
if (secs.some(sec => Object.values(sec).some(a => JSON.stringify(a).includes('"argv":["ttt"')))) console.log('ttt key: already in keys.json');
else if (taken) console.log(`ttt key: skipped, ${key} is already used for ${JSON.stringify(taken[key])} in keys.json`);
else {
  (keys.global ||= {})[key] = { command: 'tab.new', args: { name: 'TTT', argv: ['ttt'] } };
  writeJson(p('keys.json'), keys);
  console.log(`ttt key: ${key} opens ttt in a new tab`);
}

// 2. my-menu: the shipped `menu` mod plus "Split up" (patched, so it follows the installed version).
const mine = p('mods', 'my-menu');
if (fs.existsSync(mine)) console.log('my-menu mod already exists');
else {
  let js = read(p('mods', 'menu', 'main.js'));
  const edits = [
    [/^(\s*)(\["Split down",[^\n]*\n)/m, '$1$2$1["Split up", "split-up", { pane: tg.pane }],\n'],
    [': command === "pane.zoom" ?', ': command === "split-up" ? "panel-top" : command === "pane.zoom" ?'],
    ['return `mods/workspace-chrome/${name}.svg`;',
     'return name === "panel-top" ? "mods/my-menu/panel-top.svg" : `mods/workspace-chrome/${name}.svg`;'],
    ['export default class', () => read(splitUpFile) + 'export default class'],
    [/^(\s*)else run\(it\[1\], it\[2\]\);/m, '$1else if (it[1] === "split-up") splitUp(it[2].pane);\n$1else run(it[1], it[2]);'],
  ];
  const miss = edits.filter(([from]) => !(typeof from === 'string' ? js.includes(from) : from.test(js)));
  if (miss.length || !/import[^\n]*\bexec\b[^\n]*from "herdr"/.test(js)) {
    console.log('my-menu: this Herdr version\'s menu mod changed; skipping the Split up item');
  } else {
    for (const [from, to] of edits) js = js.replace(from, to);
    fs.cpSync(p('mods', 'menu'), mine, { recursive: true });
    fs.writeFileSync(path.join(mine, 'main.js'), js);
    const mod = JSON.parse(read(path.join(mine, 'mod.json')));
    writeJson(path.join(mine, 'mod.json'), { ...mod, cloned_from: { name: 'menu', version } });
    fs.writeFileSync(path.join(mine, 'panel-top.svg'),
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" ' +
      'stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
      '<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M3 9h18"/></svg>\n');
    console.log('my-menu mod: terminal right-click menu with Split up');
  }
}

// 3. my-sheet-tabs: the shipped top bar plus a globe button that opens terminal-browser on the right.
const bar = p('mods', 'my-sheet-tabs');
if (fs.existsSync(bar)) console.log('my-sheet-tabs mod already exists');
else {
  let js = read(p('mods', 'sheet-tabs', 'main.js'));
  const changes = '"Changes", "mods/changes/changes.svg")))\n';
  const edits = [
    ['const TAB_HEIGHT = 35;\n', `const TAB_HEIGHT = 35;
const BROWSER_WIDTH = 28;
// Through sh so it also finds ~/.local/bin on another machine, whose home differs.
const BROWSER = ["sh", "-c", 'PATH="$HOME/.local/bin:$PATH" exec terminal-browser'];
`],
    ['(enabled.includes("changes") ? 86 : 0);', '(enabled.includes("changes") ? 86 : 0) + BROWSER_WIDTH;'],
    ['panel === "changes").length * 32;', 'panel === "changes").length * 32 + BROWSER_WIDTH;'],
    [changes, changes + `        .when(panelIcons, el => el.child(button("open-browser", svg("mods/my-sheet-tabs/globe.svg").size(14), "Open browser",
          () => run("pane.split", { direction: "right", argv: BROWSER }), false, BROWSER_WIDTH)))
`],
  ];
  if (edits.some(([from]) => js.split(from).length !== 2)) {
    console.log('my-sheet-tabs: this Herdr version\'s sheet-tabs mod changed; skipping the browser button');
  } else {
    js = js.replaceAll('mods/sheet-tabs/', 'mods/my-sheet-tabs/').replaceAll('mod: "sheet-tabs"', 'mod: "my-sheet-tabs"');
    for (const [from, to] of edits) js = js.replace(from, () => to);
    fs.cpSync(p('mods', 'sheet-tabs'), bar, { recursive: true });
    fs.writeFileSync(path.join(bar, 'main.js'), js);
    writeJson(path.join(bar, 'mod.json'), { ...JSON.parse(read(path.join(bar, 'mod.json'))), cloned_from: { name: 'sheet-tabs', version } });
    fs.writeFileSync(path.join(bar, 'globe.svg'),
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" ' +
      'stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
      '<circle cx="12" cy="12" r="10"/><path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20"/><path d="M2 12h20"/></svg>\n');
    console.log('my-sheet-tabs mod: top bar with a browser button');
  }
}

// 4. my-layout: `main` with my-menu and my-sheet-tabs swapped in, each only if it exists.
const lay = p('layouts', 'my-layout.json');
if (fs.existsSync(lay)) console.log('my-layout already exists');
else {
  let main = read(p('layouts', 'main.json'));
  if (fs.existsSync(bar)) main = main.replace('"mod": "sheet-tabs"', '"mod": "my-sheet-tabs"');
  writeJson(lay, { cloned_from: { name: 'main', version }, ...JSON.parse(main),
                   ...(fs.existsSync(mine) && { terminal_menu: 'my-menu' }) });
  console.log('my-layout: main layout with the changes above');
}

// 5. Notes for agents that change the app later (Herdr never writes this file).
const notes = p('AGENTS.local.md');
if (!fs.existsSync(notes) || !read(notes).includes('my-menu')) fs.appendFileSync(notes, `
# Set up by ai-coding-setup

- \`keys.json\`: \`${key}\` opens ttt in a new tab.
- Layout \`my-layout\`: a clone of \`main\` (${version}) with \`"terminal_menu": "my-menu"\` and the
  \`my-sheet-tabs\` top bar.
  Being a clone, it won't pick up future changes to the shipped \`main\`.
- Mod \`my-menu\`: a clone of \`menu\` that adds **Split up** after Split down. Herdr's
  \`pane.split\` only does right/down, so it runs \`herdr-app do pane.split --direction down\`,
  then \`herdr-app do pane.swap\`, both in ONE \`exec("sh", ["-c", ...])\`: the menu closes
  itself on choose, which cancels its tasks, so an awaited second step never runs.
- Mod \`my-sheet-tabs\`: a clone of \`sheet-tabs\` with a globe button after Files and Changes
  that opens terminal-browser in a split on the right.
`);
JS
  rm -f "$split_up"
  # Switch to my-layout only when it's new, and not if another layout was picked on purpose.
  local cur; cur="$(node -e 'try{console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).layout||"")}catch{}' "$home/shared.json")"
  if [ -z "$had_layout" ] && [ -f "$home/layouts/my-layout.json" ] && { [ -z "$cur" ] || [ "$cur" = main ]; }; then
    herdr-app do layout.switch --name my-layout >/dev/null 2>&1 && echo "Switched the app to my-layout" \
      || echo "Pick my-layout in the app with $([ -n "$IS_MAC" ] && echo cmd || echo ctrl)-shift-l"
  fi
  local e; for e in "$home"/*.error; do [ -f "$e" ] && warn "$e: $(cat "$e")"; done; return 0
}
if [ -n "$APP_GUI" ]; then step "7/9 Herdr app: $([ -n "$IS_MAC" ] && echo cmd-e || echo ctrl-alt-e) opens ttt, Split up menu, browser button" app_keys
else say "7/9 Herdr app shortcuts: skipped (no desktop)"; fi

mac_ttt_keys() { # Cursor/VS Code-style Cmd/Option shortcuts in ttt
  local t="$HOME/.config/ttt"
  mkdir -p "$t"
  # ttt has no cmd modifier in keybindings; this makes every ctrl+X binding fire on Cmd+X too.
  node - "$t/settings.json" <<'JS'
const fs = require('fs'), f = process.argv[2];
const s = fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : {};
if ((s.keyboard ||= {}).modifierKey !== 'control+super') {
  s.keyboard.modifierKey = 'control+super';
  fs.writeFileSync(f, JSON.stringify(s, null, 2) + '\n');
}
JS
  # Overriding a command drops all its default keys, so defaults we keep are listed again.
  write_cfg "$t/keybindings.json" <<'EOF'
{
  "editor.moveWordLeft": ["ctrl+left", "alt+left", "alt+b"],
  "editor.moveWordRight": ["ctrl+right", "alt+right", "alt+f"],
  "editor.selectWordLeft": ["ctrl+shift+left", "alt+shift+left"],
  "editor.selectWordRight": ["ctrl+shift+right", "alt+shift+right"],
  "editor.selectCharLeft": "",
  "editor.selectCharRight": "",
  "editor.deleteWordLeft": ["alt+backspace", "ctrl+backspace"],
  "editor.deleteWordRight": ["alt+delete", "ctrl+delete", "alt+d"],

  "editor.redo": ["ctrl+shift+z", "ctrl+y"],
  "file.saveAll": "ctrl+alt+s",
  "tab.reopenClosed": "ctrl+shift+t",
  "tab.closeAll": "ctrl+k ctrl+w",
  "tab.next": ["alt+.", "ctrl+tab"],
  "tab.prev": ["alt+,", "ctrl+shift+tab"],
  "editor.split": "ctrl+\\",

  "file.quickOpen": ["ctrl+p", "ctrl+k p"],
  "command.palette": ["ctrl+shift+p", "f1"],
  "search.replace": ["ctrl+alt+f", "ctrl+r"],
  "sidebar.explorer": ["ctrl+shift+e", "ctrl+k e"],
  "sidebar.search": ["ctrl+shift+f", "ctrl+k f"],
  "sidebar.searchReplace": ["ctrl+shift+h", "ctrl+k r"],
  "sidebar.changes": ["ctrl+shift+g", "ctrl+k c"],
  "sidebar.outline": "ctrl+shift+o",
  "panel.toggle": ["ctrl+j", "ctrl+k b"],
  "terminal.toggle": ["ctrl+`", "ctrl+t"],
  "terminal.new": ["ctrl+shift+`", "ctrl+k t"],
  "settings.openUI": ["ctrl+,", "ctrl+k ,"],
  "view.keybindings": ["ctrl+k ctrl+s", "ctrl+k y"],

  "multicursor.selectAll": ["ctrl+shift+l", "ctrl+k l"],
  "multicursor.addCursorAbove": "ctrl+alt+up",
  "multicursor.addCursorBelow": "ctrl+alt+down",
  "multicursor.undoCursor": ["ctrl+u", "ctrl+k u"],
  "editor.autocomplete": "ctrl+space",
  "editor.deleteLine": ["ctrl+shift+k", "ctrl+k k"],
  "editor.insertLineAbove": "ctrl+shift+enter",
  "editor.duplicateLine": ["alt+shift+down", "alt+shift+up"],
  "editor.hover": ["ctrl+k ctrl+i", "ctrl+k i"],
  "editor.formatDocument": ["alt+shift+f", "ctrl+l f"],
  "editor.formatSelection": ["ctrl+k ctrl+f", "ctrl+l s"],
  "editor.goToMatchingBracket": ["ctrl+shift+\\", "ctrl+k m"]
}
EOF
  node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$t/keybindings.json"
}

write_cfg() { # write_cfg <file> < content: writes it, backing up an existing file that differs
  local new; new="$(cat)"
  if [ -f "$1" ] && [ "$(cat "$1")" != "$new" ]; then cp "$1" "$1.bak.$(date +%Y%m%d%H%M%S)"; echo "Backed up old $1"; fi
  printf '%s\n' "$new" >"$1"
}
if [ -n "$IS_MAC" ]; then step "8/9 macOS: Cmd/Option shortcuts in ttt" mac_ttt_keys
else say "8/9 macOS shortcuts: skipped (not macOS)"; fi

remote() { # copies herdr-core there if it's missing or too old, then adds the machine to the app
  local name="${REMOTE#*@}"; name="${name%%:*}" # hc names a machine after the target's host
  if hc machine ls --json | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{
      const [t,n]=process.argv.slice(1); process.exit(JSON.parse(s).machines.some(m=>m.target===t||m.name===n)?0:1)})' "$REMOTE" "$name"
  then echo "$REMOTE already added"
  else hc machine add "$REMOTE" --install </dev/null; fi
  echo "$REMOTE is in the Herdr app. Run an agent there with: hc run --on $name --bg claude"
}
if [ -n "$REMOTE" ]; then step "9/9 Remote machine: $REMOTE" remote; else say "9/9 Remote machine: skipped"; fi

if [ ${#FAILED[@]} -gt 0 ]; then
  warn "Finished with failures:"; printf '   - %s\n' "${FAILED[@]}" >&2
  warn "Fix the error shown above that step, then re-run (completed steps are skipped)."
  exit 1
fi
say "Done. Open a new terminal (or run: source $RC), then run: $([ -n "$APP_GUI" ] && echo "herdr-app (or open Herdr from your apps)" || echo hc)"
}
main "$@"
