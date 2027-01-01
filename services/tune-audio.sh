#!/bin/sh
# Limit the CPU clock and give audio priority over other hardware interrupts.
# The interrupt threads need the kernel parameter 'threadirqs'. Needs root.
set -eu

CPU_MAX_MHZ=${CPU_MAX_MHZ:-1500}
CPUFREQ=${CPUFREQ:-/sys/devices/system/cpu/cpufreq}

# Order: sound card (90) > JACK (85), plugins (80) > USB MIDI (60) > the rest (50).
set_priority() { # name pattern, priority
    threads=$(ps -eo pid=,comm= | awk -v pattern="$1" '$2 ~ /^irq\// && $0 ~ pattern { print $1 }')
    [ -n "$threads" ] || { echo "No interrupt thread matches '$1'" >&2; return 0; }
    for pid in $threads; do
        chrt -f -p "$2" "$pid" || echo "Priority of thread $pid not changed" >&2
    done
}

# The sound card transfers its samples through the DMA controller.
set_priority 'dw_axi_dmac|DMA IRQ' 90
set_priority 'dwc2|1000480000[.]usb' 60

for file in "$CPUFREQ"/policy*/scaling_governor; do
    [ -e "$file" ] || continue
    echo performance > "$file" || echo "CPU governor not changed" >&2
done

# 0 means no limit. The kernel uses the nearest clock the CPU supports.
if [ "$CPU_MAX_MHZ" -gt 0 ]; then
    for file in "$CPUFREQ"/policy*/scaling_max_freq; do
        [ -e "$file" ] || continue
        echo "$((CPU_MAX_MHZ * 1000))" > "$file"
        echo "CPU limited to $(($(cat "$file") / 1000)) MHz"
    done
fi
