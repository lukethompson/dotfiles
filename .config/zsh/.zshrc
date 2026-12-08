# =====================================
# History
# =====================================

# Set here because macOS /etc/zshrc overrides .zshenv.
HISTFILE="$ZDOTDIR/.zsh_history"
HISTSIZE=50000
SAVEHIST=50000

# =====================================
# Prompt
# =====================================

fpath+=($ZDOTDIR/prompt)
autoload -U promptinit; promptinit
prompt pure
# Stop pure repeating its path line under Ghostty's shell integration.
prompt_newline=$'\n'

# =====================================
# Tools
# =====================================

if (( $+commands[fnm] )); then
  path=(${path:#*/fnm_multishells/*}) # drop dirs inherited from the parent shell
  eval "$(fnm env --use-on-cd --shell zsh)"
fi
if (( $+commands[fzf] )); then
  source <(fzf --zsh)
fi

# =====================================
# Aliases
# =====================================

source "$XDG_CONFIG_HOME/aliases/base"

# =====================================
# Completions
# =====================================

source "$ZDOTDIR/completions.zsh"

# =====================================
# Plugins
# =====================================

source "$ZDOTDIR/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
source "$ZDOTDIR/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh"

# =====================================
# Optional local files
# =====================================

source "$XDG_CONFIG_HOME/aliases/local" 2> /dev/null
source "$ZDOTDIR/.zshrc.local" 2> /dev/null
