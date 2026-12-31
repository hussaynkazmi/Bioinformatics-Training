# Bioinformatics Training — Lab Notebook

![Status](https://img.shields.io/badge/status-in%20progress-blue)
![Duration](https://img.shields.io/badge/duration-168%20days%20%7C%2028%20weeks-informational)
![Stack](https://img.shields.io/badge/stack-python%20%7C%20R%20%7C%20bash-green)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

A self-directed training program taking me from zero to research-ready in
computational biology — documented daily, in public, as evidence of the
work rather than a claim about it.

## Progress

<!-- progress:start -->
`░░░░░░░░░░░░░░░░░░░░░░░░` **Day 4 / 168** (2%)

Started 24 Dec 2026 · on track to finish 09 Jun 2027 · 164 days to go
<!-- progress:end -->

Week-by-week status is in [ROADMAP.md](ROADMAP.md). This block and that
table are both generated from what actually exists in `notes/` — they
can't claim a day I haven't done.

## Table of contents

- [About](#about)
- [How to read this repo](#how-to-read-this-repo)
- [Curriculum overview](#curriculum-overview)
- [Repo layout](#repo-layout)
- [Daily workflow](#daily-workflow)
- [Self-assessment](#self-assessment)
- [Regenerating notes](#regenerating-notes-if-the-plan-changes)
- [License](#license)

## About

**What this is:** a 28-week, 168-day curriculum in Linux, statistics,
Python, R/Bioconductor, algorithms, NGS pipelines, and machine learning.
I study every day — there's no scheduled rest day — at roughly 2 hrs/day.

**Why it exists:** to build the specific kind of evidence PhD committees
and research supervisors look for — independent projects, reproducible
code, and a consistent public track record — rather than credentials
alone.

**Who it's for:** me, first. `Bioinformatics_Tracker.xlsx` is the master
plan; the roadmap and every note are generated from it. Longer-term, a
cleaned-up version of this may become the basis for a course for others
starting from zero — but that comes after I've actually lived through the
material once, not before.

## How to read this repo

Two conventions are worth knowing before you browse:

**I only commit days I've actually done.** `notes/daily/` grows one file at
a time, on the day I do the work. If a day isn't there, I haven't reached
it — the repo never pre-fills work to look further along than it is. The
full plan is still public in [ROADMAP.md](ROADMAP.md), so what's planned
and what's done are always both visible, and always distinguishable.

**"Week N" is a 6-day block of the program, not a calendar week.** Since I
study every day, week boundaries drift across weekdays — Week 1 runs
Thu–Tue, Week 2 runs Wed–Mon, and so on. The dates in each note are
correct; they just won't line up with Monday starts.

Gaps in the commit history are days I missed. I'd rather they show than
paper over them — a note written up late says so in its header.

## Curriculum overview

| Month | Focus | Weeks | Dates | Goal |
|---|---|---|---|---|
| 1 | Linux, Bash, Git, Computational Foundations | 1–4 | Dec 24, 2026 – Jan 16, 2027 | Become computationally independent |
| 2 | Statistics, Probability, Linear Algebra | 5–8 | Jan 17 – Feb 09, 2027 | Statistical thinking, not button-clicking |
| 3 | Python for Bioinformatics | 9–12 | Feb 10 – Mar 05, 2027 | Write clean, scalable scientific code |
| 4 | R, Bioconductor, Workflows | 13–16 | Mar 06 – Mar 29, 2027 | Reproducible research mastery |
| 5 | Algorithms (Alignment, BLAST, Assembly) | 17–20 | Mar 30 – Apr 22, 2027 | Core sequence-analysis algorithms |
| 6 | NGS Pipelines (DNA/RNA-seq) | 21–24 | Apr 23 – May 16, 2027 | End-to-end sequencing analysis |
| 7 | Machine Learning + Capstone | 25–28 | May 17 – Jun 09, 2027 | Research-ready bioinformatician |

Full week-by-week breakdown with live progress: [ROADMAP.md](ROADMAP.md).

## Repo layout

```
├── Bioinformatics_Tracker.xlsx   # master plan (source of truth)
├── ROADMAP.md                    # auto-generated week-by-week view + progress
├── LICENSE
├── data/                         # raw/example data (gitignored — see data/README.md)
├── resources/                    # books/ papers/ cheat_sheets/ datasets/ tutorials/
├── scripts/                      # generate_notes.py, plus linux/ bash/ python/ r/ ngs/ rna_seq/ wgs/ utilities/
├── notebooks/                    # Jupyter / RMarkdown analyses
├── results/                      # plots, tables, pipeline outputs
├── figures/                      # diagrams, PCA plots, workflow charts
└── notes/
    ├── daily/week-NN/            # one file per study day — added the day I do it
    └── weekly/                   # one file per week: skills, mini-project, rubric, reflection
```

## Daily workflow

1. Generate today's note (it doesn't exist until I reach the day):
   ```bash
   python scripts/generate_notes.py --today
   ```
   Catching up on a missed day: `--day N` instead. The note records the
   date I actually wrote it up.
2. Work the checklist: 📘 theory → 💻 hands-on → 🔬 apply it to a biology
   question → 🧠 self-test → 📄 paper/docs.
3. Keep anything the day produced — scripts under `scripts/`, outputs under
   `results/` or `figures/`. `data/` is gitignored, so raw inputs get
   described in `data/README.md` rather than committed.
4. Fill in the commit message line at the bottom of the note, then:
   ```bash
   python scripts/generate_notes.py     # refresh progress
   git add .
   git commit -m "Day N: <topic> — <what I actually did>"
   git push
   ```
5. On day 6 of each block, fill in that week's file in `notes/weekly/` —
   skills gained, the mini-project, the rubric, and a short reflection.

Linux work runs in WSL2 (Ubuntu 26.04 LTS), so the filesystem, permissions,
and process behaviour in these notes are real Linux, not a shell emulation
on Windows.

## Self-assessment

`notes/weekly/RUBRIC.md` has the full weekly self-assessment rubric
(code & function / documentation / reproducibility / results &
interpretation). I score honestly — a repeated low score on the same
criterion is the signal to slow down before moving on.

## Regenerating notes (if the plan changes)

I edit `Bioinformatics_Tracker.xlsx` (retitle a day, shift dates, add a
week), then re-run the script:

| Command | What it does |
|---|---|
| `python scripts/generate_notes.py` | Rebuild `ROADMAP.md` + the progress block above. Creates no notes. |
| `… --today` | Create today's note, plus its week note if it opens a block. |
| `… --day N` | Same, for a specific day — for catching up. |
| `… --all` | Scaffold every missing note at once (recovery only, not the daily path). |
| `… --force` | Overwrite with blank templates. **Destructive** — discards what I've written. |

Notes I've already written are never overwritten without `--force`. Day
notes are matched by day number, not filename, so re-dating the tracker
moves the plan without orphaning work I've already done.

## License

[MIT](LICENSE)
