#!/usr/bin/env bash
# Reports an agent's state to the tmux-ai-agents plugin.
#
#   hook_state.sh claude busy        # working
#   hook_state.sh claude idle        # done, waiting for your turn
#   hook_state.sh claude waiting     # needs you (permission, question)
#   hook_state.sh --clear            # the agent left this pane
#   hook_state.sh --pane %5 claude busy
#
# Uses $TMUX_PANE, which agents started inside tmux inherit.

set -u

# Plays the notification sound for a state, but only when it is worth it: on a
# real transition, into waiting/idle, and (unless @ai_agents_sound_when_watched
# says otherwise) never for a pane you are already looking at. Detached so the
# hook does not block the agent.
play_sound() {
  local state="$1" prev="$2" file player

  [ "$state" != "$prev" ] || return 0
  case "$state" in waiting|idle) ;; *) return 0 ;; esac

  get_opt "@ai_agents_sound" "off"
  [ "$REPLY" = "on" ] || return 0

  ai_default_sound "$state"
  get_opt "@ai_agents_sound_${state}" "$REPLY"
  file="$REPLY"
  [ -n "$file" ] && [ -r "$file" ] || return 0

  get_opt "@ai_agents_sound_when_watched" "off"
  if [ "$REPLY" != "on" ]; then
    ai_pane_watched "$PANE" && return 0
  fi

  get_opt "@ai_agents_sound_player" ""
  player="$REPLY"
  if [ -z "$player" ]; then
    ai_sound_player || return 0
    player="$REPLY"
  fi

  # Unquoted on purpose: the option may carry flags (paplay --volume=30000).
  ( $player "$file" >/dev/null 2>&1 & )
}

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./helpers.sh
. "$CURRENT_DIR/helpers.sh"

PANE="${TMUX_PANE:-}"
CLEAR=0

while [ $# -gt 0 ]; do
  case "$1" in
    --pane)  PANE="$2"; shift 2 ;;
    --clear) CLEAR=1; shift ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) break ;;
  esac
done

# Outside tmux there is no pane to report on and nothing to do, so an agent
# started elsewhere (an IDE, a plain terminal) is not a hook failure. Inside
# tmux a missing pane is a real problem, and worth saying so.
if [ -z "$PANE" ]; then
  [ -z "${TMUX:-}" ] && exit 0
  echo "tmux-ai-agents: no TMUX_PANE, use --pane" >&2
  exit 1
fi

# One show-options round trip instead of one per option read below.
ai_preload_options

STATE_DIR="$(ai_state_dir)"
mkdir -p "$STATE_DIR" 2>/dev/null
FILE="$STATE_DIR/$PANE"

if [ "$CLEAR" -eq 1 ]; then
  rm -f "$FILE"
  rm -f "$STATE_DIR/.status.cache"
  exit 0
fi

AGENT="${1:-}"
STATE="${2:-busy}"
[ -n "$AGENT" ] || { echo "tmux-ai-agents: missing agent name" >&2; exit 1; }

case "$STATE" in
  busy|idle|waiting) ;;
  *) echo "tmux-ai-agents: invalid state '$STATE'" >&2; exit 1 ;;
esac

# The previous state has to be read before overwriting it: it is what tells a
# real transition apart from a hook firing twice on the same state.
PREV=""
if [ -r "$FILE" ]; then
  IFS=$'\t' read -r _ PREV _ < "$FILE" || PREV=""
fi

printf '%s\t%s\t%s\n' "$AGENT" "$STATE" "$(date +%s)" > "$FILE"
# Invalidate the cache so the change shows up on the next refresh.
rm -f "$STATE_DIR/.status.cache"

play_sound "$STATE" "$PREV"

# Redraw the bar right away (optional, but you can tell the difference).
if [ -n "${TMUX:-}" ]; then
  tmux refresh-client -S 2>/dev/null || true
fi
