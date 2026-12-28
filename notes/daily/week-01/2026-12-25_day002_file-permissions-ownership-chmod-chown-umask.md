# Day 2 · File permissions, ownership, chmod/chown/umask

- **Date:** Friday, December 25, 2026
- **Program month:** Month 1 — Linux, Bash, Git, Computational Foundations   (Become computationally independent)
- **Program week:** Week 1 Linux Internals (Day 2 of 6)
- **Logged:** Monday, December 28, 2026 (caught up)

## Learning objective
> By the end of today I can: _read any `ls -l` line and say who can do what, set modes deliberately with octal and symbolic `chmod`, explain what `umask` does to files I create, and know which filesystems can actually enforce any of it_

## Checklist
- [x] 📘 Theory (30–40 min)
- [x] 💻 Hands-on (60 min)
- [x] 📄 Paper / docs (20–30 min)
- [x] 🧠 Notes + GitHub commit (15 min)

## 📘 Theory — concept notes

**The three triads.** `-rwxr-xr--` is type + owner + group + other. The first
character is the type (`-` file, `d` directory, `l` symlink); the remaining
nine are three sets of read/write/execute.

**Octal.** r=4, w=2, x=1. So 644 is `rw-r--r--` and 755 is `rwxr-xr-x`.
Learning those two covers most of what I'll actually type.

**Directories mean something different**, and this is the part I had wrong:

| bit | on a file | on a directory |
|---|---|---|
| `r` | read contents | **list the names inside** |
| `w` | modify contents | **create/delete/rename entries** |
| `x` | execute | **traverse — reach anything through it** |

Two consequences fall out that aren't obvious:

1. **`r` and `x` are genuinely independent powers.** You can list a directory
   without being able to open anything in it, and you can open a file by its
   exact name in a directory you cannot list.
2. **Deletion is a property of the directory, not the file.** `w` on the
   directory lets you delete a file you don't own and can't write.

**The three special bits:**
- **setuid** (4000) on an executable — runs as the file's owner. Rare, mostly
  a liability.
- **setgid** (2000) on a *directory* — new files inherit the directory's
  group instead of the creator's. This is the one that matters for shared lab
  data.
- **sticky** (1000) on a directory — only the file's owner may delete it, even
  if everyone can write the directory. This is the `t` in `drwxrwxrwt` that I
  saw on `/tmp` yesterday without knowing what it was.

**umask is subtractive.** Defaults are 666 for files and 777 for directories;
the mask is removed from that. It can only ever *remove* permission, which is
why **a new file never comes out executable** no matter what the umask is —
you have to `chmod +x` deliberately.

## 💻 Hands-on — commands / code I ran

Everything ran in WSL2 Ubuntu under `~`, deliberately **not** under `/mnt/c` —
and section 5 below is why that mattered far more than I expected.

```bash
$ cd ~/day02 && df -T . | awk 'NR==2{print $2}'
ext4
```

**1. umask is subtractive — and never grants `x`**

```
  umask 022 -> file -rw-r--r--   dir drwxr-xr-x
  umask 077 -> file -rw-------   dir drwx------
  umask 002 -> file -rw-rw-r--   dir drwxrwxr-x
```

**2. chmod, numeric and symbolic**

```
  chmod 600      -> -rw-------
  chmod u+x,g+r  -> -rwxr-----
  chmod a-x      -> -rw-r-----
  chmod 644      -> -rw-r--r--
```

**3. Directory `r` vs `x` — the result that surprised me**

A directory `vault/` containing `data.txt` at mode 600, with the directory set
three ways:

```
  vault r-x (500): ls -> data.txt       | cat -> secret
  vault r-- (400): ls -> data.txt       | cat -> Permission denied
  vault --x (100): ls -> Permission denied | cat -> secret
```

The last line is the one to remember: **with `--x` I cannot list the directory
at all, but I can still read a file inside it if I know its exact name.**
Listing and traversing are separate privileges. I'd assumed `r` on a directory
implied access to its contents; it doesn't.

**4. Deletion is governed by the directory**

```bash
$ chmod 444 raw/sample.fastq && echo corrupt >> raw/sample.fastq
Permission denied
$ chmod 555 raw && rm raw/sample.fastq
Permission denied
```

The file is read-only *and* the directory is non-writable, so neither the
append nor the delete succeeds. If I'd left the directory writable, the
`chmod 444` on the file would not have stopped `rm`.

**5. The sticky bit, from yesterday's `/tmp` finding**

```
  /tmp        -> drwxrwxrwt
  shared 1777 -> drwxrwxrwt
```

**6. Auditing a tree**

```bash
$ find . -type f -perm -o+w
./audit/world_writable.txt

$ chmod 400 vault && namei -l vault/data.txt
f: vault/data.txt
dr-------- hussayn hussayn vault
                            data.txt - Permission denied
```

`namei -l` walks every component of the path and shows where access breaks —
here the directory, not the file. That's the tool for "permission denied" on a
cluster, and I'd have been staring at the file itself.

## 🔬 Applied to biology

- **Raw sequencing data should be `chmod 444` the moment it lands.** It's the
  one thing in a project that cannot be regenerated, and a pipeline bug that
  appends to a FASTQ instead of writing a new file is silent, unrecoverable
  corruption. Today showed the file mode alone isn't sufficient though — if
  the containing directory stays writable, the file can still be deleted. Both
  need setting.
- **Shared lab directories need setgid plus `umask 002`.** Without setgid,
  every file a collaborator creates belongs to *their* primary group and the
  rest of the group can't read it. That's the usual cause of "it works for
  me" on a shared cluster.
- **Reference genomes belong in a read-only shared location** — one copy,
  `chmod 444`, owned by whoever maintains it, not a per-user copy of a 3 GB
  file.
- **`namei -l` first** when a cluster job reports permission denied. The block
  is almost always a parent directory partway up the path.
- **Private keys cannot live on `/mnt/c`** — see below. That one has an
  immediate practical consequence for Day 5.

## ⚠️ Mistakes / gotchas I hit

**The Windows drive cannot represent Unix permissions at all.** This is the
real finding of the day and I only looked because yesterday's
`check_scratch.sh` reported the repo as a `9p` filesystem.

Same operations, two filesystems:

```
  ext4   created          -> -rw-r--r--
  ext4   after chmod 600  -> -rw-------
  ext4   after chmod 444  -> -r--r--r--
  ext4   write to a 444 file: Permission denied

  9p     created          -> -rwxrwxrwx
  9p     after chmod 600  -> -rwxrwxrwx      <- IGNORED
  9p     after chmod 444  -> -r-xr-xr-x      <- partially applied
  9p     write to a 444 file: Permission denied
```

So it isn't that `chmod` silently does nothing — it's more specific than that.
**9p maps only Windows' read-only attribute**, which is one bit. `chmod 600`
has no effect because "writable" is unchanged; `chmod 444` works as far as
"read-only" goes but leaves the execute bits on and gives everyone read
access. **`chmod 400` and `chmod 444` are indistinguishable there** — there is
no way to express "owner only". umask is ignored too:

```
  ext4   umask 077 -> -rw-------
  9p     umask 077 -> -rwxrwxrwx
```

The mount options say why — the 9p mount is given a fixed `uid=1000;gid=1000`
and no permission model beyond that:

```
C:\ 9p rw,noatime,aname=drvfs;path=C:\;uid=1000;gid=1000;symlinkroot=/mnt/,cache=0x5,...
```

**The practical consequence I tested:** an ssh private key created on `/mnt/c`
is `-rwxrwxrwx` after `chmod 600`. It is world-readable and cannot be
protected. So **ssh keys must not live on the Windows drive** — they go in
`~/.ssh` inside WSL. Same for anything else where the mode is the security
boundary.

**A correction to something I'd assumed.** I expected `ssh -i badkey host` to
refuse with "UNPROTECTED PRIVATE KEY FILE". It didn't — not even on ext4 with
a deliberately 644 key. Testing the key-loading path directly shows the check
does exist:

```
ssh version: OpenSSH_10.2p1 Ubuntu-2ubuntu3.8
  mode 600  (-rw-------)  ssh-keygen -y: loaded OK
  mode 640  (-rw-r-----)  ssh-keygen -y: REFUSED (unprotected private key)
  mode 644  (-rw-r--r--)  ssh-keygen -y: REFUSED
  mode 666  (-rw-rw-rw-)  ssh-keygen -y: REFUSED
  mode 777  (-rwxrwxrwx)  ssh-keygen -y: REFUSED
```

The reason `ssh` itself stayed quiet: it only loads the **private** key after
the server has accepted the corresponding **public** key. My test key isn't
registered with GitHub, so the server rejected it at the public-key stage and
the private key was never read — no load, no permission check. `ssh-keygen -y`
reads the private key directly, so it's the reliable test.

**The setgid demonstration didn't work, and that's worth recording.** My user
and my primary group are both `hussayn`:

```
uid=1000(hussayn) gid=1000(hussayn) groups=1000(hussayn),4(adm),24(cdrom),...
  project_sgid  -> drwxrwsr-x   (the s is there)
  file in plain dir: group = hussayn
  file in sgid  dir: group = hussayn    <- same, so the effect is invisible
```

The setgid bit is set correctly — `drwxrwsr-x` — but inheriting the
directory's group gives the same answer as inheriting mine, so nothing
visibly changes. Showing it properly needs a second group
(`sudo groupadd labdata`), which needs an interactive password I couldn't
supply from the script. **Still to do**, noted below.

**I walked into yesterday's quoting trap a second time.** Running a multi-line
`bash -c '...'` through `wsl.exe` from Git Bash mangled the `awk` program and
the variable expansions:

```
awk: cmd. line:1: "NR==2{print
awk: cmd. line:1: ^ unterminated string
```

Yesterday's note says "quoting through two shells is a losing game, so write a
script" and I did it anyway because the command looked short enough. Writing
it to a `.sh` file and running the file worked first time. The lesson didn't
stick until it cost me twice.

## 🧠 Self-test
- [x] Can I explain this out loud, without notes?
- [x] Could I redo this from scratch tomorrow?
- One question I'd expect in an interview about this topic, and my answer:
  - Q: A collaborator is in the right group but still can't write to a shared
    project directory. How do you debug it?
  - A: First `id` as that user — a group added with `usermod -aG` doesn't
    apply to an existing session, so they may just need to log out and back
    in. Then `namei -l` on the full path, because the block is usually a
    parent directory missing `x` or `w` rather than the target itself; I'd
    have gone straight to the file before today. Then check the directory
    actually has `w` for the group, and whether it has setgid — without it
    their new files get their own primary group and the next person hits the
    same problem. Finally their `umask`: at 022 everything they create is
    group-read-only, so the directory works and the contents don't. What I
    wouldn't do is `chmod -R 777`, which makes the problem permanent and
    insecure. And if the directory is on a filesystem that can't represent
    permissions — a mounted Windows drive, some network shares — none of this
    applies and the mode bits are decoration.

## 📄 Paper or doc — source + 2–3 line takeaway

`man 7 inode`, the "file type and mode" section.

The spec is precise about something I'd been vague on: the low 12 bits of
`st_mode` are the *file mode bits*, of which only the low 9 are the
*permission bits* — the other three are setuid, setgid and sticky, which is
why `chmod 2775` has four digits. On setgid directories it says files created
there "inherit their group ID from the directory, not from the effective group
ID of the creating process", and that subdirectories inherit the bit too, so
the behaviour propagates down a tree. The sticky bit's definition is narrower
than I'd assumed: a file in such a directory "can be renamed or deleted only
by the owner of the file, by the owner of the directory, and by a privileged
process" — the directory owner is included, which I hadn't realised.

## Commit message
> Day 2: File permissions — wrote check_perms.sh, found /mnt/c (9p) cannot represent Unix permissions at all

## Blockers / questions to revisit

- **setgid still undemonstrated.** Needs `sudo groupadd labdata`, which wants
  an interactive password. Worth doing by hand before Week 4's project, since
  the shared-directory pattern matters there.
- Days 3 and 4 are still outstanding — I was away 25–27 Dec. Doing them next,
  in order, since Day 4's resource work builds on Day 3's process model.
- `check_perms.sh` flags a 1777 sticky directory as "group-writable without
  setgid". Technically true, arguably noise for a `/tmp`-style directory.
  Left as-is and documented rather than special-cased; revisit if it gets
  annoying.
- Is there a way to get real permissions on Windows files from WSL, or is
  keeping everything on the Linux side the only answer? Suspect the latter.
