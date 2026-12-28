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

```bash
bash scripts/linux/fhs_tour.sh              # tour this machine
bash scripts/linux/fhs_tour.sh samtools     # ...and trace one command
bash scripts/linux/check_scratch.sh         # check TMPDIR, /tmp, /var/tmp
bash scripts/linux/check_perms.sh .         # audit permissions in a directory
bash scripts/linux/check_perms.sh --quiet ~/project
```

**A note on where you run these.** `check_perms.sh` refuses to give a verdict
on a filesystem that cannot represent Unix permissions, and this repo lives on
one. `/mnt/c` is a 9p mount that maps only Windows' read-only attribute: every
file reads as `rwxrwxrwx`, `chmod 600` is ignored, `chmod 444` becomes
`r-xr-xr-x`, and `umask` has no effect. Anything where the mode is the
security boundary — ssh keys, read-only raw data — has to live on the Linux
side (`~`, `/home`). Measured on Day 2.
