#!/usr/bin/awk -f
#
# Entrada (TSV, un registro por línea):
#   C <clave> <valor>                     configuración
#   A <nombre> <icono> <etiqueta> <regex> definición de agente (orden = prioridad)
#   P <pane_id> <sesión> <window> <pid>   pane vivo
#   S <pane_id> <agente> <estado> <ts>    estado reportado por hook
#   X <pid> <ppid> <args>                 tabla de procesos
#
# Salida: una línea lista para status-left/right de tmux. Se agrupa por sesión
# de tmux (una entrada por sesión con agentes), no por tipo de agente: lo que
# quieres saber de un vistazo es qué sesión te está esperando. El icono lo
# aporta el agente, el nombre es el de la sesión.

BEGIN {
  FS = "\t"
  nagents = 0
  npanes  = 0
  nsess   = 0
}

$1 == "C" { cfg[$2] = $3; next }
$1 == "A" { nagents++; aname[nagents] = $2; aicon[nagents] = $3
            alabel[nagents] = $4; apat[nagents] = $5; next }
$1 == "P" { npanes++; ppane[npanes] = $2; psess[npanes] = $3
            pwin[npanes] = $4; ppid[npanes] = $5; next }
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

# Índice del agente en la lista configurada, o 0 si no está.
function agent_index(name,   k) {
  for (k = 1; k <= nagents; k++)
    if (aname[k] == name) return k
  return 0
}

# Recorre el pane_pid y sus descendientes (hasta max_depth) buscando un agente.
# Devuelve su índice, o 0 si no hay ninguno.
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
        if (pr ~ apat[k]) return k
    }
    if (dep < maxd && (cur in kids)) {
      nc = split(kids[cur], ch, " ")
      for (i = 1; i <= nc; i++) { top++; stack[top] = ch[i]; depth[top] = dep + 1 }
    }
  }
  return 0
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

# Registra un pane bajo su sesión, quedándose con el estado más "urgente"
# cuando varios panes de la misma ventana llevan agente.
function record(sess, win, state, ai,   si, key) {
  if (!(sess in sidx)) {
    nsess++
    sidx[sess] = nsess
    sname[nsess] = sess
    sicon_ai[nsess] = 0
  }
  si = sidx[sess]

  key = si SUBSEP win
  if (!(key in wstate)) {
    wlist[si] = wlist[si] " " win
    wstate[key] = state
  } else if (rank(state) > rank(wstate[key])) {
    wstate[key] = state
  }

  # El icono de la sesión lo pone el agente más urgente; a igual urgencia,
  # el que venga antes en @ai_agents_list.
  if (sicon_ai[si] == 0 || rank(state) > sbrank[si] ||
      (rank(state) == sbrank[si] && ai < sicon_ai[si])) {
    sicon_ai[si] = ai
    sbrank[si] = rank(state)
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
      ai = agent_index(sagent[pane])
      if (ai == 0) continue          # hook de un agente fuera de la lista
      st = sstate[pane]
      if (cfg["busy_timeout"] + 0 > 0 && st == "busy" &&
          (cfg["now"] + 0) - (sts[pane] + 0) > cfg["busy_timeout"] + 0)
        st = "idle"
      record(psess[i], pwin[i], st, ai)
    } else if (cfg["ps_detect"] == "on") {
      ai = detect(ppid[i])
      if (ai > 0) record(psess[i], pwin[i], "unknown", ai)
    }
  }

  # Peor estado de cada sesión, que es lo que colorea el nombre y lo que
  # decide el orden en la barra.
  for (si = 1; si <= nsess; si++) {
    nw = split(wlist[si], wins, " ")
    worst = "idle"
    for (j = 1; j <= nw; j++)
      if (rank(wstate[si SUBSEP wins[j]]) > rank(worst)) worst = wstate[si SUBSEP wins[j]]
    sworst[si] = worst
    ord[si] = si
  }

  # Primero lo que reclama atención (rojo > amarillo > azul > verde); a igual
  # urgencia, alfabético, para que la barra no baile entre refrescos.
  for (i = 2; i <= nsess; i++) {
    cur = ord[i]
    for (j = i - 1; j >= 1; j--) {
      if (rank(sworst[ord[j]]) > rank(sworst[cur])) break
      if (rank(sworst[ord[j]]) == rank(sworst[cur]) && sname[ord[j]] <= sname[cur]) break
      ord[j + 1] = ord[j]
    }
    ord[j + 1] = cur
  }

  out = ""
  for (i = 1; i <= nsess; i++) {
    si = ord[i]
    nw = split(wlist[si], wins, " ")

    seg = "#[fg=" color_of(sworst[si]) "]" aicon[sicon_ai[si]]
    if (cfg["show_label"] == "on") seg = seg " " sname[si]
    seg = seg "#[default]"

    if (cfg["show_windows"] == "on") {
      for (j = 1; j <= nw; j++) {
        s = wstate[si SUBSEP wins[j]]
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
