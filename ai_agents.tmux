#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./scripts/helpers.sh
. "$CURRENT_DIR/scripts/helpers.sh"

PLACEHOLDER="#{ai_agents}"
SCRIPT="#($CURRENT_DIR/scripts/agents.sh)"

do_interpolation() {
  local input="$1"
  printf '%s' "${input//$PLACEHOLDER/$SCRIPT}"
}

update_tmux_option() {
  local option="$1" value new
  value="$(get_tmux_option "$option")"
  new="$(do_interpolation "$value")"
  set_tmux_option "$option" "$new"
}

main() {
  mkdir -p "$(ai_state_dir)" 2>/dev/null
  update_tmux_option "status-right"
  update_tmux_option "status-left"
}

main
