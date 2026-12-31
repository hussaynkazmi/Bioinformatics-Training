#!/usr/bin/env bash
#
# watch_job.sh - watch a long-running job and warn before it becomes a problem.
#
# Written on Day 3. A six-hour alignment gives you no feedback until it either
# finishes or dies. This samples a process and flags the three things that
# actually go wrong:
#
#   - RSS climbing toward the memory limit  -> the OOM killer is coming, and
#     SIGKILL means no cleanup (Day 3) and exit 137 (Day 10)
#   - the process sitting in D state        -> uninterruptible sleep, i.e. it
#     is blocked on I/O. Not killable, not the tool's fault, usually a hung
#     network filesystem
#   - the process vanishing                 -> reports how it ended, including
#     whether the kernel OOM killer took it
#
# Usage:
#   bash scripts/linux/watch_job.sh --pid 12345
#   bash scripts/linux/watch_job.sh --pattern 'bwa mem' --interval 10 --max-rss 8G
#   bash scripts/linux/watch_job.sh --pid 12345 --log run.tsv
#
# Exit: 0 process finished and was never flagged, 1 a warning was raised,
#       2 usage error, 66 no such process.

set -uo pipefail

PID=""; PATTERN=""; INTERVAL=5; MAX_RSS_KB=0; LOGFILE=""; QUIET=0

to_kb() {   # accept 8G / 512M / 1024K / plain kB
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
        --pid)      PID="${2:?--pid needs a value}"; shift 2 ;;
        --pattern)  PATTERN="${2:?--pattern needs a value}"; shift 2 ;;
        --interval) INTERVAL="${2:?--interval needs a value}"; shift 2 ;;
        --max-rss)  MAX_RSS_KB=$(to_kb "${2:?--max-rss needs a value}"); shift 2 ;;
        --log)      LOGFILE="${2:?--log needs a value}"; shift 2 ;;
        --quiet)    QUIET=1; shift ;;
        -h|--help)  sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

if [ -z "$PID" ] && [ -z "$PATTERN" ]; then
    echo "need --pid or --pattern (see --help)" >&2; exit 2
fi

# Resolve a pattern to a PID, but never guess when it is ambiguous: killing or
# watching the wrong process is worse than refusing (Day 3's pkill lesson).
if [ -n "$PATTERN" ]; then
    # pgrep -f searches full command lines, which includes OUR OWN - the
    # pattern is sitting in this script's arguments, so every pattern looks
    # ambiguous. Excluding $$ is not enough: a process substitution or command
    # substitution forks a subshell that INHERITS our command line, so there
    # can be several self-matches with different PIDs. Drop anything whose
    # cmdline is identical to ours.
    self_cmd=$(tr '\0' ' ' < "/proc/$$/cmdline" 2>/dev/null)
    mapfile -t candidates < <(pgrep -f -- "$PATTERN")
    matches=()
    for p in "${candidates[@]}"; do
        [ "$p" = "$$" ] && continue
        [ "$p" = "$PPID" ] && continue
        [ "$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null)" = "$self_cmd" ] && continue
        matches+=("$p")
    done
    case "${#matches[@]}" in
        0) echo "no process matches: $PATTERN" >&2; exit 66 ;;
        1) PID="${matches[0]}" ;;
        *) echo "pattern matches ${#matches[@]} processes - be more specific:" >&2
           for p in "${matches[@]}"; do
               printf '  %s  %s\n' "$p" "$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null)" >&2
           done
           exit 2 ;;
    esac
fi

[ -d "/proc/$PID" ] || { echo "no such process: $PID" >&2; exit 66; }

CMD=$(tr '\0' ' ' < "/proc/$PID/cmdline" 2>/dev/null | sed 's/ *$//')
[ -n "$CMD" ] || CMD=$(ps -o comm= -p "$PID" 2>/dev/null)
# Grab the cgroup NOW, while /proc/$PID still exists. It is the only identifier
# that survives the process and still means the same thing in the kernel log
# (see the OOM section at the bottom for why the PID does not).
CGROUP=$(awk -F: 'NR==1{print $3}' "/proc/$PID/cgroup" 2>/dev/null)
START=$(date +%s)
WARNED=0
D_STREAK=0
PEAK_RSS=0
PREV_RSS=0

say()  { [ "$QUIET" -eq 1 ] || printf '%s\n' "$*"; }
warn() { WARNED=1; printf '  \033[33m! %s\033[0m\n' "$*" >&2; }

say "watching pid $PID: $CMD"
say "interval ${INTERVAL}s$( [ "$MAX_RSS_KB" -gt 0 ] && printf ', max-rss %s MB' "$((MAX_RSS_KB/1024))" )"
say ""
printf '%-9s %-6s %-7s %-10s %-10s %s\n' ELAPSED STATE "%CPU" "RSS(MB)" "DELTA(MB)" THREADS
[ -n "$LOGFILE" ] && printf 'timestamp\telapsed_s\tstate\tcpu_pct\trss_kb\tthreads\n' > "$LOGFILE"

while [ -d "/proc/$PID" ]; do
    state=$(awk '/^State:/{print $2}' "/proc/$PID/status" 2>/dev/null)
    rss=$(awk '/^VmRSS:/{print $2}' "/proc/$PID/status" 2>/dev/null)
    threads=$(awk '/^Threads:/{print $2}' "/proc/$PID/status" 2>/dev/null)
    cpu=$(ps -o %cpu= -p "$PID" 2>/dev/null | tr -d ' ')
    [ -n "$rss" ] || break                      # exited between the checks

    now=$(date +%s); elapsed=$(( now - START ))
    delta=$(( rss - PREV_RSS )); PREV_RSS=$rss
    [ "$rss" -gt "$PEAK_RSS" ] && PEAK_RSS=$rss

    printf '%-9s %-6s %-7s %-10s %-10s %s\n' \
        "$(printf '%02d:%02d:%02d' $((elapsed/3600)) $((elapsed%3600/60)) $((elapsed%60)))" \
        "$state" "${cpu:-?}" \
        "$(awk -v k="$rss" 'BEGIN{printf "%.1f", k/1024}')" \
        "$(awk -v k="$delta" 'BEGIN{printf "%+.1f", k/1024}')" \
        "${threads:-?}"

    [ -n "$LOGFILE" ] && printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$(date -Is)" "$elapsed" "$state" "${cpu:-NA}" "$rss" "${threads:-NA}" >> "$LOGFILE"

    # uninterruptible sleep: blocked in a kernel I/O call, cannot be killed
    if [ "$state" = "D" ]; then
        D_STREAK=$(( D_STREAK + 1 ))
        [ "$D_STREAK" -ge 2 ] && warn "in D state for ${D_STREAK} samples - blocked on I/O, check storage (not the tool)"
    else
        D_STREAK=0
    fi

    if [ "$MAX_RSS_KB" -gt 0 ] && [ "$rss" -gt "$MAX_RSS_KB" ]; then
        warn "RSS $((rss/1024)) MB exceeds the --max-rss limit of $((MAX_RSS_KB/1024)) MB - heading for an OOM kill"
    fi

    sleep "$INTERVAL"
done

elapsed=$(( $(date +%s) - START ))
say ""
say "process $PID is gone after ${elapsed}s"
say "peak RSS: $(awk -v k="$PEAK_RSS" 'BEGIN{printf "%.1f", k/1024}') MB"
[ "$PEAK_RSS" -gt 0 ] && say "suggested scheduler request: $(awk -v k="$PEAK_RSS" 'BEGIN{printf "%.0f", k/1024*1.5}') MB (peak x1.5)"
say "note: peak is SAMPLED every ${INTERVAL}s, so a short spike between samples"
say "      is invisible. For a true maximum use /usr/bin/time -v."

# Was it the OOM killer? That is the difference between "my data is bad" and
# "I asked for too little memory".
#
# Matching on the PID looks obvious and is wrong anywhere the process is in its
# own PID namespace - WSL, Docker, Singularity/Apptainer, an HPC job container.
# dmesg comes from the kernel, so it prints the INITIAL namespace's PID, while
# /proc inside the namespace showed us a different number for the same process.
# Measured on Day 4: /proc said 472, dmesg said 681, same process. So the PID
# can never match in here. The cgroup path is identical in both views, so match
# on that first and keep the PID match as the fallback for the non-namespaced
# case.
if command -v dmesg >/dev/null 2>&1; then
    klog=$(dmesg -T 2>/dev/null | tail -400)
    oom=""
    if [ -n "${CGROUP:-}" ] && printf '%s\n' "$klog" | grep -qF "task_memcg=$CGROUP"; then
        # the "Killed process" line follows the oom-kill: summary line
        oom=$(printf '%s\n' "$klog" | grep -A3 -F "task_memcg=$CGROUP" \
              | grep -i 'killed process' | tail -1)
        [ -n "$oom" ] || oom=$(printf '%s\n' "$klog" | grep -F "task_memcg=$CGROUP" | tail -1)
    else
        oom=$(printf '%s\n' "$klog" | grep -i "killed process $PID\b" | tail -1)
    fi
    if [ -n "$oom" ]; then
        warn "the kernel OOM killer took this process - it needed more memory than it had:"
        printf '    %s\n' "$oom" >&2
        [ -n "${CGROUP:-}" ] && printf '    cgroup: %s\n' "$CGROUP" >&2
    fi
fi

exit $WARNED
