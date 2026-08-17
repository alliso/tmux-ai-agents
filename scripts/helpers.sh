#!/usr/bin/env bash
# Helpers compartidos por tmux-ai-agents.
# Compatible con bash 3.2 (macOS): sin arrays asociativos.
#
# Nota de rendimiento: cada llamada a `tmux` es una IPC con el servidor y en
# una barra que se refresca cada pocos segundos suman. Por eso las opciones se
# precargan de un tirón y los valores por defecto se devuelven en $REPLY en
# lugar de por stdout (que obligaría a un subshell por consulta).

AI_OPTS_LOADED=0

# Vuelca todas las opciones globales y las convierte en variables AIOPT_*.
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

# get_opt <opción> <default> -> resultado en $REPLY (sin forks)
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

# Variante que imprime, para uso puntual fuera de bucles calientes.
get_tmux_option() {
  get_opt "$1" "${2-}"
  printf '%s' "$REPLY"
}

set_tmux_option() {
  tmux set-option -gq "$1" "$2"
}

ai_state_dir() {
  local uid="${EUID:-$(id -u)}"
  get_opt "@ai_agents_state_dir" "${TMPDIR:-/tmp}/tmux-ai-agents-${uid}"
  printf '%s' "${REPLY%/}"
}

file_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0
}

# Lista de agentes por defecto (orden = orden de aparición en la barra).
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

# Patrón ERE comparado contra los basenames de los primeros campos de la
# línea de comandos de cada proceso descendiente del pane.
ai_default_pattern() {
  case "$1" in
    claude) REPLY='(^| )claude(-code)?( |$)' ;;
    cursor) REPLY='(^| )cursor-agent( |$)' ;;
    *)      REPLY="(^| )$1( |\$)" ;;
  esac
}
