# seq=1796855446
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "[$r] $*"; }
WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null)
WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' ')
tapc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); osascript -e 'tell application "Simulator" to activate' >/dev/null 2>&1; cliclick c:$o; }
dragc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)} {round($WX+$3*s)},{round(top+$4*s)}')"); set -- $o; cliclick dd:$1 m:$2 du:$2; }
tapc 700 600; sleep 1
tm key-combo --modifiers 227 --key 4; sleep 0.5; tm key 42; sleep 1
t() { tm type "$1"; sleep 1.5; tm key 41; }
t 'def f(x):'; tm key 40
t 'if x > 0:'; tm key 40
t 'return x'; tm key 40; tm key 42
t 'return -x'; tm key 40; tm key 40
t 'for i in range(3):'; tm key 40
t 'print(f(i))'; tm key 40; sleep 2; shot h00
for i in $(seq 1 46); do tm key 40; tm type "a$i = $i"; case $i in 34|38|42|46) shot h$i;; esac; done
sleep 3; shot h60
