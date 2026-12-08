#!/bin/sh
# Playback routing:
#   device 0 (FRDDR_A) -> TDMOUT_C -> TOACODEC -> internal codec -> 3.5mm AV jack
#   device 1 (FRDDR_B) -> TDMOUT_B -> TOHDMITX -> HDMI
# On S4 the sink that carries clean samples differs per output: HDMI uses
# SINK 1, the AV jack uses SINK 3. Any other combination plays hiss.
i=0
while [ ! -d /proc/asound/card0 ] && [ $i -lt 30 ]; do sleep 1; i=$((i+1)); done
C="amixer -c 0 -q sset"
for d in A B C; do
  for n in 1 2 3; do $C "FRDDR_$d SRC $n EN" off; done
done
# AV jack
$C 'FRDDR_A SINK 3 SEL' 'OUT 2'
$C 'FRDDR_A SRC 3 EN' on
$C 'TDMOUT_C SRC SEL' 'IN 0'
$C 'TOACODEC SRC' 'I2S C'
$C 'TOACODEC OUT EN' on
$C 'ACODEC' 100% on
# HDMI
$C 'FRDDR_B SINK 1 SEL' 'OUT 1'
$C 'FRDDR_B SRC 1 EN' on
$C 'TDMOUT_B SRC SEL' 'IN 1'
$C 'TOHDMITX I2S SRC' 'I2S B'
$C 'TOHDMITX' on
exit 0
