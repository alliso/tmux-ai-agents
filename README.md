# tmux-ai-agents

Muestra en la barra de tmux qué sesiones tienen agentes de IA corriendo, en qué
ventanas y en qué estado.

```
… ▲ dotfiles 1 3  ◆ work 2 │ 14:32
    └ amarillo = trabajando
      verde    = terminó, esperando turno
      rojo     = te está esperando (permiso, pregunta)
      azul     = detectado por proceso, sin hooks
```

Una entrada por **sesión** de tmux con agentes, no por tipo de agente: lo que
quieres saber de un vistazo es cuál de tus cuatro sesiones te está esperando.
El nombre es el de la sesión y el icono lo aporta el agente; los números son
las ventanas, cada una con su propio color.

Las sesiones se ordenan por urgencia (rojo, amarillo, azul, verde), así que lo
que reclama atención sale siempre primero. A igual urgencia, orden alfabético,
para que la barra no baile entre refrescos.

Dos mecanismos complementarios:

- **Detección por proceso** — recorre los descendientes de cada pane buscando
  binarios conocidos. Funciona sin configurar nada, pero solo sabe decir "está
  vivo" (azul).
- **Estado por hooks** — el agente escribe su estado en un fichero por pane.
  Es lo que te da el amarillo/verde/rojo, que es la señal útil: de un vistazo
  ves cuál de las cuatro sesiones te está esperando.

## Instalación

Con [TPM](https://github.com/tmux-plugins/tpm), en `~/.tmux.conf`:

```tmux
set -g @plugin 'tu-usuario/tmux-ai-agents'

set -g status-interval 5
set -g status-right-length 100
set -g status-right '#{ai_agents} │ %H:%M '

run '~/.tmux/plugins/tpm/tpm'
```

`prefix + I` para instalar. El placeholder `#{ai_agents}` funciona tanto en
`status-right` como en `status-left`.

Sin TPM:

```bash
git clone https://github.com/tu-usuario/tmux-ai-agents ~/.tmux/plugins/tmux-ai-agents
echo "run-shell ~/.tmux/plugins/tmux-ai-agents/ai_agents.tmux" >> ~/.tmux.conf
tmux source-file ~/.tmux.conf
```

Requisitos: tmux 3.0+, bash, awk, ps. Funciona en Linux y macOS (incluido el
bash 3.2 que trae Apple).

## Estado real vía hooks

### Claude Code

Fusiona `hooks/claude-code.settings.json` con tu `~/.claude/settings.json`. El
resumen de lo que hace cada hook:

| Evento | Estado |
|---|---|
| `SessionStart` | `idle` |
| `UserPromptSubmit` | `busy` |
| `Notification` | `waiting` |
| `Stop` | `idle` |
| `SessionEnd` | limpia el pane |

Los hooks heredan `$TMUX_PANE` del proceso que lanzaste dentro de tmux, así que
no hay que pasarle nada.

### Otros agentes

Cualquier cosa que pueda ejecutar un comando sirve. La CLI es:

```bash
scripts/hook_state.sh <agente> busy|idle|waiting
scripts/hook_state.sh --clear
scripts/hook_state.sh --pane %5 claude busy   # si no hay $TMUX_PANE
```

Si tu agente tiene un flag de notificación (aider con `--notifications-command`,
codex con `notify` en `~/.codex/config.toml`), engánchalo ahí para conseguir al
menos el estado `waiting`.

Para agentes sin hooks, un wrapper en tu `.zshrc`/`.bashrc` te da presencia
fiable sin depender de `ps`:

```bash
ai() {
  local agent="$1"; shift
  local h=~/.tmux/plugins/tmux-ai-agents/scripts/hook_state.sh
  "$h" "$agent" busy
  command "$agent" "$@"
  "$h" --clear
}
# uso: ai aider --model sonnet
```

## Opciones

Todas se ponen con `set -g @opcion 'valor'` antes del `run` de TPM.

| Opción | Default | Qué hace |
|---|---|---|
| `@ai_agents_list` | `claude codex aider opencode gemini cursor goose crush` | Agentes a vigilar; el orden desempata qué icono usa una sesión con varios |
| `@ai_agents_separator` | `␣␣` | Separador entre sesiones |
| `@ai_agents_template` | `#{agents}` | Envoltorio; útil para corchetes o padding |
| `@ai_agents_empty_text` | *(vacío)* | Qué mostrar si no hay ningún agente |
| `@ai_agents_show_label` | `on` | Mostrar el nombre de la sesión junto al icono |
| `@ai_agents_show_windows` | `on` | Listar los números de ventana |
| `@ai_agents_color_busy` | `yellow` | Trabajando |
| `@ai_agents_color_idle` | `green` | Libre |
| `@ai_agents_color_waiting` | `red` | Requiere tu atención |
| `@ai_agents_color_unknown` | `blue` | Detectado por proceso, sin hooks |
| `@ai_agents_ps_detect` | `on` | Detección por proceso; ponlo en `off` si solo quieres hooks |
| `@ai_agents_max_depth` | `4` | Profundidad del recorrido de descendientes |
| `@ai_agents_busy_timeout` | `0` | Segundos tras los cuales un `busy` huérfano pasa a `idle` (`0` = nunca) |
| `@ai_agents_cache_ttl` | `2` | Segundos de caché del render |
| `@ai_agents_state_dir` | `$TMPDIR/tmux-ai-agents-$UID` | Dónde viven los ficheros de estado |

Personalización por agente: `@ai_agents_icon_<nombre>`,
`@ai_agents_label_<nombre>`, `@ai_agents_pattern_<nombre>`.

Ejemplo minimalista, solo iconos de colores sin texto:

```tmux
set -g @ai_agents_show_label 'off'
set -g @ai_agents_show_windows 'off'
set -g @ai_agents_separator ' '
```

## Añadir un agente que no viene de serie

```tmux
set -g @ai_agents_list 'claude aider miagente'
set -g @ai_agents_icon_miagente '⬢'
set -g @ai_agents_pattern_miagente '(^| )mi-agente-cli( |$)'
```

El patrón es una regex ERE que se compara contra los *basenames* de los tres
primeros campos de la línea de comandos. Eso hace que `node /opt/x/claude` case
igual que `/usr/local/bin/claude`, y que `vim CLAUDE.md` no case.

Para ver qué buscar:

```bash
ps axo pid=,ppid=,args= | grep -i mi-agente
```

## Rendimiento

`#()` bloquea el dibujado de la barra mientras corre, así que el render está
optimizado a conciencia: una sola llamada a `tmux show-options`, una sola a
`ps`, y todo el procesado en un único proceso `awk`. Sale en torno a 20 ms, y
con `@ai_agents_cache_ttl` los refrescos intermedios son un `cat`.

Cuando un hook cambia el estado, invalida la caché y hace `refresh-client -S`,
así que los cambios importantes se ven al instante aunque el TTL no haya
expirado.

## Problemas típicos

**No aparece nada.** Comprueba que el script devuelve algo por su cuenta:

```bash
~/.tmux/plugins/tmux-ai-agents/scripts/agents.sh; echo
```

Si sale vacío pero tienes un agente abierto, mira si el patrón encaja con lo
que ves en `ps axo pid=,ppid=,args= | grep -i claude`. Las instalaciones vía
npm a veces aparecen como `node …/cli.js` sin la palabra `claude`; en ese caso
ajusta `@ai_agents_pattern_claude` o tira de hooks, que no dependen de `ps`.

**Se queda en amarillo para siempre.** Un agente que muere a media faena deja
su `busy` colgado. Pon `@ai_agents_busy_timeout '600'`.

**Los colores no se aplican.** La barra tiene que estar en modo que interprete
`#[fg=…]`; si usas un tema que sobrescribe `status-right` después de cargar el
plugin, carga este `run` al final.

## Licencia

MIT.
