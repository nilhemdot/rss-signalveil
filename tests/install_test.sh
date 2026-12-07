#!/usr/bin/env bash
# Runs install.sh against a throwaway HOME with a fake systemctl; no real files are touched.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
h=$(mktemp -d); r2= h2= h3=; trap 'rm -rf "$h" ${r2:+"$r2"} ${h2:+"$h2"} ${h3:+"$h3"}' EXIT
mkdir -p "$h/fakebin" "$h/bin" "$h/miniflux"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/systemctl.log"\n' "$h" > "$h/fakebin/systemctl"; chmod +x "$h/fakebin/systemctl"
fail() { echo "FAIL: $*"; exit 1; }
run() { HOME=$h PATH="$h/fakebin:$PATH" "$repo/install.sh" > "$h/out" 2>&1 || { cat "$h/out" >&2; return 1; }; }

# a pre-existing, different script must be backed up, not lost
echo 'old local edit' > "$h/bin/feed-digest.sh"
run
for p in bin/feed-digest.sh bin/video-scripts.sh bin/miniflux-mcp-run .config/systemd/user/feed-digest.service .config/systemd/user/feed-digest.timer miniflux/compose.yaml; do
  [ -L "$h/$p" ] || fail "$p is not a symlink"
  [ -e "$h/$p" ] || fail "$p symlink is dangling"
done
[ "$(readlink "$h/bin/feed-digest.sh")" = "$repo/bin/feed-digest.sh" ] || fail "script link target"
ls "$h"/bin/feed-digest.sh.pre-install.* >/dev/null 2>&1 || fail "differing file was not backed up"
grep -q 'old local edit' "$h"/bin/feed-digest.sh.pre-install.* || fail "backup content lost"

# missing env files are created from the examples, private
for e in .config/feeds.env miniflux/.env; do
  [ -f "$h/$e" ] || fail "$e not created"
  [ "$(stat -c %a "$h/$e")" = 600 ] || fail "$e not mode 600"
done
grep -q 'enable --now feed-digest.timer' "$h/systemctl.log" || fail "timer not enabled"

# re-run: idempotent, keeps existing env content, makes no new backups
echo 'MINIFLUX_API_KEY=keep-me' > "$h/.config/feeds.env"
n=$(ls "$h"/bin/feed-digest.sh.pre-install.* | wc -l)
run
echo 'PG_PASSWORD=keep-me-too' > "$h/miniflux/.env"
run
grep -q keep-me "$h/.config/feeds.env" || fail "existing feeds.env overwritten"
grep -q keep-me-too "$h/miniflux/.env" || fail "existing miniflux/.env overwritten"
[ "$(ls "$h"/bin/feed-digest.sh.pre-install.* | wc -l)" = "$n" ] || fail "re-run made extra backups"
[ -L "$h/bin/feed-digest.sh" ] || fail "re-run broke the link"

# an identical regular file is replaced without a backup
rm "$h/miniflux/compose.yaml"; cp "$repo/miniflux/compose.yaml" "$h/miniflux/compose.yaml"
run
ls "$h"/miniflux/compose.yaml.pre-install.* >/dev/null 2>&1 && fail "identical file was backed up"
[ -L "$h/miniflux/compose.yaml" ] || fail "identical file not replaced by link"
# a link pointing elsewhere is replaced, and its old target is reported
echo theirs > "$h/elsewhere.sh"; ln -sfn "$h/elsewhere.sh" "$h/bin/feed-digest.sh"
run
grep -q "was -> $h/elsewhere.sh" "$h/out" || fail "old link target not reported"
[ "$(cat "$h/elsewhere.sh")" = theirs ] || fail "old link target modified"

# a relative link to the same repo file is not reported as a relink
ln -sfn "$(realpath --relative-to="$h/bin" "$repo/bin/feed-digest.sh")" "$h/bin/feed-digest.sh"
run
grep -q relinking "$h/out" && fail "same-file relative link reported as relink"

# a dangling env link is left alone: nothing written through it, install still completes
rm "$h/.config/feeds.env"; ln -s "$h/nowhere/feeds.env" "$h/.config/feeds.env"; : > "$h/systemctl.log"
run || fail "install failed on dangling env link: $(cat "$h/out")"
[ -L "$h/.config/feeds.env" ] || fail "dangling env link replaced"
[ -e "$h/nowhere/feeds.env" ] && fail "wrote through dangling env link"
grep -q 'enable --now feed-digest.timer' "$h/systemctl.log" || fail "install stopped early"

# a repo missing one of its files aborts before touching anything (fresh HOME, no pre-made dirs)
r2=$(mktemp -d); cp -r "$repo/." "$r2/"; rm "$r2/systemd/feed-digest.timer"
h2=$(mktemp -d); mkdir -p "$h2/fakebin" "$h2/bin"; cp "$h/fakebin/systemctl" "$h2/fakebin/"; echo mine > "$h2/bin/feed-digest.sh"
if HOME=$h2 PATH="$h2/fakebin:$PATH" "$r2/install.sh" >/dev/null 2>&1; then fail "install succeeded with a missing repo file"; fi
[ "$(cat "$h2/bin/feed-digest.sh")" = mine ] && [ ! -L "$h2/bin/feed-digest.sh" ] || fail "user file touched despite missing repo file"
# and a complete repo on a fresh HOME creates every parent dir itself
h3=$(mktemp -d); mkdir "$h3/fakebin"; cp "$h/fakebin/systemctl" "$h3/fakebin/"
HOME=$h3 PATH="$h3/fakebin:$PATH" "$repo/install.sh" >/dev/null || fail "fresh HOME install failed"
[ -L "$h3/miniflux/compose.yaml" ] && [ -L "$h3/bin/feed-digest.sh" ] || fail "fresh HOME dirs not created"

# the MCP wrapper passes only the Miniflux settings to the server, and fails clearly without its inputs
{ HOME=$h3 "$h3/bin/miniflux-mcp-run" 2>&1 || true; } | grep -q "not installed" || fail "wrapper: missing binary not reported"
mkdir -p "$h3/.local/bin"; printf '#!/bin/sh\nenv\n' > "$h3/.local/bin/miniflux-mcp"; chmod +x "$h3/.local/bin/miniflux-mcp"
printf 'MINIFLUX_URL=http://x\nMINIFLUX_API_KEY=k1\nVAULT=/v\n' > "$h3/.config/feeds.env"
env_out=$(HOME=$h3 "$h3/bin/miniflux-mcp-run")
grep -qx 'MINIFLUX_URL=http://x' <<<"$env_out" && grep -qx 'MINIFLUX_API_KEY=k1' <<<"$env_out" || fail "wrapper: settings not passed"
grep -q '^VAULT=' <<<"$env_out" && fail "wrapper: leaked other feeds.env vars"
echo "PASS install_test"
