#!/usr/bin/env bash
# AI coding setup for macOS / Linux: herdr + chosen agents + herdr skill + ttt (with auto save) + prefix.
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
  "omp|omp|$HOME/.omp|curl -fsSL https://omp.sh/install | sh"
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

# ---- Required: everything below depends on these, so failures here stop the script.
say "1/7 Base dependencies (curl, git, Node >= $NODE_MIN)"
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

say "2/7 herdr"
if has herdr; then echo "herdr already installed: $(herdr --version 2>/dev/null || echo ok)"
else curl -fsSL https://herdr.dev/install.sh | sh; fi
has herdr || die "herdr not on PATH after install; open a new shell and re-run."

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

# ---- Optional steps: each one can fail without stopping the others.
install_agent() {
  local name bin cfg cmd; IFS='|' read -r name bin cfg cmd <<<"$1"
  if has "$bin"; then echo "$name already installed"; else echo "Installing $name..."; bash -c "$cmd"; fi
  mkdir -p "$cfg"
  herdr integration install "$name"
}
[ -n "${SELECTED//,/}" ] || { say "3/7 Agents"; echo "No agents selected; skipping integrations."; }
for a in "${AGENTS[@]}"; do
  [[ ",$SELECTED," == *",${a%%|*},"* ]] && step "3/7 Agent: ${a%%|*}" install_agent "$a"
done

skill() { npx -y skills add herdrdev/herdr --skill herdr -g -y; }
step "4/7 herdr agent skill" skill

ttt_setup() {
  has ttt || curl -sSfL https://raw.githubusercontent.com/eugenioenko/ttt/main/install.sh | sh
  has ttt || { warn "ttt not found after install"; return 1; }
  herdr plugin list 2>/dev/null | grep -q 'ttt.editor' || herdr plugin install eugenioenko/ttt/herdr-plugin --yes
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
step "5/7 ttt editor + Auto Save plugin" ttt_setup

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
  herdr config check || true
}
step "6/7 herdr prefix = ctrl+a" prefix

remote() {
  ssh -t "$REMOTE" 'command -v herdr >/dev/null || curl -fsSL https://herdr.dev/install.sh | sh'
  echo "Connect with: herdr --remote $REMOTE"
}
if [ -n "$REMOTE" ]; then step "7/7 Remote machine: $REMOTE" remote; else say "7/7 Remote machine: skipped"; fi

if [ ${#FAILED[@]} -gt 0 ]; then
  warn "Finished with failures:"; printf '   - %s\n' "${FAILED[@]}" >&2
  warn "Fix the error shown above that step, then re-run (completed steps are skipped)."
  exit 1
fi
say "Done. Open a new terminal (or run: source $RC), then run: herdr"
}
main "$@"
