#!/bin/sh
# Install the packages the X96 Max Plus Ultra needs on top of the base image:
#   bluez       - bluetoothd / bluetoothctl for the W1 Bluetooth (hci0)
#   ir-keytable - loads /etc/rc_keymaps/x96air.toml into meson-ir
# Best effort: if there is no network yet, the unit runs again on next boot.
miss=""
for p in bluez ir-keytable; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" || miss="$miss $p"
done
if [ -z "$miss" ]; then
    touch /var/lib/x96-packages.done
    exit 0
fi
echo "x96-packages: installing$miss"
apt-get update -qq || exit 1
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $miss || exit 1
touch /var/lib/x96-packages.done
systemctl enable --now bluetooth 2>/dev/null || true
exit 0
