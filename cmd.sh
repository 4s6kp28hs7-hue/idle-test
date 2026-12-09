# seq=1796852810
axt() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "TIMEOUT/ERR($r): $*"; }
i=4
for x in 241 278 331 387; do i=$((i+1)); axt tap -x $x -y 49; sleep 1.5; shot m0$i; axt key 41; sleep 0.5; done
j=0
for y in 138 186 236 283 330 378; do j=$((j+1)); axt tap -x 27 -y $y; sleep 2; shot v0$j; done
axt tap -x 27 -y 90; sleep 1
axt tap -x 27 -y 1253; sleep 2; shot v07; axt key 41; sleep 0.5
axt tap -x 27 -y 1300; sleep 2; shot v08; axt key 41; sleep 0.5
k=0
for x in 882 908 934 960 986 1012; do k=$((k+1)); axt tap -x $x -y 49; sleep 2; shot t0$k; axt key 41; sleep 0.5; done
