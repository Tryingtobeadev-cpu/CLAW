#!/bin/bash
# Starts the dedicated Ape Tag server. Needs Godot 4.3+ (set GODOT=/path/to/godot if it isn't on PATH).
#   ./run_server.sh                 normal
#   ./run_server.sh --port=7778     different port
#   ./run_server.sh --ac=log        anti-cheat observe-only (log, never punish)
cd "$(dirname "$0")"
exec "${GODOT:-godot}" --headless --xr-mode off --path . -- --server "$@"
