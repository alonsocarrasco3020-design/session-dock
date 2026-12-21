#!/bin/bash
# Prueba el panel con sesiones simuladas. Deja imágenes en la carpeta indicada (por defecto, una temporal).
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
OUT=${1:-$T}; mkdir -p "$OUT" "$T/sessions" "$T/claude"
python3 - "$T" <<'P'
import json, sys, time
for i, (p, s, m) in enumerate([("tienda-web", "question", "¿Uso la tabla actual?"), ("app-movil", "done", "Listo."), ("informes", "working", "")]):
    json.dump(dict(sessionId=f"s{i}", state=s, cwd="/p/" + p, message=m, updatedAt=time.time() - 300, entrypoint="claude-desktop"),
              open(f"{sys.argv[1]}/sessions/s{i}.json", "w"))
P
swiftc -swift-version 5 -target arm64-apple-macosx14.0 Sources/Shared/*.swift $(ls Sources/App/*.swift | grep -v main.swift) tests/panel/main.swift -o "$T/prueba"
SESSION_DOCK_HOME="$T" SESSION_DOCK_CLAUDE_DIR="$T/claude" "$T/prueba" "$OUT"
