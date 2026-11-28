# Keeping unattended `claude -p` authenticated (issue #6)

Researched 2026-11-28 against Claude Code 2.1.332 (mise install), systemd 262.

Labels used below:
- **[doc]**: verified in official Claude Code or systemd documentation (see Sources).
- **[binary]**: verified by reading the Claude Code 2.1.332 binary on this machine.
- **[local]**: verified on this machine (file metadata, `claude auth status`, journal). No secret contents were read.
- **[report]**: user reports on GitHub, not official.
- **[inferred]**: my conclusion from the above. Not proven.

## Headline: the digest is probably on API billing now

- **[local]** `~/.claude/.credentials.json` (the claude.ai subscription login) does not exist.
- **[local]** `~/.config/anthropic/credentials/default.json` was written at 07:11 on 11-28, one minute before the first successful run. Its config has `authentication.type = user_oauth`, and the credential carries workspace fields.
- **[local]** In the unit's own context (`systemd-run --user`), `claude auth status --text` prints `Profile: credentials-file · user_oauth · profile default`. It shows no claude.ai login method.
- **[doc]** A `user_oauth` profile is what an Anthropic **Console** sign-in without an API key writes, or what `ant auth login` writes. Signing in that way "signs you out of any claude.ai login stored on the machine". Requests on another saved credential are "billed to its organization".
- **[inferred]** The "logout, then log in again" fix most likely moved the digest from the subscription onto the Console (pay-per-token) organization. The subscription refusal may still be live.
- **Owner check:** look at Console usage for 2026-11-28 around 07:12, and check whether claude.ai → Settings → Billing shows the plan as active.

## Q1. What most likely caused the refusal?

**Answer:** Anthropic's server refused subscription OAuth for the account's organization, most likely because of its billing or entitlement state. The token had not expired.

- **[binary]** The "past due" text is not a separate error. Claude Code raises the `oauth_org_not_allowed` error whenever the API answers 401/403 with `OAuth authentication is currently not allowed for this organization`:
  ```js
  function qXn(e){return e instanceof Ht&&(e.status===401||e.status===403)&&e.message.includes("OAuth authentication is currently not allowed for this organization")}
  ...if(qXn(e))return _i({error:"oauth_org_not_allowed",content:Yos()});
  ```
  Then it picks the wording from the locally known plan type:
  ```js
  function Yos(){if(Ja()&&yH())return fE()==="console"?rvs:nvs;let e=dr();if(e==="pro"||e==="max")return tvs;return Kos}
  // tvs = "Claude Code can't use your Claude subscription, usually because a payment is past due · ..."
  // Kos = "Your organization has disabled Claude subscription access for Claude Code · ..."
  ```
- **[binary] + [inferred]** So claude-mem's "Your organization has disabled Claude subscription access" message is the **same server refusal**. It only gets the other wording when the client does not know the plan is Pro or Max, for example an older Claude Code or an SDK path. Both tools failing at the same time points to the account, not to this machine.
- **[doc]** The org-disabled refusal "is a server-side organization setting, so it can't be overridden from local settings, environment variables, or CLI flags". In `-p` mode it surfaces as `oauth_org_not_allowed`.
- **[doc]** Token expiry looks different: `Failed to authenticate: OAuth session expired and could not be refreshed` / `OAuth token has expired`, with error code `authentication_failed`. That is not what was printed.
- **[report]** Paid invoices with the account still stuck in `past_due` and Claude Code blocked: anthropics/claude-code#64480 and #84721 (Team). "Payment past due" despite an active plan: #32918. A personal Pro org refused as "organization disabled" (entitlement sync): #72027, closed by the stale bot without a fix.
- **[inferred]** Why the renewal and the 01:34 credential rewrite did not help: the refusal depends on account state on Anthropic's side, and a token refresh cannot change that. The message itself says "if you just paid, try again shortly". The 07:12 success is explained by the switch to the Console profile (see Headline), not by the subscription recovering. Whether the subscription works again today is **unverified**.
- **[local]** Journal: the run failed at 2026-11-27 23:15 and 2026-11-28 06:30, then succeeded at 07:12–07:13.

## Q2. Do the OAuth credentials expire or need a refresh for headless use?

**Answer:** Yes, but that was not this incident.

- **[doc]** A `/login` (claude.ai) sign-in is stored in `~/.claude/.credentials.json` (mode 0600 on Linux) and refreshed automatically. The sign-in itself still has a **hard end date**: "Using Claude Code doesn't extend the login." `claude auth status --text` shows a `Sign-in ends:` line (v2.1.318+). When the end is under 10 days away, `claude -p` with text output prints `Warning: this sign-in` on stderr.
- **[doc]** If the refresh is rejected, Claude Code clears the saved login. `-p` then fails with `Failed to authenticate: OAuth session expired and could not be refreshed`, or with `... reached its time limit` once the hard end date passes.
- **[doc]** A `claude setup-token` token lasts **one year** and is never refreshed: "To replace an expired token, generate a new one and restart." With `CLAUDE_CODE_OAUTH_TOKEN` set, Claude Code "keeps sending the value you set after a request fails with a 401, rather than switching to a stored login's token" (fixed in v2.1.225).
- **[report]** Older headless refresh failures: #79685 (closed as inactive) and #47754 (April 2026, closed). #47754 also claims `CLAUDE_CODE_OAUTH_TOKEN` was rejected with "OAuth is not currently supported". Current docs explicitly support the variable for `-p`, so treat that claim as outdated. Not re-tested here.

## Q3. Supported way to keep a daily `claude -p` on the subscription

**Answer:** `claude setup-token`, with the token passed in `CLAUDE_CODE_OAUTH_TOKEN`.

- **[doc]** "For CI pipelines, scripts, or other environments where interactive browser login isn't available, generate a one-year OAuth token with `claude setup-token`." It "authenticates with your Claude subscription and requires a Pro, Max, Ultra, Team, or Enterprise plan". It can only make model requests, which is all the digest needs (`--tools ""`, `--strict-mcp-config`). The command does not save the token anywhere; you store it yourself.
- **[doc]** Precedence: `ANTHROPIC_AUTH_TOKEN` > `ANTHROPIC_API_KEY` > `apiKeyHelper` > `CLAUDE_CODE_OAUTH_TOKEN` > Anthropic profiles > `/login`. Two consequences:
  - The token outranks the Console profile and `/login`.
  - `ANTHROPIC_API_KEY` outranks the token, and "in non-interactive mode (`-p`), the key is always used when present". The digest's environment must not contain it. **[local]** It is not in the systemd user manager's environment today.
- **[doc]** `CLAUDE_CODE_OAUTH_TOKEN` is ignored when set in *project or local settings*. It must come from the process environment, which is fine with `--setting-sources project`. `--bare` does not read it, and the script does not use `--bare`.
- **What it does not fix [doc] + [inferred]:** the token is still subscription OAuth. If the account is in the `past_due` or entitlement state again, `-p` fails with the same `oauth_org_not_allowed` refusal. The token removes refresh and expiry problems, not billing problems.
- **Not recommended:** `CLAUDE_CODE_OAUTH_REFRESH_TOKEN` [doc]. It only feeds `claude auth login`, needs the matching scopes, and "works once".

## Q4. Giving the token to the systemd user unit safely

**Answer:** use `LoadCredential=`, and have the script set the variable on the `claude` command only. This matches how the script already keeps the Miniflux key unexported.

- **[doc]** systemd.exec(5): "environment variables are not suitable for passing secrets … Environment variables set for a unit are exposed to unprivileged clients via D-Bus IPC … propagated down the process tree". It recommends `LoadCredential=`. Credentials appear read-only under `$CREDENTIALS_DIRECTORY`, readable only by the unit's user.
- **[local]** `LoadCredential=` works in **user** units on this machine. A `systemd-run --user -p LoadCredential=t:<file>` test exposed the file at `/run/user/1000/credentials/<unit>/t`, with mode `-r--------`.
- `EnvironmentFile=` with mode 600 also works, but it puts the token into the environment of every process the unit runs (`docker info`, `curl`, `jq`). The script deliberately avoids that for the Miniflux key, so `EnvironmentFile=` is the fallback, not the first choice.
- Keep it out of argv and logs **[inferred from bash semantics]**:
  - `VAR=$(<file) cmd` is a builtin read plus a per-command environment assignment. The token never appears in argv (`ps`) or the journal.
  - Never `echo` the token, and never pass it as a flag.

## Recommendation

1. Settle the subscription first. Check claude.ai billing, and check Console usage for the 07:12 run on 11-28.
2. Mint a one-year subscription token with `claude setup-token`. Store it in a 0600 file and give it to the unit with `LoadCredential=`. The script exports it only to the `claude` call.
3. Make sure no `ANTHROPIC_API_KEY` reaches that call.
4. Decide whether to keep the Console `user_oauth` profile. While it exists it is a possible paid fallback. Whether Claude Code would fall back to it when an env token is refused is **unverified**. The docs say it keeps sending the env token after a 401.
5. Set a reminder to regenerate the token before it expires (about 11 months).

## Steps for the owner

These need a browser and the owner's own account. They were **not** run during this research.

```bash
# 0. Confirm the subscription is active: https://claude.ai/settings/billing
#    Check Console usage on 2026-11-28 ~07:12: https://platform.claude.com/usage

# 1. Mint the token in an interactive terminal, signing in with the SUBSCRIPTION account.
claude setup-token          # prints a one-year token; copy it

# 2. Store it without it reaching argv or shell history.
mkdir -p ~/.config/feed-digest && chmod 700 ~/.config/feed-digest
( umask 077; read -rs -p 'token: ' t; printf '%s' "$t" > ~/.config/feed-digest/claude-oauth-token; unset t; echo )
ls -l ~/.config/feed-digest/claude-oauth-token     # expect -rw-------

# 3. Unit: add under [Service] in ~/.config/systemd/user/feed-digest.service (back it up first)
cp ~/.config/systemd/user/feed-digest.service ~/.config/systemd/user/feed-digest.service.bak
#    LoadCredential=claude-oauth-token:%h/.config/feed-digest/claude-oauth-token
systemctl --user daemon-reload

# 4. Script (~/bin/feed-digest.sh): set the variable on the claude command only
#    (and drop any stray API key or bearer token):
#    printf '%s' "$prompt" | CLAUDE_CODE_OAUTH_TOKEN=$(<"$CREDENTIALS_DIRECTORY/claude-oauth-token") \
#      env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN timeout 600 "$CLAUDE" -p ...

# 5. Verify in the unit's context: expect a CLAUDE_CODE_OAUTH_TOKEN auth-token line, not "Profile:".
systemd-run --user --pipe --wait -p LoadCredential=claude-oauth-token:$HOME/.config/feed-digest/claude-oauth-token \
  bash -c 'cd /tmp && CLAUDE_CODE_OAUTH_TOKEN=$(<"$CREDENTIALS_DIRECTORY/claude-oauth-token") \
  env -u ANTHROPIC_API_KEY ~/.local/share/mise/shims/claude auth status --text' | grep -v '@'
systemctl --user start feed-digest.service && journalctl --user -u feed-digest -n 20 --no-pager

# 6. Optional: remove the Console profile so nothing can silently bill it.
#    It is the credential used now, so do this only after step 5 passes.
#    Per the auth docs, `claude auth logout` removes and revokes a keyless Console sign-in;
#    `ant auth logout` removes one written by `ant auth login`.

# 7. Reminder to regenerate in ~11 months (Herdr to-do, calendar, etc.).
```

If step 5 or the real run prints the "past due" or "organization has disabled" message, the account is still refused on Anthropic's side. That needs Anthropic support with `/status` output (see #72027). Nothing local fixes it.

## Sources

- Claude Code docs, Authentication (credential storage, `Sign-in ends`, precedence, `setup-token`, Console keyless sign-in): https://code.claude.com/docs/en/authentication
- Claude Code docs, Environment variables (`CLAUDE_CODE_OAUTH_TOKEN`, `CLAUDE_CODE_OAUTH_REFRESH_TOKEN`, `ANTHROPIC_API_KEY`): https://code.claude.com/docs/en/env-vars
- Claude Code docs, Error reference (Your organization has disabled Claude subscription access; Login expired; OAuth token revoked or expired): https://code.claude.com/docs/en/errors
- systemd.exec(5), `Environment=` secrets note, `EnvironmentFile=`, `LoadCredential=`: https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html (local man page, systemd 262)
- Claude Code 2.1.332 binary: `~/.local/share/mise/installs/claude/2.1.332/claude` (functions `qXn`, `Yos`, constant `tvs`)
- GitHub reports: https://github.com/anthropics/claude-code/issues/72027, https://github.com/anthropics/claude-code/issues/64480, https://github.com/anthropics/claude-code/issues/84721, https://github.com/anthropics/claude-code/issues/32918, https://github.com/anthropics/claude-code/issues/79685, https://github.com/anthropics/claude-code/issues/47754
