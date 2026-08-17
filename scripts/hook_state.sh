#!/usr/bin/env bash
# Reporta el estado de un agente al plugin tmux-ai-agents.
#
#   hook_state.sh claude busy        # está trabajando
#   hook_state.sh claude idle        # terminó, esperando turno
#   hook_state.sh claude waiting     # necesita tu atención (permiso, pregunta)
#   hook_state.sh --clear            # el agente salió de este pane
#   hook_state.sh --pane %5 claude busy
#
# Usa $TMUX_PANE, que los agentes lanzados dentro de tmux heredan.

set -u

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./helpers.sh
. "$CURRENT_DIR/helpers.sh"

PANE="${TMUX_PANE:-}"
CLEAR=0

while [ $# -gt 0 ]; do
  case "$1" in
    --pane)  PANE="$2"; shift 2 ;;
    --clear) CLEAR=1; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) break ;;
  esac
done

[ -n "$PANE" ] || { echo "tmux-ai-agents: sin TMUX_PANE, usa --pane" >&2; exit 1; }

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
[ -n "$AGENT" ] || { echo "tmux-ai-agents: falta el nombre del agente" >&2; exit 1; }

case "$STATE" in
  busy|idle|waiting) ;;
  *) echo "tmux-ai-agents: estado inválido '$STATE'" >&2; exit 1 ;;
esac

printf '%s\t%s\t%s\n' "$AGENT" "$STATE" "$(date +%s)" > "$FILE"
# Invalida la caché para que el cambio se vea en el siguiente refresco.
rm -f "$STATE_DIR/.status.cache"

# Refresco inmediato de la barra (opcional pero se nota).
if [ -n "${TMUX:-}" ]; then
  tmux refresh-client -S 2>/dev/null || true
fi
