#!/usr/bin/env bash
# SessionStart hook for claude-code-pmillz-statusline.
#
# Claude Code plugins cannot set the main `statusLine` directly (a plugin's
# bundled settings.json only honors the `agent` and `subagentStatusLine` keys).
# So this hook idempotently points the user's ~/.claude/settings.json
# `statusLine.command` at this plugin's statusline.sh, using the plugin's
# current install path (which changes on update).
#
# It is deliberately conservative:
#   - never clobbers an unrelated custom statusLine (only adopts when unset,
#     already managed by this plugin, or explicitly forced)
#   - only writes when the value actually changes (no settings.json churn)
#
# Env vars:
#   CLAUDE_PMILLZ_STATUSLINE_AUTOWIRE=0  → disable auto-wiring entirely
#   CLAUDE_PMILLZ_STATUSLINE_FORCE=1     → adopt even over an existing custom statusLine
set -u

# Opt out entirely.
[ "${CLAUDE_PMILLZ_STATUSLINE_AUTOWIRE:-1}" = "0" ] && exit 0

root="${CLAUDE_PLUGIN_ROOT:-}"
[ -z "$root" ] && exit 0
script="$root/statusline.sh"
[ -f "$script" ] || exit 0

# jq is required both to edit settings safely and by the status line itself.
command -v jq >/dev/null 2>&1 || exit 0

settings_dir="$HOME/.claude"
settings="$settings_dir/settings.json"
mkdir -p "$settings_dir"
[ -f "$settings" ] || printf '{}\n' > "$settings"

desired="bash \"$script\""
marker="claude-code-pmillz-statusline"

current=$(jq -r '.statusLine.command // ""' "$settings" 2>/dev/null) || exit 0

# Decide whether we own / should set the statusLine:
#   - unset                                  → adopt (first install)
#   - already references this plugin (marker) → refresh (handles update path changes)
#   - FORCE flag                             → adopt regardless
should=0
if   [ -z "$current" ]; then should=1
elif printf '%s' "$current" | grep -q "$marker"; then should=1
elif [ "${CLAUDE_PMILLZ_STATUSLINE_FORCE:-0}" = "1" ]; then should=1
fi
[ "$should" -eq 1 ] || exit 0

# No-op if already exactly correct (avoid rewriting settings.json every session).
[ "$current" = "$desired" ] && exit 0

tmp=$(mktemp "${settings}.XXXXXX") || exit 0
if jq --arg cmd "$desired" '.statusLine = {type: "command", command: $cmd}' "$settings" > "$tmp" 2>/dev/null; then
    mv "$tmp" "$settings"
else
    rm -f "$tmp"
fi
exit 0
