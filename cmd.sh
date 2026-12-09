# seq=1796852060
for i in $(seq 1 44); do
  ax key 40
  ax type "a$i = $i"
  case $i in 20|24|28|30|32|34|36|38|40|42|44) shot c$(printf %02d $i);; esac
done
sleep 2; shot c50
ax gesture scroll-up --udid "$UDID"; shot c51
ax gesture scroll-down --udid "$UDID"; shot c52
sleep 2; shot c53
