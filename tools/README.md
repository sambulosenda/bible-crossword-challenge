# Puzzle content tooling

These scripts live **outside** the Xcode target — they author the bundled
`Bible Crossword Challenge/Resources/puzzles.json`. They are not compiled into
the app.

## Files
- `puzzle_specs.json` — the source content: an array of
  `{ title, theme, difficulty, verse, reference, words: [{answer, clue}] }`.
  Verses are Berean Standard Bible (public domain, same translation as the
  bundled reader). Each puzzle lists ~16–20
  candidate words; the generator only uses the ones that interlock.
- `generate_puzzles.py` — deterministically builds valid crossword grids from
  the specs and writes the app's `puzzles.json`.
- `americanize_clues.py` — normalises clue and title spelling to American
  English (colour → color, honour → honor, traveller → traveler…) in both
  `puzzle_specs.json` and the shipped `puzzles.json`, text only, so grids,
  ids and order never move. The verse under every clue is the BSB, which is
  American English, and the store is US-first. Run it after authoring;
  `--check` reports without writing (exit 1 if anything would change).
  Titles that quote the KJV are listed in `KEEP_TITLES` and left alone.
- `validate_content.py` — checks what actually shipped: every clue's answer
  matches the letters in its solution grid, pack membership resolves, seasonal
  windows parse, pack-exclusive puzzles stay out of the daily pool, every
  shipped id is written back into its spec. Run it before every content commit.
  (The app's own tests build a synthetic puzzle, so this is the only thing that
  reads the bundled grids.)

## Regenerate the bundled puzzles
```bash
python3 tools/generate_puzzles.py tools/puzzle_specs.json \
  "Bible Crossword Challenge/Resources/puzzles.json"
```
The generator:
- places words so they only touch at real crossings (no accidental words),
- pads/centers each grid to a PRD size (10/12/15),
- assigns sequential `id` (`daily-001`…) and `publishDate` (from 2026-07-01),
- prints a summary and any puzzles it had to drop.

Then check the result:
```bash
python3 tools/validate_content.py
```
It reads `puzzles.json`, `packs.json` and `puzzle_specs.json` and exits non-zero
on anything the app would swallow silently. Warnings (answer overlap inside a
pack) are advisory.

## Add more puzzles
Append new objects to `puzzle_specs.json` (give each ~16–20 distinct A–Z
answers, 3–9 letters, rich in common letters so they interlock), then rerun the
command above. Validate consistency afterwards if you like — every answer's
letters must match the solution grid and no maximal run may be an unintended
word (the generator already enforces this).

**Do NOT set an `id` on new specs — leave it off.** The generator assigns the
next free `daily-NNN` automatically, above the current maximum.

## Puzzle IDs are permanent (do not edit)
Each existing spec carries an explicit `"id"` (`daily-NNN`). That id is the
ONLY link between a puzzle and a player's saved progress
(`PuzzleRecord.puzzleID`). The generator uses a spec's `id` verbatim and only
auto-assigns ids to specs that lack one, so adding new puzzles never renumbers
existing ones.

Never change or remove an existing spec's `id`, and never reuse a retired id —
doing so silently reassigns players' completions to the wrong puzzles.
`publishDate` is cosmetic and may shift.

## Rotation order is NOT cosmetic

This file used to say it was. It is the second thing, after ids, that must not
move.

The app serves the daily by **position**, not by id:

```swift
index = daysSinceEpoch % pool.count   // PuzzleProvider.rotated
```

`pool` is the array in `puzzles.json`, in file order. Reorder it and every
existing player is served a different puzzle on every future day, with the
rotation no longer lining up with what they have already solved. No id changed,
no test failed, nothing looked wrong in review — the whole pool just quietly
shifted under everyone.

The generator used to sort every spec by (difficulty, title), which is stable
only while the bank never grows: the first new easy puzzle with an early title
sorted to index 0 and pushed all 82 dailies down one. It now orders by the
previous `puzzles.json` — whatever already shipped keeps its position, new specs
append after it. New specs append in the order they are written, and the
schedule serves never-played puzzles in that order, so file order is how a
puzzle lands on a date (e.g. a Christmas daily on 25 December).

So the step-2 check is a real safety gate, not a formality:

```bash
git diff --numstat "Bible Crossword Challenge/Resources/puzzles.json"
```

**Deletions must be zero.** Anything else means a shipped puzzle moved. Stop.

Two consequences worth knowing:
- **Don't delete `puzzles.json` and regenerate from scratch.** It is the record
  of the order players are living in; without it the generator has nothing to
  preserve and will fall back to sorting.
- `RotationWrapTests` asserts both pool sizes and both wrap dates, so adding
  content fails the suite until the new dates are recorded in
  `roadmap/README.md`. That failure is the feature.

## Daily rotation
`PuzzleProvider.dailyPuzzle(for:)` shows `puzzles[(daysSinceEpoch) % count]`,
epoch = 2026-07-01. The current pools contain 92 dailies and 97 minis, so they repeat after
92 and 97 days respectively. These are shared rotations, not a promise of
never-repeating content. Adding entries changes the modulo calculation;
verify pool sizes and update `RotationWrapTests` and `roadmap/README.md`.

## Ship a pack

The whole checklist, in order. Nothing here needs knowledge that isn't in this
file — that's the point. The calendar of what to ship and when is
`docs/seasonal-pack-calendar.md`; how packs work is `docs/themed-packs-spec.md`.

1. **Author the specs.** Append one object per puzzle to `puzzle_specs.json`,
   each with `"pack": "<slug>"` and **no** `"id"`. Same shape as a daily
   otherwise: ~16–20 answers, 3–9 letters, rich in common letters. Keep the
   slug identical across every puzzle in the pack — it becomes the id prefix.
2. **Generate.**
   ```bash
   python3 tools/generate_puzzles.py tools/puzzle_specs.json \
     "Bible Crossword Challenge/Resources/puzzles.json"
   ```
   Dailies and minis are built first with unchanged parameters, so `git diff`
   on `puzzles.json` must show **only added lines**. Anything else means an
   existing puzzle moved — stop and find out why before committing.
3. **Write the ids back.** The generator assigned `pack-<slug>-001`… Copy each
   into its spec's `"id"` field. This is not optional: a spec without an id is
   renumbered the next time the bank is reordered, and the id is the only link
   to a player's saved progress.
4. **Add the pack to `Resources/packs.json`:**
   ```json
   {
     "id": "easter",
     "title": "Easter",
     "blurb": "One line. What the collection is, not why it's good.",
     "coverSymbol": "sunrise",
     "accentHex": "#C8912B",
     "isPremium": true,
     "puzzleIDs": ["pack-easter-001", "pack-easter-002"],
     "season": { "kind": "easter", "from": -7, "to": 7 },
     "addedOn": "2027-02-21"
   }
   ```
   `puzzleIDs` is the membership *and* the play order. `season` is `null` for an
   evergreen collection; see the season shapes below.

   `addedOn` is the day the build goes **live**, and it is what puts a **New**
   badge on the pack for a fortnight (`PuzzlePack.newDays`) on the Packs tab and
   the Home carousel, and sorts it to the front of that carousel meanwhile. Set
   it at release, not when you write the JSON — a pack that waits three weeks in
   `main` for a release would otherwise spend most of its badge unseen. Omit it
   and the pack is simply never new, which is correct for anything backfilled.
   Announcing a pack is covered in `docs/seasonal-pack-calendar.md`.
5. **Validate.** `python3 tools/validate_content.py` — must print `OK`.
6. **Test.** `xcodebuild test -scheme "Bible Crossword Challenge" \
   -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`. `PacksTests`
   covers pack resolution, pool isolation and every season shape against the
   bundled files, so a bad pack fails there rather than on a device.
7. **Look at it.** Run the app, open the Packs tab, confirm the pack renders
   with its cover, blurb and progress bar. A seasonal pack out of window is
   *hidden by design* — to see it, move the simulator's date into the window.
8. **Update the calendar.** Tick the row in `docs/seasonal-pack-calendar.md`.

### Season shapes

`season` on a pack is one of three rules (`PackSeason` in
`Models/PuzzlePack.swift`). Two of them recur for ever; only the first expires.

| Shape | JSON | Use for |
|---|---|---|
| One-off | `{"kind":"dates","from":"2026-07-01","to":"2026-07-07"}` | A launch event. Expires permanently. |
| Every year | `{"kind":"annual","from":"12-01","to":"12-26"}` | A fixed feast. May wrap the new year (`"12-26"` → `"01-06"`). |
| Relative to Easter | `{"kind":"easter","from":-46,"to":-1}` | Anything that moves with Easter: Lent `-46…-1`, Holy Week `-7…0`, Eastertide `0…7`. |

**Never use `dates` for a recurring season.** It will work for one year and then
the pack disappears for good, with nothing in the app to say so.

Out-of-window seasonal packs are hidden everywhere — Home, Collections, search.
That is the intended behaviour, not a bug to report.

## Weekly sets (Premium, since 2026-11-29)

Premium's reason for a daily player: three new puzzles on one theme every
Wednesday — one full-size, two minis — the first mini free for everyone. Today
shows the newest as "New This Week"; the Puzzles tab keeps them all on the
"New Every Week" shelf.

Puzzles only reach phones in a release, so each release carries the next
**five** weeks, each closed until its day (`releaseOn`). One late release is
then covered. If the bundled sets run out, Today's row disappears after seven
days rather than calling an old set new — but the paywall still says "New
puzzles every week", so don't let it happen.

1. **Specs.** Per set: one full-size spec and two `"kind": "mini"` specs, all
   with `"pack": "week-<theme>"` and no `id`. The generator numbers the
   full-size puzzle `-001` and the minis `-002`, `-003`; pack minis never
   enter the mini pool.
2. **Generate, write ids back, validate** as in "Ship a pack".
3. **packs.json**, appended at the end:
   ```json
   {
     "id": "week-epiphany", "title": "Epiphany", "blurb": "One line.",
     "coverSymbol": "star", "accentHex": null, "isPremium": true,
     "puzzleIDs": ["pack-week-epiphany-002", "pack-week-epiphany-001", "pack-week-epiphany-003"],
     "season": null, "freePuzzleIDs": ["pack-week-epiphany-002"],
     "releaseOn": "2027-01-06", "weekly": true
   }
   ```
   A mini first (the free taste), then the full-size, then the other mini.
   No `addedOn`: `releaseOn` starts the New badge.
4. **Test.** `PacksTests.bundledWeeklySetsKeepTheirShape` checks every set:
   Premium, 3 puzzles with 2 minis, first one free, Wednesdays a week apart.
5. **Look at it.** Launch with `-uiToday <date> -uiSeasonDate <date> -uiFree
   -uiShowPieceByPiece` to see a set's Wednesday on Today.

## Minis
Specs with `"kind": "mini"` build the Daily Mini pool: 7x7 grids, words 3-7
letters, 5+ placed. Ids are `mini-NNN` (same permanence rule as dailies — never
edit or reuse) with their own publishDate sequence.

Mini specs carry explicit `id`s for the same reason dailies do. They did not
until the bank grew past the original 30: ids were auto-assigned in
(difficulty, title) order, so inserting a mini whose title sorted early
renumbered every mini after it and silently reassigned players' saved progress.
New mini specs still go in **without** an `id` — the generator assigns the next
free one — but an id, once shipped, must be written back into its spec. Dailies are processed first
with unchanged parameters, so adding minis never changes the daily output —
verify with `git diff` showing only added lines in puzzles.json.

## November 2026 mini expansion

Added `mini-091` through `mini-097`: seven easy 7×7 puzzles with 40 clues,
covering familiar Gospel stories. Every clue has a verse reference checked
against the bundled BSB reader. Existing puzzle objects and their relative
order are preserved. The mini pool grows from 90 to 97 entries.

These extend the shared daily-mini rotation and also form the free
`first-week` journey in `quests.json`. See `docs/beginner-path.md` for its
entry rules, progression, and measurement. A sustained publishing schedule
remains follow-up work.
