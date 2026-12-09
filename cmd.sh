# seq=1796852302
i=0
for x in 48 87 143 202 241 278 331 387; do i=$((i+1)); ax tap -x $x -y 49; sleep 1.5; shot m0$i; ax key 41; sleep 0.5; done
j=0
for y in 138 186 236 283 330 378; do j=$((j+1)); ax tap -x 27 -y $y; sleep 2; shot v0$j; done
ax tap -x 27 -y 90; sleep 1
ax tap -x 27 -y 1253; sleep 2; shot v07; ax key 41; sleep 0.5
ax tap -x 27 -y 1300; sleep 2; shot v08; ax key 41; sleep 0.5
k=0
for x in 882 908 934 960 986 1012; do k=$((k+1)); ax tap -x $x -y 49; sleep 2; shot t0$k; ax key 41; sleep 0.5; done
