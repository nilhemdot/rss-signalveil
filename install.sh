#!/usr/bin/env bash
# Link this repo's pipeline files into place. Safe to re-run.
set -euo pipefail
repo=$(cd "$(dirname "$0")" && pwd)
units=$HOME/.config/systemd/user

link() {  # link <repo file> <target>; a differing regular file is kept as <target>.pre-install.<time>
  local src=$repo/$1 dst=$2
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ]; then
    [ "$(readlink -f "$dst")" = "$(readlink -f "$src")" ] || echo "relinking $dst (was -> $(readlink "$dst"))"
  elif [ -e "$dst" ] && ! cmp -s "$src" "$dst"; then
    mv "$dst" "$dst.pre-install.$(date +%Y%m%d%H%M%S)"; echo "backed up $dst"
  fi
  ln -sfn "$src" "$dst"; echo "linked $dst"
}
seed() {  # seed <example> <target>: create a private env file from the example only if missing
  if [ -L "$2" ] && [ ! -e "$2" ]; then echo "warning: $2 is a dangling link; left alone" >&2; return 0; fi
  [ -e "$2" ] && return 0
  mkdir -p "$(dirname "$2")"; (umask 077; cp "$repo/$1" "$2"); echo "created $2 from $1: fill in the blank values"
}

for f in bin/feed-digest.sh bin/video-scripts.sh bin/miniflux-mcp-run systemd/feed-digest.service systemd/feed-digest.timer miniflux/compose.yaml \
         feeds.env.example miniflux/env.example; do  # check all first: a partial checkout must not move live files aside
  [ -f "$repo/$f" ] || { echo "missing $repo/$f; is the checkout on the right branch?" >&2; exit 1; }
done

link bin/feed-digest.sh          "$HOME/bin/feed-digest.sh"
link bin/video-scripts.sh        "$HOME/bin/video-scripts.sh"   # run by hand; no timer
link bin/miniflux-mcp-run        "$HOME/bin/miniflux-mcp-run"   # Claude Code's miniflux MCP server entry runs this path
link systemd/feed-digest.service "$units/feed-digest.service"
link systemd/feed-digest.timer   "$units/feed-digest.timer"
link miniflux/compose.yaml       "$HOME/miniflux/compose.yaml"   # compose reads .env from ~/miniflux, next to the link
seed feeds.env.example     "$HOME/.config/feeds.env"
seed miniflux/env.example  "$HOME/miniflux/.env"

systemctl --user daemon-reload
systemctl --user enable --now feed-digest.timer
