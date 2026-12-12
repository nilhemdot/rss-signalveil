#!/usr/bin/env bash
# Runs feed-digest.sh twice against a throwaway HOME with fake curl and claude; no real Miniflux or Claude call.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
h=$(mktemp -d); trap 'rm -rf "$h"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
mkdir -p "$h/fakebin" "$h/.config" "$h/vault"
printf 'MINIFLUX_URL=http://miniflux.test\nMINIFLUX_API_KEY=k\nVAULT=%s/vault\n' "$h" > "$h/.config/feeds.env"
cat > "$h/fakebin/curl" <<F
#!/bin/sh
case " \$* " in *" -X PUT "*) echo "\$*" >> "$h/put.log" ;; *) cat "$h/unread.json" ;; esac
F
printf '#!/bin/sh\ncat >/dev/null; echo "### Top picks"\n' > "$h/claude"; chmod +x "$h/fakebin/curl" "$h/claude"
entries() { jq -n '{entries: [$ARGS.positional[] | tonumber | {id: ., feed: {title: "F"}, title: "t\(.)", url: "https://e.test/\(.)", content: "<p>c\(.)</p>"}]}' --args "$@" > "$h/unread.json"; }
run() { HOME=$h PATH="$h/fakebin:$PATH" CLAUDE=$h/claude "$repo/bin/feed-digest.sh" > "$h/out" 2>&1 || { cat "$h/out"; fail "run failed"; }; }
ef=$h/.local/state/signalveil/entries/$(date +%F).json

entries 1 2; run
[ "$(jq -c 'map(.id)' "$ef")" = '[1,2]' ] || fail "first run: $(cat "$ef")"
[ "$(stat -c %a "$ef")" = 600 ] || fail "entries file not mode 600"
grep -q '"entry_ids":\[1,2\]' "$h/put.log" || fail "first run did not mark 1,2 read"

# second run the same day adds to the morning's entries; the overlapping id is kept once
entries 2 3; run
[ "$(jq -c 'map(.id)' "$ef")" = '[1,2,3]' ] || fail "second run did not merge: $(cat "$ef")"
[ "$(stat -c %a "$ef")" = 600 ] || fail "entries file not mode 600 after merge"
[ "$(jq -r '.[] | select(.id == 3) | .excerpt' "$ef")" = ' c3 ' ] || fail "excerpt not kept"
[ "$(grep -c ' run (2 entries)' "$h/vault/Feeds/$(date +%F).md")" = 2 ] || fail "vault digest not appended twice"

# SV_STATE_DIR moves the state; a corrupt entries file stops the run before anything is marked read
s=$h/state; mkdir -p "$s/entries"; echo 'not json' > "$s/entries/$(date +%F).json"; : > "$h/put.log"
SV_STATE_DIR=$s HOME=$h PATH="$h/fakebin:$PATH" CLAUDE=$h/claude "$repo/bin/feed-digest.sh" > "$h/out" 2>&1 && fail "corrupt state should fail"
[ -s "$h/put.log" ] && fail "entries marked read despite failed merge"
[ "$(grep -c ' run (' "$h/vault/Feeds/$(date +%F).md")" = 2 ] || fail "failed merge still appended a digest to the vault"
grep -q 'not json' "$s/entries/$(date +%F).json" || fail "corrupt file was overwritten"
ls -A "$s/entries" | grep -q merge && fail "temp file left behind"
echo "feed_digest_test: ok"
