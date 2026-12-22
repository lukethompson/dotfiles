# dotfiles

Personal dotfiles deployed with GNU Stow, shared between Apple Silicon macOS and Linux. Run
`bootstrap.sh` as your own user, not root. On macOS it sets up the machine: Homebrew and the
Brewfile, the dotfiles, Node, and GitHub access. On Linux (any distribution) it requires `git`,
`stow` and `zsh`, and only links the dotfiles. Don't add package installs, services, or account
setup for Linux.

## Verifying changes

There is no build. Start with the relevant read-only checks:

| Command | Checks |
| --- | --- |
| `./bootstrap.sh --check` | Reports what a run would change, changing nothing |
| `/bin/bash -n bootstrap.sh` | Script syntax with the interpreter bootstrap uses |
| `zsh -n <file>` | Syntax of a changed zsh file |
| `git diff --check` | Whitespace errors |
| `stow --dir=. --target="$HOME" --restow --no .` | Dry run: lists conflicts without linking |
| `/Applications/Ghostty.app/Contents/MacOS/ghostty +validate-config` | Ghostty config. Silent when valid |
| `tests/shell-startup.sh --local` | Login shells start silently on this machine, from a scratch `HOME` |
| `tests/shell-startup.sh [image...]` | The same in Linux distribution containers. Needs only Docker (OrbStack on macOS) |

`tests/shell-startup.sh` stows the working tree (tracked files plus untracked ones that aren't
ignored) into a scratch `HOME`, then starts `zsh -lic :` under a pseudo-terminal with the system
`PATH` and with `/usr/bin:/bin`. Any output, a non-zero exit, a hang, or a write into the repo
fails it. With no images, it runs its default set one at a time: Debian, current Ubuntu LTS,
Fedora, Arch, and Alpine. To finish sooner, run one command per image in parallel. Run it after
changing zsh files or the stowed layout.

Run ShellCheck on changed scripts where it's installed.

## How deployment works

Once stowed, editing a linked file edits the live config. `reload` (`exec zsh`) starts a
non-login shell that inherits `ZDOTDIR`: it re-reads `.zshrc` and aliases, but `.zshenv` and
`.zprofile` changes need a new terminal tab or window. Ghostty reloads its config with ⌘⇧,.

- **New repo-root files deploy to `$HOME` by default.** Add repo-only files to `.stow-local-ignore`.
- **Stow folds missing directories into symlinks to the repo.** Create `~/.config` and
  `~/.config/zsh` as real directories before stowing so runtime writes don't land in the repo.
  Add new runtime directories to `REAL_DIRS` in `bootstrap.sh`. Git and alias directories are
  folded on purpose; `~/.config/aliases/local` lands in the repo and is gitignored.

These commands change the machine or checkout. Run them for setup or deployment, not verification:

| Command | When |
| --- | --- |
| `./bootstrap.sh` | Setup. macOS: installs missing packages without upgrading existing ones. Both: backs up conflicting files, then stows |
| `stow --dir=. --target="$HOME" --restow .` | Refresh live links after changing the stowed file layout |
| `brew bundle install --no-upgrade --file=Brewfile` | Install missing Brewfile entries on macOS |
| `git submodule update --init --recursive` | Fetch the zsh plugins and prompt into the checkout |

### Which zsh file

- `.zshenv` — environment only. Keep it at the repo root: zsh reads it before `ZDOTDIR` is set.
  Put user `PATH` entries here. Nested shells inherit `ZDOTDIR` and skip the root `.zshenv`.
- `.config/zsh/.zprofile` — login shells. Restore user `PATH` order after macOS `path_helper`,
  Homebrew, OrbStack, and distributions whose `/etc/zsh/zprofile` resets `PATH`: `~/.local/bin`
  first, `$PNPM_HOME/bin` last. Keep its `path=` line identical to the one in `.zshenv`.
- `.config/zsh/.zshrc` — interactive setup. Guard optional tools with
  `(( $+commands[tool] ))` so a fresh machine can start a shell before they're installed.
- Aliases live in `.config/aliases/base`.

## Conventions

- Keep machine-specific values in untracked files: `~/.config/aliases/local`,
  `~/.config/zsh/.zshrc.local`, and `~/.gitconfig`.
- Shell scripts are bash with `set -euo pipefail`.
- Keep comments and docs short and plain. Explain why, not what, and skip section banners in short
  files. Comments on their own line end with a full stop; headings, Brewfile descriptions and
  comments after code don't.
- Platform-specific steps go in `main`'s and `run_check`'s `case "$PLATFORM"` (`macos` or
  `linux`). macOS is the primary machine: don't trade away its setup to share a line with Linux.
- Linux support means any distribution. Key zsh on Linux features, never on the distribution:
  no `/etc/os-release` checks and no per-distro zsh files. Where distributions differ (package
  names, binary names like `fdfind`, old tool versions), fix that on the machine; zsh only guards
  optional tools.
- Put platform differences behind `$OSTYPE`, never behind whether a command exists. Command
  lookups are for tool guards only. Only what must exist outside interactive shells goes in
  `.zshenv`.
- Reflect new bootstrap machine changes in `--check`. Keep check mode read-only.
- Brewfile: taps first, then `brew` and `cask` entries, each sorted by name (ignoring any tap
  prefix) and preceded by a `# description` comment taken from `brew desc`.
- Conventional Commits with a scope: `bootstrap`, `zsh`, `git`, `brewfile`, `stow`, `ghostty`,
  `readme`, `agents`, `tests` — e.g. `feat(bootstrap):`, `fix(zsh):`, `chore(brewfile):`

## Gotchas

- **`bootstrap.sh` runs under macOS's `/bin/bash` 3.2**, and so does `tests/shell-startup.sh`.
  No bash 4 features (`mapfile`, associative arrays, `${var,,}`). Expanding an empty array errors
  under `set -u`, so check `${#array[@]}` before looping.
- **Third-party tap formulae must be trusted before `brew bundle` loads them.** Adding one to the
  Brewfile means adding a `brew trust` for it in `install_homebrew_packages`.
- **Installers that append to `.zshrc` or `.zprofile` in `$ZDOTDIR` are editing the repo**, since
  both are symlinks into it. Review those changes before committing: guard any `source` of a
  file that only exists on this machine, or move the line into `~/.config/zsh/.zshrc.local`.
  Where an installer can skip shell edits, turn them off and put any setup it needs in
  `.zshrc.local`.
- **Never copy auth stores** (`~/.claude`, `~/.codex`, `~/.config/gh`) between machines.
- **Interactive zsh without a terminal prints `can't change option: zle`.** Test startup under a
  pseudo-terminal, as `tests/shell-startup.sh` does.
- `.config/zsh/plugins/*` and `.config/zsh/prompt` are git submodules. Do not edit their contents;
  update the submodule instead.
- On macOS, check `/opt/homebrew/bin/brew` directly: it can be installed before `.zprofile`
  puts it on `PATH`.
