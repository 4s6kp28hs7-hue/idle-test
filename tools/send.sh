#!/bin/bash
# uso: send.sh <file comandi bash>  -> invia (git push), attende, scarica output
R=4s6kp28hs7-hue/idle-test
C=/home/claude/simctl/cmdrepo
SEQ=$(date +%s)
{ printf '# seq=%s\n' "$SEQ"; cat "$1"; } > $C/cmd.sh
cd $C && git add cmd.sh && git -c user.name=claude -c user.email=noreply@anthropic.com commit -qm "cmd $SEQ" && git push -q origin sim-cmd || exit 1
echo "inviato seq=$SEQ"
for i in $(seq 1 105); do
  sleep 5
  ST=$(gh api "repos/$R/contents/status.txt?ref=sim-out" -H "Accept: application/vnd.github.raw" 2>/dev/null)
  echo "$ST" | grep -q "seq=$SEQ" && break
  echo "$ST" | grep -q "status=closed\|build_failed" && { echo "$ST"; break; }
done
/home/claude/simctl/fetch.sh
