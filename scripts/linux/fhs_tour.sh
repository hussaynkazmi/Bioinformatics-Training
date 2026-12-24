#!/usr/bin/env bash
#
# fhs_tour.sh — a guided tour of this machine's Filesystem Hierarchy Standard
# layout, written from a bioinformatics point of view.
#
# Day 1 of my training program. The point isn't to memorise a diagram of the
# Linux tree, it's to be able to answer the questions that actually come up
# when you install and run sequencing tools on a shared machine:
#   - where did this binary come from, and which copy am I running?
#   - where will a tool write its config, its logs, its scratch files?
#   - which directory is going to run out of space at 3am mid-pipeline?
#
# Usage:
#   bash scripts/linux/fhs_tour.sh [command-to-trace]
#
# Example:
#   bash scripts/linux/fhs_tour.sh samtools
#
set -uo pipefail

TRACE_CMD="${1:-bash}"

hr()      { printf '\n\033[1m── %s %s\033[0m\n' "$1" "$(printf '─%.0s' $(seq 1 $((60 - ${#1}))))"; }
note()    { printf '   \033[2m%s\033[0m\n' "$*"; }

# ---------------------------------------------------------------------------
hr "1. Top-level layout"
# Every directory under / has a defined job. The ones that matter most to me:
#   /bin  /sbin  /lib   essential binaries and libraries for booting
#   /usr                everything else the distro installs (the bulk of it)
#   /usr/local          software *I* install, kept apart from the package manager
#   /opt                self-contained third-party packages, common for bioinfo tools
#   /etc                system-wide configuration, text files, no binaries
#   /var                data that changes while the system runs: logs, caches, spool
#   /tmp  /var/tmp      scratch space (one cleared on reboot, one not)
#   /proc /sys          not real files — kernel state exposed as a filesystem
ls -l / | awk '$NF !~ /^wsl/ {print "   " $0}'

# ---------------------------------------------------------------------------
hr "2. The /usr merge"
# On modern Ubuntu, /bin /sbin /lib are symlinks into /usr. Historically they
# were separate: /bin had to work before /usr was mounted. That distinction is
# gone, which is why `ls -l /` shows arrows rather than directories.
for d in /bin /sbin /lib /lib64; do
    if [ -L "$d" ]; then
        printf '   %-7s -> %s  (symlink)\n' "$d" "$(readlink "$d")"
    elif [ -d "$d" ]; then
        printf '   %-7s    real directory\n' "$d"
    else
        printf '   %-7s    absent on this system\n' "$d"
    fi
done
note "same inode => same directory, reached by two names:"
stat -c '     %i  %n' /bin /usr/bin 2>/dev/null

# ---------------------------------------------------------------------------
hr "3. Which copy am I actually running?  ($TRACE_CMD)"
# This is the single most useful habit on a shared cluster. Three different
# versions of a tool on one PATH is normal; silently running the wrong one is
# how irreproducible results happen.
note "PATH, in search order:"
printf '%s\n' "$PATH" | tr ':' '\n' | nl -w6 -s'  ' | sed 's/^/   /'
echo
if command -v "$TRACE_CMD" >/dev/null 2>&1; then
    note "type -a shows every match, first line wins:"
    type -a "$TRACE_CMD" | sed 's/^/     /'
    resolved=$(command -v "$TRACE_CMD")
    note "resolved:  $resolved"
    note "real path: $(readlink -f "$resolved")"
    note "package:   $(dpkg -S "$(readlink -f "$resolved")" 2>/dev/null || echo 'not from a .deb — locally installed or in an env')"
else
    note "$TRACE_CMD is not on PATH on this machine."
fi

# ---------------------------------------------------------------------------
hr "4. Where software gets installed, and by whom"
# Keeping these straight is what stops a conda env, an apt package and a
# hand-compiled binary from shadowing each other.
printf '   %-22s %-10s %s\n' DIRECTORY ENTRIES "WHO PUTS THINGS THERE"
for d in /usr/bin /usr/local/bin /opt "$HOME/.local/bin" "$HOME/bin"; do
    if [ -d "$d" ]; then
        n=$(find "$d" -maxdepth 1 -mindepth 1 2>/dev/null | wc -l)
    else
        n="-"
    fi
    case "$d" in
        /usr/bin)        who="the distro's package manager (apt)" ;;
        /usr/local/bin)  who="me, system-wide (make install)" ;;
        /opt)            who="self-contained vendor/bioinfo packages" ;;
        *.local/bin)     who="me, this user only (pip install --user)" ;;
        *)               who="me, this user only (hand-placed)" ;;
    esac
    printf '   %-22s %-10s %s\n' "$d" "$n" "$who"
done

# ---------------------------------------------------------------------------
hr "5. /etc — system configuration"
# Text files only, no binaries. If a tool reads a system-wide setting, it is
# almost certainly from here.
note "total config files: $(find /etc -maxdepth 1 -type f 2>/dev/null | wc -l) at top level, $(find /etc -maxdepth 1 -type d 2>/dev/null | wc -l) subdirectories"
for f in /etc/os-release /etc/passwd /etc/fstab /etc/environment; do
    if [ -r "$f" ]; then
        printf '   %-22s %6s bytes   %s\n' "$f" "$(stat -c %s "$f")" "$(head -1 "$f" | cut -c1-40)"
    fi
done

# ---------------------------------------------------------------------------
hr "6. /var — data that grows while the machine runs"
# This is the directory that fills up. Logs, package caches, and on a real
# server, databases and spool files.
du -sh /var/* 2>/dev/null | sort -rh | head -8 | sed 's/^/   /'
note "/var/log holds $(find /var/log -type f 2>/dev/null | wc -l) log files"

# ---------------------------------------------------------------------------
hr "7. Scratch space — /tmp vs /var/tmp"
# samtools sort, BWA, and most assemblers spill to scratch. Knowing which one
# they use, and how big it is, prevents a lot of 3am failures.
for d in /tmp /var/tmp; do
    printf '   %-10s %-8s perms=%s  avail=%s\n' \
        "$d" \
        "$([ -d "$d" ] && echo exists || echo missing)" \
        "$(stat -c %A "$d" 2>/dev/null)" \
        "$(df -h "$d" 2>/dev/null | awk 'NR==2{print $4}')"
done
note "the trailing 't' in drwxrwxrwt is the sticky bit: anyone may create files,"
note "but only the owner may delete their own — that's what makes /tmp shareable."
note "TMPDIR is currently: ${TMPDIR:-<unset, tools will default to /tmp>}"

# ---------------------------------------------------------------------------
hr "8. /proc and /sys — kernel state as files"
# Not on disk. Reading these is how free, ps and top get their numbers.
printf '   %-28s %s\n' "/proc/cpuinfo processors:" "$(grep -c ^processor /proc/cpuinfo)"
printf '   %-28s %s\n' "/proc/meminfo MemTotal:"   "$(awk '/MemTotal/{printf "%.1f GB", $2/1048576}' /proc/meminfo)"
printf '   %-28s %s\n' "kernel (/proc/version):"   "$(cut -d' ' -f3 /proc/version)"
printf '   %-28s %s\n' "uptime (/proc/uptime):"    "$(awk '{printf "%.1f hours", $1/3600}' /proc/uptime)"
note "size of /proc/meminfo on disk: $(stat -c %s /proc/meminfo) bytes — it has no size, it's generated on read"

# ---------------------------------------------------------------------------
hr "9. Mounts and free space"
# Where the actual storage is, and how much room a pipeline has to work in.
df -h -x tmpfs -x devtmpfs 2>/dev/null | sed 's/^/   /'

hr "done"
note "Run with a tool name to trace it, e.g.: bash $0 python3"
