#!/usr/bin/env bats

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
YAZI_DIR="$REPO_ROOT/yazi/.config/yazi"

# yazi doesn't expose a "config check" CLI mode (it silently starts with
# bad config), so functional testing collapses to: do the TOML files
# parse? Combined with daily use, that's the realistic failure mode.

@test "yazi: all TOML config files parse as valid TOML" {
  command -v python3 >/dev/null || skip "python3 not installed (need tomllib)"
  for f in yazi.toml keymap.toml theme.toml package.toml; do
    python3 -c "import tomllib,sys; tomllib.load(open('$YAZI_DIR/$f','rb'))" \
      || { echo "TOML parse error in: $f"; return 1; }
  done
}

@test "yazi: declared plugins are actually installed by bootstrap" {
  # package.toml pinned four plugins and nothing installed any of them, so
  # yazi.toml's prepend_fetchers pointed at a `git` plugin that was not on disk.
  grep -q 'ya pkg install' "$REPO_ROOT/bootstrap/install-tools.sh"
}

@test "yazi: no two plugins share a content hash" {
  # An offline proxy for "this source does not exist". `ya pkg install` prints
  # "Deploying package ... Done!" for a path that is absent upstream and writes
  # nothing, so the manifest cannot be trusted to describe what is installable.
  # What it cannot hide is two different plugins resolving to one hash: that is
  # how syntax-highlight and starship were caught both pointing at paths absent
  # from yazi-rs/plugins while reporting success.
  run python3 - <<PY
import collections, tomllib
with open("$YAZI_DIR/package.toml", "rb") as f:
    pkg = tomllib.load(f)
deps = pkg.get("plugin", {}).get("deps", [])
by_hash = collections.defaultdict(list)
for d in deps:
    by_hash[d.get("hash")].append(d.get("use"))
dupes = {h: u for h, u in by_hash.items() if len(u) > 1}
assert not dupes, f"plugins share a hash, so at least one source is missing: {dupes}"
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "yazi: package.toml plugins are pinned to specific revisions (reproducible installs)" {
  # Each [[plugin.deps]] entry should have a rev and a hash — catches
  # someone adding a plugin without pinning, which would break reproducibility.
  command -v python3 >/dev/null || skip "python3 not installed"
  python3 - <<EOF || return 1
import tomllib
with open("$YAZI_DIR/package.toml", "rb") as f:
    pkg = tomllib.load(f)
deps = pkg.get("plugin", {}).get("deps", [])
assert deps, "no plugin.deps entries"
for d in deps:
    assert "use" in d, f"missing 'use' in {d}"
    assert "rev" in d, f"missing 'rev' in {d.get('use')}"
    assert "hash" in d, f"missing 'hash' in {d.get('use')}"
EOF
}
