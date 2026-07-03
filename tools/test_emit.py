#!/usr/bin/env python3
"""Persistent unit tests for the ring-emit emitter's pure decision helpers (src/ring_emit.py).

Run: python3 tools/test_emit.py   (exit 0 = pass; build.sh gates on it)

These cover the logic the prior audit only checked ad-hoc (the "29/29" run was never committed):
  - non-lossy attention carry (a `working` after a waiting/error tags the most-recent attention episode so
    the app never misses the amber/red blip), incl. carry-forward across heartbeats + expiry
  - error suppression: a benign shell non-zero exit (Bash grep/test/diff) must NOT flash the red ring
  - amber gating: the "needs you" ring fires only for a genuine blocking permission/elicitation prompt
  - a realistic turn TIMELINE: the emitted file-state sequence carries everything the app reducer needs.
The emitter's IO/tty/headless suppression is unchanged and already battle-tested; this isolates the new logic.
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "src", "ring_emit.py")

spec = importlib.util.spec_from_file_location("ring_emit", SRC)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

fails = []


def ok(name, cond):
    print(("ok   " if cond else "FAIL ") + name)
    if not cond:
        fails.append(name)


# ---- _error_should_show: benign shell non-zero exits must NOT flash the red distress ring ----
# a Bash non-zero (grep no-match / test / diff --exit-code) is benign shell mechanics → suppress red
ok("error: Bash suppressed",        m._error_should_show("Bash", False) is False)
ok("error: BashOutput suppressed",  m._error_should_show("BashOutput", False) is False)
ok("error: KillShell suppressed",   m._error_should_show("KillShell", False) is False)
# an unknown/empty tool_name (older CC, odd path) errs toward a quiet ring → suppress
ok("error: empty tool suppressed",  m._error_should_show("", False) is False)
# a genuine NON-shell tool infrastructure failure still shows red
ok("error: Edit shows red",         m._error_should_show("Edit", False) is True)
ok("error: mcp tool shows red",     m._error_should_show("mcp__github__create_pull_request", False) is True)
# an Esc interrupt is never an error, whatever the tool
ok("error: interrupt never red",    m._error_should_show("Edit", True) is False)

# ---- _waiting_shows_amber: amber ONLY for a genuine blocking permission/elicitation prompt ----
ok("amber: permission_prompt",        m._waiting_shows_amber("permission_prompt", "") is True)
ok("amber: worker_permission_prompt", m._waiting_shows_amber("worker_permission_prompt", "") is True)
ok("amber: chrome_permission_prompt", m._waiting_shows_amber("chrome_permission_prompt", "") is True)
ok("amber: elicitation_dialog",       m._waiting_shows_amber("elicitation_dialog", "") is True)
# idle nudge / non-blocking types NEVER go amber, even if the message carries a keyword coincidentally
ok("amber: idle_prompt NOT",          m._waiting_shows_amber("idle_prompt", "Claude is waiting for your input") is False)
ok("amber: auth_success NOT",         m._waiting_shows_amber("auth_success", "") is False)
ok("amber: task_notification NOT",    m._waiting_shows_amber("task_notification", "allow me to finish") is False)
ok("amber: os_notification NOT",      m._waiting_shows_amber("os_notification", "") is False)
# empty/unknown type (older CC) → keyword fallback on the message
ok("amber: empty+keyword → amber",    m._waiting_shows_amber("", "Claude needs your permission to run") is True)
ok("amber: empty+idle msg → NOT",     m._waiting_shows_amber("", "Claude is waiting for your input") is False)
ok("amber: unknown+keyword → amber",  m._waiting_shows_amber("future_permission_x", "approve this action?") is True)

# ---- _working_extra: non-lossy attention carry ----
# a working right after a raw waiting tags the waiting episode (so the app shows amber even if it overwrote it)
e = m._working_extra({"state": "waiting", "ts": 100.0}, 100.2)
ok("extra: after waiting tags attn", e.get("attn_state") == "waiting" and e.get("attn_ts") == 100.0)
# after a raw error → tags error
e = m._working_extra({"state": "error", "ts": 50.0}, 50.1)
ok("extra: after error tags attn", e.get("attn_state") == "error" and e.get("attn_ts") == 50.0)
# carried forward from a prior working that still holds a RECENT attn episode (app may have missed the raw one)
e = m._working_extra({"state": "working", "ts": 100.0, "attn_state": "waiting", "attn_ts": 99.5}, 100.0)
ok("extra: carries recent attn forward", e.get("attn_state") == "waiting" and e.get("attn_ts") == 99.5)
# carry EXPIRES past ATTN_CARRY (no stale amber re-trigger)
e = m._working_extra({"state": "working", "attn_state": "waiting", "attn_ts": 90.0}, 100.0)
ok("extra: stale carry dropped", "attn_state" not in e)
# plain working (no attention anywhere) → empty extra
e = m._working_extra({"state": "working", "ts": 100.0}, 100.2)
ok("extra: plain working has no attn", e == {})
# from idle → no attn
e = m._working_extra({"state": "idle", "ts": 100.0}, 100.2)
ok("extra: from idle no attn", "attn_state" not in e)

# ---- TIMELINE contract: a permission-approval turn never loses the amber blip ----
# Simulate the file-state the emitter would write across one realistic turn, feeding each write's dict as the
# `prev` of the next. The KEY guarantee: after a `waiting`, the following `working`(s) carry attn within
# ATTN_CARRY, so the app reducer is guaranteed to show amber once even if its 0.4s poll missed the raw waiting.
def working_file(prev, now):
    f = {"state": "working", "ts": now}
    f.update(m._working_extra(prev, now))
    return f

def attn_file(state, now):
    return {"state": state, "ts": now, "attn_state": state, "attn_ts": now}

t = 0.0
prev = {}
# new user turn + a couple of tool heartbeats (no attention yet → no attn fields)
prev = working_file(prev, t); t += 0.1
prev = working_file(prev, t); t += 0.1
prev = working_file(prev, t); t += 0.1
ok("timeline: plain working has no attn", "attn_state" not in prev)
# permission prompt → amber
prev = attn_file("waiting", t); t += 0.1
# user approves → the approved tool's PreToolUse fires working (the one the OLD code DISCARDED)
w1 = working_file(prev, t); t += 0.1
ok("timeline: working after approve carries amber", w1.get("attn_state") == "waiting")
# a follow-up heartbeat still within ATTN_CARRY also carries it (so a late poll still sees amber)
w2 = working_file(w1, t); t += 0.1
ok("timeline: amber carried to next heartbeat", w2.get("attn_state") == "waiting")
# long after the episode, the carry is gone (no stuck amber)
w3 = working_file(w2, t + m.ATTN_CARRY + 1)
ok("timeline: amber carry expires (no stick)", "attn_state" not in w3)

# ---- ps-output parsers (the tty/headless-detection logic behind the v10/v10.3/v10.4 "extra ring" regressions) ----
# These are PURE (take ps stdout as a string), so the suppression decisions are table-testable here without
# shelling out. A fix regression (a wrong parse) flips one of these and turns the suite red.

# _normalize_tty: bare ps tty names get '/dev/' prepended; absent ('', '??', '?') → '' (no controlling tty)
ok("tty: bare name → /dev/",     m._normalize_tty("ttys001\n") == "/dev/ttys001")
ok("tty: short name → /dev/",    m._normalize_tty("  s001  ") == "/dev/s001")
ok("tty: already absolute kept", m._normalize_tty("/dev/ttys002") == "/dev/ttys002")
ok("tty: '??' → empty",          m._normalize_tty("??") == "")
ok("tty: '?' → empty",           m._normalize_tty("?") == "")
ok("tty: blank → empty",         m._normalize_tty("   \n") == "")
ok("tty: None-safe → empty",     m._normalize_tty(None) == "")

# _ctty_absent_from: cache "headless" ONLY when ps actually ran (rc 0) AND reported no tty; a failed ps never caches
ok("ctty: rc0 + '??' → absent",   m._ctty_absent_from(0, "??\n") is True)
ok("ctty: rc0 + '' → absent",     m._ctty_absent_from(0, "") is True)
ok("ctty: rc0 + tty → present",   m._ctty_absent_from(0, "ttys001") is False)
ok("ctty: rc1 + '' → NOT cached", m._ctty_absent_from(1, "") is False)   # transient ps failure must not suppress
ok("ctty: rc1 + '??' → NOT cached", m._ctty_absent_from(1, "??") is False)

# _ancestor_has_claude: walk UP from start_pid's PARENT; True iff a `claude` ancestor exists (nested claude -p)
_NESTED = "500 400 claude\n400 300 zsh\n300 200 claude\n200 1 login\n"      # 500's chain → 300 is claude
_TOP    = "500 400 claude\n400 300 zsh\n300 200 login\n200 1 launchd\n"     # top-level: shell/login only
ok("ancestor: nested claude → True",  m._ancestor_has_claude(_NESTED, 500) is True)
ok("ancestor: top-level → False",     m._ancestor_has_claude(_TOP, 500) is False)
# self is skipped: start_pid's OWN comm being 'claude' must NOT count (we walk from its parent)
ok("ancestor: self claude not counted", m._ancestor_has_claude("700 600 claude\n600 1 zsh\n", 700) is False)
# comm reported as a full path → basename still matches
ok("ancestor: path basename matches", m._ancestor_has_claude("500 400 x\n400 300 /usr/local/bin/claude\n300 1 zsh\n", 500) is True)
# malformed/garbage lines are skipped, not fatal
ok("ancestor: malformed lines skipped", m._ancestor_has_claude("garbage\n\n500 400 claude\n400 300 claude\n300 1 zsh\n", 500) is True)
# empty / None stdout (ps failed) → no ancestor found → False (errs toward showing the ring)
ok("ancestor: empty stdout → False", m._ancestor_has_claude("", 500) is False)
ok("ancestor: None stdout → False",  m._ancestor_has_claude(None, 500) is False)
# cycle in the parent map must not hang (bounded walk + seen-set)
ok("ancestor: cycle terminates",     m._ancestor_has_claude("500 400 zsh\n400 500 zsh\n", 500) is False)
# unknown start_pid (not in map) → parent.get returns 0 → False
ok("ancestor: unknown start_pid → False", m._ancestor_has_claude(_NESTED, 9999) is False)

print()
print("EMIT TESTS PASS" if not fails else f"EMIT TESTS FAIL ({len(fails)})")
sys.exit(0 if not fails else 1)
