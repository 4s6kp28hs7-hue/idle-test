# seq=1796853130
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; echo "[$r] $*"; }
tm touch -x 241 -y 49 --up
tm touch -x 202 -y 49 --down --up
sleep 1.5; shot k01; tm key 41; sleep 0.5
tm tap -x 202 -y 49
sleep 1.5; shot k02; tm key 41
