local wezterm = require("wezterm")

-- ============================================================================
-- CLICKABLE PATHS AND BARE DOMAINS
-- ============================================================================
-- `wezterm.default_hyperlink_rules()` is five rules and every one of them wants
-- a scheme or an `@`: parenthesised, bracketed and angled `\w+://...`, bare
-- `\w+://...`, and an email. So neither a `src/main.rs:42` from a compiler or a
-- test runner, nor a bare `google.com`, was ever a link. Neither was a tmux
-- problem, and no amount of tmux config fixed either one.
--
-- The defaults stay first because rule order is precedence: `https://h:443/x`
-- has to match as a URL before the rules below get a look at it.
local hyperlink_rules = wezterm.default_hyperlink_rules()

-- Three rules appended, in this order. What distinguishes a path or a host from
-- prose differs by shape, and each shape needs its own anchor:
--
--  A. A path containing a `/`, absolute or relative — `/etc/zsh/.zshenv:114`,
--     `src/main.rs:42`, `nvim/.config/nvim/init.lua:42`. The separator is proof
--     enough on its own, so no extension is required.
--
--     Absolute and relative are one rule and not two on purpose. As two, the
--     absolute rule has to come first, and `(/...)` then matches mid-string:
--     given `test/run.sh:12` it claims `/run.sh:12` and truncates every
--     relative path to its last segment. Splicing the two shapes into one
--     alternation makes the regex crate's leftmost-first matching do the right
--     thing instead — at offset 0 of `test/run.sh:12` the absolute branch fails
--     and the relative branch takes the whole thing, while `/etc/...` matches
--     the absolute branch at offset 0 and never reaches the relative one.
--     There is no lookbehind in this engine, so anchoring the `/` is not an
--     option.
--  B. Bare domain, optionally with a port and a path.
--  C. Bare filename — nothing structural left to go on, so this one does insist
--     on a `.ext` starting with a letter. That is what keeps `17:46:53.763` and
--     `3.10.0.90010` out. The cost is that a bare `Makefile:12` is not a link;
--     with no slash and no extension it is indistinguishable from prose.
--
-- A and C accept a trailing `:column` as rustc and tsc print it.
table.insert(hyperlink_rules, {
	regex = [[((?:/(?:[-\w.~]+/)*|(?:[-\w.~]+/)+)[-\w.~]+:\d+(?::\d+)?)]],
	format = "file-line://$1",
})
-- Rule B. Position is load-bearing: ahead of C so `google.com:443` reads as a
-- host and port rather than a file named `google.com` on line 443, and behind
-- A so a real path like `/var/www/example.com/index.html:5` stays a path.
--
-- The TLD list is explicit because the alternative — any `\.[a-z]+` — would
-- turn every bare filename into a web address. It deliberately omits the TLDs
-- that collide with file extensions this repo is full of: .sh, .rs, .io, .py,
-- .go, .ts, .md and .lua are all real TLDs and all far likelier to be a file
-- here. Add one if you ever need it more as a domain than as a suffix.
table.insert(hyperlink_rules, {
	regex = [[\b[\w-]+(?:\.[\w-]+)*\.(?:com|org|net|edu|gov|mil|int|info|biz|dev|app|ai|xyz|tv|cc|uk|de|fr|jp)\b(?::\d+)?(?:/\S*)?]],
	format = "https://$0",
})

table.insert(hyperlink_rules, {
	regex = [[\b([-\w.~]+\.[A-Za-z][-\w]*:\d+(?::\d+)?)]],
	format = "file-line://$1",
})

-- Set from wezterm.lua.local at the bottom of this file; read at click time.
local jetbrains_ide = nil

-- JetBrains Toolbox installs one launcher script per product, and this machine
-- has no `idea` — generic IntelliJ was never installed, whatever the comment in
-- zsh/.zshenv claims — so there is no single launcher to default to. Route by
-- extension and fall through to whatever is actually present.
local ide_by_ext = {
	c = "clion",
	cc = "clion",
	cpp = "clion",
	cxx = "clion",
	h = "clion",
	hpp = "clion",
	cmake = "clion",
	go = "goland",
	py = "pycharm",
	pyi = "pycharm",
	rs = "rustrover",
	js = "webstorm",
	cjs = "webstorm",
	mjs = "webstorm",
	jsx = "webstorm",
	ts = "webstorm",
	tsx = "webstorm",
	vue = "webstorm",
	sql = "datagrip",
}

-- Everything else — .lua, .sh, .md, essentially all of this repo — has no
-- natural product. Take the first installed launcher in this order.
local ide_fallback = { "clion", "rustrover", "pycharm", "goland", "webstorm", "datagrip" }

-- A GUI-launched WezTerm never sources zsh/.zshenv, so the Toolbox scripts
-- directory that puts `clion` and friends on PATH is absent from this process's
-- environment entirely — `background_child_process({"clion", ...})` would just
-- fail to spawn. Resolve launchers by absolute path instead.
local function toolbox_launcher(name)
	if not name then
		return nil
	end
	local home = os.getenv("HOME") or ""
	for _, dir in ipairs({
		home .. "/Library/Application Support/JetBrains/Toolbox/scripts",
		home .. "/.local/share/JetBrains/Toolbox/scripts",
	}) do
		local path = dir .. "/" .. name
		local handle = io.open(path, "r")
		if handle then
			handle:close()
			return path
		end
	end
	return nil
end

-- Relative references need a base directory, and inside tmux WezTerm has no
-- usable one: the cwd it reports comes from OSC 7, which tmux consumes to
-- maintain `pane_current_path` and never forwards. Ask tmux for the active
-- pane's path first, and keep the pane answer for the no-tmux case.
local function base_dir(pane)
	local called, ok, stdout = pcall(wezterm.run_child_process, {
		"tmux",
		"display-message",
		"-p",
		"#{pane_current_path}",
	})
	if called and ok and stdout then
		local dir = stdout:gsub("%s+$", "")
		if dir ~= "" then
			return dir
		end
	end
	local cwd = pane and pane:get_current_working_dir()
	if not cwd then
		return nil
	end
	-- 20240127 onward this is a Url object; older builds return a plain
	-- `file://host/path` string.
	if type(cwd) == "userdata" then
		return cwd.file_path
	end
	return (tostring(cwd):gsub("^file://[^/]*", ""))
end

wezterm.on("open-uri", function(window, pane, uri)
	local target = uri:match("^file%-line://(.+)$")
	if not target then
		return -- not ours: let WezTerm open http, mailto and the rest
	end

	-- A trailing `:line`, or `:line:column` as rustc and tsc print it.
	local path, line = target:match("^(.-):(%d+):%d+$")
	if not path then
		path, line = target:match("^(.-):(%d+)$")
	end
	if not path then
		return false
	end

	path = path:gsub("^~", os.getenv("HOME") or "~")
	if not path:match("^/") then
		local dir = base_dir(pane)
		if not dir then
			return false
		end
		path = dir .. "/" .. path
	end

	local handle = io.open(path, "r")
	if not handle then
		-- The relative rule is deliberately loose, so a click on anything that
		-- merely looks like `name.ext:1` lands here. Say so, rather than
		-- appearing to do nothing at all.
		window:toast_notification("WezTerm", "No such file: " .. path, nil, 4000)
		return false
	end
	handle:close()

	local ext = (path:match("%.([%w_]+)$") or ""):lower()
	local launcher = toolbox_launcher(jetbrains_ide) or toolbox_launcher(ide_by_ext[ext])
	if not launcher then
		for _, name in ipairs(ide_fallback) do
			launcher = toolbox_launcher(name)
			if launcher then
				break
			end
		end
	end
	if not launcher then
		window:toast_notification("WezTerm", "No JetBrains Toolbox launcher installed", nil, 4000)
		return false
	end

	wezterm.background_child_process({ launcher, "--line", line, path })
	return false
end)

-- ============================================================================
-- OPENING A LINK WHILE TMUX OWNS THE MOUSE
-- ============================================================================
-- Matching a link is only half of it. tmux runs with `mouse on`, so it consumes
-- every unmodified click, and WezTerm's default link binding —
-- `CompleteSelectionOrOpenLinkAtMouseCursor` on an unmodified Left-Up — never
-- fires inside tmux at all.
--
-- SHIFT is WezTerm's `bypass_mouse_reporting_modifiers`, so SHIFT+click does
-- reach WezTerm. But it lands on the SHIFT bindings, where Left-Down is
-- `ExtendSelectionToMouseCursor` and Left-Up opens a link only when the
-- resulting selection comes back empty — so whether it works depends on
-- selection state. SHIFT is left alone here because SHIFT+drag is still the way
-- to select text across tmux pane borders.
--
-- CTRL+click is unbound by default and carries no such condition.
-- `mouse_reporting = true` is the part that matters: without it the binding is
-- ignored while an application has mouse reporting on, which is precisely the
-- situation it exists for.
--
-- Observed in practice: CTRL+double-click opens the link every time, while a
-- single CTRL+click is less reliable. `OpenLinkAtMouseCursor` acts on whatever
-- WezTerm currently has highlighted, and that highlight is refreshed from mouse
-- motion — so a click that arrives before the hover has registered finds
-- nothing to open. Hovering first, then clicking, is the single-click path.
-- `wezterm show-keys` prints only the default mouse table and never custom
-- mouse_bindings, so none of this is observable from the CLI.
local mouse_bindings = {
	{
		event = { Up = { streak = 1, button = "Left" } },
		mods = "CTRL",
		action = wezterm.action.OpenLinkAtMouseCursor,
		mouse_reporting = true,
	},
	-- The matching Down has to be swallowed too, or it still reaches tmux and
	-- moves the cursor or starts a tmux selection under the click.
	{
		event = { Down = { streak = 1, button = "Left" } },
		mods = "CTRL",
		action = wezterm.action.Nop,
		mouse_reporting = true,
	},
}

local config = {
	hyperlink_rules = hyperlink_rules,
	mouse_bindings = mouse_bindings,

	-- Prepend Homebrew paths so tmux is found when WezTerm is launched as a GUI app
	-- (macOS GUI apps inherit a minimal PATH that excludes /usr/local/bin and /opt/homebrew/bin)
	set_environment_variables = {
		PATH = "/opt/homebrew/bin:/usr/local/bin:" .. (os.getenv("PATH") or ""),
	},
	default_prog = { "tmux", "new-session", "-A", "-s", "main" },
	-- Font
	-- font_with_fallback, not font: a single missing family is a hard "unable to
	-- load fonts" error at startup, and nothing in this repo installed FiraCode
	-- until bootstrap/install-tools.sh did -- apt-pkgs declares no font package
	-- and the Brewfile no cask, so every machine had it by hand or not at all.
	--
	-- Nerd Font variants first, for the glyphs the starship prompt draws with,
	-- then plain Fira Code (ligatures but no glyphs).
	--
	-- No platform default is listed after them on purpose. WezTerm already
	-- falls back through fontconfig, and it picks better than a hardcoded name
	-- does: on a machine with no FiraCode it found JetBrains Mono, which has
	-- ligatures. Naming "DejaVu Sans Mono" as the Linux default displaced that
	-- and silently lost them — test/wezterm.bats caught it shaping `==` to a
	-- plain glyph. Let fontconfig choose; it knows what is installed.
	font = wezterm.font_with_fallback({
		{ family = "FiraCode Nerd Font Mono", weight = "Regular" },
		{ family = "FiraCode Nerd Font", weight = "Regular" },
		{ family = "Fira Code", weight = "Regular" },
	}),
	font_size = 12.0,

	-- Rendering (front_end omitted — let WezTerm default to WebGpu/Metal/Vulkan)
	enable_wayland = false, -- more stable on Plasma/X11
	line_height = 1.1,
	cell_width = 1.0,

	-- Cursor
	default_cursor_style = "BlinkingBar",
	cursor_blink_rate = 500,

	-- Colors / theme
	color_scheme = "Dracula (Official)",
	window_background_opacity = 1.0,

	-- UI
	hide_tab_bar_if_only_one_tab = true,
	use_fancy_tab_bar = false,
	window_decorations = "TITLE | RESIZE",
	scrollback_lines = 10000,

	-- Behavior
	adjust_window_size_when_changing_font_size = false,
	check_for_updates = false,

	-- Keybindings (using WezTerm defaults)
	disable_default_key_bindings = false,

	harfbuzz_features = { "calt=1", "clig=1", "liga=2" },
}

-- Per-machine overrides: drop ~/.config/wezterm/wezterm.lua.local returning a
-- table to override any of the above (e.g. {front_end = "OpenGL"} on a machine
-- where WebGpu glitches). File is gitignored via the repo's *.local pattern.
--
-- `jetbrains_ide` is also accepted here — {jetbrains_ide = "clion"} pins every
-- file:line click to one product instead of routing by extension.
local ok, local_config = pcall(dofile, os.getenv("HOME") .. "/.config/wezterm/wezterm.lua.local")
if ok and type(local_config) == "table" then
	-- Ours, not WezTerm's, so it comes out before the merge. WezTerm ignores
	-- keys it does not know rather than erroring on them (checked on
	-- 20240203), so this is hygiene against a future version that does warn,
	-- not a correctness fix.
	jetbrains_ide = local_config.jetbrains_ide
	local_config.jetbrains_ide = nil
	for k, v in pairs(local_config) do
		config[k] = v
	end
end

return config
