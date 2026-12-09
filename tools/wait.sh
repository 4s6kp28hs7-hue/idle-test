#!/bin/bash
# attende che lo stato cambi in ready/done/build_failed/closed (max ~9 min)
R=4s6kp28hs7-hue/idle-test
for i in $(seq 1 54); do
  ST=$(gh api "repos/$R/contents/status.txt?ref=sim-out" -H "Accept: application/vnd.github.raw" 2>/dev/null)
  echo "$(date +%H:%M:%S) $ST" | grep -v '"message"' | tail -1
  echo "$ST" | grep -q "status=ready\|build_failed\|status=closed" && break
  sleep 10
done
