#!/bin/bash
R=4s6kp28hs7-hue/idle-test
D=/home/claude/simctl/out
rm -rf $D /tmp/simz && mkdir -p $D /tmp/simz
gh api "repos/$R/zipball/sim-out" > /tmp/simz/o.zip 2>/dev/null && unzip -q -o /tmp/simz/o.zip -d /tmp/simz && cp -r /tmp/simz/*/* $D/ 2>/dev/null
cat $D/status.txt 2>/dev/null; ls $D
