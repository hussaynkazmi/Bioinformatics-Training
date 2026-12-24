# Day 1 · Linux filesystem hierarchy (/bin, /etc, /usr, /var)

- **Date:** Thursday, December 24, 2026
- **Program month:** Month 1 — Linux, Bash, Git, Computational Foundations   (Become computationally independent)
- **Program week:** Week 1 Linux Internals (Day 1 of 6)

## Learning objective
> By the end of today I can: _say what each top-level directory is for, work out which copy of a binary I'm actually running, and tell whether a directory is safe to use as pipeline scratch space_

## Checklist
- [x] 📘 Theory (30–40 min)
- [x] 💻 Hands-on (60 min)
- [x] 📄 Paper / docs (20–30 min)
- [x] 🧠 Notes + GitHub commit (15 min)

## 📘 Theory — concept notes

The Linux tree isn't arbitrary. Every top-level directory has a defined job,
and the split is along two axes that took me a while to see:

**Static vs. variable.** `/usr` is read-mostly: the distro writes it at install
time and it barely changes afterwards. `/var` is the opposite — it's where
things grow while the machine runs (logs, caches, spool). On a server you can
mount `/usr` read-only; you can never do that to `/var`.

**Shareable vs. host-specific.** `/usr` could in principle be shared across
machines over the network. `/etc` cannot — it's the configuration that makes
*this* machine this machine.

That gives the layout I actually care about:

| Directory | Holds | Who writes it |
|---|---|---|
| `/usr/bin` | the distro's binaries | `apt`, never me |
| `/usr/local/bin` | software I installed system-wide | me, via `make install` |
| `/opt` | self-contained third-party packages | vendor tarballs — a lot of bioinfo tools |
| `~/.local/bin` | per-user installs | `pip install --user` |
| `/etc` | config, text only, no binaries | me / the package manager |
| `/var` | logs, caches, anything that grows | the running system |
| `/tmp`, `/var/tmp` | scratch | anyone (sticky bit) |
| `/proc`, `/sys` | kernel state as fake files | nobody — generated on read |

The reason there are four places a binary can live is to keep blast radius
small. If I compile `samtools` from source it goes in `/usr/local/bin`, where
`apt` will never overwrite it and `apt` packages will never be clobbered by
it. The cost is that the same tool can exist three times on one `PATH`, and
the one that wins is just whichever directory comes first.

**The `/usr` merge.** `/bin`, `/sbin` and `/lib` are now symlinks into `/usr`.
Historically they were real and separate: `/bin` had to contain enough to boot
before `/usr` was mounted. That's obsolete, so Ubuntu collapsed them — which
is why `ls -l /` shows arrows where I expected directories.

**`/proc` and `/sys` aren't on disk.** They're the kernel exposing its own
state through the filesystem interface. `free`, `ps` and `top` are all just
parsers for text files in `/proc`. That's a genuinely nice piece of design:
no special API to learn, it's all `cat`.

## 💻 Hands-on — commands / code I ran

Everything below ran in WSL2 Ubuntu 26.04.1 LTS (kernel 6.18), not Git Bash —
I wanted a real Linux FHS, not an emulation layer.

**The top-level tree, and the symlinks I didn't expect:**

```bash
$ ls -l /
lrwxrwxrwx   1 root root       7 Apr 20  2026 bin -> usr/bin
lrwxrwxrwx   1 root root       7 Apr 20  2026 lib -> usr/lib
lrwxrwxrwx   1 root root       9 Apr 20  2026 lib64 -> usr/lib64
lrwxrwxrwx   1 root root       8 Apr 20  2026 sbin -> usr/sbin
drwxr-xr-x  93 root root    4096 Dec 24 10:33 etc
drwxr-xr-x  12 root root    4096 Aug 27 19:10 usr
drwxr-xr-x  13 root root    4096 Sep 17 21:52 var
drwxrwxrwt   8 root root     160 Dec 24 10:32 tmp
dr-xr-xr-x 276 root root       0 Dec 24 10:32 proc
```

Two things to notice: the four symlinks (the `/usr` merge), and that `/proc`
has size `0` because it isn't really there.

**Which copy of a binary am I running** — the habit I most want to build:

```bash
$ type -a python3
python3 is /usr/bin/python3
python3 is /bin/python3          # same file, reached via the symlink

$ readlink -f $(command -v python3)
/usr/bin/python3.14              # the unversioned name is a symlink

$ dpkg -S /usr/bin/python3.14
python3.14-minimal: /usr/bin/python3.14
```

`type -a` lists *every* match on `PATH` in search order; the first line is the
one that runs. `readlink -f` follows the symlink chain to the real file.
`dpkg -S` says which package owns it — and if it prints nothing, the binary
didn't come from `apt`, which means I put it there and I'm responsible for it.

**Where software can be installed, and what's actually in each place here:**

```
DIRECTORY              ENTRIES    WHO PUTS THINGS THERE
/usr/bin               987        the distro's package manager (apt)
/usr/local/bin         0          me, system-wide (make install)
/opt                   0          self-contained vendor/bioinfo packages
~/.local/bin           -          me, this user only (pip install --user)
```

987 binaries from `apt`, and nothing of mine yet — a clean machine to start on.

**`/var`, sorted by what's actually consuming it:**

```bash
$ du -sh /var/* | sort -rh | head -5
491M	/var/cache
340M	/var/log
191M	/var/lib
1.4M	/var/backups
20K	/var/tmp
```

**I wrote two scripts today** rather than just reading:

- `scripts/linux/fhs_tour.sh` — walks this machine's FHS and prints what's
  actually there, with a trace mode for any command:
  ```bash
  bash scripts/linux/fhs_tour.sh samtools
  ```
- `scripts/linux/check_scratch.sh` — answers "is my scratch directory
  RAM-backed and does it have room?" before I start a long job.

## 🔬 Applied to biology

The FHS stops being trivia the moment you run a pipeline on a machine you
don't own.

**1. Scratch space decides whether a sort finishes.** `check_scratch.sh` found
that `/tmp` on this machine is a **tmpfs** — it lives in RAM:

```
DIRECTORY      FSTYPE     SIZE     AVAIL    VERDICT
/tmp           tmpfs      7.8G     7.8G     RAM-BACKED - do not sort big files here
/var/tmp       ext4       1007G    954G     on disk - safe for scratch
```

7.8 G is exactly half this machine's 15.6 G of RAM, which is the usual tmpfs
default. `samtools sort`, `bwa`, STAR and most assemblers spill intermediate
files to `/tmp` unless told otherwise. On a tmpfs that spill is *memory*, so
it competes with the aligner that's generating it, and the job gets OOM-killed
with an error that blames the tool. The fix is one line before the run:

```bash
export TMPDIR=/var/tmp
samtools sort -T /var/tmp/sort_tmp -o out.bam in.bam
```

**2. Knowing which binary ran is a reproducibility requirement.** If
`/usr/local/bin/samtools` is 1.9 and the conda env has 1.19, `type -a` is the
difference between a methods section that's true and one that isn't. Pipeline
logs should record `readlink -f $(command -v tool)` and the version, not just
the tool name.

**3. Where reference genomes belong.** Not `/home` — home directories are
quota'd on shared systems and a human genome plus indices is tens of GB. They
belong on a data volume, with `/etc` or a config file holding the path so no
script hardcodes it.

**4. `/var/log` is where a pipeline failure gets explained.** When a job dies
without a useful message, the OOM killer leaves its record in the system log,
not in the tool's output.

## ⚠️ Mistakes / gotchas I hit

**Git Bash mangled my paths before WSL ever saw them.** Running
`wsl.exe -- bash -lc 'for d in /bin /sbin; do ...'` from Git Bash gave me four
empty results. MSYS2 rewrites anything that looks like a Unix path into a
Windows path when it passes arguments to a native `.exe`, so `/bin` arrived as
`C:/Program Files/Git/bin`. Two fixes: `MSYS_NO_PATHCONV=1` for a one-off, or —
better, and what I ended up doing — put the commands in a `.sh` file and run
the file. The lesson generalises: quoting through two shells is a losing game,
so write a script.

**`/tmp` being tmpfs genuinely surprised me**, so I proved it instead of
trusting `df`. Same 1 GB file, two destinations:

```
  baseline                   used=  599 MB   available= 15370 MB
  after 1GB -> /tmp          used= 1631 MB   available= 14338 MB   <- +1032 MB
  after rm /tmp/fake.bam     used=  668 MB   available= 15301 MB
  after 1GB -> /var/tmp      used=  689 MB   available= 15280 MB   <- +21 MB
```

Writing to `/tmp` consumed the full gigabyte of RAM. Writing the same file to
`/var/tmp` cost 21 MB of page cache. That's the whole argument in four lines.

**`wsl` means two different programs depending on which side I'm standing
on.** Having just written all of the above, I tried to run my own script with
`wsl bash scripts/linux/check_scratch.sh` — while already inside Ubuntu — and
got:

```
Unknown command: bash
WSL
Wsman Shell commandLine, version 0.2.1
```

That isn't the Windows launcher at all. So I traced it with exactly the method
from section 3 above:

```bash
$ type -a wsl
wsl is /usr/bin/wsl
wsl is /bin/wsl

$ dpkg -S /usr/bin/wsl
dpkg-query: no path found matching pattern
```

`dpkg -S` finding no owning package is the tell: that binary didn't come from
`apt`, so something put it in `/usr/bin` by hand. Inside Linux I don't need a
`wsl` prefix at all — I'm already there. The second failure was duller: from
PowerShell I was sitting in `C:\Users\hussain`, so the relative path had
nothing to resolve against.

Today's lesson bit me within ten minutes of writing it down, which is the best
possible way to learn it. One command name, two binaries, and `type -a` plus
`dpkg -S` is how you find out which one you've actually got.

**My `PATH` inside WSL has ~24 entries**, over half of them Windows
directories inherited through interop — `/mnt/c/Windows/system32`, VS Code,
npm, GitHub CLI. It works, but it means a bare command name could resolve to a
Windows `.exe`, and anything under `/mnt/c` crosses the filesystem boundary on
every call.

**This repo lives on a 9p mount.** `check_scratch.sh` reported `.` as
filesystem type `9p` — that's `/mnt/c`, the Windows drive seen from Linux.
It's fine for notes and scripts, but 9p is slow for the many-small-reads
pattern that sequencing tools generate. Real data should go on the ext4 side
(`~` inside WSL), not under `/mnt/c`.

## 🧠 Self-test
- [x] Can I explain this out loud, without notes?
- [x] Could I redo this from scratch tomorrow?
- One question I'd expect in an interview about this topic, and my answer:
  - Q: A collaborator's `samtools sort` keeps getting killed on a node with
    plenty of free disk and 64 GB of RAM. Where do you look first?
  - A: At where it's writing its temporary files. `samtools sort` spills to
    `TMPDIR` or `-T`, and if that resolves to a tmpfs the spill is held in
    RAM, so it competes with the sort itself until the OOM killer steps in —
    free disk is irrelevant because it never touches the disk. I'd run
    `findmnt --target /tmp` to check the filesystem type, then re-run with
    `-T` pointed at real storage. I'd also check `/var/log` to confirm the
    OOM killer was what ended it rather than guessing.

## 📄 Paper or doc — source + 2–3 line takeaway

`man 7 hier` (Linux man-pages), cross-read against the Filesystem Hierarchy
Standard 3.0 (Linux Foundation, 2015).

The spec is organised around a distinction I'd never articulated: directories
are classified as *static vs. variable* and *shareable vs. host-specific*, and
every placement rule falls out of those two axes. It also reads as a treaty
between distributions rather than a technical document — a lot of entries are
marked "(optional)", which explains why real systems differ while still being
compliant. Most usefully, it's explicit that `/usr/local` exists specifically
so a sysadmin's installs can't be overwritten by the package manager, which is
exactly the conflict I'll hit the first time I compile a tool from source.

## Commit message
> Day 1: Linux filesystem hierarchy — wrote fhs_tour.sh and check_scratch.sh, found /tmp is a RAM-backed tmpfs

## Blockers / questions to revisit

- `/tmp` being tmpfs is a WSL default. I should check whether the clusters I'll
  eventually use do the same, since the fix differs per machine.
- Is there a conventional place for reference genomes on a shared system, or
  is it always site-local policy? The FHS doesn't seem to cover research data.
- Revisit on Day 4 (disk usage): `/var/cache` is already 491 MB on a machine
  I've barely used. Worth knowing what repopulates it and whether it's safe to
  clear mid-pipeline.
