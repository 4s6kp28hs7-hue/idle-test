# seq=1796893870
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
uij() { axe describe-ui --udid "$UDID" > /tmp/ui.json 2>/dev/null & local p=$!; ( sleep 25; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; kill $w 2>/dev/null; }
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
sec() { echo "===== $1 $(date +%H:%M:%S)"; }
sec terminal
tm key-combo --modifiers 224 --key 53; sleep 2; shot t0     # ctrl+` apre il terminale
labels t0
tapl "TERMINAL"; sleep 1
tapc 650 1180; sleep 1
tm type 'echo ciao'; tm key 40; sleep 2
tm type 'python3'; tm key 40; sleep 10; shot t1
tm type '2 ** 10'; tm key 40; sleep 2
tm type 'import math; math.pi'; tm key 40; sleep 2
tm type 'for i in range(3):'; tm key 40; sleep 1; tm type '    print(i)'; tm key 40; sleep 1; tm key 40; sleep 3; shot t2
tm type 'exit()'; tm key 40; sleep 2
tm type 'ls'; tm key 40; sleep 2; tm type 'pwd'; tm key 40; sleep 2
tm type 'mkdir prova'; tm key 40; sleep 2; tm type 'cd prova'; tm key 40; sleep 1; tm type 'ls -la'; tm key 40; sleep 2; tm type 'cd ..'; tm key 40; sleep 1; shot t3
tm type 'pip install six'; tm key 40; sleep 25; shot t4
tm type 'python3 main.py'; tm key 40; sleep 15; shot t5
tm type 'clear'; tm key 40; sleep 2; shot t6
tm type 'help'; tm key 40; sleep 2; shot t7
labels t7
