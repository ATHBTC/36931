#!/bin/bash
# 沙箱保活 ping 脚本 v6 —— 纯 curl，零 AI 调用，不消耗任何 token
set -u
MODE="${1:-loop}"
EXTERNAL_URL="${EXTERNAL_URL:-}"
LOG_FILE="${LOG_FILE:-/tmp/keepalive_ping.log}"
INTERVAL="${INTERVAL:-180}"
KEEPALIVE_PORT=52025

get_api_pid() { pgrep -f "/api$" 2>/dev/null | head -1; }
get_api_port() {
    local pid; pid=$(get_api_pid)
    if [ -n "$pid" ]; then ss -tlnp 2>/dev/null | grep "pid=$pid" | grep -oP ':\K[0-9]+' | head -1; fi
}
get_spacekey() {
    local pid sk
    pid=$(get_api_pid)
    if [ -n "$pid" ] && [ -r "/proc/$pid/environ" ]; then
        sk=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep '^X_IDE_SPACE_KEY=' | cut -d= -f2-)
    fi
    [ -z "$sk" ] && sk=$(env | grep '^X_IDE_SPACE_KEY=' | cut -d= -f2-)
    echo "$sk"
}
log() {
    local ts; ts=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$ts] $*"
    echo "[$ts] $*" >> "$LOG_FILE"
    if [ -f "$LOG_FILE" ]; then
        local sz; sz=$(stat -c%s "$LOG_FILE" 2>/dev/null || echo 0)
        if [ "$sz" -gt 1048576 ]; then
            tail -500 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE"
        fi
    fi
}
ping_once() {
    local sk; sk=$(get_spacekey)
    local ok=0 detail=""
    if [ -n "$sk" ]; then
        local hb="https://${KEEPALIVE_PORT}-${sk}.e2b.sh4.sandbox.cloudstudio.club/"
        if curl -sS -o /dev/null --connect-timeout 8 --max-time 12 "$hb" 2>/dev/null; then
            ok=1; detail="${detail} keepalive=OK"
        else
            detail="${detail} keepalive=FAIL"
        fi
    else
        detail="${detail} keepalive=SK_MISSING"
    fi
    if [ -n "$EXTERNAL_URL" ]; then
        if curl -sS -o /dev/null --connect-timeout 8 --max-time 12 "$EXTERNAL_URL" 2>/dev/null; then
            ok=1; detail="${detail} ext=OK"
        else
            detail="${detail} ext=FAIL"
        fi
    fi
    local api_port; api_port=$(get_api_port)
    if [ -n "$api_port" ]; then
        if curl -sS -X POST "http://127.0.0.1:${api_port}/healthz/registry" \
            -H "Content-Type: application/json" \
            -d '{"requestId":"komari-keepalive-forever","expire":86400}' >/dev/null 2>&1; then
            ok=1; detail="${detail} healthz=OK"
        else
            detail="${detail} healthz=FAIL"
        fi
    else
        detail="${detail} healthz=NOPORT"
    fi
    log "ping ok=$ok sk=${sk:-NA}${detail}"
    return 0
}
case "$MODE" in
    once) ping_once ;;
    loop) while true; do ping_once; sleep "$INTERVAL"; done ;;
    *) echo "用法: $0 [once|loop]"; exit 1 ;;
esac
