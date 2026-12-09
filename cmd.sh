# seq=1796853211
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; echo "[$r] $*"; }
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 & bp=$!; ( sleep 200; kill $bp ) & wait $bp
relaunch & sleep 25
( open -a Simulator --args -CurrentDeviceUDID "$UDID" & ) ; sleep 5
shot k04
tm tap -x 202 -y 49
sleep 1.5; shot k05; tm key 41
