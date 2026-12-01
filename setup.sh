#!/usr/bin/env bash
# AI coding setup for macOS / Linux: herdr + chosen agents + herdr skill + ttt (with auto save) + prefix.
# Windows: run inside WSL.
# Usage: curl -fsSL https://raw.githubusercontent.com/ifahad50dev/ai-coding-setup/main/setup.sh | bash
#   Non-interactive: ... | bash -s -- --agents claude,omp --remote user@host
set -euo pipefail

# Agent registry: name|binary|config dir (must exist for herdr integration)|install command
# Add future agents here (name must be a valid `herdr integration install` target).
AGENTS=(
  "claude|claude|$HOME/.claude|curl -fsSL https://claude.ai/install.sh | bash"
  "omp|omp|$HOME/.omp|curl -fsSL https://omp.sh/install | sh"
)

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
has()  { command -v "$1" >/dev/null 2>&1; }
# stdin is the script itself under `curl | bash`, so prompts read from the terminal.
ask()  { local a=""; if [ -r /dev/tty ]; then read -r -p "$1" a </dev/tty || true; fi; printf '%s' "$a"; }

pkg_install() { # pkg_install <brew-name> <apt/dnf/pacman-name...>
  local brew_pkg="$1"; shift
  if   has brew;    then brew install "$brew_pkg"
  elif has apt-get; then sudo apt-get update -y && sudo apt-get install -y "$@"
  elif has dnf;     then sudo dnf install -y "$@"
  elif has pacman;  then sudo pacman -S --noconfirm "$@"
  elif has zypper;  then sudo zypper install -y "$@"
  elif has apk;     then sudo apk add "$@"
  else warn "No known package manager. Install $brew_pkg manually and re-run."; exit 1
  fi
}

say "1/7 Base dependencies (curl, git, node/npx)"
has curl || pkg_install curl curl
has git  || pkg_install git git
has npx  || pkg_install node nodejs npm

say "2/7 herdr"
if has herdr; then echo "herdr already installed: $(herdr --version 2>/dev/null || echo ok)"
else curl -fsSL https://herdr.dev/install.sh | sh; fi
has herdr || { warn "herdr not on PATH after install; open a new shell and re-run."; exit 1; }

say "3/7 Agents"
if [ -z "$SELECTED" ]; then
  echo "Which agents do you want? (comma-separated numbers, e.g. 1,2; blank = none)"
  i=1; for a in "${AGENTS[@]}"; do echo "  $i) ${a%%|*}"; i=$((i+1)); done
  for n in $(ask "> " | tr ',' ' '); do
    [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le ${#AGENTS[@]} ] \
      && SELECTED="$SELECTED,$(cut -d'|' -f1 <<<"${AGENTS[$((n-1))]}")" \
      || warn "ignoring invalid choice: $n"
  done
fi
for a in "${AGENTS[@]}"; do
  IFS='|' read -r name bin cfg cmd <<<"$a"
  [[ ",$SELECTED," == *",$name,"* ]] || continue
  if has "$bin"; then echo "$name already installed"; else echo "Installing $name..."; bash -c "$cmd"; fi
  mkdir -p "$cfg"
  herdr integration install "$name"
done
[ -n "${SELECTED//,/}" ] || echo "No agents selected; skipping integrations."

say "4/7 herdr agent skill"
npx -y skills add herdrdev/herdr --skill herdr -g -y

say "5/7 ttt editor + Auto Save plugin"
has ttt || curl -sSfL https://raw.githubusercontent.com/eugenioenko/ttt/main/install.sh | sh
has ttt || { warn "ttt install failed (not found in ~/.local/bin or /usr/local/bin)."; exit 1; }
herdr plugin list 2>/dev/null | grep -q 'ttt.editor' \
  || herdr plugin install eugenioenko/ttt/herdr-plugin --yes
TTT_DIR="$HOME/.config/ttt"; AS_DIR="$TTT_DIR/plugins/ttt-auto-save"
[ -d "$AS_DIR/.git" ] || git clone --depth 1 https://github.com/Fishason/ttt-auto-save "$AS_DIR"
# Register the plugin in ttt's plugin list (same entry ttt writes when installed from its UI).
node - "$TTT_DIR/plugins.ttt.json" "$AS_DIR/plugin.ttt.json" <<'JS'
const fs = require('fs'), [list, manifest] = process.argv.slice(2);
const m = JSON.parse(fs.readFileSync(manifest, 'utf8'));
const all = fs.existsSync(list) ? JSON.parse(fs.readFileSync(list, 'utf8')) : [];
if (!all.some(p => p.name === m.name)) {
  all.push({ name: m.name, displayName: m.displayName, repo: 'https://github.com/Fishason/ttt-auto-save',
             version: m.version, enabled: true, permissions: m.permissions, grantsVersion: 2 });
  fs.writeFileSync(list, JSON.stringify(all, null, 2));
}
JS

say "6/7 herdr prefix = ctrl+a"
CFG="${HERDR_CONFIG_PATH:-${XDG_CONFIG_HOME:-$HOME/.config}/herdr/config.toml}"
mkdir -p "$(dirname "$CFG")"; touch "$CFG"
if grep -Eq '^[[:space:]]*prefix[[:space:]]*=' "$CFG"; then
  echo "prefix already set in $CFG: $(grep -E '^[[:space:]]*prefix' "$CFG")"
elif grep -q '^\[keys\]' "$CFG"; then
  awk '{print} /^\[keys\]/{print "prefix = \"ctrl+a\""}' "$CFG" >"$CFG.tmp" && mv "$CFG.tmp" "$CFG"
else
  printf '\n[keys]\nprefix = "ctrl+a"\n' >>"$CFG"
fi
herdr config check || true

say "7/7 Remote machine (optional)"
[ -n "$REMOTE" ] || REMOTE="$(ask "SSH target to set up (user@host, blank = skip): ")"
if [ -n "$REMOTE" ]; then
  ssh -t "$REMOTE" 'command -v herdr >/dev/null || curl -fsSL https://herdr.dev/install.sh | sh'
  echo "Connect with: herdr --remote $REMOTE"
fi

# herdr, ttt and agents install to ~/.local/bin; make sure new shells can find them.
case "${SHELL##*/}" in zsh) RC="$HOME/.zshrc" ;; bash) RC="$HOME/.bashrc" ;; *) RC="$HOME/.profile" ;; esac
LINE='export PATH="$HOME/.local/bin:$PATH"'
if ! grep -qsF "$LINE" "$RC"; then
  printf '\n# added by ai-coding-setup\n%s\n' "$LINE" >>"$RC"
  echo "Added ~/.local/bin to PATH in $RC"
fi

say "Done. Open a new terminal (or run: source $RC), then run: herdr"
