# Hostile Golf

Godot 4.8 / GDScript / 2D foundation for Hostile Golf, a turn-based grid golf game. The rules engine is separate from the placeholder UI, so hot-seat play for up to 8 golfers can sit on the same match object.

## Run

```bash
godot --path .
```

Headless check:

```bash
godot --headless --path . --quit-after 2
godot --headless --path . --script res://tests/run_tests.gd
```

The test script exits non-zero if any assertion fails. It covers scatter math, wind, diagonal distance, tree paths, abilities, the putting chart, seeded rolls, a full Origin A hole 1 played to completion, the player creator mapping, budget, and save/edit/delete flow, the exact landing-odds heat map, the map builder paint, validation, and save/load flow, the tour campaign lineup stars, set-bonus scopes, item effects, cuts, purses, strikes, and seeded run generation, NPC bounce hazards, per-player golf carts, fringe collars, course weather, and the seeded course generator.

## Player creator

Open **Player Creator** from the golfer select panel. Choose a tier first:

- Pawn: 20-31 stars
- Tier II: 32-43 stars
- Tier III: 44-55 stars
- Tier IV: 56-67 stars
- Tier V: 68-80 stars

Each of the 20 slots (5 clubs x Range, Accuracy, Shot Shaping, Approach) takes 1-4 stars. The creator shows the running total against that tier's minimum and maximum, and it will not save a sheet outside the range. Club stats are derived from the same star mapping used by the official roster. Custom golfers are stored in `user://custom_golfers.json`, appear in golfer select marked `[custom]`, and can be edited or deleted.

## Map builder

Open **Map Builder** from the play menu. Create a grid, paint terrain, and set the hole name, number, and par. Brush, fill, rectangle, and eraser are available, with undo and redo. Trees can only be painted onto rough. Validation warns when an existing tree is not on rough. A tree cell stores `T`, so the warning treats a tree as on rough when it touches rough or joins a tree group that touches rough. A hole needs at least one pink tee and one green square before playtest.

Fringe collars use terrain `C`. A fringe putt is available from fringe, and from fairway or rough beside the current green. Rendering layer order, bottom to top, is rough, fairway, fringe, water, sand, green, then rock. NPC markers and player carts draw on top of rock. `HgMapBuilder.RENDER_LAYER_ORDER` stores that order for a later edge-smoothing renderer. Custom holes save under `user://custom_holes/`. Maps and courses save in `user://custom_courses.json` and show a par total. A course can also save its own weather deck or wind profile. Official Origin A data stays read-only; use **Duplicate selected to edit** to make a custom copy. An optional background image can sit under the grid, with opacity, offset, and scale for tracing course art. The canvas cap is 180 by 160 so a generated 9-hole or 18-hole board fits on one grid.

## Course generator

The map builder **Generator** panel builds a single hole, a 9-hole course, an 18-hole course, or a custom hole count from an `HG1-...` seed. The same seed rebuilds the same holes. **Reroll this hole** changes only the selected hole. Generated holes are normal map-builder holes: fringe collars, trees only on rough, NPC spawn zones, and a QC pass that checks validation, landing odds, and short AI simulations with NPC hazards, player carts, and the course weather. Generated courses supplement the curated tour holes. Some later tour events and the championship use a generated board and that event's weather theme.

## Tour campaign

Open **Tour Campaign** from the play menu. A season starts as a Pawn, including custom Pawns from the player creator. The golfer's printed card and ability stay fixed. Clubs are the only improvement: each club card sets the four star ratings for its lineup row, and Stock clubs use the printed row. Effective Level and tier come from the current 5-club lineup.

The bag holds up to 14 clubs and must keep one of each type. The lineup can change once per hole, after the weather card. Set bonuses are tagged LINEUP or BAG. Brand badges, club cards, and bag rows use the colors in `data/brands.json`: Ding blue, Muzina purple, Wesley red, Kalloweigh gray with white text, and Totalist fire yellow-orange.

Ability sponsorship unlocks at the Pawn qualifier, Q-Skull, the Act 1 opening event. Big Hitter maps to Ding, Unconventional Stance to Muzina, Scrambler to Wesley, Deadeye to Kalloweigh, and Closer to Totalist. Strategist stays a free agent. `sponsor_unlock` in `data/campaign/catalog.json` defaults to `make_cut`; set it to `top3` to require a top-3 Q-Skull finish. After unlock, a sponsored club draft guarantees one sponsor-brand card when that brand has an eligible club, and a Strategist draws 4 and picks 1. The campaign HUD shows the sponsor badge, and the save file stores the unlock. Older saves without those fields load as unsponsored. The season map branches through tournaments, Majors, the Pro Shop, Practice Range, sponsors, caddies, random events, and the Clubhouse. Events are played against 7 AI golfers. Three missed cuts end the season. A saved season lives in `user://tour_run.json`, and career unlocks live in `user://tour_meta.json`.

Only Origin A hole 1 is digitized. The tour reuses that hole until more official holes are added. Custom holes and courses from the map builder are included in the rotation when they exist. Generated event courses are added beside that curated rotation.

## Animations

Play draws placeholder swing, flight, landing, bounce, putt, and dice motion from the already resolved shot. Speed can be 0.5x, 1x, 2x, or instant. Reduce motion freezes tree sway, water shimmer, and the pin flag. Space or a map click skips the current shot animation. Open **Animation Playground** from the menu or press F8 to fire any shot or landing on a test hole, drag the timing sliders, and replay. Leave `sprites` paths in `data/animation_config.json` empty until sprite sheets exist; `HgPlaceholderArt` will use a sheet as soon as a path is set.

## Play the included hole

1. Choose a golfer, or create a custom golfer.
2. Choose Origin A Hole 1, or a custom hole or map.
3. Pink tee is required at even par. Purple is offered in the menu, and the engine rejects it while the score is par or better.
4. Start the selected hole.
5. Choose a club, hook or slice, and click a target on a straight line from the ball.
6. The white overlay is the intended path. The landing-odds heat map shades each square by the exact chance the ball finishes there, including wind drift and a possible tree hit. The summary panel lists on-target, within 1, green, water/OB, sand, rough, and rock-bounce chances. Toggle the heat map off if you want the bare terrain.
7. Swing to roll.
8. Dice results, weather, fringe and putting choices, and the scorecard are on the right.

## Project structure

- `engine/` — pure rules: dice, grid, shot resolution, putting, match flow, seeded RNG.
- `data/golfers.json` — 30 active golfers imported from the workbook.
- `data/holes/origin_a_hole_1.json` — best-effort digitization of Origin A, set up as hole 1.
- `data/rules_config.json` — rulings and the defaults chosen for open questions.
- `engine/player_creator.gd` — star budget, validation, and star-to-stat derivation for custom golfers.
- `engine/scatter_odds.gd` — exact scatter convolution, tree-hit weighting, and landing summaries.
- `engine/map_builder.gd` — hole painting, validation, course grouping, and JSON save/load.
- `engine/npc_hazards.gd` — Cart Girl and Maintenance Guy placement and bounce-surface helpers.
- `engine/player_carts.gd` — per-player golf cart parking and bounce-surface helpers.
- `data/brands.json` — brand colors: main, dark, light, and accent for Ding, Muzina, Wesley, Kalloweigh, and Totalist.
- `engine/brands.gd` — loads `data/brands.json` for badges, club cards, swatches, and bag UI.
- `data/campaign/catalog.json` — tour clubs, brands, items, caddies, sponsors, and events.
- `engine/campaign_*.gd` — bag, lineup stars, set bonuses, item effects, AI field, and season flow.
- `ui/tour.gd` and `scenes/tour.tscn` — tour map, bag, shop, events, and leaderboard.
- `ui/main.gd` and `scenes/main.tscn` — minimal playable scene and golfer select.
- `ui/builder.gd` and `scenes/builder.tscn` — in-game map builder.
- `engine/hole_generator.gd`, `engine/course_generator.gd`, `engine/hole_qc.gd`, and `engine/course_gen_seed.gd` — seeded course generation and QC.
- `docs/course_generator_design.md` — approved generator design.
- `ui/creator.gd` and `scenes/creator.tscn` — player creator screen.
- `data/animation_config.json` — presentation timings, arc heights, easing, colors, and optional sprite-sheet paths.
- `ui/shot_animator.gd`, `ui/shot_timeline.gd`, `ui/placeholder_art.gd` — shot playback from resolved results. Game logic and RNG stay untouched.
- `ui/ambient_animator.gd` and `shaders/water_shimmer.gdshader` — tree sway, water shimmer, and pin flutter.
- `ui/playground.gd` and `scenes/playground.tscn` — Animation Playground for firing canned shots and tweaking timings.
- `ui/animation_settings.gd` — persists speed and reduce-motion in `user://animation_settings.json`.
- `tools/import_golfers.py` — rebuilds `data/golfers.json` from `data/source/player_cards.xlsx`.
- `tools/digitize_origin_a.py` — rebuilds the hole grid from `data/source/origin_a_map.png`.
- `tests/run_tests.gd` — headless test runner.

Re-import:

```bash
python3 tools/import_golfers.py
python3 tools/digitize_origin_a.py
```

## Rules sources

Official rules v0.2.3 and the player-card workbook take precedence. Phil's rulings used here:

1. A failed tree shot uses the page 4 rule: roll scatter and adjust from the tree space that triggered the roll.
2. ACTIVE PLAYERS and FIGMA SHEET 1 override the Master Sheet.
3. A diagonal step counts as 1 space. Clipping a tree's corner does not trigger a tree roll.
4. Up to 8 players, no stroke limit, and ties are shared.

Workbook import notes:

- The roster, tiers, and abilities come from ACTIVE PLAYERS.
- Club stats come from FIGMA SHEET 1 when that golfer is on the sheet.
- Smit and the six pawn golfers are not on FIGMA SHEET 1, so their club stats come from the Master Sheet. Pawn stats use Master Sheet rows 78-83.
- Printed 0 dice counts stay in the JSON. Any triggered roll uses at least 1 die.
- Strategist uses the FIGMA / Phil text: tee from a playable surface within 1 space of the tee.

## Assumptions and open questions

These defaults live in `data/rules_config.json`.

- A ball that leaves the map is out of bounds: 1 penalty stroke and a reshoot from the original space.
- The aim point after hook or slice must stay on the map.
- Targeting a hazard is legal. Only the landing space is resolved.
- Fringe adjacency includes diagonal neighbors. Only fairway or rough beside the current hole's green may declare a 3-putt.
- Another hole's green is a smooth lie. The hole marker is visual only.
- A ball that lands on rock rolls one scatter die and moves 3 squares in that direction. A blank, or a direction ignored because of wind, moves 3 squares in the original shot direction, ignoring hook or slice. Bounces repeat until the ball lands on a non-rock square. There is no bounce cap. Leaving the board is out of bounds.
- Assumption, Phil can change: Cart Girl and Maintenance Guy are gray hard surfaces that use the same uncapped bounce rule. Each occupies 1 square. At the start of a hole, a special-event draw places one of them on 1 hole in 6, each equally likely, using the seeded RNG. Placement is a random fairway, rough, or cart-path rock square, never a tee, green, water, out of bounds, tree, or golfer square. They stay for the hole and are removed when it ends. Toggle with `npc_events_enabled` and `npc_event_chance` in `data/rules_config.json`.
- Map Builder can paint an optional NPC spawn zone. An empty zone means any valid square. Designers can also place either NPC by hand for playtest.
- Assumption, Phil can change: every player has a golf cart. Each cart is a gray hard surface that uses the same uncapped bounce rule. A 2-player game has 2 carts, and a foursome has 4. Carts are present whenever any shot is resolved, including the shooter's own cart.
- Assumption, Phil can change: at the start of each turn, a cart moves to an adjacent square next to its owner's ball, preferring the square directly behind the ball relative to the nearest green cell used as the flag. If that square is not valid, the cart takes the next-nearest valid square. Valid squares are fairway, rough, sand, or cart-path rock. Carts never park on a tee box, green, water, out of bounds, tree, or a square holding another cart, NPC, or ball. When the owner's ball is on the green, the cart parks on the nearest non-green valid square.
- Assumption, Phil can change: carts are gameplay-visible markers in player colors with a gray base. Toggle them with `player_carts_enabled` in `data/rules_config.json`. The default `auto` turns carts on in multiplayer and off in solo. Set the value to `true` or `false` to force either mode.
- Weather defaults to a shuffled 8-card deck: 4 calm cards and 1 of each wind. Set `weather_mode` to `independent` for a 50% calm / 12.5% per wind draw.
- Turn order is seat order, left to right. Putting uses the same order, one putt at a time.
- Rough and sand range penalties are club constants taken from Colton's printed card, because the workbook has no range-penalty columns: wood -8/-16, long iron -6/-12, short iron -4/-8, wedge -2/-4. Driver is tee only.
- The Origin A PDF shows two tee marker colors, bright magenta and dark purple, rather than a clearly pink marker. Bright magenta is exported as the pink tee. Please confirm which marker is pink.
- A round starts at even par, so the first tee shot must use the pink tee.
- Origin A hole 1 is a best-effort digitization of the rules-PDF map. Mixed cells use the most prominent surface. Small features can be off by a cell. The hole is playable, and the grid is meant to be corrected against the printed board.
- This first scene is solo. `HgMatchState` already stores multiple seats, field and putting phases, and shared-tie scoring so hot-seat play can be added next.
- Multi-hole score carryover is not in the scene yet. Tee color currently uses the starting even-par score.
