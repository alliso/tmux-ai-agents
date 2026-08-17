#!/usr/bin/env bash
# Helpers shared across tmux-ai-agents.
# bash 3.2 compatible (the one Apple ships): no associative arrays.
#
# Performance note: every `tmux` call is an IPC round trip with the server, and
# on a bar that refreshes every few seconds they add up. Hence options are
# preloaded in one go and results come back in $REPLY instead of on stdout,
# which would cost a subshell per lookup.

AI_OPTS_LOADED=0

# Dumps every global option and turns them into AIOPT_* variables.
ai_preload_options() {
  local line name val var
  while IFS= read -r line; do
    AI_OPTS_LOADED=1
    case "$line" in @*) ;; *) continue ;; esac
    name="${line%% *}"
    val="${line#* }"
    [ "$val" = "$line" ] && val=""
    case "$val" in
      '"'*'"') val="${val#\"}"; val="${val%\"}"
               val="${val//\\\"/\"}"; val="${val//\\\\/\\}" ;;
    esac
    var="AIOPT_${name#@}"
    case "$var" in *[!A-Za-z0-9_]*) continue ;; esac
    eval "$var=\$val"
  done < <(tmux show-options -g 2>/dev/null)
}

# get_opt <option> <default> -> result in $REPLY (no forks)
get_opt() {
  local option="$1" default_value="${2-}" var
  if [ "$AI_OPTS_LOADED" = "1" ]; then
    var="AIOPT_${option#@}"
    case "$var" in
      *[!A-Za-z0-9_]*) REPLY="" ;;
      *) REPLY="${!var-}" ;;
    esac
  else
    REPLY="$(tmux show-option -gqv "$option" 2>/dev/null)"
  fi
  [ -n "$REPLY" ] || REPLY="$default_value"
}

# Printing variant, for one-off use outside hot loops.
get_tmux_option() {
  get_opt "$1" "${2-}"
  printf '%s' "$REPLY"
}

set_tmux_option() {
  tmux set-option -gq "$1" "$2"
}

# Default sound per state. Empty means "nothing to play".
ai_default_sound() {
  case "$(uname -s)" in
    Darwin)
      case "$1" in
        waiting) REPLY='/System/Library/Sounds/Submarine.aiff' ;;
        idle)    REPLY='/System/Library/Sounds/Glass.aiff' ;;
        *)       REPLY='' ;;
      esac
      ;;
    *)
      case "$1" in
        waiting) REPLY='/usr/share/sounds/freedesktop/stereo/dialog-information.oga' ;;
        idle)    REPLY='/usr/share/sounds/freedesktop/stereo/complete.oga' ;;
        *)       REPLY='' ;;
      esac
      ;;
  esac
}

# First player available on the box; the file goes as its last argument.
ai_sound_player() {
  local c
  for c in afplay paplay aplay play; do
    if command -v "$c" >/dev/null 2>&1; then REPLY="$c"; return 0; fi
  done
  REPLY=""
  return 1
}

# True when that pane is the active one, of the active window, of an attached
# session: you already have it in front of you, so a beep adds nothing.
ai_pane_watched() {
  local out
  out="$(tmux display-message -p -t "$1" \
        '#{pane_active},#{window_active},#{session_attached}' 2>/dev/null)" || return 1
  case "$out" in
    1,1,0) return 1 ;;
    1,1,?*) return 0 ;;
    *) return 1 ;;
  esac
}

ai_state_dir() {
  local uid="${EUID:-$(id -u)}"
  get_opt "@ai_agents_state_dir" "${TMPDIR:-/tmp}/tmux-ai-agents-${uid}"
  printf '%s' "${REPLY%/}"
}

file_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0
}

# Default agent list (order breaks ties when a session runs several of them).
AI_DEFAULT_AGENTS="claude codex aider opencode gemini cursor goose crush"

ai_default_icon() {
  case "$1" in
    claude)   REPLY='◆' ;;
    codex)    REPLY='◇' ;;
    aider)    REPLY='▲' ;;
    opencode) REPLY='●' ;;
    gemini)   REPLY='✦' ;;
    cursor)   REPLY='▸' ;;
    goose)    REPLY='◈' ;;
    crush)    REPLY='✳' ;;
    *)        REPLY='•' ;;
  esac
}

ai_default_label() { REPLY="$1"; }

# ERE pattern matched against the basenames of the first fields of the command
# line of every process descending from the pane.
ai_default_pattern() {
  case "$1" in
    claude) REPLY='(^| )claude(-code)?( |$)' ;;
    cursor) REPLY='(^| )cursor-agent( |$)' ;;
    *)      REPLY="(^| )$1( |\$)" ;;
  esac
}
