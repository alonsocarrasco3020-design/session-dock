#!/usr/bin/env python3
"""Prueba el receptor de hooks y el instalador. Uso: tests/test_hook.py (después de scripts/build.sh)"""
import json, os, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Se prueba una copia fuera de ~/Documents, donde macOS puede bloquear la ejecución 15 s
_tmp = tempfile.TemporaryDirectory()
BIN = shutil.copy2(ROOT + "/build/session-dock-hook", _tmp.name)

class Hook(unittest.TestCase):
    @classmethod
    def setUpClass(cls):   # el primer uso de un binario nuevo es lento en macOS
        subprocess.run([BIN], input=b"", timeout=60)
    def setUp(self):
        self.t = tempfile.TemporaryDirectory(); self.addCleanup(self.t.cleanup)
    def send(self, event, entry="claude-desktop", **kw):
        env = {"SESSION_DOCK_HOME": self.t.name, "CLAUDE_CODE_ENTRYPOINT": entry, "CLAUDE_CODE_HOST_SESSION_ID": "local_x"}
        body = {"session_id": "s1", "cwd": "/a/mi-proyecto", "hook_event_name": event, **kw}
        r = subprocess.run([BIN], input=json.dumps(body).encode(), env=env, capture_output=True, timeout=5)
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, b"", b""))
        p = self.t.name + "/sessions/s1.json"
        return json.loads(Path(p).read_text()) if os.path.exists(p) else None
    def test_ciclo(self):
        self.assertEqual(self.send("UserPromptSubmit")["state"], "working")
        r = self.send("Stop", last_assistant_message="## **Listo**\nmás")
        self.assertEqual((r["state"], r["message"], r["hostSessionId"]), ("done", "Listo", "local_x"))
    def test_permiso_solo_lo_resuelve_su_herramienta(self):
        r = self.send("PermissionRequest", tool_name="Bash", tool_input={"command": "x SECRETO", "description": "Prueba"})
        self.assertEqual(r["state"], "permission"); self.assertNotIn("SECRETO", json.dumps(r))
        self.assertEqual(self.send("PostToolUse", tool_name="Read", tool_input={})["state"], "permission")
        self.assertEqual(self.send("PostToolUse", tool_name="Bash", tool_input={"command": "y"})["state"], "permission")
        self.assertEqual(self.send("PostToolUse", tool_name="Bash", tool_input={"description": "Prueba", "command": "x SECRETO"})["state"], "working")
    def test_pregunta(self):
        q = {"questions": [{"question": "¿A o B?"}]}
        r = self.send("PreToolUse", tool_name="AskUserQuestion", tool_input=q)
        self.assertEqual((r["state"], r["message"]), ("question", "¿A o B?"))
        self.assertEqual(self.send("PostToolUse", tool_name="AskUserQuestion", tool_input={**q, "answers": {}})["state"], "working")
    def test_agente_en_marcha_no_es_fin(self):
        self.assertEqual(self.send("Stop", background_tasks=[{"type": "subagent", "status": "running"}])["state"], "working")
        self.assertEqual(self.send("Stop", background_tasks=[{"type": "shell", "status": "running"}])["state"], "done")
    def test_cierre(self):
        self.send("Stop"); self.assertEqual(self.send("SessionEnd", reason="other")["state"], "done")
        self.assertIsNone(self.send("SessionEnd", reason="clear"))
        self.send("Stop", entry="cli"); self.assertIsNone(self.send("SessionEnd", entry="cli", reason="other"))
    def test_ignora_automaticas_y_basura(self):
        self.assertIsNone(self.send("Stop", entry="sdk-cli"))
        self.assertIsNone(self.send("Stop", session_id="../../mal"))
        self.assertEqual(subprocess.run([BIN], input=b"no json", capture_output=True).returncode, 0)
        self.assertFalse(os.path.exists(os.path.dirname(self.t.name) + "/mal.json"))
    def test_instalador(self):
        p = self.t.name + "/settings.json"
        orig = {"theme": "dark", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "otro"}]}]}}
        Path(p).write_text(json.dumps(orig))
        run = lambda a: subprocess.run([sys.executable, ROOT + "/scripts/hooks.py", a, p], check=True, capture_output=True)
        run("install"); run("install")
        d = json.loads(Path(p).read_text()); self.assertEqual(len(d["hooks"]["Stop"]), 2); self.assertEqual(len(d["hooks"]["PostToolUse"]), 1)
        run("uninstall"); self.assertEqual(json.loads(Path(p).read_text()), orig)

unittest.main()
