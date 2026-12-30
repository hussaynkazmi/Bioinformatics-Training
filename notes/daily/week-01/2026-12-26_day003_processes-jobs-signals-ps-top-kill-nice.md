# Day 3 · Processes, jobs, signals (ps, top, kill, nice)

- **Date:** Saturday, December 26, 2026
- **Program month:** Month 1 — Linux, Bash, Git, Computational Foundations   (Become computationally independent)
- **Program week:** Week 1 Linux Internals (Day 3 of 6)
- **Logged:** Wednesday, December 30, 2026 (caught up)

## Learning objective
> By the end of today I can: _read a process table and say what each process is doing, send the right signal for the job, explain why `kill -9` corrupts output when plain `kill` doesn't, and watch a long-running job closely enough to see trouble before it finishes_

## Checklist
- [x] 📘 Theory (30–40 min)
- [x] 💻 Hands-on (60 min)
- [x] 📄 Paper / docs (20–30 min)
- [x] 🧠 Notes + GitHub commit (15 min)

## 📘 Theory — concept notes

**A process is a running program plus its context** — its own memory, open
file descriptors, working directory, environment, and a numeric PID. Every
process except PID 1 has a parent (PPID), so the whole system is one tree.
New processes come from `fork()` (duplicate yourself) followed by `exec()`
(replace your image with a new program). That two-step is why a child
inherits the parent's environment and open files: it starts as a copy.

**The states in the `STAT` column** are the vocabulary for "what is it doing":

| State | Means | What I should do about it |
|---|---|---|
| `R` | running or runnable | nothing, it's working |
| `S` | interruptible sleep — waiting, and signals reach it | normal for idle processes |
| `D` | **uninterruptible sleep** — blocked inside a kernel I/O call | **cannot be killed**, not even with `-9`; the storage is the problem |
| `T` | stopped (SIGSTOP / Ctrl-Z) | `kill -CONT` or `fg` |
| `Z` | zombie — exited, parent hasn't reaped it | can't kill it, it's already dead; fix the parent |

Suffixes matter too: `s` is a session leader, `+` is in the foreground group,
`l` is multi-threaded, `<` is high priority.

**Signals are the interface for "stop what you're doing".** The distinction
that actually matters:

- **SIGTERM (15)** — the polite request. The default for `kill`. The process
  can catch it, run a cleanup handler, and exit on its own terms.
- **SIGINT (2)** — Ctrl-C. Also catchable.
- **SIGHUP (1)** — the controlling terminal went away. Catchable; the reason
  jobs die when you close an SSH session.
- **SIGKILL (9)** and **SIGSTOP (19)** — handled by the kernel, delivered to
  nobody. **Cannot be caught, blocked or ignored.** No cleanup runs, ever.

So `kill -9` isn't "kill harder", it's "kill without letting the program tidy
up". That is the whole difference, and it has a direct cost on real data.

**Exit codes encode the signal: 128 + N.** 137 = 128+9 (SIGKILL), 143 = 128+15
(SIGTERM), 130 = 128+2 (SIGINT), 129 = 128+1 (SIGHUP). Reading 137 in a
scheduler log and knowing it means "something SIGKILLed this, probably the
OOM killer" is worth more than most error messages.

**Niceness is scheduling politeness, −20 to 19.** Higher = nicer = less CPU
priority. An unprivileged user can only ever *raise* their niceness; lowering
it needs root. It's a one-way ratchet by design, so a user can't promote their
own job above everyone else's.

**`ps` and `top` are just readers of `/proc`.** Every number they print comes
out of `/proc/<pid>/status`, `/proc/<pid>/stat` and friends — which means
anything they show, a script can read directly, and that's what today's script
does.

## 💻 Hands-on — commands / code I ran

Everything below ran in WSL2 Ubuntu under `~/day03` (not `/mnt/c` — after
yesterday I default to the Linux side).

### 1. Reading the process table

```bash
ps                                              # just this shell
ps -eo pid,ppid,stat,ni,etime,rss,comm --sort=-rss | head
pstree -p $$
```

```
        PID    PPID STAT  NI     ELAPSED   RSS COMMAND
        288       1 Ssl    0       00:22 32712 unattended-upgr
        234       1 Ss     0       00:22 29828 networkd-dispat
         46       1 S<s   -1       00:29 16540 systemd-journal
          1       0 Ss     0       00:33 15400 systemd
```

`-eo` with `--sort=-rss` is the form I actually want: "what is eating memory
on this machine, right now, ordered". `RSS` is in kB. Note `systemd-journal`
at `NI -1` — a `<` in STAT and a negative nice, i.e. slightly prioritised.

Parent/child, confirmed rather than assumed:

```
    this shell PID: 699
    bash(699)-+-head(708)
              |-pstree(707)
              `-sed(709)
    child PID=710  its parent PPID=699
```

### 2. States, by forcing each one

```bash
sleep 100 & SP=$!
ps -o stat= -p $SP        # S+
kill -STOP $SP; ps -o stat= -p $SP   # T+
kill -CONT $SP; ps -o stat= -p $SP   # S+
```

```
    sleeping process      : S+
    after SIGSTOP         : T+
    after SIGCONT         : S+
    D state: 0
    zombies: 0
```

No `D` or `Z` on this machine at the time — which is the healthy answer. I
wanted to see what "normal" looks like before I start treating either as a
red flag.

### 3. Exit codes from signals

```bash
sleep 60 & kill -9 $!;    wait $!; echo $?   # 137
sleep 60 & kill -TERM $!; wait $!; echo $?   # 143
sleep 60 & kill -INT $!;  wait $!; echo $?   # 130
```

```
    SIGKILL -> exit 137
    SIGTERM -> exit 143
    SIGINT  -> exit 130
    128 + signal number
```

### 4. The centrepiece: why `kill -9` corrupts output

I wrote `fake_sort.sh` to behave like `samtools sort` — write numbered temp
chunks into a `mktemp -d` directory, append to a `.partial` output, then
`mv` it into place and clean up. It traps SIGTERM and removes both.

**Let it finish normally:**
```
  working, temp dir = /tmp/fakesort.v7YuXo
  finished cleanly
    temp dirs left : 0
    partial output : 0
    final output   : 1
```

**SIGTERM mid-run:**
```
  working, temp dir = /tmp/fakesort.iH5JWf
  [trap] caught SIGTERM - removing /tmp/fakesort.iH5JWf and the partial output
    exit code: 143
    temp dirs left : 0
    partial output : 0
    final output   : 0
```

**SIGKILL mid-run:**
```
  working, temp dir = /tmp/fakesort.AOgOJF
    exit code: 137
    temp dirs left : 1
    partial output : 1
    final output   : 0
    size of the orphaned temp dir: 20M
```

Same interruption, same point in the run. SIGTERM left the filesystem clean.
SIGKILL left **a truncated output file and a 20 MB orphaned temp directory**
with nothing pointing at it. Scale that to a real sort and the chunks are tens
of GB sitting on scratch that nobody will ever delete, plus a `.bam` that
exists, has a plausible size, and is silently incomplete. That's the failure
mode I actually care about: not the crash, the *plausible wrong file*.

**And the trap genuinely cannot save you from `-9`:**

```bash
trap 'echo "this will NEVER print"; exit 0' KILL
```
```
    trap KILL  : accepted by bash
  KILL trap installed, now waiting...
    exit code after SIGKILL with a KILL trap installed: 137
    -> the trap did not run.
```

Worth knowing that **bash accepts the syntax without complaint**. It doesn't
reject `trap ... KILL` — it just silently never fires, because delivery is the
kernel's decision, not the shell's. Testing it was the only way to tell the
difference between "accepted" and "works".

### 5. SIGHUP and surviving a disconnect

```bash
./hupper.sh & kill -HUP $!          # exit 129
nohup ./hupper.sh & kill -HUP $!    # still running
```
```
    plain job, sent SIGHUP -> exit 129
    nohup job, sent SIGHUP -> STILL RUNNING (nohup ignores it)
```

### 6. Who actually adopts an orphan?

The textbook answer is PID 1. I checked, and on this machine it is not:

```
  orphan pid        : 654
  adopted by pid    : 337
  that process is   : Relay(338)
  its full cmdline  : /init
  PID 1 is          : systemd (/sbin/init)
  is it a systemd --user manager? no
```

The orphan was reparented to the nearest **child subreaper** — here WSL's
interop relay (`/init`, shown as `Relay(338)`), not PID 1 and not a
`systemd --user` manager either. A process can mark itself a subreaper with
`prctl(PR_SET_CHILD_SUBREAPER)` and then collects its descendants' orphans
instead of letting them float up to init. That's how systemd keeps a service's
stray children inside the right unit — and it's why "orphans go to PID 1" is
only true when nothing in between has claimed the job.

### 7. systemd on WSL — my prep sheet was wrong

```
  /etc/wsl.conf:
    [boot]
    systemd=true
  systemd version: systemd 259 (259.5-0ubuntu3.4)
  state          : running
  running services: 14   (chrony, cron, dbus, journald, logind, resolved,
                          udevd, rsyslog, unattended-upgrades, user@1000,
                          wsl-pro, ...)
  failed units: 0
```

Full systemd, `is-system-running: running`, zero failed units. My own prep
notes said WSL has no real init — that hasn't been true for a while. Corrected
the sheet with a dated note rather than quietly editing it.

### 8. `pgrep` / `pkill`, and why `-f` is dangerous

```bash
sleep 400 & sleep 401 & sleep 402 &
pgrep -fa 'sleep 40'        # 3 matches
```

Three processes matched `sleep 40` — including `sleep 401` and `sleep 402`,
which I never meant to name. On a shared node that's someone else's alignment.
**Always `pgrep` first and read the list; only then `pkill` the same pattern.**

### 9. `nice` / `renice`

```
    started with nice -n 10 -> NI=10
    renice to 15 (raising)  -> NI=15
    renice to 5 (LOWERING)  -> Permission denied: only root may lower niceness
```

The ratchet, demonstrated. I can always be more polite, never less.

### 10. `/proc` is the source

```
    from /proc/787/status:
      Name:	sleep
      State:	S (sleeping)
      PPid:	734
      VmRSS:	    8108 kB
      Threads:	1
      cmdline: sleep 300
      cwd    : /home/hussayn/day03
```

`cwd` is a symlink to the real working directory, which is how you find out
where a mystery job is writing. That closes the loop with Day 1 — `/proc` is a
kernel interface presented as files, and `ps` is a formatter on top of it.

### 11. What I built: `scripts/linux/watch_job.sh`

A six-hour alignment gives no feedback until it either finishes or dies. This
samples a process from `/proc` and flags the three things that actually go
wrong: RSS climbing toward the limit, `D` state persisting, and the process
vanishing (including whether `dmesg` shows an OOM kill). It reports peak RSS
and a scheduler request suggestion at peak × 1.5.

```bash
bash scripts/linux/watch_job.sh --pid 12345
bash scripts/linux/watch_job.sh --pattern 'bwa mem' --interval 10 --max-rss 8G
bash scripts/linux/watch_job.sh --pid 12345 --log run.tsv
```

Exit codes: `0` finished and never flagged, `1` a warning was raised, `2`
usage error, `66` no such process — so it works in a pipeline, not just on a
terminal.

Tested all six paths:

| Test | Result |
|---|---|
| normal short job | exit 0, peak RSS 7.9 MB, "suggested scheduler request: 12 MB" |
| memory grows past `--max-rss 100M` | exit 1, warned on each of 4 samples, peak 249.5 MB → suggests 374 MB |
| ambiguous `--pattern` | exit 2, **refuses** and lists the two real matches |
| `--pid 999999` | exit 66, "no such process" |
| `--log` | parseable TSV, one row per sample |
| unique `--pattern` | resolves and watches |

The ambiguous case refusing is deliberate, and it's Day 3's `pkill` lesson
written into a tool: watching the wrong process is worse than watching none.

```
pattern matches 2 processes - be more specific:
  585  sleep 300
  586  sleep 301
```

## 🔬 Applied to biology

- **`kill -9` on an aligner or sorter is how you get a corrupt BAM.** Section 4
  is the whole argument. Send SIGTERM, wait, and only escalate if it hangs.
- **Exit 137 in a scheduler log means SIGKILL**, and nine times out of ten the
  OOM killer sent it — the fix is more memory in the job script, not a
  different tool. Exit 143 means something asked politely, usually a walltime
  limit. Being able to read those two numbers saves an afternoon.
- **`D` state means the storage, not the software.** A job stuck in `D` on a
  network filesystem is not a broken pipeline and cannot be killed; escalating
  to `-9` just wastes time. Knowing to look at the mount instead is the
  difference between a 10-minute diagnosis and a day.
- **Long jobs need to survive disconnect** — `nohup` (or better, `tmux`),
  because SIGHUP kills everything attached to a closed session.
- **`pkill -f` on a shared login node can kill a colleague's run.** `pgrep`
  first, every time.
- **`nice` is the courteous way to run something heavy on a shared machine**
  without being asked to stop.
- **Sizing a job request** is exactly what `watch_job.sh`'s peak × 1.5 is for:
  run once watched, then ask the scheduler for what it actually used plus
  headroom, instead of guessing 64 GB and queueing for a day.

## ⚠️ Mistakes / gotchas I hit

**I nearly recorded a wrong conclusion about orphan reparenting.** My first
script printed the adopter's PID but then printed `ps -o comm= -p 1` — the
name of PID 1, not of the adopter. The line read `new PPID=696 (command:
systemd)`, which looks like "adopted by systemd" and is not what it says. I
only caught it because the PID didn't look like 1. Rewriting it to print
`/proc/<newppid>/cmdline` gave the real answer: WSL's interop relay. **A
script that prints two facts side by side invites you to read them as one
fact.** The fix is to print the thing you're actually claiming.

The same script also printed its own guess — "is it a systemd --user manager?
no" — which is the part that saved me. Writing the hypothesis into the output
meant the script contradicted me instead of agreeing with me.

**`pgrep -c` exits 1 when the count is zero**, so `pgrep -c sleep || echo 0`
prints `0` twice:
```
    after pkill: 0
0 sleep processes left
```
Harmless here, but that `||` idiom is the standard way to default a value and
it's wrong for any command that signals "nothing found" through exit status.

**The self-match bug in `watch_job.sh`, which took two attempts.** `pgrep -f`
searches full command lines — including the watcher's own, because the pattern
is sitting in its arguments. So every pattern looked ambiguous and the script
refused to watch anything.

My first fix was to exclude `$$` and `$PPID`. **It silently didn't work.**
Process substitution — `mapfile -t x < <(pgrep ...)` — forks a subshell that
*inherits the parent's command line*, so there were self-matches with PIDs I
hadn't excluded. Filtering by PID can't work when the thing you're filtering
isn't a fixed PID. The fix that does work compares the candidate's cmdline
against my own and drops anything identical:

```bash
self_cmd=$(tr '\0' ' ' < "/proc/$$/cmdline")
for p in "${candidates[@]}"; do
    [ "$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null)" = "$self_cmd" ] && continue
    matches+=("$p")
done
```

The lesson isn't the bug, it's that **I believed the first fix without
re-running the test.** It was only re-testing that showed it still failed.

**Editing a shell script from the Windows side broke it completely.** I
patched `watch_job.sh` with a Python one-liner using `Path.write_text()`, which
on Windows translates every `\n` to `\r\n`. Bash then refused the whole file:

```
scripts/linux/watch_job.sh: line 31: syntax error near unexpected token $'in\r'
```

Every line had a trailing `CR`, so `case "$v" in` became `case "$v" in<CR>`.
It also mangled the escape sequences inside the patch. Two lessons: **edit
Linux scripts from the Linux side**, and `.gitattributes` forcing LF protects
what git stores but does nothing about what's on disk right now.

## 🧠 Self-test
- [x] Can I explain this out loud, without notes?
- [x] Could I redo this from scratch tomorrow?
- One question I'd expect in an interview about this topic, and my answer:
  - Q: A long-running alignment job on the cluster isn't responding. Walk me
    through what you do.
  - A: First `ps -o pid,ppid,stat,ni,etime,rss -p <pid>` to see what state
    it's in, because that determines everything else. If it's `R` and burning
    CPU it may just be slow — check `etime` against what I expected and look
    at whether RSS is still climbing. If it's `D`, it's blocked on I/O inside
    the kernel: it can't be killed at all, so I stop trying and go look at the
    filesystem it's reading from — that's a storage problem, not a tool
    problem. If it's `Z` it's already dead and the parent isn't reaping; I'd
    deal with the parent. If it's genuinely hung and killable, I send SIGTERM
    first and give it time, because the tool's handler is what removes its
    temp chunks and the partial output — `kill -9` skips that and leaves me a
    truncated BAM that looks valid and tens of GB of orphaned scratch. Only
    if SIGTERM does nothing do I escalate to `-9`, and then I clean up by
    hand. Afterwards I'd check the exit code: 143 means something sent
    SIGTERM, typically a walltime limit; 137 means SIGKILL, and I'd check
    `dmesg` for the OOM killer before assuming the data was bad, because the
    real fix there is requesting more memory. And to avoid the guesswork next
    time I'd run it under something that samples RSS, so I can size the
    request from the measured peak instead of a guess.

## 📄 Paper or doc — source + 2–3 line takeaway

`man 7 signal`, plus `man 2 prctl` for `PR_SET_CHILD_SUBREAPER`.

`signal(7)` is explicit that SIGKILL and SIGSTOP "cannot be caught, blocked,
or ignored" — it's a property of delivery, which is why bash accepting
`trap ... KILL` is not a contradiction. It also lists what a child inherits
across `fork()` and what gets **reset** across `exec()`: handlers for caught
signals are reset to default, but *ignored* signals stay ignored. That's
exactly the mechanism behind `nohup` — it sets SIGHUP to ignore and then
`exec`s, and the ignore survives into the new program.

`prctl(2)` explains the reparenting I measured: a subreaper "serves as the
parent for all orphaned descendant processes", and the kernel walks up the
ancestry to the nearest one before falling back to init. So "orphans go to
PID 1" is the special case where nobody claimed the role, not the rule.

## Commit message
> Day 3: Processes and signals — wrote watch_job.sh, showed SIGKILL leaves a truncated BAM and 20M of orphaned scratch

## Blockers / questions to revisit

- **I still haven't seen a real `D`-state process.** Everything today was `S`,
  `T` or `R`. I'd like to reproduce one deliberately before I rely on the
  `watch_job.sh` D-state warning — the warning path has never actually fired.
- **The OOM-killer branch is also untested** for the same reason: `dmesg`
  parsing only runs if the kernel logs a kill, and I haven't triggered one.
  Worth doing under a tight `ulimit -v` or a cgroup on Day 4, which is the
  memory/CPU day anyway.
- `watch_job.sh` samples on an interval, so a process that spikes and frees
  between samples is invisible. Peak RSS is a *sampled* peak, not a true one —
  `/usr/bin/time -v` reports the kernel's real maximum. Should probably note
  that in the script's output rather than letting "peak" sound exact.
- Still carrying Day 2's open item: setgid needs a second group
  (`sudo groupadd labdata`) and an interactive password.
- Day 4 next — memory, CPU, disk — which is the natural continuation, since
  today's script measures memory and I don't yet know what the numbers in
  `free` actually mean.
