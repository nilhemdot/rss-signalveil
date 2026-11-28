#!/usr/bin/env bash
# Link this repo's pipeline files into place. Safe to re-run.
set -euo pipefail
repo=$(cd "$(dirname "$0")" && pwd)
units=$HOME/.config/systemd/user

link() {  # link <repo file> <target>; a differing regular file is kept as <target>.pre-install.<time>
  local src=$repo/$1 dst=$2
  mkdir -p "$(dirname "$dst")"
  if [ -e "$dst" ] && [ ! -L "$dst" ] && ! cmp -s "$src" "$dst"; then
    mv "$dst" "$dst.pre-install.$(date +%Y%m%d%H%M%S)"; echo "backed up $dst"
  fi
  ln -sfn "$src" "$dst"; echo "linked $dst"
}
seed() {  # seed <example> <target>: create a private env file from the example only if missing
  [ -e "$2" ] && return 0
  mkdir -p "$(dirname "$2")"; (umask 077; cp "$repo/$1" "$2"); echo "created $2 from $1: fill in the blank values"
}

link bin/feed-digest.sh          "$HOME/bin/feed-digest.sh"
link systemd/feed-digest.service "$units/feed-digest.service"
link systemd/feed-digest.timer   "$units/feed-digest.timer"
link miniflux/compose.yaml       "$HOME/miniflux/compose.yaml"   # compose reads .env from ~/miniflux, next to the link
seed feeds.env.example     "$HOME/.config/feeds.env"
seed miniflux/env.example  "$HOME/miniflux/.env"

systemctl --user daemon-reload
systemctl --user enable --now feed-digest.timer
