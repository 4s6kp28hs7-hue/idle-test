# seq=1796853600
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "[$r] $*"; }
WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null)
WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' ')
tapc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); osascript -e 'tell application "Simulator" to activate' >/dev/null 2>&1; cliclick c:$o; }
dragc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)} {round($WX+$3*s)},{round(top+$4*s)}')"); set -- $o; cliclick dd:$1 m:$2 du:$2; }
tapc 383 84; sleep 1
tapc 345 178; sleep 1; shot e01
tm key 62; sleep 20; shot e02
tm key 67; sleep 3; shot e03
tm key 62; sleep 4; shot e04
tm type 'Ann'; tm key 40; sleep 4; shot e05
tm key-combo --modifiers 227,225 --key 19; sleep 1.5; shot e06
tm type 'split'; sleep 1; shot e07; tm key 41
tapc 600 1180; sleep 1
tm type 'python3'; tm key 40; sleep 6
tm type '2 ** 10'; tm key 40; sleep 2
tm type 'import math'; tm key 40; tm type 'math.pi'; tm key 40; sleep 2; shot e08
tm type 'exit()'; tm key 40; sleep 2
tm type 'ls'; tm key 40; sleep 2; shot e09
tapc 48 49; sleep 1; tapc 140 74; sleep 3; shot e10
rotate; sleep 4; shot e11
logs; crashes
