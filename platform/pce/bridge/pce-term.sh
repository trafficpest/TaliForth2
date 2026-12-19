#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"

TERM_ONLY=0
LOG_ENABLED=0
SESSION_LOG="$SCRIPT_DIR/tmp/forth_log"
MESEN_LOG="$SCRIPT_DIR/tmp/forth_mesen_log"

usage() {
    echo "Usage: $0 [-t] [-l] [-o logfile]" >&2
    echo "  -t    Terminal/shell only (attach to existing forth_in.txt / forth_out)" >&2
    echo "  -l    Overwrite session log at tmp/forth_log" >&2
    echo "  -o    Overwrite session log at custom path" >&2
    exit 1
}

while getopts ":tlo:h" opt; do
    case "$opt" in
        t) TERM_ONLY=1 ;;
        l) LOG_ENABLED=1 ;;
        o) SESSION_LOG="$OPTARG"; LOG_ENABLED=1 ;;
        h|*) usage ;;
    esac
done
shift "$((OPTIND - 1))"

mkdir -p "$SCRIPT_DIR/tmp"
IN="$SCRIPT_DIR/tmp/forth_in.txt"
OUT="$SCRIPT_DIR/tmp/forth_out"
ROM="$REPO_ROOT/platform/pce/taliforth.pce"
LUA="$SCRIPT_DIR/mesen_bridge.lua"

if [ "$LOG_ENABLED" -eq 1 ] && [ -z "${FORTH_LOG_ACTIVE:-}" ]; then
    export FORTH_LOG_ACTIVE=1
    exec > >(tee "$SESSION_LOG") 2>&1
fi

MESEN_PID=""
WATCHER_PID=""
CLEANED=0

kill_bridge_mesen() {
    if [ -n "$MESEN_PID" ] && kill -0 "$MESEN_PID" 2>/dev/null; then
        kill "$MESEN_PID" 2>/dev/null || true
        sleep 0.2
        kill -9 "$MESEN_PID" 2>/dev/null || true
        wait "$MESEN_PID" 2>/dev/null || true
    fi

    # Kill any mesen instance running this ROM/bridge (excluding self/ancestors)
    local pid
    for pid in $(pgrep -f "$ROM" 2>/dev/null || true); do
        if [ "$pid" != "$$" ] && [ "$pid" != "$PPID" ]; then
            kill "$pid" 2>/dev/null || true
        fi
    done
    sleep 0.2
    for pid in $(pgrep -f "$ROM" 2>/dev/null || true); do
        if [ "$pid" != "$$" ] && [ "$pid" != "$PPID" ]; then
            kill -9 "$pid" 2>/dev/null || true
        fi
    done

    # If xvfb-run spawned an Xvfb server for this bridge, clean it up too
    if [ -n "${XVFB_ACTIVE:-}" ]; then
        pkill -f "Xvfb.*-fbdir|xvfb-run.*pce-term\.sh" 2>/dev/null || true
    fi
}

cleanup() {
    if [ "$CLEANED" -eq 1 ]; then
        return 0
    fi
    CLEANED=1
    trap - INT TERM

    set +e
    stty sane 2>/dev/null || true

    if [ -n "$WATCHER_PID" ] && kill -0 "$WATCHER_PID" 2>/dev/null; then
        kill "$WATCHER_PID" 2>/dev/null || true
        wait "$WATCHER_PID" 2>/dev/null || true
    fi

    if [ "$TERM_ONLY" -eq 0 ]; then
        kill_bridge_mesen
    fi

    printf '\nDisconnected.\n'
    return 0
}

trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

if [ "$TERM_ONLY" -eq 0 ]; then
    if [ -z "${XVFB_ACTIVE:-}" ] && { [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SSH_TTY:-}" ] || [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; }; then
        if command -v xvfb-run >/dev/null 2>&1; then
            export XVFB_ACTIVE=1
            exec xvfb-run -a "$0" "$@"
        fi
    fi

    : > "$MESEN_LOG"
    export MESEN_BRIDGE_DIR="$SCRIPT_DIR"

    mesen "$ROM" "$LUA" > "$MESEN_LOG" 2>&1 &
    MESEN_PID=$!

    for _ in $(seq 1 30); do
        [ -e "$OUT" ] && break
        sleep 0.2
    done
fi

[ -f "$IN" ] || touch "$IN"
if [ ! -p "$OUT" ]; then
    rm -f "$OUT"
    mkfifo "$OUT"
fi

tail -f "$OUT" &
WATCHER_PID=$!

stty raw -echo opost onlcr isig
printf '%s\n' "--- TaliForth PCE Bridge (Pipe Mode) ---"

# Read 1 byte at a time via dd; Ctrl+C triggers INT trap
while true; do
    char=$(dd bs=1 count=1 2>/dev/null) || break
    printf '%s' "$char" >> "$IN"
done

cleanup

