# seq=1796856680
# watchdog=6600
# ===== Test notturno Idle Pro build 29 (autonomo) =====
tm() { axe "$@" --udid "$UDID" & local p=$!; ( sleep 12; kill -9 $p 2>/dev/null ) & local w=$!; wait $p; local r=$?; kill $w 2>/dev/null; [ $r -ne 0 ] && echo "[$r] axe $*"; return 0; }
win() { WIN=$(osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1' 2>/dev/null)
  WX=$(echo $WIN | cut -d, -f1 | tr -d ' '); WY=$(echo $WIN | cut -d, -f2 | tr -d ' '); WW=$(echo $WIN | cut -d, -f3 | tr -d ' '); WH=$(echo $WIN | cut -d, -f4 | tr -d ' '); }
tapc() { [ -z "$WW" ] && win; local o=$(python3 -c "
W=$WW;H=$WH;s=W/1032;ch=1376*s;top=$WY+H-ch
print(f'{round($WX+$1*s)},{round(top+$2*s)}')"); osascript -e 'tell application "Simulator" to activate' >/dev/null 2>&1; cliclick c:$o; echo "tap $1,$2 -> $o"; }
# tocca l'elemento con questa etichetta accessibile (n = quale, da 1)
cat > /tmp/find.py <<'PY'
import json,sys
want=sys.argv[1]; n=int(sys.argv[2]) if len(sys.argv)>2 else 1; mode=sys.argv[3] if len(sys.argv)>3 else "eq"
try: data=json.load(open('/tmp/ui.json'))
except Exception: sys.exit(1)
hits=[]
def walk(e):
    if isinstance(e,list):
        for x in e: walk(x); return
    if not isinstance(e,dict): return
    lab=(e.get('AXLabel') or '') ; val=str(e.get('AXValue') or '')
    ok = (lab==want) if mode=="eq" else (want.lower() in lab.lower() or want.lower() in val.lower())
    f=e.get('frame')
    if ok and f and f.get('width',0)>0: hits.append((f['y'],f['x'],f['x']+f['width']/2,f['y']+f['height']/2,lab))
    for c in e.get('children') or []: walk(c)
walk(data)
hits.sort()
if len(hits)>=n: h=hits[n-1]; print(int(h[2]),int(h[3]))
else: sys.exit(1)
PY
tapl() { axe describe-ui --udid "$UDID" > /tmp/ui.json 2>/dev/null; local p=$(python3 /tmp/find.py "$1" "${2:-1}" "${3:-eq}"); if [ -n "$p" ]; then tapc $p; else echo "NON TROVATO: $1"; fi; }
labels() { axe describe-ui --udid "$UDID" > /tmp/ui.json 2>/dev/null; python3 -c "
import json
d=json.load(open('/tmp/ui.json')); out=[]
def w(e):
    if isinstance(e,list): [w(x) for x in e]; return
    if not isinstance(e,dict): return
    l=e.get('AXLabel'); f=e.get('frame') or {}
    if l: out.append(f\"{int(f.get('x',0))},{int(f.get('y',0))} {e.get('type','')}: {l}\")
    for c in e.get('children') or []: w(c)
w(d); print('\n'.join(out))" > "$OUT/labels_$1.txt"; }
pal() { tm key-combo --modifiers 227,225 --key 19; sleep 1.5; tm type "$1"; sleep 2; shot "$2a"; tm key 40; sleep ${3:-3}; shot "$2b"; tm key 41; sleep 0.5; }
sec() { echo "===== $1 $(date +%H:%M:%S)"; checkpoint "$1"; }
editor_focus() { tapc 700 700; sleep 1; }
clear_editor() { editor_focus; tm key-combo --modifiers 227 --key 4; sleep 0.8; tm key 42; sleep 1.5; }
L() { tm type "$1"; sleep 1.2; tm key 41; tm key 40; sleep 0.6; }   # una riga + Esc (chiude i suggerimenti) + Invio

win; echo "finestra: $WIN"
shot s000; labels start

# ---------- 1. BUG-001: numeri di riga (con diagnostica) ----------
sec bug001
clear_editor
L 'def f(x):'; L 'if x > 0:'; L 'return x'; tm key 42; tm key 42; tm key 42; tm key 42; L 'return -x'
L ''; tm key-combo --modifiers 227 --key 42 >/dev/null 2>&1
L 'for i in range(3):'; L 'print(f(i))'
sleep 4; shot b1_00
for i in $(seq 1 46); do tm key 40; tm type "a$i = $i"; sleep 0.5; case $i in 30|36|40|43|46) sleep 1; shot b1_$i;; esac; done
sleep 6; shot b1_60
tm gesture scroll-up; sleep 2; shot b1_61
tm gesture scroll-down; sleep 3; shot b1_62
dbg 600

# ---------- 2. Chiusura automatica, Backspace, completamento ----------
sec editing
clear_editor
tm type 'x = ('; sleep 1; shot e1_paren
tm type '1, 2'; tm type ')'; sleep 1; shot e1_over
tm key 40; tm type 's = "ab'; sleep 1; tm type '"'; sleep 1; shot e1_quote
tm key 40; tm type 'for c in s:'; tm key 40; sleep 1; tm type 'print(c)'; sleep 1.5; shot e1_popup
tm key 40; sleep 2; shot e1_enter
tm key 40; tm key 42; sleep 1; shot e1_bksp

# ---------- 3. Esecuzione, debugger ----------
sec debug
clear_editor
L 'def area(b, h):'; L 'r = b * h / 2'; L 'return r'; tm key 42; tm key 42; tm key 42; tm key 42
L 'tot = 0'; L 'for k in range(1, 4):'; L 'tot = tot + area(k, 2)'; tm key 42; tm key 42; tm key 42; tm key 42
L 'print("totale", tot)'
sleep 3; shot d0_code
tm key-combo --modifiers 227 --key 21; sleep 25; shot d0_run
tapc 345 178; sleep 1; shot d1_bp          # breakpoint sulla riga 3 (r = …)
tm key 62; sleep 25; shot d1_f5              # F5
labels debug
tm key 67; sleep 3; shot d1_f10             # F10
tm key 68; sleep 3; shot d1_f11             # F11
tm key 62; sleep 4; shot d1_cont
tm key 62; sleep 4; shot d1_cont2
tm key-combo --modifiers 225 --key 62; sleep 3; shot d1_stop

# ---------- 4. Terminale ----------
sec terminal
tapl "TERMINAL"; sleep 1
tapc 650 1200; sleep 1
tm type 'python3'; tm key 40; sleep 8; shot t1_repl
tm type '2 ** 10'; tm key 40; sleep 2
tm type 'import math; math.pi'; tm key 40; sleep 2; shot t1_expr
tm type 'exit()'; tm key 40; sleep 2
tm type 'ls'; tm key 40; sleep 2
tm type 'pwd'; tm key 40; sleep 2; shot t1_ls
tm type 'pip install six'; tm key 40; sleep 20; shot t1_pip
tm type 'python3 main.py'; tm key 40; sleep 15; shot t1_runfile

# ---------- 5. numpy / matplotlib ----------
sec libs
clear_editor
L 'import numpy as np'; L 'import matplotlib.pyplot as plt'; L 'x = np.linspace(0, 6, 50)'; L 'plt.plot(x, np.sin(x))'; L 'plt.show()'; L 'print(np.mean(x))'
tm key-combo --modifiers 227 --key 21; sleep 60; shot l1_plot

# ---------- 6. Palette comandi: viste e funzioni ----------
sec palette
for k in "New Jupyter Notebook:p_nb" "Visualize:p_vis" "Color Theme:p_theme" "Split Editor:p_split" "Zen Mode:p_zen" "Keyboard Shortcuts:p_keys" "Fold All:p_fold" "Unfold All:p_unfold" "Toggle Minimap:p_minimap" "Browser:p_browser" "Local History:p_hist" "Select Interpreter:p_interp" "Live Preview:p_live" "Remote:p_remote" "Pet:p_pet"; do
  pal "${k%%:*}" "${k##*:}" 4
done

# ---------- 7. Notebook ----------
sec notebook
pal "New Jupyter Notebook" nb0 4
tm type 'x = 21 * 2'; sleep 1; tm key-combo --modifiers 225 --key 40; sleep 15; shot nb1
tm type 'print(x)'; sleep 1; tm key-combo --modifiers 225 --key 40; sleep 6; shot nb2
labels notebook

# ---------- 8. Estensioni: installarle tutte ----------
sec extensions
tm key-combo --modifiers 227,225 --key 27; sleep 3; shot x0      # ⌘⇧X
labels ext0
for round in 1 2 3 4 5 6 7 8 9 10 11 12; do
  for n in 1 2 3 4 5 6; do tapl "Install"; sleep 2; done
  shot x_r$round
  tm gesture scroll-down --distance 0.3; sleep 1
done
labels ext1
tm gesture scroll-up --distance 0.9; sleep 1; shot x_done1
tm gesture scroll-up --distance 0.9; sleep 1; shot x_done2
editor_focus

# ---------- 9. Estensioni: comandi dalla palette ----------
sec extcmds
clear_editor
L '# TODO: provare le estensioni'; L 'def saluta(nome):'; L 'print("ciao", nome)   '; tm key 42; tm key 42; tm key 42; tm key 42
L 'saluta("Tom")'; L 'print(1/0)'
sleep 2; shot xc0
tm key-combo --modifiers 227 --key 21; sleep 20; shot xc_run_error
i=0
for k in "Zen of Python" "Lorem" "Insert Date" "UUID" "Change Case" "Sort Lines" "Emoji" "Pomodoro" "Exam Timer" "Bookmark" "Quick Notes" "Flashcards" "Regex" "Read Aloud" "Word Count" "Typing Speed" "Code Stats" "Complexity" "PEP 8" "Trailing" "JSON" "Spell" "Color Info" "Rubber Duck" "Motivator" "Daily Goal" "Break Reminder" "File Header" "Snippet" "Course Snippets" "Error Sound" "Confetti" "Power Mode" "Clock" "Run Streak" "Coding Time" "Last Edited" "Better Comments" "TODO Tree" "Indent Rainbow" "Auto Run" "Bruh" "Pets"; do
  i=$((i+1)); n=$(printf %02d $i)
  tm key-combo --modifiers 227,225 --key 19; sleep 1.2; tm type "$k"; sleep 1.5; shot "xp${n}a"
  tm key 40; sleep 3; shot "xp${n}b"; tm key 41; sleep 0.5; tm key 41; sleep 0.5
  [ $((i % 10)) -eq 0 ] && checkpoint "extcmds $i"
done

# ---------- 10. Impostazioni, Accounts, menu ----------
sec settings
tm key-combo --modifiers 227 --key 54; sleep 3; shot s1      # ⌘,
for k in 1 2 3 4 5 6; do tm gesture scroll-down --distance 0.5; sleep 1; shot s1_$k; done
labels settings
tm key 41; sleep 1
for x in 48 87 143 202 241 278 331 387; do tapc $x 49; sleep 1.5; shot mn_$x; tm key 41; sleep 0.5; done

# ---------- 11. Orizzontale ----------
sec landscape
osascript -e 'tell application "Simulator" to activate' -e 'tell application "System Events" to keystroke (ASCII character 29) using command down'; sleep 5; WW=""; win
shot o1; labels landscape
tm key-combo --modifiers 227 --key 21; sleep 15; shot o2

logs 400; syslog 10m; crashes; dbg 2000
echo "FINE $(date +%H:%M:%S)"
