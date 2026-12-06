# WEB-LOGIC-GAME-DEV

Stat Lab: a single-page web tool for balancing the stats, items, leveling and combat of Human Knight 2D, plus the handoff pack that ports its logic to Godot.

```
index.html                 Stat Lab (open in a browser, no install). All logic is in its <script> tag.
fx/ items/ monsters/ portraits/   images the page shows
handoff/                   for the Godot dev team
  README.md                quick start (Thai)
  SPEC.md                  every formula and rule (Thai)
  statlab/                 copy to res://statlab/ in the Godot project
    stat_rules.gd          stats, points, items, enhancement, EXP, monsters, elements, skills
    stat_lab_duel.gd       real-time combat and AI
    data/balance.json      every number
    data/golden.json       1,150 expected results from Stat Lab
    tests/run_golden.gd    checks the Godot code against golden.json
```

## When the design changes

1. Change numbers in Stat Lab (`index.html`) and check the summary page.
2. Press "ดาวน์โหลด balance.json" and "ดาวน์โหลด golden.json", and put both files in `handoff/statlab/data/`.
3. If a formula changed (not only a number), change the same thing in `handoff/statlab/*.gd`.
4. Run the test. It must print `ALL PASS`:
   ```
   godot --headless --path <project> --script res://statlab/tests/run_golden.gd
   ```
5. Commit and push. The dev team pulls and copies `handoff/statlab/` into the game.
