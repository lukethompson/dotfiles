#!/bin/bash

set -euo pipefail

BLUE='\033[0;34m'
GREEN='\033[0;32m'
NOCOLOR='\033[0m'
RED='\033[0;31m'

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Match .zshenv, which may not be linked yet. brew trust saves its state here.
export XDG_CONFIG_HOME="$HOME/.config"

CHECK_MODE=false
PLATFORM=""
BUNDLE_FAILED=false
SSH_KEY_CREATED=false
STOW_CONFLICTS=()
STOW_ERROR=""

# Create these before stowing so runtime writes don't land in the repo.
REAL_DIRS=(.config .config/zsh)

LINUX_COMMANDS=(git stow zsh)

info() { echo -e "${BLUE}$1${NOCOLOR}"; }
success() { echo -e "${GREEN}$1${NOCOLOR}"; }
error() { echo -e "${RED}$1${NOCOLOR}" >&2; }

has_command() { command -v "$1" &>/dev/null; }

unsupported() {
  error "Unsupported system: $1"
  error "These dotfiles support Apple Silicon macOS and Linux."
  exit 1
}

detect_platform() {
  local os
  local arch

  if [ "$(id -u)" -eq 0 ]; then
    error "Run this as your own user, not root."
    exit 1
  fi

  os="$(uname -s)"
  case "$os" in
    Darwin)
      arch="$(uname -m)"
      [ "$arch" = arm64 ] || unsupported "macOS on $arch"
      PLATFORM=macos
      ;;
    Linux)
      PLATFORM=linux
      ;;
    *)
      unsupported "$os"
      ;;
  esac
}

missing_commands() {
  local name
  local missing=""

  for name in "$@"; do
    has_command "$name" || missing="$missing $name"
  done
  echo "${missing# }"
}

# xcode-select --install returns before the install finishes, so ask for a re-run.
require_command_line_tools() {
  info "Checking for Command Line Tools..."
  if xcode-select -p &>/dev/null; then
    success "Command Line Tools are installed"
    return
  fi

  xcode-select --install
  error "Command Line Tools are not installed. Finish the installer that just opened, then re-run this script."
  exit 1
}

# This script doesn't install software on Linux.
require_linux_commands() {
  local missing

  info "Checking for ${LINUX_COMMANDS[*]}..."
  missing="$(missing_commands "${LINUX_COMMANDS[@]}")"
  if [ -n "$missing" ]; then
    error "Missing: $missing. Install them with your package manager, then re-run this script."
    exit 1
  fi
  success "${LINUX_COMMANDS[*]} are installed"
}

init_submodules() {
  info "Fetching zsh plugins and prompt..."
  git -C "$DOTFILES_DIR" submodule update --init --recursive
  success "Submodules ready"
}

install_homebrew() {
  info "Checking for Homebrew..."
  # brew isn't on PATH until .zprofile runs.
  if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    success "Homebrew is already installed"
    return
  fi

  info "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

  eval "$(/opt/homebrew/bin/brew shellenv)"

  if ! has_command brew; then
    error "Homebrew installation failed: brew not found on PATH"
    exit 1
  fi

  success "Homebrew installation complete"
}

# Installed separately so a Brewfile failure can't block setup.
install_required_packages() {
  info "Installing stow and fnm..."
  # Don't upgrade them if they're already installed.
  HOMEBREW_NO_INSTALL_UPGRADE=1 brew install stow fnm
  success "stow and fnm installed"
}

backup_path() {
  local path="$1"
  local stamp
  stamp="$(date +%Y%m%d-%H%M%S)"
  local backup="$path.bak.$stamp"
  local suffix=1

  while [ -e "$backup" ]; do
    backup="$path.bak.$stamp-$suffix"
    suffix=$((suffix + 1))
  done

  mv "$path" "$backup"
  echo "$backup"
}

# Sets STOW_CONFLICTS to the files blocking stow. Any other failure returns 1 with
# stow's output in STOW_ERROR.
detect_stow_conflicts() {
  local target="$1"
  local output=""
  local path

  STOW_CONFLICTS=()
  STOW_ERROR=""

  if output="$(stow --dir="$DOTFILES_DIR" --target="$target" --restow --no . 2>&1 >/dev/null)"; then
    return 0
  fi

  while IFS= read -r path; do
    [ -n "$path" ] || continue
    STOW_CONFLICTS[${#STOW_CONFLICTS[@]}]="$target/$path"
  done <<EOF
$(printf '%s\n' "$output" | sed -n \
  -e 's/.*over existing target \(.*\) since.*/\1/p' \
  -e 's/.*existing target is not owned by stow: \(.*\)/\1/p')
EOF

  if [ "${#STOW_CONFLICTS[@]}" -eq 0 ]; then
    STOW_ERROR="$output"
    return 1
  fi
}

detect_stow_conflicts_or_exit() {
  if ! detect_stow_conflicts "$1"; then
    error "stow failed for a reason other than a file conflict:"
    error "$STOW_ERROR"
    exit 1
  fi
}

ensure_real_dirs() {
  local target="$1"
  local dir

  for dir in "${REAL_DIRS[@]}"; do
    if [ -L "$target/$dir" ]; then
      error "$target/$dir is a symlink, so writes to it land in the repo."
      error "Unstow with: stow --dir=\"$DOTFILES_DIR\" --target=\"$target\" -D ."
      error "Move any untracked runtime files out of $DOTFILES_DIR/$dir, then re-run."
      exit 1
    fi
    mkdir -p "$target/$dir"
  done
}

resolve_stow_conflicts() {
  local target="$1"
  local path
  local backup

  info "Checking for files that would block symlinking..."
  detect_stow_conflicts_or_exit "$target"

  if [ "${#STOW_CONFLICTS[@]}" -eq 0 ]; then
    success "No conflicting files found"
    return
  fi

  for path in "${STOW_CONFLICTS[@]}"; do
    echo "Backing up $path"
    backup="$(backup_path "$path")"
    success "Backup complete: $backup created"
  done

  # Don't loop: backing up again won't clear anything still left.
  detect_stow_conflicts_or_exit "$target"
  if [ "${#STOW_CONFLICTS[@]}" -ne 0 ]; then
    error "Files still block symlinking after backing up:"
    for path in "${STOW_CONFLICTS[@]}"; do
      error "  $path"
    done
    exit 1
  fi
}

stow_dotfiles() {
  local target="${1:-$HOME}"

  ensure_real_dirs "$target"
  resolve_stow_conflicts "$target"

  info "Symlinking dotfiles into $target..."
  stow --dir="$DOTFILES_DIR" --target="$target" --restow .
  success "Dotfiles symlinked"
}

configure_git_identity() {
  local gitconfig="$HOME/.gitconfig"
  local git_name
  local git_email

  info "Checking for local git identity..."
  git_name="$(git config --file "$gitconfig" --get user.name || true)"
  git_email="$(git config --file "$gitconfig" --get user.email || true)"

  if [ -n "$git_name" ] && [ -n "$git_email" ]; then
    success "Git identity already configured ($git_email)"
    return
  fi

  if [ ! -t 0 ]; then
    echo "Not running interactively, skipping git identity setup"
    return
  fi

  while [ -z "$git_name" ]; do
    read -r -p "Enter your git author name: " git_name
  done

  while [ -z "$git_email" ]; do
    read -r -p "Enter your git author email: " git_email
  done

  git config --file "$gitconfig" user.name "$git_name"
  git config --file "$gitconfig" user.email "$git_email"

  success "Git identity written to $gitconfig"
}

generate_github_ssh_key() {
  local reply
  local github_email

  info "Checking for existing GitHub SSH key..."
  if [ -f "$HOME/.ssh/github" ]; then
    success "GitHub SSH key already exists"
    return
  fi

  # ssh-keygen would overwrite this public key.
  if [ -e "$HOME/.ssh/github.pub" ]; then
    error "$HOME/.ssh/github.pub exists without its private key, so no key was generated."
    error "Move it aside, then re-run ./bootstrap.sh."
    return
  fi

  if [ ! -t 0 ]; then
    echo "Not running interactively, skipping GitHub SSH key generation"
    return
  fi

  read -r -p "Generate a GitHub SSH key now? [y/N] " reply
  if [[ ! "$reply" =~ ^[Yy]$ ]]; then
    echo "Skipping GitHub SSH key generation"
    return
  fi

  local default_email
  default_email="$(git config --global --get user.email || true)"

  if [ -n "$default_email" ]; then
    read -r -p "Enter your GitHub email for the SSH key [$default_email]: " github_email
    github_email="${github_email:-$default_email}"
  else
    read -r -p "Enter your GitHub email for the SSH key: " github_email
  fi

  info "Generating GitHub SSH key..."
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  ssh-keygen -t ed25519 -C "$github_email" -f "$HOME/.ssh/github"

  if ! ssh-add --apple-use-keychain "$HOME/.ssh/github"; then
    error "Could not add the key to the agent; ssh will add it on first use."
  fi

  SSH_KEY_CREATED=true
  success "GitHub SSH key created. Copy the public key below, then add it at https://github.com/settings/ssh/new"
  echo
  cat "$HOME/.ssh/github.pub"
}

# Separate from key generation so a re-run can finish an interrupted setup.
configure_github_ssh_host() {
  local ssh_config="$HOME/.ssh/config"

  if [ ! -f "$HOME/.ssh/github" ]; then
    return
  fi

  info "Checking GitHub SSH config..."
  # ssh -G ignores IdentityFile entries for other hosts.
  if ssh -G -F "$ssh_config" github.com </dev/null 2>/dev/null |
    grep -Eqx "identityfile (~|$HOME)/\.ssh/github"; then
    success "GitHub SSH config already uses ~/.ssh/github"
    return
  fi

  local host_block
  host_block="$(cat <<'EOF'
Host github.com
  AddKeysToAgent yes
  UseKeychain yes
  IdentityFile ~/.ssh/github
EOF
)"

  if grep -Eiq '^[[:space:]]*Host[[:space:]]+(.*[[:space:]])?github\.com([[:space:]]|$)' "$ssh_config" 2>/dev/null; then
    error "$ssh_config already has a github.com Host block, so it was left unchanged."
    error "Make sure that block uses the new key, for example:"
    printf '%s\n' "$host_block" >&2
    return
  fi

  printf '\n%s\n' "$host_block" >>"$ssh_config"
  chmod 600 "$ssh_config"
  success "GitHub SSH config written to $ssh_config"
}

install_homebrew_packages() {
  info "Installing Homebrew packages..."
  # Homebrew won't load third-party formulae until they're trusted.
  if ! brew trust --formula anomalyco/tap/opencode-v2; then
    BUNDLE_FAILED=true
    error "Could not trust anomalyco/tap/opencode-v2; brew bundle will fail to install it."
  fi
  # Upgrading casks can quit running apps.
  if ! brew bundle install --no-upgrade --file="$DOTFILES_DIR/Brewfile"; then
    BUNDLE_FAILED=true
    error "Some Homebrew packages failed to install. Continuing with the remaining steps."
    return
  fi
  success "Homebrew packages installation complete"
}

install_node() {
  info "Checking for Node..."
  eval "$(fnm env --shell bash)"

  if fnm current &>/dev/null && [ "$(fnm current)" != "none" ]; then
    success "Node is already installed ($(fnm current))"
    return
  fi

  info "Installing latest LTS Node with fnm..."
  fnm install --lts
  fnm default lts-latest
  fnm use lts-latest
  success "Node installation complete ($(node --version))"
}

login_github_cli() {
  local login="gh auth login --hostname github.com --git-protocol ssh"
  local reply

  info "Checking GitHub CLI login..."
  if ! has_command gh; then
    error "gh is not installed, so the GitHub CLI login was skipped. Install it, then run: $login"
    return
  fi

  if gh auth status --hostname github.com &>/dev/null; then
    success "GitHub CLI is logged in"
    return
  fi

  if [ ! -t 0 ]; then
    echo "Not running interactively, skipping GitHub CLI login. Log in with: $login"
    return
  fi

  read -r -p "Log in to the GitHub CLI now? [y/N] " reply
  if [[ ! "$reply" =~ ^[Yy]$ ]]; then
    echo "Skipping GitHub CLI login. Log in later with: $login"
    return
  fi

  if ! gh auth login --hostname github.com --git-protocol ssh; then
    error "GitHub CLI login failed. Try again with: $login"
    return
  fi
  success "GitHub CLI logged in"
}

# Homebrew won't install tap formulae with outdated Command Line Tools.
check_command_line_tools() {
  local version
  local latest

  info "Command Line Tools:"
  if ! xcode-select -p &>/dev/null; then
    echo "  not installed; a run would open the installer and stop"
    return
  fi

  # Empty when full Xcode is used instead.
  if version="$(pkgutil --pkg-info=com.apple.pkg.CLTools_Executables 2>/dev/null | awk '/^version:/ { print $2 }')" && [ -n "$version" ]; then
    echo "  installed: $version"
  else
    echo "  installed at $(xcode-select -p)"
  fi

  latest="$(softwareupdate --list 2>&1 | sed -n 's/^\* Label: \(Command Line Tools.*\)$/\1/p' | sort -V | tail -1)"
  if [ -z "$latest" ]; then
    echo "  up to date"
    return
  fi

  echo "  update available: $latest"
  echo "  install with: sudo softwareupdate --install $(printf '%q' "$latest")"
}

check_linux_commands() {
  local missing

  info "Required commands:"
  missing="$(missing_commands "${LINUX_COMMANDS[@]}")"
  if [ -z "$missing" ]; then
    echo "  ${LINUX_COMMANDS[*]} installed"
    return
  fi
  echo "  missing: $missing; a run would stop until they're installed"
}

check_submodules() {
  local status
  local stale

  info "Submodules:"
  if ! has_command git; then
    echo "  git is not installed; submodules are checked once it is"
    return
  fi
  status="$(git -C "$DOTFILES_DIR" submodule status)"

  # '-' means not initialised, '+' means on a different commit.
  stale="$(printf '%s\n' "$status" | grep -c '^[-+]' || true)"
  if [ "$stale" -eq 0 ]; then
    echo "  all at their recorded commit"
    return
  fi

  printf '%s\n' "$status" | grep '^[-+]' | sed 's/^/  /'
}

check_homebrew_packages() {
  local output
  local missing

  info "Homebrew packages:"
  if [ ! -x /opt/homebrew/bin/brew ]; then
    echo "  Homebrew is not installed; every Brewfile entry would be installed"
    return
  fi

  # Auto-update can take minutes.
  if output="$(HOMEBREW_NO_AUTO_UPDATE=1 brew bundle check --no-upgrade --file="$DOTFILES_DIR/Brewfile" --verbose 2>&1)"; then
    echo "  all installed"
    return
  fi

  missing="$(printf '%s\n' "$output" | grep -c 'needs to be installed' || true)"
  echo "  $missing to install"
  printf '%s\n' "$output" | grep 'needs to be installed' | sed 's/^/  /' || true
}

check_node() {
  local version

  info "Node:"
  if ! has_command fnm; then
    echo "  fnm is not installed; a run would install it and the latest LTS Node"
    return
  fi

  # fnm current needs fnm env, which writes to disk; fnm default doesn't.
  if version="$(fnm default 2>/dev/null)" && [ -n "$version" ]; then
    echo "  installed: $version"
  else
    echo "  a run would install the latest LTS Node"
  fi
}

check_real_dirs() {
  local target="${1:-$HOME}"
  local dir
  local folded=false

  info "Runtime directories:"
  for dir in "${REAL_DIRS[@]}"; do
    if [ -L "$target/$dir" ]; then
      echo "  $target/$dir is a symlink; a run would stop until it is unstowed"
      folded=true
    fi
  done

  if [ "$folded" = false ]; then
    echo "  none folded into the repo"
  fi
}

check_stow_conflicts() {
  local target="${1:-$HOME}"
  local path

  info "Files that would be backed up before symlinking:"
  if ! has_command stow; then
    echo "  stow is not installed; conflicts are checked once it is"
    return
  fi

  if ! detect_stow_conflicts "$target"; then
    echo "  stow failed for a reason other than a file conflict; a run would stop here:"
    printf '%s\n' "$STOW_ERROR" | sed 's/^/    /'
    return
  fi

  if [ "${#STOW_CONFLICTS[@]}" -eq 0 ]; then
    echo "  none"
    return
  fi

  for path in "${STOW_CONFLICTS[@]}"; do
    echo "  $path"
  done
}

check_stow_links() {
  local target="${1:-$HOME}"
  local output
  local links
  local link
  local dir

  info "Symlinks a run would add:"
  if ! has_command stow; then
    echo "  stow is not installed; links are checked once it is"
    return
  fi

  # Without these directories, stow reports directory links, not file links.
  for dir in "${REAL_DIRS[@]}"; do
    if [ ! -d "$target/$dir" ]; then
      echo "  all of them; a run creates the runtime directories first"
      return
    fi
  done

  if ! output="$(stow --dir="$DOTFILES_DIR" --target="$target" --restow --no -v . 2>&1)"; then
    echo "  listed once the conflicts above are resolved"
    return
  fi

  # Ignore links that restow only recreates.
  links="$(printf '%s\n' "$output" | grep '^LINK: ' | grep -v '(reverts previous action)$' |
    sed 's/^LINK: \(.*\) => .*/\1/' || true)"
  if [ -z "$links" ]; then
    echo "  none"
    return
  fi
  while IFS= read -r link; do
    printf '  %s/%s\n' "$target" "$link"
  done <<EOF
$links
EOF
}

check_prompts() {
  local target="${1:-$HOME}"

  info "Interactive prompts:"
  if git config --file "$target/.gitconfig" --get user.name &>/dev/null &&
    git config --file "$target/.gitconfig" --get user.email &>/dev/null; then
    echo "  git identity: already configured"
  else
    echo "  git identity: would prompt for name and email"
  fi

  if [ "$PLATFORM" != macos ]; then
    return
  fi

  if [ -f "$target/.ssh/github" ]; then
    echo "  GitHub SSH key: already exists"
  elif [ -e "$target/.ssh/github.pub" ]; then
    echo "  GitHub SSH key: ~/.ssh/github.pub exists without its private key; a run would skip it"
  else
    echo "  GitHub SSH key: would prompt to generate one"
  fi

  if ! has_command gh; then
    echo "  GitHub CLI login: gh is not installed yet; a run would offer to log in once it is"
  elif gh auth status --hostname github.com &>/dev/null; then
    echo "  GitHub CLI login: already logged in"
  else
    echo "  GitHub CLI login: would prompt to log in"
  fi
}

# Every check must be read-only.
run_check() {
  local target="${1:-$HOME}"

  info "Check mode: reporting what a run would change, changing nothing."
  echo

  case "$PLATFORM" in
    macos)
      if [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
      fi

      check_command_line_tools
      echo
      check_submodules
      echo
      check_homebrew_packages
      echo
      check_node
      ;;
    linux)
      check_linux_commands
      echo
      check_submodules
      ;;
  esac
  echo
  check_real_dirs "$target"
  echo
  check_stow_conflicts "$target"
  echo
  check_stow_links "$target"
  echo
  check_prompts "$target"
}

usage() {
  cat <<EOF
Usage: ${0##*/} [--check]

  --check     Report what a run would change, without changing anything.
  -h, --help  Show this help.

On macOS, a run installs Homebrew and the Brewfile, links the dotfiles, and sets
up Node and GitHub access. On Linux, it only links the dotfiles: install git,
stow and zsh first.
EOF
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --check)
        CHECK_MODE=true
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        error "Unknown option: $1"
        usage >&2
        exit 1
        ;;
    esac
    shift
  done
}

main() {
  parse_args "$@"
  detect_platform

  if [ "$CHECK_MODE" = true ]; then
    run_check "$HOME"
    exit 0
  fi

  case "$PLATFORM" in
    macos)
      require_command_line_tools
      init_submodules
      install_homebrew
      install_required_packages
      ;;
    linux)
      require_linux_commands
      init_submodules
      ;;
  esac

  stow_dotfiles "$HOME"
  configure_git_identity

  if [ "$PLATFORM" = macos ]; then
    generate_github_ssh_key
    configure_github_ssh_host
    install_homebrew_packages
    install_node
    login_github_cli
  fi

  # Repeated here because brew bundle's output buries the first message.
  if [ "$SSH_KEY_CREATED" = true ]; then
    info "Remember to add your SSH key at https://github.com/settings/ssh/new"
    info "Copy it with: pbcopy < ~/.ssh/github.pub"
  fi

  if [ "$BUNDLE_FAILED" = true ]; then
    error "Bootstrap finished, but some Homebrew packages failed to install."
    error "Fix them, then re-run: brew bundle install --no-upgrade --file=\"$DOTFILES_DIR/Brewfile\""
    exit 1
  fi

  success "Bootstrap complete! Please reload your terminal."
}

# Don't run when sourced, so functions can be tested.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
