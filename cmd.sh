# seq=1796853185
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; echo "[$r] $*"; }
screencapture -x /tmp/mac.png 2>/dev/null && sips -Z 900 -s format jpeg /tmp/mac.png --out "$OUT/mac_before.jpg" >/dev/null
killall Simulator 2>/dev/null; sleep 3
tm tap -x 202 -y 49
sleep 1.5; shot k03; tm key 41
