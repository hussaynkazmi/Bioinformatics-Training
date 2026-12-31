#!/usr/bin/env bash
#
# resource_report.sh - pre-flight check before starting a long job.
#
# Written on Day 4. Every check here maps to a way a long run actually dies:
#   - not enough available RAM   the OOM killer takes it with SIGKILL, so no
#                                cleanup and no usable output (Day 3)
#   - active swapping            the job doesn't fail, it just takes 10-100x
#                                longer, which is worse because you wait
#   - a filesystem near full     fails hours in, after the expensive part
#   - inodes exhausted           "No space left on device" with df showing
#                                plenty of free bytes - per-sample pipelines
#                                writing thousands of small files hit this
#   - deleted-but-open files     space that df counts and du cannot see; the
#                                single most common cause of "scratch is full
#                                but there's nothing in it"
#   - RAM-backed scratch         writing to a tmpfs consumes the memory you
#                                were going to sort with (Day 1)
#   - an over-advertised disk    a sparse virtual disk reports space its
#                                backing store does not have (Day 4, WSL)
#
# Usage:
#   bash scripts/linux/resource_report.sh [DIR]          # default: .
#   bash scripts/linux/resource_report.sh --min-avail 8G /scratch
#   bash scripts/linux/resource_report.sh --quiet .      # warnings only
#
# Exit: 0 all clear (or warnings only), 1 one or more FAIL, 2 usage error.

set -uo pipefail

QUIET=0
TARGET="."
MIN_AVAIL_KB=0          # 0 = report, don't judge
DISK_WARN=85
DISK_FAIL=95

to_kb() {   # 8G / 512M / 1024K / plain kB
    local v="${1^^}"
    case "$v" in
        *G) echo $(( ${v%G} * 1024 * 1024 )) ;;
        *M) echo $(( ${v%M} * 1024 )) ;;
        *K) echo "${v%K}" ;;
        *)  echo "$v" ;;
    esac
}

while [ $# -gt 0 ]; do
    case "$1" in
        --min-avail) MIN_AVAIL_KB=$(to_kb "${2:?--min-avail needs a value}"); shift 2 ;;
        --quiet)     QUIET=1; shift ;;
        -h|--help)   sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *)  TARGET="$1"; shift ;;
    esac
done
[ -d "$TARGET" ] || { echo "not a directory: $TARGET" >&2; exit 2; }

PASS=0; WARN=0; FAIL=0
hr()   { [ "$QUIET" -eq 1 ] || printf '\n\033[1m-- %s\033[0m\n' "$1"; }
ok()   { PASS=$((PASS+1)); [ "$QUIET" -eq 1 ] || printf '  \033[32mPASS\033[0m  %s\n' "$*"; }
warn() { WARN=$((WARN+1)); printf '  \033[33mWARN\033[0m  %s\n' "$*"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m  %s\n' "$*"; }
note() { [ "$QUIET" -eq 1 ] || printf '        \033[2m%s\033[0m\n' "$*"; }
gb()   { awk -v k="$1" 'BEGIN{printf "%.1f", k/1048576}'; }

# --------------------------------------------------------------------------
hr "memory"

mem_total=$(awk '/^MemTotal:/{print $2}'     /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
mem_free=$(awk  '/^MemFree:/{print $2}'      /proc/meminfo)
shmem=$(awk     '/^Shmem:/{print $2}'        /proc/meminfo)
swap_total=$(awk '/^SwapTotal:/{print $2}'   /proc/meminfo)
swap_free=$(awk '/^SwapFree:/{print $2}'     /proc/meminfo)
swap_used=$(( swap_total - swap_free ))

printf '        total %s GB | available %s GB | free %s GB\n' \
       "$(gb $mem_total)" "$(gb $mem_avail)" "$(gb $mem_free)"
note "'free' is not the number you want - idle RAM is used as reclaimable"
note "page cache. 'available' is the kernel's estimate of what a new process"
note "can get without swapping. Size jobs from available."

if [ "$MIN_AVAIL_KB" -gt 0 ]; then
    if [ "$mem_avail" -lt "$MIN_AVAIL_KB" ]; then
        bad "available RAM $(gb $mem_avail) GB is below the $(gb $MIN_AVAIL_KB) GB this job needs"
        note "Starting anyway risks an OOM kill: SIGKILL, no cleanup, no output."
    else
        ok "available RAM $(gb $mem_avail) GB meets the $(gb $MIN_AVAIL_KB) GB requested"
    fi
else
    ok "available RAM: $(gb $mem_avail) GB (no --min-avail given, not judged)"
fi

# tmpfs content is charged to memory and is NOT reclaimable while it exists
if [ "$shmem" -gt $(( 1024 * 1024 )) ]; then
    warn "tmpfs/shared memory holds $(gb $shmem) GB"
    note "Files in a tmpfs (/tmp, /dev/shm) occupy RAM and, unlike page cache,"
    note "cannot be reclaimed while they exist. That is memory your job cannot have."
else
    ok "tmpfs/shared memory: $(gb $shmem) GB"
fi

if [ "$swap_total" -eq 0 ]; then
    ok "no swap configured (a job that exceeds RAM will fail fast, not thrash)"
elif [ "$swap_used" -gt $(( swap_total / 2 )) ]; then
    warn "swap is $(( swap_used * 100 / swap_total ))% used ($(gb $swap_used) GB)"
    note "Heavy swapping makes a job 10-100x slower. Check vmstat's si/so columns."
else
    ok "swap: $(gb $swap_used) GB of $(gb $swap_total) GB used"
fi

# --------------------------------------------------------------------------
hr "cpu load"

cores=$(nproc)
read -r l1 l5 l15 _ < /proc/loadavg
printf '        load %s / %s / %s (1/5/15 min) across %s cores\n' "$l1" "$l5" "$l15" "$cores"
note "Load counts processes running OR blocked in uninterruptible I/O, so it"
note "can be high while the CPUs are idle - that means storage, not compute."

if awk -v l="$l1" -v c="$cores" 'BEGIN{exit !(l > c)}'; then
    warn "1-minute load ($l1) exceeds core count ($cores) - the machine is already busy"
else
    ok "1-minute load $l1 is within $cores cores"
fi

# --------------------------------------------------------------------------
hr "filesystems"

df -P -k 2>/dev/null | awk 'NR>1' | while read -r fs blocks used avail pct mount; do
    case "$fs" in none|tmpfs|devtmpfs|overlay|rootfs) continue ;; esac
    pct=${pct%\%}
    [ "$pct" -eq "$pct" ] 2>/dev/null || continue
    if   [ "$pct" -ge "$DISK_FAIL" ]; then printf 'FAIL\t%s\t%s\t%s\n' "$mount" "$pct" "$(gb $avail)"
    elif [ "$pct" -ge "$DISK_WARN" ]; then printf 'WARN\t%s\t%s\t%s\n' "$mount" "$pct" "$(gb $avail)"
    else                                   printf 'OK\t%s\t%s\t%s\n'   "$mount" "$pct" "$(gb $avail)"
    fi
done > /tmp/.rr_df.$$ 2>/dev/null

while IFS=$'\t' read -r verdict mount pct availgb; do
    case "$verdict" in
        FAIL) bad  "$mount is ${pct}% full (${availgb} GB left)" ;;
        WARN) warn "$mount is ${pct}% full (${availgb} GB left)" ;;
        *)    ok   "$mount is ${pct}% full (${availgb} GB left)" ;;
    esac
done < /tmp/.rr_df.$$
rm -f /tmp/.rr_df.$$

# inodes - the failure that looks like a disk-full error but isn't
df -P -i 2>/dev/null | awk 'NR>1' | while read -r fs inodes iused ifree pct mount; do
    case "$fs" in none|tmpfs|devtmpfs|overlay|rootfs) continue ;; esac
    pct=${pct%\%}
    [ "$pct" -eq "$pct" ] 2>/dev/null || continue
    [ "$inodes" -eq 0 ] 2>/dev/null && continue
    if   [ "$pct" -ge "$DISK_FAIL" ]; then printf 'FAIL\t%s\t%s\t%s\n' "$mount" "$pct" "$ifree"
    elif [ "$pct" -ge "$DISK_WARN" ]; then printf 'WARN\t%s\t%s\t%s\n' "$mount" "$pct" "$ifree"
    fi
done > /tmp/.rr_in.$$ 2>/dev/null

if [ -s /tmp/.rr_in.$$ ]; then
    while IFS=$'\t' read -r verdict mount pct ifree; do
        case "$verdict" in
            FAIL) bad  "$mount has used ${pct}% of its INODES (${ifree} left)" ;;
            *)    warn "$mount has used ${pct}% of its INODES (${ifree} left)" ;;
        esac
        note "Inodes are fixed at filesystem creation. Running out gives"
        note "'No space left on device' while df -h still shows free space."
    done < /tmp/.rr_in.$$
else
    ok "inode usage is healthy on every filesystem"
fi
rm -f /tmp/.rr_in.$$

# A sparse/virtual disk can advertise more space than its backing store has.
TGT_FS=$(df -P -k "$TARGET" 2>/dev/null | awk 'NR==2{print $1}')
TGT_AVAIL=$(df -P -k "$TARGET" 2>/dev/null | awk 'NR==2{print $4}')
if [ -d /mnt/c ]; then
    HOST_AVAIL=$(df -P -k /mnt/c 2>/dev/null | awk 'NR==2{print $4}')
    if [ -n "${HOST_AVAIL:-}" ] && [ "${TGT_AVAIL:-0}" -gt "${HOST_AVAIL:-0}" ]; then
        warn "$TARGET advertises $(gb $TGT_AVAIL) GB free, but its backing store has $(gb $HOST_AVAIL) GB"
        note "This is a sparse virtual disk. The real ceiling is the host's free"
        note "space, not the number df prints - a job sized against the advertised"
        note "figure will die at the smaller one."
        # Whether freed space goes back to the host depends on discard/TRIM.
        # Don't assume it: ext4 without 'discard' only ever grows the image.
        if findmnt -no OPTIONS -T "$TARGET" 2>/dev/null | grep -q discard; then
            note "Mounted with 'discard', so deleting files does release blocks"
            note "back to the host image. Verified on this machine."
        else
            note "No 'discard' in the mount options, so freed blocks are NOT"
            note "returned to the host - the image only grows. Reclaim it with"
            note "fstrim, or by compacting the image from the host."
        fi
    fi
fi

# --------------------------------------------------------------------------
hr "deleted-but-open files"

if command -v lsof >/dev/null 2>&1; then
    held=$(lsof -w +L1 2>/dev/null | grep '(deleted)' | head -20)
    if [ -n "$held" ]; then
        kb=$(printf '%s\n' "$held" | awk '{s+=$7} END{printf "%.0f", s/1024}')
        warn "files have been deleted but are still held open"
        note "df counts their blocks; du cannot see them. Space returns when the"
        note "holding process closes them or exits - no rm will help."
        printf '%s\n' "$held" | awk '{
            name=""; for (i=10; i<=NF; i++) name = name (i>10 ? " " : "") $i
            sub(/ *\(deleted\)$/, "", name)
            printf "        %-10s pid %-8s %8.1f MB  %s\n", $1, $2, $7/1048576, name
        }' | head -10
        [ "${kb:-0}" -gt 0 ] 2>/dev/null && note "roughly $(gb ${kb}) GB is held this way"
        note "Without sudo, lsof only sees your own processes - another user's"
        note "held file is invisible here but still fills the filesystem."
    else
        ok "no deleted-but-open files holding space"
    fi
else
    warn "lsof is not installed - cannot check for deleted-but-open files"
    note "This is the most common cause of 'full disk, empty directory'."
    note "Install it: sudo apt install -y lsof"
fi

# --------------------------------------------------------------------------
hr "scratch space"

SCRATCH="${TMPDIR:-/tmp}"
SCRATCH_FS=$(df -T "$SCRATCH" 2>/dev/null | awk 'NR==2{print $2}')
SCRATCH_AVAIL=$(df -P -k "$SCRATCH" 2>/dev/null | awk 'NR==2{print $4}')
printf '        TMPDIR resolves to %s (%s, %s GB free)\n' \
       "$SCRATCH" "${SCRATCH_FS:-unknown}" "$(gb ${SCRATCH_AVAIL:-0})"
case "$SCRATCH_FS" in
    tmpfs|ramfs)
        warn "$SCRATCH is RAM-backed ($SCRATCH_FS)"
        note "Anything written here consumes the memory your job needs. A sort"
        note "that spills temp chunks to a tmpfs will OOM with the disk empty."
        note "Set TMPDIR to real storage: export TMPDIR=/var/tmp"
        ;;
    *)  ok "$SCRATCH is on $SCRATCH_FS, not RAM-backed" ;;
esac

# --------------------------------------------------------------------------
hr "largest directories under $TARGET"

if [ "$QUIET" -eq 0 ]; then
    du -shx "$TARGET"/* 2>/dev/null | sort -rh | head -5 | sed 's/^/        /' \
        || note "(nothing to measure)"
    note "du -x stays on one filesystem; without it du wanders into other mounts."
fi

# --------------------------------------------------------------------------
hr "verdict"
printf '  %s pass, %s warn, %s fail\n' "$PASS" "$WARN" "$FAIL"
if [ "$FAIL" -gt 0 ]; then
    printf '  \033[31mnot safe to start a long job here\033[0m\n'
    exit 1
fi
[ "$WARN" -gt 0 ] && printf '  \033[33mstartable, but read the warnings first\033[0m\n'
exit 0
