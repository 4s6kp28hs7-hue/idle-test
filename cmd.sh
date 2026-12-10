# seq=1796901328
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
mi() { tapc 600 200; sleep 0.7; tapc $1 49; sleep 1.5; tapc $2 $3; sleep 3; shot "mi_$4"; tm key 41; sleep 0.5; tm key 41; sleep 0.5; }
mi 48 100 78 f_newfile
mi 48 140 104 f_newnb
mi 48 100 226 f_save
mi 48 140 252 f_share
mi 48 120 287 f_prefs
mi 48 96 322 f_closeed
mi 87 108 225 e_find
mi 87 108 252 e_replace
mi 87 108 287 e_findfiles
mi 143 185 227 s_copydown
mi 143 185 338 s_cursorbelow
mi 143 185 365 s_nextocc
mi 143 185 427 s_column
mi 202 223 243 v_chat
mi 202 223 268 v_browser
mi 202 223 495 v_maxpanel
mi 202 223 522 v_pdf
mi 202 223 598 v_minimap
mi 202 223 738 v_twocol
mi 241 270 138 g_file
mi 241 270 165 g_line
mi 278 330 105 r_nodebug
mi 278 330 330 r_bp
mi 331 365 192 t_restart
mi 331 365 217 t_interp
mi 387 443 78 h_allcmd
mi 387 443 165 h_about
