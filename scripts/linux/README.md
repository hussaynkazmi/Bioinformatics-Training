# scripts/linux/

Filesystem, permissions, processes, monitoring exercises (Weeks 1, 4).

All of these are written for a real Linux environment. I run them in WSL2
(Ubuntu 26.04 LTS) rather than Git Bash, so the filesystem, permissions and
process behaviour are genuine rather than emulated.

| Script | What it does | From |
|---|---|---|
| `fhs_tour.sh` | Walks this machine's filesystem hierarchy and prints what's actually there — the `/usr` merge, `PATH` in search order, where each class of software installs, `/var` usage, scratch space, `/proc`. Takes an optional command name to trace. | Day 1 |
| `check_scratch.sh` | Answers "is my scratch directory RAM-backed, and does it have room?" before a long job. Warns if `TMPDIR` resolves to a tmpfs, which is what makes `samtools sort` die on a machine with free disk. | Day 1 |
| `check_perms.sh` | Audits a project directory for the permission mistakes that cause real trouble: world-writable files, writable raw data, group-shared directories missing setgid, `.sh` files without `+x`, setuid binaries. | Day 2 |
| `watch_job.sh` | Watches a long-running job and warns *before* it becomes a problem — RSS climbing toward the limit, `D` state (blocked on I/O), and how it ended, including whether the kernel OOM killer took it. Reports peak RSS and a scheduler request suggestion at peak × 1.5. | Day 3 |
| `resource_report.sh` | Pre-flight check before starting a long job: available RAM (not "free"), tmpfs occupancy, swap, load vs core count, space **and inodes** on every mount, deleted-but-open files holding space, whether `TMPDIR` is RAM-backed, and whether the filesystem advertises more space than its backing store has. | Day 4 |
| `safe_transfer.sh` | Moves sequencing data and then **proves it arrived intact**. Checks destination space and inodes first, states which trailing-slash meaning it's using, skips `-z` on already-compressed data, resumes with `--partial`, and compares checksum manifests afterwards — exit 1 on any mismatch. Dry run unless you pass `--go`. | Day 5 |

```bash
bash scripts/linux/fhs_tour.sh              # tour this machine
bash scripts/linux/fhs_tour.sh samtools     # ...and trace one command
bash scripts/linux/check_scratch.sh         # check TMPDIR, /tmp, /var/tmp
bash scripts/linux/check_perms.sh .         # audit permissions in a directory
bash scripts/linux/check_perms.sh --quiet ~/project

bash scripts/linux/watch_job.sh --pid 12345                      # watch one process
bash scripts/linux/watch_job.sh --pattern 'bwa mem' --max-rss 8G # ...by name, with a ceiling
bash scripts/linux/watch_job.sh --pid 12345 --log run.tsv        # also write a TSV

bash scripts/linux/resource_report.sh                     # is this machine fit to start?
bash scripts/linux/resource_report.sh --min-avail 8G /scratch   # gate: FAIL below 8G
bash scripts/linux/resource_report.sh --quiet .           # warnings only

bash scripts/linux/safe_transfer.sh  src/ dst/            # dry run (the default)
bash scripts/linux/safe_transfer.sh --go src/ dst/        # transfer, then verify
bash scripts/linux/safe_transfer.sh --go --algo sha256 src/ user@host:/data/
```

**Why `safe_transfer.sh` verifies by checksum.** Default `rsync -a` compares
size and modification time, not content. Measured on Day 5: flip one byte in
the middle of a 200 MB file while keeping its size and mtime identical, and
`rsync --dry-run` reports nothing to do. A FASTQ that is the right size with
the right timestamp and the wrong contents passes silently. That is the
failure this script exists to prevent, so a mismatch is exit 1.

**A note on PID namespaces.** `watch_job.sh` checks whether the kernel OOM
killer took a process, and it matches on the **cgroup**, not the PID. `dmesg`
is the kernel's log, so it reports PIDs from the initial namespace — inside
WSL, Docker or Apptainer, that is a different number from the one `/proc` just
gave you. Measured on Day 4: `/proc` said 472, `dmesg` said 681, same process,
identical cgroup path. Matching on the PID fails silently exactly where this
check is most needed.

**Exit codes are meant to be used.** `watch_job.sh` returns `0` if the job
finished and was never flagged, `1` if any warning fired, `2` for a usage
error and `66` if the process doesn't exist — so it works inside a pipeline,
not just on a terminal. It also **refuses to guess**: if `--pattern` matches
more than one process it prints them and exits `2` rather than picking one.
Watching the wrong process is worse than watching none, which is the same
reason you run `pgrep` before `pkill`.

**A note on where you run these.** `check_perms.sh` refuses to give a verdict
on a filesystem that cannot represent Unix permissions, and this repo lives on
one. `/mnt/c` is a 9p mount that maps only Windows' read-only attribute: every
file reads as `rwxrwxrwx`, `chmod 600` is ignored, `chmod 444` becomes
`r-xr-xr-x`, and `umask` has no effect. Anything where the mode is the
security boundary — ssh keys, read-only raw data — has to live on the Linux
side (`~`, `/home`). Measured on Day 2.
