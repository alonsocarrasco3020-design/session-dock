#!/usr/bin/env python3
"""Agrega o quita los hooks de Session Dock en ~/.claude/settings.json.
Uso: hooks.py install|uninstall [ruta de settings.json]"""
import json, os, shutil, sys, tempfile, time

BIN = os.path.expanduser("~/Library/Application Support/SessionDock/bin/session-dock-hook")
CMD = f'[ -x "{BIN}" ] && "{BIN}" || true'
EVENTS = {"UserPromptSubmit": None, "PreToolUse": "AskUserQuestion|ExitPlanMode", "PermissionRequest": None,
          "PostToolUse": None, "PostToolUseFailure": None, "Stop": None, "StopFailure": None, "SessionEnd": None}

def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("install", "uninstall"):
        sys.exit(__doc__)
    path = os.path.realpath(sys.argv[2] if len(sys.argv) > 2 else os.path.expanduser("~/.claude/settings.json"))
    data = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            data = json.load(f)          # si está mal formado, falla sin tocar nada
    before = json.dumps(data)
    hooks = data.setdefault("hooks", {})
    for ev in list(hooks):               # quita solo lo nuestro
        for g in hooks[ev]:
            g["hooks"] = [h for h in g.get("hooks", []) if "session-dock-hook" not in h.get("command", "")]
        hooks[ev] = [g for g in hooks[ev] if g["hooks"]]
        if not hooks[ev]:
            del hooks[ev]
    if sys.argv[1] == "install":
        for ev, matcher in EVENTS.items():
            g = {"hooks": [{"type": "command", "command": CMD, "timeout": 5}]}
            if matcher:
                g["matcher"] = matcher
            hooks.setdefault(ev, []).append(g)
    if not hooks:
        del data["hooks"]
    if json.dumps(data) == before:
        print("Hooks: sin cambios"); return
    if os.path.exists(path):
        shutil.copy2(path, f"{path}.session-dock-{time.strftime('%Y%m%d-%H%M%S')}.bak")
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2); f.write("\n")
    if os.path.exists(path):
        shutil.copymode(path, tmp)
    os.replace(tmp, path)
    print("Hooks:", ", ".join(hooks) or "ninguno")

main()
