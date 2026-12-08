# ============================================================================
# .zshenv — sourced for ALL zsh invocations (including scripts)
# Keep this minimal: env vars only, no interactive-shell logic
# Cross-platform: detects Mac/Linux paths via existence checks
# ============================================================================

# ----------------------------------------------------------------------------
# XDG BASE DIRECTORIES
# ----------------------------------------------------------------------------
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

# ----------------------------------------------------------------------------
# REDIRECT TOOLS THAT POLLUTE $HOME INTO XDG DIRS
# ----------------------------------------------------------------------------
export ZDOTDIR="$XDG_CONFIG_HOME/zsh"
export HISTFILE="$XDG_STATE_HOME/zsh/history"

export CARGO_HOME="$XDG_DATA_HOME/cargo"
export RUSTUP_HOME="$XDG_DATA_HOME/rustup"
export GOPATH="$XDG_DATA_HOME/go"
export GOBIN="$GOPATH/bin"
export PYENV_ROOT="$XDG_DATA_HOME/pyenv"
export GOENV_ROOT="$XDG_DATA_HOME/goenv"
export RBENV_ROOT="$XDG_DATA_HOME/rbenv"
export NVM_DIR="$XDG_DATA_HOME/nvm"

# Expose nvm's default node to non-interactive shells (zsh -c, automation), and
# publish the directory as $_NVM_DEFAULT_BIN so .zshrc can place it in $path
# deliberately instead of inheriting wherever this prepend happened to land.
# Avoids sourcing nvm.sh — that's left lazy-loaded in .zshrc for ~500ms savings.
# Follow alias chain: default -> lts/* -> lts/krypton -> v24.17.0
#
# `nvm alias` stores the target string verbatim, so the end of the chain is not
# necessarily a directory name: `nvm alias default node` (what bootstrap runs)
# leaves the literal "node", and a hand-set default can be "24.17.0" or "24"
# with no leading v. Normalise the v, then glob for the newest install matching
# what's left — an empty prefix meaning "newest of all", as `node` does to nvm.
#
# Always recompute: a value exported by a parent shell can name a version that
# has since been uninstalled or a different NVM_DIR, and .zshrc would put that
# dead directory on $path.
unset _NVM_DEFAULT_BIN
if [[ -d "$NVM_DIR/versions/node" ]]; then
  _nvm_ver="$(<"$NVM_DIR/alias/default" 2>/dev/null)"
  while [[ -n "$_nvm_ver" && -f "$NVM_DIR/alias/$_nvm_ver" ]]; do
    _nvm_ver="$(<"$NVM_DIR/alias/$_nvm_ver")"
  done
  _nvm_ver="${_nvm_ver#v}"
  # Floating targets name no version at all — resolve them to the newest install
  [[ "$_nvm_ver" == (node|stable|unstable|\*) ]] && _nvm_ver=''
  # (/) dirs only, (N) empty if no match, (n) numeric sort so [-1] is highest
  _nvm_bins=("$NVM_DIR"/versions/node/v${_nvm_ver}*/bin(/Nn))
  if (( $#_nvm_bins )); then
    export _NVM_DEFAULT_BIN="$_nvm_bins[-1]"
    export PATH="$_NVM_DEFAULT_BIN:$PATH"
  fi
  unset _nvm_ver _nvm_bins
fi

export SOPS_AGE_KEY_FILE="${XDG_CONFIG_HOME}/sops/age/keys.txt"

export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
export NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"
export DOCKER_CONFIG="$XDG_CONFIG_HOME/docker"
export LESSHISTFILE="$XDG_STATE_HOME/less/history"

export ZSH_COMPDUMP="$XDG_CACHE_HOME/zsh/zcompdump"

# Ubuntu's /etc/zsh/zshrc runs a bare `compinit` before $ZDOTDIR/.zshrc. It is
# redundant (.zshrc runs its own with -u/-C) and it is a hang risk: with no -u
# it stops on "Ignore insecure directories and continue [y]/[n]?" and waits for
# input, so a new terminal blocks forever if anything on fpath is group- or
# world-writable. Read before /etc/zsh/zshrc, so setting it here suppresses it.
skip_global_compinit=1

# Ensure state dirs exist (otherwise zsh history etc. fail silently)
mkdir -p "$XDG_STATE_HOME/zsh" "$XDG_STATE_HOME/less" "$XDG_CACHE_HOME/zsh"

# ----------------------------------------------------------------------------
# EDITOR & LOCALE
# ----------------------------------------------------------------------------
export EDITOR='nvim'
export VISUAL='nvim'
export LANG=en_US.UTF-8

# ----------------------------------------------------------------------------
# HOMEBREW
# Apple Silicon Mac · Intel Mac · Linuxbrew — first existing path wins.
# Cache shellenv output so the Ruby subprocess (~190ms) only runs when brew
# itself changes (the binary's mtime advances on every brew upgrade).
# ----------------------------------------------------------------------------
export HOMEBREW_NO_ENV_HINTS=1

_brew_cache="$XDG_CACHE_HOME/brew_shellenv.zsh"
for brew_path in \
    /opt/homebrew/bin/brew \
    /usr/local/bin/brew \
    /home/linuxbrew/.linuxbrew/bin/brew; do
  if [[ -x "$brew_path" ]]; then
    if [[ ! -f "$_brew_cache" || "$brew_path" -nt "$_brew_cache" ]]; then
      "$brew_path" shellenv >| "$_brew_cache"
    fi
    source "$_brew_cache"
    break
  fi
done
unset _brew_cache brew_path

# ----------------------------------------------------------------------------
# JETBRAINS TOOLBOX SHELL SCRIPTS
# Adds whichever Toolbox-managed CLI launchers exist to PATH. Toolbox writes one
# script per installed product, so the set is whatever is installed and nothing
# more — this machine has clion, datagrip, goland, pycharm, rustrover and
# webstorm, and notably no `idea`, which an earlier version of this comment
# promised. Do not assume a particular launcher is on PATH because this ran.
# ----------------------------------------------------------------------------
for tbx_scripts in \
    "$HOME/Library/Application Support/JetBrains/Toolbox/scripts" \
    "$HOME/.local/share/JetBrains/Toolbox/scripts"; do
  [[ -d "$tbx_scripts" ]] && export PATH="$PATH:$tbx_scripts"
done
unset tbx_scripts
