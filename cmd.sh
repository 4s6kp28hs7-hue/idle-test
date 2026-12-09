# seq=1796853368
brew install cliclick >/dev/null 2>&1; which cliclick
defaults write com.apple.iphonesimulator ShowChrome -bool false
osascript -e 'tell application "Simulator" to quit' ; sleep 3
xcrun simctl list devices | grep "$UDID"
xcrun simctl boot "$UDID" 2>/dev/null; sleep 2
open -a Simulator --args -CurrentDeviceUDID "$UDID"; sleep 8
xcrun simctl list devices | grep "$UDID"
osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>&1
screencapture -x /tmp/mac.png && sips -g pixelWidth -g pixelHeight /tmp/mac.png | tail -2 && sips -Z 900 -s format jpeg /tmp/mac.png --out "$OUT/mac1.jpg" >/dev/null
xcrun simctl spawn "$UDID" launchctl list | grep -c "$BUNDLE" || relaunch
sleep 3; shot k06
