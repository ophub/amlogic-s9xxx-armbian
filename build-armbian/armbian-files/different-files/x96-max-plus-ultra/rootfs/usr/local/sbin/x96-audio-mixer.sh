#!/bin/sh
# x96-audio-mixer.sh - configure the DAPM mixer for the X96AUDIO card
# (X96 Max Plus Ultra, Amlogic S905X4/SC2, mainline axg-sound-card).
#
# The mainline axg-sound-card driver does not enable its DAPM switches/muxes
# automatically. Without these settings the DAPM graph stays powered off
# (all widgets pwr=0) and playback is silent.
#
# Usage: x96-audio-mixer.sh [card-index-or-id]
set -u

CARD="${1:-}"
if [ -z "$CARD" ]; then
    if [ -r /proc/asound/cards ]; then
        CARD=$(awk '/X96AUDIO/ {print $1; exit}' /proc/asound/cards)
    fi
fi
if [ -z "$CARD" ]; then
    echo "x96-audio-mixer: X96AUDIO card not found in /proc/asound/cards" >&2
    exit 1
fi
if ! command -v amixer >/dev/null 2>&1; then
    echo "x96-audio-mixer: amixer not found (install alsa-utils)" >&2
    exit 1
fi

# Use `amixer contents` (full names), because `scontrols` shows shortened
# names for some DAPM controls (e.g. 'ACODEC', 'TOHDMITX').
list_controls() {
    amixer -c "$CARD" contents 2>/dev/null |
        sed -n "s/^numid=[0-9]*,iface=[A-Z]*,name='\([^']*\)'.*/\1/p" |
        sort -u
}

find_ctl() {
    list_controls | grep -E "$1" | head -n 1
}

apply_ctl() {
    pattern="$1"
    value="$2"
    label="$3"
    name=$(find_ctl "$pattern")
    if [ -z "$name" ]; then
        echo "x96-audio-mixer: control not found: $label (pattern: $pattern)" >&2
        return 1
    fi
    if amixer -c "$CARD" cset "name=$name" "$value" >/dev/null 2>&1; then
        echo "ok: $name = $value"
        return 0
    fi
    echo "x96-audio-mixer: failed to set: $name = $value" >&2
    return 1
}

rc=0

# Analog playback path:
# FRDDR_A -> TDMOUT_B -> TDMIF_B -> TOACODEC -> T9015 -> 10U2 amp -> Lineout
apply_ctl '^FRDDR_A SRC 1 EN( Switch)?$' on 'FRDDR_A SRC 1 EN' || rc=1
apply_ctl '^FRDDR_A SINK 1 SEL$' 'OUT 1' 'FRDDR_A SINK 1 SEL' || rc=1
apply_ctl '^TDMOUT_B SRC SEL$' 'IN 0' 'TDMOUT_B SRC SEL' || rc=1
apply_ctl '^TOACODEC SRC$' 'I2S B' 'TOACODEC SRC' || rc=1
apply_ctl '^TOACODEC OUT EN( Switch)?$' on 'TOACODEC OUT EN' || rc=1
apply_ctl '^ACODEC Playback Switch$' on 'ACODEC Playback Switch' || rc=1
apply_ctl '^ACODEC Playback Volume$' '85%' 'ACODEC Playback Volume' || rc=1

# HDMI playback path:
# TDMIF_B -> TOHDMITX -> dw-hdmi
if [ -n "$(find_ctl '^TOHDMITX Switch$')" ]; then
    apply_ctl '^TOHDMITX Switch$' on 'TOHDMITX Switch' || rc=1
else
    apply_ctl '^TOHDMITX I2S OUT EN( Switch)?$' on 'TOHDMITX I2S OUT EN' || rc=1
fi
apply_ctl '^TOHDMITX I2S SRC$' 'I2S B' 'TOHDMITX I2S SRC' || rc=1

# Keep the T9015 in stereo mode if the control exists.
if [ -n "$(find_ctl '^ACODEC Playback Channel Mode$')" ]; then
    apply_ctl '^ACODEC Playback Channel Mode$' 'Stereo' 'ACODEC Playback Channel Mode' || rc=1
fi

if [ "$rc" -eq 0 ]; then
    echo "x96-audio-mixer: all controls applied on card $CARD"
else
    echo "x96-audio-mixer: some controls failed on card $CARD" >&2
fi
exit "$rc"
