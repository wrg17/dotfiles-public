#!/usr/bin/env bash
# bootstrap/prereqs.sh
# Install the handful of packages these configs cannot bootstrap without.
#
# zsh, tmux, stow, git and curl have to be findable before the shell
# environment loads, which rules out installing them with anything this repo
# configures. On Linux that means apt specifically, not linuxbrew: .zshenv is
# what puts the brew prefix on PATH, so a brew-installed zsh cannot be the
# shell that sources .zshenv.
#
# The scope is this list and nothing else. It adds no package repositories,
# writes nothing under /etc, and does not touch your login shell, your groups,
# or any system service. test/publish.bats enforces all of that -- the platform
# bootstrap this replaces did every one of those things, which is why that
# script is no longer published.
#
# Idempotent: already-present tools are skipped, so re-running is a no-op.

set -euo pipefail

PKGS=(zsh tmux stow git curl)

log() { printf '==> %s\n' "$*"; }

missing=()
for p in "${PKGS[@]}"; do
  command -v "$p" >/dev/null 2>&1 || missing+=("$p")
done

if [ "${#missing[@]}" -eq 0 ]; then
  log "all prerequisites already present: ${PKGS[*]}"
  exit 0
fi

log "missing: ${missing[*]}"

case "$(uname -s)" in
  Linux)
    if ! command -v apt-get >/dev/null 2>&1; then
      echo "Error: no apt-get on this system." >&2
      echo "       Install these with your distribution's package manager, then" >&2
      echo "       re-run: ${missing[*]}" >&2
      exit 1
    fi
    log "installing with apt-get (needs sudo for the install itself)"
    sudo apt-get update -qq
    sudo apt-get install -y --no-install-recommends "${missing[@]}"
    ;;

  Darwin)
    # Homebrew is how these arrive on macOS, but installing it is a much larger
    # action than installing five packages -- it is a third-party installer that
    # writes outside $HOME. So it is offered, never assumed, and a
    # non-interactive run declines rather than deciding for you.
    if ! command -v brew >/dev/null 2>&1; then
      log "Homebrew is not installed, and it is how these packages arrive on macOS"
      if [ -t 0 ]; then
        printf '    Install Homebrew now? [y/N] '
        read -r reply
      else
        reply=n
      fi
      case "$reply" in
        [yY]*)
          /bin/bash -c \
            "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
          # Homebrew does not add itself to the PATH of the shell that installs
          # it, so the brew call below would not find it otherwise.
          for prefix in /opt/homebrew /usr/local; do
            if [ -x "$prefix/bin/brew" ]; then
              eval "$("$prefix/bin/brew" shellenv)"
              break
            fi
          done
          ;;
        *)
          echo "    Declined. Install Homebrew, then re-run this:" >&2
          # shellcheck disable=SC2016  # printed verbatim for the user to copy,
          # so the command substitution must not expand here.
          echo '    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"' >&2
          exit 1
          ;;
      esac
    fi
    log "installing with brew"
    brew install "${missing[@]}"
    ;;

  *)
    echo "Error: unsupported platform $(uname -s)." >&2
    echo "       Install these by hand, then re-run: ${missing[*]}" >&2
    exit 1
    ;;
esac

log "done"
echo
echo "    Next: make stow      symlink the configs into \$HOME"
echo "          make tools     fetch the CLI tools they expect"
echo
echo "    zsh is installed but not made your login shell -- that is left to you:"
echo "          chsh -s \"\$(command -v zsh)\""
