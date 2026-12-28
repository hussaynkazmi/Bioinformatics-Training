#!/usr/bin/env bash
#
# check_perms.sh - audit a project directory for the permission mistakes that
# actually cause trouble.
#
# Written on Day 2. The checks map to real failures:
#   - world-writable files      anyone can silently modify your inputs
#   - writable raw data         a pipeline can append to and destroy a FASTQ
#   - shared dir without setgid collaborators' files land in the wrong group
#   - scripts without +x        "permission denied" on something that works
#   - setuid anything           should essentially never exist in a project
#
# It also refuses to give a verdict on a filesystem that cannot represent Unix
# permissions. On WSL, /mnt/c is a 9p mount that maps only Windows' read-only
# attribute: every file reads as rwxrwxrwx, chmod 600 is ignored, and umask has
# no effect. Auditing there produces confident nonsense, so we say so instead.
#
# Usage:
#   bash scripts/linux/check_perms.sh [DIR]      # default: .
#   bash scripts/linux/check_perms.sh --quiet DIR
#
# Exit: 0 all clear (or warnings only), 1 one or more FAIL, 2 usage error.

set -uo pipefail

QUIET=0
TARGET="."
while [ $# -gt 0 ]; do
    case "$1" in
        --quiet) QUIET=1; shift ;;
        -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

# --------------------------------------------------------------------------
hr "filesystem"
FSTYPE=$(df -T "$TARGET" 2>/dev/null | awk 'NR==2{print $2}')
case "$FSTYPE" in
    9p|drvfs|cifs|vfat|exfat|ntfs|fuseblk)
        printf '  \033[33mWARN\033[0m  %s is a %s filesystem\n' "$TARGET" "$FSTYPE"
        WARN=$((WARN+1))
        note "This filesystem cannot represent Unix permissions."
        note "On WSL's 9p (/mnt/c) every file reads as rwxrwxrwx, chmod 600 is"
        note "ignored, chmod 444 becomes r-xr-xr-x, and umask has no effect."
        note "Only Windows' read-only attribute is mapped."
        note ""
        note "Permission results below are meaningless here. Keep code and data"
        note "that need real permissions on the Linux side (~, /home, /var)."
        echo
        printf 'filesystem cannot represent permissions - no verdict given\n'
        exit 0
        ;;
    *) ok "$TARGET is on $FSTYPE (can represent Unix permissions)" ;;
esac

# --------------------------------------------------------------------------
hr "world-writable"
ww_files=$(find "$TARGET" -xdev -type f -perm -o+w ! -path '*/.git/*' 2>/dev/null)
ww_dirs=$(find "$TARGET" -xdev -type d -perm -o+w ! -perm -1000 ! -path '*/.git/*' 2>/dev/null)
if [ -n "$ww_files" ]; then
    bad "$(printf '%s\n' "$ww_files" | wc -l) world-writable file(s)"
    printf '%s\n' "$ww_files" | head -5 | sed 's/^/          /'
else
    ok "no world-writable files"
fi
if [ -n "$ww_dirs" ]; then
    bad "$(printf '%s\n' "$ww_dirs" | wc -l) world-writable directory(ies) without the sticky bit"
    printf '%s\n' "$ww_dirs" | head -5 | sed 's/^/          /'
    note "a world-writable directory lets anyone DELETE files they do not own"
else
    ok "no world-writable directories (or they carry the sticky bit)"
fi

# --------------------------------------------------------------------------
hr "raw data protection"
raw_writable=""
for d in raw data rawdata fastq reads; do
    [ -d "$TARGET/$d" ] || continue
    found=$(find "$TARGET/$d" -xdev -type f -perm -u+w 2>/dev/null)
    [ -n "$found" ] && raw_writable="${raw_writable}${found}"$'\n'
done
raw_writable=$(printf '%s' "$raw_writable" | sed '/^$/d')
if [ -n "$raw_writable" ]; then
    warn "$(printf '%s\n' "$raw_writable" | wc -l) writable file(s) under a raw-data directory"
    printf '%s\n' "$raw_writable" | head -5 | sed 's/^/          /'
    note "raw data is the one thing you cannot regenerate: chmod 444 it"
else
    ok "no writable files under raw-data directories (or none present)"
fi

# --------------------------------------------------------------------------
hr "group-shared directories"
group_writable=$(find "$TARGET" -xdev -type d -perm -g+w ! -path '*/.git/*' 2>/dev/null)
missing_sgid=""
for d in $group_writable; do
    [ -g "$d" ] || missing_sgid="${missing_sgid}${d}"$'\n'
done
missing_sgid=$(printf '%s' "$missing_sgid" | sed '/^$/d')
if [ -n "$missing_sgid" ]; then
    warn "$(printf '%s\n' "$missing_sgid" | wc -l) group-writable directory(ies) without setgid"
    printf '%s\n' "$missing_sgid" | head -5 | sed 's/^/          /'
    note "without setgid, a collaborator's new files get THEIR primary group"
    note "and the rest of the lab cannot read them: chmod 2775"
else
    ok "group-writable directories all carry setgid (or none present)"
fi

# --------------------------------------------------------------------------
hr "executables"
noexec=$(find "$TARGET" -xdev -type f -name '*.sh' ! -perm -u+x ! -path '*/.git/*' 2>/dev/null)
if [ -n "$noexec" ]; then
    warn "$(printf '%s\n' "$noexec" | wc -l) .sh file(s) without the execute bit"
    printf '%s\n' "$noexec" | head -5 | sed 's/^/          /'
    note "harmless if always invoked as 'bash script.sh', a nuisance otherwise"
else
    ok "all .sh files are executable (or none present)"
fi

# --------------------------------------------------------------------------
hr "setuid / setgid files"
suid=$(find "$TARGET" -xdev -type f \( -perm -u+s -o -perm -g+s \) ! -path '*/.git/*' 2>/dev/null)
if [ -n "$suid" ]; then
    bad "$(printf '%s\n' "$suid" | wc -l) setuid/setgid file(s)"
    printf '%s\n' "$suid" | head -5 | sed 's/^/          /'
    note "a setuid binary runs as its owner: this should not exist in a project"
else
    ok "no setuid or setgid files"
fi

# --------------------------------------------------------------------------
[ "$QUIET" -eq 1 ] || echo
printf '%d pass, %d warn, %d fail\n' "$PASS" "$WARN" "$FAIL"
[ "$FAIL" -gt 0 ] && exit 1
exit 0
