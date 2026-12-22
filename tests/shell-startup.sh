#!/bin/bash
# Checks that zsh login shells start without output, using the working tree.
#
#   tests/shell-startup.sh                 # default Linux images, in Docker
#   tests/shell-startup.sh fedora:latest   # just these images
#   tests/shell-startup.sh --local         # this machine

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

DEFAULT_IMAGES=(
  debian:trixie
  ubuntu:26.04
  fedora:latest
  archlinux:latest
  alpine:latest
)

# POSIX sh; $1 is the dotfiles directory. Fails on startup output, a non-zero exit,
# or a write into the repo, which means stow folded a directory.
# Uses zpty because interactive zsh prints an error without a terminal.
read -r -d '' CHECK_SCRIPT <<'EOF' || true
set -eu
dotfiles=$1
zsh=$(command -v zsh)
home=$(mktemp -d)
marker=$(mktemp)
pty=$(mktemp)
failed=0

# Runs its arguments in a pseudo-terminal and exits with their status, or 124
# after 30 seconds.
cat >"$pty" <<'PTY'
zmodload zsh/zpty zsh/zselect || exit 125
zpty run "${(j: :)${(q)@}}; print -r -- __exit=\$?"
local fd=$REPLY out= line deadline=$(( SECONDS + 30 ))
while [[ $out != *__exit=<->$'\r'* ]]; do
  if (( SECONDS >= deadline )); then
    zpty -d run
    print -r -- "${out//$'\r'/}"
    print -r -- "timed out; is the shell waiting for input?"
    exit 124
  fi
  zselect -t 100 -r $fd || continue
  zpty -r run line || break
  out+=$line
done
zpty -d run
out=${out//$'\r'/}
if [[ $out != *__exit=<->$'\n'* ]]; then
  print -r -- "$out"
  print -r -- "the shell exited without reporting a status"
  exit 125
fi
print -rn -- "${out%__exit=*}"
exit ${${out##*__exit=}%%$'\n'*}
PTY

mkdir -p "$home/.config/zsh"
stow --dir="$dotfiles" --target="$home" .

# global_rcs is unset to skip /etc/zlogout: Fedora's clears the screen.
for label in system minimal; do
  path=$PATH
  [ "$label" = system ] || path=/usr/bin:/bin
  status=0
  output=$(cd "$home" && "$zsh" -f "$pty" env -i HOME="$home" TERM=xterm-256color PATH="$path" "$zsh" -lic 'unsetopt global_rcs' 2>&1) || status=$?
  if [ "$status" -ne 0 ] || [ -n "$output" ]; then
    echo "$label PATH: exit status $status"
    [ -z "$output" ] || printf '%s\n' "$output" | sed 's/^/  /'
    failed=1
  fi
done

written=$(find "$dotfiles" -newer "$marker")
if [ -n "$written" ]; then
  echo "Shell startup wrote into the repo:"
  printf '%s\n' "$written" | sed 's/^/  /'
  failed=1
fi

rm -rf "$home" "$marker" "$pty"
exit "$failed"
EOF

# Unpacks the repo from stdin, installs zsh, stow and fzf, then runs CHECK_SCRIPT.
# Exits 3 if setup fails.
read -r -d '' CONTAINER_SCRIPT <<'EOF' || true
set -eu
mkdir /dotfiles
tar -C /dotfiles -xf -
# compinit rejects directories owned by other users.
chown -R 0:0 /dotfiles

{
  if command -v apt-get; then
    apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends zsh stow fzf
  elif command -v dnf; then
    dnf install -y zsh stow fzf
  elif command -v pacman; then
    # pacman's sandbox fails under emulation.
    pacman -Sy --noconfirm --disable-sandbox zsh stow fzf
  elif command -v apk; then
    apk add zsh stow fzf
  else
    echo "No supported package manager"
    false
  fi
} </dev/null >/tmp/setup.log 2>&1 || { cat /tmp/setup.log; exit 3; }

printf '%s\n' "$CHECK_SCRIPT" >/tmp/check.sh
sh /tmp/check.sh /dotfiles
EOF

info() { printf '\033[0;34m%s\033[0m\n' "$1"; }
pass() { printf '\033[0;32m%s\033[0m\n' "$1"; }
fail() { printf '\033[0;31m%s\033[0m\n' "$1" >&2; }

usage() {
  sed -n '2,6s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"
}

# NUL-separated, without files deleted from the working tree.
repo_files() {
  {
    git -C "$DOTFILES_DIR" ls-files -z --recurse-submodules
    git -C "$DOTFILES_DIR" ls-files -z --others --exclude-standard
  } | while IFS= read -r -d '' file; do
    if [ -e "$DOTFILES_DIR/$file" ] || [ -L "$DOTFILES_DIR/$file" ]; then
      printf '%s\0' "$file"
    fi
  done
}

# COPYFILE_DISABLE stops macOS tar adding ._ files.
repo_archive() {
  repo_files | COPYFILE_DISABLE=1 tar -C "$DOTFILES_DIR" --no-xattrs --null -T - -cf -
}

require_submodules() {
  if git -C "$DOTFILES_DIR" submodule status | grep -q '^-'; then
    fail "Submodules aren't checked out. Run: git -C \"$DOTFILES_DIR\" submodule update --init --recursive"
    exit 1
  fi
}

# report <name> <status> <output>
report() {
  case "$2" in
    0) pass "  ok" ;;
    3)
      fail "  setup failed:"
      printf '%s\n' "$3" | tail -20 | sed 's/^/    /' >&2
      ;;
    *)
      fail "  failed:"
      printf '%s\n' "$3" | sed 's/^/    /' >&2
      ;;
  esac
}

run_local() {
  local dir
  local output
  local status=0

  info "==> local ($(uname -s))"
  dir="$(mktemp -d)"
  repo_archive | tar -C "$dir" -xf -
  output="$(sh -c "$CHECK_SCRIPT" sh "$dir" 2>&1)" || status=$?
  rm -rf "$dir"
  report local "$status" "$output"
  return "$status"
}

# Arch only publishes amd64 images, and Docker won't pick a foreign platform itself.
image_platform() {
  case "$1" in
    archlinux | archlinux:*) echo linux/amd64 ;;
  esac
}

run_image() {
  local image="$1"
  local platform
  local args=(--rm -i --quiet -e CHECK_SCRIPT="$CHECK_SCRIPT")
  local output
  local status=0

  info "==> $image"
  platform="$(image_platform "$image")"
  if [ -n "$platform" ]; then
    args=("${args[@]}" --platform "$platform")
  fi
  # Drop tar's errors: it only fails when docker does, and docker explains why.
  output="$(repo_archive 2>/dev/null | docker run "${args[@]}" "$image" sh -c "$CONTAINER_SCRIPT" 2>&1)" || status=$?
  report "$image" "$status" "$output"
  return "$status"
}

main() {
  local images=()
  local local_run=false
  local image
  local failed=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --local) local_run=true ;;
      -h | --help)
        usage
        exit 0
        ;;
      -*)
        fail "Unknown option: $1"
        usage >&2
        exit 1
        ;;
      *) images[${#images[@]}]="$1" ;;
    esac
    shift
  done

  require_submodules

  if [ "$local_run" = true ]; then
    if [ "${#images[@]}" -ne 0 ]; then
      fail "--local doesn't take images"
      exit 1
    fi
    run_local
    exit
  fi

  if ! docker info >/dev/null 2>&1; then
    fail "Docker isn't running."
    exit 1
  fi

  if [ "${#images[@]}" -eq 0 ]; then
    images=("${DEFAULT_IMAGES[@]}")
  fi

  for image in "${images[@]}"; do
    run_image "$image" || failed[${#failed[@]}]="$image"
  done

  echo
  if [ "${#failed[@]}" -ne 0 ]; then
    fail "Failed: ${failed[*]}"
    exit 1
  fi
  pass "All ${#images[@]} passed"
}

main "$@"
