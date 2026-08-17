#!/usr/bin/awk -f
#
# Entrada (TSV, un registro por línea):
#   C <clave> <valor>                     configuración
#   A <nombre> <icono> <etiqueta> <regex> definición de agente (orden = orden de salida)
#   P <pane_id> <window> <pane_pid>       pane vivo
#   S <pane_id> <agente> <estado> <ts>    estado reportado por hook
#   X <pid> <ppid> <args>                 tabla de procesos
#
# Salida: una línea lista para status-left/right de tmux.

BEGIN {
  FS = "\t"
  nagents = 0
  npanes  = 0
}

$1 == "C" { cfg[$2] = $3; next }
$1 == "A" { nagents++; aname[nagents] = $2; aicon[nagents] = $3
            alabel[nagents] = $4; apat[nagents] = $5; next }
$1 == "P" { npanes++; ppane[npanes] = $2; pwin[npanes] = $3; ppid[npanes] = $4; next }
$1 == "S" { sagent[$2] = $3; sstate[$2] = $4; sts[$2] = $5; next }
$1 == "X" { pargs[$2] = $4; kids[$3] = kids[$3] " " $2; next }

# ---------------------------------------------------------------- utilidades

function basename(p,   n, parts) {
  n = split(p, parts, "/")
  return parts[n]
}

# Construye una cadena "sonda" con los basenames de los primeros campos del
# comando, para que `node /opt/x/claude --foo` case igual que `/usr/bin/claude`.
function probe_of(pid,   f, n, i, out, tok) {
  if (!(pid in pargs)) return ""
  n = split(pargs[pid], f, " ")
  if (n > 3) n = 3
  out = ""
  for (i = 1; i <= n; i++) {
    tok = basename(f[i])
    if (tok == "") continue
    out = out " " tok
  }
  return out " "
}

# Recorre el pane_pid y sus descendientes (hasta max_depth) buscando un agente.
function detect(root,   stack, depth, top, cur, dep, pr, k, ch, nc, i, maxd, seen) {
  maxd = cfg["max_depth"] + 0
  if (maxd <= 0) maxd = 4
  top = 1; stack[1] = root; depth[1] = 0
  while (top > 0) {
    cur = stack[top]; dep = depth[top]; top--
    if (cur in seen) continue
    seen[cur] = 1
    pr = probe_of(cur)
    if (pr != "") {
      for (k = 1; k <= nagents; k++)
        if (pr ~ apat[k]) return aname[k]
    }
    if (dep < maxd && (cur in kids)) {
      nc = split(kids[cur], ch, " ")
      for (i = 1; i <= nc; i++) { top++; stack[top] = ch[i]; depth[top] = dep + 1 }
    }
  }
  return ""
}

function rank(state) {
  if (state == "waiting") return 3
  if (state == "busy")    return 2
  if (state == "unknown") return 1
  return 0   # idle
}

function color_of(state) {
  if (state == "waiting") return cfg["color_waiting"]
  if (state == "busy")    return cfg["color_busy"]
  if (state == "unknown") return cfg["color_unknown"]
  return cfg["color_idle"]
}

# Registra un pane bajo su agente, quedándose con el estado más "urgente"
# cuando varios panes de la misma ventana comparten agente.
function record(agent, win, state,   key) {
  key = agent SUBSEP win
  if (!(key in wstate)) {
    wlist[agent] = wlist[agent] " " win
    wstate[key] = state
  } else if (rank(state) > rank(wstate[key])) {
    wstate[key] = state
  }
}

# Sustitución literal de un token (evita el escapado de & de sub/gsub).
function subst(s, tok, val,   i) {
  i = index(s, tok)
  while (i > 0) {
    s = substr(s, 1, i - 1) val substr(s, i + length(tok))
    i = index(s, tok)
  }
  return s
}

# ---------------------------------------------------------------------- main

END {
  for (i = 1; i <= npanes; i++) {
    pane = ppane[i]
    if (pane in sagent) {
      st = sstate[pane]
      if (cfg["busy_timeout"] + 0 > 0 && st == "busy" &&
          (cfg["now"] + 0) - (sts[pane] + 0) > cfg["busy_timeout"] + 0)
        st = "idle"
      record(sagent[pane], pwin[i], st)
    } else if (cfg["ps_detect"] == "on") {
      found = detect(ppid[i])
      if (found != "") record(found, pwin[i], "unknown")
    }
  }

  out = ""
  for (k = 1; k <= nagents; k++) {
    name = aname[k]
    if (!(name in wlist)) continue

    nw = split(wlist[name], wins, " ")
    if (nw == 0) continue

    worst = "idle"
    for (j = 1; j <= nw; j++) {
      s = wstate[name SUBSEP wins[j]]
      if (rank(s) > rank(worst)) worst = s
    }

    seg = "#[fg=" color_of(worst) "]" aicon[k]
    if (cfg["show_label"] == "on") seg = seg " " alabel[k]
    seg = seg "#[default]"

    if (cfg["show_windows"] == "on") {
      for (j = 1; j <= nw; j++) {
        s = wstate[name SUBSEP wins[j]]
        seg = seg " #[fg=" color_of(s) "]" wins[j] "#[default]"
      }
    }

    if (out != "") out = out cfg["sep"]
    out = out seg
  }

  if (out == "") out = cfg["empty_text"]
  if (out != "") {
    out = subst(cfg["template"], "#{agents}", out)
    printf "%s", out
  }
}
