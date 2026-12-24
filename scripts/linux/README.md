# scripts/linux/

Filesystem, permissions, processes, monitoring exercises (Weeks 1, 4).

All of these are written for a real Linux environment. I run them in WSL2
(Ubuntu 26.04 LTS) rather than Git Bash, so the filesystem, permissions and
process behaviour are genuine rather than emulated.

| Script | What it does | From |
|---|---|---|
| `fhs_tour.sh` | Walks this machine's filesystem hierarchy and prints what's actually there — the `/usr` merge, `PATH` in search order, where each class of software installs, `/var` usage, scratch space, `/proc`. Takes an optional command name to trace. | Day 1 |
| `check_scratch.sh` | Answers "is my scratch directory RAM-backed, and does it have room?" before a long job. Warns if `TMPDIR` resolves to a tmpfs, which is what makes `samtools sort` die on a machine with free disk. | Day 1 |

```bash
bash scripts/linux/fhs_tour.sh              # tour this machine
bash scripts/linux/fhs_tour.sh samtools     # ...and trace one command
bash scripts/linux/check_scratch.sh         # check TMPDIR, /tmp, /var/tmp
```
