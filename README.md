# rss-signalveil

A daily Miniflux digest: `feed-digest.timer` runs `feed-digest.sh` at 06:30. The script summarizes unread entries with `claude -p`, appends the summary to `$VAULT/Feeds/<date>.md`, then marks those entries read.

## Install / rebuild

1. Run `./install.sh`. It links the script, the systemd user units and `compose.yaml` into `~/bin`, `~/.config/systemd/user` and `~/miniflux`, and enables the timer. A differing file it would replace is kept as `*.pre-install.<time>`.
2. Fill in the blank values in `~/.config/feeds.env` and `~/miniflux/.env`, both mode 600. On first run, install.sh creates them from `feeds.env.example` and `miniflux/env.example`.
3. Start Miniflux with `docker compose -f ~/miniflux/compose.yaml up -d`.

Video scripts (run by hand, no timer): `~/bin/video-scripts.sh [YYYY-MM-DD]` reads that day's entries from `~/.local/state/signalveil/entries/<date>.json`, which `feed-digest.sh` writes. It checks search demand with vidIQ and writes 2-3 short scripts to `$VAULT/VideoQueue/pending/`. It publishes nothing.

The links point into this checkout, so keep it on a branch that contains these files. To pause the digest, run `systemctl --user stop feed-digest.timer`, not `disable`. That pause lasts only until the next login or reboot, because the timer stays enabled. systemd treats the linked units as `systemctl link`ed, so `disable` can also delete their links in `~/.config/systemd/user`. If that happens, re-run `./install.sh`.

## Tests

`tests/install_test.sh` runs install.sh against a temporary HOME. `tests/feed_digest_test.sh` and `tests/video_scripts_test.sh` run the two scripts with a fake `curl` and `claude`. CI runs all three. `FIXTURE=<entries.json> DRY_RUN=1 bin/feed-digest.sh` prints the prompt without calling Claude or Miniflux.
