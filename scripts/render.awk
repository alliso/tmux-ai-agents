#!/usr/bin/awk -f
#
# Input (TSV, one record per line):
#   C <key> <value>                       configuration
#   A <name> <icon> <label> <regex>       agent definition (order = priority)
#   P <pane_id> <session> <window> <pid>  live pane
#   S <pane_id> <agent> <state> <ts>      state reported by a hook
#   X <pid> <ppid> <args>                 process table
#
# Output: a single line ready for tmux's status-left/right. Entries are grouped
# by tmux session (one per session running agents) rather than by agent type:
# what you want to know at a glance is which session is waiting for you. The
# icon comes from the agent, the name is the session's.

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

# ---------------------------------------------------------------- utilities

function basename(p,   n, parts) {
  n = split(p, parts, "/")
  return parts[n]
}

# Builds a "probe" string from the basenames of the command's first fields, so
# that `node /opt/x/claude --foo` matches just like `/usr/bin/claude` does.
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

# Index of the agent within the configured list, or 0 if it is not there.
function agent_index(name,   k) {
  for (k = 1; k <= nagents; k++)
    if (aname[k] == name) return k
  return 0
}

# Walks the pane_pid and its descendants (down to max_depth) looking for an
# agent. Returns its index, or 0 if there is none.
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

# Records a pane under its session, keeping the most "urgent" state when
# several panes of the same window are running an agent.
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

  # The session icon comes from its most urgent agent; on a tie, from whichever
  # comes first in @ai_agents_list.
  if (sicon_ai[si] == 0 || rank(state) > sbrank[si] ||
      (rank(state) == sbrank[si] && ai < sicon_ai[si])) {
    sicon_ai[si] = ai
    sbrank[si] = rank(state)
  }
}

# Literal token substitution (avoids sub/gsub's escaping of &).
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
      if (ai == 0) continue          # hook for an agent outside the list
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

  # Worst state of each session: it colors the name and decides the order in
  # which sessions show up on the bar.
  for (si = 1; si <= nsess; si++) {
    nw = split(wlist[si], wins, " ")
    worst = "idle"
    for (j = 1; j <= nw; j++)
      if (rank(wstate[si SUBSEP wins[j]]) > rank(worst)) worst = wstate[si SUBSEP wins[j]]
    sworst[si] = worst
    ord[si] = si
  }

  # Whatever demands attention comes first (red > yellow > blue > green); on a
  # tie, alphabetically, so the bar does not jump around between refreshes.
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
