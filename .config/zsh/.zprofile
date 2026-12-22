# Drop duplicate PATH entries in nested login shells.
typeset -U path PATH

if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
fi

if [[ -r ~/.orbstack/shell/init.zsh ]]; then
  source ~/.orbstack/shell/init.zsh
fi

# path_helper, Homebrew and OrbStack all change PATH, so set the order from .zshenv again.
path=("$HOME/.local/bin" ${path:#$PNPM_HOME/bin} "$PNPM_HOME/bin")
