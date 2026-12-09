# seq=1796853087
ps aux | grep -i "[a]xe" | head
pkill -9 -f "/axe" ; pkill -9 axe; sleep 2
ps aux | grep -i "[a]xe" | head
axe tap -x 202 -y 49 --udid "$UDID" --verbose & p=$!; (sleep 15; kill -9 $p) & wait $p; echo "rc=$?"
sleep 1.5; shot k01; axe key 41 --udid "$UDID"
