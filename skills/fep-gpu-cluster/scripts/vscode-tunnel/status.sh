#!/bin/bash
# Show tunnel status, or stop it with:  ./status.sh stop
set -uo pipefail
BASE="$HOME/.vscode-tunnel"

if [ "${1:-}" = "stop" ]; then
    IDS=$(squeue -u "$USER" -n vscode-tunnel -h -o "%i")
    [ -z "$IDS" ] && { echo "no tunnel job running"; exit 0; }
    for id in $IDS; do scancel "$id" && echo "cancelled $id"; done
    rm -f "$BASE/state"
    exit 0
fi

squeue -u "$USER" -n vscode-tunnel -o "%.10i %.9T %.20R %.12L %b"
echo "--- state ---"
cat "$BASE/state" 2>/dev/null || echo "(no active tunnel)"
