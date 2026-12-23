# How it works

For anyone who wants to check a claim in the README, change something, or work out why a light was wrong. Names in `code` are in `src/`.

- [Where the state comes from](#where-the-state-comes-from)
- [From state to light](#from-state-to-light)
- [Background commands, and when a dev server stops counting](#background-commands-and-when-a-dev-server-stops-counting)
- [What counts as having looked](#what-counts-as-having-looked)
- [Finding the window](#finding-the-window)
- [What it costs](#what-it-costs)
- [What the audit counts](#what-the-audit-counts)
- [A ring for anything](#a-ring-for-anything)
- [Settings](#settings)
- [When a light is wrong](#when-a-light-is-wrong)
- [Easter eggs](#easter-eggs)
- [The source, file by file](#the-source-file-by-file)

## Where the state comes from

Claude Code keeps one small file per running session, `~/.claude/sessions/<pid>.json`, and rewrites it whenever the session's status changes. `claude agents --json` prints the same thing; it is the documented way to read session state from outside. Detroit Ring looks at the files every 0.4 s, because the command takes about a second to run.

A file only counts while its process is alive and is the same process that wrote it (start times are compared, since a killed session leaves its file behind and the number can be reused). If a file is caught half-written, the last good reading stands for up to 3 s.

Sessions started with their own `CLAUDE_CONFIG_DIR` are found too: every few seconds the app looks at the environment of running `claude` processes for folders it does not know yet. macOS hands over a process's whole environment at once; the variables in `Processes.wanted` are kept, and the rest is skipped.

No ring: `claude -p` and SDK runs, and a session started from inside another session.

## From state to light

`Decide.swift` holds the whole decision, as a pure function that the tests drive through hours of made-up events.

| Claude Code says | Ring | Notes |
|---|---|---|
| `busy` | blue | includes the time subagents still run after the reply ended |
| `shell` | blue | the reply ended, commands in the background go on; see the next section for the exception |
| `waiting` | amber | at once |
| `idle`, after work | green | after 2 s without new work, so a pause between two steps does not flash |
| `idle`, last message is an API error | red | read from the transcript |
| `idle`, after Esc | dim | you stopped it, there is nothing to report. The same after a command like `/clear` |
| `idle`, and the transcript cannot be read | green | the work is over; whether by itself, by Esc or by an error is not known, and the card says so |
| any of these, but suspended with Ctrl-Z | dim | nothing goes on in it until you type `fg`, and the card says so |
| anything else | dim | the card names the unknown word; `claude agents --json` is asked for a second opinion, at most every 5 s |

That `busy` really covers the subagents is what everything here rests on, so it was checked on real work: 28 sessions over five hours, some 25,000 lines written to subagents' transcripts, and not one of them while the status said `idle` or `shell`.

Green and red stay until you have looked, also across a restart of the app. A dialog, or a moment in which the status cannot be read, covers a result you have not seen; it does not take it away. A session that was already at rest when the app first saw it is dim: whatever it finished, it finished before anyone was watching.

The small lights around a ring are subagents whose transcript moved in the last 90 seconds and, once the reply is over, background commands; up to six. (While Claude is busy, a command in the background looks just like the one it is waiting for, so commands are not counted then.) They mean "something else is going on in there", not an exact count.

## Background commands, and when a dev server stops counting

While the status is `shell`, the app looks at the session's direct children that lead a process group of their own, which is how Claude Code starts every command. MCP servers and other helpers stay in Claude's group, so they never count. Hooks and status lines get a group too, but are gone within seconds: a child without the shell Claude Code wraps commands in counts only after 5 s.

A command is work, and the ring is blue, unless it is a **service**: it listens on a TCP port or is a known watcher, **and** its whole process tree has used less than 3% of one core over the last 30 seconds. A test run that starts its own server is busy, so it stays work. A service that uses more than 25% for a whole window turns the ring blue again; when it calms down, the light from before comes back, and what you had already seen stays seen. When only services are left, the turn is over: the ring turns green and keeps a light.

Known watchers are commands that sit there until you stop them: `tail -f`, `tsc --watch`, `nodemon`, `npm run dev`, `cargo watch` and their like. A command that watches *for an end* is work, since that end is what you are waiting for: `gh run watch`, `kubectl rollout status --watch`, `tail -f log | grep -m1 done`. So is one that may or may not end by itself, like `docker compose up` or `kubectl logs -f`: in doubt a command is work, because blue for too long is better than green too early. The list is `isWatcher` in `Leftovers.swift`.

The limits of that: a job that really waits for something for 30 quiet seconds while listening on a port will look finished, and a long-lived command that neither listens nor is on the list keeps the ring blue. The card always says what is still up.

## What counts as having looked

Clicking the ring, reaching it with ⌃⌥D, or sending that session another message. Also reading it where it is: if its tab is in front for about a second and a half while you are at the keyboard. That last one works in Terminal, iTerm2 and Ghostty (1.4 or later), and only once you have allowed Detroit Ring to control them.

## Finding the window

A click walks up from the session's process through its parents until it reaches an app that owns windows, noting the terminal devices on the way. Inside tmux it asks the server which client shows that pane, selects the pane, and carries on from the client.

Then, by terminal:

- **Terminal, iTerm2, Ghostty**: asked through AppleScript which window and tab has that device. The window is raised on its own, so the terminal's other windows stay where they are. Ghostty can answer that since 1.4; an older one just comes forward.
- **WezTerm**: asked through its command-line tool, which can choose a tab but not a window. WezTerm and the system both number windows in the order they were opened, so the third of one is the third of the other. With one of them in the Dock or on another desktop that no longer adds up, and only the app comes forward.
- **kitty**: asked through `kitten @`, which needs `allow_remote_control` and `listen_on` in its config.
- **Anything else**: the app is brought forward.

From a script, `detroit-ring jump <pid>` does the same for any process: its window comes forward, or a line says why not and the exit code is 1.

*Hide all terminal windows* hides the windows of Terminal one by one, so that a click brings back a single one, and every other terminal as a whole.

If there is no window (a session over ssh, or one that lives in the background), the ring shakes its head and the card says so. If macOS has not been told that Detroit Ring may control the terminal, the card says where to allow it.

## What it costs

A turning ring drawn the plain way is thirty new pictures a second for as long as anyone is working. Here each look (state, mark, screen resolution) is drawn once, as one full loop on a single sheet, and Core Animation plays that sheet while the app sleeps. Only changes are drawn live: a fade, the flash of a finished turn, an easter egg.

Five rings on macOS 26, measured over 20 s in a virtual machine: 0.7% of one core, against 14% for the same rings drawn live. On a real Mac in daily use, with thirteen sessions, every change and every look at the files included, it was 2% on a quiet afternoon and 3.4% on a busy one. Memory is about 50 MB. All of these numbers are the app's own process; what the system spends on playing the sheets is not in them, and has not been measured.

## What the audit counts

`detroit-ring audit` reads the transcripts of the last days. A turn was *not over* if a subagent or a background command was still running when Claude stopped talking, and finished later by itself. Left out are known watchers (the list above), whatever was stopped or killed, and work whose end was never recorded, so the number is rather too low than too high. It counts stops, not tasks: subagents that come back one after another can each make Claude speak, and stop, once more while the others are still at work. *How much longer* runs to the end of the last of them. *Waited for you* is the time from a turn that was over to your next message.

## A ring for anything

A ring is one JSON file in `~/.detroit-ring/rings/`:

```json
{"state": "working", "title": "Training run 7", "detail": "epoch 3 of 20", "pid": 4242}
```

| Field | |
|---|---|
| `state` | `working`, `waiting`, `done`, `error` or `idle` |
| `title`, `detail` | the card's first and last line |
| `pid` | the process behind it: the ring goes away with it, and a click looks for its window. Without one, a file untouched for 6 hours is ignored |
| `ended` | `true`: this is the result, and you will not write this file again. The ring outlives the process then, for 24 hours at most; the file is deleted once you have looked |
| `mark` | `core` (default, lit from within), `aperture` (a second ring inside) or `none` |

Write to a temporary name and rename, so it is never read half-done. `detroit-ring run`, `set` and `clear` do all of this for you.

## Settings

Everything is in the right-click menu, with one exception:

```sh
# no rings for sessions started from these apps
defaults write com.detroitring.app ignoreApps -array md.obsidian
```

The strip shows 16 rings at most. With more sessions than that, the ones at rest give way first.

## When a light is wrong

`detroit-ring status` prints what the app reads: each session's status word, how long it has had it, background commands and their ports. It is made to be posted: folders and programs by name, no titles, no messages, no arguments of commands. And it is a single look, so it cannot tell a dev server at rest from one at work, which takes the app half a minute.

- **No ring for a session.** Is it in that list? If not, check `claude --version`: 2.1.145 is the oldest version that writes a status.
- **Blue for too long.** Look at `background` in that list, or at the card. That command is still running.
- **Clicks do nothing.** System Settings → Privacy & Security → Automation → Detroit Ring.
- **Coming from version 1?** It worked through hooks, and version 2 needs none. [What to remove, and in which order](../CHANGELOG.md#200).

## Easter eggs

Rare, brief, and never on a ring that needs you (only snow falls on all of them). Right-click → *Play one now*.

| | |
|---|---|
| <img src="egg-ra9.png" width="56" alt=""> | **rA9** scratched over a glitch |
| <img src="egg-coin.png" width="56" alt=""> | **The coin**, one flip |
| <img src="egg-scan.png" width="56" alt=""> | **A scan** running over the ring |
| <img src="egg-zen.png" width="56" alt=""> | **Ripples** in a garden |
| <img src="egg-paint.png" width="56" alt=""> | **A stroke of paint** |
| <img src="egg-companion.png" width="56" alt=""> | **A second light** that stays a while |
| <img src="egg-salvo.png" width="56" alt=""> | **Everyone is done**: a salute down the strip |
| <img src="egg-snow.png" width="56" alt=""> | **Snow** over all of it |

## The source, file by file

About 4,700 lines of Swift, no dependencies.

| | |
|---|---|
| `ClaudeSessions` `Transcript` `Processes` `Leftovers` | reading: status files, transcripts, the process table, background commands |
| `Decide` | the state machine, and who is next |
| `Terminals` | from a process to its window |
| `Ring` `Eggs` | the drawing, as a pure function of state and time |
| `Loop` | one turn of a ring, drawn once and played by the system |
| `Card` `Strip` | the words, the glass, the clicks |
| `App` | the loop that ties it together |
| `RingFiles` `CommandLineTool` `Audit` `Uninstall` | rings of your own, and the commands |
| `Extras` | an empty seam for private builds: rings from other sources, or a look at every tick |

`tests/run.sh` runs the unit tests and a whole-app run without a window. `tests/smoke.sh` starts the built app on a real desktop, `tests/terminals.sh` clicks its way through real terminals, `tests/install.sh` installs, updates and removes a release, and `tests/published.sh` does so with the published one, in the ways the README offers, after every release; these three are made for GitHub's throw-away machines. `tools/pictures.sh` redraws the pictures in the documentation (not those of the easter eggs), off screen, from the app's own views; the film at the top of the README is `tools/demo.swift`, and `tools/film.py` makes one file of its frames. The recording of a real screen below it is `tools/screen.sh`: the built app, Terminal windows and a mouse on one of GitHub's machines, with sessions that are made up; `tools/frames.swift` takes the pictures out of it for `tools/film.py`.
