#!/usr/bin/env python3
"""
generate_notes.py

Reads Bioinformatics_Tracker.xlsx (my master plan) and builds notes from it.

I work this program one day at a time, so by default this script does NOT
scaffold all 168 notes up front. It creates the note for a single day, when
I actually get to that day, and keeps ROADMAP.md's progress table in sync
with what exists on disk.

Usage:
    python scripts/generate_notes.py                 # refresh ROADMAP.md + README progress only
    python scripts/generate_notes.py --today         # create today's note (+ its week note)
    python scripts/generate_notes.py --day 7         # create day 7's note (catching up)
    python scripts/generate_notes.py --all           # scaffold every remaining note (recovery)
    python scripts/generate_notes.py --day 7 --force # overwrite day 7 with a blank template

An existing note is never overwritten unless --force is passed. ROADMAP.md
and the progress block in README.md are always rebuilt, since both are pure
derived views of the tracker plus what's on disk.

If no tracker path is given, it looks for Bioinformatics_Tracker.xlsx in the
repo root.
"""
import argparse
import re
import sys
from pathlib import Path
from datetime import date, datetime
from openpyxl import load_workbook

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_TRACKER = REPO_ROOT / "Bioinformatics_Tracker.xlsx"
TOTAL_DAYS = 168
# A blank generated template is ~1.2 kB. Above this, a note has real content.
WRITTEN_UP_BYTES = 2000

CHECKLIST = """## Checklist
- [ ] \U0001F4D8 Theory (30–40 min)
- [ ] \U0001F4BB Hands-on (60 min)
- [ ] \U0001F4C4 Paper / docs (20–30 min)
- [ ] \U0001F9E0 Notes + GitHub commit (15 min)"""

PROGRESS_START = "<!-- progress:start -->"
PROGRESS_END = "<!-- progress:end -->"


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


def topic_of(row):
    """The day's title, falling back to the week theme for unlabelled days."""
    return row["topic"] or f'{row["week_theme"]} — continue this week\'s project work'


def existing_daily(idx: int, week_num: int, daily_dir: Path):
    """Find day `idx`'s note regardless of the date or slug in its filename.

    Matching on the day number keeps already-written notes findable even if I
    re-date the tracker or retitle a topic later.
    """
    hits = sorted((daily_dir / f"week-{week_num:02d}").glob(f"*_day{idx:03d}_*.md"))
    return hits[0] if hits else None


def build_daily_note(idx, row, daily_dir, force=False, today=None):
    week_dir = daily_dir / f'week-{row["week_num"]:02d}'
    week_dir.mkdir(parents=True, exist_ok=True)

    found = existing_daily(idx, row["week_num"], daily_dir)
    if found and not force:
        return found, False

    topic = topic_of(row)
    slug = slugify(topic if row["topic"] else row["week_theme"])
    fpath = week_dir / f'{row["date"]:%Y-%m-%d}_day{idx:03d}_{slug}.md'
    if found and force and found != fpath:
        found.unlink()

    # If I'm writing this up on a different day than the plan scheduled it,
    # say so in the note rather than let the header imply otherwise.
    today = today or date.today()
    logged = ""
    if today != row["date"].date():
        logged = f"\n- **Logged:** {today:%A, %B %d, %Y} (caught up)"

    content = f"""# Day {idx} · {topic}

- **Date:** {row['date']:%A, %B %d, %Y}
- **Program month:** {row['month']} — {row['focus_area']}
- **Program week:** {row['week']} (Day {row['day_num_in_week']} of 6){logged}

## Learning objective
> By the end of today I can: _{topic.strip().rstrip('.') or 'complete this day’s work'}_

{CHECKLIST}

## \U0001F4D8 Theory — concept notes
_What is this, in my own words? Why does it matter for bioinformatics?_


## \U0001F4BB Hands-on — commands / code I ran
_Paste the real commands/snippets, not just "did the tutorial."_


## \U0001F52C Applied to biology
_Where would I actually use this on real sequencing/omics data?_


## ⚠️ Mistakes / gotchas I hit


## \U0001F9E0 Self-test
- [ ] Can I explain this out loud, without notes?
- [ ] Could I redo this from scratch tomorrow?
- One question I'd expect in an interview about this topic, and my answer:
  - Q:
  - A:

## \U0001F4C4 Paper or doc — source + 2–3 line takeaway


## Commit message
> Day {idx}:

## Blockers / questions to revisit
"""
    fpath.write_text(content, encoding="utf-8")
    return fpath, True


RUBRIC_TABLE = """| Criterion | Excellent (3) | Satisfactory (2) | Needs Improvement (1) | Self-score |
|---|---|---|---|---|
| Code & Function | Runs reliably, well-structured, has checks | Mostly works, minor bugs | Frequently fails / unorganized | |
| Documentation | Clear README, helpful comments | Present but light on detail | Little to none | |
| Reproducibility | Env file, automated, few manual steps | Some manual steps needed | No setup instructions | |
| Results & Interpretation | Correct, well-presented, clear interpretation | Mostly correct, could be clearer | Errors or missing interpretation | |
"""


def build_weekly_note(week_num, week_rows, start_idx, weekly_dir, force=False):
    weekly_dir.mkdir(parents=True, exist_ok=True)
    fpath = weekly_dir / f"week-{week_num:02d}.md"
    if fpath.exists() and not force:
        return fpath, False
    theme = week_rows[0]["week_theme"] or week_rows[0]["week"]
    start, end = week_rows[0]["date"], week_rows[-1]["date"]
    day_links = "\n".join(
        f'- [ ] Day {r["day_num_in_week"]} (Day {start_idx + i} overall): {topic_of(r)} '
        f'— `notes/daily/week-{week_num:02d}/{r["date"]:%Y-%m-%d}_day{start_idx + i:03d}_*.md`'
        for i, r in enumerate(week_rows)
    )
    content = f"""# Week {week_num} — {theme}

- **Dates:** {start:%b %d} – {end:%b %d, %Y}
- **Month:** {week_rows[0]['month']} — {week_rows[0]['focus_area']}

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
    fpath.write_text(content, encoding="utf-8")
    return fpath, True


def is_written_up(path: Path) -> bool:
    """True when a note contains my actual work, not just the blank template.

    Creating a day's note must not make the progress bar claim the day is
    done - the whole point of the progress block is that it cannot overstate
    how far along I am. A freshly generated template is ~1.2 kB with no
    ticked boxes; a written-up note is substantially larger and has the
    checklist filled in.
    """
    if path is None or not path.exists():
        return False
    if "- [x]" in path.read_text(encoding="utf-8", errors="replace"):
        return True
    return path.stat().st_size > WRITTEN_UP_BYTES


def progress_stats(rows, daily_dir):
    """How many days are actually written up, overall and per week."""
    done_per_week = {}
    done_total = 0
    for idx, row in enumerate(rows, start=1):
        wn = row["week_num"]
        done_per_week.setdefault(wn, 0)
        if is_written_up(existing_daily(idx, wn, daily_dir)):
            done_per_week[wn] += 1
            done_total += 1
    return done_total, done_per_week


def progress_block(rows, done_total):
    """The shared progress summary embedded in both README.md and ROADMAP.md."""
    pct = done_total * 100 // TOTAL_DAYS
    filled = done_total * 24 // TOTAL_DAYS
    bar = "█" * filled + "░" * (24 - filled)
    start, end = rows[0]["date"], rows[-1]["date"]
    lines = [
        f"`{bar}` **Day {done_total} / {TOTAL_DAYS}** ({pct}%)",
        "",
        f"Started {start:%d %b %Y} · on track to finish {end:%d %b %Y} · "
        f"{TOTAL_DAYS - done_total} days to go",
    ]
    return "\n".join(lines)


def build_roadmap(rows, daily_dir, repo_root):
    weeks = {}
    for idx, r in enumerate(rows, start=1):
        weeks.setdefault(r["week_num"], []).append((idx, r))
    done_total, done_per_week = progress_stats(rows, daily_dir)

    lines = [
        "# Roadmap — Bioinformatics Training (auto-generated)",
        "",
        "Regenerated from `Bioinformatics_Tracker.xlsx` by `scripts/generate_notes.py`.",
        "I edit the tracker, then re-run the script — this file is always rebuilt fresh;",
        "anything I've written under `notes/` is never touched.",
        "",
        "A **week** here is a 6-day block of the program, not a calendar week — I study",
        "every day with no scheduled rest day, so week boundaries drift across weekdays.",
        "",
        progress_block(rows, done_total),
        "",
        "| Week | Dates | Month | Theme | Progress | Notes |",
        "|---|---|---|---|---|---|",
    ]
    for wn in sorted(weeks):
        wr = [r for _, r in weeks[wn]]
        start, end = wr[0]["date"], wr[-1]["date"]
        theme = wr[0]["week_theme"] or wr[0]["week"]
        month = wr[0]["month"]
        done = done_per_week.get(wn, 0)
        if done == len(wr):
            status = f"✅ {done}/{len(wr)}"
        elif done:
            status = f"\U0001F7E1 {done}/{len(wr)}"
        else:
            status = f"▫ {done}/{len(wr)}"
        lines.append(
            f'| {wn} | {start:%b %d}–{end:%b %d, %Y} | {month} | {theme} | {status} | '
            f'[week-{wn:02d}.md](notes/weekly/week-{wn:02d}.md) |'
        )
    lines += [
        "",
        "Legend: ✅ week complete · \U0001F7E1 in progress · ▫ not started yet.",
        "A week's note file appears when I reach that week.",
    ]
    (repo_root / "ROADMAP.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return done_total


def update_readme_progress(rows, done_total, repo_root):
    """Refresh the progress block in README.md, if the markers are there."""
    readme = repo_root / "README.md"
    if not readme.exists():
        return False
    text = readme.read_text(encoding="utf-8")
    if PROGRESS_START not in text or PROGRESS_END not in text:
        return False
    before = text.split(PROGRESS_START)[0]
    after = text.split(PROGRESS_END)[1]
    block = f"{PROGRESS_START}\n{progress_block(rows, done_total)}\n{PROGRESS_END}"
    readme.write_text(before + block + after, encoding="utf-8")
    return True


def parse_args():
    p = argparse.ArgumentParser(
        description="Build daily/weekly notes and the roadmap from the tracker.")
    p.add_argument("tracker", nargs="?", default=None,
                   help="path to the tracker (default: repo root)")
    g = p.add_mutually_exclusive_group()
    g.add_argument("--today", action="store_true",
                   help="create the note for today's scheduled day")
    g.add_argument("--day", type=int, metavar="N",
                   help=f"create the note for day N (1-{TOTAL_DAYS})")
    g.add_argument("--all", action="store_true",
                   help="scaffold every missing note (recovery; not the daily path)")
    p.add_argument("--force", action="store_true",
                   help="overwrite existing notes with blank templates (destructive)")
    return p.parse_args()


def main():
    args = parse_args()
    tracker_path = Path(args.tracker) if args.tracker else DEFAULT_TRACKER
    if not tracker_path.exists():
        print(f"Tracker not found: {tracker_path}")
        sys.exit(1)

    rows = parse_tracker(tracker_path)
    daily_dir = REPO_ROOT / "notes" / "daily"
    weekly_dir = REPO_ROOT / "notes" / "weekly"
    today = date.today()

    # Which days am I being asked to materialise?
    targets = []
    if args.all:
        targets = list(range(1, len(rows) + 1))
    elif args.day is not None:
        if not 1 <= args.day <= len(rows):
            print(f"--day must be between 1 and {len(rows)}")
            sys.exit(1)
        targets = [args.day]
    elif args.today:
        matches = [i for i, r in enumerate(rows, start=1) if r["date"].date() == today]
        if not matches:
            print(f"No study day scheduled for today ({today:%a %d %b %Y}).")
            print("The program runs "
                  f"{rows[0]['date']:%d %b %Y} – {rows[-1]['date']:%d %b %Y}. "
                  "Use --day N to pick a day explicitly.")
            sys.exit(1)
        targets = matches

    if args.force and not targets:
        print("--force only applies with --today, --day or --all. Nothing to do.")
        sys.exit(1)

    week_starts = {}
    for idx, r in enumerate(rows, start=1):
        week_starts.setdefault(r["week_num"], idx)

    created_daily = created_weekly = 0
    for idx in targets:
        row = rows[idx - 1]
        path, made = build_daily_note(idx, row, daily_dir, force=args.force, today=today)
        created_daily += made
        if made:
            print(f"Day {idx:>3}  {row['date']:%a %d %b %Y}  {path.relative_to(REPO_ROOT)}")

        # A day's note is useless without the week note it belongs to.
        wn = row["week_num"]
        wrows = [r for r in rows if r["week_num"] == wn]
        _, wmade = build_weekly_note(wn, wrows, week_starts[wn], weekly_dir,
                                     force=args.force)
        created_weekly += wmade
        if wmade:
            print(f"Week {wn:>2}  notes/weekly/week-{wn:02d}.md")

    done_total = build_roadmap(rows, daily_dir, REPO_ROOT)
    readme_ok = update_readme_progress(rows, done_total, REPO_ROOT)

    if targets:
        print(f"\nCreated {created_daily} daily note(s), {created_weekly} weekly note(s).")
    print(f"Progress: {done_total}/{TOTAL_DAYS} days written up.")
    print("ROADMAP.md rebuilt." + ("" if readme_ok else " (README has no progress markers)"))


if __name__ == "__main__":
    main()
