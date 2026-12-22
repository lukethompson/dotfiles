# Luke's dotfiles

My personal dotfiles for macOS and Linux (with a [Brewfile](Brewfile) for macOS).

## What's included

- zsh with the [Pure](https://github.com/sindresorhus/pure/) prompt and some useful plugins:
  - [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions)
  - [zsh-completions](https://github.com/zsh-users/zsh-completions)
  - [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting)
- [Homebrew](https://brew.sh/) packages listed in the [Brewfile](Brewfile)
- [Ghostty](https://ghostty.org/) configuration

## Requirements

### macOS

You'll need an Apple Silicon Mac. Once you've cloned the repo, run `bootstrap.sh` to do the rest. It
installs the Homebrew packages and Node, links the dotfiles, and offers to set up GitHub access.

### Linux

This _should_ work on most distros, but `bootstrap.sh` only links the dotfiles. You'll need to
install everything else yourself and make zsh your login shell. The bare minimum is:

- `git`
- `stow`
- `zsh`

## Installation

```bash
git clone https://github.com/lukethompson/dotfiles.git
cd dotfiles
# Optional: see what a run would change first
./bootstrap.sh --check
./bootstrap.sh
```

Run `bootstrap.sh` as your own user, not root. It backs up any conflicting files before linking the
dotfiles. It's safe to re-run at any time.

Open a new terminal after setup to load the new configuration.

## Local files

Machine-specific settings go in these untracked files:

- `~/.config/aliases/local`
- `~/.config/zsh/.zshrc.local`
- `~/.gitconfig` — your git identity, written by `bootstrap.sh`
