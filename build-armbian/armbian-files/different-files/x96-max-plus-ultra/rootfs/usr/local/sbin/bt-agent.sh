#!/bin/sh
# Keep a bluetoothctl pairing agent registered, so a PC or phone can pair
# with the box (hci0) without a PIN prompt on the box side.
# Needs the bluez package; waits for it if it is installed later.
while ! command -v bluetoothctl >/dev/null 2>&1; do sleep 10; done
while true; do
    { echo 'agent NoInputNoOutput'; echo 'default-agent'; sleep 2147483647; } | bluetoothctl
    sleep 5
done
