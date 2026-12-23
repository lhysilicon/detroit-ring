<h1 align="center">Detroit Ring</h1>

<p align="center">
  A strip of light at the edge of your Mac's screen, with one ring for every Claude Code session,<br>
  after the android LED in <i>Detroit: Become Human</i>.<br>
  <b>Green: the work is over, not just the reply. Amber: it is waiting for you.</b>
</p>

<p align="center">
  <img src="docs/demo.webp" width="100%" alt="The top right corner of a Mac's screen. In a terminal, Claude says that checkout is fixed, and the prompt is back. But in the strip of light beside it two small lights still circle the first ring, one for each subagent still at work, and it stays blue. When they are done it turns green. Then the whole screen: another ring turns amber. The pointer rests on it, and a card says what that session wants to run. A click brings exactly that window forward; you press Return on Yes, and only then does it go on. Control-Option-D goes to the finished session, and its ring goes dim.">
</p>

<p align="center">
  <b>No hooks, no config changes, no network.</b> <a href="README.zh-CN.md">中文</a><br>
  macOS 13 or later, Apple silicon and Intel · Claude Code 2.1.145 or later<br>
  <sub>The film is staged: the strip is larger than life, and the light it throws on windows and desktop is not in the app. <a href="#getting-around">Here it is on a real screen.</a></sub>
</p>

In one heavy user's week, Claude stopped talking 552 times, and 386 times the work was still running. (Stops, not tasks: [how it counts](#done-talking-is-not-done-working).) Count your own week first. This installs nothing:

```sh
curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/audit.sh | bash
```

And this puts the rings on your screen:

```sh
curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/install.sh | bash
```

Sessions that are already running get theirs at once. Three things to know before you run it: the app is free and not notarized by Apple, but [you can check where it was built](#what-it-reads-and-what-it-leaves-alone); it opens at login only if you tick that in its right-click menu; and sessions on another machine or in a container get no ring.

<details>
<summary>Permissions, updates, uninstalling, Homebrew, or installing by hand</summary>

<br>

**What you get** is one app and a `detroit-ring` command.

**Permissions.** macOS will ask whether Detroit Ring may send notifications and, at your first click on a ring, whether it may control your terminal, to bring that window forward. The lights work without either.

**Updates.** Run the install line again. The app never goes online, so it cannot tell you about a new version; GitHub can (Watch → Custom → Releases).

**Uninstalling.** `detroit-ring uninstall` puts the app in the Trash and removes its settings, its login item and its permission to control your terminal. If you let it send notifications, macOS may keep its name in System Settings → Notifications. (Installed with Homebrew? It leaves the app itself to `brew uninstall`.)

**Homebrew.** It does not open the app for you: once it is installed, run `detroit-ring`, or open DetroitRing in Applications. `brew upgrade --cask detroit-ring` updates it.

```sh
brew tap lhysilicon/detroit-ring https://github.com/lhysilicon/detroit-ring
brew install --cask lhysilicon/detroit-ring/detroit-ring
```

**By hand.** Download `DetroitRing.zip` from [Releases](https://github.com/lhysilicon/detroit-ring/releases/latest) and unzip it into Applications. Notarizing takes a paid Apple account, which this app does not have, so macOS blocks a copy downloaded in a browser. Open it once, then go to System Settings → Privacy & Security within the hour and click Open Anyway; or run `xattr -dr com.apple.quarantine /Applications/DetroitRing.app`. The other two ways need neither. To update, quit it and put the new one in its place.

**If the command is not found.** The one-line install links it into `~/.local/bin`, if that is on your PATH; Homebrew puts it where it puts all others. Otherwise use `/Applications/DetroitRing.app/Contents/MacOS/DetroitRing` in its place (in `~/Applications`, if you may not write to `/Applications`).
</details>

## What the light says

<table>
  <tr>
    <td align="center" width="12%"><img src="docs/ring-working.webp" width="56" alt="blue ring, turning"></td>
    <td align="center" width="23%"><img src="docs/ring-lights.webp" width="56" alt="blue ring with two small lights circling it"></td>
    <td align="center" width="18%"><img src="docs/ring-waiting.webp" width="56" alt="amber ring"></td>
    <td align="center" width="19%"><img src="docs/ring-done.webp" width="56" alt="green ring"></td>
    <td align="center" width="15%"><img src="docs/ring-error.webp" width="56" alt="red ring"></td>
    <td align="center" width="13%"><img src="docs/ring-idle.webp" width="56" alt="dim blue ring"></td>
  </tr>
  <tr>
    <td align="center" valign="top"><b>Blue</b><br>Working.</td>
    <td align="center" valign="top"><b>Small lights</b><br>Subagents at work or, once they are back, background commands. Up to six.</td>
    <td align="center" valign="top"><b>Amber</b><br>Waiting for you: a permission, a question, a plan.</td>
    <td align="center" valign="top"><b>Green</b><br>Done, background work included. Stays on until you have looked.</td>
    <td align="center" valign="top"><b>Red</b><br>Stopped by an API error. Stays on too.</td>
    <td align="center" valign="top"><b>Dim</b><br>At rest, nothing new to see.</td>
  </tr>
</table>

Green comes two quiet seconds after the last of the work, so that a pause between two steps does not set it off. If it keeps a small light, a dev server or a file watcher is still up.

The small lights are a hint, not a count: a subagent that has been silent for a minute and a half has none until it stirs again. The ring stays blue all the same.

Green and red stay on until you have looked: click the ring, reach it with ⌃⌥D, or send that session a message. In Terminal, iTerm2 and Ghostty 1.4 or later, reading it in its own window counts too, once Detroit Ring may control them.

Use Claude Code 2.1.212 or later if you can. Older ones report a session that waits on a sandbox, MCP-input or managed-settings prompt as working, so its ring stays blue.

In the game the light is only ever blue, yellow or red. Green is our addition: somebody had to tell you it is over. Over, not right: that is still yours to judge.

## Getting around

**Amber means somebody is waiting for you.** Rest the pointer on the ring to read what that session wants to run, or what it asked. Click, and its window comes forward, ready to type in. Only that one, not every window of your terminal. (In VS Code, Cursor, Zed, Warp and the like it can only bring the app forward: see [where a click lands](#where-a-click-lands).)

<p align="center">
  <img src="docs/screen.webp" width="100%" alt="A recording of a Mac's screen with three Terminal windows and the strip of rings at the top right. In the first window Claude has said that checkout is fixed, and the prompt is back, but two small lights circle its ring, and it stays blue. The tests come in, and two seconds later the ring turns green. The second ring turns amber. The pointer goes to it, and a card says: Rewrite the install guide, waiting for you, wants to run npm publish. A click brings only that window forward. The arrow keys and Return answer it, and its ring is blue again."><br>
  <sub>A real screen in one take: the app and Terminal on one of GitHub's Macs. A script moves the mouse and types; the sessions are made up.</sub>
</p>

**Press ⌃⌥D** to go to whoever needs you next: first the one that has waited longest for an answer, then errors, then results you have not seen. Press again for the next. When nobody needs you, every ring says its name:

<p align="center"><img src="docs/names.webp" width="440" alt="Every ring with its session's title and state beside it"></p>

**Every ring has a card**, with the line you would have switched windows to read: what the session wants to run, what it asked, or how it ended.

<p align="center"><img src="docs/cards.webp" width="720" alt="Four cards: a command waiting for permission, a question, the first line of a finished session's last reply, and a finished session whose dev server is still up"></p>

Drag the strip wherever you like. **Right-click** it for opening at login, hiding titles while you share your screen, hiding or showing all terminal windows, and notifications: they come when a session fails, or finishes after 15 seconds of work or more, and when one needs you only if you tick that. The small bar at the foot of the strip hides all terminal windows. If you know the game, leave the easter eggs on.

With no session running the strip hides, and it comes back with the next one. There is no Dock or menu bar icon; to quit, right-click the strip or run `detroit-ring quit`.

## Done talking is not done working

Claude Code often stops talking while the subagents and commands it started are still running. A light that follows the conversation turns green right then. A bell on the `Stop` hook rings right then too, unless its script looks at `background_tasks` first. You come back, and the work is not there yet.

How often does that happen to you? The first command on this page counts it, from the transcripts on your Mac. It downloads the app into a temporary folder, runs only its `audit` command, and deletes it again. Nothing is installed, and that download is the only thing that crosses the network. Read [the script](audit.sh) and [the code that counts](src/Audit.swift) first, if you like.

```text
Your last 7 days of Claude Code, read on this Mac and nowhere else:

     552   times Claude stopped talking
     386   times the work was not over: it went on in the background (70%)
   8 min   is how much longer it typically took
   9 min   is how long a finished session typically waited for you

A light that goes green when the talking stops would have been wrong 386 times.
This one waits.
```

That was one real week of heavy use, with many subagents; yours will differ. It counts stops, not tasks: when four subagents come back one after another, Claude may speak, and stop, four times. File watchers and `npm run dev` do not count, nor does anything that was stopped before it finished. (With the app installed, `detroit-ring audit` does the same.)

A dev server left running does not keep the ring blue for ever. Once it has done nothing but listen on its port for half a minute, the ring turns green and keeps one small light, and the card says `Still up: npm run dev (port 5173)`.

## Where a click lands

| Terminal | What a click brings up |
|---|---|
| Terminal, iTerm2, Ghostty 1.4 or later | the exact window and tab |
| WezTerm | the exact tab; the exact window too, as long as all of them are on this desktop |
| kitty | the same, if its config has `allow_remote_control` and `listen_on`; otherwise the app comes forward |
| tmux in any of these | the exact pane, in the right window |
| VS Code, Cursor, Zed, JetBrains, Warp, older Ghostty, others | the app comes forward; pick the tab yourself |

Terminal, iTerm2, Ghostty, and tmux inside Terminal are tested on GitHub's Macs; WezTerm and kitty were tried by hand on a real one. If a click lands in the wrong place, please say so.

If you told macOS that Detroit Ring may not control your terminal, the card says where to change that.

## What it reads and what it leaves alone

- It reads the status files Claude Code keeps in `~/.claude/sessions`; the end of a session's transcript, for its title (or your last message, if it has none), what it is doing, wants or asks, how it ended, and the first line of its last reply; its subagents' transcripts, for whether they are still at work; and the process list, for the commands a session started, their ports, and the way to its window. To know what you have seen, it checks how long ago you last used the keyboard or mouse (not what you typed) and, once it may control your terminal, which tab is in front.
- With a process's command line, macOS hands over its environment variables. The app keeps only [the few on this list](src/Processes.swift), such as `CLAUDE_CONFIG_DIR` and `TMUX`, which lead to a session's folder and window. It skips the rest.
- A status it does not know is checked against `claude agents --json`. If that does not help, the ring goes dim and the card says why.
- It changes nothing of Claude Code's: no hooks, no `settings.json`, no wrapper around `claude`.
- It never goes online. There is no networking code in it, and no telemetry.
- It costs little. On a Mac in daily use, with thirteen sessions, the app takes 2 to 3.5% of one processor core and about 50 MB. Each turn of a ring is drawn once and then played by the system; the system's part is not in that number.
- You need not take the download on trust. GitHub builds each release from its tag and signs where it came from: `gh attestation verify DetroitRing.zip -R lhysilicon/detroit-ring` checks that.
- No ring for sessions run by scripts (`claude -p`, the SDK), for sessions inside other sessions, or for those on another machine or in a container: the app only sees what runs on this Mac. The strip holds up to 16 rings, fewer on a small screen; sessions at rest give way first.

## A ring for anything else

Blue while it runs, green if it worked, red if it did not:

```sh
detroit-ring run make test
detroit-ring set backup working "Nightly backup"   # where a script begins
detroit-ring set backup done "Nightly backup"      # and where it ends
detroit-ring next                                  # the same as ⌃⌥D, for a key of your own
```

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
