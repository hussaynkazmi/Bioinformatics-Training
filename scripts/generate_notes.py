#!/usr/bin/env python3
"""
generate_notes.py

Reads Bioinformatics_Tracker.xlsx (the master plan) and (re)builds the
notes/ scaffold and ROADMAP.md from it.

SAFE TO RE-RUN (default): if a daily or weekly note file already exists, it
is left untouched (your written notes are never overwritten). Only
ROADMAP.md is always regenerated, since it's a pure derived view of the
tracker.

Usage:
    python scripts/generate_notes.py [path/to/Bioinformatics_Tracker.xlsx] [--force]

--force overwrites every daily/weekly file with a freshly generated blank
template, discarding anything you'd written in them. Only use it on
purpose (e.g. right after changing the template itself, before you've
started filling anything in).

If no path is given, it looks for Bioinformatics_Tracker.xlsx in the repo root.
"""
import re
import sys
from pathlib import Path
from datetime import datetime
from openpyxl import load_workbook

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_TRACKER = REPO_ROOT / "Bioinformatics_Tracker.xlsx"

CHECKLIST = """## Checklist
- [ ] \U0001F4D8 Theory (30\u201340 min)
- [ ] \U0001F4BB Hands-on (60 min)
- [ ] \U0001F4C4 Paper / docs (20\u201330 min)
- [ ] \U0001F9E0 Notes + GitHub commit (15 min)"""

FORCE = "--force" in sys.argv


def slugify(text: str) -> str:
    text = re.sub(r"[/(),]", " ", text.lower())
    text = re.sub(r"[^a-z0-9]+", "-", text).strip("-")
    return text[:60] or "untitled"


def parse_tracker(path: Path):
    wb = load_workbook(path, data_only=True)
    ws = wb.active
    rows = []
    cur_focus = cur_month = cur_week = None
    for r in range(6, ws.max_row + 1):
        a = ws.cell(row=r, column=1).value
        b = ws.cell(row=r, column=2).value
        c = ws.cell(row=r, column=3).value
        d = ws.cell(row=r, column=4).value
        e = ws.cell(row=r, column=5).value
        f = ws.cell(row=r, column=6).value
        if a:
            cur_focus = a.strip()
        if c:
            cur_month = c.strip()
        if d:
            cur_week = d.strip()
        if not e or not isinstance(b, datetime):
            continue
        day_num_in_week = int(re.search(r"\d+", e).group())
        wk_match = re.match(r"Week\s+(\d+)\s*(.*)", cur_week or "")
        week_num = int(wk_match.group(1)) if wk_match else 0
        week_theme = (wk_match.group(2).strip() if wk_match and wk_match.group(2) else "").strip()
        mo_match = re.match(r"Month\s+(\d+)", cur_month or "")
        month_num = int(mo_match.group(1)) if mo_match else 0
        rows.append({
            "date": b,
            "focus_area": cur_focus or "",
            "month": cur_month or "",
            "month_num": month_num,
            "week": cur_week or "",
            "week_num": week_num,
            "week_theme": week_theme,
            "day_label": e.strip(),
            "day_num_in_week": day_num_in_week,
            "topic": (f or "").strip(),
        })
    return rows


def build_daily_note(idx, row, week_dir):
    topic = row["topic"] or f'{row["week_theme"]} \u2014 continue this week\'s project work'
    slug = slugify(topic if row["topic"] else row["week_theme"])
    fname = f'{row["date"]:%Y-%m-%d}_day{idx:03d}_{slug}.md'
    fpath = week_dir / fname
    if fpath.exists() and not FORCE:
        return fpath, False
    content = f"""# Day {idx} \u00b7 {topic}

- **Date:** {row['date']:%A, %B %d, %Y}
- **Program month:** {row['month']} \u2014 {row['focus_area']}
- **Program week:** {row['week']} (Day {row['day_num_in_week']} of 6)

## Learning objective
> By the end of today I can: _{topic.strip().rstrip('.') or 'complete this day\u2019s work'}_

{CHECKLIST}

## \U0001F4D8 Theory \u2014 concept notes
_What is this, in my own words? Why does it matter for bioinformatics?_


## \U0001F4BB Hands-on \u2014 commands / code I ran
_Paste the real commands/snippets, not just "did the tutorial."_


## \U0001F52C Applied to biology
_Where would I actually use this on real sequencing/omics data?_


## \u26A0\uFE0F Mistakes / gotchas I hit


## \U0001F9E0 Self-test
- [ ] Can I explain this out loud, without notes?
- [ ] Could I redo this from scratch tomorrow?
- One question I'd expect in an interview about this topic, and my answer:
  - Q: 
  - A: 

## \U0001F4C4 Paper or doc \u2014 source + 2\u20133 line takeaway


## Commit message
> Day {idx}: 

## Blockers / questions to revisit
"""
    fpath.write_text(content)
    return fpath, True


RUBRIC_TABLE = """| Criterion | Excellent (3) | Satisfactory (2) | Needs Improvement (1) | Self-score |
|---|---|---|---|---|
| Code & Function | Runs reliably, well-structured, has checks | Mostly works, minor bugs | Frequently fails / unorganized | |
| Documentation | Clear README, helpful comments | Present but light on detail | Little to none | |
| Reproducibility | Env file, automated, few manual steps | Some manual steps needed | No setup instructions | |
| Results & Interpretation | Correct, well-presented, clear interpretation | Mostly correct, could be clearer | Errors or missing interpretation | |
"""


def build_weekly_note(week_num, week_rows, weekly_dir):
    fpath = weekly_dir / f"week-{week_num:02d}.md"
    if fpath.exists() and not FORCE:
        return fpath, False
    theme = week_rows[0]["week_theme"] or week_rows[0]["week"]
    start, end = week_rows[0]["date"], week_rows[-1]["date"]
    day_links = "\n".join(
        f'- [ ] Day {r["day_num_in_week"]}: {r["topic"] or "(project work)"} '
        f'\u2014 `notes/daily/week-{week_num:02d}/{r["date"]:%Y-%m-%d}_day*.md`'
        for r in week_rows
    )
    content = f"""# Week {week_num} \u2014 {theme}

- **Dates:** {start:%b %d} \u2013 {end:%b %d, %Y}
- **Month:** {week_rows[0]['month']} \u2014 {week_rows[0]['focus_area']}

## This week's days
{day_links}

## Skills / tools I can now use confidently


## Commands I'd have to look up vs. ones I know by heart


## Papers or docs I read this week


## Mini-project / weekly goal
_What are you building or reviewing to close out this week?_


## Self-assessment (see notes/weekly/RUBRIC.md for the full rubric)
{RUBRIC_TABLE}

## Reflection
- What clicked this week?
- What's still fuzzy?
- What will I review before moving on?

## Notes for next week

"""
    fpath.write_text(content)
    return fpath, True


def build_roadmap(rows, repo_root):
    weeks = {}
    for r in rows:
        weeks.setdefault(r["week_num"], []).append(r)
    lines = [
        "# Roadmap \u2014 Bioinformatics Training (auto-generated)",
        "",
        "Regenerated from `Bioinformatics_Tracker.xlsx` by `scripts/generate_notes.py`.",
        "Edit the tracker, then re-run the script \u2014 this file is always rebuilt fresh;",
        "your files under `notes/daily/` and `notes/weekly/` are never touched.",
        "",
        "| Week | Dates | Month | Theme | Notes |",
        "|---|---|---|---|---|",
    ]
    for wn in sorted(weeks):
        wr = weeks[wn]
        start, end = wr[0]["date"], wr[-1]["date"]
        theme = wr[0]["week_theme"] or wr[0]["week"]
        month = wr[0]["month"]
        lines.append(
            f'| {wn} | {start:%b %d}\u2013{end:%b %d, %Y} | {month} | {theme} | '
            f'[week-{wn:02d}.md](notes/weekly/week-{wn:02d}.md) |'
        )
    (repo_root / "ROADMAP.md").write_text("\n".join(lines) + "\n")


def main():
    positional = [a for a in sys.argv[1:] if not a.startswith("--")]
    tracker_path = Path(positional[0]) if positional else DEFAULT_TRACKER
    if FORCE:
        print("--force: overwriting existing daily/weekly notes with fresh templates.")
    if not tracker_path.exists():
        print(f"Tracker not found: {tracker_path}")
        sys.exit(1)

    rows = parse_tracker(tracker_path)
    daily_dir = REPO_ROOT / "notes" / "daily"
    weekly_dir = REPO_ROOT / "notes" / "weekly"

    weeks = {}
    for r in rows:
        weeks.setdefault(r["week_num"], []).append(r)

    created_daily = skipped_daily = 0
    for idx, row in enumerate(rows, start=1):
        week_dir = daily_dir / f'week-{row["week_num"]:02d}'
        week_dir.mkdir(parents=True, exist_ok=True)
        _, created = build_daily_note(idx, row, week_dir)
        created_daily += created
        skipped_daily += not created

    created_weekly = skipped_weekly = 0
    weekly_dir.mkdir(parents=True, exist_ok=True)
    for wn in sorted(weeks):
        _, created = build_weekly_note(wn, weeks[wn], weekly_dir)
        created_weekly += created
        skipped_weekly += not created

    build_roadmap(rows, REPO_ROOT)

    print(f"Daily notes: {created_daily} created, {skipped_daily} already existed (left untouched)")
    print(f"Weekly notes: {created_weekly} created, {skipped_weekly} already existed (left untouched)")
    print(f"Total study days parsed: {len(rows)} across {len(weeks)} weeks")
    print("ROADMAP.md rebuilt.")


if __name__ == "__main__":
    main()
