# notes/

My lab notebook for this program — generated from `Bioinformatics_Tracker.xlsx`.

- **`daily/week-NN/`** — one file per study day. These are **not** pre-built:
  a day's file is created on the day I reach it, by
  `python scripts/generate_notes.py --today`. So whatever is in here is
  work I've actually done. Each note carries the topic, the date, and the
  full structure — objective, theory, hands-on, applied-to-biology,
  gotchas, self-test, further reading, commit message.
- **`weekly/week-NN.md`** — one per 6-day block: links to that block's days,
  plus skills/commands acquired, a mini-project slot, the rubric, and a
  reflection. Created alongside the first day of the block.
- **`daily/TEMPLATE.md`** / **`weekly/TEMPLATE.md`** — blank versions, for a
  day or week the tracker doesn't cover.
- **`weekly/RUBRIC.md`** — the full self-assessment rubric, standalone.

A **week** here is a 6-day block of the program, not a calendar week. I
study every day with no scheduled rest day, so week boundaries drift across
weekdays.

If I write a day up late, the note says so — it keeps its scheduled
**Date:** and gains a **Logged:** line with the date I actually did it. I'd
rather the record show a gap than imply a day happened when it didn't.

Nothing under `daily/` or `weekly/` is touched by a normal run of
`scripts/generate_notes.py` — it only ever adds files that are missing.
Notes are matched by day number rather than filename, so re-dating or
retitling the plan won't orphan work I've already written. `--force` exists
to deliberately wipe and regenerate blank templates; it's destructive on
purpose, so I only use it right after changing a template itself.
