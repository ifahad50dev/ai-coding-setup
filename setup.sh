#!/usr/bin/env bash
# AI coding setup for macOS / Linux: Herdr (desktop app and/or TUI) + chosen agents + herdr skill
# + ttt (with auto save) + shortcuts. Windows: run inside WSL.
# Usage: curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash
#   Non-interactive: ... | bash -s -- --herdr app|tui|both --agents claude,omp --remote user@host
# No `set -e` here: each step runs in `step`, so one failing step doesn't skip the rest.
set -uo pipefail
# Everything is inside main() so bash reads the whole file before running it. Under `curl | bash`
# the script arrives on stdin, and a child that reads stdin (npx, installers) would eat the rest.
main() {

# Agent registry: name|binary|config dir (must exist for herdr integration)|install command
# Add future agents here (name must be a valid `herdr integration install` target).
AGENTS=(
  "claude|claude|$HOME/.claude|curl -fsSL https://claude.ai/install.sh | bash"
  "omp|omp|$HOME/.omp|curl -fsSL https://omp.sh/install | sh"
)
NODE_MIN="22.20" # required by the `skills` CLI

SELECTED="" REMOTE="" HERDR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --herdr)  HERDR="$2"; shift 2 ;;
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

# ---- Questions up front, so the rest can run unattended.
if [ -z "$HERDR" ]; then
  echo; echo "Which Herdr do you want? (blank = both)"
  echo "  1) Herdr app  (desktop window + phone app, runs on herdr-core)"
  echo "  2) Herdr TUI  (runs inside a terminal)"
  echo "  3) both"
  case "$(ask "> ")" in
    1|app) HERDR=app ;; 2|tui) HERDR=tui ;; 3|both|"") HERDR=both ;;
    *) warn "invalid choice; installing both"; HERDR=both ;;
  esac
fi
case "$HERDR" in app|tui|both) ;; *) die "--herdr must be app, tui or both (got: $HERDR)" ;; esac
want_tui() { [ "$HERDR" != app ]; }
want_app() { [ "$HERDR" != tui ]; }
IS_MAC=""; [ "$(uname -s)" = Darwin ] && IS_MAC=1
# The app needs a desktop. On a headless Linux box only herdr-core is useful (your phone and
# other machines' Herdr apps connect to it), so install just that.
APP_GUI=""; want_app && { [ -n "$IS_MAC" ] || [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; } && APP_GUI=1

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
say "1/8 Base dependencies (curl, git, Node >= $NODE_MIN)"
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

# herdr, ttt and agents install to ~/.local/bin; make sure new shells can find them.
case "${SHELL##*/}" in zsh) RC="$HOME/.zshrc" ;; bash) RC="$HOME/.bashrc" ;; *) RC="$HOME/.profile" ;; esac
LINE='export PATH="$HOME/.local/bin:$PATH"'
grep -qsF "$LINE" "$RC" || { printf '\n# added by ai-coding-setup\n%s\n' "$LINE" >>"$RC"; echo "Added ~/.local/bin to PATH in $RC"; }

say "2/8 Herdr ($HERDR)"
if want_tui; then
  if has herdr; then echo "herdr TUI already installed: $(herdr --version 2>/dev/null || echo ok)"
  else curl -fsSL https://herdr.dev/install.sh | sh; fi
  has herdr || die "herdr not on PATH after install; open a new shell and re-run."
fi
if [ -n "$APP_GUI" ]; then # the app installer also installs herdr-core (hc) if it's missing
  if has herdr-app; then echo "Herdr app already installed: $(herdr-app --version 2>/dev/null || echo ok) (it updates itself)"
  else curl -fsSL https://releases.herdr.dev/app/install.sh | sh; fi
  has herdr-app || die "herdr-app not on PATH after install; open a new shell and re-run."
elif want_app; then
  echo "No desktop session here: installing herdr-core only (for your phone and other machines' Herdr apps)."
  has hc || has herdr-core || curl -fsSL https://releases.herdr.dev/core/install.sh | sh
fi
if want_app; then has hc || has herdr-core || die "herdr-core (hc) not on PATH after install; open a new shell and re-run."; fi

# ---- Optional steps: each one can fail without stopping the others.
install_agent() {
  local name bin cfg cmd; IFS='|' read -r name bin cfg cmd <<<"$1"
  if has "$bin"; then echo "$name already installed"; else echo "Installing $name..."; bash -c "$cmd"; fi
  mkdir -p "$cfg"
  if want_tui; then herdr integration install "$name"; fi
  if want_app; then echo "Herdr app: $name reports its status itself (OSC 7501); nothing to install."; fi
}
[ -n "${SELECTED//,/}" ] || { say "3/8 Agents"; echo "No agents selected; skipping integrations."; }
for a in "${AGENTS[@]}"; do
  [[ ",$SELECTED," == *",${a%%|*},"* ]] && step "3/8 Agent: ${a%%|*}" install_agent "$a"
done

skill() { npx -y skills add herdrdev/herdr --skill herdr -g -y; }
if want_tui; then step "4/8 herdr agent skill" skill
else say "4/8 herdr agent skill: skipped (it's for the TUI; agents learn the app from \`herdr-app --skill\` and \`hc --skill\`)"; fi

ttt_setup() {
  has ttt || curl -sSfL https://raw.githubusercontent.com/eugenioenko/ttt/main/install.sh | sh
  has ttt || { warn "ttt not found after install"; return 1; }
  # The TUI opens ttt as a plugin pane. The app can't run TUI plugins: it opens ttt in a tab (step 6).
  if want_tui; then
    # Not `grep -q`: it exits early, herdr dies of SIGPIPE, and pipefail reports "not installed".
    herdr plugin list 2>/dev/null | grep 'ttt.editor' >/dev/null || herdr plugin install eugenioenko/ttt/herdr-plugin --yes
  fi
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
step "5/8 ttt editor + Auto Save plugin" ttt_setup

tui_keys() {
  local cfg="${HERDR_CONFIG_PATH:-${XDG_CONFIG_HOME:-$HOME/.config}/herdr/config.toml}"
  mkdir -p "$(dirname "$cfg")"; touch "$cfg"
  if grep -Eq '^[[:space:]]*prefix[[:space:]]*=' "$cfg"; then
    echo "prefix already set in $cfg: $(grep -E '^[[:space:]]*prefix' "$cfg")"
  elif grep -q '^\[keys\]' "$cfg"; then
    awk '{print} /^\[keys\]/{print "prefix = \"ctrl+a\""}' "$cfg" >"$cfg.tmp" && mv "$cfg.tmp" "$cfg"
  elif grep -Eq '^\[\[?keys\.' "$cfg"; then # e.g. [[keys.command]]: [keys] must come before it
    awk '!done && /^\[\[?keys\./{print "[keys]\nprefix = \"ctrl+a\"\n"; done=1} {print}' "$cfg" >"$cfg.tmp" && mv "$cfg.tmp" "$cfg"
  else
    printf '\n[keys]\nprefix = "ctrl+a"\n' >>"$cfg"
  fi
  if grep -Eq 'ttt\.editor|"prefix\+e"' "$cfg"; then echo "prefix+e already bound in $cfg"
  else printf '\n[[keys.command]]\nkey = "prefix+e"\ntype = "shell"\ncommand = "herdr plugin pane open --plugin ttt.editor --entrypoint editor"\ndescription = "open TTT editor"\n' >>"$cfg"
  fi
  herdr config check || true
  herdr server reload-config >/dev/null 2>&1 || true # applies it if a herdr server is running
}
if want_tui; then step "6/8 herdr TUI keys: prefix = ctrl+a, prefix+e opens ttt" tui_keys; fi

# Herdr app: a key that opens ttt in a new tab (the app can't run the TUI's ttt plugin pane), and a
# "Split up" item in the terminal right-click menu (a clone of the shipped `menu` mod, used by a
# clone of the `main` layout). The app redraws itself from these files while it runs.
app_keys() {
  local home="${HERDR_APP_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app}"
  local key="ctrl-shift-e"; [ -n "$IS_MAC" ] && key="cmd-e"
  app_files_ok() { [ -f "$home/keys.json" ] && [ -f "$home/mods/menu/main.js" ] && [ -f "$home/layouts/main.json" ]; }
  if ! app_files_ok; then # the app writes its default keys, layouts and mods when it first opens
    echo "Opening Herdr once so it writes its default files..."
    if [ -n "$IS_MAC" ]; then open -g -b dev.herdr.app; else nohup herdr-app >/dev/null 2>&1 </dev/null & fi
    local i; for i in $(seq 30); do app_files_ok && break; sleep 1; done
    app_files_ok || { warn "Herdr hasn't written $home/keys.json yet: open Herdr once, then re-run"; return 1; }
  fi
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
const bound = Object.values(keys).some(sec => sec && typeof sec === 'object' &&
  (key in sec || Object.values(sec).some(a => JSON.stringify(a).includes('"argv":["ttt"'))));
if (bound) console.log(`ttt key: ${key} or a ttt binding already in keys.json`);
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
    process.exit(0);
  }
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

// 3. my-layout: `main` with the terminal menu swapped for my-menu.
const lay = p('layouts', 'my-layout.json');
if (fs.existsSync(lay)) console.log('my-layout already exists');
else {
  const main = JSON.parse(read(p('layouts', 'main.json')));
  writeJson(lay, { cloned_from: { name: 'main', version }, ...main, terminal_menu: 'my-menu' });
  console.log('my-layout: main layout using my-menu');
}

// 4. Notes for agents that change the app later (Herdr never writes this file).
const notes = p('AGENTS.local.md');
if (!fs.existsSync(notes) || !read(notes).includes('my-menu')) fs.appendFileSync(notes, `
# Set up by ai-coding-setup

- \`keys.json\`: \`${key}\` opens ttt in a new tab (the app can't run the TUI's ttt plugin pane).
- Layout \`my-layout\`: a clone of \`main\` (${version}) with \`"terminal_menu": "my-menu"\`.
  Being a clone, it won't pick up future changes to the shipped \`main\`.
- Mod \`my-menu\`: a clone of \`menu\` that adds **Split up** after Split down. Herdr's
  \`pane.split\` only does right/down, so it runs \`herdr-app do pane.split --direction down\`,
  then \`herdr-app do pane.swap\`, both in ONE \`exec("sh", ["-c", ...])\`: the menu closes
  itself on choose, which cancels its tasks, so an awaited second step never runs.
`);
JS
  rm -f "$split_up"
  # Switch to my-layout unless another layout was picked on purpose.
  local cur; cur="$(node -e 'try{console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).layout||"")}catch{}' "$home/shared.json")"
  if [ -f "$home/layouts/my-layout.json" ] && { [ -z "$cur" ] || [ "$cur" = main ]; }; then
    herdr-app do layout.switch --name my-layout >/dev/null 2>&1 && echo "Switched the app to my-layout" \
      || echo "Pick my-layout in the app with cmd-shift-l (layout.switch)"
  fi
  local e; for e in "$home"/*.error; do [ -f "$e" ] && warn "$e: $(cat "$e")"; done; return 0
}
if [ -n "$APP_GUI" ]; then step "6/8 Herdr app: $([ -n "$IS_MAC" ] && echo cmd-e || echo ctrl-shift-e) opens ttt, Split up menu" app_keys
elif ! want_tui; then say "6/8 Herdr app shortcuts: skipped (no desktop)"; fi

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

ghostty_setup() { # Cmd/Option shortcuts for ttt inside the herdr TUI: Ghostty -> herdr -> ttt
  has brew || { warn "Homebrew is required for this step: https://brew.sh"; return 1; }
  # Terminal.app never sends Cmd combos to programs, so Ghostty is required.
  [ -d /Applications/Ghostty.app ] || brew install --cask ghostty
  brew list --cask font-jetbrains-mono-nerd-font >/dev/null 2>&1 || brew install --cask font-jetbrains-mono-nerd-font
  local g="$HOME/.config/ghostty"
  mkdir -p "$g"
  # Ghostty's default super+arrow_left sends ctrl+a (herdr's prefix), so this override is required.
  write_cfg "$g/config" <<'EOF'
# Ghostty config: forward Cursor/VS Code-style macOS shortcuts to ttt (through herdr).
# Cmd+<key> is sent as a kitty-protocol "super" key (csi:<codepoint>;9u); ttt treats
# Cmd like Ctrl (keyboard.modifierKey = "control+super"). Cmd+arrow/backspace/G are
# translated into the keys ttt already uses for those actions.

font-family = JetBrainsMono Nerd Font
macos-option-as-alt = true

# --- Clipboard / undo / save --------------------------------------------------
# Cmd+V keeps Ghostty's paste (bracketed paste works in ttt and in shells).
keybind = super+a=csi:97;9u
keybind = super+c=csi:99;9u
keybind = super+x=csi:120;9u
keybind = super+z=csi:122;9u
keybind = super+shift+z=csi:122;10u
keybind = super+y=csi:121;9u
keybind = super+s=csi:115;9u
keybind = super+shift+s=csi:115;10u
keybind = super+alt+s=csi:115;11u
keybind = super+n=csi:110;9u
keybind = super+o=csi:111;9u
keybind = super+w=csi:119;9u
keybind = super+shift+t=csi:116;10u

# --- Find / palette / navigation --------------------------------------------
keybind = super+f=csi:102;9u
keybind = super+alt+f=csi:102;11u
keybind = super+shift+f=csi:102;10u
keybind = super+shift+h=csi:104;10u
keybind = super+g=text:\x1bOR
keybind = super+shift+g=text:\x1b[1;2R
keybind = super+p=csi:112;9u
keybind = super+shift+p=csi:112;10u
keybind = super+shift+o=csi:111;10u
keybind = super+shift+e=csi:101;10u
keybind = super+b=csi:98;9u
keybind = super+j=csi:106;9u
keybind = super+k=csi:107;9u
keybind = super+l=csi:108;9u
keybind = super+i=csi:105;9u
keybind = super+digit_0=csi:48;9u
keybind = super+comma=csi:44;9u
keybind = super+backslash=csi:92;9u
keybind = super+shift+backslash=csi:92;10u

# --- Editing ----------------------------------------------------------------
keybind = super+slash=csi:47;9u
keybind = super+d=csi:100;9u
keybind = super+u=csi:117;9u
keybind = super+period=csi:46;9u
keybind = super+shift+l=csi:108;10u
keybind = super+shift+k=csi:107;10u
keybind = super+enter=csi:13;9u
keybind = super+shift+enter=csi:13;10u
keybind = super+alt+arrow_up=csi:1;11A
keybind = super+alt+arrow_down=csi:1;11B

# --- Cursor movement (Cmd+arrows = line/file start/end) ---------------------
keybind = super+arrow_left=text:\x1b[H
keybind = super+arrow_right=text:\x1b[F
keybind = super+shift+arrow_left=text:\x1b[1;2H
keybind = super+shift+arrow_right=text:\x1b[1;2F
keybind = super+arrow_up=text:\x1b[1;5H
keybind = super+arrow_down=text:\x1b[1;5F
keybind = super+shift+arrow_up=text:\x1b[1;6H
keybind = super+shift+arrow_down=text:\x1b[1;6F
keybind = super+backspace=text:\x1b[1;2H\x7f
keybind = super+delete=text:\x1b[1;2F\x1b[3~

# --- Tabs / terminal panel ----------------------------------------------------
keybind = super+shift+bracket_left=text:\x1b,
keybind = super+shift+bracket_right=text:\x1b.
keybind = super+alt+arrow_left=text:\x1b,
keybind = super+alt+arrow_right=text:\x1b.
keybind = ctrl+tab=csi:9;5u
keybind = ctrl+shift+tab=csi:9;6u
keybind = ctrl+grave_accent=csi:96;5u
keybind = ctrl+shift+grave_accent=csi:96;6u
EOF
  # Piped: on a tty, ghostty writes terminal control codes that wipe earlier output.
  /Applications/Ghostty.app/Contents/MacOS/ghostty +validate-config 2>&1 </dev/null | cat
  echo "Use Ghostty (not Terminal.app) to run herdr, so Cmd shortcuts reach ttt."
}
write_cfg() { # write_cfg <file> < content: writes it, backing up an existing file that differs
  local new; new="$(cat)"
  if [ -f "$1" ] && [ "$(cat "$1")" != "$new" ]; then cp "$1" "$1.bak.$(date +%Y%m%d%H%M%S)"; echo "Backed up old $1"; fi
  printf '%s\n' "$new" >"$1"
}
if [ -n "$IS_MAC" ]; then
  step "7/8 macOS: Cmd/Option shortcuts in ttt" mac_ttt_keys
  if want_tui; then step "7/8 macOS: Ghostty for the herdr TUI" ghostty_setup; fi
else say "7/8 macOS shortcuts: skipped (not macOS)"; fi

remote() {
  if want_tui; then
    ssh -t "$REMOTE" 'command -v herdr >/dev/null || curl -fsSL https://herdr.dev/install.sh | sh'
    echo "herdr TUI: connect with: herdr --remote $REMOTE"
  fi
  if want_app; then # copies herdr-core there if it's missing or too old, then remembers the machine
    local name="${REMOTE#*@}"; name="${name%%:*}" # hc names a machine after the target's host
    if hc machine ls --json 2>/dev/null | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{
        const [t,n]=process.argv.slice(1); try{process.exit(JSON.parse(s).machines.some(m=>m.target===t||m.name===n)?0:1)}catch{process.exit(1)}})' "$REMOTE" "$name"
    then echo "herdr-core: $REMOTE already added"
    else hc machine add "$REMOTE" --install </dev/null; fi
    echo "Herdr app: $REMOTE is in the sidebar (or Settings > Machines). Run there: hc run --on $name --bg claude"
  fi
}
if [ -n "$REMOTE" ]; then step "8/8 Remote machine: $REMOTE" remote; else say "8/8 Remote machine: skipped"; fi

if [ ${#FAILED[@]} -gt 0 ]; then
  warn "Finished with failures:"; printf '   - %s\n' "${FAILED[@]}" >&2
  warn "Fix the error shown above that step, then re-run (completed steps are skipped)."
  exit 1
fi
if want_app; then # the phone app talks to herdr-core on each machine over SSH, with no account
  echo; echo "Phone: install Herdr (App Store / Google Play) and add this machine over SSH or Tailscale."
  # macOS ships sshd off; the phone can't reach this Mac without it (unless you use Tailscale SSH).
  if [ -n "$IS_MAC" ] && ! (exec 3<>/dev/tcp/127.0.0.1/22) 2>/dev/null; then
    echo "Note: Remote Login is off on this Mac. To reach it from your phone, turn on"
    echo "      System Settings > General > Sharing > Remote Login."
  fi
fi
RUN=""; want_tui && RUN="herdr"
if [ -n "$APP_GUI" ]; then RUN="${RUN:+$RUN, or }herdr-app (or open Herdr from your apps)"
elif want_app; then RUN="${RUN:+$RUN, or }hc"; fi
say "Done. Open a new terminal (or run: source $RC), then run: $RUN"
}
main "$@"
