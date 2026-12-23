#!/usr/bin/env bash
# AI coding setup for macOS / Linux: herdr TUI (not the Herdr app) + chosen agents + herdr skill + ttt (with auto save) + terminal-browser + prefix.
# Windows: run inside WSL.
# Usage: curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash
#   Non-interactive: ... | bash -s -- --agents claude,omp --remote user@host
# No `set -e` here: each step runs in `step`, so one failing step doesn't skip the rest.
set -uo pipefail
# Everything is inside main() so bash reads the whole file before running it. Under `curl | bash`
# the script arrives on stdin, and a child that reads stdin (npx, installers) would eat the rest.
main() {

# Agent registry: name|binary|config dir (must exist for herdr integration)|install command
# Add future agents here (name must be a valid `herdr integration install` target).
AGENTS=(
  "claude|claude|$HOME/.claude|curl -fsSL https://claude.ai/install.sh | bash"
  "omp|omp|$HOME/.omp/agent/extensions|curl -fsSL https://omp.sh/install | sh"
)
NODE_MIN="22.20" # required by the `skills` CLI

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

# herdr, ttt and agents install to ~/.local/bin; make sure new shells can find them.
case "${SHELL##*/}" in zsh) RC="$HOME/.zshrc" ;; bash) RC="$HOME/.bashrc" ;; *) RC="$HOME/.profile" ;; esac
LINE='export PATH="$HOME/.local/bin:$PATH"'
grep -qsF "$LINE" "$RC" || { printf '\n# added by ai-coding-setup\n%s\n' "$LINE" >>"$RC"; echo "Added ~/.local/bin to PATH in $RC"; }

say "2/9 herdr TUI"
if has herdr; then echo "herdr already installed: $(herdr --version 2>/dev/null || echo ok)"
else curl -fsSL https://herdr.dev/install.sh | sh; fi
has herdr || die "herdr not on PATH after install; open a new shell and re-run."

# ---- Optional steps: each one can fail without stopping the others.
install_agent() {
  local name bin cfg cmd; IFS='|' read -r name bin cfg cmd <<<"$1"
  if has "$bin"; then echo "$name already installed"; else echo "Installing $name..."; bash -c "$cmd"; fi
  mkdir -p "$cfg"
  herdr integration install "$name"
}
[ -n "${SELECTED//,/}" ] || { say "3/9 Agents"; echo "No agents selected; skipping integrations."; }
for a in "${AGENTS[@]}"; do
  [[ ",$SELECTED," == *",${a%%|*},"* ]] && step "3/9 Agent: ${a%%|*}" install_agent "$a"
done

skill() { npx -y skills add herdrdev/herdr --skill herdr -g -y; }
step "4/9 herdr agent skill" skill

ttt_setup() {
  has ttt || curl -sSfL https://raw.githubusercontent.com/eugenioenko/ttt/main/install.sh | sh
  has ttt || { warn "ttt not found after install"; return 1; }
  # Not `grep -q`: it exits early, herdr dies of SIGPIPE, and pipefail reports "not installed".
  herdr plugin list 2>/dev/null | grep 'ttt.editor' >/dev/null || herdr plugin install eugenioenko/ttt/herdr-plugin --yes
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
  terminal-browser --version
}
step "6/9 terminal-browser + agent skill" browser

prefix() {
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
  # Images in panes (terminal-browser needs them). Older configs may have this under [experimental].
  if grep -Eq '^[[:space:]]*kitty_graphics[[:space:]]*=' "$cfg"; then
    sed -E 's/^([[:space:]]*kitty_graphics[[:space:]]*=[[:space:]]*)false/\1true/' "$cfg" >"$cfg.tmp" && mv "$cfg.tmp" "$cfg"
  elif grep -q '^\[terminal\]' "$cfg"; then
    awk '{print} /^\[terminal\]/{print "kitty_graphics = true"}' "$cfg" >"$cfg.tmp" && mv "$cfg.tmp" "$cfg"
  else
    printf '\n[terminal]\nkitty_graphics = true\n' >>"$cfg"
  fi
  herdr config check || true
  herdr server reload-config >/dev/null 2>&1 || true # applies it if a herdr server is running
}
step "7/9 herdr config: prefix = ctrl+a, prefix+e opens ttt, images on" prefix

mac_keys() { # Cursor/VS Code-style Cmd/Option shortcuts in ttt: Ghostty -> herdr -> ttt
  has brew || { warn "Homebrew is required for this step: https://brew.sh"; return 1; }
  # Terminal.app never sends Cmd combos to programs, so Ghostty is required.
  [ -d /Applications/Ghostty.app ] || brew install --cask ghostty
  brew list --cask font-jetbrains-mono-nerd-font >/dev/null 2>&1 || brew install --cask font-jetbrains-mono-nerd-font
  local t="$HOME/.config/ttt" g="$HOME/.config/ghostty"
  mkdir -p "$t" "$g"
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
  node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$t/keybindings.json"
  # Piped: on a tty, ghostty writes terminal control codes that wipe earlier output.
  /Applications/Ghostty.app/Contents/MacOS/ghostty +validate-config 2>&1 </dev/null | cat
  echo "Use Ghostty (not Terminal.app) to run herdr, so Cmd shortcuts reach ttt."
}
write_cfg() { # write_cfg <file> < content: writes it, backing up an existing file that differs
  local new; new="$(cat)"
  if [ -f "$1" ] && [ "$(cat "$1")" != "$new" ]; then cp "$1" "$1.bak.$(date +%Y%m%d%H%M%S)"; echo "Backed up old $1"; fi
  printf '%s\n' "$new" >"$1"
}
ghostty_linux() { # not pkg_install: it prefers brew, whose Ghostty is macOS-only
  if has ghostty; then echo "Ghostty already installed"; return; fi
  if   has apt-get; then sudo apt-get update -y; sudo apt-get install -y ghostty && return # Ubuntu 26.04+
  elif has pacman;  then sudo pacman -S --noconfirm ghostty && return
  elif has zypper;  then sudo zypper install -y ghostty && return
  fi
  if has snap; then sudo snap install ghostty --classic && return; fi
  warn "No Ghostty package for this distro. Install it by hand: https://ghostty.org/docs/install/binary"; return 1
}
if [ "$(uname -s)" = Darwin ]; then step "8/9 Ghostty + macOS shortcuts" mac_keys
elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ -z "${WSL_DISTRO_NAME:-}" ]; then step "8/9 Ghostty" ghostty_linux
else say "8/9 Ghostty: skipped (no Linux desktop here)"; fi

remote() {
  ssh -t "$REMOTE" 'command -v herdr >/dev/null || curl -fsSL https://herdr.dev/install.sh | sh'
  echo "Connect with: herdr --remote $REMOTE"
}
if [ -n "$REMOTE" ]; then step "9/9 Remote machine: $REMOTE" remote; else say "9/9 Remote machine: skipped"; fi

if [ ${#FAILED[@]} -gt 0 ]; then
  warn "Finished with failures:"; printf '   - %s\n' "${FAILED[@]}" >&2
  warn "Fix the error shown above that step, then re-run (completed steps are skipped)."
  exit 1
fi
say "Done. Open a new terminal (or run: source $RC), then run: herdr"
}
main "$@"
