# Bioinformatics Training — Lab Notebook

![Status](https://img.shields.io/badge/status-in%20progress-blue)
![Duration](https://img.shields.io/badge/duration-7%20months%20%7C%2028%20weeks-informational)
![Stack](https://img.shields.io/badge/stack-python%20%7C%20R%20%7C%20bash-green)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

A self-directed training program taking me from zero to research-ready in
computational biology — documented daily, in public, as evidence of the
work rather than a claim about it.

## Table of contents

- [About](#about)
- [Curriculum overview](#curriculum-overview)
- [Repo layout](#repo-layout)
- [Daily workflow](#daily-workflow)
- [Self-assessment](#self-assessment)
- [Regenerating notes](#regenerating-notes-if-the-plan-changes)
- [Pushing to GitHub](#pushing-to-github)
- [License](#license)

## About

**What this is:** a 28-week, 168-study-day curriculum in Linux, statistics,
Python, R/Bioconductor, algorithms, NGS pipelines, and machine learning,
built around a 6-days-on/1-day-off schedule (~2 hrs/day) so the material is
spaced out rather than crammed.

**Why it exists:** to build the specific kind of evidence PhD committees and
research supervisors look for — independent projects, reproducible code,
and a consistent public track record — rather than credentials alone.

**Who it's for:** me, first. `Bioinformatics_Tracker.xlsx` in this repo is
the master plan; everything else here (daily/weekly notes, the roadmap) is
generated from it. Longer-term, a cleaned-up version of this may become the
basis for a course for others starting from zero — but that comes after the
material has actually been lived through once, not before.

## Curriculum overview

| Month | Focus | Weeks | Dates | Goal |
|---|---|---|---|---|
| 1 | Linux, Bash, Git, Computational Foundations | 1–4 | Jul 27 – Aug 22, 2026 | Become computationally independent |
| 2 | Statistics, Probability, Linear Algebra | 5–8 | Aug 24 – Sep 19, 2026 | Statistical thinking, not button-clicking |
| 3 | Python for Bioinformatics | 9–12 | Sep 21 – Oct 17, 2026 | Write clean, scalable scientific code |
| 4 | R, Bioconductor, Workflows | 13–16 | Oct 19 – Nov 14, 2026 | Reproducible research mastery |
| 5 | Algorithms (Alignment, BLAST, Assembly) | 17–20 | Nov 16 – Dec 12, 2026 | Core sequence-analysis algorithms |
| 6 | NGS Pipelines (DNA/RNA-seq) | 21–24 | Dec 14, 2026 – Jan 09, 2027 | End-to-end sequencing analysis |
| 7 | Machine Learning + Capstone | 25–28 | Jan 11 – Feb 06, 2027 | Research-ready bioinformatician |

Full week-by-week breakdown: [ROADMAP.md](ROADMAP.md) (auto-generated from
the tracker — see [Regenerating notes](#regenerating-notes-if-the-plan-changes)).

## Repo layout

```
├── Bioinformatics_Tracker.xlsx   # master plan (source of truth)
├── ROADMAP.md                    # auto-generated week-by-week view
├── LICENSE
├── data/                         # raw/example data (gitignored — see data/README.md)
├── resources/                    # books/ papers/ cheat_sheets/ datasets/ tutorials/
├── scripts/                      # generate_notes.py, plus linux/ bash/ python/ r/ ngs/ rna_seq/ wgs/ utilities/
├── notebooks/                    # Jupyter / RMarkdown analyses
├── results/                      # plots, tables, pipeline outputs
├── figures/                      # diagrams, PCA plots, workflow charts
└── notes/
    ├── daily/week-NN/            # one file per study day, pre-built from the tracker
    └── weekly/                   # one file per week: skills, mini-project, rubric, reflection
```

## Daily workflow

1. Open today's file in `notes/daily/week-NN/` (named by date and day number).
2. Work the checklist: 📘 theory → 💻 hands-on → 🔬 apply it to a biology
   question → 🧠 self-test → 📄 paper/docs.
3. Fill in the commit message line at the bottom, then:
   ```bash
   git add .
   git commit -m "Day N: <what you did>"
   git push
   ```
4. On day 6 of each week, open that week's file in `notes/weekly/` and fill
   in skills gained, the mini-project, the rubric, and a short reflection.

Every section in a daily/weekly file is a **prompt for what I write**, not
pre-filled content — the point of this repo is that the notes are mine.

## Self-assessment

`notes/weekly/RUBRIC.md` has the full weekly self-assessment rubric
(code & function / documentation / reproducibility / results &
interpretation). Score honestly — a repeated low score on the same
criterion is the signal to slow down before moving on.

## Regenerating notes (if the plan changes)

Edit `Bioinformatics_Tracker.xlsx` (retitle a day, shift dates, add a week),
then:

```bash
python scripts/generate_notes.py
```

This only **creates missing files** — anything you've already written in
`notes/` is left alone. `ROADMAP.md` is the one file always rebuilt fresh,
since it's pure derived data. (`--force` exists to fully regenerate blank
templates on purpose — it discards existing notes, so use it deliberately.)

## Pushing to GitHub

```bash
git init
git add .
git commit -m "Initial commit: training repo scaffold"
gh repo create bioinformatics-training --public --source=. --push
# or, without the gh CLI:
# git remote add origin <your-repo-url>
# git branch -M main
# git push -u origin main
```

## License

[MIT](LICENSE) — update the copyright name before publishing.
