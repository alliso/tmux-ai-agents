#!/usr/bin/env bash
# Builds the status bar segment listing the sessions with live AI agents.
# Meant to be called from status-left/status-right through #().

set -u

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./helpers.sh
. "$CURRENT_DIR/helpers.sh"

TAB=$'\t'

emit() { printf 'C%s%s%s%s\n' "$TAB" "$1" "$TAB" "$2"; }

emit_config() {
  get_opt "@ai_agents_separator"    "  "; emit sep           "$REPLY"
  get_opt "@ai_agents_template"     "#{agents}"; emit template "$REPLY"
  get_opt "@ai_agents_empty_text"   ""; emit empty_text    "$REPLY"
  get_opt "@ai_agents_show_label"   "on"; emit show_label  "$REPLY"
  get_opt "@ai_agents_show_windows" "on"; emit show_windows "$REPLY"
  get_opt "@ai_agents_ps_detect"    "on"; emit ps_detect   "$REPLY"
  get_opt "@ai_agents_max_depth"    "4";  emit max_depth   "$REPLY"
  get_opt "@ai_agents_busy_timeout" "0";  emit busy_timeout "$REPLY"
  get_opt "@ai_agents_color_busy"    "yellow"; emit color_busy    "$REPLY"
  get_opt "@ai_agents_color_idle"    "green";  emit color_idle    "$REPLY"
  get_opt "@ai_agents_color_waiting" "red";    emit color_waiting "$REPLY"
  get_opt "@ai_agents_color_unknown" "blue";   emit color_unknown "$REPLY"
  emit now "$NOW"
}

emit_agents() {
  local name icon label pattern
  get_opt "@ai_agents_list" "$AI_DEFAULT_AGENTS"
  set -- ${REPLY//,/ }
  for name in "$@"; do
    ai_default_icon "$name";    get_opt "@ai_agents_icon_${name}" "$REPLY";    icon="$REPLY"
    ai_default_label "$name";   get_opt "@ai_agents_label_${name}" "$REPLY";   label="$REPLY"
    ai_default_pattern "$name"; get_opt "@ai_agents_pattern_${name}" "$REPLY"; pattern="$REPLY"
    printf 'A%s%s%s%s%s%s%s%s\n' \
      "$TAB" "$name" "$TAB" "$icon" "$TAB" "$label" "$TAB" "$pattern"
  done
}

collect_panes() {
  tmux list-panes -a \
    -F "P${TAB}#{pane_id}${TAB}#{session_name}${TAB}#{window_index}${TAB}#{pane_pid}" \
    2>/dev/null
}

# Reads the state files written by the hooks, dropping the orphaned ones.
collect_states() {
  local state_dir="$1" live="$2"
  local f pane line
  [ -d "$state_dir" ] || return 0
  for f in "$state_dir"/*; do
    [ -f "$f" ] || continue
    pane="${f##*/}"
    case "$pane" in .*) continue ;; esac
    case "$live" in
      *$'\n'"$pane"$'\n'*) ;;
      *) rm -f "$f"; continue ;;
    esac
    IFS= read -r line < "$f" || continue
    [ -n "$line" ] || continue
    printf 'S%s%s%s%s\n' "$TAB" "$pane" "$TAB" "$line"
  done
}

collect_procs() {
  ps axo pid=,ppid=,args= 2>/dev/null | awk -v t="$TAB" '
    NF >= 3 {
      pid = $1; ppid = $2
      $1 = ""; $2 = ""
      sub(/^ +/, "")
      print "X" t pid t ppid t $0
    }'
}

render() {
  local state_dir="$1" panes live pane_line
  panes="$(collect_panes)"

  live=$'\n'
  while IFS="$TAB" read -r _ pane _ _ _; do
    [ -n "$pane" ] && live="${live}${pane}"$'\n'
  done <<< "$panes"

  {
    emit_config
    emit_agents
    printf '%s\n' "$panes"
    collect_states "$state_dir" "$live"
    get_opt "@ai_agents_ps_detect" "on"
    [ "$REPLY" = "on" ] && collect_procs
  } | awk -f "$CURRENT_DIR/render.awk"
}

main() {
  local state_dir ttl cache tmp age out
  ai_preload_options
  NOW="$(date +%s)"

  state_dir="$(ai_state_dir)"
  [ -d "$state_dir" ] || mkdir -p "$state_dir" 2>/dev/null

  get_opt "@ai_agents_cache_ttl" "2"; ttl="$REPLY"
  cache="$state_dir/.status.cache"

  if [ "$ttl" -gt 0 ] 2>/dev/null && [ -f "$cache" ]; then
    age=$(( NOW - $(file_mtime "$cache") ))
    if [ "$age" -lt "$ttl" ]; then
      cat "$cache"
      return 0
    fi
  fi

  out="$(render "$state_dir")"
  # The temp file carries the PID: two concurrent renders (the bar and a hook
  # that just invalidated the cache) would otherwise share one path, and the
  # first mv would leave the other one orphaned.
  tmp="$cache.$$"
  if printf '%s' "$out" > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$cache" 2>/dev/null || rm -f "$tmp" 2>/dev/null
  else
    rm -f "$tmp" 2>/dev/null
  fi
  printf '%s' "$out"
}

main "$@"
