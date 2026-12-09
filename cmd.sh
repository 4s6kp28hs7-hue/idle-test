# seq=1796855189
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 10; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "[$r] $*"; }
WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null)
WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' ')
tapc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); osascript -e 'tell application "Simulator" to activate' >/dev/null 2>&1; cliclick c:$o; }
dragc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)} {round($WX+$3*s)},{round(top+$4*s)}')"); set -- $o; cliclick dd:$1 m:$2 du:$2; }
brew install cliclick >/dev/null 2>&1; which cliclick
defaults write com.apple.iphonesimulator ShowChrome -bool false
osascript -e 'tell application "Simulator" to quit'; sleep 3
xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 & bp=$!; ( sleep 150; kill $bp ) & wait $bp
open -a Simulator --args -CurrentDeviceUDID "$UDID"; sleep 6
WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null); echo "win=$WIN"
WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' ')
relaunch; sleep 15
tapc 700 303; sleep 1
for i in $(seq 1 46); do tm key 40; tm type "a$i = $i"; case $i in 40|46) shot g$i;; esac; done
sleep 3; shot g60
cp /tmp/app.err "$OUT/app_err.txt"; cp /tmp/app.out "$OUT/app_out.txt"
D=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null); echo "data=$D"
