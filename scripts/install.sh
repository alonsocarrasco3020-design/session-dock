#!/bin/bash
# Compila, instala en ~/Applications, conecta los hooks y abre la app.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
mkdir -p ~/Applications
pkill -x SessionDock || true
ditto build/SessionDock.app ~/Applications/SessionDock.app
BIN="$HOME/Library/Application Support/SessionDock/bin"
mkdir -p "$BIN"
cp build/session-dock-hook "$BIN/.nuevo" && mv -f "$BIN/.nuevo" "$BIN/session-dock-hook"
"$BIN/session-dock-hook" </dev/null   # el primer uso de un binario nuevo es más lento
python3 scripts/hooks.py install
open ~/Applications/SessionDock.app
