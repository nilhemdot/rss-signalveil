#!/usr/bin/env bash
# Runs install.sh against a throwaway HOME with a fake systemctl; no real files are touched.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
h=$(mktemp -d); trap 'rm -rf "$h"' EXIT
mkdir -p "$h/fakebin" "$h/bin" "$h/miniflux"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/systemctl.log"\n' "$h" > "$h/fakebin/systemctl"; chmod +x "$h/fakebin/systemctl"
fail() { echo "FAIL: $*"; exit 1; }
run() { HOME=$h PATH="$h/fakebin:$PATH" "$repo/install.sh" >/dev/null; }

# a pre-existing, different script must be backed up, not lost
echo 'old local edit' > "$h/bin/feed-digest.sh"
run
for p in bin/feed-digest.sh .config/systemd/user/feed-digest.service .config/systemd/user/feed-digest.timer miniflux/compose.yaml; do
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
grep -q keep-me "$h/.config/feeds.env" || fail "existing feeds.env overwritten"
[ "$(ls "$h"/bin/feed-digest.sh.pre-install.* | wc -l)" = "$n" ] || fail "re-run made extra backups"
[ -L "$h/bin/feed-digest.sh" ] || fail "re-run broke the link"

# an identical regular file is replaced without a backup
rm "$h/miniflux/compose.yaml"; cp "$repo/miniflux/compose.yaml" "$h/miniflux/compose.yaml"
run
ls "$h"/miniflux/compose.yaml.pre-install.* >/dev/null 2>&1 && fail "identical file was backed up"
[ -L "$h/miniflux/compose.yaml" ] || fail "identical file not replaced by link"
echo "PASS install_test"
