# seq=1796852223
ax key-combo --modifiers 227 --key 4; sleep 0.5; ax key 42; sleep 1
L() { ax type "$1"; sleep 0.8; ax key 41; ax key 40; }
L 'print("hello")'
L 'x = [1, 2, 3]'
L 'print(sum(x) * 2)'
L 'name = input("nome? ")'
L 'print("ciao", name)'
L 'print(1/0)'
sleep 2; shot d01
ax key-combo --modifiers 227 --key 21; sleep 20; shot d02
ax type 'Tom'; ax key 40; sleep 5; shot d03
logs
