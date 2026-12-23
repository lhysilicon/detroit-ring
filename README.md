<h1 align="center">Detroit Ring</h1>

<p align="center">
  A ring of light for every Claude Code session, after the android LED in <i>Detroit: Become Human</i>.<br>
  <b>Green means the work is really done, not just the reply.</b>
</p>

<p align="center">
  <img src="docs/demo.webp" width="800" alt="A reply ends while two subagents are still working: the ring stays blue. When they are done it turns green. Another ring turns amber; a click brings exactly that terminal window forward.">
</p>

<p align="center">
  macOS 13 or later, Apple silicon and Intel · no hooks, no config changes, no network · <a href="README.zh-CN.md">中文</a>
</p>

```sh
curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/install.sh | bash
```

That is the whole setup: one app, and a `detroit-ring` command. Sessions that are already running get their rings at once, because Claude Code keeps a status file for each of them and the ring only has to read it.

macOS will ask whether Detroit Ring may send notifications and, at your first click on a ring, whether it may control your terminal, to bring that window forward. The lights work without either.

To update, run the same line again. The app never goes online, so it cannot tell you about a new version; GitHub can (Watch → Custom → Releases). `detroit-ring uninstall` puts the app in the Trash and removes its settings, login item and permission.

<details>
<summary>Homebrew, or by hand</summary>

```sh
brew tap lhysilicon/detroit-ring https://github.com/lhysilicon/detroit-ring
brew install --cask lhysilicon/detroit-ring/detroit-ring
```

By hand: download `DetroitRing.zip` from [Releases](https://github.com/lhysilicon/detroit-ring/releases/latest) and unzip it into Applications. The app is free and not notarized by Apple (that takes a paid account), so macOS blocks a copy downloaded in a browser. Open it once, then go to System Settings → Privacy & Security within the hour and click Open Anyway; or run `xattr -dr com.apple.quarantine /Applications/DetroitRing.app`. The other two ways need neither. To update, quit it and put the new one in its place.

Homebrew updates it with `brew upgrade --cask detroit-ring`, and puts the `detroit-ring` command where it puts all others. The one-line install links it into `~/.local/bin`, if that is on your PATH. Otherwise use `/Applications/DetroitRing.app/Contents/MacOS/DetroitRing` in its place (in `~/Applications`, if you may not write to `/Applications`).
</details>

## What the light says

| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;| The light | What it means |
|:-:|---|---|
| <img src="docs/ring-working.webp" width="56" alt="blue ring, turning"> | **Blue, turning** | Working. |
| <img src="docs/ring-lights.webp" width="56" alt="blue ring with two small lights circling it"> | **Blue, with small lights around it** | Working, with a small light for each subagent and, once the reply is over, for each background command; up to six. Claude may have finished talking; the work has not finished. |
| <img src="docs/ring-waiting.webp" width="56" alt="amber ring"> | **Amber** | Waiting for you: a permission, a question, a plan to approve. |
| <img src="docs/ring-done.webp" width="56" alt="green ring"> | **Green** | Done, background work included. It stays on until you have looked. |
| <img src="docs/ring-error.webp" width="56" alt="red ring"> | **Red** | Stopped by an API error. It stays on too. |
| <img src="docs/ring-idle.webp" width="56" alt="dim blue ring"> | **Dim** | At rest, and nothing new to see. |

In the game the light is only ever blue, yellow or red. Green is our addition: somebody had to tell you it is over.

## Why "really done" matters

Claude Code often stops talking while the subagents and commands it started are still running. A light that follows the conversation turns green right then, and you come back to work that is not there yet.

How often does that happen to you? This reads the transcripts on your Mac and counts:

```console
$ detroit-ring audit
Your last 7 days of Claude Code, read on this Mac and nowhere else:

     552   times Claude stopped talking
     386   times the work was not over: something was still running in the background (69%)
   8 min   is how much longer it typically took
   9 min   is how long a finished session typically waited for you

A light that turns green when the talking stops would have been wrong 386 times. This one waits.
```

One real week of heavy use; yours will differ. File watchers and `npm run dev` do not count, nor does anything that was stopped before it finished.

A dev server left running does not keep the ring blue for ever. Once it has done nothing but listen on its port for half a minute, the ring turns green and keeps one small light, and the card says `Still up: npm run dev (port 5173)`.

## Getting around

**Click a ring** and that session's window comes forward, ready to type in. Only that one, not every window of your terminal.

**Press ⌃⌥D** to go to whoever needs you next: first the one that has waited longest for an answer, then errors, then results you have not seen. Press again for the next. When nobody needs you, every ring says its name:

<p align="center"><img src="docs/names.webp" width="440" alt="Every ring with its session's title and state beside it"></p>

**Rest the pointer on a ring** for the line you would have switched windows to read: what it wants to run, what it asked, or how it ended.

<p align="center"><img src="docs/cards.webp" width="720" alt="Three cards: a command waiting for permission, a question, and the last line of a finished session"></p>

**Give anything a ring.** Blue while it runs, green if it worked, red if it did not:

```sh
detroit-ring run make test
detroit-ring set backup working "Nightly backup"   # in a script; at the end: set backup done
detroit-ring next                                  # the same as ⌃⌥D, for a key of your own
```

Drag the strip wherever you like. **Right-click** it for notifications, opening at login, hiding titles while you share your screen, and hiding or showing all terminal windows. If you know the game, leave the easter eggs on.

## Where a click lands

| Terminal | What a click brings up |
|---|---|
| Terminal, iTerm2, Ghostty 1.4 or later | the exact window and tab |
| WezTerm | the exact tab; the exact window too, as long as all of them are on this desktop |
| kitty | the same, if its config has `allow_remote_control` and `listen_on`; otherwise the app comes forward |
| tmux in any of these | the exact pane, in the right window |
| VS Code, Cursor, Zed, JetBrains, Warp, older Ghostty, others | the app comes forward; pick the tab yourself |

Terminal, iTerm2, Ghostty and tmux are tested on GitHub's Macs, WezTerm and kitty by hand on a real one. If a click lands in the wrong place, please say so.

If you told macOS that Detroit Ring may not control your terminal, the card says where to change that.

## What it reads and what it leaves alone

- It reads the status files Claude Code keeps in `~/.claude/sessions`, and the end of a session's transcript for its title and last line. A status it does not know is checked against `claude agents --json`; if that does not help, the ring goes dim and the card says why.
- It changes nothing of Claude Code's: no hooks, no `settings.json`, no wrapper around `claude`.
- It never goes online. There is no networking code in it, and no telemetry.
- It costs next to nothing: five turning rings take about 1% of one processor core, because each turn is drawn once and then played by the system.
- It needs Claude Code 2.1.145 or later (May 2026).
- Sessions run by scripts (`claude -p`, the SDK) and sessions inside other sessions get no ring.
- `detroit-ring uninstall` removes the app, its settings, its login item and its permission. (Installed with Homebrew? It does the rest and leaves the app to `brew uninstall`.)

## Building it yourself

The command-line tools are enough; there are no dependencies.

```sh
git clone https://github.com/lhysilicon/detroit-ring && cd detroit-ring
tests/run.sh && ./build.sh install
```

The Intel half of the app passes the same tests, but has not been seen on a real Intel Mac's screen yet.

[How it works](docs/HOW-IT-WORKS.md) explains each decision, the ring files, and where to change what. Issues and pull requests are welcome, above all "the light was wrong": attach the output of `detroit-ring status`. It names folders and programs, but holds no titles, messages or whole command lines.

## Credits

A fan project, drawn from scratch: no assets from the game. "Detroit: Become Human" is a trademark of Sony Interactive Entertainment Europe. Not affiliated with or endorsed by Sony, Quantic Dream or Anthropic. [MIT licence](LICENSE).
