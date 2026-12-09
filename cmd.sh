# seq=1796851904
axe key-combo --help 2>&1 | grep -E "axe key-combo|--" | head -12
sleep 4; shot b00
ax key-combo --modifiers 227 --key 4 ; sleep 1; ax key 42; sleep 2; shot b01
t() { ax type "$1"; sleep 2; ax key 41; }
t 'def f(x):'; ax key 40; sleep 2; shot b02
t 'if x > 0:'; ax key 40; sleep 2; shot b03
t 'return x'; ax key 40; sleep 2; shot b04
ax key 42; sleep 2; shot b05
t 'return -x'; ax key 40; ax key 40; sleep 2; shot b06
t 'for i in range(3):'; ax key 40; sleep 2; shot b07
t 'print(f(i))'; sleep 2; shot b08
ax key 40; sleep 3; shot b09
ui b09ui
