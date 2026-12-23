# Changelog

## 2.0.2

- **`detroit-ring audit` rounds its percentage.** It used to cut the fraction off, so 386 of 552 came out as 69%. Its lines now fit a window of 80 columns.
- **`detroit-ring uninstall` says which permission it takes back:** the one to control your terminal. If you let Detroit Ring send notifications, macOS may keep its name in System Settings → Notifications.
- **It keeps less of what macOS tells it.** A process's command line comes together with all its environment variables, and people keep keys in those. Now the app takes the few it has a use for, by name, and skips the rest. None of them ever left your Mac.

## 2.0.1

- **A pointer left on a ring costs far less.** That one ring used to be drawn anew many times a second for as long as the pointer stayed: 3.7% of a processor core on a test machine, and 1.5% now.
- **`brew upgrade` starts the new version.** Homebrew now quits the running copy first and opens the app again afterwards; macOS may ask you to let your terminal do that. When you come from 2.0.0, or did not allow it, the old copy keeps running: `detroit-ring quit`, then open the app again.

## 2.0.0

Rebuilt around one rule: green means the work is over, and it stays green until you have looked.

- **No hooks.** Version 1 needed entries in `settings.json` and only knew sessions started afterwards. Now the state comes from Claude Code itself, and running sessions are recognised the moment the app opens.
- **Subagents count.** The ring stays blue while they work, with a small light circling it for each.
- **Dev servers do not count.** Once only a quiet server or a watcher is left, the ring turns green and keeps a light.
- **Esc is not "done"**, and an API error is red.
- **⌃⌥D** goes to the next session that needs you. When none does, every ring says its name.
- **Cards** beside the rings: what it wants to run, what it asked, how it ended.
- **A click brings one window forward**, not the whole terminal. Terminal, iTerm2, Ghostty 1.4, WezTerm, kitty, and tmux inside them.
- `detroit-ring run <command>` gives any command a ring; `set` and `clear` do the same from scripts. `detroit-ring next` goes to whoever needs you, for a hotkey of your own.
- **Turning costs little.** A turn is drawn once and then played by the system: on a test machine five rings take 0.7% of a core, against 14% drawn live.
- `detroit-ring audit` counts how often "finished" was not finished, on your own Mac.
- One-line install, Homebrew, and a ready-made app for Apple silicon and Intel, macOS 13 and later. `detroit-ring uninstall` removes it again, with its settings, its login item and its permission to control your terminal.
- Liquid Glass on macOS 26 and later. English and Chinese.

Coming from version 1:

1. Remove its `ring-emit` entries from `~/.claude/settings.json`. Only then delete `~/.claude/ring`: a hook whose script is gone makes Claude Code refuse to run its tools.
2. The one-line install takes care of the entry that started version 1 at login. If you install in another way, run `detroit-ring quit` once and open the app again.

## 1.0.0

First public version.
