# tmux-ai-agents

Shows which tmux sessions have AI agents running, in which windows, and in what
state.

```
… ▲ dotfiles 1 3  ◆ work 2 │ 14:32
    └ yellow = working
      green  = done, waiting for your turn
      red    = waiting on you (permission, question)
      blue   = detected by process, no hooks
```

One entry per tmux **session** running agents, not per agent type: what you
want to know at a glance is which of your sessions is waiting for you. The name
is the session's and the icon comes from the agent; the numbers are the
windows, each with its own color.

Sessions are sorted by urgency (red, yellow, blue, green), so whatever needs
attention always comes first. Ties are broken alphabetically, so the bar does
not jump around between refreshes.

Two complementary mechanisms:

- **Process detection** — walks the descendants of every pane looking for known
  binaries. Works with no setup at all, but can only tell you "it's alive"
  (blue).
- **Hook-reported state** — the agent writes its state to a per-pane file. This
  is what gives you yellow/green/red, which is the useful signal: at a glance
  you see which of your four sessions is waiting for you.

## Installation

With [TPM](https://github.com/tmux-plugins/tpm), in `~/.tmux.conf`:

```tmux
set -g @plugin 'alliso/tmux-ai-agents'

set -g status-interval 5
set -g status-right-length 100
set -g status-right '#{ai_agents} │ %H:%M '

run '~/.tmux/plugins/tpm/tpm'
```

`prefix + I` to install. The `#{ai_agents}` placeholder works in both
`status-right` and `status-left`.

Without TPM:

```bash
git clone https://github.com/alliso/tmux-ai-agents ~/.tmux/plugins/tmux-ai-agents
echo "run-shell ~/.tmux/plugins/tmux-ai-agents/ai_agents.tmux" >> ~/.tmux.conf
tmux source-file ~/.tmux.conf
```

The `run-shell` line has to come *after* your `status-right`, since the plugin
interpolates the placeholder over the value already set.

Requirements: tmux 3.0+, bash, awk, ps. Works on Linux and macOS (including the
bash 3.2 Apple ships).

## Real state through hooks

### Claude Code

Merge `hooks/claude-code.settings.json` into your `~/.claude/settings.json`.
What each hook does:

| Event | State |
|---|---|
| `SessionStart` | `idle` |
| `UserPromptSubmit` | `busy` |
| `Notification` | `waiting` |
| `Stop` | `idle` |
| `SessionEnd` | clears the pane |

Hooks inherit `$TMUX_PANE` from the process you launched inside tmux, so there
is nothing to pass along. The same config is safe to keep in your global
settings: run the agent outside tmux and the hooks exit quietly instead of
reporting an error.

### Other agents

Anything that can run a command will do. The CLI is:

```bash
scripts/hook_state.sh <agent> busy|idle|waiting
scripts/hook_state.sh --clear
scripts/hook_state.sh --pane %5 claude busy   # when $TMUX_PANE is missing
```

If your agent has a notification flag (aider with `--notifications-command`,
codex with `notify` in `~/.codex/config.toml`), hook it up there to get at least
the `waiting` state.

For agents without hooks, a wrapper in your `.zshrc`/`.bashrc` gives you
reliable presence without depending on `ps`:

```bash
ai() {
  local agent="$1"; shift
  local h=~/.tmux/plugins/tmux-ai-agents/scripts/hook_state.sh
  "$h" "$agent" busy
  command "$agent" "$@"
  "$h" --clear
}
# usage: ai aider --model sonnet
```

## Notification sounds

Off by default. Turn them on with:

```tmux
set -g @ai_agents_sound 'on'
```

From then on a state change into `waiting` plays one sound and a change into
`idle` plays a different one, so you can tell "it needs me" from "it's done"
without looking. `busy` never plays anything.

Two rules keep it from becoming noise:

- **Only real transitions.** A hook firing twice on the same state plays once.
- **Only for panes you are not watching.** If the pane is the active one, of
  the active window, of an attached session, it stays quiet — you are already
  looking at it. Set `@ai_agents_sound_when_watched 'on'` if you would rather
  hear it regardless.

This rides on the same hooks as the colors, so anything that reports state gets
sounds for free.

| Option | Default | What it does |
|---|---|---|
| `@ai_agents_sound` | `off` | Master switch |
| `@ai_agents_sound_waiting` | `Submarine.aiff` / `dialog-information.oga` | Sound when the agent needs you |
| `@ai_agents_sound_idle` | `Glass.aiff` / `complete.oga` | Sound when it is done |
| `@ai_agents_sound_when_watched` | `off` | Play even for the pane you are looking at |
| `@ai_agents_sound_player` | *(autodetected)* | Command to play a file; may carry flags |

The defaults are macOS system sounds, falling back to the freedesktop set on
everything else. Point them anywhere you like, and set one to an empty string to
silence just that transition:

```tmux
set -g @ai_agents_sound_idle ''
set -g @ai_agents_sound_waiting ~/sounds/ping.wav
```

The player is autodetected among `afplay`, `paplay`, `aplay` and `play`. Set it
yourself when you want different flags:

```tmux
set -g @ai_agents_sound_player 'paplay --volume=30000'
```

It runs detached, so the agent never waits on audio.

## Options

All of them go through `set -g @option 'value'`, before TPM's `run`.

| Option | Default | What it does |
|---|---|---|
| `@ai_agents_list` | `claude codex aider opencode gemini cursor goose crush` | Agents to watch; the order breaks ties for the icon of a session running several |
| `@ai_agents_separator` | `␣␣` | Separator between sessions |
| `@ai_agents_template` | `#{agents}` | Wrapper; handy for brackets or padding |
| `@ai_agents_empty_text` | *(empty)* | What to show when no agent is running |
| `@ai_agents_show_label` | `on` | Show the session name next to the icon |
| `@ai_agents_show_windows` | `on` | List the window numbers |
| `@ai_agents_color_busy` | `yellow` | Working |
| `@ai_agents_color_idle` | `green` | Free |
| `@ai_agents_color_waiting` | `red` | Needs your attention |
| `@ai_agents_color_unknown` | `blue` | Detected by process, no hooks |
| `@ai_agents_ps_detect` | `on` | Process detection; set it to `off` for hooks only |
| `@ai_agents_max_depth` | `4` | Depth of the descendant walk |
| `@ai_agents_busy_timeout` | `0` | Seconds after which an orphaned `busy` turns `idle` (`0` = never) |
| `@ai_agents_cache_ttl` | `2` | Seconds the render is cached for |
| `@ai_agents_sound` | `off` | Notification sounds; see the section above |
| `@ai_agents_state_dir` | `$TMPDIR/tmux-ai-agents-$UID` | Where the state files live |

Per-agent customization: `@ai_agents_icon_<name>`, `@ai_agents_label_<name>`,
`@ai_agents_pattern_<name>`.

A minimal setup, colored icons only, no text:

```tmux
set -g @ai_agents_show_label 'off'
set -g @ai_agents_show_windows 'off'
set -g @ai_agents_separator ' '
```

## Adding an agent that isn't built in

```tmux
set -g @ai_agents_list 'claude aider myagent'
set -g @ai_agents_icon_myagent '⬢'
set -g @ai_agents_pattern_myagent '(^| )my-agent-cli( |$)'
```

The pattern is an ERE regex matched against the *basenames* of the first three
fields of the command line. That makes `node /opt/x/claude` match just like
`/usr/local/bin/claude` does, while `vim CLAUDE.md` does not.

To find out what to look for:

```bash
ps axo pid=,ppid=,args= | grep -i my-agent
```

## Performance

`#()` blocks the bar from drawing while it runs, so the render is deliberately
tuned: a single `tmux show-options` call, a single `ps`, and all the processing
in one `awk`. It lands around 20 ms, and with `@ai_agents_cache_ttl` the
refreshes in between are just a `cat`.

When a hook changes the state it invalidates the cache and issues a
`refresh-client -S`, so the changes that matter show up instantly even if the
TTL has not expired yet.

## Common problems

**Nothing shows up.** Check that the script returns something on its own:

```bash
~/.tmux/plugins/tmux-ai-agents/scripts/agents.sh; echo
```

If it comes back empty while you do have an agent open, see whether the pattern
matches what you get from `ps axo pid=,ppid=,args= | grep -i claude`. npm
installs sometimes show up as `node …/cli.js`, without the word `claude`
anywhere; in that case tweak `@ai_agents_pattern_claude` or lean on hooks, which
do not depend on `ps` at all.

**It stays yellow forever.** An agent that dies mid-task leaves its `busy`
hanging. Set `@ai_agents_busy_timeout '600'`.

**Colors are not applied.** The bar has to be in a mode that interprets
`#[fg=…]`; if you use a theme that overwrites `status-right` after the plugin
loads, put this `run` last.

## License

MIT.
