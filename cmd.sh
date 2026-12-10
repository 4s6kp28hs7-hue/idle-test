# seq=1796895303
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
echo 'H4sIAAAAAAAAA+2aUW/bNhCA86xfcVAfKieqLcmS3aRZhi7zgAJZ06XeXrbAoGXaZi2RGkWl9oL89x1lp02Udt6A0tk6foBt6Y7i0SDvyBPZ7uwZJ0D6SVL/Is3f+jpMukEv7odh0Ed5vx8me5CYb9reXlUqIgH2pBDqr8pt0/9HaXcywWcjRUvVLlZmbOgO7sXx5/o/6sXh/f4Po6gf7EFgpjn3+Z/3/xOYsoxCVvGZgIJK4FVOJYMJA8lmxIepyCaMz3zIGWc5KQqUlYqlixWUqRRZ5kzoFKYV/4MJTkeht2wdOYCwKSzhBML1nWYqJLwDxkESPqMfCt6yhG/w8wzCD1JJVSU5LJ07N8+Wzn2LUdNiZNpit2mxa9pi3LQYm7aYNC0mpi32mhZ7pi32mxb7pi0+b1p8btriYdPioWmLYfAgBATGbT4MO8bjTvgg8IQmIo/h+N/uFGTGOGnPVZ4ZsrFl/g+COGnO/wEuCez8vwOO5+HJKSPiuIMXznFxsh4Oev4vpLgix53ixPQYtDwe6P+6m9vvSnM2tvp/t+n/YRzY9f9OSAUvRUbbmZh57rsSxML1IYID6LZeWL//+ml3eDEqMmEu+9/u/1HSa/p/H5cE1v93AMsLIZXO+osVkBJ44WxEOVF6XGRsjENDX2l1kSnH0YtXXrQzxsuCpNQLfOj5kAQtp5CMK8/N6YQRjCNSVHziTTNBlIcP5JRwXAm3fAwuWDbDMYfVektf11ayWleLFVMZ9dyScuGuJeVcvPdaNiB9cdD/x+u3f6xY8bERG1v8Pwx6QXP9H4dd6/+74NoBN6VZVrpH8Cvmntc6/6wlI7UqKErdnMjFRLznrl/rcqrIhCiCquubtagUlUzppga8fwJv9KISuFB0LMTit82z4OqRJmD/tsp9V4sv8auu6RPGUzGhG8N0SdNKYe49SjGuKNTyKss+2yhRqaJS9f+6/HQzdRyLQtiH6GMDl4/aonX8fJpiQvbUh2XrY2Mc0I/cqxXF7oJKTrOyoOlGAi4ned3OYqXmgnc3TZ2wssjIanSrfVNroeuuK9ctdPl4KiSGfdTHd+9HOeNCojRxbh57vFq+LO0ODieG6Z/gxmxsf//TjP9hEtn4vxOuXS7WEWEoclyyuVdCMR2QnvtweHljV1xfOe1OSqTC+Y2YOwigXfwf7f+j/wex3f/fBXf6PxeTKhMG3gNsjf9J1Oj/bhdFNv7vgE3GPqFcSQG3Y8FtATyB4fn350eQUpmSnNmZ4Kuk3WEckxKjB4C2+X/Yjx/k/72+9f9doFd/mAbXg8BzT/WdYpDOGbr8t+C2HF5rlbcp8VNFOBYgnDOYk7rI7Wu/qas3EuFaV3njg5IEwmBdklxJwlADByi6qWWufZv3bwDzPzquzB4A3O7/zff/URzZ/b+doI+0EEmJN/ZhvjmkItHlx7APc+hAdPc8inQcJRRqA0efb1l8PN8S+hBvnl6X0N8H65oXPkQftgZQTjKKiSZe2Ajw+Nzu/5e/mzr98zf8P+w+yP961v93wunF4OVwAMOX350NQHkEXr0etl44r16/HVwM9c05KPjl5dnPg7fghS3fi1D7dnA2OB1CWeUeacEPF+c/grKnBSwWi8VisVgsFovFYrFYLBaLxWKxWCwWi8VieTT+BMjF5HMAUAAA' | base64 -D | tar xzf - -C "$D/Documents/Python"
ls -R "$D/Documents/Python" | head -20
relaunch; sleep 25; shot w1
tapc 27 67; sleep 1.5; shot w2
