# notes/

The lab notebook for this program — generated from `Bioinformatics_Tracker.xlsx`.

- **`daily/week-NN/`** — one file per study day (168 total), already created.
  Each has the topic, date, and a full learning structure — objective,
  theory, hands-on, applied-to-biology, gotchas, self-test, further
  reading, commit message — as **blank prompts**. Nothing here is
  pre-written; filling it in *is* the studying.
- **`weekly/week-NN.md`** — one per week (28 total): links to that week's
  6 days, plus skills/commands acquired, a mini-project slot, the rubric,
  and a reflection prompt.
- **`daily/TEMPLATE.md`** / **`weekly/TEMPLATE.md`** — blank versions, for
  a day/week the tracker doesn't have.
- **`weekly/RUBRIC.md`** — the full self-assessment rubric, standalone.

Everything under `daily/` and `weekly/` is safe from
`scripts/generate_notes.py`'s default run — it only ever adds missing
files, never overwrites what you've written. `--force` exists to
intentionally wipe and regenerate blank templates; it's destructive on
purpose, so use it only right after changing the template itself.
