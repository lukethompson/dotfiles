export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_CACHE_HOME="$HOME/.cache"

# Editor
export EDITOR="code"
export VISUAL="code"

export ZDOTDIR="$XDG_CONFIG_HOME/zsh"

export PNPM_HOME="$XDG_DATA_HOME/pnpm"

# pnpm globals go last so they don't shadow other installs.
path=("$HOME/.local/bin" ${path:#$PNPM_HOME/bin} "$PNPM_HOME/bin")
