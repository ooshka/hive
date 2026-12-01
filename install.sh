#!/usr/bin/env bash
# install.sh — symlink the zellij/claude agent workflow into place.
#
#   ./install.sh               symlink scripts + zellij config, wire up ~/.bashrc
#   ./install.sh --git-config  also install global gitattributes (line endings)
#   ./install.sh --check       only report dependency / link status, change nothing
#
# Idempotent: existing non-symlink files are backed up to <file>.bak before
# linking; the ~/.bashrc source line is added once (marker-guarded). Tools are
# NOT installed — see REQUIREMENTS.md. Run from anywhere; paths resolve to the
# repo this script lives in.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
ZELLIJ_DIR="$HOME/.config/zellij"
ZELLIJ_PLUGIN_DIR="$ZELLIJ_DIR/plugins"
LAZYGIT_DIR="$HOME/.config/lazygit"
GITCFG_DIR="$HOME/.config/git"
BASHRC="$HOME/.bashrc"
MARKER="# >>> hive >>>"
MARKER_END="# <<< hive <<<"

DO_GIT=0; CHECK_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --git-config) DO_GIT=1 ;;
    --check)      CHECK_ONLY=1 ;;
    -h|--help)    grep -E '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown arg: $arg" >&2; exit 2 ;;
  esac
done

green() { printf '\033[32m%s\033[0m\n' "$1"; }
yellow(){ printf '\033[33m%s\033[0m\n' "$1"; }
dim()   { printf '\033[2m%s\033[0m\n'  "$1"; }

# link <src> <dest>: symlink src→dest, backing up any pre-existing real file.
link() {
  local src="$1" dest="$2"
  if [ -L "$dest" ] && [ "$(readlink -f "$dest")" = "$(readlink -f "$src")" ]; then
    dim "  = $dest (already linked)"; return
  fi
  mkdir -p "$(dirname "$dest")"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    mv "$dest" "$dest.bak"
    yellow "  ~ backed up existing $dest → $dest.bak"
  fi
  ln -s "$src" "$dest"
  green "  + $dest → $src"
}

check_deps() {
  echo "Dependency check:"
  local missing=0
  for t in bash python3 git zellij fzf lazygit delta nvim; do
    if command -v "$t" >/dev/null 2>&1; then
      dim "  ✓ $t ($(command -v "$t"))"
    else
      yellow "  ✗ $t — missing"; missing=1
    fi
  done
  local agents=0
  for t in claude codex; do
    if command -v "$t" >/dev/null 2>&1; then
      dim "  ✓ $t ($(command -v "$t"))"; agents=1
    else
      yellow "  ◦ $t — missing (optional assistant)"
    fi
  done
  for t in cargo rustup; do
    if command -v "$t" >/dev/null 2>&1; then
      dim "  ✓ $t ($(command -v "$t"))"
    else
      yellow "  ◦ $t — missing (required to build the hive zellij plugin)"
    fi
  done
  [ "$agents" -eq 0 ] && yellow "  ! no assistant CLI found — install claude or codex when you want that pane to launch one"
  [ "$missing" -eq 1 ] && yellow "  → install missing tools per REQUIREMENTS.md, then re-run."
  return 0
}

build_plugin() {
  local dir="$REPO/plugins/hive-orchestrator"
  local dest="$ZELLIJ_PLUGIN_DIR/hive-orchestrator.wasm"
  local target="wasm32-wasip1"

  echo "Building zellij plugin → $ZELLIJ_PLUGIN_DIR"
  if ! command -v cargo >/dev/null 2>&1 || ! command -v rustup >/dev/null 2>&1; then
    yellow "  ! cargo/rustup missing — cannot build hive-orchestrator"
    yellow "    Install Rust, then run: rustup target add wasm32-wasip1 && ./install.sh"
    return 1
  fi

  if ! rustup target list --installed | grep -qx "$target"; then
    yellow "  ! WASM target missing — run: rustup target add $target"
    return 1
  fi
  cargo build --locked --manifest-path "$dir/Cargo.toml" --target "$target"
  mkdir -p "$ZELLIJ_PLUGIN_DIR"
  link "$dir/target/$target/debug/hive-orchestrator.wasm" "$dest"
}

# Grant hive-orchestrator its zellij permissions non-interactively. It's
# loaded as a headless background plugin (no pane to answer the interactive
# prompt from), so this must be pre-seeded rather than accepted on first run.
preseed_permissions() {
  local cache
  case "$(uname -s)" in
    Darwin) cache="$HOME/Library/Caches/org.Zellij-Contributors.Zellij/permissions.kdl" ;;
    *)      cache="$HOME/.cache/zellij/permissions.kdl" ;;
  esac
  local plugin_path="$ZELLIJ_PLUGIN_DIR/hive-orchestrator.wasm"
  python3 "$REPO/hivelib/zellij_permissions.py" "$cache" "$plugin_path"
  green "  + granted hive-orchestrator permissions in $cache"
}

if [ "$CHECK_ONLY" -eq 1 ]; then
  check_deps
  exit 0
fi

echo "Installing from $REPO"
echo
build_plugin
preseed_permissions

echo "Linking scripts → $BIN_DIR"
for f in "$REPO"/bin/*; do
  link "$f" "$BIN_DIR/$(basename "$f")"
done

# Prune stale symlinks from earlier versions: ones that point into this repo's
# bin/ but whose target no longer exists (e.g. scripts consolidated into `hive`).
for l in "$BIN_DIR"/*; do
  [ -L "$l" ] || continue
  case "$(readlink "$l")" in
    "$REPO"/bin/*) [ -e "$l" ] || { rm -f "$l"; yellow "  - pruned stale $l"; } ;;
  esac
done

echo "Linking zellij config → $ZELLIJ_DIR"
link "$REPO/zellij/config.kdl"        "$ZELLIJ_DIR/config.kdl"
link "$REPO/zellij/layouts/agent.kdl" "$ZELLIJ_DIR/layouts/agent.kdl"
link "$REPO/zellij/layouts/hive-assistant.kdl" "$ZELLIJ_DIR/layouts/hive-assistant.kdl"

echo "Linking lazygit config → $LAZYGIT_DIR"
link "$REPO/lazygit/config.yml" "$LAZYGIT_DIR/config.yml"

echo "Wiring up $BASHRC"
if grep -qF "$MARKER" "$BASHRC" 2>/dev/null; then
  dim "  = source line already present"
else
  {
    echo ""
    echo "$MARKER"
    echo "source \"$REPO/shell/agent-workflow.sh\""
    echo "$MARKER_END"
  } >> "$BASHRC"
  green "  + added source line to $BASHRC"
fi

if [ "$DO_GIT" -eq 1 ]; then
  echo "Installing global gitattributes (line endings)"
  link "$REPO/git/attributes" "$GITCFG_DIR/attributes"
  git config --global core.attributesfile "$GITCFG_DIR/attributes"
  git config --global core.autocrlf false
  green "  + git core.attributesfile / autocrlf set"
else
  dim "Skipping global git config (pass --git-config to enable line-ending rules)"
fi

echo
check_deps
echo
green "Done. Open a new shell (or 'source ~/.bashrc'), then run: hive"
