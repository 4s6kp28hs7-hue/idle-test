# seq=1796897187
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 12; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "[$r] axe $*"; return 0; }
win() { WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null)
  WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' '); }
win
tapc() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); osascript -e 'tell application "Simulator" to activate' >/dev/null 2>&1; cliclick c:$o; }
dbl() { local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); cliclick dc:$o; }
cat > /tmp/find.py <<'PY'
import json,sys
want=sys.argv[1]; n=int(sys.argv[2]); mode=sys.argv[3]
try: data=json.load(open('/tmp/ui.json'))
except Exception as e: print("ERRJSON",e,file=sys.stderr); sys.exit(1)
hits=[]
def walk(e):
    if isinstance(e,list):
        for x in e: walk(x)
        return
    if not isinstance(e,dict): return
    lab=(e.get('AXLabel') or ''); f=e.get('frame')
    ok=(lab==want) if mode=="eq" else (want.lower() in lab.lower())
    if ok and f and f.get('width',0)>0: hits.append((f['y'],f['x'],f['x']+f['width']/2,f['y']+f['height']/2))
    for c in e.get('children') or []: walk(c)
walk(data); hits.sort()
if len(hits)>=n: print(int(hits[n-1][2]),int(hits[n-1][3]))
else: sys.exit(1)
PY
uij() { axe describe-ui --udid "$UDID" > /tmp/ui.json 2>/dev/null & local p=$!; ( sleep 70; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; kill $w 2>/dev/null; }
tapl() { uij; local p=$(python3 /tmp/find.py "$1" "${2:-1}" "${3:-eq}"); if [ -n "$p" ]; then tapc $p; else echo "NON TROVATO: $1"; fi; }
labels() { uij; python3 -c "
import json
d=json.load(open('/tmp/ui.json')); out=[]
def w(e):
    if isinstance(e,list):
        for x in e: w(x)
        return
    if not isinstance(e,dict): return
    l=e.get('AXLabel'); f=e.get('frame') or {}
    if l: out.append(f\"{int(f.get('x',0)+f.get('width',0)/2)},{int(f.get('y',0)+f.get('height',0)/2)} {e.get('type','')}: {l[:90]}\")
    for c in e.get('children') or []: w(c)
w(d); print('\n'.join(out))" > "$OUT/labels_$1.txt" 2>&1; }
pal() { tm key-combo --modifiers 227,225 --key 19; sleep 1.5; tm type "$1"; sleep 2; }
editor_focus() { tapc 700 500; sleep 1; }
L() { tm type "$1"; sleep 1.2; tm key 41; tm key 40; sleep 0.6; }
D=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)
echo 'H4sIAAAAAAAAA+3TQWvbMBQAYJ/1K96cS8JCJidxmhq6XrbBDqOXHQolFDV+BhVLymTZrA3573tyMrrlsB6GB4P3QZDz9OQnJU/4PdwHbMJs95QMRZLVctmP5HyUq1wmWb6gnIvlajlPZDaXMktADrajX7RNUB4g8c6FP+W9Nv+fGsHXmw83BTS6CWiUR/jWUjsoqFr7rJ1FMYJPn2+/fCwAvXc0X2p4UCHo0HoFFmuwzsSsN0BRPC4qYOuMQRscaLNzPigbYs41lM4oWyoqiL6jl6muQ++uxTENHhtnhSixgq2qt65W9wZLrcadC3pSAICgDwQXVI1wBbL/WjkPHWgLMavoQ5GuKPoe8pfIb2tPD2+h6+c90oHsz+g7qNEeqwpB+4gHv4J0VFXrtZSpKFXQFNinD2kB8ymkisaMxi2Nd/RAscXmIHZe2zBODZ0BStT9DtPp2eHuLqawnsLlZjI5LYg/w6xsza4Zx0oUH+r/R7r/VELNYsmBarx2/2W+OL//85zv/z+xT59PnRs7eJ8+xf5d9P2bbSga+zv4Fg+HwVqQMcYYY4wxxhhjjDHGGGOMMcYYY4z9hR+K/RBbACgAAA==' | base64 -D | tar xzf - -C "$D/Documents/Python"
xcrun simctl terminate "$UDID" "$BUNDLE"; sleep 2
xcrun simctl spawn "$UDID" defaults write "$BUNDLE" ext.installed.v1 -array idle.error-lens idle.error-sound idle.bruh idle.confetti idle.word-count idle.todo-tree idle.pomodoro idle.file-header idle.coding-time idle.power-mode idle.pets idle.rubber-duck idle.motivator idle.daily-goal idle.bookmarks idle.better-comments idle.trailing-spaces idle.change-case idle.sort-lines idle.python-snippets idle.emoji idle.lorem idle.insert-tools idle.pep8 idle.json-tools idle.spell idle.indent idle.auto-run idle.wpm idle.clock idle.code-stats idle.last-edited idle.read-aloud idle.run-streak idle.quick-notes idle.color-info idle.zen idle.regex idle.break-reminder idle.flashcards idle.complexity idle.snippets idle.exam-timer 
xcrun simctl spawn "$UDID" defaults read "$BUNDLE" ext.installed.v1 | head -3
relaunch; sleep 30; shot y0
tapc 27 259; sleep 3; shot y1; labels y1
tapc 27 67; sleep 2
