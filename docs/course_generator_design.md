# Hostile Golf - Random Course Generator (Design)

*Design specification for Phil Glovick — January 2, 2027. Grounded in* *clpgr4-svg/hostile-golf-godot* *(Godot 4.8 / GDScript), official rules v0.2.3, Map Builder Notes, Rules Addendum, and Tour Campaign Design v3. Design only; no code changes.*

## Decisions (Phil, Jan 2, 2027)

- **Campaign role:** Generated courses supplement, not replace, curated courses. The Tour Campaign uses both generated boards and hand-curated maps.
- **Course size & single-canvas 18:** A full 18 holes goes on a single course canvas (rather than Origin A's 6-hole canvases). Standard generated sizes are 9 holes (short games) and 18 holes (full courses). Map Builder users can build courses with as many or as few holes as they want.
- **Fringe:** Yes — generated greens get explicit fringe collars. Adding a dedicated fringe terrain or explicit fringe-collar rule is flagged as an implementation item.
- **Weather:** Specialty curated maps have their own weather deck/profile, and the Map Builder supports configuring and saving a course's weather profile. Generated courses take tournament-themed weather, with each tour event's theme setting the weather deck and profile.
- **QC, NPC Hazards & Player Carts:** AI Monte Carlo QC runs include NPC hazards (Cart Girl and Maintenance Guy) and multiplayer player carts, and generation/QC auto-paints sensible npc_spawn_zone data on every hole.

## 1. Goals

- **Replayable Tour Campaign courses:** Supply fresh 9-hole and 18-hole generated boards that supplement hand-curated maps across the roguelite ladder (Q-Skull through The Monsters) so every season presents new club-lineup and bag-building puzzles.
- **Designed feel, not noise:** Produce holes with readable shot geometry, intentional landing zones, risk-reward lines, and coherent hazard clusters that echo hand-crafted maps like Origin A (`data/source/origin_a_map.png`).
- **Deterministic, shareable seeds:** Any player can share a compact seed string to replay the exact same hole, 9-hole course, or 18-hole course via HgRng.
- **Dual-mode & builder-native output:** Emit standard HgMapBuilder hole/course JSON (`user://custom_holes/` and `user://custom_courses.json`) so generated courses work seamlessly in Tour Campaign, Quick Play, and the Map Builder.

## 2. Generation Pipeline (Step by Step)

Each hole is synthesized on a local footprint (10 × 10 yd squares, Chebyshev distance where diagonals = 1 space) using an 8-stage pipeline, then packed onto a single shared board for 9-hole or 18-hole courses (raising HgMapBuilder's current 120 × 80 cap):

```
[1. Par & Yardage] -> [2. Tees (P/U)] -> [3. Control Path] -> [4. Fairway & Landing Zone]
        -> [5. Green & Collar] -> [6. Hazards (S/W/T/K/B)] -> [7. Rough Fill] -> [8. Layer & Validate]
```

### Step 1: Choose Par, Yardage & Grid Size

Distances are measured in Chebyshev squares along the intended play line and tuned directly to HgPlayerCreator.RANGE (`engine/player_creator.gd`):

- **Driver (tee only):** 24 / 28 / 32 / 36 sq (1★–4★)
- **Wood:** 18 / 22 / 26 / 30 sq (rough −8, sand −16)
- **Long Iron:** 15 / 18 / 21 / 24 sq (rough −6, sand −12)
- **Short Iron:** 12 / 14 / 16 / 18 sq (rough −4, sand −8)
- **Wedge:** 6 / 7 / 8 / 9 sq (rough −2, sand −4)

| Par | Pink Tee (P) Length | Purple Tee (U) Length | Default Grid (W × H) | Intended Shot Rhythm |
| :-: | :-: | :-: | :-: | :-: |
| Par 3 | 14–22 sq (140–220 yd) | 10–17 sq (100–170 yd) | 32 × 24 | 1 tee shot (Short/Long Iron, or Wood for Pawn) to green |
| Par 4 | 32–46 sq (320–460 yd) | 25–36 sq (250–360 yd) | 52 × 30 | Driver (24–32 sq) to landing zone + Iron/Wedge approach |
| Par 5 | 48–64 sq (480–640 yd) | 38–50 sq (380–500 yd) | 66 × 34 | Driver + Wood + Wedge/Iron (or 2-shot eagle risk for Tier IV–V / Big Hitter) |

*Reference check:* Origin A Hole 1 (Par 5, 61 × 40) measures ~52 sq from Pink [59, 35] and ~40 sq from Purple [47, 35] to the green [7, 34].

### Step 2: Place Tees (P and U)

- Place **Pink tee (P)** near one edge with a 3-square margin from OB (B) so a Strategist (1-square playable tee radius per `rules_config.json`) always has legal adjacent lies.
- Place **Purple tee (U)** 20–25% closer along the opening corridor (or offset laterally to offer a safer angle around a dogleg/water hazard), matching the rules where P is required at even/under par and U unlocks when over par.
- Verify at least one unobstructed cardinal or diagonal ray (`HgGridMap.direction_between`) leaves each tee into the first landing zone.

### Step 3: Choose Hole Shape (Control Path)

Generate a piecewise-linear **control path** from P to the green center using segments aligned to the 8 legal aiming directions (N, S, E, W, NE, NW, SE, SW). Because HgShotEngine restricts aim points to straight cardinal/diagonal rays plus orthogonal hook/slice (`left_of` / `right_of`), aligning control segments to 45° multiples ensures holes feel natural on the grid rather than awkward.

Supported shapes: **Straight**, **Dogleg Left**, **Dogleg Right**, **Double Dogleg**, **Island Green**, and **Risk-Reward Cape**.

### Step 4: Carve Fairway Corridor (F) & Landing Zones

- Sweep a variable-width fairway corridor along the control path, perturbed with low-frequency 1D noise for organic lobes (similar to Origin A's 6–10 sq fairway pockets).
- Widen the fairway by +2 to +3 squares around the primary **landing zones** (centered ~24–30 sq from P on Par 4/5, and ~44–50 sq for a Par 5 layup) to create visual targets.
- For **Cape** and **Crossing Water** shapes, intentionally break the fairway across water so players choose between a forced carry or a shorter bailout lobe.

### Step 5: Place & Shape Green (G) and Fringe Context

- Carve an organic 16–30 cell green (G) around the path endpoint (roughly 4×4 to 6×5, comparable to Origin A Hole 1's 28-cell green), slightly wider perpendicular to the approach angle.
- **Fringe collars (Phil's decision):** Generated greens receive explicit 1–2 cell fringe collars around open edges (while bunkers or water guard protected sides). Because the current code lacks a dedicated fringe terrain letter (`HgGridMap.can_fringe_putt` treats any F or R cell 8-adjacent to `green_cells` as fringe), adding a dedicated fringe terrain or explicit fringe-collar rule/layer is flagged as a Phase 1 implementation item.

### Step 6: Place Hazards (S, W, T, K, B) & Optional NPC Spawn Zone

Hazards are placed relative to the control path and scatter geometry (note: 8–18 Scatter dice yield an average miss of 1.8–2.75 sq):

- **Sand (S):** Place 1–3 green-side bunkers (3–10 cells each) hugging the guarded green edges, plus 1–2 landing-zone bunkers placed 1–3 squares off the fairway center at Driver/Wood range.
- **Water (W):**
  - *Ponds:* 15–45 cell blobs guarding short/side of a green or forming an Island Green moat (minimum 3-square water gap).
  - *Crossing creeks:* 2–4 square wide winding bands cutting across the fairway at a layup/carry decision point (like Origin A Hole 1).
  - *Lateral water:* Running along one flank of a Cape or Straight hole.
- **Trees (T) — Rough Only:** Paint tree clusters (2–14 cells) **strictly onto R cells**, never onto F, S, G, W, K, P, or U. Frame outer rough edges and place key "corner guard" clusters inside dogleg bends to reward Muzina hooks, Wesley slices, and Scrambler tree avoidance. Maintain a 1-cell rough buffer so every T cell satisfies `HgMapBuilder._trees_off_rough()`.
- **Cart-Path Rock (K):** Optionally lay 1-square-wide orthogonal/L-shaped rock bars (4–14 cells) near tees, alongside rough corridors, or bordering landing zones, mirroring Origin A. Because rock bounces are **uncapped** at 3 squares per bounce (`rules_config.json`), never place rock strips wider than 2 squares or aligned in parallel 3-square-spaced grids that could create bounce loops.
- **OB Boundaries (B):** Frame the outer 1-cell perimeter with B (rounded corners matching Origin A), plus optional tight OB pinches on Tier 4 / Monsters holes.
- **NPC Spawn Zone (npc_spawn_zone, Phil's decision):** Automatically paint sensible mid-hole F/R/K cells at least 4 squares from tees and greens so 1-in-6 Cart Girl and Maintenance Guy spawns affect play without blocking the tee box, and validate them during QC.

### Step 7: Fill Rough (R)

All remaining unassigned interior cells default to Rough (R), acting as the continuous base layer.

### Step 8: Enforce Layering & Run Validation

Apply Phil's strict terrain precedence order when compositing feature masks into the final rows grid (bottom to top, matching `HgMapBuilder.RENDER_LAYER_ORDER`):

R (base) → F → W → S → G → K (top), with fringe collars around G, T permitted only where the final underlying cell is R, B on outer boundary, and P/U markers preserved on top of playable ground.

Finally, run `HgMapBuilder.normalize_hole()` and `HgMapBuilder.validate_hole()` to sync tees/`green_cells` and guarantee zero errors and zero off-rough tree warnings.

## 3. Archetypes & Difficulty Knobs

### Hole Archetypes

| Archetype | Typical Pars | Defining Geometry | Strategic / Brand Synergy |
| :-: | :-: | :-: | :-: |
| Straight | 3, 4, 5 | Linear corridor; bunkers pinch landing zone & green | Rewards **Ding** raw range and **Kalloweigh** accuracy |
| Dogleg Left | 4, 5 | 45°–90° bend left; trees/bunkers guard inside corner | Rewards **Muzina** hooks & *Unconventional Stance* |
| Dogleg Right | 4, 5 | 45°–90° bend right; trees/water guard inside corner | Rewards **Wesley** slices |
| Double Dogleg | 5 | S-curve with two landing zones; strategic layup vs cut | Rewards flexible 14-club bags & **Totalist** approach |
| Island Green | 3 (rarely 4) | Green (plus small bunker/collar) surrounded by W | High-stakes **Kalloweigh** / **Totalist** precision test |
| Risk-Reward Cape | 4, 5 | Fairway wraps around a water bay; aggressive carry cuts 6–10 sq | Rewards **Ding** / *Big Hitter* vs safe layup line |

### Difficulty Knobs

Every preset configures eight numeric knobs: `fairway_width` (sq), `green_size` (cells), `bunker_count`, `water_chance` (0–1), `tree_density` (0–1), `rock_path_chance` (0–1), `ob_tightness` (margin from fairway), and `tee_separation` (P vs U delta).

### Tour Tier Scaling (Q-Skull → The Monsters)

| Tour Stage | Campaign Act & Event | AI Field Tiers | Fairway Width | Green Size | Hazard Profile |
| :-: | :-: | :-: | :-: | :-: | :-: |
| Q-Skull (Qualifier) | Act 1 Opening (3 holes) | Pawn | 8–10 sq | 24–30 cells | Wide targets, light bunkers, rare water, no Island Greens, low trees |
| Tier 2 (Mini-Tour) | Act 1 Events (3 holes) | Pawn / Bronze | 7–9 sq | 22–28 cells | Moderate bunkers, occasional lateral/crossing water, gentle doglegs |
| Tier 3 (Pro Tour) | Act 2 Events (6 holes) | Bronze / Silver | 6–8 sq | 18–24 cells | Crossing creeks, tighter dogleg trees, cart-path rock near lines |
| Tier 4 (Majors) | Act 3 Majors (6 holes) | Gold / Emerald | 5–7 sq | 16–22 cells | Heavy green-side bunkers, Cape & Island Green archetypes, tight OB |
| The Monsters (Finale) | Act 3 Championship (18 holes) | Gold / Emerald | 4–6 sq | 14–20 cells | Full archetype pool, high water/tree/rock density, punishing misses |

## 4. Quality Control (QC)

Every generated hole must pass a four-stage gate before acceptance:

1. **Structural Validation (`HgMapBuilder.validate_hole`):**
   - Must return `ok == true` with zero errors and zero off-rough tree warnings (`_trees_off_rough` empty).
   - Must contain exactly one P tee, one U tee, and a contiguous `green_cells` cluster within the preset's size band.
   - Reachability check: BFS over playable lies (F, R, S, T, P, U, G) using max 1★ Wood/Iron step distance confirms the green is reachable without mandatory OB.
2. **Exact Landing-Odds Sanity Check (`HgScatterOdds.for_plan`):**
   - Evaluate the best tee shot from P and U for a baseline target-tier golfer under calm weather using the exact scatter/tree/rock-bounce convolution already in HgScatterOdds.
   - Reject if no legal tee shot has < 30% `water_ob` chance (or < 45% on Tier 4 / Monsters Island Greens) or if a cart-path rock strip creates a > 25% bounce-to-OB trap on a center-fairway aim point.
3. **Monte Carlo AI Simulation (`HgCampaignAi.simulate_hole`):**
   - Run 20–30 seeded simulations per tier across 2–3 representative golfers (e.g., a Pawn, a mid-tier Silver, and a top-tier Emerald golfer) under the course's themed weather deck, with NPC hazards (Cart Girl & Maintenance Guy) and multiplayer player carts enabled.
   - Measure and enforce thresholds:
     - **Unfinishable / softlock rate:** Must be **0%** (no run may hit HgCampaignAi's 40-turn guard with `holed == false`).
     - **Expected score vs par:** Target-tier AI mean score must fall within [par − 0.3, par + 1.2] (scaled by tier; Q-Skull allows Pawn up to +2.5, Monsters allows Emerald up to +1.5).
     - **Penalty rate:** Average water/OB penalties per hole must stay below 0.6 (Q-Skull/Tier 2), 1.0 (Tier 3), or 1.5 (Tier 4/Monsters).
4. **Pink vs Purple Tee Fairness Check:**
   - Run paired simulations from P and U tees with identical seeds.
   - Require `mean_strokes(U) <= mean_strokes(P) - 0.3` (and not more than 1.5 strokes easier), confirming the Purple tee provides meaningful over-par relief without trivializing the hole.

**Reject & Regenerate Loop:** On failure, increment a deterministic attempt counter (0..7) to derive a new sub-seed and regenerate. If all 8 attempts fail a soft metric (e.g., exact score band) while passing hard gates (validator + 0% softlocks), select the candidate with the lowest QC loss so generation is bounded, fast, and 100% deterministic.

## 5. Course Assembly

- **Formats & Standard Sizes (Phil's decision):** Standard generated sizes are 9-hole courses (short games) and 18-hole courses (full courses), each laid out on a single shared canvas/board. Map Builder users can create custom courses with as many or as few holes as they want.
- **Par Distribution (18 holes, Par 72 target):**
  - Default mix: **4 × Par 3**, **10 × Par 4**, **4 × Par 5** (Front 9 = Par 36, Back 9 = Par 36). Optional variance allows Par 70–73 (e.g., 5 Par 3s / 3 Par 5s for a tight links course).
  - 9-hole courses default to 2 × Par 3, 5 × Par 4, 2 × Par 5 (Par 36). Custom hole counts in the builder scale proportionally.
- **Single-Canvas 18-Hole Layout Implications:** Packing 18 holes onto one board (vs. Origin A's 6-hole 61 × 40 map) requires a larger canvas (~120 × 100 to 150 × 110 squares for 18 holes; ~90 × 70 for 9 holes), raising HgMapBuilder's current 120 × 80 cap and supporting pan/zoom. Holes are routed in an out-and-back or parcel layout so Hole N's green sits near Hole N+1's tee, linked by cart paths (K) and shared water (W). Adjacent parallel fairways keep 3–5 square rough/tree buffers (R/T) and tees aim away from neighboring greens to prevent cross-hole interference; per official rules (`other_hole_green_is_smooth: true`), any stray shot landing on another hole's green plays as a smooth lie.
- **Variety & Pacing Rules:**
  - Never place two identical archetypes back-to-back.
  - Never place three consecutive holes of the same par.
  - Balance Dogleg Left and Dogleg Right counts (±1 across 18 holes) so Muzina and Wesley builds stay equally viable.
  - **Opening & Closing:** Hole 1 (and Hole 10) uses a welcoming Straight or gentle Dogleg Par 4/5; Holes 9 and 18 weight toward dramatic finishers (Risk-Reward Cape, Island Green, or reachable Par 5).
- **Course Weather (Phil's decision):** Specialty curated maps carry their own weather deck or profile, saved with the course and configurable in the Map Builder. Generated courses take tournament-themed weather, where each tour event's theme sets the weather deck and wind profile.
- **Tournament Theming:** Each event/course rolls or selects a theme preset that shifts archetype weights and hazard ratios:
  - *Parkland* (balanced trees/bunkers, classic doglegs)
  - *Wetlands* (high water, crossing creeks, Island Greens, Capes)
  - *Dunes / Links* (heavy bunkers, low trees, wider rough, wind-friendly)
  - *Quarry / Canyon* (elevated cart-path rock K, tight OB corridors)
  - *The Monsters* (all hazards elevated, signature closing stretch)

## 6. Seeds & Sharing

- **Seed Format:** Compact, human-shareable string: `HG<ver>-<scope>-<preset>-<base32>` Example: `HG1-C-T3P-7K9Q2XM4`
  - HG1: Generator version 1.
  - H / 9 / 18: Single Hole, 9-hole Course, or 18-hole Course (Map Builder also supports custom hole counts).
  - T3P: Tier 3 (T1–T5 for Q-Skull → Monsters) + Theme code (P Parkland, W Wetlands, D Dunes, Q Quarry, M Monsters).
  - 7K9Q2XM4: Base32-encoded 40-bit integer master seed.
- **Determinism via HgRng:** Never share one mutable HgRng stream across holes. Instead, derive isolated child seeds per hole (`splitmix64(master_seed ^ (hole_index * 0x9E3779B9) ^ attempt)`). This guarantees that rerolling Hole 7 in the Map Builder leaves Holes 1–6 and 8–18 completely unchanged.
- **Versioning & Stability:** Store `"generator": {"version": 1, "seed": "HG1-..."}` in the saved hole/course JSON metadata. If generator logic changes in a future update, bump the prefix to HG2 and either preserve HG1 parameter tables or display a clear "Legacy seed (v1)" notice on import.

## 7. Map Builder Integration

Integrate directly into `ui/builder.gd` without disrupting existing paint/undo/save workflows:

- **Generate Panel:** Add a collapsible **Generator** section in the right-hand sidebar with:
  - Mode selector: Single Hole, 9-Hole Course, 18-Hole Course, or Custom Hole Count (any number of holes)
  - Knobs: Par (Auto / 3 / 4 / 5), Archetype (Auto / 6 shapes), Tier preset (Q-Skull → Monsters), Theme, and Seed field with **Randomize** and **Copy Seed** buttons.
  - **Generate** button: builds the hole/course, runs QC, displays a compact QC summary badge (e.g., *Pass — Est. Tier III: +0.4, P−U: 0.7, 0% softlock*), and loads the result onto the canvas.
- **Reroll This Hole:** One-click button that increments the current hole's sub-seed while keeping all knobs, pushes the prior grid to undo_stack (so Undo restores the previous layout), and regenerates only that hole.
- **Hand-Edit & Save:** Generated holes are plain HgMapBuilder dictionaries. Designers can immediately tweak bunkers, trees, tees, or NPC spawn zones with Brush/Rect/Fill and save to `user://custom_holes/` and `user://custom_courses.json` just like any hand-made course.
- **Course Weather Settings (Phil's decision):** Add a Course Weather panel in the builder so designers can configure a course's weather deck composition or wind profile (calm/N/S/E/W weights) and save it directly with the course JSON.

## 8. Implementation Plan

### Modules to Add & Touch

| File | Responsibility | Est. Size |
| :-: | :-: | :-: |
| `data/course_gen_presets.json` | Par/yardage tables, archetype weights, tier knobs (Q-Skull → Monsters), themes | ~180 lines |
| `engine/course_gen_seed.gd` (HgCourseSeed) | Seed parse/format (HG1-...), versioning, deterministic child-seed hashing | ~120 lines |
| `engine/hole_generator.gd` (HgHoleGenerator) | 8-step hole synthesis, control path, hazard placement, layering enforcement | ~500 lines |
| `engine/hole_qc.gd` (HgHoleQc) | HgMapBuilder.validate_hole, HgScatterOdds check, HgCampaignAi Monte Carlo, P/U fairness | ~260 lines |
| `engine/course_generator.gd` (HgCourseGenerator) | 9/18-hole single-canvas packing, custom counts, pacing/variety rules, themes, weather profiles, HgMapBuilder export | ~240 lines |
| `engine/campaign_ai.gd` *(edit)* | Add optional `tee_color: String = "pink"` arg to `simulate_hole()` for P/U QC | ~10 lines |
| `ui/builder.gd` *(edit)* | Generator panel, Generate / Reroll / Copy Seed, custom hole counts, course weather editor, raised canvas cap | ~180 lines |
| `engine/campaign_run.gd` *(edit)* | Optional hook in `_event_holes()` to generate seeded event courses per act/tier | ~60 lines |
| `tests/run_tests.gd` *(edit)* | Headless unit + integration tests for determinism, layering, QC, and assembly | ~220 lines |

### Phased Rollout

- **Phase 1 — MVP (Single-Hole Generator + Fringe + Canvas Cap):** Add dedicated fringe terrain/rule support to HgGridMap/HgMapBuilder, raise HgMapBuilder's 120 × 80 grid cap for 18-hole canvases, and build `course_gen_presets.json`, HgCourseSeed, and HgHoleGenerator (Straight, Dogleg L/R, Crossing Water, fringe collars, layering, and 100% `HgMapBuilder.validate_hole()` compliance).
- **Phase 2 — QC & Single-Canvas Assembly:** Add Cape, Double Dogleg, and Island Green archetypes; implement HgHoleQc (HgScatterOdds + HgCampaignAi Monte Carlo + P/U fairness) and HgCourseGenerator (9-hole and 18-hole single-canvas packing, custom counts, themes, and course weather profiles).
- **Phase 3 — Builder & Tour Integration:** Wire Generate / Reroll / Custom Hole Count UI and Course Weather settings into `ui/builder.gd`, hook generated courses into HgCampaignRun to supplement curated maps and Quick Play, and tune tier knob tables from simulation histograms.

### Test Strategy

Extend `tests/run_tests.gd` (run via `godot --headless --path . --script res://tests/run_tests.gd`):

- **Determinism:** Same HG1-... seed produces byte-identical hole rows and course JSON across runs; rerolling Hole 7 leaves Holes 1–6 unchanged.
- **Invariants:** 50 generated holes across all tiers pass `HgMapBuilder.validate_hole()` with 0 errors and 0 off-rough trees, have reachable greens, and respect `RENDER_LAYER_ORDER`.
- **QC Effectiveness:** Known-broken synthetic holes (walled-in water green, rock-bounce loop, Purple tee harder than Pink) are rejected by HgHoleQc.
- **Assembly Rules:** Generated 18-hole courses sum to Par 70–73, contain no back-to-back identical archetypes, and balance left/right doglegs.

## 9. Open Questions for Phil

**None currently.**
