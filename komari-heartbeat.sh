#!/bin/bash
LOG=/workspace/54c131f4-ba5e-41e1-b14e-fb967a27a567/sessions/agent_19be3211-e947-46e7-b8fa-24a504fa1349/heartbeat.log
while true; do
    TS=$(date "+%Y-%m-%d %H:%M:%S")
    echo "$TS heartbeat" >> "$LOG"
    sleep 300
done
