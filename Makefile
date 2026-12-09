## Everything this repo can do to a machine.
#
# Symlink the configs, fetch the binaries they expect, run the tests. No target
# here needs sudo or writes outside $HOME. The platform bootstrap that sets up
# a whole machine is host-specific and lives in a separate private repo.

.PHONY: prereqs stow unstow tools test

PACKAGES = nvim sheldon starship tmux wezterm yazi zsh

# Stowed separately, with --no-folding, and that is load-bearing. Claude Code
# writes credentials, session transcripts and history into ~/.claude. If that
# directory does not exist yet, stow's tree folding would satisfy the package by
# symlinking ~/.claude straight at this worktree -- putting all of it under
# version control, in a repo that gets pushed. --no-folding creates real
# directories and symlinks only the leaf files, so nothing but the skill is
# ever linked.
UNFOLDED_PACKAGES = claude

# Install zsh, tmux, stow, git and curl -- the only things these configs cannot
# bootstrap without. The one target here that needs sudo, for the package
# install itself; it adds no repositories and changes no system settings.
prereqs:
	./bootstrap/prereqs.sh

# Symlink every package into $HOME. Fully reversible with `make unstow`.
stow:
	stow $(PACKAGES)
	stow --no-folding $(UNFOLDED_PACKAGES)

unstow:
	stow -D $(PACKAGES) $(UNFOLDED_PACKAGES)

# Fetch the CLI tools the configs expect (nvim, yazi, starship, sheldon,
# zoxide, direnv, bat, fd, eza, tpm, nvm, rustup) as prebuilt binaries under
# ~/.local. No package manager, nothing outside $HOME, no sudo.
#
# zsh, tmux, stow, git and curl are NOT handled here -- they have to come from
# the OS package manager, because they must be findable before the shell
# environment loads. See the README.
tools:
	./bootstrap/install-tools.sh

test:
	@command -v bats       >/dev/null || { echo "bats not found - brew install bats-core"; exit 1; }
	@command -v actionlint >/dev/null || { echo "actionlint not found - brew install actionlint"; exit 1; }
	bash test/run.sh $(wildcard test/*.bats)
	actionlint
