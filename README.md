# claude-code-pmillz-statusline

A fast, information-dense **3-line status line** for Claude Code.

```text
~/projects/api  main  Opus 4.8  󰓅 high 󱐋 ▰▰▰▱▱▱▱▱▱▱ 34%
󰈙 199 · 󱜙 34 · 󰥔 5h 4h24m 12%  7d 5d12h 4% · ± +120 -30
󰊖 199.0k↑ 12.4k↓ │ 󱂬 a1b2c3d4 api-3f
```

It reads the JSON that Claude Code feeds every status-line refresh and renders three compact lines. The warm path is pure bash (~20–30 ms); slow lookups (rule/hook counts, git branch) are cached for 30 s.

## What it shows

**Line 1 — context**
- Current directory (`~`-shortened) and git branch
- Model display name
- **Effort / mode badge** `󰓅 <level>` — your live `/effort` level: `low` (green) · `medium` (yellow) · `high` (magenta) · `xhigh` / `max` (red). A `󱐋` bolt appears when **fast mode** is on. Hidden on models that don't expose an effort level.
- Context-window usage bar (10 segments, green → yellow → red) with the percentage

**Line 2 — environment & usage**
- `󰈙` rules count (`~/.claude/rules` + project `.claude/rules`)
- `󱜙` hooks count (global + project `settings.json`)
- `󰥔` **rate-limit reset countdowns** — time until each window resets plus the percentage used, e.g. `5h 4h24m 12%` (the 5-hour window resets in 4h24m, 12% used) and `7d 5d12h 4%`. Colored white → yellow → red by the higher usage % so you get a silent heads-up before hitting a cap. Falls back to just the percentage if the payload has no reset timestamp.
- `±` lines added / removed this session (hidden when zero)

**Line 3 — tokens & session**
- `󰊖` total input↑ / output↓ tokens (k/M formatted)
- `󱂬` session id, followed by the session's name (the name other sessions use to message it; change it with `/rename`) when the live session registry in `~/.claude/sessions/` has one

## Requirements

- **bash**, **jq**, and **git** on `PATH`
- A **[Nerd Font](https://www.nerdfonts.com/)** in your terminal — the segment icons (`󰓅 󰥔 󰈙 󱜙 󰊖 󱂬 󱐋`) are Nerd Font glyphs and will render as boxes without one.

## Install

### Option A — Install from Claude Code (recommended)

From inside a Claude Code session:

```text
/plugin marketplace add mr-pmillz/claude-code-pmillz-statusline
/plugin install claude-code-pmillz-statusline@claude-code-pmillz-statusline
```

Or interactively:

1. Run `/plugin marketplace add mr-pmillz/claude-code-pmillz-statusline`.
2. Run `/plugin` and pick **claude-code-pmillz-statusline** to install / enable it.

The plugin's `SessionStart` hook then points your `~/.claude/settings.json` `statusLine` at the bundled `statusline.sh`. **It takes effect on your next session.** Updating the plugin (`/plugin marketplace update claude-code-pmillz-statusline`) automatically re-points the path.

> **Why a hook?** Claude Code plugins can't set the main `statusLine` directly — a plugin's bundled `settings.json` only honors the `agent` and `subagentStatusLine` keys. So this plugin wires the status line in for you on session start, conservatively (see [Behavior](#behavior--safety)).

### Option B — Edit settings.json directly (no auto-wiring)

Register the marketplace by hand and disable the auto-wiring hook, then point `statusLine` at the script yourself. Add to `~/.claude/settings.json`:

```jsonc
{
  "extraKnownMarketplaces": {
    "claude-code-pmillz-statusline": {
      "source": { "source": "github", "repo": "mr-pmillz/claude-code-pmillz-statusline" }
    }
  },
  "enabledPlugins": {
    "claude-code-pmillz-statusline@claude-code-pmillz-statusline": true
  }
}
```

### Option C — Clone and reference locally

```bash
git clone https://github.com/mr-pmillz/claude-code-pmillz-statusline ~/.claude/plugins/claude-code-pmillz-statusline
```

Then either add the marketplace + enable lines from Option B (pointing the marketplace `source` at the local path), or just point your status line straight at the script (Option D).

### Option D — Use the script without the plugin

Don't want a plugin at all? Copy `statusline.sh` anywhere and reference it from `~/.claude/settings.json`:

```jsonc
{
  "statusLine": {
    "type": "command",
    "command": "bash /absolute/path/to/statusline.sh"
  }
}
```

## Behavior & safety

The `SessionStart` hook (`hooks/setup-statusline.sh`) is deliberately non-destructive. It sets `statusLine.command` only when:

- it's currently **unset** (first install), or
- it already points at **this plugin** (so updates refresh the path), or
- you **force** it (see below).

It **never clobbers an unrelated custom status line**, and only writes to `settings.json` when the value actually changes (no per-session churn).

If you already run your own status line and want to adopt this one, set the force flag and start a new session:

```bash
export CLAUDE_PMILLZ_STATUSLINE_FORCE=1
```

## Configuration

| Variable | Default | Effect |
|---|---|---|
| `CLAUDE_PMILLZ_STATUSLINE_AUTOWIRE` | `1` | Set to `0` to stop the hook from touching `settings.json` (wire it yourself — Option D). |
| `CLAUDE_PMILLZ_STATUSLINE_FORCE` | `0` | Set to `1` to adopt this status line even over an existing custom one. |

Export these in your shell rc so the hook sees them at session start.

## How it works

- **`statusline.sh`** reads the status-line JSON on stdin, extracts every field in a single `jq` call, caches slow lookups (rule/hook counts, git branch) in `/tmp/claude-pmillz-sl-cache1-$UID` for 30 s, and prints three `\n`-separated lines. Rate-limit reset times come from `rate_limits.{five_hour,seven_day}.resets_at` (Unix epoch seconds); the effort badge from `effort.level`; fast mode from `fast_mode`.
- **`hooks/setup-statusline.sh`** (SessionStart) keeps `~/.claude/settings.json` `statusLine.command` pointed at the script's current install path.

## Troubleshooting

**Icons show as boxes / question marks.** Install and select a Nerd Font in your terminal.

**Status line didn't appear after install.** It applies on your **next** session — start a new Claude Code session. Confirm the plugin is enabled in `/plugin`, and that `~/.claude/settings.json` now has a `statusLine` block (run `jq .statusLine ~/.claude/settings.json`).

**I have my own status line and the plugin didn't replace it.** That's intentional. Set `CLAUDE_PMILLZ_STATUSLINE_FORCE=1` and start a new session, or wire it manually (Option D).

**It's not updating after a plugin update.** The hook re-points the path on the next session start. If you disabled auto-wiring (`CLAUDE_PMILLZ_STATUSLINE_AUTOWIRE=0`), update the path in `settings.json` yourself.

**Rate-limit segment is missing.** Your account/plan may not report `rate_limits` in the status-line payload; the segment is omitted when absent.

## License

MIT — see [LICENSE](./LICENSE).
