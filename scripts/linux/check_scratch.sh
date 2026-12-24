#!/usr/bin/env bash
#
# check_scratch.sh — is my scratch directory RAM-backed, and does it have room?
#
# Why this exists: on Day 1 I found that /tmp on this machine is a tmpfs, i.e.
# it lives in RAM, not on disk. Tools that spill to scratch — samtools sort,
# bwa, STAR, most assemblers — default to /tmp unless told otherwise. On a
# tmpfs that means a big sort eats memory until the job is OOM-killed, and the
# error you get back blames the tool, not the directory.
#
# So before a long run I check where scratch actually is and how big it is.
#
# Usage:
#   bash scripts/linux/check_scratch.sh [dir ...]      # default: $TMPDIR /tmp /var/tmp
#
set -uo pipefail

dirs=("$@")
if [ ${#dirs[@]} -eq 0 ]; then
    dirs=("${TMPDIR:-/tmp}" /tmp /var/tmp .)
fi

ram_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo)
printf 'Machine RAM: %.1f GB\n\n' "$(echo "$ram_kb" | awk '{print $1/1048576}')"

printf '%-14s %-10s %-8s %-8s %s\n' DIRECTORY FSTYPE SIZE AVAIL VERDICT
printf '%-14s %-10s %-8s %-8s %s\n' '-------------' '---------' '-------' '-------' '-------'

warned=0
seen=""
for d in "${dirs[@]}"; do
    [ -d "$d" ] || { printf '%-14s %s\n' "$d" 'does not exist'; continue; }

    # With TMPDIR unset the default list contains /tmp twice. Collapse entries
    # that resolve to the same place so each directory is reported once.
    real=$(readlink -f "$d")
    case ":$seen:" in
        *":$real:"*) continue ;;
    esac
    seen="$seen:$real"

    fstype=$(findmnt -no FSTYPE --target "$d" 2>/dev/null || echo '?')
    size=$(df -h "$d" 2>/dev/null | awk 'NR==2{print $2}')
    avail=$(df -h "$d" 2>/dev/null | awk 'NR==2{print $4}')

    case "$fstype" in
        tmpfs|ramfs)
            verdict='RAM-BACKED - do not sort big files here'
            warned=1
            ;;
        *)
            verdict='on disk - safe for scratch'
            ;;
    esac
    printf '%-14s %-10s %-8s %-8s %s\n' "$d" "$fstype" "$size" "$avail" "$verdict"
done

echo
echo "TMPDIR is currently: ${TMPDIR:-<unset — tools will default to /tmp>}"

if [ "$warned" -eq 1 ]; then
    cat <<'EOF'

A scratch directory above is in RAM. Before a sort-heavy run, point tools at
real disk instead:

    export TMPDIR=/var/tmp                 # most tools respect this
    samtools sort -T /var/tmp/sort_tmp ... # samtools takes an explicit prefix
    sort -T /var/tmp ...                   # GNU sort too

Otherwise the spill competes with the aligner for memory and the job dies
with an out-of-memory error that looks like the tool's fault.
EOF
fi
