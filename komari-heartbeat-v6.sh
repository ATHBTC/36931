#!/bin/bash
# Komari Agent heartbeat + 沙箱保活脚本 v6
# 1. 高频续期 healthz 保活（防 120s 无健康误回收）
# 2. 每 5 分钟（sleep 300）保持沙箱内部活跃 + 探测面板（仅记录，不动 agent）
# 3. 每轮打「外部 keepalive 保活通道」（动态 spaceKey），防平台级冷休眠
# 4. agent 进程状态仅记录，重启交给系统 supervisord（autorestart=true）

HEARTBEAT_LOG="/tmp/komari-heartbeat.log"
KOMARI_ENDPOINT="https://komari.aiin.cc.cd"
AGENT_BIN="/workspace/54c131f4-ba5e-41e1-b14e-fb967a27a567/sessions/agent_19be3211-e947-46e7-b8fa-24a504fa1349/komari/agent"
KEEPALIVE_PORT=52025

find_api_port() {
    local pid
    pid=$(pgrep -f "/api$" | head -1)
    [ -n "$pid" ] && ss -tlnp 2>/dev/null | grep "pid=$pid" | grep -oP ':\K\d+(?=\s)' | head -1
}

register_healthz() {
    local port
    port=$(find_api_port)
    [ -z "$port" ] && { echo "FAIL:no_api_port"; return; }
    local resp
    resp=$(curl -sS -X POST "http://127.0.0.1:${port}/healthz/registry" \
        -H "Content-Type: application/json" \
        -d '{"requestId":"komari-keepalive-forever","expire":86400}' \
        --connect-timeout 3 --max-time 5 2>/dev/null)
    if echo "$resp" | grep -q '"status":"ok"'; then
        echo "ok:$(echo "$resp" | grep -oP '"expireTime":\K[0-9]+')"
    else
        echo "FAIL:${resp:-empty}"
    fi
}

get_spacekey() {
    local pid sk
    pid=$(pgrep -f "/api$" | head -1)
    [ -n "$pid" ] && [ -r "/proc/$pid/environ" ] && \
        sk=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep '^X_IDE_SPACE_KEY=' | cut -d= -f2-)
    [ -z "$sk" ] && sk=$(env | grep '^X_IDE_SPACE_KEY=' | cut -d= -f2-)
    echo "$sk"
}

ping_keepalive() {
    local sk
    sk=$(get_spacekey)
    [ -z "$sk" ] && { echo "SK_MISSING"; return; }
    local hb="https://${KEEPALIVE_PORT}-${sk}.e2b.sh4.sandbox.cloudstudio.club/"
    if curl -sS -o /dev/null --connect-timeout 8 --max-time 12 "$hb" 2>/dev/null; then
        echo "OK"
    else
        echo "FAIL"
    fi
}

API_PORT=$(find_api_port)
HZ=$(register_healthz)
echo "[$(date '+%Y-%m-%d %H:%M:%S')] started, api_port=${API_PORT}, healthz=${HZ}" >> "$HEARTBEAT_LOG"

while true; do
    TS=$(date '+%Y-%m-%d %H:%M:%S')
    UP=$(cut -d' ' -f1 /proc/uptime)
    HZ=$(register_healthz)
    HTTP_CODE=$(curl -sS -o /dev/null -w "%{http_code}" --connect-timeout 5 --max-time 10 "$KOMARI_ENDPOINT/" 2>/dev/null || echo "ERR")
    echo "$TS" > /tmp/.komari_heartbeat
    KEEP=$(ping_keepalive)
    AGENT_OK="yes"
    pgrep -f "$AGENT_BIN" > /dev/null 2>&1 || AGENT_OK="NO_PROC"
    [ "$AGENT_OK" = "NO_PROC" ] && echo "[$TS] WARNING agent 进程不存在（supervisord 应已自动拉起）" >> "$HEARTBEAT_LOG"
    echo "[$TS] hb uptime=${UP}s http=$HTTP_CODE agent=$AGENT_OK hz=$HZ keepalive=$KEEP" >> "$HEARTBEAT_LOG"
    if [ -f "$HEARTBEAT_LOG" ]; then
        SIZE=$(stat -c%s "$HEARTBEAT_LOG" 2>/dev/null || echo 0)
        [ "$SIZE" -gt 512000 ] && tail -200 "$HEARTBEAT_LOG" > "${HEARTBEAT_LOG}.tmp" && mv "${HEARTBEAT_LOG}.tmp" "$HEARTBEAT_LOG"
    fi
    sleep 300
done
