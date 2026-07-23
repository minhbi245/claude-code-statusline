# claude-code-statusline

A clean three-line status line for [Claude Code](https://code.claude.com): model + context size, project directory, git branch, a context-window bar, and 5-hour / weekly rate-limit bars with reset countdowns.

```text
[Opus 4.8 (1M context) · effort: high · thinking] | my-project git:(feat/my-branch) ✗
Context  ▉▉▉▉▉░░░░░░░  45%
Usage    ▉▉▉▉░░░░░░░░  36% (resets in 4h 3m) | Weekly ▉▉▉▉▉▉░░░░░░  52% (resets in 3d 21h) | Fable ░░░░░░░░░░░░  4% (resets in 1d 8h)
```

Bars are segmented cells: the used part is solid (green for context, blue for rate limits), the unused part stays as dim dotted cells. Colors escalate to yellow at 70% and red at 90%.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/minhbi245/claude-code-statusline/main/install.sh | bash
```

Or from a clone:

```sh
git clone https://github.com/minhbi245/claude-code-statusline.git
cd claude-code-statusline && ./install.sh
```

The installer:

1. copies `statusline.sh` to `~/.claude/statusline.sh`;
2. backs up `~/.claude/settings.json` to `settings.json.backup-<timestamp>`;
3. sets the `statusLine` key to point at the script (other settings are untouched).

Re-running it is safe — it just refreshes the script and takes a new backup.

### Requirements

- Claude Code ≥ 2.x (the status line reads `context_window` and `rate_limits` from the [status line JSON](https://code.claude.com/docs/en/statusline))
- `bash`, `jq`, `curl` (jq is preinstalled on macOS 15+; otherwise `brew install jq` / `apt-get install jq`)

## Notes

- The model segment also shows the reasoning effort level (`effort: high`), `thinking` when extended thinking is on, and `fast` when fast mode is on — each hides itself when Claude Code doesn't report the field.
- The rate-limit line only appears on Claude Pro/Max subscriptions — Claude Code doesn't provide `rate_limits` on API-key billing, so the line hides itself.
- The model-scoped weekly segment (the "Current week (Fable)" row in `/usage`) isn't in the status line payload, so the script reads the same OAuth usage endpoint `/usage` does, cached for 60 s in `~/.claude/statusline-usage-cache.json`. The OAuth token is read from the macOS Keychain (`Claude Code-credentials`) or `~/.claude/.credentials.json` on Linux, kept in memory, and only sent to `api.anthropic.com`. This endpoint is unofficial and may change; the segment hides itself on any failure. Set `STATUSLINE_NO_USAGE_API=1` to disable the fetch entirely.
- Context percentage can be empty right at session start (before the first API response); it shows `0%` until then.
- `CLAUDE_CONFIG_DIR` is honored if you keep your Claude config somewhere other than `~/.claude`.

## Uninstall

```sh
rm ~/.claude/statusline.sh ~/.claude/statusline-usage-cache.json
```

Then restore the newest `~/.claude/settings.json.backup-*`, or delete the `statusLine` key:

```sh
jq 'del(.statusLine)' ~/.claude/settings.json > /tmp/s.json && mv /tmp/s.json ~/.claude/settings.json
```

## License

[MIT](LICENSE)
