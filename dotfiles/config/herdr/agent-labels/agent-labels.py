#!/usr/bin/env python3
"""Herdr startup + event hook: the agents' states in Russian, in Soviet
production terms.

    working  РАБОТАЕТ        done     ВЫПОЛНЕНО
    idle     БЕЗ ДЕЛА        blocked  ЖДЁТ УКАЗАНИЙ
    unknown  НЕТ ДАННЫХ

A pane can carry its own label for each state (pane.report_metadata
state_labels), and the sidebar's state_text token then shows that label
instead of the state's name. Labels last as long as the pane but not across a
server restart, so herdr runs this at startup (every pane), when a pane is
created (before any agent starts in it), and on every agent status change (a
pane that was missed). Startup hooks do not run when the plugin is linked: run
this once by hand then (`python3 agent-labels.py`).

Changing a pane's labels makes herdr send its pane.agent_status_changed again,
with the status it already has, and agent-notify sends a notice on every
blocked or done event. So a pane that is blocked or done is left until its
next status: labelling it then would repeat a notice you may already have
dismissed. Sending the same labels again sends no event, and a status event
that already carries them is skipped here without a call to herdr, which also
ends the echo of this hook's own report.

config.toml's colour rules for state_text match the text shown, so each one is
there twice: for the English state and for its label here.
"""
import json
import os
import socket

LABELS = {
    "working": "РАБОТАЕТ",
    "done": "ВЫПОЛНЕНО",
    "idle": "БЕЗ ДЕЛА",
    "blocked": "ЖДЁТ УКАЗАНИЙ",
    "unknown": "НЕТ ДАННЫХ",
}
# Never labelled in these states - see above.
HOLD = ("blocked", "done")

SOURCE = "plugin:" + (os.environ.get("HERDR_PLUGIN_ID") or "agent-labels")
SOCK = os.environ.get("HERDR_SOCKET_PATH") or os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
    "herdr", "herdr.sock")


def call(method, params):
    """One request on its own connection; returns the result or raises."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(5)
        s.connect(SOCK)
        s.sendall((json.dumps({"id": "agent-labels", "method": method,
                               "params": params}) + "\n").encode())
        buf = b""
        while not buf.endswith(b"\n"):
            chunk = s.recv(65536)
            if not chunk:
                break
            buf += chunk
    reply = json.loads(buf)
    if "error" in reply:
        raise RuntimeError("%s: %s" % (method, reply["error"]))
    return reply.get("result")


def label(pane_id):
    call("pane.report_metadata", {"pane_id": pane_id, "source": SOURCE,
                                  "state_labels": LABELS})


def main():
    event = os.environ.get("HERDR_PLUGIN_EVENT_JSON")
    if event:
        data = json.loads(event).get("data") or {}
        # pane.created carries the pane under "pane"; a status event is flat.
        pane = data.get("pane") or data
        if not pane.get("pane_id") or data.get("state_labels") == LABELS:
            return
        if pane.get("agent_status") not in HOLD:
            label(pane["pane_id"])
        return
    # Startup, or by hand: every pane that may be labelled now.
    for pane in call("pane.list", {}).get("panes", []):
        if pane.get("agent_status") not in HOLD:
            label(pane["pane_id"])


if __name__ == "__main__":
    main()
