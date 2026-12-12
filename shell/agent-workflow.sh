# ===== AGENT WORKFLOW (zellij assistant workspace) =====
# Sourced from ~/.bashrc by install.sh. Edit this file in the repo, then
# `git pull` on other machines to sync — no need to re-touch ~/.bashrc.

# Ensure ~/.local/bin (where install.sh symlinks the `hive` CLI and drops
# zellij/fzf/lazygit/nvim) is on PATH, without duplicating it.
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

# Editor
export EDITOR=nvim
export VISUAL=nvim

# fzf shell integration (completion + Ctrl-T / Ctrl-R / Alt-C)
if command -v fzf >/dev/null; then
    if fzf --bash >/dev/null 2>&1; then
        eval "$(fzf --bash)"
    elif [ -r /usr/share/doc/fzf/examples/key-bindings.bash ]; then
        . /usr/share/doc/fzf/examples/key-bindings.bash
    fi
fi

alias lg='lazygit'
alias agent='zellij --layout agent'   # ad-hoc agent workspace in $PWD
# Everything is the `hive` CLI (run `hive --help`). Bare `hive` opens the project
# switcher; the rest are zellij keybinds (Alt-s/w).

# Project roots for `hive`/`switch` (colon-separated). Include the conventional
# Windows project directory when running under WSL.
if [ -d /mnt/c/Projects ]; then
  export PROJ_ROOTS="$HOME/projects:/mnt/c/Projects"
fi
#
# Assistant tab initially expanded pane: claude or codex. Default: claude.
# export HIVE_AGENT_DEFAULT=claude
# ===== end agent workflow =====
