# Detroit Ring — Manual

The README covers what it is and how to install it. This is the reference for how the ring
actually behaves: exact state semantics, timings, the background-shell probe, configuration,
troubleshooting, uninstall. Numbers here are the values in the source (`src/AppCore.swift`,
`Cfg`), not approximations.

## Contents

- [State semantics](#state-semantics)
- [Timings](#timings)
- [The background-shell probe](#the-background-shell-probe)
- [Notifications](#notifications)
- [Multiple sessions](#multiple-sessions)
- [Configuration](#configuration)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)
- [Verifying a build](#verifying-a-build)

## State semantics

| Ring | State | Meaning | Set by |
|---|---|---|---|
| 🔵 spinning | `working` | Claude is doing something: thinking, running tools — or a shell it spawned is still alive | hook events; also forced by the shell probe |
| 🟡 amber sweep | `waiting` | Claude needs you: a permission prompt or a blocking question | `Notification` hook (blocking types only) |
| 🟢 pulse → standby | `done` | The turn ended and no spawned shell is left running | `Stop` hook |
| 🔴 softened red | `error` | A non-shell tool genuinely failed (file edit, MCP call…) | `PostToolUseFailure` hook |
| ⚫ dim | `idle` | Session open but nothing happening for a while | timeout (see below) |

Priority rules, in plain terms:

- **Attention always wins.** `waiting` and `error` are never overridden by anything — not by the
  shell probe, not by easter eggs.
- **A live shell beats "done".** If the session still owns a running Bash-tool shell, a `done` or
  `idle` state is *displayed* as `working` (see [the probe](#the-background-shell-probe)).
- Ordinary shell-command failures (a grep with no matches, a failing test you asked for) do
  **not** flash red — only non-shell tool failures do. Red also auto-clears on the next
  working/done event.
- A session that ends mid-work (window closed, crash, `claude` killed, resume) removes its ring
  outright rather than faking a green finish.

## Timings

All in `src/AppCore.swift` (`Cfg`):

| Constant | Value | Effect |
|---|---|---|
| `notifyMinWorkSec` | 15 s | minimum *actual work* time (waiting excluded) before a done notification fires |
| `bannerConfirmSec` | 10 s | a turn-end "done" must stick this long (no new work, no live shell) before the notification + celebration |
| `doneIdleSec` | 180 s | bright-green hold after a finish, then the ring fades to dim standby |
| `workingIdleSec` | 900 s | a "working" ring whose session heartbeat froze this long degrades to idle — **not applied while a spawned shell is alive** (the shell is the heartbeat) |

## The background-shell probe

Claude Code's hooks fire at *turn* boundaries, but a turn can end while a background task —
`run_in_background` builds, test suites, deploys — is still running. Hooks alone would show a
lying green ✅ the moment the turn ends.

So each UI tick the app takes one snapshot of local process metadata (`sysctl KERN_PROC_ALL`)
and asks: does this session still own a live Bash-tool shell? Command lines are read only for
direct children of your own live sessions. A process counts only if **both** hold:

1. it is a **direct child** of that Claude Code session's process, and
2. its **command line** (argv only — environment blocks are never scanned, so an env var
   mentioning the path can't false-match) carries Claude Code's shell-wrapper fingerprint,
   `~/.claude/shell-snapshots/`.

MCP servers, `caffeinate`, hook interpreters and other long-lived children don't match. Verdicts
are cached per `(pid, start-time)` and long-lived children are never re-read, which keeps the
probe cheap: one snapshot per tick plus argv reads only for new candidate pids.

While a matching shell is alive: `done`/`idle` display as `working`, the tooltip appends
"· shell running", the done banner/notification hold off, and the 15-minute idle degrade is
suspended. `waiting`/`error` are never touched.

Honest edges (by design, not bugs):

- A **persistent** command Claude started (dev server, `tail -f`) keeps the ring working until
  you stop the command. The shell *is* alive; the ring refuses to guess.
- Only local processes are visible — work running in a cloud/remote agent can't be probed.
- No extra permissions involved: process metadata plus your own sessions' child command lines,
  nothing else.

## Notifications

A quiet macOS notification ("✅ *project* done · *duration*") fires when a turn's work really
finishes: at least 15 s of actual work, the done state stuck for 10 s, and no spawned shell left
alive. Short prompts and interrupted sessions never notify. Notifications come from the app
(ad-hoc signed), so macOS may ask once to allow them.

## Multiple sessions

One ring per live interactive session, stacked in a single draggable capsule (defaults top-right,
position remembered, clamped on-screen). Headless `claude -p` runs — pipelines, cron, automation
— are detected by their missing controlling terminal and get no ring. When the last session ends
the capsule hides entirely.

- **Left-click** a ring: raise that session's terminal window.
- **Drag** the capsule: move it anywhere; the spot survives restarts.

## Configuration

Everything lives in the right-click menu:

| Item | Effect |
|---|---|
| Hide / Show all terminal windows | one-click hide/show of your terminal app's windows |
| Easter eggs (ambient effects) | toggle the ambient *Detroit* moments |
| Preview an Easter egg | fire one immediately |
| Reset position | send the capsule back to the top-right |
| Quit Detroit Ring | exits; the LaunchAgent brings it back at next login |

There is no settings file. State files live in `~/.claude/ring/sessions/`, one JSON per live
session, written by the hook emitter and cleaned up as sessions end.

## Troubleshooting

**No ring appears for a new session.**
Hooks not wired, or the app isn't running. Check `python3 apply_hooks.py` was applied (look for
`ring-emit` entries in `~/.claude/settings.json`), then that the app is alive:
`pgrep -fl DetroitRing`. New hooks only affect sessions started *after* applying.

**The ring stays blue "forever".**
Almost always honest: the session still owns a live shell. Check with
`ps -o pid,ppid,command -U $USER | grep shell-snapshots`. A dev server or `tail -f` Claude
started counts as work until you stop it.

**A ring lingers after I closed the terminal.**
Session files carry the session's pid; a dead pid's ring is evicted on the next poll. If one ever
sticks, delete its file in `~/.claude/ring/sessions/`.

**No done notifications.**
Work under 15 s never notifies (by design). Otherwise check System Settings → Notifications →
Detroit Ring is allowed.

**Red ring but everything seems fine.**
Red means a non-shell tool genuinely failed and clears on the next activity. If you can reproduce
red from an ordinary failing shell command (e.g. a grep with no matches), that's a bug — please
open an issue with the command.

**macOS blocks the app on first launch.**
It's an ad-hoc signed local build: right-click → Open once, or System Settings → Privacy &
Security → Open Anyway.

## Uninstall

```bash
./install_launchagent.sh uninstall
rm -rf ~/Applications/DetroitRing.app
rm -rf ~/.claude/ring
cp settings.json.pre-ring-bak ~/.claude/settings.json   # or hand-delete the ring-emit lines
```

Nothing else is touched; there are no other install locations.

## Verifying a build

```bash
swiftc -O src/Ring.swift src/AppCore.swift src/main.swift -o /tmp/dr && /tmp/dr --selftest
python3 tools/test_emit.py
```

The self-test covers the display logic (including the shell-probe override table), the reducer
timeline, session eviction, pid-liveness, and a determinism oracle (same time in → identical
pixels out). `tools/test_emit.py` covers the emitter's decision logic. Note that `./build.sh`
runs both and then **installs** — it overwrites `~/Applications/DetroitRing.app` and
`~/.claude/ring/ring-emit` — so use the two commands above when you only want to verify.
