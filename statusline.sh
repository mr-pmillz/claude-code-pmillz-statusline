#!/usr/bin/env bash
# claude-code-pmillz-statusline — fast, informative 3-line Claude Code status line.
#
#   Line 1: cwd · git branch · model · effort/fast-mode badge · context-usage bar
#   Line 2: rules · hooks · rate-limit reset countdowns (5h/7d) + usage % · lines changed
#   Line 3: token input↑ / output↓ · session id + session name
#
# Warm path: ~20-30ms (bash + cache read + printf)
# Cold path: ~50ms  (jq for settings.json + git + glob counts, cached 30s)
#
# Requires: bash, jq, git, and a Nerd Font for the glyphs.

input=$(cat)
if [ -z "$input" ]; then
    printf 'Claude Code — workspace not yet trusted\n'
    exit 0
fi

# ── Colors ────────────────────────────────────────────────────────────────────
rst="\033[0m"; dim="\033[90m"; blue="\033[34m"; yellow="\033[33m"
magenta="\033[35m"; cyan="\033[36m"; green="\033[32m"; red="\033[31m"; white="\033[97m"

# ── Parse input with a SINGLE jq call ────────────────────────────────────────
# Extracts all needed fields at once; much faster than multiple jq invocations.
eval "$(printf '%s' "$input" | jq -r '
    @sh "cwd=\(.workspace.current_dir // "")",
    @sh "model_name=\(.model.display_name // "")",
    @sh "session_id=\(.session_id // "")",
    @sh "used_pct=\(.context_window.used_percentage // "0")",
    @sh "total_in=\(.context_window.total_input_tokens // 0)",
    @sh "total_out=\(.context_window.total_output_tokens // 0)",
    @sh "effort=\(.effort.level // "")",
    @sh "fast=\(.fast_mode // false)",
    @sh "rl5=\(.rate_limits.five_hour.used_percentage // "")",
    @sh "rl7=\(.rate_limits.seven_day.used_percentage // "")",
    @sh "rl5_reset=\(.rate_limits.five_hour.resets_at // "")",
    @sh "rl7_reset=\(.rate_limits.seven_day.resets_at // "")",
    @sh "lines_add=\(.cost.total_lines_added // 0)",
    @sh "lines_rem=\(.cost.total_lines_removed // 0)"
' 2>/dev/null)"

[ -z "$cwd" ] && { printf 'Claude Code — loading...\n'; exit 0; }

# ── Cache: refresh slow data every 30s ────────────────────────────────────────
cache_file="/tmp/claude-pmillz-sl-cache1-${UID}"
cache_age=999
if [ -f "$cache_file" ]; then
    cache_age=$(( $(date +%s) - $(stat -c %Y "$cache_file" 2>/dev/null || echo 0) ))
fi

if [ "$cache_age" -ge 30 ]; then
    # Rules count via glob (no find)
    shopt -s nullglob globstar

    rf=("$HOME/.claude/rules/"**/*.md); r=${#rf[@]}
    if [ -d "$cwd/.claude/rules" ]; then
        prf=("$cwd/.claude/rules/"**/*.md)
        r=$((r + ${#prf[@]}))
    fi

    shopt -u nullglob globstar

    # Hooks count — single jq call over global settings
    global_sf="$HOME/.claude/settings.json"
    h=$(jq -r '([.hooks // {} | to_entries[] | .value
        | if type=="array" then .[] else . end
        | .hooks // [] | length] | add // 0)' "$global_sf" 2>/dev/null || echo 0)

    # Add hooks from project-local settings if present
    if [ -f "$cwd/.claude/settings.json" ]; then
        ph=$(jq '([.hooks // {} | to_entries[] | .value
            | if type=="array" then .[] else . end
            | .hooks // [] | length] | add // 0)' \
            "$cwd/.claude/settings.json" 2>/dev/null || echo 0)
        h=$((h + ph))
    fi

    # Git branch (skip optional locks for speed)
    gb=$(git -C "$cwd" -c gc.auto=0 symbolic-ref --short HEAD 2>/dev/null \
        || git -C "$cwd" -c gc.auto=0 rev-parse --short HEAD 2>/dev/null \
        || echo "")

    # Write cache (one value per line, safe for read -r)
    printf '%s\n' "$r" "$h" "$gb" > "$cache_file"
else
    { read -r r; read -r h; read -r gb; } < "$cache_file"
fi

# ── Fast computations ─────────────────────────────────────────────────────────
short_cwd="${cwd/#$HOME/\~}"

# Effort / mode badge: low · medium · high · xhigh · max, plus a bolt for fast mode
mode_seg=""
if [ -n "$effort" ]; then
    case "$effort" in
        max|xhigh) mc="$red" ;;
        high)      mc="$magenta" ;;
        medium)    mc="$yellow" ;;
        low)       mc="$green" ;;
        *)         mc="$cyan" ;;
    esac
    mode_seg="${mc}󰓅 ${effort}${rst}"
fi
[ "$fast" = "true" ] && mode_seg="${mode_seg:+$mode_seg }${yellow}󱐋${rst}"

# Context bar: 10 segments ▰/▱, color-coded by usage
ctx_seg=""
ui=${used_pct%%.*}
[ -z "$ui" ] && ui=0
if [ "$ui" -gt 0 ]; then
    if   [ "$ui" -ge 80 ]; then cc="$red"
    elif [ "$ui" -ge 50 ]; then cc="$yellow"
    else                         cc="$green"
    fi
    filled=$(( ui / 10 ))
    empty=$(( 10 - filled ))
    bar="${cc}"
    for (( i = 0; i < filled; i++ )); do bar+="▰"; done
    bar+="${dim}"
    for (( i = 0; i < empty; i++ )); do bar+="▱"; done
    bar+="${rst}"
    # Use a literal % for printf safety — we build the string then print with %b
    ctx_seg=" ${bar} ${cc}${ui}%${rst}"
fi

# Token formatter (pure bash, no bc)
fmt() {
    local n="$1"
    if   [ "$n" -ge 1000000 ]; then printf "%d.%dM" $(( n / 1000000 )) $(( (n % 1000000) / 100000 ))
    elif [ "$n" -ge 1000 ];    then printf "%d.%dk" $(( n / 1000 ))    $(( (n % 1000)    / 100     ))
    else                            printf "%d"      "$n"
    fi
}
ti=$(fmt "$total_in")
to_f=$(fmt "$total_out")

# Countdown formatter: seconds-until → compact "Xd Yh" / "Xh Ym" / "Xm"
fmt_eta() {
    local secs="$1"
    [ "$secs" -le 0 ] && { printf "now"; return; }
    local d=$(( secs / 86400 )) eh=$(( (secs % 86400) / 3600 )) em=$(( (secs % 3600) / 60 ))
    if   [ "$d"  -gt 0 ]; then printf "%dd%dh" "$d" "$eh"
    elif [ "$eh" -gt 0 ]; then printf "%dh%dm" "$eh" "$em"
    else                       printf "%dm" "$em"
    fi
}

# ── Assemble lines ────────────────────────────────────────────────────────────
sep="${dim} · ${rst}"
div="${dim} │ ${rst}"

L1="${blue}${short_cwd}${rst}  ${yellow}${gb}${rst}  ${magenta}${model_name}${rst}"
[ -n "$mode_seg" ] && L1+="  ${mode_seg}"
L1+="${ctx_seg}"

# Line 2: rules · hooks · rate limits (5h/7d plan usage) · lines changed this session
L2="${dim}󰈙${rst} ${white}${r}${rst}${sep}${dim}󱜙${rst} ${white}${h}${rst}"

# Rate limits: show time until each window resets; color by usage % (silent warning)
now=$(date +%s)
rl=""; rlmax=0
if [ -n "$rl5" ]; then
    v5=$(printf '%.0f' "$rl5" 2>/dev/null); [ "$v5" -gt "$rlmax" ] && rlmax=$v5
    if [ -n "$rl5_reset" ]; then rl="5h $(fmt_eta $(( ${rl5_reset%.*} - now ))) ${v5}%"; else rl="5h ${v5}%"; fi
fi
if [ -n "$rl7" ]; then
    v7=$(printf '%.0f' "$rl7" 2>/dev/null); [ "$v7" -gt "$rlmax" ] && rlmax=$v7
    if [ -n "$rl7_reset" ]; then rl="${rl:+$rl }7d $(fmt_eta $(( ${rl7_reset%.*} - now ))) ${v7}%"; else rl="${rl:+$rl }7d ${v7}%"; fi
fi
if [ -n "$rl" ]; then
    if   [ "$rlmax" -ge 80 ]; then rlc="$red"
    elif [ "$rlmax" -ge 50 ]; then rlc="$yellow"
    else                           rlc="$white"
    fi
    L2+="${sep}${dim}󰥔${rst} ${rlc}${rl}${rst}"
fi

if [ "$lines_add" -gt 0 ] || [ "$lines_rem" -gt 0 ]; then
    L2+="${sep}${dim}±${rst} ${green}+${lines_add}${rst} ${red}-${lines_rem}${rst}"
fi

L3="${dim}󰊖${rst} ${white}${ti}${rst}${dim}↑${rst} ${white}${to_f}${rst}${dim}↓${rst}"
if [ -n "$session_id" ]; then
    L3+="${div}${dim}󱂬${rst} ${cyan}${session_id}${rst}"
    # Session name (e.g. "casm-4d") lives in the live session registry, keyed by
    # pid. Looked up per render, not cached: the slow-data cache is shared by
    # every session, and names change on /rename.
    session_name=""
    for sf in "$HOME"/.claude/sessions/*.json; do
        [ -f "$sf" ] || continue
        sj=$(<"$sf")
        if [[ $sj == *"\"sessionId\":\"$session_id\""* ]] && [[ $sj =~ \"name\":\"([^\"]*)\" ]]; then
            session_name="${BASH_REMATCH[1]}"
            break
        fi
    done
    [ -n "$session_name" ] && L3+=" ${magenta}${session_name}${rst}"
fi

# Use printf '%b' for each line to expand escape sequences safely.
printf '%b\n' "$L1"
printf '%b\n' "$L2"
printf '%b\n' "$L3"
