#!/usr/bin/env bash
# Claude Code status line — three lines:
#   [Model (1M context) · effort: high · thinking · fast] | project-dir git:(branch)
#   Context  ████░░░░░░ 45%
#   Usage    ███░░░░░░░ 36% (resets in 4h 3m) | Weekly █████░░░░░ 52% (resets in 3d 21h)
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

# 200000 -> "200K", 1000000 -> "1M"
if [ "$ctx_size" -ge 1000000 ]; then
  ctx_label="$((ctx_size / 1000000))M"
else
  ctx_label="$((ctx_size / 1000))K"
fi

bar_color() {
  if [ "$1" -ge 80 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 50 ]; then printf '%s' "$YELLOW"
  else printf '%s' "$GREEN"
  fi
}

bar() {
  local pct=$1 width=10 filled out="" i=0
  filled=$((pct / 10))
  [ "$filled" -gt "$width" ] && filled=$width
  [ "$filled" -lt 0 ] && filled=0
  while [ "$i" -lt "$filled" ]; do out="${out}█"; i=$((i + 1)); done
  while [ "$i" -lt "$width" ]; do out="${out}░"; i=$((i + 1)); done
  printf '%s' "$out"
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

# Line 2: context window usage
c=$(bar_color "$ctx_pct")
printf '%b\n' "${DIM}$(printf '%-8s' 'Context')${RESET} ${c}$(bar "$ctx_pct") ${ctx_pct}%${RESET}"

# Line 3: rate limits — hidden entirely when the data is absent (e.g. API-key billing)
usage_line=""
if [ "$five_pct" -ge 0 ]; then
  c=$(bar_color "$five_pct")
  usage_line="${DIM}$(printf '%-8s' 'Usage')${RESET} ${c}$(bar "$five_pct") ${five_pct}%${RESET}${DIM}$(resets_suffix "$five_reset")${RESET}"
fi
if [ "$week_pct" -ge 0 ]; then
  c=$(bar_color "$week_pct")
  week_part="${c}$(bar "$week_pct") ${week_pct}%${RESET}${DIM}$(resets_suffix "$week_reset")${RESET}"
  if [ -n "$usage_line" ]; then
    usage_line="${usage_line} ${DIM}|${RESET} ${DIM}Weekly${RESET} ${week_part}"
  else
    usage_line="${DIM}$(printf '%-8s' 'Weekly')${RESET} ${week_part}"
  fi
fi
[ -n "$usage_line" ] && printf '%b\n' "$usage_line"

exit 0
