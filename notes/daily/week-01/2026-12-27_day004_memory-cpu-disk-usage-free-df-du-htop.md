# Day 4 · Memory, CPU, disk usage (free, df, du, htop)

- **Date:** Sunday, December 27, 2026
- **Program month:** Month 1 — Linux, Bash, Git, Computational Foundations   (Become computationally independent)
- **Program week:** Week 1 Linux Internals (Day 4 of 6)
- **Logged:** Thursday, December 31, 2026 (caught up)

## Learning objective
> By the end of today I can: _read `free` without being misled by the "free" column, explain why `df` and `du` disagree and find the file causing it, spot inode exhaustion, and size a job's memory request from a measurement instead of a guess_

## Checklist
- [x] 📘 Theory (30–40 min)
- [x] 💻 Hands-on (60 min)
- [x] 📄 Paper / docs (20–30 min)
- [x] 🧠 Notes + GitHub commit (15 min)

## 📘 Theory — concept notes

**`free`'s "free" column is the most misread number in Linux.** On a healthy
busy machine it is near zero, and that is correct. Linux spends otherwise-idle
RAM on page cache; that memory is *not* wasted, it is reclaimable the instant
anything needs it. The column that answers "how much can a new process get" is
**`available`**, which is the kernel's own estimate after accounting for what
it could reclaim. Size jobs from `available`, never from `free`.

| column | meaning |
|---|---|
| `total` | physical RAM |
| `used` | total − free − buff/cache |
| `buff/cache` | page cache and buffers — **reclaimable** |
| `shared` | tmpfs content — **not reclaimable while the file exists** |
| `available` | the real answer |

The `shared` vs `buff/cache` distinction is where Day 1's `/tmp` finding
finally makes sense: both look like "memory in use", but one can be handed
back on demand and the other cannot.

**Swap is disk pretending to be RAM.** A little in use is fine. Active
swapping — high `si`/`so` in `vmstat` — means thrashing, and the job gets
10–100× slower rather than failing. On a cluster, failing fast is usually
better than silently taking a week.

**The OOM killer** is what happens when memory genuinely runs out: the kernel
picks a process and sends SIGKILL. Straight back to Day 3 — no handler runs,
no temp files cleaned, exit 137. A job that "just vanished" is usually this,
and the kernel ring buffer (`dmesg`, `journalctl -k`) records it.

**Load average** is the 1/5/15-minute average of processes that are runnable
**or blocked in uninterruptible I/O**. That second clause is the one people
miss: load can be high while every CPU is idle, because everything is stuck
waiting on storage. Load only means anything next to `nproc`.

**`df` vs `du` measure different things.** `df` asks the filesystem how many
blocks are allocated; `du` walks the tree and adds up what it can see. They
disagree when:

1. **a deleted file is still open** — the name is gone so `du` can't find it,
   but the blocks aren't freed until the last file descriptor closes, so `df`
   still counts them. The number-one cause of "disk full, nothing there".
2. files are hidden underneath a mount point
3. reserved blocks (ext4 keeps ~5% for root)
4. sparse files and hard links, which `du` counts once

**Inodes are a separate, finite resource** fixed when the filesystem is made.
Millions of tiny files exhaust inodes while bytes remain free, and the error
you get is `No space left on device` with `df -h` showing plenty of room.
`df -i` is the check.

## 💻 Hands-on — commands / code I ran

All under `~/day04` on the Linux side.

### 1. What's actually installed

```
    htop     MISSING
    lsof     present  (/usr/bin/lsof)
    vmstat   present  (/usr/bin/vmstat)
    iostat   MISSING
```

`htop` and `iostat` (sysstat) aren't here and `sudo -n true` fails, so I can't
install them from a script — noted as a blocker below. `lsof` being present
is the one that mattered today.

### 2. Reading memory properly

```bash
free -h
grep -E '^(MemTotal|MemFree|MemAvailable|Buffers|Cached|Shmem|Swap)' /proc/meminfo
nproc; uptime
```

```
               total        used        free      shared  buff/cache   available
Mem:            15Gi       648Mi        13Gi       3.4Mi       1.2Gi        14Gi
Swap:          4.0Gi          0B       4.0Gi

      MemTotal:       16352892 kB
      MemAvailable:   15689296 kB
      Cached:          1162452 kB
      Shmem:              3528 kB
```

8 cores, load `0.58 0.13 0.04` — about 7% of core count, i.e. idle.

### 3. Proving page cache is reclaimable — the core evidence

```bash
sync; free -m
dd if=/dev/zero of=bigfile bs=1M count=2048 status=none; sync; free -m
```

```
    before:          free=14200   avail=15346   buff/cache=1345
    after 2G write:  free=12103   avail=15324   buff/cache=3445
    after read:      free=12111   avail=15332   buff/cache=3445
```

Writing 2 GB dropped **`free` by 2097 MB** and **`available` by 22 MB.**
`buff/cache` absorbed the whole 2 GB. If I had been watching `free` I would
have concluded the machine had lost 2 GB of capacity; it had lost essentially
nothing.

### 4. tmpfs is the exception — Day 1, one level deeper

```bash
dd if=/dev/zero of=/tmp/ramfile bs=1M count=1024 status=none
```

```
    before:            shared=3      avail=15333
    after 1G in /tmp:  shared=1027   avail=14306
    after rm:          shared=3      avail=15278
```

Here `available` dropped by **1027 MB** — the entire file. Same action, same
size, completely different cost:

| 1–2 GB written to… | `free` | `available` |
|---|---|---|
| disk (`~/day04`) | −2097 MB | **−22 MB** |
| tmpfs (`/tmp`) | — | **−1027 MB** |

That table is the whole day. A file on disk costs reclaimable cache; a file in
`/tmp` costs real memory your job cannot have. On Day 1 I found `/tmp` was a
tmpfs; now I can say exactly what that costs.

### 5. The headline: `df` and `du` disagreeing, and finding out why

```bash
dd if=/dev/zero of=ghost bs=1M count=512 status=none
tail -f ghost > /dev/null &        # hold it open
rm ghost                            # unlink it while open
du -sk . ; df -k .
lsof +L1
```

```
    df used before        : 4945652 kB
    after creating 512M   : 5469948 kB  (+524296 kB)
    after rm (still open) :
      du  says directory  : 2097160 kB   <- cannot see it, the name is gone
      df  says fs used    : 5469948 kB   <- still counting the blocks
      discrepancy         : 524296 kB still allocated to a file with no name
```

```
COMMAND PID    USER FD   TYPE DEVICE  SIZE/OFF NLINK  NODE NAME
tail    425 hussayn 6r   REG   8,48 536870912     0 14858 /home/hussayn/day04/ghost (deleted)
```

`NLINK 0` is the tell: no directory entry points at it, but a process holds
descriptor 6 open, so 512 MB stays allocated. Killing the holder:

```
    after killing the holder: 4945732 kB  (released 524216 kB)
```

The space came back the instant the last fd closed — **no `rm` could have
helped, because the file was already deleted.** This is the single most useful
debugging trick of the week.

### 6. Inodes

```bash
for i in $(seq 1 5000); do : > "manyfiles/f$i"; done
```

```
      Filesystem       Inodes IUsed    IFree IUse% Mounted on
      /dev/sdd       67108864 46292 67062572    1% /

      inodes : 46292 -> 51293  (+5001)
      bytes  : 136K
      apparent size: 0
```

5000 files, **zero apparent bytes**, 5001 inodes (the files plus the
directory). 136K of actual blocks is just directory entries. A per-sample
pipeline writing thousands of small intermediates consumes this quota, not the
disk — which is why the error message lies about the cause.

### 7. The WSL disk illusion

```
    /        : size 1007 GB, available 951 GB   (ext4 on a virtual disk)
    /mnt/c   : size 476 GB, available 179 GB    (the real Windows drive)
```

A 1007 GB filesystem cannot physically fit on a 476 GB drive, so `/` **must**
be sparse. Checking from the Windows side:

```
      4.06 GB on disk   C:\...\CanonicalGroupLimited.Ubuntu_.../ext4.vhdx
      C: used 298.0 GB, free 177.8 GB
```

The image backing a "1 TB" filesystem is **4 GB**. So `df` inside WSL
overstates what I can actually write by about **772 GB**. A job sized against
951 GB dies at 178.

**I then got this wrong and had to correct myself.** I wrote into the script
that deleting files inside a VM never shrinks the image — the usual behaviour.
But the image was still 4.06 GB after I'd written and deleted ~5 GB today, so
I checked instead of assuming:

```
/dev/sdd ext4 rw,relatime,discard,errors=remount-ro,data=ordered
NAME DISC-GRAN DISC-MAX
sdd         1M       4G
```

Mounted with **`discard`**, and the device advertises TRIM support. Freed
blocks *are* returned to the host here. I changed the script to test the mount
options rather than assert the general case. (`fstrim -v /` as a normal user:
`Operation not permitted` — it needs root.)

### 8. `du -x`, which made no difference and I'm recording that honestly

```
    du -sh ~ WITHOUT -x : 2.1G
    du -sh -x ~         : 2.1G
```

The prep sheet warned that `du` without `-x` wanders into other filesystems.
It didn't here, because nothing is mounted under `~`. The advice is still
right — it just doesn't reproduce on this machine, and saying "verified" would
have been a lie.

### 9. Finishing Day 3's unfinished business

Yesterday I flagged two branches of `watch_job.sh` that had **never fired**.
Both are now resolved, and one of them was a real bug.

**D state — the warning works.** Produced with 100k small direct-I/O writes,
which block in the kernel instead of landing in page cache:

```bash
dd if=/dev/zero of=dio bs=4k count=100000 oflag=direct &
bash scripts/linux/watch_job.sh --pid $! --interval 1
```
```
00:00:00  D      22.6    7.9
00:00:01  D      32.2    7.9
  ! in D state for 2 samples - blocked on I/O, check storage (not the tool)
00:00:02  D      32.5    7.9
  ! in D state for 3 samples - blocked on I/O, check storage (not the tool)
00:00:03  R      31.6    7.9
```
Exit 1, as designed.

**OOM detection — broken, and the reason is worth more than the fix.**
I forced a real OOM kill in a memory-limited cgroup:

```bash
systemd-run --user --scope -p MemoryMax=200M python3 hog.py
```

The kill happened. `watch_job.sh` reported nothing. Here is why:

```
    PID as /proc sees it : 472
    its cgroup           : /user.slice/.../run-p472-i682.scope
    NSpid line           : NSpid: 472

    dmesg: Memory cgroup out of memory: Killed process 681 (python3)
    dmesg: task_memcg=/user.slice/.../run-p472-i682.scope
```

**Same process. `/proc` calls it 472, the kernel log calls it 681.** The
distro runs in its own PID namespace (`/proc/self/ns/pid` is
`pid:[4026532219]`, not the initial namespace; PID 1 in here is systemd and
the highest PID in use is 460 against a `pid_max` of 4194304). `dmesg` comes
from the kernel, so it prints initial-namespace PIDs. My Day 3 code did:

```bash
grep -i "killed process $PID\b"      # can never match in here
```

The **cgroup path is identical in both views**, so that is what to match on:

```bash
CGROUP=$(awk -F: 'NR==1{print $3}' "/proc/$PID/cgroup")   # captured while alive
...
if printf '%s\n' "$klog" | grep -qF "task_memcg=$CGROUP"; then
```

Re-tested after the fix:

```
  ! the kernel OOM killer took this process - it needed more memory than it had:
    Memory cgroup out of memory: Killed process 1523 (python3) anon-rss:195968kB
    cgroup: /user.slice/.../run-p471-i1524.scope
    watch_job exit: 1
```

And a normal job still exits 0 with no false OOM claim. This matters well
beyond WSL — **Docker, Apptainer/Singularity and most HPC job containers all
run in PID namespaces**, which is exactly where a "did the OOM killer get me"
check is most needed.

I also made the script stop implying its peak is exact:

```
note: peak is SAMPLED every 2s, so a short spike between samples
      is invisible. For a true maximum use /usr/bin/time -v.
```

### 10. What I built: `scripts/linux/resource_report.sh`

A pre-flight check to run *before* starting a long job, since every failure
today is cheaper to catch beforehand. It reports memory (leading with
`available`, not `free`), tmpfs occupancy, swap, load vs core count, every
filesystem's space **and inodes**, deleted-but-open files, whether `TMPDIR` is
RAM-backed, and whether the filesystem is advertising space its backing store
doesn't have.

```bash
bash scripts/linux/resource_report.sh                      # report on .
bash scripts/linux/resource_report.sh --min-avail 8G /scratch
bash scripts/linux/resource_report.sh --quiet .            # warnings only
```

`--min-avail` turns it into a gate: below the threshold is a **FAIL** and exit
1, so it can sit at the top of a pipeline script.

Tested every path: clean run (10 pass / 1 warn / exit 0), the `--min-avail`
FAIL gate (exit 1), the tmpfs scratch warning, the deleted-but-open detector
with two held files, the warning clearing once the holder exits, `--quiet`,
and both usage errors (exit 2).

```
  WARN  files have been deleted but are still held open
        tail       pid 426         256.0 MB  /home/hussayn/day04/held
        tail       pid 431         300.0 MB  /home/hussayn/day04/held2
        roughly 0.5 GB is held this way
        Without sudo, lsof only sees your own processes - another user's
        held file is invisible here but still fills the filesystem.
```

## 🔬 Applied to biology

- **Size memory requests from `available` and from measurement.** Run once on
  a small sample under `watch_job.sh`, take the peak, add headroom. Reading
  `free` instead will make a 16 GB machine look like a 13 GB one.
- **Never let `TMPDIR` point at a tmpfs for a sort.** `samtools sort` spilling
  chunks into `/tmp` is writing into RAM — it will OOM with the disk empty.
  Section 4 puts a number on it: 1 GB written there costs 1 GB of capacity.
- **"No space left on device" with free space is inode exhaustion.** Thousands
  of small per-sample intermediates hit this long before they fill a disk.
  `df -i`, not `df -h`.
- **"Scratch is full but there's nothing in it" is a deleted-but-open file.**
  A crashed aligner still holding its temp file keeps the blocks allocated.
  `lsof +L1` names the process; killing it returns the space instantly.
- **A vanished job is usually the OOM killer** — but check it the right way.
  Inside a container the PID in `dmesg` is not the PID you saw, so match on
  the cgroup. The answer changes the fix: OOM means request more memory, not
  that the data is bad.
- **Load above core count means queueing**, but high load with idle CPUs means
  storage. Submitting more parallel jobs makes the second case worse.
- **Aligners that mmap a reference show huge VSZ and modest RSS.** Request
  against RSS; VSZ will frighten you into asking for memory you don't need.

## ⚠️ Mistakes / gotchas I hit

**I wrote a confident claim into the script and it was wrong.** The note said
deleting files inside the VM never shrinks the virtual disk. True in general,
false here — `/` is mounted with `discard`. I only caught it because the
Windows-side image was still 4 GB after I'd written and deleted several GB,
which didn't fit the story I'd just written down. The fix wasn't to flip the
claim but to make the script *check* `findmnt` and say whichever is true.
**A general truth stated as a local fact is still wrong.**

**`findmnt -no OPTIONS "$TARGET"` silently returns nothing** when the target
isn't itself a mount point — so the discard check reported "no discard" on a
filesystem that has it. Needs `-T` to resolve a path to its mount. An empty
result read as a negative answer; it was actually no answer.

**I parsed `lsof` by counting fields from the right** (`$NF`, `$(NF-3)`) and
got `(deleted)` as the filename and `0` as the size — `$NF` is the literal
`(deleted)` marker and `$(NF-3)` is `NLINK`. Worse, the size total silently
printed nothing instead of failing. Fixed to use `$7` for size and everything
from field 10 onward for the path, since a path can contain spaces.

**`grep -c` exits 1 when the count is zero**, so my line-ending check reported
failure on a clean file. Same shape as Day 3's `pgrep -c` surprise — I hit the
identical class of bug two days running. The pattern to remember: *commands
that report "none found" through exit status break every `||` idiom.*

**Nested quoting through `wsl.exe` bit me again** on a `sed -i` whose `$TARGET`
didn't survive the trip; the substitution silently matched nothing and the
file was unchanged. Switching to a Python patch file worked first time. That's
three days in a row for the same lesson, so I'm writing the rule plainly:
**anything with `$` or quotes in it goes in a file, never on a `bash -c` line.**

## 🧠 Self-test
- [x] Can I explain this out loud, without notes?
- [x] Could I redo this from scratch tomorrow?
- One question I'd expect in an interview about this topic, and my answer:
  - Q: `df` says a scratch filesystem is 100% full. `du -sh` on it says 40 GB
    used out of 500 GB. What's going on and how do you fix it?
  - A: Almost certainly a deleted file still held open. `rm` removes the
    directory entry, so `du` — which walks the tree — can't see it, but the
    blocks aren't released until the last descriptor closes, so `df` still
    counts them. `lsof +L1` lists open files with link count zero and names
    the holding process; killing or restarting it frees the space
    immediately, and no amount of deleting will, because the file is already
    deleted. Usually a crashed pipeline step holding its temp file. If `lsof`
    shows nothing I'd check for files hidden under a mount point — something
    mounted over a directory that still has data beneath it — and check
    `df -i`, because inode exhaustion reports itself as a full disk while
    `df -h` shows free space. I'd also remember `lsof` only shows my own
    processes without sudo, so on a shared node "nothing found" may just mean
    it's someone else's.

## 📄 Paper or doc — source + 2–3 line takeaway

`man 5 proc`, the `/proc/meminfo` section.

`MemAvailable` is an *estimate*, not a measurement, and the manual is explicit
about why it has to be: some page cache is in use and can't be dropped, and
the kernel must keep enough free to avoid deadlocking under reclaim. So it
deliberately isn't `MemFree + Cached` — it subtracts the reclaimable memory it
would be unsafe to count on, including a per-zone watermark. That's exactly
what makes it the right number for sizing a job: it already assumes the
pessimistic case. The manual also notes `Shmem` (tmpfs, `/dev/shm`) is counted
in `Cached` but **cannot** be reclaimed, which is the mechanism behind
section 4 — two kinds of "cache" that behave in opposite ways.

## Commit message
> Day 4: Memory, CPU, disk — wrote resource_report.sh, and found watch_job.sh's OOM check can never work inside a PID namespace

## Blockers / questions to revisit

- **`htop` and `iostat` are not installed and I can't install them from a
  script** — `sudo -n true` fails, so it needs an interactive password. Two
  commands to run by hand when convenient:
  `sudo apt install -y htop sysstat`. The prep sheet's htop walkthrough (F5
  tree view, the cache-vs-used memory bar) is the one item from today I
  haven't actually done.
- **This is the second long-standing item needing interactive sudo**, after
  Day 2's `groupadd labdata`. Worth doing both in one sitting.
- `resource_report.sh` flags the sparse-disk warning on every run on this
  machine, which is correct but will become noise. If it annoys me I'll add a
  `--no-host-check` flag rather than weaken the check.
- The deleted-but-open scan only sees my own processes without sudo. On a
  shared node that's a real blind spot and the script says so, but it means a
  clean report isn't proof.
- I still haven't seen **swap thrashing** or a filesystem actually at 95%, so
  those two branches of the new script are untested the same way the OOM
  branch was. Today's lesson is that untested branches are where the bugs
  live — worth forcing both before I rely on them.
- Day 5 next: networking (`ip`, `ss`, `ssh`, `scp`). The prep sheet for it
  already carries a correction I made on Day 2 about `ssh-keygen -y` versus
  `ssh -i`, so I should re-read that before starting.
