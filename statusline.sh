#!/usr/bin/env bash
# Claude Code status line — three lines:
#   [Model (1M context) · effort: high · thinking · fast] | project-dir git:(branch)
#   Context  ▉▉▉▉▉░░░░░░░  45%
#   Usage    ▉▉▉▉░░░░░░░░  36% (resets in 4h 3m) | Weekly ▉▉▉▉▉▉░░░░░░  52% (resets in 3d 21h) | Fable ░░░░░░░░░░░░  4% (resets in 1d 8h)
#
# Reads the status line JSON payload from stdin.
# Docs: https://code.claude.com/docs/en/statusline

input=$(cat)

parsed=$(printf '%s' "$input" | jq -r '
  [
    (.model.display_name // .model.id // "Claude"),
    (.context_window.context_window_size // 200000 | round),
    (.workspace.current_dir // .cwd // "."),
    (.context_window.used_percentage // 0 | round),
    (.rate_limits.five_hour.used_percentage // -1 | round),
    (.rate_limits.five_hour.resets_at // 0 | round),
    (.rate_limits.seven_day.used_percentage // -1 | round),
    (.rate_limits.seven_day.resets_at // 0 | round),
    (.effort.level // "-"),
    (.thinking.enabled // false),
    (.fast_mode // false)
  ] | @tsv' 2>/dev/null) || parsed=''

if [ -z "$parsed" ]; then
  printf 'Claude\n'
  exit 0
fi

IFS=$'\t' read -r model ctx_size cwd ctx_pct five_pct five_reset week_pct week_reset effort thinking fast <<EOF
$parsed
EOF

ESC=$'\033'
RESET="${ESC}[0m"
BOLD="${ESC}[1m"
DIM="${ESC}[2m"
RED="${ESC}[31m"
GREEN="${ESC}[32m"
YELLOW="${ESC}[33m"
BLUE="${ESC}[34m"
BBLUE="${ESC}[94m"
GRAY="${ESC}[90m"

# 200000 -> "200K", 1000000 -> "1M"
if [ "$ctx_size" -ge 1000000 ]; then
  ctx_label="$((ctx_size / 1000000))M"
else
  ctx_label="$((ctx_size / 1000))K"
fi

# Base color per bar ($2), escalating to yellow at 70% and red at 90%
bar_color() {
  if [ "$1" -ge 90 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 70 ]; then printf '%s' "$YELLOW"
  else printf '%s' "$2"
  fi
}

# Segmented bar: colored ▉ cells for the used part (the 7/8-width block leaves
# a thin divider between cells), dim dotted ░ cells for the unused part
bar() {
  local pct=$1 color=$2 width=12 filled i=0 out
  filled=$(((pct * width + 50) / 100))
  [ "$filled" -gt "$width" ] && filled=$width
  [ "$filled" -lt 0 ] && filled=0
  out="$color"
  while [ "$i" -lt "$filled" ]; do out="${out}▉"; i=$((i + 1)); done
  out="${out}${RESET}${GRAY}"
  while [ "$i" -lt "$width" ]; do out="${out}░"; i=$((i + 1)); done
  printf '%s' "${out}${RESET}"
}

# " (resets in 4h 3m)" for a future epoch, empty otherwise
resets_suffix() {
  local diff d h m
  diff=$(($1 - $(date +%s)))
  [ "$diff" -le 0 ] && return 0
  d=$((diff / 86400))
  h=$((diff % 86400 / 3600))
  m=$((diff % 3600 / 60))
  if [ "$d" -gt 0 ]; then printf ' (resets in %dd %dh)' "$d" "$h"
  elif [ "$h" -gt 0 ]; then printf ' (resets in %dh %dm)' "$h" "$m"
  else printf ' (resets in %dm)' "$m"
  fi
}

# Model-scoped weekly limit (the "Current week (Fable)" row in /usage). Claude
# Code doesn't include it in the status line payload, so this reads the same
# OAuth usage endpoint /usage does, cached for 60s. Needs a Claude subscription
# login; the token comes from the macOS Keychain (or ~/.claude/.credentials.json
# on Linux) and is only ever sent to api.anthropic.com — never written to disk.
# Prints "label<TAB>percent<TAB>reset_epoch" or nothing.
# Set STATUSLINE_NO_USAGE_API=1 to disable the fetch entirely.
scoped_weekly() {
  [ "${STATUSLINE_NO_USAGE_API:-0}" = "1" ] && return 0
  local cache="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/statusline-usage-cache.json"
  local now mtime age tok
  now=$(date +%s)
  mtime=$(stat -f %m "$cache" 2>/dev/null || stat -c %Y "$cache" 2>/dev/null || echo 0)
  age=$((now - mtime))
  if [ "$age" -gt 60 ]; then
    tok=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null |
      jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
    [ -z "$tok" ] && tok=$(jq -r '.claudeAiOauth.accessToken // empty' "$HOME/.claude/.credentials.json" 2>/dev/null)
    if [ -n "$tok" ]; then
      if curl -sf -m 2 https://api.anthropic.com/api/oauth/usage \
        -H "Authorization: Bearer $tok" \
        -H "anthropic-beta: oauth-2025-04-20" -o "$cache.tmp" 2>/dev/null; then
        mv "$cache.tmp" "$cache"
      else
        rm -f "$cache.tmp"
        touch "$cache" 2>/dev/null || true # keep stale data, back off for 60s
      fi
    fi
  fi
  [ -f "$cache" ] || return 0
  jq -r '
    (.limits // [])[]
    | select(.kind == "weekly_scoped" and .scope.model.display_name != null)
    | [ .scope.model.display_name,
        (.percent // 0 | round),
        ((.resets_at // "") | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | (try fromdateiso8601 catch 0)) ]
    | @tsv' "$cache" 2>/dev/null | head -1
}

# Line 1: model + context size, project dir, git branch with dirty marker
git_part=""
if GIT_OPTIONAL_LOCKS=0 git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  branch=$(GIT_OPTIONAL_LOCKS=0 git -C "$cwd" symbolic-ref --quiet --short HEAD 2>/dev/null) ||
    branch=$(GIT_OPTIONAL_LOCKS=0 git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  if [ -n "$branch" ]; then
    dirty=""
    if [ -n "$(GIT_OPTIONAL_LOCKS=0 git -C "$cwd" status --porcelain --ignore-submodules=all 2>/dev/null | head -1)" ]; then
      dirty=" ${YELLOW}✗${RESET}"
    fi
    git_part=" ${BLUE}git:(${RED}${branch}${BLUE})${RESET}${dirty}"
  fi
fi

# Model extras — each hides itself when the field is absent or off
extras=""
[ "$effort" != "-" ] && [ -n "$effort" ] && extras="${extras} · effort: ${effort}"
[ "$thinking" = "true" ] && extras="${extras} · thinking"
[ "$fast" = "true" ] && extras="${extras} · fast"

printf '%b\n' "${BOLD}[${model} (${ctx_label} context)${extras}]${RESET} ${DIM}|${RESET} ${YELLOW}$(basename "$cwd")${RESET}${git_part}"

# Line 2: context window usage — green like the reference layout
c=$(bar_color "$ctx_pct" "$GREEN")
printf '%b\n' "${DIM}$(printf '%-8s' 'Context')${RESET} $(bar "$ctx_pct" "$c")  ${c}${ctx_pct}%${RESET}"

# Line 3: rate limits — hidden entirely when the data is absent (e.g. API-key billing)
usage_line=""
if [ "$five_pct" -ge 0 ]; then
  c=$(bar_color "$five_pct" "$BBLUE")
  usage_line="${DIM}$(printf '%-8s' 'Usage')${RESET} $(bar "$five_pct" "$c")  ${c}${five_pct}%${RESET}${DIM}$(resets_suffix "$five_reset")${RESET}"
fi
if [ "$week_pct" -ge 0 ]; then
  c=$(bar_color "$week_pct" "$BBLUE")
  week_part="$(bar "$week_pct" "$c")  ${c}${week_pct}%${RESET}${DIM}$(resets_suffix "$week_reset")${RESET}"
  if [ -n "$usage_line" ]; then
    usage_line="${usage_line} ${DIM}|${RESET} ${DIM}Weekly${RESET} ${week_part}"
  else
    usage_line="${DIM}$(printf '%-8s' 'Weekly')${RESET} ${week_part}"
  fi
fi
scoped=$(scoped_weekly)
if [ -n "$scoped" ]; then
  IFS=$'\t' read -r s_label s_pct s_reset <<EOF
$scoped
EOF
  if [ "$s_pct" -ge 0 ] 2>/dev/null; then
    c=$(bar_color "$s_pct" "$BBLUE")
    s_part="$(bar "$s_pct" "$c")  ${c}${s_pct}%${RESET}${DIM}$(resets_suffix "$s_reset")${RESET}"
    if [ -n "$usage_line" ]; then
      usage_line="${usage_line} ${DIM}|${RESET} ${DIM}${s_label}${RESET} ${s_part}"
    else
      usage_line="${DIM}$(printf '%-8s' "$s_label")${RESET} ${s_part}"
    fi
  fi
fi

[ -n "$usage_line" ] && printf '%b\n' "$usage_line"

exit 0
