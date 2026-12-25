#!/bin/dash
# W1 BT: wait for the SDIO BT channel (created by sdio_bt.ko) and for the
# Bluetooth UART. In the mainline DTB serial@80000 is serial1 -> /dev/ttyS1
# (the old 6.18 DTB exposed it as /dev/ttyS2).
i=0
while [ ! -e /dev/stpbt ] && [ $i -lt 30 ]; do sleep 1; i=$((i+1)); done
i=0
while [ ! -e /dev/ttyS1 ] && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
if [ -e /dev/ttyS1 ] && [ ! -e /dev/ttyS2 ]; then
    : > /dev/kmsg 2>/dev/null
    echo "w1-bt: using $(ls -la /dev/ttyS1 2>&1)" > /dev/kmsg 2>/dev/null
fi
exit 0
