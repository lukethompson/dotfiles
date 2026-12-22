export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_CACHE_HOME="$HOME/.cache"

if [[ $OSTYPE == darwin* ]]; then
  # --wait lets Git wait for the tab to close.
  export EDITOR="code --wait"
else
  export EDITOR="nano"
fi
export VISUAL="$EDITOR"

export ZDOTDIR="$XDG_CONFIG_HOME/zsh"

export PNPM_HOME="$XDG_DATA_HOME/pnpm"

# Let Claude Code upgrade its own Homebrew cask.
export CLAUDE_CODE_PACKAGE_MANAGER_AUTO_UPDATE=1

# pnpm globals go last so they don't shadow other installs.
path=("$HOME/.local/bin" ${path:#$PNPM_HOME/bin} "$PNPM_HOME/bin")
