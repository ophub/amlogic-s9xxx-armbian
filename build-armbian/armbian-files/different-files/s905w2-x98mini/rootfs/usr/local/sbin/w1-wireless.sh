#!/bin/sh
# Bring up the Amlogic W1 (W155S1) Wi-Fi + Bluetooth combo on X98mini.
# The Wi-Fi/SDIO stack must be up (it powers the shared chip) before the
# serdev Bluetooth driver (hci_uart/hci_aml) is loaded, so hci_uart is
# blacklisted for udev autoload and loaded explicitly at the end.
modprobe rfkill 2>/dev/null
modprobe cfg80211 2>/dev/null
modprobe mac80211 2>/dev/null
modprobe aml_sdio 2>/dev/null
sleep 2
modprobe vlsicomm 2>/dev/null
modprobe sdio_bt 2>/dev/null
sleep 1
modprobe bluetooth 2>/dev/null
modprobe hci_uart 2>/dev/null
exit 0
