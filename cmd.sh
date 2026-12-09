# seq=1796853485
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "[$r] $*"; }
WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null)
WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' ')
tapc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); osascript -e 'tell application "Simulator" to activate' >/dev/null 2>&1; cliclick c:$o; }
dragc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)} {round($WX+$3*s)},{round(top+$4*s)}')"); set -- $o; cliclick dd:$1 m:$2 du:$2; }
echo "win=$WIN"
tapc 202 49; sleep 1.5; shot k07; tm key 41; sleep 0.5
i=4
for x in 241 278 331 387; do i=$((i+1)); tapc $x 49; sleep 1.5; shot m0$i; tm key 41; sleep 0.5; done
j=0
for y in 138 186 236 283 330 378; do j=$((j+1)); tapc 27 $y; sleep 2; shot v0$j; done
tapc 27 90; sleep 1
tapc 27 1253; sleep 2; shot v07; tm key 41; sleep 0.5
tapc 27 1300; sleep 2; shot v08; tm key 41; sleep 0.5
k=0
for x in 882 908 934 960 986 1012; do k=$((k+1)); tapc $x 49; sleep 2; shot t0$k; tm key 41; sleep 0.5; done
