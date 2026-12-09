# seq=1796849840
ax tap -x 700 -y 303
sleep 0.5
ax key 40; ax type 'def greet(name):'; shot a01
ax key 40; ax type 'if name:'; shot a02
ax key 40; ax type 'msg = "hi " + name'; shot a03
ax key 40; ax type 'for c in msg:'; shot a04
ax key 40; ax type 'print(c)'; shot a05
ax key 40; ax type 'return msg'; sleep 1; shot a06
ax key 40; ax key 40; ax type 'x = 1'; shot a07
for i in 1 2 3 4 5 6 7 8; do ax key 40; ax type "y$i = $i"; done; shot a08
sleep 1; shot a09
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do ax key 40; ax type "    z$i = $i"; done; shot a10
sleep 1; shot a11
ax gesture scroll-up --udid "$UDID"; sleep 0.5; shot a12
