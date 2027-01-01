#!/usr/bin/env bash
#
# safe_transfer.sh - move sequencing data without silently corrupting it.
#
# Written on Day 4+5. The failure this exists to prevent is not a transfer
# that crashes - that one is obvious. It is a transfer that *finishes* and
# leaves a file that is the right size, with the right timestamp, and the
# wrong contents. Measured on Day 5: flip one byte in a 200 MB file while
# keeping size and mtime identical, and plain `rsync -a` reports "nothing to
# do". Only --checksum catches it.
#
# So this wrapper:
#   - refuses to start if the destination lacks space OR inodes (Day 4)
#   - is a DRY RUN unless you pass --go, because the wrong source path is
#     the other way to lose data
#   - uses rsync -aP: archive, --partial so a dropped link resumes instead
#     of restarting, --progress so you can see it moving
#   - skips -z on already-compressed data (.gz/.bam/.cram) instead of
#     burning CPU recompressing it
#   - verifies afterwards with a real checksum manifest and exits non-zero
#     on any mismatch, so it can gate a pipeline
#
# Usage:
#   bash scripts/linux/safe_transfer.sh SRC DST            # dry run
#   bash scripts/linux/safe_transfer.sh --go SRC DST       # do it
#   bash scripts/linux/safe_transfer.sh --go --algo sha256 SRC DST
#   bash scripts/linux/safe_transfer.sh --go --bwlimit 50m SRC DST
#
# Exit: 0 success (or clean dry run), 1 refused or verification FAILED,
#       2 usage error.

set -uo pipefail

GO=0; ALGO=md5; BWLIMIT=""; VERIFY=1; QUIET=0
while [ $# -gt 0 ]; do
    case "$1" in
        --go)        GO=1; shift ;;
        --algo)      ALGO="${2:?--algo needs md5 or sha256}"; shift 2 ;;
        --bwlimit)   BWLIMIT="${2:?--bwlimit needs a rate}"; shift 2 ;;
        --no-verify) VERIFY=0; shift ;;
        --quiet)     QUIET=1; shift ;;
        -h|--help)   sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *)  break ;;
    esac
done

[ $# -eq 2 ] || { echo "need exactly SRC and DST (see --help)" >&2; exit 2; }
SRC="$1"; DST="$2"
[ -e "$SRC" ] || { echo "source does not exist: $SRC" >&2; exit 2; }

case "$ALGO" in
    md5)    SUMCMD=md5sum ;;
    sha256) SUMCMD=sha256sum ;;
    *) echo "--algo must be md5 or sha256" >&2; exit 2 ;;
esac
command -v "$SUMCMD" >/dev/null 2>&1 || { echo "$SUMCMD not found" >&2; exit 2; }
command -v rsync     >/dev/null 2>&1 || { echo "rsync not found" >&2; exit 2; }

say()  { [ "$QUIET" -eq 1 ] || printf '%s\n' "$*"; }
hr()   { [ "$QUIET" -eq 1 ] || printf '\n\033[1m-- %s\033[0m\n' "$1"; }
ok()   { [ "$QUIET" -eq 1 ] || printf '  \033[32mPASS\033[0m  %s\n' "$*"; }
warn() { printf '  \033[33mWARN\033[0m  %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; }
note() { [ "$QUIET" -eq 1 ] || printf '        \033[2m%s\033[0m\n' "$*"; }
hum()  { awk -v b="$1" 'BEGIN{ s="B KB MB GB TB"; split(s,u," "); i=1;
          while (b>=1024 && i<5) { b/=1024; i++ } printf "%.1f %s", b, u[i] }'; }

# --------------------------------------------------------------------------
hr "what will move"

# rsync's trailing slash changes the meaning of the command. Say which one
# this is rather than letting the user find out afterwards.
if [ -d "$SRC" ]; then
    case "$SRC" in
        */) say "        $SRC -> $DST   (CONTENTS of $SRC land directly in $DST)" ;;
        *)  say "        $SRC -> $DST   (the DIRECTORY $(basename "$SRC") is created inside $DST)"
            note "A trailing slash on the source would copy the contents instead." ;;
    esac
else
    say "        $SRC -> $DST   (single file)"
fi

src_bytes=$(du -sb "$SRC" 2>/dev/null | awk '{print $1}')
src_files=$(find "$SRC" -type f 2>/dev/null | wc -l)
[ "$src_files" -eq 0 ] && src_files=1
say "        $(hum "$src_bytes") in $src_files file(s)"

# --------------------------------------------------------------------------
hr "destination capacity"

dst_probe="$DST"
while [ ! -d "$dst_probe" ] && [ "$dst_probe" != "/" ] && [ -n "$dst_probe" ]; do
    dst_probe=$(dirname "$dst_probe")
done
[ -d "$dst_probe" ] || { bad "cannot find an existing directory for $DST"; exit 1; }

dst_avail_kb=$(df -Pk "$dst_probe" 2>/dev/null | awk 'NR==2{print $4}')
dst_avail=$(( dst_avail_kb * 1024 ))
needed=$(( src_bytes + src_bytes / 10 ))      # 10% headroom

say "        destination filesystem: $(df -Pk "$dst_probe" | awk 'NR==2{print $1}') on $(df -Pk "$dst_probe" | awk 'NR==2{print $6}')"
if [ "$dst_avail" -lt "$needed" ]; then
    bad "need $(hum "$needed") (source + 10%), destination has $(hum "$dst_avail")"
    note "Refusing to start. Running out of space 80% of the way through a"
    note "transfer leaves a partial file that looks plausible."
    exit 1
fi
ok "space: need $(hum "$needed"), have $(hum "$dst_avail")"

# Day 4: bytes are not the only finite resource.
dst_ifree=$(df -Pi "$dst_probe" 2>/dev/null | awk 'NR==2{print $4}')
if [ -n "$dst_ifree" ] && [ "$dst_ifree" -gt 0 ] 2>/dev/null; then
    if [ "$src_files" -gt "$dst_ifree" ]; then
        bad "need $src_files inodes, destination has $dst_ifree free"
        note "This fails as 'No space left on device' while df -h shows free space."
        exit 1
    fi
    ok "inodes: need $src_files, have $dst_ifree free"
fi

# --------------------------------------------------------------------------
hr "transfer settings"

RSYNC_OPTS=(-a --partial --human-readable)
[ "$QUIET" -eq 1 ] || RSYNC_OPTS+=(--progress)
[ -n "$BWLIMIT" ] && RSYNC_OPTS+=("--bwlimit=$BWLIMIT")

# -z on already-compressed data is wasted CPU, so decide rather than default.
compressed=$(find "$SRC" -type f \( -name '*.gz'  -o -name '*.bz2' -o -name '*.bam' \
                                  -o -name '*.cram' -o -name '*.zip' -o -name '*.xz' \) 2>/dev/null | wc -l)
if [ "$compressed" -gt 0 ] && [ "$compressed" -ge $(( src_files / 2 )) ]; then
    say "        compression: OFF ($compressed of $src_files files are already compressed)"
    note "-z on .gz/.bam/.cram costs CPU and saves nothing."
else
    RSYNC_OPTS+=(-z)
    say "        compression: on"
fi

# A local copy skips the delta algorithm entirely (measured on Day 5:
# 'Matched data: 0'). Over ssh the delta is the default and is the point.
case "$DST" in
    *:*) say "        remote destination: delta algorithm active" ;;
    *)   say "        local destination: rsync uses --whole-file, no delta"
         note "Measured on Day 5: a local rsync sends the whole file even for a"
         note "20-byte change. --no-whole-file forces the delta (1,389 bytes vs"
         note "209 MB) but is slower locally. Left at rsync's default." ;;
esac

# --------------------------------------------------------------------------
if [ "$GO" -eq 0 ]; then
    hr "DRY RUN (pass --go to transfer)"
    rsync "${RSYNC_OPTS[@]}" --dry-run -v "$SRC" "$DST" 2>&1 | tail -15 | sed 's/^/        /'
    say ""
    say "  nothing was transferred. Re-run with --go when the above looks right."
    exit 0
fi

# --------------------------------------------------------------------------
hr "transferring"

started=$(date +%s)
say "        started $(date -Is)"
rsync "${RSYNC_OPTS[@]}" "$SRC" "$DST"
rc=$?
finished=$(date +%s)
elapsed=$(( finished - started )); [ "$elapsed" -eq 0 ] && elapsed=1

if [ "$rc" -ne 0 ]; then
    bad "rsync exited $rc"
    note "--partial kept whatever arrived, so re-running resumes rather than restarting."
    exit 1
fi

say "        finished $(date -Is)"
say "        $(hum "$src_bytes") in ${elapsed}s = $(hum $(( src_bytes / elapsed )))/s"
ok "rsync completed"

# --------------------------------------------------------------------------
[ "$VERIFY" -eq 0 ] && { hr "verification"; warn "skipped (--no-verify)"; exit 0; }

hr "verification ($ALGO)"

# Work out where the files actually landed, mirroring rsync's own rule.
if [ -d "$SRC" ]; then
    case "$SRC" in
        */) LANDED="${DST%/}" ;;
        *)  LANDED="${DST%/}/$(basename "$SRC")" ;;
    esac
    SRCROOT="$SRC"
else
    if [ -d "$DST" ]; then LANDED="${DST%/}/$(basename "$SRC")"; else LANDED="$DST"; fi
    SRCROOT=$(dirname "$SRC")
fi

manifest_src=$(mktemp); manifest_dst=$(mktemp)
trap 'rm -f "$manifest_src" "$manifest_dst"' EXIT

if [ -d "$SRC" ]; then
    ( cd "$SRC"     && find . -type f -print0 | sort -z | xargs -0 -r "$SUMCMD" ) > "$manifest_src" 2>/dev/null
    ( cd "$LANDED"  && find . -type f -print0 | sort -z | xargs -0 -r "$SUMCMD" ) > "$manifest_dst" 2>/dev/null
else
    "$SUMCMD" < "$SRC"    | awk '{print $1"  ./'"$(basename "$SRC")"'"}' > "$manifest_src"
    "$SUMCMD" < "$LANDED" | awk '{print $1"  ./'"$(basename "$SRC")"'"}' > "$manifest_dst"
fi

n_src=$(wc -l < "$manifest_src"); n_dst=$(wc -l < "$manifest_dst")
say "        $n_src file(s) at source, $n_dst at destination"

if diff -q "$manifest_src" "$manifest_dst" >/dev/null 2>&1; then
    ok "every $ALGO matches - $n_src file(s) verified byte for byte"
    say ""
    say "  transfer verified."
    exit 0
else
    bad "checksum mismatch - the copy is NOT identical to the source"
    diff "$manifest_src" "$manifest_dst" | head -20 | sed 's/^/        /'
    note "Do not use this data. Re-run the transfer; --partial means it resumes."
    exit 1
fi
