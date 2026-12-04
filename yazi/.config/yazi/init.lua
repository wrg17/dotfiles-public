-- yazi plugin activation.
--
-- Declaring a plugin in package.toml only installs it. Anything that draws UI
-- has to be wired up here, and this file did not exist — so full-border and
-- starship were pinned in the manifest and did nothing on every machine, even
-- before the manifest turned out to be pointing starship at the wrong repo.
--
-- `git` is deliberately absent. It is a fetcher, not a UI plugin, and is wired
-- through yazi.toml's [plugin] prepend_fetchers instead.

-- Rounded border around the panes. ROUNDED is the plugin's own default, passed
-- explicitly so the choice is visible here rather than inherited silently.
require("full-border"):setup({
	type = ui.Border.ROUNDED,
})

-- Starship prompt in yazi's header. Uses the same starship.toml this repo
-- stows for the shell, so the two prompts stay in step.
require("starship"):setup()
