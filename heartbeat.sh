#!/bin/bash
while true; do
    date "+%Y-%m-%d %H:%M:%S heartbeat" >> heartbeat.log
    sleep 300
done
